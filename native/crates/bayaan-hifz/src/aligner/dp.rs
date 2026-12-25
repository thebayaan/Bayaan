//! Edit distance between spoken and expected phonemes: costs, alignment and similarity.

use crate::tokens::{GHUNNAH, confusable, is_soft_token, is_vowel};

/// Alignment costs closer than this are equal (`f32` rounding).
const TIE_COST: f32 = 1e-3;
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
pub(super) enum Mark {
    /// Outside the aligned span.
    Outside,
    Exact,
    Close,
    Sub,
    Missing,
    MissingVowel,
}

impl Mark {
    pub(super) fn weight(self) -> f32 {
        match self {
            Self::Exact => 1.0,
            Self::Close => 0.65,
            Self::MissingVowel => 0.55,
            _ => 0.0,
        }
    }
    pub(super) fn matched(self) -> bool {
        matches!(self, Self::Exact | Self::Close)
    }
}

/// Edit-distance workspace (allocated once).
#[derive(Debug, Default)]
pub(super) struct Dp {
    pub(super) prev: Vec<f32>,
    pub(super) cur: Vec<f32>,
    pub(super) trace: Vec<u8>,
    pub(super) marks: Vec<Mark>,
    /// For each hyp token, the aligned reference offset (or `u32::MAX`).
    pub(super) hyp_pos: Vec<u32>,
}

pub(super) struct DpResult {
    /// Aligned reference span `[start, end)` relative to the window.
    pub(super) start: usize,
    pub(super) end: usize,
    /// Total edit cost of the best alignment.
    pub(super) cost: f32,
}

impl Dp {
    /// Aligns all of `h` to a span of `r`. `near_end` breaks ties between equally cheap spans
    /// (repeated phrases) in favour of the one ending closest to it; otherwise the first wins.
    pub(super) fn run(
        &mut self,
        h: &[u8],
        r: &[u8],
        start_pen: f32,
        near_end: Option<usize>,
    ) -> DpResult {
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

/// Confusable- and vowel-weighted similarity `1 - cost / max_weight` over phoneme ids
/// (used for `waqf` / `iso` / `we` alternative pronunciation forms so natural vowel-length
/// or pausal differences never trigger false mistakes).
pub(super) fn similarity(a: &[u8], b: &[u8]) -> f32 {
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
