//! Timing numbering across rewayat and word or verse lookup by position.

use std::sync::Arc;
use std::sync::atomic::Ordering;

use bayaan_audio::{
    CanonicalRewayah, REWAYAH_MEMORY_STORAGE_ID, RawAyahTimestamp, RewayahVerseMapService,
    SurahNumberingCacheKey, SurahNumberingInput, TimingNumbering, TimingNumberingMode,
    TimingSetClass, WordTimingSegment, binary_search_word, decide_surah_numbering,
    is_in_basmala_intro,
};
use bayaan_models::{BayaanError, RewayahId, VerseKey};

use crate::audio_types::{
    FfiEntryAyahRange, FfiMappedAyahTiming, FfiRawAyahTiming, FfiSurahTimingMapping,
    FfiTimingNumberingMode, FfiTimingSetClass, FfiTrackedPositionResult, FfiWordTimingSegment,
};
use crate::types::FfiAyahTiming;

use super::timing_lookup::parse_downloaded_timings;
use super::{BayaanEngine, build_ffi_surah_timing_mapping, current_unix_ms, lock_state};

// @ai-start
/// Whether the host still has to run the set-level vote: this surah's numbering depends on the
/// set's class, and `set_class` holds neither a verdict nor a failed vote in its cooldown
/// (`TimingNumberingService.resolveSync` returning null).
fn needs_set_vote(
    numbering: &TimingNumbering,
    set_class: Option<TimingSetClass>,
    verse_map: &RewayahVerseMapService,
) -> bool {
    decide_surah_numbering(
        SurahNumberingInput {
            reciter_rewayah: numbering.reciter_rewayah(),
            surah: numbering.surah(),
            entries: numbering.entries(),
            set_class,
        },
        verse_map,
    )
    .needs_set_class
}
// @ai-end

#[uniffi::export]
impl BayaanEngine {
    /// Maps Hafs-numbered timing entries onto `rewayah`'s Mushaf verse units and display labels
    /// using embedded contract-C3 verse maps (`RewayahVerseMapService`).
    pub fn timing_map_hafs_to_rewayah(
        &self,
        rewayah: RewayahId,
        surah: u16,
        timings: Vec<FfiAyahTiming>,
    ) -> Result<FfiSurahTimingMapping, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let raw: Vec<RawAyahTimestamp> = timings
            .into_iter()
            .map(|t| RawAyahTimestamp {
                surah_number: surah,
                ayah_number: t.verse_key.ayah,
                timestamp_from_ms: t.timestamp_from_ms,
                timestamp_to_ms: t.timestamp_to_ms,
                duration_ms: t.duration_ms,
            })
            .collect();
        let target_rw = CanonicalRewayah::from_rewayah_id(rewayah);
        let svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        let numbering = TimingNumbering::create(
            surah,
            bayaan_audio::TimingNumberingMode::Hafs,
            Some(CanonicalRewayah::Hafs),
            "hafs-to-rewayah-map",
            &raw,
            svc.verse_map(),
        );
        Ok(build_ffi_surah_timing_mapping(
            &numbering,
            false,
            target_rw,
            svc.verse_map(),
        ))
    }

    /// Runs complete `TimingNumberingService` resolution (`Hafs` / `Riwayah` / `Disabled`) on
    /// `timings_json` for `(rewayat_id, surah)`, consulting local discriminating surahs WITHOUT
    /// poisoning the 5-minute retry cooldown when fewer than 3 sample surahs are cached yet.
    /// A payload without one timed verse is an error, as in [`Self::timestamps_cache_surah_json`].
    pub fn timing_resolve_surah_numbering(
        &self,
        rewayat_id: String,
        surah: u16,
        timings_json: String,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<FfiSurahTimingMapping, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw = parse_downloaded_timings(surah, &timings_json)?; // @ai
        let reciter_rw =
            self.resolve_reciter_rewayah_for_id(&rewayat_id, reciter_rewayah_name.as_deref())?;
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        let data_version = self.timestamps_cache_epoch.load(Ordering::Acquire);

        let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        let numbering = self.resolve_numbering_without_poisoning_cooldown(
            &mut svc,
            &rewayat_id,
            surah,
            &raw,
            reciter_rw,
            catalog_surahs.as_deref(),
            now_ms,
        );
        let effective_set_class =
            reciter_rw.and_then(|rw| svc.known_set_class(&rewayat_id, rw, now_ms));
        let arc = Arc::new(numbering);
        svc.cache_numbering(
            SurahNumberingCacheKey {
                rewayat_id,
                surah,
                reciter_rewayah: reciter_rw,
                set_class: effective_set_class,
                data_version,
            },
            Arc::clone(&arc),
        );
        Ok(build_ffi_surah_timing_mapping(
            &arc,
            needs_set_vote(&arc, effective_set_class, svc.verse_map()), // @ai
            displayed,
            svc.verse_map(),
        ))
    }

    /// Resolves per-surah `TimingNumbering` directly from locally cached `timestamps_v5.db` /
    /// bundled `timestamps.db` (populating the active in-memory cache without JSON round-trip).
    pub fn timing_resolve_local_surah_numbering(
        &self,
        rewayat_id: String,
        surah: u16,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<Option<FfiSurahTimingMapping>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, set_class)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        let svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        Ok(Some(build_ffi_surah_timing_mapping(
            &numbering,
            needs_set_vote(&numbering, set_class, svc.verse_map()), // @ai
            displayed,
            svc.verse_map(),
        )))
    }

    /// O(log n) cached lookup of the active translated ayah at `position_ms` for `(rewayat_id, surah)`
    /// with ZERO SQLite reads and ZERO `TimingNumbering` rebuilds on steady-state 20 Hz ticks.
    pub fn timing_lookup_ayah_at_position(
        &self,
        rewayat_id: String,
        surah: u16,
        position_ms: u64,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<Option<FfiMappedAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        Ok(numbering
            .track_position_ms(position_ms, displayed)
            .map(Into::into))
    }

    /// Single-call O(log n) cached Follow-Along tick returning numbering mode, Basmala intro
    /// state, and active translated ayah with ZERO SQLite reads and ZERO per-tick allocations.
    pub fn timing_track_position_cached(
        &self,
        rewayat_id: String,
        surah: u16,
        position_ms: u64,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<FfiTrackedPositionResult, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(FfiTrackedPositionResult {
                mode: FfiTimingNumberingMode::Disabled,
                in_basmala_intro: false,
                active_ayah: None,
            });
        };
        let mode = numbering.mode();
        if mode == TimingNumberingMode::Disabled {
            return Ok(FfiTrackedPositionResult {
                mode: FfiTimingNumberingMode::Disabled,
                in_basmala_intro: false,
                active_ayah: None,
            });
        }
        let in_basmala_intro = numbering.is_in_basmala_intro(position_ms);
        if in_basmala_intro {
            return Ok(FfiTrackedPositionResult {
                mode: mode.into(),
                in_basmala_intro: true,
                active_ayah: None,
            });
        }
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        let active_ayah = numbering
            .track_position_ms(position_ms, displayed)
            .map(Into::into);
        Ok(FfiTrackedPositionResult {
            mode: mode.into(),
            in_basmala_intro: false,
            active_ayah,
        })
    }

    /// O(log n) word-level timestamp synchronization lookup inside an ayah's word segments.
    pub fn timing_lookup_word_at_position(
        &self,
        segments: Vec<FfiWordTimingSegment>,
        position_ms: u64,
    ) -> Option<FfiWordTimingSegment> {
        let mut rust_segs: Vec<WordTimingSegment> = segments.into_iter().map(Into::into).collect();
        rust_segs.sort_by_key(|s| (s.timestamp_from_ms, s.word_position));
        binary_search_word(&rust_segs, position_ms)
            .copied()
            .map(Into::into)
    }

    /// Returns `true` when `position_ms` falls inside a surah's Basmala intro before verse 1
    /// (`isInBasmalaIntro` 1:1 parity — always `false` for Al-Fatihah 1 and At-Tawbah 9).
    pub fn timing_is_in_basmala_intro(
        &self,
        surah: u16,
        timings: Vec<FfiRawAyahTiming>,
        position_ms: u64,
    ) -> bool {
        let raw: Vec<RawAyahTimestamp> = timings.into_iter().map(Into::into).collect();
        is_in_basmala_intro(&raw, position_ms, surah)
    }

    /// Returns the raw timing entry where playback of `hafs_ayah` starts (including nearest
    /// reciter-verse fallback for Fatiha `1:1` on Warsh/Qalun/Duri/Susi).
    pub fn timing_start_entry_for_hafs_ayah(
        &self,
        rewayat_id: String,
        surah: u16,
        hafs_ayah: u16,
        reciter_rewayah_name: Option<String>,
    ) -> Result<Option<FfiRawAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        Ok(numbering
            .start_entry_for_hafs_ayah(hafs_ayah)
            .map(Into::into))
    }

    /// Returns the inclusive upstream entry-ayah range covering `hafs_ayah` (spanning split
    /// rewayah entries such as Warsh `2:255` -> `253..=254` or Bazzi `112:3` -> `3..=4`).
    pub fn timing_entry_range_for_hafs_ayah(
        &self,
        rewayat_id: String,
        surah: u16,
        hafs_ayah: u16,
        reciter_rewayah_name: Option<String>,
    ) -> Result<Option<FfiEntryAyahRange>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        Ok(numbering
            .entry_range_for_hafs_ayah(hafs_ayah)
            .map(Into::into))
    }

    /// Returns the deterministic discriminating sample surahs used by set-level voting for `rewayah`.
    pub fn timing_discriminating_sample_surahs(&self, rewayah: RewayahId) -> Vec<u16> {
        let Ok(svc) = lock_state(&self.timing_numbering, "timing_numbering") else {
            return Vec::new();
        };
        svc.discriminating_sample_surahs(CanonicalRewayah::from_rewayah_id(rewayah), |_| true)
    }

    /// Returns the deterministic discriminating sample surahs for `(rewayat_id, rewayah)`
    /// filtered by `ReciterCatalog` surah coverage for partial reciters (`MAJOR-4`).
    pub fn timing_discriminating_sample_surahs_for_rewayat(
        &self,
        rewayat_id: String,
        rewayah: RewayahId,
    ) -> Vec<u16> {
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let Ok(svc) = lock_state(&self.timing_numbering, "timing_numbering") else {
            return Vec::new();
        };
        svc.discriminating_sample_surahs(CanonicalRewayah::from_rewayah_id(rewayah), |s| {
            Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
        })
    }

    /// Returns discriminating sample surahs NOT yet cached locally for `(rewayat_id, reciter_rewayah_name)`
    /// when a set-level vote is still needed (consulting catalog `surah_list` for partial reciters,
    /// returning empty if set class is already known or in cooldown).
    pub fn timing_missing_sample_surahs(
        &self,
        rewayat_id: String,
        reciter_rewayah_name: Option<String>,
    ) -> Vec<u16> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let Ok(Some(rw)) =
            self.resolve_reciter_rewayah_for_id(&rewayat_id, reciter_rewayah_name.as_deref())
        else {
            return Vec::new();
        };
        if rw == CanonicalRewayah::Hafs {
            return Vec::new();
        }
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let Ok(mut svc) = lock_state(&self.timing_numbering, "timing_numbering") else {
            return Vec::new();
        };
        svc.missing_discriminating_sample_surahs(
            &rewayat_id,
            rw,
            |s| Self::catalog_allows_surah(catalog_surahs.as_deref(), s),
            |s| self.has_local_surah_timings(&rewayat_id, s),
            now_ms,
        )
    }

    /// Finalizes a set-level numbering vote after fetching missing discriminating sample surahs
    /// into local `timestamps_v5.db` (stamping the 5-minute retry cooldown ONLY if the vote still
    /// has fewer than 3 observations or timed out).
    pub fn timing_complete_set_vote(
        &self,
        rewayat_id: String,
        reciter_rewayah_name: Option<String>,
        timed_out: bool,
    ) -> Result<FfiTimingSetClass, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let Some(rw) =
            self.resolve_reciter_rewayah_for_id(&rewayat_id, reciter_rewayah_name.as_deref())?
        else {
            return Ok(FfiTimingSetClass::Unknown);
        };
        if rw == CanonicalRewayah::Hafs {
            return Ok(FfiTimingSetClass::Hafs);
        }
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let verdict = {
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
        };
        // Also propagate resolved set class into active Mushaf controller if matching.
        {
            let mut audio = lock_state(&self.audio, "audio")?;
            if audio.mushaf_player().rewayat_id() == rewayat_id {
                audio.mushaf_set_timing_set_class(&rewayat_id, Some(verdict));
            }
        }
        Ok(verdict.into())
    }

    /// Remembers `rewayat_id -> rewayah_name` in `TimingNumberingService` (`timing-set-rewayah`)
    /// and persists the updated map to `UserDb`. Returns the canonical slug remembered, if any.
    pub fn timing_remember_rewayah(
        &self,
        rewayat_id: String,
        rewayah_name: String,
    ) -> Result<Option<String>, BayaanError> {
        let parsed = CanonicalRewayah::resolve_from_name(&rewayah_name);
        let (changed, snapshot_json) = {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let changed = svc.rewayah_memory_mut().set(&rewayat_id, parsed);
            if changed {
                svc.invalidate_resolved_rewayah(&rewayat_id);
                svc.invalidate_rewayat(&rewayat_id);
            }
            let json = if changed {
                Some(
                    serde_json::to_string(&svc.rewayah_memory().to_string_map()).map_err(|e| {
                        BayaanError::SerializationError {
                            message: format!("failed to serialize timing-set-rewayah: {e}"),
                        }
                    })?,
                )
            } else {
                None
            };
            (changed, json)
        };
        if changed && let Some(json) = snapshot_json {
            self.user_db
                .set_preference(REWAYAH_MEMORY_STORAGE_ID, &json, current_unix_ms())?;
        }
        Ok(parsed.map(|r| r.as_slug().to_owned()))
    }

    /// Returns the remembered canonical rewayah slug for `rewayat_id`, if any.
    pub fn timing_get_remembered_rewayah(&self, rewayat_id: String) -> Option<String> {
        let svc = lock_state(&self.timing_numbering, "timing_numbering").ok()?;
        svc.rewayah_memory()
            .get(&rewayat_id)
            .map(|r| r.as_slug().to_owned())
    }

    /// Returns the already-cached set-level classification (`Hafs` / `Riwayah` / `Unknown`) for
    /// `(rewayat_id, reciter_rewayah_name)` without triggering I/O.
    pub fn timing_known_set_class(
        &self,
        rewayat_id: String,
        reciter_rewayah_name: Option<String>,
    ) -> Option<FfiTimingSetClass> {
        let now_ms = current_unix_ms().max(0) as u64;
        let mut svc = lock_state(&self.timing_numbering, "timing_numbering").ok()?;
        let rw = reciter_rewayah_name
            .as_deref()
            .and_then(CanonicalRewayah::resolve_from_name)
            .or_else(|| svc.rewayah_memory().get(&rewayat_id))?;
        svc.known_set_class(&rewayat_id, rw, now_ms).map(Into::into)
    }
}
