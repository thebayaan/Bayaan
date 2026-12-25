//! Comprehensive tests for `UserDb` v2 migrations and user-data APIs.

mod library;
mod recitation_log;

use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::{
    CustomReciter, DownloadPackKind, DownloadPackRecord, DownloadStatus, FlatBookmark,
    HighlightColor, KhatmahPlan, ListeningHistoryEntry, PlaylistTrack, USER_DB_SCHEMA_VERSION,
    UploadRecordingType, UserDb, UserPlaylist, UserUpload, UserUploadCategory, UserUploadType,
};
use bayaan_models::{RewayahId, VerseKey, VerseNote};
use rusqlite::Connection;

static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

fn temp_db_path(tag: &str) -> PathBuf {
    let n = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    std::env::temp_dir().join(format!(
        "bayaan_user_v2_test_{tag}_{}_{n}.db",
        std::process::id()
    ))
}

fn cleanup_db(path: &PathBuf) {
    let _ = std::fs::remove_file(path);
    let _ = std::fs::remove_file(format!("{}-wal", path.display()));
    let _ = std::fs::remove_file(format!("{}-shm", path.display()));
}
