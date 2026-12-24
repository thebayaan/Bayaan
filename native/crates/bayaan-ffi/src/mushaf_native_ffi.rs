//! UniFFI records, enums, and pure-Rust functions for:
//! - QCF 1440 Mushaf page models, OpenType `COLR`/`CPAL` binary patching & em layout
//! - Mushaf Ayah-by-Ayah Playback Engine (`MushafPlaybackController`)
//! - RN-compatible `verse-annotations.db` + dynamic `translations.db`/`tafaseer.db` readers
//! - Cross-Rewayah word readings (`dk_readings.db`) & Quran Root/Lemma search catalog

use bayaan_audio::{
    MushafPlaybackConfig, MushafPlaybackSnapshot, MushafPlayerEffect, MushafVerseEndpoint,
};
use bayaan_content::{QcfCacheStats, QcfLegacyCleanupPlan, QcfLegacyCleanupReport};
use bayaan_db::{
    IrabBook, IrabBookPassages, QuranLemma, QuranRoot, RnBookmarkRecord, RnDownloadedEditionMeta,
    RnDownloadedTafseerText, RnNoteRecord, RootSearchHits, SharedPhraseGroup,
};
use bayaan_models::{
    BayaanError, GharibEntry, IrabPassage, IrabWord, RasmNote, RewayahId, SearchHit,
    SimilarVerseMatch, VerseKey, WbwWord,
};
use bayaan_mushaf::{
    MemberReadingOverride, QcfFontVariant, QcfLine, QcfLineType, QcfPageModel,
    QcfPlacedLineMetrics, QcfWord, QcfWordHit, ReadingGroup, ReadingGroupKind, TajweedConfig,
    WordReadingSlot, analyze_text_tajweed, find_allah_name_spans, layout_qcf_page_em,
    patch_qcf_font_bytes, word_contains_allah_name,
};

use crate::audio_types::{FfiAudioUnitTarget, FfiTimingNumberingMode, audio_unit_range};
use crate::types::{FfiAllahNameSpan, FfiTajweedSpan, convert_tajweed_spans};

// ============================================================================
// 1. QCF 1440 FFI Types & Stateless Functions
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiQcfLineType {
    Ayah,
    SurahName,
    Basmallah,
}

impl From<QcfLineType> for FfiQcfLineType {
    fn from(v: QcfLineType) -> Self {
        match v {
            QcfLineType::Ayah => Self::Ayah,
            QcfLineType::SurahName => Self::SurahName,
            QcfLineType::Basmallah => Self::Basmallah,
        }
    }
}

impl From<FfiQcfLineType> for QcfLineType {
    fn from(v: FfiQcfLineType) -> Self {
        match v {
            FfiQcfLineType::Ayah => Self::Ayah,
            FfiQcfLineType::SurahName => Self::SurahName,
            FfiQcfLineType::Basmallah => Self::Basmallah,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQcfWord {
    pub id: u32,
    pub surah: u16,
    pub ayah: u16,
    pub position: u16,
    pub glyph: String,
    pub is_ayah_end: bool,
}

impl From<&QcfWord> for FfiQcfWord {
    fn from(w: &QcfWord) -> Self {
        Self {
            id: w.id,
            surah: w.surah,
            ayah: w.ayah,
            position: w.position,
            glyph: w.glyph.clone(),
            is_ayah_end: w.is_ayah_end,
        }
    }
}

impl From<FfiQcfWord> for QcfWord {
    fn from(w: FfiQcfWord) -> Self {
        Self {
            id: w.id,
            surah: w.surah,
            ayah: w.ayah,
            position: w.position,
            glyph: w.glyph,
            is_ayah_end: w.is_ayah_end,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQcfLine {
    pub line_number: u8,
    pub line_type: FfiQcfLineType,
    pub is_centered: bool,
    pub surah_number: Option<u16>,
    pub words: Vec<FfiQcfWord>,
}

impl From<&QcfLine> for FfiQcfLine {
    fn from(l: &QcfLine) -> Self {
        Self {
            line_number: l.line_number,
            line_type: l.line_type.into(),
            is_centered: l.is_centered,
            surah_number: l.surah_number,
            words: l.words.iter().map(Into::into).collect(),
        }
    }
}

impl From<FfiQcfLine> for QcfLine {
    fn from(l: FfiQcfLine) -> Self {
        Self {
            line_number: l.line_number,
            line_type: l.line_type.into(),
            is_centered: l.is_centered,
            surah_number: l.surah_number,
            words: l.words.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQcfPage {
    pub page_number: u16,
    pub lines: Vec<FfiQcfLine>,
}

impl From<&QcfPageModel> for FfiQcfPage {
    fn from(p: &QcfPageModel) -> Self {
        Self {
            page_number: p.page_number,
            lines: p.lines.iter().map(Into::into).collect(),
        }
    }
}

impl From<FfiQcfPage> for QcfPageModel {
    fn from(p: FfiQcfPage) -> Self {
        Self {
            page_number: p.page_number,
            lines: p.lines.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiQcfPlacedLine {
    pub line_index: u32,
    pub line_number: u8,
    pub line_type: FfiQcfLineType,
    pub is_centered: bool,
    pub surah_number: Option<u16>,
    pub y_top: f32,
    pub height: f32,
    pub baseline: f32,
    pub font_size: f32,
    pub gap: f32,
    pub word_xs: Vec<f32>,
    pub word_widths: Vec<f32>,
}

impl From<QcfPlacedLineMetrics> for FfiQcfPlacedLine {
    fn from(m: QcfPlacedLineMetrics) -> Self {
        Self {
            line_index: m.line_index,
            line_number: m.line_number,
            line_type: m.line_type.into(),
            is_centered: m.is_centered,
            surah_number: m.surah_number,
            y_top: m.y_top,
            height: m.height,
            baseline: m.baseline,
            font_size: m.font_size,
            gap: m.gap,
            word_xs: m.word_xs,
            word_widths: m.word_widths,
        }
    }
}

/// Exact QCF 1440 tap hit returned by O(1) cached `hit_test_qcf_page`.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiQcfWordHit {
    pub line_index: u32,
    pub line_number: u8,
    pub word_index: u32,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub glyph: String,
    pub is_ayah_end: bool,
    pub x: f32,
    pub y_top: f32,
    pub width: f32,
    pub height: f32,
}

impl From<QcfWordHit> for FfiQcfWordHit {
    fn from(h: QcfWordHit) -> Self {
        Self {
            line_index: h.line_index,
            line_number: h.line_number,
            word_index: h.word_index,
            word_id: h.word_id,
            verse_key: h.verse_key,
            position: h.position,
            glyph: h.glyph,
            is_ayah_end: h.is_ayah_end,
            x: h.x,
            y_top: h.y_top,
            width: h.width,
            height: h.height,
        }
    }
}

/// QCF V4 font manager cache statistics across disk (`Documents/qcf-fonts/p{page}-v4.ttf`)
/// and the 24-typeface in-memory LRU (`v4` / `v4-dark` / `v4-mono`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQcfCacheStats {
    pub loaded_typefaces: u32,
    pub capacity: u32,
    pub hits: u64,
    pub misses: u64,
    pub evictions: u64,
    pub estimated_memory_bytes: u64,
    pub downloaded_pages_on_disk: u32,
    pub disk_bytes: u64,
    pub active_families: Vec<String>,
}

impl From<QcfCacheStats> for FfiQcfCacheStats {
    fn from(s: QcfCacheStats) -> Self {
        Self {
            loaded_typefaces: s.loaded_typefaces.min(u32::MAX as usize) as u32,
            capacity: s.capacity.min(u32::MAX as usize) as u32,
            hits: s.hits,
            misses: s.misses,
            evictions: s.evictions,
            estimated_memory_bytes: s.estimated_memory_bytes,
            downloaded_pages_on_disk: s.downloaded_pages_on_disk,
            disk_bytes: s.disk_bytes,
            active_families: s.active_families,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQcfLegacyCleanupPlan {
    pub fonts_dir: String,
    pub pattern: String,
    pub legacy_files_to_remove: Vec<String>,
    pub stale_part_files_to_remove: Vec<String>,
    pub reclaimable_bytes: u64,
}

impl From<QcfLegacyCleanupPlan> for FfiQcfLegacyCleanupPlan {
    fn from(p: QcfLegacyCleanupPlan) -> Self {
        Self {
            fonts_dir: p.fonts_dir,
            pattern: p.pattern,
            legacy_files_to_remove: p.legacy_files_to_remove,
            stale_part_files_to_remove: p.stale_part_files_to_remove,
            reclaimable_bytes: p.reclaimable_bytes,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiQcfLegacyCleanupReport {
    pub removed_legacy_files: u32,
    pub removed_stale_parts: u32,
    pub freed_bytes: u64,
}

impl From<QcfLegacyCleanupReport> for FfiQcfLegacyCleanupReport {
    fn from(r: QcfLegacyCleanupReport) -> Self {
        Self {
            removed_legacy_files: r.removed_legacy_files,
            removed_stale_parts: r.removed_stale_parts,
            freed_bytes: r.freed_bytes,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQcfTypefaceInsertResult {
    pub evicted_page: Option<u16>,
    pub evicted_variant: Option<String>,
    pub live_count: u32,
    pub capacity: u32,
}

/// Constructs the canonical 1-based word-only Hafs WBW audio URL
/// (`https://audio.qurancdn.com/wbw/{surah:03}_{ayah:03}_{word_position:03}.mp3`),
/// matching `origin/develop` `services/wbw/wordAudio.ts:6-31` (strictly skipping stop marks).
#[uniffi::export]
pub fn word_audio_url(surah: u16, ayah: u16, word_position: u16) -> Result<String, BayaanError> {
    bayaan_db::word_audio_url(surah, ayah, word_position)
}

/// Pure-Rust OpenType `COLR`/`CPAL` sfnt binary patcher for QCF 1440 v4 fonts.
#[uniffi::export]
pub fn patch_qcf_font_variant(ttf_bytes: Vec<u8>, variant: String) -> Vec<u8> {
    patch_qcf_font_bytes(&ttf_bytes, QcfFontVariant::parse(&variant))
}

/// Pure-Rust QCF 1440 em-based page layout (`QCFPageLayout.ts` 1:1 parity).
#[uniffi::export]
#[allow(clippy::too_many_arguments)]
pub fn layout_qcf_page(
    page: FfiQcfPage,
    line_word_advances_em: Vec<Vec<f32>>,
    content_width: f32,
    content_height: f32,
    content_margin_left: f32,
    padding_top: f32,
    base_line_height: f32,
    center_opening_pages: bool,
) -> Vec<FfiQcfPlacedLine> {
    let model: QcfPageModel = page.into();
    layout_qcf_page_em(
        &model,
        &line_word_advances_em,
        content_width,
        content_height,
        content_margin_left,
        padding_top,
        base_line_height,
        center_opening_pages,
    )
    .into_iter()
    .map(Into::into)
    .collect()
}

// ============================================================================
// 2. Mushaf Ayah-by-Ayah Playback Engine FFI Types
// ============================================================================

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiMushafPlaybackSnapshot {
    pub active: bool,
    pub paused: bool,
    pub rewayat_id: String,
    pub reciter_id: Option<String>,
    pub reciter_name: String,
    pub current_surah: u16,
    pub current_ayah: u16,
    pub rate: f32,
    pub in_basmala_intro: bool,
    pub has_timestamps: bool,
    pub numbering_mode: FfiTimingNumberingMode,
    pub current_verse_keys: Vec<String>,
    pub current_verse_label: Option<String>,
    pub range_start_surah: Option<u16>,
    pub range_start_ayah: Option<u16>,
    pub range_end_surah: Option<u16>,
    pub range_end_ayah: Option<u16>,
    pub verse_repeat_count: u32,
    pub range_repeat_count: u32,
    pub verse_play_count: u32,
    pub range_play_count: u32,
    pub duration_ms: u64,
    pub position_ms: u64,
    pub ignored_start_verse_key: Option<String>,
}

impl From<MushafPlaybackSnapshot> for FfiMushafPlaybackSnapshot {
    fn from(s: MushafPlaybackSnapshot) -> Self {
        Self {
            active: s.active,
            paused: s.paused,
            rewayat_id: s.rewayat_id,
            reciter_id: s.reciter_id,
            reciter_name: s.reciter_name,
            current_surah: s.current_surah,
            current_ayah: s.current_ayah,
            rate: s.rate,
            in_basmala_intro: s.in_basmala_intro,
            has_timestamps: s.has_timestamps,
            numbering_mode: s.numbering_mode.into(),
            current_verse_keys: s.current_verse_keys,
            current_verse_label: s.current_verse_label,
            range_start_surah: s.range_start.map(|e| e.surah),
            range_start_ayah: s.range_start.map(|e| e.ayah),
            range_end_surah: s.range_end.map(|e| e.surah),
            range_end_ayah: s.range_end.map(|e| e.ayah),
            verse_repeat_count: s.verse_repeat_count,
            range_repeat_count: s.range_repeat_count,
            verse_play_count: s.verse_play_count,
            range_play_count: s.range_play_count,
            duration_ms: s.duration_ms,
            position_ms: s.position_ms,
            ignored_start_verse_key: s.ignored_start_verse_key,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiMushafPlaybackRequest {
    pub rewayat_id: String,
    pub reciter_name: String,
    pub server_url: String,
    pub surah: u16,
    pub start_ayah: u16,
    pub range_start_surah: Option<u16>,
    pub range_start_ayah: Option<u16>,
    pub range_end_surah: Option<u16>,
    pub range_end_ayah: Option<u16>,
    pub verse_repeat: u32,
    pub range_repeat: u32,
    pub rate: f32,
    #[uniffi(default = None)]
    pub reciter_rewayah_name: Option<String>,
    #[uniffi(default = None)]
    pub mushaf_rewayah: Option<RewayahId>,
    #[uniffi(default = None)]
    pub reciter_id: Option<String>,
    /// The verse unit to start at. It only applies when `surah` and `start_ayah` equal the
    /// unit's `surah` and `hafs_first_ayah`.
    #[uniffi(default = None)]
    pub start_unit: Option<FfiAudioUnitTarget>,
    /// First verse of a range given as verse units. With `range_end_unit`, the units replace
    /// `range_start_*` / `range_end_*` with their Hafs verses; one unit alone is ignored. The
    /// same unit at both ends repeats that verse alone.
    #[uniffi(default = None)]
    pub range_start_unit: Option<FfiAudioUnitTarget>,
    /// Last verse of the unit range.
    #[uniffi(default = None)]
    pub range_end_unit: Option<FfiAudioUnitTarget>,
}

impl TryFrom<FfiMushafPlaybackRequest> for MushafPlaybackConfig {
    type Error = BayaanError;

    fn try_from(r: FfiMushafPlaybackRequest) -> Result<Self, BayaanError> {
        let range_start = match (r.range_start_surah, r.range_start_ayah) {
            (Some(s), Some(a)) => Some(MushafVerseEndpoint { surah: s, ayah: a }),
            _ => None,
        };
        let range_end = match (r.range_end_surah, r.range_end_ayah) {
            (Some(s), Some(a)) => Some(MushafVerseEndpoint { surah: s, ayah: a }),
            _ => None,
        };
        Ok(Self {
            rewayat_id: r.rewayat_id,
            reciter_id: r.reciter_id,
            reciter_name: r.reciter_name,
            server_url: r.server_url,
            surah: r.surah,
            start_ayah: r.start_ayah,
            range_start,
            range_end,
            verse_repeat: r.verse_repeat,
            range_repeat: r.range_repeat,
            rate: r.rate,
            reciter_rewayah_name: r.reciter_rewayah_name,
            mushaf_rewayah: r.mushaf_rewayah.unwrap_or(RewayahId::Hafs),
            start_unit: r.start_unit.map(TryInto::try_into).transpose()?,
            range_units: audio_unit_range(r.range_start_unit, r.range_end_unit)?,
        })
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiMushafPlayerEffect {
    FetchTimestamps {
        rewayat_id: String,
        surah: u16,
        cdn_url: String,
    },
    FetchTimingVoteSamples {
        rewayat_id: String,
        surahs: Vec<u16>,
        cdn_urls: Vec<String>,
    },
    LoadSurahAudio {
        url: String,
        surah: u16,
        ayah: u16,
        seek_ms: u64,
        rate: f32,
        reciter_name: String,
        reciter_id: Option<String>,
        auto_play: bool,
    },
    SeekToMs {
        position_ms: u64,
        surah: u16,
        ayah: u16,
    },
    SetRate {
        rate: f32,
    },
    PausePlayer,
    ResumePlayer,
    StopPlayer,
    EmitState {
        playback_state: String,
        surah: u16,
        ayah: u16,
    },
    EmitAyah {
        surah: u16,
        ayah: u16,
        verse_key: String,
    },
    EmitBasmalaIntro {
        surah: u16,
    },
    EmitError {
        message: String,
    },
}

impl From<MushafPlayerEffect> for FfiMushafPlayerEffect {
    fn from(e: MushafPlayerEffect) -> Self {
        match e {
            MushafPlayerEffect::FetchTimestamps {
                rewayat_id,
                surah,
                cdn_url,
            } => Self::FetchTimestamps {
                rewayat_id,
                surah,
                cdn_url,
            },
            MushafPlayerEffect::FetchTimingVoteSamples {
                rewayat_id,
                surahs,
                cdn_urls,
            } => Self::FetchTimingVoteSamples {
                rewayat_id,
                surahs,
                cdn_urls,
            },
            MushafPlayerEffect::LoadSurahAudio {
                url,
                surah,
                ayah,
                seek_ms,
                rate,
                reciter_name,
                reciter_id,
                auto_play,
            } => Self::LoadSurahAudio {
                url,
                surah,
                ayah,
                seek_ms,
                rate,
                reciter_name,
                reciter_id,
                auto_play,
            },
            MushafPlayerEffect::SeekToMs {
                position_ms,
                surah,
                ayah,
            } => Self::SeekToMs {
                position_ms,
                surah,
                ayah,
            },
            MushafPlayerEffect::SetRate { rate } => Self::SetRate { rate },
            MushafPlayerEffect::PausePlayer => Self::PausePlayer,
            MushafPlayerEffect::ResumePlayer => Self::ResumePlayer,
            MushafPlayerEffect::StopPlayer => Self::StopPlayer,
            MushafPlayerEffect::EmitState {
                playback_state,
                surah,
                ayah,
            } => Self::EmitState {
                playback_state,
                surah,
                ayah,
            },
            MushafPlayerEffect::EmitAyah {
                surah,
                ayah,
                verse_key,
            } => Self::EmitAyah {
                surah,
                ayah,
                verse_key,
            },
            MushafPlayerEffect::EmitBasmalaIntro { surah } => Self::EmitBasmalaIntro { surah },
            MushafPlayerEffect::EmitError { message } => Self::EmitError { message },
        }
    }
}

// ============================================================================
// 3. RN-Compatible Annotations, Dynamic Editions, Readings & Roots FFI Types
// ============================================================================

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRnBookmark {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub created_at: i64,
    pub rewayah_id: String,
}

impl From<RnBookmarkRecord> for FfiRnBookmark {
    fn from(r: RnBookmarkRecord) -> Self {
        Self {
            id: r.id,
            verse_key: r.verse_key,
            surah_number: r.surah_number,
            ayah_number: r.ayah_number,
            created_at: r.created_at,
            rewayah_id: r.rewayah_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRnHighlightEntry {
    pub verse_key: String,
    pub color: String,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRnNote {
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

impl From<RnNoteRecord> for FfiRnNote {
    fn from(r: RnNoteRecord) -> Self {
        Self {
            id: r.id,
            verse_key: r.verse_key,
            surah_number: r.surah_number,
            ayah_number: r.ayah_number,
            content: r.content,
            verse_keys: r.verse_keys,
            created_at: r.created_at,
            updated_at: r.updated_at,
            rewayah_id: r.rewayah_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRnEditionMeta {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub language: String,
    pub direction: String,
}

impl From<RnDownloadedEditionMeta> for FfiRnEditionMeta {
    fn from(m: RnDownloadedEditionMeta) -> Self {
        Self {
            identifier: m.identifier,
            name: m.name,
            english_name: m.english_name,
            language: m.language,
            direction: m.direction,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRnTranslationText {
    pub text: String,
    pub edition_name: String,
    pub is_rtl: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRnTafseerText {
    pub edition_id: String,
    pub edition_name: String,
    pub html: String,
    pub group_verse_key: Option<String>,
    pub from_ayah: Option<u16>,
    pub to_ayah: Option<u16>,
    pub is_rtl: bool,
}

impl From<RnDownloadedTafseerText> for FfiRnTafseerText {
    fn from(t: RnDownloadedTafseerText) -> Self {
        Self {
            edition_id: t.edition_id,
            edition_name: t.edition_name,
            html: t.html,
            group_verse_key: t.group_verse_key,
            from_ayah: t.from_ayah,
            to_ayah: t.to_ayah,
            is_rtl: t.is_rtl,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQuranRoot {
    pub id: u32,
    pub root: String,
    pub words: u32,
    pub ayahs: u32,
}

impl From<QuranRoot> for FfiQuranRoot {
    fn from(r: QuranRoot) -> Self {
        Self {
            id: r.id,
            root: r.root,
            words: r.words,
            ayahs: r.ayahs,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQuranRootLemma {
    pub id: u32,
    pub root_id: u32,
    pub lemma: Option<String>,
    pub words: u32,
    pub ayahs: u32,
    pub postings: String,
}

impl From<(QuranLemma, String)> for FfiQuranRootLemma {
    fn from((l, postings): (QuranLemma, String)) -> Self {
        Self {
            id: l.id,
            root_id: l.root_id,
            lemma: l.lemma,
            words: l.words,
            ayahs: l.ayahs,
            postings,
        }
    }
}

/// Lemma metadata belonging to a root returned by `search_root_by_id` / `search_root`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQuranLemma {
    pub id: u32,
    pub root_id: u32,
    pub lemma: Option<String>,
    pub words: u32,
    pub ayahs: u32,
}

impl From<QuranLemma> for FfiQuranLemma {
    fn from(l: QuranLemma) -> Self {
        Self {
            id: l.id,
            root_id: l.root_id,
            lemma: l.lemma,
            words: l.words,
            ayahs: l.ayahs,
        }
    }
}

/// Complete morphological root/lemma search result decoded directly from `quran-search-v1.db` postings.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiRootSearchHits {
    pub root: FfiQuranRoot,
    pub lemmas: Vec<FfiQuranLemma>,
    pub hits: Vec<SearchHit>,
}

impl From<RootSearchHits> for FfiRootSearchHits {
    fn from(r: RootSearchHits) -> Self {
        Self {
            root: r.root.into(),
            lemmas: r.lemmas.into_iter().map(Into::into).collect(),
            hits: r.hits,
        }
    }
}

/// Layer 0 `theme_zebra` entry for a single verse on a Mushaf page (`ThemeDataService.ts` 1:1).
///
/// `theme_index` is the 0-based sequential index of the thematic passage within its surah;
/// even `theme_index` (`is_even_theme == true`) paints `Color(textColor).alpha(0.12)`.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPageThemeZebraEntry {
    pub verse_key: VerseKey,
    pub theme_index: u32,
    pub is_even_theme: bool,
    pub theme: String,
    pub ayah_from: u16,
    pub ayah_to: u16,
}

/// Stateless pure-Rust Hafs Tajweed span analyzer for arbitrary Arabic verse/word snippets
/// (Settings preview, Word Study, WBW chips, Verse Actions preview — eliminates duplicated
/// Swift/Kotlin rule parsers and strictly never tags Hafs `U+06E5`/`U+06E6` as `.silah`).
#[uniffi::export]
pub fn analyze_text_tajweed_spans(text: String, dark_mode: bool) -> Vec<FfiTajweedSpan> {
    let cfg = TajweedConfig::for_theme(dark_mode);
    convert_tajweed_spans(analyze_text_tajweed(&text, &cfg))
}

/// Stateless pure-Rust Allah/Rabb divine-name span finder for arbitrary Arabic text.
#[uniffi::export]
pub fn find_text_allah_name_spans(text: String) -> Vec<FfiAllahNameSpan> {
    find_allah_name_spans(&text)
        .into_iter()
        .map(Into::into)
        .collect()
}

/// Stateless pure-Rust check for whether a single Arabic word contains an Allah/Rabb divine name.
#[uniffi::export]
pub fn is_divine_name_word(word: String) -> bool {
    word_contains_allah_name(&word)
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiReadingGroupKind {
    AsHafs,
    Differs,
    Omitted,
}

impl From<ReadingGroupKind> for FfiReadingGroupKind {
    fn from(k: ReadingGroupKind) -> Self {
        match k {
            ReadingGroupKind::AsHafs => Self::AsHafs,
            ReadingGroupKind::Differs => Self::Differs,
            ReadingGroupKind::Omitted => Self::Omitted,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReadingGroup {
    pub kind: FfiReadingGroupKind,
    pub text: String,
    pub members: Vec<RewayahId>,
}

impl From<ReadingGroup> for FfiReadingGroup {
    fn from(g: ReadingGroup) -> Self {
        Self {
            kind: g.kind.into(),
            text: g.text,
            members: g.members,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiMemberReadingOverride {
    pub rewayah: RewayahId,
    pub own_text: Option<String>,
    pub silah_indices: Vec<u16>,
    pub verse_end_override: Option<i32>,
    pub word_count_override: Option<u16>,
}

impl From<MemberReadingOverride> for FfiMemberReadingOverride {
    fn from(m: MemberReadingOverride) -> Self {
        Self {
            rewayah: m.rewayah,
            own_text: m.own_text,
            silah_indices: m.silah_indices,
            verse_end_override: m.verse_end_override,
            word_count_override: m.word_count_override,
        }
    }
}

/// The two Hafs word slots of a reading that covers both.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordIdSpan {
    pub first_word_id: u32,
    pub last_word_id: u32,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordReadingSlot {
    pub verse_key: VerseKey,
    pub position: u16,
    pub word_id: u32,
    pub texts: Vec<String>,
    pub groups: Vec<FfiReadingGroup>,
    pub member_overrides: Vec<FfiMemberReadingOverride>,
    pub unnumbered_basmala_members: Vec<RewayahId>,
    /// Set when the readings cover the next word too (`word_id` is its first slot) or the
    /// previous one (`word_id` is its last).
    #[uniffi(default = None)]
    pub merged_span: Option<FfiWordIdSpan>,
}

impl From<WordReadingSlot> for FfiWordReadingSlot {
    fn from(s: WordReadingSlot) -> Self {
        Self {
            verse_key: s.verse_key,
            position: s.position,
            word_id: s.word_id,
            texts: s.texts,
            groups: s.groups.into_iter().map(Into::into).collect(),
            member_overrides: s.member_overrides.into_iter().map(Into::into).collect(),
            unnumbered_basmala_members: s.unnumbered_basmala_members,
            merged_span: s
                .merged_span
                .map(|(first_word_id, last_word_id)| FfiWordIdSpan {
                    first_word_id,
                    last_word_id,
                }),
        }
    }
}

// ============================================================================
// 4. Study, Word Study ('words' / 'books'), Similar Verses & Shared Phrases
// ============================================================================

/// Shared phrase group returned for the `'phrases'` (`mutashabihat`) tab, separated cleanly
/// from `'similar'` (`matching-ayah`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSharedPhraseGroup {
    pub phrase_id: u32,
    pub source_verse_key: VerseKey,
    pub source_from: u16,
    pub source_to: u16,
    pub surahs_count: u16,
    pub ayahs_count: u16,
    pub total_occurrences: u16,
    pub matches: Vec<SimilarVerseMatch>,
}

impl From<SharedPhraseGroup> for FfiSharedPhraseGroup {
    fn from(g: SharedPhraseGroup) -> Self {
        Self {
            phrase_id: g.phrase_id,
            source_verse_key: g.source_verse_key,
            source_from: g.source_from,
            source_to: g.source_to,
            surahs_count: g.surahs_count,
            ayahs_count: g.ayahs_count,
            total_occurrences: g.total_occurrences,
            matches: g.matches,
        }
    }
}

/// Metadata for a classical I'rab commentary book (`irab-v2.db`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIrabBookInfo {
    pub id: u32,
    pub name_ar: String,
    pub author_ar: String,
}

impl From<IrabBook> for FfiIrabBookInfo {
    fn from(b: IrabBook) -> Self {
        Self {
            id: b.id,
            name_ar: b.name_ar,
            author_ar: b.author_ar,
        }
    }
}

/// Classical I'rab commentary passages grouped under one book for Word Study `'books'` tab.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiIrabBookPassages {
    pub book_id: u32,
    pub book_name_ar: String,
    pub author_ar: String,
    pub passages: Vec<IrabPassage>,
}

impl From<IrabBookPassages> for FfiIrabBookPassages {
    fn from(bp: IrabBookPassages) -> Self {
        Self {
            book_id: bp.book_id,
            book_name_ar: bp.book_name_ar,
            author_ar: bp.author_ar,
            passages: bp.passages,
        }
    }
}

/// Unified payload for the Word Study `'words'` tab (`useWordStudyData.ts` 1:1 parity):
/// combines WBW words (with 1-based word-only audio URLs), per-word I'rab morphology,
/// Gharib vocabulary glosses, Rasm orthographic notes, cross-rewayah word readings,
/// and full verse transliteration.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordStudyWordsTab {
    pub verse_key: VerseKey,
    pub wbw_words: Vec<WbwWord>,
    pub irab_words: Vec<IrabWord>,
    pub gharib_entries: Vec<GharibEntry>,
    pub rasm_notes: Vec<RasmNote>,
    pub rewayah_readings: Vec<FfiWordReadingSlot>,
    pub transliteration: String,
}

/// Unified payload for the Word Study `'books'` tab (`useWordStudyData.ts` 1:1 parity):
/// classical I'rab commentary books with deduplicated passages across the selected verses.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordStudyBooksTab {
    pub verse_keys: Vec<VerseKey>,
    pub books: Vec<FfiIrabBookPassages>,
}
