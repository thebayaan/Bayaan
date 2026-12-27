//! Transactional, crash-safe, idempotent React Native v2.x -> Bayaan 4.0 upgrade migrator.
//!
//! Reads every legacy React Native v1.3.2–v2.4.0 storage source in strict
//! `SQLITE_OPEN_READ_ONLY` mode (8 user/app SQLite databases, Android `RKStorage`
//! `catalystLocalStorage`, iOS `RCTAsyncLocalStorage_V1` key-value maps, decoded MMKV v4
//! store maps, iOS App Group `UserDefaults` JSON, and Android `bayaan_widgets.xml` JSON)
//! and imports records into [`UserDb`] across ordered `BEGIN IMMEDIATE` transactions
//! tracked by a persistent `migration_journal` table.
//!
//! Core guarantees:
//! - **Strictly non-destructive**: legacy SQLite DBs, MMKV stores, AsyncStorage files,
//!   SharedPreferences, MP3 downloads, `user-recitations/`, `qcf-fonts/`, and ONNX models
//!   are NEVER modified, renamed, truncated, or deleted.
//! - **Transactional & crash-safe**: every stage runs inside a single `BEGIN IMMEDIATE`
//!   transaction committing both target rows (`INSERT OR IGNORE` / deterministic upsert)
//!   and its `migration_journal` checksum atomically. Cancellation or crash at any stage
//!   boundary resumes cleanly from the first uncommitted stage with identical final state.
//! - **Idempotent**: re-running migration produces zero duplicate rows, never overwrites
//!   post-upgrade Bayaan 4.0 user data, and returns an empty `RnV2FullMigrationReport`
//!   when all stages already match their committed checksums.
//! - **Verifiable**: [`UserDb::verify_rn_v2_migration`] validates source vs migrated row
//!   counts, `RECITER_MERGES` normalization, `rewayah_id` canonicalization, journal
//!   completeness, and read-only on-disk media continuity.

use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};

use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseKey};
use rusqlite::{Connection, OptionalExtension, TransactionBehavior, params};
use serde::{Deserialize, Serialize};
use serde_json::{Map, Value};

use crate::async_storage::{
    IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS, IOS_ASYNC_STORAGE_MANIFEST_FILENAME,
    read_android_rk_storage as read_rk_storage_kv, read_ios_async_storage_with_fallbacks,
    saved_repeat_counts_from_v0,
};
use crate::mmkv_v4::{
    MMKV_MIGRATABLE_STORE_IDS, MmkvMigrationSnapshot, read_all_migratable_mmkv_stores,
};
use crate::rn_annotations::canonicalize_persisted_rewayah_id;
use crate::sqlite::{
    column_exists, lock_mutex, map_sqlite_err, open_legacy_read_only, table_exists,
};
use crate::user::{USER_DB_SCHEMA_VERSION, UserDb};
use crate::user_dates::{epoch_ms_to_local_ymd, parse_ymd};
use crate::user_v2::{
    ANALYTICS_CONSENT_KEY, ANALYTICS_KHATMAH_CURRENT_KEY, CATALOG_LAST_SEEN_VERSION_KEY,
    DownloadPackKind, DownloadStatus, RecentSearchItem, RecentSearchItemKind,
    UPLOAD_ORPHAN_CHECK_META_KEY, WHATS_NEW_LAST_SEEN_VERSION_KEY, parse_share_extension_payload,
};

mod account_scope;
mod discovery;
mod import_library;
mod import_settings;
mod offline_cache;
mod player_session;
mod queries;
mod reciter_media;
mod runner;
mod sha256;
mod stage_annotations;
mod stage_key_value;
mod stage_libraries;
mod stage_recitation_log;
mod support;
mod types;
mod verification;
mod widgets;

pub use discovery::{
    AndroidMigrationPaths, DiscoveredSqliteDbs, IosMigrationPaths, LegacySqliteDbClass,
    build_android_rn_v2_bundle, build_ios_rn_v2_bundle, classify_legacy_sqlite_db,
    discover_legacy_sqlite_dbs, has_android_rn_v2_legacy_data, has_ios_rn_v2_legacy_data,
    load_android_rn_v2_bundle, load_ios_rn_v2_bundle, mmkv_snapshot_to_json_map,
};
pub use offline_cache::{RN_QF_SAHEEH_TRANSLATION_ID, is_disk_full};
pub use reciter_media::{
    canonical_reciter_id, classify_widget_prefs_keys, inspect_media_continuity,
    migrate_persisted_rewayah_id, remap_analytics_daily_reciters, remap_merged_reciter_value,
    remap_reciter_string,
};
pub use sha256::sha256_hex;
pub use types::{
    CategoryVerification, MediaContinuityReport, MigratedAyahTimestampRow, MigratedCachedSurahRow,
    MigratedTafseerEdition, MigratedTafseerVerseRow, MigratedTranslationEdition,
    MigratedTranslationVerseRow, MigrationJournalEntry, MigrationProgressUpdate, MigrationStage,
    MigrationVerificationReport, RnV2FullMigrationReport, RnV2MigrationBundle,
    WidgetPrefsDrainSummary,
};

use account_scope::*;
use import_library::*;
use import_settings::*;
use offline_cache::*;
use player_session::*;
use runner::*;
use sha256::*;
use stage_annotations::*;
use stage_key_value::*;
use support::*;

// ── Authoritative M10 Contract Constants ────────────────────────────────────

/// Target schema version recorded in `migration_journal.schema_version`.
pub const MIGRATION_JOURNAL_SCHEMA_VERSION: u32 = USER_DB_SCHEMA_VERSION;

/// AsyncStorage / `user_meta` key marking applied `RECITER_MERGES` signature.
pub const RECITER_MERGE_APPLIED_KEY: &str = "bayaan_reciter_merges_applied";

/// Canonical applied signature (`fromId>toId`) matching `services/reciterMergeMigration.ts`.
pub const RECITER_MERGE_SIGNATURE: &str =
    "37761060-bd83-4b46-8fec-e71627eb0531>b5312425-cc6b-4e53-b862-5b389c5dea94";

/// One reciter merge rule from `origin/develop` `utils/reciterMerges.ts`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ReciterMergeRule {
    pub from_id: &'static str,
    pub from_slug: &'static str,
    pub from_name: &'static str,
    pub to_id: &'static str,
    pub to_slug: &'static str,
    pub to_name: &'static str,
}

/// Authoritative `RECITER_MERGES` table (`utils/reciterMerges.ts`).
pub const RECITER_MERGES: [ReciterMergeRule; 1] = [ReciterMergeRule {
    from_id: "37761060-bd83-4b46-8fec-e71627eb0531",
    from_slug: "yaser-salamah",
    from_name: "Yaser Salamah",
    to_id: "b5312425-cc6b-4e53-b862-5b389c5dea94",
    to_slug: "yasser-salamah",
    to_name: "Yasser Salamah",
}];

/// All 8 persisted rewayah ID migrations from `services/rewayah/RewayahIdentity.ts`.
pub const REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8: [(&str, &str); 8] = [
    ("hafs", "hafs"),
    ("warsh", "warsh"),
    ("shouba", "shubah"),
    ("bazzi", "al-bazzi"),
    ("qumbul", "qunbul"),
    ("qaloon", "qalun"),
    ("doori", "al-duri-abi-amr"),
    ("soosi", "al-susi"),
];

/// Exact fallback for unknown/corrupt persisted rewayah IDs (`RewayahIdentity.ts`).
pub const REWAYAH_UNKNOWN_FALLBACK: &str = "hafs";

/// The 8 user/app SQLite databases migrated from legacy RN v1.3.2–v2.4.0.
pub const USER_MIGRATABLE_SQLITE_DBS: [&str; 8] = [
    "verse-annotations.db",
    "playlists.db",
    "adhkar.db",
    "uploads.db",
    "recitation-log.db",
    "timestamps_v5.db",
    "tafaseer.db",
    "translations.db",
];

/// Exact bundled read-only SQLite database filenames that MUST NOT be migrated.
pub const BUNDLED_READONLY_SQLITE_EXACT: [&str; 8] = [
    "quran-search-v1.db",
    "gharib-v1.db",
    "rasm-v1.db",
    "irab-v2.db",
    "wbw-en.db",
    "qul_themes.db",
    "qul_similar.db",
    "qul_mutashabihat.db",
];

/// Exact retired legacy SQLite database filenames that MUST NOT be migrated.
pub const RETIRED_LEGACY_SQLITE_EXACT: [&str; 3] =
    ["irab-v1.db", "timestamps_v3.db", "timestamps_v4.db"];

/// All 18 authoritative persisted Zustand store keys of the React Native app.
pub const PERSISTED_ZUSTAND_STORE_KEYS: [&str; 18] = [
    "settings-storage",
    "downloads-store",
    "player-favorite-reciters-storage",
    "loved-tracks-store",
    "player-recently-played-storage",
    "player-store",
    "adhkar-settings",
    "ambient-store",
    "analytics-consent-store",
    "dev-settings-store",
    "mushaf-player-store",
    "mushaf-settings",
    "play-count-storage",
    "reciter-storage",
    "tafseer-store",
    "theme-storage",
    "follow-along-store",
    "reminders-store",
];

/// All 14 raw / legacy AsyncStorage keys in `origin/develop`.
pub const RAW_ASYNC_STORAGE_KEYS: [&str; 14] = [
    "mushaf-search-history",
    "recentSearches",
    "adhkar-session-v1",
    "bayaan:lastSeenCatalogVersion",
    "bayaan_reciter_merges_applied",
    "uploads_last_orphan_check",
    "@Bayaan:hasRated",
    "@bayaan_last_seen_version",
    "favoriteReciters",
    "favoriteRecitersTimestamps",
    "@bayaan/last_track",
    "@bayaan/last_position",
    "bayaan_reciters",
    "bayaan_reciter_servers",
];

/// Disposable AsyncStorage catalog cache keys intentionally skipped during migration.
pub const SKIPPED_ASYNC_STORAGE_CACHE_KEYS: [&str; 2] =
    ["bayaan_reciters", "bayaan_reciter_servers"];

/// Rebuildable MMKV v4 cache stores intentionally skipped during migration.
pub const SKIPPED_MMKV_CACHE_STORES: [&str; 2] = ["mushaf-layouts", "mushaf-line-fits"];

/// All 9 iOS App Group (`group.com.bayaan.app`) `UserDefaults` keys.
pub const APP_GROUP_USER_DEFAULTS_KEYS: [&str; 9] = [
    "widgets.pendingTasbeeh",
    "widgets.adhkarSession",
    "widgets.pendingEvents",
    "widgets.artworkRequests",
    "widgets.commandsHandledThrough",
    "widgets.adhkarPlaybackOverride",
    "widgets.playbackOverride",
    "widgets.commandQueue",
    "bayaanShareKey",
];

const RECENT_SEARCH_ITEMS_SCOPE: &str = "__recent_items__";
const MUSHAF_SEARCH_HISTORY_SCOPE: &str = "mushaf";
const COMMAND_QUEUE_FRESH_TTL_MS: i64 = 60_000;

/// `user_meta` key prefix (+ stage name) of the row counts a stage left behind when it committed.
const IMPORTED_COUNTS_META_PREFIX: &str = "migration_v2_imported_counts:";
/// `user_meta` key of the legacy sources that could not be read and were skipped, with the reason.
const SKIPPED_SOURCES_META_KEY: &str = "migration_v2_skipped_sources";
/// `user_meta` key prefix (+ source tag) of the widget taps already added to the counts.
const APPLIED_TASBEEH_META_PREFIX: &str = "migration_v2_pending_tasbeeh_applied_items:";
/// Widget queue source tags.
const IOS_APP_GROUP_SOURCE: &str = "ios_app_group";
const ANDROID_WIDGETS_SOURCE: &str = "android_widgets";

/// Preference iOS restores its paused main queue from on launch
/// (`BayaanAudioPlayer.sessionPersistenceKey`).
pub const MAIN_PLAYER_SESSION_PREF_KEY: &str = "bayaan.mainPlayerSession.v1";
/// Preference holding the main player's repeat mode as a bare word: `off`, `one` or `all`.
pub const REPEAT_MODE_PREF_KEY: &str = "player.repeatMode";

/// Verified category, the table its rows are imported into, and the stage that writes them.
const IMPORTED_CATEGORIES: [(&str, &str, MigrationStage); 26] = [
    ("bookmarks", "bookmarks", MigrationStage::VerseAnnotations),
    ("notes", "verse_notes", MigrationStage::VerseAnnotations),
    (
        "highlights",
        "verse_highlights",
        MigrationStage::VerseAnnotations,
    ),
    ("playlists", "playlists", MigrationStage::Playlists),
    (
        "playlist_items",
        "playlist_items",
        MigrationStage::Playlists,
    ),
    ("favorite_adhkar", "favorite_adhkar", MigrationStage::Adhkar),
    (
        "tasbih_daily_counts",
        "tasbih_daily_counts",
        MigrationStage::Adhkar,
    ),
    (
        "tasbih_daily_counts",
        "tasbih_daily_counts",
        MigrationStage::WidgetsAndAppGroup,
    ),
    (
        "custom_reciters",
        "custom_reciters",
        MigrationStage::Uploads,
    ),
    ("user_uploads", "user_uploads", MigrationStage::Uploads),
    (
        "recitation_takes",
        "recitation_takes",
        MigrationStage::RecitationLog,
    ),
    (
        "recitation_take_ayat",
        "recitation_take_ayat",
        MigrationStage::RecitationLog,
    ),
    (
        "recitation_word_results",
        "recitation_word_results",
        MigrationStage::RecitationLog,
    ),
    (
        "recitation_dismissed_flags",
        "recitation_dismissed_flags",
        MigrationStage::RecitationLog,
    ),
    (
        "timestamps_cached_surahs",
        "migrated_cached_surahs",
        MigrationStage::TimestampsCache,
    ),
    (
        "timestamps_ayahs",
        "migrated_ayah_timestamps",
        MigrationStage::TimestampsCache,
    ),
    (
        "tafaseer_editions",
        "migrated_tafseer_metadata",
        MigrationStage::OfflineEditions,
    ),
    (
        "tafaseer_verses",
        "migrated_tafaseer",
        MigrationStage::OfflineEditions,
    ),
    (
        "translation_editions",
        "migrated_translation_metadata",
        MigrationStage::OfflineEditions,
    ),
    (
        "translation_verses",
        "migrated_translations",
        MigrationStage::OfflineEditions,
    ),
    (
        "translation_footnotes",
        "migrated_translation_footnotes",
        MigrationStage::OfflineEditions,
    ),
    (
        "favorite_reciters",
        "favorite_reciters",
        MigrationStage::KeyValueAndMmkv,
    ),
    (
        "favorite_surahs",
        "favorite_surahs",
        MigrationStage::KeyValueAndMmkv,
    ),
    (
        "listening_history",
        "listening_history",
        MigrationStage::KeyValueAndMmkv,
    ),
    (
        "downloaded_surahs",
        "downloaded_surahs",
        MigrationStage::KeyValueAndMmkv,
    ),
    (
        "khatmah_plans",
        "khatmah_plans",
        MigrationStage::KeyValueAndMmkv,
    ),
];
