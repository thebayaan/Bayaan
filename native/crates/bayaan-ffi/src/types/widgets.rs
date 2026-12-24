//! State of each home screen widget, control and Live Activity.

use bayaan_content::widget_car_planner::{
    AdhkarSessionActivityState, AdhkarWidgetState, AyahOfTheDayState, BayaanNowWidgetState,
    BedtimeWidgetConfig, BedtimeWidgetState, CompleteWidgetBundleSnapshot, ControlWidgetsBundle,
    LibraryShelfWidgetState, LiveActivitiesBundle, NowPlayingActivityAyah, NowPlayingActivityState,
    PinnedReciterRow, PinnedReciterWidgetState, PlaySurahControlSnapshot, PlaybackControlSnapshot,
    RecentlyPlayedWidgetShelf, StaticAyahEntry, TasbeehReconciliationReport,
    WidgetAdhkarPeriodKind, WidgetAdhkarSessionAction, WidgetAdhkarSessionCompletion,
    WidgetAdhkarSessionState, WidgetBayaanNowMode, WidgetCoverageReport, WidgetSituationalBundle,
};

use super::{
    FfiWidgetAmbientSound, FfiWidgetCatalogDocument, FfiWidgetContentDocument, FfiWidgetKind,
    FfiWidgetPlaylist, FfiWidgetShelfItem, FfiWidgetSnapshotDocument, FfiWidgetSpotlightReciter,
    FfiWidgetTrack, clamp_u32,
};

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStaticAyahEntry {
    pub key: String,
    pub surah_id: u16,
    pub ayah: u16,
    pub surah_name: String,
    pub arabic: String,
    pub translation: String,
}

impl From<StaticAyahEntry> for FfiStaticAyahEntry {
    fn from(e: StaticAyahEntry) -> Self {
        Self {
            key: e.key,
            surah_id: e.surah_id,
            ayah: e.ayah,
            surah_name: e.surah_name,
            arabic: e.arabic,
            translation: e.translation,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAyahOfTheDayState {
    pub ayah: FfiStaticAyahEntry,
    pub reference: String,
    pub deep_link: String,
}

impl From<AyahOfTheDayState> for FfiAyahOfTheDayState {
    fn from(a: AyahOfTheDayState) -> Self {
        Self {
            ayah: a.ayah.into(),
            reference: a.reference,
            deep_link: a.deep_link,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetAdhkarPeriodKind {
    Morning,
    Evening,
}

impl From<WidgetAdhkarPeriodKind> for FfiWidgetAdhkarPeriodKind {
    fn from(p: WidgetAdhkarPeriodKind) -> Self {
        match p {
            WidgetAdhkarPeriodKind::Morning => Self::Morning,
            WidgetAdhkarPeriodKind::Evening => Self::Evening,
        }
    }
}

impl From<FfiWidgetAdhkarPeriodKind> for WidgetAdhkarPeriodKind {
    fn from(p: FfiWidgetAdhkarPeriodKind) -> Self {
        match p {
            FfiWidgetAdhkarPeriodKind::Morning => Self::Morning,
            FfiWidgetAdhkarPeriodKind::Evening => Self::Evening,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetBayaanNowMode {
    Listening,
    MorningAdhkar,
    EveningAdhkar,
    Bedtime,
}

impl From<WidgetBayaanNowMode> for FfiWidgetBayaanNowMode {
    fn from(m: WidgetBayaanNowMode) -> Self {
        match m {
            WidgetBayaanNowMode::Listening => Self::Listening,
            WidgetBayaanNowMode::MorningAdhkar => Self::MorningAdhkar,
            WidgetBayaanNowMode::EveningAdhkar => Self::EveningAdhkar,
            WidgetBayaanNowMode::Bedtime => Self::Bedtime,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiBedtimeWidgetConfig {
    pub surah_id: u16,
    pub reciter_id: Option<String>,
    pub reciter_name: Option<String>,
    pub sleep_minutes: u32,
    pub ambient: Option<FfiWidgetAmbientSound>,
}

impl From<BedtimeWidgetConfig> for FfiBedtimeWidgetConfig {
    fn from(c: BedtimeWidgetConfig) -> Self {
        Self {
            surah_id: c.surah_id,
            reciter_id: c.reciter_id,
            reciter_name: c.reciter_name,
            sleep_minutes: c.sleep_minutes,
            ambient: c.ambient.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiBedtimeWidgetState {
    pub config: FfiBedtimeWidgetConfig,
    pub surah_name: String,
    pub sleep_timer_active: bool,
    pub sleep_timer_ends_at_ms: Option<i64>,
    pub relevance: f32,
}

impl From<BedtimeWidgetState> for FfiBedtimeWidgetState {
    fn from(b: BedtimeWidgetState) -> Self {
        Self {
            config: b.config.into(),
            surah_name: b.surah_name,
            sleep_timer_active: b.sleep_timer_active,
            sleep_timer_ends_at_ms: b.sleep_timer_ends_at_ms,
            relevance: b.relevance,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarSessionState {
    pub period: FfiWidgetAdhkarPeriodKind,
    pub day: String,
    pub index: u32,
    pub remaining: u32,
    pub completed: bool,
    pub started_at_ms: Option<i64>,
}

impl From<WidgetAdhkarSessionState> for FfiWidgetAdhkarSessionState {
    fn from(s: WidgetAdhkarSessionState) -> Self {
        Self {
            period: s.period.into(),
            day: s.day,
            index: clamp_u32(s.index),
            remaining: s.remaining,
            completed: s.completed,
            started_at_ms: s.started_at_ms,
        }
    }
}

impl From<FfiWidgetAdhkarSessionState> for WidgetAdhkarSessionState {
    fn from(s: FfiWidgetAdhkarSessionState) -> Self {
        Self {
            period: s.period.into(),
            day: s.day,
            index: s.index as usize,
            remaining: s.remaining,
            completed: s.completed,
            started_at_ms: s.started_at_ms,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetAdhkarSessionAction {
    Next,
    Prev,
    Count,
    Restart,
}

impl From<FfiWidgetAdhkarSessionAction> for WidgetAdhkarSessionAction {
    fn from(a: FfiWidgetAdhkarSessionAction) -> Self {
        match a {
            FfiWidgetAdhkarSessionAction::Next => Self::Next,
            FfiWidgetAdhkarSessionAction::Prev => Self::Prev,
            FfiWidgetAdhkarSessionAction::Count => Self::Count,
            FfiWidgetAdhkarSessionAction::Restart => Self::Restart,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarSessionCompletion {
    pub category: String,
    pub duration_ms: i64,
    pub dhikr_count: u32,
    pub completed_at_ms: i64,
}

impl From<WidgetAdhkarSessionCompletion> for FfiWidgetAdhkarSessionCompletion {
    fn from(c: WidgetAdhkarSessionCompletion) -> Self {
        Self {
            category: c.category,
            duration_ms: c.duration_ms,
            dhikr_count: clamp_u32(c.dhikr_count),
            completed_at_ms: c.completed_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarSessionStep {
    pub state: FfiWidgetAdhkarSessionState,
    pub completion: Option<FfiWidgetAdhkarSessionCompletion>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAdhkarWidgetState {
    pub period: FfiWidgetAdhkarPeriodKind,
    pub super_id: String,
    pub session_day: String,
    pub relevance: f32,
    pub small_deep_link: String,
    pub session_deep_link: String,
}

impl From<AdhkarWidgetState> for FfiAdhkarWidgetState {
    fn from(s: AdhkarWidgetState) -> Self {
        Self {
            period: s.period.into(),
            super_id: s.super_id,
            session_day: s.session_day,
            relevance: s.relevance,
            small_deep_link: s.small_deep_link,
            session_deep_link: s.session_deep_link,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiBayaanNowWidgetState {
    pub mode: FfiWidgetBayaanNowMode,
    pub relevance: f32,
    pub next_boundary_minutes: u32,
}

impl From<BayaanNowWidgetState> for FfiBayaanNowWidgetState {
    fn from(s: BayaanNowWidgetState) -> Self {
        Self {
            mode: s.mode.into(),
            relevance: s.relevance,
            next_boundary_minutes: s.next_boundary_minutes,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPinnedReciterRow {
    pub surah_id: u16,
    pub rewayat_id: Option<String>,
}

impl From<PinnedReciterRow> for FfiPinnedReciterRow {
    fn from(r: PinnedReciterRow) -> Self {
        Self {
            surah_id: r.surah_id,
            rewayat_id: r.rewayat_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiPinnedReciterWidgetState {
    Ready {
        id: String,
        name: String,
        artwork_file: Option<String>,
        rows: Vec<FfiPinnedReciterRow>,
    },
    Unavailable,
    Unset,
}

impl From<PinnedReciterWidgetState> for FfiPinnedReciterWidgetState {
    fn from(s: PinnedReciterWidgetState) -> Self {
        match s {
            PinnedReciterWidgetState::Ready {
                id,
                name,
                artwork_file,
                rows,
            } => Self::Ready {
                id,
                name,
                artwork_file,
                rows: rows.into_iter().map(Into::into).collect(),
            },
            PinnedReciterWidgetState::Unavailable => Self::Unavailable,
            PinnedReciterWidgetState::Unset => Self::Unset,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRecentlyPlayedWidgetShelf {
    pub tracks: Vec<FfiWidgetTrack>,
    pub is_suggestion: bool,
}

impl From<RecentlyPlayedWidgetShelf> for FfiRecentlyPlayedWidgetShelf {
    fn from(s: RecentlyPlayedWidgetShelf) -> Self {
        Self {
            tracks: s.tracks.into_iter().map(Into::into).collect(),
            is_suggestion: s.is_suggestion,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLibraryShelfWidgetState {
    Downloads {
        items: Vec<FfiWidgetShelfItem>,
        count: u32,
        deep_link: String,
    },
    Playlist {
        playlist: FfiWidgetPlaylist,
        deep_link: String,
    },
    PlaylistUnavailable {
        deep_link: String,
    },
    NoContent {
        deep_link: String,
    },
}

impl From<LibraryShelfWidgetState> for FfiLibraryShelfWidgetState {
    fn from(s: LibraryShelfWidgetState) -> Self {
        match s {
            LibraryShelfWidgetState::Downloads {
                items,
                count,
                deep_link,
            } => Self::Downloads {
                items: items.into_iter().map(Into::into).collect(),
                count: clamp_u32(count),
                deep_link,
            },
            LibraryShelfWidgetState::Playlist {
                playlist,
                deep_link,
            } => Self::Playlist {
                playlist: playlist.into(),
                deep_link,
            },
            LibraryShelfWidgetState::PlaylistUnavailable { deep_link } => {
                Self::PlaylistUnavailable { deep_link }
            }
            LibraryShelfWidgetState::NoContent { deep_link } => Self::NoContent { deep_link },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPlaybackControlSnapshot {
    pub is_playing: bool,
    pub has_track: bool,
    pub surah_name: Option<String>,
    pub reciter_name: Option<String>,
}

impl From<PlaybackControlSnapshot> for FfiPlaybackControlSnapshot {
    fn from(c: PlaybackControlSnapshot) -> Self {
        Self {
            is_playing: c.is_playing,
            has_track: c.has_track,
            surah_name: c.surah_name,
            reciter_name: c.reciter_name,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPlaySurahControlSnapshot {
    pub surah_id: u16,
    pub surah_name: String,
    pub default_reciter_id: Option<String>,
    pub default_reciter_name: Option<String>,
}

impl From<PlaySurahControlSnapshot> for FfiPlaySurahControlSnapshot {
    fn from(c: PlaySurahControlSnapshot) -> Self {
        Self {
            surah_id: c.surah_id,
            surah_name: c.surah_name,
            default_reciter_id: c.default_reciter_id,
            default_reciter_name: c.default_reciter_name,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiControlWidgetsBundle {
    pub playback_control: FfiPlaybackControlSnapshot,
    pub play_surah_control: FfiPlaySurahControlSnapshot,
}

impl From<ControlWidgetsBundle> for FfiControlWidgetsBundle {
    fn from(c: ControlWidgetsBundle) -> Self {
        Self {
            playback_control: c.playback_control.into(),
            play_surah_control: c.play_surah_control.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiNowPlayingActivityAyah {
    pub number: u16,
    pub count: u16,
    pub text: String,
}

impl From<NowPlayingActivityAyah> for FfiNowPlayingActivityAyah {
    fn from(a: NowPlayingActivityAyah) -> Self {
        Self {
            number: a.number,
            count: a.count,
            text: a.text,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiNowPlayingActivityState {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_name: String,
    pub artwork_file: Option<String>,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
    pub anchor_at: i64,
    pub ayah: Option<FfiNowPlayingActivityAyah>,
    pub deep_link: String,
}

impl From<NowPlayingActivityState> for FfiNowPlayingActivityState {
    fn from(s: NowPlayingActivityState) -> Self {
        Self {
            surah_id: s.surah_id,
            surah_name: s.surah_name,
            reciter_name: s.reciter_name,
            artwork_file: s.artwork_file,
            is_playing: s.is_playing,
            position_sec: s.position_sec,
            duration_sec: s.duration_sec,
            rate: s.rate,
            anchor_at: s.anchor_at,
            ayah: s.ayah.map(Into::into),
            deep_link: s.deep_link,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarSessionActivityState {
    pub list_title: String,
    pub preview: String,
    pub position: u32,
    pub total: u32,
    pub is_playing: bool,
    pub deep_link: String,
}

impl From<AdhkarSessionActivityState> for FfiAdhkarSessionActivityState {
    fn from(s: AdhkarSessionActivityState) -> Self {
        Self {
            list_title: s.list_title,
            preview: s.preview,
            position: s.position,
            total: s.total,
            is_playing: s.is_playing,
            deep_link: s.deep_link,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiLiveActivitiesBundle {
    pub now_playing: Option<FfiNowPlayingActivityState>,
    pub adhkar_session: Option<FfiAdhkarSessionActivityState>,
}

impl From<LiveActivitiesBundle> for FfiLiveActivitiesBundle {
    fn from(b: LiveActivitiesBundle) -> Self {
        Self {
            now_playing: b.now_playing.map(Into::into),
            adhkar_session: b.adhkar_session.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWidgetSituationalBundle {
    pub local_ymd: String,
    pub surah_of_the_day: u16,
    pub ayah_of_the_day: Option<FfiAyahOfTheDayState>,
    pub bedtime: FfiBedtimeWidgetState,
    pub spotlight_reciter: Option<FfiWidgetSpotlightReciter>,
    pub adhkar: FfiAdhkarWidgetState,
    pub bayaan_now: FfiBayaanNowWidgetState,
    pub recently_played: FfiRecentlyPlayedWidgetShelf,
    pub default_library_shelf: FfiLibraryShelfWidgetState,
    pub default_pinned_reciter: FfiPinnedReciterWidgetState,
    pub quick_surah_ids: Vec<u16>,
}

impl From<WidgetSituationalBundle> for FfiWidgetSituationalBundle {
    fn from(s: WidgetSituationalBundle) -> Self {
        Self {
            local_ymd: s.local_ymd,
            surah_of_the_day: s.surah_of_the_day,
            ayah_of_the_day: s.ayah_of_the_day.map(Into::into),
            bedtime: s.bedtime.into(),
            spotlight_reciter: s.spotlight_reciter.map(Into::into),
            adhkar: s.adhkar.into(),
            bayaan_now: s.bayaan_now.into(),
            recently_played: s.recently_played.into(),
            default_library_shelf: s.default_library_shelf.into(),
            default_pinned_reciter: s.default_pinned_reciter.into(),
            quick_surah_ids: s.quick_surah_ids.to_vec(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCompleteWidgetBundle {
    pub snapshot: FfiWidgetSnapshotDocument,
    pub content: FfiWidgetContentDocument,
    pub catalog: FfiWidgetCatalogDocument,
    pub situational: FfiWidgetSituationalBundle,
    pub controls: FfiControlWidgetsBundle,
    pub live_activities: FfiLiveActivitiesBundle,
}

impl From<CompleteWidgetBundleSnapshot> for FfiCompleteWidgetBundle {
    fn from(b: CompleteWidgetBundleSnapshot) -> Self {
        Self {
            snapshot: b.snapshot.into(),
            content: b.content.into(),
            catalog: b.catalog.into(),
            situational: b.situational.into(),
            controls: b.controls.into(),
            live_activities: b.live_activities.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetReloadCascadePlan {
    pub widgets: Vec<FfiWidgetKind>,
    pub control_widgets: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCoverageReport {
    pub ios_widgets_covered: Vec<FfiWidgetKind>,
    pub android_glance_widgets_covered: Vec<FfiWidgetKind>,
    pub configurable_widgets_covered: Vec<FfiWidgetKind>,
    pub ios_control_widgets_covered: Vec<String>,
    pub ios_live_activities_covered: Vec<String>,
    pub errors: Vec<String>,
    pub is_complete: bool,
}

impl From<WidgetCoverageReport> for FfiWidgetCoverageReport {
    fn from(r: WidgetCoverageReport) -> Self {
        let is_complete = r.is_complete();
        Self {
            ios_widgets_covered: r
                .ios_widget_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            android_glance_widgets_covered: r
                .android_glance_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            configurable_widgets_covered: r
                .android_configure_activities_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            ios_control_widgets_covered: r
                .control_widgets_covered
                .into_iter()
                .map(|c| c.wire_kind().to_owned())
                .collect(),
            ios_live_activities_covered: r
                .live_activities_covered
                .into_iter()
                .map(|l| l.wire_kind().to_owned())
                .collect(),
            errors: r.errors,
            is_complete,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPlannedTasbeehOp {
    pub dhikr_key: String,
    pub reset: bool,
    pub increments: u32,
    pub target_count: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTasbeehReconciliationReport {
    pub local_ymd: String,
    pub applied_increments: u32,
    pub resets_applied: u32,
    pub stale_entries_dropped: u32,
    pub per_dhikr_ops: Vec<FfiPlannedTasbeehOp>,
}

impl From<TasbeehReconciliationReport> for FfiTasbeehReconciliationReport {
    fn from(r: TasbeehReconciliationReport) -> Self {
        Self {
            local_ymd: r.local_ymd,
            applied_increments: r.applied_increments,
            resets_applied: r.resets_applied,
            stale_entries_dropped: r.stale_entries_dropped,
            per_dhikr_ops: r
                .per_dhikr_ops
                .into_iter()
                .map(|(dhikr_key, op)| FfiPlannedTasbeehOp {
                    dhikr_key,
                    reset: op.reset,
                    increments: op.increments,
                    target_count: op.target_count,
                })
                .collect(),
        }
    }
}
