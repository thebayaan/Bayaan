//! The thread-safe download state machine and its retry / backoff policy.

use std::collections::HashMap;
use std::sync::Mutex;

use bayaan_models::{
    BayaanError, BayaanResult, DownloadCommitAction, DownloadPlan, DownloadRetryDecision,
    DownloadSpec, DownloadState, DownloadStatus,
};

use super::{
    IMPORT_FAILED_ERROR_CODE, PROGRESS_MIN_DELTA_BPS, PROGRESS_MIN_INTERVAL_MS,
    commit_staged_file_atomic,
};

// ── Retry / Backoff State Machine & Download Coordinator ────────────────────

/// Exponential backoff & retry policy for failed platform transfers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DownloadRetryPolicy {
    /// Total attempts allowed before transitioning to terminal `Failed` (default `4`).
    pub max_attempts: u32,
    /// Initial retry backoff in milliseconds (default `1_000` ms).
    pub base_delay_ms: u64,
    /// Maximum capped backoff in milliseconds (default `30_000` ms).
    pub max_delay_ms: u64,
}

impl Default for DownloadRetryPolicy {
    fn default() -> Self {
        Self {
            max_attempts: 4,
            base_delay_ms: 1_000,
            max_delay_ms: 30_000,
        }
    }
}

impl DownloadRetryPolicy {
    /// Evaluates whether a failed attempt should retry with exponential backoff or give up.
    pub fn evaluate(
        &self,
        attempt: u32,
        http_status: Option<u16>,
        error_code: &str,
        error_message: &str,
    ) -> DownloadRetryDecision {
        if !is_retryable_failure(http_status, error_code) {
            return DownloadRetryDecision::GiveUp {
                reason: format!("non-retryable error ({error_code}): {error_message}"),
            };
        }
        let max_attempts = self.max_attempts.max(1);
        if attempt >= max_attempts {
            return DownloadRetryDecision::GiveUp {
                reason: format!(
                    "exhausted {max_attempts} attempts ({error_code}): {error_message}"
                ),
            };
        }
        let shift = attempt.saturating_sub(1).min(16);
        let multiplier = 1u64.checked_shl(shift).unwrap_or(u64::MAX);
        let delay_ms = self
            .base_delay_ms
            .saturating_mul(multiplier)
            .min(self.max_delay_ms);
        DownloadRetryDecision::Retry {
            delay_ms,
            next_attempt: attempt.saturating_add(1),
        }
    }
}

fn is_retryable_failure(http_status: Option<u16>, error_code: &str) -> bool {
    let code = error_code.trim().to_ascii_lowercase();
    if matches!(
        code.as_str(),
        "cancelled"
            | "offline"
            | "sha256_mismatch"
            | "invalid_url"
            | "disk_full"
            | "forbidden"
            | "not_found"
    ) {
        return false;
    }
    // A 2xx answer means the transfer failed after the server replied, like any network failure.
    if let Some(status) = http_status.filter(|status| !(200..300).contains(status)) {
        return status == 408 || status == 429 || status >= 500;
    }
    true
}

#[derive(Debug, Clone)]
pub(super) struct TrackedDownload {
    generation: u64,
    pub(super) spec: DownloadSpec,
    pub(super) status: DownloadStatus,
    /// The commit that set `Verifying` ended in an I/O error, so nothing is verifying any more.
    commit_errored: bool,
    queued_at_ms: i64,
    last_emitted_ms: i64,
    last_emitted_bps: u64,
}

#[derive(Debug, Default)]
pub(super) struct CoordinatorInner {
    next_generation: u64,
    pub(super) tasks: HashMap<String, TrackedDownload>,
    /// Active destination path -> `task_id` index to deduplicate concurrent transfers to the same file.
    active_by_final_path: HashMap<String, String>,
    last_queued_ms: i64,
}

/// Thread-safe, pure-Rust download state machine & orphan sweep planner (ADR-009).
pub struct DownloadCoordinator {
    policy: DownloadRetryPolicy,
    inner: Mutex<CoordinatorInner>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<DownloadCoordinator>();
};

impl Default for DownloadCoordinator {
    fn default() -> Self {
        Self::new()
    }
}

impl DownloadCoordinator {
    pub fn new() -> Self {
        Self::with_retry_policy(DownloadRetryPolicy::default())
    }

    pub fn with_retry_policy(policy: DownloadRetryPolicy) -> Self {
        Self {
            policy,
            inner: Mutex::new(CoordinatorInner::default()),
        }
    }

    /// Registers a [`DownloadSpec`], deduplicating any non-terminal transfer already targeting
    /// the same `task_id` or `final_path`.
    pub fn enqueue(&self, spec: DownloadSpec, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        if let Some(existing) = guard.tasks.get(&spec.task_id)
            && !existing.status.state.is_terminal()
        {
            return Ok(existing.status.clone());
        }
        if let Some(active_id) = guard.active_by_final_path.get(&spec.final_path).cloned()
            && let Some(existing) = guard.tasks.get(&active_id)
            && !existing.status.state.is_terminal()
        {
            return Ok(existing.status.clone());
        }

        let status = DownloadStatus {
            task_id: spec.task_id.clone(),
            kind: spec.kind,
            state: DownloadState::Pending,
            bytes_done: 0,
            bytes_total: spec.expected_bytes,
            attempt: 0,
            retry_after_ms: None,
            error_code: None,
            error_message: None,
            final_path: spec.final_path.clone(),
            updated_at_ms: now_ms,
        };
        guard.next_generation = guard.next_generation.wrapping_add(1);
        let generation = guard.next_generation;
        let queued_at_ms = now_ms.max(guard.last_queued_ms.saturating_add(1));
        guard.last_queued_ms = queued_at_ms;
        guard
            .active_by_final_path
            .insert(spec.final_path.clone(), spec.task_id.clone());
        guard.tasks.insert(
            spec.task_id.clone(),
            TrackedDownload {
                generation,
                spec,
                status: status.clone(),
                commit_errored: false,
                queued_at_ms,
                last_emitted_ms: i64::MIN / 2,
                last_emitted_bps: 0,
            },
        );
        Ok(status)
    }

    /// Enqueues every spec in a [`DownloadPlan`].
    pub fn enqueue_plan(
        &self,
        plan: &DownloadPlan,
        now_ms: i64,
    ) -> BayaanResult<Vec<DownloadStatus>> {
        let mut out = Vec::with_capacity(plan.specs.len());
        for spec in &plan.specs {
            out.push(self.enqueue(spec.clone(), now_ms)?);
        }
        Ok(out)
    }

    /// Marks `task_id` as actively `Downloading`, incrementing `attempt`.
    pub fn mark_started(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        if tracked.status.state.is_terminal() {
            return Ok(tracked.status.clone());
        }
        tracked.status.state = DownloadState::Downloading;
        tracked.status.attempt = tracked.status.attempt.saturating_add(1);
        tracked.status.retry_after_ms = None;
        tracked.status.error_code = None;
        tracked.status.error_message = None;
        tracked.status.updated_at_ms = now_ms;
        Ok(tracked.status.clone())
    }

    /// Records byte progress from the platform HTTP executor, coalescing emissions at
    /// 10 Hz (`100 ms`) OR `>= 2%` (`200 bps`) progress change (FFI_SPEC §3.7).
    ///
    /// Returns `Some(DownloadStatus)` when listeners should be notified, or `None` when throttled.
    pub fn on_progress(
        &self,
        task_id: &str,
        bytes_done: u64,
        bytes_total: Option<u64>,
        now_ms: i64,
    ) -> BayaanResult<Option<DownloadStatus>> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        if tracked.status.state.is_terminal() {
            return Ok(None);
        }

        let effective_total = bytes_total.or(tracked.spec.expected_bytes);
        tracked.status.state = DownloadState::Downloading;
        tracked.status.bytes_done = bytes_done;
        tracked.status.bytes_total = effective_total;
        tracked.status.updated_at_ms = now_ms;

        let current_bps = effective_total
            .filter(|&t| t > 0)
            .map_or(0, |t| bytes_done.saturating_mul(10_000) / t)
            .min(10_000);
        let elapsed_ms = now_ms.saturating_sub(tracked.last_emitted_ms);
        let delta_bps = current_bps.abs_diff(tracked.last_emitted_bps);
        let is_complete_bytes = effective_total.is_some_and(|t| t > 0 && bytes_done >= t);

        if elapsed_ms >= PROGRESS_MIN_INTERVAL_MS
            || delta_bps >= PROGRESS_MIN_DELTA_BPS
            || is_complete_bytes
        {
            tracked.last_emitted_ms = now_ms;
            tracked.last_emitted_bps = current_bps;
            Ok(Some(tracked.status.clone()))
        } else {
            Ok(None)
        }
    }

    /// Verifies the staged `.part` file, promotes it atomically on success (or removes it on
    /// corruption), and updates task state to `Completed` or `Failed`.
    ///
    /// If `cancel()` ran before or concurrently while the coordinator mutex was released for
    /// filesystem I/O, this method never resurrects the task to `Completed`, cleans up any
    /// newly committed file on disk, and returns the `Cancelled` status with a non-commit action.
    /// Only a cancel, a terminal failure or a newer enqueue discards the file; a pause, resume or
    /// late transfer callback that lands during verification does not. A verification that fails
    /// after the transfer was started again leaves the new transfer alone.
    ///
    /// On an I/O error the task stays `Verifying` until the host reports it with
    /// [`Self::on_failed`], or the user pauses or cancels it.
    pub fn on_completed(
        &self,
        task_id: &str,
        header_expected_bytes: Option<u64>,
        now_ms: i64,
    ) -> BayaanResult<(DownloadCommitAction, DownloadStatus)> {
        self.on_completed_with_commit(task_id, now_ms, |spec| {
            commit_staged_file_atomic(spec, header_expected_bytes)
        })
    }

    pub(super) fn on_completed_with_commit<F>(
        &self,
        task_id: &str,
        now_ms: i64,
        commit_fn: F,
    ) -> BayaanResult<(DownloadCommitAction, DownloadStatus)>
    where
        F: FnOnce(&DownloadSpec) -> BayaanResult<DownloadCommitAction>,
    {
        let (spec, expected_gen) = {
            let mut guard = self.lock()?;
            let (state, part_path, final_path, status, generation, spec) = {
                let tracked = guard
                    .tasks
                    .get_mut(task_id)
                    .ok_or_else(|| not_found_task(task_id))?;
                let state = tracked.status.state;
                if state.is_terminal() {
                    (
                        state,
                        tracked.spec.part_path.clone(),
                        tracked.spec.final_path.clone(),
                        tracked.status.clone(),
                        tracked.generation,
                        tracked.spec.clone(),
                    )
                } else {
                    tracked.status.state = DownloadState::Verifying;
                    tracked.commit_errored = false;
                    tracked.status.updated_at_ms = now_ms;
                    (
                        state,
                        tracked.spec.part_path.clone(),
                        tracked.spec.final_path.clone(),
                        tracked.status.clone(),
                        tracked.generation,
                        tracked.spec.clone(),
                    )
                }
            };

            if state == DownloadState::Cancelled {
                let active_owns_path = guard.active_by_final_path.contains_key(&final_path);
                drop(guard);
                if !active_owns_path {
                    let _ = std::fs::remove_file(&part_path);
                }
                return Ok((
                    DownloadCommitAction::DeleteCorruptAndFail {
                        part_path,
                        reason: "operation cancelled".to_owned(),
                    },
                    status,
                ));
            }
            if state.is_terminal() {
                let action = match state {
                    DownloadState::Completed => DownloadCommitAction::AlreadyComplete {
                        final_path,
                        verified_bytes: status.bytes_done,
                    },
                    _ => DownloadCommitAction::DeleteCorruptAndFail {
                        part_path,
                        reason: status
                            .error_message
                            .clone()
                            .unwrap_or_else(|| "download already terminated".to_owned()),
                    },
                };
                return Ok((action, status));
            }
            (spec, generation)
        };

        // Run filesystem I/O & SHA-256 verification outside the coordinator lock.
        let commit_result = commit_fn(&spec);

        let mut guard = self.lock()?;
        let committed = matches!(
            commit_result,
            Ok(DownloadCommitAction::CommitAtomicRename { .. }
                | DownloadCommitAction::AlreadyComplete { .. })
        );
        let still_live_same_gen = guard.tasks.get(task_id).is_some_and(|t| {
            t.generation == expected_gen
                && (t.status.state == DownloadState::Verifying
                    || (committed && !t.status.state.is_terminal()))
        });
        if !still_live_same_gen {
            let active_owns_path = guard.active_by_final_path.contains_key(&spec.final_path);
            let newer_completed_same_path = guard.tasks.values().any(|t| {
                t.spec.final_path == spec.final_path
                    && t.status.state == DownloadState::Completed
                    && !(t.status.task_id == task_id && t.generation == expected_gen)
            });
            let cancelled_status = match guard.tasks.get(task_id) {
                Some(t) if t.generation == expected_gen => t.status.clone(),
                _ => DownloadStatus {
                    task_id: task_id.to_owned(),
                    kind: spec.kind,
                    state: DownloadState::Cancelled,
                    bytes_done: 0,
                    bytes_total: spec.expected_bytes,
                    attempt: 0,
                    retry_after_ms: None,
                    error_code: Some("cancelled".to_owned()),
                    error_message: Some("operation cancelled".to_owned()),
                    final_path: spec.final_path.clone(),
                    updated_at_ms: now_ms,
                },
            };
            drop(guard);

            // Remove any newly promoted file on disk so a concurrent cancel leaves zero orphans.
            if !newer_completed_same_path
                && let Ok(DownloadCommitAction::CommitAtomicRename { ref final_path, .. }) =
                    commit_result
            {
                let _ = std::fs::remove_file(final_path);
            }
            if !active_owns_path {
                let _ = std::fs::remove_file(&spec.part_path);
            }

            return Ok((
                DownloadCommitAction::DeleteCorruptAndFail {
                    part_path: spec.part_path,
                    reason: "operation cancelled".to_owned(),
                },
                cancelled_status,
            ));
        }

        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        tracked.commit_errored = commit_result.is_err();
        let action = commit_result?;
        match &action {
            DownloadCommitAction::CommitAtomicRename { verified_bytes, .. }
            | DownloadCommitAction::AlreadyComplete { verified_bytes, .. } => {
                tracked.status.state = DownloadState::Completed;
                tracked.status.bytes_done = *verified_bytes;
                tracked.status.bytes_total = Some(*verified_bytes);
                tracked.status.retry_after_ms = None;
                tracked.status.error_code = None;
                tracked.status.error_message = None;
            }
            DownloadCommitAction::DeleteCorruptAndFail { reason, .. } => {
                tracked.status.state = DownloadState::Failed;
                tracked.status.error_code = Some("verification_failed".to_owned());
                tracked.status.error_message = Some(reason.clone());
            }
        }
        tracked.status.updated_at_ms = now_ms;
        let final_path = tracked.spec.final_path.clone();
        let status = tracked.status.clone();
        if guard
            .active_by_final_path
            .get(&final_path)
            .map(String::as_str)
            == Some(task_id)
        {
            guard.active_by_final_path.remove(&final_path);
        }
        Ok((action, status))
    }

    /// Records a platform transfer failure and evaluates exponential retry/backoff policy.
    ///
    /// Failures reported for a terminal task are ignored, with one exception: a host that imports
    /// a committed file (translation or tafseer JSON) and cannot use it reports
    /// `import_failed`, which moves a `Completed` task to `Failed` without a retry.
    pub fn on_failed(
        &self,
        task_id: &str,
        http_status: Option<u16>,
        error_code: &str,
        error_message: &str,
        now_ms: i64,
    ) -> BayaanResult<(DownloadRetryDecision, DownloadStatus)> {
        let mut guard = self.lock()?;
        let (decision, final_path, status) = {
            let tracked = guard
                .tasks
                .get_mut(task_id)
                .ok_or_else(|| not_found_task(task_id))?;
            if tracked.status.state == DownloadState::Completed
                && error_code == IMPORT_FAILED_ERROR_CODE
            {
                // The destination path was already released when the task completed.
                tracked.status.state = DownloadState::Failed;
                tracked.status.bytes_done = 0;
                tracked.status.retry_after_ms = None;
                tracked.status.error_code = Some(error_code.to_owned());
                tracked.status.error_message = Some(error_message.to_owned());
                tracked.status.updated_at_ms = now_ms;
                return Ok((
                    DownloadRetryDecision::GiveUp {
                        reason: error_message.to_owned(),
                    },
                    tracked.status.clone(),
                ));
            }
            if tracked.status.state.is_terminal() {
                let reason = tracked
                    .status
                    .error_message
                    .clone()
                    .unwrap_or_else(|| "download already terminated".to_owned());
                return Ok((
                    DownloadRetryDecision::GiveUp { reason },
                    tracked.status.clone(),
                ));
            }
            let attempt = tracked.status.attempt.max(1);
            let decision = self
                .policy
                .evaluate(attempt, http_status, error_code, error_message);
            match &decision {
                DownloadRetryDecision::Retry { delay_ms, .. } => {
                    tracked.status.state = DownloadState::Pending;
                    tracked.status.retry_after_ms = Some(*delay_ms);
                    tracked.status.error_code = Some(error_code.to_owned());
                    tracked.status.error_message = Some(error_message.to_owned());
                }
                DownloadRetryDecision::GiveUp { reason } => {
                    tracked.status.state = DownloadState::Failed;
                    tracked.status.retry_after_ms = None;
                    tracked.status.error_code = Some(error_code.to_owned());
                    tracked.status.error_message = Some(reason.clone());
                }
            }
            tracked.status.updated_at_ms = now_ms;
            (
                decision,
                tracked.spec.final_path.clone(),
                tracked.status.clone(),
            )
        };
        if matches!(decision, DownloadRetryDecision::GiveUp { .. })
            && guard
                .active_by_final_path
                .get(&final_path)
                .map(String::as_str)
                == Some(task_id)
        {
            guard.active_by_final_path.remove(&final_path);
        }
        Ok((decision, status))
    }

    /// Pauses an active or pending download. A download that is already being verified has
    /// nothing left to pause, so it keeps its `Verifying` status and completes, unless its commit
    /// already ended in an I/O error.
    pub fn pause(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        let verifying = tracked.status.state == DownloadState::Verifying && !tracked.commit_errored;
        if !tracked.status.state.is_terminal() && !verifying {
            tracked.status.state = DownloadState::Paused;
            tracked.status.updated_at_ms = now_ms;
        }
        Ok(tracked.status.clone())
    }

    /// Resumes a paused download back to `Pending` with a fresh retry budget: `attempt` counts
    /// starts, and a start that ended in a pause was not a failure.
    pub fn resume(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        if tracked.status.state == DownloadState::Paused {
            tracked.status.state = DownloadState::Pending;
            tracked.status.attempt = 0;
            tracked.status.retry_after_ms = None;
            tracked.status.error_code = None;
            tracked.status.error_message = None;
            tracked.status.updated_at_ms = now_ms;
        }
        Ok(tracked.status.clone())
    }

    /// Cancels a download, releasing its destination lock and returning `Cancelled` status.
    pub fn cancel(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let (final_path, part_path, status) = {
            let tracked = guard
                .tasks
                .get_mut(task_id)
                .ok_or_else(|| not_found_task(task_id))?;
            tracked.status.state = DownloadState::Cancelled;
            tracked.status.retry_after_ms = None;
            tracked.status.error_code = Some("cancelled".to_owned());
            tracked.status.error_message = Some("operation cancelled".to_owned());
            tracked.status.updated_at_ms = now_ms;
            (
                tracked.spec.final_path.clone(),
                tracked.spec.part_path.clone(),
                tracked.status.clone(),
            )
        };
        if guard
            .active_by_final_path
            .get(&final_path)
            .map(String::as_str)
            == Some(task_id)
        {
            guard.active_by_final_path.remove(&final_path);
        }
        drop(guard);
        let _ = std::fs::remove_file(part_path);
        Ok(status)
    }

    /// Returns the latest status snapshot for `task_id`.
    pub fn status(&self, task_id: &str) -> BayaanResult<Option<DownloadStatus>> {
        let guard = self.lock()?;
        Ok(guard.tasks.get(task_id).map(|t| t.status.clone()))
    }

    /// Returns the [`DownloadSpec`] registered for `task_id`.
    pub fn spec(&self, task_id: &str) -> BayaanResult<Option<DownloadSpec>> {
        let guard = self.lock()?;
        Ok(guard.tasks.get(task_id).map(|t| t.spec.clone()))
    }

    /// When `task_id` was queued. A later download always has a later time, even within the same
    /// millisecond, so these times also give the order.
    pub fn queued_at_ms(&self, task_id: &str) -> BayaanResult<Option<i64>> {
        let guard = self.lock()?;
        Ok(guard.tasks.get(task_id).map(|t| t.queued_at_ms))
    }

    /// Returns all tracked task statuses sorted by `task_id`.
    pub fn list_tasks(&self) -> BayaanResult<Vec<DownloadStatus>> {
        let guard = self.lock()?;
        let mut out: Vec<DownloadStatus> = guard.tasks.values().map(|t| t.status.clone()).collect();
        out.sort_by(|a, b| a.task_id.cmp(&b.task_id));
        Ok(out)
    }

    pub(super) fn lock(&self) -> BayaanResult<std::sync::MutexGuard<'_, CoordinatorInner>> {
        self.inner.lock().map_err(|_| BayaanError::IoError {
            message: "download coordinator mutex poisoned".to_owned(),
        })
    }
}

fn not_found_task(task_id: &str) -> BayaanError {
    BayaanError::NotFound {
        entity: "download_task".to_owned(),
        key: task_id.to_owned(),
    }
}
