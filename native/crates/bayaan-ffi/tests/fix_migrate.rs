// @ai-generated
//! Regression tests for the React Native v2 upgrade import as the apps run it.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use bayaan_db::async_storage::write_ios_async_storage;
use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, BayaanEngineObserver, FfiAndroidMigrationPaths,
    FfiCancellationToken, FfiEngineEvent, FfiIosMigrationPaths,
};
use rusqlite::Connection;
use serde_json::{Value, json};

static SEQ: AtomicU64 = AtomicU64::new(0);

struct Sandbox(PathBuf);

impl Sandbox {
    fn new(kv: &[(&str, Value)]) -> Self {
        let dir = std::env::temp_dir().join(format!(
            "bayaan_ffi_fix_migrate_{}_{}",
            std::process::id(),
            SEQ.fetch_add(1, Ordering::Relaxed)
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("Documents/SQLite")).expect("sandbox");
        let entries: BTreeMap<String, String> = kv
            .iter()
            .map(|(k, v)| ((*k).to_owned(), v.to_string()))
            .collect();
        write_ios_async_storage(&dir.join("AsyncStorage"), &entries).expect("async storage");
        Self(dir)
    }

    fn sql(&self, name: &str, sql: &str) {
        Connection::open(self.0.join("Documents/SQLite").join(name))
            .expect("open")
            .execute_batch(sql)
            .expect("seed");
    }

    fn query(&self, db: &str, sql: &str) -> i64 {
        Connection::open(self.0.join(db))
            .expect("open")
            .query_row(sql, [], |r| r.get(0))
            .expect("query")
    }

    fn engine(&self) -> Arc<BayaanEngine> {
        let engine = BayaanEngine::new(BayaanEngineConfig {
            user_db_path: Some(self.0.join("user.db").to_string_lossy().into_owned()),
            ..BayaanEngineConfig::default()
        })
        .expect("engine");
        engine
            .load_reciters_json(
                json!([
                    {"id": "rec-a", "name": "A", "rewayat": [{"id": "rw-a", "name": "Hafs A'n Assem",
                        "style": "murattal", "server": "https://cdn/a", "surah_total": 114,
                        "surah_list": [1, 2, 3]}]},
                    {"id": "rec-b", "name": "B", "rewayat": [{"id": "rw-b", "name": "Hafs A'n Assem",
                        "style": "murattal", "server": "https://cdn/b", "surah_total": 114,
                        "surah_list": [1, 2, 3]}]}
                ])
                .to_string(),
            )
            .expect("catalog");
        engine
    }

    fn paths(&self, app_group: Option<Value>) -> FfiIosMigrationPaths {
        let dir = |name: &str| self.0.join(name).to_string_lossy().into_owned();
        FfiIosMigrationPaths {
            documents_dir: dir("Documents"),
            sqlite_dir: dir("Documents/SQLite"),
            async_storage_dir: dir("AsyncStorage"),
            app_group_dir: dir("AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: app_group.map(|v| v.to_string()),
            current_apple_languages: vec!["en-US".to_owned()],
        }
    }
}

impl Drop for Sandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn pref(engine: &BayaanEngine, key: &str) -> Option<String> {
    engine.get_preference(key.to_owned()).expect("preference")
}

const TAFASEER: &str = "CREATE TABLE tafseer_metadata (identifier TEXT PRIMARY KEY, name TEXT, \
        english_name TEXT, language TEXT, direction TEXT, downloaded_at INTEGER, \
        verse_count INTEGER);
     CREATE TABLE tafaseer (identifier TEXT, verse_key TEXT, surah_number INTEGER, \
        ayah_number INTEGER, text TEXT, PRIMARY KEY (identifier, verse_key));
     INSERT INTO tafseer_metadata VALUES ('t', 'T', 'T', 'en', 'ltr', 1750000000000, 1);
     INSERT INTO tafaseer VALUES ('t', '1:1', 1, 1, 'text');";

#[test]
fn player_and_recitation_choices_reach_the_native_app() {
    let sb = Sandbox::new(&[
        (
            "reciter-storage",
            json!({"state": {"defaultReciterId": "rec-a"}, "version": 1}),
        ),
        (
            "mushaf-player-store",
            json!({"state": {"rewayatId": "rw-b", "savedVerseRepeatCount": 3,
                             "savedRangeRepeatCount": 0}, "version": 1}),
        ),
        (
            "mushaf-settings",
            json!({"state": {"recitationCheckMistakes": false,
                             "recitationMistakeHaptics": false}, "version": 22}),
        ),
        (
            "player-store",
            json!({"state": {
                "queue": {"tracks": [{"id": "rec-a:2", "url": "https://cdn/a/002.mp3",
                    "title": "Al-Baqarah", "artist": "A", "reciterId": "rec-a", "surahId": "2",
                    "rewayatId": "rw-a"}], "currentIndex": 0},
                "playback": {"position": 750, "duration": 7000, "rate": 1.25},
                "settings": {"repeatMode": "none"}}, "version": 0}),
        ),
    ]);
    let engine = sb.engine();
    engine
        .migrate_ios_rn_v2(sb.paths(None), None)
        .expect("migrate");

    let settings = engine.get_app_settings().expect("settings");
    assert!(!settings.recitation_check_mistakes && !settings.recitation_mistake_haptics);
    assert_eq!(settings.default_reciter_id.as_deref(), Some("rec-a"));
    let mushaf_reciter = pref(&engine, "ui.mushafPlayerReciterId");
    assert_eq!(mushaf_reciter.as_deref(), Some("rec-b"));
    let repeats =
        ["Verse", "Range"].map(|k| pref(&engine, &format!("ui.mushafSaved{k}RepeatCount")));
    assert_eq!(repeats.map(Option::unwrap_or_default), ["3", "0"]);
    let session: Value =
        serde_json::from_str(&pref(&engine, "bayaan.mainPlayerSession.v1").expect("session"))
            .expect("json");
    assert_eq!(session["positionMs"], 750_000);
    assert_eq!(session["tracks"][0]["url"], "https://cdn/a/002.mp3");

    // A choice made in the native app stays, also when the import runs again.
    for (key, value) in [
        ("ui.mushafPlayerReciterId", "rec-a"),
        ("bayaan.mainPlayerSession.v1", ""),
    ] {
        engine
            .set_preference(key.to_owned(), value.to_owned(), 1)
            .expect("choose");
    }
    engine
        .migrate_ios_rn_v2(sb.paths(None), None)
        .expect("rerun");
    let mushaf_reciter = pref(&engine, "ui.mushafPlayerReciterId");
    assert_eq!(mushaf_reciter.as_deref(), Some("rec-a"));
    let session = pref(&engine, "bayaan.mainPlayerSession.v1");
    assert_eq!(session.as_deref(), Some(""));
}

// @ai-start
#[test]
fn the_android_import_leaves_the_paused_queue_to_the_player() {
    let queue = json!({"state": {
        "queue": {"tracks": [{"id": "rec-a:2", "url": "https://cdn/a/002.mp3",
            "title": "Al-Baqarah", "artist": "A", "reciterId": "rec-a", "surahId": "2",
            "rewayatId": "rw-a"}], "currentIndex": 0},
        "playback": {"position": 750, "duration": 7000, "rate": 1.25},
        "settings": {"repeatMode": "none"}}, "version": 0});
    let sb = Sandbox::new(&[]);
    Connection::open(sb.0.join("RKStorage"))
        .expect("open")
        .execute_batch(&format!(
            "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             INSERT INTO catalystLocalStorage VALUES ('player-store', '{queue}');"
        ))
        .expect("seed");
    let dir = |name: &str| sb.0.join(name).to_string_lossy().into_owned();
    let engine = sb.engine();
    engine
        .migrate_android_rn_v2(
            FfiAndroidMigrationPaths {
                files_dir: dir("Documents"),
                sqlite_dir: dir("Documents/SQLite"),
                rk_storage_db_path: Some(dir("RKStorage")),
                mmkv_dir: None,
                widgets_prefs_json: None,
                i18n_util_prefs_json: None,
                current_system_locales: vec!["en-US".to_owned()],
            },
            None,
        )
        .expect("migrate");

    // Android reads another shape under this key, and `player-store` only while it is absent.
    assert_eq!(pref(&engine, "bayaan.mainPlayerSession.v1"), None);
    assert!(pref(&engine, "player-store").is_some_and(|raw| raw.contains("002.mp3")));
}
// @ai-end

#[test]
fn recitation_switches_default_to_on() {
    let sb = Sandbox::new(&[(
        "mushaf-settings",
        json!({"state": {"recitationHideText": true}, "version": 22}),
    )]);
    let engine = sb.engine();
    engine
        .migrate_ios_rn_v2(sb.paths(None), None)
        .expect("migrate");
    let settings = engine.get_app_settings().expect("settings");
    assert!(settings.recitation_check_mistakes && settings.recitation_mistake_haptics);
}

#[test]
fn staging_copies_go_away_once_the_import_is_verified() {
    let sb = Sandbox::new(&[]);
    sb.sql("tafaseer.db", TAFASEER);
    let engine = sb.engine();
    let staged = || sb.query("user.db", "SELECT COUNT(*) FROM migrated_tafaseer");
    let run = || {
        engine
            .migrate_ios_rn_v2(sb.paths(None), None)
            .expect("migrate");
    };
    let passed = || {
        let report = engine
            .verify_ios_rn_v2_migration(sb.paths(None))
            .expect("verify");
        assert!(report.passed, "{:?}", report.mismatches);
        report.verification_checksum
    };
    let live = || sb.query("tafaseer.db", "SELECT COUNT(*) FROM tafaseer");

    run();
    assert_eq!(staged(), 1);
    let first = passed();
    assert_eq!(staged(), 0);
    assert_eq!(live(), 1);
    assert!(engine.is_rn_v2_migration_completed().expect("completed"));
    run();
    assert_eq!(passed(), first);

    engine
        .delete_downloaded_tafseer("t".to_owned())
        .expect("delete");
    run();
    passed();
    assert_eq!(live(), 0, "a deleted tafseer stays deleted");
}

/// Cancels the import once every stage has committed, before the live settings are filled in.
struct CancelAtEnd(Mutex<Option<Arc<FfiCancellationToken>>>);

impl BayaanEngineObserver for CancelAtEnd {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        if let FfiEngineEvent::MigrationProgress {
            completed_stages: 10,
            ..
        } = event
            && let Some(token) = self.0.lock().expect("lock").take()
        {
            token.cancel();
        }
    }
}

#[test]
fn an_import_killed_before_its_last_step_is_finished_on_the_next_launch() {
    let sb = Sandbox::new(&[(
        "mushaf-settings",
        json!({"state": {"recitationHideText": true}, "version": 22}),
    )]);
    let queue = json!({"widgets.pendingTasbeeh": [
        {"dhikrId": "1", "count": 7, "day": "2026-12-24"}
    ]});
    let engine = sb.engine();
    let token = FfiCancellationToken::new();
    engine
        .set_observer(Box::new(CancelAtEnd(Mutex::new(Some(Arc::clone(&token))))))
        .expect("observer");
    engine
        .migrate_ios_rn_v2(sb.paths(Some(queue.clone())), Some(token))
        .expect_err("cancelled");
    assert!(!engine.is_rn_v2_migration_completed().expect("completed"));

    let report = engine
        .migrate_ios_rn_v2(sb.paths(Some(queue)), None)
        .expect("resume");
    // The taps were added by the first run, whose queue the app never got to clear.
    assert_eq!(report.widget_pending_tasbeeh_drained, 1);
    assert!(engine.is_rn_v2_migration_completed().expect("completed"));
    assert!(
        engine
            .get_app_settings()
            .expect("settings")
            .recitation_hide_text
    );
    let count = "SELECT count FROM tasbih_daily_counts WHERE dhikr_key = '1'";
    assert_eq!(sb.query("user.db", count), 7);
}

// @ai-start
#[test]
fn content_the_disk_has_no_room_for_is_left_not_downloaded() {
    let sb = Sandbox::new(&[(
        "mushaf-settings",
        json!({"state": {"recitationHideText": true}, "version": 22}),
    )]);
    sb.sql("tafaseer.db", TAFASEER);
    sb.sql(
        "translations.db",
        &TAFASEER
            .replace("tafseer_metadata", "translation_metadata")
            .replace("tafaseer", "translations"),
    );
    sb.sql(
        "timestamps_v5.db",
        "CREATE TABLE cached_surahs (rewayat_id TEXT, surah_number INTEGER, source TEXT, \
            fetched_at INTEGER, data_version INTEGER);
         CREATE TABLE ayah_timestamps (rewayat_id TEXT, surah_number INTEGER, \
            ayah_number INTEGER, timestamp_from INTEGER, timestamp_to INTEGER, duration_ms INTEGER);
         INSERT INTO cached_surahs VALUES ('rw-a', 1, 'qdc', 1750000000000, 1);
         INSERT INTO ayah_timestamps VALUES ('rw-a', 1, 1, 0, 100, 100);",
    );
    let engine = sb.engine();
    // Creates the live databases, then makes writing to them fail as it does on a full disk.
    engine.list_tafseer_catalog(None).expect("tafaseer.db");
    engine
        .list_translation_catalog(None)
        .expect("translations.db");
    for (db, table) in [
        ("tafaseer.db", "tafaseer"),
        ("translations.db", "translations"),
        ("timestamps_v5.db", "ayah_timestamps"),
    ] {
        Connection::open(sb.0.join(db))
            .expect("open")
            .execute_batch(&format!(
                "CREATE TRIGGER no_room BEFORE INSERT ON {table}
                 BEGIN SELECT RAISE(ABORT, 'database or disk is full'); END;"
            ))
            .expect("trigger");
    }

    engine
        .migrate_ios_rn_v2(sb.paths(None), None)
        .expect("migrate");

    let verification = engine
        .verify_ios_rn_v2_migration(sb.paths(None))
        .expect("verify");
    assert!(verification.passed, "{:?}", verification.mismatches);
    assert!(engine.is_rn_v2_migration_completed().expect("completed"));
    let settings = engine.get_app_settings().expect("settings");
    assert!(settings.recitation_hide_text);
    for pack in ["tafseer:t", "translation:t"] {
        let record = engine.get_download_pack(pack.to_owned()).expect("pack");
        assert!(record.is_none(), "{pack} is not downloaded");
    }
    for staged in [
        "migrated_tafaseer",
        "migrated_translations",
        "migrated_ayah_timestamps",
    ] {
        let sql = format!("SELECT COUNT(*) FROM {staged}");
        assert_eq!(sb.query("user.db", &sql), 0, "{staged}");
    }
    let skipped = "SELECT COUNT(*) FROM user_meta WHERE key = 'migration_v2_skipped_sources' \
        AND value LIKE '%tafaseer.db%' AND value LIKE '%translations.db%' \
        AND value LIKE '%timestamps_v5.db%'";
    assert_eq!(sb.query("user.db", skipped), 1);
}
// @ai-end
