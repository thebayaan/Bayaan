//! Transport commands: remote command dispatch, play, pause, stop, seek, cue and rate.

use super::{AdhkarSession, AudioCoordinator, AudioEffect, PendingMushafHandoff};
use crate::queue::{RepeatPolicy, clamp_playback_speed};
use bayaan_models::{AudioSourceKind, AudioTrack, PlaybackStatus, PlayerCommand};

impl AudioCoordinator {
    /// Processes a UI or OS media-button [`PlayerCommand`] deterministically.
    pub fn handle_remote_command(&mut self, command: PlayerCommand) -> Vec<AudioEffect> {
        match command {
            PlayerCommand::Play => self.handle_play(),
            PlayerCommand::Pause => self.handle_pause(),
            PlayerCommand::TogglePlayPause => self.handle_toggle_play_pause(),
            PlayerCommand::Stop => self.handle_stop(),
            PlayerCommand::SeekTo { position_ms } => self.handle_seek(position_ms),
            PlayerCommand::SkipNext => self.handle_skip_next(),
            PlayerCommand::SkipPrevious => self.handle_skip_previous(),
            PlayerCommand::SetRate { rate } => self.handle_set_rate(rate),
            PlayerCommand::SetRepeatMode { mode } => self.handle_set_repeat_mode(mode),
            PlayerCommand::LoadQueue {
                source,
                tracks,
                start_index,
                auto_play,
            } => self.handle_load_queue(source, tracks, start_index as usize, auto_play),
            PlayerCommand::ActivateSource { source } => self.handle_activate_source(source),
            PlayerCommand::ReleaseSource { source } => self.handle_release_source(source),
        }
    }

    /// Cues a paused track/queue on `source` WITHOUT stealing lock-screen ownership
    /// if another primary source already owns the lock screen (RN #503 guard).
    pub fn cue_paused_track(
        &mut self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: usize,
    ) -> Vec<AudioEffect> {
        self.handle_load_queue(source, tracks, start_index, false)
    }

    /// Resumes a specific primary source (`Main`, `Mushaf`, or `Adhkar`), taking over
    /// lock-screen ownership cleanly with a single authoritative lock-screen update.
    ///
    /// No-ops cleanly without disturbing the current owner if `source` has no loaded track.
    /// Calling with `Ambient` only resumes the ambient overlay.
    pub fn play_source(&mut self, source: AudioSourceKind) -> Vec<AudioEffect> {
        if source == AudioSourceKind::Ambient {
            return self.set_ambient_playing(true);
        }
        if !self.channel_has_track(source) {
            return Vec::new();
        }

        let mut effects = Vec::new();
        if self.active_source != Some(source) {
            let prev_owner = self.active_source;
            self.pause_other_primary_if_running(source, &mut effects);
            self.claim_ownership(source);

            let will_enter_loading =
                source == AudioSourceKind::Mushaf && self.mushaf.must_load_to_play();
            self.pending_mushaf_handoff = if will_enter_loading {
                prev_owner.map(|restore_source| PendingMushafHandoff { restore_source })
            } else {
                None
            };
        }

        effects.extend(self.handle_play());
        effects
    }

    /// Seeks `source` (`Main` or queue-mode `Mushaf`) directly to `position_ms` (used by
    /// Rust-owned [`crate::RepeatStudioController`] loop jumps).
    pub fn seek_source(&mut self, source: AudioSourceKind, position_ms: u64) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let channel = self.primary_channel_mut(source);
        let clamped = if channel.duration_ms > 0 {
            position_ms.min(channel.duration_ms)
        } else {
            position_ms
        };
        channel.position_ms = clamped;
        // Otherwise the next Play would start over instead of going on from here.
        if channel.status == PlaybackStatus::Ended {
            channel.status = PlaybackStatus::Paused;
        }
        let mut effects = vec![AudioEffect::SeekToMs {
            source,
            position_ms: clamped,
        }];
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    /// Seeks `source` to `position_ms` and resumes playback (used when Repeat Studio loops at
    /// natural audio EOF of the surah's final verse).
    pub fn seek_and_resume_source(
        &mut self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Vec<AudioEffect> {
        if !matches!(source, AudioSourceKind::Main | AudioSourceKind::Mushaf) {
            return Vec::new();
        }
        let channel = self.primary_channel_mut(source);
        let clamped = if channel.duration_ms > 0 {
            position_ms.min(channel.duration_ms)
        } else {
            position_ms
        };
        channel.position_ms = clamped;
        channel.status = PlaybackStatus::Playing;
        channel.error_message = None;
        let mut effects = vec![
            AudioEffect::SeekToMs {
                source,
                position_ms: clamped,
            },
            AudioEffect::Resume { source },
        ];
        if self.active_source == Some(source) {
            self.push_lock_screen_update(&mut effects);
        }
        effects
    }

    fn handle_play(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                if channel.status == PlaybackStatus::Ended {
                    channel.position_ms = 0;
                    // A finished surah goes on to what follows it; after the last one the queue
                    // starts again (`playerStore.ts::play`). A repeated surah or range stays on it.
                    if source == AudioSourceKind::Main
                        && matches!(
                            channel.repeat.policy(),
                            RepeatPolicy::Off | RepeatPolicy::All
                        )
                    {
                        let next = channel.queue.current_index() + 1;
                        let index = if next < channel.queue.len() { next } else { 0 };
                        if channel.queue.jump_to(index).is_ok() {
                            channel.sync_duration_from_current_track();
                        }
                    }
                }
                let Some(track) = channel.queue.current_track().cloned() else {
                    return effects;
                };
                if channel.must_load_to_play() {
                    channel.needs_reload = false;
                    channel.status = PlaybackStatus::Loading;
                    channel.loading_auto_play = true;
                    channel.error_message = None;
                    effects.push(AudioEffect::LoadAndPlay {
                        source,
                        track,
                        start_position_ms: channel.position_ms,
                        playback_rate: channel.playback_rate,
                    });
                } else {
                    channel.status = PlaybackStatus::Playing;
                    channel.error_message = None;
                    effects.push(AudioEffect::Resume { source });
                }
            }
            AudioSourceKind::Adhkar => {
                let Some(track) = self
                    .adhkar
                    .session
                    .as_ref()
                    .and_then(AdhkarSession::current_track)
                    .cloned()
                else {
                    return effects;
                };
                if self.adhkar.must_load_to_play() {
                    if self.adhkar.status == PlaybackStatus::Ended {
                        if let Some(session) = self.adhkar.session.as_mut() {
                            session.current_repeat = 1;
                        }
                        self.adhkar.position_ms = 0;
                    }
                    self.adhkar.needs_reload = false;
                    self.adhkar.status = PlaybackStatus::Loading;
                    self.adhkar.loading_auto_play = true;
                    self.adhkar.error_message = None;
                    effects.push(AudioEffect::LoadAndPlay {
                        source: AudioSourceKind::Adhkar,
                        track,
                        start_position_ms: self.adhkar.position_ms,
                        playback_rate: self.adhkar.playback_rate,
                    });
                } else {
                    self.adhkar.status = PlaybackStatus::Playing;
                    self.adhkar.error_message = None;
                    effects.push(AudioEffect::Resume {
                        source: AudioSourceKind::Adhkar,
                    });
                }
            }
            AudioSourceKind::Ambient => return effects,
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }

    pub(super) fn handle_pause(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let mut effects = Vec::new();
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                // `Paused` after an end or a failure would make the next Play resume a player
                // that has nothing left to play.
                if channel.is_actively_running() {
                    channel.status = PlaybackStatus::Paused;
                }
                channel.loading_auto_play = false;
                effects.push(AudioEffect::Pause { source });
            }
            AudioSourceKind::Adhkar => {
                if self.adhkar.is_actively_running() {
                    self.adhkar.status = PlaybackStatus::Paused;
                }
                self.adhkar.loading_auto_play = false;
                effects.push(AudioEffect::Pause {
                    source: AudioSourceKind::Adhkar,
                });
            }
            AudioSourceKind::Ambient => return effects,
        }

        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_toggle_play_pause(&mut self) -> Vec<AudioEffect> {
        let is_running = match self.active_source {
            Some(AudioSourceKind::Main) => self.main.is_actively_running(),
            Some(AudioSourceKind::Mushaf) => self.mushaf.is_actively_running(),
            Some(AudioSourceKind::Adhkar) => self.adhkar.is_actively_running(),
            Some(AudioSourceKind::Ambient) | None => return Vec::new(),
        };
        if is_running {
            self.handle_pause()
        } else {
            self.handle_play()
        }
    }

    fn handle_stop(&mut self) -> Vec<AudioEffect> {
        let Some(source) = self.active_source.take() else {
            return Vec::new();
        };
        self.pending_mushaf_handoff = None;
        match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                self.primary_channel_mut(source).close()
            }
            AudioSourceKind::Adhkar => {
                // Stop ends the session (`sessionReducer.ts`), so nothing describes it any more.
                self.adhkar.session = None;
                self.adhkar.status = PlaybackStatus::Idle;
                self.adhkar.loading_auto_play = false;
                self.adhkar.position_ms = 0;
            }
            AudioSourceKind::Ambient => return Vec::new(),
        }
        vec![AudioEffect::Stop { source }, AudioEffect::ClearLockScreen]
    }

    fn handle_seek(&mut self, position_ms: u64) -> Vec<AudioEffect> {
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        let clamped_pos = match source {
            AudioSourceKind::Main | AudioSourceKind::Mushaf => {
                let channel = self.primary_channel_mut(source);
                let pos = if channel.duration_ms > 0 {
                    position_ms.min(channel.duration_ms)
                } else {
                    position_ms
                };
                channel.position_ms = pos;
                if channel.status == PlaybackStatus::Ended {
                    channel.status = PlaybackStatus::Paused;
                }
                pos
            }
            AudioSourceKind::Adhkar => {
                let pos = if self.adhkar.duration_ms > 0 {
                    position_ms.min(self.adhkar.duration_ms)
                } else {
                    position_ms
                };
                self.adhkar.position_ms = pos;
                if self.adhkar.status == PlaybackStatus::Ended {
                    self.adhkar.status = PlaybackStatus::Paused;
                }
                pos
            }
            AudioSourceKind::Ambient => return Vec::new(),
        };

        let mut effects = vec![AudioEffect::SeekToMs {
            source,
            position_ms: clamped_pos,
        }];
        self.push_lock_screen_update(&mut effects);
        effects
    }

    fn handle_set_rate(&mut self, rate: f32) -> Vec<AudioEffect> {
        let clamped = clamp_playback_speed(rate);
        let Some(source) = self.active_source else {
            return Vec::new();
        };
        match source {
            AudioSourceKind::Main => self.main.playback_rate = clamped,
            AudioSourceKind::Mushaf => self.mushaf.playback_rate = clamped,
            AudioSourceKind::Adhkar => self.adhkar.playback_rate = clamped,
            AudioSourceKind::Ambient => return Vec::new(),
        }
        let mut effects = vec![AudioEffect::SetPlaybackRate {
            source,
            rate: clamped,
        }];
        self.push_lock_screen_update(&mut effects);
        effects
    }
}
