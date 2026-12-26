//! Home shelves, hero cards and card options.

use bayaan_content::{
    ActiveAdhkarSessionSummary, AllSurahsHeroCard, BayaanNowMode, BrowseAllHeroCard,
    ContinueReadingHeroCard, ContinueReadingState, HeroColorTheme, HomeCardAction,
    HomeCardActionId, HomeCardOptionsInput, HomeCardOptionsPlan, HomeCardVariant, HomeFeed,
    HomeFeedOptions, HomeHeroBundle, HomePinnedItem, HomePinnedKind, HomeRecentActivityItem,
    HomeRewayahCard, HomeRowConfigEntry, HomeShelf, HomeShelfAction, HomeShelfCardMetrics,
    HomeShelfVariant, HomeSituationalContext, HomeSystemPlaylist, IpadShelfLayout,
    LastCompletedRecitation, LocalDayPart, RandomRecitationHeroCard, RandomRecitationPick,
    SavedAdhkarHeroCard, SituationalPick, SituationalPickTarget, SurahMeshPalette,
};
use bayaan_models::{AdhkarTimeWindow, RevelationPlace, RewayahId};

use crate::content_types::{FfiAdhkarSuperCategory, FfiCatalogReciter};
use crate::user_v2_types::{FfiListeningHistoryEntry, FfiUserPlaylist};

use super::{FfiHomeShelfKind, FfiSituationalSurahPrompt, clamp_u32};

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
