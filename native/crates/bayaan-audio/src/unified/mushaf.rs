//! Mushaf verse-by-verse playback.

use super::{
    AudioChannel, AudioSessionMode, UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition,
};
use crate::coordinator::AudioEffect;
use crate::mushaf_player::{
    MushafPlaybackConfig, MushafPlaybackController, MushafPlayerEffect, MushafVerseEndpoint,
    SurahTimings, parse_cdn_timestamps_json,
};
#[cfg(doc)]
use crate::timing_numbering::TimingNumbering;
use crate::timing_numbering::{AudioUnitRange, TimingSetClass};
use bayaan_models::{AudioSourceKind, BayaanResult, RewayahId};

impl UnifiedAudioState {
    /// Attaches a set-voted [`TimingNumbering`] to the active Mushaf session and refreshes
    /// lock-screen metadata when Mushaf owns the active channel.
    pub fn mushaf_set_resolved_numbering(
        &mut self,
        numbering: crate::TimingNumbering,
    ) -> UnifiedAudioTransition {
        self.mushaf_player.set_resolved_numbering(numbering);
        let mut effects = Vec::new();
        let mut notices = Vec::new();
        if self.active_channel == AudioChannel::Mushaf && self.mushaf_player.is_active() {
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Follows a switch of the shown mushaf: verse labels and repeat units use its numbering,
    /// and the lock screen is relabelled when Mushaf owns it. Playback does not move.
    pub fn mushaf_set_displayed_rewayah(&mut self, rewayah: RewayahId) -> UnifiedAudioTransition {
        self.mushaf_player.set_mushaf_rewayah(rewayah);
        let mut effects = Vec::new();
        self.push_mushaf_lock_screen_if_active(&mut effects);
        self.build_transition(effects)
    }

    /// Caches a set-level [`crate::TimingSetClass`] for `rewayat_id` on the Mushaf controller.
    pub fn mushaf_set_timing_set_class(
        &mut self,
        rewayat_id: impl Into<String>,
        set_class: Option<crate::TimingSetClass>,
    ) {
        self.mushaf_player
            .set_timing_set_class(rewayat_id, set_class);
    }

    /// Caches the catalog surah allow-list for `rewayat_id` on the Mushaf controller (`MAJOR-4`).
    pub fn mushaf_set_available_surahs(
        &mut self,
        rewayat_id: impl Into<String>,
        surahs: Option<Vec<u16>>,
    ) {
        self.mushaf_player.set_available_surahs(rewayat_id, surahs);
    }

    /// Routes iOS CarPlay Next/Previous to Mushaf verse stepping while Mushaf holds lock screen
    /// (`LockScreenService.skipMushafVerseIfHeld`). Returns `None` when Mushaf does not hold it.
    pub fn skip_mushaf_verse_if_held<F>(
        &mut self,
        forward: bool,
        local_lookup: F,
    ) -> Option<UnifiedAudioTransition>
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf || !self.mushaf_player.is_active() {
            return None;
        }
        let transition = if forward {
            self.mushaf_next_verse_with_lookup(local_lookup)
        } else {
            self.mushaf_previous_verse_with_lookup(local_lookup)
        };
        Some(transition)
    }

    /// Starts Mushaf ayah-by-ayah playback atomically, consulting `local_lookup(rewayat_id, surah)`
    /// BEFORE falling back to CDN `FetchTimestamps`.
    ///
    /// Atomically stops any active mic session, stops any Word clip, and pauses `Main`/`Adhkar`.
    pub fn mushaf_start_with_lookup<F>(
        &mut self,
        config: MushafPlaybackConfig,
        mut local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        let surah = config.surah.clamp(1, 114);
        let preloaded = local_lookup(&config.rewayat_id, surah);
        self.mushaf_start(config, preloaded)
    }

    /// Starts Mushaf ayah-by-ayah playback with optional preloaded local timings.
    pub fn mushaf_start(
        &mut self,
        config: MushafPlaybackConfig,
        preloaded_timings: Option<SurahTimings>,
    ) -> UnifiedAudioTransition {
        let mut effects = Vec::new();
        let prior_owner = match self.active_channel {
            AudioChannel::Main => Some(AudioSourceKind::Main),
            AudioChannel::Adhkar => Some(AudioSourceKind::Adhkar),
            _ => self.coordinator.active_source(),
        };

        self.stop_mic_for_playback(&mut effects);
        self.stop_word_if_playing(&mut effects);
        self.end_repeat_studio();
        // #503 Invariant 1: pause prior owner directly WITHOUT flashing outgoing lock-screen metadata
        // (and NEVER flashing Main during Adhkar -> Mushaf takeover).
        self.pause_coordinator_silently_for_handover(&mut effects);
        self.coordinator
            .relinquish_active_source_for_external_owner();
        self.set_session_mode(AudioSessionMode::Playback, &mut effects);

        let mushaf_effects = self.mushaf_player.start(config, preloaded_timings);
        effects.extend(
            mushaf_effects
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer),
        );

        let mut notices = Vec::new();
        if self.mushaf_player.is_active() {
            self.active_channel = AudioChannel::Mushaf;
            self.pending_mushaf_restore = if self.mushaf_player.is_loading() {
                prior_owner
            } else {
                None
            };
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        } else {
            self.pending_mushaf_restore = None;
            self.restore_after_mushaf_ended(prior_owner, &mut effects);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Feeds CDN or locally loaded ayah timings into the active Mushaf session.
    pub fn mushaf_provide_timestamps(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        timings: SurahTimings,
    ) -> UnifiedAudioTransition {
        // #503 Invariant 2: if another channel took ownership while Mushaf was loading, do not
        // load over it. The session stays paused and loading, and resuming asks for them again.
        if self.active_channel != AudioChannel::Mushaf {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .provide_timestamps(rewayat_id, surah, timings)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();

        let mut notices = Vec::new();
        if !self.mushaf_player.is_active() {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else {
            self.pending_mushaf_restore = None;
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Completes a pending set-level timing vote for `rewayat_id` and activates any Mushaf
    /// surah that was awaiting the vote verdict (`MAJOR-1`).
    pub fn mushaf_complete_timing_vote(
        &mut self,
        rewayat_id: &str,
        set_class: TimingSetClass,
    ) -> UnifiedAudioTransition {
        if self.active_channel != AudioChannel::Mushaf {
            return self.complete_timing_vote_behind(rewayat_id, set_class);
        }
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .complete_timing_vote(rewayat_id, set_class)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();

        let mut notices = Vec::new();
        if !self.mushaf_player.is_active() {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else if !effects.is_empty() {
            self.pending_mushaf_restore = None;
            self.push_mushaf_lock_screen_if_active(&mut effects);
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// The vote while another source has the channel (`#503` Invariant 2): only a surah that a
    /// verse step moved into loads, paused. Any other wait is left for the resume, which asks again.
    fn complete_timing_vote_behind(
        &mut self,
        rewayat_id: &str,
        set_class: TimingSetClass,
    ) -> UnifiedAudioTransition {
        if !self.mushaf_player.step_awaits_timing_vote() {
            self.mushaf_player
                .set_timing_set_class(rewayat_id, Some(set_class));
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .complete_timing_vote(rewayat_id, set_class)
            .into_iter()
            .filter(|effect| matches!(effect, MushafPlayerEffect::LoadSurahAudio { .. }))
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        // Nothing loads for the vote of another set.
        if effects.is_empty() {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let mut notices = Vec::new();
        self.maybe_push_untracked_mushaf_notice(&mut notices);
        self.build_transition_with_notices(effects, notices)
    }

    /// Handles a native audio/timestamps load failure on the Mushaf channel (`#503` Invariant 5).
    ///
    /// Stops the failed Mushaf player cleanly and restores the prior owner (`Main` or `Adhkar`)
    /// in `Paused` state when available — or falls back to `Idle` + `ClearLockScreen`. It raises no
    /// notice: the reader that started the playback shows the exact reason itself.
    pub fn mushaf_on_load_failed(&mut self, _error_message: String) -> UnifiedAudioTransition {
        let owns_channel = self.active_channel == AudioChannel::Mushaf;
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .stop()
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        let restore = self.pending_mushaf_restore.take();
        if owns_channel {
            self.restore_after_mushaf_ended(restore, &mut effects);
        }
        self.build_transition(effects)
    }

    /// Updates verse and range repeat counts on the Mushaf A-B repeat studio (cleanly resetting
    /// play counters).
    pub fn mushaf_set_repeat_counts(
        &mut self,
        verse_repeat: u32,
        range_repeat: u32,
    ) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .set_repeat_counts(verse_repeat, range_repeat)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        }
        self.build_transition(effects)
    }

    /// Updates or clears the inclusive A-B verse range on the Mushaf player (cleanly resetting
    /// play counters).
    pub fn mushaf_set_range(
        &mut self,
        start: Option<MushafVerseEndpoint>,
        end: Option<MushafVerseEndpoint>,
    ) -> UnifiedAudioTransition {
        self.mushaf_player.set_range(start, end);
        self.build_transition(Vec::new())
    }

    /// As [`Self::mushaf_set_range`], for verses that can be a part of a Hafs verse.
    pub fn mushaf_set_unit_range(&mut self, units: AudioUnitRange) -> UnifiedAudioTransition {
        self.mushaf_player.set_unit_range(units);
        self.build_transition(Vec::new())
    }

    /// Parses CDN timestamp JSON and feeds it into the active Mushaf session.
    pub fn mushaf_provide_timestamps_json(
        &mut self,
        rewayat_id: &str,
        surah: u16,
        json: &str,
    ) -> BayaanResult<UnifiedAudioTransition> {
        let timings = parse_cdn_timestamps_json(json)?;
        Ok(self.mushaf_provide_timestamps(rewayat_id, surah, timings))
    }

    /// Advances the Mushaf follow-along tick, consulting `local_lookup` on cross-surah range loops.
    pub fn mushaf_tick_with_lookup<F>(
        &mut self,
        position_ms: u64,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf {
            return self.build_snapshot(Vec::new(), Vec::new());
        }
        let prev_ayah = self.mushaf_player.current_ayah();
        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .tick_with_lookup(position_ms, local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else if self.mushaf_player.current_ayah() != prev_ayah
            || self.mushaf_player.current_surah() != prev_surah
        {
            self.push_mushaf_lock_screen_if_active(&mut effects);
        }
        let notices = self.untracked_notices_on_entry(prev_surah);
        if effects.is_empty() {
            self.build_snapshot(Vec::new(), Vec::new())
        } else {
            self.build_transition_with_notices(effects, notices)
        }
    }

    /// Advances Mushaf playback to the next verse, consulting `local_lookup` on surah boundaries.
    pub fn mushaf_next_verse_with_lookup<F>(&mut self, local_lookup: F) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf {
            return self.step_paused_mushaf(|player| player.next_verse_with_lookup(local_lookup));
        }
        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .next_verse_with_lookup(local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else {
            self.push_mushaf_lock_screen_if_active(&mut effects);
        }
        let notices = self.untracked_notices_on_entry(prev_surah);
        self.build_transition_with_notices(effects, notices)
    }

    /// Steps Mushaf playback to the previous verse of the surah (see
    /// [`crate::MushafPlaybackController::previous_verse_with_lookup`]).
    pub fn mushaf_previous_verse_with_lookup<F>(
        &mut self,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf {
            return self
                .step_paused_mushaf(|player| player.previous_verse_with_lookup(local_lookup));
        }
        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .previous_verse_with_lookup(local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.push_mushaf_lock_screen_if_active(&mut effects);
        let notices = self.untracked_notices_on_entry(prev_surah);
        self.build_transition_with_notices(effects, notices)
    }

    /// Next / previous verse of a paused session that another source has the channel from
    /// (`skipVerse`, `store/mushafPlayerStore.ts`): it moves and stays paused, and that source
    /// keeps the player and the lock screen (`#503` Invariant 2). Resuming goes to the verse
    /// reached.
    ///
    /// Nothing moves into a surah whose timings are not at hand: timings that arrive while another
    /// source has the channel are not loaded. A surah that only waits for the vote on their
    /// numbering is moved into, and loads when the vote is in.
    fn step_paused_mushaf<F>(&mut self, step: F) -> UnifiedAudioTransition
    where
        F: FnOnce(&mut MushafPlaybackController) -> Vec<MushafPlayerEffect>,
    {
        if !self.mushaf_player.is_active() || !self.mushaf_player.is_paused() {
            return self.build_transition(Vec::new());
        }
        let mut stepped = self.mushaf_player.clone();
        let step_effects = step(&mut stepped);
        if step_effects.is_empty() || (stepped.is_loading() && !stepped.awaits_timing_vote()) {
            return self.build_transition(Vec::new());
        }
        // After a word clip or the microphone the player still holds this recitation.
        let player_holds_it = self.coordinator.has_external_owner();
        let entered_surah = stepped.current_surah() != self.mushaf_player.current_surah();
        stepped.seek_on_next_resume();
        self.mushaf_player = stepped;

        // Only what a host must know: the track of a surah moved into or the samples its vote
        // needs, the end of the session, and a seek when it is this recitation's audio that would
        // move.
        let effects = step_effects
            .into_iter()
            .filter(|effect| match effect {
                MushafPlayerEffect::LoadSurahAudio { .. }
                | MushafPlayerEffect::FetchTimingVoteSamples { .. }
                | MushafPlayerEffect::StopPlayer => true,
                MushafPlayerEffect::SeekToMs { .. } => player_holds_it,
                _ => false,
            })
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        let mut notices = Vec::new();
        if entered_surah {
            self.maybe_push_untracked_mushaf_notice(&mut notices);
        }
        self.build_transition_with_notices(effects, notices)
    }

    /// Handles natural end-of-surah in Mushaf playback, consulting `local_lookup` BEFORE CDN fallback.
    pub fn mushaf_on_surah_ended_with_lookup<F>(
        &mut self,
        local_lookup: F,
    ) -> UnifiedAudioTransition
    where
        F: FnMut(&str, u16) -> Option<SurahTimings>,
    {
        if self.active_channel != AudioChannel::Mushaf || !self.mushaf_player.is_active() {
            return self.build_transition(Vec::new());
        }

        // Check `SleepTimer::EndOfSurah` before repeating or advancing to the next surah!
        if self.coordinator.consume_end_of_surah_sleep_timer() {
            let mut effects: Vec<UnifiedAudioEffect> = self
                .mushaf_player
                .pause()
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer)
                .collect();
            self.pause_all_ambient_tracks(&mut effects);
            self.push_mushaf_lock_screen_if_active(&mut effects);
            return self.build_transition(effects);
        }

        let prev_surah = self.mushaf_player.current_surah();
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .on_surah_ended_with_lookup(local_lookup)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !self.mushaf_player.is_active() && self.active_channel == AudioChannel::Mushaf {
            let restore = self.pending_mushaf_restore.take();
            self.restore_after_mushaf_ended(restore, &mut effects);
        } else {
            self.push_mushaf_lock_screen_if_active(&mut effects);
        }
        let notices = self.untracked_notices_on_entry(prev_surah);
        self.build_transition_with_notices(effects, notices)
    }

    /// Seeks within the surah for the lock screen or a progress bar.
    pub(super) fn mushaf_seek_to(&mut self, position_ms: u64) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .seek_to(position_ms)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        if !effects.is_empty() {
            self.push_mushaf_lock_screen_if_active(&mut effects);
        }
        self.build_transition(effects)
    }

    /// Sets playback speed on the Mushaf player.
    pub fn mushaf_set_rate(&mut self, rate: f32) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .set_rate(rate)
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.push_mushaf_lock_screen_if_active(&mut effects);
        self.build_transition(effects)
    }

    /// Pauses the active Mushaf session.
    pub fn mushaf_pause(&mut self) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .pause()
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.push_mushaf_lock_screen_if_active(&mut effects);
        self.build_transition(effects)
    }

    /// Resumes a paused Mushaf session, atomically pausing any competing playback or open mic.
    pub fn mushaf_resume(&mut self) -> UnifiedAudioTransition {
        if !self.mushaf_player.is_active() || !self.mushaf_player.is_paused() {
            return self.build_transition(Vec::new());
        }
        let mut effects = Vec::new();
        self.stop_mic_for_playback(&mut effects);
        self.stop_word_if_playing(&mut effects);
        self.pause_coordinator_silently_for_handover(&mut effects);
        self.coordinator
            .relinquish_active_source_for_external_owner();
        self.set_session_mode(AudioSessionMode::Playback, &mut effects);

        effects.extend(
            self.mushaf_player
                .resume()
                .into_iter()
                .map(UnifiedAudioEffect::MushafPlayer),
        );
        self.active_channel = AudioChannel::Mushaf;
        self.push_mushaf_lock_screen_if_active(&mut effects);
        self.build_transition(effects)
    }

    /// Stops and clears the Mushaf playback session.
    ///
    /// Enforces `LockScreenService.ts:617-629`: when Mushaf stops cleanly and Adhkar does NOT hold
    /// the lock screen, restores Main's paused lock-screen entry if Main has a loaded track;
    /// otherwise clears lock-screen controls cleanly.
    pub fn mushaf_stop(&mut self) -> UnifiedAudioTransition {
        let mut effects: Vec<UnifiedAudioEffect> = self
            .mushaf_player
            .stop()
            .into_iter()
            .map(UnifiedAudioEffect::MushafPlayer)
            .collect();
        self.pending_mushaf_restore = None;
        if self.active_channel == AudioChannel::Mushaf {
            if self.coordinator.has_main_track()
                && self.coordinator.active_source() != Some(AudioSourceKind::Adhkar)
            {
                let restore_fx = self.coordinator.restore_main_paused_lock_screen();
                effects.extend(restore_fx.into_iter().map(UnifiedAudioEffect::Coordinator));
                self.active_channel = AudioChannel::Main;
            } else {
                self.active_channel = AudioChannel::Idle;
                effects.push(UnifiedAudioEffect::Coordinator(
                    AudioEffect::ClearLockScreen,
                ));
            }
        }
        self.build_transition(effects)
    }

    // ── Word Study Ephemeral Channel ─────────────────────────────────────────
}
