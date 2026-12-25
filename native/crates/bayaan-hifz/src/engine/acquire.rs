//! Finding the place: acquiring it and locking onto an ayah.

use super::*;

/// Persistent whole-Quran free-recitation context retained across lock, relocation, and
/// tracking-loss cycles (`@tilawa/core-v1` `tracker.js` parity).
#[derive(Debug)]
pub(super) struct FreeFollowContext {
    pub(super) index: Arc<IdentifyIndex>,
    pub(super) hint: Option<(u16, u16)>,
    pub(super) page_ayat: Vec<(u16, u16)>,
    pub(super) hide_text: bool,
    pub(super) enable_second_look: bool,
    /// Rolling window of recent decoded tokens while locked (for mid-take Basmala & relocation).
    pub(super) recent_tokens: Vec<DecodedToken>,
    /// Tokens temporarily held while a mid-take Basmala prefix (`بِسْمِ...`) is streaming in, so
    /// `Aligner::try_restart` cannot prematurely snap back to `1:1` and wipe earlier ayahs before
    /// the full Basmala completes (`drop_lock_to_acquire`). Flushed immediately if speech diverges.
    pub(super) pending_basmala_tokens: Vec<DecodedToken>,
    /// Candidate distant `(surah, ayah)` seen while local fit is weak, and consecutive hit streak.
    pub(super) relocate_candidate: Option<(u16, u16)>,
    pub(super) relocate_streak: u8,
}

/// Whole-Quran acquisition state active during Phase 1 ("Finding your place…") of a
/// free-recitation follow-along session before the engine locks (or after lock is lost).
#[derive(Debug)]
pub(super) struct AcquireState {
    pub(super) buffered_tokens: Vec<DecodedToken>,
    /// Set once a leading Basmala was heard so Surah openings (`ayah == 1` and `1:2`) receive a
    /// gentle tie-breaker (`tracker.js::surahStart`).
    pub(super) saw_basmala: bool,
    /// Peeks made meanwhile, as `(revealed before, revealed after)`.
    pub(super) peeks: Vec<(Option<RevealedThrough>, RevealedThrough)>,
}

impl HifzPipeline {
    pub(super) fn ingest_acquire_tokens(&mut self) {
        let Some(acq) = self.acquire.as_mut() else {
            return;
        };
        for &t in &self.tok_scratch {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            if let Some(last) = acq.buffered_tokens.last_mut()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end_frame) <= 3
            {
                last.end_frame = t.end_frame;
                last.conf = last.conf.max(t.conf);
                continue;
            }
            acq.buffered_tokens.push(t);
        }
        if acq.buffered_tokens.len() > MAX_ACQUIRE_TOKENS {
            let drop = acq.buffered_tokens.len() - MAX_ACQUIRE_TOKENS;
            acq.buffered_tokens.drain(..drop);
        }
    }

    pub(super) fn is_clear_winner(
        &self,
        ranked: &[crate::identify::VerifiedSpan],
        finishing: bool,
    ) -> bool {
        let Some(best) = ranked.first() else {
            return false;
        };
        if finishing {
            return true;
        }
        let twins = self.reference.identical_ayat_of(best.surah, best.ayah);
        let second_non_twin = ranked.iter().skip(1).find(|c| {
            (c.surah, c.ayah) != (best.surah, best.ayah) && !twins.contains(&(c.surah, c.ayah))
        });
        second_non_twin.is_none_or(|s| best.tie_score - s.tie_score >= FREE_MIN_SEPARATION)
    }

    pub(super) fn try_acquire_lock(&mut self, finishing: bool) -> Option<StepDiff> {
        let (hyp_ids, saw_basmala_prev, hint, page_ayat, index) = {
            let acq = self.acquire.as_ref()?;
            let ff = self.free_follow.as_ref()?;
            let min_toks = if finishing { 5 } else { 8 };
            if acq.buffered_tokens.len() < min_toks {
                return None;
            }
            (
                acq.buffered_tokens
                    .iter()
                    .map(|t| t.id)
                    .collect::<Vec<u8>>(),
                acq.saw_basmala,
                ff.hint,
                ff.page_ayat.clone(),
                Arc::clone(&ff.index),
            )
        };

        let min_conf = if finishing {
            0.62
        } else {
            FREE_LOCK_CONFIDENCE
        };
        let (after_opening, basmala_start, _saw_istiadha) = self.strip_opening_phrases(&hyp_ids);
        let saw_basmala_any = basmala_start.is_some() || saw_basmala_prev;
        if basmala_start.is_some()
            && let Some(acq) = self.acquire.as_mut()
        {
            acq.saw_basmala = true;
        }

        // Nothing is placed on an isti'adha still being said: `2:67` and `16:98` hold parts of it.
        if !finishing && after_opening == 0 && istiadha::is_being_said(&hyp_ids) {
            return None;
        }

        // Case 1: Leading Isti'adha and/or Basmala matched at the start of the buffer.
        // NEVER lock onto Al-Fatihah `(1, 1)` from bare Basmala alone while listening — wait for
        // either Al-Fatihah `1:2` OR any other Surah/ayah (e.g. As-Saffat `37:1`) to follow!
        if after_opening > 0 {
            let post = &hyp_ids[after_opening..];
            let min_post = if finishing { 5 } else { 7 };
            if post.len() < min_post {
                if finishing && basmala_start.is_some() && page_ayat.contains(&(1, 1)) {
                    return Some(self.complete_acquire_lock((1, 1), 0, basmala_start.unwrap_or(0)));
                }
                return None;
            }

            let mut post_ranked = index.rank_for_acquire_with_opening(
                &self.reference,
                post,
                hint,
                &page_ayat,
                saw_basmala_any,
            );
            let mut sub_offset = 0usize;
            if post_ranked.first().is_none_or(|b| b.confidence < min_conf) {
                for &tail_len in &[28usize, 18usize, 12usize] {
                    if post.len() <= tail_len {
                        continue;
                    }
                    let s_idx = post.len() - tail_len;
                    let tail_ranked = index.rank_for_acquire_with_opening(
                        &self.reference,
                        &post[s_idx..],
                        hint,
                        &page_ayat,
                        saw_basmala_any,
                    );
                    if tail_ranked.first().is_some_and(|b| {
                        b.confidence >= FREE_LOCK_CONFIDENCE + 0.06
                            && b.matched_indices.len() >= 2
                            && b.start_ref <= 3
                    }) {
                        post_ranked = tail_ranked;
                        sub_offset = s_idx;
                        break;
                    }
                }
            }

            let best = post_ranked.first()?;
            if best.confidence < min_conf {
                return None;
            }
            // Repeated Basmala (reader said Basmala twice) still waits for the actual verse.
            if best.surah == 1
                && best.ayah == 1
                && !(best.active_surah == 1
                    && best.active_ayah == 2
                    && best.active_matched_indices.len() >= 2)
            {
                if finishing && page_ayat.contains(&(1, 1)) {
                    return Some(self.complete_acquire_lock((1, 1), 0, basmala_start.unwrap_or(0)));
                }
                return None;
            }
            let enough_words = best.matched_indices.len() >= 2
                || (best.total_words <= 2 && best.confidence >= 0.72)
                || (finishing && !best.matched_indices.is_empty());
            if !enough_words || !self.is_clear_winner(&post_ranked, finishing) {
                return None;
            }

            // If Basmala was followed by confirmed Al-Fatihah `1:2` (`الْحَمْدُ لِلَّهِ رَبِّ...`),
            // lock onto `(1, 1)` starting at `basmala_start` so BOTH `1:1` and `1:2` reveal cleanly!
            if best.surah == 1 && best.ayah == 2 && basmala_start.is_some() && sub_offset == 0 {
                return Some(self.complete_acquire_lock((1, 1), 0, basmala_start.unwrap_or(0)));
            }
            let start_word = if best.start_ref <= 2 {
                0
            } else {
                best.matched_indices.first().copied().unwrap_or(0)
            };
            return Some(self.complete_acquire_lock(
                (best.surah, best.ayah),
                start_word,
                after_opening + sub_offset,
            ));
        }

        // Case 2: No complete opening phrase matched at index 0. Search full buffer + tail fallback.
        let full_ranked = index.rank_for_acquire_with_opening(
            &self.reference,
            &hyp_ids,
            hint,
            &page_ayat,
            saw_basmala_any,
        );
        let mut chosen_ranked = full_ranked;
        let mut replay_start_tok = 0usize;

        if chosen_ranked
            .first()
            .is_none_or(|b| b.confidence < min_conf)
        {
            for &tail_len in &[28usize, 18usize, 12usize] {
                if hyp_ids.len() <= tail_len {
                    continue;
                }
                let start_idx = hyp_ids.len() - tail_len;
                let tail_ranked = index.rank_for_acquire_with_opening(
                    &self.reference,
                    &hyp_ids[start_idx..],
                    hint,
                    &page_ayat,
                    saw_basmala_any,
                );
                if tail_ranked.first().is_some_and(|b| {
                    b.confidence >= FREE_LOCK_CONFIDENCE + 0.07
                        && b.matched_indices.len() >= 2
                        && b.start_ref <= 3
                }) {
                    chosen_ranked = tail_ranked;
                    replay_start_tok = start_idx;
                    break;
                }
            }
        }

        let best = chosen_ranked.first()?;
        if best.confidence < min_conf {
            return None;
        }

        // Universal bare-Basmala guard: NEVER lock onto Al-Fatihah `(1, 1)` from partial or bare
        // Basmala alone (from ANY Mushaf page!) until Al-Fatihah `1:2` continues (or the take ends
        // while the user is actually on Page 1).
        if best.surah == 1
            && best.ayah == 1
            && !(best.active_surah == 1
                && best.active_ayah == 2
                && best.active_matched_indices.len() >= 2)
        {
            if finishing && page_ayat.contains(&(1, 1)) {
                return Some(self.complete_acquire_lock((1, 1), 0, replay_start_tok));
            }
            return None;
        }

        let enough_words = best.matched_indices.len() >= 2
            || (best.total_words <= 2 && best.confidence >= 0.72)
            || (finishing && !best.matched_indices.is_empty());
        if !enough_words {
            return None;
        }

        if !self.is_clear_winner(&chosen_ranked, finishing) {
            return None;
        }

        let start_word = if best.start_ref <= 2 {
            0
        } else {
            best.matched_indices.first().copied().unwrap_or(0)
        };
        Some(self.complete_acquire_lock((best.surah, best.ayah), start_word, replay_start_tok))
    }

    fn complete_acquire_lock(
        &mut self,
        locked: (u16, u16),
        start_word_in_ayah: u16,
        replay_start_tok: usize,
    ) -> StepDiff {
        let Some(acq) = self.acquire.take() else {
            return self.noop_step_diff();
        };
        // A passage left at a basmala is still in place: whatever was not answered shows now.
        if !self.session.is_empty() {
            let closed = self.fail_open_all_pending();
            self.unreported.extend(closed.new_mistakes);
        }
        let (hide_text, enable_second_look) = self
            .free_follow
            .as_ref()
            .map(|f| (f.hide_text, f.enable_second_look))
            .unwrap_or((self.session.is_hide_text(), false));
        let replay = if replay_start_tok < acq.buffered_tokens.len() {
            &acq.buffered_tokens[replay_start_tok..]
        } else {
            &[]
        };
        if let Some(ff) = self.free_follow.as_mut() {
            ff.recent_tokens.clear();
            ff.pending_basmala_tokens.clear();
            let keep = replay.len().min(MAX_RECENT_LOCKED_TOKENS);
            ff.recent_tokens
                .extend_from_slice(&replay[replay.len() - keep..]);
            ff.relocate_candidate = None;
            ff.relocate_streak = 0;
        }
        let mut diff = self.lock_onto_ayah(
            locked,
            start_word_in_ayah,
            replay,
            hide_text,
            enable_second_look,
        );
        if !acq.peeks.is_empty() {
            for &(after, through) in &acq.peeks {
                self.session.mark_peeked(after, through);
            }
            diff.word_updates = self.session.snapshot();
            diff.summary = self.summary();
        }
        diff
    }

    pub(super) fn lock_onto_ayah(
        &mut self,
        locked: (u16, u16),
        start_word_in_ayah: u16,
        replay: &[DecodedToken],
        hide_text: bool,
        enable_second_look: bool,
    ) -> StepDiff {
        let Some(start_ayah_idx) = self.reference.ayah_index(locked.0, locked.1) else {
            return self.noop_step_diff();
        };
        let total_ayahs = self.reference.ayah_count();
        let mut end_ayah_idx = start_ayah_idx;
        let mut word_total = 0usize;
        for idx in start_ayah_idx..total_ayahs.min(start_ayah_idx + FREE_FOLLOW_MAX_AYAT) {
            if let Some((_, _, _, wc)) = self.reference.ayah_meta(idx) {
                let count = idx - start_ayah_idx + 1;
                if count > FREE_FOLLOW_MIN_AYAT
                    && word_total + usize::from(wc) > FREE_FOLLOW_MAX_WORDS
                {
                    break;
                }
                word_total += usize::from(wc);
                end_ayah_idx = idx;
            }
        }
        let end_ayah = self
            .reference
            .ayah_meta(end_ayah_idx)
            .map(|(s, a, _, _)| (s, a))
            .unwrap_or(locked);
        let Some((first, end)) = self.reference.passage_range(locked, end_ayah) else {
            return self.noop_step_diff();
        };

        self.archive_current_session();

        let align_cfg = AlignerConfig {
            check_mistakes: self.check_mistakes,
            hold_for_judge: self.check_mistakes && enable_second_look,
            resolve_on_restart: self.v1_constants.restart.on,
            ..AlignerConfig::default()
        };
        self.aligner = Aligner::new(Arc::clone(&self.reference), first, end, align_cfg);
        self.session = HifzSession::new_follow(&self.reference, first, end, hide_text);
        if start_word_in_ayah > 0 {
            let anchor = usize::from(start_word_in_ayah);
            self.aligner.anchor_settled_at(anchor);
            self.session.anchor_at(anchor);
        }
        self.session
            .set_revealed_through(self.take_archive.revealed_through);
        // A dismissal holds for the whole take.
        for e in self.take_archive.mistake_log.iter().filter(|e| e.dismissed) {
            if let Some((ayah_start, _)) = self.reference.ayah_word_range(e.surah, e.ayah) {
                let global = ayah_start + u32::from(e.word_in_ayah);
                if (first..end).contains(&global) {
                    self.session
                        .seed_dismissed(global - first, e.kind == MistakeKind::Added);
                }
            }
        }
        self.ayah_entered_s.clear();
        self.word_times_s.clear();
        self.timeline_path.clear();
        self.deferred_checks.clear();
        self.pending_checks.clear();
        self.first_take_ayah = Some(locked);

        // Replay the buffered tokens cleanly so opening words turn `Revealed`, `revealed_through`
        // advances, and `word_frames` records true timestamps!
        self.ev_scratch.clear();
        if !replay.is_empty() {
            self.aligner.push_tokens(replay, &mut self.ev_scratch);
        }
        let mut diff = self.apply_events();
        // Deliver the FULL locked passage snapshot so UI replaces any open-page or prior-surah words cleanly.
        diff.word_updates = self.session.snapshot();
        diff
    }
}
