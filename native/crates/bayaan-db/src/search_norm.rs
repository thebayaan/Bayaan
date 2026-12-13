//! Pure Arabic text normalizer (v3 parity with `quran-search-v1.db`),
//! Digital Khatt word spelling & seated-hamza engine, Quran search query parser,
//! and root candidate expansion.
//!
//! 1:1 Rust port of `origin/develop` `utils/search/quranText.ts` (normalizer v3).

use std::collections::HashMap;

use bayaan_quran::normalize::{swap_keyboard_layout, unicode_nfc, unicode_nfkc};
use serde::{Deserialize, Serialize};

/// Maximum number of tokens retained in a parsed Quran search query.
pub const QURAN_QUERY_MAX_TOKENS: usize = 24;
/// Maximum number of folded letters retained across all query tokens.
pub const QURAN_QUERY_MAX_LENGTH: usize = 200;
const QURAN_QUERY_INPUT_LIMIT: usize = 2000;

/// The 14 al-Muqatta'at surah openings (folded).
pub const QURAN_OPENINGS: &[&str] = &[
    "الم",
    "المص",
    "الر",
    "المر",
    "كهيعص",
    "طه",
    "طسم",
    "طس",
    "يس",
    "ص",
    "حم",
    "عسق",
    "ق",
    "ن",
];

/// Match tier constants matching `utils/search/quranText.ts` `QURAN_TIER`.
pub const QURAN_TIER_WITHOUT_ARTICLE: u8 = 1;
pub const QURAN_TIER_WITHOUT_PROCLITICS: u8 = 2;
pub const QURAN_TIER_FULL: u8 = 3;

/// One parsed Quran search query token (`utils/search/quranText.ts` `QuranQueryToken`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuranQueryToken {
    /// Folded keys to look up: the token as typed first, followed by keys with hamza seats omitted.
    pub keys: Vec<String>,
    /// Case-ending alternate hamza-seat keys (e.g. `أهوائهم` -> `أهواءهم`, `أهواؤهم`).
    pub case_keys: Vec<String>,
    /// True when the token was typed with a hamza (only words with a hamza match).
    pub needs_hamza: bool,
    /// True for a surah opening (al-Muqatta'at) typed as spaced letters or pasted with maddah.
    pub opening: bool,
    /// True for the first word after a pasted verse number (`۝٢`, `﴿٢﴾`, `(2)`).
    pub ayah_start: bool,
    /// True for the last word before a pasted verse number (matches whole words only).
    pub ayah_end: bool,
}

impl QuranQueryToken {
    /// Returns `keys` followed by `case_keys`.
    pub fn all_keys(&self) -> Vec<String> {
        let mut out = Vec::with_capacity(self.keys.len() + self.case_keys.len());
        out.extend(self.keys.iter().cloned());
        out.extend(self.case_keys.iter().cloned());
        out
    }
}

/// Result of parsing a free-form query for Quran text/root search
/// (`utils/search/quranText.ts` `ParsedQuranQuery`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ParsedQuranQuery {
    /// Not a Quran query (empty, contains digits outside verse markers, or no Arabic letters).
    None,
    /// Root query (`root:رحم`, `جذر: ر ح م`, or 3-4 spaced letters matching a known root).
    Root { letters: String, explicit: bool },
    /// Arabic text / phrase / opening query with optional 3-4 letter single-word root hint.
    Text {
        tokens: Vec<QuranQueryToken>,
        root_letters: Option<String>,
    },
}

/// Folded spellings of a single Digital Khatt Uthmani word (`QuranWordSpellings`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuranWordSpellings {
    pub imlaei: String,
    pub alternates: Vec<String>,
    pub rasm: String,
    pub mixed: Vec<String>,
    pub has_hamza: bool,
}

impl QuranWordSpellings {
    /// Returns the sorted, deduplicated set of all non-empty folded spellings
    /// (`[imlaei, ...alternates, rasm, ...mixed]`).
    pub fn spelling_set(&self) -> Vec<String> {
        let mut out = Vec::new();
        for s in std::iter::once(&self.imlaei)
            .chain(self.alternates.iter())
            .chain(std::iter::once(&self.rasm))
            .chain(self.mixed.iter())
        {
            if !s.is_empty() && !out.contains(s) {
                out.push(s.clone());
            }
        }
        out.sort();
        out
    }
}

/// Proclitic prefix types recorded by i'rab segmentation (`QuranProclitic`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum QuranProclitic {
    Wa,
    Fa,
    Bi,
    Li,
    Ka,
    Sa,
    Hamza,
    Ya,
    Ha,
    Ta,
}

impl QuranProclitic {
    const fn letters(self) -> &'static [char] {
        match self {
            Self::Wa => &['و'],
            Self::Fa => &['ف'],
            Self::Bi => &['ب'],
            Self::Li => &['ل'],
            Self::Ka => &['ك'],
            Self::Sa => &['س'],
            Self::Ta => &['ت'],
            Self::Hamza => &['أ', 'إ', 'ء'],
            Self::Ya => &['ي'],
            Self::Ha => &['ه'],
        }
    }

    const fn with_alif(self) -> bool {
        matches!(self, Self::Ya | Self::Ha)
    }
}

/// Maps an Arabic i'rab proclitic label (`الواو`, `الفاء`, ...) to [`QuranProclitic`].
pub fn proclitic_of_irab_label(label: &str) -> Option<QuranProclitic> {
    match label {
        "الواو" => Some(QuranProclitic::Wa),
        "الفاء" => Some(QuranProclitic::Fa),
        "الباء" => Some(QuranProclitic::Bi),
        "اللام" => Some(QuranProclitic::Li),
        "الكاف" => Some(QuranProclitic::Ka),
        "الهمزة" => Some(QuranProclitic::Hamza),
        "السين" => Some(QuranProclitic::Sa),
        "يا" => Some(QuranProclitic::Ya),
        "ها" => Some(QuranProclitic::Ha),
        "التاء" => Some(QuranProclitic::Ta),
        _ => None,
    }
}

/// Optional i'rab morphological facts for a Quran word (`QuranWordMorph`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuranWordMorph {
    pub proclitics: Vec<QuranProclitic>,
    pub definite_by_article: bool,
    pub lemma: Option<String>,
    pub root: Option<String>,
}

/// One indexed search spelling of a Quran word (`QuranWordForm`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QuranWordForm {
    pub form: String,
    pub tier: u8,
    pub rasm_only: bool,
    pub has_hamza: bool,
    pub as_drawn: bool,
}

// ── Character Predicates ────────────────────────────────────────────────────

/// Matches `ARABIC_MARKS` from `utils/search/normalize.ts`:
/// `[\u034f\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06ed\u08d3-\u08ff\u0640]`.
#[inline]
fn is_arabic_mark(c: char) -> bool {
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
fn is_unicode_mark(c: char) -> bool {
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
fn is_unicode_letter(c: char) -> bool {
    c.is_alphabetic() && !is_unicode_mark(c)
}

#[inline]
fn is_harakah(c: char) -> bool {
    matches!(c, '\u{064B}'..='\u{0652}')
}

#[inline]
fn is_arabic_letter(c: char) -> bool {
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
fn is_hamza_char(c: char) -> bool {
    matches!(c, '\u{0621}'..='\u{0626}' | '\u{0654}' | '\u{0655}')
}

#[inline]
fn is_bidi_or_zero_width(c: char) -> bool {
    matches!(
        c,
        '\u{200B}'..='\u{200F}' | '\u{202A}'..='\u{202E}' | '\u{2066}'..='\u{2069}' | '\u{FEFF}'
    )
}

#[inline]
fn is_verse_end_digit(c: char) -> bool {
    c.is_ascii_digit() || matches!(c, '\u{0660}'..='\u{0669}' | '\u{06F0}'..='\u{06F9}')
}

#[inline]
fn fold_arabic_char(c: char) -> char {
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
fn fold_spelling(text: &str) -> String {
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

// ── Uthmani Preparation (`prepareDrawn` & `prepare`) ────────────────────────

/// Maddah removed -> Unicode NFC -> `VERSE_END` to space -> decorations removed ->
/// `FINAL_MAQSURA_DAGGER` (`ى([harakat]*)ٰ` at word end -> `ى$1`).
fn prepare_drawn(text: &str) -> String {
    let without_maddah: String = text.chars().filter(|&c| c != '\u{0653}').collect();
    let nfc = unicode_nfc(&without_maddah);

    // Replace VERSE_END (`\u06DD[digits]*`) with ' ' and strip DECORATIONS (`\u06DE`, `\u06E9`, `\u034F`).
    let chars: Vec<char> = nfc.chars().collect();
    let mut cleaned = Vec::with_capacity(chars.len());
    let mut i = 0;
    while i < chars.len() {
        let c = chars[i];
        if c == '\u{06DD}' {
            cleaned.push(' ');
            i += 1;
            while i < chars.len() && is_verse_end_digit(chars[i]) {
                i += 1;
            }
            continue;
        }
        if matches!(c, '\u{06DE}' | '\u{06E9}' | '\u{034F}') {
            i += 1;
            continue;
        }
        cleaned.push(c);
        i += 1;
    }

    // FINAL_MAQSURA_DAGGER: \u0649([\u064B-\u0652]*)\u0670(?=\p{M}*(?:[^\p{L}\p{M}]|$)) -> \u0649$1
    let mut out = String::with_capacity(nfc.len());
    let mut idx = 0;
    while idx < cleaned.len() {
        if cleaned[idx] == '\u{0649}' {
            let mut j = idx + 1;
            while j < cleaned.len() && is_harakah(cleaned[j]) {
                j += 1;
            }
            if j < cleaned.len() && cleaned[j] == '\u{0670}' {
                let mut k = j + 1;
                while k < cleaned.len() && is_unicode_mark(cleaned[k]) {
                    k += 1;
                }
                let at_word_end = k == cleaned.len()
                    || (!is_unicode_letter(cleaned[k]) && !is_unicode_mark(cleaned[k]));
                if at_word_end {
                    out.push('\u{0649}');
                    for &mc in &cleaned[idx + 1..j] {
                        out.push(mc);
                    }
                    idx = j + 1;
                    continue;
                }
            }
        }
        out.push(cleaned[idx]);
        idx += 1;
    }
    out
}

/// `prepare_drawn` plus doubling the single drawn lam in `ٱلَّيْل`, `ٱلَّٰتِي`/`ٱلَّٰٓـِٔي`,
/// and dual relatives `ٱلَّذَانِ`/`ٱلَّذَيْنِ`.
fn prepare_word(text: &str) -> String {
    let drawn = prepare_drawn(text);
    let chars: Vec<char> = drawn.chars().collect();
    let mut out = String::with_capacity(drawn.len() + 4);
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0671}' && i + 1 < chars.len() && chars[i + 1] == '\u{0644}' {
            let mut j = i + 2;
            let mut has_shadda = false;
            while j < chars.len() && is_harakah(chars[j]) {
                if chars[j] == '\u{0651}' {
                    has_shadda = true;
                }
                j += 1;
            }
            if has_shadda {
                // LAYL: ... ي [harakat]* ل
                let is_layl = j < chars.len() && chars[j] == '\u{064A}' && {
                    let mut k = j + 1;
                    while k < chars.len() && is_harakah(chars[k]) {
                        k += 1;
                    }
                    k < chars.len() && chars[k] == '\u{0644}'
                };
                // LAM_DAGGER: ... \u0670
                let is_lam_dagger = j < chars.len() && chars[j] == '\u{0670}';
                // DUAL_RELATIVE: ... ذَ (\u0630\u064E)
                let is_dual_rel =
                    j + 1 < chars.len() && chars[j] == '\u{0630}' && chars[j + 1] == '\u{064E}';
                if is_layl || is_lam_dagger || is_dual_rel {
                    out.push('\u{0671}');
                    out.push('\u{0644}');
                    out.push('\u{0644}');
                    i += 2;
                    continue;
                }
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

// ── Imla'i Base & Alternates ────────────────────────────────────────────────

fn replace_vocative(word: &str) -> String {
    let chars: Vec<char> = word.chars().collect();
    if chars.first() == Some(&'\u{064A}') {
        let mut j = 1;
        while j < chars.len() && is_harakah(chars[j]) {
            j += 1;
        }
        if j < chars.len() && chars[j] == '\u{0670}' {
            let mut out = String::with_capacity(word.len() + 2);
            out.push('\u{064A}');
            for &c in &chars[1..j] {
                out.push(c);
            }
            out.push('\u{0627}');
            for &c in &chars[j + 1..] {
                out.push(c);
            }
            return out;
        }
    }
    word.to_owned()
}

/// Spells out small Quranic letters (`ىٰ`, `وٰ`, `ۧ`, `ۨ`, `ۥ`/`ۦ` after non-`ه`) and drops silent yeh (`ي۟`).
fn imlaei_base_of(word: &str) -> String {
    // 1. MEDIAL_MAQSURA_DAGGER: \u0649([\u064B-\u0652]*)\u0670 -> \u0627$1
    let chars: Vec<char> = word.chars().collect();
    let mut step1 = Vec::with_capacity(chars.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0649}' {
            let mut j = i + 1;
            while j < chars.len() && is_harakah(chars[j]) {
                j += 1;
            }
            if j < chars.len() && chars[j] == '\u{0670}' {
                step1.push('\u{0627}');
                step1.extend_from_slice(&chars[i + 1..j]);
                i = j + 1;
                continue;
            }
        }
        step1.push(chars[i]);
        i += 1;
    }

    // 2. WAW_ALIF: \u0648\u0670(?:\u0627\u06DF)? -> \u0627
    // 3. SMALL_HIGH_YEH (\u06E7 -> \u064A), SMALL_HIGH_NOON (\u06E8 -> \u0646)
    let mut step2 = Vec::with_capacity(step1.len());
    let mut i = 0;
    while i < step1.len() {
        if step1[i] == '\u{0648}' && i + 1 < step1.len() && step1[i + 1] == '\u{0670}' {
            step2.push('\u{0627}');
            i += 2;
            if i + 1 < step1.len() && step1[i] == '\u{0627}' && step1[i + 1] == '\u{06DF}' {
                i += 2;
            }
            continue;
        }
        match step1[i] {
            '\u{06E7}' => step2.push('\u{064A}'),
            '\u{06E8}' => step2.push('\u{0646}'),
            c => step2.push(c),
        }
        i += 1;
    }

    // 4. SMALL_WAW_YEH: (\u0647\p{M}*)?([\u06E5\u06E6])
    let mut step3 = Vec::with_capacity(step2.len());
    let mut i = 0;
    while i < step2.len() {
        if step2[i] == '\u{0647}' {
            let mut j = i + 1;
            while j < step2.len() && is_unicode_mark(step2[j]) {
                j += 1;
            }
            if j < step2.len() && matches!(step2[j], '\u{06E5}' | '\u{06E6}') {
                step3.extend_from_slice(&step2[i..j]);
                i = j + 1;
                continue;
            }
        }
        match step2[i] {
            '\u{06E5}' => step3.push('\u{0648}'),
            '\u{06E6}' => step3.push('\u{064A}'),
            c => step3.push(c),
        }
        i += 1;
    }

    // 5. SILENT_YEH: \u064A\u06DF -> ""
    let mut out = String::with_capacity(word.len());
    let mut i = 0;
    while i < step3.len() {
        if step3[i] == '\u{064A}' && i + 1 < step3.len() && step3[i + 1] == '\u{06DF}' {
            i += 2;
            continue;
        }
        out.push(step3[i]);
        i += 1;
    }
    out
}

fn replace_final_waw_hamza(base: &str) -> Option<(String, String)> {
    // \u0624(\p{M}*)\u0627\u06DF(\p{M}*)$
    let chars: Vec<char> = base.chars().collect();
    let mut non_mark_end = chars.len();
    while non_mark_end > 0 && is_unicode_mark(chars[non_mark_end - 1]) {
        non_mark_end -= 1;
    }
    if non_mark_end == 0
        || chars[non_mark_end - 1] != '\u{0627}'
        || chars.get(non_mark_end) != Some(&'\u{06DF}')
    {
        return None;
    }
    let alif_pos = non_mark_end - 1;
    let m2_start = non_mark_end + 1;
    let mut m1_start = alif_pos;
    while m1_start > 0 && is_unicode_mark(chars[m1_start - 1]) {
        m1_start -= 1;
    }
    if m1_start == 0 || chars[m1_start - 1] != '\u{0624}' {
        return None;
    }
    let waw_pos = m1_start - 1;
    let prefix: String = chars[..waw_pos].iter().collect();
    let m1: String = chars[m1_start..alif_pos].iter().collect();
    let m2: String = chars[m2_start..].iter().collect();
    Some((
        format!("{prefix}\u{0623}{m1}{m2}"),
        format!("{prefix}\u{0621}{m1}{m2}"),
    ))
}

fn replace_final_silent_alif(base: &str) -> String {
    // \u0627\u06DF(\p{M}*)$ -> $1
    let chars: Vec<char> = base.chars().collect();
    let mut non_mark_end = chars.len();
    while non_mark_end > 0 && is_unicode_mark(chars[non_mark_end - 1]) {
        non_mark_end -= 1;
    }
    if non_mark_end >= 1
        && chars[non_mark_end - 1] == '\u{0627}'
        && chars.get(non_mark_end) == Some(&'\u{06DF}')
    {
        let mut out = String::with_capacity(base.len());
        out.extend(&chars[..non_mark_end - 1]);
        out.extend(&chars[non_mark_end + 1..]);
        out
    } else {
        base.to_owned()
    }
}

fn replace_medial_silent_alif(base: &str) -> String {
    // \u0627\u06DF(?=\p{M}*\p{L}) -> ""
    let chars: Vec<char> = base.chars().collect();
    let mut out = String::with_capacity(base.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0627}' && i + 1 < chars.len() && chars[i + 1] == '\u{06DF}' {
            let mut k = i + 2;
            while k < chars.len() && is_unicode_mark(chars[k]) {
                k += 1;
            }
            if k < chars.len() && is_unicode_letter(chars[k]) {
                i += 2;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

fn replace_final_hamza_alif(base: &str) -> String {
    // (\u0621\u064E|\u064E\u0654|\u0654\u064E)\u0627(\p{M}*)$ -> $1\u0649$2
    let chars: Vec<char> = base.chars().collect();
    let mut tail_end = chars.len();
    while tail_end > 0 && is_unicode_mark(chars[tail_end - 1]) {
        tail_end -= 1;
    }
    if tail_end >= 3 && chars[tail_end - 1] == '\u{0627}' {
        let pair = (chars[tail_end - 3], chars[tail_end - 2]);
        if matches!(
            pair,
            ('\u{0621}', '\u{064E}') | ('\u{064E}', '\u{0654}') | ('\u{0654}', '\u{064E}')
        ) {
            let mut out = String::with_capacity(base.len());
            out.extend(&chars[..tail_end - 1]);
            out.push('\u{0649}');
            out.extend(&chars[tail_end..]);
            return out;
        }
    }
    base.to_owned()
}

fn replace_final_hamza_waw(base: &str) -> String {
    // ((?:\u0621|\u0654)\p{M}*\u{0648})(\p{M}*)$ -> $1\u0627$2
    let chars: Vec<char> = base.chars().collect();
    let mut tail_end = chars.len();
    while tail_end > 0 && is_unicode_mark(chars[tail_end - 1]) {
        tail_end -= 1;
    }
    if tail_end >= 2 && chars[tail_end - 1] == '\u{0648}' {
        let mut pos = tail_end - 1;
        while pos > 0 && is_unicode_mark(chars[pos - 1]) {
            if chars[pos - 1] == '\u{0654}' {
                let mut out = String::with_capacity(base.len() + 2);
                out.extend(&chars[..tail_end]);
                out.push('\u{0627}');
                out.extend(&chars[tail_end..]);
                return out;
            }
            pos -= 1;
        }
        if pos > 0 && chars[pos - 1] == '\u{0621}' {
            let mut out = String::with_capacity(base.len() + 2);
            out.extend(&chars[..tail_end]);
            out.push('\u{0627}');
            out.extend(&chars[tail_end..]);
            return out;
        }
    }
    base.to_owned()
}

fn replace_saal_imperative(base: &str) -> String {
    // ^([\u0641\u0648]\p{M}*)(\u0633\u0652\u0640) -> $1\u0627$2
    let chars: Vec<char> = base.chars().collect();
    if chars
        .first()
        .is_some_and(|&c| matches!(c, '\u{0641}' | '\u{0648}'))
    {
        let mut j = 1;
        while j < chars.len() && is_unicode_mark(chars[j]) {
            j += 1;
        }
        if j + 2 < chars.len()
            && chars[j] == '\u{0633}'
            && chars[j + 1] == '\u{0652}'
            && chars[j + 2] == '\u{0640}'
        {
            let mut out = String::with_capacity(base.len() + 2);
            out.extend(&chars[..j]);
            out.push('\u{0627}');
            out.extend(&chars[j..]);
            return out;
        }
    }
    base.to_owned()
}

fn replace_final_seated_hamza_after_madd(base: &str) -> String {
    // ([\u0627\u0648])[\u0623\u0626](\p{M}*)$ -> $1\u0621$2
    let chars: Vec<char> = base.chars().collect();
    let mut tail_end = chars.len();
    while tail_end > 0 && is_unicode_mark(chars[tail_end - 1]) {
        tail_end -= 1;
    }
    if tail_end >= 2
        && matches!(chars[tail_end - 2], '\u{0627}' | '\u{0648}')
        && matches!(chars[tail_end - 1], '\u{0623}' | '\u{0626}')
    {
        let mut out = String::with_capacity(base.len());
        out.extend(&chars[..tail_end - 1]);
        out.push('\u{0621}');
        out.extend(&chars[tail_end..]);
        return out;
    }
    base.to_owned()
}

fn replace_sad_with_small_seen(base: &str) -> String {
    // \u0635(\p{M}*[\u06DC\u06E3]) -> \u0633$1 (global)
    let chars: Vec<char> = base.chars().collect();
    let mut out = String::with_capacity(base.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0635}' {
            let mut j = i + 1;
            let mut has_small_seen = false;
            while j < chars.len() && is_unicode_mark(chars[j]) {
                if matches!(chars[j], '\u{06DC}' | '\u{06E3}') {
                    has_small_seen = true;
                }
                j += 1;
            }
            if has_small_seen {
                out.push('\u{0633}');
                i += 1;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

fn replace_silent_waw(base: &str) -> String {
    // \u0648\u06DF(?!\p{M}*\u{0644}) -> "" (global)
    let chars: Vec<char> = base.chars().collect();
    let mut out = String::with_capacity(base.len());
    let mut i = 0;
    while i < chars.len() {
        if chars[i] == '\u{0648}' && i + 1 < chars.len() && chars[i + 1] == '\u{06DF}' {
            let mut k = i + 2;
            while k < chars.len() && is_unicode_mark(chars[k]) {
                k += 1;
            }
            if !(k < chars.len() && chars[k] == '\u{0644}') {
                i += 2;
                continue;
            }
        }
        out.push(chars[i]);
        i += 1;
    }
    out
}

fn replace_hamza_before_silent_yeh(word: &str) -> Option<String> {
    // \u0625(\p{M}*)\u064A\u06DF(?=\p{M}*\u{0647}) -> \u0626$1
    let chars: Vec<char> = word.chars().collect();
    for i in 0..chars.len() {
        if chars[i] == '\u{0625}' {
            let mut j = i + 1;
            while j < chars.len() && is_unicode_mark(chars[j]) {
                j += 1;
            }
            if j + 1 < chars.len() && chars[j] == '\u{064A}' && chars[j + 1] == '\u{06DF}' {
                let mut k = j + 2;
                while k < chars.len() && is_unicode_mark(chars[k]) {
                    k += 1;
                }
                if k < chars.len() && chars[k] == '\u{0647}' {
                    let mut out = String::with_capacity(word.len());
                    out.extend(&chars[..i]);
                    out.push('\u{0626}');
                    out.extend(&chars[i + 1..j]);
                    out.extend(&chars[j + 2..]);
                    return Some(out);
                }
            }
        }
    }
    None
}

fn imlaei_alternates(base: &str) -> Vec<String> {
    let mut out = Vec::new();
    let mut push = |alt: String| {
        if alt != base {
            out.push(alt);
        }
    };
    if let Some((a, b)) = replace_final_waw_hamza(base) {
        push(a);
        push(b);
    } else {
        push(replace_final_silent_alif(base));
    }
    push(replace_medial_silent_alif(base));
    push(replace_final_hamza_alif(base));
    push(replace_final_hamza_waw(base));
    push(replace_saal_imperative(base));
    push(replace_final_seated_hamza_after_madd(base));
    push(replace_sad_with_small_seen(base));
    push(replace_silent_waw(base));
    out
}

// ── Seated Hamza Engine (`utils/search/quranText.ts:182-347`) ───────────────

#[derive(Clone, Copy, PartialEq, Eq)]
enum Vowel {
    A,
    U,
    I,
}

impl Vowel {
    const fn seat(self) -> char {
        match self {
            Self::A => '\u{0623}',
            Self::U => '\u{0624}',
            Self::I => '\u{0626}',
        }
    }
}

#[derive(Clone)]
struct Unit {
    letter: char,
    marks: String,
}

fn units_of(word: &str) -> Vec<Unit> {
    let mut units: Vec<Unit> = Vec::new();
    for ch in word.chars() {
        if is_unicode_mark(ch)
            && let Some(last) = units.last_mut()
        {
            last.marks.push(ch);
        } else {
            units.push(Unit {
                letter: ch,
                marks: String::new(),
            });
        }
    }
    units
}

fn vowel_of(marks: &str) -> Option<Vowel> {
    if marks
        .chars()
        .any(|c| matches!(c, '\u{064D}' | '\u{0650}' | '\u{08F2}'))
    {
        return Some(Vowel::I);
    }
    if marks
        .chars()
        .any(|c| matches!(c, '\u{064C}' | '\u{064F}' | '\u{08F1}'))
    {
        return Some(Vowel::U);
    }
    if marks
        .chars()
        .any(|c| matches!(c, '\u{064B}' | '\u{064E}' | '\u{08F0}'))
    {
        return Some(Vowel::A);
    }
    None
}

fn is_unseated_hamza(unit: &Unit) -> bool {
    unit.letter == '\u{0621}'
        || (unit.letter == '\u{0640}'
            && unit
                .marks
                .chars()
                .any(|c| matches!(c, '\u{0654}' | '\u{0655}')))
}

const fn is_non_joining(c: char) -> bool {
    matches!(
        c,
        '\u{0621}'..='\u{0625}'
            | '\u{0627}'
            | '\u{0629}'
            | '\u{062F}'..='\u{0632}'
            | '\u{0648}'
            | '\u{0649}'
            | '\u{0671}'
    )
}

fn everyday_seats(units: &[Unit], i: usize) -> Vec<char> {
    let Some(unit) = units.get(i) else {
        return Vec::new();
    };
    let own = vowel_of(&unit.marks);
    let prev = if i > 0 { units.get(i - 1) } else { None };
    let next = units.get(i + 1);
    let alif_after =
        unit.marks.contains('\u{0670}') || next.is_some_and(|n| n.letter == '\u{0627}');

    let Some(prev) = prev else {
        if own == Some(Vowel::A) && alif_after {
            return Vec::new();
        }
        return vec![if own == Some(Vowel::I) {
            '\u{0625}'
        } else {
            '\u{0623}'
        }];
    };

    let before = vowel_of(&prev.marks);
    let long_alif = prev.letter == '\u{0627}' || prev.marks.contains('\u{0670}');
    let yeh = matches!(prev.letter, '\u{064A}' | '\u{0649}') && before.is_none();
    let waw = prev.letter == '\u{0648}' && before.is_none();
    let tanween_fath = unit
        .marks
        .chars()
        .any(|c| matches!(c, '\u{064B}' | '\u{08F0}'));
    let tanween_alif =
        tanween_fath && next.is_some_and(|n| n.letter == '\u{0627}') && i + 2 == units.len();

    if tanween_alif {
        if yeh {
            return vec![Vowel::I.seat()];
        }
        if let Some(b @ (Vowel::I | Vowel::U)) = before {
            return vec![b.seat()];
        }
        if before.is_none() && !long_alif && !waw {
            return if is_non_joining(prev.letter) {
                Vec::new()
            } else {
                vec![Vowel::I.seat()]
            };
        }
        return Vec::new();
    }

    if next.is_none() {
        if before.is_none() || long_alif || yeh || waw {
            return Vec::new();
        }
        return before.map_or_else(Vec::new, |b| vec![b.seat()]);
    }

    if i == 1
        && matches!(prev.letter, '\u{0628}' | '\u{0644}')
        && before == Some(Vowel::I)
        && own == Some(Vowel::A)
        && alif_after
    {
        return Vec::new();
    }

    if long_alif || waw {
        return match own {
            Some(v @ (Vowel::I | Vowel::U)) => vec![v.seat()],
            _ => Vec::new(),
        };
    }

    if yeh {
        return if own == Some(Vowel::A) && prev.marks.contains('\u{0652}') {
            vec![Vowel::I.seat(), Vowel::A.seat()]
        } else {
            vec![Vowel::I.seat()]
        };
    }

    let strongest = if before == Some(Vowel::I) || own == Some(Vowel::I) {
        Some(Vowel::I)
    } else if before == Some(Vowel::U) || own == Some(Vowel::U) {
        Some(Vowel::U)
    } else if before == Some(Vowel::A) || own == Some(Vowel::A) {
        Some(Vowel::A)
    } else {
        None
    };

    let Some(strongest) = strongest else {
        return Vec::new();
    };
    if strongest == Vowel::A && alif_after {
        return Vec::new();
    }

    let seat = strongest.seat();
    if i == 1 && prev.letter == '\u{0623}' && before == Some(Vowel::A) {
        let first = if own == Some(Vowel::I) {
            '\u{0625}'
        } else {
            '\u{0623}'
        };
        if first == seat {
            return vec![seat];
        }
        return vec![seat, first];
    }
    vec![seat]
}

/// Returns `word` with each hamza drawn on the line or on a tatweel placed on its
/// everyday seat (`يَسْـَٔلُونَكَ -> يَسْأَلُونَكَ`), at most 4 spellings.
pub fn seated_hamzas(word: &str) -> Vec<String> {
    let units = units_of(word);
    let mut spellings: Vec<Vec<Unit>> = vec![units.clone()];

    for (i, unit) in units.iter().enumerate() {
        if !is_unseated_hamza(unit) {
            continue;
        }
        let seats = everyday_seats(&units, i);
        if seats.is_empty() {
            continue;
        }
        let marks: String = unit
            .marks
            .chars()
            .filter(|&c| !matches!(c, '\u{0654}' | '\u{0655}'))
            .collect();
        let mut next_spellings = Vec::new();
        for spelling in &spellings {
            for &seat in &seats {
                if next_spellings.len() >= 4 {
                    break;
                }
                let mut copy = spelling.clone();
                copy[i] = Unit {
                    letter: seat,
                    marks: marks.clone(),
                };
                next_spellings.push(copy);
            }
            if next_spellings.len() >= 4 {
                break;
            }
        }
        spellings = next_spellings;
    }

    let mut out = Vec::new();
    for spelling in spellings {
        let mut text = String::with_capacity(word.len());
        for u in spelling {
            text.push(u.letter);
            text.push_str(&u.marks);
        }
        if text != word && !out.contains(&text) {
            out.push(text);
        }
    }
    out
}

// ── Spellings & Word Forms (`quranWordSpellings`, `quranWordForms`) ─────────

struct Spellings {
    imlaei: String,
    alternates: Vec<String>,
    rasm: String,
    mixed: Vec<String>,
}

fn spellings_of(prepared: &str) -> Spellings {
    let word = replace_vocative(prepared.trim());
    let imlaei_base = imlaei_base_of(&word);
    let imlaei = fold_spelling(&imlaei_base.replace('\u{0670}', "\u{0627}"));
    let rasm = fold_spelling(&word);

    let mut bases = vec![imlaei_base.clone()];
    bases.extend(imlaei_alternates(&imlaei_base));
    if let Some(replaced) = replace_hamza_before_silent_yeh(&word) {
        bases.push(imlaei_base_of(&replaced));
    }

    let mut alternates = Vec::new();
    for base in &bases {
        let mut candidates = vec![base.clone()];
        candidates.extend(seated_hamzas(base));
        for alternate in candidates {
            let form = fold_spelling(&alternate.replace('\u{0670}', "\u{0627}"));
            if !form.is_empty() && form != imlaei && !alternates.contains(&form) {
                alternates.push(form);
            }
        }
    }

    let mut mixed = Vec::new();
    let parts: Vec<&str> = imlaei_base.split('\u{0670}').collect();
    let daggers = parts.len().saturating_sub(1);
    if (2..=3).contains(&daggers) {
        let combos = 1usize << daggers;
        for mask in 0..combos {
            let mut out = String::with_capacity(imlaei_base.len() + daggers * 2);
            out.push_str(parts[0]);
            for i in 0..daggers {
                // Match TS choices(n): bit (daggers - 1 - i) varies slowest -> all-false first.
                let written = ((mask >> (daggers - 1 - i)) & 1) == 1;
                if written {
                    out.push('\u{0627}');
                }
                out.push_str(parts[i + 1]);
            }
            let form = fold_spelling(&out);
            if form != imlaei && form != rasm && !mixed.contains(&form) {
                mixed.push(form);
            }
        }
    }

    Spellings {
        imlaei,
        alternates,
        rasm,
        mixed,
    }
}

/// Computes all folded spellings (`imlaei`, `alternates`, `rasm`, `mixed`, `has_hamza`)
/// of a single Digital Khatt Uthmani word (`utils/search/quranText.ts` `quranWordSpellings`).
pub fn quran_word_spellings(uthmani: &str) -> QuranWordSpellings {
    let prepared = prepare_word(uthmani);
    let Spellings {
        imlaei,
        alternates,
        rasm,
        mixed,
    } = spellings_of(&prepared);
    let has_hamza = prepared.chars().any(is_hamza_char);
    QuranWordSpellings {
        imlaei,
        alternates,
        rasm,
        mixed,
        has_hamza,
    }
}

fn strip_letter(word: &str, letters: &[char], with_alif: bool) -> Option<String> {
    let chars: Vec<char> = word.chars().collect();
    let first = *chars.first()?;
    if !letters.contains(&first) {
        return None;
    }
    let mut i = 1;
    let mut alif = false;
    while i < chars.len() && is_unicode_mark(chars[i]) {
        if chars[i] == '\u{0670}' {
            alif = true;
        }
        i += 1;
    }
    if with_alif && !alif {
        if chars.get(i) != Some(&'\u{0627}') {
            return None;
        }
        i += 1;
        while i < chars.len() && is_unicode_mark(chars[i]) {
            i += 1;
        }
    }
    let rest: String = chars[i..].iter().collect();
    if rest.chars().any(is_arabic_letter) {
        Some(rest)
    } else {
        None
    }
}

fn proclitic_chain(
    prepared: &str,
    proclitics: &[QuranProclitic],
    definite: bool,
    is_allah: bool,
) -> Vec<String> {
    let mut chain = Vec::new();
    let mut word = prepared.trim().to_owned();
    for (k, &p) in proclitics.iter().enumerate() {
        let Some(mut rest) = strip_letter(&word, p.letters(), p.with_alif()) else {
            break;
        };
        let is_last = k + 1 == proclitics.len();
        if is_last && p == QuranProclitic::Li && definite && rest.starts_with('\u{0644}') {
            if is_allah {
                rest = format!("\u{0671}\u{0644}{rest}");
            } else {
                rest = format!("\u{0671}{rest}");
            }
        }
        word = rest.clone();
        chain.push(rest);
    }
    chain
}

/// Returns the word without its first `1, 2, ...` proclitics as folded imla'i spellings.
pub fn strip_proclitics(
    uthmani: &str,
    proclitics: &[QuranProclitic],
    definite: bool,
    is_allah: bool,
) -> Vec<String> {
    proclitic_chain(&prepare_word(uthmani), proclitics, definite, is_allah)
        .into_iter()
        .map(|w| spellings_of(&w).imlaei)
        .collect()
}

fn strip_article_of(prepared: &str) -> Option<String> {
    let trimmed = prepared.trim();
    let chars: Vec<char> = trimmed.chars().collect();
    if chars.len() < 2 || !matches!(chars[0], '\u{0671}' | '\u{0627}') || chars[1] != '\u{0644}' {
        return None;
    }
    let mut i = 2;
    while i < chars.len() && is_unicode_mark(chars[i]) {
        i += 1;
    }
    let rest: String = chars[i..].iter().collect();
    if spellings_of(&rest).imlaei.chars().count() >= 2 {
        Some(rest)
    } else {
        None
    }
}

/// Returns the folded imla'i spelling without a leading article (`ال` / `ٱل`), or `None`.
pub fn strip_article(uthmani: &str) -> Option<String> {
    strip_article_of(&prepare_word(uthmani)).map(|rest| spellings_of(&rest).imlaei)
}

fn form_score(form: &QuranWordForm) -> i32 {
    i32::from(form.tier) * 10 - if form.rasm_only { 5 } else { 0 }
}

struct WordFormCollector {
    order: Vec<String>,
    best: HashMap<String, QuranWordForm>,
}

impl WordFormCollector {
    fn new() -> Self {
        Self {
            order: Vec::new(),
            best: HashMap::new(),
        }
    }

    fn put(&mut self, candidate: QuranWordForm) {
        if candidate.form.is_empty() {
            return;
        }
        match self.best.get(&candidate.form) {
            Some(existing) if form_score(&candidate) <= form_score(existing) => {}
            Some(_) => {
                self.best.insert(candidate.form.clone(), candidate);
            }
            None => {
                self.order.push(candidate.form.clone());
                self.best.insert(candidate.form.clone(), candidate);
            }
        }
    }

    fn add(&mut self, word: &str, tier: u8) {
        let Spellings {
            imlaei,
            alternates,
            rasm,
            mixed,
        } = spellings_of(word);
        let has_hamza = word.chars().any(is_hamza_char);
        self.put(QuranWordForm {
            form: imlaei,
            tier,
            rasm_only: false,
            has_hamza,
            as_drawn: false,
        });
        for form in alternates {
            self.put(QuranWordForm {
                form,
                tier,
                rasm_only: false,
                has_hamza,
                as_drawn: false,
            });
        }
        self.put(QuranWordForm {
            form: rasm,
            tier,
            rasm_only: true,
            has_hamza,
            as_drawn: false,
        });
        for form in mixed {
            self.put(QuranWordForm {
                form,
                tier,
                rasm_only: true,
                has_hamza,
                as_drawn: false,
            });
        }
    }

    fn add_drawn(&mut self, word: &str, tier: u8) {
        self.put(QuranWordForm {
            form: fold_spelling(word),
            tier,
            rasm_only: true,
            has_hamza: word.chars().any(is_hamza_char),
            as_drawn: true,
        });
    }

    fn respell(&mut self, ending: &str, everyday: &str) {
        let snapshot: Vec<QuranWordForm> = self
            .order
            .iter()
            .filter_map(|k| self.best.get(k).cloned())
            .collect();
        for form in snapshot {
            if !form.rasm_only
                && let Some(stem_part) = form.form.strip_suffix(ending)
            {
                let mut next = form.clone();
                next.form = format!("{stem_part}{everyday}");
                self.put(next);
            }
        }
    }

    fn into_vec(mut self) -> Vec<QuranWordForm> {
        self.order
            .into_iter()
            .filter_map(|k| self.best.remove(&k))
            .collect()
    }
}

/// Computes every indexed search spelling form of one Digital Khatt word with its best tier
/// (`utils/search/quranText.ts` `quranWordForms`).
pub fn quran_word_forms(uthmani: &str, morph: Option<&QuranWordMorph>) -> Vec<QuranWordForm> {
    if is_verse_marker(uthmani) {
        return Vec::new();
    }
    let mut collector = WordFormCollector::new();

    let prepared = prepare_word(uthmani);
    let drawn = prepare_drawn(uthmani);
    collector.add(&prepared, QURAN_TIER_FULL);
    collector.add_drawn(&drawn, QURAN_TIER_FULL);

    if let Some(m) = morph {
        let lemma = m.lemma.as_deref().unwrap_or("");
        let definite = m.definite_by_article || lemma.starts_with('\u{0671}');
        let is_allah = !lemma.is_empty() && fold_spelling(lemma) == "الله";

        let chain = proclitic_chain(&prepared, &m.proclitics, definite, is_allah);
        for word in &chain {
            collector.add(word, QURAN_TIER_WITHOUT_PROCLITICS);
        }
        for word in &proclitic_chain(&drawn, &m.proclitics, definite, is_allah) {
            collector.add_drawn(word, QURAN_TIER_WITHOUT_PROCLITICS);
        }

        let innermost = chain.last().map_or(prepared.as_str(), String::as_str);
        let bare = if m.definite_by_article {
            strip_article_of(innermost)
        } else {
            None
        };
        if let Some(ref b) = bare {
            collector.add(b, QURAN_TIER_WITHOUT_ARTICLE);
        }

        let stem = spellings_of(innermost).imlaei;
        let lemma_prepared = prepare_word(lemma);
        let lemma_spelling = if lemma.is_empty() {
            String::new()
        } else {
            spellings_of(&lemma_prepared).imlaei
        };

        // Feminine open taa (`رَحْمَتَ` -> `رحمه`)
        if stem.chars().count() > 1
            && let Some(stem_base) = stem.strip_suffix('ت')
            && let Some(lemma_base) = lemma_spelling.strip_suffix('ه')
            && stem_base == lemma_base
        {
            collector.respell("ت", "ه");
        }

        // Alif maqsura drawn as final alif (`طَغَا` -> `طغي`)
        let lemma_ends_maqsura = {
            let lc: Vec<char> = lemma_prepared.chars().collect();
            let mut end = lc.len();
            while end > 0 && is_unicode_mark(lc[end - 1]) {
                end -= 1;
            }
            end > 0 && lc[end - 1] == '\u{0649}'
        };
        if lemma_ends_maqsura {
            let lemma_base = lemma_spelling.strip_suffix('ي');
            let matches_alif = [Some(innermost), bare.as_deref()].into_iter().any(|w| {
                let Some(word) = w else {
                    return false;
                };
                let sp = spellings_of(word).imlaei;
                sp.chars().count() > 1
                    && sp
                        .strip_suffix('ا')
                        .is_some_and(|sb| lemma_base == Some(sb))
            });
            if matches_alif {
                collector.respell("ا", "ي");
            }
        }

        // Plural waw drawn with sukun and no alif (`وَعَتَوْ` -> `وعتوا`)
        let core = innermost.trim();
        let core_chars: Vec<char> = core.chars().collect();
        let core_letter_count = core_chars.iter().filter(|&&c| !is_unicode_mark(c)).count();
        let ends_fatha_waw_sukun = {
            let mut k = core_chars.len();
            while k > 0 && is_unicode_mark(core_chars[k - 1]) && core_chars[k - 1] != '\u{0652}' {
                k -= 1;
            }
            k >= 3
                && core_chars[k - 1] == '\u{0652}'
                && core_chars[k - 2] == '\u{0648}'
                && core_chars[k - 3] == '\u{064E}'
        };
        if ends_fatha_waw_sukun && core_letter_count >= 3 {
            collector.respell("و", "وا");
        }

        // Root `ح ي ي` drawn with one final yeh (`يُحْيِ` -> `يحيي`)
        let ends_sukun_yeh_kasra = {
            let mut k = core_chars.len();
            while k > 0 && is_unicode_mark(core_chars[k - 1]) && core_chars[k - 1] != '\u{0650}' {
                k -= 1;
            }
            k >= 3
                && core_chars[k - 1] == '\u{0650}'
                && core_chars[k - 2] == '\u{064A}'
                && core_chars[k - 3] == '\u{0652}'
        };
        if m.root.as_deref() == Some("ح ي ي") && ends_sukun_yeh_kasra {
            collector.respell("ي", "يي");
        }
    }

    collector.into_vec()
}

// ── Query Preprocessing, Parsing & Root Candidates ──────────────────────────

/// Strips maddah (`\u{0653}`) before NFKC, converts Arabic-Indic/Persian digits to ASCII,
/// strips bidi/zero-width marks, lowercases, and limits input to 2000 chars.
pub(crate) fn preprocess_input(input: &str) -> String {
    let without_maddah: String = input.chars().filter(|&c| c != '\u{0653}').collect();
    let normalized = unicode_nfkc(&without_maddah);
    let mut out = String::with_capacity(normalized.len());
    for c in normalized.chars() {
        if is_bidi_or_zero_width(c) {
            continue;
        }
        let mapped = match c {
            '\u{0660}'..='\u{0669}' => char::from(b'0' + (c as u32 - 0x0660) as u8),
            '\u{06F0}'..='\u{06F9}' => char::from(b'0' + (c as u32 - 0x06F0) as u8),
            other => other,
        };
        for lc in mapped.to_lowercase() {
            out.push(lc);
        }
    }
    out.chars().take(QURAN_QUERY_INPUT_LIMIT).collect()
}

fn query_key(token: &str) -> String {
    spellings_of(&prepare_word(token)).imlaei
}

/// Prepares a single raw token (Uthmani or Imla'i) and folds it to a `quran-search-v1.db` form key.
pub fn fold_quran_query_word(word: &str) -> String {
    let without_maddah: String = word.chars().filter(|&c| c != '\u{0653}').collect();
    let nfkc = unicode_nfkc(&without_maddah);
    let cleaned: String = nfkc
        .chars()
        .filter(|&c| !is_bidi_or_zero_width(c))
        .collect();
    query_key(&cleaned)
}

fn raw_letters(token: &str) -> String {
    prepare_word(token)
        .chars()
        .filter(|&c| !is_arabic_mark(c) && is_unicode_letter(c))
        .collect()
}

fn is_opening_str(folded: &str) -> bool {
    QURAN_OPENINGS.contains(&folded)
}

fn starts_with_drawn_opening(raw_query: &str) -> bool {
    let Some(first) = raw_query.split_whitespace().next() else {
        return false;
    };
    if !first.contains('\u{0653}') {
        return false;
    }
    let folded = fold_spelling(&raw_letters(first));
    is_opening_str(&folded)
}

pub(crate) fn strip_root_prefix(text: &str) -> Option<&str> {
    let trimmed = text.trim_start();
    for prefix in ["root", "جذر"] {
        if let Some(rest) = trimmed.strip_prefix(prefix) {
            let after_ws = rest.trim_start();
            if let Some(after_colon) = after_ws
                .strip_prefix(':')
                .or_else(|| after_ws.strip_prefix('：'))
            {
                return Some(after_colon.trim_start());
            }
        }
    }
    None
}

fn split_pasted_ayahs(text: &str) -> Vec<String> {
    let chars: Vec<char> = text.chars().collect();
    let mut segments = Vec::new();
    let mut current = String::new();
    let mut i = 0;

    while i < chars.len() {
        let c = chars[i];
        if c == '\u{06DD}' {
            segments.push(std::mem::take(&mut current));
            i += 1;
            while i < chars.len() && chars[i].is_ascii_digit() {
                i += 1;
            }
            continue;
        }
        if matches!(c, '\u{FD3E}' | '\u{FD3F}' | '(' | '[') {
            let mut j = i + 1;
            while j < chars.len() && chars[j].is_whitespace() {
                j += 1;
            }
            let num_start = j;
            while j < chars.len() && chars[j].is_ascii_digit() {
                j += 1;
            }
            let has_digits = j > num_start;
            while j < chars.len() && chars[j].is_whitespace() {
                j += 1;
            }
            let closes = j < chars.len()
                && match c {
                    '\u{FD3E}' | '\u{FD3F}' => matches!(chars[j], '\u{FD3E}' | '\u{FD3F}'),
                    '(' | '[' => matches!(chars[j], ')' | ']'),
                    _ => false,
                };
            if has_digits && closes {
                segments.push(std::mem::take(&mut current));
                i = j + 1;
                continue;
            }
        }
        current.push(c);
        i += 1;
    }
    segments.push(current);
    segments
}

fn joins_next_word(word: &str) -> bool {
    let letters = raw_letters(word);
    if letters == "إل" {
        return true;
    }
    let folded = fold_arabic_letters(&letters);
    let bare = folded
        .strip_prefix('و')
        .filter(|rest| *rest == "يا")
        .unwrap_or(folded.as_str());
    (bare == "يا" || bare == "ها") && !word.chars().any(is_hamza_char)
}

fn join_proclitic_letters(words: &mut Vec<String>, starts: &mut Vec<bool>, ends: &mut Vec<bool>) {
    if words.len() < 2 {
        return;
    }
    let mut i = words.len() - 2;
    loop {
        let letter = fold_arabic_letters(&raw_letters(&words[i]));
        let next_letters = raw_letters(&words[i + 1]);
        let is_proclitic = matches!(letter.as_str(), "و" | "ف" | "ب" | "ل" | "ك");
        if is_proclitic && next_letters.chars().count() >= 2 && !starts[i + 1] {
            let merged = if letter == "ل"
                && (next_letters.starts_with("ال") || next_letters.starts_with("ٱل"))
            {
                let mut rest = next_letters.chars();
                let _ = rest.next();
                let mut s = String::from('ل');
                s.extend(rest);
                if let Some(after_triple) = s.strip_prefix("للل") {
                    format!("لل{after_triple}")
                } else {
                    s
                }
            } else {
                format!("{}{}", words[i], words[i + 1])
            };
            let start_flag = starts[i];
            let end_flag = ends[i + 1];
            words.splice(i..=i + 1, std::iter::once(merged));
            starts.splice(i..=i + 1, std::iter::once(start_flag));
            ends.splice(i..=i + 1, std::iter::once(end_flag));
        }
        if i == 0 {
            break;
        }
        i -= 1;
    }
}

fn is_pronoun_suffix(s: &str) -> bool {
    matches!(
        s,
        "ه" | "ها" | "هم" | "هما" | "هن" | "ك" | "كم" | "كما" | "كن" | "نا"
    )
}

fn case_seat_at(chars: &[char]) -> Option<usize> {
    let letters: Vec<usize> = chars
        .iter()
        .enumerate()
        .filter(|&(_, &c)| !is_unicode_mark(c) && c != '\u{0640}')
        .map(|(i, _)| i)
        .collect();
    if letters.len() < 4 {
        return None;
    }
    for j in 2..letters.len().saturating_sub(1) {
        let at = letters[j];
        if chars[at] != 'ؤ' && chars[at] != 'ئ' {
            continue;
        }
        if chars[letters[j - 1]] != 'ا' {
            continue;
        }
        let suffix: String = letters[j + 1..].iter().map(|&idx| chars[idx]).collect();
        if is_pronoun_suffix(&suffix) {
            return Some(at);
        }
    }
    None
}

fn build_token_keys(parts: &[String]) -> (Vec<String>, Vec<String>) {
    let mut chars = Vec::new();
    let mut seats = Vec::new();
    for word in parts {
        for (i, c) in word.chars().enumerate() {
            if c == 'ؤ' || c == 'ئ' || ((c == 'أ' || c == 'إ') && i > 0) {
                seats.push(chars.len());
            }
            chars.push(c);
        }
    }
    seats.truncate(2);

    let mut keys = Vec::new();
    let seat_count = seats.len();
    let combos = 1usize << seat_count;
    for mask in 0..combos {
        let mut candidate = String::with_capacity(chars.len() * 2);
        for (idx, &c) in chars.iter().enumerate() {
            let dropped = seats.iter().enumerate().any(|(j, &seat_idx)| {
                let bit = seat_count - 1 - j;
                seat_idx == idx && ((mask >> bit) & 1) == 1
            });
            if !dropped {
                candidate.push(c);
            }
        }
        let key = query_key(&candidate);
        if !key.is_empty() && !keys.contains(&key) {
            keys.push(key);
        }
    }

    let mut case_keys = Vec::new();
    if let Some(at) = case_seat_at(&chars) {
        for seat in ['ء', 'ؤ', 'ئ'] {
            if seat == chars[at] {
                continue;
            }
            let mut copy = chars.clone();
            copy[at] = seat;
            let candidate: String = copy.into_iter().collect();
            let key = query_key(&candidate);
            if !key.is_empty()
                && keys.first().map(String::as_str) != Some(key.as_str())
                && !case_keys.contains(&key)
            {
                case_keys.push(key);
            }
        }
    }

    let first_key = keys.first().cloned();
    keys.retain(|k| first_key.as_deref() == Some(k.as_str()) || !case_keys.contains(k));
    (keys, case_keys)
}

fn root_letter_options(c: char) -> Vec<char> {
    match c {
        'أ' | 'إ' | 'آ' | 'ء' => vec!['ء'],
        'ا' | 'ٱ' => vec!['ء', 'و', 'ي'],
        'ؤ' => vec!['ء', 'و'],
        'ئ' => vec!['ء', 'ي'],
        'ى' => vec!['ي', 'و'],
        other => {
            let folded = fold_arabic_char(other);
            if matches!(folded, '\u{0628}'..='\u{063A}' | '\u{0641}'..='\u{064A}')
                && folded != 'ة'
                && folded != 'ى'
            {
                vec![folded]
            } else {
                Vec::new()
            }
        }
    }
}

/// Expands 3-4 typed Arabic letters into all matching known Quran roots in canonical
/// spaced form (`"ر ح م"`), matching `utils/search/quranText.ts` `rootCandidates`.
pub fn root_candidates<F>(letters: &str, is_known_root: F) -> Vec<String>
where
    F: Fn(&str) -> bool,
{
    let chars: Vec<char> = raw_letters(letters).chars().collect();
    if !(3..=4).contains(&chars.len()) {
        return Vec::new();
    }
    let mut combos: Vec<Vec<char>> = vec![Vec::new()];
    for c in chars {
        let options = root_letter_options(c);
        if options.is_empty() {
            return Vec::new();
        }
        let mut next = Vec::with_capacity(combos.len() * options.len());
        for prefix in &combos {
            for &opt in &options {
                let mut row = prefix.clone();
                row.push(opt);
                next.push(row);
            }
        }
        combos = next;
    }

    let mut out = Vec::new();
    for combo in combos {
        let spaced: String = combo
            .iter()
            .enumerate()
            .fold(String::new(), |mut acc, (idx, &ch)| {
                if idx > 0 {
                    acc.push(' ');
                }
                acc.push(ch);
                acc
            });
        let mapped = match spaced.as_str() {
            "ط م ء ن" => "ط م ن".to_owned(),
            "ش م ء ز" => "ش م ز".to_owned(),
            _ => spaced,
        };
        if !out.contains(&mapped) && is_known_root(&mapped) {
            out.push(mapped);
        }
    }
    out
}

/// Formats an explicit root search query (`rootQuery('ر ح م') -> "root:ر ح م"`).
pub fn root_query_string(root: &str, keyword: Option<&str>) -> String {
    let kw = keyword.unwrap_or("root");
    format!("{kw}:{root}")
}

/// Parses a Quran text/root search query using `is_known_root` to disambiguate 3-4 spaced
/// Arabic letters (`utils/search/quranText.ts` `parseQuranQuery`).
pub fn parse_quran_query_with<F>(query: &str, is_known_root: F) -> ParsedQuranQuery
where
    F: Fn(&str) -> bool,
{
    let drawn_opening = starts_with_drawn_opening(query);
    let text = preprocess_input(query);

    if let Some(after_prefix) = strip_root_prefix(&text) {
        if text.chars().any(|c| c.is_ascii_digit()) {
            return ParsedQuranQuery::None;
        }
        let letters = raw_letters(after_prefix);
        if letters.is_empty() {
            return ParsedQuranQuery::None;
        }
        return ParsedQuranQuery::Root {
            letters,
            explicit: true,
        };
    }

    let ayahs = split_pasted_ayahs(&text);
    if ayahs
        .iter()
        .any(|seg| seg.chars().any(|c| c.is_ascii_digit()))
    {
        return ParsedQuranQuery::None;
    }

    let mut words: Vec<String> = Vec::new();
    let mut starts: Vec<bool> = Vec::new();
    let mut ends: Vec<bool> = Vec::new();

    for (a_idx, ayah) in ayahs.iter().enumerate() {
        let before = words.len();
        let prepared = prepare_word(ayah);
        let mut cur = String::new();
        let mut seg_words = Vec::new();
        for c in prepared.chars() {
            if is_unicode_letter(c) || is_unicode_mark(c) {
                cur.push(c);
            } else if !cur.is_empty() {
                let w = std::mem::take(&mut cur);
                if w.chars().any(is_arabic_letter) {
                    seg_words.push(w);
                }
            }
        }
        if !cur.is_empty() && cur.chars().any(is_arabic_letter) {
            seg_words.push(cur);
        }
        for (k, w) in seg_words.into_iter().enumerate() {
            starts.push(k == 0 && !words.is_empty());
            ends.push(false);
            words.push(w);
        }
        if a_idx + 1 < ayahs.len()
            && words.len() > before
            && let Some(last_end) = ends.last_mut()
        {
            *last_end = true;
        }
    }

    if words.is_empty() {
        return ParsedQuranQuery::None;
    }

    join_proclitic_letters(&mut words, &mut starts, &mut ends);

    let is_opening_slice = |slice: &[String]| -> bool {
        if slice.iter().any(|w| w.chars().any(is_hamza_char)) {
            return false;
        }
        let joined: String = slice.iter().map(|w| raw_letters(w)).collect();
        let folded = fold_spelling(&joined);
        is_opening_str(&folded)
    };

    let two_openings = |slice: &[String]| -> Option<usize> {
        (1..slice.len()).find(|&k| is_opening_slice(&slice[..k]) && is_opening_slice(&slice[k..]))
    };

    let mut openings = 0usize;
    let spell_openings = |words: &mut Vec<String>,
                          starts: &mut Vec<bool>,
                          ends: &mut Vec<bool>,
                          count: usize,
                          split: Option<usize>|
     -> usize {
        if let Some(k) = split {
            let first = words[..k].concat();
            let second = words[k..count].concat();
            let s0 = starts[0];
            let sk = starts[k];
            let ek = ends[k - 1];
            let ec = ends[count - 1];
            words.splice(0..count, [first, second]);
            starts.splice(0..count, [s0, sk]);
            ends.splice(0..count, [ek, ec]);
            2
        } else {
            let joined = words[..count].concat();
            let s0 = starts[0];
            let ec = ends[count - 1];
            words.splice(0..count, std::iter::once(joined));
            starts.splice(0..count, std::iter::once(s0));
            ends.splice(0..count, std::iter::once(ec));
            1
        }
    };

    if words.len() <= 5 && words.iter().all(|w| raw_letters(w).chars().count() == 1) {
        let letters: String = words.iter().map(|w| raw_letters(w)).collect();
        if is_opening_slice(&words) {
            let count = words.len();
            openings = spell_openings(&mut words, &mut starts, &mut ends, count, None);
        } else if (3..=4).contains(&words.len())
            && !root_candidates(&letters, &is_known_root).is_empty()
        {
            return ParsedQuranQuery::Root {
                letters,
                explicit: false,
            };
        } else if let Some(k) = two_openings(&words) {
            let count = words.len();
            openings = spell_openings(&mut words, &mut starts, &mut ends, count, Some(k));
        } else {
            let joined = words.concat();
            let s0 = starts[0];
            let e_last = *ends.last().unwrap_or(&false);
            words = vec![joined];
            starts = vec![s0];
            ends = vec![e_last];
        }
    } else {
        let mut lead = 0usize;
        while lead < words.len() && raw_letters(&words[lead]).chars().count() == 1 {
            lead += 1;
        }
        if (1..=5).contains(&lead) {
            let leading = &words[..lead];
            if is_opening_slice(leading) {
                openings = spell_openings(&mut words, &mut starts, &mut ends, lead, None);
            } else if let Some(k) = two_openings(leading) {
                openings = spell_openings(&mut words, &mut starts, &mut ends, lead, Some(k));
            } else if drawn_opening {
                openings = 1;
            }
        } else if drawn_opening {
            openings = 1;
        }
    }

    let mut merged: Vec<(Vec<String>, bool, bool)> = Vec::new();
    let mut i = 0;
    while i < words.len() {
        if i + 1 < words.len() && joins_next_word(&words[i]) && !starts[i + 1] {
            merged.push((
                vec![words[i].clone(), words[i + 1].clone()],
                starts[i],
                ends[i + 1],
            ));
            i += 2;
        } else {
            merged.push((vec![words[i].clone()], starts[i], ends[i]));
            i += 1;
        }
    }

    let mut tokens = Vec::new();
    let mut token_words = Vec::new();
    let mut total_letters = 0usize;
    for (idx, (parts, ayah_start, ayah_end)) in merged.into_iter().enumerate() {
        if tokens.len() >= QURAN_QUERY_MAX_TOKENS {
            break;
        }
        let (keys, case_keys) = build_token_keys(&parts);
        let Some(primary) = keys.first() else {
            continue;
        };
        total_letters += primary.chars().count();
        if total_letters > QURAN_QUERY_MAX_LENGTH {
            break;
        }
        let combined = parts.concat();
        let needs_hamza = prepare_word(&combined).chars().any(is_hamza_char);
        tokens.push(QuranQueryToken {
            keys,
            case_keys,
            needs_hamza,
            opening: idx < openings,
            ayah_start: ayah_start && !tokens.is_empty(),
            ayah_end,
        });
        token_words.push(combined);
    }

    if tokens.is_empty() {
        return ParsedQuranQuery::None;
    }

    let root_letters = if tokens.len() == 1 {
        let single = raw_letters(&token_words[0]);
        let count = single.chars().count();
        if (3..=4).contains(&count) {
            Some(single)
        } else {
            None
        }
    } else {
        None
    };

    ParsedQuranQuery::Text {
        tokens,
        root_letters,
    }
}

/// Returns `true` when `query` parses to a Quran text or root query (`isQuranQuery`).
pub fn is_quran_query(query: &str) -> bool {
    !matches!(
        parse_quran_query_with(query, |_| false),
        ParsedQuranQuery::None
    )
}

/// Returns `true` when `query` may resolve as a root query (`mayBeRootQuery`).
pub fn may_be_root_query(query: &str) -> bool {
    matches!(
        parse_quran_query_with(query, |_| true),
        ParsedQuranQuery::Root { .. }
    )
}

/// Returns a keyboard-swapped Arabic Quran query when `catalog_hit_count == 0` and
/// `query` is not already a Quran query (`SearchView.tsx` `swappedQuranQuery`).
pub fn swapped_quran_query(query: &str, catalog_hit_count: usize) -> Option<String> {
    if catalog_hit_count > 0 || is_quran_query(query) {
        return None;
    }
    swap_keyboard_layout(query).filter(|swapped| is_quran_query(swapped))
}
