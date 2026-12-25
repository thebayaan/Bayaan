//! The PCM, CTC logits and end-of-take steps.

use super::*;

impl HifzPipeline {
    /// Pushes raw 16 kHz mono `i16` PCM samples from the microphone at monotonic wall clock `now_ms`.
    pub fn push_pcm_at(&mut self, pcm: &[i16], now_ms: u64) -> PcmStep {
        self.set_clock_ms(now_ms);
        self.push_pcm(pcm)
    }

    /// Pushes raw 16 kHz mono `i16` PCM samples from the microphone.
    ///
    /// Runs VAD, gates fbank extraction during long silences, expires any timed-out second-look
    /// checks (`>= CHECK_TIMEOUT_MS`), and packs any complete `[1, 45, 80]` Tilawa windows.
    pub fn push_pcm(&mut self, pcm: &[i16]) -> PcmStep {
        let fe = self.frontend.push_pcm(pcm);
        let mut word_updates = Vec::new();
        let mut judge_requests = Vec::new();

        if self.acquire.is_some() {
            // While acquiring in free-recitation mode, NEVER prematurely lock bare Basmala onto
            // Al-Fatihah `(1, 1)` on a breath pause — almost every reciter pauses briefly after
            // saying Basmala before reciting any Surah (e.g. As-Saffat `37:1`, Al-Ma'idah `5:1`).
            return PcmStep {
                level: fe.level,
                is_speech: fe.is_speech,
                snr_db: fe.snr_db,
                fbank_windows: fe.fbank_windows,
                window_count: fe.window_count,
                word_updates,
                judge_requests,
            };
        }

        if fe.triggered_pause {
            // Before settling pending aligner tokens on a pause in free-recitation mode, check
            // whether the pending tokens actually belong to a different Surah (relocate!) or are
            // severely mismatched (drop lock cleanly) rather than spraying false mistakes!
            if self.free_follow.is_some()
                && self.aligner.pending_hyp_len() >= 10
                && self.aligner.last_avg_cost() > 0.48
            {
                if let Some(reloc_diff) = self.try_relocate_locked(true) {
                    word_updates = reloc_diff.word_updates;
                    judge_requests = reloc_diff.judge_requests;
                    self.unreported.extend(reloc_diff.new_mistakes);
                    return PcmStep {
                        level: fe.level,
                        is_speech: fe.is_speech,
                        snr_db: fe.snr_db,
                        fbank_windows: fe.fbank_windows,
                        window_count: fe.window_count,
                        word_updates,
                        judge_requests,
                    };
                }
                if self.aligner.last_avg_cost() > 0.56 && self.aligner.last_exact_fraction() < 0.44
                {
                    let _ = self.drop_lock_to_acquire(None);
                    return PcmStep {
                        level: fe.level,
                        is_speech: fe.is_speech,
                        snr_db: fe.snr_db,
                        fbank_windows: fe.fbank_windows,
                        window_count: fe.window_count,
                        word_updates,
                        judge_requests,
                    };
                }
            }
            self.ev_scratch.clear();
            self.flush_pending_basmala_into_aligner();
            let held = self.istiadha.release(&self.reference, &self.aligner);
            self.aligner.push_tokens(&held, &mut self.ev_scratch);
            self.aligner.on_pause(&mut self.ev_scratch);
            let audio_ms = self.audio_clock_ms();
            self.record_timeline_events(audio_ms);
            self.session
                .apply(&self.ev_scratch, audio_ms, &mut word_updates);
            self.enqueue_suspects_from_events();
            self.promote_deferred_judge_checks(&mut word_updates, &mut judge_requests, true);
            self.correct_reread_marks();
            if let Some(roll_diff) = self.maybe_extend_free_follow_window() {
                word_updates = roll_diff.word_updates;
                judge_requests = roll_diff.judge_requests;
                self.unreported.extend(roll_diff.new_mistakes);
            }
        } else if !self.deferred_checks.is_empty() {
            self.promote_deferred_judge_checks(&mut word_updates, &mut judge_requests, false);
        }

        let judge_now_ms = self.judge_clock_ms();
        let expired = self.expire_timed_out_checks(judge_now_ms);
        for u in expired.word_updates {
            if !word_updates.iter().any(|w| w.index == u.index) {
                word_updates.push(u);
            }
        }
        judge_requests.extend(expired.judge_requests);
        self.unreported.extend(expired.new_mistakes);
        let audio_ms = self.audio_clock_ms();
        self.session.tick(audio_ms, &mut word_updates);

        PcmStep {
            level: fe.level,
            is_speech: fe.is_speech,
            snr_db: fe.snr_db,
            fbank_windows: fe.fbank_windows,
            window_count: fe.window_count,
            word_updates,
            judge_requests,
        }
    }

    /// Feeds one Tilawa ONNX `log_probs` output tensor (`[rows, 38]` flattened) at monotonic
    /// wall clock `now_ms`.
    pub fn push_ctc_logits_at(&mut self, log_probs: &[f32], now_ms: u64) -> StepDiff {
        self.set_clock_ms(now_ms);
        self.push_ctc_logits(log_probs)
    }

    /// Feeds one Tilawa ONNX `log_probs` output tensor (`[rows, 38]` flattened) into the CTC
    /// decoder, aligner and session (or whole-Quran free-recitation acquirer until locked),
    /// returning the minimal UI diff.
    pub fn push_ctc_logits(&mut self, log_probs: &[f32]) -> StepDiff {
        self.tok_scratch.clear();
        self.ctc.push_window(log_probs, &mut self.tok_scratch);
        if self.acquire.is_some() {
            self.ingest_acquire_tokens();
            return self
                .try_acquire_lock(false)
                .unwrap_or_else(|| self.noop_step_diff());
        }
        self.tok_scratch = self
            .istiadha
            .push(&self.tok_scratch, &self.reference, &self.aligner);
        let prev_loc = if self.free_follow.is_some() {
            self.session.current_verse_location()
        } else {
            None
        };
        let at_expected_basmala = matches!(prev_loc, Some((1, 1, _)) | Some((27, 30, _)));
        let mut align_tokens: Option<Vec<DecodedToken>> = None;
        if self.free_follow.is_some() && !self.tok_scratch.is_empty() {
            self.record_recent_locked_tokens();
            // 1. Mid-take Basmala while locked (e.g. reader finished a Surah or switched Surahs
            //    and said Basmala): check BEFORE `aligner.push_tokens` so `try_restart` cannot
            //    snap back to passage index 0 (`1:1`) and wipe earlier ayahs (`tracker.js:1236-1247`).
            //    Skip when currently positioned on `1:1` (reciting Fatihah's opening Basmala) or
            //    `27:30` (the only non-1:1 ayah in the Quran containing Basmala).
            if !at_expected_basmala
                && let Some(basmala_start) = self.recent_tail_ends_with_basmala()
            {
                // What was said before it still belongs to the passage being left.
                let from = self
                    .free_follow
                    .as_ref()
                    .and_then(|ff| ff.recent_tokens.get(basmala_start))
                    .map(|t| t.start_frame);
                self.ev_scratch.clear();
                if let Some(from) = from {
                    self.aligner.close_before(from, &mut self.ev_scratch);
                }
                let mut diff = self.apply_events();
                // Left for the next diff, as in `drop_lock_to_acquire`.
                self.unreported = std::mem::take(&mut diff.new_mistakes);
                self.drop_lock_to_acquire(Some(basmala_start));
                diff.summary = self.summary();
                return diff;
            }
            if !at_expected_basmala {
                let to_align = self.filter_or_hold_basmala_prefix();
                if to_align.is_empty() {
                    return self.noop_step_diff();
                }
                align_tokens = Some(to_align);
            }
            // Safety rollover BEFORE feeding incoming tokens if the previous window already hit
            // `settled >= word_count` (ensuring `aligner.rs:777` never discards incoming tokens).
            if self.aligner.word_count() > 0
                && self.aligner.settled() >= self.aligner.word_count()
                && let Some(roll_diff) = self.maybe_extend_free_follow_window()
            {
                self.unreported.extend(roll_diff.new_mistakes);
            }
        }
        self.ev_scratch.clear();
        if let Some(ref toks) = align_tokens {
            self.aligner.push_tokens(toks, &mut self.ev_scratch);
        } else {
            self.aligner
                .push_tokens(&self.tok_scratch, &mut self.ev_scratch);
        }
        if self.free_follow.is_some() {
            if at_expected_basmala
                && !matches!(
                    self.session.current_verse_location(),
                    Some((1, 1, _)) | Some((27, 30, _))
                )
                && let Some(ff) = self.free_follow.as_mut()
            {
                ff.recent_tokens.clear();
            }
            // 2. Local fit degraded (`pending_hyp_len >= 10 && avg_cost > 0.45`): run whole-Quran
            //    relocation search alongside local alignment (`tracker.js:1267-1303`).
            if self.aligner.pending_hyp_len() >= 10 && self.aligner.last_avg_cost() > 0.45 {
                if let Some(reloc_diff) = self.try_relocate_locked(false) {
                    return reloc_diff;
                }
                if !self.is_near_free_follow_window_end() && self.aligner.is_severely_mismatched() {
                    self.ev_scratch.clear();
                    return self.drop_lock_to_acquire(None);
                }
            } else if self.aligner.last_avg_cost() <= 0.40
                && let Some(ff) = self.free_follow.as_mut()
            {
                ff.relocate_candidate = None;
                ff.relocate_streak = 0;
            }
        }
        let mut diff = self.apply_events();
        // Handed over after a window roll, so their indices count in the passage then on the page.
        self.unreported = std::mem::take(&mut diff.new_mistakes);
        if let Some(roll_diff) = self.maybe_extend_free_follow_window() {
            return roll_diff;
        }
        diff.new_mistakes = self.take_new_mistakes();
        diff
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (mirrors Tilawa `end()`).
    /// Idempotent; returns `(flat_windows, window_count)`.
    pub fn drain_tail_windows(&mut self) -> (Vec<f32>, u32) {
        self.frontend.drain_tail_windows(self.ctc.frames() as usize)
    }

    /// Finalises the session at monotonic wall clock `now_ms`.
    pub fn finish_at(&mut self, now_ms: u64) -> StepDiff {
        self.set_clock_ms(now_ms);
        self.finish()
    }

    /// Finalises the session (flushes CTC, settles any open aligner words, promotes any
    /// hold-deferred judge checks immediately) and returns the final diff + summary.
    pub fn finish(&mut self) -> StepDiff {
        self.tok_scratch.clear();
        self.ctc.finish(&mut self.tok_scratch);
        if self.acquire.is_some() {
            if !self.tok_scratch.is_empty() {
                self.ingest_acquire_tokens();
            }
            let Some(lock_diff) = self.try_acquire_lock(true) else {
                return self.noop_step_diff();
            };
            // Locked on finish: finalize the newly created aligner & promote all deferred checks.
            self.ev_scratch.clear();
            self.aligner.finish(&mut self.ev_scratch);
            let mut diff = self.apply_events_inner(Some(true));
            diff.word_updates = self.session.snapshot();
            // Replaying the buffered speech may already have woken the judge.
            let mut judge_requests = lock_diff.judge_requests;
            judge_requests.append(&mut diff.judge_requests);
            judge_requests.retain(|r| self.pending_checks.iter().any(|c| c.check_id == r.check_id));
            diff.judge_requests = judge_requests;
            diff.new_mistakes.splice(0..0, lock_diff.new_mistakes);
            return diff;
        }
        self.ev_scratch.clear();
        self.flush_pending_basmala_into_aligner();
        let mut tail = self
            .istiadha
            .push(&self.tok_scratch, &self.reference, &self.aligner);
        tail.extend(self.istiadha.release(&self.reference, &self.aligner));
        self.aligner.push_tokens(&tail, &mut self.ev_scratch);
        self.aligner.finish(&mut self.ev_scratch);
        self.apply_events_inner(Some(true))
    }

    // ── Whole-Quran Free-Recitation Acquire / Relocate / Unlock Helpers ─────
}
