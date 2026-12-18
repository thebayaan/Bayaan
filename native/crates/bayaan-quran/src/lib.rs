//! Pure Quran domain logic for Bayaan 4.0.
//!
//! Zero-I/O, panic-free domain crate providing:
//! - [`catalog`]: Verified 114-surah metadata table (6,236 verses), Juz lookups,
//!   and 604-page Mushaf page boundaries
//! - [`rewayah`]: Metadata and navigation helpers for all 8 Digital Khatt Rewayat,
//!   script page counts, and 240 Rub' / 60 Hizb / 30 Juz anchor tables
//! - [`normalize`]: Allocation-conscious multi-script search normalizer (Arabic,
//!   Urdu/Persian/Pashto, Bengali, Devanagari, Turkish, Latin) and multi-language
//!   Mushaf navigation command parser
//! - [`word_positions`]: Digital Khatt <-> QUL/WBW word coordinate mapping
//! - [`tajweed`]: Canonical 20 Hafs-only Tajweed rules + `silah` metadata
//! - [`verse_units`]: Rewayah verse-unit derivation, P10 unnumbered Basmala, and Hafs anchors

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

pub mod catalog;
pub mod normalize;
mod page_bounds;
pub mod rewayah;
pub mod tajweed;
pub mod verse_units;
pub mod word_positions;

use bayaan_models::{BayaanResult, TOTAL_SURAHS, TOTAL_VERSES, VerseKey};

pub use catalog::{
    BuiltSurahList, JuzHeaderSection, PageBounds, SURAH_CATALOG, SURAH_ENTRIES, SurahEntry,
    SurahListRow, SurahSortMode, all_30_juz_sections, all_juz_start_pages, all_surahs,
    build_surah_list_items, hizb_for_verse, juz_display_name, juz_for_verse, juz_start_for_surah,
    juz_start_page, page_bounds, page_for_verse, rub_for_verse, sort_surah_ids,
    sorted_surah_entries, sorted_surah_ids, surah, surah_entry, surah_juz_sections, surahs_in_juz,
};
pub use normalize::{
    CATALOG_ARTICLES, CATALOG_DEFINITE_ARTICLES, NavigationCommand, QURAN_QUERY_MAX_LENGTH,
    QURAN_QUERY_MAX_TOKENS, catalog_normalize_search_text, catalog_to_search_key,
    damerau_levenshtein, fold_arabic_char, fold_arabic_letters_strict, fold_digit_char,
    fold_digits, fold_hamza_carrier, fold_hamza_carriers_str, fold_long_vowels,
    is_arabic_mark_or_bidi, latin_skeleton, max_edits_for, normalize_arabic, normalize_quran_query,
    normalize_search_text, parse_navigation_command, parse_navigation_command_for_script,
    resolve_surah_by_name, strip_arabic_article, strip_arabic_diacritics, strip_latin_article,
    swap_keyboard_layout, to_search_key, tokenize_search_key, unicode_nfc, unicode_nfd,
    unicode_nfkc,
};
pub use rewayah::{
    HIZB_ANCHORS, INDOPAK_TOTAL_PAGES, JUZ_ANCHORS, JUZ_START_PAGES, MADANI_TOTAL_PAGES,
    QuranAnchor, REWAYAH_CATALOG, RUB_ANCHORS, RewayahMeta, TOTAL_HIZB, TOTAL_JUZ, TOTAL_RUB,
    all_rewayat, clamp_page, default_script_for_rewayah, hizb_anchor, juz_anchor,
    juz_for_madani_page, next_page, page_count_for_script, parse_rewayah, prev_page, rewayah_meta,
    rub_anchor, supports_script,
};
pub use tajweed::{
    HAFS_TAJWEED_RULE_COUNT, REWAYAH_DIFF_BACKGROUND_ARGB, REWAYAH_DIFF_BACKGROUND_CSS,
    REWAYAH_DIFF_BACKGROUND_HEX, TAJWEED_RULE_DEFINITIONS, TOTAL_TAJWEED_RULES, TajweedRuleGroup,
    TajweedRuleMeta, all_tajweed_rules, hafs_tajweed_rules, is_silah_rewayah,
    is_tajweed_allowed_for_rewayah, is_tajweed_rule_active, silah_rule, tajweed_color_argb,
    tajweed_color_hex, tajweed_rule_by_key,
};
pub use verse_units::{
    HafsAnchor, ParsedAnchorKey, RewayahVerseUnits, StoredVerseRef, StoredVerseUnits, UnitKey,
    UnitTranslationPart, VerseUnit, VerseUnitSlot, VerseUnitsBuilder, WordIdRange,
    format_anchor_key, format_unit_range_label, hafs_keys_of_units,
    is_script_compatible_with_rewayah, parse_anchor_key, parse_unit_key, parse_verse_marker,
    rewayah_counts_fatihah_basmala, rewayah_verse_label, shared_translation_note,
};
pub use word_positions::{
    dk_split_slot, dk_to_qpc_tajweed_positions, dk_to_qul_position, qul_to_dk_positions,
};

/// Returns `(total_surahs, total_verses)` for the canonical Hafs mushaf.
pub const fn quran_dimensions() -> (u16, u16) {
    (TOTAL_SURAHS, TOTAL_VERSES)
}

/// Validates and parses a `"surah:ayah"` coordinate.
pub fn parse_verse_key(input: &str) -> BayaanResult<VerseKey> {
    VerseKey::parse(input)
}
