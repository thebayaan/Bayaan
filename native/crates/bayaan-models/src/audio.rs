use serde::{Deserialize, Serialize};

use crate::quran::RewayahId;

/// Recitation tempo / pedagogical style (mirrors `data/rewayat-slugs.json` `styles`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum RecitationStyle {
    Murattal,
    Mujawwad,
    Muallim,
    Hadr,
    Unknown,
}

impl RecitationStyle {
    /// Normalizes backend style strings (`"murattal 1"`, `"mojawwad"`, `"molim"`, etc.).
    pub fn from_raw(raw: &str) -> Self {
        let s = raw.trim().to_ascii_lowercase();
        if s.starts_with("murattal") || s == "4" {
            Self::Murattal
        } else if s.starts_with("mujawwad") || s.starts_with("mojawwad") {
            Self::Mujawwad
        } else if s.starts_with("muallim") || s.starts_with("moalim") || s.starts_with("molim") {
            Self::Muallim
        } else if s.starts_with("hadr") {
            Self::Hadr
        } else {
            Self::Unknown
        }
    }
}

/// One rewayah/style stream offered by a reciter (mirrors `reciters-fallback.json` `rewayat[]`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct ReciterRewayah {
    pub id: String,
    pub reciter_id: String,
    /// Raw API rewayah display name (e.g. `"Hafs A'n Assem"`).
    pub name: String,
    /// Mapped Mushaf `RewayahId` when one of the 8 Mushaf rewayat applies.
    pub rewayah_id: Option<RewayahId>,
    pub style: RecitationStyle,
    pub server_url: String,
    pub surah_total: u16,
    pub surah_list: Vec<u16>,
}

/// Reciter catalog entry (mirrors `data/reciters-fallback.json`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct Reciter {
    pub id: String,
    pub name: String,
    pub name_arabic: Option<String>,
    pub image_url: Option<String>,
    pub rewayat: Vec<ReciterRewayah>,
}

/// Mutually-arbitrated audio ownership channels across Bayaan.
///
/// Structurally eliminates React Native's multi-player lock-screen handover
/// bugs (#468, #503): a single Rust state machine arbitrates ownership across
/// `Main`, `Mushaf`, `Adhkar`, and `Ambient` channels and emits one authoritative
/// `LockScreenMetadata` snapshot to Media3 / `MPNowPlayingInfoCenter`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum AudioSourceKind {
    /// Primary surah / playlist recitation player.
    Main,
    /// Verse-synced Mushaf recitation player.
    Mushaf,
    /// Hisnul Muslim adhkar audio session.
    Adhkar,
    /// Background ambient soundscape (may duck or co-play depending on policy).
    Ambient,
}

/// Single playable audio item in a queue.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct AudioTrack {
    pub id: String,
    pub source: AudioSourceKind,
    pub title: String,
    pub subtitle: String,
    pub artist: String,
    pub url: String,
    pub local_path: Option<String>,
    pub artwork_url: Option<String>,
    pub duration_ms: Option<u64>,
    pub surah: Option<u16>,
    pub ayah: Option<u16>,
    pub reciter_id: Option<String>,
    pub rewayah_id: Option<String>,
}

/// Lifecycle state of the active audio engine.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum PlaybackStatus {
    Idle,
    Loading,
    Buffering,
    Playing,
    Paused,
    Ended,
    Error,
}

/// Queue / track repeat behavior.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum RepeatMode {
    Off,
    One,
    All,
    AyahRange,
}

/// Authoritative snapshot of Bayaan's audio state machine sent to Kotlin/Swift UI.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct PlaybackState {
    pub active_source: Option<AudioSourceKind>,
    pub status: PlaybackStatus,
    pub current_track: Option<AudioTrack>,
    pub position_ms: u64,
    pub duration_ms: u64,
    pub playback_rate: f32,
    pub repeat_mode: RepeatMode,
    pub queue_index: u32,
    pub queue_len: u32,
    pub error_message: Option<String>,
}

impl Default for PlaybackState {
    fn default() -> Self {
        Self {
            active_source: None,
            status: PlaybackStatus::Idle,
            current_track: None,
            position_ms: 0,
            duration_ms: 0,
            playback_rate: 1.0,
            repeat_mode: RepeatMode::Off,
            queue_index: 0,
            queue_len: 0,
            error_message: None,
        }
    }
}

/// Single authoritative payload pushed to Android Media3 `MediaMetadata` and iOS `MPNowPlayingInfoCenter`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Record)]
pub struct LockScreenMetadata {
    pub source: AudioSourceKind,
    pub title: String,
    pub artist: String,
    pub album: String,
    pub artwork_url: Option<String>,
    pub duration_ms: u64,
    pub position_ms: u64,
    pub is_playing: bool,
    pub playback_rate: f32,
    pub can_skip_next: bool,
    pub can_skip_previous: bool,
}

/// Deterministic command dispatched from native UI or OS media buttons into `bayaan-audio`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize, uniffi::Enum)]
pub enum PlayerCommand {
    Play,
    Pause,
    TogglePlayPause,
    Stop,
    SeekTo {
        position_ms: u64,
    },
    SkipNext,
    SkipPrevious,
    SetRate {
        rate: f32,
    },
    SetRepeatMode {
        mode: RepeatMode,
    },
    LoadQueue {
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: u32,
        auto_play: bool,
    },
    ActivateSource {
        source: AudioSourceKind,
    },
    ReleaseSource {
        source: AudioSourceKind,
    },
}
