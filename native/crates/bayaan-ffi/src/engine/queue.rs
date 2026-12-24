//! Queue, shuffle, repeat, sleep timer and speed presets.

use bayaan_audio::{
    CARPLAY_PLAYBACK_SPEED_PRESETS, CanonicalRewayah, DEFAULT_PLAYBACK_SPEED, MAX_PLAYBACK_SPEED,
    MIN_PLAYBACK_SPEED, PLAYBACK_SPEED_PRESETS, RepeatStudioConfig,
    SLEEP_TIMER_OPTION_TOLERANCE_MINUTES, SLEEP_TIMER_PRESET_MINUTES, SleepTimer,
    resolve_track_rewayah, selected_sleep_timer_option,
};
use bayaan_models::{AudioSourceKind, AudioTrack, BayaanError, RewayahId, VerseKey};

use crate::audio_types::{
    FfiAudioQueueSnapshot, FfiPlaybackSpeedPresets, FfiRawAyahTiming, FfiRepeatStudioRequest,
    FfiRepeatStudioSnapshot, FfiResolvedTrackRewayah, FfiSleepTimerPresets, audio_unit_range,
};
use crate::types::{FfiEngineEvent, FfiUnifiedAudioTransition};

use super::{BayaanEngine, current_unix_ms, lock_state};

#[uniffi::export]
impl BayaanEngine {
    /// Returns a snapshot of `source`'s audio queue (`Main` or `Mushaf`).
    pub fn audio_queue_snapshot(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiAudioQueueSnapshot, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        let Some((queue, repeat_mode)) = audio.queue_for(source) else {
            return Ok(FfiAudioQueueSnapshot {
                tracks: Vec::new(),
                current_index: 0,
                shuffled: false,
                repeat_mode: bayaan_models::RepeatMode::Off,
            });
        };
        Ok(FfiAudioQueueSnapshot {
            tracks: queue.tracks().to_vec(),
            current_index: queue.current_index().min(u32::MAX as usize) as u32,
            shuffled: queue.is_shuffled(),
            repeat_mode,
        })
    }

    /// Inserts `track` immediately after the currently playing track on `source` ("Play Next").
    pub fn audio_queue_play_next(
        &self,
        source: AudioSourceKind,
        track: AudioTrack,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let hints = self.resolve_catalog_rewayat_names_for_tracks(std::slice::from_ref(&track));
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in hints {
                audio.register_rewayat_name(id, name);
            }
            audio.queue_play_next(source, track)
        };
        let transition = self.localized_transition(raw_transition);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Appends `tracks` to the tail of `source`'s queue ("Add to Queue").
    pub fn audio_queue_add(
        &self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let hints = self.resolve_catalog_rewayat_names_for_tracks(&tracks);
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in hints {
                audio.register_rewayat_name(id, name);
            }
            audio.queue_add(source, tracks)
        };
        let transition = self.localized_transition(raw_transition);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Removes the track at `index` from `source`'s queue.
    pub fn audio_queue_remove(
        &self,
        source: AudioSourceKind,
        index: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_remove(source, index as usize)
        };
        let transition = self.localized_transition(raw_transition);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Reorders `source`'s queue by moving the item at `from_index` to `to_index`.
    pub fn audio_queue_reorder(
        &self,
        source: AudioSourceKind,
        from_index: u32,
        to_index: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .queue_reorder(source, from_index as usize, to_index as usize)?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Jumps directly to `index` in `source`'s queue.
    pub fn audio_queue_jump_to(
        &self,
        source: AudioSourceKind,
        index: u32,
        auto_play: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_jump_to(source, index as usize, auto_play)?
        };
        let transition = self.localized_transition(raw_transition);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Clears `source`'s queue completely and stops playback if `source` is active.
    pub fn audio_queue_clear(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_clear(source).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Atomically removes all upcoming tracks strictly after `current_index` ("Clear Up Next").
    pub fn audio_queue_clear_up_next(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_clear_up_next(source).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Fisher-Yates shuffles `source`'s queue keeping the current track pinned at index 0.
    pub fn audio_queue_shuffle(
        &self,
        source: AudioSourceKind,
        seed: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_shuffle(source, seed).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Restores `source`'s original pre-shuffle queue order while keeping the current track selected.
    pub fn audio_queue_unshuffle(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_unshuffle(source).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Shuffles ONLY tracks strictly after the current track ("Shuffle Up Next").
    pub fn audio_queue_shuffle_up_next(
        &self,
        source: AudioSourceKind,
        seed: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_shuffle_up_next(source, seed).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Cycles the active channel's repeat mode (`Off -> All -> One -> Off`).
    pub fn audio_cycle_repeat_mode(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.cycle_repeat_mode().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Configures a Hifz verse A-B repeat range on `source`.
    pub fn audio_set_verse_repeat_range(
        &self,
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remaining_repeats: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .set_verse_repeat_range(source, start, end, remaining_repeats)?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Starts or reconfigures Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`),
    /// resolving `TimingNumbering` (including non-Hafs split/merged verses) and arming the
    /// 2,000 ms seek-settle guard atomically in Rust.
    pub fn audio_repeat_studio_start(
        &self,
        req: FfiRepeatStudioRequest,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(req.surah)?;
        let units = audio_unit_range(req.range_start_unit, req.range_end_unit)?;
        let target_source = if matches!(req.source, AudioSourceKind::Main | AudioSourceKind::Mushaf)
        {
            req.source
        } else {
            AudioSourceKind::Main
        };
        // Infer rewayat_id from the active queue track when omitted (Rule 7: drop `audio` before `timing_numbering`).
        let inferred_rewayat_id = if req
            .rewayat_id
            .as_deref()
            .is_some_and(|s| !s.trim().is_empty())
        {
            req.rewayat_id.clone()
        } else {
            let audio = lock_state(&self.audio, "audio")?;
            audio
                .queue_for(target_source)
                .and_then(|(q, _)| q.current_track().and_then(|t| t.rewayah_id.clone()))
        };

        let numbering = self.resolve_numbering_for_repeat_studio(
            req.surah,
            inferred_rewayat_id.as_deref(),
            req.reciter_rewayah_name.as_deref(),
            &req.raw_timings,
        )?;
        let now_ms = current_unix_ms().max(0) as u64;
        let cfg = RepeatStudioConfig {
            source: target_source,
            surah: req.surah,
            from_ayah: req.from_ayah,
            to_ayah: req.to_ayah,
            verse_repeat_count: req.verse_repeat_count,
            range_repeat_count: req.range_repeat_count,
            mushaf_rewayah: req.mushaf_rewayah.unwrap_or(RewayahId::Hafs),
            units,
        };
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .start_repeat_studio(cfg, numbering, req.seek_to_start, Some(now_ms))?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Attaches or refreshes resolved `TimingNumbering` on an active Main/Queue Repeat Studio
    /// session (e.g. after CDN timings download or caller supplies in-memory timings).
    ///
    /// Preserves any pending deferred initial seek (`from_ayah > 1` on an uncached surah) so the
    /// next `audio_repeat_studio_tick` / `audio_unified_sync_position_ms` emits `SeekToMs`, or
    /// prefer [`Self::audio_repeat_studio_attach_timings`] to receive the deferred `SeekToMs`
    /// transition immediately on timestamp arrival (`MAJOR-4`).
    pub fn audio_repeat_studio_set_timings(
        &self,
        surah: u16,
        rewayat_id: Option<String>,
        reciter_rewayah_name: Option<String>,
        raw_timings: Vec<FfiRawAyahTiming>,
    ) -> Result<FfiRepeatStudioSnapshot, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let numbering = self.resolve_numbering_for_repeat_studio(
            surah,
            rewayat_id.as_deref(),
            reciter_rewayah_name.as_deref(),
            &raw_timings,
        )?;
        let mut audio = lock_state(&self.audio, "audio")?;
        if let Some(n) = numbering {
            Ok(audio.set_repeat_studio_timings(n).into())
        } else {
            Ok(audio.repeat_studio_snapshot().into())
        }
    }

    /// Attaches or refreshes resolved `TimingNumbering` on an active Main/Queue Repeat Studio
    /// session and immediately emits `AudioEffect::SeekToMs` if a deferred initial seek
    /// (`from_ayah > 1` on an uncached surah, `MAJOR-4`) was pending.
    pub fn audio_repeat_studio_attach_timings(
        &self,
        surah: u16,
        rewayat_id: Option<String>,
        reciter_rewayah_name: Option<String>,
        raw_timings: Vec<FfiRawAyahTiming>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let numbering = self.resolve_numbering_for_repeat_studio(
            surah,
            rewayat_id.as_deref(),
            reciter_rewayah_name.as_deref(),
            &raw_timings,
        )?;
        let now_ms = current_unix_ms().max(0) as u64;
        let (emitted_seek, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            if let Some(n) = numbering {
                let before_seq = audio.transition_seq();
                let t = audio.set_repeat_studio_timings_with_seek(n, Some(now_ms));
                (t.transition_seq != before_seq, t.into())
            } else {
                (false, audio.snapshot().into())
            }
        };
        if emitted_seek {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Stops Rust-owned Main/Queue Verse A-B Repeat Studio and clears `RepeatMode::AyahRange`.
    pub fn audio_repeat_studio_stop(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.stop_repeat_studio().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Returns a read-only snapshot of Rust-owned Main/Queue Verse A-B Repeat Studio state.
    pub fn audio_repeat_studio_snapshot(&self) -> Result<FfiRepeatStudioSnapshot, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.repeat_studio_snapshot().into())
    }

    /// Evaluates one Main/Queue position tick against Rust-owned Repeat Studio with explicit clock
    /// timestamp and 2,000 ms seek-settle control (never emits observer `AudioTransition` spam).
    pub fn audio_repeat_studio_tick(
        &self,
        source: AudioSourceKind,
        position_ms: u64,
        now_ms: Option<u64>,
        enforce_seek_settle: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let effective_now = now_ms.or_else(|| Some(current_unix_ms().max(0) as u64));
        let mut audio = lock_state(&self.audio, "audio")?;
        Ok(audio
            .sync_position_ms_at(source, position_ms, effective_now, enforce_seek_settle)
            .into())
    }

    /// Enables or disables CarPlay / car mode (`LockScreenService.setCarMode`).
    pub fn audio_set_car_mode(
        &self,
        enabled: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_car_mode(enabled).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Sets the CarPlay Now Playing ayah label for Main playback (`LockScreenService.setCarAyahLabel`).
    pub fn audio_set_car_ayah_label(
        &self,
        label: Option<String>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_car_ayah_label(label).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Routes CarPlay Next/Previous directly to Mushaf verse stepping while Mushaf holds the
    /// lock screen (`LockScreenService.skipMushafVerseIfHeld`). Returns `None` otherwise.
    pub fn audio_skip_mushaf_verse_if_held(
        &self,
        forward: bool,
    ) -> Result<Option<FfiUnifiedAudioTransition>, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let maybe_raw = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .skip_mushaf_verse_if_held(forward, |rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let maybe_transition: Option<FfiUnifiedAudioTransition> = match maybe_raw {
            Some(t) => {
                Some(self.localized_transition(self.finalize_mushaf_timing_vote_if_local(t)?))
            }
            None => None,
        };
        if let Some(ref transition) = maybe_transition {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(maybe_transition)
    }

    /// Returns exact `origin/develop` playback speed presets (`ListeningMenus.tsx` & CarPlay).
    pub fn audio_playback_speed_presets(&self) -> FfiPlaybackSpeedPresets {
        FfiPlaybackSpeedPresets {
            options: PLAYBACK_SPEED_PRESETS.to_vec(),
            carplay_cycle_rates: CARPLAY_PLAYBACK_SPEED_PRESETS.to_vec(),
            min_rate: MIN_PLAYBACK_SPEED,
            max_rate: MAX_PLAYBACK_SPEED,
            default_rate: DEFAULT_PLAYBACK_SPEED,
        }
    }

    /// Returns exact `origin/develop` sleep timer presets (`constants/playback.ts`).
    pub fn audio_sleep_timer_presets(&self) -> FfiSleepTimerPresets {
        FfiSleepTimerPresets {
            preset_minutes: SLEEP_TIMER_PRESET_MINUTES.to_vec(),
            tolerance_minutes: SLEEP_TIMER_OPTION_TOLERANCE_MINUTES,
            supports_end_of_surah: true,
        }
    }

    /// Returns the highlighted sleep-timer UI option (`"endOfSurah"` or `"5"`..`"60"`), if any.
    pub fn audio_selected_sleep_timer_option(&self) -> Result<Option<String>, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        let Some(timer) = audio.coordinator().sleep_timer() else {
            return Ok(None);
        };
        let label = match timer.timer {
            SleepTimer::EndOfSurah => Some("endOfSurah".to_owned()),
            SleepTimer::Minutes(chosen) => {
                let remaining_mins = timer.remaining_ms.map(|ms| (ms as f64) / 60_000.0);
                selected_sleep_timer_option(remaining_mins, chosen).map(|m| m.to_string())
            }
        };
        Ok(label)
    }

    /// Resolves a track's display rewayah and fallback flag (`useCurrentTrackRewayah.ts`).
    ///
    /// When `rewayah_name` is absent and `raw_rewayah_id` is a catalog/mp3quran `rewayat_id`
    /// (e.g. `"101"` or `"14"`), automatically resolves the catalog rewayat name via
    /// `ReciterCatalog` / `RewayahMemory` before deciding fallback.
    pub fn audio_resolve_track_rewayah(
        &self,
        rewayah_name: Option<String>,
        raw_rewayah_id: Option<String>,
        had_explicit_rewayah: bool,
    ) -> FfiResolvedTrackRewayah {
        let mut effective_name = rewayah_name.filter(|s| !s.trim().is_empty());
        if effective_name.is_none()
            && let Some(ref raw_id) = raw_rewayah_id
            && !raw_id.trim().is_empty()
            && CanonicalRewayah::resolve_from_name(raw_id).is_none()
        {
            effective_name = self.lookup_catalog_rewayat_name(raw_id);
        }
        resolve_track_rewayah(
            effective_name.as_deref(),
            raw_rewayah_id.as_deref(),
            had_explicit_rewayah,
        )
        .into()
    }

    /// Emits a startup saved-rewayah fallback notice (`rewayahFallbackNotice.ts`) for Swift UI.
    pub fn audio_report_saved_rewayah_fallback(
        &self,
        from_rewayah: RewayahId,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.report_saved_rewayah_fallback(from_rewayah)
        };
        let transition = self.localized_transition(raw_transition);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }
}
