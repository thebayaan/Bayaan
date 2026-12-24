//! What happens when a track ends on each channel.

use super::{AdhkarSession, AudioCoordinator, AudioEffect};
use crate::queue::{DEFAULT_PLAYBACK_SPEED, RepeatDecision};
use bayaan_models::{AudioSourceKind, PlaybackStatus, RepeatMode};

impl AudioCoordinator {
    /// Handles end-of-track completion on `source`.
    ///
    /// Executes sleep timer (`EndOfSurah`), Adhkar repetition/advancement, Hifz verse
    /// A-B repeat, single/all repeat, and continuous surah/verse queue progression.
    pub fn on_track_ended(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            // Ambient loops cleanly if still playing.
            if self.ambient.is_playing
                && let Some(track) = self.ambient.track.clone()
            {
                return vec![AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Ambient,
                    track,
                    start_position_ms: 0,
                    playback_rate: DEFAULT_PLAYBACK_SPEED,
                }];
            }
            return Vec::new();
        }

        // Ignore stale end callbacks from non-active channels.
        if self.active_source != Some(source) {
            return Vec::new();
        }

        match source {
            AudioSourceKind::Adhkar => self.on_adhkar_track_ended(),
            AudioSourceKind::Main | AudioSourceKind::Mushaf => self.on_primary_track_ended(source),
            AudioSourceKind::Ambient => Vec::new(),
        }
    }

    fn on_primary_track_ended(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        let mut effects = Vec::new();

        // Determine if completing this track completes a surah (for SleepTimer::EndOfSurah).
        let is_surah_boundary = {
            let channel = self.primary_channel(source);
            let cur_surah = channel.queue.current_track().and_then(|t| t.surah);
            let cur_ayah = channel.queue.current_track().and_then(|t| t.ayah);
            let next_surah = channel
                .queue
                .tracks()
                .get(channel.queue.current_index() + 1)
                .and_then(|t| t.surah);
            // Whole-surah track (ayah is None), or transition to a different surah, or end of queue.
            cur_ayah.is_none() || cur_surah != next_surah
        };

        if is_surah_boundary && self.sleep_timer.on_surah_ended() {
            let channel = self.primary_channel_mut(source);
            channel.finish();
            effects.push(AudioEffect::Pause { source });
            self.push_lock_screen_update(&mut effects);
            return effects;
        }

        let decision = {
            let channel = self.primary_channel_mut(source);
            let current_verse = channel.queue.current_verse_key();
            channel.repeat.on_track_finished(
                channel.queue.current_index(),
                channel.queue.len(),
                current_verse,
            )
        };

        match decision {
            RepeatDecision::RepeatCurrent => {
                // The native player still holds the finished track, so it is rewound rather than
                // loaded (and streamed) again (`handleTrackEnd`).
                if !self.primary_channel(source).must_load_to_play() {
                    return self.seek_and_resume_source(source, 0);
                }
                let channel = self.primary_channel_mut(source);
                channel.position_ms = 0;
                channel.status = PlaybackStatus::Loading;
                channel.loading_auto_play = true;
                if let Some(track) = channel.queue.current_track().cloned() {
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                }
            }
            RepeatDecision::AdvanceTo(next_idx) => {
                let channel = self.primary_channel_mut(source);
                if let Ok(next_track) = channel.queue.jump_to(next_idx).cloned() {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track: next_track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                }
            }
            RepeatDecision::RestartVerseRange { start } => {
                let channel = self.primary_channel_mut(source);
                if let Some(start_idx) = channel.queue.find_verse_index(start)
                    && let Ok(start_track) = channel.queue.jump_to(start_idx).cloned()
                {
                    channel.position_ms = 0;
                    channel.sync_duration_from_current_track();
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track: start_track,
                        start_position_ms: 0,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    channel.finish();
                }
            }
            RepeatDecision::RangeComplete | RepeatDecision::Stop => {
                let channel = self.primary_channel_mut(source);
                channel.finish();
            }
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn on_adhkar_track_ended(&mut self) -> Vec<AudioEffect> {
        let mut effects = Vec::new();
        let Some(session) = self.adhkar.session.as_mut() else {
            return effects;
        };

        if session.current_repeat < session.repeat_count {
            session.current_repeat += 1;
            self.adhkar.position_ms = 0;
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = session.current_track().cloned() {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else if self.adhkar.repeat_mode == RepeatMode::One {
            self.adhkar.position_ms = 0;
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = session.current_track().cloned() {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else if session.current_index + 1 < session.total_items {
            session.current_index += 1;
            session.repeat_count = session
                .items
                .get(session.current_index)
                .map_or(1, |i| i.repeat_count.max(1));
            session.current_repeat = 1;
            self.adhkar.position_ms = 0;
            self.adhkar.sync_duration_from_current_item();
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = self
                .adhkar
                .session
                .as_ref()
                .and_then(AdhkarSession::current_track)
                .cloned()
            {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else if self.adhkar.repeat_mode == RepeatMode::All && session.total_items > 1 {
            session.current_index = 0;
            session.repeat_count = session.items.first().map_or(1, |i| i.repeat_count.max(1));
            session.current_repeat = 1;
            self.adhkar.position_ms = 0;
            self.adhkar.sync_duration_from_current_item();
            self.adhkar.status = PlaybackStatus::Loading;
            self.adhkar.loading_auto_play = true;
            if let Some(track) = self
                .adhkar
                .session
                .as_ref()
                .and_then(AdhkarSession::current_track)
                .cloned()
            {
                effects.push(AudioEffect::LoadAndPlay {
                    source: AudioSourceKind::Adhkar,
                    track,
                    start_position_ms: 0,
                    playback_rate: self.adhkar.playback_rate,
                });
            }
        } else {
            self.adhkar.status = PlaybackStatus::Ended;
            self.adhkar.position_ms = 0;
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }
}
