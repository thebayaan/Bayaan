//! Comprehensive M7 integration tests verifying:
//! - Strict flat Bookmarks (ZERO bookmark folders in production queries/models)
//! - 5-color Highlights & atomic `apply_annotation_changes` transactions
//! - Multi-verse Notes (CSV `verse_keys`, multiple notes per verse, legacy UNIQUE rebuild)
//! - Favorite Reciters & Loved Surahs (strict upload isolation)
//! - User Playlists (CRUD, 12 colors, 50-char limit, duplicate prevention, exact reorder, cascade)
//! - Saved Adhkar & daily Tasbeeh counts/streaks
//! - Search History (scoped queries + typed `RecentSearchItem` for M5)
//! - Uploaded Audio (`uploads.db` parity, organize, cascade, ShareExtension handoff, orphan detection)
//! - Downloaded Surahs per-reciter & clear-all removal + 7-category `CollectionCounts`
//! - Authoritative fixture verification against `.bayaan-migration/m0_baseline/m7_fixtures`

mod annotations;
mod library;
mod uploads;

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::rn_annotations::{
    ALL_CANONICAL_REWAYAH_SLUGS, REWAYAH_PERSISTED_ID_MIGRATIONS, RN_ANNOTATIONS_TABLES,
    RN_BOOKMARK_TINT_RGBA, RN_HIGHLIGHT_COLORS, RnAnnotationChanges, RnAnnotationsDb,
    RnBookmarkInsert, RnHighlightUpsert, canonicalize_persisted_rewayah_id,
    normalize_rn_highlight_color,
};
use bayaan_db::user_v2::{
    AnnotatedHighlight, AnnotationBatchBookmark, AnnotationBatchChanges, AnnotationBatchHighlight,
    BOOKMARK_HIGHLIGHT_COLOR_RGBA, CollectionCounts, CustomReciter, FieldPatch, FlatBookmark,
    HighlightColor, ListeningHistoryEntry, MultiVerseNote, PLAYLIST_MAX_NAME_LENGTH,
    PLAYLIST_PREDEFINED_COLORS, PlaylistTrack, RECENT_SEARCH_ITEMS_MAX, RecentSearchItem,
    RecentSearchItemKind, SHARE_EXTENSION_APP_GROUP, SHARE_EXTENSION_DEFAULTS_KEY,
    SHARE_EXTENSION_MAX_FILES, SHARE_EXTENSION_URL_SCHEME, ShareExtensionPostImportAction,
    UPLOAD_ALLOWED_MIME_TYPES, UPLOAD_LARGE_FILE_WARNING_BYTES, UPLOAD_ORPHAN_CHECK_DELAY_MS,
    UPLOAD_ORPHAN_CHECK_INTERVAL_MS, UPLOAD_ORPHAN_CHECK_META_KEY, UPLOAD_OTHER_TITLE_MAX_LEN,
    UPLOAD_STYLE_OPTIONS, UPLOADS_SUBDIR, UploadRecordingType, UserUpload, UserUploadCategory,
    UserUploadOrganizeUpdate, UserUploadType, parse_share_extension_handoff_url,
    parse_share_extension_payload, pick_next_playlist_color, share_extension_post_import_action,
    upload_requires_large_file_warning, validate_playlist_name,
};
use bayaan_db::{DownloadedSurah, FavoriteReciter, FavoriteSurah, UserDb, UserPlaylist};
use bayaan_models::{BayaanError, Bookmark, LocalTimeContext, RewayahId, VerseKey};
use rusqlite::Connection;

fn migration_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_MIGRATION_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(parent_root) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
    {
        let rel = parent_root.join(".bayaan-migration");
        if rel.is_dir() {
            return Some(rel);
        }
    }
    None
}

fn m7_fixtures_dir() -> Option<PathBuf> {
    migration_root()
        .map(|r| r.join("m0_baseline/m7_fixtures"))
        .filter(|p| p.is_dir())
}

static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

fn temp_path(tag: &str) -> PathBuf {
    let n = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    std::env::temp_dir().join(format!("bayaan_m7_{tag}_{}_{n}", std::process::id()))
}

fn cleanup_db(path: &Path) {
    let _ = std::fs::remove_file(path);
    let _ = std::fs::remove_file(format!("{}-wal", path.display()));
    let _ = std::fs::remove_file(format!("{}-shm", path.display()));
}

fn load_m7_contract_fixture(fixture_dir: &Path) -> serde_json::Value {
    let path = fixture_dir.join("collection_share_contract_reference.json");
    let raw = std::fs::read_to_string(&path)
        .unwrap_or_else(|e| panic!("failed to read M7 fixture '{}': {e}", path.display()));
    serde_json::from_str(&raw).expect("valid M7 contract JSON")
}
