// @ai-generated
//! Settings, tafseer, the recitation log, downloads and adhkar.

use super::*;

#[test]
fn settings_tafseer_recitation_log_v4_downloads_adhkar_and_time_snapshots() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);
    let user_db_path = tmp.path().join("user.db");

    let engine = BayaanEngine::open_assets_dir(
        assets_dir.to_string_lossy().into_owned(),
        Some(user_db_path.to_string_lossy().into_owned()),
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_assets_dir");

    // 1. O(N) incremental Tafseer chapter upsert + delete
    let ch1 = r#"{"tafsirs":[{"verse_key":"1:1","text":"<p>Surah 1</p>"}]}"#;
    let ch2 = r#"{"tafsirs":[{"verse_key":"2:1","text":"<p>Surah 2 v1</p>"}]}"#;
    let ch2_updated = r#"{"tafsirs":[{"verse_key":"2:1","text":"<p>Surah 2 v2</p>"}]}"#;
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 1, ch1.into())
            .expect("ch1"),
        1
    );
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 2, ch2.into())
            .expect("ch2"),
        1
    );
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 2, ch2_updated.into())
            .expect("ch2 update"),
        1
    );
    let tf1 = engine
        .get_verse_tafaseer(1, 1, vec!["16".into()])
        .expect("get 1:1");
    let tf2 = engine
        .get_verse_tafaseer(2, 1, vec!["16".into()])
        .expect("get 2:1");
    assert_eq!(tf1.len(), 1);
    assert!(tf2[0].plain_text.contains("Surah 2 v2"));
    assert!(
        engine
            .delete_downloaded_tafseer("16".into())
            .expect("del tf")
    );
    assert!(
        engine
            .get_verse_tafaseer(1, 1, vec!["16".into()])
            .expect("after del")
            .is_empty()
    );

    // 2. Settings, What's New, Analytics Consent, Search History, Catalog Version, Surah Sorting
    assert!(engine.whats_new_should_show("4.0.0".into()).expect("wn1"));
    engine.whats_new_mark_seen("4.0.0".into()).expect("wn mark");
    assert!(!engine.whats_new_should_show("4.0.0".into()).expect("wn2"));

    let initial_settings = engine.get_app_settings().expect("initial settings");
    assert!(initial_settings.recitation_check_mistakes);
    assert!(initial_settings.recitation_mistake_haptics);
    assert!(initial_settings.haptics_enabled);

    let updated_settings = engine
        .update_app_settings(FfiAppSettingsPatch {
            language: Some(LanguageCode::Ar),
            reading_theme_id: Some("parchment".into()),
            recitation_hide_text: Some(true),
            recitation_check_mistakes: Some(false),
            recitation_mistake_haptics: Some(false),
            arabic_font_scale: Some(1.35),
            ..FfiAppSettingsPatch::default()
        })
        .expect("update settings");
    assert_eq!(updated_settings.language, LanguageCode::Ar);
    assert_eq!(engine.current_language(), LanguageCode::Ar);
    assert_eq!(updated_settings.reading_theme_id, "parchment");
    assert!(updated_settings.recitation_hide_text);
    assert!(!updated_settings.recitation_check_mistakes);
    assert!(!updated_settings.recitation_mistake_haptics);
    assert!(
        updated_settings.haptics_enabled,
        "recitation_mistake_haptics must remain independent from general haptics_enabled"
    );

    // Reload persisted settings from UserDb and verify both recitation toggles survive!
    let reloaded_settings = engine.get_app_settings().expect("reloaded settings");
    assert!(!reloaded_settings.recitation_check_mistakes);
    assert!(!reloaded_settings.recitation_mistake_haptics);
    assert!(reloaded_settings.recitation_hide_text);

    // Backward compatibility: legacy `app:settings:v1` JSON without the two new recitation fields
    // MUST deserialize cleanly preserving existing fields and defaulting both new fields to `true`!
    let legacy_json = r#"{
        "language":"En",
        "reading_theme_id":"parchment",
        "dark_reading_theme_id":"obsidian",
        "mushaf_script":"Madani1421",
        "rewayah":"Hafs",
        "tajweed_enabled":true,
        "rewayah_highlights_enabled":true,
        "allah_name_highlight_color":null,
        "keep_screen_awake":true,
        "arabic_font_scale":1.25,
        "translation_font_scale":1.0,
        "active_translation_ids":["saheeh"],
        "active_tafseer_id":"169",
        "default_reciter_id":null,
        "default_rewayat_id":null,
        "playback_speed":1.5,
        "recitation_hide_text":true,
        "haptics_enabled":false,
        "analytics_consent":true,
        "updated_at_ms":12345
    }"#;
    engine
        .set_preference("app:settings:v1".into(), legacy_json.into(), 12345)
        .expect("write legacy settings json");
    let migrated_settings = engine.get_app_settings().expect("migrated settings");
    assert_eq!(migrated_settings.reading_theme_id, "parchment");
    assert!(migrated_settings.tajweed_enabled);
    assert!(migrated_settings.recitation_hide_text);
    assert!(!migrated_settings.haptics_enabled);
    assert!(migrated_settings.recitation_check_mistakes);
    assert!(migrated_settings.recitation_mistake_haptics);
    // Restore expected state for rest of test
    let _ = engine
        .update_app_settings(FfiAppSettingsPatch {
            language: Some(LanguageCode::Ar),
            reading_theme_id: Some("parchment".into()),
            recitation_hide_text: Some(true),
            arabic_font_scale: Some(1.35),
            ..FfiAppSettingsPatch::default()
        })
        .expect("restore settings");

    // Invalid theme ID rejected cleanly
    assert!(matches!(
        engine.update_app_settings(FfiAppSettingsPatch {
            reading_theme_id: Some("nonexistent-theme".into()),
            ..FfiAppSettingsPatch::default()
        }),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // Analytics consent default true, opt-out suppresses recording
    assert!(engine.analytics_get_consent().expect("consent default"));
    assert_eq!(
        engine
            .analytics_record_daily_reading("2026-04-17".into(), 5)
            .expect("rec reading"),
        5
    );
    engine.analytics_set_consent(false).expect("opt out");
    assert_eq!(
        engine
            .analytics_record_daily_reading("2026-04-17".into(), 10)
            .expect("suppressed"),
        0
    );

    let hist = engine
        .search_history_push("quran".into(), "الرحمن".into())
        .expect("push hist");
    assert_eq!(hist, vec!["الرحمن".to_owned()]);
    engine.search_history_clear("quran".into()).expect("clear");
    assert!(
        engine
            .search_history_list("quran".into())
            .expect("empty")
            .is_empty()
    );

    assert!(
        engine
            .catalog_check_version("2026-04-17-v2".into())
            .expect("newer")
    );
    assert!(
        !engine
            .catalog_check_version("2026-04-17-v2".into())
            .expect("same")
    );

    for mode in [
        FfiSurahSortMode::Asc,
        FfiSurahSortMode::Desc,
        FfiSurahSortMode::Revelation,
    ] {
        let sections = engine.list_surahs_sorted(mode);
        let total: usize = sections.iter().map(|s| s.surahs.len()).sum();
        assert_eq!(total, 114);
    }

    // 3. RecitationLog v4 with `added: bool` PK discriminator
    let take = RecitationTakeRecord {
        id: "take-1".into(),
        purpose: RecitationPurpose::Follow,
        started_at_ms: 1_776_436_200_000,
        ended_at_ms: 1_776_436_230_000,
        hidden: true,
        stop_reason: "user".into(),
        expected_json: None,
        ayat: vec![RecitationTakeAyah {
            surah: 1,
            ayah: 1,
            confidence: Some(0.95),
        }],
        flags: Vec::new(),
        peeks: Vec::new(),
        stalls: Vec::new(),
        words: vec![
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 1,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Wrong),
                hidden: true,
                at_ms: 1_776_436_210_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 1,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Added),
                hidden: true,
                at_ms: 1_776_436_211_000,
                added: true,
            },
        ],
    };
    assert!(engine.log_recitation_take_v4(take).expect("log take"));
    assert_eq!(engine.list_recitation_takes(10, 0).expect("list").len(), 1);
    assert_eq!(engine.get_word_results(1, 1).expect("words").len(), 2);

    // Dismiss ONLY the `added = true` row; `added = false` MUST remain Mistake!
    assert!(
        engine
            .dismiss_recitation_word("take-1".into(), 1, 1, 2, true)
            .expect("dismiss added")
    );
    let remaining_mistakes = engine
        .list_recitation_mistakes(false, None)
        .expect("remaining mistakes");
    assert_eq!(remaining_mistakes.len(), 1);
    assert!(!remaining_mistakes[0].added);

    engine
        .dismiss_recitation_flag(RecitationShownFlag {
            key: String::new(),
            kind: "wrong".into(),
            surah: 1,
            ayah: 1,
            word: 2,
            total_words: Some(4),
        })
        .expect("dismiss flag");
    assert_eq!(
        engine
            .list_dismissed_recitation_flags()
            .expect("dismissed flags"),
        vec!["wrong:1:1:2".to_owned()]
    );

    // 4. DownloadCoordinator: QCF V4 p{page}-v4.ttf, Tilawa pinned SHA-256, atomic commit & orphan sweep
    let docs_dir = tmp.path().join("Documents");
    let caches_dir = tmp.path().join("Caches");
    std::fs::create_dir_all(docs_dir.join("qcf-fonts")).expect("mkdir qcf-fonts");
    std::fs::create_dir_all(caches_dir.join("com.apple.nsurlsessiond/Downloads/com.bayaan.app"))
        .expect("mkdir nsurlsessiond");

    let qcf_spec = engine
        .qcf_font_download_spec(1, docs_dir.join("qcf-fonts").to_string_lossy().into_owned())
        .expect("qcf spec");
    assert_eq!(
        qcf_spec.url,
        "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p1.ttf"
    );
    assert!(qcf_spec.final_path.ends_with("qcf-fonts/p1-v4.ttf"));

    let manifest = engine.tilawa_asset_manifest(docs_dir.to_string_lossy().into_owned());
    assert_eq!(manifest.v1_model.expected_bytes, Some(67_805_289));
    assert_eq!(manifest.v1_reference.expected_bytes, Some(8_517_218));
    assert_eq!(manifest.second_look_model.expected_bytes, Some(36_081_762));
    assert_eq!(
        manifest.bundled_alternatives_relpath,
        "data/secondLook/alternatives.json"
    );
    assert_eq!(
        manifest.bundled_v1_constants_relpath,
        "data/v1/constants.json"
    );
    assert_eq!(
        manifest.bundled_follower_constants_relpath,
        "data/followerConstants.npl.json"
    );

    // Verify atomic .part commit with SHA-256 verification
    let payload = b"authentic-qcf-v4-ttf-payload";
    let expected_sha = bayaan_content::sha256_hex_bytes(payload);
    let final_path = docs_dir.join("qcf-fonts/p42-v4.ttf");
    let part_path = docs_dir.join("qcf-fonts/p42-v4.ttf.part");
    std::fs::write(&part_path, payload).expect("write valid part");
    let spec = DownloadSpec {
        task_id: "test-sha-ok".into(),
        kind: DownloadKind::QcfFont,
        url: "https://example.test/p42.ttf".into(),
        part_path: part_path.to_string_lossy().into_owned(),
        final_path: final_path.to_string_lossy().into_owned(),
        relative_path: "qcf-fonts/p42-v4.ttf".into(),
        expected_bytes: Some(payload.len() as u64),
        expected_sha256: Some(expected_sha),
        allow_cellular: true,
        metadata_json: "{}".into(),
    };
    let status = engine.download_enqueue(spec).expect("enqueue");
    assert_eq!(status.state, DownloadState::Pending);
    let _ = engine
        .download_mark_started("test-sha-ok".into())
        .expect("started");
    let commit = engine
        .download_on_completed("test-sha-ok".into(), None)
        .expect("commit");
    assert!(matches!(
        commit,
        DownloadCommitAction::CommitAtomicRename { .. }
    ));
    assert!(final_path.is_file());
    assert!(!part_path.exists());

    // Verify corrupt .part is deleted and rejected
    let bad_final = docs_dir.join("qcf-fonts/p43-v4.ttf");
    let bad_part = docs_dir.join("qcf-fonts/p43-v4.ttf.part");
    std::fs::write(&bad_part, b"corrupt-bytes").expect("write corrupt part");
    let bad_spec = DownloadSpec {
        task_id: "test-sha-bad".into(),
        kind: DownloadKind::QcfFont,
        url: "https://example.test/p43.ttf".into(),
        part_path: bad_part.to_string_lossy().into_owned(),
        final_path: bad_final.to_string_lossy().into_owned(),
        relative_path: "qcf-fonts/p43-v4.ttf".into(),
        expected_bytes: Some(13),
        expected_sha256: Some(
            "0000000000000000000000000000000000000000000000000000000000000000".into(),
        ),
        allow_cellular: true,
        metadata_json: "{}".into(),
    };
    let _ = engine.download_enqueue(bad_spec).expect("enqueue bad");
    let bad_commit = engine
        .download_on_completed("test-sha-bad".into(), None)
        .expect("bad commit");
    assert!(matches!(
        bad_commit,
        DownloadCommitAction::DeleteCorruptAndFail { .. }
    ));
    assert!(!bad_part.exists());
    assert!(!bad_final.exists());

    // Orphan sweep detects legacy QCF2*, stale .part, and iOS CFNetworkDownload_*.tmp
    std::fs::write(docs_dir.join("qcf-fonts/QCF2001.ttf"), b"legacy").expect("qcf2");
    std::fs::write(docs_dir.join("001_alafasy.mp3.part"), b"stale").expect("stale part");
    std::fs::write(
        caches_dir
            .join("com.apple.nsurlsessiond/Downloads/com.bayaan.app/CFNetworkDownload_abc.tmp"),
        b"tmp",
    )
    .expect("cfnet tmp");
    let sweep = engine
        .download_plan_orphan_sweep(
            docs_dir.to_string_lossy().into_owned(),
            Some(caches_dir.to_string_lossy().into_owned()),
        )
        .expect("orphan sweep");
    assert_eq!(sweep.paths_to_delete.len(), 3);
    assert_eq!(
        engine.storage_protected_cache_exclusions(),
        vec![
            "com.apple.nsurlsessiond",
            "io.sentry",
            "sentry",
            "bayaan-car",
            "code_cache",
            "androidx.work"
        ]
    );
    let uploads_dir = docs_dir.join("user-recitations");
    std::fs::create_dir_all(&uploads_dir).expect("mkdir user-recitations");
    std::fs::write(uploads_dir.join("rec-1.m4a"), b"user-recitation-1").expect("write rec-1");
    std::fs::write(uploads_dir.join("rec-2.mp3"), b"user-recitation-two").expect("write rec-2");
    let expected_uploads_bytes = (b"user-recitation-1".len() + b"user-recitation-two".len()) as u64;

    let breakdown = engine
        .storage_usage_breakdown(FfiStoragePaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            caches_dir: Some(caches_dir.to_string_lossy().into_owned()),
            sqlite_dir: None,
            bundled_assets_dir: None,
        })
        .expect("storage breakdown");
    assert!(breakdown.qcf_fonts_bytes >= payload.len() as u64);
    assert_eq!(breakdown.uploads_count, 2);
    assert_eq!(breakdown.uploads_bytes, expected_uploads_bytes);
    // Only the 5-byte `001_alafasy.mp3.part` file sits in `other_bytes`; zero `user-recitations` leaked!
    assert_eq!(breakdown.other_bytes, b"stale".len() as u64);

    // 5. Adhkar Daily Progress + Pending Widget Tasbeeh + LocalTimeContext Snapshots
    let fri = friday_afternoon_time();
    let entry = engine
        .increment_adhkar_progress("morning-adhkar:dhikr-1".into(), fri.clone(), 33, false)
        .expect("increment adhkar");
    assert_eq!(entry.count, 1);
    let drained = engine
        .drain_pending_widget_tasbeeh(
            r#"[{"dhikr_key":"morning-adhkar:dhikr-1","delta":4,"target_count":33}]"#.into(),
            fri.clone(),
        )
        .expect("drain widget tasbeeh");
    assert_eq!(drained, 4);

    let summary = engine
        .get_adhkar_daily_summary(fri.clone())
        .expect("adhkar summary");
    assert_eq!(summary.today_total_taps, 5);
    assert_eq!(
        engine.get_adhkar_time_window(fri.clone()).expect("win"),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        engine
            .get_adhkar_time_window(bedtime_monday_time())
            .expect("evening win"),
        AdhkarTimeWindow::Evening
    );

    let home = engine.get_home_feed(fri.clone()).expect("home feed");
    assert_eq!(home.shelves.len(), 12);
    assert_eq!(home.shelves[0].kind, FfiHomeShelfKind::ContinueListening);
    assert_eq!(home.shelves[11].kind, FfiHomeShelfKind::Collection);
    assert_eq!(
        home.situational_surah.as_ref().map(|p| p.surah),
        Some(18) // Friday Al-Kahf!
    );

    // Every one of the 12 Home shelves must resolve to a real translated string in BOTH en & ar
    for lang in [LanguageCode::En, LanguageCode::Ar] {
        engine.set_language(lang);
        for shelf in &home.shelves {
            let translated = engine.translate(shelf.title_key.clone());
            assert!(
                !translated.is_empty() && translated != shelf.title_key,
                "shelf '{}' ({:?}) has unresolved i18n title_key '{}' in {:?}",
                shelf.id,
                shelf.kind,
                shelf.title_key,
                lang
            );
        }
    }

    let car = engine
        .car_build_snapshot(fri.clone())
        .expect("car snapshot");
    assert_eq!(
        car.tabs,
        vec![
            FfiCarTabKind::Home,
            FfiCarTabKind::Library,
            FfiCarTabKind::Reciters,
            FfiCarTabKind::Surahs
        ]
    );
    assert!(car.search_tab_enabled);
    assert_eq!(car.surahs_count, 114);
    assert_eq!(car.situational_surah.as_ref().map(|p| p.surah), Some(18));

    let widget = engine
        .build_widget_snapshot(bedtime_monday_time())
        .expect("widget snapshot");
    assert_eq!(
        widget.situational_surah.as_ref().map(|p| p.surah),
        Some(67) // Bedtime Al-Mulk!
    );
    assert_eq!(
        widget.situational_adhkar_super_id.as_deref(),
        Some("before-sleep")
    );
}
