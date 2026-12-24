//! Pure-Rust download coordinator, URL builders, `.part` atomic staging,
//! SHA-256 / CRC32 verification, exponential retry/backoff, and orphan sweep planner
//! (ADR-009 / FFI_SPEC §3.7).
//!
//! Zero platform HTTP/TLS dependencies (`no native-tls`, `no openssl-sys`, `no Apple-only crates`):
//! Rust owns 100% of URLs, R2 `?v=2` cache-busting, local paths, integrity hashes, state machine,
//! retry backoff, and orphan cleanup plans while thin native platform executors (`URLSession` / `OkHttp`)
//! perform strictly byte transport.

use std::collections::{HashMap, HashSet};
use std::fs::File;
use std::io::Read;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use bayaan_db::DownloadedSurah;
use bayaan_models::{
    BayaanError, BayaanResult, DownloadCommitAction, DownloadKind, DownloadPlan,
    DownloadRetryDecision, DownloadSpec, DownloadState, DownloadStatus, OrphanSweepPlan, VerseKey,
};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::reciters::{
    build_surah_audio_url, canonical_reciter_id, offline_surah_filename, timestamps_cdn_url,
};
use crate::tafseer::quran_com_chapter_tafseer_url;
use crate::translations::alquran_cloud_download_url;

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

// ── Filename Matchers & Path Helpers ────────────────────────────────────────

/// Exact pure-Rust matcher for legacy QCF V2 filenames: `^QCF2\d{3}\.ttf(\.download)?$`.
pub fn is_legacy_qcf_font_filename(name: &str) -> bool {
    let Some(after_prefix) = name.strip_prefix("QCF2") else {
        return false;
    };
    let bytes = after_prefix.as_bytes();
    if bytes.len() < 7 {
        return false;
    }
    if !bytes[0].is_ascii_digit() || !bytes[1].is_ascii_digit() || !bytes[2].is_ascii_digit() {
        return false;
    }
    let suffix = &after_prefix[3..];
    suffix == ".ttf" || suffix == ".ttf.download"
}

/// Exact matcher for orphaned iOS background `URLSession` temp files: `^CFNetworkDownload_.*\.tmp$`.
pub fn is_cfnetwork_orphan_filename(name: &str) -> bool {
    name.starts_with("CFNetworkDownload_") && name.ends_with(".tmp")
}

/// True when `entry_name` is a protected cache entry that "Clear cache" MUST leave untouched.
pub fn is_protected_cache_entry(entry_name: &str) -> bool {
    PROTECTED_CACHE_ENTRIES.contains(&entry_name)
}

/// Builds the CDN URL for QCF V4 Tajweed page `page` (`1..=604`).
///
/// Note: CDN serves `p{page}.ttf` while Bayaan stores `Documents/qcf-fonts/p{page}-v4.ttf` locally.
pub fn qcf_v4_cdn_url(page: u16) -> BayaanResult<String> {
    validate_qcf_page(page)?;
    Ok(format!("{QCF_V4_CDN_BASE}/p{page}.ttf"))
}

/// Builds the container-UUID-safe relative path for QCF V4 page `page` (`qcf-fonts/p{page}-v4.ttf`).
pub fn qcf_v4_relative_path(page: u16) -> BayaanResult<String> {
    validate_qcf_page(page)?;
    Ok(format!("{QCF_V4_LOCAL_SUBDIR}/p{page}-v4.ttf"))
}

/// Computes the `.part` atomic staging path adjacent to `final_path`.
pub fn part_staging_path(final_path: &Path) -> PathBuf {
    let mut os = final_path.as_os_str().to_os_string();
    os.push(".part");
    PathBuf::from(os)
}

/// Resolves a stored relative path (or legacy iOS container-UUID absolute/file:// path)
/// inside the current `documents_dir` (mirrors `downloadService.ts::resolveFilePath`).
pub fn resolve_documents_relative_path(documents_dir: &Path, stored_path: &str) -> PathBuf {
    let trimmed = stored_path.trim();
    if trimmed.starts_with("file://") || trimmed.starts_with('/') {
        let filename = trimmed
            .rsplit('/')
            .find(|seg| !seg.is_empty())
            .unwrap_or(trimmed);
        return documents_dir.join(filename);
    }
    let clean = trimmed.trim_start_matches('/');
    documents_dir.join(clean)
}

fn validate_qcf_page(page: u16) -> BayaanResult<()> {
    if page == 0 || page > QCF_TOTAL_PAGES {
        return Err(BayaanError::InvalidPage {
            page,
            max_page: QCF_TOTAL_PAGES,
        });
    }
    Ok(())
}

fn sanitize_path_token(raw: &str) -> BayaanResult<String> {
    let clean: String = raw
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_' || *c == '.')
        .collect();
    if clean.is_empty() || clean == "." || clean == ".." || clean.contains("..") {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid download identifier '{raw}'"),
        });
    }
    Ok(clean)
}

fn path_to_string(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

// ── Download Plan & Spec Builders ───────────────────────────────────────────

/// Builds a QCF V4 font download plan for one Mushaf page (`1..=604`).
///
/// Fetches `https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p{page}.ttf`
/// and stages atomically to `{documents_dir}/qcf-fonts/p{page}-v4.ttf.part` ->
/// `{documents_dir}/qcf-fonts/p{page}-v4.ttf`.
pub fn plan_qcf_font_download(documents_dir: &Path, page: u16) -> BayaanResult<DownloadPlan> {
    let spec = build_qcf_font_spec(documents_dir, page)?;
    Ok(DownloadPlan {
        plan_id: format!("plan:qcf-v4:p{page}"),
        kind: DownloadKind::QcfFont,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: vec![QCF_V4_LEGACY_CLEANUP_PATTERN.to_owned()],
    })
}

/// Builds a deduplicated batch download plan for multiple QCF V4 font pages.
pub fn plan_qcf_font_batch(documents_dir: &Path, pages: &[u16]) -> BayaanResult<DownloadPlan> {
    if pages.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "pages list must be non-empty".to_owned(),
        });
    }
    let mut seen = HashSet::new();
    let mut specs = Vec::with_capacity(pages.len());
    for &page in pages {
        if seen.insert(page) {
            specs.push(build_qcf_font_spec(documents_dir, page)?);
        }
    }
    Ok(DownloadPlan {
        plan_id: format!("plan:qcf-v4:batch:{}", specs.len()),
        kind: DownloadKind::QcfFont,
        specs,
        total_expected_bytes: None,
        legacy_cleanup_patterns: vec![QCF_V4_LEGACY_CLEANUP_PATTERN.to_owned()],
    })
}

fn build_qcf_font_spec(documents_dir: &Path, page: u16) -> BayaanResult<DownloadSpec> {
    let url = qcf_v4_cdn_url(page)?;
    let relative_path = qcf_v4_relative_path(page)?;
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    Ok(DownloadSpec {
        task_id: format!("qcf-v4:p{page}"),
        kind: DownloadKind::QcfFont,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: format!(r#"{{"page":{page},"version":"v4"}}"#),
    })
}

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

/// Builds an offline surah MP3 download plan:
/// - Remote URL built with [`build_surah_audio_url`] (including all Cloudflare R2 `?v=2` overrides)
/// - Local final path `Documents/{padded3}_{reciterId}[_{rewayatId}].mp3` (`downloadService.ts`)
/// - Atomic `.part` staging path adjacent to final path
pub fn plan_surah_download(
    documents_dir: &Path,
    server_url: &str,
    reciter_id: &str,
    rewayat_id: Option<&str>,
    surah: u16,
) -> BayaanResult<DownloadPlan> {
    let spec = build_surah_spec(documents_dir, server_url, reciter_id, rewayat_id, surah)?;
    Ok(DownloadPlan {
        plan_id: format!("plan:{}", spec.task_id),
        kind: DownloadKind::SurahAudio,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

/// Builds a bulk download plan for multiple surahs of a `(reciter_id, rewayat_id)` stream.
pub fn plan_bulk_surah_downloads(
    documents_dir: &Path,
    server_url: &str,
    reciter_id: &str,
    rewayat_id: Option<&str>,
    surahs: &[u16],
) -> BayaanResult<DownloadPlan> {
    if surahs.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "surahs list must be non-empty".to_owned(),
        });
    }
    let mut seen = HashSet::new();
    let mut specs = Vec::with_capacity(surahs.len());
    for &surah in surahs {
        if seen.insert(surah) {
            specs.push(build_surah_spec(
                documents_dir,
                server_url,
                reciter_id,
                rewayat_id,
                surah,
            )?);
        }
    }
    let rw_tag = rewayat_id.unwrap_or("default");
    Ok(DownloadPlan {
        plan_id: format!("plan:surah-bulk:{reciter_id}:{rw_tag}:{}", specs.len()),
        kind: DownloadKind::SurahAudio,
        specs,
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

fn build_surah_spec(
    documents_dir: &Path,
    server_url: &str,
    reciter_id: &str,
    rewayat_id: Option<&str>,
    surah: u16,
) -> BayaanResult<DownloadSpec> {
    if server_url.trim().is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "server_url must be non-empty".to_owned(),
        });
    }
    if reciter_id.trim().is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "reciter_id must be non-empty".to_owned(),
        });
    }
    let filename = offline_surah_filename(reciter_id, surah, rewayat_id)?;
    let url = build_surah_audio_url(server_url, rewayat_id.unwrap_or(""), surah);
    let final_path = documents_dir.join(&filename);
    let part_path = part_staging_path(&final_path);
    let rw_id = rewayat_id.unwrap_or("");
    let task_id = if rw_id.is_empty() {
        format!("surah:{reciter_id}:{surah:03}")
    } else {
        format!("surah:{reciter_id}:{rw_id}:{surah:03}")
    };
    let metadata_json = serde_json::json!({
        "reciter_id": reciter_id,
        "rewayat_id": rewayat_id,
        "surah": surah,
    })
    .to_string();

    Ok(DownloadSpec {
        task_id,
        kind: DownloadKind::SurahAudio,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path: filename,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json,
    })
}

/// Builds a full-Quran AlQuran.cloud translation JSON download plan.
pub fn plan_translation_download(
    documents_dir: &Path,
    edition_id: &str,
) -> BayaanResult<DownloadPlan> {
    let safe_id = sanitize_path_token(edition_id)?;
    let url = alquran_cloud_download_url(edition_id);
    let relative_path = format!("downloads/translations/{safe_id}.json");
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    let spec = DownloadSpec {
        task_id: format!("translation:{safe_id}"),
        kind: DownloadKind::Translation,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: serde_json::json!({ "edition_id": edition_id }).to_string(),
    };
    Ok(DownloadPlan {
        plan_id: format!("plan:translation:{safe_id}"),
        kind: DownloadKind::Translation,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

/// Page size requested for a tafseer chapter. The longest surah has 286 ayahs, so every chapter
/// arrives whole in one response; the API default is 10 records per page.
const TAFSEER_CHAPTER_PER_PAGE: u16 = 300;

/// Builds a single-chapter Quran.com v4 tafseer JSON download plan.
///
/// The one spec asks for the whole chapter, because a host may import its body as the complete
/// surah. `page=1` stays in the URL exactly once: iOS rewrites it to follow `next_page`.
pub fn plan_tafseer_chapter_download(
    documents_dir: &Path,
    edition_id: &str,
    surah: u16,
) -> BayaanResult<DownloadPlan> {
    let safe_id = sanitize_path_token(edition_id)?;
    let mut url = quran_com_chapter_tafseer_url(edition_id, surah, 1)?;
    if !url.contains("per_page=") {
        url.push_str(&format!("&per_page={TAFSEER_CHAPTER_PER_PAGE}"));
    }
    let relative_path = format!("downloads/tafseer/{safe_id}/{surah:03}.json");
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    let spec = DownloadSpec {
        task_id: format!("tafseer:{safe_id}:{surah:03}"),
        kind: DownloadKind::TafseerChapter,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: serde_json::json!({ "edition_id": edition_id, "surah": surah }).to_string(),
    };
    Ok(DownloadPlan {
        plan_id: format!("plan:tafseer:{safe_id}:{surah:03}"),
        kind: DownloadKind::TafseerChapter,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

/// Builds a Follow-Along timestamps CDN JSON download plan (`?v=2`).
pub fn plan_timestamps_download(
    documents_dir: &Path,
    rewayat_id: &str,
    surah: u16,
) -> BayaanResult<DownloadPlan> {
    let _ = VerseKey::max_ayah_for_surah(surah)?;
    let safe_rw = sanitize_path_token(rewayat_id)?;
    let url = timestamps_cdn_url(rewayat_id, surah, None)?;
    let relative_path = format!("downloads/timestamps/{safe_rw}/{surah:03}.json");
    let final_path = documents_dir.join(&relative_path);
    let part_path = part_staging_path(&final_path);
    let spec = DownloadSpec {
        task_id: format!("timestamps:{safe_rw}:{surah:03}"),
        kind: DownloadKind::Timestamps,
        url,
        part_path: path_to_string(&part_path),
        final_path: path_to_string(&final_path),
        relative_path,
        expected_bytes: None,
        expected_sha256: None,
        allow_cellular: true,
        metadata_json: serde_json::json!({ "rewayat_id": rewayat_id, "surah": surah }).to_string(),
    };
    Ok(DownloadPlan {
        plan_id: format!("plan:timestamps:{safe_rw}:{surah:03}"),
        kind: DownloadKind::Timestamps,
        specs: vec![spec],
        total_expected_bytes: None,
        legacy_cleanup_patterns: Vec::new(),
    })
}

// ── Pure-Rust Integrity Verification & Atomic `.part` Promotion ─────────────

/// Computes lowercase hex SHA-256 of an in-memory byte slice using pure-Rust `sha2`.
pub fn sha256_hex_bytes(data: &[u8]) -> String {
    let digest = Sha256::digest(data);
    encode_lower_hex(&digest)
}

/// Streams a file through pure-Rust `sha2::Sha256` (64 KiB buffer) returning `(byte_count, hex_digest)`.
pub fn sha256_hex_file(path: &Path) -> BayaanResult<(u64, String)> {
    let mut file = File::open(path).map_err(|e| BayaanError::IoError {
        message: format!("failed to open '{}' for sha256: {e}", path.display()),
    })?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 64 * 1024];
    let mut total: u64 = 0;
    loop {
        let n = file.read(&mut buf).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}' for sha256: {e}", path.display()),
        })?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total = total.saturating_add(n as u64);
    }
    let digest = hasher.finalize();
    Ok((total, encode_lower_hex(&digest)))
}

/// Computes IEEE CRC32 checksum of a byte slice using pure-Rust `crc32fast`.
pub fn crc32_bytes(data: &[u8]) -> u32 {
    crc32fast::hash(data)
}

/// Streams a file through pure-Rust `crc32fast::Hasher` returning `(byte_count, crc32)`.
pub fn crc32_file(path: &Path) -> BayaanResult<(u64, u32)> {
    let mut file = File::open(path).map_err(|e| BayaanError::IoError {
        message: format!("failed to open '{}' for crc32: {e}", path.display()),
    })?;
    let mut hasher = crc32fast::Hasher::new();
    let mut buf = [0u8; 64 * 1024];
    let mut total: u64 = 0;
    loop {
        let n = file.read(&mut buf).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}' for crc32: {e}", path.display()),
        })?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
        total = total.saturating_add(n as u64);
    }
    Ok((total, hasher.finalize()))
}

/// Extracts expected uncompressed byte length from HTTP response headers (case-insensitive).
///
/// Mirrors `downloadService.ts::expectedBytes`: returns `None` when `Content-Encoding` is
/// present and not `"identity"` because compressed wire lengths differ from decoded file sizes.
pub fn parse_expected_content_length(headers: &[(String, String)]) -> Option<u64> {
    for (k, v) in headers {
        if k.eq_ignore_ascii_case("content-encoding") {
            let trimmed = v.trim();
            if !trimmed.is_empty() && !trimmed.eq_ignore_ascii_case("identity") {
                return None;
            }
        }
    }
    for (k, v) in headers {
        if k.eq_ignore_ascii_case("content-length")
            && let Ok(len) = v.trim().parse::<u64>()
            && len > 0
        {
            return Some(len);
        }
    }
    None
}

/// Verifies a staged `.part` file against `spec.expected_bytes` (or `header_expected_bytes`)
/// and `spec.expected_sha256` without mutating the filesystem.
pub fn verify_staged_file(
    spec: &DownloadSpec,
    header_expected_bytes: Option<u64>,
) -> BayaanResult<DownloadCommitAction> {
    let part = Path::new(&spec.part_path);
    if !part.is_file() {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: format!("staged file missing at '{}'", spec.part_path),
        });
    }

    let (actual_bytes, actual_sha256) = sha256_hex_file(part)?;
    if actual_bytes == 0 {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: "downloaded file is empty (0 bytes)".to_owned(),
        });
    }

    if let Some(expected) = spec.expected_bytes.or(header_expected_bytes)
        && actual_bytes != expected
    {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: format!("size mismatch: got {actual_bytes} bytes, expected {expected} bytes"),
        });
    }

    if let Some(expected_hash) = &spec.expected_sha256
        && !actual_sha256.eq_ignore_ascii_case(expected_hash.trim())
    {
        return Ok(DownloadCommitAction::DeleteCorruptAndFail {
            part_path: spec.part_path.clone(),
            reason: format!(
                "sha256 mismatch: got {actual_sha256}, expected {}",
                expected_hash.trim()
            ),
        });
    }

    Ok(DownloadCommitAction::CommitAtomicRename {
        part_path: spec.part_path.clone(),
        final_path: spec.final_path.clone(),
        verified_bytes: actual_bytes,
        sha256_hex: actual_sha256,
    })
}

/// Verifies a staged `.part` file and either promotes it atomically to `spec.final_path`
/// or deletes the corrupt `.part` file idempotently.
pub fn commit_staged_file_atomic(
    spec: &DownloadSpec,
    header_expected_bytes: Option<u64>,
) -> BayaanResult<DownloadCommitAction> {
    let action = verify_staged_file(spec, header_expected_bytes)?;
    match &action {
        DownloadCommitAction::CommitAtomicRename {
            part_path,
            final_path,
            ..
        } => {
            let dest = Path::new(final_path);
            if let Some(parent) = dest.parent()
                && !parent.as_os_str().is_empty()
            {
                std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
                    message: format!("failed to create directory '{}': {e}", parent.display()),
                })?;
            }
            std::fs::rename(part_path, dest).map_err(|e| BayaanError::IoError {
                message: format!("failed to commit '{part_path}' -> '{final_path}': {e}"),
            })?;
        }
        DownloadCommitAction::DeleteCorruptAndFail { part_path, .. } => {
            let _ = std::fs::remove_file(part_path);
        }
        DownloadCommitAction::AlreadyComplete { .. } => {}
    }
    Ok(action)
}

fn encode_lower_hex(bytes: &[u8]) -> String {
    const HEX: &[u8; 16] = b"0123456789abcdef";
    let mut out = String::with_capacity(bytes.len() * 2);
    for &b in bytes {
        out.push(HEX[(b >> 4) as usize] as char);
        out.push(HEX[(b & 0x0f) as usize] as char);
    }
    out
}

// ── Retry / Backoff State Machine & Download Coordinator ────────────────────

/// Exponential backoff & retry policy for failed platform transfers.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct DownloadRetryPolicy {
    /// Total attempts allowed before transitioning to terminal `Failed` (default `4`).
    pub max_attempts: u32,
    /// Initial retry backoff in milliseconds (default `1_000` ms).
    pub base_delay_ms: u64,
    /// Maximum capped backoff in milliseconds (default `30_000` ms).
    pub max_delay_ms: u64,
}

impl Default for DownloadRetryPolicy {
    fn default() -> Self {
        Self {
            max_attempts: 4,
            base_delay_ms: 1_000,
            max_delay_ms: 30_000,
        }
    }
}

impl DownloadRetryPolicy {
    /// Evaluates whether a failed attempt should retry with exponential backoff or give up.
    pub fn evaluate(
        &self,
        attempt: u32,
        http_status: Option<u16>,
        error_code: &str,
        error_message: &str,
    ) -> DownloadRetryDecision {
        if !is_retryable_failure(http_status, error_code) {
            return DownloadRetryDecision::GiveUp {
                reason: format!("non-retryable error ({error_code}): {error_message}"),
            };
        }
        let max_attempts = self.max_attempts.max(1);
        if attempt >= max_attempts {
            return DownloadRetryDecision::GiveUp {
                reason: format!(
                    "exhausted {max_attempts} attempts ({error_code}): {error_message}"
                ),
            };
        }
        let shift = attempt.saturating_sub(1).min(16);
        let multiplier = 1u64.checked_shl(shift).unwrap_or(u64::MAX);
        let delay_ms = self
            .base_delay_ms
            .saturating_mul(multiplier)
            .min(self.max_delay_ms);
        DownloadRetryDecision::Retry {
            delay_ms,
            next_attempt: attempt.saturating_add(1),
        }
    }
}

fn is_retryable_failure(http_status: Option<u16>, error_code: &str) -> bool {
    let code = error_code.trim().to_ascii_lowercase();
    if matches!(
        code.as_str(),
        "cancelled"
            | "offline"
            | "sha256_mismatch"
            | "invalid_url"
            | "disk_full"
            | "forbidden"
            | "not_found"
    ) {
        return false;
    }
    // A 2xx answer means the transfer failed after the server replied, like any network failure.
    if let Some(status) = http_status.filter(|status| !(200..300).contains(status)) {
        return status == 408 || status == 429 || status >= 500;
    }
    true
}

#[derive(Debug, Clone)]
struct TrackedDownload {
    generation: u64,
    spec: DownloadSpec,
    status: DownloadStatus,
    /// The commit that set `Verifying` ended in an I/O error, so nothing is verifying any more.
    commit_errored: bool,
    last_emitted_ms: i64,
    last_emitted_bps: u64,
}

#[derive(Debug, Default)]
struct CoordinatorInner {
    next_generation: u64,
    tasks: HashMap<String, TrackedDownload>,
    /// Active destination path -> `task_id` index to deduplicate concurrent transfers to the same file.
    active_by_final_path: HashMap<String, String>,
}

/// Thread-safe, pure-Rust download state machine & orphan sweep planner (ADR-009).
pub struct DownloadCoordinator {
    policy: DownloadRetryPolicy,
    inner: Mutex<CoordinatorInner>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<DownloadCoordinator>();
};

impl Default for DownloadCoordinator {
    fn default() -> Self {
        Self::new()
    }
}

impl DownloadCoordinator {
    pub fn new() -> Self {
        Self::with_retry_policy(DownloadRetryPolicy::default())
    }

    pub fn with_retry_policy(policy: DownloadRetryPolicy) -> Self {
        Self {
            policy,
            inner: Mutex::new(CoordinatorInner::default()),
        }
    }

    /// Registers a [`DownloadSpec`], deduplicating any non-terminal transfer already targeting
    /// the same `task_id` or `final_path`.
    pub fn enqueue(&self, spec: DownloadSpec, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        if let Some(existing) = guard.tasks.get(&spec.task_id)
            && !existing.status.state.is_terminal()
        {
            return Ok(existing.status.clone());
        }
        if let Some(active_id) = guard.active_by_final_path.get(&spec.final_path).cloned()
            && let Some(existing) = guard.tasks.get(&active_id)
            && !existing.status.state.is_terminal()
        {
            return Ok(existing.status.clone());
        }

        let status = DownloadStatus {
            task_id: spec.task_id.clone(),
            kind: spec.kind,
            state: DownloadState::Pending,
            bytes_done: 0,
            bytes_total: spec.expected_bytes,
            attempt: 0,
            retry_after_ms: None,
            error_code: None,
            error_message: None,
            final_path: spec.final_path.clone(),
            updated_at_ms: now_ms,
        };
        guard.next_generation = guard.next_generation.wrapping_add(1);
        let generation = guard.next_generation;
        guard
            .active_by_final_path
            .insert(spec.final_path.clone(), spec.task_id.clone());
        guard.tasks.insert(
            spec.task_id.clone(),
            TrackedDownload {
                generation,
                spec,
                status: status.clone(),
                commit_errored: false,
                last_emitted_ms: i64::MIN / 2,
                last_emitted_bps: 0,
            },
        );
        Ok(status)
    }

    /// Enqueues every spec in a [`DownloadPlan`].
    pub fn enqueue_plan(
        &self,
        plan: &DownloadPlan,
        now_ms: i64,
    ) -> BayaanResult<Vec<DownloadStatus>> {
        let mut out = Vec::with_capacity(plan.specs.len());
        for spec in &plan.specs {
            out.push(self.enqueue(spec.clone(), now_ms)?);
        }
        Ok(out)
    }

    /// Marks `task_id` as actively `Downloading`, incrementing `attempt`.
    pub fn mark_started(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        if tracked.status.state.is_terminal() {
            return Ok(tracked.status.clone());
        }
        tracked.status.state = DownloadState::Downloading;
        tracked.status.attempt = tracked.status.attempt.saturating_add(1);
        tracked.status.retry_after_ms = None;
        tracked.status.error_code = None;
        tracked.status.error_message = None;
        tracked.status.updated_at_ms = now_ms;
        Ok(tracked.status.clone())
    }

    /// Records byte progress from the platform HTTP executor, coalescing emissions at
    /// 10 Hz (`100 ms`) OR `>= 2%` (`200 bps`) progress change (FFI_SPEC §3.7).
    ///
    /// Returns `Some(DownloadStatus)` when listeners should be notified, or `None` when throttled.
    pub fn on_progress(
        &self,
        task_id: &str,
        bytes_done: u64,
        bytes_total: Option<u64>,
        now_ms: i64,
    ) -> BayaanResult<Option<DownloadStatus>> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        if tracked.status.state.is_terminal() {
            return Ok(None);
        }

        let effective_total = bytes_total.or(tracked.spec.expected_bytes);
        tracked.status.state = DownloadState::Downloading;
        tracked.status.bytes_done = bytes_done;
        tracked.status.bytes_total = effective_total;
        tracked.status.updated_at_ms = now_ms;

        let current_bps = effective_total
            .filter(|&t| t > 0)
            .map_or(0, |t| bytes_done.saturating_mul(10_000) / t)
            .min(10_000);
        let elapsed_ms = now_ms.saturating_sub(tracked.last_emitted_ms);
        let delta_bps = current_bps.abs_diff(tracked.last_emitted_bps);
        let is_complete_bytes = effective_total.is_some_and(|t| t > 0 && bytes_done >= t);

        if elapsed_ms >= PROGRESS_MIN_INTERVAL_MS
            || delta_bps >= PROGRESS_MIN_DELTA_BPS
            || is_complete_bytes
        {
            tracked.last_emitted_ms = now_ms;
            tracked.last_emitted_bps = current_bps;
            Ok(Some(tracked.status.clone()))
        } else {
            Ok(None)
        }
    }

    /// Verifies the staged `.part` file, promotes it atomically on success (or removes it on
    /// corruption), and updates task state to `Completed` or `Failed`.
    ///
    /// If `cancel()` ran before or concurrently while the coordinator mutex was released for
    /// filesystem I/O, this method never resurrects the task to `Completed`, cleans up any
    /// newly committed file on disk, and returns the `Cancelled` status with a non-commit action.
    /// Only a cancel, a terminal failure or a newer enqueue discards the file; a pause, resume or
    /// late transfer callback that lands during verification does not. A verification that fails
    /// after the transfer was started again leaves the new transfer alone.
    ///
    /// On an I/O error the task stays `Verifying` until the host reports it with
    /// [`Self::on_failed`], or the user pauses or cancels it.
    pub fn on_completed(
        &self,
        task_id: &str,
        header_expected_bytes: Option<u64>,
        now_ms: i64,
    ) -> BayaanResult<(DownloadCommitAction, DownloadStatus)> {
        self.on_completed_with_commit(task_id, now_ms, |spec| {
            commit_staged_file_atomic(spec, header_expected_bytes)
        })
    }

    fn on_completed_with_commit<F>(
        &self,
        task_id: &str,
        now_ms: i64,
        commit_fn: F,
    ) -> BayaanResult<(DownloadCommitAction, DownloadStatus)>
    where
        F: FnOnce(&DownloadSpec) -> BayaanResult<DownloadCommitAction>,
    {
        let (spec, expected_gen) = {
            let mut guard = self.lock()?;
            let (state, part_path, final_path, status, generation, spec) = {
                let tracked = guard
                    .tasks
                    .get_mut(task_id)
                    .ok_or_else(|| not_found_task(task_id))?;
                let state = tracked.status.state;
                if state.is_terminal() {
                    (
                        state,
                        tracked.spec.part_path.clone(),
                        tracked.spec.final_path.clone(),
                        tracked.status.clone(),
                        tracked.generation,
                        tracked.spec.clone(),
                    )
                } else {
                    tracked.status.state = DownloadState::Verifying;
                    tracked.commit_errored = false;
                    tracked.status.updated_at_ms = now_ms;
                    (
                        state,
                        tracked.spec.part_path.clone(),
                        tracked.spec.final_path.clone(),
                        tracked.status.clone(),
                        tracked.generation,
                        tracked.spec.clone(),
                    )
                }
            };

            if state == DownloadState::Cancelled {
                let active_owns_path = guard.active_by_final_path.contains_key(&final_path);
                drop(guard);
                if !active_owns_path {
                    let _ = std::fs::remove_file(&part_path);
                }
                return Ok((
                    DownloadCommitAction::DeleteCorruptAndFail {
                        part_path,
                        reason: "operation cancelled".to_owned(),
                    },
                    status,
                ));
            }
            if state.is_terminal() {
                let action = match state {
                    DownloadState::Completed => DownloadCommitAction::AlreadyComplete {
                        final_path,
                        verified_bytes: status.bytes_done,
                    },
                    _ => DownloadCommitAction::DeleteCorruptAndFail {
                        part_path,
                        reason: status
                            .error_message
                            .clone()
                            .unwrap_or_else(|| "download already terminated".to_owned()),
                    },
                };
                return Ok((action, status));
            }
            (spec, generation)
        };

        // Run filesystem I/O & SHA-256 verification outside the coordinator lock.
        let commit_result = commit_fn(&spec);

        let mut guard = self.lock()?;
        let committed = matches!(
            commit_result,
            Ok(DownloadCommitAction::CommitAtomicRename { .. }
                | DownloadCommitAction::AlreadyComplete { .. })
        );
        let still_live_same_gen = guard.tasks.get(task_id).is_some_and(|t| {
            t.generation == expected_gen
                && (t.status.state == DownloadState::Verifying
                    || (committed && !t.status.state.is_terminal()))
        });
        if !still_live_same_gen {
            let active_owns_path = guard.active_by_final_path.contains_key(&spec.final_path);
            let newer_completed_same_path = guard.tasks.values().any(|t| {
                t.spec.final_path == spec.final_path
                    && t.status.state == DownloadState::Completed
                    && !(t.status.task_id == task_id && t.generation == expected_gen)
            });
            let cancelled_status = match guard.tasks.get(task_id) {
                Some(t) if t.generation == expected_gen => t.status.clone(),
                _ => DownloadStatus {
                    task_id: task_id.to_owned(),
                    kind: spec.kind,
                    state: DownloadState::Cancelled,
                    bytes_done: 0,
                    bytes_total: spec.expected_bytes,
                    attempt: 0,
                    retry_after_ms: None,
                    error_code: Some("cancelled".to_owned()),
                    error_message: Some("operation cancelled".to_owned()),
                    final_path: spec.final_path.clone(),
                    updated_at_ms: now_ms,
                },
            };
            drop(guard);

            // Remove any newly promoted file on disk so a concurrent cancel leaves zero orphans.
            if !newer_completed_same_path
                && let Ok(DownloadCommitAction::CommitAtomicRename { ref final_path, .. }) =
                    commit_result
            {
                let _ = std::fs::remove_file(final_path);
            }
            if !active_owns_path {
                let _ = std::fs::remove_file(&spec.part_path);
            }

            return Ok((
                DownloadCommitAction::DeleteCorruptAndFail {
                    part_path: spec.part_path,
                    reason: "operation cancelled".to_owned(),
                },
                cancelled_status,
            ));
        }

        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        tracked.commit_errored = commit_result.is_err();
        let action = commit_result?;
        match &action {
            DownloadCommitAction::CommitAtomicRename { verified_bytes, .. }
            | DownloadCommitAction::AlreadyComplete { verified_bytes, .. } => {
                tracked.status.state = DownloadState::Completed;
                tracked.status.bytes_done = *verified_bytes;
                tracked.status.bytes_total = Some(*verified_bytes);
                tracked.status.retry_after_ms = None;
                tracked.status.error_code = None;
                tracked.status.error_message = None;
            }
            DownloadCommitAction::DeleteCorruptAndFail { reason, .. } => {
                tracked.status.state = DownloadState::Failed;
                tracked.status.error_code = Some("verification_failed".to_owned());
                tracked.status.error_message = Some(reason.clone());
            }
        }
        tracked.status.updated_at_ms = now_ms;
        let final_path = tracked.spec.final_path.clone();
        let status = tracked.status.clone();
        if guard
            .active_by_final_path
            .get(&final_path)
            .map(String::as_str)
            == Some(task_id)
        {
            guard.active_by_final_path.remove(&final_path);
        }
        Ok((action, status))
    }

    /// Records a platform transfer failure and evaluates exponential retry/backoff policy.
    ///
    /// Failures reported for a terminal task are ignored, with one exception: a host that imports
    /// a committed file (translation or tafseer JSON) and cannot use it reports
    /// `import_failed`, which moves a `Completed` task to `Failed` without a retry.
    pub fn on_failed(
        &self,
        task_id: &str,
        http_status: Option<u16>,
        error_code: &str,
        error_message: &str,
        now_ms: i64,
    ) -> BayaanResult<(DownloadRetryDecision, DownloadStatus)> {
        let mut guard = self.lock()?;
        let (decision, final_path, status) = {
            let tracked = guard
                .tasks
                .get_mut(task_id)
                .ok_or_else(|| not_found_task(task_id))?;
            if tracked.status.state == DownloadState::Completed
                && error_code == IMPORT_FAILED_ERROR_CODE
            {
                // The destination path was already released when the task completed.
                tracked.status.state = DownloadState::Failed;
                tracked.status.bytes_done = 0;
                tracked.status.retry_after_ms = None;
                tracked.status.error_code = Some(error_code.to_owned());
                tracked.status.error_message = Some(error_message.to_owned());
                tracked.status.updated_at_ms = now_ms;
                return Ok((
                    DownloadRetryDecision::GiveUp {
                        reason: error_message.to_owned(),
                    },
                    tracked.status.clone(),
                ));
            }
            if tracked.status.state.is_terminal() {
                let reason = tracked
                    .status
                    .error_message
                    .clone()
                    .unwrap_or_else(|| "download already terminated".to_owned());
                return Ok((
                    DownloadRetryDecision::GiveUp { reason },
                    tracked.status.clone(),
                ));
            }
            let attempt = tracked.status.attempt.max(1);
            let decision = self
                .policy
                .evaluate(attempt, http_status, error_code, error_message);
            match &decision {
                DownloadRetryDecision::Retry { delay_ms, .. } => {
                    tracked.status.state = DownloadState::Pending;
                    tracked.status.retry_after_ms = Some(*delay_ms);
                    tracked.status.error_code = Some(error_code.to_owned());
                    tracked.status.error_message = Some(error_message.to_owned());
                }
                DownloadRetryDecision::GiveUp { reason } => {
                    tracked.status.state = DownloadState::Failed;
                    tracked.status.retry_after_ms = None;
                    tracked.status.error_code = Some(error_code.to_owned());
                    tracked.status.error_message = Some(reason.clone());
                }
            }
            tracked.status.updated_at_ms = now_ms;
            (
                decision,
                tracked.spec.final_path.clone(),
                tracked.status.clone(),
            )
        };
        if matches!(decision, DownloadRetryDecision::GiveUp { .. })
            && guard
                .active_by_final_path
                .get(&final_path)
                .map(String::as_str)
                == Some(task_id)
        {
            guard.active_by_final_path.remove(&final_path);
        }
        Ok((decision, status))
    }

    /// Pauses an active or pending download. A download that is already being verified has
    /// nothing left to pause, so it keeps its `Verifying` status and completes, unless its commit
    /// already ended in an I/O error.
    pub fn pause(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        let verifying = tracked.status.state == DownloadState::Verifying && !tracked.commit_errored;
        if !tracked.status.state.is_terminal() && !verifying {
            tracked.status.state = DownloadState::Paused;
            tracked.status.updated_at_ms = now_ms;
        }
        Ok(tracked.status.clone())
    }

    /// Resumes a paused download back to `Pending` with a fresh retry budget: `attempt` counts
    /// starts, and a start that ended in a pause was not a failure.
    pub fn resume(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let tracked = guard
            .tasks
            .get_mut(task_id)
            .ok_or_else(|| not_found_task(task_id))?;
        if tracked.status.state == DownloadState::Paused {
            tracked.status.state = DownloadState::Pending;
            tracked.status.attempt = 0;
            tracked.status.retry_after_ms = None;
            tracked.status.error_code = None;
            tracked.status.error_message = None;
            tracked.status.updated_at_ms = now_ms;
        }
        Ok(tracked.status.clone())
    }

    /// Cancels a download, releasing its destination lock and returning `Cancelled` status.
    pub fn cancel(&self, task_id: &str, now_ms: i64) -> BayaanResult<DownloadStatus> {
        let mut guard = self.lock()?;
        let (final_path, part_path, status) = {
            let tracked = guard
                .tasks
                .get_mut(task_id)
                .ok_or_else(|| not_found_task(task_id))?;
            tracked.status.state = DownloadState::Cancelled;
            tracked.status.retry_after_ms = None;
            tracked.status.error_code = Some("cancelled".to_owned());
            tracked.status.error_message = Some("operation cancelled".to_owned());
            tracked.status.updated_at_ms = now_ms;
            (
                tracked.spec.final_path.clone(),
                tracked.spec.part_path.clone(),
                tracked.status.clone(),
            )
        };
        if guard
            .active_by_final_path
            .get(&final_path)
            .map(String::as_str)
            == Some(task_id)
        {
            guard.active_by_final_path.remove(&final_path);
        }
        drop(guard);
        let _ = std::fs::remove_file(part_path);
        Ok(status)
    }

    /// Returns the latest status snapshot for `task_id`.
    pub fn status(&self, task_id: &str) -> BayaanResult<Option<DownloadStatus>> {
        let guard = self.lock()?;
        Ok(guard.tasks.get(task_id).map(|t| t.status.clone()))
    }

    /// Returns the [`DownloadSpec`] registered for `task_id`.
    pub fn spec(&self, task_id: &str) -> BayaanResult<Option<DownloadSpec>> {
        let guard = self.lock()?;
        Ok(guard.tasks.get(task_id).map(|t| t.spec.clone()))
    }

    /// Returns all tracked task statuses sorted by `task_id`.
    pub fn list_tasks(&self) -> BayaanResult<Vec<DownloadStatus>> {
        let guard = self.lock()?;
        let mut out: Vec<DownloadStatus> = guard.tasks.values().map(|t| t.status.clone()).collect();
        out.sort_by(|a, b| a.task_id.cmp(&b.task_id));
        Ok(out)
    }

    /// Plans a safe orphan sweep across `documents_dir` and optional `caches_dir`:
    /// - Sweeps legacy `QCF2\d{3}\.ttf(\.download)?` files in `Documents/qcf-fonts/`
    /// - Sweeps stale `.part` and `.download` files in `Documents/`, `Documents/qcf-fonts/`,
    ///   `Documents/recitation/`, `Documents/recitation/v1/`, `Documents/downloads/`, and
    ///   `Caches/downloads/` EXCEPT any `.part` currently owned by an active non-terminal download
    ///   in this coordinator
    /// - Sweeps orphaned iOS `Caches/com.apple.nsurlsessiond/Downloads/*/CFNetworkDownload_*.tmp`,
    ///   but only while no background transfer is unfinished: live and paused transfers keep their
    ///   data in that folder under names that cannot be told apart from orphans
    /// - Never touches `<documents_dir>/bayaan_data/` or protected cache entries (`IR-AND-002`)
    /// - Emits all 6 `PROTECTED_CACHE_ENTRIES` so cache-clearing never touches live session/Sentry/Car/Android caches
    pub fn plan_orphan_sweep(
        &self,
        documents_dir: &Path,
        caches_dir: Option<&Path>,
    ) -> BayaanResult<OrphanSweepPlan> {
        self.plan_orphan_sweep_with_bundled_assets(documents_dir, caches_dir, None)
    }

    /// Plans a safe orphan sweep across `documents_dir`, optional `caches_dir`, and optional
    /// explicit `bundled_assets_dir` (`IR-AND-002`).
    ///
    /// Both `<documents_dir>/bayaan_data/` (always excluded by default) and `bundled_assets_dir`
    /// (when provided) are strictly off-limits and never entered or included in `paths_to_delete`.
    /// Protected cache directories (`PROTECTED_CACHE_ENTRIES`) are likewise never swept for `.part`
    /// files (only orphaned iOS `com.apple.nsurlsessiond/Downloads/*/CFNetworkDownload_*.tmp`
    /// temp files are enumerated).
    pub fn plan_orphan_sweep_with_bundled_assets(
        &self,
        documents_dir: &Path,
        caches_dir: Option<&Path>,
        bundled_assets_dir: Option<&Path>,
    ) -> BayaanResult<OrphanSweepPlan> {
        let (active_parts, session_in_use) = {
            let guard = self.lock()?;
            let mut parts: HashSet<String> = HashSet::new();
            let mut session_in_use = false;
            for t in guard.tasks.values() {
                if t.status.state.is_terminal() {
                    continue;
                }
                parts.insert(t.spec.part_path.clone());
                // iOS sends QCF fonts through the foreground session, which does not use the folder.
                session_in_use |= t.spec.kind != DownloadKind::QcfFont;
            }
            (parts, session_in_use)
        };

        let excluded_dirs = build_excluded_asset_dirs(documents_dir, bundled_assets_dir);
        let mut paths_to_delete = Vec::new();

        // 1. Documents root: stale `.part` / `.download` files (non-recursive so `bayaan_data/` is never entered).
        if !is_path_in_excluded_dirs(documents_dir, &excluded_dirs) {
            scan_dir_for_stale_partials(documents_dir, &active_parts, false, &mut paths_to_delete);
        }

        // 2. Documents/qcf-fonts: legacy `QCF2\d{3}.ttf(.download)?` + stale `.part`/`.download`.
        let qcf_dir = documents_dir.join(QCF_V4_LOCAL_SUBDIR);
        if !is_path_in_excluded_dirs(&qcf_dir, &excluded_dirs) {
            scan_dir_for_stale_partials(&qcf_dir, &active_parts, true, &mut paths_to_delete);
        }

        // 3. Documents/recitation & Documents/recitation/v1: stale `.part`/`.download`.
        let rec_dir = documents_dir.join("recitation");
        if !is_path_in_excluded_dirs(&rec_dir, &excluded_dirs) {
            scan_dir_for_stale_partials(&rec_dir, &active_parts, false, &mut paths_to_delete);
            let rec_v1 = rec_dir.join("v1");
            if !is_path_in_excluded_dirs(&rec_v1, &excluded_dirs) {
                scan_dir_for_stale_partials(&rec_v1, &active_parts, false, &mut paths_to_delete);
            }
        }

        // 4. Documents/downloads (translations/tafseer/timestamps `.part` staging) — recursive, skipping exclusions.
        let docs_downloads_dir = documents_dir.join(CACHES_DOWNLOADS_SUBDIR);
        scan_dir_recursive_for_stale_partials(
            &docs_downloads_dir,
            &active_parts,
            &excluded_dirs,
            &mut paths_to_delete,
        );

        // 5. Optional caches_dir: iOS CFNetwork orphans + Android `caches_dir/downloads` `.part` staging (`IR-AND-002`).
        if let Some(cache_root) = caches_dir {
            let session_root = cache_root.join(IOS_URLSESSION_DOWNLOADS_SUBDIR);
            if !session_in_use
                && !is_path_in_excluded_dirs(&session_root, &excluded_dirs)
                && let Ok(bundle_dirs) = std::fs::read_dir(&session_root)
            {
                for bundle_entry in bundle_dirs.flatten() {
                    let bundle_path = bundle_entry.path();
                    if !bundle_path.is_dir()
                        || is_path_in_excluded_dirs(&bundle_path, &excluded_dirs)
                    {
                        continue;
                    }
                    if let Ok(files) = std::fs::read_dir(&bundle_path) {
                        for file_entry in files.flatten() {
                            let file_path = file_entry.path();
                            if !file_path.is_file()
                                || is_path_in_excluded_dirs(&file_path, &excluded_dirs)
                            {
                                continue;
                            }
                            let Some(name) = file_path.file_name().and_then(|n| n.to_str()) else {
                                continue;
                            };
                            if is_cfnetwork_orphan_filename(name) {
                                paths_to_delete.push(path_to_string(&file_path));
                            }
                        }
                    }
                }
            }

            // Android / portable staging subdir: `<caches_dir>/downloads`
            let cache_downloads_dir = cache_root.join(CACHES_DOWNLOADS_SUBDIR);
            scan_dir_recursive_for_stale_partials(
                &cache_downloads_dir,
                &active_parts,
                &excluded_dirs,
                &mut paths_to_delete,
            );
        }

        // Final defensive filter: never emit any path inside excluded bundled assets dirs.
        paths_to_delete.retain(|p| !is_path_in_excluded_dirs(Path::new(p), &excluded_dirs));
        paths_to_delete.sort();
        paths_to_delete.dedup();

        Ok(OrphanSweepPlan {
            paths_to_delete,
            protected_cache_entries: PROTECTED_CACHE_ENTRIES
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
        })
    }

    fn lock(&self) -> BayaanResult<std::sync::MutexGuard<'_, CoordinatorInner>> {
        self.inner.lock().map_err(|_| BayaanError::IoError {
            message: "download coordinator mutex poisoned".to_owned(),
        })
    }
}

fn not_found_task(task_id: &str) -> BayaanError {
    BayaanError::NotFound {
        entity: "download_task".to_owned(),
        key: task_id.to_owned(),
    }
}

fn scan_dir_for_stale_partials(
    dir: &Path,
    active_parts: &HashSet<String>,
    include_legacy_qcf: bool,
    out: &mut Vec<String>,
) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
            continue;
        };
        let path_str = path_to_string(&path);
        if active_parts.contains(&path_str) {
            continue;
        }
        let is_stale_partial = name.ends_with(".part") || name.ends_with(".download");
        let is_legacy_qcf = include_legacy_qcf && is_legacy_qcf_font_filename(name);
        if is_stale_partial || is_legacy_qcf {
            out.push(path_str);
        }
    }
}

fn scan_dir_recursive_for_stale_partials(
    root: &Path,
    active_parts: &HashSet<String>,
    excluded_dirs: &[ExcludedDir],
    out: &mut Vec<String>,
) {
    if !root.is_dir() || is_path_in_excluded_dirs(root, excluded_dirs) {
        return;
    }
    let mut stack = vec![root.to_path_buf()];
    while let Some(curr) = stack.pop() {
        let Ok(entries) = std::fs::read_dir(&curr) else {
            continue;
        };
        for entry in entries.flatten() {
            let path = entry.path();
            let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if is_path_in_excluded_dirs(&path, excluded_dirs) {
                continue;
            }
            if path.is_dir() {
                if name == ANDROID_BUNDLED_ASSETS_SUBDIR || is_protected_cache_entry(name) {
                    continue;
                }
                stack.push(path);
            } else if path.is_file() {
                let path_str = path_to_string(&path);
                if active_parts.contains(&path_str) {
                    continue;
                }
                if name.ends_with(".part") || name.ends_with(".download") {
                    out.push(path_str);
                }
            }
        }
    }
}

struct ExcludedDir {
    raw: PathBuf,
    canonical: Option<PathBuf>,
}

fn build_excluded_asset_dirs(
    documents_dir: &Path,
    bundled_assets_dir: Option<&Path>,
) -> Vec<ExcludedDir> {
    let mut dirs = Vec::with_capacity(2);
    let default_bayaan_data = documents_dir.join(ANDROID_BUNDLED_ASSETS_SUBDIR);
    dirs.push(ExcludedDir {
        canonical: std::fs::canonicalize(&default_bayaan_data).ok(),
        raw: default_bayaan_data,
    });
    if let Some(explicit) = bundled_assets_dir
        && !explicit.as_os_str().is_empty()
    {
        dirs.push(ExcludedDir {
            canonical: std::fs::canonicalize(explicit).ok(),
            raw: explicit.to_path_buf(),
        });
    }
    dirs
}

fn is_path_in_excluded_dirs(path: &Path, excluded_dirs: &[ExcludedDir]) -> bool {
    let path_canon = std::fs::canonicalize(path).ok();
    for excl in excluded_dirs {
        if path == excl.raw || path.starts_with(&excl.raw) {
            return true;
        }
        if let (Some(pc), Some(ec)) = (&path_canon, &excl.canonical)
            && (pc == ec || pc.starts_with(ec))
        {
            return true;
        }
    }
    false
}

// ── Catalog Version Poll Helpers (`services/catalogVersionPoll.ts`) ─────────

/// Returns `true` when enough time (`>= 15 min`) has elapsed since `last_poll_ms` to poll
/// `/v1/catalog/version` again.
pub const fn should_poll_catalog(last_poll_ms: Option<i64>, now_ms: i64) -> bool {
    match last_poll_ms {
        None => true,
        Some(prev) => now_ms.saturating_sub(prev) >= CATALOG_POLL_MIN_INTERVAL_MS,
    }
}

/// Returns `true` when `remote_version` is newer than the previously recorded watermark.
///
/// For numeric versions (`catalogVersionPoll.ts`), enforces strict monotonic progression
/// (`remote > lastSeen`, treating non-finite `lastSeen` as stale). For opaque string watermarks,
/// triggers when non-empty and different from `last_seen`.
pub fn catalog_has_newer_version(last_seen: Option<&str>, remote_version: &str) -> bool {
    let trimmed = remote_version.trim();
    if trimmed.is_empty() {
        return false;
    }
    if let Ok(remote_num) = trimmed.parse::<f64>()
        && remote_num.is_finite()
    {
        return crate::catalog_sync::catalog_numeric_version_is_newer(last_seen, remote_num);
    }
    last_seen.map(str::trim) != Some(trimmed)
}

// ── M7 Downloads View Grouping, Queue Building, Delete Planning & Storage Accounting ──

/// Sequential bulk download inter-file delay (`bulkDownloadSurahs.ts::interDownloadDelayMs`).
pub const BULK_DOWNLOAD_INTER_DELAY_MS: u64 = 100;

/// Bulk download progress UI throttle (`bulkDownloadSurahs.ts::progressThrottleMs`).
pub const BULK_DOWNLOAD_PROGRESS_THROTTLE_MS: u64 = 300;

/// Mid-file cancellation polling cadence (`bulkDownloadSurahs.ts::cancelPollMs`).
pub const BULK_DOWNLOAD_CANCEL_POLL_MS: u64 = 250;

/// Download store progress persistence throttle (`downloadStore.ts`).
pub const DOWNLOAD_STORE_PROGRESS_THROTTLE_MS: u64 = 150;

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

/// Grouped row rendered by `ReciterDownloadsListItem` when a reciter has `>= 2` downloaded surahs
/// (`app/(tabs)/(c.collection)/collection/downloads.tsx:308-336`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterDownloadsGroup {
    pub reciter_id: String,
    pub download_count: u32,
    pub total_size_bytes: u64,
    /// Downloads belonging to `reciter_id`, sorted ascending by `surah_number`
    /// (`ReciterDownloadsList.tsx:152-155`).
    pub downloads: Vec<DownloadedSurah>,
}

/// One row in the root Downloads screen list (`downloads.tsx:62-67,308-336`):
/// - A reciter with exactly 1 downloaded surah renders directly as `SingleTrack` (`TrackItem`).
/// - A reciter with `>= 2` downloaded surahs renders as `ReciterGroup` (`ReciterDownloadsListItem`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum DownloadsListRow {
    SingleTrack {
        reciter_id: String,
        download: DownloadedSurah,
    },
    ReciterGroup(ReciterDownloadsGroup),
}

/// Playable queue entry built from a downloaded surah (`createDownloadedTrack`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadQueueItem {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_number: u16,
    /// Container-UUID-safe relative filename persisted in `UserDb`.
    pub relative_path: String,
    /// Resolved absolute path under the current `Documents/` directory.
    pub resolved_local_path: String,
    pub file_size_bytes: u64,
}

/// Pure deletion plan for single-track, per-reciter, or clear-all download removal.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadDeletePlan {
    pub records_to_remove: Vec<DownloadedSurah>,
    /// Filesystem paths (`Documents/<file>` and any lingering `.part` file) to remove.
    pub paths_to_delete: Vec<String>,
    pub reclaimed_bytes: u64,
}

/// Outcome returned by [`execute_download_delete_plan`].
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadDeleteReport {
    pub deleted_files: usize,
    pub missing_files: usize,
    pub reclaimed_bytes: u64,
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

/// Builds the canonical download tracking key matching `downloadStore.ts`:
/// `"${reciterId}-${surahId}-${rewayatId}"` or `"${reciterId}-${surahId}"` when empty.
pub fn download_tracking_id(
    reciter_id: &str,
    surah_number: u16,
    rewayat_id: Option<&str>,
) -> String {
    match rewayat_id.map(str::trim).filter(|s| !s.is_empty()) {
        Some(rw) => format!("{reciter_id}-{surah_number}-{rw}"),
        None => format!("{reciter_id}-{surah_number}"),
    }
}

/// Migrates any legacy `file://` or container-UUID absolute path to a bare relative filename
/// (`downloadStore.ts:547-569::onRehydrateStorage` / `extractFilename`).
pub fn reconcile_downloaded_surah_path(stored_path: &str) -> String {
    let trimmed = stored_path.trim();
    if trimmed.starts_with("file://") || trimmed.starts_with('/') {
        return trimmed
            .rsplit('/')
            .find(|seg| !seg.is_empty())
            .unwrap_or(trimmed)
            .to_owned();
    }
    trimmed.trim_start_matches('/').to_owned()
}

/// Evaluates whether a downloaded surah satisfies offline playback for `(reciter_id, surah_number,
/// rewayat_id)` using exact `downloadStore.ts:85-92` (`downloadRewayatForPlayback`) semantics:
/// - Exact `(reciter_id, surah_number, rewayat_id)` match always satisfies playback.
/// - A legacy download recorded with `rewayat_id == ""` satisfies playback ONLY when
///   `rewayat_id` equals the reciter's `first_catalog_rewayat_id` (or when `rewayat_id` is empty).
///
/// Merged reciter ids are resolved first, so either id of a merged reciter matches.
pub fn download_matches_for_playback(
    download: &DownloadedSurah,
    reciter_id: &str,
    surah_number: u16,
    rewayat_id: &str,
    first_catalog_rewayat_id: Option<&str>,
) -> bool {
    if canonical_reciter_id(&download.reciter_id) != canonical_reciter_id(reciter_id)
        || download.surah_number != surah_number
    {
        return false;
    }
    let dl_rw = download.rewayat_id.trim();
    let req_rw = rewayat_id.trim();
    if dl_rw == req_rw {
        return true;
    }
    if dl_rw.is_empty() {
        return first_catalog_rewayat_id
            .map(str::trim)
            .is_some_and(|first| !first.is_empty() && first == req_rw);
    }
    false
}

/// The download that plays `(reciter_id, surah_number, rewayat_id)`, or `None` when it has to be
/// streamed (`utils/audioUtils.ts::findDownloadForPlayback`): the row recorded for exactly that
/// rewayah, otherwise one that [`download_matches_for_playback`] allows.
///
/// `first_catalog_rewayat_id` is the reciter's first rewayah in catalogue order, never the first
/// of a list re-sorted for display. Play the row's own `local_path`: files downloaded before two
/// reciters were merged keep the old id in their name, so a name rebuilt from ids misses them.
pub fn find_download_for_playback<'a>(
    downloads: &'a [DownloadedSurah],
    reciter_id: &str,
    surah_number: u16,
    rewayat_id: Option<&str>,
    first_catalog_rewayat_id: Option<&str>,
) -> Option<&'a DownloadedSurah> {
    let req_rw = rewayat_id.unwrap_or("").trim();
    let find = |first: Option<&str>| {
        downloads
            .iter()
            .find(|d| download_matches_for_playback(d, reciter_id, surah_number, req_rw, first))
    };
    find(None).or_else(|| find(first_catalog_rewayat_id))
}

/// Orders downloads oldest first, the order `downloadStore.ts::addDownload` appends them in.
/// The database lists them newest first.
fn oldest_first(downloads: &[DownloadedSurah]) -> Vec<&DownloadedSurah> {
    let mut ordered: Vec<&DownloadedSurah> = downloads.iter().collect();
    ordered.sort_by_key(|d| (d.downloaded_at_ms, d.surah_number));
    ordered
}

/// Groups downloaded surahs for the Collection -> Downloads root screen using exact
/// `origin/develop` (`downloads.tsx:308-336`) rules:
/// - Lists reciters by their oldest download, whatever the input order.
/// - Reciters with exactly `1` downloaded surah produce [`DownloadsListRow::SingleTrack`].
/// - Reciters with `>= 2` downloaded surahs produce [`DownloadsListRow::ReciterGroup`] whose
///   inner `downloads` are sorted ascending by `surah_number` (`ReciterDownloadsList.tsx:152-155`).
pub fn group_downloads_for_view(downloads: &[DownloadedSurah]) -> Vec<DownloadsListRow> {
    let mut reciter_order: Vec<&str> = Vec::new();
    let mut by_reciter: HashMap<&str, Vec<DownloadedSurah>> = HashMap::new();

    for dl in oldest_first(downloads) {
        let rid = dl.reciter_id.as_str();
        if !by_reciter.contains_key(rid) {
            reciter_order.push(rid);
        }
        by_reciter.entry(rid).or_default().push(dl.clone());
    }

    let mut rows = Vec::with_capacity(reciter_order.len());
    for rid in reciter_order {
        let Some(mut group) = by_reciter.remove(rid) else {
            continue;
        };
        if group.len() == 1 {
            if let Some(single) = group.pop() {
                rows.push(DownloadsListRow::SingleTrack {
                    reciter_id: rid.to_owned(),
                    download: single,
                });
            }
        } else {
            sort_reciter_downloads(&mut group);
            let total_size_bytes = group
                .iter()
                .fold(0u64, |acc, d| acc.saturating_add(d.file_size_bytes));
            let download_count = u32::try_from(group.len()).unwrap_or(u32::MAX);
            rows.push(DownloadsListRow::ReciterGroup(ReciterDownloadsGroup {
                reciter_id: rid.to_owned(),
                download_count,
                total_size_bytes,
                downloads: group,
            }));
        }
    }
    rows
}

/// Filters downloaded surahs for `reciter_id` and sorts ascending by `surah_number`
/// (`ReciterDownloadsList.tsx:151-155`).
pub fn downloads_for_reciter_sorted(
    downloads: &[DownloadedSurah],
    reciter_id: &str,
) -> Vec<DownloadedSurah> {
    let mut filtered: Vec<DownloadedSurah> = downloads
        .iter()
        .filter(|d| d.reciter_id == reciter_id)
        .cloned()
        .collect();
    sort_reciter_downloads(&mut filtered);
    filtered
}

/// Orders by surah; recordings of the same surah keep the order they were downloaded in, as RN's
/// stable sort does.
fn sort_reciter_downloads(items: &mut [DownloadedSurah]) {
    items.sort_by(|a, b| {
        a.surah_number
            .cmp(&b.surah_number)
            .then_with(|| a.downloaded_at_ms.cmp(&b.downloaded_at_ms))
            .then_with(|| a.rewayat_id.cmp(&b.rewayat_id))
    });
}

fn to_queue_item(download: &DownloadedSurah, documents_dir: &Path) -> DownloadQueueItem {
    let relative = reconcile_downloaded_surah_path(&download.local_path);
    let resolved = resolve_documents_relative_path(documents_dir, &download.local_path);
    DownloadQueueItem {
        reciter_id: download.reciter_id.clone(),
        rewayat_id: download.rewayat_id.clone(),
        surah_number: download.surah_number,
        relative_path: relative,
        resolved_local_path: path_to_string(&resolved),
        file_size_bytes: download.file_size_bytes,
    }
}

/// Builds the "Play All" queue for the root Downloads screen (`downloads.tsx:483-508`),
/// oldest download first whatever the input order, resolving every container-safe file path.
pub fn build_downloads_play_all_queue(
    downloads: &[DownloadedSurah],
    documents_dir: &Path,
) -> Vec<DownloadQueueItem> {
    oldest_first(downloads)
        .into_iter()
        .map(|d| to_queue_item(d, documents_dir))
        .collect()
}

/// Builds the "Play All" queue for a single reciter's downloads (`downloads.tsx:426-441` /
/// `ReciterDownloadsList.tsx:217-254`), sorted ascending by `surah_number`.
pub fn build_reciter_downloads_play_all_queue(
    downloads: &[DownloadedSurah],
    reciter_id: &str,
    documents_dir: &Path,
) -> Vec<DownloadQueueItem> {
    downloads_for_reciter_sorted(downloads, reciter_id)
        .iter()
        .map(|d| to_queue_item(d, documents_dir))
        .collect()
}

/// Builds the rotated queue when tapping a track inside `ReciterDownloadsList`
/// (`ReciterDownloadsList.tsx:183-187`: `[selected, ...after, ...before]`).
pub fn build_reciter_downloads_queue_from_track(
    downloads: &[DownloadedSurah],
    reciter_id: &str,
    surah_number: u16,
    rewayat_id: &str,
    documents_dir: &Path,
) -> Vec<DownloadQueueItem> {
    let sorted = downloads_for_reciter_sorted(downloads, reciter_id);
    if sorted.is_empty() {
        return Vec::new();
    }
    let req_rw = rewayat_id.trim();
    let selected_idx = sorted
        .iter()
        .position(|d| d.surah_number == surah_number && d.rewayat_id.trim() == req_rw)
        .or_else(|| sorted.iter().position(|d| d.surah_number == surah_number))
        .unwrap_or(0);

    let mut rotated = Vec::with_capacity(sorted.len());
    for item in &sorted[selected_idx..] {
        rotated.push(to_queue_item(item, documents_dir));
    }
    for item in &sorted[..selected_idx] {
        rotated.push(to_queue_item(item, documents_dir));
    }
    rotated
}

/// Builds a deterministically shuffled "Shuffle All" queue across all downloads (or scoped to
/// `reciter_id_filter`) using a pure-Rust Fisher-Yates shuffle seeded by `seed`
/// (`downloads.tsx:510-534` / `ReciterDownloadsList.tsx:257-295`).
pub fn build_downloads_shuffle_queue(
    downloads: &[DownloadedSurah],
    reciter_id_filter: Option<&str>,
    documents_dir: &Path,
    seed: u64,
) -> Vec<DownloadQueueItem> {
    let mut items: Vec<DownloadQueueItem> = match reciter_id_filter {
        Some(rid) => build_reciter_downloads_play_all_queue(downloads, rid, documents_dir),
        None => build_downloads_play_all_queue(downloads, documents_dir),
    };
    if items.len() <= 1 {
        return items;
    }

    // SplitMix64 deterministic PRNG for zero-dependency Fisher-Yates shuffle.
    let mut state = if seed == 0 {
        0x9E37_79B9_7F4A_7C15
    } else {
        seed
    };
    let mut next_u64 = || -> u64 {
        state = state.wrapping_add(0x9E37_79B9_7F4A_7C15);
        let mut z = state;
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    };

    for i in (1..items.len()).rev() {
        let j = (next_u64() as usize) % (i + 1);
        items.swap(i, j);
    }
    items
}

/// Plans deletion of a single downloaded track (`DownloadOptionsSheet` -> "Remove Download").
pub fn plan_delete_download_track(
    downloads: &[DownloadedSurah],
    reciter_id: &str,
    surah_number: u16,
    rewayat_id: &str,
    documents_dir: &Path,
) -> DownloadDeletePlan {
    let req_rw = rewayat_id.trim();
    let matched: Vec<DownloadedSurah> = downloads
        .iter()
        .filter(|d| {
            d.reciter_id == reciter_id
                && d.surah_number == surah_number
                && d.rewayat_id.trim() == req_rw
        })
        .cloned()
        .collect();
    build_delete_plan(matched, documents_dir)
}

/// Plans deletion of ALL downloads belonging to `reciter_id`
/// (`ReciterDownloadsListItem` / `ReciterDownloadsList` -> "Remove All Downloads").
pub fn plan_delete_reciter_downloads(
    downloads: &[DownloadedSurah],
    reciter_id: &str,
    documents_dir: &Path,
) -> DownloadDeletePlan {
    let matched = downloads_for_reciter_sorted(downloads, reciter_id);
    build_delete_plan(matched, documents_dir)
}

/// Plans deletion of ALL downloads across every reciter
/// (`DownloadsScreen` / `StorageScreen` -> "Remove All Downloads").
///
/// Also plans surah files in the documents root that no row records. Older Android builds left
/// such partial files behind; the storage screen counts them as downloads, and nothing else
/// removes them. Files with any other name, and files in subdirectories, are left alone.
pub fn plan_delete_all_downloads(
    downloads: &[DownloadedSurah],
    documents_dir: &Path,
) -> DownloadDeletePlan {
    let mut plan = build_delete_plan(downloads.to_vec(), documents_dir);
    let planned: HashSet<&str> = plan.paths_to_delete.iter().map(String::as_str).collect();
    let mut unrecorded: Vec<(String, u64)> = std::fs::read_dir(documents_dir)
        .into_iter()
        .flatten()
        .flatten()
        .filter(|entry| entry.file_name().to_str().is_some_and(is_surah_filename))
        .filter_map(|entry| {
            let meta = entry.metadata().ok().filter(std::fs::Metadata::is_file)?;
            Some((path_to_string(&entry.path()), meta.len()))
        })
        .filter(|(path, _)| !planned.contains(path.as_str()))
        .collect();
    unrecorded.sort();
    for (path, bytes) in unrecorded {
        plan.paths_to_delete.push(path);
        plan.reclaimed_bytes = plan.reclaimed_bytes.saturating_add(bytes);
    }
    plan
}

/// True for the name [`offline_surah_filename`] gives a downloaded surah:
/// `{001..=114}_{reciterId}[_{rewayatId}].mp3`.
fn is_surah_filename(name: &str) -> bool {
    let Some((number, ids)) = name
        .strip_suffix(".mp3")
        .and_then(|stem| stem.split_once('_'))
    else {
        return false;
    };
    number.len() == 3
        && number.bytes().all(|b| b.is_ascii_digit())
        && number
            .parse::<u16>()
            .is_ok_and(|surah| (1..=114).contains(&surah))
        && !ids.is_empty()
}

fn build_delete_plan(records: Vec<DownloadedSurah>, documents_dir: &Path) -> DownloadDeletePlan {
    let mut paths = Vec::new();
    let mut seen = HashSet::new();
    let mut reclaimed_bytes = 0u64;

    for rec in &records {
        let final_path = resolve_documents_relative_path(documents_dir, &rec.local_path);
        let bytes = effective_download_file_bytes(rec, &final_path);
        reclaimed_bytes = reclaimed_bytes.saturating_add(bytes);

        let final_str = path_to_string(&final_path);
        if seen.insert(final_str.clone()) {
            paths.push(final_str);
        }
        let part_path = part_staging_path(&final_path);
        if part_path.is_file() {
            let part_str = path_to_string(&part_path);
            if seen.insert(part_str.clone()) {
                paths.push(part_str);
            }
        }
    }

    DownloadDeletePlan {
        records_to_remove: records,
        paths_to_delete: paths,
        reclaimed_bytes,
    }
}

fn effective_download_file_bytes(rec: &DownloadedSurah, resolved_path: &Path) -> u64 {
    if rec.file_size_bytes > 0 {
        return rec.file_size_bytes;
    }
    std::fs::metadata(resolved_path).map_or(0, |m| if m.is_file() { m.len() } else { 0 })
}

/// Executes a [`DownloadDeletePlan`] idempotently on disk (missing files are counted as
/// `missing_files` rather than failing the batch).
pub fn execute_download_delete_plan(plan: &DownloadDeletePlan) -> DownloadDeleteReport {
    let mut report = DownloadDeleteReport::default();
    for path_str in &plan.paths_to_delete {
        let path = Path::new(path_str);
        match std::fs::metadata(path) {
            Ok(meta) if meta.is_file() => {
                let len = meta.len();
                match std::fs::remove_file(path) {
                    Ok(()) => {
                        report.deleted_files += 1;
                        report.reclaimed_bytes = report.reclaimed_bytes.saturating_add(len);
                    }
                    Err(e) => report
                        .errors
                        .push(format!("failed to delete '{path_str}': {e}")),
                }
            }
            _ => {
                report.missing_files += 1;
            }
        }
    }
    report
}

/// The records whose file is no longer on disk. After a delete plan that reported errors, only these
/// may lose their row: a file that could not be deleted must stay listed, or nothing can remove it.
pub fn records_with_files_gone(
    records: &[DownloadedSurah],
    documents_dir: &Path,
) -> Vec<DownloadedSurah> {
    records
        .iter()
        .filter(|rec| !resolve_documents_relative_path(documents_dir, &rec.local_path).is_file())
        .cloned()
        .collect()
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

#[cfg(test)]
mod m7_downloads_tests {
    use super::*;

    fn dl(
        reciter_id: &str,
        rewayat_id: &str,
        surah_number: u16,
        local_path: &str,
        size: u64,
        ts: i64,
    ) -> DownloadedSurah {
        DownloadedSurah {
            reciter_id: reciter_id.to_owned(),
            rewayat_id: rewayat_id.to_owned(),
            surah_number,
            local_path: local_path.to_owned(),
            file_size_bytes: size,
            downloaded_at_ms: ts,
        }
    }

    fn make_temp_dir(tag: &str) -> PathBuf {
        let nanos = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos());
        let dir =
            std::env::temp_dir().join(format!("bayaan_m7_dl_{tag}_{}_{nanos}", std::process::id()));
        std::fs::create_dir_all(&dir).expect("mkdir");
        dir
    }

    #[test]
    fn downloads_grouping_matches_origin_develop_single_vs_reciter_group() {
        let downloads = vec![
            dl("mishary", "hafs", 36, "036_mishary_hafs.mp3", 4_000, 300),
            dl("husary", "hafs", 1, "001_husary_hafs.mp3", 1_000, 200),
            dl("mishary", "hafs", 18, "018_mishary_hafs.mp3", 8_000, 100),
            dl("mishary", "hafs", 1, "001_mishary_hafs.mp3", 500, 50),
        ];

        let rows = group_downloads_for_view(&downloads);
        assert_eq!(rows.len(), 2);

        // First-seen reciter ("mishary") has 3 downloads -> ReciterGroup sorted ascending by surah!
        match &rows[0] {
            DownloadsListRow::ReciterGroup(g) => {
                assert_eq!(g.reciter_id, "mishary");
                assert_eq!(g.download_count, 3);
                assert_eq!(g.total_size_bytes, 12_500);
                let surahs: Vec<u16> = g.downloads.iter().map(|d| d.surah_number).collect();
                assert_eq!(surahs, vec![1, 18, 36]);
            }
            DownloadsListRow::SingleTrack { .. } => panic!("expected ReciterGroup for mishary"),
        }

        // Second reciter ("husary") has exactly 1 download -> SingleTrack directly!
        match &rows[1] {
            DownloadsListRow::SingleTrack {
                reciter_id,
                download,
            } => {
                assert_eq!(reciter_id, "husary");
                assert_eq!(download.surah_number, 1);
            }
            DownloadsListRow::ReciterGroup(_) => panic!("expected SingleTrack for husary"),
        }
    }

    #[test]
    fn play_all_rotated_tap_and_shuffle_queue_builders() {
        let docs = Path::new("/app/Documents");
        let downloads = vec![
            dl(
                "mishary",
                "hafs",
                36,
                "file:///old-uuid/Documents/036_mishary_hafs.mp3",
                4_000,
                300,
            ),
            dl("husary", "hafs", 1, "001_husary_hafs.mp3", 1_000, 200),
            dl("mishary", "hafs", 18, "018_mishary_hafs.mp3", 8_000, 100),
            dl("mishary", "hafs", 1, "001_mishary_hafs.mp3", 500, 50),
        ];

        // @ai-start
        // Root Play All runs oldest first & normalizes legacy file:// paths.
        let play_all = build_downloads_play_all_queue(&downloads, docs);
        assert_eq!(play_all.len(), 4);
        assert_eq!(play_all[0].relative_path, "001_mishary_hafs.mp3");
        assert_eq!(play_all[3].relative_path, "036_mishary_hafs.mp3");
        assert_eq!(
            play_all[3].resolved_local_path,
            "/app/Documents/036_mishary_hafs.mp3"
        );
        // @ai-end

        // Reciter Play All sorts ascending by surah.
        let rec_all = build_reciter_downloads_play_all_queue(&downloads, "mishary", docs);
        let rec_surahs: Vec<u16> = rec_all.iter().map(|i| i.surah_number).collect();
        assert_eq!(rec_surahs, vec![1, 18, 36]);

        // Tapping surah 18 inside ReciterDownloadsList rotates [18, 36, 1].
        let rotated =
            build_reciter_downloads_queue_from_track(&downloads, "mishary", 18, "hafs", docs);
        let rot_surahs: Vec<u16> = rotated.iter().map(|i| i.surah_number).collect();
        assert_eq!(rot_surahs, vec![18, 36, 1]);

        // Deterministic Shuffle All is a full permutation of matching tracks.
        let shuf1 = build_downloads_shuffle_queue(&downloads, None, docs, 42);
        let shuf2 = build_downloads_shuffle_queue(&downloads, None, docs, 42);
        assert_eq!(shuf1, shuf2);
        assert_eq!(shuf1.len(), 4);
        let mut keys: Vec<(String, u16)> = shuf1
            .iter()
            .map(|i| (i.reciter_id.clone(), i.surah_number))
            .collect();
        keys.sort();
        assert_eq!(
            keys,
            vec![
                ("husary".to_owned(), 1),
                ("mishary".to_owned(), 1),
                ("mishary".to_owned(), 18),
                ("mishary".to_owned(), 36),
            ]
        );
    }

    #[test]
    fn per_track_per_reciter_and_clear_all_delete_plans_and_execution() {
        let docs = make_temp_dir("delete");
        std::fs::write(docs.join("001_mishary_hafs.mp3"), vec![1u8; 500]).expect("write 1");
        std::fs::write(docs.join("018_mishary_hafs.mp3"), vec![2u8; 800]).expect("write 18");
        std::fs::write(docs.join("018_mishary_hafs.mp3.part"), vec![3u8; 50]).expect("write part");
        std::fs::write(docs.join("001_husary_hafs.mp3"), vec![4u8; 1000]).expect("write husary");

        let downloads = vec![
            dl("mishary", "hafs", 1, "001_mishary_hafs.mp3", 500, 100),
            dl("mishary", "hafs", 18, "018_mishary_hafs.mp3", 0, 200), // legacy 0 size falls back to stat!
            dl("husary", "hafs", 1, "001_husary_hafs.mp3", 1000, 300),
        ];

        // Downloads storage accounting sums explicit size + disk fallback for 0-byte rows.
        assert_eq!(compute_downloads_storage_bytes(&downloads, &docs), 2_300);

        // Per-track delete removes only surah 18 + its lingering .part file.
        let single_plan = plan_delete_download_track(&downloads, "mishary", 18, "hafs", &docs);
        assert_eq!(single_plan.records_to_remove.len(), 1);
        assert_eq!(single_plan.paths_to_delete.len(), 2);
        assert_eq!(single_plan.reclaimed_bytes, 800);
        let single_rep = execute_download_delete_plan(&single_plan);
        assert_eq!(single_rep.deleted_files, 2);
        assert!(single_rep.errors.is_empty());
        assert!(!docs.join("018_mishary_hafs.mp3").exists());
        assert!(!docs.join("018_mishary_hafs.mp3.part").exists());
        assert!(docs.join("001_mishary_hafs.mp3").exists());

        // Per-reciter delete removes remaining mishary files while leaving husary intact.
        let remaining: Vec<DownloadedSurah> = downloads
            .into_iter()
            .filter(|d| !(d.reciter_id == "mishary" && d.surah_number == 18))
            .collect();
        let rec_plan = plan_delete_reciter_downloads(&remaining, "mishary", &docs);
        assert_eq!(rec_plan.records_to_remove.len(), 1);
        let rec_rep = execute_download_delete_plan(&rec_plan);
        assert_eq!(rec_rep.deleted_files, 1);
        assert!(!docs.join("001_mishary_hafs.mp3").exists());
        assert!(docs.join("001_husary_hafs.mp3").exists());

        // Clear all deletes husary too.
        let all_plan = plan_delete_all_downloads(&remaining[1..], &docs);
        let all_rep = execute_download_delete_plan(&all_plan);
        assert_eq!(all_rep.deleted_files, 1);
        assert!(!docs.join("001_husary_hafs.mp3").exists());

        let _ = std::fs::remove_dir_all(&docs);
    }

    #[test]
    fn legacy_rewayat_playback_matching_and_tracking_id() {
        let legacy = dl("mishary", "", 1, "001_mishary.mp3", 500, 100);
        assert!(download_matches_for_playback(
            &legacy,
            "mishary",
            1,
            "rw-1",
            Some("rw-1")
        ));
        assert!(!download_matches_for_playback(
            &legacy,
            "mishary",
            1,
            "rw-2",
            Some("rw-1")
        ));
        assert_eq!(
            download_tracking_id("mishary", 1, Some("hafs")),
            "mishary-1-hafs"
        );
        assert_eq!(download_tracking_id("mishary", 1, None), "mishary-1");
    }

    #[test]
    fn cache_storage_and_clear_protect_in_use_entries_and_storage_bar_min_sliver() {
        let cache = make_temp_dir("cache");
        for protected in PROTECTED_CACHE_ENTRIES {
            let sub = cache.join(protected);
            std::fs::create_dir_all(&sub).expect("mkdir protected");
            std::fs::write(sub.join("keep.bin"), vec![9u8; 4096]).expect("write keep");
        }
        let images = cache.join("image-cache");
        std::fs::create_dir_all(&images).expect("mkdir images");
        std::fs::write(images.join("a.png"), vec![1u8; 1024]).expect("write img");
        std::fs::write(cache.join("temp.dat"), vec![2u8; 512]).expect("write temp");

        assert_eq!(compute_cache_storage_bytes(&cache), 1536);
        let reclaimed = clear_cache_directory_safe(&cache).expect("clear cache");
        assert_eq!(reclaimed, 1536);
        assert_eq!(compute_cache_storage_bytes(&cache), 0);
        for protected in PROTECTED_CACHE_ENTRIES {
            assert!(
                cache.join(protected).join("keep.bin").is_file(),
                "protected cache entry '{protected}' must never be deleted"
            );
        }

        // 2% minimum visible sliver clamp matching storage.tsx:153-196
        let segs = compute_storage_bar_segments(&StorageUsageBreakdown {
            downloads_bytes: 1_000_000, // ~0.001% -> clamped to 2%
            uploads_bytes: 500_000,     // ~0.0005% -> clamped to 2%
            cache_bytes: 0,             // 0% stays 0%
            device_total_bytes: 100_000_000_000,
            device_free_bytes: 40_000_000_000, // 40%
            other_apps_bytes: 59_998_500_000,  // gives up sliver room -> 56%
        });
        assert!((segs.downloads_pct - 2.0).abs() < 1e-6);
        assert!((segs.uploads_pct - 2.0).abs() < 1e-6);
        assert_eq!(segs.cache_pct, 0.0);
        assert!((segs.free_pct - 40.0).abs() < 1e-6);
        assert!((segs.other_apps_pct - 56.0).abs() < 1e-6);
        let sum = segs.other_apps_pct
            + segs.downloads_pct
            + segs.uploads_pct
            + segs.cache_pct
            + segs.free_pct;
        assert!((sum - 100.0).abs() < 1e-6);

        let _ = std::fs::remove_dir_all(&cache);
    }

    #[test]
    fn contract_fixture_matches_downloads_and_storage_constants() {
        let fixture_path = std::env::var("BAYAAN_MIGRATION_DIR")
            .ok()
            .filter(|v| !v.is_empty() && v != "__MISSING__")
            .map(PathBuf::from)
            .or_else(|| {
                PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                    .parent()
                    .and_then(|p| p.parent())
                    .and_then(|p| p.parent())
                    .map(|p| p.join(".bayaan-migration"))
            })
            .map(|r| r.join("m0_baseline/m7_fixtures/collection_share_contract_reference.json"));
        let Some(fixture_path) = fixture_path.filter(|p| p.is_file()) else {
            return;
        };
        let raw = std::fs::read_to_string(&fixture_path).expect("read m7 fixture");
        let v: serde_json::Value = serde_json::from_str(&raw).expect("parse m7 fixture");
        let dl_section = &v["downloads_ui_engine_and_storage"];
        let timing = &dl_section["bulk_download_and_cancellation"]["timing_constants"];
        assert_eq!(
            timing["interDownloadDelayMs"].as_u64(),
            Some(BULK_DOWNLOAD_INTER_DELAY_MS)
        );
        assert_eq!(
            timing["progressThrottleMs"].as_u64(),
            Some(BULK_DOWNLOAD_PROGRESS_THROTTLE_MS)
        );
        assert_eq!(
            timing["cancelPollMs"].as_u64(),
            Some(BULK_DOWNLOAD_CANCEL_POLL_MS)
        );
        assert_eq!(
            dl_section["transfer_and_cancellation_engine"]["store_persistence"]
                ["progress_throttle_ms"]
                .as_u64(),
            Some(DOWNLOAD_STORE_PROGRESS_THROTTLE_MS)
        );

        let bar = dl_section["storage_usage_ui_and_service"]["stacked_bar_segments"]
            .as_array()
            .expect("stacked_bar_segments");
        assert_eq!(bar.len(), 5);
        assert_eq!(bar[0]["color_hex"].as_str(), Some(STORAGE_COLOR_OTHER_APPS));
        assert_eq!(bar[1]["color_hex"].as_str(), Some(STORAGE_COLOR_DOWNLOADS));
        assert_eq!(bar[2]["color_hex"].as_str(), Some(STORAGE_COLOR_UPLOADS));
        assert_eq!(bar[3]["color_hex"].as_str(), Some(STORAGE_COLOR_CACHE));
        assert_eq!(bar[4]["color_hex"].as_str(), Some(STORAGE_COLOR_FREE));
    }

    #[test]
    fn on_completed_concurrent_cancel_after_rename_does_not_resurrect_or_leave_orphan() {
        let dir = std::env::temp_dir().join(format!(
            "bayaan_d2_18_interleaved_after_{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");

        let plan = plan_qcf_font_download(&dir, 42).expect("plan");
        let spec = plan.specs[0].clone();
        let payload = b"verified-qcf-font-payload";
        std::fs::create_dir_all(Path::new(&spec.part_path).parent().expect("parent"))
            .expect("mkdir qcf");
        std::fs::write(&spec.part_path, payload).expect("write part");

        let coord = std::sync::Arc::new(DownloadCoordinator::new());
        coord.enqueue(spec.clone(), 1_000).expect("enqueue");
        coord.mark_started(&spec.task_id, 1_010).expect("start");

        // Reproduce the exact resurrection race:
        // 1. on_completed releases the mutex to run commit_staged_file_atomic (which renames .part -> final_path).
        // 2. While unlocked, another thread calls cancel(&task_id).
        // 3. on_completed re-acquires the mutex and MUST NOT resurrect Completed AND MUST delete final_path.
        let coord_for_cancel = std::sync::Arc::clone(&coord);
        let task_id_for_cancel = spec.task_id.clone();
        let (action, status) = coord
            .on_completed_with_commit(&spec.task_id, 1_100, move |s| {
                let committed = commit_staged_file_atomic(s, Some(payload.len() as u64))?;
                assert!(
                    Path::new(&s.final_path).is_file(),
                    "precondition: rename promoted final_path while coordinator mutex was unlocked"
                );
                let cancelled = coord_for_cancel
                    .cancel(&task_id_for_cancel, 1_050)
                    .expect("concurrent cancel");
                assert_eq!(cancelled.state, DownloadState::Cancelled);
                Ok(committed)
            })
            .expect("on_completed must not error on concurrent cancel");

        assert!(
            matches!(action, DownloadCommitAction::DeleteCorruptAndFail { .. }),
            "cancelled commit must not report CommitAtomicRename, got {action:?}"
        );
        assert_eq!(status.state, DownloadState::Cancelled);
        assert_eq!(
            coord
                .status(&spec.task_id)
                .expect("status")
                .expect("tracked")
                .state,
            DownloadState::Cancelled,
            "cancelled task must never be resurrected to Completed"
        );
        assert!(
            !Path::new(&spec.final_path).exists(),
            "orphan committed file must be removed when cancel raced on_completed"
        );
        assert!(!Path::new(&spec.part_path).exists());

        let _ = std::fs::remove_dir_all(&dir);
    }

    // @ai-start
    #[test]
    fn on_completed_concurrent_pause_or_preemption_keeps_the_file() {
        for (page, preempted) in [(44, false), (45, true)] {
            let dir = make_temp_dir(&format!("pause_verify_{page}"));
            let plan = plan_qcf_font_download(&dir, page).expect("plan");
            let spec = plan.specs[0].clone();
            let payload = b"verified-qcf-font-payload";
            std::fs::create_dir_all(Path::new(&spec.part_path).parent().expect("parent"))
                .expect("mkdir qcf");
            std::fs::write(&spec.part_path, payload).expect("write part");

            let coord = DownloadCoordinator::new();
            coord.enqueue(spec.clone(), 1_000).expect("enqueue");
            coord.mark_started(&spec.task_id, 1_010).expect("start");
            let (action, status) = coord
                .on_completed_with_commit(&spec.task_id, 1_100, |s| {
                    let committed = commit_staged_file_atomic(s, None)?;
                    let paused = coord.pause(&s.task_id, 1_050)?;
                    assert_eq!(paused.state, DownloadState::Verifying);
                    if preempted {
                        // Android requeues a preempted worker, which starts the task again.
                        coord.resume(&s.task_id, 1_060)?;
                        coord.mark_started(&s.task_id, 1_070)?;
                    }
                    Ok(committed)
                })
                .expect("complete");

            assert!(matches!(
                action,
                DownloadCommitAction::CommitAtomicRename { .. }
            ));
            assert_eq!(status.state, DownloadState::Completed);
            assert_eq!(
                std::fs::read(&spec.final_path).expect("final file"),
                payload
            );
            let _ = std::fs::remove_dir_all(&dir);
        }
    }

    #[test]
    fn failed_verification_leaves_a_restarted_transfer_alone() {
        let dir = make_temp_dir("restart_verify");
        let plan = plan_qcf_font_download(&dir, 46).expect("plan");
        let spec = plan.specs[0].clone();
        std::fs::create_dir_all(Path::new(&spec.part_path).parent().expect("parent"))
            .expect("mkdir qcf");
        std::fs::write(&spec.part_path, b"first transfer").expect("write part");

        let coord = DownloadCoordinator::new();
        coord.enqueue(spec.clone(), 1_000).expect("enqueue");
        coord.mark_started(&spec.task_id, 1_010).expect("start");
        let (action, status) = coord
            .on_completed_with_commit(&spec.task_id, 1_100, |s| {
                // The second worker gets HTTP 416 for the full `.part` and deletes it.
                coord.mark_started(&s.task_id, 1_050)?;
                std::fs::remove_file(&s.part_path).expect("reset part");
                let failed = commit_staged_file_atomic(s, None)?;
                std::fs::write(&s.part_path, b"second transfer").expect("write part");
                Ok(failed)
            })
            .expect("first worker");
        assert!(matches!(
            action,
            DownloadCommitAction::DeleteCorruptAndFail { .. }
        ));
        assert_eq!(status.state, DownloadState::Downloading);

        let (_, done) = coord
            .on_completed(&spec.task_id, None, 1_200)
            .expect("second worker");
        assert_eq!(done.state, DownloadState::Completed);
        assert_eq!(
            std::fs::read(&spec.final_path).expect("final file"),
            b"second transfer"
        );
        let _ = std::fs::remove_dir_all(&dir);
    }
    // @ai-end

    #[test]
    fn on_completed_concurrent_cancel_before_rename_keeps_cancelled_and_handles_barrier_race() {
        let dir = std::env::temp_dir().join(format!(
            "bayaan_d2_18_interleaved_before_{}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");

        let plan = plan_qcf_font_download(&dir, 43).expect("plan");
        let spec = plan.specs[0].clone();
        let payload = b"verified-qcf-font-payload-2";
        std::fs::create_dir_all(Path::new(&spec.part_path).parent().expect("parent"))
            .expect("mkdir qcf");
        std::fs::write(&spec.part_path, payload).expect("write part");

        let coord = std::sync::Arc::new(DownloadCoordinator::new());
        coord.enqueue(spec.clone(), 2_000).expect("enqueue");
        coord.mark_started(&spec.task_id, 2_010).expect("start");

        // Two real threads synchronized via barriers: thread 2 cancels while thread 1 is mid-commit.
        let entered_commit = std::sync::Arc::new(std::sync::Barrier::new(2));
        let cancel_done = std::sync::Arc::new(std::sync::Barrier::new(2));

        let c_t2 = std::sync::Arc::clone(&coord);
        let id_t2 = spec.task_id.clone();
        let b1_t2 = std::sync::Arc::clone(&entered_commit);
        let b2_t2 = std::sync::Arc::clone(&cancel_done);
        let cancel_handle = std::thread::spawn(move || {
            b1_t2.wait();
            let st = c_t2.cancel(&id_t2, 2_050).expect("cancel on thread 2");
            assert_eq!(st.state, DownloadState::Cancelled);
            b2_t2.wait();
        });

        let (action, status) = coord
            .on_completed_with_commit(&spec.task_id, 2_100, move |s| {
                entered_commit.wait();
                cancel_done.wait();
                // cancel() already deleted .part while we were unlocked; commit returns DeleteCorruptAndFail.
                commit_staged_file_atomic(s, Some(payload.len() as u64))
            })
            .expect("on_completed must preserve Cancelled");
        cancel_handle.join().expect("join cancel thread");

        assert!(matches!(
            action,
            DownloadCommitAction::DeleteCorruptAndFail { .. }
        ));
        assert_eq!(status.state, DownloadState::Cancelled);
        assert_eq!(
            coord
                .status(&spec.task_id)
                .expect("status")
                .expect("tracked")
                .state,
            DownloadState::Cancelled,
            "cancel racing before rename must NOT overwrite Cancelled with Failed"
        );
        assert!(!Path::new(&spec.final_path).exists());
        assert!(!Path::new(&spec.part_path).exists());

        // Re-enqueue after cancel starts a fresh generation that completes cleanly!
        std::fs::write(&spec.part_path, payload).expect("rewrite part");
        let re = coord.enqueue(spec.clone(), 3_000).expect("re-enqueue");
        assert_eq!(re.state, DownloadState::Pending);
        let (ok_action, ok_status) = coord
            .on_completed(&spec.task_id, Some(payload.len() as u64), 3_100)
            .expect("complete new generation");
        assert!(matches!(
            ok_action,
            DownloadCommitAction::CommitAtomicRename { .. }
        ));
        assert_eq!(ok_status.state, DownloadState::Completed);
        assert!(Path::new(&spec.final_path).is_file());

        let _ = std::fs::remove_dir_all(&dir);
    }
}
