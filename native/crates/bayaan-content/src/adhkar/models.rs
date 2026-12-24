//! Public enums and data models of the Adhkar catalog, audio, Quran spans,
//! playback session, search results and daily progress.

use std::collections::HashMap;

use bayaan_models::{AdhkarCategory, AdhkarTimeWindow, DhikrItem, VerseKey};
use serde::{Deserialize, Serialize};

use super::*;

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
