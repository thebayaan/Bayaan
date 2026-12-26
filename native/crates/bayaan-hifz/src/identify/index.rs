//! The compact whole-Quran phoneme inverted index and candidate retrieval.

use super::verify::verify_ayah_candidate;
use super::*;
use crate::reference::ReferenceIndex;
use crate::tokens::{VOCAB_SIZE, is_vowel};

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
