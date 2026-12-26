//! The Downloads screen: grouping downloaded surahs, building play queues and planning deletes.

use std::collections::{HashMap, HashSet};
use std::path::Path;

use bayaan_db::DownloadedSurah;
use serde::{Deserialize, Serialize};

use super::paths::path_to_string;
use super::{part_staging_path, resolve_documents_relative_path};
use crate::reciters::canonical_reciter_id;

// ── M7 Downloads View Grouping, Queue Building, Delete Planning & Storage Accounting ──

/// Sequential bulk download inter-file delay (`bulkDownloadSurahs.ts::interDownloadDelayMs`).
pub const BULK_DOWNLOAD_INTER_DELAY_MS: u64 = 100;

/// Bulk download progress UI throttle (`bulkDownloadSurahs.ts::progressThrottleMs`).
pub const BULK_DOWNLOAD_PROGRESS_THROTTLE_MS: u64 = 300;

/// Mid-file cancellation polling cadence (`bulkDownloadSurahs.ts::cancelPollMs`).
pub const BULK_DOWNLOAD_CANCEL_POLL_MS: u64 = 250;

/// Download store progress persistence throttle (`downloadStore.ts`).
pub const DOWNLOAD_STORE_PROGRESS_THROTTLE_MS: u64 = 150;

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

pub(super) fn effective_download_file_bytes(rec: &DownloadedSurah, resolved_path: &Path) -> u64 {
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
