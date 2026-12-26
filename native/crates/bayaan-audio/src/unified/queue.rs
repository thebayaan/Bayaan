//! Queue editing and repeat settings.

use super::{AudioSessionMode, UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition};
use bayaan_models::{AudioSourceKind, AudioTrack, BayaanResult, VerseKey};

impl UnifiedAudioState {
    /// Returns an immutable view of a primary channel's queue and repeat mode (`Main` or `Mushaf`).
    pub fn queue_for(
        &self,
        source: AudioSourceKind,
    ) -> Option<(&crate::AudioQueue, bayaan_models::RepeatMode)> {
        self.coordinator.queue_for(source)
    }

    /// Inserts `track` immediately after the currently active track on `source`.
    pub fn queue_play_next(
        &mut self,
        source: AudioSourceKind,
        track: AudioTrack,
    ) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_play_next(source, track)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Appends `tracks` to `source`'s queue.
    pub fn queue_add(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
    ) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_add(source, tracks)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.sync_active_channel_from_coordinator(false);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Removes the track at `index` from `source`'s queue.
    pub fn queue_remove(
        &mut self,
        source: AudioSourceKind,
        index: usize,
    ) -> UnifiedAudioTransition {
        let removes_studio_track = self.repeat_studio.source() == source
            && self
                .coordinator
                .queue_for(source)
                .is_some_and(|(queue, _)| {
                    queue.current_index() == index && queue.current_track().is_some()
                });
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_remove(source, index)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        if removes_studio_track {
            self.end_repeat_studio();
        }
        self.sync_active_channel_from_coordinator(false);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Reorders item `from` to `to` in `source`'s queue while keeping the active track pinned.
    pub fn queue_reorder(
        &mut self,
        source: AudioSourceKind,
        from: usize,
        to: usize,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_reorder(source, from, to)?
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        Ok(self.build_transition(effects))
    }

    /// Jumps directly to `index` in `source`'s queue.
    pub fn queue_jump_to(
        &mut self,
        source: AudioSourceKind,
        index: usize,
        auto_play: bool,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let mut effects = Vec::new();
        if auto_play && source != AudioSourceKind::Ambient {
            self.stop_mic_for_playback(&mut effects);
            self.stop_word_if_playing(&mut effects);
            if source != AudioSourceKind::Mushaf {
                self.pause_mushaf_player_for_handover(&mut effects);
                self.pending_mushaf_restore = None;
            }
            self.set_session_mode(AudioSessionMode::Playback, &mut effects);
        }
        let coord_fx = self.coordinator.queue_jump_to(source, index, auto_play)?;
        if self.repeat_studio.source() == source {
            self.end_repeat_studio();
        }
        effects.extend(coord_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
        self.sync_active_channel_from_coordinator(auto_play);
        let mut notices = Vec::new();
        self.observe_main_track_rewayah(&mut notices);
        Ok(self.build_transition_with_notices(effects, notices))
    }

    /// Clears `source`'s queue cleanly without disturbing other active channels (`#503`).
    pub fn queue_clear(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_clear(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        if self.repeat_studio.source() == source {
            self.end_repeat_studio();
        }
        if source == AudioSourceKind::Main {
            self.last_announced_rewayah_key = None;
        }
        self.sync_active_channel_from_coordinator(false);
        self.build_transition(effects)
    }

    /// Removes all upcoming tracks strictly after the currently active track ("Clear Up Next").
    pub fn queue_clear_up_next(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_clear_up_next(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Deterministically shuffles `source`'s queue keeping the current track at index `0`.
    pub fn queue_shuffle(&mut self, source: AudioSourceKind, seed: u64) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_shuffle(source, seed)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Restores the pre-shuffle track order on `source`.
    pub fn queue_unshuffle(&mut self, source: AudioSourceKind) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_unshuffle(source)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// One-shot Fisher-Yates shuffle of upcoming tracks (`current_index + 1..`), keeping
    /// `0..=current_index` untouched (`playerStore.ts::shuffleUpNext`).
    pub fn queue_shuffle_up_next(
        &mut self,
        source: AudioSourceKind,
        seed: u64,
    ) -> UnifiedAudioTransition {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .queue_shuffle_up_next(source, seed)
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Cycles repeat mode (`Off -> All -> One -> Off`).
    pub fn cycle_repeat_mode(&mut self) -> UnifiedAudioTransition {
        if self.repeats_the_source_in_front() {
            self.repeat_studio.stop();
        }
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .cycle_repeat_mode()
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        self.build_transition(effects)
    }

    /// Configures a Hifz verse A-B repeat range on `source`.
    pub fn set_verse_repeat_range(
        &mut self,
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remaining_repeats: u32,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let effects: Vec<UnifiedAudioEffect> = self
            .coordinator
            .set_verse_repeat_range(source, start, end, remaining_repeats)?
            .into_iter()
            .map(UnifiedAudioEffect::Coordinator)
            .collect();
        Ok(self.build_transition(effects))
    }
}
