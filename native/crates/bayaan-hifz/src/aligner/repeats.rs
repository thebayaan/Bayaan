//! Added words, and words the reader says again.

use super::*;
use crate::tokens::is_soft_token;

/// Similarity at/above which extra spoken tokens count as a repeat of the words around them.
const REPEAT_SIMILARITY: f32 = 0.7;
/// Most words back a repeat inside the running alignment is looked for.
const REPEAT_WORDS: usize = 4;
/// Most tokens of a closing repeat the alignment may still give to the reading before it.
const STRETCHED_TOKENS: usize = 4;

impl Aligner {
    pub(super) fn detect_added(&mut self, base: usize, upto: usize, out: &mut Vec<AlignEvent>) {
        if !self.cfg.check_mistakes {
            return;
        }
        // Runs of >= 4 unaligned hypothesis tokens strictly between aligned words
        // (including after an already-settled word drained in a previous streaming step),
        // catching short inserted Arabic words (`من`, `في`, `لا`, `قل`) for secondLook verification.
        let mut run = 0usize;
        let mut run_start = 0usize;
        let mut had_prev = self.settled > 0;
        let mut last_aligned_pos: Option<usize> = None;
        let mut found: Option<(usize, usize, usize, Option<usize>)> = None;
        for (i, &p) in self.dp.hyp_pos.iter().enumerate().take(upto) {
            if p == u32::MAX {
                if run == 0 {
                    run_start = i;
                }
                run += 1;
            } else {
                let abs_pos = base + p as usize;
                if run >= 4 && had_prev {
                    let run_cons = self.hyp[run_start..run_start + run]
                        .iter()
                        .filter(|h| !is_soft_token(h.id))
                        .count();
                    if run_cons >= 2 {
                        found = Some((run_start, run, abs_pos, last_aligned_pos));
                    }
                }
                run = 0;
                had_prev = true;
                last_aligned_pos = Some(abs_pos);
            }
        }
        if let Some((start_i, run_len, pos, prev_abs)) = found {
            let mut w = self.word_of(pos);
            // If the DP matched a trailing case vowel of `w` (`pos == word_off[w + 1] - 1`)
            // after an extra-word run following `w`'s stem, the gap sits before `w + 1`.
            if let Some(prev_pos) = prev_abs
                && self.word_of(prev_pos) == w
                && pos + 1 == self.word_off[w + 1] as usize
                && w + 1 < self.status.len()
            {
                w += 1;
            }
            let prev_was_bad = (w > 0
                && (matches!(
                    self.status[w - 1],
                    WordStatus::Mistake | WordStatus::Skipped
                ) || self
                    .held
                    .iter()
                    .any(|&(i, k)| i as usize == w - 1 && k != MistakeKind::Added)))
                || matches!(
                    self.status.get(w),
                    Some(WordStatus::Mistake | WordStatus::Skipped)
                )
                || self
                    .held
                    .iter()
                    .any(|&(i, k)| i as usize == w && k != MistakeKind::Added);
            let is_repeat = self.repeats_nearby_words(start_i, run_len, w);
            if !prev_was_bad && !is_repeat && (w < self.settled || w < self.status.len()) {
                let idx = w as u32;
                let kind = MistakeKind::Added;
                let s = self
                    .hyp
                    .get(start_i)
                    .map(|h| h.start)
                    .or_else(|| self.frames.get(w).map(|&(f, _)| f))
                    .unwrap_or(0);
                let e = self
                    .hyp
                    .get(start_i + run_len.saturating_sub(1))
                    .map(|h| h.end)
                    .or_else(|| self.frames.get(w).map(|&(_, f)| f))
                    .unwrap_or(s);
                let already_recorded = self
                    .mistakes
                    .iter()
                    .any(|m| m.index == idx && m.kind == kind && !m.resolved);
                if self.cfg.hold_for_judge {
                    if !already_recorded && !self.held.iter().any(|&(i, k)| i == idx && k == kind) {
                        self.held.push((idx, kind));
                        out.push(AlignEvent::Suspect(MistakeEvent {
                            index: idx,
                            kind,
                            confidence: 0.5,
                            start_frame: s,
                            end_frame: e,
                        }));
                    }
                } else if !already_recorded {
                    self.mistakes.push(MistakeRecord {
                        index: idx,
                        kind,
                        confidence: 0.5,
                        resolved: false,
                    });
                    out.push(AlignEvent::Mistake(MistakeEvent {
                        index: idx,
                        kind,
                        confidence: 0.5,
                        start_frame: s,
                        end_frame: e,
                    }));
                }
            }
        }
    }

    /// At a pause or the end of the take, drops pending tokens that only say again the words
    /// just read: with nothing after them they would be judged as the words that follow. Tokens
    /// at least as close to what comes next are left to be judged.
    pub(super) fn drop_closing_repeat(
        &mut self,
        base: usize,
        res: &DpResult,
        out: &mut Vec<AlignEvent>,
    ) -> bool {
        let n = self.status.len();
        let last = self.word_of((base + res.end).saturating_sub(1).max(base));
        let failing = (self.settled..=last.min(n - 1))
            .find(|&w| self.word_fraction(w, base, res) < self.cfg.reveal_fraction);
        let unaligned = self.dp.hyp_pos.iter().rev();
        if failing.is_none() && unaligned.take_while(|&&p| p == u32::MAX).count() < 3 {
            return false;
        }
        // The repeat may itself have passed for a similar word ahead, so every word boundary up
        // to the first that fails is tried as the place the reader stopped.
        let stopped = (self.settled..=failing.unwrap_or(last + 1))
            .rev()
            .find_map(|next| {
                let boundary = self.word_off[next] as usize;
                let aligned = self
                    .dp
                    .hyp_pos
                    .iter()
                    .rposition(|&p| p != u32::MAX && base + (p as usize) < boundary)
                    .map_or(0, |i| i + 1);
                // The word just read can be stretched a few sounds into its repeat.
                let mut best: Option<(f32, usize)> = None;
                for cut in aligned.saturating_sub(STRETCHED_TOKENS)..=aligned {
                    let Some(run) = self.hyp_ids.get(cut..).filter(|run| !run.is_empty()) else {
                        continue;
                    };
                    // Whole words only, not rotations: a tail ending in a wrong word would
                    // otherwise match them in another order and take the reading with it.
                    let again = (next.saturating_sub(REPEAT_WORDS)..next)
                        .map(|first| {
                            let said = self.word_off[first] as usize..boundary;
                            similarity(run, &self.ref_tokens[said])
                        })
                        .fold(0.0, f32::max);
                    if again >= REPEAT_SIMILARITY
                        && best.is_none_or(|(s, _)| again > s)
                        && again > self.similarity_to_words_from(run, next)
                    {
                        best = Some((again, cut));
                    }
                }
                best.map(|(_, cut)| (next, cut))
            });
        let Some((next, cut)) = stopped else {
            return false;
        };
        self.hyp.truncate(cut);
        self.hyp_ids.truncate(cut);
        // The dropped tokens may already show on the words ahead.
        for w in next..self.tentative_to.min(n) {
            if !matches!(self.status[w], WordStatus::Mistake | WordStatus::Skipped) {
                self.set_status(w, WordStatus::Pending, out);
            }
        }
        self.tentative_to = self.tentative_to.min(next);
        if self.status.get(next) == Some(&WordStatus::Pending) {
            self.set_status(next, WordStatus::Current, out);
        }
        true
    }

    /// Best similarity of `run` to reading on from word `start`, with or without words left out.
    pub(super) fn similarity_to_words_from(&self, run: &[u8], start: usize) -> f32 {
        let end = (start + REPEAT_WORDS).min(self.status.len());
        let mut best = 0.0f32;
        for first in start..end {
            for to in first + 1..=end {
                let ahead = self.word_off[first] as usize..self.word_off[to] as usize;
                best = best.max(similarity(run, &self.ref_tokens[ahead]));
            }
        }
        best
    }

    /// True when the extra tokens `hyp[start..start + len]` spoken before word `w` say again the
    /// words leading up to the gap, or are a first attempt at `w` itself. The alignment may split
    /// a repeated block anywhere, so the run is compared with every rotation of those words.
    pub(super) fn repeats_nearby_words(&self, start: usize, len: usize, w: usize) -> bool {
        let run = &self.hyp_ids[start..start + len];
        let mut rotated = Vec::new();
        (w..=(w + 1).min(self.status.len())).any(|end| {
            let to = self.word_off[end] as usize;
            (end.saturating_sub(REPEAT_WORDS)..end).any(|first| {
                let said = &self.ref_tokens[self.word_off[first] as usize..to];
                (0..said.len()).any(|k| {
                    rotated.clear();
                    rotated.extend_from_slice(&said[k..]);
                    rotated.extend_from_slice(&said[..k]);
                    similarity(run, &rotated) >= REPEAT_SIMILARITY
                })
            })
        })
    }
}
