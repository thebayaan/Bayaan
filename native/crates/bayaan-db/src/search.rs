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

use bayaan_models::{BayaanError, BayaanResult, SearchHit};
use serde::{Deserialize, Serialize};
use std::sync::atomic::{AtomicBool, Ordering};

mod catalog_index;
mod catalog_search;
mod catalog_terms;
mod db;
mod join;
mod posting;
mod queries;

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
pub use catalog_index::{
    CatalogFieldSpec, CatalogSearchHit, CatalogSearchIndex, CatalogSearchOptions,
};
pub use catalog_search::{
    ReciterSearchDoc, ReciterSearchIndex, ReciterSearchRewayah, SurahSearchIndex,
    UnifiedCatalogHit, UnifiedCatalogSearch, rank_names,
};
pub use catalog_terms::{
    CATALOG_FEATURED_RECITER_NAMES, CATALOG_MAX_QUERY_LENGTH, CATALOG_RECITER_FILLER_WORDS,
    CATALOG_SURAH_LINK_WORDS, CATALOG_SURAH_WORDS, CATALOG_TIER_COMPACT, CATALOG_TIER_EXACT,
    CATALOG_TIER_FUZZY, CATALOG_TIER_PREFIX, CATALOG_TIER_SKELETON, CATALOG_TIER_SUBSTRING,
    CATALOG_TIER_WORD_PREFIX, rewayah_display_label, surah_aliases, surah_name_spellings,
};
pub use db::SearchDb;
pub use posting::{
    decode_postings, encode_postings, matched_positions, pack_posting, unpack_posting,
    verse_index_of, verse_key_at,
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
