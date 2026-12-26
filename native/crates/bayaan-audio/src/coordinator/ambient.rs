//! The `Ambient` overlay channel.

use super::{AudioCoordinator, AudioEffect, DEFAULT_AMBIENT_VOLUME};
use crate::queue::DEFAULT_PLAYBACK_SPEED;
use bayaan_models::{AudioSourceKind, AudioTrack};
use serde::{Deserialize, Serialize};

/// State of the independent `Ambient` overlay channel (never owns the lock screen).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AmbientState {
    pub track: Option<AudioTrack>,
    pub is_playing: bool,
    pub volume: f32,
}

impl Default for AmbientState {
    fn default() -> Self {
        Self {
            track: None,
            is_playing: false,
            volume: DEFAULT_AMBIENT_VOLUME,
        }
    }
}

impl AudioCoordinator {
    /// Returns the independent [`AmbientState`] overlay snapshot.
    pub const fn ambient_state(&self) -> &AmbientState {
        &self.ambient
    }

    /// Starts or swaps the independent `Ambient` overlay soundscape.
    ///
    /// Invariant: NEVER alters `active_source`, NEVER pauses `Main`/`Mushaf`/`Adhkar`,
    /// and NEVER emits `UpdateLockScreen` or `ClearLockScreen`.
    pub fn set_ambient_track(
        &mut self,
        mut track: AudioTrack,
        auto_play: bool,
        volume: f32,
    ) -> Vec<AudioEffect> {
        track.source = AudioSourceKind::Ambient;
        let clamped_vol = clamp_volume(volume);
        self.ambient.track = Some(track.clone());
        self.ambient.is_playing = auto_play;
        self.ambient.volume = clamped_vol;

        let mut effects = vec![AudioEffect::SetAmbientVolume {
            volume: clamped_vol,
        }];
        if auto_play {
            effects.push(AudioEffect::LoadAndPlay {
                source: AudioSourceKind::Ambient,
                track,
                start_position_ms: 0,
                playback_rate: DEFAULT_PLAYBACK_SPEED,
            });
        } else {
            effects.push(AudioEffect::LoadPaused {
                source: AudioSourceKind::Ambient,
                track,
                start_position_ms: 0,
                playback_rate: DEFAULT_PLAYBACK_SPEED,
            });
        }
        effects
    }

    /// Plays or pauses the `Ambient` overlay without touching lock-screen ownership.
    pub fn set_ambient_playing(&mut self, playing: bool) -> Vec<AudioEffect> {
        if self.ambient.track.is_none() {
            return Vec::new();
        }
        self.ambient.is_playing = playing;
        if playing {
            vec![AudioEffect::Resume {
                source: AudioSourceKind::Ambient,
            }]
        } else {
            vec![AudioEffect::Pause {
                source: AudioSourceKind::Ambient,
            }]
        }
    }

    /// Sets the `Ambient` overlay volume (`0.0..=1.0`) without touching lock-screen ownership.
    pub fn set_ambient_volume(&mut self, volume: f32) -> Vec<AudioEffect> {
        let clamped = clamp_volume(volume);
        self.ambient.volume = clamped;
        vec![AudioEffect::SetAmbientVolume { volume: clamped }]
    }

    /// Stops and clears the `Ambient` overlay without touching lock-screen ownership.
    pub fn stop_ambient(&mut self) -> Vec<AudioEffect> {
        self.ambient.track = None;
        self.ambient.is_playing = false;
        vec![AudioEffect::Stop {
            source: AudioSourceKind::Ambient,
        }]
    }
}

fn clamp_volume(volume: f32) -> f32 {
    if !volume.is_finite() {
        return DEFAULT_AMBIENT_VOLUME;
    }
    volume.clamp(0.0, 1.0)
}
