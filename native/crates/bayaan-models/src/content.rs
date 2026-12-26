use serde::{Deserialize, Serialize};

use crate::quran::VerseKey;

/// Hisnul Muslim adhkar category (mirrors `data/adhkar.json` `categories[]`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct AdhkarCategory {
    pub id: String,
    pub title: String,
    pub audio_url: Option<String>,
    pub broad_tags: Vec<String>,
    pub dhikr_count: u32,
}

/// Single dhikr / dua item (mirrors `data/adhkar.json` `adhkar[]`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct DhikrItem {
    pub id: String,
    pub category_id: String,
    pub category_name: String,
    pub arabic: String,
    pub translation: String,
    pub transliteration: String,
    pub instruction: String,
    pub repeat_count: u16,
    pub audio_url: Option<String>,
    pub audio_file: Option<String>,
    pub order_index: u32,
}

/// User verse bookmark persisted in local SQLite / synced across devices.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct Bookmark {
    pub id: String,
    pub verse_key: VerseKey,
    pub page_number: Option<u16>,
    pub folder_id: Option<String>,
    pub label: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// User reflection note attached to a verse.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct VerseNote {
    pub id: String,
    pub verse_key: VerseKey,
    pub body: String,
    pub tags: Vec<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// User color highlight attached to a verse or word span within a verse.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct VerseHighlight {
    pub id: String,
    pub verse_key: VerseKey,
    pub word_from: Option<u16>,
    pub word_to: Option<u16>,
    pub color_hex: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Time-of-day Adhkar window matching `services/adhkar/timeWindows.ts`
/// (`Morning` = 04:00..14:59 local, `Evening` = 15:00..03:59 local).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum AdhkarTimeWindow {
    Morning,
    Evening,
}

impl AdhkarTimeWindow {
    /// Canonical super-category slug for this time window.
    pub const fn super_category_id(self) -> &'static str {
        match self {
            Self::Morning => "morning-adhkar",
            Self::Evening => "evening-adhkar",
        }
    }
}

/// Persisted daily Tasbih / Adhkar repetition entry for one dhikr (or `<super_id>:<dhikr_id>`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct AdhkarDailyEntry {
    pub dhikr_key: String,
    pub date_ymd: String,
    pub count: u32,
    pub target_count: u32,
    pub completed: bool,
    pub updated_at_ms: i64,
}

/// Daily Adhkar progress & streak summary backed by Rust `UserDb`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct AdhkarDailySummary {
    pub date_ymd: String,
    pub today_total_taps: u32,
    pub today_completed_items: u32,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
    pub lifetime_total_taps: u64,
    pub active_days_count: u32,
    pub entries: Vec<AdhkarDailyEntry>,
}
