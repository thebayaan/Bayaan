//! Ayah timestamps for follow-along playback, bundled and cached.

use std::sync::atomic::Ordering;

use bayaan_audio::AudioChannel;
use bayaan_db::{
    LocalTimestampCacheDb, RawAyahTiming, TIMESTAMP_DATA_VERSION, TIMESTAMPS_CACHE_DB_FILENAME,
};
use bayaan_models::{BayaanError, VerseKey};

use crate::audio_types::{FfiLocalTimestampsStatus, FfiRawAyahTiming};
use crate::types::{FfiAyahTiming, FfiEngineEvent, FfiTimestampMeta, FfiUnifiedAudioTransition};

use super::timing_lookup::{parse_downloaded_timings, to_mushaf_timings};
use super::{BayaanEngine, current_unix_ms, lock_state, read_lock, write_lock};

#[uniffi::export]
impl BayaanEngine {
    /// O(log n) binary search returning the active ayah timing at `position_ms` for Follow-Along.
    pub fn verse_at_position_ms(
        &self,
        reciter_id: String,
        surah: u16,
        position_ms: u64,
    ) -> Result<Option<FfiAyahTiming>, BayaanError> {
        self.ensure_timestamps()?;
        let guard = read_lock(&self.timestamps, "timestamps")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "timestamps.db".to_owned(),
        })?;
        Ok(db
            .verse_at_position_ms(&reciter_id, surah, position_ms)?
            .map(Into::into))
    }

    /// Returns the seek millisecond timing bounds for `verse_key`.
    pub fn position_for_verse(
        &self,
        reciter_id: String,
        verse_key: VerseKey,
    ) -> Result<Option<FfiAyahTiming>, BayaanError> {
        self.ensure_timestamps()?;
        let guard = read_lock(&self.timestamps, "timestamps")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "timestamps.db".to_owned(),
        })?;
        Ok(db
            .position_for_verse(&reciter_id, verse_key)?
            .map(Into::into))
    }

    /// Lists all reciter timing streams registered in `timestamps.db`.
    pub fn timestamp_reciters(&self) -> Result<Vec<FfiTimestampMeta>, BayaanError> {
        self.ensure_timestamps()?;
        let guard = read_lock(&self.timestamps, "timestamps")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "timestamps.db".to_owned(),
        })?;
        Ok(db.list_reciters().into_iter().map(Into::into).collect())
    }

    /// Configures an explicit writable local `timestamps_v5.db` cache path (for iOS/Android
    /// app containers or tests where `user_db_path` is in-memory).
    pub fn configure_timestamps_cache_db(&self, db_path: String) -> Result<(), BayaanError> {
        let db = LocalTimestampCacheDb::open_read_write(&db_path)?;
        *write_lock(&self.timestamps_cache, "timestamps_cache")? = Some(db);
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        Ok(())
    }

    /// Parses raw CDN/local timestamp JSON (preserving `ayah == 0` pre-roll and non-Hafs
    /// rewayah ayah counts like Bazzi `112:5`) and atomically caches it into `timestamps_v5.db`
    /// under `TIMESTAMP_DATA_VERSION = 2`. A payload without one timed verse is an error and
    /// leaves the timings already cached as they are.
    pub fn timestamps_cache_surah_json(
        &self,
        rewayat_id: String,
        surah: u16,
        json: String,
        source: String,
    ) -> Result<u32, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        // @ai-start
        let rows: Vec<RawAyahTiming> = parse_downloaded_timings(surah, &json)?
            .into_iter()
            .map(|r| RawAyahTiming {
                surah: r.surah_number,
                ayah: r.ayah_number,
                timestamp_from_ms: r.timestamp_from_ms,
                timestamp_to_ms: r.timestamp_to_ms,
                duration_ms: r.duration_ms,
            })
            .collect();
        // @ai-end
        let count = rows.len().min(u32::MAX as usize) as u32;
        let src = if source.trim().is_empty() {
            "r2"
        } else {
            source.trim()
        };
        let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: TIMESTAMPS_CACHE_DB_FILENAME.to_owned(),
        })?;
        db.write_surah_timings(
            &rewayat_id,
            surah,
            &rows,
            src,
            current_unix_ms(),
            TIMESTAMP_DATA_VERSION,
        )?;
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        Ok(count)
    }

    /// Returns `true` if `(rewayat_id, surah)` is completely cached offline in local
    /// `timestamps_v5.db`, RN `timestamps_v5.db`, or bundled `timestamps.db`.
    pub fn timestamps_is_surah_cached_locally(&self, rewayat_id: String, surah: u16) -> bool {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        self.has_local_surah_timings(&rewayat_id, surah)
    }

    /// Returns `true` iff `(rewayat_id, surah)` is cached locally with fresh
    /// `data_version >= TIMESTAMP_DATA_VERSION` (`2`) or in bundled `timestamps.db`.
    ///
    /// Stale v0/v1 rows in `timestamps_v5.db` return `false` here so online callers can
    /// upgrade them in the background while still serving them offline.
    pub fn timestamps_is_surah_fresh_locally(&self, rewayat_id: String, surah: u16) -> bool {
        self.timestamps_local_surah_status(rewayat_id, surah)
            .is_fresh
    }

    /// Returns complete offline cache availability & `data_version` freshness metadata for
    /// `(rewayat_id, surah)` across native `timestamps_v5.db`, pooled RN `timestamps_v5.db`,
    /// and bundled `timestamps.db`.
    pub fn timestamps_local_surah_status(
        &self,
        rewayat_id: String,
        surah: u16,
    ) -> FfiLocalTimestampsStatus {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();

        let mut stale_fallback: Option<(String, u32)> = None;

        if let Ok(cache_guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = cache_guard.as_ref()
            && let Ok(Some((src, ver, is_fresh))) = db.surah_cache_status(&rewayat_id, surah)
        {
            if is_fresh {
                return FfiLocalTimestampsStatus {
                    is_cached: true,
                    is_fresh: true,
                    data_version: ver,
                    source: Some(src),
                };
            }
            stale_fallback = Some((src, ver));
        }

        if let Ok(rn_guard) = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && let Some(db) = rn_guard.as_ref()
            && let Ok(Some((src, ver, is_fresh))) = db.surah_cache_status(&rewayat_id, surah)
        {
            if is_fresh {
                return FfiLocalTimestampsStatus {
                    is_cached: true,
                    is_fresh: true,
                    data_version: ver,
                    source: Some(src),
                };
            }
            if stale_fallback.is_none() {
                stale_fallback = Some((src, ver));
            }
        }

        if let Ok(ts_guard) = read_lock(&self.timestamps, "timestamps")
            && let Some(db) = ts_guard.as_ref()
            && db.has_surah(&rewayat_id, surah).unwrap_or(false)
        {
            let ver = db
                .reciter_meta(&rewayat_id)
                .map(|m| m.version)
                .unwrap_or(TIMESTAMP_DATA_VERSION);
            return FfiLocalTimestampsStatus {
                is_cached: true,
                is_fresh: true,
                data_version: ver,
                source: Some("bundled".to_owned()),
            };
        }

        if let Some((src, ver)) = stale_fallback {
            FfiLocalTimestampsStatus {
                is_cached: true,
                is_fresh: false,
                data_version: ver,
                source: Some(src),
            }
        } else {
            FfiLocalTimestampsStatus {
                is_cached: false,
                is_fresh: false,
                data_version: 0,
                source: None,
            }
        }
    }

    /// Returns all offline raw ayah timings for `(rewayat_id, surah)` preserving `ayah == 0`
    /// pre-roll entries and rewayah counts > Hafs (e.g. Bazzi `112:5`).
    pub fn timestamps_raw_for_surah(
        &self,
        rewayat_id: String,
        surah: u16,
    ) -> Result<Vec<FfiRawAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        Ok(self
            .lookup_local_raw_timings(&rewayat_id, surah)
            .unwrap_or_default()
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns all offline ayah timings for `(reciter_id, surah)` from local
    /// `timestamps_v5.db` or bundled `timestamps.db`, sorted ascending.
    pub fn timestamps_for_surah(
        &self,
        reciter_id: String,
        surah: u16,
    ) -> Result<Vec<FfiAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        // @ai-start
        if let Some(rows) = self.lookup_local_raw_timings(&reciter_id, surah) {
            let mut out = Vec::with_capacity(rows.len());
            for row in rows {
                if let Ok(verse_key) = VerseKey::new(surah, row.ayah_number) {
                    out.push(FfiAyahTiming {
                        verse_key,
                        timestamp_from_ms: row.timestamp_from_ms,
                        timestamp_to_ms: row.timestamp_to_ms,
                        duration_ms: row.timestamp_to_ms.saturating_sub(row.timestamp_from_ms),
                    });
                }
            }
            return Ok(out);
        }
        // @ai-end
        Ok(Vec::new())
    }

    /// Parses Bayaan CDN timestamp JSON into sorted [`FfiAyahTiming`] entries in pure Rust.
    /// A payload without one timed verse is an error, as in [`Self::timestamps_cache_surah_json`].
    pub fn parse_cdn_timestamps_json(
        &self,
        surah: u16,
        json: String,
    ) -> Result<Vec<FfiAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        // @ai-start
        let mut parsed = parse_downloaded_timings(surah, &json)?;
        parsed.sort_by_key(|r| (r.timestamp_from_ms, r.ayah_number));
        let mut out = Vec::with_capacity(parsed.len());
        for row in parsed {
            if let Ok(verse_key) = VerseKey::new(surah, row.ayah_number) {
                out.push(FfiAyahTiming {
                    verse_key,
                    timestamp_from_ms: row.timestamp_from_ms,
                    timestamp_to_ms: row.timestamp_to_ms,
                    duration_ms: row.timestamp_to_ms.saturating_sub(row.timestamp_from_ms),
                });
            }
        }
        // @ai-end
        Ok(out)
    }

    // @ai-start
    /// Starts the Mushaf session waiting for `(rewayat_id, surah)` from the timings on this device,
    /// stale ones included, without storing them again as current. For when the download
    /// `FetchTimestamps` asked for fails: only then does RN play stale timings
    /// (`TimestampService.loadTimestamps`).
    ///
    /// Returns `None` and changes nothing when the device has no timings for this surah, or when the
    /// session is not waiting for them or has lost the audio to another player meanwhile; the host
    /// then reports the failure.
    pub fn mushaf_player_provide_cached_timestamps(
        &self,
        rewayat_id: String,
        surah: u16,
    ) -> Result<Option<FfiUnifiedAudioTransition>, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let Some(rows) = self.lookup_local_raw_timings(&rewayat_id, surah) else {
            return Ok(None);
        };
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            let player = audio.mushaf_player();
            if audio.active_channel() != AudioChannel::Mushaf
                || !player.is_loading()
                || player.rewayat_id() != rewayat_id
                || player.current_surah() != surah
            {
                return Ok(None);
            }
            audio.mushaf_provide_timestamps(&rewayat_id, surah, to_mushaf_timings(rows))
        };
        let transition =
            self.localized_transition(self.finalize_mushaf_timing_vote_if_local(raw_transition)?);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(Some(transition))
    }
    // @ai-end
}
