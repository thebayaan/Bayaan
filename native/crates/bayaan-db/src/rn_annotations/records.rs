//! Canonical table, color and rewayah values of RN annotations, and the record types read from and written to them.

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

/// The strictly 3 tables permitted in `verse-annotations.db` (ZERO bookmark folders!).
pub const RN_ANNOTATIONS_TABLES: [&str; 3] = ["bookmarks", "notes", "highlights"];

/// The 5 canonical user highlight colors matching `types/verse-annotations.ts`.
pub const RN_HIGHLIGHT_COLORS: [&str; 5] = ["yellow", "green", "blue", "orange", "purple"];

/// Persistent teal tint for bookmarked verses (`types/verse-annotations.ts::BOOKMARK_HIGHLIGHT_COLOR`).
pub const RN_BOOKMARK_TINT_RGBA: &str = "rgba(64, 190, 190, 0.34)";

/// All 20 canonical `RewayahId` slugs matching `services/rewayah/RewayahIdentity.ts::ALL_REWAYAH_IDS`.
pub const ALL_CANONICAL_REWAYAH_SLUGS: [&str; 20] = [
    "hafs",
    "shubah",
    "al-bazzi",
    "qunbul",
    "warsh",
    "qalun",
    "al-duri-abi-amr",
    "al-susi",
    "hisham",
    "ibn-dhakwan",
    "khalaf-an-hamzah",
    "khallad",
    "al-duri-al-kisai",
    "abu-al-harith",
    "ibn-jammaz",
    "ibn-wardan",
    "rawh",
    "ruwais",
    "idris",
    "ishaq",
];

/// Pre-canonical TestFlight rewayah slug renames (`RewayahIdentity.ts::PERSISTED_ID_MIGRATIONS`).
pub const REWAYAH_PERSISTED_ID_MIGRATIONS: [(&str, &str); 6] = [
    ("shouba", "shubah"),
    ("bazzi", "al-bazzi"),
    ("qumbul", "qunbul"),
    ("qaloon", "qalun"),
    ("doori", "al-duri-abi-amr"),
    ("soosi", "al-susi"),
];

/// Normalizes any persisted rewayah slug (including the 6 pre-canonical TestFlight slugs)
/// to one of the 20 canonical `RewayahIdentity` slugs, defaulting to `"hafs"`.
pub fn canonicalize_persisted_rewayah_id(raw: &str) -> &'static str {
    let trimmed = raw.trim().to_ascii_lowercase();
    for (old_id, new_id) in REWAYAH_PERSISTED_ID_MIGRATIONS {
        if trimmed == old_id {
            return new_id;
        }
    }
    for canonical in ALL_CANONICAL_REWAYAH_SLUGS {
        if trimmed == canonical {
            return canonical;
        }
    }
    "hafs"
}

/// Validates and normalizes a highlight color token (`yellow|green|blue|orange|purple` or its
/// canonical `#RRGGBB` hex) into the canonical lowercase name persisted in `verse-annotations.db`.
pub fn normalize_rn_highlight_color(raw: &str) -> BayaanResult<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "yellow" | "#fff3b0" => Ok("yellow"),
        "green" | "#b8f0c0" => Ok("green"),
        "blue" | "#b0d4ff" => Ok("blue"),
        "orange" | "#ffd4b0" => Ok("orange"),
        "purple" | "#d4b0ff" => Ok("purple"),
        _ => Err(BayaanError::InvalidArgument {
            message: format!(
                "invalid highlight color '{raw}': expected one of yellow, green, blue, orange, purple"
            ),
        }),
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnBookmarkRecord {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub created_at: i64,
    pub rewayah_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnHighlightRecord {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: String,
    pub created_at: i64,
    pub rewayah_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnNoteRecord {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub content: String,
    pub verse_keys: Vec<String>,
    pub created_at: i64,
    pub updated_at: i64,
    pub rewayah_id: String,
}

/// Bookmark row descriptor for [`RnAnnotationsDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnBookmarkInsert {
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub rewayah_id: String,
}

/// Highlight row descriptor for [`RnAnnotationsDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnHighlightUpsert {
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: String,
    pub rewayah_id: String,
    /// Optional existing `verse_key` whose `created_at` timestamp is carried over when creating
    /// a new row (mirrors `VerseAnnotationDatabaseService.ts::applyAnnotationChanges`).
    pub created_at_of: Option<String>,
}

/// Atomic single-transaction batch of bookmark and highlight mutations.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnAnnotationChanges {
    pub remove_bookmarks: Vec<String>,
    pub add_bookmarks: Vec<RnBookmarkInsert>,
    pub remove_highlights: Vec<String>,
    pub upsert_highlights: Vec<RnHighlightUpsert>,
}

/// Batch fetch of all annotations for a single surah (`getAnnotationsForSurah`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnSurahAnnotations {
    pub bookmarks: Vec<RnBookmarkRecord>,
    pub notes: Vec<RnNoteRecord>,
    pub highlights: Vec<RnHighlightRecord>,
}
