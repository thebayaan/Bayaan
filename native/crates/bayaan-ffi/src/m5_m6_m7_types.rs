//! UniFFI DTOs for Milestones 5, 6, and 7:
//! - **M5**: 3-way Surahs / 30 Juz sections / `buildSurahListItems`, Universal Search
//!   (Quran text/root outcomes + fuzzy Surahs + Reciters + keyboard-layout swap),
//!   localized System Playlists, and typed Search History / Recent Search Items.
//! - **M6**: Rich 12-shelf Home Feed (Hero cards, Situational picks, Continue Reading,
//!   Recent Activity, Pinned items, iPad shelf layout, `HomeCardOptionsSheet`),
//!   and Adhkar v9 (SHA-256 verification, 58 illustrations, 425-MP3 audit, Digital Khatt
//!   Quran passages, Arabic segment parser, Play-All queue & pure session reducer).
//! - **M7**: Strict flat Bookmarks, 5-color Highlights, Multi-Verse Notes, Atomic batch
//!   annotation writes, 7-category Collection counts, upload-isolated Loved recitations,
//!   Downloads grouping/queues/deletion/storage bar, and Uploads organize/cascade/orphan/
//!   iOS ShareExtension handoff.

use bayaan_content::{
    ActiveAdhkarSessionSummary, AdhkarArabicSegment, AdhkarAudioAudit, AdhkarIllustrationSet,
    AdhkarIllustrationTheme, AdhkarPeriodSpec, AdhkarPlayAllItem, AdhkarPlayAllQueue,
    AdhkarPlaybackMode, AdhkarPlaybackStatus, AdhkarQuranPassages, AdhkarQuranSpan,
    AdhkarSegmentKind, AdhkarSessionEvent, AdhkarSessionState, AdhkarTextRange,
    AdhkarTranslationSegment, AdhkarTranslationSegmentKind, AllSurahsHeroCard,
    AvailableRewayatChip, BayaanNowMode, BrowseAllHeroCard, BrowseRecitersFilter,
    CanonicalRewayahInfo, ContinueReadingHeroCard, ContinueReadingState, DownloadDeletePlan,
    DownloadDeleteReport, DownloadQueueItem, DownloadsListRow, HeroColorTheme, HomeCardAction,
    HomeCardActionId, HomeCardOptionsInput, HomeCardOptionsPlan, HomeCardVariant, HomeFeed,
    HomeFeedOptions, HomeHeroBundle, HomePinnedItem, HomePinnedKind, HomeRecentActivityItem,
    HomeRewayahCard, HomeRowConfigEntry, HomeShelf, HomeShelfAction, HomeShelfCardMetrics,
    HomeShelfKind, HomeShelfVariant, HomeSituationalContext, HomeSystemPlaylist, IpadShelfLayout,
    LastCompletedRecitation, LocalDayPart, PlayAllButtonState, QiraatTeacherInfo,
    RandomRecitationHeroCard, RandomRecitationPick, ReciterBrowseSortMode, ReciterDownloadsGroup,
    ResolvedAdhkarAudio, ResolvedRewayatTeacherStudent, SavedAdhkarHeroCard, SituationalPick,
    SituationalPickTarget, StorageBarSegments, StorageUsageBreakdown, SurahMeshPalette,
    SystemPlaylistSpec, estimate_playlist_duration_secs, system_playlist_arabic_meta,
};
use bayaan_db::{
    AnnotatedHighlight, AnnotationBatchBookmark, AnnotationBatchChanges, AnnotationBatchHighlight,
    CollectionCounts, DownloadedSurah, FieldPatch, FlatBookmark, MultiVerseNote,
    QuranSearchOutcome, QuranTextMatchKind, QuranTextSearchResult, RecentSearchItem,
    RecentSearchItemKind, ReciterRemapReport, SearchHistoryEntry, ShareExtensionHandoff,
    ShareExtensionHandoffRecord, ShareExtensionMediaFile, ShareExtensionPostImportAction,
    SurahAnnotationsBundle, UnifiedCatalogHit, UploadDeletionCascadeReport, UploadOrphanReport,
    UserUploadOrganizeUpdate,
};
use bayaan_models::{AdhkarTimeWindow, RevelationPlace, RewayahId, SearchHit};
use bayaan_quran::{BuiltSurahList, JuzHeaderSection, SurahListRow};

use crate::content_types::{
    FfiAdhkarSuperCategory, FfiBentoColumn, FfiCatalogReciter, FfiCatalogRewayahStream,
};
use crate::mushaf_native_ffi::{FfiQuranRoot, FfiRootSearchHits};
use crate::types::{FfiHomeShelfKind, FfiSituationalSurahPrompt};
use crate::user_v2_types::{
    FfiHighlightColor, FfiListeningHistoryEntry, FfiUploadRecordingType, FfiUserPlaylist,
    FfiUserUploadCategory, FfiUserUploadType,
};

fn clamp_u32(v: usize) -> u32 {
    v.min(u32::MAX as usize) as u32
}

// ════════════════════════════════════════════════════════════════════════════
// M5: Surahs, Juz Sections, Universal Search, Reciters & System Playlists
// ════════════════════════════════════════════════════════════════════════════

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiJuzHeaderSection {
    pub juz: u8,
    pub start_page: u16,
    pub label_en: String,
    pub label_ar: String,
    pub surah_ids: Vec<u16>,
}

impl From<JuzHeaderSection> for FfiJuzHeaderSection {
    fn from(s: JuzHeaderSection) -> Self {
        Self {
            juz: s.juz,
            start_page: s.start_page,
            label_en: s.label_en,
            label_ar: s.label_ar,
            surah_ids: s.surah_ids,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiSurahRowCell {
    pub surah_id: u16,
    pub juz_start: Option<u8>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSurahListRow {
    JuzHeader {
        juz: u8,
        start_page: u16,
        label_en: String,
        label_ar: String,
        key: String,
    },
    SurahRow {
        surah_ids: Vec<u16>,
        cells: Vec<FfiSurahRowCell>,
        has_juz_starts: bool,
        key: String,
    },
}

impl From<SurahListRow> for FfiSurahListRow {
    fn from(row: SurahListRow) -> Self {
        match row {
            SurahListRow::JuzHeader {
                juz,
                start_page,
                label_en,
                label_ar,
                key,
            } => Self::JuzHeader {
                juz,
                start_page,
                label_en,
                label_ar,
                key,
            },
            SurahListRow::SurahRow {
                surah_ids,
                juz_starts,
                key,
            } => {
                let has_juz_starts = juz_starts.is_some();
                let cells = surah_ids
                    .iter()
                    .enumerate()
                    .map(|(i, &surah_id)| FfiSurahRowCell {
                        surah_id,
                        juz_start: juz_starts
                            .as_ref()
                            .and_then(|v| v.get(i).copied().flatten()),
                    })
                    .collect();
                Self::SurahRow {
                    surah_ids,
                    cells,
                    has_juz_starts,
                    key,
                }
            }
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiBuiltSurahList {
    pub items: Vec<FfiSurahListRow>,
    pub sticky_indices: Vec<u32>,
}

impl From<BuiltSurahList> for FfiBuiltSurahList {
    fn from(b: BuiltSurahList) -> Self {
        Self {
            items: b.items.into_iter().map(Into::into).collect(),
            sticky_indices: b.sticky_indices.into_iter().map(clamp_u32).collect(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiQuranTextMatchKind {
    Phrase,
    AllWords,
}

impl From<QuranTextMatchKind> for FfiQuranTextMatchKind {
    fn from(k: QuranTextMatchKind) -> Self {
        match k {
            QuranTextMatchKind::Phrase => Self::Phrase,
            QuranTextMatchKind::AllWords => Self::AllWords,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiQuranTextSearchResult {
    pub kind: FfiQuranTextMatchKind,
    pub hits: Vec<SearchHit>,
    pub ayah_count: u32,
    pub occurrence_count: u32,
}

impl From<QuranTextSearchResult> for FfiQuranTextSearchResult {
    fn from(r: QuranTextSearchResult) -> Self {
        Self {
            kind: r.kind.into(),
            hits: r.hits,
            ayah_count: clamp_u32(r.ayah_count),
            occurrence_count: clamp_u32(r.occurrence_count),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiQuranSearchOutcome {
    None,
    Text {
        result: FfiQuranTextSearchResult,
        root_suggestions: Vec<FfiQuranRoot>,
    },
    Root {
        letters: String,
        candidates: Vec<FfiQuranRoot>,
        result: Option<FfiRootSearchHits>,
    },
}

impl From<QuranSearchOutcome> for FfiQuranSearchOutcome {
    fn from(o: QuranSearchOutcome) -> Self {
        match o {
            QuranSearchOutcome::None => Self::None,
            QuranSearchOutcome::Text {
                result,
                root_suggestions,
            } => Self::Text {
                result: result.into(),
                root_suggestions: root_suggestions.into_iter().map(Into::into).collect(),
            },
            QuranSearchOutcome::Root {
                letters,
                candidates,
                result,
            } => Self::Root {
                letters,
                candidates: candidates.into_iter().map(Into::into).collect(),
                result: result.map(Into::into),
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiCatalogSearchHitSurah {
    pub surah_id: u16,
    pub score: f64,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCatalogSearchHitReciter {
    pub reciter_id: String,
    pub score: f64,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiUnifiedCatalogHit {
    Surah { surah_id: u16, score: f64 },
    Reciter { reciter_id: String, score: f64 },
}

impl From<UnifiedCatalogHit> for FfiUnifiedCatalogHit {
    fn from(h: UnifiedCatalogHit) -> Self {
        match h {
            UnifiedCatalogHit::Surah { surah_id, score } => Self::Surah { surah_id, score },
            UnifiedCatalogHit::Reciter { reciter_id, score } => Self::Reciter { reciter_id, score },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiUniversalSearchResult {
    pub catalog_hits: Vec<FfiUnifiedCatalogHit>,
    pub quran_outcome: FfiQuranSearchOutcome,
    pub swapped_quran_query: Option<String>,
    pub is_quran_query: bool,
    /// The Quran text search could not run, so `quran_outcome` is `None` without having looked:
    /// show `reader:quranSearch.loadFailed` beside the catalog hits, not "No results found".
    #[uniffi(default = false)]
    pub quran_search_failed: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSystemPlaylistLocalizedMeta {
    pub id: String,
    pub title_en: String,
    pub subtitle_en: Option<String>,
    pub description_en: String,
    pub title_ar: String,
    pub subtitle_ar: Option<String>,
    pub description_ar: String,
    pub background_color: String,
    pub surah_ids: Vec<u16>,
    pub height_multiplier: u8,
    pub column: FfiBentoColumn,
    pub order: u8,
    pub estimated_duration_secs: u32,
}

impl From<&SystemPlaylistSpec> for FfiSystemPlaylistLocalizedMeta {
    fn from(s: &SystemPlaylistSpec) -> Self {
        let ar = system_playlist_arabic_meta(s.id);
        Self {
            id: s.id.to_owned(),
            title_en: s.title.to_owned(),
            subtitle_en: s.subtitle.map(str::to_owned),
            description_en: s.description.to_owned(),
            title_ar: ar.map_or_else(|| s.title.to_owned(), |m| m.title_ar.to_owned()),
            subtitle_ar: ar.and_then(|m| m.subtitle_ar.map(str::to_owned)),
            description_ar: ar
                .map_or_else(|| s.description.to_owned(), |m| m.description_ar.to_owned()),
            background_color: s.background_color.to_owned(),
            surah_ids: s.surah_ids.to_vec(),
            height_multiplier: s.height_multiplier,
            column: s.column.into(),
            order: s.order,
            estimated_duration_secs: estimate_playlist_duration_secs(s),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedPlaylistReciter {
    pub reciter: FfiCatalogReciter,
    pub rewayah: FfiCatalogRewayahStream,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSearchHistoryEntry {
    pub scope: String,
    pub query: String,
    pub payload_json: Option<String>,
    pub updated_at_ms: i64,
}

impl From<SearchHistoryEntry> for FfiSearchHistoryEntry {
    fn from(e: SearchHistoryEntry) -> Self {
        Self {
            scope: e.scope,
            query: e.query,
            payload_json: e.payload_json,
            updated_at_ms: e.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiRecentSearchItemKind {
    Surah,
    Reciter,
    Verse,
}

impl From<RecentSearchItemKind> for FfiRecentSearchItemKind {
    fn from(k: RecentSearchItemKind) -> Self {
        match k {
            RecentSearchItemKind::Surah => Self::Surah,
            RecentSearchItemKind::Reciter => Self::Reciter,
            RecentSearchItemKind::Verse => Self::Verse,
        }
    }
}

impl From<FfiRecentSearchItemKind> for RecentSearchItemKind {
    fn from(k: FfiRecentSearchItemKind) -> Self {
        match k {
            FfiRecentSearchItemKind::Surah => Self::Surah,
            FfiRecentSearchItemKind::Reciter => Self::Reciter,
            FfiRecentSearchItemKind::Verse => Self::Verse,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRecentSearchItem {
    pub kind: FfiRecentSearchItemKind,
    pub target_id: String,
    pub positions: Vec<u32>,
    pub display_label: Option<String>,
    pub payload_json: Option<String>,
    pub timestamp_ms: i64,
}

impl From<RecentSearchItem> for FfiRecentSearchItem {
    fn from(i: RecentSearchItem) -> Self {
        Self {
            kind: i.kind.into(),
            target_id: i.target_id,
            positions: i.positions,
            display_label: i.display_label,
            payload_json: i.payload_json,
            timestamp_ms: i.timestamp_ms,
        }
    }
}

impl From<FfiRecentSearchItem> for RecentSearchItem {
    fn from(i: FfiRecentSearchItem) -> Self {
        Self {
            kind: i.kind.into(),
            target_id: i.target_id,
            positions: i.positions,
            display_label: i.display_label,
            payload_json: i.payload_json,
            timestamp_ms: i.timestamp_ms,
        }
    }
}

// ════════════════════════════════════════════════════════════════════════════
// M6: Rich 12-Shelf Home Feed, Hero Cards, Situational Picks & Home Options
// ════════════════════════════════════════════════════════════════════════════

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHomeShelfVariant {
    Recent,
    Default,
    Circular,
    AdhkarHorizontal,
    Playlist,
    Featured,
    Rewayat,
}

impl From<HomeShelfVariant> for FfiHomeShelfVariant {
    fn from(v: HomeShelfVariant) -> Self {
        match v {
            HomeShelfVariant::Recent => Self::Recent,
            HomeShelfVariant::Default => Self::Default,
            HomeShelfVariant::Circular => Self::Circular,
            HomeShelfVariant::AdhkarHorizontal => Self::AdhkarHorizontal,
            HomeShelfVariant::Playlist => Self::Playlist,
            HomeShelfVariant::Featured => Self::Featured,
            HomeShelfVariant::Rewayat => Self::Rewayat,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeShelfCardMetrics {
    pub width_pt: u16,
    pub height_pt: Option<u16>,
    pub border_radius_pt: u16,
}

impl From<HomeShelfCardMetrics> for FfiHomeShelfCardMetrics {
    fn from(m: HomeShelfCardMetrics) -> Self {
        Self {
            width_pt: m.width_pt,
            height_pt: m.height_pt,
            border_radius_pt: m.border_radius_pt,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeShelfAction {
    pub label_i18n_key: String,
    pub label_en: String,
    pub route: Option<String>,
}

impl From<HomeShelfAction> for FfiHomeShelfAction {
    fn from(a: HomeShelfAction) -> Self {
        Self {
            label_i18n_key: a.label_i18n_key,
            label_en: a.label_en,
            route: a.route,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeRewayahCard {
    pub slug: String,
    pub display_name: String,
    pub canonical_name: String,
    pub teacher: String,
    pub student: String,
    pub mushaf_rewayah: Option<RewayahId>,
    pub reciter_count: u32,
}

impl From<HomeRewayahCard> for FfiHomeRewayahCard {
    fn from(c: HomeRewayahCard) -> Self {
        Self {
            slug: c.slug,
            display_name: c.display_name,
            canonical_name: c.canonical_name,
            teacher: c.teacher,
            student: c.student,
            mushaf_rewayah: c.mushaf_rewayah,
            reciter_count: c.reciter_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeSystemPlaylist {
    pub id: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub description: String,
    pub background_color: String,
    pub surah_ids: Vec<u16>,
}

impl From<HomeSystemPlaylist> for FfiHomeSystemPlaylist {
    fn from(p: HomeSystemPlaylist) -> Self {
        Self {
            id: p.id,
            title: p.title,
            subtitle: p.subtitle,
            description: p.description,
            background_color: p.background_color,
            surah_ids: p.surah_ids,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiIpadShelfLayout {
    pub num_columns: u32,
    pub card_width: f64,
    pub avatar_width: f64,
    pub leading_padding: f64,
    pub gap: f64,
}

impl From<IpadShelfLayout> for FfiIpadShelfLayout {
    fn from(l: IpadShelfLayout) -> Self {
        Self {
            num_columns: l.num_columns,
            card_width: l.card_width,
            avatar_width: l.avatar_width,
            leading_padding: l.leading_padding,
            gap: l.gap,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHeroColorTheme {
    pub key: String,
    pub bg_start: String,
    pub bg_end: String,
    pub bg_light_start: String,
    pub bg_light_end: String,
    pub accent: String,
    pub accent_light: String,
    pub accent_dim: String,
    pub accent_dark: String,
}

impl From<HeroColorTheme> for FfiHeroColorTheme {
    fn from(t: HeroColorTheme) -> Self {
        let [bg_start, bg_end] = t.bg;
        let [bg_light_start, bg_light_end] = t.bg_light;
        Self {
            key: t.key,
            bg_start,
            bg_end,
            bg_light_start,
            bg_light_end,
            accent: t.accent,
            accent_light: t.accent_light,
            accent_dim: t.accent_dim,
            accent_dark: t.accent_dark,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSurahMeshPalette {
    pub index: u8,
    pub name: String,
    pub colors: Vec<String>,
}

impl From<SurahMeshPalette> for FfiSurahMeshPalette {
    fn from(p: SurahMeshPalette) -> Self {
        Self {
            index: p.index,
            name: p.name,
            colors: p.colors.into_iter().collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiBrowseAllHeroCard {
    pub route: String,
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub variant_index: u32,
    pub title_i18n_key: String,
    pub title_en: String,
    pub label_i18n_key: String,
    pub label_en: String,
    pub theme: FfiHeroColorTheme,
    pub animated_column_count: u8,
}

impl From<BrowseAllHeroCard> for FfiBrowseAllHeroCard {
    fn from(c: BrowseAllHeroCard) -> Self {
        Self {
            route: c.route,
            height_pt: c.height_pt,
            border_radius_pt: c.border_radius_pt,
            variant_index: clamp_u32(c.variant_index),
            title_i18n_key: c.title_i18n_key,
            title_en: c.title_en,
            label_i18n_key: c.label_i18n_key,
            label_en: c.label_en,
            theme: c.theme.into(),
            animated_column_count: c.animated_column_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRandomRecitationHeroCard {
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub padding_pt: u16,
    pub background_design: String,
    pub dark_base_hex: String,
    pub light_base_hex: String,
    pub variant_index: u32,
    pub label_en: String,
    pub subtitle_en: String,
    pub picks_count: u32,
}

impl From<RandomRecitationHeroCard> for FfiRandomRecitationHeroCard {
    fn from(c: RandomRecitationHeroCard) -> Self {
        Self {
            height_pt: c.height_pt,
            border_radius_pt: c.border_radius_pt,
            padding_pt: c.padding_pt,
            background_design: c.background_design,
            dark_base_hex: c.dark_base_hex,
            light_base_hex: c.light_base_hex,
            variant_index: clamp_u32(c.variant_index),
            label_en: c.label_en,
            subtitle_en: c.subtitle_en,
            picks_count: clamp_u32(c.picks_count),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAllSurahsHeroCard {
    pub route: String,
    pub border_radius_pt: u16,
    pub padding_pt: u16,
    pub default_seed_id: u32,
    pub title_i18n_key: String,
    pub title_en: String,
    pub subtitle_i18n_key: String,
    pub subtitle_en: String,
    pub gradient_colors: Vec<String>,
}

impl From<AllSurahsHeroCard> for FfiAllSurahsHeroCard {
    fn from(c: AllSurahsHeroCard) -> Self {
        Self {
            route: c.route,
            border_radius_pt: c.border_radius_pt,
            padding_pt: c.padding_pt,
            default_seed_id: c.default_seed_id,
            title_i18n_key: c.title_i18n_key,
            title_en: c.title_en,
            subtitle_i18n_key: c.subtitle_i18n_key,
            subtitle_en: c.subtitle_en,
            gradient_colors: c.gradient_colors,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiContinueReadingHeroCard {
    pub is_continue_reading: bool,
    pub header_label: String,
    pub surah_id: u16,
    pub surah_name: String,
    pub surah_name_arabic: String,
    pub translated_name_english: String,
    pub verses_count: u16,
    pub revelation_place: RevelationPlace,
    pub resume_page: Option<u16>,
    pub route: String,
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub theme: FfiHeroColorTheme,
    pub mesh_palette: FfiSurahMeshPalette,
}

impl From<ContinueReadingHeroCard> for FfiContinueReadingHeroCard {
    fn from(c: ContinueReadingHeroCard) -> Self {
        Self {
            is_continue_reading: c.is_continue_reading,
            header_label: c.header_label,
            surah_id: c.surah_id,
            surah_name: c.surah_name,
            surah_name_arabic: c.surah_name_arabic,
            translated_name_english: c.translated_name_english,
            verses_count: c.verses_count,
            revelation_place: c.revelation_place,
            resume_page: c.resume_page,
            route: c.route,
            height_pt: c.height_pt,
            border_radius_pt: c.border_radius_pt,
            theme: c.theme.into(),
            mesh_palette: c.mesh_palette.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSavedAdhkarHeroCard {
    pub saved_count: u32,
    pub title_en: String,
    pub subtitle_en: String,
    pub route: String,
    pub height_pt: u16,
    pub border_radius_pt: u16,
    pub theme: FfiHeroColorTheme,
}

impl From<SavedAdhkarHeroCard> for FfiSavedAdhkarHeroCard {
    fn from(c: SavedAdhkarHeroCard) -> Self {
        Self {
            saved_count: c.saved_count,
            title_en: c.title_en,
            subtitle_en: c.subtitle_en,
            route: c.route,
            height_pt: c.height_pt,
            border_radius_pt: c.border_radius_pt,
            theme: c.theme.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeHeroBundle {
    pub session_seed: i64,
    pub shared_theme: FfiHeroColorTheme,
    pub browse_all_hero: FfiBrowseAllHeroCard,
    pub random_recitation_hero: FfiRandomRecitationHeroCard,
    pub all_surahs_hero: FfiAllSurahsHeroCard,
    pub continue_reading_hero: FfiContinueReadingHeroCard,
    pub saved_adhkar_hero: Option<FfiSavedAdhkarHeroCard>,
}

impl From<HomeHeroBundle> for FfiHomeHeroBundle {
    fn from(b: HomeHeroBundle) -> Self {
        Self {
            session_seed: b.session_seed,
            shared_theme: b.shared_theme.into(),
            browse_all_hero: b.browse_all_hero.into(),
            random_recitation_hero: b.random_recitation_hero.into(),
            all_surahs_hero: b.all_surahs_hero.into(),
            continue_reading_hero: b.continue_reading_hero.into(),
            saved_adhkar_hero: b.saved_adhkar_hero.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRandomRecitationPick {
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: String,
    pub surah_id: u16,
}

impl From<RandomRecitationPick> for FfiRandomRecitationPick {
    fn from(p: RandomRecitationPick) -> Self {
        Self {
            reciter_id: p.reciter_id,
            reciter_name: p.reciter_name,
            rewayat_id: p.rewayat_id,
            surah_id: p.surah_id,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiLocalDayPart {
    Morning,
    Afternoon,
    Evening,
    Night,
}

impl From<LocalDayPart> for FfiLocalDayPart {
    fn from(p: LocalDayPart) -> Self {
        match p {
            LocalDayPart::Morning => Self::Morning,
            LocalDayPart::Afternoon => Self::Afternoon,
            LocalDayPart::Evening => Self::Evening,
            LocalDayPart::Night => Self::Night,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiBayaanNowMode {
    Listening,
    MorningAdhkar,
    EveningAdhkar,
    Bedtime,
}

impl From<BayaanNowMode> for FfiBayaanNowMode {
    fn from(m: BayaanNowMode) -> Self {
        match m {
            BayaanNowMode::Listening => Self::Listening,
            BayaanNowMode::MorningAdhkar => Self::MorningAdhkar,
            BayaanNowMode::EveningAdhkar => Self::EveningAdhkar,
            BayaanNowMode::Bedtime => Self::Bedtime,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSituationalPickTarget {
    Surah {
        surah_id: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
    },
    SystemPlaylist {
        playlist_id: String,
        surah_ids: Vec<u16>,
        color: String,
    },
}

impl From<SituationalPickTarget> for FfiSituationalPickTarget {
    fn from(t: SituationalPickTarget) -> Self {
        match t {
            SituationalPickTarget::Surah {
                surah_id,
                reciter_id,
                rewayat_id,
            } => Self::Surah {
                surah_id,
                reciter_id,
                rewayat_id,
            },
            SituationalPickTarget::SystemPlaylist {
                playlist_id,
                surah_ids,
                color,
            } => Self::SystemPlaylist {
                playlist_id,
                surah_ids,
                color,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSituationalPick {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub priority: u8,
    pub target: FfiSituationalPickTarget,
}

impl From<SituationalPick> for FfiSituationalPick {
    fn from(p: SituationalPick) -> Self {
        Self {
            id: p.id,
            title: p.title,
            subtitle: p.subtitle,
            priority: p.priority,
            target: p.target.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHomeSituationalContext {
    pub day_part: FfiLocalDayPart,
    pub is_friday_kahf_window: bool,
    pub is_bedtime_mulk_window: bool,
    pub surah_of_the_day: u16,
    pub situational_surah: Option<FfiSituationalSurahPrompt>,
    pub adhkar_clock_window: AdhkarTimeWindow,
    pub adhkar_widget_period: AdhkarTimeWindow,
    pub situational_adhkar_super_id: Option<String>,
    pub bayaan_now_mode: FfiBayaanNowMode,
    pub bayaan_now_relevance: f64,
    pub situational_picks: Vec<FfiSituationalPick>,
    pub situational_adhkar_order: Vec<String>,
    pub situational_playlist_order: Vec<FfiHomeSystemPlaylist>,
    pub situational_reciters: Vec<FfiCatalogReciter>,
}

impl From<HomeSituationalContext> for FfiHomeSituationalContext {
    fn from(c: HomeSituationalContext) -> Self {
        Self {
            day_part: c.day_part.into(),
            is_friday_kahf_window: c.is_friday_kahf_window,
            is_bedtime_mulk_window: c.is_bedtime_mulk_window,
            surah_of_the_day: c.surah_of_the_day,
            situational_surah: c.situational_surah.map(|s| FfiSituationalSurahPrompt {
                surah: s.surah,
                reason_key: s.reason_key,
            }),
            adhkar_clock_window: c.adhkar_clock_window,
            adhkar_widget_period: c.adhkar_widget_period,
            situational_adhkar_super_id: c.situational_adhkar_super_id,
            bayaan_now_mode: c.bayaan_now_mode.into(),
            bayaan_now_relevance: c.bayaan_now_relevance,
            situational_picks: c.situational_picks.into_iter().map(Into::into).collect(),
            situational_adhkar_order: c.situational_adhkar_order,
            situational_playlist_order: c
                .situational_playlist_order
                .into_iter()
                .map(Into::into)
                .collect(),
            situational_reciters: c.situational_reciters.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiContinueReadingState {
    pub surah_id: u16,
    pub surah_name: String,
    pub surah_name_arabic: String,
    pub ayah: Option<u16>,
    pub page: u16,
    pub juz: u8,
    pub updated_at_ms: i64,
}

impl From<ContinueReadingState> for FfiContinueReadingState {
    fn from(s: ContinueReadingState) -> Self {
        Self {
            surah_id: s.surah_id,
            surah_name: s.surah_name,
            surah_name_arabic: s.surah_name_arabic,
            ayah: s.ayah,
            page: s.page,
            juz: s.juz,
            updated_at_ms: s.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiActiveAdhkarSessionSummary {
    pub list_id: String,
    pub list_title: String,
    pub dhikr_id: String,
    pub current_index: u32,
    pub total_items: u32,
    pub is_playing: bool,
}

impl From<FfiActiveAdhkarSessionSummary> for ActiveAdhkarSessionSummary {
    fn from(s: FfiActiveAdhkarSessionSummary) -> Self {
        Self {
            list_id: s.list_id,
            list_title: s.list_title,
            dhikr_id: s.dhikr_id,
            current_index: s.current_index as usize,
            total_items: s.total_items as usize,
            is_playing: s.is_playing,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHomeRecentActivityItem {
    pub entry: FfiListeningHistoryEntry,
    pub remaining_label: String,
    pub progress_fraction: f64,
}

impl From<HomeRecentActivityItem> for FfiHomeRecentActivityItem {
    fn from(i: HomeRecentActivityItem) -> Self {
        Self {
            entry: i.entry.into(),
            remaining_label: i.remaining_label,
            progress_fraction: i.progress_fraction,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHomePinnedKind {
    ActiveAdhkarSession,
    ReadingBookmark,
    SavedAdhkarCollection,
    Custom,
}

impl From<HomePinnedKind> for FfiHomePinnedKind {
    fn from(k: HomePinnedKind) -> Self {
        match k {
            HomePinnedKind::ActiveAdhkarSession => Self::ActiveAdhkarSession,
            HomePinnedKind::ReadingBookmark => Self::ReadingBookmark,
            HomePinnedKind::SavedAdhkarCollection => Self::SavedAdhkarCollection,
            HomePinnedKind::Custom => Self::Custom,
        }
    }
}

impl From<FfiHomePinnedKind> for HomePinnedKind {
    fn from(k: FfiHomePinnedKind) -> Self {
        match k {
            FfiHomePinnedKind::ActiveAdhkarSession => Self::ActiveAdhkarSession,
            FfiHomePinnedKind::ReadingBookmark => Self::ReadingBookmark,
            FfiHomePinnedKind::SavedAdhkarCollection => Self::SavedAdhkarCollection,
            FfiHomePinnedKind::Custom => Self::Custom,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomePinnedItem {
    pub id: String,
    pub kind: FfiHomePinnedKind,
    pub title: String,
    pub subtitle: Option<String>,
    pub route: String,
}

impl From<HomePinnedItem> for FfiHomePinnedItem {
    fn from(p: HomePinnedItem) -> Self {
        Self {
            id: p.id,
            kind: p.kind.into(),
            title: p.title,
            subtitle: p.subtitle,
            route: p.route,
        }
    }
}

impl From<FfiHomePinnedItem> for HomePinnedItem {
    fn from(p: FfiHomePinnedItem) -> Self {
        Self {
            id: p.id,
            kind: p.kind.into(),
            title: p.title,
            subtitle: p.subtitle,
            route: p.route,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLastCompletedRecitation {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_id: u16,
    pub available_surah_ids: Vec<u16>,
}

impl From<FfiLastCompletedRecitation> for LastCompletedRecitation {
    fn from(l: FfiLastCompletedRecitation) -> Self {
        Self {
            reciter_id: l.reciter_id,
            rewayat_id: l.rewayat_id,
            surah_id: l.surah_id,
            available_surah_ids: l.available_surah_ids,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeRowConfigEntry {
    pub kind: FfiHomeShelfKind,
    pub enabled: bool,
}

impl From<FfiHomeRowConfigEntry> for HomeRowConfigEntry {
    fn from(e: FfiHomeRowConfigEntry) -> Self {
        Self {
            kind: e.kind.into(),
            enabled: e.enabled,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHomeFeedOptions {
    pub session_seed: i64,
    pub reciters_view_open_count: u32,
    pub timestamps_registry_loaded: bool,
    pub active_adhkar_session: Option<FfiActiveAdhkarSessionSummary>,
    pub is_audio_playing: bool,
    pub row_config: Option<Vec<FfiHomeRowConfigEntry>>,
    pub last_completed_recitation: Option<FfiLastCompletedRecitation>,
    pub custom_pinned_items: Vec<FfiHomePinnedItem>,
    pub recent_limit: u32,
}

impl From<FfiHomeFeedOptions> for HomeFeedOptions {
    fn from(o: FfiHomeFeedOptions) -> Self {
        Self {
            session_seed: o.session_seed,
            reciters_view_open_count: o.reciters_view_open_count,
            timestamps_registry_loaded: o.timestamps_registry_loaded,
            active_adhkar_session: o.active_adhkar_session.map(Into::into),
            is_audio_playing: o.is_audio_playing,
            row_config: o
                .row_config
                .map(|rows| rows.into_iter().map(Into::into).collect()),
            reading_progress_override: None,
            last_completed_recitation: o.last_completed_recitation.map(Into::into),
            custom_pinned_items: o.custom_pinned_items.into_iter().map(Into::into).collect(),
            recent_limit: o.recent_limit,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeRichShelf {
    pub order: u8,
    pub id: String,
    pub kind: FfiHomeShelfKind,
    pub title_i18n_key: String,
    pub title_en: String,
    pub variant: FfiHomeShelfVariant,
    pub enabled: bool,
    pub is_visible: bool,
    pub header_action: Option<FfiHomeShelfAction>,
    pub card_metrics_phone: FfiHomeShelfCardMetrics,
    pub show_adhkar_session_tile: bool,
    pub reciters: Vec<FfiCatalogReciter>,
    pub user_playlists: Vec<FfiUserPlaylist>,
    pub adhkar_categories: Vec<FfiAdhkarSuperCategory>,
    pub rewayat: Vec<FfiHomeRewayahCard>,
    pub listening_history: Vec<FfiListeningHistoryEntry>,
}

impl From<HomeShelf> for FfiHomeRichShelf {
    fn from(s: HomeShelf) -> Self {
        Self {
            order: s.order,
            id: s.id,
            kind: s.kind.into(),
            title_i18n_key: s.title_i18n_key,
            title_en: s.title_en,
            variant: s.variant.into(),
            enabled: s.enabled,
            is_visible: s.is_visible,
            header_action: s.header_action.map(Into::into),
            card_metrics_phone: s.card_metrics_phone.into(),
            show_adhkar_session_tile: s.show_adhkar_session_tile,
            reciters: s.reciters.into_iter().map(Into::into).collect(),
            user_playlists: s.user_playlists.into_iter().map(Into::into).collect(),
            adhkar_categories: s.adhkar_categories.into_iter().map(Into::into).collect(),
            rewayat: s.rewayat.into_iter().map(Into::into).collect(),
            listening_history: s.listening_history.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiHomeRichFeed {
    pub local_ymd: String,
    pub generated_at_ms: i64,
    pub session_seed: i64,
    pub hero_cards: FfiHomeHeroBundle,
    pub situational: FfiHomeSituationalContext,
    pub continue_reading: Option<FfiContinueReadingState>,
    pub recent_activity: Vec<FfiHomeRecentActivityItem>,
    pub pinned_items: Vec<FfiHomePinnedItem>,
    pub shelves: Vec<FfiHomeRichShelf>,
}

impl From<HomeFeed> for FfiHomeRichFeed {
    fn from(f: HomeFeed) -> Self {
        Self {
            local_ymd: f.local_ymd,
            generated_at_ms: f.generated_at_ms,
            session_seed: f.session_seed,
            hero_cards: f.hero_cards.into(),
            situational: f.situational.into(),
            continue_reading: f.continue_reading.map(Into::into),
            recent_activity: f.recent_activity.into_iter().map(Into::into).collect(),
            pinned_items: f.pinned_items.into_iter().map(Into::into).collect(),
            shelves: f.shelves.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHomeCardVariant {
    Recent,
    Reciter,
}

impl From<FfiHomeCardVariant> for HomeCardVariant {
    fn from(v: FfiHomeCardVariant) -> Self {
        match v {
            FfiHomeCardVariant::Recent => Self::Recent,
            FfiHomeCardVariant::Reciter => Self::Reciter,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiHomeCardActionId {
    Continue,
    Queue,
    Reciter,
    Favorite,
    Love,
    Collection,
    Share,
    Remove,
}

impl From<HomeCardActionId> for FfiHomeCardActionId {
    fn from(a: HomeCardActionId) -> Self {
        match a {
            HomeCardActionId::Continue => Self::Continue,
            HomeCardActionId::Queue => Self::Queue,
            HomeCardActionId::Reciter => Self::Reciter,
            HomeCardActionId::Favorite => Self::Favorite,
            HomeCardActionId::Love => Self::Love,
            HomeCardActionId::Collection => Self::Collection,
            HomeCardActionId::Share => Self::Share,
            HomeCardActionId::Remove => Self::Remove,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeCardOptionsInput {
    pub reciter_id: String,
    pub reciter_name: String,
    pub surah_id: Option<u16>,
    pub surah_name: Option<String>,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub upload_resolved: bool,
    pub upload_reciter_id: Option<String>,
    pub upload_surah_id: Option<u16>,
    pub is_favorite_reciter: bool,
    pub is_loved: bool,
    pub variant: FfiHomeCardVariant,
}

impl From<FfiHomeCardOptionsInput> for HomeCardOptionsInput {
    fn from(i: FfiHomeCardOptionsInput) -> Self {
        Self {
            reciter_id: i.reciter_id,
            reciter_name: i.reciter_name,
            surah_id: i.surah_id,
            surah_name: i.surah_name,
            rewayat_id: i.rewayat_id,
            user_recitation_id: i.user_recitation_id,
            upload_resolved: i.upload_resolved,
            upload_reciter_id: i.upload_reciter_id,
            upload_surah_id: i.upload_surah_id,
            is_favorite_reciter: i.is_favorite_reciter,
            is_loved: i.is_loved,
            variant: i.variant.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeCardAction {
    pub id: FfiHomeCardActionId,
    pub label_en: String,
    pub sf_symbol: String,
    pub destructive: bool,
}

impl From<HomeCardAction> for FfiHomeCardAction {
    fn from(a: HomeCardAction) -> Self {
        Self {
            id: a.id.into(),
            label_en: a.label_en,
            sf_symbol: a.sf_symbol,
            destructive: a.destructive,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiHomeCardOptionsPlan {
    pub title: String,
    pub subtitle: Option<String>,
    pub is_upload: bool,
    pub can_add_to_queue: bool,
    pub can_use_reciter: bool,
    pub can_use_recitation: bool,
    pub can_share: bool,
    pub actions: Vec<FfiHomeCardAction>,
}

impl From<HomeCardOptionsPlan> for FfiHomeCardOptionsPlan {
    fn from(p: HomeCardOptionsPlan) -> Self {
        Self {
            title: p.title,
            subtitle: p.subtitle,
            is_upload: p.is_upload,
            can_add_to_queue: p.can_add_to_queue,
            can_use_reciter: p.can_use_reciter,
            can_use_recitation: p.can_use_recitation,
            can_share: p.can_share,
            actions: p.actions.into_iter().map(Into::into).collect(),
        }
    }
}

// ════════════════════════════════════════════════════════════════════════════
// M6: Adhkar v9 Audio, Illustrations, Quran Passages & Play-All Session Reducer
// ════════════════════════════════════════════════════════════════════════════

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedAdhkarAudio {
    pub dhikr_id: String,
    pub super_category_id: Option<String>,
    pub audio_file: Option<String>,
    pub default_audio_file: Option<String>,
    pub remote_url: Option<String>,
    pub is_override: bool,
    pub is_bundled: bool,
    pub is_evening_file: bool,
}

impl From<ResolvedAdhkarAudio> for FfiResolvedAdhkarAudio {
    fn from(a: ResolvedAdhkarAudio) -> Self {
        Self {
            dhikr_id: a.dhikr_id,
            super_category_id: a.super_category_id,
            audio_file: a.audio_file,
            default_audio_file: a.default_audio_file,
            remote_url: a.remote_url,
            is_override: a.is_override,
            is_bundled: a.is_bundled,
            is_evening_file: a.is_evening_file,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarAudioAudit {
    pub total_bundled_mp3s: u32,
    pub regular_mp3s: u32,
    pub evening_mp3s: u32,
    pub active_evening_overrides: u32,
    pub evening_variant_row_mp3s: u32,
    pub referenced_unique_mp3s: u32,
    pub dhikr_with_missing_audio_file: Vec<String>,
    pub unbundled_referenced_files: Vec<String>,
    pub unreferenced_bundled_files: Vec<String>,
}

impl From<AdhkarAudioAudit> for FfiAdhkarAudioAudit {
    fn from(a: AdhkarAudioAudit) -> Self {
        Self {
            total_bundled_mp3s: clamp_u32(a.total_bundled_mp3s),
            regular_mp3s: clamp_u32(a.regular_mp3s),
            evening_mp3s: clamp_u32(a.evening_mp3s),
            active_evening_overrides: clamp_u32(a.active_evening_overrides),
            evening_variant_row_mp3s: clamp_u32(a.evening_variant_row_mp3s),
            referenced_unique_mp3s: clamp_u32(a.referenced_unique_mp3s),
            dhikr_with_missing_audio_file: a.dhikr_with_missing_audio_file,
            unbundled_referenced_files: a.unbundled_referenced_files,
            unreferenced_bundled_files: a.unreferenced_bundled_files,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarIllustrationTheme {
    Dark,
    Light,
}

impl From<FfiAdhkarIllustrationTheme> for AdhkarIllustrationTheme {
    fn from(t: FfiAdhkarIllustrationTheme) -> Self {
        match t {
            FfiAdhkarIllustrationTheme::Dark => Self::Dark,
            FfiAdhkarIllustrationTheme::Light => Self::Light,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarIllustrationSet {
    pub super_category_id: String,
    pub dark_key: String,
    pub light_key: String,
    pub dark_asset_path: String,
    pub light_asset_path: String,
}

impl From<AdhkarIllustrationSet> for FfiAdhkarIllustrationSet {
    fn from(s: AdhkarIllustrationSet) -> Self {
        Self {
            super_category_id: s.super_category_id,
            dark_key: s.dark_key,
            light_key: s.light_key,
            dark_asset_path: s.dark_asset_path,
            light_asset_path: s.light_asset_path,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarPeriodSpec {
    pub period: AdhkarTimeWindow,
    pub super_category_id: String,
    pub title: String,
    pub arabic_title: String,
    pub featured_dhikr_ids: Vec<String>,
}

impl From<AdhkarPeriodSpec> for FfiAdhkarPeriodSpec {
    fn from(s: AdhkarPeriodSpec) -> Self {
        Self {
            period: s.period,
            super_category_id: s.super_category_id,
            title: s.title,
            arabic_title: s.arabic_title,
            featured_dhikr_ids: s.featured_dhikr_ids,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarSegmentKind {
    Dhikr,
    Narration,
    Addition,
}

impl From<AdhkarSegmentKind> for FfiAdhkarSegmentKind {
    fn from(k: AdhkarSegmentKind) -> Self {
        match k {
            AdhkarSegmentKind::Dhikr => Self::Dhikr,
            AdhkarSegmentKind::Narration => Self::Narration,
            AdhkarSegmentKind::Addition => Self::Addition,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarArabicSegment {
    pub kind: FfiAdhkarSegmentKind,
    pub text: String,
    pub quran_index: Option<u32>,
}

impl From<AdhkarArabicSegment> for FfiAdhkarArabicSegment {
    fn from(s: AdhkarArabicSegment) -> Self {
        Self {
            kind: s.kind.into(),
            text: s.text,
            quran_index: s.quran_index.map(clamp_u32),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Record)]
pub struct FfiAdhkarTextRange {
    pub start: u32,
    pub end: u32,
}

impl From<AdhkarTextRange> for FfiAdhkarTextRange {
    fn from(r: AdhkarTextRange) -> Self {
        Self {
            start: clamp_u32(r.start),
            end: clamp_u32(r.end),
        }
    }
}

impl From<FfiAdhkarTextRange> for AdhkarTextRange {
    fn from(r: FfiAdhkarTextRange) -> Self {
        Self {
            start: r.start as usize,
            end: r.end as usize,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Record)]
pub struct FfiAdhkarQuranSpan {
    pub surah: u16,
    pub ayah_from: u16,
    pub ayah_to: u16,
    pub word_from: Option<u16>,
    pub word_to: Option<u16>,
}

impl From<AdhkarQuranSpan> for FfiAdhkarQuranSpan {
    fn from(s: AdhkarQuranSpan) -> Self {
        Self {
            surah: s.surah,
            ayah_from: s.ayah_from,
            ayah_to: s.ayah_to,
            word_from: s.word_from,
            word_to: s.word_to,
        }
    }
}

impl From<FfiAdhkarQuranSpan> for AdhkarQuranSpan {
    fn from(s: FfiAdhkarQuranSpan) -> Self {
        Self {
            surah: s.surah,
            ayah_from: s.ayah_from,
            ayah_to: s.ayah_to,
            word_from: s.word_from,
            word_to: s.word_to,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarQuranPassages {
    pub dhikr_id: String,
    pub ranges: Vec<FfiAdhkarTextRange>,
    pub spans: Vec<FfiAdhkarQuranSpan>,
}

impl From<AdhkarQuranPassages> for FfiAdhkarQuranPassages {
    fn from(p: AdhkarQuranPassages) -> Self {
        Self {
            dhikr_id: p.dhikr_id,
            ranges: p.ranges.into_iter().map(Into::into).collect(),
            spans: p.spans.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarPlayAllItem {
    pub index: u32,
    pub dhikr_id: String,
    pub category_id: String,
    pub audio_file: Option<String>,
    pub remote_url: Option<String>,
    pub playable: bool,
    pub repeat_count: u16,
    pub preview: String,
}

impl From<AdhkarPlayAllItem> for FfiAdhkarPlayAllItem {
    fn from(i: AdhkarPlayAllItem) -> Self {
        Self {
            index: clamp_u32(i.index),
            dhikr_id: i.dhikr_id,
            category_id: i.category_id,
            audio_file: i.audio_file,
            remote_url: i.remote_url,
            playable: i.playable,
            repeat_count: i.repeat_count,
            preview: i.preview,
        }
    }
}

impl From<FfiAdhkarPlayAllItem> for AdhkarPlayAllItem {
    fn from(i: FfiAdhkarPlayAllItem) -> Self {
        Self {
            index: i.index as usize,
            dhikr_id: i.dhikr_id,
            category_id: i.category_id,
            audio_file: i.audio_file,
            remote_url: i.remote_url,
            playable: i.playable,
            repeat_count: i.repeat_count,
            preview: i.preview,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarPlayAllQueue {
    pub list_id: String,
    pub list_title: String,
    pub list_arabic_title: Option<String>,
    pub items: Vec<FfiAdhkarPlayAllItem>,
    pub playable_count: u32,
    pub first_playable_index: Option<u32>,
}

impl From<AdhkarPlayAllQueue> for FfiAdhkarPlayAllQueue {
    fn from(q: AdhkarPlayAllQueue) -> Self {
        Self {
            list_id: q.list_id,
            list_title: q.list_title,
            list_arabic_title: q.list_arabic_title,
            items: q.items.into_iter().map(Into::into).collect(),
            playable_count: clamp_u32(q.playable_count),
            first_playable_index: q.first_playable_index.map(clamp_u32),
        }
    }
}

impl From<FfiAdhkarPlayAllQueue> for AdhkarPlayAllQueue {
    fn from(q: FfiAdhkarPlayAllQueue) -> Self {
        Self {
            list_id: q.list_id,
            list_title: q.list_title,
            list_arabic_title: q.list_arabic_title,
            items: q.items.into_iter().map(Into::into).collect(),
            playable_count: q.playable_count as usize,
            first_playable_index: q.first_playable_index.map(|i| i as usize),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarPlaybackMode {
    Single,
    All,
}

impl From<AdhkarPlaybackMode> for FfiAdhkarPlaybackMode {
    fn from(m: AdhkarPlaybackMode) -> Self {
        match m {
            AdhkarPlaybackMode::Single => Self::Single,
            AdhkarPlaybackMode::All => Self::All,
        }
    }
}

impl From<FfiAdhkarPlaybackMode> for AdhkarPlaybackMode {
    fn from(m: FfiAdhkarPlaybackMode) -> Self {
        match m {
            FfiAdhkarPlaybackMode::Single => Self::Single,
            FfiAdhkarPlaybackMode::All => Self::All,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarPlaybackStatus {
    Loading,
    Playing,
    Paused,
}

impl From<AdhkarPlaybackStatus> for FfiAdhkarPlaybackStatus {
    fn from(s: AdhkarPlaybackStatus) -> Self {
        match s {
            AdhkarPlaybackStatus::Loading => Self::Loading,
            AdhkarPlaybackStatus::Playing => Self::Playing,
            AdhkarPlaybackStatus::Paused => Self::Paused,
        }
    }
}

impl From<FfiAdhkarPlaybackStatus> for AdhkarPlaybackStatus {
    fn from(s: FfiAdhkarPlaybackStatus) -> Self {
        match s {
            FfiAdhkarPlaybackStatus::Loading => Self::Loading,
            FfiAdhkarPlaybackStatus::Playing => Self::Playing,
            FfiAdhkarPlaybackStatus::Paused => Self::Paused,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPlayAllButtonState {
    Idle,
    Playing,
    Paused,
}

impl From<PlayAllButtonState> for FfiPlayAllButtonState {
    fn from(s: PlayAllButtonState) -> Self {
        match s {
            PlayAllButtonState::Idle => Self::Idle,
            PlayAllButtonState::Playing => Self::Playing,
            PlayAllButtonState::Paused => Self::Paused,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAdhkarPlaybackSession {
    pub list_id: String,
    pub list_title: String,
    pub items: Vec<FfiAdhkarPlayAllItem>,
    pub index: u32,
    pub mode: FfiAdhkarPlaybackMode,
    pub loop_single: bool,
    pub status: FfiAdhkarPlaybackStatus,
    pub error: bool,
    pub track_token: u64,
    pub position_sec: f64,
    pub duration_sec: Option<f64>,
    pub last_active_at_ms: i64,
}

impl From<AdhkarSessionState> for FfiAdhkarPlaybackSession {
    fn from(s: AdhkarSessionState) -> Self {
        Self {
            list_id: s.list_id,
            list_title: s.list_title,
            items: s.items.into_iter().map(Into::into).collect(),
            index: clamp_u32(s.index),
            mode: s.mode.into(),
            loop_single: s.loop_single,
            status: s.status.into(),
            error: s.error,
            track_token: s.track_token,
            position_sec: s.position_sec,
            duration_sec: s.duration_sec,
            last_active_at_ms: s.last_active_at_ms,
        }
    }
}

impl From<FfiAdhkarPlaybackSession> for AdhkarSessionState {
    fn from(s: FfiAdhkarPlaybackSession) -> Self {
        Self {
            list_id: s.list_id,
            list_title: s.list_title,
            items: s.items.into_iter().map(Into::into).collect(),
            index: s.index as usize,
            mode: s.mode.into(),
            loop_single: s.loop_single,
            status: s.status.into(),
            error: s.error,
            track_token: s.track_token,
            position_sec: s.position_sec,
            duration_sec: s.duration_sec,
            last_active_at_ms: s.last_active_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
#[allow(clippy::large_enum_variant)]
pub enum FfiAdhkarSessionEvent {
    PressCard {
        queue: FfiAdhkarPlayAllQueue,
        index: u32,
        loop_single: bool,
    },
    PressPlayAll {
        queue: FfiAdhkarPlayAllQueue,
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
        session: Option<FfiAdhkarPlaybackSession>,
    },
}

impl From<FfiAdhkarSessionEvent> for AdhkarSessionEvent {
    fn from(e: FfiAdhkarSessionEvent) -> Self {
        match e {
            FfiAdhkarSessionEvent::PressCard {
                queue,
                index,
                loop_single,
            } => Self::PressCard {
                queue: queue.into(),
                index: index as usize,
                loop_single,
            },
            FfiAdhkarSessionEvent::PressPlayAll { queue } => Self::PressPlayAll {
                queue: queue.into(),
            },
            FfiAdhkarSessionEvent::SwipedTo { list_id, dhikr_id } => {
                Self::SwipedTo { list_id, dhikr_id }
            }
            FfiAdhkarSessionEvent::TrackSkipped { list_id, dhikr_id } => {
                Self::TrackSkipped { list_id, dhikr_id }
            }
            FfiAdhkarSessionEvent::TrackEnded { token } => Self::TrackEnded { token },
            FfiAdhkarSessionEvent::Toggle => Self::Toggle,
            FfiAdhkarSessionEvent::Stop => Self::Stop,
            FfiAdhkarSessionEvent::ToggleLoop => Self::ToggleLoop,
            FfiAdhkarSessionEvent::PlayStarted { token } => Self::PlayStarted { token },
            FfiAdhkarSessionEvent::PlayFailed { token } => Self::PlayFailed { token },
            FfiAdhkarSessionEvent::PlayerPaused => Self::PlayerPaused,
            FfiAdhkarSessionEvent::PlayerResumed => Self::PlayerResumed,
            FfiAdhkarSessionEvent::OtherAudioStarted => Self::OtherAudioStarted,
            FfiAdhkarSessionEvent::PositionSaved {
                position_sec,
                duration_sec,
            } => Self::PositionSaved {
                position_sec,
                duration_sec,
            },
            FfiAdhkarSessionEvent::Restored { session } => Self::Restored {
                session: session.map(Into::into),
            },
        }
    }
}

// ════════════════════════════════════════════════════════════════════════════
// M7: Flat Bookmarks, 5-Color Highlights, Multi-Verse Notes, Collection,
//     Downloads UI & Storage Bar, Uploads Organize/Cascade/ShareExtension
// ════════════════════════════════════════════════════════════════════════════

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiFlatBookmark {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<FlatBookmark> for FfiFlatBookmark {
    fn from(b: FlatBookmark) -> Self {
        Self {
            id: b.id,
            verse_key: b.verse_key,
            surah_number: b.surah_number,
            ayah_number: b.ayah_number,
            page_number: b.page_number,
            label: b.label,
            rewayah_id: b.rewayah_id,
            created_at_ms: b.created_at_ms,
            updated_at_ms: b.updated_at_ms,
        }
    }
}

impl From<FfiFlatBookmark> for FlatBookmark {
    fn from(b: FfiFlatBookmark) -> Self {
        Self {
            id: b.id,
            verse_key: b.verse_key,
            surah_number: b.surah_number,
            ayah_number: b.ayah_number,
            page_number: b.page_number,
            label: b.label,
            rewayah_id: b.rewayah_id,
            created_at_ms: b.created_at_ms,
            updated_at_ms: b.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiMultiVerseNote {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub content: String,
    pub verse_keys: Vec<String>,
    pub tags: Vec<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<MultiVerseNote> for FfiMultiVerseNote {
    fn from(n: MultiVerseNote) -> Self {
        Self {
            id: n.id,
            verse_key: n.verse_key,
            surah_number: n.surah_number,
            ayah_number: n.ayah_number,
            content: n.content,
            verse_keys: n.verse_keys,
            tags: n.tags,
            rewayah_id: n.rewayah_id,
            created_at_ms: n.created_at_ms,
            updated_at_ms: n.updated_at_ms,
        }
    }
}

impl From<FfiMultiVerseNote> for MultiVerseNote {
    fn from(n: FfiMultiVerseNote) -> Self {
        Self {
            id: n.id,
            verse_key: n.verse_key,
            surah_number: n.surah_number,
            ayah_number: n.ayah_number,
            content: n.content,
            verse_keys: n.verse_keys,
            tags: n.tags,
            rewayah_id: n.rewayah_id,
            created_at_ms: n.created_at_ms,
            updated_at_ms: n.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotatedHighlight {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: FfiHighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<AnnotatedHighlight> for FfiAnnotatedHighlight {
    fn from(h: AnnotatedHighlight) -> Self {
        Self {
            id: h.id,
            verse_key: h.verse_key,
            surah_number: h.surah_number,
            ayah_number: h.ayah_number,
            color: h.color.into(),
            page_number: h.page_number,
            rewayah_id: h.rewayah_id,
            created_at_ms: h.created_at_ms,
            updated_at_ms: h.updated_at_ms,
        }
    }
}

impl From<FfiAnnotatedHighlight> for AnnotatedHighlight {
    fn from(h: FfiAnnotatedHighlight) -> Self {
        Self {
            id: h.id,
            verse_key: h.verse_key,
            surah_number: h.surah_number,
            ayah_number: h.ayah_number,
            color: h.color.into(),
            page_number: h.page_number,
            rewayah_id: h.rewayah_id,
            created_at_ms: h.created_at_ms,
            updated_at_ms: h.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotationBatchBookmark {
    pub verse_key: String,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
}

impl From<FfiAnnotationBatchBookmark> for AnnotationBatchBookmark {
    fn from(b: FfiAnnotationBatchBookmark) -> Self {
        Self {
            verse_key: b.verse_key,
            page_number: b.page_number,
            label: b.label,
            rewayah_id: b.rewayah_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotationBatchHighlight {
    pub verse_key: String,
    pub color: FfiHighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    pub created_at_of: Option<String>,
}

impl From<FfiAnnotationBatchHighlight> for AnnotationBatchHighlight {
    fn from(h: FfiAnnotationBatchHighlight) -> Self {
        Self {
            verse_key: h.verse_key,
            color: h.color.into(),
            page_number: h.page_number,
            rewayah_id: h.rewayah_id,
            created_at_of: h.created_at_of,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotationBatchChanges {
    pub remove_bookmarks: Vec<String>,
    pub add_bookmarks: Vec<FfiAnnotationBatchBookmark>,
    pub remove_highlights: Vec<String>,
    pub upsert_highlights: Vec<FfiAnnotationBatchHighlight>,
}

impl From<FfiAnnotationBatchChanges> for AnnotationBatchChanges {
    fn from(c: FfiAnnotationBatchChanges) -> Self {
        Self {
            remove_bookmarks: c.remove_bookmarks,
            add_bookmarks: c.add_bookmarks.into_iter().map(Into::into).collect(),
            remove_highlights: c.remove_highlights,
            upsert_highlights: c.upsert_highlights.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiSurahAnnotationsBundle {
    pub bookmarks: Vec<FfiFlatBookmark>,
    pub notes: Vec<FfiMultiVerseNote>,
    pub highlights: Vec<FfiAnnotatedHighlight>,
}

impl From<SurahAnnotationsBundle> for FfiSurahAnnotationsBundle {
    fn from(b: SurahAnnotationsBundle) -> Self {
        Self {
            bookmarks: b.bookmarks.into_iter().map(Into::into).collect(),
            notes: b.notes.into_iter().map(Into::into).collect(),
            highlights: b.highlights.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiCollectionCounts {
    pub playlists: u32,
    pub favorite_reciters: u32,
    pub downloads: u32,
    pub loved_surahs: u32,
    pub bookmarks: u32,
    pub notes: u32,
    pub uploads: u32,
}

impl From<CollectionCounts> for FfiCollectionCounts {
    fn from(c: CollectionCounts) -> Self {
        Self {
            playlists: c.playlists,
            favorite_reciters: c.favorite_reciters,
            downloads: c.downloads,
            loved_surahs: c.loved_surahs,
            bookmarks: c.bookmarks,
            notes: c.notes,
            uploads: c.uploads,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiReciterRemapReport {
    pub favorite_reciters_updated: u32,
    pub favorite_surahs_updated: u32,
    pub playlist_items_updated: u32,
    pub user_uploads_updated: u32,
    pub downloaded_surahs_updated: u32,
}

impl From<ReciterRemapReport> for FfiReciterRemapReport {
    fn from(r: ReciterRemapReport) -> Self {
        Self {
            favorite_reciters_updated: clamp_u32(r.favorite_reciters_updated),
            favorite_surahs_updated: clamp_u32(r.favorite_surahs_updated),
            playlist_items_updated: clamp_u32(r.playlist_items_updated),
            user_uploads_updated: clamp_u32(r.user_uploads_updated),
            downloaded_surahs_updated: clamp_u32(r.downloaded_surahs_updated),
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiStringPatch {
    #[default]
    Keep,
    Set {
        value: String,
    },
    Clear,
}

impl From<FfiStringPatch> for FieldPatch<String> {
    fn from(p: FfiStringPatch) -> Self {
        match p {
            FfiStringPatch::Keep => Self::Keep,
            FfiStringPatch::Set { value } => Self::Set(value),
            FfiStringPatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiU16Patch {
    #[default]
    Keep,
    Set {
        value: u16,
    },
    Clear,
}

impl From<FfiU16Patch> for FieldPatch<u16> {
    fn from(p: FfiU16Patch) -> Self {
        match p {
            FfiU16Patch::Keep => Self::Keep,
            FfiU16Patch::Set { value } => Self::Set(value),
            FfiU16Patch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiU64Patch {
    #[default]
    Keep,
    Set {
        value: u64,
    },
    Clear,
}

impl From<FfiU64Patch> for FieldPatch<u64> {
    fn from(p: FfiU64Patch) -> Self {
        match p {
            FfiU64Patch::Keep => Self::Keep,
            FfiU64Patch::Set { value } => Self::Set(value),
            FfiU64Patch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUploadTypePatch {
    #[default]
    Keep,
    Set {
        value: FfiUserUploadType,
    },
    Clear,
}

impl From<FfiUploadTypePatch> for FieldPatch<bayaan_db::UserUploadType> {
    fn from(p: FfiUploadTypePatch) -> Self {
        match p {
            FfiUploadTypePatch::Keep => Self::Keep,
            FfiUploadTypePatch::Set { value } => Self::Set(value.into()),
            FfiUploadTypePatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUploadCategoryPatch {
    #[default]
    Keep,
    Set {
        value: FfiUserUploadCategory,
    },
    Clear,
}

impl From<FfiUploadCategoryPatch> for FieldPatch<bayaan_db::UserUploadCategory> {
    fn from(p: FfiUploadCategoryPatch) -> Self {
        match p {
            FfiUploadCategoryPatch::Keep => Self::Keep,
            FfiUploadCategoryPatch::Set { value } => Self::Set(value.into()),
            FfiUploadCategoryPatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUploadRecordingTypePatch {
    #[default]
    Keep,
    Set {
        value: FfiUploadRecordingType,
    },
    Clear,
}

impl From<FfiUploadRecordingTypePatch> for FieldPatch<bayaan_db::UploadRecordingType> {
    fn from(p: FfiUploadRecordingTypePatch) -> Self {
        match p {
            FfiUploadRecordingTypePatch::Keep => Self::Keep,
            FfiUploadRecordingTypePatch::Set { value } => Self::Set(value.into()),
            FfiUploadRecordingTypePatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiUserUploadOrganizeUpdate {
    pub upload_type: FfiUploadTypePatch,
    pub title: FfiStringPatch,
    pub category: FfiUploadCategoryPatch,
    pub reciter_id: FfiStringPatch,
    pub custom_reciter_id: FfiStringPatch,
    pub surah_number: FfiU16Patch,
    pub start_verse: FfiU16Patch,
    pub end_verse: FfiU16Patch,
    pub rewayah: FfiStringPatch,
    pub style: FfiStringPatch,
    pub recording_type: FfiUploadRecordingTypePatch,
    pub duration_ms: FfiU64Patch,
    pub is_personal: Option<bool>,
}

impl From<FfiUserUploadOrganizeUpdate> for UserUploadOrganizeUpdate {
    fn from(u: FfiUserUploadOrganizeUpdate) -> Self {
        Self {
            upload_type: u.upload_type.into(),
            title: u.title.into(),
            category: u.category.into(),
            reciter_id: u.reciter_id.into(),
            custom_reciter_id: u.custom_reciter_id.into(),
            surah_number: u.surah_number.into(),
            start_verse: u.start_verse.into(),
            end_verse: u.end_verse.into(),
            rewayah: u.rewayah.into(),
            style: u.style.into(),
            recording_type: u.recording_type.into(),
            duration_ms: u.duration_ms.into(),
            is_personal: u.is_personal,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiUploadDeletionCascadeReport {
    pub uploads_deleted: u32,
    pub loved_removed: u32,
    pub playlist_items_removed: u32,
    pub listening_history_removed: u32,
    pub file_paths_to_delete: Vec<String>,
}

impl From<UploadDeletionCascadeReport> for FfiUploadDeletionCascadeReport {
    fn from(r: UploadDeletionCascadeReport) -> Self {
        Self {
            uploads_deleted: clamp_u32(r.uploads_deleted),
            loved_removed: clamp_u32(r.loved_removed),
            playlist_items_removed: clamp_u32(r.playlist_items_removed),
            listening_history_removed: clamp_u32(r.listening_history_removed),
            file_paths_to_delete: r.file_paths_to_delete,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiUploadOrphanReport {
    pub orphan_paths: Vec<String>,
    pub orphan_bytes: u64,
    pub tracked_file_count: u32,
    pub missing_tracked_ids: Vec<String>,
    pub tracked_total_bytes: u64,
}

impl From<UploadOrphanReport> for FfiUploadOrphanReport {
    fn from(r: UploadOrphanReport) -> Self {
        Self {
            orphan_paths: r.orphan_paths,
            orphan_bytes: r.orphan_bytes,
            tracked_file_count: clamp_u32(r.tracked_file_count),
            missing_tracked_ids: r.missing_tracked_ids,
            tracked_total_bytes: r.tracked_total_bytes,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareExtensionMediaFile {
    pub path: String,
    pub mime_type: Option<String>,
    pub file_name: Option<String>,
    pub file_size: Option<u64>,
    pub duration_ms: Option<u64>,
}

impl From<ShareExtensionMediaFile> for FfiShareExtensionMediaFile {
    fn from(f: ShareExtensionMediaFile) -> Self {
        Self {
            path: f.path,
            mime_type: f.mime_type,
            file_name: f.file_name,
            file_size: f.file_size,
            duration_ms: f.duration_ms,
        }
    }
}

impl From<FfiShareExtensionMediaFile> for ShareExtensionMediaFile {
    fn from(f: FfiShareExtensionMediaFile) -> Self {
        Self {
            path: f.path,
            mime_type: f.mime_type,
            file_name: f.file_name,
            file_size: f.file_size,
            duration_ms: f.duration_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareExtensionHandoff {
    pub app_group_id: String,
    pub defaults_key: String,
    pub nonce: Option<String>,
    pub redirect_type: Option<String>,
    pub audio_files: Vec<FfiShareExtensionMediaFile>,
    pub skipped_non_audio_count: u32,
}

impl From<ShareExtensionHandoff> for FfiShareExtensionHandoff {
    fn from(h: ShareExtensionHandoff) -> Self {
        Self {
            app_group_id: h.app_group_id,
            defaults_key: h.defaults_key,
            nonce: h.nonce,
            redirect_type: h.redirect_type,
            audio_files: h.audio_files.into_iter().map(Into::into).collect(),
            skipped_non_audio_count: clamp_u32(h.skipped_non_audio_count),
        }
    }
}

impl From<FfiShareExtensionHandoff> for ShareExtensionHandoff {
    fn from(h: FfiShareExtensionHandoff) -> Self {
        Self {
            app_group_id: h.app_group_id,
            defaults_key: h.defaults_key,
            nonce: h.nonce,
            redirect_type: h.redirect_type,
            audio_files: h.audio_files.into_iter().map(Into::into).collect(),
            skipped_non_audio_count: h.skipped_non_audio_count as usize,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareExtensionHandoffRecord {
    pub id: String,
    pub handoff: FfiShareExtensionHandoff,
    pub received_at_ms: i64,
    pub processed_at_ms: Option<i64>,
}

impl From<ShareExtensionHandoffRecord> for FfiShareExtensionHandoffRecord {
    fn from(r: ShareExtensionHandoffRecord) -> Self {
        Self {
            id: r.id,
            handoff: r.handoff.into(),
            received_at_ms: r.received_at_ms,
            processed_at_ms: r.processed_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiShareExtensionPostImportAction {
    OpenOrganizeSheet { upload_id: String },
    NavigateToUploadsList { imported_count: u32 },
    None,
}

impl From<ShareExtensionPostImportAction> for FfiShareExtensionPostImportAction {
    fn from(a: ShareExtensionPostImportAction) -> Self {
        match a {
            ShareExtensionPostImportAction::OpenOrganizeSheet { upload_id } => {
                Self::OpenOrganizeSheet { upload_id }
            }
            ShareExtensionPostImportAction::NavigateToUploadsList { imported_count } => {
                Self::NavigateToUploadsList {
                    imported_count: clamp_u32(imported_count),
                }
            }
            ShareExtensionPostImportAction::None => Self::None,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadedSurah {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_number: u16,
    pub local_path: String,
    pub file_size_bytes: u64,
    pub downloaded_at_ms: i64,
}

impl From<DownloadedSurah> for FfiDownloadedSurah {
    fn from(d: DownloadedSurah) -> Self {
        Self {
            reciter_id: d.reciter_id,
            rewayat_id: d.rewayat_id,
            surah_number: d.surah_number,
            local_path: d.local_path,
            file_size_bytes: d.file_size_bytes,
            downloaded_at_ms: d.downloaded_at_ms,
        }
    }
}

impl From<FfiDownloadedSurah> for DownloadedSurah {
    fn from(d: FfiDownloadedSurah) -> Self {
        Self {
            reciter_id: d.reciter_id,
            rewayat_id: d.rewayat_id,
            surah_number: d.surah_number,
            local_path: d.local_path,
            file_size_bytes: d.file_size_bytes,
            downloaded_at_ms: d.downloaded_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReciterDownloadsGroup {
    pub reciter_id: String,
    pub download_count: u32,
    pub total_size_bytes: u64,
    pub downloads: Vec<FfiDownloadedSurah>,
}

impl From<ReciterDownloadsGroup> for FfiReciterDownloadsGroup {
    fn from(g: ReciterDownloadsGroup) -> Self {
        Self {
            reciter_id: g.reciter_id,
            download_count: g.download_count,
            total_size_bytes: g.total_size_bytes,
            downloads: g.downloads.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDownloadsListRow {
    SingleTrack {
        reciter_id: String,
        download: FfiDownloadedSurah,
    },
    ReciterGroup {
        group: FfiReciterDownloadsGroup,
    },
}

impl From<DownloadsListRow> for FfiDownloadsListRow {
    fn from(r: DownloadsListRow) -> Self {
        match r {
            DownloadsListRow::SingleTrack {
                reciter_id,
                download,
            } => Self::SingleTrack {
                reciter_id,
                download: download.into(),
            },
            DownloadsListRow::ReciterGroup(group) => Self::ReciterGroup {
                group: group.into(),
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadQueueItem {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_number: u16,
    pub relative_path: String,
    pub resolved_local_path: String,
    pub file_size_bytes: u64,
}

impl From<DownloadQueueItem> for FfiDownloadQueueItem {
    fn from(i: DownloadQueueItem) -> Self {
        Self {
            reciter_id: i.reciter_id,
            rewayat_id: i.rewayat_id,
            surah_number: i.surah_number,
            relative_path: i.relative_path,
            resolved_local_path: i.resolved_local_path,
            file_size_bytes: i.file_size_bytes,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadDeletePlan {
    pub records_to_remove: Vec<FfiDownloadedSurah>,
    pub paths_to_delete: Vec<String>,
    pub reclaimed_bytes: u64,
}

impl From<DownloadDeletePlan> for FfiDownloadDeletePlan {
    fn from(p: DownloadDeletePlan) -> Self {
        Self {
            records_to_remove: p.records_to_remove.into_iter().map(Into::into).collect(),
            paths_to_delete: p.paths_to_delete,
            reclaimed_bytes: p.reclaimed_bytes,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadDeleteReport {
    pub deleted_files: u32,
    pub missing_files: u32,
    pub reclaimed_bytes: u64,
    pub errors: Vec<String>,
}

impl From<DownloadDeleteReport> for FfiDownloadDeleteReport {
    fn from(r: DownloadDeleteReport) -> Self {
        Self {
            deleted_files: clamp_u32(r.deleted_files),
            missing_files: clamp_u32(r.missing_files),
            reclaimed_bytes: r.reclaimed_bytes,
            errors: r.errors,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiStorageUsageBreakdownInput {
    pub downloads_bytes: u64,
    pub uploads_bytes: u64,
    pub cache_bytes: u64,
    pub device_total_bytes: u64,
    pub device_free_bytes: u64,
    pub other_apps_bytes: u64,
}

impl From<FfiStorageUsageBreakdownInput> for StorageUsageBreakdown {
    fn from(b: FfiStorageUsageBreakdownInput) -> Self {
        Self {
            downloads_bytes: b.downloads_bytes,
            uploads_bytes: b.uploads_bytes,
            cache_bytes: b.cache_bytes,
            device_total_bytes: b.device_total_bytes,
            device_free_bytes: b.device_free_bytes,
            other_apps_bytes: b.other_apps_bytes,
        }
    }
}

impl From<StorageUsageBreakdown> for FfiStorageUsageBreakdownInput {
    fn from(b: StorageUsageBreakdown) -> Self {
        Self {
            downloads_bytes: b.downloads_bytes,
            uploads_bytes: b.uploads_bytes,
            cache_bytes: b.cache_bytes,
            device_total_bytes: b.device_total_bytes,
            device_free_bytes: b.device_free_bytes,
            other_apps_bytes: b.other_apps_bytes,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, uniffi::Record)]
pub struct FfiStorageBarSegments {
    pub other_apps_pct: f64,
    pub downloads_pct: f64,
    pub uploads_pct: f64,
    pub cache_pct: f64,
    pub free_pct: f64,
}

impl From<StorageBarSegments> for FfiStorageBarSegments {
    fn from(s: StorageBarSegments) -> Self {
        Self {
            other_apps_pct: s.other_apps_pct,
            downloads_pct: s.downloads_pct,
            uploads_pct: s.uploads_pct,
            cache_pct: s.cache_pct,
            free_pct: s.free_pct,
        }
    }
}

// ── Enum conversions shared with `types.rs` ─────────────────────────────────

impl From<FfiHomeShelfKind> for HomeShelfKind {
    fn from(k: FfiHomeShelfKind) -> Self {
        match k {
            FfiHomeShelfKind::ContinueListening => Self::ContinueListening,
            FfiHomeShelfKind::NewToQuran => Self::NewToQuran,
            FfiHomeShelfKind::Favorites => Self::Favorites,
            FfiHomeShelfKind::Featured => Self::Featured,
            FfiHomeShelfKind::Adhkar => Self::Adhkar,
            FfiHomeShelfKind::FollowAlong => Self::FollowAlong,
            FfiHomeShelfKind::Playlists => Self::Playlists,
            FfiHomeShelfKind::Exclusives => Self::Exclusives,
            FfiHomeShelfKind::Tajweed => Self::Tajweed,
            FfiHomeShelfKind::Memorization => Self::Memorization,
            FfiHomeShelfKind::Rewayat => Self::Rewayat,
            FfiHomeShelfKind::Collection => Self::Collection,
        }
    }
}

impl From<HomeShelfKind> for FfiHomeShelfKind {
    fn from(k: HomeShelfKind) -> Self {
        match k {
            HomeShelfKind::ContinueListening => Self::ContinueListening,
            HomeShelfKind::NewToQuran => Self::NewToQuran,
            HomeShelfKind::Favorites => Self::Favorites,
            HomeShelfKind::Featured => Self::Featured,
            HomeShelfKind::Adhkar => Self::Adhkar,
            HomeShelfKind::FollowAlong => Self::FollowAlong,
            HomeShelfKind::Playlists => Self::Playlists,
            HomeShelfKind::Exclusives => Self::Exclusives,
            HomeShelfKind::Tajweed => Self::Tajweed,
            HomeShelfKind::Memorization => Self::Memorization,
            HomeShelfKind::Rewayat => Self::Rewayat,
            HomeShelfKind::Collection => Self::Collection,
        }
    }
}

// ── M5 Qira'at Registry, Reciters Browse Filter & M6 Adhkar Extensions ──────

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQiraatTeacherInfo {
    pub key: String,
    pub i18n_person_key: String,
    pub name_en: String,
    pub name_ar: String,
}

impl From<QiraatTeacherInfo> for FfiQiraatTeacherInfo {
    fn from(t: QiraatTeacherInfo) -> Self {
        Self {
            key: t.key,
            i18n_person_key: t.i18n_person_key,
            name_en: t.name_en,
            name_ar: t.name_ar,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCanonicalRewayahEntry {
    pub slug: String,
    pub rewayat_id: String,
    pub canonical_rewayah_id: Option<String>,
    pub canonical_api_name: String,
    pub display_name: String,
    pub display_name_ar: String,
    pub description: String,
    pub teacher: String,
    pub student: String,
    pub aliases: Vec<String>,
    pub mushaf_rewayah: Option<RewayahId>,
}

impl From<&CanonicalRewayahInfo> for FfiCanonicalRewayahEntry {
    fn from(info: &CanonicalRewayahInfo) -> Self {
        Self {
            slug: info.slug.to_owned(),
            rewayat_id: info.rewayat_id.to_owned(),
            canonical_rewayah_id: info.canonical_rewayah_id.map(str::to_owned),
            canonical_api_name: info.canonical_api_name.to_owned(),
            display_name: info.display_name.to_owned(),
            display_name_ar: info.display_name_ar.to_owned(),
            description: info.description.to_owned(),
            teacher: info.teacher.to_owned(),
            student: info.student.to_owned(),
            aliases: info.aliases.iter().map(|s| (*s).to_owned()).collect(),
            mushaf_rewayah: info.mushaf_rewayah,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedRewayatTeacherStudent {
    pub teacher: String,
    pub student: String,
    pub canonical_slug: Option<String>,
    pub canonical_rewayah_id: Option<String>,
    pub display_name: String,
}

impl From<ResolvedRewayatTeacherStudent> for FfiResolvedRewayatTeacherStudent {
    fn from(r: ResolvedRewayatTeacherStudent) -> Self {
        Self {
            teacher: r.teacher,
            student: r.student,
            canonical_slug: r.canonical_slug,
            canonical_rewayah_id: r.canonical_rewayah_id,
            display_name: r.display_name,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAvailableRewayatChip {
    pub key: String,
    pub label_en: String,
    pub label_ar: String,
    pub reciter_count: u32,
}

impl From<AvailableRewayatChip> for FfiAvailableRewayatChip {
    fn from(c: AvailableRewayatChip) -> Self {
        Self {
            key: c.key,
            label_en: c.label_en,
            label_ar: c.label_ar,
            reciter_count: c.reciter_count,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiReciterBrowseSortMode {
    #[default]
    Featured,
    Alphabetical,
    Favorites,
}

impl From<FfiReciterBrowseSortMode> for ReciterBrowseSortMode {
    fn from(m: FfiReciterBrowseSortMode) -> Self {
        match m {
            FfiReciterBrowseSortMode::Featured => Self::Featured,
            FfiReciterBrowseSortMode::Alphabetical => Self::Alphabetical,
            FfiReciterBrowseSortMode::Favorites => Self::Favorites,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct FfiBrowseRecitersFilter {
    pub surah_id: Option<u16>,
    pub query: Option<String>,
    pub teacher: Option<String>,
    pub student: Option<String>,
    pub styles: Vec<String>,
    pub rewayat_chip_keys: Vec<String>,
    pub sort_by: FfiReciterBrowseSortMode,
}

impl From<FfiBrowseRecitersFilter> for BrowseRecitersFilter {
    fn from(f: FfiBrowseRecitersFilter) -> Self {
        Self {
            surah_id: f.surah_id,
            query: f.query,
            teacher: f.teacher,
            student: f.student,
            styles: f.styles,
            rewayat_chip_keys: f.rewayat_chip_keys,
            sort_by: f.sort_by.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedAdhkarQuranPassages {
    pub dhikr_id: String,
    pub ranges: Vec<FfiAdhkarTextRange>,
    pub spans: Vec<FfiAdhkarQuranSpan>,
    /// 1:1 aligned resolved Hafs Digital Khatt Arabic strings (with ayah-end markers preserved
    /// for whole-ayah spans, matching `utils/adhkarQuran.ts::joinSpanText`). Empty string if
    /// Mushaf DB was unavailable for that span.
    pub resolved_texts: Vec<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAdhkarTranslationSegmentKind {
    Dhikr,
    Narration,
    Reference,
}

impl From<AdhkarTranslationSegmentKind> for FfiAdhkarTranslationSegmentKind {
    fn from(k: AdhkarTranslationSegmentKind) -> Self {
        match k {
            AdhkarTranslationSegmentKind::Dhikr => Self::Dhikr,
            AdhkarTranslationSegmentKind::Narration => Self::Narration,
            AdhkarTranslationSegmentKind::Reference => Self::Reference,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarTranslationSegment {
    pub kind: FfiAdhkarTranslationSegmentKind,
    pub text: String,
}

impl From<AdhkarTranslationSegment> for FfiAdhkarTranslationSegment {
    fn from(s: AdhkarTranslationSegment) -> Self {
        Self {
            kind: s.kind.into(),
            text: s.text,
        }
    }
}
