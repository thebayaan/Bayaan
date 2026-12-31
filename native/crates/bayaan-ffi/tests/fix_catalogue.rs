// @ai-generated
//! The reciter catalogue refresh: the version watermark, short or empty downloads, the killswitch,
//! curated playlists and what the user saved of a reciter who has left the catalogue.

#![deny(clippy::unwrap_used)]

use std::collections::HashSet;
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_ffi::{
    BayaanEngine, FfiCatalogReciter, FfiFavoriteReciter, FfiFavoriteSurah, FfiHomeFeedOptions,
    FfiHomeShelfKind, FfiListeningHistoryEntry, FfiLocalTimeContext, FfiMemoryTier,
    FfiPlaylistTrack, FfiUserPlaylist,
};
use bayaan_models::LanguageCode;

const VERSION_9: &str = r#"{"version":9}"#;

/// An installed app: an asset root with a bundled reciter list, and the user's own directory.
struct App {
    root: PathBuf,
}

impl App {
    fn install(bundled: &[String]) -> Self {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let root = std::env::temp_dir().join(format!(
            "bayaan-fix-catalogue-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let _ = fs::remove_dir_all(&root);
        fs::create_dir_all(root.join("assets/data")).expect("asset directory");
        fs::create_dir_all(root.join("user")).expect("user directory");
        fs::write(
            root.join("assets/data/reciters-fallback.json"),
            list(bundled),
        )
        .expect("bundled list");
        Self { root }
    }

    fn path(&self, path: &str) -> String {
        self.root.join(path).to_string_lossy().into_owned()
    }

    fn launch(&self) -> Arc<BayaanEngine> {
        BayaanEngine::open_fast(
            self.path("assets"),
            Some(self.path("user/user.db")),
            LanguageCode::En,
            FfiMemoryTier::Standard4Gb,
        )
        .expect("open_fast")
    }
}

impl Drop for App {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

fn list(reciters: &[String]) -> String {
    format!("[{}]", reciters.join(","))
}

fn reciter(id: &str, name: &str) -> String {
    format!(
        r#"{{"id":"{id}","name":"{name}","rewayat":[{{"id":"{id}-hafs","name":"Hafs A'n Assem",
        "style":"murattal","server":"https://cdn.test/{id}"}}]}}"#
    )
}

fn bundled() -> Vec<String> {
    vec![reciter("kept", "Kept"), reciter("withdrawn", "Withdrawn")]
}

fn reciter_ids(engine: &BayaanEngine) -> Vec<String> {
    let mut ids: Vec<String> = engine
        .search_reciters(None, None, None, false)
        .expect("reciters")
        .into_iter()
        .map(|reciter| reciter.id)
        .collect();
    ids.sort();
    ids
}

fn should_refetch(engine: &BayaanEngine) -> bool {
    engine
        .catalog_evaluate_version_poll_response(200, VERSION_9.into())
        .expect("poll")
        .should_refetch
}

fn friday() -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_426_000_000,
        local_ymd: "2026-12-11".to_owned(),
        local_hour: 14,
        local_weekday: 6,
        tz_offset_minutes: 0,
    }
}

// ── Version watermark ───────────────────────────────────────────────────────

#[test]
fn a_version_whose_catalogue_was_never_saved_is_downloaded_again() {
    let app = App::install(&bundled());
    let engine = app.launch();
    // A merge lives in memory only.
    engine
        .load_reciters_json(list(&[reciter("versioned", "Versioned")]))
        .expect("merge");
    assert!(engine.catalog_check_version("9".into()).expect("commit"));
    assert!(should_refetch(&engine));
    drop(engine);

    let engine = app.launch();
    assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"]);
    assert!(should_refetch(&engine));

    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("versioned", "Versioned")])])
        .expect("save");
    assert!(!should_refetch(&engine));
    drop(engine);
    assert!(!should_refetch(&app.launch()));
}

#[test]
fn a_version_whose_saved_catalogue_is_damaged_or_gone_is_downloaded_again() {
    let app = App::install(&bundled());
    let engine = app.launch();
    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("versioned", "Versioned")])])
        .expect("save");
    engine.catalog_check_version("9".into()).expect("commit");
    assert!(!should_refetch(&engine));

    let saved = app.root.join("user/reciters_cache.json");
    fs::write(&saved, "[{\"id\":").expect("damage");
    assert!(should_refetch(&engine));
    fs::remove_file(&saved).expect("remove");
    assert!(should_refetch(&engine));
}

/// The Android app saves its own copy in the asset root, after the engine has been opened.
#[test]
fn a_catalogue_saved_beside_the_bundled_one_keeps_its_version() {
    let app = App::install(&bundled());
    let engine = app.launch();
    assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"]);
    engine.catalog_check_version("9".into()).expect("commit");
    fs::write(
        app.root.join("assets/data/reciters_cache.json"),
        list(&[reciter("versioned", "Versioned")]),
    )
    .expect("the app saves its copy");
    assert!(!should_refetch(&engine));
}

#[test]
fn the_killswitch_keeps_the_saved_catalogue_and_its_version() {
    let app = App::install(&bundled());
    let engine = app.launch();
    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("versioned", "Versioned")])])
        .expect("save");
    engine.catalog_check_version("9".into()).expect("commit");
    engine
        .catalog_evaluate_killswitch_response(200, r#"{"useBackendApi":false}"#.into())
        .expect("killswitch");
    assert!(!should_refetch(&engine));
}

// ── Short and empty downloads ───────────────────────────────────────────────

#[test]
fn an_empty_answer_before_the_first_lookup_keeps_the_bundled_catalogue() {
    for empty in [r#"[]"#, r#"{"data":[]}"#] {
        let app = App::install(&bundled());
        let engine = app.launch();
        assert_eq!(engine.load_reciters_json(empty.into()).expect("merge"), 2);
        assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"], "{empty}");
    }
}

// ── Killswitch ──────────────────────────────────────────────────────────────

#[test]
fn the_killswitch_is_only_named_with_an_api_key() {
    let engine = BayaanEngine::open_fast(
        App::install(&bundled()).path("assets"),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast");
    let plan = |key: Option<&str>| {
        engine.catalog_plan_api_sync(
            Some("https://api.test".into()),
            key.map(str::to_owned),
            Some("https://cdn.test/killswitch.json".into()),
            None,
            false,
            10_000,
        )
    };
    for key in [None, Some(""), Some("$(BAYAAN_API_KEY)")] {
        assert_eq!(plan(key).killswitch_url, None, "{key:?}");
    }
    assert_eq!(
        plan(Some("key")).killswitch_url.as_deref(),
        Some("https://cdn.test/killswitch.json")
    );
}

// ── Curated playlists ───────────────────────────────────────────────────────

#[test]
fn a_curated_playlist_picks_its_reciter_with_the_seed() {
    let names = [
        "Mishary Alafasi",
        "Saud Al-Shuraim",
        "Yasser Al-Dosari",
        "Saad Al-Ghamdi",
        "Mohammed Ayyub",
    ];
    let reciters: Vec<String> = names
        .iter()
        .enumerate()
        .map(|(row, name)| reciter(&format!("r{row}"), name))
        .collect();
    let app = App::install(&reciters);
    let engine = app.launch();
    let pick = |seed: i64| {
        engine
            .resolve_reciter_for_system_playlist_seeded("friday-essentials".into(), seed)
            .expect("resolve")
            .expect("a reciter")
            .reciter
            .id
    };
    let picks: HashSet<String> = (0..200).map(pick).collect();
    assert_eq!(picks.len(), names.len());
    assert_eq!(pick(1_797_426_000_000), pick(1_797_426_000_000));
    assert!(
        engine
            .resolve_reciter_for_system_playlist_seeded("no-such-playlist".into(), 1)
            .expect("resolve")
            .is_none()
    );
}

// ── A reciter who has left the catalogue ────────────────────────────────────

fn save_everything_of(engine: &BayaanEngine, reciter_id: &str) {
    let rewayat_id = format!("{reciter_id}-hafs");
    engine
        .add_favorite_reciter(FfiFavoriteReciter {
            reciter_id: reciter_id.into(),
            rewayat_id: None,
            created_at_ms: 1,
        })
        .expect("favourite");
    engine
        .add_favorite_surah(FfiFavoriteSurah {
            id: "loved".into(),
            surah_number: 18,
            reciter_id: Some(reciter_id.into()),
            rewayat_id: Some(rewayat_id.clone()),
            user_recitation_id: None,
            created_at_ms: 2,
        })
        .expect("loved");
    engine
        .record_listening_history(
            FfiListeningHistoryEntry {
                id: format!("{reciter_id}:{rewayat_id}:36"),
                reciter_id: reciter_id.into(),
                rewayat_id: Some(rewayat_id.clone()),
                surah_number: Some(36),
                position_ms: 5_000,
                duration_ms: 60_000,
                is_user_upload: false,
                user_recitation_id: None,
                title_override: None,
                artist_override: None,
                play_count: 1,
                updated_at_ms: 3,
            },
            true,
        )
        .expect("recent");
    engine
        .create_playlist(FfiUserPlaylist {
            id: "mine".into(),
            name: "Mine".into(),
            description: None,
            color: "#000000".into(),
            item_count: 0,
            created_at_ms: 4,
            updated_at_ms: 4,
        })
        .expect("playlist");
    engine
        .add_playlist_track(FfiPlaylistTrack {
            id: "item".into(),
            playlist_id: "mine".into(),
            surah_number: 67,
            reciter_id: reciter_id.into(),
            rewayat_id: Some(rewayat_id),
            user_recitation_id: None,
            order_index: 0,
            added_at_ms: 5,
        })
        .expect("track");
}

fn assert_saved_data_is_whole(engine: &BayaanEngine, reciter_id: &str) {
    let favorites = engine.list_favorite_reciters().expect("favourites");
    assert_eq!(favorites.len(), 1);
    assert_eq!(favorites[0].reciter_id, reciter_id);
    let loved = engine.list_favorite_surahs().expect("loved");
    assert_eq!(loved[0].reciter_id.as_deref(), Some(reciter_id));
    let recents = engine.list_listening_history(10).expect("recents");
    assert_eq!(recents[0].reciter_id, reciter_id);
    let tracks = engine
        .list_playlist_tracks("mine".into())
        .expect("playlist");
    assert_eq!(tracks[0].reciter_id, reciter_id);
}

fn favourites_shelf(engine: &BayaanEngine) -> Vec<String> {
    engine
        .get_home_feed(friday())
        .expect("home feed")
        .shelves
        .into_iter()
        .find(|shelf| shelf.kind == FfiHomeShelfKind::Favorites)
        .map(|shelf| shelf.reciters.into_iter().map(|r| r.id).collect())
        .unwrap_or_default()
}

/// The favorites shelf of the feed the Home screens draw.
fn home_screen_favourite_reciters(engine: &BayaanEngine) -> Vec<FfiCatalogReciter> {
    let options = FfiHomeFeedOptions {
        session_seed: 1,
        reciters_view_open_count: 1,
        timestamps_registry_loaded: true,
        active_adhkar_session: None,
        is_audio_playing: false,
        row_config: None,
        last_completed_recitation: None,
        custom_pinned_items: Vec::new(),
        recent_limit: 12,
    };
    engine
        .build_rich_home_feed(friday(), options)
        .expect("home feed")
        .shelves
        .into_iter()
        .find(|shelf| shelf.kind == FfiHomeShelfKind::Favorites)
        .map(|shelf| shelf.reciters)
        .unwrap_or_default()
}

/// The favorites of the Home screens: id, name and how many rewayat.
fn home_screen_favourites(engine: &BayaanEngine) -> Vec<(String, String, usize)> {
    home_screen_favourite_reciters(engine)
        .into_iter()
        .map(|r| (r.id, r.name, r.rewayat.len()))
        .collect()
}

#[test]
fn what_the_user_saved_of_a_withdrawn_reciter_stays_and_breaks_no_screen() {
    let app = App::install(&bundled());
    let engine = app.launch();
    save_everything_of(&engine, "withdrawn");
    assert_eq!(favourites_shelf(&engine), ["withdrawn"]);

    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("kept", "Kept")])])
        .expect("sync");
    drop(engine);

    let engine = app.launch();
    assert_eq!(reciter_ids(&engine), ["kept"]);
    assert_eq!(
        engine.get_reciter("withdrawn".into()).expect("lookup"),
        None
    );
    assert_saved_data_is_whole(&engine, "withdrawn");
    // The favourite stays on Home, as RN shows the copy it saved, named from the list the app came
    // with and with nothing to play.
    assert_eq!(favourites_shelf(&engine), ["withdrawn"]);
    assert_eq!(
        home_screen_favourites(&engine),
        [("withdrawn".to_owned(), "Withdrawn".to_owned(), 0)]
    );
    engine.build_widget_snapshot(friday()).expect("widgets");
    engine
        .car_voice_search(None, None, false, false, 10, friday())
        .expect("car");
    assert!(
        engine
            .search_reciters(None, None, None, true)
            .expect("favourites screen")
            .is_empty()
    );
    assert!(
        engine
            .build_surah_audio_url("withdrawn".into(), Some("withdrawn-hafs".into()), 36)
            .is_err()
    );

    // The reciter is back with the next sync, and so is the favourite.
    engine
        .replace_reciters_from_api_pages(vec![list(&bundled())])
        .expect("sync");
    assert_eq!(favourites_shelf(&engine), ["withdrawn"]);
    assert_eq!(
        home_screen_favourites(&engine),
        [("withdrawn".to_owned(), "Withdrawn".to_owned(), 1)]
    );
}

// The apps title a recent's card with the name of the favourite on the same screen.
#[test]
fn a_withdrawn_favourite_the_shipped_list_lacks_takes_the_name_saved_with_a_recent() {
    let app = App::install(&bundled());
    let engine = app.launch();
    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("newcomer", "Newcomer")])])
        .expect("sync");
    save_everything_of(&engine, "newcomer");
    let mut recent = engine.list_listening_history(1).expect("recents").remove(0);
    // A newer upload is tagged with the reciter. Its artist is the tag of the file, not his name.
    let mut upload = recent.clone();
    upload.id = "upload-take".into();
    upload.is_user_upload = true;
    upload.user_recitation_id = Some("take".into());
    upload.artist_override = Some("Tag of the file".into());
    upload.updated_at_ms += 2;
    recent.artist_override = Some("Sheikh Saved Name".into());
    recent.updated_at_ms += 1;
    engine
        .record_listening_history(recent, false)
        .expect("recent");
    engine
        .record_listening_history(upload, true)
        .expect("upload");
    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("kept", "Kept")])])
        .expect("sync");

    assert_eq!(
        home_screen_favourites(&engine),
        [("newcomer".to_owned(), "Sheikh Saved Name".to_owned(), 0)]
    );
    // Arabic shows the saved name too.
    assert_eq!(home_screen_favourite_reciters(&engine)[0].name_arabic, None);
}

#[test]
fn a_listed_favourite_with_nothing_to_play_keeps_its_name() {
    let app = App::install(&bundled());
    let engine = app.launch();
    let silent = r#"{"id":"silent","name":"Listed No Stream","rewayat":[]}"#.to_owned();
    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("kept", "Kept"), silent])])
        .expect("sync");
    engine
        .add_favorite_reciter(FfiFavoriteReciter {
            reciter_id: "silent".into(),
            rewayat_id: None,
            created_at_ms: 1,
        })
        .expect("favourite");

    assert_eq!(
        home_screen_favourites(&engine),
        [("silent".to_owned(), "Listed No Stream".to_owned(), 0)]
    );
}

/// The car's Jump back in line under a recent of `reciter_id`, once the catalogue no longer has him.
fn withdrawn_recent_subtitle(saved_name: Option<&str>) -> Option<String> {
    let app = App::install(&bundled());
    let engine = app.launch();
    save_everything_of(&engine, "withdrawn");
    let mut recent = engine.list_listening_history(1).expect("recents").remove(0);
    recent.artist_override = saved_name.map(str::to_owned);
    recent.updated_at_ms += 1;
    engine
        .record_listening_history(recent, false)
        .expect("recent");
    engine
        .replace_reciters_from_api_pages(vec![list(&[reciter("kept", "Kept")])])
        .expect("sync");
    let car = engine.car_build_snapshot(friday()).expect("car");
    assert!(!car.snapshot_json.contains(r#""subtitle":"withdrawn""#));
    let json: serde_json::Value = serde_json::from_str(&car.snapshot_json).expect("json");
    find_item(&json, "recent:withdrawn:withdrawn-hafs:36")
        .expect("recent card")
        .get("subtitle")
        .and_then(|v| v.as_str())
        .map(str::to_owned)
}

fn find_item<'a>(json: &'a serde_json::Value, id: &str) -> Option<&'a serde_json::Value> {
    if json.get("id").and_then(|v| v.as_str()) == Some(id) {
        return Some(json);
    }
    match json {
        serde_json::Value::Array(items) => items.iter().find_map(|v| find_item(v, id)),
        serde_json::Value::Object(map) => map.values().find_map(|v| find_item(v, id)),
        _ => None,
    }
}

#[test]
fn a_recent_of_a_withdrawn_reciter_never_shows_his_id() {
    assert_eq!(
        withdrawn_recent_subtitle(Some("Saved Name")).as_deref(),
        Some("Saved Name")
    );
    assert_eq!(withdrawn_recent_subtitle(None), None);
}
