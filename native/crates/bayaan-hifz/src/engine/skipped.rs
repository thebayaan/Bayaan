//! Skipped passages: the check of a skip and where the reader went on from.

use super::*;

impl HifzPipeline {
    pub(super) fn finish_skipped_check(
        &mut self,
        check_id: u64,
        word_index: u32,
        word_indices: &[u32],
        log_probs: &[f32],
        frames: usize,
    ) -> JudgeStep {
        let kind = PendingCheckKind::SkippedPassage {
            word_indices: word_indices.to_vec(),
        };
        let global = self.aligner.first_global() + word_index;
        let Some(wref) = self.reference.word_ref(global) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let at = WordPlace {
            surah: wref.surah,
            ayah: wref.ayah,
            word: wref.word_in_ayah,
        };
        let Some(left_end) = self.previous_place(at) else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };
        let ctx_words = self.v1_constants.skipped.context_words.max(1);
        let left = self.words_around(left_end, ctx_words, false);
        let said = self.words_around(at, ctx_words, true);
        let candidates = self.went_on_candidates(at, word_indices);
        if left.is_empty() || said.is_empty() || candidates.is_empty() {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        }

        let mut best_gain: Option<f64> = None;
        for place in candidates {
            let went = self.words_around(place, ctx_words, true);
            if went.is_empty() {
                continue;
            }
            if let Some(gain) = judge::skip_gain(log_probs, frames, &left, &said, &went) {
                best_gain = Some(best_gain.map_or(gain, |b| b.max(gain)));
            }
        }
        let Some(gain) = best_gain else {
            return self.fail_open_step(check_id, word_index, &kind, Answer::Neither, None, None);
        };

        self.judge_stats.first_passes += 1;
        self.remove_pending_by_id(check_id);
        self.ev_scratch.clear();
        if gain >= self.v1_constants.skipped.keep_gain {
            self.judge_stats.shown += 1;
            for &idx in word_indices.iter().take(MAX_SKIPPED_WORDS_MARKED) {
                self.aligner.confirm_kind(idx, false, &mut self.ev_scratch);
            }
            for &idx in word_indices.iter().skip(MAX_SKIPPED_WORDS_MARKED) {
                self.aligner.drop_held_kind(idx, false);
            }
            JudgeStep {
                diff: self.apply_answer_events(),
                answer: Answer::Absent,
                per_letter: Some(gain),
                word_span: None,
                padded_request: None,
            }
        } else {
            self.judge_stats.cancelled += 1;
            for &idx in word_indices {
                self.aligner.dismiss_kind(idx, false, &mut self.ev_scratch);
            }
            JudgeStep {
                diff: self.apply_answer_events(),
                answer: Answer::Fits,
                per_letter: Some(gain),
                word_span: None,
                padded_request: None,
            }
        }
    }

    /// True when the reader may open before `place` with Basmala or Isti'adha
    /// (`v1/checkMark.ts::mayOpenWithBasmala`).
    pub(super) fn may_open_with_basmala(&self, surah: u16, ayah: u16, word: u16) -> bool {
        if word != 0 {
            return false;
        }
        let surah_start = ayah == 1 && surah != 1 && surah != 9;
        let starts_take = self.first_take_ayah == Some((surah, ayah));
        surah_start || starts_take
    }

    /// Readings to try before `(surah, ayah, word)` (`v1/checkMark.ts::openingsBefore`).
    pub(super) fn openings_before(&self, surah: u16, ayah: u16, word: u16) -> Vec<Vec<Vec<u8>>> {
        if !self.may_open_with_basmala(surah, ayah, word) {
            return vec![Vec::new()];
        }
        let istiadha: Vec<Vec<u8>> = ISTIADHA_WORDS
            .iter()
            .filter_map(|w| judge::tokens_of(w))
            .collect();
        let basmala: Vec<Vec<u8>> = self
            .reference
            .ayah_word_range(1, 1)
            .map(|(b0, b1)| {
                (b0..b1)
                    .map(|g| self.reference.letters(g).to_vec())
                    .filter(|w| !w.is_empty())
                    .collect()
            })
            .unwrap_or_default();
        if basmala.is_empty() {
            vec![Vec::new(), istiadha]
        } else {
            let mut both = Vec::with_capacity(istiadha.len() + basmala.len());
            both.extend(istiadha.iter().cloned());
            both.extend(basmala.iter().cloned());
            vec![Vec::new(), basmala, istiadha, both]
        }
    }

    /// Word immediately before `at` in reading order within the same surah (`v1/checkMark.ts::previousPlace`).
    pub(super) fn previous_place(&self, at: WordPlace) -> Option<WordPlace> {
        if at.word > 0 {
            return Some(WordPlace {
                surah: at.surah,
                ayah: at.ayah,
                word: at.word - 1,
            });
        }
        if at.ayah <= 1 {
            return None;
        }
        let prev_len = self.reference.words_in_ayah(at.surah, at.ayah - 1)?;
        if prev_len == 0 {
            return None;
        }
        Some(WordPlace {
            surah: at.surah,
            ayah: at.ayah - 1,
            word: prev_len - 1,
        })
    }

    /// Collects `count` words as judge letter slices starting at `from` (`ahead = true`) or
    /// ending at `from` (`ahead = false`), crossing ayah boundaries within the same surah
    /// (`v1/checkMark.ts::wordsAround`).
    pub(super) fn words_around(&self, from: WordPlace, count: usize, ahead: bool) -> Vec<&[u8]> {
        let mut out: Vec<&[u8]> = Vec::with_capacity(count);
        let surah = from.surah;
        let mut ayah = from.ayah;
        let mut word: i32 = i32::from(from.word);
        let mut range = self.reference.ayah_word_range(surah, ayah);
        while out.len() < count
            && let Some((a0, a1)) = range
        {
            let len = (a1 - a0) as i32;
            if word >= 0 && word < len {
                let letters = self.reference.letters(a0 + word as u32);
                if !letters.is_empty() {
                    if ahead {
                        out.push(letters);
                    } else {
                        out.insert(0, letters);
                    }
                }
                word += if ahead { 1 } else { -1 };
                continue;
            }
            if ahead {
                ayah = ayah.saturating_add(1);
            } else {
                if ayah <= 1 {
                    break;
                }
                ayah -= 1;
            }
            range = self.reference.ayah_word_range(surah, ayah);
            if let Some((na0, na1)) = range {
                word = if ahead { 0 } else { (na1 - na0) as i32 - 1 };
            }
        }
        out
    }

    /// Candidate continuation places after skipping from `at` (`v1/checkMark.ts::wentOnCandidates`).
    pub(super) fn went_on_candidates(
        &self,
        at: WordPlace,
        skipped_indices: &[u32],
    ) -> Vec<WordPlace> {
        let mut out = Vec::new();
        let ayah_len = self.reference.words_in_ayah(at.surah, at.ayah).unwrap_or(0);
        for k in 1..=self.v1_constants.skipped.words_ahead {
            let next_w = usize::from(at.word) + k;
            if next_w < usize::from(ayah_len) {
                out.push(WordPlace {
                    surah: at.surah,
                    ayah: at.ayah,
                    word: next_w as u16,
                });
            }
        }
        for k in 1..=self.v1_constants.skipped.max_ayat {
            let next_a = at.ayah.saturating_add(k as u16);
            if self.reference.ayah_word_range(at.surah, next_a).is_none() {
                break;
            }
            out.push(WordPlace {
                surah: at.surah,
                ayah: next_a,
                word: 0,
            });
        }
        if let Some(landed) = self.timeline_landing(at)
            && !out.contains(&landed)
        {
            out.push(landed);
        }
        if let Some(&last_idx) = skipped_indices.last()
            && let Some(next_ref) = self
                .reference
                .word_ref(self.aligner.first_global() + last_idx + 1)
        {
            let resumed = WordPlace {
                surah: next_ref.surah,
                ayah: next_ref.ayah,
                word: next_ref.word_in_ayah,
            };
            if !out.contains(&resumed) {
                out.push(resumed);
            }
        }
        out
    }
}

/// A skip nothing verified shows one mark, on its first word, and the other words count as passed
/// (`v1/marks.ts::shownV1` without a `resumedAt`).
pub(super) fn fail_open_skip(
    aligner: &mut Aligner,
    word_indices: &[u32],
    out: &mut Vec<AlignEvent>,
) {
    let Some((&first, rest)) = word_indices.split_first() else {
        return;
    };
    aligner.confirm_kind(first, false, out);
    for &idx in rest {
        aligner.dismiss_kind(idx, false, out);
    }
}
