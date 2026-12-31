//! Deterministic, single-owner multi-source audio state machine (`AudioCoordinator`).
//!
//! Structurally eliminates React Native regressions #503 (lock-screen ownership &
//! handover races) and #468 (missing Android media notification / broken Adhkar
//! Next/Previous controls) by centralizing all audio arbitration in pure Rust with
//! zero platform side effects: every state transition returns a `Vec<AudioEffect>`
//! that Kotlin Media3 and Swift AVFoundation execute directly.

use crate::queue::{AudioQueue, SleepTimerController};
use bayaan_models::{AudioSourceKind, AudioTrack, LockScreenMetadata, RepeatMode};
use serde::{Deserialize, Serialize};

mod adhkar;
mod ambient;
mod channel_state;
mod lock_screen;
mod ownership;
mod playback_state;
mod player_events;
mod queue;
mod repeat;
mod skip;
mod sleep_timer;
#[cfg(test)]
mod tests;
mod track_end;
mod transport;
pub use adhkar::{AdhkarItemSpec, AdhkarSession, AdhkarTrackControls};
pub use ambient::AmbientState;
use channel_state::{AdhkarChannelState, PendingMushafHandoff, PrimaryChannelState};
pub use lock_screen::{RemoteCapabilities, sanitize_loadable_artwork_url};

/// Default ambient soundscape overlay volume (`0.0..=1.0`, `audio_contract_reference.json:273`).
pub const DEFAULT_AMBIENT_VOLUME: f32 = 0.3;

/// Threshold above which `SkipPrevious` on `Main` rewinds to `0ms` instead of jumping back (`3s`).
pub const SKIP_PREVIOUS_REWIND_THRESHOLD_MS: u64 = 3_000;

/// Pure side-effect description returned by [`AudioCoordinator`] for native layers to execute.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum AudioEffect {
    /// Load `track` into `source`'s native player and immediately begin playback.
    LoadAndPlay {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    /// Cue `track` into `source`'s native player without starting playback.
    LoadPaused {
        source: AudioSourceKind,
        track: AudioTrack,
        start_position_ms: u64,
        playback_rate: f32,
    },
    /// Pause `source`'s native player.
    Pause { source: AudioSourceKind },
    /// Resume `source`'s native player from its current position.
    Resume { source: AudioSourceKind },
    /// Seek `source`'s native player to `position_ms`.
    SeekToMs {
        source: AudioSourceKind,
        position_ms: u64,
    },
    /// Stop and unload `source`'s native player.
    Stop { source: AudioSourceKind },
    /// Adjust playback speed multiplier (`0.25..=2.0`) on `source`.
    SetPlaybackRate { source: AudioSourceKind, rate: f32 },
    /// Adjust overlay volume (`0.0..=1.0`) for the `Ambient` channel.
    SetAmbientVolume { volume: f32 },
    /// Publish authoritative lock-screen & notification metadata + transport buttons.
    UpdateLockScreen {
        metadata: LockScreenMetadata,
        capabilities: RemoteCapabilities,
    },
    /// Clear OS lock-screen / media notification completely.
    ClearLockScreen,
}

/// Pure, single-owner multi-source audio arbiter across `Main`, `Mushaf`, `Adhkar`, and `Ambient`.
#[derive(Debug, Clone, Default)]
pub struct AudioCoordinator {
    /// Authoritative lock-screen owner (`Main`, `Mushaf`, or `Adhkar`; NEVER `Ambient`).
    active_source: Option<AudioSourceKind>,
    /// `MushafPlaybackController` holds the lock screen; implies `active_source` is `None`.
    external_owner: bool,
    main: PrimaryChannelState,
    mushaf: PrimaryChannelState,
    adhkar: AdhkarChannelState,
    ambient: AmbientState,
    pending_mushaf_handoff: Option<PendingMushafHandoff>,
    sleep_timer: SleepTimerController,
    car_mode: bool,
    car_ayah_label: Option<String>,
    last_error: Option<String>,
}

impl AudioCoordinator {
    /// Creates an idle coordinator with no active audio owner.
    pub fn new() -> Self {
        Self::default()
    }

    /// Returns the authoritative primary lock-screen owner (`None`, `Main`, `Mushaf`, or `Adhkar`).
    ///
    /// Invariant: NEVER returns `Some(AudioSourceKind::Ambient)`.
    pub const fn active_source(&self) -> Option<AudioSourceKind> {
        self.active_source
    }

    /// Returns `true` when `Main` currently holds a loaded track (eligible for lock-screen restore).
    pub fn has_main_track(&self) -> bool {
        self.main.queue.current_track().is_some()
    }

    /// Returns an immutable view of a primary channel's queue and repeat mode (`Main` or `Mushaf`).
    pub fn queue_for(&self, source: AudioSourceKind) -> Option<(&AudioQueue, RepeatMode)> {
        match source {
            AudioSourceKind::Main => Some((&self.main.queue, self.main.repeat.as_repeat_mode())),
            AudioSourceKind::Mushaf => {
                Some((&self.mushaf.queue, self.mushaf.repeat.as_repeat_mode()))
            }
            _ => None,
        }
    }
}
