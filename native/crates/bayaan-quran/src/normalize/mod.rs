//! Fast, allocation-conscious multi-script search normalization and Mushaf
//! navigation command parsing.
//!
//! Supports:
//! - Arabic diacritic / tashkeel / tatweel / Quranic-mark stripping
//! - Arabic letter folding (`أ إ آ ٱ -> ا`, `ة -> ه`, `ى ی -> ي`, `ک -> ك`)
//! - Urdu / Persian / Pashto keyboard letter folding (`پ ٹ چ ڈ ڑ ژ گ ں ہ ھ ے`)
//! - Multi-script digit folding: Eastern Arabic (`٠-٩`), Extended Arabic / Urdu /
//!   Persian (`۰-۹`), Bengali (`০-৯`), and Devanagari (`०-९`) -> ASCII `0-9`
//! - Turkish dotless `ı` / dotted `İ` -> `i` and Latin diacritic folding
//! - Multi-language Mushaf navigation command parsing (`2:255`, `juz 30`,
//!   `para 30`, `cüz 30`, `صفحة 50`, `سورة البقرة`, `sourate 18`, `পারা ৩০`,
//!   `halaman 10`, etc.)

mod catalog_search;
mod folding;
mod fuzzy;
mod keyboard;
mod navigation;
mod search;
mod surah_names;
mod unicode;

pub use catalog_search::{
    CATALOG_ARTICLES, CATALOG_DEFINITE_ARTICLES, catalog_normalize_search_text,
    catalog_to_search_key, fold_arabic_letters_strict, fold_hamza_carriers_str, fold_long_vowels,
    latin_skeleton, strip_arabic_article, strip_latin_article, tokenize_search_key,
};
pub use folding::{
    fold_arabic_char, fold_digit_char, fold_digits, fold_hamza_carrier, is_arabic_mark_or_bidi,
    normalize_arabic, strip_arabic_diacritics,
};
pub use fuzzy::{damerau_levenshtein, max_edits_for};
pub use keyboard::swap_keyboard_layout;
pub use navigation::{
    NavigationCommand, VerseResolver, parse_navigation_command,
    parse_navigation_command_for_script, parse_navigation_command_with,
};
pub use search::{
    QURAN_QUERY_MAX_LENGTH, QURAN_QUERY_MAX_TOKENS, normalize_quran_query, normalize_search_text,
    to_search_key,
};
pub use surah_names::resolve_surah_by_name;
pub use unicode::{unicode_nfc, unicode_nfd, unicode_nfkc};
