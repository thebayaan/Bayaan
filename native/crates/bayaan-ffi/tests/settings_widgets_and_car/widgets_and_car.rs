// @ai-generated
//! Links, widgets and the car.

use super::*;

// ── 3. M9 Shell Contract (5 Tabs, 32 Sheets) & Canonical Deep-Link / Widget Command Router ──

#[test]
fn m9_shell_contract_and_canonical_deep_link_router() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;

    let tabs = engine.shell_primary_tabs();
    assert_eq!(tabs.len(), 5);
    assert_eq!(
        tabs.iter().map(|t| t.id).collect::<Vec<_>>(),
        vec![
            FfiPrimaryTabId::Home,
            FfiPrimaryTabId::Surahs,
            FfiPrimaryTabId::Search,
            FfiPrimaryTabId::Collection,
            FfiPrimaryTabId::Settings,
        ]
    );
    assert!(!engine.shell_hifz_tab_enabled());
    assert!(engine.shell_is_forbidden_route("bayaan://hifz".to_owned()));
    assert!(engine.shell_is_forbidden_route("/(tabs)/khatmah".to_owned()));
    assert!(!engine.shell_is_forbidden_route("bayaan://mushaf/42".to_owned()));

    let sheets = engine.shell_registered_sheets();
    assert_eq!(sheets.len(), 32);
    assert!(matches!(
        engine.shell_classify_sheet_id("verse-actions".to_owned()),
        FfiSheetClassification::Registered { .. }
    ));
    assert_eq!(
        engine.shell_classify_sheet_id("word-detail".to_owned()),
        FfiSheetClassification::Retired {
            replacement_wire_id: "verse-actions".to_owned()
        }
    );

    // Cold vs Warm native-intent rewrite (`app/+native-intent.tsx`).
    let cold_mushaf =
        engine.parse_deep_link_with_context("bayaan://mushaf?page=42".to_owned(), true)?;
    assert_eq!(cold_mushaf.pattern, FfiDeepLinkPatternKind::MushafQuery);
    let warm_mushaf =
        engine.parse_deep_link_with_context("bayaan://mushaf?page=42".to_owned(), false)?;
    assert_eq!(warm_mushaf.pattern, FfiDeepLinkPatternKind::MushafPage);
    assert!(warm_mushaf.reuses_single_mushaf_instance);

    // Universal Link & ShareExtension handoff.
    let ulink =
        engine.parse_deep_link("https://app.thebayaan.com/quran/2/255?rewayah=warsh".to_owned())?;
    assert_eq!(ulink.pattern, FfiDeepLinkPatternKind::QuranVerse);
    assert!(matches!(
        ulink.route,
        FfiDeepLinkRoute::QuranVerse {
            surah: 2,
            ayah: 255,
            ..
        }
    ));
    let roundtrip = engine.build_universal_link_url(ulink.route.clone());
    assert!(
        roundtrip
            .as_deref()
            .is_some_and(|u| u.contains("/quran/2/255"))
    );

    let share =
        engine.parse_deep_link("bayaan://dataUrl=bayaanShareKey?nonce=abc-123#media".to_owned())?;
    assert_eq!(share.pattern, FfiDeepLinkPatternKind::ShareExtensionHandoff);

    // Widget command parsing & deterministic drain.
    let cmd =
        engine.parse_widget_command("bayaan://widget/playTrack?surah=18&ayah=10".to_owned())?;
    assert!(matches!(
        cmd,
        bayaan_ffi::FfiWidgetCommand::PlayTrack {
            surah_id: 18,
            ayah: Some(10),
            ..
        }
    ));
    let queue_json = r#"[
        {"command":{"type":"setPlayback","playing":true},"enqueuedAt":1000},
        {"command":{"type":"setPlayback","playing":false},"enqueuedAt":95000},
        {"command":{"type":"setPlayback","playing":true},"enqueuedAt":96000}
    ]"#;
    let plan = engine.plan_widget_command_drain(queue_json.to_owned(), 100_000, Some(60_000));
    assert_eq!(plan.stale_dropped, 1);
    assert_eq!(plan.handled_through_ms, 96_000);
    assert_eq!(plan.commands.len(), 1);

    Ok(())
}

// ── 4. IR-AND-003: Complete 14 iOS / 12 Android Glance Widgets, Tasbeeh & CarPlay / Android Auto ──

#[test]
fn ir_and_003_widget_snapshot_tasbeeh_and_car_snapshot_full_coverage() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;

    // Load 265 synthetic reciters so we prove the strict 250-reciter Car cap & favorites-first order!
    let mut reciters_json_entries = Vec::with_capacity(265);
    for idx in 1..=265u32 {
        reciters_json_entries.push(format!(
            r#"{{"id":"rec-{idx:03}","name":"Reciter {idx:03}","slug":"reciter-{idx:03}","image_url":"https://cdn.thebayaan.com/reciters/{idx}.jpg","rewayat":[{{"id":"rw-{idx:03}","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/{idx}/","surah_total":114,"surah_list":[1,18,36,67]}}]}}"#
        ));
    }
    let reciters_json = format!("[{}]", reciters_json_entries.join(","));
    let loaded = engine.load_reciters_json(reciters_json)?;
    assert_eq!(loaded, 265);

    // Favorite reciter #265 so it MUST be promoted to index 0 ahead of the 250 cap!
    let fri = friday_time();
    engine.toggle_favorite_reciter(
        "rec-265".to_owned(),
        Some("rw-265".to_owned()),
        fri.now_unix_ms,
    )?;

    // Record 8 listening history entries (verify Car search recents cap at 6) + 1 download.
    for s in 1..=8u16 {
        engine.record_listening_history(
            FfiListeningHistoryEntry {
                id: format!("hist-{s}"),
                reciter_id: format!("rec-{s:03}"),
                rewayat_id: Some(format!("rw-{s:03}")),
                surah_number: Some(s),
                position_ms: 45_000,
                duration_ms: 90_000,
                is_user_upload: false,
                user_recitation_id: None,
                title_override: None,
                artist_override: None,
                play_count: 1,
                updated_at_ms: fri.now_unix_ms + i64::from(s) * 1_000,
            },
            false,
        )?;
    }
    engine.upsert_downloaded_surah(bayaan_ffi::FfiDownloadedSurah {
        reciter_id: "rec-265".to_owned(),
        rewayat_id: "rw-265".to_owned(),
        surah_number: 18,
        local_path: "downloads/rec-265/018.mp3".to_owned(),
        file_size_bytes: 2_000_000,
        downloaded_at_ms: fri.now_unix_ms,
    })?;

    // 1. Verify `FfiWidgetSnapshot` covers ALL 14 iOS widgets, 12 Android Glance widgets, and 5 config activities!
    let widget = engine.build_widget_snapshot(bedtime_time())?;
    assert_eq!(widget.covered_ios_widgets.len(), 14);
    assert_eq!(widget.covered_android_glance_widgets.len(), 12);
    assert_eq!(widget.configurable_widgets.len(), 5);
    assert!(!widget.snapshot_json.is_empty());
    assert!(!widget.content_json.is_empty());
    assert!(!widget.catalog_json.is_empty());
    let bundle = widget
        .bundle
        .as_ref()
        .ok_or("expected populated widget bundle")?;
    assert_eq!(bundle.catalog.surah_defaults, vec![18, 36, 67, 56]);
    assert_eq!(bundle.catalog.sleep_minute_options, vec![15, 30, 45, 60]);
    assert!(bundle.situational.ayah_of_the_day.is_some());

    let widget_coverage = engine.widget_validate_snapshot_coverage(bedtime_time())?;
    assert!(widget_coverage.is_complete);
    assert!(widget_coverage.errors.is_empty());
    assert_eq!(widget_coverage.ios_widgets_covered.len(), 14);
    assert_eq!(widget_coverage.android_glance_widgets_covered.len(), 12);
    assert_eq!(widget_coverage.configurable_widgets_covered.len(), 5);
    assert_eq!(widget_coverage.ios_control_widgets_covered.len(), 2);
    assert_eq!(widget_coverage.ios_live_activities_covered.len(), 2);

    // Reload cascades & interactive Adhkar widget reducer.
    let cascade = engine.widget_expand_reload_cascades(vec![
        FfiWidgetKind::ContinueListening,
        FfiWidgetKind::AyahOfTheDay,
    ]);
    assert!(cascade.widgets.contains(&FfiWidgetKind::ListeningAccessory));
    assert!(
        cascade
            .widgets
            .contains(&FfiWidgetKind::VerseOfTheDayAccessory)
    );
    assert!(
        cascade
            .control_widgets
            .iter()
            .any(|c| c == "PlaybackControl")
    );

    let step = engine.widget_adhkar_session_reduce(
        None,
        FfiWidgetAdhkarSessionAction::Count,
        FfiWidgetAdhkarPeriodKind::Morning,
        "2026-12-11".to_owned(),
        vec![1],
        fri.now_unix_ms,
    );
    assert!(step.state.completed);
    assert!(step.completion.is_some());

    // 2. Verify `drain_pending_widget_tasbeeh` + detailed report (day filter + reset + increments).
    let pending_json = r#"[
        {"dhikrId":"91","count":5,"day":"2026-12-10","reset":false},
        {"dhikrId":"91","count":3,"day":"2026-12-11","reset":false},
        {"dhikrId":"91","count":0,"day":"2026-12-11","reset":true},
        {"dhikrId":"91","count":7,"day":"2026-12-11","reset":false}
    ]"#;
    let tasbeeh_report =
        engine.drain_pending_widget_tasbeeh_detailed(pending_json.to_owned(), fri.clone())?;
    assert_eq!(tasbeeh_report.stale_entries_dropped, 1);
    assert_eq!(tasbeeh_report.resets_applied, 1);
    assert_eq!(tasbeeh_report.applied_increments, 7);
    let summary = engine.get_adhkar_daily_summary(fri.clone())?;
    assert_eq!(summary.today_total_taps, 7);

    // 3. Verify `FfiCarSnapshot` covers ALL 4 Android Auto / CarPlay tabs, 250-reciter cap,
    // `surahArtworkBase`, 30 Juz groupings, download & completion state, 6 search recents, & voice aliases!
    let car = engine.car_build_snapshot(fri.clone())?;
    assert_eq!(
        car.tabs,
        vec![
            FfiCarTabKind::Home,
            FfiCarTabKind::Library,
            FfiCarTabKind::Reciters,
            FfiCarTabKind::Surahs,
        ]
    );
    assert_eq!(
        car.surah_artwork_base,
        "https://cdn.thebayaan.com/assets/car/surah/"
    );
    assert_eq!(car.reciters.len(), 250);
    assert_eq!(car.total_reciters_before_cap, 265);
    assert_eq!(car.reciters[0].id, "rec-265");
    assert!(car.reciters[0].is_favorite);
    assert_eq!(car.surahs.len(), 114);
    assert_eq!(car.juz_30_groups.len(), 30);
    assert_eq!(car.search_recents.len(), 6);
    assert!(
        car.downloaded_keys
            .contains(&"rec-265:rw-265:18".to_owned())
    );
    assert!(!car.snapshot_json.is_empty());

    // Confirm completion percentage & status propagated into Car Home items.
    let has_partial = car.home_sections.iter().any(|sec| {
        sec.items
            .iter()
            .any(|item| item.completion_status == FfiCarCompletionStatus::PartiallyPlayed)
    });
    assert!(has_partial);

    let voice = car
        .voice_search
        .as_ref()
        .ok_or("expected voice_search metadata")?;
    assert_eq!(voice.library_surah_count, 114);
    assert!(voice.list_aliases.contains_key("loved"));
    assert!(voice.list_aliases.contains_key("downloads"));
    assert!(voice.list_aliases.contains_key("uploads"));

    let car_coverage = engine.car_validate_snapshot_coverage(fri.clone())?;
    assert!(car_coverage.is_valid);
    assert!(car_coverage.errors.is_empty());
    assert_eq!(car_coverage.reciters_count, 250);
    assert_eq!(car_coverage.juz_30_count, 30);
    assert!(car_coverage.voice_aliases_present);

    // Car voice search, tab bar, playback rate cycle & artwork URL builder.
    let voice_hits =
        engine.car_voice_search(Some("Surah Al-Kahf".to_owned()), None, false, false, 5, fri)?;
    assert!(!voice_hits.is_empty());
    assert_eq!(
        engine.car_build_surah_artwork_url(None, 18),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png".to_owned())
    );
    assert_eq!(
        engine.car_build_surah_artwork_url_for_style(None, 18, true),
        Some("https://cdn.thebayaan.com/assets/car/surah/18-light.png".to_owned())
    );
    assert_eq!(
        engine.car_build_surah_artwork_url_for_style(None, 18, false),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png".to_owned())
    );
    assert_eq!(
        engine.car_download_key("rec-265".to_owned(), "rw-265".to_owned(), 18),
        "rec-265:rw-265:18"
    );
    assert!((engine.car_next_playback_rate(1.0) - 1.25).abs() < f64::EPSILON);
    let tab_bar = engine.car_resolve_tab_bar(true, 4);
    assert!(tab_bar.detached_search_tab_enabled);
    assert_eq!(tab_bar.titled_tabs.len(), 3);

    Ok(())
}

/// A tapped system playlist row starts the exported queue at the row's index, so both must list the
/// same surahs.
#[test]
fn system_playlist_ids_match_the_car_rows() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    engine.load_reciters_json(
        r#"[{"id":"rec-1","name":"Partial Reciter","slug":"partial","image_url":null,"rewayat":[{"id":"rw-1","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/1/","surah_total":4,"surah_list":[36,55,67,78]}]}]"#
            .to_owned(),
    )?;
    let car = engine.car_build_snapshot(friday_time())?;
    let playlist = car
        .system_playlists
        .iter()
        .find(|p| p.id == "quick-listen")
        .ok_or("missing quick-listen")?;
    assert_eq!(playlist.surah_ids, [36, 55, 67, 78]);
    let rows = car
        .lists
        .iter()
        .find(|l| l.id == "system:quick-listen")
        .ok_or("missing quick-listen rows")?;
    let row_ids: Vec<&str> = rows.items.iter().map(|i| i.id.as_str()).collect();
    let expected: Vec<String> = playlist
        .surah_ids
        .iter()
        .map(|id| format!("sys:quick-listen:{id}"))
        .collect();
    assert_eq!(row_ids, expected);
    Ok(())
}

/// `data/systemPlaylists.ts` names the curated playlists in the app language and gives a row the
/// playlist's subtitle only, never its description.
#[test]
fn car_system_playlists_follow_the_app_language() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    engine.load_reciters_json(
        r#"[{"id":"rec-1","name":"Reciter","slug":"reciter","image_url":null,"rewayat":[{"id":"rw-1","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/1/","surah_total":114}]}]"#
            .to_owned(),
    )?;
    type Rows = Vec<(String, Option<String>)>;
    let rows = || -> Result<Rows, Box<dyn Error>> {
        let car = engine.car_build_snapshot(friday_time())?;
        let playlists = car
            .lists
            .iter()
            .find(|l| l.id == "playlists")
            .ok_or("missing playlists list")?;
        ["system:morning-reflections", "system:quick-listen"]
            .iter()
            .map(|id| {
                let row = playlists.items.iter().find(|i| i.id == *id);
                let row = row.ok_or("missing playlist row")?;
                Ok((row.title.clone(), row.subtitle.clone()))
            })
            .collect()
    };
    let title_in = |language: LanguageCode, key: &str| {
        engine.set_language(language);
        engine.translate(format!("content:systemPlaylists.{key}"))
    };

    for language in [LanguageCode::En, LanguageCode::Ar] {
        let morning = title_in(language, "morningReflections.title");
        let quick = title_in(language, "quickListen.title");
        let minutes = title_in(language, "quickListen.subtitle");
        assert_eq!(rows()?, [(morning, None), (quick, Some(minutes))]);
    }

    // English requests still find the Arabic rows.
    let hits = engine.car_voice_search(
        Some("Morning Reflections".to_owned()),
        None,
        true,
        false,
        5,
        friday_time(),
    )?;
    assert_eq!(
        hits.first().map(|h| h.title.clone()),
        Some(title_in(LanguageCode::Ar, "morningReflections.title"))
    );
    Ok(())
}

#[test]
fn round2_m9_ffi_widget_snapshot_channel_gating_theme_opening_text_artwork_and_ipc() -> TestResult {
    let root = make_temp_dir("round2_m9_widget")?;
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(root.join("user.db").to_string_lossy().into_owned()),
        initial_language: LanguageCode::En,
        ..BayaanEngineConfig::default()
    })?;

    // Persist dark appearance mode and last-read progress.
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        appearance_mode: Some("dark".to_owned()),
        ..FfiAppSettingsPatch::default()
    })?;
    engine.save_reading_progress(FfiReadingProgress {
        id: "default".to_owned(),
        last_page: 293,
        last_verse_key: Some(VerseKey::new(18, 1)?),
        rewayah: RewayahId::Hafs,
        scroll_offset: 0.0,
        pages_read: vec![1, 2, 293],
        khatm_count: 0,
        updated_at_ms: 1_797_426_000_000,
    })?;

    // Load a Quran track onto Main queue, then start Adhkar playback and mark it ready/playing:
    // Quran `now_playing.is_playing` MUST stay false while `adhkar.is_playing` is true (`M9-M2`)!
    let _ = engine.audio_load_queue(
        AudioSourceKind::Main,
        vec![AudioTrack {
            id: "quran-18".to_owned(),
            title: "Al-Kahf".to_owned(),
            artist: "Mishary Alafasi".to_owned(),
            subtitle: "Hafs".to_owned(),
            url: "https://cdn.thebayaan.com/018.mp3".to_owned(),
            local_path: None,
            artwork_url: None,
            surah: Some(18),
            ayah: None,
            reciter_id: Some("rec-mishary".to_owned()),
            rewayah_id: Some("rw-hafs".to_owned()),
            source: AudioSourceKind::Main,
            duration_ms: Some(1_200_000),
        }],
        0,
        false,
    )?;
    let _ = engine.audio_start_adhkar_session(
        "morning-adhkar".to_owned(),
        "Morning Adhkar".to_owned(),
        vec![FfiAdhkarItemSpec {
            track: AudioTrack {
                id: "morning-1".to_owned(),
                title: "Ayat al-Kursi".to_owned(),
                artist: "Adhkar".to_owned(),
                subtitle: String::new(),
                url: "file:///adhkar/morning-1.mp3".to_owned(),
                local_path: Some("/adhkar/morning-1.mp3".to_owned()),
                artwork_url: None,
                surah: None,
                ayah: None,
                reciter_id: None,
                rewayah_id: None,
                source: AudioSourceKind::Adhkar,
                duration_ms: Some(15_000),
            },
            repeat_count: 1,
        }],
        0,
        true,
    )?;
    let _ = engine.audio_on_track_ready(AudioSourceKind::Adhkar, 15_000)?;

    let fri = friday_time();
    let snap = engine.build_widget_snapshot_with_options(
        fri.clone(),
        FfiWidgetSnapshotOptions {
            cached_surah_artwork_ids: vec![1, 18, 36],
            cached_reciter_artwork_ids: vec!["rec-mishary".to_owned()],
            configured_play_surah_control_id: Some(18),
            adhkar_feature_enabled: Some(true),
            bedtime_feature_enabled: Some(false),
            last_read_opening_text_override: Some("ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ".to_owned()),
        },
    )?;

    let bundle = snap.bundle.as_ref().ok_or("missing widget bundle")?;
    assert_eq!(bundle.snapshot.theme, FfiWidgetThemeMode::Dark);
    assert!(
        bundle
            .snapshot
            .adhkar
            .as_ref()
            .is_some_and(|a| a.is_playing),
        "adhkar playback must be reported as playing"
    );
    let np = bundle
        .snapshot
        .now_playing
        .as_ref()
        .ok_or("expected paused Quran track in now_playing")?;
    assert!(
        !np.is_playing,
        "Quran now_playing.is_playing must NEVER be true while Adhkar audio is playing"
    );
    assert_eq!(
        np.track.artwork_file.as_deref(),
        Some("surah-18.jpg"),
        "cached_surah_artwork_ids must populate track.artwork_file in snapshot.json"
    );
    let last_read = bundle
        .snapshot
        .last_read
        .as_ref()
        .ok_or("expected last_read")?;
    assert_eq!(last_read.page, 293);
    assert_eq!(last_read.surah_id, 18);
    assert_eq!(last_read.opening_text, "ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ");
    assert_eq!(
        bundle.controls.play_surah_control.surah_id, 18,
        "configured_play_surah_control_id must flow into PlaySurahControl"
    );
    let bed = bedtime_time();
    let bed_snap = engine.build_widget_snapshot_with_options(
        bed,
        FfiWidgetSnapshotOptions {
            cached_surah_artwork_ids: vec![1, 18, 36],
            cached_reciter_artwork_ids: vec!["rec-mishary".to_owned()],
            configured_play_surah_control_id: Some(18),
            adhkar_feature_enabled: Some(true),
            bedtime_feature_enabled: Some(false),
            last_read_opening_text_override: Some("ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ".to_owned()),
        },
    )?;
    let bed_bundle = bed_snap.bundle.as_ref().ok_or("missing bedtime bundle")?;
    assert_ne!(
        bed_bundle.situational.bayaan_now.mode,
        FfiWidgetBayaanNowMode::Bedtime,
        "bedtime_feature_enabled = false must prevent BayaanNow from entering Bedtime mode"
    );

    // Switching appearance_mode back to "light" updates snapshot.theme cleanly.
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        appearance_mode: Some("light".to_owned()),
        ..FfiAppSettingsPatch::default()
    })?;
    let light_snap = engine.build_widget_snapshot(fri)?;
    assert_eq!(
        light_snap
            .bundle
            .as_ref()
            .ok_or("missing bundle")?
            .snapshot
            .theme,
        FfiWidgetThemeMode::Light
    );

    // Widget IPC parsers (`widgets.artworkRequests` + `widgets.pendingEvents` + filenames).
    let reqs = engine.widget_parse_artwork_requests(
        r#"{"surahIds":[18,36],"reciterIds":["mishary"]}"#.to_owned(),
    );
    assert_eq!(reqs.surah_ids, vec![18, 36]);
    assert_eq!(reqs.reciter_ids, vec!["mishary"]);
    assert_eq!(
        engine.widget_default_artwork_surah_ids(),
        vec![1, 18, 36, 56, 67]
    );
    assert_eq!(engine.widget_surah_artwork_filename(18), "surah-18.jpg");
    assert_eq!(
        engine.widget_reciter_artwork_filename("rec/mishary".to_owned()),
        "reciter-rec_mishary.jpg"
    );
    let events = engine.widget_parse_pending_events(
        r#"[{"name":"adhkar_session_completed","props":{"period":"morning"},"completedAtMs":1797426000000}]"#
            .to_owned(),
    );
    assert_eq!(events.len(), 1);
    assert_eq!(events[0].name, "adhkar_session_completed");
    assert_eq!(events[0].completed_at_ms, Some(1_797_426_000_000));

    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}
