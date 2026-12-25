//! Second-look answers: the judge logits for a pending check.

use super::*;

impl HifzPipeline {
    fn find_pending_first_pass(
        &self,
        word_index: u32,
        check_id: Option<u64>,
        is_added: Option<bool>,
    ) -> Option<usize> {
        if let Some(id) = check_id.filter(|&id| id != 0) {
            return self.pending_checks.iter().position(|c| {
                c.check_id == id
                    && c.word_index == word_index
                    && c.pass == JudgePass::FirstPass
                    && is_added.is_none_or(|added| c.kind.is_added() == added)
            });
        }
        if let Some(added) = is_added {
            return self.pending_checks.iter().position(|c| {
                c.word_index == word_index
                    && c.pass == JudgePass::FirstPass
                    && c.kind.is_added() == added
            });
        }
        // Legacy call without discriminator: strictly filter `FirstPass` so a Pass-1 result can
        // never hijack a coexisting `PaddedWord` check, preferring non-`Added` when both coexist.
        self.pending_checks
            .iter()
            .position(|c| {
                c.word_index == word_index && c.pass == JudgePass::FirstPass && !c.kind.is_added()
            })
            .or_else(|| {
                self.pending_checks
                    .iter()
                    .position(|c| c.word_index == word_index && c.pass == JudgePass::FirstPass)
            })
    }

    fn find_pending_padded(&self, word_index: u32, check_id: Option<u64>) -> Option<usize> {
        if let Some(id) = check_id.filter(|&id| id != 0) {
            return self.pending_checks.iter().position(|c| {
                c.check_id == id && c.word_index == word_index && c.pass == JudgePass::PaddedWord
            });
        }
        self.pending_checks
            .iter()
            .position(|c| c.word_index == word_index && c.pass == JudgePass::PaddedWord)
    }

    pub(super) fn remove_pending_by_id(&mut self, check_id: u64) {
        if let Some(pos) = self
            .pending_checks
            .iter()
            .position(|c| c.check_id == check_id)
        {
            self.pending_checks.remove(pos);
        }
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) with explicit
    /// `(check_id, is_added)` discrimination at monotonic wall clock `now_ms`.
    pub fn submit_judge_logits_step_for_check_at(
        &mut self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
        log_probs: &[f32],
        frames: u32,
        now_ms: u64,
    ) -> JudgeStep {
        self.set_clock_ms(now_ms);
        self.submit_judge_logits_step_inner(
            word_index,
            Some(check_id),
            Some(is_added),
            log_probs,
            frames,
        )
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) with explicit
    /// `(check_id, is_added)` discrimination.
    pub fn submit_judge_logits_step_for_check(
        &mut self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
        log_probs: &[f32],
        frames: u32,
    ) -> JudgeStep {
        self.submit_judge_logits_step_inner(
            word_index,
            Some(check_id),
            Some(is_added),
            log_probs,
            frames,
        )
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) at monotonic
    /// wall clock `now_ms`.
    pub fn submit_judge_logits_step_at(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
        now_ms: u64,
    ) -> JudgeStep {
        self.set_clock_ms(now_ms);
        self.submit_judge_logits_step(word_index, log_probs, frames)
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) for `word_index`
    /// and returns the full [`JudgeStep`] (including any Pass-2 `padded_request`).
    ///
    /// Decision flow (exact `develop-ref` `v1/checkMark.ts` + `secondLook/{checkWord,judge}.ts` parity):
    /// - Stale answers ("too late to count" — no matching `FirstPass` entry after timeout, restart,
    ///   dismissal, or prior resolution) return a clean no-op [`JudgeStep`] with zero mutations.
    /// - `Added`: runs `judge::insertion_score` with `v1_constants.added` (`keep_gain`, `repeat_slack`,
    ///   `context_words`), cancelling straight-on readings and repeats.
    /// - `SkippedPassage`: runs `judge::skip_gain` across `went_on_candidates` with
    ///   `v1_constants.skipped` (`keep_gain`, `words_ahead`, `max_ayat`, `context_words`).
    /// - `Word` (`Wrong` / single `Omitted`):
    ///   1. Corrupt row (`corrupt_row`) or missing audio/letters -> fail open (confirm mark).
    ///   2. Tries `openings_before` (`[]`, `basmala`, `ISTIADHA`, `ISTIADHA + basmala`) on eligible
    ///      first words and picks the highest `exact` reading.
    ///   3. `Answer::Fits && (Omitted || interior)` -> cancel suspect (dismiss -> `Revealed`).
    ///   4. `Answer::Wrong | Answer::Absent` -> confirm mark immediately (no Pass 2).
    ///   5. Otherwise (`Answer::Neither` or non-interior `Wrong` with `Answer::Fits`):
    ///      - `start_frame < 0` -> fail open (confirm mark).
    ///      - `per_letter <= -6.0` (`keep_first_per_letter`) -> confirm mark immediately (no Pass 2).
    ///      - word has `< 3` Arabic letters (`LEAST_LETTERS`) -> cancel suspect (no inner letter).
    ///      - Otherwise -> slice `[word - 0.3s, word + 0.3s]` + `1.0s` digital silence on each side,
    ///        compute offline log-mel fbank, and emit Pass-2 [`JudgeRequest`] (`JudgePass::PaddedWord`).
    pub fn submit_judge_logits_step(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
    ) -> JudgeStep {
        self.submit_judge_logits_step_inner(word_index, None, None, log_probs, frames)
    }

    fn submit_judge_logits_step_inner(
        &mut self,
        word_index: u32,
        check_id: Option<u64>,
        is_added: Option<bool>,
        log_probs: &[f32],
        frames: u32,
    ) -> JudgeStep {
        let frames_usize = frames as usize;
        let Some(check_pos) = self.find_pending_first_pass(word_index, check_id, is_added) else {
            // "Too late to count": check already timed out, restarted, dismissed, failed open, or
            // transitioned to Pass 2. Never mutate stats/aligner or enqueue a phantom Pass-2 check.
            return self.noop_judge_step();
        };
        let check = self.pending_checks[check_pos].clone();
        let matched_check_id = check.check_id;
        let check_kind = check.kind.clone();

        if judge::corrupt_row(log_probs, frames_usize, judge::VOCAB).is_some() {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        }

        match &check_kind {
            PendingCheckKind::Added => {
                return self.finish_added_check(
                    matched_check_id,
                    word_index,
                    log_probs,
                    frames_usize,
                );
            }
            PendingCheckKind::SkippedPassage { word_indices } => {
                return self.finish_skipped_check(
                    matched_check_id,
                    word_index,
                    word_indices,
                    log_probs,
                    frames_usize,
                );
            }
            PendingCheckKind::Word(_) => {}
        }

        let mistake_kind = match check_kind {
            PendingCheckKind::Word(k) => k,
            _ => MistakeKind::Wrong,
        };

        let global = self.aligner.first_global() + word_index;
        let Some(wref) = self.reference.word_ref(global) else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        };
        if judge::is_engine_split(wref.surah, wref.ayah) {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        }
        let Some((ayah_first, ayah_end)) = self.reference.ayah_word_range(wref.surah, wref.ayah)
        else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        };
        let words: Vec<&[u8]> = (ayah_first..ayah_end)
            .map(|g| self.reference.letters(g))
            .collect();
        let j = usize::from(wref.word_in_ayah);
        let alts = self
            .alternatives
            .alternative_entries_of(wref.surah, wref.ayah, j);

        // Before an eligible first word (`v1/checkMark.ts:234-243`), try `[]`, `basmala`,
        // `ISTIADHA`, and `ISTIADHA + basmala` and keep the reading with highest `exact`.
        let openings = self.openings_before(wref.surah, wref.ayah, wref.word_in_ayah);
        let mut best_judgement: Option<judge::Judgement> = None;
        for opening in &openings {
            let mut combined: Vec<&[u8]> = Vec::with_capacity(opening.len() + words.len());
            combined.extend(opening.iter().map(Vec::as_slice));
            combined.extend_from_slice(&words);
            if let Some(reading) = judge::judge_word_full(
                log_probs,
                frames_usize,
                &combined,
                opening.len() + j,
                &alts,
                JudgeOptions::default(),
            ) {
                let replace = best_judgement
                    .as_ref()
                    .is_none_or(|prev| reading.exact > prev.exact);
                if replace {
                    best_judgement = Some(reading);
                }
            }
        }
        let Some(judgement) = best_judgement else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                Answer::Neither,
                None,
                None,
            );
        };

        self.judge_stats.first_passes += 1;
        let ans =
            judge::answer_with_margin(&judgement, self.follower_constants.second_judge.alt_margin);
        let span = if judgement.start_frame >= 0 && judgement.end_frame >= 0 {
            Some((judgement.start_frame, judgement.end_frame))
        } else {
            None
        };

        // Exact `v1/checkMark.ts:248-251` interior-only `fits` rule:
        // on an ayah's first or last word, `fits` cancels immediately ONLY for `Omitted`;
        // a `Wrong` word at an ayah edge proceeds to the Pass-2 padded-word cancel step.
        let interior = j > 0 && j + 1 < words.len();
        if ans == Answer::Fits && (mistake_kind == MistakeKind::Omitted || interior) {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.cancelled += 1;
            self.ev_scratch.clear();
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_answer_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }
        if matches!(ans, Answer::Absent | Answer::Wrong) {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.shown += 1;
            self.ev_scratch.clear();
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_answer_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }

        let Some((sf, ef)) = span else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                None,
            );
        };
        if judge::scores_far_too_low(
            judgement.per_letter,
            self.follower_constants.cancel.keep_first_per_letter,
        ) {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.shown += 1;
            self.ev_scratch.clear();
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_answer_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }
        let target_len = words.get(j).map_or(0, |w| w.len());
        if target_len < LEAST_LETTERS {
            self.remove_pending_by_id(matched_check_id);
            self.judge_stats.cancelled += 1;
            self.ev_scratch.clear();
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
            return JudgeStep {
                diff: self.apply_answer_events(),
                answer: ans,
                per_letter: Some(judgement.per_letter),
                word_span: span,
                padded_request: None,
            };
        }

        // Pass 2: build padded `[word - 0.3s, word + 0.3s]` + `1.0s` silence request.
        let slice_start_sample = check.slice_start_sample;
        let heard = self.frontend.ring.written() as usize;
        let submitted_end_sample = slice_start_sample
            .saturating_add(frames_usize.saturating_mul(CTC_FRAME_SAMPLES as usize))
            .min(heard);
        let limit_sample = check
            .hold_limit_sample
            .max(check.slice_end_sample)
            .max(submitted_end_sample);
        let slice_start_s = slice_start_sample as f64 / SAMPLE_RATE as f64;
        let word_start_s = slice_start_s + f64::from(sf) * MODEL_FRAME_SECONDS;
        let word_end_s = slice_start_s + f64::from(ef + 1) * MODEL_FRAME_SECONDS;
        let Some(range) = judge::padded_range(
            word_start_s,
            word_end_s,
            limit_sample,
            heard,
            &self.follower_constants.cancel,
        ) else {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        };

        if (range.start as u64) < self.frontend.ring.oldest() {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        }

        let mut cut = Vec::new();
        self.frontend
            .ring
            .copy_f32(range.start as u64, range.end as u64, &mut cut);
        if cut.is_empty() {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        }
        let wave = judge::with_silence(&cut, self.follower_constants.cancel.silence_seconds);
        let feats = fbank::compute_offline(&wave, false);
        let fbank_frames = (feats.len() / NUM_BINS) as u32;
        if (fbank_frames as usize) < MIN_MEL_FRAMES {
            return self.fail_open_step(
                matched_check_id,
                word_index,
                &check_kind,
                ans,
                Some(judgement.per_letter),
                span,
            );
        }

        let now_ms = self.judge_clock_ms();
        let Some(slot) = self
            .pending_checks
            .iter_mut()
            .find(|c| c.check_id == matched_check_id)
        else {
            return self.noop_judge_step();
        };
        slot.pass = JudgePass::PaddedWord;
        slot.first_per_letter = Some(judgement.per_letter);
        slot.requested_at_ms = now_ms;

        let req = JudgeRequest {
            check_id: matched_check_id,
            is_added: false,
            pass: JudgePass::PaddedWord,
            word_index,
            surah: wref.surah,
            ayah: wref.ayah,
            word_in_ayah: wref.word_in_ayah,
            fbank_features: feats,
            fbank_frames,
            timeout_ms: CHECK_TIMEOUT_MS,
        };
        let diff = StepDiff {
            word_updates: Vec::new(),
            new_mistakes: Vec::new(),
            judge_requests: vec![req.clone()],
            restarted_at: None,
            summary: self.summary(),
        };
        JudgeStep {
            diff,
            answer: ans,
            per_letter: Some(judgement.per_letter),
            word_span: span,
            padded_request: Some(req),
        }
    }

    fn finish_added_check(
        &mut self,
        check_id: u64,
        word_index: u32,
        log_probs: &[f32],
        frames: usize,
    ) -> JudgeStep {
        let kind = PendingCheckKind::Added;
        let global = self.aligner.first_global() + word_index;
        let Some(wref) = self.reference.word_ref(global) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let right = WordPlace {
            surah: wref.surah,
            ayah: wref.ayah,
            word: wref.word_in_ayah,
        };
        let Some(left_end) = self.previous_place(right) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let ctx_words = self.v1_constants.added.context_words.max(1);
        let left = self.words_around(left_end, ctx_words, false);
        let after = self.words_around(right, ctx_words, true);
        let Some(score) = judge::insertion_score(log_probs, frames, &left, &after) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };

        self.judge_stats.first_passes += 1;
        self.remove_pending_by_id(check_id);
        self.ev_scratch.clear();

        let keep_gain = self.v1_constants.added.keep_gain;
        let repeat_slack = self.v1_constants.added.repeat_slack;
        if score.gain < keep_gain || score.repeat >= -repeat_slack {
            self.judge_stats.cancelled += 1;
            self.aligner
                .dismiss_kind(word_index, true, &mut self.ev_scratch);
            JudgeStep {
                diff: self.apply_answer_events(),
                answer: Answer::Fits,
                per_letter: Some(score.gain),
                word_span: None,
                padded_request: None,
            }
        } else {
            self.judge_stats.shown += 1;
            self.aligner
                .confirm_kind(word_index, true, &mut self.ev_scratch);
            JudgeStep {
                diff: self.apply_answer_events(),
                answer: Answer::Wrong,
                per_letter: Some(score.gain),
                word_span: None,
                padded_request: None,
            }
        }
    }

    fn confirm_pending_kind(&mut self, word_index: u32, kind: &PendingCheckKind) {
        match kind {
            PendingCheckKind::Word(_) => {
                self.aligner
                    .confirm_kind(word_index, false, &mut self.ev_scratch);
            }
            PendingCheckKind::Added => {
                self.aligner
                    .confirm_kind(word_index, true, &mut self.ev_scratch);
            }
            PendingCheckKind::SkippedPassage { word_indices } => {
                fail_open_skip(&mut self.aligner, word_indices, &mut self.ev_scratch);
            }
        }
    }

    /// True for a check of a word the follower accepted: shown only when the judge confirms it.
    pub(super) fn is_borderline_check(&self, word_index: u32, kind: &PendingCheckKind) -> bool {
        matches!(kind, PendingCheckKind::Word(_)) && self.aligner.is_soft_held(word_index)
    }

    pub(super) fn fail_open_or_release_soft(&mut self, word_index: u32, kind: &PendingCheckKind) {
        if self.is_borderline_check(word_index, kind) {
            self.judge_stats.cancelled += 1;
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
            return;
        }
        self.judge_stats.failed_open += 1;
        self.confirm_pending_kind(word_index, kind);
    }

    pub(super) fn fail_open_step(
        &mut self,
        check_id: u64,
        word_index: u32,
        kind: &PendingCheckKind,
        ans: Answer,
        per_letter: Option<f64>,
        word_span: Option<(i32, i32)>,
    ) -> JudgeStep {
        self.remove_pending_by_id(check_id);
        self.ev_scratch.clear();
        self.fail_open_or_release_soft(word_index, kind);
        JudgeStep {
            diff: self.apply_answer_events(),
            answer: ans,
            per_letter,
            word_span,
            padded_request: None,
        }
    }

    /// Submits Pass-1 `quran-asr-small` judge output (`[frames, 31]` flattened) for `word_index`.
    ///
    /// When Pass 2 is required, the returned [`StepDiff::judge_requests`] carries the Pass-2
    /// [`JudgeRequest`] (`pass == JudgePass::PaddedWord`).
    pub fn submit_judge_logits(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        self.submit_judge_logits_step(word_index, log_probs, frames)
            .diff
    }

    /// Submits Pass-2 padded-look `quran-asr-small` judge output (`[frames, 31]` flattened) for
    /// a specific `check_id` (`word_index`), evaluating `inner_gap <= -3.34` (`cancel_keeps_with`).
    /// Stale responses (no matching `PaddedWord` check) return a clean no-op diff.
    pub fn submit_padded_judge_logits_for_check(
        &mut self,
        word_index: u32,
        check_id: u64,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        self.submit_padded_judge_logits_inner(word_index, Some(check_id), log_probs, frames)
    }

    /// Submits Pass-2 padded-look `quran-asr-small` judge output (`[frames, 31]` flattened) for
    /// `word_index`, evaluating `inner_gap <= -3.34` (`cancel_keeps_with`).
    /// Stale responses (no matching `PaddedWord` check) return a clean no-op diff.
    pub fn submit_padded_judge_logits(
        &mut self,
        word_index: u32,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        self.submit_padded_judge_logits_inner(word_index, None, log_probs, frames)
    }

    fn submit_padded_judge_logits_inner(
        &mut self,
        word_index: u32,
        check_id: Option<u64>,
        log_probs: &[f32],
        frames: u32,
    ) -> StepDiff {
        let frames_usize = frames as usize;
        let Some(pos) = self.find_pending_padded(word_index, check_id) else {
            // "Too late to count": Pass-2 check already timed out, restarted, dismissed, or failed
            // open. Never mutate judge_stats or aligner!
            return self.noop_step_diff();
        };
        let check = self.pending_checks.remove(pos);

        let global = self.aligner.first_global() + word_index;
        let target_letters = self.reference.letters(global);
        if target_letters.is_empty()
            || judge::corrupt_row(log_probs, frames_usize, judge::VOCAB).is_some()
        {
            self.ev_scratch.clear();
            self.fail_open_or_release_soft(word_index, &check.kind);
            return self.apply_answer_events();
        }

        self.judge_stats.padded_looks += 1;
        let gap = judge::inner_gap(log_probs, frames_usize, target_letters);
        let first_per_letter = check.first_per_letter;
        let keep = judge::cancel_keeps_with(first_per_letter, gap, &self.follower_constants.cancel);

        self.ev_scratch.clear();
        if keep {
            self.judge_stats.shown += 1;
            self.aligner
                .confirm_kind(word_index, false, &mut self.ev_scratch);
        } else {
            self.judge_stats.cancelled += 1;
            self.aligner
                .dismiss_kind(word_index, false, &mut self.ev_scratch);
        }
        self.apply_answer_events()
    }

    /// Fails open a single specific pending judge check identified by `(word_index, check_id,
    /// is_added)` without disturbing coexisting checks of the opposite kind or newer restarts.
    /// Stale fail-open calls (no matching pending check) return a clean no-op diff.
    pub fn judge_fail_open_for_check(
        &mut self,
        word_index: u32,
        check_id: u64,
        is_added: bool,
    ) -> StepDiff {
        self.judge_fail_open_inner(word_index, Some(check_id), Some(is_added))
    }

    /// Fails open when the judge model is unavailable, times out, or overflows the queue:
    /// confirms a single matching pending check for `word_index` (preferring non-`Added` if both
    /// coexist) without wiping coexisting opposite-kind checks. Stale calls return a clean no-op.
    pub fn judge_fail_open(&mut self, word_index: u32) -> StepDiff {
        self.judge_fail_open_inner(word_index, None, None)
    }

    fn judge_fail_open_inner(
        &mut self,
        word_index: u32,
        check_id: Option<u64>,
        is_added: Option<bool>,
    ) -> StepDiff {
        let pos = if let Some(id) = check_id.filter(|&id| id != 0) {
            self.pending_checks.iter().position(|c| {
                c.check_id == id
                    && c.word_index == word_index
                    && is_added.is_none_or(|added| c.kind.is_added() == added)
            })
        } else if let Some(added) = is_added {
            self.pending_checks
                .iter()
                .position(|c| c.word_index == word_index && c.kind.is_added() == added)
        } else {
            self.pending_checks
                .iter()
                .position(|c| c.word_index == word_index && !c.kind.is_added())
                .or_else(|| {
                    self.pending_checks
                        .iter()
                        .position(|c| c.word_index == word_index)
                })
        };
        let Some(pos) = pos else {
            return self.noop_step_diff();
        };
        let check = self.pending_checks.remove(pos);
        self.ev_scratch.clear();
        self.fail_open_or_release_soft(check.word_index, &check.kind);
        self.apply_answer_events()
    }
}
