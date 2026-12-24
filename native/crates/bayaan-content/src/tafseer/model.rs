//! Domain models for tafseer editions, verses, parsed sections and search hits.

use bayaan_models::{TextDirection, VerseKey};
use serde::{Deserialize, Serialize};

use crate::translations::EditionInstallState;

// ── Domain Models ───────────────────────────────────────────────────────────

/// Metadata for a tafseer edition stored in SQLite.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerEditionMeta {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub author_name: Option<String>,
    pub language: String,
    pub direction: TextDirection,
}

/// One entry in the unified Tafseer catalog manifest.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerCatalogEntry {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub author_name: Option<String>,
    pub direction: TextDirection,
    pub install_state: EditionInstallState,
    pub is_recommended: bool,
    pub verse_count: u32,
    pub downloaded_at_ms: Option<i64>,
}

/// Input row for saving a batch of tafseer entries.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerVerseInput {
    pub verse_key: VerseKey,
    pub text_html: String,
    pub group_verse_key: Option<String>,
    pub from_ayah: Option<u16>,
    pub to_ayah: Option<u16>,
}

/// Semantic inline span kind inside a tafseer paragraph (mirrors `tafseerHtmlParser.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TafseerSpanKind {
    Text,
    Narrator,
    Hadith,
    QuranQuote,
    Reference,
}

/// One styled inline text span inside a parsed tafseer paragraph.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerInlineSpan {
    pub kind: TafseerSpanKind,
    pub text: String,
}

/// One structured block section produced by [`parse_tafseer_html`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum TafseerSectionNode {
    Heading { level: u8, text: String },
    Paragraph { spans: Vec<TafseerInlineSpan> },
}

/// Sanitized & parsed representation of one tafseer passage.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SanitizedTafseer {
    pub sections: Vec<TafseerSectionNode>,
    pub plain_text: String,
}

/// One resolved tafseer entry returned for a verse.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseTafseer {
    pub edition_id: String,
    pub edition_name: String,
    pub author_name: Option<String>,
    pub language: String,
    pub direction: TextDirection,
    pub surah_number: u16,
    pub from_ayah: u16,
    pub to_ayah: u16,
    pub group_verse_key: String,
    pub raw_html: String,
    pub plain_text: String,
    pub sections: Vec<TafseerSectionNode>,
}

/// Full-text search hit across installed tafaseer.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TafseerSearchHit {
    pub edition_id: String,
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub surah_number: u16,
    pub from_ayah: u16,
    pub to_ayah: u16,
    pub group_verse_key: String,
    pub snippet: String,
}
