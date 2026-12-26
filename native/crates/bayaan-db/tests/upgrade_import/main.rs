// @ai-generated
//! Regression tests for the React Native v2 upgrade import.

mod damaged_files;
mod disk_space;
mod settings;
mod user_data;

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

/// The names of the sources the import noted as skipped.
fn skipped(db: &UserDb) -> Vec<String> {
    let raw = db
        .get_migration_meta("migration_v2_skipped_sources")
        .expect("meta")
        .unwrap_or_else(|| "{}".to_owned());
    let map: BTreeMap<String, String> = serde_json::from_str(&raw).expect("json");
    map.into_keys().collect()
}
