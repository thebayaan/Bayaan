// @ai-generated
//! Cancelled imports, fresh installs, renderers and lost live content.

use super::*;

// ── Test 3: Mid-Stage Cancellation Crash-Resume & Identical Checksum via FFI (iOS + Android) ──

#[test]
fn ios_and_android_mid_stage_cancellation_crash_resume_and_idempotency_via_ffi() -> TestResult {
    // A. iOS crash-resume via FfiCancellationToken triggered inside observer at stage 4
    {
        let sb = TempSandbox::new("ios_crash_resume")?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");

        create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
        must_ok(
            write_ios_async_storage(&async_dir, &build_all_31_kv_entries()),
            "write async",
        )?;
        write_authentic_mmkv_v4_stores(&app_group_dir, None)?;
        seed_on_disk_media(&docs_dir)?;

        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };

        // Baseline uninterrupted migration for reference checksum
        let baseline = open_engine_with_db(&sb.path().join("baseline.db"))?;
        must_ok(
            baseline.migrate_ios_rn_v2(paths.clone(), None),
            "baseline iOS",
        )?;
        let baseline_verify = must_ok(
            baseline.verify_ios_rn_v2_migration(paths.clone()),
            "baseline verify",
        )?;
        assert!(baseline_verify.passed);

        // Interrupted migration cancelled mid-flight at completed_stages == 4
        let resumed_db = sb.path().join("resumed.db");
        let token = FfiCancellationToken::new();
        let engine1 = open_engine_with_db(&resumed_db)?;
        let cancelling_obs = RecordingObserver::cancelling_at(4, Arc::clone(&token));
        must_ok(
            engine1.set_observer(Box::new(BoxedObserver(cancelling_obs))),
            "set cancelling observer",
        )?;

        let err = engine1.migrate_ios_rn_v2(paths.clone(), Some(Arc::clone(&token)));
        assert!(
            matches!(err, Err(BayaanError::Cancelled)),
            "expected Cancelled, got {err:?}"
        );
        assert!(!must_ok(
            engine1.is_rn_v2_migration_completed(),
            "not completed"
        )?);
        let partial_journal = must_ok(engine1.list_migration_journal(), "partial journal")?;
        assert_eq!(partial_journal.len(), 4);
        let failed_verify = must_ok(
            engine1.verify_ios_rn_v2_migration(paths.clone()),
            "partial verify",
        )?;
        assert!(!failed_verify.passed);
        must_ok(engine1.clear_observer(), "clear observer")?;
        drop(engine1);

        // Re-open DB fresh (simulating app relaunch after crash) and resume seamlessly!
        let engine2 = open_engine_with_db(&resumed_db)?;
        let resume_report = must_ok(engine2.migrate_ios_rn_v2(paths.clone(), None), "resume iOS")?;
        // Already committed stages 1..=4 (bookmarks, playlists, adhkar, uploads) MUST report 0 re-imports!
        assert_eq!(resume_report.bookmarks_imported, 0);
        assert_eq!(resume_report.playlists_imported, 0);
        assert_eq!(resume_report.favorite_adhkar_imported, 0);
        assert_eq!(resume_report.user_uploads_imported, 0);
        // Remaining stages 5..=10 imported cleanly!
        assert_eq!(resume_report.recitation_takes_imported, 1);
        assert_eq!(resume_report.timestamps_cached_surahs_imported, 1);
        assert_eq!(resume_report.tafaseer_editions_imported, 1);
        assert_eq!(resume_report.downloads_imported, 2);

        let resumed_verify = must_ok(engine2.verify_ios_rn_v2_migration(paths), "resumed verify")?;
        assert!(resumed_verify.passed);
        assert_eq!(
            resumed_verify.verification_checksum,
            baseline_verify.verification_checksum
        );
    }

    // B. Android IR-AND-001 crash-resume via FfiCancellationToken triggered at stage 6
    {
        let sb = TempSandbox::new("android_crash_resume")?;
        let files_dir = sb.path().join("files");
        let sqlite_dir = sb.path().join("databases");
        let mmkv_dir = files_dir.join("mmkv");
        let rk_path = sqlite_dir.join("RKStorage");

        create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
        must_ok(
            write_android_rk_storage(&rk_path, &build_all_31_kv_entries()),
            "write RK",
        )?;
        write_authentic_mmkv_v4_stores(&mmkv_dir, None)?;
        seed_on_disk_media(&files_dir)?;

        let req = FfiAndroidMigrationPaths {
            files_dir: files_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            rk_storage_db_path: Some(rk_path.to_string_lossy().into_owned()),
            mmkv_dir: Some(mmkv_dir.to_string_lossy().into_owned()),
            widgets_prefs_json: None,
            i18n_util_prefs_json: None,
            current_system_locales: vec!["ar-SA".to_owned()],
        };

        let baseline = open_engine_with_db(&sb.path().join("and_base.db"))?;
        must_ok(
            baseline.migrate_android_rn_v2(req.clone(), None),
            "baseline android",
        )?;
        let base_verify = must_ok(
            baseline.verify_android_rn_v2_migration(req.clone()),
            "base android verify",
        )?;
        assert!(base_verify.passed);

        let resumed_db = sb.path().join("and_resumed.db");
        let token = FfiCancellationToken::new();
        let engine1 = open_engine_with_db(&resumed_db)?;
        must_ok(
            engine1.set_observer(Box::new(BoxedObserver(RecordingObserver::cancelling_at(
                6,
                Arc::clone(&token),
            )))),
            "set obs",
        )?;
        let err = engine1.migrate_android_rn_v2(req.clone(), Some(Arc::clone(&token)));
        assert!(matches!(err, Err(BayaanError::Cancelled)));
        assert_eq!(
            must_ok(engine1.list_migration_journal(), "journal")?.len(),
            6
        );
        must_ok(engine1.clear_observer(), "clear obs")?;
        drop(engine1);

        let engine2 = open_engine_with_db(&resumed_db)?;
        let resume_report = must_ok(engine2.migrate_android_rn_v2(req.clone(), None), "resume")?;
        // @ai-start
        // Six stages were committed: the five user databases and the key-value data. The
        // downloadable content comes after the user data, so both of its stages are still to run.
        assert_eq!(resume_report.downloads_imported, 0);
        assert_eq!(resume_report.timestamps_cached_surahs_imported, 1);
        assert_eq!(resume_report.tafaseer_editions_imported, 1);
        // @ai-end

        let resumed_verify = must_ok(
            engine2.verify_android_rn_v2_migration(req),
            "resumed android verify",
        )?;
        assert!(resumed_verify.passed);
        assert_eq!(
            resumed_verify.verification_checksum,
            base_verify.verification_checksum
        );
    }

    Ok(())
}

// ── Test 4: Fresh-Install Detection Ignores Bundled/Retired SQLite DBs & Disposable Caches ──

#[test]
fn fresh_install_detection_ignores_bundled_and_retired_dbs_and_caches() -> TestResult {
    let sb = TempSandbox::new("fresh_install_probe")?;
    let docs_dir = sb.path().join("Documents");
    let sqlite_dir = docs_dir.join("SQLite");
    let mmkv_dir = sb.path().join("AppGroup");
    must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir sqlite")?;
    must_ok(std::fs::create_dir_all(&mmkv_dir), "mkdir mmkv")?;

    // Only bundled read-only DBs, retired DBs, and disposable MMKV caches exist
    for ignored in [
        "quran-search-v1.db",
        "dk_words.v2.db",
        "dk_readings.v1.db",
        "timestamps_v3.db",
        "timestamps_v4.db",
        "irab-v1.db",
    ] {
        must_ok(
            std::fs::write(sqlite_dir.join(ignored), b"sqlite"),
            "write ignored",
        )?;
    }
    let mut cache = MmkvV4Builder::new();
    cache.put_string("k", "v");
    must_ok(
        cache.write_to_dir(&mmkv_dir, MMKV_STORE_MUSHAF_LAYOUTS),
        "cache1",
    )?;
    must_ok(
        cache.write_to_dir(&mmkv_dir, MMKV_STORE_MUSHAF_LINE_FITS),
        "cache2",
    )?;

    let engine = must_ok(BayaanEngine::in_memory(), "in_memory")?;
    let ios_paths = FfiIosMigrationPaths {
        documents_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        async_storage_dir: sb.path().join("NoAsync").to_string_lossy().into_owned(),
        app_group_dir: mmkv_dir.to_string_lossy().into_owned(),
        legacy_documents_mmkv_dir: None,
        app_group_defaults_json: Some(json!({ "config.1": { "x": 1 } }).to_string()),
        current_apple_languages: vec!["en".to_owned()],
    };
    assert!(!engine.has_ios_rn_v2_legacy_data(ios_paths));

    let android_paths = FfiAndroidMigrationPaths {
        files_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        rk_storage_db_path: None,
        mmkv_dir: Some(mmkv_dir.to_string_lossy().into_owned()),
        widgets_prefs_json: Some(json!({ "config.101": { "reciterId": "x" } }).to_string()),
        i18n_util_prefs_json: None,
        current_system_locales: vec!["en-US".to_owned()],
    };
    assert!(!engine.has_android_rn_v2_legacy_data(android_paths));
    Ok(())
}

// ── Test 5: Exhaustive 4-Renderer Hydration (BLOCKER-1), Cleared Tafseer Null (MAJOR-3) & Live Verify Failure Guard (BLOCKER-2) ──

#[test]
fn all_four_mushaf_renderers_cleared_tafseer_null_and_live_content_verification_guard() -> TestResult
{
    // 1. Exhaustive bijection over all 4 production RN renderers + default missing renderer (`dk_v1` -> Madani1405)
    let renderer_cases: [(Option<&str>, bayaan_models::MushafScript); 5] = [
        (Some("dk_v1"), bayaan_models::MushafScript::Madani1405),
        (Some("dk_v2"), bayaan_models::MushafScript::Madani1421),
        (Some("dk_indopak"), bayaan_models::MushafScript::IndoPak),
        (Some("qcf_v2"), bayaan_models::MushafScript::QcfV2),
        (None, bayaan_models::MushafScript::Madani1405),
    ];

    for (idx, (renderer_opt, expected_script)) in renderer_cases.iter().enumerate() {
        let sb = TempSandbox::new(&format!("renderer_case_{idx}"))?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");
        must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir sqlite")?;
        must_ok(std::fs::create_dir_all(&app_group_dir), "mkdir app group")?;

        let mut mushaf_state = serde_json::Map::new();
        mushaf_state.insert("rewayah".to_owned(), json!("hafs"));
        mushaf_state.insert("lightThemeId".to_owned(), json!("sand"));
        if let Some(slug) = renderer_opt {
            mushaf_state.insert("mushafRenderer".to_owned(), json!(slug));
        }
        let mut kv = BTreeMap::new();
        kv.insert(
            KEY_MUSHAF_SETTINGS.to_owned(),
            json!({ "state": mushaf_state, "version": 22 }).to_string(),
        );
        must_ok(write_ios_async_storage(&async_dir, &kv), "write async")?;

        let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };
        must_ok(engine.migrate_ios_rn_v2(paths, None), "migrate renderer")?;
        let settings = must_ok(engine.get_app_settings(), "settings")?;
        assert_eq!(
            settings.mushaf_script, *expected_script,
            "renderer={renderer_opt:?} must map to {expected_script:?}"
        );
    }

    // 2. MAJOR-3: v3 `tafseer-store` with `"selectedTafseerId": null` and `selectedTranslationId: null`
    //    MUST NOT turn JSON null into literal `"null"`, and MUST set `settings.activeTafseerCleared = "1"`.
    {
        let sb = TempSandbox::new("cleared_tafseer_null")?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");
        must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir sqlite")?;
        must_ok(std::fs::create_dir_all(&app_group_dir), "mkdir app group")?;

        let mut kv = BTreeMap::new();
        kv.insert(
            KEY_TAFSEER_STORE.to_owned(),
            json!({ "state": { "selectedTafseerId": null }, "version": 3 }).to_string(),
        );
        kv.insert(
            KEY_MUSHAF_SETTINGS.to_owned(),
            json!({
                "state": {
                    "mushafRenderer": "dk_v1",
                    "selectedTranslationId": null
                },
                "version": 22
            })
            .to_string(),
        );
        must_ok(write_ios_async_storage(&async_dir, &kv), "write async null")?;

        let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };
        must_ok(
            engine.migrate_ios_rn_v2(paths, None),
            "migrate null tafseer",
        )?;
        let settings = must_ok(engine.get_app_settings(), "settings null")?;
        assert_eq!(
            settings.active_tafseer_id, None,
            "JSON null selectedTafseerId must hydrate as None, never Some(\"null\")"
        );
        assert!(
            !settings
                .active_translation_ids
                .iter()
                .any(|id| id == "null"),
            "JSON null selectedTranslationId must never produce \"null\": {:?}",
            settings.active_translation_ids
        );
        assert_eq!(
            must_ok(
                engine.get_preference("settings.activeTafseerCleared".to_owned()),
                "activeTafseerCleared"
            )?,
            Some("1".to_owned())
        );
    }

    // 3. BLOCKER-2 negative guard: a migrated edition missing from the live databases MUST cause
    //    `verify_ios_rn_v2_migration` to fail (proving verification checks live engines!), unless
    //    the user deleted it.
    {
        let sb = TempSandbox::new("live_verify_guard")?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");
        create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
        must_ok(std::fs::create_dir_all(&async_dir), "mkdir async")?;
        must_ok(std::fs::create_dir_all(&app_group_dir), "mkdir app group")?;

        let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };
        must_ok(
            engine.migrate_ios_rn_v2(paths.clone(), None),
            "migrate guard",
        )?;
        // Lose the live translation behind the engine's back -> verification MUST fail! (One that
        // the user deletes is no loss: see `migration_regression.rs`.)
        let live_translations = must_ok(
            Connection::open(sb.path().join("translations.db")),
            "open live translations.db",
        )?;
        must_ok(
            live_translations.execute_batch(
                "DELETE FROM translations WHERE identifier = 'en.pickthall';
                 DELETE FROM translation_metadata WHERE identifier = 'en.pickthall';",
            ),
            "lose live translation",
        )?;
        drop(live_translations);
        let failed = must_ok(
            engine.verify_ios_rn_v2_migration(paths.clone()),
            "verify fail",
        )?;
        assert!(
            !failed.passed,
            "verify MUST fail when live translations.db lacks migrated edition"
        );
        assert!(
            failed
                .mismatches
                .iter()
                .any(|m| m.contains("live translations.db") && m.contains("en.pickthall")),
            "expected live translations.db mismatch, got: {:?}",
            failed.mismatches
        );

        // @ai-start
        // A first import that verifies, on a device of its own: from then on a missing edition
        // is one the user deleted.
        let engine = open_engine_with_db(&sb.path().join("verified").join("user_v4.db"))?;
        must_ok(engine.migrate_ios_rn_v2(paths.clone(), None), "migrate")?;
        assert!(
            must_ok(
                engine.verify_ios_rn_v2_migration(paths.clone()),
                "verify ok"
            )?
            .passed
        );
        assert!(must_ok(
            engine.delete_downloaded_translation("en.pickthall".to_owned()),
            "delete verified translation"
        )?);
        let still_ok = must_ok(
            engine.verify_ios_rn_v2_migration(paths.clone()),
            "verify after delete",
        )?;
        assert!(still_ok.passed, "{:?}", still_ok.mismatches);
        // @ai-end

        // Idempotency guarantee: re-running migrate_ios_rn_v2 does NOT resurrect a post-upgrade delete!
        must_ok(engine.migrate_ios_rn_v2(paths, None), "rerun migrate")?;
        let after_rerun = must_ok(
            engine.get_verse_translations(1, 1, vec!["en.pickthall".to_owned()]),
            "still deleted after rerun",
        )?;
        assert!(after_rerun.is_empty());
    }

    Ok(())
}
