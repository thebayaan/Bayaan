// @ai-generated
//! The reciter catalogue across syncs and launches, surah downloads, and background hydration.

#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Arc, Mutex, Weak};

use bayaan_ffi::{BayaanEngine, BayaanEngineObserver, FfiEngineEvent, FfiMemoryTier};
use bayaan_models::{
    BayaanError, DownloadCommitAction, DownloadRetryDecision, DownloadSpec, DownloadState,
    LanguageCode, VerseKey,
};

/// An installed app: an asset root with a bundled reciter list, and the user's own directory.
struct App {
    root: PathBuf,
}

impl App {
    fn install(bundled_reciters: &[String]) -> Self {
        static NEXT: AtomicU64 = AtomicU64::new(0);
        let root = std::env::temp_dir().join(format!(
            "bayaan-catalogue-{}-{}",
            std::process::id(),
            NEXT.fetch_add(1, Ordering::Relaxed)
        ));
        let app = Self { root };
        app.write(
            "assets/data/reciters-fallback.json",
            &list(bundled_reciters),
        );
        fs::create_dir_all(app.root.join("user")).expect("user directory");
        app
    }

    fn write(&self, path: &str, content: &str) {
        let path = self.root.join(path);
        fs::create_dir_all(path.parent().expect("parent")).expect("directory");
        fs::write(path, content).expect("write file");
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

fn page(reciters: &[String], total_pages: u32) -> String {
    let data = list(reciters);
    format!(r#"{{"data":{data},"meta":{{"total_pages":{total_pages}}}}}"#)
}

fn reciter(id: &str, rewayat: &[String]) -> String {
    let rewayat = list(rewayat);
    format!(r#"{{"id":"{id}","name":"{id}","rewayat":{rewayat}}}"#)
}

fn rewayah(id: &str, name: &str, surahs: &[u16]) -> String {
    format!(
        r#"{{"id":"{id}","name":"{name}","style":"murattal","server":"https://cdn.test/{id}","surah_list":{surahs:?}}}"#
    )
}

fn bundled() -> Vec<String> {
    ["kept", "withdrawn"]
        .map(|id| reciter(id, &[rewayah(&format!("{id}-bundled"), "Hafs", &[1])]))
        .to_vec()
}

/// What the backend returns now: `withdrawn` is gone, `kept` has a new stream, `added` is new, and
/// `kept` moved to page 2 while the pages were being fetched.
fn synced_pages() -> Vec<String> {
    let kept = reciter("kept", &[rewayah("kept-live", "Hafs", &[1])]);
    let added = reciter("added", &[rewayah("added-live", "Hafs", &[1])]);
    vec![
        page(std::slice::from_ref(&kept), 2),
        page(&[kept, added], 2),
    ]
}

fn reciter_ids(engine: &BayaanEngine) -> Vec<String> {
    engine
        .search_reciters(None, None, None, false)
        .expect("reciters")
        .into_iter()
        .map(|reciter| reciter.id)
        .collect()
}

/// Records the reciters that a screen would read when it hears that the catalogue changed, and
/// counts the hydration events.
struct Screen {
    engine: Weak<BayaanEngine>,
    seen: Arc<Mutex<Seen>>,
}

#[derive(Default)]
struct Seen {
    catalogues: Vec<Vec<String>>,
    hydrations: usize,
}

impl Screen {
    fn attach(engine: &Arc<BayaanEngine>) -> Arc<Mutex<Seen>> {
        let seen = Arc::new(Mutex::new(Seen::default()));
        engine
            .set_observer(Box::new(Self {
                engine: Arc::downgrade(engine),
                seen: Arc::clone(&seen),
            }))
            .expect("set_observer");
        seen
    }
}

impl BayaanEngineObserver for Screen {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        let engine = self.engine.upgrade().expect("engine");
        let mut seen = self.seen.lock().expect("seen");
        match event {
            FfiEngineEvent::CatalogUpdated { .. } => seen.catalogues.push(reciter_ids(&engine)),
            FfiEngineEvent::AssetsHydrated { .. } => seen.hydrations += 1,
            _ => {}
        }
    }
}

// ── Catalogue sync ──────────────────────────────────────────────────────────

#[test]
fn a_finished_sync_replaces_the_catalogue_and_survives_a_relaunch() {
    let app = App::install(&bundled());
    let engine = app.launch();
    assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"]);

    let count = engine
        .replace_reciters_from_api_pages(synced_pages())
        .expect("sync");
    assert_eq!(count, 2);
    assert_eq!(reciter_ids(&engine), ["kept", "added"]);
    assert!(engine.catalog_check_version("9".into()).expect("commit"));
    drop(engine);

    // Version 9 is not fetched again, so what it held must still be here.
    let engine = app.launch();
    let poll = engine
        .catalog_evaluate_version_poll_response(200, r#"{"version":9}"#.into())
        .expect("poll");
    assert!(!poll.should_refetch);
    assert_eq!(reciter_ids(&engine), ["kept", "added"]);
    assert_eq!(
        engine
            .build_surah_audio_url("kept".into(), None, 1)
            .as_deref(),
        Ok("https://cdn.test/kept-live/001.mp3")
    );
}

#[test]
fn a_reciter_who_left_the_catalogue_keeps_the_name_in_what_the_user_saved() {
    let app = App::install(&bundled());
    let engine = app.launch();
    engine
        .replace_reciters_from_api_pages(synced_pages())
        .expect("sync");
    drop(engine);

    let engine = app.launch();
    assert_eq!(reciter_ids(&engine), ["kept", "added"]);
    let name = |id: &str| engine.reciter_display_name(id.into(), false).expect("name");
    assert_eq!(name("withdrawn").as_deref(), Some("withdrawn"));
    assert_eq!(name("added").as_deref(), Some("added"));
    assert_eq!(name("never-there"), None);
}

#[test]
fn a_sync_that_failed_half_way_changes_nothing() {
    // Merged on its own, this page would add a reciter.
    let good = synced_pages().remove(1);
    for pages in [
        vec![good.clone(), "<html>502 Bad Gateway</html>".to_owned()],
        vec![good, r#"{"data":[{"id":"no-name"}]}"#.to_owned()],
        vec![page(&[], 1)],
        vec![],
    ] {
        let app = App::install(&bundled());
        let engine = app.launch();
        assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"]);
        let seen = Screen::attach(&engine);

        let result = engine.replace_reciters_from_api_pages(pages.clone());
        assert!(result.is_err(), "{pages:?} must be refused");
        assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"]);
        assert!(seen.lock().expect("seen").catalogues.is_empty());
        drop(engine);
        assert_eq!(reciter_ids(&app.launch()), ["kept", "withdrawn"]);
    }
}

#[test]
fn a_damaged_saved_catalogue_falls_back_to_the_bundled_one() {
    let app = App::install(&bundled());
    app.launch()
        .replace_reciters_from_api_pages(synced_pages())
        .expect("sync");
    let saved = app.root.join("user/reciters_cache.json");
    let whole = fs::read_to_string(&saved).expect("the sync saved its list");
    fs::write(&saved, &whole[..whole.len() / 2]).expect("truncate");

    assert_eq!(reciter_ids(&app.launch()), ["kept", "withdrawn"]);
}

#[test]
fn screens_hear_about_a_sync_only_when_it_changed_something() {
    let app = App::install(&bundled());
    let engine = app.launch();
    assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"]);
    let seen = Screen::attach(&engine);

    for _ in 0..2 {
        engine
            .replace_reciters_from_api_pages(synced_pages())
            .expect("sync");
    }
    let merged = list(&[reciter("merged", &[rewayah("merged-live", "Hafs", &[1])])]);
    for _ in 0..2 {
        engine.load_reciters_json(merged.clone()).expect("merge");
    }

    let expected: [&[&str]; 2] = [&["kept", "added"], &["added", "kept", "merged"]];
    assert_eq!(seen.lock().expect("seen").catalogues, expected);
}

#[test]
fn the_killswitch_holds_the_bundled_catalogue_until_the_next_sync() {
    let app = App::install(&bundled());
    let engine = app.launch();
    let sync = || {
        engine
            .replace_reciters_from_api_pages(synced_pages())
            .expect("sync")
    };
    // Android reloads the asset root when it has unpacked or downloaded files.
    let reload = || {
        engine
            .reload_assets_dir(app.path("assets"), None)
            .expect("reload")
    };

    sync();
    reload();
    assert_eq!(reciter_ids(&engine), ["kept", "added"]);

    let off = engine
        .catalog_evaluate_killswitch_response(200, r#"{"useBackendApi":false}"#.into())
        .expect("killswitch");
    assert!(off.fallback_applied);
    reload();
    assert_eq!(reciter_ids(&engine), ["kept", "withdrawn"]);

    sync();
    reload();
    assert_eq!(reciter_ids(&engine), ["kept", "added"]);
}

// ── Streams and downloads ───────────────────────────────────────────────────

/// Two traits of real reciters in one: Hafs is not the first rewayah (Abdulbasit Abdulsamad), and it
/// does not have every surah (Rachid Belalya).
fn app_with_a_partial_hafs() -> App {
    App::install(&[reciter(
        "qari",
        &[
            rewayah("qari-warsh", "Warsh A'n Nafi'", &[1, 2]),
            rewayah("qari-hafs", "Hafs A'n Assem", &[1, 3]),
        ],
    )])
}

#[test]
fn a_saved_surah_is_the_recitation_that_was_playing() {
    let app = app_with_a_partial_hafs();
    let engine = app.launch();
    for (rewayat_id, surah, stream) in [
        (None, 1, "qari-warsh"),
        (None, 2, "qari-warsh"),
        (None, 3, "qari-hafs"),
        (Some(""), 2, "qari-warsh"),
        (Some("qari-hafs"), 1, "qari-hafs"),
    ] {
        let rewayat_id = rewayat_id.map(str::to_owned);
        let url = format!("https://cdn.test/{stream}/{surah:03}.mp3");
        assert_eq!(
            engine.build_surah_audio_url("qari".into(), rewayat_id.clone(), surah),
            Ok(url.clone()),
            "streaming {rewayat_id:?} {surah}"
        );
        let plan = engine
            .download_plan_surah("qari".into(), rewayat_id.clone(), surah, app.path("user"))
            .expect("plan");
        assert_eq!(plan.specs[0].url, url, "saving {rewayat_id:?} {surah}");
    }
}

#[test]
fn a_recitation_that_is_not_there_is_refused_not_swapped() {
    let app = app_with_a_partial_hafs();
    let engine = app.launch();
    for (rewayat_id, surah, missing) in [
        (Some("withdrawn-rewayah"), 1, "rewayat"),
        (Some("qari-hafs"), 2, "reciter_surah"),
        (None, 4, "reciter_surah"),
    ] {
        let rewayat_id = rewayat_id.map(str::to_owned);
        let plan =
            engine.download_plan_surah("qari".into(), rewayat_id.clone(), surah, app.path("user"));
        assert!(
            matches!(&plan, Err(BayaanError::NotFound { entity, .. }) if entity == missing),
            "saving {rewayat_id:?} {surah} gave {plan:?}"
        );
        let url = engine.build_surah_audio_url("qari".into(), rewayat_id, surah);
        assert!(
            matches!(&url, Err(BayaanError::NotFound { entity, .. }) if entity == missing),
            "streaming surah {surah} gave {url:?}"
        );
    }
}

/// Enqueues a surah and starts its transfer, as the platform executors do.
fn start_download(app: &App, engine: &BayaanEngine) -> DownloadSpec {
    let plan = engine
        .download_plan_surah("qari".into(), None, 1, app.path("user"))
        .expect("plan");
    engine.download_enqueue_plan(plan.clone()).expect("enqueue");
    let spec = plan.specs[0].clone();
    engine
        .download_mark_started(spec.task_id.clone())
        .expect("start");
    spec
}

fn finish_download(engine: &BayaanEngine, spec: &DownloadSpec, content: &str) -> DownloadState {
    fs::write(&spec.part_path, content).expect("staged file");
    engine
        .download_on_completed(spec.task_id.clone(), Some(8))
        .expect("completed");
    engine.download_list_tasks().expect("tasks")[0].state
}

#[test]
fn a_failed_download_can_be_retried() {
    let app = app_with_a_partial_hafs();
    let engine = app.launch();
    let spec = start_download(&app, &engine);
    let retry = || {
        let status = engine
            .download_resume(spec.task_id.clone())
            .expect("resume");
        assert_eq!(
            (status.state, status.attempt, status.error_code),
            (DownloadState::Pending, 0, None)
        );
        engine
            .download_mark_started(spec.task_id.clone())
            .expect("start again");
        let progress = engine
            .download_on_progress(spec.task_id.clone(), 4, Some(8))
            .expect("progress");
        assert_eq!(progress.map(|status| status.bytes_done), Some(4));
    };

    // The connection drops until the engine gives up.
    while let DownloadRetryDecision::Retry { .. } = engine
        .download_on_failed(spec.task_id.clone(), "network".into(), "lost".into(), None)
        .expect("failed")
    {
        engine
            .download_mark_started(spec.task_id.clone())
            .expect("next attempt");
    }
    retry();
    // This time the file arrives cut short.
    assert_eq!(
        finish_download(&engine, &spec, "4321"),
        DownloadState::Failed
    );
    retry();
    assert_eq!(
        finish_download(&engine, &spec, "87654321"),
        DownloadState::Completed
    );
    assert!(Path::new(&spec.final_path).is_file());
}

#[test]
fn resuming_does_not_revive_a_finished_or_cancelled_download() {
    let app = app_with_a_partial_hafs();
    let engine = app.launch();
    let spec = start_download(&app, &engine);
    engine
        .download_cancel(spec.task_id.clone())
        .expect("cancel");
    let resumed = engine
        .download_resume(spec.task_id.clone())
        .expect("resume");
    assert_eq!(resumed.state, DownloadState::Cancelled);

    let spec = start_download(&app, &engine);
    finish_download(&engine, &spec, "87654321");
    let resumed = engine
        .download_resume(spec.task_id.clone())
        .expect("resume");
    assert_eq!(resumed.state, DownloadState::Completed);
    let again = engine
        .download_on_completed(spec.task_id, None)
        .expect("completed twice");
    assert!(matches!(
        again,
        DownloadCommitAction::AlreadyComplete { .. }
    ));
}

#[test]
fn a_batch_plays_in_the_order_it_was_asked_for() {
    let app = App::install(&[reciter(
        "qari",
        &[rewayah("qari-hafs", "Hafs A'n Assem", &[1, 2, 3])],
    )]);
    let engine = app.launch();
    let specs: Vec<DownloadSpec> = [3, 1, 2]
        .into_iter()
        .map(|surah| {
            let plan = engine
                .download_plan_surah("qari".into(), None, surah, app.path("user"))
                .expect("plan");
            engine.download_enqueue_plan(plan.clone()).expect("enqueue");
            plan.specs[0].clone()
        })
        .collect();
    // The iPhone runs several transfers at once, and the shortest surah ends first.
    for spec in specs.iter().rev() {
        engine
            .download_mark_started(spec.task_id.clone())
            .expect("start");
        fs::write(&spec.part_path, "12345678").expect("staged file");
        engine
            .download_on_completed(spec.task_id.clone(), Some(8))
            .expect("completed");
    }

    let queue = engine
        .build_downloads_play_all_queue(app.path("user"))
        .expect("queue");
    let surahs: Vec<u16> = queue.iter().map(|item| item.surah_number).collect();
    assert_eq!(surahs, [3, 1, 2]);
}

// ── Hydration ───────────────────────────────────────────────────────────────

#[test]
fn a_damaged_database_does_not_stop_hydration() {
    let app = App::install(&bundled());
    // Each of these alone used to stop it.
    for database in [
        "assets/databases/timestamps.db",
        "assets/databases/quran-search-v1.db",
        "assets/databases/irab-v2.db",
        "user/translations.db",
        "user/tafaseer.db",
    ] {
        app.write(database, &"not a database".repeat(64));
    }
    let engine = app.launch();
    let seen = Screen::attach(&engine);

    let report = engine
        .hydrate_background(None)
        .expect("hydration goes past the damaged files");
    assert!(engine.is_hydrated());
    assert_eq!(seen.lock().expect("seen").hydrations, 1);
    assert_eq!(report.reciters_count, 2);
    assert!(!report.timestamps_loaded && !report.search_loaded && !report.irab_loaded);

    // The screen that needs a damaged file still hears about it.
    let first_verse = VerseKey::new(1, 1).expect("1:1");
    assert!(engine.irab_for_verse(first_verse).is_err());
    // Downloaded editions can be fetched again, so their database starts over.
    assert!(engine.list_translation_catalog(None).is_ok());
}

#[test]
fn a_damaged_user_database_does_not_stop_an_asset_reload() {
    let app = App::install(&bundled());
    app.write("user/translations.db", &"not a database".repeat(64));
    app.write("user/tafaseer.db", &"not a database".repeat(64));
    let engine = app.launch();
    let seen = Screen::attach(&engine);

    // Android's first launch after an update takes this path instead of `hydrate_background`.
    engine
        .reload_assets_dir(app.path("assets"), None)
        .expect("reload goes past the damaged files");
    assert!(engine.is_hydrated());
    assert_eq!(seen.lock().expect("seen").hydrations, 1);
}
