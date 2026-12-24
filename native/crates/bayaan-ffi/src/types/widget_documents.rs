//! The snapshot, content and catalog documents that widgets read.

use std::collections::HashMap;

use bayaan_content::widget_car_planner::{
    WidgetAdhkarPlayback, WidgetAmbientSound, WidgetArtworkRequests, WidgetCatalogDhikr,
    WidgetCatalogDocument, WidgetCatalogReciter, WidgetCommand, WidgetCommandDrainPlan,
    WidgetContentDocument, WidgetKind, WidgetLastRead, WidgetLibrarySourceOption, WidgetNowPlaying,
    WidgetPendingEvent, WidgetPlaylist, WidgetReciter, WidgetShelfItem, WidgetSnapshotDocument,
    WidgetSpotlightReciter, WidgetTasbeehEntry, WidgetThemeMode, WidgetTrack,
};

use super::clamp_u32;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetAmbientSound {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl From<WidgetAmbientSound> for FfiWidgetAmbientSound {
    fn from(s: WidgetAmbientSound) -> Self {
        match s {
            WidgetAmbientSound::Rain => Self::Rain,
            WidgetAmbientSound::Forest => Self::Forest,
            WidgetAmbientSound::Ocean => Self::Ocean,
            WidgetAmbientSound::Stream => Self::Stream,
            WidgetAmbientSound::Thunder => Self::Thunder,
            WidgetAmbientSound::Fireplace => Self::Fireplace,
            WidgetAmbientSound::Wind => Self::Wind,
        }
    }
}

impl From<FfiWidgetAmbientSound> for WidgetAmbientSound {
    fn from(s: FfiWidgetAmbientSound) -> Self {
        match s {
            FfiWidgetAmbientSound::Rain => Self::Rain,
            FfiWidgetAmbientSound::Forest => Self::Forest,
            FfiWidgetAmbientSound::Ocean => Self::Ocean,
            FfiWidgetAmbientSound::Stream => Self::Stream,
            FfiWidgetAmbientSound::Thunder => Self::Thunder,
            FfiWidgetAmbientSound::Fireplace => Self::Fireplace,
            FfiWidgetAmbientSound::Wind => Self::Wind,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiWidgetCommand {
    SetPlayback {
        playing: bool,
    },
    PlayTrack {
        surah_id: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        ayah: Option<u16>,
    },
    PlayReciter {
        reciter_id: String,
    },
    PlayPlaylist {
        playlist_id: String,
        item_id: Option<String>,
    },
    StartBedtime {
        surah_id: u16,
        reciter_id: Option<String>,
        sleep_minutes: u32,
        ambient: Option<FfiWidgetAmbientSound>,
    },
    PlayAdhkar {
        super_id: String,
        dhikr_id: Option<String>,
    },
    SetAdhkarPlayback {
        playing: bool,
    },
}

impl From<WidgetCommand> for FfiWidgetCommand {
    fn from(c: WidgetCommand) -> Self {
        match c {
            WidgetCommand::SetPlayback { playing } => Self::SetPlayback { playing },
            WidgetCommand::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            } => Self::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            },
            WidgetCommand::PlayReciter { reciter_id } => Self::PlayReciter { reciter_id },
            WidgetCommand::PlayPlaylist {
                playlist_id,
                item_id,
            } => Self::PlayPlaylist {
                playlist_id,
                item_id,
            },
            WidgetCommand::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient,
            } => Self::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient: ambient.map(Into::into),
            },
            WidgetCommand::PlayAdhkar { super_id, dhikr_id } => {
                Self::PlayAdhkar { super_id, dhikr_id }
            }
            WidgetCommand::SetAdhkarPlayback { playing } => Self::SetAdhkarPlayback { playing },
        }
    }
}

impl From<FfiWidgetCommand> for WidgetCommand {
    fn from(c: FfiWidgetCommand) -> Self {
        match c {
            FfiWidgetCommand::SetPlayback { playing } => Self::SetPlayback { playing },
            FfiWidgetCommand::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            } => Self::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            },
            FfiWidgetCommand::PlayReciter { reciter_id } => Self::PlayReciter { reciter_id },
            FfiWidgetCommand::PlayPlaylist {
                playlist_id,
                item_id,
            } => Self::PlayPlaylist {
                playlist_id,
                item_id,
            },
            FfiWidgetCommand::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient,
            } => Self::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient: ambient.map(Into::into),
            },
            FfiWidgetCommand::PlayAdhkar { super_id, dhikr_id } => {
                Self::PlayAdhkar { super_id, dhikr_id }
            }
            FfiWidgetCommand::SetAdhkarPlayback { playing } => Self::SetAdhkarPlayback { playing },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCommandDrainPlan {
    pub commands: Vec<FfiWidgetCommand>,
    pub handled_through_ms: i64,
    pub stale_dropped: u32,
    pub force_continue_listening_reload: bool,
}

impl From<WidgetCommandDrainPlan> for FfiWidgetCommandDrainPlan {
    fn from(p: WidgetCommandDrainPlan) -> Self {
        Self {
            commands: p.commands.into_iter().map(Into::into).collect(),
            handled_through_ms: p.handled_through_ms,
            stale_dropped: clamp_u32(p.stale_dropped),
            force_continue_listening_reload: p.force_continue_listening_reload,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetKind {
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

impl From<WidgetKind> for FfiWidgetKind {
    fn from(k: WidgetKind) -> Self {
        match k {
            WidgetKind::ContinueListening => Self::ContinueListening,
            WidgetKind::ContinueReading => Self::ContinueReading,
            WidgetKind::QuickSurah => Self::QuickSurah,
            WidgetKind::PinnedReciter => Self::PinnedReciter,
            WidgetKind::AyahOfTheDay => Self::AyahOfTheDay,
            WidgetKind::Tasbeeh => Self::Tasbeeh,
            WidgetKind::ListeningAccessory => Self::ListeningAccessory,
            WidgetKind::VerseOfTheDayAccessory => Self::VerseOfTheDayAccessory,
            WidgetKind::RecentlyPlayed => Self::RecentlyPlayed,
            WidgetKind::LibraryShelf => Self::LibraryShelf,
            WidgetKind::Bedtime => Self::Bedtime,
            WidgetKind::ReciterSpotlight => Self::ReciterSpotlight,
            WidgetKind::Adhkar => Self::Adhkar,
            WidgetKind::BayaanNow => Self::BayaanNow,
        }
    }
}

impl From<FfiWidgetKind> for WidgetKind {
    fn from(k: FfiWidgetKind) -> Self {
        match k {
            FfiWidgetKind::ContinueListening => Self::ContinueListening,
            FfiWidgetKind::ContinueReading => Self::ContinueReading,
            FfiWidgetKind::QuickSurah => Self::QuickSurah,
            FfiWidgetKind::PinnedReciter => Self::PinnedReciter,
            FfiWidgetKind::AyahOfTheDay => Self::AyahOfTheDay,
            FfiWidgetKind::Tasbeeh => Self::Tasbeeh,
            FfiWidgetKind::ListeningAccessory => Self::ListeningAccessory,
            FfiWidgetKind::VerseOfTheDayAccessory => Self::VerseOfTheDayAccessory,
            FfiWidgetKind::RecentlyPlayed => Self::RecentlyPlayed,
            FfiWidgetKind::LibraryShelf => Self::LibraryShelf,
            FfiWidgetKind::Bedtime => Self::Bedtime,
            FfiWidgetKind::ReciterSpotlight => Self::ReciterSpotlight,
            FfiWidgetKind::Adhkar => Self::Adhkar,
            FfiWidgetKind::BayaanNow => Self::BayaanNow,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetThemeMode {
    Light,
    Dark,
    System,
}

impl From<WidgetThemeMode> for FfiWidgetThemeMode {
    fn from(t: WidgetThemeMode) -> Self {
        match t {
            WidgetThemeMode::Light => Self::Light,
            WidgetThemeMode::Dark => Self::Dark,
            WidgetThemeMode::System => Self::System,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetTrack {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub artwork_file: Option<String>,
    pub is_user_upload: bool,
}

impl From<WidgetTrack> for FfiWidgetTrack {
    fn from(t: WidgetTrack) -> Self {
        Self {
            surah_id: t.surah_id,
            surah_name: t.surah_name,
            reciter_id: t.reciter_id,
            reciter_name: t.reciter_name,
            rewayat_id: t.rewayat_id,
            artwork_file: t.artwork_file,
            is_user_upload: t.is_user_upload,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: Option<String>,
}

impl From<WidgetReciter> for FfiWidgetReciter {
    fn from(r: WidgetReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            artwork_file: r.artwork_file,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWidgetNowPlaying {
    pub track: FfiWidgetTrack,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
}

impl From<WidgetNowPlaying> for FfiWidgetNowPlaying {
    fn from(n: WidgetNowPlaying) -> Self {
        Self {
            track: n.track.into(),
            is_playing: n.is_playing,
            position_sec: n.position_sec,
            duration_sec: n.duration_sec,
            rate: n.rate,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetLastRead {
    pub page: u16,
    pub surah_id: u16,
    pub surah_name: String,
    pub juz: u8,
    pub opening_text: String,
}

impl From<WidgetLastRead> for FfiWidgetLastRead {
    fn from(l: WidgetLastRead) -> Self {
        Self {
            page: l.page,
            surah_id: l.surah_id,
            surah_name: l.surah_name,
            juz: l.juz,
            opening_text: l.opening_text,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetTasbeehEntry {
    pub count: u32,
    pub target: u32,
    pub day: String,
}

impl From<WidgetTasbeehEntry> for FfiWidgetTasbeehEntry {
    fn from(e: WidgetTasbeehEntry) -> Self {
        Self {
            count: e.count,
            target: e.target,
            day: e.day,
        }
    }
}

impl From<FfiWidgetTasbeehEntry> for WidgetTasbeehEntry {
    fn from(e: FfiWidgetTasbeehEntry) -> Self {
        Self {
            count: e.count,
            target: e.target,
            day: e.day,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarPlayback {
    pub super_id: String,
    pub dhikr_id: String,
    pub is_playing: bool,
}

impl From<WidgetAdhkarPlayback> for FfiWidgetAdhkarPlayback {
    fn from(a: WidgetAdhkarPlayback) -> Self {
        Self {
            super_id: a.super_id,
            dhikr_id: a.dhikr_id,
            is_playing: a.is_playing,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWidgetSnapshotDocument {
    pub version: u32,
    pub generated_at: i64,
    pub theme: FfiWidgetThemeMode,
    pub now_playing: Option<FfiWidgetNowPlaying>,
    pub up_next: Vec<FfiWidgetTrack>,
    pub recent: Vec<FfiWidgetTrack>,
    pub default_reciter: Option<FfiWidgetReciter>,
    pub reciter_recents: HashMap<String, Vec<FfiWidgetTrack>>,
    pub last_read: Option<FfiWidgetLastRead>,
    pub tasbeeh: HashMap<String, FfiWidgetTasbeehEntry>,
    pub adhkar: Option<FfiWidgetAdhkarPlayback>,
}

impl From<WidgetSnapshotDocument> for FfiWidgetSnapshotDocument {
    fn from(d: WidgetSnapshotDocument) -> Self {
        Self {
            version: d.version,
            generated_at: d.generated_at,
            theme: d.theme.into(),
            now_playing: d.now_playing.map(Into::into),
            up_next: d.up_next.into_iter().map(Into::into).collect(),
            recent: d.recent.into_iter().map(Into::into).collect(),
            default_reciter: d.default_reciter.map(Into::into),
            reciter_recents: d
                .reciter_recents
                .into_iter()
                .map(|(k, v)| (k, v.into_iter().map(Into::into).collect()))
                .collect(),
            last_read: d.last_read.map(Into::into),
            tasbeeh: d.tasbeeh.into_iter().map(|(k, v)| (k, v.into())).collect(),
            adhkar: d.adhkar.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetShelfItem {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub item_id: Option<String>,
}

impl From<WidgetShelfItem> for FfiWidgetShelfItem {
    fn from(i: WidgetShelfItem) -> Self {
        Self {
            surah_id: i.surah_id,
            surah_name: i.surah_name,
            reciter_id: i.reciter_id,
            reciter_name: i.reciter_name,
            rewayat_id: i.rewayat_id,
            item_id: i.item_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetPlaylist {
    pub id: String,
    pub name: String,
    pub item_count: u32,
    pub items: Vec<FfiWidgetShelfItem>,
}

impl From<WidgetPlaylist> for FfiWidgetPlaylist {
    fn from(p: WidgetPlaylist) -> Self {
        Self {
            id: p.id,
            name: p.name,
            item_count: clamp_u32(p.item_count),
            items: p.items.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetSpotlightReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
    pub surah_ids: Vec<u16>,
}

impl From<WidgetSpotlightReciter> for FfiWidgetSpotlightReciter {
    fn from(s: WidgetSpotlightReciter) -> Self {
        Self {
            id: s.id,
            name: s.name,
            artwork_file: s.artwork_file,
            surah_ids: s.surah_ids,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetContentDocument {
    pub version: u32,
    pub generated_at: i64,
    pub downloads: Vec<FfiWidgetShelfItem>,
    pub download_count: u32,
    pub playlists: Vec<FfiWidgetPlaylist>,
    pub spotlight: Vec<FfiWidgetSpotlightReciter>,
    pub sleep_timer_ends_at: Option<i64>,
}

impl From<WidgetContentDocument> for FfiWidgetContentDocument {
    fn from(c: WidgetContentDocument) -> Self {
        Self {
            version: c.version,
            generated_at: c.generated_at,
            downloads: c.downloads.into_iter().map(Into::into).collect(),
            download_count: clamp_u32(c.download_count),
            playlists: c.playlists.into_iter().map(Into::into).collect(),
            spotlight: c.spotlight.into_iter().map(Into::into).collect(),
            sleep_timer_ends_at: c.sleep_timer_ends_at,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCatalogReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
}

impl From<WidgetCatalogReciter> for FfiWidgetCatalogReciter {
    fn from(r: WidgetCatalogReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            artwork_file: r.artwork_file,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCatalogDhikr {
    pub id: String,
    pub arabic: String,
    pub translation: Option<String>,
    pub repeat_count: u32,
}

impl From<WidgetCatalogDhikr> for FfiWidgetCatalogDhikr {
    fn from(d: WidgetCatalogDhikr) -> Self {
        Self {
            id: d.id,
            arabic: d.arabic,
            translation: d.translation,
            repeat_count: d.repeat_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetLibrarySourceOption {
    pub id: String,
    pub title: String,
}

impl From<WidgetLibrarySourceOption> for FfiWidgetLibrarySourceOption {
    fn from(o: WidgetLibrarySourceOption) -> Self {
        Self {
            id: o.id,
            title: o.title,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCatalogDocument {
    pub version: u32,
    pub reciters: Vec<FfiWidgetCatalogReciter>,
    pub adhkar: Vec<FfiWidgetCatalogDhikr>,
    pub surah_defaults: Vec<u16>,
    pub sleep_minute_options: Vec<u32>,
    pub ambient_options: Vec<String>,
    pub library_sources: Vec<FfiWidgetLibrarySourceOption>,
}

impl From<WidgetCatalogDocument> for FfiWidgetCatalogDocument {
    fn from(c: WidgetCatalogDocument) -> Self {
        Self {
            version: c.version,
            reciters: c.reciters.into_iter().map(Into::into).collect(),
            adhkar: c.adhkar.into_iter().map(Into::into).collect(),
            surah_defaults: c.surah_defaults.to_vec(),
            sleep_minute_options: c.sleep_minute_options.to_vec(),
            ambient_options: c.ambient_options,
            library_sources: c.library_sources.into_iter().map(Into::into).collect(),
        }
    }
}

/// Optional platform-supplied context passed into `build_widget_snapshot_with_options`
/// (`M9-M2`, `M9-m3`) so widget artwork cache hits, configured ControlWidget surah, and
/// feature flags flow directly into `snapshot.json` without Swift JSON re-serialization.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetSnapshotOptions {
    #[uniffi(default = [])]
    pub cached_surah_artwork_ids: Vec<u16>,
    #[uniffi(default = [])]
    pub cached_reciter_artwork_ids: Vec<String>,
    #[uniffi(default = None)]
    pub configured_play_surah_control_id: Option<u16>,
    #[uniffi(default = None)]
    pub adhkar_feature_enabled: Option<bool>,
    #[uniffi(default = None)]
    pub bedtime_feature_enabled: Option<bool>,
    #[uniffi(default = None)]
    pub last_read_opening_text_override: Option<String>,
}

/// Parsed `widgets.artworkRequests` payload (`M9-M2`).
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetArtworkRequests {
    pub surah_ids: Vec<u16>,
    pub reciter_ids: Vec<String>,
}

impl From<WidgetArtworkRequests> for FfiWidgetArtworkRequests {
    fn from(r: WidgetArtworkRequests) -> Self {
        Self {
            surah_ids: r.surah_ids,
            reciter_ids: r.reciter_ids,
        }
    }
}

/// One parsed analytics event from `widgets.pendingEvents` (`M9-M2`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetPendingEvent {
    pub name: String,
    pub props_json: String,
    pub completed_at_ms: Option<i64>,
}

impl From<WidgetPendingEvent> for FfiWidgetPendingEvent {
    fn from(e: WidgetPendingEvent) -> Self {
        Self {
            name: e.name,
            props_json: e.props_json,
            completed_at_ms: e.completed_at_ms,
        }
    }
}
