//! Player commands, queue loading, Adhkar session start, car mode and settings reset.

use super::{
    AudioChannel, AudioSessionMode, UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition,
};
use crate::coordinator::AdhkarItemSpec;
use crate::mushaf_player::SurahTimings;
use bayaan_models::{AudioSourceKind, AudioTrack, BayaanResult, PlayerCommand, RepeatMode};

impl UnifiedAudioState {
    /// Clear cache: puts the `Main` player's speed and repeat mode back to their defaults and
    /// cancels the sleep timer, whether or not a source is active.
    pub fn reset_playback_settings(&mut self) -> UnifiedAudioTransition {
        if self.repeat_studio.source() == AudioSourceKind::Main {
            self.end_repeat_studio();
        }
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .reset_playback_settings()
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Dispatches a [`PlayerCommand`] atomically across the unified state machine.
    pub fn dispatch_command(&mut self, command: PlayerCommand) -> UnifiedAudioTransition {
        self.dispatch_command_with_lookup(command, |_, _| None)
    }

    /// Dispatches a [`PlayerCommand`] with an offline local timestamp lookup callback in case
    /// `Mushaf` owns the active channel and receives `SkipNext`/`SkipPrevious`.
    pub fn dispatch_command_with_lookup<F>(
        &mut self,
        command: PlayerCommand,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        // Route remote transport buttons to `mushaf_player` when it owns the active channel. Play
        // also reaches a session paused for a word clip or the microphone.
        let plays_interrupted_mushaf = self.coordinator.has_external_owner()
            && matches!(
                command,
                PlayerCommand::Play | PlayerCommand::TogglePlayPause
            );
        if (self.active_channel == AudioChannel::Mushaf || plays_interrupted_mushaf)
            && self.mushaf_player.is_active()
        {
            match command {
                PlayerCommand::Play => return self.mushaf_resume(),
                PlayerCommand::Pause => return self.mushaf_pause(),
                PlayerCommand::TogglePlayPause => {
                    return if self.mushaf_player.is_paused() {
                        self.mushaf_resume()
                    } else {
                        self.mushaf_pause()
                    };
                }
                PlayerCommand::Stop => return self.mushaf_stop(),
                PlayerCommand::SkipNext => return self.mushaf_next_verse_with_lookup(local_lookup),
                PlayerCommand::SkipPrevious => {
                    return self.mushaf_previous_verse_with_lookup(local_lookup);
                }
                PlayerCommand::SetRate { rate } => return self.mushaf_set_rate(rate),
                PlayerCommand::SeekTo { position_ms } => return self.mushaf_seek_to(position_ms),
                _ => {}
            }
        }

        let mut effects = Vec::new();
        let will_claim_playback = self.command_starts_playback(&command);
        let target_is_non_mushaf = !matches!(
            command,
            PlayerCommand::LoadQueue {
                source: AudioSourceKind::Mushaf | AudioSourceKind::Ambient,
                ..
            } | PlayerCommand::ActivateSource {
                source: AudioSourceKind::Mushaf | AudioSourceKind::Ambient,
            }
        );

        if will_claim_playback {
            self.stop_mic_for_playback(&mut effects);
            self.stop_word_if_playing(&mut effects);
            if target_is_non_mushaf {
                self.pause_mushaf_player_for_handover(&mut effects);
                self.pending_mushaf_restore = None;
            }
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
        }

        let was_adhkar_stop = matches!(
            command,
            PlayerCommand::Stop
                | PlayerCommand::ReleaseSource {
                    source: AudioSourceKind::Adhkar
                }
        ) && self.active_channel == AudioChannel::Adhkar;
        let was_mushaf_queue_stop = matches!(
            command,
            PlayerCommand::Stop
                | PlayerCommand::ReleaseSource {
                    source: AudioSourceKind::Mushaf
                }
        ) && self.active_channel == AudioChannel::Mushaf;

        let track_before = if self.repeat_studio.is_active() {
            self.coordinator
                .queue_for(self.repeat_studio.source())
                .and_then(|(q, _)| q.current_track().map(|t| t.id.clone()))
        } else {
            None
        };
        let repeat_studio_cmd_action = match &command {
            PlayerCommand::LoadQueue { source, .. }
                if self.repeat_studio.is_active() && *source == self.repeat_studio.source() =>
            {
                Some(0u8) // stop
            }
            PlayerCommand::Stop => Some(0),
            PlayerCommand::ReleaseSource { source }
                if self.repeat_studio.is_active() && *source == self.repeat_studio.source() =>
            {
                Some(0)
            }
            PlayerCommand::SetRepeatMode { mode }
                if self.repeat_studio.is_active() && *mode != RepeatMode::AyahRange =>
            {
                Some(0)
            }
            PlayerCommand::SeekTo { position_ms } if self.repeat_studio.is_active() => {
                self.repeat_studio.on_manual_seek(*position_ms);
                None
            }
            PlayerCommand::SkipNext | PlayerCommand::SkipPrevious
                if self.repeat_studio.is_active() =>
            {
                Some(1) // stop if track changed, else on_manual_seek(0)
            }
            PlayerCommand::Play | PlayerCommand::TogglePlayPause
                if self.repeat_studio.is_active() =>
            {
                Some(2) // stop if track changed (Play on a finished track moves the queue)
            }
            _ => None,
        };
        if repeat_studio_cmd_action == Some(0) {
            self.end_repeat_studio();
        }

        let coord_effects = self.coordinator.handle_remote_command(command);
        effects.extend(
            coord_effects
                .into_iter()
                .map(UnifiedAudioEffect::Coordinator),
        );

        if matches!(repeat_studio_cmd_action, Some(1 | 2)) && self.repeat_studio.is_active() {
            let track_after = self
                .coordinator
                .queue_for(self.repeat_studio.source())
                .and_then(|(q, _)| q.current_track().map(|t| t.id.clone()));
            if track_after != track_before {
                self.end_repeat_studio();
            } else if repeat_studio_cmd_action == Some(1) {
                self.repeat_studio.on_manual_seek(0);
            }
        }

        self.sync_active_channel_from_coordinator(will_claim_playback);

        if was_adhkar_stop || was_mushaf_queue_stop {
            self.restore_main_if_idle(&mut effects);
        }

        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Convenience helper loading a track queue onto `source`.
    pub fn load_queue(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: u32,
        auto_play: bool,
    ) -> UnifiedAudioTransition {
        self.dispatch_command(PlayerCommand::LoadQueue {
            source,
            tracks,
            start_index,
            auto_play,
        })
    }

    /// Starts a structured Hisnul Muslim Adhkar playback session atomically.
    pub fn start_adhkar_session(
        &mut self,
        category_id: impl Into<String>,
        category_title: impl Into<String>,
        items: Vec<AdhkarItemSpec>,
        start_index: usize,
        auto_play: bool,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let mut effects = Vec::new();
        if auto_play {
            self.stop_mic_for_playback(&mut effects);
            self.stop_word_if_playing(&mut effects);
            self.pause_mushaf_player_for_handover(&mut effects);
            self.pending_mushaf_restore = None;
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
        }

        let coord_effects = self.coordinator.start_adhkar_session(
            category_id,
            category_title,
            items,
            start_index,
            auto_play,
        )?;
        effects.extend(
            coord_effects
                .into_iter()
                .map(UnifiedAudioEffect::Coordinator),
        );

        if (auto_play || self.active_channel == AudioChannel::Idle)
            && self.coordinator.active_source() == Some(AudioSourceKind::Adhkar)
        {
            self.active_channel = AudioChannel::Adhkar;
        }
        Ok(self.build_transition(effects))
    }

    /// Toggles CarPlay / car mode (`LockScreenService.setCarMode`).
    pub fn set_car_mode(&mut self, enabled: bool) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_car_mode(enabled)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Sets the CarPlay Now Playing ayah label for the Main player (`LockScreenService.setCarAyahLabel`).
    pub fn set_car_ayah_label(&mut self, label: Option<String>) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_car_ayah_label(label)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }
}
