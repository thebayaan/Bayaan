//! The seven-track ambient mixer overlay.

use super::{
    AudioSessionMode, DEFAULT_AMBIENT_TRACK_VOLUME, UnifiedAudioEffect, UnifiedAudioState,
    UnifiedAudioTransition,
};
use serde::{Deserialize, Serialize};

/// The 7 canonical `origin/develop` ambient soundscape overlay tracks (`assets/audio/ambient/*.mp3`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AmbientSoundId {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl AmbientSoundId {
    /// Canonical display order matching `origin/develop` `AMBIENT_SOUND_LIST`.
    pub const ALL: [Self; 7] = [
        Self::Rain,
        Self::Forest,
        Self::Ocean,
        Self::Stream,
        Self::Thunder,
        Self::Fireplace,
        Self::Wind,
    ];

    /// Canonical identifier slug (`"rain"`, `"forest"`, ...).
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Rain => "rain",
            Self::Forest => "forest",
            Self::Ocean => "ocean",
            Self::Stream => "stream",
            Self::Thunder => "thunder",
            Self::Fireplace => "fireplace",
            Self::Wind => "wind",
        }
    }

    /// Bundled MP3 filename under `audio/ambient/`.
    pub const fn asset_filename(self) -> &'static str {
        match self {
            Self::Rain => "rain.mp3",
            Self::Forest => "forest.mp3",
            Self::Ocean => "ocean.mp3",
            Self::Stream => "stream.mp3",
            Self::Thunder => "thunder.mp3",
            Self::Fireplace => "fireplace.mp3",
            Self::Wind => "wind.mp3",
        }
    }

    /// Zero-based index inside [`AmbientMixerState::tracks`].
    pub const fn index(self) -> usize {
        match self {
            Self::Rain => 0,
            Self::Forest => 1,
            Self::Ocean => 2,
            Self::Stream => 3,
            Self::Thunder => 4,
            Self::Fireplace => 5,
            Self::Wind => 6,
        }
    }

    /// Parses a canonical slug (case-insensitive) into an [`AmbientSoundId`].
    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "rain" => Some(Self::Rain),
            "forest" => Some(Self::Forest),
            "ocean" => Some(Self::Ocean),
            "stream" => Some(Self::Stream),
            "thunder" => Some(Self::Thunder),
            "fireplace" => Some(Self::Fireplace),
            "wind" => Some(Self::Wind),
            _ => None,
        }
    }
}

/// Live state for one of the 7 ambient overlay tracks.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct AmbientTrackState {
    pub sound_id: AmbientSoundId,
    /// User-enabled toggle for this overlay track.
    pub enabled: bool,
    /// Whether audio is currently audible (`false` while paused for `MicActive`).
    pub playing: bool,
    /// Track volume clamped to `0.0..=1.0`.
    pub volume: f32,
}

impl AmbientTrackState {
    const fn new(sound_id: AmbientSoundId) -> Self {
        Self {
            sound_id,
            enabled: false,
            playing: false,
            volume: DEFAULT_AMBIENT_TRACK_VOLUME,
        }
    }
}

/// Concurrent 7-track ambient soundscape mixer overlay state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AmbientMixerState {
    pub tracks: [AmbientTrackState; 7],
    pub paused_for_mic: bool,
}

impl Default for AmbientMixerState {
    fn default() -> Self {
        Self {
            tracks: [
                AmbientTrackState::new(AmbientSoundId::Rain),
                AmbientTrackState::new(AmbientSoundId::Forest),
                AmbientTrackState::new(AmbientSoundId::Ocean),
                AmbientTrackState::new(AmbientSoundId::Stream),
                AmbientTrackState::new(AmbientSoundId::Thunder),
                AmbientTrackState::new(AmbientSoundId::Fireplace),
                AmbientTrackState::new(AmbientSoundId::Wind),
            ],
            paused_for_mic: false,
        }
    }
}

impl AmbientMixerState {
    /// Returns the state of a specific ambient track.
    pub const fn track(&self, id: AmbientSoundId) -> &AmbientTrackState {
        &self.tracks[id.index()]
    }

    /// Returns `true` if any ambient track is currently playing.
    pub fn any_playing(&self) -> bool {
        self.tracks.iter().any(|t| t.playing)
    }

    /// Returns `true` if any ambient track is enabled.
    pub fn any_enabled(&self) -> bool {
        self.tracks.iter().any(|t| t.enabled)
    }
}

impl UnifiedAudioState {
    /// Immutable access to the 7-track [`AmbientMixerState`].
    pub const fn ambient_mixer(&self) -> &AmbientMixerState {
        &self.ambient
    }

    /// Enables, disables, or adjusts the volume of one of the 7 ambient overlay tracks.
    ///
    /// Invariants:
    /// - NEVER modifies `active_channel`
    /// - NEVER pauses `Main`, `Mushaf`, or `Adhkar`
    /// - NEVER emits `UpdateLockScreen` or `ClearLockScreen`
    /// - While `MicActive` is true, persists preference cleanly without starting audio into the mic
    pub fn set_ambient(
        &mut self,
        sound_id: AmbientSoundId,
        volume: f32,
        enabled: bool,
    ) -> UnifiedAudioTransition {
        let clamped = clamp_unit_volume(volume);
        let idx = sound_id.index();
        self.ambient.tracks[idx].volume = clamped;
        self.ambient.tracks[idx].enabled = enabled;

        let mut effects = Vec::new();
        if self.mic_active {
            // Never start ambient audio into an open Tilawa microphone.
            self.ambient.tracks[idx].playing = false;
            if enabled {
                self.ambient.paused_for_mic = true;
            }
        } else {
            self.ambient.tracks[idx].playing = enabled;
            // A preview may be the first sound of the launch.
            if enabled {
                self.set_session_mode(AudioSessionMode::Playback, &mut effects);
            }
            effects.push(UnifiedAudioEffect::SetAmbientTrack {
                sound_id,
                enabled,
                volume: clamped,
            });
        }
        self.build_transition(effects)
    }

    /// Stops and disables all 7 ambient overlay tracks without touching primary playback.
    pub fn stop_all_ambient(&mut self) -> UnifiedAudioTransition {
        let had_active = self.ambient.any_enabled() || self.ambient.any_playing();
        for track in &mut self.ambient.tracks {
            track.enabled = false;
            track.playing = false;
        }
        self.ambient.paused_for_mic = false;
        let effects = if had_active {
            vec![UnifiedAudioEffect::StopAllAmbient]
        } else {
            Vec::new()
        };
        self.build_transition(effects)
    }

    // ── Sleep Timer ──────────────────────────────────────────────────────────

    pub(super) fn pause_all_ambient_tracks(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.ambient.any_playing() {
            for track in &mut self.ambient.tracks {
                track.playing = false;
            }
            effects.push(UnifiedAudioEffect::PauseAllAmbient);
        }
    }
}

fn clamp_unit_volume(v: f32) -> f32 {
    if !v.is_finite() {
        return DEFAULT_AMBIENT_TRACK_VOLUME;
    }
    v.clamp(0.0, 1.0)
}
