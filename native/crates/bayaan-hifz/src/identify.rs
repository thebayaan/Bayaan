//! Whole-Quran "Which Ayah?" streaming voice identification engine (`AyahIdentifyService.ts` +
//! `identicalAyat.ts` parity).
//!
//! Operates across the ENTIRE loaded `ReferenceIndex` (up to all 6,236 ayahs of `ref-v3.json`)
//! without requiring a passage-locked `HifzPipeline`. Uses a compact CSR phoneme 3-gram +
//! consonant 2-gram inverted index (~650 KB for the whole Quran) followed by exact confusable-
//! aware semi-global DP re-ranking, emitting exact `verse_candidate` + `word_progress` updates
//! and `identicalAyat` disambiguation twins.

use std::sync::Arc;

use crate::ctc::{CtcDecoder, DecodedToken};
use crate::engine::{AudioFrontend, PcmStep, istiadha_phonemes};
use crate::reference::ReferenceIndex;
use crate::tokens::{VOCAB_SIZE, WORD_BOUNDARY, confusable, id_of, is_vowel};

/// Default timeout before "Which Ayah?" finishes as `NotFound` (`AyahIdentifyService.ts`).
pub const IDENTIFY_TIMEOUT_MS: u64 = 20_000;

/// Maximum hypothesis tokens retained in the sliding identification window.
const MAX_IDENTIFY_HYP: usize = 128;
/// Top candidate ayahs re-ranked with full confusable-aware DP.
const TOP_RERANK_CANDIDATES: usize = 28;
/// Top candidates surfaced in `verse_candidates`.
const MAX_RETURNED_CANDIDATES: usize = 5;
/// Minimum normalized DP confidence required to lock onto a verse.
const LOCK_CONFIDENCE: f32 = 0.62;
/// Extra confidence a place found on a short tail of the hypothesis needs.
const TAIL_CONFIDENCE_BONUS: f32 = 0.08;
/// Phonemes that must follow an opening phrase before anything is placed (fewer when finishing).
const MIN_SEARCH_TOKENS: usize = 6;
/// Edits by which the best place must beat every other one (`tracker.js::commitMargin`): at least
/// one, and more for a short hypothesis, which many ayat share.
const COMMIT_MIN_EDITS: f32 = 1.0;
const COMMIT_EDITS_SCALE: f32 = 30.0;
/// Confidence of a whole ayah named at the end of a take although other ayat contain its words.
const WHOLE_AYAH_CONFIDENCE: f32 = 0.85;
/// Phonemes a distant place must hold before following leaves the current one for it
/// (`tracker.js::jumpPhonemes`).
const JUMP_PHONEMES: u64 = 8;
/// Maximum per-phoneme cost of a complete Isti'adha or Basmala (`tracker.js::PHRASE_MAX_COST`).
pub(crate) const PHRASE_MAX_COST: f32 = 0.30;
/// Shortest phrase opening that counts as a phrase in progress (`tracker.js::PHRASE_PREFIX`).
const PHRASE_PREFIX: usize = 12;
/// Tails of the hypothesis searched when all of it fits nothing well.
const TAIL_LENGTHS: [usize; 3] = [28, 18, 12];
/// Recent phonemes that must fit the followed place well on their own: a long hypothesis keeps a
/// passable average long after the reciter has left it.
const RECENT_TOKENS: usize = 18;
const RECENT_CONFIDENCE: f32 = 0.80;
/// Phonemes heard in the next ayah before the finished one is dropped from the hypothesis.
const NEXT_AYAH_TOKENS: usize = 12;
/// Decoded tokens evaluated at a time, so one large push follows the reciter like many small ones.
const EVALUATE_STEP: usize = 8;
/// Ayat shorter than this are indexed together with the opening of what follows them.
const INDEXED_MIN_PHONEMES: usize = 28;

/// Tilawa engine version selector (`FFI_SPEC.md` §3.4 — `'v1'` default, `'v0'` optional compat).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum TilawaEngineVersion {
    /// Tilawa 2.1 (`tilawa-v2-full-c16-l128-int8-1.onnx` + `ref-v3.json`, 38-class CTC).
    #[default]
    V1,
    /// Legacy Tilawa 0.4 compatibility tag (`zipformer_a0w_ep1_a05.int8.onnx`).
    V0,
}

/// Configuration for starting an [`AyahIdentifyEngine`] session.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct IdentifyConfig {
    /// Optional `(surah, ayah)` search bias (e.g. currently open Mushaf page).
    pub hint: Option<(u16, u16)>,
    /// Listening timeout in ms when nothing is placed (defaults to [`IDENTIFY_TIMEOUT_MS`]).
    pub timeout_ms: u64,
    /// Tilawa engine contract version (`V1` default).
    pub engine_version: TilawaEngineVersion,
}

impl Default for IdentifyConfig {
    fn default() -> Self {
        Self {
            hint: None,
            timeout_ms: IDENTIFY_TIMEOUT_MS,
            engine_version: TilawaEngineVersion::V1,
        }
    }
}

/// Live status of a "Which Ayah?" session (`AyahIdentifyService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum IdentifyStatus {
    Listening,
    Found,
    NotFound,
    Stopped,
}

/// One ranked candidate emitted in `verse_candidate` (`AyahIdentifyService.ts`).
#[derive(Debug, Clone, PartialEq)]
pub struct IdentifyCandidate {
    pub surah: u16,
    pub ayah: u16,
    pub confidence: f32,
    pub matched_words: u16,
    pub total_words: u16,
    /// Other ayahs in Mushaf order with identical wording (`identicalAyatOf`).
    pub twins: Vec<(u16, u16)>,
}

/// Word-level progress emitted once an ayah is placed (`word_progress` event parity).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct IdentifyWordProgress {
    pub surah: u16,
    pub ayah: u16,
    /// 0-based word index within `(surah, ayah)`.
    pub word_index: u16,
    pub total_words: u16,
    /// 0-based indices of words matched so far in `(surah, ayah)`.
    pub matched_indices: Vec<u16>,
}

/// Incremental output of [`AyahIdentifyEngine::push_ctc_logits`].
#[derive(Debug, Clone, PartialEq)]
pub struct IdentifyUpdate {
    pub status: IdentifyStatus,
    pub verse_candidates: Vec<IdentifyCandidate>,
    pub word_progress: Option<IdentifyWordProgress>,
    /// First locked ayah (`AyahIdentifyState.match`).
    pub matched: Option<(u16, u16)>,
    /// Currently tracked ayah as the reader continues reciting (`AyahIdentifyState.current`).
    pub current: Option<(u16, u16)>,
    /// Identical-wording twins for `current` (or `matched`).
    pub twins: Vec<(u16, u16)>,
    pub elapsed_ms: u64,
}

/// Final summary returned by [`AyahIdentifyEngine::finish`].
#[derive(Debug, Clone, PartialEq)]
pub struct IdentifySummary {
    pub status: IdentifyStatus,
    pub matched: Option<(u16, u16)>,
    pub current: Option<(u16, u16)>,
    pub twins: Vec<(u16, u16)>,
    pub candidates: Vec<IdentifyCandidate>,
    pub recited_ayat: Vec<(u16, u16, f32)>,
    pub time_to_match_ms: Option<u64>,
    pub listened_ms: u64,
    pub engine_version: TilawaEngineVersion,
}

// ── Compact Whole-Quran Phoneme Inverted Index ──────────────────────────────

const TRIGRAM_BUCKETS: usize = VOCAB_SIZE * VOCAB_SIZE * VOCAB_SIZE;
const BIGRAM_BUCKETS: usize = VOCAB_SIZE * VOCAB_SIZE;

#[inline]
fn pack_trigram(a: u8, b: u8, c: u8) -> usize {
    (usize::from(a) * VOCAB_SIZE + usize::from(b)) * VOCAB_SIZE + usize::from(c)
}

#[inline]
fn pack_bigram(a: u8, b: u8) -> usize {
    usize::from(a) * VOCAB_SIZE + usize::from(b)
}

/// Compact CSR inverted index over every ayah in [`ReferenceIndex`] for fast whole-Quran lookup.
#[derive(Debug)]
pub struct IdentifyIndex {
    ayah_count: usize,
    tri_offsets: Vec<u32>,
    tri_postings: Vec<u16>,
    bi_offsets: Vec<u32>,
    bi_postings: Vec<u16>,
}

impl IdentifyIndex {
    /// Builds the inverted phoneme 3-gram + consonant 2-gram index from `reference`.
    #[must_use]
    pub fn build(reference: &ReferenceIndex) -> Self {
        let ayah_count = reference.ayah_count();
        let mut tri_buckets: Vec<Vec<u16>> = vec![Vec::new(); TRIGRAM_BUCKETS];
        let mut bi_buckets: Vec<Vec<u16>> = vec![Vec::new(); BIGRAM_BUCKETS];
        let mut phonemes = Vec::with_capacity(256);
        let mut consonants = Vec::with_capacity(128);
        let mut seen_tri = Vec::with_capacity(256);
        let mut seen_bi = Vec::with_capacity(128);

        for ayah_idx in 0..ayah_count {
            let Some((surah, _, first_word, word_count)) = reference.ayah_meta(ayah_idx) else {
                continue;
            };
            let ayah_id = u16::try_from(ayah_idx).unwrap_or(u16::MAX);
            phonemes.clear();
            for offset in 0..u32::from(word_count) {
                phonemes.extend_from_slice(reference.primary_form(first_word + offset));
            }
            // A reciter is well into the next ayah before a short one can be told apart.
            for next in ayah_idx + 1..ayah_count {
                let Some((next_surah, _, next_first, next_count)) = reference.ayah_meta(next)
                else {
                    break;
                };
                if next_surah != surah || phonemes.len() >= INDEXED_MIN_PHONEMES {
                    break;
                }
                for offset in 0..u32::from(next_count) {
                    phonemes.extend_from_slice(reference.primary_form(next_first + offset));
                }
                phonemes.truncate(INDEXED_MIN_PHONEMES);
            }
            seen_tri.clear();
            for win in phonemes.windows(3) {
                let key = pack_trigram(win[0], win[1], win[2]);
                seen_tri.push(key);
            }
            // Also index isolated/alternative pronunciations of the first word (hamza onsets).
            if word_count > 0 {
                let second_prefix: &[u8] = if word_count > 1 {
                    let s = reference.primary_form(first_word + 1);
                    &s[..s.len().min(2)]
                } else {
                    &[]
                };
                for form in reference.forms(first_word).skip(1) {
                    let mut alt = Vec::with_capacity(form.len() + second_prefix.len());
                    alt.extend_from_slice(form);
                    alt.extend_from_slice(second_prefix);
                    for win in alt.windows(3) {
                        seen_tri.push(pack_trigram(win[0], win[1], win[2]));
                    }
                }
            }
            seen_tri.sort_unstable();
            seen_tri.dedup();
            for &key in &seen_tri {
                if let Some(bucket) = tri_buckets.get_mut(key) {
                    bucket.push(ayah_id);
                }
            }

            consonants.clear();
            consonants.extend(phonemes.iter().copied().filter(|&p| !is_vowel(p)));
            seen_bi.clear();
            for win in consonants.windows(2) {
                seen_bi.push(pack_bigram(win[0], win[1]));
            }
            seen_bi.sort_unstable();
            seen_bi.dedup();
            for &key in &seen_bi {
                if let Some(bucket) = bi_buckets.get_mut(key) {
                    bucket.push(ayah_id);
                }
            }
        }

        let (tri_offsets, tri_postings) = flatten_csr(tri_buckets);
        let (bi_offsets, bi_postings) = flatten_csr(bi_buckets);
        Self {
            ayah_count,
            tri_offsets,
            tri_postings,
            bi_offsets,
            bi_postings,
        }
    }

    fn tri_slice(&self, key: usize) -> &[u16] {
        let Some(&start) = self.tri_offsets.get(key) else {
            return &[];
        };
        let Some(&end) = self.tri_offsets.get(key + 1) else {
            return &[];
        };
        self.tri_postings
            .get(start as usize..end as usize)
            .unwrap_or(&[])
    }

    fn bi_slice(&self, key: usize) -> &[u16] {
        let Some(&start) = self.bi_offsets.get(key) else {
            return &[];
        };
        let Some(&end) = self.bi_offsets.get(key + 1) else {
            return &[];
        };
        self.bi_postings
            .get(start as usize..end as usize)
            .unwrap_or(&[])
    }

    /// Retrieves top candidate dense ayah indices for phoneme stream `hyp`.
    pub(crate) fn retrieve_candidates(
        &self,
        reference: &ReferenceIndex,
        hyp: &[u8],
        hint: Option<(u16, u16)>,
        current: Option<(u16, u16)>,
        max_candidates: usize,
    ) -> Vec<usize> {
        self.retrieve_candidates_with_page(reference, hyp, hint, &[], current, max_candidates)
    }

    /// Retrieves top candidate dense ayah indices for phoneme stream `hyp`, always including
    /// every ayah visible on the open Mushaf page (`page_ayat`) alongside `hint` and `current`.
    pub(crate) fn retrieve_candidates_with_page(
        &self,
        reference: &ReferenceIndex,
        hyp: &[u8],
        hint: Option<(u16, u16)>,
        page_ayat: &[(u16, u16)],
        current: Option<(u16, u16)>,
        max_candidates: usize,
    ) -> Vec<usize> {
        if self.ayah_count == 0 || hyp.is_empty() {
            return Vec::new();
        }
        let mut scores = vec![0.0f32; self.ayah_count];
        for win in hyp.windows(3) {
            let list = self.tri_slice(pack_trigram(win[0], win[1], win[2]));
            if list.is_empty() {
                continue;
            }
            let idf = 1.0 / (1.0 + (list.len() as f32).ln());
            for &aid in list {
                let i = usize::from(aid);
                if i < scores.len() {
                    scores[i] += idf;
                }
            }
        }
        let consonants: Vec<u8> = hyp.iter().copied().filter(|&p| !is_vowel(p)).collect();
        for win in consonants.windows(2) {
            let list = self.bi_slice(pack_bigram(win[0], win[1]));
            if list.is_empty() {
                continue;
            }
            let idf = 0.45 / (1.0 + (list.len() as f32).ln());
            for &aid in list {
                let i = usize::from(aid);
                if i < scores.len() {
                    scores[i] += idf;
                }
            }
        }

        let mut ranked: Vec<(usize, f32)> = scores
            .iter()
            .enumerate()
            .filter(|&(_, &s)| s > 0.0)
            .map(|(i, &s)| (i, s))
            .collect();
        ranked.sort_by(|a, b| b.1.total_cmp(&a.1).then_with(|| a.0.cmp(&b.0)));

        let mut out: Vec<usize> = ranked
            .into_iter()
            .take(max_candidates)
            .map(|(i, _)| i)
            .collect();

        // Always include open-page ayahs, hint, and current/next ayahs so re-ranking can resolve
        // ties or continuations cleanly without overpowering stronger out-of-page matches.
        for &(ps, pa) in page_ayat {
            if let Some(idx) = reference.ayah_index(ps, pa)
                && !out.contains(&idx)
            {
                out.push(idx);
            }
        }
        for maybe in [
            hint.and_then(|(s, a)| reference.ayah_index(s, a)),
            current.and_then(|(s, a)| reference.ayah_index(s, a)),
            current
                .and_then(|(s, a)| reference.next_ayah(s, a))
                .and_then(|(s, a)| reference.ayah_index(s, a)),
        ]
        .into_iter()
        .flatten()
        {
            if !out.contains(&maybe) {
                out.push(maybe);
            }
        }
        out
    }

    /// Ranks whole-Quran ayah candidates for free-recitation acquisition using confusable-aware
    /// semi-global alignment, with `page_ayat`, `hint`, and optional post-Basmala `prefer_surah_start`
    /// acting strictly as soft tie-breakers (`tracker.js::surahStart`).
    pub(crate) fn rank_for_acquire_with_opening(
        &self,
        reference: &ReferenceIndex,
        hyp_ids: &[u8],
        hint: Option<(u16, u16)>,
        page_ayat: &[(u16, u16)],
        prefer_surah_start: bool,
    ) -> Vec<VerifiedSpan> {
        let cand_indices = self.retrieve_candidates_with_page(
            reference,
            hyp_ids,
            hint,
            page_ayat,
            None,
            TOP_RERANK_CANDIDATES,
        );
        let mut verified: Vec<VerifiedSpan> = cand_indices
            .into_iter()
            .filter_map(|idx| {
                verify_ayah_candidate(
                    reference,
                    idx,
                    hyp_ids,
                    hint,
                    page_ayat,
                    None,
                    prefer_surah_start,
                )
            })
            .collect();
        verified.sort_by(|a, b| {
            b.tie_score
                .total_cmp(&a.tie_score)
                .then_with(|| (a.surah, a.ayah).cmp(&(b.surah, b.ayah)))
        });
        verified
    }
}

fn flatten_csr(buckets: Vec<Vec<u16>>) -> (Vec<u32>, Vec<u16>) {
    let total: usize = buckets.iter().map(Vec::len).sum();
    let mut offsets = Vec::with_capacity(buckets.len() + 1);
    let mut postings = Vec::with_capacity(total);
    for b in buckets {
        offsets.push(u32::try_from(postings.len()).unwrap_or(u32::MAX));
        postings.extend_from_slice(&b);
    }
    offsets.push(u32::try_from(postings.len()).unwrap_or(u32::MAX));
    (offsets, postings)
}

// ── Confusable-Aware Semi-Global Verification ───────────────────────────────

fn id_sub_cost(h: u8, r: u8) -> f32 {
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

fn id_gap_cost(t: u8) -> f32 {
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
    active_len: usize,
    active_total_len: usize,
}

impl VerifiedSpan {
    fn active(&self) -> (u16, u16) {
        (self.active_surah, self.active_ayah)
    }
}

/// Evaluates `hyp` against `ayah_idx` (plus optional continuation into `ayah_idx + 1`) via
/// semi-global edit distance with exact word-boundary tracking.
fn verify_ayah_candidate(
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
fn semi_global_align(h: &[u8], r: &[u8]) -> (f32, usize, usize) {
    semi_global_align_bounded(h, r, r.len().saturating_add(1))
}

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

// ── Streaming AyahIdentifyEngine ────────────────────────────────────────────

/// The Isti'adha as a take opens: naming As-Sami' Al-'Alim, and plain.
pub(crate) fn istiadha_forms() -> [Vec<u8>; 2] {
    let long = "ءaعUذuبiلAهiسaمIعiلعaلIمiمiنaشaيطAنiرaجIم";
    [
        long.chars().filter_map(id_of).collect(),
        istiadha_phonemes(),
    ]
}

/// Confidence lead that amounts to the required edits over `heard` phonemes.
fn commit_margin(heard: usize) -> f32 {
    let heard = heard.max(1) as f32;
    (COMMIT_EDITS_SCALE / heard).max(COMMIT_MIN_EDITS) / heard
}

/// Whether the best of `ranked` beats every rival by the commit margin for `heard` phonemes.
/// Identical ayat and spans that put the reciter in the same ayah are not rivals.
fn is_separated(reference: &ReferenceIndex, ranked: &[VerifiedSpan], heard: usize) -> bool {
    let Some(best) = ranked.first() else {
        return false;
    };
    let margin = commit_margin(heard);
    let twins = reference.identical_ayat_of(best.surah, best.ayah);
    ranked
        .iter()
        .skip(1)
        .take_while(|c| best.tie_score - c.tie_score < margin)
        .all(|c| {
            (c.surah, c.ayah) == (best.surah, best.ayah)
                || c.active() == best.active()
                || twins.contains(&(c.surah, c.ayah))
        })
}

/// The ayah of `ranked` that was recited from its first word to its last. At the end of a take it
/// stands before the ayat that merely contain these words, but not when another whole ayah of
/// other wording fits as well.
fn whole_ayah(reference: &ReferenceIndex, ranked: &[VerifiedSpan], heard: usize) -> Option<usize> {
    let edit = 1.0 / heard.max(1) as f32;
    let top = ranked.first()?.confidence;
    // Confidence less the phonemes of the ayah that were not heard: "wa" before the same words.
    let fit = |b: &VerifiedSpan| {
        let unheard = b.active_total_len.saturating_sub(b.active_len);
        let is_whole = b.confidence >= WHOLE_AYAH_CONFIDENCE.max(top - commit_margin(heard))
            && b.active() == (b.surah, b.ayah)
            && unheard <= 2
            && b.matched_indices.first() == Some(&0)
            && b.matched_indices.last().copied() == b.total_words.checked_sub(1);
        is_whole.then_some(b.confidence - unheard as f32 * edit)
    };
    let mut best: Option<(usize, f32)> = None;
    for (i, span) in ranked.iter().enumerate() {
        if let Some(f) = fit(span)
            && best.is_none_or(|(_, b)| f > b)
        {
            best = Some((i, f));
        }
    }
    let (found, best_fit) = best?;
    let twins = reference.identical_ayat_of(ranked[found].surah, ranked[found].ayah);
    ranked
        .iter()
        .enumerate()
        .filter(|&(i, b)| i != found && !twins.contains(&(b.surah, b.ayah)))
        .filter_map(|(_, b)| fit(b))
        .all(|f| best_fit - f >= edit * 0.5)
        .then_some(found)
}

/// Whether `span` starts where a surah does after its Basmala.
fn opens_surah(span: &VerifiedSpan) -> bool {
    span.start_ref <= 2 && (span.ayah == 1 || (span.surah == 1 && span.ayah == 2))
}

/// Whether `heard` is the opening of `phrase` still being said.
pub(crate) fn opens_phrase(phrase: &[u8], heard: &[u8], max_cost_per: f32) -> bool {
    heard.len() <= phrase.len() + 2 && align_prefix_phrase(heard, phrase, max_cost_per).is_some()
}

/// A distant place that fits better than the followed one, and since when.
#[derive(Debug, Clone, Copy)]
struct Rival {
    ayah: (u16, u16),
    active: (u16, u16),
    since: u64,
}

/// Stateful whole-Quran "Which Ayah?" streaming engine (`AyahIdentifyService.ts` parity).
#[derive(Debug)]
pub struct AyahIdentifyEngine {
    reference: Arc<ReferenceIndex>,
    index: Arc<IdentifyIndex>,
    config: IdentifyConfig,
    frontend: AudioFrontend,
    ctc: CtcDecoder,
    tok_scratch: Vec<DecodedToken>,
    hyp: Vec<DecodedToken>,
    status: IdentifyStatus,
    matched: Option<(u16, u16)>,
    current: Option<(u16, u16)>,
    matched_at_ms: Option<u64>,
    last_candidates: Vec<IdentifyCandidate>,
    last_word_progress: Option<IdentifyWordProgress>,
    recited_ayat: Vec<(u16, u16, f32)>,
    last_confidence: f32,
    /// Ayah the hypothesis starts in once placed: `current` or the one before it.
    anchor: Option<(u16, u16)>,
    rival: Option<Rival>,
    /// A Basmala was just heard between surahs, so a surah opening is expected.
    after_basmala: bool,
    /// Phonemes heard so far.
    heard: u64,
}

impl AyahIdentifyEngine {
    /// Creates a new whole-Quran identification session sharing a prebuilt [`IdentifyIndex`].
    #[must_use]
    pub fn new(
        reference: Arc<ReferenceIndex>,
        index: Arc<IdentifyIndex>,
        config: IdentifyConfig,
    ) -> Self {
        Self {
            reference,
            index,
            config,
            frontend: AudioFrontend::new(),
            ctc: CtcDecoder::new(),
            tok_scratch: Vec::with_capacity(64),
            hyp: Vec::with_capacity(MAX_IDENTIFY_HYP),
            status: IdentifyStatus::Listening,
            matched: None,
            current: None,
            matched_at_ms: None,
            last_candidates: Vec::new(),
            last_word_progress: None,
            recited_ayat: Vec::new(),
            last_confidence: 0.0,
            anchor: None,
            rival: None,
            after_basmala: false,
            heard: 0,
        }
    }

    /// Current audio clock in ms.
    #[must_use]
    pub fn audio_clock_ms(&self) -> u64 {
        self.frontend.audio_clock_ms()
    }

    /// Current session status.
    #[must_use]
    pub fn status(&self) -> IdentifyStatus {
        self.status
    }

    /// Current locked `(surah, ayah, word_in_ayah)` location, if placed.
    #[must_use]
    pub fn current_verse_location(&self) -> Option<(u16, u16, u16)> {
        if let Some(ref wp) = self.last_word_progress {
            return Some((wp.surah, wp.ayah, wp.word_index));
        }
        self.current.map(|(s, a)| (s, a, 0))
    }

    /// Pushes 16 kHz mono `i16` PCM samples and returns Tilawa `[1, 45, 80]` fbank windows.
    pub fn push_pcm(&mut self, pcm: &[i16]) -> PcmStep {
        let fe = self.frontend.push_pcm(pcm);
        if self.matched.is_none()
            && self.status == IdentifyStatus::Listening
            && self.audio_clock_ms() >= self.config.timeout_ms
        {
            self.status = IdentifyStatus::NotFound;
        }
        PcmStep {
            level: fe.level,
            is_speech: fe.is_speech,
            snr_db: fe.snr_db,
            fbank_windows: fe.fbank_windows,
            window_count: fe.window_count,
            word_updates: Vec::new(),
            judge_requests: Vec::new(),
        }
    }

    /// Drains any trailing padded Tilawa fbank windows at end-of-take (idempotent).
    pub fn drain_tail_windows(&mut self) -> (Vec<f32>, u32) {
        self.frontend.drain_tail_windows(self.ctc.frames() as usize)
    }

    /// Feeds Tilawa CTC logits (`[frames, 38]` flattened) and emits `verse_candidate` &
    /// `word_progress` events.
    pub fn push_ctc_logits(&mut self, log_probs: &[f32]) -> IdentifyUpdate {
        self.tok_scratch.clear();
        self.ctc.push_window(log_probs, &mut self.tok_scratch);
        self.step_scratch()
    }

    /// Evaluates the hypothesis directly from pre-decoded tokens (shared by `PracticeEngine`).
    pub(crate) fn push_decoded_tokens(&mut self, tokens: &[DecodedToken]) -> IdentifyUpdate {
        self.tok_scratch.clear();
        self.tok_scratch.extend_from_slice(tokens);
        self.step_scratch()
    }

    fn step_scratch(&mut self) -> IdentifyUpdate {
        let tokens = std::mem::take(&mut self.tok_scratch);
        for chunk in tokens.chunks(EVALUATE_STEP) {
            self.ingest_decoded_tokens(chunk);
            self.evaluate(false);
        }
        self.tok_scratch = tokens;
        self.update()
    }

    /// Resets audio/CTC state while retaining the index & config.
    pub fn reset(&mut self) {
        self.frontend.reset();
        self.ctc.reset();
        self.tok_scratch.clear();
        self.hyp.clear();
        self.status = IdentifyStatus::Listening;
        self.matched = None;
        self.current = None;
        self.matched_at_ms = None;
        self.last_candidates.clear();
        self.last_word_progress = None;
        self.recited_ayat.clear();
        self.last_confidence = 0.0;
        self.anchor = None;
        self.rival = None;
        self.after_basmala = false;
        self.heard = 0;
    }

    /// Finalizes the session, flushing any pending CTC run and computing final twins & summary.
    pub fn finish(&mut self) -> IdentifySummary {
        self.tok_scratch.clear();
        self.ctc.finish(&mut self.tok_scratch);
        let tokens = std::mem::take(&mut self.tok_scratch);
        self.ingest_decoded_tokens(&tokens);
        self.evaluate(true);

        if let Some(current) = self.current {
            self.record_recited(current, self.last_confidence);
        }

        let final_status = if self.matched.is_some() {
            IdentifyStatus::Found
        } else if self.status == IdentifyStatus::NotFound
            || self.audio_clock_ms() >= self.config.timeout_ms
        {
            IdentifyStatus::NotFound
        } else {
            IdentifyStatus::Stopped
        };
        self.status = final_status;
        let twins = self
            .current
            .or(self.matched)
            .map(|(s, a)| self.reference.identical_ayat_of(s, a))
            .unwrap_or_default();

        IdentifySummary {
            status: final_status,
            matched: self.matched,
            current: self.current,
            twins,
            candidates: self.last_candidates.clone(),
            recited_ayat: self.recited_ayat.clone(),
            time_to_match_ms: self.matched_at_ms,
            listened_ms: self.audio_clock_ms(),
            engine_version: self.config.engine_version,
        }
    }

    fn ingest_decoded_tokens(&mut self, tokens: &[DecodedToken]) {
        for &t in tokens {
            if t.id == WORD_BOUNDARY {
                continue;
            }
            if let Some(last) = self.hyp.last_mut()
                && last.id == t.id
                && t.start_frame.saturating_sub(last.end_frame) <= 3
            {
                last.end_frame = t.end_frame;
                last.conf = last.conf.max(t.conf);
                continue;
            }
            self.hyp.push(t);
            self.heard += 1;
        }
        if self.hyp.len() > MAX_IDENTIFY_HYP {
            let drop = self.hyp.len() - MAX_IDENTIFY_HYP;
            self.hyp.drain(..drop);
        }
    }

    fn evaluate(&mut self, finishing: bool) {
        let min_tokens = if finishing { 4 } else { MIN_SEARCH_TOKENS };
        if self.hyp.len() < min_tokens {
            return;
        }
        if self.matched.is_none() {
            self.acquire(min_tokens, finishing);
        } else {
            self.follow(min_tokens, finishing);
        }
    }

    fn update(&mut self) -> IdentifyUpdate {
        let now_ms = self.audio_clock_ms();
        if self.matched.is_none()
            && now_ms >= self.config.timeout_ms
            && self.status != IdentifyStatus::NotFound
        {
            self.status = IdentifyStatus::NotFound;
            self.evaluate(true);
        }
        let twins = self
            .current
            .or(self.matched)
            .map(|(s, a)| self.reference.identical_ayat_of(s, a))
            .unwrap_or_default();
        IdentifyUpdate {
            status: self.status,
            verse_candidates: self.last_candidates.clone(),
            word_progress: self.last_word_progress.clone(),
            matched: self.matched,
            current: self.current,
            twins,
            elapsed_ms: now_ms,
        }
    }

    fn hyp_ids(&self) -> Vec<u8> {
        self.hyp.iter().map(|t| t.id).collect()
    }

    fn basmala_phonemes(&self) -> Vec<u8> {
        let Some((b0, b1)) = self.reference.ayah_word_range(1, 1) else {
            return Vec::new();
        };
        (b0..b1)
            .flat_map(|g| self.reference.primary_form(g).iter().copied())
            .collect()
    }

    /// Searches the whole Quran for the first place.
    fn acquire(&mut self, min_tokens: usize, finishing: bool) {
        let ids = self.hyp_ids();
        // The Isti'adha is not Quran, but parts of it are (`2:67`, `16:98`, `23:98`): place nothing
        // until something else follows it.
        let istiadha = istiadha_forms();
        let mut from = istiadha
            .iter()
            .filter_map(|phrase| align_prefix_phrase(phrase, &ids, PHRASE_MAX_COST))
            .min_by(|a, b| a.0.total_cmp(&b.0))
            .map_or(0, |(_, end)| end);
        if ids.len() - from < min_tokens
            || (from == 0
                && (0..=2usize).any(|skip| {
                    ids.len() >= skip + MIN_SEARCH_TOKENS
                        && istiadha
                            .iter()
                            .any(|phrase| opens_phrase(phrase, &ids[skip..], PHRASE_MAX_COST / 2.0))
                }))
        {
            self.last_candidates.clear();
            return;
        }
        let after_istiadha = from;

        // When not explicitly practicing `1:1` (`hint == Some((1, 1))`), handle leading Basmala
        // cleanly so saying `بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ` before another Surah (e.g.
        // As-Saffat `37:1`) strips the Basmala once post-Basmala phonemes arrive, while bare
        // Basmala still surfaces `1:1` in `verse_candidates` without prematurely locking
        // (`bare_basmala` below).
        let hinted_fatihah = self.config.hint == Some((1, 1));
        if !hinted_fatihah
            && let Some((_, end)) = align_prefix_phrase(
                &self.basmala_phonemes(),
                &ids[after_istiadha..],
                PHRASE_MAX_COST,
            )
            && ids.len() - after_istiadha - end >= MIN_SEARCH_TOKENS
        {
            from += end;
        }
        let after_basmala = from > after_istiadha;
        let mut verified = self.rank_hypothesis(&ids[from..], after_basmala);
        // The Basmala opens a surah, so an ayah that only contains these words is no rival.
        if after_basmala && let Some(top) = verified.first().map(|b| b.confidence) {
            let as_good = |b: &VerifiedSpan| opens_surah(b) && b.confidence >= top - 0.03;
            if verified.iter().any(as_good) {
                verified.retain(as_good);
            }
        }
        // If Basmala was followed by Al-Fatihah `1:2`, re-rank the full Basmala + `1:2` span so
        // `1:1` locks cleanly with active progress on `1:2`.
        if after_basmala
            && verified
                .first()
                .is_some_and(|b| b.surah == 1 && b.ayah == 2 && b.confidence >= LOCK_CONFIDENCE)
            && is_separated(&self.reference, &verified, ids.len() - from)
        {
            let full_verified = self.rank_hypothesis(&ids[after_istiadha..], false);
            if full_verified.first().is_some_and(|b| {
                b.surah == 1
                    && b.ayah == 1
                    && b.active_surah == 1
                    && b.active_ayah == 2
                    && b.confidence >= LOCK_CONFIDENCE
            }) {
                verified = full_verified;
                from = after_istiadha;
            }
        }

        // If the full hypothesis matches nothing well (e.g. noise or a false start before the
        // ayah), re-check recent suffixes.
        if verified
            .first()
            .is_none_or(|b| b.confidence < LOCK_CONFIDENCE)
        {
            for tail_len in TAIL_LENGTHS {
                if ids.len() - from <= tail_len {
                    continue;
                }
                let tail_from = ids.len() - tail_len;
                let tail_verified = self.rank_hypothesis(&ids[tail_from..], false);
                if tail_verified
                    .first()
                    .is_some_and(|b| b.confidence >= LOCK_CONFIDENCE + TAIL_CONFIDENCE_BONUS)
                {
                    verified = tail_verified;
                    from = tail_from;
                    break;
                }
            }
        }
        let whole = if finishing && !is_separated(&self.reference, &verified, ids.len() - from) {
            whole_ayah(&self.reference, &verified, ids.len() - from)
        } else {
            None
        };
        if let Some(found) = whole {
            verified[..=found].rotate_right(1);
        }
        self.last_candidates = self.candidates_of(&verified);

        let Some(best) = verified.first() else {
            return;
        };
        if best.confidence < LOCK_CONFIDENCE
            || !(best.matched_indices.len() >= 2
                || best.total_words <= 2
                || (finishing && !best.matched_indices.is_empty()))
        {
            return;
        }
        // Hold bare partial/complete Basmala `(1, 1)` until `1:2` continues or `finishing`
        // (unless the caller explicitly hinted `(1, 1)` for Al-Fatihah practice).
        let bare_basmala = best.surah == 1
            && best.ayah == 1
            && !(best.active_surah == 1
                && best.active_ayah == 2
                && best.active_matched_indices.len() >= 2);
        if bare_basmala && !finishing && !hinted_fatihah {
            return;
        }
        // A whole hinted ayah may be equally part of another one; the hint decides then.
        let hinted_whole = self.config.hint == Some((best.surah, best.ayah))
            && best.matched_indices.last().copied() == best.total_words.checked_sub(1);
        if !(is_separated(&self.reference, &verified, ids.len() - from)
            || (bare_basmala && finishing)
            || hinted_whole
            || whole.is_some())
        {
            return;
        }
        self.matched = Some((best.surah, best.ayah));
        self.matched_at_ms = Some(self.audio_clock_ms());
        self.status = IdentifyStatus::Found;
        self.place(best, from);
    }

    /// Follows the reciter from the current place, leaving it for a distant one only when the
    /// distant one clearly fits better for a while.
    fn follow(&mut self, min_tokens: usize, finishing: bool) {
        let basmala = self.basmala_phonemes();
        let [long, plain] = istiadha_forms();
        let phrases = [(&long, false), (&plain, false), (&basmala, true)];
        for (phrase, is_basmala) in phrases {
            if let Some(end) = self.finished_phrase(phrase, &self.hyp_ids()) {
                self.hyp.drain(..end);
                self.rival = None;
                self.after_basmala = is_basmala;
            }
        }
        let ids = self.hyp_ids();
        if ids.len() < min_tokens {
            return;
        }
        if phrases
            .iter()
            .any(|&(phrase, _)| self.phrase_in_progress(phrase, &ids))
        {
            self.rival = None;
            return;
        }

        let full = self
            .rank_local(&ids)
            .into_iter()
            .next()
            .filter(|b| b.confidence >= LOCK_CONFIDENCE);
        let steady = full.as_ref().is_some_and(|full| {
            self.rank_local(&ids[ids.len().saturating_sub(RECENT_TOKENS)..])
                .first()
                .is_some_and(|recent| {
                    recent.confidence >= RECENT_CONFIDENCE && recent.active() == full.active()
                })
        });
        if let Some(full) = &full
            && steady
        {
            self.settle(full, 0);
            return;
        }

        for len in TAIL_LENGTHS {
            let from = ids.len().saturating_sub(len);
            let tail = &ids[from..];
            let needed = if from == 0 {
                LOCK_CONFIDENCE
            } else {
                LOCK_CONFIDENCE + TAIL_CONFIDENCE_BONUS
            };
            let local = self
                .rank_local(tail)
                .into_iter()
                .next()
                .filter(|b| b.confidence >= needed);
            let ranked = self.rank_hypothesis(tail, self.after_basmala);
            if let Some(best) = ranked.first()
                && best.confidence >= needed
                && (best.matched_indices.len() >= 2 || best.total_words <= 2)
                && !self.is_local((best.surah, best.ayah))
                && !self.is_local(best.active())
                && local
                    .as_ref()
                    .is_none_or(|l| best.tie_score - l.confidence >= commit_margin(tail.len()))
                && is_separated(&self.reference, &ranked, tail.len())
            {
                if self.rival_holds(best, finishing) {
                    self.settle(best, from);
                }
                return;
            }
            if let Some(local) = local {
                match &full {
                    Some(full) if full.active() == local.active() => self.settle(full, 0),
                    _ => self.settle(&local, from),
                }
                return;
            }
            if from == 0 {
                break;
            }
        }
        self.rival = None;
    }

    /// Whether `best` has been the distant place for long enough to move there.
    fn rival_holds(&mut self, best: &VerifiedSpan, finishing: bool) -> bool {
        if self.after_basmala && opens_surah(best) {
            return true;
        }
        let ayah = (best.surah, best.ayah);
        let active = best.active();
        let held = self
            .rival
            .filter(|r| ayah == r.ayah || ayah == r.active || active == r.active);
        let since = held.map_or(self.heard, |r| r.since);
        self.rival = Some(Rival {
            ayah,
            active,
            since,
        });
        held.is_some() && (finishing || self.heard - since >= JUMP_PHONEMES)
    }

    fn settle(&mut self, best: &VerifiedSpan, from: usize) {
        self.rival = None;
        // The hypothesis starts in the previous ayah and now reaches only its end: alignment jitter
        // at the boundary, not a return.
        if from == 0 && self.anchor == Some(best.active()) && self.current != self.anchor {
            return;
        }
        self.last_candidates = self.candidates_of(std::slice::from_ref(best));
        self.place(best, from);
    }

    /// Makes `best`, aligned with the hypothesis from `from` on, the current place.
    fn place(&mut self, best: &VerifiedSpan, from: usize) {
        let active = best.active();
        let start = (best.surah, best.ayah);
        if let Some(prev) = self.current
            && prev != active
        {
            self.after_basmala = false;
            let left = self.occurrence_before(prev, start);
            self.record_recited(left, self.last_confidence);
        }
        // A short ayah can be over before anything is placed: log it if the alignment holds it.
        if start != active && best.matched_indices.len() * 2 >= usize::from(best.total_words) {
            self.record_recited(start, best.confidence);
        }
        self.current = Some(active);
        self.anchor = Some(start);
        self.rival = None;
        self.last_confidence = best.confidence;
        self.last_word_progress = Some(IdentifyWordProgress {
            surah: best.active_surah,
            ayah: best.active_ayah,
            word_index: best.active_word_index,
            total_words: best.active_total_words,
            matched_indices: best.active_matched_indices.clone(),
        });
        self.hyp.drain(..from);
        // Once the next ayah is under way, drop the finished one so that the one after it fits.
        if active != start && best.active_len >= NEXT_AYAH_TOKENS.min(best.active_total_len) {
            let drop = self.hyp.len().saturating_sub(best.active_len);
            self.hyp.drain(..drop);
            self.anchor = Some(active);
        }
    }

    fn record_recited(&mut self, ayah: (u16, u16), confidence: f32) {
        if !self.recited_ayat.iter().any(|&(s, a, _)| (s, a) == ayah) {
            self.recited_ayat.push((ayah.0, ayah.1, confidence));
        }
    }

    /// The occurrence of `ayah`'s wording that leads into `next`, when the reciter turns out not to
    /// be at the one first picked among identical ayat.
    fn occurrence_before(&self, ayah: (u16, u16), next: (u16, u16)) -> (u16, u16) {
        if self.is_local(next) {
            return ayah;
        }
        let next_idx = self.reference.ayah_index(next.0, next.1);
        self.reference
            .identical_ayat_of(ayah.0, ayah.1)
            .into_iter()
            .find(|&(s, a)| {
                self.reference
                    .ayah_index(s, a)
                    .zip(next_idx)
                    .is_some_and(|(idx, next_idx)| (idx..=idx + 2).contains(&next_idx))
            })
            .unwrap_or(ayah)
    }

    /// The followed ayah and the two after it.
    fn local_ayat(&self) -> impl Iterator<Item = (u16, u16)> + '_ {
        std::iter::successors(self.anchor, |&(s, a)| self.reference.next_ayah(s, a)).take(3)
    }

    fn is_local(&self, ayah: (u16, u16)) -> bool {
        self.local_ayat().any(|a| a == ayah)
    }

    /// Ranks [`Self::local_ayat`] against `ids`, nearer ones first when they fit about equally.
    fn rank_local(&self, ids: &[u8]) -> Vec<VerifiedSpan> {
        let mut spans: Vec<VerifiedSpan> = self
            .local_ayat()
            .enumerate()
            .filter_map(|(ahead, (s, a))| {
                let idx = self.reference.ayah_index(s, a)?;
                let mut span =
                    verify_ayah_candidate(&self.reference, idx, ids, None, &[], None, false)?;
                span.tie_score = span.confidence - 0.05 * ahead as f32;
                Some(span)
            })
            .collect();
        spans.sort_by(|a, b| b.tie_score.total_cmp(&a.tie_score));
        spans
    }

    /// Whether the text around the current place accounts for `ids` at least as well as a phrase
    /// that costs `cost_per` (the Basmala in `1:1` and `27:30`, the Isti'adha wording in `16:98`).
    fn expects(&self, ids: &[u8], cost_per: f32) -> bool {
        self.rank_local(ids)
            .iter()
            .any(|b| b.confidence >= 1.0 - cost_per)
    }

    /// End of a finished `phrase` in `ids` that the current place does not itself expect.
    fn finished_phrase(&self, phrase: &[u8], ids: &[u8]) -> Option<usize> {
        if phrase.len() < PHRASE_PREFIX || ids.len() * 3 < phrase.len() * 2 {
            return None;
        }
        let (cost, start, end) = semi_global_align(phrase, ids);
        let cost_per = cost / phrase.len() as f32;
        // The last word may still be coming: it is cheap to leave out.
        let finished =
            end > 0 && (ids[end - 1] == phrase[phrase.len() - 1] || ids.len() >= end + 4);
        (finished
            && cost_per <= PHRASE_MAX_COST
            && end.saturating_sub(start) * 3 >= phrase.len() * 2
            && !self.expects(&ids[start..end], cost_per))
        .then_some(end)
    }

    fn phrase_in_progress(&self, phrase: &[u8], ids: &[u8]) -> bool {
        (PHRASE_PREFIX..=ids.len().min(phrase.len())).any(|len| {
            let tail = &ids[ids.len() - len..];
            align_prefix_phrase(tail, phrase, PHRASE_MAX_COST / 2.0)
                .is_some_and(|(cost_per, _)| !self.expects(tail, cost_per))
        })
    }

    fn candidates_of(&self, spans: &[VerifiedSpan]) -> Vec<IdentifyCandidate> {
        spans
            .iter()
            .take(MAX_RETURNED_CANDIDATES)
            .map(|v| IdentifyCandidate {
                surah: v.surah,
                ayah: v.ayah,
                confidence: v.confidence,
                matched_words: v.matched_indices.len() as u16,
                total_words: v.total_words,
                twins: self.reference.identical_ayat_of(v.surah, v.ayah),
            })
            .collect()
    }

    fn rank_hypothesis(&self, hyp_ids: &[u8], prefer_surah_start: bool) -> Vec<VerifiedSpan> {
        let cand_indices = self.index.retrieve_candidates(
            &self.reference,
            hyp_ids,
            self.config.hint,
            self.current,
            TOP_RERANK_CANDIDATES,
        );

        let mut verified: Vec<VerifiedSpan> = cand_indices
            .into_iter()
            .filter_map(|idx| {
                verify_ayah_candidate(
                    &self.reference,
                    idx,
                    hyp_ids,
                    self.config.hint,
                    &[],
                    self.current,
                    prefer_surah_start,
                )
            })
            .collect();
        verified.sort_by(|a, b| {
            b.tie_score
                .total_cmp(&a.tie_score)
                .then_with(|| (a.surah, a.ayah).cmp(&(b.surah, b.ayah)))
        });
        verified
    }
}
