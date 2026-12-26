//! Additive v2 schema types and methods on [`UserDb`].
//!
//! Covers:
//! - 5-color Verse Highlights (`HighlightColor`), extended Notes search, and strict flat Bookmarks
//! - Playlist editing, reordering, and upload-track linking (`user_recitation_id`)
//! - Favorite Reciters, Favorite Surahs / Loved Tracks, and Favorite Adhkar
//! - Daily Tasbih completion counts & streak stats (supporting `<super_id>:<dhikr_id>` keys)
//! - Listening History & resume-last
//! - Listening time per surah and day
//! - Khatmah & Reading Plans (multi-plan, daily targets, reading logs, streaks & stats)
//! - User Audio Uploads & Custom Reciters registry
//! - Generalized Offline Download Registry (`AudioSurah` / `Translation` / `Tafseer` /
//!   `Wbw` / `MushafDb` / `Font` / `Adhkar`) with storage breakdown
//! - Key-value User Preferences store

#[cfg(doc)]
use crate::user::UserDb;

// ── UserDb v2 Methods ───────────────────────────────────────────────────────

mod annotations;
mod bookmarks;
mod downloads;
mod favorites;
mod highlights;
mod khatmah;
mod listening_history;
mod notes;
mod playlists;
mod preferences;
mod recent_reads;
mod schema;
mod search_history;
mod share_extension;
mod surah_listening;
mod tasbih;
mod uploads;

pub use annotations::{
    AnnotationBatchBookmark, AnnotationBatchChanges, AnnotationBatchHighlight, CollectionCounts,
    SurahAnnotationsBundle, UnitAnnotationMarks, validate_hafs_anchor,
};
pub use bookmarks::FlatBookmark;
pub use downloads::{DownloadPackKind, DownloadPackRecord, DownloadStatus, DownloadStorageSummary};
pub use favorites::{FavoriteDhikr, FavoriteSurah, ReciterRemapReport};
pub(crate) use highlights::single_whole_verse_highlight;
pub use highlights::{AnnotatedHighlight, BOOKMARK_HIGHLIGHT_COLOR_RGBA, HighlightColor};
pub use khatmah::{KhatmahDailyLog, KhatmahPlan, KhatmahPlanSummary, ReadingStats};
pub use listening_history::ListeningHistoryEntry;
pub use notes::MultiVerseNote;
pub(crate) use notes::{NOTE_COVERS_VERSE, split_verse_range_tag};
pub use playlists::{
    PLAYLIST_MAX_NAME_LENGTH, PLAYLIST_PREDEFINED_COLORS, PlaylistTrack, pick_next_playlist_color,
    validate_playlist_name,
};
pub use preferences::{
    ANALYTICS_CONSENT_KEY, ANALYTICS_KHATMAH_CURRENT_KEY, CATALOG_LAST_SEEN_VERSION_KEY,
    WHATS_NEW_LAST_SEEN_VERSION_KEY,
};
pub use recent_reads::{RECENT_READS_MAX, RecentRead};
pub(crate) use schema::{ensure_m7_schema, run_v2_migration};
pub use search_history::{
    RECENT_SEARCH_ITEMS_MAX, RecentSearchItem, RecentSearchItemKind, SEARCH_HISTORY_MAX_ITEMS,
    SearchHistoryEntry,
};
pub use share_extension::{
    SHARE_EXTENSION_APP_GROUP, SHARE_EXTENSION_DEFAULTS_KEY, SHARE_EXTENSION_MAX_FILES,
    SHARE_EXTENSION_URL_SCHEME, ShareExtensionHandoff, ShareExtensionHandoffRecord,
    ShareExtensionMediaFile, ShareExtensionPostImportAction, parse_share_extension_handoff_url,
    parse_share_extension_payload, share_extension_post_import_action,
};
pub use surah_listening::SurahPlayDays;
pub(crate) use surah_listening::ensure_surah_listening_schema;
pub use tasbih::{TasbihOp, TasbihProgress, TasbihStats};
pub use uploads::{
    CustomReciter, FieldPatch, UPLOAD_ALLOWED_MIME_TYPES, UPLOAD_LARGE_FILE_WARNING_BYTES,
    UPLOAD_ORPHAN_CHECK_DELAY_MS, UPLOAD_ORPHAN_CHECK_INTERVAL_MS, UPLOAD_ORPHAN_CHECK_META_KEY,
    UPLOAD_OTHER_TITLE_MAX_LEN, UPLOAD_STYLE_OPTIONS, UPLOADS_SUBDIR, UploadDeletionCascadeReport,
    UploadOrphanReport, UploadRecordingType, UserUpload, UserUploadCategory,
    UserUploadOrganizeUpdate, UserUploadType, upload_requires_large_file_warning,
};
