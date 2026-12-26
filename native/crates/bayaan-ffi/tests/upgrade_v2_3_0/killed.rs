// @ai-generated
//! The system ends the app in the middle of the import. The import runs in a child process that
//! really dies, and the next start must end with what an undisturbed import gives.

use std::fmt::Write as _;
use std::process::{Command, Stdio};
use std::time::Duration;

use bayaan_db::async_storage::write_android_rk_storage;
use bayaan_ffi::{BayaanEngineObserver, FfiAndroidMigrationPaths, FfiEngineEvent};

use rusqlite::types::ValueRef;

use super::*;

const DIR_VAR: &str = "BAYAAN_KILLED_IMPORT_DIR";
const PLATFORM_VAR: &str = "BAYAAN_KILLED_IMPORT_PLATFORM";
const STAGE_VAR: &str = "BAYAAN_KILLED_IMPORT_STAGE";
/// The ten stages, and the moment after the last one, before the settings are filled in.
const STOPS: u32 = 11;

#[derive(Clone, Copy, Debug, PartialEq)]
enum Platform {
    Ios,
    Android,
}

struct DieAt(u32);

impl BayaanEngineObserver for DieAt {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        if let FfiEngineEvent::MigrationProgress {
            completed_stages, ..
        } = event
            && completed_stages == self.0
        {
            std::process::abort();
        }
    }
}

fn widget_queue(key: &str) -> String {
    json!({key: [{"dhikrId": "1", "count": 7, "day": "2026-12-24"}]}).to_string()
}

fn open(dir: &Path) -> Arc<BayaanEngine> {
    let path = |name: &str| Some(dir.join(name).to_string_lossy().into_owned());
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: path("user.db"),
        ..BayaanEngineConfig::default()
    })
    .expect("engine");
    engine
        .load_reciters_json(json!([reciter("reciter-1"), reciter("reciter-2")]).to_string())
        .expect("catalogue");
    engine
}

/// The import and its check, as the app runs them on a start.
fn import(engine: &BayaanEngine, dir: &Path, platform: Platform) {
    let path = |name: &str| dir.join(name).to_string_lossy().into_owned();
    let check = match platform {
        Platform::Ios => {
            // A later start leaves out the taps that a committed widget stage has counted.
            let counted = engine
                .list_migration_journal()
                .expect("journal")
                .iter()
                .any(|entry| entry.stage == "widgets_and_app_group");
            let paths = FfiIosMigrationPaths {
                documents_dir: path("Documents"),
                sqlite_dir: path("Documents/SQLite"),
                async_storage_dir: path("AsyncStorage"),
                app_group_dir: path("AppGroup"),
                legacy_documents_mmkv_dir: None,
                app_group_defaults_json: (!counted).then(|| widget_queue("widgets.pendingTasbeeh")),
                current_apple_languages: vec!["en-US".to_owned()],
            };
            engine
                .migrate_ios_rn_v2(paths.clone(), None)
                .expect("import");
            engine.verify_ios_rn_v2_migration(paths).expect("verify")
        }
        Platform::Android => {
            let paths = FfiAndroidMigrationPaths {
                files_dir: path("Documents"),
                sqlite_dir: path("Documents/SQLite"),
                rk_storage_db_path: Some(path("RKStorage")),
                mmkv_dir: None,
                widgets_prefs_json: Some(widget_queue("pendingTasbeeh")),
                i18n_util_prefs_json: None,
                current_system_locales: vec!["en-US".to_owned()],
            };
            engine
                .migrate_android_rn_v2(paths.clone(), None)
                .expect("import");
            engine
                .verify_android_rn_v2_migration(paths)
                .expect("verify")
        }
    };
    assert!(check.passed, "{:?}", check.mismatches);
}

/// Does nothing in a normal test run: the tests below start it in a process of its own.
#[test]
fn child_import() {
    let Some(dir) = std::env::var_os(DIR_VAR).map(PathBuf::from) else {
        return;
    };
    let platform = match std::env::var(PLATFORM_VAR).as_deref() {
        Ok("android") => Platform::Android,
        _ => Platform::Ios,
    };
    let engine = open(&dir);
    if let Some(stage) = std::env::var(STAGE_VAR).ok().and_then(|s| s.parse().ok()) {
        engine
            .set_observer(Box::new(DieAt(stage)))
            .expect("observer");
    }
    import(&engine, &dir, platform);
}

fn child(dir: &Path, platform: Platform) -> Command {
    let mut command = Command::new(std::env::current_exe().expect("test binary"));
    command
        .args(["--exact", "killed::child_import"])
        .env(DIR_VAR, dir)
        .env(
            PLATFORM_VAR,
            if platform == Platform::Android {
                "android"
            } else {
                "ios"
            },
        )
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    command
}

fn install(tag: &str) -> Install {
    let install = Install::new(tag);
    install.fill();
    write_android_rk_storage(&install.0.join("RKStorage"), &stores()).expect("RKStorage");
    install
}

/// Every row of every database the import writes, without the times at which it ran.
fn contents(dir: &Path) -> String {
    let mut out = String::new();
    let mut files: Vec<PathBuf> = std::fs::read_dir(dir)
        .expect("dir")
        .filter_map(|entry| Some(entry.ok()?.path()))
        .filter(|path| path.extension().is_some_and(|ext| ext == "db"))
        .collect();
    files.sort();
    for file in files {
        let db = Connection::open(&file).expect("open");
        let mut tables = db
            .prepare("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name")
            .expect("tables");
        let names: Vec<String> = tables
            .query_map([], |row| row.get(0))
            .expect("tables")
            .collect::<Result<_, _>>()
            .expect("tables");
        // The staging copies go away with the second run; the journal keeps times and counts of a run.
        for name in names.iter().filter(|name| {
            !name.starts_with("migrat") && !name.starts_with("sqlite_") && !name.contains("fts")
        }) {
            let mut rows = db
                .prepare(&format!("SELECT * FROM \"{name}\""))
                .expect("table");
            let width = rows.column_count();
            let mut lines: Vec<String> = rows
                .query_map([], |row| {
                    let mut line = String::new();
                    for column in 0..width {
                        let _ = match row.get_ref(column)? {
                            ValueRef::Text(text) => {
                                write!(line, "{}|", String::from_utf8_lossy(text))
                            }
                            other => write!(line, "{other:?}|"),
                        };
                    }
                    Ok(line)
                })
                .expect("rows")
                .collect::<Result<_, _>>()
                .expect("rows");
            lines.sort();
            let _ = writeln!(
                out,
                "== {:?} {name}\n{}",
                file.file_name(),
                lines.join("\n")
            );
        }
    }
    out
}

fn comparable(dir: &Path, since_ms: i64) -> String {
    let text = contents(dir);
    let mut out = String::with_capacity(text.len());
    let mut digits = String::new();
    for c in text.chars().chain(std::iter::once('\n')) {
        if c.is_ascii_digit() {
            digits.push(c);
            continue;
        }
        let is_run_time = digits.len() == 13 && digits.parse::<i64>().is_ok_and(|n| n >= since_ms);
        out.push_str(if is_run_time { "<now>" } else { &digits });
        digits.clear();
        out.push(c);
    }
    out
}

fn assert_same(expected: &str, actual: &str, what: &str) {
    let missing: Vec<&str> = expected
        .lines()
        .filter(|l| !actual.contains(l))
        .take(8)
        .collect();
    let extra: Vec<&str> = actual
        .lines()
        .filter(|l| !expected.contains(l))
        .take(8)
        .collect();
    assert!(
        missing.is_empty() && extra.is_empty() && expected.len() == actual.len(),
        "{what}\nmissing: {missing:#?}\nextra: {extra:#?}"
    );
}

fn now_ms() -> i64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| i64::try_from(d.as_millis()).unwrap_or(i64::MAX))
}

#[test]
fn an_import_killed_at_any_stage_ends_complete_on_the_next_start() {
    let since = now_ms();
    for platform in [Platform::Ios, Platform::Android] {
        let whole = install(&format!("whole_{platform:?}"));
        import(&open(&whole.0), &whole.0, platform);
        let expected = comparable(&whole.0, since);
        for stage in 0..STOPS {
            let cut = install(&format!("cut_{platform:?}_{stage}"));
            let status = child(&cut.0, platform)
                .env(STAGE_VAR, stage.to_string())
                .status()
                .expect("child");
            assert!(!status.success(), "stage {stage}: the child was to die");
            let engine = open(&cut.0);
            assert!(
                !engine.is_rn_v2_migration_completed().expect("state"),
                "{platform:?} stage {stage}: taken for complete"
            );
            import(&engine, &cut.0, platform);
            drop(engine);
            let actual = comparable(&cut.0, since);
            assert_same(&expected, &actual, &format!("{platform:?} stage {stage}"));
        }
    }
}

#[test]
fn an_import_killed_at_any_moment_ends_complete_on_the_next_start() {
    let since = now_ms();
    let rounds: u32 = std::env::var("BAYAAN_KILL_ROUNDS")
        .ok()
        .and_then(|n| n.parse().ok())
        .unwrap_or(12);
    for platform in [Platform::Ios, Platform::Android] {
        let whole = install(&format!("timed_{platform:?}"));
        let start = std::time::Instant::now();
        assert!(child(&whole.0, platform).status().expect("child").success());
        let span = start.elapsed() * 11 / 10;
        let expected = comparable(&whole.0, since);
        let (mut died, mut resumed) = (0, 0);
        for round in 0..rounds {
            let cut = install(&format!("moment_{platform:?}_{round}"));
            let mut running = child(&cut.0, platform).spawn().expect("child");
            std::thread::sleep(span * round / rounds + Duration::from_micros(500));
            let _ = running.kill();
            died += u32::from(!running.wait().expect("child").success());
            let engine = open(&cut.0);
            // Android also repeats an import whose check it did not see end.
            if platform == Platform::Android
                || !engine.is_rn_v2_migration_completed().expect("state")
            {
                resumed += 1;
                import(&engine, &cut.0, platform);
            }
            drop(engine);
            let actual = comparable(&cut.0, since);
            assert_same(&expected, &actual, &format!("{platform:?} round {round}"));
        }
        println!("{platform:?}: {died} of {rounds} died, {resumed} imported again, {span:?}");
    }
}
