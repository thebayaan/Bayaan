// @ai-generated
//! A full React Native v2.3.0 install, with its golden databases and its stores in the shapes the
//! app saves them, read back through the API the native apps use.

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::Arc;

use bayaan_db::async_storage::write_ios_async_storage;
use bayaan_ffi::{BayaanEngine, BayaanEngineConfig, FfiIosMigrationPaths};
use bayaan_models::{MushafScript, RewayahId};
use rusqlite::Connection;
use serde_json::{Value, json};

const T0: i64 = 1_791_410_000_000;

struct Install(PathBuf);

impl Install {
    fn new(tag: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("bayaan_v230_{tag}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("Documents/SQLite")).expect("sqlite dir");
        std::fs::create_dir_all(dir.join("Documents/user-recitations")).expect("uploads dir");
        Self(dir)
    }

    fn golden(name: &str) -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR"))
            .join("../../../test-fixtures/golden/v2.3.0")
            .join(name)
    }

    fn sqlite(&self, name: &str) -> PathBuf {
        self.0.join("Documents/SQLite").join(name)
    }

    fn upgrade(&self) -> Arc<BayaanEngine> {
        let path = |name: &str| self.0.join(name).to_string_lossy().into_owned();
        let engine = BayaanEngine::new(BayaanEngineConfig {
            user_db_path: Some(path("user.db")),
            ..BayaanEngineConfig::default()
        })
        .expect("engine");
        engine
            .load_reciters_json(json!([reciter("reciter-1"), reciter("reciter-2")]).to_string())
            .expect("catalogue");
        let paths = FfiIosMigrationPaths {
            documents_dir: path("Documents"),
            sqlite_dir: path("Documents/SQLite"),
            async_storage_dir: path("AsyncStorage"),
            app_group_dir: path("AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };
        engine
            .migrate_ios_rn_v2(paths.clone(), None)
            .expect("import");
        let check = engine.verify_ios_rn_v2_migration(paths).expect("verify");
        assert!(check.passed, "{:?}", check.mismatches);
        engine
    }
}

impl Drop for Install {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn reciter(id: &str) -> Value {
    json!({"id": id, "name": format!("Name {id}"), "date": null, "image_url": null, "rewayat": [{
        "id": format!("{id}-hafs"), "reciter_id": id, "name": "Hafs A'n Assem",
        "style": "murattal", "server": format!("https://cdn/{id}"), "surah_total": 114,
        "surah_list": [1, 2, 3, 4], "source_type": "x", "created_at": "2024"}]})
}

fn track(id: &str, surah: &str) -> Value {
    json!({"id": format!("{id}:{surah}"), "url": format!("https://cdn/{id}/{surah}.mp3"),
        "title": "T", "artist": "A", "reciterId": id, "reciterName": "A", "surahId": surah,
        "rewayatId": format!("{id}-hafs")})
}

fn card(id: &str, surah: u16, progress: f64, seconds: f64, at: i64) -> Value {
    json!({"reciter": reciter(id), "surah": {"id": surah, "name": "S"},
        "rewayatId": format!("{id}-hafs"), "progress": progress, "duration": seconds,
        "timestamp": at})
}

fn stores() -> BTreeMap<String, String> {
    let mut upload = track("reciter-1", "1");
    upload["isUserUpload"] = json!(true);
    upload["userRecitationId"] = json!("user-recitation-1");
    upload["url"] = json!("file:///var/x/Documents/user-recitations/user-recitation-1.mp3");
    let store = |name: &str, state: Value, version: u32| {
        (
            name.to_owned(),
            json!({"state": state, "version": version}).to_string(),
        )
    };
    BTreeMap::from([
        store(
            "player-recently-played-storage",
            json!({"recentTracks": [
                card("reciter-1", 2, 0.5, 7200.0, T0),
                card("reciter-2", 3, 0.1, 1000.0, T0 - 1000)]}),
            0,
        ),
        store(
            "player-favorite-reciters-storage",
            json!({"favoriteReciterIds": ["reciter-2"],
                "favoriteReciters": {"reciter-2": reciter("reciter-2")}}),
            0,
        ),
        store(
            "loved-tracks-store",
            json!({"tracks": [
                {"reciterId": "reciter-1", "surahId": "2", "rewayatId": "reciter-1-hafs",
                    "timestamp": T0},
                {"reciterId": "reciter-1", "surahId": "1", "rewayatId": "", "timestamp": T0 - 1,
                    "userRecitationId": "user-recitation-1"}], "lastSynced": null}),
            0,
        ),
        store(
            "downloads-store",
            json!({"downloads": [{"reciterId": "reciter-1", "surahId": "2",
                "rewayatId": "reciter-1-hafs", "fileSize": 0, "downloadDate": T0,
                "filePath": "file:///var/mobile/X/Documents/reciter-1_reciter-1-hafs_2.mp3",
                "status": "completed"}], "playlists": []}),
            0,
        ),
        store(
            "player-store",
            json!({"settings": {"repeatMode": "queue", "shuffle": false, "sleepTimer": 0,
                    "sleepTimerEnd": null, "skipSilence": false, "sleepTimerInterval": null},
                "queue": {"tracks": [track("reciter-1", "1"), track("reciter-1", "2"), upload],
                    "currentIndex": 1, "total": 3, "loading": false, "endReached": false},
                "playback": {"state": "paused", "position": 3600.5, "duration": 7200, "rate": 1.5,
                    "buffering": false}}),
            0,
        ),
        store(
            "mushaf-settings",
            json!({"showTajweed": false, "showWBW": true, "pageLayout": "fullscreen",
                "arabicTextWeight": "bold", "mushafRenderer": "dk_indopak", "viewMode": "list",
                "scrollDirection": "vertical", "selectedTranslationId": "clear-quran",
                "lightThemeId": "sand", "darkThemeId": "dark-amber", "rewayah": "hafs",
                "recentPages": [{"surahId": 18, "page": 293, "timestamp": T0},
                    {"surahId": 2, "page": 42, "timestamp": T0 - 1}]}),
            22,
        ),
        store(
            "theme-storage",
            json!({"themeMode": "dark", "primaryColor": "Green"}),
            0,
        ),
        store(
            "reciter-storage",
            json!({"defaultReciterId": "reciter-2"}),
            1,
        ),
        store("tafseer-store", json!({"selectedTafseerId": "16"}), 3),
        store(
            "follow-along-store",
            json!({"followAlongEnabled": false}),
            0,
        ),
        store(
            "analytics-consent-store",
            json!({"analyticsEnabled": false}),
            0,
        ),
        store(
            "settings-storage",
            json!({"browseSortOption": "revelation",
                "reciterPreferences": {"reciter-1": "reciter-1-hafs"}}),
            0,
        ),
    ])
}

#[test]
fn everything_a_v2_3_0_user_saved_is_there_on_the_first_native_start() {
    let install = Install::new("full");
    for name in [
        "adhkar.db",
        "playlists.db",
        "tafaseer.db",
        "translations.db",
        "uploads.db",
        "verse-annotations.db",
    ] {
        std::fs::copy(Install::golden(name), install.sqlite(name)).expect("golden database");
    }
    for file in [
        "user-recitations/user-recitation-1.mp3",
        "user-recitations/user-recitation-2.mp3",
        "user-recitations/user-recitation-3.mp3",
        "reciter-1_reciter-1-hafs_2.mp3",
    ] {
        std::fs::write(install.0.join("Documents").join(file), b"0123456789").expect("audio");
    }
    write_ios_async_storage(&install.0.join("AsyncStorage"), &stores()).expect("stores");
    let engine = install.upgrade();
    let pref = |key: &str| engine.get_preference(key.to_owned()).expect("preference");

    // The annotations keep their rewayah.
    let bookmarks = engine.list_flat_bookmarks().expect("bookmarks");
    assert_eq!(bookmarks.len(), 15);
    let warsh = bookmarks.iter().find(|b| b.verse_key == "2:2");
    assert_eq!(warsh.map(|b| b.rewayah_id), Some(RewayahId::Warsh));
    assert_eq!(
        engine
            .list_annotated_highlights()
            .expect("highlights")
            .len(),
        5
    );
    let notes = engine.list_multi_verse_notes().expect("notes");
    assert_eq!(notes.len(), 6);
    assert!(notes.iter().any(|n| n.verse_keys == ["2:1", "2:2", "2:3"]));

    // The library.
    let playlists = engine.list_playlists().expect("playlists");
    assert_eq!(playlists.iter().map(|p| p.item_count).sum::<u32>(), 6);
    assert_eq!(engine.list_favorite_adhkar().expect("adhkar").len(), 2);
    let favorites = engine.list_favorite_reciters().expect("reciters");
    assert_eq!(favorites[0].reciter_id, "reciter-2");
    let loved = engine.list_favorite_surahs().expect("loved");
    assert_eq!(loved.len(), 2);
    assert_eq!(
        loved[1].user_recitation_id.as_deref(),
        Some("user-recitation-1")
    );
    assert_eq!(engine.list_user_uploads().expect("uploads").len(), 3);
    let downloads = engine.list_downloaded_surahs().expect("downloads");
    assert_eq!(downloads.len(), 1);
    assert_eq!(downloads[0].local_path, "reciter-1_reciter-1-hafs_2.mp3");
    assert_eq!(downloads[0].file_size_bytes, 10);

    // Where the user stopped listening and reading.
    let history = engine.list_listening_history(50).expect("history");
    assert_eq!(history.len(), 2);
    assert_eq!(history[0].position_ms, 3_600_000);
    let session: Value =
        serde_json::from_str(&pref("bayaan.mainPlayerSession.v1").expect("queue")).expect("json");
    assert_eq!(session["tracks"].as_array().map(Vec::len), Some(3));
    assert_eq!(session["currentIndex"], 1);
    assert_eq!(session["positionMs"], 3_600_500);
    assert_eq!(session["repeatModeRaw"], "all");
    let reading = engine.get_mushaf_session_state().expect("session");
    assert_eq!(reading.map(|s| s.page), Some(293));
    assert_eq!(engine.list_recent_reads().expect("reads").len(), 2);

    // The settings.
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.mushaf_script, MushafScript::IndoPak);
    assert_eq!(settings.reading_theme_id, "sand");
    assert_eq!(settings.dark_reading_theme_id, "dark-amber");
    assert_eq!(settings.appearance_mode, "dark");
    assert_eq!(settings.default_reciter_id.as_deref(), Some("reciter-2"));
    assert_eq!(settings.active_translation_ids, ["clear-quran"]);
    assert_eq!(settings.active_tafseer_id.as_deref(), Some("16"));
    assert_eq!(settings.view_mode, "list");
    assert_eq!(settings.page_design, "fullscreen");
    assert!(!settings.tajweed_enabled);
    assert!(!settings.analytics_consent);
    assert_eq!(pref("ui.accentColor").as_deref(), Some("Green"));
    assert_eq!(pref("browseSortOption").as_deref(), Some("revelation"));
    assert_eq!(
        pref("reciterPreferences:reciter-1").as_deref(),
        Some("reciter-1-hafs")
    );
}

#[test]
fn a_bookmark_still_in_the_write_ahead_log_is_imported() {
    let install = Install::new("wal");
    let live = install.0.join("live.db");
    std::fs::copy(Install::golden("verse-annotations.db"), &live).expect("golden database");
    let db = Connection::open(&live).expect("open");
    db.pragma_update(None, "journal_mode", "WAL").expect("wal");
    db.execute(
        "INSERT INTO bookmarks (id, verse_key, surah_number, ayah_number, created_at, rewayah_id)
         VALUES ('new', '3:3', 3, 3, 1791410422999, 'hafs')",
        [],
    )
    .expect("bookmark");
    // The files as they stand when the system kills the app.
    let source = install.sqlite("verse-annotations.db");
    std::fs::copy(&live, &source).expect("database");
    std::fs::copy(
        install.0.join("live.db-wal"),
        install.sqlite("verse-annotations.db-wal"),
    )
    .expect("log");
    drop(db);

    let engine = install.upgrade();
    let bookmarks = engine.list_flat_bookmarks().expect("bookmarks");
    assert!(bookmarks.iter().any(|b| b.id == "new"));
    assert_eq!(bookmarks.len(), 16);
}
