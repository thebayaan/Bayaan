//! Joining token posting lists into ranked hits: phrase (including run-ons across one-word ayahs)
//! and all-words proximity matching.

use super::posting::{flags_of, posting_score, slot_of};
use super::{
    FLAG_HAS_HAMZA, QURAN_FLAG_RANGE, QURAN_ONE_WORD_AYAHS, QURAN_SLOT_STRIDE, QuranTextMatchKind,
    QuranTextSearchResult, check_cancelled,
};
use crate::search_norm::QuranQueryToken;
use bayaan_models::{BayaanResult, SearchHit, SearchMatchSpan, TOTAL_VERSES, VerseKey};
use std::collections::{BTreeMap, HashMap, HashSet};
use std::sync::atomic::AtomicBool;

// ── Posting Join & Ranking ──────────────────────────────────────────────────

#[derive(Clone, Copy)]
pub(super) enum HamzaRule {
    Any,
    MustHave,
    MustNotHave,
}

impl HamzaRule {
    pub(super) fn for_token(token: &QuranQueryToken) -> Self {
        if token.needs_hamza {
            Self::MustHave
        } else if token.opening {
            Self::MustNotHave
        } else {
            Self::Any
        }
    }

    #[inline]
    pub(super) fn allows(self, code: u32) -> bool {
        match self {
            Self::Any => true,
            Self::MustHave => (flags_of(code) & FLAG_HAS_HAMZA) != 0,
            Self::MustNotHave => (flags_of(code) & FLAG_HAS_HAMZA) == 0,
        }
    }
}

pub(super) struct PostingList<'a> {
    pub(super) codes: &'a [u32],
    pub(super) exact: bool,
}

pub(super) struct TokenPostings<'a> {
    pub(super) lists: Vec<PostingList<'a>>,
    pub(super) hamza: HamzaRule,
}

impl<'a> TokenPostings<'a> {
    fn total_codes(&self) -> usize {
        self.lists.iter().map(|l| l.codes.len()).sum()
    }

    fn score_at(&self, slot: u32) -> u32 {
        let from = slot * QURAN_FLAG_RANGE;
        let to = from + QURAN_FLAG_RANGE;
        let mut best = 0u32;
        for list in &self.lists {
            let start = list.codes.partition_point(|&c| c < from);
            for &code in &list.codes[start..] {
                if code >= to {
                    break;
                }
                if !self.hamza.allows(code) {
                    continue;
                }
                best = best.max(posting_score(code, list.exact));
            }
        }
        best
    }

    fn slot_map(&self, cancel: Option<&AtomicBool>) -> BayaanResult<HashMap<u32, u32>> {
        let mut map = HashMap::new();
        for list in &self.lists {
            check_cancelled(cancel)?;
            for (idx, &code) in list.codes.iter().enumerate() {
                if (idx & 0x3FF) == 0 {
                    check_cancelled(cancel)?;
                }
                if !self.hamza.allows(code) {
                    continue;
                }
                let slot = slot_of(code);
                let score = posting_score(code, list.exact);
                map.entry(slot)
                    .and_modify(|s: &mut u32| *s = (*s).max(score))
                    .or_insert(score);
            }
        }
        Ok(map)
    }
}

pub(super) fn one_word_verse_indices() -> HashSet<u16> {
    let mut set = HashSet::with_capacity(QURAN_ONE_WORD_AYAHS.len());
    for &(surah, ayah) in QURAN_ONE_WORD_AYAHS {
        if let Ok(key) = VerseKey::new(surah, ayah)
            && let Ok(idx) = key.to_verse_index()
        {
            set.insert(idx);
        }
    }
    set
}

pub(super) fn join_phrase(
    postings: &[TokenPostings<'_>],
    one_word_verses: &HashSet<u16>,
    cancel: Option<&AtomicBool>,
) -> BayaanResult<Vec<SearchHit>> {
    check_cancelled(cancel)?;
    if postings.is_empty() {
        return Ok(Vec::new());
    }
    let mut anchor = 0usize;
    let mut anchor_size = postings[0].total_codes();
    for (k, p) in postings.iter().enumerate().skip(1) {
        let sz = p.total_codes();
        if sz < anchor_size {
            anchor = k;
            anchor_size = sz;
        }
    }

    let mut maps: Vec<Option<HashMap<u32, u32>>> = Vec::with_capacity(postings.len());
    for (k, p) in postings.iter().enumerate() {
        check_cancelled(cancel)?;
        if k == anchor || p.lists.len() > 8 {
            maps.push(Some(p.slot_map(cancel)?));
        } else {
            maps.push(None);
        }
    }

    let score_of = |k: usize, slot: u32| -> u32 {
        match &maps[k] {
            Some(m) => m.get(&slot).copied().unwrap_or(0),
            None => postings[k].score_at(slot),
        }
    };

    let mut verses: HashMap<u16, (u32, Vec<SearchMatchSpan>)> = HashMap::new();
    let length = postings.len() as u16;
    if let Some(anchor_map) = &maps[anchor] {
        for (iter_idx, (&slot, &anchor_score)) in anchor_map.iter().enumerate() {
            if (iter_idx & 0xFF) == 0 {
                check_cancelled(cancel)?;
            }
            let Some(start) = slot.checked_sub(anchor as u32) else {
                continue;
            };
            let verse_index_u32 = start / QURAN_SLOT_STRIDE;
            let pos = start % QURAN_SLOT_STRIDE;
            if pos == 0 || verse_index_u32 >= u32::from(TOTAL_VERSES) {
                continue;
            }
            let mut score = anchor_score;
            for k in 0..postings.len() {
                if k == anchor {
                    continue;
                }
                score = score.min(score_of(k, start + k as u32));
                if score == 0 {
                    break;
                }
            }
            if score == 0 {
                continue;
            }
            let entry = verses
                .entry(verse_index_u32 as u16)
                .or_insert_with(|| (0, Vec::new()));
            entry.0 = entry.0.max(score);
            entry.1.push(SearchMatchSpan {
                position: pos as u16,
                length,
            });
        }
    }

    // Run-on phrases starting on a one-word ayah (e.g. `الم ذلك الكتاب` -> `2:2`)
    if postings.len() > 1 {
        check_cancelled(cancel)?;
        for &first in one_word_verses {
            let Ok(first_key) = VerseKey::from_verse_index(first) else {
                continue;
            };
            let mut lead_score = u32::MAX;
            for lead in 1..postings.len() {
                let verse = first.saturating_add((lead - 1) as u16);
                if !one_word_verses.contains(&verse) {
                    break;
                }
                let s = score_of(lead - 1, u32::from(verse) * QURAN_SLOT_STRIDE + 1);
                lead_score = lead_score.min(s);
                if lead_score == 0 {
                    break;
                }
                let next = verse + 1;
                if next >= TOTAL_VERSES {
                    break;
                }
                let Ok(next_key) = VerseKey::from_verse_index(next) else {
                    break;
                };
                if next_key.surah != first_key.surah {
                    break;
                }
                let mut total = lead_score;
                for k in lead..postings.len() {
                    let next_slot = u32::from(next) * QURAN_SLOT_STRIDE + 1 + (k - lead) as u32;
                    total = total.min(score_of(k, next_slot));
                    if total == 0 {
                        break;
                    }
                }
                if total > 0 {
                    let span = SearchMatchSpan {
                        position: 1,
                        length: (postings.len() - lead) as u16,
                    };
                    let entry = verses.entry(next).or_insert_with(|| (0, Vec::new()));
                    entry.0 = entry.0.max(total);
                    if !entry.1.contains(&span) {
                        entry.1.push(span);
                    }
                }
            }
        }
    }

    check_cancelled(cancel)?;
    let mut hits = Vec::with_capacity(verses.len());
    for (verse_index, (score, mut matches)) in verses {
        matches.sort_by_key(|m| (m.position, m.length));
        matches.dedup();
        let verse_key = VerseKey::from_verse_index(verse_index)?;
        hits.push(SearchHit {
            verse_key,
            verse_index,
            score,
            matches,
            snippet: None,
        });
    }
    hits.sort_by(|a, b| {
        b.score
            .cmp(&a.score)
            .then(a.verse_index.cmp(&b.verse_index))
    });
    Ok(hits)
}

pub(super) fn join_all_words(
    postings: &[TokenPostings<'_>],
    cancel: Option<&AtomicBool>,
) -> BayaanResult<Vec<SearchHit>> {
    check_cancelled(cancel)?;
    if postings.len() < 2 {
        return Ok(Vec::new());
    }
    let mut token_maps: Vec<HashMap<u32, u32>> = Vec::with_capacity(postings.len());
    for p in postings {
        token_maps.push(p.slot_map(cancel)?);
    }
    let num_tokens = token_maps.len();
    let mut by_verse: HashMap<u16, Vec<HashMap<u16, u32>>> = HashMap::new();

    for (k, slots) in token_maps.iter().enumerate() {
        check_cancelled(cancel)?;
        for (&slot, &score) in slots {
            let v_u32 = slot / QURAN_SLOT_STRIDE;
            let pos = (slot % QURAN_SLOT_STRIDE) as u16;
            if pos == 0 || v_u32 >= u32::from(TOTAL_VERSES) {
                continue;
            }
            let verse_index = v_u32 as u16;
            if k > 0 && !by_verse.contains_key(&verse_index) {
                continue;
            }
            let per_token = by_verse
                .entry(verse_index)
                .or_insert_with(|| vec![HashMap::new(); num_tokens]);
            per_token[k]
                .entry(pos)
                .and_modify(|s| *s = (*s).max(score))
                .or_insert(score);
        }
    }

    let mut ranked: Vec<(u16, SearchHit)> = Vec::new();
    for (idx, (verse_index, per_token)) in by_verse.into_iter().enumerate() {
        if (idx & 0xFF) == 0 {
            check_cancelled(cancel)?;
        }
        if per_token.iter().any(HashMap::is_empty) {
            continue;
        }
        let score = per_token
            .iter()
            .filter_map(|m| m.values().copied().max())
            .min()
            .unwrap_or(0);
        let span = smallest_window(&per_token);
        let mut positions: Vec<u16> = per_token
            .iter()
            .flat_map(|m| m.keys().copied())
            .collect::<HashSet<_>>()
            .into_iter()
            .collect();
        positions.sort_unstable();
        let verse_key = VerseKey::from_verse_index(verse_index)?;
        ranked.push((
            span,
            SearchHit {
                verse_key,
                verse_index,
                score,
                matches: positions
                    .into_iter()
                    .map(|position| SearchMatchSpan {
                        position,
                        length: 1,
                    })
                    .collect(),
                snippet: None,
            },
        ));
    }

    ranked.sort_by(|(span_a, a), (span_b, b)| {
        span_a
            .cmp(span_b)
            .then(b.score.cmp(&a.score))
            .then(a.verse_index.cmp(&b.verse_index))
    });
    Ok(ranked.into_iter().map(|(_, hit)| hit).collect())
}

fn smallest_window(per_token: &[HashMap<u16, u32>]) -> u16 {
    let mut events: Vec<(u16, usize)> = Vec::new();
    for (k, positions) in per_token.iter().enumerate() {
        for &pos in positions.keys() {
            events.push((pos, k));
        }
    }
    events.sort_unstable_by_key(|&(pos, _)| pos);
    let mut counts = vec![0usize; per_token.len()];
    let mut covered = 0usize;
    let mut best = u16::MAX;
    let mut left = 0usize;
    for &(pos, k) in &events {
        if counts[k] == 0 {
            covered += 1;
        }
        counts[k] += 1;
        while covered == per_token.len() {
            let (left_pos, left_tok) = events[left];
            best = best.min(pos.saturating_sub(left_pos).saturating_add(1));
            counts[left_tok] -= 1;
            if counts[left_tok] == 0 {
                covered -= 1;
            }
            left += 1;
        }
    }
    best
}

pub(super) fn hits_of_codes(
    codes: &[u32],
    cancel: Option<&AtomicBool>,
) -> BayaanResult<Vec<SearchHit>> {
    check_cancelled(cancel)?;
    let mut by_verse: BTreeMap<u16, Vec<u16>> = BTreeMap::new();
    for (idx, &code) in codes.iter().enumerate() {
        if (idx & 0x3FF) == 0 {
            check_cancelled(cancel)?;
        }
        let slot = slot_of(code);
        let v_u32 = slot / QURAN_SLOT_STRIDE;
        let pos = (slot % QURAN_SLOT_STRIDE) as u16;
        if pos == 0 || v_u32 >= u32::from(TOTAL_VERSES) {
            continue;
        }
        by_verse.entry(v_u32 as u16).or_default().push(pos);
    }
    let mut out = Vec::with_capacity(by_verse.len());
    for (verse_index, mut positions) in by_verse {
        positions.sort_unstable();
        positions.dedup();
        let score = positions.len() as u32;
        let verse_key = VerseKey::from_verse_index(verse_index)?;
        out.push(SearchHit {
            verse_key,
            verse_index,
            score,
            matches: positions
                .into_iter()
                .map(|position| SearchMatchSpan {
                    position,
                    length: 1,
                })
                .collect(),
            snippet: None,
        });
    }
    Ok(out)
}

pub(super) fn build_text_result(
    kind: QuranTextMatchKind,
    hits: Vec<SearchHit>,
) -> QuranTextSearchResult {
    let ayah_count = hits.len();
    let occurrence_count = hits.iter().map(|h| h.matches.len()).sum();
    QuranTextSearchResult {
        kind,
        hits,
        ayah_count,
        occurrence_count,
    }
}

pub(super) fn is_more_specific(
    candidate: &QuranTextSearchResult,
    best: &QuranTextSearchResult,
) -> bool {
    if (candidate.ayah_count > 0) != (best.ayah_count > 0) {
        return candidate.ayah_count > 0;
    }
    if candidate.kind != best.kind {
        return candidate.kind == QuranTextMatchKind::Phrase;
    }
    candidate.ayah_count < best.ayah_count
}
