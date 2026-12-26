//! Display search normalization, search keys and Quran text query normalization.

use super::folding::{
    fold_digit_char, fold_hamza_carrier, is_arabic_mark_or_bidi, push_folded_char,
};
use unicode_normalization::UnicodeNormalization;

/// Maximum number of tokens retained by [`normalize_quran_query`].
pub const QURAN_QUERY_MAX_TOKENS: usize = 24;

/// Maximum number of Unicode scalar values retained by [`normalize_quran_query`].
pub const QURAN_QUERY_MAX_LENGTH: usize = 200;

/// Maximum input characters read by [`normalize_quran_query`] before truncation.
const QURAN_QUERY_INPUT_LIMIT: usize = 2000;

/// Display- and command-safe multi-script search normalization.
///
/// Applies NFKC normalization, strips Arabic tashkeel/tatweel/bidi controls,
/// folds Eastern Arabic / Urdu / Persian / Bengali / Devanagari digits to ASCII,
/// folds Arabic/Urdu/Persian/Pashto letters, folds Turkish `ı`/`İ` and Latin
/// diacritics, lowercases, and collapses whitespace. Preserves `:` and `ء` so
/// coordinates like `"2:255"` and Arabic words like `"جزء"` parse cleanly.
pub fn normalize_search_text(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    let mut pending_space = false;

    for ch in input.nfkc() {
        if is_arabic_mark_or_bidi(ch) {
            continue;
        }
        if ch.is_whitespace() {
            if !out.is_empty() {
                pending_space = true;
            }
            continue;
        }
        if pending_space {
            out.push(' ');
            pending_space = false;
        }
        push_folded_char(&mut out, ch);
    }

    out
}

/// Returns `true` for Unicode combining spacing/non-spacing vowel marks in
/// Indic scripts (Bengali, Devanagari, Malayalam, Tamil) that must stay attached
/// to letters inside search keys.
#[inline]
const fn is_indic_mark(ch: char) -> bool {
    matches!(
        ch,
        '\u{0900}'..='\u{0903}'
        | '\u{093A}'..='\u{094F}'
        | '\u{0951}'..='\u{0957}'
        | '\u{0962}'..='\u{0963}'
        | '\u{0981}'..='\u{0983}'
        | '\u{09BC}'
        | '\u{09BE}'..='\u{09CD}'
        | '\u{09D7}'
        | '\u{09E2}'..='\u{09E3}'
        | '\u{0B82}'
        | '\u{0BBE}'..='\u{0BCD}'
        | '\u{0BD7}'
        | '\u{0D00}'..='\u{0D03}'
        | '\u{0D3B}'..='\u{0D4D}'
        | '\u{0D57}'
        | '\u{0D62}'..='\u{0D63}'
    )
}

/// Builds a canonical matching key for search indexing and equality comparison.
///
/// Extends [`normalize_search_text`] by folding hamza carriers (`ؤ -> و`,
/// `ئ -> ي`, dropping `ء`), removing apostrophes and zero-width joiners, and
/// turning punctuation into single spaces while keeping Indic vowel marks intact.
pub fn to_search_key(input: &str) -> String {
    let normalized = normalize_search_text(input);
    let mut out = String::with_capacity(normalized.len());
    let mut pending_space = false;

    for ch in normalized.chars() {
        // Strip zero-width joiners and apostrophe variants without inserting space
        // so "Al-Ma'idah" -> "al maidah" and "Al-'Alaq" -> "al alaq".
        if matches!(
            ch,
            '\'' | '\u{2018}'
                | '\u{2019}'
                | '`'
                | '\u{00B4}'
                | '\u{02BC}'
                | '\u{02BB}'
                | '\u{200B}'
                | '\u{200C}'
                | '\u{200D}'
        ) {
            continue;
        }

        let Some(ch) = fold_hamza_carrier(ch) else {
            continue;
        };

        if ch.is_alphanumeric() || is_indic_mark(ch) {
            if pending_space {
                out.push(' ');
                pending_space = false;
            }
            out.push(ch);
        } else if !out.is_empty() {
            pending_space = true;
        }
    }

    out
}

/// Normalizes a Quran text search query for lookup against `quran-search-v1.db`
/// (normalizer v3 parity).
///
/// Strips pasted verse-number decorations (`۝١`, `﴿٢﴾`, `(2)`, `[2]`), removes
/// Uthmani maddah/diacritics before folding, folds Arabic/Urdu/Persian letters
/// and hamza carriers, and enforces the query bounds (`24` tokens, `200` chars).
pub fn normalize_quran_query(input: &str) -> String {
    let truncated: String = input.chars().take(QURAN_QUERY_INPUT_LIMIT).collect();
    // Remove Uthmani maddah (U+0653) and decorative markers before NFKC so
    // `ا + U+0653` does not compose into `آ` unexpectedly.
    let mut pre = String::with_capacity(truncated.len());
    for ch in truncated.chars() {
        if matches!(ch, '\u{0653}' | '\u{06DE}' | '\u{06E9}' | '\u{034F}') {
            continue;
        }
        pre.push(fold_digit_char(ch));
    }

    // Strip pasted verse numbers inside ornate parentheses, parens, brackets, or after ۝.
    let stripped = strip_pasted_verse_numbers(&pre);
    let key = to_search_key(&stripped);

    let mut out = String::with_capacity(key.len().min(QURAN_QUERY_MAX_LENGTH));
    let mut char_count = 0usize;
    for (token_idx, token) in key.split_whitespace().enumerate() {
        if token_idx >= QURAN_QUERY_MAX_TOKENS {
            break;
        }
        let token_chars = token.chars().count();
        let extra = usize::from(!out.is_empty());
        if char_count + extra + token_chars > QURAN_QUERY_MAX_LENGTH {
            break;
        }
        if !out.is_empty() {
            out.push(' ');
            char_count += 1;
        }
        out.push_str(token);
        char_count += token_chars;
    }

    out
}

fn strip_pasted_verse_numbers(input: &str) -> String {
    let chars: Vec<char> = input.chars().collect();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;

    while i < chars.len() {
        let ch = chars[i];
        // End-of-ayah sign `۝` followed by optional digits.
        if ch == '\u{06DD}' {
            i += 1;
            while i < chars.len() && chars[i].is_ascii_digit() {
                i += 1;
            }
            out.push(' ');
            continue;
        }
        // Ornate parentheses `﴿...﴾`, `(...)`, `[...]` containing only whitespace + digits.
        let close_delim = match ch {
            '\u{FD3E}' => Some('\u{FD3F}'),
            '\u{FD3F}' => Some('\u{FD3E}'),
            '(' => Some(')'),
            '[' => Some(']'),
            _ => None,
        };
        if let Some(close) = close_delim {
            let mut j = i + 1;
            let mut saw_digit = false;
            while j < chars.len() && (chars[j].is_ascii_digit() || chars[j].is_whitespace()) {
                if chars[j].is_ascii_digit() {
                    saw_digit = true;
                }
                j += 1;
            }
            if saw_digit && j < chars.len() && chars[j] == close {
                i = j + 1;
                out.push(' ');
                continue;
            }
        }
        out.push(ch);
        i += 1;
    }

    out
}
