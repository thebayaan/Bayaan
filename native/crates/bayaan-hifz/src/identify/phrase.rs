//! Opening phrases (Isti'adha, Basmala) found at the start or tail of the hypothesis.

use super::verify::{id_gap_cost, id_sub_cost, semi_global_align};
use crate::engine::istiadha_phonemes;
use crate::tokens::id_of;

/// Aligns an opening `phrase` (such as Isti'adha or Basmala) strictly at the start of `hyp`
/// (allowing at most 2 stray onset phonemes), returning `(cost_per_phoneme, end_index_in_hyp)`
/// when the full phrase fits within `max_cost_per` (`tracker.js::locate` & `onsetSpeech` parity).
pub(crate) fn align_prefix_phrase(
    phrase: &[u8],
    hyp: &[u8],
    max_cost_per: f32,
) -> Option<(f32, usize)> {
    let m = phrase.len();
    if m < 4 || hyp.len() * 3 < m * 2 {
        return None;
    }
    let hi = hyp.len().min((m * 8) / 5 + 4);
    let r = &hyp[..hi];
    let w = r.len();
    let width = w + 1;
    // Penalize skipping leading tokens of `hyp` so the phrase must truly sit at the onset.
    let mut prev: Vec<f32> = (0..=w).map(|j| j as f32 * 0.55).collect();
    let mut cur = vec![0.0f32; width];
    let mut prev_start: Vec<u16> = (0..=w).map(|j| j as u16).collect();
    let mut cur_start = vec![0u16; width];

    for &pt in phrase {
        cur[0] = prev[0] + id_gap_cost(pt);
        cur_start[0] = prev_start[0];
        for j in 1..=w {
            let diag = prev[j - 1] + id_sub_cost(pt, r[j - 1]);
            let ins = prev[j] + id_gap_cost(pt);
            let del = cur[j - 1] + id_gap_cost(r[j - 1]);
            let (mut best, mut st) = (diag, prev_start[j - 1]);
            if ins < best {
                best = ins;
                st = prev_start[j];
            }
            if del < best {
                best = del;
                st = cur_start[j - 1];
            }
            cur[j] = best;
            cur_start[j] = st;
        }
        std::mem::swap(&mut prev, &mut cur);
        std::mem::swap(&mut prev_start, &mut cur_start);
    }

    let mut best_cost = f32::INFINITY;
    let mut best_end = 0usize;
    let mut best_start = 0usize;
    for j in 0..=w {
        if prev[j] < best_cost {
            best_cost = prev[j];
            best_end = j;
            best_start = usize::from(prev_start[j]);
        }
    }
    let cost_per = best_cost / m as f32;
    let span = best_end.saturating_sub(best_start);
    if best_start <= 2 && span * 3 >= m * 2 && cost_per <= max_cost_per {
        Some((cost_per, best_end))
    } else {
        None
    }
}

/// Checks whether `phrase` ends right at the tail of `hyp` (`tracker.js::hear` parity), returning
/// `(cost_per_phoneme, start_index_in_hyp)` when matched cleanly.
pub(crate) fn align_suffix_phrase(
    phrase: &[u8],
    hyp: &[u8],
    max_cost_per: f32,
) -> Option<(f32, usize)> {
    let m = phrase.len();
    if m < 4 || hyp.len() * 3 < m * 2 {
        return None;
    }
    let lo = hyp.len().saturating_sub((m * 8) / 5 + 4);
    let tail = &hyp[lo..];
    let (cost, start, end) = semi_global_align(phrase, tail);
    let cost_per = cost / m as f32;
    let span = end.saturating_sub(start);
    if end + 1 >= tail.len() && span * 3 >= m * 2 && cost_per <= max_cost_per {
        Some((cost_per, lo + start))
    } else {
        None
    }
}

/// The Isti'adha as a take opens: naming As-Sami' Al-'Alim, and plain.
pub(crate) fn istiadha_forms() -> [Vec<u8>; 2] {
    let long = "ءaعUذuبiلAهiسaمIعiلعaلIمiمiنaشaيطAنiرaجIم";
    [
        long.chars().filter_map(id_of).collect(),
        istiadha_phonemes(),
    ]
}

/// Whether `heard` is the opening of `phrase` still being said.
pub(crate) fn opens_phrase(phrase: &[u8], heard: &[u8], max_cost_per: f32) -> bool {
    heard.len() <= phrase.len() + 2 && align_prefix_phrase(heard, phrase, max_cost_per).is_some()
}
