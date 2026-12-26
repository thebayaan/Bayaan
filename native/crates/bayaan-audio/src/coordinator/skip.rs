//! Skip next and skip previous.

use super::{AdhkarSession, AudioCoordinator, AudioEffect, SKIP_PREVIOUS_REWIND_THRESHOLD_MS};
use bayaan_models::{AudioSourceKind, PlaybackStatus, RepeatMode};

impl AudioCoordinator {
    pub(super) fn handle_skip_next(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();

        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                let policy = channel.repeat.policy();
                // Next and Previous start the main player even from a pause (`playerStore.ts`).
                let auto_play = source == AudioSourceKind::Main || channel.is_actively_running();
                if let Some(next_track) = channel.queue.skip_next(policy).cloned() {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.error_message = None;
                    if auto_play {
                        channel.status = PlaybackStatus::Loading;
                        channel.loading_auto_play = true;
                        effects.push(AudioEffect::LoadAndPlay {
                            source,
                            track: next_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    } else {
                        channel.status = PlaybackStatus::Paused;
                        channel.loading_auto_play = false;
                        effects.push(AudioEffect::LoadPaused {
                            source,
                            track: next_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    }
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Adhkar => {
                let was_running = self.adhkar.is_actively_running();
                let repeat_all = self.adhkar.repeat_mode == RepeatMode::All;
                let moved = if let Some(session) = self.adhkar.session.as_mut() {
                    if session.current_index + 1 < session.total_items {
                        session.current_index += 1;
                        session.repeat_count = session
                            .items
                            .get(session.current_index)
                            .map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else if repeat_all && session.total_items > 1 {
                        session.current_index = 0;
                        session.repeat_count =
                            session.items.first().map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };

                if moved {
                    self.adhkar.position_ms = 0;
                    self.adhkar.error_message = None;
                    self.adhkar.sync_duration_from_current_item();
                    if let Some(track) = self
                        .adhkar
                        .session
                        .as_ref()
                        .and_then(AdhkarSession::current_track)
                        .cloned()
                    {
                        if was_running {
                            self.adhkar.status = PlaybackStatus::Loading;
                            self.adhkar.loading_auto_play = true;
                            effects.push(AudioEffect::LoadAndPlay {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        } else {
                            self.adhkar.status = PlaybackStatus::Paused;
                            self.adhkar.loading_auto_play = false;
                            effects.push(AudioEffect::LoadPaused {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        }
                    }
                }
                // Always emit lock-screen refresh so capabilities (`can_next`) reflect bounds accurately.
                self.push_lock_screen_update(&mut effects);
            }
            AudioSourceKind::Ambient => {}
        }

        effects
    }

    pub(super) fn handle_skip_previous(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();

        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                if source == AudioSourceKind::Main
                    && channel.position_ms > SKIP_PREVIOUS_REWIND_THRESHOLD_MS
                {
                    channel.position_ms = 0;
                    effects.push(AudioEffect::SeekToMs {
                        source,
                        position_ms: 0,
                    });
                    self.push_lock_screen_update(&mut effects);
                    return effects;
                }
                let policy = channel.repeat.policy();
                // Next and Previous start the main player even from a pause (`playerStore.ts`).
                let auto_play = source == AudioSourceKind::Main || channel.is_actively_running();
                if let Some(prev_track) = channel.queue.skip_previous(policy).cloned() {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.error_message = None;
                    if auto_play {
                        channel.status = PlaybackStatus::Loading;
                        channel.loading_auto_play = true;
                        effects.push(AudioEffect::LoadAndPlay {
                            source,
                            track: prev_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    } else {
                        channel.status = PlaybackStatus::Paused;
                        channel.loading_auto_play = false;
                        effects.push(AudioEffect::LoadPaused {
                            source,
                            track: prev_track,
                            start_position_ms: 0,
                            playback_rate: channel.playback_rate,
                        });
                    }
                    self.push_lock_screen_update(&mut effects);
                } else if channel.position_ms > 0
                    || (source == AudioSourceKind::Main && channel.queue.current_track().is_some())
                {
                    channel.position_ms = 0;
                    // As after a seek, a finished track is a paused one again.
                    if channel.status == PlaybackStatus::Ended {
                        channel.status = PlaybackStatus::Paused;
                    }
                    effects.push(AudioEffect::SeekToMs {
                        source,
                        position_ms: 0,
                    });
                    self.push_lock_screen_update(&mut effects);
                }
            }
            AudioSourceKind::Adhkar => {
                let was_running = self.adhkar.is_actively_running();
                let repeat_all = self.adhkar.repeat_mode == RepeatMode::All;
                let moved = if let Some(session) = self.adhkar.session.as_mut() {
                    if session.current_index > 0 {
                        session.current_index -= 1;
                        session.repeat_count = session
                            .items
                            .get(session.current_index)
                            .map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else if repeat_all && session.total_items > 1 {
                        session.current_index = session.total_items - 1;
                        session.repeat_count = session
                            .items
                            .get(session.current_index)
                            .map_or(1, |i| i.repeat_count.max(1));
                        session.current_repeat = 1;
                        true
                    } else {
                        false
                    }
                } else {
                    false
                };

                if moved {
                    self.adhkar.position_ms = 0;
                    self.adhkar.error_message = None;
                    self.adhkar.sync_duration_from_current_item();
                    if let Some(track) = self
                        .adhkar
                        .session
                        .as_ref()
                        .and_then(AdhkarSession::current_track)
                        .cloned()
                    {
                        if was_running {
                            self.adhkar.status = PlaybackStatus::Loading;
                            self.adhkar.loading_auto_play = true;
                            effects.push(AudioEffect::LoadAndPlay {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        } else {
                            self.adhkar.status = PlaybackStatus::Paused;
                            self.adhkar.loading_auto_play = false;
                            effects.push(AudioEffect::LoadPaused {
                                source: AudioSourceKind::Adhkar,
                                track,
                                start_position_ms: 0,
                                playback_rate: self.adhkar.playback_rate,
                            });
                        }
                    }
                } else if self.adhkar.position_ms > 0 {
                    self.adhkar.position_ms = 0;
                    effects.push(AudioEffect::SeekToMs {
                        source: AudioSourceKind::Adhkar,
                        position_ms: 0,
                    });
                }
                self.push_lock_screen_update(&mut effects);
            }
            AudioSourceKind::Ambient => {}
        }

        effects
    }

    /// Whether Next (`forward`) or Previous would load, and so start, another `Main` track.
    pub(crate) fn skip_starts_main(&self, forward: bool) -> bool {
        if self.active_source != Some(AudioSourceKind::Main) {
            return false;
        }
        let policy = self.main.repeat.policy();
        if forward {
            self.main.queue.can_next(policy)
        } else {
            self.main.position_ms <= SKIP_PREVIOUS_REWIND_THRESHOLD_MS
                && self.main.queue.can_previous(policy)
        }
    }
}
