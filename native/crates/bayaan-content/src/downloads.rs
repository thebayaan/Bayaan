//! Pure-Rust download coordinator, URL builders, `.part` atomic staging,
//! SHA-256 / CRC32 verification, exponential retry/backoff, and orphan sweep planner
//! (ADR-009 / FFI_SPEC §3.7).
//!
//! Zero platform HTTP/TLS dependencies (`no native-tls`, `no openssl-sys`, `no Apple-only crates`):
//! Rust owns 100% of URLs, R2 `?v=2` cache-busting, local paths, integrity hashes, state machine,
//! retry backoff, and orphan cleanup plans while thin native platform executors (`URLSession` / `OkHttp`)
//! perform strictly byte transport.

use std::path::Path;

use bayaan_models::{DownloadKind, DownloadPlan, DownloadSpec};

mod catalog_poll;
mod coordinator;
mod integrity;
mod library;
mod orphan_sweep;
mod paths;
mod plans;
mod storage;

#[cfg(test)]
#[path = "downloads/tests.rs"]
mod m7_downloads_tests;

pub use catalog_poll::*;
pub use coordinator::*;
pub use integrity::*;
pub use library::*;
pub use paths::*;
pub use plans::*;
pub use storage::*;

use paths::path_to_string;

// ── Authoritative Asset & Cache Constants (`origin/develop`) ────────────────

/// QCF V4 (1440/1441H) per-page Tajweed TTF CDN base (`services/mushaf/QCFFontLoader.ts`).
pub const QCF_V4_CDN_BASE: &str =
    "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf";

/// Local subdirectory inside `Documents/` holding QCF V4 fonts (`Documents/qcf-fonts/p{page}-v4.ttf`).
pub const QCF_V4_LOCAL_SUBDIR: &str = "qcf-fonts";

/// Legacy QCF V2 font filename regex swept during cleanup (`^QCF2\d{3}\.ttf(\.download)?$`).
pub const QCF_V4_LEGACY_CLEANUP_PATTERN: &str = r"^QCF2\d{3}\.ttf(\.download)?$";

/// Total QCF V4 pages in the standard 604-page Madani Mushaf.
pub const QCF_TOTAL_PAGES: u16 = 604;

/// Cache entries in `Library/Caches` (iOS) and `cacheDir` (Android) that MUST NEVER be deleted
/// by "Clear cache" or counted as clearable cache bytes (`IR-AND-002`,
/// `services/storageService.ts::IN_USE_CACHE_ENTRIES`).
///
/// Includes both iOS (`com.apple.nsurlsessiond`, `io.sentry`) and Android
/// (`sentry`, `bayaan-car`, `code_cache`, `androidx.work`) protected system/subsystem directories.
pub const PROTECTED_CACHE_ENTRIES: [&str; 6] = [
    "com.apple.nsurlsessiond",
    "io.sentry",
    "sentry",
    "bayaan-car",
    "code_cache",
    "androidx.work",
];

/// Default Android read-only extracted APK assets subdirectory inside `documents_dir`
/// (`<filesDir>/bayaan_data/`). Always excluded from user-clearable `other_bytes` and
/// never touched by cache or orphan sweeps (`IR-AND-002`).
pub const ANDROID_BUNDLED_ASSETS_SUBDIR: &str = "bayaan_data";

/// Subdirectory inside `caches_dir` (`<cacheDir>/downloads`) scanned for stale `.part`/`.download`
/// staging files during Android/portable orphan sweeps (`IR-AND-002`).
pub const CACHES_DOWNLOADS_SUBDIR: &str = "downloads";

/// Relative path under iOS `Library/Caches` containing orphaned background `URLSession` `.tmp` files.
pub const IOS_URLSESSION_DOWNLOADS_SUBDIR: &str = "com.apple.nsurlsessiond/Downloads";

/// Minimum cadence between `/v1/catalog/version` polls (15 minutes, `services/catalogVersionPoll.ts`).
pub const CATALOG_POLL_MIN_INTERVAL_MS: i64 = 15 * 60 * 1_000;

/// Minimum elapsed time between emitted progress updates (10 Hz = 100 ms, FFI_SPEC §3.7).
pub const PROGRESS_MIN_INTERVAL_MS: i64 = 100;

/// Minimum percentage delta (`2%` = `200` bps) that bypasses the 100 ms progress coalesce window.
pub const PROGRESS_MIN_DELTA_BPS: u64 = 200;

/// `on_failed` error code a host reports when a committed file could not be imported.
const IMPORT_FAILED_ERROR_CODE: &str = "import_failed";

/// Static pinned specification for an immutable versioned model/reference asset.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PinnedAssetSpec {
    pub id: &'static str,
    pub kind: DownloadKind,
    pub url: &'static str,
    pub relative_path: &'static str,
    pub expected_bytes: u64,
    pub expected_sha256: Option<&'static str>,
    pub allow_cellular: bool,
}

/// Tilawa `'v1'` ONNX streaming acoustic model (`services/recitation/v1/assets.ts`).
pub const TILAWA_V1_MODEL_SPEC: PinnedAssetSpec = PinnedAssetSpec {
    id: "tilawa-v1-model",
    kind: DownloadKind::TilawaModel,
    url: "https://github.com/yazinsai/tilawa/releases/download/models-v2/tilawa-v2-full-c16-l128-int8-1.onnx",
    relative_path: "recitation/v1/tilawa-v2-full-c16-l128-int8-1.onnx",
    expected_bytes: 67_805_289,
    expected_sha256: Some("755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a"),
    allow_cellular: false,
};

/// Tilawa `'v1'` reference alignment corpus (`services/recitation/v1/assets.ts`).
pub const TILAWA_V1_REFERENCE_SPEC: PinnedAssetSpec = PinnedAssetSpec {
    id: "tilawa-v1-reference",
    kind: DownloadKind::TilawaReference,
    url: "https://raw.githubusercontent.com/yazinsai/tilawa/v2.1.0/packages/tilawa-core/assets/ref-v3.json",
    relative_path: "recitation/v1/ref-v3.json",
    expected_bytes: 8_517_218,
    expected_sha256: Some("e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37"),
    allow_cellular: true,
};

/// `secondLook` offline judge model (`services/recitation/recitationAssets.ts`).
pub const TILAWA_SECOND_LOOK_SPEC: PinnedAssetSpec = PinnedAssetSpec {
    id: "tilawa-second-look",
    kind: DownloadKind::TilawaSecondLookModel,
    url: "https://huggingface.co/Abdou/quran-asr-small/resolve/004f898639f3127a74eac1b898a2cb3ef0b5268d/model.int8.onnx",
    relative_path: "recitation/quran-asr-small.int8.onnx",
    expected_bytes: 36_081_762,
    expected_sha256: Some("88f9df290d57b8890275d79187b77515aeeb12626a42bc76cbd0f8bfcaff00f0"),
    allow_cellular: false,
};

/// Legacy `'v0'` Zipformer ONNX model compatibility spec (`services/recitation/recitationAssets.ts`).
///
/// Licensed under NPL-1.2 (`licenses/NPL-1.2.txt`).
pub const TILAWA_V0_MODEL_SPEC: PinnedAssetSpec = PinnedAssetSpec {
    id: "tilawa-v0-model",
    kind: DownloadKind::TilawaModel,
    url: "https://github.com/yazinsai/tilawa/releases/download/zipformer-a0w-ep1-a0.5/zipformer_a0w_ep1_a05.int8.onnx",
    relative_path: "recitation/zipformer_a0w_ep1_a05.int8.onnx",
    expected_bytes: 69_246_033,
    expected_sha256: None,
    allow_cellular: false,
};

/// Legacy `'v0'` Zipformer reference compatibility spec (`services/recitation/recitationAssets.ts`).
///
/// Licensed under NPL-1.2 (`licenses/NPL-1.2.txt`).
pub const TILAWA_V0_REFERENCE_SPEC: PinnedAssetSpec = PinnedAssetSpec {
    id: "tilawa-v0-reference",
    kind: DownloadKind::TilawaReference,
    url: "https://github.com/yazinsai/tilawa/releases/download/v0.3.0/zipformer_quran.json",
    relative_path: "recitation/zipformer_quran.json",
    expected_bytes: 5_453_439,
    expected_sha256: None,
    allow_cellular: true,
};

/// Bundled `secondLook/alternatives.json` byte length (`develop-ref/services/recitation/secondLook/alternatives.json`).
pub const SECOND_LOOK_ALTERNATIVES_BYTES: u64 = 1_364_715;
/// Bundled `secondLook/alternatives.json` SHA-256 digest.
pub const SECOND_LOOK_ALTERNATIVES_SHA256: &str =
    "4e2f0c1eca713ee68db0a2acb7fbb59061e0a7ac951a58d90a84978c52051efa";

/// Builds a [`DownloadSpec`] for a pinned Tilawa asset (model, reference corpus, or secondLook).
pub fn plan_tilawa_asset_download(documents_dir: &Path, asset: &PinnedAssetSpec) -> DownloadSpec {
    let final_path = documents_dir.join(asset.relative_path);
    let part_path = part_staging_path(&final_path);
    DownloadSpec {
        task_id: asset.id.to_owned(),
        kind: asset.kind,
        url: asset.url.to_owned(),
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path: asset.relative_path.to_owned(),
        expected_bytes: Some(asset.expected_bytes),
        expected_sha256: asset.expected_sha256.map(str::to_owned),
        allow_cellular: asset.allow_cellular,
        metadata_json: format!(r#"{{"assetId":"{}"}}"#, asset.id),
    }
}

/// Builds the canonical Tilawa `'v1'` download plan (ONNX model + `ref-v3.json`,
/// plus optional `secondLook` judge model) with exact pinned byte sizes and SHA-256 hashes.
pub fn plan_tilawa_v1_bundle(documents_dir: &Path, include_second_look: bool) -> DownloadPlan {
    let mut specs = vec![
        plan_tilawa_asset_download(documents_dir, &TILAWA_V1_MODEL_SPEC),
        plan_tilawa_asset_download(documents_dir, &TILAWA_V1_REFERENCE_SPEC),
    ];
    let mut total_bytes =
        TILAWA_V1_MODEL_SPEC.expected_bytes + TILAWA_V1_REFERENCE_SPEC.expected_bytes;
    if include_second_look {
        specs.push(plan_tilawa_asset_download(
            documents_dir,
            &TILAWA_SECOND_LOOK_SPEC,
        ));
        total_bytes += TILAWA_SECOND_LOOK_SPEC.expected_bytes;
    }
    DownloadPlan {
        plan_id: if include_second_look {
            "plan:tilawa:v1+second-look".to_owned()
        } else {
            "plan:tilawa:v1".to_owned()
        },
        kind: DownloadKind::TilawaModel,
        specs,
        total_expected_bytes: Some(total_bytes),
        legacy_cleanup_patterns: Vec::new(),
    }
}
