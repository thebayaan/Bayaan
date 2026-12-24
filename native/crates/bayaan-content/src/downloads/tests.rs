//! Unit tests for the Downloads view, delete planning, storage accounting and coordinator races.

use super::*;
use bayaan_db::DownloadedSurah;
use bayaan_models::{DownloadCommitAction, DownloadState};
use std::path::PathBuf;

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
    let rotated = build_reciter_downloads_queue_from_track(&downloads, "mishary", 18, "hafs", docs);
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
        dl_section["transfer_and_cancellation_engine"]["store_persistence"]["progress_throttle_ms"]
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
