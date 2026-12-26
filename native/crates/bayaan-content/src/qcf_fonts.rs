//! QCF V4 (1440 / 1441H print) on-demand per-page font manager built on
//! [`crate::downloads`] (ADR-004 / ADR-009 / `QCFFontLoader.ts` 1:1 parity).
//!
//! Responsibilities owned in pure Rust (100% Android & iOS portable):
//! - Remote CDN URL resolution:
//!   `https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p{page}.ttf`
//! - Atomic `.part` staging -> exact local cache path:
//!   `{documents_dir}/qcf-fonts/p{page}-v4.ttf` (`QCFFontLoader.ts:169`)
//! - Legacy QCF V2 font cleanup planner & sweeper matching `^QCF2\d{3}\.ttf(\.download)?$`
//! - Bounded **24-typeface LRU** tracker across `v4`, `v4-dark`, and `v4-mono` variants
//! - Page readiness queries, neighbor prefetch planning, and cache telemetry

use std::fs;
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult, DownloadPlan};
use serde::{Deserialize, Serialize};

use crate::downloads::{
    QCF_TOTAL_PAGES, QCF_V4_CDN_BASE, QCF_V4_LEGACY_CLEANUP_PATTERN, QCF_V4_LOCAL_SUBDIR,
    commit_staged_file_atomic, is_legacy_qcf_font_filename, part_staging_path, plan_qcf_font_batch,
    plan_qcf_font_download, qcf_v4_cdn_url, qcf_v4_relative_path,
};

/// Maximum number of active QCF typefaces retained in memory (`QCFFontLoader.ts:30`).
pub const QCF_TYPEFACE_LRU_CAPACITY: usize = 24;

/// Minimum plausible byte size for a valid QCF V4 TrueType page font.
pub const QCF_MIN_VALID_FONT_BYTES: u64 = 12;

/// In-memory QCF V4 typeface variant derived from one downloaded `p{page}-v4.ttf` file.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum QcfFontCacheVariant {
    /// Day Tajweed palette (`"v4"` — raw downloaded file).
    V4,
    /// Night Tajweed palette (`"v4-dark"` — CPAL palette 1 promoted to palette 0).
    V4Dark,
    /// Monochrome outlines (`"v4-mono"` — COLR/CPAL hidden so text color applies).
    V4Mono,
}

impl QcfFontCacheVariant {
    /// Parses a variant string (`"v4"`, `"v4-dark"`, `"v4-mono"`, `"dark"`, `"mono"`).
    pub fn parse(raw: &str) -> Self {
        match raw.trim().to_ascii_lowercase().as_str() {
            "v4-dark" | "dark" => Self::V4Dark,
            "v4-mono" | "mono" => Self::V4Mono,
            _ => Self::V4,
        }
    }

    /// Canonical string identifier matching `QCFFontLoader.ts`.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::V4 => "v4",
            Self::V4Dark => "v4-dark",
            Self::V4Mono => "v4-mono",
        }
    }

    /// Selects the active QCF variant from reader display toggles (`getQCFFontVariant`).
    pub const fn for_display(show_tajweed: bool, is_dark: bool) -> Self {
        if !show_tajweed {
            Self::V4Mono
        } else if is_dark {
            Self::V4Dark
        } else {
            Self::V4
        }
    }
}

/// Unique key identifying one in-memory QCF typeface entry (`"p{page}-{variant}"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct QcfTypefaceKey {
    pub page_number: u16,
    pub variant: QcfFontCacheVariant,
}

impl QcfTypefaceKey {
    /// Formats `"p{page}-{variant}"` matching `qcfFontFamilyForPage` in `QCFFontLoader.ts`.
    pub fn family_name(self) -> String {
        format!("p{}-{}", self.page_number, self.variant.as_str())
    }
}

/// Readiness report for a QCF V4 page font across both the 24-typeface memory LRU and disk.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QcfPageReadiness {
    pub page_number: u16,
    pub variant: QcfFontCacheVariant,
    pub family_name: String,
    /// True if `(page_number, variant)` is currently resident in the 24-typeface LRU.
    pub in_memory_lru: bool,
    /// True if `Documents/qcf-fonts/p{page}-v4.ttf` exists on disk and is non-empty.
    pub on_disk: bool,
    /// Convenience: `in_memory_lru || on_disk` (ready without network access).
    pub is_ready_offline: bool,
    pub local_path: String,
    pub part_path: String,
    pub relative_path: String,
    pub remote_url: String,
    pub file_bytes: u64,
}

/// Telemetry snapshot for [`QcfFontManager`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QcfCacheStats {
    pub loaded_typefaces: usize,
    pub capacity: usize,
    pub hits: u64,
    pub misses: u64,
    pub evictions: u64,
    pub estimated_memory_bytes: u64,
    pub downloaded_pages_on_disk: u32,
    pub disk_bytes: u64,
    pub active_families: Vec<String>,
}

/// Plan describing legacy QCF V2 font files (`QCF2\d{3}\.ttf(\.download)?`) eligible for sweep.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QcfLegacyCleanupPlan {
    pub fonts_dir: String,
    pub pattern: String,
    pub legacy_files_to_remove: Vec<String>,
    pub stale_part_files_to_remove: Vec<String>,
    pub reclaimable_bytes: u64,
}

/// Result of executing a legacy QCF V2 font sweep.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QcfLegacyCleanupReport {
    pub removed_legacy_files: u32,
    pub removed_stale_parts: u32,
    pub freed_bytes: u64,
}

/// Validates a QCF page number against the 604-page Madani/1441H bound.
pub fn validate_qcf_page(page_number: u16) -> BayaanResult<()> {
    if page_number == 0 || page_number > QCF_TOTAL_PAGES {
        return Err(BayaanError::InvalidPage {
            page: page_number,
            max_page: QCF_TOTAL_PAGES,
        });
    }
    Ok(())
}

/// Returns the canonical QCF V4 font family identifier (`"p{page}-{variant}"`).
pub fn qcf_font_family_for_page(
    page_number: u16,
    variant: QcfFontCacheVariant,
) -> BayaanResult<String> {
    validate_qcf_page(page_number)?;
    Ok(QcfTypefaceKey {
        page_number,
        variant,
    }
    .family_name())
}

/// Returns `{documents_dir}/qcf-fonts`.
pub fn qcf_fonts_dir(documents_dir: &Path) -> PathBuf {
    documents_dir.join(QCF_V4_LOCAL_SUBDIR)
}

/// Returns the exact local cache path `{documents_dir}/qcf-fonts/p{page}-v4.ttf`
/// matching `origin/develop` `QCFFontLoader.ts:169`.
pub fn qcf_font_path_for_page(documents_dir: &Path, page_number: u16) -> BayaanResult<PathBuf> {
    let rel = qcf_v4_relative_path(page_number)?;
    Ok(documents_dir.join(rel))
}

/// Returns the atomic `.part` staging path `{documents_dir}/qcf-fonts/p{page}-v4.ttf.part`.
pub fn qcf_font_part_path_for_page(
    documents_dir: &Path,
    page_number: u16,
) -> BayaanResult<PathBuf> {
    let final_path = qcf_font_path_for_page(documents_dir, page_number)?;
    Ok(part_staging_path(&final_path))
}

/// Returns true if `Documents/qcf-fonts/p{page}-v4.ttf` exists on disk with valid non-empty size.
pub fn is_qcf_page_ready_on_disk(documents_dir: &Path, page_number: u16) -> BayaanResult<bool> {
    let path = qcf_font_path_for_page(documents_dir, page_number)?;
    Ok(font_file_len(&path) >= QCF_MIN_VALID_FONT_BYTES)
}

/// Builds a single-page QCF V4 [`DownloadPlan`] via [`crate::downloads::plan_qcf_font_download`]:
/// - Remote URL: `https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p{page}.ttf`
/// - Staging `.part`: `{documents_dir}/qcf-fonts/p{page}-v4.ttf.part`
/// - Final atomic target: `{documents_dir}/qcf-fonts/p{page}-v4.ttf`
pub fn plan_qcf_page_download(
    documents_dir: &Path,
    page_number: u16,
) -> BayaanResult<DownloadPlan> {
    plan_qcf_font_download(documents_dir, page_number)
}

/// Builds a deduplicated neighbor prefetch list (in `[page+1, page-1, ...]` order) of QCF pages
/// within `radius` of `page_number` that are NOT yet present on disk.
pub fn plan_qcf_neighbor_prefetch(
    documents_dir: &Path,
    page_number: u16,
    radius: u16,
) -> BayaanResult<Vec<u16>> {
    validate_qcf_page(page_number)?;
    let clamped_radius = radius.clamp(1, 6);
    let mut missing = Vec::new();
    for delta in 1..=clamped_radius {
        if let Some(next) = page_number.checked_add(delta)
            && next <= QCF_TOTAL_PAGES
            && !is_qcf_page_ready_on_disk(documents_dir, next)?
        {
            missing.push(next);
        }
        if let Some(prev) = page_number.checked_sub(delta)
            && prev >= 1
            && !is_qcf_page_ready_on_disk(documents_dir, prev)?
        {
            missing.push(prev);
        }
    }
    Ok(missing)
}

/// Plans a batch download for all missing neighbor pages around `page_number`, or `Ok(None)`
/// when every neighbor within `radius` is already cached on disk.
pub fn plan_qcf_neighbor_download_batch(
    documents_dir: &Path,
    page_number: u16,
    radius: u16,
) -> BayaanResult<Option<DownloadPlan>> {
    let missing = plan_qcf_neighbor_prefetch(documents_dir, page_number, radius)?;
    if missing.is_empty() {
        return Ok(None);
    }
    Ok(Some(plan_qcf_font_batch(documents_dir, &missing)?))
}

/// Scans `{documents_dir}/qcf-fonts/` for legacy QCF V2 files (`QCF2\d{3}\.ttf(\.download)?`)
/// and stale `.part`/`.download` staging files without touching any valid `p{page}-v4.ttf` font.
///
/// A `p{page}-v4.ttf.part` is kept: that page may be downloading or resuming right now, and
/// removing its file would fail the download. The next download of the page reuses it.
pub fn plan_legacy_qcf_cleanup(documents_dir: &Path) -> QcfLegacyCleanupPlan {
    let fonts_dir = qcf_fonts_dir(documents_dir);
    let mut legacy_files_to_remove = Vec::new();
    let mut stale_part_files_to_remove = Vec::new();
    let mut reclaimable_bytes = 0u64;

    if let Ok(entries) = fs::read_dir(&fonts_dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
                continue;
            };
            if name
                .strip_suffix(".part")
                .is_some_and(is_v4_page_font_filename)
            {
                continue;
            }
            let len = font_file_len(&path);
            if is_legacy_qcf_font_filename(name) {
                reclaimable_bytes = reclaimable_bytes.saturating_add(len);
                legacy_files_to_remove.push(path.to_string_lossy().into_owned());
            } else if name.ends_with(".part") || name.ends_with(".download") {
                reclaimable_bytes = reclaimable_bytes.saturating_add(len);
                stale_part_files_to_remove.push(path.to_string_lossy().into_owned());
            }
        }
    }

    legacy_files_to_remove.sort();
    stale_part_files_to_remove.sort();

    QcfLegacyCleanupPlan {
        fonts_dir: fonts_dir.to_string_lossy().into_owned(),
        pattern: QCF_V4_LEGACY_CLEANUP_PATTERN.to_owned(),
        legacy_files_to_remove,
        stale_part_files_to_remove,
        reclaimable_bytes,
    }
}

/// Executes legacy QCF V2 font cleanup (`QCF2\d{3}\.ttf(\.download)?`) inside
/// `{documents_dir}/qcf-fonts/`. Valid `p{page}-v4.ttf` files are strictly preserved.
pub fn sweep_legacy_qcf_fonts(documents_dir: &Path) -> BayaanResult<QcfLegacyCleanupReport> {
    let plan = plan_legacy_qcf_cleanup(documents_dir);
    let mut removed_legacy_files = 0u32;
    let mut removed_stale_parts = 0u32;
    let mut freed_bytes = 0u64;

    for raw_path in &plan.legacy_files_to_remove {
        let p = Path::new(raw_path);
        let len = font_file_len(p);
        if fs::remove_file(p).is_ok() {
            removed_legacy_files = removed_legacy_files.saturating_add(1);
            freed_bytes = freed_bytes.saturating_add(len);
        }
    }
    for raw_path in &plan.stale_part_files_to_remove {
        let p = Path::new(raw_path);
        let len = font_file_len(p);
        if fs::remove_file(p).is_ok() {
            removed_stale_parts = removed_stale_parts.saturating_add(1);
            freed_bytes = freed_bytes.saturating_add(len);
        }
    }

    Ok(QcfLegacyCleanupReport {
        removed_legacy_files,
        removed_stale_parts,
        freed_bytes,
    })
}

/// Validates that a staged `.part` file starts with a plausible TrueType/OpenType sfnt header
/// (`0x00010000`, `"OTTO"`, or `"true"`) and atomically renames `p{page}-v4.ttf.part` ->
/// `Documents/qcf-fonts/p{page}-v4.ttf`.
pub fn commit_staged_qcf_font(documents_dir: &Path, page_number: u16) -> BayaanResult<PathBuf> {
    let final_path = qcf_font_path_for_page(documents_dir, page_number)?;
    let part_path = part_staging_path(&final_path);

    let header = fs::read(&part_path).map_err(|e| BayaanError::IoError {
        message: format!(
            "failed to read staged QCF font '{}': {e}",
            part_path.display()
        ),
    })?;
    if !is_plausible_sfnt_font(&header) {
        let _ = fs::remove_file(&part_path);
        return Err(BayaanError::IoError {
            message: format!(
                "staged QCF font for page {page_number} is corrupt (len={}, invalid sfnt header)",
                header.len()
            ),
        });
    }

    let plan = plan_qcf_font_download(documents_dir, page_number)?;
    let spec = plan.specs.first().ok_or_else(|| BayaanError::IoError {
        message: format!("empty QCF download plan for page {page_number}"),
    })?;
    commit_staged_file_atomic(spec, None)?;
    Ok(final_path)
}

/// Checks for valid OpenType/TrueType sfnt magic (`0x00010000`, `OTTO`, or `true`) and table directory.
pub fn is_plausible_sfnt_font(bytes: &[u8]) -> bool {
    if bytes.len() < 12 {
        return false;
    }
    let tag = &bytes[0..4];
    let valid_scaler = tag == [0x00, 0x01, 0x00, 0x00] || tag == b"OTTO" || tag == b"true";
    if !valid_scaler {
        return false;
    }
    let num_tables = usize::from(u16::from_be_bytes([bytes[4], bytes[5]]));
    num_tables > 0 && bytes.len() >= 12 + num_tables * 16
}

#[derive(Debug, Clone, Copy)]
struct TypefaceLruEntry {
    key: QcfTypefaceKey,
    byte_size: u64,
}

#[derive(Debug)]
struct QcfFontManagerInner {
    capacity: usize,
    /// Ordered oldest-first (`[0]` = LRU eviction candidate, `[last]` = MRU).
    entries: Vec<TypefaceLruEntry>,
    hits: u64,
    misses: u64,
    evictions: u64,
    legacy_swept: bool,
}

/// Thread-safe pure-Rust QCF V4 font manager tracking the bounded **24-typeface LRU**
/// across `v4`, `v4-dark`, and `v4-mono`, plus disk readiness & legacy `QCF2` sweeps.
pub struct QcfFontManager {
    inner: Mutex<QcfFontManagerInner>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<QcfFontManager>();
};

impl Default for QcfFontManager {
    fn default() -> Self {
        Self::new()
    }
}

impl QcfFontManager {
    /// Creates a QCF V4 font manager with the canonical 24-typeface LRU capacity.
    pub fn new() -> Self {
        Self::with_capacity(QCF_TYPEFACE_LRU_CAPACITY)
    }

    /// Creates a QCF V4 font manager with an explicit LRU capacity (min 1).
    pub fn with_capacity(capacity: usize) -> Self {
        let cap = capacity.max(1);
        Self {
            inner: Mutex::new(QcfFontManagerInner {
                capacity: cap,
                entries: Vec::with_capacity(cap),
                hits: 0,
                misses: 0,
                evictions: 0,
                legacy_swept: false,
            }),
        }
    }

    /// Records that `(page_number, variant)` is loaded in native memory (`CGFont` / `Typeface`),
    /// promoting it to MRU and returning any evicted [`QcfTypefaceKey`] so the platform renderer
    /// can drop its handle deterministically.
    pub fn record_typeface_loaded(
        &self,
        page_number: u16,
        variant: QcfFontCacheVariant,
        byte_size: u64,
    ) -> BayaanResult<Option<QcfTypefaceKey>> {
        validate_qcf_page(page_number)?;
        let key = QcfTypefaceKey {
            page_number,
            variant,
        };
        let mut inner = self.lock()?;
        if let Some(pos) = inner.entries.iter().position(|e| e.key == key) {
            let mut existing = inner.entries.remove(pos);
            existing.byte_size = byte_size;
            inner.entries.push(existing);
            return Ok(None);
        }

        let evicted = if inner.entries.len() >= inner.capacity {
            inner.evictions = inner.evictions.saturating_add(1);
            Some(inner.entries.remove(0).key)
        } else {
            None
        };
        inner.entries.push(TypefaceLruEntry { key, byte_size });
        Ok(evicted)
    }

    /// Marks `(page_number, variant)` as recently used if present in the LRU (`getTypeface`).
    pub fn touch_typeface(
        &self,
        page_number: u16,
        variant: QcfFontCacheVariant,
    ) -> BayaanResult<bool> {
        validate_qcf_page(page_number)?;
        let key = QcfTypefaceKey {
            page_number,
            variant,
        };
        let mut inner = self.lock()?;
        if let Some(pos) = inner.entries.iter().position(|e| e.key == key) {
            let entry = inner.entries.remove(pos);
            inner.entries.push(entry);
            inner.hits = inner.hits.saturating_add(1);
            Ok(true)
        } else {
            inner.misses = inner.misses.saturating_add(1);
            Ok(false)
        }
    }

    /// Peeks whether `(page_number, variant)` is resident in the LRU without changing recency
    /// (`peekTypeface` — safe while rendering).
    pub fn peek_typeface(
        &self,
        page_number: u16,
        variant: QcfFontCacheVariant,
    ) -> BayaanResult<bool> {
        validate_qcf_page(page_number)?;
        let key = QcfTypefaceKey {
            page_number,
            variant,
        };
        let inner = self.lock()?;
        Ok(inner.entries.iter().any(|e| e.key == key))
    }

    /// Queries full readiness of `(page_number, variant)` across memory LRU and
    /// `{documents_dir}/qcf-fonts/p{page}-v4.ttf`.
    pub fn is_qcf_page_ready(
        &self,
        documents_dir: &Path,
        page_number: u16,
        variant: QcfFontCacheVariant,
    ) -> BayaanResult<QcfPageReadiness> {
        validate_qcf_page(page_number)?;
        let in_memory_lru = self.peek_typeface(page_number, variant)?;
        let relative_path = qcf_v4_relative_path(page_number)?;
        let local_path = documents_dir.join(&relative_path);
        let part_path = part_staging_path(&local_path);
        let remote_url = qcf_v4_cdn_url(page_number)?;
        let file_bytes = font_file_len(&local_path);
        let on_disk = file_bytes >= QCF_MIN_VALID_FONT_BYTES;
        let family_name = QcfTypefaceKey {
            page_number,
            variant,
        }
        .family_name();

        Ok(QcfPageReadiness {
            page_number,
            variant,
            family_name,
            in_memory_lru,
            on_disk,
            is_ready_offline: in_memory_lru || on_disk,
            local_path: local_path.to_string_lossy().into_owned(),
            part_path: part_path.to_string_lossy().into_owned(),
            relative_path,
            remote_url,
            file_bytes,
        })
    }

    /// Runs the one-shot legacy `QCF2\d{3}\.ttf(\.download)?` sweep (idempotent; subsequent calls
    /// return a zeroed report unless `force == true`).
    pub fn sweep_legacy_once(
        &self,
        documents_dir: &Path,
        force: bool,
    ) -> BayaanResult<QcfLegacyCleanupReport> {
        {
            let mut inner = self.lock()?;
            if inner.legacy_swept && !force {
                return Ok(QcfLegacyCleanupReport {
                    removed_legacy_files: 0,
                    removed_stale_parts: 0,
                    freed_bytes: 0,
                });
            }
            inner.legacy_swept = true;
        }
        sweep_legacy_qcf_fonts(documents_dir)
    }

    /// Evicts all tracked in-memory typefaces (called on OS memory warnings).
    /// Returns `(evicted_count, freed_bytes_estimate)`.
    pub fn evict_all(&self) -> (usize, u64) {
        let Ok(mut inner) = self.inner.lock() else {
            return (0, 0);
        };
        let count = inner.entries.len();
        let bytes: u64 = inner
            .entries
            .iter()
            .map(|e| e.byte_size)
            .fold(0u64, u64::saturating_add);
        inner.evictions = inner.evictions.saturating_add(count as u64);
        inner.entries.clear();
        (count, bytes)
    }

    /// Returns live LRU + optional on-disk cache telemetry.
    pub fn cache_stats(&self, documents_dir: Option<&Path>) -> BayaanResult<QcfCacheStats> {
        let (loaded_typefaces, capacity, hits, misses, evictions, estimated_memory_bytes, active) = {
            let inner = self.lock()?;
            let mem = inner
                .entries
                .iter()
                .map(|e| e.byte_size)
                .fold(0u64, u64::saturating_add);
            let families = inner
                .entries
                .iter()
                .map(|e| e.key.family_name())
                .collect::<Vec<_>>();
            (
                inner.entries.len(),
                inner.capacity,
                inner.hits,
                inner.misses,
                inner.evictions,
                mem,
                families,
            )
        };

        let (downloaded_pages_on_disk, disk_bytes) = match documents_dir {
            Some(docs) => scan_downloaded_v4_fonts(&qcf_fonts_dir(docs)),
            None => (0, 0),
        };

        Ok(QcfCacheStats {
            loaded_typefaces,
            capacity,
            hits,
            misses,
            evictions,
            estimated_memory_bytes,
            downloaded_pages_on_disk,
            disk_bytes,
            active_families: active,
        })
    }

    fn lock(&self) -> BayaanResult<std::sync::MutexGuard<'_, QcfFontManagerInner>> {
        self.inner.lock().map_err(|_| BayaanError::DatabaseError {
            message: "qcf font manager mutex poisoned".to_owned(),
        })
    }
}

/// Returns the CDN URL base constant for QCF V4 per-page Tajweed fonts.
pub const fn qcf_v4_cdn_base() -> &'static str {
    QCF_V4_CDN_BASE
}

fn font_file_len(path: &Path) -> u64 {
    fs::metadata(path).map_or(0, |m| if m.is_file() { m.len() } else { 0 })
}

fn scan_downloaded_v4_fonts(fonts_dir: &Path) -> (u32, u64) {
    let Ok(entries) = fs::read_dir(fonts_dir) else {
        return (0, 0);
    };
    let mut count = 0u32;
    let mut bytes = 0u64;
    for entry in entries.flatten() {
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
            continue;
        };
        if is_v4_page_font_filename(name) {
            let len = font_file_len(&path);
            if len >= QCF_MIN_VALID_FONT_BYTES {
                count = count.saturating_add(1);
                bytes = bytes.saturating_add(len);
            }
        }
    }
    (count, bytes)
}

/// Matches canonical `p{1..=604}-v4.ttf` filenames inside `Documents/qcf-fonts/`.
pub fn is_v4_page_font_filename(name: &str) -> bool {
    let Some(rest) = name.strip_prefix('p') else {
        return false;
    };
    let Some(digits) = rest.strip_suffix("-v4.ttf") else {
        return false;
    };
    if digits.is_empty() || digits.len() > 3 || !digits.bytes().all(|b| b.is_ascii_digit()) {
        return false;
    }
    digits
        .parse::<u16>()
        .is_ok_and(|p| (1..=QCF_TOTAL_PAGES).contains(&p))
}
