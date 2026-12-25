// @ai-generated
//! What the widgets send back to the app.

use super::*;

#[test]
fn widget_commands_parse_from_json_and_uris_and_deduplicate_queue() -> TestResult {
    // All 7 widget command variants via JSON & URI round-trip.
    let commands = vec![
        (
            r#"{"type":"setPlayback","playing":true}"#,
            WidgetCommand::SetPlayback { playing: true },
        ),
        (
            r#"{"type":"playTrack","surahId":18,"reciterId":"rec-mishary","rewayatId":"rw-1","ayah":10}"#,
            WidgetCommand::PlayTrack {
                surah_id: 18,
                reciter_id: Some("rec-mishary".to_owned()),
                rewayat_id: Some("rw-1".to_owned()),
                ayah: Some(10),
            },
        ),
        (
            r#"{"type":"playReciter","reciterId":"rec-mishary"}"#,
            WidgetCommand::PlayReciter {
                reciter_id: "rec-mishary".to_owned(),
            },
        ),
        (
            r#"{"type":"playPlaylist","playlistId":"pl-1","itemId":"item-2"}"#,
            WidgetCommand::PlayPlaylist {
                playlist_id: "pl-1".to_owned(),
                item_id: Some("item-2".to_owned()),
            },
        ),
        (
            r#"{"type":"startBedtime","surahId":67,"reciterId":null,"sleepMinutes":30,"ambient":"rain"}"#,
            WidgetCommand::StartBedtime {
                surah_id: 67,
                reciter_id: None,
                sleep_minutes: 30,
                ambient: Some(WidgetAmbientSound::Rain),
            },
        ),
        (
            r#"{"type":"playAdhkar","superId":"morning-adhkar","dhikrId":"75"}"#,
            WidgetCommand::PlayAdhkar {
                super_id: "morning-adhkar".to_owned(),
                dhikr_id: Some("75".to_owned()),
            },
        ),
        (
            r#"{"type":"setAdhkarPlayback","playing":false}"#,
            WidgetCommand::SetAdhkarPlayback { playing: false },
        ),
    ];

    for (raw_json, expected) in &commands {
        let parsed = parse_widget_command(raw_json)?;
        assert_eq!(&parsed, expected);
        assert_eq!(
            parsed.is_play_command(),
            !matches!(
                parsed,
                WidgetCommand::SetPlayback { .. } | WidgetCommand::SetAdhkarPlayback { .. }
            )
        );

        let uri = build_deep_link_url(&DeepLinkRoute::WidgetAction {
            command: parsed.clone(),
        });
        let from_uri = parse_widget_command(&uri)?;
        assert_eq!(&from_uri, expected);

        let via_deep_link = parse_deep_link(&uri)?;
        assert_eq!(via_deep_link.pattern, DeepLinkPatternKind::WidgetAction);
        assert_eq!(
            via_deep_link.route,
            DeepLinkRoute::WidgetAction {
                command: expected.clone()
            }
        );
    }

    // Invalid widget commands rejected.
    assert!(parse_widget_command(r#"{"type":"playTrack","surahId":115}"#).is_err());
    assert!(
        parse_widget_command(r#"{"type":"startBedtime","surahId":67,"sleepMinutes":241}"#).is_err()
    );
    assert!(
        parse_widget_command(
            r#"{"type":"startBedtime","surahId":67,"sleepMinutes":30,"ambient":"disco"}"#
        )
        .is_err()
    );
    assert!(parse_widget_command(r#"{"type":"playReciter","reciterId":""}"#).is_err());

    // Queue drain: stale entries dropped, watermark advances across stale entries,
    // last play wins, and setPlayback / setAdhkarPlayback kept only if newer than last play.
    let now = 1_000_000i64;
    let queue_json = format!(
        r#"[
            {{"enqueuedAt": {}, "command": {{"type":"playTrack","surahId":1,"reciterId":null,"rewayatId":null,"ayah":null}}}},
            {{"enqueuedAt": {}, "command": {{"type":"setPlayback","playing":false}}}},
            {{"enqueuedAt": {}, "command": {{"type":"playTrack","surahId":18,"reciterId":"rec-mishary","rewayatId":null,"ayah":null}}}},
            {{"enqueuedAt": {}, "command": {{"type":"setAdhkarPlayback","playing":true}}}},
            {{"enqueuedAt": {}, "command": {{"type":"setPlayback","playing":false}}}},
            {{"enqueuedAt": {}, "command": {{"type":"unknownJunk"}}}}
        ]"#,
        now - 120_000, // stale (>60s)
        now - 20_000,  // superseded by later playTrack
        now - 10_000,  // last play
        now - 5_000,   // newer adhkar set -> kept
        now - 1_000,   // newer main set -> kept
        now - 500      // malformed -> skipped lossily
    );

    let parsed_queue = parse_queued_widget_commands(&queue_json);
    assert_eq!(parsed_queue.len(), 5);
    let fresh = select_fresh_widget_commands(&parsed_queue, now, WIDGET_COMMAND_MAX_AGE_MS);
    assert_eq!(fresh.len(), 3);
    assert!(matches!(
        fresh[0],
        WidgetCommand::PlayTrack { surah_id: 18, .. }
    ));
    assert_eq!(fresh[1], WidgetCommand::SetAdhkarPlayback { playing: true });
    assert_eq!(fresh[2], WidgetCommand::SetPlayback { playing: false });

    let drain = plan_widget_command_drain(&queue_json, now, WIDGET_COMMAND_MAX_AGE_MS);
    assert_eq!(drain.commands, fresh);
    assert_eq!(drain.handled_through_ms, now - 1_000);
    assert_eq!(drain.stale_dropped, 1);
    assert!(drain.force_continue_listening_reload);

    // Even when ONLY stale commands exist, handled_through_ms advances so waiting intents release.
    let stale_only = vec![QueuedWidgetCommand {
        command: WidgetCommand::SetPlayback { playing: true },
        enqueued_at: now - 90_000,
    }];
    let stale_json = serde_json::to_string(&stale_only)?;
    let stale_drain = plan_widget_command_drain(&stale_json, now, WIDGET_COMMAND_MAX_AGE_MS);
    assert!(stale_drain.commands.is_empty());
    assert_eq!(stale_drain.handled_through_ms, now - 90_000);
    assert_eq!(stale_drain.stale_dropped, 1);
    assert!(!stale_drain.force_continue_listening_reload);

    // Playlist item rotation helper matches contentCommands.ts.
    let entries = vec![
        ("a".to_owned(), 1u16),
        ("b".to_owned(), 18),
        ("c".to_owned(), 36),
    ];
    assert_eq!(rotate_playlist_items(&entries, Some("b")), vec![18, 36, 1]);
    assert_eq!(rotate_playlist_items(&entries, None), vec![1, 18, 36]);
    assert_eq!(
        rotate_playlist_items(&entries, Some("missing")),
        vec![1, 18, 36]
    );

    Ok(())
}

#[test]
fn drain_pending_widget_tasbeeh_reconciles_resets_stale_days_and_legacy_payloads() -> TestResult {
    let user_db = UserDb::open_in_memory()?;
    let today = make_time(2026, 12, 11, 6, 10, 0);
    let today_ymd = today.date_ymd();
    let now_ms = 1_796_994_000_000i64;

    // Seed an existing count of 15 for dhikr "91" today.
    let _ = user_db.set_tasbih_count("91", &today_ymd, 15, 100, now_ms - 10_000)?;

    // Build pending queue with:
    // - stale entry from yesterday (must be dropped)
    // - 2 taps on "91", then reset=true on "91", then 4 taps on "91" -> final count must be 4!
    // - 3 taps on "96" -> final count must be 3!
    let mut pending = vec![PendingTasbeehEntry {
        dhikr_id: "91".to_owned(),
        count: 9,
        day: Some("2026-12-10".to_owned()),
        reset: false,
        target_count: None,
    }];
    pending = append_pending_tasbeeh(&pending, "91", &today_ymd, false);
    pending = append_pending_tasbeeh(&pending, "91", &today_ymd, false);
    assert_eq!(pending.len(), 1); // yesterday dropped, two taps coalesced into count=2
    assert_eq!(pending[0].count, 2);
    pending = append_pending_tasbeeh(&pending, "91", &today_ymd, true);
    for _ in 0..4 {
        pending = append_pending_tasbeeh(&pending, "91", &today_ymd, false);
    }
    for _ in 0..3 {
        pending = append_pending_tasbeeh(&pending, "96", &today_ymd, false);
    }

    // Optimistic display count before drain must already show 4 for "91".
    let snap_entry = WidgetTasbeehEntry {
        count: 15,
        target: 100,
        day: today_ymd.clone(),
    };
    assert_eq!(
        tasbeeh_display_count(Some(&snap_entry), &pending, "91", &today_ymd),
        4
    );

    // Inject a stale entry into the wire JSON to verify reconcile drops it too.
    let mut wire = pending;
    wire.push(PendingTasbeehEntry {
        dhikr_id: "91".to_owned(),
        count: 50,
        day: Some("2026-12-09".to_owned()),
        reset: false,
        target_count: None,
    });
    let json = serde_json::to_string(&wire)?;

    let mut targets = BTreeMap::new();
    targets.insert("91".to_owned(), 100);
    targets.insert("96".to_owned(), 100);

    let report =
        reconcile_pending_widget_tasbeeh_into_db(&user_db, &json, &today, now_ms, &targets)?;
    assert_eq!(report.local_ymd, "2026-12-11");
    assert_eq!(report.resets_applied, 1);
    assert_eq!(report.applied_increments, 7); // 4 on "91" + 3 on "96"
    assert_eq!(report.stale_entries_dropped, 1);

    assert_eq!(
        user_db
            .get_tasbih_progress("91", &today_ymd)?
            .map(|p| p.count),
        Some(4)
    );
    assert_eq!(
        user_db
            .get_tasbih_progress("96", &today_ymd)?
            .map(|p| p.count),
        Some(3)
    );

    // Legacy FFI object map payload also reconciles cleanly.
    let legacy_map = r#"{"96": 5, "92": {"delta": 10, "targetCount": 10}}"#;
    let legacy_entries = parse_pending_tasbeeh(legacy_map)?;
    let (legacy_ops, stale) = plan_tasbeeh_ops(&legacy_entries, &today_ymd);
    assert_eq!(stale, 0);
    assert_eq!(legacy_ops.get("96").map(|o| o.increments), Some(5));
    assert_eq!(legacy_ops.get("92").map(|o| o.increments), Some(10));

    let report2 = reconcile_pending_widget_tasbeeh_into_db(
        &user_db,
        legacy_map,
        &today,
        now_ms + 1,
        &targets,
    )?;
    assert_eq!(report2.applied_increments, 15);
    assert_eq!(
        user_db
            .get_tasbih_progress("96", &today_ymd)?
            .map(|p| p.count),
        Some(8)
    );
    assert_eq!(
        user_db
            .get_tasbih_progress("92", &today_ymd)?
            .map(|p| p.count),
        Some(10)
    );
    assert!(parse_pending_tasbeeh("{bad json").is_err());
    Ok(())
}

#[test]
fn m9_m2_widget_artwork_requests_and_pending_events_parsers() -> TestResult {
    // 1. Canonical JSON object written by WidgetStores.swift:24-33.
    let parsed = parse_widget_artwork_requests(
        r#"{"surahIds":[18,36,18,0,115],"reciterIds":["mishary","sudais","mishary","  "]}"#,
    );
    assert_eq!(parsed.surah_ids, vec![18, 36]);
    assert_eq!(
        parsed.reciter_ids,
        vec!["mishary".to_owned(), "sudais".to_owned()]
    );

    // 2. Legacy string-array fallback.
    let legacy =
        parse_widget_artwork_requests(r#"["surah-1","surah-18.jpg","reciter:husary","67"]"#);
    assert_eq!(legacy.surah_ids, vec![1, 18, 67]);
    assert_eq!(legacy.reciter_ids, vec!["husary".to_owned()]);

    // 3. Reciter cap enforced at 50.
    let many: Vec<String> = (1..=65).map(|i| format!(r#""rec-{i}""#)).collect();
    let capped = parse_widget_artwork_requests(&format!(
        r#"{{"surahIds":[],"reciterIds":[{}]}}"#,
        many.join(",")
    ));
    assert_eq!(capped.reciter_ids.len(), WIDGET_MAX_REQUESTED_RECITERS);
    assert_eq!(WIDGET_ALWAYS_CACHED_SURAHS, [1, 18, 36, 56, 67]);

    // 4. Malformed / empty input returns empty safely.
    assert_eq!(
        parse_widget_artwork_requests(""),
        WidgetArtworkRequests::default()
    );
    assert_eq!(
        parse_widget_artwork_requests("{bad"),
        WidgetArtworkRequests::default()
    );

    // 5. Pending widget events written by WidgetStores.swift:82-97.
    let events = parse_widget_pending_events(
        r#"[
            {"name":"adhkar_session_completed","props":{"period":"morning","totalCount":23},"completedAtMs":1796994000123.0},
            {"name":"  ","props":{},"completedAtMs":123},
            {"name":"tasbeeh_goal_reached","props":{"dhikrId":"subhanallah"}}
        ]"#,
    );
    assert_eq!(events.len(), 2);
    assert_eq!(events[0].name, "adhkar_session_completed");
    assert_eq!(events[0].completed_at_ms, Some(1_796_994_000_123));
    assert!(events[0].props_json.contains("\"morning\""));
    assert_eq!(events[1].name, "tasbeeh_goal_reached");
    assert_eq!(events[1].completed_at_ms, None);
    assert!(parse_widget_pending_events("not-json").is_empty());
    Ok(())
}
