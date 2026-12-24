//! Real Hisnul Muslim, Quranic Duas, and 99 Names of Allah Adhkar engine.
//!
//! Matches production Bayaan's exact schema (`data/adhkar.json` v5/v6 and
//! `AdhkarDatabaseService.ts`):
//! - All **29 super-categories** (13 `Main` + 16 `Other`) with exact bilingual
//!   titles, colors, bento grid column/height metadata, and subcategory mappings.
//! - Explicit ordered `super_category_dhikr_ids` lists (`morning-adhkar`,
//!   `evening-adhkar`) and `super_category_audio_overrides` (evening audio files).
//! - Full category title shortener matching `Bayaan/utils/adhkarUtils.ts`.
//! - Unicode/Arabic-diacritics-aware search across super-categories, categories,
//!   and dhikr items (Arabic, transliteration, translation, virtue/reference).
//! - [`bayaan_db::UserDb`] integration for daily Tasbih counts & streaks
//!   (including `<super_id>:<dhikr_id>` scoped keys per `dhikrCountKey.ts`).

use std::collections::{HashMap, HashSet};
use std::path::Path;

use bayaan_db::{TasbihProgress, TasbihStats, UserDb};
use bayaan_models::{
    AdhkarCategory, AdhkarDailySummary, AdhkarTimeWindow, BayaanError, BayaanResult, DhikrItem,
    LocalTimeContext, VerseKey,
};
use rusqlite::{Connection, OpenFlags};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

// ── Version, Fingerprint & Bundled Asset Constants ──────────────────────────

/// Canonical `ADHKAR_DATA_VERSION` matching `services/database/adhkarDataVersion.ts`.
pub const ADHKAR_DATA_VERSION: u32 = 9;

/// Exact SHA-256 fingerprint of UTF-8 `data/adhkar.json` for v9
/// (`services/database/__tests__/fixtures/adhkar-data-fingerprints.json["9"]`).
pub const ADHKAR_DATA_SHA256_V9: &str =
    "4e4a564618f2b11aabf89d574329dd71ef7fabaf06f059fb937239097c1c1291";

/// Historical pinned SHA-256 fingerprints across Bayaan Adhkar data versions 5, 6, 8, and 9.
pub const ADHKAR_DATA_FINGERPRINTS: [(u32, &str); 4] = [
    (
        5,
        "bc0598781799ad7d5a055e919990a0da828c8b8ebff8dbf4d3d4cd9b80405677",
    ),
    (
        6,
        "bf75cb5a0ec2ed88d543c3b909b253ff8bedd0eb30f7b3f3eec0df0acab9d3bd",
    ),
    (
        8,
        "0293995e0afbf526cc53be86c54278464b2f81b77797eb204cd8100aa1ad0bb8",
    ),
    (9, ADHKAR_DATA_SHA256_V9),
];

/// Total number of bundled Adhkar MP3 clips (`utils/adhkarAudio.ts`: 406 regular + 19 evening).
pub const BUNDLED_ADHKAR_AUDIO_COUNT: usize = 425;

/// Number of regular numbered MP3 clips (`adhkar_1.mp3` ..= `adhkar_406.mp3`).
pub const BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT: usize = 406;

/// Number of evening-prefixed MP3 clips (`adhkar_evening_*.mp3`).
pub const BUNDLED_ADHKAR_EVENING_AUDIO_COUNT: usize = 19;

/// Number of active `super_category_audio_overrides` entries on `evening-adhkar`.
pub const EVENING_AUDIO_OVERRIDE_COUNT: usize = 13;

/// Number of evening-variant rows (`evening-77`, `78`, `80`, `81`, `89`, `90`).
pub const EVENING_VARIANT_ROW_AUDIO_COUNT: usize = 6;

/// Total bundled dark + light super-category PNG illustrations (29 super-categories x 2 themes).
pub const BUNDLED_ADHKAR_ILLUSTRATION_COUNT: usize = 58;

/// Number of dhikr rows mapped to Digital Khatt Quran passages (`utils/adhkarQuran.ts`).
pub const ADHKAR_QURAN_MAPPED_ROW_COUNT: usize = 55;

/// Session expiry age for non-period Adhkar lists (24 hours in ms).
pub const ADHKAR_SESSION_MAX_AGE_MS: i64 = 86_400_000;

/// All 19 bundled `adhkar_evening_*.mp3` clips in canonical order (`utils/adhkarAudio.ts`).
pub const BUNDLED_EVENING_AUDIO_FILES: [&str; BUNDLED_ADHKAR_EVENING_AUDIO_COUNT] = [
    "adhkar_evening_75.mp3",
    "adhkar_evening_76.mp3",
    "adhkar_evening_77.mp3",
    "adhkar_evening_78.mp3",
    "adhkar_evening_79.mp3",
    "adhkar_evening_80.mp3",
    "adhkar_evening_81.mp3",
    "adhkar_evening_82.mp3",
    "adhkar_evening_83.mp3",
    "adhkar_evening_84.mp3",
    "adhkar_evening_85.mp3",
    "adhkar_evening_86.mp3",
    "adhkar_evening_87.mp3",
    "adhkar_evening_88.mp3",
    "adhkar_evening_89.mp3",
    "adhkar_evening_90.mp3",
    "adhkar_evening_91.mp3",
    "adhkar_evening_92.mp3",
    "adhkar_evening_98.mp3",
];

/// All 13 active `evening-adhkar` `super_category_audio_overrides` (`dhikr_id -> audio_file`).
pub const EVENING_AUDIO_OVERRIDES: [(&str, &str); EVENING_AUDIO_OVERRIDE_COUNT] = [
    ("75", "adhkar_evening_75.mp3"),
    ("76", "adhkar_evening_76.mp3"),
    ("79", "adhkar_evening_79.mp3"),
    ("82", "adhkar_evening_82.mp3"),
    ("83", "adhkar_evening_83.mp3"),
    ("84", "adhkar_evening_84.mp3"),
    ("85", "adhkar_evening_85.mp3"),
    ("86", "adhkar_evening_86.mp3"),
    ("87", "adhkar_evening_87.mp3"),
    ("88", "adhkar_evening_88.mp3"),
    ("91", "adhkar_evening_91.mp3"),
    ("92", "adhkar_evening_92.mp3"),
    ("98", "adhkar_evening_98.mp3"),
];

/// All 6 evening-variant rows carrying native `adhkar_evening_*.mp3` row audio files.
pub const EVENING_VARIANT_ROW_AUDIO_FILES: [(&str, &str); EVENING_VARIANT_ROW_AUDIO_COUNT] = [
    ("evening-77", "adhkar_evening_77.mp3"),
    ("evening-78", "adhkar_evening_78.mp3"),
    ("evening-80", "adhkar_evening_80.mp3"),
    ("evening-81", "adhkar_evening_81.mp3"),
    ("evening-89", "adhkar_evening_89.mp3"),
    ("evening-90", "adhkar_evening_90.mp3"),
];

/// Widget featured morning dhikr IDs (`data/widgets/adhkar-periods.json`).
pub const MORNING_PERIOD_FEATURED_IDS: [&str; 10] =
    ["83", "86", "87", "88", "91", "92", "94", "95", "96", "98"];

/// Widget featured evening dhikr IDs (`data/widgets/adhkar-periods.json`).
pub const EVENING_PERIOD_FEATURED_IDS: [&str; 9] =
    ["83", "86", "87", "88", "91", "92", "96", "97", "98"];

// ── Enums & Core Models ─────────────────────────────────────────────────────

/// Broad tag taxonomy matching `Bayaan/types/adhkar.ts`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum AdhkarBroadTag {
    Daily,
    Prayer,
    Protection,
    Health,
    Travel,
    Food,
    Social,
    Nature,
    Spiritual,
    Home,
    Clothing,
    General,
}

impl AdhkarBroadTag {
    pub const ALL: [Self; 12] = [
        Self::Daily,
        Self::Prayer,
        Self::Protection,
        Self::Health,
        Self::Travel,
        Self::Food,
        Self::Social,
        Self::Nature,
        Self::Spiritual,
        Self::Home,
        Self::Clothing,
        Self::General,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Daily => "daily",
            Self::Prayer => "prayer",
            Self::Protection => "protection",
            Self::Health => "health",
            Self::Travel => "travel",
            Self::Food => "food",
            Self::Social => "social",
            Self::Nature => "nature",
            Self::Spiritual => "spiritual",
            Self::Home => "home",
            Self::Clothing => "clothing",
            Self::General => "general",
        }
    }

    pub fn parse(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "daily" => Self::Daily,
            "prayer" => Self::Prayer,
            "protection" => Self::Protection,
            "health" => Self::Health,
            "travel" => Self::Travel,
            "food" => Self::Food,
            "social" => Self::Social,
            "nature" => Self::Nature,
            "spiritual" => Self::Spiritual,
            "home" => Self::Home,
            "clothing" => Self::Clothing,
            _ => Self::General,
        }
    }
}

/// Home bento section for a super-category (`"main"` vs `"other"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum SuperCategorySection {
    Main,
    Other,
}

/// Bento grid column placement (`"left"` vs `"right"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum BentoColumn {
    Left,
    Right,
}

/// Catalog metadata header from `adhkar.json` `meta`.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct AdhkarCatalogMeta {
    pub total_categories: u32,
    pub total_duas: u32,
    pub audio_source: Option<String>,
    pub source_book: Option<String>,
    pub audio_local_dir: Option<String>,
    pub total_audio_size_mb: Option<f64>,
}

/// One of Bayaan's 29 curated Life-With-Allah-style Adhkar super-categories.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AdhkarSuperCategory {
    pub id: String,
    pub title: String,
    pub arabic_title: String,
    pub color: String,
    pub height_multiplier: u8,
    pub column: BentoColumn,
    pub sort_order: u16,
    pub section: SuperCategorySection,
    pub category_ids: Vec<String>,
    /// Explicit ordered dhikr IDs when present (e.g. `morning-adhkar`, `evening-adhkar`).
    pub dhikr_ids: Option<Vec<String>>,
    /// Per-super-category audio filename overrides (`dhikr_id -> audio_file`).
    pub audio_overrides: HashMap<String, String>,
    /// Total dhikr items resolved inside this super-category.
    pub item_count: u32,
}

/// Rich dhikr / dua record with Arabic, transliteration, translation, virtue/reference,
/// repeat target, and audio metadata.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DhikrEntry {
    pub id: String,
    pub category_id: String,
    pub category_name: String,
    pub arabic: String,
    pub translation: String,
    pub transliteration: String,
    /// Virtue, hadith reference, or Quranic citation (stored as `instruction` in `adhkar.json`).
    pub reference: String,
    pub repeat_count: u16,
    pub audio_url: Option<String>,
    pub audio_file: Option<String>,
    pub order_index: u32,
}

impl DhikrEntry {
    /// Converts into the UniFFI-shared [`bayaan_models::DhikrItem`] DTO.
    pub fn to_model(&self) -> DhikrItem {
        DhikrItem {
            id: self.id.clone(),
            category_id: self.category_id.clone(),
            category_name: self.category_name.clone(),
            arabic: self.arabic.clone(),
            translation: self.translation.clone(),
            transliteration: self.transliteration.clone(),
            instruction: self.reference.clone(),
            repeat_count: self.repeat_count,
            audio_url: self.audio_url.clone(),
            audio_file: self.audio_file.clone(),
            order_index: self.order_index,
        }
    }
}

/// One subcategory group returned inside a [`SuperCategoryAdhkar`] view.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarCategoryGroup {
    pub category_id: String,
    pub category_title: String,
    pub short_title: String,
    pub adhkar: Vec<DhikrEntry>,
}

/// Resolved super-category payload ready for UI rendering or audio session queuing.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SuperCategoryAdhkar {
    pub super_category: AdhkarSuperCategory,
    pub category_groups: Vec<AdhkarCategoryGroup>,
    pub total_items: u32,
    pub skip_subcategory_screen: bool,
}

/// Resolved audio reference for one dhikr (applying super-category overrides when active).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarAudioRef {
    pub dhikr_id: String,
    pub audio_file: Option<String>,
    pub remote_url: Option<String>,
}

impl AdhkarAudioRef {
    /// Returns `true` if `audio_file` exists in the 425-file bundled Adhkar MP3 catalog.
    pub fn is_bundled(&self) -> bool {
        self.audio_file
            .as_deref()
            .is_some_and(has_bundled_adhkar_audio)
    }

    /// Returns `true` if `audio_file` is one of the 19 `adhkar_evening_*.mp3` files.
    pub fn is_evening_audio(&self) -> bool {
        self.audio_file
            .as_deref()
            .is_some_and(|f| BUNDLED_EVENING_AUDIO_FILES.contains(&f))
    }
}

/// Detailed audio resolution metadata including override & bundled-catalog flags.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResolvedAdhkarAudio {
    pub dhikr_id: String,
    pub super_category_id: Option<String>,
    pub audio_file: Option<String>,
    pub default_audio_file: Option<String>,
    pub remote_url: Option<String>,
    pub is_override: bool,
    pub is_bundled: bool,
    pub is_evening_file: bool,
}

/// Audit report verifying all 425 bundled MP3s (406 regular + 19 evening) against the loaded catalog.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarAudioAudit {
    pub total_bundled_mp3s: usize,
    pub regular_mp3s: usize,
    pub evening_mp3s: usize,
    pub active_evening_overrides: usize,
    pub evening_variant_row_mp3s: usize,
    pub referenced_unique_mp3s: usize,
    pub dhikr_with_missing_audio_file: Vec<String>,
    pub unbundled_referenced_files: Vec<String>,
    pub unreferenced_bundled_files: Vec<String>,
}

/// Dark/light theme selector for bundled Adhkar super-category illustrations.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum AdhkarIllustrationTheme {
    Dark,
    Light,
}

/// Bundled dark & light illustration keys and asset paths for one super-category.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarIllustrationSet {
    pub super_category_id: String,
    pub dark_key: String,
    pub light_key: String,
    pub dark_asset_path: String,
    pub light_asset_path: String,
}

/// Morning / Evening period specification mirroring `data/widgets/adhkar-periods.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarPeriodSpec {
    pub period: AdhkarTimeWindow,
    pub super_category_id: String,
    pub title: String,
    pub arabic_title: String,
    pub featured_dhikr_ids: Vec<String>,
}

/// Segment classification from Hisn al-Muslim Arabic marker parsing (`utils/adhkarText.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum AdhkarSegmentKind {
    Dhikr,
    Narration,
    Addition,
}

/// One parsed segment of an Adhkar Arabic text (`utils/adhkarText.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarArabicSegment {
    pub kind: AdhkarSegmentKind,
    pub text: String,
    pub quran_index: Option<usize>,
}

/// Byte offset range `[start, end)` of a Quran passage inside a dhikr's UTF-8 Arabic text.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct AdhkarTextRange {
    pub start: usize,
    pub end: usize,
}

/// Hafs Digital Khatt Quran span inside an Adhkar row (`utils/adhkarQuran.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct AdhkarQuranSpan {
    pub surah: u16,
    pub ayah_from: u16,
    pub ayah_to: u16,
    /// First word of `ayah_from` (1-based). `None` starts at word 1.
    pub word_from: Option<u16>,
    /// Last word of `ayah_to` (1-based). `None` covers the whole ayah including end marker.
    pub word_to: Option<u16>,
}

impl AdhkarQuranSpan {
    /// Returns every validated [`VerseKey`] covered by this span, in ascending ayah order.
    pub fn verse_keys(&self) -> Vec<VerseKey> {
        (self.ayah_from..=self.ayah_to)
            .filter_map(|ayah| VerseKey::new(self.surah, ayah).ok())
            .collect()
    }

    /// Returns `"surah:ayah"` strings covered by this span, in ascending ayah order.
    pub fn verse_key_strings(&self) -> Vec<String> {
        (self.ayah_from..=self.ayah_to)
            .map(|ayah| format!("{}:{ayah}", self.surah))
            .collect()
    }
}

/// Resolved Quran passage ranges and Digital Khatt spans for a mapped dhikr row.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarQuranPassages {
    pub dhikr_id: String,
    pub ranges: Vec<AdhkarTextRange>,
    pub spans: Vec<AdhkarQuranSpan>,
}

/// One item in a Play-All audio queue with overrides already applied (`sessionReducer.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarPlayAllItem {
    pub index: usize,
    pub dhikr_id: String,
    pub category_id: String,
    pub audio_file: Option<String>,
    pub remote_url: Option<String>,
    pub playable: bool,
    pub repeat_count: u16,
    pub preview: String,
}

/// Resolved Play-All audio queue for a super-category, time window, or Saved adhkar list.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarPlayAllQueue {
    pub list_id: String,
    pub list_title: String,
    pub list_arabic_title: Option<String>,
    pub items: Vec<AdhkarPlayAllItem>,
    pub playable_count: usize,
    pub first_playable_index: Option<usize>,
}

impl AdhkarPlayAllQueue {
    /// First index at or after `from` whose item is playable (`nextPlayableIndex`).
    pub fn next_playable_index(&self, from: usize) -> Option<usize> {
        self.items
            .iter()
            .enumerate()
            .skip(from)
            .find_map(|(idx, item)| item.playable.then_some(idx))
    }

    /// Last index strictly before `before` whose item is playable.
    pub fn prev_playable_index(&self, before: usize) -> Option<usize> {
        let cap = before.min(self.items.len());
        self.items[..cap]
            .iter()
            .enumerate()
            .rev()
            .find_map(|(idx, item)| item.playable.then_some(idx))
    }
}

/// Playback mode for an Adhkar audio session (`services/adhkar/playback/types.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum AdhkarPlaybackMode {
    Single,
    All,
}

/// Playback status for an Adhkar audio session (`services/adhkar/playback/types.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum AdhkarPlaybackStatus {
    Loading,
    Playing,
    Paused,
}

/// Play-All button presentation state for a specific list (`sessionReducer.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum PlayAllButtonState {
    Idle,
    Playing,
    Paused,
}

/// Pure, deterministic Adhkar playback session state (`services/adhkar/playback/sessionReducer.ts`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AdhkarSessionState {
    pub list_id: String,
    pub list_title: String,
    pub items: Vec<AdhkarPlayAllItem>,
    pub index: usize,
    pub mode: AdhkarPlaybackMode,
    pub loop_single: bool,
    pub status: AdhkarPlaybackStatus,
    pub error: bool,
    pub track_token: u64,
    pub position_sec: f64,
    pub duration_sec: Option<f64>,
    pub last_active_at_ms: i64,
}

impl AdhkarSessionState {
    /// Returns the active [`AdhkarPlayAllItem`] if `index` is in bounds.
    pub fn current_item(&self) -> Option<&AdhkarPlayAllItem> {
        self.items.get(self.index)
    }

    /// Fraction `(index + 1) / items.len()` matching `AdhkarSessionCard.tsx`.
    pub fn progress_fraction(&self) -> f64 {
        if self.items.is_empty() {
            0.0
        } else {
            ((self.index + 1) as f64 / self.items.len() as f64).clamp(0.0, 1.0)
        }
    }

    /// Remaining items count `items.len() - index - 1` matching `AdhkarSessionCard.tsx`.
    pub fn remaining_items(&self) -> usize {
        self.items
            .len()
            .saturating_sub(self.index.saturating_add(1))
    }
}

/// Pure events accepted by [`reduce_adhkar_session`] (`services/adhkar/playback/sessionReducer.ts`).
#[derive(Debug, Clone, PartialEq)]
pub enum AdhkarSessionEvent {
    PressCard {
        queue: AdhkarPlayAllQueue,
        index: usize,
        loop_single: bool,
    },
    PressPlayAll {
        queue: AdhkarPlayAllQueue,
    },
    SwipedTo {
        list_id: String,
        dhikr_id: String,
    },
    TrackSkipped {
        list_id: String,
        dhikr_id: String,
    },
    TrackEnded {
        token: u64,
    },
    Toggle,
    Stop,
    ToggleLoop,
    PlayStarted {
        token: u64,
    },
    PlayFailed {
        token: u64,
    },
    PlayerPaused,
    PlayerResumed,
    OtherAudioStarted,
    PositionSaved {
        position_sec: f64,
        duration_sec: Option<f64>,
    },
    Restored {
        session: Option<AdhkarSessionState>,
    },
}

/// Multi-entity search results across super-categories, categories, and dhikr items.
#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
pub struct AdhkarSearchResults {
    pub super_categories: Vec<AdhkarSuperCategory>,
    pub categories: Vec<AdhkarCategory>,
    pub adhkar: Vec<DhikrEntry>,
}

/// Persisted daily Tasbih completion state for one super-category.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SuperCategoryDailyProgress {
    pub super_category_id: String,
    pub date_ymd: String,
    pub completed_items: u32,
    pub total_items: u32,
    pub total_taps: u32,
    pub percent_complete: f64,
    pub is_fully_completed: bool,
    pub item_counts: HashMap<String, u32>,
}

// ── Static 29 Super-Categories Registry ─────────────────────────────────────

struct SuperCategorySeed {
    id: &'static str,
    title: &'static str,
    arabic_title: &'static str,
    color: &'static str,
    height_multiplier: u8,
    column: BentoColumn,
    sort_order: u16,
    section: SuperCategorySection,
    category_ids: &'static [&'static str],
}

/// All 29 canonical Bayaan Adhkar super-categories (13 Main + 16 Other),
/// matching `Bayaan/services/database/AdhkarDatabaseService.ts` verbatim.
const SUPER_CATEGORY_SEEDS: [SuperCategorySeed; 29] = [
    // ── Main (13) ───────────────────────────────────────────────────────────
    SuperCategorySeed {
        id: "morning-adhkar",
        title: "Morning",
        arabic_title: "أذكار الصباح",
        color: "#F59E0B",
        height_multiplier: 1,
        column: BentoColumn::Left,
        sort_order: 1,
        section: SuperCategorySection::Main,
        category_ids: &["27"],
    },
    SuperCategorySeed {
        id: "evening-adhkar",
        title: "Evening",
        arabic_title: "أذكار المساء",
        color: "#4F46E5",
        height_multiplier: 1,
        column: BentoColumn::Right,
        sort_order: 1,
        section: SuperCategorySection::Main,
        category_ids: &["27"],
    },
    SuperCategorySeed {
        id: "salah",
        title: "Salah",
        arabic_title: "أذكار الصلاة",
        color: "#059669",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 2,
        section: SuperCategorySection::Main,
        category_ids: &["16", "17", "18", "19", "20", "21", "22", "23", "24"],
    },
    SuperCategorySeed {
        id: "before-sleep",
        title: "Before Sleep",
        arabic_title: "أذكار النوم",
        color: "#6366F1",
        height_multiplier: 3,
        column: BentoColumn::Right,
        sort_order: 2,
        section: SuperCategorySection::Main,
        category_ids: &["28", "29", "30", "31"],
    },
    SuperCategorySeed {
        id: "after-salah",
        title: "After Salah",
        arabic_title: "أذكار بعد الصلاة",
        color: "#10B981",
        height_multiplier: 3,
        column: BentoColumn::Left,
        sort_order: 3,
        section: SuperCategorySection::Main,
        category_ids: &["25", "32", "33"],
    },
    SuperCategorySeed {
        id: "waking-up",
        title: "Waking Up",
        arabic_title: "الاستيقاظ",
        color: "#F97316",
        height_multiplier: 1,
        column: BentoColumn::Right,
        sort_order: 3,
        section: SuperCategorySection::Main,
        category_ids: &["1"],
    },
    SuperCategorySeed {
        id: "salawat",
        title: "Salawat",
        arabic_title: "الصلاة على النبي",
        color: "#EC4899",
        height_multiplier: 1,
        column: BentoColumn::Left,
        sort_order: 4,
        section: SuperCategorySection::Main,
        category_ids: &["107"],
    },
    SuperCategorySeed {
        id: "praises-of-allah",
        title: "Praises of Allah",
        arabic_title: "الحمد والثناء",
        color: "#8B5CF6",
        height_multiplier: 2,
        column: BentoColumn::Right,
        sort_order: 4,
        section: SuperCategorySection::Main,
        category_ids: &["130", "131"],
    },
    SuperCategorySeed {
        id: "istighfar",
        title: "Istighfar",
        arabic_title: "الاستغفار",
        color: "#06B6D4",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 5,
        section: SuperCategorySection::Main,
        category_ids: &["44", "129"],
    },
    SuperCategorySeed {
        id: "nightmares",
        title: "Nightmares",
        arabic_title: "الكوابيس",
        color: "#7C3AED",
        height_multiplier: 3,
        column: BentoColumn::Right,
        sort_order: 5,
        section: SuperCategorySection::Main,
        category_ids: &["31"],
    },
    SuperCategorySeed {
        id: "protection-of-iman",
        title: "Protection of Iman",
        arabic_title: "حماية الإيمان",
        color: "#7C3AED",
        height_multiplier: 1,
        column: BentoColumn::Left,
        sort_order: 6,
        section: SuperCategorySection::Main,
        category_ids: &["40", "42", "45", "88", "92", "94", "128"],
    },
    SuperCategorySeed {
        id: "difficulties-happiness",
        title: "Difficulties & Happiness",
        arabic_title: "الشدة والفرح",
        color: "#F59E0B",
        height_multiplier: 2,
        column: BentoColumn::Right,
        sort_order: 6,
        section: SuperCategorySection::Main,
        category_ids: &["34", "35", "43", "46", "82", "106", "122", "123", "126"],
    },
    SuperCategorySeed {
        id: "quranic-duas",
        title: "Quranic Duas",
        arabic_title: "أدعية قرآنية",
        color: "#0D9488",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 7,
        section: SuperCategorySection::Main,
        category_ids: &["quranic-duas"],
    },
    // ── Other (16) ──────────────────────────────────────────────────────────
    SuperCategorySeed {
        id: "names-of-allah",
        title: "99 Names of Allah",
        arabic_title: "أسماء الله الحسنى",
        color: "#8B5CF6",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 0,
        section: SuperCategorySection::Other,
        category_ids: &["names-of-allah"],
    },
    SuperCategorySeed {
        id: "clothes",
        title: "Clothes",
        arabic_title: "اللباس",
        color: "#6366F1",
        height_multiplier: 1,
        column: BentoColumn::Left,
        sort_order: 1,
        section: SuperCategorySection::Other,
        category_ids: &["2", "3", "4", "5"],
    },
    SuperCategorySeed {
        id: "lavatory-wudu",
        title: "Lavatory & Wudu",
        arabic_title: "الخلاء والوضوء",
        color: "#6B7280",
        height_multiplier: 1,
        column: BentoColumn::Right,
        sort_order: 1,
        section: SuperCategorySection::Other,
        category_ids: &["6", "7", "8", "9"],
    },
    SuperCategorySeed {
        id: "adhan-masjid",
        title: "Adhan & Masjid",
        arabic_title: "الأذان والمسجد",
        color: "#059669",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 2,
        section: SuperCategorySection::Other,
        category_ids: &["12", "13", "14", "15"],
    },
    SuperCategorySeed {
        id: "home",
        title: "Home",
        arabic_title: "المنزل",
        color: "#F97316",
        height_multiplier: 3,
        column: BentoColumn::Right,
        sort_order: 2,
        section: SuperCategorySection::Other,
        category_ids: &["10", "11", "97", "98", "132"],
    },
    SuperCategorySeed {
        id: "istikharah",
        title: "Istikharah",
        arabic_title: "الاستخارة",
        color: "#8B5CF6",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 3,
        section: SuperCategorySection::Other,
        category_ids: &["26"],
    },
    SuperCategorySeed {
        id: "gatherings",
        title: "Gatherings",
        arabic_title: "المجالس",
        color: "#EC4899",
        height_multiplier: 1,
        column: BentoColumn::Right,
        sort_order: 3,
        section: SuperCategorySection::Other,
        category_ids: &["84", "85"],
    },
    SuperCategorySeed {
        id: "food-drink",
        title: "Food & Drink",
        arabic_title: "الطعام والشراب",
        color: "#EF4444",
        height_multiplier: 1,
        column: BentoColumn::Left,
        sort_order: 4,
        section: SuperCategorySection::Other,
        category_ids: &["68", "69", "70", "71", "72", "73", "74", "75", "76"],
    },
    SuperCategorySeed {
        id: "travel",
        title: "Travel",
        arabic_title: "السفر",
        color: "#F59E0B",
        height_multiplier: 2,
        column: BentoColumn::Right,
        sort_order: 4,
        section: SuperCategorySection::Other,
        category_ids: &["95", "96", "99", "100", "101", "102", "103", "104", "105"],
    },
    SuperCategorySeed {
        id: "nature",
        title: "Nature",
        arabic_title: "الطبيعة",
        color: "#06B6D4",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 5,
        section: SuperCategorySection::Other,
        category_ids: &["61", "62", "63", "64", "65", "66", "67", "110", "111"],
    },
    SuperCategorySeed {
        id: "social-interactions",
        title: "Social Interactions",
        arabic_title: "التعاملات الاجتماعية",
        color: "#EC4899",
        height_multiplier: 3,
        column: BentoColumn::Right,
        sort_order: 5,
        section: SuperCategorySection::Other,
        category_ids: &[
            "36", "37", "38", "39", "77", "78", "86", "87", "89", "90", "91", "93", "108", "109",
            "112", "113", "114", "127",
        ],
    },
    SuperCategorySeed {
        id: "hajj-umrah",
        title: "Hajj & Umrah",
        arabic_title: "الحج والعمرة",
        color: "#F59E0B",
        height_multiplier: 2,
        column: BentoColumn::Left,
        sort_order: 6,
        section: SuperCategorySection::Other,
        category_ids: &["115", "116", "117", "118", "119", "120", "121"],
    },
    SuperCategorySeed {
        id: "marriage-children",
        title: "Marriage & Children",
        arabic_title: "الزواج والأولاد",
        color: "#EC4899",
        height_multiplier: 1,
        column: BentoColumn::Right,
        sort_order: 6,
        section: SuperCategorySection::Other,
        category_ids: &["47", "48", "79", "80", "81"],
    },
    SuperCategorySeed {
        id: "death",
        title: "Death",
        arabic_title: "الموت",
        color: "#6B7280",
        height_multiplier: 1,
        column: BentoColumn::Left,
        sort_order: 7,
        section: SuperCategorySection::Other,
        category_ids: &["51", "52", "53", "54", "55", "56", "57", "58", "59", "60"],
    },
    SuperCategorySeed {
        id: "ruqyah-illness",
        title: "Ruqyah & Illness",
        arabic_title: "الرقية والمرض",
        color: "#10B981",
        height_multiplier: 3,
        column: BentoColumn::Right,
        sort_order: 7,
        section: SuperCategorySection::Other,
        category_ids: &["49", "50", "83", "124", "125"],
    },
    SuperCategorySeed {
        id: "money-shopping",
        title: "Money & Shopping",
        arabic_title: "المال والتسوق",
        color: "#F97316",
        height_multiplier: 1,
        column: BentoColumn::Left,
        sort_order: 8,
        section: SuperCategorySection::Other,
        category_ids: &["41"],
    },
];

// ── Adhkar Engine ───────────────────────────────────────────────────────────

/// Thread-safe, zero-I/O-after-load Adhkar catalog and search engine.
#[derive(Debug, Clone)]
pub struct AdhkarEngine {
    meta: AdhkarCatalogMeta,
    source_sha256: Option<String>,
    super_categories: Vec<AdhkarSuperCategory>,
    super_index: HashMap<String, usize>,
    categories: Vec<AdhkarCategory>,
    category_index: HashMap<String, usize>,
    adhkar: Vec<DhikrEntry>,
    dhikr_index: HashMap<String, usize>,
    by_category: HashMap<String, Vec<usize>>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<AdhkarEngine>();
};

impl AdhkarEngine {
    /// Loads Bayaan's `adhkar.json` from a file path (supports v5–v9 schemas).
    pub fn from_json_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read adhkar JSON '{}': {e}",
                path.as_ref().display()
            ),
        })?;
        Self::from_json_str(&content)
    }

    /// Loads `adhkar.json` from disk and verifies its exact v9 SHA-256 fingerprint.
    pub fn from_json_file_verified_v9(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to read adhkar JSON '{}': {e}",
                path.as_ref().display()
            ),
        })?;
        Self::from_json_str_verified_v9(&content)
    }

    /// Parses `adhkar.json` and rejects the payload unless its SHA-256 matches [`ADHKAR_DATA_SHA256_V9`].
    pub fn from_json_str_verified_v9(json: &str) -> BayaanResult<Self> {
        let _ = verify_adhkar_v9_fingerprint(json)?;
        Self::from_json_str(json)
    }

    /// Parses Bayaan's `adhkar.json` string into an indexed [`AdhkarEngine`].
    pub fn from_json_str(json: &str) -> BayaanResult<Self> {
        let sha256 = adhkar_data_sha256(json);
        let raw: RawAdhkarJson =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse adhkar JSON: {e}"),
            })?;

        let categories: Vec<AdhkarCategory> = raw
            .categories
            .into_iter()
            .map(|c| AdhkarCategory {
                id: c.id,
                title: c.title,
                audio_url: c.audio_url,
                broad_tags: c.broad_tags,
                dhikr_count: c.dhikr_count,
            })
            .collect();

        let cat_title_lookup: HashMap<&str, &str> = categories
            .iter()
            .map(|c| (c.id.as_str(), c.title.as_str()))
            .collect();

        let adhkar: Vec<DhikrEntry> = raw
            .adhkar
            .into_iter()
            .map(|d| {
                let category_name = d
                    .category_name
                    .filter(|s| !s.is_empty())
                    .or_else(|| {
                        cat_title_lookup
                            .get(d.category_id.as_str())
                            .map(|s| (*s).to_owned())
                    })
                    .unwrap_or_default();
                DhikrEntry {
                    id: d.id,
                    category_id: d.category_id,
                    category_name,
                    arabic: d.arabic,
                    translation: d.translation.unwrap_or_default(),
                    transliteration: d.transliteration.unwrap_or_default(),
                    reference: d.instruction.unwrap_or_default(),
                    repeat_count: d.repeat_count.max(1),
                    audio_url: d.audio_url,
                    audio_file: d.audio_file,
                    order_index: d.order_index,
                }
            })
            .collect();

        let meta = raw.meta.unwrap_or_else(|| AdhkarCatalogMeta {
            total_categories: categories.len() as u32,
            total_duas: adhkar.len() as u32,
            ..Default::default()
        });

        Ok(Self::build(
            meta,
            Some(sha256),
            categories,
            adhkar,
            raw.super_category_dhikr_ids,
            raw.super_category_audio_overrides,
        ))
    }

    /// Loads Adhkar directly from a Bayaan SQLite `adhkar.db` in read-only mode.
    pub fn from_sqlite(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        if !path_ref.exists() {
            return Err(BayaanError::IoError {
                message: format!("adhkar sqlite file does not exist: {}", path_ref.display()),
            });
        }
        let conn = Connection::open_with_flags(
            path_ref,
            OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(|e| BayaanError::DatabaseError {
            message: format!("failed to open '{}': {e}", path_ref.display()),
        })?;

        // Read categories + tags
        let mut cat_tags: HashMap<String, Vec<String>> = HashMap::new();
        if sqlite_table_exists(&conn, "category_tags")?
            && sqlite_table_exists(&conn, "adhkar_tags")?
        {
            let mut stmt = conn
                .prepare(
                    "SELECT ct.category_id, t.name
                       FROM category_tags ct
                       JOIN adhkar_tags t ON t.id = ct.tag_id",
                )
                .map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_db)?;
            for row in rows {
                let (cid, tag) = row.map_err(map_db)?;
                cat_tags.entry(cid).or_default().push(tag);
            }
        }

        let mut categories = Vec::new();
        {
            let mut stmt = conn
                .prepare("SELECT id, title, dhikr_count FROM adhkar_categories ORDER BY id")
                .map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                    ))
                })
                .map_err(map_db)?;
            for row in rows {
                let (id, title, count_i) = row.map_err(map_db)?;
                let tags = cat_tags.remove(&id).unwrap_or_default();
                categories.push(AdhkarCategory {
                    id,
                    title,
                    audio_url: None,
                    broad_tags: tags,
                    dhikr_count: u32::try_from(count_i.max(0)).unwrap_or(0),
                });
            }
        }

        let cat_titles: HashMap<String, String> = categories
            .iter()
            .map(|c| (c.id.clone(), c.title.clone()))
            .collect();

        let mut adhkar = Vec::new();
        {
            let mut stmt = conn
                .prepare(
                    "SELECT id, category_id, arabic, translation, transliteration,
                            instruction, repeat_count, audio_file, sort_order
                       FROM adhkar
                      ORDER BY category_id, sort_order",
                )
                .map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                        row.get::<_, Option<String>>(3)?,
                        row.get::<_, Option<String>>(4)?,
                        row.get::<_, Option<String>>(5)?,
                        row.get::<_, i64>(6)?,
                        row.get::<_, Option<String>>(7)?,
                        row.get::<_, i64>(8)?,
                    ))
                })
                .map_err(map_db)?;
            for row in rows {
                let (
                    id,
                    category_id,
                    arabic,
                    translation,
                    transliteration,
                    instruction,
                    repeat_i,
                    audio_file,
                    order_i,
                ) = row.map_err(map_db)?;
                let category_name = cat_titles.get(&category_id).cloned().unwrap_or_default();
                adhkar.push(DhikrEntry {
                    id,
                    category_id,
                    category_name,
                    arabic,
                    translation: translation.unwrap_or_default(),
                    transliteration: transliteration.unwrap_or_default(),
                    reference: instruction.unwrap_or_default(),
                    repeat_count: u16::try_from(repeat_i.max(1)).unwrap_or(1),
                    audio_url: None,
                    audio_file,
                    order_index: u32::try_from(order_i.max(0)).unwrap_or(0),
                });
            }
        }

        let mut super_dhikr_ids = HashMap::new();
        let mut super_audio_overrides = HashMap::new();
        if sqlite_table_exists(&conn, "super_categories")?
            && sqlite_col_exists(&conn, "super_categories", "dhikr_ids")?
        {
            let has_overrides = sqlite_col_exists(&conn, "super_categories", "audio_overrides")?;
            let sql = if has_overrides {
                "SELECT id, dhikr_ids, audio_overrides FROM super_categories"
            } else {
                "SELECT id, dhikr_ids, NULL FROM super_categories"
            };
            let mut stmt = conn.prepare(sql).map_err(map_db)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, Option<String>>(1)?,
                        row.get::<_, Option<String>>(2)?,
                    ))
                })
                .map_err(map_db)?;
            for row in rows {
                let (sid, ids_opt, ov_opt) = row.map_err(map_db)?;
                if let Some(ids_json) = ids_opt
                    && let Ok(ids) = serde_json::from_str::<Vec<String>>(&ids_json)
                {
                    super_dhikr_ids.insert(sid.clone(), ids);
                }
                if let Some(ov_json) = ov_opt
                    && let Ok(map) = serde_json::from_str::<HashMap<String, String>>(&ov_json)
                {
                    super_audio_overrides.insert(sid, map);
                }
            }
        }

        let meta = AdhkarCatalogMeta {
            total_categories: categories.len() as u32,
            total_duas: adhkar.len() as u32,
            ..Default::default()
        };

        Ok(Self::build(
            meta,
            None,
            categories,
            adhkar,
            super_dhikr_ids,
            super_audio_overrides,
        ))
    }

    fn build(
        meta: AdhkarCatalogMeta,
        source_sha256: Option<String>,
        categories: Vec<AdhkarCategory>,
        adhkar: Vec<DhikrEntry>,
        mut super_dhikr_ids: HashMap<String, Vec<String>>,
        mut super_audio_overrides: HashMap<String, HashMap<String, String>>,
    ) -> Self {
        let mut category_index = HashMap::with_capacity(categories.len());
        for (i, c) in categories.iter().enumerate() {
            category_index.insert(c.id.clone(), i);
        }

        let mut dhikr_index = HashMap::with_capacity(adhkar.len());
        let mut by_category: HashMap<String, Vec<usize>> = HashMap::new();
        for (i, d) in adhkar.iter().enumerate() {
            dhikr_index.insert(d.id.clone(), i);
            by_category
                .entry(d.category_id.clone())
                .or_default()
                .push(i);
        }
        for indices in by_category.values_mut() {
            indices.sort_by_key(|&i| adhkar[i].order_index);
        }

        let mut super_categories = Vec::with_capacity(SUPER_CATEGORY_SEEDS.len());
        let mut super_index = HashMap::with_capacity(SUPER_CATEGORY_SEEDS.len());
        for (i, seed) in SUPER_CATEGORY_SEEDS.iter().enumerate() {
            let dhikr_ids = super_dhikr_ids.remove(seed.id);
            let audio_overrides = super_audio_overrides.remove(seed.id).unwrap_or_default();

            let item_count = if let Some(ref explicit) = dhikr_ids {
                explicit
                    .iter()
                    .filter(|id| dhikr_index.contains_key(id.as_str()))
                    .count() as u32
            } else {
                seed.category_ids
                    .iter()
                    .map(|cid| by_category.get(*cid).map_or(0, Vec::len))
                    .sum::<usize>() as u32
            };

            super_index.insert(seed.id.to_owned(), i);
            super_categories.push(AdhkarSuperCategory {
                id: seed.id.to_owned(),
                title: seed.title.to_owned(),
                arabic_title: seed.arabic_title.to_owned(),
                color: seed.color.to_owned(),
                height_multiplier: seed.height_multiplier,
                column: seed.column,
                sort_order: seed.sort_order,
                section: seed.section,
                category_ids: seed.category_ids.iter().map(|s| (*s).to_owned()).collect(),
                dhikr_ids,
                audio_overrides,
                item_count,
            });
        }

        Self {
            meta,
            source_sha256,
            super_categories,
            super_index,
            categories,
            category_index,
            adhkar,
            dhikr_index,
            by_category,
        }
    }

    // ── Catalog Queries ─────────────────────────────────────────────────────

    /// Returns catalog metadata header (`total_categories`, `total_duas`, `source_book`, etc.).
    pub fn meta(&self) -> &AdhkarCatalogMeta {
        &self.meta
    }

    /// Returns the lowercase SHA-256 hex digest of the source UTF-8 `adhkar.json`, when loaded from JSON.
    pub fn source_sha256(&self) -> Option<&str> {
        self.source_sha256.as_deref()
    }

    /// Returns the pinned `ADHKAR_DATA_VERSION` (5, 6, 8, or 9) matching `source_sha256`, if known.
    pub fn verified_data_version(&self) -> Option<u32> {
        self.source_sha256
            .as_deref()
            .and_then(adhkar_data_version_for_sha256)
    }

    /// Returns `true` when loaded from exact v9 `adhkar.json` (`ADHKAR_DATA_SHA256_V9`).
    pub fn is_verified_v9(&self) -> bool {
        self.source_sha256
            .as_deref()
            .is_some_and(|hex| hex.eq_ignore_ascii_case(ADHKAR_DATA_SHA256_V9))
    }

    /// Returns all 29 super-categories in canonical section + sort order.
    pub fn super_categories(&self) -> &[AdhkarSuperCategory] {
        &self.super_categories
    }

    /// Returns super-categories filtered by `section` (`Main` = 13, `Other` = 16).
    pub fn super_categories_by_section(
        &self,
        section: SuperCategorySection,
    ) -> Vec<&AdhkarSuperCategory> {
        let mut list: Vec<&AdhkarSuperCategory> = self
            .super_categories
            .iter()
            .filter(|s| s.section == section)
            .collect();
        list.sort_by_key(|s| (s.sort_order, s.id.as_str()));
        list
    }

    /// Splits a section's super-categories into `(left_column, right_column)` for bento layout.
    pub fn bento_columns(
        &self,
        section: SuperCategorySection,
    ) -> (Vec<&AdhkarSuperCategory>, Vec<&AdhkarSuperCategory>) {
        let mut left = Vec::new();
        let mut right = Vec::new();
        for sc in self
            .super_categories
            .iter()
            .filter(|s| s.section == section)
        {
            match sc.column {
                BentoColumn::Left => left.push(sc),
                BentoColumn::Right => right.push(sc),
            }
        }
        left.sort_by_key(|s| s.sort_order);
        right.sort_by_key(|s| s.sort_order);
        (left, right)
    }

    /// Interleaves a section's left and right bento columns into row-major display order,
    /// matching `AdhkarView.tsx:57-71` and `RecitersView.tsx:641-655`.
    pub fn bento_interleaved(&self, section: SuperCategorySection) -> Vec<&AdhkarSuperCategory> {
        let (left, right) = self.bento_columns(section);
        let max_len = left.len().max(right.len());
        let mut out = Vec::with_capacity(left.len() + right.len());
        for i in 0..max_len {
            if let Some(item) = left.get(i) {
                out.push(*item);
            }
            if let Some(item) = right.get(i) {
                out.push(*item);
            }
        }
        out
    }

    /// Returns the dark/light illustration keys & asset paths for a super-category (`constants/adhkarImages.ts`).
    pub fn illustration_for_super_category(&self, super_id: &str) -> Option<AdhkarIllustrationSet> {
        let _ = self.super_category(super_id)?;
        illustration_set_for_super_category(super_id)
    }

    /// Looks up one super-category by its slug ID (e.g. `"morning-adhkar"`).
    pub fn super_category(&self, id: &str) -> Option<&AdhkarSuperCategory> {
        self.super_index.get(id).map(|&i| &self.super_categories[i])
    }

    /// Resolves all dhikr items inside `super_id`, honoring explicit `dhikr_ids` lists
    /// (Morning/Evening) and applying per-super-category `audio_overrides`.
    pub fn adhkar_for_super_category(&self, super_id: &str) -> Option<SuperCategoryAdhkar> {
        let sc = self.super_category(super_id)?.clone();

        let mut category_groups: Vec<AdhkarCategoryGroup> = Vec::new();
        let mut total_items: u32 = 0;

        if let Some(ref explicit_ids) = sc.dhikr_ids {
            let mut resolved: Vec<DhikrEntry> = Vec::with_capacity(explicit_ids.len());
            for id in explicit_ids {
                if let Some(entry) = self.dhikr(id) {
                    let mut item = entry.clone();
                    if let Some(override_file) = sc.audio_overrides.get(id) {
                        item.audio_file = Some(override_file.clone());
                    }
                    resolved.push(item);
                }
            }
            total_items = resolved.len() as u32;

            // Group consecutive items sharing the same category_id (matches AdhkarService.ts)
            for item in resolved {
                let append_existing = category_groups
                    .last()
                    .is_some_and(|g| g.category_id == item.category_id);
                if append_existing {
                    if let Some(last) = category_groups.last_mut() {
                        last.adhkar.push(item);
                    }
                } else {
                    let cat_title = self
                        .category(&item.category_id)
                        .map(|c| c.title.clone())
                        .unwrap_or_else(|| item.category_name.clone());
                    let short_title = shorten_category_title(&cat_title);
                    let cid = item.category_id.clone();
                    category_groups.push(AdhkarCategoryGroup {
                        category_id: cid,
                        category_title: cat_title,
                        short_title,
                        adhkar: vec![item],
                    });
                }
            }
        } else {
            for cid in &sc.category_ids {
                let items: Vec<DhikrEntry> = self
                    .adhkar_in_category(cid)
                    .into_iter()
                    .map(|entry| {
                        let mut item = entry.clone();
                        if let Some(override_file) = sc.audio_overrides.get(&item.id) {
                            item.audio_file = Some(override_file.clone());
                        }
                        item
                    })
                    .collect();
                if items.is_empty() {
                    continue;
                }
                total_items = total_items.saturating_add(items.len() as u32);
                let cat_title = self
                    .category(cid)
                    .map(|c| c.title.clone())
                    .unwrap_or_else(|| items[0].category_name.clone());
                let short_title = shorten_category_title(&cat_title);
                category_groups.push(AdhkarCategoryGroup {
                    category_id: cid.clone(),
                    category_title: cat_title,
                    short_title,
                    adhkar: items,
                });
            }
        }

        let skip_subcategory_screen = sc.category_ids.len() == 1 || sc.dhikr_ids.is_some();

        Some(SuperCategoryAdhkar {
            super_category: sc,
            category_groups,
            total_items,
            skip_subcategory_screen,
        })
    }

    /// Returns all underlying Hisnul Muslim / Quranic Duas / 99 Names categories.
    pub fn categories(&self) -> &[AdhkarCategory] {
        &self.categories
    }

    /// Filters categories by broad tag (e.g. `AdhkarBroadTag::Prayer`).
    pub fn categories_by_tag(&self, tag: AdhkarBroadTag) -> Vec<&AdhkarCategory> {
        let needle = tag.as_str();
        self.categories
            .iter()
            .filter(|c| c.broad_tags.iter().any(|t| t.eq_ignore_ascii_case(needle)))
            .collect()
    }

    /// Looks up one subcategory by ID (e.g. `"27"`, `"quranic-duas"`, `"names-of-allah"`).
    pub fn category(&self, id: &str) -> Option<&AdhkarCategory> {
        self.category_index.get(id).map(|&i| &self.categories[i])
    }

    /// Returns all dhikr items in `category_id` sorted by `order_index ASC`.
    pub fn adhkar_in_category(&self, category_id: &str) -> Vec<&DhikrEntry> {
        self.by_category
            .get(category_id)
            .map(|indices| indices.iter().map(|&i| &self.adhkar[i]).collect())
            .unwrap_or_default()
    }

    /// Looks up a single dhikr by ID.
    pub fn dhikr(&self, id: &str) -> Option<&DhikrEntry> {
        self.dhikr_index.get(id).map(|&i| &self.adhkar[i])
    }

    /// Returns every dhikr item loaded in the catalog.
    pub fn all_adhkar(&self) -> &[DhikrEntry] {
        &self.adhkar
    }

    /// Resolves audio filename & remote fallback URL for `dhikr_id`, applying
    /// `super_category_id` audio overrides (e.g. `evening-adhkar` -> `adhkar_evening_75.mp3`).
    pub fn resolve_audio(
        &self,
        dhikr_id: &str,
        super_category_id: Option<&str>,
    ) -> Option<AdhkarAudioRef> {
        let entry = self.dhikr(dhikr_id)?;
        let overridden_file = super_category_id
            .and_then(|sid| self.super_category(sid))
            .and_then(|sc| sc.audio_overrides.get(dhikr_id))
            .cloned();
        Some(AdhkarAudioRef {
            dhikr_id: entry.id.clone(),
            audio_file: overridden_file.or_else(|| entry.audio_file.clone()),
            remote_url: entry.audio_url.clone(),
        })
    }

    /// Resolves full audio metadata including whether an override was applied and whether
    /// the resulting filename exists in the 425-file bundled MP3 catalog.
    pub fn resolve_audio_detailed(
        &self,
        dhikr_id: &str,
        super_category_id: Option<&str>,
    ) -> Option<ResolvedAdhkarAudio> {
        let entry = self.dhikr(dhikr_id)?;
        let overridden_file = super_category_id
            .and_then(|sid| self.super_category(sid))
            .and_then(|sc| sc.audio_overrides.get(dhikr_id))
            .cloned();
        let is_override = overridden_file.is_some();
        let resolved_file = overridden_file.or_else(|| entry.audio_file.clone());
        let is_bundled = resolved_file
            .as_deref()
            .is_some_and(has_bundled_adhkar_audio);
        let is_evening_file = resolved_file
            .as_deref()
            .is_some_and(|f| BUNDLED_EVENING_AUDIO_FILES.contains(&f));
        Some(ResolvedAdhkarAudio {
            dhikr_id: entry.id.clone(),
            super_category_id: super_category_id.map(str::to_owned),
            audio_file: resolved_file,
            default_audio_file: entry.audio_file.clone(),
            remote_url: entry.audio_url.clone(),
            is_override,
            is_bundled,
            is_evening_file,
        })
    }

    /// Audits the loaded catalog against all 425 bundled MP3 files (406 regular + 19 evening).
    pub fn audit_bundled_audio(&self) -> AdhkarAudioAudit {
        let mut referenced: HashSet<String> = HashSet::new();
        let mut missing_audio_file: Vec<String> = Vec::new();
        let mut unbundled_referenced: Vec<String> = Vec::new();
        let mut evening_variant_row_mp3s: usize = 0;

        for entry in &self.adhkar {
            match entry.audio_file.as_deref().filter(|s| !s.trim().is_empty()) {
                Some(file) => {
                    if BUNDLED_EVENING_AUDIO_FILES.contains(&file) {
                        evening_variant_row_mp3s = evening_variant_row_mp3s.saturating_add(1);
                    }
                    if !has_bundled_adhkar_audio(file) {
                        unbundled_referenced.push(file.to_owned());
                    }
                    referenced.insert(file.to_owned());
                }
                None => missing_audio_file.push(entry.id.clone()),
            }
        }

        let mut active_evening_overrides: usize = 0;
        for sc in &self.super_categories {
            for (dhikr_id, file) in &sc.audio_overrides {
                if self.dhikr_index.contains_key(dhikr_id.as_str()) {
                    if sc.id == "evening-adhkar" {
                        active_evening_overrides = active_evening_overrides.saturating_add(1);
                    }
                    if !has_bundled_adhkar_audio(file) {
                        unbundled_referenced.push(file.clone());
                    }
                    referenced.insert(file.clone());
                }
            }
        }

        let mut unreferenced_bundled: Vec<String> = all_bundled_adhkar_audio_files()
            .into_iter()
            .filter(|f| !referenced.contains(f))
            .collect();
        unbundled_referenced.sort();
        unbundled_referenced.dedup();
        unreferenced_bundled.sort();

        AdhkarAudioAudit {
            total_bundled_mp3s: BUNDLED_ADHKAR_AUDIO_COUNT,
            regular_mp3s: BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT,
            evening_mp3s: BUNDLED_ADHKAR_EVENING_AUDIO_COUNT,
            active_evening_overrides,
            evening_variant_row_mp3s,
            referenced_unique_mp3s: referenced.len(),
            dhikr_with_missing_audio_file: missing_audio_file,
            unbundled_referenced_files: unbundled_referenced,
            unreferenced_bundled_files: unreferenced_bundled,
        }
    }

    /// Resolves Quran passage byte ranges & Digital Khatt spans for `dhikr_id` (`utils/adhkarQuran.ts`).
    pub fn quran_passages_for_dhikr(&self, dhikr_id: &str) -> Option<AdhkarQuranPassages> {
        let entry = self.dhikr(dhikr_id)?;
        resolve_adhkar_quran_passages(&entry.id, &entry.arabic)
    }

    /// Builds a Play-All audio queue for `super_id`, applying super-category audio overrides
    /// (e.g. `evening-adhkar` resolves all 13 `adhkar_evening_*.mp3` overrides + 6 variant rows).
    pub fn build_play_all_queue_for_super_category(
        &self,
        super_id: &str,
    ) -> Option<AdhkarPlayAllQueue> {
        let resolved = self.adhkar_for_super_category(super_id)?;
        let mut items = Vec::with_capacity(resolved.total_items as usize);
        for group in &resolved.category_groups {
            for dhikr in &group.adhkar {
                let index = items.len();
                items.push(dhikr_to_play_all_item(index, dhikr));
            }
        }
        let playable_count = items.iter().filter(|i| i.playable).count();
        let first_playable_index = items.iter().position(|i| i.playable);
        Some(AdhkarPlayAllQueue {
            list_id: resolved.super_category.id,
            list_title: resolved.super_category.title,
            list_arabic_title: Some(resolved.super_category.arabic_title),
            items,
            playable_count,
            first_playable_index,
        })
    }

    /// Builds a Play-All audio queue for the active Morning/Evening clock window at `time`.
    pub fn build_play_all_queue_for_time_window(
        &self,
        time: &LocalTimeContext,
    ) -> Option<AdhkarPlayAllQueue> {
        self.build_play_all_queue_for_super_category(
            Self::active_time_window(time).super_category_id(),
        )
    }

    /// Builds a Play-All audio queue for the Saved adhkar list from ordered `saved_dhikr_ids`.
    pub fn build_play_all_queue_for_saved(&self, saved_dhikr_ids: &[String]) -> AdhkarPlayAllQueue {
        let mut items = Vec::with_capacity(saved_dhikr_ids.len());
        for dhikr_id in saved_dhikr_ids {
            if let Some(entry) = self.dhikr(dhikr_id) {
                let index = items.len();
                items.push(dhikr_to_play_all_item(index, entry));
            }
        }
        let playable_count = items.iter().filter(|i| i.playable).count();
        let first_playable_index = items.iter().position(|i| i.playable);
        AdhkarPlayAllQueue {
            list_id: "saved".to_owned(),
            list_title: "Saved".to_owned(),
            list_arabic_title: None,
            items,
            playable_count,
            first_playable_index,
        }
    }

    /// Builds a Play-All audio queue for Saved adhkar directly from [`UserDb`] (newest first).
    pub fn build_play_all_queue_for_saved_db(
        &self,
        user_db: &UserDb,
    ) -> BayaanResult<AdhkarPlayAllQueue> {
        let ids: Vec<String> = user_db
            .list_favorite_adhkar()?
            .into_iter()
            .map(|fav| fav.dhikr_id)
            .collect();
        Ok(self.build_play_all_queue_for_saved(&ids))
    }

    /// Looks up multiple dhikr entries by ID in one pass, preserving requested order and
    /// skipping unknown IDs (replaces 29-category full catalog scans for Saved Adhkar).
    pub fn adhkar_by_ids(&self, ids: &[&str]) -> Vec<DhikrEntry> {
        let mut out = Vec::with_capacity(ids.len());
        for &id in ids {
            if let Some(entry) = self.dhikr(id) {
                out.push(entry.clone());
            }
        }
        out
    }

    /// Re-hydrates a persisted Adhkar playback session against the live catalog/saved list,
    /// discarding expired or empty sessions and those whose current dhikr is no longer in the list
    /// (`sessionPersistence.ts` `restoreNow`), preserving `position_sec`/`duration_sec`, and
    /// strictly coercing `status` to `Paused` (`home_adhkar_contract_reference.json:1082`).
    pub fn restore_session(
        &self,
        session: AdhkarSessionState,
        saved_ids: &[String],
        tz_offset_seconds: i32,
        now_ms: i64,
    ) -> Option<AdhkarSessionState> {
        if is_adhkar_session_expired(
            &session.list_id,
            session.last_active_at_ms,
            tz_offset_seconds,
            now_ms,
        ) {
            return None;
        }
        let fresh_queue = if session.list_id == "saved" {
            self.build_play_all_queue_for_saved(saved_ids)
        } else {
            self.build_play_all_queue_for_super_category(&session.list_id)?
        };
        if fresh_queue.items.is_empty() || fresh_queue.playable_count == 0 {
            return None;
        }
        let dhikr_id = &session.items.get(session.index)?.dhikr_id;
        let index = fresh_queue
            .items
            .iter()
            .position(|i| i.dhikr_id == *dhikr_id)?;
        let restored = AdhkarSessionState {
            list_id: fresh_queue.list_id,
            list_title: fresh_queue.list_title,
            items: fresh_queue.items,
            index,
            mode: session.mode,
            loop_single: session.loop_single,
            status: AdhkarPlaybackStatus::Paused,
            error: false,
            track_token: session.track_token.max(1),
            position_sec: session.position_sec.max(0.0),
            duration_sec: session.duration_sec,
            last_active_at_ms: session.last_active_at_ms,
        };
        reduce_adhkar_session(
            None,
            AdhkarSessionEvent::Restored {
                session: Some(restored),
            },
            now_ms,
        )
    }

    /// Resolves the widget Adhkar period (`04:00..11:59` Morning, `12:00..03:59` Evening)
    /// and returns its featured dhikr items with evening audio overrides applied when in Evening.
    pub fn featured_dhikr_for_period(&self, period: AdhkarTimeWindow) -> Vec<DhikrEntry> {
        let spec = adhkar_period_spec(period);
        let overrides = self
            .super_category(&spec.super_category_id)
            .map(|sc| &sc.audio_overrides);
        let mut out = Vec::with_capacity(spec.featured_dhikr_ids.len());
        for id in &spec.featured_dhikr_ids {
            if let Some(entry) = self.dhikr(id) {
                let mut item = entry.clone();
                if let Some(ov) = overrides.and_then(|map| map.get(id.as_str())) {
                    item.audio_file = Some(ov.clone());
                }
                out.push(item);
            }
        }
        out
    }

    /// Resolves the full [`SuperCategoryAdhkar`] payload for the widget period at `time`.
    pub fn adhkar_for_widget_period(&self, time: &LocalTimeContext) -> Option<SuperCategoryAdhkar> {
        self.adhkar_for_super_category(widget_adhkar_period(time).super_category_id())
    }

    /// Searches across super-categories, categories, and dhikr items (Arabic with
    /// diacritics normalized, transliteration, English translation, and virtues/references).
    pub fn search(&self, query: &str, limit: usize) -> AdhkarSearchResults {
        let trimmed = query.trim();
        if trimmed.is_empty() || limit == 0 {
            return AdhkarSearchResults::default();
        }
        let q_latin = trimmed.to_lowercase();
        let q_arabic = normalize_arabic_for_search(trimmed);

        let super_categories: Vec<AdhkarSuperCategory> = self
            .super_categories
            .iter()
            .filter(|sc| {
                sc.title.to_lowercase().contains(&q_latin)
                    || (!q_arabic.is_empty()
                        && normalize_arabic_for_search(&sc.arabic_title).contains(&q_arabic))
            })
            .take(limit)
            .cloned()
            .collect();

        let categories: Vec<AdhkarCategory> = self
            .categories
            .iter()
            .filter(|c| {
                c.title.to_lowercase().contains(&q_latin)
                    || shorten_category_title(&c.title)
                        .to_lowercase()
                        .contains(&q_latin)
                    || c.broad_tags
                        .iter()
                        .any(|t| t.to_lowercase().contains(&q_latin))
            })
            .take(limit)
            .cloned()
            .collect();

        let mut scored: Vec<(u8, usize)> = Vec::new();
        for (idx, d) in self.adhkar.iter().enumerate() {
            let score = if !q_arabic.is_empty()
                && normalize_arabic_for_search(&d.arabic).contains(&q_arabic)
            {
                3
            } else if d.translation.to_lowercase().contains(&q_latin)
                || d.transliteration.to_lowercase().contains(&q_latin)
            {
                2
            } else if d.reference.to_lowercase().contains(&q_latin)
                || d.category_name.to_lowercase().contains(&q_latin)
            {
                1
            } else {
                0
            };
            if score > 0 {
                scored.push((score, idx));
            }
        }
        scored.sort_by(|a, b| b.0.cmp(&a.0).then_with(|| a.1.cmp(&b.1)));

        let adhkar = scored
            .into_iter()
            .take(limit)
            .map(|(_, i)| self.adhkar[i].clone())
            .collect();

        AdhkarSearchResults {
            super_categories,
            categories,
            adhkar,
        }
    }

    // ── UserDb Tasbih & Streak Integration ──────────────────────────────────

    /// Increments the persisted daily Tasbih counter for `dhikr_id` (optionally scoped
    /// to `super_category_id` when that super-category has an explicit list like Morning/Evening).
    pub fn increment_tasbih(
        &self,
        user_db: &UserDb,
        dhikr_id: &str,
        super_category_id: Option<&str>,
        date_ymd: &str,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        let entry = self.dhikr(dhikr_id).ok_or_else(|| BayaanError::NotFound {
            entity: "dhikr".to_owned(),
            key: dhikr_id.to_owned(),
        })?;
        let key = self.count_key_for(dhikr_id, super_category_id);
        user_db.increment_tasbih(&key, date_ymd, u32::from(entry.repeat_count), now_ms)
    }

    /// Resets the persisted daily Tasbih counter for `dhikr_id` on `date_ymd`.
    pub fn reset_tasbih(
        &self,
        user_db: &UserDb,
        dhikr_id: &str,
        super_category_id: Option<&str>,
        date_ymd: &str,
        now_ms: i64,
    ) -> BayaanResult<()> {
        let key = self.count_key_for(dhikr_id, super_category_id);
        user_db.reset_tasbih(&key, date_ymd, now_ms)
    }

    /// Computes daily completion progress across every dhikr inside `super_id`.
    pub fn daily_progress_for_super_category(
        &self,
        user_db: &UserDb,
        super_id: &str,
        date_ymd: &str,
    ) -> BayaanResult<SuperCategoryDailyProgress> {
        let resolved =
            self.adhkar_for_super_category(super_id)
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "adhkar_super_category".to_owned(),
                    key: super_id.to_owned(),
                })?;

        let day_records = user_db.list_tasbih_for_date(date_ymd)?;
        let by_key: HashMap<&str, &TasbihProgress> = day_records
            .iter()
            .map(|r| (r.dhikr_key.as_str(), r))
            .collect();

        let mut item_counts = HashMap::new();
        let mut completed_items: u32 = 0;
        let mut total_taps: u32 = 0;
        let mut seen_ids = HashSet::new();
        let mut total_items: u32 = 0;

        for group in &resolved.category_groups {
            for item in &group.adhkar {
                if !seen_ids.insert(item.id.as_str()) {
                    continue;
                }
                total_items = total_items.saturating_add(1);
                let key = dhikr_count_key(
                    &item.id,
                    if resolved.super_category.dhikr_ids.is_some() {
                        Some(super_id)
                    } else {
                        None
                    },
                );
                if let Some(rec) = by_key.get(key.as_str()) {
                    item_counts.insert(item.id.clone(), rec.count);
                    total_taps = total_taps.saturating_add(rec.count);
                    if rec.count >= u32::from(item.repeat_count) {
                        completed_items = completed_items.saturating_add(1);
                    }
                }
            }
        }

        let percent_complete = if total_items == 0 {
            0.0
        } else {
            (f64::from(completed_items) / f64::from(total_items)) * 100.0
        };

        Ok(SuperCategoryDailyProgress {
            super_category_id: super_id.to_owned(),
            date_ymd: date_ymd.to_owned(),
            completed_items,
            total_items,
            total_taps,
            percent_complete,
            is_fully_completed: total_items > 0 && completed_items >= total_items,
            item_counts,
        })
    }

    /// Returns global daily & lifetime Tasbih streak statistics from [`UserDb`].
    pub fn tasbih_stats(&self, user_db: &UserDb, today_ymd: &str) -> BayaanResult<TasbihStats> {
        user_db.tasbih_stats(today_ymd)
    }

    // ── Deterministic `LocalTimeContext` Helpers (Home / CarPlay / Widgets) ──

    /// Returns the active clock-based Adhkar window (`Morning` 04:00..14:59, `Evening` 15:00..03:59).
    pub const fn active_time_window(time: &LocalTimeContext) -> AdhkarTimeWindow {
        time.adhkar_clock_window()
    }

    /// Returns the situational highlighted Adhkar super-category ID for `time`:
    /// - `"morning-adhkar"` (`04:00..=10:59`)
    /// - `"evening-adhkar"` (`17:00..=20:59`)
    /// - `"before-sleep"` (`21:00..=03:59`)
    /// - `None` during midday (`11:00..=16:59`)
    pub const fn situational_super_category_id(time: &LocalTimeContext) -> Option<&'static str> {
        if time.is_situational_morning_adhkar() {
            Some("morning-adhkar")
        } else if time.is_situational_evening_adhkar() {
            Some("evening-adhkar")
        } else if time.is_bedtime_mulk_window() {
            Some("before-sleep")
        } else {
            None
        }
    }

    /// Returns the featured Morning or Evening super-category for `time`.
    pub fn featured_super_category_for_time(
        &self,
        time: &LocalTimeContext,
    ) -> Option<&AdhkarSuperCategory> {
        self.super_category(Self::active_time_window(time).super_category_id())
    }

    /// Resolves the full [`SuperCategoryAdhkar`] payload for the active Morning/Evening window.
    pub fn adhkar_for_time_window(&self, time: &LocalTimeContext) -> Option<SuperCategoryAdhkar> {
        self.adhkar_for_super_category(Self::active_time_window(time).super_category_id())
    }

    /// Increments daily Tasbih progress for `dhikr_id` using the deterministic local calendar date
    /// from [`LocalTimeContext`].
    pub fn increment_tasbih_at(
        &self,
        user_db: &UserDb,
        dhikr_id: &str,
        super_category_id: Option<&str>,
        time: &LocalTimeContext,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        self.increment_tasbih(user_db, dhikr_id, super_category_id, &date_ymd, now_ms)
    }

    /// Computes super-category daily completion progress for `time.date_ymd()`.
    pub fn daily_progress_for_super_category_at(
        &self,
        user_db: &UserDb,
        super_id: &str,
        time: &LocalTimeContext,
    ) -> BayaanResult<SuperCategoryDailyProgress> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        self.daily_progress_for_super_category(user_db, super_id, &date_ymd)
    }

    /// Returns the global [`AdhkarDailySummary`] from [`UserDb`] for `time`.
    pub fn daily_summary_at(
        &self,
        user_db: &UserDb,
        time: &LocalTimeContext,
    ) -> BayaanResult<AdhkarDailySummary> {
        user_db.get_adhkar_daily_summary(time)
    }

    /// Computes the canonical Tasbih count key for `(dhikr_id, super_category_id)`.
    pub fn count_key_for(&self, dhikr_id: &str, super_category_id: Option<&str>) -> String {
        let scoped = super_category_id.filter(|sid| {
            self.super_category(sid)
                .is_some_and(|sc| sc.dhikr_ids.is_some())
        });
        dhikr_count_key(dhikr_id, scoped)
    }
}

// ── Public Helper Functions ─────────────────────────────────────────────────

/// Builds the canonical `dhikr_counts` key matching `Bayaan/services/adhkar/dhikrCountKey.ts`:
/// `"<super_id>:<dhikr_id>"` for explicit-list super-categories (`morning-adhkar`,
/// `evening-adhkar`), or plain `"<dhikr_id>"` elsewhere.
pub fn dhikr_count_key(dhikr_id: &str, explicit_super_category_id: Option<&str>) -> String {
    match explicit_super_category_id {
        Some(sid) if !sid.is_empty() => format!("{sid}:{dhikr_id}"),
        _ => dhikr_id.to_owned(),
    }
}

// ── Fingerprint, Bundled Audio, Illustration & Period Helpers ───────────────

/// Computes the lowercase hex SHA-256 fingerprint of UTF-8 `data/adhkar.json`,
/// matching `scripts/adhkar-content/dataFingerprint.ts`.
pub fn adhkar_data_sha256(utf8_json: &str) -> String {
    let digest = Sha256::digest(utf8_json.as_bytes());
    let mut hex = String::with_capacity(digest.len() * 2);
    for byte in digest {
        use std::fmt::Write;
        let _ = write!(&mut hex, "{byte:02x}");
    }
    hex
}

/// Maps a SHA-256 hex digest to its pinned `ADHKAR_DATA_VERSION` (5, 6, 8, or 9), if known.
pub fn adhkar_data_version_for_sha256(sha256_hex: &str) -> Option<u32> {
    ADHKAR_DATA_FINGERPRINTS
        .iter()
        .find_map(|&(ver, fp)| fp.eq_ignore_ascii_case(sha256_hex).then_some(ver))
}

/// Verifies that `utf8_json` matches the exact v9 SHA-256 fingerprint ([`ADHKAR_DATA_SHA256_V9`]).
pub fn verify_adhkar_v9_fingerprint(utf8_json: &str) -> BayaanResult<String> {
    let actual = adhkar_data_sha256(utf8_json);
    if actual.eq_ignore_ascii_case(ADHKAR_DATA_SHA256_V9) {
        Ok(actual)
    } else {
        Err(BayaanError::InvalidArgument {
            message: format!(
                "adhkar.json SHA-256 mismatch: expected v{ADHKAR_DATA_VERSION} '{ADHKAR_DATA_SHA256_V9}', got '{actual}'"
            ),
        })
    }
}

/// Returns `true` if `audio_file` is one of Bayaan's 425 bundled MP3 files
/// (`adhkar_1.mp3..=adhkar_406.mp3` + 19 `adhkar_evening_*.mp3`), matching `utils/adhkarAudio.ts`.
pub fn has_bundled_adhkar_audio(audio_file: &str) -> bool {
    if BUNDLED_EVENING_AUDIO_FILES.contains(&audio_file) {
        return true;
    }
    let Some(rest) = audio_file.strip_prefix("adhkar_") else {
        return false;
    };
    let Some(num_str) = rest.strip_suffix(".mp3") else {
        return false;
    };
    if num_str.is_empty()
        || num_str.starts_with('0')
        || !num_str.bytes().all(|b| b.is_ascii_digit())
    {
        return false;
    }
    num_str
        .parse::<u16>()
        .is_ok_and(|n| (1..=BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT as u16).contains(&n))
}

/// Returns all 425 canonical bundled MP3 filenames (406 numbered + 19 evening)
/// matching `utils/adhkarAudio.ts` `getAllAudioFiles()`.
pub fn all_bundled_adhkar_audio_files() -> Vec<String> {
    let mut files = Vec::with_capacity(BUNDLED_ADHKAR_AUDIO_COUNT);
    for n in 1..=BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT {
        files.push(format!("adhkar_{n}.mp3"));
    }
    for &evening in &BUNDLED_EVENING_AUDIO_FILES {
        files.push(evening.to_owned());
    }
    files
}

/// Returns dark & light illustration keys and asset paths for a canonical super-category ID.
pub fn illustration_set_for_super_category(
    super_category_id: &str,
) -> Option<AdhkarIllustrationSet> {
    let exists = SUPER_CATEGORY_SEEDS
        .iter()
        .any(|s| s.id == super_category_id);
    if !exists {
        return None;
    }
    Some(AdhkarIllustrationSet {
        super_category_id: super_category_id.to_owned(),
        dark_key: format!("{super_category_id}-dark"),
        light_key: format!("{super_category_id}-light"),
        dark_asset_path: format!("assets/images/adhkar/{super_category_id}-dark.png"),
        light_asset_path: format!("assets/images/adhkar/{super_category_id}-light.png"),
    })
}

/// Returns the dark or light illustration key (`"{super_id}-dark"` / `"{super_id}-light"`)
/// for a canonical super-category ID (`constants/adhkarImages.ts`).
pub fn illustration_key_for_super_category(
    super_category_id: &str,
    theme: AdhkarIllustrationTheme,
) -> Option<String> {
    let set = illustration_set_for_super_category(super_category_id)?;
    Some(match theme {
        AdhkarIllustrationTheme::Dark => set.dark_key,
        AdhkarIllustrationTheme::Light => set.light_key,
    })
}

/// Returns all 29 super-category dark/light illustration sets in canonical seed order.
pub fn all_adhkar_illustration_sets() -> Vec<AdhkarIllustrationSet> {
    SUPER_CATEGORY_SEEDS
        .iter()
        .map(|s| AdhkarIllustrationSet {
            super_category_id: s.id.to_owned(),
            dark_key: format!("{}-dark", s.id),
            light_key: format!("{}-light", s.id),
            dark_asset_path: format!("assets/images/adhkar/{}-dark.png", s.id),
            light_asset_path: format!("assets/images/adhkar/{}-light.png", s.id),
        })
        .collect()
}

/// Returns all 58 dark & light illustration keys (29 super-categories x 2 themes).
pub fn all_adhkar_illustration_keys() -> Vec<String> {
    let mut keys = Vec::with_capacity(BUNDLED_ADHKAR_ILLUSTRATION_COUNT);
    for s in &SUPER_CATEGORY_SEEDS {
        keys.push(format!("{}-dark", s.id));
        keys.push(format!("{}-light", s.id));
    }
    keys
}

/// Widget Adhkar period rule matching `modules/bayaan-widgets/src/contextRules.ts`
/// & `targets/widgets/Support/ContentLogic.swift`:
/// `Morning` (`04:00..=11:59` local) vs `Evening` (`12:00..=03:59` local).
pub const fn widget_adhkar_period(time: &LocalTimeContext) -> AdhkarTimeWindow {
    if time.hour >= 4 && time.hour < 12 {
        AdhkarTimeWindow::Morning
    } else {
        AdhkarTimeWindow::Evening
    }
}

/// Returns the canonical Morning or Evening period metadata (`data/widgets/adhkar-periods.json`).
pub fn adhkar_period_spec(period: AdhkarTimeWindow) -> AdhkarPeriodSpec {
    match period {
        AdhkarTimeWindow::Morning => AdhkarPeriodSpec {
            period,
            super_category_id: "morning-adhkar".to_owned(),
            title: "Morning Adhkar".to_owned(),
            arabic_title: "أذكار الصباح".to_owned(),
            featured_dhikr_ids: MORNING_PERIOD_FEATURED_IDS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
        },
        AdhkarTimeWindow::Evening => AdhkarPeriodSpec {
            period,
            super_category_id: "evening-adhkar".to_owned(),
            title: "Evening Adhkar".to_owned(),
            arabic_title: "أذكار المساء".to_owned(),
            featured_dhikr_ids: EVENING_PERIOD_FEATURED_IDS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
        },
    }
}

/// Computes the UTC Unix millisecond timestamp of the first local Adhkar window boundary
/// (`04:00` or `15:00` local) strictly after `time`, matching `nextWindowBoundaryAfter`
/// in `services/adhkar/timeWindows.ts`.
pub const fn next_adhkar_window_boundary_ms(time: &LocalTimeContext) -> i64 {
    let days = time.local_epoch_day();
    let tz = time.tz_offset_seconds as i64;
    let boundary_local_secs = if time.hour < 4 {
        days.saturating_mul(86_400).saturating_add(4 * 3_600)
    } else if time.hour < 15 {
        days.saturating_mul(86_400).saturating_add(15 * 3_600)
    } else {
        days.saturating_add(1)
            .saturating_mul(86_400)
            .saturating_add(4 * 3_600)
    };
    boundary_local_secs.saturating_sub(tz).saturating_mul(1_000)
}

/// Computes the first local `04:00` or `15:00` boundary strictly after `unix_ms` in `tz_offset_seconds`.
pub fn next_adhkar_window_boundary_after_ms(unix_ms: i64, tz_offset_seconds: i32) -> i64 {
    let ctx = LocalTimeContext::from_unix_ms_with_offset(unix_ms, tz_offset_seconds);
    let days = ctx.local_epoch_day();
    let tz = i64::from(tz_offset_seconds);
    let candidates = [
        days.saturating_mul(86_400)
            .saturating_add(4 * 3_600)
            .saturating_sub(tz)
            .saturating_mul(1_000),
        days.saturating_mul(86_400)
            .saturating_add(15 * 3_600)
            .saturating_sub(tz)
            .saturating_mul(1_000),
        days.saturating_add(1)
            .saturating_mul(86_400)
            .saturating_add(4 * 3_600)
            .saturating_sub(tz)
            .saturating_mul(1_000),
    ];
    candidates
        .into_iter()
        .find(|&c| c > unix_ms)
        .unwrap_or(candidates[2])
}

/// Returns `true` if a persisted Adhkar playback session has expired at `now_unix_ms`,
/// matching `services/adhkar/playback/sessionPersistence.ts:15-39`:
/// - Period lists (`"morning-adhkar"`, `"evening-adhkar"`) expire at the first `04:00` or `15:00`
///   local boundary strictly after `last_active_unix_ms`.
/// - All other lists expire after 24 hours (`86_400_000` ms).
pub fn is_adhkar_session_expired(
    list_id: &str,
    last_active_unix_ms: i64,
    tz_offset_seconds: i32,
    now_unix_ms: i64,
) -> bool {
    if now_unix_ms < last_active_unix_ms {
        return false;
    }
    if matches!(list_id, "morning-adhkar" | "evening-adhkar") {
        now_unix_ms >= next_adhkar_window_boundary_after_ms(last_active_unix_ms, tz_offset_seconds)
    } else {
        now_unix_ms.saturating_sub(last_active_unix_ms) >= ADHKAR_SESSION_MAX_AGE_MS
    }
}

// ── Play-All Session Reducer (`services/adhkar/playback/sessionReducer.ts`) ─

/// Computes the Play-All button presentation state for `list_id` (`sessionReducer.ts:111-118`).
pub fn play_all_button_state(
    session: Option<&AdhkarSessionState>,
    list_id: &str,
) -> PlayAllButtonState {
    let Some(s) = session else {
        return PlayAllButtonState::Idle;
    };
    if s.mode != AdhkarPlaybackMode::All || s.list_id != list_id {
        return PlayAllButtonState::Idle;
    }
    if s.status == AdhkarPlaybackStatus::Paused {
        PlayAllButtonState::Paused
    } else {
        PlayAllButtonState::Playing
    }
}

/// Pure Adhkar playback state reducer matching `services/adhkar/playback/sessionReducer.ts`.
pub fn reduce_adhkar_session(
    state: Option<AdhkarSessionState>,
    event: AdhkarSessionEvent,
    now_ms: i64,
) -> Option<AdhkarSessionState> {
    let prev_token = state.as_ref().map_or(0, |s| s.track_token);
    match event {
        AdhkarSessionEvent::PressCard {
            queue,
            index,
            loop_single,
        } => {
            let Some(target) = queue.items.get(index) else {
                return state;
            };
            if !target.playable {
                return state;
            }
            if let Some(s) = state {
                if s.list_id == queue.list_id
                    && s.current_item()
                        .is_some_and(|c| c.dhikr_id == target.dhikr_id)
                {
                    return toggle_session(s, now_ms);
                }
                if s.mode == AdhkarPlaybackMode::All && s.list_id == queue.list_id {
                    let updated = AdhkarSessionState {
                        items: queue.items,
                        ..s
                    };
                    return Some(move_session_to(updated, index, false, now_ms));
                }
            }
            Some(start_session(
                queue,
                index,
                AdhkarPlaybackMode::Single,
                prev_token,
                now_ms,
                loop_single,
            ))
        }
        AdhkarSessionEvent::PressPlayAll { queue } => {
            if state
                .as_ref()
                .is_some_and(|s| s.mode == AdhkarPlaybackMode::All && s.list_id == queue.list_id)
            {
                return state.and_then(|s| toggle_session(s, now_ms));
            }
            let Some(first) = queue.next_playable_index(0) else {
                return state;
            };
            Some(start_session(
                queue,
                first,
                AdhkarPlaybackMode::All,
                prev_token,
                now_ms,
                false,
            ))
        }
        AdhkarSessionEvent::SwipedTo { list_id, dhikr_id } => {
            let s = state?;
            if s.mode != AdhkarPlaybackMode::All || s.list_id != list_id {
                return Some(s);
            }
            let Some(index) = s.items.iter().position(|i| i.dhikr_id == dhikr_id) else {
                return Some(s);
            };
            if index == s.index {
                return Some(s);
            }
            let keep_paused = s.status == AdhkarPlaybackStatus::Paused;
            Some(move_session_to(s, index, keep_paused, now_ms))
        }
        AdhkarSessionEvent::TrackSkipped { list_id, dhikr_id } => {
            let s = state?;
            if s.mode != AdhkarPlaybackMode::All || s.list_id != list_id {
                return Some(s);
            }
            let Some(index) = s.items.iter().position(|i| i.dhikr_id == dhikr_id) else {
                return Some(s);
            };
            if index == s.index {
                return Some(s);
            }
            Some(move_session_to(s, index, false, now_ms))
        }
        AdhkarSessionEvent::TrackEnded { token } => {
            let s = state?;
            if token != s.track_token {
                return Some(s);
            }
            if s.mode == AdhkarPlaybackMode::Single {
                return None;
            }
            let next = next_playable_in_slice(&s.items, s.index.saturating_add(1))?;
            Some(move_session_to(s, next, false, now_ms))
        }
        AdhkarSessionEvent::Toggle => state.and_then(|s| toggle_session(s, now_ms)),
        AdhkarSessionEvent::Stop => None,
        AdhkarSessionEvent::ToggleLoop => state.map(|mut s| {
            if s.mode == AdhkarPlaybackMode::Single {
                s.loop_single = !s.loop_single;
                s.last_active_at_ms = now_ms;
            }
            s
        }),
        AdhkarSessionEvent::PlayStarted { token } => state.map(|mut s| {
            if token == s.track_token && s.status == AdhkarPlaybackStatus::Loading {
                s.status = AdhkarPlaybackStatus::Playing;
                s.error = false;
            }
            s
        }),
        AdhkarSessionEvent::PlayFailed { token } => state.map(|mut s| {
            if token == s.track_token {
                s.status = AdhkarPlaybackStatus::Paused;
                s.error = true;
            }
            s
        }),
        AdhkarSessionEvent::PlayerPaused => state.map(|mut s| {
            if s.status == AdhkarPlaybackStatus::Playing {
                s.status = AdhkarPlaybackStatus::Paused;
                s.last_active_at_ms = now_ms;
            }
            s
        }),
        AdhkarSessionEvent::PlayerResumed => state.and_then(|mut s| {
            if s.status != AdhkarPlaybackStatus::Paused {
                return Some(s);
            }
            if is_silent_all_row(&s) {
                return resume_on_silent_row(s, now_ms);
            }
            s.status = AdhkarPlaybackStatus::Playing;
            s.error = false;
            s.last_active_at_ms = now_ms;
            Some(s)
        }),
        AdhkarSessionEvent::OtherAudioStarted => state.map(|mut s| {
            if s.status != AdhkarPlaybackStatus::Paused {
                s.status = AdhkarPlaybackStatus::Paused;
                s.last_active_at_ms = now_ms;
            }
            s
        }),
        AdhkarSessionEvent::PositionSaved {
            position_sec,
            duration_sec,
        } => state.map(|mut s| {
            s.position_sec = position_sec;
            if let Some(dur) = duration_sec {
                s.duration_sec = Some(dur);
            }
            s
        }),
        AdhkarSessionEvent::Restored { session } => session.map(|mut s| {
            // Cold-start restored sessions MUST start Paused so UI never displays fake live playback
            // while AVPlayer/MediaPlayer is idle (`home_adhkar_contract_reference.json:1082`).
            s.status = AdhkarPlaybackStatus::Paused;
            s.error = false;
            s
        }),
    }
}

fn dhikr_to_play_all_item(index: usize, dhikr: &DhikrEntry) -> AdhkarPlayAllItem {
    let playable = dhikr
        .audio_file
        .as_deref()
        .is_some_and(has_bundled_adhkar_audio);
    AdhkarPlayAllItem {
        index,
        dhikr_id: dhikr.id.clone(),
        category_id: dhikr.category_id.clone(),
        audio_file: dhikr.audio_file.clone(),
        remote_url: dhikr.audio_url.clone(),
        playable,
        repeat_count: dhikr.repeat_count,
        preview: adhkar_preview_text(&dhikr.arabic),
    }
}

fn next_playable_in_slice(items: &[AdhkarPlayAllItem], from: usize) -> Option<usize> {
    items
        .iter()
        .enumerate()
        .skip(from)
        .find_map(|(i, item)| item.playable.then_some(i))
}

fn start_session(
    queue: AdhkarPlayAllQueue,
    index: usize,
    mode: AdhkarPlaybackMode,
    previous_token: u64,
    now_ms: i64,
    loop_single: bool,
) -> AdhkarSessionState {
    AdhkarSessionState {
        list_id: queue.list_id,
        list_title: queue.list_title,
        items: queue.items,
        index,
        mode,
        loop_single,
        status: AdhkarPlaybackStatus::Loading,
        error: false,
        track_token: previous_token.saturating_add(1),
        position_sec: 0.0,
        duration_sec: None,
        last_active_at_ms: now_ms,
    }
}

fn move_session_to(
    mut session: AdhkarSessionState,
    index: usize,
    keep_paused: bool,
    now_ms: i64,
) -> AdhkarSessionState {
    let playable = session.items.get(index).is_some_and(|i| i.playable);
    session.index = index;
    session.status = if !playable || keep_paused {
        AdhkarPlaybackStatus::Paused
    } else {
        AdhkarPlaybackStatus::Loading
    };
    session.error = false;
    session.track_token = session.track_token.saturating_add(1);
    session.position_sec = 0.0;
    session.duration_sec = None;
    session.last_active_at_ms = now_ms;
    session
}

fn is_silent_all_row(session: &AdhkarSessionState) -> bool {
    session.mode == AdhkarPlaybackMode::All
        && !session.items.get(session.index).is_some_and(|i| i.playable)
}

fn resume_on_silent_row(session: AdhkarSessionState, now_ms: i64) -> Option<AdhkarSessionState> {
    let next = next_playable_in_slice(&session.items, session.index)?;
    Some(move_session_to(session, next, false, now_ms))
}

fn toggle_session(mut session: AdhkarSessionState, now_ms: i64) -> Option<AdhkarSessionState> {
    if session.status == AdhkarPlaybackStatus::Paused {
        if is_silent_all_row(&session) {
            return resume_on_silent_row(session, now_ms);
        }
        session.status = AdhkarPlaybackStatus::Loading;
        session.error = false;
        session.last_active_at_ms = now_ms;
        Some(session)
    } else {
        session.status = AdhkarPlaybackStatus::Paused;
        session.last_active_at_ms = now_ms;
        Some(session)
    }
}

// ── Quran Passage Reference Resolution (`utils/adhkarQuran.ts`) ─────────────

const fn full_span(surah: u16, ayah_from: u16, ayah_to: u16) -> AdhkarQuranSpan {
    AdhkarQuranSpan {
        surah,
        ayah_from,
        ayah_to,
        word_from: None,
        word_to: None,
    }
}

const fn partial_span(
    surah: u16,
    ayah: u16,
    word_from: u16,
    word_to: Option<u16>,
) -> AdhkarQuranSpan {
    AdhkarQuranSpan {
        surah,
        ayah_from: ayah,
        ayah_to: ayah,
        word_from: Some(word_from),
        word_to,
    }
}

const AL_IKHLAS_SPAN: AdhkarQuranSpan = full_span(112, 1, 4);
const AL_FALAQ_SPAN: AdhkarQuranSpan = full_span(113, 1, 5);
const AN_NAS_SPAN: AdhkarQuranSpan = full_span(114, 1, 6);
const AYAT_AL_KURSI_SPAN: AdhkarQuranSpan = full_span(2, 255, 255);
const AZ_ZUKHRUF_13_14_SPAN: AdhkarQuranSpan = AdhkarQuranSpan {
    surah: 43,
    ayah_from: 13,
    ayah_to: 14,
    word_from: Some(12),
    word_to: None,
};
const THREE_QULS_SPANS: [AdhkarQuranSpan; 3] = [AL_IKHLAS_SPAN, AL_FALAQ_SPAN, AN_NAS_SPAN];

/// All 55 mapped Adhkar rows with Quran passages (`utils/adhkarQuran.ts` `ADHKAR_QURAN_SPANS`).
const ADHKAR_QURAN_SPAN_TABLE: [(&str, &[AdhkarQuranSpan]); ADHKAR_QURAN_MAPPED_ROW_COUNT] = [
    // Hisn al-Muslim rows with ﴿ ﴾ passages (15)
    ("4", &[full_span(3, 190, 200)]),
    ("50", &[partial_span(23, 14, 18, None)]),
    ("70", &THREE_QULS_SPANS),
    ("71", &[AYAT_AL_KURSI_SPAN]),
    ("74", &[partial_span(3, 159, 19, Some(26))]),
    ("75", &[AYAT_AL_KURSI_SPAN]),
    ("76", &THREE_QULS_SPANS),
    ("99", &THREE_QULS_SPANS),
    ("100", &[AYAT_AL_KURSI_SPAN]),
    ("101", &[full_span(2, 285, 286)]),
    ("135", &[full_span(57, 3, 3)]),
    ("206", &[AZ_ZUKHRUF_13_14_SPAN]),
    ("207", &[AZ_ZUKHRUF_13_14_SPAN]),
    ("235", &[partial_span(2, 201, 4, None)]),
    ("236", &[partial_span(2, 158, 1, Some(6))]),
    // Quranic duas: the whole row is the passage (40)
    ("quranic-1", &[partial_span(2, 127, 8, None)]),
    ("quranic-2", &[full_span(2, 128, 128)]),
    ("quranic-3", &[partial_span(2, 201, 4, None)]),
    ("quranic-4", &[partial_span(2, 250, 6, None)]),
    ("quranic-5", &[partial_span(2, 285, 22, None)]),
    ("quranic-6", &[partial_span(2, 286, 13, Some(19))]),
    ("quranic-7", &[partial_span(2, 286, 20, Some(30))]),
    ("quranic-8", &[partial_span(2, 286, 31, None)]),
    ("quranic-9", &[full_span(3, 8, 8)]),
    ("quranic-10", &[full_span(3, 9, 9)]),
    ("quranic-11", &[partial_span(3, 16, 3, None)]),
    ("quranic-12", &[full_span(3, 53, 53)]),
    ("quranic-13", &[partial_span(3, 147, 7, None)]),
    ("quranic-14", &[partial_span(3, 191, 13, None)]),
    ("quranic-15", &[full_span(3, 192, 192)]),
    ("quranic-16", &[full_span(3, 193, 193)]),
    ("quranic-17", &[full_span(3, 194, 194)]),
    ("quranic-18", &[partial_span(5, 83, 17, None)]),
    ("quranic-19", &[partial_span(5, 114, 5, None)]),
    ("quranic-20", &[partial_span(7, 23, 2, None)]),
    ("quranic-21", &[partial_span(7, 47, 8, None)]),
    ("quranic-22", &[partial_span(7, 89, 34, None)]),
    ("quranic-23", &[partial_span(7, 126, 11, None)]),
    (
        "quranic-24",
        &[AdhkarQuranSpan {
            surah: 10,
            ayah_from: 85,
            ayah_to: 86,
            word_from: Some(5),
            word_to: None,
        }],
    ),
    ("quranic-25", &[full_span(14, 38, 38)]),
    ("quranic-26", &[full_span(14, 40, 40)]),
    ("quranic-27", &[full_span(14, 41, 41)]),
    ("quranic-28", &[partial_span(18, 10, 7, None)]),
    ("quranic-29", &[partial_span(23, 109, 7, None)]),
    ("quranic-30", &[partial_span(23, 118, 2, None)]),
    (
        "quranic-31",
        &[AdhkarQuranSpan {
            surah: 25,
            ayah_from: 65,
            ayah_to: 66,
            word_from: Some(3),
            word_to: None,
        }],
    ),
    ("quranic-32", &[partial_span(25, 74, 3, None)]),
    ("quranic-33", &[partial_span(35, 34, 2, None)]),
    ("quranic-34", &[partial_span(40, 7, 14, None)]),
    ("quranic-35", &[full_span(40, 8, 9)]),
    ("quranic-36", &[partial_span(59, 10, 6, None)]),
    ("quranic-37", &[partial_span(60, 4, 46, None)]),
    ("quranic-38", &[full_span(60, 5, 5)]),
    ("quranic-39", &[partial_span(66, 8, 35, None)]),
    ("quranic-40", &[partial_span(66, 11, 10, None)]),
];

/// Looks up the mapped Hafs Digital Khatt Quran spans for `dhikr_id` (`utils/adhkarQuran.ts`).
pub fn adhkar_quran_spans(dhikr_id: &str) -> Option<&'static [AdhkarQuranSpan]> {
    ADHKAR_QURAN_SPAN_TABLE
        .iter()
        .find_map(|&(id, spans)| (id == dhikr_id).then_some(spans))
}

/// Returns all 55 dhikr IDs mapped to Quran passages (`utils/adhkarQuran.ts`).
pub fn all_quran_mapped_dhikr_ids() -> Vec<&'static str> {
    ADHKAR_QURAN_SPAN_TABLE.iter().map(|&(id, _)| id).collect()
}

/// Finds UTF-8 byte ranges of `﴿ ... ﴾` blocks inside `arabic`, or `[0..arabic.len()]`
/// when `arabic` contains no `﴿` (`utils/adhkarQuran.ts` `findQuranPassages`).
pub fn find_quran_passage_ranges(arabic: &str) -> Vec<AdhkarTextRange> {
    const OPEN: char = '﴿';
    const CLOSE: char = '﴾';

    if !arabic.contains(OPEN) {
        return vec![AdhkarTextRange {
            start: 0,
            end: arabic.len(),
        }];
    }

    let mut ranges = Vec::new();
    let mut from = 0usize;
    while from < arabic.len() {
        let Some(rel_start) = arabic[from..].find(OPEN) else {
            break;
        };
        let start = from + rel_start;
        let close = arabic[start..].find(CLOSE).map(|off| start + off);
        let marks = arabic[start..].find("))").map(|off| start + off);
        let end = match (close, marks) {
            (Some(c), None) => c + CLOSE.len_utf8(),
            (Some(c), Some(m)) if c < m => c + CLOSE.len_utf8(),
            (_, Some(m)) => m,
            (None, None) => arabic.len(),
        };
        ranges.push(AdhkarTextRange { start, end });
        from = end.max(start + OPEN.len_utf8());
    }
    ranges
}

/// Resolves a mapped dhikr row's Quran passage byte ranges and spans (`getAdhkarQuranPassages`).
/// Returns `None` if `dhikr_id` is unmapped or if `ranges.len() != spans.len()`.
pub fn resolve_adhkar_quran_passages(dhikr_id: &str, arabic: &str) -> Option<AdhkarQuranPassages> {
    let spans = adhkar_quran_spans(dhikr_id)?;
    let ranges = find_quran_passage_ranges(arabic);
    if ranges.len() != spans.len() {
        return None;
    }
    Some(AdhkarQuranPassages {
        dhikr_id: dhikr_id.to_owned(),
        ranges,
        spans: spans.to_vec(),
    })
}

/// Joins Hafs Digital Khatt words for `span` separated by single spaces (`joinSpanText`).
/// Returns `""` if any covered verse returns an empty word slice so callers fall back cleanly.
pub fn join_quran_span_text<F>(span: &AdhkarQuranSpan, mut get_verse_words: F) -> String
where
    F: FnMut(&str) -> Vec<(u16, String)>,
{
    let mut parts = Vec::new();
    for ayah in span.ayah_from..=span.ayah_to {
        let key = format!("{}:{ayah}", span.surah);
        let words = get_verse_words(&key);
        if words.is_empty() {
            return String::new();
        }
        let from = if ayah == span.ayah_from {
            span.word_from.unwrap_or(1)
        } else {
            1
        };
        let to = if ayah == span.ayah_to {
            span.word_to.unwrap_or(u16::MAX)
        } else {
            u16::MAX
        };
        for (pos, text) in words {
            if pos >= from && pos <= to {
                parts.push(text);
            }
        }
    }
    parts.join(" ")
}

// ── Arabic Marker Parsing & Copy Text (`utils/adhkarText.ts`) ───────────────

const ADHKAR_PREVIEW_CHARS: usize = 60;

/// Parses Hisn al-Muslim `(( ... ))` and `[ ... ]` markers into ordered segments
/// (`utils/adhkarText.ts` `parseAdhkarArabic`).
pub fn parse_adhkar_arabic_segments(
    arabic: &str,
    quran_ranges: &[AdhkarTextRange],
) -> Vec<AdhkarArabicSegment> {
    let has_dhikr_marks = arabic.contains("((");
    let chars: Vec<(usize, char)> = arabic.char_indices().collect();
    let skipped = if has_dhikr_marks {
        HashSet::new()
    } else {
        outer_paren_pair_indices(&chars)
    };

    let mut segments = Vec::new();
    let mut buffer = String::new();
    let mut in_dhikr = false;
    let mut in_addition = false;
    let mut next_range = 0usize;

    let current_kind = |in_addition: bool, in_dhikr: bool| -> AdhkarSegmentKind {
        if in_addition {
            AdhkarSegmentKind::Addition
        } else if in_dhikr || !has_dhikr_marks {
            AdhkarSegmentKind::Dhikr
        } else {
            AdhkarSegmentKind::Narration
        }
    };

    let push_seg = |segments: &mut Vec<AdhkarArabicSegment>,
                    kind: AdhkarSegmentKind,
                    raw: &str,
                    quran_index: Option<usize>| {
        let cleaned = clean_arabic_segment_text(raw, kind);
        if !cleaned.is_empty() {
            segments.push(AdhkarArabicSegment {
                kind,
                text: cleaned,
                quran_index,
            });
        }
    };

    let mut idx = 0usize;
    while idx < chars.len() {
        let (byte_pos, ch) = chars[idx];
        if let Some(range) = quran_ranges.get(next_range)
            && byte_pos >= range.start
        {
            let kind = current_kind(in_addition, in_dhikr);
            push_seg(&mut segments, kind, &buffer, None);
            buffer.clear();
            let slice_end = range.end.min(arabic.len());
            if range.start <= slice_end
                && arabic.is_char_boundary(range.start)
                && arabic.is_char_boundary(slice_end)
            {
                let passage: String = arabic[range.start..slice_end]
                    .chars()
                    .filter(|&c| c != '﴿' && c != '﴾')
                    .collect();
                push_seg(&mut segments, kind, &passage, Some(next_range));
            }
            next_range += 1;
            while idx < chars.len() && chars[idx].0 < slice_end {
                idx += 1;
            }
            continue;
        }

        if skipped.contains(&idx) {
            idx += 1;
            continue;
        }

        if ch == '(' && chars.get(idx + 1).is_some_and(|&(_, next)| next == '(') {
            let run = char_run_len(&chars, idx, '(');
            let flush_kind = if in_dhikr {
                if buffer.trim_end().ends_with(':') {
                    AdhkarSegmentKind::Narration
                } else {
                    AdhkarSegmentKind::Dhikr
                }
            } else {
                current_kind(in_addition, in_dhikr)
            };
            push_seg(&mut segments, flush_kind, &buffer, None);
            buffer.clear();
            in_dhikr = true;
            for _ in 0..run.saturating_sub(2) {
                buffer.push('(');
            }
            idx += run;
            continue;
        }

        if ch == ')' && chars.get(idx + 1).is_some_and(|&(_, next)| next == ')') {
            let run = char_run_len(&chars, idx, ')');
            for _ in 0..run.saturating_sub(2) {
                buffer.push(')');
            }
            if in_dhikr {
                let kind = current_kind(in_addition, in_dhikr);
                push_seg(&mut segments, kind, &buffer, None);
                buffer.clear();
                in_dhikr = false;
            }
            idx += run;
            continue;
        }

        if ch == '[' {
            let kind = current_kind(in_addition, in_dhikr);
            push_seg(&mut segments, kind, &buffer, None);
            buffer.clear();
            in_addition = true;
            idx += 1;
            continue;
        }

        if ch == ']' {
            if in_addition {
                let kind = current_kind(in_addition, in_dhikr);
                push_seg(&mut segments, kind, &buffer, None);
                buffer.clear();
                in_addition = false;
            }
            idx += 1;
            continue;
        }

        buffer.push(ch);
        idx += 1;
    }

    let kind = current_kind(in_addition, in_dhikr);
    push_seg(&mut segments, kind, &buffer, None);
    segments
}

/// Clean Arabic dhikr text for copy, share, and playback previews (`utils/adhkarText.ts` `adhkarCopyText`).
pub fn adhkar_copy_text(arabic: &str) -> String {
    let segments = parse_adhkar_arabic_segments(arabic, &[]);
    let mut narration_chars = 0usize;
    let mut total_chars = 0usize;
    for seg in &segments {
        let len = seg.text.chars().count();
        total_chars += len;
        if seg.kind == AdhkarSegmentKind::Narration {
            narration_chars += len;
        }
    }
    let keep_narration = narration_chars.saturating_mul(2) > total_chars;
    segments
        .into_iter()
        .filter(|s| keep_narration || s.kind != AdhkarSegmentKind::Narration)
        .map(|s| s.text)
        .collect::<Vec<_>>()
        .join(" ")
}

/// 60-character clean Arabic preview matching `sessionReducer.ts:14,32`.
pub fn adhkar_preview_text(arabic: &str) -> String {
    adhkar_copy_text(arabic)
        .chars()
        .take(ADHKAR_PREVIEW_CHARS)
        .collect()
}

// ── English Translation Segmentation & Copy Text (`utils/adhkarText.ts:224-600`) ──

/// Semantic kind of a parsed Adhkar English translation segment (`utils/adhkarText.ts:236`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AdhkarTranslationSegmentKind {
    Dhikr,
    Narration,
    Reference,
}

/// Ordered semantic segment of an Adhkar English translation (`utils/adhkarText.ts:238-241`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AdhkarTranslationSegment {
    pub kind: AdhkarTranslationSegmentKind,
    pub text: String,
}

/// Collapses self-contained `((x))` pairs to `(x)` while keeping nested parentheses balanced
/// (`utils/adhkarText.ts:224-226`).
pub fn clean_adhkar_translation(translation: &str) -> String {
    let mut out = String::with_capacity(translation.len());
    let bytes = translation.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i] == b'(' && i + 1 < bytes.len() && bytes[i + 1] == b'(' {
            let inner_start = i + 2;
            let mut j = inner_start;
            while j < bytes.len() && bytes[j] != b'(' && bytes[j] != b')' {
                j += 1;
            }
            if j + 1 < bytes.len() && bytes[j] == b')' && bytes[j + 1] == b')' {
                out.push('(');
                out.push_str(&translation[inner_start..j]);
                out.push(')');
                i = j + 2;
                continue;
            }
        }
        let Some(ch) = translation[i..].chars().next() else {
            break;
        };
        out.push(ch);
        i += ch.len_utf8();
    }
    out
}

#[derive(Debug, Clone)]
enum TranslationNode {
    Text(String),
    Label(String),
    Group(Vec<TranslationNode>),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum TranslationGroupRole {
    Reference,
    Count,
    Inline,
    Gloss,
    Quote,
    Dhikr,
    Narration,
}

struct TranslationNeighbours {
    before: String,
    previous_role: Option<TranslationGroupRole>,
    after: String,
    at_start: bool,
}

struct TranslationRunPiece {
    reference: bool,
    text: String,
}

fn parse_translation_tree(text: &str) -> Vec<TranslationNode> {
    let mut stack: Vec<Vec<TranslationNode>> = vec![Vec::new()];
    let mut i = 0usize;
    let bytes = text.as_bytes();
    let mut plain_start = 0usize;

    let flush_plain = |stack: &mut [Vec<TranslationNode>], text: &str, start: usize, end: usize| {
        if start < end
            && let Some(children) = stack.last_mut()
        {
            children.push(TranslationNode::Text(text[start..end].to_owned()));
        }
    };

    while i < bytes.len() {
        let b = bytes[i];
        if b == b'(' {
            flush_plain(&mut stack, text, plain_start, i);
            stack.push(Vec::new());
            i += 1;
            plain_start = i;
            continue;
        }
        if b == b')' {
            flush_plain(&mut stack, text, plain_start, i);
            if stack.len() > 1
                && let Some(group_children) = stack.pop()
                && let Some(parent) = stack.last_mut()
            {
                parent.push(TranslationNode::Group(group_children));
            }
            i += 1;
            plain_start = i;
            continue;
        }
        if b == b'['
            && i + 7 <= bytes.len()
            && text[i + 1..i + 7].eq_ignore_ascii_case("soorah")
            && let Some(rel_close) = text[i..].find(']')
        {
            flush_plain(&mut stack, text, plain_start, i);
            let close_end = i + rel_close + 1;
            if let Some(children) = stack.last_mut() {
                children.push(TranslationNode::Label(text[i..close_end].to_owned()));
            }
            i = close_end;
            plain_start = i;
            continue;
        }
        i += 1;
    }
    flush_plain(&mut stack, text, plain_start, bytes.len());

    // Unclosed "(" is dropped and its children remain inline in the parent.
    while stack.len() > 1 {
        if let Some(open_children) = stack.pop()
            && let Some(parent) = stack.last_mut()
        {
            parent.extend(open_children);
        }
    }
    stack.pop().unwrap_or_default()
}

fn tidy_translation(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    let mut prev_ws = false;
    for ch in text.chars() {
        if ch.is_whitespace() {
            if !prev_ws {
                out.push(' ');
                prev_ws = true;
            }
        } else {
            out.push(ch);
            prev_ws = false;
        }
    }
    out.trim().to_owned()
}

fn translation_label_text(label: &str) -> String {
    let replaced: String = label
        .chars()
        .map(|c| {
            if matches!(c, '[' | ']' | '(' | ')') {
                ' '
            } else {
                c
            }
        })
        .collect();
    tidy_translation(&replaced)
}

fn translation_flat_text(nodes: &[TranslationNode]) -> String {
    let mut out = String::new();
    for node in nodes {
        match node {
            TranslationNode::Text(t) => out.push_str(t),
            TranslationNode::Label(l) => out.push_str(&translation_label_text(l)),
            TranslationNode::Group(children) => {
                out.push('(');
                out.push_str(&translation_flat_text(children));
                out.push(')');
            }
        }
    }
    out
}

fn translation_own_text(nodes: &[TranslationNode]) -> String {
    let mut out = String::new();
    for node in nodes {
        match node {
            TranslationNode::Text(t) => out.push_str(t),
            TranslationNode::Label(_) | TranslationNode::Group(_) => out.push(' '),
        }
    }
    out
}

fn is_ascii_word_char(b: u8) -> bool {
    b.is_ascii_alphanumeric() || b == b'_'
}

fn contains_ascii_word_ci(haystack: &str, words: &[&str]) -> bool {
    let lower = haystack.to_ascii_lowercase();
    let bytes = lower.as_bytes();
    for &word in words {
        let wbytes = word.as_bytes();
        let mut start = 0usize;
        while let Some(pos) = lower[start..].find(word) {
            let abs = start + pos;
            let end = abs + wbytes.len();
            let left_ok = abs == 0 || !is_ascii_word_char(bytes[abs - 1]);
            let right_ok = end == bytes.len() || !is_ascii_word_char(bytes[end]);
            if left_ok && right_ok {
                return true;
            }
            start = abs + 1;
        }
    }
    false
}

fn is_translation_honorific(inner: &str) -> bool {
    if inner == "ﷺ" {
        return true;
    }
    let lower = inner.to_ascii_lowercase();
    if matches!(lower.as_str(), "pbuh" | "or prayers of peace") {
        return true;
    }
    for prefix in ["sal-allaahu", "radhi-yallaahu"] {
        if let Some(rest) = lower.strip_prefix(prefix)
            && (rest.is_empty()
                || !rest.as_bytes()[0].is_ascii_alphanumeric() && !rest.starts_with('_'))
        {
            return true;
        }
    }
    false
}

fn is_translation_definition(inner: &str) -> bool {
    let Some(colon_idx) = inner.find(':') else {
        return false;
    };
    let head = inner[..colon_idx].trim_end();
    if head.is_empty() {
        return false;
    }
    let mut token_count = 0usize;
    let mut in_token = false;
    let mut prev_sep = false;
    for ch in head.chars() {
        if ch == ' ' || ch == '-' {
            if !in_token || prev_sep {
                return false;
            }
            in_token = false;
            prev_sep = true;
        } else if ch.is_whitespace() || matches!(ch, ',' | '.' | ':' | ';' | '(' | ')') {
            return false;
        } else {
            if !in_token {
                token_count += 1;
                if token_count > 6 {
                    return false;
                }
                in_token = true;
            }
            prev_sep = false;
        }
    }
    in_token && (1..=6).contains(&token_count)
}

fn is_translation_speech_head(inner: &str) -> bool {
    let Some(colon_idx) = inner.find(':') else {
        return false;
    };
    let head = inner[..colon_idx].trim_end();
    let lower = head.to_ascii_lowercase();
    for verb in [
        "said", "says", "say", "narrated", "reported", "related", "replied",
    ] {
        if let Some(before) = lower.strip_suffix(verb)
            && (before.is_empty() || !is_ascii_word_char(before.as_bytes()[before.len() - 1]))
        {
            return true;
        }
    }
    false
}

fn is_translation_narration_start(inner: &str) -> bool {
    let lower = inner.to_ascii_lowercase();
    lower.starts_with("this supplication")
        || lower.starts_with("e.g.")
        || lower.starts_with("i.e.")
        || inner.starts_with('…')
}

fn is_translation_narration_like(inner: &str) -> bool {
    (is_translation_definition(inner) && !is_translation_speech_head(inner))
        || is_translation_narration_start(inner)
        || inner.ends_with(':')
}

fn is_translation_dhikr_start(inner: &str) -> bool {
    let stripped = inner.trim_start_matches(['\'', '‘', '’', '"']);
    let lower = stripped.to_ascii_lowercase();
    for phrase in [
        "o allah",
        "o our lord",
        "i take refuge",
        "i seek refuge",
        "none has the right",
        "how perfect",
        "all praise",
        "in the name of allah",
    ] {
        if let Some(rest) = lower.strip_prefix(phrase)
            && (rest.is_empty() || !is_ascii_word_char(rest.as_bytes()[0]))
        {
            return true;
        }
    }
    false
}

fn introduces_speech(s: &str) -> bool {
    let trimmed = s
        .trim_end()
        .trim_end_matches(['\'', '‘', '’', '"'])
        .trim_end();
    trimmed.ends_with(':')
}

fn ends_sentence(s: &str) -> bool {
    let trimmed = s.trim_end().trim_end_matches(['\'', '‘', '’', '"']);
    trimmed.ends_with(['.', '!', '?', '…'])
}

fn starts_ascii_word(s: &str) -> bool {
    s.trim_start()
        .chars()
        .next()
        .is_some_and(|c| c.is_ascii_alphabetic())
}

fn after_word_or_comma(s: &str) -> bool {
    s.trim_end()
        .chars()
        .next_back()
        .is_some_and(|c| c.is_alphanumeric() || c == ',')
}

fn translation_neighbours(
    nodes: &[TranslationNode],
    index: usize,
    roles: &HashMap<usize, TranslationGroupRole>,
) -> TranslationNeighbours {
    let mut before = String::new();
    let mut previous_role = None;
    let mut at_start = true;
    for i in (0..index).rev() {
        match &nodes[i] {
            TranslationNode::Group(_) => {
                at_start = false;
                if before.trim().is_empty() {
                    previous_role = roles.get(&i).copied();
                }
                break;
            }
            TranslationNode::Text(t) => {
                before = format!("{t}{before}");
            }
            TranslationNode::Label(l) => {
                let lt = translation_label_text(l);
                before = format!("{lt}{before}");
            }
        }
    }
    if !before.trim().is_empty() {
        at_start = false;
    }
    let mut after = String::new();
    for node in &nodes[(index + 1)..] {
        match node {
            TranslationNode::Group(_) => break,
            TranslationNode::Text(t) => after.push_str(t),
            TranslationNode::Label(l) => after.push_str(&translation_label_text(l)),
        }
    }
    TranslationNeighbours {
        before,
        previous_role,
        after,
        at_start,
    }
}

fn translation_group_role(
    group: &[TranslationNode],
    around: &TranslationNeighbours,
    parent_kind: AdhkarTranslationSegmentKind,
    top_level: bool,
) -> TranslationGroupRole {
    const MAX_COUNT_NOTE: usize = 60;
    const MAX_SPOKEN_GLOSS: usize = 20;

    let inner = tidy_translation(&translation_flat_text(group));
    if !inner.is_empty() && inner.bytes().all(|b| b.is_ascii_digit()) {
        return TranslationGroupRole::Reference;
    }
    let only_labels = group.iter().any(|n| matches!(n, TranslationNode::Label(_)))
        && group.iter().all(|n| match n {
            TranslationNode::Label(_) => true,
            TranslationNode::Text(t) => t.trim().is_empty(),
            TranslationNode::Group(_) => false,
        });
    if only_labels {
        return TranslationGroupRole::Reference;
    }
    if is_translation_honorific(&inner) {
        return TranslationGroupRole::Inline;
    }
    if contains_ascii_word_ci(
        &translation_own_text(group),
        &["time", "times", "once", "twice", "thrice"],
    ) && inner.chars().count() <= MAX_COUNT_NOTE
    {
        return TranslationGroupRole::Count;
    }
    let first_non_empty = group.iter().find(|n| match n {
        TranslationNode::Text(t) => !t.trim().is_empty(),
        _ => true,
    });
    if matches!(first_non_empty, Some(TranslationNode::Label(_))) {
        return TranslationGroupRole::Dhikr;
    }
    if introduces_speech(&around.before) {
        let is_gloss = inner.chars().count() <= MAX_SPOKEN_GLOSS
            && starts_ascii_word(&around.after)
            && !ends_sentence(&inner);
        return if is_gloss {
            TranslationGroupRole::Gloss
        } else {
            TranslationGroupRole::Quote
        };
    }
    if around.at_start {
        if is_translation_narration_like(&inner) {
            return TranslationGroupRole::Narration;
        }
        if top_level {
            return TranslationGroupRole::Dhikr;
        }
        return if parent_kind == AdhkarTranslationSegmentKind::Dhikr {
            TranslationGroupRole::Inline
        } else {
            TranslationGroupRole::Gloss
        };
    }
    if around.previous_role.is_none() && after_word_or_comma(&around.before) {
        return TranslationGroupRole::Gloss;
    }
    if is_translation_narration_like(&inner) {
        return TranslationGroupRole::Narration;
    }
    if around.previous_role == Some(TranslationGroupRole::Quote) {
        return TranslationGroupRole::Quote;
    }
    if is_translation_dhikr_start(&inner) {
        TranslationGroupRole::Dhikr
    } else {
        TranslationGroupRole::Narration
    }
}

fn translation_has_dhikr(
    nodes: &[TranslationNode],
    parent_kind: AdhkarTranslationSegmentKind,
    top_level: bool,
) -> bool {
    let mut roles = HashMap::new();
    for (index, node) in nodes.iter().enumerate() {
        let TranslationNode::Group(children) = node else {
            continue;
        };
        let around = translation_neighbours(nodes, index, &roles);
        let role = translation_group_role(children, &around, parent_kind, top_level);
        roles.insert(index, role);
        if matches!(
            role,
            TranslationGroupRole::Dhikr | TranslationGroupRole::Quote
        ) {
            return true;
        }
        if role == TranslationGroupRole::Narration
            && translation_has_dhikr(children, AdhkarTranslationSegmentKind::Narration, false)
        {
            return true;
        }
    }
    false
}

fn segment_translation_nodes(
    nodes: &[TranslationNode],
    kind: AdhkarTranslationSegmentKind,
    top_level: bool,
    out: &mut Vec<AdhkarTranslationSegment>,
) {
    let mut roles = HashMap::new();
    let mut run: Vec<TranslationRunPiece> = Vec::new();
    let mut after_quote = false;

    let flush = |run: &mut Vec<TranslationRunPiece>,
                 after_quote: bool,
                 out: &mut Vec<AdhkarTranslationSegment>| {
        if run.is_empty() {
            return;
        }
        let non_ref_text: String = run
            .iter()
            .filter(|p| !p.reference)
            .map(|p| p.text.as_str())
            .collect();
        let run_kind = if top_level && run.iter().any(|p| p.reference) {
            AdhkarTranslationSegmentKind::Dhikr
        } else if after_quote || introduces_speech(&non_ref_text) {
            AdhkarTranslationSegmentKind::Narration
        } else {
            kind
        };
        let mut buffer = String::new();
        for piece in run.drain(..) {
            if !piece.reference {
                buffer.push_str(&piece.text);
            } else {
                out.push(AdhkarTranslationSegment {
                    kind: run_kind,
                    text: std::mem::take(&mut buffer),
                });
                out.push(AdhkarTranslationSegment {
                    kind: AdhkarTranslationSegmentKind::Reference,
                    text: piece.text,
                });
            }
        }
        out.push(AdhkarTranslationSegment {
            kind: run_kind,
            text: buffer,
        });
    };

    for (index, node) in nodes.iter().enumerate() {
        match node {
            TranslationNode::Text(t) => run.push(TranslationRunPiece {
                reference: false,
                text: t.clone(),
            }),
            TranslationNode::Label(l) => run.push(TranslationRunPiece {
                reference: true,
                text: translation_label_text(l),
            }),
            TranslationNode::Group(children) => {
                let around = translation_neighbours(nodes, index, &roles);
                let role = translation_group_role(children, &around, kind, top_level);
                roles.insert(index, role);
                let inner = tidy_translation(&translation_flat_text(children));
                match role {
                    TranslationGroupRole::Reference => run.push(TranslationRunPiece {
                        reference: true,
                        text: inner,
                    }),
                    TranslationGroupRole::Inline => run.push(TranslationRunPiece {
                        reference: false,
                        text: inner,
                    }),
                    TranslationGroupRole::Gloss => run.push(TranslationRunPiece {
                        reference: false,
                        text: format!("({inner})"),
                    }),
                    TranslationGroupRole::Count => {
                        flush(&mut run, after_quote, out);
                        let cleaned: String = inner
                            .chars()
                            .map(|c| {
                                if matches!(c, '[' | ']' | '(' | ')') {
                                    ' '
                                } else {
                                    c
                                }
                            })
                            .collect();
                        out.push(AdhkarTranslationSegment {
                            kind: AdhkarTranslationSegmentKind::Narration,
                            text: cleaned,
                        });
                    }
                    TranslationGroupRole::Quote => {
                        flush(&mut run, after_quote, out);
                        segment_translation_nodes(
                            children,
                            AdhkarTranslationSegmentKind::Dhikr,
                            false,
                            out,
                        );
                        after_quote = true;
                    }
                    TranslationGroupRole::Dhikr => {
                        flush(&mut run, after_quote, out);
                        segment_translation_nodes(
                            children,
                            AdhkarTranslationSegmentKind::Dhikr,
                            false,
                            out,
                        );
                    }
                    TranslationGroupRole::Narration => {
                        flush(&mut run, after_quote, out);
                        segment_translation_nodes(
                            children,
                            AdhkarTranslationSegmentKind::Narration,
                            false,
                            out,
                        );
                    }
                }
            }
        }
    }
    flush(&mut run, after_quote, out);
}

fn polish_translation_segment(raw: &str) -> String {
    let tidied = tidy_translation(raw);
    let trimmed = tidied
        .trim_start_matches(|c: char| c.is_whitespace() || matches!(c, ',' | '.' | ';' | ':'));
    let chars: Vec<char> = trimmed.chars().collect();
    let mut out = String::with_capacity(trimmed.len());
    let mut i = 0usize;
    while i < chars.len() {
        let ch = chars[i];
        if ch == ' '
            && chars
                .get(i + 1)
                .is_some_and(|&n| matches!(n, ',' | '.' | ';' | ':' | '!' | '?' | ')'))
        {
            i += 1;
            continue;
        }
        if ch == '(' {
            out.push('(');
            i += 1;
            while i < chars.len() && chars[i].is_whitespace() {
                i += 1;
            }
            continue;
        }
        out.push(ch);
        i += 1;
    }
    out
}

/// Ordered segments of an Adhkar English translation, stripping dhikr wrapper, count, and footnote
/// parentheses (`develop-ref/utils/adhkarText.ts:536-558`).
pub fn segment_adhkar_translation(translation: &str) -> Vec<AdhkarTranslationSegment> {
    let cleaned = clean_adhkar_translation(translation);
    let tree = parse_translation_tree(&cleaned);
    let initial_kind = if translation_has_dhikr(&tree, AdhkarTranslationSegmentKind::Dhikr, true) {
        AdhkarTranslationSegmentKind::Narration
    } else {
        AdhkarTranslationSegmentKind::Dhikr
    };
    let mut raw = Vec::new();
    segment_translation_nodes(&tree, initial_kind, true, &mut raw);

    let mut segments: Vec<AdhkarTranslationSegment> = Vec::new();
    for seg in raw {
        let text = polish_translation_segment(&seg.text);
        if !text.chars().any(|c| c.is_alphanumeric()) {
            continue;
        }
        if let Some(last) = segments.last_mut()
            && last.kind == seg.kind
            && seg.kind != AdhkarTranslationSegmentKind::Reference
        {
            last.text.push(' ');
            last.text.push_str(&text);
        } else {
            segments.push(AdhkarTranslationSegment {
                kind: seg.kind,
                text,
            });
        }
    }
    segments
}

/// Clean English translation for copy and share (`develop-ref/utils/adhkarText.ts:564-579`),
/// omitting `Reference` segments and dropping brief narration wrappers unless narration > 50%.
pub fn adhkar_translation_copy_text(translation: &str) -> String {
    let segments: Vec<AdhkarTranslationSegment> = segment_adhkar_translation(translation)
        .into_iter()
        .filter(|s| s.kind != AdhkarTranslationSegmentKind::Reference)
        .collect();
    let mut narration_len = 0usize;
    let mut total_len = 0usize;
    for seg in &segments {
        let len = seg.text.chars().count();
        total_len += len;
        if seg.kind == AdhkarTranslationSegmentKind::Narration {
            narration_len += len;
        }
    }
    let keep_narration = narration_len.saturating_mul(2) > total_len;
    segments
        .into_iter()
        .filter(|s| keep_narration || s.kind != AdhkarTranslationSegmentKind::Narration)
        .map(|s| s.text)
        .collect::<Vec<_>>()
        .join(" ")
}

/// Screen reader label for a list card (`develop-ref/utils/adhkarText.ts:586-600`).
pub fn adhkar_card_label(arabic: &str, translation: Option<&str>) -> String {
    let spoken_raw: String = adhkar_copy_text(arabic)
        .chars()
        .map(|c| {
            if matches!(c, '\u{FD3E}' | '\u{FD3F}' | '*') {
                ' '
            } else {
                c
            }
        })
        .collect();
    let spoken = tidy_translation(&spoken_raw);
    let Some(trans) = translation.filter(|t| !t.trim().is_empty()) else {
        return spoken;
    };
    let english = segment_adhkar_translation(trans)
        .into_iter()
        .filter(|s| s.kind != AdhkarTranslationSegmentKind::Reference)
        .map(|s| s.text)
        .collect::<Vec<_>>()
        .join(" ");
    if english.is_empty() {
        spoken
    } else {
        format!("{spoken}. {english}")
    }
}

fn char_run_len(chars: &[(usize, char)], start: usize, target: char) -> usize {
    let mut n = 0usize;
    while chars.get(start + n).is_some_and(|&(_, c)| c == target) {
        n += 1;
    }
    n
}

fn outer_paren_pair_indices(chars: &[(usize, char)]) -> HashSet<usize> {
    let Some(start) = chars.iter().position(|&(_, c)| !c.is_whitespace()) else {
        return HashSet::new();
    };
    if chars[start].1 != '(' {
        return HashSet::new();
    }
    let mut depth = 0u32;
    for (i, &(_, ch)) in chars.iter().enumerate().skip(start) {
        if ch == '(' {
            depth += 1;
        } else if ch == ')' {
            depth = depth.saturating_sub(1);
            if depth == 0 {
                let trailing_only_dot_or_ws = chars[i + 1..]
                    .iter()
                    .all(|&(_, c)| c.is_whitespace() || c == '.');
                if trailing_only_dot_or_ws {
                    let mut set = HashSet::with_capacity(2);
                    set.insert(start);
                    set.insert(i);
                    return set;
                }
                return HashSet::new();
            }
        }
    }
    HashSet::new()
}

fn without_unpaired(text: &str, open_char: char, close_char: char) -> String {
    let chars: Vec<char> = text.chars().collect();
    let mut open_stack = Vec::new();
    let mut drop_indices = HashSet::new();
    for (i, &c) in chars.iter().enumerate() {
        if c == open_char {
            open_stack.push(i);
        } else if c == close_char && open_stack.pop().is_none() {
            drop_indices.insert(i);
        }
    }
    for i in open_stack {
        drop_indices.insert(i);
    }
    if drop_indices.is_empty() {
        return text.to_owned();
    }
    chars
        .into_iter()
        .enumerate()
        .filter_map(|(i, c)| (!drop_indices.contains(&i)).then_some(c))
        .collect()
}

fn clean_arabic_segment_text(raw: &str, kind: AdhkarSegmentKind) -> String {
    let paired_parens = without_unpaired(raw, '(', ')');
    let paired = without_unpaired(&paired_parens, '﴿', '﴾');
    let base: String = if kind == AdhkarSegmentKind::Narration {
        paired
            .chars()
            .map(|c| if c == '(' || c == ')' { ' ' } else { c })
            .collect()
    } else {
        paired
    };

    // Collapse whitespace
    let mut collapsed = String::with_capacity(base.len());
    let mut prev_ws = false;
    for ch in base.chars() {
        if ch.is_whitespace() {
            if !prev_ws {
                collapsed.push(' ');
                prev_ws = true;
            }
        } else {
            collapsed.push(ch);
            prev_ws = false;
        }
    }

    // Tighten "( ." -> "(" and " )" -> ")"
    let mut tightened = String::with_capacity(collapsed.len());
    let cvec: Vec<char> = collapsed.chars().collect();
    let mut i = 0usize;
    while i < cvec.len() {
        let ch = cvec[i];
        if ch == '(' {
            tightened.push('(');
            i += 1;
            while i < cvec.len() && cvec[i].is_whitespace() {
                i += 1;
            }
            if i < cvec.len() && cvec[i] == '.' {
                i += 1;
                while i < cvec.len() && cvec[i].is_whitespace() {
                    i += 1;
                }
            }
            continue;
        }
        if ch == ' ' && cvec.get(i + 1) == Some(&')') {
            i += 1;
            continue;
        }
        if ch == ' '
            && cvec
                .get(i + 1)
                .is_some_and(|&n| matches!(n, '،' | ',' | '.' | ':' | ';' | '؛'))
        {
            i += 1;
            continue;
        }
        tightened.push(ch);
        i += 1;
    }

    let trimmed = tightened.trim_start_matches(|c: char| {
        c.is_whitespace() || matches!(c, '،' | ',' | '.' | ':' | ';' | '؛' | '-' | '–')
    });
    let final_str = trimmed.trim();
    if final_str.chars().any(|c| c.is_alphanumeric()) {
        final_str.to_owned()
    } else {
        String::new()
    }
}

/// Shortens verbose Hisnul Muslim category titles into crisp 1–3 word labels,
/// matching `Bayaan/utils/adhkarUtils.ts` (`TITLE_SHORTENINGS` + pattern fallback).
pub fn shorten_category_title(title: &str) -> String {
    let trimmed = title.trim();
    for &(full, short) in TITLE_SHORTENINGS {
        if full.eq_ignore_ascii_case(trimmed) {
            return short.to_owned();
        }
    }

    let mut s = trimmed.to_owned();
    for prefix in [
        "Invocations for ",
        "Invocation for ",
        "Supplications for ",
        "Supplication for ",
        "What to say when ",
        "What to say if ",
        "What to say upon ",
        "What to say before ",
        "What to say after ",
        "How to ",
        "The ",
    ] {
        if s.len() >= prefix.len()
            && s.is_char_boundary(prefix.len())
            && s[..prefix.len()].eq_ignore_ascii_case(prefix)
        {
            s = s[prefix.len()..].to_owned();
            break;
        }
    }

    // Strip parenthetical remarks
    let mut no_parens = String::with_capacity(s.len());
    let mut depth = 0u32;
    for ch in s.chars() {
        match ch {
            '(' => depth = depth.saturating_add(1),
            ')' => depth = depth.saturating_sub(1),
            _ if depth == 0 => no_parens.push(ch),
            _ => {}
        }
    }

    let fillers = ["the", "a", "an", "in", "of", "to", "for", "you", "your"];
    let mut words: Vec<String> = Vec::new();
    for raw_word in no_parens.split_whitespace() {
        let lower = raw_word.to_ascii_lowercase();
        if fillers.contains(&lower.as_str()) {
            continue;
        }
        if lower == "and" {
            words.push("&".to_owned());
        } else {
            let mut chars = raw_word.chars();
            if let Some(first) = chars.next() {
                let mut cap = first.to_uppercase().to_string();
                cap.push_str(&chars.as_str().to_lowercase());
                words.push(cap);
            }
        }
        if words.len() >= 3 {
            break;
        }
    }

    if words.is_empty() {
        trimmed.to_owned()
    } else {
        words.join(" ")
    }
}

/// Strips Arabic diacritics/tashkeel and normalizes alef/ya/ta-marbuta for forgiving search.
pub(crate) fn normalize_arabic_for_search(input: &str) -> String {
    let mut out = String::with_capacity(input.len());
    for ch in input.chars() {
        match ch {
            // Arabic combining diacritics & tatweel
            '\u{0610}'..='\u{061A}'
            | '\u{0640}'
            | '\u{064B}'..='\u{065F}'
            | '\u{0670}'
            | '\u{06D6}'..='\u{06ED}' => continue,
            '\u{0622}' | '\u{0623}' | '\u{0625}' | '\u{0671}' => out.push('\u{0627}'),
            '\u{0649}' => out.push('\u{064A}'),
            '\u{0629}' => out.push('\u{0647}'),
            c if c.is_alphabetic() || c.is_whitespace() => {
                for lc in c.to_lowercase() {
                    out.push(lc);
                }
            }
            _ => {}
        }
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}

// ── Raw JSON Deserialization ────────────────────────────────────────────────

#[derive(Debug, Deserialize)]
struct RawAdhkarJson {
    #[serde(default)]
    meta: Option<AdhkarCatalogMeta>,
    #[serde(default)]
    categories: Vec<RawCategory>,
    #[serde(default)]
    adhkar: Vec<RawDhikr>,
    #[serde(default)]
    super_category_dhikr_ids: HashMap<String, Vec<String>>,
    #[serde(default)]
    super_category_audio_overrides: HashMap<String, HashMap<String, String>>,
}

#[derive(Debug, Deserialize)]
struct RawCategory {
    id: String,
    title: String,
    #[serde(default)]
    audio_url: Option<String>,
    #[serde(default)]
    broad_tags: Vec<String>,
    #[serde(default)]
    dhikr_count: u32,
}

#[derive(Debug, Deserialize)]
struct RawDhikr {
    id: String,
    category_id: String,
    #[serde(default)]
    category_name: Option<String>,
    arabic: String,
    #[serde(default)]
    translation: Option<String>,
    #[serde(default)]
    transliteration: Option<String>,
    #[serde(default)]
    instruction: Option<String>,
    #[serde(default = "default_repeat_count")]
    repeat_count: u16,
    #[serde(default)]
    audio_url: Option<String>,
    #[serde(default)]
    audio_file: Option<String>,
    #[serde(default)]
    order_index: u32,
}

fn default_repeat_count() -> u16 {
    1
}

fn map_db(e: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: e.to_string(),
    }
}

fn sqlite_table_exists(conn: &Connection, table: &str) -> BayaanResult<bool> {
    let count: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1",
            [table],
            |row| row.get(0),
        )
        .map_err(map_db)?;
    Ok(count > 0)
}

fn sqlite_col_exists(conn: &Connection, table: &str, col: &str) -> BayaanResult<bool> {
    let sql = format!("PRAGMA table_info(\"{}\")", table.replace('"', "\"\""));
    let mut stmt = conn.prepare(&sql).map_err(map_db)?;
    let rows = stmt
        .query_map([], |row| row.get::<_, String>(1))
        .map_err(map_db)?;
    for name in rows {
        if name.map_err(map_db)? == col {
            return Ok(true);
        }
    }
    Ok(false)
}

// ── Exact Category Title Shortenings (`Bayaan/utils/adhkarUtils.ts`) ────────

const TITLE_SHORTENINGS: &[(&str, &str)] = &[
    (
        "Words of remembrance for morning and evening",
        "Morning & Evening",
    ),
    ("What to say before sleeping", "Before Sleep"),
    ("supplications for when you wake up", "Waking Up"),
    (
        "What to do if you have a bad dream or nightmare",
        "Bad Dreams",
    ),
    (
        "What to say if you are afraid to go to sleep or feel lonely and depressed",
        "Fear of Sleep",
    ),
    (
        "Invocation to say if you stir in the night",
        "Stirring at Night",
    ),
    ("Invocation for entering the restroom", "Entering Restroom"),
    ("Invocation for leaving the restroom", "Leaving Restroom"),
    ("What to say before performing ablution", "Before Wudu"),
    ("What to say upon completing ablution", "After Wudu"),
    ("What to say when leaving the home", "Leaving Home"),
    ("What to say when entering the home", "Entering Home"),
    ("Invocation for going to the mosque", "Going to Mosque"),
    ("Invocation for entering the mosque", "Entering Mosque"),
    ("Invocation for leaving the mosque", "Leaving Mosque"),
    (
        "What to say upon hearing the Athan (call to prayer)",
        "Hearing Adhan",
    ),
    (
        "Invocations for the beginning of the prayer",
        "Opening Prayer",
    ),
    ("Invocations during Ruki' (bowing in prayer)", "During Ruku"),
    ("Invocations for rising from the Ruki'", "Rising from Ruku"),
    ("Invocations during Sujood", "During Sujood"),
    (
        "Invocations for sitting between two prostrations",
        "Between Prostrations",
    ),
    (
        "Invocation for At-Tashahhud (sitting in prayer)",
        "Tashahhud",
    ),
    (
        "How to recite blessings on the Prophet after the Tashahhud",
        "Salawat in Prayer",
    ),
    (
        "Invocations after the final Tash-ahhud and before ending the prayer",
        "Before Salam",
    ),
    ("What to say after completing the prayer", "After Prayer"),
    (
        "Supplications for prostrating due to recitation of the Qur'an",
        "Sujood Tilawah",
    ),
    ("Invocations for Qunut in the Witr prayer", "Qunut"),
    (
        "What to say immediately following the Witr prayer",
        "After Witr",
    ),
    (
        "Invocation against the distractions of Satan during the prayer and recitation of the Quran",
        "Against Distraction",
    ),
    ("Invocation when getting dressed", "Getting Dressed"),
    ("Invocation when putting on new clothes", "New Clothes"),
    (
        "Invocations for someone who has put on new clothes",
        "Complimenting Clothes",
    ),
    ("What to say when undressing", "Undressing"),
    ("Invocations before eating", "Before Eating"),
    ("Invocations after eating", "After Eating"),
    ("Invocations for breaking the fast", "Breaking Fast"),
    (
        "Invocation for a family who invites you to break your fast with them",
        "Iftar Invitation",
    ),
    ("A dinner guest's invocation for his host", "For Host"),
    (
        "Invocation for someone who gives you drink or offers it to you",
        "Offered Drink",
    ),
    (
        "Invocation for someone who offers you food when you are fasting, which you decline",
        "Declining Food",
    ),
    ("Invocation for traveling", "Starting Travel"),
    (
        "Invocation for riding in a vehicle or on an animal",
        "Riding Vehicle",
    ),
    (
        "Glorifying and magnifying Allah on the journey",
        "During Journey",
    ),
    ("The traveler's invocation at dawn", "Traveler at Dawn"),
    (
        "Invocation for a layover (stopping along the way) on the journey",
        "Travel Stop",
    ),
    ("Invocation for entering a town or city", "Entering Town"),
    (
        "What to say upon returning from a Journey",
        "Returning Home",
    ),
    (
        "The resident's invocations for the traveler",
        "For Traveler",
    ),
    (
        "The traveler's invocation for the one he leaves behind",
        "Leaving Behind",
    ),
    (
        "Invocation for when your vehicle or mount begins to fail",
        "Vehicle Trouble",
    ),
    ("Invocations for when the wind blows", "Wind Blowing"),
    ("Invocation for when it rains", "When Raining"),
    ("Supplication after it rains", "After Rain"),
    ("Some invocations for rain", "Seeking Rain"),
    ("Invocation for the withholding of the rain", "Drought"),
    ("Invocation for when it thunder", "Thunder"),
    ("Invocation for sighting the new moon", "New Moon"),
    (
        "Invocation for when you see the first dates of the season",
        "First Fruits",
    ),
    ("spreading the greetings of Salam (Peace)", "Giving Salam"),
    ("Invocation for sneezing", "Sneezing"),
    (
        "Invocation for someone who does good to you",
        "Thanking Others",
    ),
    (
        "The Expiation of Assembly - Kaffaratul-Majlis",
        "Leaving Gathering",
    ),
    ("What to say while sitting in an assembly", "In Gatherings"),
    ("Invocations in times of worry and grief", "Worry & Grief"),
    ("Invocations for anguish", "Anguish"),
    ("Invocation for anger", "Anger"),
    ("Invocation for when tragedy strikes", "Tragedy"),
    (
        "What to say when something that pleases you happens",
        "Good News",
    ),
    ("What to say when surprised or startled", "Surprise"),
    ("What to say when you feel frightened", "Fear"),
    ("What to say when you feel a pain in your body", "Pain"),
    (
        "Invocations against the Devil and his promptings",
        "Against Shaytan",
    ),
    ("What to say to foil the devil's plots", "Foiling Shaytan"),
    ("Invocation for fear of Shirk", "Fear of Shirk"),
    ("The excellence of remembering Allah", "Excellence of Dhikr"),
    (
        "The excellence of asking for Allah's blessings upon the Prophet pbuh",
        "Excellence of Salawat",
    ),
    ("How the Prophet glorified Allah", "Glorifying Allah"),
    ("Repentance and seeking forgiveness", "Istighfar"),
    ("Istikharah (seeking Allah's Counsel)", "Istikharah"),
    ("Invocation for entering a market", "Entering Market"),
    ("Invocations for the setting of a debt", "Settling Debt"),
    ("Invocation for the groom", "For Groom"),
    (
        "Congratulations for new parents and how they should respond",
        "New Parents",
    ),
    ("Invocations for visiting the sick", "Visiting Sick"),
    (
        "Invocations for the dead in the Funeral prayer",
        "Janazah Prayer",
    ),
    ("Invocation for the bereaved", "Condolences"),
    ("Invocation for visiting the graves", "Visiting Graves"),
    ("What to say and do if you commit a sin", "After Sinning"),
    (
        "The pilgrim's announcement of his arrival for Hajj or Umrah",
        "Talbiyah",
    ),
    (
        "Invocation to be recited on the Day of Arafat",
        "Day of Arafat",
    ),
    (
        "How to reply to a disbeliever if he says Salam to you",
        "Responding to Salam",
    ),
    (
        "What to say to the disbeliever if he sneezes and praises Allah",
        "Others Sneezing",
    ),
    (
        "Invocation for someone who tells you I love you for the sake of Allah",
        "Love for Allah",
    ),
    (
        "Invocation for someone who tells you: May Allah bless you",
        "Receiving Blessing",
    ),
    (
        "Invocation for someone who says: May Allah forgive you",
        "Receiving Forgiveness",
    ),
    (
        "Invocation for someone you have spoken ill to",
        "After Backbiting",
    ),
    (
        "Invocation for someone who offers you a share of his wealth",
        "Offered Wealth",
    ),
    (
        "How a Muslim should praise another Muslim",
        "Praising Others",
    ),
    (
        "What a Muslim should say when he is praised",
        "Being Praised",
    ),
    (
        "What to say if you see someone afflicted by misfortune",
        "Seeing Misfortune",
    ),
    (
        "What to say when you fear you may afflict something with the evil eye",
        "Avoiding Evil Eye",
    ),
    (
        "Types of goodness and good etiquette for community life",
        "Community Etiquette",
    ),
    (
        "What to say if something happens to please you or to displease you",
        "Good or Bad News",
    ),
    (
        "Invocation for when something you dislike happens, or for when you fail to achieve what you attempt to do",
        "Disappointment",
    ),
    (
        "Invocation for when you find something becoming difficult for you",
        "Difficulty",
    ),
    (
        "What to say when you are fasting and someone is rude to you",
        "Rudeness While Fasting",
    ),
    (
        "What to say if you fear people may harm you",
        "Fear of Harm",
    ),
    (
        "Invocations for if you are stricken by in your faith",
        "Doubt in Faith",
    ),
    (
        "Invocation for Allah's protection from the False Messiah",
        "Against Dajjal",
    ),
    ("Invocation against evil portent", "Against Bad Omens"),
    ("Invocation against an enemy", "Against Enemy"),
    (
        "Invocations against the oppression of rulers",
        "Against Oppression",
    ),
    (
        "Invocations for when you meet an adversary or a powerful ruler.",
        "Meeting Adversary",
    ),
    (
        "Invocation upon hearing a dog barking in the night",
        "Dog Barking",
    ),
    (
        "Invocation upon hearing the cock's crow or the bray of a donkey",
        "Animals Calling",
    ),
    (
        "How to seek Allah's protection for children",
        "Protecting Children",
    ),
    (
        "Invocation (upon receipt of the loan) for someone who lends you money",
        "Receiving Loan",
    ),
    (
        "The groom's supplication on the wedding night or when buying an animal",
        "Wedding Night",
    ),
    (
        "Invocation to be recited before intercourse",
        "Before Intimacy",
    ),
    ("The reward for visiting the sick", "Reward of Visiting"),
    ("Invocations of the terminal ill", "Terminal Illness"),
    (
        "What to encourage the dying person to say",
        "For Dying Person",
    ),
    (
        "Invocation for closing the eyes of the dead",
        "Closing Eyes",
    ),
    (
        "Invocations for a child in the Funeral prayer",
        "Child Janazah",
    ),
    (
        "Invocation to be recited when placing the dead in his grave",
        "Placing in Grave",
    ),
    (
        "Invocation to be recited after burying the dead",
        "After Burial",
    ),
    (
        "Saying Allahu Akbar when passing the Black Stone",
        "At Black Stone",
    ),
    (
        "Invocation to be recited between the Yemenite Corner and the Black Stone",
        "Between Corners",
    ),
    (
        "Invocation to be recited while standing at Safa and Marwah",
        "Safa & Marwah",
    ),
    (
        "Supplication to be recited at the sacred area of Muzdalifah",
        "At Muzdalifah",
    ),
    (
        "Saying Allahu Akbar while stoning the three pillars at Mina",
        "Stoning Jamarat",
    ),
    (
        "What to say when slaughtering or sacrificing an animal",
        "Slaughtering",
    ),
];
