//! UniFFI-exportable Data Transfer Objects (DTOs) bridging domain types from
//! `bayaan-quran`, `bayaan-i18n`, `bayaan-db`, `bayaan-mushaf`, and `bayaan-audio`
//! across Kotlin and Swift boundaries.
//!
//! Shared value objects from `bayaan-models` (`VerseKey`, `SurahMeta`, `PageLayout`,
//! `AudioTrack`, `PlaybackState`, `PlayerCommand`, `Bookmark`, `VerseNote`,
//! `VerseHighlight`, `SearchQuery`, `SearchHit`, `IrabWord`, `GharibEntry`,
//! `RasmNote`, `SimilarVerseGroup`, `WbwWord`, `BayaanError`, etc.) already derive
//! UniFFI scaffolding directly and are reused without wrapping.

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use bayaan_audio::{
    AdhkarItemSpec, AdhkarSession, AmbientMixerState, AmbientSoundId, AmbientTrackState,
    AudioChannel, AudioEffect, AudioSessionMode, RemoteCapabilities, SleepTimer, SleepTimerState,
    UnifiedAudioEffect, UnifiedAudioTransition, WordPlaybackState,
};
use bayaan_db::{AyahTheme, ReadingProgress, TimestampMeta, V2MigrationReport, WordStudyPaths};
use bayaan_i18n::{LanguageConfig, ScriptCode, UiFontStrategy};
use bayaan_models::{
    AdhkarDailySummary, AdhkarTimeWindow, AllahNameHighlightColor, AudioSourceKind, AudioTrack,
    BayaanError, DownloadKind, DownloadSpec, DownloadState, LanguageCode, LocalTimeContext,
    LockScreenMetadata, MushafLineType, MushafScript, NumberingSystem, PlaybackState, RewayahId,
    SurahMeta, TextDirection, VerseKey,
};
use bayaan_mushaf::{
    CacheStats, LineAlignment, LineGeometry, MemoryTier, MushafEvictionReport, PageGeometry, Rect,
    VerseGeometry, VerseHighlightRect, WordBox, WordHit,
};
use bayaan_quran::{NavigationCommand, PageBounds, RewayahMeta};
use serde::{Deserialize, Serialize};

use crate::audio_types::{FfiAudioNotice, FfiTrackControls};
use crate::content_types::{FfiAdhkarSuperCategory, FfiCatalogReciter, FfiSystemPlaylistSpec};
use crate::m8_m9_types::{
    FfiCarItem, FfiCarJuzGroup, FfiCarList, FfiCarReciter, FfiCarSection, FfiCarSurah,
    FfiCarVoiceSearchMetadata, FfiCompleteWidgetBundle, FfiWidgetKind,
};
use crate::mushaf_native_ffi::{FfiMushafPlaybackSnapshot, FfiMushafPlayerEffect};
use crate::user_v2_types::{
    FfiFavoriteReciter, FfiFavoriteSurah, FfiListeningHistoryEntry, FfiUserPlaylist,
};

// ── Engine Configuration ────────────────────────────────────────────────────

/// Device RAM tier controlling the strict live-page ceiling of Rust's bounded
/// Mushaf LRU cache (`LowRam2Gb = 6`, `Standard4Gb = 12`, `Tablet = 24`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiMemoryTier {
    /// 2 GB RAM devices: hard cap of 6 live Mushaf pages.
    LowRam2Gb,
    /// Standard 4 GB+ smartphones: hard cap of 12 live Mushaf pages.
    #[default]
    Standard4Gb,
    /// Tablets / two-page spreads: hard cap of 24 live Mushaf pages.
    Tablet,
}

impl From<FfiMemoryTier> for MemoryTier {
    fn from(value: FfiMemoryTier) -> Self {
        match value {
            FfiMemoryTier::LowRam2Gb => Self::LowRam2Gb,
            FfiMemoryTier::Standard4Gb => Self::Standard4Gb,
            FfiMemoryTier::Tablet => Self::Tablet,
        }
    }
}

impl From<MemoryTier> for FfiMemoryTier {
    fn from(value: MemoryTier) -> Self {
        match value {
            MemoryTier::LowRam2Gb => Self::LowRam2Gb,
            MemoryTier::Standard4Gb => Self::Standard4Gb,
            MemoryTier::Tablet => Self::Tablet,
        }
    }
}

/// Configuration passed to [`crate::BayaanEngine::new`].
///
/// Every asset path is optional so clients can boot cleanly in minimal environments,
/// staged downloads, or unit tests, opening only the databases present on disk.
/// When `user_db_path` is `None`, an in-memory SQLite `UserDb` is opened automatically.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct BayaanEngineConfig {
    /// Directory containing Mushaf databases & JSON layouts (e.g. `assets-linked/mushaf`).
    pub mushaf_dir: Option<String>,
    /// Root locales directory containing `<lang>/<ns>.json` bundles.
    pub locales_dir: Option<String>,
    /// Path to `quran-search-v1.db`.
    pub search_db_path: Option<String>,
    /// Optional companion verse-text database for enriched search snippets.
    pub search_text_db_path: Option<String>,
    /// Path to `irab-v2.db`.
    pub irab_db_path: Option<String>,
    /// Directory scanned for optional word-study DBs (`gharib-v1.db`, `rasm-v1.db`,
    /// `matching-ayah.db`, `mutashabihat.db`, `ayah-themes.db`).
    pub word_study_dir: Option<String>,
    /// Explicit override path to `gharib-v1.db`.
    pub gharib_db_path: Option<String>,
    /// Explicit override path to `rasm-v1.db`.
    pub rasm_db_path: Option<String>,
    /// Explicit override path to `matching-ayah.db`.
    pub matching_ayah_db_path: Option<String>,
    /// Explicit override path to `mutashabihat.db`.
    pub mutashabihat_db_path: Option<String>,
    /// Explicit override path to `ayah-themes.db`.
    pub themes_db_path: Option<String>,
    /// Path to bundled `wbw-en.db`.
    pub wbw_base_db_path: Option<String>,
    /// Writable directory storing per-language WBW cache overlays (`wbw-cache-<lang>.db`).
    pub wbw_overlay_dir: Option<String>,
    /// Path to `timestamps.db`.
    pub timestamps_db_path: Option<String>,
    /// Path to persistent WAL-mode `UserDb` SQLite file (in-memory if `None`).
    pub user_db_path: Option<String>,
    /// Initial active UI language.
    pub initial_language: LanguageCode,
    /// RAM tier governing the Mushaf LRU cache ceiling.
    pub memory_tier: FfiMemoryTier,
}

impl Default for BayaanEngineConfig {
    fn default() -> Self {
        Self {
            mushaf_dir: None,
            locales_dir: None,
            search_db_path: None,
            search_text_db_path: None,
            irab_db_path: None,
            word_study_dir: None,
            gharib_db_path: None,
            rasm_db_path: None,
            matching_ayah_db_path: None,
            mutashabihat_db_path: None,
            themes_db_path: None,
            wbw_base_db_path: None,
            wbw_overlay_dir: None,
            timestamps_db_path: None,
            user_db_path: None,
            initial_language: LanguageCode::En,
            memory_tier: FfiMemoryTier::Standard4Gb,
        }
    }
}

impl BayaanEngineConfig {
    /// Resolves effective [`WordStudyPaths`] combining `word_study_dir` auto-discovery
    /// with any explicitly supplied per-database overrides.
    pub(crate) fn resolved_word_study_paths(&self) -> Option<WordStudyPaths> {
        let mut paths = self
            .word_study_dir
            .as_deref()
            .map(WordStudyPaths::from_dir)
            .unwrap_or_default();

        if let Some(p) = &self.gharib_db_path {
            paths.gharib = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.rasm_db_path {
            paths.rasm = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.matching_ayah_db_path {
            paths.matching_ayah = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.mutashabihat_db_path {
            paths.mutashabihat = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.themes_db_path {
            paths.ayah_themes = Some(PathBuf::from(p));
        }

        let any_present = paths.gharib.is_some()
            || paths.rasm.is_some()
            || paths.matching_ayah.is_some()
            || paths.mutashabihat.is_some()
            || paths.ayah_themes.is_some();

        any_present.then_some(paths)
    }
}

// ── Quran & Navigation DTOs ─────────────────────────────────────────────────

/// UniFFI metadata record describing one of the 8 natively supported Mushaf Rewayat.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRewayahMeta {
    pub id: RewayahId,
    pub slug: String,
    pub name_en: String,
    pub short_name_en: String,
    pub name_arabic: String,
    pub short_name_arabic: String,
    pub qari_en: String,
    pub qari_arabic: String,
    pub default_script: MushafScript,
    pub supported_scripts: Vec<MushafScript>,
    pub has_diff_overlay: bool,
    pub counts_fatihah_basmala: bool,
    pub readings_member_index: u8,
    pub words_db_filename: String,
    pub overlay_prefix: Option<String>,
}

impl From<&RewayahMeta> for FfiRewayahMeta {
    fn from(meta: &RewayahMeta) -> Self {
        Self {
            id: meta.id,
            slug: meta.slug.to_owned(),
            name_en: meta.name_en.to_owned(),
            short_name_en: meta.short_name_en.to_owned(),
            name_arabic: meta.name_arabic.to_owned(),
            short_name_arabic: meta.short_name_arabic.to_owned(),
            qari_en: meta.qari_en.to_owned(),
            qari_arabic: meta.qari_arabic.to_owned(),
            default_script: meta.default_script,
            supported_scripts: meta.supported_scripts.to_vec(),
            has_diff_overlay: meta.has_diff_overlay,
            counts_fatihah_basmala: meta.counts_fatihah_basmala,
            readings_member_index: meta.readings_member_index,
            words_db_filename: meta.words_db_filename.to_owned(),
            overlay_prefix: meta.overlay_prefix.map(str::to_owned),
        }
    }
}

/// First and last verse appearing on a Mushaf page alongside its script & Juz metadata.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiPageBounds {
    pub script: MushafScript,
    pub page: u16,
    pub total_pages: u16,
    pub first_verse: VerseKey,
    pub last_verse: VerseKey,
    pub juz: u8,
}

impl From<PageBounds> for FfiPageBounds {
    fn from(bounds: PageBounds) -> Self {
        Self {
            script: bounds.script,
            page: bounds.page,
            total_pages: bounds.total_pages,
            first_verse: bounds.first_verse,
            last_verse: bounds.last_verse,
            juz: bounds.juz,
        }
    }
}

/// Structured Mushaf navigation command parsed from multi-language search input.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiNavigationCommand {
    Verse { verse_key: VerseKey },
    Page { page: u16 },
    Surah { surah: u16 },
    Juz { juz: u8 },
    Hizb { hizb: u8 },
    AyahInCurrentSurah { ayah: u16 },
}

impl From<NavigationCommand> for FfiNavigationCommand {
    fn from(cmd: NavigationCommand) -> Self {
        match cmd {
            NavigationCommand::Verse(verse_key) => Self::Verse { verse_key },
            NavigationCommand::Page(page) => Self::Page { page },
            NavigationCommand::Surah(surah) => Self::Surah { surah },
            NavigationCommand::Juz(juz) => Self::Juz { juz },
            NavigationCommand::Hizb(hizb) => Self::Hizb { hizb },
            NavigationCommand::AyahInCurrentSurah(ayah) => Self::AyahInCurrentSurah { ayah },
        }
    }
}

// ── Mushaf Geometry & Cache DTOs ────────────────────────────────────────────

/// Axis-aligned rectangle in pixel or normalized `[0.0, 1.0]` coordinates.
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiRect {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

impl From<Rect> for FfiRect {
    fn from(r: Rect) -> Self {
        Self {
            x: r.x,
            y: r.y,
            width: r.width,
            height: r.height,
        }
    }
}

/// Horizontal RTL alignment applied to a Mushaf line.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLineAlignment {
    JustifiedRtl,
    CenteredRtl,
    RightAlignedRtl,
}

impl From<LineAlignment> for FfiLineAlignment {
    fn from(alignment: LineAlignment) -> Self {
        match alignment {
            LineAlignment::JustifiedRtl => Self::JustifiedRtl,
            LineAlignment::CenteredRtl => Self::CenteredRtl,
            LineAlignment::RightAlignedRtl => Self::RightAlignedRtl,
        }
    }
}

/// Positioned word bounding box in pixel and viewport-normalized coordinates.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWordBox {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_number: u8,
    pub is_ayah_end: bool,
    pub rect: FfiRect,
    pub normalized: FfiRect,
}

impl From<WordBox> for FfiWordBox {
    fn from(w: WordBox) -> Self {
        Self {
            word_id: w.word_id,
            verse_key: w.verse_key,
            position: w.position,
            line_number: w.line_number,
            is_ayah_end: w.is_ayah_end,
            rect: w.rect.into(),
            normalized: w.normalized.into(),
        }
    }
}

/// Positioned Mushaf line geometry with RTL-ordered words.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiLineGeometry {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub alignment: FfiLineAlignment,
    pub surah_number: Option<u16>,
    pub rect: FfiRect,
    pub content_rect: FfiRect,
    pub normalized_rect: FfiRect,
    pub words: Vec<FfiWordBox>,
}

impl From<LineGeometry> for FfiLineGeometry {
    fn from(line: LineGeometry) -> Self {
        Self {
            line_number: line.line_number,
            line_type: line.line_type,
            alignment: line.alignment.into(),
            surah_number: line.surah_number,
            rect: line.rect.into(),
            content_rect: line.content_rect.into(),
            normalized_rect: line.normalized_rect.into(),
            words: line.words.into_iter().map(Into::into).collect(),
        }
    }
}

/// Per-line highlight rectangle segment belonging to a verse.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiVerseHighlightRect {
    pub verse_key: VerseKey,
    pub line_number: u8,
    pub rect: FfiRect,
    pub normalized: FfiRect,
}

impl From<VerseHighlightRect> for FfiVerseHighlightRect {
    fn from(seg: VerseHighlightRect) -> Self {
        Self {
            verse_key: seg.verse_key,
            line_number: seg.line_number,
            rect: seg.rect.into(),
            normalized: seg.normalized.into(),
        }
    }
}

/// Aggregated highlight geometry for one verse on a Mushaf page.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiVerseGeometry {
    pub verse_key: VerseKey,
    pub line_rects: Vec<FfiVerseHighlightRect>,
    pub bounding_rect: FfiRect,
    pub normalized_bounding_rect: FfiRect,
}

impl From<VerseGeometry> for FfiVerseGeometry {
    fn from(v: VerseGeometry) -> Self {
        Self {
            verse_key: v.verse_key,
            line_rects: v.line_rects.into_iter().map(Into::into).collect(),
            bounding_rect: v.bounding_rect.into(),
            normalized_bounding_rect: v.normalized_bounding_rect.into(),
        }
    }
}

/// Deterministic RTL geometry snapshot for one rendered Mushaf page.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPageGeometry {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub viewport_width: f32,
    pub viewport_height: f32,
    pub content_rect: FfiRect,
    pub lines: Vec<FfiLineGeometry>,
    pub verses: Vec<FfiVerseGeometry>,
}

impl From<PageGeometry> for FfiPageGeometry {
    fn from(geom: PageGeometry) -> Self {
        Self {
            page_number: geom.page_number,
            script: geom.script,
            rewayah: geom.rewayah,
            viewport_width: geom.viewport_width,
            viewport_height: geom.viewport_height,
            content_rect: geom.content_rect.into(),
            lines: geom.lines.into_iter().map(Into::into).collect(),
            verses: geom.verses.into_iter().map(Into::into).collect(),
        }
    }
}

/// Result of hit-testing a tap coordinate on a Mushaf page.
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiWordHit {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_number: u8,
    pub is_ayah_end: bool,
    pub rect: FfiRect,
}

impl From<WordHit> for FfiWordHit {
    fn from(hit: WordHit) -> Self {
        Self {
            word_id: hit.word_id,
            verse_key: hit.verse_key,
            position: hit.position,
            line_number: hit.line_number,
            is_ayah_end: hit.is_ayah_end,
            rect: hit.rect.into(),
        }
    }
}

/// Live telemetry snapshot for Rust's bounded Mushaf LRU cache.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiCacheStats {
    pub hits: u64,
    pub misses: u64,
    pub evictions: u64,
    pub live_pages: u32,
    pub capacity: u32,
    pub estimated_bytes: u64,
}

impl From<CacheStats> for FfiCacheStats {
    fn from(stats: CacheStats) -> Self {
        Self {
            hits: stats.hits,
            misses: stats.misses,
            evictions: stats.evictions,
            live_pages: stats.live_pages.min(u32::MAX as usize) as u32,
            capacity: stats.capacity.min(u32::MAX as usize) as u32,
            estimated_bytes: stats.estimated_bytes as u64,
        }
    }
}

// ── Study & Timestamps DTOs ─────────────────────────────────────────────────

/// Thematic ayah range decoded from `ayah-themes.db`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAyahTheme {
    pub theme: String,
    pub surah_number: u16,
    pub ayah_from: u16,
    pub ayah_to: u16,
    pub keywords: Vec<String>,
    pub total_ayahs: u16,
}

impl From<AyahTheme> for FfiAyahTheme {
    fn from(t: AyahTheme) -> Self {
        Self {
            theme: t.theme,
            surah_number: t.surah_number,
            ayah_from: t.ayah_from,
            ayah_to: t.ayah_to,
            keywords: t.keywords,
            total_ayahs: t.total_ayahs,
        }
    }
}

/// Millisecond timing bounds for one recited ayah (`timestamps.db`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiAyahTiming {
    pub verse_key: VerseKey,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
}

impl From<bayaan_db::AyahTiming> for FfiAyahTiming {
    fn from(t: bayaan_db::AyahTiming) -> Self {
        Self {
            verse_key: t.verse_key,
            timestamp_from_ms: t.timestamp_from_ms,
            timestamp_to_ms: t.timestamp_to_ms,
            duration_ms: t.duration_ms,
        }
    }
}

/// Reciter timing-stream metadata from `timestamps.db`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTimestampMeta {
    pub rewayat_id: String,
    pub slug: String,
    pub source: String,
    pub audio_source: String,
    pub version: u32,
    pub total_ayahs: u32,
    pub has_word_segments: bool,
    pub audio_url_pattern: Option<String>,
    pub url_padding: String,
}

impl From<TimestampMeta> for FfiTimestampMeta {
    fn from(m: TimestampMeta) -> Self {
        Self {
            rewayat_id: m.rewayat_id,
            slug: m.slug,
            source: m.source,
            audio_source: m.audio_source,
            version: m.version,
            total_ayahs: m.total_ayahs,
            has_word_segments: m.has_word_segments,
            audio_url_pattern: m.audio_url_pattern,
            url_padding: m.url_padding,
        }
    }
}

// ── Audio Coordinator DTOs ──────────────────────────────────────────────────

/// OS lock-screen / Bluetooth / CarPlay / Android Auto remote transport capabilities.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, uniffi::Record)]
pub struct FfiRemoteCapabilities {
    pub can_play: bool,
    pub can_pause: bool,
    pub can_next: bool,
    pub can_previous: bool,
    pub can_seek: bool,
    pub can_stop: bool,
}

impl From<RemoteCapabilities> for FfiRemoteCapabilities {
    fn from(caps: RemoteCapabilities) -> Self {
        Self {
            can_play: caps.can_play,
            can_pause: caps.can_pause,
            can_next: caps.can_next,
            can_previous: caps.can_previous,
            can_seek: caps.can_seek,
            can_stop: caps.can_stop,
        }
    }
}

/// Pure imperative side effect returned by Rust's `AudioCoordinator` for Kotlin Media3
/// and Swift AVFoundation / `MPNowPlayingInfoCenter` to execute.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiAudioEffect {
    LoadAndPlay {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    LoadPaused {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    Pause {
        source: AudioSourceKind,
    },
    Resume {
        source: AudioSourceKind,
    },
    SeekToMs {
        source: AudioSourceKind,
        position_ms: u64,
    },
    Stop {
        source: AudioSourceKind,
    },
    SetPlaybackRate {
        source: AudioSourceKind,
        rate: f32,
    },
    SetAmbientVolume {
        volume: f32,
    },
    UpdateLockScreen {
        metadata: LockScreenMetadata,
        capabilities: FfiRemoteCapabilities,
    },
    ClearLockScreen,
}

impl From<AudioEffect> for FfiAudioEffect {
    fn from(effect: AudioEffect) -> Self {
        match effect {
            AudioEffect::LoadAndPlay {
                source,
                track,
                start_position_ms,
                playback_rate,
            } => Self::LoadAndPlay {
                source,
                track,
                start_position_ms,
                playback_rate,
            },
            AudioEffect::LoadPaused {
                source,
                track,
                start_position_ms,
                playback_rate,
            } => Self::LoadPaused {
                source,
                track,
                start_position_ms,
                playback_rate,
            },
            AudioEffect::Pause { source } => Self::Pause { source },
            AudioEffect::Resume { source } => Self::Resume { source },
            AudioEffect::SeekToMs {
                source,
                position_ms,
            } => Self::SeekToMs {
                source,
                position_ms,
            },
            AudioEffect::Stop { source } => Self::Stop { source },
            AudioEffect::SetPlaybackRate { source, rate } => Self::SetPlaybackRate { source, rate },
            AudioEffect::SetAmbientVolume { volume } => Self::SetAmbientVolume { volume },
            AudioEffect::UpdateLockScreen {
                metadata,
                capabilities,
            } => Self::UpdateLockScreen {
                metadata,
                capabilities: capabilities.into(),
            },
            AudioEffect::ClearLockScreen => Self::ClearLockScreen,
        }
    }
}

/// Combined audio state-machine transition returned across the FFI boundary.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAudioTransition {
    pub state: PlaybackState,
    pub capabilities: FfiRemoteCapabilities,
    pub lock_screen: Option<LockScreenMetadata>,
    pub effects: Vec<FfiAudioEffect>,
}

/// Specification for one dhikr audio item in a structured Adhkar playback session.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarItemSpec {
    pub track: AudioTrack,
    pub repeat_count: u16,
}

impl From<FfiAdhkarItemSpec> for AdhkarItemSpec {
    fn from(spec: FfiAdhkarItemSpec) -> Self {
        Self::new(spec.track, spec.repeat_count)
    }
}

// ── UserDb DTOs ─────────────────────────────────────────────────────────────

/// User reading position and Khatm completion tracker (`UserDb`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiReadingProgress {
    pub id: String,
    pub last_page: u16,
    pub last_verse_key: Option<VerseKey>,
    pub rewayah: RewayahId,
    pub scroll_offset: f64,
    pub pages_read: Vec<u16>,
    pub khatm_count: u32,
    pub updated_at_ms: i64,
}

impl From<ReadingProgress> for FfiReadingProgress {
    fn from(p: ReadingProgress) -> Self {
        Self {
            id: p.id,
            last_page: p.last_page,
            last_verse_key: p.last_verse_key,
            rewayah: p.rewayah,
            scroll_offset: p.scroll_offset,
            pages_read: p.pages_read,
            khatm_count: p.khatm_count,
            updated_at_ms: p.updated_at_ms,
        }
    }
}

impl From<FfiReadingProgress> for ReadingProgress {
    fn from(p: FfiReadingProgress) -> Self {
        Self {
            id: p.id,
            last_page: p.last_page,
            last_verse_key: p.last_verse_key,
            rewayah: p.rewayah,
            scroll_offset: p.scroll_offset,
            pages_read: p.pages_read,
            khatm_count: p.khatm_count,
            updated_at_ms: p.updated_at_ms,
        }
    }
}

/// Summary of records imported during a non-destructive RN v2 -> Bayaan 4.0 migration.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default, uniffi::Record)]
pub struct FfiV2MigrationReport {
    pub bookmarks_imported: u32,
    pub notes_imported: u32,
    pub highlights_imported: u32,
    pub playlists_imported: u32,
    pub playlist_items_imported: u32,
    pub skipped_invalid: u32,
}

impl From<V2MigrationReport> for FfiV2MigrationReport {
    fn from(r: V2MigrationReport) -> Self {
        let clamp = |v: usize| v.min(u32::MAX as usize) as u32;
        Self {
            bookmarks_imported: clamp(r.bookmarks_imported),
            notes_imported: clamp(r.notes_imported),
            highlights_imported: clamp(r.highlights_imported),
            playlists_imported: clamp(r.playlists_imported),
            playlist_items_imported: clamp(r.playlist_items_imported),
            skipped_invalid: clamp(r.skipped_invalid),
        }
    }
}

// ── Localization DTOs ───────────────────────────────────────────────────────

/// Key-value interpolation parameter for `{{var}}` placeholders in localized strings.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTranslationParam {
    pub key: String,
    pub value: String,
}

/// ISO 15924 script identifier for Bayaan's 20 shipped UI languages.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiScriptCode {
    Latn,
    Arab,
    Beng,
    Deva,
    Mlym,
    Taml,
    Cyrl,
}

impl From<ScriptCode> for FfiScriptCode {
    fn from(code: ScriptCode) -> Self {
        match code {
            ScriptCode::Latn => Self::Latn,
            ScriptCode::Arab => Self::Arab,
            ScriptCode::Beng => Self::Beng,
            ScriptCode::Deva => Self::Deva,
            ScriptCode::Mlym => Self::Mlym,
            ScriptCode::Taml => Self::Taml,
            ScriptCode::Cyrl => Self::Cyrl,
        }
    }
}

/// UI typeface strategy for native platform chrome (`bayaan-i18n`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiUiFontStrategy {
    Manrope,
    PlexSansArabic,
    System,
}

impl From<UiFontStrategy> for FfiUiFontStrategy {
    fn from(s: UiFontStrategy) -> Self {
        match s {
            UiFontStrategy::Manrope => Self::Manrope,
            UiFontStrategy::PlexSansArabic => Self::PlexSansArabic,
            UiFontStrategy::System => Self::System,
        }
    }
}

/// Static localization configuration for one of Bayaan's 20 shipped UI languages.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLanguageConfig {
    pub code: LanguageCode,
    pub bcp47: String,
    pub endonym: String,
    pub english_name: String,
    pub direction: TextDirection,
    pub script: FfiScriptCode,
    pub ui_font: FfiUiFontStrategy,
    pub allows_letter_spacing: bool,
    pub numbering_system: NumberingSystem,
    pub group_separator: String,
    pub decimal_separator: String,
    pub secondary_group_size: u8,
    pub script_name_is_arabic: bool,
    pub understands_arabic: bool,
    pub recommended_translation_id: Option<String>,
    pub recommended_tafseer_id: Option<String>,
}

impl From<&LanguageConfig> for FfiLanguageConfig {
    fn from(cfg: &LanguageConfig) -> Self {
        Self {
            code: cfg.code,
            bcp47: cfg.bcp47.to_owned(),
            endonym: cfg.endonym.to_owned(),
            english_name: cfg.english_name.to_owned(),
            direction: cfg.direction,
            script: cfg.script.into(),
            ui_font: cfg.ui_font.into(),
            allows_letter_spacing: cfg.allows_letter_spacing,
            numbering_system: cfg.numbering_system,
            group_separator: cfg.group_separator.to_owned(),
            decimal_separator: cfg.decimal_separator.to_owned(),
            secondary_group_size: cfg.secondary_group_size,
            script_name_is_arabic: cfg.script_name_is_arabic,
            understands_arabic: cfg.understands_arabic,
            recommended_translation_id: cfg.recommended_translation_id.map(str::to_owned),
            recommended_tafseer_id: cfg.recommended_tafseer_id.map(|id| id.to_string()),
        }
    }
}

/// Diagnostic summary returned by `BayaanEngine::reload_assets_dir`, `hydrate_background`,
/// and `asset_status`.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiAssetLoadReport {
    pub mushaf_loaded: bool,
    pub fonts_loaded_count: u32,
    pub qpc_tajweed_loaded: bool,
    pub locales_loaded: bool,
    pub search_loaded: bool,
    pub irab_loaded: bool,
    pub word_study_loaded: bool,
    pub wbw_loaded: bool,
    pub timestamps_loaded: bool,
    pub adhkar_loaded: bool,
    pub adhkar_count: u32,
    pub reciters_loaded: bool,
    pub reciters_count: u32,
    pub bundled_translations_imported: u32,
    pub bundled_tafaseer_imported: u32,
}

// ── Cancellation, Observer & Memory Eviction (`FFI_SPEC.md` §1.4, §3.1) ─────

/// Cooperative atomic cancellation token shared across Swift/Kotlin and Rust background tasks.
#[derive(uniffi::Object)]
pub struct FfiCancellationToken {
    cancelled: AtomicBool,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync + 'static>() {}
    assert_send_sync::<FfiCancellationToken>();
};

impl FfiCancellationToken {
    pub(crate) fn atomic_flag(&self) -> &AtomicBool {
        &self.cancelled
    }
}

#[uniffi::export]
impl FfiCancellationToken {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self {
            cancelled: AtomicBool::new(false),
        })
    }

    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::Release);
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Acquire)
    }
}

/// Detailed telemetry returned by `BayaanEngine::on_memory_pressure`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiMemoryEvictionReport {
    pub evicted_pages: u32,
    pub evicted_geometries: u32,
    pub evicted_idle_connections: u32,
    pub evicted_rewayah_units: u32,
    pub freed_bytes_estimate: u64,
}

impl FfiMemoryEvictionReport {
    pub(crate) fn from_parts(
        mushaf: MushafEvictionReport,
        evicted_rn_connections: usize,
        evicted_rewayah_units: usize,
        extra_freed_bytes: usize,
    ) -> Self {
        let clamp = |v: usize| v.min(u32::MAX as usize) as u32;
        Self {
            evicted_pages: clamp(mushaf.evicted_pages),
            evicted_geometries: clamp(mushaf.evicted_geometries),
            evicted_idle_connections: clamp(
                mushaf
                    .evicted_idle_connections
                    .saturating_add(evicted_rn_connections),
            ),
            evicted_rewayah_units: clamp(evicted_rewayah_units),
            freed_bytes_estimate: (mushaf.freed_bytes_estimate as u64)
                .saturating_add(extra_freed_bytes as u64),
        }
    }
}

/// Domains of `UserDb` state that changed in a committed transaction (`FFI_SPEC.md` §1.4).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiUserDataDomain {
    Settings,
    Bookmarks,
    Highlights,
    Notes,
    Playlists,
    LovedTracks,
    FavoriteReciters,
    RecentlyPlayed,
    Adhkar,
    Downloads,
    Uploads,
    RecitationLog,
    SearchHistory,
    Analytics,
}

/// Typed push events delivered from Rust to Swift/Kotlin via [`BayaanEngineObserver`].
///
/// Rust ALWAYS drops every engine lock BEFORE invoking `on_engine_event`.
#[derive(Debug, Clone, uniffi::Enum)]
#[allow(clippy::large_enum_variant)]
pub enum FfiEngineEvent {
    AssetsHydrated {
        report: FfiAssetLoadReport,
    },
    AudioTransition {
        transition: FfiUnifiedAudioTransition,
    },
    DownloadProgress {
        task_id: String,
        kind: DownloadKind,
        bytes_done: u64,
        bytes_total: Option<u64>,
        state: DownloadState,
    },
    UserDataChanged {
        domains: Vec<FfiUserDataDomain>,
    },
    MigrationProgress {
        stage: String,
        completed_stages: u32,
        total_stages: u32,
    },
    MemoryPressureHandled {
        freed_bytes_estimate: u64,
    },
    CatalogUpdated {
        catalog_version: String,
    },
}

/// Typed observer callback interface implemented by Swift/Kotlin coordinators (`FFI_SPEC.md` §1.4).
#[uniffi::export(callback_interface)]
pub trait BayaanEngineObserver: Send + Sync {
    fn on_engine_event(&self, event: FfiEngineEvent);
}

// ── Unified Audio & Microphone Arbitration DTOs (`FFI_SPEC.md` §3.5) ────────

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAudioChannel {
    Idle,
    Main,
    Mushaf,
    Adhkar,
    Word,
    MicActive,
}

impl From<AudioChannel> for FfiAudioChannel {
    fn from(c: AudioChannel) -> Self {
        match c {
            AudioChannel::Idle => Self::Idle,
            AudioChannel::Main => Self::Main,
            AudioChannel::Mushaf => Self::Mushaf,
            AudioChannel::Adhkar => Self::Adhkar,
            AudioChannel::Word => Self::Word,
            AudioChannel::MicActive => Self::MicActive,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAudioSessionMode {
    Inactive,
    Playback,
    MicCapture,
}

impl From<AudioSessionMode> for FfiAudioSessionMode {
    fn from(m: AudioSessionMode) -> Self {
        match m {
            AudioSessionMode::Inactive => Self::Inactive,
            AudioSessionMode::Playback => Self::Playback,
            AudioSessionMode::MicCapture => Self::MicCapture,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAmbientSoundId {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl From<AmbientSoundId> for FfiAmbientSoundId {
    fn from(s: AmbientSoundId) -> Self {
        match s {
            AmbientSoundId::Rain => Self::Rain,
            AmbientSoundId::Forest => Self::Forest,
            AmbientSoundId::Ocean => Self::Ocean,
            AmbientSoundId::Stream => Self::Stream,
            AmbientSoundId::Thunder => Self::Thunder,
            AmbientSoundId::Fireplace => Self::Fireplace,
            AmbientSoundId::Wind => Self::Wind,
        }
    }
}

impl From<FfiAmbientSoundId> for AmbientSoundId {
    fn from(s: FfiAmbientSoundId) -> Self {
        match s {
            FfiAmbientSoundId::Rain => Self::Rain,
            FfiAmbientSoundId::Forest => Self::Forest,
            FfiAmbientSoundId::Ocean => Self::Ocean,
            FfiAmbientSoundId::Stream => Self::Stream,
            FfiAmbientSoundId::Thunder => Self::Thunder,
            FfiAmbientSoundId::Fireplace => Self::Fireplace,
            FfiAmbientSoundId::Wind => Self::Wind,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiAmbientTrackState {
    pub sound_id: FfiAmbientSoundId,
    pub enabled: bool,
    pub playing: bool,
    pub volume: f32,
}

impl From<AmbientTrackState> for FfiAmbientTrackState {
    fn from(t: AmbientTrackState) -> Self {
        Self {
            sound_id: t.sound_id.into(),
            enabled: t.enabled,
            playing: t.playing,
            volume: t.volume,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAmbientMixerState {
    pub tracks: Vec<FfiAmbientTrackState>,
    pub paused_for_mic: bool,
}

impl From<AmbientMixerState> for FfiAmbientMixerState {
    fn from(m: AmbientMixerState) -> Self {
        Self {
            tracks: m.tracks.into_iter().map(Into::into).collect(),
            paused_for_mic: m.paused_for_mic,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordPlaybackState {
    pub verse_key: VerseKey,
    pub position: u16,
    pub url: String,
    pub is_playing: bool,
}

impl From<WordPlaybackState> for FfiWordPlaybackState {
    fn from(w: WordPlaybackState) -> Self {
        Self {
            verse_key: w.verse_key,
            position: w.position,
            url: w.url,
            is_playing: w.is_playing,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarSessionState {
    pub category_id: String,
    pub category_title: String,
    pub current_index: u32,
    pub total_items: u32,
    pub repeat_count: u16,
    pub current_repeat: u16,
    pub current_track: Option<AudioTrack>,
}

impl From<AdhkarSession> for FfiAdhkarSessionState {
    fn from(s: AdhkarSession) -> Self {
        let current_track = s.current_track().cloned();
        Self {
            category_id: s.category_id,
            category_title: s.category_title,
            current_index: s.current_index.min(u32::MAX as usize) as u32,
            total_items: s.total_items.min(u32::MAX as usize) as u32,
            repeat_count: s.repeat_count,
            current_repeat: s.current_repeat,
            current_track,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSleepTimerMode {
    EndOfSurah,
    Minutes { minutes: u32 },
}

impl From<SleepTimer> for FfiSleepTimerMode {
    fn from(t: SleepTimer) -> Self {
        match t {
            SleepTimer::EndOfSurah => Self::EndOfSurah,
            SleepTimer::Minutes(minutes) => Self::Minutes { minutes },
        }
    }
}

impl From<FfiSleepTimerMode> for SleepTimer {
    fn from(t: FfiSleepTimerMode) -> Self {
        match t {
            FfiSleepTimerMode::EndOfSurah => Self::EndOfSurah,
            FfiSleepTimerMode::Minutes { minutes } => Self::Minutes(minutes),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiSleepTimerState {
    pub mode: FfiSleepTimerMode,
    pub remaining_ms: Option<u64>,
}

impl From<SleepTimerState> for FfiSleepTimerState {
    fn from(s: SleepTimerState) -> Self {
        Self {
            mode: s.timer.into(),
            remaining_ms: s.remaining_ms,
        }
    }
}

/// Unified imperative audio/session side effect emitted by `UnifiedAudioState`.
#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiUnifiedAudioEffect {
    ConfigureAudioSession {
        mode: FfiAudioSessionMode,
    },
    PauseChannel {
        channel: FfiAudioChannel,
    },
    StopRecitation {
        reason: String,
    },
    Coordinator {
        effect: FfiAudioEffect,
    },
    MushafPlayer {
        effect: FfiMushafPlayerEffect,
    },
    PlayWord {
        verse_key: VerseKey,
        position: u16,
        url: String,
    },
    StopWord,
    SetAmbientTrack {
        sound_id: FfiAmbientSoundId,
        enabled: bool,
        volume: f32,
    },
    PauseAllAmbient,
    StopAllAmbient,
}

impl From<UnifiedAudioEffect> for FfiUnifiedAudioEffect {
    fn from(e: UnifiedAudioEffect) -> Self {
        match e {
            UnifiedAudioEffect::ConfigureAudioSession { mode } => {
                Self::ConfigureAudioSession { mode: mode.into() }
            }
            UnifiedAudioEffect::PauseChannel { channel } => Self::PauseChannel {
                channel: channel.into(),
            },
            UnifiedAudioEffect::StopRecitation { reason } => Self::StopRecitation { reason },
            UnifiedAudioEffect::Coordinator(effect) => Self::Coordinator {
                effect: effect.into(),
            },
            UnifiedAudioEffect::MushafPlayer(effect) => Self::MushafPlayer {
                effect: effect.into(),
            },
            UnifiedAudioEffect::PlayWord {
                verse_key,
                position,
                url,
            } => Self::PlayWord {
                verse_key,
                position,
                url,
            },
            UnifiedAudioEffect::StopWord => Self::StopWord,
            UnifiedAudioEffect::SetAmbientTrack {
                sound_id,
                enabled,
                volume,
            } => Self::SetAmbientTrack {
                sound_id: sound_id.into(),
                enabled,
                volume,
            },
            UnifiedAudioEffect::PauseAllAmbient => Self::PauseAllAmbient,
            UnifiedAudioEffect::StopAllAmbient => Self::StopAllAmbient,
        }
    }
}

/// Single authoritative unified transition returned by every audio & mic mutation (`FFI_SPEC.md` §3.5).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiUnifiedAudioTransition {
    pub transition_seq: u64,
    pub active_channel: FfiAudioChannel,
    pub playback_state: PlaybackState,
    pub mushaf_state: FfiMushafPlaybackSnapshot,
    pub adhkar_session: Option<FfiAdhkarSessionState>,
    pub word_state: Option<FfiWordPlaybackState>,
    pub ambient_mixer: FfiAmbientMixerState,
    pub mic_active: bool,
    pub session_mode: FfiAudioSessionMode,
    pub lock_screen: Option<LockScreenMetadata>,
    pub capabilities: FfiRemoteCapabilities,
    pub sleep_timer: Option<FfiSleepTimerState>,
    pub car_mode: bool,
    pub adhkar_track_controls: Option<FfiTrackControls>,
    pub notices: Vec<FfiAudioNotice>,
    pub effects: Vec<FfiUnifiedAudioEffect>,
}

impl From<UnifiedAudioTransition> for FfiUnifiedAudioTransition {
    fn from(t: UnifiedAudioTransition) -> Self {
        Self {
            transition_seq: t.transition_seq,
            active_channel: t.active_channel.into(),
            playback_state: t.playback_state,
            mushaf_state: t.mushaf_state.into(),
            adhkar_session: t.adhkar_session.map(Into::into),
            word_state: t.word_state.map(Into::into),
            ambient_mixer: t.ambient_mixer.into(),
            mic_active: t.mic_active,
            session_mode: t.session_mode.into(),
            lock_screen: t.lock_screen,
            capabilities: t.capabilities.into(),
            sleep_timer: t.sleep_timer.map(Into::into),
            car_mode: t.car_mode,
            adhkar_track_controls: t.adhkar_track_controls.map(Into::into),
            notices: t.notices.into_iter().map(Into::into).collect(),
            effects: t.effects.into_iter().map(Into::into).collect(),
        }
    }
}

// ── Deterministic Local Time Context (`FFI_SPEC.md` §3.5) ───────────────────

/// Wall-clock local time context passed from iOS/Android for deterministic situational rules
/// (Friday Al-Kahf, Bedtime Al-Mulk, Morning/Evening Adhkar, daily streak rollovers).
///
/// `local_weekday` follows Gregorian `1 = Sun .. 7 = Sat` (`Calendar.component(.weekday)`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLocalTimeContext {
    pub now_unix_ms: i64,
    pub local_ymd: String,
    pub local_hour: u8,
    pub local_weekday: u8,
    pub tz_offset_minutes: i32,
}

impl FfiLocalTimeContext {
    /// Validates and converts this FFI record into [`LocalTimeContext`].
    pub(crate) fn to_model(&self) -> Result<LocalTimeContext, BayaanError> {
        let mut parts = self.local_ymd.trim().split('-');
        let year_s = parts.next().ok_or_else(|| BayaanError::InvalidArgument {
            message: format!(
                "invalid local_ymd '{}': expected YYYY-MM-DD",
                self.local_ymd
            ),
        })?;
        let month_s = parts.next().ok_or_else(|| BayaanError::InvalidArgument {
            message: format!(
                "invalid local_ymd '{}': expected YYYY-MM-DD",
                self.local_ymd
            ),
        })?;
        let day_s = parts.next().ok_or_else(|| BayaanError::InvalidArgument {
            message: format!(
                "invalid local_ymd '{}': expected YYYY-MM-DD",
                self.local_ymd
            ),
        })?;
        if parts.next().is_some() {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "invalid local_ymd '{}': expected YYYY-MM-DD",
                    self.local_ymd
                ),
            });
        }
        let year = year_s
            .parse::<i32>()
            .map_err(|_| BayaanError::InvalidArgument {
                message: format!("invalid year in local_ymd '{}'", self.local_ymd),
            })?;
        let month = month_s
            .parse::<u8>()
            .map_err(|_| BayaanError::InvalidArgument {
                message: format!("invalid month in local_ymd '{}'", self.local_ymd),
            })?;
        let day = day_s
            .parse::<u8>()
            .map_err(|_| BayaanError::InvalidArgument {
                message: format!("invalid day in local_ymd '{}'", self.local_ymd),
            })?;
        let tz_offset_seconds = self.tz_offset_minutes.saturating_mul(60);
        let local_secs = self
            .now_unix_ms
            .div_euclid(1_000)
            .saturating_add(i64::from(tz_offset_seconds));
        let minute = ((local_secs.rem_euclid(3_600)) / 60) as u8;
        let ctx = LocalTimeContext {
            year,
            month,
            day,
            weekday: self.local_weekday,
            hour: self.local_hour,
            minute,
            tz_offset_seconds,
        };
        ctx.validate()?;
        Ok(ctx)
    }
}

// ── UserDb Settings, Session, Storage & Catalog DTOs (`FFI_SPEC.md` §3.6–3.8) ──

fn default_true() -> bool {
    true
}

fn default_appearance_mode() -> String {
    "system".to_owned()
}

fn default_page_design() -> String {
    "book".to_owned()
}

fn default_arabic_text_weight() -> String {
    "normal".to_owned()
}

fn default_view_mode() -> String {
    "mushaf".to_owned()
}

fn default_scroll_direction() -> String {
    "horizontal".to_owned()
}

/// Canonical persisted app & Mushaf settings snapshot stored in `UserDb`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct FfiAppSettingsSnapshot {
    pub language: LanguageCode,
    pub reading_theme_id: String,
    pub dark_reading_theme_id: String,
    pub mushaf_script: MushafScript,
    pub rewayah: RewayahId,
    pub tajweed_enabled: bool,
    pub rewayah_highlights_enabled: bool,
    pub allah_name_highlight_color: Option<AllahNameHighlightColor>,
    pub keep_screen_awake: bool,
    pub arabic_font_scale: f32,
    pub translation_font_scale: f32,
    pub active_translation_ids: Vec<String>,
    pub active_tafseer_id: Option<String>,
    pub default_reciter_id: Option<String>,
    pub default_rewayat_id: Option<String>,
    pub playback_speed: f32,
    pub recitation_hide_text: bool,
    pub haptics_enabled: bool,
    pub analytics_consent: bool,
    pub updated_at_ms: i64,
    #[serde(default = "default_true")]
    #[uniffi(default = true)]
    pub recitation_check_mistakes: bool,
    #[serde(default = "default_true")]
    #[uniffi(default = true)]
    pub recitation_mistake_haptics: bool,
    /// App appearance preference (`"system"` | `"light"` | `"dark"`).
    #[serde(default = "default_appearance_mode")]
    #[uniffi(default = "system")]
    pub appearance_mode: String,
    /// Mushaf page framing design (`"book"` | `"fullscreen"`).
    #[serde(default = "default_page_design")]
    #[uniffi(default = "book")]
    pub page_design: String,
    /// Arabic glyph weight (`"normal"` | `"medium"` | `"bold"`).
    #[serde(default = "default_arabic_text_weight")]
    #[uniffi(default = "normal")]
    pub arabic_text_weight: String,
    /// Thematic passage highlighting toggle in Mushaf (`mushafSettingsStore.ts`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub show_themes: bool,
    /// Word-by-word inline glosses toggle in Mushaf (`mushafSettingsStore.ts`, default `false`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub show_wbw: bool,
    /// Mushaf view mode (`"mushaf"` | `"list"`).
    #[serde(default = "default_view_mode")]
    #[uniffi(default = "mushaf")]
    pub view_mode: String,
    /// Mushaf page scroll direction (`"horizontal"` | `"vertical"`).
    #[serde(default = "default_scroll_direction")]
    #[uniffi(default = "horizontal")]
    pub scroll_direction: String,
    /// Cold-launch Mushaf restoration flag (`_layout.tsx:lastScreenWasMushaf`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub last_screen_was_mushaf: bool,
    /// Experimental Tashkeel (Beta) checking toggle (`mushafSettingsStore.ts`, default `false`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub recitation_check_tashkeel: bool,
    /// Experimental Tajweed (Alpha) checking toggle (`mushafSettingsStore.ts`, default `false`).
    #[serde(default)]
    #[uniffi(default = false)]
    pub recitation_check_tajweed: bool,
}

impl Default for FfiAppSettingsSnapshot {
    fn default() -> Self {
        Self {
            language: LanguageCode::En,
            reading_theme_id: bayaan_models::DEFAULT_LIGHT_THEME_ID.to_owned(),
            dark_reading_theme_id: bayaan_models::DEFAULT_DARK_THEME_ID.to_owned(),
            mushaf_script: MushafScript::Madani1405,
            rewayah: RewayahId::Hafs,
            tajweed_enabled: false,
            rewayah_highlights_enabled: true,
            allah_name_highlight_color: None,
            keep_screen_awake: true,
            arabic_font_scale: 1.0,
            translation_font_scale: 1.0,
            active_translation_ids: vec!["saheeh".to_owned()],
            active_tafseer_id: Some("169".to_owned()),
            default_reciter_id: None,
            default_rewayat_id: None,
            playback_speed: 1.0,
            recitation_hide_text: false,
            haptics_enabled: true,
            analytics_consent: true,
            updated_at_ms: 0,
            recitation_check_mistakes: true,
            recitation_mistake_haptics: true,
            appearance_mode: default_appearance_mode(),
            page_design: default_page_design(),
            arabic_text_weight: default_arabic_text_weight(),
            show_themes: false,
            show_wbw: false,
            view_mode: default_view_mode(),
            scroll_direction: default_scroll_direction(),
            last_screen_was_mushaf: false,
            recitation_check_tashkeel: false,
            recitation_check_tajweed: false,
        }
    }
}

/// Sparse patch applied atomically to [`FfiAppSettingsSnapshot`] inside `UserDb`.
#[derive(Debug, Clone, Default, PartialEq, uniffi::Record)]
pub struct FfiAppSettingsPatch {
    pub language: Option<LanguageCode>,
    pub reading_theme_id: Option<String>,
    pub dark_reading_theme_id: Option<String>,
    pub mushaf_script: Option<MushafScript>,
    pub rewayah: Option<RewayahId>,
    pub tajweed_enabled: Option<bool>,
    pub rewayah_highlights_enabled: Option<bool>,
    pub set_allah_name_highlight: bool,
    pub allah_name_highlight_color: Option<AllahNameHighlightColor>,
    pub keep_screen_awake: Option<bool>,
    pub arabic_font_scale: Option<f32>,
    pub translation_font_scale: Option<f32>,
    pub active_translation_ids: Option<Vec<String>>,
    pub set_active_tafseer: bool,
    pub active_tafseer_id: Option<String>,
    pub set_default_reciter: bool,
    pub default_reciter_id: Option<String>,
    pub default_rewayat_id: Option<String>,
    pub playback_speed: Option<f32>,
    pub recitation_hide_text: Option<bool>,
    pub haptics_enabled: Option<bool>,
    pub analytics_consent: Option<bool>,
    #[uniffi(default = None)]
    pub recitation_check_mistakes: Option<bool>,
    #[uniffi(default = None)]
    pub recitation_mistake_haptics: Option<bool>,
    #[uniffi(default = None)]
    pub appearance_mode: Option<String>,
    #[uniffi(default = None)]
    pub page_design: Option<String>,
    #[uniffi(default = None)]
    pub arabic_text_weight: Option<String>,
    #[uniffi(default = None)]
    pub show_themes: Option<bool>,
    #[uniffi(default = None)]
    pub show_wbw: Option<bool>,
    #[uniffi(default = None)]
    pub view_mode: Option<String>,
    #[uniffi(default = None)]
    pub scroll_direction: Option<String>,
    #[uniffi(default = None)]
    pub last_screen_was_mushaf: Option<bool>,
    #[uniffi(default = None)]
    pub recitation_check_tashkeel: Option<bool>,
    #[uniffi(default = None)]
    pub recitation_check_tajweed: Option<bool>,
}

/// Per-UI-language reading-aid toggles (`store/readingAidsByLanguage.ts`):
/// isolated per language (`en` defaults `show_translation=true, wbw_show_translation=true`;
/// `ar` defaults all four flags to `false`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct FfiReadingAidsSettings {
    pub show_translation: bool,
    pub show_transliteration: bool,
    pub wbw_show_translation: bool,
    pub wbw_show_transliteration: bool,
}

/// Sparse patch applied to a single UI language's persisted reading-aid toggles.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiReadingAidsPatch {
    #[uniffi(default = None)]
    pub show_translation: Option<bool>,
    #[uniffi(default = None)]
    pub show_transliteration: Option<bool>,
    #[uniffi(default = None)]
    pub wbw_show_translation: Option<bool>,
    #[uniffi(default = None)]
    pub wbw_show_transliteration: Option<bool>,
}

/// Persisted Mushaf reader session restore state (`mushaf-session`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct FfiMushafSessionState {
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub page: u16,
    pub view_mode: String,
    pub last_verse_key: Option<VerseKey>,
    pub updated_at_ms: i64,
}

/// Filesystem paths supplied by the native platform for Rust storage usage inspection (`IR-AND-002`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStoragePaths {
    pub documents_dir: String,
    pub caches_dir: Option<String>,
    pub sqlite_dir: Option<String>,
    /// Optional explicit read-only bundled assets directory (e.g., Android `<filesDir>/bayaan_data/`).
    /// Always excluded from `other_bytes` and cache/orphan sweeps alongside `<documents_dir>/bayaan_data/`.
    #[uniffi(default = None)]
    pub bundled_assets_dir: Option<String>,
}

/// Categorized on-disk storage usage breakdown computed in pure Rust.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiStorageBreakdown {
    pub total_bytes: u64,
    pub qcf_fonts_bytes: u64,
    pub qcf_fonts_count: u32,
    pub tilawa_models_bytes: u64,
    pub surah_audio_bytes: u64,
    pub surah_audio_count: u32,
    pub uploads_bytes: u64,
    pub uploads_count: u32,
    pub databases_bytes: u64,
    pub caches_bytes: u64,
    pub other_bytes: u64,
}

impl From<bayaan_content::DiskStorageBreakdown> for FfiStorageBreakdown {
    fn from(b: bayaan_content::DiskStorageBreakdown) -> Self {
        Self {
            total_bytes: b.total_bytes,
            qcf_fonts_bytes: b.qcf_fonts_bytes,
            qcf_fonts_count: b.qcf_fonts_count,
            tilawa_models_bytes: b.tilawa_models_bytes,
            surah_audio_bytes: b.surah_audio_bytes,
            surah_audio_count: b.surah_audio_count,
            uploads_bytes: b.uploads_bytes,
            uploads_count: b.uploads_count,
            databases_bytes: b.databases_bytes,
            caches_bytes: b.caches_bytes,
            other_bytes: b.other_bytes,
        }
    }
}

/// 3-way Surah list sort order (`origin/develop` Surahs screen).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiSurahSortMode {
    Asc,
    Desc,
    Revelation,
}

impl From<FfiSurahSortMode> for bayaan_quran::SurahSortMode {
    fn from(m: FfiSurahSortMode) -> Self {
        match m {
            FfiSurahSortMode::Asc => Self::Asc,
            FfiSurahSortMode::Desc => Self::Desc,
            FfiSurahSortMode::Revelation => Self::Revelation,
        }
    }
}

/// Sectioned Surah list group (with Juz headers on `Asc`/`Desc`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSurahListSection {
    pub section_title: String,
    pub juz_number: Option<u8>,
    pub surahs: Vec<SurahMeta>,
}

/// Deterministic situational surah prompt (Friday Al-Kahf / Bedtime Al-Mulk).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSituationalSurahPrompt {
    pub surah: u16,
    pub reason_key: String,
}

/// Canonical 12 `origin/develop` `branding.js` Home shelves (NO Khatmah shelf).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHomeShelfKind {
    ContinueListening,
    NewToQuran,
    Favorites,
    Featured,
    Adhkar,
    FollowAlong,
    Playlists,
    Exclusives,
    Tajweed,
    Memorization,
    Rewayat,
    Collection,
}

/// One structured shelf inside [`FfiHomeFeed`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeShelf {
    pub id: String,
    pub kind: FfiHomeShelfKind,
    pub title_key: String,
    pub reciters: Vec<FfiCatalogReciter>,
    pub playlists: Vec<FfiSystemPlaylistSpec>,
    pub adhkar_categories: Vec<FfiAdhkarSuperCategory>,
    pub listening_history: Vec<FfiListeningHistoryEntry>,
}

/// Complete deterministic Home feed computed in Rust from `FfiLocalTimeContext` + `UserDb` + catalogs.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeFeed {
    pub generated_at_ms: i64,
    pub local_ymd: String,
    pub surah_of_the_day: u16,
    pub situational_surah: Option<FfiSituationalSurahPrompt>,
    pub adhkar_time_window: AdhkarTimeWindow,
    pub situational_adhkar_super_id: Option<String>,
    pub hero_cards: Vec<String>,
    pub shelves: Vec<FfiHomeShelf>,
}

/// Canonical 4 titled CarPlay tabs (+ detached `.search` system tab with Siri assistant cell).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiCarTabKind {
    Home,
    Library,
    Reciters,
    Surahs,
}

/// Deterministic CarPlay & Android Auto snapshot (`FFI_SPEC.md` §3.5, `IR-AND-003`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCarSnapshot {
    pub generated_at_ms: i64,
    pub local_ymd: String,
    pub tabs: Vec<FfiCarTabKind>,
    pub search_tab_enabled: bool,
    pub surah_of_the_day: u16,
    pub situational_surah: Option<FfiSituationalSurahPrompt>,
    pub adhkar_time_window: AdhkarTimeWindow,
    pub situational_adhkar_super_id: Option<String>,
    pub recents: Vec<FfiListeningHistoryEntry>,
    pub favorite_reciters: Vec<FfiFavoriteReciter>,
    pub favorite_surahs: Vec<FfiFavoriteSurah>,
    pub user_playlists: Vec<FfiUserPlaylist>,
    pub system_playlists: Vec<FfiSystemPlaylistSpec>,
    pub featured_reciters: Vec<FfiCatalogReciter>,
    pub surahs_count: u16,
    /// Canonical HTTPS CDN base URL for Surah artwork cards (`"https://cdn.thebayaan.com/assets/car/surah/"`).
    #[uniffi(default = "https://cdn.thebayaan.com/assets/car/surah/")]
    pub surah_artwork_base: String,
    /// Primary reciter resolved for quick-play actions on Car Home / Surahs.
    #[uniffi(default = None)]
    pub top_reciter_id: Option<String>,
    /// Structured Car Home sections (Jump back in, Favorites, Playlists, etc.) with download & completion state.
    #[uniffi(default = [])]
    pub home_sections: Vec<FfiCarSection>,
    /// Browsable Library tab items (Loved, Playlists, Downloads, Uploads).
    #[uniffi(default = [])]
    pub library_items: Vec<FfiCarItem>,
    /// Browsable drill-down lists keyed by list ID (`loved`, `downloads`, `uploads`, `playlists`, `playlist:*`, `sys:*`).
    #[uniffi(default = [])]
    pub lists: Vec<FfiCarList>,
    /// Reciters ordered favorites-first then alphabetical, strictly capped at 250 (`CAR_MAX_RECITERS`).
    #[uniffi(default = [])]
    pub reciters: Vec<FfiCarReciter>,
    /// Total reciters available prior to the 250-reciter Car cap.
    #[uniffi(default = 0)]
    pub total_reciters_before_cap: u32,
    /// Complete 114-surah catalog metadata for Car Surahs tab & voice matching.
    #[uniffi(default = [])]
    pub surahs: Vec<FfiCarSurah>,
    /// Non-duplicating Car Juz groupings spanning Juz `1..=30` across all 114 surahs.
    #[uniffi(default = [])]
    pub juz_groups: Vec<FfiCarJuzGroup>,
    /// Complete 30-entry Juz index (`1..=30`).
    #[uniffi(default = [])]
    pub juz_30_groups: Vec<FfiCarJuzGroup>,
    /// Canonical `"{reciter_id}:{rewayat_id}:{surah_id}"` keys for offline-available surahs.
    #[uniffi(default = [])]
    pub downloaded_keys: Vec<String>,
    /// Top 6 recent plays for the CarPlay Search tab (`CAR_SEARCH_RECENTS_LIMIT`).
    #[uniffi(default = [])]
    pub search_recents: Vec<FfiCarItem>,
    /// Voice-search aliases & vocabulary donated to SiriKit / Android Auto.
    #[uniffi(default = None)]
    pub voice_search: Option<FfiCarVoiceSearchMetadata>,
    /// Canonical serialized camelCase `CarSnapshotDocument` JSON ready for CarPlay / Android Auto caches.
    #[uniffi(default = "")]
    pub snapshot_json: String,
}

/// Deterministic Widget snapshot (`FFI_SPEC.md` §3.8, `IR-AND-003`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWidgetSnapshot {
    pub generated_at_ms: i64,
    pub local_ymd: String,
    pub surah_of_the_day: u16,
    pub situational_surah: Option<FfiSituationalSurahPrompt>,
    pub adhkar_time_window: AdhkarTimeWindow,
    pub situational_adhkar_super_id: Option<String>,
    pub adhkar_daily_summary: AdhkarDailySummary,
    pub last_listened: Option<FfiListeningHistoryEntry>,
    pub reading_progress: Option<FfiReadingProgress>,
    pub active_channel: FfiAudioChannel,
    pub playback_state: PlaybackState,
    /// Complete portable widget payload covering all 14 iOS widgets, all 12 Android Glance widgets,
    /// all 5 configuration activities, both ControlWidgets, and both Live Activities (`IR-AND-003`).
    #[uniffi(default = None)]
    pub bundle: Option<FfiCompleteWidgetBundle>,
    /// Canonical camelCase `snapshot.json` v1 string ready for App Group / SharedPreferences persistence.
    #[uniffi(default = "")]
    pub snapshot_json: String,
    /// Canonical camelCase `content.json` v1 string ready for App Group / SharedPreferences persistence.
    #[uniffi(default = "")]
    pub content_json: String,
    /// Canonical camelCase `catalog.json` v1 string backing all 5 widget configuration pickers.
    #[uniffi(default = "")]
    pub catalog_json: String,
    /// Covered iOS WidgetKit kinds (14 when complete).
    #[uniffi(default = [])]
    pub covered_ios_widgets: Vec<FfiWidgetKind>,
    /// Covered Android Glance AppWidget kinds (12 when complete — `IR-AND-003`).
    #[uniffi(default = [])]
    pub covered_android_glance_widgets: Vec<FfiWidgetKind>,
    /// Covered configurable widget kinds (5 when complete — `IR-AND-003`).
    #[uniffi(default = [])]
    pub configurable_widgets: Vec<FfiWidgetKind>,
}

/// Tilawa `'v1'` + `secondLook` asset manifest (`FFI_SPEC.md` §3.4).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTilawaAssetManifest {
    pub v1_model: DownloadSpec,
    pub v1_reference: DownloadSpec,
    pub second_look_model: DownloadSpec,
    pub bundled_alternatives_relpath: String,
    pub bundled_v1_constants_relpath: String,
    pub bundled_follower_constants_relpath: String,
    pub legacy_v0_cleanup_relpaths: Vec<String>,
}

/// Paths passed by iOS to `migrate_ios_rn_v2` and `verify_ios_rn_v2_migration` (`FFI_SPEC.md` §3.8).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIosMigrationPaths {
    pub documents_dir: String,
    pub sqlite_dir: String,
    pub async_storage_dir: String,
    pub app_group_dir: String,
    pub legacy_documents_mmkv_dir: Option<String>,
    pub app_group_defaults_json: Option<String>,
    pub current_apple_languages: Vec<String>,
}

impl From<&FfiIosMigrationPaths> for bayaan_db::IosMigrationPaths {
    fn from(p: &FfiIosMigrationPaths) -> Self {
        Self {
            documents_dir: p.documents_dir.clone(),
            sqlite_dir: p.sqlite_dir.clone(),
            async_storage_dir: p.async_storage_dir.clone(),
            app_group_dir: p.app_group_dir.clone(),
            legacy_documents_mmkv_dir: p.legacy_documents_mmkv_dir.clone(),
            app_group_defaults_json: p.app_group_defaults_json.clone(),
            current_apple_languages: p.current_apple_languages.clone(),
        }
    }
}

/// Paths passed by Android to `migrate_android_rn_v2` and `verify_android_rn_v2_migration` (`IR-AND-001`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAndroidMigrationPaths {
    pub files_dir: String,
    pub sqlite_dir: String,
    pub rk_storage_db_path: Option<String>,
    pub mmkv_dir: Option<String>,
    pub widgets_prefs_json: Option<String>,
    pub i18n_util_prefs_json: Option<String>,
    pub current_system_locales: Vec<String>,
}

impl From<&FfiAndroidMigrationPaths> for bayaan_db::AndroidMigrationPaths {
    fn from(p: &FfiAndroidMigrationPaths) -> Self {
        Self {
            files_dir: p.files_dir.clone(),
            sqlite_dir: p.sqlite_dir.clone(),
            rk_storage_db_path: p.rk_storage_db_path.clone(),
            mmkv_dir: p.mmkv_dir.clone(),
            widgets_prefs_json: p.widgets_prefs_json.clone(),
            i18n_util_prefs_json: p.i18n_util_prefs_json.clone(),
            current_system_locales: p.current_system_locales.clone(),
        }
    }
}
