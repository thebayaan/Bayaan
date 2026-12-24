//! Local timing lookups and the numbering cache shared by playback and repeat.

use std::sync::Arc;
use std::sync::atomic::Ordering;

use bayaan_audio::{
    CanonicalRewayah, MushafAyahTiming, MushafPlayerEffect, REWAYAH_MEMORY_STORAGE_ID,
    RawAyahTimestamp, SurahNumberingCacheKey, SurahNumberingInput, TimingNumbering,
    TimingNumberingMode, TimingNumberingService, TimingSetClass, UnifiedAudioEffect,
    UnifiedAudioTransition, decide_surah_numbering,
};
use bayaan_db::{LocalTimestampCacheDb, TIMESTAMPS_CACHE_DB_FILENAME};
use bayaan_models::{AudioTrack, BayaanError, RewayahId, VerseKey};
use bayaan_quran::RewayahVerseUnits;

use crate::audio_types::FfiRawAyahTiming;

use super::{BayaanEngine, current_unix_ms, lock_state, read_lock, write_lock};

impl BayaanEngine {
    pub(super) fn get_or_build_rewayah_units(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> Result<Arc<RewayahVerseUnits>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        if let Some(hit) =
            lock_state(&self.rewayah_units_cache, "rewayah_units_cache")?.get(&(rewayah, surah))
        {
            return Ok(hit);
        }

        self.ensure_mushaf()?;
        let built = {
            let guard = read_lock(&self.mushaf, "mushaf")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "mushaf".to_owned(),
            })?;
            engine.reader().rewayah_verse_units(rewayah, surah)?
        };

        let mut cache = lock_state(&self.rewayah_units_cache, "rewayah_units_cache")?;
        if let Some(existing) = cache.get(&(rewayah, surah)) {
            return Ok(existing);
        }
        Ok(cache.insert((rewayah, surah), built))
    }

    /// Resolves `rewayat_id`'s canonical rewayah using explicit input -> reciter catalog ->
    /// persisted `timing-set-rewayah` memory, persisting any memory updates to `UserDb` AFTER
    /// dropping `timing_numbering`. Never holds `audio` or `reciters` while locking `timing_numbering`.
    pub(super) fn resolve_reciter_rewayah_for_id(
        &self,
        rewayat_id: &str,
        explicit_rewayah_name: Option<&str>,
    ) -> Result<Option<CanonicalRewayah>, BayaanError> {
        let (catalog_loaded, catalog_name) = if let Some(name) = explicit_rewayah_name
            && !name.trim().is_empty()
        {
            (true, Some(name.to_owned()))
        } else {
            let _ = self.ensure_reciters();
            let guard = read_lock(&self.reciters, "reciters")?;
            match guard.as_ref() {
                Some(catalog) => {
                    let found = catalog
                        .find_rewayat(rewayat_id)
                        .map(|(_, rw)| rw.raw_name.clone());
                    (true, found)
                }
                None => (self.hydrated.load(Ordering::Acquire), None),
            }
        };

        let (resolved, snapshot_json) = {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let before = svc.rewayah_memory().get(rewayat_id);
            let resolved =
                svc.resolve_reciter_rewayah(rewayat_id, catalog_name.as_deref(), catalog_loaded);
            let after = svc.rewayah_memory().get(rewayat_id);
            let json = if before != after {
                serde_json::to_string(&svc.rewayah_memory().to_string_map()).ok()
            } else {
                None
            };
            (resolved, json)
        };
        if let Some(json) = snapshot_json {
            let _ =
                self.user_db
                    .set_preference(REWAYAH_MEMORY_STORAGE_ID, &json, current_unix_ms());
        }
        Ok(resolved)
    }

    /// Lazily opens and caches a read-only [`LocalTimestampCacheDb`] handle for RN's
    /// `Documents/SQLite/timestamps_v5.db` (Rule 9: ZERO engine locks held during SQLite open).
    pub(super) fn ensure_rn_timestamps_cache(&self) {
        if read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            .ok()
            .is_some_and(|g| g.is_some())
        {
            return;
        }
        let Some(rn_path) = read_lock(&self.rn_sqlite_dir, "rn_sqlite_dir")
            .ok()
            .and_then(|g| g.as_ref().map(|d| d.join(TIMESTAMPS_CACHE_DB_FILENAME)))
        else {
            return;
        };
        if !rn_path.is_file() {
            return;
        }
        let Ok(opened) = LocalTimestampCacheDb::open_read_only(&rn_path) else {
            return;
        };
        if let Ok(mut guard) = write_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && guard.is_none()
        {
            *guard = Some(opened);
            self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        }
    }

    /// Resolves a catalog `rewayat_id` (e.g. `"101"`, `"14"`) to its raw rewayat name via
    /// `ReciterCatalog` or persisted `timing-set-rewayah` memory. Drops all locks before returning.
    pub(super) fn lookup_catalog_rewayat_name(&self, rewayat_id: &str) -> Option<String> {
        let _ = self.ensure_reciters();
        if let Ok(guard) = read_lock(&self.reciters, "reciters")
            && let Some(catalog) = guard.as_ref()
            && let Some((_, rw)) = catalog.find_rewayat(rewayat_id)
        {
            return Some(rw.raw_name.clone());
        }
        lock_state(&self.timing_numbering, "timing_numbering")
            .ok()
            .and_then(|svc| {
                svc.rewayah_memory()
                    .get(rewayat_id)
                    .map(|rw| rw.as_slug().to_owned())
            })
    }

    /// Resolves catalog rewayat names for any tracks carrying opaque/numeric `rewayah_id`s
    /// BEFORE locking `audio` (Rule 7).
    pub(super) fn resolve_catalog_rewayat_names_for_tracks(
        &self,
        tracks: &[AudioTrack],
    ) -> Vec<(String, String)> {
        let mut needed: Vec<String> = Vec::new();
        for track in tracks {
            if let Some(ref id) = track.rewayah_id
                && !id.trim().is_empty()
                && CanonicalRewayah::resolve_from_name(id).is_none()
                && !needed.iter().any(|existing| existing == id)
            {
                needed.push(id.clone());
            }
        }
        if needed.is_empty() {
            return Vec::new();
        }
        let mut resolved = Vec::with_capacity(needed.len());
        for id in needed {
            if let Some(name) = self.lookup_catalog_rewayat_name(&id) {
                resolved.push((id, name));
            }
        }
        resolved
    }

    /// Composite epoch invalidated whenever `self.reciters` loads/merges OR `self.hydrated` flips.
    fn current_reciters_epoch(&self) -> u64 {
        (self.reciters_epoch.load(Ordering::Acquire) << 1)
            | u64::from(self.hydrated.load(Ordering::Acquire))
    }

    /// Snapshots the catalog surah allow-list for `rewayat_id` (when known and partial) BEFORE
    /// locking `audio` or `timing_numbering` (Rule 7).
    ///
    /// Priority matches `TimestampFetchService.ts:131-137`:
    /// 1. `timestamps_surah_list` when non-empty
    /// 2. `surah_list` when non-empty
    /// 3. `None` when absent from catalog or empty (defaults to all 114 surahs)
    pub(super) fn snapshot_catalog_available_surahs(&self, rewayat_id: &str) -> Option<Vec<u16>> {
        let _ = self.ensure_reciters();
        let guard = read_lock(&self.reciters, "reciters").ok()?;
        let catalog = guard.as_ref()?;
        let (_, stream) = catalog.find_rewayat(rewayat_id)?;
        if !stream.timestamps_surah_list.is_empty() {
            let mut list = stream.timestamps_surah_list.clone();
            list.sort_unstable();
            list.dedup();
            return Some(list);
        }
        if !stream.surah_list.is_empty() {
            let mut list = stream.surah_list.clone();
            list.sort_unstable();
            list.dedup();
            return Some(list);
        }
        None
    }

    pub(super) fn catalog_allows_surah(catalog_surahs: Option<&[u16]>, surah: u16) -> bool {
        match catalog_surahs {
            Some(list) if !list.is_empty() => list.binary_search(&surah).is_ok(),
            _ => true,
        }
    }

    /// Resolves `Arc<TimingNumbering>` for Main/Queue Repeat Studio from caller-supplied raw timings
    /// or local `timestamps_v5.db` / bundled `timestamps.db` BEFORE locking `audio` (Rule 7).
    pub(super) fn resolve_numbering_for_repeat_studio(
        &self,
        surah: u16,
        rewayat_id: Option<&str>,
        reciter_rewayah_name: Option<&str>,
        raw_timings: &[FfiRawAyahTiming],
    ) -> Result<Option<Arc<TimingNumbering>>, BayaanError> {
        if !raw_timings.is_empty() {
            let raw: Vec<RawAyahTimestamp> = raw_timings
                .iter()
                .copied()
                .map(|t| {
                    let mut r: RawAyahTimestamp = t.into();
                    if r.surah_number == 0 {
                        r.surah_number = surah;
                    }
                    r
                })
                .collect();
            let reciter_rw = if let Some(rid) = rewayat_id.filter(|s| !s.trim().is_empty()) {
                self.resolve_reciter_rewayah_for_id(rid, reciter_rewayah_name)?
            } else {
                reciter_rewayah_name.and_then(CanonicalRewayah::resolve_from_name)
            };
            let catalog_surahs = rewayat_id
                .filter(|s| !s.trim().is_empty())
                .and_then(|rid| self.snapshot_catalog_available_surahs(rid));
            let now_ms = current_unix_ms().max(0) as u64;
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let numbering = if let Some(rid) = rewayat_id.filter(|s| !s.trim().is_empty()) {
                self.resolve_numbering_without_poisoning_cooldown(
                    &mut svc,
                    rid,
                    surah,
                    &raw,
                    reciter_rw,
                    catalog_surahs.as_deref(),
                    now_ms,
                )
            } else {
                let decision = decide_surah_numbering(
                    SurahNumberingInput {
                        reciter_rewayah: reciter_rw,
                        surah,
                        entries: &raw,
                        set_class: None,
                    },
                    svc.verse_map(),
                );
                TimingNumbering::create(
                    surah,
                    decision.mode,
                    reciter_rw,
                    decision.reason,
                    &raw,
                    svc.verse_map(),
                )
            };
            return Ok(Some(Arc::new(numbering)));
        }

        if let Some(rid) = rewayat_id.filter(|s| !s.trim().is_empty())
            && let Some((numbering, _)) =
                self.get_or_build_cached_local_numbering(rid, surah, reciter_rewayah_name)?
        {
            return Ok(Some(numbering));
        }
        Ok(None)
    }

    /// Resolves per-surah [`TimingNumbering`] using local sample surahs WITHOUT stamping
    /// the 5-minute retry cooldown when fewer than 3 sample surahs exist locally (`MAJOR-1`),
    /// consulting `catalog_surahs` for partial reciters (`MAJOR-4`).
    #[allow(clippy::too_many_arguments)]
    pub(super) fn resolve_numbering_without_poisoning_cooldown(
        &self,
        svc: &mut TimingNumberingService,
        rewayat_id: &str,
        surah: u16,
        raw: &[RawAyahTimestamp],
        reciter_rw: Option<CanonicalRewayah>,
        catalog_surahs: Option<&[u16]>,
        now_ms: u64,
    ) -> TimingNumbering {
        if let Some(sync) = svc.resolve_sync(rewayat_id, surah, raw, reciter_rw, now_ms) {
            return sync;
        }
        let voted = reciter_rw.and_then(|rw| {
            svc.try_local_set_class_with_loader(
                rewayat_id,
                rw,
                |s| {
                    Self::catalog_allows_surah(catalog_surahs, s)
                        && self.has_local_surah_timings(rewayat_id, s)
                },
                |id, s| self.lookup_local_raw_timings(id, s),
                now_ms,
            )
        });
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: reciter_rw,
                surah,
                entries: raw,
                set_class: voted,
            },
            svc.verse_map(),
        );
        TimingNumbering::create(
            surah,
            decision.mode,
            reciter_rw,
            decision.reason,
            raw,
            svc.verse_map(),
        )
    }

    /// Returns the cached [`Arc<TimingNumbering>`] for `(rewayat_id, surah)` from local SQLite
    /// with ZERO SQLite reads, ZERO `reciters` catalog lock/scans, and a SINGLE `timing_numbering`
    /// mutex acquisition on 20 Hz steady-state ticks (`BLOCKER-4`, `MINOR-5`).
    pub(super) fn get_or_build_cached_local_numbering(
        &self,
        rewayat_id: &str,
        surah: u16,
        reciter_rewayah_name: Option<&str>,
    ) -> Result<Option<(Arc<TimingNumbering>, bool)>, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let data_version = self.timestamps_cache_epoch.load(Ordering::Acquire);
        let catalog_epoch = self.current_reciters_epoch();
        let explicit_name = reciter_rewayah_name.filter(|s| !s.trim().is_empty());

        // 20 Hz single-lock hot path: ZERO `reciters` / `timestamps` / `rn_timestamps_cache` locks!
        let cached_rw_for_cold: Option<Option<CanonicalRewayah>> = {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let fast_rw = match explicit_name {
                Some(name) => {
                    let parsed = CanonicalRewayah::resolve_from_name(name);
                    if svc.rewayah_memory().get(rewayat_id) == parsed {
                        Some(parsed)
                    } else {
                        None
                    }
                }
                None => svc.get_cached_resolved_rewayah(rewayat_id, catalog_epoch),
            };
            if let Some(reciter_rw) = fast_rw {
                let set_class =
                    reciter_rw.and_then(|rw| svc.known_set_class(rewayat_id, rw, now_ms));
                let key = SurahNumberingCacheKey {
                    rewayat_id: rewayat_id.to_owned(),
                    surah,
                    reciter_rewayah: reciter_rw,
                    set_class,
                    data_version,
                };
                if let Some(hit) = svc.get_cached_numbering(&key) {
                    let needs_vote = hit.mode() == TimingNumberingMode::Disabled
                        && set_class.is_none()
                        && reciter_rw.is_some();
                    return Ok(Some((hit, needs_vote)));
                }
                Some(reciter_rw)
            } else {
                None
            }
        };

        // Cold path (first tick for this surah or after catalog/timestamps epoch bump):
        // Rule 7: all lazy DB opens and `reciters` snapshots run with ZERO `timing_numbering` lock held.
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let reciter_rw = match (explicit_name, cached_rw_for_cold) {
            (None, Some(rw)) => rw,
            _ => self.resolve_reciter_rewayah_for_id(rewayat_id, explicit_name)?,
        };
        let post_catalog_epoch = self.current_reciters_epoch();
        let post_data_version = self.timestamps_cache_epoch.load(Ordering::Acquire);
        let catalog_surahs = self.snapshot_catalog_available_surahs(rewayat_id);

        let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        if explicit_name.is_none() {
            svc.cache_resolved_rewayah(rewayat_id, post_catalog_epoch, reciter_rw);
        }
        let set_class = reciter_rw.and_then(|rw| svc.known_set_class(rewayat_id, rw, now_ms));
        let key = SurahNumberingCacheKey {
            rewayat_id: rewayat_id.to_owned(),
            surah,
            reciter_rewayah: reciter_rw,
            set_class,
            data_version: post_data_version,
        };
        if let Some(hit) = svc.get_cached_numbering(&key) {
            let needs_vote = hit.mode() == TimingNumberingMode::Disabled
                && set_class.is_none()
                && reciter_rw.is_some();
            return Ok(Some((hit, needs_vote)));
        }

        let Some(raw) = self.lookup_local_raw_timings(rewayat_id, surah) else {
            return Ok(None);
        };
        let initial = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: reciter_rw,
                surah,
                entries: &raw,
                set_class: None,
            },
            svc.verse_map(),
        );
        let numbering = self.resolve_numbering_without_poisoning_cooldown(
            &mut svc,
            rewayat_id,
            surah,
            &raw,
            reciter_rw,
            catalog_surahs.as_deref(),
            now_ms,
        );
        let effective_set_class =
            reciter_rw.and_then(|rw| svc.known_set_class(rewayat_id, rw, now_ms));
        let arc = Arc::new(numbering);
        svc.cache_numbering(
            SurahNumberingCacheKey {
                rewayat_id: rewayat_id.to_owned(),
                surah,
                reciter_rewayah: reciter_rw,
                set_class: effective_set_class,
                data_version: post_data_version,
            },
            Arc::clone(&arc),
        );
        Ok(Some((arc, initial.needs_set_class)))
    }

    /// Inspects a Mushaf transition for `FetchTimingVoteSamples`:
    /// - If >= 3 discriminating sample surahs are already cached locally (or a verdict is known),
    ///   completes the vote immediately without touching the network or poisoning the cooldown.
    /// - Otherwise filters `FetchTimingVoteSamples` to ONLY the missing sample surahs not yet
    ///   cached locally so Swift fetches only what is absent from CDN (`MAJOR-1`).
    pub(super) fn finalize_mushaf_timing_vote_if_local(
        &self,
        mut transition: UnifiedAudioTransition,
    ) -> Result<UnifiedAudioTransition, BayaanError> {
        let vote_rewayat_id = transition.effects.iter().find_map(|e| match e {
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimingVoteSamples {
                rewayat_id,
                ..
            }) => Some(rewayat_id.clone()),
            _ => None,
        });
        let Some(rewayat_id) = vote_rewayat_id else {
            return Ok(transition);
        };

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
        let local_verdict = match reciter_rw {
            Some(CanonicalRewayah::Hafs) => Some(TimingSetClass::Hafs),
            Some(rw) => {
                let now_ms = current_unix_ms().max(0) as u64;
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                svc.try_local_set_class_with_loader(
                    &rewayat_id,
                    rw,
                    |s| {
                        Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
                            && self.has_local_surah_timings(&rewayat_id, s)
                    },
                    |id, s| self.lookup_local_raw_timings(id, s),
                    now_ms,
                )
            }
            None => Some(TimingSetClass::Unknown),
        };

        if let Some(verdict) = local_verdict {
            let mut completed = {
                let mut audio = lock_state(&self.audio, "audio")?;
                audio.mushaf_complete_timing_vote(&rewayat_id, verdict)
            };
            // Preserve any handover/pause/session effects from the triggering transition while
            // replacing `FetchTimingVoteSamples` with the activated surah's effects.
            let mut merged_effects: Vec<UnifiedAudioEffect> = transition
                .effects
                .into_iter()
                .filter(|e| {
                    !matches!(
                        e,
                        UnifiedAudioEffect::MushafPlayer(
                            MushafPlayerEffect::FetchTimingVoteSamples { .. }
                        )
                    )
                })
                .collect();
            merged_effects.extend(completed.effects);
            completed.effects = merged_effects;
            let mut merged_notices = transition.notices;
            merged_notices.extend(completed.notices);
            completed.notices = merged_notices;
            return Ok(completed);
        }

        // Cold cache (< 3 local discriminating surahs): strip already-cached sample surahs
        // so Swift fetches ONLY the missing discriminating surahs from CDN. If every sample
        // surah is already local yet the vote was genuinely inconclusive (e.g. tied/corrupt),
        // finalize immediately with `Unknown` rather than emitting an empty CDN fetch list.
        let mut any_missing_samples = false;
        for effect in &mut transition.effects {
            if let UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimingVoteSamples {
                rewayat_id: rid,
                surahs,
                cdn_urls,
            }) = effect
            {
                let mut filtered_surahs = Vec::with_capacity(surahs.len());
                let mut filtered_urls = Vec::with_capacity(cdn_urls.len());
                for (s, url) in surahs.iter().copied().zip(cdn_urls.iter().cloned()) {
                    if !self.has_local_surah_timings(rid, s) {
                        filtered_surahs.push(s);
                        filtered_urls.push(url);
                    }
                }
                if !filtered_surahs.is_empty() {
                    any_missing_samples = true;
                }
                *surahs = filtered_surahs;
                *cdn_urls = filtered_urls;
            }
        }
        if !any_missing_samples {
            if let Some(rw) = reciter_rw
                && rw != CanonicalRewayah::Hafs
            {
                let now_ms = current_unix_ms().max(0) as u64;
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                let _ = svc.get_set_class_with_loader(
                    &rewayat_id,
                    rw,
                    |s| {
                        Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
                            && self.has_local_surah_timings(&rewayat_id, s)
                    },
                    |id, s| self.lookup_local_raw_timings(id, s),
                    now_ms,
                );
            }
            let mut completed = {
                let mut audio = lock_state(&self.audio, "audio")?;
                audio.mushaf_complete_timing_vote(&rewayat_id, TimingSetClass::Unknown)
            };
            let mut merged_effects: Vec<UnifiedAudioEffect> = transition
                .effects
                .into_iter()
                .filter(|e| {
                    !matches!(
                        e,
                        UnifiedAudioEffect::MushafPlayer(
                            MushafPlayerEffect::FetchTimingVoteSamples { .. }
                        )
                    )
                })
                .collect();
            merged_effects.extend(completed.effects);
            completed.effects = merged_effects;
            let mut merged_notices = transition.notices;
            merged_notices.extend(completed.notices);
            completed.notices = merged_notices;
            return Ok(completed);
        }
        Ok(transition)
    }

    /// Returns `true` if `(rewayat_id, surah)` exists offline in native `timestamps_v5.db`,
    /// pooled RN `timestamps_v5.db` (enforcing `cached_surahs` atomic guard), or bundled `timestamps.db`.
    pub(super) fn has_local_surah_timings(&self, rewayat_id: &str, surah: u16) -> bool {
        if let Ok(cache_guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = cache_guard.as_ref()
            && db.is_surah_cached(rewayat_id, surah).unwrap_or(false)
        {
            return true;
        }
        if let Ok(rn_guard) = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && let Some(db) = rn_guard.as_ref()
            && db.is_surah_cached(rewayat_id, surah).unwrap_or(false)
        {
            return true;
        }
        if let Ok(ts_guard) = read_lock(&self.timestamps, "timestamps")
            && let Some(db) = ts_guard.as_ref()
            && db.has_surah(rewayat_id, surah).unwrap_or(false)
        {
            return true;
        }
        false
    }

    /// Looks up raw offline ayah timings for `(rewayat_id, surah)` preserving `ayah == 0`
    /// pre-roll entries and non-Hafs rewayah counts (e.g. Bazzi `112:5`), strictly enforcing
    /// the atomic `cached_surahs` guard and preferring fresh (`data_version >= 2`) sources over
    /// stale offline fallback rows (`MAJOR-2`):
    /// 1. Native writable `timestamps_v5.db` (`LocalTimestampCacheDb`)
    /// 2. Pooled read-only RN `Documents/SQLite/timestamps_v5.db` (`LocalTimestampCacheDb`)
    /// 3. Bundled `TimestampsDb` (`timestamps.db`, O(log n) LRU-cached `raw_surah_timings`)
    pub(super) fn lookup_local_raw_timings(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> Option<Vec<RawAyahTimestamp>> {
        let mut stale_fallback: Option<Vec<RawAyahTimestamp>> = None;

        if let Ok(cache_guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = cache_guard.as_ref()
            && let Ok(Some(cached)) = db.get_surah_timings(rewayat_id, surah)
            && !cached.timings.is_empty()
        {
            let converted: Vec<RawAyahTimestamp> = cached
                .timings
                .into_iter()
                .map(|t| RawAyahTimestamp {
                    surah_number: t.surah,
                    ayah_number: t.ayah,
                    timestamp_from_ms: t.timestamp_from_ms,
                    timestamp_to_ms: t.timestamp_to_ms,
                    duration_ms: t.duration_ms,
                })
                .collect();
            if cached.is_fresh {
                return Some(converted);
            }
            stale_fallback = Some(converted);
        }

        if let Ok(rn_guard) = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && let Some(db) = rn_guard.as_ref()
            && let Ok(Some(cached)) = db.get_surah_timings(rewayat_id, surah)
            && !cached.timings.is_empty()
        {
            let converted: Vec<RawAyahTimestamp> = cached
                .timings
                .into_iter()
                .map(|t| RawAyahTimestamp {
                    surah_number: t.surah,
                    ayah_number: t.ayah,
                    timestamp_from_ms: t.timestamp_from_ms,
                    timestamp_to_ms: t.timestamp_to_ms,
                    duration_ms: t.duration_ms,
                })
                .collect();
            if cached.is_fresh {
                return Some(converted);
            }
            if stale_fallback.is_none() {
                stale_fallback = Some(converted);
            }
        }

        if let Ok(ts_guard) = read_lock(&self.timestamps, "timestamps")
            && let Some(db) = ts_guard.as_ref()
            && let Ok(rows) = db.raw_surah_timings(rewayat_id, surah)
            && !rows.is_empty()
        {
            return Some(
                rows.into_iter()
                    .map(|t| RawAyahTimestamp {
                        surah_number: t.surah,
                        ayah_number: t.ayah,
                        timestamp_from_ms: t.timestamp_from_ms,
                        timestamp_to_ms: t.timestamp_to_ms,
                        duration_ms: t.duration_ms,
                    })
                    .collect(),
            );
        }

        stale_fallback
    }

    /// Looks up local ayah timings for `(rewayat_id, surah)` across `timestamps_v5.db`
    /// and bundled `timestamps.db` BEFORE any CDN fallback.
    pub(super) fn lookup_local_mushaf_timings(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> Option<Vec<MushafAyahTiming>> {
        self.lookup_local_raw_timings(rewayat_id, surah)
            .map(|rows| {
                rows.into_iter()
                    .map(|r| MushafAyahTiming {
                        ayah: r.ayah_number,
                        start_ms: r.timestamp_from_ms,
                        end_ms: r.timestamp_to_ms,
                    })
                    .collect()
            })
    }
}
