// @ai-generated
//! A whole iOS install.

use super::*;

// ── Test 1: Full iOS RN v2.x Sandbox + 4 Golden Releases + MD5 Overflow + MMKV v4 + App Group ──

#[test]
fn ios_full_sandbox_migration_mmkv_v4_async_storage_overflow_golden_sqlite_app_group_and_verification()
-> TestResult {
    // Part A: Verify all 4 golden SQLite release snapshots via BayaanEngine::migrate_ios_rn_v2
    // whenever the golden fixture directory is available on disk.
    if let Some(golden_root) = golden_root() {
        for release in ["v2.1.2", "v2.2.1-first-launch", "v2.2.1", "v2.3.0"] {
            let src = golden_root.join(release);
            if !src.is_dir() {
                continue;
            }
            let sb = TempSandbox::new(&format!("ios_golden_{release}"))?;
            let sqlite_dir = sb.path().join("Documents/SQLite");
            must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir golden sqlite")?;
            let mut before_hashes = BTreeMap::new();
            for db_name in [
                "verse-annotations.db",
                "playlists.db",
                "adhkar.db",
                "uploads.db",
                "tafaseer.db",
                "translations.db",
            ] {
                let dst = sqlite_dir.join(db_name);
                must_ok(std::fs::copy(src.join(db_name), &dst), "copy golden db")?;
                before_hashes.insert(db_name.to_owned(), sha256_file(&dst)?);
            }

            let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
            let paths = FfiIosMigrationPaths {
                documents_dir: sb.path().join("Documents").to_string_lossy().into_owned(),
                sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
                async_storage_dir: sb
                    .path()
                    .join("AsyncStorage")
                    .to_string_lossy()
                    .into_owned(),
                app_group_dir: sb.path().join("AppGroup").to_string_lossy().into_owned(),
                legacy_documents_mmkv_dir: None,
                app_group_defaults_json: None,
                current_apple_languages: vec!["en-US".to_owned()],
            };

            assert!(engine.has_ios_rn_v2_legacy_data(paths.clone()));
            let _report = must_ok(
                engine.migrate_ios_rn_v2(paths.clone(), None),
                &format!("migrate golden {release}"),
            )?;
            let verification = must_ok(
                engine.verify_ios_rn_v2_migration(paths),
                &format!("verify golden {release}"),
            )?;
            assert!(
                verification.passed,
                "golden {release} failed verification: {:?}",
                verification.mismatches
            );
            assert_eq!(verification.journal_stages_completed, 10);
            for (db_name, expected_hash) in &before_hashes {
                let after_hash = sha256_file(&sqlite_dir.join(db_name))?;
                assert_eq!(
                    &after_hash, expected_hash,
                    "golden {release}/{db_name} was mutated!"
                );
            }
        }
    }

    // Part B: Full end-to-end iOS RN v2.x sandbox combining all 8 SQLite DBs + 31 AsyncStorage
    // keys (with UTF-16 >1024 MD5 overflow file!) + MMKV Meta v4 (App Group primary + Documents/mmkv
    // fallback) + all 9 App Group UserDefaults keys + on-disk media continuity.
    let sb = TempSandbox::new("ios_full_sandbox")?;
    let docs_dir = sb.path().join("Documents");
    let sqlite_dir = docs_dir.join("SQLite");
    let async_dir = sb
        .path()
        .join("Library/Application Support/com.bayaan.app/RCTAsyncLocalStorage_V1");
    let app_group_dir = sb.path().join("AppGroup");
    let legacy_mmkv_dir = docs_dir.join("mmkv");

    let sqlite_hashes_before = create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
    let kv_entries = build_all_31_kv_entries();
    must_ok(
        write_ios_async_storage(&async_dir, &kv_entries),
        "write iOS AsyncStorage",
    )?;

    // Confirm `mushaf-settings` overflowed into `<md5("mushaf-settings")>` on disk!
    let overflow_file = async_dir.join(ios_async_storage_overflow_filename(KEY_MUSHAF_SETTINGS));
    assert!(
        overflow_file.is_file(),
        "expected mushaf-settings MD5 overflow file to exist"
    );

    write_authentic_mmkv_v4_stores(&app_group_dir, Some(&legacy_mmkv_dir))?;
    let (merged_mp3_path, merged_mp3_size) = seed_on_disk_media(&docs_dir)?;

    let app_group_defaults = json!({
        "widgets.pendingTasbeeh": [
            { "dhikrId": "subhanallah", "count": 33, "day": "2026-11-15", "reset": false }
        ],
        "widgets.adhkarSession": { "period": "morning", "index": 3 },
        "widgets.pendingEvents": [
            { "name": "widget_tapped", "ts": 1_730_020_000_000i64 }
        ],
        "widgets.artworkRequests": { "surahIds": [1, 18] },
        "widgets.commandsHandledThrough": 1_730_019_000_000i64,
        "widgets.adhkarPlaybackOverride": { "active": false },
        "widgets.playbackOverride": { "isPlaying": false },
        "widgets.commandQueue": [],
        "bayaanShareKey": [
            { "path": "/tmp/shared_recitation.mp3", "mimeType": "audio/mpeg", "fileName": "shared_recitation.mp3" }
        ]
    })
    .to_string();

    let paths = FfiIosMigrationPaths {
        documents_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        async_storage_dir: async_dir.to_string_lossy().into_owned(),
        app_group_dir: app_group_dir.to_string_lossy().into_owned(),
        legacy_documents_mmkv_dir: Some(legacy_mmkv_dir.to_string_lossy().into_owned()),
        app_group_defaults_json: Some(app_group_defaults),
        current_apple_languages: vec!["en-US".to_owned()],
    };

    let engine = open_engine_with_db(&sb.path().join("bayaan_v4_user.db"))?;
    let observer = RecordingObserver::new();
    must_ok(
        engine.set_observer(Box::new(BoxedObserver(Arc::clone(&observer)))),
        "set_observer",
    )?;

    assert!(engine.has_ios_rn_v2_legacy_data(paths.clone()));
    assert!(!must_ok(
        engine.is_rn_v2_migration_completed(),
        "is_completed before"
    )?);

    let report = must_ok(
        engine.migrate_ios_rn_v2(paths.clone(), None),
        "migrate_ios_rn_v2",
    )?;
    assert_eq!(report.bookmarks_imported, 2);
    assert_eq!(report.notes_imported, 2); // notes + orphan notes_new
    assert_eq!(report.highlights_imported, 2);
    assert_eq!(report.playlists_imported, 1);
    assert_eq!(report.playlist_items_imported, 2);
    assert_eq!(report.favorite_adhkar_imported, 1);
    assert_eq!(report.custom_reciters_imported, 1);
    assert_eq!(report.user_uploads_imported, 1);
    assert_eq!(report.recitation_takes_imported, 1);
    assert_eq!(report.recitation_take_ayat_imported, 1);
    assert_eq!(report.recitation_word_results_imported, 2);
    assert_eq!(report.recitation_dismissed_flags_imported, 1);
    assert_eq!(report.timestamps_cached_surahs_imported, 1);
    assert_eq!(report.timestamps_ayahs_imported, 2); // ayah 0 + ayah 1, orphan surah 2 excluded
    assert_eq!(report.tafaseer_editions_imported, 1);
    assert_eq!(report.tafaseer_verses_imported, 2);
    assert_eq!(report.translation_editions_imported, 1);
    assert_eq!(report.translation_verses_imported, 1);
    assert_eq!(report.favorite_reciters_imported, 2);
    assert_eq!(report.favorite_surahs_imported, 1);
    assert_eq!(report.listening_history_imported, 1);
    assert_eq!(report.downloads_imported, 2);
    assert_eq!(report.download_sizes_recomputed, 2);
    assert_eq!(report.khatmah_plans_imported, 1);
    assert_eq!(report.widget_pending_tasbeeh_drained, 1);
    // @ai-start
    // Queued events are left for the live widget sync, which sends them.
    assert_eq!(report.widget_pending_events_drained, 0);
    // @ai-end
    assert_eq!(report.share_handoffs_imported, 1);
    assert!(report.reciter_merges_applied > 0);
    assert!(report.search_history_imported >= 4);

    // Observer received monotonic MigrationProgress (0..=10) + UserDataChanged!
    let progress = observer.progress_snapshot()?;
    assert_eq!(progress.len(), 11, "expected 10 stage starts + final 10/10");
    assert_eq!(progress[0].1, 0);
    assert_eq!(progress[10].1, 10);
    assert_eq!(progress[10].2, 10);
    for w in progress.windows(2) {
        assert!(w[0].1 <= w[1].1, "progress must be monotonic");
    }
    let ud_events = observer.user_data_snapshot()?;
    assert!(!ud_events.is_empty(), "expected UserDataChanged event");

    // Journal & completion flag
    assert!(must_ok(
        engine.is_rn_v2_migration_completed(),
        "is_completed after"
    )?);
    let journal = must_ok(engine.list_migration_journal(), "list_migration_journal")?;
    assert_eq!(journal.len(), 10);
    assert!(journal.iter().all(|e| e.status == "completed"));

    // Verification passes 100%
    let verification = must_ok(
        engine.verify_ios_rn_v2_migration(paths.clone()),
        "verify_ios_rn_v2_migration",
    )?;
    assert!(
        verification.passed,
        "iOS verification failed: {:?}",
        verification.mismatches
    );
    assert!(verification.migration_completed);
    assert_eq!(verification.journal_stages_completed, 10);
    assert_eq!(verification.journal_stages_total, 10);
    assert_eq!(verification.media_continuity.downloaded_mp3_files_found, 2);
    assert_eq!(verification.media_continuity.qcf_v4_fonts_preserved, 2);
    assert_eq!(
        verification.media_continuity.legacy_qcf_v2_fonts_detected,
        1
    );
    assert_eq!(verification.media_continuity.user_recitation_files_found, 1);
    assert_eq!(verification.media_continuity.tilawa_onnx_models_found, 1);
    assert!(
        verification
            .media_continuity
            .missing_tracked_upload_files
            .is_empty()
    );

    // Canonical Bayaan 4.0 APIs immediately reflect migrated settings, language, session & media!
    let settings = must_ok(engine.get_app_settings(), "get_app_settings")?;
    assert_eq!(settings.language, LanguageCode::Ar);
    assert_eq!(engine.current_language(), LanguageCode::Ar);
    assert_eq!(settings.rewayah, RewayahId::Warsh);
    assert_eq!(
        settings.mushaf_script,
        bayaan_models::MushafScript::Madani1421
    );
    assert!(settings.tajweed_enabled);
    assert_eq!(settings.reading_theme_id, "sand");
    assert_eq!(settings.dark_reading_theme_id, "dark-amber");
    assert_eq!(settings.appearance_mode, "dark");
    assert_eq!(settings.view_mode, "list"); // v9 reading -> list
    assert_eq!(settings.scroll_direction, "vertical");
    assert_eq!(settings.page_design, "fullscreen");
    assert_eq!(settings.active_tafseer_id.as_deref(), Some("169"));
    assert_eq!(settings.default_reciter_id.as_deref(), Some(MERGED_TO_ID));
    assert!((settings.playback_speed - 1.25).abs() < 1e-4);
    assert!((settings.arabic_font_scale - 1.32).abs() < 1e-3); // 34pt -> step 7 -> 1.32x
    assert!((settings.translation_font_scale - (22.0 / 18.0)).abs() < 1e-3);
    assert!(settings.last_screen_was_mushaf);

    // BLOCKER-2: Live TafseerEngine, TranslationEngine & LocalTimestampCacheDb immediately serve migrated data!
    let taf_cat = must_ok(engine.list_tafseer_catalog(None), "list_tafseer_catalog")?;
    let taf_169 = must_some(
        taf_cat.iter().find(|e| e.identifier == "169"),
        "migrated tafseer 169 in live catalog",
    )?;
    assert_eq!(taf_169.verse_count, 2);
    let verse_tafs = must_ok(
        engine.get_verse_tafaseer(1, 1, vec!["169".to_owned()]),
        "get_verse_tafaseer 1:1",
    )?;
    assert_eq!(verse_tafs.len(), 1);
    assert!(verse_tafs[0].plain_text.contains("Bismillah commentary"));
    let verse_tafs_2 = must_ok(
        engine.get_verse_tafaseer(1, 2, vec!["169".to_owned()]),
        "get_verse_tafaseer 1:2",
    )?;
    assert_eq!(verse_tafs_2.len(), 1);
    assert!(
        verse_tafs_2[0]
            .plain_text
            .contains("Alhamdulillah commentary")
    );
    // Also verify FTS5 search index on live `tafaseer.db` directly!
    let live_taf_engine = must_ok(
        bayaan_content::TafseerEngine::open(sb.path().join("tafaseer.db")),
        "open live tafaseer.db",
    )?;
    let taf_hits = must_ok(
        live_taf_engine.search("Bismillah", Some(&["169"]), 10, 0),
        "live tafaseer FTS5 search",
    )?;
    assert_eq!(taf_hits.len(), 1);

    let tr_cat = must_ok(
        engine.list_translation_catalog(None),
        "list_translation_catalog",
    )?;
    let tr_pick = must_some(
        tr_cat.iter().find(|e| e.identifier == "en.pickthall"),
        "migrated en.pickthall in live catalog",
    )?;
    assert_eq!(tr_pick.verse_count, 1);
    assert_eq!(
        tr_pick.install_state,
        bayaan_ffi::FfiEditionInstallState::Installed
    );
    let verse_trs = must_ok(
        engine.get_verse_translations(1, 1, vec!["en.pickthall".to_owned()]),
        "get_verse_translations",
    )?;
    assert_eq!(verse_trs.len(), 1);
    assert!(verse_trs[0].text.contains("Beneficent"));
    let tr_hits = must_ok(
        engine.search_translations(
            "Beneficent".to_owned(),
            vec!["en.pickthall".to_owned()],
            10,
            None,
        ),
        "search_translations",
    )?;
    assert_eq!(tr_hits.len(), 1);

    assert!(engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 1));
    assert!(!engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 2));
    assert_eq!(
        engine
            .timing_get_remembered_rewayah("rw-shubah-reciter".to_owned())
            .as_deref(),
        Some("shubah")
    );
    let raw_ts = must_ok(
        engine.timestamps_raw_for_surah("rw-alafasy".to_owned(), 1),
        "timestamps_raw_for_surah",
    )?;
    assert_eq!(raw_ts.len(), 2); // ayah 0 pre-roll + ayah 1!
    assert_eq!(raw_ts[0].ayah, 0);
    assert_eq!(raw_ts[1].ayah, 1);
    let surah_ts = must_ok(
        engine.timestamps_for_surah("rw-alafasy".to_owned(), 1),
        "timestamps_for_surah",
    )?;
    assert_eq!(surah_ts.len(), 1);
    assert_eq!(surah_ts[0].timestamp_from_ms, 4200);

    // MAJOR-2 / R1-M3 / R1-m1 live BayaanUI preference projections!
    let adhkar_v1_raw = must_some(
        must_ok(
            engine.get_preference("adhkar-settings-v1".to_owned()),
            "adhkar-settings-v1",
        )?,
        "adhkar-settings-v1 hydrated",
    )?;
    let adhkar_v1: serde_json::Value = must_ok(
        serde_json::from_str(&adhkar_v1_raw),
        "parse adhkar-settings-v1",
    )?;
    assert_eq!(adhkar_v1["arabicFontSize"], 30.0);
    assert_eq!(adhkar_v1["translationFontSize"], 22.0);
    assert_eq!(adhkar_v1["transliterationFontSize"], 18.0);
    assert_eq!(
        adhkar_v1["readingAidsByLanguage"]["en"]["showTranslation"],
        true
    );
    assert_eq!(
        adhkar_v1["readingAidsByLanguage"]["en"]["showTransliteration"],
        false
    );
    assert_eq!(
        must_ok(
            engine.get_preference("settings.askEveryTime".to_owned()),
            "askEveryTime"
        )?,
        Some("0".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("settings.defaultReciterSelection".to_owned()),
            "defaultReciterSelection"
        )?,
        Some("useDefault".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("browseViewMode".to_owned()),
            "browseViewMode"
        )?,
        Some("list".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("browseSortOption".to_owned()),
            "browseSortOption"
        )?,
        Some("revelation".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("reciterProfileViewMode".to_owned()),
            "reciterProfileViewMode"
        )?,
        Some("card".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("reciterProfileSortOption".to_owned()),
            "reciterProfileSortOption"
        )?,
        Some("desc".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference(format!("reciterPreferences:{MERGED_TO_ID}")),
            "reciterPreferences merged"
        )?,
        Some("warsh-rewayat-id".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("home.reciters_view_open_count".to_owned()),
            "open count"
        )?,
        Some("7".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("lastReadSurahId".to_owned()),
            "lastReadSurahId"
        )?,
        Some("18".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("ui.accentColor".to_owned()),
            "ui.accentColor"
        )?,
        Some("Teal".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("ui.mushafTranslationFontSize".to_owned()),
            "mushafTranslationFontSize"
        )?,
        Some("4".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("ui.mushafTransliterationFontSize".to_owned()),
            "mushafTransliterationFontSize"
        )?,
        Some("3".to_owned())
    );
    let timing_map_raw = must_some(
        must_ok(
            engine.get_preference("timing-set-rewayah".to_owned()),
            "timing map",
        )?,
        "timing-set-rewayah map",
    )?;
    assert!(timing_map_raw.contains("rw-shubah-reciter"));
    assert!(timing_map_raw.contains("shubah"));
    assert_eq!(
        engine
            .timing_get_remembered_rewayah("rw-shubah-reciter".to_owned())
            .as_deref(),
        Some("shubah")
    );

    let session = must_some(
        must_ok(
            engine.get_mushaf_session_state(),
            "get_mushaf_session_state",
        )?,
        "mushaf session",
    )?;
    assert_eq!(session.page, 293);
    assert_eq!(session.rewayah, RewayahId::Warsh);

    let aids_en = must_ok(
        engine.get_reading_aids_for_language(LanguageCode::En),
        "reading aids en",
    )?;
    assert!(aids_en.show_translation);
    assert!(aids_en.show_transliteration);

    // Check What's New version synced to user_meta
    assert!(!must_ok(
        engine.whats_new_should_show("2.3.0".to_owned()),
        "whats_new"
    )?);

    // Check fraction progress bug fix (0.5 * 200.0s = 100,000 ms) + reciter merge
    let history = must_ok(engine.list_listening_history(10), "list_listening_history")?;
    assert_eq!(history.len(), 1);
    assert_eq!(history[0].reciter_id, MERGED_TO_ID);
    assert_eq!(history[0].duration_ms, 200_000);
    assert_eq!(history[0].position_ms, 100_000);

    // Check MMKV fallback store (`tablet-sidebar`) & disposable cache skipping
    assert_eq!(
        must_ok(
            engine.get_preference("tablet-sidebar.collapsed".to_owned()),
            "sidebar"
        )?,
        Some("true".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("analytics.device_id".to_owned()),
            "device_id"
        )?,
        Some("\"dev-uuid-m10-9999\"".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("timing_set_rewayah.rw-shubah-reciter".to_owned()),
            "timing"
        )?,
        Some("\"shubah\"".to_owned())
    );
    assert!(must_ok(engine.get_preference("bayaan_reciters".to_owned()), "cache")?.is_none());
    assert!(
        must_ok(
            engine.get_preference("mmkv.mushaf-layouts.cached_layout_p1".to_owned()),
            "mmkv cache"
        )?
        .is_none()
    );

    // Check on-disk MP3 was NEVER renamed and size was recomputed from disk!
    assert!(
        merged_mp3_path.is_file(),
        "legacy MP3 file must not be renamed or deleted"
    );
    let dls = must_ok(engine.list_downloaded_surahs(), "list_downloaded_surahs")?;
    let merged_dl = must_some(
        dls.iter()
            .find(|d| d.reciter_id == MERGED_TO_ID && d.surah_number == 1),
        "merged downloaded surah",
    )?;
    assert_eq!(merged_dl.file_size_bytes, merged_mp3_size);

    // Verify all legacy SQLite DB files are 100% byte-identical!
    for (db_name, expected_hash) in &sqlite_hashes_before {
        let after_hash = sha256_file(&sqlite_dir.join(db_name))?;
        assert_eq!(&after_hash, expected_hash, "{db_name} was modified!");
    }

    // Post-upgrade edit protection + idempotency on re-run
    must_ok(
        engine.update_app_settings(FfiAppSettingsPatch {
            language: Some(LanguageCode::En),
            ..FfiAppSettingsPatch::default()
        }),
        "post-upgrade language edit",
    )?;
    let rerun = must_ok(
        engine.migrate_ios_rn_v2(paths.clone(), None),
        "idempotent rerun",
    )?;
    assert_eq!(rerun.bookmarks_imported, 0);
    assert_eq!(rerun.playlists_imported, 0);
    assert_eq!(rerun.downloads_imported, 0);
    assert_eq!(rerun.preferences_imported, 0);
    // Post-upgrade language edit MUST NOT be overwritten!
    assert_eq!(
        must_ok(engine.get_app_settings(), "settings after rerun")?.language,
        LanguageCode::En
    );
    let verify_after_rerun = must_ok(engine.verify_ios_rn_v2_migration(paths), "verify rerun")?;
    assert!(verify_after_rerun.passed);

    must_ok(engine.clear_observer(), "clear_observer")?;
    Ok(())
}
