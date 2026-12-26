use serde::{Deserialize, Serialize};

use crate::i18n::TextDirection;
use crate::quran::VerseKey;

/// Classification of a parsed Quran search query.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum SearchQueryKind {
    /// Free-text Arabic (or transliterated) word/phrase search.
    Text,
    /// 3-4 letter Arabic root query (`root:رحم` or spaced `ر ح م`).
    Root,
    /// Direct surah/ayah coordinate lookup (`2:255`).
    SurahRef,
    /// Direct mushaf page lookup (`صفحة 5`, `page 604`).
    PageRef,
}

/// Parsed search request passed from UI into `bayaan-db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct SearchQuery {
    pub raw: String,
    pub normalized: String,
    pub kind: SearchQueryKind,
    pub limit: u32,
    pub offset: u32,
}

/// Contiguous matched word span inside a search hit verse.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Record)]
pub struct SearchMatchSpan {
    /// 1-based Digital Khatt word position.
    pub position: u16,
    /// Number of consecutive matched words (`>= 1`).
    pub length: u16,
}

/// One ranked verse hit returned by `quran-search-v1.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct SearchHit {
    pub verse_key: VerseKey,
    /// 0-based mushaf verse index (`0..6236`).
    pub verse_index: u16,
    pub score: u32,
    pub matches: Vec<SearchMatchSpan>,
    pub snippet: Option<String>,
}

/// Kind of grammatical i'rab entry (`irab-v2.db` `KIND_CODE`: `p/s/x/i/h/a`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum IrabEntryKind {
    Prefix,
    Stem,
    Suffix,
    Implied,
    Phrase,
    Alt,
}

impl IrabEntryKind {
    /// Decodes the single-character kind code stored in `word_irab.entries`.
    pub fn from_code(code: &str) -> Option<Self> {
        match code {
            "p" => Some(Self::Prefix),
            "s" => Some(Self::Stem),
            "x" => Some(Self::Suffix),
            "i" => Some(Self::Implied),
            "h" => Some(Self::Phrase),
            "a" => Some(Self::Alt),
            _ => None,
        }
    }
}

/// Single grammatical analysis clause for a word segment.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct IrabEntry {
    pub kind: IrabEntryKind,
    pub label: String,
    pub text: String,
    /// Optional start word key (`"s:a:w"`) for multi-word phrase spans.
    pub span_from: Option<String>,
    /// Optional end word key (`"s:a:w"`) for multi-word phrase spans.
    pub span_to: Option<String>,
}

/// Label/value morphological feature pair from `word_irab.morph`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct MorphFact {
    pub label: String,
    pub value: String,
}

/// Complete decoded grammatical & morphological record for one Hafs word (`irab-v2.db`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct IrabWord {
    pub verse_key: VerseKey,
    /// 1-based word position in WBW / i'rab numbering (77,429-word Hafs grid).
    pub position: u16,
    pub entries: Vec<IrabEntry>,
    /// True when NoorBayan treebank and MASAQ cross-check agree.
    pub agreed: bool,
    pub morph: Vec<MorphFact>,
}

/// Classical i'rab book passage linked to a verse (`books` + `passages` + `verse_passages`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct IrabPassage {
    pub id: u32,
    pub book_id: u32,
    pub book_name_ar: String,
    pub author_ar: String,
    pub part: Option<String>,
    pub page: Option<String>,
    /// Inflated plain UTF-8 passage text (may contain `{{s:a:w}}` or `{{w}}` word refs).
    pub text: String,
}

/// Attribution record from `gharib-v1.db` or `rasm-v1.db` `sources` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct WordStudySource {
    pub id: u32,
    pub ord: u32,
    pub name_ar: String,
    pub name_en: String,
    pub author_ar: String,
    pub author_en: String,
    pub via_ar: String,
    pub via_en: String,
    pub url: String,
    pub version: String,
}

/// Rare-word (Gharib al-Quran) lexical explanation (`gharib-v1.db`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct GharibEntry {
    pub verse_key: VerseKey,
    pub source_id: u32,
    pub ord: u32,
    /// `None` for verse-level entries not aligned to a single word span.
    pub word_from: Option<u16>,
    pub word_to: Option<u16>,
    pub tier: u8,
    pub headword: String,
    pub gloss: String,
    pub note: String,
    pub part: String,
    pub page: String,
}

/// Classification of an orthographic (Rasm Uthmani vs Imla'i) difference (`rasm-v1.db`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum RasmKind {
    Hadhf,
    Ziyada,
    Badal,
    Hamz,
    Wasl,
    Fasl,
}

impl RasmKind {
    /// Decodes single-character `rasm.notes` kind code (`h/z/b/m/w/f`).
    pub fn from_code(code: &str) -> Option<Self> {
        match code {
            "h" => Some(Self::Hadhf),
            "z" => Some(Self::Ziyada),
            "b" => Some(Self::Badal),
            "m" => Some(Self::Hamz),
            "w" => Some(Self::Wasl),
            "f" => Some(Self::Fasl),
            _ => None,
        }
    }
}

/// Evidence basis confirming a Rasm note (`rasm-v1.db`: `s/r/v/u`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum RasmBasis {
    Sign,
    Rule,
    Reviewed,
    Unconfirmed,
}

impl RasmBasis {
    /// Decodes single-character `rasm.notes` basis code (`s/r/v/u`).
    pub fn from_code(code: &str) -> Self {
        match code {
            "s" => Self::Sign,
            "r" => Self::Rule,
            "v" => Self::Reviewed,
            _ => Self::Unconfirmed,
        }
    }

    /// Only confirmed notes are shown to end users.
    pub const fn is_shown(self) -> bool {
        !matches!(self, Self::Unconfirmed)
    }
}

/// Single orthographic note comparing standard Imla'i spelling with Mushaf Rasm (`rasm-v1.db`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct RasmNote {
    pub verse_key: VerseKey,
    pub word_from: u16,
    pub word_to: u16,
    pub imlaei: String,
    pub kind: RasmKind,
    pub standard: String,
    pub mushaf: String,
    /// Optional UTF-16 offset range `[mark_from, mark_to)` into `imlaei`.
    pub mark_from: Option<u32>,
    pub mark_to: Option<u32>,
    pub basis: RasmBasis,
    pub reviewed: bool,
}

/// Inclusive 1-based word range `[from, to]` inside a verse.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Record)]
pub struct WordRange {
    pub from: u16,
    pub to: u16,
}

/// One similar-verse match (`matching-ayah.db` `similar_ayahs` or `mutashabihat.db` `phrase_matches`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct SimilarVerseMatch {
    pub matched_verse_key: VerseKey,
    pub matched_words_count: u16,
    pub coverage: u16,
    pub score: u16,
    pub word_ranges: Vec<WordRange>,
}

/// Grouped similar / mutashabihat verses anchored on a source verse or phrase.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct SimilarVerseGroup {
    pub source_verse_key: VerseKey,
    pub phrase_id: Option<u32>,
    pub source_from: Option<u16>,
    pub source_to: Option<u16>,
    pub surahs_count: u16,
    pub ayahs_count: u16,
    pub matches: Vec<SimilarVerseMatch>,
}

/// Word-by-word translation & audio record (`data/wbw/wbw-en.db` `words`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct WbwWord {
    pub id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub text_uthmani: Option<String>,
    pub text_indopak: Option<String>,
    pub translation: String,
    pub transliteration: Option<String>,
    pub audio_url: Option<String>,
}

/// Translation edition metadata (mirrors `data/availableTranslations.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct TranslationEdition {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub format: String,
    pub direction: TextDirection,
}

/// Tafseer edition metadata (mirrors `data/availableTafaseer.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct TafseerEdition {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub author_name: String,
    pub format: String,
    pub direction: TextDirection,
}
