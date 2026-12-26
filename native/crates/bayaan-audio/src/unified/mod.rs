//! Unified single-lock audio & microphone arbitration seam (`UnifiedAudioState`).
//!
//! Unifies all Bayaan audio domains behind one deterministic pure-Rust state machine:
//! - [`AudioChannel::Main`]: Primary Surah / playlist / upload playback
//! - [`AudioChannel::Mushaf`]: Verse-by-verse / follow-along recitation playback
//! - [`AudioChannel::Adhkar`]: Hisnul Muslim Adhkar playback sessions
//! - [`AudioChannel::Word`]: Ephemeral Word Study pronunciation playback
//! - [`AudioChannel::MicActive`]: Exclusive Tilawa / Hifz microphone capture
//! - [`AmbientMixerState`]: Concurrent 7-track ambient soundscape overlay
//!   (`rain`, `forest`, `ocean`, `stream`, `thunder`, `fireplace`, `wind`)
//!
//! Structural guarantees (ADR-003, ADR-006):
//! 1. **Atomic cross-channel transitions:** Starting any primary channel (`Main`, `Mushaf`,
//!    `Adhkar`, `Word`) atomically pauses other active playback and stops any open mic session.
//! 2. **Strict mic/audio mutual exclusion:** `set_mic_active(true)` atomically pauses `Main`,
//!    `Mushaf`, `Adhkar`, stops `Word`, pauses active `Ambient` tracks, and emits
//!    `ConfigureAudioSession { mode: AudioSessionMode::MicCapture }` so Quran audio never
//!    bleeds into the Tilawa recognizer.
//! 3. **Ambient overlay isolation:** Toggling or adjusting any of the 7 ambient tracks NEVER
//!    steals `active_channel` or lock-screen ownership, and never starts audio into an open mic.
//! 4. **Offline cross-surah Mushaf transitions:** All Mushaf stepping/ending/looping methods
//!    accept a local timestamp lookup callback (`FnMut(&str, u16) -> Option<SurahTimings>`)
//!    consulted BEFORE CDN `FetchTimestamps`.

use crate::coordinator::{
    AdhkarSession, AdhkarTrackControls, AudioCoordinator, AudioEffect, RemoteCapabilities,
};
use crate::mushaf_player::{MushafPlaybackController, MushafPlaybackSnapshot, MushafPlayerEffect};
use crate::queue::SleepTimerState;
use crate::repeat_studio::RepeatStudioController;
use bayaan_models::{AudioSourceKind, LockScreenMetadata, PlaybackState, VerseKey};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;

mod ambient;
mod arbitration;
mod commands;
mod events;
mod mushaf;
mod notices;
mod queue;
mod repeat_studio;
mod snapshot;
#[cfg(test)]
mod tests;
mod word;
pub use ambient::{AmbientMixerState, AmbientSoundId, AmbientTrackState};
use notices::playback_failure_notice;
pub use notices::{AudioNotice, AudioNoticeKind, AudioNoticePreset};
pub use word::{WordPlaybackState, build_hafs_word_audio_url};

/// Default volume for each ambient overlay track (`30%`, matching `origin/develop` `ambient.ts`).
pub const DEFAULT_AMBIENT_TRACK_VOLUME: f32 = 0.3;

/// Authoritative exclusive audio owner channel across Bayaan.
///
/// Note: `Ambient` is a concurrent 7-track overlay and is intentionally NOT a variant of
/// `AudioChannel` — ambient soundscapes never steal lock-screen ownership or pause playback.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum AudioChannel {
    /// No active playback or microphone capture.
    #[default]
    Idle,
    /// Primary surah / playlist / upload audio player.
    Main,
    /// Verse-by-verse / follow-along Mushaf player.
    Mushaf,
    /// Hisnul Muslim Adhkar audio session.
    Adhkar,
    /// Ephemeral Word Study pronunciation playback (does not hijack lock screen).
    Word,
    /// Exclusive Tilawa / Hifz microphone capture (pauses/stops all playback & ambient).
    MicActive,
}

/// Platform OS audio session mode emitted for `AVAudioSession` / Android `AudioFocus`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum AudioSessionMode {
    /// No active audio session required.
    #[default]
    Inactive,
    /// Standard background-capable media playback (`AVAudioSession.Category.playback`).
    Playback,
    /// Exclusive Tilawa microphone capture (`AVAudioSession.Category.playAndRecord` / `.record`).
    MicCapture,
}

/// Unified imperative side effect returned by [`UnifiedAudioState`] for thin native
/// audio & session coordinators (`AVAudioSession`/`AVPlayer` on iOS, `Media3` on Android).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum UnifiedAudioEffect {
    /// Reconfigure OS audio session (`Playback`, `MicCapture`, or `Inactive`).
    ConfigureAudioSession { mode: AudioSessionMode },
    /// Explicitly pause an audio channel during atomic cross-channel arbitration.
    PauseChannel { channel: AudioChannel },
    /// Stop active Tilawa/Hifz recitation session before any Quran/Adhkar/Word audio plays.
    StopRecitation { reason: String },
    /// Side effect from the multi-source queue/Adhkar [`AudioCoordinator`].
    Coordinator(AudioEffect),
    /// Side effect from the ayah-by-ayah [`MushafPlaybackController`].
    MushafPlayer(MushafPlayerEffect),
    /// Play a single Word Study pronunciation clip.
    PlayWord {
        verse_key: VerseKey,
        position: u16,
        url: String,
    },
    /// Stop any in-flight Word Study clip.
    StopWord,
    /// Configure one of the 7 concurrent ambient overlay tracks.
    SetAmbientTrack {
        sound_id: AmbientSoundId,
        enabled: bool,
        volume: f32,
    },
    /// Pause all currently audible ambient overlay tracks (e.g. when `MicActive` begins).
    PauseAllAmbient,
    /// Stop and unload all ambient overlay tracks.
    StopAllAmbient,
}

/// Authoritative unified snapshot + imperative effect list returned by every mutation on
/// [`UnifiedAudioState`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct UnifiedAudioTransition {
    /// Monotonically increasing sequence ID incremented on every discrete audio mutation
    /// (unchanged on read-only snapshots / position-only syncs), enabling native observer
    /// bridges to deterministically suppress duplicate async echoes (`seq <= lastAppliedSeq`).
    #[serde(default)]
    pub transition_seq: u64,
    pub active_channel: AudioChannel,
    pub playback_state: PlaybackState,
    pub mushaf_state: MushafPlaybackSnapshot,
    pub adhkar_session: Option<AdhkarSession>,
    pub word_state: Option<WordPlaybackState>,
    pub ambient_mixer: AmbientMixerState,
    pub mic_active: bool,
    pub session_mode: AudioSessionMode,
    pub lock_screen: Option<LockScreenMetadata>,
    pub capabilities: RemoteCapabilities,
    pub sleep_timer: Option<SleepTimerState>,
    pub car_mode: bool,
    pub adhkar_track_controls: Option<AdhkarTrackControls>,
    pub notices: Vec<AudioNotice>,
    pub effects: Vec<UnifiedAudioEffect>,
}

/// Single-lock deterministic audio & microphone state machine unifying `Main`, `Mushaf`,
/// `Adhkar`, `Word`, `MicActive`, and the 7-track `Ambient` overlay.
#[derive(Debug, Clone)]
pub struct UnifiedAudioState {
    coordinator: AudioCoordinator,
    mushaf_player: MushafPlaybackController,
    repeat_studio: RepeatStudioController,
    active_channel: AudioChannel,
    /// Prior primary owner to restore cleanly if a Mushaf surah load fails (`#503` Invariant 5).
    pending_mushaf_restore: Option<AudioSourceKind>,
    word: Option<WordPlaybackState>,
    ambient: AmbientMixerState,
    mic_active: bool,
    session_mode: AudioSessionMode,
    /// Monotonic sequence number bumped on every discrete state transition.
    transition_seq: u64,
    /// Optional catalog `rewayat_id -> raw_name` cache so numeric `moshaf_id` tracks resolve cleanly.
    rewayat_names: HashMap<String, String>,
    /// Last announced track rewayah dedupe key (`"{slug}|{fb|ok}"`), suppressing cold-start first toast.
    last_announced_rewayah_key: Option<String>,
}

impl Default for UnifiedAudioState {
    fn default() -> Self {
        Self::new()
    }
}

impl UnifiedAudioState {
    /// Creates an idle unified audio state machine.
    pub fn new() -> Self {
        Self {
            coordinator: AudioCoordinator::new(),
            mushaf_player: MushafPlaybackController::new(),
            repeat_studio: RepeatStudioController::new(),
            active_channel: AudioChannel::Idle,
            pending_mushaf_restore: None,
            word: None,
            ambient: AmbientMixerState::default(),
            mic_active: false,
            session_mode: AudioSessionMode::Inactive,
            transition_seq: 0,
            rewayat_names: HashMap::new(),
            last_announced_rewayah_key: None,
        }
    }

    /// Returns the latest monotonic transition sequence number.
    pub const fn transition_seq(&self) -> u64 {
        self.transition_seq
    }

    /// Returns the currently authoritative exclusive audio channel.
    pub const fn active_channel(&self) -> AudioChannel {
        self.active_channel
    }

    /// Returns `true` when exclusive Tilawa microphone capture is active.
    pub const fn is_mic_active(&self) -> bool {
        self.mic_active
    }

    /// Returns the active OS audio session mode.
    pub const fn session_mode(&self) -> AudioSessionMode {
        self.session_mode
    }

    /// Immutable access to the underlying [`AudioCoordinator`].
    pub const fn coordinator(&self) -> &AudioCoordinator {
        &self.coordinator
    }

    /// Immutable access to the underlying [`MushafPlaybackController`].
    pub const fn mushaf_player(&self) -> &MushafPlaybackController {
        &self.mushaf_player
    }
}
