// @ai-generated
//! Cancelled imports, legacy store fallbacks and failed verification.

use super::*;

// ── Test 6: Simulated Crash / Cancellation at EVERY Stage Boundary (0..10) + Resume ──

#[test]
fn mid_stage_cancellation_at_every_stage_boundary_resumes_to_identical_final_state() -> TestResult {
    let Some(golden_dir) = golden_root() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): develop-ref/test-fixtures/golden"
        );
        return Ok(());
    };
    let sandbox = TempSandbox::new("crash_resume")?;
    let sqlite_dir = sandbox.path().join("SQLite");
    let _golden_hashes = copy_golden_snapshot(&golden_dir, "v2.3.0", &sqlite_dir)?;

    // Also add recitation-log.db, timestamps_v5.db, and RKStorage so ALL 10 stages do real writes!
    let log_path = sqlite_dir.join("recitation-log.db");
    {
        let conn = must_ok(Connection::open(&log_path), "create log")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE takes (id TEXT PRIMARY KEY, purpose TEXT NOT NULL, started_at INTEGER NOT NULL, ended_at INTEGER NOT NULL, hidden INTEGER NOT NULL, stop_reason TEXT NOT NULL, ayat_count INTEGER NOT NULL, flag_count INTEGER NOT NULL, peek_count INTEGER NOT NULL, stall_count INTEGER NOT NULL, payload TEXT NOT NULL);
                 CREATE TABLE take_ayat (take_id TEXT NOT NULL, ordinal INTEGER NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, recited INTEGER NOT NULL, hidden INTEGER NOT NULL, flags INTEGER NOT NULL, peeks INTEGER NOT NULL, stalls INTEGER NOT NULL, recited_at INTEGER NOT NULL, PRIMARY KEY (take_id, ordinal));
                 CREATE TABLE dismissed_flags (key TEXT PRIMARY KEY, kind TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, dismissed_at INTEGER NOT NULL);
                 CREATE TABLE word_results (take_id TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, result TEXT NOT NULL, kind TEXT, hidden INTEGER NOT NULL, at INTEGER NOT NULL, added INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (take_id, surah, ayah, word, added));
                 INSERT INTO takes VALUES ('t-crash', 'follow', 1750000000000, 1750000050000, 0, 'done', 1, 0, 0, 0, '{}');
                 INSERT INTO take_ayat VALUES ('t-crash', 0, 1, 1, 1, 0, 0, 0, 0, 1750000000000);
                 INSERT INTO dismissed_flags VALUES ('wrong:1:1:1', 'wrong', 1, 1, 1, 1750000051000);
                 INSERT INTO word_results VALUES ('t-crash', 1, 1, 1, 'correct', NULL, 0, 1750000010000, 0);",
            ),
            "seed log",
        )?;
    }

    let ts_path = sqlite_dir.join("timestamps_v5.db");
    {
        let conn = must_ok(Connection::open(&ts_path), "create ts")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE cached_surahs (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, source TEXT NOT NULL, fetched_at INTEGER NOT NULL, data_version INTEGER NOT NULL DEFAULT 2, PRIMARY KEY (rewayat_id, surah_number));
                 CREATE TABLE ayah_timestamps (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL, PRIMARY KEY (rewayat_id, surah_number, ayah_number));
                 INSERT INTO cached_surahs VALUES ('rw-1', 1, 'r2', 1750000000000, 2);
                 INSERT INTO ayah_timestamps VALUES ('rw-1', 1, 1, 0, 4000, 4000);",
            ),
            "seed ts",
        )?;
    }

    let rk_path = sqlite_dir.join("RKStorage");
    {
        let conn = must_ok(Connection::open(&rk_path), "create rk")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);
                 INSERT INTO catalystLocalStorage VALUES ('mushaf-settings', '{{\"state\":{{\"rewayah\":\"qaloon\",\"recentPages\":[{{\"page\":50,\"timestamp\":1750000000000}}]}},\"version\":22}}');
                 INSERT INTO catalystLocalStorage VALUES ('player-favorite-reciters-storage', '{{\"state\":{{\"favoriteReciterIds\":[\"{MERGED_FROM_ID}\"],\"favoriteReciters\":{{}}}},\"version\":0}}');
                 INSERT INTO catalystLocalStorage VALUES ('player-recently-played-storage', '{{\"state\":{{\"recentTracks\":[{{\"reciter\":{{\"id\":\"{MERGED_FROM_ID}\"}},\"surah\":{{\"id\":1}},\"rewayatId\":\"rw1\",\"progress\":0.5,\"duration\":100.0,\"timestamp\":1750000000000}}]}},\"version\":0}}');"
            )),
            "seed rk",
        )?;
    }

    let discovered = discover_legacy_sqlite_dbs(&sqlite_dir);
    let bundle = RnV2MigrationBundle {
        verse_annotations_db: discovered.verse_annotations_db,
        playlists_db: discovered.playlists_db,
        adhkar_db: discovered.adhkar_db,
        uploads_db: discovered.uploads_db,
        recitation_log_db: discovered.recitation_log_db,
        timestamps_v5_db: discovered.timestamps_v5_db,
        tafaseer_db: discovered.tafaseer_db,
        translations_db: discovered.translations_db,
        android_rk_storage_db: Some(rk_path),
        widgets_prefs_json: Some(
            json!({
                "pendingTasbeeh": [{ "dhikrId": "1", "count": 4, "day": "2026-10-07" }]
            })
            .to_string(),
        ),
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };

    // 1. Uninterrupted clean reference run
    let ref_db = must_ok(
        UserDb::open(sandbox.path().join("ref_clean.db")),
        "open ref",
    )?;
    let _ref_rep = must_ok(ref_db.migrate_rn_v2_bundle(&bundle), "ref migrate")?;
    let ref_verify = must_ok(ref_db.verify_rn_v2_migration(&bundle), "ref verify")?;
    assert!(
        ref_verify.passed,
        "ref mismatches: {:?}",
        ref_verify.mismatches
    );
    let ref_t1 = must_some(
        must_ok(ref_db.get_tasbih_progress("1", "2026-10-07"), "ref t1")?,
        "ref t1 row",
    )?;
    assert_eq!(ref_t1.count, 37); // 33 from adhkar.db + 4 from pendingTasbeeh

    // 2. Interrupt at EVERY SINGLE stage boundary 0..10, verify incomplete state, then RESUME!
    for cancel_at in 0..MigrationStage::ALL.len() {
        let db_path = sandbox.path().join(format!("crash_stage_{cancel_at}.db"));
        let db = must_ok(UserDb::open(&db_path), "open crash db")?;
        let cancel_flag = AtomicBool::new(false);

        let interrupted =
            db.migrate_rn_v2_bundle_with_options(&bundle, Some(&cancel_flag), |upd| {
                if upd.completed_stages as usize == cancel_at {
                    cancel_flag.store(true, Ordering::SeqCst);
                }
            });
        assert!(
            matches!(interrupted, Err(BayaanError::Cancelled)),
            "stage {cancel_at} should cancel cleanly"
        );
        assert!(
            !must_ok(db.is_full_v2_migration_completed(), "flag after cancel")?,
            "stage {cancel_at} must NOT mark completed"
        );

        let partial_journal = must_ok(db.list_migration_journal(), "partial journal")?;
        assert_eq!(
            partial_journal.len(),
            cancel_at,
            "stage {cancel_at} journal committed count"
        );

        // Verification MUST fail while migration is incomplete!
        let pre_verify = must_ok(db.verify_rn_v2_migration(&bundle), "pre verify")?;
        assert!(
            !pre_verify.passed,
            "incomplete migration at stage {cancel_at} must fail verification!"
        );

        // Simulate app restart (re-open same SQLite file from disk) & RESUME!
        drop(db);
        let resumed_db = must_ok(UserDb::open(&db_path), "reopen db after crash")?;
        let _resume_rep = must_ok(resumed_db.migrate_rn_v2_bundle(&bundle), "resume migrate")?;

        let post_verify = must_ok(resumed_db.verify_rn_v2_migration(&bundle), "post verify")?;
        assert!(
            post_verify.passed,
            "resumed stage {cancel_at} failed verification: {:?}",
            post_verify.mismatches
        );
        assert_eq!(
            post_verify.verification_checksum, ref_verify.verification_checksum,
            "resumed stage {cancel_at} final state diverged from clean reference run!"
        );
        assert_eq!(post_verify.categories, ref_verify.categories);

        // Ensure additive pendingTasbeeh was NEVER double-counted!
        let resumed_t1 = must_some(
            must_ok(
                resumed_db.get_tasbih_progress("1", "2026-10-07"),
                "resumed t1",
            )?,
            "resumed t1 row",
        )?;
        assert_eq!(resumed_t1.count, 37);

        // Re-run one more time: strictly 0 rows imported!
        let noop = must_ok(resumed_db.migrate_rn_v2_bundle(&bundle), "3rd run")?;
        assert_eq!(noop, RnV2FullMigrationReport::default());
    }

    Ok(())
}

// ── Test 8: iOS Bundle Builder, Legacy Zustand Fallbacks & Negative Verification ──

#[test]
fn ios_bundle_builder_legacy_store_fallbacks_and_verification_failure_guards() -> TestResult {
    let sandbox = TempSandbox::new("ios_fallbacks")?;
    let docs_dir = sandbox.path().join("Documents");
    let sqlite_dir = docs_dir.join("SQLite");
    std::fs::create_dir_all(&sqlite_dir).map_err(|e| format!("mkdir: {e}"))?;

    // Plant on-disk MP3 with empty filePath in downloads-store to test filename auto-discovery
    let auto_mp3 = format!("018_{MERGED_FROM_ID}_rw9.mp3");
    std::fs::write(docs_dir.join(&auto_mp3), vec![7u8; 2_048])
        .map_err(|e| format!("write mp3: {e}"))?;

    let mut async_kv = BTreeMap::new();
    // Legacy v17 mushaf-settings: dk_indopak + non-Hafs -> dk_v2, viewMode 'reading' -> 'list'
    async_kv.insert(
        "mushaf-settings".to_owned(),
        json!({
            "state": {
                "mushafRenderer": "dk_indopak",
                "viewMode": "reading",
                "rewayah": "bazzi",
                "showTranslation": true
            },
            "version": 17
        })
        .to_string(),
    );
    // Legacy fallback favoriteReciters (when primary `player-favorite-reciters-storage` is absent)
    async_kv.insert(
        "favoriteReciters".to_owned(),
        json!([MERGED_FROM_ID, "rec-minshawi"]).to_string(),
    );
    async_kv.insert(
        "favoriteRecitersTimestamps".to_owned(),
        json!({ MERGED_FROM_ID: 1_750_000_000_000_i64 }).to_string(),
    );
    // Legacy downloads-store with empty filePath and fileSize == 0
    async_kv.insert(
        "downloads-store".to_owned(),
        json!({
            "state": {
                "downloads": [{
                    "reciterId": MERGED_FROM_ID,
                    "surahId": 18,
                    "rewayatId": "rw9",
                    "filePath": "",
                    "fileSize": 0,
                    "status": "completed"
                }]
            },
            "version": 0
        })
        .to_string(),
    );

    let ios_paths = IosMigrationPaths {
        documents_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        async_storage_dir: sandbox
            .path()
            .join("RCTAsyncLocalStorage_V1")
            .to_string_lossy()
            .into_owned(),
        app_group_dir: sandbox
            .path()
            .join("AppGroup")
            .to_string_lossy()
            .into_owned(),
        legacy_documents_mmkv_dir: None,
        app_group_defaults_json: None,
        current_apple_languages: vec!["en-US".to_owned()],
    };
    let bundle = build_ios_rn_v2_bundle(&ios_paths, async_kv, BTreeMap::new(), 1_792_000_000_000);

    let db_path = sandbox.path().join("ios_v4.db");
    let db = must_ok(UserDb::open(&db_path), "open ios db")?;
    let rep = must_ok(db.migrate_rn_v2_bundle(&bundle), "migrate ios")?;

    assert_eq!(rep.favorite_reciters_imported, 2);
    assert_eq!(rep.download_sizes_recomputed, 1);

    assert_eq!(
        must_ok(db.get_preference("mushaf.mushafRenderer"), "renderer")?.as_deref(),
        Some("\"dk_v2\"")
    );
    assert_eq!(
        must_ok(db.get_preference("mushaf.viewMode"), "viewMode")?.as_deref(),
        Some("\"list\"")
    );
    assert_eq!(
        must_ok(db.get_preference("mushaf.rewayah"), "rewayah")?.as_deref(),
        Some("\"al-bazzi\"")
    );

    let dls = must_ok(db.list_downloaded_surahs(), "list dls")?;
    assert_eq!(dls.len(), 1);
    assert_eq!(dls[0].reciter_id, MERGED_TO_ID);
    assert_eq!(dls[0].local_path, auto_mp3);
    assert_eq!(dls[0].file_size_bytes, 2_048);

    let ok_verify = must_ok(db.verify_rn_v2_migration(&bundle), "verify ok")?;
    assert!(ok_verify.passed, "mismatches: {:?}", ok_verify.mismatches);

    // Negative test: injecting a stale unmerged reciter row into target DB MUST fail verification!
    must_ok(
        db.add_favorite_reciter(&bayaan_db::FavoriteReciter {
            reciter_id: MERGED_FROM_ID.to_owned(),
            rewayat_id: None,
            created_at_ms: 1_792_000_000_000,
        }),
        "inject stale reciter",
    )?;
    let bad_verify = must_ok(db.verify_rn_v2_migration(&bundle), "verify bad")?;
    assert!(!bad_verify.passed);
    assert!(
        bad_verify
            .mismatches
            .iter()
            .any(|m| m.contains("unmerged reciter")),
        "expected unmerged reciter mismatch, got: {:?}",
        bad_verify.mismatches
    );

    Ok(())
}
