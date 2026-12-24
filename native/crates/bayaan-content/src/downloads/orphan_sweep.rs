//! Planning which stale partial and temporary files the coordinator may safely delete.

use std::collections::HashSet;
use std::path::Path;

use bayaan_models::{BayaanResult, DownloadKind, OrphanSweepPlan};

use super::paths::{
    ExcludedDir, build_excluded_asset_dirs, is_path_in_excluded_dirs, path_to_string,
};
use super::{
    ANDROID_BUNDLED_ASSETS_SUBDIR, CACHES_DOWNLOADS_SUBDIR, DownloadCoordinator,
    IOS_URLSESSION_DOWNLOADS_SUBDIR, PROTECTED_CACHE_ENTRIES, QCF_V4_LOCAL_SUBDIR,
    is_cfnetwork_orphan_filename, is_legacy_qcf_font_filename, is_protected_cache_entry,
};

impl DownloadCoordinator {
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
