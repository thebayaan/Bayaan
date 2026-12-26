//! Comprehensive M10 SQLite upgrade, 5 Zustand key fixes, golden release parity
//! (`v2.1.2`, `v2.2.1-first-launch`, `v2.2.1`, `v2.3.0`), Android `IR-AND-001` sandbox,
//! `RECITER_MERGES`, 8 `rewayah_persisted_id_migrations`, media continuity, and
//! stage-by-stage simulated crash-resume idempotency tests.
//!
//! Strictly zero `unwrap()`, zero `expect()`, zero `unsafe`, zero Apple-only deps.

mod golden_releases;
mod key_value_stores;
mod resume_and_verification;
mod schemas_and_rewayat;
mod widgets;

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use bayaan_db::user_migrate::{
    AndroidMigrationPaths, IosMigrationPaths, LegacySqliteDbClass, MigrationProgressUpdate,
    MigrationStage, RECITER_MERGE_APPLIED_KEY, RECITER_MERGE_SIGNATURE, RECITER_MERGES,
    REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8, REWAYAH_UNKNOWN_FALLBACK, RnV2FullMigrationReport,
    RnV2MigrationBundle, build_android_rn_v2_bundle, build_ios_rn_v2_bundle, canonical_reciter_id,
    classify_legacy_sqlite_db, classify_widget_prefs_keys, discover_legacy_sqlite_dbs,
    inspect_media_continuity, migrate_persisted_rewayah_id, remap_analytics_daily_reciters,
    remap_merged_reciter_value, remap_reciter_string, sha256_hex,
};
use bayaan_db::{DownloadPackKind, UserDb};
use bayaan_models::{BayaanError, RewayahId, VerseKey};
use rusqlite::Connection;
use serde_json::{Value, json};

type TestResult = Result<(), String>;

static SANDBOX_SEQ: AtomicU64 = AtomicU64::new(0);

fn golden_root() -> Option<PathBuf> {
    let dev_root = if let Ok(override_dir) = std::env::var("BAYAAN_DEVELOP_REF_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        PathBuf::from(override_dir)
    } else {
        let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let parent = manifest.parent()?.parent()?.parent()?;
        if parent.join("test-fixtures/golden").is_dir() {
            parent.to_path_buf()
        } else {
            parent.join("Bayaan")
        }
    };
    let golden = dev_root.join("test-fixtures/golden");
    golden.is_dir().then_some(golden)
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
            std::env::temp_dir().join(format!("bayaan_m10_{tag}_{}_{seq}", std::process::id()));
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
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

fn sha256_file(path: &Path) -> Result<String, String> {
    let bytes = std::fs::read(path)
        .map_err(|e| format!("failed to read '{}' for sha256: {e}", path.display()))?;
    Ok(sha256_hex(&bytes))
}

fn must_ok<T, E: std::fmt::Display>(res: Result<T, E>, ctx: &str) -> Result<T, String> {
    res.map_err(|e| format!("{ctx}: {e}"))
}

fn must_some<T>(opt: Option<T>, ctx: &str) -> Result<T, String> {
    opt.ok_or_else(|| format!("expected Some for {ctx}"))
}

fn copy_golden_snapshot(
    golden_root: &Path,
    version: &str,
    dest_dir: &Path,
) -> Result<BTreeMap<String, String>, String> {
    let src_dir = golden_root.join(version);
    if !src_dir.is_dir() {
        return Err(format!(
            "golden snapshot dir missing: {}",
            src_dir.display()
        ));
    }
    std::fs::create_dir_all(dest_dir).map_err(|e| format!("create dest dir: {e}"))?;
    let mut hashes = BTreeMap::new();
    for db_name in [
        "verse-annotations.db",
        "playlists.db",
        "adhkar.db",
        "uploads.db",
        "tafaseer.db",
        "translations.db",
    ] {
        let src = src_dir.join(db_name);
        let dst = dest_dir.join(db_name);
        std::fs::copy(&src, &dst)
            .map_err(|e| format!("copy {} -> {}: {e}", src.display(), dst.display()))?;
        hashes.insert(db_name.to_owned(), sha256_file(&dst)?);
    }
    Ok(hashes)
}
