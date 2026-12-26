//! Streaming Quran word aligner & mistake detector.
//!
//! The ASR emits phonemes (`tilawa-atomic-v3`); the aligner matches the *pending* phoneme
//! tail against the target passage's reference phonemes with a bounded semi-global edit
//! distance (free start with a small skip penalty, free end) and derives, word by word:
//!
//! * `Revealed` – recited correctly (tentatively as soon as ≥ 60 % of its phonemes matched),
//! * `Current` – the next word the reader is expected to say,
//! * `Mistake` – a wrong word (settled only once the reader moved on, or paused / finished),
//! * `Skipped` – an omitted word.
//!
//! Words are *settled* (final) once a later word has started, which keeps the DP window tiny
//! and bounded: all buffers are allocated once, so the hot path is allocation-free. Restarts
//! (reader goes back to the start of an ayah) and far jumps are recovered by a global
//! re-sync on the 4-gram-free DP when the local alignment goes poor.

mod dp;
mod jumps;
mod repeats;
mod settle;
mod types;
mod words;

use std::sync::Arc;

use crate::ctc::DecodedToken;
use crate::reference::ReferenceIndex;
use crate::tokens::WORD_BOUNDARY;
use dp::{Dp, DpResult, Mark, similarity};
pub use types::{
    AlignEvent, AlignerConfig, MistakeEvent, MistakeKind, MistakeRecord, WordStatus, WordUpdate,
};

const START_PENALTY: f32 = 0.15;

#[derive(Debug, Clone, Copy)]
struct Hyp {
    id: u8,
    start: u32,
    end: u32,
    conf: f32,
}

/// Streaming aligner over one passage.
#[derive(Debug)]
pub struct Aligner {
    cfg: AlignerConfig,
    reference: Arc<ReferenceIndex>,
    first_global: u32,
    ref_tokens: Vec<u8>,
    word_off: Vec<u32>,
    status: Vec<WordStatus>,
    /// Frames `(start, end)` last seen for each word (for judge slicing).
    frames: Vec<(u32, u32)>,
    /// Words held for the judge (suspected, not final).
    held: Vec<(u32, MistakeKind)>,
    /// Subset of `held` word indices that were borderline ("unsure" / single-consonant defect)
    /// while above `reveal_fraction`: confirmed only when the judge confirms, never turned red
    /// blindly on end-of-take `confirm_all_held` if the judge did not answer.
    soft_held: Vec<u32>,
    settled: usize,
    hyp: Vec<Hyp>,
    window: Vec<u8>,
    hyp_ids: Vec<u8>,
    dp: Dp,
    mistakes: Vec<MistakeRecord>,
    last_end_frame: u32,
    /// Words whose tentative status was published but are not settled.
    tentative_to: usize,
    /// Set by [`Self::close_before`]: no word from this index on is judged.
    closing: Option<usize>,
    /// Latest DP average edit cost per pending hypothesis token (`0.0` = exact, `> 0.55` = poor).
    last_avg_cost: f32,
    /// Latest fraction of pending hypothesis tokens aligned as `Exact` or `Close` (`0..=1`).
    last_exact_fraction: f32,
}

impl Aligner {
    /// Creates an aligner for the global word range `[first, end)` of `reference`.
    #[must_use]
    pub fn new(reference: Arc<ReferenceIndex>, first: u32, end: u32, cfg: AlignerConfig) -> Self {
        let n = end.saturating_sub(first) as usize;
        let mut ref_tokens = Vec::new();
        let mut word_off = Vec::with_capacity(n + 1);
        for g in first..end {
            word_off.push(ref_tokens.len() as u32);
            ref_tokens.extend_from_slice(reference.primary_form(g));
        }
        word_off.push(ref_tokens.len() as u32);
        let mut status = vec![WordStatus::Pending; n];
        if let Some(s) = status.first_mut() {
            *s = WordStatus::Current;
        }
        Self {
            cfg,
            reference,
            first_global: first,
            ref_tokens,
            word_off,
            status,
            frames: vec![(0, 0); n],
            held: Vec::new(),
            soft_held: Vec::new(),
            settled: 0,
            hyp: Vec::with_capacity(cfg.max_hyp * 2),
            window: Vec::new(),
            hyp_ids: Vec::new(),
            dp: Dp::default(),
            mistakes: Vec::new(),
            last_end_frame: 0,
            tentative_to: 0,
            closing: None,
            last_avg_cost: 0.0,
            last_exact_fraction: 1.0,
        }
    }

    /// Latest average DP edit cost per pending hypothesis token (`0.0` = clean, `> 0.55` = poor).
    #[must_use]
    pub(crate) fn last_avg_cost(&self) -> f32 {
        self.last_avg_cost
    }

    /// Latest fraction of pending hypothesis tokens matched (`Exact` or `Close`).
    #[must_use]
    pub(crate) fn last_exact_fraction(&self) -> f32 {
        self.last_exact_fraction
    }

    /// Number of unconsumed hypothesis tokens currently buffered in the aligner.
    #[must_use]
    pub(crate) fn pending_hyp_len(&self) -> usize {
        self.hyp.len()
    }

    /// Snapshot of currently unconsumed hypothesis tokens (used when rolling a free-recitation
    /// passage window forward so tail tokens spanning the boundary are never dropped).
    #[must_use]
    pub(crate) fn pending_hyp_tokens(&self) -> Vec<DecodedToken> {
        self.hyp
            .iter()
            .map(|h| DecodedToken {
                id: h.id,
                start_frame: h.start,
                end_frame: h.end,
                conf: h.conf,
            })
            .collect()
    }

    /// True when the aligner has accumulated a substantial unconsumed hypothesis tail that
    /// clearly does not match the locked passage (matching Tilawa `LOST_AFTER = 24`).
    #[must_use]
    pub(crate) fn is_severely_mismatched(&self) -> bool {
        self.hyp.len() >= 22 && self.last_avg_cost > 0.56 && self.last_exact_fraction < 0.44
    }

    /// Number of passage words.
    #[must_use]
    pub fn word_count(&self) -> usize {
        self.status.len()
    }

    /// Anchors the initial settled word index for a mid-ayah free-recitation lock without
    /// marking preceding words of that ayah as omitted.
    pub(crate) fn anchor_settled_at(&mut self, word_idx: usize) {
        let clamped = word_idx.min(self.status.len());
        if clamped == 0 {
            return;
        }
        for s in self.status.iter_mut().take(clamped) {
            *s = WordStatus::Pending;
        }
        if let Some(s) = self.status.get_mut(clamped) {
            *s = WordStatus::Current;
        }
        self.settled = clamped;
        self.tentative_to = clamped;
    }

    /// Returns `true` when `index` is a borderline ("unsure") held suspect above `reveal_fraction`.
    #[must_use]
    pub(crate) fn is_soft_held(&self, index: u32) -> bool {
        self.soft_held.contains(&index)
    }

    /// Global corpus index of passage word 0.
    #[must_use]
    pub fn first_global(&self) -> u32 {
        self.first_global
    }

    /// Current status of a passage word.
    #[must_use]
    pub fn status(&self, index: usize) -> WordStatus {
        self.status.get(index).copied().unwrap_or_default()
    }

    /// Number of words already settled (final).
    #[must_use]
    pub fn settled(&self) -> usize {
        self.settled
    }

    /// The word currently expected next.
    #[must_use]
    pub fn cursor(&self) -> usize {
        self.status
            .iter()
            .position(|s| *s == WordStatus::Current)
            .or_else(|| {
                let start = self.settled.min(self.status.len());
                self.status[start..]
                    .iter()
                    .position(|s| *s == WordStatus::Pending)
                    .map(|rel| start + rel)
            })
            .unwrap_or(self.status.len())
    }

    /// Mistakes recorded so far.
    #[must_use]
    pub fn mistakes(&self) -> &[MistakeRecord] {
        &self.mistakes
    }

    /// Last decoder frames recorded for a word.
    #[must_use]
    pub fn word_frames(&self, index: usize) -> Option<(u32, u32)> {
        self.frames.get(index).copied()
    }

    fn word_of(&self, pos: usize) -> usize {
        // Last word whose offset <= pos (word_off has n + 1 entries).
        let n = self.status.len();
        let p = pos as u32;
        let (mut lo, mut hi) = (0usize, n.saturating_sub(1));
        while lo < hi {
            let mid = (lo + hi).div_ceil(2);
            if self.word_off[mid] <= p {
                lo = mid;
            } else {
                hi = mid - 1;
            }
        }
        lo
    }

    fn set_status(&mut self, index: usize, status: WordStatus, out: &mut Vec<AlignEvent>) {
        if let Some(slot) = self.status.get_mut(index)
            && *slot != status
        {
            *slot = status;
            out.push(AlignEvent::Word(WordUpdate {
                index: index as u32,
                status,
            }));
        }
    }

    /// Makes a word that was shown before it was settled pending again.
    fn withdraw(&mut self, index: usize, out: &mut Vec<AlignEvent>) {
        if let Some(slot) = self.status.get_mut(index)
            && *slot != WordStatus::Pending
        {
            *slot = WordStatus::Pending;
            out.push(AlignEvent::Withdrawn {
                index: index as u32,
            });
        }
    }

    /// Feeds newly decoded tokens and emits events.
    pub fn push_tokens(&mut self, tokens: &[DecodedToken], out: &mut Vec<AlignEvent>) {
        let mut added = false;
        for t in tokens {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            // Elongation: an identical token right after the previous one is the same sound.
            if let Some(last) = self.hyp.last()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end) <= 3
            {
                if let Some(l) = self.hyp.last_mut() {
                    l.end = t.end_frame;
                    l.conf = l.conf.max(t.conf);
                }
                continue;
            }
            self.hyp.push(Hyp {
                id: t.id,
                start: t.start_frame,
                end: t.end_frame,
                conf: t.conf,
            });
            self.last_end_frame = t.end_frame;
            added = true;
        }
        if added {
            self.align(out, false);
        }
    }

    /// The reader paused: after a long silence the last spoken word is considered complete.
    pub fn on_pause(&mut self, out: &mut Vec<AlignEvent>) {
        if !self.hyp.is_empty() {
            self.align(out, true);
        }
    }

    /// The reader left this passage with what they said from `frame` on (a basmala): settles
    /// what came before, within the surah they were in, without looking for another place.
    pub(crate) fn close_before(&mut self, frame: u32, out: &mut Vec<AlignEvent>) {
        self.hyp.retain(|h| h.start < frame);
        let surah_of = |w: usize| {
            self.reference
                .word_ref(self.first_global + w as u32)
                .map(|r| r.surah)
        };
        // Sounds after a surah's last word ("amin") are no mistake on the next surah.
        let surah = surah_of(self.settled.saturating_sub(1));
        let end = (self.settled..self.status.len())
            .find(|&w| surah_of(w) != surah)
            .unwrap_or(self.status.len());
        self.closing = Some(end);
        self.on_pause(out);
        self.closing = None;
    }

    /// End of session: settle everything that was recited.
    pub fn finish(&mut self, out: &mut Vec<AlignEvent>) {
        if !self.hyp.is_empty() {
            self.align(out, true);
        }
    }

    /// Core: align the pending hypothesis and publish changes.
    fn align(&mut self, out: &mut Vec<AlignEvent>, settle_all: bool) {
        let n = self.closing.unwrap_or(self.status.len());
        if n == 0 {
            self.hyp.clear();
            return;
        }
        if self.settled >= n {
            // Every word is settled: only going back to an earlier place can still be followed.
            let keep = self.cfg.resync_tokens;
            if self.closing.is_none() && self.hyp.len() >= keep && self.try_restart(1.0, out) {
                return;
            }
            if settle_all || self.closing.is_some() {
                self.hyp.clear();
            } else {
                self.hyp.drain(..self.hyp.len().saturating_sub(keep));
            }
            return;
        }
        // Bound the pending tail: force-drop the oldest tokens.
        if self.hyp.len() > self.cfg.max_hyp {
            let drop = self.hyp.len() - self.cfg.max_hyp;
            self.hyp.drain(..drop);
        }
        let m = self.hyp.len();
        if m == 0 {
            return;
        }
        let base = self.word_off[self.settled] as usize;
        let mut res = self.run_main(base);
        let mut avg_cost = res.cost / m as f32;

        // Poor local alignment (or a long unconsumed tail) → try a restart / far-jump resync
        // before judging any word. A failed attempt clobbers the DP workspace: recompute.
        if m >= self.cfg.resync_tokens && self.closing.is_none() {
            let attempted = if avg_cost > 0.48 || m >= 24 {
                if self.try_resync(avg_cost, out) {
                    return;
                }
                true
            } else {
                if self.try_restart(avg_cost, out) {
                    return;
                }
                true
            };
            if attempted {
                res = self.run_main(base);
                avg_cost = res.cost / m as f32;
            }
        }
        if self.settle_words_read(base, &res, settle_all, out) {
            self.align(out, settle_all);
            return;
        }
        let aligned = self.dp.hyp_pos.iter().filter(|&&p| p != u32::MAX).count();
        let hyp_quality = aligned as f32 / m as f32;
        let exact_hits = self
            .dp
            .hyp_pos
            .iter()
            .filter(|&&p| {
                p != u32::MAX && self.dp.marks.get(p as usize).is_some_and(|mk| mk.matched())
            })
            .count();
        let exact_fraction = exact_hits as f32 / m as f32;
        self.last_avg_cost = avg_cost;
        self.last_exact_fraction = exact_fraction;
        if avg_cost > 0.7 && !settle_all {
            // Garbage / unrelated speech: wait for more evidence without judging any word.
            return;
        }

        if settle_all && self.drop_closing_repeat(base, &res, out) {
            if self.hyp.is_empty() {
                self.last_avg_cost = 0.0;
                self.last_exact_fraction = 1.0;
                return;
            }
            res = self.run_main(base);
        }

        let first_word = self.word_of(base + res.start);
        let last_pos = (base + res.end).saturating_sub(1).max(base);
        let last_word = self.word_of(last_pos);

        // Per-word evidence.
        let reveal = self.cfg.reveal_fraction;
        let mut last_settle = first_word; // words < last_settle are passed
        let mut trailing_wrong_word: Option<(usize, u32, u32, f32)> = None;
        // The reader stopped inside a word: it is not judged, and its sounds stay for the rest
        // of it (the reference decides a wrong word only once the next one has begun).
        let unfinished = settle_all && self.broken_off(last_word, base, &res);
        if unfinished {
            last_settle = last_word;
        } else if settle_all {
            last_settle = last_word + 1;
            if self.cfg.check_mistakes {
                let trailing_unaligned = self
                    .dp
                    .hyp_pos
                    .iter()
                    .rev()
                    .take_while(|&&p| p == u32::MAX)
                    .count();
                if trailing_unaligned >= 3 && last_settle < n {
                    let start_idx = self.hyp.len().saturating_sub(trailing_unaligned);
                    let tail = &self.hyp[start_idx..];
                    let sf = tail.first().map_or(0, |h| h.start);
                    let ef = tail.last().map_or(sf, |h| h.end);
                    let conf = tail.iter().map(|h| h.conf).sum::<f32>() / tail.len().max(1) as f32;
                    trailing_wrong_word = Some((last_settle, sf, ef, conf));
                    last_settle += 1;
                }
            } else {
                // With mistake checking OFF, never settle/reveal trailing unrecited words whose
                // match fraction is below `reveal` at pause/finish (e.g., stray trailing noise).
                while last_settle > self.settled
                    && self.word_fraction(last_settle - 1, base, &res) < reveal
                {
                    last_settle -= 1;
                }
            }
        } else if last_word > first_word {
            let last_matched = (self.word_off[last_word] as usize
                ..(base + res.end).min(self.word_off[last_word + 1] as usize))
                .filter(|&p| {
                    p >= base && p - base < self.dp.marks.len() && self.dp.marks[p - base].matched()
                })
                .count();
            last_settle = if last_matched >= 2 {
                last_word
            } else {
                last_word.saturating_sub(1).max(first_word)
            };
        }
        // Confirm rule (`V1_POLICY = { confirm: { after: 'next-word' } }`):
        // - An aligned wrong word (`!word_has_no_alignment`) confirms as soon as 1 strong
        //   subsequent word follows (`good_after >= 1`), handling short ayahs and back-to-back
        //   mistakes cleanly.
        // - An unaligned skip (`word_has_no_alignment`) requires 2 strong subsequent words
        //   (`good_after >= 2`) so a wrong word that merely resembles a later word (e.g. saying
        //   word 4 in place of word 2) never causes premature false skips before word 3 arrives.
        if !settle_all {
            for w in self.settled..last_settle.min(n) {
                if self.word_fraction(w, base, &res) < reveal {
                    let good_after = (w + 1..=last_word.min(n - 1))
                        .filter(|&x| {
                            self.word_fraction(x, base, &res) >= reveal
                                && self.word_covered_tokens(x, base, &res) >= 2
                        })
                        .count();
                    let needed_after = if self.word_has_no_alignment(w, base, &res) {
                        2
                    } else {
                        1
                    };
                    if good_after < needed_after {
                        last_settle = w;
                        break;
                    }
                }
            }
        }
        type SettleDecision = (usize, Option<(MistakeKind, f32)>, Option<f32>);
        let mut batch_bad = 0usize;
        let mut decisions: Vec<SettleDecision> = Vec::new();
        for w in self.settled..last_settle.min(n) {
            if let Some((tw, sf, ef, conf)) = trailing_wrong_word
                && w == tw
            {
                self.frames[w] = (sf, ef);
                batch_bad += 1;
                decisions.push((w, Some((MistakeKind::Wrong, conf)), None));
                continue;
            }
            let frac = self.word_fraction(w, base, &res);
            self.record_word_frames(w, base, &res);
            let (outcome, unsure_conf) = if frac >= reveal {
                let wake_unsure = self.cfg.hold_for_judge
                    && self.cfg.check_mistakes
                    && (frac < self.cfg.unsure_fraction
                        || self.word_has_consonant_defect(w, base, &res));
                (
                    None,
                    wake_unsure.then(|| self.word_confidence(w, base, &res)),
                )
            } else {
                batch_bad += 1;
                let omitted = self.word_has_no_alignment(w, base, &res)
                    && self.unaligned_tokens_in_slot(w, base) < 2;
                (
                    Some((
                        if omitted {
                            MistakeKind::Omitted
                        } else {
                            MistakeKind::Wrong
                        },
                        self.word_confidence(w, base, &res),
                    )),
                    None,
                )
            };
            decisions.push((w, outcome, unsure_conf));
        }
        // A long run of bad words with very poor overall quality is unrelated noise or a
        // different Surah, not genuine mistakes on the locked passage. Guard both streaming AND
        // pause/finish (`settle_all`) against cascading false mistakes across 2+ consecutive words
        // when ZERO words in the batch matched cleanly.
        if !settle_all
            && decisions.len() >= 3
            && batch_bad * 2 > decisions.len()
            && hyp_quality < 0.25
        {
            return;
        }
        if settle_all
            && decisions.len() >= 2
            && batch_bad == decisions.len()
            && (avg_cost > 0.56 || exact_fraction < 0.42)
        {
            self.hyp.clear();
            return;
        }
        for (w, outcome, unsure_conf) in decisions {
            self.settle_word(w, outcome, out);
            if let Some(conf) = unsure_conf {
                self.emit_unsure_suspect(w, conf, out);
            }
        }

        // Tentative statuses for unsettled words in the aligned span.
        let mut cursor = last_settle.max(self.settled);
        for w in last_settle.max(self.settled)..=last_word.min(n - 1) {
            let frac = self.word_fraction(w, base, &res);
            self.record_word_frames(w, base, &res);
            let st = if frac >= reveal && self.word_covered_tokens(w, base, &res) >= 2 {
                cursor = w + 1;
                WordStatus::Revealed
            } else {
                WordStatus::Current
            };
            if !matches!(self.status[w], WordStatus::Mistake | WordStatus::Skipped) {
                self.set_status(w, st, out);
            }
        }
        self.tentative_to = last_word + 1;
        // Advance settled boundary & drop consumed hypothesis tokens.
        let new_settled = last_settle.max(self.settled);
        if new_settled > self.settled {
            let boundary = self.word_off[new_settled] as usize;
            let mut cut = 0usize;
            for (i, &p) in self.dp.hyp_pos.iter().enumerate() {
                if p != u32::MAX && (base + p as usize) < boundary {
                    cut = i + 1;
                }
            }
            self.detect_added(base, cut, out);
            self.hyp.drain(..cut.min(self.hyp.len()));
            self.settled = new_settled;
            if self.hyp.is_empty() {
                self.last_avg_cost = 0.0;
                self.last_exact_fraction = 1.0;
            }
        }
        if settle_all && !unfinished {
            self.hyp.clear();
            self.last_avg_cost = 0.0;
            self.last_exact_fraction = 1.0;
        }
        // Expected-next marker.
        let next = cursor.max(self.settled);
        if next < n && self.status[next] == WordStatus::Pending {
            self.set_status(next, WordStatus::Current, out);
        }
    }

    fn run_main(&mut self, base: usize) -> DpResult {
        let m = self.hyp.len();
        self.hyp_ids.clear();
        self.hyp_ids.extend(self.hyp.iter().map(|h| h.id));
        let end = (base + m * 2 + self.cfg.lookahead).min(self.ref_tokens.len());
        self.window.clear();
        self.window.extend_from_slice(&self.ref_tokens[base..end]);
        self.dp
            .run(&self.hyp_ids, &self.window, START_PENALTY, None)
    }
}

#[cfg(test)]
mod tests;
