//! Synthetic CI-safe integration tests covering every `bayaan-db` adapter with zero external assets.

mod search;
mod timings_and_user_data;
mod words_and_irab;

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::{
    AyahTiming, DownloadedSurah, FavoriteReciter, IrabDb, PASSAGES_ENCODING_DEFLATE_RAW,
    QuranPosting, ReadingProgress, SearchDb, TimestampsDb, USER_DB_SCHEMA_VERSION, UserDb,
    UserPlaylist, UserPlaylistItem, WbwCachedTranslation, WbwDb, WordStudyConnections, WordStudyDb,
    WordStudyPaths, decode_postings, deflate_raw_utf8, encode_postings, find_timing_at_position,
    pack_posting, parse_quran_com_chapter_json, unpack_posting,
};
use bayaan_models::{
    BayaanError, Bookmark, IrabEntryKind, RasmBasis, RasmKind, RewayahId, SearchMatchSpan,
    SearchQuery, SearchQueryKind, VerseHighlight, VerseKey, VerseNote, WordRange,
};
use rusqlite::Connection;

static TEMP_COUNTER: AtomicU64 = AtomicU64::new(0);

fn unique_temp_db(tag: &str) -> PathBuf {
    let n = TEMP_COUNTER.fetch_add(1, Ordering::Relaxed);
    let pid = std::process::id();
    std::env::temp_dir().join(format!("bayaan_db_test_{tag}_{pid}_{n}.db"))
}

fn cleanup_sqlite_files(path: &PathBuf) {
    let _ = std::fs::remove_file(path);
    let _ = std::fs::remove_file(format!("{}-wal", path.display()));
    let _ = std::fs::remove_file(format!("{}-shm", path.display()));
}
