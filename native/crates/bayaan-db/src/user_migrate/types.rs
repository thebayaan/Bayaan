//! Migration stages, progress and journal entries, and the public bundle, report,
//! verification and migrated-row types.

use super::*;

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
    pub(super) fn for_step(
        stage: MigrationStage,
        completed_stages: u32,
        total_stages: u32,
    ) -> Self {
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
