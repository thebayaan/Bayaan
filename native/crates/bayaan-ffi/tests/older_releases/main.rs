// @ai-generated
//! Updates that skip releases: straight from React Native v1.3.2, v2.0.1, v2.1.2, v2.2.1 or v2.4.0.
//!
//! The fixtures were written by the stores and services of those releases, driven by one made-up
//! user. The adhkar of the app itself are left out.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::Arc;

use bayaan_db::async_storage::write_ios_async_storage;
use bayaan_db::mmkv_v4::MmkvV4Builder;
use bayaan_ffi::{BayaanEngine, BayaanEngineConfig, FfiIosMigrationPaths};
use bayaan_models::{MushafScript, RewayahId};
use rusqlite::Connection;
use serde_json::{Value, json};

struct Install {
    dir: PathBuf,
    engine: Arc<BayaanEngine>,
}

impl Drop for Install {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

fn reciter(id: &str) -> Value {
    json!({"id": id, "name": format!("Reciter {id}"), "date": null, "image_url": null,
        "rewayat": [{"id": format!("{id}-hafs"), "reciter_id": id, "name": "Hafs A'n Assem",
            "style": "murattal", "server": format!("https://cdn/{id}"), "surah_total": 4,
            "surah_list": [1, 2, 3, 4], "source_type": "x", "created_at": "2024"}]})
}

fn update_from(release: &str, test: &str) -> Install {
    let fixture = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("tests/older_releases/fixtures")
        .join(format!("{release}.json"));
    let saved: Value =
        serde_json::from_slice(&std::fs::read(fixture).expect("fixture")).expect("json");
    let dir = std::env::temp_dir().join(format!("bayaan_{release}_{test}_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&dir);
    let documents = dir.join("Documents");
    std::fs::create_dir_all(documents.join("SQLite")).expect("sqlite dir");
    std::fs::create_dir_all(documents.join("mmkv")).expect("mmkv dir");

    for (name, lines) in saved["databases"].as_object().expect("databases") {
        let db = Connection::open(documents.join("SQLite").join(name)).expect("database");
        db.pragma_update(None, "foreign_keys", "OFF")
            .expect("pragma");
        for line in lines.as_array().expect("lines") {
            db.execute_batch(line.as_str().expect("sql")).expect("sql");
        }
    }
    let stores: BTreeMap<String, String> = saved["stores"]
        .as_object()
        .expect("stores")
        .iter()
        .map(|(key, value)| {
            let text = value
                .as_str()
                .map_or_else(|| value.to_string(), str::to_owned);
            (key.clone(), text)
        })
        .collect();
    write_ios_async_storage(&dir.join("AsyncStorage"), &stores).expect("stores");
    if let Some(session) = saved["mmkv"]["mushaf-session"].as_object() {
        let mut store = MmkvV4Builder::new();
        store.put_f64(
            "lastReadPage",
            session["lastReadPage"].as_f64().expect("page"),
        );
        store.put_bool("lastScreenWasMushaf", true);
        store
            .write_to_dir(&documents.join("mmkv"), "mushaf-session")
            .expect("session");
    }
    std::fs::write(documents.join("rec-a_rec-a-hafs_2.mp3"), b"0123456789").expect("download");

    let path = |name: &str| dir.join(name).to_string_lossy().into_owned();
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(path("user.db")),
        ..BayaanEngineConfig::default()
    })
    .expect("engine");
    engine
        .load_reciters_json(json!([reciter("rec-a"), reciter("rec-b")]).to_string())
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
    assert!(check.passed, "{release}: {:?}", check.mismatches);
    Install { dir, engine }
}

#[test]
fn the_library_of_every_older_release_is_there() {
    for release in ["v1.3.2", "v2.0.1", "v2.1.2", "v2.2.1", "v2.4.0"] {
        let install = update_from(release, "library");
        let engine = &install.engine;

        let mut favorites: Vec<String> = engine
            .list_favorite_reciters()
            .expect("favorites")
            .into_iter()
            .map(|r| r.reciter_id)
            .collect();
        favorites.sort();
        assert_eq!(favorites, ["rec-a", "rec-b"], "{release}");
        let playlists = engine.list_playlists().expect("playlists");
        assert_eq!(playlists.len(), 2, "{release}");
        assert_eq!(playlists.iter().map(|p| p.item_count).sum::<u32>(), 2);
        let downloads = engine.list_downloaded_surahs().expect("downloads");
        assert_eq!(downloads.len(), 1, "{release}");
        assert_eq!(downloads[0].file_size_bytes, 10, "{release}");
        assert_eq!(engine.list_favorite_adhkar().expect("adhkar").len(), 2);
        let history = engine.list_listening_history(50).expect("history");
        assert_eq!(history.len(), 2, "{release}");
        assert_eq!(history[0].position_ms, 3_960_000, "{release}");

        // Uploads, annotations and the reader came with v2.0.
        let has_reader = release != "v1.3.2";
        let count = |n: usize| if has_reader { n } else { 0 };
        let loved = engine.list_favorite_surahs().expect("loved");
        assert_eq!(loved.len(), 2 + count(1), "{release}");
        let uploads = engine.list_user_uploads().expect("uploads");
        assert_eq!(uploads.len(), count(2), "{release}");
        let bookmarks = engine.list_flat_bookmarks().expect("bookmarks");
        assert_eq!(bookmarks.len(), count(2), "{release}");
        let highlights = engine.list_annotated_highlights().expect("highlights");
        assert_eq!(highlights.len(), count(2), "{release}");
        let notes = engine.list_multi_verse_notes().expect("notes");
        assert_eq!(notes.len(), count(3), "{release}");
        assert_eq!(
            notes.iter().filter(|n| n.verse_keys.len() == 2).count(),
            count(1),
            "{release}"
        );
        let page = engine.get_mushaf_session_state().expect("session");
        assert_eq!(page.map(|s| s.page), has_reader.then_some(293), "{release}");
        // Bookmarks know their rewayah since v2.2.
        let warsh = bookmarks
            .iter()
            .any(|b| b.verse_key == "18:10" && b.rewayah_id == RewayahId::Warsh);
        assert_eq!(warsh, matches!(release, "v2.2.1" | "v2.4.0"), "{release}");
    }
}

#[test]
fn the_settings_of_every_older_release_are_those_the_old_app_would_show_today() {
    for release in ["v1.3.2", "v2.0.1", "v2.1.2", "v2.2.1", "v2.4.0"] {
        let install = update_from(release, "settings");
        let settings = install.engine.get_app_settings().expect("settings");
        assert_eq!(settings.appearance_mode, "dark", "{release}");
        assert_eq!(
            settings.default_reciter_id.as_deref(),
            Some("rec-b"),
            "{release}"
        );

        // v1.3.2 had one script only, and today's app takes such a user to the 1421 Mushaf.
        let script = if release == "v1.3.2" {
            MushafScript::Madani1421
        } else {
            MushafScript::IndoPak
        };
        assert_eq!(settings.mushaf_script, script, "{release}");
        assert_eq!(settings.last_screen_was_mushaf, release != "v1.3.2");

        // Lists, translations, tafseer and word by word came with v2.1.
        let has_list = !matches!(release, "v1.3.2" | "v2.0.1");
        assert_eq!(
            settings.view_mode,
            if has_list { "list" } else { "mushaf" },
            "{release}"
        );
        assert_eq!(settings.show_wbw, has_list, "{release}");
        assert_eq!(settings.active_tafseer_id.as_deref(), Some("169"));
        assert_eq!(
            settings.active_translation_ids,
            [if has_list { "en.sahih" } else { "saheeh" }],
            "{release}"
        );

        // The queue is saved since v2.1.
        let queue = install
            .engine
            .get_preference("bayaan.mainPlayerSession.v1".to_owned())
            .expect("preference");
        assert_eq!(queue.is_some(), has_list, "{release}");
    }
}
