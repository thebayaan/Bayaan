//! Reciter catalogue, remote sync and system playlists.

use std::collections::HashSet;
use std::sync::atomic::Ordering;

use bayaan_audio::build_hafs_word_audio_url;
use bayaan_content::{
    RECITER_MERGES, ReciterCatalog, ReciterFilter, SYSTEM_PLAYLISTS, build_reciters_api_page_url,
    build_surah_audio_url as content_build_surah_audio_url, canonical_reciter_id,
    catalog_api_sync_plan, catalog_has_newer_version, catalog_poll_plan,
    parse_backend_killswitch_http_response, parse_catalog_version_poll_decision,
    parse_reciters_api_next_page, timestamps_cdn_url, wbw_word_audio_url,
};
use bayaan_db::CATALOG_LAST_SEEN_VERSION_KEY;
use bayaan_models::{BayaanError, RecitationStyle, VerseKey};

use crate::assets::load_bundled_fallback_reciters_from_paths;
use crate::content_types::{
    FfiCatalogApiSyncPlan, FfiCatalogKillswitchResult, FfiCatalogPollPlan, FfiCatalogReciter,
    FfiCatalogVersionPollDecision, FfiReciterCollectionKind, FfiSystemPlaylistSpec,
};
use crate::types::{FfiEngineEvent, FfiUserDataDomain};

use super::{BayaanEngine, read_lock, write_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Loads or hot-merges a reciters JSON payload (`[...]`, `{"data": [...]}`) into memory.
    pub fn load_reciters_json(&self, json: String) -> Result<u32, BayaanError> {
        // Ensure bundled `timestamps.db` is open (when available) so hot-loaded reciters receive
        // `has_timestamps` badges even if invoked before `hydrate_background` reaches Stage 4.
        let _ = self.ensure_timestamps();
        // Lock hierarchy Rule 6: snapshot `ts_ids` and DROP `timestamps` before locking `reciters`.
        let ts_ids = self.snapshot_timestamp_rewayat_ids()?;

        let mut guard = write_lock(&self.reciters, "reciters")?;
        if let Some(ref mut catalog) = *guard {
            let _ = catalog.merge_api_json(&json)?;
            if !ts_ids.is_empty() {
                catalog.mark_timestamp_rewayat_ids(&ts_ids);
            }
            self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
            return Ok(catalog.len().min(u32::MAX as usize) as u32);
        }

        let mut catalog = ReciterCatalog::from_json_str(&json, None)?;
        if !ts_ids.is_empty() {
            catalog.mark_timestamp_rewayat_ids(&ts_ids);
        }
        let count = catalog.len().min(u32::MAX as usize) as u32;
        *guard = Some(catalog);
        self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
        Ok(count)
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
        let canonical = canonical_reciter_id(&reciter_id);
        if let Ok(url) = catalog.surah_audio_url(&reciter_id, surah, rewayah_id.as_deref()) {
            return Ok(url);
        }
        if canonical != reciter_id
            && let Ok(url) = catalog.surah_audio_url(canonical, surah, rewayah_id.as_deref())
        {
            return Ok(url);
        }
        if let Some(ref rid) = rewayah_id {
            return catalog.surah_audio_url_for_rewayat(rid, surah);
        }
        Err(BayaanError::NotFound {
            entity: "reciter".to_owned(),
            key: reciter_id,
        })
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
    pub fn catalog_evaluate_version_poll_response(
        &self,
        http_status: u16,
        body: String,
    ) -> Result<FfiCatalogVersionPollDecision, BayaanError> {
        let last_seen = self.user_db.get_user_meta(CATALOG_LAST_SEEN_VERSION_KEY)?;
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

        // 1. Atomic remap across favorite_reciters, favorite_surahs, playlist_items,
        //    user_uploads, and downloaded_surahs.
        for merge in RECITER_MERGES {
            let report = self.user_db.remap_reciter_id(merge.from_id, merge.to_id)?;
            let count = report
                .favorite_reciters_updated
                .saturating_add(report.favorite_surahs_updated)
                .saturating_add(report.playlist_items_updated)
                .saturating_add(report.user_uploads_updated)
                .saturating_add(report.downloaded_surahs_updated);
            updated = updated.saturating_add(count.min(u32::MAX as usize) as u32);
        }

        // 2. Listening history
        let history = self.user_db.list_listening_history(500)?;
        for mut entry in history {
            let target = canonical_reciter_id(&entry.reciter_id);
            if target != entry.reciter_id {
                let old_id = entry.id.clone();
                let _ = self.user_db.remove_listening_history_entry(&old_id)?;
                entry.reciter_id = target.to_owned();
                entry.id = format!(
                    "hist:{}:{}:{}",
                    entry.reciter_id,
                    entry.rewayat_id.as_deref().unwrap_or(""),
                    entry.surah_number.unwrap_or(0)
                );
                self.user_db.record_listening_history(&entry, false)?;
                updated = updated.saturating_add(1);
            }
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
