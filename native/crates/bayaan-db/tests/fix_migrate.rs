// @ai-generated
//! Regression tests for the React Native v2 upgrade import.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

// @ai-start
use bayaan_db::user_migrate::{MigrationStage, sha256_hex};
// @ai-end
use bayaan_db::user_migrate::{
    has_android_rn_v2_legacy_data, has_ios_rn_v2_legacy_data, load_ios_rn_v2_bundle,
};
use bayaan_db::{
    AndroidMigrationPaths, IosMigrationPaths, MigrationVerificationReport, RnV2MigrationBundle,
    UserDb,
};
use bayaan_models::{BayaanError, RecitationWordResultKind, VerseKey};
use bayaan_quran::{NavigationCommand, parse_navigation_command};
use rusqlite::Connection;
use serde_json::{Value, json};

const NOW_MS: i64 = 1_798_000_000_000;

static SEQ: AtomicU64 = AtomicU64::new(0);

struct Sandbox(PathBuf);

impl Sandbox {
    fn new() -> Self {
        let dir = std::env::temp_dir().join(format!(
            "bayaan_fix_migrate_{}_{}",
            std::process::id(),
            SEQ.fetch_add(1, Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("sandbox");
        Self(dir)
    }

    fn path(&self, name: &str) -> PathBuf {
        self.0.join(name)
    }

    fn db(&self, name: &str, sql: &str) -> PathBuf {
        let path = self.path(name);
        Connection::open(&path)
            .expect("open legacy")
            .execute_batch(sql)
            .expect("seed legacy");
        path
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn user_db() -> UserDb {
    UserDb::open_in_memory().expect("user db")
}

fn bundle() -> RnV2MigrationBundle {
    RnV2MigrationBundle {
        migrated_at_ms: NOW_MS,
        ..Default::default()
    }
}

fn kv(entries: &[(&str, Value)]) -> RnV2MigrationBundle {
    RnV2MigrationBundle {
        async_storage_kv: entries
            .iter()
            .map(|(k, v)| ((*k).to_owned(), v.to_string()))
            .collect(),
        ..bundle()
    }
}

fn migrated(bundle: &RnV2MigrationBundle) -> UserDb {
    let db = user_db();
    db.migrate_rn_v2_bundle(bundle).expect("migrate");
    db
}

fn pref(db: &UserDb, key: &str) -> Option<String> {
    db.get_preference(key).expect("preference")
}

fn pref_json(db: &UserDb, key: &str) -> Value {
    serde_json::from_str(&pref(db, key).expect(key)).expect("json")
}

fn category(report: &MigrationVerificationReport, name: &str) -> (usize, usize, bool) {
    let c = report
        .categories
        .iter()
        .find(|c| c.category == name)
        .expect(name);
    (c.source_count, c.migrated_count, c.passed)
}

const ANNOTATIONS_DDL: &str = "CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT, \
     surah_number INTEGER, ayah_number INTEGER, created_at INTEGER);";

fn annotations(sb: &Sandbox, bookmarks: usize) -> PathBuf {
    let rows: String = (1..=bookmarks)
        .map(|i| format!("INSERT INTO bookmarks VALUES ('b{i}', '2:{i}', 2, {i}, 1750000000000);"))
        .collect();
    sb.db("verse-annotations.db", &format!("{ANNOTATIONS_DDL}{rows}"))
}

const TIMESTAMPS_DDL: &str = "CREATE TABLE cached_surahs (rewayat_id TEXT, surah_number INTEGER, \
        source TEXT, fetched_at INTEGER, data_version INTEGER, PRIMARY KEY (rewayat_id, surah_number));
     CREATE TABLE ayah_timestamps (rewayat_id TEXT, surah_number INTEGER, ayah_number INTEGER,
        timestamp_from INTEGER, timestamp_to INTEGER, duration_ms INTEGER,
        PRIMARY KEY (rewayat_id, surah_number, ayah_number));
     INSERT INTO cached_surahs VALUES ('rw1', 1, 'qdc', 1750000000000, 1);
     INSERT INTO ayah_timestamps VALUES ('rw1', 1, 1, 0, 100, 100);";

fn edition_ddl(meta: &str, verses: &str) -> String {
    format!(
        "CREATE TABLE {meta} (identifier TEXT PRIMARY KEY, name TEXT, english_name TEXT, \
            language TEXT, direction TEXT, downloaded_at INTEGER, verse_count INTEGER);
         CREATE TABLE {verses} (identifier TEXT, verse_key TEXT, surah_number INTEGER, \
            ayah_number INTEGER, text TEXT, PRIMARY KEY (identifier, verse_key));
         INSERT INTO {meta} VALUES ('ed', 'Ed', 'Ed', 'en', 'ltr', 1750000000000, 1);
         INSERT INTO {verses} VALUES ('ed', '1:1', 1, 1, 'text');"
    )
}

/// Leaves `sql`'s effect on `seed` as an interrupted write: a changed file and the journal that
/// undoes it, as when the process is killed during a commit.
fn interrupted_write(sb: &Sandbox, name: &str, seed: &str, emptied_table: &str) -> PathBuf {
    let live_dir = Sandbox::new();
    let live = live_dir.db(name, seed);
    let writer = Connection::open(&live).expect("writer");
    writer
        .execute_batch(&format!(
            "CREATE TABLE filler (x TEXT);
             WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 3000)
                INSERT INTO filler SELECT hex(randomblob(100)) FROM n;
             PRAGMA cache_size = 5;
             BEGIN;
             UPDATE filler SET x = 'half written';
             DELETE FROM {emptied_table};"
        ))
        .expect("half a transaction");
    let target = sb.path(name);
    let journal = format!("{name}-journal");
    std::fs::copy(&live, &target).expect("copy db");
    std::fs::copy(live_dir.path(&journal), sb.path(&journal)).expect("copy journal");
    target
}

fn files(dir: &Path) -> BTreeMap<String, Option<Vec<u8>>> {
    std::fs::read_dir(dir)
        .expect("dir")
        .map(|e| {
            let e = e.expect("entry");
            let name = e.file_name().to_string_lossy().into_owned();
            (name, std::fs::read(e.path()).ok())
        })
        .collect()
}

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
fn damaged_caches_do_not_block_user_data() {
    let sb = Sandbox::new();
    let damaged = |name: &str| {
        std::fs::write(sb.path(name), [0xFFu8; 4096]).expect("damage");
        Some(sb.path(name))
    };
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 1)),
        timestamps_v5_db: damaged("timestamps_v5.db"),
        tafaseer_db: damaged("tafaseer.db"),
        translations_db: Some(sb.db(
            "translations.db",
            &edition_ddl("translation_metadata", "translations"),
        )),
        favorite_reciters_json: Some(json!(["rec-1"]).to_string()),
        ..bundle()
    };
    let before = files(&sb.0);
    let db = migrated(&b);

    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 1);
    assert_eq!(db.list_favorite_reciters().expect("reciters").len(), 1);
    // One damaged file does not take the other one's editions with it.
    assert_eq!(db.count_migrated_translation_verses().expect("verses"), 1);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
    let skipped = db
        .get_migration_meta("migration_v2_skipped_sources")
        .expect("meta")
        .expect("recorded");
    assert!(skipped.contains("tafaseer.db") && skipped.contains("timestamps_v5.db"));
    assert_eq!(files(&sb.0), before);

    let again = db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(again, Default::default());
}

/// The names of the sources the import noted as skipped.
fn skipped(db: &UserDb) -> Vec<String> {
    let raw = db
        .get_migration_meta("migration_v2_skipped_sources")
        .expect("meta")
        .unwrap_or_else(|| "{}".to_owned());
    let map: BTreeMap<String, String> = serde_json::from_str(&raw).expect("json");
    map.into_keys().collect()
}

#[test]
fn a_damaged_user_database_does_not_keep_the_rest_out() {
    let sb = Sandbox::new();
    let good = annotations(&sb, 3);
    let bad = sb.path("playlists.db");
    std::fs::write(&bad, [0xFFu8; 4096]).expect("damage");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(good),
        playlists_db: Some(bad.clone()),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 3);
    assert_eq!(skipped(&db), ["playlists.db"]);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
    assert_eq!(
        std::fs::read(&bad).expect("kept"),
        [0xFFu8; 4096],
        "the damaged file stays"
    );
}

#[test]
fn recordings_stay_when_their_old_list_is_damaged() {
    let sb = Sandbox::new();
    let list = sb.path("uploads.db");
    std::fs::write(&list, [0xFFu8; 4096]).expect("damage");
    let recordings = sb.path("user-recitations");
    std::fs::create_dir_all(&recordings).expect("mkdir");
    std::fs::write(recordings.join("mine.mp3"), b"audio").expect("recording");
    let orphans = |db: &UserDb| {
        let report = db.detect_orphan_upload_files(&recordings).expect("report");
        (report.orphan_paths.len(), report.orphan_bytes)
    };

    let damaged = migrated(&RnV2MigrationBundle {
        uploads_db: Some(list),
        ..bundle()
    });
    assert_eq!(skipped(&damaged), ["uploads.db"]);
    assert_eq!(orphans(&damaged), (0, 0));

    // A list that could be read names every recording, so the same file is a leftover then.
    assert_eq!(orphans(&migrated(&bundle())), (1, 5));
}

#[test]
fn damage_past_the_first_page_is_found() {
    let sb = Sandbox::new();
    let path = annotations(&sb, 2000);
    let mut bytes = std::fs::read(&path).expect("read");
    let from = bytes.len() / 2;
    bytes[from..].fill(0xFF);
    std::fs::write(&path, bytes).expect("damage");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(path),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(skipped(&db), ["verse-annotations.db"]);
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);
}

/// Another process holding the file is not damage: giving up would lose the user's data.
#[test]
fn a_locked_user_database_is_not_skipped() {
    let sb = Sandbox::new();
    let path = annotations(&sb, 2);
    let holder = Connection::open(&path).expect("open");
    holder
        .execute_batch("PRAGMA locking_mode = EXCLUSIVE; BEGIN EXCLUSIVE;")
        .expect("lock");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(path),
        ..bundle()
    };
    let db = user_db();
    assert!(db.migrate_rn_v2_bundle(&b).is_err());
    assert!(skipped(&db).is_empty());
    drop(holder);
    db.migrate_rn_v2_bundle(&b).expect("second try");
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 2);
}

#[test]
fn databases_left_mid_write_are_recovered_without_touching_them() {
    let sb = Sandbox::new();
    let timestamps = interrupted_write(&sb, "timestamps_v5.db", TIMESTAMPS_DDL, "cached_surahs");
    let rk = interrupted_write(
        &sb,
        "RKStorage",
        "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);
         INSERT INTO catalystLocalStorage VALUES ('favoriteReciters', '[\"rec-1\"]');",
        "catalystLocalStorage",
    );
    let marks = interrupted_write(
        &sb,
        "verse-annotations.db",
        &format!(
            "{ANNOTATIONS_DDL} INSERT INTO bookmarks VALUES ('b1', '2:1', 2, 1, 1750000000000);"
        ),
        "bookmarks",
    );
    // A read-only connection cannot roll these journals back.
    assert!(
        Connection::open_with_flags(&rk, rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY)
            .and_then(|c| c.query_row("SELECT COUNT(*) FROM sqlite_master", [], |_| Ok(())))
            .is_err()
    );
    let before = files(&sb.0);
    let b = RnV2MigrationBundle {
        timestamps_v5_db: Some(timestamps),
        android_rk_storage_db: Some(rk),
        verse_annotations_db: Some(marks),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(db.count_migrated_timestamp_cached_surahs().expect("ts"), 1);
    assert_eq!(db.list_favorite_reciters().expect("reciters").len(), 1);
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 1);
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);
    assert_eq!(files(&sb.0), before, "originals, and no copies left behind");
}

#[test]
fn damaged_key_value_storage_counts_as_empty() {
    let sb = Sandbox::new();
    std::fs::write(sb.path("RKStorage"), [0xFFu8; 4096]).expect("damage");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 1)),
        android_rk_storage_db: Some(sb.path("RKStorage")),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 1);
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);

    let storage = sb.path("RCTAsyncLocalStorage_V1");
    std::fs::create_dir_all(&storage).expect("mkdir");
    std::fs::write(storage.join("manifest.json"), "{\"torn").expect("manifest");
    let ios = load_ios_rn_v2_bundle(
        &IosMigrationPaths {
            async_storage_dir: storage.to_string_lossy().into_owned(),
            ..Default::default()
        },
        NOW_MS,
    )
    .expect("a torn manifest does not stop the import");
    assert!(ios.async_storage_kv.is_empty());
    assert!(ios.unreadable_sources.contains_key("async_storage"));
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
fn mushaf_search_history_is_imported_from_the_saved_objects() {
    let saved = json!([
        {"type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_006_000_i64},
        {"type": "verse", "label": "Al-Baqarah 2:255", "surahId": 2, "verse": 255,
         "timestamp": 1_760_000_005_000_i64},
        {"type": "verse", "label": "Al-Baqarah 2:254 (Warsh)", "surahId": 2, "anchor": "2:255:1",
         "rewayah": "warsh", "timestamp": 1_760_000_004_000_i64},
        {"type": "verse", "label": "Al-Fatihah 1:1 (Warsh)", "surahId": 1, "anchor": "1:2",
         "rewayah": "warsh", "timestamp": 1_760_000_003_000_i64},
        {"type": "page", "label": "Page 50", "page": 50, "timestamp": 1_760_000_002_000_i64},
        {"type": "juz", "label": "Juz 3", "juz": 3, "page": 42, "timestamp": 1_760_000_001_000_i64},
        {"type": "surah"}
    ]);
    let db = user_db();
    let report = db
        .migrate_rn_v2_bundle(&kv(&[("mushaf-search-history", saved.clone())]))
        .expect("migrate");
    assert_eq!(report.skipped_invalid, 1);
    let rows = db.list_search_history("mushaf", 10).expect("history");
    let got: Vec<_> = rows
        .iter()
        .map(|r| (r.query.as_str(), r.updated_at_ms))
        .collect();
    assert_eq!(
        got,
        [
            ("Al-Kahf", 1_760_000_006_000),
            ("2:255", 1_760_000_005_000),
            ("1:2", 1_760_000_003_000),
            ("Page 50", 1_760_000_002_000),
            ("Juz 3", 1_760_000_001_000),
        ]
    );
    // Tapping a row puts its text back in the search field, which must find the same place.
    assert_eq!(
        parse_navigation_command(&rows[3].query),
        Some(NavigationCommand::Page(50))
    );
    assert_eq!(
        parse_navigation_command(&rows[4].query),
        Some(NavigationCommand::Juz(3))
    );
    assert_eq!(pref_json(&db, "mushaf-search-history"), saved);

    let plain = migrated(&kv(&[(
        "mushaf-search-history",
        json!(["الرحمن", "الكهف"]),
    )]));
    assert_eq!(
        plain.list_search_history("mushaf", 10).expect("rows").len(),
        2
    );
    let empty = migrated(&kv(&[("mushaf-search-history", json!([]))]));
    assert!(
        empty
            .list_search_history("mushaf", 10)
            .expect("rows")
            .is_empty()
    );
}

#[test]
fn recitation_switches_ambient_volume_and_repeat_mode_carry_over() {
    let db = migrated(&kv(&[
        (
            "mushaf-settings",
            json!({"state": {"recitationCheckMistakes": false,
                             "recitationMistakeHaptics": false}, "version": 22}),
        ),
        (
            "ambient-store",
            json!({"state": {"currentSound": "rain", "volume": 0.35}, "version": 0}),
        ),
        (
            "player-store",
            json!({"state": {"settings": {"repeatMode": "track"}}, "version": 0}),
        ),
    ]));
    for key in [
        "mushaf.recitationCheckMistakes",
        "mushaf.recitationMistakeHaptics",
    ] {
        assert_eq!(pref(&db, key).as_deref(), Some("false"));
    }
    let ambient = pref_json(&db, "ambient-store");
    assert_eq!(
        ambient["state"],
        json!({"currentSound": null, "volume": 0.35})
    );
    assert_eq!(pref(&db, "player.repeatMode").as_deref(), Some("one"));

    let repeat = |mode: &str| {
        let store = json!({"state": {"settings": {"repeatMode": mode}}, "version": 0});
        pref(
            &migrated(&kv(&[("player-store", store)])),
            "player.repeatMode",
        )
    };
    assert_eq!(repeat("queue").as_deref(), Some("all"));
    assert_eq!(repeat("none"), None);
    assert_eq!(
        pref(
            &migrated(&kv(&[(
                "mushaf-settings",
                json!({"state": {}, "version": 22})
            )])),
            "mushaf.recitationCheckMistakes"
        ),
        None
    );
}

#[test]
fn old_mushaf_repeat_counts_follow_the_rn_rule() {
    let saved = |state: Value, version: u64| {
        let db = migrated(&kv(&[(
            "mushaf-player-store",
            json!({"state": state, "version": version}),
        )]));
        let state = pref_json(&db, "mushaf-player-store")["state"].clone();
        assert!(state.get("verseRepeatCount").is_none());
        assert!(state.get("rangeRepeatCount").is_none());
        (
            state["savedVerseRepeatCount"].as_u64().expect("verse"),
            state["savedRangeRepeatCount"].as_u64().expect("range"),
        )
    };
    for (verse, range, want) in [
        (json!(0), 0, (1, 1)),
        (json!(1), 0, (1, 1)),
        (json!(3), 2, (3, 2)),
        (json!(2), 0, (2, 0)),
        (json!(null), 2, (1, 1)),
    ] {
        let state = json!({"verseRepeatCount": verse, "rangeRepeatCount": range});
        assert_eq!(saved(state, 0), want);
    }
    let v1 = json!({"savedVerseRepeatCount": 1, "savedRangeRepeatCount": 0});
    assert_eq!(saved(v1, 1), (1, 0));
}

#[test]
fn the_saved_queue_becomes_the_native_paused_session() {
    let sb = Sandbox::new();
    let track = |surah: u16, url: &str| {
        json!({"id": format!("rec:{surah}"), "url": url, "title": format!("S{surah}"),
               "artist": "Reciter", "artwork": "https://cdn/a.jpg", "reciterId": "rec",
               "reciterName": "Reciter", "surahId": surah.to_string(), "rewayatId": "rw"})
    };
    let upload = |id: &str| {
        json!({"id": format!("upload-{id}"), "url": "/old/container/x.mp3", "title": "Mine",
               "artist": "Me", "reciterId": "", "reciterName": "Me", "isUserUpload": true,
               "userRecitationId": id})
    };
    let store = |tracks: Vec<Value>, index: usize, position: f64| {
        json!({"state": {
            "queue": {"tracks": tracks, "currentIndex": index},
            "playback": {"position": position, "duration": 1800.0, "rate": 1.25},
            "settings": {"repeatMode": "queue"}}, "version": 0})
    };
    let import = |player: Value| {
        let mut b = kv(&[
            ("player-store", player),
            (
                "downloads-store",
                json!({"state": {"downloads": [{"reciterId": "rec", "surahId": 2,
                    "rewayatId": "rw", "filePath": "/old/container/002_rec_rw.mp3", "fileSize": 9,
                    "status": "completed"}]}, "version": 0}),
            ),
            (
                "player-recently-played-storage",
                json!({"state": {"recentTracks": [{"reciter": {"id": "rec"}, "surah": {"id": 1},
                    "rewayatId": "rw", "progress": 0.5, "duration": 60,
                    "timestamp": 1_760_000_000_000_i64}]}, "version": 0}),
            ),
        ]);
        b.uploads_db = Some(sb.path("uploads.db"));
        let db = migrated(&b);
        db.build_rn_main_player_session(
            |reciter, rewayat, surah| {
                (reciter == "rec" && surah != 3)
                    .then(|| format!("https://cdn/{}/{surah:03}.mp3?v=2", rewayat.unwrap_or("-")))
            },
            NOW_MS,
        )
        .expect("session")
        .map(|raw| serde_json::from_str::<Value>(&raw).expect("json"))
    };
    sb.db(
        "uploads.db",
        "CREATE TABLE uploaded_recitations (id TEXT PRIMARY KEY, file_path TEXT, \
            original_filename TEXT, duration REAL, date_added INTEGER, type TEXT, \
            surah_number INTEGER, start_verse INTEGER, end_verse INTEGER, title TEXT, \
            category TEXT, reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER, \
            rewayah TEXT);
         INSERT INTO uploaded_recitations (id, file_path, original_filename, date_added)
         VALUES ('u1', 'user-recitations/x.mp3', 'x', 1);",
    );

    let queue = vec![
        upload("deleted"),
        track(1, "https://cdn/rw/001.mp3"),
        track(2, "/old/container/002_rec_rw.mp3"),
        track(4, "https://elsewhere/004.mp3"),
        upload("u1"),
    ];
    let session = import(store(queue.clone(), 2, 750.0)).expect("session");
    assert_eq!(session["currentIndex"], 1, "the deleted upload is gone");
    assert_eq!(session["positionMs"], 750_000);
    assert_eq!(session["durationMs"], 1_800_000);
    assert_eq!(session["playbackRate"], 1.25);
    assert_eq!(session["repeatModeRaw"], "all");
    let tracks = session["tracks"].as_array().expect("tracks");
    let urls: Vec<_> = tracks
        .iter()
        .map(|t| t["url"].as_str().expect("url"))
        .collect();
    assert_eq!(
        urls,
        [
            "https://cdn/rw/001.mp3?v=2",
            "https://cdn/rw/002.mp3?v=2",
            "https://elsewhere/004.mp3",
            "user-recitations/x.mp3",
        ]
    );
    assert_eq!(
        tracks[1],
        json!({"id": "rec-rw-2", "source": "main", "title": "S2", "subtitle": "",
               "artist": "Reciter", "artworkUrl": "https://cdn/a.jpg",
               "url": "https://cdn/rw/002.mp3?v=2", "surah": 2, "localPath": "002_rec_rw.mp3",
               "reciterId": "rec", "rewayahId": "rw"})
    );
    assert_eq!(tracks[3]["id"], "upload-u1");
    assert_eq!(tracks[3]["localPath"], "x.mp3");

    // 0:00 in the store and part-way in the recent card of the same recording: the card's place.
    let from_card = import(store(queue.clone(), 1, 0.0)).expect("session");
    assert_eq!(from_card["positionMs"], 30_000);
    assert_eq!(from_card["durationMs"], 60_000);

    assert!(
        import(store(queue, 0, 5.0)).is_none(),
        "current track is gone"
    );
    let stale = vec![track(1, "https://server8.mp3quran.net/a/001.mp3")];
    assert!(import(store(stale, 0, 5.0)).is_none());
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
fn staging_copies_can_be_removed_and_stay_removed() {
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        timestamps_v5_db: Some(sb.db("timestamps_v5.db", TIMESTAMPS_DDL)),
        tafaseer_db: Some(sb.db("tafaseer.db", &edition_ddl("tafseer_metadata", "tafaseer"))),
        ..bundle()
    };
    let db = UserDb::open(sb.path("user.db")).expect("user db");
    db.migrate_rn_v2_bundle(&b).expect("migrate");
    assert_eq!(db.count_migrated_tafaseer_verses().expect("n"), 1);
    let journal = db.list_migration_journal().expect("journal");
    db.clear_migrated_offline_staging().expect("clear");
    db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(db.count_migrated_tafaseer_verses().expect("n"), 0);
    assert_eq!(db.count_migrated_timestamp_ayahs().expect("n"), 0);
    assert_eq!(db.list_migration_journal().expect("journal"), journal);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
}

// @ai-start
// ── A full disk ─────────────────────────────────────────────────────────────

/// The user database at `user.db`, unable to grow by more than `spare` pages, as on a nearly
/// full phone.
fn cramped_user_db(sb: &Sandbox, spare: i64) -> UserDb {
    let path = sb.path("user.db");
    UserDb::open(&path)
        .expect("schema")
        .list_migration_journal()
        .expect("journal tables");
    let conn = Connection::open(&path).expect("reopen");
    let pages: i64 = conn
        .query_row("PRAGMA page_count", [], |r| r.get(0))
        .expect("pages");
    conn.query_row(
        &format!("PRAGMA max_page_count = {}", pages + spare),
        [],
        |r| r.get::<_, i64>(0),
    )
    .expect("limit");
    UserDb::from_connection(conn).expect("user db")
}

/// 286 synthetic verses of 8,000 characters, about 2.3 MB, and one translation verse.
fn large_editions(sb: &Sandbox) -> (PathBuf, PathBuf) {
    let tafaseer = format!(
        "{}
         UPDATE tafseer_metadata SET verse_count = 286;
         DELETE FROM tafaseer;
         WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 286)
         INSERT INTO tafaseer SELECT 't', '2:' || i, 2, i, printf('%.*c', 8000, 'x') FROM n;",
        edition_ddl("tafseer_metadata", "tafaseer")
    );
    (
        sb.db("tafaseer.db", &tafaseer),
        sb.db(
            "translations.db",
            &edition_ddl("translation_metadata", "translations"),
        ),
    )
}

#[test]
fn a_full_disk_skips_downloadable_content_and_keeps_user_data() {
    let sb = Sandbox::new();
    let (tafaseer_db, translations_db) = large_editions(&sb);
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 3)),
        timestamps_v5_db: Some(sb.db("timestamps_v5.db", TIMESTAMPS_DDL)),
        tafaseer_db: Some(tafaseer_db),
        translations_db: Some(translations_db),
        favorite_reciters_json: Some(json!(["rec-1"]).to_string()),
        loved_tracks_json: Some(
            json!({"state": {"tracks": [
                {"reciterId": "rec-1", "surahId": "1", "rewayatId": "rw-1"}
            ]}})
            .to_string(),
        ),
        downloads_json: Some(
            json!({"state": {"downloads": [
                {"reciterId": "rec-1", "surahId": "2", "rewayatId": "rw-1", "status": "completed"}
            ]}})
            .to_string(),
        ),
        ..bundle()
    };
    let before = files(&sb.0);

    {
        let db = cramped_user_db(&sb, 120);
        let report = db.migrate_rn_v2_bundle(&b).expect("migrate");
        assert_eq!(report.bookmarks_imported, 3);
        assert_eq!(report.favorite_reciters_imported, 1);
        assert_eq!(report.favorite_surahs_imported, 1);
        assert_eq!(report.downloads_imported, 1);
        assert_eq!(report.timestamps_ayahs_imported, 1);
        // The stage was rolled back as a whole.
        assert_eq!(report.tafaseer_verses_imported, 0);
        assert_eq!(report.translation_verses_imported, 0);
        assert_eq!(db.count_migrated_tafaseer_verses().expect("verses"), 0);
        assert!(
            db.list_migrated_tafseer_editions()
                .expect("editions")
                .is_empty()
        );
        assert!(db.is_full_v2_migration_completed().expect("completed"));
        assert_eq!(skipped(&db), ["tafaseer.db", "translations.db"]);
        let journal = db.list_migration_journal().expect("journal");
        assert_eq!(journal.len(), 10);
        assert!(journal.iter().all(|e| e.status == "completed"));
        let verification = db.verify_rn_v2_migration(&b).expect("verify");
        assert!(verification.passed, "{:?}", verification.mismatches);
        assert_eq!(category(&verification, "downloaded_surahs"), (1, 1, true));
    }
    assert_eq!(files(&sb.0).get("tafaseer.db"), before.get("tafaseer.db"));

    // With room again, a later run brings the skipped content over.
    let db = UserDb::open(sb.path("user.db")).expect("user db");
    let report = db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(report.tafaseer_verses_imported, 286);
    assert_eq!(report.translation_verses_imported, 1);
    let verification = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(verification.passed, "{:?}", verification.mismatches);
    assert_eq!(category(&verification, "tafaseer_verses"), (286, 286, true));
}

#[test]
fn a_full_disk_while_user_data_is_written_is_an_error() {
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 286)),
        ..bundle()
    };
    let db = cramped_user_db(&sb, 2);
    let error = db.migrate_rn_v2_bundle(&b).expect_err("no room");
    assert!(
        error.to_string().contains("database or disk is full"),
        "{error}"
    );
    assert!(!db.is_full_v2_migration_completed().expect("completed"));
    assert!(db.list_bookmarks().expect("bookmarks").is_empty());
}

#[test]
fn user_data_is_imported_before_the_downloadable_content() {
    let mut stages = Vec::new();
    user_db()
        .migrate_rn_v2_bundle_with_options(&bundle(), None, |p| {
            stages.push((p.stage_name, p.completed_stages));
        })
        .expect("migrate");
    let names: Vec<&str> = stages.iter().map(|(name, _)| name.as_str()).collect();
    assert_eq!(
        names[5..],
        [
            "key_value_and_mmkv",
            "widgets_and_app_group",
            "timestamps_cache",
            "offline_editions",
            "finalize",
            "finalize"
        ]
    );
    let completed: Vec<u32> = stages.iter().map(|(_, done)| *done).collect();
    assert_eq!(completed, (0..=10).collect::<Vec<u32>>());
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

#[test]
fn stage_checksums_cover_a_whole_file_read_in_pieces() {
    let sb = Sandbox::new();
    let path = annotations(&sb, 3);
    Connection::open(&path)
        .expect("open")
        .execute_batch(
            "CREATE TABLE padding (bytes BLOB); INSERT INTO padding VALUES (randomblob(300000));",
        )
        .expect("pad");
    let db = migrated(&RnV2MigrationBundle {
        verse_annotations_db: Some(path.clone()),
        ..bundle()
    });
    let whole = sha256_hex(&std::fs::read(&path).expect("read"));
    // Journals written by earlier builds must still be recognised.
    assert_eq!(
        db.migration_stage_checksum(MigrationStage::VerseAnnotations)
            .expect("checksum"),
        Some(sha256_hex(format!("verse_annotations:{whole}").as_bytes()))
    );
    assert_eq!(
        sha256_hex(&vec![b'a'; 1_000_000]),
        "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
    );
}
// @ai-end
