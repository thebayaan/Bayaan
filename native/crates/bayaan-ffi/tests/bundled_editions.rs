// @ai-generated
//! When the bundled translations and tafseer are copied into the user's databases, and what a
//! reader sees meanwhile.

#![deny(clippy::unwrap_used)]

use std::fmt::Write as _;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use bayaan_ffi::{
    BayaanEngine, BayaanEngineObserver, FfiCancellationToken, FfiEngineEvent, FfiMemoryTier,
};
use bayaan_models::LanguageCode;
use rusqlite::Connection;

struct Device(PathBuf);

impl Device {
    fn new(label: &str) -> Self {
        let dir =
            std::env::temp_dir().join(format!("bayaan_editions_{label}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(dir.join("assets/data")).expect("device folders");
        Self(dir)
    }

    fn assets(&self) -> String {
        self.0.join("assets").to_string_lossy().into_owned()
    }

    fn bundle(&self, tafseer: &str) {
        let mut saheeh = String::from("{");
        for ayah in 1..=286 {
            let _ = write!(
                saheeh,
                r#"{}"2:{ayah}":{{"t":"Verse {ayah}"}}"#,
                if ayah > 1 { "," } else { "" }
            );
        }
        saheeh.push('}');
        write_file(&self.0.join("assets/data/saheeh.json"), &saheeh);
        write_file(
            &self.0.join("assets/data/ibn-kathir-tafseer-compact.json"),
            tafseer,
        );
    }

    fn start(&self) -> Arc<BayaanEngine> {
        BayaanEngine::open_fast(
            self.assets(),
            Some(self.0.join("user.db").to_string_lossy().into_owned()),
            LanguageCode::En,
            FfiMemoryTier::Standard4Gb,
        )
        .expect("open the engine")
    }
}

impl Drop for Device {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn write_file(path: &Path, content: &str) {
    std::fs::write(path, content).expect("write a bundled file");
}

const TAFSEER: &str = r#"[{"s":2,"f":1,"t":5,"text":"<p>On the first five</p>"}]"#;

/// The number of imported editions each time the app is told that its data is there.
#[derive(Clone, Default)]
struct Told(Arc<Mutex<Vec<(u32, bool)>>>);

impl Told {
    fn events(&self) -> Vec<(u32, bool)> {
        self.0.lock().expect("events").clone()
    }
}

struct Observer(Told, Arc<Mutex<Option<Arc<BayaanEngine>>>>);

impl BayaanEngineObserver for Observer {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        if let FfiEngineEvent::AssetsHydrated { report } = event {
            let hydrated = self
                .1
                .lock()
                .expect("engine")
                .as_ref()
                .is_some_and(|e| e.is_hydrated());
            let imported = report.bundled_translations_imported + report.bundled_tafaseer_imported;
            self.0.0.lock().expect("events").push((imported, hydrated));
        }
    }
}

fn watch(engine: &Arc<BayaanEngine>) -> Told {
    let told = Told::default();
    let shared = Arc::new(Mutex::new(Some(Arc::clone(engine))));
    engine
        .set_observer(Box::new(Observer(told.clone(), shared)))
        .expect("observe");
    told
}

fn shown(engine: &BayaanEngine) -> (usize, usize) {
    (
        engine
            .get_verse_translations(2, 3, vec!["saheeh".into()])
            .expect("translation")
            .len(),
        engine
            .get_verse_tafaseer(2, 3, vec!["169".into()])
            .expect("tafseer")
            .len(),
    )
}

#[test]
fn the_app_is_told_before_the_import_and_again_after_it() {
    let device = Device::new("order");
    device.bundle(TAFSEER);
    let engine = device.start();
    let told = watch(&engine);
    engine.hydrate_background(None).expect("hydrate");
    assert_eq!(told.events(), [(0, true), (2, true)]);
    assert_eq!(shown(&engine), (1, 1));

    // Nothing is new at the next start.
    let engine = device.start();
    let told = watch(&engine);
    engine.hydrate_background(None).expect("hydrate");
    assert_eq!(told.events(), [(0, true)]);
    engine.clear_observer().expect("clear");
}

#[test]
fn a_reload_leaves_the_import_to_its_own_call() {
    let device = Device::new("reload");
    device.bundle(TAFSEER);
    let engine = device.start();
    let told = watch(&engine);
    engine
        .reload_assets_dir(device.assets(), None)
        .expect("reload");
    assert_eq!(told.events(), [(0, true)]);
    assert_eq!(shown(&engine), (0, 0));

    assert_eq!(engine.import_bundled_editions(None).expect("import"), 2);
    assert_eq!(told.events(), [(0, true), (2, true)]);
    assert_eq!(shown(&engine), (1, 1));
    engine.clear_observer().expect("clear");
}

#[test]
fn an_interrupted_import_leaves_whole_editions_and_goes_on_at_the_next_start() {
    let device = Device::new("interrupted");
    device.bundle(TAFSEER);
    let engine = device.start();
    let stop = FfiCancellationToken::new();
    stop.cancel();
    assert!(engine.import_bundled_editions(Some(stop)).is_err());
    assert_eq!(shown(&engine), (0, 0));
    drop(engine);

    // Android kills the app after the first edition was written, and in the middle of the second.
    device.bundle(r#"[{"s":2,"f":1,"t":5,"text":"#);
    let engine = device.start();
    assert_eq!(engine.import_bundled_editions(None).expect("import"), 1);
    assert_eq!(shown(&engine), (1, 0));
    drop(engine);

    device.bundle(TAFSEER);
    let engine = device.start();
    engine.hydrate_background(None).expect("hydrate");
    assert_eq!(shown(&engine), (1, 1));
}

#[test]
fn reading_does_not_wait_for_an_import_that_is_writing() {
    let device = Device::new("waiting");
    device.bundle(TAFSEER);
    let engine = device.start();
    engine
        .reload_assets_dir(device.assets(), None)
        .expect("reload");
    assert_eq!(shown(&engine), (0, 0));

    // Another connection holds the databases as the import does while it writes.
    let mut held = Vec::new();
    for name in ["translations.db", "tafaseer.db"] {
        let connection = Connection::open(device.0.join(name)).expect("open");
        connection.execute_batch("BEGIN IMMEDIATE").expect("write");
        held.push(connection);
    }
    let importing = {
        let engine = Arc::clone(&engine);
        std::thread::spawn(move || engine.import_bundled_editions(None))
    };
    std::thread::sleep(Duration::from_millis(200));
    let begun = Instant::now();
    assert_eq!(shown(&engine), (0, 0));
    assert!(
        begun.elapsed() < Duration::from_secs(1),
        "a reader waited {:?}",
        begun.elapsed()
    );
    for connection in &held {
        connection.execute_batch("ROLLBACK").expect("let go");
    }
    assert_eq!(importing.join().expect("thread").expect("import"), 2);
    assert_eq!(shown(&engine), (1, 1));
}
