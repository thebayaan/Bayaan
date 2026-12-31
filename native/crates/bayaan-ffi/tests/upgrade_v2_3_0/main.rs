// @ai-generated
//! A full React Native v2.3.0 install, with its golden databases and its stores in the shapes the
//! app saves them, read back through the API the native apps use.

mod first_start;
mod killed;
mod later;
mod quran_foundation;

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

    /// The databases, audio files and stores of a full install.
    fn fill(&self) {
        let install = self;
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
    }

    fn open(&self) -> Arc<BayaanEngine> {
        let engine = BayaanEngine::new(BayaanEngineConfig {
            user_db_path: Some(self.0.join("user.db").to_string_lossy().into_owned()),
            ..BayaanEngineConfig::default()
        })
        .expect("engine");
        engine
            .load_reciters_json(json!([reciter("reciter-1"), reciter("reciter-2")]).to_string())
            .expect("catalogue");
        engine
    }

    fn paths(&self) -> FfiIosMigrationPaths {
        let path = |name: &str| self.0.join(name).to_string_lossy().into_owned();
        FfiIosMigrationPaths {
            documents_dir: path("Documents"),
            sqlite_dir: path("Documents/SQLite"),
            async_storage_dir: path("AsyncStorage"),
            app_group_dir: path("AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        }
    }

    fn import(&self, engine: &BayaanEngine) {
        engine
            .migrate_ios_rn_v2(self.paths(), None)
            .expect("import");
        let check = engine
            .verify_ios_rn_v2_migration(self.paths())
            .expect("verify");
        assert!(check.passed, "{:?}", check.mismatches);
    }

    fn upgrade(&self) -> Arc<BayaanEngine> {
        let engine = self.open();
        self.import(&engine);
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
