//! Filename matchers, QCF font URLs and local path helpers, and the bundled-asset directories that
//! sweeps and storage accounting must never enter.

use std::path::{Path, PathBuf};

use bayaan_models::{BayaanError, BayaanResult};

use super::{
    ANDROID_BUNDLED_ASSETS_SUBDIR, PROTECTED_CACHE_ENTRIES, QCF_TOTAL_PAGES, QCF_V4_CDN_BASE,
    QCF_V4_LOCAL_SUBDIR,
};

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

pub(super) fn sanitize_path_token(raw: &str) -> BayaanResult<String> {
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

pub(super) fn path_to_string(path: &Path) -> String {
    path.to_string_lossy().into_owned()
}

pub(super) struct ExcludedDir {
    raw: PathBuf,
    canonical: Option<PathBuf>,
}

pub(super) fn build_excluded_asset_dirs(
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

pub(super) fn is_path_in_excluded_dirs(path: &Path, excluded_dirs: &[ExcludedDir]) -> bool {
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
