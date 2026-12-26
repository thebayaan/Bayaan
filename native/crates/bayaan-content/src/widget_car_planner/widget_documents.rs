//! Widget, control widget and Live Activity kinds, and the snapshot, content and
//! catalogue documents the widgets read.

use super::*;

// ═════════════════════════════════════════════════════════════════════════════
// 3. Complete Widgets, ControlWidgets, Live Activities & Tasbeeh Reconciliation
// ═════════════════════════════════════════════════════════════════════════════

/// All 14 iOS Widgets (`BayaanWidgetsBundle` + `ContentWidgets`), of which 12 map 1:1 to
/// Android Glance AppWidgets (`IR-AND-003`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum WidgetKind {
    ContinueListening,
    ContinueReading,
    QuickSurah,
    PinnedReciter,
    AyahOfTheDay,
    Tasbeeh,
    ListeningAccessory,
    VerseOfTheDayAccessory,
    RecentlyPlayed,
    LibraryShelf,
    Bedtime,
    ReciterSpotlight,
    Adhkar,
    BayaanNow,
}

impl WidgetKind {
    /// All 14 iOS widget kinds in bundle order.
    pub const ALL_IOS: [Self; IOS_WIDGET_COUNT] = [
        Self::ContinueListening,
        Self::ContinueReading,
        Self::QuickSurah,
        Self::PinnedReciter,
        Self::AyahOfTheDay,
        Self::Tasbeeh,
        Self::ListeningAccessory,
        Self::VerseOfTheDayAccessory,
        Self::RecentlyPlayed,
        Self::LibraryShelf,
        Self::Bedtime,
        Self::ReciterSpotlight,
        Self::Adhkar,
        Self::BayaanNow,
    ];

    /// All 12 Android Glance AppWidget kinds (`IR-AND-003`).
    pub const ALL_ANDROID_GLANCE: [Self; ANDROID_GLANCE_WIDGET_COUNT] = [
        Self::ContinueListening,
        Self::ContinueReading,
        Self::QuickSurah,
        Self::PinnedReciter,
        Self::AyahOfTheDay,
        Self::Tasbeeh,
        Self::RecentlyPlayed,
        Self::LibraryShelf,
        Self::Bedtime,
        Self::ReciterSpotlight,
        Self::Adhkar,
        Self::BayaanNow,
    ];

    /// The 5 configurable widget kinds backed by iOS `WidgetConfigurationIntent` and
    /// Android `APPWIDGET_CONFIGURE` activities (`IR-AND-003`).
    pub const CONFIGURABLE: [Self; ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT] = [
        Self::QuickSurah,
        Self::PinnedReciter,
        Self::Tasbeeh,
        Self::LibraryShelf,
        Self::Bedtime,
    ];

    /// Exact Wire/WidgetKit `kind` string.
    pub const fn wire_kind(self) -> &'static str {
        match self {
            Self::ContinueListening => "ContinueListening",
            Self::ContinueReading => "ContinueReading",
            Self::QuickSurah => "QuickSurah",
            Self::PinnedReciter => "PinnedReciter",
            Self::AyahOfTheDay => "AyahOfTheDay",
            Self::Tasbeeh => "Tasbeeh",
            Self::ListeningAccessory => "ListeningAccessory",
            Self::VerseOfTheDayAccessory => "VerseOfTheDayAccessory",
            Self::RecentlyPlayed => "RecentlyPlayed",
            Self::LibraryShelf => "LibraryShelf",
            Self::Bedtime => "Bedtime",
            Self::ReciterSpotlight => "ReciterSpotlight",
            Self::Adhkar => "Adhkar",
            Self::BayaanNow => "BayaanNow",
        }
    }

    /// True when this widget ships as an Android Glance AppWidget (`IR-AND-003`).
    pub const fn is_android_glance(self) -> bool {
        !matches!(
            self,
            Self::ListeningAccessory | Self::VerseOfTheDayAccessory
        )
    }

    /// True when this widget has a user configuration screen (`APPWIDGET_CONFIGURE` / `WidgetConfigurationIntent`).
    pub const fn is_configurable(self) -> bool {
        matches!(
            self,
            Self::QuickSurah
                | Self::PinnedReciter
                | Self::Tasbeeh
                | Self::LibraryShelf
                | Self::Bedtime
        )
    }
}

/// The 2 iOS 18 Control Center widgets (`targets/widgets/Controls/PlaybackControls.swift`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ControlWidgetKind {
    PlaybackControl,
    PlaySurahControl,
}

impl ControlWidgetKind {
    pub const ALL: [Self; IOS_CONTROL_WIDGET_COUNT] =
        [Self::PlaybackControl, Self::PlaySurahControl];

    pub const fn wire_kind(self) -> &'static str {
        match self {
            Self::PlaybackControl => "PlaybackControl",
            Self::PlaySurahControl => "PlaySurahControl",
        }
    }
}

/// The 2 iOS Live Activities (`targets/widgets/LiveActivity/LiveActivities.swift`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LiveActivityKind {
    NowPlaying,
    AdhkarSession,
}

impl LiveActivityKind {
    pub const ALL: [Self; IOS_LIVE_ACTIVITY_COUNT] = [Self::NowPlaying, Self::AdhkarSession];

    pub const fn wire_kind(self) -> &'static str {
        match self {
            Self::NowPlaying => "NowPlayingLiveActivity",
            Self::AdhkarSession => "AdhkarSessionLiveActivity",
        }
    }
}

/// Theme preference persisted inside `snapshot.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetThemeMode {
    Light,
    Dark,
    #[default]
    System,
}

/// Track payload carried in `snapshot.json` (`nowPlaying.track`, `upNext`, `recent`, `reciterRecents`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetTrack {
    /// Surah ID `1..=114`, or `0` for user uploads not mapped to a surah.
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub artwork_file: Option<String>,
    pub is_user_upload: bool,
}

/// Compact reciter summary inside `snapshot.json` (`defaultReciter`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: Option<String>,
}

/// Active recitation playback state inside `snapshot.json` (`nowPlaying`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetNowPlaying {
    pub track: WidgetTrack,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
}

/// Mushaf reading progress payload inside `snapshot.json` (`lastRead`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetLastRead {
    pub page: u16,
    pub surah_id: u16,
    pub surah_name: String,
    pub juz: u8,
    pub opening_text: String,
}

/// Daily Tasbeeh count entry inside `snapshot.json` (`tasbeeh`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetTasbeehEntry {
    pub count: u32,
    pub target: u32,
    pub day: String,
}

/// Separate Adhkar player state inside `snapshot.json` (`adhkar`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetAdhkarPlayback {
    pub super_id: String,
    pub dhikr_id: String,
    pub is_playing: bool,
}

/// Canonical `snapshot.json` v1 shared across iOS WidgetKit and Android Glance.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSnapshotDocument {
    pub version: u32,
    pub generated_at: i64,
    pub theme: WidgetThemeMode,
    pub now_playing: Option<WidgetNowPlaying>,
    pub up_next: Vec<WidgetTrack>,
    pub recent: Vec<WidgetTrack>,
    pub default_reciter: Option<WidgetReciter>,
    pub reciter_recents: BTreeMap<String, Vec<WidgetTrack>>,
    pub last_read: Option<WidgetLastRead>,
    pub tasbeeh: BTreeMap<String, WidgetTasbeehEntry>,
    pub adhkar: Option<WidgetAdhkarPlayback>,
}

/// One shelf row in `content.json` (`downloads` or `playlists[i].items`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetShelfItem {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub item_id: Option<String>,
}

/// One user playlist summary in `content.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetPlaylist {
    pub id: String,
    pub name: String,
    pub item_count: usize,
    pub items: Vec<WidgetShelfItem>,
}

/// One spotlight reciter entry in `content.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSpotlightReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
    pub surah_ids: Vec<u16>,
}

/// Canonical `content.json` v1 backing `LibraryShelf`, `Bedtime`, `ReciterSpotlight`, and `BayaanNow`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetContentDocument {
    pub version: u32,
    pub generated_at: i64,
    pub downloads: Vec<WidgetShelfItem>,
    pub download_count: usize,
    pub playlists: Vec<WidgetPlaylist>,
    pub spotlight: Vec<WidgetSpotlightReciter>,
    pub sleep_timer_ends_at: Option<i64>,
}

/// Pick-list reciter entry in `catalog.json` (used by `QuickSurah`, `PinnedReciter`, `Bedtime` configs).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetCatalogReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
}

/// Pick-list dhikr entry in `catalog.json` (used by `Tasbeeh` config).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetCatalogDhikr {
    pub id: String,
    pub arabic: String,
    pub translation: Option<String>,
    pub repeat_count: u32,
}

/// Pick-list library source option (`LibraryShelf` config: `"downloads"` or `"playlist:<id>"`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetLibrarySourceOption {
    pub id: String,
    pub title: String,
}

/// Canonical `catalog.json` v1 plus Android/iOS configuration pick lists for all 5 config activities.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetCatalogDocument {
    pub version: u32,
    pub reciters: Vec<WidgetCatalogReciter>,
    pub adhkar: Vec<WidgetCatalogDhikr>,
    pub surah_defaults: [u16; 4],
    pub sleep_minute_options: [u32; 4],
    pub ambient_options: Vec<String>,
    pub library_sources: Vec<WidgetLibrarySourceOption>,
}

/// Static verse entry matching `targets/widgets/ayat.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StaticAyahEntry {
    pub key: String,
    pub surah_id: u16,
    pub ayah: u16,
    pub surah_name: String,
    pub arabic: String,
    pub translation: String,
}

/// Deterministic `AyahOfTheDay` & `VerseOfTheDayAccessory` resolved state.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AyahOfTheDayState {
    pub ayah: StaticAyahEntry,
    pub reference: String,
    pub deep_link: String,
}
