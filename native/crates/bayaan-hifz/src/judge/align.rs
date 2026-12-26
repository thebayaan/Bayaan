//! CTC best-path scoring of a word inside its context, and where it sits on that path.

use super::*;

/// One stretch of tokens through time (port of `ctc.ts::stretch`).
///
/// `exit[i]` is the best score with frames `0..i` consumed and the stretch finished at frame
/// `i - 1`. `entry[i]` is what the stretch may start from at frame `i` (`None` = free
/// frames). `cut_start` lets the path start on any token at frame 0.
pub(super) fn stretch(
    rel: &[f32],
    frames: usize,
    tokens: &[u8],
    entry: Option<&[f64]>,
    cut_start: bool,
    step: i64,
    first: i64,
) -> Vec<f64> {
    let m = tokens.len();
    let mut exit = vec![NONE; frames + 1];
    if m == 0 {
        return exit;
    }
    let mut tok = vec![NONE; m];
    let mut blk = vec![NONE; m];
    let mut new_tok = vec![0.0f64; m];
    let mut new_blk = vec![0.0f64; m];
    exit[0] = if cut_start { 0.0 } else { NONE };
    for i in 0..frames {
        let t = usize::try_from(first + step * i as i64).unwrap_or(0);
        let row = t * VOCAB;
        let blank = f64::from(rel[row + BLANK]);
        let from = entry.map_or(0.0, |e| e[i]);
        for j in 0..m {
            let mut prev = tok[j];
            if j == 0 {
                if from > prev {
                    prev = from;
                }
            } else {
                if blk[j - 1] > prev {
                    prev = blk[j - 1];
                }
                if tokens[j] != tokens[j - 1] && tok[j - 1] > prev {
                    prev = tok[j - 1];
                }
            }
            if cut_start && i == 0 && prev < 0.0 {
                prev = 0.0;
            }
            new_tok[j] = if prev <= NONE {
                NONE
            } else {
                prev + f64::from(rel[row + usize::from(tokens[j])])
            };
            let mut stay = if tok[j] > blk[j] { tok[j] } else { blk[j] };
            if cut_start && i == 0 && stay < 0.0 {
                stay = 0.0;
            }
            new_blk[j] = if stay <= NONE { NONE } else { stay + blank };
        }
        tok.copy_from_slice(&new_tok);
        blk.copy_from_slice(&new_blk);
        exit[i + 1] = if tok[m - 1] > blk[m - 1] {
            tok[m - 1]
        } else {
            blk[m - 1]
        };
    }
    exit
}

pub(super) fn blanks_from_edge(rel: &[f32], frames: usize, step: i64, first: i64) -> Vec<f64> {
    let mut out = vec![0.0f64; frames + 1];
    for i in 0..frames {
        let t = usize::try_from(first + step * i as i64).unwrap_or(0);
        out[i + 1] = out[i] + f64::from(rel[t * VOCAB + BLANK]);
    }
    out
}

/// One slice prepared for one place in the text (`ctc.ts::PreparedSlice`).
#[derive(Debug)]
pub struct Prepared {
    pub(super) rel: Vec<f32>,
    pub(super) frames: usize,
    pub(super) exit_l: Vec<f64>,
    pub(super) exit_r: Vec<f64>,
    pub(super) exit_rest: Vec<f64>,
}

impl Prepared {
    /// Left context exit scores (`len == frames + 1`).
    #[must_use]
    pub fn exit_l(&self) -> &[f64] {
        &self.exit_l
    }

    /// Right context exit scores (`len == frames + 1`).
    #[must_use]
    pub fn exit_r(&self) -> &[f64] {
        &self.exit_r
    }

    /// Right context exit scores for "no word" (`len == frames + 1`).
    #[must_use]
    pub fn exit_rest(&self) -> &[f64] {
        &self.exit_rest
    }
}

/// Prepares a slice: `left` = tokens of the left context (each word followed by `WORD`),
/// `right` = tokens of the right context (each word preceded by `WORD`).
#[must_use]
pub fn prepare(
    rel: Vec<f32>,
    frames: usize,
    left: &[u8],
    right: &[u8],
    first_within: Option<usize>,
) -> Prepared {
    let left_tokens: &[u8] = if left.is_empty() { &[WORD] } else { left };
    let mut exit_l = stretch(&rel, frames, left_tokens, None, true, 1, 0);
    if left.is_empty()
        && let Some(fw) = first_within
    {
        for v in exit_l.iter_mut().skip(fw + 1) {
            *v = NONE;
        }
    }
    let blanks_l = blanks_from_edge(&rel, frames, 1, 0);
    for (e, b) in exit_l.iter_mut().zip(&blanks_l) {
        if *b > *e {
            *e = *b;
        }
    }
    let right_tokens: Vec<u8> = if right.is_empty() {
        vec![WORD]
    } else {
        right.iter().rev().copied().collect()
    };
    let last = frames as i64 - 1;
    let mut exit_r = stretch(&rel, frames, &right_tokens, None, true, -1, last);
    let blanks_r = blanks_from_edge(&rel, frames, -1, last);
    for (e, b) in exit_r.iter_mut().zip(&blanks_r) {
        if *b > *e {
            *e = *b;
        }
    }
    let mut exit_rest = blanks_r.clone();
    if !right.is_empty() {
        let shorter = &right_tokens[..right_tokens.len() - 1];
        exit_rest = stretch(&rel, frames, shorter, None, true, -1, last);
        for (e, b) in exit_rest.iter_mut().zip(&blanks_r) {
            if *b > *e {
                *e = *b;
            }
        }
    }
    Prepared {
        rel,
        frames,
        exit_l,
        exit_r,
        exit_rest,
    }
}

/// Best score of this candidate here: at most 0 (`ctc.ts::scoreWord`).
#[must_use]
pub fn score_word(p: &Prepared, tokens: &[u8]) -> f64 {
    let exit = stretch(&p.rel, p.frames, tokens, Some(&p.exit_l), false, 1, 0);
    let mut best = NONE;
    for (i, &ex) in exit.iter().enumerate().take(p.frames + 1).skip(1) {
        let v = ex + p.exit_r[p.frames - i];
        if v > best {
            best = v;
        }
    }
    best
}

/// Best score with no word here at all (`ctc.ts::scoreNothing`).
#[must_use]
pub fn score_nothing(p: &Prepared) -> f64 {
    let mut best = NONE;
    for i in 0..=p.frames {
        let v = p.exit_l[i] + p.exit_rest[p.frames - i];
        if v > best {
            best = v;
        }
    }
    best
}

/// Where a word sits on its best path inside the Pass-1 slice (`ctc.ts::WordSpan`).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct WordSpan {
    /// Best path score.
    pub score: f64,
    /// First letter's first output frame (0-based).
    pub start_frame: usize,
    /// Last output frame held by the word stretch, including trailing blanks (inclusive).
    pub end_frame: usize,
}

/// Backtracks the best path through `tokens` in `p` to find `[start_frame, end_frame]`
/// (exact port of `secondLook/ctc.ts::wordSpan`).
#[must_use]
pub fn word_span(p: &Prepared, tokens: &[u8]) -> Option<WordSpan> {
    let m = tokens.len();
    let frames = p.frames;
    if m == 0 || frames == 0 {
        return None;
    }
    let s = 2 * m;
    let mut back = vec![-2i32; frames * s];
    let mut tok = vec![NONE; m];
    let mut blk = vec![NONE; m];
    let mut next_tok = vec![0.0f64; m];
    let mut next_blk = vec![0.0f64; m];
    let mut best = NONE;
    let mut best_frame: i32 = -1;
    let mut best_state: i32 = -1;

    for i in 0..frames {
        let row = i * VOCAB;
        let blank = f64::from(p.rel[row + BLANK]);
        let from = p.exit_l[i];
        for j in 0..m {
            let mut prev = tok[j];
            let mut came_from = (2 * j) as i32;
            if j == 0 {
                if from > prev {
                    prev = from;
                    came_from = -1;
                }
            } else {
                if blk[j - 1] > prev {
                    prev = blk[j - 1];
                    came_from = (2 * (j - 1) + 1) as i32;
                }
                if tokens[j] != tokens[j - 1] && tok[j - 1] > prev {
                    prev = tok[j - 1];
                    came_from = (2 * (j - 1)) as i32;
                }
            }
            next_tok[j] = if prev <= NONE {
                NONE
            } else {
                prev + f64::from(p.rel[row + usize::from(tokens[j])])
            };
            back[i * s + 2 * j] = came_from;

            let mut stay = tok[j];
            let mut stay_from = (2 * j) as i32;
            if blk[j] > stay {
                stay = blk[j];
                stay_from = (2 * j + 1) as i32;
            }
            next_blk[j] = if stay <= NONE { NONE } else { stay + blank };
            back[i * s + 2 * j + 1] = stay_from;
        }
        std::mem::swap(&mut tok, &mut next_tok);
        std::mem::swap(&mut blk, &mut next_blk);

        let after = p.exit_r[frames - i - 1];
        if tok[m - 1] + after > best {
            best = tok[m - 1] + after;
            best_frame = i as i32;
            best_state = (2 * (m - 1)) as i32;
        }
        if blk[m - 1] + after > best {
            best = blk[m - 1] + after;
            best_frame = i as i32;
            best_state = (2 * (m - 1) + 1) as i32;
        }
    }

    if best_frame < 0 {
        return None;
    }
    let mut start: i32 = -1;
    let mut state = best_state;
    let mut i = best_frame;
    while i >= 0 && state >= 0 {
        if state == 0 {
            start = i;
        }
        let idx = (i as usize) * s + (state as usize);
        state = *back.get(idx)?;
        i -= 1;
    }
    if start < 0 {
        return None;
    }
    Some(WordSpan {
        score: best,
        start_frame: start as usize,
        end_frame: best_frame as usize,
    })
}
