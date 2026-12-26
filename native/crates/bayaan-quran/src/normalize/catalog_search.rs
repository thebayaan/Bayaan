//! Catalog search normalization, tokenizing and romanized skeletons.

use super::folding::fold_hamza_carrier;
use unicode_normalization::UnicodeNormalization;

// ── Authoritative `origin/develop` Catalog Search Normalization Primitives ──

/// Romanized Arabic articles and name particles ignored by skeleton matching
/// (`utils/search/normalize.ts` `ARTICLES`).
pub const CATALOG_ARTICLES: &[&str] = &[
    "al", "el", "an", "ar", "as", "ash", "at", "ad", "az", "ul", "ibn", "bin", "ben",
];

/// Romanized Arabic definite article spellings (`utils/search/createSearchIndex.ts`
/// `DEFINITE_ARTICLES`).
pub const CATALOG_DEFINITE_ARTICLES: &[&str] =
    &["al", "el", "an", "ar", "as", "ash", "at", "ad", "az", "ul"];

#[inline]
const fn is_catalog_arabic_mark(ch: char) -> bool {
    matches!(
        ch,
        '\u{034F}'
            | '\u{0610}'..='\u{061A}'
            | '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{06D6}'..='\u{06ED}'
            | '\u{08D3}'..='\u{08FF}'
            | '\u{0640}'
    )
}

#[inline]
const fn is_catalog_bidi_control(ch: char) -> bool {
    matches!(
        ch,
        '\u{200E}' | '\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}'
    )
}

#[inline]
const fn fold_arabic_letter_strict_char(ch: char) -> char {
    match ch {
        'أ' | 'إ' | 'آ' | 'ٱ' => 'ا',
        'ى' | 'ی' | 'ے' | 'ې' => 'ي',
        'ک' => 'ك',
        'ة' | 'ہ' | 'ھ' | 'ە' | 'ۀ' | 'ۂ' | 'ۃ' => 'ه',
        other => other,
    }
}

/// Strict Arabic letter folding matching `utils/search/normalize.ts` `foldArabicLetters`:
/// `أ إ آ ٱ -> ا`, `ى ی ے ې -> ي`, `ک -> ك`, `ة ہ ھ ە ۀ ۂ ۃ -> ه`.
pub fn fold_arabic_letters_strict(text: &str) -> String {
    text.chars().map(fold_arabic_letter_strict_char).collect()
}

/// Hamza carrier folding matching `utils/search/normalize.ts` `foldHamzaCarriers`:
/// `ؤ -> و`, `ئ -> ي`, standalone `ء` dropped.
pub fn fold_hamza_carriers_str(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        if let Some(mapped) = fold_hamza_carrier(ch) {
            out.push(mapped);
        }
    }
    out
}

/// Display-safe normalization matching `utils/search/normalize.ts` `normalizeSearchText`
/// byte-for-byte: NFKC, Arabic-Indic/Persian digits -> ASCII, strip `ARABIC_MARKS` and bidi
/// controls, `foldArabicLetters`, lowercase, trim & collapse whitespace. Preserves `:` and `ء`.
pub fn catalog_normalize_search_text(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut pending_space = false;

    for ch in text.nfkc() {
        let ch = match ch {
            '\u{0660}'..='\u{0669}' => char::from(b'0' + (ch as u32 - 0x0660) as u8),
            '\u{06F0}'..='\u{06F9}' => char::from(b'0' + (ch as u32 - 0x06F0) as u8),
            other => other,
        };
        if is_catalog_arabic_mark(ch) || is_catalog_bidi_control(ch) {
            continue;
        }
        let ch = fold_arabic_letter_strict_char(ch);
        for lower in ch.to_lowercase() {
            if lower.is_whitespace() {
                if !out.is_empty() {
                    pending_space = true;
                }
                continue;
            }
            if pending_space {
                out.push(' ');
                pending_space = false;
            }
            out.push(lower);
        }
    }

    out
}

/// Canonical catalog matching key matching `utils/search/normalize.ts` `toSearchKey`
/// byte-for-byte: `catalog_normalize_search_text`, NFD + strip Latin combining diacritics
/// `U+0300..=U+036F` + NFC, strip zero-width/BOM, `foldHamzaCarriers`, strip apostrophes,
/// replace non-alphanumeric runs with single space, and trim.
pub fn catalog_to_search_key(text: &str) -> String {
    let normalized = catalog_normalize_search_text(text);
    let stripped_latin: String = normalized
        .nfd()
        .filter(|&ch| !matches!(ch, '\u{0300}'..='\u{036F}'))
        .nfc()
        .filter(|&ch| !matches!(ch, '\u{200B}' | '\u{200C}' | '\u{200D}' | '\u{FEFF}'))
        .collect();

    let mut out = String::with_capacity(stripped_latin.len());
    let mut pending_space = false;

    for ch in stripped_latin.chars() {
        let Some(ch) = fold_hamza_carrier(ch) else {
            continue;
        };
        if matches!(
            ch,
            '\'' | '\u{2019}' | '\u{2018}' | '`' | '\u{00B4}' | '\u{02BC}' | '\u{02BB}'
        ) {
            continue;
        }
        if ch.is_alphanumeric() {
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

/// Splits a search key into whitespace-delimited tokens (`utils/search/normalize.ts` `tokenize`).
pub fn tokenize_search_key(key: &str) -> Vec<String> {
    if key.is_empty() {
        Vec::new()
    } else {
        key.split(' ').map(str::to_owned).collect()
    }
}

/// Strips a glued `"al"` / `"el"` prefix from a romanized Latin token longer than 4 chars
/// (`utils/search/normalize.ts` `stripLatinArticle`: `"alafasi" -> "afasi"`).
pub fn strip_latin_article(token: &str) -> &str {
    let bytes = token.as_bytes();
    if token.chars().count() > 4
        && (token.starts_with("al") || token.starts_with("el"))
        && bytes.get(2).is_some_and(u8::is_ascii_lowercase)
    {
        &token[2..]
    } else {
        token
    }
}

/// Strips a leading Arabic `"ال"` definite article from a token longer than 3 chars
/// (`utils/search/normalize.ts` `stripArabicArticle`: `"البقره" -> "بقره"`).
pub fn strip_arabic_article(token: &str) -> &str {
    if token.chars().count() > 3
        && let Some(rest) = token.strip_prefix("ال")
    {
        return rest;
    }
    token
}

/// Folds Indo-Pakistani doubled long vowels (`utils/search/normalize.ts` `foldLongVowels`):
/// `aa+ -> a`, `ee+|ii+ -> i`, `oo+|ou|uu+ -> u`.
pub fn fold_long_vowels(token: &str) -> String {
    // Pass 1: /aa+/g -> 'a'
    let p1 = collapse_runs(token, |c| c == 'a', 'a');
    // Pass 2: /ee+|ii+/g -> 'i'
    let chars2: Vec<char> = p1.chars().collect();
    let mut p2 = String::with_capacity(p1.len());
    let mut i = 0;
    while i < chars2.len() {
        let c = chars2[i];
        if (c == 'e' || c == 'i') && i + 1 < chars2.len() && chars2[i + 1] == c {
            while i < chars2.len() && chars2[i] == c {
                i += 1;
            }
            p2.push('i');
        } else {
            p2.push(c);
            i += 1;
        }
    }
    // Pass 3: /oo+|ou|uu+/g -> 'u'
    let chars3: Vec<char> = p2.chars().collect();
    let mut p3 = String::with_capacity(p2.len());
    let mut j = 0;
    while j < chars3.len() {
        let c = chars3[j];
        if c == 'o' && j + 1 < chars3.len() && chars3[j + 1] == 'o' {
            while j < chars3.len() && chars3[j] == 'o' {
                j += 1;
            }
            p3.push('u');
        } else if c == 'o' && j + 1 < chars3.len() && chars3[j + 1] == 'u' {
            p3.push('u');
            j += 2;
        } else if c == 'u' && j + 1 < chars3.len() && chars3[j + 1] == 'u' {
            while j < chars3.len() && chars3[j] == 'u' {
                j += 1;
            }
            p3.push('u');
        } else {
            p3.push(c);
            j += 1;
        }
    }
    p3
}

fn collapse_runs(input: &str, pred: impl Fn(char) -> bool, replacement: char) -> String {
    let chars: Vec<char> = input.chars().collect();
    let mut out = String::with_capacity(input.len());
    let mut i = 0;
    while i < chars.len() {
        if pred(chars[i]) && i + 1 < chars.len() && pred(chars[i + 1]) {
            while i < chars.len() && pred(chars[i]) {
                i += 1;
            }
            out.push(replacement);
        } else {
            out.push(chars[i]);
            i += 1;
        }
    }
    out
}

/// Consonant skeleton of a romanized Arabic word (`utils/search/normalize.ts` `latinSkeleton`),
/// so transliteration variants collide (`hussary`/`husary`/`hosary` -> `"hsr"`,
/// `abdulbasit`/`abdelbaset` -> `"abdbst"`). Non-Latin tokens pass through unchanged.
pub fn latin_skeleton(token: &str) -> String {
    if token.is_empty() || !token.bytes().all(|b| b.is_ascii_lowercase()) {
        return token.to_owned();
    }
    let stripped = strip_latin_article(token);
    let word = fold_abd_prefix(stripped);
    let bytes = word.as_bytes();
    if bytes.is_empty() {
        return String::new();
    }
    let first = if bytes[0] == b'q' {
        'k'
    } else {
        bytes[0] as char
    };

    let rest_raw = &word[1..];
    let rest_ph = rest_raw.replace("ph", "f");
    let mut combined = String::with_capacity(1 + rest_ph.len());
    combined.push(first);
    for ch in rest_ph.chars() {
        let ch = if ch == 'q' { 'k' } else { ch };
        if !matches!(ch, 'a' | 'e' | 'i' | 'o' | 'u' | 'y') {
            combined.push(ch);
        }
    }

    // Collapse consecutive duplicate characters: /(.)\1+/g -> '$1'
    let mut out = String::with_capacity(combined.len());
    let mut prev: Option<char> = None;
    for ch in combined.chars() {
        if prev != Some(ch) {
            out.push(ch);
            prev = Some(ch);
        }
    }
    out
}

/// Mirrors `word.replace(/^abd[uea]?[lrsnzdt]?(?=[a-z]{3}|$)/, 'abd')` with greedy backtracking.
fn fold_abd_prefix(word: &str) -> String {
    let bytes = word.as_bytes();
    if !word.starts_with("abd") {
        return word.to_owned();
    }
    let is_vowel = |b: u8| matches!(b, b'u' | b'e' | b'a');
    let is_sun = |b: u8| matches!(b, b'l' | b'r' | b's' | b'n' | b'z' | b'd' | b't');

    if bytes.len() >= 5 && is_vowel(bytes[3]) && is_sun(bytes[4]) {
        let rem = bytes.len() - 5;
        if rem == 0 || rem >= 3 {
            return format!("abd{}", &word[5..]);
        }
    }
    if bytes.len() >= 4 && is_vowel(bytes[3]) {
        let rem = bytes.len() - 4;
        if rem == 0 || rem >= 3 {
            return format!("abd{}", &word[4..]);
        }
    }
    if bytes.len() >= 4 && is_sun(bytes[3]) {
        let rem = bytes.len() - 4;
        if rem == 0 || rem >= 3 {
            return format!("abd{}", &word[4..]);
        }
    }
    word.to_owned()
}
