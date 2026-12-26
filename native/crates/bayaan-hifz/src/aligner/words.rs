//! How well the tokens of the running alignment say one word.

use super::*;
use crate::tokens::{confusable, is_soft_token};

impl Aligner {
    pub(super) fn word_range(&self, w: usize, base: usize, res: &DpResult) -> (usize, usize) {
        let ws = self.word_off[w] as usize;
        let we = self.word_off[w + 1] as usize;
        let lo = ws.max(base + res.start);
        let hi = we.min(base + res.end);
        (lo, hi.max(lo))
    }

    pub(super) fn word_fraction(&self, w: usize, base: usize, res: &DpResult) -> f32 {
        let len = (self.word_off[w + 1] - self.word_off[w]) as usize;
        if len == 0 {
            return 1.0;
        }
        let (lo, hi) = self.word_range(w, base, res);
        let mut score: f32 = (lo..hi)
            .filter_map(|p| self.dp.marks.get(p - base))
            .map(|mk| mk.weight())
            .sum();
        score /= len as f32;
        if score < 0.85 {
            score = score.max(self.alt_form_score(w, base, res));
        }
        score.min(1.0)
    }

    /// True when word `w` has a non-confusable consonant substitution or missing consonant
    /// within its aligned span that is NOT explained by an exact/confusable consonant match
    /// against any alternative pronunciation form (`waqf`/`iso`). Used to wake the second-look
    /// judge on single-letter mistakes even in long 10+ phoneme words (e.g. `تعلمون` vs `يعلمون`,
    /// `العالمين` vs `الغالمين`).
    pub(super) fn word_has_consonant_defect(&self, w: usize, base: usize, res: &DpResult) -> bool {
        let ws = self.word_off[w] as usize;
        let (lo, hi) = self.word_range(w, base, res);
        if hi <= lo {
            return false;
        }
        let inner_defect = (lo..hi).any(|p| {
            let rt = self.ref_tokens[p];
            if is_soft_token(rt) {
                return false;
            }
            matches!(self.dp.marks.get(p - base), Some(Mark::Sub | Mark::Missing))
        });
        // Also catch a wrong leading consonant (e.g. `تَعْلَمُونَ` -> `يَعْلَمُونَ`) where
        // `START_PENALTY (0.15) + gap_cost (0.80) < sub_cost (1.00)` caused DP to leave `ws..lo`
        // outside the span and place the substituted leading consonant as an unaligned insertion!
        let leading_sub = ws < lo
            && (ws..lo).any(|p| !is_soft_token(self.ref_tokens[p]))
            && self.unaligned_tokens_in_slot(w, base) >= 1;
        if !inner_defect && !leading_sub {
            return false;
        }
        // Only suppress if an alternative pronunciation form matches the word's consonants cleanly.
        let mut first: Option<usize> = None;
        let mut last: Option<usize> = None;
        for (i, &p) in self.dp.hyp_pos.iter().enumerate() {
            if p != u32::MAX {
                let pos = base + p as usize;
                if pos >= lo && pos < hi {
                    first.get_or_insert(i);
                    last = Some(i);
                }
            }
        }
        let (Some(mut f), Some(l)) = (first, last) else {
            return true;
        };
        while f > 0 && self.dp.hyp_pos[f - 1] == u32::MAX {
            f -= 1;
        }
        let owned_cons: Vec<u8> = self.hyp_ids[f..=l]
            .iter()
            .copied()
            .filter(|&p| !is_soft_token(p))
            .collect();
        for form in self.reference.forms(self.first_global + w as u32).skip(1) {
            let form_cons: Vec<u8> = form
                .iter()
                .copied()
                .filter(|&p| !is_soft_token(p))
                .collect();
            if owned_cons.len() == form_cons.len()
                && owned_cons
                    .iter()
                    .zip(form_cons.iter())
                    .all(|(&a, &b)| a == b || confusable(a, b))
            {
                return false;
            }
        }
        true
    }

    /// Counts unaligned spoken hypothesis tokens (`hyp_pos == u32::MAX`) sitting strictly between
    /// the last token aligned before word `w` and the first token aligned after word `w`.
    /// When `>= 2` spoken phonemes occupy the slot of an unaligned word `w`, the reader spoke a
    /// different (`Wrong`) word there rather than omitting it (`Omitted`).
    pub(super) fn unaligned_tokens_in_slot(&self, w: usize, base: usize) -> usize {
        let ws = self.word_off[w] as usize;
        let we = self.word_off[w + 1] as usize;
        let mut last_before: Option<usize> = None;
        let mut first_after: Option<usize> = None;
        for (i, &p) in self.dp.hyp_pos.iter().enumerate() {
            if p == u32::MAX {
                continue;
            }
            let abs = base + p as usize;
            if abs < ws {
                last_before = Some(i);
            } else if abs >= we && first_after.is_none() {
                first_after = Some(i);
            }
        }
        let lo_i = last_before.map_or(0, |i| i + 1);
        let hi_i = first_after.unwrap_or(self.dp.hyp_pos.len());
        if hi_i <= lo_i {
            return 0;
        }
        self.dp.hyp_pos[lo_i..hi_i]
            .iter()
            .filter(|&&p| p == u32::MAX)
            .count()
    }

    pub(super) fn word_covered_tokens(&self, w: usize, base: usize, res: &DpResult) -> usize {
        let (lo, hi) = self.word_range(w, base, res);
        (lo..hi)
            .filter_map(|p| self.dp.marks.get(p - base))
            .filter(|mk| mk.matched())
            .count()
    }

    pub(super) fn word_has_no_alignment(&self, w: usize, base: usize, res: &DpResult) -> bool {
        let (lo, hi) = self.word_range(w, base, res);
        let len = (self.word_off[w + 1] - self.word_off[w]) as usize;
        if hi <= lo || len == 0 {
            return true;
        }
        let touched = (lo..hi)
            .filter_map(|p| self.dp.marks.get(p - base))
            .filter(|mk| matches!(mk, Mark::Exact | Mark::Close | Mark::Sub))
            .count();
        touched == 0
    }

    pub(super) fn word_confidence(&self, w: usize, base: usize, res: &DpResult) -> f32 {
        let (lo, hi) = self.word_range(w, base, res);
        let mut sum = 0.0;
        let mut n = 0u32;
        for (i, &p) in self.dp.hyp_pos.iter().enumerate() {
            if p != u32::MAX {
                let pos = base + p as usize;
                if pos >= lo && pos < hi {
                    sum += self.hyp[i].conf;
                    n += 1;
                }
            }
        }
        if n == 0 { 0.5 } else { sum / n as f32 }
    }

    /// Best similarity of the hypothesis tokens aligned to word `w` against the word's
    /// alternative pronunciation forms (pause / isolated / connected-end variants).
    pub(super) fn alt_form_score(&self, w: usize, base: usize, res: &DpResult) -> f32 {
        let (lo, hi) = self.word_range(w, base, res);
        if hi <= lo {
            return 0.0;
        }
        // Hypothesis tokens owned by this word: from the first aligned token inside it back
        // over the insertions directly before it, to the last aligned token inside it.
        let mut first: Option<usize> = None;
        let mut last: Option<usize> = None;
        for (i, &p) in self.dp.hyp_pos.iter().enumerate() {
            if p != u32::MAX {
                let pos = base + p as usize;
                if pos >= lo && pos < hi {
                    first.get_or_insert(i);
                    last = Some(i);
                }
            }
        }
        let (Some(mut f), Some(l)) = (first, last) else {
            return 0.0;
        };
        while f > 0 && self.dp.hyp_pos[f - 1] == u32::MAX {
            f -= 1;
        }
        // A pausal form can end in a sound the connected form does not have (هُوَ as "huu"):
        // the alignment leaves it over, so the tokens up to the next aligned one count too.
        let trailing = self.dp.hyp_pos[l + 1..]
            .iter()
            .take_while(|&&p| p == u32::MAX)
            .count();
        let mut best = 0.0f32;
        for form in self.reference.forms(self.first_global + w as u32) {
            best = best
                .max(similarity(&self.hyp_ids[f..=l], form))
                .max(similarity(&self.hyp_ids[f..=l + trailing], form));
        }
        best
    }

    pub(super) fn record_word_frames(&mut self, w: usize, base: usize, res: &DpResult) {
        let (lo, hi) = self.word_range(w, base, res);
        let mut start = u32::MAX;
        let mut end = 0u32;
        for (i, &p) in self.dp.hyp_pos.iter().enumerate() {
            if p != u32::MAX {
                let pos = base + p as usize;
                if pos >= lo && pos < hi {
                    start = start.min(self.hyp[i].start);
                    end = end.max(self.hyp[i].end);
                }
            }
        }
        if start != u32::MAX {
            self.frames[w] = (start, end);
        } else if w > 0 {
            // Omitted: bridge from the previous word's end.
            let prev_end = self.frames[w - 1].1;
            self.frames[w] = (prev_end, self.last_end_frame.max(prev_end));
        }
    }

    /// How many tokens at the start of `spoken` (at its end with `at_end`) clearly say word `w`.
    pub(super) fn tokens_saying(&self, w: usize, spoken: &[u8], at_end: bool) -> Option<usize> {
        let mut best: Option<(f32, usize)> = None;
        for form in self.reference.forms(self.first_global + w as u32) {
            for len in form.len().saturating_sub(2).max(1)..=(form.len() + 2).min(spoken.len()) {
                let run = if at_end {
                    &spoken[spoken.len() - len..]
                } else {
                    &spoken[..len]
                };
                let score = similarity(run, form);
                if score >= self.cfg.reveal_fraction && best.is_none_or(|(s, _)| score >= s) {
                    best = Some((score, len));
                }
            }
        }
        best.map(|(_, len)| len)
    }

    /// True when word `w` is failing only because the sounds end partway through it: all of
    /// those at its place are its opening, and at least two of its sounds are still to come.
    pub(super) fn broken_off(&self, w: usize, base: usize, res: &DpResult) -> bool {
        if w < self.settled || self.word_fraction(w, base, res) >= self.cfg.reveal_fraction {
            return false;
        }
        let start = self.word_off[w] as usize;
        let at = self
            .dp
            .hyp_pos
            .iter()
            .rposition(|&p| p != u32::MAX && base + (p as usize) < start)
            .map_or(0, |i| i + 1);
        let said = &self.hyp_ids[at..];
        self.reference
            .forms(self.first_global + w as u32)
            .any(|form| {
                said.len() + 2 <= form.len()
                    && similarity(said, &form[..said.len()]) >= self.cfg.reveal_fraction
            })
    }
}
