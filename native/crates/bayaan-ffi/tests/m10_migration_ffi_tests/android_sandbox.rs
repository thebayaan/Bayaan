// @ai-generated
//! A whole Android install.

use super::*;

// ── Test 2: Full Android IR-AND-001 Sandbox (RKStorage 0o444 + MMKV v4 + 8 SQLite DBs + bayaan_widgets.xml) ──

#[test]
fn android_ir_and_001_full_sandbox_rkstorage_mmkv_v4_eight_sqlite_widgets_xml_and_verification()
-> TestResult {
    let sb = TempSandbox::new("android_ir_and_001")?;
    let files_dir = sb.path().join("files");
    let sqlite_dir = sb.path().join("databases");
    let mmkv_dir = files_dir.join("mmkv");
    let rk_path = sqlite_dir.join("RKStorage");

    let sqlite_hashes_before = create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
    let kv_entries = build_all_31_kv_entries();
    must_ok(
        write_android_rk_storage(&rk_path, &kv_entries),
        "write RKStorage",
    )?;
    let rk_hash_before = sha256_file(&rk_path)?;

    // Mark RKStorage strictly read-only at the OS level (0o444) to prove SQLITE_OPEN_READ_ONLY!
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        must_ok(
            std::fs::set_permissions(&rk_path, std::fs::Permissions::from_mode(0o444)),
            "chmod 0444 RKStorage",
        )?;
    }

    write_authentic_mmkv_v4_stores(&mmkv_dir, None)?;
    let (merged_mp3_path, merged_mp3_size) = seed_on_disk_media(&files_dir)?;

    let widgets_prefs_json = json!({
        "pendingTasbeeh": [
            { "dhikrId": "alhamdulillah", "count": 33, "day": "2026-11-18", "reset": false }
        ],
        "adhkarSession": { "period": "evening", "index": 1 },
        "pendingEvents": [
            { "name": "glance_tap", "ts": 1_730_030_000_000i64 }
        ],
        "config.101": { "reciterId": "rec-alafasy" },
        "config.202": { "source": "downloads" }
    })
    .to_string();

    let i18n_util_prefs_json = json!({ "language_preference": "en" }).to_string();

    let request = FfiAndroidMigrationPaths {
        files_dir: files_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        rk_storage_db_path: Some(rk_path.to_string_lossy().into_owned()),
        mmkv_dir: Some(mmkv_dir.to_string_lossy().into_owned()),
        widgets_prefs_json: Some(widgets_prefs_json.clone()),
        i18n_util_prefs_json: Some(i18n_util_prefs_json),
        current_system_locales: vec!["en-US".to_owned()],
    };

    let engine = open_engine_with_db(&sb.path().join("android_user_v4.db"))?;
    let observer = RecordingObserver::new();
    must_ok(
        engine.set_observer(Box::new(BoxedObserver(Arc::clone(&observer)))),
        "set_observer",
    )?;

    // Check widget key classifier preserves `config.<appWidgetId>` untouched
    let classified = engine.classify_widget_prefs_keys(widgets_prefs_json);
    assert_eq!(
        classified.preserved_config_keys,
        vec!["config.101", "config.202"]
    );
    assert!(
        classified
            .drainable_keys
            .contains(&"pendingTasbeeh".to_owned())
    );
    assert!(
        classified
            .drainable_keys
            .contains(&"adhkarSession".to_owned())
    );
    // @ai-start
    assert!(
        !classified
            .drainable_keys
            .contains(&"pendingEvents".to_owned())
    );
    // @ai-end

    assert!(engine.has_android_rn_v2_legacy_data(request.clone()));

    let report = must_ok(
        engine.migrate_android_rn_v2(request.clone(), None),
        "migrate_android_rn_v2",
    )?;
    assert_eq!(report.bookmarks_imported, 2);
    assert_eq!(report.notes_imported, 2);
    assert_eq!(report.highlights_imported, 2);
    assert_eq!(report.playlists_imported, 1);
    assert_eq!(report.playlist_items_imported, 2);
    assert_eq!(report.recitation_takes_imported, 1);
    assert_eq!(report.recitation_word_results_imported, 2);
    assert_eq!(report.timestamps_cached_surahs_imported, 1);
    assert_eq!(report.timestamps_ayahs_imported, 2);
    assert_eq!(report.tafaseer_editions_imported, 1);
    assert_eq!(report.translation_editions_imported, 1);
    assert_eq!(report.downloads_imported, 2);
    assert_eq!(report.download_sizes_recomputed, 2);
    assert_eq!(report.widget_pending_tasbeeh_drained, 1);
    // @ai-start
    // Queued events are left for the live widget sync, which sends them.
    assert_eq!(report.widget_pending_events_drained, 0);
    // @ai-end
    assert!(report.reciter_merges_applied > 0);

    // Observer events emitted cleanly
    let progress = observer.progress_snapshot()?;
    assert_eq!(progress.len(), 11);
    assert_eq!(progress[10].1, 10);
    assert!(!observer.user_data_snapshot()?.is_empty());

    // Authoritative MMKV `i18n.language_preference` ("ar") beat `app-language` ("en") & `i18n_util` ("en")!
    assert_eq!(
        must_ok(
            engine.get_preference("i18n.language_preference".to_owned()),
            "lang pref"
        )?,
        Some("\"ar\"".to_owned())
    );
    assert_eq!(
        must_ok(engine.get_app_settings(), "android app settings")?.language,
        LanguageCode::Ar
    );

    // `config.101` / `config.202` were NOT imported or cleared from preferences
    assert!(must_ok(engine.get_preference("config.101".to_owned()), "config.101")?.is_none());

    // `verify_android_rn_v2_migration` passes 100%!
    let verification = must_ok(
        engine.verify_android_rn_v2_migration(request),
        "verify_android_rn_v2_migration",
    )?;
    assert!(
        verification.passed,
        "Android verification failed: {:?}",
        verification.mismatches
    );
    assert!(verification.migration_completed);
    assert_eq!(verification.journal_stages_completed, 10);

    // BLOCKER-2 (Android IR-AND-001): Live TafseerEngine, TranslationEngine & LocalTimestampCacheDb serve migrated data!
    assert_eq!(
        must_ok(
            engine.get_verse_tafaseer(1, 1, vec!["169".to_owned()]),
            "android live tafseer"
        )?
        .len(),
        1
    );
    assert_eq!(
        must_ok(
            engine.get_verse_translations(1, 1, vec!["en.pickthall".to_owned()]),
            "android live translation"
        )?
        .len(),
        1
    );
    assert!(engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 1));
    assert!(!engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 2));
    assert_eq!(
        engine
            .timing_get_remembered_rewayah("rw-shubah-reciter".to_owned())
            .as_deref(),
        Some("shubah")
    );

    // MP3 untouched + size recomputed
    assert!(merged_mp3_path.is_file());
    let dls = must_ok(engine.list_downloaded_surahs(), "list_downloaded_surahs")?;
    let merged_dl = must_some(
        dls.iter()
            .find(|d| d.reciter_id == MERGED_TO_ID && d.surah_number == 1),
        "android merged dl",
    )?;
    assert_eq!(merged_dl.file_size_bytes, merged_mp3_size);

    // Every legacy file including read-only RKStorage is byte-identical!
    assert_eq!(sha256_file(&rk_path)?, rk_hash_before);
    for (db_name, expected_hash) in &sqlite_hashes_before {
        assert_eq!(&sha256_file(&sqlite_dir.join(db_name))?, expected_hash);
    }

    must_ok(engine.clear_observer(), "clear_observer")?;
    Ok(())
}
