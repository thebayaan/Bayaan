//! Channel arbitration: microphone exclusion, pausing for handover and handing back.

use super::{
    AudioChannel, AudioSessionMode, UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition,
};
use crate::coordinator::AudioEffect;
use bayaan_models::{AudioSourceKind, PlaybackStatus, PlayerCommand};

impl UnifiedAudioState {
    /// Whether the Mushaf player, rather than a coordinator queue, is what is heard. A paused
    /// session stays active while another source owns the channel.
    pub(super) fn mushaf_owns_channel(&self) -> bool {
        self.active_channel == AudioChannel::Mushaf && self.mushaf_player.is_active()
    }

    /// Enters or exits exclusive Tilawa / Hifz microphone capture.
    ///
    /// - `active == true`: Atomically pauses any active `Main`, `Mushaf`, or `Adhkar` playback,
    ///   stops any `Word` clip, pauses audible `Ambient` overlay tracks, switches
    ///   `active_channel` to [`AudioChannel::MicActive`], and emits
    ///   `ConfigureAudioSession { mode: AudioSessionMode::MicCapture }`.
    /// - `active == false`: Leaves `MicActive` for the channel that still holds paused audio
    ///   (or [`AudioChannel::Idle`]) without auto-resuming it, and restores
    ///   `ConfigureAudioSession { mode: AudioSessionMode::Playback }`.
    pub fn set_mic_active(&mut self, active: bool) -> UnifiedAudioTransition {
        if active == self.mic_active {
            return self.build_snapshot(Vec::new(), Vec::new());
        }

        let mut effects = Vec::new();
        if active {
            self.pause_coordinator_if_running(&mut effects);
            self.pause_mushaf_player_if_running(&mut effects);
            self.stop_word_if_playing(&mut effects);

            if self.ambient.any_playing() {
                for track in &mut self.ambient.tracks {
                    track.playing = false;
                }
                self.ambient.paused_for_mic = true;
                effects.push(UnifiedAudioEffect::PauseAllAmbient);
            }

            self.mic_active = true;
            self.active_channel = AudioChannel::MicActive;
            self.set_session_mode(AudioSessionMode::MicCapture, &mut effects);
            effects.push(UnifiedAudioEffect::Coordinator(
                AudioEffect::ClearLockScreen,
            ));
        } else {
            self.mic_active = false;
            self.ambient.paused_for_mic = false;
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
            if self.active_channel == AudioChannel::MicActive {
                self.return_to_paused_owner(&mut effects);
            }
        }

        self.build_transition(effects)
    }

    // ── Coordinator (Main / Adhkar / Queue) Dispatch ─────────────────────────

    pub(super) fn pause_coordinator_silently_for_handover(
        &mut self,
        effects: &mut Vec<UnifiedAudioEffect>,
    ) {
        if let Some((source, coord_fx)) = self.coordinator.pause_running_for_handover() {
            let channel = match source {
                AudioSourceKind::Main => AudioChannel::Main,
                AudioSourceKind::Mushaf => AudioChannel::Mushaf,
                AudioSourceKind::Adhkar => AudioChannel::Adhkar,
                AudioSourceKind::Ambient => return,
            };
            effects.push(UnifiedAudioEffect::PauseChannel { channel });
            effects.extend(coord_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        }
    }

    /// Hands the channel and lock screen back to whichever source was paused for a word clip or
    /// the microphone. Never resumes it.
    pub(super) fn return_to_paused_owner(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        self.sync_active_channel_from_coordinator(true);
        self.push_lock_screen_update(effects);
        // The paused owner may have been verse audio that was stopped in the meantime.
        self.restore_main_if_idle(effects);
    }

    pub(super) fn pause_mushaf_player_for_handover(
        &mut self,
        effects: &mut Vec<UnifiedAudioEffect>,
    ) {
        self.pause_mushaf_player_if_running(effects);
    }

    pub(super) fn restore_after_mushaf_ended(
        &mut self,
        preferred_restore: Option<AudioSourceKind>,
        effects: &mut Vec<UnifiedAudioEffect>,
    ) {
        if let Some(prior) = preferred_restore
            && prior != AudioSourceKind::Mushaf
            && prior != AudioSourceKind::Ambient
        {
            let restore_fx = self.coordinator.restore_source_paused_lock_screen(prior);
            if !restore_fx.is_empty() {
                effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
                self.active_channel = match prior {
                    AudioSourceKind::Main => AudioChannel::Main,
                    AudioSourceKind::Adhkar => AudioChannel::Adhkar,
                    _ => AudioChannel::Idle,
                };
                return;
            }
        }
        if self.coordinator.has_main_track()
            && self.coordinator.active_source() != Some(AudioSourceKind::Adhkar)
        {
            let restore_fx = self.coordinator.restore_main_paused_lock_screen();
            if !restore_fx.is_empty() {
                effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
                self.active_channel = AudioChannel::Main;
                return;
            }
        }
        self.active_channel = AudioChannel::Idle;
        effects.push(UnifiedAudioEffect::Coordinator(
            AudioEffect::ClearLockScreen,
        ));
    }

    /// `LockScreenService.ts:616-629` / `clearAdhkar`: once Adhkar or queue-mode Mushaf is gone,
    /// Main gets its paused lock-screen entry back if it still holds a track.
    pub(super) fn restore_main_if_idle(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        // A Mushaf session that lost ownership to Adhkar does not hold Main back.
        if self.active_channel != AudioChannel::Idle || !self.coordinator.has_main_track() {
            return;
        }
        effects.retain(|e| {
            !matches!(
                e,
                UnifiedAudioEffect::Coordinator(AudioEffect::ClearLockScreen)
            )
        });
        let restore_fx = self.coordinator.restore_main_paused_lock_screen();
        effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        self.active_channel = AudioChannel::Main;
    }

    pub(super) fn set_session_mode(
        &mut self,
        mode: AudioSessionMode,
        effects: &mut Vec<UnifiedAudioEffect>,
    ) {
        if self.session_mode != mode {
            self.session_mode = mode;
            effects.push(UnifiedAudioEffect::ConfigureAudioSession { mode });
        }
    }

    pub(super) fn stop_mic_for_playback(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.mic_active {
            self.mic_active = false;
            self.ambient.paused_for_mic = false;
            effects.push(UnifiedAudioEffect::StopRecitation {
                reason: "playback_started".to_owned(),
            });
            self.set_session_mode(AudioSessionMode::Playback, effects);
        }
    }

    pub(super) fn pause_coordinator_if_running(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        let state = self.coordinator.playback_state();
        let running = matches!(
            state.status,
            PlaybackStatus::Loading | PlaybackStatus::Buffering | PlaybackStatus::Playing
        );
        if !running {
            return;
        }
        if let Some(source) = state.active_source {
            let channel = match source {
                AudioSourceKind::Main => AudioChannel::Main,
                AudioSourceKind::Mushaf => AudioChannel::Mushaf,
                AudioSourceKind::Adhkar => AudioChannel::Adhkar,
                AudioSourceKind::Ambient => return,
            };
            effects.push(UnifiedAudioEffect::PauseChannel { channel });
            let coord_fx = self.coordinator.handle_remote_command(PlayerCommand::Pause);
            effects.extend(coord_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        }
    }

    pub(super) fn pause_mushaf_player_if_running(&mut self, effects: &mut Vec<UnifiedAudioEffect>) {
        if self.mushaf_player.is_running() {
            effects.push(UnifiedAudioEffect::PauseChannel {
                channel: AudioChannel::Mushaf,
            });
            effects.extend(
                self.mushaf_player
                    .pause()
                    .into_iter()
                    .map(UnifiedAudioEffect::MushafPlayer),
            );
        }
    }

    pub(super) fn command_starts_playback(&self, command: &PlayerCommand) -> bool {
        match command {
            PlayerCommand::Play => true,
            PlayerCommand::TogglePlayPause => {
                let st = self.coordinator.playback_state().status;
                !matches!(
                    st,
                    PlaybackStatus::Playing | PlaybackStatus::Loading | PlaybackStatus::Buffering
                )
            }
            PlayerCommand::LoadQueue {
                source, auto_play, ..
            } => *auto_play && *source != AudioSourceKind::Ambient,
            PlayerCommand::ActivateSource { source } => *source != AudioSourceKind::Ambient,
            PlayerCommand::SkipNext => self.coordinator.skip_starts_main(true),
            PlayerCommand::SkipPrevious => self.coordinator.skip_starts_main(false),
            _ => false,
        }
    }

    pub(super) fn sync_active_channel_from_coordinator(&mut self, claimed_playback: bool) {
        if self.mic_active {
            self.active_channel = AudioChannel::MicActive;
            return;
        }
        if !claimed_playback
            && (self.active_channel == AudioChannel::Mushaf && self.mushaf_player.is_active()
                || self.active_channel == AudioChannel::Word)
        {
            return;
        }
        self.active_channel = match self.coordinator.active_source() {
            Some(AudioSourceKind::Main) => AudioChannel::Main,
            Some(AudioSourceKind::Mushaf) => AudioChannel::Mushaf,
            Some(AudioSourceKind::Adhkar) => AudioChannel::Adhkar,
            None if self.coordinator.has_external_owner() => AudioChannel::Mushaf,
            Some(AudioSourceKind::Ambient) | None => AudioChannel::Idle,
        };
    }
}
