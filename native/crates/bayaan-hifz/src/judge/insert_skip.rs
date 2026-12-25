//! Tilawa v1 insertion and skip checks (`v1/insertSkip.ts`).

use super::align::{blanks_from_edge, stretch};
use super::*;

// ── Tilawa v1 Insertion & Skip Checks (`v1/insertSkip.ts`) ──────────────────

/// Result of checking an added-word mark between `left` and `right` (`v1/insertSkip.ts::InsertionScore`).
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct InsertionScore {
    /// Extra letters between `left` and `right` vs. straight-on reading (higher = more extra speech).
    pub gain: f64,
    /// Best repeat of the trailing words of `left` minus extra-letters score (`>= -repeatSlack` = repeat).
    pub repeat: f64,
}

fn concat_left_tokens(words: &[&[u8]]) -> Vec<u8> {
    let mut out = Vec::new();
    for w in words {
        out.extend_from_slice(w);
        out.push(WORD);
    }
    out
}

fn concat_right_tokens(words: &[&[u8]]) -> Vec<u8> {
    let mut out = Vec::new();
    for w in words {
        out.push(WORD);
        out.extend_from_slice(w);
    }
    out
}

fn straight_on(rel: &[f32], frames: usize, left: &[&[u8]], right: &[&[u8]]) -> f64 {
    let l = concat_left_tokens(left);
    let r = concat_right_tokens(right);
    score_nothing(&prepare(rel.to_vec(), frames, &l, &r, None))
}

fn right_exits(rel: &[f32], frames: usize, right: &[&[u8]]) -> (Vec<f64>, Vec<f64>) {
    let last = frames as i64 - 1;
    let rest = if right.len() > 1 {
        concat_right_tokens(&right[1..])
    } else {
        Vec::new()
    };
    let rest_rev: Vec<u8> = if rest.is_empty() {
        vec![WORD]
    } else {
        rest.iter().rev().copied().collect()
    };
    let mut rest_exit = stretch(rel, frames, &rest_rev, None, true, -1, last);
    let blanks = blanks_from_edge(rel, frames, -1, last);
    for (e, b) in rest_exit.iter_mut().zip(&blanks) {
        if *b > *e {
            *e = *b;
        }
    }
    let first_rev: Vec<u8> = right[0].iter().rev().copied().collect();
    let mut with_sep_tokens = first_rev.clone();
    with_sep_tokens.push(WORD);
    let with_sep = stretch(
        rel,
        frames,
        &with_sep_tokens,
        Some(&rest_exit),
        false,
        -1,
        last,
    );
    let without = stretch(rel, frames, &first_rev, Some(&rest_exit), false, -1, last);
    (with_sep, without)
}

fn straight_into(exit_l: &[f64], without: &[f64], frames: usize) -> f64 {
    let mut best = NONE;
    for i in 0..=frames {
        let v = exit_l[i] + without[frames - i];
        if v > best {
            best = v;
        }
    }
    best
}

/// Evaluates whether extra speech occurred between `left` and `right` (`v1/insertSkip.ts::insertionScore`).
#[must_use]
pub fn insertion_score(
    logp: &[f32],
    frames: usize,
    left: &[&[u8]],
    right: &[&[u8]],
) -> Option<InsertionScore> {
    if frames == 0
        || logp.len() < frames * VOCAB
        || left.is_empty()
        || right.is_empty()
        || right[0].is_empty()
    {
        return None;
    }
    let rel = relative_to(logp, frames);
    let l_toks = concat_left_tokens(left);
    let p_left = prepare(rel.clone(), frames, &l_toks, &[], None);
    let (with_sep, without) = right_exits(&rel, frames, right);
    let none_score = straight_into(&p_left.exit_l, &without, frames);

    let mut blanks_only = NONE;
    let mut with_letter = NONE;
    let mut extra = NONE;
    for k in 0..frames {
        let row = k * VOCAB;
        let open = p_left.exit_l[k].max(blanks_only);
        let mut best_letter = NONE;
        let mut best_any = f64::from(rel[row + BLANK]);
        for c in 1..VOCAB {
            let v = f64::from(rel[row + c]);
            if c != usize::from(WORD) && v > best_letter {
                best_letter = v;
            }
            if v > best_any {
                best_any = v;
            }
        }
        let from_letter = if with_letter <= NONE {
            NONE
        } else {
            with_letter + best_any
        };
        let from_open = if open <= NONE {
            NONE
        } else {
            open + best_letter
        };
        let next_letter = from_letter.max(from_open);
        blanks_only = if open <= NONE {
            NONE
        } else {
            open + f64::from(rel[row + BLANK])
        };
        with_letter = next_letter;
        let after = with_sep[frames - k - 1];
        if with_letter > NONE && with_letter + after > extra {
            extra = with_letter + after;
        }
    }

    let mut repeat = NONE;
    for r in 1..=left.len() {
        let mut repeated: Vec<&[u8]> = Vec::with_capacity(left.len() + r);
        repeated.extend_from_slice(left);
        repeated.extend_from_slice(&left[left.len() - r..]);
        let rep_toks = concat_left_tokens(&repeated);
        let again = prepare(rel.clone(), frames, &rep_toks, &[], None);
        let v = straight_into(&again.exit_l, &without, frames);
        if v > repeat {
            repeat = v;
        }
    }

    Some(InsertionScore {
        gain: extra - none_score,
        repeat: repeat - extra,
    })
}

/// Evaluates whether the reader jumped from `left` straight to `resumed`, skipping `said`
/// (`v1/insertSkip.ts::skipGain`).
#[must_use]
pub fn skip_gain(
    logp: &[f32],
    frames: usize,
    left: &[&[u8]],
    said: &[&[u8]],
    resumed: &[&[u8]],
) -> Option<f64> {
    if frames == 0
        || logp.len() < frames * VOCAB
        || left.is_empty()
        || said.is_empty()
        || resumed.is_empty()
    {
        return None;
    }
    let rel = relative_to(logp, frames);
    Some(straight_on(&rel, frames, left, resumed) - straight_on(&rel, frames, left, said))
}
