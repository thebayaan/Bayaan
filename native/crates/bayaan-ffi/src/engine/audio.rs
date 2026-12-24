//! Audio arbitration between the main, mushaf, adhkar and ambient players and the microphone.

use bayaan_audio::{AdhkarItemSpec, UnifiedAudioTransition};
use bayaan_models::{
    AudioSourceKind, AudioTrack, BayaanError, LockScreenMetadata, PlaybackState, PlayerCommand,
    VerseKey,
};

use crate::types::{
    FfiAdhkarItemSpec, FfiAmbientSoundId, FfiAudioEffect, FfiAudioTransition, FfiEngineEvent,
    FfiRemoteCapabilities, FfiSleepTimerMode, FfiUnifiedAudioTransition,
};

use super::{BayaanEngine, current_unix_ms, legacy_transition_from_unified, lock_state, read_lock};

#[uniffi::export]
impl BayaanEngine {
    // ── Unified Deterministic Audio & Microphone Arbitration (M-3) ──────────

    /// Enters or exits exclusive Tilawa / Hifz microphone capture (`FFI_SPEC.md` §3.5).
    ///
    /// Atomically pauses `Main`, `Mushaf`, `Adhkar`, stops `Word`, pauses audible `Ambient`
    /// overlay tracks, and emits `ConfigureAudioSession { mode: MicCapture | Playback }`.
    pub fn set_mic_active(&self, active: bool) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let (changed, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            let before_seq = audio.transition_seq();
            let t = audio.set_mic_active(active);
            (t.transition_seq != before_seq, t.into())
        };
        if changed {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Returns a read-only unified snapshot across all audio channels, ambient mixer, and mic state.
    pub fn audio_unified_snapshot(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.snapshot().into())
    }

    /// Dispatches a [`PlayerCommand`] into Rust's unified audio state machine, consulting local
    /// timestamps (`timestamps_v5.db` / bundled `timestamps.db`) if Mushaf handles `SkipNext`/`SkipPrevious`.
    pub fn audio_unified_dispatch(
        &self,
        command: PlayerCommand,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let rewayat_hints = match &command {
            PlayerCommand::LoadQueue { tracks, .. } => {
                self.resolve_catalog_rewayat_names_for_tracks(tracks)
            }
            _ => Vec::new(),
        };
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in rewayat_hints {
                audio.register_rewayat_name(id, name);
            }
            audio.dispatch_command_with_lookup(command, |rw, s| {
                self.lookup_local_mushaf_timings(rw, s)
            })
        };
        let transition =
            self.localized_transition(self.finalize_mushaf_timing_vote_if_local(raw_transition)?);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Loads a track queue onto `source` atomically in the unified audio state machine.
    pub fn audio_unified_load_queue(
        &self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        self.audio_unified_dispatch(PlayerCommand::LoadQueue {
            source,
            tracks,
            start_index,
            auto_play,
        })
    }

    /// Starts a structured Hisnul Muslim Adhkar playback session atomically.
    pub fn audio_unified_start_adhkar_session(
        &self,
        category_id: String,
        category_title: String,
        items: Vec<FfiAdhkarItemSpec>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let specs: Vec<AdhkarItemSpec> = items.into_iter().map(Into::into).collect();
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .start_adhkar_session(
                    category_id,
                    category_title,
                    specs,
                    start_index as usize,
                    auto_play,
                )?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Syncs playback position (ms) into the unified state machine (never emits `AudioTransition` spam).
    ///
    /// Automatically evaluates Rust-owned Main/Queue [`RepeatStudioController`] with the 2,000 ms
    /// seek-settle guard when active.
    pub fn audio_unified_sync_position_ms(
        &self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let mut audio = lock_state(&self.audio, "audio")?;
        Ok(audio
            .sync_position_ms_at(source, position_ms, Some(now_ms), true)
            .into())
    }

    /// Notifies the unified state machine that `source` finished loading and is ready/playing.
    pub fn audio_unified_on_track_ready(
        &self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ready(source, duration_ms).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Notifies the unified state machine that the active track on `source` ended naturally.
    pub fn audio_unified_on_track_ended(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ended_at(source, Some(now_ms))
        };
        let transition = self.localized_transition(raw_transition);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Notifies the unified state machine that `source` failed to load.
    pub fn audio_unified_on_load_failed(
        &self,
        source: AudioSourceKind,
        error_message: String,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_load_failed(source, error_message)
        };
        let transition = self.localized_transition(raw_transition);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Notifies the unified state machine of native buffering transitions on `source`
    /// (`PlaybackStatus::Buffering` <-> `PlaybackStatus::Playing`).
    pub fn audio_unified_on_buffering(
        &self,
        source: AudioSourceKind,
        buffering: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let (changed, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            let before_seq = audio.transition_seq();
            let t = audio.on_buffering(source, buffering);
            (t.transition_seq != before_seq, t.into())
        };
        if changed {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Records an external OS pause (headphones unplugged, call, another app) on `source`
    /// without emitting a redundant imperative `Pause` effect (`audio_contract_reference.json:157`).
    pub fn audio_unified_on_external_pause(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let (changed, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            let before_seq = audio.transition_seq();
            let t = audio.on_external_pause(source);
            (t.transition_seq != before_seq, t.into())
        };
        if changed {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Configures one of the 7 concurrent ambient overlay tracks without stealing `active_channel`
    /// or lock-screen ownership (and never starting audio while `MicActive` is true).
    pub fn audio_set_ambient(
        &self,
        sound_id: FfiAmbientSoundId,
        volume: f32,
        enabled: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_ambient(sound_id.into(), volume, enabled).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Stops and disables all 7 ambient overlay tracks without touching primary playback.
    pub fn audio_stop_all_ambient(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.stop_all_ambient().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Configures or cancels the sleep timer (`EndOfSurah` or `Minutes`).
    pub fn audio_set_sleep_timer(
        &self,
        mode: Option<FfiSleepTimerMode>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_sleep_timer(mode.map(Into::into))?.into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Advances a `Minutes` sleep timer by `elapsed_ms`, pausing all playback channels on expiry.
    pub fn audio_on_sleep_timer_tick(
        &self,
        elapsed_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_sleep_timer_tick(elapsed_ms).into()
        };
        if !transition.effects.is_empty() {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Clear cache: puts the main player's speed and repeat mode back to their defaults and
    /// cancels the sleep timer, with or without an active source. The Mushaf speed is kept.
    pub fn audio_reset_playback_settings(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.reset_playback_settings().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Plays an ephemeral Word Study pronunciation clip (atomically pausing competing playback/mic).
    pub fn audio_play_word(
        &self,
        verse_key: VerseKey,
        position: u16,
        url_override: Option<String>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.play_word(verse_key, position, url_override)?.into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Marks the active Word Study pronunciation clip as finished.
    pub fn audio_on_word_ended(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_word_ended().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Explicitly stops any active Word Study pronunciation clip.
    pub fn audio_stop_word(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.stop_word().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    // ── Legacy Coordinator Projections (Android CI Backward Compatibility) ──

    /// Dispatches a [`PlayerCommand`] into Rust's unified audio state machine, returning the
    /// backward-compatible [`FfiAudioTransition`] projection.
    pub fn audio_dispatch(
        &self,
        command: PlayerCommand,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let rewayat_hints = match &command {
            PlayerCommand::LoadQueue { tracks, .. } => {
                self.resolve_catalog_rewayat_names_for_tracks(tracks)
            }
            _ => Vec::new(),
        };
        let raw_unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in rewayat_hints {
                audio.register_rewayat_name(id, name);
            }
            audio.dispatch_command_with_lookup(command, |rw, s| {
                self.lookup_local_mushaf_timings(rw, s)
            })
        };
        let unified = self.finalize_mushaf_timing_vote_if_local(raw_unified)?;
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: self.localized_transition(unified),
        });
        Ok(legacy)
    }

    /// Convenience helper loading a track queue onto `source` (backward-compatible projection).
    pub fn audio_load_queue(
        &self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiAudioTransition, BayaanError> {
        self.audio_dispatch(PlayerCommand::LoadQueue {
            source,
            tracks,
            start_index,
            auto_play,
        })
    }

    /// Starts a structured Hisnul Muslim Adhkar session (backward-compatible projection).
    pub fn audio_start_adhkar_session(
        &self,
        category_id: String,
        category_title: String,
        items: Vec<FfiAdhkarItemSpec>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let specs: Vec<AdhkarItemSpec> = items.into_iter().map(Into::into).collect();
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.start_adhkar_session(
                category_id,
                category_title,
                specs,
                start_index as usize,
                auto_play,
            )?
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: unified.into(),
        });
        Ok(legacy)
    }

    /// Returns the authoritative current [`PlaybackState`] snapshot.
    pub fn audio_state(&self) -> Result<PlaybackState, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.playback_state())
    }

    /// Returns the authoritative remote transport capabilities.
    pub fn audio_remote_capabilities(&self) -> Result<FfiRemoteCapabilities, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.remote_capabilities().into())
    }

    /// Returns the authoritative lock-screen metadata for the active primary audio owner.
    pub fn audio_lock_screen_metadata(&self) -> Result<Option<LockScreenMetadata>, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.lock_screen_metadata())
    }

    /// Syncs the native player's current playback position (ms) into the unified state machine.
    pub fn audio_sync_position_ms(
        &self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Result<Vec<FfiAudioEffect>, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let mut audio = lock_state(&self.audio, "audio")?;
        let unified = audio.sync_position_ms_at(source, position_ms, Some(now_ms), true);
        Ok(legacy_transition_from_unified(&unified).effects)
    }

    /// Notifies the unified state machine that `source` finished preparing and is ready/playing.
    pub fn audio_on_track_ready(
        &self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ready(source, duration_ms)
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: unified.into(),
        });
        Ok(legacy)
    }

    /// Notifies the unified state machine that the active track on `source` finished playing.
    pub fn audio_on_track_ended(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ended_at(source, Some(now_ms))
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: self.localized_transition(unified),
        });
        Ok(legacy)
    }

    /// Notifies the unified state machine that `source` failed to load.
    pub fn audio_on_load_failed(
        &self,
        source: AudioSourceKind,
        error_message: String,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_load_failed(source, error_message)
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: self.localized_transition(unified),
        });
        Ok(legacy)
    }
}

// @ai-start
impl BayaanEngine {
    /// Converts a transition for the apps, with its notices in the app language. Every transition
    /// that can carry notices goes through here, after the `audio` lock is dropped: this reads
    /// `locales`.
    pub(super) fn localized_transition(
        &self,
        transition: UnifiedAudioTransition,
    ) -> FfiUnifiedAudioTransition {
        let mut transition = FfiUnifiedAudioTransition::from(transition);
        if !transition.notices.is_empty()
            && let Ok(locales) = read_lock(&self.locales, "locales")
        {
            let skipped_start_verse = transition.mushaf_state.ignored_start_verse_key.is_some();
            for notice in &mut transition.notices {
                notice.localize(&locales, skipped_start_verse);
            }
        }
        transition
    }
}
// @ai-end
