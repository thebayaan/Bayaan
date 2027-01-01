//! Stage 6: the AsyncStorage and MMKV key-value import, with its helpers and the store
//! normalizers and language and consent resolvers.

use super::*;

impl UserDb {
    // ── Stage 6: AsyncStorage (18 Zustand + 14 Raw) + MMKV v4 + RECITER_MERGES ──

    pub(super) fn run_stage_key_value_and_mmkv(
        &self,
        bundle: &RnV2MigrationBundle,
        kv: &BTreeMap<String, String>,
        skipped_sources: &BTreeMap<String, String>,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::KeyValueAndMmkv.as_str();
        let checksum = compute_kv_mmkv_stage_checksum(bundle, kv);

        // Once the whole import has finished, this stage never runs again: it would bring back
        // the favourites, downloads and history the user has removed since.
        if self.stage_already_committed(stage_name, &checksum)?
            || self.stage_committed_and_finalized(stage_name)?
        {
            return Ok(());
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let before_total = report_row_sum(report);
        record_skipped_sources(
            &tx,
            skipped_sources
                .iter()
                .map(|(source, reason)| (source.as_str(), reason.as_str())),
        )?;

        // 1. Fixed Key #1: `mushaf-settings` (v22) with legacy fallbacks `mushaf-settings-storage` / `mushaf-storage`
        //    Combine with authoritative MMKV `mushaf-session.lastReadPage` when available.
        let mmkv_session_last_page = bundle
            .mmkv_values
            .get("mushaf-session")
            .and_then(|m| m.get("lastReadPage"))
            .and_then(|v| v.as_u64().or_else(|| v.as_f64().map(|f| f.round() as u64)))
            .filter(|&p| (1..=610).contains(&p))
            .map(|p| p as u16);
        if let Some(raw) = kv
            .get("mushaf-settings")
            .or_else(|| kv.get("mushaf-settings-storage"))
            .or_else(|| kv.get("mushaf-storage"))
        {
            import_mushaf_settings_json(
                &tx,
                raw,
                mmkv_session_last_page,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        // 2. `player-recently-played-storage` (fixed [0.0..1.0] progress fraction + RECITER_MERGES)
        //    or legacy fallback `@bayaan/last_track` + `@bayaan/last_position`
        if let Some(raw) = kv.get("player-recently-played-storage") {
            import_recently_played_json(&tx, raw, bundle.migrated_at_ms, report)?;
        } else if let Some(last_track_raw) = kv.get("@bayaan/last_track") {
            let pos_raw = kv.get("@bayaan/last_position").map(String::as_str);
            import_legacy_last_track(&tx, last_track_raw, pos_raw, bundle.migrated_at_ms, report)?;
        }
        for legacy_track_key in ["@bayaan/last_track", "@bayaan/last_position"] {
            if let Some(raw) = kv.get(legacy_track_key) {
                let remapped = remap_json_string_if_valid(raw, report);
                report.preferences_imported +=
                    insert_pref_if_absent(&tx, legacy_track_key, &remapped, bundle.migrated_at_ms)?;
            }
        }

        // 3. Fixed Key #2: `player-favorite-reciters-storage` (primary) with legacy
        //    `favoriteReciters` + `favoriteRecitersTimestamps` fallback + RECITER_MERGES
        let fav_ts_raw = kv.get("favoriteRecitersTimestamps").map(String::as_str);
        if let Some(raw) = kv.get("player-favorite-reciters-storage") {
            import_favorite_reciters_any_format(
                &tx,
                raw,
                fav_ts_raw,
                bundle.migrated_at_ms,
                report,
            )?;
        } else if let Some(raw) = kv.get("favoriteReciters") {
            import_favorite_reciters_any_format(
                &tx,
                raw,
                fav_ts_raw,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        // 4. `loved-tracks-store` (+ RECITER_MERGES + upload isolation)
        if let Some(raw) = kv.get("loved-tracks-store") {
            import_loved_tracks_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }

        // 5. `downloads-store` (+ RECITER_MERGES without renaming MP3s + fileSize==0 disk recompute)
        if let Some(raw) = kv.get("downloads-store") {
            import_downloads_json(
                &tx,
                raw,
                bundle.documents_dir.as_deref(),
                bundle.migrated_at_ms,
                report,
            )?;
        }

        // 6. `tafseer-store` (v3 backfill null -> "169")
        if let Some(raw) = kv.get("tafseer-store") {
            import_tafseer_store_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }

        // 7. Khatmah (`analytics:khatmah:current` from explicit bundle, MMKV `analytics-aggregation`, or KV)
        let khatmah_raw = bundle
            .khatmah_json
            .clone()
            .or_else(|| {
                mmkv_get_string(
                    &bundle.mmkv_values,
                    "analytics-aggregation",
                    "analytics:khatmah:current",
                )
            })
            .or_else(|| kv.get("analytics:khatmah:current").cloned());
        if let Some(ref raw) = khatmah_raw {
            import_khatmah_json(&tx, raw, bundle.migrated_at_ms, report)?;
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                    params![ANALYTICS_KHATMAH_CURRENT_KEY, raw],
                )
                .map_err(map_sqlite_err)?;
        }

        // 8. Fixed Key #3: Language preference (authoritative MMKV `i18n.language_preference`,
        //    fallback `app-language`, fallback `i18n_util_prefs_json`)
        if let Some(lang_pref) = resolve_authoritative_language_preference(bundle, kv) {
            let encoded =
                serde_json::to_string(&lang_pref).unwrap_or_else(|_| "\"system\"".to_owned());
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "i18n.language_preference",
                &encoded,
                bundle.migrated_at_ms,
            )?;
        }
        if !bundle.current_system_locales.is_empty()
            && let Ok(encoded) = serde_json::to_string(&bundle.current_system_locales)
        {
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "i18n.migrated_system_locales",
                &encoded,
                bundle.migrated_at_ms,
            )?;
        }

        // 9. Fixed Key #4: `adhkar-settings` (v1, with v0->v1 migration; fallback `adhkar-settings-storage`)
        if let Some(raw) = kv
            .get("adhkar-settings")
            .or_else(|| kv.get("adhkar-settings-storage"))
        {
            let migrated_json = normalize_adhkar_settings_json(raw);
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "adhkar-settings",
                &migrated_json,
                bundle.migrated_at_ms,
            )?;
        }

        // 10. Fixed Key #5: `ambient-store` (volume only; fallback `ambient-storage`)
        if let Some(raw) = kv
            .get("ambient-store")
            .or_else(|| kv.get("ambient-storage"))
        {
            let migrated_json = normalize_ambient_store_json(raw);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "ambient-store", &migrated_json, bundle.migrated_at_ms)?;
        }

        // 11. Remaining Zustand stores (with version migrations & RECITER_MERGES)
        if let Some(raw) = kv.get("settings-storage") {
            let remapped = remap_json_string_if_valid(raw, report);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "settings-storage", &remapped, bundle.migrated_at_ms)?;
        }
        if let Some(raw) = kv.get("player-store") {
            let normalized = normalize_player_store_json(raw, report);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "player-store", &normalized, bundle.migrated_at_ms)?;
            if let Some(mode) = legacy_repeat_mode(&normalized) {
                report.preferences_imported +=
                    insert_pref_if_absent(&tx, REPEAT_MODE_PREF_KEY, mode, bundle.migrated_at_ms)?;
            }
        }
        if let Some(raw) = kv.get("mushaf-player-store") {
            let normalized = normalize_mushaf_player_store_json(raw, report);
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "mushaf-player-store",
                &normalized,
                bundle.migrated_at_ms,
            )?;
        }
        if let Some(raw) = kv.get("reciter-storage") {
            let normalized = normalize_reciter_storage_json(raw, report);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "reciter-storage", &normalized, bundle.migrated_at_ms)?;
        }
        for passthrough_zustand in [
            "theme-storage",
            "analytics-consent-store",
            "dev-settings-store",
            "play-count-storage",
            "follow-along-store",
            // The reminder choices, read by `BayaanEngine::reminder_preferences`.
            "reminders-store",
        ] {
            if let Some(raw) = kv.get(passthrough_zustand) {
                let remapped = remap_json_string_if_valid(raw, report);
                report.preferences_imported += insert_pref_if_absent(
                    &tx,
                    passthrough_zustand,
                    &remapped,
                    bundle.migrated_at_ms,
                )?;
            }
        }
        if kv.contains_key("analytics-consent-store") {
            let consent_str = if is_analytics_consent_granted(kv) {
                "true"
            } else {
                "false"
            };
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                    params![ANALYTICS_CONSENT_KEY, consent_str],
                )
                .map_err(map_sqlite_err)?;
        }

        // 12. Raw AsyncStorage keys (search history, adhkar session, catalog poll, rate/whatsnew)
        if let Some(raw) = kv.get("mushaf-search-history") {
            import_mushaf_search_history_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }
        if let Some(raw) = kv.get("recentSearches") {
            import_recent_searches_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }
        if let Some(raw) = kv.get("uploads_last_orphan_check") {
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                    params![UPLOAD_ORPHAN_CHECK_META_KEY, raw],
                )
                .map_err(map_sqlite_err)?;
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "uploads_last_orphan_check",
                raw,
                bundle.migrated_at_ms,
            )?;
        }
        for raw_pref_key in [
            "adhkar-session-v1",
            "bayaan:lastSeenCatalogVersion",
            "@Bayaan:hasRated",
            "@bayaan_last_seen_version",
            RECITER_MERGE_APPLIED_KEY,
        ] {
            if let Some(raw) = kv.get(raw_pref_key) {
                let val = if raw_pref_key == RECITER_MERGE_APPLIED_KEY {
                    raw.clone()
                } else if raw_pref_key == "adhkar-session-v1" {
                    normalize_adhkar_session_json(raw, bundle.migrated_at_ms)
                } else {
                    remap_json_string_if_valid(raw, report)
                };
                report.preferences_imported +=
                    insert_pref_if_absent(&tx, raw_pref_key, &val, bundle.migrated_at_ms)?;
                if raw_pref_key == WHATS_NEW_LAST_SEEN_VERSION_KEY {
                    let cleaned = clean_lang_token(raw);
                    if !cleaned.is_empty() {
                        let _ = tx
                            .execute(
                                "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                                params![WHATS_NEW_LAST_SEEN_VERSION_KEY, &cleaned],
                            )
                            .map_err(map_sqlite_err)?;
                    }
                } else if raw_pref_key == CATALOG_LAST_SEEN_VERSION_KEY {
                    let cleaned = clean_lang_token(raw);
                    if !cleaned.is_empty() {
                        let _ = tx
                            .execute(
                                "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                                params![CATALOG_LAST_SEEN_VERSION_KEY, &cleaned],
                            )
                            .map_err(map_sqlite_err)?;
                    }
                }
            }
        }

        // 13. All 6 migratable MMKV v4 stores (explicitly skipping `mushaf-layouts` & `mushaf-line-fits`)
        import_mmkv_stores(&tx, &bundle.mmkv_values, bundle.migrated_at_ms, report)?;

        // 14. Extra explicit preferences from caller bundle (skipping disposable caches)
        for (key, val) in &bundle.extra_preferences {
            if key.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            if SKIPPED_ASYNC_STORAGE_CACHE_KEYS.contains(&key.as_str()) {
                continue;
            }
            let changed = insert_pref_if_absent(&tx, key, val, bundle.migrated_at_ms)?;
            report.preferences_imported += changed;
        }

        let after_total = report_row_sum(report);
        let imported_rows = after_total.saturating_sub(before_total);
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }
}

// ── AsyncStorage / Zustand / RKStorage / MMKV Helpers ───────────────────────

pub(super) fn collect_legacy_kv_map(
    bundle: &RnV2MigrationBundle,
    skipped_sources: &mut BTreeMap<String, String>,
) -> BayaanResult<BTreeMap<String, String>> {
    let mut kv: BTreeMap<String, String> = BTreeMap::new();

    // 1. Read Android RKStorage (if provided)
    if let Some(ref rk_path) = bundle.android_rk_storage_db
        && rk_path.is_file()
    {
        match read_android_rk_storage(rk_path, &mut kv) {
            // Android deletes a database in this state and AsyncStorage starts empty: the RN app
            // had already lost these values. Going on without them keeps everything else.
            Err(e) if is_damaged_database(&e) => {
                skipped_sources.insert("RKStorage".to_owned(), e.to_string());
            }
            other => other?,
        }
    }

    // 2. Layer pre-decoded iOS RCTAsyncLocalStorage_V1 map (skipping disposable catalog caches)
    for (k, v) in &bundle.async_storage_kv {
        if SKIPPED_ASYNC_STORAGE_CACHE_KEYS.contains(&k.as_str()) {
            continue;
        }
        kv.insert(k.clone(), v.clone());
    }

    // 3. Layer explicit JSON bundle overrides using the AUTHORITATIVE Zustand keys!
    if let Some(ref s) = bundle.mushaf_settings_json {
        kv.insert("mushaf-settings".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.recently_played_json {
        kv.insert("player-recently-played-storage".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.favorite_reciters_json {
        kv.insert("player-favorite-reciters-storage".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.favorite_reciters_timestamps_json {
        kv.insert("favoriteRecitersTimestamps".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.loved_tracks_json {
        kv.insert("loved-tracks-store".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.downloads_json {
        kv.insert("downloads-store".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.tafseer_store_json {
        kv.insert("tafseer-store".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.khatmah_json {
        kv.insert("analytics:khatmah:current".to_owned(), s.clone());
    }

    // 4. Drop removed reciters (`utils/removedReciters.ts`) so nothing migrated brings
    //    them back. The ids found are kept under `REMOVED_IDS_KEY` for later stages.
    crate::removed_reciters::prune_removed_reciters_in_kv(&mut kv);

    Ok(kv)
}

fn read_android_rk_storage(path: &Path, out: &mut BTreeMap<String, String>) -> BayaanResult<()> {
    let entries = read_rk_storage_kv(path)?;
    for (k, v) in entries {
        if SKIPPED_ASYNC_STORAGE_CACHE_KEYS.contains(&k.as_str()) {
            continue;
        }
        out.insert(k, v);
    }
    Ok(())
}

/// Unwraps Zustand's `persist` envelope `{"state": {...}, "version": N}`, returning `(state, version)`.
pub(super) fn unwrap_zustand_state_with_version(raw: &str) -> BayaanResult<(Value, u64)> {
    let parsed: Value = serde_json::from_str(raw).map_err(|e| BayaanError::SerializationError {
        message: format!("invalid RN v2 JSON payload: {e}"),
    })?;
    let version = parsed.get("version").and_then(Value::as_u64).unwrap_or(0);
    if let Some(state) = parsed.get("state")
        && state.is_object()
    {
        return Ok((state.clone(), version));
    }
    Ok((parsed, version))
}

pub(super) fn insert_pref_if_absent(
    tx: &rusqlite::Transaction<'_>,
    key: &str,
    value_json: &str,
    updated_at_ms: i64,
) -> BayaanResult<usize> {
    tx.execute(
        "INSERT OR IGNORE INTO user_preferences (key, value_json, updated_at_ms) VALUES (?1, ?2, ?3)",
        params![key, value_json, updated_at_ms],
    )
    .map_err(map_sqlite_err)
}

/// The apps keep this many recent reads and Mushaf searches.
const HISTORY_LIMIT: usize = 10;

/// Saves the list `imported`, newest first, under `key`. A list the native app has already saved
/// there is newer: the entries whose `identity` it does not have follow it, up to its limit.
pub(super) fn insert_or_extend_list_pref(
    tx: &rusqlite::Transaction<'_>,
    key: &str,
    imported: &Value,
    updated_at_ms: i64,
    identity: impl Fn(&Value) -> Value,
) -> BayaanResult<usize> {
    let inserted = insert_pref_if_absent(tx, key, &imported.to_string(), updated_at_ms)?;
    if inserted > 0 {
        return Ok(inserted);
    }
    let saved: String = tx
        .query_row(
            "SELECT value_json FROM user_preferences WHERE key = ?1",
            [key],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)?;
    let (Ok(mut entries), Some(imported)) = (
        serde_json::from_str::<Vec<Value>>(&saved),
        imported.as_array(),
    ) else {
        return Ok(0);
    };
    let before = entries.len();
    for entry in imported {
        if entries.len() >= HISTORY_LIMIT {
            break;
        }
        let place = identity(entry);
        if !entries.iter().any(|known| identity(known) == place) {
            entries.push(entry.clone());
        }
    }
    if entries.len() == before {
        return Ok(0);
    }
    tx.execute(
        "UPDATE user_preferences SET value_json = ?2, updated_at_ms = ?3 WHERE key = ?1",
        params![key, Value::Array(entries).to_string(), updated_at_ms],
    )
    .map_err(map_sqlite_err)
}

// ── Store Normalizers & Language/Consent Resolvers ──────────────────────────

fn resolve_authoritative_language_preference(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> Option<String> {
    if let Some(ref explicit) = bundle.language_preference
        && !explicit.trim().is_empty()
    {
        return Some(clean_lang_token(explicit));
    }
    if let Some(mmkv_lang) = mmkv_get_string(&bundle.mmkv_values, "i18n", "language_preference")
        && !mmkv_lang.trim().is_empty()
    {
        return Some(clean_lang_token(&mmkv_lang));
    }
    if let Some(kv_mmkv) = kv
        .get("i18n.language_preference")
        .or_else(|| kv.get("mmkv:i18n:language_preference"))
        && !kv_mmkv.trim().is_empty()
    {
        return Some(clean_lang_token(kv_mmkv));
    }
    if let Some(legacy_lang) = kv.get("app-language")
        && !legacy_lang.trim().is_empty()
    {
        return Some(clean_lang_token(legacy_lang));
    }
    if let Some(ref i18n_json) = bundle.i18n_util_prefs_json
        && let Ok(parsed) = serde_json::from_str::<Value>(i18n_json)
        && let Some(obj) = parsed.as_object()
    {
        for k in ["language_preference", "app_language", "language", "locale"] {
            if let Some(val) = obj.get(k).and_then(Value::as_str)
                && !val.trim().is_empty()
            {
                return Some(clean_lang_token(val));
            }
        }
    }
    None
}

fn clean_lang_token(raw: &str) -> String {
    if let Ok(Value::String(s)) = serde_json::from_str::<Value>(raw) {
        s.trim().to_owned()
    } else {
        raw.trim().trim_matches('"').to_owned()
    }
}

fn is_analytics_consent_granted(kv: &BTreeMap<String, String>) -> bool {
    let Some(raw) = kv.get("analytics-consent-store") else {
        return true;
    };
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        return true;
    };
    state
        .get("analyticsEnabled")
        .and_then(Value::as_bool)
        .unwrap_or(true)
}

fn normalize_adhkar_settings_json(raw: &str) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let Some(mut obj) = state.as_object().cloned() else {
        return raw.to_owned();
    };
    if version < 1 && !obj.contains_key("readingAidsByLanguage") {
        let mut en = Map::new();
        for key in ["showTranslation", "showTransliteration"] {
            if let Some(v) = obj.remove(key) {
                en.insert(key.to_owned(), v);
            }
        }
        if !en.is_empty() {
            let mut by_lang = Map::new();
            by_lang.insert("en".to_owned(), Value::Object(en));
            obj.insert("readingAidsByLanguage".to_owned(), Value::Object(by_lang));
        }
    }
    serde_json::json!({ "state": obj, "version": 1 }).to_string()
}

fn normalize_ambient_store_json(raw: &str) -> String {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let Some(mut obj) = state.as_object().cloned() else {
        return raw.to_owned();
    };
    // RN never saves whether ambient sound was on, and always starts with it off; the sound it
    // saves is only the last one picked, even after "None". The native mixer reads a saved sound
    // as switched on, so only the volume carries over.
    obj.remove("isEnabled");
    obj.remove("selectedSound");
    obj.insert("currentSound".to_owned(), Value::Null);
    serde_json::json!({ "state": obj, "version": 0 }).to_string()
}

/// Normalizes a legacy RN `adhkar-session-v1` JSON payload (`SavedSession` from
/// `services/adhkar/playback/sessionPersistence.ts` or legacy v1 queue format) into
/// Bayaan 4.0's `AdhkarPlaybackSessionModel`-compatible JSON so `AdhkarSharedStore.swift`
/// decodes it cleanly and delegates validation/refresh to `engine.adhkarRestoreSession(...)`.
fn normalize_adhkar_session_json(raw: &str, fallback_now_ms: i64) -> String {
    let Ok(Value::Object(obj)) = serde_json::from_str::<Value>(raw) else {
        return raw.to_owned();
    };

    // Pass through payloads already matching native `AdhkarPlaybackSessionModel`.
    if obj.contains_key("status")
        && obj.contains_key("error")
        && obj.contains_key("trackToken")
        && obj.contains_key("positionSec")
        && obj.contains_key("lastActiveAtMs")
        && obj.get("items").and_then(Value::as_array).is_some()
    {
        return raw.to_owned();
    }

    let Some(list_id) = obj
        .get("listId")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
    else {
        return raw.to_owned();
    };
    let list_title = obj
        .get("listTitle")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();
    let mode = match obj
        .get("mode")
        .and_then(Value::as_str)
        .map(|s| s.trim().to_ascii_lowercase())
        .as_deref()
    {
        Some("single") => "single",
        _ => "all",
    };
    let loop_single = obj
        .get("loopSingle")
        .or_else(|| obj.get("loop"))
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let position_sec = obj
        .get("positionSec")
        .and_then(Value::as_f64)
        .filter(|v| v.is_finite() && *v >= 0.0)
        .unwrap_or(0.0);
    let duration_sec = obj
        .get("durationSec")
        .and_then(Value::as_f64)
        .filter(|v| v.is_finite() && *v >= 0.0);
    let last_active_at_ms = obj
        .get("lastActiveAtMs")
        .or_else(|| obj.get("lastActiveAt"))
        .or_else(|| obj.get("savedAt"))
        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|f| f.round() as i64)))
        .map(normalize_timestamp_ms)
        .unwrap_or(fallback_now_ms);

    let mut normalized_items: Vec<Value> = Vec::new();
    if let Some(raw_items) = obj.get("items").and_then(Value::as_array) {
        for (i, item) in raw_items.iter().enumerate() {
            let dhikr_id = item
                .as_str()
                .or_else(|| {
                    item.get("dhikrId")
                        .or_else(|| item.get("id"))
                        .and_then(Value::as_str)
                })
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let Some(did) = dhikr_id else {
                continue;
            };
            let cat_id = item.get("categoryId").and_then(Value::as_str).unwrap_or("");
            let audio_file = item.get("audioFile").and_then(Value::as_str);
            let remote_url = item.get("remoteUrl").and_then(Value::as_str);
            let playable = item
                .get("playable")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let repeat_count = item
                .get("repeatCount")
                .and_then(Value::as_u64)
                .unwrap_or(1)
                .clamp(1, u64::from(u16::MAX));
            let preview = item.get("preview").and_then(Value::as_str).unwrap_or("");
            normalized_items.push(serde_json::json!({
                "index": i as u32,
                "dhikrId": did,
                "categoryId": cat_id,
                "audioFile": audio_file,
                "remoteUrl": remote_url,
                "playable": playable,
                "repeatCount": repeat_count,
                "preview": preview,
            }));
        }
    } else if let Some(dhikr_id) = obj
        .get("dhikrId")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        normalized_items.push(serde_json::json!({
            "index": 0u32,
            "dhikrId": dhikr_id,
            "categoryId": "",
            "audioFile": Value::Null,
            "remoteUrl": Value::Null,
            "playable": true,
            "repeatCount": 1u16,
            "preview": "",
        }));
    }

    let raw_index = obj.get("index").and_then(Value::as_u64).unwrap_or(0) as usize;
    let index = if normalized_items.is_empty() {
        0u32
    } else {
        raw_index.min(normalized_items.len().saturating_sub(1)) as u32
    };

    let mut out = Map::new();
    out.insert("listId".to_owned(), Value::String(list_id.to_owned()));
    out.insert("listTitle".to_owned(), Value::String(list_title));
    out.insert("items".to_owned(), Value::Array(normalized_items));
    out.insert("index".to_owned(), serde_json::json!(index));
    out.insert("mode".to_owned(), Value::String(mode.to_owned()));
    out.insert("loopSingle".to_owned(), Value::Bool(loop_single));
    out.insert("status".to_owned(), Value::String("paused".to_owned()));
    out.insert("error".to_owned(), Value::Bool(false));
    out.insert("trackToken".to_owned(), serde_json::json!(1u64));
    out.insert("positionSec".to_owned(), serde_json::json!(position_sec));
    if let Some(dur) = duration_sec {
        out.insert("durationSec".to_owned(), serde_json::json!(dur));
    }
    out.insert(
        "lastActiveAtMs".to_owned(),
        serde_json::json!(last_active_at_ms),
    );
    Value::Object(out).to_string()
}

pub(super) fn mmkv_get_string(
    mmkv_values: &BTreeMap<String, BTreeMap<String, Value>>,
    store_id: &str,
    key: &str,
) -> Option<String> {
    mmkv_values.get(store_id)?.get(key).map(|v| match v {
        Value::String(s) => s.clone(),
        other => other.to_string(),
    })
}

pub(super) fn parse_json_array_or_stringified_array(value: &Value) -> Vec<Value> {
    match value {
        Value::Array(arr) => arr.clone(),
        Value::String(s) => serde_json::from_str::<Vec<Value>>(s).unwrap_or_default(),
        _ => Vec::new(),
    }
}

pub(super) fn value_to_canonical_json_string(value: &Value) -> String {
    match value {
        Value::String(s) => s.clone(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}
