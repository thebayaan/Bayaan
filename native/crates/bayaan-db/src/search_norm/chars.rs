//! Arabic character predicates and letter folding.

// ── Character Predicates ────────────────────────────────────────────────────

/// Matches `ARABIC_MARKS` from `utils/search/normalize.ts`:
/// `[\u034f\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06ed\u08d3-\u08ff\u0640]`.
#[inline]
pub(super) fn is_arabic_mark(c: char) -> bool {
    matches!(
        c,
        '\u{034F}'
            | '\u{0610}'..='\u{061A}'
            | '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{06D6}'..='\u{06ED}'
            | '\u{08D3}'..='\u{08FF}'
            | '\u{0640}'
    )
}

/// Exact Unicode `\p{M}` (General Category `Mn`/`Mc`/`Me`) for Arabic, Quranic, and Latin marks.
///
/// Crucially excludes `Lm` modifier letters (`\u{0640}` tatweel, `\u{06E5}` small waw,
/// `\u{06E6}` small yeh), `Cf` (`\u{06DD}`, `\u{08E2}`), and `So` (`\u{06DE}`, `\u{06E9}`).
#[inline]
pub(super) fn is_unicode_mark(c: char) -> bool {
    matches!(
        c,
        '\u{0300}'..='\u{036F}'
            | '\u{0610}'..='\u{061A}'
            | '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{06D6}'..='\u{06DC}'
            | '\u{06DF}'..='\u{06E4}'
            | '\u{06E7}'..='\u{06E8}'
            | '\u{06EA}'..='\u{06ED}'
            | '\u{08D3}'..='\u{08E1}'
            | '\u{08E3}'..='\u{08FF}'
    )
}

/// Exact Unicode `\p{L}` (excludes combining marks such as `U+0670` that carry `Other_Alphabetic`).
#[inline]
pub(super) fn is_unicode_letter(c: char) -> bool {
    c.is_alphabetic() && !is_unicode_mark(c)
}

#[inline]
pub(super) fn is_harakah(c: char) -> bool {
    matches!(c, '\u{064B}'..='\u{0652}')
}

#[inline]
pub(super) fn is_arabic_letter(c: char) -> bool {
    matches!(
        c,
        '\u{0621}'..='\u{063A}'
            | '\u{0641}'..='\u{064A}'
            | '\u{0671}'
            | '\u{06A9}'
            | '\u{06BE}'
            | '\u{06C0}'..='\u{06C3}'
            | '\u{06CC}'
            | '\u{06D0}'
            | '\u{06D2}'
            | '\u{06D5}'
    )
}

#[inline]
pub(super) fn is_hamza_char(c: char) -> bool {
    matches!(c, '\u{0621}'..='\u{0626}' | '\u{0654}' | '\u{0655}')
}

#[inline]
pub(super) fn is_bidi_or_zero_width(c: char) -> bool {
    matches!(
        c,
        '\u{200B}'..='\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}' | '\u{FEFF}'
    )
}

#[inline]
pub(super) fn is_verse_end_digit(c: char) -> bool {
    c.is_ascii_digit() || matches!(c, '\u{0660}'..='\u{0669}' | '\u{06F0}'..='\u{06F9}')
}

#[inline]
pub(super) fn fold_arabic_char(c: char) -> char {
    match c {
        'أ' | 'إ' | 'آ' | 'ٱ' => 'ا',
        'ى' | 'ی' | 'ے' | 'ې' => 'ي',
        'ک' => 'ك',
        'ة' | 'ہ' | 'ھ' | 'ە' | 'ۀ' | 'ۂ' | 'ۃ' => 'ه',
        other => other,
    }
}

/// Folds Arabic letter variants (`أ إ آ ٱ -> ا`, `ى ی ے ې -> ي`, `ک -> ك`, `ة ہ ھ ە ۀ ۂ ۃ -> ه`).
pub fn fold_arabic_letters(text: &str) -> String {
    text.chars().map(fold_arabic_char).collect()
}

/// Folds hamza carriers (`ؤ -> و`, `ئ -> ي`, `ء` removed).
pub fn fold_hamza_carriers(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            'ؤ' => out.push('و'),
            'ئ' => out.push('ي'),
            'ء' => {}
            other => out.push(other),
        }
    }
    out
}

/// Returns `true` when `form` is a non-empty folded Quran index spelling
/// (`^[\u0627\u0628\u062A-\u063A\u0641-\u0648\u064A]+$`).
pub fn is_folded_form(form: &str) -> bool {
    !form.is_empty() && form.chars().all(|c| {
        matches!(
            c,
            '\u{0627}' | '\u{0628}' | '\u{062A}'..='\u{063A}' | '\u{0641}'..='\u{0648}' | '\u{064A}'
        )
    })
}

/// Returns `true` for a Digital Khatt verse-marker slot (`۝١`).
pub fn is_verse_marker(slot_text: &str) -> bool {
    slot_text.starts_with('\u{06DD}')
}

/// Strips `ARABIC_MARKS`, applies `foldArabicLetters` + `foldHamzaCarriers`, and removes whitespace.
pub(super) fn fold_spelling(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for c in text.chars() {
        if is_arabic_mark(c) || c.is_whitespace() {
            continue;
        }
        match fold_arabic_char(c) {
            'ؤ' => out.push('و'),
            'ئ' => out.push('ي'),
            'ء' => {}
            other => out.push(other),
        }
    }
    out
}
