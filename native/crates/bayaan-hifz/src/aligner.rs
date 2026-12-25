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

use std::sync::Arc;

use crate::ctc::DecodedToken;
use crate::judge::MAX_SKIPPED_WORDS_MARKED;
use crate::reference::ReferenceIndex;
use crate::tokens::{GHUNNAH, WORD_BOUNDARY, confusable, is_soft_token, is_vowel};

/// Display status of one passage word.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum WordStatus {
    /// Not recited yet.
    #[default]
    Pending,
    /// Recited correctly.
    Revealed,
    /// The word currently expected / being recited.
    Current,
    /// Recited wrongly.
    Mistake,
    /// Omitted by the reader.
    Skipped,
}

/// Kind of a detected mistake.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MistakeKind {
    /// A different / mispronounced word.
    Wrong,
    /// A word the reader left out.
    Omitted,
    /// Extra words inserted before this word.
    Added,
}

/// A status change of a passage word (index is passage-relative).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WordUpdate {
    /// Passage-relative word index.
    pub index: u32,
    /// New status.
    pub status: WordStatus,
}

/// A detected (or suspected) mistake.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct MistakeEvent {
    /// Passage-relative word index.
    pub index: u32,
    /// Kind.
    pub kind: MistakeKind,
    /// 0..1 confidence (mean decoder confidence of the aligned tokens, or 0.5).
    pub confidence: f32,
    /// First decoder output frame of the word's audio (inclusive).
    pub start_frame: u32,
    /// Last decoder output frame of the word's audio (inclusive).
    pub end_frame: u32,
}

/// Aligner output events.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum AlignEvent {
    /// A word's status changed.
    Word(WordUpdate),
    /// A mistake became final (judge disabled or judge confirmed through [`Aligner::confirm`]).
    Mistake(MistakeEvent),
    /// A mistake is suspected and waits for the second-look judge (only with `hold_for_judge`).
    Suspect(MistakeEvent),
    /// An earlier mistake was resolved (self-correction after a restart, judge dismissal).
    Resolved {
        /// Passage-relative word index.
        index: u32,
    },
    /// The reader restarted / jumped: words from `index` on were reset.
    Restart {
        /// Passage-relative word index the reader resumed from.
        index: u32,
    },
}

/// Tunable thresholds.
#[derive(Debug, Clone, Copy)]
pub struct AlignerConfig {
    /// Max pending hypothesis tokens kept for the DP.
    pub max_hyp: usize,
    /// Extra reference tokens beyond `2 * hyp` allowed as look-ahead.
    pub lookahead: usize,
    /// Word match fraction at/above which a word counts as recited.
    pub reveal_fraction: f32,
    /// Word match fraction below which a word still wakes the second-look judge when
    /// `hold_for_judge` is enabled (`1.0 - okDistance` from `followerConstants.npl.json`).
    pub unsure_fraction: f32,
    /// Pending tokens required before a restart / far-jump resync is attempted.
    pub resync_tokens: usize,
    /// Whether mistake marking & second-look checking are enabled (`recitationCheckMistakes`).
    /// When `false`, the aligner still tracks/reveals words along the passage normally while
    /// emitting zero `Mistake`/`Skipped`/`Added` statuses, zero `Suspect`s, and zero mistake records.
    pub check_mistakes: bool,
    /// Hold suspected mistakes for the second-look judge instead of finalising them.
    pub hold_for_judge: bool,
    /// Resolve earlier wrong/omitted mistakes when the reader restarts and recites them cleanly
    /// (`v1/constants.json::restart.on`).
    pub resolve_on_restart: bool,
}

impl Default for AlignerConfig {
    fn default() -> Self {
        Self {
            max_hyp: 96,
            lookahead: 40,
            reveal_fraction: 0.72,
            unsure_fraction: 0.85,
            resync_tokens: 12,
            check_mistakes: true,
            hold_for_judge: false,
            resolve_on_restart: true,
        }
    }
}

const START_PENALTY: f32 = 0.15;
/// Alignment costs closer than this are equal (`f32` rounding).
const TIE_COST: f32 = 1e-3;
/// Similarity at/above which spoken tokens count as the opening of a resync target word.
const OPENING_SIMILARITY: f32 = 0.6;
/// Similarity at/above which extra spoken tokens count as a repeat of the words around them.
const REPEAT_SIMILARITY: f32 = 0.7;
/// Most words back a repeat inside the running alignment is looked for.
const REPEAT_WORDS: usize = 4;
/// Most tokens of a closing repeat the alignment may still give to the reading before it.
const STRETCHED_TOKENS: usize = 4;
const OP_DIAG: u8 = 0;
const OP_INS: u8 = 1;
const OP_DEL: u8 = 2;

fn sub_cost(h: u8, r: u8) -> f32 {
    if h == r {
        0.0
    } else if confusable(h, r) {
        0.35
    } else if is_vowel(h) && is_vowel(r) {
        0.55
    } else {
        1.0
    }
}

fn gap_cost(t: u8) -> f32 {
    if t == GHUNNAH {
        0.25
    } else if is_vowel(t) {
        0.35
    } else {
        0.8
    }
}

/// Per-reference-position evidence after a traceback.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum Mark {
    /// Outside the aligned span.
    Outside,
    Exact,
    Close,
    Sub,
    Missing,
    MissingVowel,
}

impl Mark {
    fn weight(self) -> f32 {
        match self {
            Self::Exact => 1.0,
            Self::Close => 0.65,
            Self::MissingVowel => 0.55,
            _ => 0.0,
        }
    }
    fn matched(self) -> bool {
        matches!(self, Self::Exact | Self::Close)
    }
}

#[derive(Debug, Clone, Copy)]
struct Hyp {
    id: u8,
    start: u32,
    end: u32,
    conf: f32,
}

/// Edit-distance workspace (allocated once).
#[derive(Debug, Default)]
struct Dp {
    prev: Vec<f32>,
    cur: Vec<f32>,
    trace: Vec<u8>,
    marks: Vec<Mark>,
    /// For each hyp token, the aligned reference offset (or `u32::MAX`).
    hyp_pos: Vec<u32>,
}

struct DpResult {
    /// Aligned reference span `[start, end)` relative to the window.
    start: usize,
    end: usize,
    /// Total edit cost of the best alignment.
    cost: f32,
}

impl Dp {
    /// Aligns all of `h` to a span of `r`. `near_end` breaks ties between equally cheap spans
    /// (repeated phrases) in favour of the one ending closest to it; otherwise the first wins.
    fn run(&mut self, h: &[u8], r: &[u8], start_pen: f32, near_end: Option<usize>) -> DpResult {
        let (m, w) = (h.len(), r.len());
        let width = w + 1;
        self.prev.clear();
        self.prev.extend((0..=w).map(|j| start_pen * j as f32));
        self.cur.clear();
        self.cur.resize(width, 0.0);
        self.trace.clear();
        self.trace.resize(m * width, OP_DIAG);
        for i in 1..=m {
            let ht = h[i - 1];
            self.cur[0] = self.prev[0] + gap_cost(ht);
            self.trace[(i - 1) * width] = OP_INS;
            for j in 1..=w {
                let diag = self.prev[j - 1] + sub_cost(ht, r[j - 1]);
                let ins = self.prev[j] + gap_cost(ht);
                let del = self.cur[j - 1] + gap_cost(r[j - 1]);
                let (mut best, mut op) = (diag, OP_DIAG);
                if ins < best {
                    best = ins;
                    op = OP_INS;
                }
                if del < best {
                    best = del;
                    op = OP_DEL;
                }
                self.cur[j] = best;
                self.trace[(i - 1) * width + j] = op;
            }
            std::mem::swap(&mut self.prev, &mut self.cur);
        }
        let mut end = 0usize;
        let mut cost = f32::INFINITY;
        for (j, &c) in self.prev.iter().enumerate() {
            if c < cost {
                cost = c;
                end = j;
            }
        }
        if let Some(near) = near_end {
            for (j, &c) in self.prev.iter().enumerate() {
                if c <= cost + TIE_COST && j.abs_diff(near) < end.abs_diff(near) {
                    end = j;
                }
            }
        }
        // Traceback.
        self.marks.clear();
        self.marks.resize(w, Mark::Outside);
        self.hyp_pos.clear();
        self.hyp_pos.resize(m, u32::MAX);
        let (mut i, mut j) = (m, end);
        while i > 0 {
            match self.trace[(i - 1) * width + j] {
                OP_DIAG if j > 0 => {
                    let (ht, rt) = (h[i - 1], r[j - 1]);
                    self.marks[j - 1] = if ht == rt {
                        Mark::Exact
                    } else if confusable(ht, rt) {
                        Mark::Close
                    } else {
                        Mark::Sub
                    };
                    self.hyp_pos[i - 1] = (j - 1) as u32;
                    i -= 1;
                    j -= 1;
                }
                OP_DEL if j > 0 => {
                    let rt = r[j - 1];
                    // If CTC/elongation collapse merged a geminated shaddah (`b b` -> `b`) where
                    // the adjacent copy of the exact same phoneme matched cleanly, do not penalise
                    // the collapsed half as a missing consonant.
                    let collapsed_geminate =
                        j < w && r[j] == rt && matches!(self.marks[j], Mark::Exact | Mark::Close);
                    self.marks[j - 1] = if collapsed_geminate {
                        Mark::Exact
                    } else if is_soft_token(rt) {
                        Mark::MissingVowel
                    } else {
                        Mark::Missing
                    };
                    j -= 1;
                }
                _ => i -= 1,
            }
        }
        DpResult {
            start: j,
            end,
            cost,
        }
    }
}

/// One recorded mistake.
#[derive(Debug, Clone, Copy)]
pub struct MistakeRecord {
    /// Passage-relative word index.
    pub index: u32,
    /// Kind.
    pub kind: MistakeKind,
    /// Confidence.
    pub confidence: f32,
    /// Whether the reader later corrected it (or the judge dismissed it).
    pub resolved: bool,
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

    /// Final confirmation of a held (suspected) mistake (prefers non-`Added` if both coexist).
    pub fn confirm(&mut self, index: u32, out: &mut Vec<AlignEvent>) {
        if let Some(pos) = self
            .held
            .iter()
            .position(|&(i, k)| i == index && k != MistakeKind::Added)
            .or_else(|| self.held.iter().position(|&(i, _)| i == index))
        {
            let (_, kind) = self.held.remove(pos);
            if kind != MistakeKind::Added {
                self.soft_held.retain(|&i| i != index);
            }
            self.finalise_mistake(index as usize, kind, 0.5, out);
        }
    }

    /// Final confirmation of a held (suspected) mistake filtered by `added`
    /// (`MistakeKind::Added` vs `Wrong`/`Omitted`).
    pub fn confirm_kind(&mut self, index: u32, added: bool, out: &mut Vec<AlignEvent>) {
        if let Some(pos) = self
            .held
            .iter()
            .position(|&(i, k)| i == index && (k == MistakeKind::Added) == added)
        {
            let (_, kind) = self.held.remove(pos);
            if !added {
                self.soft_held.retain(|&i| i != index);
            }
            self.finalise_mistake(index as usize, kind, 0.5, out);
        }
    }

    /// Confirms every still-held hard suspect (both regular and `Added`), returning how many were
    /// confirmed so end-of-take fail-open never leaves any confirmed suspect orphaned in `self.held`.
    /// Borderline "unsure" suspects (`soft_held`) that never received a judge verdict are released
    /// cleanly as `Revealed` rather than turned red unchecked.
    pub fn confirm_all_held(&mut self, out: &mut Vec<AlignEvent>) -> usize {
        let remaining: Vec<(u32, MistakeKind)> = std::mem::take(&mut self.held);
        let soft: Vec<u32> = std::mem::take(&mut self.soft_held);
        let mut count = 0usize;
        for (index, kind) in remaining {
            if kind != MistakeKind::Added && soft.contains(&index) {
                self.set_status(index as usize, WordStatus::Revealed, out);
                continue;
            }
            self.finalise_mistake(index as usize, kind, 0.5, out);
            count += 1;
        }
        count
    }

    /// Judge dismissed a suspected mistake: the word counts as recited (prefers non-`Added`).
    pub fn dismiss(&mut self, index: u32, out: &mut Vec<AlignEvent>) {
        let added = !self
            .held
            .iter()
            .any(|&(i, k)| i == index && k != MistakeKind::Added)
            && !self
                .mistakes
                .iter()
                .any(|m| m.index == index && m.kind != MistakeKind::Added && !m.resolved);
        self.dismiss_kind(index, added, out);
    }

    /// Dismisses a held suspect (and removes any matching recorded mistake) filtered strictly by
    /// `added` (`MistakeKind::Added` vs `Wrong`/`Omitted`).
    ///
    /// Dismissing an `Added` suspect never overwrites `self.status[index]` (so a coexisting
    /// regular `Mistake` or `Skipped` status on the same word is preserved).
    pub fn dismiss_kind(&mut self, index: u32, added: bool, out: &mut Vec<AlignEvent>) {
        if let Some(pos) = self
            .held
            .iter()
            .position(|&(i, k)| i == index && (k == MistakeKind::Added) == added)
        {
            let (_, kind) = self.held.remove(pos);
            if kind != MistakeKind::Added {
                self.soft_held.retain(|&i| i != index);
                self.set_status(index as usize, WordStatus::Revealed, out);
            }
        }
        self.mistakes
            .retain(|m| !(m.index == index && (m.kind == MistakeKind::Added) == added));
    }

    /// Words currently held for the judge.
    #[must_use]
    pub fn held(&self) -> &[(u32, MistakeKind)] {
        &self.held
    }

    fn finalise_mistake(
        &mut self,
        index: usize,
        kind: MistakeKind,
        confidence: f32,
        out: &mut Vec<AlignEvent>,
    ) {
        // `Added` marks sit in the gap before `index` and must not overwrite the word's own
        // `Revealed`/`Mistake`/`Skipped` status.
        if kind != MistakeKind::Added {
            let status = match kind {
                MistakeKind::Omitted => WordStatus::Skipped,
                _ => WordStatus::Mistake,
            };
            self.set_status(index, status, out);
        }
        let idx = index as u32;
        if !self
            .mistakes
            .iter()
            .any(|m| m.index == idx && m.kind == kind && !m.resolved)
        {
            self.mistakes.push(MistakeRecord {
                index: idx,
                kind,
                confidence,
                resolved: false,
            });
        }
        let (start_frame, end_frame) = self.frames.get(index).copied().unwrap_or((0, 0));
        out.push(AlignEvent::Mistake(MistakeEvent {
            index: idx,
            kind,
            confidence,
            start_frame,
            end_frame,
        }));
    }

    fn settle_word(
        &mut self,
        index: usize,
        outcome: Option<(MistakeKind, f32)>,
        out: &mut Vec<AlignEvent>,
    ) {
        match outcome {
            None => {
                self.set_status(index, WordStatus::Revealed, out);
                if self.cfg.resolve_on_restart {
                    let idx = index as u32;
                    for m in &mut self.mistakes {
                        if m.index == idx && m.kind != MistakeKind::Added && !m.resolved {
                            m.resolved = true;
                            out.push(AlignEvent::Resolved { index: idx });
                        }
                    }
                }
            }
            Some((kind, conf)) => {
                if !self.cfg.check_mistakes {
                    // Checking is OFF (`recitationCheckMistakes == false`): keep following and
                    // revealing words along the passage without emitting Mistake/Skipped statuses,
                    // Suspects, or mistake records.
                    self.set_status(index, WordStatus::Revealed, out);
                    return;
                }
                if self.cfg.hold_for_judge {
                    let is_added = kind == MistakeKind::Added;
                    // The reader is past a held word: it shows as passed until the judge
                    // answers, or the cursor would stay on it.
                    if !is_added && self.status[index] == WordStatus::Current {
                        self.set_status(index, WordStatus::Revealed, out);
                    }
                    if !self
                        .held
                        .iter()
                        .any(|&(i, k)| i as usize == index && (k == MistakeKind::Added) == is_added)
                    {
                        self.held.push((index as u32, kind));
                        let (start_frame, end_frame) =
                            self.frames.get(index).copied().unwrap_or((0, 0));
                        out.push(AlignEvent::Suspect(MistakeEvent {
                            index: index as u32,
                            kind,
                            confidence: conf,
                            start_frame,
                            end_frame,
                        }));
                    }
                } else {
                    self.finalise_mistake(index, kind, conf, out);
                }
            }
        }
    }

    fn emit_unsure_suspect(&mut self, index: usize, conf: f32, out: &mut Vec<AlignEvent>) {
        if !self.cfg.check_mistakes || !self.cfg.hold_for_judge {
            return;
        }
        let idx = index as u32;
        if !self
            .held
            .iter()
            .any(|&(i, k)| i == idx && k != MistakeKind::Added)
        {
            self.held.push((idx, MistakeKind::Wrong));
            if !self.soft_held.contains(&idx) {
                self.soft_held.push(idx);
            }
            let (start_frame, end_frame) = self.frames.get(index).copied().unwrap_or((0, 0));
            out.push(AlignEvent::Suspect(MistakeEvent {
                index: idx,
                kind: MistakeKind::Wrong,
                confidence: conf,
                start_frame,
                end_frame,
            }));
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

    fn word_range(&self, w: usize, base: usize, res: &DpResult) -> (usize, usize) {
        let ws = self.word_off[w] as usize;
        let we = self.word_off[w + 1] as usize;
        let lo = ws.max(base + res.start);
        let hi = we.min(base + res.end);
        (lo, hi.max(lo))
    }

    fn word_fraction(&self, w: usize, base: usize, res: &DpResult) -> f32 {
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
    fn word_has_consonant_defect(&self, w: usize, base: usize, res: &DpResult) -> bool {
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
    fn unaligned_tokens_in_slot(&self, w: usize, base: usize) -> usize {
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

    fn word_covered_tokens(&self, w: usize, base: usize, res: &DpResult) -> usize {
        let (lo, hi) = self.word_range(w, base, res);
        (lo..hi)
            .filter_map(|p| self.dp.marks.get(p - base))
            .filter(|mk| mk.matched())
            .count()
    }

    fn word_has_no_alignment(&self, w: usize, base: usize, res: &DpResult) -> bool {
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

    fn word_confidence(&self, w: usize, base: usize, res: &DpResult) -> f32 {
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
    fn alt_form_score(&self, w: usize, base: usize, res: &DpResult) -> f32 {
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

    fn record_word_frames(&mut self, w: usize, base: usize, res: &DpResult) {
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

    fn detect_added(&mut self, base: usize, upto: usize, out: &mut Vec<AlignEvent>) {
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
    fn drop_closing_repeat(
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
    fn similarity_to_words_from(&self, run: &[u8], start: usize) -> f32 {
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
    fn repeats_nearby_words(&self, start: usize, len: usize, w: usize) -> bool {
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

    /// Maps a resync alignment start position `abs_start` to its passage word index, snapping
    /// forward to `w + 1` when `abs_start` merely grazed the trailing `<= 2` phonemes of word `w`
    /// (preventing a cross-ayah/cross-surah jump from falsely marking the preceding word `Wrong`).
    fn snap_resync_target(&self, abs_start: usize) -> usize {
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
    fn resync_landing(&self, abs_start: usize, lo: usize, from: usize) -> (usize, usize) {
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

    /// How many tokens at the start of `spoken` (at its end with `at_end`) clearly say word `w`.
    fn tokens_saying(&self, w: usize, spoken: &[u8], at_end: bool) -> Option<usize> {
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
    fn broken_off(&self, w: usize, base: usize, res: &DpResult) -> bool {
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

    /// The alignment may give a word that was read to the words left out after it: when the
    /// first word it fails from the settled boundary is clearly said by the tokens at that
    /// place, settles up to it as recited and drops those tokens.
    fn settle_words_read(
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
    fn try_restart(&mut self, forward_avg: f32, out: &mut Vec<AlignEvent>) -> bool {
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
    fn whole_ayat_skipped(&self, from_w: usize, to_w: usize) -> usize {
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
    fn skipped_words_to_mark(&self, from_w: usize, to_w: usize) -> Vec<usize> {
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
    fn try_resync(&mut self, forward_avg: f32, out: &mut Vec<AlignEvent>) -> bool {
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

    fn restart_at(&mut self, target: usize, keep_from: usize, out: &mut Vec<AlignEvent>) {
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
        for w in target..upto {
            if self.status[w] != WordStatus::Pending {
                self.set_status(w, WordStatus::Pending, out);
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

/// Confusable- and vowel-weighted similarity `1 - cost / max_weight` over phoneme ids
/// (used for `waqf` / `iso` / `we` alternative pronunciation forms so natural vowel-length
/// or pausal differences never trigger false mistakes).
fn similarity(a: &[u8], b: &[u8]) -> f32 {
    let (n, m) = (a.len(), b.len());
    if n == 0 || m == 0 || n >= 64 || m >= 64 {
        return 0.0;
    }
    let mut prev: [f32; 64] = [0.0; 64];
    let mut cur: [f32; 64] = [0.0; 64];
    for j in 1..=m {
        prev[j] = prev[j - 1] + gap_cost(b[j - 1]);
    }
    for i in 1..=n {
        cur[0] = prev[0] + gap_cost(a[i - 1]);
        for j in 1..=m {
            let diag = prev[j - 1] + sub_cost(a[i - 1], b[j - 1]);
            let ins = prev[j] + gap_cost(a[i - 1]);
            let del = cur[j - 1] + gap_cost(b[j - 1]);
            cur[j] = diag.min(ins).min(del);
        }
        std::mem::swap(&mut prev, &mut cur);
    }
    let norm = a
        .iter()
        .map(|&t| gap_cost(t))
        .sum::<f32>()
        .max(b.iter().map(|&t| gap_cost(t)).sum::<f32>())
        .max(1.0);
    (1.0 - prev[m] / norm).clamp(0.0, 1.0)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::tokens::{char_of, id_of};

    const MINI: &[u8] = include_bytes!("../tests/fixtures/ref-mini.json");

    pub(crate) fn reference() -> Arc<ReferenceIndex> {
        Arc::new(ReferenceIndex::from_json_bytes(MINI).expect("fixture"))
    }

    /// Phonemes a perfect reader's ASR would emit for passage words `[a, b)` (connected speech).
    pub(crate) fn speak(r: &ReferenceIndex, a: u32, b: u32) -> Vec<u8> {
        (a..b)
            .flat_map(|g| r.primary_form(g).iter().copied())
            .collect()
    }

    pub(crate) fn tokens_from(ids: &[u8], start_frame: u32) -> Vec<DecodedToken> {
        ids.iter()
            .enumerate()
            .map(|(i, &id)| DecodedToken {
                id,
                start_frame: start_frame + i as u32 * 2,
                end_frame: start_frame + i as u32 * 2,
                conf: 0.95,
            })
            .collect()
    }

    fn statuses(a: &Aligner) -> Vec<WordStatus> {
        (0..a.word_count()).map(|i| a.status(i)).collect()
    }

    fn fatiha(r: &Arc<ReferenceIndex>, cfg: AlignerConfig) -> Aligner {
        let (s, e) = r.passage_range((1, 1), (1, 7)).expect("range");
        Aligner::new(Arc::clone(r), s, e, cfg)
    }

    fn feed(a: &mut Aligner, ids: &[u8], frame: u32, out: &mut Vec<AlignEvent>) {
        for chunk in ids.chunks(5) {
            let toks = tokens_from(chunk, frame);
            a.push_tokens(&toks, out);
        }
    }

    #[test]
    fn exact_recitation_reveals_every_word_in_order() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut out = Vec::new();
        feed(&mut a, &speak(&r, 0, 29), 0, &mut out);
        a.finish(&mut out);
        assert!(
            statuses(&a).iter().all(|s| *s == WordStatus::Revealed),
            "{:?}",
            statuses(&a)
        );
        assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
        assert_eq!(a.cursor(), 29);
    }

    #[test]
    fn reveals_progressively_with_current_marker() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut out = Vec::new();
        // First ayah (4 words) + start of second.
        feed(&mut a, &speak(&r, 0, 6), 0, &mut out);
        let st = statuses(&a);
        assert_eq!(&st[..4], &[WordStatus::Revealed; 4]);
        assert!(st[4..].contains(&WordStatus::Current));
        assert_eq!(st[28], WordStatus::Pending);
        assert!(out.iter().any(|e| matches!(e, AlignEvent::Word(_))));
    }

    #[test]
    fn dropped_vowels_and_confusable_letters_are_tolerated() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut ids = speak(&r, 0, 12);
        // Drop every 4th vowel, swap one ء for ع.
        let mut k = 0;
        ids.retain(|&t| {
            if crate::tokens::is_vowel(t) {
                k += 1;
                k % 4 != 0
            } else {
                true
            }
        });
        let hamza = id_of('ء').expect("hamza");
        let ain = id_of('ع').expect("ain");
        for t in &mut ids {
            if *t == hamza {
                *t = ain;
                break;
            }
        }
        let mut out = Vec::new();
        feed(&mut a, &ids, 0, &mut out);
        a.finish(&mut out);
        assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
        assert!(
            statuses(&a)[..12]
                .iter()
                .all(|s| *s == WordStatus::Revealed)
        );
    }

    #[test]
    fn omitted_word_is_skipped_and_reader_continues() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut ids = speak(&r, 0, 2);
        ids.extend(speak(&r, 3, 12)); // skip word 2 (الرحمن)
        let mut out = Vec::new();
        feed(&mut a, &ids, 0, &mut out);
        a.finish(&mut out);
        let st = statuses(&a);
        assert_eq!(st[2], WordStatus::Skipped, "{st:?}");
        assert_eq!(st[0], WordStatus::Revealed);
        assert_eq!(st[3], WordStatus::Revealed);
        assert_eq!(st[11], WordStatus::Revealed);
        assert!(
            a.mistakes()
                .iter()
                .any(|m| m.index == 2 && m.kind == MistakeKind::Omitted)
        );
    }

    #[test]
    fn wrong_word_is_a_mistake_but_neighbours_stay_correct() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut ids = speak(&r, 0, 2);
        // Replace word 2 with the phonemes of a different word (الحمد, ayah 2 word 0).
        ids.extend(speak(&r, 4, 5));
        ids.extend(speak(&r, 3, 12));
        let mut out = Vec::new();
        feed(&mut a, &ids, 0, &mut out);
        a.finish(&mut out);
        let st = statuses(&a);
        assert_eq!(st[2], WordStatus::Mistake, "{st:?}");
        assert_eq!(st[1], WordStatus::Revealed);
        assert_eq!(st[3], WordStatus::Revealed);
    }

    #[test]
    fn restart_recovers_and_resolves_earlier_mistake() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut out = Vec::new();
        // First attempt: word 2 wrong, continue to word 8.
        let mut ids = speak(&r, 0, 2);
        ids.extend(speak(&r, 4, 5));
        ids.extend(speak(&r, 3, 9));
        feed(&mut a, &ids, 0, &mut out);
        // Restart from the beginning, now correct up to word 12.
        feed(&mut a, &speak(&r, 0, 12), 1000, &mut out);
        a.finish(&mut out);
        let st = statuses(&a);
        assert!(out.iter().any(|e| matches!(e, AlignEvent::Restart { .. })));
        assert_eq!(st[2], WordStatus::Revealed, "{st:?}");
        assert!(
            a.mistakes().iter().all(|m| m.resolved),
            "{:?}",
            a.mistakes()
        );
        assert_eq!(st[11], WordStatus::Revealed);
    }

    #[test]
    fn far_forward_jump_resyncs_without_false_mistakes() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut out = Vec::new();
        feed(&mut a, &speak(&r, 0, 4), 0, &mut out);
        // Jump to ayah 6 (words 21..).
        feed(&mut a, &speak(&r, 21, 29), 500, &mut out);
        a.finish(&mut out);
        let st = statuses(&a);
        assert_eq!(st[28], WordStatus::Revealed, "{st:?}");
        assert_eq!(st[10], WordStatus::Pending);
        assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
    }

    #[test]
    fn unrelated_noise_marks_nothing() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut out = Vec::new();
        let noise: Vec<u8> = vec![2, 31, 33, 5, 5, 32, 17, 3, 36, 12, 30, 2, 8, 8, 31, 19];
        feed(&mut a, &noise, 0, &mut out);
        assert!(a.mistakes().is_empty(), "{:?}", a.mistakes());
        assert!(
            !statuses(&a)
                .iter()
                .any(|s| matches!(s, WordStatus::Mistake | WordStatus::Skipped))
        );
    }

    #[test]
    fn judge_hold_defers_and_confirm_or_dismiss_finalises() {
        let r = reference();
        let cfg = AlignerConfig {
            hold_for_judge: true,
            ..AlignerConfig::default()
        };
        let mut a = fatiha(&r, cfg);
        let mut out = Vec::new();
        let mut ids = speak(&r, 0, 2);
        ids.extend(speak(&r, 4, 5));
        ids.extend(speak(&r, 3, 12));
        feed(&mut a, &ids, 0, &mut out);
        a.finish(&mut out);
        assert!(
            out.iter()
                .any(|e| matches!(e, AlignEvent::Suspect(m) if m.index == 2))
        );
        assert!(a.mistakes().is_empty());
        assert_eq!(a.held().len(), 1);
        let mut out2 = Vec::new();
        a.confirm(2, &mut out2);
        assert_eq!(a.status(2), WordStatus::Mistake);
        assert_eq!(a.mistakes().len(), 1);
        // Dismissal path on a fresh aligner.
        let mut b = fatiha(&r, cfg);
        let mut o = Vec::new();
        feed(&mut b, &ids, 0, &mut o);
        b.finish(&mut o);
        b.dismiss(2, &mut o);
        assert_eq!(b.status(2), WordStatus::Revealed);
        assert!(b.mistakes().is_empty());
    }

    #[test]
    fn similarity_prefers_matching_forms() {
        let a: Vec<u8> = "لAهi".chars().filter_map(id_of).collect();
        let b: Vec<u8> = "ءaلAهi".chars().filter_map(id_of).collect();
        assert!(similarity(&a, &a) > 0.99);
        assert!(similarity(&a, &b) < similarity(&a, &a));
        assert_eq!(char_of(a[0]), Some('ل'));
    }

    #[test]
    fn check_mistakes_false_follows_and_reveals_with_zero_mistakes_or_suspects() {
        let r = reference();
        let extra = r.primary_form(r.ayah_word_range(114, 5).expect("114:5").0 + 1);
        let wrong_tok = r.primary_form(r.ayah_word_range(112, 3).expect("112:3").0);

        // Build three distinct mistake cases (wrong, omitted, added + trailing noise) and verify
        // EACH one produces a real mistake when `check_mistakes = true`, then produces ZERO
        // mistakes/suspects and normal reveal/cursor progression when `check_mistakes = false`!
        let mut wrong_ids = speak(&r, 0, 2);
        wrong_ids.extend_from_slice(wrong_tok); // wrong word 2
        wrong_ids.extend(speak(&r, 3, 8));

        let mut omitted_ids = speak(&r, 0, 2);
        omitted_ids.extend(speak(&r, 3, 8)); // omitted word 2

        let mut added_ids = speak(&r, 0, 2);
        added_ids.extend_from_slice(extra); // added word before word 2
        added_ids.extend(speak(&r, 2, 8));
        added_ids.extend_from_slice(extra); // trailing unaligned noise after word 7

        let cases = [
            ("wrong", wrong_ids, MistakeKind::Wrong),
            ("omitted", omitted_ids, MistakeKind::Omitted),
            ("added", added_ids, MistakeKind::Added),
        ];

        for (label, ids, expected_kind) in &cases {
            // Baseline control (`check_mistakes = true`): proves this input triggers a real mistake.
            let mut baseline = fatiha(&r, AlignerConfig::default());
            let mut base_out = Vec::new();
            feed(&mut baseline, ids, 0, &mut base_out);
            baseline.finish(&mut base_out);
            assert!(
                baseline.mistakes().iter().any(|m| m.kind == *expected_kind),
                "{label}: control with check_mistakes=true must detect {expected_kind:?}, got {:?}",
                baseline.mistakes()
            );

            // Under test (`check_mistakes = false`, with both `hold_for_judge = false` & `true`):
            for hold in [false, true] {
                let cfg = AlignerConfig {
                    check_mistakes: false,
                    hold_for_judge: hold,
                    ..AlignerConfig::default()
                };
                let mut a = fatiha(&r, cfg);
                let mut out = Vec::new();
                feed(&mut a, ids, 0, &mut out);
                a.finish(&mut out);

                assert!(
                    !out.iter()
                        .any(|e| matches!(e, AlignEvent::Mistake(_) | AlignEvent::Suspect(_))),
                    "{label} (hold={hold}): check_mistakes=false must emit zero Mistake/Suspect events"
                );
                assert!(
                    a.mistakes().is_empty(),
                    "{label} (hold={hold}): mistakes not empty"
                );
                assert!(a.held().is_empty(), "{label} (hold={hold}): held not empty");
                let st = statuses(&a);
                assert!(
                    !st.iter()
                        .any(|s| matches!(s, WordStatus::Mistake | WordStatus::Skipped)),
                    "{label} (hold={hold}): no word may be Mistake/Skipped, got {st:?}"
                );
                assert_eq!(st[0], WordStatus::Revealed, "{label} (hold={hold})");
                assert_eq!(st[7], WordStatus::Revealed, "{label} (hold={hold})");
                assert_eq!(
                    st[8],
                    WordStatus::Current,
                    "{label} (hold={hold}): trailing noise must not reveal unrecited word 8"
                );
                assert_eq!(a.cursor(), 8, "{label} (hold={hold})");
            }
        }
    }

    // @ai-start
    fn passage(r: &Arc<ReferenceIndex>, from: (u16, u16), to: (u16, u16)) -> (Aligner, u32) {
        let (s, e) = r.passage_range(from, to).expect("range");
        (
            Aligner::new(Arc::clone(r), s, e, AlignerConfig::default()),
            s,
        )
    }

    /// Feeds each take in turn, pausing between them when `pause`, then finishes.
    fn recite(a: &mut Aligner, takes: &[Vec<u8>], pause: bool) -> Vec<AlignEvent> {
        let mut out = Vec::new();
        for (n, ids) in takes.iter().enumerate() {
            if pause && n > 0 {
                a.on_pause(&mut out);
            }
            feed(a, ids, n as u32 * 1000, &mut out);
        }
        a.finish(&mut out);
        out
    }

    fn marked(a: &Aligner) -> Vec<(u32, MistakeKind)> {
        a.mistakes()
            .iter()
            .filter(|m| !m.resolved)
            .map(|m| (m.index, m.kind))
            .collect()
    }

    fn restarts(out: &[AlignEvent]) -> Vec<u32> {
        out.iter()
            .filter_map(|e| match e {
                AlignEvent::Restart { index } => Some(*index),
                _ => None,
            })
            .collect()
    }

    fn all_revealed(a: &Aligner) -> bool {
        statuses(a).iter().all(|s| *s == WordStatus::Revealed)
    }

    #[test]
    fn rereading_the_last_words_after_a_pause_marks_nothing() {
        let r = reference();
        for (to, cut, resume) in [((1, 7), 4, 2), ((2, 5), 10, 8)] {
            let from = (to.0, 1);
            let (mut a, s) = passage(&r, from, to);
            let end = s + a.word_count() as u32;
            let takes = [speak(&r, s, s + cut), speak(&r, s + resume, end)];
            recite(&mut a, &takes, true);
            assert!(marked(&a).is_empty(), "{to:?}: {:?}", marked(&a));
            assert!(all_revealed(&a), "{to:?}: {:?}", statuses(&a));
        }
    }

    #[test]
    fn a_resumed_word_with_its_opening_gone_is_not_judged_again() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        recite(&mut a, &[speak(&r, 0, 9), speak(&r, 5, 29)], false);
        assert!(marked(&a).is_empty(), "{:?}", marked(&a));
        assert!(all_revealed(&a), "{:?}", statuses(&a));
    }

    /// A passage in which 1:2 recurs after every other ayah, as a refrain does.
    fn refrain() -> Arc<ReferenceIndex> {
        let doc: serde_json::Value = serde_json::from_slice(MINI).expect("json");
        let order = [
            (112, 1),
            (1, 2),
            (112, 3),
            (1, 2),
            (114, 5),
            (1, 2),
            (114, 6),
        ];
        let ayahs: Vec<serde_json::Value> = order
            .iter()
            .zip(1..)
            .map(|(&(s, a), n)| {
                let mut ayah = doc["ayahs"]
                    .as_array()
                    .expect("ayahs")
                    .iter()
                    .find(|x| x["s"] == s && x["a"] == a)
                    .expect("ayah")
                    .clone();
                ayah["s"] = 1.into();
                ayah["a"] = n.into();
                ayah
            })
            .collect();
        // The loader streams the file and needs the inventory ahead of the ayahs.
        let json = format!(
            r#"{{"inventory":{},"ayahs":{}}}"#,
            doc["inventory"],
            serde_json::Value::from(ayahs)
        );
        Arc::new(ReferenceIndex::from_json_bytes(json.as_bytes()).expect("refrain"))
    }

    #[test]
    fn repeating_a_refrain_restarts_at_its_nearest_copy() {
        let r = refrain();
        let (mut a, _) = passage(&r, (1, 1), (1, 7));
        // The second copy (words 12..16) is read, repeated after a breath, and passed.
        let out = recite(&mut a, &[speak(&r, 0, 16), speak(&r, 12, 28)], true);
        assert!(
            restarts(&out).iter().all(|&i| i >= 12),
            "{:?}",
            restarts(&out)
        );
        assert!(!restarts(&out).is_empty());
        assert!(marked(&a).is_empty(), "{:?}", marked(&a));
        assert!(all_revealed(&a), "{:?}", statuses(&a));
    }

    #[test]
    fn an_omission_before_an_earlier_phrase_is_not_a_restart() {
        let r = reference();
        // 1:2 without its last word, then 1:3, whose two words 1:1 also ends with.
        let mut ids = speak(&r, 0, 7);
        ids.extend(speak(&r, 8, 29));
        for chunk in [4, 5, 11] {
            let mut a = fatiha(&r, AlignerConfig::default());
            let mut out = Vec::new();
            for (n, c) in (0..).zip(ids.chunks(chunk)) {
                a.push_tokens(&tokens_from(c, n * chunk as u32 * 2), &mut out);
            }
            a.finish(&mut out);
            assert!(restarts(&out).is_empty(), "{chunk}: {:?}", restarts(&out));
            // The word before the gap can lose its last sounds to the alignment.
            let indexes: Vec<u32> = marked(&a).iter().map(|m| m.0).collect();
            assert!(
                indexes == [7] || indexes == [6, 7],
                "{chunk}: {:?}",
                marked(&a)
            );
        }
    }

    #[test]
    fn repeating_the_words_just_read_is_not_an_added_word() {
        let r = reference();
        // The second case splits the repeated word across the two readings.
        for (to, cut) in [((1, 7), 6), ((2, 5), 16)] {
            let (mut a, s) = passage(&r, (to.0, 1), to);
            let end = s + a.word_count() as u32;
            let mut ids = speak(&r, s, s + cut);
            ids.extend(speak(&r, s + cut - 1, end));
            recite(&mut a, &[ids], false);
            assert!(marked(&a).is_empty(), "{to:?}: {:?}", marked(&a));
        }
    }

    #[test]
    fn a_closing_repeat_of_the_last_word_marks_nothing() {
        let r = reference();
        for cut in 2..29 {
            // A word that comes again just ahead may as well be a skip to it.
            if (cut..(cut + 4).min(29)).any(|g| r.primary_form(g) == r.primary_form(cut - 1)) {
                continue;
            }
            let last = speak(&r, cut - 1, cut);
            let mut run_on = speak(&r, 0, cut);
            run_on.extend(&last);
            // Stopping there, after a breath or not, and going on after a breath.
            let takes = [
                vec![run_on.clone()],
                vec![speak(&r, 0, cut), last],
                vec![run_on, speak(&r, cut, 29)],
            ];
            for (n, take) in takes.iter().enumerate() {
                let mut a = fatiha(&r, AlignerConfig::default());
                recite(&mut a, take, true);
                let read = if n == 2 { 29 } else { cut as usize };
                let what = format!("word {} take {n}", cut - 1);
                assert!(marked(&a).is_empty(), "{what}: {:?}", marked(&a));
                // A short word ahead may show as read on the repeat's sounds.
                let st = statuses(&a);
                assert!(
                    st[..read].iter().all(|s| *s == WordStatus::Revealed),
                    "{what}: {st:?}"
                );
            }
        }
    }

    #[test]
    fn a_skip_before_the_last_word_said_is_still_marked() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let mut ids = speak(&r, 0, 4);
        ids.extend(speak(&r, 5, 6));
        recite(&mut a, &[ids], false);
        assert_eq!(marked(&a).first().map(|m| m.0), Some(4), "{:?}", marked(&a));
    }

    #[test]
    fn a_foreign_word_before_the_expected_one_is_added_not_a_restart() {
        let r = reference();
        let mut a = fatiha(&r, AlignerConfig::default());
        let foreign = r.ayah_word_range(2, 2).expect("2:2").0 + 6;
        let mut ids = speak(&r, 0, 1);
        ids.extend(speak(&r, foreign, foreign + 1));
        ids.extend(speak(&r, 1, 29));
        let out = recite(&mut a, &[ids], false);
        assert!(restarts(&out).is_empty(), "{:?}", restarts(&out));
        assert_eq!(marked(&a), [(1, MistakeKind::Added)]);
    }
    // @ai-end
}
