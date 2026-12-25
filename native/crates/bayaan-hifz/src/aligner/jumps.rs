//! Going back, skipping ahead and words left out.

use super::*;
use crate::judge::MAX_SKIPPED_WORDS_MARKED;

/// Similarity at/above which spoken tokens count as the opening of a resync target word.
const OPENING_SIMILARITY: f32 = 0.6;

impl Aligner {
    /// Maps a resync alignment start position `abs_start` to its passage word index, snapping
    /// forward to `w + 1` when `abs_start` merely grazed the trailing `<= 2` phonemes of word `w`
    /// (preventing a cross-ayah/cross-surah jump from falsely marking the preceding word `Wrong`).
    pub(super) fn snap_resync_target(&self, abs_start: usize) -> usize {
        let w = self.word_of(abs_start);
        if w + 1 < self.status.len() {
            let w_start = self.word_off[w] as usize;
            let w_end = self.word_off[w + 1] as usize;
            let rem = w_end.saturating_sub(abs_start);
            let w_len = w_end.saturating_sub(w_start);
            if abs_start > w_start && rem <= 2 && rem * 2 < w_len {
                return w + 1;
            }
        }
        w
    }

    /// Resolves a tail alignment starting at `abs_start` (the tail is `hyp[from..]`, just aligned
    /// to the window at `lo`) to the word the reader resumed from and the first token to keep.
    /// The tail has a fixed length, so it often begins inside that word: the word's opening is
    /// then looked for in the tokens before it. A word already settled of which too little is
    /// left to judge keeps its status, and following resumes at the next one.
    pub(super) fn resync_landing(
        &self,
        abs_start: usize,
        lo: usize,
        from: usize,
    ) -> (usize, usize) {
        let w = self.word_of(abs_start);
        let (word_start, word_end) = (self.word_off[w] as usize, self.word_off[w + 1] as usize);
        let opening = &self.ref_tokens[word_start..abs_start];
        if opening.is_empty() {
            return (w, from);
        }
        let lead = |boundary: usize| {
            self.dp
                .hyp_pos
                .iter()
                .take_while(|&&p| p == u32::MAX || lo + (p as usize) < boundary)
                .count()
        };
        let anchor = from + lead(abs_start);
        // `(similarity, first token)` of the best match for the opening.
        let mut found: Option<(f32, usize)> = None;
        for len in opening.len().saturating_sub(2).max(1)..=(opening.len() + 2).min(anchor) {
            let spoken: Vec<u8> = self.hyp[anchor - len..anchor]
                .iter()
                .map(|h| h.id)
                .collect();
            let score = similarity(&spoken, opening);
            if score >= OPENING_SIMILARITY && found.is_none_or(|(best, _)| score > best) {
                found = Some((score, anchor - len));
            }
        }
        if w < self.settled {
            let tail: f32 = (abs_start..word_end)
                .filter_map(|p| self.dp.marks.get(p - lo))
                .map(|mk| mk.weight())
                .sum();
            let heard = tail + found.map_or(0.0, |(score, _)| score * opening.len() as f32);
            if heard < self.cfg.reveal_fraction * (word_end - word_start) as f32 {
                return (w + 1, from + lead(word_end));
            }
        }
        match found {
            Some((_, start)) => (w, start.min(from)),
            None => (self.snap_resync_target(abs_start), from),
        }
    }

    /// The alignment may give a word that was read to the words left out after it: when the
    /// first word it fails from the settled boundary is clearly said by the tokens at that
    /// place, settles up to it as recited and drops those tokens.
    pub(super) fn settle_words_read(
        &mut self,
        base: usize,
        res: &DpResult,
        settle_all: bool,
        out: &mut Vec<AlignEvent>,
    ) -> bool {
        let n = self.closing.unwrap_or(self.status.len());
        let Some(failing) = (self.settled..n)
            .find(|&w| self.word_fraction(w, base, res) < self.cfg.reveal_fraction)
        else {
            return false;
        };
        let start = self.word_off[failing] as usize;
        let at = self
            .dp
            .hyp_pos
            .iter()
            .rposition(|&p| p != u32::MAX && base + (p as usize) < start)
            .map_or(0, |i| i + 1);
        let Some(len) = self.tokens_saying(failing, &self.hyp_ids[at..], false) else {
            return false;
        };
        // While streaming, wait until the reader is clearly past the word.
        if !settle_all && self.hyp.len() < at + len + 3 {
            return false;
        }
        // The word stays failed when the same sounds are an exact reading of a later place, as
        // in a repeated phrase.
        let said = &self.dp.hyp_pos[at..at + len];
        let exact_later = said.windows(2).all(|p| p[1] == p[0].wrapping_add(1))
            && said
                .iter()
                .all(|&p| p != u32::MAX && self.dp.marks.get(p as usize) == Some(&Mark::Exact));
        if exact_later {
            return false;
        }
        for w in self.settled..failing {
            self.record_word_frames(w, base, res);
        }
        self.frames[failing] = (self.hyp[at].start, self.hyp[at + len - 1].end);
        self.detect_added(base, at, out);
        for w in self.settled..=failing {
            self.settle_word(w, None, out);
        }
        self.hyp.drain(..at + len);
        self.settled = failing + 1;
        self.tentative_to = self.tentative_to.max(self.settled);
        if self.settled < n && self.status[self.settled] == WordStatus::Pending {
            self.set_status(self.settled, WordStatus::Current, out);
        }
        true
    }

    /// Tries to explain the pending tail by an earlier position (the reader restarted).
    pub(super) fn try_restart(&mut self, forward_avg: f32, out: &mut Vec<AlignEvent>) -> bool {
        if self.settled == 0 {
            return false;
        }
        let tail = self.cfg.resync_tokens.min(self.hyp.len());
        let from = self.hyp.len() - tail;
        let back_word = self.settled.saturating_sub(48);
        let lo = self.word_off[back_word] as usize;
        // The words just ahead are searched too: after an omission the tail may fit there as well
        // as at an earlier copy of the same phrase, and that is not a restart.
        let here = self.word_off[self.settled] as usize;
        let hi = (here + tail * 2 + self.cfg.lookahead).min(self.ref_tokens.len());
        self.hyp_ids.clear();
        self.hyp_ids.extend(self.hyp[from..].iter().map(|h| h.id));
        self.window.clear();
        self.window.extend_from_slice(&self.ref_tokens[lo..hi]);
        let near_end = here - lo + self.hyp.len();
        let res = self
            .dp
            .run(&self.hyp_ids, &self.window, 0.0, Some(near_end));
        let span_tokens = res.end.saturating_sub(res.start);
        let cand = res.cost / tail as f32;
        if cand <= 0.3 && span_tokens * 10 >= tail * 7 && cand + 0.15 < forward_avg {
            let (target, keep_from) = self.resync_landing(lo + res.start, lo, from);
            // A re-reading starts before the settled boundary; a match that only reaches ahead
            // of it is left to the running alignment.
            let ahead = target == self.settled && lo + res.end > here + 8;
            if target > self.settled || ahead {
                return false;
            }
            self.restart_at(target, keep_from, out);
            return true;
        }
        false
    }

    /// Whole ayahs strictly left out between passage words `from_w` and `to_w`
    /// (`v1/marks.ts::wholeAyatSkipped`).
    pub(super) fn whole_ayat_skipped(&self, from_w: usize, to_w: usize) -> usize {
        let Some(from_ref) = self.reference.word_ref(self.first_global + from_w as u32) else {
            return usize::MAX;
        };
        let Some(to_ref) = self.reference.word_ref(self.first_global + to_w as u32) else {
            return usize::MAX;
        };
        if from_ref.surah != to_ref.surah {
            return usize::MAX;
        }
        let first_whole = if from_ref.word_in_ayah == 0 {
            from_ref.ayah
        } else {
            from_ref.ayah.saturating_add(1)
        };
        usize::from(to_ref.ayah.saturating_sub(first_whole))
    }

    /// The words of a skip from `from_w` to `to_w` that get a mark (`v1/marks.ts::shownV1`):
    /// every word of an ayah left out whole, and at most `MAX_SKIPPED_WORDS_MARKED` of the others.
    pub(super) fn skipped_words_to_mark(&self, from_w: usize, to_w: usize) -> Vec<usize> {
        let word = |w: usize| self.reference.word_ref(self.first_global + w as u32);
        let resumed = word(to_w).map(|r| (r.surah, r.ayah));
        let mut single = 0usize;
        (from_w..to_w)
            .filter(|&w| {
                let whole = word(w).is_some_and(|r| {
                    Some((r.surah, r.ayah)) != resumed && w - from_w >= usize::from(r.word_in_ayah)
                });
                if !whole {
                    single += 1;
                }
                whole || single <= MAX_SKIPPED_WORDS_MARKED
            })
            .collect()
    }

    /// Global re-sync over the whole passage (lost lock or far forward jump).
    pub(super) fn try_resync(&mut self, forward_avg: f32, out: &mut Vec<AlignEvent>) -> bool {
        let tail = self
            .cfg
            .resync_tokens
            .max(self.hyp.len().min(18))
            .min(self.hyp.len());
        let from = self.hyp.len() - tail;
        self.hyp_ids.clear();
        self.hyp_ids.extend(self.hyp[from..].iter().map(|h| h.id));
        let lo = self.word_off[self.settled.saturating_sub(80)] as usize;
        let here = self.word_off[self.settled] as usize;
        let hi = (lo + 1500).min(self.ref_tokens.len());
        self.window.clear();
        self.window.extend_from_slice(&self.ref_tokens[lo..hi]);
        let near_end = here - lo + self.hyp.len();
        let res = self
            .dp
            .run(&self.hyp_ids, &self.window, 0.0, Some(near_end));
        let span_tokens = res.end.saturating_sub(res.start);
        let cand = res.cost / tail as f32;
        if cand <= 0.3 && span_tokens * 10 >= tail * 7 && cand + 0.15 < forward_avg {
            let (mut target, mut from) = self.resync_landing(lo + res.start, lo, from);
            // The tail has a fixed length: the words the reader went on with may start before it.
            if target > self.settled {
                self.hyp_ids.clear();
                self.hyp_ids.extend(self.hyp.iter().map(|h| h.id));
                while target > self.settled
                    && let Some(len) = self.tokens_saying(target - 1, &self.hyp_ids[..from], true)
                {
                    target -= 1;
                    from -= len;
                }
                if target == self.settled {
                    return false;
                }
            }
            if target < self.settled {
                self.restart_at(target, from, out);
                return true;
            }
            if target > self.settled {
                // Forward jump: a skip over at most 3 whole ayat is marked, however long; over
                // more, the reader moved elsewhere (`v1/marks.ts::shownV1`). With checking off a
                // long jump stays a jump, so the words are not shown as recited.
                let skipped_words = target - self.settled;
                let whole_ayat = self.whole_ayat_skipped(self.settled, target);
                if whole_ayat <= 3
                    && (self.cfg.check_mistakes || skipped_words <= MAX_SKIPPED_WORDS_MARKED)
                {
                    // Words read before the gap may not be settled yet. One already shown
                    // as recited may have its sounds in the tail too.
                    while self.settled < target
                        && let Some(len) = self.tokens_saying(self.settled, &self.hyp_ids, false)
                        && (len <= from || self.status[self.settled] == WordStatus::Revealed)
                    {
                        self.frames[self.settled] = (self.hyp[0].start, self.hyp[len - 1].end);
                        self.settle_word(self.settled, None, out);
                        self.hyp.drain(..len);
                        self.hyp_ids.drain(..len);
                        self.settled += 1;
                        from = from.saturating_sub(len);
                    }
                    let old_settled = self.settled;
                    let skipped_words = target - old_settled;
                    let prefix_span = if from > 0 {
                        Some((self.hyp[0].start, self.hyp[from - 1].end))
                    } else {
                        None
                    };
                    let resume_start = self
                        .hyp
                        .get(from)
                        .map(|h| h.start)
                        .unwrap_or(self.last_end_frame);
                    let prev_end = if old_settled > 0 {
                        self.frames[old_settled - 1].1
                    } else {
                        0
                    };
                    for w in self.skipped_words_to_mark(old_settled, target) {
                        let (kind, span) = if skipped_words == 1 && from >= 2 {
                            (
                                MistakeKind::Wrong,
                                prefix_span.unwrap_or((prev_end, resume_start.max(prev_end))),
                            )
                        } else {
                            (MistakeKind::Omitted, (prev_end, resume_start.max(prev_end)))
                        };
                        if self.frames[w] == (0, 0) {
                            self.frames[w] = span;
                        }
                        self.settle_word(w, Some((kind, 0.5)), out);
                    }
                    // Words past the cap are passed without a mark.
                    for w in old_settled..target {
                        if self.status[w] == WordStatus::Current
                            && !self.held.iter().any(|&(i, _)| i as usize == w)
                        {
                            self.set_status(w, WordStatus::Pending, out);
                        }
                    }
                    self.settled = target;
                    self.tentative_to = target;
                    self.hyp.drain(..from);
                    if target < self.status.len() {
                        self.set_status(target, WordStatus::Current, out);
                    }
                    if !self.hyp.is_empty() {
                        self.align(out, false);
                    }
                    return true;
                }
                self.restart_at(target, from, out);
                return true;
            }
        }
        false
    }

    pub(super) fn restart_at(
        &mut self,
        target: usize,
        keep_from: usize,
        out: &mut Vec<AlignEvent>,
    ) {
        let n = self.status.len();
        // Clear any stale `Current` markers prior to a forward jump so `cursor()` and
        // `current_verse_location()` immediately follow the jumped-to target word!
        for w in 0..target.min(n) {
            if self.status[w] == WordStatus::Current {
                self.set_status(w, WordStatus::Pending, out);
            }
        }
        // Words at/after the target become pending again; earlier mistakes may be resolved
        // when the reader re-recites them correctly.
        let upto = self.tentative_to.max(self.settled).min(n);
        // Of the words not settled yet, those begun before the reader went back were read; the last
        // may end in the kept tokens, whose number is fixed. The rest only showed on the sounds of
        // the new reading.
        self.hyp_ids.clear();
        self.hyp_ids.extend(self.hyp.iter().map(|h| h.id));
        let mut read_to = self.settled;
        let mut from = 0;
        while read_to < upto
            && from < keep_from
            && let Some(len) = self.tokens_saying(read_to, &self.hyp_ids[from..], false)
        {
            from += len;
            read_to += 1;
        }
        for w in target..upto {
            if w < read_to {
                self.set_status(w, WordStatus::Pending, out);
            } else {
                self.withdraw(w, out);
            }
        }
        self.held.retain(|(i, _)| (*i as usize) < target);
        self.soft_held.retain(|&i| (i as usize) < target);
        self.settled = target;
        self.tentative_to = target;
        self.hyp.drain(..keep_from);
        if target < n {
            self.set_status(target, WordStatus::Current, out);
        }
        out.push(AlignEvent::Restart {
            index: target as u32,
        });
        // Re-evaluate the kept tail from the new anchor.
        if !self.hyp.is_empty() {
            self.align(out, false);
        }
    }
}
