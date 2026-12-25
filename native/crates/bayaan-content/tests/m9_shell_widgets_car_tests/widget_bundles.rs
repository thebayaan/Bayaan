// @ai-generated
//! Widget kinds, snapshots and what a widget shows at a time of day.

use super::*;

// ═════════════════════════════════════════════════════════════════════════════
// 3. Complete 14 iOS / 12 Android Glance Widgets, 2 Controls, 2 Live Activities
//    & drain_pending_widget_tasbeeh Reconciliation (IR-AND-003)
// ═════════════════════════════════════════════════════════════════════════════

#[test]
fn widget_kinds_and_complete_bundle_satisfy_m9_and_android_ir_and_003() -> TestResult {
    assert_eq!(WidgetKind::ALL_IOS.len(), IOS_WIDGET_COUNT);
    assert_eq!(
        WidgetKind::ALL_ANDROID_GLANCE.len(),
        ANDROID_GLANCE_WIDGET_COUNT
    );
    assert_eq!(
        WidgetKind::CONFIGURABLE.len(),
        ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT
    );

    if let Some(contract) = load_m9_fixture("shell_integrations_contract_reference.json")? {
        let fx_widgets = contract["widgets_controls_live_activities_and_intents"]["widgets"]
            .as_array()
            .ok_or("missing widgets array")?;
        assert_eq!(fx_widgets.len(), IOS_WIDGET_COUNT);
        for (kind, fx) in WidgetKind::ALL_IOS.iter().zip(fx_widgets.iter()) {
            assert_eq!(fx["kind"].as_str(), Some(kind.wire_kind()));
        }
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m9_fixtures/shell_integrations_contract_reference.json"
        );
    }
    assert_eq!(
        WidgetKind::ALL_IOS
            .iter()
            .filter(|k| k.is_android_glance())
            .count(),
        ANDROID_GLANCE_WIDGET_COUNT
    );
    assert_eq!(
        WidgetKind::ALL_IOS
            .iter()
            .filter(|k| k.is_configurable())
            .count(),
        ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT
    );
    assert!(!WidgetKind::ListeningAccessory.is_android_glance());
    assert!(!WidgetKind::VerseOfTheDayAccessory.is_android_glance());

    let now_ms = 1_796_994_000_000i64; // 2026-12-11
    let morning_time = make_time(2026, 12, 11, 6, 8, 30);
    let input = sample_widget_bundle_input(now_ms, &morning_time.date_ymd());
    let bundle = build_complete_widget_bundle(&input, &morning_time)?;

    let report = validate_widget_snapshot_coverage(&bundle);
    assert!(
        report.is_complete(),
        "widget coverage report failed: {:?}",
        report.errors
    );
    assert_eq!(report.ios_widget_kinds_covered.len(), 14);
    assert_eq!(report.android_glance_kinds_covered.len(), 12);
    assert_eq!(report.android_configure_activities_covered.len(), 5);
    assert_eq!(report.control_widgets_covered.len(), 2);
    assert_eq!(report.live_activities_covered.len(), 2);

    // Snapshot & catalog content checks.
    assert_eq!(bundle.snapshot.version, 1);
    assert_eq!(bundle.content.version, 1);
    assert_eq!(bundle.catalog.version, 1);
    assert_eq!(
        bundle
            .catalog
            .adhkar
            .iter()
            .map(|d| d.id.as_str())
            .collect::<Vec<_>>(),
        vec!["91", "96"]
    );
    assert_eq!(bundle.snapshot.tasbeeh.get("91").map(|e| e.count), Some(27));
    assert_eq!(
        bundle.snapshot.last_read.as_ref().map(|lr| lr.page),
        Some(293)
    );
    assert_eq!(
        bundle.snapshot.last_read.as_ref().map(|lr| lr.surah_id),
        Some(18)
    );
    assert_eq!(bundle.content.download_count, 1);
    assert_eq!(bundle.content.playlists.len(), 1);
    assert_eq!(bundle.content.spotlight.len(), 3);
    assert_eq!(
        bundle.controls.play_surah_control.surah_id,
        CONTROL_WIDGET_FALLBACK_SURAH_ID
    );
    assert!(bundle.controls.playback_control.is_playing);
    assert!(bundle.controls.playback_control.has_track);

    // Live Activities wall-clock progress math & 60-char preview invariant.
    let np_la = bundle
        .live_activities
        .now_playing
        .as_ref()
        .ok_or("missing now_playing live activity")?;
    assert_eq!(np_la.deep_link, "bayaan://player");
    assert_eq!(activity_wall_start_ms(np_la), (now_ms as f64) - 120_000.0);
    assert_eq!(activity_wall_end_ms(np_la), (now_ms as f64) + 1_680_000.0);
    let adhkar_la = bundle
        .live_activities
        .adhkar_session
        .as_ref()
        .ok_or("missing adhkar live activity")?;
    assert_eq!(adhkar_la.deep_link, "bayaan://adhkar-playing");
    assert!(adhkar_la.preview.chars().count() <= 60);

    // Reload cascades match contract.
    let (cascaded_widgets, cascaded_controls) =
        expand_widget_reload_cascades(&[WidgetKind::ContinueListening, WidgetKind::AyahOfTheDay]);
    assert!(cascaded_widgets.contains(&WidgetKind::ListeningAccessory));
    assert!(cascaded_widgets.contains(&WidgetKind::VerseOfTheDayAccessory));
    assert_eq!(cascaded_controls, vec![ControlWidgetKind::PlaybackControl]);

    // Artwork filenames & metadata checks.
    assert_eq!(
        widget_reciter_artwork_filename("rec/1:2"),
        "reciter-rec_1_2.jpg"
    );
    assert_eq!(widget_surah_artwork_filename(18), "surah-18.jpg");
    assert_eq!(WIDGET_MAX_REQUESTED_RECITERS, 50);
    assert_eq!(
        ControlWidgetKind::PlaybackControl.wire_kind(),
        "PlaybackControl"
    );
    assert_eq!(
        ControlWidgetKind::PlaySurahControl.wire_kind(),
        "PlaySurahControl"
    );
    assert_eq!(
        LiveActivityKind::NowPlaying.wire_kind(),
        "NowPlayingLiveActivity"
    );
    assert_eq!(
        LiveActivityKind::AdhkarSession.wire_kind(),
        "AdhkarSessionLiveActivity"
    );
    Ok(())
}

#[test]
fn situational_widget_selection_is_deterministic_across_all_time_windows() -> TestResult {
    // Ayah of the Day rotates deterministically across days.
    let day1 = make_time(2026, 12, 11, 6, 9, 0);
    let day2 = make_time(2026, 12, 12, 7, 9, 0);
    let pool = [
        StaticAyahEntry {
            key: "1:2".to_owned(),
            surah_id: 1,
            ayah: 2,
            surah_name: "Al-Fatihah".to_owned(),
            arabic: "a".to_owned(),
            translation: "t".to_owned(),
        },
        StaticAyahEntry {
            key: "2:152".to_owned(),
            surah_id: 2,
            ayah: 152,
            surah_name: "Al-Baqarah".to_owned(),
            arabic: "b".to_owned(),
            translation: "t".to_owned(),
        },
        StaticAyahEntry {
            key: "94:6".to_owned(),
            surah_id: 94,
            ayah: 6,
            surah_name: "Ash-Sharh".to_owned(),
            arabic: "c".to_owned(),
            translation: "t".to_owned(),
        },
    ];
    let i1 = ayah_of_the_day_index(&day1, pool.len()).ok_or("missing idx1")?;
    let i2 = ayah_of_the_day_index(&day2, pool.len()).ok_or("missing idx2")?;
    assert_eq!((i1 + 1) % pool.len(), i2);
    assert!(ayah_of_the_day_index(&day1, 0).is_none());

    // Surah of the Day deterministic in 1..=114.
    let sotd1 = widget_surah_of_the_day(&day1);
    let sotd2 = widget_surah_of_the_day(&day2);
    assert!((1..=114).contains(&sotd1));
    assert_eq!((sotd1 % 114) + 1, sotd2);

    // BayaanNow modes & relevance across every window.
    let t_morning = make_time(2026, 12, 11, 6, 7, 0);
    let t_midday = make_time(2026, 12, 11, 6, 13, 0);
    let t_evening = make_time(2026, 12, 11, 6, 17, 0);
    let t_night = make_time(2026, 12, 11, 6, 22, 30);
    let t_after_midnight = make_time(2026, 12, 12, 7, 2, 15);

    assert_eq!(
        select_widget_bayaan_now_mode(&t_morning, true, true, true),
        WidgetBayaanNowMode::Listening
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::Listening, true),
        1.0
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_morning, false, true, true),
        WidgetBayaanNowMode::MorningAdhkar
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::MorningAdhkar, false),
        0.7
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_midday, false, true, true),
        WidgetBayaanNowMode::Listening
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::Listening, false),
        0.2
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_evening, false, true, true),
        WidgetBayaanNowMode::EveningAdhkar
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_night, false, true, true),
        WidgetBayaanNowMode::Bedtime
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::Bedtime, false),
        0.6
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_after_midnight, false, true, true),
        WidgetBayaanNowMode::Bedtime
    );
    // Disabled feature flags fall back to Listening.
    assert_eq!(
        select_widget_bayaan_now_mode(&t_morning, false, false, true),
        WidgetBayaanNowMode::Listening
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_night, false, true, false),
        WidgetBayaanNowMode::Listening
    );

    // Bedtime & Adhkar widget relevance + period + -4h shifted session day across midnight.
    assert_eq!(widget_bedtime_relevance(22), 0.6);
    assert_eq!(widget_bedtime_relevance(3), 0.6);
    assert_eq!(widget_bedtime_relevance(14), 0.1);
    assert_eq!(widget_adhkar_relevance(6), 0.7);
    assert_eq!(widget_adhkar_relevance(17), 0.7);
    assert_eq!(widget_adhkar_relevance(13), 0.2);
    assert_eq!(
        widget_adhkar_period_for_hour(4),
        WidgetAdhkarPeriodKind::Morning
    );
    assert_eq!(
        widget_adhkar_period_for_hour(11),
        WidgetAdhkarPeriodKind::Morning
    );
    assert_eq!(
        widget_adhkar_period_for_hour(12),
        WidgetAdhkarPeriodKind::Evening
    );
    assert_eq!(
        widget_adhkar_period_for_hour(2),
        WidgetAdhkarPeriodKind::Evening
    );
    assert_eq!(WidgetAdhkarPeriodKind::Morning.title_en(), "Morning Adhkar");
    assert_eq!(WidgetAdhkarPeriodKind::Evening.title_en(), "Evening Adhkar");
    assert_eq!(adhkar_session_day(&t_after_midnight), "2026-12-11");
    assert_eq!(adhkar_session_day(&t_morning), "2026-12-11");
    assert_eq!(next_widget_context_boundary_minutes(0.0), 240);
    assert_eq!(next_widget_context_boundary_minutes(1260.0), 1440);

    // Adhkar widget session reducer & completion event (emitted once).
    let repeats = vec![2u32, 1];
    let ids = vec!["75".to_owned(), "76".to_owned()];
    let s0 = fresh_widget_adhkar_session(WidgetAdhkarPeriodKind::Morning, "2026-12-11", &repeats);
    assert_eq!(
        widget_adhkar_session_deep_link("morning-adhkar", &s0, &ids),
        "bayaan://adhkar/morning-adhkar"
    );
    let (s1, c1) = reduce_widget_adhkar_session(
        &s0,
        WidgetAdhkarSessionAction::Count,
        &repeats,
        "morning-adhkar",
        1_000,
    );
    assert!(c1.is_none());
    assert_eq!(s1.index, 0);
    assert_eq!(s1.remaining, 1);

    let (s2, c2) = reduce_widget_adhkar_session(
        &s1,
        WidgetAdhkarSessionAction::Count,
        &repeats,
        "morning-adhkar",
        2_000,
    );
    assert!(c2.is_none());
    assert_eq!(s2.index, 1);
    assert_eq!(
        widget_adhkar_session_deep_link("morning-adhkar", &s2, &ids),
        "bayaan://adhkar/morning-adhkar?dhikr=76"
    );

    let (s3, c3) = reduce_widget_adhkar_session(
        &s2,
        WidgetAdhkarSessionAction::Next,
        &repeats,
        "morning-adhkar",
        5_000,
    );
    assert!(s3.completed);
    let completion = c3.ok_or("expected completion event")?;
    assert_eq!(completion.category, "morning-adhkar");
    assert_eq!(completion.duration_ms, 4_000);
    assert_eq!(completion.dhikr_count, 2);

    // Further actions after completion do not re-emit; Restart resets cleanly.
    let (_, c4) = reduce_widget_adhkar_session(
        &s3,
        WidgetAdhkarSessionAction::Count,
        &repeats,
        "morning-adhkar",
        6_000,
    );
    assert!(c4.is_none());
    let (s_restart, _) = reduce_widget_adhkar_session(
        &s3,
        WidgetAdhkarSessionAction::Restart,
        &repeats,
        "morning-adhkar",
        7_000,
    );
    assert!(!s_restart.completed);
    assert_eq!(s_restart.index, 0);
    assert_eq!(
        resolve_widget_adhkar_session(
            Some(&s2),
            WidgetAdhkarPeriodKind::Morning,
            "2026-12-12",
            &repeats
        )
        .index,
        0
    );

    // Resolvers: PinnedReciter, RecentlyPlayed, LibraryShelf.
    let now_ms = 1_796_994_000_000i64;
    let mut empty_input = sample_widget_bundle_input(now_ms, "2026-12-11");
    empty_input.recent_tracks.clear();
    empty_input.queue_tracks.clear();
    let empty_bundle = build_complete_widget_bundle(&empty_input, &day1)?;
    let rec_shelf = resolve_recently_played_shelf(Some(&empty_bundle.snapshot), 4);
    assert!(rec_shelf.is_suggestion);
    assert_eq!(
        rec_shelf
            .tracks
            .iter()
            .map(|t| t.surah_id)
            .collect::<Vec<_>>(),
        vec![1, 18, 36, 67]
    );
    assert_eq!(empty_bundle.snapshot.up_next.len(), 1); // Surah of the Day fallback!

    assert_eq!(
        resolve_pinned_reciter(
            Some("unknown-id"),
            Some(&empty_bundle.catalog),
            Some(&empty_bundle.snapshot)
        ),
        PinnedReciterWidgetState::Unavailable
    );
    assert_eq!(
        resolve_pinned_reciter(None, None, None),
        PinnedReciterWidgetState::Unset
    );
    assert!(matches!(
        resolve_pinned_reciter(
            Some("rec-mishary"),
            Some(&empty_bundle.catalog),
            Some(&empty_bundle.snapshot)
        ),
        PinnedReciterWidgetState::Ready { ref rows, .. } if rows.len() == 3
    ));

    assert!(matches!(
        resolve_library_shelf(None, Some(&empty_bundle.content)),
        LibraryShelfWidgetState::Downloads { count: 1, .. }
    ));
    assert!(matches!(
        resolve_library_shelf(Some("playlist:pl-friday"), Some(&empty_bundle.content)),
        LibraryShelfWidgetState::Playlist { .. }
    ));
    assert!(matches!(
        resolve_library_shelf(Some("playlist:deleted"), Some(&empty_bundle.content)),
        LibraryShelfWidgetState::PlaylistUnavailable { .. }
    ));
    assert!(matches!(
        resolve_library_shelf(None, None),
        LibraryShelfWidgetState::NoContent { .. }
    ));

    assert_eq!(WIDGET_BEDTIME_DEFAULT_SURAH_ID, 67);
    assert_eq!(WIDGET_BEDTIME_DEFAULT_SLEEP_MINUTES, 30);
    assert_eq!(WIDGET_QUICK_SURAH_DEFAULTS, [18, 36, 67, 56]);
    Ok(())
}

#[test]
fn real_widget_ayat_json_and_full_snapshot_json_roundtrip() -> TestResult {
    // Validate against real production targets/widgets/ayat.json if available in develop-ref.
    if let Some(ayat_path) = develop_ref_root()
        .map(|r| r.join("targets/widgets/ayat.json"))
        .filter(|p| p.is_file())
    {
        let raw = std::fs::read_to_string(&ayat_path)?;
        let ayat: Vec<StaticAyahEntry> = serde_json::from_str(&raw)?;
        assert!(ayat.len() >= 100);
        let t = make_time(2026, 12, 11, 6, 9, 0);
        let idx = ayah_of_the_day_index(&t, ayat.len()).ok_or("missing real ayat index")?;
        let chosen = &ayat[idx];
        assert!((1..=114).contains(&chosen.surah_id));
        assert!(chosen.ayah >= 1);
        let link = format!("bayaan://quran/{}?ayah={}", chosen.surah_id, chosen.ayah);
        let parsed = parse_deep_link(&link)?;
        assert_eq!(
            parsed.route,
            DeepLinkRoute::QuranSurah {
                surah: chosen.surah_id,
                ayah: Some(chosen.ayah),
                rewayah: None,
                theme: None,
            }
        );
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): develop-ref/targets/widgets/ayat.json"
        );
    }

    // Full JSON round-trip of CompleteWidgetBundleSnapshot & CarSnapshotDocument.
    let now_ms = 1_796_994_000_000i64;
    let time = make_time(2026, 12, 11, 6, 9, 0);
    let w_input = sample_widget_bundle_input(now_ms, &time.date_ymd());
    let w_bundle = build_complete_widget_bundle(&w_input, &time)?;
    let w_json = serde_json::to_string(&w_bundle)?;
    let w_decoded: widget_car_planner::CompleteWidgetBundleSnapshot =
        serde_json::from_str(&w_json)?;
    assert_eq!(w_decoded.snapshot.version, 1);
    assert_eq!(w_decoded.content.version, 1);
    assert_eq!(w_decoded.catalog.version, 1);

    let car_input = CarSnapshotInput {
        now_unix_ms: now_ms,
        reciters: vec![sample_reciter("rec-mishary", "Mishary Alafasi", true, true)],
        default_reciter_id: Some("rec-mishary".to_owned()),
        uploads_enabled: true,
        ..CarSnapshotInput::default()
    };
    let car_snap = build_car_snapshot(&car_input, &time)?;
    let car_json = serde_json::to_string(&car_snap)?;
    let car_decoded: widget_car_planner::CarSnapshotDocument = serde_json::from_str(&car_json)?;
    assert_eq!(car_decoded.surah_artwork_base, CAR_SURAH_ARTWORK_BASE);
    assert_eq!(car_decoded.tabs.len(), 4);
    Ok(())
}
