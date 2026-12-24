//! Resolved state types for the situational widgets, control widgets and Live
//! Activities, and the complete bundle that holds them.

use super::*;

/// Widget Adhkar period (`ContentLogic.swift`: morning `04:00..=11:59`, evening `12:00..=03:59`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetAdhkarPeriodKind {
    Morning,
    Evening,
}

impl WidgetAdhkarPeriodKind {
    pub const fn super_id(self) -> &'static str {
        match self {
            Self::Morning => "morning-adhkar",
            Self::Evening => "evening-adhkar",
        }
    }

    pub const fn title_en(self) -> &'static str {
        match self {
            Self::Morning => "Morning Adhkar",
            Self::Evening => "Evening Adhkar",
        }
    }
}

/// Situational mode for `BayaanNowWidget` (`ContentLogic.swift:mode`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WidgetBayaanNowMode {
    Listening,
    MorningAdhkar,
    EveningAdhkar,
    Bedtime,
}

/// Resolved configuration for `BedtimeWidget` (and `BayaanNow` bedtime mode).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BedtimeWidgetConfig {
    pub surah_id: u16,
    pub reciter_id: Option<String>,
    pub reciter_name: Option<String>,
    pub sleep_minutes: u32,
    pub ambient: Option<WidgetAmbientSound>,
}

impl BedtimeWidgetConfig {
    /// Default bedtime configuration: Surah Al-Mulk (67), default reciter, 30 min, no ambient.
    pub fn default_with_reciter(reciter_name: Option<String>) -> Self {
        Self {
            surah_id: WIDGET_BEDTIME_DEFAULT_SURAH_ID,
            reciter_id: None,
            reciter_name,
            sleep_minutes: WIDGET_BEDTIME_DEFAULT_SLEEP_MINUTES,
            ambient: None,
        }
    }
}

/// Resolved `BedtimeWidget` situational state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BedtimeWidgetState {
    pub config: BedtimeWidgetConfig,
    pub surah_name: String,
    pub sleep_timer_active: bool,
    pub sleep_timer_ends_at_ms: Option<i64>,
    pub relevance: f32,
}

/// Interactive session state for `AdhkarWidget` (`targets/widgets/Support/AdhkarSessionLogic.swift`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetAdhkarSessionState {
    pub period: WidgetAdhkarPeriodKind,
    pub day: String,
    pub index: usize,
    pub remaining: u32,
    pub completed: bool,
    pub started_at_ms: Option<i64>,
}

/// Interactive button actions on `AdhkarWidget`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetAdhkarSessionAction {
    Next,
    Prev,
    Count,
    Restart,
}

/// Analytics completion event emitted once when an `AdhkarWidget` session finishes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetAdhkarSessionCompletion {
    pub category: String,
    pub duration_ms: i64,
    pub dhikr_count: usize,
    pub completed_at_ms: i64,
}

/// Resolved `AdhkarWidget` situational state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AdhkarWidgetState {
    pub period: WidgetAdhkarPeriodKind,
    pub super_id: String,
    pub session_day: String,
    pub relevance: f32,
    pub small_deep_link: String,
    pub session_deep_link: String,
}

/// Resolved `BayaanNowWidget` situational state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BayaanNowWidgetState {
    pub mode: WidgetBayaanNowMode,
    pub relevance: f32,
    pub next_boundary_minutes: u32,
}

/// One row shown inside `PinnedReciterWidget`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PinnedReciterRow {
    pub surah_id: u16,
    pub rewayat_id: Option<String>,
}

/// Resolved `PinnedReciterWidget` state (`PinnedReciterResolver.resolve`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", rename_all = "camelCase")]
pub enum PinnedReciterWidgetState {
    Ready {
        id: String,
        name: String,
        artwork_file: Option<String>,
        rows: Vec<PinnedReciterRow>,
    },
    Unavailable,
    Unset,
}

/// Resolved `RecentlyPlayedWidget` shelf (`ContentResolvers.recentShelf`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecentlyPlayedWidgetShelf {
    pub tracks: Vec<WidgetTrack>,
    pub is_suggestion: bool,
}

/// Resolved `LibraryShelfWidget` state (`ContentResolvers.library`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", rename_all = "camelCase")]
pub enum LibraryShelfWidgetState {
    Downloads {
        items: Vec<WidgetShelfItem>,
        count: usize,
        deep_link: String,
    },
    Playlist {
        playlist: WidgetPlaylist,
        deep_link: String,
    },
    PlaylistUnavailable {
        deep_link: String,
    },
    NoContent {
        deep_link: String,
    },
}

/// Control Center `PlaybackControl` toggle state.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackControlSnapshot {
    pub is_playing: bool,
    pub has_track: bool,
    pub surah_name: Option<String>,
    pub reciter_name: Option<String>,
}

/// Control Center `PlaySurahControl` button state (defaults to Al-Kahf, surah 18).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaySurahControlSnapshot {
    pub surah_id: u16,
    pub surah_name: String,
    pub default_reciter_id: Option<String>,
    pub default_reciter_name: Option<String>,
}

/// Bundle of both iOS 18 ControlWidgets.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ControlWidgetsBundle {
    pub playback_control: PlaybackControlSnapshot,
    pub play_surah_control: PlaySurahControlSnapshot,
}

/// Current ayah subtitle rendered inside `NowPlayingLiveActivity`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NowPlayingActivityAyah {
    pub number: u16,
    pub count: u16,
    pub text: String,
}

/// Exact mirror of `NowPlayingActivityState.swift` & `modules/bayaan-widgets/src/liveActivity.ts`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NowPlayingActivityState {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_name: String,
    pub artwork_file: Option<String>,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
    pub anchor_at: i64,
    pub ayah: Option<NowPlayingActivityAyah>,
    pub deep_link: String,
}

/// Exact mirror of `AdhkarSessionActivityState.swift` & `modules/bayaan-widgets/src/adhkarActivity.ts`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AdhkarSessionActivityState {
    pub list_title: String,
    pub preview: String,
    pub position: u32,
    pub total: u32,
    pub is_playing: bool,
    pub deep_link: String,
}

/// Bundle of both Live Activity content states.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LiveActivitiesBundle {
    pub now_playing: Option<NowPlayingActivityState>,
    pub adhkar_session: Option<AdhkarSessionActivityState>,
}

/// Deterministic situational bundle resolved from `LocalTimeContext`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSituationalBundle {
    pub local_ymd: String,
    pub surah_of_the_day: u16,
    pub ayah_of_the_day: Option<AyahOfTheDayState>,
    pub bedtime: BedtimeWidgetState,
    pub spotlight_reciter: Option<WidgetSpotlightReciter>,
    pub adhkar: AdhkarWidgetState,
    pub bayaan_now: BayaanNowWidgetState,
    pub recently_played: RecentlyPlayedWidgetShelf,
    pub default_library_shelf: LibraryShelfWidgetState,
    pub default_pinned_reciter: PinnedReciterWidgetState,
    pub quick_surah_ids: [u16; 4],
}

/// Complete portable widget payload covering all 14 iOS widgets, all 12 Android Glance widgets,
/// all 5 configuration activities, both ControlWidgets, and both Live Activities (`IR-AND-003`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompleteWidgetBundleSnapshot {
    pub snapshot: WidgetSnapshotDocument,
    pub content: WidgetContentDocument,
    pub catalog: WidgetCatalogDocument,
    pub situational: WidgetSituationalBundle,
    pub controls: ControlWidgetsBundle,
    pub live_activities: LiveActivitiesBundle,
}
