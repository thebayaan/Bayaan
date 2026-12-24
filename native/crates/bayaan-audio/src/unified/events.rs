//! Native player reports and the sleep timer.

use super::{
    UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition, playback_failure_notice,
};
use crate::queue::SleepTimer;
use crate::repeat_studio::RepeatStudioAction;
#[cfg(doc)]
use crate::repeat_studio::RepeatStudioController;
use bayaan_models::{AudioSourceKind, BayaanResult, PlaybackStatus};

impl UnifiedAudioState {
    /// Syncs current playback position (ms) into the coordinator or active Mushaf controller
    /// (preserves `transition_seq` without emitting observer spam).
    pub fn sync_position_ms(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> UnifiedAudioTransition {
        self.sync_position_ms_at(source, position_ms, None, true)
    }

    /// Syncs current playback position (ms) with explicit clock timestamp and seek-settle control,
    /// evaluating Rust-owned [`RepeatStudioController`] when active on `source` (`MAJOR-3`).
    pub fn sync_position_ms_at(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
        now_ms: Option<u64>,
        enforce_seek_settle: bool,
    ) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            self.mushaf_player.set_position_ms(position_ms);
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let mut effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .on_position_update(source, position_ms)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();

        if self.repeat_studio.is_active()
            && !self.mushaf_owns_channel()
            && !self.coordinator.ignores_position(source)
        {
            match self
                .repeat_studio
                .tick(source, position_ms, now_ms, enforce_seek_settle)
            {
                RepeatStudioAction::None => {}
                RepeatStudioAction::SeekToMs { position_ms, .. } => {
                    effects.extend(
                        self.coordinator
                            .seek_source(source, position_ms)
                            .into_iter()
                            .map(UnifiedAudioEffect::Coordinator),
                    );
                }
                RepeatStudioAction::CompleteAndPause => {
                    // Primary pause transition (`PlaybackStatus::Paused`, matching `PlayerCommand::Pause`):
                    // do NOT unconditionally emit `PauseAllAmbient` so native ambient sync honors
                    // `ambientMixer.pauseWithMain` (`MINOR-2`).
                    effects.extend(
                        self.coordinator
                            .complete_repeat_studio_and_pause(source)
                            .into_iter()
                            .map(UnifiedAudioEffect::Coordinator),
                    );
                }
            }
        }

        self.build_snapshot(effects, Vec::new())
    }

    /// Notifies the coordinator (or active Mushaf controller) that `source` finished loading and is ready/playing.
    pub fn on_track_ready(
        &mut self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            self.mushaf_player.set_duration_ms(duration_ms);
            self.mushaf_player.set_buffering(false);
            let mut effects = Vec::new();
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }
        let coord_effects = self.coordinator.on_track_ready(source, duration_ms);
        let effects = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Notifies the unified state machine of native buffering transitions on `source`.
    ///
    /// Returns an unchanged snapshot (`transition_seq` preserved) when buffering status did not change.
    pub fn on_buffering(
        &mut self,
        source: AudioSourceKind,
        buffering: bool,
    ) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            if !self.mushaf_player.set_buffering(buffering) {
                return self.build_snapshot(Vec::new(), Vec::new());
            }
            let mut effects = Vec::new();
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }
        let before = self.coordinator.playback_state().status;
        let coord_effects = self.coordinator.on_buffering(source, buffering);
        let after = self.coordinator.playback_state().status;
        if before == after && coord_effects.is_empty() {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let effects = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Records an unexpected external OS pause (headphones unplugged, call, another app) on `source`
    /// without emitting a redundant imperative `Pause` effect (`audio_contract_reference.json:157`).
    pub fn on_external_pause(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        if source == AudioSourceKind::Mushaf && self.mushaf_player.is_active() {
            let mfx = self.mushaf_player.on_external_pause();
            if mfx.is_empty() {
                return self.build_snapshot(Vec::new(), Vec::new());
            }
            let mut effects: Vec<UnifiedAudioEffect> = mfx
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer)
                .collect();
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }
        let before = self.coordinator.playback_state().status;
        let coord_effects = self.coordinator.on_external_pause(source);
        let after = self.coordinator.playback_state().status;
        if before == after && coord_effects.is_empty() {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let effects = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Notifies the coordinator that the active track on `source` ended naturally.
    pub fn on_track_ended(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        self.on_track_ended_at(source, None)
    }

    /// Notifies the coordinator that the active track on `source` ended naturally, evaluating
    /// `SleepTimer::EndOfSurah` and Rust-owned [`RepeatStudioController`] EOF loops cleanly.
    pub fn on_track_ended_at(
        &mut self,
        source: AudioSourceKind,
        now_ms: Option<u64>,
    ) -> UnifiedAudioTransition {
        if self.repeat_studio.is_active()
            && self.repeat_studio.source() == source
            && !self.mushaf_owns_channel()
        {
            if self.coordinator.consume_end_of_surah_sleep_timer() {
                self.repeat_studio.stop();
                let mut effects: Vec<UnifiedAudioEffect> = self
                    .coordinator
                    .complete_repeat_studio_at_track_end(source)
                    .into_iter()
                    .map(UnifiedAudioEffect::Coordinator)
                    .collect();
                if self.ambient.any_playing() {
                    self.pause_all_ambient_tracks(&mut effects);
                }
                return self.build_transition(effects);
            }
            match self.repeat_studio.on_track_ended(source, now_ms) {
                RepeatStudioAction::SeekToMs { position_ms, .. } => {
                    let effects: Vec<UnifiedAudioEffect> = self
                        .coordinator
                        .seek_and_resume_source(source, position_ms)
                        .into_iter()
                        .map(UnifiedAudioEffect::Coordinator)
                        .collect();
                    return self.build_transition(effects);
                }
                RepeatStudioAction::CompleteAndPause => {
                    // Leave ambient to the native sync, which fades it out on `Ended`.
                    let effects: Vec<UnifiedAudioEffect> = self
                        .coordinator
                        .complete_repeat_studio_at_track_end(source)
                        .into_iter()
                        .map(UnifiedAudioEffect::Coordinator)
                        .collect();
                    return self.build_transition(effects);
                }
                RepeatStudioAction::None => {}
            }
        }

        let coord_effects = self.coordinator.on_track_ended(source);
        let mut effects: Vec<UnifiedAudioEffect> = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);

        // Per `ExpoAudioProvider.tsx:646-700`, when Main reaches Ended (end of queue or sleep timer),
        // pause active ambient overlay tracks so nature sounds don't loop forever over silence.
        if source == AudioSourceKind::Main
            && matches!(
                self.coordinator.playback_state().status,
                PlaybackStatus::Ended | PlaybackStatus::Paused
            )
            && self.ambient.any_playing()
        {
            self.pause_all_ambient_tracks(&mut effects);
        }

        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Notifies the coordinator that `source` failed to load.
    pub fn on_load_failed(
        &mut self,
        source: AudioSourceKind,
        error_message: String,
    ) -> UnifiedAudioTransition {
        let silent = self.coordinator.failure_is_silent(source);
        let coord_effects = self
            .coordinator
            .on_load_failed(source, error_message.clone());
        let mut effects: Vec<UnifiedAudioEffect> = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);
        if source == AudioSourceKind::Mushaf {
            self.restore_main_if_idle(&mut effects);
        }
        let notices = if source != AudioSourceKind::Ambient && !silent {
            vec![playback_failure_notice(&error_message)]
        } else {
            Vec::new()
        };
        self.build_transition_with_notices(effects, notices)
    }

    // ── Queue Management, Shuffle, Repeat, CarPlay & Rewayah Notices ─────────

    /// Configures or cancels the sleep timer (`EndOfSurah` or `Minutes(u32)`).
    pub fn set_sleep_timer(
        &mut self,
        timer: Option<SleepTimer>,
    ) -> BayaanResult<UnifiedAudioTransition> {
        self.coordinator.set_sleep_timer(timer)?;
        Ok(self.build_transition(Vec::new()))
    }

    /// Advances a `Minutes` sleep timer by `elapsed_ms`.
    ///
    /// On expiry, pauses BOTH the coordinator (`Main`/`Adhkar`) and `MushafPlaybackController`.
    pub fn on_sleep_timer_tick(&mut self, elapsed_ms: u64) -> UnifiedAudioTransition {
        let had_timer = self.coordinator.sleep_timer().is_some();
        let coord_effects = self.coordinator.on_sleep_timer_tick(elapsed_ms);
        let expired = had_timer && self.coordinator.sleep_timer().is_none();

        let mut effects: Vec<UnifiedAudioEffect> = coord_effects
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        if expired {
            self.pause_mushaf_player_if_running(&mut effects);
            if self.mushaf_owns_channel() {
                self.push_lock_screen_update(&mut effects);
            }
            self.pause_all_ambient_tracks(&mut effects);
        }
        if effects.is_empty() {
            self.build_snapshot(Vec::new(), Vec::new())
        } else {
            self.build_transition(effects)
        }
    }

    // ── Internal Helpers ─────────────────────────────────────────────────────
}
