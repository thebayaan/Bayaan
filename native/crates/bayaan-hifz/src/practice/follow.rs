//! Following the take: the passage, identification, and the correction flags they raise.

use std::collections::HashSet;

use super::*;
use crate::aligner::{AlignEvent, Aligner, MistakeKind, WordStatus};
use crate::ctc::DecodedToken;
use crate::identify::{IdentifyCandidate, IdentifySummary, IdentifyWordProgress};
use crate::session::WordState;

impl PracticeEngine {
    fn ends_target(&self, surah: u16, ayah: u16) -> bool {
        if !self.target.accept.is_empty() {
            return self.target.accept.contains(&(surah, ayah));
        }
        let Some(from) = self.target.from else {
            return false;
        };
        let to = self.target.to.unwrap_or(from);
        surah == to.0 && ayah == to.1
    }

    pub(super) fn record_recited_ayah(&mut self, surah: u16, ayah: u16, conf: f32) -> bool {
        if self
            .recited
            .iter()
            .any(|&(s, a, _)| s == surah && a == ayah)
        {
            return false;
        }
        self.recited.push((surah, ayah, conf));
        true
    }

    fn push_flag(
        &mut self,
        flag: PracticeCorrectionFlag,
        new_flags: &mut Vec<PracticeCorrectionFlag>,
    ) {
        if self.dismissed.contains(&flag.key) {
            return;
        }
        if !self.flags.iter().any(|f| f.key == flag.key) {
            self.flags.push(flag.clone());
            new_flags.push(flag);
        }
    }

    pub(super) fn step_tokens(
        &mut self,
        tokens: &[DecodedToken],
        finishing: bool,
    ) -> PracticeUpdate {
        let now_ms = self.audio_clock_ms();
        let mut word_updates = Vec::new();
        let mut new_flags = std::mem::take(&mut self.pending_flags);
        let mut verse_matches = std::mem::take(&mut self.pending_matches);
        let word_progress;

        if self.target.mode == PracticeMode::Correction {
            let step = if finishing { Step::End } else { Step::Speech };
            word_progress = self.follow_passage(
                tokens,
                step,
                now_ms,
                &mut word_updates,
                &mut new_flags,
                &mut verse_matches,
            );
        } else {
            // Tracking mode (`structural: false`): driven by whole-Quran identifier.
            let id_update = self.identifier.push_decoded_tokens(tokens);
            word_progress = id_update.word_progress.clone();
            if let Some(cur) = id_update.current {
                self.placed = true;
                self.current = Some(cur);
            }
            if let Some(best) = id_update.verse_candidates.first()
                && best.confidence >= 0.65
                && (best.matched_words >= best.total_words
                    || (best.total_words > 0
                        && usize::from(best.matched_words) * 4
                            >= usize::from(best.total_words) * 3))
                && self.record_recited_ayah(best.surah, best.ayah, best.confidence)
            {
                verse_matches.push((best.surah, best.ayah, best.confidence));
                self.start_grace_after(best.surah, best.ayah, now_ms);
            }
        }

        let should_stop_reason = self
            .should_stop_reason
            .or_else(|| self.compute_stop_reason(now_ms));
        self.should_stop_reason = should_stop_reason;

        PracticeUpdate {
            word_updates,
            current: self.current,
            word_progress,
            verse_matches,
            new_flags,
            attempt: self.attempt,
            completed_grace_started: self.target_completed_at_ms.is_some(),
            should_stop_reason,
            elapsed_ms: now_ms,
        }
    }

    fn start_grace_after(&mut self, surah: u16, ayah: u16, now_ms: u64) {
        if self.ends_target(surah, ayah) && self.target_completed_at_ms.is_none() {
            self.target_completed_at_ms = Some(now_ms);
        }
    }

    /// Moves the `Correction` passage forward and collects what it raises. Returns the word
    /// cursor.
    pub(super) fn follow_passage(
        &mut self,
        tokens: &[DecodedToken],
        step: Step,
        now_ms: u64,
        word_updates: &mut Vec<WordState>,
        new_flags: &mut Vec<PracticeCorrectionFlag>,
        verse_matches: &mut Vec<(u16, u16, f32)>,
    ) -> Option<IdentifyWordProgress> {
        let heard = self
            .opening
            .as_mut()
            .map(|opening| opening.pass(tokens, step))
            .unwrap_or_default();
        // The whole-Quran identifier powers the skipped-ayah and similar-verse checks.
        let id_update = self.identifier.push_decoded_tokens(&heard);
        if let Some(wp) = &id_update.word_progress {
            self.heard_words
                .entry((wp.surah, wp.ayah))
                .or_default()
                .extend(wp.matched_indices.iter().copied());
        }

        self.ev_scratch.clear();
        if let (Some(aligner), Some(session)) = (self.aligner.as_mut(), self.session.as_mut()) {
            if !heard.is_empty() {
                aligner.push_tokens(&heard, &mut self.ev_scratch);
            }
            match step {
                Step::Speech => {}
                Step::Pause => aligner.on_pause(&mut self.ev_scratch),
                Step::End => aligner.finish(&mut self.ev_scratch),
            }
            session.apply(&self.ev_scratch, now_ms, word_updates);
        }
        self.flag_mistakes(new_flags);
        let word_progress = self.record_followed(step == Step::End, now_ms, verse_matches);
        self.record_identified(id_update.verse_candidates.first());
        self.flag_skipped_ayahs(new_flags);
        word_progress
    }

    /// Turns the aligner's events into word flags.
    fn flag_mistakes(&mut self, new_flags: &mut Vec<PracticeCorrectionFlag>) {
        let Some(first_global) = self.aligner.as_ref().map(Aligner::first_global) else {
            return;
        };
        let events = std::mem::take(&mut self.ev_scratch);
        for ev in &events {
            match *ev {
                // Remove flags for self-corrected words.
                AlignEvent::Resolved { index } => {
                    if let Some(wref) = self.reference.word_ref(first_global + index) {
                        let stays = |f: &PracticeCorrectionFlag| {
                            !(f.source == PracticeCorrectionSource::Word
                                && f.surah == wref.surah
                                && f.ayah == wref.ayah
                                && f.word == wref.word_in_ayah)
                        };
                        self.flags.retain(stays);
                        new_flags.retain(stays);
                    }
                }
                AlignEvent::Mistake(m) => {
                    let corr_kind = match m.kind {
                        MistakeKind::Omitted => PracticeCorrectionKind::PossibleOmission,
                        MistakeKind::Wrong => PracticeCorrectionKind::PossibleSubstitution,
                        // Repeating a word is normal from memory and is never shown (`flags.ts`).
                        MistakeKind::Added => continue,
                    };
                    if let Some(wref) = self.reference.word_ref(first_global + m.index) {
                        let total_words = self
                            .reference
                            .words_in_ayah(wref.surah, wref.ayah)
                            .unwrap_or(1);
                        let flag = PracticeCorrectionFlag::build(
                            corr_kind,
                            PracticeCorrectionSource::Word,
                            wref.surah,
                            wref.ayah,
                            wref.word_in_ayah,
                            total_words,
                        );
                        self.push_flag(flag, new_flags);
                    }
                }
                _ => {}
            }
        }
        self.ev_scratch = events;
    }

    /// Derives the cursor and the ayahs followed to their end from the passage word states.
    fn record_followed(
        &mut self,
        finishing: bool,
        now_ms: u64,
        verse_matches: &mut Vec<(u16, u16, f32)>,
    ) -> Option<IdentifyWordProgress> {
        let snap = self.snapshot();
        let mut word_progress = None;
        for words in snap.chunk_by(|a, b| (a.surah, a.ayah) == (b.surah, b.ayah)) {
            let (s, a) = (words[0].surah, words[0].ayah);
            let total = words.len();
            let indices: Vec<u16> = words
                .iter()
                .filter(|w| w.status == WordStatus::Revealed)
                .map(|w| w.word_in_ayah)
                .collect();
            let revealed = indices.len();
            if let Some(&last) = indices.last() {
                self.placed = true;
                self.current = Some((s, a));
                word_progress = Some(IdentifyWordProgress {
                    surah: s,
                    ayah: a,
                    word_index: last,
                    total_words: total as u16,
                    matched_indices: indices,
                });
            }
            // Complete with every word, with 3/4 once the last is in (or at the end), or with
            // half once the last word is settled as wrong or left out (`verse_match`'s gate).
            let last = words[total - 1].status;
            let most = revealed * 4 >= total * 3;
            let complete = revealed == total
                || (most && (finishing || last == WordStatus::Revealed))
                || (revealed * 2 >= total
                    && matches!(last, WordStatus::Mistake | WordStatus::Skipped));
            if complete && self.followed.insert((s, a)) {
                let conf = revealed as f32 / total as f32;
                self.record_recited_ayah(s, a, conf);
                verse_matches.push((s, a, conf));
                self.start_grace_after(s, a, now_ms);
            }
        }
        word_progress
    }

    /// Counts an expected ayah the identifier heard most of, which catches an ayah skipped by
    /// more than the aligner looks ahead.
    pub(super) fn record_identified(&mut self, best: Option<&IdentifyCandidate>) {
        if let Some(c) = best
            && c.confidence >= 0.72
            && usize::from(c.matched_words) * 4 >= usize::from(c.total_words) * 3
            && self.wanted_ayat.contains(&(c.surah, c.ayah))
        {
            self.record_recited_ayah(c.surah, c.ayah, c.confidence);
        }
    }

    /// `(revealed, total)` words of `ayah` in the passage, or of the whole passage.
    fn revealed_words(&self, ayah: Option<(u16, u16)>) -> (usize, usize) {
        let snap = self.snapshot();
        let words = snap
            .iter()
            .filter(|w| ayah.is_none_or(|key| key == (w.surah, w.ayah)));
        words.fold((0, 0), |(revealed, total), w| {
            (
                revealed + usize::from(w.status == WordStatus::Revealed),
                total + 1,
            )
        })
    }

    /// Whether more than a chance word of the passage was heard.
    pub(super) fn passage_was_heard(&self) -> bool {
        let (revealed, total) = self.revealed_words(None);
        total > 0 && revealed >= total.min(2)
    }

    /// `possible_skipped_ayah` (`source: ayah_order`): an expected ayah earlier in the passage
    /// was skipped while a later expected ayah was recited.
    pub(super) fn flag_skipped_ayahs(&mut self, new_flags: &mut Vec<PracticeCorrectionFlag>) {
        let recited_set: HashSet<(u16, u16)> =
            self.recited.iter().map(|&(s, a, _)| (s, a)).collect();
        // The reader may go back for an ayah flagged earlier in the take.
        let read_since = |f: &PracticeCorrectionFlag| {
            f.source == PracticeCorrectionSource::AyahOrder
                && recited_set.contains(&(f.surah, f.ayah))
        };
        self.flags.retain(|f| !read_since(f));
        new_flags.retain(|f| !read_since(f));
        let Some(max_pos) = self
            .wanted_ayat
            .iter()
            .rposition(|key| recited_set.contains(key))
        else {
            return;
        };
        let skipped: Vec<(u16, u16)> = self.wanted_ayat[..max_pos]
            .iter()
            .copied()
            .filter(|key| !recited_set.contains(key))
            // One the reader got through half of was not skipped.
            .filter(|&key| {
                let (revealed, total) = self.revealed_words(Some(key));
                revealed * 2 < total
            })
            .collect();
        for (s, a) in skipped {
            // Ayah-level `skippedAyah` supersedes per-word flags on that skipped ayah.
            self.flags.retain(|f| {
                !(f.source == PracticeCorrectionSource::Word && f.surah == s && f.ayah == a)
            });
            let total_words = self.reference.words_in_ayah(s, a).unwrap_or(1);
            let flag = PracticeCorrectionFlag::build(
                PracticeCorrectionKind::PossibleSkippedAyah,
                PracticeCorrectionSource::AyahOrder,
                s,
                a,
                0,
                total_words,
            );
            self.push_flag(flag, new_flags);
        }
    }

    /// Whether `(surah, ayah)` is expected, or reads the same as an expected ayah.
    fn is_wanted_wording(&self, surah: u16, ayah: u16) -> bool {
        self.wanted_ayat.contains(&(surah, ayah))
            || self
                .reference
                .identical_ayat_of(surah, ayah)
                .iter()
                .any(|key| self.wanted_ayat.contains(key))
    }

    /// An ayah outside the passage, heard by the end of the take. Turning from the passage into
    /// it is a `similar_verse` slip; instead of the passage it is simply another ayah, and the
    /// word flags from comparing the two mean nothing (`judge.ts`: `'other'`).
    pub(super) fn judge_outside_ayat(
        &mut self,
        summary: &IdentifySummary,
        new_flags: &mut Vec<PracticeCorrectionFlag>,
    ) {
        let outside: Vec<(u16, u16, f32)> = summary
            .recited_ayat
            .iter()
            .copied()
            .filter(|&(s, a, conf)| {
                let total = usize::from(self.reference.words_in_ayah(s, a).unwrap_or(1));
                let heard = self.heard_words.get(&(s, a)).map_or(0, HashSet::len);
                let last_heard = summary
                    .candidates
                    .first()
                    .filter(|c| (c.surah, c.ayah) == (s, a))
                    .map_or(0, |c| usize::from(c.matched_words));
                conf >= 0.72 && heard.max(last_heard) * 2 >= total && !self.is_wanted_wording(s, a)
            })
            .collect();
        if outside.is_empty() {
            return;
        }
        let unrecited = self
            .wanted_ayat
            .iter()
            .copied()
            .find(|&(s, a)| !self.recited.iter().any(|r| (r.0, r.1) == (s, a)));
        let (revealed, total) = self.revealed_words(None);
        let followed_passage = self
            .recited
            .iter()
            .any(|&(s, a, _)| self.wanted_ayat.contains(&(s, a)))
            || (self.passage_was_heard() && revealed * 4 >= total);
        if !followed_passage {
            self.flags
                .retain(|f| f.source != PracticeCorrectionSource::Word);
            for (s, a, conf) in outside {
                self.record_recited_ayah(s, a, conf);
            }
        } else if let Some((s, a)) = unrecited
            // One heard before the passage is a lead-in, not a slip.
            && summary
                .current
                .is_some_and(|(s, a)| !self.is_wanted_wording(s, a))
        {
            let total_words = self.reference.words_in_ayah(s, a).unwrap_or(1);
            let flag = PracticeCorrectionFlag::build(
                PracticeCorrectionKind::PossibleSubstitution,
                PracticeCorrectionSource::SimilarVerse,
                s,
                a,
                0,
                total_words,
            );
            self.push_flag(flag, new_flags);
        }
    }
}
