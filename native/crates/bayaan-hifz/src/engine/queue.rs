//! Second-look checks: queueing suspects, promoting them and failing them open.

use super::*;

#[derive(Debug, Clone, PartialEq, Eq)]
pub(super) enum PendingCheckKind {
    /// Single-word check (`MistakeKind::Wrong` or single `MistakeKind::Omitted`).
    Word(MistakeKind),
    /// Added-word insertion check (`v1/checkMark.ts::checkAddedMark`, `insertion_score`).
    Added,
    /// Multi-word skipped-passage check (`v1/checkMark.ts::checkSkippedMark`, `skip_gain`).
    SkippedPassage { word_indices: Vec<u32> },
}

impl PendingCheckKind {
    pub(super) fn is_added(&self) -> bool {
        matches!(self, Self::Added)
    }
}

#[derive(Debug, Clone)]
pub(super) struct PendingJudgeCheck {
    pub(super) check_id: u64,
    pub(super) word_index: u32,
    pub(super) pass: JudgePass,
    pub(super) kind: PendingCheckKind,
    pub(super) slice_start_sample: usize,
    pub(super) slice_end_sample: usize,
    pub(super) hold_limit_sample: usize,
    pub(super) requested_at_ms: u64,
    pub(super) first_per_letter: Option<f64>,
}

#[derive(Debug, Clone)]
pub(super) struct DeferredJudgeCheck {
    pub(super) event: MistakeEvent,
    pub(super) kind: PendingCheckKind,
    pub(super) ready_at_sample: usize,
    pub(super) wait_past_word0: bool,
    pub(super) created_at_ms: u64,
}

impl HifzPipeline {
    /// Expires any pending Pass-1 or Pass-2 judge checks whose age `>= CHECK_TIMEOUT_MS` (2000 ms),
    /// failing open for confirmed suspects so timeouts never hide real mistakes (and cleanly
    /// releasing borderline `unsure` suspects).
    ///
    /// NOTE: `deferred_checks` (waiting for trailing audio `hold_seconds`, `skipped.after_seconds`
    /// = 4 s, or `first_word.wait_seconds` = 8 s BEFORE waking `quran-asr-small`) are NOT killed at
    /// `CHECK_TIMEOUT_MS = 2000`; instead they are promoted to `quran-asr-small` once their own
    /// audio wait budget elapses so the second-look judge always gets to cancel false positives!
    pub fn expire_timed_out_checks(&mut self, now_ms: u64) -> StepDiff {
        if self.use_external_clock {
            self.clock_ms = self.clock_ms.max(now_ms);
        }
        // Promote any deferred checks whose audio wait window has already elapsed so the
        // second-look model actually runs on them (e.g. if mic paused before `ready_at_sample`).
        let mut promoted_words = Vec::new();
        let mut promoted_reqs = Vec::new();
        if !self.deferred_checks.is_empty() {
            let hold_budget_ms =
                (self.follower_constants.second_judge.hold_seconds * 1000.0).round() as u64 + 1_500;
            let skipped_budget_ms =
                (self.v1_constants.skipped.after_seconds * 1000.0).round() as u64 + 1_500;
            let first_word_budget_ms =
                (self.v1_constants.first_word.wait_seconds * 1000.0).round() as u64 + 1_500;
            let any_overdue = self.deferred_checks.iter().any(|d| {
                let budget = if d.wait_past_word0 {
                    first_word_budget_ms
                } else if matches!(d.kind, PendingCheckKind::SkippedPassage { .. }) {
                    skipped_budget_ms
                } else {
                    hold_budget_ms
                };
                now_ms.saturating_sub(d.created_at_ms) >= budget
            });
            if any_overdue {
                self.promote_deferred_judge_checks(&mut promoted_words, &mut promoted_reqs, true);
                promoted_words = self.on_the_page(promoted_words);
            }
        }
        let mut expired_checks = Vec::new();
        let mut i = 0;
        while i < self.pending_checks.len() {
            if now_ms.saturating_sub(self.pending_checks[i].requested_at_ms) >= CHECK_TIMEOUT_MS {
                expired_checks.push(self.pending_checks.remove(i));
            } else {
                i += 1;
            }
        }
        if expired_checks.is_empty() {
            return StepDiff {
                word_updates: promoted_words,
                new_mistakes: self.take_new_mistakes(),
                judge_requests: promoted_reqs,
                restarted_at: None,
                summary: self.summary(),
            };
        }
        self.ev_scratch.clear();
        for check in expired_checks {
            self.judge_stats.timeouts += 1;
            self.fail_open_or_release_soft(check.word_index, &check.kind);
        }
        let mut diff = self.apply_events();
        for u in promoted_words {
            if !diff.word_updates.iter().any(|w| w.index == u.index) {
                diff.word_updates.push(u);
            }
        }
        diff.judge_requests.extend(promoted_reqs);
        diff
    }

    /// Fails open every still-pending judge check AND any remaining held aligner suspects
    /// (used on end-of-take teardown after `finish()` and the `V1_SETTLE_CHECKS_MS` settle window
    /// so no final-word mistake is ever silently dropped).
    pub fn fail_open_all_pending(&mut self) -> StepDiff {
        let deferred: Vec<DeferredJudgeCheck> = std::mem::take(&mut self.deferred_checks);
        let remaining: Vec<PendingJudgeCheck> = std::mem::take(&mut self.pending_checks);
        self.ev_scratch.clear();
        for d in deferred {
            self.fail_open_or_release_soft(d.event.index, &d.kind);
        }
        for check in remaining {
            self.fail_open_or_release_soft(check.word_index, &check.kind);
        }
        let extra = self.aligner.confirm_all_held(&mut self.ev_scratch);
        self.judge_stats.failed_open = self
            .judge_stats
            .failed_open
            .saturating_add(u32::try_from(extra).unwrap_or(u32::MAX));
        self.apply_events()
    }

    pub(super) fn enqueue_suspects_from_events(&mut self) {
        if !self.check_mistakes {
            return;
        }
        let suspects: Vec<MistakeEvent> = self
            .ev_scratch
            .iter()
            .filter_map(|e| match *e {
                AlignEvent::Suspect(m) => Some(m),
                _ => None,
            })
            .collect();
        if suspects.is_empty() {
            return;
        }

        // Group contiguous runs of `>= 2` `Omitted` suspects into `SkippedPassage` checks
        // (`v1/checkMark.ts::checkSkippedMark`), keeping single `Omitted`, `Wrong`, and `Added`
        // as individual checks.
        let mut work_items: Vec<(MistakeEvent, PendingCheckKind)> = Vec::new();
        let mut idx_i = 0;
        while idx_i < suspects.len() {
            let m = suspects[idx_i];
            if m.kind == MistakeKind::Omitted {
                let mut run_indices = vec![m.index];
                let mut j = idx_i + 1;
                while j < suspects.len()
                    && suspects[j].kind == MistakeKind::Omitted
                    && suspects[j].index == *run_indices.last().unwrap_or(&0) + 1
                {
                    run_indices.push(suspects[j].index);
                    j += 1;
                }
                if run_indices.len() >= 2 {
                    work_items.push((
                        m,
                        PendingCheckKind::SkippedPassage {
                            word_indices: run_indices,
                        },
                    ));
                } else {
                    work_items.push((m, PendingCheckKind::Word(MistakeKind::Omitted)));
                }
                idx_i = j;
            } else if m.kind == MistakeKind::Added {
                work_items.push((m, PendingCheckKind::Added));
                idx_i += 1;
            } else {
                work_items.push((m, PendingCheckKind::Word(m.kind)));
                idx_i += 1;
            }
        }

        let written = self.frontend.ring.written() as usize;
        let audio_s = written as f64 / SAMPLE_RATE as f64;
        let judge_now_ms = self.judge_clock_ms();

        for (m, kind) in work_items {
            let is_added = kind.is_added();
            if self
                .deferred_checks
                .iter()
                .any(|d| d.event.index == m.index && d.kind.is_added() == is_added)
            {
                continue;
            }
            let global = self.aligner.first_global() + m.index;
            let at = self.reference.word_ref(global).map(|w| WordPlace {
                surah: w.surah,
                ayah: w.ayah,
                word: w.word_in_ayah,
            });
            let t_from_frames = self.frontend.ctc_frame_to_s(m.end_frame.saturating_add(1));
            // In real live streaming (`t_from_frames <= audio_s` and PCM has been pushed), wait
            // `holdSeconds` (or `skipped.afterSeconds` for skipped passages) before slicing so the
            // judge sees trailing context after the word (`v1/session.ts:220-225`). When synthetic
            // tests pump CTC frames ahead of PCM (`t_from_frames > audio_s` or `written == 0`),
            // slice immediately (`ready_at_sample = 0`).
            let ready_at_sample = if written == 0 || t_from_frames > audio_s + 0.05 {
                0
            } else {
                let target_s = match &kind {
                    PendingCheckKind::SkippedPassage { .. } => {
                        let base_t = at
                            .and_then(|p| self.previous_place(p))
                            .and_then(|prev| {
                                self.word_times_s
                                    .get(&(prev.surah, prev.ayah, prev.word))
                                    .map(|&(_, to_s)| to_s)
                            })
                            .unwrap_or(t_from_frames);
                        (base_t + self.v1_constants.skipped.after_seconds).min(audio_s + 2.0)
                    }
                    PendingCheckKind::Word(_) | PendingCheckKind::Added => {
                        let base_t = at
                            .map(|p| self.mark_time_s(p, t_from_frames))
                            .unwrap_or(t_from_frames)
                            .min(audio_s);
                        base_t + self.follower_constants.second_judge.hold_seconds
                    }
                };
                (target_s * SAMPLE_RATE as f64).round().max(0.0) as usize
            };
            let wait_past_word0 = written > 0
                && t_from_frames <= audio_s + 0.05
                && !is_added
                && at.is_some_and(|p| self.may_open_with_basmala(p.surah, p.ayah, p.word));

            self.deferred_checks.push(DeferredJudgeCheck {
                event: m,
                kind,
                ready_at_sample,
                wait_past_word0,
                created_at_ms: judge_now_ms,
            });
        }
    }

    pub(super) fn promote_deferred_judge_checks(
        &mut self,
        word_updates: &mut Vec<WordState>,
        out: &mut Vec<JudgeRequest>,
        force_now: bool,
    ) {
        if !self.check_mistakes || self.deferred_checks.is_empty() {
            return;
        }
        let written = self.frontend.ring.written() as usize;
        let oldest = self.frontend.ring.oldest() as usize;
        let audio_s = written as f64 / SAMPLE_RATE as f64;
        let audio_now_ms = self.audio_clock_ms();
        let judge_now_ms = self.judge_clock_ms();
        let first_word_wait_ms =
            (self.v1_constants.first_word.wait_seconds * 1000.0).round() as u64;
        let cursor = self.aligner.cursor();
        // A held word stays `Current`, so the cursor alone does not show that later words were read.
        let last_heard = (0..self.aligner.word_count())
            .rev()
            .find(|&w| self.aligner.status(w) == WordStatus::Revealed)
            .unwrap_or(0);

        let mut ready_items: Vec<(MistakeEvent, PendingCheckKind)> = Vec::new();
        let mut i = 0;
        while i < self.deferred_checks.len() {
            let d = &self.deferred_checks[i];
            let audio_ready = force_now || written == 0 || written >= d.ready_at_sample;
            let basmala_ready = force_now
                || !d.wait_past_word0
                || cursor.max(last_heard) > d.event.index as usize
                || judge_now_ms.saturating_sub(d.created_at_ms) >= first_word_wait_ms;
            if audio_ready && basmala_ready {
                let item = self.deferred_checks.remove(i);
                ready_items.push((item.event, item.kind));
            } else {
                i += 1;
            }
        }
        if ready_items.is_empty() {
            return;
        }

        // Hard suspects take the queue's places before borderline ones.
        ready_items.sort_by_key(|(m, kind)| self.is_borderline_check(m.index, kind));

        let mut immediate_fail_open: Vec<(u32, PendingCheckKind)> = Vec::new();
        let mut auto_cancelled_added: Vec<u32> = Vec::new();

        for (m, kind) in ready_items {
            self.judge_stats.wakes += 1;
            let global = self.aligner.first_global() + m.index;
            let Some(wref) = self.reference.word_ref(global) else {
                immediate_fail_open.push((m.index, kind));
                continue;
            };
            if judge::is_engine_split(wref.surah, wref.ayah)
                || self.reference.letters(global).is_empty()
            {
                immediate_fail_open.push((m.index, kind));
                continue;
            }
            let at = WordPlace {
                surah: wref.surah,
                ayah: wref.ayah,
                word: wref.word_in_ayah,
            };

            // `v1/checkMark.ts:296-301`: Before a basmala/isti'adha-eligible first word,
            // an added-word suspect is automatically cancelled without waking the judge.
            if matches!(kind, PendingCheckKind::Added)
                && self.may_open_with_basmala(at.surah, at.ayah, at.word)
            {
                self.judge_stats.cancelled += 1;
                auto_cancelled_added.push(m.index);
                continue;
            }

            // Validate required context words for `Added` before enforcing queue / slicing.
            if matches!(kind, PendingCheckKind::Added) {
                let ctx_words = self.v1_constants.added.context_words.max(1);
                let Some(left_end) = self.previous_place(at) else {
                    immediate_fail_open.push((m.index, kind));
                    continue;
                };
                if self.words_around(left_end, ctx_words, false).is_empty()
                    || self.words_around(at, ctx_words, true).is_empty()
                {
                    immediate_fail_open.push((m.index, kind));
                    continue;
                }
            }

            // Enforce CHECK_QUEUE_CAP = 4: a waiting borderline check makes way for a hard suspect
            // (`secondLook/checkWord.ts::enqueue`), otherwise overflow fails open immediately. The
            // newest one goes, as the judge may already be working on the oldest.
            let is_added = kind.is_added();
            let waiting_pass1 = self
                .pending_checks
                .iter()
                .filter(|c| {
                    c.pass == JudgePass::FirstPass
                        && !(c.word_index == m.index && c.kind.is_added() == is_added)
                })
                .count();
            if waiting_pass1 >= CHECK_QUEUE_CAP {
                self.judge_stats.dropped_queue_full += 1;
                let make_way = if self.is_borderline_check(m.index, &kind) {
                    None
                } else {
                    self.pending_checks.iter().rposition(|c| {
                        c.pass == JudgePass::FirstPass
                            && self.is_borderline_check(c.word_index, &c.kind)
                    })
                };
                let Some(pos) = make_way else {
                    immediate_fail_open.push((m.index, kind));
                    continue;
                };
                let released = self.pending_checks.remove(pos);
                immediate_fail_open.push((released.word_index, released.kind));
            }

            let t_from_frames = self.frontend.ctc_frame_to_s(m.end_frame.saturating_add(1));
            let fallback_t = if t_from_frames > 0.0 && t_from_frames <= audio_s {
                t_from_frames
            } else {
                audio_s
            };
            let t = self.mark_time_s(at, fallback_t).min(audio_s);

            let (start_sample, end_sample, hold_limit) = match &kind {
                PendingCheckKind::SkippedPassage { word_indices } => {
                    let Some(left_end) = self.previous_place(at) else {
                        immediate_fail_open.push((m.index, kind));
                        continue;
                    };
                    let left_time = self
                        .word_times_s
                        .get(&(left_end.surah, left_end.ayah, left_end.word))
                        .copied()
                        .or_else(|| {
                            if m.index > 0 {
                                self.aligner
                                    .word_frames((m.index - 1) as usize)
                                    .map(|(sf, ef)| {
                                        (
                                            self.frontend.ctc_frame_to_s(sf),
                                            self.frontend.ctc_frame_to_s(ef.saturating_add(1)),
                                        )
                                    })
                            } else {
                                None
                            }
                        });
                    let Some((left_from_s, left_to_s)) = left_time else {
                        immediate_fail_open.push((m.index, kind));
                        continue;
                    };
                    let ctx_words = self.v1_constants.skipped.context_words.max(1);
                    if self.words_around(left_end, ctx_words, false).is_empty()
                        || self.words_around(at, ctx_words, true).is_empty()
                        || self.went_on_candidates(at, word_indices).is_empty()
                    {
                        immediate_fail_open.push((m.index, kind));
                        continue;
                    }
                    let sr = SAMPLE_RATE as f64;
                    let end = written.min(
                        ((left_to_s + self.v1_constants.skipped.after_seconds) * sr)
                            .round()
                            .max(0.0) as usize,
                    );
                    let max_slice = (f64::from(judge::rule::SLICE_SECONDS) * sr).round() as usize;
                    let start = (((left_from_s - self.v1_constants.skipped.before_seconds) * sr)
                        .round()
                        .max(0.0) as usize)
                        .max(end.saturating_sub(max_slice))
                        .max(oldest);
                    (start, end, end)
                }
                PendingCheckKind::Word(_) | PendingCheckKind::Added => {
                    let slice = {
                        let places = PipelinePlaces {
                            reference: &self.reference,
                            aligner: &self.aligner,
                            frontend: &self.frontend,
                            ayah_entered: &self.ayah_entered_s,
                        };
                        judge::judge_slice(
                            &places,
                            wref.surah,
                            wref.ayah,
                            t,
                            written,
                            &self.follower_constants.second_judge,
                        )
                    };
                    let start = slice.start.max(oldest);
                    let end = slice.end.min(written);
                    // NOTE: Do NOT expand `start` backward by `first_word.wait_seconds` (8 s):
                    // `judge_word_full` enforces `FIRST_WITHIN_FRAMES = 50` (2.0 s) from `start`
                    // when `left` is empty (`j == 0`), so expanding `start` backward into leading
                    // silence pushed word 0 past frame 50 and caused false confirmations (`checkMark.ts:221`).
                    let hold =
                        judge::heard_at_hold(t, self.follower_constants.second_judge.hold_seconds)
                            .max(end);
                    (start, end, hold)
                }
            };

            if end_sample.saturating_sub(start_sample) < SAMPLE_RATE / 4 {
                immediate_fail_open.push((m.index, kind));
                continue;
            }

            let mut audio = Vec::new();
            let actual_start =
                self.frontend
                    .ring
                    .copy_f32(start_sample as u64, end_sample as u64, &mut audio)
                    as usize;
            let feats = fbank::compute_offline(&audio, false);
            let frames = (feats.len() / NUM_BINS) as u32;
            if (frames as usize) < MIN_MEL_FRAMES {
                immediate_fail_open.push((m.index, kind));
                continue;
            }

            let check_id = self.next_check_id;
            self.next_check_id = self.next_check_id.saturating_add(1);
            self.pending_checks
                .retain(|c| !(c.word_index == m.index && c.kind.is_added() == is_added));
            self.pending_checks.push(PendingJudgeCheck {
                check_id,
                word_index: m.index,
                pass: JudgePass::FirstPass,
                kind,
                slice_start_sample: actual_start,
                slice_end_sample: end_sample,
                hold_limit_sample: hold_limit,
                requested_at_ms: judge_now_ms,
                first_per_letter: None,
            });

            out.push(JudgeRequest {
                check_id,
                is_added,
                pass: JudgePass::FirstPass,
                word_index: m.index,
                surah: wref.surah,
                ayah: wref.ayah,
                word_in_ayah: wref.word_in_ayah,
                fbank_features: feats,
                fbank_frames: frames,
                timeout_ms: CHECK_TIMEOUT_MS,
            });
        }

        if !auto_cancelled_added.is_empty() {
            let mut cancel_events = Vec::new();
            for idx in auto_cancelled_added {
                self.aligner.dismiss_kind(idx, true, &mut cancel_events);
            }
            if !cancel_events.is_empty() {
                self.session
                    .apply(&cancel_events, audio_now_ms, word_updates);
            }
        }

        if !immediate_fail_open.is_empty() {
            let mut fo_events = Vec::new();
            for (idx, kind) in immediate_fail_open {
                if self.is_borderline_check(idx, &kind) {
                    self.judge_stats.cancelled += 1;
                    self.aligner.dismiss_kind(idx, false, &mut fo_events);
                    continue;
                }
                self.judge_stats.failed_open += 1;
                match kind {
                    PendingCheckKind::Word(_) => {
                        self.aligner.confirm_kind(idx, false, &mut fo_events);
                    }
                    PendingCheckKind::Added => {
                        self.aligner.confirm_kind(idx, true, &mut fo_events);
                    }
                    PendingCheckKind::SkippedPassage { word_indices } => {
                        fail_open_skip(&mut self.aligner, &word_indices, &mut fo_events);
                    }
                }
            }
            self.session.apply(&fo_events, audio_now_ms, word_updates);
        }
    }
}
