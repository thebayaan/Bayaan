//! Pure Arabic text normalizer (v3 parity with `quran-search-v1.db`),
//! Digital Khatt word spelling & seated-hamza engine, Quran search query parser,
//! and root candidate expansion.
//!
//! 1:1 Rust port of `origin/develop` `utils/search/quranText.ts` (normalizer v3).

use serde::{Deserialize, Serialize};

mod chars;
mod hamza;
mod imlaei;
mod query;
mod word_forms;

pub use chars::{fold_arabic_letters, fold_hamza_carriers, is_folded_form, is_verse_marker};
pub use hamza::seated_hamzas;
pub use query::{
    fold_quran_query_word, is_quran_query, may_be_root_query, parse_quran_query_with,
    root_candidates, root_query_string, swapped_quran_query,
};
pub(crate) use query::{preprocess_input, strip_root_prefix};
pub use word_forms::{quran_word_forms, quran_word_spellings, strip_article, strip_proclitics};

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
