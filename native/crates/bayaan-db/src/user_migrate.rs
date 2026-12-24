//! Transactional, crash-safe, idempotent React Native v2.x -> Bayaan 4.0 upgrade migrator.
//!
//! Reads every legacy React Native v2.1.2–v2.3.x storage source in strict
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

/// The 8 user/app SQLite databases migrated from legacy RN v2.1.2–v2.3.x.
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

/// All 17 authoritative persisted Zustand store keys in `origin/develop`.
pub const PERSISTED_ZUSTAND_STORE_KEYS: [&str; 17] = [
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
const IMPORTED_CATEGORIES: [(&str, &str, MigrationStage); 25] = [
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

// ── Classification, Discovery & Platform Path Structs ───────────────────────

/// Classification of a legacy SQLite filename found in `Documents/SQLite/` or Android `databases/`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LegacySqliteDbClass {
    UserMigratable,
    BundledReadOnly,
    RetiredLegacy,
    Unknown,
}

/// Classifies a SQLite filename against the M10 contract (`USER_MIGRATABLE_SQLITE_DBS` vs
/// `bundled_and_retired_sqlite_dbs_do_not_migrate`).
pub fn classify_legacy_sqlite_db(filename: &str) -> LegacySqliteDbClass {
    let base = extract_basename(filename);
    if USER_MIGRATABLE_SQLITE_DBS.contains(&base) {
        return LegacySqliteDbClass::UserMigratable;
    }
    if BUNDLED_READONLY_SQLITE_EXACT.contains(&base)
        || ((base.starts_with("dk_words.")
            || base.starts_with("dk_words_")
            || base.starts_with("dk_readings."))
            && base.ends_with(".db"))
    {
        return LegacySqliteDbClass::BundledReadOnly;
    }
    if RETIRED_LEGACY_SQLITE_EXACT.contains(&base)
        || (base.starts_with("dk_layout") && base.ends_with(".db"))
    {
        return LegacySqliteDbClass::RetiredLegacy;
    }
    LegacySqliteDbClass::Unknown
}

/// Result of non-destructively discovering migratable legacy SQLite files in a directory.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DiscoveredSqliteDbs {
    pub verse_annotations_db: Option<PathBuf>,
    pub playlists_db: Option<PathBuf>,
    pub adhkar_db: Option<PathBuf>,
    pub uploads_db: Option<PathBuf>,
    pub recitation_log_db: Option<PathBuf>,
    pub timestamps_v5_db: Option<PathBuf>,
    pub tafaseer_db: Option<PathBuf>,
    pub translations_db: Option<PathBuf>,
    pub skipped_bundled_or_retired: Vec<String>,
}

/// Scans `sqlite_dir` and returns only the 8 user/app migratable SQLite databases,
/// explicitly skipping bundled read-only DBs and retired DBs (`timestamps_v3.db`,
/// `timestamps_v4.db`, `dk_layout*.db`, `irab-v1.db`).
pub fn discover_legacy_sqlite_dbs(sqlite_dir: &Path) -> DiscoveredSqliteDbs {
    let mut out = DiscoveredSqliteDbs::default();
    let existing = |name: &str| -> Option<PathBuf> {
        let p = sqlite_dir.join(name);
        p.is_file().then_some(p)
    };
    out.verse_annotations_db = existing("verse-annotations.db");
    out.playlists_db = existing("playlists.db");
    out.adhkar_db = existing("adhkar.db");
    out.uploads_db = existing("uploads.db");
    out.recitation_log_db = existing("recitation-log.db");
    out.timestamps_v5_db = existing("timestamps_v5.db");
    out.tafaseer_db = existing("tafaseer.db");
    out.translations_db = existing("translations.db");

    if let Ok(entries) = std::fs::read_dir(sqlite_dir) {
        for entry in entries.flatten() {
            if !entry.path().is_file() {
                continue;
            }
            if let Some(name) = entry.file_name().to_str() {
                match classify_legacy_sqlite_db(name) {
                    LegacySqliteDbClass::BundledReadOnly | LegacySqliteDbClass::RetiredLegacy => {
                        out.skipped_bundled_or_retired.push(name.to_owned());
                    }
                    LegacySqliteDbClass::UserMigratable | LegacySqliteDbClass::Unknown => {}
                }
            }
        }
    }
    out.skipped_bundled_or_retired.sort();
    out
}

/// Android RN v2.x sandbox paths matching `IR-AND-001` (`FfiAndroidMigrationPaths`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct AndroidMigrationPaths {
    pub files_dir: String,
    pub sqlite_dir: String,
    pub rk_storage_db_path: Option<String>,
    pub mmkv_dir: Option<String>,
    pub widgets_prefs_json: Option<String>,
    pub i18n_util_prefs_json: Option<String>,
    pub current_system_locales: Vec<String>,
}

/// iOS RN v2.x sandbox paths matching `FfiIosMigrationPaths`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct IosMigrationPaths {
    pub documents_dir: String,
    pub sqlite_dir: String,
    pub async_storage_dir: String,
    pub app_group_dir: String,
    pub legacy_documents_mmkv_dir: Option<String>,
    pub app_group_defaults_json: Option<String>,
    pub current_apple_languages: Vec<String>,
}

/// Converts a decoded [`MmkvMigrationSnapshot`] (from [`crate::mmkv_v4::read_all_migratable_mmkv_stores`])
/// into the `store_id -> { key -> JSON Value }` map consumed by [`RnV2MigrationBundle::mmkv_values`].
///
/// Explicitly skips the 2 disposable Mushaf cache stores (`mushaf-layouts`, `mushaf-line-fits`).
pub fn mmkv_snapshot_to_json_map(
    snapshot: &MmkvMigrationSnapshot,
) -> BTreeMap<String, BTreeMap<String, Value>> {
    let mut out: BTreeMap<String, BTreeMap<String, Value>> = BTreeMap::new();

    // 1. "i18n"
    let mut i18n_map = BTreeMap::new();
    if let Some(ref lang) = snapshot.i18n.language_preference {
        i18n_map.insert(
            "language_preference".to_owned(),
            Value::String(lang.clone()),
        );
    }
    if let Some(store) = snapshot.stores.get("i18n")
        && store.exists
    {
        for key in store.keys() {
            if key == "language_preference" {
                continue;
            }
            if let Some(s) = store.get_string(key) {
                i18n_map.insert(key.to_owned(), Value::String(s));
            } else if let Some(b) = store.get_bool(key) {
                i18n_map.insert(key.to_owned(), Value::Bool(b));
            } else if let Some(n) = store.get_f64(key)
                && let Some(num) = serde_json::Number::from_f64(n)
            {
                i18n_map.insert(key.to_owned(), Value::Number(num));
            }
        }
    }
    if !i18n_map.is_empty() {
        out.insert("i18n".to_owned(), i18n_map);
    }

    // 2. "tablet-sidebar"
    if let Some(collapsed) = snapshot.tablet_sidebar.collapsed {
        let mut m = BTreeMap::new();
        m.insert("collapsed".to_owned(), Value::Bool(collapsed));
        out.insert("tablet-sidebar".to_owned(), m);
    }

    // 3. "analytics"
    if let Some(ref device_id) = snapshot.analytics.device_id {
        let mut m = BTreeMap::new();
        m.insert("device_id".to_owned(), Value::String(device_id.clone()));
        out.insert("analytics".to_owned(), m);
    }

    // 4. "analytics-aggregation"
    let mut agg_map = BTreeMap::new();
    for (date, val) in &snapshot.analytics_aggregation.daily_aggregates {
        agg_map.insert(format!("analytics:daily:{date}"), val.clone());
    }
    if let Some(ref raw) = snapshot.analytics_aggregation.khatmah_current_raw {
        agg_map.insert(
            "analytics:khatmah:current".to_owned(),
            Value::String(raw.clone()),
        );
    } else if let Some(ref val) = snapshot.analytics_aggregation.khatmah_current {
        agg_map.insert("analytics:khatmah:current".to_owned(), val.clone());
    }
    if let Some(goal) = snapshot.analytics_aggregation.daily_goal_minutes {
        if goal.fract() == 0.0 && (0.0..=(i64::MAX as f64)).contains(&goal) {
            agg_map.insert("analytics:goal".to_owned(), Value::from(goal as i64));
        } else if let Some(num) = serde_json::Number::from_f64(goal) {
            agg_map.insert("analytics:goal".to_owned(), Value::Number(num));
        }
    }
    if !agg_map.is_empty() {
        out.insert("analytics-aggregation".to_owned(), agg_map);
    }

    // 5. "mushaf-session"
    let mut session_map = BTreeMap::new();
    if let Some(v) = snapshot.mushaf_session.last_screen_was_mushaf {
        session_map.insert("lastScreenWasMushaf".to_owned(), Value::Bool(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_read_page {
        session_map.insert("lastReadPage".to_owned(), Value::from(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_read_surah_id {
        session_map.insert("lastReadSurahId".to_owned(), Value::from(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_read_surah_page {
        session_map.insert("lastReadSurahPage".to_owned(), Value::from(v));
    }
    if let Some(v) = snapshot.mushaf_session.last_opening_page {
        session_map.insert("lastOpeningPage".to_owned(), Value::from(v));
    }
    if let Some(ref v) = snapshot.mushaf_session.last_opening_text {
        session_map.insert("lastOpeningText".to_owned(), Value::String(v.clone()));
    }
    if !session_map.is_empty() {
        out.insert("mushaf-session".to_owned(), session_map);
    }

    // 6. "timing-set-rewayah"
    if !snapshot.timing_set_rewayah.entries.is_empty() {
        let mut tmap = BTreeMap::new();
        for (rewayat_id, slug) in &snapshot.timing_set_rewayah.entries {
            tmap.insert(rewayat_id.clone(), Value::String(slug.clone()));
        }
        out.insert("timing-set-rewayah".to_owned(), tmap);
    }

    out
}

/// Discovers and reads all legacy iOS React Native v2.x storage sources in strictly read-only mode:
/// - All 8 user-migratable SQLite DBs in `sqlite_dir` (skipping bundled & retired DBs)
/// - `RCTAsyncLocalStorage_V1` (`manifest.json` + MD5 overflow files, plus legacy `<Documents>` fallbacks)
/// - MMKVCore 2.4.0 Meta v4 stores from `app_group_dir` (primary) and `legacy_documents_mmkv_dir`
///   or `<documents_dir>/mmkv` (fallback), explicitly skipping `mushaf-layouts` & `mushaf-line-fits`
/// - App Group `UserDefaults` JSON and `AppleLanguages`.
pub fn load_ios_rn_v2_bundle(
    paths: &IosMigrationPaths,
    migrated_at_ms: i64,
) -> BayaanResult<RnV2MigrationBundle> {
    let mut unreadable_sources = BTreeMap::new();
    let primary_async = Path::new(paths.async_storage_dir.trim());
    let mut fallback_owned: Vec<PathBuf> = Vec::new();
    if !paths.documents_dir.trim().is_empty() {
        let docs = Path::new(paths.documents_dir.trim());
        for sub in IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS {
            let cand = docs.join(sub);
            if cand != primary_async {
                fallback_owned.push(cand);
            }
        }
    }
    let fallback_refs: Vec<&Path> = fallback_owned.iter().map(PathBuf::as_path).collect();
    let async_kv = if paths.async_storage_dir.trim().is_empty() && fallback_refs.is_empty() {
        BTreeMap::new()
    } else {
        match read_ios_async_storage_with_fallbacks(primary_async, &fallback_refs) {
            Ok(report) => report.entries,
            // `RCTAsyncLocalStorage` starts a new manifest when it cannot parse the saved one.
            Err(BayaanError::SerializationError { message }) => {
                unreadable_sources.insert("async_storage".to_owned(), message);
                BTreeMap::new()
            }
            Err(e) => return Err(e),
        }
    };

    let mmkv_fallback: Option<PathBuf> = paths
        .legacy_documents_mmkv_dir
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            let docs = paths.documents_dir.trim();
            (!docs.is_empty()).then(|| Path::new(docs).join("mmkv"))
        });
    let mmkv_primary = Path::new(paths.app_group_dir.trim());
    let mmkv_values = if paths.app_group_dir.trim().is_empty() && mmkv_fallback.is_none() {
        BTreeMap::new()
    } else {
        let snapshot = read_all_migratable_mmkv_stores(mmkv_primary, mmkv_fallback.as_deref())?;
        mmkv_snapshot_to_json_map(&snapshot)
    };

    Ok(RnV2MigrationBundle {
        unreadable_sources,
        ..build_ios_rn_v2_bundle(paths, async_kv, mmkv_values, migrated_at_ms)
    })
}

/// Discovers and reads all legacy Android React Native v2.x storage sources (`IR-AND-001`) in
/// strictly read-only mode:
/// - All 8 user-migratable SQLite DBs in `sqlite_dir` (skipping bundled & retired DBs)
/// - `<databasesDir>/RKStorage` (`catalystLocalStorage`)
/// - MMKVCore 2.4.0 Meta v4 stores from `mmkv_dir` (or `<files_dir>/mmkv`), explicitly skipping
///   `mushaf-layouts` & `mushaf-line-fits`
/// - `bayaan_widgets.xml` JSON, `i18n_util` prefs JSON, and `current_system_locales`.
pub fn load_android_rn_v2_bundle(
    paths: &AndroidMigrationPaths,
    migrated_at_ms: i64,
) -> BayaanResult<RnV2MigrationBundle> {
    let mmkv_dir_opt: Option<PathBuf> = paths
        .mmkv_dir
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            let files = paths.files_dir.trim();
            (!files.is_empty()).then(|| Path::new(files).join("mmkv"))
        });
    let mmkv_values = match mmkv_dir_opt {
        Some(ref dir) if dir.is_dir() => {
            let snapshot = read_all_migratable_mmkv_stores(dir, None)?;
            mmkv_snapshot_to_json_map(&snapshot)
        }
        _ => BTreeMap::new(),
    };

    let mut effective_paths = paths.clone();
    if effective_paths.rk_storage_db_path.is_none() && !paths.sqlite_dir.trim().is_empty() {
        let default_rk = Path::new(paths.sqlite_dir.trim()).join("RKStorage");
        if default_rk.is_file() {
            effective_paths.rk_storage_db_path = Some(default_rk.to_string_lossy().into_owned());
        }
    }

    Ok(build_android_rn_v2_bundle(
        &effective_paths,
        mmkv_values,
        migrated_at_ms,
    ))
}

/// Lightweight, read-only filesystem probe returning `true` if any migratable iOS React Native
/// v2.x storage source exists (one of the 8 user SQLite DBs, `RCTAsyncLocalStorage_V1` manifest,
/// or one of the 6 migratable MMKV stores).
///
/// App Group widget and share keys alone are no evidence of RN data: the native widgets and
/// share extension write the same keys.
///
/// Explicitly ignores bundled/retired SQLite DBs and disposable MMKV cache stores.
pub fn has_ios_rn_v2_legacy_data(paths: &IosMigrationPaths) -> bool {
    if !paths.sqlite_dir.trim().is_empty() {
        let d = discover_legacy_sqlite_dbs(Path::new(paths.sqlite_dir.trim()));
        if d.verse_annotations_db.is_some()
            || d.playlists_db.is_some()
            || d.adhkar_db.is_some()
            || d.uploads_db.is_some()
            || d.recitation_log_db.is_some()
            || d.timestamps_v5_db.is_some()
            || d.tafaseer_db.is_some()
            || d.translations_db.is_some()
        {
            return true;
        }
    }

    if !paths.async_storage_dir.trim().is_empty()
        && Path::new(paths.async_storage_dir.trim())
            .join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME)
            .is_file()
    {
        return true;
    }
    if !paths.documents_dir.trim().is_empty() {
        let docs = Path::new(paths.documents_dir.trim());
        for sub in IOS_ASYNC_STORAGE_LEGACY_FALLBACK_SUBPATHS {
            if docs
                .join(sub)
                .join(IOS_ASYNC_STORAGE_MANIFEST_FILENAME)
                .is_file()
            {
                return true;
            }
        }
    }

    let mut mmkv_dirs: Vec<PathBuf> = Vec::new();
    if !paths.app_group_dir.trim().is_empty() {
        mmkv_dirs.push(PathBuf::from(paths.app_group_dir.trim()));
    }
    if let Some(ref fb) = paths.legacy_documents_mmkv_dir
        && !fb.trim().is_empty()
    {
        mmkv_dirs.push(PathBuf::from(fb.trim()));
    } else if !paths.documents_dir.trim().is_empty() {
        mmkv_dirs.push(Path::new(paths.documents_dir.trim()).join("mmkv"));
    }
    for dir in mmkv_dirs {
        for store_id in MMKV_MIGRATABLE_STORE_IDS {
            if dir.join(store_id).is_file() {
                return true;
            }
        }
    }

    false
}

/// Lightweight, read-only filesystem probe returning `true` if any migratable Android React Native
/// v2.x storage source (`IR-AND-001`) exists (one of the 8 user SQLite DBs, `RKStorage`, or one
/// of the 6 migratable MMKV stores). Widget keys alone are no evidence of RN data: the native
/// widgets write the same keys to the same file.
pub fn has_android_rn_v2_legacy_data(paths: &AndroidMigrationPaths) -> bool {
    if !paths.sqlite_dir.trim().is_empty() {
        let sqlite_dir = Path::new(paths.sqlite_dir.trim());
        let d = discover_legacy_sqlite_dbs(sqlite_dir);
        if d.verse_annotations_db.is_some()
            || d.playlists_db.is_some()
            || d.adhkar_db.is_some()
            || d.uploads_db.is_some()
            || d.recitation_log_db.is_some()
            || d.timestamps_v5_db.is_some()
            || d.tafaseer_db.is_some()
            || d.translations_db.is_some()
        {
            return true;
        }
        if paths.rk_storage_db_path.is_none() && sqlite_dir.join("RKStorage").is_file() {
            return true;
        }
    }

    if let Some(ref rk) = paths.rk_storage_db_path
        && Path::new(rk.trim()).is_file()
    {
        return true;
    }

    let mmkv_dir_opt: Option<PathBuf> = paths
        .mmkv_dir
        .as_deref()
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(PathBuf::from)
        .or_else(|| {
            let files = paths.files_dir.trim();
            (!files.is_empty()).then(|| Path::new(files).join("mmkv"))
        });
    if let Some(dir) = mmkv_dir_opt {
        for store_id in MMKV_MIGRATABLE_STORE_IDS {
            if dir.join(store_id).is_file() {
                return true;
            }
        }
    }

    false
}

/// Builds an [`RnV2MigrationBundle`] from [`AndroidMigrationPaths`] (`IR-AND-001`) plus
/// pre-decoded MMKV v4 store maps (populated by Wave 2 `mmkv_v4` reader or tests).
pub fn build_android_rn_v2_bundle(
    paths: &AndroidMigrationPaths,
    mmkv_values: BTreeMap<String, BTreeMap<String, Value>>,
    migrated_at_ms: i64,
) -> RnV2MigrationBundle {
    let discovered = discover_legacy_sqlite_dbs(Path::new(&paths.sqlite_dir));
    let rk_db = paths
        .rk_storage_db_path
        .as_deref()
        .map(PathBuf::from)
        .filter(|p| p.is_file());
    let docs_dir = if paths.files_dir.trim().is_empty() {
        None
    } else {
        Some(PathBuf::from(&paths.files_dir))
    };

    RnV2MigrationBundle {
        verse_annotations_db: discovered.verse_annotations_db,
        playlists_db: discovered.playlists_db,
        adhkar_db: discovered.adhkar_db,
        uploads_db: discovered.uploads_db,
        recitation_log_db: discovered.recitation_log_db,
        timestamps_v5_db: discovered.timestamps_v5_db,
        tafaseer_db: discovered.tafaseer_db,
        translations_db: discovered.translations_db,
        android_rk_storage_db: rk_db,
        documents_dir: docs_dir,
        mmkv_values,
        widgets_prefs_json: paths.widgets_prefs_json.clone(),
        i18n_util_prefs_json: paths.i18n_util_prefs_json.clone(),
        current_system_locales: paths.current_system_locales.clone(),
        migrated_at_ms,
        ..RnV2MigrationBundle::default()
    }
}

/// Builds an [`RnV2MigrationBundle`] from [`IosMigrationPaths`] plus pre-decoded
/// `RCTAsyncLocalStorage_V1` key-value entries and MMKV v4 store maps.
pub fn build_ios_rn_v2_bundle(
    paths: &IosMigrationPaths,
    async_storage_kv: BTreeMap<String, String>,
    mmkv_values: BTreeMap<String, BTreeMap<String, Value>>,
    migrated_at_ms: i64,
) -> RnV2MigrationBundle {
    let discovered = discover_legacy_sqlite_dbs(Path::new(&paths.sqlite_dir));
    let docs_dir = if paths.documents_dir.trim().is_empty() {
        None
    } else {
        Some(PathBuf::from(&paths.documents_dir))
    };

    RnV2MigrationBundle {
        verse_annotations_db: discovered.verse_annotations_db,
        playlists_db: discovered.playlists_db,
        adhkar_db: discovered.adhkar_db,
        uploads_db: discovered.uploads_db,
        recitation_log_db: discovered.recitation_log_db,
        timestamps_v5_db: discovered.timestamps_v5_db,
        tafaseer_db: discovered.tafaseer_db,
        translations_db: discovered.translations_db,
        documents_dir: docs_dir,
        async_storage_kv,
        mmkv_values,
        app_group_defaults_json: paths.app_group_defaults_json.clone(),
        current_system_locales: paths.current_apple_languages.clone(),
        migrated_at_ms,
        ..RnV2MigrationBundle::default()
    }
}

// ── Ordered Transactional Stages, Progress & Journal Structs ────────────────

/// Ordered atomic stages executed inside `BEGIN IMMEDIATE` transactions.
///
/// User data comes first. [`Self::TimestampsCache`] and [`Self::OfflineEditions`] hold content
/// that can be downloaded again, and the import finishes without them when the disk is full.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, PartialOrd, Ord, Serialize, Deserialize)]
pub enum MigrationStage {
    VerseAnnotations = 1,
    Playlists = 2,
    Adhkar = 3,
    Uploads = 4,
    RecitationLog = 5,
    KeyValueAndMmkv = 6,
    WidgetsAndAppGroup = 7,
    TimestampsCache = 8,
    OfflineEditions = 9,
    Finalize = 10,
}

impl MigrationStage {
    pub const ALL: [Self; 10] = [
        Self::VerseAnnotations,
        Self::Playlists,
        Self::Adhkar,
        Self::Uploads,
        Self::RecitationLog,
        Self::KeyValueAndMmkv,
        Self::WidgetsAndAppGroup,
        Self::TimestampsCache,
        Self::OfflineEditions,
        Self::Finalize,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::VerseAnnotations => "verse_annotations",
            Self::Playlists => "playlists",
            Self::Adhkar => "adhkar",
            Self::Uploads => "uploads",
            Self::RecitationLog => "recitation_log",
            Self::TimestampsCache => "timestamps_cache",
            Self::OfflineEditions => "offline_editions",
            Self::KeyValueAndMmkv => "key_value_and_mmkv",
            Self::WidgetsAndAppGroup => "widgets_and_app_group",
            Self::Finalize => "finalize",
        }
    }

    pub const fn zero_based_index(self) -> u32 {
        (self as u32) - 1
    }
}

/// Monotonic progress update emitted before each stage and on completion.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct MigrationProgressUpdate {
    pub stage: MigrationStage,
    pub stage_name: String,
    pub completed_stages: u32,
    pub total_stages: u32,
    /// Strictly monotonic fraction in `[0.0, 1.0]`.
    pub progress_fraction: f64,
    /// Strictly monotonic integer percentage in `0..=100`.
    pub progress_percent: u8,
}

impl MigrationProgressUpdate {
    fn for_step(stage: MigrationStage, completed_stages: u32, total_stages: u32) -> Self {
        let clamped_done = completed_stages.min(total_stages);
        let denom = total_stages.max(1);
        let fraction = (f64::from(clamped_done) / f64::from(denom)).clamp(0.0, 1.0);
        let percent = ((clamped_done.saturating_mul(100)) / denom).min(100) as u8;
        Self {
            stage,
            stage_name: stage.as_str().to_owned(),
            completed_stages: clamped_done,
            total_stages: denom,
            progress_fraction: fraction,
            progress_percent: percent,
        }
    }
}

/// Persistent row inside `UserDb`'s `migration_journal` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MigrationJournalEntry {
    pub stage: String,
    pub status: String,
    pub schema_version: u32,
    pub checksum: String,
    pub rows_imported: usize,
    pub updated_at: i64,
}

// ── Public Bundle, Report & Verification Types ──────────────────────────────

/// Inputs for a full non-destructive React Native v2 -> Bayaan 4.0 migration.
///
/// Every field is optional so Android/iOS callers pass whichever legacy databases,
/// AsyncStorage snapshots, MMKV decoded maps, and widget defaults exist on the device.
#[derive(Debug, Clone, Default, Serialize, Deserialize)]
pub struct RnV2MigrationBundle {
    /// Legacy `verse-annotations.db` (`bookmarks`, `notes`, `highlights`, optional `notes_new`).
    pub verse_annotations_db: Option<PathBuf>,
    /// Legacy `playlists.db` (`user_playlists`, `playlist_items`).
    pub playlists_db: Option<PathBuf>,
    /// Legacy `adhkar.db` (`dhikr_favorites`, `dhikr_counts`).
    pub adhkar_db: Option<PathBuf>,
    /// Legacy `uploads.db` (`uploaded_recitations`, `custom_reciters`).
    pub uploads_db: Option<PathBuf>,
    /// Legacy Android React Native AsyncStorage SQLite DB (`RKStorage` with `catalystLocalStorage`).
    pub android_rk_storage_db: Option<PathBuf>,
    /// Optional direct AsyncStorage / Zustand JSON payloads (overrides/supplements `RKStorage`).
    pub mushaf_settings_json: Option<String>,
    pub recently_played_json: Option<String>,
    pub favorite_reciters_json: Option<String>,
    pub favorite_reciters_timestamps_json: Option<String>,
    pub loved_tracks_json: Option<String>,
    pub downloads_json: Option<String>,
    pub tafseer_store_json: Option<String>,
    pub khatmah_json: Option<String>,
    /// Arbitrary additional legacy key-value preferences (stored under `user_preferences`).
    #[serde(default)]
    pub extra_preferences: BTreeMap<String, String>,
    /// Timestamp (Unix ms) stamped onto imported preferences & migration metadata.
    #[serde(default)]
    pub migrated_at_ms: i64,
    /// Legacy `recitation-log.db` (schema versions 1–4).
    #[serde(default)]
    pub recitation_log_db: Option<PathBuf>,
    /// Legacy `timestamps_v5.db` (strictly ignores `timestamps_v3.db` and `timestamps_v4.db`).
    #[serde(default)]
    pub timestamps_v5_db: Option<PathBuf>,
    /// Legacy `tafaseer.db` (downloaded offline tafaseer editions).
    #[serde(default)]
    pub tafaseer_db: Option<PathBuf>,
    /// Legacy `translations.db` (downloaded offline translation editions).
    #[serde(default)]
    pub translations_db: Option<PathBuf>,
    /// User documents directory (iOS `<Documents>/` or Android `<filesDir>/`) for read-only
    /// MP3 `fileSize == 0` recomputation & media continuity verification.
    #[serde(default)]
    pub documents_dir: Option<PathBuf>,
    /// Optional directory containing Tilawa ONNX model artifacts for continuity verification.
    #[serde(default)]
    pub models_dir: Option<PathBuf>,
    /// Full key-value AsyncStorage snapshot (e.g. from iOS `RCTAsyncLocalStorage_V1` reader).
    #[serde(default)]
    pub async_storage_kv: BTreeMap<String, String>,
    /// Decoded MMKV v4 stores (`store_id -> { key -> JSON value }`).
    /// Disposable caches (`mushaf-layouts`, `mushaf-line-fits`) are ignored automatically.
    #[serde(default)]
    pub mmkv_values: BTreeMap<String, BTreeMap<String, Value>>,
    /// Explicit override for MMKV `i18n.language_preference` (`'system' | 'en' | 'ar' | ...`).
    #[serde(default)]
    pub language_preference: Option<String>,
    /// iOS App Group (`group.com.bayaan.app`) `UserDefaults` JSON object (9 keys).
    #[serde(default)]
    pub app_group_defaults_json: Option<String>,
    /// Android `bayaan_widgets.xml` SharedPreferences JSON object.
    #[serde(default)]
    pub widgets_prefs_json: Option<String>,
    /// Android `i18n_util` SharedPreferences JSON object.
    #[serde(default)]
    pub i18n_util_prefs_json: Option<String>,
    /// System/App locale list (Android `current_system_locales` or iOS `AppleLanguages`).
    #[serde(default)]
    pub current_system_locales: Vec<String>,
    /// Sources found damaged while the bundle was loaded (`source -> reason`). They count as
    /// empty, as they did in the RN app.
    #[serde(default)]
    pub unreadable_sources: BTreeMap<String, String>,
}

/// Detailed summary of every category migrated from React Native v2 -> Bayaan 4.0.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnV2FullMigrationReport {
    pub bookmarks_imported: usize,
    pub notes_imported: usize,
    pub highlights_imported: usize,
    pub playlists_imported: usize,
    pub playlist_items_imported: usize,
    pub reading_progress_imported: usize,
    pub listening_history_imported: usize,
    pub favorite_reciters_imported: usize,
    pub favorite_surahs_imported: usize,
    pub favorite_adhkar_imported: usize,
    pub tasbih_counts_imported: usize,
    pub khatmah_plans_imported: usize,
    pub custom_reciters_imported: usize,
    pub user_uploads_imported: usize,
    pub downloads_imported: usize,
    pub preferences_imported: usize,
    pub skipped_invalid: usize,
    #[serde(default)]
    pub recitation_takes_imported: usize,
    #[serde(default)]
    pub recitation_take_ayat_imported: usize,
    #[serde(default)]
    pub recitation_word_results_imported: usize,
    #[serde(default)]
    pub recitation_dismissed_flags_imported: usize,
    #[serde(default)]
    pub timestamps_cached_surahs_imported: usize,
    #[serde(default)]
    pub timestamps_ayahs_imported: usize,
    #[serde(default)]
    pub tafaseer_editions_imported: usize,
    #[serde(default)]
    pub tafaseer_verses_imported: usize,
    #[serde(default)]
    pub translation_editions_imported: usize,
    #[serde(default)]
    pub translation_verses_imported: usize,
    #[serde(default)]
    pub search_history_imported: usize,
    #[serde(default)]
    pub share_handoffs_imported: usize,
    #[serde(default)]
    pub widget_pending_tasbeeh_drained: usize,
    #[serde(default)]
    pub widget_pending_events_drained: usize,
    #[serde(default)]
    pub reciter_merges_applied: usize,
    #[serde(default)]
    pub download_sizes_recomputed: usize,
}

/// Per-category count check emitted by [`UserDb::verify_rn_v2_migration`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CategoryVerification {
    pub category: String,
    pub source_count: usize,
    pub migrated_count: usize,
    pub passed: bool,
    pub note: Option<String>,
}

/// Read-only audit of on-disk user media artifacts preserved untouched across upgrade.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct MediaContinuityReport {
    pub downloaded_mp3_files_found: usize,
    pub downloaded_mp3_total_bytes: u64,
    pub stale_part_files_detected: usize,
    pub qcf_v4_fonts_preserved: usize,
    pub legacy_qcf_v2_fonts_detected: usize,
    pub user_recitation_files_found: usize,
    pub tilawa_onnx_models_found: usize,
    pub missing_tracked_upload_files: Vec<String>,
}

/// Complete verification report comparing legacy sources against migrated [`UserDb`] state.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MigrationVerificationReport {
    pub passed: bool,
    pub migration_completed: bool,
    pub journal_stages_completed: usize,
    pub journal_stages_total: usize,
    pub categories: Vec<CategoryVerification>,
    pub media_continuity: MediaContinuityReport,
    pub verification_checksum: String,
    pub mismatches: Vec<String>,
}

/// Migrated offline tafseer edition metadata preserved from `tafaseer.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MigratedTafseerEdition {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub language: String,
    pub direction: String,
    pub downloaded_at_ms: i64,
    pub verse_count: usize,
}

/// Migrated offline translation edition metadata preserved from `translations.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MigratedTranslationEdition {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub language: String,
    pub direction: String,
    pub downloaded_at_ms: i64,
    pub verse_count: usize,
}

/// One migrated offline tafseer verse row stored in `UserDb::migrated_tafaseer`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MigratedTafseerVerseRow {
    pub identifier: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub text: String,
    pub group_verse_key: Option<String>,
    pub from_ayah: Option<u16>,
    pub to_ayah: Option<u16>,
}

/// One migrated offline translation verse row stored in `UserDb::migrated_translations`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MigratedTranslationVerseRow {
    pub identifier: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub text: String,
}

/// One migrated cached surah metadata row stored in `UserDb::migrated_cached_surahs`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MigratedCachedSurahRow {
    pub rewayat_id: String,
    pub surah_number: u16,
    pub source: String,
    pub fetched_at_ms: i64,
    pub data_version: u32,
}

/// One migrated ayah timestamp row stored in `UserDb::migrated_ayah_timestamps`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct MigratedAyahTimestampRow {
    pub rewayat_id: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
}

/// Summary of Android `bayaan_widgets.xml` / iOS App Group widget state drain.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct WidgetPrefsDrainSummary {
    pub drained_keys: Vec<String>,
    pub preserved_config_keys: Vec<String>,
    pub pending_tasbeeh_applied: usize,
    pub pending_events_drained: usize,
    pub adhkar_session_preserved: bool,
    pub share_handoffs_imported: usize,
}

// ── Public Reciter Merge, Rewayah & Media Continuity Helpers ────────────────

/// Maps a reciter ID through `RECITER_MERGES`, returning the canonical target ID.
pub fn canonical_reciter_id(id: &str) -> &str {
    for rule in RECITER_MERGES {
        if id == rule.from_id {
            return rule.to_id;
        }
    }
    id
}

/// Remaps a string through `RECITER_MERGES` matching `utils/reciterMerges.ts`:
/// - exact `from_id`, `from_slug`, `from_name`
/// - prefixed composite IDs `<from_id>-...` and `<from_id>:...`
/// - intentionally leaves filenames like `001_<from_id>_123.mp3` untouched!
pub fn remap_reciter_string(text: &str) -> String {
    for rule in RECITER_MERGES {
        if text == rule.from_id {
            return rule.to_id.to_owned();
        }
        if text == rule.from_slug {
            return rule.to_slug.to_owned();
        }
        if text == rule.from_name {
            return rule.to_name.to_owned();
        }
        if let Some(rest) = text.strip_prefix(rule.from_id)
            && (rest.starts_with('-') || rest.starts_with(':'))
        {
            return format!("{}{}", rule.to_id, rest);
        }
    }
    text.to_owned()
}

/// Recursively remaps `RECITER_MERGES` references inside any JSON value, deduplicating
/// string arrays and preserving existing target keys on object-key collisions.
pub fn remap_merged_reciter_value(value: &Value) -> (Value, bool) {
    match value {
        Value::String(s) => {
            let next = remap_reciter_string(s);
            let changed = next != *s;
            (Value::String(next), changed)
        }
        Value::Array(items) => {
            let mut next_items = Vec::with_capacity(items.len());
            let mut changed = false;
            for item in items {
                let (mapped, c) = remap_merged_reciter_value(item);
                if c {
                    changed = true;
                }
                next_items.push(mapped);
            }
            if !changed {
                return (value.clone(), false);
            }
            if next_items.iter().all(Value::is_string) {
                let mut seen = HashSet::new();
                let mut deduped = Vec::with_capacity(next_items.len());
                for item in next_items {
                    if let Value::String(ref s) = item
                        && seen.insert(s.clone())
                    {
                        deduped.push(item);
                    }
                }
                return (Value::Array(deduped), true);
            }
            (Value::Array(next_items), true)
        }
        Value::Object(map) => {
            let mut next = Map::with_capacity(map.len());
            let mut changed = false;
            for (k, v) in map {
                let next_key = remap_reciter_string(k);
                let (next_val, c) = remap_merged_reciter_value(v);
                if next_key != *k || c {
                    changed = true;
                }
                if next_key != *k && map.contains_key(&next_key) {
                    continue;
                }
                next.insert(next_key, next_val);
            }
            if changed {
                (Value::Object(next), true)
            } else {
                (value.clone(), false)
            }
        }
        _ => (value.clone(), false),
    }
}

/// Merges `agg.reciters[fromId]` into `agg.reciters[toId]` by summing milliseconds and
/// deleting `fromId` (`services/analytics/LocalAggregationStore.ts::remapReciterId`).
pub fn remap_analytics_daily_reciters(value: &Value) -> (Value, bool) {
    let Some(obj) = value.as_object() else {
        return (value.clone(), false);
    };
    let Some(reciters_obj) = obj.get("reciters").and_then(Value::as_object) else {
        return (value.clone(), false);
    };
    let mut new_reciters = reciters_obj.clone();
    let mut changed = false;
    for rule in RECITER_MERGES {
        if let Some(from_val) = new_reciters.remove(rule.from_id) {
            let from_ms = from_val
                .as_i64()
                .or_else(|| from_val.as_f64().map(|f| f.round() as i64))
                .unwrap_or(0)
                .max(0);
            let existing_ms = new_reciters
                .get(rule.to_id)
                .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|f| f.round() as i64)))
                .unwrap_or(0)
                .max(0);
            new_reciters.insert(
                rule.to_id.to_owned(),
                Value::from(existing_ms.saturating_add(from_ms)),
            );
            changed = true;
        }
    }
    if !changed {
        return (value.clone(), false);
    }
    let mut next_obj = obj.clone();
    next_obj.insert("reciters".to_owned(), Value::Object(new_reciters));
    (Value::Object(next_obj), true)
}

/// Migrates all 8 persisted rewayah slugs (and all 20 canonical slugs) with exact
/// `unknown_fallback = "hafs"`.
pub fn migrate_persisted_rewayah_id(raw: &str) -> &'static str {
    let trimmed = raw.trim().to_ascii_lowercase();
    for (legacy, canonical) in REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8 {
        if trimmed == legacy {
            return canonical;
        }
    }
    canonicalize_persisted_rewayah_id(&trimmed)
}

/// Classifies keys inside an Android `bayaan_widgets.xml` JSON object into
/// `(drainable_keys, preserved_config_keys)` so Android callers know which transient
/// widget keys to clear after verification passes while leaving `config.<appWidgetId>`
/// entries untouched in `SharedPreferences`. Queued analytics events (`pendingEvents`) are not
/// imported, so they are not drainable: the live widget sync sends them.
pub fn classify_widget_prefs_keys(raw_json: &str) -> (Vec<String>, Vec<String>) {
    let mut drainable = Vec::new();
    let mut preserved_configs = Vec::new();
    let Ok(Value::Object(map)) = serde_json::from_str::<Value>(raw_json) else {
        return (drainable, preserved_configs);
    };
    for key in map.keys() {
        if key.starts_with("config.") {
            preserved_configs.push(key.clone());
        } else if matches!(
            key.as_str(),
            "pendingTasbeeh"
                | "widgets.pendingTasbeeh"
                | "adhkarSession"
                | "widgets.adhkarSession"
                | "bayaanShareKey"
        ) {
            drainable.push(key.clone());
        }
    }
    drainable.sort();
    preserved_configs.sort();
    (drainable, preserved_configs)
}

/// Performs a strictly read-only filesystem audit of downloaded surah MP3s, QCF v4 fonts,
/// `user-recitations/`, and Tilawa ONNX model artifacts. Never modifies or deletes files.
pub fn inspect_media_continuity(
    documents_dir: &Path,
    models_dir: Option<&Path>,
    tracked_upload_paths: &[String],
) -> MediaContinuityReport {
    let mut report = MediaContinuityReport::default();

    // 1. Downloaded surah MP3s in `<documents_dir>/<padded3>_*.mp3` + stale `.part`
    if let Ok(entries) = std::fs::read_dir(documents_dir) {
        for entry in entries.flatten() {
            let path = entry.path();
            if !path.is_file() {
                continue;
            }
            let Some(name) = entry.file_name().to_str().map(str::to_owned) else {
                continue;
            };
            if name.ends_with(".part") {
                report.stale_part_files_detected += 1;
            } else if is_surah_mp3_filename(&name) {
                report.downloaded_mp3_files_found += 1;
                if let Ok(meta) = entry.metadata() {
                    report.downloaded_mp3_total_bytes =
                        report.downloaded_mp3_total_bytes.saturating_add(meta.len());
                }
            }
        }
    }

    // 2. QCF v4 fonts in `<documents_dir>/qcf-fonts/p{1..604}-v4.ttf`
    let qcf_dir = documents_dir.join("qcf-fonts");
    if let Ok(entries) = std::fs::read_dir(&qcf_dir) {
        for entry in entries.flatten() {
            if !entry.path().is_file() {
                continue;
            }
            if let Some(name) = entry.file_name().to_str() {
                if is_qcf_v4_font_filename(name) {
                    report.qcf_v4_fonts_preserved += 1;
                } else if is_legacy_qcf_v2_font_filename(name) {
                    report.legacy_qcf_v2_fonts_detected += 1;
                }
            }
        }
    }

    // 3. User uploaded recitations in `<documents_dir>/user-recitations/`
    let uploads_dir = documents_dir.join("user-recitations");
    let mut present_upload_names = HashSet::new();
    if let Ok(entries) = std::fs::read_dir(&uploads_dir) {
        for entry in entries.flatten() {
            if entry.path().is_file()
                && let Some(name) = entry.file_name().to_str()
            {
                report.user_recitation_files_found += 1;
                present_upload_names.insert(name.to_owned());
            }
        }
    }
    for tracked in tracked_upload_paths {
        let base = extract_basename(tracked);
        if !base.is_empty()
            && !present_upload_names.contains(base)
            && !uploads_dir.join(base).is_file()
        {
            report.missing_tracked_upload_files.push(base.to_owned());
        }
    }
    report.missing_tracked_upload_files.sort();

    // 4. Tilawa ONNX model artifacts (explicit `models_dir` or standard subdirs)
    let mut onnx_paths = BTreeSet::new();
    let mut candidate_dirs: Vec<PathBuf> = vec![
        documents_dir.join("models"),
        documents_dir.join("tilawa"),
        documents_dir.join("onnx"),
    ];
    if let Some(mdir) = models_dir {
        candidate_dirs.push(mdir.to_path_buf());
    }
    for dir in candidate_dirs {
        collect_onnx_files(&dir, &mut onnx_paths);
    }
    report.tilawa_onnx_models_found = onnx_paths.len();

    report
}

// ── UserDb Migration & Verification Entry Points ────────────────────────────

impl UserDb {
    /// Returns `true` if `migrate_rn_v2_bundle` has completed on this database.
    pub fn is_full_v2_migration_completed(&self) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare("SELECT value FROM user_meta WHERE key = 'migration_v2_full_completed'")
            .map_err(map_sqlite_err)?;
        let mut rows = stmt.query([]).map_err(map_sqlite_err)?;
        if let Some(row) = rows.next().map_err(map_sqlite_err)? {
            let val: String = row.get(0).map_err(map_sqlite_err)?;
            return Ok(val == "1");
        }
        Ok(false)
    }

    /// Runs a complete, non-destructive, transactional, idempotent RN v2 -> Bayaan 4.0
    /// migration across all 8 legacy SQLite databases, AsyncStorage/RKStorage, MMKV v4
    /// store maps, and iOS/Android widget state.
    pub fn migrate_rn_v2_bundle(
        &self,
        bundle: &RnV2MigrationBundle,
    ) -> BayaanResult<RnV2FullMigrationReport> {
        self.migrate_rn_v2_bundle_with_options(bundle, None, |_| {})
    }

    /// Runs the transactional, journaled RN v2 -> Bayaan 4.0 migration with inter-stage
    /// cancellation (`AtomicBool`) and strictly monotonic progress callbacks.
    ///
    /// If `cancel` becomes `true` before any stage begins, returns `Err(BayaanError::Cancelled)`
    /// leaving all previously committed stages durable in `migration_journal` and the interrupted
    /// stage cleanly untouched so a subsequent retry resumes seamlessly.
    pub fn migrate_rn_v2_bundle_with_options<F>(
        &self,
        bundle: &RnV2MigrationBundle,
        cancel: Option<&AtomicBool>,
        mut on_progress: F,
    ) -> BayaanResult<RnV2FullMigrationReport>
    where
        F: FnMut(MigrationProgressUpdate),
    {
        self.ensure_migration_tables()?;

        let mut report = RnV2FullMigrationReport::default();
        let total_stages = MigrationStage::ALL.len() as u32;

        // Pre-compute the merged KV map & effective language/consent once (read-only).
        let mut skipped_sources = bundle.unreadable_sources.clone();
        let bundle = &without_damaged_user_databases(bundle, &mut skipped_sources)?;
        let merged_kv = collect_legacy_kv_map(bundle, &mut skipped_sources)?;

        for stage in MigrationStage::ALL {
            check_cancel(cancel)?;
            on_progress(MigrationProgressUpdate::for_step(
                stage,
                stage.zero_based_index(),
                total_stages,
            ));
            check_cancel(cancel)?;

            match stage {
                MigrationStage::VerseAnnotations => {
                    self.run_stage_verse_annotations(bundle, &mut report)?;
                }
                MigrationStage::Playlists => {
                    self.run_stage_playlists(bundle, &mut report)?;
                }
                MigrationStage::Adhkar => {
                    self.run_stage_adhkar(bundle, &mut report)?;
                }
                MigrationStage::Uploads => {
                    self.run_stage_uploads(bundle, &mut report)?;
                }
                MigrationStage::RecitationLog => {
                    self.run_stage_recitation_log(bundle, &mut report)?;
                }
                MigrationStage::TimestampsCache => {
                    self.run_downloadable_stage(
                        stage,
                        &[("timestamps_v5.db", bundle.timestamps_v5_db.as_deref())],
                        bundle.migrated_at_ms,
                        &mut report,
                        |report| self.run_stage_timestamps_v5(bundle, report),
                    )?;
                }
                MigrationStage::OfflineEditions => {
                    self.run_downloadable_stage(
                        stage,
                        &[
                            ("tafaseer.db", bundle.tafaseer_db.as_deref()),
                            ("translations.db", bundle.translations_db.as_deref()),
                        ],
                        bundle.migrated_at_ms,
                        &mut report,
                        |report| self.run_stage_offline_editions(bundle, report),
                    )?;
                }
                MigrationStage::KeyValueAndMmkv => {
                    self.run_stage_key_value_and_mmkv(
                        bundle,
                        &merged_kv,
                        &skipped_sources,
                        &mut report,
                    )?;
                }
                MigrationStage::WidgetsAndAppGroup => {
                    self.run_stage_widgets_and_app_group(bundle, &mut report)?;
                }
                MigrationStage::Finalize => {
                    self.run_stage_finalize(bundle, &merged_kv)?;
                }
            }
        }

        on_progress(MigrationProgressUpdate::for_step(
            MigrationStage::Finalize,
            total_stages,
            total_stages,
        ));
        Ok(report)
    }

    /// End-to-end pure-Rust iOS React Native v2.x upgrade migrator: reads MMKVCore 2.4.0 Meta v4
    /// (App Group root primary + `<Documents>/mmkv` fallback), `RCTAsyncLocalStorage_V1` (inline +
    /// MD5 overflow files), all 8 legacy SQLite DBs, and App Group `UserDefaults` JSON in strictly
    /// read-only mode, executing inside 10 atomic `BEGIN IMMEDIATE` journaled stages.
    pub fn migrate_ios_rn_v2<F>(
        &self,
        paths: &IosMigrationPaths,
        migrated_at_ms: i64,
        cancel: Option<&AtomicBool>,
        on_progress: F,
    ) -> BayaanResult<RnV2FullMigrationReport>
    where
        F: FnMut(MigrationProgressUpdate),
    {
        check_cancel(cancel)?;
        let bundle = load_ios_rn_v2_bundle(paths, migrated_at_ms)?;
        self.migrate_rn_v2_bundle_with_options(&bundle, cancel, on_progress)
    }

    /// End-to-end pure-Rust iOS React Native v2.x verification checking every source category,
    /// `RECITER_MERGES` invariant, `rewayah_id` canonicalization, journal completeness, and
    /// read-only on-disk media continuity.
    pub fn verify_ios_rn_v2_migration(
        &self,
        paths: &IosMigrationPaths,
    ) -> BayaanResult<MigrationVerificationReport> {
        let ts = self.latest_migration_journal_timestamp_ms()?.unwrap_or(0);
        let bundle = load_ios_rn_v2_bundle(paths, ts)?;
        self.verify_rn_v2_migration(&bundle)
    }

    /// End-to-end pure-Rust Android React Native v2.x upgrade migrator (`IR-AND-001`): reads
    /// `<databasesDir>/RKStorage`, `<filesDir>/mmkv` (Meta v4), all 8 legacy SQLite DBs,
    /// `bayaan_widgets.xml` JSON, `i18n_util` prefs JSON, and `current_system_locales` in strictly
    /// read-only mode, executing inside 10 atomic `BEGIN IMMEDIATE` journaled stages.
    pub fn migrate_android_rn_v2<F>(
        &self,
        paths: &AndroidMigrationPaths,
        migrated_at_ms: i64,
        cancel: Option<&AtomicBool>,
        on_progress: F,
    ) -> BayaanResult<RnV2FullMigrationReport>
    where
        F: FnMut(MigrationProgressUpdate),
    {
        check_cancel(cancel)?;
        let bundle = load_android_rn_v2_bundle(paths, migrated_at_ms)?;
        self.migrate_rn_v2_bundle_with_options(&bundle, cancel, on_progress)
    }

    /// End-to-end pure-Rust Android React Native v2.x verification (`IR-AND-001`) checking every
    /// source category, `RECITER_MERGES` invariant, `rewayah_id` canonicalization, journal
    /// completeness, and read-only on-disk media continuity.
    pub fn verify_android_rn_v2_migration(
        &self,
        paths: &AndroidMigrationPaths,
    ) -> BayaanResult<MigrationVerificationReport> {
        let ts = self.latest_migration_journal_timestamp_ms()?.unwrap_or(0);
        let bundle = load_android_rn_v2_bundle(paths, ts)?;
        self.verify_rn_v2_migration(&bundle)
    }

    fn latest_migration_journal_timestamp_ms(&self) -> BayaanResult<Option<i64>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let ts: Option<i64> = conn
            .query_row("SELECT MAX(updated_at) FROM migration_journal", [], |r| {
                r.get(0)
            })
            .map_err(map_sqlite_err)?;
        Ok(ts)
    }

    /// Convenience helper migrating directly from an Android React Native `RKStorage` SQLite DB.
    pub fn migrate_from_android_rk_storage(
        &self,
        rk_storage_path: impl AsRef<Path>,
        migrated_at_ms: i64,
    ) -> BayaanResult<RnV2FullMigrationReport> {
        let bundle = RnV2MigrationBundle {
            android_rk_storage_db: Some(rk_storage_path.as_ref().to_path_buf()),
            migrated_at_ms,
            ..Default::default()
        };
        self.migrate_rn_v2_bundle(&bundle)
    }

    /// Returns all persisted rows from `migration_journal`, ordered by `stage ASC`.
    pub fn list_migration_journal(&self) -> BayaanResult<Vec<MigrationJournalEntry>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT stage, status, schema_version, checksum, rows_imported, updated_at
                   FROM migration_journal
                  ORDER BY stage ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (stage, status, schema_ver, checksum, rows_imported, updated_at) =
                row.map_err(map_sqlite_err)?;
            out.push(MigrationJournalEntry {
                stage,
                status,
                schema_version: u32::try_from(schema_ver.max(0)).unwrap_or(0),
                checksum,
                rows_imported: usize::try_from(rows_imported.max(0)).unwrap_or(0),
                updated_at,
            });
        }
        Ok(out)
    }

    /// Lists all preserved offline tafseer editions imported from `tafaseer.db`.
    pub fn list_migrated_tafseer_editions(&self) -> BayaanResult<Vec<MigratedTafseerEdition>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                   FROM migrated_tafseer_metadata
                  ORDER BY identifier ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, name, en_name, lang, dir, dl_at, vc) = row.map_err(map_sqlite_err)?;
            out.push(MigratedTafseerEdition {
                identifier: id,
                name,
                english_name: en_name,
                language: lang,
                direction: dir,
                downloaded_at_ms: dl_at,
                verse_count: usize::try_from(vc.max(0)).unwrap_or(0),
            });
        }
        Ok(out)
    }

    /// Lists all preserved offline translation editions imported from `translations.db`.
    pub fn list_migrated_translation_editions(
        &self,
    ) -> BayaanResult<Vec<MigratedTranslationEdition>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                   FROM migrated_translation_metadata
                  ORDER BY identifier ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, name, en_name, lang, dir, dl_at, vc) = row.map_err(map_sqlite_err)?;
            out.push(MigratedTranslationEdition {
                identifier: id,
                name,
                english_name: en_name,
                language: lang,
                direction: dir,
                downloaded_at_ms: dl_at,
                verse_count: usize::try_from(vc.max(0)).unwrap_or(0),
            });
        }
        Ok(out)
    }

    /// Returns total migrated tafseer verse rows preserved from `tafaseer.db`.
    pub fn count_migrated_tafaseer_verses(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_tafaseer")
    }

    /// Returns total migrated translation verse rows preserved from `translations.db`.
    pub fn count_migrated_translation_verses(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_translations")
    }

    /// Returns total migrated cached surah entries preserved from `timestamps_v5.db`.
    pub fn count_migrated_timestamp_cached_surahs(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_cached_surahs")
    }

    /// Returns total migrated ayah timing rows preserved from `timestamps_v5.db`.
    pub fn count_migrated_timestamp_ayahs(&self) -> BayaanResult<usize> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        count_table_rows(&conn, "migrated_ayah_timestamps")
    }

    /// Lists all preserved offline tafseer verse rows for `identifier` from `migrated_tafaseer`.
    pub fn list_migrated_tafaseer_verses_for_edition(
        &self,
        identifier: &str,
    ) -> BayaanResult<Vec<MigratedTafseerVerseRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, verse_key, surah_number, ayah_number, text,
                        group_verse_key, from_ayah, to_ayah
                   FROM migrated_tafaseer
                  WHERE identifier = ?1
                  ORDER BY surah_number ASC, ayah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([identifier], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, Option<i64>>(6)?,
                    row.get::<_, Option<i64>>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, vk, surah_i, ayah_i, text, group_vk, from_opt, to_opt) =
                row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = u16::try_from(surah_i) else {
                continue;
            };
            let Ok(ayah_number) = u16::try_from(ayah_i) else {
                continue;
            };
            out.push(MigratedTafseerVerseRow {
                identifier: id,
                verse_key: vk,
                surah_number,
                ayah_number,
                text,
                group_verse_key: group_vk.filter(|s| !s.trim().is_empty()),
                from_ayah: from_opt.and_then(|v| u16::try_from(v).ok()),
                to_ayah: to_opt.and_then(|v| u16::try_from(v).ok()),
            });
        }
        Ok(out)
    }

    /// Lists all preserved offline translation verse rows for `identifier` from `migrated_translations`.
    pub fn list_migrated_translation_verses_for_edition(
        &self,
        identifier: &str,
    ) -> BayaanResult<Vec<MigratedTranslationVerseRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, verse_key, surah_number, ayah_number, text
                   FROM migrated_translations
                  WHERE identifier = ?1
                  ORDER BY surah_number ASC, ayah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([identifier], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id, vk, surah_i, ayah_i, text) = row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = u16::try_from(surah_i) else {
                continue;
            };
            let Ok(ayah_number) = u16::try_from(ayah_i) else {
                continue;
            };
            out.push(MigratedTranslationVerseRow {
                identifier: id,
                verse_key: vk,
                surah_number,
                ayah_number,
                text,
            });
        }
        Ok(out)
    }

    /// Lists all migrated cached surah metadata rows from `migrated_cached_surahs`.
    pub fn list_migrated_cached_surahs(&self) -> BayaanResult<Vec<MigratedCachedSurahRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT rewayat_id, surah_number, source, fetched_at_ms, data_version
                   FROM migrated_cached_surahs
                  ORDER BY rewayat_id ASC, surah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (rewayat_id, surah_i, source, fetched_at_ms, data_version_i) =
                row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = u16::try_from(surah_i) else {
                continue;
            };
            if !(1..=114).contains(&surah_number) {
                continue;
            }
            out.push(MigratedCachedSurahRow {
                rewayat_id,
                surah_number,
                source,
                fetched_at_ms,
                data_version: u32::try_from(data_version_i.max(0)).unwrap_or(0),
            });
        }
        Ok(out)
    }

    /// Lists all migrated ayah timestamp rows for `(rewayat_id, surah_number)` from
    /// `migrated_ayah_timestamps`, preserving `ayah_number == 0` pre-roll entries.
    pub fn list_migrated_ayah_timestamps_for_surah(
        &self,
        rewayat_id: &str,
        surah_number: u16,
    ) -> BayaanResult<Vec<MigratedAyahTimestampRow>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT rewayat_id, surah_number, ayah_number,
                        timestamp_from_ms, timestamp_to_ms, duration_ms
                   FROM migrated_ayah_timestamps
                  WHERE rewayat_id = ?1 AND surah_number = ?2
                  ORDER BY ayah_number ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map(params![rewayat_id, i64::from(surah_number)], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                    row.get::<_, i64>(5)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (rid, surah_i, ayah_i, from_i, to_i, dur_i) = row.map_err(map_sqlite_err)?;
            let Ok(sn) = u16::try_from(surah_i) else {
                continue;
            };
            let Ok(ayah) = u16::try_from(ayah_i) else {
                continue;
            };
            let from_ms = u64::try_from(from_i.max(0)).unwrap_or(0);
            let to_ms = u64::try_from(to_i.max(0)).unwrap_or(from_ms).max(from_ms);
            let duration_ms = u64::try_from(dur_i.max(0)).unwrap_or(0);
            out.push(MigratedAyahTimestampRow {
                rewayat_id: rid,
                surah_number: sn,
                ayah_number: ayah,
                timestamp_from_ms: from_ms,
                timestamp_to_ms: to_ms,
                duration_ms,
            });
        }
        Ok(out)
    }

    /// Returns the committed `migration_journal.checksum` for `stage`, if completed.
    pub fn migration_stage_checksum(&self, stage: MigrationStage) -> BayaanResult<Option<String>> {
        self.ensure_migration_tables()?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.query_row(
            "SELECT checksum FROM migration_journal WHERE stage = ?1 AND status = 'completed'",
            [stage.as_str()],
            |row| row.get::<_, String>(0),
        )
        .optional()
        .map_err(map_sqlite_err)
    }

    /// Reads an arbitrary key from `user_meta`.
    pub fn get_migration_meta(&self, key: &str) -> BayaanResult<Option<String>> {
        let conn = lock_mutex(&self.conn, "user")?;
        read_user_meta(&conn, key)
    }

    /// Upserts a key into `user_meta`.
    pub fn set_migration_meta(&self, key: &str, value: &str) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        write_user_meta(&conn, key, value)
    }

    /// Number of `pendingTasbeeh` items in a widget preferences JSON that the import has already
    /// added to the counts, or 0 unless that is all of them. When it is, the live queue can be
    /// cleared, also when an earlier run did the adding.
    pub fn count_applied_pending_tasbeeh(&self, raw_json: &str) -> BayaanResult<usize> {
        let Ok(Value::Object(map)) = serde_json::from_str::<Value>(raw_json) else {
            return Ok(0);
        };
        let conn = lock_mutex(&self.conn, "user")?;
        for (key, source_tag) in [
            ("widgets.pendingTasbeeh", IOS_APP_GROUP_SOURCE),
            ("pendingTasbeeh", ANDROID_WIDGETS_SOURCE),
        ] {
            let Some(items) = map.get(key).map(parse_json_array_or_stringified_array) else {
                continue;
            };
            let applied =
                read_user_meta(&conn, &format!("{APPLIED_TASBEEH_META_PREFIX}{source_tag}"))?;
            let count = items.len();
            if count > 0
                && applied.is_some_and(|raw| {
                    serde_json::from_str::<Vec<Value>>(&raw)
                        .is_ok_and(|applied| unapplied_pending_tasbeeh(&applied, items).is_empty())
                })
            {
                return Ok(count);
            }
        }
        Ok(0)
    }

    /// Empties the staging copies of imported tafaseer, translations and verse timings, which the
    /// live databases hold once they have been synced and verified. The journal still says the
    /// stages ran, so a later run does not import them again.
    pub fn clear_migrated_offline_staging(&self) -> BayaanResult<()> {
        self.ensure_migration_tables()?;
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        let mut removed = 0usize;
        for table in [
            "migrated_tafaseer",
            "migrated_tafseer_metadata",
            "migrated_translations",
            "migrated_translation_metadata",
            "migrated_ayah_timestamps",
            "migrated_cached_surahs",
        ] {
            removed += tx
                .execute(&format!("DELETE FROM {table}"), [])
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        if removed > 0 {
            // Gives the space back. When it cannot (a full disk, say) the pages are reused.
            let _ = conn.execute_batch("VACUUM; PRAGMA wal_checkpoint(TRUNCATE);");
        }
        Ok(())
    }

    /// Turns the queue saved in the imported `player-store` into the paused session the native
    /// main player restores on launch (`BayaanAudioPlayer.PersistedMainPlayerSession` JSON), as
    /// `restoreSession.ts` did: every url is chosen afresh, uploads that were deleted are left
    /// out, and there is no session when the current track is one of them.
    ///
    /// `stream_url` gives the catalogue's url for a `(reciter_id, rewayat_id, surah)`.
    pub fn build_rn_main_player_session(
        &self,
        stream_url: impl Fn(&str, Option<&str>, u16) -> Option<String>,
        now_ms: i64,
    ) -> BayaanResult<Option<String>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let saved: Option<String> = conn
            .query_row(
                "SELECT value_json FROM user_preferences WHERE key = 'player-store'",
                [],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        let Some((state, _)) = saved.and_then(|raw| unwrap_zustand_state_with_version(&raw).ok())
        else {
            return Ok(None);
        };
        let queue = state.get("queue");
        let Some(saved_tracks) = queue
            .and_then(|q| q.get("tracks"))
            .and_then(Value::as_array)
        else {
            return Ok(None);
        };
        let text = |v: &Value, key: &str| {
            v.get(key)
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(str::to_owned)
        };
        let seconds = |v: Option<&Value>, key: &str| {
            v.and_then(|v| v.get(key))
                .and_then(Value::as_f64)
                .map_or(0, seconds_or_ms_to_ms)
        };
        // Links to the servers the audio has left: RN drops the whole queue.
        if saved_tracks.iter().any(|t| {
            text(t, "url").is_some_and(|u| u.contains("mp3quran.net") || u.contains("supabase.co"))
        }) {
            return Ok(None);
        }
        let saved_index = queue
            .and_then(|q| q.get("currentIndex"))
            .and_then(Value::as_u64)
            .unwrap_or(0);

        let mut tracks = Vec::new();
        let mut current = None;
        for (i, saved_track) in saved_tracks.iter().enumerate() {
            let Some(track) = session_track(&conn, saved_track, &text, &stream_url)? else {
                continue;
            };
            if u64::try_from(i).ok() == Some(saved_index) {
                current = Some((tracks.len(), saved_track));
            }
            tracks.push(track);
        }
        let Some((current_index, current_track)) = current else {
            return Ok(None);
        };

        let playback = state.get("playback");
        let mut position_ms = seconds(playback, "position");
        let mut duration_ms = seconds(playback, "duration");
        if position_ms == 0 && text(current_track, "userRecitationId").is_none() {
            // Some RN builds saved 0:00 after a restore while the recent card kept the real place.
            let recent: Option<(i64, i64)> = conn
                .query_row(
                    "SELECT position_ms, duration_ms
                       FROM (SELECT * FROM listening_history ORDER BY updated_at_ms DESC LIMIT 1)
                      WHERE is_user_upload = 0 AND reciter_id = ?1 AND rewayat_id = ?2
                        AND CAST(surah_number AS TEXT) = ?3",
                    params![
                        text(current_track, "reciterId").unwrap_or_default(),
                        text(current_track, "rewayatId").unwrap_or_default(),
                        text(current_track, "surahId").unwrap_or_default(),
                    ],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if let Some((position, duration)) = recent.filter(|&(p, d)| p > 0 && p < d) {
                position_ms = position;
                duration_ms = duration;
            }
        }
        let rate = playback
            .and_then(|p| p.get("rate"))
            .and_then(Value::as_f64)
            .filter(|r| r.is_finite() && *r > 0.0)
            .unwrap_or(1.0);
        Ok(Some(
            serde_json::json!({
                "tracks": tracks,
                "currentIndex": current_index,
                "positionMs": position_ms,
                "durationMs": duration_ms,
                "playbackRate": rate,
                "repeatModeRaw": legacy_repeat_mode(&state.to_string()).unwrap_or("off"),
                "updatedAtMs": now_ms,
            })
            .to_string(),
        ))
    }

    /// Reconciles `tasbih_daily_counts` rows imported without catalog repeat targets
    /// (`target_count == 1`) against authoritative catalog `repeat_count` values (`dhikr_id -> target`),
    /// stripping optional `"morning:"` / `"evening:"` / `"morning-adhkar:"` / `"evening-adhkar:"`
    /// scope prefixes when looking up the dhikr target.
    pub fn reconcile_tasbih_targets_from_catalog(
        &self,
        targets: &BTreeMap<String, u32>,
    ) -> BayaanResult<usize> {
        if targets.is_empty() {
            return Ok(0);
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut rows_to_update: Vec<(String, String, i64, u32)> = Vec::new();
        {
            let mut stmt = tx
                .prepare(
                    "SELECT dhikr_key, date_ymd, count
                       FROM tasbih_daily_counts
                      WHERE target_count <= 1",
                )
                .map_err(map_sqlite_err)?;
            let mapped = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for item in mapped {
                let (dhikr_key, date_ymd, count_i) = item.map_err(map_sqlite_err)?;
                let base_id = dhikr_key
                    .rsplit_once(':')
                    .map(|(_, id)| id)
                    .unwrap_or(dhikr_key.as_str());
                let resolved_target = targets
                    .get(&dhikr_key)
                    .or_else(|| targets.get(base_id))
                    .copied();
                if let Some(target) = resolved_target {
                    rows_to_update.push((dhikr_key, date_ymd, count_i, target.max(1)));
                }
            }
        }

        let mut updated = 0usize;
        for (dhikr_key, date_ymd, count_i, target) in rows_to_update {
            let completed = if count_i >= i64::from(target) {
                1i64
            } else {
                0i64
            };
            updated += tx
                .execute(
                    "UPDATE tasbih_daily_counts
                        SET target_count = ?1, completed = ?2
                      WHERE dhikr_key = ?3 AND date_ymd = ?4",
                    params![i64::from(target), completed, &dhikr_key, &date_ymd],
                )
                .map_err(map_sqlite_err)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(updated)
    }

    /// Verifies that every legacy source database, AsyncStorage/MMKV category, reciter
    /// merge invariant, rewayah canonicalization invariant, migration journal stage, and
    /// on-disk media directory matches the migrated [`UserDb`] state.
    ///
    /// A category passes when its rows are there now, or were there when its stage committed:
    /// rows missing since then were removed by the user, not lost by the import.
    pub fn verify_rn_v2_migration(
        &self,
        bundle: &RnV2MigrationBundle,
    ) -> BayaanResult<MigrationVerificationReport> {
        self.ensure_migration_tables()?;

        let journal = self.list_migration_journal()?;
        let mut bundle = without_damaged_user_databases(bundle, &mut BTreeMap::new())?;
        // Nothing is expected from the content the import had no room for.
        for entry in &journal {
            if entry.checksum != disk_full_checksum(&entry.stage) {
                continue;
            }
            if entry.stage == MigrationStage::TimestampsCache.as_str() {
                bundle.timestamps_v5_db = None;
            } else if entry.stage == MigrationStage::OfflineEditions.as_str() {
                bundle.tafaseer_db = None;
                bundle.translations_db = None;
            }
        }
        let bundle = &bundle;
        let merged_kv = collect_legacy_kv_map(bundle, &mut BTreeMap::new())?;
        let expected = compute_source_expected_counts(bundle, &merged_kv)?;
        let migration_completed = self.is_full_v2_migration_completed()?;

        let conn = lock_mutex(&self.conn, "user")?;
        let imported = read_imported_counts(&conn, &journal)?;

        let mut categories = Vec::new();
        let mut mismatches = Vec::new();

        for (name, source_count) in expected.by_category() {
            let table = IMPORTED_CATEGORIES
                .iter()
                .find(|(category, _, _)| *category == name)
                .map_or(name, |(_, table, _)| table);
            let mut migrated_count = count_table_rows(&conn, table)?;
            let imported_count = imported.get(name).copied().unwrap_or(0);
            // The staging copies are removed once the live databases are verified.
            if table.starts_with("migrated_") && migrated_count < imported_count {
                migrated_count = imported_count.min(source_count.max(migrated_count));
            }
            let passed = migrated_count >= source_count || imported_count >= source_count;
            if !passed {
                mismatches.push(format!(
                    "category '{name}' count mismatch: source={source_count}, migrated={migrated_count}"
                ));
            }
            categories.push(CategoryVerification {
                category: name.to_owned(),
                source_count,
                migrated_count,
                passed,
                note: (passed && migrated_count < source_count)
                    .then(|| "rows removed after the import".to_owned()),
            });
        }

        // Post-condition 1: ZERO legacy merged reciter from_ids remain in UserDb tables
        for rule in RECITER_MERGES {
            for (table, col) in [
                ("favorite_reciters", "reciter_id"),
                ("favorite_surahs", "reciter_id"),
                ("playlist_items", "reciter_id"),
                ("user_uploads", "reciter_id"),
                ("downloaded_surahs", "reciter_id"),
                ("listening_history", "reciter_id"),
            ] {
                let sql = format!("SELECT COUNT(*) FROM {table} WHERE {col} = ?1");
                let stale: i64 = conn
                    .query_row(&sql, [rule.from_id], |row| row.get(0))
                    .map_err(map_sqlite_err)?;
                if stale > 0 {
                    mismatches.push(format!(
                        "unmerged reciter '{}' still present in {table}.{col} ({stale} rows)",
                        rule.from_id
                    ));
                }
            }
        }

        // Post-condition 2: ZERO pre-canonical rewayah slugs remain in annotation/progress tables
        let pre_canonical = ["shouba", "bazzi", "qumbul", "qaloon", "doori", "soosi"];
        for (table, col) in [
            ("bookmarks", "rewayah_id"),
            ("verse_notes", "rewayah_id"),
            ("verse_highlights", "rewayah_id"),
            ("reading_progress", "rewayah"),
        ] {
            for old_slug in pre_canonical {
                let sql = format!("SELECT COUNT(*) FROM {table} WHERE LOWER({col}) = ?1");
                let stale: i64 = conn
                    .query_row(&sql, [old_slug], |row| row.get(0))
                    .map_err(map_sqlite_err)?;
                if stale > 0 {
                    mismatches.push(format!(
                        "unmigrated rewayah slug '{old_slug}' still present in {table}.{col} ({stale} rows)"
                    ));
                }
            }
        }

        // Collect tracked upload filenames for media continuity check
        let tracked_uploads = {
            let mut stmt = conn
                .prepare("SELECT local_path FROM user_uploads ORDER BY id ASC")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut paths = Vec::new();
            for row in rows {
                paths.push(row.map_err(map_sqlite_err)?);
            }
            paths
        };

        drop(conn);

        let media_continuity = match bundle.documents_dir.as_deref() {
            Some(dir) if dir.is_dir() => {
                inspect_media_continuity(dir, bundle.models_dir.as_deref(), &tracked_uploads)
            }
            _ => MediaContinuityReport::default(),
        };

        let journal_stages_total = MigrationStage::ALL.len();
        let journal_stages_completed = journal.iter().filter(|e| e.status == "completed").count();

        if !migration_completed {
            mismatches.push("migration_v2_full_completed flag is not set".to_owned());
        }
        if journal_stages_completed < journal_stages_total {
            mismatches.push(format!(
                "migration_journal incomplete: {journal_stages_completed}/{journal_stages_total} stages completed"
            ));
        }

        // Deterministic verification checksum over category counts & journal entries
        let mut checksum_buf = String::new();
        for cat in &categories {
            checksum_buf.push_str(&format!(
                "{}:{}:{}:{};",
                cat.category, cat.source_count, cat.migrated_count, cat.passed
            ));
        }
        for entry in &journal {
            checksum_buf.push_str(&format!(
                "j:{}:{}:{};",
                entry.stage, entry.status, entry.checksum
            ));
        }
        let verification_checksum = sha256_hex(checksum_buf.as_bytes());
        let passed = mismatches.is_empty();

        Ok(MigrationVerificationReport {
            passed,
            migration_completed,
            journal_stages_completed,
            journal_stages_total,
            categories,
            media_continuity,
            verification_checksum,
            mismatches,
        })
    }

    // ── Content that can be downloaded again, on a full disk ────────────────

    /// Runs a stage whose content the apps can download again. When the disk has no room for it,
    /// the stage is rolled back and journaled as skipped, so that the import still finishes. A
    /// later run of an unfinished import tries it again.
    fn run_downloadable_stage(
        &self,
        stage: MigrationStage,
        sources: &[(&str, Option<&Path>)],
        updated_at: i64,
        report: &mut RnV2FullMigrationReport,
        run: impl FnOnce(&mut RnV2FullMigrationReport) -> BayaanResult<()>,
    ) -> BayaanResult<()> {
        let before = report.clone();
        let result = run(report);
        let mut conn = lock_mutex(&self.conn, "user")?;
        // Gives the room the stage took in the write-ahead log back to what is written next.
        let _ = conn.execute_batch("PRAGMA wal_checkpoint(TRUNCATE);");
        let reason = match result {
            Err(e) if is_disk_full(&e) => e.to_string(),
            other => return other,
        };
        *report = before;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        record_skipped_sources(
            &tx,
            sources
                .iter()
                .filter(|(_, path)| path.is_some_and(Path::is_file))
                .map(|(source, _)| (*source, reason.as_str())),
        )?;
        let stage_name = stage.as_str();
        record_journal_completed(
            &tx,
            stage_name,
            &disk_full_checksum(stage_name),
            0,
            updated_at,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Gives up the imported tafseer (`source` `tafaseer.db`) or translation (`translations.db`)
    /// edition for which the live database has no room: it then counts as not downloaded.
    pub fn skip_migrated_edition(
        &self,
        source: &str,
        identifier: &str,
        reason: &str,
    ) -> BayaanResult<()> {
        let (verses, metadata, pack) = match source {
            "tafaseer.db" => ("migrated_tafaseer", "migrated_tafseer_metadata", "tafseer"),
            "translations.db" => (
                "migrated_translations",
                "migrated_translation_metadata",
                "translation",
            ),
            _ => {
                return Err(BayaanError::InvalidArgument {
                    message: format!("'{source}' holds no editions"),
                });
            }
        };
        self.drop_migrated_content(
            &[
                (
                    format!("DELETE FROM {verses} WHERE identifier = ?1"),
                    Some(identifier.to_owned()),
                ),
                (
                    format!("DELETE FROM {metadata} WHERE identifier = ?1"),
                    Some(identifier.to_owned()),
                ),
                (
                    "DELETE FROM offline_downloads WHERE pack_id = ?1".to_owned(),
                    Some(format!("{pack}:{identifier}")),
                ),
            ],
            source,
            &format!("{identifier}: {reason}"),
        )
    }

    /// Gives up the imported verse timings for which the live cache has no room.
    pub fn skip_migrated_timestamps(&self, reason: &str) -> BayaanResult<()> {
        self.drop_migrated_content(
            &[
                ("DELETE FROM migrated_ayah_timestamps".to_owned(), None),
                ("DELETE FROM migrated_cached_surahs".to_owned(), None),
            ],
            "timestamps_v5.db",
            reason,
        )
    }

    fn drop_migrated_content(
        &self,
        deletes: &[(String, Option<String>)],
        source: &str,
        reason: &str,
    ) -> BayaanResult<()> {
        self.ensure_migration_tables()?;
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        for (sql, param) in deletes {
            tx.execute(sql, rusqlite::params_from_iter(param))
                .map_err(map_sqlite_err)?;
        }
        record_skipped_sources(&tx, [(source, reason)])?;
        tx.commit().map_err(map_sqlite_err)?;
        // Makes room for what still has to be written. It can fail on a full disk.
        let _ = conn.execute_batch("VACUUM; PRAGMA wal_checkpoint(TRUNCATE);");
        Ok(())
    }

    // ── Additive Schema Initialization for Journal & Preserved Cache Tables ─

    fn ensure_migration_tables(&self) -> BayaanResult<()> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;
        tx.execute_batch(
            "CREATE TABLE IF NOT EXISTS migration_journal (
                stage TEXT PRIMARY KEY,
                status TEXT NOT NULL,
                schema_version INTEGER NOT NULL,
                checksum TEXT NOT NULL,
                rows_imported INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS migrated_cached_surahs (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                source TEXT NOT NULL,
                fetched_at_ms INTEGER NOT NULL,
                data_version INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (rewayat_id, surah_number)
             );

             CREATE TABLE IF NOT EXISTS migrated_ayah_timestamps (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                timestamp_from_ms INTEGER NOT NULL,
                timestamp_to_ms INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL,
                PRIMARY KEY (rewayat_id, surah_number, ayah_number)
             );

             CREATE TABLE IF NOT EXISTS migrated_tafseer_metadata (
                identifier TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                english_name TEXT NOT NULL,
                language TEXT NOT NULL,
                direction TEXT NOT NULL DEFAULT 'rtl',
                downloaded_at_ms INTEGER NOT NULL,
                verse_count INTEGER NOT NULL DEFAULT 0
             );

             CREATE TABLE IF NOT EXISTS migrated_tafaseer (
                identifier TEXT NOT NULL,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                text TEXT NOT NULL,
                group_verse_key TEXT NOT NULL,
                from_ayah INTEGER NOT NULL,
                to_ayah INTEGER NOT NULL,
                PRIMARY KEY (identifier, verse_key)
             );
             CREATE INDEX IF NOT EXISTS idx_migrated_tafaseer_surah
                ON migrated_tafaseer(identifier, surah_number, ayah_number);

             CREATE TABLE IF NOT EXISTS migrated_translation_metadata (
                identifier TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                english_name TEXT NOT NULL,
                language TEXT NOT NULL,
                direction TEXT NOT NULL DEFAULT 'ltr',
                downloaded_at_ms INTEGER NOT NULL,
                verse_count INTEGER NOT NULL DEFAULT 0
             );

             CREATE TABLE IF NOT EXISTS migrated_translations (
                identifier TEXT NOT NULL,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                text TEXT NOT NULL,
                PRIMARY KEY (identifier, verse_key)
             );
             CREATE INDEX IF NOT EXISTS idx_migrated_translations_surah
                ON migrated_translations(identifier, surah_number, ayah_number);",
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 1: verse-annotations.db (bookmarks, notes, highlights, orphan notes_new) ──

    fn run_stage_verse_annotations(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::VerseAnnotations.as_str();
        let checksum = match bundle.verse_annotations_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut bookmarks = Vec::new();
        let mut notes = Vec::new();
        let mut highlights = Vec::new();
        let mut skipped = 0usize;

        if let Some(ref path) = bundle.verse_annotations_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            bookmarks = read_legacy_annotations_bookmarks(&legacy, &mut skipped)?;
            notes = read_legacy_annotations_notes(&legacy, &mut skipped)?;
            highlights = read_legacy_annotations_highlights(&legacy, &mut skipped)?;
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for bm in &bookmarks {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO bookmarks (
                        id, verse_key, surah_number, ayah_number,
                        page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, NULL, NULL, ?5, ?6, ?6)",
                    params![
                        &bm.id,
                        &bm.verse_key,
                        i64::from(bm.surah_number),
                        i64::from(bm.ayah_number),
                        &bm.rewayah_id,
                        bm.created_at_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.bookmarks_imported += changed;
            imported_rows += changed;
        }

        for note in &notes {
            let tags_json = serde_json::to_string(&note.tags).unwrap_or_else(|_| "[]".to_owned());
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_notes (
                        id, verse_key, surah_number, ayah_number, body, tags_json,
                        verse_keys, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    params![
                        &note.id,
                        &note.verse_key,
                        i64::from(note.surah_number),
                        i64::from(note.ayah_number),
                        &note.content,
                        tags_json,
                        note.verse_keys_csv.as_deref(),
                        &note.rewayah_id,
                        note.created_at_ms,
                        note.updated_at_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.notes_imported += changed;
            imported_rows += changed;
        }

        for hl in &highlights {
            let exists_for_anchor: bool = tx
                .query_row(
                    "SELECT EXISTS(
                        SELECT 1 FROM verse_highlights
                         WHERE id = ?1 OR (verse_key = ?2 AND word_from IS NULL AND word_to IS NULL)
                         LIMIT 1
                     )",
                    params![&hl.id, &hl.verse_key],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if exists_for_anchor {
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_highlights (
                        id, verse_key, surah_number, ayah_number, page_number,
                        word_from, word_to, color_hex, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, NULL, NULL, ?5, ?6, ?7, ?7)",
                    params![
                        &hl.id,
                        &hl.verse_key,
                        i64::from(hl.surah_number),
                        i64::from(hl.ayah_number),
                        &hl.color_hex,
                        &hl.rewayah_id,
                        hl.created_at_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.highlights_imported += changed;
            imported_rows += changed;
        }

        report.skipped_invalid += skipped;
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 2: playlists.db (+ RECITER_MERGES) ────────────────────────────

    fn run_stage_playlists(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::Playlists.as_str();
        let checksum = match bundle.playlists_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut playlists = Vec::new();
        let mut items = Vec::new();

        if let Some(ref path) = bundle.playlists_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            if table_exists(&legacy, "user_playlists")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT id, name, description, color, created_at, updated_at
                           FROM user_playlists",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, Option<String>>(2)?,
                            row.get::<_, String>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    playlists.push(row.map_err(map_sqlite_err)?);
                }
            }

            if table_exists(&legacy, "playlist_items")? {
                let has_upload_col =
                    column_exists(&legacy, "playlist_items", "user_recitation_id")?;
                let sql = if has_upload_col {
                    "SELECT id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at, user_recitation_id
                       FROM playlist_items"
                } else {
                    "SELECT id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at, NULL
                       FROM playlist_items"
                };
                let mut stmt = legacy.prepare(sql).map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, String>(2)?,
                            row.get::<_, String>(3)?,
                            row.get::<_, Option<String>>(4)?,
                            row.get::<_, i64>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, Option<String>>(7)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    items.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (id, name, desc, color, created_at, updated_at) in &playlists {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlists (id, name, description, color, created_at_ms, updated_at_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        id,
                        name,
                        desc.as_deref(),
                        color,
                        normalize_timestamp_ms(*created_at),
                        normalize_timestamp_ms(*updated_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.playlists_imported += changed;
            imported_rows += changed;
        }

        for (id, pid, surah_str, reciter_id_raw, rewayat_id, order_i, added_at, upload_id) in &items
        {
            let surah_num = match surah_str.trim().parse::<u16>() {
                Ok(n) if n == 0 && upload_id.is_some() => 0,
                Ok(n) if VerseKey::max_ayah_for_surah(n).is_ok() => n,
                _ => {
                    report.skipped_invalid += 1;
                    continue;
                }
            };
            let parent_exists: bool = tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM playlists WHERE id = ?1 LIMIT 1)",
                    [pid],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if !parent_exists {
                report.skipped_invalid += 1;
                continue;
            }
            let canonical_reciter = canonical_reciter_id(reciter_id_raw);
            if canonical_reciter != reciter_id_raw {
                report.reciter_merges_applied += 1;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlist_items (
                        id, playlist_id, surah_number, reciter_id, rewayat_id,
                        order_index, added_at_ms, user_recitation_id
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                    params![
                        id,
                        pid,
                        i64::from(surah_num),
                        canonical_reciter,
                        rewayat_id.as_deref(),
                        (*order_i).max(0),
                        normalize_timestamp_ms(*added_at),
                        upload_id.as_deref(),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.playlist_items_imported += changed;
            imported_rows += changed;
        }

        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 3: adhkar.db (dhikr_favorites + dhikr_counts ONLY) ────────────

    fn run_stage_adhkar(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::Adhkar.as_str();
        let checksum = match bundle.adhkar_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut favs = Vec::new();
        let mut counts = Vec::new();

        if let Some(ref path) = bundle.adhkar_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            if table_exists(&legacy, "dhikr_favorites")? {
                let mut stmt = legacy
                    .prepare("SELECT dhikr_id, created_at FROM dhikr_favorites")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((row.get::<_, String>(0)?, row.get::<_, Option<i64>>(1)?))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    favs.push(row.map_err(map_sqlite_err)?);
                }
            }
            if table_exists(&legacy, "dhikr_counts")? {
                let mut stmt = legacy
                    .prepare("SELECT dhikr_id, count, last_updated FROM dhikr_counts")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, Option<i64>>(2)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    counts.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (dhikr_id, created_opt) in &favs {
            if dhikr_id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let ts_ms = normalize_timestamp_ms(created_opt.unwrap_or(0));
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO favorite_adhkar (dhikr_id, created_at_ms) VALUES (?1, ?2)",
                    params![dhikr_id, ts_ms],
                )
                .map_err(map_sqlite_err)?;
            report.favorite_adhkar_imported += changed;
            imported_rows += changed;
        }

        for (dhikr_key, count_i, updated_opt) in &counts {
            if dhikr_key.trim().is_empty() || *count_i < 0 {
                report.skipped_invalid += 1;
                continue;
            }
            let ts_ms = normalize_timestamp_ms(updated_opt.unwrap_or(0));
            let date_ymd = epoch_ms_to_local_ymd(&tx, ts_ms)?;
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO tasbih_daily_counts (
                        dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                     ) VALUES (?1, ?2, ?3, 1, 0, ?4)",
                    params![dhikr_key, &date_ymd, *count_i, ts_ms],
                )
                .map_err(map_sqlite_err)?;
            report.tasbih_counts_imported += changed;
            imported_rows += changed;
        }

        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 4: uploads.db (optional style/recording_type + RECITER_MERGES) ─

    fn run_stage_uploads(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::Uploads.as_str();
        let checksum = match bundle.uploads_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut reciters = Vec::new();
        let mut uploads = Vec::new();

        if let Some(ref path) = bundle.uploads_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;
            if table_exists(&legacy, "custom_reciters")? {
                let mut stmt = legacy
                    .prepare("SELECT id, name, image_uri, created_at FROM custom_reciters")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, Option<String>>(2)?,
                            row.get::<_, i64>(3)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    reciters.push(row.map_err(map_sqlite_err)?);
                }
            }

            if table_exists(&legacy, "uploaded_recitations")? {
                let has_style = column_exists(&legacy, "uploaded_recitations", "style")?;
                let has_rec_type =
                    column_exists(&legacy, "uploaded_recitations", "recording_type")?;
                let style_col = if has_style { "style" } else { "NULL" };
                let rec_col = if has_rec_type {
                    "recording_type"
                } else {
                    "NULL"
                };
                let sql = format!(
                    "SELECT id, file_path, original_filename, duration, date_added,
                            type, surah_number, start_verse, end_verse, title,
                            category, reciter_id, custom_reciter_id, is_personal, rewayah,
                            {style_col}, {rec_col}
                       FROM uploaded_recitations"
                );
                let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, String>(2)?,
                            row.get::<_, Option<f64>>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, Option<String>>(5)?,
                            row.get::<_, Option<i64>>(6)?,
                            row.get::<_, Option<i64>>(7)?,
                            row.get::<_, Option<i64>>(8)?,
                            row.get::<_, Option<String>>(9)?,
                            row.get::<_, Option<String>>(10)?,
                            row.get::<_, Option<String>>(11)?,
                            row.get::<_, Option<String>>(12)?,
                            row.get::<_, Option<i64>>(13)?,
                            row.get::<_, Option<String>>(14)?,
                            row.get::<_, Option<String>>(15)?,
                            row.get::<_, Option<String>>(16)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    uploads.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (id, name, image_uri, created_at) in &reciters {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO custom_reciters (id, name, image_uri, created_at_ms)
                     VALUES (?1, ?2, ?3, ?4)",
                    params![
                        id,
                        name,
                        image_uri.as_deref(),
                        normalize_timestamp_ms(*created_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.custom_reciters_imported += changed;
            imported_rows += changed;
        }

        for (
            id,
            file_path,
            original_filename,
            dur_opt,
            date_added,
            upload_type,
            surah_opt,
            start_opt,
            end_opt,
            title,
            category,
            reciter_id_opt,
            custom_reciter_id_opt,
            personal_opt,
            rewayah_opt,
            style,
            recording_type,
        ) in &uploads
        {
            if id.trim().is_empty() || file_path.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let dur_ms_opt = dur_opt.map(seconds_or_ms_to_ms);
            let ts_ms = normalize_timestamp_ms(*date_added);
            let canonical_reciter = reciter_id_opt.as_deref().map(|raw| {
                let mapped = canonical_reciter_id(raw);
                if mapped != raw {
                    report.reciter_merges_applied += 1;
                }
                mapped
            });
            let valid_custom_reciter = match custom_reciter_id_opt.as_deref() {
                Some(cid) if !cid.trim().is_empty() => {
                    let exists: bool = tx
                        .query_row(
                            "SELECT EXISTS(SELECT 1 FROM custom_reciters WHERE id = ?1 LIMIT 1)",
                            [cid],
                            |row| row.get::<_, i64>(0),
                        )
                        .map_err(map_sqlite_err)?
                        != 0;
                    if exists { Some(cid) } else { None }
                }
                _ => None,
            };
            // RN stores the display name picked in the Organize sheet ("Warsh A'n Nafi'"), and so
            // do the native upload screens. Only the old slugs have a new form.
            let canonical_rewayah = rewayah_opt
                .as_deref()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .map(|raw| {
                    REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8
                        .iter()
                        .find(|(legacy, _)| raw.eq_ignore_ascii_case(legacy))
                        .map_or(raw, |(_, canonical)| canonical)
                });

            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO user_uploads (
                        id, local_path, original_filename, title, reciter_id, custom_reciter_id,
                        surah_number, start_verse, end_verse, duration_ms, upload_type, category,
                        rewayah, style, recording_type, is_personal, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18)",
                    params![
                        id,
                        extract_basename(file_path),
                        original_filename,
                        title.as_deref(),
                        canonical_reciter,
                        valid_custom_reciter,
                        *surah_opt,
                        *start_opt,
                        *end_opt,
                        dur_ms_opt,
                        upload_type.as_deref(),
                        category.as_deref(),
                        canonical_rewayah,
                        style.as_deref(),
                        recording_type.as_deref(),
                        if personal_opt.unwrap_or(0) != 0 { 1i64 } else { 0i64 },
                        ts_ms,
                        ts_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.user_uploads_imported += changed;
            imported_rows += changed;
        }

        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 5: recitation-log.db (v1–v4 schema variants) ──────────────────

    fn run_stage_recitation_log(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::RecitationLog.as_str();
        let checksum = match bundle.recitation_log_db.as_deref() {
            Some(p) if p.is_file() => file_input_checksum(stage_name, p)?,
            _ => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut takes = Vec::new();
        let mut take_ayat = Vec::new();
        let mut word_results = Vec::new();
        let mut dismissed_flags = Vec::new();

        if let Some(ref path) = bundle.recitation_log_db
            && path.is_file()
        {
            let legacy = open_legacy_read_only(path)?;

            // v1+: takes
            if table_exists(&legacy, "takes")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT id, purpose, started_at, ended_at, hidden, stop_reason,
                                ayat_count, flag_count, peek_count, stall_count, payload
                           FROM takes",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, String>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, String>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                            row.get::<_, i64>(8)?,
                            row.get::<_, i64>(9)?,
                            row.get::<_, String>(10)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    takes.push(row.map_err(map_sqlite_err)?);
                }
            }

            // v1+: take_ayat
            if table_exists(&legacy, "take_ayat")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT take_id, ordinal, surah, ayah, recited, hidden,
                                flags, peeks, stalls, recited_at
                           FROM take_ayat",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, i64>(4)?,
                            row.get::<_, i64>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                            row.get::<_, i64>(8)?,
                            row.get::<_, i64>(9)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    take_ayat.push(row.map_err(map_sqlite_err)?);
                }
            }

            // v2+: dismissed_flags
            if table_exists(&legacy, "dismissed_flags")? {
                let mut stmt = legacy
                    .prepare(
                        "SELECT key, kind, surah, ayah, word, dismissed_at
                           FROM dismissed_flags",
                    )
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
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
                for row in rows {
                    dismissed_flags.push(row.map_err(map_sqlite_err)?);
                }
            }

            // v3 (no `added` column) & v4 (with `added` column): word_results
            if table_exists(&legacy, "word_results")? {
                let has_added = column_exists(&legacy, "word_results", "added")?;
                let sql = if has_added {
                    "SELECT take_id, surah, ayah, word, result, kind, hidden, at, added
                       FROM word_results"
                } else {
                    "SELECT take_id, surah, ayah, word, result, kind, hidden, at, 0
                       FROM word_results"
                };
                let mut stmt = legacy.prepare(sql).map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, i64>(2)?,
                            row.get::<_, i64>(3)?,
                            row.get::<_, String>(4)?,
                            row.get::<_, Option<String>>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                            row.get::<_, i64>(8)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for row in rows {
                    word_results.push(row.map_err(map_sqlite_err)?);
                }
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (
            id,
            purpose,
            started_at,
            ended_at,
            hidden,
            stop_reason,
            ayat_count,
            flag_count,
            peek_count,
            stall_count,
            payload,
        ) in &takes
        {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_takes (
                        id, purpose, started_at_ms, ended_at_ms, hidden, stop_reason,
                        ayat_count, flag_count, peek_count, stall_count, payload
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)",
                    params![
                        id,
                        purpose,
                        normalize_timestamp_ms(*started_at),
                        normalize_timestamp_ms(*ended_at),
                        if *hidden != 0 { 1i64 } else { 0i64 },
                        stop_reason,
                        (*ayat_count).max(0),
                        (*flag_count).max(0),
                        (*peek_count).max(0),
                        (*stall_count).max(0),
                        payload,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_takes_imported += changed;
            imported_rows += changed;
        }

        for (take_id, ordinal, surah, ayah, recited, hidden, flags, peeks, stalls, recited_at) in
            &take_ayat
        {
            let parent_exists: bool = tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM recitation_takes WHERE id = ?1 LIMIT 1)",
                    [take_id],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if !parent_exists {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_take_ayat (
                        take_id, ordinal, surah, ayah, recited, hidden,
                        flags, peeks, stalls, recited_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    params![
                        take_id,
                        (*ordinal).max(0),
                        *surah,
                        *ayah,
                        if *recited != 0 { 1i64 } else { 0i64 },
                        if *hidden != 0 { 1i64 } else { 0i64 },
                        (*flags).max(0),
                        (*peeks).max(0),
                        (*stalls).max(0),
                        normalize_timestamp_ms(*recited_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_take_ayat_imported += changed;
            imported_rows += changed;
        }

        for (take_id, surah, ayah, word, result, kind, hidden, at, added) in &word_results {
            let parent_exists: bool = tx
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM recitation_takes WHERE id = ?1 LIMIT 1)",
                    [take_id],
                    |row| row.get::<_, i64>(0),
                )
                .map_err(map_sqlite_err)?
                != 0;
            if !parent_exists {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_word_results (
                        take_id, surah, ayah, word, result, kind, hidden, at_ms, added
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                    params![
                        take_id,
                        *surah,
                        *ayah,
                        *word,
                        result,
                        kind.as_deref(),
                        if *hidden != 0 { 1i64 } else { 0i64 },
                        normalize_timestamp_ms(*at),
                        if *added != 0 { 1i64 } else { 0i64 },
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_word_results_imported += changed;
            imported_rows += changed;
        }

        for (key, kind, surah, ayah, word, dismissed_at) in &dismissed_flags {
            if key.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO recitation_dismissed_flags (
                        key, kind, surah, ayah, word, dismissed_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        key,
                        kind,
                        *surah,
                        *ayah,
                        *word,
                        normalize_timestamp_ms(*dismissed_at),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.recitation_dismissed_flags_imported += changed;
            imported_rows += changed;
        }

        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 8: timestamps_v5.db (strictly ignores v3/v4 + cached_surahs join guard) ──

    fn run_stage_timestamps_v5(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::TimestampsCache.as_str();
        let valid_v5_path = bundle
            .timestamps_v5_db
            .as_deref()
            .filter(|p| p.is_file() && is_allowed_timestamps_v5_path(p));

        let mut checksum = match valid_v5_path {
            Some(p) => cache_input_checksum(stage_name, p)?,
            None => sha256_hex(format!("{stage_name}:absent").as_bytes()),
        };

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        // Verse timings are downloaded again when missing: a file that cannot be read is skipped.
        let (
            LegacyTimestamps {
                cached_surahs,
                ayahs: ayah_rows,
            },
            unreadable,
        ) = read_cache_source(valid_v5_path, read_legacy_timestamps)?;
        if unreadable.is_some() {
            checksum = sha256_hex(format!("{checksum}:unreadable").as_bytes());
            if self.stage_already_committed(stage_name, &checksum)? {
                return Ok(());
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (rewayat_id, surah_num, source, fetched_at, data_version) in &cached_surahs {
            if rewayat_id.trim().is_empty() || !(1..=114).contains(surah_num) {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_cached_surahs (
                        rewayat_id, surah_number, source, fetched_at_ms, data_version
                     ) VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![
                        rewayat_id,
                        *surah_num,
                        source,
                        normalize_timestamp_ms(*fetched_at),
                        (*data_version).max(0),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.timestamps_cached_surahs_imported += changed;
            imported_rows += changed;
        }

        for (rewayat_id, surah_num, ayah_num, from_ms, to_ms, dur_ms) in &ayah_rows {
            if rewayat_id.trim().is_empty() || !(1..=114).contains(surah_num) || *ayah_num < 0 {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_ayah_timestamps (
                        rewayat_id, surah_number, ayah_number,
                        timestamp_from_ms, timestamp_to_ms, duration_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        rewayat_id,
                        *surah_num,
                        *ayah_num,
                        (*from_ms).max(0),
                        (*to_ms).max((*from_ms).max(0)),
                        (*dur_ms).max(0),
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.timestamps_ayahs_imported += changed;
            imported_rows += changed;
        }

        record_skipped_sources(&tx, unreadable.as_deref().map(|e| ("timestamps_v5.db", e)))?;
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 9: tafaseer.db & translations.db (offline editions) ───────────

    fn run_stage_offline_editions(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::OfflineEditions.as_str();
        let tafaseer_db = bundle.tafaseer_db.as_deref().filter(|p| p.is_file());
        let translations_db = bundle.translations_db.as_deref().filter(|p| p.is_file());
        let mut taf_sig = match tafaseer_db {
            Some(p) => cache_input_checksum("tafaseer", p)?,
            None => "none".to_owned(),
        };
        let mut tr_sig = match translations_db {
            Some(p) => cache_input_checksum("translations", p)?,
            None => "none".to_owned(),
        };
        let mut checksum = sha256_hex(format!("{stage_name}:{taf_sig}:{tr_sig}").as_bytes());

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        // Editions can be downloaded again: a file that cannot be read is skipped, and does not
        // keep the other file's editions from being imported.
        let (
            LegacyTafaseer {
                editions: taf_meta,
                verses: taf_verses,
            },
            taf_unreadable,
        ) = read_cache_source(tafaseer_db, read_legacy_tafaseer)?;
        let (
            LegacyTranslations {
                editions: tr_meta,
                verses: tr_verses,
            },
            tr_unreadable,
        ) = read_cache_source(translations_db, read_legacy_translations)?;
        if taf_unreadable.is_some() {
            taf_sig.push_str(":unreadable");
        }
        if tr_unreadable.is_some() {
            tr_sig.push_str(":unreadable");
        }
        if taf_unreadable.is_some() || tr_unreadable.is_some() {
            checksum = sha256_hex(format!("{stage_name}:{taf_sig}:{tr_sig}").as_bytes());
            if self.stage_already_committed(stage_name, &checksum)? {
                return Ok(());
            }
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let mut imported_rows = 0usize;

        for (id, name, en_name, lang, dir_opt, dl_at, vc) in &taf_meta {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let dir = dir_opt.as_deref().unwrap_or("rtl");
            let ts_ms = normalize_timestamp_ms(*dl_at);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_tafseer_metadata (
                        identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                    params![id, name, en_name, lang, dir, ts_ms, (*vc).max(0)],
                )
                .map_err(map_sqlite_err)?;
            report.tafaseer_editions_imported += changed;
            imported_rows += changed;

            let pack_id = format!("tafseer:{id}");
            let meta_json = serde_json::json!({
                "identifier": id,
                "name": name,
                "english_name": en_name,
                "language": lang,
                "direction": dir,
                "verse_count": (*vc).max(0),
            })
            .to_string();
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO offline_downloads (
                        pack_id, kind, status, bytes_downloaded, total_bytes,
                        local_path, sha256, metadata_json, error_message,
                        created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, 0, 0, 'tafaseer.db', NULL, ?4, NULL, ?5, ?5)",
                    params![
                        &pack_id,
                        DownloadPackKind::Tafseer.as_str(),
                        DownloadStatus::Completed.as_str(),
                        &meta_json,
                        ts_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
        }

        for (id, vk, surah, ayah, text, group_opt, from_opt, to_opt) in &taf_verses {
            if id.trim().is_empty() || vk.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let group_vk = group_opt
                .as_deref()
                .filter(|s| !s.trim().is_empty())
                .unwrap_or(vk.as_str());
            let from_a = from_opt.unwrap_or(*ayah);
            let to_a = to_opt.unwrap_or(*ayah);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_tafaseer (
                        identifier, verse_key, surah_number, ayah_number, text,
                        group_verse_key, from_ayah, to_ayah
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                    params![id, vk, *surah, *ayah, text, group_vk, from_a, to_a],
                )
                .map_err(map_sqlite_err)?;
            report.tafaseer_verses_imported += changed;
            imported_rows += changed;
        }

        for (id, name, en_name, lang, dir_opt, dl_at, vc) in &tr_meta {
            if id.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let dir = dir_opt.as_deref().unwrap_or("ltr");
            let ts_ms = normalize_timestamp_ms(*dl_at);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_translation_metadata (
                        identifier, name, english_name, language, direction, downloaded_at_ms, verse_count
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                    params![id, name, en_name, lang, dir, ts_ms, (*vc).max(0)],
                )
                .map_err(map_sqlite_err)?;
            report.translation_editions_imported += changed;
            imported_rows += changed;

            let pack_id = format!("translation:{id}");
            let meta_json = serde_json::json!({
                "identifier": id,
                "name": name,
                "english_name": en_name,
                "language": lang,
                "direction": dir,
                "verse_count": (*vc).max(0),
            })
            .to_string();
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO offline_downloads (
                        pack_id, kind, status, bytes_downloaded, total_bytes,
                        local_path, sha256, metadata_json, error_message,
                        created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, 0, 0, 'translations.db', NULL, ?4, NULL, ?5, ?5)",
                    params![
                        &pack_id,
                        DownloadPackKind::Translation.as_str(),
                        DownloadStatus::Completed.as_str(),
                        &meta_json,
                        ts_ms,
                    ],
                )
                .map_err(map_sqlite_err)?;
        }

        for (id, vk, surah, ayah, text) in &tr_verses {
            if id.trim().is_empty() || vk.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO migrated_translations (
                        identifier, verse_key, surah_number, ayah_number, text
                     ) VALUES (?1, ?2, ?3, ?4, ?5)",
                    params![id, vk, *surah, *ayah, text],
                )
                .map_err(map_sqlite_err)?;
            report.translation_verses_imported += changed;
            imported_rows += changed;
        }

        record_skipped_sources(
            &tx,
            [
                ("tafaseer.db", taf_unreadable.as_deref()),
                ("translations.db", tr_unreadable.as_deref()),
            ]
            .into_iter()
            .filter_map(|(source, reason)| Some((source, reason?))),
        )?;
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 6: AsyncStorage (17 Zustand + 14 Raw) + MMKV v4 + RECITER_MERGES ──

    fn run_stage_key_value_and_mmkv(
        &self,
        bundle: &RnV2MigrationBundle,
        kv: &BTreeMap<String, String>,
        skipped_sources: &BTreeMap<String, String>,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::KeyValueAndMmkv.as_str();
        let checksum = compute_kv_mmkv_stage_checksum(bundle, kv);

        // Once the whole import has finished, this stage never runs again: it would bring back
        // the favourites, downloads and history the user has removed since.
        if self.stage_already_committed(stage_name, &checksum)?
            || self.stage_committed_and_finalized(stage_name)?
        {
            return Ok(());
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let before_total = report_row_sum(report);
        record_skipped_sources(
            &tx,
            skipped_sources
                .iter()
                .map(|(source, reason)| (source.as_str(), reason.as_str())),
        )?;

        // 1. Fixed Key #1: `mushaf-settings` (v22) with legacy fallbacks `mushaf-settings-storage` / `mushaf-storage`
        //    Combine with authoritative MMKV `mushaf-session.lastReadPage` when available.
        let mmkv_session_last_page = bundle
            .mmkv_values
            .get("mushaf-session")
            .and_then(|m| m.get("lastReadPage"))
            .and_then(|v| v.as_u64().or_else(|| v.as_f64().map(|f| f.round() as u64)))
            .filter(|&p| (1..=610).contains(&p))
            .map(|p| p as u16);
        if let Some(raw) = kv
            .get("mushaf-settings")
            .or_else(|| kv.get("mushaf-settings-storage"))
            .or_else(|| kv.get("mushaf-storage"))
        {
            import_mushaf_settings_json(
                &tx,
                raw,
                mmkv_session_last_page,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        // 2. `player-recently-played-storage` (fixed [0.0..1.0] progress fraction + RECITER_MERGES)
        //    or legacy fallback `@bayaan/last_track` + `@bayaan/last_position`
        if let Some(raw) = kv.get("player-recently-played-storage") {
            import_recently_played_json(&tx, raw, bundle.migrated_at_ms, report)?;
        } else if let Some(last_track_raw) = kv.get("@bayaan/last_track") {
            let pos_raw = kv.get("@bayaan/last_position").map(String::as_str);
            import_legacy_last_track(&tx, last_track_raw, pos_raw, bundle.migrated_at_ms, report)?;
        }
        for legacy_track_key in ["@bayaan/last_track", "@bayaan/last_position"] {
            if let Some(raw) = kv.get(legacy_track_key) {
                let remapped = remap_json_string_if_valid(raw, report);
                report.preferences_imported +=
                    insert_pref_if_absent(&tx, legacy_track_key, &remapped, bundle.migrated_at_ms)?;
            }
        }

        // 3. Fixed Key #2: `player-favorite-reciters-storage` (primary) with legacy
        //    `favoriteReciters` + `favoriteRecitersTimestamps` fallback + RECITER_MERGES
        let fav_ts_raw = kv.get("favoriteRecitersTimestamps").map(String::as_str);
        if let Some(raw) = kv.get("player-favorite-reciters-storage") {
            import_favorite_reciters_any_format(
                &tx,
                raw,
                fav_ts_raw,
                bundle.migrated_at_ms,
                report,
            )?;
        } else if let Some(raw) = kv.get("favoriteReciters") {
            import_favorite_reciters_any_format(
                &tx,
                raw,
                fav_ts_raw,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        // 4. `loved-tracks-store` (+ RECITER_MERGES + upload isolation)
        if let Some(raw) = kv.get("loved-tracks-store") {
            import_loved_tracks_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }

        // 5. `downloads-store` (+ RECITER_MERGES without renaming MP3s + fileSize==0 disk recompute)
        if let Some(raw) = kv.get("downloads-store") {
            import_downloads_json(
                &tx,
                raw,
                bundle.documents_dir.as_deref(),
                bundle.migrated_at_ms,
                report,
            )?;
        }

        // 6. `tafseer-store` (v3 backfill null -> "169")
        if let Some(raw) = kv.get("tafseer-store") {
            import_tafseer_store_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }

        // 7. Khatmah (`analytics:khatmah:current` from explicit bundle, MMKV `analytics-aggregation`, or KV)
        let khatmah_raw = bundle
            .khatmah_json
            .clone()
            .or_else(|| {
                mmkv_get_string(
                    &bundle.mmkv_values,
                    "analytics-aggregation",
                    "analytics:khatmah:current",
                )
            })
            .or_else(|| kv.get("analytics:khatmah:current").cloned());
        if let Some(ref raw) = khatmah_raw {
            import_khatmah_json(&tx, raw, bundle.migrated_at_ms, report)?;
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                    params![ANALYTICS_KHATMAH_CURRENT_KEY, raw],
                )
                .map_err(map_sqlite_err)?;
        }

        // 8. Fixed Key #3: Language preference (authoritative MMKV `i18n.language_preference`,
        //    fallback `app-language`, fallback `i18n_util_prefs_json`)
        if let Some(lang_pref) = resolve_authoritative_language_preference(bundle, kv) {
            let encoded =
                serde_json::to_string(&lang_pref).unwrap_or_else(|_| "\"system\"".to_owned());
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "i18n.language_preference",
                &encoded,
                bundle.migrated_at_ms,
            )?;
        }
        if !bundle.current_system_locales.is_empty()
            && let Ok(encoded) = serde_json::to_string(&bundle.current_system_locales)
        {
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "i18n.migrated_system_locales",
                &encoded,
                bundle.migrated_at_ms,
            )?;
        }

        // 9. Fixed Key #4: `adhkar-settings` (v1, with v0->v1 migration; fallback `adhkar-settings-storage`)
        if let Some(raw) = kv
            .get("adhkar-settings")
            .or_else(|| kv.get("adhkar-settings-storage"))
        {
            let migrated_json = normalize_adhkar_settings_json(raw);
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "adhkar-settings",
                &migrated_json,
                bundle.migrated_at_ms,
            )?;
        }

        // 10. Fixed Key #5: `ambient-store` (volume only; fallback `ambient-storage`)
        if let Some(raw) = kv
            .get("ambient-store")
            .or_else(|| kv.get("ambient-storage"))
        {
            let migrated_json = normalize_ambient_store_json(raw);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "ambient-store", &migrated_json, bundle.migrated_at_ms)?;
        }

        // 11. Remaining Zustand stores (with version migrations & RECITER_MERGES)
        if let Some(raw) = kv.get("settings-storage") {
            let remapped = remap_json_string_if_valid(raw, report);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "settings-storage", &remapped, bundle.migrated_at_ms)?;
        }
        if let Some(raw) = kv.get("player-store") {
            let normalized = normalize_player_store_json(raw, report);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "player-store", &normalized, bundle.migrated_at_ms)?;
            if let Some(mode) = legacy_repeat_mode(&normalized) {
                report.preferences_imported +=
                    insert_pref_if_absent(&tx, REPEAT_MODE_PREF_KEY, mode, bundle.migrated_at_ms)?;
            }
        }
        if let Some(raw) = kv.get("mushaf-player-store") {
            let normalized = normalize_mushaf_player_store_json(raw, report);
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "mushaf-player-store",
                &normalized,
                bundle.migrated_at_ms,
            )?;
        }
        if let Some(raw) = kv.get("reciter-storage") {
            let normalized = normalize_reciter_storage_json(raw, report);
            report.preferences_imported +=
                insert_pref_if_absent(&tx, "reciter-storage", &normalized, bundle.migrated_at_ms)?;
        }
        for passthrough_zustand in [
            "theme-storage",
            "analytics-consent-store",
            "dev-settings-store",
            "play-count-storage",
            "follow-along-store",
        ] {
            if let Some(raw) = kv.get(passthrough_zustand) {
                let remapped = remap_json_string_if_valid(raw, report);
                report.preferences_imported += insert_pref_if_absent(
                    &tx,
                    passthrough_zustand,
                    &remapped,
                    bundle.migrated_at_ms,
                )?;
            }
        }
        if kv.contains_key("analytics-consent-store") {
            let consent_str = if is_analytics_consent_granted(kv) {
                "true"
            } else {
                "false"
            };
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                    params![ANALYTICS_CONSENT_KEY, consent_str],
                )
                .map_err(map_sqlite_err)?;
        }

        // 12. Raw AsyncStorage keys (search history, adhkar session, catalog poll, rate/whatsnew)
        if let Some(raw) = kv.get("mushaf-search-history") {
            import_mushaf_search_history_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }
        if let Some(raw) = kv.get("recentSearches") {
            import_recent_searches_json(&tx, raw, bundle.migrated_at_ms, report)?;
        }
        if let Some(raw) = kv.get("uploads_last_orphan_check") {
            let _ = tx
                .execute(
                    "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                    params![UPLOAD_ORPHAN_CHECK_META_KEY, raw],
                )
                .map_err(map_sqlite_err)?;
            report.preferences_imported += insert_pref_if_absent(
                &tx,
                "uploads_last_orphan_check",
                raw,
                bundle.migrated_at_ms,
            )?;
        }
        for raw_pref_key in [
            "adhkar-session-v1",
            "bayaan:lastSeenCatalogVersion",
            "@Bayaan:hasRated",
            "@bayaan_last_seen_version",
            RECITER_MERGE_APPLIED_KEY,
        ] {
            if let Some(raw) = kv.get(raw_pref_key) {
                let val = if raw_pref_key == RECITER_MERGE_APPLIED_KEY {
                    raw.clone()
                } else if raw_pref_key == "adhkar-session-v1" {
                    normalize_adhkar_session_json(raw, bundle.migrated_at_ms)
                } else {
                    remap_json_string_if_valid(raw, report)
                };
                report.preferences_imported +=
                    insert_pref_if_absent(&tx, raw_pref_key, &val, bundle.migrated_at_ms)?;
                if raw_pref_key == WHATS_NEW_LAST_SEEN_VERSION_KEY {
                    let cleaned = clean_lang_token(raw);
                    if !cleaned.is_empty() {
                        let _ = tx
                            .execute(
                                "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                                params![WHATS_NEW_LAST_SEEN_VERSION_KEY, &cleaned],
                            )
                            .map_err(map_sqlite_err)?;
                    }
                } else if raw_pref_key == CATALOG_LAST_SEEN_VERSION_KEY {
                    let cleaned = clean_lang_token(raw);
                    if !cleaned.is_empty() {
                        let _ = tx
                            .execute(
                                "INSERT OR IGNORE INTO user_meta (key, value) VALUES (?1, ?2)",
                                params![CATALOG_LAST_SEEN_VERSION_KEY, &cleaned],
                            )
                            .map_err(map_sqlite_err)?;
                    }
                }
            }
        }

        // 13. All 6 migratable MMKV v4 stores (explicitly skipping `mushaf-layouts` & `mushaf-line-fits`)
        import_mmkv_stores(&tx, &bundle.mmkv_values, bundle.migrated_at_ms, report)?;

        // 14. Extra explicit preferences from caller bundle (skipping disposable caches)
        for (key, val) in &bundle.extra_preferences {
            if key.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            if SKIPPED_ASYNC_STORAGE_CACHE_KEYS.contains(&key.as_str()) {
                continue;
            }
            let changed = insert_pref_if_absent(&tx, key, val, bundle.migrated_at_ms)?;
            report.preferences_imported += changed;
        }

        let after_total = report_row_sum(report);
        let imported_rows = after_total.saturating_sub(before_total);
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 7: App Group UserDefaults (iOS 9 keys) & bayaan_widgets.xml (Android) ──

    fn run_stage_widgets_and_app_group(
        &self,
        bundle: &RnV2MigrationBundle,
        report: &mut RnV2FullMigrationReport,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::WidgetsAndAppGroup.as_str();
        let checksum = compute_widget_drain_checksum(
            stage_name,
            bundle.app_group_defaults_json.as_deref(),
            bundle.widgets_prefs_json.as_deref(),
        );

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        let before_total = report_row_sum(report);

        if let Some(ref ios_json) = bundle.app_group_defaults_json {
            let _summary = drain_widget_and_app_group_json(
                &tx,
                IOS_APP_GROUP_SOURCE,
                ios_json,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        if let Some(ref android_json) = bundle.widgets_prefs_json {
            let _summary = drain_widget_and_app_group_json(
                &tx,
                ANDROID_WIDGETS_SOURCE,
                android_json,
                bundle.migrated_at_ms,
                report,
            )?;
        }

        let after_total = report_row_sum(report);
        let imported_rows = after_total.saturating_sub(before_total);
        record_journal_completed(
            &tx,
            stage_name,
            &checksum,
            imported_rows,
            bundle.migrated_at_ms,
        )?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── Stage 10: Finalize completion flags & merge signature ───────────────

    fn run_stage_finalize(
        &self,
        bundle: &RnV2MigrationBundle,
        kv: &BTreeMap<String, String>,
    ) -> BayaanResult<()> {
        let stage_name = MigrationStage::Finalize.as_str();
        let checksum = compute_finalize_checksum(bundle, kv);

        if self.stage_already_committed(stage_name, &checksum)? {
            return Ok(());
        }

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn
            .transaction_with_behavior(TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES ('migration_v2_completed', '1')",
            [],
        )
        .map_err(map_sqlite_err)?;
        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES ('migration_v2_full_completed', '1')",
            [],
        )
        .map_err(map_sqlite_err)?;
        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES (?1, ?2)",
            params![RECITER_MERGE_APPLIED_KEY, RECITER_MERGE_SIGNATURE],
        )
        .map_err(map_sqlite_err)?;

        record_journal_completed(&tx, stage_name, &checksum, 0, bundle.migrated_at_ms)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Whether `stage` was committed, from whatever input, by an import that ran to its end.
    fn stage_committed_and_finalized(&self, stage: &str) -> BayaanResult<bool> {
        if !self.is_full_v2_migration_completed()? {
            return Ok(false);
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.query_row(
            "SELECT EXISTS(
                SELECT 1 FROM migration_journal WHERE stage = ?1 AND status = 'completed'
             )",
            [stage],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)
    }

    fn stage_already_committed(&self, stage: &str, expected_checksum: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let row: Option<(String, String)> = conn
            .query_row(
                "SELECT status, checksum FROM migration_journal WHERE stage = ?1",
                [stage],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        Ok(matches!(
            row,
            Some((status, checksum)) if status == "completed" && checksum == expected_checksum
        ))
    }
}

fn record_journal_completed(
    tx: &rusqlite::Transaction<'_>,
    stage: &str,
    checksum: &str,
    rows_imported: usize,
    updated_at: i64,
) -> BayaanResult<()> {
    tx.execute(
        "INSERT INTO migration_journal (stage, status, schema_version, checksum, rows_imported, updated_at)
         VALUES (?1, 'completed', ?2, ?3, ?4, ?5)
         ON CONFLICT(stage) DO UPDATE SET
            status = excluded.status,
            schema_version = excluded.schema_version,
            checksum = excluded.checksum,
            rows_imported = excluded.rows_imported,
            updated_at = excluded.updated_at",
        params![
            stage,
            i64::from(MIGRATION_JOURNAL_SCHEMA_VERSION),
            checksum,
            i64::try_from(rows_imported).unwrap_or(i64::MAX),
            updated_at,
        ],
    )
    .map_err(map_sqlite_err)?;

    // What the user removes later must not look like rows the import lost.
    let mut counts: BTreeMap<&str, usize> = BTreeMap::new();
    for (category, table, _) in IMPORTED_CATEGORIES
        .iter()
        .filter(|(_, _, s)| s.as_str() == stage)
    {
        counts.insert(category, count_table_rows(tx, table)?);
    }
    if !counts.is_empty() {
        write_user_meta(
            tx,
            &format!("{IMPORTED_COUNTS_META_PREFIX}{stage}"),
            &serde_json::to_string(&counts).unwrap_or_default(),
        )?;
    }
    Ok(())
}

/// Rows each category held when its stage committed.
///
/// A stage commits its rows and its journal entry together, so a completed stage that recorded no
/// counts (an earlier build) did import everything.
fn read_imported_counts(
    conn: &Connection,
    journal: &[MigrationJournalEntry],
) -> BayaanResult<BTreeMap<&'static str, usize>> {
    let mut out = BTreeMap::new();
    for entry in journal.iter().filter(|e| e.status == "completed") {
        let recorded = read_user_meta(
            conn,
            &format!("{IMPORTED_COUNTS_META_PREFIX}{}", entry.stage),
        )?
        .and_then(|raw| serde_json::from_str::<BTreeMap<String, usize>>(&raw).ok());
        for &(category, _, _) in IMPORTED_CATEGORIES
            .iter()
            .filter(|(_, _, s)| s.as_str() == entry.stage)
        {
            let count = match recorded {
                Some(ref counts) => counts.get(category).copied().unwrap_or(0),
                None => usize::MAX,
            };
            let known = out.entry(category).or_insert(0);
            *known = count.max(*known);
        }
    }
    Ok(out)
}

fn read_user_meta(conn: &Connection, key: &str) -> BayaanResult<Option<String>> {
    conn.query_row("SELECT value FROM user_meta WHERE key = ?1", [key], |row| {
        row.get(0)
    })
    .optional()
    .map_err(map_sqlite_err)
}

fn write_user_meta(conn: &Connection, key: &str, value: &str) -> BayaanResult<()> {
    conn.execute(
        "INSERT INTO user_meta (key, value) VALUES (?1, ?2)
         ON CONFLICT(key) DO UPDATE SET value = excluded.value",
        params![key, value],
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}

// ── Legacy `verse-annotations.db` Read-Only Importers ───────────────────────

struct LegacyBookmarkRow {
    id: String,
    verse_key: String,
    surah_number: u16,
    ayah_number: u16,
    rewayah_id: String,
    created_at_ms: i64,
}

struct LegacyNoteRow {
    id: String,
    verse_key: String,
    surah_number: u16,
    ayah_number: u16,
    content: String,
    verse_keys_csv: Option<String>,
    tags: Vec<String>,
    rewayah_id: String,
    created_at_ms: i64,
    updated_at_ms: i64,
}

struct LegacyHighlightRow {
    id: String,
    verse_key: String,
    surah_number: u16,
    ayah_number: u16,
    color_hex: String,
    rewayah_id: String,
    created_at_ms: i64,
}

/// Parses an annotation anchor `"S:A"` or `"S:A:W"` (Hafs split-verse anchor or non-Hafs ayah
/// count), falling back to explicit `(surah_col, ayah_col)` when valid.
fn parse_annotation_anchor(
    raw_vk: &str,
    surah_col: Option<i64>,
    ayah_col: Option<i64>,
) -> Option<(String, u16, u16)> {
    let trimmed = raw_vk.trim();
    if trimmed.is_empty() {
        return None;
    }
    let parts: Vec<&str> = trimmed.split(':').collect();
    if parts.len() == 2 || parts.len() == 3 {
        let s = parts[0].trim().parse::<u16>().ok()?;
        let a = parts[1].trim().parse::<u16>().ok()?;
        if !(1..=114).contains(&s) || a == 0 {
            return None;
        }
        if parts.len() == 3 {
            let w = parts[2].trim().parse::<u16>().ok()?;
            if w == 0 {
                return None;
            }
            return Some((format!("{s}:{a}:{w}"), s, a));
        }
        return Some((format!("{s}:{a}"), s, a));
    }
    if let (Some(s_i), Some(a_i)) = (surah_col, ayah_col)
        && (1..=114).contains(&s_i)
        && a_i >= 1
        && let (Ok(s), Ok(a)) = (u16::try_from(s_i), u16::try_from(a_i))
    {
        return Some((format!("{s}:{a}"), s, a));
    }
    None
}

fn read_legacy_annotations_bookmarks(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<LegacyBookmarkRow>> {
    if !table_exists(legacy, "bookmarks")? {
        return Ok(Vec::new());
    }
    let has_rewayah = column_exists(legacy, "bookmarks", "rewayah_id")?;
    let has_surah = column_exists(legacy, "bookmarks", "surah_number")?;
    let has_ayah = column_exists(legacy, "bookmarks", "ayah_number")?;
    let s_col = if has_surah { "surah_number" } else { "NULL" };
    let a_col = if has_ayah { "ayah_number" } else { "NULL" };
    let r_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let sql = format!("SELECT id, verse_key, {s_col}, {a_col}, created_at, {r_col} FROM bookmarks");
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<i64>>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, Option<String>>(5)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_raw, surah_opt, ayah_opt, created_at, rewayah_opt) =
            row.map_err(map_sqlite_err)?;
        if id.trim().is_empty() {
            *skipped_invalid += 1;
            continue;
        }
        let Some((verse_key, surah_number, ayah_number)) =
            parse_annotation_anchor(&vk_raw, surah_opt, ayah_opt)
        else {
            *skipped_invalid += 1;
            continue;
        };
        let rewayah_id = rewayah_opt
            .as_deref()
            .map(migrate_persisted_rewayah_id)
            .unwrap_or(REWAYAH_UNKNOWN_FALLBACK)
            .to_owned();
        out.push(LegacyBookmarkRow {
            id,
            verse_key,
            surah_number,
            ayah_number,
            rewayah_id,
            created_at_ms: normalize_timestamp_ms(created_at),
        });
    }
    Ok(out)
}

fn read_legacy_notes_table(
    legacy: &Connection,
    table_name: &str,
    seen_ids: &mut HashSet<String>,
    skipped_invalid: &mut usize,
    out: &mut Vec<LegacyNoteRow>,
) -> BayaanResult<()> {
    if !table_exists(legacy, table_name)? {
        return Ok(());
    }
    let row_count = count_table_rows(legacy, table_name)?;
    if row_count == 0 {
        return Ok(());
    }
    let has_verse_keys = column_exists(legacy, table_name, "verse_keys")?;
    let has_rewayah = column_exists(legacy, table_name, "rewayah_id")?;
    let has_surah = column_exists(legacy, table_name, "surah_number")?;
    let has_ayah = column_exists(legacy, table_name, "ayah_number")?;
    let s_col = if has_surah { "surah_number" } else { "NULL" };
    let a_col = if has_ayah { "ayah_number" } else { "NULL" };
    let vk_col = if has_verse_keys { "verse_keys" } else { "NULL" };
    let r_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let sql = format!(
        "SELECT id, verse_key, {s_col}, {a_col}, content, created_at, updated_at, {vk_col}, {r_col}
           FROM \"{table_name}\""
    );
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<i64>>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, Option<String>>(7)?,
                row.get::<_, Option<String>>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    for row in rows {
        let (id, vk_raw, surah_opt, ayah_opt, content, created_at, updated_at, vk_csv_opt, rew_opt) =
            row.map_err(map_sqlite_err)?;
        if id.trim().is_empty() || !seen_ids.insert(id.clone()) {
            continue;
        }
        let Some((verse_key, surah_number, ayah_number)) =
            parse_annotation_anchor(&vk_raw, surah_opt, ayah_opt)
        else {
            *skipped_invalid += 1;
            continue;
        };
        let rewayah_id = rew_opt
            .as_deref()
            .map(migrate_persisted_rewayah_id)
            .unwrap_or(REWAYAH_UNKNOWN_FALLBACK)
            .to_owned();
        let linked = vk_csv_opt
            .as_deref()
            .map(parse_legacy_verse_keys_list)
            .unwrap_or_default();
        let verse_keys_csv = if linked.is_empty() {
            None
        } else {
            Some(linked.join(","))
        };
        let mut tags = Vec::new();
        tags.push(format!("rewayah:{rewayah_id}"));
        for k in &linked {
            tags.push(format!("verse:{k}"));
        }
        out.push(LegacyNoteRow {
            id,
            verse_key,
            surah_number,
            ayah_number,
            content,
            verse_keys_csv,
            tags,
            rewayah_id,
            created_at_ms: normalize_timestamp_ms(created_at),
            updated_at_ms: normalize_timestamp_ms(updated_at),
        });
    }
    Ok(())
}

fn read_legacy_annotations_notes(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<LegacyNoteRow>> {
    let mut out = Vec::new();
    let mut seen_ids = HashSet::new();
    read_legacy_notes_table(legacy, "notes", &mut seen_ids, skipped_invalid, &mut out)?;
    // Preserve any non-empty orphan `notes_new` rows; gracefully ignore empty 0-row orphan table.
    read_legacy_notes_table(
        legacy,
        "notes_new",
        &mut seen_ids,
        skipped_invalid,
        &mut out,
    )?;
    Ok(out)
}

fn read_legacy_annotations_highlights(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<LegacyHighlightRow>> {
    if !table_exists(legacy, "highlights")? {
        return Ok(Vec::new());
    }
    let has_rewayah = column_exists(legacy, "highlights", "rewayah_id")?;
    let has_surah = column_exists(legacy, "highlights", "surah_number")?;
    let has_ayah = column_exists(legacy, "highlights", "ayah_number")?;
    let s_col = if has_surah { "surah_number" } else { "NULL" };
    let a_col = if has_ayah { "ayah_number" } else { "NULL" };
    let r_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let sql = format!(
        "SELECT id, verse_key, {s_col}, {a_col}, color, created_at, {r_col} FROM highlights"
    );
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<i64>>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, Option<String>>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_raw, surah_opt, ayah_opt, color_raw, created_at, rewayah_opt) =
            row.map_err(map_sqlite_err)?;
        if id.trim().is_empty() {
            *skipped_invalid += 1;
            continue;
        }
        let Some((verse_key, surah_number, ayah_number)) =
            parse_annotation_anchor(&vk_raw, surah_opt, ayah_opt)
        else {
            *skipped_invalid += 1;
            continue;
        };
        let rewayah_id = rewayah_opt
            .as_deref()
            .map(migrate_persisted_rewayah_id)
            .unwrap_or(REWAYAH_UNKNOWN_FALLBACK)
            .to_owned();
        out.push(LegacyHighlightRow {
            id,
            verse_key,
            surah_number,
            ayah_number,
            color_hex: normalize_highlight_color_hex(&color_raw),
            rewayah_id,
            created_at_ms: normalize_timestamp_ms(created_at),
        });
    }
    Ok(out)
}

fn parse_legacy_verse_keys_list(raw: &str) -> Vec<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if trimmed.starts_with('[')
        && let Ok(arr) = serde_json::from_str::<Vec<String>>(trimmed)
    {
        return arr
            .into_iter()
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .collect();
    }
    trimmed
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

fn normalize_highlight_color_hex(raw: &str) -> String {
    match raw.trim().to_ascii_lowercase().as_str() {
        "yellow" | "#fff3b0" => "#FFF3B0".to_owned(),
        "green" | "#b8f0c0" => "#B8F0C0".to_owned(),
        "blue" | "#b0d4ff" => "#B0D4FF".to_owned(),
        "orange" | "#ffd4b0" => "#FFD4B0".to_owned(),
        "purple" | "#d4b0ff" => "#D4B0FF".to_owned(),
        _ => raw.trim().to_owned(),
    }
}

// ── Offline Cache Sources (`timestamps_v5.db`, `tafaseer.db`, `translations.db`) ──

/// Whether reading a legacy source failed for a reason that can pass, so that trying again is
/// better than going on without it.
fn is_passing_error(err: &BayaanError) -> bool {
    let (BayaanError::DatabaseError { message } | BayaanError::IoError { message }) = err else {
        return true;
    };
    let lower = message.to_ascii_lowercase();
    [
        "is locked",
        "is full",
        "no space left",
        "out of memory",
        "too many open files",
    ]
    .iter()
    .any(|cause| lower.contains(cause))
}

/// Whether writing failed because the disk has no room left (`SQLITE_FULL`, or the same from the
/// file system while a legacy database is copied to be recovered).
pub fn is_disk_full(err: &BayaanError) -> bool {
    matches!(err, BayaanError::DatabaseError { message } | BayaanError::IoError { message }
        if message.contains("database or disk is full")
            || message.contains("No space left on device"))
}

/// Journal checksum of a stage that was skipped on a full disk. No input has it, so the stage is
/// not taken for imported.
fn disk_full_checksum(stage: &str) -> String {
    sha256_hex(format!("{stage}:disk_full").as_bytes())
}

/// Whether SQLite says the file itself is corrupt, so that no later try can read it either. A file
/// that is locked, protected or on a failing disk is not: its data must not be given up.
fn is_damaged_database(err: &BayaanError) -> bool {
    matches!(err, BayaanError::DatabaseError { message }
        if message.contains("malformed") || message.contains("not a database"))
}

/// `bundle` without the user databases that are corrupt, which are noted in `skipped_sources`.
///
/// The RN app could not read such a file either, and failing on it would keep the user out of the
/// app for good. The file stays where it is.
fn without_damaged_user_databases(
    bundle: &RnV2MigrationBundle,
    skipped_sources: &mut BTreeMap<String, String>,
) -> BayaanResult<RnV2MigrationBundle> {
    let mut usable = bundle.clone();
    for (source, path) in [
        ("verse-annotations.db", &mut usable.verse_annotations_db),
        ("playlists.db", &mut usable.playlists_db),
        ("adhkar.db", &mut usable.adhkar_db),
        ("uploads.db", &mut usable.uploads_db),
        ("recitation-log.db", &mut usable.recitation_log_db),
    ] {
        let Some(file) = path.as_deref().filter(|p| p.is_file()) else {
            continue;
        };
        match read_every_row(file) {
            Err(e) if is_damaged_database(&e) => {
                skipped_sources.insert(source.to_owned(), e.to_string());
                *path = None;
            }
            // The stage that needs the file reports any other error.
            _ => {}
        }
    }
    Ok(usable)
}

/// Reads all tables of a legacy database to its last row, which finds damage on any page they use.
fn read_every_row(path: &Path) -> BayaanResult<()> {
    let conn = open_legacy_read_only(path)?;
    let tables: Vec<String> = conn
        .prepare("SELECT name FROM sqlite_master WHERE type = 'table' AND sql NOT LIKE 'CREATE VIRTUAL%'")
        .map_err(map_sqlite_err)?
        .query_map([], |row| row.get(0))
        .map_err(map_sqlite_err)?
        .collect::<Result<_, _>>()
        .map_err(map_sqlite_err)?;
    for table in tables {
        let sql = format!("SELECT * FROM \"{}\"", table.replace('"', "\"\""));
        let mut stmt = conn.prepare(&sql).map_err(map_sqlite_err)?;
        let columns = stmt.column_count();
        let mut rows = stmt.query([]).map_err(map_sqlite_err)?;
        while let Some(row) = rows.next().map_err(map_sqlite_err)? {
            for column in 0..columns {
                row.get_ref(column).map_err(map_sqlite_err)?;
            }
        }
    }
    Ok(())
}

/// Reads a legacy cache database whose contents can be downloaded again. When it cannot be read
/// it counts as empty, and the reason is returned beside it: the RN app ran without it too.
fn read_cache_source<T: Default>(
    path: Option<&Path>,
    read: impl FnOnce(&Path) -> BayaanResult<T>,
) -> BayaanResult<(T, Option<String>)> {
    let Some(path) = path else {
        return Ok((T::default(), None));
    };
    match read(path) {
        Ok(rows) => Ok((rows, None)),
        Err(e) if is_passing_error(&e) => Err(e),
        Err(e) => Ok((T::default(), Some(e.to_string()))),
    }
}

/// [`file_input_checksum`] of a cache database; a file whose bytes cannot be read has a fixed one.
fn cache_input_checksum(tag: &str, path: &Path) -> BayaanResult<String> {
    match file_input_checksum(tag, path) {
        Err(e) if !is_passing_error(&e) => Ok(sha256_hex(format!("{tag}:unreadable").as_bytes())),
        other => other,
    }
}

/// Records which legacy sources a stage skipped, and why.
fn record_skipped_sources<'a>(
    tx: &rusqlite::Transaction<'_>,
    skipped: impl IntoIterator<Item = (&'a str, &'a str)>,
) -> BayaanResult<()> {
    let mut skipped = skipped.into_iter().peekable();
    if skipped.peek().is_none() {
        return Ok(());
    }
    let mut all: BTreeMap<String, String> = read_user_meta(tx, SKIPPED_SOURCES_META_KEY)?
        .and_then(|raw| serde_json::from_str(&raw).ok())
        .unwrap_or_default();
    for (source, reason) in skipped {
        all.insert(source.to_owned(), reason.to_owned());
    }
    write_user_meta(
        tx,
        SKIPPED_SOURCES_META_KEY,
        &serde_json::to_string(&all).unwrap_or_default(),
    )
}

/// Rows of `timestamps_v5.db`: `cached_surahs`, and the `ayah_timestamps` of those surahs.
#[derive(Default)]
struct LegacyTimestamps {
    cached_surahs: Vec<(String, i64, String, i64, i64)>,
    ayahs: Vec<(String, i64, i64, i64, i64, i64)>,
}

fn read_legacy_timestamps(path: &Path) -> BayaanResult<LegacyTimestamps> {
    let mut cached_surahs = Vec::new();
    let mut ayah_rows = Vec::new();
    let legacy = open_legacy_read_only(path)?;
    if table_exists(&legacy, "cached_surahs")? {
        let has_data_version = column_exists(&legacy, "cached_surahs", "data_version")?;
        let dv_col = if has_data_version {
            "data_version"
        } else {
            "0"
        };
        let sql = format!(
            "SELECT rewayat_id, surah_number, source, fetched_at, {dv_col}
               FROM cached_surahs"
        );
        let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, i64>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            cached_surahs.push(row.map_err(map_sqlite_err)?);
        }

        // Only import ayah_timestamps that have a matching committed cached_surahs row!
        if table_exists(&legacy, "ayah_timestamps")? {
            let mut stmt = legacy
                .prepare(
                    "SELECT a.rewayat_id, a.surah_number, a.ayah_number,
                            a.timestamp_from, a.timestamp_to, a.duration_ms
                       FROM ayah_timestamps a
                      INNER JOIN cached_surahs c
                         ON c.rewayat_id = a.rewayat_id AND c.surah_number = a.surah_number",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                ayah_rows.push(row.map_err(map_sqlite_err)?);
            }
        }
    }
    Ok(LegacyTimestamps {
        cached_surahs,
        ayahs: ayah_rows,
    })
}

type LegacyEditionMeta = (String, String, String, String, Option<String>, i64, i64);

/// Rows of `tafaseer.db`.
#[derive(Default)]
struct LegacyTafaseer {
    editions: Vec<LegacyEditionMeta>,
    #[allow(clippy::type_complexity)]
    verses: Vec<(
        String,
        String,
        i64,
        i64,
        String,
        Option<String>,
        Option<i64>,
        Option<i64>,
    )>,
}

fn read_legacy_tafaseer(path: &Path) -> BayaanResult<LegacyTafaseer> {
    let mut taf_meta = Vec::new();
    let mut taf_verses = Vec::new();
    let legacy = open_legacy_read_only(path)?;
    if table_exists(&legacy, "tafseer_metadata")? {
        let mut stmt = legacy
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at, verse_count
                   FROM tafseer_metadata",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            taf_meta.push(row.map_err(map_sqlite_err)?);
        }
    }
    if table_exists(&legacy, "tafaseer")? {
        let has_group = column_exists(&legacy, "tafaseer", "group_verse_key")?;
        let has_from = column_exists(&legacy, "tafaseer", "from_ayah")?;
        let has_to = column_exists(&legacy, "tafaseer", "to_ayah")?;
        let g_col = if has_group { "group_verse_key" } else { "NULL" };
        let f_col = if has_from { "from_ayah" } else { "NULL" };
        let t_col = if has_to { "to_ayah" } else { "NULL" };
        let sql = format!(
            "SELECT identifier, verse_key, surah_number, ayah_number, text, {g_col}, {f_col}, {t_col}
               FROM tafaseer"
        );
        let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, Option<i64>>(6)?,
                    row.get::<_, Option<i64>>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            taf_verses.push(row.map_err(map_sqlite_err)?);
        }
    }
    Ok(LegacyTafaseer {
        editions: taf_meta,
        verses: taf_verses,
    })
}

/// Rows of `translations.db`.
#[derive(Default)]
struct LegacyTranslations {
    editions: Vec<LegacyEditionMeta>,
    verses: Vec<(String, String, i64, i64, String)>,
}

fn read_legacy_translations(path: &Path) -> BayaanResult<LegacyTranslations> {
    let mut tr_meta = Vec::new();
    let mut tr_verses = Vec::new();
    let legacy = open_legacy_read_only(path)?;
    if table_exists(&legacy, "translation_metadata")? {
        let mut stmt = legacy
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at, verse_count
                   FROM translation_metadata",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            tr_meta.push(row.map_err(map_sqlite_err)?);
        }
    }
    if table_exists(&legacy, "translations")? {
        let mut stmt = legacy
            .prepare(
                "SELECT identifier, verse_key, surah_number, ayah_number, text
                   FROM translations",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            tr_verses.push(row.map_err(map_sqlite_err)?);
        }
    }
    Ok(LegacyTranslations {
        editions: tr_meta,
        verses: tr_verses,
    })
}

// ── AsyncStorage / Zustand / RKStorage / MMKV Helpers ───────────────────────

fn collect_legacy_kv_map(
    bundle: &RnV2MigrationBundle,
    skipped_sources: &mut BTreeMap<String, String>,
) -> BayaanResult<BTreeMap<String, String>> {
    let mut kv: BTreeMap<String, String> = BTreeMap::new();

    // 1. Read Android RKStorage (if provided)
    if let Some(ref rk_path) = bundle.android_rk_storage_db
        && rk_path.is_file()
    {
        match read_android_rk_storage(rk_path, &mut kv) {
            // Android deletes a database in this state and AsyncStorage starts empty: the RN app
            // had already lost these values. Going on without them keeps everything else.
            Err(e) if is_damaged_database(&e) => {
                skipped_sources.insert("RKStorage".to_owned(), e.to_string());
            }
            other => other?,
        }
    }

    // 2. Layer pre-decoded iOS RCTAsyncLocalStorage_V1 map (skipping disposable catalog caches)
    for (k, v) in &bundle.async_storage_kv {
        if SKIPPED_ASYNC_STORAGE_CACHE_KEYS.contains(&k.as_str()) {
            continue;
        }
        kv.insert(k.clone(), v.clone());
    }

    // 3. Layer explicit JSON bundle overrides using the AUTHORITATIVE Zustand keys!
    if let Some(ref s) = bundle.mushaf_settings_json {
        kv.insert("mushaf-settings".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.recently_played_json {
        kv.insert("player-recently-played-storage".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.favorite_reciters_json {
        kv.insert("player-favorite-reciters-storage".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.favorite_reciters_timestamps_json {
        kv.insert("favoriteRecitersTimestamps".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.loved_tracks_json {
        kv.insert("loved-tracks-store".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.downloads_json {
        kv.insert("downloads-store".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.tafseer_store_json {
        kv.insert("tafseer-store".to_owned(), s.clone());
    }
    if let Some(ref s) = bundle.khatmah_json {
        kv.insert("analytics:khatmah:current".to_owned(), s.clone());
    }

    Ok(kv)
}

fn read_android_rk_storage(path: &Path, out: &mut BTreeMap<String, String>) -> BayaanResult<()> {
    let entries = read_rk_storage_kv(path)?;
    for (k, v) in entries {
        if SKIPPED_ASYNC_STORAGE_CACHE_KEYS.contains(&k.as_str()) {
            continue;
        }
        out.insert(k, v);
    }
    Ok(())
}

/// Unwraps Zustand's `persist` envelope `{"state": {...}, "version": N}`, returning `(state, version)`.
fn unwrap_zustand_state_with_version(raw: &str) -> BayaanResult<(Value, u64)> {
    let parsed: Value = serde_json::from_str(raw).map_err(|e| BayaanError::SerializationError {
        message: format!("invalid RN v2 JSON payload: {e}"),
    })?;
    let version = parsed.get("version").and_then(Value::as_u64).unwrap_or(0);
    if let Some(state) = parsed.get("state")
        && state.is_object()
    {
        return Ok((state.clone(), version));
    }
    Ok((parsed, version))
}

fn insert_pref_if_absent(
    tx: &rusqlite::Transaction<'_>,
    key: &str,
    value_json: &str,
    updated_at_ms: i64,
) -> BayaanResult<usize> {
    tx.execute(
        "INSERT OR IGNORE INTO user_preferences (key, value_json, updated_at_ms) VALUES (?1, ?2, ?3)",
        params![key, value_json, updated_at_ms],
    )
    .map_err(map_sqlite_err)
}

fn import_mushaf_settings_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    mmkv_session_last_page: Option<u16>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let Some(raw_obj) = state.as_object() else {
        report.skipped_invalid += 1;
        return Ok(());
    };

    // Clone & normalize across Zustand schema versions 0..22 (`store/mushafSettingsStore.ts:492-616`)
    let mut obj = raw_obj.clone();

    // v0: QPC -> Uthmani
    if version == 0 && obj.get("arabicFontFamily").and_then(Value::as_str) == Some("QPC") {
        obj.insert(
            "arabicFontFamily".to_owned(),
            Value::String("Uthmani".to_owned()),
        );
    }
    // v2: default legacy uthmaniFont = 'v2'
    if version < 2 {
        obj.insert("uthmaniFont".to_owned(), Value::String("v2".to_owned()));
    }
    // v3: derive mushafRenderer from legacy uthmaniFont ('v1' -> 'dk_v1', else 'dk_v2')
    //     and migrate old 'Indopak' arabicFontFamily -> 'Uthmani'
    if version < 3 {
        let derived_renderer = if obj.get("uthmaniFont").and_then(Value::as_str) == Some("v1") {
            "dk_v1"
        } else {
            "dk_v2"
        };
        obj.insert(
            "mushafRenderer".to_owned(),
            Value::String(derived_renderer.to_owned()),
        );
        if obj.get("arabicFontFamily").and_then(Value::as_str) == Some("Indopak") {
            obj.insert(
                "arabicFontFamily".to_owned(),
                Value::String("Uthmani".to_owned()),
            );
        }
    }
    // v9: viewMode 'reading' -> 'list', default scrollDirection = 'horizontal'
    if obj.get("viewMode").and_then(Value::as_str) == Some("reading") {
        obj.insert("viewMode".to_owned(), Value::String("list".to_owned()));
    }
    if version < 9 && !obj.contains_key("scrollDirection") {
        obj.insert(
            "scrollDirection".to_owned(),
            Value::String("horizontal".to_owned()),
        );
    }
    // v16: legacy qcf_v2 pinned hafs and disabled tajweed/rewayah diffs (before v19/v21 restored defaults)
    if version < 16 && obj.get("mushafRenderer").and_then(Value::as_str) == Some("qcf_v2") {
        obj.insert("showTajweed".to_owned(), Value::Bool(false));
        obj.insert("rewayah".to_owned(), Value::String("hafs".to_owned()));
        obj.insert("showRewayahDiffs".to_owned(), Value::Bool(false));
    }

    let canonical_rewayah_slug = obj
        .get("rewayah")
        .and_then(Value::as_str)
        .map(migrate_persisted_rewayah_id)
        .unwrap_or(REWAYAH_UNKNOWN_FALLBACK);
    let rewayah = RewayahId::parse(canonical_rewayah_slug).unwrap_or(RewayahId::Hafs);

    // v18: dk_indopak + non-Hafs fallback -> dk_v2
    if version < 18
        && obj.get("mushafRenderer").and_then(Value::as_str) == Some("dk_indopak")
        && canonical_rewayah_slug != "hafs"
    {
        obj.insert(
            "mushafRenderer".to_owned(),
            Value::String("dk_v2".to_owned()),
        );
        obj.insert("uthmaniFont".to_owned(), Value::String("v2".to_owned()));
    }
    // v19: Mushaf 1440 (`qcf_v2`) restored showTajweed = true default
    if version < 19 && obj.get("mushafRenderer").and_then(Value::as_str) == Some("qcf_v2") {
        obj.insert("showTajweed".to_owned(), Value::Bool(true));
    }
    // v20: drop showRecitationTracking; default recitationHideText = false
    if version < 20 {
        obj.remove("showRecitationTracking");
        if !obj.contains_key("recitationHideText") {
            obj.insert("recitationHideText".to_owned(), Value::Bool(false));
        }
    }
    // v21: Mushaf 1440 (`qcf_v2`) no longer pins Hafs -> restored showRewayahDiffs = true default
    if version < 21 && obj.get("mushafRenderer").and_then(Value::as_str) == Some("qcf_v2") {
        obj.insert("showRewayahDiffs".to_owned(), Value::Bool(true));
    }

    // v22 per-language readingAidsByLanguage <-> top-level reading aids sync
    const READING_AID_FIELDS: [&str; 4] = [
        "showTranslation",
        "showTransliteration",
        "wbwShowTranslation",
        "wbwShowTransliteration",
    ];
    if let Some(by_lang) = obj.get("readingAidsByLanguage").and_then(Value::as_object) {
        let primary_aids = by_lang
            .get("en")
            .and_then(Value::as_object)
            .or_else(|| by_lang.values().find_map(Value::as_object));
        if let Some(aids) = primary_aids {
            let mut to_backfill = Vec::new();
            for field in READING_AID_FIELDS {
                if !obj.contains_key(field)
                    && let Some(v) = aids.get(field)
                {
                    to_backfill.push((field, v.clone()));
                }
            }
            for (field, v) in to_backfill {
                obj.insert(field.to_owned(), v);
            }
        }
    } else {
        let mut en_aids = Map::new();
        for field in READING_AID_FIELDS {
            if let Some(v) = obj.get(field) {
                en_aids.insert(field.to_owned(), v.clone());
            }
        }
        if !en_aids.is_empty() {
            let mut by_lang = Map::new();
            by_lang.insert("en".to_owned(), Value::Object(en_aids));
            obj.insert("readingAidsByLanguage".to_owned(), Value::Object(by_lang));
        }
    }

    // 1. Extract reading progress from authoritative MMKV `mushaf-session.lastReadPage`
    //    or `recentPages[0]` + canonical `rewayah`
    let mut pages_seen: Vec<u16> = obj
        .get("recentPages")
        .and_then(Value::as_array)
        .map(|arr| {
            arr.iter()
                .filter_map(|p| p.get("page").and_then(Value::as_u64))
                .filter(|&p| (1..=610).contains(&p))
                .map(|p| p as u16)
                .collect()
        })
        .unwrap_or_default();

    let latest_recent = obj
        .get("recentPages")
        .and_then(Value::as_array)
        .and_then(|arr| arr.first());
    let recent_page = latest_recent
        .and_then(|latest| latest.get("page").and_then(Value::as_u64))
        .filter(|&p| (1..=610).contains(&p))
        .map(|p| p as u16);

    if let Some(last_page) = mmkv_session_last_page.or(recent_page) {
        if !pages_seen.contains(&last_page) {
            pages_seen.push(last_page);
        }
        let ts = latest_recent
            .and_then(|latest| latest.get("timestamp").and_then(Value::as_i64))
            .map(normalize_timestamp_ms)
            .unwrap_or(migrated_at_ms);
        let pages_json = serde_json::to_string(&pages_seen).unwrap_or_else(|_| "[]".to_owned());
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO reading_progress (
                    id, last_page, last_verse_key, rewayah, scroll_offset,
                    pages_read_json, khatm_count, updated_at_ms
                 ) VALUES ('default', ?1, NULL, ?2, 0.0, ?3, 0, ?4)",
                params![
                    i64::from(last_page),
                    rewayah.canonical_slug(),
                    pages_json,
                    ts
                ],
            )
            .map_err(map_sqlite_err)?;
        report.reading_progress_imported += changed;
    }

    // 2. Persist all v0..v22 Mushaf preferences into `user_preferences`
    let pref_keys = [
        "readingAidsByLanguage",
        "showTranslation",
        "showTransliteration",
        "showTajweed",
        "showThemes",
        "showWBW",
        "wbwShowTranslation",
        "wbwShowTransliteration",
        "arabicFontFamily",
        "uthmaniFont",
        "arabicFontSize",
        "translationFontSize",
        "transliterationFontSize",
        "arabicTextWeight",
        "showAllahNameHighlight",
        "allahNameHighlightColor",
        "showCommunityReflections",
        "mushafRenderer",
        "viewMode",
        "scrollDirection",
        "pageLayout",
        "selectedTranslationId",
        "lightThemeId",
        "darkThemeId",
        "rewayah",
        "showRewayahDiffs",
        "recitationHideText",
        "recitationCheckMistakes",
        "recitationMistakeHaptics",
        "recentPages",
    ];
    for key in pref_keys {
        if let Some(val) = obj.get(key) {
            let encoded = if key == "rewayah" {
                serde_json::to_string(rewayah.canonical_slug())
                    .unwrap_or_else(|_| "\"hafs\"".to_owned())
            } else {
                serde_json::to_string(val).unwrap_or_else(|_| "null".to_owned())
            };
            let pref_name = format!("mushaf.{key}");
            let changed = insert_pref_if_absent(tx, &pref_name, &encoded, migrated_at_ms)?;
            report.preferences_imported += changed;
        }
    }

    Ok(())
}

fn import_recently_played_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };

    if let Some(dismissed) = state.get("dismissedKey").and_then(Value::as_str)
        && !dismissed.trim().is_empty()
    {
        let remapped = remap_reciter_string(dismissed);
        if remapped != dismissed {
            report.reciter_merges_applied += 1;
        }
        let encoded = serde_json::to_string(&remapped).unwrap_or_else(|_| "\"\"".to_owned());
        report.preferences_imported += insert_pref_if_absent(
            tx,
            "player.recently_played_dismissed_key",
            &encoded,
            migrated_at_ms,
        )?;
    }

    let Some(tracks) = state.get("recentTracks").and_then(Value::as_array) else {
        return Ok(());
    };

    for track in tracks {
        let Some(reciter_id_raw) = track
            .get("reciter")
            .and_then(|r| r.get("id"))
            .and_then(Value::as_str)
            .or_else(|| track.get("reciterId").and_then(Value::as_str))
        else {
            report.skipped_invalid += 1;
            continue;
        };

        let reciter_id = canonical_reciter_id(reciter_id_raw);
        if reciter_id != reciter_id_raw {
            report.reciter_merges_applied += 1;
        }

        let surah_opt = track
            .get("surah")
            .and_then(|s| s.get("id"))
            .and_then(Value::as_u64)
            .or_else(|| {
                track.get("surahId").and_then(|v| {
                    v.as_u64()
                        .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
                })
            });

        let is_upload = track
            .get("isUserUpload")
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let upload_id = track.get("userRecitationId").and_then(Value::as_str);
        let rewayat_id = track.get("rewayatId").and_then(Value::as_str).unwrap_or("");

        let surah_i = match surah_opt {
            Some(s) if (1..=114).contains(&s) => s as i64,
            _ if is_upload => 0,
            _ => {
                report.skipped_invalid += 1;
                continue;
            }
        };

        let raw_duration = track.get("duration").and_then(Value::as_f64).unwrap_or(0.0);
        let duration_ms = seconds_or_ms_to_ms(raw_duration);
        let raw_progress = track.get("progress").and_then(Value::as_f64).unwrap_or(0.0);
        let position_ms = recently_played_progress_to_ms(raw_progress, duration_ms);

        let updated_at_ms = track
            .get("timestamp")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms)
            .unwrap_or(migrated_at_ms);

        let id = if let Some(uid) = upload_id {
            format!("upload-{uid}")
        } else {
            format!("{reciter_id}:{rewayat_id}:{surah_i}")
        };

        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO listening_history (
                    id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                    is_user_upload, user_recitation_id, title_override, artist_override,
                    play_count, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, 1, ?11)",
                params![
                    &id,
                    reciter_id,
                    rewayat_id,
                    surah_i,
                    position_ms,
                    duration_ms,
                    if is_upload { 1i64 } else { 0i64 },
                    upload_id,
                    track.get("uploadTitle").and_then(Value::as_str),
                    if is_upload {
                        track.get("uploadArtist").and_then(Value::as_str)
                    } else {
                        track
                            .get("reciter")
                            .and_then(|r| r.get("name"))
                            .and_then(Value::as_str)
                    },
                    updated_at_ms,
                ],
            )
            .map_err(map_sqlite_err)?;
        report.listening_history_imported += changed;
    }

    Ok(())
}

fn import_legacy_last_track(
    tx: &rusqlite::Transaction<'_>,
    last_track_raw: &str,
    last_position_raw: Option<&str>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(parsed) = serde_json::from_str::<Value>(last_track_raw) else {
        return Ok(());
    };
    let Some(reciter_id_raw) = parsed.get("reciterId").and_then(Value::as_str).or_else(|| {
        parsed
            .get("reciter")
            .and_then(|r| r.get("id"))
            .and_then(Value::as_str)
    }) else {
        return Ok(());
    };
    let reciter_id = canonical_reciter_id(reciter_id_raw);
    if reciter_id != reciter_id_raw {
        report.reciter_merges_applied += 1;
    }
    let surah_opt = parsed.get("surahId").and_then(|v| {
        v.as_u64()
            .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
    });
    let Some(surah_u64) = surah_opt.filter(|&s| (1..=114).contains(&s)) else {
        return Ok(());
    };
    let rewayat_id = parsed
        .get("rewayatId")
        .and_then(Value::as_str)
        .unwrap_or("");
    let pos_sec = last_position_raw
        .and_then(|s| s.trim().trim_matches('"').parse::<f64>().ok())
        .unwrap_or(0.0);
    let pos_ms = seconds_or_ms_to_ms(pos_sec);
    let dur_ms = parsed
        .get("duration")
        .and_then(Value::as_f64)
        .map(seconds_or_ms_to_ms)
        .unwrap_or(0);
    let id = format!("{reciter_id}:{rewayat_id}:{surah_u64}");
    let changed = tx
        .execute(
            "INSERT OR IGNORE INTO listening_history (
                id, reciter_id, rewayat_id, surah_number, position_ms, duration_ms,
                is_user_upload, user_recitation_id, title_override, artist_override,
                play_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, 0, NULL, NULL, NULL, 1, ?7)",
            params![
                &id,
                reciter_id,
                rewayat_id,
                surah_u64 as i64,
                pos_ms,
                dur_ms,
                migrated_at_ms,
            ],
        )
        .map_err(map_sqlite_err)?;
    report.listening_history_imported += changed;
    Ok(())
}

/// Imports favorite reciters from EITHER authoritative `player-favorite-reciters-storage`
/// (Zustand v0 object `{favoriteReciterIds, favoriteReciters}`) OR legacy pre-Zustand
/// `favoriteReciters` JSON array + `favoriteRecitersTimestamps`, applying `RECITER_MERGES`.
fn import_favorite_reciters_any_format(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    raw_timestamps: Option<&str>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let fallback_timestamps: HashMap<String, i64> = raw_timestamps
        .and_then(|s| serde_json::from_str::<HashMap<String, i64>>(s).ok())
        .unwrap_or_default();

    let mut entries: Vec<(String, i64)> = Vec::new();
    let mut seen_raw = HashSet::new();

    if let Some(obj) = state.as_object() {
        let fav_map = obj.get("favoriteReciters").and_then(Value::as_object);
        if let Some(ids) = obj.get("favoriteReciterIds").and_then(Value::as_array) {
            for item in ids {
                let Some(rid) = item
                    .as_str()
                    .or_else(|| item.get("id").and_then(Value::as_str))
                else {
                    report.skipped_invalid += 1;
                    continue;
                };
                if rid.trim().is_empty() {
                    report.skipped_invalid += 1;
                    continue;
                }
                let ts = fav_map
                    .and_then(|m| m.get(rid))
                    .and_then(|rec| rec.get("favoritedAt"))
                    .and_then(Value::as_i64)
                    .or_else(|| fallback_timestamps.get(rid).copied())
                    .map(normalize_timestamp_ms)
                    .unwrap_or(migrated_at_ms);
                seen_raw.insert(rid.to_owned());
                entries.push((rid.to_owned(), ts));
            }
        }
        // Defensive: also include any reciter present in `favoriteReciters` object not listed in `favoriteReciterIds`
        if let Some(m) = fav_map {
            for (rid, rec) in m {
                if rid.trim().is_empty() || seen_raw.contains(rid) {
                    continue;
                }
                let ts = rec
                    .get("favoritedAt")
                    .and_then(Value::as_i64)
                    .or_else(|| fallback_timestamps.get(rid).copied())
                    .map(normalize_timestamp_ms)
                    .unwrap_or(migrated_at_ms);
                entries.push((rid.clone(), ts));
            }
        }
    } else if let Some(arr) = state.as_array() {
        for item in arr {
            let Some(rid) = item
                .as_str()
                .or_else(|| item.get("id").and_then(Value::as_str))
            else {
                report.skipped_invalid += 1;
                continue;
            };
            if rid.trim().is_empty() {
                report.skipped_invalid += 1;
                continue;
            }
            let ts = fallback_timestamps
                .get(rid)
                .copied()
                .map(normalize_timestamp_ms)
                .unwrap_or(migrated_at_ms);
            entries.push((rid.to_owned(), ts));
        }
    } else {
        report.skipped_invalid += 1;
        return Ok(());
    }

    for (raw_id, created_at_ms) in entries {
        let canonical = canonical_reciter_id(&raw_id);
        if canonical != raw_id {
            report.reciter_merges_applied += 1;
        }
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
                 VALUES (?1, NULL, ?2)",
                params![canonical, created_at_ms],
            )
            .map_err(map_sqlite_err)?;
        report.favorite_reciters_imported += changed;
    }

    Ok(())
}

fn import_loved_tracks_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let Some(tracks) = state.get("tracks").and_then(Value::as_array) else {
        return Ok(());
    };

    for track in tracks {
        let reciter_id_raw = track.get("reciterId").and_then(Value::as_str).unwrap_or("");
        let reciter_id = canonical_reciter_id(reciter_id_raw);
        if reciter_id != reciter_id_raw {
            report.reciter_merges_applied += 1;
        }
        let rewayat_id = track.get("rewayatId").and_then(Value::as_str).unwrap_or("");
        let upload_id = track
            .get("userRecitationId")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty());
        let surah_opt = track.get("surahId").and_then(|v| {
            v.as_u64()
                .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
        });

        let surah_u64 = match surah_opt {
            Some(s) if (1..=114).contains(&s) => s,
            _ if upload_id.is_some() => 0,
            _ => {
                report.skipped_invalid += 1;
                continue;
            }
        };

        let ts_ms = track
            .get("timestamp")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms)
            .unwrap_or(migrated_at_ms);
        let id = if let Some(uid) = upload_id {
            format!("fav-upload:{uid}")
        } else {
            format!("fav-surah:{surah_u64}:{reciter_id}:{rewayat_id}")
        };
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO favorite_surahs (
                    id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    &id,
                    surah_u64 as i64,
                    reciter_id,
                    rewayat_id,
                    upload_id,
                    ts_ms,
                ],
            )
            .map_err(map_sqlite_err)?;
        report.favorite_surahs_imported += changed;
    }
    Ok(())
}

fn import_downloads_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    documents_dir: Option<&Path>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    if let Some(downloads) = state.get("downloads").and_then(Value::as_array) {
        for dl in downloads {
            let Some(reciter_id_raw) = dl.get("reciterId").and_then(Value::as_str) else {
                report.skipped_invalid += 1;
                continue;
            };
            let surah_opt = dl.get("surahId").and_then(|v| {
                v.as_u64()
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
            });
            let Some(surah_u64) = surah_opt.filter(|&s| (1..=114).contains(&s)) else {
                report.skipped_invalid += 1;
                continue;
            };

            let reciter_id = canonical_reciter_id(reciter_id_raw);
            if reciter_id != reciter_id_raw {
                report.reciter_merges_applied += 1;
            }
            let rewayat_id = dl.get("rewayatId").and_then(Value::as_str).unwrap_or("");
            // Extract basename from legacy absolute file:// or /.../Documents/ paths,
            // preserving original on-disk filename (NEVER renaming MP3 files!).
            let raw_file_path = dl.get("filePath").and_then(Value::as_str).unwrap_or("");
            let mut file_basename = extract_basename(raw_file_path).to_owned();

            let mut file_size = dl
                .get("fileSize")
                .and_then(Value::as_i64)
                .unwrap_or(0)
                .max(0);

            // Recompute fileSize == 0 from on-disk `<documents_dir>/<basename>` or `<padded3>_*.mp3`
            if file_size == 0
                && let Some(dir) = documents_dir
                && let Some((found_name, found_bytes)) = resolve_downloaded_mp3_on_disk(
                    dir,
                    &file_basename,
                    surah_u64 as u16,
                    reciter_id_raw,
                    reciter_id,
                    rewayat_id,
                )
            {
                if file_basename.is_empty() {
                    file_basename = found_name;
                }
                if found_bytes > 0 {
                    file_size = i64::try_from(found_bytes).unwrap_or(i64::MAX);
                    report.download_sizes_recomputed += 1;
                }
            }

            let download_date = dl
                .get("downloadDate")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(migrated_at_ms);
            let status = dl
                .get("status")
                .and_then(Value::as_str)
                .and_then(DownloadStatus::parse)
                .unwrap_or(DownloadStatus::Completed);

            if status == DownloadStatus::Completed {
                tx.execute(
                    "INSERT OR IGNORE INTO downloaded_surahs (
                        reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![
                        reciter_id,
                        rewayat_id,
                        surah_u64 as i64,
                        &file_basename,
                        file_size,
                        download_date,
                    ],
                )
                .map_err(map_sqlite_err)?;
            }

            let pack_id = format!("audio:{reciter_id}:{rewayat_id}:{surah_u64:03}");
            let meta = serde_json::json!({
                "reciter_id": reciter_id,
                "rewayat_id": rewayat_id,
                "surah_number": surah_u64,
            })
            .to_string();

            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO offline_downloads (
                        pack_id, kind, status, bytes_downloaded, total_bytes,
                        local_path, sha256, metadata_json, error_message,
                        created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, NULL, ?7, NULL, ?8, ?8)",
                    params![
                        &pack_id,
                        DownloadPackKind::AudioSurah.as_str(),
                        status.as_str(),
                        if status == DownloadStatus::Completed {
                            file_size
                        } else {
                            0
                        },
                        file_size,
                        if file_basename.is_empty() {
                            None
                        } else {
                            Some(file_basename.as_str())
                        },
                        &meta,
                        download_date,
                    ],
                )
                .map_err(map_sqlite_err)?;
            report.downloads_imported += changed;
        }
    }

    // Legacy `downloads-store.playlists` fallback (if any pre-SQLite playlists remain)
    if let Some(legacy_playlists) = state.get("playlists").and_then(Value::as_array) {
        for pl in legacy_playlists {
            let Some(pid) = pl
                .get("id")
                .and_then(Value::as_str)
                .filter(|s| !s.is_empty())
            else {
                continue;
            };
            let name = pl
                .get("name")
                .and_then(Value::as_str)
                .unwrap_or("Imported Playlist");
            let desc = pl.get("description").and_then(Value::as_str);
            let color = pl.get("color").and_then(Value::as_str).unwrap_or("#10B981");
            let created = pl
                .get("createdAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(migrated_at_ms);
            let updated = pl
                .get("updatedAt")
                .and_then(Value::as_i64)
                .map(normalize_timestamp_ms)
                .unwrap_or(created);
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlists (id, name, description, color, created_at_ms, updated_at_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    params![pid, name, desc, color, created, updated],
                )
                .map_err(map_sqlite_err)?;
            report.playlists_imported += changed;
        }
    }

    Ok(())
}

fn resolve_downloaded_mp3_on_disk(
    documents_dir: &Path,
    basename: &str,
    surah_number: u16,
    raw_reciter_id: &str,
    canonical_reciter_id: &str,
    rewayat_id: &str,
) -> Option<(String, u64)> {
    if !basename.is_empty() {
        let direct = documents_dir.join(basename);
        if let Ok(meta) = std::fs::metadata(&direct)
            && meta.is_file()
        {
            return Some((basename.to_owned(), meta.len()));
        }
    }

    let padded = format!("{surah_number:03}");
    let san_raw = sanitize_download_id(raw_reciter_id);
    let san_can = sanitize_download_id(canonical_reciter_id);
    let san_rw = sanitize_download_id(rewayat_id);

    let mut candidates = Vec::new();
    if !san_rw.is_empty() {
        candidates.push(format!("{padded}_{san_raw}_{san_rw}.mp3"));
        if san_can != san_raw {
            candidates.push(format!("{padded}_{san_can}_{san_rw}.mp3"));
        }
    }
    candidates.push(format!("{padded}_{san_raw}.mp3"));
    if san_can != san_raw {
        candidates.push(format!("{padded}_{san_can}.mp3"));
    }

    for name in candidates {
        let p = documents_dir.join(&name);
        if let Ok(meta) = std::fs::metadata(&p)
            && meta.is_file()
        {
            return Some((name, meta.len()));
        }
    }

    // Fallback scan for `<padded3>_*.mp3` containing sanitized reciter id
    let prefix = format!("{padded}_");
    if let Ok(entries) = std::fs::read_dir(documents_dir) {
        for entry in entries.flatten() {
            let p = entry.path();
            if !p.is_file() {
                continue;
            }
            if let Some(name) = entry.file_name().to_str()
                && name.starts_with(&prefix)
                && name.ends_with(".mp3")
                && ((!san_raw.is_empty() && name.contains(&san_raw))
                    || (!san_can.is_empty() && name.contains(&san_can)))
                && let Ok(meta) = entry.metadata()
            {
                return Some((name.to_owned(), meta.len()));
            }
        }
    }
    None
}

fn sanitize_download_id(raw: &str) -> String {
    raw.chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '_' || *c == '-')
        .collect()
}

fn import_tafseer_store_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let selected = match state.get("selectedTafseerId") {
        Some(Value::Null) | None if version < 3 => Some(Value::String("169".to_owned())),
        Some(v) => Some(v.clone()),
        None => None,
    };
    if let Some(sel) = selected {
        let encoded = serde_json::to_string(&sel).unwrap_or_else(|_| "\"169\"".to_owned());
        let changed =
            insert_pref_if_absent(tx, "tafseer.selectedTafseerId", &encoded, migrated_at_ms)?;
        report.preferences_imported += changed;
    }
    Ok(())
}

fn import_khatmah_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(parsed) = serde_json::from_str::<Value>(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let Some(id) = parsed.get("id").and_then(Value::as_str) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    let started_iso = parsed
        .get("startedAt")
        .and_then(Value::as_str)
        .unwrap_or("");
    let start_date_ymd = if started_iso.len() >= 10
        && started_iso.is_char_boundary(10)
        && parse_ymd(&started_iso[..10]).is_ok()
    {
        started_iso[..10].to_owned()
    } else {
        epoch_ms_to_local_ymd(tx, migrated_at_ms)?
    };
    let completed_count = parsed
        .get("surahsCompleted")
        .and_then(Value::as_array)
        .map_or(0usize, Vec::len);
    let est_page = (((completed_count.min(114) * 604) / 114) as i64).clamp(1, 604);
    let completed_at_ms = parsed
        .get("completedAt")
        .and_then(Value::as_str)
        .map(|_| migrated_at_ms);

    let changed = tx
        .execute(
            "INSERT OR IGNORE INTO khatmah_plans (
                id, title, start_page, end_page, current_page, target_days,
                start_date_ymd, completed_at_ms, is_active, rewayah,
                reminder_time, created_at_ms, updated_at_ms
             ) VALUES (?1, 'Migrated Khatmah', 1, 604, ?2, 30, ?3, ?4, 1, 'hafs', NULL, ?5, ?5)",
            params![
                id,
                est_page,
                &start_date_ymd,
                completed_at_ms,
                migrated_at_ms
            ],
        )
        .map_err(map_sqlite_err)?;
    report.khatmah_plans_imported += changed;

    if let Some(surahs) = parsed.get("surahsCompleted") {
        let encoded = serde_json::to_string(surahs).unwrap_or_else(|_| "[]".to_owned());
        report.preferences_imported += insert_pref_if_absent(
            tx,
            "khatmah.legacy_surahs_completed",
            &encoded,
            migrated_at_ms,
        )?;
    }

    Ok(())
}

/// The text that finds a `SearchHistoryItem` (`MushafSearchView.tsx`) again: native history rows
/// are put back in the search field. A verse is named by its Hafs location (the label of a verse
/// searched in another rewayah carries that rewayah's number), anything else by its label.
fn mushaf_search_history_query(item: &Value) -> String {
    let surah = item.get("surahId").and_then(Value::as_u64);
    let verse = item.get("verse").and_then(Value::as_u64);
    if let Some(anchor) = item.get("anchor").and_then(Value::as_str) {
        let mut parts = anchor.split(':');
        if let (Some(s), Some(a)) = (parts.next(), parts.next()) {
            return format!("{s}:{a}");
        }
    } else if let (Some(s), Some(a)) = (surah, verse) {
        return format!("{s}:{a}");
    }
    item.get("label")
        .and_then(Value::as_str)
        .map(|label| label.trim().to_owned())
        .unwrap_or_default()
}

fn import_mushaf_search_history_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(items) = serde_json::from_str::<Vec<Value>>(raw) else {
        report.skipped_invalid += 1;
        return Ok(());
    };
    for (idx, item) in items.iter().take(10).enumerate() {
        let query = match item {
            Value::String(s) => s.trim().to_owned(),
            other => mushaf_search_history_query(other),
        };
        if query.is_empty() {
            report.skipped_invalid += 1;
            continue;
        }
        let ts = item
            .get("timestamp")
            .and_then(Value::as_i64)
            .filter(|&t| t > 0)
            .map_or_else(
                || migrated_at_ms.saturating_sub(idx as i64),
                normalize_timestamp_ms,
            );
        let payload = item.is_object().then(|| item.to_string());
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO search_history (scope, query, query_norm, payload_json, updated_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![
                    MUSHAF_SEARCH_HISTORY_SCOPE,
                    &query,
                    query.to_lowercase(),
                    payload,
                    ts
                ],
            )
            .map_err(map_sqlite_err)?;
        report.search_history_imported += changed;
    }
    report.preferences_imported +=
        insert_pref_if_absent(tx, "mushaf-search-history", raw, migrated_at_ms)?;
    Ok(())
}

fn import_recent_searches_json(
    tx: &rusqlite::Transaction<'_>,
    raw: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    let Ok(parsed) = serde_json::from_str::<Value>(raw) else {
        return Ok(());
    };
    let (remapped_val, changed_merge) = remap_merged_reciter_value(&parsed);
    if changed_merge {
        report.reciter_merges_applied += 1;
    }
    let Some(arr) = remapped_val.as_array() else {
        return Ok(());
    };
    // Skip legacy plain string[] format (`SearchView.tsx` clears legacy string[])
    if arr.iter().all(Value::is_string) {
        return Ok(());
    }

    for (idx, item) in arr.iter().take(10).enumerate() {
        let Some(kind_str) = item.get("type").and_then(Value::as_str) else {
            continue;
        };
        let Some(kind) = RecentSearchItemKind::parse(kind_str) else {
            continue;
        };
        let ts = item
            .get("timestamp")
            .and_then(Value::as_i64)
            .map(normalize_timestamp_ms)
            .unwrap_or_else(|| migrated_at_ms.saturating_sub(idx as i64));

        let (target_id, positions, display_label) = match kind {
            RecentSearchItemKind::Verse => {
                let Some(vk) = item.get("verseKey").and_then(Value::as_str) else {
                    continue;
                };
                let pos: Vec<u32> = item
                    .get("positions")
                    .and_then(Value::as_array)
                    .map(|a| {
                        a.iter()
                            .filter_map(Value::as_u64)
                            .filter_map(|n| u32::try_from(n).ok())
                            .collect()
                    })
                    .unwrap_or_default();
                (vk.to_owned(), pos, Some(vk.to_owned()))
            }
            RecentSearchItemKind::Surah | RecentSearchItemKind::Reciter => {
                let Some(inner) = item.get("item") else {
                    continue;
                };
                let id_str = inner
                    .get("id")
                    .and_then(|v| {
                        v.as_str()
                            .map(str::to_owned)
                            .or_else(|| v.as_u64().map(|n| n.to_string()))
                    })
                    .unwrap_or_default();
                if id_str.is_empty() {
                    continue;
                }
                let final_id = if kind == RecentSearchItemKind::Reciter {
                    canonical_reciter_id(&id_str).to_owned()
                } else {
                    id_str
                };
                let label = inner.get("name").and_then(Value::as_str).map(str::to_owned);
                (final_id, Vec::new(), label)
            }
        };

        let recent_item = RecentSearchItem {
            kind,
            target_id: target_id.clone(),
            positions,
            display_label,
            payload_json: Some(item.to_string()),
            timestamp_ms: ts,
        };
        let query_key = format!("{}:{}", kind.as_str(), target_id);
        let query_norm = query_key.to_lowercase();
        let encoded = serde_json::to_string(&recent_item).unwrap_or_else(|_| "{}".to_owned());
        let changed = tx
            .execute(
                "INSERT OR IGNORE INTO search_history (scope, query, query_norm, payload_json, updated_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5)",
                params![RECENT_SEARCH_ITEMS_SCOPE, &query_key, &query_norm, &encoded, ts],
            )
            .map_err(map_sqlite_err)?;
        report.search_history_imported += changed;
    }

    let remapped_str = remapped_val.to_string();
    report.preferences_imported +=
        insert_pref_if_absent(tx, "recentSearches", &remapped_str, migrated_at_ms)?;
    Ok(())
}

fn import_mmkv_stores(
    tx: &rusqlite::Transaction<'_>,
    mmkv_values: &BTreeMap<String, BTreeMap<String, Value>>,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<()> {
    for (store_id, entries) in mmkv_values {
        // Explicitly skip rebuildable caches (`mushaf-layouts` & `mushaf-line-fits`)
        if SKIPPED_MMKV_CACHE_STORES.contains(&store_id.as_str()) {
            continue;
        }
        match store_id.as_str() {
            "i18n" => {
                // `language_preference` already imported with highest precedence above;
                // import any additional keys cleanly.
                for (k, v) in entries {
                    if k == "language_preference" {
                        continue;
                    }
                    let encoded = serde_json::to_string(v).unwrap_or_else(|_| "null".to_owned());
                    report.preferences_imported +=
                        insert_pref_if_absent(tx, &format!("i18n.{k}"), &encoded, migrated_at_ms)?;
                }
            }
            "tablet-sidebar" => {
                if let Some(collapsed) = entries.get("collapsed") {
                    let encoded =
                        serde_json::to_string(collapsed).unwrap_or_else(|_| "false".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "tablet-sidebar.collapsed",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "analytics" => {
                if let Some(device_id) = entries.get("device_id") {
                    let encoded =
                        serde_json::to_string(device_id).unwrap_or_else(|_| "\"\"".to_owned());
                    report.preferences_imported +=
                        insert_pref_if_absent(tx, "analytics.device_id", &encoded, migrated_at_ms)?;
                }
            }
            "analytics-aggregation" => {
                for (k, v) in entries {
                    if let Some(date_ymd) = k.strip_prefix("analytics:daily:") {
                        let parsed = match v {
                            Value::String(s) => {
                                serde_json::from_str::<Value>(s).unwrap_or_else(|_| v.clone())
                            }
                            other => other.clone(),
                        };
                        let (merged, changed) = remap_analytics_daily_reciters(&parsed);
                        if changed {
                            report.reciter_merges_applied += 1;
                        }
                        let encoded =
                            serde_json::to_string(&merged).unwrap_or_else(|_| "{}".to_owned());
                        report.preferences_imported +=
                            insert_pref_if_absent(tx, k, &encoded, migrated_at_ms)?;

                        // Project into native `analytics:daily:reading:<date>` & `analytics:daily:listening:<date>`
                        // keys consumed by `BayaanEngine::analytics_record_daily_{reading,listening}`.
                        if parse_ymd(date_ymd).is_ok()
                            && let Some(agg_obj) = merged.as_object()
                        {
                            if let Some(pages_read) = agg_obj
                                .get("pagesRead")
                                .and_then(|n| {
                                    n.as_u64().or_else(|| {
                                        n.as_f64()
                                            .filter(|f| f.is_finite() && *f >= 0.0)
                                            .map(|f| f.round() as u64)
                                    })
                                })
                                .filter(|&p| p > 0)
                            {
                                report.preferences_imported += insert_pref_if_absent(
                                    tx,
                                    &format!("analytics:daily:reading:{date_ymd}"),
                                    &pages_read.to_string(),
                                    migrated_at_ms,
                                )?;
                            }
                            if let Some(listening_ms) = agg_obj
                                .get("listeningMs")
                                .and_then(|n| {
                                    n.as_u64().or_else(|| {
                                        n.as_f64()
                                            .filter(|f| f.is_finite() && *f >= 0.0)
                                            .map(|f| f.round() as u64)
                                    })
                                })
                                .filter(|&ms| ms > 0)
                            {
                                report.preferences_imported += insert_pref_if_absent(
                                    tx,
                                    &format!("analytics:daily:listening:{date_ymd}"),
                                    &listening_ms.to_string(),
                                    migrated_at_ms,
                                )?;
                            }
                        }
                    } else if k == "analytics:goal" || k == "analytics:khatmah:current" {
                        let encoded = match v {
                            Value::String(s) => s.clone(),
                            other => other.to_string(),
                        };
                        report.preferences_imported +=
                            insert_pref_if_absent(tx, k, &encoded, migrated_at_ms)?;
                    }
                }
            }
            "mushaf-session" => {
                for (k, v) in entries {
                    let encoded = serde_json::to_string(v).unwrap_or_else(|_| "null".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        &format!("mushaf_session.{k}"),
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
                // Seed `reading_progress` from `mushaf-session.lastReadPage` if not already set
                if let Some(page_num) = entries
                    .get("lastReadPage")
                    .and_then(|v| v.as_u64().or_else(|| v.as_f64().map(|f| f.round() as u64)))
                    .filter(|&p| (1..=610).contains(&p))
                {
                    let changed = tx
                        .execute(
                            "INSERT OR IGNORE INTO reading_progress (
                                id, last_page, last_verse_key, rewayah, scroll_offset,
                                pages_read_json, khatm_count, updated_at_ms
                             ) VALUES ('default', ?1, NULL, 'hafs', 0.0, ?2, 0, ?3)",
                            params![page_num as i64, format!("[{page_num}]"), migrated_at_ms,],
                        )
                        .map_err(map_sqlite_err)?;
                    report.reading_progress_imported += changed;
                }
            }
            "timing-set-rewayah" => {
                // Non-destructively merge into the single canonical JSON map under
                // `timing-set-rewayah` (`REWAYAH_MEMORY_STORAGE_ID`) read by
                // `BayaanEngine::hydrate_timing_numbering_service`, while preserving per-key
                // `timing_set_rewayah.<id>` records for backwards compatibility.
                let mut merged_map: BTreeMap<String, String> = tx
                    .query_row(
                        "SELECT value_json FROM user_preferences WHERE key = 'timing-set-rewayah'",
                        [],
                        |row| row.get::<_, String>(0),
                    )
                    .optional()
                    .map_err(map_sqlite_err)?
                    .and_then(|raw| serde_json::from_str::<BTreeMap<String, String>>(&raw).ok())
                    .unwrap_or_default();
                let mut map_changed = false;
                for (rewayat_id, v) in entries {
                    if let Some(slug) = v.as_str() {
                        let canonical = migrate_persisted_rewayah_id(slug);
                        let encoded = serde_json::to_string(canonical)
                            .unwrap_or_else(|_| "\"hafs\"".to_owned());
                        report.preferences_imported += insert_pref_if_absent(
                            tx,
                            &format!("timing_set_rewayah.{rewayat_id}"),
                            &encoded,
                            migrated_at_ms,
                        )?;
                        if !merged_map.contains_key(rewayat_id) {
                            merged_map.insert(rewayat_id.clone(), canonical.to_owned());
                            map_changed = true;
                        }
                    }
                }
                if map_changed
                    && !merged_map.is_empty()
                    && let Ok(map_json) = serde_json::to_string(&merged_map)
                {
                    tx.execute(
                        "INSERT INTO user_preferences (key, value_json, updated_at_ms)
                         VALUES ('timing-set-rewayah', ?1, ?2)
                         ON CONFLICT(key) DO UPDATE SET
                            value_json = excluded.value_json,
                            updated_at_ms = excluded.updated_at_ms",
                        params![&map_json, migrated_at_ms],
                    )
                    .map_err(map_sqlite_err)?;
                    report.preferences_imported += 1;
                }
            }
            _ => {
                for (k, v) in entries {
                    let encoded = serde_json::to_string(v).unwrap_or_else(|_| "null".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        &format!("mmkv.{store_id}.{k}"),
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
        }
    }
    Ok(())
}

// ── Widget State & App Group UserDefaults Drain ─────────────────────────────

fn compute_widget_drain_checksum(
    stage_name: &str,
    ios_json: Option<&str>,
    android_json: Option<&str>,
) -> String {
    fn canonical_drainable_subset(raw_opt: Option<&str>) -> String {
        let Some(raw) = raw_opt else {
            return String::new();
        };
        let Ok(Value::Object(map)) = serde_json::from_str::<Value>(raw) else {
            return String::new();
        };
        let mut filtered: BTreeMap<String, Value> = BTreeMap::new();
        for (k, v) in map {
            // Strictly hash only drained migration queues (ignoring `config.*` and mutable
            // ephemeral widget keys like `widgets.adhkarSession`, `widgets.playbackOverride`, etc.).
            if matches!(
                k.as_str(),
                "widgets.pendingTasbeeh" | "pendingTasbeeh" | "bayaanShareKey"
            ) {
                filtered.insert(k, v);
            }
        }
        serde_json::to_string(&filtered).unwrap_or_default()
    }
    sha256_hex(
        format!(
            "{stage_name}:{}:{}",
            canonical_drainable_subset(ios_json),
            canonical_drainable_subset(android_json),
        )
        .as_bytes(),
    )
}

fn tasbeeh_item_count(item: &Value) -> i64 {
    item.get("count")
        .and_then(Value::as_i64)
        .unwrap_or(0)
        .max(0)
}

/// What `current` holds beyond the items of an earlier state of the same queue that were already
/// applied. The widget only ever adds to the count of the last item or appends an item, and drops
/// the items of earlier days (`appendPending`); any other queue is a new one.
fn unapplied_pending_tasbeeh(applied: &[Value], current: Vec<Value>) -> Vec<Value> {
    let field = |item: &Value, key: &str| item.get(key).cloned().unwrap_or(Value::Null);
    let is_reset = |item: &Value| item.get("reset").and_then(Value::as_bool).unwrap_or(false);
    let days: Vec<Value> = current.iter().map(|item| field(item, "day")).collect();
    let applied: Vec<&Value> = applied
        .iter()
        .filter(|item| days.contains(&field(item, "day")))
        .collect();
    let Some(last) = applied.len().checked_sub(1) else {
        return current;
    };
    let continues = applied.len() <= current.len()
        && applied.iter().zip(&current).enumerate().all(|(i, (a, c))| {
            let (before, now) = (tasbeeh_item_count(a), tasbeeh_item_count(c));
            field(a, "dhikrId") == field(c, "dhikrId")
                && field(a, "day") == field(c, "day")
                && is_reset(a) == is_reset(c)
                && (now == before || (i == last && !is_reset(c) && now > before))
        });
    if !continues {
        return current;
    }
    let last_applied = tasbeeh_item_count(applied[last]);
    let mut rest = Vec::new();
    for (i, mut item) in current.into_iter().enumerate().skip(last) {
        if i == last {
            let more = tasbeeh_item_count(&item) - last_applied;
            if more == 0 {
                continue;
            }
            item["count"] = Value::from(more);
        }
        rest.push(item);
    }
    rest
}

fn drain_widget_and_app_group_json(
    tx: &rusqlite::Transaction<'_>,
    source_tag: &str,
    raw_json: &str,
    migrated_at_ms: i64,
    report: &mut RnV2FullMigrationReport,
) -> BayaanResult<WidgetPrefsDrainSummary> {
    let mut summary = WidgetPrefsDrainSummary::default();
    let Ok(parsed) = serde_json::from_str::<Value>(raw_json) else {
        report.skipped_invalid += 1;
        return Ok(summary);
    };
    let Some(map) = parsed.as_object() else {
        report.skipped_invalid += 1;
        return Ok(summary);
    };

    for (key, value) in map {
        // Android widget instance configs (`config.<appWidgetId>`) MUST be left untouched!
        if key.starts_with("config.") {
            summary.preserved_config_keys.push(key.clone());
            continue;
        }

        match key.as_str() {
            "widgets.pendingTasbeeh" | "pendingTasbeeh" => {
                let items = parse_json_array_or_stringified_array(value);
                // The taps are added to the counts, so remember in this same transaction which ones
                // were. If the app is killed before the live queue is cleared, the next run sees
                // the same queue again, perhaps with more taps at its end.
                let canonical_items = serde_json::to_string(&items).unwrap_or_default();
                let applied_key = format!("{APPLIED_TASBEEH_META_PREFIX}{source_tag}");
                let applied: Vec<Value> = read_user_meta(tx, &applied_key)?
                    .and_then(|raw| serde_json::from_str(&raw).ok())
                    .unwrap_or_default();
                // Marker of a queue applied by a build that kept only its fingerprint.
                let fingerprint_key = format!(
                    "migration_v2_pending_tasbeeh_applied:{source_tag}:{}",
                    sha256_hex(canonical_items.as_bytes())
                );
                let new_items = if read_user_meta(tx, &fingerprint_key)?.is_some() {
                    Vec::new()
                } else {
                    unapplied_pending_tasbeeh(&applied, items)
                };

                for item in new_items {
                    let Some(dhikr_id) = item
                        .get("dhikrId")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                    else {
                        report.skipped_invalid += 1;
                        continue;
                    };
                    let count = item
                        .get("count")
                        .and_then(Value::as_i64)
                        .unwrap_or(0)
                        .max(0);
                    let day_raw = item.get("day").and_then(Value::as_str).unwrap_or("");
                    let date_ymd = if parse_ymd(day_raw).is_ok() {
                        day_raw.trim().to_owned()
                    } else {
                        epoch_ms_to_local_ymd(tx, migrated_at_ms)?
                    };
                    let reset = item.get("reset").and_then(Value::as_bool).unwrap_or(false);

                    if reset {
                        tx.execute(
                            "INSERT INTO tasbih_daily_counts (
                                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                             ) VALUES (?1, ?2, ?3, 1, 0, ?4)
                             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                                count = excluded.count,
                                completed = CASE WHEN excluded.count >= target_count THEN 1 ELSE 0 END,
                                updated_at_ms = MAX(updated_at_ms, excluded.updated_at_ms)",
                            params![dhikr_id, &date_ymd, count, migrated_at_ms],
                        )
                        .map_err(map_sqlite_err)?;
                    } else {
                        tx.execute(
                            "INSERT INTO tasbih_daily_counts (
                                dhikr_key, date_ymd, count, target_count, completed, updated_at_ms
                             ) VALUES (?1, ?2, ?3, 1, 0, ?4)
                             ON CONFLICT(dhikr_key, date_ymd) DO UPDATE SET
                                count = count + excluded.count,
                                completed = CASE WHEN count + excluded.count >= target_count THEN 1 ELSE completed END,
                                updated_at_ms = MAX(updated_at_ms, excluded.updated_at_ms)",
                            params![dhikr_id, &date_ymd, count, migrated_at_ms],
                        )
                        .map_err(map_sqlite_err)?;
                    }
                    summary.pending_tasbeeh_applied += 1;
                    report.widget_pending_tasbeeh_drained += 1;
                }
                write_user_meta(tx, &applied_key, &canonical_items)?;
                summary.drained_keys.push(key.clone());
            }
            "widgets.adhkarSession" | "adhkarSession" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.adhkarSession",
                        &encoded,
                        migrated_at_ms,
                    )?;
                    summary.adhkar_session_preserved = true;
                    summary.drained_keys.push(key.clone());
                }
            }
            "widgets.artworkRequests" | "artworkRequests" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.artworkRequests",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.commandsHandledThrough" | "commandsHandledThrough" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.commandsHandledThrough",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.adhkarPlaybackOverride" | "adhkarPlaybackOverride" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.adhkarPlaybackOverride",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.playbackOverride" | "playbackOverride" => {
                let encoded = value_to_canonical_json_string(value);
                if !encoded.is_empty() && encoded != "null" {
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.playbackOverride",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "widgets.commandQueue" | "commandQueue" => {
                let cmds = parse_json_array_or_stringified_array(value);
                let fresh: Vec<Value> = cmds
                    .into_iter()
                    .filter(|c| {
                        if migrated_at_ms <= 0 {
                            return true;
                        }
                        let enq = c
                            .get("enqueuedAt")
                            .and_then(|v| {
                                v.as_i64().or_else(|| v.as_f64().map(|f| f.round() as i64))
                            })
                            .map(normalize_timestamp_ms)
                            .unwrap_or(0);
                        migrated_at_ms.saturating_sub(enq) <= COMMAND_QUEUE_FRESH_TTL_MS
                    })
                    .collect();
                if !fresh.is_empty() {
                    let encoded = serde_json::to_string(&fresh).unwrap_or_else(|_| "[]".to_owned());
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "widgets.commandQueue",
                        &encoded,
                        migrated_at_ms,
                    )?;
                }
            }
            "bayaanShareKey" => {
                let raw_str = value_to_canonical_json_string(value);
                if !raw_str.is_empty() && raw_str != "null" {
                    if let Ok(handoff) = parse_share_extension_payload(&raw_str, None)
                        && !handoff.audio_files.is_empty()
                    {
                        let files_json = serde_json::to_string(&handoff.audio_files)
                            .unwrap_or_else(|_| "[]".to_owned());
                        let id = format!(
                            "migrated-share-{}",
                            &sha256_hex(files_json.as_bytes())[..16]
                        );
                        let changed = tx
                            .execute(
                                "INSERT OR IGNORE INTO share_extension_handoffs (
                                    id, nonce, app_group_id, defaults_key, redirect_type,
                                    files_json, skipped_non_audio_count, received_at_ms, processed_at_ms
                                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, NULL)",
                                params![
                                    &id,
                                    handoff.nonce.as_deref(),
                                    &handoff.app_group_id,
                                    &handoff.defaults_key,
                                    handoff.redirect_type.as_deref(),
                                    &files_json,
                                    i64::try_from(handoff.skipped_non_audio_count).unwrap_or(0),
                                    migrated_at_ms,
                                ],
                            )
                            .map_err(map_sqlite_err)?;
                        report.share_handoffs_imported += changed;
                        summary.share_handoffs_imported += changed;
                    }
                    report.preferences_imported += insert_pref_if_absent(
                        tx,
                        "app_group:bayaanShareKey",
                        &raw_str,
                        migrated_at_ms,
                    )?;
                    summary.drained_keys.push(key.clone());
                }
            }
            // `pendingEvents` stays in the live queue: the widget sync sends each event once, when
            // analytics is ready and the user has consented.
            _ => {}
        }
    }

    Ok(summary)
}

// ── Store Normalizers & Language/Consent Resolvers ──────────────────────────

fn resolve_authoritative_language_preference(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> Option<String> {
    if let Some(ref explicit) = bundle.language_preference
        && !explicit.trim().is_empty()
    {
        return Some(clean_lang_token(explicit));
    }
    if let Some(mmkv_lang) = mmkv_get_string(&bundle.mmkv_values, "i18n", "language_preference")
        && !mmkv_lang.trim().is_empty()
    {
        return Some(clean_lang_token(&mmkv_lang));
    }
    if let Some(kv_mmkv) = kv
        .get("i18n.language_preference")
        .or_else(|| kv.get("mmkv:i18n:language_preference"))
        && !kv_mmkv.trim().is_empty()
    {
        return Some(clean_lang_token(kv_mmkv));
    }
    if let Some(legacy_lang) = kv.get("app-language")
        && !legacy_lang.trim().is_empty()
    {
        return Some(clean_lang_token(legacy_lang));
    }
    if let Some(ref i18n_json) = bundle.i18n_util_prefs_json
        && let Ok(parsed) = serde_json::from_str::<Value>(i18n_json)
        && let Some(obj) = parsed.as_object()
    {
        for k in ["language_preference", "app_language", "language", "locale"] {
            if let Some(val) = obj.get(k).and_then(Value::as_str)
                && !val.trim().is_empty()
            {
                return Some(clean_lang_token(val));
            }
        }
    }
    None
}

fn clean_lang_token(raw: &str) -> String {
    if let Ok(Value::String(s)) = serde_json::from_str::<Value>(raw) {
        s.trim().to_owned()
    } else {
        raw.trim().trim_matches('"').to_owned()
    }
}

fn is_analytics_consent_granted(kv: &BTreeMap<String, String>) -> bool {
    let Some(raw) = kv.get("analytics-consent-store") else {
        return true;
    };
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        return true;
    };
    state
        .get("analyticsEnabled")
        .and_then(Value::as_bool)
        .unwrap_or(true)
}

fn normalize_adhkar_settings_json(raw: &str) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let Some(mut obj) = state.as_object().cloned() else {
        return raw.to_owned();
    };
    if version < 1 && !obj.contains_key("readingAidsByLanguage") {
        let mut en = Map::new();
        for key in ["showTranslation", "showTransliteration"] {
            if let Some(v) = obj.remove(key) {
                en.insert(key.to_owned(), v);
            }
        }
        if !en.is_empty() {
            let mut by_lang = Map::new();
            by_lang.insert("en".to_owned(), Value::Object(en));
            obj.insert("readingAidsByLanguage".to_owned(), Value::Object(by_lang));
        }
    }
    serde_json::json!({ "state": obj, "version": 1 }).to_string()
}

fn normalize_ambient_store_json(raw: &str) -> String {
    let Ok((state, _)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let Some(mut obj) = state.as_object().cloned() else {
        return raw.to_owned();
    };
    // RN never saves whether ambient sound was on, and always starts with it off; the sound it
    // saves is only the last one picked, even after "None". The native mixer reads a saved sound
    // as switched on, so only the volume carries over.
    obj.remove("isEnabled");
    obj.remove("selectedSound");
    obj.insert("currentSound".to_owned(), Value::Null);
    serde_json::json!({ "state": obj, "version": 0 }).to_string()
}

/// Normalizes a legacy RN `adhkar-session-v1` JSON payload (`SavedSession` from
/// `services/adhkar/playback/sessionPersistence.ts` or legacy v1 queue format) into
/// Bayaan 4.0's `AdhkarPlaybackSessionModel`-compatible JSON so `AdhkarSharedStore.swift`
/// decodes it cleanly and delegates validation/refresh to `engine.adhkarRestoreSession(...)`.
fn normalize_adhkar_session_json(raw: &str, fallback_now_ms: i64) -> String {
    let Ok(Value::Object(obj)) = serde_json::from_str::<Value>(raw) else {
        return raw.to_owned();
    };

    // Pass through payloads already matching native `AdhkarPlaybackSessionModel`.
    if obj.contains_key("status")
        && obj.contains_key("error")
        && obj.contains_key("trackToken")
        && obj.contains_key("positionSec")
        && obj.contains_key("lastActiveAtMs")
        && obj.get("items").and_then(Value::as_array).is_some()
    {
        return raw.to_owned();
    }

    let Some(list_id) = obj
        .get("listId")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
    else {
        return raw.to_owned();
    };
    let list_title = obj
        .get("listTitle")
        .and_then(Value::as_str)
        .unwrap_or("")
        .to_owned();
    let mode = match obj
        .get("mode")
        .and_then(Value::as_str)
        .map(|s| s.trim().to_ascii_lowercase())
        .as_deref()
    {
        Some("single") => "single",
        _ => "all",
    };
    let loop_single = obj
        .get("loopSingle")
        .or_else(|| obj.get("loop"))
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let position_sec = obj
        .get("positionSec")
        .and_then(Value::as_f64)
        .filter(|v| v.is_finite() && *v >= 0.0)
        .unwrap_or(0.0);
    let duration_sec = obj
        .get("durationSec")
        .and_then(Value::as_f64)
        .filter(|v| v.is_finite() && *v >= 0.0);
    let last_active_at_ms = obj
        .get("lastActiveAtMs")
        .or_else(|| obj.get("lastActiveAt"))
        .or_else(|| obj.get("savedAt"))
        .and_then(|v| v.as_i64().or_else(|| v.as_f64().map(|f| f.round() as i64)))
        .map(normalize_timestamp_ms)
        .unwrap_or(fallback_now_ms);

    let mut normalized_items: Vec<Value> = Vec::new();
    if let Some(raw_items) = obj.get("items").and_then(Value::as_array) {
        for (i, item) in raw_items.iter().enumerate() {
            let dhikr_id = item
                .as_str()
                .or_else(|| {
                    item.get("dhikrId")
                        .or_else(|| item.get("id"))
                        .and_then(Value::as_str)
                })
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let Some(did) = dhikr_id else {
                continue;
            };
            let cat_id = item.get("categoryId").and_then(Value::as_str).unwrap_or("");
            let audio_file = item.get("audioFile").and_then(Value::as_str);
            let remote_url = item.get("remoteUrl").and_then(Value::as_str);
            let playable = item
                .get("playable")
                .and_then(Value::as_bool)
                .unwrap_or(true);
            let repeat_count = item
                .get("repeatCount")
                .and_then(Value::as_u64)
                .unwrap_or(1)
                .clamp(1, u64::from(u16::MAX));
            let preview = item.get("preview").and_then(Value::as_str).unwrap_or("");
            normalized_items.push(serde_json::json!({
                "index": i as u32,
                "dhikrId": did,
                "categoryId": cat_id,
                "audioFile": audio_file,
                "remoteUrl": remote_url,
                "playable": playable,
                "repeatCount": repeat_count,
                "preview": preview,
            }));
        }
    } else if let Some(dhikr_id) = obj
        .get("dhikrId")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|s| !s.is_empty())
    {
        normalized_items.push(serde_json::json!({
            "index": 0u32,
            "dhikrId": dhikr_id,
            "categoryId": "",
            "audioFile": Value::Null,
            "remoteUrl": Value::Null,
            "playable": true,
            "repeatCount": 1u16,
            "preview": "",
        }));
    }

    let raw_index = obj.get("index").and_then(Value::as_u64).unwrap_or(0) as usize;
    let index = if normalized_items.is_empty() {
        0u32
    } else {
        raw_index.min(normalized_items.len().saturating_sub(1)) as u32
    };

    let mut out = Map::new();
    out.insert("listId".to_owned(), Value::String(list_id.to_owned()));
    out.insert("listTitle".to_owned(), Value::String(list_title));
    out.insert("items".to_owned(), Value::Array(normalized_items));
    out.insert("index".to_owned(), serde_json::json!(index));
    out.insert("mode".to_owned(), Value::String(mode.to_owned()));
    out.insert("loopSingle".to_owned(), Value::Bool(loop_single));
    out.insert("status".to_owned(), Value::String("paused".to_owned()));
    out.insert("error".to_owned(), Value::Bool(false));
    out.insert("trackToken".to_owned(), serde_json::json!(1u64));
    out.insert("positionSec".to_owned(), serde_json::json!(position_sec));
    if let Some(dur) = duration_sec {
        out.insert("durationSec".to_owned(), serde_json::json!(dur));
    }
    out.insert(
        "lastActiveAtMs".to_owned(),
        serde_json::json!(last_active_at_ms),
    );
    Value::Object(out).to_string()
}

fn normalize_player_store_json(raw: &str, report: &mut RnV2FullMigrationReport) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let (remapped, changed) = remap_merged_reciter_value(&state);
    if changed {
        report.reciter_merges_applied += 1;
    }
    let Some(mut obj) = remapped.as_object().cloned() else {
        return remapped.to_string();
    };
    if let Some(settings) = obj.get_mut("settings").and_then(Value::as_object_mut) {
        settings.remove("sleepTimerInterval");
    }
    if let Some(playback) = obj.get_mut("playback").and_then(Value::as_object_mut) {
        playback.insert("state".to_owned(), Value::String("paused".to_owned()));
        playback.insert("buffering".to_owned(), Value::Bool(false));
    }
    serde_json::json!({ "state": obj, "version": version }).to_string()
}

/// One track of a saved RN queue (`types/audio.ts`) as a native `AudioTrack`, or `None` when
/// there is nothing left to play it from.
fn session_track(
    conn: &Connection,
    saved: &Value,
    text: &impl Fn(&Value, &str) -> Option<String>,
    stream_url: &impl Fn(&str, Option<&str>, u16) -> Option<String>,
) -> BayaanResult<Option<Value>> {
    let saved_url = text(saved, "url").unwrap_or_default();
    let reciter_id = text(saved, "reciterId");
    let mut rewayah_id = text(saved, "rewayatId");
    let surah = text(saved, "surahId")
        .and_then(|s| s.parse::<u16>().ok())
        .filter(|s| (1..=114).contains(s));
    let is_remote = |url: &str| url.starts_with("https://") || url.starts_with("http://");

    let (id, url, local_path) = if let Some(upload_id) = text(saved, "userRecitationId") {
        let upload: Option<(String, Option<String>)> = conn
            .query_row(
                "SELECT local_path, rewayah FROM user_uploads WHERE id = ?1",
                [&upload_id],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        let Some((file, rewayah)) = upload else {
            return Ok(None);
        };
        rewayah_id = rewayah;
        let id = format!("upload-{upload_id}");
        (id, format!("user-recitations/{file}"), Some(file))
    } else {
        let (Some(reciter), Some(surah)) = (reciter_id.as_deref(), surah) else {
            return Ok(None);
        };
        let rewayat = rewayah_id.as_deref();
        let downloaded: Option<String> = conn
            .query_row(
                "SELECT local_path FROM downloaded_surahs
                  WHERE reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3
                    AND local_path <> ''",
                params![reciter, rewayat.unwrap_or(""), i64::from(surah)],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;
        let without_query = |url: &str| url.split('?').next().unwrap_or_default().to_owned();
        let best = stream_url(reciter, rewayat, surah);
        let url = match best {
            // The same file, perhaps replaced since (`?v=`), or a saved local path, which is dead.
            Some(best)
                if !is_remote(&saved_url) || without_query(&best) == without_query(&saved_url) =>
            {
                best
            }
            _ if is_remote(&saved_url) => saved_url,
            _ => match downloaded.clone() {
                Some(file) => file,
                None => return Ok(None),
            },
        };
        let id = match rewayat {
            Some(rewayat) => format!("{reciter}-{rewayat}-{surah}"),
            None => format!("{reciter}:{surah}"),
        };
        (id, url, downloaded)
    };

    let mut track = serde_json::json!({
        "id": id,
        "source": "main",
        "title": text(saved, "title").unwrap_or_default(),
        "subtitle": "",
        "artist": text(saved, "artist").unwrap_or_default(),
        "url": url,
    });
    let duration_ms = saved
        .get("duration")
        .and_then(Value::as_f64)
        .map(seconds_or_ms_to_ms)
        .filter(|&ms| ms > 0);
    for (key, value) in [
        (
            "artworkUrl",
            text(saved, "artwork")
                .filter(|a| is_remote(a))
                .map(Value::from),
        ),
        ("durationMs", duration_ms.map(Value::from)),
        ("surah", surah.map(Value::from)),
        ("localPath", local_path.map(Value::from)),
        ("reciterId", reciter_id.map(Value::from)),
        ("rewayahId", rewayah_id.map(Value::from)),
    ] {
        if let Some(value) = value {
            track[key] = value;
        }
    }
    Ok(Some(track))
}

/// `player-store.settings.repeatMode` as the native player names it.
fn legacy_repeat_mode(player_store: &str) -> Option<&'static str> {
    let (state, _) = unwrap_zustand_state_with_version(player_store).ok()?;
    match state.get("settings")?.get("repeatMode")?.as_str()? {
        "track" => Some("one"),
        "queue" => Some("all"),
        _ => None,
    }
}

fn normalize_mushaf_player_store_json(raw: &str, report: &mut RnV2FullMigrationReport) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let (remapped, changed) = remap_merged_reciter_value(&state);
    if changed {
        report.reciter_merges_applied += 1;
    }
    let Some(mut obj) = remapped.as_object().cloned() else {
        return remapped.to_string();
    };
    if version < 1 {
        let (verse, range) = saved_repeat_counts_from_v0(&Value::Object(obj.clone()));
        obj.remove("verseRepeatCount");
        obj.remove("rangeRepeatCount");
        obj.insert("savedVerseRepeatCount".to_owned(), Value::from(verse));
        obj.insert("savedRangeRepeatCount".to_owned(), Value::from(range));
    }
    serde_json::json!({ "state": obj, "version": 1 }).to_string()
}

fn normalize_reciter_storage_json(raw: &str, report: &mut RnV2FullMigrationReport) -> String {
    let Ok((state, version)) = unwrap_zustand_state_with_version(raw) else {
        return raw.to_owned();
    };
    let Some(mut obj) = state.as_object().cloned() else {
        return raw.to_owned();
    };
    if version < 1
        && !obj.contains_key("defaultReciterId")
        && let Some(id_val) = obj.get("defaultReciter").and_then(|r| r.get("id")).cloned()
    {
        obj.insert("defaultReciterId".to_owned(), id_val);
        obj.remove("defaultReciter");
    }
    let (remapped, changed) = remap_merged_reciter_value(&Value::Object(obj));
    if changed {
        report.reciter_merges_applied += 1;
    }
    serde_json::json!({ "state": remapped, "version": 1 }).to_string()
}

fn remap_json_string_if_valid(raw: &str, report: &mut RnV2FullMigrationReport) -> String {
    let Ok(parsed) = serde_json::from_str::<Value>(raw) else {
        return remap_reciter_string(raw);
    };
    let (remapped, changed) = remap_merged_reciter_value(&parsed);
    if changed {
        report.reciter_merges_applied += 1;
        remapped.to_string()
    } else {
        raw.to_owned()
    }
}

fn mmkv_get_string(
    mmkv_values: &BTreeMap<String, BTreeMap<String, Value>>,
    store_id: &str,
    key: &str,
) -> Option<String> {
    mmkv_values.get(store_id)?.get(key).map(|v| match v {
        Value::String(s) => s.clone(),
        other => other.to_string(),
    })
}

fn parse_json_array_or_stringified_array(value: &Value) -> Vec<Value> {
    match value {
        Value::Array(arr) => arr.clone(),
        Value::String(s) => serde_json::from_str::<Vec<Value>>(s).unwrap_or_default(),
        _ => Vec::new(),
    }
}

fn value_to_canonical_json_string(value: &Value) -> String {
    match value {
        Value::String(s) => s.clone(),
        Value::Null => String::new(),
        other => other.to_string(),
    }
}

// ── Verification Expected Source Counter ────────────────────────────────────

#[derive(Debug, Default)]
struct ExpectedSourceCounts {
    bookmarks: usize,
    notes: usize,
    highlights: usize,
    playlists: usize,
    playlist_items: usize,
    favorite_adhkar: usize,
    tasbih_daily_counts: usize,
    custom_reciters: usize,
    user_uploads: usize,
    recitation_takes: usize,
    recitation_take_ayat: usize,
    recitation_word_results: usize,
    recitation_dismissed_flags: usize,
    timestamps_cached_surahs: usize,
    timestamps_ayahs: usize,
    tafaseer_editions: usize,
    tafaseer_verses: usize,
    translation_editions: usize,
    translation_verses: usize,
    favorite_reciters: usize,
    favorite_surahs: usize,
    listening_history: usize,
    downloaded_surahs: usize,
    khatmah_plans: usize,
}

impl ExpectedSourceCounts {
    fn by_category(&self) -> [(&'static str, usize); 24] {
        [
            ("bookmarks", self.bookmarks),
            ("notes", self.notes),
            ("highlights", self.highlights),
            ("playlists", self.playlists),
            ("playlist_items", self.playlist_items),
            ("favorite_adhkar", self.favorite_adhkar),
            ("tasbih_daily_counts", self.tasbih_daily_counts),
            ("custom_reciters", self.custom_reciters),
            ("user_uploads", self.user_uploads),
            ("recitation_takes", self.recitation_takes),
            ("recitation_take_ayat", self.recitation_take_ayat),
            ("recitation_word_results", self.recitation_word_results),
            (
                "recitation_dismissed_flags",
                self.recitation_dismissed_flags,
            ),
            ("timestamps_cached_surahs", self.timestamps_cached_surahs),
            ("timestamps_ayahs", self.timestamps_ayahs),
            ("tafaseer_editions", self.tafaseer_editions),
            ("tafaseer_verses", self.tafaseer_verses),
            ("translation_editions", self.translation_editions),
            ("translation_verses", self.translation_verses),
            ("favorite_reciters", self.favorite_reciters),
            ("favorite_surahs", self.favorite_surahs),
            ("listening_history", self.listening_history),
            ("downloaded_surahs", self.downloaded_surahs),
            ("khatmah_plans", self.khatmah_plans),
        ]
    }
}

fn compute_source_expected_counts(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> BayaanResult<ExpectedSourceCounts> {
    let mut exp = ExpectedSourceCounts::default();

    // 1. verse-annotations.db
    if let Some(ref p) = bundle.verse_annotations_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        let mut ignored = 0usize;
        let bms = read_legacy_annotations_bookmarks(&conn, &mut ignored)?;
        let unique_bm_keys: HashSet<&str> = bms.iter().map(|b| b.verse_key.as_str()).collect();
        exp.bookmarks = unique_bm_keys.len();

        let notes = read_legacy_annotations_notes(&conn, &mut ignored)?;
        exp.notes = notes.len();

        let hls = read_legacy_annotations_highlights(&conn, &mut ignored)?;
        let unique_hl_keys: HashSet<&str> = hls.iter().map(|h| h.verse_key.as_str()).collect();
        exp.highlights = unique_hl_keys.len();
    }

    // 2. playlists.db
    if let Some(ref p) = bundle.playlists_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        let mut valid_pids = HashSet::new();
        if table_exists(&conn, "user_playlists")? {
            let mut stmt = conn
                .prepare("SELECT id FROM user_playlists")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                let id = r.map_err(map_sqlite_err)?;
                if !id.trim().is_empty() {
                    valid_pids.insert(id);
                }
            }
            exp.playlists = valid_pids.len();
        }
        if table_exists(&conn, "playlist_items")? {
            let has_up = column_exists(&conn, "playlist_items", "user_recitation_id")?;
            let sql = if has_up {
                "SELECT playlist_id, surah_id, user_recitation_id FROM playlist_items"
            } else {
                "SELECT playlist_id, surah_id, NULL FROM playlist_items"
            };
            let mut stmt = conn.prepare(sql).map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, Option<String>>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            for r in rows {
                let (pid, s_str, up) = r.map_err(map_sqlite_err)?;
                let valid_surah = match s_str.trim().parse::<u16>() {
                    Ok(0) => up.is_some(),
                    Ok(n) => VerseKey::max_ayah_for_surah(n).is_ok(),
                    Err(_) => false,
                };
                if valid_surah && valid_pids.contains(&pid) {
                    exp.playlist_items += 1;
                }
            }
        }
    }

    // 3. adhkar.db + pendingTasbeeh keys
    //
    // A dhikr_counts row (or a tap without a day) is filed under a day that depends on the device
    // time zone, which may have changed since the import. So it only counts when no dated tap
    // names the same dhikr: the two may have become one row.
    let mut dated_taps: HashSet<(String, String)> = HashSet::new();
    let mut undated_ids: HashSet<String> = HashSet::new();
    if let Some(ref p) = bundle.adhkar_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        if table_exists(&conn, "dhikr_favorites")? {
            let mut stmt = conn
                .prepare("SELECT dhikr_id FROM dhikr_favorites")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                if !r.map_err(map_sqlite_err)?.trim().is_empty() {
                    exp.favorite_adhkar += 1;
                }
            }
        }
        if table_exists(&conn, "dhikr_counts")? {
            let mut stmt = conn
                .prepare("SELECT dhikr_id, count FROM dhikr_counts")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| Ok((r.get::<_, String>(0)?, r.get::<_, i64>(1)?)))
                .map_err(map_sqlite_err)?;
            for r in rows {
                let (dk, cnt) = r.map_err(map_sqlite_err)?;
                if !dk.trim().is_empty() && cnt >= 0 {
                    undated_ids.insert(dk);
                }
            }
        }
    }
    for widget_json in [
        bundle.app_group_defaults_json.as_deref(),
        bundle.widgets_prefs_json.as_deref(),
    ]
    .into_iter()
    .flatten()
    {
        if let Ok(Value::Object(map)) = serde_json::from_str::<Value>(widget_json) {
            for k in ["widgets.pendingTasbeeh", "pendingTasbeeh"] {
                if let Some(val) = map.get(k) {
                    for item in parse_json_array_or_stringified_array(val) {
                        if let Some(id) = item
                            .get("dhikrId")
                            .and_then(Value::as_str)
                            .map(str::trim)
                            .filter(|s| !s.is_empty())
                        {
                            let day_raw = item.get("day").and_then(Value::as_str).unwrap_or("");
                            if parse_ymd(day_raw).is_ok() {
                                dated_taps.insert((id.to_owned(), day_raw.trim().to_owned()));
                            } else {
                                undated_ids.insert(id.to_owned());
                            }
                        }
                    }
                }
            }
        }
    }
    undated_ids.retain(|id| !dated_taps.iter().any(|(dated, _)| dated == id));
    exp.tasbih_daily_counts = dated_taps.len() + undated_ids.len();

    // 4. uploads.db
    if let Some(ref p) = bundle.uploads_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        if table_exists(&conn, "custom_reciters")? {
            exp.custom_reciters = count_rows_where(&conn, "custom_reciters", "TRIM(id) <> ''")?;
        }
        if table_exists(&conn, "uploaded_recitations")? {
            exp.user_uploads = count_rows_where(
                &conn,
                "uploaded_recitations",
                "TRIM(id) <> '' AND TRIM(file_path) <> ''",
            )?;
        }
    }

    // 5. recitation-log.db
    if let Some(ref p) = bundle.recitation_log_db
        && p.is_file()
    {
        let conn = open_legacy_read_only(p)?;
        let mut take_ids = HashSet::new();
        if table_exists(&conn, "takes")? {
            let mut stmt = conn
                .prepare("SELECT id FROM takes")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                let id = r.map_err(map_sqlite_err)?;
                if !id.trim().is_empty() {
                    take_ids.insert(id);
                }
            }
            exp.recitation_takes = take_ids.len();
        }
        if table_exists(&conn, "take_ayat")? {
            let mut stmt = conn
                .prepare("SELECT take_id FROM take_ayat")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                if take_ids.contains(&r.map_err(map_sqlite_err)?) {
                    exp.recitation_take_ayat += 1;
                }
            }
        }
        if table_exists(&conn, "word_results")? {
            let mut stmt = conn
                .prepare("SELECT take_id FROM word_results")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |r| r.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            for r in rows {
                if take_ids.contains(&r.map_err(map_sqlite_err)?) {
                    exp.recitation_word_results += 1;
                }
            }
        }
        if table_exists(&conn, "dismissed_flags")? {
            exp.recitation_dismissed_flags =
                count_rows_where(&conn, "dismissed_flags", "TRIM(key) <> ''")?;
        }
    }

    // 6-8. Offline caches (strictly ignoring timestamps v3/v4!). One that cannot be read was
    // skipped by the import, so nothing is expected from it.
    let timestamps_db = bundle
        .timestamps_v5_db
        .as_deref()
        .filter(|p| p.is_file() && is_allowed_timestamps_v5_path(p));
    ((exp.timestamps_cached_surahs, exp.timestamps_ayahs), _) =
        read_cache_source(timestamps_db, |p| {
            let conn = open_legacy_read_only(p)?;
            if !table_exists(&conn, "cached_surahs")? {
                return Ok((0, 0));
            }
            const VALID_SURAH: &str = "TRIM(rewayat_id) <> '' AND surah_number BETWEEN 1 AND 114";
            let surahs = count_rows_where(&conn, "cached_surahs", VALID_SURAH)?;
            let ayahs = if table_exists(&conn, "ayah_timestamps")? {
                count_rows_where(
                    &conn,
                    "ayah_timestamps",
                    &format!(
                        "{VALID_SURAH} AND ayah_number >= 0
                         AND (rewayat_id, surah_number) IN
                             (SELECT rewayat_id, surah_number FROM cached_surahs)"
                    ),
                )?
            } else {
                0
            };
            Ok((surahs, ayahs))
        })?;

    let count_editions = |meta_table: &'static str, verse_table: &'static str| {
        move |p: &Path| {
            let conn = open_legacy_read_only(p)?;
            let count = |table: &str, valid: &str| {
                if table_exists(&conn, table)? {
                    count_rows_where(&conn, table, valid)
                } else {
                    Ok(0)
                }
            };
            Ok((
                count(meta_table, "TRIM(identifier) <> ''")?,
                count(
                    verse_table,
                    "TRIM(identifier) <> '' AND TRIM(verse_key) <> ''",
                )?,
            ))
        }
    };
    ((exp.tafaseer_editions, exp.tafaseer_verses), _) = read_cache_source(
        bundle.tafaseer_db.as_deref().filter(|p| p.is_file()),
        count_editions("tafseer_metadata", "tafaseer"),
    )?;
    ((exp.translation_editions, exp.translation_verses), _) = read_cache_source(
        bundle.translations_db.as_deref().filter(|p| p.is_file()),
        count_editions("translation_metadata", "translations"),
    )?;

    // 9. AsyncStorage / MMKV expected canonical counts
    if let Some(raw) = kv
        .get("player-favorite-reciters-storage")
        .or_else(|| kv.get("favoriteReciters"))
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
    {
        let mut unique_ids = HashSet::new();
        if let Some(obj) = state.as_object() {
            if let Some(ids) = obj.get("favoriteReciterIds").and_then(Value::as_array) {
                for item in ids {
                    if let Some(id) = item
                        .as_str()
                        .or_else(|| item.get("id").and_then(Value::as_str))
                        .filter(|s| !s.trim().is_empty())
                    {
                        unique_ids.insert(canonical_reciter_id(id).to_owned());
                    }
                }
            }
            if let Some(map) = obj.get("favoriteReciters").and_then(Value::as_object) {
                for id in map.keys().filter(|s| !s.trim().is_empty()) {
                    unique_ids.insert(canonical_reciter_id(id).to_owned());
                }
            }
        } else if let Some(arr) = state.as_array() {
            for item in arr {
                if let Some(id) = item
                    .as_str()
                    .or_else(|| item.get("id").and_then(Value::as_str))
                    .filter(|s| !s.trim().is_empty())
                {
                    unique_ids.insert(canonical_reciter_id(id).to_owned());
                }
            }
        }
        exp.favorite_reciters = unique_ids.len();
    }

    if let Some(raw) = kv.get("loved-tracks-store")
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
        && let Some(tracks) = state.get("tracks").and_then(Value::as_array)
    {
        let mut unique_keys = HashSet::new();
        for t in tracks {
            let rid =
                canonical_reciter_id(t.get("reciterId").and_then(Value::as_str).unwrap_or(""));
            let rw = t.get("rewayatId").and_then(Value::as_str).unwrap_or("");
            let up = t
                .get("userRecitationId")
                .and_then(Value::as_str)
                .map(str::trim)
                .filter(|s| !s.is_empty());
            let surah_opt = t.get("surahId").and_then(|v| {
                v.as_u64()
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
            });
            if let Some(uid) = up {
                unique_keys.insert(format!("up:{uid}"));
            } else if let Some(s) = surah_opt.filter(|&n| (1..=114).contains(&n)) {
                unique_keys.insert(format!("cat:{s}:{rid}:{rw}"));
            }
        }
        exp.favorite_surahs = unique_keys.len();
    }

    if let Some(raw) = kv.get("player-recently-played-storage")
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
        && let Some(tracks) = state.get("recentTracks").and_then(Value::as_array)
    {
        let mut unique_ids = HashSet::new();
        for t in tracks {
            let Some(rid_raw) = t
                .get("reciter")
                .and_then(|r| r.get("id"))
                .and_then(Value::as_str)
                .or_else(|| t.get("reciterId").and_then(Value::as_str))
            else {
                continue;
            };
            let rid = canonical_reciter_id(rid_raw);
            let rw = t.get("rewayatId").and_then(Value::as_str).unwrap_or("");
            let is_up = t
                .get("isUserUpload")
                .and_then(Value::as_bool)
                .unwrap_or(false);
            let up = t.get("userRecitationId").and_then(Value::as_str);
            let surah_opt = t
                .get("surah")
                .and_then(|s| s.get("id"))
                .and_then(Value::as_u64)
                .or_else(|| {
                    t.get("surahId").and_then(|v| {
                        v.as_u64()
                            .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
                    })
                });
            let surah_i = match surah_opt {
                Some(s) if (1..=114).contains(&s) => s as i64,
                _ if is_up => 0,
                _ => continue,
            };
            let id = match up {
                Some(uid) => format!("upload-{uid}"),
                None => format!("{rid}:{rw}:{surah_i}"),
            };
            unique_ids.insert(id);
        }
        exp.listening_history = unique_ids.len();
    }

    if let Some(raw) = kv.get("downloads-store")
        && let Ok((state, _)) = unwrap_zustand_state_with_version(raw)
        && let Some(dls) = state.get("downloads").and_then(Value::as_array)
    {
        let mut unique_dls = HashSet::new();
        for dl in dls {
            let Some(rid_raw) = dl.get("reciterId").and_then(Value::as_str) else {
                continue;
            };
            let surah_opt = dl.get("surahId").and_then(|v| {
                v.as_u64()
                    .or_else(|| v.as_str().and_then(|s| s.trim().parse::<u64>().ok()))
            });
            let Some(s) = surah_opt.filter(|&n| (1..=114).contains(&n)) else {
                continue;
            };
            let status = dl
                .get("status")
                .and_then(Value::as_str)
                .and_then(DownloadStatus::parse)
                .unwrap_or(DownloadStatus::Completed);
            if status == DownloadStatus::Completed {
                let rid = canonical_reciter_id(rid_raw);
                let rw = dl.get("rewayatId").and_then(Value::as_str).unwrap_or("");
                unique_dls.insert((rid.to_owned(), rw.to_owned(), s));
            }
        }
        exp.downloaded_surahs = unique_dls.len();
    }

    let khatmah_raw = bundle
        .khatmah_json
        .clone()
        .or_else(|| {
            mmkv_get_string(
                &bundle.mmkv_values,
                "analytics-aggregation",
                "analytics:khatmah:current",
            )
        })
        .or_else(|| kv.get("analytics:khatmah:current").cloned());
    if let Some(raw) = khatmah_raw
        && let Ok(parsed) = serde_json::from_str::<Value>(&raw)
        && parsed.get("id").and_then(Value::as_str).is_some()
    {
        exp.khatmah_plans = 1;
    }

    Ok(exp)
}

// ── Low-Level Utilities & Pure-Rust SHA-256 ─────────────────────────────────

fn check_cancel(cancel: Option<&AtomicBool>) -> BayaanResult<()> {
    if let Some(flag) = cancel
        && flag.load(Ordering::SeqCst)
    {
        return Err(BayaanError::Cancelled);
    }
    Ok(())
}

fn is_allowed_timestamps_v5_path(path: &Path) -> bool {
    let Some(name) = path.file_name().and_then(|n| n.to_str()) else {
        return false;
    };
    let lower = name.to_ascii_lowercase();
    if lower.contains("timestamps_v3") || lower.contains("timestamps_v4") {
        return false;
    }
    !matches!(
        classify_legacy_sqlite_db(name),
        LegacySqliteDbClass::RetiredLegacy | LegacySqliteDbClass::BundledReadOnly
    )
}

fn count_table_rows(conn: &Connection, table: &str) -> BayaanResult<usize> {
    count_rows_where(conn, table, "1")
}

fn count_rows_where(conn: &Connection, table: &str, condition: &str) -> BayaanResult<usize> {
    let sql = format!("SELECT COUNT(*) FROM \"{table}\" WHERE {condition}");
    let count: i64 = conn
        .query_row(&sql, [], |r| r.get(0))
        .map_err(map_sqlite_err)?;
    Ok(usize::try_from(count.max(0)).unwrap_or(0))
}

fn file_input_checksum(tag: &str, path: &Path) -> BayaanResult<String> {
    // Read in pieces: these databases can be larger than the memory the app may take.
    let mut hasher = Sha256::new();
    std::fs::File::open(path)
        .and_then(|mut file| std::io::copy(&mut file, &mut hasher))
        .map_err(|e| BayaanError::IoError {
            message: format!("failed to read legacy source '{}': {e}", path.display()),
        })?;
    let file_hash = hasher.finish_hex();
    Ok(sha256_hex(format!("{tag}:{file_hash}").as_bytes()))
}

fn compute_kv_mmkv_stage_checksum(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> String {
    let mut buf = String::from("kv_mmkv:");
    for (k, v) in kv {
        buf.push_str(k);
        buf.push('=');
        buf.push_str(v);
        buf.push(';');
    }
    for (store, entries) in &bundle.mmkv_values {
        if SKIPPED_MMKV_CACHE_STORES.contains(&store.as_str()) {
            continue;
        }
        buf.push_str("mmkv:");
        buf.push_str(store);
        buf.push(':');
        for (k, v) in entries {
            buf.push_str(k);
            buf.push('=');
            buf.push_str(&v.to_string());
            buf.push(',');
        }
        buf.push(';');
    }
    for (k, v) in &bundle.extra_preferences {
        buf.push_str("extra:");
        buf.push_str(k);
        buf.push('=');
        buf.push_str(v);
        buf.push(';');
    }
    if let Some(ref lang) = bundle.language_preference {
        buf.push_str("lang:");
        buf.push_str(lang);
        buf.push(';');
    }
    if let Some(ref i18n_prefs) = bundle.i18n_util_prefs_json {
        buf.push_str("i18n_util:");
        buf.push_str(i18n_prefs);
        buf.push(';');
    }
    // The system locales and the documents path are left out: they change by themselves, and the
    // legacy data has not changed when they do.
    sha256_hex(buf.as_bytes())
}

fn compute_finalize_checksum(
    bundle: &RnV2MigrationBundle,
    kv: &BTreeMap<String, String>,
) -> String {
    let mut parts = String::from("finalize:");
    for p in [
        bundle.verse_annotations_db.as_deref(),
        bundle.playlists_db.as_deref(),
        bundle.adhkar_db.as_deref(),
        bundle.uploads_db.as_deref(),
        bundle.recitation_log_db.as_deref(),
        bundle.timestamps_v5_db.as_deref(),
        bundle.tafaseer_db.as_deref(),
        bundle.translations_db.as_deref(),
        bundle.android_rk_storage_db.as_deref(),
    ]
    .into_iter()
    .flatten()
    {
        parts.push_str(&p.to_string_lossy());
        parts.push(';');
    }
    parts.push_str(&format!(
        "kv={};mmkv={};extra={};ag={};wp={}",
        kv.len(),
        bundle.mmkv_values.len(),
        bundle.extra_preferences.len(),
        bundle.app_group_defaults_json.is_some(),
        bundle.widgets_prefs_json.is_some(),
    ));
    sha256_hex(parts.as_bytes())
}

fn report_row_sum(r: &RnV2FullMigrationReport) -> usize {
    r.bookmarks_imported
        + r.notes_imported
        + r.highlights_imported
        + r.playlists_imported
        + r.playlist_items_imported
        + r.reading_progress_imported
        + r.listening_history_imported
        + r.favorite_reciters_imported
        + r.favorite_surahs_imported
        + r.favorite_adhkar_imported
        + r.tasbih_counts_imported
        + r.khatmah_plans_imported
        + r.custom_reciters_imported
        + r.user_uploads_imported
        + r.downloads_imported
        + r.preferences_imported
        + r.recitation_takes_imported
        + r.recitation_take_ayat_imported
        + r.recitation_word_results_imported
        + r.recitation_dismissed_flags_imported
        + r.timestamps_cached_surahs_imported
        + r.timestamps_ayahs_imported
        + r.tafaseer_editions_imported
        + r.tafaseer_verses_imported
        + r.translation_editions_imported
        + r.translation_verses_imported
        + r.search_history_imported
        + r.share_handoffs_imported
        + r.widget_pending_tasbeeh_drained
        + r.widget_pending_events_drained
}

fn extract_basename(path: &str) -> &str {
    let trimmed = path.trim();
    trimmed
        .rsplit(['/', '\\'])
        .find(|seg| !seg.is_empty())
        .unwrap_or(trimmed)
}

fn is_surah_mp3_filename(name: &str) -> bool {
    let bytes = name.as_bytes();
    bytes.len() > 8
        && bytes[0].is_ascii_digit()
        && bytes[1].is_ascii_digit()
        && bytes[2].is_ascii_digit()
        && bytes[3] == b'_'
        && name.ends_with(".mp3")
}

fn is_qcf_v4_font_filename(name: &str) -> bool {
    let Some(rest) = name.strip_prefix('p') else {
        return false;
    };
    let Some(num_str) = rest.strip_suffix("-v4.ttf") else {
        return false;
    };
    num_str.parse::<u16>().is_ok_and(|p| (1..=604).contains(&p))
}

fn is_legacy_qcf_v2_font_filename(name: &str) -> bool {
    let Some(rest) = name.strip_prefix("QCF2") else {
        return false;
    };
    let num_part = rest
        .strip_suffix(".ttf.download")
        .or_else(|| rest.strip_suffix(".ttf"));
    matches!(
        num_part,
        Some(s) if s.len() == 3 && s.bytes().all(|b| b.is_ascii_digit())
    )
}

fn collect_onnx_files(dir: &Path, out: &mut BTreeSet<PathBuf>) {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return;
    };
    for entry in entries.flatten() {
        let p = entry.path();
        if p.is_dir() {
            collect_onnx_files(&p, out);
        } else if p.is_file()
            && p.extension()
                .and_then(|e| e.to_str())
                .is_some_and(|e| e.eq_ignore_ascii_case("onnx"))
        {
            out.insert(p);
        }
    }
}

fn normalize_timestamp_ms(raw: i64) -> i64 {
    if raw <= 0 {
        0
    } else if raw < 10_000_000_000 {
        raw.saturating_mul(1000)
    } else {
        raw
    }
}

fn seconds_or_ms_to_ms(raw: f64) -> i64 {
    if raw <= 0.0 || !raw.is_finite() {
        return 0;
    }
    // RN track player stores duration in seconds (< 86,400s for any surah)
    if raw < 86_400.0 {
        (raw * 1000.0).round() as i64
    } else {
        raw.round() as i64
    }
}

/// Converts `player-recently-played-storage` `progress` to elapsed milliseconds.
///
/// In `origin/develop` (`recentlyPlayedStore.ts`), `progress` is a fraction in `[0.0, 1.0]`
/// of `duration` (seconds): `elapsed_ms = round(progress * duration_ms)`.
/// Values `> 1.0` are treated as legacy seconds/ms for backward compatibility.
fn recently_played_progress_to_ms(raw_progress: f64, duration_ms: i64) -> i64 {
    if !raw_progress.is_finite() || raw_progress <= 0.0 {
        return 0;
    }
    if raw_progress <= 1.0 && duration_ms > 0 {
        ((raw_progress * duration_ms as f64).round() as i64).clamp(0, duration_ms)
    } else {
        seconds_or_ms_to_ms(raw_progress)
    }
}

/// Pure-Rust FIPS 180-4 SHA-256 hex digest (zero `unsafe`, zero extra crate deps).
pub fn sha256_hex(data: &[u8]) -> String {
    let mut hasher = Sha256::new();
    hasher.update(data);
    hasher.finish_hex()
}

const SHA256_K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

/// SHA-256 over input that arrives in pieces.
struct Sha256 {
    state: [u32; 8],
    block: [u8; 64],
    filled: usize,
    len: u64,
}

impl Sha256 {
    const fn new() -> Self {
        Self {
            state: [
                0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab,
                0x5be0cd19,
            ],
            block: [0; 64],
            filled: 0,
            len: 0,
        }
    }

    fn update(&mut self, mut data: &[u8]) {
        self.len = self.len.wrapping_add(data.len() as u64);
        while !data.is_empty() {
            let take = data.len().min(64 - self.filled);
            self.block[self.filled..self.filled + take].copy_from_slice(&data[..take]);
            self.filled += take;
            data = &data[take..];
            if self.filled == 64 {
                sha256_compress(&mut self.state, &self.block);
                self.filled = 0;
            }
        }
    }

    fn finish_hex(mut self) -> String {
        let bit_len = self.len.wrapping_mul(8);
        self.update(&[0x80]);
        while self.filled != 56 {
            self.update(&[0]);
        }
        self.update(&bit_len.to_be_bytes());

        const HEX: &[u8; 16] = b"0123456789abcdef";
        let mut out = String::with_capacity(64);
        for word in self.state {
            for byte in word.to_be_bytes() {
                out.push(HEX[(byte >> 4) as usize] as char);
                out.push(HEX[(byte & 0x0f) as usize] as char);
            }
        }
        out
    }
}

impl std::io::Write for Sha256 {
    fn write(&mut self, data: &[u8]) -> std::io::Result<usize> {
        self.update(data);
        Ok(data.len())
    }

    fn flush(&mut self) -> std::io::Result<()> {
        Ok(())
    }
}

fn sha256_compress(h: &mut [u32; 8], chunk: &[u8; 64]) {
    let mut w = [0u32; 64];
    for (i, word) in w.iter_mut().enumerate().take(16) {
        let off = i * 4;
        *word = u32::from_be_bytes([chunk[off], chunk[off + 1], chunk[off + 2], chunk[off + 3]]);
    }
    for i in 16..64 {
        let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ (w[i - 15] >> 3);
        let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16]
            .wrapping_add(s0)
            .wrapping_add(w[i - 7])
            .wrapping_add(s1);
    }

    let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = *h;
    for i in 0..64 {
        let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
        let ch = (e & f) ^ ((!e) & g);
        let t1 = hh
            .wrapping_add(s1)
            .wrapping_add(ch)
            .wrapping_add(SHA256_K[i])
            .wrapping_add(w[i]);
        let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
        let maj = (a & b) ^ (a & c) ^ (b & c);
        let t2 = s0.wrapping_add(maj);

        hh = g;
        g = f;
        f = e;
        e = d.wrapping_add(t1);
        d = c;
        c = b;
        b = a;
        a = t1.wrapping_add(t2);
    }

    h[0] = h[0].wrapping_add(a);
    h[1] = h[1].wrapping_add(b);
    h[2] = h[2].wrapping_add(c);
    h[3] = h[3].wrapping_add(d);
    h[4] = h[4].wrapping_add(e);
    h[5] = h[5].wrapping_add(f);
    h[6] = h[6].wrapping_add(g);
    h[7] = h[7].wrapping_add(hh);
}
