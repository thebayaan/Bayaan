//! Reports from the native player: ready, buffering, external pause, position and load failure.

use super::{AudioCoordinator, AudioEffect};
use bayaan_models::{AudioSourceKind, PlaybackStatus};

impl AudioCoordinator {
    /// Notifies the coordinator that `source` finished loading and is ready/playing.
    pub fn on_track_ready(
        &mut self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient || self.needs_reload(source) {
            return Vec::new();
        }
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main => {
                self.main.duration_ms = duration_ms;
                self.main.error_message = None;
                if self.main.status == PlaybackStatus::Loading {
                    self.main.status = if self.main.loading_auto_play {
                        PlaybackStatus::Playing
                    } else {
                        PlaybackStatus::Paused
                    };
                }
                self.main.loading_auto_play = false;
            }
            AudioSourceKind::Mushaf => {
                self.mushaf.duration_ms = duration_ms;
                self.mushaf.error_message = None;
                self.pending_mushaf_handoff = None;
                if self.mushaf.status == PlaybackStatus::Loading {
                    self.mushaf.status = if self.mushaf.loading_auto_play {
                        PlaybackStatus::Playing
                    } else {
                        PlaybackStatus::Paused
                    };
                }
                self.mushaf.loading_auto_play = false;
            }
            AudioSourceKind::Adhkar => {
                self.adhkar.duration_ms = duration_ms;
                self.adhkar.error_message = None;
                if self.adhkar.status == PlaybackStatus::Loading {
                    self.adhkar.status = if self.adhkar.loading_auto_play {
                        PlaybackStatus::Playing
                    } else {
                        PlaybackStatus::Paused
                    };
                }
                self.adhkar.loading_auto_play = false;
            }
            AudioSourceKind::Ambient => {}
        }

        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Notifies the coordinator of buffering transitions on `source`.
    pub fn on_buffering(&mut self, source: AudioSourceKind, buffering: bool) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return Vec::new();
        }
        let status_slot = match source {
            AudioSourceKind::Main => &mut self.main.status,
            AudioSourceKind::Mushaf => &mut self.mushaf.status,
            AudioSourceKind::Adhkar => &mut self.adhkar.status,
            AudioSourceKind::Ambient => return Vec::new(),
        };
        let prev = *status_slot;
        if buffering
            && matches!(
                *status_slot,
                PlaybackStatus::Playing | PlaybackStatus::Loading
            )
        {
            *status_slot = PlaybackStatus::Buffering;
        } else if !buffering && *status_slot == PlaybackStatus::Buffering {
            *status_slot = PlaybackStatus::Playing;
        }
        if *status_slot == prev {
            return Vec::new();
        }
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Records an external OS pause (headphones unplugged, interruption, another app) on `source`
    /// without emitting a redundant imperative `Pause` effect.
    pub fn on_external_pause(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return Vec::new();
        }
        let was_running = match source {
            AudioSourceKind::Main => self.main.is_actively_running(),
            AudioSourceKind::Mushaf => self.mushaf.is_actively_running(),
            AudioSourceKind::Adhkar => self.adhkar.is_actively_running(),
            AudioSourceKind::Ambient => false,
        };
        if !was_running {
            return Vec::new();
        }
        self.set_channel_paused(source);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Updates the current playback position of `source` (milliseconds).
    pub fn on_position_update(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Vec<AudioEffect> {
        if self.ignores_position(source) {
            return Vec::new();
        }
        match source {
            AudioSourceKind::Main => self.main.position_ms = position_ms,
            AudioSourceKind::Mushaf => self.mushaf.position_ms = position_ms,
            AudioSourceKind::Adhkar => self.adhkar.position_ms = position_ms,
            AudioSourceKind::Ambient => {}
        }
        Vec::new()
    }

    /// Handles a native player load failure on `source`.
    ///
    /// Enforces RN #503 invariant: if `Mushaf` fails before it is ready, restores `Main`
    /// (or the prior primary owner) cleanly into `Paused` — or falls back to `Idle` +
    /// `ClearLockScreen` when no prior owner exists.
    pub fn on_load_failed(
        &mut self,
        source: AudioSourceKind,
        error: impl Into<String>,
    ) -> Vec<AudioEffect> {
        let error_msg = error.into();
        if source == AudioSourceKind::Ambient {
            self.ambient.is_playing = false;
            return vec![AudioEffect::Stop {
                source: AudioSourceKind::Ambient,
            }];
        }

        let mut effects = vec![AudioEffect::Stop { source }];
        // A player that was not asked to play has nothing to report (`handleSourceError`). The
        // `Stop` empties it, so the next Play loads again and reports its own failure.
        if self.failure_is_silent(source) {
            self.mark_needs_reload(source);
            return effects;
        }
        self.last_error = Some(error_msg.clone());

        match source {
            AudioSourceKind::Mushaf => {
                let handoff = self.pending_mushaf_handoff.take();
                // Native buffering reports move the status on before the track is ever ready.
                let never_ready = self.mushaf.status == PlaybackStatus::Loading
                    || self.mushaf.loading_auto_play
                    || handoff.is_some();
                self.mushaf.loading_auto_play = false;
                self.mushaf.error_message = Some(error_msg);

                if never_ready && self.active_source == Some(AudioSourceKind::Mushaf) {
                    self.mushaf.status = PlaybackStatus::Idle;
                    if let Some(h) = handoff
                        && self.channel_has_track(h.restore_source)
                    {
                        self.set_channel_paused(h.restore_source);
                        self.mark_needs_reload(h.restore_source);
                        self.claim_ownership(h.restore_source);
                        self.push_lock_screen_update(&mut effects);
                        return effects;
                    }
                    // No prior owner to restore -> cleanly transition Loading -> Idle.
                    self.active_source = None;
                    effects.push(AudioEffect::ClearLockScreen);
                    return effects;
                }

                self.mushaf.status = PlaybackStatus::Error;
                if self.active_source == Some(AudioSourceKind::Mushaf) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Main => {
                self.main.loading_auto_play = false;
                self.main.status = PlaybackStatus::Error;
                self.main.error_message = Some(error_msg);
                if self.active_source == Some(AudioSourceKind::Main) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Adhkar => {
                self.adhkar.loading_auto_play = false;
                self.adhkar.status = PlaybackStatus::Error;
                self.adhkar.error_message = Some(error_msg);
                if self.active_source == Some(AudioSourceKind::Adhkar) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Ambient => {}
        }

        effects
    }

    /// Whether a load failure on `source` goes unreported: `Main` or `Adhkar` was not playing
    /// or about to. A failed Mushaf load always hands the lock screen back and says so.
    pub(crate) fn failure_is_silent(&self, source: AudioSourceKind) -> bool {
        match source {
            AudioSourceKind::Main => !self.main.is_actively_running(),
            AudioSourceKind::Adhkar => !self.adhkar.is_actively_running(),
            AudioSourceKind::Mushaf | AudioSourceKind::Ambient => false,
        }
    }

    /// Whether native position reports for `source` do not describe where its track stands: the
    /// player holds other audio, was emptied after a failure, or finished the track.
    pub(crate) fn ignores_position(&self, source: AudioSourceKind) -> bool {
        let status = match source {
            AudioSourceKind::Main => self.main.status,
            AudioSourceKind::Mushaf => self.mushaf.status,
            AudioSourceKind::Adhkar => self.adhkar.status,
            AudioSourceKind::Ambient => return false,
        };
        self.needs_reload(source) || matches!(status, PlaybackStatus::Ended | PlaybackStatus::Error)
    }
}
