//! End-to-end Rust FFI integration tests for M10 iOS & Android (`IR-AND-001`) React Native v2.x
//! upgrade migrations through `BayaanEngine`.
//!
//! Verifies:
//! 1. Full iOS RN v2.x sandbox: MMKVCore 2.4.0 Meta v4 (App Group primary + `<Documents>/mmkv`
//!    fallback + tombstones + truncated tail + cache skipping), `RCTAsyncLocalStorage_V1` (inline +
//!    UTF-16 >1024 MD5 external overflow files), all 4 golden SQLite release snapshots (`v2.1.2`,
//!    `v2.2.1-first-launch`, `v2.2.1`, `v2.3.0`), all 8 user SQLite DBs (`recitation-log.db` v4,
//!    `timestamps_v5.db` excluding `v3`/`v4`), all 9 App Group `UserDefaults` keys, on-disk media
//!    continuity (`fileSize == 0` recomputation without renaming MP3s), canonical settings/session
//!    hydration, observer `MigrationProgress` + `UserDataChanged` events, non-destructiveness,
//!    idempotency, and verification.
//! 2. Full Android RN v2.x sandbox (`IR-AND-001`): `FfiAndroidMigrationPaths`, read-only `0o444`
//!    `<databasesDir>/RKStorage` with all 31 keys (all 5 fixed Zustand keys), `<filesDir>/mmkv`
//!    Meta v4 binaries (`.crc[28..32]`, tombstones, truncated tail, cache skipping), all 8 SQLite
//!    DBs, `bayaan_widgets.xml` JSON drain leaving `config.<appWidgetId>` untouched, `RECITER_MERGES`,
//!    observer events, and `verify_android_rn_v2_migration`.
//! 3. Mid-stage cooperative cancellation via `BayaanEngineObserver` + `FfiCancellationToken`,
//!    durable partial `migration_journal`, clean crash-resume to identical final state & checksum.
//! 4. Fresh-install detection ignoring bundled/retired SQLite DBs and disposable MMKV caches.

#![forbid(unsafe_code)]
#![deny(clippy::unwrap_used, clippy::expect_used)]

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};

use bayaan_db::async_storage::{
    KEY_ADHKAR_SESSION_V1, KEY_ADHKAR_SETTINGS, KEY_AMBIENT_STORE, KEY_ANALYTICS_CONSENT_STORE,
    KEY_CACHE_RECITER_SERVERS, KEY_CACHE_RECITERS, KEY_DEV_SETTINGS_STORE, KEY_DOWNLOADS_STORE,
    KEY_FOLLOW_ALONG_STORE, KEY_HAS_RATED, KEY_LAST_SEEN_CATALOG_VERSION, KEY_LAST_SEEN_VERSION,
    KEY_LEGACY_FAVORITE_RECITERS, KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS,
    KEY_LEGACY_LAST_POSITION, KEY_LEGACY_LAST_TRACK, KEY_LOVED_TRACKS_STORE,
    KEY_MUSHAF_PLAYER_STORE, KEY_MUSHAF_SEARCH_HISTORY, KEY_MUSHAF_SETTINGS,
    KEY_PLAY_COUNT_STORAGE, KEY_PLAYER_FAVORITE_RECITERS, KEY_PLAYER_RECENTLY_PLAYED,
    KEY_PLAYER_STORE, KEY_RECENT_SEARCHES, KEY_RECITER_MERGES_APPLIED, KEY_RECITER_STORAGE,
    KEY_SETTINGS_STORAGE, KEY_TAFSEER_STORE, KEY_THEME_STORAGE, KEY_UPLOADS_LAST_ORPHAN_CHECK,
    ios_async_storage_overflow_filename, write_android_rk_storage, write_ios_async_storage,
};
use bayaan_db::mmkv_v4::{
    MMKV_STORE_ANALYTICS, MMKV_STORE_ANALYTICS_AGGREGATION, MMKV_STORE_I18N,
    MMKV_STORE_MUSHAF_LAYOUTS, MMKV_STORE_MUSHAF_LINE_FITS, MMKV_STORE_MUSHAF_SESSION,
    MMKV_STORE_TABLET_SIDEBAR, MMKV_STORE_TIMING_SET_REWAYAH, MmkvV4Builder,
};
use bayaan_db::user_migrate::{RECITER_MERGE_SIGNATURE, sha256_hex};
use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, BayaanEngineObserver, FfiAndroidMigrationPaths,
    FfiAppSettingsPatch, FfiCancellationToken, FfiEngineEvent, FfiIosMigrationPaths,
    FfiUserDataDomain,
};
use bayaan_models::{BayaanError, LanguageCode, RewayahId};
use rusqlite::Connection;
use serde_json::json;

type TestResult = Result<(), String>;

static SANDBOX_SEQ: AtomicU64 = AtomicU64::new(0);

fn golden_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_DEVELOP_REF_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let p = PathBuf::from(override_dir).join("test-fixtures/golden");
        return p.is_dir().then_some(p);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let parent = manifest.parent()?.parent()?.parent()?;
    let direct = parent.join("test-fixtures/golden");
    if direct.is_dir() {
        return Some(direct);
    }
    let sibling = parent.join("Bayaan/test-fixtures/golden");
    sibling.is_dir().then_some(sibling)
}

const MERGED_FROM_ID: &str = "37761060-bd83-4b46-8fec-e71627eb0531";
const MERGED_TO_ID: &str = "b5312425-cc6b-4e53-b862-5b389c5dea94";

struct TempSandbox {
    root: PathBuf,
}

impl TempSandbox {
    fn new(tag: &str) -> Result<Self, String> {
        let seq = SANDBOX_SEQ.fetch_add(1, Ordering::Relaxed);
        let root =
            std::env::temp_dir().join(format!("bayaan_m10_ffi_{tag}_{}_{seq}", std::process::id()));
        if root.exists() {
            let _ = std::fs::remove_dir_all(&root);
        }
        std::fs::create_dir_all(&root).map_err(|e| format!("create sandbox: {e}"))?;
        Ok(Self { root })
    }

    fn path(&self) -> &Path {
        &self.root
    }
}

impl Drop for TempSandbox {
    fn drop(&mut self) {
        #[cfg(unix)]
        restore_writable_recursive(&self.root);
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

#[cfg(unix)]
fn restore_writable_recursive(dir: &Path) {
    use std::os::unix::fs::PermissionsExt;
    if let Ok(entries) = std::fs::read_dir(dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if p.is_dir() {
                restore_writable_recursive(&p);
            } else {
                let _ = std::fs::set_permissions(&p, std::fs::Permissions::from_mode(0o644));
            }
        }
    }
}

fn must_ok<T, E: std::fmt::Display>(res: Result<T, E>, ctx: &str) -> Result<T, String> {
    res.map_err(|e| format!("{ctx}: {e}"))
}

fn must_some<T>(opt: Option<T>, ctx: &str) -> Result<T, String> {
    opt.ok_or_else(|| format!("expected Some for {ctx}"))
}

fn sha256_file(path: &Path) -> Result<String, String> {
    let bytes =
        std::fs::read(path).map_err(|e| format!("failed to read '{}': {e}", path.display()))?;
    Ok(sha256_hex(&bytes))
}

fn open_engine_with_db(user_db_path: &Path) -> Result<Arc<BayaanEngine>, String> {
    let cfg = BayaanEngineConfig {
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        ..BayaanEngineConfig::default()
    };
    must_ok(BayaanEngine::new(cfg), "BayaanEngine::new")
}

struct RecordingObserver {
    progress_events: Mutex<Vec<(String, u32, u32)>>,
    user_data_events: Mutex<Vec<Vec<FfiUserDataDomain>>>,
    cancel_on_completed_stage: Option<(u32, Arc<FfiCancellationToken>)>,
    fired_cancel_count: AtomicU32,
}

impl RecordingObserver {
    fn new() -> Arc<Self> {
        Arc::new(Self {
            progress_events: Mutex::new(Vec::new()),
            user_data_events: Mutex::new(Vec::new()),
            cancel_on_completed_stage: None,
            fired_cancel_count: AtomicU32::new(0),
        })
    }

    fn cancelling_at(stage_index: u32, token: Arc<FfiCancellationToken>) -> Arc<Self> {
        Arc::new(Self {
            progress_events: Mutex::new(Vec::new()),
            user_data_events: Mutex::new(Vec::new()),
            cancel_on_completed_stage: Some((stage_index, token)),
            fired_cancel_count: AtomicU32::new(0),
        })
    }

    fn progress_snapshot(&self) -> Result<Vec<(String, u32, u32)>, String> {
        let guard = self
            .progress_events
            .lock()
            .map_err(|_| "progress mutex poisoned".to_owned())?;
        Ok(guard.clone())
    }

    fn user_data_snapshot(&self) -> Result<Vec<Vec<FfiUserDataDomain>>, String> {
        let guard = self
            .user_data_events
            .lock()
            .map_err(|_| "user_data mutex poisoned".to_owned())?;
        Ok(guard.clone())
    }
}

struct BoxedObserver(Arc<RecordingObserver>);

impl BayaanEngineObserver for BoxedObserver {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        self.0.on_engine_event(event);
    }
}

impl BayaanEngineObserver for RecordingObserver {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        match event {
            FfiEngineEvent::MigrationProgress {
                stage,
                completed_stages,
                total_stages,
            } => {
                if let Ok(mut guard) = self.progress_events.lock() {
                    guard.push((stage, completed_stages, total_stages));
                }
                if let Some((target_idx, ref token)) = self.cancel_on_completed_stage
                    && completed_stages == target_idx
                {
                    token.cancel();
                    self.fired_cancel_count.fetch_add(1, Ordering::SeqCst);
                }
            }
            FfiEngineEvent::UserDataChanged { domains } => {
                if let Ok(mut guard) = self.user_data_events.lock() {
                    guard.push(domains);
                }
            }
            _ => {}
        }
    }
}

/// Populates all 8 user-migratable SQLite DBs plus bundled/retired DBs that MUST be skipped.
fn create_all_eight_legacy_sqlite_dbs(
    sqlite_dir: &Path,
) -> Result<BTreeMap<String, String>, String> {
    must_ok(std::fs::create_dir_all(sqlite_dir), "mkdir sqlite_dir")?;

    // 1. verse-annotations.db (pre-v2.3 schema without rewayah_id + non-empty orphan notes_new)
    {
        let p = sqlite_dir.join("verse-annotations.db");
        let conn = must_ok(Connection::open(&p), "open verse-annotations.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE bookmarks (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    created_at INTEGER NOT NULL
                 );
                 CREATE TABLE notes (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    content TEXT NOT NULL,
                    verse_keys TEXT,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE notes_new (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    content TEXT NOT NULL,
                    verse_keys TEXT,
                    rewayah_id TEXT,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE highlights (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL
                 );
                 INSERT INTO bookmarks VALUES ('bm-1', '2:255', 2, 255, 1730000000);
                 INSERT INTO bookmarks VALUES ('bm-2', '18:10:2', 18, 10, 1730000001000);
                 INSERT INTO notes VALUES ('note-1', '2:255', 2, 255, 'Ayat al-Kursi reflection', '2:255,2:256', 1730000100, 1730000200);
                 INSERT INTO notes_new VALUES ('note-orphan', '36:1', 36, 1, 'Recovered orphan note', NULL, 'shouba', 1730000300000, 1730000300000);
                 INSERT INTO highlights VALUES ('hl-1', '1:1', 1, 1, 'yellow', 1730000400000);
                 INSERT INTO highlights VALUES ('hl-2', '112:1', 112, 1, 'purple', 1730000405000);",
            ),
            "seed verse-annotations.db",
        )?;
    }

    // 2. playlists.db (with RECITER_MERGES source ID)
    {
        let p = sqlite_dir.join("playlists.db");
        let conn = must_ok(Connection::open(&p), "open playlists.db")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE user_playlists (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    description TEXT,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE playlist_items (
                    id TEXT PRIMARY KEY,
                    playlist_id TEXT NOT NULL,
                    surah_id TEXT NOT NULL,
                    reciter_id TEXT NOT NULL,
                    rewayat_id TEXT,
                    order_index INTEGER NOT NULL,
                    added_at INTEGER NOT NULL,
                    user_recitation_id TEXT
                 );
                 INSERT INTO user_playlists VALUES ('pl-1', 'Fajr Favorites', 'Calm recitations', '#2E7D32', 1730001000000, 1730001000000);
                 INSERT INTO playlist_items VALUES ('pi-1', 'pl-1', '18', '{MERGED_FROM_ID}', 'rw-hafs', 0, 1730001001000, NULL);
                 INSERT INTO playlist_items VALUES ('pi-2', 'pl-1', '67', 'rec-alafasy', 'rw-alafasy', 1, 1730001002000, NULL);"
            )),
            "seed playlists.db",
        )?;
    }

    // 3. adhkar.db
    {
        let p = sqlite_dir.join("adhkar.db");
        let conn = must_ok(Connection::open(&p), "open adhkar.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE dhikr_favorites (
                    dhikr_id TEXT PRIMARY KEY,
                    created_at INTEGER
                 );
                 CREATE TABLE dhikr_counts (
                    dhikr_id TEXT PRIMARY KEY,
                    count INTEGER NOT NULL,
                    last_updated INTEGER
                 );
                 INSERT INTO dhikr_favorites VALUES ('morning-1', 1730002000000);
                 INSERT INTO dhikr_counts VALUES ('morning:morning-1', 33, 1730002000000);",
            ),
            "seed adhkar.db",
        )?;
    }

    // 4. uploads.db (older schema without style/recording_type + merged reciter + legacy rewayah)
    {
        let p = sqlite_dir.join("uploads.db");
        let conn = must_ok(Connection::open(&p), "open uploads.db")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE custom_reciters (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    image_uri TEXT,
                    created_at INTEGER NOT NULL
                 );
                 CREATE TABLE uploaded_recitations (
                    id TEXT PRIMARY KEY,
                    file_path TEXT NOT NULL,
                    original_filename TEXT NOT NULL,
                    duration REAL,
                    date_added INTEGER NOT NULL,
                    type TEXT,
                    surah_number INTEGER,
                    start_verse INTEGER,
                    end_verse INTEGER,
                    title TEXT,
                    category TEXT,
                    reciter_id TEXT,
                    custom_reciter_id TEXT,
                    is_personal INTEGER,
                    rewayah TEXT
                 );
                 INSERT INTO custom_reciters VALUES ('cr-1', 'Local Imam', NULL, 1730003000000);
                 INSERT INTO uploaded_recitations VALUES (
                    'up-1', 'file:///var/mobile/Documents/user-recitations/taraweeh_01.m4a',
                    'taraweeh_01.m4a', 185.5, 1730003005000, 'surah', 1, 1, 7,
                    'Al-Fatihah Live', NULL, '{MERGED_FROM_ID}', 'cr-1', 0, 'qaloon'
                 );"
            )),
            "seed uploads.db",
        )?;
    }

    // 5. recitation-log.db (v4 schema with `added` PK discriminator)
    {
        let p = sqlite_dir.join("recitation-log.db");
        let conn = must_ok(Connection::open(&p), "open recitation-log.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE takes (
                    id TEXT PRIMARY KEY,
                    purpose TEXT NOT NULL,
                    started_at INTEGER NOT NULL,
                    ended_at INTEGER NOT NULL,
                    hidden INTEGER NOT NULL,
                    stop_reason TEXT NOT NULL,
                    ayat_count INTEGER NOT NULL,
                    flag_count INTEGER NOT NULL,
                    peek_count INTEGER NOT NULL,
                    stall_count INTEGER NOT NULL,
                    payload TEXT NOT NULL
                 );
                 CREATE TABLE take_ayat (
                    take_id TEXT NOT NULL,
                    ordinal INTEGER NOT NULL,
                    surah INTEGER NOT NULL,
                    ayah INTEGER NOT NULL,
                    recited INTEGER NOT NULL,
                    hidden INTEGER NOT NULL,
                    flags INTEGER NOT NULL,
                    peeks INTEGER NOT NULL,
                    stalls INTEGER NOT NULL,
                    recited_at INTEGER NOT NULL
                 );
                 CREATE TABLE word_results (
                    take_id TEXT NOT NULL,
                    surah INTEGER NOT NULL,
                    ayah INTEGER NOT NULL,
                    word INTEGER NOT NULL,
                    result TEXT NOT NULL,
                    kind TEXT,
                    hidden INTEGER NOT NULL,
                    at INTEGER NOT NULL,
                    added INTEGER NOT NULL DEFAULT 0
                 );
                 CREATE TABLE dismissed_flags (
                    key TEXT PRIMARY KEY,
                    kind TEXT NOT NULL,
                    surah INTEGER NOT NULL,
                    ayah INTEGER NOT NULL,
                    word INTEGER NOT NULL,
                    dismissed_at INTEGER NOT NULL
                 );
                 INSERT INTO takes VALUES ('take-1', 'practice', 1730004000000, 1730004060000, 1, 'completed', 1, 1, 0, 0, '{}');
                 INSERT INTO take_ayat VALUES ('take-1', 0, 1, 1, 1, 1, 1, 0, 0, 1730004010000);
                 INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'ok', NULL, 1, 1730004011000, 0);
                 INSERT INTO word_results VALUES ('take-1', 1, 1, 1, 'flag', 'addition', 1, 1730004012000, 1);
                 INSERT INTO dismissed_flags VALUES ('1:1:1:addition', 'addition', 1, 1, 1, 1730004020000);",
            ),
            "seed recitation-log.db",
        )?;
    }

    // 6. timestamps_v5.db (ayah 0 Basmala pre-roll + orphan surah excluded by INNER JOIN cached_surahs)
    {
        let p = sqlite_dir.join("timestamps_v5.db");
        let conn = must_ok(Connection::open(&p), "open timestamps_v5.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE cached_surahs (
                    rewayat_id TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    source TEXT NOT NULL,
                    fetched_at INTEGER NOT NULL,
                    data_version INTEGER NOT NULL DEFAULT 5,
                    PRIMARY KEY (rewayat_id, surah_number)
                 );
                 CREATE TABLE ayah_timestamps (
                    rewayat_id TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    timestamp_from INTEGER NOT NULL,
                    timestamp_to INTEGER NOT NULL,
                    duration_ms INTEGER NOT NULL
                 );
                 INSERT INTO cached_surahs VALUES ('rw-alafasy', 1, 'cdn', 1730005000000, 5);
                 INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 0, 0, 4200, 4200);
                 INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 1, 1, 4200, 9100, 4900);
                 -- Orphan surah 2 without cached_surahs commit marker MUST NOT migrate:
                 INSERT INTO ayah_timestamps VALUES ('rw-alafasy', 2, 1, 0, 3000, 3000);",
            ),
            "seed timestamps_v5.db",
        )?;
    }

    // 7. tafaseer.db (legacy schema_version=0 without group_verse_key/from_ayah/to_ayah)
    {
        let p = sqlite_dir.join("tafaseer.db");
        let conn = must_ok(Connection::open(&p), "open tafaseer.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE tafseer_metadata (
                    identifier TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    english_name TEXT NOT NULL,
                    language TEXT NOT NULL,
                    direction TEXT,
                    downloaded_at INTEGER NOT NULL,
                    verse_count INTEGER NOT NULL
                 );
                 CREATE TABLE tafaseer (
                    identifier TEXT NOT NULL,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    text TEXT NOT NULL
                 );
                 INSERT INTO tafseer_metadata VALUES ('169', 'تفسير ابن كثير', 'Ibn Kathir', 'en', 'ltr', 1730006000000, 2);
                 INSERT INTO tafaseer VALUES ('169', '1:1', 1, 1, '<p>Bismillah commentary</p>');
                 INSERT INTO tafaseer VALUES ('169', '1:2', 1, 2, '<p>Alhamdulillah commentary</p>');",
            ),
            "seed tafaseer.db",
        )?;
    }

    // 8. translations.db
    {
        let p = sqlite_dir.join("translations.db");
        let conn = must_ok(Connection::open(&p), "open translations.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE translation_metadata (
                    identifier TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    english_name TEXT NOT NULL,
                    language TEXT NOT NULL,
                    direction TEXT,
                    downloaded_at INTEGER NOT NULL,
                    verse_count INTEGER NOT NULL
                 );
                 CREATE TABLE translations (
                    identifier TEXT NOT NULL,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    text TEXT NOT NULL
                 );
                 INSERT INTO translation_metadata VALUES ('en.pickthall', 'Pickthall', 'Pickthall', 'en', 'ltr', 1730007000000, 1);
                 INSERT INTO translations VALUES ('en.pickthall', '1:1', 1, 1, 'In the name of Allah, the Beneficent, the Merciful.');",
            ),
            "seed translations.db",
        )?;
    }

    // Retired & bundled DBs that MUST be ignored completely
    for ignored_name in [
        "timestamps_v3.db",
        "timestamps_v4.db",
        "irab-v1.db",
        "quran-search-v1.db",
        "dk_words.v2.db",
    ] {
        let p = sqlite_dir.join(ignored_name);
        let conn = must_ok(Connection::open(&p), "open ignored db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE dummy (id INTEGER PRIMARY KEY); INSERT INTO dummy VALUES (1);",
            ),
            "seed ignored db",
        )?;
    }

    let mut hashes = BTreeMap::new();
    for name in [
        "verse-annotations.db",
        "playlists.db",
        "adhkar.db",
        "uploads.db",
        "recitation-log.db",
        "timestamps_v5.db",
        "tafaseer.db",
        "translations.db",
        "timestamps_v3.db",
        "timestamps_v4.db",
        "quran-search-v1.db",
    ] {
        hashes.insert(name.to_owned(), sha256_file(&sqlite_dir.join(name))?);
    }
    Ok(hashes)
}

/// Builds all 31 AsyncStorage / RKStorage keys (17 persisted Zustand stores incl. all 5 fixed keys
/// and 14 raw/legacy keys). Ensures `mushaf-settings` exceeds 1024 UTF-16 code units so iOS writes
/// it as an MD5 external overflow file (`manifest.json[key] = null`).
fn build_all_31_kv_entries() -> BTreeMap<String, String> {
    let mut kv = BTreeMap::new();

    // Generate > 1200 chars inside mushaf-settings so iOS exercises MD5 overflow!
    let mut recent_pages = Vec::new();
    for p in 1..=35 {
        recent_pages.push(json!({
            "page": p,
            "surahName": format!("Surah Sample Entry Number {p:03} For Overflow Padding"),
            "timestamp": 1_730_000_000_000i64 + i64::from(p) * 1000
        }));
    }

    kv.insert(
        KEY_SETTINGS_STORAGE.to_owned(),
        json!({
            "state": {
                "askEveryTime": false,
                "defaultReciterSelection": MERGED_FROM_ID,
                "browseViewMode": "grid"
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_DOWNLOADS_STORE.to_owned(),
        json!({
            "state": {
                "downloads": [
                    {
                        "reciterId": MERGED_FROM_ID,
                        "surahId": 1,
                        "rewayatId": "hafs",
                        "filePath": format!("file:///var/mobile/Documents/001_{MERGED_FROM_ID}_hafs.mp3"),
                        "fileSize": 0,
                        "downloadDate": 1_730_008_000_000i64,
                        "status": "completed"
                    },
                    {
                        "reciterId": "rec-alafasy",
                        "surahId": 18,
                        "rewayatId": "rw-alafasy",
                        "filePath": "018_rec-alafasy_rw-alafasy.mp3",
                        "fileSize": 0,
                        "downloadDate": 1_730_008_100_000i64,
                        "status": "completed"
                    }
                ],
                "playlists": []
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #2: `player-favorite-reciters-storage` (primary)
    kv.insert(
        KEY_PLAYER_FAVORITE_RECITERS.to_owned(),
        json!({
            "state": {
                "favoriteReciterIds": [MERGED_FROM_ID, "rec-alafasy"],
                "favoriteReciters": {
                    MERGED_FROM_ID: { "id": MERGED_FROM_ID, "favoritedAt": 1_730_009_000_000i64 },
                    "rec-alafasy": { "id": "rec-alafasy", "favoritedAt": 1_730_009_100_000i64 }
                }
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_LOVED_TRACKS_STORE.to_owned(),
        json!({
            "state": {
                "tracks": [
                    {
                        "reciterId": MERGED_FROM_ID,
                        "surahId": 67,
                        "rewayatId": "hafs",
                        "timestamp": 1_730_009_500_000i64
                    }
                ]
            },
            "version": 0
        })
        .to_string(),
    );
    // Fraction progress in `[0.0..1.0]`: 0.5 of 200.0s = 100,000 ms!
    kv.insert(
        KEY_PLAYER_RECENTLY_PLAYED.to_owned(),
        json!({
            "state": {
                "recentTracks": [
                    {
                        "reciter": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" },
                        "surah": { "id": 18 },
                        "rewayatId": "hafs",
                        "progress": 0.5,
                        "duration": 200.0,
                        "timestamp": 1_730_010_000_000i64
                    }
                ]
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "settings": { "sleepTimerInterval": 30 },
                "playback": { "state": "playing", "buffering": true, "rate": 1.25 }
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #4: `adhkar-settings` (v0 -> v1 readingAidsByLanguage + custom font sizes)
    kv.insert(
        KEY_ADHKAR_SETTINGS.to_owned(),
        json!({
            "state": {
                "showTranslation": true,
                "showTransliteration": false,
                "arabicFontSize": 30,
                "translationFontSize": 22,
                "transliterationFontSize": 18
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #5: `ambient-store` (authentic `origin/develop` `currentSound`, strips `isEnabled`)
    kv.insert(
        KEY_AMBIENT_STORE.to_owned(),
        json!({
            "state": {
                "isEnabled": true,
                "currentSound": "rain",
                "volume": 0.65
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_ANALYTICS_CONSENT_STORE.to_owned(),
        json!({ "state": { "analyticsEnabled": true }, "version": 0 }).to_string(),
    );
    kv.insert(
        KEY_DEV_SETTINGS_STORE.to_owned(),
        json!({ "state": { "debugOverlay": false }, "version": 0 }).to_string(),
    );
    kv.insert(
        KEY_MUSHAF_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "verseRepeatCount": 3,
                "rangeRepeatCount": 2,
                "reciterId": MERGED_FROM_ID
            },
            "version": 0
        })
        .to_string(),
    );
    // Fixed Key #1: `mushaf-settings` (v22, >1024 UTF-16 code units!)
    kv.insert(
        KEY_MUSHAF_SETTINGS.to_owned(),
        json!({
            "state": {
                "rewayah": "warsh",
                "showTajweed": true,
                "showThemes": true,
                "showWBW": true,
                "mushafRenderer": "dk_v2",
                "arabicFontSize": 34,
                "translationFontSize": 22,
                "transliterationFontSize": 18,
                "viewMode": "reading",
                "scrollDirection": "vertical",
                "pageLayout": "fullscreen",
                "arabicTextWeight": "medium",
                "lightThemeId": "sand",
                "darkThemeId": "dark-amber",
                "selectedTranslationId": "en.pickthall",
                "showAllahNameHighlight": true,
                "allahNameHighlightColor": "emerald",
                "recitationHideText": true,
                "readingAidsByLanguage": {
                    "en": {
                        "showTranslation": true,
                        "showTransliteration": true,
                        "wbwShowTranslation": true,
                        "wbwShowTransliteration": false
                    },
                    "ar": {
                        "showTranslation": false,
                        "showTransliteration": false,
                        "wbwShowTranslation": false,
                        "wbwShowTransliteration": false
                    }
                },
                "recentPages": recent_pages
            },
            "version": 22
        })
        .to_string(),
    );
    kv.insert(
        KEY_PLAY_COUNT_STORAGE.to_owned(),
        json!({ "state": { "counts": { "1": 12 } }, "version": 0 }).to_string(),
    );
    kv.insert(
        KEY_RECITER_STORAGE.to_owned(),
        json!({
            "state": { "defaultReciter": { "id": MERGED_FROM_ID } },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({ "state": { "selectedTafseerId": null }, "version": 2 }).to_string(),
    );
    kv.insert(
        KEY_THEME_STORAGE.to_owned(),
        json!({ "state": { "themeMode": "dark", "primaryColor": "Teal" }, "version": 0 })
            .to_string(),
    );
    kv.insert(
        "settings-storage".to_owned(),
        json!({
            "state": {
                "askEveryTime": false,
                "defaultReciterSelection": "useDefault",
                "browseViewMode": "list",
                "browseSortOption": "revelation",
                "reciterProfileViewMode": "card",
                "reciterProfileSortOption": "desc",
                "reciterPreferences": {
                    MERGED_FROM_ID: "warsh-rewayat-id"
                },
                "recitersViewOpenCount": 7
            },
            "version": 0
        })
        .to_string(),
    );
    kv.insert(
        KEY_FOLLOW_ALONG_STORE.to_owned(),
        json!({ "state": { "preferredMode": "mushaf" }, "version": 0 }).to_string(),
    );

    // 14 raw / legacy AsyncStorage keys
    kv.insert(
        KEY_MUSHAF_SEARCH_HISTORY.to_owned(),
        json!(["الكرسي", "الرحمن"]).to_string(),
    );
    kv.insert(
        KEY_RECENT_SEARCHES.to_owned(),
        json!([
            {
                "type": "reciter",
                "item": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" },
                "timestamp": 1_730_011_000_000i64
            },
            {
                "type": "verse",
                "verseKey": "2:255",
                "positions": [1, 2],
                "timestamp": 1_730_011_100_000i64
            }
        ])
        .to_string(),
    );
    kv.insert(
        KEY_ADHKAR_SESSION_V1.to_owned(),
        json!({
            "listId": "morning-adhkar",
            "listTitle": "Morning Adhkar",
            "mode": "all",
            "loop": false,
            "dhikrId": "1",
            "positionSec": 3.5,
            "lastActiveAt": 1_730_011_500_000i64
        })
        .to_string(),
    );
    kv.insert(KEY_LAST_SEEN_CATALOG_VERSION.to_owned(), "42".to_owned());
    kv.insert(
        KEY_RECITER_MERGES_APPLIED.to_owned(),
        RECITER_MERGE_SIGNATURE.to_owned(),
    );
    kv.insert(
        KEY_UPLOADS_LAST_ORPHAN_CHECK.to_owned(),
        "1730012000000".to_owned(),
    );
    kv.insert(KEY_HAS_RATED.to_owned(), "true".to_owned());
    kv.insert(KEY_LAST_SEEN_VERSION.to_owned(), "2.3.0".to_owned());
    // Legacy fallback keys (should be overridden by primary `player-favorite-reciters-storage`)
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS.to_owned(),
        json!(["legacy-ignored-reciter"]).to_string(),
    );
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS.to_owned(),
        json!({ "legacy-ignored-reciter": 1_700_000_000_000i64 }).to_string(),
    );
    kv.insert(
        KEY_LEGACY_LAST_TRACK.to_owned(),
        json!({ "reciterId": MERGED_FROM_ID, "surahId": 1 }).to_string(),
    );
    kv.insert(KEY_LEGACY_LAST_POSITION.to_owned(), "42".to_owned());
    // Disposable catalog cache keys (MUST be skipped!)
    kv.insert(
        KEY_CACHE_RECITERS.to_owned(),
        json!([{ "id": "cached-only" }]).to_string(),
    );
    kv.insert(
        KEY_CACHE_RECITER_SERVERS.to_owned(),
        json!({ "cached": "https://example.invalid" }).to_string(),
    );
    // Legacy app-language (MUST lose precedence to MMKV `i18n.language_preference`!)
    kv.insert("app-language".to_owned(), "en".to_owned());

    kv
}

/// Writes authentic MMKVCore 2.4.0 Meta v4 stores (`.crc[28..32]`, tombstones, truncated tail
/// recovery, plus disposable cache stores `mushaf-layouts` & `mushaf-line-fits`).
fn write_authentic_mmkv_v4_stores(
    primary_dir: &Path,
    fallback_dir: Option<&Path>,
) -> Result<(), String> {
    // 1. i18n (authoritative language_preference = "ar", with tombstone for deleted key)
    let mut i18n = MmkvV4Builder::new().with_page_padding(4096);
    i18n.put_string("language_preference", "en")
        .put_string("obsolete_key", "delete_me")
        .put_tombstone("obsolete_key")
        .put_string("language_preference", "ar");
    must_ok(
        i18n.write_to_dir(primary_dir, MMKV_STORE_I18N),
        "write i18n",
    )?;

    // 2. tablet-sidebar (placed in fallback dir on iOS when provided, else primary dir)
    let sidebar_dir = fallback_dir.unwrap_or(primary_dir);
    let mut sidebar = MmkvV4Builder::new().with_page_padding(4096);
    sidebar.put_bool("collapsed", true);
    must_ok(
        sidebar.write_to_dir(sidebar_dir, MMKV_STORE_TABLET_SIDEBAR),
        "write tablet-sidebar",
    )?;

    // 3. analytics (device_id + truncated corrupt tail after valid record -> recovers cleanly!)
    let mut analytics = MmkvV4Builder::new();
    analytics
        .put_string("device_id", "dev-uuid-m10-9999")
        .mark_last_confirmed_checkpoint()
        .append_raw_tail(&[0x05, b'b', b'a', b'd']); // truncated partial record
    must_ok(
        analytics.write_to_dir(primary_dir, MMKV_STORE_ANALYTICS),
        "write analytics",
    )?;

    // 4. analytics-aggregation (daily reciters w/ merged ID + khatmah + goal)
    let mut agg = MmkvV4Builder::new().with_page_padding(4096);
    agg.put_string(
        "analytics:daily:2026-11-10",
        &json!({
            "listeningMs": 90_000,
            "reciters": {
                MERGED_FROM_ID: 30_000,
                MERGED_TO_ID: 40_000
            }
        })
        .to_string(),
    )
    .put_string(
        "analytics:khatmah:current",
        &json!({
            "id": "khatmah-mmkv-1",
            "startedAt": "2026-11-01T00:00:00Z",
            "surahsCompleted": [1, 2, 3, 4, 5]
        })
        .to_string(),
    )
    .put_string("analytics:goal", "45");
    must_ok(
        agg.write_to_dir(primary_dir, MMKV_STORE_ANALYTICS_AGGREGATION),
        "write analytics-aggregation",
    )?;

    // 5. mushaf-session (authoritative lastReadPage = 293, lastScreenWasMushaf = true)
    let mut session = MmkvV4Builder::new().with_page_padding(4096);
    session
        .put_bool("lastScreenWasMushaf", true)
        .put_f64("lastReadPage", 293.0)
        .put_f64("lastReadSurahId", 18.0)
        .put_f64("lastReadSurahPage", 293.0)
        .put_f64("lastOpeningPage", 293.0)
        .put_string("lastOpeningText", "الْحَمْدُ لِلَّهِ الَّذِي أَنزَلَ عَلَىٰ عَبْدِهِ الْكِتَابَ");
    must_ok(
        session.write_to_dir(primary_dir, MMKV_STORE_MUSHAF_SESSION),
        "write mushaf-session",
    )?;

    // 6. timing-set-rewayah (legacy 'shouba' -> canonical 'shubah')
    let mut timing = MmkvV4Builder::new();
    timing.put_string("rw-shubah-reciter", "shouba");
    must_ok(
        timing.write_to_dir(primary_dir, MMKV_STORE_TIMING_SET_REWAYAH),
        "write timing-set-rewayah",
    )?;

    // 7 & 8. Disposable caches (MUST be skipped!)
    let mut cache = MmkvV4Builder::new();
    cache.put_string("cached_layout_p1", "{\"disposable\":true}");
    must_ok(
        cache.write_to_dir(primary_dir, MMKV_STORE_MUSHAF_LAYOUTS),
        "write mushaf-layouts",
    )?;
    must_ok(
        cache.write_to_dir(primary_dir, MMKV_STORE_MUSHAF_LINE_FITS),
        "write mushaf-line-fits",
    )?;

    Ok(())
}

/// Seeds on-disk media artifacts (MP3s, QCF v4 + legacy v2 fonts, user upload file, ONNX model).
fn seed_on_disk_media(docs_dir: &Path) -> Result<(PathBuf, u64), String> {
    must_ok(std::fs::create_dir_all(docs_dir), "mkdir docs_dir")?;
    let merged_mp3 = docs_dir.join(format!("001_{MERGED_FROM_ID}_hafs.mp3"));
    let mp3_bytes = vec![0xAAu8; 4096];
    must_ok(std::fs::write(&merged_mp3, &mp3_bytes), "write merged mp3")?;
    let other_mp3 = docs_dir.join("018_rec-alafasy_rw-alafasy.mp3");
    must_ok(
        std::fs::write(&other_mp3, vec![0xBBu8; 8192]),
        "write alafasy mp3",
    )?;

    let qcf_dir = docs_dir.join("qcf-fonts");
    must_ok(std::fs::create_dir_all(&qcf_dir), "mkdir qcf-fonts")?;
    must_ok(
        std::fs::write(qcf_dir.join("p1-v4.ttf"), b"qcf-v4-font-1"),
        "write p1-v4",
    )?;
    must_ok(
        std::fs::write(qcf_dir.join("p2-v4.ttf"), b"qcf-v4-font-2"),
        "write p2-v4",
    )?;
    must_ok(
        std::fs::write(qcf_dir.join("QCF2001.ttf"), b"legacy-v2"),
        "write QCF2001",
    )?;

    let uploads_dir = docs_dir.join("user-recitations");
    must_ok(
        std::fs::create_dir_all(&uploads_dir),
        "mkdir user-recitations",
    )?;
    must_ok(
        std::fs::write(uploads_dir.join("taraweeh_01.m4a"), b"audio-upload-bytes"),
        "write taraweeh_01.m4a",
    )?;

    let models_dir = docs_dir.join("models");
    must_ok(std::fs::create_dir_all(&models_dir), "mkdir models")?;
    must_ok(
        std::fs::write(models_dir.join("tilawa_v1.onnx"), b"onnx-model"),
        "write tilawa_v1.onnx",
    )?;

    Ok((merged_mp3, mp3_bytes.len() as u64))
}

// ── Test 1: Full iOS RN v2.x Sandbox + 4 Golden Releases + MD5 Overflow + MMKV v4 + App Group ──

#[test]
fn ios_full_sandbox_migration_mmkv_v4_async_storage_overflow_golden_sqlite_app_group_and_verification()
-> TestResult {
    // Part A: Verify all 4 golden SQLite release snapshots via BayaanEngine::migrate_ios_rn_v2
    // whenever the golden fixture directory is available on disk.
    if let Some(golden_root) = golden_root() {
        for release in ["v2.1.2", "v2.2.1-first-launch", "v2.2.1", "v2.3.0"] {
            let src = golden_root.join(release);
            if !src.is_dir() {
                continue;
            }
            let sb = TempSandbox::new(&format!("ios_golden_{release}"))?;
            let sqlite_dir = sb.path().join("Documents/SQLite");
            must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir golden sqlite")?;
            let mut before_hashes = BTreeMap::new();
            for db_name in [
                "verse-annotations.db",
                "playlists.db",
                "adhkar.db",
                "uploads.db",
                "tafaseer.db",
                "translations.db",
            ] {
                let dst = sqlite_dir.join(db_name);
                must_ok(std::fs::copy(src.join(db_name), &dst), "copy golden db")?;
                before_hashes.insert(db_name.to_owned(), sha256_file(&dst)?);
            }

            let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
            let paths = FfiIosMigrationPaths {
                documents_dir: sb.path().join("Documents").to_string_lossy().into_owned(),
                sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
                async_storage_dir: sb
                    .path()
                    .join("AsyncStorage")
                    .to_string_lossy()
                    .into_owned(),
                app_group_dir: sb.path().join("AppGroup").to_string_lossy().into_owned(),
                legacy_documents_mmkv_dir: None,
                app_group_defaults_json: None,
                current_apple_languages: vec!["en-US".to_owned()],
            };

            assert!(engine.has_ios_rn_v2_legacy_data(paths.clone()));
            let _report = must_ok(
                engine.migrate_ios_rn_v2(paths.clone(), None),
                &format!("migrate golden {release}"),
            )?;
            let verification = must_ok(
                engine.verify_ios_rn_v2_migration(paths),
                &format!("verify golden {release}"),
            )?;
            assert!(
                verification.passed,
                "golden {release} failed verification: {:?}",
                verification.mismatches
            );
            assert_eq!(verification.journal_stages_completed, 10);
            for (db_name, expected_hash) in &before_hashes {
                let after_hash = sha256_file(&sqlite_dir.join(db_name))?;
                assert_eq!(
                    &after_hash, expected_hash,
                    "golden {release}/{db_name} was mutated!"
                );
            }
        }
    }

    // Part B: Full end-to-end iOS RN v2.x sandbox combining all 8 SQLite DBs + 31 AsyncStorage
    // keys (with UTF-16 >1024 MD5 overflow file!) + MMKV Meta v4 (App Group primary + Documents/mmkv
    // fallback) + all 9 App Group UserDefaults keys + on-disk media continuity.
    let sb = TempSandbox::new("ios_full_sandbox")?;
    let docs_dir = sb.path().join("Documents");
    let sqlite_dir = docs_dir.join("SQLite");
    let async_dir = sb
        .path()
        .join("Library/Application Support/com.bayaan.app/RCTAsyncLocalStorage_V1");
    let app_group_dir = sb.path().join("AppGroup");
    let legacy_mmkv_dir = docs_dir.join("mmkv");

    let sqlite_hashes_before = create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
    let kv_entries = build_all_31_kv_entries();
    must_ok(
        write_ios_async_storage(&async_dir, &kv_entries),
        "write iOS AsyncStorage",
    )?;

    // Confirm `mushaf-settings` overflowed into `<md5("mushaf-settings")>` on disk!
    let overflow_file = async_dir.join(ios_async_storage_overflow_filename(KEY_MUSHAF_SETTINGS));
    assert!(
        overflow_file.is_file(),
        "expected mushaf-settings MD5 overflow file to exist"
    );

    write_authentic_mmkv_v4_stores(&app_group_dir, Some(&legacy_mmkv_dir))?;
    let (merged_mp3_path, merged_mp3_size) = seed_on_disk_media(&docs_dir)?;

    let app_group_defaults = json!({
        "widgets.pendingTasbeeh": [
            { "dhikrId": "subhanallah", "count": 33, "day": "2026-11-15", "reset": false }
        ],
        "widgets.adhkarSession": { "period": "morning", "index": 3 },
        "widgets.pendingEvents": [
            { "name": "widget_tapped", "ts": 1_730_020_000_000i64 }
        ],
        "widgets.artworkRequests": { "surahIds": [1, 18] },
        "widgets.commandsHandledThrough": 1_730_019_000_000i64,
        "widgets.adhkarPlaybackOverride": { "active": false },
        "widgets.playbackOverride": { "isPlaying": false },
        "widgets.commandQueue": [],
        "bayaanShareKey": [
            { "path": "/tmp/shared_recitation.mp3", "mimeType": "audio/mpeg", "fileName": "shared_recitation.mp3" }
        ]
    })
    .to_string();

    let paths = FfiIosMigrationPaths {
        documents_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        async_storage_dir: async_dir.to_string_lossy().into_owned(),
        app_group_dir: app_group_dir.to_string_lossy().into_owned(),
        legacy_documents_mmkv_dir: Some(legacy_mmkv_dir.to_string_lossy().into_owned()),
        app_group_defaults_json: Some(app_group_defaults),
        current_apple_languages: vec!["en-US".to_owned()],
    };

    let engine = open_engine_with_db(&sb.path().join("bayaan_v4_user.db"))?;
    let observer = RecordingObserver::new();
    must_ok(
        engine.set_observer(Box::new(BoxedObserver(Arc::clone(&observer)))),
        "set_observer",
    )?;

    assert!(engine.has_ios_rn_v2_legacy_data(paths.clone()));
    assert!(!must_ok(
        engine.is_rn_v2_migration_completed(),
        "is_completed before"
    )?);

    let report = must_ok(
        engine.migrate_ios_rn_v2(paths.clone(), None),
        "migrate_ios_rn_v2",
    )?;
    assert_eq!(report.bookmarks_imported, 2);
    assert_eq!(report.notes_imported, 2); // notes + orphan notes_new
    assert_eq!(report.highlights_imported, 2);
    assert_eq!(report.playlists_imported, 1);
    assert_eq!(report.playlist_items_imported, 2);
    assert_eq!(report.favorite_adhkar_imported, 1);
    assert_eq!(report.custom_reciters_imported, 1);
    assert_eq!(report.user_uploads_imported, 1);
    assert_eq!(report.recitation_takes_imported, 1);
    assert_eq!(report.recitation_take_ayat_imported, 1);
    assert_eq!(report.recitation_word_results_imported, 2);
    assert_eq!(report.recitation_dismissed_flags_imported, 1);
    assert_eq!(report.timestamps_cached_surahs_imported, 1);
    assert_eq!(report.timestamps_ayahs_imported, 2); // ayah 0 + ayah 1, orphan surah 2 excluded
    assert_eq!(report.tafaseer_editions_imported, 1);
    assert_eq!(report.tafaseer_verses_imported, 2);
    assert_eq!(report.translation_editions_imported, 1);
    assert_eq!(report.translation_verses_imported, 1);
    assert_eq!(report.favorite_reciters_imported, 2);
    assert_eq!(report.favorite_surahs_imported, 1);
    assert_eq!(report.listening_history_imported, 1);
    assert_eq!(report.downloads_imported, 2);
    assert_eq!(report.download_sizes_recomputed, 2);
    assert_eq!(report.khatmah_plans_imported, 1);
    assert_eq!(report.widget_pending_tasbeeh_drained, 1);
    // @ai-start
    // Queued events are left for the live widget sync, which sends them.
    assert_eq!(report.widget_pending_events_drained, 0);
    // @ai-end
    assert_eq!(report.share_handoffs_imported, 1);
    assert!(report.reciter_merges_applied > 0);
    assert!(report.search_history_imported >= 4);

    // Observer received monotonic MigrationProgress (0..=10) + UserDataChanged!
    let progress = observer.progress_snapshot()?;
    assert_eq!(progress.len(), 11, "expected 10 stage starts + final 10/10");
    assert_eq!(progress[0].1, 0);
    assert_eq!(progress[10].1, 10);
    assert_eq!(progress[10].2, 10);
    for w in progress.windows(2) {
        assert!(w[0].1 <= w[1].1, "progress must be monotonic");
    }
    let ud_events = observer.user_data_snapshot()?;
    assert!(!ud_events.is_empty(), "expected UserDataChanged event");

    // Journal & completion flag
    assert!(must_ok(
        engine.is_rn_v2_migration_completed(),
        "is_completed after"
    )?);
    let journal = must_ok(engine.list_migration_journal(), "list_migration_journal")?;
    assert_eq!(journal.len(), 10);
    assert!(journal.iter().all(|e| e.status == "completed"));

    // Verification passes 100%
    let verification = must_ok(
        engine.verify_ios_rn_v2_migration(paths.clone()),
        "verify_ios_rn_v2_migration",
    )?;
    assert!(
        verification.passed,
        "iOS verification failed: {:?}",
        verification.mismatches
    );
    assert!(verification.migration_completed);
    assert_eq!(verification.journal_stages_completed, 10);
    assert_eq!(verification.journal_stages_total, 10);
    assert_eq!(verification.media_continuity.downloaded_mp3_files_found, 2);
    assert_eq!(verification.media_continuity.qcf_v4_fonts_preserved, 2);
    assert_eq!(
        verification.media_continuity.legacy_qcf_v2_fonts_detected,
        1
    );
    assert_eq!(verification.media_continuity.user_recitation_files_found, 1);
    assert_eq!(verification.media_continuity.tilawa_onnx_models_found, 1);
    assert!(
        verification
            .media_continuity
            .missing_tracked_upload_files
            .is_empty()
    );

    // Canonical Bayaan 4.0 APIs immediately reflect migrated settings, language, session & media!
    let settings = must_ok(engine.get_app_settings(), "get_app_settings")?;
    assert_eq!(settings.language, LanguageCode::Ar);
    assert_eq!(engine.current_language(), LanguageCode::Ar);
    assert_eq!(settings.rewayah, RewayahId::Warsh);
    assert_eq!(
        settings.mushaf_script,
        bayaan_models::MushafScript::Madani1421
    );
    assert!(settings.tajweed_enabled);
    assert_eq!(settings.reading_theme_id, "sand");
    assert_eq!(settings.dark_reading_theme_id, "dark-amber");
    assert_eq!(settings.appearance_mode, "dark");
    assert_eq!(settings.view_mode, "list"); // v9 reading -> list
    assert_eq!(settings.scroll_direction, "vertical");
    assert_eq!(settings.page_design, "fullscreen");
    assert_eq!(settings.active_tafseer_id.as_deref(), Some("169"));
    assert_eq!(settings.default_reciter_id.as_deref(), Some(MERGED_TO_ID));
    assert!((settings.playback_speed - 1.25).abs() < 1e-4);
    assert!((settings.arabic_font_scale - 1.32).abs() < 1e-3); // 34pt -> step 7 -> 1.32x
    assert!((settings.translation_font_scale - (22.0 / 18.0)).abs() < 1e-3);
    assert!(settings.last_screen_was_mushaf);

    // BLOCKER-2: Live TafseerEngine, TranslationEngine & LocalTimestampCacheDb immediately serve migrated data!
    let taf_cat = must_ok(engine.list_tafseer_catalog(None), "list_tafseer_catalog")?;
    let taf_169 = must_some(
        taf_cat.iter().find(|e| e.identifier == "169"),
        "migrated tafseer 169 in live catalog",
    )?;
    assert_eq!(taf_169.verse_count, 2);
    let verse_tafs = must_ok(
        engine.get_verse_tafaseer(1, 1, vec!["169".to_owned()]),
        "get_verse_tafaseer 1:1",
    )?;
    assert_eq!(verse_tafs.len(), 1);
    assert!(verse_tafs[0].plain_text.contains("Bismillah commentary"));
    let verse_tafs_2 = must_ok(
        engine.get_verse_tafaseer(1, 2, vec!["169".to_owned()]),
        "get_verse_tafaseer 1:2",
    )?;
    assert_eq!(verse_tafs_2.len(), 1);
    assert!(
        verse_tafs_2[0]
            .plain_text
            .contains("Alhamdulillah commentary")
    );
    // Also verify FTS5 search index on live `tafaseer.db` directly!
    let live_taf_engine = must_ok(
        bayaan_content::TafseerEngine::open(sb.path().join("tafaseer.db")),
        "open live tafaseer.db",
    )?;
    let taf_hits = must_ok(
        live_taf_engine.search("Bismillah", Some(&["169"]), 10, 0),
        "live tafaseer FTS5 search",
    )?;
    assert_eq!(taf_hits.len(), 1);

    let tr_cat = must_ok(
        engine.list_translation_catalog(None),
        "list_translation_catalog",
    )?;
    let tr_pick = must_some(
        tr_cat.iter().find(|e| e.identifier == "en.pickthall"),
        "migrated en.pickthall in live catalog",
    )?;
    assert_eq!(tr_pick.verse_count, 1);
    assert_eq!(
        tr_pick.install_state,
        bayaan_ffi::FfiEditionInstallState::Installed
    );
    let verse_trs = must_ok(
        engine.get_verse_translations(1, 1, vec!["en.pickthall".to_owned()]),
        "get_verse_translations",
    )?;
    assert_eq!(verse_trs.len(), 1);
    assert!(verse_trs[0].text.contains("Beneficent"));
    let tr_hits = must_ok(
        engine.search_translations(
            "Beneficent".to_owned(),
            vec!["en.pickthall".to_owned()],
            10,
            None,
        ),
        "search_translations",
    )?;
    assert_eq!(tr_hits.len(), 1);

    assert!(engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 1));
    assert!(!engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 2));
    assert_eq!(
        engine
            .timing_get_remembered_rewayah("rw-shubah-reciter".to_owned())
            .as_deref(),
        Some("shubah")
    );
    let raw_ts = must_ok(
        engine.timestamps_raw_for_surah("rw-alafasy".to_owned(), 1),
        "timestamps_raw_for_surah",
    )?;
    assert_eq!(raw_ts.len(), 2); // ayah 0 pre-roll + ayah 1!
    assert_eq!(raw_ts[0].ayah, 0);
    assert_eq!(raw_ts[1].ayah, 1);
    let surah_ts = must_ok(
        engine.timestamps_for_surah("rw-alafasy".to_owned(), 1),
        "timestamps_for_surah",
    )?;
    assert_eq!(surah_ts.len(), 1);
    assert_eq!(surah_ts[0].timestamp_from_ms, 4200);

    // MAJOR-2 / R1-M3 / R1-m1 live BayaanUI preference projections!
    let adhkar_v1_raw = must_some(
        must_ok(
            engine.get_preference("adhkar-settings-v1".to_owned()),
            "adhkar-settings-v1",
        )?,
        "adhkar-settings-v1 hydrated",
    )?;
    let adhkar_v1: serde_json::Value = must_ok(
        serde_json::from_str(&adhkar_v1_raw),
        "parse adhkar-settings-v1",
    )?;
    assert_eq!(adhkar_v1["arabicFontSize"], 30.0);
    assert_eq!(adhkar_v1["translationFontSize"], 22.0);
    assert_eq!(adhkar_v1["transliterationFontSize"], 18.0);
    assert_eq!(
        adhkar_v1["readingAidsByLanguage"]["en"]["showTranslation"],
        true
    );
    assert_eq!(
        adhkar_v1["readingAidsByLanguage"]["en"]["showTransliteration"],
        false
    );
    assert_eq!(
        must_ok(
            engine.get_preference("settings.askEveryTime".to_owned()),
            "askEveryTime"
        )?,
        Some("0".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("settings.defaultReciterSelection".to_owned()),
            "defaultReciterSelection"
        )?,
        Some("useDefault".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("browseViewMode".to_owned()),
            "browseViewMode"
        )?,
        Some("list".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("browseSortOption".to_owned()),
            "browseSortOption"
        )?,
        Some("revelation".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("reciterProfileViewMode".to_owned()),
            "reciterProfileViewMode"
        )?,
        Some("card".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("reciterProfileSortOption".to_owned()),
            "reciterProfileSortOption"
        )?,
        Some("desc".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference(format!("reciterPreferences:{MERGED_TO_ID}")),
            "reciterPreferences merged"
        )?,
        Some("warsh-rewayat-id".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("home.reciters_view_open_count".to_owned()),
            "open count"
        )?,
        Some("7".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("lastReadSurahId".to_owned()),
            "lastReadSurahId"
        )?,
        Some("18".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("ui.accentColor".to_owned()),
            "ui.accentColor"
        )?,
        Some("Teal".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("ui.mushafTranslationFontSize".to_owned()),
            "mushafTranslationFontSize"
        )?,
        Some("4".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("ui.mushafTransliterationFontSize".to_owned()),
            "mushafTransliterationFontSize"
        )?,
        Some("3".to_owned())
    );
    let timing_map_raw = must_some(
        must_ok(
            engine.get_preference("timing-set-rewayah".to_owned()),
            "timing map",
        )?,
        "timing-set-rewayah map",
    )?;
    assert!(timing_map_raw.contains("rw-shubah-reciter"));
    assert!(timing_map_raw.contains("shubah"));
    assert_eq!(
        engine
            .timing_get_remembered_rewayah("rw-shubah-reciter".to_owned())
            .as_deref(),
        Some("shubah")
    );

    let session = must_some(
        must_ok(
            engine.get_mushaf_session_state(),
            "get_mushaf_session_state",
        )?,
        "mushaf session",
    )?;
    assert_eq!(session.page, 293);
    assert_eq!(session.rewayah, RewayahId::Warsh);

    let aids_en = must_ok(
        engine.get_reading_aids_for_language(LanguageCode::En),
        "reading aids en",
    )?;
    assert!(aids_en.show_translation);
    assert!(aids_en.show_transliteration);

    // Check What's New version synced to user_meta
    assert!(!must_ok(
        engine.whats_new_should_show("2.3.0".to_owned()),
        "whats_new"
    )?);

    // Check fraction progress bug fix (0.5 * 200.0s = 100,000 ms) + reciter merge
    let history = must_ok(engine.list_listening_history(10), "list_listening_history")?;
    assert_eq!(history.len(), 1);
    assert_eq!(history[0].reciter_id, MERGED_TO_ID);
    assert_eq!(history[0].duration_ms, 200_000);
    assert_eq!(history[0].position_ms, 100_000);

    // Check MMKV fallback store (`tablet-sidebar`) & disposable cache skipping
    assert_eq!(
        must_ok(
            engine.get_preference("tablet-sidebar.collapsed".to_owned()),
            "sidebar"
        )?,
        Some("true".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("analytics.device_id".to_owned()),
            "device_id"
        )?,
        Some("\"dev-uuid-m10-9999\"".to_owned())
    );
    assert_eq!(
        must_ok(
            engine.get_preference("timing_set_rewayah.rw-shubah-reciter".to_owned()),
            "timing"
        )?,
        Some("\"shubah\"".to_owned())
    );
    assert!(must_ok(engine.get_preference("bayaan_reciters".to_owned()), "cache")?.is_none());
    assert!(
        must_ok(
            engine.get_preference("mmkv.mushaf-layouts.cached_layout_p1".to_owned()),
            "mmkv cache"
        )?
        .is_none()
    );

    // Check on-disk MP3 was NEVER renamed and size was recomputed from disk!
    assert!(
        merged_mp3_path.is_file(),
        "legacy MP3 file must not be renamed or deleted"
    );
    let dls = must_ok(engine.list_downloaded_surahs(), "list_downloaded_surahs")?;
    let merged_dl = must_some(
        dls.iter()
            .find(|d| d.reciter_id == MERGED_TO_ID && d.surah_number == 1),
        "merged downloaded surah",
    )?;
    assert_eq!(merged_dl.file_size_bytes, merged_mp3_size);

    // Verify all legacy SQLite DB files are 100% byte-identical!
    for (db_name, expected_hash) in &sqlite_hashes_before {
        let after_hash = sha256_file(&sqlite_dir.join(db_name))?;
        assert_eq!(&after_hash, expected_hash, "{db_name} was modified!");
    }

    // Post-upgrade edit protection + idempotency on re-run
    must_ok(
        engine.update_app_settings(FfiAppSettingsPatch {
            language: Some(LanguageCode::En),
            ..FfiAppSettingsPatch::default()
        }),
        "post-upgrade language edit",
    )?;
    let rerun = must_ok(
        engine.migrate_ios_rn_v2(paths.clone(), None),
        "idempotent rerun",
    )?;
    assert_eq!(rerun.bookmarks_imported, 0);
    assert_eq!(rerun.playlists_imported, 0);
    assert_eq!(rerun.downloads_imported, 0);
    assert_eq!(rerun.preferences_imported, 0);
    // Post-upgrade language edit MUST NOT be overwritten!
    assert_eq!(
        must_ok(engine.get_app_settings(), "settings after rerun")?.language,
        LanguageCode::En
    );
    let verify_after_rerun = must_ok(engine.verify_ios_rn_v2_migration(paths), "verify rerun")?;
    assert!(verify_after_rerun.passed);

    must_ok(engine.clear_observer(), "clear_observer")?;
    Ok(())
}

// ── Test 2: Full Android IR-AND-001 Sandbox (RKStorage 0o444 + MMKV v4 + 8 SQLite DBs + bayaan_widgets.xml) ──

#[test]
fn android_ir_and_001_full_sandbox_rkstorage_mmkv_v4_eight_sqlite_widgets_xml_and_verification()
-> TestResult {
    let sb = TempSandbox::new("android_ir_and_001")?;
    let files_dir = sb.path().join("files");
    let sqlite_dir = sb.path().join("databases");
    let mmkv_dir = files_dir.join("mmkv");
    let rk_path = sqlite_dir.join("RKStorage");

    let sqlite_hashes_before = create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
    let kv_entries = build_all_31_kv_entries();
    must_ok(
        write_android_rk_storage(&rk_path, &kv_entries),
        "write RKStorage",
    )?;
    let rk_hash_before = sha256_file(&rk_path)?;

    // Mark RKStorage strictly read-only at the OS level (0o444) to prove SQLITE_OPEN_READ_ONLY!
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        must_ok(
            std::fs::set_permissions(&rk_path, std::fs::Permissions::from_mode(0o444)),
            "chmod 0444 RKStorage",
        )?;
    }

    write_authentic_mmkv_v4_stores(&mmkv_dir, None)?;
    let (merged_mp3_path, merged_mp3_size) = seed_on_disk_media(&files_dir)?;

    let widgets_prefs_json = json!({
        "pendingTasbeeh": [
            { "dhikrId": "alhamdulillah", "count": 33, "day": "2026-11-18", "reset": false }
        ],
        "adhkarSession": { "period": "evening", "index": 1 },
        "pendingEvents": [
            { "name": "glance_tap", "ts": 1_730_030_000_000i64 }
        ],
        "config.101": { "reciterId": "rec-alafasy" },
        "config.202": { "source": "downloads" }
    })
    .to_string();

    let i18n_util_prefs_json = json!({ "language_preference": "en" }).to_string();

    let request = FfiAndroidMigrationPaths {
        files_dir: files_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        rk_storage_db_path: Some(rk_path.to_string_lossy().into_owned()),
        mmkv_dir: Some(mmkv_dir.to_string_lossy().into_owned()),
        widgets_prefs_json: Some(widgets_prefs_json.clone()),
        i18n_util_prefs_json: Some(i18n_util_prefs_json),
        current_system_locales: vec!["en-US".to_owned()],
    };

    let engine = open_engine_with_db(&sb.path().join("android_user_v4.db"))?;
    let observer = RecordingObserver::new();
    must_ok(
        engine.set_observer(Box::new(BoxedObserver(Arc::clone(&observer)))),
        "set_observer",
    )?;

    // Check widget key classifier preserves `config.<appWidgetId>` untouched
    let classified = engine.classify_widget_prefs_keys(widgets_prefs_json);
    assert_eq!(
        classified.preserved_config_keys,
        vec!["config.101", "config.202"]
    );
    assert!(
        classified
            .drainable_keys
            .contains(&"pendingTasbeeh".to_owned())
    );
    assert!(
        classified
            .drainable_keys
            .contains(&"adhkarSession".to_owned())
    );
    // @ai-start
    assert!(
        !classified
            .drainable_keys
            .contains(&"pendingEvents".to_owned())
    );
    // @ai-end

    assert!(engine.has_android_rn_v2_legacy_data(request.clone()));

    let report = must_ok(
        engine.migrate_android_rn_v2(request.clone(), None),
        "migrate_android_rn_v2",
    )?;
    assert_eq!(report.bookmarks_imported, 2);
    assert_eq!(report.notes_imported, 2);
    assert_eq!(report.highlights_imported, 2);
    assert_eq!(report.playlists_imported, 1);
    assert_eq!(report.playlist_items_imported, 2);
    assert_eq!(report.recitation_takes_imported, 1);
    assert_eq!(report.recitation_word_results_imported, 2);
    assert_eq!(report.timestamps_cached_surahs_imported, 1);
    assert_eq!(report.timestamps_ayahs_imported, 2);
    assert_eq!(report.tafaseer_editions_imported, 1);
    assert_eq!(report.translation_editions_imported, 1);
    assert_eq!(report.downloads_imported, 2);
    assert_eq!(report.download_sizes_recomputed, 2);
    assert_eq!(report.widget_pending_tasbeeh_drained, 1);
    // @ai-start
    // Queued events are left for the live widget sync, which sends them.
    assert_eq!(report.widget_pending_events_drained, 0);
    // @ai-end
    assert!(report.reciter_merges_applied > 0);

    // Observer events emitted cleanly
    let progress = observer.progress_snapshot()?;
    assert_eq!(progress.len(), 11);
    assert_eq!(progress[10].1, 10);
    assert!(!observer.user_data_snapshot()?.is_empty());

    // Authoritative MMKV `i18n.language_preference` ("ar") beat `app-language` ("en") & `i18n_util` ("en")!
    assert_eq!(
        must_ok(
            engine.get_preference("i18n.language_preference".to_owned()),
            "lang pref"
        )?,
        Some("\"ar\"".to_owned())
    );
    assert_eq!(
        must_ok(engine.get_app_settings(), "android app settings")?.language,
        LanguageCode::Ar
    );

    // `config.101` / `config.202` were NOT imported or cleared from preferences
    assert!(must_ok(engine.get_preference("config.101".to_owned()), "config.101")?.is_none());

    // `verify_android_rn_v2_migration` passes 100%!
    let verification = must_ok(
        engine.verify_android_rn_v2_migration(request),
        "verify_android_rn_v2_migration",
    )?;
    assert!(
        verification.passed,
        "Android verification failed: {:?}",
        verification.mismatches
    );
    assert!(verification.migration_completed);
    assert_eq!(verification.journal_stages_completed, 10);

    // BLOCKER-2 (Android IR-AND-001): Live TafseerEngine, TranslationEngine & LocalTimestampCacheDb serve migrated data!
    assert_eq!(
        must_ok(
            engine.get_verse_tafaseer(1, 1, vec!["169".to_owned()]),
            "android live tafseer"
        )?
        .len(),
        1
    );
    assert_eq!(
        must_ok(
            engine.get_verse_translations(1, 1, vec!["en.pickthall".to_owned()]),
            "android live translation"
        )?
        .len(),
        1
    );
    assert!(engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 1));
    assert!(!engine.timestamps_is_surah_cached_locally("rw-alafasy".to_owned(), 2));
    assert_eq!(
        engine
            .timing_get_remembered_rewayah("rw-shubah-reciter".to_owned())
            .as_deref(),
        Some("shubah")
    );

    // MP3 untouched + size recomputed
    assert!(merged_mp3_path.is_file());
    let dls = must_ok(engine.list_downloaded_surahs(), "list_downloaded_surahs")?;
    let merged_dl = must_some(
        dls.iter()
            .find(|d| d.reciter_id == MERGED_TO_ID && d.surah_number == 1),
        "android merged dl",
    )?;
    assert_eq!(merged_dl.file_size_bytes, merged_mp3_size);

    // Every legacy file including read-only RKStorage is byte-identical!
    assert_eq!(sha256_file(&rk_path)?, rk_hash_before);
    for (db_name, expected_hash) in &sqlite_hashes_before {
        assert_eq!(&sha256_file(&sqlite_dir.join(db_name))?, expected_hash);
    }

    must_ok(engine.clear_observer(), "clear_observer")?;
    Ok(())
}

// ── Test 3: Mid-Stage Cancellation Crash-Resume & Identical Checksum via FFI (iOS + Android) ──

#[test]
fn ios_and_android_mid_stage_cancellation_crash_resume_and_idempotency_via_ffi() -> TestResult {
    // A. iOS crash-resume via FfiCancellationToken triggered inside observer at stage 4
    {
        let sb = TempSandbox::new("ios_crash_resume")?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");

        create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
        must_ok(
            write_ios_async_storage(&async_dir, &build_all_31_kv_entries()),
            "write async",
        )?;
        write_authentic_mmkv_v4_stores(&app_group_dir, None)?;
        seed_on_disk_media(&docs_dir)?;

        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };

        // Baseline uninterrupted migration for reference checksum
        let baseline = open_engine_with_db(&sb.path().join("baseline.db"))?;
        must_ok(
            baseline.migrate_ios_rn_v2(paths.clone(), None),
            "baseline iOS",
        )?;
        let baseline_verify = must_ok(
            baseline.verify_ios_rn_v2_migration(paths.clone()),
            "baseline verify",
        )?;
        assert!(baseline_verify.passed);

        // Interrupted migration cancelled mid-flight at completed_stages == 4
        let resumed_db = sb.path().join("resumed.db");
        let token = FfiCancellationToken::new();
        let engine1 = open_engine_with_db(&resumed_db)?;
        let cancelling_obs = RecordingObserver::cancelling_at(4, Arc::clone(&token));
        must_ok(
            engine1.set_observer(Box::new(BoxedObserver(cancelling_obs))),
            "set cancelling observer",
        )?;

        let err = engine1.migrate_ios_rn_v2(paths.clone(), Some(Arc::clone(&token)));
        assert!(
            matches!(err, Err(BayaanError::Cancelled)),
            "expected Cancelled, got {err:?}"
        );
        assert!(!must_ok(
            engine1.is_rn_v2_migration_completed(),
            "not completed"
        )?);
        let partial_journal = must_ok(engine1.list_migration_journal(), "partial journal")?;
        assert_eq!(partial_journal.len(), 4);
        let failed_verify = must_ok(
            engine1.verify_ios_rn_v2_migration(paths.clone()),
            "partial verify",
        )?;
        assert!(!failed_verify.passed);
        must_ok(engine1.clear_observer(), "clear observer")?;
        drop(engine1);

        // Re-open DB fresh (simulating app relaunch after crash) and resume seamlessly!
        let engine2 = open_engine_with_db(&resumed_db)?;
        let resume_report = must_ok(engine2.migrate_ios_rn_v2(paths.clone(), None), "resume iOS")?;
        // Already committed stages 1..=4 (bookmarks, playlists, adhkar, uploads) MUST report 0 re-imports!
        assert_eq!(resume_report.bookmarks_imported, 0);
        assert_eq!(resume_report.playlists_imported, 0);
        assert_eq!(resume_report.favorite_adhkar_imported, 0);
        assert_eq!(resume_report.user_uploads_imported, 0);
        // Remaining stages 5..=10 imported cleanly!
        assert_eq!(resume_report.recitation_takes_imported, 1);
        assert_eq!(resume_report.timestamps_cached_surahs_imported, 1);
        assert_eq!(resume_report.tafaseer_editions_imported, 1);
        assert_eq!(resume_report.downloads_imported, 2);

        let resumed_verify = must_ok(engine2.verify_ios_rn_v2_migration(paths), "resumed verify")?;
        assert!(resumed_verify.passed);
        assert_eq!(
            resumed_verify.verification_checksum,
            baseline_verify.verification_checksum
        );
    }

    // B. Android IR-AND-001 crash-resume via FfiCancellationToken triggered at stage 6
    {
        let sb = TempSandbox::new("android_crash_resume")?;
        let files_dir = sb.path().join("files");
        let sqlite_dir = sb.path().join("databases");
        let mmkv_dir = files_dir.join("mmkv");
        let rk_path = sqlite_dir.join("RKStorage");

        create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
        must_ok(
            write_android_rk_storage(&rk_path, &build_all_31_kv_entries()),
            "write RK",
        )?;
        write_authentic_mmkv_v4_stores(&mmkv_dir, None)?;
        seed_on_disk_media(&files_dir)?;

        let req = FfiAndroidMigrationPaths {
            files_dir: files_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            rk_storage_db_path: Some(rk_path.to_string_lossy().into_owned()),
            mmkv_dir: Some(mmkv_dir.to_string_lossy().into_owned()),
            widgets_prefs_json: None,
            i18n_util_prefs_json: None,
            current_system_locales: vec!["ar-SA".to_owned()],
        };

        let baseline = open_engine_with_db(&sb.path().join("and_base.db"))?;
        must_ok(
            baseline.migrate_android_rn_v2(req.clone(), None),
            "baseline android",
        )?;
        let base_verify = must_ok(
            baseline.verify_android_rn_v2_migration(req.clone()),
            "base android verify",
        )?;
        assert!(base_verify.passed);

        let resumed_db = sb.path().join("and_resumed.db");
        let token = FfiCancellationToken::new();
        let engine1 = open_engine_with_db(&resumed_db)?;
        must_ok(
            engine1.set_observer(Box::new(BoxedObserver(RecordingObserver::cancelling_at(
                6,
                Arc::clone(&token),
            )))),
            "set obs",
        )?;
        let err = engine1.migrate_android_rn_v2(req.clone(), Some(Arc::clone(&token)));
        assert!(matches!(err, Err(BayaanError::Cancelled)));
        assert_eq!(
            must_ok(engine1.list_migration_journal(), "journal")?.len(),
            6
        );
        must_ok(engine1.clear_observer(), "clear obs")?;
        drop(engine1);

        let engine2 = open_engine_with_db(&resumed_db)?;
        let resume_report = must_ok(engine2.migrate_android_rn_v2(req.clone(), None), "resume")?;
        // @ai-start
        // Six stages were committed: the five user databases and the key-value data. The
        // downloadable content comes after the user data, so both of its stages are still to run.
        assert_eq!(resume_report.downloads_imported, 0);
        assert_eq!(resume_report.timestamps_cached_surahs_imported, 1);
        assert_eq!(resume_report.tafaseer_editions_imported, 1);
        // @ai-end

        let resumed_verify = must_ok(
            engine2.verify_android_rn_v2_migration(req),
            "resumed android verify",
        )?;
        assert!(resumed_verify.passed);
        assert_eq!(
            resumed_verify.verification_checksum,
            base_verify.verification_checksum
        );
    }

    Ok(())
}

// ── Test 4: Fresh-Install Detection Ignores Bundled/Retired SQLite DBs & Disposable Caches ──

#[test]
fn fresh_install_detection_ignores_bundled_and_retired_dbs_and_caches() -> TestResult {
    let sb = TempSandbox::new("fresh_install_probe")?;
    let docs_dir = sb.path().join("Documents");
    let sqlite_dir = docs_dir.join("SQLite");
    let mmkv_dir = sb.path().join("AppGroup");
    must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir sqlite")?;
    must_ok(std::fs::create_dir_all(&mmkv_dir), "mkdir mmkv")?;

    // Only bundled read-only DBs, retired DBs, and disposable MMKV caches exist
    for ignored in [
        "quran-search-v1.db",
        "dk_words.v2.db",
        "dk_readings.v1.db",
        "timestamps_v3.db",
        "timestamps_v4.db",
        "irab-v1.db",
    ] {
        must_ok(
            std::fs::write(sqlite_dir.join(ignored), b"sqlite"),
            "write ignored",
        )?;
    }
    let mut cache = MmkvV4Builder::new();
    cache.put_string("k", "v");
    must_ok(
        cache.write_to_dir(&mmkv_dir, MMKV_STORE_MUSHAF_LAYOUTS),
        "cache1",
    )?;
    must_ok(
        cache.write_to_dir(&mmkv_dir, MMKV_STORE_MUSHAF_LINE_FITS),
        "cache2",
    )?;

    let engine = must_ok(BayaanEngine::in_memory(), "in_memory")?;
    let ios_paths = FfiIosMigrationPaths {
        documents_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        async_storage_dir: sb.path().join("NoAsync").to_string_lossy().into_owned(),
        app_group_dir: mmkv_dir.to_string_lossy().into_owned(),
        legacy_documents_mmkv_dir: None,
        app_group_defaults_json: Some(json!({ "config.1": { "x": 1 } }).to_string()),
        current_apple_languages: vec!["en".to_owned()],
    };
    assert!(!engine.has_ios_rn_v2_legacy_data(ios_paths));

    let android_paths = FfiAndroidMigrationPaths {
        files_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        rk_storage_db_path: None,
        mmkv_dir: Some(mmkv_dir.to_string_lossy().into_owned()),
        widgets_prefs_json: Some(json!({ "config.101": { "reciterId": "x" } }).to_string()),
        i18n_util_prefs_json: None,
        current_system_locales: vec!["en-US".to_owned()],
    };
    assert!(!engine.has_android_rn_v2_legacy_data(android_paths));
    Ok(())
}

// ── Test 5: Exhaustive 4-Renderer Hydration (BLOCKER-1), Cleared Tafseer Null (MAJOR-3) & Live Verify Failure Guard (BLOCKER-2) ──

#[test]
fn all_four_mushaf_renderers_cleared_tafseer_null_and_live_content_verification_guard() -> TestResult
{
    // 1. Exhaustive bijection over all 4 production RN renderers + default missing renderer (`dk_v1` -> Madani1405)
    let renderer_cases: [(Option<&str>, bayaan_models::MushafScript); 5] = [
        (Some("dk_v1"), bayaan_models::MushafScript::Madani1405),
        (Some("dk_v2"), bayaan_models::MushafScript::Madani1421),
        (Some("dk_indopak"), bayaan_models::MushafScript::IndoPak),
        (Some("qcf_v2"), bayaan_models::MushafScript::QcfV2),
        (None, bayaan_models::MushafScript::Madani1405),
    ];

    for (idx, (renderer_opt, expected_script)) in renderer_cases.iter().enumerate() {
        let sb = TempSandbox::new(&format!("renderer_case_{idx}"))?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");
        must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir sqlite")?;
        must_ok(std::fs::create_dir_all(&app_group_dir), "mkdir app group")?;

        let mut mushaf_state = serde_json::Map::new();
        mushaf_state.insert("rewayah".to_owned(), json!("hafs"));
        mushaf_state.insert("lightThemeId".to_owned(), json!("sand"));
        if let Some(slug) = renderer_opt {
            mushaf_state.insert("mushafRenderer".to_owned(), json!(slug));
        }
        let mut kv = BTreeMap::new();
        kv.insert(
            KEY_MUSHAF_SETTINGS.to_owned(),
            json!({ "state": mushaf_state, "version": 22 }).to_string(),
        );
        must_ok(write_ios_async_storage(&async_dir, &kv), "write async")?;

        let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };
        must_ok(engine.migrate_ios_rn_v2(paths, None), "migrate renderer")?;
        let settings = must_ok(engine.get_app_settings(), "settings")?;
        assert_eq!(
            settings.mushaf_script, *expected_script,
            "renderer={renderer_opt:?} must map to {expected_script:?}"
        );
    }

    // 2. MAJOR-3: v3 `tafseer-store` with `"selectedTafseerId": null` and `selectedTranslationId: null`
    //    MUST NOT turn JSON null into literal `"null"`, and MUST set `settings.activeTafseerCleared = "1"`.
    {
        let sb = TempSandbox::new("cleared_tafseer_null")?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");
        must_ok(std::fs::create_dir_all(&sqlite_dir), "mkdir sqlite")?;
        must_ok(std::fs::create_dir_all(&app_group_dir), "mkdir app group")?;

        let mut kv = BTreeMap::new();
        kv.insert(
            KEY_TAFSEER_STORE.to_owned(),
            json!({ "state": { "selectedTafseerId": null }, "version": 3 }).to_string(),
        );
        kv.insert(
            KEY_MUSHAF_SETTINGS.to_owned(),
            json!({
                "state": {
                    "mushafRenderer": "dk_v1",
                    "selectedTranslationId": null
                },
                "version": 22
            })
            .to_string(),
        );
        must_ok(write_ios_async_storage(&async_dir, &kv), "write async null")?;

        let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };
        must_ok(
            engine.migrate_ios_rn_v2(paths, None),
            "migrate null tafseer",
        )?;
        let settings = must_ok(engine.get_app_settings(), "settings null")?;
        assert_eq!(
            settings.active_tafseer_id, None,
            "JSON null selectedTafseerId must hydrate as None, never Some(\"null\")"
        );
        assert!(
            !settings
                .active_translation_ids
                .iter()
                .any(|id| id == "null"),
            "JSON null selectedTranslationId must never produce \"null\": {:?}",
            settings.active_translation_ids
        );
        assert_eq!(
            must_ok(
                engine.get_preference("settings.activeTafseerCleared".to_owned()),
                "activeTafseerCleared"
            )?,
            Some("1".to_owned())
        );
    }

    // 3. BLOCKER-2 negative guard: a migrated edition missing from the live databases MUST cause
    //    `verify_ios_rn_v2_migration` to fail (proving verification checks live engines!), unless
    //    the user deleted it.
    {
        let sb = TempSandbox::new("live_verify_guard")?;
        let docs_dir = sb.path().join("Documents");
        let sqlite_dir = docs_dir.join("SQLite");
        let async_dir = sb.path().join("AsyncStorage");
        let app_group_dir = sb.path().join("AppGroup");
        create_all_eight_legacy_sqlite_dbs(&sqlite_dir)?;
        must_ok(std::fs::create_dir_all(&async_dir), "mkdir async")?;
        must_ok(std::fs::create_dir_all(&app_group_dir), "mkdir app group")?;

        let engine = open_engine_with_db(&sb.path().join("user_v4.db"))?;
        let paths = FfiIosMigrationPaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
            async_storage_dir: async_dir.to_string_lossy().into_owned(),
            app_group_dir: app_group_dir.to_string_lossy().into_owned(),
            legacy_documents_mmkv_dir: None,
            app_group_defaults_json: None,
            current_apple_languages: vec!["en-US".to_owned()],
        };
        must_ok(
            engine.migrate_ios_rn_v2(paths.clone(), None),
            "migrate guard",
        )?;
        // Lose the live translation behind the engine's back -> verification MUST fail! (One that
        // the user deletes is no loss: see `migration_regression.rs`.)
        let live_translations = must_ok(
            Connection::open(sb.path().join("translations.db")),
            "open live translations.db",
        )?;
        must_ok(
            live_translations.execute_batch(
                "DELETE FROM translations WHERE identifier = 'en.pickthall';
                 DELETE FROM translation_metadata WHERE identifier = 'en.pickthall';",
            ),
            "lose live translation",
        )?;
        drop(live_translations);
        let failed = must_ok(
            engine.verify_ios_rn_v2_migration(paths.clone()),
            "verify fail",
        )?;
        assert!(
            !failed.passed,
            "verify MUST fail when live translations.db lacks migrated edition"
        );
        assert!(
            failed
                .mismatches
                .iter()
                .any(|m| m.contains("live translations.db") && m.contains("en.pickthall")),
            "expected live translations.db mismatch, got: {:?}",
            failed.mismatches
        );

        // @ai-start
        // A first import that verifies, on a device of its own: from then on a missing edition
        // is one the user deleted.
        let engine = open_engine_with_db(&sb.path().join("verified").join("user_v4.db"))?;
        must_ok(engine.migrate_ios_rn_v2(paths.clone(), None), "migrate")?;
        assert!(
            must_ok(
                engine.verify_ios_rn_v2_migration(paths.clone()),
                "verify ok"
            )?
            .passed
        );
        assert!(must_ok(
            engine.delete_downloaded_translation("en.pickthall".to_owned()),
            "delete verified translation"
        )?);
        let still_ok = must_ok(
            engine.verify_ios_rn_v2_migration(paths.clone()),
            "verify after delete",
        )?;
        assert!(still_ok.passed, "{:?}", still_ok.mismatches);
        // @ai-end

        // Idempotency guarantee: re-running migrate_ios_rn_v2 does NOT resurrect a post-upgrade delete!
        must_ok(engine.migrate_ios_rn_v2(paths, None), "rerun migrate")?;
        let after_rerun = must_ok(
            engine.get_verse_translations(1, 1, vec!["en.pickthall".to_owned()]),
            "still deleted after rerun",
        )?;
        assert!(after_rerun.is_empty());
    }

    Ok(())
}
