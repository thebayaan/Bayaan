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

mod android_sandbox;
mod ios_sandbox;
mod resume_and_detection;
mod sqlite_fixtures;
mod store_fixtures;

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
use sqlite_fixtures::create_all_eight_legacy_sqlite_dbs;
use store_fixtures::{build_all_31_kv_entries, seed_on_disk_media, write_authentic_mmkv_v4_stores};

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
