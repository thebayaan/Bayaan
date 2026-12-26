// @ai-generated
//! The AsyncStorage and MMKV stores.

use super::*;

// ── Test 2: ALL 5 Fixed Zustand Keys, 17 Zustand Stores, 14 Raw Keys, MMKV & Progress Fix ──

#[test]
fn five_fixed_zustand_keys_all_31_rkstorage_keys_mmkv_and_progress_fraction_bug_fix() -> TestResult
{
    let sandbox = TempSandbox::new("zustand_31_keys")?;
    let rk_path = sandbox.path().join("RKStorage");
    let docs_dir = sandbox.path().join("files");
    std::fs::create_dir_all(&docs_dir).map_err(|e| format!("create files: {e}"))?;

    // Plant on-disk MP3 with OLD merged reciter ID so fileSize==0 is recomputed WITHOUT renaming!
    let mp3_name = format!("001_{MERGED_FROM_ID}_123.mp3");
    let mp3_path = docs_dir.join(&mp3_name);
    let mp3_bytes = vec![0x49u8; 4_096];
    std::fs::write(&mp3_path, &mp3_bytes).map_err(|e| format!("write mp3: {e}"))?;
    let mp3_sha_before = sha256_file(&mp3_path)?;

    // Seed RKStorage with ALL 17 persisted Zustand stores + ALL 14 raw AsyncStorage keys
    {
        let conn = must_ok(Connection::open(&rk_path), "open RKStorage")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);",
            ),
            "create catalystLocalStorage",
        )?;

        let all_31_entries: Vec<(&str, String)> = vec![
            // 1. settings-storage
            (
                "settings-storage",
                json!({
                    "state": {
                        "askEveryTime": false,
                        "defaultReciterSelection": MERGED_FROM_ID,
                        "reciterPreferences": { MERGED_FROM_ID: "rw-hadr" },
                        "browseViewMode": "list",
                        "browseSortOption": "revelation"
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 2. downloads-store (legacy file:// path + fileSize==0 + merged reciter!)
            (
                "downloads-store",
                json!({
                    "state": {
                        "downloads": [{
                            "reciterId": MERGED_FROM_ID,
                            "surahId": 1,
                            "rewayatId": "123",
                            "filePath": format!("file:///var/mobile/Containers/Data/Application/OLD/Documents/{mp3_name}"),
                            "fileSize": 0,
                            "downloadDate": 1_750_000_001_000_i64,
                            "status": "completed"
                        }],
                        "playlists": []
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 3. FIXED KEY #2: player-favorite-reciters-storage (primary!)
            (
                "player-favorite-reciters-storage",
                json!({
                    "state": {
                        "favoriteReciterIds": [MERGED_FROM_ID, "rec-alafasy"],
                        "favoriteReciters": {
                            MERGED_FROM_ID: { "id": MERGED_FROM_ID, "name": "Yaser Salamah", "favoritedAt": 1_750_000_002_000_i64 },
                            "rec-alafasy": { "id": "rec-alafasy", "name": "Alafasy", "favoritedAt": 1_750_000_003_000_i64 }
                        }
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 4. loved-tracks-store
            (
                "loved-tracks-store",
                json!({
                    "state": {
                        "tracks": [
                            { "reciterId": MERGED_FROM_ID, "surahId": 67, "rewayatId": "rw-hadr", "timestamp": 1_750_000_004_000_i64 },
                            { "reciterId": "upload", "surahId": 0, "rewayatId": "", "userRecitationId": "up-loved-1", "timestamp": 1_750_000_005_000_i64 }
                        ],
                        "lastSynced": 1_750_000_005_000_i64
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 5. player-recently-played-storage (AUTHENTIC [0.0..1.0] progress fraction!)
            (
                "player-recently-played-storage",
                json!({
                    "state": {
                        "recentTracks": [{
                            "reciter": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" },
                            "surah": { "id": 36, "name": "Ya-Sin" },
                            "rewayatId": "rw-hadr",
                            "progress": 0.4,
                            "duration": 600.0,
                            "timestamp": 1_750_000_006_000_i64
                        }],
                        "dismissedKey": format!("{MERGED_FROM_ID}:18")
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 6. player-store
            (
                "player-store",
                json!({
                    "state": {
                        "settings": { "sleepTimerInterval": 30, "repeatMode": "surah" },
                        "queue": { "tracks": [{ "reciterId": MERGED_FROM_ID, "surahId": "1" }], "currentIndex": 0, "total": 1 },
                        "playback": { "state": "playing", "position": 42, "duration": 100, "rate": 1.0, "buffering": true }
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 7. FIXED KEY #4: adhkar-settings (v0 -> v1 migration test)
            (
                "adhkar-settings",
                json!({
                    "state": {
                        "showTranslation": true,
                        "showTransliteration": false,
                        "arabicFontSize": 26,
                        "translationFontSize": 18,
                        "transliterationFontSize": 14
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 8. FIXED KEY #5: ambient-store (strips isEnabled)
            (
                "ambient-store",
                json!({
                    "state": {
                        "currentSound": "rain",
                        "volume": 0.35,
                        "isEnabled": true
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 9. analytics-consent-store
            (
                "analytics-consent-store",
                json!({ "state": { "analyticsEnabled": true }, "version": 0 }).to_string(),
            ),
            // 10. dev-settings-store
            (
                "dev-settings-store",
                json!({ "state": { "showFloatingDevMenu": false, "forceNetworkBanner": false, "randomCardVariantIndex": -1 }, "version": 0 }).to_string(),
            ),
            // 11. mushaf-player-store (v0 -> v1)
            (
                "mushaf-player-store",
                json!({
                    "state": {
                        "rewayatId": "rw-1",
                        "reciterName": "Yaser Salamah",
                        "rate": 1.25,
                        "verseRepeatCount": 3,
                        "rangeRepeatCount": 2
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 12. FIXED KEY #1: mushaf-settings (v22!)
            (
                "mushaf-settings",
                json!({
                    "state": {
                        "readingAidsByLanguage": {
                            "en": {
                                "showTranslation": true,
                                "showTransliteration": false,
                                "wbwShowTranslation": true,
                                "wbwShowTransliteration": false
                            }
                        },
                        "arabicFontFamily": "Uthmani",
                        "uthmaniFont": "v2",
                        "mushafRenderer": "dk_v2",
                        "viewMode": "mushaf",
                        "scrollDirection": "horizontal",
                        "pageLayout": "single",
                        "arabicFontSize": 28,
                        "translationFontSize": 16,
                        "transliterationFontSize": 14,
                        "arabicTextWeight": "medium",
                        "showTajweed": true,
                        "showThemes": true,
                        "showWBW": true,
                        "showAllahNameHighlight": true,
                        "allahNameHighlightColor": "gold",
                        "showCommunityReflections": false,
                        "selectedTranslationId": "saheeh",
                        "lightThemeId": "parchment",
                        "darkThemeId": "midnight",
                        "rewayah": "doori",
                        "showRewayahDiffs": true,
                        "recitationHideText": false,
                        "recentPages": [{ "page": 42, "timestamp": 1_750_000_007_000_i64 }]
                    },
                    "version": 22
                })
                .to_string(),
            ),
            // 13. play-count-storage
            (
                "play-count-storage",
                json!({ "state": { "playCounts": [{ "surahId": 18, "count": 12, "lastPlayed": 1_750_000_008_000_i64 }] }, "version": 0 }).to_string(),
            ),
            // 14. reciter-storage (v0 -> v1 extracts defaultReciter.id + RECITER_MERGES)
            (
                "reciter-storage",
                json!({ "state": { "defaultReciter": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" } }, "version": 0 }).to_string(),
            ),
            // 15. tafseer-store (v2 null -> backfills bundled Ibn Kathir '169')
            (
                "tafseer-store",
                json!({ "state": { "selectedTafseerId": null }, "version": 2 }).to_string(),
            ),
            // 16. theme-storage
            (
                "theme-storage",
                json!({ "state": { "themeMode": "dark", "primaryColor": "#10B981" }, "version": 0 }).to_string(),
            ),
            // 17. follow-along-store
            (
                "follow-along-store",
                json!({ "state": { "followAlongEnabled": true }, "version": 0 }).to_string(),
            ),
            // Raw keys (14 total)
            // @ai-start
            (
                "mushaf-search-history",
                json!([
                    { "type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_002_000_i64 },
                    { "type": "page", "label": "Page 50", "page": 50, "timestamp": 1_760_000_001_000_i64 }
                ])
                .to_string(),
            ),
            // @ai-end
            (
                "recentSearches",
                json!([
                    { "type": "reciter", "item": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" }, "timestamp": 1_750_000_009_000_i64 },
                    { "type": "verse", "verseKey": "2:255", "positions": [1, 2], "timestamp": 1_750_000_010_000_i64 }
                ])
                .to_string(),
            ),
            (
                "adhkar-session-v1",
                json!({ "listId": "morning", "listTitle": "Morning", "mode": "all", "loop": false, "dhikrId": "1", "positionSec": 12, "lastActiveAt": 1_750_000_011_000_i64 }).to_string(),
            ),
            ("bayaan:lastSeenCatalogVersion", "42".to_owned()),
            (RECITER_MERGE_APPLIED_KEY, RECITER_MERGE_SIGNATURE.to_owned()),
            ("uploads_last_orphan_check", "1750000012000".to_owned()),
            ("@Bayaan:hasRated", "true".to_owned()),
            ("@bayaan_last_seen_version", "2.3.0".to_owned()),
            // Stale legacy fallback keys (must NOT override primary `player-favorite-reciters-storage`)
            ("favoriteReciters", json!(["legacy-stale-reciter"]).to_string()),
            ("favoriteRecitersTimestamps", json!({ "legacy-stale-reciter": 1_700_000_000_000_i64 }).to_string()),
            ("@bayaan/last_track", json!({ "reciterId": MERGED_FROM_ID, "surahId": 1 }).to_string()),
            ("@bayaan/last_position", "55".to_owned()),
            // Disposable catalog caches (MUST be skipped!)
            ("bayaan_reciters", json!({ "version": "4", "data": [] }).to_string()),
            ("bayaan_reciter_servers", json!({ "version": "4", "data": {} }).to_string()),
            // Legacy app-language (MUST lose to authoritative MMKV `i18n.language_preference`!)
            ("app-language", "\"en\"".to_owned()),
        ];

        for (k, v) in all_31_entries {
            must_ok(
                conn.execute(
                    "INSERT INTO catalystLocalStorage (key, value) VALUES (?1, ?2)",
                    (k, v),
                ),
                "insert rk row",
            )?;
        }
    }

    let rk_sha_before = sha256_file(&rk_path)?;

    // Build all 8 MMKV v4 store maps (including disposable caches that MUST be skipped!)
    let mut mmkv_values: BTreeMap<String, BTreeMap<String, Value>> = BTreeMap::new();
    mmkv_values.insert(
        "i18n".to_owned(),
        BTreeMap::from([("language_preference".to_owned(), json!("ar"))]),
    );
    mmkv_values.insert(
        "tablet-sidebar".to_owned(),
        BTreeMap::from([("collapsed".to_owned(), json!(true))]),
    );
    mmkv_values.insert(
        "analytics".to_owned(),
        BTreeMap::from([(
            "device_id".to_owned(),
            json!("11111111-2222-4333-8444-555555555555"),
        )]),
    );
    mmkv_values.insert(
        "analytics-aggregation".to_owned(),
        BTreeMap::from([
            (
                "analytics:daily:2026-10-07".to_owned(),
                json!({
                    "date": "2026-10-07",
                    "listeningMs": 90_000,
                    "reciters": {
                        MERGED_FROM_ID: 40_000,
                        MERGED_TO_ID: 50_000
                    }
                }),
            ),
            (
                "analytics:khatmah:current".to_owned(),
                json!({
                    "id": "khatm-mmkv-1",
                    "startedAt": "2026-10-01T00:00:00.000Z",
                    "surahsCompleted": ["1", "2", "3", "4"]
                }),
            ),
            ("analytics:goal".to_owned(), json!("15")),
        ]),
    );
    mmkv_values.insert(
        "mushaf-session".to_owned(),
        BTreeMap::from([
            ("lastScreenWasMushaf".to_owned(), json!(true)),
            ("lastReadPage".to_owned(), json!(293)),
            ("lastReadSurahId".to_owned(), json!(18)),
            ("lastReadSurahPage".to_owned(), json!(293)),
            ("lastOpeningPage".to_owned(), json!(293)),
            ("lastOpeningText".to_owned(), json!("الْحَمْدُ لِلَّهِ")),
        ]),
    );
    mmkv_values.insert(
        "timing-set-rewayah".to_owned(),
        BTreeMap::from([("rw-legacy-qaloon".to_owned(), json!("qaloon"))]),
    );
    // Disposable caches MUST be skipped!
    mmkv_values.insert(
        "mushaf-layouts".to_owned(),
        BTreeMap::from([("dk_schema_version".to_owned(), json!(11))]),
    );
    mmkv_values.insert(
        "mushaf-line-fits".to_owned(),
        BTreeMap::from([("#version".to_owned(), json!("1:2.3.0"))]),
    );

    let bundle = RnV2MigrationBundle {
        android_rk_storage_db: Some(rk_path.clone()),
        documents_dir: Some(docs_dir.clone()),
        mmkv_values,
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };

    let target_path = sandbox.path().join("user_v4.db");
    let user_db = must_ok(UserDb::open(&target_path), "open UserDb")?;

    // Track monotonic progress callbacks
    let mut progress_log: Vec<MigrationProgressUpdate> = Vec::new();
    let report = must_ok(
        user_db.migrate_rn_v2_bundle_with_options(&bundle, None, |upd| {
            progress_log.push(upd);
        }),
        "migrate with progress",
    )?;

    // Assert strictly monotonic progress from 0/10 (0.0, 0%) -> 10/10 (1.0, 100%)
    assert_eq!(progress_log.len(), MigrationStage::ALL.len() + 1);
    assert_eq!(progress_log[0].completed_stages, 0);
    assert!((progress_log[0].progress_fraction - 0.0).abs() < 1e-9);
    assert_eq!(progress_log[0].progress_percent, 0);
    let last_upd = must_some(progress_log.last(), "last progress update")?;
    assert_eq!(last_upd.completed_stages, MigrationStage::ALL.len() as u32);
    assert!((last_upd.progress_fraction - 1.0).abs() < 1e-9);
    assert_eq!(last_upd.progress_percent, 100);
    for pair in progress_log.windows(2) {
        assert!(pair[1].completed_stages >= pair[0].completed_stages);
        assert!(pair[1].progress_fraction >= pair[0].progress_fraction);
        assert!(pair[1].progress_percent >= pair[0].progress_percent);
    }

    // 1. Fixed Key #1 (`mushaf-settings` v22) + MMKV `mushaf-session.lastReadPage` precedence!
    let reading = must_some(
        must_ok(user_db.get_reading_progress("default"), "reading progress")?,
        "reading progress row",
    )?;
    assert_eq!(reading.last_page, 293); // from MMKV mushaf-session!
    assert_eq!(reading.rewayah, RewayahId::Duri); // 'doori' -> 'al-duri-abi-amr'!
    assert!(reading.pages_read.contains(&42));
    assert!(reading.pages_read.contains(&293));
    assert_eq!(
        must_ok(
            user_db.get_preference("mushaf.showTranslation"),
            "mushaf.showTranslation"
        )?
        .as_deref(),
        Some("true")
    );
    assert_eq!(
        must_ok(user_db.get_preference("mushaf.rewayah"), "mushaf.rewayah")?.as_deref(),
        Some("\"al-duri-abi-amr\"")
    );

    // 2. Fixed Key #2 (`player-favorite-reciters-storage` wins over stale legacy `favoriteReciters` + RECITER_MERGES!)
    assert_eq!(report.favorite_reciters_imported, 2);
    let fav_reciters = must_ok(user_db.list_favorite_reciters(), "list_favorite_reciters")?;
    let fav_ids: BTreeSet<&str> = fav_reciters.iter().map(|f| f.reciter_id.as_str()).collect();
    assert!(fav_ids.contains(MERGED_TO_ID));
    assert!(fav_ids.contains("rec-alafasy"));
    assert!(!fav_ids.contains(MERGED_FROM_ID));
    assert!(!fav_ids.contains("legacy-stale-reciter"));

    // 3. Fixed Key #3 (MMKV `i18n.language_preference` = "ar" overrides AsyncStorage `app-language` = "en"!)
    assert_eq!(
        must_ok(
            user_db.get_preference("i18n.language_preference"),
            "lang pref"
        )?
        .as_deref(),
        Some("\"ar\"")
    );

    // 4. Fixed Key #4 (`adhkar-settings` v0 -> v1 migrated!)
    let adhkar_pref_raw = must_some(
        must_ok(user_db.get_preference("adhkar-settings"), "adhkar-settings")?,
        "adhkar-settings present",
    )?;
    let adhkar_val: Value = must_ok(serde_json::from_str(&adhkar_pref_raw), "parse adhkar json")?;
    assert_eq!(adhkar_val["version"], 1);
    assert_eq!(
        adhkar_val["state"]["readingAidsByLanguage"]["en"]["showTranslation"],
        true
    );
    assert_eq!(
        adhkar_val["state"]["readingAidsByLanguage"]["en"]["showTransliteration"],
        false
    );

    // 5. Fixed Key #5 (`ambient-store` present AND `isEnabled` stripped!)
    let ambient_pref_raw = must_some(
        must_ok(user_db.get_preference("ambient-store"), "ambient-store")?,
        "ambient-store present",
    )?;
    let ambient_val: Value = must_ok(
        serde_json::from_str(&ambient_pref_raw),
        "parse ambient json",
    )?;
    // @ai-start
    // The saved sound does not say ambient was on, and a native saved sound does.
    assert!(ambient_val["state"]["currentSound"].is_null());
    // @ai-end
    assert_eq!(ambient_val["state"]["volume"], 0.35);
    assert!(ambient_val["state"].get("isEnabled").is_none());

    // 6. Progress unit bug fix: 0.4 * 600s = 240_000 ms (NOT 400 ms!) + RECITER_MERGES!
    let last_listened = must_some(
        must_ok(user_db.last_listened(), "last_listened")?,
        "last listened present",
    )?;
    assert_eq!(last_listened.reciter_id, MERGED_TO_ID);
    assert_eq!(last_listened.surah_number, Some(36));
    assert_eq!(last_listened.duration_ms, 600_000);
    assert_eq!(last_listened.position_ms, 240_000);
    assert_eq!(
        must_ok(
            user_db.get_preference("player.recently_played_dismissed_key"),
            "dismissedKey"
        )?
        .as_deref(),
        Some(format!("\"{MERGED_TO_ID}:18\"").as_str())
    );

    // 7. `downloads-store`: fileSize==0 recomputed from disk (4096 B), reciter merged, MP3 NOT renamed!
    assert_eq!(report.download_sizes_recomputed, 1);
    let dls = must_ok(user_db.list_downloaded_surahs(), "list_downloaded_surahs")?;
    assert_eq!(dls.len(), 1);
    assert_eq!(dls[0].reciter_id, MERGED_TO_ID);
    assert_eq!(dls[0].local_path, mp3_name); // original on-disk filename preserved!
    assert_eq!(dls[0].file_size_bytes, 4_096);
    assert!(mp3_path.is_file());
    assert_eq!(sha256_file(&mp3_path)?, mp3_sha_before);

    // 8. `tafseer-store` v2 null backfilled -> "169"
    assert_eq!(
        must_ok(
            user_db.get_preference("tafseer.selectedTafseerId"),
            "tafseer"
        )?
        .as_deref(),
        Some("\"169\"")
    );

    // 9. `reciter-storage` v0 -> v1 extracted + RECITER_MERGES applied!
    let reciter_storage_raw = must_some(
        must_ok(user_db.get_preference("reciter-storage"), "reciter-storage")?,
        "reciter-storage present",
    )?;
    let reciter_storage_val: Value = must_ok(
        serde_json::from_str(&reciter_storage_raw),
        "parse reciter-storage",
    )?;
    assert_eq!(
        reciter_storage_val["state"]["defaultReciterId"],
        MERGED_TO_ID
    );

    // 10. MMKV `analytics-aggregation` daily reciters summed (40_000 + 50_000 = 90_000) + disposable caches skipped!
    let daily_raw = must_some(
        must_ok(
            user_db.get_preference("analytics:daily:2026-10-07"),
            "daily",
        )?,
        "daily agg present",
    )?;
    let daily_val: Value = must_ok(serde_json::from_str(&daily_raw), "parse daily")?;
    assert_eq!(daily_val["reciters"][MERGED_TO_ID], 90_000);
    assert!(daily_val["reciters"].get(MERGED_FROM_ID).is_none());
    assert_eq!(
        must_ok(
            user_db.get_preference("timing_set_rewayah.rw-legacy-qaloon"),
            "timing set"
        )?
        .as_deref(),
        Some("\"qalun\"")
    );
    // Disposable caches MUST NOT be imported!
    assert!(must_ok(user_db.get_preference("bayaan_reciters"), "skip cache")?.is_none());
    assert!(
        must_ok(
            user_db.get_preference("bayaan_reciter_servers"),
            "skip cache"
        )?
        .is_none()
    );
    assert!(
        must_ok(
            user_db.get_preference("mmkv.mushaf-layouts.dk_schema_version"),
            "skip mmkv"
        )?
        .is_none()
    );
    assert!(
        must_ok(
            user_db.get_preference("mmkv.mushaf-line-fits.#version"),
            "skip mmkv"
        )?
        .is_none()
    );

    // 11. `recentSearches` + `mushaf-search-history` imported into `search_history`!
    let recent_items = must_ok(user_db.list_recent_search_items(), "recent items")?;
    assert_eq!(recent_items.len(), 2);
    assert!(recent_items.iter().any(|it| it.target_id == MERGED_TO_ID));

    // @ai-start
    let mushaf_searches: Vec<String> = must_ok(
        user_db.list_search_history("mushaf", 10),
        "mushaf search history",
    )?
    .into_iter()
    .map(|e| e.query)
    .collect();
    assert_eq!(mushaf_searches, ["Al-Kahf", "Page 50"]);
    // @ai-end

    // 12. Verification PASSES + RKStorage byte-identical!
    let verify = must_ok(user_db.verify_rn_v2_migration(&bundle), "verify 31 keys")?;
    assert!(verify.passed, "mismatches: {:?}", verify.mismatches);
    assert_eq!(sha256_file(&rk_path)?, rk_sha_before);

    Ok(())
}
