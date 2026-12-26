// @ai-generated
//! Recordings, counts, takes, widgets and history.

use super::*;

#[test]
fn uploads_keep_the_rewayah_name_the_user_picked() {
    let sb = Sandbox::new();
    let uploads = sb.db(
        "uploads.db",
        "CREATE TABLE uploaded_recitations (id TEXT PRIMARY KEY, file_path TEXT, \
            original_filename TEXT, duration REAL, date_added INTEGER, type TEXT, \
            surah_number INTEGER, start_verse INTEGER, end_verse INTEGER, title TEXT, \
            category TEXT, reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER, \
            rewayah TEXT);
         INSERT INTO uploaded_recitations (id, file_path, original_filename, date_added, rewayah)
         VALUES ('warsh', 'a.mp3', 'a', 1, 'Warsh A''n Nafi'''),
                ('hafs', 'b.mp3', 'b', 1, ' Hafs A''n Assem '),
                ('old', 'c.mp3', 'c', 1, 'shouba'),
                ('none', 'd.mp3', 'd', 1, NULL);",
    );
    let db = migrated(&RnV2MigrationBundle {
        uploads_db: Some(uploads),
        ..bundle()
    });
    let rewayah = |id: &str| {
        db.get_user_upload(id)
            .expect("upload")
            .expect("present")
            .rewayah
    };
    assert_eq!(rewayah("warsh").as_deref(), Some("Warsh A'n Nafi'"));
    assert_eq!(rewayah("hafs").as_deref(), Some("Hafs A'n Assem"));
    assert_eq!(rewayah("old").as_deref(), Some("shubah"));
    assert_eq!(rewayah("none"), None);
}

#[test]
fn rows_the_user_deleted_are_neither_lost_nor_restored() {
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 5)),
        ..bundle()
    };
    let db = migrated(&b);
    db.remove_bookmark(VerseKey { surah: 2, ayah: 2 })
        .expect("delete");

    let rerun = db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(rerun.bookmarks_imported, 0);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
    assert_eq!(category(&report, "bookmarks"), (5, 4, true));

    // An install imported by a build that recorded no counts.
    for stage in ["verse_annotations", "key_value_and_mmkv"] {
        db.set_migration_meta(&format!("migration_v2_imported_counts:{stage}"), "")
            .expect("forget counts");
    }
    assert!(db.verify_rn_v2_migration(&b).expect("verify old").passed);
}

#[test]
fn rows_the_import_did_not_bring_over_still_fail_verification() {
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 2)),
        ..bundle()
    };
    let db = migrated(&b);
    Connection::open(sb.path("verse-annotations.db"))
        .expect("reopen")
        .execute_batch("INSERT INTO bookmarks VALUES ('new', '3:3', 3, 3, 1750000000000);")
        .expect("one more");
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(!report.passed);
    assert_eq!(category(&report, "bookmarks"), (3, 2, false));
}

#[test]
fn a_category_added_after_the_import_is_not_expected_of_it() {
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        translations_db: Some(sb.db(
            "translations.db",
            "CREATE TABLE translation_metadata (identifier TEXT PRIMARY KEY, name TEXT, \
                english_name TEXT, language TEXT, direction TEXT, downloaded_at INTEGER, \
                verse_count INTEGER);
             CREATE TABLE translations (identifier TEXT, verse_key TEXT, surah_number INTEGER, \
                ayah_number INTEGER, text TEXT);
             INSERT INTO translation_metadata VALUES ('19', 'P', 'P', 'en', 'ltr', 1, 1);
             INSERT INTO translations VALUES ('19', '1:1', 1, 1, 'In the name');",
        )),
        ..bundle()
    };
    let db = migrated(&b);
    Connection::open(sb.path("translations.db"))
        .expect("reopen")
        .execute_batch(
            "CREATE TABLE translation_footnotes (identifier TEXT, footnote_id TEXT, text TEXT);
             INSERT INTO translation_footnotes VALUES ('19', '1', 'A note');",
        )
        .expect("footnotes");
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert_eq!(category(&report, "translation_footnotes"), (1, 0, false));

    // What a build from before footnotes recorded.
    db.set_migration_meta(
        "migration_v2_imported_counts:offline_editions",
        r#"{"translation_editions":1,"translation_verses":1}"#,
    )
    .expect("old counts");
    let report = db.verify_rn_v2_migration(&b).expect("verify old");
    assert!(report.passed, "{:?}", report.mismatches);
    assert_eq!(category(&report, "translation_footnotes"), (0, 0, true));
}

/// `TZ` belongs to the whole process, so each zone runs in a child of its own.
#[test]
fn dhikr_counts_are_filed_under_the_device_local_day() {
    const NAME: &str = "dhikr_counts_are_filed_under_the_device_local_day";
    const CHILD: &str = "BAYAAN_TZ_CHILD";
    // (TZ, last_updated, local day, UTC day)
    let cases = [
        ("EST5", 1_798_160_400_000_i64, "2026-12-24", "2026-12-25"),
        ("XXX-3", 1_798_147_800_000, "2026-12-25", "2026-12-24"),
        ("UTC0", 1_798_147_800_000, "2026-12-24", "2026-12-25"),
    ];
    let Ok(index) = std::env::var(CHILD) else {
        for (i, (tz, ..)) in cases.iter().enumerate() {
            let status = std::process::Command::new(std::env::current_exe().expect("exe"))
                .args(["--exact", NAME])
                .env("TZ", tz)
                .env(CHILD, i.to_string())
                .status()
                .expect("child");
            assert!(status.success(), "TZ={tz}");
        }
        return;
    };
    let (_, updated, local_day, other_day) = cases[index.parse::<usize>().expect("index")];
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        adhkar_db: Some(sb.db(
            "adhkar.db",
            &format!(
                "CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER, \
                    last_updated INTEGER);
                 INSERT INTO dhikr_counts VALUES ('75', 20, {updated});"
            ),
        )),
        app_group_defaults_json: Some(
            json!({"widgets.pendingTasbeeh": [{"dhikrId": "75", "count": 5, "day": local_day}]})
                .to_string(),
        ),
        ..bundle()
    };
    let db = migrated(&b);
    let count = |day: &str| {
        db.get_tasbih_progress("75", day)
            .expect("progress")
            .map(|p| p.count)
    };
    assert_eq!(count(local_day), Some(25));
    assert_eq!(count(other_day), None);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
}

#[test]
fn imported_recitation_takes_can_be_opened_and_corrected() {
    let sb = Sandbox::new();
    let t1 = json!({
        "id": "t1", "purpose": "practice", "startedAt": 1_750_000_000_000_i64,
        "endedAt": 1_750_000_060_000_i64, "hidden": true, "expected": {"surah": 1, "ayah": 1},
        "stopReason": "user", "ayat": [{"surah": 1, "ayah": 1, "confidence": 0.9}],
        "flags": [{"kind": "possible_skipped_ayah", "surah": 1, "ayah": 2, "word": 0,
                   "source": "ayah_order"}],
        "peeks": [{"surah": 1, "ayah": 1, "kind": "word", "at": 1_750_000_005_000_i64}],
        "stalls": [{"surah": 1, "ayah": 1, "wordIndex": 2, "ms": 3200,
                    "at": 1_750_000_008_000_i64}],
        "words": [
            {"surah": 1, "ayah": 1, "word": 2, "result": "mistake", "kind": "wrong",
             "hidden": true, "at": 1_750_000_010_000_i64},
            {"surah": 1, "ayah": 1, "word": 2, "result": "mistake", "kind": "added",
             "hidden": true, "at": 1_750_000_011_000_i64}
        ]
    });
    // Saved before word results.
    let t2 = json!({
        "id": "t2", "purpose": "follow", "startedAt": 1_750_000_100_000_i64,
        "endedAt": 1_750_000_160_000_i64, "hidden": false, "expected": null,
        "stopReason": "user", "ayat": [], "flags": [], "peeks": [], "stalls": []
    });
    let log = sb.db(
        "recitation-log.db",
        &format!(
            "CREATE TABLE takes (id TEXT PRIMARY KEY, purpose TEXT, started_at INTEGER, \
                ended_at INTEGER, hidden INTEGER, stop_reason TEXT, ayat_count INTEGER, \
                flag_count INTEGER, peek_count INTEGER, stall_count INTEGER, payload TEXT);
             CREATE TABLE word_results (take_id TEXT, surah INTEGER, ayah INTEGER, word INTEGER, \
                result TEXT, kind TEXT, hidden INTEGER, at INTEGER, added INTEGER);
             INSERT INTO takes VALUES
                ('t1', 'practice', 1750000000000, 1750000060000, 1, 'user', 1, 1, 1, 1, '{t1}'),
                ('t2', 'follow', 1750000100000, 1750000160000, 0, 'user', 0, 0, 0, 0, '{t2}');
             INSERT INTO word_results VALUES
                ('t1', 1, 1, 2, 'mistake', 'wrong', 1, 1750000010000, 0),
                ('t1', 1, 1, 2, 'mistake', 'added', 1, 1750000011000, 1);"
        ),
    );
    let db = migrated(&RnV2MigrationBundle {
        recitation_log_db: Some(log),
        ..bundle()
    });

    let take = db.get_recitation_take("t1").expect("open").expect("t1");
    assert_eq!(
        (
            take.started_at_ms,
            take.ended_at_ms,
            take.stop_reason.as_str()
        ),
        (1_750_000_000_000, 1_750_000_060_000, "user")
    );
    let expected: Value =
        serde_json::from_str(take.expected_json.as_deref().expect("passage")).expect("json");
    assert_eq!(expected, json!({"surah": 1, "ayah": 1}));
    assert_eq!(take.peeks[0].at_ms, 1_750_000_005_000);
    let stall = &take.stalls[0];
    assert_eq!((stall.word_index, stall.duration_ms), (2, 3200));
    let words: Vec<_> = take
        .words
        .iter()
        .map(|w| (w.take_id.as_str(), w.added))
        .collect();
    assert_eq!(words, [("t1", false), ("t1", true)]);

    let older = db.get_recitation_take("t2").expect("open").expect("t2");
    assert!(older.words.is_empty() && older.expected_json.is_none());
    let since: Vec<String> = db
        .recitation_takes_since(0)
        .expect("since")
        .into_iter()
        .map(|t| t.id)
        .collect();
    assert_eq!(since, ["t1", "t2"]);

    assert!(
        db.dismiss_recitation_word("t1", 1, 1, 2, true)
            .expect("dismiss")
    );
    let take = db.get_recitation_take("t1").expect("reopen").expect("t1");
    let rows = db.get_recitation_word_results(1, 1).expect("rows");
    for words in [&take.words, &rows] {
        for w in words {
            let want = if w.added {
                RecitationWordResultKind::Dismissed
            } else {
                RecitationWordResultKind::Mistake
            };
            assert_eq!(w.result, want);
        }
    }
}

#[test]
fn a_rerun_after_a_locale_change_does_not_restore_removed_items() {
    let mut b = kv(&[
        ("favoriteReciters", json!(["rec-1", "rec-2"])),
        (
            "downloads-store",
            json!({"state": {"downloads": [{"reciterId": "rec-1", "surahId": 1,
                "rewayatId": "rw", "filePath": "001_rec-1_rw.mp3", "fileSize": 9,
                "status": "completed"}]}, "version": 0}),
        ),
    ]);
    b.current_system_locales = vec!["en-US".to_owned()];

    // A change of locale between an interrupted run and its resume does not matter either.
    let db = user_db();
    let cancel = AtomicBool::new(false);
    let stopped = db.migrate_rn_v2_bundle_with_options(&b, Some(&cancel), |p| {
        if p.completed_stages == 9 {
            cancel.store(true, Ordering::SeqCst);
        }
    });
    assert!(matches!(stopped, Err(BayaanError::Cancelled)));
    b.current_system_locales = vec!["fr".to_owned()];
    let resumed = db.migrate_rn_v2_bundle(&b).expect("resume");
    assert_eq!(resumed.favorite_reciters_imported, 0);
    assert_eq!(db.list_favorite_reciters().expect("reciters").len(), 2);

    db.remove_favorite_reciter("rec-1").expect("remove reciter");
    db.remove_downloaded_surah("rec-1", "rw", 1)
        .expect("remove download");
    b.current_system_locales = vec!["ar".to_owned(), "en-US".to_owned()];
    b.documents_dir = Some(PathBuf::from("/another/container"));
    let rerun = db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(
        (rerun.favorite_reciters_imported, rerun.downloads_imported),
        (0, 0)
    );
    assert_eq!(db.list_favorite_reciters().expect("reciters").len(), 1);
    assert!(db.list_downloaded_surahs().expect("downloads").is_empty());
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);
}

#[test]
fn taps_added_after_an_interrupted_import_are_counted_once() {
    let day = "2026-12-24";
    let tap = |id: &str, count: u32| json!({"dhikrId": id, "count": count, "day": day});
    let reset = |id: &str| json!({"dhikrId": id, "count": 0, "day": day, "reset": true});
    let run = |first: Vec<Value>, second: Vec<Value>, id: &str| {
        let with = |items: &[Value]| {
            json!({"widgets.pendingTasbeeh": Value::from(items).to_string()}).to_string()
        };
        let db = user_db();
        let mut b = bundle();
        b.app_group_defaults_json = Some(with(&first));
        let cancel = AtomicBool::new(false);
        let stopped = db.migrate_rn_v2_bundle_with_options(&b, Some(&cancel), |p| {
            if p.completed_stages == 9 {
                cancel.store(true, Ordering::SeqCst);
            }
        });
        assert!(stopped.is_err());
        assert_eq!(
            db.count_applied_pending_tasbeeh(&with(&first)).expect("n"),
            first.len()
        );
        assert_eq!(
            db.count_applied_pending_tasbeeh(&with(&second)).expect("n"),
            if first == second { second.len() } else { 0 }
        );
        b.app_group_defaults_json = Some(with(&second));
        db.migrate_rn_v2_bundle(&b).expect("resume");
        let progress = db.get_tasbih_progress(id, day).expect("progress");
        progress.expect("row").count
    };
    assert_eq!(run(vec![tap("1", 7)], vec![tap("1", 7)], "1"), 7);
    assert_eq!(run(vec![tap("1", 7)], vec![tap("1", 10)], "1"), 10);
    let grown = vec![tap("1", 8), tap("2", 1), tap("1", 2)];
    assert_eq!(run(vec![tap("1", 7)], grown.clone(), "1"), 10);
    assert_eq!(run(vec![tap("1", 7)], grown, "2"), 1);
    let after_reset = vec![tap("1", 7), reset("1"), tap("1", 2)];
    assert_eq!(run(vec![tap("1", 7), reset("1")], after_reset, "1"), 2);
    // Not a continuation: the queue was taken by the live sync and started again.
    assert_eq!(run(vec![tap("1", 7)], vec![tap("1", 3)], "1"), 10);
}

#[test]
fn widget_state_alone_is_not_an_old_install() {
    let sb = Sandbox::new();
    let dir = sb.0.to_string_lossy().into_owned();
    let queue = json!([{"dhikrId": "1", "count": 1, "day": "2026-12-24"}]);
    let mut android = AndroidMigrationPaths {
        files_dir: dir.clone(),
        sqlite_dir: dir.clone(),
        widgets_prefs_json: Some(
            json!({"pendingTasbeeh": queue, "adhkarSession": "{}"}).to_string(),
        ),
        ..Default::default()
    };
    let ios = IosMigrationPaths {
        documents_dir: dir.clone(),
        sqlite_dir: dir,
        app_group_defaults_json: Some(json!({"widgets.pendingTasbeeh": queue}).to_string()),
        ..Default::default()
    };
    assert!(!has_android_rn_v2_legacy_data(&android));
    assert!(!has_ios_rn_v2_legacy_data(&ios));
    let rk = sb.db(
        "RKStorage",
        "CREATE TABLE catalystLocalStorage (key TEXT, value TEXT);",
    );
    android.rk_storage_db_path = Some(rk.to_string_lossy().into_owned());
    assert!(has_android_rn_v2_legacy_data(&android));
}

#[test]
fn queued_widget_events_stay_queued_and_upload_history_uses_the_native_id() {
    let mut b = kv(&[(
        "player-recently-played-storage",
        json!({"state": {"recentTracks": [{"reciter": {"id": ""}, "isUserUpload": true,
            "userRecitationId": "u1", "progress": 0.5, "duration": 60}]}, "version": 0}),
    )]);
    b.app_group_defaults_json =
        Some(json!({"widgets.pendingEvents": [{"name": "adhkar_session_completed"}]}).to_string());
    let db = user_db();
    let report = db.migrate_rn_v2_bundle(&b).expect("migrate");
    assert_eq!(report.widget_pending_events_drained, 0);
    assert_eq!(pref(&db, "widgets.drained_pending_events"), None);
    let history = db.list_listening_history(10).expect("history");
    assert_eq!(history.len(), 1);
    assert_eq!(history[0].id, "upload-u1");
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);
}

#[test]
fn a_recent_card_keeps_the_name_of_its_reciter() {
    let card = |reciter: &str, extra: Value| {
        let mut card = json!({
            "reciter": {"id": reciter, "name": format!("Name of {reciter}")},
            "surah": {"id": 1}, "rewayatId": "rw", "progress": 0.5, "duration": 10,
            "timestamp": NOW_MS
        });
        card.as_object_mut()
            .expect("card")
            .extend(extra.as_object().expect("extra").clone());
        card
    };
    let db = migrated(&kv(&[(
        "player-recently-played-storage",
        json!({"state": {"recentTracks": [
            card("rec-1", json!({})),
            card("rec-2", json!({"isUserUpload": true, "userRecitationId": "up-1",
                "uploadArtist": "My Recitations"})),
        ]}}),
    )]));
    let artists: BTreeMap<String, Option<String>> = db
        .list_listening_history(10)
        .expect("history")
        .into_iter()
        .map(|e| (e.reciter_id, e.artist_override))
        .collect();
    assert_eq!(artists["rec-1"].as_deref(), Some("Name of rec-1"));
    assert_eq!(artists["rec-2"].as_deref(), Some("My Recitations"));
}
