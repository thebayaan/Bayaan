//! Home, car and widget snapshots for a given local time.

use bayaan_content::HomeShelfKind;
use bayaan_content::widget_car_planner::CarTabKind;
use bayaan_models::{
    AdhkarDailySummary, AdhkarTimeWindow, BayaanError, LocalTimeContext, PlaybackState, SurahMeta,
};

use crate::content_types::{FfiAdhkarSuperCategory, FfiCatalogReciter, FfiSystemPlaylistSpec};
use crate::user_v2_types::{
    FfiFavoriteReciter, FfiFavoriteSurah, FfiListeningHistoryEntry, FfiUserPlaylist,
};

use super::{
    FfiAudioChannel, FfiCarItem, FfiCarJuzGroup, FfiCarList, FfiCarReciter, FfiCarSection,
    FfiCarSurah, FfiCarVoiceSearchMetadata, FfiCompleteWidgetBundle, FfiReadingProgress,
    FfiWidgetKind,
};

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
    /// The rewayah of `top_reciter_id` that system playlists are listed and played in.
    #[uniffi(default = None)]
    pub top_rewayat_id: Option<String>,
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

impl From<CarTabKind> for FfiCarTabKind {
    fn from(k: CarTabKind) -> Self {
        match k {
            CarTabKind::Home => Self::Home,
            CarTabKind::Library => Self::Library,
            CarTabKind::Reciters => Self::Reciters,
            CarTabKind::Surahs => Self::Surahs,
        }
    }
}
