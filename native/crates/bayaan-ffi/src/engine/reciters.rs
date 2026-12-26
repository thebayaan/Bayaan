//! Reciter catalogue, remote sync and system playlists.

use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::Ordering;

use bayaan_audio::build_hafs_word_audio_url;
use bayaan_content::{
    CatalogReciter, CatalogRewayahStream, RECITER_MERGES, ReciterCatalog, ReciterFilter,
    SYSTEM_PLAYLISTS, build_reciters_api_page_url,
    build_surah_audio_url as content_build_surah_audio_url, canonical_reciter_id,
    catalog_api_sync_plan, catalog_has_newer_version, catalog_poll_plan,
    parse_backend_killswitch_http_response, parse_catalog_version_poll_decision,
    parse_reciters_api_next_page, timestamps_cdn_url, wbw_word_audio_url,
};
use bayaan_db::CATALOG_LAST_SEEN_VERSION_KEY;
use bayaan_models::{BayaanError, RecitationStyle, VerseKey};

use crate::assets::{
    has_saved_reciters, join_reciters_api_pages, load_bundled_fallback_reciters_from_paths,
    reciters_cache_path, reciters_from_api_list, save_reciters_cache,
};
use crate::content_types::{
    FfiCatalogApiSyncPlan, FfiCatalogKillswitchResult, FfiCatalogPollPlan, FfiCatalogReciter,
    FfiCatalogVersionPollDecision, FfiReciterCollectionKind, FfiSystemPlaylistSpec,
};
use crate::types::{FfiEngineEvent, FfiUserDataDomain};

use super::{BayaanEngine, read_lock, write_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Loads or hot-merges a reciters JSON payload (`[...]`, `{"data": [...]}`) into memory.
    ///
    /// This only adds and updates reciters, for this session. A finished catalogue sync goes
    /// through [`Self::replace_reciters_from_api_pages`].
    pub fn load_reciters_json(&self, json: String) -> Result<u32, BayaanError> {
        // Merged into nothing, a short or empty payload would stand in for the whole catalogue.
        self.ensure_reciters()?;
        self.update_reciters(|live| match live {
            Some(live) => {
                let mut catalog = live.clone();
                let _ = catalog.merge_api_json(&json)?;
                Ok(catalog)
            }
            None => ReciterCatalog::from_json_str(&json, None),
        })
    }

    /// Replaces the catalogue with the list that a finished `/v1/reciters` sync returned, or with
    /// a versioned catalogue file, and saves it for the next launch (`services/dataService.ts`
    /// `runRefresh`). Returns the number of reciters.
    ///
    /// A reciter or rewayah that is missing from `pages` is gone afterwards, so pass every page,
    /// in order, once all of them have arrived. Fails, and changes nothing, when a page does not
    /// parse, the list is empty or it cannot be saved. Commit the catalogue version
    /// ([`Self::catalog_check_version`]) only after this succeeds.
    pub fn replace_reciters_from_api_pages(&self, pages: Vec<String>) -> Result<u32, BayaanError> {
        let list = join_reciters_api_pages(&pages)?;
        let paths = self.snapshot_asset_paths()?.unwrap_or_default();
        let catalog = reciters_from_api_list(&list, &paths)?;
        if catalog.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "the reciters sync returned no reciters".to_owned(),
            });
        }
        let cache = reciters_cache_path(self.content_db_dir.as_deref());
        if let Some(ref path) = cache {
            save_reciters_cache(path, &list)?;
        }
        self.set_reciters_cache(cache)?;
        self.update_reciters(|_| Ok(catalog))
    }

    /// Searches and filters the reciters catalog.
    pub fn search_reciters(
        &self,
        query: Option<String>,
        rewayah_filter: Option<String>,
        style_filter: Option<RecitationStyle>,
        favorites_only: bool,
    ) -> Result<Vec<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let fav_ids: HashSet<String> = if favorites_only {
            self.user_db
                .list_favorite_reciters()?
                .into_iter()
                .map(|f| f.reciter_id)
                .collect()
        } else {
            HashSet::new()
        };
        let filter = ReciterFilter {
            query,
            rewayah_slug: rewayah_filter,
            style: style_filter,
            favorites_only,
            ..ReciterFilter::default()
        };
        Ok(catalog
            .search_and_filter(&filter, &fav_ids)
            .into_iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Looks up a single reciter by ID (falling back to canonical merged reciter ID).
    pub fn get_reciter(&self, id: String) -> Result<Option<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let found = catalog
            .get(&id)
            .or_else(|| catalog.get(canonical_reciter_id(&id)));
        Ok(found.cloned().map(Into::into))
    }

    /// Looks up a single reciter by URL slug (transparently resolving merged legacy slugs such as
    /// `"yaser-salamah"` -> `"yasser-salamah"` via `ReciterCatalog::get_by_slug`).
    pub fn get_reciter_by_slug(
        &self,
        slug: String,
    ) -> Result<Option<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog.get_by_slug(&slug).cloned().map(Into::into))
    }

    /// Returns reciters belonging to one of Bayaan's 7 curated editorial collections.
    pub fn get_reciter_collections(
        &self,
        kind: FfiReciterCollectionKind,
        limit: Option<u32>,
    ) -> Result<Vec<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog
            .collection(kind.into(), limit.map(|l| l as usize))
            .into_iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Builds the authoritative MP3 streaming URL (with Cloudflare R2 `?v=` cache-buster).
    ///
    /// Without a `rewayah_id`, plays the reciter's first rewayah that has the surah
    /// (`utils/rewayatForSurah.ts`), the same one [`Self::download_plan_surah`] saves.
    pub fn build_surah_audio_url(
        &self,
        reciter_id: String,
        rewayah_id: Option<String>,
        surah: u16,
    ) -> Result<String, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let found = match catalog.get(&reciter_id) {
            Some(reciter) => stream_for_surah(reciter, rewayah_id.as_deref(), surah),
            None => Err(BayaanError::NotFound {
                entity: "reciter".to_owned(),
                key: reciter_id,
            }),
        };
        match (found, rewayah_id) {
            (Ok(stream), _) => stream.audio_url(surah),
            // The rewayah can belong to another reciter by now.
            (Err(_), Some(rid)) => catalog.surah_audio_url_for_rewayat(&rid, surah),
            (Err(err), None) => Err(err),
        }
    }

    /// Builds a direct MP3 streaming URL from an explicit `server_url`, `rewayat_id`, and `surah`.
    pub fn build_surah_audio_url_from_server(
        &self,
        server_url: String,
        rewayat_id: String,
        surah: u16,
    ) -> Result<String, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        Ok(content_build_surah_audio_url(
            &server_url,
            &rewayat_id,
            surah,
        ))
    }

    /// Builds the QuranCDN Word-by-Word audio URL (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`).
    pub fn build_wbw_audio_url(
        &self,
        surah: u16,
        ayah: u16,
        word_pos: u16,
    ) -> Result<String, BayaanError> {
        wbw_word_audio_url(VerseKey::new(surah, ayah)?, word_pos)
    }

    /// Builds the canonical 1-based word-only Hafs WBW pronunciation URL matching
    /// `origin/develop` `services/wbw/wordAudio.ts:6-31` (explicitly NOT reading the DB
    /// total-token `audio_url` column).
    pub fn build_wbw_word_audio_url(
        &self,
        surah: u16,
        ayah: u16,
        position: u16,
    ) -> Result<String, BayaanError> {
        build_hafs_word_audio_url(VerseKey::new(surah, ayah)?, position)
    }

    /// Builds the Follow-Along Timestamps CDN URL (`https://cdn.thebayaan.com/timestamps/{rewayah_id}/{surah:03}.json?v=2`).
    pub fn build_timestamps_cdn_url(
        &self,
        rewayah_id: String,
        surah: u16,
    ) -> Result<String, BayaanError> {
        timestamps_cdn_url(&rewayah_id, surah, None)
    }

    /// Lists all 12 curated Bayaan system playlists.
    pub fn list_system_playlists(&self) -> Vec<FfiSystemPlaylistSpec> {
        SYSTEM_PLAYLISTS.iter().map(Into::into).collect()
    }

    /// Compares `remote_version` against persisted `bayaan:lastSeenCatalogVersion`; returns `true`
    /// and updates the watermark (emitting [`FfiEngineEvent::CatalogUpdated`]) when newer.
    pub fn catalog_check_version(&self, remote_version: String) -> Result<bool, BayaanError> {
        let last_seen = self.user_db.get_user_meta(CATALOG_LAST_SEEN_VERSION_KEY)?;
        if catalog_has_newer_version(last_seen.as_deref(), &remote_version) {
            let trimmed = remote_version.trim().to_owned();
            self.user_db
                .set_user_meta(CATALOG_LAST_SEEN_VERSION_KEY, &trimmed)?;
            self.emit_event(FfiEngineEvent::CatalogUpdated {
                catalog_version: trimmed,
            });
            return Ok(true);
        }
        Ok(false)
    }

    /// Reads the persisted `bayaan:lastSeenCatalogVersion` watermark from `UserDb`.
    pub fn catalog_last_seen_version(&self) -> Result<Option<String>, BayaanError> {
        self.user_db.get_user_meta(CATALOG_LAST_SEEN_VERSION_KEY)
    }

    /// Plans an optional `catalogVersionPoll` fetch (`services/catalogVersionPoll.ts`).
    /// Unconfigured endpoints return `should_poll = false` (strict no-op).
    pub fn catalog_plan_version_poll(
        &self,
        endpoint_url: Option<String>,
        last_polled_at_ms: Option<i64>,
        now_ms: i64,
    ) -> FfiCatalogPollPlan {
        catalog_poll_plan(endpoint_url.as_deref(), last_polled_at_ms, now_ms).into()
    }

    /// Evaluates an HTTP response from `catalogVersionEndpoint` against persisted
    /// `bayaan:lastSeenCatalogVersion` (fail-open on non-2xx / malformed payloads).
    ///
    /// The stored version counts only while a saved catalogue is on disk. Without one the next
    /// launch starts from the bundled list, so the same version has to be downloaded again.
    pub fn catalog_evaluate_version_poll_response(
        &self,
        http_status: u16,
        body: String,
    ) -> Result<FfiCatalogVersionPollDecision, BayaanError> {
        let last_seen = self.trusted_catalog_version()?;
        Ok(parse_catalog_version_poll_decision(last_seen.as_deref(), http_status, &body).into())
    }

    /// Restores the in-memory reciters catalog strictly from the bundled `reciters-fallback.json`
    /// (bypassing `reciters_cache.json` and any previously merged API records), preserving
    /// `timestamps.db` capability badges (`F-CT-01` remote killswitch fallback).
    pub fn catalog_restore_bundled_fallback_reciters(&self) -> Result<u32, BayaanError> {
        let paths = read_lock(&self.asset_paths, "asset_paths")?.clone();
        let Some(paths) = paths else {
            return Err(BayaanError::DatabaseNotOpen {
                name: "reciters-fallback.json".to_owned(),
            });
        };
        let _ = self.ensure_timestamps();
        // Lock hierarchy Rule 6: snapshot `ts_ids` and DROP `timestamps` before locking `reciters`.
        let ts_ids = self.snapshot_timestamp_rewayat_ids()?;

        let mut bundled = load_bundled_fallback_reciters_from_paths(&paths).ok_or_else(|| {
            BayaanError::DatabaseNotOpen {
                name: "reciters-fallback.json".to_owned(),
            }
        })?;
        if !ts_ids.is_empty() {
            bundled.mark_timestamp_rewayat_ids(&ts_ids);
        }
        // The saved list stays on disk for the next launch, but no asset reload may bring it back
        // while the killswitch is on.
        self.set_reciters_cache(None)?;
        let count = bundled.len().min(u32::MAX as usize) as u32;
        {
            let mut guard = write_lock(&self.reciters, "reciters")?;
            *guard = Some(bundled);
        }
        self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
        self.emit_event(FfiEngineEvent::CatalogUpdated {
            catalog_version: "bundled-fallback".to_owned(),
        });
        Ok(count)
    }

    /// Evaluates a remote killswitch HTTP response (`services/dataService.ts:31-50`).
    ///
    /// When `2xx` and `{"useBackendApi": false}`, automatically restores the bundled
    /// 224-reciter fallback (`reciters-fallback.json`) when bundled assets are configured and
    /// returns `use_backend_api = false`. All errors / non-2xx / other payloads fail open (`true`).
    pub fn catalog_evaluate_killswitch_response(
        &self,
        http_status: u16,
        body: String,
    ) -> Result<FfiCatalogKillswitchResult, BayaanError> {
        let decision = parse_backend_killswitch_http_response(http_status, &body);
        if decision.fallback_to_bundled {
            match self.catalog_restore_bundled_fallback_reciters() {
                Ok(count) => {
                    return Ok(FfiCatalogKillswitchResult {
                        use_backend_api: false,
                        fallback_applied: true,
                        active_reciter_count: count,
                    });
                }
                Err(BayaanError::DatabaseNotOpen { .. }) => {
                    let count = read_lock(&self.reciters, "reciters")?
                        .as_ref()
                        .map_or(0, |cat| cat.len().min(u32::MAX as usize) as u32);
                    return Ok(FfiCatalogKillswitchResult {
                        use_backend_api: false,
                        fallback_applied: false,
                        active_reciter_count: count,
                    });
                }
                Err(err) => return Err(err),
            }
        }
        let count = read_lock(&self.reciters, "reciters")?
            .as_ref()
            .map_or(0, |cat| cat.len().min(u32::MAX as usize) as u32);
        Ok(FfiCatalogKillswitchResult {
            use_backend_api: true,
            fallback_applied: false,
            active_reciter_count: count,
        })
    }

    /// Computes whether optional live API reciter catalog sync is configured and due right now
    /// (`services/dataService.ts:64-80, 240, 406-413`).
    pub fn catalog_plan_api_sync(
        &self,
        api_base_url: Option<String>,
        api_key: Option<String>,
        killswitch_url: Option<String>,
        last_refresh_at_ms: Option<i64>,
        is_disrupted: bool,
        now_ms: i64,
    ) -> FfiCatalogApiSyncPlan {
        catalog_api_sync_plan(
            api_base_url.as_deref(),
            api_key.as_deref(),
            killswitch_url.as_deref(),
            last_refresh_at_ms,
            is_disrupted,
            now_ms,
        )
        .into()
    }

    /// Builds `{api_base_url}/v1/reciters?page={page}&limit={limit}` (`services/dataService.ts:149`).
    pub fn catalog_build_reciters_api_page_url(
        &self,
        api_base_url: String,
        page: u32,
        limit: u32,
    ) -> Option<String> {
        build_reciters_api_page_url(&api_base_url, page, limit)
    }

    /// Extracts the next page number from a paginated `/v1/reciters` JSON envelope (`dataService.ts:165-167`).
    pub fn catalog_parse_reciters_api_next_page(
        &self,
        page_json: String,
        current_page: u32,
    ) -> Option<u32> {
        parse_reciters_api_next_page(&page_json, current_page)
    }

    /// Rewrites any merged legacy reciter IDs in `UserDb` favorites, playlists, uploads,
    /// downloads, and listening history using canonical `RECITER_MERGES`. Returns the total
    /// number of migrated rows.
    pub fn apply_reciter_merges(&self) -> Result<u32, BayaanError> {
        let mut updated = 0u32;

        // Atomic remap across favorite_reciters, favorite_surahs, playlist_items,
        // user_uploads, downloaded_surahs, and listening_history.
        for merge in RECITER_MERGES {
            let report = self.user_db.remap_reciter_id(merge.from_id, merge.to_id)?;
            let count = report
                .favorite_reciters_updated
                .saturating_add(report.favorite_surahs_updated)
                .saturating_add(report.playlist_items_updated)
                .saturating_add(report.user_uploads_updated)
                .saturating_add(report.downloaded_surahs_updated)
                .saturating_add(report.listening_history_updated);
            updated = updated.saturating_add(count.min(u32::MAX as usize) as u32);
        }

        if updated > 0 {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::FavoriteReciters,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::Downloads,
                FfiUserDataDomain::RecentlyPlayed,
            ]);
        }
        Ok(updated)
    }
}

impl BayaanEngine {
    /// Replaces the live catalogue with the one that `build` makes from it. Returns the number of
    /// reciters.
    ///
    /// The observer hears about it only when something changed. A sync that brings nothing new
    /// would otherwise reload Home, the widgets and the car lists at every return to the app.
    fn update_reciters(
        &self,
        build: impl FnOnce(Option<&ReciterCatalog>) -> Result<ReciterCatalog, BayaanError>,
    ) -> Result<u32, BayaanError> {
        // Ensure bundled `timestamps.db` is open (when available) so hot-loaded reciters receive
        // `has_timestamps` badges even if invoked before `hydrate_background` reaches Stage 4.
        let _ = self.ensure_timestamps();
        // Lock hierarchy Rule 6: snapshot `ts_ids` and DROP `timestamps` before locking `reciters`.
        let ts_ids = self.snapshot_timestamp_rewayat_ids()?;

        let (count, changed) = {
            let mut guard = write_lock(&self.reciters, "reciters")?;
            let mut catalog = build(guard.as_ref())?;
            catalog.mark_timestamp_rewayat_ids(&ts_ids);
            let count = catalog.len().min(u32::MAX as usize) as u32;
            let changed = guard
                .as_ref()
                .is_none_or(|live| live.all() != catalog.all());
            *guard = Some(catalog);
            (count, changed)
        };
        if changed {
            self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
            self.emit_event(FfiEngineEvent::CatalogUpdated {
                catalog_version: "api".to_owned(),
            });
        }
        Ok(count)
    }

    /// The stored catalogue version, or `None` when the catalogue it stands for cannot be loaded
    /// any more.
    fn trusted_catalog_version(&self) -> Result<Option<String>, BayaanError> {
        let last_seen = self.user_db.get_user_meta(CATALOG_LAST_SEEN_VERSION_KEY)?;
        // Without a user directory the version lasts no longer than the catalogue in memory.
        if last_seen.is_none() || self.content_db_dir.is_none() {
            return Ok(last_seen);
        }
        let paths = self.snapshot_asset_paths()?.unwrap_or_default();
        Ok(last_seen.filter(|_| has_saved_reciters(self.content_db_dir.as_deref(), &paths)))
    }

    /// Sets the saved list that an asset reload loads the catalogue from.
    fn set_reciters_cache(&self, path: Option<PathBuf>) -> Result<(), BayaanError> {
        if let Some(paths) = write_lock(&self.asset_paths, "asset_paths")?.as_mut() {
            paths.reciters_cache_json = path;
        }
        Ok(())
    }
}

/// Picks the stream that plays `surah`. Streaming and downloads both use this, so that a saved file
/// holds the recitation that was playing.
///
/// Without a `rewayat_id`, takes the reciter's first rewayah in catalogue order that has the surah
/// (`utils/rewayatForSurah.ts` `findRewayatForSurah`), because the very first one need not have it.
/// A given `rewayat_id` is never swapped for another one.
pub(super) fn stream_for_surah<'a>(
    reciter: &'a CatalogReciter,
    rewayat_id: Option<&str>,
    surah: u16,
) -> Result<&'a CatalogRewayahStream, BayaanError> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let wanted = rewayat_id.map(str::trim).filter(|id| !id.is_empty());
    let mut candidates = reciter
        .rewayat
        .iter()
        .filter(|rw| wanted.is_none_or(|id| rw.id == id || rw.slug == id))
        .peekable();
    if let Some(id) = wanted
        && candidates.peek().is_none()
    {
        return Err(BayaanError::NotFound {
            entity: "rewayat".to_owned(),
            key: id.to_owned(),
        });
    }
    candidates
        .find(|rw| rw.has_surah(surah))
        .ok_or_else(|| BayaanError::NotFound {
            entity: "reciter_surah".to_owned(),
            key: format!("{}:{surah}", reciter.id),
        })
}
