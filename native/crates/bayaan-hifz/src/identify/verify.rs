//! Confusable-aware semi-global alignment that scores a candidate ayah.

use crate::reference::ReferenceIndex;
use crate::tokens::{confusable, is_vowel};

// ── Confusable-Aware Semi-Global Verification ───────────────────────────────

pub(super) fn id_sub_cost(h: u8, r: u8) -> f32 {
    if h == r {
        0.0
    } else if confusable(h, r) {
        0.4
    } else if is_vowel(h) && is_vowel(r) {
        0.6
    } else {
        1.0
    }
}

pub(super) fn id_gap_cost(t: u8) -> f32 {
    if is_vowel(t) { 0.35 } else { 0.8 }
}

pub(crate) struct VerifiedSpan {
    pub(crate) surah: u16,
    pub(crate) ayah: u16,
    pub(crate) confidence: f32,
    pub(crate) tie_score: f32,
    pub(crate) total_words: u16,
    pub(crate) matched_indices: Vec<u16>,
    /// Starting reference phoneme offset within `(surah, ayah)` (`<= 2` means start of ayah).
    pub(crate) start_ref: usize,
    /// When the hypothesis continued into the immediately following ayah.
    pub(crate) active_surah: u16,
    pub(crate) active_ayah: u16,
    pub(crate) active_word_index: u16,
    pub(crate) active_total_words: u16,
    pub(crate) active_matched_indices: Vec<u16>,
    /// Reference phonemes the hypothesis covers in the active ayah, and that ayah's length.
    pub(super) active_len: usize,
    pub(super) active_total_len: usize,
}

impl VerifiedSpan {
    pub(super) fn active(&self) -> (u16, u16) {
        (self.active_surah, self.active_ayah)
    }
}

/// Evaluates `hyp` against `ayah_idx` (plus optional continuation into `ayah_idx + 1`) via
/// semi-global edit distance with exact word-boundary tracking.
pub(super) fn verify_ayah_candidate(
    reference: &ReferenceIndex,
    ayah_idx: usize,
    hyp: &[u8],
    hint: Option<(u16, u16)>,
    page_ayat: &[(u16, u16)],
    current: Option<(u16, u16)>,
    prefer_surah_start: bool,
) -> Option<VerifiedSpan> {
    let (surah, ayah, first_word, word_count) = reference.ayah_meta(ayah_idx)?;
    if word_count == 0 || hyp.is_empty() {
        return None;
    }

    // Build reference tokens spanning this ayah and the following one: `hyp` may start late in this
    // ayah, so its length does not tell whether it runs past the end.
    let mut ref_toks = Vec::with_capacity(192);
    let mut word_meta: Vec<(u16, u16, u16, u16, usize, usize)> = Vec::new();
    let append_ayah =
        |a_idx: usize, toks: &mut Vec<u8>, meta: &mut Vec<(u16, u16, u16, u16, usize, usize)>| {
            if let Some((s, a, fw, wc)) = reference.ayah_meta(a_idx) {
                for w in 0..wc {
                    let start = toks.len();
                    toks.extend_from_slice(reference.primary_form(fw + u32::from(w)));
                    let end = toks.len();
                    meta.push((s, a, w, wc, start, end));
                }
            }
        };
    append_ayah(ayah_idx, &mut ref_toks, &mut word_meta);
    let first_ayah_tok_len = ref_toks.len();
    if ayah_idx + 1 < reference.ayah_count()
        && reference
            .ayah_meta(ayah_idx + 1)
            .is_some_and(|(next_s, _, _, _)| next_s == surah)
    {
        append_ayah(ayah_idx + 1, &mut ref_toks, &mut word_meta);
    }
    if ref_toks.is_empty() {
        return None;
    }

    let (cost, start_ref, end_ref) = semi_global_align_bounded(hyp, &ref_toks, first_ayah_tok_len);
    let norm_cost = cost / hyp.len() as f32;
    let base_conf = (1.0 - norm_cost).clamp(0.0, 1.0);

    // Check if an alternative pronunciation of word 0 (isolated hamza) improves a short match.
    let mut best_conf = base_conf;
    let mut best_start = start_ref;
    let mut best_end = end_ref;
    if start_ref < 3 && word_count > 0 {
        for alt_form in reference.forms(first_word).skip(1) {
            let mut alt_ref = Vec::with_capacity(ref_toks.len() + 4);
            alt_ref.extend_from_slice(alt_form);
            if let Some(&(_, _, _, _, _, w0_end)) = word_meta.first() {
                alt_ref.extend_from_slice(&ref_toks[w0_end..]);
            }
            let delta = alt_form.len() as isize - word_meta[0].5 as isize;
            let alt_first_len =
                usize::try_from((first_ayah_tok_len as isize + delta).max(1)).unwrap_or(1);
            let (alt_cost, a_start, a_end) =
                semi_global_align_bounded(hyp, &alt_ref, alt_first_len);
            let alt_conf = (1.0 - alt_cost / hyp.len() as f32).clamp(0.0, 1.0);
            if alt_conf > best_conf {
                best_conf = alt_conf;
                best_start = a_start;
                best_end = usize::try_from((a_end as isize - delta).max(0)).unwrap_or(end_ref);
            }
        }
    }

    // Determine which words overlapped `[best_start, best_end)`.
    let mut primary_matched = Vec::new();
    let mut active_surah = surah;
    let mut active_ayah = ayah;
    let mut active_total_words = word_count;
    let mut active_word_index = 0u16;
    let mut active_matched = Vec::new();
    let mut active_start = 0usize;
    let mut active_end = first_ayah_tok_len;

    for &(ws, wa, wi, wc, w_start, w_end) in &word_meta {
        let overlap = best_end.min(w_end).saturating_sub(best_start.max(w_start));
        let w_len = w_end.saturating_sub(w_start).max(1);
        if overlap * 2 >= w_len || overlap >= 2 {
            if ws == surah && wa == ayah {
                primary_matched.push(wi);
            }
            if ws != active_surah || wa != active_ayah {
                active_surah = ws;
                active_ayah = wa;
                active_total_words = wc;
                active_start = first_ayah_tok_len;
                active_end = ref_toks.len();
                active_matched.clear();
            }
            active_word_index = wi;
            active_matched.push(wi);
        }
    }

    // Reject ghost matches that lived entirely inside the appended continuation ayah (or merely
    // grazed < half of the final word of `ayah_idx` while matching `ayah_idx + 1`).
    if primary_matched.is_empty() || best_start >= first_ayah_tok_len {
        return None;
    }
    if (active_surah != surah || active_ayah != ayah) && primary_matched.len() == 1 {
        let only_wi = primary_matched[0];
        if let Some(&(_, _, _, _, w_start, w_end)) = word_meta
            .iter()
            .find(|&&(ws, wa, wi, _, _, _)| ws == surah && wa == ayah && wi == only_wi)
        {
            let overlap = best_end.min(w_end).saturating_sub(best_start.max(w_start));
            let w_len = w_end.saturating_sub(w_start).max(1);
            if overlap * 2 < w_len {
                return None;
            }
        }
    }

    // Prefer candidates that align starting near the beginning of the ayah and respect
    // open-page ayahs / hint / current strictly as soft tie-breakers (never inflating `confidence`).
    let mut bonus = 0.0f32;
    if best_start <= 2 {
        bonus += 0.015;
    }
    if prefer_surah_start && best_start <= 2 && (ayah == 1 || (surah == 1 && ayah == 2)) {
        bonus += 0.02;
    }
    if page_ayat.contains(&(surah, ayah)) {
        bonus += 0.025;
    } else if hint == Some((surah, ayah)) {
        bonus += 0.02;
    } else if hint.is_some_and(|(hs, _)| hs == surah) {
        bonus += 0.005;
    }
    if current == Some((surah, ayah))
        || current.and_then(|(s, a)| reference.next_ayah(s, a)) == Some((surah, ayah))
    {
        bonus += 0.02;
    }

    Some(VerifiedSpan {
        surah,
        ayah,
        confidence: best_conf,
        tie_score: best_conf + bonus,
        total_words: word_count,
        matched_indices: primary_matched,
        start_ref: best_start,
        active_surah,
        active_ayah,
        active_word_index,
        active_total_words,
        active_matched_indices: active_matched,
        active_len: best_end.saturating_sub(best_start.max(active_start)),
        active_total_len: active_end - active_start,
    })
}

/// Semi-global alignment: free start in `r[..max_start]`, free end in `r`, full `h` consumed.
/// Returns `(min_cost, start_in_r, end_in_r)`.
fn semi_global_align_bounded(h: &[u8], r: &[u8], max_start: usize) -> (f32, usize, usize) {
    let (m, w) = (h.len(), r.len());
    if m == 0 || w == 0 {
        return (m as f32, 0, 0);
    }
    let width = w + 1;
    let start_limit = max_start.min(w);
    let mut prev: Vec<f32> = (0..=w)
        .map(|j| if j < start_limit { 0.0 } else { f32::INFINITY })
        .collect();
    let mut cur = vec![f32::INFINITY; width];
    let mut prev_start: Vec<u16> = (0..=w).map(|j| j as u16).collect();
    let mut cur_start = vec![0u16; width];

    for &ht in h {
        cur[0] = prev[0] + id_gap_cost(ht);
        cur_start[0] = prev_start[0];
        for j in 1..=w {
            let diag = prev[j - 1] + id_sub_cost(ht, r[j - 1]);
            let ins = prev[j] + id_gap_cost(ht);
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
    (best_cost, best_start, best_end)
}

/// Semi-global alignment: free start in `r`, free end in `r`, full `h` consumed.
/// Returns `(min_cost, start_in_r, end_in_r)`.
pub(super) fn semi_global_align(h: &[u8], r: &[u8]) -> (f32, usize, usize) {
    semi_global_align_bounded(h, r, r.len().saturating_add(1))
}
