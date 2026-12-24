//! Queue loading and editing for `Main` and `Mushaf`.

use super::{AdhkarItemSpec, AudioCoordinator, AudioEffect, PendingMushafHandoff};
use crate::queue::{AudioQueue, QueueRemovalOutcome};
use bayaan_models::{AudioSourceKind, AudioTrack, BayaanError, BayaanResult, PlaybackStatus};

impl AudioCoordinator {
    /// Returns immutable access to `Main`'s queue.
    pub const fn main_queue(&self) -> &AudioQueue {
        &self.main.queue
    }

    /// Returns mutable access to `Main`'s queue (for enqueue, play_next, remove, reorder, shuffle).
    pub fn main_queue_mut(&mut self) -> &mut AudioQueue {
        &mut self.main.queue
    }

    /// Returns immutable access to `Mushaf`'s queue.
    pub const fn mushaf_queue(&self) -> &AudioQueue {
        &self.mushaf.queue
    }

    /// Returns mutable access to `Mushaf`'s queue.
    pub fn mushaf_queue_mut(&mut self) -> &mut AudioQueue {
        &mut self.mushaf.queue
    }

    /// Advances Mushaf playback to the next surah's tracks, guaranteeing Mushaf
    /// takes/retains authoritative lock-screen ownership without flashing `Main`.
    pub fn advance_mushaf_surah(&mut self, next_surah_tracks: Vec<AudioTrack>) -> Vec<AudioEffect> {
        self.handle_load_queue(AudioSourceKind::Mushaf, next_surah_tracks, 0, true)
    }

    /// Inserts `track` immediately after the active track on `source` (`Main` or `Mushaf`).
    ///
    /// If the queue was empty, cues `track` paused at index `0` without stealing lock-screen
    /// ownership from another active channel.
    pub fn queue_play_next(
        &mut self,
        source: AudioSourceKind,
        mut track: AudioTrack,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        track.source = source;
        let was_empty = self.primary_channel(source).queue.is_empty();
        if was_empty {
            return self.handle_load_queue(source, vec![track], 0, false);
        }
        self.primary_channel_mut(source).queue.play_next(track);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Appends `tracks` to `source`'s queue (`playerStore.ts::addToQueue`).
    ///
    /// When the queue had no current track, cues index `0` paused without stealing ownership
    /// from another active channel.
    pub fn queue_add(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
    ) -> Vec<AudioEffect> {
        if tracks.is_empty() || !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let normalized: Vec<AudioTrack> = tracks
            .into_iter()
            .map(|mut t| {
                t.source = source;
                t
            })
            .collect();
        if self.primary_channel(source).queue.is_empty() {
            return self.handle_load_queue(source, normalized, 0, false);
        }
        self.primary_channel_mut(source)
            .queue
            .enqueue_many(normalized);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Removes the item at `index` from `source`'s queue (`services/player/store/queueRemoval.ts`).
    pub fn queue_remove(&mut self, source: AudioSourceKind, index: usize) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let was_running = self.primary_channel(source).is_actively_running();
        let Some((_removed, outcome)) = self
            .primary_channel_mut(source)
            .queue
            .remove_with_outcome(index)
        else {
            return Vec::new();
        };

        let mut effects = Vec::new();
        match outcome {
            QueueRemovalOutcome::NoChange => {}
            QueueRemovalOutcome::Emptied => {
                let channel = self.primary_channel_mut(source);
                channel.status = PlaybackStatus::Idle;
                channel.loading_auto_play = false;
                channel.position_ms = 0;
                channel.duration_ms = 0;
                channel.error_message = None;
                effects.push(AudioEffect::Stop { source });
                if self.active_source == Some(source) {
                    self.active_source = None;
                    effects.push(AudioEffect::ClearLockScreen);
                }
            }
            QueueRemovalOutcome::CurrentUnchanged => {
                if self.active_source == Some(source) {
                    self.push_lock_screen_update(&mut effects);
                }
            }
            QueueRemovalOutcome::NewCurrent { track, .. } => {
                let track = *track;
                let is_active = self.active_source == Some(source);
                let may_load = self.paused_cue_may_claim(source);
                let channel = self.primary_channel_mut(source);
                channel.position_ms = 0;
                channel.error_message = None;
                channel.sync_duration_from_current_track();
                if was_running && is_active {
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    channel.status = PlaybackStatus::Paused;
                    channel.loading_auto_play = false;
                    if may_load {
                        effects.push(AudioEffect::LoadPaused {
                            source,
                            track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    } else {
                        // Loading now would replace the owner's audio in the shared player.
                        channel.needs_reload = true;
                    }
                }
                if is_active {
                    self.push_lock_screen_update(&mut effects);
                }
            }
        }
        effects
    }

    /// Reorders item `from` to `to` in `source`'s queue while keeping the active track pinned.
    pub fn queue_reorder(
        &mut self,
        source: AudioSourceKind,
        from: usize,
        to: usize,
    ) -> BayaanResult<Vec<AudioEffect>> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Err(BayaanError::InvalidArgument {
                message: format!("queue_reorder unsupported for {source:?}"),
            });
        }
        self.primary_channel_mut(source).queue.reorder(from, to)?;
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        Ok(effects)
    }

    /// Jumps directly to `index` in `source`'s queue.
    pub fn queue_jump_to(
        &mut self,
        source: AudioSourceKind,
        index: usize,
        auto_play: bool,
    ) -> BayaanResult<Vec<AudioEffect>> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Err(BayaanError::InvalidArgument {
                message: format!("queue_jump_to unsupported for {source:?}"),
            });
        }
        let track = self
            .primary_channel_mut(source)
            .queue
            .jump_to(index)?
            .clone();

        let mut effects = Vec::new();
        let should_claim = auto_play || self.paused_cue_may_claim(source);
        if should_claim {
            self.pause_other_primary_if_running(source, &mut effects);
            if source != AudioSourceKind::Mushaf {
                self.pending_mushaf_handoff = None;
            }
            self.claim_ownership(source);
        }

        let channel = self.primary_channel_mut(source);
        channel.position_ms = 0;
        channel.error_message = None;
        channel.sync_duration_from_current_track();
        if auto_play {
            channel.status = PlaybackStatus::Loading;
            channel.loading_auto_play = true;
            effects.push(AudioEffect::LoadAndPlay {
                source,
                track,
                start_position_ms: 0,
                playback_rate: channel.playback_rate,
            });
        } else {
            channel.status = PlaybackStatus::Paused;
            channel.loading_auto_play = false;
            if should_claim {
                effects.push(AudioEffect::LoadPaused {
                    source,
                    track,
                    start_position_ms: 0,
                    playback_rate: channel.playback_rate,
                });
            } else {
                // Loading now would replace the owner's audio in the shared player.
                channel.needs_reload = true;
            }
        }

        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        Ok(effects)
    }

    /// Clears `source`'s queue completely.
    ///
    /// Enforces `LockScreenService.ts:503-507`: clearing `Main` pauses/stops `Main` and clears
    /// the lock screen ONLY if `Main` owned it (never disturbs active `Mushaf` or `Adhkar`).
    pub fn queue_clear(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).close();

        let mut effects = vec![AudioEffect::Stop { source }];
        if self.active_source == Some(source) {
            self.active_source = None;
            self.pending_mushaf_handoff = None;
            effects.push(AudioEffect::ClearLockScreen);
        }
        effects
    }

    /// Removes all upcoming tracks strictly after the currently playing track ("Clear Up Next").
    pub fn queue_clear_up_next(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let removed = self.primary_channel_mut(source).queue.clear_up_next();
        let mut effects = Vec::new();
        if removed > 0 && self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Deterministically shuffles `source`'s queue using Fisher-Yates keeping current track at index 0.
    pub fn queue_shuffle(&mut self, source: AudioSourceKind, seed: u64) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).queue.shuffle(seed);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Restores pre-shuffle order on `source` while keeping the current track selected.
    pub fn queue_unshuffle(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).queue.unshuffle();
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// One-shot Fisher-Yates shuffle of upcoming tracks (`current_index + 1..`), keeping
    /// `0..=current_index` untouched (`playerStore.ts::shuffleUpNext`).
    pub fn queue_shuffle_up_next(
        &mut self,
        source: AudioSourceKind,
        seed: u64,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        self.primary_channel_mut(source).queue.shuffle_up_next(seed);
        let mut effects = Vec::new();
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    pub(super) fn handle_load_queue(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: usize,
        auto_play: bool,
    ) -> Vec<AudioEffect> {
        // Ambient overlay NEVER claims lock-screen ownership or interrupts primary channels.
        if source == AudioSourceKind::Ambient {
            let Some(track) = tracks.get(start_index).or_else(|| tracks.first()).cloned() else {
                return self.stop_ambient();
            };
            let vol = self.ambient.volume;
            return self.set_ambient_track(track, auto_play, vol);
        }

        if tracks.is_empty() {
            return Vec::new();
        }

        if source == AudioSourceKind::Adhkar {
            let clamped_start = start_index.min(tracks.len() - 1);
            let category_title = tracks[clamped_start].subtitle.clone();
            let items: Vec<AdhkarItemSpec> = tracks
                .into_iter()
                .map(|t| AdhkarItemSpec::new(t, 1))
                .collect();
            return self
                .start_adhkar_session("adhkar", category_title, items, clamped_start, auto_play)
                .unwrap_or_default();
        }

        let normalized_tracks: Vec<AudioTrack> = tracks
            .into_iter()
            .map(|mut t| {
                t.source = source;
                t
            })
            .collect();

        let mut effects = Vec::new();
        let previous_owner = self.active_source;

        // RN #503 guard: a paused cue (`auto_play == false`) for a non-active source
        // NEVER steals lock-screen ownership from the active owner (especially Mushaf!).
        let should_claim_ownership = auto_play || self.paused_cue_may_claim(source);

        if should_claim_ownership {
            if source == AudioSourceKind::Mushaf
                && let Some(prev) = previous_owner
                && prev != AudioSourceKind::Mushaf
            {
                self.pending_mushaf_handoff = Some(PendingMushafHandoff {
                    restore_source: prev,
                });
            } else if source != AudioSourceKind::Mushaf {
                self.pending_mushaf_handoff = None;
            }

            // Pause whichever primary source was running without flashing any third channel
            // (e.g. Adhkar -> Mushaf pauses Adhkar directly and NEVER flashes Main).
            self.pause_other_primary_if_running(source, &mut effects);
            self.claim_ownership(source);
        }

        let channel = self.primary_channel_mut(source);
        channel.queue = AudioQueue::from_tracks(normalized_tracks, start_index);
        channel.position_ms = 0;
        channel.error_message = None;
        channel.sync_duration_from_current_track();

        if let Some(track) = channel.queue.current_track().cloned() {
            if auto_play {
                channel.status = PlaybackStatus::Loading;
                channel.loading_auto_play = true;
                effects.push(AudioEffect::LoadAndPlay {
                    source,
                    track,
                    start_position_ms: 0,
                    playback_rate: channel.playback_rate,
                });
            } else {
                channel.status = PlaybackStatus::Paused;
                channel.loading_auto_play = false;
                if should_claim_ownership {
                    effects.push(AudioEffect::LoadPaused {
                        source,
                        track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    // Loading now would replace the owner's audio in the shared player.
                    channel.needs_reload = true;
                }
            }
        }

        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }

        effects
    }
}
