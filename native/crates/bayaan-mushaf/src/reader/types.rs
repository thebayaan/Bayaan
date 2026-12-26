//! Public metadata and cross-rewayah reading record types.

use bayaan_models::{RewayahId, VerseKey};
use serde::{Deserialize, Serialize};

/// Metadata row from a Mushaf layout SQLite database's `info` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MushafLayoutInfo {
    pub name: String,
    pub number_of_pages: u16,
    pub lines_per_page: u8,
    pub font_name: String,
}

/// Metadata from `dk_readings.db`'s `info` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingsDbInfo {
    pub format: u32,
    pub rewayat: Vec<RewayahId>,
}

/// Group classification inside a `dk_readings.db` slot (`g[][0]`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ReadingGroupKind {
    /// Reads identically to Hafs (`"h"`).
    AsHafs,
    /// Differs from Hafs (`"d"`).
    Differs,
    /// Word omitted / not read (`"o"`).
    Omitted,
}

/// Grouped rewayat sharing one span text in `dk_readings.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingGroup {
    pub kind: ReadingGroupKind,
    pub text: String,
    pub members: Vec<RewayahId>,
}

/// Per-rewayah override metadata in `dk_readings.db` (`m[member_idx]`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MemberReadingOverride {
    pub rewayah: RewayahId,
    pub own_text: Option<String>,
    pub silah_indices: Vec<u16>,
    pub verse_end_override: Option<i32>,
    pub word_count_override: Option<u16>,
}

/// Decoded cross-rewayah reading record for one Hafs word slot from `dk_readings.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordReadingSlot {
    pub verse_key: VerseKey,
    pub position: u16,
    pub word_id: u32,
    pub texts: Vec<String>,
    pub groups: Vec<ReadingGroup>,
    pub member_overrides: Vec<MemberReadingOverride>,
    pub merged_span: Option<(u32, u32)>,
    pub unnumbered_basmala_members: Vec<RewayahId>,
}
