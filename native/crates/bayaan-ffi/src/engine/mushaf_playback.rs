//! Ayah-by-ayah playback inside the mushaf.

use std::sync::atomic::Ordering;

use bayaan_audio::{
    CanonicalRewayah, MushafAyahTiming, MushafPlaybackConfig, MushafVerseEndpoint,
    RawAyahTimestamp, TimingSetClass, parse_raw_timestamps_json,
};
use bayaan_db::{RawAyahTiming, TIMESTAMP_DATA_VERSION};
use bayaan_models::BayaanError;

use crate::mushaf_native_ffi::FfiMushafPlaybackRequest;
use crate::types::{FfiEngineEvent, FfiUnifiedAudioTransition};

use super::{BayaanEngine, current_unix_ms, lock_state, read_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Starts Mushaf ayah-by-ayah playback atomically, consulting local `timestamps_v5.db` /
    /// bundled `timestamps.db` BEFORE CDN `FetchTimestamps`, auto-resolving `reciter_id` from
    /// `ReciterCatalog` for offline MP3 lookup, and running set-level voting ONLY when required.
    pub fn mushaf_player_start(
        &self,
        req: FfiMushafPlaybackRequest,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let mut cfg: MushafPlaybackConfig = req.into();

        // Auto-resolve catalog `reciter_id` when omitted so offline downloaded MP3s resolve locally (`BLOCKER-2`).
        if cfg
            .reciter_id
            .as_deref()
            .is_none_or(|id| id.trim().is_empty())
        {
            let _ = self.ensure_reciters();
            let guard = read_lock(&self.reciters, "reciters")?;
            if let Some(catalog) = guard.as_ref()
                && let Some((reciter, _)) = catalog.find_rewayat(&cfg.rewayat_id)
            {
                cfg.reciter_id = Some(reciter.id.clone());
            }
        }

        // Resolve reciter rewayah & ALREADY-KNOWN set class BEFORE locking `audio` (Rule 7).
        // Do NOT run set-level voting unconditionally here — only vote if `decision.needs_set_class`
        // actually fires (preventing 5-minute cooldown poisoning on cold caches, `MAJOR-1`).
        let resolved_rw = self
            .resolve_reciter_rewayah_for_id(&cfg.rewayat_id, cfg.reciter_rewayah_name.as_deref())?;
        if cfg.reciter_rewayah_name.is_none()
            && let Some(rw) = resolved_rw
        {
            cfg.reciter_rewayah_name = Some(rw.as_slug().to_owned());
        }
        let known_set_class = match resolved_rw {
            Some(rw) if rw != CanonicalRewayah::Hafs => {
                let now_ms = current_unix_ms().max(0) as u64;
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                svc.known_set_class(&cfg.rewayat_id, rw, now_ms)
            }
            _ => None,
        };
        let catalog_surahs = self.snapshot_catalog_available_surahs(&cfg.rewayat_id);

        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_set_timing_set_class(&cfg.rewayat_id, known_set_class);
            audio.mushaf_set_available_surahs(&cfg.rewayat_id, catalog_surahs);
            audio.mushaf_start_with_lookup(cfg, |rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Feeds downloaded CDN timestamps JSON into the active Mushaf playback session and
    /// best-effort persists them into local `timestamps_v5.db` for future offline cross-surah use.
    pub fn mushaf_player_provide_timestamps_json(
        &self,
        rewayat_id: String,
        surah: u16,
        json: String,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let parsed_raw: Vec<RawAyahTimestamp> = parse_raw_timestamps_json(&json)?
            .into_iter()
            .map(|mut r| {
                if r.surah_number == 0 {
                    r.surah_number = surah;
                }
                r
            })
            .collect();
        // Persist best-effort into local `timestamps_v5.db` BEFORE acquiring `audio`.
        if !parsed_raw.is_empty()
            && let Ok(guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = guard.as_ref()
        {
            let rows: Vec<RawAyahTiming> = parsed_raw
                .iter()
                .map(|r| RawAyahTiming {
                    surah: r.surah_number,
                    ayah: r.ayah_number,
                    timestamp_from_ms: r.timestamp_from_ms,
                    timestamp_to_ms: r.timestamp_to_ms,
                    duration_ms: r.duration_ms,
                })
                .collect();
            if db
                .write_surah_timings(
                    &rewayat_id,
                    surah,
                    &rows,
                    "r2",
                    current_unix_ms(),
                    TIMESTAMP_DATA_VERSION,
                )
                .is_ok()
            {
                self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
            }
        }
        // Check already-known set class BEFORE locking `audio` (Rule 7).
        let known_set_class = {
            let resolved_rw = self.resolve_reciter_rewayah_for_id(&rewayat_id, None)?;
            match resolved_rw {
                Some(rw) if rw != CanonicalRewayah::Hafs => {
                    let now_ms = current_unix_ms().max(0) as u64;
                    let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                    svc.known_set_class(&rewayat_id, rw, now_ms)
                }
                _ => None,
            }
        };
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let mushaf_timings: Vec<MushafAyahTiming> = parsed_raw
            .into_iter()
            .map(|r| MushafAyahTiming {
                ayah: r.ayah_number,
                start_ms: r.timestamp_from_ms,
                end_ms: r.timestamp_to_ms,
            })
            .collect();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            if known_set_class.is_some() {
                audio.mushaf_set_timing_set_class(&rewayat_id, known_set_class);
            }
            if catalog_surahs.is_some() {
                audio.mushaf_set_available_surahs(&rewayat_id, catalog_surahs);
            }
            audio.mushaf_provide_timestamps(&rewayat_id, surah, mushaf_timings)
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Completes a Mushaf set-level timing vote after fetching missing discriminating sample
    /// surahs into local `timestamps_v5.db` (or on 5-second timeout/offline failure), activating
    /// any waiting surah (`MAJOR-1`).
    pub fn mushaf_player_complete_timing_vote(
        &self,
        rewayat_id: String,
        timed_out: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let reciter_rw = {
            let from_mushaf = {
                let audio = lock_state(&self.audio, "audio")?;
                if audio.mushaf_player().rewayat_id() == rewayat_id {
                    audio.mushaf_player().reciter_rewayah()
                } else {
                    None
                }
            };
            match from_mushaf {
                Some(rw) => Some(rw),
                None => self.resolve_reciter_rewayah_for_id(&rewayat_id, None)?,
            }
        };
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let verdict = match reciter_rw {
            Some(CanonicalRewayah::Hafs) => TimingSetClass::Hafs,
            Some(rw) => {
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                let v = svc.complete_vote_with_loader(
                    &rewayat_id,
                    rw,
                    |s| {
                        Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
                            && self.has_local_surah_timings(&rewayat_id, s)
                    },
                    |id, s| self.lookup_local_raw_timings(id, s),
                    timed_out,
                    now_ms,
                );
                svc.invalidate_rewayat(&rewayat_id);
                v
            }
            None => TimingSetClass::Unknown,
        };
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .mushaf_complete_timing_vote(&rewayat_id, verdict)
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Updates verse and range repeat counts on the Mushaf A-B repeat studio (cleanly resetting
    /// play counters).
    pub fn mushaf_player_set_repeat_counts(
        &self,
        verse_repeat: u32,
        range_repeat: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .mushaf_set_repeat_counts(verse_repeat, range_repeat)
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Updates or clears the inclusive A-B verse range on the Mushaf player (cleanly resetting
    /// play counters).
    pub fn mushaf_player_set_range(
        &self,
        range_start_surah: Option<u16>,
        range_start_ayah: Option<u16>,
        range_end_surah: Option<u16>,
        range_end_ayah: Option<u16>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let start = match (range_start_surah, range_start_ayah) {
            (Some(s), Some(a)) => Some(MushafVerseEndpoint { surah: s, ayah: a }),
            _ => None,
        };
        let end = match (range_end_surah, range_end_ayah) {
            (Some(s), Some(a)) => Some(MushafVerseEndpoint { surah: s, ayah: a }),
            _ => None,
        };
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_set_range(start, end).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Handles a Mushaf audio or timestamp load failure (`#503` Invariant 5), cleanly stopping
    /// Mushaf and restoring the prior owner (`Main` or `Adhkar`) in `Paused` state when available.
    pub fn mushaf_player_on_load_failed(
        &self,
        error_message: String,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_on_load_failed(error_message).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Advances Mushaf follow-along tick, consulting local timestamps BEFORE CDN on cross-surah
    /// range loops. Emits [`FfiEngineEvent::AudioTransition`] ONLY when discrete effects occur.
    pub fn mushaf_player_tick(
        &self,
        position_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_tick_with_lookup(position_ms, |rw, s| {
                self.lookup_local_mushaf_timings(rw, s)
            })
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        if !transition.effects.is_empty() {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Steps Mushaf playback to the next verse, consulting local timestamps offline across surahs.
    pub fn mushaf_player_next_verse(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_next_verse_with_lookup(|rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Steps Mushaf playback to the previous verse, consulting local timestamps offline across surahs.
    pub fn mushaf_player_previous_verse(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_previous_verse_with_lookup(|rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Handles natural end-of-surah in Mushaf playback, consulting local timestamps offline
    /// BEFORE falling back to CDN `FetchTimestamps`.
    pub fn mushaf_player_on_surah_ended(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_on_surah_ended_with_lookup(|rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Updates playback rate on the Mushaf player.
    pub fn mushaf_player_set_rate(
        &self,
        rate: f32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_set_rate(rate).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Pauses the active Mushaf playback session.
    pub fn mushaf_player_pause(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_pause().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Resumes a paused Mushaf playback session (atomically pausing competing playback/mic).
    pub fn mushaf_player_resume(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_resume().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Stops and clears the Mushaf playback session.
    pub fn mushaf_player_stop(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_stop().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }
}
