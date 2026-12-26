// @ai-generated
//! Regression tests for the download audit fixes.

use std::path::{Path, PathBuf};

use bayaan_content::{
    DownloadCoordinator, DownloadsListRow, StorageBreakdownPaths, build_downloads_play_all_queue,
    compute_storage_breakdown, downloads_for_reciter_sorted, execute_download_delete_plan,
    find_download_for_playback, group_downloads_for_view, plan_delete_all_downloads,
    plan_delete_reciter_downloads, plan_surah_download, plan_tafseer_chapter_download,
    plan_translation_download, records_with_files_gone,
};
use bayaan_db::DownloadedSurah;
use bayaan_models::{DownloadCommitAction, DownloadRetryDecision, DownloadState};

const ABDULBASIT: &str = "2821b3d7-ef99-49b2-9f45-bac57f8c3235";
const WARSH: &str = "ced5500e-c3c6-4082-8e47-52190b45e711";
const HAFS: &str = "bb419980-eb6d-4c83-bf30-21303d417e9b";

struct TempDir(PathBuf);

impl TempDir {
    fn new(tag: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("bayaan_fix_dl_{tag}_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).expect("mkdir");
        Self(dir)
    }

    fn write(&self, relative: &str, bytes: usize) -> PathBuf {
        let path = self.0.join(relative);
        std::fs::create_dir_all(path.parent().expect("parent")).expect("mkdir");
        std::fs::write(&path, vec![1u8; bytes]).expect("write");
        path
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.0);
    }
}

fn row(reciter: &str, rewayat: &str, surah: u16, path: &str, at_ms: i64) -> DownloadedSurah {
    DownloadedSurah {
        reciter_id: reciter.to_owned(),
        rewayat_id: rewayat.to_owned(),
        surah_number: surah,
        local_path: path.to_owned(),
        file_size_bytes: 500,
        downloaded_at_ms: at_ms,
    }
}

// c11-1, c04-1
#[test]
fn tafseer_plan_asks_for_the_whole_surah_in_one_page() {
    let plan = plan_tafseer_chapter_download(Path::new("/docs"), "16", 2).expect("plan");
    let url = &plan.specs[0].url;
    assert!(url.contains("/tafsirs/16/by_chapter/2?"), "{url}");
    assert!(url.contains("per_page=300"), "{url}");
    // iOS follows further pages by replacing the text `page=1`.
    assert_eq!(url.matches("page=1").count(), 1, "{url}");
}

// c05-1, f22-1
#[test]
fn unkeyed_download_plays_only_for_the_first_catalog_rewayah() {
    let file = format!("016_{ABDULBASIT}.mp3");
    let mut rows = vec![row(ABDULBASIT, "", 16, &file, 1)];
    let find = |rows: &[DownloadedSurah], rewayat: Option<&str>| {
        find_download_for_playback(rows, ABDULBASIT, 16, rewayat, Some(WARSH))
            .map(|d| d.rewayat_id.clone())
    };
    assert_eq!(find(&rows, Some(HAFS)), None);
    assert_eq!(find(&rows, Some(WARSH)).as_deref(), Some(""));
    assert_eq!(find(&rows, None).as_deref(), Some(""));

    // A row recorded for the requested rewayah wins over the unkeyed one listed before it.
    rows.push(row(ABDULBASIT, HAFS, 16, "016_hafs.mp3", 2));
    rows.push(row(ABDULBASIT, WARSH, 16, "016_warsh.mp3", 3));
    assert_eq!(find(&rows, Some(HAFS)).as_deref(), Some(HAFS));
    assert_eq!(find(&rows, Some(WARSH)).as_deref(), Some(WARSH));
    // With no rewayah asked for, only a download recorded without one plays.
    assert_eq!(find(&rows[1..], None), None);
}

// f26-1, f22-7
#[test]
fn merged_reciter_download_is_found_by_its_stored_name() {
    let old_id = "37761060-bd83-4b46-8fec-e71627eb0531";
    let new_id = "b5312425-cc6b-4e53-b862-5b389c5dea94";
    let file = format!("001_{old_id}_rw-hadr.mp3");
    let rows = [row(new_id, "rw-hadr", 1, &file, 1)];
    for id in [new_id, old_id] {
        let found = find_download_for_playback(&rows, id, 1, Some("rw-hadr"), None);
        assert_eq!(found.map(|d| d.local_path.as_str()), Some(file.as_str()));
        assert!(find_download_for_playback(&rows, id, 2, Some("rw-hadr"), None).is_none());
    }
}

// c04-3, c05-3
#[test]
fn orphan_sweep_keeps_background_session_files_while_a_transfer_is_unfinished() {
    let docs = TempDir::new("sweep_docs");
    let caches = TempDir::new("sweep_caches");
    let live = caches.write(
        "com.apple.nsurlsessiond/Downloads/com.bayaan.app/CFNetworkDownload_live.tmp",
        10,
    );
    let stale = docs.write("018_x_y.mp3.part", 10);

    let coord = DownloadCoordinator::new();
    let plan = plan_surah_download(&docs.0, "https://s.test/a", "r1", Some("w1"), 1).expect("plan");
    let id = plan.specs[0].task_id.clone();
    let swept = || {
        let sweep = coord
            .plan_orphan_sweep(&docs.0, Some(&caches.0))
            .expect("sweep");
        let has = |p: &Path| {
            sweep
                .paths_to_delete
                .contains(&p.to_string_lossy().into_owned())
        };
        (has(&live), has(&stale))
    };

    coord.enqueue_plan(&plan, 1).expect("enqueue");
    coord.mark_started(&id, 2).expect("start");
    assert_eq!(swept(), (false, true));
    coord.pause(&id, 3).expect("pause");
    assert_eq!(swept(), (false, true));
    coord.cancel(&id, 4).expect("cancel");
    assert_eq!(swept(), (true, true));
}

// c04-4, and-075+1
#[test]
fn import_failure_after_commit_marks_the_task_failed() {
    let docs = TempDir::new("import");
    let plan = plan_translation_download(&docs.0, "en.sahih").expect("plan");
    let spec = &plan.specs[0];
    let id = spec.task_id.as_str();
    let coord = DownloadCoordinator::new();
    coord.enqueue(spec.clone(), 1).expect("enqueue");
    coord.mark_started(id, 2).expect("start");
    docs.write(&format!("{}.part", spec.relative_path), 20);
    let (action, done) = coord.on_completed(id, None, 3).expect("complete");
    assert!(matches!(
        action,
        DownloadCommitAction::CommitAtomicRename { .. }
    ));
    assert_eq!(done.state, DownloadState::Completed);

    // A late transfer error does not undo a finished download.
    let (_, late) = coord
        .on_failed(id, Some(503), "network_io", "late", 4)
        .expect("late failure");
    assert_eq!(late.state, DownloadState::Completed);

    let (decision, failed) = coord
        .on_failed(id, Some(422), "import_failed", "bad json", 5)
        .expect("import failure");
    assert_eq!(
        decision,
        DownloadRetryDecision::GiveUp {
            reason: "bad json".to_owned()
        }
    );
    assert_eq!(failed.state, DownloadState::Failed);
    assert_eq!(failed.error_code.as_deref(), Some("import_failed"));
    assert_eq!(failed.error_message.as_deref(), Some("bad json"));

    // The user can download it again; a cancelled task stays cancelled.
    let again = coord.enqueue(spec.clone(), 6).expect("enqueue again");
    assert_eq!(again.state, DownloadState::Pending);
    coord.cancel(id, 7).expect("cancel");
    let (_, cancelled) = coord
        .on_failed(id, Some(422), "import_failed", "bad json", 8)
        .expect("failure after cancel");
    assert_eq!(cancelled.state, DownloadState::Cancelled);
}

// c04-5
#[test]
fn commit_io_error_can_be_paused_resumed_and_retried() {
    let docs = TempDir::new("commit_error");
    let plan = plan_translation_download(&docs.0, "en.sahih").expect("plan");
    let spec = &plan.specs[0];
    let id = spec.task_id.as_str();
    // A file cannot be renamed onto a directory that is not empty.
    let blocker = docs.write(&format!("{}/blocker", spec.relative_path), 1);
    docs.write(&format!("{}.part", spec.relative_path), 20);
    let coord = DownloadCoordinator::new();
    coord.enqueue(spec.clone(), 1).expect("enqueue");
    coord.mark_started(id, 2).expect("start");
    assert!(coord.on_completed(id, None, 3).is_err());

    // Android reports nothing more, so pause and resume have to free the task.
    assert_eq!(
        coord.pause(id, 4).expect("pause").state,
        DownloadState::Paused
    );
    assert_eq!(
        coord.resume(id, 5).expect("resume").state,
        DownloadState::Pending
    );

    // iOS reports the error and gets a retry.
    coord.mark_started(id, 6).expect("start again");
    assert!(coord.on_completed(id, None, 7).is_err());
    let (decision, status) = coord
        .on_failed(id, None, "io_commit", "rename failed", 8)
        .expect("report");
    assert!(matches!(decision, DownloadRetryDecision::Retry { .. }));
    assert_eq!(status.state, DownloadState::Pending);

    std::fs::remove_dir_all(blocker.parent().expect("parent")).expect("unblock");
    coord.mark_started(id, 9).expect("retry");
    let (_, done) = coord.on_completed(id, None, 10).expect("complete");
    assert_eq!(done.state, DownloadState::Completed);
}

// c04-6
#[test]
fn pause_and_resume_do_not_use_up_retry_attempts() {
    let plan = plan_translation_download(Path::new("/docs"), "en.sahih").expect("plan");
    let id = plan.specs[0].task_id.as_str();
    let coord = DownloadCoordinator::new();
    coord.enqueue_plan(&plan, 1).expect("enqueue");
    coord.mark_started(id, 2).expect("start");
    for t in 0..3 {
        coord.pause(id, 10 + t).expect("pause");
        coord.resume(id, 20 + t).expect("resume");
        coord.mark_started(id, 30 + t).expect("start again");
    }
    let (decision, status) = coord
        .on_failed(id, None, "network_io", "drop", 40)
        .expect("fail");
    assert_eq!(
        decision,
        DownloadRetryDecision::Retry {
            delay_ms: 1_000,
            next_attempt: 2
        }
    );
    assert_eq!(status.state, DownloadState::Pending);
}

// c05-2
#[test]
fn remove_all_also_deletes_unrecorded_surah_files() {
    let docs = TempDir::new("remove_all");
    let recorded = docs.write("001_mishary_hafs.mp3", 500);
    let unrecorded = docs.write("002_mishary_hafs.mp3", 900);
    let others = [
        docs.write("my_song.mp3", 40),
        docs.write("115_not_a_surah.mp3", 30),
        docs.write("0022_long.mp3", 20),
        docs.write("003_.mp3", 10),
        docs.write("user-recitations/003_x.mp3", 50),
    ];
    let rows = [row("mishary", "hafs", 1, "001_mishary_hafs.mp3", 1)];
    let as_string = |p: &PathBuf| p.to_string_lossy().into_owned();

    let reciter_plan = plan_delete_reciter_downloads(&rows, "mishary", &docs.0);
    assert_eq!(reciter_plan.paths_to_delete, [as_string(&recorded)]);

    let plan = plan_delete_all_downloads(&rows, &docs.0);
    assert_eq!(plan.records_to_remove.len(), 1);
    assert_eq!(
        plan.paths_to_delete,
        [as_string(&recorded), as_string(&unrecorded)]
    );
    assert_eq!(plan.reclaimed_bytes, 1_400);
    assert_eq!(
        plan_delete_all_downloads(&[], &docs.0)
            .paths_to_delete
            .len(),
        2
    );

    assert!(execute_download_delete_plan(&plan).errors.is_empty());
    assert!(others.iter().all(|p| p.is_file()));
    let left = compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: &docs.0,
        sqlite_dir: None,
        caches_dir: None,
        bundled_assets_dir: None,
    });
    assert_eq!(left.surah_audio_bytes, 100);
}

// c05-4
#[test]
fn downloads_list_and_play_all_run_oldest_first() {
    // The order UserDb::list_downloaded_surahs returns: newest first.
    let rows = [
        row("b", "h", 3, "003_b_h.mp3", 300),
        row("a", "h", 2, "002_a_h.mp3", 200),
        row("c", "h", 1, "001_c_h.mp3", 100),
    ];
    let queue = |rows: &[DownloadedSurah]| -> Vec<u16> {
        build_downloads_play_all_queue(rows, Path::new("/docs"))
            .iter()
            .map(|i| i.surah_number)
            .collect()
    };
    assert_eq!(queue(&rows), [1, 2, 3]);
    let reciters: Vec<String> = group_downloads_for_view(&rows)
        .into_iter()
        .map(|r| match r {
            DownloadsListRow::SingleTrack { reciter_id, .. } => reciter_id,
            DownloadsListRow::ReciterGroup(g) => g.reciter_id,
        })
        .collect();
    assert_eq!(reciters, ["c", "a", "b"]);

    let same_time = [
        row("a", "h", 9, "009_a_h.mp3", 100),
        row("a", "h", 4, "004_a_h.mp3", 100),
    ];
    assert_eq!(queue(&same_time), [4, 9]);
}

#[test]
fn recordings_of_one_surah_keep_their_download_order() {
    let rows = [
        row("a", "z-first", 1, "001_a_z.mp3", 100),
        row("a", "b-second", 1, "001_a_b.mp3", 200),
    ];
    let order: Vec<String> = downloads_for_reciter_sorted(&rows, "a")
        .into_iter()
        .map(|d| d.rewayat_id)
        .collect();
    assert_eq!(order, ["z-first", "b-second"]);
}

#[test]
fn only_records_without_a_file_lose_their_row_after_a_failed_delete() {
    let docs = TempDir::new("rows_gone");
    docs.write("001_a_h.mp3", 4);
    let rows = [
        row("a", "h", 1, "001_a_h.mp3", 100),
        row("a", "h", 2, "002_a_h.mp3", 200),
    ];
    let gone: Vec<u16> = records_with_files_gone(&rows, &docs.0)
        .iter()
        .map(|d| d.surah_number)
        .collect();
    assert_eq!(gone, [2]);
}

#[test]
fn a_failure_after_a_successful_answer_is_retried() {
    let docs = TempDir::new("retry_2xx");
    let plan = plan_translation_download(&docs.0, "en.sahih").expect("plan");
    let spec = &plan.specs[0];
    let id = spec.task_id.as_str();
    let coord = DownloadCoordinator::new();
    coord.enqueue(spec.clone(), 0).expect("enqueue");
    coord.mark_started(id, 1).expect("start");
    let (decision, _) = coord
        .on_failed(id, Some(200), "network_io", "connection lost", 2)
        .expect("failed");
    assert!(
        matches!(decision, DownloadRetryDecision::Retry { .. }),
        "{decision:?}"
    );
}
