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

use std::collections::HashMap;
use std::sync::LazyLock;

use bayaan_models::{MushafScript, TOTAL_SURAHS, VerseKey};
use serde::{Deserialize, Serialize};
use unicode_normalization::UnicodeNormalization;

use crate::catalog::SURAH_ENTRIES;
use crate::rewayah::{INDOPAK_TOTAL_PAGES, TOTAL_HIZB, TOTAL_JUZ};

/// Maximum number of tokens retained by [`normalize_quran_query`].
pub const QURAN_QUERY_MAX_TOKENS: usize = 24;

/// Maximum number of Unicode scalar values retained by [`normalize_quran_query`].
pub const QURAN_QUERY_MAX_LENGTH: usize = 200;

/// Maximum input characters read by [`normalize_quran_query`] before truncation.
const QURAN_QUERY_INPUT_LIMIT: usize = 2000;

/// Maximum ayah count of any surah (Al-Baqarah has 286 verses).
const MAX_AYAH_IN_ANY_SURAH: u16 = 286;

/// Structured Mushaf navigation intent parsed from free-form multi-language input.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum NavigationCommand {
    /// Navigate directly to a validated verse coordinate (e.g. `"2:255"`, `"سورة البقرة 255"`).
    Verse(VerseKey),
    /// Navigate to a 1-based Mushaf page (`1..=604`, bounded by script via
    /// [`parse_navigation_command_for_script`]).
    Page(u16),
    /// Navigate to a 1-based surah (`1..=114`).
    Surah(u16),
    /// Navigate to a 1-based Juz (`1..=30`).
    Juz(u8),
    /// Navigate to a 1-based Hizb (`1..=60`).
    Hizb(u8),
    /// Navigate to a 1-based ayah within the reader's currently active surah
    /// (e.g. `"ayah 255"`, `"آية ٢٥٥"`, `"verset 18"`).
    AyahInCurrentSurah(u16),
}

/// Returns `true` if `ch` is an Arabic diacritic, tashkeel, tatweel, Quranic
/// annotation mark, or directional formatting control stripped during search.
#[inline]
pub const fn is_arabic_mark_or_bidi(ch: char) -> bool {
    matches!(
        ch,
        '\u{034F}'                    // Combining Grapheme Joiner
        | '\u{0610}'..='\u{061A}'     // Quranic annotation signs
        | '\u{0640}'                  // Tatweel / Kashida
        | '\u{064B}'..='\u{065F}'     // Harakat, shadda, sukun, maddah, hamza marks
        | '\u{0670}'                  // Superscript / dagger alif
        | '\u{06D6}'..='\u{06ED}'     // Pause signs, small Quranic letters, ۝ ۞ ۩
        | '\u{08D3}'..='\u{08FF}'     // Extended Arabic-A open tanween (Digital Khatt)
        | '\u{200E}'..='\u{200F}'     // LRM, RLM
        | '\u{202A}'..='\u{202E}'     // Bidi embeddings / overrides
        | '\u{2066}'..='\u{2069}'     // Bidi isolates
        | '\u{FEFF}'                  // BOM / ZWNBSP
    )
}

/// Folds a single non-ASCII numeral from Eastern Arabic (`٠-٩`), Extended Arabic /
/// Urdu / Persian (`۰-۹`), Bengali (`০-৯`), or Devanagari (`०-९`) to ASCII `'0'..='9'`.
#[inline]
pub const fn fold_digit_char(ch: char) -> char {
    let cp = ch as u32;
    let offset = if cp >= 0x0660 && cp <= 0x0669 {
        cp - 0x0660
    } else if cp >= 0x06F0 && cp <= 0x06F9 {
        cp - 0x06F0
    } else if cp >= 0x09E6 && cp <= 0x09EF {
        cp - 0x09E6
    } else if cp >= 0x0966 && cp <= 0x096F {
        cp - 0x0966
    } else {
        return ch;
    };
    (b'0' + (offset as u8)) as char
}

/// Folds Arabic, Urdu, Persian, Kurdish, and Pashto letter variants to their
/// canonical search base Arabic letter.
#[inline]
pub const fn fold_arabic_char(ch: char) -> char {
    match ch {
        // Alef variants
        'أ' | 'إ' | 'آ' | 'ٱ' => 'ا',
        // Taa marbuta and Urdu/Persian/Kurdish heh variants
        'ة' | 'ہ' | 'ھ' | 'ە' | 'ۀ' | 'ۂ' | 'ۃ' => 'ه',
        // Alef maqsura and Urdu/Persian/Pashto yeh variants
        'ى' | 'ی' | 'ے' | 'ې' | 'ۍ' => 'ي',
        // Keheh / Gaf
        'ک' | 'گ' | 'ګ' => 'ك',
        // Urdu / Persian / Pashto consonants -> canonical Arabic base
        'پ' => 'ب',
        'ٹ' => 'ت',
        'چ' => 'ج',
        'ڈ' | 'ډ' => 'د',
        'ڑ' | 'ړ' | 'ږ' => 'ر',
        'ژ' => 'ز',
        'ں' | 'ڼ' => 'ن',
        'ځ' | 'څ' => 'ح',
        'ښ' => 'س',
        other => other,
    }
}

/// Folds hamza carriers (`ؤ -> و`, `ئ -> ي`) and drops standalone hamza (`ء`).
#[inline]
pub const fn fold_hamza_carrier(ch: char) -> Option<char> {
    match ch {
        'ؤ' => Some('و'),
        'ئ' => Some('ي'),
        'ء' => None,
        other => Some(other),
    }
}

/// Converts Eastern Arabic (`٠-٩`), Extended Arabic (`۰-۹`), Bengali (`০-৯`),
/// and Devanagari (`०-९`) digits in `input` to ASCII `'0'..='9'`.
pub fn fold_digits(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        out.push(fold_digit_char(ch));
    }
    out
}

/// Strips Arabic diacritics, tashkeel, tatweel, Quranic marks, and bidi controls.
pub fn strip_arabic_diacritics(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        if !is_arabic_mark_or_bidi(ch) {
            out.push(ch);
        }
    }
    out
}

/// Normalizes Arabic / Urdu / Persian / Pashto text: strips diacritics and
/// tatweel, folds script letter variants and localized digits, and collapses
/// whitespace.
pub fn normalize_arabic(input: &str) -> String {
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
        let folded = fold_arabic_char(fold_digit_char(ch));
        out.push(folded);
    }

    out
}

/// Pushes a single character with Turkish `ı`/`İ` and Latin diacritic folding
/// into `out` without intermediate heap allocations.
fn push_folded_char(out: &mut String, ch: char) {
    // Fast path for plain ASCII.
    if ch.is_ascii() {
        out.push(ch.to_ascii_lowercase());
        return;
    }

    // Handle Turkish dotted/dotless I before general Unicode case folding,
    // because `'İ'.to_lowercase()` otherwise emits a trailing U+0307 dot.
    match ch {
        'ı' | 'İ' => {
            out.push('i');
            return;
        }
        'đ' | 'Đ' => {
            out.push('d');
            return;
        }
        'ł' | 'Ł' => {
            out.push('l');
            return;
        }
        'ø' | 'Ø' => {
            out.push('o');
            return;
        }
        _ => {}
    }

    // Latin Extended blocks: strip combining Latin diacritics (U+0300..=U+036F)
    // via stack-buffered NFD without touching Bengali / Devanagari vowel matras.
    if matches!(ch, '\u{00C0}'..='\u{024F}' | '\u{1E00}'..='\u{1EFF}') {
        let mut buf = [0u8; 4];
        let encoded = ch.encode_utf8(&mut buf);
        for decomposed in encoded.nfd() {
            if matches!(decomposed, '\u{0300}'..='\u{036F}') {
                continue;
            }
            if decomposed == 'ı' {
                out.push('i');
            } else {
                for lower in decomposed.to_lowercase() {
                    out.push(lower);
                }
            }
        }
        return;
    }

    // Arabic / Urdu / Persian / Pashto and non-ASCII digits.
    let digit_folded = fold_digit_char(ch);
    if digit_folded != ch {
        out.push(digit_folded);
        return;
    }

    let arabic_folded = fold_arabic_char(ch);
    if arabic_folded != ch {
        out.push(arabic_folded);
        return;
    }

    // Cyrillic, Bengali, Devanagari, Tamil, Malayalam, etc.: preserve script
    // while lowercasing any cased letters (e.g. Cyrillic `С` -> `с`).
    for lower in ch.to_lowercase() {
        if !matches!(lower, '\u{0300}'..='\u{036F}') {
            out.push(lower);
        }
    }
}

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

// ── Multi-language Mushaf Navigation Command Parser ──────────────────────────

const PAGE_KEYWORDS: &[&str] = &[
    "page",
    "pg",
    "p",
    "صفحه",
    "ص",
    "برك", // Persian برگ (گ -> ك)
    "halaman",
    "hal",
    "muka surat",
    "sayfa",
    "sf",
    "pagina",
    "seite",
    "bladzijde",
    "страница",
    "стр",
    "পৃষ্ঠা",
    "পাতা",
    "पृष्ठ",
    "पेज",
    "stranica",
    "str",
    "ukurasa",
    "shafi",
    "sahifa",
];

const JUZ_KEYWORDS: &[&str] = &[
    "juzuk",
    "juz",
    "juzu",
    "jz",
    "j",
    "dzuz",
    "para",
    "parah",
    "sipara",
    "باره",  // Urdu پارہ (پ -> ب, ہ -> ه)
    "سباره", // Urdu سپارہ
    "cuz",   // Turkish cüz -> cuz
    "পারা",
    "জুজ",
    "पारा",
    "जुज",
    "जु\u{091C}\u{093C}",
    "الجزء",
    "الجز",
    "جزء",
    "جز",
    "ج",
    "джуз",
];

const HIZB_KEYWORDS: &[&str] = &["hizb", "hizib", "حزب", "الحزب", "হিযব", "хизб", "हिज्ब"];

const SURAH_KEYWORDS: &[&str] = &[
    "surah",
    "surat",
    "sura",
    "soorah",
    "chapter",
    "sourate",
    "sure",
    "suresi",
    "সূরা",
    "সুরা",
    "সুরাহ",
    "سوره",
    "سورت",
    "сура",
    "суры",
    "सूरह",
    "सूरा",
    "सूरत",
];

const AYAH_KEYWORDS: &[&str] = &[
    "ayah",
    "ayat",
    "ayet",
    "verse",
    "verset",
    "vers",
    "verso",
    "ايه",
    "ايت",
    "آيه",
    "آيت",
    "আয়াত",
    "আয়াত",
    "аят",
    "आयत",
];

const SURAH_LINK_WORDS: &[&str] = &["e", "no", "number", "رقم", "نمبر"];

const LATIN_ARTICLES: &[&str] = &[
    "al", "an", "ar", "as", "ash", "at", "ad", "adh", "az", "el", "ul",
];

/// Pre-indexed normalized lookup map from surah names and common transliteration
/// spellings to 1-based surah IDs (`1..=114`).
static SURAH_NAME_INDEX: LazyLock<HashMap<String, u16>> = LazyLock::new(build_surah_name_index);

fn insert_surah_alias(map: &mut HashMap<String, u16>, raw: &str, id: u16) {
    let key = to_search_key(raw);
    if !key.is_empty() {
        map.entry(key.clone()).or_insert(id);
        let compact = key.replace(' ', "");
        if !compact.is_empty() {
            map.entry(compact).or_insert(id);
        }
    }
}

/// Returns `key` without its leading romanized article ("al baqarah" -> "baqarah").
fn without_latin_article(key: &str) -> Option<&str> {
    let (first, rest) = key.split_once(' ')?;
    (LATIN_ARTICLES.contains(&first) && !rest.is_empty()).then_some(rest)
}

/// Indexes `raw` both as written and without its leading Latin article or Arabic `ال`.
fn insert_surah_name(map: &mut HashMap<String, u16>, raw: &str, id: u16) {
    insert_surah_alias(map, raw, id);
    let key = to_search_key(raw);
    if let Some(rest) = without_latin_article(&key) {
        insert_surah_alias(map, rest, id);
    }
    if let Some(rest) = key.strip_prefix("ال")
        && rest.chars().count() >= 2
    {
        insert_surah_alias(map, rest, id);
    }
}

fn build_surah_name_index() -> HashMap<String, u16> {
    let mut map = HashMap::with_capacity(640);

    for entry in &SURAH_ENTRIES {
        insert_surah_name(&mut map, entry.name, entry.id);
        insert_surah_name(&mut map, entry.name_arabic, entry.id);
    }

    // High-frequency everyday transliteration & multilingual spelling variants.
    const EXTRA_ALIASES: &[(&str, u16)] = &[
        ("fatiha", 1),
        ("al fatiha", 1),
        ("baqara", 2),
        ("al baqara", 2),
        ("bakara", 2),
        ("imran", 3),
        ("al imran", 3),
        ("aal imran", 3),
        ("nisa", 4),
        ("nisaa", 4),
        ("maida", 5),
        ("maidah", 5),
        ("anam", 6),
        ("araf", 7),
        ("anfal", 8),
        ("tawba", 9),
        ("tauba", 9),
        ("taubah", 9),
        ("baraah", 9),
        ("براءه", 9),
        ("rad", 13),
        ("isra", 17),
        ("bani israil", 17),
        ("kahf", 18),
        ("kehf", 18),
        ("meryem", 19),
        ("taha", 20),
        ("ta ha", 20),
        ("anbiya", 21),
        ("muminun", 23),
        ("noor", 24),
        ("shuara", 26),
        ("ankabut", 29),
        ("room", 30),
        ("lokman", 31),
        ("sajda", 32),
        ("yasin", 36),
        ("yaseen", 36),
        ("ya seen", 36),
        ("ياسين", 36),
        ("mumin", 40),
        ("shura", 42),
        ("jathiya", 45),
        ("waqia", 56),
        ("waqiah", 56),
        ("hadeed", 57),
        ("mujadala", 58),
        ("mujadilah", 58),
        ("mumtahina", 60),
        ("saff", 61),
        ("juma", 62),
        ("jumua", 62),
        ("haqqa", 69),
        ("qiyama", 75),
        ("dahr", 76),
        ("nabaa", 78),
        ("naziat", 79),
        ("ghashiya", 88),
        ("duha", 93),
        ("sharh", 94),
        ("inshirah", 94),
        ("alam nashrah", 94),
        ("teen", 95),
        ("bayyina", 98),
        ("zalzala", 99),
        ("qaria", 101),
        ("kauthar", 108),
        ("kafiroon", 109),
        ("lahab", 111),
        ("ikhlaas", 112),
        ("ihlas", 112),
        ("felak", 113),
        ("naas", 114),
        // Alternate names (`data/searchAliases.ts` `SURAH_ALIASES`).
        ("Al-Hamd", 1),
        ("Umm al-Kitab", 1),
        ("The Opening", 1),
        ("الحمد", 1),
        ("أم الكتاب", 1),
        ("بني إسرائيل", 17),
        ("Al-Ambiya", 21),
        ("المؤمن", 40),
        ("Ha-Mim Sajdah", 41),
        ("حم السجدة", 41),
        ("Al-Jasiya", 45),
        ("Al-Qital", 47),
        ("القتال", 47),
        ("Az-Zariyat", 51),
        ("Al-Waqiya", 56),
        ("Tabarak", 67),
        ("تبارك", 67),
        ("Al-Mudassir", 74),
        ("Al-Muddassir", 74),
        ("الدهر", 76),
        ("Amma", 78),
        ("عم", 78),
        ("Ad-Dhuha", 93),
        ("Az-Zuha", 93),
        ("الانشراح", 94),
        ("Iqra", 96),
        ("اقرأ", 96),
        ("At-Takasur", 102),
        ("Al-Kausar", 108),
        ("Al-Kawsar", 108),
        ("Tabbat", 111),
        ("اللهب", 111),
        ("تبت", 111),
        ("At-Tawhid", 112),
        ("التوحيد", 112),
    ];

    for &(alias, id) in EXTRA_ALIASES {
        insert_surah_name(&mut map, alias, id);
    }

    map
}

/// Resolves a surah name or transliteration (Arabic or Latin) to its 1-based ID (`1..=114`).
pub fn resolve_surah_by_name(name: &str) -> Option<u16> {
    let key = to_search_key(name);
    if key.is_empty() {
        return None;
    }
    // The typed article may be spelled differently from the catalogue's
    // ("al rahman" for "Ar-Rahman"), so it is dropped when the full name misses.
    lookup_surah_key(&key)
        .or_else(|| lookup_surah_key(without_latin_article(&key)?))
        .or_else(|| {
            // Joined to the name: "alwaqia", "adduha".
            LATIN_ARTICLES
                .iter()
                .filter_map(|article| key.strip_prefix(article))
                .find_map(lookup_surah_key)
        })
}

fn lookup_surah_key(key: &str) -> Option<u16> {
    SURAH_NAME_INDEX
        .get(key)
        .or_else(|| SURAH_NAME_INDEX.get(&key.replace(' ', "")))
        .copied()
}

/// Parses a multi-language Mushaf navigation command (e.g. `"2:255"`, `"juz 30"`,
/// `"para 30"`, `"cüz 30"`, `"صفحة 50"`, `"سورة البقرة"`, `"sourate 18"`,
/// `"পারা ৩০"`, `"halaman 10"`).
///
/// Accepts page numbers `1..=604` across all Mushaf layouts.
/// Use [`parse_navigation_command_for_script`] to enforce a specific [`MushafScript`]'s page limit.
pub fn parse_navigation_command(input: &str) -> Option<NavigationCommand> {
    parse_navigation_command_with_max_page(input, INDOPAK_TOTAL_PAGES, &hafs_verse)
}

/// Parses a multi-language Mushaf navigation command enforcing `script`'s
/// exact maximum page number (`604`).
pub fn parse_navigation_command_for_script(
    input: &str,
    script: MushafScript,
) -> Option<NavigationCommand> {
    parse_navigation_command_with_max_page(input, script.total_pages(), &hafs_verse)
}

/// Reads a typed surah and ayah, returning the Hafs key of the verse they name, or `None` when
/// there is no such verse.
pub type VerseResolver<'a> = dyn Fn(u16, u16) -> Option<VerseKey> + 'a;

/// [`parse_navigation_command`] with every typed verse number read by `verse_at`, for a reader
/// whose verses are not numbered as Hafs numbers them. A verse nickname stays its Hafs verse.
pub fn parse_navigation_command_with(
    input: &str,
    script: Option<MushafScript>,
    verse_at: &VerseResolver<'_>,
) -> Option<NavigationCommand> {
    let max_page = script.map_or(INDOPAK_TOTAL_PAGES, MushafScript::total_pages);
    parse_navigation_command_with_max_page(input, max_page, verse_at)
}

fn hafs_verse(surah: u16, ayah: u16) -> Option<VerseKey> {
    VerseKey::new(surah, ayah).ok()
}

fn parse_navigation_command_with_max_page(
    input: &str,
    max_page: u16,
    verse_at: &VerseResolver<'_>,
) -> Option<NavigationCommand> {
    let norm = normalize_search_text(input);
    if norm.is_empty() {
        return None;
    }

    // 1. Direct verse coordinate: "2:255", "2 : 255", "2/255".
    if let Some(verse) = parse_verse_coordinate(&norm, verse_at) {
        return Some(NavigationCommand::Verse(verse));
    }

    // 2. Well-known verse nicknames (Ayat al-Kursi).
    let key = to_search_key(&norm);
    if matches!(
        key.as_str(),
        "ayatul kursi" | "ayat al kursi" | "ayat kursi" | "ايه الكرسي" | "ايت الكرسي"
    ) {
        return Some(NavigationCommand::Verse(VerseKey {
            surah: 2,
            ayah: 255,
        }));
    }

    // 3. Explicit page command across languages ("page 50", "صفحة 50", "halaman 10", "পৃষ্ঠা ৫০").
    if let Some(num) = match_prefixed_number(&norm, PAGE_KEYWORDS) {
        return if (1..=max_page).contains(&num) {
            Some(NavigationCommand::Page(num))
        } else {
            None
        };
    }

    // 4. Named Juz shortcuts ("juz amma", "cüz amme", "جزء عم", "পারা আম্মা", "juz tabarak").
    if let Some(juz) = match_named_juz(&key) {
        return Some(NavigationCommand::Juz(juz));
    }

    // 5. Explicit Juz command ("juz 30", "para 30", "cüz 30", "পারা ৩০", "جزء ٣٠").
    if let Some(num) = match_prefixed_number(&norm, JUZ_KEYWORDS) {
        return if num >= 1 && num <= u16::from(TOTAL_JUZ) {
            Some(NavigationCommand::Juz(num as u8))
        } else {
            None
        };
    }

    // 6. Explicit Hizb command ("hizb 60", "حزب ٦٠").
    if let Some(num) = match_prefixed_number(&norm, HIZB_KEYWORDS) {
        return if num >= 1 && num <= u16::from(TOTAL_HIZB) {
            Some(NavigationCommand::Hizb(num as u8))
        } else {
            None
        };
    }

    // 7. Explicit Ayah command ("ayah 2:255", "ayah 255", "آية ٢٥٥", "verset 18").
    if let Some(rest) = strip_keyword_prefix(&norm, AYAH_KEYWORDS) {
        if let Some(verse) = parse_verse_coordinate(rest, verse_at) {
            return Some(NavigationCommand::Verse(verse));
        }
        if let Ok(ayah) = rest.parse::<u16>() {
            return if (1..=MAX_AYAH_IN_ANY_SURAH).contains(&ayah) {
                Some(NavigationCommand::AyahInCurrentSurah(ayah))
            } else {
                None
            };
        }
    }

    // 8. Explicit Surah command ("sourate 18", "سورة البقرة", "surah 2 ayah 255", "سورة البقرة 255").
    if let Some(rest) = strip_keyword_prefix(&norm, SURAH_KEYWORDS) {
        return parse_surah_target(rest, verse_at);
    }

    // 8b. Suffixed Surah command ("yasin surah", "bakara suresi", "fatiha suresi").
    if let Some(prefix) = strip_keyword_suffix(&norm, SURAH_KEYWORDS) {
        return parse_surah_target(prefix, verse_at);
    }

    // 9. Bare "<surah-name> <ayah>" or "<surah-name> ayah <ayah>" (e.g. "al-baqarah 255", "البقرة ٢٥٥").
    if let Some(cmd) = parse_surah_and_optional_ayah(&norm, verse_at) {
        return Some(cmd);
    }

    None
}

fn parse_verse_coordinate(text: &str, verse_at: &VerseResolver<'_>) -> Option<VerseKey> {
    let (left, right) = text.split_once(':').or_else(|| text.split_once('/'))?;
    let s_str = left.trim();
    let a_str = right.trim();
    if s_str.is_empty()
        || a_str.is_empty()
        || !s_str.bytes().all(|b| b.is_ascii_digit())
        || !a_str.bytes().all(|b| b.is_ascii_digit())
    {
        return None;
    }
    let surah = s_str.parse::<u16>().ok()?;
    let ayah = a_str.parse::<u16>().ok()?;
    verse_at(surah, ayah)
}

/// Strips a leading keyword from `keywords` when followed by whitespace, digits,
/// or a punctuation separator (e.g. `"page 50"`, `"page50"`, `"muka surat 10"`).
fn strip_keyword_prefix<'a>(text: &'a str, keywords: &[&str]) -> Option<&'a str> {
    for &kw in keywords {
        if let Some(rest) = text.strip_prefix(kw) {
            let trimmed = rest.trim_start();
            if trimmed.is_empty() {
                continue;
            }
            // Require a boundary: either whitespace existed after keyword or the
            // next character is a digit (supporting compact `"p50"`, `"j30"`, `"ص50"`).
            let had_separator = rest.len() != trimmed.len();
            let starts_with_digit = trimmed.bytes().next().is_some_and(|b| b.is_ascii_digit());
            if had_separator || starts_with_digit {
                return Some(trimmed);
            }
        }
    }
    None
}

fn strip_keyword_suffix<'a>(text: &'a str, keywords: &[&str]) -> Option<&'a str> {
    for &kw in keywords {
        if let Some(prefix) = text.strip_suffix(kw) {
            let trimmed = prefix.trim_end();
            if !trimmed.is_empty() && prefix.len() != trimmed.len() {
                return Some(trimmed);
            }
        }
    }
    None
}

fn match_prefixed_number(text: &str, keywords: &[&str]) -> Option<u16> {
    let rest = strip_keyword_prefix(text, keywords)?;
    let rest = strip_optional_link_word(rest);
    if !rest.is_empty() && rest.bytes().all(|b| b.is_ascii_digit()) {
        rest.parse::<u16>().ok()
    } else {
        None
    }
}

fn strip_optional_link_word(text: &str) -> &str {
    let trimmed = text.trim_start_matches([':', '#', '-', '.']).trim_start();
    for &link in SURAH_LINK_WORDS {
        if let Some(after) = trimmed.strip_prefix(link) {
            let next = after.trim_start();
            if after.len() != next.len() && !next.is_empty() {
                return next;
            }
        }
    }
    trimmed
}

fn match_named_juz(key: &str) -> Option<u8> {
    match key {
        "amma"
        | "amme"
        | "juz amma"
        | "para amma"
        | "cuz amme"
        | "عم"
        | "جز عم"
        | "باره عم"
        | "পারা আম্মা" => Some(30),
        "tabarak" | "juz tabarak" | "para tabarak" | "تبارك" | "جز تبارك" | "باره تبارك" => {
            Some(29)
        }
        _ => None,
    }
}

fn parse_surah_target(raw_rest: &str, verse_at: &VerseResolver<'_>) -> Option<NavigationCommand> {
    let rest = strip_optional_link_word(raw_rest);
    if rest.is_empty() {
        return None;
    }

    // "surah 2:255"
    if let Some(verse) = parse_verse_coordinate(rest, verse_at) {
        return Some(NavigationCommand::Verse(verse));
    }

    // "surah 18" / "sourate 18"
    if rest.bytes().all(|b| b.is_ascii_digit()) {
        let num = rest.parse::<u16>().ok()?;
        return if (1..=TOTAL_SURAHS).contains(&num) {
            Some(NavigationCommand::Surah(num))
        } else {
            None
        };
    }

    // "surah 2 ayah 255" / "surah 2 255"
    let tokens: Vec<&str> = rest.split_whitespace().collect();
    if let Some(&first) = tokens.first()
        && first.bytes().all(|b| b.is_ascii_digit())
    {
        let surah_num = first.parse::<u16>().ok()?;
        if let Some(ayah_num) = parse_trailing_ayah(&tokens[1..]) {
            return verse_at(surah_num, ayah_num).map(NavigationCommand::Verse);
        }
    }

    parse_surah_and_optional_ayah(rest, verse_at)
}

fn parse_surah_and_optional_ayah(
    text: &str,
    verse_at: &VerseResolver<'_>,
) -> Option<NavigationCommand> {
    // First try full text as a surah name ("سورة البقرة" -> rest "البقره", or bare "Al-Baqarah").
    if let Some(surah_id) = resolve_surah_by_name(text) {
        return Some(NavigationCommand::Surah(surah_id));
    }

    if let Some(verse) = parse_named_verse_coordinate(text, verse_at) {
        return Some(NavigationCommand::Verse(verse));
    }

    // Next try `<surah-name> [ayah-keyword] <ayah-number>` (e.g. "البقرة 255", "al-baqarah ayah 255").
    let tokens: Vec<&str> = text.split_whitespace().collect();
    if tokens.len() >= 2 {
        // Case A: `<surah-name> <ayah>`
        if let Some(&last) = tokens.last()
            && last.bytes().all(|b| b.is_ascii_digit())
            && let Ok(ayah_num) = last.parse::<u16>()
        {
            // Check if penultimate token is an ayah keyword ("البقرة آية 255").
            let name_end = if tokens.len() >= 3
                && tokens
                    .get(tokens.len() - 2)
                    .is_some_and(|&kw| AYAH_KEYWORDS.contains(&kw))
            {
                tokens.len() - 2
            } else {
                tokens.len() - 1
            };
            let name_part = tokens[..name_end].join(" ");
            if let Some(surah_id) = resolve_surah_by_name(&name_part) {
                return verse_at(surah_id, ayah_num).map(NavigationCommand::Verse);
            }
        }
    }

    None
}

/// Parses `"<surah-name>:<ayah>"` and `"<surah-name> <surah>:<ayah>"`, the latter
/// only when the name and the number are the same surah.
fn parse_named_verse_coordinate(text: &str, verse_at: &VerseResolver<'_>) -> Option<VerseKey> {
    let (left, ayah) = text.rsplit_once(':')?;
    let ayah = ayah.trim();
    if !ayah.bytes().all(|b| b.is_ascii_digit()) {
        return None;
    }
    let ayah = ayah.parse::<u16>().ok()?;
    let left = left.trim_end();
    let surah = resolve_surah_by_name(left).or_else(|| {
        let (name, number) = left.rsplit_once(' ')?;
        let number = number.parse::<u16>().ok()?;
        resolve_surah_by_name(name).filter(|&id| id == number)
    })?;
    verse_at(surah, ayah)
}

fn parse_trailing_ayah(tail: &[&str]) -> Option<u16> {
    match tail {
        [num] if num.bytes().all(|b| b.is_ascii_digit()) => num.parse::<u16>().ok(),
        [kw, num] if AYAH_KEYWORDS.contains(kw) && num.bytes().all(|b| b.is_ascii_digit()) => {
            num.parse::<u16>().ok()
        }
        _ => None,
    }
}

// ── Unicode Normalization Helpers (shared with `bayaan-db`) ─────────────────

/// Returns the Unicode NFC (Canonical Decomposition followed by Canonical Composition)
/// form of `input`, matching JavaScript `String.prototype.normalize('NFC')`.
pub fn unicode_nfc(input: &str) -> String {
    input.nfc().collect()
}

/// Returns the Unicode NFKC (Compatibility Decomposition followed by Canonical Composition)
/// form of `input`, matching JavaScript `String.prototype.normalize('NFKC')`.
pub fn unicode_nfkc(input: &str) -> String {
    input.nfkc().collect()
}

/// Returns the Unicode NFD (Canonical Decomposition) form of `input`, matching
/// JavaScript `String.prototype.normalize('NFD')`.
pub fn unicode_nfd(input: &str) -> String {
    input.nfd().collect()
}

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

/// Maps keystrokes typed on the wrong keyboard layout (Standard Arabic 101 <-> US QWERTY),
/// matching `utils/search/keyboardLayout.ts` `swapKeyboardLayout`.
///
/// Returns `None` when fewer than 3 non-whitespace characters are present, or when the
/// query contains neither or both scripts.
pub fn swap_keyboard_layout(query: &str) -> Option<String> {
    let text = query.trim().to_lowercase();
    let non_ws = text.chars().filter(|c| !c.is_whitespace()).count();
    if non_ws < 3 {
        return None;
    }
    let has_arabic = text.chars().any(|c| matches!(c, '\u{0600}'..='\u{06FF}'));
    let has_latin = text.chars().any(|c| c.is_ascii_alphabetic());
    if has_arabic == has_latin {
        return None;
    }

    let mut out = String::with_capacity(text.len() * 2);
    if has_arabic {
        for ch in text.chars() {
            if let Some(mapped) = arabic_to_latin_key(ch) {
                out.push(mapped);
            } else {
                out.push(ch);
            }
        }
    } else {
        for ch in text.chars() {
            if let Some(mapped) = latin_to_arabic_key(ch) {
                out.push_str(mapped);
            } else {
                out.push(ch);
            }
        }
    }
    Some(out)
}

const fn latin_to_arabic_key(ch: char) -> Option<&'static str> {
    match ch {
        '`' => Some("ذ"),
        'q' => Some("ض"),
        'w' => Some("ص"),
        'e' => Some("ث"),
        'r' => Some("ق"),
        't' => Some("ف"),
        'y' => Some("غ"),
        'u' => Some("ع"),
        'i' => Some("ه"),
        'o' => Some("خ"),
        'p' => Some("ح"),
        '[' => Some("ج"),
        ']' => Some("د"),
        'a' => Some("ش"),
        's' => Some("س"),
        'd' => Some("ي"),
        'f' => Some("ب"),
        'g' => Some("ل"),
        'h' => Some("ا"),
        'j' => Some("ت"),
        'k' => Some("ن"),
        'l' => Some("م"),
        ';' => Some("ك"),
        '\'' => Some("ط"),
        'z' => Some("ئ"),
        'x' => Some("ء"),
        'c' => Some("ؤ"),
        'v' => Some("ر"),
        'b' => Some("لا"),
        'n' => Some("ى"),
        'm' => Some("ة"),
        ',' => Some("و"),
        '.' => Some("ز"),
        '/' => Some("ظ"),
        _ => None,
    }
}

const fn arabic_to_latin_key(ch: char) -> Option<char> {
    match ch {
        'ذ' => Some('`'),
        'ض' => Some('q'),
        'ص' => Some('w'),
        'ث' => Some('e'),
        'ق' => Some('r'),
        'ف' => Some('t'),
        'غ' => Some('y'),
        'ع' => Some('u'),
        'ه' => Some('i'),
        'خ' => Some('o'),
        'ح' => Some('p'),
        'ج' => Some('['),
        'د' => Some(']'),
        'ش' => Some('a'),
        'س' => Some('s'),
        'ي' => Some('d'),
        'ب' => Some('f'),
        'ل' => Some('g'),
        'ا' => Some('h'),
        'ت' => Some('j'),
        'ن' => Some('k'),
        'م' => Some('l'),
        'ك' => Some(';'),
        'ط' => Some('\''),
        'ئ' => Some('z'),
        'ء' => Some('x'),
        'ؤ' => Some('c'),
        'ر' => Some('v'),
        'ى' => Some('n'),
        'ة' => Some('m'),
        'و' => Some(','),
        'ز' => Some('.'),
        'ظ' => Some('/'),
        _ => None,
    }
}

/// Optimal-string-alignment Damerau-Levenshtein distance with early exit,
/// matching `utils/search/fuzzy.ts` `damerauLevenshtein`.
///
/// Returns `max + 1` as soon as the edit distance is known to exceed `max`.
pub fn damerau_levenshtein(a: &str, b: &str, max: usize) -> usize {
    let a_chars: Vec<char> = a.chars().collect();
    let b_chars: Vec<char> = b.chars().collect();
    let a_len = a_chars.len();
    let b_len = b_chars.len();
    if a_len.abs_diff(b_len) > max {
        return max.saturating_add(1);
    }

    let mut rows = vec![vec![0usize; b_len + 1]; a_len + 1];
    for (i, row) in rows.iter_mut().enumerate() {
        row[0] = i;
    }
    for (j, cell) in rows[0].iter_mut().enumerate() {
        *cell = j;
    }

    for i in 1..=a_len {
        let mut row_min = usize::MAX;
        for j in 1..=b_len {
            let cost = usize::from(a_chars[i - 1] != b_chars[j - 1]);
            let mut value = (rows[i - 1][j] + 1)
                .min(rows[i][j - 1] + 1)
                .min(rows[i - 1][j - 1] + cost);
            if i > 1
                && j > 1
                && a_chars[i - 1] == b_chars[j - 2]
                && a_chars[i - 2] == b_chars[j - 1]
            {
                value = value.min(rows[i - 2][j - 2] + 1);
            }
            rows[i][j] = value;
            row_min = row_min.min(value);
        }
        if row_min > max {
            return max.saturating_add(1);
        }
    }

    rows[a_len][b_len]
}

/// Typo edit budget per query token length (`utils/search/fuzzy.ts` `maxEditsFor`):
/// `< 4 -> 0`, `4..=6 -> 1`, `>= 7 -> 2`.
#[inline]
pub const fn max_edits_for(length: usize) -> usize {
    if length < 4 {
        0
    } else if length < 7 {
        1
    } else {
        2
    }
}
