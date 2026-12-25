// @ai-generated
//! Widget preferences and the iOS App Group.

use super::*;

// ── Test 5: Android IR-AND-001 Sandbox + bayaan_widgets.xml + iOS App Group 9 Keys ──

#[test]
fn android_ir_and_001_sandbox_widgets_xml_drain_and_ios_app_group_9_keys() -> TestResult {
    let Some(golden_dir) = golden_root() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): develop-ref/test-fixtures/golden"
        );
        return Ok(());
    };
    let sandbox = TempSandbox::new("android_ir_001")?;
    let files_dir = sandbox.path().join("files");
    let sqlite_dir = sandbox.path().join("databases");
    std::fs::create_dir_all(&files_dir).map_err(|e| format!("mkdir files: {e}"))?;
    std::fs::create_dir_all(&sqlite_dir).map_err(|e| format!("mkdir db: {e}"))?;

    // Copy golden v2.3.0 into Android sqlite_dir
    let golden_before = copy_golden_snapshot(&golden_dir, "v2.3.0", &sqlite_dir)?;
    let rk_path = sqlite_dir.join("RKStorage");
    {
        let conn = must_ok(Connection::open(&rk_path), "create RKStorage")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);
                 INSERT INTO catalystLocalStorage VALUES ('analytics-consent-store', '{\"state\":{\"analyticsEnabled\":true},\"version\":0}');",
            ),
            "seed RKStorage",
        )?;
    }

    let widgets_json = json!({
        "pendingTasbeeh": json!([
            { "dhikrId": "1", "count": 5, "day": "2026-10-07", "reset": false },
            { "dhikrId": "3", "count": 2, "day": "2026-10-07", "reset": true },
            { "dhikrId": "morning-adhkar:99", "count": 10, "day": "2026-10-07" }
        ]).to_string(),
        "adhkarSession": json!({
            "period": "morning",
            "day": "2026-10-07",
            "index": 4,
            "remaining": 2,
            "completed": false,
            "startedAtMs": 1_791_410_422_616_i64
        }).to_string(),
        "pendingEvents": json!([
            { "name": "widget_tasbeeh_tap", "props": { "dhikrId": "1" }, "completedAtMs": 1_791_410_422_700_i64 }
        ]).to_string(),
        "config.42": "{\"mode\":\"morning\"}",
        "config.99": "{\"surahId\":18}"
    })
    .to_string();

    // Verify `classify_widget_prefs_keys` keeps `config.<appWidgetId>` untouched!
    let (drainable, preserved_configs) = classify_widget_prefs_keys(&widgets_json);
    assert_eq!(
        drainable,
        vec![
            "adhkarSession".to_owned(),
            // @ai-start
            // `pendingEvents` is left for the live widget sync, which sends it.
            // @ai-end
            "pendingTasbeeh".to_owned()
        ]
    );
    assert_eq!(
        preserved_configs,
        vec!["config.42".to_owned(), "config.99".to_owned()]
    );

    let android_paths = AndroidMigrationPaths {
        files_dir: files_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        rk_storage_db_path: Some(rk_path.to_string_lossy().into_owned()),
        mmkv_dir: None,
        widgets_prefs_json: Some(widgets_json),
        i18n_util_prefs_json: Some(json!({ "language_preference": "ar" }).to_string()),
        current_system_locales: vec!["ar-SA".to_owned(), "en-US".to_owned()],
    };

    let mut bundle = build_android_rn_v2_bundle(&android_paths, BTreeMap::new(), 1_792_000_000_000);
    // Also attach iOS App Group 9-key payload with ShareExtension audio handoff + commandQueue TTL!
    bundle.app_group_defaults_json = Some(
        json!({
            "widgets.artworkRequests": json!({ "surahIds": [1, 18], "reciterIds": ["rec-1"] }).to_string(),
            "widgets.commandsHandledThrough": 1_791_999_990_000_i64,
            "widgets.adhkarPlaybackOverride": json!({ "isPlaying": false, "at": 1_791_999_995_000_i64 }).to_string(),
            "widgets.playbackOverride": json!({ "isPlaying": true, "at": 1_791_999_996_000_i64 }).to_string(),
            "widgets.commandQueue": json!([
                { "command": { "type": "play" }, "enqueuedAt": 1_791_999_990_000_i64 },
                { "command": { "type": "stale" }, "enqueuedAt": 1_791_000_000_000_i64 }
            ]).to_string(),
            "bayaanShareKey": json!([
                { "path": "/AppGroup/shared_1.mp3", "mimeType": "audio/mpeg", "fileName": "shared_1.mp3", "fileSize": 1024 }
            ]).to_string()
        })
        .to_string(),
    );

    let user_db = must_ok(
        UserDb::open(sandbox.path().join("android_v4.db")),
        "open db",
    )?;
    let report = must_ok(user_db.migrate_rn_v2_bundle(&bundle), "migrate android")?;

    assert_eq!(report.widget_pending_tasbeeh_drained, 3);
    // @ai-start
    assert_eq!(report.widget_pending_events_drained, 0);
    assert!(
        must_ok(
            user_db.get_preference("widgets.drained_pending_events"),
            "events stay in the live queue"
        )?
        .is_none()
    );
    // @ai-end
    assert_eq!(report.share_handoffs_imported, 1);

    // Check adhkar.db counts merged with pendingTasbeeh:
    // dhikr '1' was 33 on 2026-10-07 -> +5 = 38!
    // dhikr '3' was 7 on 2026-10-07 -> reset:true, count:2 = 2!
    // dhikr 'morning-adhkar:99' -> inserted = 10!
    let t1 = must_some(
        must_ok(user_db.get_tasbih_progress("1", "2026-10-07"), "t1")?,
        "t1 exists",
    )?;
    assert_eq!(t1.count, 38);
    let t3 = must_some(
        must_ok(user_db.get_tasbih_progress("3", "2026-10-07"), "t3")?,
        "t3 exists",
    )?;
    assert_eq!(t3.count, 2);
    let t99 = must_some(
        must_ok(
            user_db.get_tasbih_progress("morning-adhkar:99", "2026-10-07"),
            "t99",
        )?,
        "t99 exists",
    )?;
    assert_eq!(t99.count, 10);

    // Check `config.42` / `config.99` were NOT touched/imported into user_preferences
    assert!(must_ok(user_db.get_preference("config.42"), "cfg42")?.is_none());
    assert!(must_ok(user_db.get_preference("config.99"), "cfg99")?.is_none());

    // Check fresh commandQueue kept ONLY the <=60s command and dropped the stale one!
    let cq_raw = must_some(
        must_ok(user_db.get_preference("widgets.commandQueue"), "cq")?,
        "cq present",
    )?;
    let cq: Vec<Value> = must_ok(serde_json::from_str(&cq_raw), "parse cq")?;
    assert_eq!(cq.len(), 1);
    assert_eq!(cq[0]["command"]["type"], "play");

    // Check Android i18n_util fallback & system locales
    assert_eq!(
        must_ok(user_db.get_preference("i18n.language_preference"), "lang")?.as_deref(),
        Some("\"ar\"")
    );

    // Re-running migration MUST NOT double-count pendingTasbeeh (38 stays 38)!
    let report2 = must_ok(user_db.migrate_rn_v2_bundle(&bundle), "migrate android 2nd")?;
    assert_eq!(report2, RnV2FullMigrationReport::default());
    let t1_after = must_some(
        must_ok(user_db.get_tasbih_progress("1", "2026-10-07"), "t1 after")?,
        "t1 exists after",
    )?;
    assert_eq!(t1_after.count, 38);

    // Verify PASS + byte-identical golden files!
    let verify = must_ok(user_db.verify_rn_v2_migration(&bundle), "verify android")?;
    assert!(
        verify.passed,
        "android verify failed: {:?}",
        verify.mismatches
    );
    for (db_name, sha_before) in golden_before {
        assert_eq!(sha256_file(&sqlite_dir.join(&db_name))?, sha_before);
    }

    // Verify analytics consent = false suppresses pendingEvents drain!
    let opt_out_db = must_ok(UserDb::open_in_memory(), "opt out db")?;
    let mut opt_out_kv = BTreeMap::new();
    opt_out_kv.insert(
        "analytics-consent-store".to_owned(),
        json!({ "state": { "analyticsEnabled": false }, "version": 0 }).to_string(),
    );
    let opt_out_bundle = RnV2MigrationBundle {
        async_storage_kv: opt_out_kv,
        widgets_prefs_json: Some(
            json!({
                "pendingEvents": [{ "name": "tap", "props": {}, "completedAtMs": 1_792_000_000_000_i64 }]
            })
            .to_string(),
        ),
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };
    let opt_out_rep = must_ok(opt_out_db.migrate_rn_v2_bundle(&opt_out_bundle), "opt out")?;
    assert_eq!(opt_out_rep.widget_pending_events_drained, 0);
    assert!(
        must_ok(
            opt_out_db.get_preference("widgets.drained_pending_events"),
            "no events"
        )?
        .is_none()
    );

    Ok(())
}

// ── Test 9: Stage 9 Crash-Resume pendingTasbeeh Anti-Double-Count + Legacy Schema Parity ──

#[test]
fn stage9_crash_resume_with_mutated_widget_keys_never_double_counts_and_legacy_schemas_migrate()
-> TestResult {
    let sandbox = TempSandbox::new("m10_r1_remediation_db")?;

    // 1. Seed adhkar.db with partial count (5 out of 33) -> MUST NOT stamp completed = true!
    let adhkar_db_path = sandbox.path().join("adhkar.db");
    {
        let conn = must_ok(Connection::open(&adhkar_db_path), "open adhkar.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER);
                 CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER NOT NULL, last_updated INTEGER);
                 INSERT INTO dhikr_favorites VALUES ('1', 1760000000000);
                 INSERT INTO dhikr_counts VALUES ('morning:1', 5, 1760000000000);",
            ),
            "seed adhkar.db",
        )?;
    }

    // 2. Test MAJOR-4: crash after Stage 9 (before Stage 10), then mutate BOTH unrelated widget keys
    //    (`config.42`, `widgets.adhkarSession`) AND another queue (`widgets.pendingEvents`), then resume!
    let mut bundle_pass1 = RnV2MigrationBundle {
        adhkar_db: Some(adhkar_db_path.clone()),
        app_group_defaults_json: Some(
            json!({
                "widgets.pendingTasbeeh": [
                    { "dhikrId": "subhanallah", "count": 7, "day": "2026-12-12", "reset": false }
                ],
                "widgets.adhkarSession": { "period": "morning", "index": 1 },
                "widgets.pendingEvents": [
                    { "name": "tap", "props": {}, "completedAtMs": 1_760_000_001_000_i64 }
                ]
            })
            .to_string(),
        ),
        widgets_prefs_json: Some(
            json!({
                "pendingTasbeeh": [
                    { "dhikrId": "alhamdulillah", "count": 11, "day": "2026-12-12", "reset": false }
                ],
                "config.42": { "reciterId": "initial-reciter", "theme": "light" }
            })
            .to_string(),
        ),
        migrated_at_ms: 1_760_000_100_000,
        ..Default::default()
    };

    // Add MINOR-1 legacy mushaf-settings v1 (uthmaniFont: 'v1' -> dk_v1),
    // MINOR-3 empty khatmah (`surahsCompleted: []` -> current_page == 1),
    // MAJOR-2 timing-set-rewayah single JSON map, analytics:daily reading/listening projection,
    // and RN `adhkar-session-v1` SavedSession normalization!
    bundle_pass1.async_storage_kv.insert(
        "mushaf-settings".to_owned(),
        json!({
            "state": {
                "arabicFontFamily": "Indopak",
                "uthmaniFont": "v1"
            },
            "version": 2
        })
        .to_string(),
    );
    bundle_pass1.async_storage_kv.insert(
        "adhkar-session-v1".to_owned(),
        json!({
            "listId": "morning-adhkar",
            "listTitle": "Morning Adhkar",
            "mode": "all",
            "loop": true,
            "dhikrId": "1",
            "positionSec": 6.5,
            "durationSec": 20.0,
            "lastActiveAt": 1_760_000_050_000_i64
        })
        .to_string(),
    );
    bundle_pass1.mmkv_values.insert(
        "analytics-aggregation".to_owned(),
        BTreeMap::from([
            (
                "analytics:khatmah:current".to_owned(),
                json!({
                    "id": "khatmah-empty-1",
                    "startedAt": "2026-12-01T00:00:00.000Z",
                    "surahsCompleted": []
                })
                .to_string()
                .into(),
            ),
            (
                "analytics:daily:2026-12-12".to_owned(),
                json!({
                    "date": "2026-12-12",
                    "listeningMs": 48_000,
                    "pagesRead": 4,
                    "pagesOpened": 6,
                    "reciters": {}
                }),
            ),
        ]),
    );
    bundle_pass1.mmkv_values.insert(
        "timing-set-rewayah".to_owned(),
        BTreeMap::from([
            ("rw-warsh-1".to_owned(), json!("warsh")),
            ("rw-shubah-1".to_owned(), json!("shouba")),
        ]),
    );

    let db_path = sandbox.path().join("stage9_resume.db");
    let db = must_ok(UserDb::open(&db_path), "open stage9 db")?;

    // Pass 1: Cancel right AFTER Stage 9 (completed_stages == 9, BEFORE Stage 10 Finalize!)
    let cancel = AtomicBool::new(false);
    let err = db.migrate_rn_v2_bundle_with_options(&bundle_pass1, Some(&cancel), |upd| {
        if upd.completed_stages == 9 {
            cancel.store(true, Ordering::SeqCst);
        }
    });
    assert!(
        matches!(err, Err(bayaan_models::BayaanError::Cancelled)),
        "expected cancellation before stage 10, got: {err:?}"
    );
    assert!(!must_ok(
        db.is_full_v2_migration_completed(),
        "not finished"
    )?);
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("subhanallah", "2026-12-12"),
                "ios tasbeeh"
            )?,
            "ios tasbeeh row"
        )?
        .count,
        7
    );
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("alhamdulillah", "2026-12-12"),
                "android tasbeeh"
            )?,
            "android tasbeeh row"
        )?
        .count,
        11
    );

    // Pass 2: Simulate widget mutations BEFORE resume (mutate `config.42`, `widgets.adhkarSession`,
    // AND even add a new pendingEvent so Stage 9's journal checksum changes and re-runs!)
    let mut bundle_pass2 = bundle_pass1.clone();
    bundle_pass2.app_group_defaults_json = Some(
        json!({
            "widgets.pendingTasbeeh": [
                { "dhikrId": "subhanallah", "count": 7, "day": "2026-12-12", "reset": false }
            ],
            "widgets.adhkarSession": { "period": "evening", "index": 4 },
            "widgets.pendingEvents": [
                { "name": "tap", "props": {}, "completedAtMs": 1_760_000_001_000_i64 },
                { "name": "tap2", "props": {}, "completedAtMs": 1_760_000_002_000_i64 }
            ]
        })
        .to_string(),
    );
    bundle_pass2.widgets_prefs_json = Some(
        json!({
            "pendingTasbeeh": [
                { "dhikrId": "alhamdulillah", "count": 11, "day": "2026-12-12", "reset": false }
            ],
            "config.42": { "reciterId": "updated-reciter", "theme": "dark" }
        })
        .to_string(),
    );

    let rep2 = must_ok(db.migrate_rn_v2_bundle(&bundle_pass2), "resume pass 2")?;
    assert_eq!(rep2.widget_pending_tasbeeh_drained, 0);
    assert!(must_ok(
        db.is_full_v2_migration_completed(),
        "finished after pass 2"
    )?);

    // CRITICAL MAJOR-4 ASSERTION: counts MUST remain 7 and 11 (NEVER doubled to 14 / 22)!
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("subhanallah", "2026-12-12"),
                "ios tasbeeh after"
            )?,
            "ios tasbeeh row after"
        )?
        .count,
        7
    );
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("alhamdulillah", "2026-12-12"),
                "android tasbeeh after"
            )?,
            "android tasbeeh row after"
        )?
        .count,
        11
    );

    // MINOR-2: partial dhikr count (5) is NOT prematurely marked completed = true!
    let morning_1 = must_some(
        must_ok(
            db.get_tasbih_progress("morning:1", "2025-10-09"),
            "morning:1",
        )?,
        "morning:1 row",
    )?;
    assert_eq!(morning_1.count, 5);
    assert!(!morning_1.completed);

    // MINOR-1: v2 `uthmaniFont: "v1"` derived `mushafRenderer = "dk_v1"`, `Indopak` -> `Uthmani`
    assert_eq!(
        must_ok(db.get_preference("mushaf.mushafRenderer"), "v2 renderer")?.as_deref(),
        Some("\"dk_v1\"")
    );
    assert_eq!(
        must_ok(db.get_preference("mushaf.arabicFontFamily"), "v2 family")?.as_deref(),
        Some("\"Uthmani\"")
    );

    // MINOR-1b: v15 `qcf_v2` restores `showTajweed = true` (v19) and `showRewayahDiffs = true` (v21)
    let qcf_db = must_ok(UserDb::open_in_memory(), "qcf v15 db")?;
    let mut qcf_bundle = RnV2MigrationBundle {
        migrated_at_ms: 1_760_000_200_000,
        ..Default::default()
    };
    qcf_bundle.async_storage_kv.insert(
        "mushaf-settings".to_owned(),
        json!({
            "state": {
                "mushafRenderer": "qcf_v2",
                "showTajweed": false,
                "showRewayahDiffs": false,
                "rewayah": "warsh"
            },
            "version": 15
        })
        .to_string(),
    );
    must_ok(qcf_db.migrate_rn_v2_bundle(&qcf_bundle), "migrate qcf v15")?;
    assert_eq!(
        must_ok(qcf_db.get_preference("mushaf.showTajweed"), "qcf tajweed")?.as_deref(),
        Some("true")
    );
    assert_eq!(
        must_ok(
            qcf_db.get_preference("mushaf.showRewayahDiffs"),
            "qcf diffs"
        )?
        .as_deref(),
        Some("true")
    );

    // MINOR-3: empty khatmah_plans has current_page == 1 (matching start_page == 1, never 0!)
    let plans = must_ok(db.list_khatmah_plans(false), "khatmah plans")?;
    assert_eq!(plans.len(), 1);
    assert_eq!(plans[0].start_page, 1);
    assert_eq!(plans[0].current_page, 1);

    // MAJOR-2: `timing-set-rewayah` single JSON map + `analytics:daily:reading/listening` + `adhkar-session-v1`
    let timing_map_raw = must_some(
        must_ok(db.get_preference("timing-set-rewayah"), "timing map")?,
        "timing-set-rewayah map",
    )?;
    let timing_map: BTreeMap<String, String> =
        must_ok(serde_json::from_str(&timing_map_raw), "parse timing map")?;
    assert_eq!(
        timing_map.get("rw-warsh-1").map(String::as_str),
        Some("warsh")
    );
    assert_eq!(
        timing_map.get("rw-shubah-1").map(String::as_str),
        Some("shubah")
    );

    assert_eq!(
        must_ok(
            db.get_preference("analytics:daily:reading:2026-12-12"),
            "daily reading"
        )?
        .as_deref(),
        Some("4")
    );
    assert_eq!(
        must_ok(
            db.get_preference("analytics:daily:listening:2026-12-12"),
            "daily listening"
        )?
        .as_deref(),
        Some("48000")
    );

    let session_raw = must_some(
        must_ok(db.get_preference("adhkar-session-v1"), "adhkar-session-v1")?,
        "adhkar-session-v1 present",
    )?;
    let session_val: Value = must_ok(serde_json::from_str(&session_raw), "parse adhkar session")?;
    assert_eq!(session_val["listId"], "morning-adhkar");
    assert_eq!(session_val["status"], "paused");
    assert_eq!(session_val["error"], false);
    assert_eq!(session_val["trackToken"], 1);
    assert_eq!(session_val["loopSingle"], true);
    assert_eq!(session_val["positionSec"], 6.5);
    assert_eq!(session_val["durationSec"], 20.0);
    assert_eq!(session_val["lastActiveAtMs"], 1_760_000_050_000_i64);
    assert_eq!(session_val["items"][0]["dhikrId"], "1");

    Ok(())
}
