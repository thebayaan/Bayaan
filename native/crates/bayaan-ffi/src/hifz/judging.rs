//! Second-look judging and dismissed mistakes.

use bayaan_models::BayaanError;

use super::engine::FfiHifzEngine;
use super::{
    FfiHifzJudgeStats, FfiHifzJudgeStep, FfiHifzMistakeLogEntry, FfiHifzStepDiff,
    FfiHifzStepDiffLe, decode_f32_le,
};

#[uniffi::export]
impl FfiHifzEngine {
    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) as packed LE
    /// `f32` bytes for `word_index`. If Pass 2 padded-look is required, the returned
    /// `diff.judge_requests` carries the `FfiHifzJudgePass::PaddedWord` request.
    pub fn submit_judge_logits_le(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .diff
            .into())
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` packed LE `f32`) and returns
    /// structured diagnostics (`answer`, `per_letter`, `start_frame`, `end_frame`, and any Pass-2
    /// `padded_request`).
    pub fn submit_judge_logits_step_le(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzJudgeStep, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .into())
    }

    /// Explicit wall-clock variant of [`submit_judge_logits_step_le`].
    pub fn submit_judge_logits_step_le_at(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
        now_ms: u64,
    ) -> Result<FfiHifzJudgeStep, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .into())
    }

    /// Discriminator-aware Pass-1 `quran-asr-small` judge submission using `(check_id, is_added)`
    /// from [`FfiHifzJudgeRequestLe`] so coexisting `(word_index, Word)` + `(word_index, Added)`
    /// checks never collide and stale post-timeout/post-restart/post-dismissal replies are ignored.
    pub fn submit_judge_logits_step_for_check_le(
        &self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
        now_ms: u64,
    ) -> Result<FfiHifzJudgeStep, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(now_ms);
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_for_check_at(
                word_index, check_id, is_added, &log_probs, frames, wall_ms,
            )
            .into())
    }

    /// Submits Pass-2 padded-look `quran-asr-small` judge output (`[frames, 31]` packed LE `f32`)
    /// for `word_index` and evaluates `cancel_keeps(Some(per_letter), Some(inner_gap))` with the
    /// exact `inner_gap <= -3.34` threshold.
    pub fn submit_padded_judge_logits_le(
        &self,
        word_index: u32,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .submit_padded_judge_logits(word_index, &log_probs, frames)
            .into())
    }

    /// Discriminator-aware Pass-2 padded-look submission using `check_id` from the Pass-2
    /// [`FfiHifzJudgeRequestLe`] so late post-timeout/post-restart/post-dismissal Pass-2 replies
    /// are cleanly ignored as "too late to count".
    pub fn submit_padded_judge_logits_for_check_le(
        &self,
        word_index: u32,
        check_id: u64,
        log_probs_f32_le: Vec<u8>,
        frames: u32,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let log_probs = decode_f32_le(&log_probs_f32_le, "log_probs_f32_le")?;
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .submit_padded_judge_logits_for_check(word_index, check_id, &log_probs, frames)
            .into())
    }

    /// Expires any pending `secondLook` checks older than `CHECK_TIMEOUT_MS` (2000 ms) using
    /// fail-open semantics (`checkWord.ts`).
    pub fn tick_judge_timeouts_le(
        &self,
        elapsed_ms: u64,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        guard.sync_caller_clock(elapsed_ms);
        let pipe = guard.follow_mut()?;
        Ok(pipe.expire_timed_out_checks(elapsed_ms).into())
    }

    /// Fails open every currently pending `secondLook` check and any remaining held suspects
    /// (e.g. after `finish_session_le` and the `V1_SETTLE_CHECKS_MS` settle window).
    pub fn fail_open_all_pending_judges_le(&self) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.fail_open_all_pending().into())
    }

    /// Returns 2-pass `secondLook` verification statistics for the active follow-along take.
    pub fn judge_stats(&self) -> Result<FfiHifzJudgeStats, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(FfiHifzJudgeStats::from_core(
            pipe.judge_stats(),
            pipe.pending_judge_count(),
        ))
    }

    /// Fails open when the judge model times out or is unavailable, returning packed LE diff.
    pub fn judge_fail_open_le(&self, word_index: u32) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.judge_fail_open(word_index).into())
    }

    /// Fails open a single specific pending judge check identified by `(word_index, check_id,
    /// is_added)` without disturbing coexisting opposite-kind checks on the same word.
    pub fn judge_fail_open_for_check_le(
        &self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe
            .judge_fail_open_for_check(word_index, check_id, is_added)
            .into())
    }

    /// Dismisses a live mistake mark ("I read it correctly") in the active follow-along take.
    pub fn dismiss_mistake(&self, word_index: u32) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.dismiss_mistake(word_index).into())
    }

    /// Dismisses a live mistake mark ("I read it correctly") filtered strictly by `added`
    /// (`true` for an `Added` gap mark, `false` for a regular `Wrong`/`Omitted` mark), never
    /// collapsing coexisting marks on the same word and never marking them `.corrected`.
    pub fn dismiss_mistake_with_kind(
        &self,
        word_index: u32,
        added: bool,
    ) -> Result<FfiHifzStepDiffLe, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.dismiss_mistake_with_kind(word_index, added).into())
    }

    /// Returns all mistakes explicitly dismissed by the reader during the active follow-along
    /// take (for persisting `result: .dismissed` rows in `RecitationLog` v4).
    pub fn dismissed_mistakes(&self) -> Result<Vec<FfiHifzMistakeLogEntry>, BayaanError> {
        let guard = self.lock_state()?;
        let pipe = guard.follow_ref()?;
        Ok(pipe
            .dismissed_mistakes()
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Legacy `Vec<f32>` judge entrypoint retained for transitional compatibility.
    /// Prefer [`submit_judge_logits_step_le`] on hot paths.
    pub fn submit_judge_logits(
        &self,
        word_index: u32,
        log_probs: Vec<f32>,
        frames: u32,
    ) -> Result<FfiHifzStepDiff, BayaanError> {
        let mut guard = self.lock_state()?;
        let wall_ms = guard.wall_clock.stamp_now_ms();
        Ok(guard
            .follow_mut()?
            .submit_judge_logits_step_at(word_index, &log_probs, frames, wall_ms)
            .diff
            .into())
    }

    /// Legacy non-LE fail-open entrypoint retained for transitional compatibility.
    /// Prefer [`judge_fail_open_le`] on hot paths.
    pub fn judge_fail_open(&self, word_index: u32) -> Result<FfiHifzStepDiff, BayaanError> {
        let mut guard = self.lock_state()?;
        let pipe = guard.follow_mut()?;
        Ok(pipe.judge_fail_open(word_index).into())
    }
}
