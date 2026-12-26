// @ai-generated
//! Regression tests for the React Native upgrade and the offline editions it brings over.

#![deny(clippy::unwrap_used)]

use std::collections::BTreeMap;
use std::fs;
use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU32, Ordering};
use std::thread;

use bayaan_db::async_storage::{
    KEY_MUSHAF_SETTINGS, write_android_rk_storage, write_ios_async_storage,
};
use bayaan_db::{IosMigrationPaths, UserDb};
use bayaan_ffi::{
    BayaanEngine, BayaanEngineObserver, FfiAndroidMigrationPaths, FfiAppSettingsPatch,
    FfiCancellationToken, FfiEditionInstallState, FfiEngineEvent, FfiIosMigrationPaths,
    FfiMemoryTier, FfiTafseerCatalogEntry, FfiUserDataDomain,
};
use bayaan_models::{BayaanError, LanguageCode, MushafScript, RewayahId};
use rusqlite::Connection;

const PICKTHALL: &str = "en.pickthall";
const HAMIDULLAH: &str = "fr.hamidullah";
const MUYASSAR: &str = "16";
const BUNDLED_IBN_KATHIR: &str = "169";

static NEXT_DEVICE: AtomicU32 = AtomicU32::new(0);

#[derive(Debug, Clone, Copy)]
enum Platform {
    Ios,
    Android,
}

/// A device upgraded from the React Native app: its legacy files plus the new app's own folders.
struct Device {
    root: PathBuf,
}

impl Device {
    fn new() -> Self {
        let root = std::env::temp_dir().join(format!(
            "bayaan_migration_regression_{}_{}",
            std::process::id(),
            NEXT_DEVICE.fetch_add(1, Ordering::Relaxed)
        ));
        for dir in ["legacy/SQLite", "legacy/AppGroup", "app", "assets/data"] {
            fs::create_dir_all(root.join(dir)).expect("create device folders");
        }
        Self { root }
    }

    fn path(&self, relative: &str) -> PathBuf {
        self.root.join(relative)
    }

    fn path_string(&self, relative: &str) -> String {
        self.path(relative).to_string_lossy().into_owned()
    }

    /// Opens the engine the way both apps do on a cold launch.
    fn launch(&self) -> Arc<BayaanEngine> {
        BayaanEngine::open_fast(
            self.path_string("assets"),
            Some(self.path_string("app/bayaan_user.db")),
            LanguageCode::En,
            FfiMemoryTier::Standard4Gb,
        )
        .expect("open engine")
    }

    fn android_paths(&self) -> FfiAndroidMigrationPaths {
        FfiAndroidMigrationPaths {
            files_dir: self.path_string("legacy"),
            sqlite_dir: self.path_string("legacy/SQLite"),
            rk_storage_db_path: Some(self.path_string("legacy/RKStorage")),
            mmkv_dir: None,
            widgets_prefs_json: None,
            i18n_util_prefs_json: None,
            current_system_locales: vec!["en-US".to_owned()],
        }
    }

    fn ios_paths(&self) -> FfiIosMigrationPaths {
        FfiIosMigrationPaths {
            documents_dir: self.path_string("legacy"),
            sqlite_dir: self.path_string("legacy/SQLite"),
            async_storage_dir: self.path_string("legacy/AsyncStorage"),
            app_group_dir: self.path_string("legacy/AppGroup"),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        }
    }

    fn upgrade(
        &self,
        engine: &BayaanEngine,
        platform: Platform,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<(), BayaanError> {
        match platform {
            Platform::Ios => engine.migrate_ios_rn_v2(self.ios_paths(), cancel),
            Platform::Android => engine.migrate_android_rn_v2(self.android_paths(), cancel),
        }
        .map(|_| ())
    }

    /// Two translations and one tafseer downloaded in the React Native app, two verses each.
    fn write_legacy_editions(&self) {
        Connection::open(self.path("legacy/SQLite/translations.db"))
            .expect("open legacy translations.db")
            .execute_batch(
                "CREATE TABLE translation_metadata (
                    identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL,
                    language TEXT NOT NULL, direction TEXT NOT NULL,
                    downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL
                 );
                 CREATE TABLE translations (
                    identifier TEXT NOT NULL, verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL,
                    text TEXT NOT NULL, PRIMARY KEY (identifier, verse_key)
                 );
                 INSERT INTO translation_metadata VALUES
                    ('en.pickthall', 'Pickthall', 'Pickthall', 'en', 'ltr', 1730007000000, 2),
                    ('fr.hamidullah', 'Hamidullah', 'Hamidullah', 'fr', 'ltr', 1730007000000, 2);
                 INSERT INTO translations VALUES
                    ('en.pickthall', '1:1', 1, 1, 'legacy pickthall 1:1'),
                    ('en.pickthall', '1:2', 1, 2, 'legacy pickthall 1:2'),
                    ('fr.hamidullah', '1:1', 1, 1, 'legacy hamidullah 1:1'),
                    ('fr.hamidullah', '1:2', 1, 2, 'legacy hamidullah 1:2');",
            )
            .expect("write legacy translations");
        self.write_legacy_tafseer();
    }

    fn write_legacy_tafseer(&self) {
        Connection::open(self.path("legacy/SQLite/tafaseer.db"))
            .expect("open legacy tafaseer.db")
            .execute_batch(
                "CREATE TABLE tafseer_metadata (
                    identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL,
                    language TEXT NOT NULL, direction TEXT NOT NULL,
                    downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL
                 );
                 CREATE TABLE tafaseer (
                    identifier TEXT NOT NULL, verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL,
                    text TEXT NOT NULL, group_verse_key TEXT, from_ayah INTEGER, to_ayah INTEGER,
                    PRIMARY KEY (identifier, verse_key)
                 );
                 INSERT INTO tafseer_metadata VALUES
                    ('16', 'Muyassar', 'Tafsir Muyassar', 'Arabic', 'rtl', 1730006000000, 2);
                 INSERT INTO tafaseer VALUES
                    ('16', '1:1', 1, 1, '<p>legacy muyassar 1:1</p>', '1:1', 1, 1),
                    ('16', '1:2', 1, 2, '<p>legacy muyassar 1:2</p>', '1:2', 2, 2);",
            )
            .expect("write legacy tafseer");
    }

    /// Reader settings the user changed in the React Native app.
    fn write_legacy_settings(&self) {
        let entries = BTreeMap::from([(
            KEY_MUSHAF_SETTINGS.to_owned(),
            r#"{"state":{"mushafRenderer":"dk_v2","rewayah":"warsh","translationFontSize":22},"version":22}"#
                .to_owned(),
        )]);
        write_ios_async_storage(&self.path("legacy/AsyncStorage"), &entries)
            .expect("write iOS AsyncStorage");
        write_android_rk_storage(&self.path("legacy/RKStorage"), &entries)
            .expect("write Android RKStorage");
    }
}

impl Drop for Device {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.root);
    }
}

/// Settings > Data Migration > Re-run Import on Android, which locks the app when this fails.
#[track_caller]
fn run_import(engine: &BayaanEngine, paths: &FfiAndroidMigrationPaths) {
    engine
        .migrate_android_rn_v2(paths.clone(), None)
        .expect("run import");
    let report = engine
        .verify_android_rn_v2_migration(paths.clone())
        .expect("verify import");
    assert!(
        report.passed,
        "verification failed: {:?}",
        report.mismatches
    );
}

fn translation_text(engine: &BayaanEngine, edition_id: &str) -> Option<String> {
    engine
        .get_verse_translations(1, 1, vec![edition_id.to_owned()])
        .expect("read translation")
        .pop()
        .map(|verse| verse.text)
}

fn tafseer_text(engine: &BayaanEngine, edition_id: &str) -> Option<String> {
    engine
        .get_verse_tafaseer(1, 1, vec![edition_id.to_owned()])
        .expect("read tafseer")
        .pop()
        .map(|verse| verse.plain_text)
}

fn catalog_entry(engine: &BayaanEngine, edition_id: &str) -> FfiTafseerCatalogEntry {
    engine
        .list_tafseer_catalog(None)
        .expect("list tafseer catalog")
        .into_iter()
        .find(|entry| entry.identifier == edition_id)
        .expect("edition is in the catalog")
}

fn install_state(engine: &BayaanEngine, edition_id: &str) -> FfiEditionInstallState {
    catalog_entry(engine, edition_id).install_state
}

/// One page of a Quran.com chapter response, with commentary on the first ayah only.
fn chapter_page(surah: u16) -> String {
    format!(
        r#"{{"tafsirs":[{{"verse_key":"{surah}:1","text":"<p>downloaded surah {surah}</p>"}}],"pagination":{{"next_page":null}}}}"#
    )
}

fn import_chapter(engine: &BayaanEngine, edition_id: &str, surah: u16) {
    engine
        .import_tafseer_chapter_pages_json(edition_id.to_owned(), surah, vec![chapter_page(surah)])
        .expect("import tafseer chapter");
}

// ── Migrated editions after the upgrade (rs-054#1) ──────────────────────────

#[test]
fn rerunning_the_import_accepts_migrated_editions_the_user_deleted() {
    let device = Device::new();
    device.write_legacy_editions();
    let paths = device.android_paths();
    let engine = device.launch();
    run_import(&engine, &paths);

    assert!(
        engine
            .delete_downloaded_translation(PICKTHALL.to_owned())
            .expect("delete translation")
    );
    assert!(
        engine
            .delete_downloaded_tafseer(MUYASSAR.to_owned())
            .expect("delete tafseer")
    );
    run_import(&engine, &paths);
    drop(engine);

    // A cold launch with a pending verification runs the import once more.
    let engine = device.launch();
    run_import(&engine, &paths);
    assert_eq!(translation_text(&engine, PICKTHALL), None);
    assert_eq!(tafseer_text(&engine, MUYASSAR), None);
    assert_eq!(
        translation_text(&engine, HAMIDULLAH).as_deref(),
        Some("legacy hamidullah 1:1")
    );
}

#[test]
fn rerunning_the_import_restores_editions_missing_from_the_live_databases() {
    let device = Device::new();
    device.write_legacy_editions();
    let paths = device.android_paths();
    let engine = device.launch();
    // The staged copies are kept until the import has been verified.
    engine
        .migrate_android_rn_v2(paths.clone(), None)
        .expect("import");
    engine
        .delete_downloaded_translation(PICKTHALL.to_owned())
        .expect("delete translation");

    // Lost without the user asking for it, so this must still fail verification.
    Connection::open(device.path("app/translations.db"))
        .expect("open live translations.db")
        .execute_batch("DELETE FROM translations; DELETE FROM translation_metadata;")
        .expect("lose live translations");
    Connection::open(device.path("app/tafaseer.db"))
        .expect("open live tafaseer.db")
        .execute_batch("DELETE FROM tafaseer; DELETE FROM tafseer_metadata;")
        .expect("lose live tafaseer");
    let report = engine
        .verify_android_rn_v2_migration(paths.clone())
        .expect("verify import");
    assert!(!report.passed);
    assert_eq!(
        report.mismatches,
        [
            "live tafaseer.db missing migrated edition '16'",
            "live translations.db missing migrated edition 'fr.hamidullah'",
        ]
    );

    run_import(&engine, &paths);
    assert_eq!(
        translation_text(&engine, HAMIDULLAH).as_deref(),
        Some("legacy hamidullah 1:1")
    );
    assert_eq!(
        tafseer_text(&engine, MUYASSAR).as_deref(),
        Some("legacy muyassar 1:1")
    );
    assert_eq!(translation_text(&engine, PICKTHALL), None);
}

#[test]
fn rerunning_the_import_keeps_editions_downloaded_again_after_they_were_deleted() {
    let device = Device::new();
    device.write_legacy_editions();
    let paths = device.android_paths();
    let engine = device.launch();
    run_import(&engine, &paths);

    engine
        .delete_downloaded_translation(PICKTHALL.to_owned())
        .expect("delete translation");
    engine
        .import_translation_json(
            PICKTHALL.to_owned(),
            r#"{"code":200,"status":"OK","data":{"edition":{"identifier":"en.pickthall","language":"en","name":"Pickthall","englishName":"Pickthall"},"surahs":[{"number":1,"ayahs":[{"number":1,"numberInSurah":1,"text":"downloaded pickthall 1:1"}]}]}}"#
                .to_owned(),
        )
        .expect("download translation again");
    engine
        .delete_downloaded_tafseer(MUYASSAR.to_owned())
        .expect("delete tafseer");
    import_chapter(&engine, MUYASSAR, 1);

    // Both now have fewer verses than the migrated copies, and the tafseer is not complete.
    run_import(&engine, &paths);
    assert_eq!(
        translation_text(&engine, PICKTHALL).as_deref(),
        Some("downloaded pickthall 1:1")
    );
    assert_eq!(
        tafseer_text(&engine, MUYASSAR).as_deref(),
        Some("downloaded surah 1")
    );
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Available
    );
}

// ── Settings applied after the journaled stages (rs-054#3) ──────────────────

/// Cancels the upgrade once every stage is committed, before the migrated settings are applied.
struct CancelAfterLastStage(Arc<FfiCancellationToken>);

impl BayaanEngineObserver for CancelAfterLastStage {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        if let FfiEngineEvent::MigrationProgress {
            completed_stages,
            total_stages,
            ..
        } = event
            && completed_stages == total_stages
        {
            self.0.cancel();
        }
    }
}

#[track_caller]
fn assert_migrated_settings(engine: &BayaanEngine) {
    let settings = engine.get_app_settings().expect("app settings");
    assert_eq!(settings.mushaf_script, MushafScript::Madani1421);
    assert_eq!(settings.rewayah, RewayahId::Warsh);
    assert_eq!(
        engine
            .get_preference("ui.mushafTranslationFontSize".to_owned())
            .expect("font size")
            .as_deref(),
        Some("4")
    );
}

#[track_caller]
fn upgrade_completed(engine: &BayaanEngine) -> bool {
    engine
        .is_rn_v2_migration_completed()
        .expect("read upgrade state")
}

#[test]
fn an_upgrade_cancelled_before_settings_are_applied_runs_again() {
    for platform in [Platform::Ios, Platform::Android] {
        let device = Device::new();
        device.write_legacy_settings();
        let engine = device.launch();
        let token = FfiCancellationToken::new();
        engine
            .set_observer(Box::new(CancelAfterLastStage(Arc::clone(&token))))
            .expect("observe progress");
        let cancelled = device.upgrade(&engine, platform, Some(token));
        assert!(matches!(cancelled, Err(BayaanError::Cancelled)));
        assert_eq!(
            engine.list_migration_journal().expect("journal").len(),
            10,
            "every stage is committed"
        );
        assert!(!upgrade_completed(&engine), "{platform:?}");
        drop(engine);

        let engine = device.launch();
        assert!(!upgrade_completed(&engine), "{platform:?}");
        device
            .upgrade(&engine, platform, None)
            .expect("resume upgrade");
        assert_migrated_settings(&engine);
        assert!(upgrade_completed(&engine), "{platform:?}");
        drop(engine);

        assert!(upgrade_completed(&device.launch()), "{platform:?}");
    }
}

/// Cancels like [`CancelAfterLastStage`] and counts the news about bookmarks.
struct BookmarkNews {
    cancel: CancelAfterLastStage,
    heard: Arc<AtomicU32>,
}

impl BayaanEngineObserver for BookmarkNews {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        if let FfiEngineEvent::UserDataChanged { domains } = &event
            && domains.contains(&FfiUserDataDomain::Bookmarks)
        {
            self.heard.fetch_add(1, Ordering::Relaxed);
        }
        self.cancel.on_engine_event(event);
    }
}

/// The app can be opened without the rest of the old data then, and has to show what is there.
#[test]
fn an_import_that_fails_announces_what_it_has_brought_in() {
    for platform in [Platform::Ios, Platform::Android] {
        let device = Device::new();
        device.write_legacy_settings();
        let engine = device.launch();
        let token = FfiCancellationToken::new();
        let heard = Arc::new(AtomicU32::new(0));
        engine
            .set_observer(Box::new(BookmarkNews {
                cancel: CancelAfterLastStage(Arc::clone(&token)),
                heard: Arc::clone(&heard),
            }))
            .expect("observe the import");
        assert!(device.upgrade(&engine, platform, Some(token)).is_err());
        assert_eq!(heard.load(Ordering::Relaxed), 1, "{platform:?}");
    }
}

/// The first import failed and the user opened the app without the old data.
#[test]
fn a_later_import_fills_in_the_settings_the_user_has_not_chosen() {
    for platform in [Platform::Ios, Platform::Android] {
        let device = Device::new();
        device.write_legacy_settings();
        let engine = device.launch();
        engine
            .update_app_settings(FfiAppSettingsPatch {
                mushaf_script: Some(MushafScript::IndoPak),
                last_screen_was_mushaf: Some(true),
                ..Default::default()
            })
            .expect("use the app");

        device.upgrade(&engine, platform, None).expect("import");
        let settings = engine.get_app_settings().expect("app settings");
        assert_eq!(settings.rewayah, RewayahId::Warsh, "{platform:?}");
        assert!(settings.translation_font_scale > 1.2, "{platform:?}");
        assert_eq!(settings.mushaf_script, MushafScript::IndoPak);
        assert!(settings.last_screen_was_mushaf);

        // Back to the default is a choice too: importing again must not undo it.
        engine
            .update_app_settings(FfiAppSettingsPatch {
                rewayah: Some(RewayahId::Hafs),
                ..Default::default()
            })
            .expect("choose Hafs");
        device
            .upgrade(&engine, platform, None)
            .expect("import again");
        let settings = engine.get_app_settings().expect("app settings");
        assert_eq!(settings.rewayah, RewayahId::Hafs, "{platform:?}");
    }
}

#[test]
fn an_upgrade_stopped_halfway_through_applying_settings_runs_again() {
    for platform in [Platform::Ios, Platform::Android] {
        let device = Device::new();
        device.write_legacy_settings();
        let engine = device.launch();
        // Fails after the main settings are saved, while the rest are still to come.
        let user_db = Connection::open(device.path("app/bayaan_user.db")).expect("open user db");
        user_db
            .execute_batch(
                "CREATE TRIGGER stop_upgrade BEFORE INSERT ON user_preferences
                 WHEN NEW.key = 'ui.mushafTranslationFontSize'
                 BEGIN SELECT RAISE(ABORT, 'stopped'); END;",
            )
            .expect("add trigger");
        device
            .upgrade(&engine, platform, None)
            .expect_err("the upgrade stops");
        user_db
            .execute_batch("DROP TRIGGER stop_upgrade;")
            .expect("drop trigger");
        drop(engine);

        let engine = device.launch();
        assert!(!upgrade_completed(&engine), "{platform:?}");
        device
            .upgrade(&engine, platform, None)
            .expect("resume upgrade");
        assert_migrated_settings(&engine);
        assert!(upgrade_completed(&engine), "{platform:?}");
    }
}

#[test]
fn an_upgrade_killed_before_settings_are_applied_runs_again() {
    let device = Device::new();
    device.write_legacy_settings();
    // The process dies as soon as the last stage is committed.
    UserDb::open(device.path("app/bayaan_user.db"))
        .expect("open user db")
        .migrate_ios_rn_v2(
            &IosMigrationPaths::from(&device.ios_paths()),
            1_730_000_000_000,
            None,
            |_| {},
        )
        .expect("commit every stage");

    let engine = device.launch();
    assert!(!upgrade_completed(&engine));
    engine
        .migrate_ios_rn_v2(device.ios_paths(), None)
        .expect("resume upgrade");
    assert_migrated_settings(&engine);
    assert!(upgrade_completed(&engine));
}

#[test]
fn an_upgrade_finished_by_an_earlier_build_does_not_run_again() {
    let device = Device::new();
    device.write_legacy_settings();
    device
        .launch()
        .migrate_ios_rn_v2(device.ios_paths(), None)
        .expect("upgrade");

    // Earlier builds did not record that the settings were applied.
    Connection::open(device.path("app/bayaan_user.db"))
        .expect("open user db")
        .execute(
            "DELETE FROM user_meta WHERE key = 'migration_v2_live_hydration'",
            [],
        )
        .expect("forget the marker");

    assert!(upgrade_completed(&device.launch()));
}

// ── Tafseer downloads that stop partway (rs-050#1) ──────────────────────────

#[test]
fn a_tafseer_is_installed_only_once_every_surah_is_imported() {
    let device = Device::new();
    let engine = device.launch();

    // The connection drops at surah 40.
    for surah in 1..40 {
        import_chapter(&engine, MUYASSAR, surah);
    }
    let unfinished = catalog_entry(&engine, MUYASSAR);
    assert_eq!(unfinished.install_state, FfiEditionInstallState::Available);
    assert_eq!(unfinished.downloaded_at_ms, None);
    let recommended = engine
        .get_recommended_content(LanguageCode::Ar)
        .expect("recommended content");
    assert_eq!(recommended.pending_tafseer_id.as_deref(), Some(MUYASSAR));
    assert_eq!(recommended.default_active_tafseer, None);
    drop(engine);

    // A later launch downloads the rest, one page per surah and in any order, as Android does.
    let engine = device.launch();
    for surah in (40..=114).rev() {
        assert_eq!(
            install_state(&engine, MUYASSAR),
            FfiEditionInstallState::Available,
            "surah {surah} is still missing"
        );
        // Quran.com has no commentary on some surahs of some editions.
        let page = if surah == 100 {
            r#"{"tafsirs":[]}"#.to_owned()
        } else {
            chapter_page(surah)
        };
        engine
            .import_tafseer_chapter_json(MUYASSAR.to_owned(), surah, page)
            .expect("import tafseer chapter");
    }
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Installed
    );
    let recommended = engine
        .get_recommended_content(LanguageCode::Ar)
        .expect("recommended content");
    assert_eq!(recommended.pending_tafseer_id, None);
    assert_eq!(
        recommended.default_active_tafseer.as_deref(),
        Some(MUYASSAR)
    );
}

#[test]
fn tafseer_chapters_imported_by_several_workers_all_count() {
    let device = Device::new();
    let engine = device.launch();
    thread::scope(|scope| {
        for worker in 0..6u16 {
            let engine = &engine;
            scope.spawn(move || {
                for surah in (1..=114u16).filter(|surah| surah % 6 == worker) {
                    import_chapter(engine, MUYASSAR, surah);
                }
            });
        }
    });
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Installed
    );
}

#[test]
fn deleting_an_unfinished_tafseer_forgets_the_surahs_it_had() {
    let device = Device::new();
    let engine = device.launch();
    for surah in 1..114 {
        import_chapter(&engine, MUYASSAR, surah);
    }
    assert!(
        engine
            .delete_downloaded_tafseer(MUYASSAR.to_owned())
            .expect("delete tafseer")
    );
    import_chapter(&engine, MUYASSAR, 114);
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Available
    );
}

#[test]
fn refreshing_one_surah_keeps_a_complete_tafseer_installed() {
    let device = Device::new();
    device.write_legacy_editions();
    let engine = device.launch();
    run_import(&engine, &device.android_paths());
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Installed
    );

    import_chapter(&engine, MUYASSAR, 2);
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Installed
    );
}

#[test]
fn importing_a_whole_tafseer_replaces_its_unfinished_download() {
    let device = Device::new();
    let engine = device.launch();
    import_chapter(&engine, MUYASSAR, 1);
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Available
    );

    device.write_legacy_tafseer();
    run_import(&engine, &device.android_paths());
    assert_eq!(
        install_state(&engine, MUYASSAR),
        FfiEditionInstallState::Installed
    );
    assert_eq!(
        tafseer_text(&engine, MUYASSAR).as_deref(),
        Some("legacy muyassar 1:1")
    );
}

#[test]
fn an_unfinished_download_does_not_keep_the_bundled_tafseer_out() {
    let device = Device::new();
    fs::write(
        device.path("assets/data/ibn-kathir-tafseer-compact.json"),
        r#"[{"s":1,"f":1,"t":7,"text":"<p>bundled commentary</p>"}]"#,
    )
    .expect("write bundled tafseer");
    let engine = device.launch();
    engine
        .import_bundled_editions(None)
        .expect("import the bundled tafseer");
    assert_eq!(
        install_state(&engine, BUNDLED_IBN_KATHIR),
        FfiEditionInstallState::Bundled
    );

    // Deleted, then downloaded again over a connection that drops after the first surah.
    engine
        .delete_downloaded_tafseer(BUNDLED_IBN_KATHIR.to_owned())
        .expect("delete tafseer");
    import_chapter(&engine, BUNDLED_IBN_KATHIR, 1);
    assert_eq!(
        install_state(&engine, BUNDLED_IBN_KATHIR),
        FfiEditionInstallState::Available
    );
    drop(engine);

    let engine = device.launch();
    engine
        .import_bundled_editions(None)
        .expect("import the bundled tafseer");
    assert_eq!(
        install_state(&engine, BUNDLED_IBN_KATHIR),
        FfiEditionInstallState::Bundled
    );
    assert_eq!(
        tafseer_text(&engine, BUNDLED_IBN_KATHIR).as_deref(),
        Some("bundled commentary")
    );
}
