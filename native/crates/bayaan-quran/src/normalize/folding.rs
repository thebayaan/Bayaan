//! Arabic-script and digit folding, and diacritic stripping.

use unicode_normalization::UnicodeNormalization;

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
pub(super) fn push_folded_char(out: &mut String, ch: char) {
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
