//! Additive v2 schema types and methods on [`UserDb`].
//!
//! Covers:
//! - 5-color Verse Highlights (`HighlightColor`), extended Notes search, and strict flat Bookmarks
//! - Playlist editing, reordering, and upload-track linking (`user_recitation_id`)
//! - Favorite Reciters, Favorite Surahs / Loved Tracks, and Favorite Adhkar
//! - Daily Tasbih completion counts & streak stats (supporting `<super_id>:<dhikr_id>` keys)
//! - Listening History & resume-last
//! - Khatmah & Reading Plans (multi-plan, daily targets, reading logs, streaks & stats)
//! - User Audio Uploads & Custom Reciters registry
//! - Generalized Offline Download Registry (`AudioSurah` / `Translation` / `Tafseer` /
//!   `Wbw` / `MushafDb` / `Font` / `Adhkar`) with storage breakdown
//! - Key-value User Preferences store

use std::cmp::Reverse;
use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};

use bayaan_models::{
    AdhkarDailyEntry, AdhkarDailySummary, BayaanError, BayaanResult, LocalTimeContext, RewayahId,
    VerseHighlight, VerseKey, VerseNote,
};
use bayaan_quran::{RewayahVerseUnits, StoredVerseRef, VerseUnit};
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

/// Preserved `origin/develop` AsyncStorage slot for M10 migration compatibility only.
pub const ANALYTICS_KHATMAH_CURRENT_KEY: &str = "analytics:khatmah:current";

/// Persisted What's New last-seen version key (`origin/develop`).
pub const WHATS_NEW_LAST_SEEN_VERSION_KEY: &str = "@bayaan_last_seen_version";

/// Persisted analytics consent slot (`origin/develop`, default opt-out = enabled).
pub const ANALYTICS_CONSENT_KEY: &str = "analytics-consent-store";

/// Persisted catalog version poll watermark (`origin/develop`).
pub const CATALOG_LAST_SEEN_VERSION_KEY: &str = "bayaan:lastSeenCatalogVersion";

/// Persistent teal tint for bookmarked verses (`types/verse-annotations.ts::BOOKMARK_HIGHLIGHT_COLOR`),
/// intentionally distinct from the 5 user highlight hues.
pub const BOOKMARK_HIGHLIGHT_COLOR_RGBA: &str = "rgba(64, 190, 190, 0.34)";

/// Maximum character length for a user playlist name (`CreatePlaylistSheet.tsx`).
pub const PLAYLIST_MAX_NAME_LENGTH: usize = 50;

/// Exact 12 predefined playlist colors (`CreatePlaylistSheet.tsx`).
pub const PLAYLIST_PREDEFINED_COLORS: [&str; 12] = [
    "#6366F1", "#8B5CF6", "#EC4899", "#EF4444", "#F97316", "#EAB308", "#22C55E", "#06B6D4",
    "#3B82F6", "#84CC16", "#F59E0B", "#10B981",
];

/// Default maximum scoped search history queries retained per scope.
pub const SEARCH_HISTORY_MAX_ITEMS: usize = 25;

/// Maximum typed recent search items retained (`SearchView.tsx::MAX_RECENT_SEARCHES`).
pub const RECENT_SEARCH_ITEMS_MAX: usize = 10;

/// Maximum recent reading places retained (`mushafSettingsStore.ts::startNewChain`).
pub const RECENT_READS_MAX: usize = 10;

/// Preference holding the recent reading places in RN's format (filled by the RN import).
const RECENT_READS_PREFERENCE_KEY: &str = "mushaf.recentPages";

/// Preference holding RN's `dismissedKey` (`"reciter:surah"`): the catalogue track that was in the
/// player when the user cleared Continue Listening or removed the track's card. Set until another
/// track reports or a new play starts. A JSON list of keys when more than one track was loaded,
/// such as a paused surah under the mushaf player; the engine notes those before it clears.
const DISMISSED_RECITATION_PREFERENCE_KEY: &str = "player.recently_played_dismissed_key";

/// Subdirectory under `Documents/` holding uploaded audio files (`UploadsService.ts`).
pub const UPLOADS_SUBDIR: &str = "user-recitations";

/// Non-blocking large upload warning threshold (100 MiB, `UploadsService.ts`).
pub const UPLOAD_LARGE_FILE_WARNING_BYTES: u64 = 100 * 1024 * 1024;

/// Interval between automatic upload orphan sweeps (7 days, `UploadsService.ts`).
pub const UPLOAD_ORPHAN_CHECK_INTERVAL_MS: i64 = 7 * 24 * 60 * 60 * 1_000;

/// Post-boot delay before running orphan upload cleanup (`UploadsService.ts`).
pub const UPLOAD_ORPHAN_CHECK_DELAY_MS: u64 = 3_000;

/// `user_meta` key storing the Unix-ms timestamp of the last upload orphan check (`UploadsService.ts`).
pub const UPLOAD_ORPHAN_CHECK_META_KEY: &str = "uploads_last_orphan_check";

/// Maximum title length for `"other"` uploaded audio (`OrganizeRecitationSheet.tsx`).
pub const UPLOAD_OTHER_TITLE_MAX_LEN: usize = 100;

/// Allowed audio MIME types in document picker (`utils/importAudio.ts`).
pub const UPLOAD_ALLOWED_MIME_TYPES: [&str; 5] = [
    "audio/mpeg",
    "audio/mp4",
    "audio/x-m4a",
    "audio/wav",
    "audio/aac",
];

/// Canonical recitation styles for uploaded audio (`constants/recitationOptions.ts`).
pub const UPLOAD_STYLE_OPTIONS: [&str; 4] = ["murattal", "mojawwad", "molim", "hadr"];

/// Authoritative iOS ShareExtension App Group (`ios/ShareExtension/ShareViewController.swift`).
pub const SHARE_EXTENSION_APP_GROUP: &str = "group.com.bayaan.app";

/// Shared `UserDefaults` key written by iOS ShareExtension (`ShareViewController.swift`).
pub const SHARE_EXTENSION_DEFAULTS_KEY: &str = "bayaanShareKey";

/// Host app URL scheme opened by iOS ShareExtension (`ShareViewController.swift`).
pub const SHARE_EXTENSION_URL_SCHEME: &str = "bayaan";

/// Maximum files accepted in one ShareExtension handoff (`ShareExtension-Info.plist`).
pub const SHARE_EXTENSION_MAX_FILES: usize = 10;

use crate::rn_annotations::{REWAYAH_PERSISTED_ID_MIGRATIONS, canonicalize_persisted_rewayah_id};
use crate::sqlite::{
    column_exists, i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err,
};
use crate::user::{FavoriteReciter, UserDb, read_highlights_pub, read_notes_pub};
use crate::user_dates::{compute_streaks, parse_ymd, ymd_to_epoch_day};
use crate::user_migrate::{RECITER_MERGES, canonical_reciter_id};

// ── 5-Color Verse Highlights ────────────────────────────────────────────────

/// Five canonical Bayaan verse highlight colors (mirrors `Bayaan/types/verse-annotations.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum HighlightColor {
    Yellow,
    Green,
    Blue,
    Orange,
    Purple,
}

impl HighlightColor {
    /// All 5 highlight palette colors in canonical UI picker order.
    pub const ALL: [Self; 5] = [
        Self::Yellow,
        Self::Green,
        Self::Blue,
        Self::Orange,
        Self::Purple,
    ];

    /// Canonical lowercase color token matching RN v2 (`"yellow" | "green" | ...`).
    pub const fn as_name(self) -> &'static str {
        match self {
            Self::Yellow => "yellow",
            Self::Green => "green",
            Self::Blue => "blue",
            Self::Orange => "orange",
            Self::Purple => "purple",
        }
    }

    /// Canonical 6-digit hex color code stored in `verse_highlights.color_hex`.
    pub const fn hex(self) -> &'static str {
        match self {
            Self::Yellow => "#FFF3B0",
            Self::Green => "#B8F0C0",
            Self::Blue => "#B0D4FF",
            Self::Orange => "#FFD4B0",
            Self::Purple => "#D4B0FF",
        }
    }

    /// Translucent RGBA overlay string matching `HIGHLIGHT_COLORS` in Bayaan RN.
    pub const fn rgba_overlay(self) -> &'static str {
        match self {
            Self::Yellow => "rgba(255, 243, 176, 0.3)",
            Self::Green => "rgba(184, 240, 192, 0.3)",
            Self::Blue => "rgba(176, 212, 255, 0.3)",
            Self::Orange => "rgba(255, 212, 176, 0.3)",
            Self::Purple => "rgba(212, 176, 255, 0.3)",
        }
    }

    /// Parses either a named color token (`"yellow"`) or a canonical hex code (`"#FFF3B0"`).
    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "yellow" | "#fff3b0" => Some(Self::Yellow),
            "green" | "#b8f0c0" => Some(Self::Green),
            "blue" | "#b0d4ff" => Some(Self::Blue),
            "orange" | "#ffd4b0" => Some(Self::Orange),
            "purple" | "#d4b0ff" => Some(Self::Purple),
            _ => None,
        }
    }
}

// ── Strict Flat Bookmarks, Multi-Verse Notes & Atomic Annotation Batches ────

/// Production M7 flat bookmark model (ZERO `folder_id` — strictly flat chronological list
/// matching `origin/develop` `VerseBookmark` in `types/verse-annotations.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FlatBookmark {
    pub id: String,
    /// Hafs storage anchor (`"S:A"` or `"S:A:W"` when a non-Hafs rewayah splits a Hafs verse).
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Production M7 multi-verse note model matching `origin/develop` `VerseNote`
/// (supports multiple notes per verse, multi-verse anchor lists, and `rewayah_id`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MultiVerseNote {
    pub id: String,
    /// Primary Hafs storage anchor (`"S:A"` or `"S:A:W"`).
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub content: String,
    /// All Hafs storage anchors covered by a multi-verse note (empty for single-verse notes).
    pub verse_keys: Vec<String>,
    pub tags: Vec<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Production M7 5-color highlight record anchored by Hafs storage key (`"S:A"` or `"S:A:W"`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotatedHighlight {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: HighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Bookmark insertion descriptor for [`UserDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotationBatchBookmark {
    pub verse_key: String,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
}

/// Highlight upsert descriptor for [`UserDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotationBatchHighlight {
    pub verse_key: String,
    pub color: HighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    /// Optional existing `verse_key` whose `created_at_ms` is preserved on new row creation.
    pub created_at_of: Option<String>,
}

/// Atomic single-transaction batch of bookmark and highlight writes (deletes first, then writes).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnnotationBatchChanges {
    pub remove_bookmarks: Vec<String>,
    pub add_bookmarks: Vec<AnnotationBatchBookmark>,
    pub remove_highlights: Vec<String>,
    pub upsert_highlights: Vec<AnnotationBatchHighlight>,
}

/// All flat bookmarks, multi-verse notes, and 5-color highlights for one surah.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct SurahAnnotationsBundle {
    pub bookmarks: Vec<FlatBookmark>,
    pub notes: Vec<MultiVerseNote>,
    pub highlights: Vec<AnnotatedHighlight>,
}

/// Annotations marking one verse of a shown rewayah ([`UserDb::unit_annotations_for_surah`]).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UnitAnnotationMarks {
    /// `"S:A"` in the shown rewayah's own numbering.
    pub unit_key: String,
    /// `verse_key` of every bookmark row marking the verse.
    pub bookmark_row_keys: Vec<String>,
    /// `verse_key` of every highlight row marking the verse.
    pub highlight_row_keys: Vec<String>,
    /// The colour to show.
    pub highlight_color: Option<HighlightColor>,
    pub note_ids: Vec<String>,
}

/// Exact 7-category Collection home badge counts (`origin/develop`: NO Highlights screen).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct CollectionCounts {
    pub playlists: u32,
    pub favorite_reciters: u32,
    pub downloads: u32,
    pub loved_surahs: u32,
    pub bookmarks: u32,
    pub notes: u32,
    pub uploads: u32,
}

/// Summary of rows updated when remapping a merged reciter ID across all user tables.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterRemapReport {
    pub favorite_reciters_updated: usize,
    pub favorite_surahs_updated: usize,
    pub playlist_items_updated: usize,
    pub user_uploads_updated: usize,
    pub downloaded_surahs_updated: usize,
    pub listening_history_updated: usize,
}

// ── Search History (for M5 Search & Explore) ────────────────────────────────

/// One persisted search query row scoped by surface (`"quran"`, `"adhkar"`, `"reciters"`, etc.).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SearchHistoryEntry {
    pub scope: String,
    pub query: String,
    pub payload_json: Option<String>,
    pub updated_at_ms: i64,
}

/// Typed recent search target matching `SearchView.tsx::RecentSearchItem`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum RecentSearchItemKind {
    Surah,
    Reciter,
    Verse,
}

impl RecentSearchItemKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Surah => "surah",
            Self::Reciter => "reciter",
            Self::Verse => "verse",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "surah" => Some(Self::Surah),
            "reciter" => Some(Self::Reciter),
            "verse" => Some(Self::Verse),
            _ => None,
        }
    }
}

/// Persisted recent search hit (`SearchView.tsx`, capped at [`RECENT_SEARCH_ITEMS_MAX`] = 10).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecentSearchItem {
    pub kind: RecentSearchItemKind,
    /// Surah number string, reciter ID, or Hafs verse key (`"2:255"`).
    pub target_id: String,
    /// Matched Digital Khatt word slot positions (used when `kind == Verse`).
    pub positions: Vec<u32>,
    pub display_label: Option<String>,
    pub payload_json: Option<String>,
    pub timestamp_ms: i64,
}

// ── Upload Organization, Deletion Cascade, Orphan Detection & ShareExtension ─

/// Three-state patch field for partial metadata updates (distinguishes unchanged vs explicit clear).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum FieldPatch<T> {
    #[default]
    Keep,
    Set(T),
    Clear,
}

/// Metadata update payload mirroring `OrganizeRecitationSheet.tsx` & `UploadsDatabaseService.updateTags`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserUploadOrganizeUpdate {
    pub upload_type: FieldPatch<UserUploadType>,
    pub title: FieldPatch<String>,
    pub category: FieldPatch<UserUploadCategory>,
    pub reciter_id: FieldPatch<String>,
    pub custom_reciter_id: FieldPatch<String>,
    pub surah_number: FieldPatch<u16>,
    pub start_verse: FieldPatch<u16>,
    pub end_verse: FieldPatch<u16>,
    pub rewayah: FieldPatch<String>,
    pub style: FieldPatch<String>,
    pub recording_type: FieldPatch<UploadRecordingType>,
    pub duration_ms: FieldPatch<u64>,
    pub is_personal: Option<bool>,
}

/// Summary returned by [`UserDb::delete_user_uploads_cascade`] (`forgetDeletedUploads.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UploadDeletionCascadeReport {
    pub uploads_deleted: usize,
    pub loved_removed: usize,
    pub playlist_items_removed: usize,
    pub listening_history_removed: usize,
    pub file_paths_to_delete: Vec<String>,
}

/// Result of scanning `Documents/user-recitations/` against `user_uploads` (`UploadsService.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UploadOrphanReport {
    /// Absolute file paths on disk not referenced by any `user_uploads` row.
    pub orphan_paths: Vec<String>,
    /// Total bytes reclaimable by deleting `orphan_paths`.
    pub orphan_bytes: u64,
    /// Number of referenced upload files present on disk.
    pub tracked_file_count: usize,
    /// Upload IDs whose referenced audio file is missing on disk.
    pub missing_tracked_ids: Vec<String>,
    /// Total bytes occupied on disk by referenced upload files.
    pub tracked_total_bytes: u64,
}

/// Single media item serialized by iOS ShareExtension (`ShareViewController.swift::SharedMediaFile`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareExtensionMediaFile {
    pub path: String,
    #[serde(default)]
    pub mime_type: Option<String>,
    #[serde(default)]
    pub file_name: Option<String>,
    #[serde(default)]
    pub file_size: Option<u64>,
    #[serde(default)]
    pub duration_ms: Option<u64>,
}

/// Parsed iOS ShareExtension handoff envelope (`group.com.bayaan.app` / `bayaanShareKey`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ShareExtensionHandoff {
    pub app_group_id: String,
    pub defaults_key: String,
    pub nonce: Option<String>,
    pub redirect_type: Option<String>,
    pub audio_files: Vec<ShareExtensionMediaFile>,
    pub skipped_non_audio_count: usize,
}

/// Persisted ShareExtension handoff record stored in `UserDb`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ShareExtensionHandoffRecord {
    pub id: String,
    pub handoff: ShareExtensionHandoff,
    pub received_at_ms: i64,
    pub processed_at_ms: Option<i64>,
}

/// Post-import UX action matching `app/_layout.tsx:400-476`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ShareExtensionPostImportAction {
    /// Single imported audio file -> open `organize-recitation` sheet for `upload_id`.
    OpenOrganizeSheet { upload_id: String },
    /// Multiple imported audio files -> navigate to `/collection/uploads`.
    NavigateToUploadsList { imported_count: usize },
    /// Zero audio files imported.
    None,
}

/// Validates a Hafs storage anchor (`"S:A"` or `"S:A:W"`) and returns `(surah, ayah, optional_word)`.
pub fn validate_hafs_anchor(anchor: &str) -> BayaanResult<(u16, u16, Option<u16>)> {
    let trimmed = anchor.trim();
    let parsed =
        bayaan_quran::parse_anchor_key(trimmed).ok_or_else(|| BayaanError::InvalidVerseKey {
            input: anchor.to_owned(),
        })?;
    let _ = VerseKey::new(parsed.surah, parsed.ayah)?;
    Ok((
        parsed.surah,
        parsed.ayah,
        if parsed.has_word {
            Some(parsed.word)
        } else {
            None
        },
    ))
}

/// Picks the next unused playlist accent color from the 12 canonical `CreatePlaylistSheet.tsx`
/// palette colors (wraps deterministically if all 12 are already in use).
pub fn pick_next_playlist_color(existing_colors: &[&str]) -> &'static str {
    let used: HashSet<String> = existing_colors
        .iter()
        .map(|c| c.trim().to_ascii_uppercase())
        .collect();
    for &color in &PLAYLIST_PREDEFINED_COLORS {
        if !used.contains(&color.to_ascii_uppercase()) {
            return color;
        }
    }
    PLAYLIST_PREDEFINED_COLORS[existing_colors.len() % PLAYLIST_PREDEFINED_COLORS.len()]
}

/// Validates and trims a playlist name against `CreatePlaylistSheet.tsx` (`1..=50` chars).
pub fn validate_playlist_name(name: &str) -> BayaanResult<String> {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "playlist name must be non-empty".to_owned(),
        });
    }
    let char_count = trimmed.chars().count();
    if char_count > PLAYLIST_MAX_NAME_LENGTH {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "playlist name length {char_count} exceeds maximum of {PLAYLIST_MAX_NAME_LENGTH} characters"
            ),
        });
    }
    Ok(trimmed.to_owned())
}

/// Returns `true` when an imported audio file exceeds the 100 MiB soft warning threshold
/// (`UploadsService.ts::LARGE_FILE_WARNING_BYTES`).
pub const fn upload_requires_large_file_warning(file_size_bytes: u64) -> bool {
    file_size_bytes > UPLOAD_LARGE_FILE_WARNING_BYTES
}

/// Parses an iOS ShareExtension handoff URL of the form
/// `bayaan://dataUrl=bayaanShareKey?nonce=<UUID>#<type>` into `(defaults_key, nonce, redirect_type)`.
pub fn parse_share_extension_handoff_url(
    url: &str,
) -> Option<(String, Option<String>, Option<String>)> {
    let trimmed = url.trim();
    let prefix = format!("{SHARE_EXTENSION_URL_SCHEME}://");
    let rest = trimmed.strip_prefix(&prefix)?;
    let (before_hash, redirect_type) = match rest.split_once('#') {
        Some((left, frag)) => (
            left,
            if frag.trim().is_empty() {
                None
            } else {
                Some(frag.trim().to_owned())
            },
        ),
        None => (rest, None),
    };
    let (host_part, query_part) = match before_hash.split_once('?') {
        Some((h, q)) => (h, Some(q)),
        None => (before_hash, None),
    };
    let defaults_key = host_part.strip_prefix("dataUrl=")?.trim();
    if defaults_key.is_empty() {
        return None;
    }
    let nonce = query_part.and_then(|q| {
        q.split('&')
            .filter_map(|pair| pair.split_once('='))
            .find_map(|(k, v)| {
                if k == "nonce" && !v.trim().is_empty() {
                    Some(v.trim().to_owned())
                } else {
                    None
                }
            })
    });
    Some((defaults_key.to_owned(), nonce, redirect_type))
}

/// Parses the JSON array `[SharedMediaFile]` written by `ShareViewController.swift`,
/// filtering strictly to `mimeType.startsWith("audio/")` and capping at [`SHARE_EXTENSION_MAX_FILES`].
pub fn parse_share_extension_payload(
    json: &str,
    handoff_url: Option<&str>,
) -> BayaanResult<ShareExtensionHandoff> {
    let all_files: Vec<ShareExtensionMediaFile> =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("invalid ShareExtension media payload JSON: {e}"),
        })?;
    let (defaults_key, nonce, redirect_type) = handoff_url
        .and_then(parse_share_extension_handoff_url)
        .unwrap_or_else(|| (SHARE_EXTENSION_DEFAULTS_KEY.to_owned(), None, None));

    let mut audio_files = Vec::new();
    let mut skipped_non_audio_count = 0usize;
    for file in all_files {
        let is_audio = file
            .mime_type
            .as_deref()
            .is_some_and(|m| m.trim().to_ascii_lowercase().starts_with("audio/"));
        if is_audio && !file.path.trim().is_empty() {
            if audio_files.len() < SHARE_EXTENSION_MAX_FILES {
                audio_files.push(file);
            }
        } else {
            skipped_non_audio_count += 1;
        }
    }

    Ok(ShareExtensionHandoff {
        app_group_id: SHARE_EXTENSION_APP_GROUP.to_owned(),
        defaults_key,
        nonce,
        redirect_type,
        audio_files,
        skipped_non_audio_count,
    })
}

/// Computes the exact post-import navigation action (`app/_layout.tsx:400-476`).
pub fn share_extension_post_import_action(
    imported_upload_ids: &[String],
) -> ShareExtensionPostImportAction {
    match imported_upload_ids {
        [] => ShareExtensionPostImportAction::None,
        [single] => ShareExtensionPostImportAction::OpenOrganizeSheet {
            upload_id: single.clone(),
        },
        many => ShareExtensionPostImportAction::NavigateToUploadsList {
            imported_count: many.len(),
        },
    }
}

// ── Detailed Playlist Track ─────────────────────────────────────────────────

/// Playlist track including optional user-uploaded recitation linkage (`user_recitation_id`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlaylistTrack {
    pub id: String,
    pub playlist_id: String,
    pub surah_number: u16,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub order_index: u32,
    pub added_at_ms: i64,
}

// ── Favorites (Surahs / Loved Tracks & Adhkar) ──────────────────────────────

/// Favorited surah or loved `(surah, reciter, rewayat)` track (mirrors `lovedStore.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FavoriteSurah {
    pub id: String,
    pub surah_number: u16,
    pub reciter_id: Option<String>,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub created_at_ms: i64,
}

/// Saved / favorited dhikr item (mirrors `AdhkarDatabaseService.ts` `dhikr_favorites`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FavoriteDhikr {
    pub dhikr_id: String,
    pub created_at_ms: i64,
}

// ── Daily Tasbih Progress & Streaks ─────────────────────────────────────────

/// Persisted daily Tasbih repetition counter for one dhikr (or `<super_id>:<dhikr_id>`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TasbihProgress {
    pub dhikr_key: String,
    pub date_ymd: String,
    pub count: u32,
    pub target_count: u32,
    pub completed: bool,
    pub updated_at_ms: i64,
}

/// Aggregated daily & lifetime Tasbih engagement statistics.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct TasbihStats {
    pub today_ymd: String,
    pub today_total_taps: u32,
    pub today_completed_items: u32,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
    pub lifetime_total_taps: u64,
    pub active_days_count: u32,
}

/// Queued resets and taps of one dhikr ([`UserDb::apply_tasbih_ops`]); the reset comes first.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct TasbihOp {
    pub dhikr_key: String,
    pub reset: bool,
    pub increments: u32,
    pub target_count: u32,
}

// ── Recent Reads ────────────────────────────────────────────────────────────

/// One recent reading place in the mushaf (`mushafSettingsStore.ts::RecentRead`, stored as RN does).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecentRead {
    /// `None` only for a place imported without one.
    #[serde(rename = "surahId")]
    pub surah_id: Option<u16>,
    pub page: u16,
    #[serde(rename = "timestamp")]
    pub timestamp_ms: i64,
}

impl RecentRead {
    fn new(surah_id: u16, page: u16, timestamp_ms: i64) -> Self {
        Self {
            surah_id: Some(surah_id),
            page,
            timestamp_ms,
        }
    }
}

// ── Listening History ───────────────────────────────────────────────────────

/// Persisted audio listening entry supporting resume-last across reciters, surahs, and uploads.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ListeningHistoryEntry {
    pub id: String,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    /// Surah number (`1..=114`), or `None` for non-surah user uploads (`"other"`).
    pub surah_number: Option<u16>,
    pub position_ms: u64,
    pub duration_ms: u64,
    pub is_user_upload: bool,
    pub user_recitation_id: Option<String>,
    pub title_override: Option<String>,
    pub artist_override: Option<String>,
    pub play_count: u32,
    pub updated_at_ms: i64,
}

// ── Khatmah & Reading Plans ─────────────────────────────────────────────────

/// Persistent Quran reading plan (Khatmah) with daily target tracking.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct KhatmahPlan {
    pub id: String,
    pub title: String,
    /// 1-based starting page (default `1`).
    pub start_page: u16,
    /// 1-based inclusive target ending page (default `604`).
    pub end_page: u16,
    /// Highest 1-based page reached (0 or `start_page - 1` before reading begins).
    pub current_page: u16,
    /// Planned duration in days (`>= 1`).
    pub target_days: u32,
    /// Plan start date in `YYYY-MM-DD`.
    pub start_date_ymd: String,
    /// Timestamp when the plan was completed (`None` while in progress).
    pub completed_at_ms: Option<i64>,
    pub is_active: bool,
    pub rewayah: RewayahId,
    /// Optional daily reminder time string (e.g. `"06:00"` or `"21:30"`).
    pub reminder_time: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// One daily reading session logged against a [`KhatmahPlan`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct KhatmahDailyLog {
    pub id: String,
    pub plan_id: String,
    pub date_ymd: String,
    pub from_page: u16,
    pub to_page: u16,
    pub pages_read: u16,
    pub duration_ms: u64,
    pub logged_at_ms: i64,
}

/// Computed progress, pace, daily targets, and streaks for one [`KhatmahPlan`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct KhatmahPlanSummary {
    pub plan: KhatmahPlan,
    pub total_pages: u16,
    pub pages_completed: u16,
    pub pages_remaining: u16,
    pub percent_complete: f64,
    pub days_elapsed: u32,
    pub days_remaining: u32,
    /// Baseline daily pages required (`ceil(total_pages / target_days)`).
    pub original_daily_target: u16,
    /// Dynamic daily pages required from today (`ceil(pages_remaining / max(1, days_remaining))`).
    pub adjusted_daily_target: u16,
    pub pages_read_today: u16,
    pub is_on_track: bool,
    pub is_completed: bool,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
}

/// Global Quran reading statistics aggregated across all Khatmah plans & daily logs.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingStats {
    pub total_pages_read: u64,
    pub total_reading_duration_ms: u64,
    pub total_khatmahs_completed: u32,
    pub active_plans_count: u32,
    pub current_streak_days: u32,
    pub longest_streak_days: u32,
    pub pages_read_today: u32,
    pub active_days_count: u32,
}

// ── User Audio Uploads Registry ─────────────────────────────────────────────

/// Upload classification matching `Bayaan/types/uploads.ts`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UserUploadType {
    Surah,
    Other,
}

impl UserUploadType {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Surah => "surah",
            Self::Other => "other",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "surah" => Some(Self::Surah),
            "other" => Some(Self::Other),
            _ => None,
        }
    }
}

/// Category for non-surah uploads (`"dua" | "lecture" | "tafsir" | "other"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UserUploadCategory {
    Dua,
    Lecture,
    Tafsir,
    Other,
}

impl UserUploadCategory {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Dua => "dua",
            Self::Lecture => "lecture",
            Self::Tafsir => "tafsir",
            Self::Other => "other",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "dua" => Some(Self::Dua),
            "lecture" => Some(Self::Lecture),
            "tafsir" => Some(Self::Tafsir),
            "other" => Some(Self::Other),
            _ => None,
        }
    }
}

/// Recording environment classification (`"studio" | "salah"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UploadRecordingType {
    Studio,
    Salah,
}

impl UploadRecordingType {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Studio => "studio",
            Self::Salah => "salah",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "studio" => Some(Self::Studio),
            "salah" => Some(Self::Salah),
            _ => None,
        }
    }
}

/// User-defined custom reciter for personal audio imports (`uploads.db` `custom_reciters`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CustomReciter {
    pub id: String,
    pub name: String,
    pub image_uri: Option<String>,
    pub created_at_ms: i64,
}

/// Imported local audio file metadata (mirrors `UploadedRecitation` in `Bayaan/types/uploads.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserUpload {
    pub id: String,
    pub local_path: String,
    pub original_filename: String,
    pub title: Option<String>,
    pub reciter_id: Option<String>,
    pub custom_reciter_id: Option<String>,
    pub surah_number: Option<u16>,
    pub start_verse: Option<u16>,
    pub end_verse: Option<u16>,
    pub duration_ms: Option<u64>,
    pub upload_type: Option<UserUploadType>,
    pub category: Option<UserUploadCategory>,
    pub rewayah: Option<String>,
    pub style: Option<String>,
    pub recording_type: Option<UploadRecordingType>,
    pub is_personal: bool,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

// ── Offline Download Registry ───────────────────────────────────────────────

/// Asset category stored in the unified offline download registry.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum DownloadPackKind {
    AudioSurah,
    Translation,
    Tafseer,
    Wbw,
    MushafDb,
    Font,
    Adhkar,
}

impl DownloadPackKind {
    pub const ALL: [Self; 7] = [
        Self::AudioSurah,
        Self::Translation,
        Self::Tafseer,
        Self::Wbw,
        Self::MushafDb,
        Self::Font,
        Self::Adhkar,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::AudioSurah => "audio_surah",
            Self::Translation => "translation",
            Self::Tafseer => "tafseer",
            Self::Wbw => "wbw",
            Self::MushafDb => "mushaf_db",
            Self::Font => "font",
            Self::Adhkar => "adhkar",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "audio_surah" | "audiosurah" => Some(Self::AudioSurah),
            "translation" => Some(Self::Translation),
            "tafseer" | "tafsir" => Some(Self::Tafseer),
            "wbw" => Some(Self::Wbw),
            "mushaf_db" | "mushafdb" => Some(Self::MushafDb),
            "font" => Some(Self::Font),
            "adhkar" => Some(Self::Adhkar),
            _ => None,
        }
    }
}

/// Lifecycle state of an offline downloadable asset pack.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum DownloadStatus {
    Queued,
    Downloading,
    Paused,
    Completed,
    Failed,
    Cancelled,
}

impl DownloadStatus {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Queued => "queued",
            Self::Downloading => "downloading",
            Self::Paused => "paused",
            Self::Completed => "completed",
            Self::Failed => "failed",
            Self::Cancelled => "cancelled",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "queued" => Some(Self::Queued),
            "downloading" => Some(Self::Downloading),
            "paused" => Some(Self::Paused),
            "completed" => Some(Self::Completed),
            "failed" | "error" => Some(Self::Failed),
            "cancelled" | "canceled" => Some(Self::Cancelled),
            _ => None,
        }
    }
}

/// Unified offline download entry persisted in `UserDb`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadPackRecord {
    pub pack_id: String,
    pub kind: DownloadPackKind,
    pub status: DownloadStatus,
    pub bytes_downloaded: u64,
    pub total_bytes: u64,
    pub local_path: Option<String>,
    pub sha256: Option<String>,
    /// Arbitrary JSON metadata (e.g. `{reciter_id, rewayat_id, surah_number}` or `{edition_id}`).
    pub metadata_json: String,
    pub error_message: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Storage breakdown across all completed offline downloads.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadStorageSummary {
    pub total_bytes: u64,
    pub total_packs: u32,
    pub audio_surah_bytes: u64,
    pub translation_bytes: u64,
    pub tafseer_bytes: u64,
    pub wbw_bytes: u64,
    pub mushaf_db_bytes: u64,
    pub font_bytes: u64,
    pub adhkar_bytes: u64,
}

// ── UserDb v2 Methods ───────────────────────────────────────────────────────

impl UserDb {
    // ── Highlights & Notes Extensions ───────────────────────────────────────

    /// Sets or updates a verse-level highlight using one of Bayaan's 5 canonical [`HighlightColor`] values.
    pub fn set_verse_highlight_color(
        &self,
        id: &str,
        verse_key: VerseKey,
        color: HighlightColor,
        page_number: Option<u16>,
        now_ms: i64,
    ) -> BayaanResult<VerseHighlight> {
        let hl = VerseHighlight {
            id: id.to_owned(),
            verse_key,
            word_from: None,
            word_to: None,
            color_hex: color.hex().to_owned(),
            created_at_ms: now_ms,
            updated_at_ms: now_ms,
        };
        self.upsert_highlight(&hl, page_number)
    }

    /// Lists all highlights matching one of the 5 canonical [`HighlightColor`] values.
    pub fn highlights_by_color(&self, color: HighlightColor) -> BayaanResult<Vec<VerseHighlight>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, ayah_number, word_from, word_to, color_hex,
                        created_at_ms, updated_at_ms
                   FROM verse_highlights
                  WHERE LOWER(color_hex) = LOWER(?1) OR LOWER(color_hex) = LOWER(?2)
                  ORDER BY updated_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        read_highlights_pub(&mut stmt, (color.hex(), color.as_name()))
    }

    /// Lists all reflection notes in `surah` (`1..=114`), ordered by ayah ascending.
    pub fn notes_for_surah(&self, surah: u16) -> BayaanResult<Vec<VerseNote>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, ayah_number, body, tags_json, created_at_ms, updated_at_ms
                   FROM verse_notes
                  WHERE surah_number = ?1
                  ORDER BY ayah_number ASC, updated_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        read_notes_pub(&mut stmt, [i64::from(surah)])
    }

    /// Returns the number of notes that [`Self::notes_for_verse`] lists for `verse_key`.
    pub fn notes_count_for_verse(&self, verse_key: VerseKey) -> BayaanResult<u32> {
        verse_key.validate()?;
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row(
                    &format!("SELECT COUNT(*) FROM verse_notes WHERE {NOTE_COVERS_VERSE}"),
                    (verse_key.surah, verse_key.ayah),
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "verse_notes.count")
        })
    }

    /// Case-insensitive substring search across note body and tags.
    pub fn search_notes(&self, query: &str) -> BayaanResult<Vec<VerseNote>> {
        let q = query.trim();
        if q.is_empty() {
            return self.list_notes();
        }
        let pattern = format!("%{}%", q.to_lowercase());
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, ayah_number, body, tags_json, created_at_ms, updated_at_ms
                   FROM verse_notes
                  WHERE LOWER(body) LIKE ?1 OR LOWER(tags_json) LIKE ?1
                  ORDER BY updated_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        read_notes_pub(&mut stmt, [pattern])
    }

    // ── Playlist Extensions ─────────────────────────────────────────────────

    /// Updates playlist metadata (`name`, `description`, `color`, `updated_at_ms`).
    pub fn update_playlist(
        &self,
        playlist_id: &str,
        name: &str,
        description: Option<&str>,
        color: &str,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE playlists
                    SET name = ?1, description = ?2, color = ?3, updated_at_ms = ?4
                  WHERE id = ?5",
                (name, description, color, updated_at_ms, playlist_id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Inserts or updates a [`PlaylistTrack`] (supporting optional `user_recitation_id`).
    pub fn add_playlist_track(&self, track: &PlaylistTrack) -> BayaanResult<()> {
        if track.surah_number != 0 {
            let _ = VerseKey::max_ayah_for_surah(track.surah_number)?;
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO playlist_items (
                id, playlist_id, surah_number, reciter_id, rewayat_id,
                order_index, added_at_ms, user_recitation_id
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
             ON CONFLICT(id) DO UPDATE SET
                surah_number = excluded.surah_number,
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                order_index = excluded.order_index,
                user_recitation_id = excluded.user_recitation_id",
            (
                &track.id,
                &track.playlist_id,
                i64::from(track.surah_number),
                &track.reciter_id,
                track.rewayat_id.as_deref(),
                i64::from(track.order_index),
                track.added_at_ms,
                track.user_recitation_id.as_deref(),
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Lists detailed tracks inside a playlist ordered by `order_index DESC, added_at_ms DESC`
    /// (matching `origin/develop` `DatabaseService.ts:357`, where newly appended items appear at top).
    pub fn list_playlist_tracks(&self, playlist_id: &str) -> BayaanResult<Vec<PlaylistTrack>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, playlist_id, surah_number, reciter_id, rewayat_id,
                        user_recitation_id, order_index, added_at_ms
                   FROM playlist_items
                  WHERE playlist_id = ?1
                  ORDER BY order_index DESC, added_at_ms DESC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([playlist_id], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, i64>(6)?,
                    row.get::<_, i64>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (id, pid, surah_i, reciter_id, rewayat_id, upload_id, order_i, added_at_ms) =
                row.map_err(map_sqlite_err)?;
            out.push(PlaylistTrack {
                id,
                playlist_id: pid,
                surah_number: i64_to_u16(surah_i.max(0), "playlist_items.surah_number")?,
                reciter_id,
                rewayat_id,
                user_recitation_id: upload_id,
                order_index: i64_to_u32(order_i.max(0), "playlist_items.order_index")?,
                added_at_ms,
            });
        }
        Ok(out)
    }

    /// Atomically reorders tracks in `playlist_id` according to the slice order of `ordered_item_ids`,
    /// preserving any omitted items at the tail in their previous relative order so every item gets
    /// a collision-free descending `order_index` (`N-1..=0`) matching `ORDER BY order_index DESC`.
    pub fn reorder_playlist_items(
        &self,
        playlist_id: &str,
        ordered_item_ids: &[&str],
        updated_at_ms: i64,
    ) -> BayaanResult<()> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let existing_ids: Vec<String> = {
            let mut stmt = tx
                .prepare(
                    "SELECT id FROM playlist_items
                      WHERE playlist_id = ?1
                      ORDER BY order_index DESC, added_at_ms DESC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([playlist_id], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut ids = Vec::new();
            for r in rows {
                ids.push(r.map_err(map_sqlite_err)?);
            }
            ids
        };

        let existing_set: HashSet<&str> = existing_ids.iter().map(String::as_str).collect();
        let mut seen: HashSet<&str> = HashSet::with_capacity(existing_ids.len());
        let mut final_order: Vec<&str> = Vec::with_capacity(existing_ids.len());

        for &item_id in ordered_item_ids {
            if existing_set.contains(item_id) && seen.insert(item_id) {
                final_order.push(item_id);
            }
        }
        for existing in &existing_ids {
            let s = existing.as_str();
            if seen.insert(s) {
                final_order.push(s);
            }
        }

        let total = final_order.len();
        for (idx, item_id) in final_order.into_iter().enumerate() {
            let desc_idx = total.saturating_sub(1).saturating_sub(idx);
            let idx_i = i64::try_from(desc_idx).unwrap_or(0);
            tx.execute(
                "UPDATE playlist_items SET order_index = ?1 WHERE id = ?2 AND playlist_id = ?3",
                (idx_i, item_id, playlist_id),
            )
            .map_err(map_sqlite_err)?;
        }
        tx.execute(
            "UPDATE playlists SET updated_at_ms = ?1 WHERE id = ?2",
            (updated_at_ms, playlist_id),
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Returns the next `order_index` for appending a new item to `playlist_id`
    /// (`DatabaseService.ts::getNextOrderIndex`).
    pub fn next_playlist_order_index(&self, playlist_id: &str) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let max_order: Option<i64> = conn
                .query_row(
                    "SELECT MAX(order_index) FROM playlist_items WHERE playlist_id = ?1",
                    [playlist_id],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            match max_order {
                Some(m) if m >= 0 => {
                    Ok(i64_to_u32(m, "playlist_items.order_index")?.saturating_add(1))
                }
                _ => Ok(0),
            }
        })
    }

    /// Atomically appends a track to `playlist_id` if no item with the exact duplicate-prevention
    /// tuple `(surah_number, reciter_id, rewayat_id, user_recitation_id)` already exists
    /// (`PlaylistService.ts:123-150`), and bumps `playlists.updated_at_ms`.
    ///
    /// Returns `true` if inserted, `false` if skipped as a duplicate.
    pub fn add_playlist_track_dedup(
        &self,
        track: &PlaylistTrack,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        if track.surah_number != 0 {
            let _ = VerseKey::max_ayah_for_surah(track.surah_number)?;
        }
        let rw_norm = track.rewayat_id.as_deref().unwrap_or("");
        let upload_norm = track.user_recitation_id.as_deref().unwrap_or("");
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let duplicate: Option<i64> = tx
            .query_row(
                "SELECT 1 FROM playlist_items
                  WHERE playlist_id = ?1
                    AND surah_number = ?2
                    AND reciter_id = ?3
                    AND COALESCE(rewayat_id, '') = ?4
                    AND COALESCE(user_recitation_id, '') = ?5
                  LIMIT 1",
                (
                    &track.playlist_id,
                    i64::from(track.surah_number),
                    &track.reciter_id,
                    rw_norm,
                    upload_norm,
                ),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;

        if duplicate.is_some() {
            tx.commit().map_err(map_sqlite_err)?;
            return Ok(false);
        }

        let next_order: i64 = tx
            .query_row(
                "SELECT COALESCE(MAX(order_index), -1) + 1 FROM playlist_items WHERE playlist_id = ?1",
                [&track.playlist_id],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        tx.execute(
            "INSERT INTO playlist_items (
                id, playlist_id, surah_number, reciter_id, rewayat_id,
                order_index, added_at_ms, user_recitation_id
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            (
                &track.id,
                &track.playlist_id,
                i64::from(track.surah_number),
                &track.reciter_id,
                track.rewayat_id.as_deref().filter(|s| !s.is_empty()),
                next_order.max(0),
                track.added_at_ms,
                track
                    .user_recitation_id
                    .as_deref()
                    .filter(|s| !s.is_empty()),
            ),
        )
        .map_err(map_sqlite_err)?;

        tx.execute(
            "UPDATE playlists SET updated_at_ms = ?1 WHERE id = ?2",
            (updated_at_ms, &track.playlist_id),
        )
        .map_err(map_sqlite_err)?;

        tx.commit().map_err(map_sqlite_err)?;
        Ok(true)
    }

    /// Removes playlist items referencing any deleted upload in `user_recitation_ids`
    /// (`DatabaseService.ts::removeItemsForUploads`). Returns total items removed.
    pub fn remove_playlist_items_for_uploads(
        &self,
        user_recitation_ids: &[&str],
    ) -> BayaanResult<usize> {
        if user_recitation_ids.is_empty() {
            return Ok(0);
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let mut removed = 0usize;
        for &uid in user_recitation_ids {
            if uid.trim().is_empty() {
                continue;
            }
            removed += tx
                .execute(
                    "DELETE FROM playlist_items WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }

    // ── Favorite Reciters / Surahs / Adhkar ─────────────────────────────────

    /// Toggles a favorite reciter. Returns `true` if now favorited, `false` if removed.
    pub fn toggle_favorite_reciter(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<bool> {
        if self.is_favorite_reciter(reciter_id)? {
            self.remove_favorite_reciter(reciter_id)?;
            Ok(false)
        } else {
            self.add_favorite_reciter(&FavoriteReciter {
                reciter_id: reciter_id.to_owned(),
                rewayat_id: rewayat_id.map(str::to_owned),
                created_at_ms: now_ms,
            })?;
            Ok(true)
        }
    }

    /// Atomically replaces the set of favorited reciters (for `ReciterPickerSheet` Done action),
    /// preserving original `created_at_ms` timestamps for already-favorited reciters.
    pub fn set_favorite_reciters_batch(
        &self,
        reciter_ids: &[&str],
        now_ms: i64,
    ) -> BayaanResult<Vec<FavoriteReciter>> {
        let mut wanted: Vec<&str> = Vec::with_capacity(reciter_ids.len());
        let mut seen: HashSet<&str> = HashSet::with_capacity(reciter_ids.len());
        for &id in reciter_ids {
            let trimmed = id.trim();
            if !trimmed.is_empty() && seen.insert(trimmed) {
                wanted.push(trimmed);
            }
        }

        {
            let mut conn = lock_mutex(&self.conn, "user")?;
            let tx = conn.transaction().map_err(map_sqlite_err)?;

            let existing_ids: Vec<String> = {
                let mut stmt = tx
                    .prepare("SELECT reciter_id FROM favorite_reciters")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| row.get::<_, String>(0))
                    .map_err(map_sqlite_err)?;
                let mut out = Vec::new();
                for r in rows {
                    out.push(r.map_err(map_sqlite_err)?);
                }
                out
            };

            for old in &existing_ids {
                if !seen.contains(old.as_str()) {
                    tx.execute("DELETE FROM favorite_reciters WHERE reciter_id = ?1", [old])
                        .map_err(map_sqlite_err)?;
                }
            }

            for (offset, &rid) in wanted.iter().enumerate() {
                let ts = now_ms.saturating_add(i64::try_from(offset).unwrap_or(0));
                tx.execute(
                    "INSERT OR IGNORE INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
                     VALUES (?1, NULL, ?2)",
                    (rid, ts),
                )
                .map_err(map_sqlite_err)?;
            }

            tx.commit().map_err(map_sqlite_err)?;
        }

        self.list_favorite_reciters()
    }

    /// Returns total count of favorited reciters.
    pub fn count_favorite_reciters(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM favorite_reciters", [], |row| {
                    row.get(0)
                })
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "favorite_reciters.count")
        })
    }

    /// Remaps a merged reciter ID across playlists, uploads, favorites, loved surahs, downloaded
    /// surahs and listening history in one atomic transaction (`DatabaseService.remapReciterId` +
    /// `UploadsDatabaseService.remapReciterId`).
    pub fn remap_reciter_id(&self, from_id: &str, to_id: &str) -> BayaanResult<ReciterRemapReport> {
        if from_id.trim().is_empty() || to_id.trim().is_empty() || from_id == to_id {
            return Ok(ReciterRemapReport::default());
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let fav_reciters = tx
            .execute(
                "INSERT OR IGNORE INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
                 SELECT ?1, rewayat_id, created_at_ms FROM favorite_reciters WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        let _ = tx
            .execute(
                "DELETE FROM favorite_reciters WHERE reciter_id = ?1",
                [from_id],
            )
            .map_err(map_sqlite_err)?;

        // Update loved surahs safely skipping any catalogue row that would collide with target.
        let fav_surahs = tx
            .execute(
                "UPDATE OR IGNORE favorite_surahs SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        let _ = tx
            .execute(
                "DELETE FROM favorite_surahs WHERE reciter_id = ?1",
                [from_id],
            )
            .map_err(map_sqlite_err)?;

        let playlist_items = tx
            .execute(
                "UPDATE playlist_items SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;

        let user_uploads = tx
            .execute(
                "UPDATE user_uploads SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;

        let downloaded_surahs = tx
            .execute(
                "UPDATE OR IGNORE downloaded_surahs SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        let _ = tx
            .execute(
                "DELETE FROM downloaded_surahs WHERE reciter_id = ?1",
                [from_id],
            )
            .map_err(map_sqlite_err)?;

        let listening_history = tx
            .execute(
                "UPDATE listening_history SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        // Both ids may hold the same recitation: keep the newest position.
        tx.execute(
            "DELETE FROM listening_history AS old
              WHERE old.reciter_id = ?1 AND old.is_user_upload = 0 AND EXISTS (
                    SELECT 1 FROM listening_history AS new
                     WHERE new.reciter_id = old.reciter_id AND new.is_user_upload = 0
                       AND new.rewayat_id = old.rewayat_id AND new.surah_number = old.surah_number
                       AND (new.updated_at_ms, new.id) > (old.updated_at_ms, old.id))",
            [to_id],
        )
        .map_err(map_sqlite_err)?;
        let from_prefix = format!("{from_id}:");
        let mut dismissed = dismissed_recitations(&tx)?;
        if dismissed.iter().any(|key| key.starts_with(&from_prefix)) {
            for key in &mut dismissed {
                if let Some(surah) = key.strip_prefix(&from_prefix) {
                    *key = format!("{to_id}:{surah}");
                }
            }
            set_dismissed_recitations(&tx, &dismissed)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(ReciterRemapReport {
            favorite_reciters_updated: fav_reciters,
            favorite_surahs_updated: fav_surahs,
            playlist_items_updated: playlist_items,
            user_uploads_updated: user_uploads,
            downloaded_surahs_updated: downloaded_surahs,
            listening_history_updated: listening_history,
        })
    }

    /// Adds or updates a favorite surah (or loved surah+reciter+rewayat track) while strictly
    /// isolating personal uploads (`user_recitation_id`) from catalogue recitations
    /// (`lovedStore.ts::isSameLovedRecitation`).
    pub fn add_favorite_surah(&self, fav: &FavoriteSurah) -> BayaanResult<()> {
        let reciter = fav.reciter_id.as_deref().unwrap_or("");
        let rewayat = fav.rewayat_id.as_deref().unwrap_or("");
        let upload_id = fav
            .user_recitation_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        validate_loved_surah_number(fav.surah_number, upload_id)?;

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        if let Some(uid) = upload_id {
            let existing: Option<String> = tx
                .query_row(
                    "SELECT id FROM favorite_surahs WHERE user_recitation_id = ?1 LIMIT 1",
                    [uid],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if let Some(existing_id) = existing {
                tx.execute(
                    "UPDATE favorite_surahs
                        SET surah_number = ?1, reciter_id = ?2, rewayat_id = ?3, created_at_ms = ?4
                      WHERE id = ?5",
                    (
                        i64::from(fav.surah_number),
                        reciter,
                        rewayat,
                        fav.created_at_ms,
                        existing_id,
                    ),
                )
                .map_err(map_sqlite_err)?;
            } else {
                tx.execute(
                    "INSERT INTO favorite_surahs (
                        id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                     ON CONFLICT(id) DO UPDATE SET
                        surah_number = excluded.surah_number,
                        reciter_id = excluded.reciter_id,
                        rewayat_id = excluded.rewayat_id,
                        user_recitation_id = excluded.user_recitation_id,
                        created_at_ms = excluded.created_at_ms",
                    (
                        &fav.id,
                        i64::from(fav.surah_number),
                        reciter,
                        rewayat,
                        Some(uid),
                        fav.created_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        } else {
            let existing: Option<String> = tx
                .query_row(
                    "SELECT id FROM favorite_surahs
                      WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ?3
                        AND (user_recitation_id IS NULL OR user_recitation_id = '')
                      LIMIT 1",
                    (i64::from(fav.surah_number), reciter, rewayat),
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if let Some(existing_id) = existing {
                tx.execute(
                    "UPDATE favorite_surahs SET created_at_ms = ?1 WHERE id = ?2",
                    (fav.created_at_ms, existing_id),
                )
                .map_err(map_sqlite_err)?;
            } else {
                tx.execute(
                    "INSERT INTO favorite_surahs (
                        id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, ?5)
                     ON CONFLICT(id) DO UPDATE SET
                        surah_number = excluded.surah_number,
                        reciter_id = excluded.reciter_id,
                        rewayat_id = excluded.rewayat_id,
                        user_recitation_id = NULL,
                        created_at_ms = excluded.created_at_ms",
                    (
                        &fav.id,
                        i64::from(fav.surah_number),
                        reciter,
                        rewayat,
                        fav.created_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Removes a catalogue favorite surah / loved track matching `(surah_number, reciter_id, rewayat_id)`.
    /// Never removes personal uploads (`user_recitation_id IS NOT NULL`).
    pub fn remove_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<bool> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM favorite_surahs
                  WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ?3
                    AND (user_recitation_id IS NULL OR user_recitation_id = '')",
                (
                    i64::from(surah_number),
                    reciter_id.unwrap_or(""),
                    rewayat_id.unwrap_or(""),
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Toggles a favorite surah / loved track with strict upload isolation
    /// (`lovedStore.ts::toggleLoved` + `isSameLovedRecitation`). Returns `true` if now loved.
    pub fn toggle_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
        user_recitation_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<bool> {
        self.toggle_loved_recitation(
            surah_number,
            reciter_id,
            rewayat_id,
            user_recitation_id,
            now_ms,
        )
    }

    /// Returns `true` if the recitation is loved, implementing exact `lovedStore.ts::isSameLovedRecitation`:
    /// - Uploads (`user_recitation_id` present) match EXCLUSIVELY by `user_recitation_id`.
    /// - Catalogue tracks with a non-empty `rewayat_id` match exact `rewayat_id` OR legacy empty
    ///   `rewayat_id`, explicitly skipping uploads.
    /// - Catalogue tracks with empty `rewayat_id` match only non-upload rows with empty `rewayat_id`.
    pub fn is_loved_recitation(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
        user_recitation_id: Option<&str>,
    ) -> BayaanResult<bool> {
        let upload_id = user_recitation_id.map(str::trim).filter(|s| !s.is_empty());
        validate_loved_surah_number(surah_number, upload_id)?;
        let reciter = reciter_id.unwrap_or("");
        let rewayat = rewayat_id.unwrap_or("");

        self.with_read_conn(|conn| {
            let found: Option<i64> = if let Some(uid) = upload_id {
                conn.query_row(
                    "SELECT 1 FROM favorite_surahs WHERE user_recitation_id = ?1 LIMIT 1",
                    [uid],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            } else if rewayat.is_empty() {
                conn.query_row(
                    "SELECT 1 FROM favorite_surahs
                      WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ''
                        AND (user_recitation_id IS NULL OR user_recitation_id = '')
                      LIMIT 1",
                    (i64::from(surah_number), reciter),
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            } else {
                conn.query_row(
                    "SELECT 1 FROM favorite_surahs
                      WHERE surah_number = ?1 AND reciter_id = ?2
                        AND (rewayat_id = ?3 OR rewayat_id = '')
                        AND (user_recitation_id IS NULL OR user_recitation_id = '')
                      LIMIT 1",
                    (i64::from(surah_number), reciter, rewayat),
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            };
            Ok(found.is_some())
        })
    }

    /// Toggles a loved recitation with exact `lovedStore.ts::isSameLovedRecitation` isolation.
    pub fn toggle_loved_recitation(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
        user_recitation_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<bool> {
        let upload_id = user_recitation_id.map(str::trim).filter(|s| !s.is_empty());
        validate_loved_surah_number(surah_number, upload_id)?;
        let reciter = reciter_id.unwrap_or("");
        let rewayat = rewayat_id.unwrap_or("");

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let existing_id: Option<String> = if let Some(uid) = upload_id {
            tx.query_row(
                "SELECT id FROM favorite_surahs WHERE user_recitation_id = ?1 LIMIT 1",
                [uid],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
        } else if rewayat.is_empty() {
            tx.query_row(
                "SELECT id FROM favorite_surahs
                  WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ''
                    AND (user_recitation_id IS NULL OR user_recitation_id = '')
                  LIMIT 1",
                (i64::from(surah_number), reciter),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
        } else {
            tx.query_row(
                "SELECT id FROM favorite_surahs
                  WHERE surah_number = ?1 AND reciter_id = ?2
                    AND (rewayat_id = ?3 OR rewayat_id = '')
                    AND (user_recitation_id IS NULL OR user_recitation_id = '')
                  ORDER BY CASE WHEN rewayat_id = ?3 THEN 0 ELSE 1 END
                  LIMIT 1",
                (i64::from(surah_number), reciter, rewayat),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
        };

        if let Some(id) = existing_id {
            tx.execute("DELETE FROM favorite_surahs WHERE id = ?1", [id])
                .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
            Ok(false)
        } else {
            let id = if let Some(uid) = upload_id {
                format!("fav-upload:{uid}")
            } else {
                format!("fav-surah:{surah_number}:{reciter}:{rewayat}")
            };
            tx.execute(
                "INSERT INTO favorite_surahs (
                    id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                (
                    id,
                    i64::from(surah_number),
                    reciter,
                    rewayat,
                    upload_id,
                    now_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
            Ok(true)
        }
    }

    /// Removes all loved surahs ("Unlove All Surahs" action). Returns count removed.
    pub fn clear_favorite_surahs(&self) -> BayaanResult<usize> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute("DELETE FROM favorite_surahs", [])
            .map_err(map_sqlite_err)
    }

    /// Removes loved entries belonging to deleted personal uploads (`lovedStore.ts::removeUploads`).
    pub fn remove_favorite_surahs_for_uploads(
        &self,
        user_recitation_ids: &[&str],
    ) -> BayaanResult<usize> {
        if user_recitation_ids.is_empty() {
            return Ok(0);
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let mut removed = 0usize;
        for &uid in user_recitation_ids {
            if uid.trim().is_empty() {
                continue;
            }
            removed += tx
                .execute(
                    "DELETE FROM favorite_surahs WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }

    /// Returns `true` if catalogue `(surah_number, reciter_id, rewayat_id)` is favorited.
    pub fn is_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<bool> {
        self.is_loved_recitation(surah_number, reciter_id, rewayat_id, None)
    }

    /// Lists all favorited surahs / loved tracks newest-first.
    pub fn list_favorite_surahs(&self) -> BayaanResult<Vec<FavoriteSurah>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                   FROM favorite_surahs
                  ORDER BY created_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (id, surah_i, reciter_s, rewayat_s, upload_id, created_at_ms) =
                row.map_err(map_sqlite_err)?;
            out.push(FavoriteSurah {
                id,
                surah_number: i64_to_u16(surah_i, "favorite_surahs.surah_number")?,
                reciter_id: if reciter_s.is_empty() {
                    None
                } else {
                    Some(reciter_s)
                },
                rewayat_id: if rewayat_s.is_empty() {
                    None
                } else {
                    Some(rewayat_s)
                },
                user_recitation_id: upload_id,
                created_at_ms,
            });
        }
        Ok(out)
    }

    /// Saves a dhikr as favorite.
    pub fn add_favorite_dhikr(&self, dhikr_id: &str, created_at_ms: i64) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO favorite_adhkar (dhikr_id, created_at_ms)
             VALUES (?1, ?2)
             ON CONFLICT(dhikr_id) DO UPDATE SET created_at_ms = excluded.created_at_ms",
            (dhikr_id, created_at_ms),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Removes a dhikr from favorites. Returns `true` if deleted.
    pub fn remove_favorite_dhikr(&self, dhikr_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM favorite_adhkar WHERE dhikr_id = ?1",
                [dhikr_id],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Toggles a favorite dhikr. Returns `true` if now favorited.
    pub fn toggle_favorite_dhikr(&self, dhikr_id: &str, now_ms: i64) -> BayaanResult<bool> {
        if self.is_favorite_dhikr(dhikr_id)? {
            self.remove_favorite_dhikr(dhikr_id)?;
            Ok(false)
        } else {
            self.add_favorite_dhikr(dhikr_id, now_ms)?;
            Ok(true)
        }
    }

    /// Returns `true` if `dhikr_id` is saved as favorite.
    pub fn is_favorite_dhikr(&self, dhikr_id: &str) -> BayaanResult<bool> {
        self.with_read_conn(|conn| {
            let found: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM favorite_adhkar WHERE dhikr_id = ?1 LIMIT 1",
                    [dhikr_id],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            Ok(found.is_some())
        })
    }

    /// Lists all favorite adhkar newest-first.
    pub fn list_favorite_adhkar(&self) -> BayaanResult<Vec<FavoriteDhikr>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT dhikr_id, created_at_ms
                       FROM favorite_adhkar
                      ORDER BY created_at_ms DESC, dhikr_id",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(FavoriteDhikr {
                        dhikr_id: row.get(0)?,
                        created_at_ms: row.get(1)?,
                    })
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                out.push(row.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })
    }

    /// Returns total count of saved/favorite adhkar.
    pub fn count_favorite_adhkar(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM favorite_adhkar", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "favorite_adhkar.count")
        })
    }

    /// Lists Tasbih progress records for keys matching `key_prefix` (e.g. `"morning-adhkar:"`)
    /// on `date_ymd`.
    pub fn list_tasbih_for_prefix(
        &self,
        key_prefix: &str,
        date_ymd: &str,
    ) -> BayaanResult<Vec<TasbihProgress>> {
        let _ = parse_ymd(date_ymd)?;
        let like_pattern = format!("{key_prefix}%");
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                       FROM tasbih_daily_counts
                      WHERE date_ymd = ?1 AND dhikr_key LIKE ?2
                      ORDER BY updated_at_ms DESC, dhikr_key",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map((date_ymd, &like_pattern), |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                let (key, date, count_i, target_i, completed_i, updated_at_ms) =
                    row.map_err(map_sqlite_err)?;
                out.push(TasbihProgress {
                    dhikr_key: key,
                    date_ymd: date,
                    count: i64_to_u32(count_i.max(0), "tasbih_daily_counts.count")?,
                    target_count: i64_to_u32(target_i.max(1), "tasbih_daily_counts.target_count")?,
                    completed: completed_i != 0,
                    updated_at_ms,
                });
            }
            Ok(out)
        })
    }

    // ── Daily Tasbih Completion Counts & Streaks ────────────────────────────

    /// Increments the daily Tasbih counter for `dhikr_key` on `date_ymd` by 1.
    pub fn increment_tasbih(
        &self,
        dhikr_key: &str,
        date_ymd: &str,
        target_count: u32,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        let _ = parse_ymd(date_ymd)?;
        let target = target_count.max(1);
        let conn = lock_mutex(&self.conn, "user")?;

        let current: i64 = conn
            .query_row(
                "SELECT count FROM tasbih_daily_counts WHERE dhikr_key = ?1 AND date_ymd = ?2",
                (dhikr_key, date_ymd),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
            .unwrap_or(0);

        let new_count = i64_to_u32(current.max(0), "tasbih_daily_counts.count")?.saturating_add(1);
        let completed = new_count >= target;

        conn.execute(
            "INSERT INTO tasbih_daily_counts (
                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                count = excluded.count,
                target_count = excluded.target_count,
                completed = excluded.completed,
                updated_at_ms = excluded.updated_at_ms",
            (
                dhikr_key,
                date_ymd,
                i64::from(new_count),
                i64::from(target),
                if completed { 1i64 } else { 0i64 },
                now_ms,
            ),
        )
        .map_err(map_sqlite_err)?;

        Ok(TasbihProgress {
            dhikr_key: dhikr_key.to_owned(),
            date_ymd: date_ymd.to_owned(),
            count: new_count,
            target_count: target,
            completed,
            updated_at_ms: now_ms,
        })
    }

    /// Sets an explicit daily Tasbih count for `dhikr_key` on `date_ymd`.
    pub fn set_tasbih_count(
        &self,
        dhikr_key: &str,
        date_ymd: &str,
        count: u32,
        target_count: u32,
        now_ms: i64,
    ) -> BayaanResult<TasbihProgress> {
        let _ = parse_ymd(date_ymd)?;
        let target = target_count.max(1);
        let completed = count >= target;
        let conn = lock_mutex(&self.conn, "user")?;

        conn.execute(
            "INSERT INTO tasbih_daily_counts (
                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                count = excluded.count,
                target_count = excluded.target_count,
                completed = excluded.completed,
                updated_at_ms = excluded.updated_at_ms",
            (
                dhikr_key,
                date_ymd,
                i64::from(count),
                i64::from(target),
                if completed { 1i64 } else { 0i64 },
                now_ms,
            ),
        )
        .map_err(map_sqlite_err)?;

        Ok(TasbihProgress {
            dhikr_key: dhikr_key.to_owned(),
            date_ymd: date_ymd.to_owned(),
            count,
            target_count: target,
            completed,
            updated_at_ms: now_ms,
        })
    }

    /// Resets the daily Tasbih count for `dhikr_key` on `date_ymd` to zero.
    pub fn reset_tasbih(&self, dhikr_key: &str, date_ymd: &str, now_ms: i64) -> BayaanResult<()> {
        let _ = parse_ymd(date_ymd)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "UPDATE tasbih_daily_counts
                SET count = 0, completed = 0, updated_at_ms = ?1
              WHERE dhikr_key = ?2 AND date_ymd = ?3",
            (now_ms, dhikr_key, date_ymd),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Applies queued Tasbih resets and taps for `date_ymd` in one transaction: after an error none
    /// of them is applied, so the caller can queue them all again.
    pub fn apply_tasbih_ops(
        &self,
        date_ymd: &str,
        ops: &[TasbihOp],
        now_ms: i64,
    ) -> BayaanResult<()> {
        let _ = parse_ymd(date_ymd)?;
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        for op in ops {
            if op.reset {
                tx.execute(
                    "UPDATE tasbih_daily_counts
                        SET count = 0, completed = 0, updated_at_ms = ?1
                      WHERE dhikr_key = ?2 AND date_ymd = ?3",
                    (now_ms, &op.dhikr_key, date_ymd),
                )
                .map_err(map_sqlite_err)?;
            }
            if op.increments > 0 {
                tx.execute(
                    "INSERT INTO tasbih_daily_counts (
                        dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?3 >= ?4, ?5)
                     ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                        count = MIN(MAX(count, 0) + excluded.count, 4294967295),
                        target_count = excluded.target_count,
                        completed = MAX(count, 0) + excluded.count >= excluded.target_count,
                        updated_at_ms = excluded.updated_at_ms",
                    (
                        &op.dhikr_key,
                        date_ymd,
                        op.increments,
                        op.target_count.max(1),
                        now_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        }
        tx.commit().map_err(map_sqlite_err)
    }

    /// Gets the Tasbih progress for one `dhikr_key` on `date_ymd`.
    pub fn get_tasbih_progress(
        &self,
        dhikr_key: &str,
        date_ymd: &str,
    ) -> BayaanResult<Option<TasbihProgress>> {
        let _ = parse_ymd(date_ymd)?;
        self.with_read_conn(|conn| {
            let row = conn
                .query_row(
                    "SELECT dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                       FROM tasbih_daily_counts
                      WHERE dhikr_key = ?1 AND date_ymd = ?2",
                    (dhikr_key, date_ymd),
                    |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                        ))
                    },
                )
                .optional()
                .map_err(map_sqlite_err)?;

            let Some((key, date, count_i, target_i, completed_i, updated_at_ms)) = row else {
                return Ok(None);
            };
            Ok(Some(TasbihProgress {
                dhikr_key: key,
                date_ymd: date,
                count: i64_to_u32(count_i.max(0), "tasbih_daily_counts.count")?,
                target_count: i64_to_u32(target_i.max(1), "tasbih_daily_counts.target_count")?,
                completed: completed_i != 0,
                updated_at_ms,
            }))
        })
    }

    /// Lists all Tasbih progress records recorded on `date_ymd`.
    pub fn list_tasbih_for_date(&self, date_ymd: &str) -> BayaanResult<Vec<TasbihProgress>> {
        let _ = parse_ymd(date_ymd)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                       FROM tasbih_daily_counts
                      WHERE date_ymd = ?1 AND count > 0
                      ORDER BY updated_at_ms DESC, dhikr_key",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([date_ymd], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            let mut out = Vec::new();
            for row in rows {
                let (key, date, count_i, target_i, completed_i, updated_at_ms) =
                    row.map_err(map_sqlite_err)?;
                out.push(TasbihProgress {
                    dhikr_key: key,
                    date_ymd: date,
                    count: i64_to_u32(count_i.max(0), "tasbih_daily_counts.count")?,
                    target_count: i64_to_u32(target_i.max(1), "tasbih_daily_counts.target_count")?,
                    completed: completed_i != 0,
                    updated_at_ms,
                });
            }
            Ok(out)
        })
    }

    /// Computes daily & lifetime Tasbih streaks and tap counts relative to `today_ymd`.
    pub fn tasbih_stats(&self, today_ymd: &str) -> BayaanResult<TasbihStats> {
        let _ = parse_ymd(today_ymd)?;
        self.with_read_conn(|conn| {
            let (today_taps_i, today_completed_i): (i64, i64) = conn
                .query_row(
                    "SELECT COALESCE(SUM(count), 0), COALESCE(SUM(CASE WHEN completed != 0 THEN 1 ELSE 0 END), 0)
                       FROM tasbih_daily_counts
                      WHERE date_ymd = ?1",
                    [today_ymd],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .map_err(map_sqlite_err)?;

            let lifetime_taps_i: i64 = conn
                .query_row(
                    "SELECT COALESCE(SUM(count), 0) FROM tasbih_daily_counts",
                    [],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;

            let mut stmt = conn
                .prepare(
                    "SELECT DISTINCT date_ymd
                       FROM tasbih_daily_counts
                      WHERE count > 0
                      ORDER BY date_ymd ASC",
                )
                .map_err(map_sqlite_err)?;
            let date_rows = stmt
                .query_map([], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut active_dates = Vec::new();
            for r in date_rows {
                active_dates.push(r.map_err(map_sqlite_err)?);
            }

            let (current_streak_days, longest_streak_days) =
                compute_streaks(&active_dates, today_ymd)?;

            Ok(TasbihStats {
                today_ymd: today_ymd.to_owned(),
                today_total_taps: i64_to_u32(today_taps_i.max(0), "tasbih.today_total_taps")?,
                today_completed_items: i64_to_u32(
                    today_completed_i.max(0),
                    "tasbih.today_completed_items",
                )?,
                current_streak_days,
                longest_streak_days,
                lifetime_total_taps: i64_to_u64_clamped(lifetime_taps_i),
                active_days_count: u32::try_from(active_dates.len()).unwrap_or(u32::MAX),
            })
        })
    }

    // ── Adhkar Daily Progress & Streaks (replaces Swift AdhkarDailyProgressStore) ──

    /// Increments daily Adhkar repetition count for `dhikr_key` on `time.date_ymd()`.
    ///
    /// When `wrap_at_target` is `true`, tapping after reaching `target_count` resets to `0`
    /// (matching `AdhkarDailyProgressStore.increment` cycling semantics); when `false`,
    /// increments monotonically.
    pub fn increment_adhkar_progress(
        &self,
        dhikr_key: &str,
        time: &LocalTimeContext,
        target_count: u32,
        wrap_at_target: bool,
        now_ms: i64,
    ) -> BayaanResult<AdhkarDailyEntry> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        let target = target_count.max(1);
        let current = self
            .get_tasbih_progress(dhikr_key, &date_ymd)?
            .map_or(0, |p| p.count);
        let next = if wrap_at_target && current >= target {
            0
        } else {
            current.saturating_add(1)
        };
        let saved = self.set_tasbih_count(dhikr_key, &date_ymd, next, target, now_ms)?;
        Ok(AdhkarDailyEntry {
            dhikr_key: saved.dhikr_key,
            date_ymd: saved.date_ymd,
            count: saved.count,
            target_count: saved.target_count,
            completed: saved.completed,
            updated_at_ms: saved.updated_at_ms,
        })
    }

    /// Resets all daily Adhkar progress rows for `date_ymd` to zero
    /// (replaces `AdhkarDailyProgressStore.resetAll`).
    pub fn reset_all_adhkar_for_date(&self, date_ymd: &str, now_ms: i64) -> BayaanResult<usize> {
        let _ = parse_ymd(date_ymd)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "UPDATE tasbih_daily_counts
                SET count = 0, completed = 0, updated_at_ms = ?1
              WHERE date_ymd = ?2",
            (now_ms, date_ymd),
        )
        .map_err(map_sqlite_err)
    }

    /// Returns the complete daily Adhkar progress & streak summary for `time.date_ymd()`.
    pub fn get_adhkar_daily_summary(
        &self,
        time: &LocalTimeContext,
    ) -> BayaanResult<AdhkarDailySummary> {
        time.validate()?;
        let date_ymd = time.date_ymd();
        let stats = self.tasbih_stats(&date_ymd)?;
        let entries = self
            .list_tasbih_for_date(&date_ymd)?
            .into_iter()
            .map(|p| AdhkarDailyEntry {
                dhikr_key: p.dhikr_key,
                date_ymd: p.date_ymd,
                count: p.count,
                target_count: p.target_count,
                completed: p.completed,
                updated_at_ms: p.updated_at_ms,
            })
            .collect();
        Ok(AdhkarDailySummary {
            date_ymd,
            today_total_taps: stats.today_total_taps,
            today_completed_items: stats.today_completed_items,
            current_streak_days: stats.current_streak_days,
            longest_streak_days: stats.longest_streak_days,
            lifetime_total_taps: stats.lifetime_total_taps,
            active_days_count: stats.active_days_count,
            entries,
        })
    }

    // ── `origin/develop` Compatibility KV Slots ─────────────────────────────

    /// Reads the preserved `analytics:khatmah:current` storage slot (M10 migration compatibility only).
    pub fn get_analytics_khatmah_slot(&self) -> BayaanResult<Option<String>> {
        self.get_user_meta(ANALYTICS_KHATMAH_CURRENT_KEY)
    }

    /// Writes the preserved `analytics:khatmah:current` storage slot (M10 migration compatibility only).
    pub fn set_analytics_khatmah_slot(&self, payload_json: &str) -> BayaanResult<()> {
        self.set_user_meta(ANALYTICS_KHATMAH_CURRENT_KEY, payload_json)
    }

    /// Returns true if the What's New sheet should be shown for `current_version`.
    pub fn whats_new_should_show(&self, current_version: &str) -> BayaanResult<bool> {
        let last_seen = self.get_user_meta(WHATS_NEW_LAST_SEEN_VERSION_KEY)?;
        Ok(last_seen.as_deref() != Some(current_version))
    }

    /// Marks `version` as seen for the What's New modal.
    pub fn whats_new_mark_seen(&self, version: &str) -> BayaanResult<()> {
        self.set_user_meta(WHATS_NEW_LAST_SEEN_VERSION_KEY, version)
    }

    /// Reads the opt-out analytics consent flag (`true` by default, matching `origin/develop`).
    pub fn analytics_get_consent(&self) -> BayaanResult<bool> {
        let stored = self.get_user_meta(ANALYTICS_CONSENT_KEY)?;
        Ok(!matches!(stored.as_deref(), Some("0") | Some("false")))
    }

    /// Persists the analytics consent preference.
    pub fn analytics_set_consent(&self, enabled: bool) -> BayaanResult<()> {
        self.set_user_meta(
            ANALYTICS_CONSENT_KEY,
            if enabled { "true" } else { "false" },
        )
    }

    // ── Listening History ───────────────────────────────────────────────────

    /// Records a listening history entry: a new play when `increment_plays` is true, otherwise a
    /// position report from the track in the player.
    ///
    /// Rows are one per recitation: (reciter, rewayah, surah), or the upload. Callers and the RN
    /// import build ids differently, so an existing row of the same recitation is updated and takes
    /// `entry.id`, and duplicates stored earlier are merged into it. As in RN's
    /// `recentlyPlayedStore.ts`:
    /// - a position report never brings back a card the user removed or cleared; a new play does,
    ///   and so does a report after another track has reported;
    /// - a position report of an upload only updates the row that its play created, in place.
    pub fn record_listening_history(
        &self,
        entry: &ListeningHistoryEntry,
        increment_plays: bool,
    ) -> BayaanResult<()> {
        self.write_listening_history(entry, increment_plays, false)
    }

    /// `keep_stored_id`: an existing row of the recitation keeps its id instead of taking `entry.id`.
    fn write_listening_history(
        &self,
        entry: &ListeningHistoryEntry,
        increment_plays: bool,
        keep_stored_id: bool,
    ) -> BayaanResult<()> {
        if let Some(s) = entry.surah_number {
            let _ = VerseKey::max_ayah_for_surah(s)?;
        }
        let pos_i = i64::try_from(entry.position_ms).unwrap_or(i64::MAX);
        let dur_i = i64::try_from(entry.duration_ms).unwrap_or(i64::MAX);
        let upload_id = history_upload_id(entry);
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let stored = same_recitation_rows(&tx, entry)?;
        if increment_plays {
            set_dismissed_recitations(&tx, &[])?;
        } else {
            let dismissed = dismissed_recitations(&tx)?;
            if !dismissed.is_empty() {
                if history_recitation_key(entry).is_none_or(|key| !dismissed.contains(&key)) {
                    set_dismissed_recitations(&tx, &[])?;
                } else if stored.is_empty() {
                    return Ok(());
                }
            }
            if upload_id.is_some() && stored.is_empty() {
                return tx.commit().map_err(map_sqlite_err);
            }
        }

        let mut row_id = entry.id.as_str();
        if let Some((newest, older)) = stored.split_first() {
            if keep_stored_id {
                row_id = &newest.id;
            }
            merge_history_rows(&tx, newest, older, row_id)?;
        }

        let sql = if increment_plays {
            "INSERT INTO listening_history (
                id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                is_user_upload, user_recitation_id, title_override, artist_override,
                play_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
             ON CONFLICT(id) DO UPDATE SET
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                surah_number = excluded.surah_number,
                position_ms = excluded.position_ms,
                duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE listening_history.duration_ms END,
                is_user_upload = excluded.is_user_upload,
                user_recitation_id = excluded.user_recitation_id,
                title_override = COALESCE(excluded.title_override, listening_history.title_override),
                artist_override = COALESCE(excluded.artist_override, listening_history.artist_override),
                play_count = listening_history.play_count + 1,
                updated_at_ms = excluded.updated_at_ms"
        } else {
            "INSERT INTO listening_history (
                id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                is_user_upload, user_recitation_id, title_override, artist_override,
                play_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12)
             ON CONFLICT(id) DO UPDATE SET
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                surah_number = excluded.surah_number,
                position_ms = excluded.position_ms,
                duration_ms = CASE WHEN excluded.duration_ms > 0 THEN excluded.duration_ms ELSE listening_history.duration_ms END,
                is_user_upload = excluded.is_user_upload,
                user_recitation_id = excluded.user_recitation_id,
                title_override = COALESCE(excluded.title_override, listening_history.title_override),
                artist_override = COALESCE(excluded.artist_override, listening_history.artist_override),
                updated_at_ms = CASE WHEN excluded.is_user_upload = 1 THEN listening_history.updated_at_ms ELSE excluded.updated_at_ms END"
        };

        tx.execute(
            sql,
            (
                row_id,
                &entry.reciter_id,
                entry.rewayat_id.as_deref().unwrap_or(""),
                i64::from(entry.surah_number.unwrap_or(0)),
                pos_i,
                dur_i,
                if entry.is_user_upload { 1i64 } else { 0i64 },
                entry.user_recitation_id.as_deref(),
                entry.title_override.as_deref(),
                entry.artist_override.as_deref(),
                i64::from(entry.play_count.max(1)),
                entry.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)
    }

    /// Convenience helper updating playback position for a standard `(reciter_id, rewayat_id, surah)`.
    pub fn update_listening_position(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        surah_number: u16,
        position_ms: u64,
        duration_ms: u64,
        updated_at_ms: i64,
    ) -> BayaanResult<()> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let id = format!("{}:{}:{surah_number}", reciter_id, rewayat_id.unwrap_or(""));
        self.write_listening_history(
            &ListeningHistoryEntry {
                id,
                reciter_id: reciter_id.to_owned(),
                rewayat_id: rewayat_id.map(str::to_owned),
                surah_number: Some(surah_number),
                position_ms,
                duration_ms,
                is_user_upload: false,
                user_recitation_id: None,
                title_override: None,
                artist_override: None,
                play_count: 1,
                updated_at_ms,
            },
            false,
            true,
        )
    }

    /// Returns the most recently listened track for "Resume Last" playback.
    pub fn last_listened(&self) -> BayaanResult<Option<ListeningHistoryEntry>> {
        let mut items = self.list_listening_history(1)?;
        Ok(items.pop())
    }

    /// Lists the Continue Listening cards, most recent first: the newest entry of each reciter and
    /// of each upload (`recentlyPlayedStore.ts`: one card per reciter). Entries that name no
    /// recitation are left out.
    pub fn list_recent_listening_cards(
        &self,
        limit: u32,
    ) -> BayaanResult<Vec<ListeningHistoryEntry>> {
        let newest_per_stored_id = self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                            is_user_upload, user_recitation_id, title_override, artist_override,
                            play_count, updated_at_ms
                       FROM (SELECT *, ROW_NUMBER() OVER (
                                    PARTITION BY is_user_upload,
                                        CASE WHEN is_user_upload = 1 THEN user_recitation_id
                                             ELSE reciter_id END
                                    ORDER BY updated_at_ms DESC, id) AS nth
                               FROM listening_history
                              WHERE (is_user_upload = 1 AND TRIM(COALESCE(user_recitation_id, '')) != '')
                                 OR (is_user_upload = 0 AND TRIM(reciter_id) != ''
                                     AND surah_number BETWEEN 1 AND 114))
                      WHERE nth = 1
                      ORDER BY updated_at_ms DESC, id",
                )
                .map_err(map_sqlite_err)?;
            read_listening_history(&mut stmt, [])
        })?;
        let mut seen: HashSet<String> = HashSet::new();
        Ok(newest_per_stored_id
            .into_iter()
            .filter(|row| {
                row.is_user_upload || seen.insert(canonical_reciter_id(&row.reciter_id).to_owned())
            })
            .take(limit as usize)
            .collect())
    }

    /// Lists every listening history entry, one per recitation, most recently played first. These
    /// hold the resume positions; for cards use [`Self::list_recent_listening_cards`].
    pub fn list_listening_history(&self, limit: u32) -> BayaanResult<Vec<ListeningHistoryEntry>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                        is_user_upload, user_recitation_id, title_override, artist_override,
                        play_count, updated_at_ms
                   FROM listening_history
                  ORDER BY updated_at_ms DESC, id
                  LIMIT ?1",
            )
            .map_err(map_sqlite_err)?;
        read_listening_history(&mut stmt, [i64::from(limit.max(1))])
    }

    /// Retrieves saved resume position for `(reciter_id, rewayat_id, surah_number)`.
    pub fn get_listening_position(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        surah_number: u16,
    ) -> BayaanResult<Option<ListeningHistoryEntry>> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                        is_user_upload, user_recitation_id, title_override, artist_override,
                        play_count, updated_at_ms
                   FROM listening_history
                  WHERE is_user_upload = 0
                    AND reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3
                  ORDER BY updated_at_ms DESC
                  LIMIT 1",
            )
            .map_err(map_sqlite_err)?;
        let mut list = read_listening_history(
            &mut stmt,
            (
                reciter_id,
                rewayat_id.unwrap_or(""),
                i64::from(surah_number),
            ),
        )?;
        Ok(list.pop())
    }

    /// Removes the Continue Listening card that shows entry `id`: every entry of its reciter, or of
    /// its upload, so that no older surah takes its place. Position reports of a removed card that
    /// is still in the player do not make it again (see [`Self::record_listening_history`]).
    pub fn remove_listening_history_entry(&self, id: &str) -> BayaanResult<bool> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let Some(row) = history_row_for_card_id(&tx, id)? else {
            return Ok(false);
        };
        dismiss_loaded_track(&tx, Some(&row))?;
        if let Some(upload_id) = history_upload_id(&row) {
            tx.execute(
                "DELETE FROM listening_history WHERE is_user_upload = 1 AND user_recitation_id = ?1",
                [upload_id],
            )
            .map_err(map_sqlite_err)?;
        } else if !row.is_user_upload && !row.reciter_id.trim().is_empty() {
            let reciter = canonical_reciter_id(&row.reciter_id);
            let merged = RECITER_MERGES
                .iter()
                .map(|rule| rule.from_id)
                .filter(|from| canonical_reciter_id(from) == reciter);
            for reciter_id in std::iter::once(reciter).chain(merged) {
                tx.execute(
                    "DELETE FROM listening_history WHERE is_user_upload = 0 AND reciter_id = ?1",
                    [reciter_id],
                )
                .map_err(map_sqlite_err)?;
            }
        } else {
            tx.execute("DELETE FROM listening_history WHERE id = ?1", [&row.id])
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(true)
    }

    /// Clears all listening history entries. Position reports of the track in the player do not
    /// bring its entry back (see [`Self::record_listening_history`]).
    pub fn clear_listening_history(&self) -> BayaanResult<usize> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        dismiss_loaded_track(&tx, None)?;
        let deleted = tx
            .execute("DELETE FROM listening_history", [])
            .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(deleted)
    }

    // ── Recent Reads ────────────────────────────────────────────────────────

    /// Lists the recent reading places, active one first (`mushafSettingsStore.ts::recentPages`).
    pub fn list_recent_reads(&self) -> BayaanResult<Vec<RecentRead>> {
        self.with_read_conn(stored_recent_reads)
    }

    /// Moves the active reading place as pages turn (`updateActiveChain`).
    pub fn update_active_read(
        &self,
        surah_id: u16,
        page: u16,
        now_ms: i64,
    ) -> BayaanResult<Vec<RecentRead>> {
        self.edit_recent_reads(now_ms, |reads| {
            reads.splice(
                ..reads.len().min(1),
                [RecentRead::new(surah_id, page, now_ms)],
            );
        })
    }

    /// Starts a new reading place after a jump, leaving the old one behind it (`startNewChain`).
    /// A jump to the active page changes nothing; an older place on that page moves to the front.
    pub fn start_recent_read(
        &self,
        surah_id: u16,
        page: u16,
        now_ms: i64,
    ) -> BayaanResult<Vec<RecentRead>> {
        self.edit_recent_reads(now_ms, |reads| {
            match reads.iter().position(|read| read.page == page) {
                Some(0) => return,
                Some(at) => {
                    reads.remove(at);
                }
                None => {}
            }
            reads.insert(0, RecentRead::new(surah_id, page, now_ms));
            reads.truncate(RECENT_READS_MAX);
        })
    }

    /// Goes back to the reading place at `index`, moving it to the front (`resumeChain`).
    pub fn resume_recent_read(&self, index: usize, now_ms: i64) -> BayaanResult<Vec<RecentRead>> {
        self.edit_recent_reads(now_ms, |reads| {
            if index > 0 && index < reads.len() {
                let mut read = reads.remove(index);
                read.timestamp_ms = now_ms;
                reads.insert(0, read);
            }
        })
    }

    /// Forgets all recent reading places (`clearRecentPages`).
    pub fn clear_recent_reads(&self) -> BayaanResult<()> {
        self.delete_preference(RECENT_READS_PREFERENCE_KEY)?;
        Ok(())
    }

    fn edit_recent_reads(
        &self,
        now_ms: i64,
        edit: impl FnOnce(&mut Vec<RecentRead>),
    ) -> BayaanResult<Vec<RecentRead>> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let mut reads = stored_recent_reads(&tx)?;
        edit(&mut reads);
        let encoded =
            serde_json::to_string(&reads).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize recent reads: {e}"),
            })?;
        tx.execute(
            "INSERT INTO user_preferences (key, value_json, updated_at_ms) VALUES (?1, ?2, ?3)
             ON CONFLICT(key) DO UPDATE SET
                value_json = excluded.value_json, updated_at_ms = excluded.updated_at_ms",
            (RECENT_READS_PREFERENCE_KEY, encoded, now_ms),
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(reads)
    }

    // ── Khatmah & Reading Plans ─────────────────────────────────────────────

    /// Creates or updates a [`KhatmahPlan`].
    pub fn upsert_khatmah_plan(&self, plan: &KhatmahPlan) -> BayaanResult<()> {
        validate_khatmah_plan(plan)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO khatmah_plans (
                id, title, start_page, end_page, current_page, target_days,
                start_date_ymd, completed_at_ms, is_active, rewayah,
                reminder_time, created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13)
             ON CONFLICT(id) DO UPDATE SET
                title = excluded.title,
                start_page = excluded.start_page,
                end_page = excluded.end_page,
                current_page = excluded.current_page,
                target_days = excluded.target_days,
                start_date_ymd = excluded.start_date_ymd,
                completed_at_ms = excluded.completed_at_ms,
                is_active = excluded.is_active,
                rewayah = excluded.rewayah,
                reminder_time = excluded.reminder_time,
                updated_at_ms = excluded.updated_at_ms",
            (
                &plan.id,
                &plan.title,
                i64::from(plan.start_page),
                i64::from(plan.end_page),
                i64::from(plan.current_page),
                i64::from(plan.target_days),
                &plan.start_date_ymd,
                plan.completed_at_ms,
                if plan.is_active { 1i64 } else { 0i64 },
                plan.rewayah.canonical_slug(),
                plan.reminder_time.as_deref(),
                plan.created_at_ms,
                plan.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Loads one Khatmah plan by `id`.
    pub fn get_khatmah_plan(&self, id: &str) -> BayaanResult<Option<KhatmahPlan>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, title, start_page, end_page, current_page, target_days,
                        start_date_ymd, completed_at_ms, is_active, rewayah,
                        reminder_time, created_at_ms, updated_at_ms
                   FROM khatmah_plans
                  WHERE id = ?1",
            )
            .map_err(map_sqlite_err)?;
        let mut list = read_khatmah_plans(&mut stmt, [id])?;
        Ok(list.pop())
    }

    /// Lists Khatmah plans (`active_only = true` filters to active plans only).
    pub fn list_khatmah_plans(&self, active_only: bool) -> BayaanResult<Vec<KhatmahPlan>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let sql = if active_only {
            "SELECT id, title, start_page, end_page, current_page, target_days,
                    start_date_ymd, completed_at_ms, is_active, rewayah,
                    reminder_time, created_at_ms, updated_at_ms
               FROM khatmah_plans
              WHERE is_active = 1
              ORDER BY updated_at_ms DESC, id"
        } else {
            "SELECT id, title, start_page, end_page, current_page, target_days,
                    start_date_ymd, completed_at_ms, is_active, rewayah,
                    reminder_time, created_at_ms, updated_at_ms
               FROM khatmah_plans
              ORDER BY is_active DESC, updated_at_ms DESC, id"
        };
        let mut stmt = conn.prepare(sql).map_err(map_sqlite_err)?;
        read_khatmah_plans(&mut stmt, [])
    }

    /// Deletes a Khatmah plan and cascades its daily reading logs.
    pub fn delete_khatmah_plan(&self, plan_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM khatmah_plans WHERE id = ?1", [plan_id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Logs a reading session on `plan_id`, advancing `current_page` and auto-completing
    /// the plan if `to_page >= plan.end_page`. Returns the refreshed [`KhatmahPlanSummary`].
    #[allow(clippy::too_many_arguments)]
    pub fn log_khatmah_reading(
        &self,
        log_id: &str,
        plan_id: &str,
        date_ymd: &str,
        from_page: u16,
        to_page: u16,
        duration_ms: u64,
        logged_at_ms: i64,
    ) -> BayaanResult<KhatmahPlanSummary> {
        let _ = parse_ymd(date_ymd)?;
        if from_page == 0 || to_page < from_page {
            return Err(BayaanError::InvalidArgument {
                message: format!(
                    "invalid page range {from_page}..={to_page}: expected 1 <= from_page <= to_page"
                ),
            });
        }
        let pages_read = to_page - from_page + 1;

        let mut plan = self
            .get_khatmah_plan(plan_id)?
            .ok_or_else(|| BayaanError::NotFound {
                entity: "khatmah_plan".to_owned(),
                key: plan_id.to_owned(),
            })?;

        let clamped_to = to_page.min(plan.end_page);
        if clamped_to > plan.current_page {
            plan.current_page = clamped_to;
        }
        if plan.current_page >= plan.end_page && plan.completed_at_ms.is_none() {
            plan.completed_at_ms = Some(logged_at_ms);
        }
        plan.updated_at_ms = logged_at_ms;

        {
            let mut conn = lock_mutex(&self.conn, "user")?;
            let tx = conn.transaction().map_err(map_sqlite_err)?;
            tx.execute(
                "INSERT INTO khatmah_daily_logs (
                    id, plan_id, date_ymd, from_page, to_page, pages_read, duration_ms, logged_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                 ON CONFLICT(id) DO UPDATE SET
                    date_ymd = excluded.date_ymd,
                    from_page = excluded.from_page,
                    to_page = excluded.to_page,
                    pages_read = excluded.pages_read,
                    duration_ms = excluded.duration_ms,
                    logged_at_ms = excluded.logged_at_ms",
                (
                    log_id,
                    plan_id,
                    date_ymd,
                    i64::from(from_page),
                    i64::from(to_page),
                    i64::from(pages_read),
                    i64::try_from(duration_ms).unwrap_or(i64::MAX),
                    logged_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;

            tx.execute(
                "UPDATE khatmah_plans
                    SET current_page = ?1, completed_at_ms = ?2, updated_at_ms = ?3
                  WHERE id = ?4",
                (
                    i64::from(plan.current_page),
                    plan.completed_at_ms,
                    plan.updated_at_ms,
                    &plan.id,
                ),
            )
            .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
        }

        self.khatmah_plan_summary(plan_id, date_ymd)?
            .ok_or_else(|| BayaanError::NotFound {
                entity: "khatmah_plan".to_owned(),
                key: plan_id.to_owned(),
            })
    }

    /// Lists all daily reading logs for `plan_id`, newest first.
    pub fn list_khatmah_logs(&self, plan_id: &str) -> BayaanResult<Vec<KhatmahDailyLog>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, plan_id, date_ymd, from_page, to_page, pages_read, duration_ms, logged_at_ms
                   FROM khatmah_daily_logs
                  WHERE plan_id = ?1
                  ORDER BY date_ymd DESC, logged_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([plan_id], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                    row.get::<_, i64>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (id, pid, date_ymd, from_i, to_i, pages_i, dur_i, logged_at_ms) =
                row.map_err(map_sqlite_err)?;
            out.push(KhatmahDailyLog {
                id,
                plan_id: pid,
                date_ymd,
                from_page: i64_to_u16(from_i.max(1), "khatmah_daily_logs.from_page")?,
                to_page: i64_to_u16(to_i.max(1), "khatmah_daily_logs.to_page")?,
                pages_read: i64_to_u16(pages_i.max(0), "khatmah_daily_logs.pages_read")?,
                duration_ms: i64_to_u64_clamped(dur_i),
                logged_at_ms,
            });
        }
        Ok(out)
    }

    /// Computes live daily targets, completion %, pace, and streak for `plan_id` on `today_ymd`.
    pub fn khatmah_plan_summary(
        &self,
        plan_id: &str,
        today_ymd: &str,
    ) -> BayaanResult<Option<KhatmahPlanSummary>> {
        let today_day = ymd_to_epoch_day(today_ymd)?;
        let Some(plan) = self.get_khatmah_plan(plan_id)? else {
            return Ok(None);
        };
        let logs = self.list_khatmah_logs(plan_id)?;

        let total_pages = plan
            .end_page
            .saturating_sub(plan.start_page)
            .saturating_add(1);
        let pages_completed = if plan.current_page < plan.start_page {
            0
        } else {
            plan.current_page
                .min(plan.end_page)
                .saturating_sub(plan.start_page)
                .saturating_add(1)
        };
        let pages_remaining = total_pages.saturating_sub(pages_completed);
        let percent_complete = if total_pages == 0 {
            100.0
        } else {
            (f64::from(pages_completed) / f64::from(total_pages)) * 100.0
        };

        let start_day = ymd_to_epoch_day(&plan.start_date_ymd)?;
        let days_elapsed = if today_day >= start_day {
            u32::try_from(today_day - start_day).unwrap_or(u32::MAX)
        } else {
            0
        };
        let days_remaining = plan.target_days.saturating_sub(days_elapsed);

        let original_daily_target = ceil_div_u16(total_pages, plan.target_days.max(1));
        let adjusted_daily_target = if pages_remaining == 0 {
            0
        } else {
            ceil_div_u16(pages_remaining, days_remaining.max(1))
        };

        let pages_read_today: u16 = logs
            .iter()
            .filter(|l| l.date_ymd == today_ymd)
            .fold(0u16, |acc, l| acc.saturating_add(l.pages_read));

        let expected_completed_by_today = if plan.target_days == 0 {
            u32::from(total_pages)
        } else {
            let elapsed_inclusive = days_elapsed.saturating_add(1).min(plan.target_days);
            (u32::from(total_pages) * elapsed_inclusive) / plan.target_days
        };
        let is_completed = plan.completed_at_ms.is_some() || pages_remaining == 0;
        let is_on_track = is_completed || u32::from(pages_completed) >= expected_completed_by_today;

        let log_dates: Vec<String> = logs.iter().map(|l| l.date_ymd.clone()).collect();
        let (current_streak_days, longest_streak_days) = compute_streaks(&log_dates, today_ymd)?;

        Ok(Some(KhatmahPlanSummary {
            plan,
            total_pages,
            pages_completed,
            pages_remaining,
            percent_complete,
            days_elapsed,
            days_remaining,
            original_daily_target,
            adjusted_daily_target,
            pages_read_today,
            is_on_track,
            is_completed,
            current_streak_days,
            longest_streak_days,
        }))
    }

    /// Computes global Quran reading statistics across all Khatmah plans & daily logs.
    pub fn reading_stats(&self, today_ymd: &str) -> BayaanResult<ReadingStats> {
        let _ = parse_ymd(today_ymd)?;
        let conn = lock_mutex(&self.conn, "user")?;

        let (total_pages_i, total_dur_i): (i64, i64) = conn
            .query_row(
                "SELECT COALESCE(SUM(pages_read), 0), COALESCE(SUM(duration_ms), 0)
                   FROM khatmah_daily_logs",
                [],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .map_err(map_sqlite_err)?;

        let pages_today_i: i64 = conn
            .query_row(
                "SELECT COALESCE(SUM(pages_read), 0)
                   FROM khatmah_daily_logs
                  WHERE date_ymd = ?1",
                [today_ymd],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let completed_plans_i: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM khatmah_plans WHERE completed_at_ms IS NOT NULL",
                [],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let legacy_khatms_i: i64 = conn
            .query_row(
                "SELECT COALESCE(SUM(khatm_count), 0) FROM reading_progress",
                [],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let active_plans_i: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM khatmah_plans WHERE is_active = 1 AND completed_at_ms IS NULL",
                [],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        let mut stmt = conn
            .prepare(
                "SELECT DISTINCT date_ymd
                   FROM khatmah_daily_logs
                  WHERE pages_read > 0
                  ORDER BY date_ymd ASC",
            )
            .map_err(map_sqlite_err)?;
        let date_rows = stmt
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(map_sqlite_err)?;
        let mut active_dates = Vec::new();
        for r in date_rows {
            active_dates.push(r.map_err(map_sqlite_err)?);
        }

        let (current_streak_days, longest_streak_days) = compute_streaks(&active_dates, today_ymd)?;

        let completed_plans = i64_to_u32(completed_plans_i.max(0), "reading_stats.completed")?;
        let legacy_khatms = i64_to_u32(legacy_khatms_i.max(0), "reading_stats.legacy_khatms")?;

        Ok(ReadingStats {
            total_pages_read: i64_to_u64_clamped(total_pages_i),
            total_reading_duration_ms: i64_to_u64_clamped(total_dur_i),
            total_khatmahs_completed: completed_plans.saturating_add(legacy_khatms),
            active_plans_count: i64_to_u32(active_plans_i.max(0), "reading_stats.active_plans")?,
            current_streak_days,
            longest_streak_days,
            pages_read_today: i64_to_u32(pages_today_i.max(0), "reading_stats.pages_today")?,
            active_days_count: u32::try_from(active_dates.len()).unwrap_or(u32::MAX),
        })
    }

    // ── User Audio Uploads Registry ─────────────────────────────────────────

    /// Inserts or updates a custom reciter for user uploads.
    pub fn upsert_custom_reciter(&self, reciter: &CustomReciter) -> BayaanResult<()> {
        if reciter.id.trim().is_empty() || reciter.name.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "custom reciter id and name must be non-empty".to_owned(),
            });
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO custom_reciters (id, name, image_uri, created_at_ms)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                image_uri = excluded.image_uri",
            (
                &reciter.id,
                &reciter.name,
                reciter.image_uri.as_deref(),
                reciter.created_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Lists all custom reciters newest-first.
    pub fn list_custom_reciters(&self) -> BayaanResult<Vec<CustomReciter>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, name, image_uri, created_at_ms
                   FROM custom_reciters
                  ORDER BY created_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok(CustomReciter {
                    id: row.get(0)?,
                    name: row.get(1)?,
                    image_uri: row.get(2)?,
                    created_at_ms: row.get(3)?,
                })
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r.map_err(map_sqlite_err)?);
        }
        Ok(out)
    }

    /// Deletes a custom reciter (cascades `custom_reciter_id = NULL` on uploads).
    pub fn delete_custom_reciter(&self, id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM custom_reciters WHERE id = ?1", [id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Inserts or updates a user-uploaded audio recording in the uploads registry.
    pub fn upsert_user_upload(&self, upload: &UserUpload) -> BayaanResult<()> {
        if let Some(surah) = upload.surah_number {
            let max_ayah = VerseKey::max_ayah_for_surah(surah)?;
            if let Some(start) = upload.start_verse
                && (start == 0 || start > max_ayah)
            {
                return Err(BayaanError::InvalidAyah {
                    surah,
                    ayah: start,
                    max_ayah,
                });
            }
            if let Some(end) = upload.end_verse
                && (end == 0 || end > max_ayah)
            {
                return Err(BayaanError::InvalidAyah {
                    surah,
                    ayah: end,
                    max_ayah,
                });
            }
        }
        let duration_i = upload
            .duration_ms
            .map(|d| i64::try_from(d).unwrap_or(i64::MAX));
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO user_uploads (
                id, local_path, original_filename, title, reciter_id, custom_reciter_id,
                surah_number, start_verse, end_verse, duration_ms, upload_type, category,
                rewayah, style, recording_type, is_personal, created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18)
             ON CONFLICT(id) DO UPDATE SET
                local_path = excluded.local_path,
                original_filename = excluded.original_filename,
                title = excluded.title,
                reciter_id = excluded.reciter_id,
                custom_reciter_id = excluded.custom_reciter_id,
                surah_number = excluded.surah_number,
                start_verse = excluded.start_verse,
                end_verse = excluded.end_verse,
                duration_ms = excluded.duration_ms,
                upload_type = excluded.upload_type,
                category = excluded.category,
                rewayah = excluded.rewayah,
                style = excluded.style,
                recording_type = excluded.recording_type,
                is_personal = excluded.is_personal,
                updated_at_ms = excluded.updated_at_ms",
            rusqlite::params![
                &upload.id,
                &upload.local_path,
                &upload.original_filename,
                upload.title.as_deref(),
                upload.reciter_id.as_deref(),
                upload.custom_reciter_id.as_deref(),
                upload.surah_number.map(i64::from),
                upload.start_verse.map(i64::from),
                upload.end_verse.map(i64::from),
                duration_i,
                upload.upload_type.map(UserUploadType::as_str),
                upload.category.map(UserUploadCategory::as_str),
                upload.rewayah.as_deref(),
                upload.style.as_deref(),
                upload.recording_type.map(UploadRecordingType::as_str),
                if upload.is_personal { 1i64 } else { 0i64 },
                upload.created_at_ms,
                upload.updated_at_ms,
            ],
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Loads one user upload by `id`.
    pub fn get_user_upload(&self, id: &str) -> BayaanResult<Option<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!("{USER_UPLOAD_SELECT} WHERE id = ?1"))
            .map_err(map_sqlite_err)?;
        let mut list = read_user_uploads(&mut stmt, [id])?;
        Ok(list.pop())
    }

    /// Lists all user audio uploads newest-first.
    pub fn list_user_uploads(&self) -> BayaanResult<Vec<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [])
    }

    /// Lists user uploads tagged with `surah_number`.
    pub fn list_user_uploads_by_surah(&self, surah_number: u16) -> BayaanResult<Vec<UserUpload>> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} WHERE surah_number = ?1 ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [i64::from(surah_number)])
    }

    /// Lists user uploads associated with a system reciter `reciter_id`.
    pub fn list_user_uploads_by_reciter(&self, reciter_id: &str) -> BayaanResult<Vec<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} WHERE reciter_id = ?1 ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [reciter_id])
    }

    /// Lists untagged user uploads (`upload_type IS NULL`).
    pub fn list_untagged_user_uploads(&self) -> BayaanResult<Vec<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} WHERE upload_type IS NULL ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [])
    }

    /// Deletes a user upload record by `id`.
    pub fn delete_user_upload(&self, id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM user_uploads WHERE id = ?1", [id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    // ── Offline Download Registry ───────────────────────────────────────────

    /// Inserts or updates an offline download pack entry.
    pub fn upsert_download_pack(&self, record: &DownloadPackRecord) -> BayaanResult<()> {
        if record.pack_id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "pack_id must be non-empty".to_owned(),
            });
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO offline_downloads (
                pack_id, kind, status, bytes_downloaded, total_bytes,
                local_path, sha256, metadata_json, error_message,
                created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
             ON CONFLICT(pack_id) DO UPDATE SET
                kind = excluded.kind,
                status = excluded.status,
                bytes_downloaded = excluded.bytes_downloaded,
                total_bytes = excluded.total_bytes,
                local_path = COALESCE(excluded.local_path, offline_downloads.local_path),
                sha256 = COALESCE(excluded.sha256, offline_downloads.sha256),
                metadata_json = excluded.metadata_json,
                error_message = excluded.error_message,
                updated_at_ms = excluded.updated_at_ms",
            (
                &record.pack_id,
                record.kind.as_str(),
                record.status.as_str(),
                i64::try_from(record.bytes_downloaded).unwrap_or(i64::MAX),
                i64::try_from(record.total_bytes).unwrap_or(i64::MAX),
                record.local_path.as_deref(),
                record.sha256.as_deref(),
                &record.metadata_json,
                record.error_message.as_deref(),
                record.created_at_ms,
                record.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Updates live byte progress and status for an in-flight download pack.
    pub fn update_download_progress(
        &self,
        pack_id: &str,
        status: DownloadStatus,
        bytes_downloaded: u64,
        total_bytes: u64,
        error_message: Option<&str>,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE offline_downloads
                    SET status = ?1, bytes_downloaded = ?2, total_bytes = ?3,
                        error_message = ?4, updated_at_ms = ?5
                  WHERE pack_id = ?6",
                (
                    status.as_str(),
                    i64::try_from(bytes_downloaded).unwrap_or(i64::MAX),
                    i64::try_from(total_bytes).unwrap_or(i64::MAX),
                    error_message,
                    updated_at_ms,
                    pack_id,
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Marks a download pack completed with its verified local path and optional SHA-256 checksum.
    pub fn mark_download_completed(
        &self,
        pack_id: &str,
        local_path: &str,
        total_bytes: u64,
        sha256: Option<&str>,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let total_i = i64::try_from(total_bytes).unwrap_or(i64::MAX);
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE offline_downloads
                    SET status = 'completed',
                        bytes_downloaded = ?1,
                        total_bytes = ?1,
                        local_path = ?2,
                        sha256 = COALESCE(?3, sha256),
                        error_message = NULL,
                        updated_at_ms = ?4
                  WHERE pack_id = ?5",
                (total_i, local_path, sha256, updated_at_ms, pack_id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Loads one download pack by `pack_id`.
    pub fn get_download_pack(&self, pack_id: &str) -> BayaanResult<Option<DownloadPackRecord>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!("{DOWNLOAD_PACK_SELECT} WHERE pack_id = ?1"))
            .map_err(map_sqlite_err)?;
        let mut list = read_download_packs(&mut stmt, [pack_id])?;
        Ok(list.pop())
    }

    /// Lists download packs optionally filtered by `kind` and/or `status`.
    pub fn list_download_packs(
        &self,
        kind: Option<DownloadPackKind>,
        status: Option<DownloadStatus>,
    ) -> BayaanResult<Vec<DownloadPackRecord>> {
        let conn = lock_mutex(&self.conn, "user")?;
        match (kind, status) {
            (Some(k), Some(s)) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} WHERE kind = ?1 AND status = ?2 ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, (k.as_str(), s.as_str()))
            }
            (Some(k), None) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} WHERE kind = ?1 ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, [k.as_str()])
            }
            (None, Some(s)) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} WHERE status = ?1 ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, [s.as_str()])
            }
            (None, None) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, [])
            }
        }
    }

    /// Deletes an offline download pack entry.
    pub fn delete_download_pack(&self, pack_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM offline_downloads WHERE pack_id = ?1",
                [pack_id],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Computes total storage consumed across all completed offline downloads by category.
    pub fn download_storage_summary(&self) -> BayaanResult<DownloadStorageSummary> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT kind, COUNT(*), COALESCE(SUM(CASE WHEN total_bytes > 0 THEN total_bytes ELSE bytes_downloaded END), 0)
                   FROM offline_downloads
                  WHERE status = 'completed'
                  GROUP BY kind",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut summary = DownloadStorageSummary::default();
        for row in rows {
            let (kind_str, count_i, bytes_i) = row.map_err(map_sqlite_err)?;
            let bytes = i64_to_u64_clamped(bytes_i);
            let count = i64_to_u32(count_i.max(0), "download_storage.count")?;
            summary.total_bytes = summary.total_bytes.saturating_add(bytes);
            summary.total_packs = summary.total_packs.saturating_add(count);
            if let Some(kind) = DownloadPackKind::parse(&kind_str) {
                match kind {
                    DownloadPackKind::AudioSurah => {
                        summary.audio_surah_bytes = summary.audio_surah_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Translation => {
                        summary.translation_bytes = summary.translation_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Tafseer => {
                        summary.tafseer_bytes = summary.tafseer_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Wbw => {
                        summary.wbw_bytes = summary.wbw_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::MushafDb => {
                        summary.mushaf_db_bytes = summary.mushaf_db_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Font => {
                        summary.font_bytes = summary.font_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Adhkar => {
                        summary.adhkar_bytes = summary.adhkar_bytes.saturating_add(bytes);
                    }
                }
            }
        }
        Ok(summary)
    }

    // ── User Preferences Store ──────────────────────────────────────────────

    /// Persists a user preference value (JSON-encoded string) keyed by `key`.
    pub fn set_preference(
        &self,
        key: &str,
        value_json: &str,
        updated_at_ms: i64,
    ) -> BayaanResult<()> {
        if key.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "preference key must be non-empty".to_owned(),
            });
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO user_preferences (key, value_json, updated_at_ms)
             VALUES (?1, ?2, ?3)
             ON CONFLICT(key) DO UPDATE SET
                value_json = excluded.value_json,
                updated_at_ms = excluded.updated_at_ms",
            (key, value_json, updated_at_ms),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Reads one stored preference value by `key`.
    pub fn get_preference(&self, key: &str) -> BayaanResult<Option<String>> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.query_row(
            "SELECT value_json FROM user_preferences WHERE key = ?1",
            [key],
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)
    }

    /// Lists all stored preferences sorted by key.
    pub fn list_preferences(&self) -> BayaanResult<Vec<(String, String)>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare("SELECT key, value_json FROM user_preferences ORDER BY key ASC")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r.map_err(map_sqlite_err)?);
        }
        Ok(out)
    }

    /// Deletes a stored preference by `key`.
    pub fn delete_preference(&self, key: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM user_preferences WHERE key = ?1", [key])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    // ── Production M7 Strict Flat Bookmarks, 5-Color Highlights & Multi-Verse Notes ──

    /// Idempotently adds a strict flat bookmark (`INSERT OR IGNORE`, ALWAYS `folder_id = NULL`,
    /// supports `"S:A"` and `"S:A:W"` Hafs storage anchors and `RewayahId`).
    ///
    /// Returns `true` if newly inserted, `false` if `verse_key` was already bookmarked.
    pub fn add_flat_bookmark(&self, bookmark: &FlatBookmark) -> BayaanResult<bool> {
        if bookmark.id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "bookmark id must be non-empty".to_owned(),
            });
        }
        let (surah, ayah, _) = validate_hafs_anchor(&bookmark.verse_key)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let inserted = conn
            .execute(
                "INSERT OR IGNORE INTO bookmarks (
                    id, verse_key, surah_number, ayah_number,
                    page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, ?6, ?7, ?8, ?9)",
                (
                    &bookmark.id,
                    bookmark.verse_key.trim(),
                    i64::from(surah),
                    i64::from(ayah),
                    bookmark.page_number.map(i64::from),
                    bookmark.label.as_deref(),
                    bookmark.rewayah_id.canonical_slug(),
                    bookmark.created_at_ms,
                    bookmark.updated_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(inserted > 0)
    }

    /// Removes a flat bookmark by Hafs storage anchor (`"S:A"` or `"S:A:W"`).
    pub fn remove_flat_bookmark(&self, verse_key: &str) -> BayaanResult<bool> {
        let _ = validate_hafs_anchor(verse_key)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM bookmarks WHERE verse_key = ?1",
                [verse_key.trim()],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Returns `true` if Hafs storage anchor `verse_key` (`"S:A"` or `"S:A:W"`) is bookmarked.
    pub fn is_flat_bookmarked(&self, verse_key: &str) -> BayaanResult<bool> {
        let _ = validate_hafs_anchor(verse_key)?;
        self.with_read_conn(|conn| {
            let found: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM bookmarks WHERE verse_key = ?1 LIMIT 1",
                    [verse_key.trim()],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            Ok(found.is_some())
        })
    }

    /// Lists all flat bookmarks chronologically newest-first (`ORDER BY created_at_ms DESC, id`).
    /// Zero `folder_id` columns read or exposed.
    pub fn list_flat_bookmarks(&self) -> BayaanResult<Vec<FlatBookmark>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, page_number, label,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM bookmarks
                      ORDER BY created_at_ms DESC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            read_flat_bookmarks(&mut stmt, [])
        })
    }

    /// Lists all flat bookmarks in `surah`, ordered ascending by ayah then anchor key.
    pub fn flat_bookmarks_for_surah(&self, surah: u16) -> BayaanResult<Vec<FlatBookmark>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, page_number, label,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM bookmarks
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC, verse_key ASC",
                )
                .map_err(map_sqlite_err)?;
            read_flat_bookmarks(&mut stmt, [i64::from(surah)])
        })
    }

    /// Returns total count of saved flat bookmarks.
    pub fn count_bookmarks(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM bookmarks", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "bookmarks.count")
        })
    }

    /// Upserts a single-verse 5-color highlight keyed by Hafs storage anchor `verse_key`,
    /// preserving original `id` and `created_at_ms` when changing color (matching `origin/develop`).
    pub fn upsert_annotated_highlight(
        &self,
        highlight: &AnnotatedHighlight,
    ) -> BayaanResult<AnnotatedHighlight> {
        if highlight.id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "highlight id must be non-empty".to_owned(),
            });
        }
        let (surah, ayah, _) = validate_hafs_anchor(&highlight.verse_key)?;
        let anchor = highlight.verse_key.trim();
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let existing = single_whole_verse_highlight(&tx, anchor)?;

        let saved = if let Some((existing_id, existing_created)) = existing {
            tx.execute(
                "UPDATE verse_highlights
                    SET color_hex = ?1,
                        page_number = COALESCE(?2, page_number),
                        rewayah_id = ?3,
                        updated_at_ms = ?4
                  WHERE id = ?5",
                (
                    highlight.color.hex(),
                    highlight.page_number.map(i64::from),
                    highlight.rewayah_id.canonical_slug(),
                    highlight.updated_at_ms,
                    &existing_id,
                ),
            )
            .map_err(map_sqlite_err)?;
            AnnotatedHighlight {
                id: existing_id,
                verse_key: anchor.to_owned(),
                surah_number: surah,
                ayah_number: ayah,
                color: highlight.color,
                page_number: highlight.page_number,
                rewayah_id: highlight.rewayah_id,
                created_at_ms: existing_created,
                updated_at_ms: highlight.updated_at_ms,
            }
        } else {
            tx.execute(
                "INSERT INTO verse_highlights (
                    id, verse_key, surah_number, ayah_number, page_number,
                    word_from, word_to, color_hex, rewayah_id, created_at_ms, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, NULL, ?6, ?7, ?8, ?9)",
                (
                    &highlight.id,
                    anchor,
                    i64::from(surah),
                    i64::from(ayah),
                    highlight.page_number.map(i64::from),
                    highlight.color.hex(),
                    highlight.rewayah_id.canonical_slug(),
                    highlight.created_at_ms,
                    highlight.updated_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
            AnnotatedHighlight {
                id: highlight.id.clone(),
                verse_key: anchor.to_owned(),
                surah_number: surah,
                ayah_number: ayah,
                color: highlight.color,
                page_number: highlight.page_number,
                rewayah_id: highlight.rewayah_id,
                created_at_ms: highlight.created_at_ms,
                updated_at_ms: highlight.updated_at_ms,
            }
        };

        tx.commit().map_err(map_sqlite_err)?;
        Ok(saved)
    }

    /// Deletes any highlight anchored at Hafs storage key `verse_key` (`"S:A"` or `"S:A:W"`).
    pub fn remove_highlight_by_anchor(&self, verse_key: &str) -> BayaanResult<bool> {
        let _ = validate_hafs_anchor(verse_key)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM verse_highlights WHERE verse_key = ?1",
                [verse_key.trim()],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Lists all 5-color verse highlights newest-first.
    pub fn list_annotated_highlights(&self) -> BayaanResult<Vec<AnnotatedHighlight>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, color_hex, page_number,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM verse_highlights
                      ORDER BY updated_at_ms DESC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            read_annotated_highlights(&mut stmt, [])
        })
    }

    /// Lists all 5-color verse highlights for `surah`, ordered ascending by ayah then anchor key.
    pub fn annotated_highlights_for_surah(
        &self,
        surah: u16,
    ) -> BayaanResult<Vec<AnnotatedHighlight>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, color_hex, page_number,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM verse_highlights
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC, verse_key ASC",
                )
                .map_err(map_sqlite_err)?;
            read_annotated_highlights(&mut stmt, [i64::from(surah)])
        })
    }

    /// Applies bookmark/highlight removals and inserts/upserts atomically in ONE SQLite transaction
    /// (deletes first, then inserts/upserts, carrying over `created_at_ms` for `created_at_of`
    /// anchors read before any write — exact `VerseAnnotationDatabaseService.ts` parity).
    pub fn apply_annotation_changes(
        &self,
        changes: &AnnotationBatchChanges,
        now_ms: i64,
    ) -> BayaanResult<()> {
        // Validate every anchor before opening a write transaction.
        let mut add_bm_parsed = Vec::with_capacity(changes.add_bookmarks.len());
        for bm in &changes.add_bookmarks {
            let (s, a, _) = validate_hafs_anchor(&bm.verse_key)?;
            add_bm_parsed.push((bm, s, a));
        }
        let mut upsert_hl_parsed = Vec::with_capacity(changes.upsert_highlights.len());
        for hl in &changes.upsert_highlights {
            let (s, a, _) = validate_hafs_anchor(&hl.verse_key)?;
            upsert_hl_parsed.push((hl, s, a));
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let mut carried_created_at: HashMap<String, i64> = HashMap::new();
        for (hl, _, _) in &upsert_hl_parsed {
            if let Some(source_key) = hl.created_at_of.as_deref()
                && !source_key.is_empty()
                && !carried_created_at.contains_key(source_key)
                && let Ok(ts) = tx.query_row(
                    "SELECT created_at_ms FROM verse_highlights WHERE verse_key = ?1 LIMIT 1",
                    [source_key],
                    |row| row.get::<_, i64>(0),
                )
            {
                carried_created_at.insert(source_key.to_owned(), ts);
            }
        }

        for vk in &changes.remove_bookmarks {
            tx.execute("DELETE FROM bookmarks WHERE verse_key = ?1", [vk.trim()])
                .map_err(map_sqlite_err)?;
        }
        for vk in &changes.remove_highlights {
            tx.execute(
                "DELETE FROM verse_highlights WHERE verse_key = ?1",
                [vk.trim()],
            )
            .map_err(map_sqlite_err)?;
        }

        for (idx, (bm, surah, ayah)) in add_bm_parsed.into_iter().enumerate() {
            let anchor = bm.verse_key.trim();
            let id = format!("bm_{}_{now_ms}_{idx}", anchor.replace(':', "_"));
            tx.execute(
                "INSERT OR IGNORE INTO bookmarks (
                    id, verse_key, surah_number, ayah_number,
                    page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, ?6, ?7, ?8, ?9)",
                (
                    id,
                    anchor,
                    i64::from(surah),
                    i64::from(ayah),
                    bm.page_number.map(i64::from),
                    bm.label.as_deref(),
                    bm.rewayah_id.canonical_slug(),
                    now_ms,
                    now_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
        }

        for (idx, (hl, surah, ayah)) in upsert_hl_parsed.into_iter().enumerate() {
            let anchor = hl.verse_key.trim();
            let carried = hl
                .created_at_of
                .as_deref()
                .and_then(|k| carried_created_at.get(k).copied())
                .unwrap_or(now_ms);
            if let Some((existing_id, _)) = single_whole_verse_highlight(&tx, anchor)? {
                tx.execute(
                    "UPDATE verse_highlights
                        SET color_hex = ?1,
                            page_number = COALESCE(?2, page_number),
                            rewayah_id = ?3,
                            updated_at_ms = ?4
                      WHERE id = ?5",
                    (
                        hl.color.hex(),
                        hl.page_number.map(i64::from),
                        hl.rewayah_id.canonical_slug(),
                        now_ms,
                        existing_id,
                    ),
                )
                .map_err(map_sqlite_err)?;
            } else {
                let id = format!("hl_{}_{now_ms}_{idx}", anchor.replace(':', "_"));
                tx.execute(
                    "INSERT INTO verse_highlights (
                        id, verse_key, surah_number, ayah_number, page_number,
                        word_from, word_to, color_hex, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, NULL, ?6, ?7, ?8, ?9)",
                    (
                        id,
                        anchor,
                        i64::from(surah),
                        i64::from(ayah),
                        hl.page_number.map(i64::from),
                        hl.color.hex(),
                        hl.rewayah_id.canonical_slug(),
                        carried,
                        now_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Inserts or updates a [`MultiVerseNote`] (supports multiple notes per verse, multi-verse
    /// comma-separated `verse_keys`, and `rewayah_id`).
    pub fn add_multi_verse_note(&self, note: &MultiVerseNote) -> BayaanResult<()> {
        if note.id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "note id must be non-empty".to_owned(),
            });
        }
        let (surah, ayah, _) = validate_hafs_anchor(&note.verse_key)?;
        let mut cleaned_keys = Vec::with_capacity(note.verse_keys.len());
        for vk in &note.verse_keys {
            let trimmed = vk.trim();
            if trimmed.is_empty() {
                continue;
            }
            let _ = validate_hafs_anchor(trimmed)?;
            cleaned_keys.push(trimmed.to_owned());
        }
        let verse_keys_csv = if cleaned_keys.is_empty() {
            None
        } else {
            Some(cleaned_keys.join(","))
        };
        let tags_json =
            serde_json::to_string(&note.tags).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize note tags: {e}"),
            })?;

        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO verse_notes (
                id, verse_key, surah_number, ayah_number, body, tags_json,
                verse_keys, rewayah_id, created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
             ON CONFLICT(id) DO UPDATE SET
                verse_key = excluded.verse_key,
                surah_number = excluded.surah_number,
                ayah_number = excluded.ayah_number,
                body = excluded.body,
                tags_json = excluded.tags_json,
                verse_keys = excluded.verse_keys,
                rewayah_id = excluded.rewayah_id,
                updated_at_ms = excluded.updated_at_ms",
            (
                &note.id,
                note.verse_key.trim(),
                i64::from(surah),
                i64::from(ayah),
                &note.content,
                tags_json,
                verse_keys_csv.as_deref(),
                note.rewayah_id.canonical_slug(),
                note.created_at_ms,
                note.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Updates the body text of an existing note by `note_id`, bumping `updated_at_ms`.
    pub fn update_note_content(
        &self,
        note_id: &str,
        content: &str,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE verse_notes SET body = ?1, updated_at_ms = ?2 WHERE id = ?3",
                (content, updated_at_ms, note_id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Loads one [`MultiVerseNote`] by `note_id`.
    pub fn get_multi_verse_note(&self, note_id: &str) -> BayaanResult<Option<MultiVerseNote>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!("{MULTI_VERSE_NOTE_SELECT} WHERE id = ?1"))
                .map_err(map_sqlite_err)?;
            let mut list = read_multi_verse_notes(&mut stmt, [note_id])?;
            Ok(list.pop())
        })
    }

    /// Lists all [`MultiVerseNote`] rows ordered by `updated_at_ms DESC, id ASC`.
    pub fn list_multi_verse_notes(&self) -> BayaanResult<Vec<MultiVerseNote>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{MULTI_VERSE_NOTE_SELECT} ORDER BY updated_at_ms DESC, id ASC"
                ))
                .map_err(map_sqlite_err)?;
            read_multi_verse_notes(&mut stmt, [])
        })
    }

    /// Lists all notes covering Hafs storage anchor `verse_key` (matching either primary
    /// `verse_key` or multi-verse CSV `verse_keys`), ordered by `created_at_ms DESC, id ASC`.
    pub fn multi_verse_notes_for_verse(
        &self,
        verse_key: &str,
    ) -> BayaanResult<Vec<MultiVerseNote>> {
        let _ = validate_hafs_anchor(verse_key)?;
        let anchor = verse_key.trim();
        let like_pattern = format!("%,{anchor},%");
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{MULTI_VERSE_NOTE_SELECT}
                      WHERE verse_key = ?1
                         OR (verse_keys IS NOT NULL AND (',' || verse_keys || ',') LIKE ?2)
                      ORDER BY created_at_ms DESC, id ASC"
                ))
                .map_err(map_sqlite_err)?;
            read_multi_verse_notes(&mut stmt, (anchor, &like_pattern))
        })
    }

    /// Counts all notes covering Hafs storage anchor `verse_key` (primary or multi-verse CSV).
    pub fn multi_verse_notes_count_for_verse(&self, verse_key: &str) -> BayaanResult<u32> {
        let _ = validate_hafs_anchor(verse_key)?;
        let anchor = verse_key.trim();
        let like_pattern = format!("%,{anchor},%");
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row(
                    "SELECT COUNT(*) FROM verse_notes
                      WHERE verse_key = ?1
                         OR (verse_keys IS NOT NULL AND (',' || verse_keys || ',') LIKE ?2)",
                    (anchor, &like_pattern),
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "verse_notes.count")
        })
    }

    /// Lists all [`MultiVerseNote`] rows anchored in `surah`, ordered by `ayah_number ASC`.
    pub fn multi_verse_notes_for_surah(&self, surah: u16) -> BayaanResult<Vec<MultiVerseNote>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{MULTI_VERSE_NOTE_SELECT}
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC, created_at_ms DESC, id ASC"
                ))
                .map_err(map_sqlite_err)?;
            read_multi_verse_notes(&mut stmt, [i64::from(surah)])
        })
    }

    /// Returns total count of saved reflection notes.
    pub fn count_notes(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM verse_notes", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "verse_notes.count")
        })
    }

    /// Batch-fetches flat bookmarks, multi-verse notes, and 5-color highlights for `surah`.
    pub fn annotations_for_surah(&self, surah: u16) -> BayaanResult<SurahAnnotationsBundle> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        Ok(SurahAnnotationsBundle {
            bookmarks: self.flat_bookmarks_for_surah(surah)?,
            notes: self.multi_verse_notes_for_surah(surah)?,
            highlights: self.annotated_highlights_for_surah(surah)?,
        })
    }

    /// Maps the stored annotations of `surah` onto the verses of the shown rewayah (`units`), as RN
    /// `unitAnnotations.ts::deriveUnitAnnotations`. Rows are saved at Hafs anchors, and one of them
    /// can mark several verses, or a part of a Hafs verse.
    ///
    /// Removing a mark from a verse means deleting all of its `bookmark_row_keys` or
    /// `highlight_row_keys` (see [`Self::apply_annotation_changes`]). Only marked verses are
    /// returned, in reading order. In Hafs, only rows saved for the whole verse mark it, as in RN.
    pub fn unit_annotations_for_surah(
        &self,
        units: &RewayahVerseUnits,
        surah: u16,
    ) -> BayaanResult<Vec<UnitAnnotationMarks>> {
        let rows = self.annotations_for_surah(surah)?;
        let marked = |verse_key: &str, rewayah_id: RewayahId| -> Vec<VerseUnit> {
            if units.rewayah() == RewayahId::Hafs {
                return units.unit_by_key(verse_key).cloned().into_iter().collect();
            }
            let row = StoredVerseRef {
                verse_key,
                rewayah_id: Some(rewayah_id),
            };
            units.units_for_stored_verse(row, None).units
        };
        fn marks_of<'a>(
            out: &'a mut BTreeMap<usize, UnitAnnotationMarks>,
            unit: &VerseUnit,
        ) -> &'a mut UnitAnnotationMarks {
            out.entry(unit.index)
                .or_insert_with(|| UnitAnnotationMarks {
                    unit_key: unit.key.clone(),
                    ..UnitAnnotationMarks::default()
                })
        }

        let mut out = BTreeMap::new();
        for row in &rows.bookmarks {
            for unit in marked(&row.verse_key, row.rewayah_id) {
                marks_of(&mut out, &unit)
                    .bookmark_row_keys
                    .push(row.verse_key.clone());
            }
        }
        for note in &rows.notes {
            let anchors = std::iter::once(&note.verse_key).chain(&note.verse_keys);
            for unit in anchors.flat_map(|key| marked(key, note.rewayah_id)) {
                let ids = &mut marks_of(&mut out, &unit).note_ids;
                if !ids.contains(&note.id) {
                    ids.push(note.id.clone());
                }
            }
        }
        // The colour a verse shows: the row at its own anchor, then other rows of the shown
        // rewayah, Hafs rows, and rows of other rewayat; ties go to the earlier anchor.
        let mut shown: HashMap<usize, (u8, Reverse<u32>)> = HashMap::new();
        for row in &rows.highlights {
            let order = units.word_id_for_anchor(&row.verse_key).unwrap_or(u32::MAX);
            for unit in marked(&row.verse_key, row.rewayah_id) {
                let rank = if row.rewayah_id != units.rewayah() {
                    u8::from(row.rewayah_id == RewayahId::Hafs)
                } else if units.hafs_anchor(&unit)?.key == row.verse_key {
                    3
                } else {
                    2
                };
                let marks = marks_of(&mut out, &unit);
                if !marks.highlight_row_keys.contains(&row.verse_key) {
                    marks.highlight_row_keys.push(row.verse_key.clone());
                }
                let priority = (rank, Reverse(order));
                if shown.get(&unit.index).is_none_or(|best| priority > *best) {
                    shown.insert(unit.index, priority);
                    marks.highlight_color = Some(row.color);
                }
            }
        }
        Ok(out.into_values().collect())
    }

    /// Returns live counts for all 7 Collection screen categories (`origin/develop` order;
    /// zero Highlights category per `no_highlights_collection_screen_invariant`).
    pub fn collection_counts(&self) -> BayaanResult<CollectionCounts> {
        self.with_read_conn(|conn| {
            let count_table = |sql: &str, label: &str| -> BayaanResult<u32> {
                let n: i64 = conn
                    .query_row(sql, [], |row| row.get(0))
                    .map_err(map_sqlite_err)?;
                i64_to_u32(n.max(0), label)
            };
            Ok(CollectionCounts {
                playlists: count_table("SELECT COUNT(*) FROM playlists", "playlists.count")?,
                favorite_reciters: count_table(
                    "SELECT COUNT(*) FROM favorite_reciters",
                    "favorite_reciters.count",
                )?,
                downloads: count_table(
                    "SELECT COUNT(*) FROM downloaded_surahs",
                    "downloaded_surahs.count",
                )?,
                loved_surahs: count_table(
                    "SELECT COUNT(*) FROM favorite_surahs",
                    "favorite_surahs.count",
                )?,
                bookmarks: count_table("SELECT COUNT(*) FROM bookmarks", "bookmarks.count")?,
                notes: count_table("SELECT COUNT(*) FROM verse_notes", "verse_notes.count")?,
                uploads: count_table("SELECT COUNT(*) FROM user_uploads", "user_uploads.count")?,
            })
        })
    }

    // ── Search History & Recent Search Items (for M5) ───────────────────────

    /// Pushes a query to the front of `scope`'s case-insensitively deduplicated search history,
    /// pruning oldest rows beyond `max_items` (minimum 1, default [`SEARCH_HISTORY_MAX_ITEMS`]).
    pub fn push_search_history(
        &self,
        scope: &str,
        query: &str,
        payload_json: Option<&str>,
        max_items: usize,
        now_ms: i64,
    ) -> BayaanResult<Vec<SearchHistoryEntry>> {
        let scope_clean = scope.trim();
        if scope_clean.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "search history scope must be non-empty".to_owned(),
            });
        }
        let query_clean = query.trim();
        let cap = max_items.max(1);
        if query_clean.is_empty() {
            return self.list_search_history(scope_clean, cap);
        }
        let query_norm = query_clean.to_lowercase();

        {
            let mut conn = lock_mutex(&self.conn, "user")?;
            let tx = conn.transaction().map_err(map_sqlite_err)?;
            // The new entry is always first, even if the clock was ahead when older ones were saved.
            let newest_other: Option<i64> = tx
                .query_row(
                    "SELECT MAX(updated_at_ms) FROM search_history
                      WHERE scope = ?1 AND query_norm != ?2",
                    (scope_clean, &query_norm),
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            let updated_at_ms = newest_other.map_or(now_ms, |ts| now_ms.max(ts.saturating_add(1)));
            tx.execute(
                "INSERT INTO search_history (scope, query, query_norm, payload_json, updated_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT(scope, query_norm) DO UPDATE SET
                    query = excluded.query,
                    payload_json = COALESCE(excluded.payload_json, search_history.payload_json),
                    updated_at_ms = excluded.updated_at_ms",
                (
                    scope_clean,
                    query_clean,
                    &query_norm,
                    payload_json,
                    updated_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;

            tx.execute(
                "DELETE FROM search_history
                  WHERE scope = ?1
                    AND query_norm NOT IN (
                        SELECT query_norm FROM search_history
                         WHERE scope = ?1
                         ORDER BY updated_at_ms DESC, query_norm ASC
                         LIMIT ?2
                    )",
                (scope_clean, i64::try_from(cap).unwrap_or(i64::MAX)),
            )
            .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
        }

        self.list_search_history(scope_clean, cap)
    }

    /// Lists search history entries for `scope` newest-first.
    pub fn list_search_history(
        &self,
        scope: &str,
        limit: usize,
    ) -> BayaanResult<Vec<SearchHistoryEntry>> {
        let scope_clean = scope.trim();
        if scope_clean.is_empty() || limit == 0 {
            return Ok(Vec::new());
        }
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT scope, query, payload_json, updated_at_ms
                       FROM search_history
                      WHERE scope = ?1
                      ORDER BY updated_at_ms DESC, query ASC
                      LIMIT ?2",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map(
                    (scope_clean, i64::try_from(limit).unwrap_or(i64::MAX)),
                    |row| {
                        Ok(SearchHistoryEntry {
                            scope: row.get(0)?,
                            query: row.get(1)?,
                            payload_json: row.get(2)?,
                            updated_at_ms: row.get(3)?,
                        })
                    },
                )
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for r in rows {
                out.push(r.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })
    }

    /// Removes one search query from `scope`'s history (case-insensitive).
    pub fn remove_search_history_entry(&self, scope: &str, query: &str) -> BayaanResult<bool> {
        let scope_clean = scope.trim();
        let query_norm = query.trim().to_lowercase();
        if scope_clean.is_empty() || query_norm.is_empty() {
            return Ok(false);
        }
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM search_history WHERE scope = ?1 AND query_norm = ?2",
                (scope_clean, &query_norm),
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Clears all search history entries for `scope`. Returns count removed.
    pub fn clear_search_history(&self, scope: &str) -> BayaanResult<usize> {
        let scope_clean = scope.trim();
        if scope_clean.is_empty() {
            return Ok(0);
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute("DELETE FROM search_history WHERE scope = ?1", [scope_clean])
            .map_err(map_sqlite_err)
    }

    /// Pushes a typed recent search item (Surah / Reciter / Verse with matched positions) to
    /// the front of the deduplicated recents list, capped at [`RECENT_SEARCH_ITEMS_MAX`] (10).
    pub fn push_recent_search_item(
        &self,
        item: &RecentSearchItem,
    ) -> BayaanResult<Vec<RecentSearchItem>> {
        let target = item.target_id.trim();
        if target.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "recent search target_id must be non-empty".to_owned(),
            });
        }
        let key = format!("{}:{target}", item.kind.as_str());
        let encoded = serde_json::to_string(item).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to serialize recent search item: {e}"),
        })?;
        let _ = self.push_search_history(
            RECENT_SEARCH_ITEMS_SCOPE,
            &key,
            Some(&encoded),
            RECENT_SEARCH_ITEMS_MAX,
            item.timestamp_ms,
        )?;
        self.list_recent_search_items()
    }

    /// Lists typed recent search items newest-first (max [`RECENT_SEARCH_ITEMS_MAX`] = 10).
    pub fn list_recent_search_items(&self) -> BayaanResult<Vec<RecentSearchItem>> {
        let rows = self.list_search_history(RECENT_SEARCH_ITEMS_SCOPE, RECENT_SEARCH_ITEMS_MAX)?;
        let mut out = Vec::with_capacity(rows.len());
        for row in rows {
            if let Some(raw) = row.payload_json
                && let Ok(parsed) = serde_json::from_str::<RecentSearchItem>(&raw)
            {
                out.push(parsed);
            }
        }
        Ok(out)
    }

    /// Removes one typed recent search item by `(kind, target_id)`.
    pub fn remove_recent_search_item(
        &self,
        kind: RecentSearchItemKind,
        target_id: &str,
    ) -> BayaanResult<bool> {
        let key = format!("{}:{}", kind.as_str(), target_id.trim());
        self.remove_search_history_entry(RECENT_SEARCH_ITEMS_SCOPE, &key)
    }

    /// Clears all typed recent search items.
    pub fn clear_recent_search_items(&self) -> BayaanResult<usize> {
        self.clear_search_history(RECENT_SEARCH_ITEMS_SCOPE)
    }

    // ── Uploaded Audio Full `uploads.db` Parity, Organize, Cascade, Orphans & ShareExtension ──

    /// Loads one custom reciter by `id` (`UploadsDatabaseService.ts::getCustomReciterById`).
    pub fn get_custom_reciter(&self, id: &str) -> BayaanResult<Option<CustomReciter>> {
        self.with_read_conn(|conn| {
            conn.query_row(
                "SELECT id, name, image_uri, created_at_ms FROM custom_reciters WHERE id = ?1",
                [id],
                |row| {
                    Ok(CustomReciter {
                        id: row.get(0)?,
                        name: row.get(1)?,
                        image_uri: row.get(2)?,
                        created_at_ms: row.get(3)?,
                    })
                },
            )
            .optional()
            .map_err(map_sqlite_err)
        })
    }

    /// Lists uploads associated with a custom reciter (`UploadsDatabaseService.ts::getByCustomReciter`).
    pub fn list_user_uploads_by_custom_reciter(
        &self,
        custom_reciter_id: &str,
    ) -> BayaanResult<Vec<UserUpload>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{USER_UPLOAD_SELECT} WHERE custom_reciter_id = ?1 ORDER BY created_at_ms DESC, id"
                ))
                .map_err(map_sqlite_err)?;
            read_user_uploads(&mut stmt, [custom_reciter_id])
        })
    }

    /// Lists uploads matching `upload_type` (`UploadsDatabaseService.ts::getByType`).
    pub fn list_user_uploads_by_type(
        &self,
        upload_type: UserUploadType,
    ) -> BayaanResult<Vec<UserUpload>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{USER_UPLOAD_SELECT} WHERE upload_type = ?1 ORDER BY created_at_ms DESC, id"
                ))
                .map_err(map_sqlite_err)?;
            read_user_uploads(&mut stmt, [upload_type.as_str()])
        })
    }

    /// Lists non-surah (`upload_type = 'other'`) uploads (`UploadsDatabaseService.ts::getOther`).
    pub fn list_other_user_uploads(&self) -> BayaanResult<Vec<UserUpload>> {
        self.list_user_uploads_by_type(UserUploadType::Other)
    }

    /// Returns total count of uploaded audio records (`UploadsDatabaseService.ts::getTotalCount`).
    pub fn count_user_uploads(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM user_uploads", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "user_uploads.count")
        })
    }

    /// Applies an [`OrganizeRecitationSheet`]-compatible metadata update to an existing upload
    /// (validating surah/verse bounds, supporting explicit clear of optional fields) and returns
    /// the updated [`UserUpload`]. A new title is cut at [`UPLOAD_OTHER_TITLE_MAX_LEN`] characters,
    /// as RN's `maxLength` does; the imported file name, which may be longer, is kept.
    pub fn organize_user_upload(
        &self,
        id: &str,
        update: &UserUploadOrganizeUpdate,
        updated_at_ms: i64,
    ) -> BayaanResult<Option<UserUpload>> {
        let Some(mut upload) = self.get_user_upload(id)? else {
            return Ok(None);
        };

        let stored_title = upload.title.clone();
        apply_field_patch(&mut upload.upload_type, &update.upload_type);
        apply_field_patch(&mut upload.title, &update.title);
        apply_field_patch(&mut upload.category, &update.category);
        apply_field_patch(&mut upload.reciter_id, &update.reciter_id);
        apply_field_patch(&mut upload.custom_reciter_id, &update.custom_reciter_id);
        apply_field_patch(&mut upload.surah_number, &update.surah_number);
        apply_field_patch(&mut upload.start_verse, &update.start_verse);
        apply_field_patch(&mut upload.end_verse, &update.end_verse);
        apply_field_patch(&mut upload.rewayah, &update.rewayah);
        apply_field_patch(&mut upload.style, &update.style);
        apply_field_patch(&mut upload.recording_type, &update.recording_type);
        apply_field_patch(&mut upload.duration_ms, &update.duration_ms);
        if let Some(personal) = update.is_personal {
            upload.is_personal = personal;
        }

        if let Some(title) = upload.title.take() {
            let trimmed = title.trim();
            let kept = if stored_title.as_deref().map(str::trim) == Some(trimmed) {
                trimmed.to_owned()
            } else {
                let cut: String = trimmed.chars().take(UPLOAD_OTHER_TITLE_MAX_LEN).collect();
                cut.trim_end().to_owned()
            };
            upload.title = (!kept.is_empty()).then_some(kept);
        }

        if let (Some(start), Some(end)) = (upload.start_verse, upload.end_verse)
            && start > end
        {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid verse range {start}..={end}: start_verse > end_verse"),
            });
        }

        upload.updated_at_ms = updated_at_ms;
        self.upsert_user_upload(&upload)?;
        Ok(Some(upload))
    }

    /// Atomically deletes the specified uploads and cascades removals across `favorite_surahs`
    /// (Loved), `playlist_items`, and `listening_history` (`forgetDeletedUploads.ts`), returning
    /// the local filenames so the caller can delete them from `Documents/user-recitations/`.
    pub fn delete_user_uploads_cascade(
        &self,
        upload_ids: &[&str],
    ) -> BayaanResult<UploadDeletionCascadeReport> {
        if upload_ids.is_empty() {
            return Ok(UploadDeletionCascadeReport::default());
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let mut report = UploadDeletionCascadeReport::default();

        for &uid in upload_ids {
            if uid.trim().is_empty() {
                continue;
            }
            if let Some(local_path) = tx
                .query_row(
                    "SELECT local_path FROM user_uploads WHERE id = ?1",
                    [uid],
                    |row| row.get::<_, String>(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            {
                report.file_paths_to_delete.push(local_path);
            }
            report.uploads_deleted += tx
                .execute("DELETE FROM user_uploads WHERE id = ?1", [uid])
                .map_err(map_sqlite_err)?;
            report.loved_removed += tx
                .execute(
                    "DELETE FROM favorite_surahs WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
            report.playlist_items_removed += tx
                .execute(
                    "DELETE FROM playlist_items WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
            report.listening_history_removed += tx
                .execute(
                    "DELETE FROM listening_history WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(report)
    }

    /// Atomically deletes ALL uploaded audio records and cascades removals across Loved,
    /// playlists, and listening history ("Remove All Uploads").
    pub fn delete_all_user_uploads_cascade(&self) -> BayaanResult<UploadDeletionCascadeReport> {
        let all_ids: Vec<String> = self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare("SELECT id FROM user_uploads ORDER BY created_at_ms DESC")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for r in rows {
                out.push(r.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })?;
        let refs: Vec<&str> = all_ids.iter().map(String::as_str).collect();
        self.delete_user_uploads_cascade(&refs)
    }

    /// Returns `true` if no upload orphan check has ever run OR `> 7 days` have elapsed since the
    /// last check (`UploadsService.ts::maybeRunOrphanCleanup`).
    pub fn should_run_upload_orphan_check(&self, now_ms: i64) -> BayaanResult<bool> {
        let Some(last_ms) = self
            .get_user_meta(UPLOAD_ORPHAN_CHECK_META_KEY)?
            .and_then(|s| s.trim().parse::<i64>().ok())
        else {
            return Ok(true);
        };
        Ok(now_ms.saturating_sub(last_ms) > UPLOAD_ORPHAN_CHECK_INTERVAL_MS)
    }

    /// Records `now_ms` as the timestamp of the latest upload orphan file check.
    pub fn mark_upload_orphan_check_ran(&self, now_ms: i64) -> BayaanResult<()> {
        self.set_user_meta(UPLOAD_ORPHAN_CHECK_META_KEY, &now_ms.to_string())
    }

    /// Scans `uploads_dir` (`Documents/user-recitations/`) against all tracked `user_uploads`
    /// rows to identify unreferenced orphan files on disk and missing tracked files
    /// (`UploadsService.ts::cleanupOrphanFiles`).
    pub fn detect_orphan_upload_files(
        &self,
        uploads_dir: &Path,
    ) -> BayaanResult<UploadOrphanReport> {
        // Directory first, rows second: a file whose row is committed in between is tracked.
        let mut files: Vec<(PathBuf, String)> = Vec::new();
        if let Ok(entries) = std::fs::read_dir(uploads_dir) {
            for path in entries.flatten().map(|entry| entry.path()) {
                if path.is_file()
                    && let Some(name) = path.file_name().and_then(|n| n.to_str())
                {
                    let name = name.to_owned();
                    files.push((path, name));
                }
            }
        }

        let tracked: Vec<(String, String)> = self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare("SELECT id, local_path FROM user_uploads")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for r in rows {
                out.push(r.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })?;

        let mut known_filenames: HashSet<String> = HashSet::with_capacity(tracked.len());
        let mut report = UploadOrphanReport::default();

        for (id, local_path) in &tracked {
            let fname = extract_basename(local_path);
            known_filenames.insert(fname.to_owned());
            let disk_path = uploads_dir.join(fname);
            match std::fs::metadata(&disk_path) {
                Ok(meta) if meta.is_file() => {
                    report.tracked_file_count += 1;
                    report.tracked_total_bytes =
                        report.tracked_total_bytes.saturating_add(meta.len());
                }
                _ => {
                    report.missing_tracked_ids.push(id.clone());
                }
            }
        }
        report.missing_tracked_ids.sort();

        for (path, name) in files {
            if !known_filenames.contains(&name) {
                let bytes = std::fs::metadata(&path).map_or(0, |m| m.len());
                report.orphan_bytes = report.orphan_bytes.saturating_add(bytes);
                report
                    .orphan_paths
                    .push(path.to_string_lossy().into_owned());
            }
        }
        report.orphan_paths.sort();

        Ok(report)
    }

    /// Computes total storage consumed on disk by tracked files in `Documents/user-recitations/`
    /// (`UploadsService.ts::getTotalStorageSize`).
    pub fn compute_uploads_storage_bytes(&self, documents_dir: &Path) -> BayaanResult<u64> {
        let uploads_dir = documents_dir.join(UPLOADS_SUBDIR);
        let report = self.detect_orphan_upload_files(&uploads_dir)?;
        Ok(report.tracked_total_bytes)
    }

    /// Persists an incoming iOS ShareExtension handoff envelope, deduplicating by `nonce` so
    /// repeated launch / re-render events never double-import (`app/_layout.tsx::shareImportRunningRef`).
    ///
    /// Returns `true` if newly recorded, `false` if this `nonce` was already recorded.
    pub fn record_share_extension_handoff(
        &self,
        id: &str,
        handoff: &ShareExtensionHandoff,
        received_at_ms: i64,
    ) -> BayaanResult<bool> {
        if id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "share extension handoff id must be non-empty".to_owned(),
            });
        }
        let files_json = serde_json::to_string(&handoff.audio_files).map_err(|e| {
            BayaanError::SerializationError {
                message: format!("failed to serialize share extension files: {e}"),
            }
        })?;
        let conn = lock_mutex(&self.conn, "user")?;
        if let Some(nonce) = handoff.nonce.as_deref().filter(|s| !s.trim().is_empty()) {
            let exists: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM share_extension_handoffs WHERE nonce = ?1 LIMIT 1",
                    [nonce],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if exists.is_some() {
                return Ok(false);
            }
        }
        let changed = conn
            .execute(
                "INSERT OR IGNORE INTO share_extension_handoffs (
                    id, nonce, app_group_id, defaults_key, redirect_type,
                    files_json, skipped_non_audio_count, received_at_ms, processed_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, NULL)",
                (
                    id,
                    handoff.nonce.as_deref(),
                    &handoff.app_group_id,
                    &handoff.defaults_key,
                    handoff.redirect_type.as_deref(),
                    &files_json,
                    i64::try_from(handoff.skipped_non_audio_count).unwrap_or(i64::MAX),
                    received_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(changed > 0)
    }

    /// Lists unprocessed ShareExtension handoff records in FIFO arrival order.
    pub fn list_pending_share_extension_handoffs(
        &self,
    ) -> BayaanResult<Vec<ShareExtensionHandoffRecord>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, nonce, app_group_id, defaults_key, redirect_type,
                            files_json, skipped_non_audio_count, received_at_ms, processed_at_ms
                       FROM share_extension_handoffs
                      WHERE processed_at_ms IS NULL
                      ORDER BY received_at_ms ASC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, Option<String>>(1)?,
                        row.get::<_, String>(2)?,
                        row.get::<_, String>(3)?,
                        row.get::<_, Option<String>>(4)?,
                        row.get::<_, String>(5)?,
                        row.get::<_, i64>(6)?,
                        row.get::<_, i64>(7)?,
                        row.get::<_, Option<i64>>(8)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            let mut out = Vec::new();
            for row in rows {
                let (
                    id,
                    nonce,
                    app_group_id,
                    defaults_key,
                    redirect_type,
                    files_json,
                    skipped_i,
                    received_at_ms,
                    processed_at_ms,
                ) = row.map_err(map_sqlite_err)?;
                let audio_files: Vec<ShareExtensionMediaFile> =
                    serde_json::from_str(&files_json).unwrap_or_default();
                out.push(ShareExtensionHandoffRecord {
                    id,
                    handoff: ShareExtensionHandoff {
                        app_group_id,
                        defaults_key,
                        nonce,
                        redirect_type,
                        audio_files,
                        skipped_non_audio_count: usize::try_from(skipped_i.max(0)).unwrap_or(0),
                    },
                    received_at_ms,
                    processed_at_ms,
                });
            }
            Ok(out)
        })
    }

    /// Marks a persisted ShareExtension handoff as processed.
    pub fn mark_share_extension_handoff_processed(
        &self,
        id: &str,
        processed_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE share_extension_handoffs SET processed_at_ms = ?1 WHERE id = ?2",
                (processed_at_ms, id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }
}

// ── Schema v2 Migration Helper ──────────────────────────────────────────────

pub(crate) fn run_v2_migration(conn: &mut Connection) -> BayaanResult<()> {
    let tx = conn.transaction().map_err(map_sqlite_err)?;

    tx.execute_batch(
        "CREATE TABLE IF NOT EXISTS bookmark_folders (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            color TEXT NOT NULL DEFAULT '#10B981',
            icon TEXT,
            sort_order INTEGER NOT NULL DEFAULT 0,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );

         CREATE TABLE IF NOT EXISTS favorite_surahs (
            id TEXT PRIMARY KEY,
            surah_number INTEGER NOT NULL,
            reciter_id TEXT NOT NULL DEFAULT '',
            rewayat_id TEXT NOT NULL DEFAULT '',
            user_recitation_id TEXT,
            created_at_ms INTEGER NOT NULL,
            UNIQUE(surah_number, reciter_id, rewayat_id)
         );
         CREATE INDEX IF NOT EXISTS idx_favorite_surahs_surah
            ON favorite_surahs(surah_number);

         CREATE TABLE IF NOT EXISTS favorite_adhkar (
            dhikr_id TEXT PRIMARY KEY,
            created_at_ms INTEGER NOT NULL
         );

         CREATE TABLE IF NOT EXISTS tasbih_daily_counts (
            dhikr_key TEXT NOT NULL,
            date_ymd TEXT NOT NULL,
            count INTEGER NOT NULL DEFAULT 0,
            target_count INTEGER NOT NULL DEFAULT 1,
            completed INTEGER NOT NULL DEFAULT 0,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (dhikr_key, date_ymd)
         );
         CREATE INDEX IF NOT EXISTS idx_tasbih_daily_date
            ON tasbih_daily_counts(date_ymd);

         CREATE TABLE IF NOT EXISTS listening_history (
            id TEXT PRIMARY KEY,
            reciter_id TEXT NOT NULL,
            rewayat_id TEXT NOT NULL DEFAULT '',
            surah_number INTEGER NOT NULL DEFAULT 0,
            position_ms INTEGER NOT NULL DEFAULT 0,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            is_user_upload INTEGER NOT NULL DEFAULT 0,
            user_recitation_id TEXT,
            title_override TEXT,
            artist_override TEXT,
            play_count INTEGER NOT NULL DEFAULT 1,
            updated_at_ms INTEGER NOT NULL
         );
         CREATE INDEX IF NOT EXISTS idx_listening_history_updated
            ON listening_history(updated_at_ms DESC);
         CREATE INDEX IF NOT EXISTS idx_listening_history_reciter_surah
            ON listening_history(reciter_id, rewayat_id, surah_number);

         CREATE TABLE IF NOT EXISTS khatmah_plans (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            start_page INTEGER NOT NULL DEFAULT 1,
            end_page INTEGER NOT NULL DEFAULT 604,
            current_page INTEGER NOT NULL DEFAULT 1,
            target_days INTEGER NOT NULL,
            start_date_ymd TEXT NOT NULL,
            completed_at_ms INTEGER,
            is_active INTEGER NOT NULL DEFAULT 1,
            rewayah TEXT NOT NULL DEFAULT 'hafs',
            reminder_time TEXT,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );
         CREATE INDEX IF NOT EXISTS idx_khatmah_plans_active
            ON khatmah_plans(is_active, updated_at_ms DESC);

         CREATE TABLE IF NOT EXISTS khatmah_daily_logs (
            id TEXT PRIMARY KEY,
            plan_id TEXT NOT NULL,
            date_ymd TEXT NOT NULL,
            from_page INTEGER NOT NULL,
            to_page INTEGER NOT NULL,
            pages_read INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            logged_at_ms INTEGER NOT NULL,
            FOREIGN KEY (plan_id) REFERENCES khatmah_plans(id) ON DELETE CASCADE
         );
         CREATE INDEX IF NOT EXISTS idx_khatmah_logs_plan_date
            ON khatmah_daily_logs(plan_id, date_ymd);
         CREATE INDEX IF NOT EXISTS idx_khatmah_logs_date
            ON khatmah_daily_logs(date_ymd);

         CREATE TABLE IF NOT EXISTS custom_reciters (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            image_uri TEXT,
            created_at_ms INTEGER NOT NULL
         );

         CREATE TABLE IF NOT EXISTS user_uploads (
            id TEXT PRIMARY KEY,
            local_path TEXT NOT NULL,
            original_filename TEXT NOT NULL,
            title TEXT,
            reciter_id TEXT,
            custom_reciter_id TEXT,
            surah_number INTEGER,
            start_verse INTEGER,
            end_verse INTEGER,
            duration_ms INTEGER,
            upload_type TEXT,
            category TEXT,
            rewayah TEXT,
            style TEXT,
            recording_type TEXT,
            is_personal INTEGER NOT NULL DEFAULT 0,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL,
            FOREIGN KEY (custom_reciter_id) REFERENCES custom_reciters(id) ON DELETE SET NULL
         );
         CREATE INDEX IF NOT EXISTS idx_user_uploads_surah
            ON user_uploads(surah_number);
         CREATE INDEX IF NOT EXISTS idx_user_uploads_reciter
            ON user_uploads(reciter_id);
         CREATE INDEX IF NOT EXISTS idx_user_uploads_custom_reciter
            ON user_uploads(custom_reciter_id);

         CREATE TABLE IF NOT EXISTS offline_downloads (
            pack_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            status TEXT NOT NULL,
            bytes_downloaded INTEGER NOT NULL DEFAULT 0,
            total_bytes INTEGER NOT NULL DEFAULT 0,
            local_path TEXT,
            sha256 TEXT,
            metadata_json TEXT NOT NULL DEFAULT '{}',
            error_message TEXT,
            created_at_ms INTEGER NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );
         CREATE INDEX IF NOT EXISTS idx_offline_downloads_kind_status
            ON offline_downloads(kind, status);

         CREATE TABLE IF NOT EXISTS user_preferences (
            key TEXT PRIMARY KEY,
            value_json TEXT NOT NULL,
            updated_at_ms INTEGER NOT NULL
         );",
    )
    .map_err(map_sqlite_err)?;

    if !crate::sqlite::column_exists(&tx, "playlist_items", "user_recitation_id")? {
        tx.execute_batch("ALTER TABLE playlist_items ADD COLUMN user_recitation_id TEXT;")
            .map_err(map_sqlite_err)?;
    }

    tx.execute_batch("PRAGMA user_version = 2;")
        .map_err(map_sqlite_err)?;
    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

/// Idempotent additive M7 schema extensions preserving `PRAGMA user_version = 3` compatibility:
/// - `rewayah_id` on `bookmarks`, `verse_notes`, `verse_highlights` (+ NULL backfill & slug rename)
/// - `verse_keys` comma-separated Hafs anchors on `verse_notes`
/// - Upload-isolated partial unique indexes on `favorite_surahs`
/// - `search_history` table (for M5) & `share_extension_handoffs` table (for iOS ShareExtension)
/// - `idx_user_uploads_type` index (`uploads.db` parity)
pub(crate) fn ensure_m7_schema(conn: &mut Connection) -> BayaanResult<()> {
    let tx = conn.transaction().map_err(map_sqlite_err)?;

    // 1. Additive rewayah_id & multi-verse note anchor columns
    for (table, col, ddl) in [
        (
            "bookmarks",
            "rewayah_id",
            "ALTER TABLE bookmarks ADD COLUMN rewayah_id TEXT NOT NULL DEFAULT 'hafs';",
        ),
        (
            "verse_notes",
            "verse_keys",
            "ALTER TABLE verse_notes ADD COLUMN verse_keys TEXT;",
        ),
        (
            "verse_notes",
            "rewayah_id",
            "ALTER TABLE verse_notes ADD COLUMN rewayah_id TEXT NOT NULL DEFAULT 'hafs';",
        ),
        (
            "verse_highlights",
            "rewayah_id",
            "ALTER TABLE verse_highlights ADD COLUMN rewayah_id TEXT NOT NULL DEFAULT 'hafs';",
        ),
    ] {
        if !column_exists(&tx, table, col)? {
            tx.execute_batch(ddl).map_err(map_sqlite_err)?;
        }
    }

    // Backfill NULLs & rename pre-canonical TestFlight slugs idempotently
    for table in ["bookmarks", "verse_notes", "verse_highlights"] {
        tx.execute(
            &format!(
                "UPDATE {table} SET rewayah_id = 'hafs' WHERE rewayah_id IS NULL OR rewayah_id = ''"
            ),
            [],
        )
        .map_err(map_sqlite_err)?;
        for (old_id, new_id) in REWAYAH_PERSISTED_ID_MIGRATIONS {
            tx.execute(
                &format!("UPDATE {table} SET rewayah_id = ?1 WHERE rewayah_id = ?2"),
                (new_id, old_id),
            )
            .map_err(map_sqlite_err)?;
        }
    }

    // Range notes used to be saved with their verses in a `verse_keys:` tag that nothing read.
    let tagged: Vec<(String, String)> = {
        let mut stmt = tx
            .prepare(
                "SELECT id, tags_json FROM verse_notes
                  WHERE COALESCE(verse_keys, '') = '' AND tags_json LIKE '%\"verse_keys:%'",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))
            .map_err(map_sqlite_err)?;
        rows.collect::<Result<_, _>>().map_err(map_sqlite_err)?
    };
    for (id, tags_json) in tagged {
        if let Ok(tags) = serde_json::from_str::<Vec<String>>(&tags_json)
            && let Some((verse_keys, rest)) = split_verse_range_tag(&tags)
            && let Ok(rest_json) = serde_json::to_string(&rest)
        {
            tx.execute(
                "UPDATE verse_notes SET verse_keys = ?1, tags_json = ?2 WHERE id = ?3",
                (verse_keys, rest_json, id),
            )
            .map_err(map_sqlite_err)?;
        }
    }

    // 2. Rebuild `favorite_surahs` if the legacy 3-column UNIQUE(surah_number, reciter_id, rewayat_id)
    //    constraint exists so personal uploads never collide with catalogue recitations.
    if has_legacy_favorite_surahs_unique(&tx)? {
        tx.execute_batch(
            "DROP TABLE IF EXISTS favorite_surahs_rebuild;
             CREATE TABLE favorite_surahs_rebuild (
                 id TEXT PRIMARY KEY,
                 surah_number INTEGER NOT NULL,
                 reciter_id TEXT NOT NULL DEFAULT '',
                 rewayat_id TEXT NOT NULL DEFAULT '',
                 user_recitation_id TEXT,
                 created_at_ms INTEGER NOT NULL
             );
             INSERT INTO favorite_surahs_rebuild (
                 id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
             )
             SELECT id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
               FROM favorite_surahs;
             DROP TABLE favorite_surahs;
             ALTER TABLE favorite_surahs_rebuild RENAME TO favorite_surahs;",
        )
        .map_err(map_sqlite_err)?;
    }

    tx.execute_batch(
        "CREATE INDEX IF NOT EXISTS idx_favorite_surahs_surah
            ON favorite_surahs(surah_number);
         CREATE UNIQUE INDEX IF NOT EXISTS idx_favorite_surahs_catalogue_unique
            ON favorite_surahs(surah_number, reciter_id, rewayat_id)
            WHERE user_recitation_id IS NULL OR user_recitation_id = '';
         CREATE UNIQUE INDEX IF NOT EXISTS idx_favorite_surahs_upload_unique
            ON favorite_surahs(user_recitation_id)
            WHERE user_recitation_id IS NOT NULL AND user_recitation_id != '';

         CREATE INDEX IF NOT EXISTS idx_user_uploads_type
            ON user_uploads(upload_type);

         CREATE TABLE IF NOT EXISTS search_history (
            scope TEXT NOT NULL,
            query TEXT NOT NULL,
            query_norm TEXT NOT NULL,
            payload_json TEXT,
            updated_at_ms INTEGER NOT NULL,
            PRIMARY KEY (scope, query_norm)
         );
         CREATE INDEX IF NOT EXISTS idx_search_history_scope_updated
            ON search_history(scope, updated_at_ms DESC);

         CREATE TABLE IF NOT EXISTS share_extension_handoffs (
            id TEXT PRIMARY KEY,
            nonce TEXT,
            app_group_id TEXT NOT NULL,
            defaults_key TEXT NOT NULL,
            redirect_type TEXT,
            files_json TEXT NOT NULL,
            skipped_non_audio_count INTEGER NOT NULL DEFAULT 0,
            received_at_ms INTEGER NOT NULL,
            processed_at_ms INTEGER
         );
         CREATE UNIQUE INDEX IF NOT EXISTS idx_share_extension_handoffs_nonce
            ON share_extension_handoffs(nonce)
            WHERE nonce IS NOT NULL AND nonce != '';
         CREATE INDEX IF NOT EXISTS idx_share_extension_handoffs_pending
            ON share_extension_handoffs(processed_at_ms, received_at_ms ASC);",
    )
    .map_err(map_sqlite_err)?;

    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

fn has_legacy_favorite_surahs_unique(conn: &Connection) -> BayaanResult<bool> {
    let mut stmt = conn
        .prepare("SELECT name, \"unique\", origin FROM pragma_index_list('favorite_surahs')")
        .map_err(map_sqlite_err)?;
    let indexes: Vec<(String, i64, String)> = stmt
        .query_map([], |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)))
        .map_err(map_sqlite_err)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(map_sqlite_err)?;

    for (name, unique, origin) in indexes {
        if origin != "u" || unique != 1 {
            continue;
        }
        let mut info_stmt = conn
            .prepare("SELECT name FROM pragma_index_info(?1)")
            .map_err(map_sqlite_err)?;
        let cols: Vec<String> = info_stmt
            .query_map([&name], |row| row.get::<_, String>(0))
            .map_err(map_sqlite_err)?
            .collect::<Result<Vec<_>, _>>()
            .map_err(map_sqlite_err)?;
        if cols == ["surah_number", "reciter_id", "rewayat_id"] {
            return Ok(true);
        }
    }
    Ok(false)
}

const RECENT_SEARCH_ITEMS_SCOPE: &str = "__recent_items__";

const MULTI_VERSE_NOTE_SELECT: &str = "SELECT id, verse_key, surah_number, ayah_number, body,
    COALESCE(verse_keys, ''), tags_json, COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
    FROM verse_notes";

fn apply_field_patch<T: Clone>(slot: &mut Option<T>, patch: &FieldPatch<T>) {
    match patch {
        FieldPatch::Keep => {}
        FieldPatch::Set(val) => *slot = Some(val.clone()),
        FieldPatch::Clear => *slot = None,
    }
}

fn extract_basename(path: &str) -> &str {
    let trimmed = path.trim();
    trimmed
        .rsplit(['/', '\\'])
        .find(|seg| !seg.is_empty())
        .unwrap_or(trimmed)
}

fn parse_rewayah_or_hafs(raw: &str) -> RewayahId {
    let canonical = canonicalize_persisted_rewayah_id(raw);
    RewayahId::parse(canonical).unwrap_or(RewayahId::Hafs)
}

fn parse_verse_keys_csv(raw: &str) -> Vec<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    trimmed
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

fn read_flat_bookmarks<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<FlatBookmark>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, Option<i64>>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, i64>(7)?,
                row.get::<_, i64>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            verse_key,
            surah_i,
            ayah_i,
            page_opt,
            label,
            rewayah_str,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let page_number = page_opt
            .map(|p| i64_to_u16(p, "bookmarks.page_number"))
            .transpose()?;
        out.push(FlatBookmark {
            id,
            verse_key,
            surah_number: i64_to_u16(surah_i.max(1), "bookmarks.surah_number")?,
            ayah_number: i64_to_u16(ayah_i.max(1), "bookmarks.ayah_number")?,
            page_number,
            label,
            rewayah_id: parse_rewayah_or_hafs(&rewayah_str),
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

fn read_annotated_highlights<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<AnnotatedHighlight>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, Option<i64>>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, i64>(7)?,
                row.get::<_, i64>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            verse_key,
            surah_i,
            ayah_i,
            color_raw,
            page_opt,
            rewayah_str,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let color = HighlightColor::parse(&color_raw).unwrap_or(HighlightColor::Yellow);
        let page_number = page_opt
            .map(|p| i64_to_u16(p, "verse_highlights.page_number"))
            .transpose()?;
        out.push(AnnotatedHighlight {
            id,
            verse_key,
            surah_number: i64_to_u16(surah_i.max(1), "verse_highlights.surah_number")?,
            ayah_number: i64_to_u16(ayah_i.max(1), "verse_highlights.ayah_number")?,
            color,
            page_number,
            rewayah_id: parse_rewayah_or_hafs(&rewayah_str),
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

fn read_multi_verse_notes<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<MultiVerseNote>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, String>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, String>(7)?,
                row.get::<_, i64>(8)?,
                row.get::<_, i64>(9)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            verse_key,
            surah_i,
            ayah_i,
            content,
            verse_keys_raw,
            tags_json,
            rewayah_str,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let tags: Vec<String> = serde_json::from_str(&tags_json).unwrap_or_default();
        out.push(MultiVerseNote {
            id,
            verse_key,
            surah_number: i64_to_u16(surah_i.max(1), "verse_notes.surah_number")?,
            ayah_number: i64_to_u16(ayah_i.max(1), "verse_notes.ayah_number")?,
            content,
            verse_keys: parse_verse_keys_csv(&verse_keys_raw),
            tags,
            rewayah_id: parse_rewayah_or_hafs(&rewayah_str),
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

// ── Private Helpers & Row Readers ───────────────────────────────────────────

const USER_UPLOAD_SELECT: &str = "SELECT id, local_path, original_filename, title, reciter_id,
    custom_reciter_id, surah_number, start_verse, end_verse, duration_ms, upload_type,
    category, rewayah, style, recording_type, is_personal, created_at_ms, updated_at_ms
    FROM user_uploads";

const DOWNLOAD_PACK_SELECT: &str = "SELECT pack_id, kind, status, bytes_downloaded, total_bytes,
    local_path, sha256, metadata_json, error_message, created_at_ms, updated_at_ms
    FROM offline_downloads";

/// SQL condition on `verse_notes` for a note that covers verse `?1:?2` or a part of it.
pub(crate) const NOTE_COVERS_VERSE: &str = "((surah_number = ?1 AND ayah_number = ?2)
    OR (',' || verse_keys || ',') LIKE '%,' || ?1 || ':' || ?2 || ',%'
    OR (',' || verse_keys || ',') LIKE '%,' || ?1 || ':' || ?2 || ':%')";

/// Splits a `verse_keys:S:A,S:A,...` tag off `tags`: the range as stored in `verse_notes.verse_keys`
/// and the other tags. `None` if there is no such tag or one of its keys is invalid.
pub(crate) fn split_verse_range_tag(tags: &[String]) -> Option<(String, Vec<String>)> {
    let at = tags.iter().position(|t| t.starts_with("verse_keys:"))?;
    let keys: Vec<&str> = tags[at]
        .strip_prefix("verse_keys:")?
        .split(',')
        .map(str::trim)
        .collect();
    if keys.iter().any(|key| validate_hafs_anchor(key).is_err()) {
        return None;
    }
    let mut rest = tags.to_vec();
    rest.remove(at);
    Some((keys.join(","), rest))
}

/// `(id, created_at_ms)` of the whole-verse highlight at `anchor`. A verse has one: if older
/// versions stored several, the newest is kept and the others are deleted.
pub(crate) fn single_whole_verse_highlight(
    tx: &Connection,
    anchor: &str,
) -> BayaanResult<Option<(String, i64)>> {
    let newest: Option<(String, i64)> = tx
        .query_row(
            "SELECT id, created_at_ms FROM verse_highlights
              WHERE verse_key = ?1 AND word_from IS NULL AND word_to IS NULL
              ORDER BY updated_at_ms DESC, id
              LIMIT 1",
            [anchor],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    if let Some((id, _)) = &newest {
        tx.execute(
            "DELETE FROM verse_highlights
              WHERE verse_key = ?1 AND word_from IS NULL AND word_to IS NULL AND id != ?2",
            (anchor, id),
        )
        .map_err(map_sqlite_err)?;
    }
    Ok(newest)
}

const LISTENING_HISTORY_SELECT: &str = "SELECT id, reciter_id, rewayat_id, surah_number,
    position_ms, duration_ms, is_user_upload, user_recitation_id, title_override, artist_override,
    play_count, updated_at_ms
    FROM listening_history";

/// The upload an entry belongs to, or `None` for a catalogue entry.
fn history_upload_id(entry: &ListeningHistoryEntry) -> Option<&str> {
    entry
        .user_recitation_id
        .as_deref()
        .filter(|id| entry.is_user_upload && !id.trim().is_empty())
}

/// RN's `reciterId:surahId` key of a catalogue entry.
fn history_recitation_key(entry: &ListeningHistoryEntry) -> Option<String> {
    let surah = entry.surah_number.filter(|_| !entry.is_user_upload)?;
    Some(format!("{}:{surah}", entry.reciter_id))
}

/// Stored rows of the same recitation as `entry`, newest first, whatever their ids.
fn same_recitation_rows(
    conn: &Connection,
    entry: &ListeningHistoryEntry,
) -> BayaanResult<Vec<ListeningHistoryEntry>> {
    let identity = if entry.is_user_upload {
        "is_user_upload = 1 AND user_recitation_id = ?1"
    } else {
        "is_user_upload = 0 AND reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3"
    };
    let mut stmt = conn
        .prepare(&format!(
            "{LISTENING_HISTORY_SELECT} WHERE {identity} ORDER BY updated_at_ms DESC, id"
        ))
        .map_err(map_sqlite_err)?;
    if entry.is_user_upload {
        match history_upload_id(entry) {
            Some(upload_id) => read_listening_history(&mut stmt, [upload_id]),
            None => Ok(Vec::new()),
        }
    } else {
        read_listening_history(
            &mut stmt,
            (
                &entry.reciter_id,
                entry.rewayat_id.as_deref().unwrap_or(""),
                entry.surah_number.unwrap_or(0),
            ),
        )
    }
}

/// Merges `older` duplicates of a recitation into its `newest` row and gives that row `row_id`.
fn merge_history_rows(
    conn: &Connection,
    newest: &ListeningHistoryEntry,
    older: &[ListeningHistoryEntry],
    row_id: &str,
) -> BayaanResult<()> {
    if older.is_empty() && newest.id == row_id {
        return Ok(());
    }
    let mut merged = newest.clone();
    for row in older {
        merged.play_count = merged.play_count.saturating_add(row.play_count);
        merged.title_override = merged.title_override.or_else(|| row.title_override.clone());
        merged.artist_override = merged
            .artist_override
            .or_else(|| row.artist_override.clone());
        if merged.duration_ms == 0 {
            merged.duration_ms = row.duration_ms;
        }
        conn.execute("DELETE FROM listening_history WHERE id = ?1", [&row.id])
            .map_err(map_sqlite_err)?;
    }
    conn.execute(
        "UPDATE OR REPLACE listening_history
            SET id = ?1, play_count = ?2, duration_ms = ?3, title_override = ?4, artist_override = ?5
          WHERE id = ?6",
        (
            row_id,
            merged.play_count,
            i64::try_from(merged.duration_ms).unwrap_or(i64::MAX),
            merged.title_override,
            merged.artist_override,
            &newest.id,
        ),
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}

/// The row a card with `id` shows. A row takes the id of its last writer, so a card drawn earlier
/// can hold another form of the id.
fn history_row_for_card_id(
    conn: &Connection,
    id: &str,
) -> BayaanResult<Option<ListeningHistoryEntry>> {
    let mut stmt = conn
        .prepare(&format!(
            "{LISTENING_HISTORY_SELECT}
              WHERE id = ?1
                 OR (is_user_upload = 1
                     AND ?1 IN ('upload:' || user_recitation_id, 'upload-' || user_recitation_id))
                 OR (is_user_upload = 0
                     AND ?1 IN (reciter_id || ':' || rewayat_id || ':' || surah_number,
                                reciter_id || '-' || rewayat_id || '-' || surah_number))
              ORDER BY id = ?1 DESC, updated_at_ms DESC
              LIMIT 1"
        ))
        .map_err(map_sqlite_err)?;
    Ok(read_listening_history(&mut stmt, [id])?.pop())
}

fn dismissed_recitations(conn: &Connection) -> BayaanResult<Vec<String>> {
    let stored: Option<String> = conn
        .query_row(
            "SELECT value_json FROM user_preferences WHERE key = ?1",
            [DISMISSED_RECITATION_PREFERENCE_KEY],
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    Ok(stored
        .and_then(|json| {
            serde_json::from_str(&json)
                .or_else(|_| serde_json::from_str(&json).map(|key| vec![key]))
                .ok()
        })
        .unwrap_or_default())
}

fn set_dismissed_recitations(conn: &Connection, keys: &[String]) -> BayaanResult<()> {
    let json = match keys {
        [] => {
            conn.execute(
                "DELETE FROM user_preferences WHERE key = ?1",
                [DISMISSED_RECITATION_PREFERENCE_KEY],
            )
            .map_err(map_sqlite_err)?;
            return Ok(());
        }
        [key] => serde_json::to_string(key),
        keys => serde_json::to_string(keys),
    }
    .map_err(|e| BayaanError::SerializationError {
        message: format!("failed to serialize dismissed recitations: {e}"),
    })?;
    conn.execute(
        "INSERT INTO user_preferences (key, value_json, updated_at_ms)
         VALUES (?1, ?2, CAST(strftime('%s', 'now') AS INTEGER) * 1000)
         ON CONFLICT(key) DO UPDATE SET
            value_json = excluded.value_json, updated_at_ms = excluded.updated_at_ms",
        (DISMISSED_RECITATION_PREFERENCE_KEY, json),
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}

/// Notes the track in the player as dismissed before its card is removed (`removed`) or the list is
/// cleared (`None`). The track in the player is the last one to have written its position, so it has
/// the newest row; or none, if it was dismissed before and nothing else has reported since. Uploads
/// need no note: their position reports never make a card.
fn dismiss_loaded_track(
    conn: &Connection,
    removed: Option<&ListeningHistoryEntry>,
) -> BayaanResult<()> {
    if !dismissed_recitations(conn)?.is_empty() {
        return Ok(());
    }
    let mut stmt = conn
        .prepare(&format!(
            "{LISTENING_HISTORY_SELECT} ORDER BY updated_at_ms DESC, id LIMIT 1"
        ))
        .map_err(map_sqlite_err)?;
    let Some(loaded) = read_listening_history(&mut stmt, [])?.pop() else {
        return Ok(());
    };
    let is_removed = removed.is_none_or(|row| {
        canonical_reciter_id(&row.reciter_id) == canonical_reciter_id(&loaded.reciter_id)
            && !row.is_user_upload
    });
    if is_removed && let Some(key) = history_recitation_key(&loaded) {
        set_dismissed_recitations(conn, &[key])?;
    }
    Ok(())
}

fn stored_recent_reads(conn: &Connection) -> BayaanResult<Vec<RecentRead>> {
    let stored: Option<String> = conn
        .query_row(
            "SELECT value_json FROM user_preferences WHERE key = ?1",
            [RECENT_READS_PREFERENCE_KEY],
            |row| row.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;
    let items: Vec<serde_json::Value> = stored
        .and_then(|json| serde_json::from_str(&json).ok())
        .unwrap_or_default();
    Ok(items
        .into_iter()
        .filter_map(|item| serde_json::from_value(item).ok())
        .collect())
}

fn validate_khatmah_plan(plan: &KhatmahPlan) -> BayaanResult<()> {
    if plan.id.trim().is_empty() || plan.title.trim().is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "khatmah plan id and title must be non-empty".to_owned(),
        });
    }
    if plan.start_page == 0 || plan.end_page < plan.start_page {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "invalid khatmah page bounds {}..={}",
                plan.start_page, plan.end_page
            ),
        });
    }
    if plan.target_days == 0 {
        return Err(BayaanError::InvalidArgument {
            message: "khatmah target_days must be >= 1".to_owned(),
        });
    }
    let _ = parse_ymd(&plan.start_date_ymd)?;
    Ok(())
}

fn ceil_div_u16(numerator: u16, denominator: u32) -> u16 {
    if numerator == 0 {
        return 0;
    }
    let denom = denominator.max(1);
    let q = u32::from(numerator).div_ceil(denom);
    u16::try_from(q).unwrap_or(u16::MAX)
}

fn read_listening_history<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<ListeningHistoryEntry>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, Option<String>>(7)?,
                row.get::<_, Option<String>>(8)?,
                row.get::<_, Option<String>>(9)?,
                row.get::<_, i64>(10)?,
                row.get::<_, i64>(11)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            reciter_id,
            rewayat_s,
            surah_i,
            pos_i,
            dur_i,
            is_upload_i,
            upload_id,
            title_override,
            artist_override,
            plays_i,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let surah_number = if surah_i <= 0 {
            None
        } else {
            Some(i64_to_u16(surah_i, "listening_history.surah_number")?)
        };
        out.push(ListeningHistoryEntry {
            id,
            reciter_id,
            rewayat_id: if rewayat_s.is_empty() {
                None
            } else {
                Some(rewayat_s)
            },
            surah_number,
            position_ms: i64_to_u64_clamped(pos_i),
            duration_ms: i64_to_u64_clamped(dur_i),
            is_user_upload: is_upload_i != 0,
            user_recitation_id: upload_id,
            title_override,
            artist_override,
            play_count: i64_to_u32(plays_i.max(1), "listening_history.play_count")?,
            updated_at_ms,
        });
    }
    Ok(out)
}

fn read_khatmah_plans<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<KhatmahPlan>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, Option<i64>>(7)?,
                row.get::<_, i64>(8)?,
                row.get::<_, String>(9)?,
                row.get::<_, Option<String>>(10)?,
                row.get::<_, i64>(11)?,
                row.get::<_, i64>(12)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            title,
            start_i,
            end_i,
            cur_i,
            target_days_i,
            start_date_ymd,
            completed_at_ms,
            active_i,
            rewayah_str,
            reminder_time,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        out.push(KhatmahPlan {
            id,
            title,
            start_page: i64_to_u16(start_i.max(1), "khatmah_plans.start_page")?,
            end_page: i64_to_u16(end_i.max(1), "khatmah_plans.end_page")?,
            current_page: i64_to_u16(cur_i.max(0), "khatmah_plans.current_page")?,
            target_days: i64_to_u32(target_days_i.max(1), "khatmah_plans.target_days")?,
            start_date_ymd,
            completed_at_ms,
            is_active: active_i != 0,
            rewayah: RewayahId::parse(&rewayah_str).unwrap_or(RewayahId::Hafs),
            reminder_time,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

fn read_user_uploads<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<UserUpload>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, Option<String>>(3)?,
                row.get::<_, Option<String>>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, Option<i64>>(6)?,
                row.get::<_, Option<i64>>(7)?,
                row.get::<_, Option<i64>>(8)?,
                row.get::<_, Option<i64>>(9)?,
                row.get::<_, Option<String>>(10)?,
                row.get::<_, Option<String>>(11)?,
                row.get::<_, Option<String>>(12)?,
                row.get::<_, Option<String>>(13)?,
                row.get::<_, Option<String>>(14)?,
                row.get::<_, i64>(15)?,
                row.get::<_, i64>(16)?,
                row.get::<_, i64>(17)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            local_path,
            original_filename,
            title,
            reciter_id,
            custom_reciter_id,
            surah_opt,
            start_opt,
            end_opt,
            dur_opt,
            type_opt,
            cat_opt,
            rewayah,
            style,
            rec_type_opt,
            personal_i,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        out.push(UserUpload {
            id,
            local_path,
            original_filename,
            title,
            reciter_id,
            custom_reciter_id,
            surah_number: surah_opt
                .map(|v| i64_to_u16(v, "user_uploads.surah_number"))
                .transpose()?,
            start_verse: start_opt
                .map(|v| i64_to_u16(v, "user_uploads.start_verse"))
                .transpose()?,
            end_verse: end_opt
                .map(|v| i64_to_u16(v, "user_uploads.end_verse"))
                .transpose()?,
            duration_ms: dur_opt.map(i64_to_u64_clamped),
            upload_type: type_opt.as_deref().and_then(UserUploadType::parse),
            category: cat_opt.as_deref().and_then(UserUploadCategory::parse),
            rewayah,
            style,
            recording_type: rec_type_opt.as_deref().and_then(UploadRecordingType::parse),
            is_personal: personal_i != 0,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

fn read_download_packs<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<DownloadPackRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, Option<String>>(6)?,
                row.get::<_, String>(7)?,
                row.get::<_, Option<String>>(8)?,
                row.get::<_, i64>(9)?,
                row.get::<_, i64>(10)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            pack_id,
            kind_str,
            status_str,
            dl_i,
            total_i,
            local_path,
            sha256,
            metadata_json,
            error_message,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let kind =
            DownloadPackKind::parse(&kind_str).ok_or_else(|| BayaanError::DatabaseError {
                message: format!("unrecognized download pack kind '{kind_str}'"),
            })?;
        let status =
            DownloadStatus::parse(&status_str).ok_or_else(|| BayaanError::DatabaseError {
                message: format!("unrecognized download status '{status_str}'"),
            })?;
        out.push(DownloadPackRecord {
            pack_id,
            kind,
            status,
            bytes_downloaded: i64_to_u64_clamped(dl_i),
            total_bytes: i64_to_u64_clamped(total_i),
            local_path,
            sha256,
            metadata_json,
            error_message,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

/// Validates `surah_number` for loved/favorite recitation rows.
///
/// Catalogue recitations (`upload_id.is_none()`) must always reference a valid surah (`1..=114`).
/// Personal uploads (`upload_id.is_some()`) may legitimately carry `surah_number == 0`
/// (e.g., `upload_type == "other"` non-surah audio), while any non-zero `surah_number` is still
/// validated against `1..=114`.
fn validate_loved_surah_number(surah_number: u16, upload_id: Option<&str>) -> BayaanResult<()> {
    if upload_id.is_none() || surah_number != 0 {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
    }
    Ok(())
}
