//! Read-only SQLite adapter for `quran-search-v1.db` + fuzzy catalog search engine
//! (Surahs & Reciters) with 100% `origin/develop` golden parity and `AtomicBool` cancellation.
//!
//! Decodes Bayaan's inverted word-form, root, and lemma index (format v2, normalizer v3):
//! - Base-36 delta-encoded postings bit-packed as `code = (verse_index * 256 + position) * 32 + flags`
//! - Exact form, prefix (`form > p AND form < p\u{FFFF} AND whole = 0`), multi-word phrase join,
//!   one-word-ayah run-on phrases, pasted multi-ayah resolution, all-words proximity fallback,
//!   root/lemma search, and Digital Khatt word spelling / seated-hamza normalization
//! - Fuzzy catalog search (`CatalogSearchIndex`, `SurahSearchIndex`, `ReciterSearchIndex`,
//!   `UnifiedCatalogSearch`) matching `utils/search/{createSearchIndex,catalog}.ts` verbatim
//! - Optional attachment of a Digital Khatt words SQLite database (`digital-khatt-v2.db`) to
//!   populate Arabic verse snippets on returned [`SearchHit`]s

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::Path;
use std::sync::Mutex;
use std::sync::atomic::{AtomicBool, Ordering};

use bayaan_models::{
    BayaanError, BayaanResult, SearchHit, SearchMatchSpan, SearchQuery, SearchQueryKind,
    TOTAL_VERSES, VerseKey,
};
use bayaan_quran::catalog::SURAH_ENTRIES;
use lru::LruCache;
use rusqlite::{Connection, params_from_iter};
use serde::{Deserialize, Serialize};

use crate::search_norm::{preprocess_input, strip_root_prefix};
use crate::sqlite::{i64_to_u32, lock_mutex, map_sqlite_err, nonzero_cap, open_read_only};

pub use crate::search_norm::{
    ParsedQuranQuery, QURAN_OPENINGS, QURAN_QUERY_MAX_LENGTH, QURAN_QUERY_MAX_TOKENS,
    QURAN_TIER_FULL, QURAN_TIER_WITHOUT_ARTICLE, QURAN_TIER_WITHOUT_PROCLITICS, QuranProclitic,
    QuranQueryToken, QuranWordForm, QuranWordMorph, QuranWordSpellings, fold_arabic_letters,
    fold_hamza_carriers, fold_quran_query_word, is_folded_form, is_quran_query, is_verse_marker,
    may_be_root_query, parse_quran_query_with, proclitic_of_irab_label, quran_word_forms,
    quran_word_spellings, root_candidates, root_query_string, seated_hamzas, strip_article,
    strip_proclitics, swapped_quran_query,
};
pub use bayaan_quran::normalize::{
    CATALOG_ARTICLES, CATALOG_DEFINITE_ARTICLES, catalog_normalize_search_text,
    catalog_to_search_key, damerau_levenshtein, fold_arabic_letters_strict,
    fold_hamza_carriers_str, fold_long_vowels, latin_skeleton, max_edits_for, strip_arabic_article,
    strip_latin_article, swap_keyboard_layout, tokenize_search_key,
};

/// Expected `meta.format` value for `quran-search-v1.db`.
pub const QURAN_SEARCH_FORMAT: &str = "2";
/// Expected `meta.normalizer` version.
pub const QURAN_NORMALIZER_VERSION: &str = "3";
/// Number of word slots reserved per verse in packed posting codes (1..=255).
pub const QURAN_SLOT_STRIDE: u32 = 256;
/// Number of flag values packed into the lowest 5 bits of each posting code.
pub const QURAN_FLAG_RANGE: u32 = 32;
/// Bitmask for the match tier (`3` full spelling, `2` without proclitics, `1` without `ال`).
pub const FLAG_TIER_MASK: u32 = 3;
/// Flag bit indicating the indexed word carries a hamza.
pub const FLAG_HAS_HAMZA: u32 = 4;
/// Flag bit indicating a rasm-only spelling (drawn letters without small letters).
pub const FLAG_RASM_ONLY: u32 = 8;
/// Reserved flag bit for non-Hafs rewayat (`0` in v1).
pub const FLAG_OTHER_REWAYAH: u32 = 16;

const PREFIX_MIN_CHARS: usize = 3;
const PREFIX_FORM_LIMIT: usize = 4000;
const POSTINGS_CACHE_CAP: usize = 128;

const EXACT_SCORE: u32 = 100;
const PREFIX_SCORE: u32 = 60;
const TIER_SCORE: u32 = 10;
const RASM_PENALTY: u32 = 5;

/// The 28 one-word ayahs in Hafs numbering where a phrase can run on into the next ayah.
const QURAN_ONE_WORD_AYAHS: &[(u16, u16)] = &[
    (2, 1),
    (3, 1),
    (7, 1),
    (19, 1),
    (20, 1),
    (26, 1),
    (28, 1),
    (29, 1),
    (30, 1),
    (31, 1),
    (32, 1),
    (36, 1),
    (40, 1),
    (41, 1),
    (42, 1),
    (42, 2),
    (43, 1),
    (44, 1),
    (45, 1),
    (46, 1),
    (52, 1),
    (55, 1),
    (55, 64),
    (69, 1),
    (89, 1),
    (93, 1),
    (101, 1),
    (103, 1),
];

#[inline]
fn check_cancelled(cancel: Option<&AtomicBool>) -> BayaanResult<()> {
    if cancel.is_some_and(|flag| flag.load(Ordering::Relaxed)) {
        return Err(BayaanError::Cancelled);
    }
    Ok(())
}

/// Unpacked posting decoded from `forms.postings` or `lemmas.postings`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct QuranPosting {
    /// 0-based mushaf verse index (`0..6236`).
    pub verse_index: u16,
    /// 1-based Digital Khatt word slot (`1..=255`).
    pub position: u16,
    /// Spelling tier (`3` = full, `2` = without proclitics, `1` = without `ال`).
    pub tier: u8,
    /// True if the source word contains a hamza.
    pub has_hamza: bool,
    /// True if this form comes only from drawn rasm letters.
    pub rasm_only: bool,
}

/// Root catalog entry from `quran-search-v1.db` (`roots` table).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuranRoot {
    pub id: u32,
    pub root: String,
    pub words: u32,
    pub ayahs: u32,
}

/// Lemma entry belonging to a root (`lemmas` table).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuranLemma {
    pub id: u32,
    pub root_id: u32,
    pub lemma: Option<String>,
    pub words: u32,
    pub ayahs: u32,
}

/// Metadata summary read from `quran-search-v1.db` (`meta` table).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SearchMeta {
    pub format: String,
    pub normalizer: String,
    pub complete: bool,
    pub verses: u32,
    pub words: u32,
    pub forms: u32,
    pub roots: u32,
    pub lemmas: u32,
}

/// Detailed root search result including lemmas and ranked verse hits.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RootSearchHits {
    pub root: QuranRoot,
    pub lemmas: Vec<QuranLemma>,
    pub hits: Vec<SearchHit>,
}

/// Match kind emitted by Quran text search (`utils/search/quranSearch.ts` `QuranTextResult.kind`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum QuranTextMatchKind {
    Phrase,
    AllWords,
}

/// Complete Quran text search result (`utils/search/quranSearch.ts` `QuranTextResult`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuranTextSearchResult {
    pub kind: QuranTextMatchKind,
    pub hits: Vec<SearchHit>,
    pub ayah_count: usize,
    pub occurrence_count: usize,
}

/// Full outcome of a Quran search query (`QuranSearchDataService.ts` `QuranSearchOutcome`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum QuranSearchOutcome {
    None,
    Text {
        result: QuranTextSearchResult,
        root_suggestions: Vec<QuranRoot>,
    },
    Root {
        letters: String,
        candidates: Vec<QuranRoot>,
        result: Option<RootSearchHits>,
    },
}

/// Strict mushaf verse index lookup (`utils/search/quranIndexFormat.ts` `verseIndexOf`).
///
/// Rejects leading zeros (`"02:255"`), out-of-range surahs/ayahs, and malformed strings.
pub fn verse_index_of(verse_key: &str) -> Option<u16> {
    let (s_str, a_str) = verse_key.split_once(':')?;
    if a_str.contains(':')
        || s_str.is_empty()
        || a_str.is_empty()
        || s_str.len() > 3
        || a_str.len() > 3
        || s_str.starts_with('0')
        || a_str.starts_with('0')
        || !s_str.bytes().all(|b| b.is_ascii_digit())
        || !a_str.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let surah = s_str.parse::<u16>().ok()?;
    let ayah = a_str.parse::<u16>().ok()?;
    let key = VerseKey::new(surah, ayah).ok()?;
    key.to_verse_index().ok()
}

/// Formats a 0-based mushaf `verse_index` (`0..6236`) as `"S:A"`
/// (`utils/search/quranIndexFormat.ts` `verseKeyAt`).
pub fn verse_key_at(verse_index: u16) -> BayaanResult<String> {
    Ok(VerseKey::from_verse_index(verse_index)?.as_key_string())
}

/// Returns every matched 1-based DK word slot of `hit`, sorted ascending and deduplicated
/// (`utils/search/quranSearch.ts` `matchedPositions`).
pub fn matched_positions(hit: &SearchHit) -> Vec<u16> {
    let mut positions = Vec::new();
    for m in &hit.matches {
        for offset in 0..m.length {
            positions.push(m.position.saturating_add(offset));
        }
    }
    positions.sort_unstable();
    positions.dedup();
    positions
}

/// Packs a [`QuranPosting`] into its 26-bit unsigned integer code.
pub fn pack_posting(posting: QuranPosting) -> BayaanResult<u32> {
    if posting.verse_index >= TOTAL_VERSES {
        return Err(BayaanError::InvalidVerseIndex {
            index: posting.verse_index,
        });
    }
    if posting.position == 0 || u32::from(posting.position) >= QURAN_SLOT_STRIDE {
        return Err(BayaanError::InvalidArgument {
            message: format!("word position out of range: {}", posting.position),
        });
    }
    if !(1..=3).contains(&posting.tier) {
        return Err(BayaanError::InvalidArgument {
            message: format!("posting tier out of range: {}", posting.tier),
        });
    }
    let flags = u32::from(posting.tier)
        | if posting.has_hamza { FLAG_HAS_HAMZA } else { 0 }
        | if posting.rasm_only { FLAG_RASM_ONLY } else { 0 };
    let slot = u32::from(posting.verse_index) * QURAN_SLOT_STRIDE + u32::from(posting.position);
    Ok(slot * QURAN_FLAG_RANGE + flags)
}

/// Unpacks a 26-bit posting code into a [`QuranPosting`].
pub fn unpack_posting(code: u32) -> BayaanResult<QuranPosting> {
    let flags = code & (QURAN_FLAG_RANGE - 1);
    let tier = (flags & FLAG_TIER_MASK) as u8;
    if tier == 0 {
        return Err(BayaanError::SerializationError {
            message: format!("posting code {code} has invalid tier 0"),
        });
    }
    let slot = code >> 5;
    let verse_index_u32 = slot / QURAN_SLOT_STRIDE;
    let position_u32 = slot % QURAN_SLOT_STRIDE;
    if verse_index_u32 >= u32::from(TOTAL_VERSES) || position_u32 == 0 {
        return Err(BayaanError::SerializationError {
            message: format!(
                "posting code {code} out of range (verse_index={verse_index_u32}, pos={position_u32})"
            ),
        });
    }
    Ok(QuranPosting {
        verse_index: verse_index_u32 as u16,
        position: position_u32 as u16,
        tier,
        has_hamza: (flags & FLAG_HAS_HAMZA) != 0,
        rasm_only: (flags & FLAG_RASM_ONLY) != 0,
    })
}

/// Encodes strictly ascending posting codes as comma-separated base-36 deltas.
pub fn encode_postings(codes: &[u32]) -> BayaanResult<String> {
    if codes.is_empty() {
        return Ok(String::new());
    }
    let mut parts = Vec::with_capacity(codes.len());
    let mut prev = 0u32;
    for (idx, &code) in codes.iter().enumerate() {
        if idx > 0 && code <= prev {
            return Err(BayaanError::InvalidArgument {
                message: "posting codes must be strictly ascending".to_owned(),
            });
        }
        let delta = if idx == 0 { code } else { code - prev };
        parts.push(to_base36(delta));
        prev = code;
    }
    Ok(parts.join(","))
}

/// Decodes a comma-separated base-36 delta postings string into ascending `u32` codes.
pub fn decode_postings(encoded: &str) -> BayaanResult<Vec<u32>> {
    if encoded.is_empty() {
        return Ok(Vec::new());
    }
    let mut out = Vec::new();
    let mut acc = 0u32;
    for part in encoded.split(',') {
        let delta = parse_base36(part)?;
        acc = acc
            .checked_add(delta)
            .ok_or_else(|| BayaanError::SerializationError {
                message: format!("overflow decoding postings delta '{part}'"),
            })?;
        out.push(acc);
    }
    Ok(out)
}

fn to_base36(mut value: u32) -> String {
    const DIGITS: &[u8; 36] = b"0123456789abcdefghijklmnopqrstuvwxyz";
    if value == 0 {
        return "0".to_owned();
    }
    let mut buf = [0u8; 8];
    let mut idx = buf.len();
    while value > 0 {
        idx -= 1;
        buf[idx] = DIGITS[(value % 36) as usize];
        value /= 36;
    }
    String::from_utf8_lossy(&buf[idx..]).into_owned()
}

fn parse_base36(token: &str) -> BayaanResult<u32> {
    if token.is_empty() {
        return Err(BayaanError::SerializationError {
            message: "empty base-36 posting delta".to_owned(),
        });
    }
    let mut val = 0u32;
    for b in token.bytes() {
        let digit = match b {
            b'0'..=b'9' => u32::from(b - b'0'),
            b'a'..=b'z' => u32::from(b - b'a' + 10),
            _ => {
                return Err(BayaanError::SerializationError {
                    message: format!("invalid base-36 character in posting '{token}'"),
                });
            }
        };
        val = val
            .checked_mul(36)
            .and_then(|v| v.checked_add(digit))
            .ok_or_else(|| BayaanError::SerializationError {
                message: format!("base-36 integer overflow in '{token}'"),
            })?;
    }
    Ok(val)
}

#[inline]
fn slot_of(code: u32) -> u32 {
    code >> 5
}

#[inline]
fn flags_of(code: u32) -> u32 {
    code & (QURAN_FLAG_RANGE - 1)
}

#[inline]
fn posting_score(code: u32, exact: bool) -> u32 {
    let flags = flags_of(code);
    let base = if exact { EXACT_SCORE } else { PREFIX_SCORE };
    let tier_bonus = (flags & FLAG_TIER_MASK) * TIER_SCORE;
    let penalty = if (flags & FLAG_RASM_ONLY) != 0 {
        RASM_PENALTY
    } else {
        0
    };
    (base + tier_bonus).saturating_sub(penalty)
}

// ── Posting Join & Ranking ──────────────────────────────────────────────────

#[derive(Clone, Copy)]
enum HamzaRule {
    Any,
    MustHave,
    MustNotHave,
}

impl HamzaRule {
    fn for_token(token: &QuranQueryToken) -> Self {
        if token.needs_hamza {
            Self::MustHave
        } else if token.opening {
            Self::MustNotHave
        } else {
            Self::Any
        }
    }

    #[inline]
    fn allows(self, code: u32) -> bool {
        match self {
            Self::Any => true,
            Self::MustHave => (flags_of(code) & FLAG_HAS_HAMZA) != 0,
            Self::MustNotHave => (flags_of(code) & FLAG_HAS_HAMZA) == 0,
        }
    }
}

struct PostingList<'a> {
    codes: &'a [u32],
    exact: bool,
}

struct TokenPostings<'a> {
    lists: Vec<PostingList<'a>>,
    hamza: HamzaRule,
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

fn one_word_verse_indices() -> HashSet<u16> {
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

fn join_phrase(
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

fn join_all_words(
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

fn hits_of_codes(codes: &[u32], cancel: Option<&AtomicBool>) -> BayaanResult<Vec<SearchHit>> {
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

fn build_text_result(kind: QuranTextMatchKind, hits: Vec<SearchHit>) -> QuranTextSearchResult {
    let ayah_count = hits.len();
    let occurrence_count = hits.iter().map(|h| h.matches.len()).sum();
    QuranTextSearchResult {
        kind,
        hits,
        ayah_count,
        occurrence_count,
    }
}

fn is_more_specific(candidate: &QuranTextSearchResult, best: &QuranTextSearchResult) -> bool {
    if (candidate.ayah_count > 0) != (best.ayah_count > 0) {
        return candidate.ayah_count > 0;
    }
    if candidate.kind != best.kind {
        return candidate.kind == QuranTextMatchKind::Phrase;
    }
    candidate.ayah_count < best.ayah_count
}

// ── SearchDb ────────────────────────────────────────────────────────────────

struct SearchInner {
    conn: Connection,
    words_conn: Option<Connection>,
    /// Lazily loaded 6,236-verse Arabic snippet table indexed by `verse_index` (`0..6236`),
    /// avoiding unindexed per-hit scans of `digital-khatt-v2.db` (83,668 rows, PK `id` only).
    verse_snippets: Option<Vec<String>>,
    exact_cache: LruCache<String, Vec<u32>>,
    prefix_cache: LruCache<(String, usize), Vec<Vec<u32>>>,
}

/// Thread-safe, read-only SQLite adapter for `quran-search-v1.db`.
pub struct SearchDb {
    inner: Mutex<SearchInner>,
    roots_by_id: HashMap<u32, QuranRoot>,
    roots_by_name: HashMap<String, QuranRoot>,
    one_word_verses: HashSet<u16>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<SearchDb>();
};

impl SearchDb {
    /// Opens `quran-search-v1.db` in strict read-only mode and loads the root index into memory.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let conn = open_read_only(path)?;
        Self::from_connections(conn, None)
    }

    /// Opens `quran-search-v1.db` together with a Digital Khatt words database
    /// (e.g. `digital-khatt-v2.db`) so returned [`SearchHit`]s include Arabic verse snippets.
    pub fn open_with_text_db(
        search_path: impl AsRef<Path>,
        words_db_path: impl AsRef<Path>,
    ) -> BayaanResult<Self> {
        let conn = open_read_only(search_path)?;
        let words_conn = open_read_only(words_db_path)?;
        Self::from_connections(conn, Some(words_conn))
    }

    /// Wraps an already-open `rusqlite::Connection` (intended for synthetic in-memory tests).
    pub fn from_connection(conn: Connection) -> BayaanResult<Self> {
        Self::from_connections(conn, None)
    }

    /// Wraps a search connection and an optional words connection (intended for tests).
    pub fn from_connections(
        conn: Connection,
        words_conn: Option<Connection>,
    ) -> BayaanResult<Self> {
        let mut stmt = conn
            .prepare("SELECT id, root, words, ayahs FROM roots ORDER BY id")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut roots_by_id = HashMap::new();
        let mut roots_by_name = HashMap::new();
        for row in rows {
            let (id_i, root_str, words_i, ayahs_i) = row.map_err(map_sqlite_err)?;
            let entry = QuranRoot {
                id: i64_to_u32(id_i, "roots.id")?,
                root: root_str.clone(),
                words: i64_to_u32(words_i, "roots.words")?,
                ayahs: i64_to_u32(ayahs_i, "roots.ayahs")?,
            };
            roots_by_id.insert(entry.id, entry.clone());
            roots_by_name.insert(root_str, entry);
        }
        drop(stmt);

        Ok(Self {
            inner: Mutex::new(SearchInner {
                conn,
                words_conn,
                verse_snippets: None,
                exact_cache: LruCache::new(nonzero_cap(POSTINGS_CACHE_CAP)),
                prefix_cache: LruCache::new(nonzero_cap(POSTINGS_CACHE_CAP / 2)),
            }),
            roots_by_id,
            roots_by_name,
            one_word_verses: one_word_verse_indices(),
        })
    }

    /// Evicts all cached exact and prefix posting lists from the in-memory LRU caches.
    ///
    /// Returns `(evicted_entries, estimated_freed_bytes)`.
    pub fn clear_caches(&self) -> (usize, usize) {
        let Ok(mut inner) = self.inner.lock() else {
            return (0, 0);
        };
        let exact_entries = inner.exact_cache.len();
        let prefix_entries = inner.prefix_cache.len();
        let mut freed_bytes = 0usize;
        for (form, postings) in inner.exact_cache.iter() {
            freed_bytes = freed_bytes
                .saturating_add(form.capacity())
                .saturating_add(
                    postings
                        .capacity()
                        .saturating_mul(std::mem::size_of::<u32>()),
                )
                .saturating_add(64);
        }
        for ((prefix, _), lists) in inner.prefix_cache.iter() {
            freed_bytes = freed_bytes
                .saturating_add(prefix.capacity())
                .saturating_add(64);
            for list in lists {
                freed_bytes = freed_bytes
                    .saturating_add(list.capacity().saturating_mul(std::mem::size_of::<u32>()))
                    .saturating_add(std::mem::size_of::<Vec<u32>>());
            }
        }
        inner.exact_cache.clear();
        inner.prefix_cache.clear();
        (exact_entries.saturating_add(prefix_entries), freed_bytes)
    }

    /// Returns the total number of cached posting entries across `exact_cache` and `prefix_cache`.
    pub fn cached_postings_count(&self) -> usize {
        self.inner
            .lock()
            .map(|inner| {
                inner
                    .exact_cache
                    .len()
                    .saturating_add(inner.prefix_cache.len())
            })
            .unwrap_or(0)
    }

    /// Reads the `meta` table summary from `quran-search-v1.db`.
    pub fn meta(&self) -> BayaanResult<SearchMeta> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare("SELECT key, value FROM meta")
            .map_err(map_sqlite_err)?;
        let mut map = HashMap::new();
        let rows = stmt
            .query_map([], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            let (k, v) = row.map_err(map_sqlite_err)?;
            map.insert(k, v);
        }
        let parse_u32 = |key: &str| -> u32 {
            map.get(key)
                .and_then(|v| v.parse::<u32>().ok())
                .unwrap_or(0)
        };
        Ok(SearchMeta {
            format: map.get("format").cloned().unwrap_or_default(),
            normalizer: map.get("normalizer").cloned().unwrap_or_default(),
            complete: map.get("complete").map(String::as_str) == Some("1"),
            verses: parse_u32("verses"),
            words: parse_u32("words"),
            forms: parse_u32("forms"),
            roots: parse_u32("roots"),
            lemmas: parse_u32("lemmas"),
        })
    }

    /// Lists all `whole = 1` (drawn-form whole-word-only) entries from `forms`, sorted ascending.
    pub fn whole_word_only_forms(&self) -> BayaanResult<Vec<String>> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare("SELECT form FROM forms WHERE whole = 1 ORDER BY form")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(map_sqlite_err)?);
        }
        Ok(out)
    }

    /// Number of indexed roots loaded in memory.
    pub fn root_count(&self) -> usize {
        self.roots_by_id.len()
    }

    /// Returns all indexed Quran roots ordered by word frequency descending.
    pub fn all_roots(&self) -> Vec<QuranRoot> {
        let mut roots: Vec<QuranRoot> = self.roots_by_id.values().cloned().collect();
        roots.sort_by(|a, b| b.words.cmp(&a.words).then(a.id.cmp(&b.id)));
        roots
    }

    /// Lists all lemmas belonging to a root alongside their base-36 delta postings string.
    pub fn lemmas_with_postings_for_root(
        &self,
        root_id: u32,
    ) -> BayaanResult<Vec<(QuranLemma, String)>> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare(
                "SELECT id, lemma, words, ayahs, COALESCE(postings, '') FROM lemmas WHERE root_id = ?1 ORDER BY words DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([i64::from(root_id)], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, Option<String>>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id_i, lemma, words_i, ayahs_i, postings) = row.map_err(map_sqlite_err)?;
            out.push((
                QuranLemma {
                    id: i64_to_u32(id_i, "lemmas.id")?,
                    root_id,
                    lemma,
                    words: i64_to_u32(words_i, "lemmas.words")?,
                    ayahs: i64_to_u32(ayahs_i, "lemmas.ayahs")?,
                },
                postings,
            ));
        }
        Ok(out)
    }

    /// Looks up a root by its exact canonical spaced spelling (e.g. `"ر ح م"`).
    pub fn find_root(&self, root: &str) -> Option<QuranRoot> {
        self.roots_by_name.get(root).cloned()
    }

    /// Returns `true` if `root` (canonical spaced form, e.g. `"ر ح م"`) exists in the index.
    pub fn is_known_root(&self, root: &str) -> bool {
        self.roots_by_name.contains_key(root)
    }

    /// Parses `query` using this database's loaded 1,642-root lexicon.
    pub fn parse_query(&self, query: &str) -> ParsedQuranQuery {
        parse_quran_query_with(query, |r| self.roots_by_name.contains_key(r))
    }

    /// Returns candidate roots for 3–4 Arabic letters, ordered by word count descending.
    pub fn root_suggestions(&self, letters: &str) -> Vec<QuranRoot> {
        let mut roots: Vec<QuranRoot> =
            root_candidates(letters, |r| self.roots_by_name.contains_key(r))
                .into_iter()
                .filter_map(|name| self.roots_by_name.get(&name).cloned())
                .collect();
        roots.sort_by(|a, b| b.words.cmp(&a.words).then(a.id.cmp(&b.id)));
        roots
    }

    /// Lists all lemmas belonging to a root, ordered by word count descending.
    pub fn lemmas_for_root(&self, root_id: u32) -> BayaanResult<Vec<QuranLemma>> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare(
                "SELECT id, lemma, words, ayahs FROM lemmas WHERE root_id = ?1 ORDER BY words DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([i64::from(root_id)], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, Option<String>>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id_i, lemma, words_i, ayahs_i) = row.map_err(map_sqlite_err)?;
            out.push(QuranLemma {
                id: i64_to_u32(id_i, "lemmas.id")?,
                root_id,
                lemma,
                words: i64_to_u32(words_i, "lemmas.words")?,
                ayahs: i64_to_u32(ayahs_i, "lemmas.ayahs")?,
            });
        }
        Ok(out)
    }

    /// Executes a structured [`SearchQuery`] returning paginated [`SearchHit`]s.
    pub fn search(&self, query: &SearchQuery) -> BayaanResult<Vec<SearchHit>> {
        self.search_inner(query, None)
    }

    /// Cancellable variant of [`SearchDb::search`].
    pub fn search_cancellable(
        &self,
        query: &SearchQuery,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_inner(query, Some(cancel))
    }

    fn search_inner(
        &self,
        query: &SearchQuery,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        let input = if query.raw.trim().is_empty() {
            query.normalized.as_str()
        } else {
            query.raw.as_str()
        };
        match query.kind {
            SearchQueryKind::Text => {
                self.search_text_inner(input, query.limit, query.offset, cancel)
            }
            SearchQueryKind::Root => {
                self.search_root_inner(input, query.limit, query.offset, cancel)
            }
            SearchQueryKind::SurahRef => {
                let key = VerseKey::parse(input)?;
                let verse_index = key.to_verse_index()?;
                let mut hits = vec![SearchHit {
                    verse_key: key,
                    verse_index,
                    score: 1000,
                    matches: Vec::new(),
                    snippet: None,
                }];
                self.attach_snippets(&mut hits, cancel)?;
                Ok(paginate(hits, query.limit, query.offset))
            }
            SearchQueryKind::PageRef => Ok(Vec::new()),
        }
    }

    /// Full Quran search returning structured [`QuranSearchOutcome`] (`None` / `Text` / `Root`),
    /// matching `QuranSearchDataService.search(query)` 1:1 with cooperative cancellation.
    pub fn search_quran_outcome(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<QuranSearchOutcome> {
        check_cancelled(cancel)?;
        match self.parse_query(query) {
            ParsedQuranQuery::None => Ok(QuranSearchOutcome::None),
            ParsedQuranQuery::Root { letters, .. } => {
                let candidates = self.root_suggestions(&letters);
                let result = match candidates.first() {
                    Some(top) => Some(self.search_root_by_id_inner(top.id, None, cancel)?),
                    None => None,
                };
                Ok(QuranSearchOutcome::Root {
                    letters,
                    candidates,
                    result,
                })
            }
            ParsedQuranQuery::Text {
                tokens,
                root_letters,
            } => {
                let mut text_result = self.execute_tokens(&tokens, cancel)?;
                self.attach_snippets(&mut text_result.hits, cancel)?;
                let root_suggestions = root_letters
                    .as_deref()
                    .map(|l| self.root_suggestions(l))
                    .unwrap_or_default();
                Ok(QuranSearchOutcome::Text {
                    result: text_result,
                    root_suggestions,
                })
            }
        }
    }

    /// Full Arabic text, phrase, prefix, or auto-detected root search.
    pub fn search_text(&self, text: &str, limit: u32, offset: u32) -> BayaanResult<Vec<SearchHit>> {
        self.search_text_inner(text, limit, offset, None)
    }

    /// Cancellable variant of [`SearchDb::search_text`].
    pub fn search_text_cancellable(
        &self,
        text: &str,
        limit: u32,
        offset: u32,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_text_inner(text, limit, offset, Some(cancel))
    }

    fn search_text_inner(
        &self,
        text: &str,
        limit: u32,
        offset: u32,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        match self.parse_query(text) {
            ParsedQuranQuery::None => Ok(Vec::new()),
            ParsedQuranQuery::Root { letters, .. } => {
                self.search_root_inner(&letters, limit, offset, cancel)
            }
            ParsedQuranQuery::Text { tokens, .. } => {
                let res = self.execute_tokens(&tokens, cancel)?;
                let mut page = paginate(res.hits, limit, offset);
                self.attach_snippets(&mut page, cancel)?;
                Ok(page)
            }
        }
    }

    /// Explicit prefix search matching exact + `form > prefix AND form < prefix\u{FFFF} AND whole = 0`.
    pub fn search_prefix(&self, prefix: &str, limit: u32) -> BayaanResult<Vec<SearchHit>> {
        self.search_prefix_inner(prefix, limit, None)
    }

    /// Cancellable variant of [`SearchDb::search_prefix`].
    pub fn search_prefix_cancellable(
        &self,
        prefix: &str,
        limit: u32,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_prefix_inner(prefix, limit, Some(cancel))
    }

    fn search_prefix_inner(
        &self,
        prefix: &str,
        limit: u32,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        let folded = fold_quran_query_word(prefix);
        if folded.is_empty() {
            return Ok(Vec::new());
        }
        let exact_map = self.fetch_exact(std::slice::from_ref(&folded), cancel)?;
        let prefix_lists = self.fetch_prefix(&folded, PREFIX_FORM_LIMIT, cancel)?;
        let mut lists = Vec::new();
        if let Some(codes) = exact_map.get(&folded)
            && !codes.is_empty()
        {
            lists.push(PostingList { codes, exact: true });
        }
        for codes in &prefix_lists {
            if !codes.is_empty() {
                lists.push(PostingList {
                    codes,
                    exact: false,
                });
            }
        }
        let token_postings = [TokenPostings {
            lists,
            hamza: HamzaRule::Any,
        }];
        let hits = join_phrase(&token_postings, &self.one_word_verses, cancel)?;
        let mut page = paginate(hits, limit, 0);
        self.attach_snippets(&mut page, cancel)?;
        Ok(page)
    }

    /// Searches by Arabic root (accepts `"رحم"`, `"ر ح م"`, `"root:رحم"`, or `"جذر: رحم"`).
    pub fn search_root(
        &self,
        root_query: &str,
        limit: u32,
        offset: u32,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_root_inner(root_query, limit, offset, None)
    }

    /// Cancellable variant of [`SearchDb::search_root`].
    pub fn search_root_cancellable(
        &self,
        root_query: &str,
        limit: u32,
        offset: u32,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_root_inner(root_query, limit, offset, Some(cancel))
    }

    fn search_root_inner(
        &self,
        root_query: &str,
        limit: u32,
        offset: u32,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        let Some(details) = self.root_details_inner(root_query, cancel)? else {
            return Ok(Vec::new());
        };
        let mut page = paginate(details.hits, limit, offset);
        self.attach_snippets(&mut page, cancel)?;
        Ok(page)
    }

    /// Returns the top matching root, its lemmas, and all verse hits (in mushaf order).
    pub fn root_details(&self, root_query: &str) -> BayaanResult<Option<RootSearchHits>> {
        self.root_details_inner(root_query, None)
    }

    fn root_details_inner(
        &self,
        root_query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Option<RootSearchHits>> {
        check_cancelled(cancel)?;
        let pre = preprocess_input(root_query);
        let raw = strip_root_prefix(&pre).unwrap_or(&pre);
        let candidates = self.root_suggestions(raw);
        let Some(top) = candidates.into_iter().next() else {
            return Ok(None);
        };
        Ok(Some(self.search_root_by_id_inner(top.id, None, cancel)?))
    }

    /// Returns verse hits for a specific `root_id`, optionally filtered to one `lemma_id`.
    pub fn search_root_by_id(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
    ) -> BayaanResult<RootSearchHits> {
        self.search_root_by_id_inner(root_id, lemma_id, None)
    }

    /// Cancellable variant of [`SearchDb::search_root_by_id`].
    pub fn search_root_by_id_cancellable(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
        cancel: &AtomicBool,
    ) -> BayaanResult<RootSearchHits> {
        self.search_root_by_id_inner(root_id, lemma_id, Some(cancel))
    }

    fn search_root_by_id_inner(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<RootSearchHits> {
        check_cancelled(cancel)?;
        let root =
            self.roots_by_id
                .get(&root_id)
                .cloned()
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "root".to_owned(),
                    key: root_id.to_string(),
                })?;

        let mut lemmas = Vec::new();
        let mut all_codes = Vec::new();
        {
            let inner = lock_mutex(&self.inner, "quran-search")?;
            let mut stmt = inner
                .conn
                .prepare(
                    "SELECT id, lemma, words, ayahs, postings FROM lemmas WHERE root_id = ?1 ORDER BY words DESC, id",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([i64::from(root_id)], |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, Option<String>>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, String>(4)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                check_cancelled(cancel)?;
                let (id_i, lemma, words_i, ayahs_i, postings_str) = row.map_err(map_sqlite_err)?;
                let id = i64_to_u32(id_i, "lemmas.id")?;
                lemmas.push(QuranLemma {
                    id,
                    root_id,
                    lemma,
                    words: i64_to_u32(words_i, "lemmas.words")?,
                    ayahs: i64_to_u32(ayahs_i, "lemmas.ayahs")?,
                });
                if lemma_id.is_none() || lemma_id == Some(id) {
                    let decoded = decode_postings(&postings_str)?;
                    all_codes.extend(decoded);
                }
            }
        }

        let mut hits = hits_of_codes(&all_codes, cancel)?;
        self.attach_snippets(&mut hits, cancel)?;
        Ok(RootSearchHits { root, lemmas, hits })
    }

    fn execute_tokens(
        &self,
        tokens: &[QuranQueryToken],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<QuranTextSearchResult> {
        check_cancelled(cancel)?;
        let capped = &tokens[..tokens.len().min(QURAN_QUERY_MAX_TOKENS)];
        if capped.is_empty() {
            return Ok(build_text_result(QuranTextMatchKind::Phrase, Vec::new()));
        }

        let mut all_keys = Vec::new();
        let mut seen = HashSet::new();
        for tok in capped {
            for k in tok.all_keys() {
                if seen.insert(k.clone()) {
                    all_keys.push(k);
                }
            }
        }

        let exact_map = self.fetch_exact(&all_keys, cancel)?;

        let Some(last) = capped.last() else {
            return Ok(build_text_result(QuranTextMatchKind::Phrase, Vec::new()));
        };
        let mut prefix_map: HashMap<String, Vec<Vec<u32>>> = HashMap::new();
        if !last.opening && !last.ayah_end {
            for key in last.all_keys() {
                check_cancelled(cancel)?;
                if key.chars().count() >= PREFIX_MIN_CHARS && !prefix_map.contains_key(&key) {
                    let lists = self.fetch_prefix(&key, PREFIX_FORM_LIMIT, cancel)?;
                    prefix_map.insert(key, lists);
                }
            }
        }

        let build_lists = |k: usize, keys: &[String]| -> Vec<PostingList<'_>> {
            let mut lists = Vec::new();
            for key in keys {
                if let Some(codes) = exact_map.get(key)
                    && !codes.is_empty()
                {
                    lists.push(PostingList { codes, exact: true });
                }
                if k + 1 == capped.len()
                    && let Some(p_lists) = prefix_map.get(key)
                {
                    for codes in p_lists {
                        if !codes.is_empty() {
                            lists.push(PostingList {
                                codes,
                                exact: false,
                            });
                        }
                    }
                }
            }
            lists
        };

        let mut gated = Vec::with_capacity(capped.len());
        let mut every = Vec::with_capacity(capped.len());
        let mut left_out = false;

        for (k, tok) in capped.iter().enumerate() {
            let hamza = HamzaRule::for_token(tok);
            let all_tok_keys = tok.all_keys();
            let all_tp = TokenPostings {
                lists: build_lists(k, &all_tok_keys),
                hamza,
            };

            let mut as_typed = Vec::with_capacity(1 + tok.case_keys.len());
            if let Some(first) = tok.keys.first() {
                as_typed.push(first.clone());
            }
            as_typed.extend(tok.case_keys.iter().cloned());

            let is_word = as_typed.iter().any(|key| {
                exact_map
                    .get(key)
                    .is_some_and(|codes| codes.iter().any(|&c| hamza.allows(c)))
            });

            if is_word && tok.keys.len() > 1 {
                gated.push(TokenPostings {
                    lists: build_lists(k, &as_typed),
                    hamza,
                });
                left_out = true;
            } else {
                gated.push(TokenPostings {
                    lists: build_lists(k, &all_tok_keys),
                    hamza,
                });
            }
            every.push(all_tp);
        }

        let mut phrase_hits = join_phrase(&gated, &self.one_word_verses, cancel)?;
        if phrase_hits.is_empty() && capped.len() > 1 && left_out {
            let with_every = join_phrase(&every, &self.one_word_verses, cancel)?;
            if !with_every.is_empty() {
                phrase_hits = with_every;
            }
        }
        if !phrase_hits.is_empty() || capped.len() < 2 {
            return Ok(build_text_result(QuranTextMatchKind::Phrase, phrase_hits));
        }

        // Handle multiple pasted ayahs separated by verse numbers (`mostSpecific` parity)
        let mut ayahs: Vec<Vec<QuranQueryToken>> = Vec::new();
        for (idx, tok) in capped.iter().enumerate() {
            if idx == 0 || tok.ayah_start {
                ayahs.push(Vec::new());
            }
            if let Some(cur) = ayahs.last_mut() {
                cur.push(tok.clone());
            }
        }
        if ayahs.len() > 1 {
            let mut best: Option<QuranTextSearchResult> = None;
            for ayah_tokens in &ayahs {
                check_cancelled(cancel)?;
                let res = self.execute_tokens(ayah_tokens, cancel)?;
                let replace = match &best {
                    None => true,
                    Some(prev) => is_more_specific(&res, prev),
                };
                if replace {
                    best = Some(res);
                }
            }
            if let Some(best_res) = best {
                return Ok(best_res);
            }
        }

        // All-words proximity fallback
        let all_words = join_all_words(&gated, cancel)?;
        Ok(build_text_result(QuranTextMatchKind::AllWords, all_words))
    }

    fn fetch_exact(
        &self,
        forms: &[String],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<HashMap<String, Vec<u32>>> {
        check_cancelled(cancel)?;
        let mut inner = lock_mutex(&self.inner, "quran-search")?;
        let mut out = HashMap::new();
        let mut missing = Vec::new();

        for form in forms {
            if out.contains_key(form) {
                continue;
            }
            if let Some(cached) = inner.exact_cache.get(form) {
                if !cached.is_empty() {
                    out.insert(form.clone(), cached.clone());
                }
            } else {
                missing.push(form.clone());
            }
        }

        if !missing.is_empty() {
            check_cancelled(cancel)?;
            let placeholders = vec!["?"; missing.len()].join(", ");
            let sql = format!("SELECT form, postings FROM forms WHERE form IN ({placeholders})");
            let mut stmt = inner.conn.prepare(&sql).map_err(map_sqlite_err)?;
            let mut found = HashMap::new();
            let rows = stmt
                .query_map(params_from_iter(missing.iter()), |row| {
                    Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                check_cancelled(cancel)?;
                let (form, encoded) = row.map_err(map_sqlite_err)?;
                found.insert(form, encoded);
            }
            drop(stmt);

            for form in missing {
                check_cancelled(cancel)?;
                let codes = match found.get(&form) {
                    Some(encoded) => decode_postings(encoded)?,
                    None => Vec::new(),
                };
                if !codes.is_empty() {
                    out.insert(form.clone(), codes.clone());
                }
                inner.exact_cache.put(form, codes);
            }
        }

        Ok(out)
    }

    fn fetch_prefix(
        &self,
        prefix: &str,
        limit: usize,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<Vec<u32>>> {
        check_cancelled(cancel)?;
        let mut inner = lock_mutex(&self.inner, "quran-search")?;
        let cache_key = (prefix.to_owned(), limit);
        if let Some(cached) = inner.prefix_cache.get(&cache_key) {
            return Ok(cached.clone());
        }

        let upper = format!("{prefix}\u{FFFF}");
        let mut stmt = inner
            .conn
            .prepare(
                "SELECT postings FROM forms WHERE form > ?1 AND form < ?2 AND whole = 0 ORDER BY form LIMIT ?3",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map((prefix, upper.as_str(), limit as i64), |row| {
                row.get::<_, String>(0)
            })
            .map_err(map_sqlite_err)?;
        let mut lists = Vec::new();
        for (idx, row) in rows.enumerate() {
            if (idx & 0x3F) == 0 {
                check_cancelled(cancel)?;
            }
            let encoded = row.map_err(map_sqlite_err)?;
            lists.push(decode_postings(&encoded)?);
        }
        drop(stmt);

        inner.prefix_cache.put(cache_key, lists.clone());
        Ok(lists)
    }

    fn attach_snippets(
        &self,
        hits: &mut [SearchHit],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<()> {
        check_cancelled(cancel)?;
        if hits.is_empty() {
            return Ok(());
        }
        let mut inner = lock_mutex(&self.inner, "quran-search")?;
        if inner.verse_snippets.is_none() {
            let Some(words_conn) = inner.words_conn.take() else {
                return Ok(());
            };
            let mut verses = vec![String::new(); usize::from(TOTAL_VERSES)];
            let load_result: BayaanResult<()> = (|| {
                let mut stmt = words_conn
                    .prepare("SELECT surah, ayah, text FROM words ORDER BY id")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, i64>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, String>(2)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for (idx, row) in rows.enumerate() {
                    if (idx & 0x3FF) == 0 {
                        check_cancelled(cancel)?;
                    }
                    let (surah_i, ayah_i, word) = row.map_err(map_sqlite_err)?;
                    if word.starts_with('\u{06DD}') {
                        continue;
                    }
                    let (Ok(surah), Ok(ayah)) = (u16::try_from(surah_i), u16::try_from(ayah_i))
                    else {
                        continue;
                    };
                    let Ok(vk) = VerseKey::new(surah, ayah) else {
                        continue;
                    };
                    let Ok(v_idx) = vk.to_verse_index() else {
                        continue;
                    };
                    if let Some(slot) = verses.get_mut(usize::from(v_idx)) {
                        if !slot.is_empty() {
                            slot.push(' ');
                        }
                        slot.push_str(&word);
                    }
                }
                Ok(())
            })();
            match load_result {
                Ok(()) => {
                    inner.verse_snippets = Some(verses);
                }
                Err(e) => {
                    // Restore connection on cancellation/error so future calls can still load snippets.
                    inner.words_conn = Some(words_conn);
                    return Err(e);
                }
            }
        }

        if let Some(snippets) = &inner.verse_snippets {
            for hit in hits {
                if let Some(text) = snippets.get(usize::from(hit.verse_index))
                    && !text.is_empty()
                {
                    hit.snippet = Some(text.clone());
                }
            }
        }
        Ok(())
    }
}

fn paginate(hits: Vec<SearchHit>, limit: u32, offset: u32) -> Vec<SearchHit> {
    let start = offset as usize;
    if start >= hits.len() {
        return Vec::new();
    }
    if limit == 0 {
        return hits.into_iter().skip(start).collect();
    }
    hits.into_iter().skip(start).take(limit as usize).collect()
}

// ═══════════════════════════════════════════════════════════════════════════
// Fuzzy Catalog Search Engine (`createSearchIndex.ts` & `catalog.ts` parity)
// ═══════════════════════════════════════════════════════════════════════════

/// Score tier constants matching `utils/search/createSearchIndex.ts` `TIER`.
pub const CATALOG_TIER_EXACT: f64 = 100.0;
pub const CATALOG_TIER_PREFIX: f64 = 90.0;
pub const CATALOG_TIER_WORD_PREFIX: f64 = 80.0;
pub const CATALOG_TIER_SUBSTRING: f64 = 60.0;
pub const CATALOG_TIER_COMPACT: f64 = 55.0;
pub const CATALOG_TIER_SKELETON: f64 = 45.0;
pub const CATALOG_TIER_FUZZY: f64 = 30.0;

/// Maximum input characters considered by catalog search (`MAX_QUERY_LENGTH`).
pub const CATALOG_MAX_QUERY_LENGTH: usize = 100;

const ARTICLE_SPELLING_COST: f64 = 2.0;

/// Surah words ignored anywhere in a Surah search query (`utils/search/catalog.ts` `SURAH_WORDS`).
pub const CATALOG_SURAH_WORDS: &[&str] = &[
    "surah", "surat", "sura", "soorah", "chapter", "سوره", "سورت",
];

/// Link words dropped directly after a surah word when another word follows (`SURAH_LINK_WORDS`).
pub const CATALOG_SURAH_LINK_WORDS: &[&str] = &["e", "no", "number", "رقم"];

/// Reciter title / patronymic filler words (`utils/search/catalog.ts` `RECITER_FILLER_WORDS`).
pub const CATALOG_RECITER_FILLER_WORDS: &[&str] = &[
    "sheikh",
    "shaikh",
    "shaykh",
    "sheik",
    "shaik",
    "shiekh",
    "qari",
    "qaari",
    "imam",
    "bin",
    "ibn",
    "الشيخ",
    "شيخ",
    "القاري",
    "قاري",
    "الامام",
    "امام",
    "بن",
];

/// Featured reciters receiving `+1.0` search boost (`data/featuredReciters.ts` `FEATURED_RECITER_NAMES`).
pub const CATALOG_FEATURED_RECITER_NAMES: &[&str] = &[
    "Albaraa Basfar",
    "Mishary Alafasi",
    "Abdulbasit Abdulsamad",
    "Mahmoud Khalil Al-Hussary",
    "Mohammed Siddiq Al-Minshawi",
    "Abdulrahman Alsudaes",
    "Saud Al-Shuraim",
    "Mohammed Ayyub",
    "Mohammed Jibreel",
    "Maher Al Meaqly",
    "Hazem Hassan",
    "Ahmad Deban",
    "Mohammed Hamed",
    "Ahmad Talib bin Humaid",
    "Idrees Abkr",
    "Abdullah Al-Johany",
    "Ahmad Al-Ajmy",
    "Saad Al-Ghamdi",
    "Mahmoud Ali Albanna",
    "Yasser Al-Dosari",
    "Ayyub Asif",
    "Haitham Aldukhain",
];

/// Alternate Surah names indexed at weight `0.9` (`data/searchAliases.ts` `SURAH_ALIASES`).
pub fn surah_aliases(surah_id: u16) -> &'static [&'static str] {
    match surah_id {
        1 => &[
            "Al-Hamd",
            "Umm al-Kitab",
            "The Opening",
            "الحمد",
            "أم الكتاب",
        ],
        9 => &["Bara'ah", "براءة"],
        17 => &["Bani Isra'il", "بني إسرائيل"],
        21 => &["Al-Ambiya"],
        36 => &["Yaseen", "Yasin", "Ya Seen"],
        40 => &["Al-Mu'min", "المؤمن"],
        41 => &["Ha-Mim Sajdah", "حم السجدة"],
        45 => &["Al-Jasiya"],
        47 => &["Al-Qital", "القتال"],
        51 => &["Az-Zariyat"],
        56 => &["Al-Waqiya"],
        67 => &["Tabarak", "تبارك"],
        74 => &["Al-Mudassir", "Al-Muddassir"],
        76 => &["Ad-Dahr", "الدهر"],
        78 => &["Amma", "عم"],
        93 => &["Ad-Dhuha", "Az-Zuha"],
        94 => &["Alam Nashrah", "Al-Inshirah", "الانشراح"],
        96 => &["Iqra", "اقرأ"],
        102 => &["At-Takasur"],
        108 => &["Al-Kausar", "Al-Kawsar"],
        111 => &["Al-Lahab", "Tabbat", "اللهب", "تبت"],
        112 => &["At-Tawhid", "التوحيد"],
        _ => &[],
    }
}

/// Alternate Surah spellings indexed at full weight `1.0` (`data/searchAliases.ts` `SURAH_NAME_SPELLINGS`).
pub fn surah_name_spellings(surah_id: u16) -> &'static [&'static str] {
    match surah_id {
        36 => &["ياسين"],
        _ => &[],
    }
}

/// Maps a raw API rewayah name (or alias) to its short display label matching
/// `services/rewayah/RewayahIdentity.ts` `getDisplayLabelFromName` (English short labels).
pub fn rewayah_display_label(raw_name: &str) -> &str {
    match raw_name {
        "Warsh A'n Nafi'"
        | "Warsh A'n Nafi' Men Tariq Alazraq"
        | "Warsh A'n Nafi' Men Tariq Abi Baker Alasbahani" => "Warsh",
        "Qalon A'n Nafi'" | "Qalon A'n Nafi' Men Tariq Abi Nasheet" => "Qalun",
        "Albizi A'n Ibn Katheer" | "Albizi and Qunbol A'n Ibn Katheer" => "Al-Bazzi",
        "Qunbol A'n Ibn Katheer" => "Qunbul",
        "Aldori A'n Abi Amr" => "Al-Duri (Abu Amr)",
        "Assosi A'n Abi Amr" => "Al-Susi",
        "Ibn Thakwan A'n Ibn Amer" => "Ibn Dhakwan",
        "Hesham A'n Ibn Amer" => "Hisham",
        "Hafs A'n Assem" => "Hafs",
        "Shu'bah A'n Assem" => "Shu'bah",
        "Khalaf A'n Hamzah" => "Khalaf (Hamzah)",
        "Khallad A'n Hamzah" => "Khallad",
        "AlDorai A'n Al-Kisa'ai" => "Al-Duri (al-Kisa'i)",
        "Abu Al-Harith A'n Al-Kisa'i" => "Abu al-Harith",
        "Ibn Jammaz A'n Abi Ja'far" => "Ibn Jammaz",
        "Ibn Wardan A'n Abi Ja'far" => "Ibn Wardan",
        "Rawh A'n Ya'qub" => "Rawh",
        "Ruwais A'n Ya'qub" => "Ruwais",
        "Idris A'n Khalaf Al-Bazzar" => "Idris",
        "Ishaq A'n Khalaf Al-Bazzar" => "Ishaq",
        // Combined field recording ("Rowis and Rawh A'n Yakoob Al Hadrami") or unknown: pass through.
        other => other,
    }
}

/// Arabic counterpart of [`rewayah_display_label`] (`content:rewayah.short` in the `ar` locale),
/// or `None` for combined and unknown rewayat, whose raw name is their only label.
fn rewayah_display_label_ar(raw_name: &str) -> Option<&'static str> {
    Some(match rewayah_display_label(raw_name) {
        "Hafs" => "حفص",
        "Shu'bah" => "شعبة",
        "Al-Bazzi" => "البزي",
        "Qunbul" => "قنبل",
        "Warsh" => "ورش",
        "Qalun" => "قالون",
        "Al-Duri (Abu Amr)" => "الدوري (أبو عمرو)",
        "Al-Susi" => "السوسي",
        "Hisham" => "هشام",
        "Ibn Dhakwan" => "ابن ذكوان",
        "Khalaf (Hamzah)" => "خلف (حمزة)",
        "Khallad" => "خلاد",
        "Al-Duri (al-Kisa'i)" => "الدوري (الكسائي)",
        "Abu al-Harith" => "أبو الحارث",
        "Ibn Jammaz" => "ابن جماز",
        "Ibn Wardan" => "ابن وردان",
        "Rawh" => "روح",
        "Ruwais" => "رويس",
        "Idris" => "إدريس",
        "Ishaq" => "إسحاق",
        _ => return None,
    })
}

/// Weighted field input for building a [`CatalogSearchIndex`].
#[derive(Debug, Clone)]
pub struct CatalogFieldSpec {
    pub texts: Vec<String>,
    pub weight: f64,
    pub article_spellings: bool,
}

/// Options for [`CatalogSearchIndex::search`].
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct CatalogSearchOptions {
    pub allow_one_missing_word: bool,
}

/// Ranked catalog search hit (`item` + relevance `score`).
#[derive(Debug, Clone, PartialEq)]
pub struct CatalogSearchHit<T> {
    pub item: T,
    pub score: f64,
}

#[derive(Debug, Clone)]
struct PreparedField {
    key: String,
    compact: String,
    tokens: Vec<String>,
    folded_tokens: Vec<String>,
    token_skeletons: Vec<String>,
    skeleton_suffixes: Vec<String>,
    raw_suffixes: Vec<String>,
    weight: f64,
    after_article: Option<Box<PreparedField>>,
}

#[derive(Debug, Clone)]
struct PreparedItem<T> {
    item: T,
    index: usize,
    fields: Vec<PreparedField>,
    boost: f64,
}

#[derive(Debug, Clone)]
struct PreparedCatalogQuery {
    key: String,
    tokens: Vec<String>,
    compact: String,
    skeleton: String,
    raw: String,
}

#[inline]
fn is_catalog_article(token: &str) -> bool {
    CATALOG_ARTICLES.contains(&token)
}

#[inline]
fn is_definite_article(token: &str) -> bool {
    CATALOG_DEFINITE_ARTICLES.contains(&token)
}

/// Matches `/^a([tdrzsn])\1[a-z]{3,}$/` (e.g. `"arrifai"`, `"assadan"`, not `"assem"`).
fn is_glued_article(token: &str) -> bool {
    let bytes = token.as_bytes();
    bytes.len() >= 6
        && bytes[0] == b'a'
        && matches!(bytes[1], b't' | b'd' | b'r' | b'z' | b's' | b'n')
        && bytes[2] == bytes[1]
        && bytes[3..].iter().all(u8::is_ascii_lowercase)
}

fn prepare_catalog_field(text: &str, weight: f64, article_spellings: bool) -> PreparedField {
    let key = catalog_to_search_key(text);
    let base_tokens = tokenize_search_key(&key);
    let content: Vec<String> = base_tokens
        .iter()
        .filter(|t| !is_catalog_article(t))
        .map(|t| strip_latin_article(t).to_owned())
        .collect();
    let skeleton: Vec<String> = content.iter().map(|t| latin_skeleton(t)).collect();

    let mut tokens = Vec::with_capacity(base_tokens.len() * 2);
    for token in &base_tokens {
        if is_glued_article(token) {
            tokens.push(token.clone());
            tokens.push(token[2..].to_owned());
        } else {
            let bare = strip_arabic_article(token);
            tokens.push(token.clone());
            if bare != token {
                tokens.push(bare.to_owned());
            }
        }
    }

    let after_article = if article_spellings {
        let mut after = Vec::new();
        for (i, token) in base_tokens.iter().enumerate() {
            if is_glued_article(token) {
                after.push(token[2..].to_owned());
            } else if is_definite_article(token)
                && let Some(next) = base_tokens.get(i + 1)
            {
                after.push(next.clone());
            }
        }
        if after.is_empty() {
            None
        } else {
            Some(Box::new(prepare_catalog_field(
                &after.join(" "),
                weight,
                false,
            )))
        }
    } else {
        None
    };

    let folded_tokens: Vec<String> = tokens.iter().map(|t| fold_long_vowels(t)).collect();
    let token_skeletons: Vec<String> = tokens
        .iter()
        .map(|t| {
            if is_catalog_article(t) {
                String::new()
            } else {
                latin_skeleton(t)
            }
        })
        .collect();
    let skeleton_suffixes: Vec<String> = (0..skeleton.len())
        .map(|i| skeleton[i..].concat())
        .collect();
    let raw_suffixes: Vec<String> = (0..content.len()).map(|i| content[i..].concat()).collect();

    PreparedField {
        key,
        compact: base_tokens.concat(),
        tokens,
        folded_tokens,
        token_skeletons,
        skeleton_suffixes,
        raw_suffixes,
        weight,
        after_article,
    }
}

fn prepare_catalog_query(query: &str) -> PreparedCatalogQuery {
    let capped: String = query.chars().take(CATALOG_MAX_QUERY_LENGTH).collect();
    let key = catalog_to_search_key(&capped);
    let tokens = tokenize_search_key(&key);
    let content: Vec<String> = tokens
        .iter()
        .filter(|t| !is_catalog_article(t))
        .map(|t| strip_latin_article(t).to_owned())
        .collect();
    let skeleton: String = content.iter().map(|t| latin_skeleton(t)).collect();
    let raw = content.concat();
    let compact = tokens.concat();
    PreparedCatalogQuery {
        key,
        tokens,
        compact,
        skeleton,
        raw,
    }
}

fn prefix_distance(query: &str, text: &str) -> usize {
    let q_len = query.chars().count();
    let t_chars: Vec<char> = text.chars().collect();
    let mut best = usize::MAX;
    let lo = q_len.saturating_sub(1).max(1);
    let hi = q_len + 2;
    for length in lo..=hi {
        if length > t_chars.len() {
            continue;
        }
        let prefix: String = t_chars[..length].iter().collect();
        best = best.min(damerau_levenshtein(query, &prefix, 5));
    }
    if best == usize::MAX {
        damerau_levenshtein(query, text, 5)
    } else {
        best
    }
}

#[inline]
fn skeleton_tier(distance: usize, max_distance: f64) -> f64 {
    if (distance as f64) > max_distance {
        return 0.0;
    }
    CATALOG_TIER_SKELETON - (10.0_f64).min(2.0 * (distance as f64))
}

fn score_whole_field(field: &PreparedField, query: &PreparedCatalogQuery) -> f64 {
    if field.key.is_empty() {
        return 0.0;
    }
    if field.key == query.key {
        return CATALOG_TIER_EXACT;
    }
    if field.key.starts_with(&query.key) {
        return CATALOG_TIER_PREFIX;
    }
    if query.compact.chars().count() < 3 {
        return 0.0;
    }
    if field.key.contains(&query.key) {
        return CATALOG_TIER_SUBSTRING;
    }
    if field.compact.contains(&query.compact) {
        return CATALOG_TIER_COMPACT;
    }
    if query.skeleton.chars().count() < 3 {
        return 0.0;
    }
    let mut best = 0.0_f64;
    let max_dist = (query.raw.chars().count() as f64) / 3.0;
    for (i, suffix) in field.skeleton_suffixes.iter().enumerate() {
        if !suffix.starts_with(&query.skeleton) {
            continue;
        }
        let distance = prefix_distance(&query.raw, &field.raw_suffixes[i]);
        best = best.max(skeleton_tier(distance, max_dist));
    }
    best
}

fn score_catalog_token(
    fields: &[PreparedField],
    token: &str,
    is_last: bool,
    allow_typos: bool,
) -> f64 {
    let token_skeleton = latin_skeleton(token);
    let latin_bare = strip_latin_article(token);
    let bare = strip_arabic_article(latin_bare);
    let bare_chars: Vec<char> = bare.chars().collect();
    let max_edits = max_edits_for(bare_chars.len());
    let folded = fold_long_vowels(token);
    let is_folded = folded != token;
    let token_char_len = token.chars().count();
    let skel_char_len = token_skeleton.chars().count();
    let folded_char_len = folded.chars().count();
    let latin_bare_half = (latin_bare.chars().count() as f64) / 2.0;

    let mut best = 0.0_f64;
    for field in fields {
        for (t, field_token) in field.tokens.iter().enumerate() {
            let mut tier = 0.0_f64;
            if field_token == token {
                tier = CATALOG_TIER_EXACT;
            } else if field_token.starts_with(token) {
                tier = CATALOG_TIER_WORD_PREFIX;
            } else if token_char_len >= 3
                && skel_char_len >= 3
                && field.token_skeletons[t].starts_with(&token_skeleton)
            {
                let distance = prefix_distance(latin_bare, strip_latin_article(field_token));
                tier = skeleton_tier(distance, latin_bare_half);
            }

            if is_folded {
                let folded_field = &field.folded_tokens[t];
                if folded_field == &folded {
                    tier = tier.max(CATALOG_TIER_EXACT - 5.0);
                } else if folded_char_len >= 3 && folded_field.starts_with(&folded) {
                    tier = tier.max(CATALOG_TIER_WORD_PREFIX - 5.0);
                }
            }

            if tier == 0.0 && allow_typos && max_edits > 0 {
                let field_bare = strip_arabic_article(strip_latin_article(field_token));
                let field_bare_chars: Vec<char> = field_bare.chars().collect();
                let leading_matches = bare_chars.first() == field_bare_chars.first()
                    || (bare_chars.get(1).is_some()
                        && bare_chars.get(1) == field_bare_chars.get(1));
                if leading_matches {
                    let target = if is_last && field_bare_chars.len() > bare_chars.len() {
                        field_bare_chars[..bare_chars.len()]
                            .iter()
                            .collect::<String>()
                    } else {
                        field_bare.to_owned()
                    };
                    let distance = damerau_levenshtein(bare, &target, max_edits);
                    if distance <= max_edits {
                        tier = CATALOG_TIER_FUZZY - 5.0 * (distance as f64);
                    }
                }
            }

            best = best.max(tier * field.weight);
        }
    }
    best
}

fn article_spelling(
    fields: &[PreparedField],
    tokens: &[String],
    i: usize,
    allow_typos: bool,
) -> f64 {
    let last = tokens.len().saturating_sub(1);
    if i >= last || !is_definite_article(&tokens[i]) {
        return 0.0;
    }
    let mut best = 0.0_f64;
    for field in fields {
        if let Some(ref after) = field.after_article
            && score_catalog_token(
                std::slice::from_ref(after.as_ref()),
                &tokens[i + 1],
                i + 1 == last,
                allow_typos,
            ) > 0.0
        {
            best = best.max((CATALOG_TIER_EXACT - 5.0) * field.weight);
        }
    }
    best
}

struct WordScoreCache<'a> {
    fields: &'a [PreparedField],
    allow_typos: bool,
    cache: HashMap<(String, bool), f64>,
}

impl<'a> WordScoreCache<'a> {
    fn new(fields: &'a [PreparedField], allow_typos: bool) -> Self {
        Self {
            fields,
            allow_typos,
            cache: HashMap::new(),
        }
    }

    fn score(&mut self, token: &str, is_last: bool) -> f64 {
        let key = (token.to_owned(), is_last);
        if let Some(&cached) = self.cache.get(&key) {
            return cached;
        }
        let s = score_catalog_token(self.fields, token, is_last, self.allow_typos);
        self.cache.insert(key, s);
        s
    }
}

/// Generic fuzzy search index mirroring `utils/search/createSearchIndex.ts` verbatim,
/// with cooperative `AtomicBool` cancellation on every item & fallback pass.
#[derive(Debug, Clone)]
pub struct CatalogSearchIndex<T> {
    prepared: Vec<PreparedItem<T>>,
    keyboard_fallback: bool,
    filler_words: HashSet<String>,
}

impl<T: Clone> CatalogSearchIndex<T> {
    /// Builds an index over `items`, extracting weighted fields and optional score boost per item.
    pub fn new<F, B>(
        items: Vec<T>,
        extract_fields: F,
        boost_fn: B,
        keyboard_fallback: bool,
        filler_words: &[&str],
    ) -> Self
    where
        F: Fn(&T) -> Vec<CatalogFieldSpec>,
        B: Fn(&T) -> f64,
    {
        let prepared = items
            .into_iter()
            .enumerate()
            .map(|(index, item)| {
                let boost = boost_fn(&item);
                let mut fields = Vec::new();
                for spec in extract_fields(&item) {
                    for text in spec.texts {
                        if !text.is_empty() {
                            fields.push(prepare_catalog_field(
                                &text,
                                spec.weight,
                                spec.article_spellings,
                            ));
                        }
                    }
                }
                PreparedItem {
                    item,
                    index,
                    fields,
                    boost,
                }
            })
            .collect();
        let filler_words = filler_words.iter().map(|&s| s.to_owned()).collect();
        Self {
            prepared,
            keyboard_fallback,
            filler_words,
        }
    }

    fn without_fillers(&self, query: &PreparedCatalogQuery) -> Option<PreparedCatalogQuery> {
        if self.filler_words.is_empty() {
            return None;
        }
        let kept: Vec<&str> = query
            .tokens
            .iter()
            .map(String::as_str)
            .filter(|t| !self.filler_words.contains(*t))
            .collect();
        if kept.is_empty() || kept.len() == query.tokens.len() {
            return None;
        }
        if kept
            .iter()
            .all(|t| is_catalog_article(&fold_long_vowels(t)))
        {
            return None;
        }
        Some(prepare_catalog_query(&kept.join(" ")))
    }

    fn score_entry(
        entry: &PreparedItem<T>,
        query: &PreparedCatalogQuery,
        scorer: &mut WordScoreCache<'_>,
    ) -> f64 {
        let mut score = 0.0_f64;
        for field in &entry.fields {
            score = score.max(score_whole_field(field, query) * field.weight);
        }
        let last = query.tokens.len().saturating_sub(1);
        let mut plain = f64::INFINITY;
        let mut spelled = f64::INFINITY;
        for (i, token) in query.tokens.iter().enumerate() {
            if spelled <= 0.0 {
                break;
            }
            let word = scorer.score(token, i == last);
            plain = plain.min(word);
            let art = article_spelling(&entry.fields, &query.tokens, i, true);
            spelled = spelled.min(word.max(art));
        }
        score.max(plain).max(spelled - ARTICLE_SPELLING_COST)
    }

    fn score_with_one_missing(
        entry: &PreparedItem<T>,
        query: &PreparedCatalogQuery,
        scorer: &mut WordScoreCache<'_>,
    ) -> f64 {
        if query.tokens.len() < 2 {
            return 0.0;
        }
        let last = query.tokens.len() - 1;
        let mut scores = Vec::with_capacity(query.tokens.len());
        for (i, token) in query.tokens.iter().enumerate() {
            let w = scorer.score(token, i == last);
            let a = article_spelling(&entry.fields, &query.tokens, i, false);
            scores.push(w.max(a));
        }
        let mut matched_count = 0usize;
        let mut matched_chars = 0usize;
        let mut min_positive = f64::INFINITY;
        let mut anchored = false;
        for (i, token) in query.tokens.iter().enumerate() {
            let s = scores[i];
            if s > 0.0 {
                matched_count += 1;
                matched_chars += token.chars().count();
                min_positive = min_positive.min(s);
                if !is_catalog_article(&fold_long_vowels(token)) && s >= CATALOG_TIER_SKELETON - 2.0
                {
                    anchored = true;
                }
            }
        }
        if matched_count != query.tokens.len() - 1 || matched_chars < 3 || !anchored {
            return 0.0;
        }
        min_positive / 2.0
    }

    fn run(
        &self,
        query: &PreparedCatalogQuery,
        limit: Option<usize>,
        one_missing: bool,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<T>>> {
        check_cancelled(cancel)?;
        if query.key.is_empty() {
            return Ok(Vec::new());
        }
        let bare = self.without_fillers(query);
        let mut hits: Vec<(usize, CatalogSearchHit<T>)> = Vec::new();
        for (idx, entry) in self.prepared.iter().enumerate() {
            if (idx & 0x1F) == 0 {
                check_cancelled(cancel)?;
            }
            let mut scorer = WordScoreCache::new(&entry.fields, !one_missing);
            let mut score = if one_missing {
                Self::score_with_one_missing(entry, query, &mut scorer)
            } else {
                Self::score_entry(entry, query, &mut scorer)
            };
            if let Some(ref bare_q) = bare {
                let bare_score = if one_missing {
                    Self::score_with_one_missing(entry, bare_q, &mut scorer)
                } else {
                    Self::score_entry(entry, bare_q, &mut scorer)
                };
                score = score.max(bare_score - 2.0);
            }
            if score > 0.0 {
                hits.push((
                    entry.index,
                    CatalogSearchHit {
                        item: entry.item.clone(),
                        score: score + entry.boost,
                    },
                ));
            }
        }
        hits.sort_by(|(idx_a, a), (idx_b, b)| {
            b.score.total_cmp(&a.score).then_with(|| idx_a.cmp(idx_b))
        });
        let iter = hits.into_iter().map(|(_, hit)| hit);
        Ok(match limit {
            Some(max) => iter.take(max).collect(),
            None => iter.collect(),
        })
    }

    /// Searches the index with optional `limit`, `options`, and cooperative cancellation.
    pub fn search(
        &self,
        query: &str,
        limit: Option<usize>,
        options: CatalogSearchOptions,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<T>>> {
        check_cancelled(cancel)?;
        if options.allow_one_missing_word {
            return self.run(&prepare_catalog_query(query), limit, true, cancel);
        }
        let hits = self.run(&prepare_catalog_query(query), limit, false, cancel)?;
        if !hits.is_empty() || !self.keyboard_fallback {
            return Ok(hits);
        }
        check_cancelled(cancel)?;
        if let Some(swapped) = swap_keyboard_layout(query) {
            return self.run(&prepare_catalog_query(&swapped), limit, false, cancel);
        }
        Ok(hits)
    }
}

fn is_ascii_digits(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
}

fn strip_surah_words(key: &str) -> String {
    let tokens = tokenize_search_key(key);
    let mut kept = Vec::with_capacity(tokens.len());
    for (i, token) in tokens.iter().enumerate() {
        let is_surah_word = CATALOG_SURAH_WORDS.contains(&token.as_str());
        let is_link_after_surah = CATALOG_SURAH_LINK_WORDS.contains(&token.as_str())
            && i > 0
            && CATALOG_SURAH_WORDS.contains(&tokens[i - 1].as_str())
            && i + 1 < tokens.len();
        if !is_surah_word && !is_link_after_surah {
            kept.push(token.as_str());
        }
    }
    if kept.is_empty() {
        key.to_owned()
    } else {
        kept.join(" ")
    }
}

/// Surah fuzzy search index matching `utils/search/catalog.ts` `createSurahSearch` verbatim.
#[derive(Debug, Clone)]
pub struct SurahSearchIndex {
    surah_ids: Vec<u16>,
    index: CatalogSearchIndex<u16>,
}

impl SurahSearchIndex {
    /// Builds the canonical 114-surah search index.
    pub fn default_catalog() -> Self {
        let ids: Vec<u16> = SURAH_ENTRIES.iter().map(|s| s.id).collect();
        Self::for_surah_ids(&ids)
    }

    /// Builds a surah search index restricted to `surah_ids` (in caller order).
    pub fn for_surah_ids(surah_ids: &[u16]) -> Self {
        let valid_ids: Vec<u16> = surah_ids
            .iter()
            .copied()
            .filter(|&id| (1..=114).contains(&id))
            .collect();
        let index = CatalogSearchIndex::new(
            valid_ids.clone(),
            |&id| {
                let Some(entry) = SURAH_ENTRIES.get(usize::from(id - 1)) else {
                    return Vec::new();
                };
                vec![
                    CatalogFieldSpec {
                        texts: vec![entry.name.to_owned()],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: vec![entry.name_arabic.to_owned()],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: vec![entry.translated_name_english.to_owned()],
                        weight: 0.8,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: surah_aliases(id).iter().map(|&s| s.to_owned()).collect(),
                        weight: 0.9,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: surah_name_spellings(id)
                            .iter()
                            .map(|&s| s.to_owned())
                            .collect(),
                        weight: 1.0,
                        article_spellings: true,
                    },
                ]
            },
            |_| 0.0,
            true,
            &[],
        );
        Self {
            surah_ids: valid_ids,
            index,
        }
    }

    /// Searches surahs matching `query`, returning scored 1-based surah IDs.
    pub fn search(
        &self,
        query: &str,
        limit: Option<usize>,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<u16>>> {
        check_cancelled(cancel)?;
        let key = catalog_to_search_key(query);
        let unprefixed = strip_surah_words(&key);
        if is_ascii_digits(&unprefixed) {
            if let Ok(num) = unprefixed.parse::<u16>()
                && self.surah_ids.contains(&num)
            {
                return Ok(vec![CatalogSearchHit {
                    item: num,
                    score: CATALOG_TIER_EXACT,
                }]);
            }
            return Ok(Vec::new());
        }
        let tokens = tokenize_search_key(&unprefixed);
        let numbers: HashSet<u16> = tokens
            .iter()
            .filter(|t| is_ascii_digits(t))
            .filter_map(|t| t.parse::<u16>().ok())
            .collect();

        if numbers.is_empty() && unprefixed == key {
            return self
                .index
                .search(query, limit, CatalogSearchOptions::default(), cancel);
        }

        let text = tokens
            .iter()
            .filter(|t| !is_ascii_digits(t))
            .map(String::as_str)
            .collect::<Vec<_>>()
            .join(" ");
        let hits = self
            .index
            .search(&text, None, CatalogSearchOptions::default(), cancel)?;
        let numbered: Vec<CatalogSearchHit<u16>> = hits
            .iter()
            .filter(|h| numbers.contains(&h.item))
            .cloned()
            .collect();
        let chosen = if numbered.is_empty() { hits } else { numbered };
        Ok(match limit {
            Some(max) => chosen.into_iter().take(max).collect(),
            None => chosen,
        })
    }
}

/// One rewayah entry attached to a [`ReciterSearchDoc`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterSearchRewayah {
    /// Raw API rewayah name (e.g. `"Hafs A'n Assem"`).
    pub raw_name: String,
    /// Raw API style string (e.g. `"murattal"`, `"mojawwad"`, `"molim"`).
    pub style: String,
}

/// Reciter document fed into [`ReciterSearchIndex`] and [`UnifiedCatalogSearch`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterSearchDoc {
    pub id: String,
    pub name: String,
    pub name_arabic: Option<String>,
    pub rewayat: Vec<ReciterSearchRewayah>,
}

/// Reciter fuzzy search index matching `utils/search/catalog.ts` `createReciterSearch` & `rankReciters`.
#[derive(Debug, Clone)]
pub struct ReciterSearchIndex {
    index: CatalogSearchIndex<String>,
}

impl ReciterSearchIndex {
    /// Builds a reciter search index over `docs`.
    pub fn new(docs: &[ReciterSearchDoc]) -> Self {
        let featured: HashSet<&str> = CATALOG_FEATURED_RECITER_NAMES.iter().copied().collect();
        let doc_map: HashMap<&str, &ReciterSearchDoc> =
            docs.iter().map(|d| (d.id.as_str(), d)).collect();
        let ids: Vec<String> = docs.iter().map(|d| d.id.clone()).collect();

        let index = CatalogSearchIndex::new(
            ids,
            |id| {
                let Some(doc) = doc_map.get(id.as_str()) else {
                    return Vec::new();
                };
                let ar_display = doc
                    .name_arabic
                    .as_deref()
                    .filter(|s| !s.is_empty())
                    .unwrap_or(doc.name.as_str())
                    .to_owned();
                let raw_names: Vec<String> =
                    doc.rewayat.iter().map(|r| r.raw_name.clone()).collect();
                let display_labels: Vec<String> = doc
                    .rewayat
                    .iter()
                    .map(|r| rewayah_display_label(&r.raw_name).to_owned())
                    .collect();
                // RN indexes the label in the app language. Both are indexed here, so the index
                // needs no language and an Arabic screen finds the label it shows.
                let display_labels_ar: Vec<String> = doc
                    .rewayat
                    .iter()
                    .filter_map(|r| rewayah_display_label_ar(&r.raw_name))
                    .map(str::to_owned)
                    .collect();
                let styles: Vec<String> = doc.rewayat.iter().map(|r| r.style.clone()).collect();
                vec![
                    CatalogFieldSpec {
                        texts: vec![doc.name.clone()],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: vec![ar_display],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: raw_names,
                        weight: 0.6,
                        article_spellings: false,
                    },
                    CatalogFieldSpec {
                        texts: display_labels,
                        weight: 0.6,
                        article_spellings: false,
                    },
                    CatalogFieldSpec {
                        texts: display_labels_ar,
                        weight: 0.6,
                        article_spellings: false,
                    },
                    CatalogFieldSpec {
                        texts: styles,
                        weight: 0.4,
                        article_spellings: true,
                    },
                ]
            },
            |id| {
                doc_map
                    .get(id.as_str())
                    .filter(|doc| featured.contains(doc.name.as_str()))
                    .map_or(0.0, |_| 1.0)
            },
            true,
            CATALOG_RECITER_FILLER_WORDS,
        );
        Self { index }
    }

    /// Direct `createReciterSearch().search(query, limit, options)` parity.
    pub fn search(
        &self,
        query: &str,
        limit: Option<usize>,
        options: CatalogSearchOptions,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<String>>> {
        self.index.search(query, limit, options, cancel)
    }

    /// Full `rankReciters(query)` parity: runs normal search and falls back to
    /// `allow_one_missing_word` when 0 hits are returned.
    pub fn rank(
        &self,
        query: &str,
        limit: Option<usize>,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<String>>> {
        let hits = self
            .index
            .search(query, limit, CatalogSearchOptions::default(), cancel)?;
        if !hits.is_empty() {
            return Ok(hits);
        }
        self.index.search(
            query,
            limit,
            CatalogSearchOptions {
                allow_one_missing_word: true,
            },
            cancel,
        )
    }
}

/// Ranks plain `names` for `query` with the catalog matcher (Arabic folding, accents, typos,
/// wrong keyboard layout) and returns the indices of the matching names, best first. Same as the
/// custom-reciter index in `components/sheets/OrganizeRecitationSheet.tsx`.
pub fn rank_names(
    names: &[String],
    query: &str,
    limit: Option<usize>,
    cancel: Option<&AtomicBool>,
) -> BayaanResult<Vec<usize>> {
    let index = CatalogSearchIndex::new(
        (0..names.len()).collect(),
        |&i: &usize| {
            vec![CatalogFieldSpec {
                texts: names.get(i).cloned().into_iter().collect(),
                weight: 1.0,
                article_spellings: true,
            }]
        },
        |_| 0.0,
        true,
        &[],
    );
    let hits = index.search(query, limit, CatalogSearchOptions::default(), cancel)?;
    Ok(hits.into_iter().map(|hit| hit.item).collect())
}

/// Merged Home / Universal Search catalog hit (`utils/search/catalog.ts` `CatalogSearchResult`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum UnifiedCatalogHit {
    Surah { surah_id: u16, score: f64 },
    Reciter { reciter_id: String, score: f64 },
}

impl UnifiedCatalogHit {
    pub fn score(&self) -> f64 {
        match self {
            Self::Surah { score, .. } | Self::Reciter { score, .. } => *score,
        }
    }
}

/// Unified Surahs + Reciters search matching `utils/search/catalog.ts` `createCatalogSearch` 1:1.
#[derive(Debug, Clone)]
pub struct UnifiedCatalogSearch {
    surahs: SurahSearchIndex,
    reciters: ReciterSearchIndex,
}

impl UnifiedCatalogSearch {
    /// Builds a unified catalog search over all 114 surahs and `reciters`.
    pub fn new(reciters: &[ReciterSearchDoc]) -> Self {
        Self {
            surahs: SurahSearchIndex::default_catalog(),
            reciters: ReciterSearchIndex::new(reciters),
        }
    }

    /// Builds a unified catalog search with custom surah IDs and `reciters`.
    pub fn with_surah_ids(surah_ids: &[u16], reciters: &[ReciterSearchDoc]) -> Self {
        Self {
            surahs: SurahSearchIndex::for_surah_ids(surah_ids),
            reciters: ReciterSearchIndex::new(reciters),
        }
    }

    /// Borrows the underlying 114-surah fuzzy index.
    pub fn surahs(&self) -> &SurahSearchIndex {
        &self.surahs
    }

    /// Borrows the underlying reciter fuzzy index.
    pub fn reciters(&self) -> &ReciterSearchIndex {
        &self.reciters
    }

    /// Executes unified catalog search (`createCatalogSearch().search(query)`) with cancellation.
    pub fn search(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<UnifiedCatalogHit>> {
        check_cancelled(cancel)?;
        let surah_hits = self.surahs.search(query, None, cancel)?;
        let key = catalog_to_search_key(query);
        let is_bare_surah_word = !key.is_empty()
            && tokenize_search_key(&key)
                .iter()
                .all(|t| CATALOG_SURAH_WORDS.contains(&t.as_str()));
        if is_ascii_digits(&key) || is_bare_surah_word {
            return Ok(surah_hits
                .into_iter()
                .map(|h| UnifiedCatalogHit::Surah {
                    surah_id: h.item,
                    score: h.score,
                })
                .collect());
        }

        let reciter_hits =
            self.reciters
                .search(query, None, CatalogSearchOptions::default(), cancel)?;
        if surah_hits.is_empty() && reciter_hits.is_empty() {
            let relaxed = self.reciters.search(
                query,
                None,
                CatalogSearchOptions {
                    allow_one_missing_word: true,
                },
                cancel,
            )?;
            return Ok(relaxed
                .into_iter()
                .map(|h| UnifiedCatalogHit::Reciter {
                    reciter_id: h.item,
                    score: h.score,
                })
                .collect());
        }

        let mut merged = Vec::with_capacity(surah_hits.len() + reciter_hits.len());
        for h in surah_hits {
            merged.push(UnifiedCatalogHit::Surah {
                surah_id: h.item,
                score: h.score,
            });
        }
        for h in reciter_hits {
            merged.push(UnifiedCatalogHit::Reciter {
                reciter_id: h.item,
                score: h.score,
            });
        }
        // Stable sort preserves Surahs ahead of Reciters on exact score tie (matching JS Array.sort).
        merged.sort_by(|a, b| b.score().total_cmp(&a.score()));
        Ok(merged)
    }
}
