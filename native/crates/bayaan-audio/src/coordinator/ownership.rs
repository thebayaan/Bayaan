//! Lock-screen ownership: claiming, handing over, handing back and releasing a source.

use super::{AudioCoordinator, AudioEffect};
use bayaan_models::{AudioSourceKind, PlaybackStatus};

impl AudioCoordinator {
    /// Pauses any actively running coordinator source WITHOUT emitting an outgoing
    /// `UpdateLockScreen` (used during atomic cross-channel handover to `Mushaf` / `Word` /
    /// `MicActive` so zero stale lock-screen frame flashes before the new owner publishes).
    pub fn pause_running_for_handover(&mut self) -> Option<(AudioSourceKind, Vec<AudioEffect>)> {
        let source = self.active_source?;
        let was_running = match source {
            AudioSourceKind::Main => self.main.is_actively_running(),
            AudioSourceKind::Mushaf => self.mushaf.is_actively_running(),
            AudioSourceKind::Adhkar => self.adhkar.is_actively_running(),
            AudioSourceKind::Ambient => return None,
        };
        if !was_running {
            return None;
        }
        self.set_channel_paused(source);
        Some((source, vec![AudioEffect::Pause { source }]))
    }

    /// Clears `active_source` when `MushafPlaybackController` takes over lock-screen ownership.
    pub fn relinquish_active_source_for_external_owner(&mut self) {
        self.active_source = None;
        self.external_owner = true;
        self.pending_mushaf_handoff = None;
    }

    /// Returns `true` while `MushafPlaybackController` holds lock-screen ownership.
    pub const fn has_external_owner(&self) -> bool {
        self.external_owner
    }

    /// Ends external ownership once the `MushafPlaybackController` session is over.
    pub fn release_external_owner(&mut self) {
        self.external_owner = false;
    }

    pub(super) fn claim_ownership(&mut self, source: AudioSourceKind) {
        self.active_source = Some(source);
        self.external_owner = false;
    }

    /// Whether a paused cue on `source` may own the lock screen: only when nothing else does.
    pub(super) fn paused_cue_may_claim(&self, source: AudioSourceKind) -> bool {
        self.active_source == Some(source) || (self.active_source.is_none() && !self.external_owner)
    }

    /// Restores a paused `Main` track to lock-screen ownership when another channel (`Mushaf` or
    /// `Adhkar`) stops cleanly (`LockScreenService.ts::syncCurrentState`).
    pub fn restore_main_paused_lock_screen(&mut self) -> Vec<AudioEffect> {
        if !self.has_main_track() {
            return Vec::new();
        }
        if self.main.is_actively_running() {
            self.main.status = PlaybackStatus::Paused;
            self.main.loading_auto_play = false;
        } else if self.main.status == PlaybackStatus::Idle {
            self.main.status = PlaybackStatus::Paused;
        }
        self.main.needs_reload = true;
        self.claim_ownership(AudioSourceKind::Main);
        self.pending_mushaf_handoff = None;
        let mut effects = Vec::new();
        self.push_lock_screen_update(&mut effects);
        effects
    }

    /// Restores a previously paused source (e.g. `Main` or `Adhkar`) after a failed Mushaf load.
    pub fn restore_source_paused_lock_screen(
        &mut self,
        source: AudioSourceKind,
    ) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient || !self.channel_has_track(source) {
            return Vec::new();
        }
        self.set_channel_paused(source);
        self.mark_needs_reload(source);
        self.claim_ownership(source);
        self.pending_mushaf_handoff = None;
        let mut effects = Vec::new();
        self.push_lock_screen_update(&mut effects);
        effects
    }

    pub(super) fn handle_activate_source(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        // Ambient NEVER owns the lock screen, and an empty channel cannot steal ownership.
        if source == AudioSourceKind::Ambient || !self.channel_has_track(source) {
            return Vec::new();
        }
        if self.active_source == Some(source) {
            let mut effects = Vec::new();
            self.push_lock_screen_update(&mut effects);
            return effects;
        }
        let mut effects = Vec::new();
        self.pause_other_primary_if_running(source, &mut effects);
        if source != AudioSourceKind::Mushaf {
            self.pending_mushaf_handoff = None;
        }
        self.claim_ownership(source);
        self.push_lock_screen_update(&mut effects);
        effects
    }

    pub(super) fn handle_release_source(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return self.stop_ambient();
        }
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                if channel.is_actively_running() {
                    effects.push(AudioEffect::Pause { source });
                }
                channel.status = PlaybackStatus::Idle;
                channel.loading_auto_play = false;
            }
            AudioSourceKind::Adhkar => {
                if self.adhkar.is_actively_running() {
                    effects.push(AudioEffect::Pause {
                        source: AudioSourceKind::Adhkar,
                    });
                }
                self.adhkar.session = None;
                self.adhkar.status = PlaybackStatus::Idle;
                self.adhkar.loading_auto_play = false;
            }
            AudioSourceKind::Ambient => {}
        }

        // Releasing a source clears lock-screen ownership cleanly without silently
        // resurrecting/flashing a previously paused channel (e.g. Main during Adhkar -> Mushaf).
        if self.active_source == Some(source) {
            self.active_source = None;
            self.pending_mushaf_handoff = None;
            effects.push(AudioEffect::ClearLockScreen);
        }
        effects
    }

    pub(super) fn pause_other_primary_if_running(
        &mut self,
        incoming: AudioSourceKind,
        effects: &mut Vec<AudioEffect>,
    ) {
        if incoming != AudioSourceKind::Main && self.main.is_actively_running() {
            self.main.status = PlaybackStatus::Paused;
            self.main.loading_auto_play = false;
            effects.push(AudioEffect::Pause {
                source: AudioSourceKind::Main,
            });
        }
        if incoming != AudioSourceKind::Mushaf && self.mushaf.is_actively_running() {
            self.mushaf.status = PlaybackStatus::Paused;
            self.mushaf.loading_auto_play = false;
            effects.push(AudioEffect::Pause {
                source: AudioSourceKind::Mushaf,
            });
        }
        if incoming != AudioSourceKind::Adhkar && self.adhkar.is_actively_running() {
            self.adhkar.status = PlaybackStatus::Paused;
            self.adhkar.loading_auto_play = false;
            effects.push(AudioEffect::Pause {
                source: AudioSourceKind::Adhkar,
            });
        }
    }
}
