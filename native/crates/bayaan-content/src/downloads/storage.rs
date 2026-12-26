//! Storage screen accounting: category breakdown, byte formatting, the stacked bar and clearing
//! the cache.

use std::path::Path;

use bayaan_db::DownloadedSurah;
use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

use super::library::effective_download_file_bytes;
use super::paths::{
    ExcludedDir, build_excluded_asset_dirs, is_path_in_excluded_dirs, path_to_string,
};
use super::{
    ANDROID_BUNDLED_ASSETS_SUBDIR, QCF_V4_LOCAL_SUBDIR, is_protected_cache_entry,
    resolve_documents_relative_path,
};

/// Minimum visible stacked-bar percentage for any non-zero app storage segment (`storage.tsx`).
pub const STORAGE_MIN_VISIBLE_SEGMENT_PCT: f64 = 2.0;

/// Stacked storage bar segment hex colors (`app/(tabs)/(d.settings)/storage.tsx:198-204`).
pub const STORAGE_COLOR_OTHER_APPS: &str = "#007AFF";
pub const STORAGE_COLOR_DOWNLOADS: &str = "#34C759";
pub const STORAGE_COLOR_UPLOADS: &str = "#FF9500";
pub const STORAGE_COLOR_CACHE: &str = "#8E8E93";
pub const STORAGE_COLOR_FREE: &str = "#E5E5EA";

/// AsyncStorage / UserDb / native UserDefaults keys cleared by "Clear cache"
/// (`services/player/utils/storage.ts:13-38` + native `BayaanAudioPlayer` session key).
///
/// Explicitly preserves favorite reciters, loved surahs, downloaded surahs, and user uploads.
pub const CLEAR_PLAYER_CACHE_STORAGE_KEYS: [&str; 5] = [
    "player-store",
    "player-recently-played-storage",
    "@bayaan/last_track",
    "@bayaan/last_position",
    "bayaan.mainPlayerSession.v1",
];

/// Canonical 5 storage categories displayed in `Settings -> Storage` (`storage.tsx:284-315`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum StorageCategoryId {
    OtherApps,
    Downloads,
    Uploads,
    Cache,
    Free,
}

/// Static display metadata for one of the 5 Storage screen categories.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct StorageCategorySpec {
    pub id: StorageCategoryId,
    pub key: &'static str,
    pub color_hex: &'static str,
    pub i18n_key: &'static str,
}

/// All 5 Storage categories in exact `storage.tsx` stacked-bar and legend order.
pub const STORAGE_CATEGORIES: [StorageCategorySpec; 5] = [
    StorageCategorySpec {
        id: StorageCategoryId::OtherApps,
        key: "otherApps",
        color_hex: STORAGE_COLOR_OTHER_APPS,
        i18n_key: "settings:storage.otherApps",
    },
    StorageCategorySpec {
        id: StorageCategoryId::Downloads,
        key: "downloads",
        color_hex: STORAGE_COLOR_DOWNLOADS,
        i18n_key: "settings:storage.downloads",
    },
    StorageCategorySpec {
        id: StorageCategoryId::Uploads,
        key: "uploads",
        color_hex: STORAGE_COLOR_UPLOADS,
        i18n_key: "common:terms.uploads",
    },
    StorageCategorySpec {
        id: StorageCategoryId::Cache,
        key: "cache",
        color_hex: STORAGE_COLOR_CACHE,
        i18n_key: "settings:storage.cache",
    },
    StorageCategorySpec {
        id: StorageCategoryId::Free,
        key: "free",
        color_hex: STORAGE_COLOR_FREE,
        i18n_key: "settings:storage.free",
    },
];

/// Binary (1024-based) byte display unit matching `storageService.ts::formatBytes`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum StorageByteUnit {
    Bytes,
    Kb,
    Mb,
    Gb,
}

impl StorageByteUnit {
    pub const fn i18n_key(self) -> &'static str {
        match self {
            Self::Bytes => "content:units.bytes",
            Self::Kb => "content:units.kb",
            Self::Mb => "content:units.mb",
            Self::Gb => "content:units.gb",
        }
    }
}

/// Locale-ready formatted byte quantity ready for `i18n.t(unit_i18n_key, { value })` + digit localization.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FormattedStorageBytes {
    pub value: String,
    pub unit: StorageByteUnit,
    pub unit_i18n_key: &'static str,
}

/// Portable filesystem path configuration for categorized on-disk storage inspection (`IR-AND-002`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StorageBreakdownPaths<'a> {
    pub documents_dir: &'a Path,
    pub caches_dir: Option<&'a Path>,
    pub sqlite_dir: Option<&'a Path>,
    /// Optional read-only extracted bundled assets directory (e.g. Android `<filesDir>/bayaan_data`).
    /// Even when `None`, `<documents_dir>/bayaan_data` is excluded by default so extracted APK
    /// read-only assets contribute `0` bytes to `other_bytes` (`IR-AND-002`).
    pub bundled_assets_dir: Option<&'a Path>,
}

/// Categorized on-disk storage usage breakdown computed in pure Rust (`IR-AND-002`, FFI parity).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiskStorageBreakdown {
    pub total_bytes: u64,
    pub qcf_fonts_bytes: u64,
    pub qcf_fonts_count: u32,
    pub tilawa_models_bytes: u64,
    pub surah_audio_bytes: u64,
    pub surah_audio_count: u32,
    pub uploads_bytes: u64,
    pub uploads_count: u32,
    pub databases_bytes: u64,
    pub caches_bytes: u64,
    pub other_bytes: u64,
}

/// Outcome returned by [`clear_cache_directory_resilient`].
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ClearCacheReport {
    pub reclaimed_bytes: u64,
    pub deleted_entries: usize,
    pub errors: Vec<String>,
}

/// Device and app storage accounting inputs (`storageService.ts` / `useStorageBreakdown.ts`).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct StorageUsageBreakdown {
    pub downloads_bytes: u64,
    pub uploads_bytes: u64,
    pub cache_bytes: u64,
    pub device_total_bytes: u64,
    pub device_free_bytes: u64,
    pub other_apps_bytes: u64,
}

impl StorageUsageBreakdown {
    /// Builds a [`StorageUsageBreakdown`] from device capacity/free bytes and app category totals,
    /// computing `other_apps_bytes = max(0, (device_total - device_free) - downloads - uploads - cache)`
    /// verbatim from `hooks/useStorageBreakdown.ts`.
    pub const fn from_device_and_app_totals(
        device_total_bytes: u64,
        device_free_bytes: u64,
        downloads_bytes: u64,
        uploads_bytes: u64,
        cache_bytes: u64,
    ) -> Self {
        let device_used = device_total_bytes.saturating_sub(device_free_bytes);
        let app_used = downloads_bytes
            .saturating_add(uploads_bytes)
            .saturating_add(cache_bytes);
        let other_apps_bytes = device_used.saturating_sub(app_used);
        Self {
            downloads_bytes,
            uploads_bytes,
            cache_bytes,
            device_total_bytes,
            device_free_bytes,
            other_apps_bytes,
        }
    }
}

/// Normalized percentages for the 5-segment stacked storage bar (`storage.tsx:153-196`).
#[derive(Debug, Clone, Copy, Default, PartialEq, Serialize, Deserialize)]
pub struct StorageBarSegments {
    pub other_apps_pct: f64,
    pub downloads_pct: f64,
    pub uploads_pct: f64,
    pub cache_pct: f64,
    pub free_pct: f64,
}

/// Sums total bytes occupied by downloaded surahs (`storageService.ts::getDownloadsStorage`),
/// falling back to `stat()` on disk whenever a legacy row recorded `file_size_bytes == 0`.
pub fn compute_downloads_storage_bytes(downloads: &[DownloadedSurah], documents_dir: &Path) -> u64 {
    downloads.iter().fold(0u64, |acc, rec| {
        let resolved = resolve_documents_relative_path(documents_dir, &rec.local_path);
        acc.saturating_add(effective_download_file_bytes(rec, &resolved))
    })
}

/// Computes recursive directory size in bytes for `caches_dir`, strictly excluding all 6
/// [`PROTECTED_CACHE_ENTRIES`] (`storageService.ts::getCacheStorage`, `IR-AND-002`).
pub fn compute_cache_storage_bytes(caches_dir: &Path) -> u64 {
    compute_cache_storage_bytes_excluding(caches_dir, &[])
}

fn compute_cache_storage_bytes_excluding(caches_dir: &Path, excluded_dirs: &[ExcludedDir]) -> u64 {
    let Ok(entries) = std::fs::read_dir(caches_dir) else {
        return 0;
    };
    let mut total = 0u64;
    for entry in entries.flatten() {
        let path = entry.path();
        let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
            continue;
        };
        if is_protected_cache_entry(name)
            || name == ANDROID_BUNDLED_ASSETS_SUBDIR
            || is_path_in_excluded_dirs(&path, excluded_dirs)
        {
            continue;
        }
        let (bytes, _) = dir_or_file_size_excluding(&path, excluded_dirs);
        total = total.saturating_add(bytes);
    }
    total
}

/// Canonical Documents subdirectory holding downloaded Tilawa/recitation ONNX models and
/// reference bundles (`Documents/recitation/`).
pub const TILAWA_MODELS_SUBDIR: &str = "recitation";

/// Legacy Documents subdirectory previously checked by early iOS builds
/// (`Documents/tilawa-models/`), accounted alongside [`TILAWA_MODELS_SUBDIR`] so stale
/// model files are never misclassified as `other_bytes`.
pub const LEGACY_TILAWA_MODELS_SUBDIR: &str = "tilawa-models";

/// Computes categorized on-disk storage usage across `documents_dir`, optional `sqlite_dir`,
/// and optional `caches_dir` (`IR-AND-002`).
///
/// Guarantees:
/// - `<documents_dir>/bayaan_data/` is ALWAYS skipped by default, AND any explicit
///   `paths.bundled_assets_dir` is skipped (whether top-level or nested), contributing `0` bytes
///   to `other_bytes` and `total_bytes`.
/// - `caches_bytes` excludes all 6 [`PROTECTED_CACHE_ENTRIES`] so cleared cache reads `0` bytes.
pub fn compute_storage_breakdown(paths: &StorageBreakdownPaths<'_>) -> DiskStorageBreakdown {
    let mut out = DiskStorageBreakdown::default();
    let docs = paths.documents_dir;
    let excluded_dirs = build_excluded_asset_dirs(docs, paths.bundled_assets_dir);

    if docs.is_dir() && !is_path_in_excluded_dirs(docs, &excluded_dirs) {
        // 1. QCF fonts (`Documents/qcf-fonts/`)
        let (qcf_bytes, qcf_count) =
            dir_size_and_count_excluding(&docs.join(QCF_V4_LOCAL_SUBDIR), &excluded_dirs);
        out.qcf_fonts_bytes = qcf_bytes;
        out.qcf_fonts_count = qcf_count;

        // 2. Tilawa models & references (`Documents/recitation/`, plus legacy `Documents/tilawa-models/`)
        let (recitation_models_bytes, _) =
            dir_size_and_count_excluding(&docs.join(TILAWA_MODELS_SUBDIR), &excluded_dirs);
        let (legacy_models_bytes, _) =
            dir_size_and_count_excluding(&docs.join(LEGACY_TILAWA_MODELS_SUBDIR), &excluded_dirs);
        out.tilawa_models_bytes = recitation_models_bytes.saturating_add(legacy_models_bytes);

        // 3. User uploads (`Documents/user-recitations/`, plus legacy `Documents/uploads/` if present)
        let (recitations_bytes, recitations_count) =
            dir_size_and_count_excluding(&docs.join("user-recitations"), &excluded_dirs);
        let (legacy_uploads_bytes, legacy_uploads_count) =
            dir_size_and_count_excluding(&docs.join("uploads"), &excluded_dirs);
        out.uploads_bytes = recitations_bytes.saturating_add(legacy_uploads_bytes);
        out.uploads_count = recitations_count.saturating_add(legacy_uploads_count);

        // 4. Documents root: Surah MP3s, SQLite dir, and other user files (never `bayaan_data/` or `bundled_assets_dir`).
        if let Ok(entries) = std::fs::read_dir(docs) {
            for entry in entries.flatten() {
                let path = entry.path();
                let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
                    continue;
                };
                if matches!(
                    name,
                    "qcf-fonts"
                        | TILAWA_MODELS_SUBDIR
                        | LEGACY_TILAWA_MODELS_SUBDIR
                        | "user-recitations"
                        | "uploads"
                        | ANDROID_BUNDLED_ASSETS_SUBDIR
                ) || is_path_in_excluded_dirs(&path, &excluded_dirs)
                {
                    continue;
                }
                if name.eq_ignore_ascii_case("sqlite") && path.is_dir() {
                    if paths.sqlite_dir.is_none() {
                        let (db_bytes, _) = dir_size_and_count_excluding(&path, &excluded_dirs);
                        out.databases_bytes = out.databases_bytes.saturating_add(db_bytes);
                    }
                    continue;
                }
                if path.is_file() {
                    let size = std::fs::metadata(&path).map_or(0, |m| m.len());
                    let lower = name.to_ascii_lowercase();
                    if lower.ends_with(".mp3") || lower.ends_with(".m4a") {
                        out.surah_audio_bytes = out.surah_audio_bytes.saturating_add(size);
                        out.surah_audio_count = out.surah_audio_count.saturating_add(1);
                    } else if lower.ends_with(".db")
                        || lower.ends_with(".db-wal")
                        || lower.ends_with(".db-shm")
                    {
                        out.databases_bytes = out.databases_bytes.saturating_add(size);
                    } else {
                        out.other_bytes = out.other_bytes.saturating_add(size);
                    }
                } else if path.is_dir() {
                    let (sub_bytes, _) = dir_size_and_count_excluding(&path, &excluded_dirs);
                    out.other_bytes = out.other_bytes.saturating_add(sub_bytes);
                }
            }
        }
    }

    if let Some(sqlite_dir) = paths.sqlite_dir {
        let (db_bytes, _) = dir_size_and_count_excluding(sqlite_dir, &excluded_dirs);
        out.databases_bytes = out.databases_bytes.saturating_add(db_bytes);
    }

    if let Some(caches_dir) = paths.caches_dir {
        out.caches_bytes = compute_cache_storage_bytes_excluding(caches_dir, &excluded_dirs);
    }

    out.total_bytes = out
        .qcf_fonts_bytes
        .saturating_add(out.tilawa_models_bytes)
        .saturating_add(out.surah_audio_bytes)
        .saturating_add(out.uploads_bytes)
        .saturating_add(out.databases_bytes)
        .saturating_add(out.caches_bytes)
        .saturating_add(out.other_bytes);
    out
}

fn dir_or_file_size_excluding(path: &Path, excluded_dirs: &[ExcludedDir]) -> (u64, u32) {
    if is_path_in_excluded_dirs(path, excluded_dirs) {
        return (0, 0);
    }
    let Ok(meta) = std::fs::symlink_metadata(path) else {
        return (0, 0);
    };
    if meta.is_file() {
        return (meta.len(), 1);
    }
    if meta.is_dir() {
        return dir_size_and_count_excluding(path, excluded_dirs);
    }
    (0, 0)
}

fn dir_size_and_count_excluding(dir: &Path, excluded_dirs: &[ExcludedDir]) -> (u64, u32) {
    if !dir.is_dir() || is_path_in_excluded_dirs(dir, excluded_dirs) {
        return (0, 0);
    }
    let mut total_bytes = 0u64;
    let mut file_count = 0u32;
    let mut stack = vec![dir.to_path_buf()];
    while let Some(curr) = stack.pop() {
        let Ok(entries) = std::fs::read_dir(&curr) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            if is_path_in_excluded_dirs(&path, excluded_dirs) {
                continue;
            }
            let Ok(meta) = std::fs::symlink_metadata(&path) else {
                continue;
            };
            if meta.is_dir() {
                stack.push(path);
            } else if meta.is_file() {
                total_bytes = total_bytes.saturating_add(meta.len());
                file_count = file_count.saturating_add(1);
            }
        }
    }
    (total_bytes, file_count)
}

fn entry_size_recursive(path: &Path) -> u64 {
    dir_or_file_size_excluding(path, &[]).0
}

/// Lists top-level cache entries eligible for deletion under "Clear Cache" while strictly
/// preserving all 6 [`PROTECTED_CACHE_ENTRIES`] (`com.apple.nsurlsessiond`, `io.sentry`,
/// `sentry`, `bayaan-car`, `code_cache`, `androidx.work`).
pub fn plan_clear_cache_directory(caches_dir: &Path) -> Vec<String> {
    plan_clear_cache_directory_with_exclusions(caches_dir, None)
}

/// Lists top-level cache entries eligible for deletion while preserving all 6
/// [`PROTECTED_CACHE_ENTRIES`], `"bayaan_data"`, and any explicit `bundled_assets_dir` (`IR-AND-002`).
pub fn plan_clear_cache_directory_with_exclusions(
    caches_dir: &Path,
    bundled_assets_dir: Option<&Path>,
) -> Vec<String> {
    let Ok(entries) = std::fs::read_dir(caches_dir) else {
        return Vec::new();
    };
    let excluded_dirs = build_excluded_asset_dirs(caches_dir, bundled_assets_dir);
    let mut deletable = Vec::new();
    for entry in entries.flatten() {
        let path = entry.path();
        let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
            continue;
        };
        if !is_protected_cache_entry(name)
            && name != ANDROID_BUNDLED_ASSETS_SUBDIR
            && !is_path_in_excluded_dirs(&path, &excluded_dirs)
        {
            deletable.push(path_to_string(&path));
        }
    }
    deletable.sort();
    deletable
}

/// Clears all non-protected entries inside `caches_dir`, returning total reclaimed bytes
/// (`storageService.ts::clearCacheDirectory`).
pub fn clear_cache_directory_safe(caches_dir: &Path) -> BayaanResult<u64> {
    let targets = plan_clear_cache_directory(caches_dir);
    let mut reclaimed = 0u64;
    for target in targets {
        let path = Path::new(&target);
        let bytes = entry_size_recursive(path);
        let remove_res = if path.is_dir() {
            std::fs::remove_dir_all(path)
        } else {
            std::fs::remove_file(path)
        };
        if let Err(err) = remove_res
            && err.kind() != std::io::ErrorKind::NotFound
        {
            return Err(BayaanError::IoError {
                message: format!("failed to clear cache entry '{target}': {err}"),
            });
        }
        reclaimed = reclaimed.saturating_add(bytes);
    }
    Ok(reclaimed)
}

/// Clears all non-protected entries inside `caches_dir` with per-entry error resilience
/// (`storageService.ts:107-123`), continuing through remaining entries if any single deletion fails.
pub fn clear_cache_directory_resilient(
    caches_dir: &Path,
    bundled_assets_dir: Option<&Path>,
) -> ClearCacheReport {
    let targets = plan_clear_cache_directory_with_exclusions(caches_dir, bundled_assets_dir);
    let mut report = ClearCacheReport::default();
    for target in targets {
        let path = Path::new(&target);
        let bytes = entry_size_recursive(path);
        let remove_res = if path.is_dir() {
            std::fs::remove_dir_all(path)
        } else {
            std::fs::remove_file(path)
        };
        match remove_res {
            Ok(()) => {
                report.deleted_entries += 1;
                report.reclaimed_bytes = report.reclaimed_bytes.saturating_add(bytes);
            }
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => {}
            Err(err) => {
                report
                    .errors
                    .push(format!("failed to clear cache entry '{target}': {err}"));
            }
        }
    }
    report
}

/// Formats a byte count using base-1024 units (`bytes`, `kb`, `mb`, `gb`) rounded to at most
/// 2 fractional digits with trailing zeros trimmed and `'.'` replaced by `decimal_separator`
/// (`storageService.ts:147-157`).
pub fn format_storage_bytes(bytes: u64, decimal_separator: &str) -> FormattedStorageBytes {
    if bytes == 0 {
        return FormattedStorageBytes {
            value: "0".to_owned(),
            unit: StorageByteUnit::Bytes,
            unit_i18n_key: StorageByteUnit::Bytes.i18n_key(),
        };
    }

    const UNITS: [StorageByteUnit; 4] = [
        StorageByteUnit::Bytes,
        StorageByteUnit::Kb,
        StorageByteUnit::Mb,
        StorageByteUnit::Gb,
    ];
    let mut unit_idx = 0usize;
    let mut scaled = bytes as f64;
    while scaled >= 1024.0 && unit_idx + 1 < UNITS.len() {
        scaled /= 1024.0;
        unit_idx += 1;
    }

    let rounded = (scaled * 100.0).round() / 100.0;
    let formatted_raw = format!("{rounded:.2}");
    let trimmed = formatted_raw
        .trim_end_matches('0')
        .trim_end_matches('.')
        .to_owned();
    let sep = if decimal_separator.is_empty() {
        "."
    } else {
        decimal_separator
    };
    let value = trimmed.replace('.', sep);
    let unit = UNITS[unit_idx];
    FormattedStorageBytes {
        value,
        unit,
        unit_i18n_key: unit.i18n_key(),
    }
}

/// Builds the 5-segment [`StorageUsageBreakdown`] directly from an on-disk
/// [`DiskStorageBreakdown`] and device capacity/free bytes (`hooks/useStorageBreakdown.ts` &
/// `storage.tsx`).
///
/// `downloads_bytes` strictly tracks downloaded surah audio (`disk.surah_audio_bytes`) —
/// NEVER QCF page fonts (`disk.qcf_fonts_bytes`) — matching what "Remove all downloads" deletes.
pub const fn build_storage_usage_breakdown(
    disk: &DiskStorageBreakdown,
    device_total_bytes: u64,
    device_free_bytes: u64,
) -> StorageUsageBreakdown {
    StorageUsageBreakdown::from_device_and_app_totals(
        device_total_bytes,
        device_free_bytes,
        disk.surah_audio_bytes,
        disk.uploads_bytes,
        disk.caches_bytes,
    )
}

/// Computes the 5-segment stacked storage bar percentages using the exact `storage.tsx:153-196`
/// algorithm: any non-zero app segment (`downloads`, `uploads`, `cache`) below `2%` is clamped up
/// to `2%`, borrowing space from `other_apps_pct`, and the 5 segments are normalized if `> 100%`.
pub fn compute_storage_bar_segments(breakdown: &StorageUsageBreakdown) -> StorageBarSegments {
    let total_raw = breakdown.device_total_bytes.max(1) as f64;
    let mut other_apps_pct = (breakdown.other_apps_bytes as f64 / total_raw) * 100.0;
    let mut downloads_pct = (breakdown.downloads_bytes as f64 / total_raw) * 100.0;
    let mut uploads_pct = (breakdown.uploads_bytes as f64 / total_raw) * 100.0;
    let mut cache_pct = (breakdown.cache_bytes as f64 / total_raw) * 100.0;
    let mut free_pct = (breakdown.device_free_bytes as f64 / total_raw) * 100.0;

    let recompute_other = |dl: f64, up: f64, ca: f64, fr: f64| (100.0 - dl - up - ca - fr).max(0.0);

    if downloads_pct > 0.0 && downloads_pct < STORAGE_MIN_VISIBLE_SEGMENT_PCT {
        downloads_pct = STORAGE_MIN_VISIBLE_SEGMENT_PCT;
        other_apps_pct = recompute_other(downloads_pct, uploads_pct, cache_pct, free_pct);
    }
    if uploads_pct > 0.0 && uploads_pct < STORAGE_MIN_VISIBLE_SEGMENT_PCT {
        uploads_pct = STORAGE_MIN_VISIBLE_SEGMENT_PCT;
        other_apps_pct = recompute_other(downloads_pct, uploads_pct, cache_pct, free_pct);
    }
    if cache_pct > 0.0 && cache_pct < STORAGE_MIN_VISIBLE_SEGMENT_PCT {
        cache_pct = STORAGE_MIN_VISIBLE_SEGMENT_PCT;
        other_apps_pct = recompute_other(downloads_pct, uploads_pct, cache_pct, free_pct);
    }

    let total_pct = other_apps_pct + downloads_pct + uploads_pct + cache_pct + free_pct;
    if total_pct > 100.0 {
        let scale = 100.0 / total_pct;
        other_apps_pct *= scale;
        downloads_pct *= scale;
        uploads_pct *= scale;
        cache_pct *= scale;
        free_pct *= scale;
    }

    StorageBarSegments {
        other_apps_pct,
        downloads_pct,
        uploads_pct,
        cache_pct,
        free_pct,
    }
}
