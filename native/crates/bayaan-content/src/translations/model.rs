//! Domain models for translation editions, verses and search hits.

use std::collections::BTreeMap;

use bayaan_models::{TextDirection, VerseKey};
use serde::{Deserialize, Serialize};

/// Install state of a translation or tafseer edition in the catalog manifest.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum EditionInstallState {
    /// Bundled offline edition (e.g. `saheeh`, `clear-quran`, Ibn Kathir `169`).
    Bundled,
    /// Downloaded and persisted in local SQLite.
    Installed,
    /// Available for on-demand download from remote provider.
    Available,
}

/// Metadata for a translation edition stored in SQLite or fetched from API.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationEditionMeta {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub language: String,
    pub direction: TextDirection,
}

/// One entry in the unified Translation catalog manifest.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationCatalogEntry {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub direction: TextDirection,
    pub install_state: EditionInstallState,
    pub is_recommended: bool,
    pub verse_count: u32,
    pub downloaded_at_ms: Option<i64>,
}

/// Input row for saving a batch of translated verses.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationVerseInput {
    pub verse_key: VerseKey,
    pub text: String,
    pub footnotes: BTreeMap<String, String>,
}

/// One translated verse result returned for an active translation edition.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseTranslation {
    pub edition_id: String,
    /// Catalogue English name (RN `getTranslationName`), or the native name when it has none.
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub verse_key: VerseKey,
    /// Clean display text with `<sup foot_note=...>` and HTML tags stripped.
    pub text: String,
    /// Original raw text (retaining `<sup foot_note="...">` markers when present). The Clear
    /// Quran has no footnote texts to open, so its markers are removed as in RN.
    pub raw_text: String,
    /// Footnote map (`footnote_id -> footnote_text`, populated for Saheeh International).
    pub footnotes: BTreeMap<String, String>,
}

/// Parallel multi-translation projection for one verse inside a surah batch query.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SurahVerseTranslations {
    pub verse_key: VerseKey,
    pub translations: Vec<VerseTranslation>,
}

/// Full-text search hit across installed translations.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationSearchHit {
    pub edition_id: String,
    /// Same caption as [`VerseTranslation::edition_name`].
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub verse_key: VerseKey,
    pub text: String,
    pub snippet: String,
}
