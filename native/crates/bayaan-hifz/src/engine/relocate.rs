//! Leaving a locked passage: relocating, rolling the window and dropping the lock.

use super::*;

impl HifzPipeline {
    pub(super) fn record_recent_locked_tokens(&mut self) {
        let Some(ff) = self.free_follow.as_mut() else {
            return;
        };
        for &t in &self.tok_scratch {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            if let Some(last) = ff.recent_tokens.last_mut()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end_frame) <= 3
            {
                last.end_frame = t.end_frame;
                last.conf = last.conf.max(t.conf);
                continue;
            }
            ff.recent_tokens.push(t);
        }
        if ff.recent_tokens.len() > MAX_RECENT_LOCKED_TOKENS {
            let drop = ff.recent_tokens.len() - MAX_RECENT_LOCKED_TOKENS;
            ff.recent_tokens.drain(..drop);
        }
    }

    /// Evaluates whole-Quran relocation while locked in free-recitation mode when local alignment
    /// has degraded (`tracker.js:1267-1297` parity). Never relocates to an ayah within 2 ayahs of
    /// the current locked cursor (those belong to the local aligner), never relocates to bare
    /// Basmala `(1, 1)`, and requires decisive separation & improvement over local cost.
    pub(super) fn try_relocate_locked(&mut self, force_commit: bool) -> Option<StepDiff> {
        let current_loc = self.session.current_verse_location()?;
        let local_avg_cost = self.aligner.last_avg_cost();
        let pending_len = self.aligner.pending_hyp_len();
        let (recent_tokens, hint, page_ayat, index, hide_text, enable_second_look) = {
            let ff = self.free_follow.as_ref()?;
            if ff.recent_tokens.len() < 10 {
                return None;
            }
            (
                ff.recent_tokens.clone(),
                ff.hint,
                ff.page_ayat.clone(),
                Arc::clone(&ff.index),
                ff.hide_text,
                ff.enable_second_look,
            )
        };

        let all_ids: Vec<u8> = recent_tokens.iter().map(|t| t.id).collect();
        let candidate_lens = [
            pending_len.clamp(10, all_ids.len().min(48)),
            28usize.min(all_ids.len()),
            18usize.min(all_ids.len()),
            12usize.min(all_ids.len()),
        ];

        type RelocMatch = ((u16, u16), u16, usize, f32, usize);
        let mut best_match: Option<RelocMatch> = None;
        for &tail_len in &candidate_lens {
            if tail_len < 10 || tail_len > all_ids.len() {
                continue;
            }
            let base_idx = all_ids.len() - tail_len;
            let raw_tail = &all_ids[base_idx..];
            let (after_open, basmala_start, _) = self.strip_opening_phrases(raw_tail);
            let slice_offset = base_idx + after_open;
            let search_slice = &all_ids[slice_offset..];
            if search_slice.len() < 8 {
                continue;
            }
            let ranked = index.rank_for_acquire_with_opening(
                &self.reference,
                search_slice,
                hint,
                &page_ayat,
                basmala_start.is_some(),
            );
            let Some(top) = ranked.first() else {
                continue;
            };
            // Never relocate onto bare Basmala `(1, 1)` without `1:2` continuation.
            if top.surah == 1
                && top.ayah == 1
                && !(top.active_surah == 1
                    && top.active_ayah == 2
                    && top.active_matched_indices.len() >= 2)
            {
                continue;
            }
            // Nearby ayahs (`same surah && |delta| <= 2`) stay with the local aligner.
            let is_near = top.surah == current_loc.0 && top.ayah.abs_diff(current_loc.1) <= 2;
            if is_near {
                continue;
            }
            let enough_words =
                top.matched_indices.len() >= 2 || (top.total_words <= 2 && top.confidence >= 0.75);
            if !enough_words
                || top.confidence < FREE_RELOCATE_CONFIDENCE
                || top.start_ref > 3
                || !self.is_clear_winner(&ranked, false)
            {
                continue;
            }
            // Destination must decisively outperform the degraded local alignment.
            let dest_cost = 1.0 - top.confidence;
            if dest_cost + 0.18 >= local_avg_cost {
                continue;
            }
            let (dest_ayah, replay_idx) = if top.surah == 1
                && top.ayah == 2
                && let Some(b_rel) = basmala_start
            {
                ((1, 1), base_idx + b_rel)
            } else {
                ((top.surah, top.ayah), slice_offset)
            };
            let start_word = if top.start_ref <= 2 || dest_ayah == (1, 1) {
                0
            } else {
                top.matched_indices.first().copied().unwrap_or(0)
            };
            let replace = best_match
                .as_ref()
                .is_none_or(|prev| top.confidence > prev.3);
            if replace {
                best_match = Some((
                    dest_ayah,
                    start_word,
                    replay_idx,
                    top.confidence,
                    search_slice.len(),
                ));
            }
        }

        let Some((dest_ayah, start_word, replay_idx, conf, slice_len)) = best_match else {
            if let Some(ff) = self.free_follow.as_mut() {
                ff.relocate_candidate = None;
                ff.relocate_streak = 0;
            }
            return None;
        };

        let streak = if let Some(ff) = self.free_follow.as_mut() {
            if ff.relocate_candidate == Some(dest_ayah) {
                ff.relocate_streak = ff.relocate_streak.saturating_add(1);
            } else {
                ff.relocate_candidate = Some(dest_ayah);
                ff.relocate_streak = 1;
            }
            ff.relocate_streak
        } else {
            1
        };

        let should_commit = streak >= 2
            || (slice_len >= 12 && conf >= FREE_RELOCATE_STRONG_CONFIDENCE)
            || (force_commit && conf >= FREE_RELOCATE_CONFIDENCE + 0.02);
        if !should_commit {
            return None;
        }

        let replay = recent_tokens.get(replay_idx..).unwrap_or(&[]);
        if let Some(ff) = self.free_follow.as_mut() {
            ff.relocate_candidate = None;
            ff.relocate_streak = 0;
            ff.pending_basmala_tokens.clear();
            ff.recent_tokens = replay.to_vec();
        }
        let mut diff =
            self.lock_onto_ayah(dest_ayah, start_word, replay, hide_text, enable_second_look);
        diff.restarted_at = Some(0);
        Some(diff)
    }

    pub(super) fn is_near_free_follow_window_end(&self) -> bool {
        if self.free_follow.is_none() || self.acquire.is_some() {
            return false;
        }
        let n = self.aligner.word_count();
        if n == 0 {
            return false;
        }
        let end_global = self.aligner.first_global() + n as u32;
        if end_global >= self.reference.word_count() as u32 {
            return false;
        }
        let settled = self.aligner.settled();
        let remaining = n.saturating_sub(settled);
        let margin = FREE_FOLLOW_EXTEND_MARGIN_WORDS.min(n / 2).max(1);
        settled > 0 && remaining <= margin
    }

    /// Automatically extends a locked free-recitation follow-along session onto the next Quran
    /// window when `aligner.settled()` nears or reaches the end of the current 60-ayah / 1,500-word
    /// window, archiving prior progress and replaying any pending hypothesis tail so tracking
    /// never freezes across long continuous recitations.
    pub(super) fn maybe_extend_free_follow_window(&mut self) -> Option<StepDiff> {
        if !self.is_near_free_follow_window_end() {
            return None;
        }
        let n = self.aligner.word_count();
        let first_global = self.aligner.first_global();
        let end_global = first_global + n as u32;
        let settled = self.aligner.settled();
        let remaining = n.saturating_sub(settled);

        // If we still have comfortable runway (> 8 words) and second-look checks are in flight,
        // wait briefly so the judge can finalize them naturally before rolling the window.
        if remaining > 8 && (!self.pending_checks.is_empty() || !self.deferred_checks.is_empty()) {
            return None;
        }

        let (target_ayah, start_word_in_ayah) = if settled < n {
            let wref = self.reference.word_ref(first_global + settled as u32)?;
            if self.first_take_ayah == Some((wref.surah, wref.ayah)) {
                return None;
            }
            ((wref.surah, wref.ayah), wref.word_in_ayah)
        } else {
            let wref = self.reference.word_ref(end_global)?;
            ((wref.surah, wref.ayah), 0)
        };

        // Finalize any still-open judge checks on the outgoing window before archiving so real
        // mistakes near the boundary are preserved (while soft-held suspects release cleanly).
        if !self.deferred_checks.is_empty() || !self.pending_checks.is_empty() {
            let closed = self.fail_open_all_pending();
            self.unreported.extend(closed.new_mistakes);
        }

        let pending_tokens = self.aligner.pending_hyp_tokens();
        let (hide_text, enable_second_look) = self
            .free_follow
            .as_ref()
            .map(|f| (f.hide_text, f.enable_second_look))
            .unwrap_or((self.session.is_hide_text(), false));
        if let Some(ff) = self.free_follow.as_mut() {
            ff.relocate_candidate = None;
            ff.relocate_streak = 0;
        }
        Some(self.lock_onto_ayah(
            target_ayah,
            start_word_in_ayah,
            &pending_tokens,
            hide_text,
            enable_second_look,
        ))
    }

    /// Drops lock cleanly back into `"Finding your place…"` acquiring state after tracking loss
    /// or a mid-take Surah-boundary Basmala.
    ///
    /// After a tracking loss the passage is archived at once, cancelling the untrustworthy
    /// pending suspects from the misfit window
    /// (`RecitationTrackingService.ts::dropWhatTheReaderLeftBehind`). After a basmala it stays in
    /// place until the next lock, so that its checks can still be answered.
    pub(super) fn drop_lock_to_acquire(&mut self, basmala_start: Option<usize>) -> StepDiff {
        let saw_basmala = basmala_start.is_some();
        let (hide_text, enable_second_look, mut seed_tokens) =
            if let Some(ff) = self.free_follow.as_mut() {
                ff.relocate_candidate = None;
                ff.relocate_streak = 0;
                ff.pending_basmala_tokens.clear();
                let seed = if let Some(start) = basmala_start {
                    let slice_start = start.min(ff.recent_tokens.len());
                    let basmala_toks = ff.recent_tokens[slice_start..].to_vec();
                    ff.recent_tokens.clear();
                    basmala_toks
                } else {
                    let keep = ff.recent_tokens.len().min(24);
                    let start = ff.recent_tokens.len() - keep;
                    ff.recent_tokens[start..].to_vec()
                };
                (ff.hide_text, ff.enable_second_look, seed)
            } else {
                (self.session.is_hide_text(), false, Vec::new())
            };
        seed_tokens.extend(self.istiadha.take());

        if !saw_basmala {
            self.archive_current_session();
            let align_cfg = AlignerConfig {
                check_mistakes: self.check_mistakes,
                hold_for_judge: self.check_mistakes && enable_second_look,
                resolve_on_restart: self.v1_constants.restart.on,
                ..AlignerConfig::default()
            };
            self.aligner = Aligner::new(Arc::clone(&self.reference), 0, 0, align_cfg);
            self.session = HifzSession::new_follow(&self.reference, 0, 0, hide_text);
            self.session
                .set_revealed_through(self.take_archive.revealed_through);
            self.ayah_entered_s.clear();
            self.word_times_s.clear();
            self.timeline_path.clear();
            self.deferred_checks.clear();
            self.pending_checks.clear();
            self.first_take_ayah = None;
        }
        self.acquire = Some(AcquireState {
            buffered_tokens: seed_tokens,
            saw_basmala,
            peeks: Vec::new(),
        });
        // The apps clear the page on this diff and read nothing else in it, so mistakes not yet
        // reported stay for the next one.
        StepDiff {
            word_updates: Vec::new(),
            new_mistakes: Vec::new(),
            judge_requests: Vec::new(),
            restarted_at: None,
            summary: self.summary(),
        }
    }
}
