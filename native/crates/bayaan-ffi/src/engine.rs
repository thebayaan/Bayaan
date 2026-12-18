//! Production UniFFI [`BayaanEngine`] facade wrapping all Bayaan Rust core crates:
//! `bayaan-quran`, `bayaan-i18n`, `bayaan-db`, `bayaan-content`, `bayaan-mushaf`,
//! `bayaan-audio`, `bayaan-hifz`, and `bayaan-models`.
//!
//! Thread-safe (`Send + Sync + 'static`), panic-free (`#![deny(clippy::unwrap_used)]`),
//! zero-`unsafe`, and exported directly to Kotlin (`com.bayaan.core.ffi.BayaanEngine`) and
//! Swift (`BayaanFFI.BayaanEngine`).
//!
//! # Strict Acyclic Lock Hierarchy (`FFI_SPEC.md` §1.4)
//!
//! Never hold two top-level engine locks simultaneously EXCEPT in these strictly acyclic orders:
//! 1. `mushaf` (read) -> `locales` (read)
//! 2. `wbw` (read) -> `locales` (read) -> `wbw_overlay_dir` (read)
//! 3. `adhkar` (read) -> `user_db` (internal conn mutex / WAL read pool)
//! 4. `reciters` (read) -> `user_db` (internal conn mutex / WAL read pool)
//! 5. `tafseer_chapters` — **REMOVED** in M1 by O(N) per-chapter SQLite `UPSERT`
//!    (`TafseerEngine::save_tafseer_chapter`).
//! 6. `timestamps` & `reciters` — snapshot `ts_ids` and **DROP `timestamps` lock BEFORE**
//!    acquiring `reciters` write lock (never nest `timestamps` and `reciters`).
//! 7. `audio` (`UnifiedAudioState`), `timing_numbering` (`TimingNumberingService`), &
//!    `FfiHifzEngine::active` — NEVER acquire `audio` or `timing_numbering` while holding
//!    `FfiHifzEngine::active`, and NEVER nest `audio` and `timing_numbering`. Inside
//!    `BayaanEngine`, lazy `ensure_timestamps()` MUST finish before locking `audio` or
//!    `timing_numbering`; `reciters` (read) MUST be dropped before locking either;
//!    `lookup_local_raw_timings` / `lookup_local_mushaf_timings` then acquires at most
//!    `timestamps_cache` (read), `rn_sqlite_dir` (read), or `timestamps` (read) in the acyclic
//!    direction `audio | timing_numbering -> timestamps_cache | rn_sqlite_dir | timestamps`
//!    (never reverse). `user_db` writes (e.g. `timing-set-rewayah`) happen AFTER dropping
//!    `timing_numbering`.
//! 8. `observer` (`RwLock<Option<Arc<dyn BayaanEngineObserver>>>`) — clone the `Arc` under the
//!    read lock and **DROP `observer` (and ALL other engine locks)** BEFORE invoking
//!    `observer.on_engine_event(event)`.
//! 9. Lazy `ensure_*` helpers ALWAYS check `is_some()` under read lock, **DROP the read lock**,
//!    perform filesystem/SQLite opens with ZERO engine locks held, then briefly take the write
//!    lock to install the opened handle (deduplicating concurrent races cleanly). Writable study
//!    DBs (`translations`, `tafseer`) serialize cold-launch open + bundled import through
//!    dedicated single-flight init mutexes (`translations_init -> translations`,
//!    `tafseer_init -> tafseer`).

#![allow(deprecated)]

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, MutexGuard, RwLock, RwLockReadGuard, RwLockWriteGuard};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_audio::{
    AdhkarItemSpec, CARPLAY_PLAYBACK_SPEED_PRESETS, CanonicalRewayah, DEFAULT_PLAYBACK_SPEED,
    MAX_PLAYBACK_SPEED, MIN_PLAYBACK_SPEED, MushafAyahTiming, MushafPlaybackConfig,
    MushafPlayerEffect, MushafVerseEndpoint, PLAYBACK_SPEED_PRESETS, REWAYAH_MEMORY_STORAGE_ID,
    RawAyahTimestamp, RepeatStudioConfig, SLEEP_TIMER_OPTION_TOLERANCE_MINUTES,
    SLEEP_TIMER_PRESET_MINUTES, SleepTimer, SurahNumberingCacheKey, SurahNumberingInput,
    TimingNumbering, TimingNumberingMode, TimingNumberingService, TimingSetClass,
    UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition, WordTimingSegment,
    binary_search_word, build_hafs_word_audio_url, decide_surah_numbering,
    format_playback_verse_label, is_in_basmala_intro, parse_raw_timestamps_json,
    parse_unbounded_verse_key, resolve_track_rewayah, selected_sleep_timer_option,
    surah_has_basmala_intro,
};
use bayaan_content::{
    AVAILABLE_TAFASEER, AdhkarEngine, DownloadCoordinator, PROTECTED_CACHE_ENTRIES,
    QcfFontCacheVariant, QcfFontManager, RECITER_MERGES, ReciterCatalog, ReciterFilter,
    SYSTEM_PLAYLISTS, TILAWA_SECOND_LOOK_SPEC, TILAWA_V0_MODEL_SPEC, TILAWA_V0_REFERENCE_SPEC,
    TILAWA_V1_MODEL_SPEC, TILAWA_V1_REFERENCE_SPEC, TILAWA_V3_FULL_MODEL_SPEC,
    TILAWA_V3_LITE_MODEL_SPEC, TILAWA_V5_REFERENCE_SPEC, TILAWA_V5_VERIFIER_SPEC,
    TafseerEditionMeta, TafseerEngine, TafseerVerseInput, TranslationEditionMeta,
    TranslationEngine, TranslationVerseInput, build_reciters_api_page_url,
    build_surah_audio_url as content_build_surah_audio_url, canonical_reciter_id,
    catalog_api_sync_plan, catalog_has_newer_version, catalog_poll_plan, commit_staged_qcf_font,
    default_active_tafseer, default_active_translations, direction_for_language,
    is_qcf_page_ready_on_disk, parse_backend_killswitch_http_response,
    parse_catalog_version_poll_decision, parse_reciters_api_next_page, part_staging_path,
    pending_recommended_downloads, plan_legacy_qcf_cleanup, plan_qcf_font_batch,
    plan_qcf_font_download, plan_surah_download, plan_tafseer_chapter_download,
    plan_tilawa_asset_download, plan_tilawa_v1_bundle, plan_tilawa_v5_bundle,
    plan_translation_download, qcf_font_path_for_page as content_qcf_font_path_for_page,
    qcf_v4_cdn_url, qcf_v4_relative_path, recommended_content_for_language, sweep_legacy_qcf_fonts,
    timestamps_cdn_url, wbw_word_audio_url,
};
use bayaan_db::{
    CATALOG_LAST_SEEN_VERSION_KEY, DownloadedSurah, IrabDb, LocalTimestampCacheDb, RawAyahTiming,
    RnAnnotationsDb, RnV2MigrationBundle, SearchDb, TIMESTAMP_DATA_VERSION,
    TIMESTAMPS_CACHE_DB_FILENAME, TimestampsDb, UserDb, WbwDb, WordStudyDb, clear_rn_readonly_pool,
    get_rn_downloaded_tafseer, get_rn_downloaded_translation, list_rn_downloaded_editions,
    rn_readonly_pool_open_count,
};
use bayaan_i18n::{LocaleStore, all_language_configs, format_number};
use bayaan_models::{
    AdhkarDailyEntry, AdhkarDailySummary, AdhkarTimeWindow, AudioSourceKind, AudioTrack,
    BayaanError, Bookmark, DownloadCommitAction, DownloadKind, DownloadPlan, DownloadRetryDecision,
    DownloadSpec, DownloadState, DownloadStatus, GharibEntry, IrabPassage, IrabWord, LanguageCode,
    LockScreenMetadata, MushafRenderer, MushafScript, NumberingSystem, OrphanSweepPlan, PageLayout,
    PlaybackState, PlayerCommand, RasmNote, ReadingThemeDef, RecitationAnalyticsSummary,
    RecitationAyahHistoryRow, RecitationShownFlag, RecitationStyle, RecitationTakeRecord,
    RecitationTakeSummary, RecitationWordResult, RewayahId, SearchHit, SearchQuery,
    SimilarVerseGroup, SimilarVerseMatch, SurahMeta, TextDirection, VerseHighlight, VerseKey,
    VerseNote, WbwWord, WordStudySource, all_reading_themes, all_verse_highlight_colors,
};
use bayaan_mushaf::reader::BoundedRewayahUnitsCache;
use bayaan_mushaf::{
    ALLAH_NAME_HIGHLIGHT_OPTIONS, AllahNameColor, AutoScrollConfig, BoundedQcfLayoutCache,
    MemoryTier, MushafEngine, MushafEvictionReport, PageMetrics, QcfLayoutCacheKey, QcfPagesIndex,
    TajweedConfig, all_rewayah_taxonomy, allah_name_color_hex, analyze_text_tajweed,
    digital_khatt_metrics, find_allah_name_spans, hit_test_qcf_placed_lines,
    layout_qcf_page_from_ttf_bytes, layout_qcf_page_from_ttf_file, prefetch_pages,
    project_surah_verses_with_units, resolve_renderer_for_rewayah, resolve_rewayah_taxonomy,
    word_contains_allah_name,
};
use bayaan_quran::{
    RewayahVerseUnits, all_rewayat, all_surahs, default_script_for_rewayah,
    is_tajweed_allowed_for_rewayah, juz_anchor, page_bounds, page_for_verse,
    parse_navigation_command, parse_navigation_command_for_script, rewayah_meta, surah,
};

use crate::assets::{
    ResolvedAssetPaths, import_bundled_tafaseer, import_bundled_translations,
    load_adhkar_from_paths, load_bundled_fallback_reciters_from_paths, load_mushaf_fonts_from_dir,
    load_reciters_from_paths, open_mushaf_from_paths,
};
use crate::audio_types::{
    FfiAudioQueueSnapshot, FfiEntryAyahRange, FfiLocalTimestampsStatus, FfiMappedAyahTiming,
    FfiPlaybackSpeedPresets, FfiRawAyahTiming, FfiRepeatStudioRequest, FfiRepeatStudioSnapshot,
    FfiResolvedTrackRewayah, FfiSleepTimerPresets, FfiSurahTimingMapping, FfiTimingNumberingMode,
    FfiTimingSetClass, FfiTrackedPositionResult, FfiWordTimingSegment,
};
use crate::content_types::{
    FfiAdhkarAudioRef, FfiAdhkarSearchResults, FfiAdhkarSuperCategory, FfiCatalogApiSyncPlan,
    FfiCatalogKillswitchResult, FfiCatalogPollPlan, FfiCatalogReciter,
    FfiCatalogVersionPollDecision, FfiReciterCollectionKind, FfiRecommendedContent,
    FfiSuperCategoryAdhkar, FfiSuperCategoryDailyProgress, FfiSystemPlaylistSpec,
    FfiTafseerCatalogEntry, FfiTasbihProgress, FfiTasbihStats, FfiTranslationCatalogEntry,
    FfiTranslationSearchHit, FfiVerseTafseer, FfiVerseTranslation,
};
use crate::engine_helpers::{
    APP_SETTINGS_PREF_KEY, LEGACY_APPEARANCE_MODE_PREF_KEY, MUSHAF_SESSION_PREF_KEY,
    SEARCH_HISTORY_MAX_ITEMS, adhkar_default_tasbeeh_targets, apply_settings_patch,
    build_car_snapshot, build_home_feed, compute_storage_breakdown, default_reading_aids_for_lang,
    extract_home_adhkar_categories, hydrate_canonical_settings_from_migrated_prefs,
    load_reading_aids_for_lang, parse_tafseer_chapter_or_compact,
    parse_tafseer_chapter_pages_or_compact, resolve_tafseer_meta, save_reading_aids_patch_for_lang,
    sort_surahs_into_sections,
};
use crate::m8_m9_types::FfiWidgetSnapshotOptions;
use crate::mushaf_native_ffi::{
    FfiIrabBookInfo, FfiIrabBookPassages, FfiMushafPlaybackRequest, FfiPageThemeZebraEntry,
    FfiQcfCacheStats, FfiQcfLegacyCleanupPlan, FfiQcfLegacyCleanupReport, FfiQcfPage,
    FfiQcfPlacedLine, FfiQcfTypefaceInsertResult, FfiQcfWordHit, FfiQuranRoot, FfiQuranRootLemma,
    FfiRnBookmark, FfiRnEditionMeta, FfiRnHighlightEntry, FfiRnNote, FfiRnTafseerText,
    FfiRnTranslationText, FfiRootSearchHits, FfiSharedPhraseGroup, FfiWordReadingSlot,
    FfiWordStudyBooksTab, FfiWordStudyWordsTab,
};
use crate::mushaf_types::{
    FfiAllahNameHighlightOption, FfiAllahNameSpan, FfiAutoScrollPlan, FfiBasmalaMarker,
    FfiLineAllahNameSpans, FfiLineTajweedSpans, FfiMushafTapHit, FfiPageDecorations,
    FfiPageRewayahDiffs, FfiPageSpread, FfiReadingPageProjection, FfiReadingSurahProjection,
    FfiRendererPageBundle, FfiRendererResolution, FfiRendererShapedPageBundle,
    FfiRewayahTaxonomyEntry, FfiShapedPage, FfiTajweedRuleMeta, FfiTajweedSpan, FfiUnitKey,
    FfiVerseHighlightColorSpec, FfiVerseUnit, FfiVerseUnitSelection,
    canonical_tajweed_rule_definitions, convert_tajweed_spans,
};
use crate::types::{
    BayaanEngineConfig, BayaanEngineObserver, FfiAdhkarItemSpec, FfiAmbientSoundId,
    FfiAndroidMigrationPaths, FfiAppSettingsPatch, FfiAppSettingsSnapshot, FfiAssetLoadReport,
    FfiAudioEffect, FfiAudioTransition, FfiAyahTheme, FfiAyahTiming, FfiCacheStats,
    FfiCancellationToken, FfiCarSnapshot, FfiEngineEvent, FfiHomeFeed, FfiIosMigrationPaths,
    FfiLanguageConfig, FfiLocalTimeContext, FfiMemoryEvictionReport, FfiMemoryTier,
    FfiMushafSessionState, FfiNavigationCommand, FfiPageBounds, FfiPageGeometry,
    FfiReadingAidsPatch, FfiReadingAidsSettings, FfiReadingProgress, FfiRemoteCapabilities,
    FfiRewayahMeta, FfiSituationalSurahPrompt, FfiSleepTimerMode, FfiStorageBreakdown,
    FfiStoragePaths, FfiSurahListSection, FfiSurahSortMode, FfiTilawaAssetManifest,
    FfiTimestampMeta, FfiTranslationParam, FfiUnifiedAudioTransition, FfiUserDataDomain,
    FfiV2MigrationReport, FfiWidgetSnapshot, FfiWordHit,
};
use crate::user_v2_types::{
    FfiCustomReciter, FfiDownloadPackKind, FfiDownloadPackRecord, FfiDownloadStatus,
    FfiDownloadStorageSummary, FfiFavoriteDhikr, FfiFavoriteReciter, FfiFavoriteSurah,
    FfiHighlightColor, FfiKhatmahDailyLog, FfiKhatmahPlan, FfiKhatmahPlanSummary,
    FfiListeningHistoryEntry, FfiMigrationJournalEntry, FfiMigrationVerificationReport,
    FfiPlaylistTrack, FfiPreferenceEntry, FfiReadingStats, FfiRnV2FullMigrationReport,
    FfiUserPlaylist, FfiUserUpload, FfiWidgetPrefsKeyClassification,
};

/// Canonical reference viewport used by normalized hit-testing (`0.0..=1.0`).
const NORMALIZED_VIEWPORT_WIDTH: f32 = 1000.0;
const NORMALIZED_VIEWPORT_HEIGHT: f32 = 1500.0;
const DEFAULT_ADHKAR_SEARCH_LIMIT: u32 = 50;

/// Single-entry-point UniFFI engine uniting all Bayaan 4.0 Rust crates.
#[derive(uniffi::Object)]
pub struct BayaanEngine {
    memory_tier: MemoryTier,
    assets_root: RwLock<Option<PathBuf>>,
    asset_paths: RwLock<Option<ResolvedAssetPaths>>,
    content_db_dir: Option<PathBuf>,
    hydrated: AtomicBool,
    fonts_loaded_count: AtomicU32,
    locales_from_disk: AtomicBool,
    bundled_translations_imported: AtomicU32,
    bundled_tafaseer_imported: AtomicU32,
    pub(crate) mushaf: RwLock<Option<MushafEngine>>,
    qpc_tajweed_loaded: AtomicBool,
    pub(crate) search: RwLock<Option<SearchDb>>,
    irab: RwLock<Option<IrabDb>>,
    word_study: RwLock<Option<WordStudyDb>>,
    wbw: RwLock<Option<WbwDb>>,
    wbw_overlay_dir: RwLock<Option<PathBuf>>,
    timestamps: RwLock<Option<TimestampsDb>>,
    timestamps_cache: RwLock<Option<LocalTimestampCacheDb>>,
    rn_timestamps_cache: RwLock<Option<LocalTimestampCacheDb>>,
    timestamps_cache_epoch: AtomicU64,
    pub(crate) adhkar: RwLock<Option<AdhkarEngine>>,
    pub(crate) reciters: RwLock<Option<ReciterCatalog>>,
    reciters_epoch: AtomicU64,
    translations: RwLock<Option<TranslationEngine>>,
    translations_init: Mutex<()>,
    tafseer: RwLock<Option<TafseerEngine>>,
    tafseer_init: Mutex<()>,
    pub(crate) user_db: UserDb,
    app_settings_lock: Mutex<()>,
    monotonic_clock_ms: AtomicI64,
    pub(crate) locales: RwLock<LocaleStore>,
    pub(crate) audio: Mutex<UnifiedAudioState>,
    timing_numbering: Mutex<TimingNumberingService>,
    qcf_pages: RwLock<Option<QcfPagesIndex>>,
    qcf_fonts: QcfFontManager,
    qcf_layout_cache: Mutex<BoundedQcfLayoutCache>,
    pub(crate) downloads: DownloadCoordinator,
    rewayah_units_cache: Mutex<BoundedRewayahUnitsCache>,
    observer: RwLock<Option<Arc<dyn BayaanEngineObserver>>>,
    rn_sqlite_dir: RwLock<Option<PathBuf>>,
    rn_annotations: RwLock<Option<RnAnnotationsDb>>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync + 'static>() {}
    assert_send_sync::<BayaanEngine>();
};

fn current_unix_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| i64::try_from(d.as_millis()).unwrap_or(i64::MAX))
        .unwrap_or(0)
}

pub(crate) fn check_cancelled(
    cancel: &Option<Arc<FfiCancellationToken>>,
) -> Result<(), BayaanError> {
    if cancel.as_deref().is_some_and(|c| c.is_cancelled()) {
        return Err(BayaanError::Cancelled);
    }
    Ok(())
}

pub(crate) fn lock_state<'a, T>(
    mutex: &'a Mutex<T>,
    name: &str,
) -> Result<MutexGuard<'a, T>, BayaanError> {
    mutex.lock().map_err(|_| BayaanError::DatabaseError {
        message: format!("internal mutex poisoned: {name}"),
    })
}

pub(crate) fn read_lock<'a, T>(
    lock: &'a RwLock<T>,
    name: &str,
) -> Result<RwLockReadGuard<'a, T>, BayaanError> {
    lock.read().map_err(|_| BayaanError::DatabaseError {
        message: format!("internal rwlock poisoned (read): {name}"),
    })
}

pub(crate) fn write_lock<'a, T>(
    lock: &'a RwLock<T>,
    name: &str,
) -> Result<RwLockWriteGuard<'a, T>, BayaanError> {
    lock.write().map_err(|_| BayaanError::DatabaseError {
        message: format!("internal rwlock poisoned (write): {name}"),
    })
}

fn legacy_transition_from_unified(unified: &UnifiedAudioTransition) -> FfiAudioTransition {
    let effects: Vec<FfiAudioEffect> = unified
        .effects
        .iter()
        .filter_map(|e| match e {
            UnifiedAudioEffect::Coordinator(ce) => Some(ce.clone().into()),
            _ => None,
        })
        .collect();
    FfiAudioTransition {
        state: unified.playback_state.clone(),
        capabilities: unified.capabilities.into(),
        lock_screen: unified.lock_screen.clone(),
        effects,
    }
}

const LIVE_CONTENT_SYNC_SIG_META_KEY: &str = "migration_v2_live_content_sync_sig";

fn content_dir_from_user_db(user_db_path: Option<&str>) -> Option<PathBuf> {
    user_db_path
        .and_then(|p| Path::new(p).parent())
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
}

fn open_default_timestamps_cache(content_db_dir: Option<&Path>) -> Option<LocalTimestampCacheDb> {
    let dir = content_db_dir?;
    LocalTimestampCacheDb::open_read_write(dir.join(TIMESTAMPS_CACHE_DB_FILENAME)).ok()
}

fn hydrate_timing_numbering_service(user_db: &UserDb) -> TimingNumberingService {
    let mut service = TimingNumberingService::new();
    if let Ok(Some(json)) = user_db.get_preference(REWAYAH_MEMORY_STORAGE_ID)
        && let Ok(map) = serde_json::from_str::<BTreeMap<String, String>>(&json)
    {
        *service.rewayah_memory_mut() = bayaan_audio::RewayahMemory::from_string_map(&map);
    }
    service
}

fn build_ffi_surah_timing_mapping(
    numbering: &TimingNumbering,
    needs_set_class: bool,
    mushaf_rewayah: CanonicalRewayah,
    verse_map: &bayaan_audio::RewayahVerseMapService,
) -> FfiSurahTimingMapping {
    let surah = numbering.surah();
    let mode = numbering.mode();
    let reciter_rw = numbering.reciter_rewayah();
    let raw_entries = numbering.entries();
    let has_basmala_intro = surah_has_basmala_intro(surah);
    let mut entries = Vec::with_capacity(raw_entries.len());
    for entry in raw_entries {
        if entry.ayah_number == 0 {
            continue;
        }
        let reciter_verse_key = format!("{surah}:{}", entry.ayah_number);
        let hafs_keys = numbering.hafs_keys_for_entry(entry.ayah_number);
        let primary_hafs_key = hafs_keys
            .first()
            .cloned()
            .unwrap_or_else(|| reciter_verse_key.clone());
        let primary_hafs_ayah = parse_unbounded_verse_key(&primary_hafs_key)
            .map(|(_, a)| a)
            .unwrap_or(entry.ayah_number);
        let unit_keys = numbering.unit_keys_for_entry(entry.ayah_number, mushaf_rewayah);
        let display_label = format_playback_verse_label(
            &hafs_keys,
            Some(&reciter_verse_key),
            Some(mode),
            reciter_rw,
            mushaf_rewayah,
            verse_map,
        );
        entries.push(FfiMappedAyahTiming {
            surah,
            entry_ayah: entry.ayah_number,
            timestamp_from_ms: entry.timestamp_from_ms,
            timestamp_to_ms: entry.timestamp_to_ms,
            duration_ms: entry.duration_ms,
            reciter_verse_key,
            primary_hafs_ayah,
            primary_hafs_key,
            hafs_keys,
            unit_keys,
            display_label,
        });
    }
    FfiSurahTimingMapping {
        surah,
        mode: mode.into(),
        reciter_rewayah_slug: reciter_rw.map(|r| r.as_slug().to_owned()),
        reason: numbering.reason().to_owned(),
        needs_set_class,
        has_basmala_intro,
        entries,
    }
}

#[uniffi::export]
impl BayaanEngine {
    // ── Constructors, Phased Non-Blocking Cold Launch & Observer ────────────

    /// Initializes a [`BayaanEngine`] from `config`, eagerly opening every configured SQLite
    /// database, Mushaf asset directory, locale store, and WAL user store (or an in-memory
    /// `UserDb` when `config.user_db_path` is `None`).
    #[uniffi::constructor]
    pub fn new(config: BayaanEngineConfig) -> Result<Arc<Self>, BayaanError> {
        let memory_tier: MemoryTier = config.memory_tier.into();
        let discovered = ResolvedAssetPaths::from_config(&config);

        let (mushaf, fonts_loaded, qpc_tajweed_loaded) =
            open_mushaf_from_paths(&discovered, memory_tier)?;

        let qcf_pages = discovered
            .qcf_pages_json
            .as_ref()
            .filter(|p| p.is_file())
            .and_then(|p| QcfPagesIndex::from_file(p).ok());

        let search = match (&discovered.search_db, &discovered.search_text_db) {
            (Some(search_path), Some(text_path)) => {
                Some(SearchDb::open_with_text_db(search_path, text_path)?)
            }
            (Some(search_path), None) => Some(SearchDb::open(search_path)?),
            (None, _) => None,
        };

        let irab = match &discovered.irab_db {
            Some(path) => Some(IrabDb::open(path)?),
            None => None,
        };

        let word_study = match &discovered.word_study_paths {
            Some(paths) => Some(WordStudyDb::open(paths.clone())?),
            None => None,
        };

        let wbw_overlay_dir = discovered.wbw_overlay_dir.clone();
        let wbw = match &discovered.wbw_base_db {
            Some(path) => Some(WbwDb::open(path)?),
            None => None,
        };

        let timestamps = match &discovered.timestamps_db {
            Some(path) => Some(TimestampsDb::open(path)?),
            None => None,
        };

        let user_db = match &config.user_db_path {
            Some(path) => UserDb::open(path)?,
            None => UserDb::open_in_memory()?,
        };

        let content_db_dir = content_dir_from_user_db(config.user_db_path.as_deref());
        let timestamps_cache = open_default_timestamps_cache(content_db_dir.as_deref());
        let timing_numbering = hydrate_timing_numbering_service(&user_db);

        let translations = match &content_db_dir {
            Some(dir) => TranslationEngine::open(dir.join("translations.db"))?,
            None => TranslationEngine::open_in_memory()?,
        };

        let tafseer = match &content_db_dir {
            Some(dir) => TafseerEngine::open(dir.join("tafaseer.db"))?,
            None => TafseerEngine::open_in_memory()?,
        };

        let now_ms = current_unix_ms();
        let bundled_trans = import_bundled_translations(&translations, &discovered, now_ms);
        let bundled_tf = import_bundled_tafaseer(&tafseer, &discovered, now_ms);

        let adhkar = load_adhkar_from_paths(&discovered);
        let mut reciters = load_reciters_from_paths(&discovered);
        if let (Some(cat), Some(ts)) = (&mut reciters, &timestamps) {
            let ids: HashSet<String> = ts
                .list_reciters()
                .into_iter()
                .map(|m| m.rewayat_id)
                .collect();
            cat.mark_timestamp_rewayat_ids(&ids);
        }

        let (locales, locales_from_disk) = match &discovered.locales_dir {
            Some(dir) if dir.is_dir() => (
                LocaleStore::from_directory(dir, config.initial_language)?,
                true,
            ),
            _ => (LocaleStore::bundled_en_ar(config.initial_language), false),
        };

        Ok(Arc::new(Self {
            memory_tier,
            assets_root: RwLock::new(None),
            asset_paths: RwLock::new(Some(discovered)),
            content_db_dir,
            hydrated: AtomicBool::new(true),
            fonts_loaded_count: AtomicU32::new(fonts_loaded),
            locales_from_disk: AtomicBool::new(locales_from_disk),
            bundled_translations_imported: AtomicU32::new(bundled_trans),
            bundled_tafaseer_imported: AtomicU32::new(bundled_tf),
            mushaf: RwLock::new(mushaf),
            qpc_tajweed_loaded: AtomicBool::new(qpc_tajweed_loaded),
            search: RwLock::new(search),
            irab: RwLock::new(irab),
            word_study: RwLock::new(word_study),
            wbw: RwLock::new(wbw),
            wbw_overlay_dir: RwLock::new(wbw_overlay_dir),
            timestamps: RwLock::new(timestamps),
            timestamps_cache: RwLock::new(timestamps_cache),
            rn_timestamps_cache: RwLock::new(None),
            timestamps_cache_epoch: AtomicU64::new(1),
            adhkar: RwLock::new(adhkar),
            reciters: RwLock::new(reciters),
            reciters_epoch: AtomicU64::new(1),
            translations: RwLock::new(Some(translations)),
            translations_init: Mutex::new(()),
            tafseer: RwLock::new(Some(tafseer)),
            tafseer_init: Mutex::new(()),
            user_db,
            app_settings_lock: Mutex::new(()),
            monotonic_clock_ms: AtomicI64::new(0),
            locales: RwLock::new(locales),
            audio: Mutex::new(UnifiedAudioState::new()),
            timing_numbering: Mutex::new(timing_numbering),
            qcf_pages: RwLock::new(qcf_pages),
            qcf_fonts: QcfFontManager::new(),
            qcf_layout_cache: Mutex::new(BoundedQcfLayoutCache::default()),
            downloads: DownloadCoordinator::new(),
            rewayah_units_cache: Mutex::new(BoundedRewayahUnitsCache::default()),
            observer: RwLock::new(None),
            rn_sqlite_dir: RwLock::new(None),
            rn_annotations: RwLock::new(None),
        }))
    }

    /// **Phase 1 Non-Blocking Cold Launch (`FFI_SPEC.md` §1.1):**
    /// Opens ONLY `UserDb` (WAL mode, pooled) + embedded `en`/`ar` `LocaleStore` and records
    /// `ResolvedAssetPaths` without opening read-only content SQLite DBs or parsing JSON catalogs.
    ///
    /// Call [`Self::hydrate_background`] immediately on a background worker after first frame;
    /// any read-only DB queried before Phase 2 finishes transparently lazy-opens on first access.
    #[uniffi::constructor]
    pub fn open_fast(
        assets_dir: String,
        user_db_path: Option<String>,
        initial_language: LanguageCode,
        memory_tier: FfiMemoryTier,
    ) -> Result<Arc<Self>, BayaanError> {
        let root = PathBuf::from(&assets_dir);
        if !root.is_dir() {
            return Err(BayaanError::NotFound {
                entity: "assets directory".to_owned(),
                key: assets_dir,
            });
        }

        let user_db = match &user_db_path {
            Some(path) => UserDb::open(path)?,
            None => UserDb::open_in_memory()?,
        };
        let content_db_dir = content_dir_from_user_db(user_db_path.as_deref());
        let timestamps_cache = open_default_timestamps_cache(content_db_dir.as_deref());
        let timing_numbering = hydrate_timing_numbering_service(&user_db);
        let discovered = ResolvedAssetPaths::discover(&root);
        let wbw_overlay_dir = discovered.wbw_overlay_dir.clone();

        Ok(Arc::new(Self {
            memory_tier: memory_tier.into(),
            assets_root: RwLock::new(Some(root)),
            asset_paths: RwLock::new(Some(discovered)),
            content_db_dir,
            hydrated: AtomicBool::new(false),
            fonts_loaded_count: AtomicU32::new(0),
            locales_from_disk: AtomicBool::new(false),
            bundled_translations_imported: AtomicU32::new(0),
            bundled_tafaseer_imported: AtomicU32::new(0),
            mushaf: RwLock::new(None),
            qpc_tajweed_loaded: AtomicBool::new(false),
            search: RwLock::new(None),
            irab: RwLock::new(None),
            word_study: RwLock::new(None),
            wbw: RwLock::new(None),
            wbw_overlay_dir: RwLock::new(wbw_overlay_dir),
            timestamps: RwLock::new(None),
            timestamps_cache: RwLock::new(timestamps_cache),
            rn_timestamps_cache: RwLock::new(None),
            timestamps_cache_epoch: AtomicU64::new(1),
            adhkar: RwLock::new(None),
            reciters: RwLock::new(None),
            reciters_epoch: AtomicU64::new(1),
            translations: RwLock::new(None),
            translations_init: Mutex::new(()),
            tafseer: RwLock::new(None),
            tafseer_init: Mutex::new(()),
            user_db,
            app_settings_lock: Mutex::new(()),
            monotonic_clock_ms: AtomicI64::new(0),
            locales: RwLock::new(LocaleStore::bundled_en_ar(initial_language)),
            audio: Mutex::new(UnifiedAudioState::new()),
            timing_numbering: Mutex::new(timing_numbering),
            qcf_pages: RwLock::new(None),
            qcf_fonts: QcfFontManager::new(),
            qcf_layout_cache: Mutex::new(BoundedQcfLayoutCache::default()),
            downloads: DownloadCoordinator::new(),
            rewayah_units_cache: Mutex::new(BoundedRewayahUnitsCache::default()),
            observer: RwLock::new(None),
            rn_sqlite_dir: RwLock::new(None),
            rn_annotations: RwLock::new(None),
        }))
    }

    /// Initializes a [`BayaanEngine`] directly from an asset root directory supporting both
    /// `bayaan_data/` (`databases/`, `fonts/`, `locales/`, `data/`) and `assets-linked/` layouts.
    ///
    /// Retained for tests, CLI, and backward-compatible callers; native iOS app boot should
    /// prefer [`Self::open_fast`] followed by background [`Self::hydrate_background`].
    #[uniffi::constructor]
    pub fn open_assets_dir(
        assets_dir: String,
        user_db_path: Option<String>,
        initial_language: LanguageCode,
        memory_tier: FfiMemoryTier,
    ) -> Result<Arc<Self>, BayaanError> {
        let engine = Self::open_fast(assets_dir, user_db_path, initial_language, memory_tier)?;
        let _ = engine.hydrate_background(None)?;
        Ok(engine)
    }

    /// Creates a lightweight in-memory [`BayaanEngine`] requiring zero external database files.
    #[uniffi::constructor]
    pub fn in_memory() -> Result<Arc<Self>, BayaanError> {
        Self::new(BayaanEngineConfig::default())
    }

    /// **Phase 2 Background Hydration (`FFI_SPEC.md` §1.1):**
    /// Hydrates Mushaf, HarfBuzz fonts, QPC Tajweed, QCF pages JSON, disk locales, Timestamps,
    /// Reciters, Adhkar, Search, Study DBs, and bundled Translations/Tafaseer in priority order.
    ///
    /// Safe to invoke concurrently with UI reads (never overwrites already lazy-opened handles)
    /// and cooperatively cancellable between stages via `cancel`. Emits
    /// [`FfiEngineEvent::AssetsHydrated`] upon completion.
    #[uniffi::method(default(cancel = None))]
    pub fn hydrate_background(
        &self,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiAssetLoadReport, BayaanError> {
        check_cancelled(&cancel)?;

        // Stage 1: Fast Home-critical subsystems first (locales, timestamps, reciters, adhkar, search)
        // so HomeView renders real reciters/adhkar immediately without waiting behind 8.3 MB Tajweed
        // JSON parsing or 14 MB Mushaf OpenType font loading.
        if !self.locales_from_disk.load(Ordering::Acquire) {
            let locales_dir = self
                .snapshot_asset_paths()?
                .and_then(|p| p.locales_dir)
                .filter(|d| d.is_dir());
            if let Some(dir) = locales_dir {
                let initial = read_lock(&self.locales, "locales")?.active_language();
                let loaded = LocaleStore::from_directory(&dir, initial)?;
                let mut guard = write_lock(&self.locales, "locales")?;
                let current = guard.active_language();
                loaded.set_active_language(current);
                *guard = loaded;
                self.locales_from_disk.store(true, Ordering::Release);
            }
        }
        check_cancelled(&cancel)?;

        // Stage 2: Timestamps DB
        self.ensure_timestamps()?;
        check_cancelled(&cancel)?;

        // Stage 3: Reciters catalog (with timestamp badges)
        self.ensure_reciters()?;
        check_cancelled(&cancel)?;

        // Stage 4: Adhkar catalog
        self.ensure_adhkar()?;
        check_cancelled(&cancel)?;

        // Stage 5: Search DB
        self.ensure_search()?;
        check_cancelled(&cancel)?;

        // Stage 6: Mushaf + HarfBuzz fonts + QPC Tajweed
        self.ensure_mushaf()?;
        check_cancelled(&cancel)?;

        // Stage 7: QCF 1440 pages JSON
        self.ensure_qcf_pages()?;
        check_cancelled(&cancel)?;

        // Stage 8: Word Study, I'rab & WBW
        self.ensure_irab()?;
        self.ensure_word_study()?;
        self.ensure_wbw()?;
        check_cancelled(&cancel)?;

        // Stage 9: Bundled Translations & Tafaseer
        self.ensure_translations()?;
        check_cancelled(&cancel)?;
        self.ensure_tafseer()?;
        check_cancelled(&cancel)?;

        self.hydrated.store(true, Ordering::Release);
        let report = self.build_asset_report()?;
        self.emit_event(FfiEngineEvent::AssetsHydrated {
            report: report.clone(),
        });
        Ok(report)
    }

    /// Returns `true` once Phase 2 hydration (or eager initialization) has completed.
    pub fn is_hydrated(&self) -> bool {
        self.hydrated.load(Ordering::Acquire)
    }

    /// Returns a live diagnostic snapshot of currently loaded databases and catalogs.
    pub fn asset_status(&self) -> Result<FfiAssetLoadReport, BayaanError> {
        self.build_asset_report()
    }

    /// Registers a typed observer receiving push events from Rust (`FFI_SPEC.md` §1.4).
    ///
    /// Replaces any previously registered observer. Always invoke [`Self::clear_observer`]
    /// on teardown to break cross-language retain cycles cleanly.
    pub fn set_observer(&self, observer: Box<dyn BayaanEngineObserver>) -> Result<(), BayaanError> {
        let arc: Arc<dyn BayaanEngineObserver> = Arc::from(observer);
        *write_lock(&self.observer, "observer")? = Some(arc);
        Ok(())
    }

    /// Unregisters the active observer, dropping Rust's `Arc` handle immediately.
    pub fn clear_observer(&self) -> Result<(), BayaanError> {
        *write_lock(&self.observer, "observer")? = None;
        Ok(())
    }

    /// Dynamically reloads all databases, Mushaf fonts, QPC Tajweed JSON, locales,
    /// Adhkar, Reciters, and bundled Translations/Tafaseer from `assets_dir` without
    /// restarting the app. Supports both `bayaan_data/` and `assets-linked/` layouts.
    #[uniffi::method(default(cancel = None))]
    pub fn reload_assets_dir(
        &self,
        assets_dir: String,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiAssetLoadReport, BayaanError> {
        check_cancelled(&cancel)?;
        let root = PathBuf::from(&assets_dir);
        if !root.is_dir() {
            return Err(BayaanError::NotFound {
                entity: "assets directory".to_owned(),
                key: assets_dir,
            });
        }

        let paths = ResolvedAssetPaths::discover(&root);
        *write_lock(&self.assets_root, "assets_root")? = Some(root);
        *write_lock(&self.asset_paths, "asset_paths")? = Some(paths.clone());
        if let Ok(mut units_cache) = self.rewayah_units_cache.lock() {
            units_cache.clear();
        }
        check_cancelled(&cancel)?;

        // 1. Mushaf + Fonts + QPC Tajweed (opened outside lock!)
        let (new_mushaf, fonts_loaded, qpc_loaded) =
            open_mushaf_from_paths(&paths, self.memory_tier)?;
        *write_lock(&self.mushaf, "mushaf")? = new_mushaf;
        self.fonts_loaded_count
            .store(fonts_loaded, Ordering::Release);
        self.qpc_tajweed_loaded.store(qpc_loaded, Ordering::Release);
        check_cancelled(&cancel)?;

        // 1b. QCF 1440 pages JSON
        let new_qcf = paths
            .qcf_pages_json
            .as_ref()
            .filter(|p| p.is_file())
            .and_then(|p| QcfPagesIndex::from_file(p).ok());
        if new_qcf.is_some() {
            *write_lock(&self.qcf_pages, "qcf_pages")? = new_qcf;
        }
        check_cancelled(&cancel)?;

        // 2. Locales (preserving any concurrent set_language change)
        let locales_loaded = if let Some(ref dir) = paths.locales_dir
            && dir.is_dir()
        {
            let initial = read_lock(&self.locales, "locales")?.active_language();
            let store = LocaleStore::from_directory(dir, initial)?;
            let mut guard = write_lock(&self.locales, "locales")?;
            let current = guard.active_language();
            store.set_active_language(current);
            *guard = store;
            self.locales_from_disk.store(true, Ordering::Release);
            true
        } else {
            false
        };
        check_cancelled(&cancel)?;

        // 3. Read-only SQLite databases (opened outside locks!)
        let new_search = match (&paths.search_db, &paths.search_text_db) {
            (Some(s), Some(t)) => Some(SearchDb::open_with_text_db(s, t)?),
            (Some(s), None) => Some(SearchDb::open(s)?),
            (None, _) => None,
        };
        *write_lock(&self.search, "search")? = new_search;
        check_cancelled(&cancel)?;

        let new_irab = match &paths.irab_db {
            Some(p) => Some(IrabDb::open(p)?),
            None => None,
        };
        *write_lock(&self.irab, "irab")? = new_irab;

        let new_ws = match &paths.word_study_paths {
            Some(ws) => Some(WordStudyDb::open(ws.clone())?),
            None => None,
        };
        *write_lock(&self.word_study, "word_study")? = new_ws;

        let new_wbw = match &paths.wbw_base_db {
            Some(p) => Some(WbwDb::open(p)?),
            None => None,
        };
        *write_lock(&self.wbw, "wbw")? = new_wbw;
        if let Some(dir) = paths.wbw_overlay_dir.clone() {
            *write_lock(&self.wbw_overlay_dir, "wbw_overlay_dir")? = Some(dir);
        }
        check_cancelled(&cancel)?;

        let new_ts = match &paths.timestamps_db {
            Some(p) => Some(TimestampsDb::open(p)?),
            None => None,
        };
        let ts_ids: HashSet<String> = new_ts
            .as_ref()
            .map(|ts| {
                ts.list_reciters()
                    .into_iter()
                    .map(|m| m.rewayat_id)
                    .collect()
            })
            .unwrap_or_default();
        *write_lock(&self.timestamps, "timestamps")? = new_ts;
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        check_cancelled(&cancel)?;

        // 4. Content engines (Adhkar, Reciters, Bundled Translations & Tafaseer)
        let new_adhkar = load_adhkar_from_paths(&paths);
        *write_lock(&self.adhkar, "adhkar")? = new_adhkar;
        check_cancelled(&cancel)?;

        let mut new_reciters = load_reciters_from_paths(&paths);
        if let Some(ref mut cat) = new_reciters
            && !ts_ids.is_empty()
        {
            cat.mark_timestamp_rewayat_ids(&ts_ids);
        }
        *write_lock(&self.reciters, "reciters")? = new_reciters;
        self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
        check_cancelled(&cancel)?;

        self.ensure_translations()?;
        self.ensure_tafseer()?;

        let now_ms = current_unix_ms();
        let bundled_translations_imported = {
            let _init_guard = lock_state(&self.translations_init, "translations_init")?;
            let trans_guard = read_lock(&self.translations, "translations")?;
            trans_guard.as_ref().map_or(0, |trans| {
                import_bundled_translations(trans, &paths, now_ms)
            })
        };
        let bundled_tafaseer_imported = {
            let _init_guard = lock_state(&self.tafseer_init, "tafseer_init")?;
            let tf_guard = read_lock(&self.tafseer, "tafseer")?;
            tf_guard
                .as_ref()
                .map_or(0, |tf| import_bundled_tafaseer(tf, &paths, now_ms))
        };
        if bundled_translations_imported > 0 {
            self.bundled_translations_imported
                .fetch_add(bundled_translations_imported, Ordering::AcqRel);
        }
        if bundled_tafaseer_imported > 0 {
            self.bundled_tafaseer_imported
                .fetch_add(bundled_tafaseer_imported, Ordering::AcqRel);
        }
        self.hydrated.store(true, Ordering::Release);

        let mut report = self.build_asset_report()?;
        report.locales_loaded = locales_loaded;
        self.emit_event(FfiEngineEvent::AssetsHydrated {
            report: report.clone(),
        });
        Ok(report)
    }

    // ── Quran Catalog, Themes, Tajweed Metadata, Rewayat & Navigation ───────

    /// Returns all 114 surahs in canonical Quran order.
    pub fn surahs(&self) -> Vec<SurahMeta> {
        all_surahs().to_vec()
    }

    /// Returns metadata for a single surah (`1..=114`).
    pub fn surah(&self, number: u16) -> Result<SurahMeta, BayaanError> {
        surah(number).cloned()
    }

    /// Returns all 114 surahs grouped/sorted by `Asc` (Juz 1..30), `Desc` (Juz 30..1),
    /// or `Revelation` order.
    pub fn list_surahs_sorted(&self, mode: FfiSurahSortMode) -> Vec<FfiSurahListSection> {
        sort_surahs_into_sections(mode)
    }

    /// Returns metadata for all 8 natively supported Digital Khatt Rewayat.
    pub fn rewayat(&self) -> Vec<FfiRewayahMeta> {
        all_rewayat().iter().map(Into::into).collect()
    }

    /// Returns metadata for a specific [`RewayahId`].
    pub fn rewayah_meta(&self, id: RewayahId) -> FfiRewayahMeta {
        rewayah_meta(id).into()
    }

    /// Returns all 21 canonical Tajweed & Silah rule definitions (20 Hafs-only Tajweed rules +
    /// `silah` `#8A4FFF`, excluding the 5 removed legacy diff rules).
    pub fn tajweed_rule_definitions(&self) -> Vec<FfiTajweedRuleMeta> {
        canonical_tajweed_rule_definitions()
    }

    /// Returns the canonical 14 reading themes (7 light + 7 dark, shared across Reader & Settings).
    pub fn reading_theme_definitions(&self) -> Vec<ReadingThemeDef> {
        all_reading_themes()
    }

    /// Alias for [`Self::reading_theme_definitions`] returning all 14 canonical reading themes.
    pub fn get_reading_themes(&self) -> Vec<ReadingThemeDef> {
        all_reading_themes()
    }

    /// Derives all verse units belonging to `surah` (`1..=114`) in `rewayah`'s own numbering
    /// (including P10 unnumbered Fatiha Basmala handling for Warsh/Qalun/Duri/Susi).
    pub fn rewayah_verse_units_for_surah(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> Result<Vec<FfiVerseUnit>, BayaanError> {
        let index = self.get_or_build_rewayah_units(rewayah, surah)?;
        let units = index.units_of_surah(surah);
        let mut out = Vec::with_capacity(units.len());
        for unit in units {
            let anchor_key = index
                .hafs_anchor(unit)
                .map(|a| a.key.clone())
                .unwrap_or_else(|_| unit.key.clone());
            out.push(FfiVerseUnit::from_unit(unit, anchor_key));
        }
        Ok(out)
    }

    /// Maps one or more Hafs [`VerseKey`] coordinates into the corresponding rewayah-numbered
    /// [`FfiUnitKey`] coordinates in reading order.
    pub fn map_hafs_to_rewayah_units(
        &self,
        rewayah: RewayahId,
        hafs_keys: Vec<VerseKey>,
    ) -> Result<Vec<FfiUnitKey>, BayaanError> {
        let mut by_surah: HashMap<u16, Vec<String>> = HashMap::new();
        let mut surah_order: Vec<u16> = Vec::new();
        for vk in &hafs_keys {
            vk.validate()?;
            if !by_surah.contains_key(&vk.surah) {
                surah_order.push(vk.surah);
            }
            by_surah
                .entry(vk.surah)
                .or_default()
                .push(vk.as_key_string());
        }

        let mut out = Vec::new();
        let mut seen = HashSet::new();
        for s in surah_order {
            let index = self.get_or_build_rewayah_units(rewayah, s)?;
            let keys = by_surah.get(&s).map(Vec::as_slice).unwrap_or(&[]);
            let refs: Vec<&str> = keys.iter().map(String::as_str).collect();
            for unit in index.units_for_hafs_keys(&refs) {
                if seen.insert((unit.surah, unit.ayah)) {
                    out.push(FfiUnitKey {
                        surah: unit.surah,
                        ayah: unit.ayah,
                    });
                }
            }
        }
        Ok(out)
    }

    /// Returns the joined Arabic verse text for `verse_key` in `rewayah`.
    pub fn get_verse_arabic_text(
        &self,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> Result<String, BayaanError> {
        verse_key.validate()?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let words = read_verse_words_with_script_fallback(engine, rewayah, verse_key)?;
        let text = words
            .into_iter()
            .filter(|w| !w.is_ayah_end && !w.text.trim().is_empty())
            .map(|w| w.text)
            .collect::<Vec<_>>()
            .join(" ");
        Ok(text)
    }

    /// Returns the joined Digital Khatt Arabic verse text for `verse_key` in `rewayah`
    /// INCLUDING its rewayah-accurate ayah-end marker token (`is_ayah_end`, e.g. `\u{06DD}٣` in
    /// Hafs or `\u{06DD}٢` in Warsh), for Share Card Studio rendering (`buildShareCardParagraphs.ts`).
    pub fn get_verse_share_text(
        &self,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> Result<String, BayaanError> {
        verse_key.validate()?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let words = read_verse_words_with_script_fallback(engine, rewayah, verse_key)?;
        let text = words
            .into_iter()
            .filter(|w| !w.text.trim().is_empty())
            .map(|w| w.text)
            .collect::<Vec<_>>()
            .join(" ");
        Ok(text)
    }

    /// Resolves the 1-based Mushaf page containing `verse_key` in `script`.
    ///
    /// Uses the O(log 604) static `MADANI_PAGE_BOUNDS` lookup directly (zero locks, zero SQLite
    /// queries, zero JSON scans) for all 604-page Madani and QCF editions — verified 100% exact
    /// across all 6,236 verses — falling back to `MushafReader` only for non-Madani scripts.
    pub fn page_for_verse(
        &self,
        script: MushafScript,
        verse_key: VerseKey,
    ) -> Result<u16, BayaanError> {
        verse_key.validate()?;
        if matches!(
            script,
            MushafScript::Madani1405
                | MushafScript::Madani1421
                | MushafScript::Madani1441
                | MushafScript::QcfV1
                | MushafScript::QcfV2
        ) {
            return page_for_verse(script, verse_key);
        }
        let _ = self.ensure_mushaf();
        if let Some(ref engine) = *read_lock(&self.mushaf, "mushaf")?
            && let Ok(page) = engine.page_for_verse(script, verse_key)
        {
            return Ok(page);
        }
        page_for_verse(script, verse_key)
    }

    /// Resolves the starting Mushaf page for `juz` (`1..=30`) in `script`.
    pub fn page_for_juz(&self, juz: u8, script: MushafScript) -> Result<u16, BayaanError> {
        let anchor = juz_anchor(juz)?;
        if matches!(
            script,
            MushafScript::Madani1405
                | MushafScript::Madani1421
                | MushafScript::Madani1441
                | MushafScript::QcfV1
                | MushafScript::QcfV2
        ) {
            return Ok(anchor.madani_page);
        }
        self.page_for_verse(script, anchor.verse)
    }

    /// Returns the first and last verse appearing on `page` for `script`.
    pub fn page_bounds(
        &self,
        script: MushafScript,
        page: u16,
    ) -> Result<FfiPageBounds, BayaanError> {
        page_bounds(script, page).map(Into::into)
    }

    /// Parses free-form multi-language Mushaf navigation input.
    pub fn parse_navigation_command(
        &self,
        input: String,
        script: Option<MushafScript>,
    ) -> Option<FfiNavigationCommand> {
        let parsed = match script {
            Some(s) => parse_navigation_command_for_script(&input, s),
            None => parse_navigation_command(&input),
        };
        parsed.map(Into::into)
    }

    // ── Non-Blocking Mushaf Layout, Geometry, Hit-Testing, Cache & Shaping ──

    /// Loads an immutable [`PageLayout`] through Rust's non-blocking bounded LRU cache
    /// (`RwLock::read`, ZERO synchronous neighbor prefetching).
    pub fn load_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> Result<PageLayout, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let layout = engine.get_page(script, rewayah, page_number)?;
        Ok((*layout).clone())
    }

    /// Loads a page and computes its deterministic RTL [`FfiPageGeometry`] via the O(1)
    /// bounded geometry LRU cache (`RwLock::read`, ZERO synchronous neighbor prefetching).
    pub fn layout_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
    ) -> Result<FfiPageGeometry, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        let geom = engine.layout_page(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            &metrics,
        )?;
        Ok(geom.into())
    }

    /// O(1)-cached tap hit-test at viewport pixels `(x, y)` (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    pub fn hit_test(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        x: f32,
        y: f32,
    ) -> Result<Option<FfiWordHit>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        let hit = engine.hit_test(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            &metrics,
            x,
            y,
        )?;
        Ok(hit.map(Into::into))
    }

    /// O(1)-cached viewport-normalized tap hit-test (`normalized_x`, `normalized_y` in `0.0..=1.0`).
    pub fn hit_test_normalized(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        normalized_x: f32,
        normalized_y: f32,
    ) -> Result<Option<FfiWordHit>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let hit =
            engine.hit_test_normalized(script, rewayah, page_number, normalized_x, normalized_y)?;
        Ok(hit.map(Into::into))
    }

    /// Explicitly pre-warms `[current_page - 1, current_page, current_page + 1]` on a background
    /// thread without blocking concurrent Mushaf renders or hit-tests (`RwLock::read`).
    /// Returns the number of pages newly loaded from storage.
    pub fn prefetch_mushaf_neighbors(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        current_page: u16,
    ) -> Result<u32, BayaanError> {
        script.validate_page(current_page)?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(ref engine) = *guard else {
            return Ok(0);
        };
        let loaded = engine.prefetch_neighbors(script, rewayah, current_page)?;
        Ok(loaded.min(u32::MAX as usize) as u32)
    }

    /// Pre-warms the strictly bounded 3-page window `[current_page - 1, current_page, current_page + 1]`
    /// and returns the window page numbers (backward-compatible helper using non-blocking `RwLock::read`).
    pub fn prefetch_pages(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        current_page: u16,
    ) -> Result<Vec<u16>, BayaanError> {
        script.validate_page(current_page)?;
        let window = prefetch_pages(current_page, script.total_pages());
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        if let Some(ref engine) = *guard {
            let _ = engine.prefetch_neighbors(script, rewayah, current_page)?;
        }
        Ok(window)
    }

    /// Immediately trims all cached Mushaf pages/geometries (retaining only the active foreground
    /// page), releases idle SQLite reader pools & RN read-only pools, evicts `TimestampsDb` and
    /// `SearchDb` LRU caches, clears derived Rewayah unit caches, and emits
    /// [`FfiEngineEvent::MemoryPressureHandled`].
    pub fn on_memory_pressure(&self) -> Result<FfiMemoryEvictionReport, BayaanError> {
        let mushaf_report = {
            let guard = read_lock(&self.mushaf, "mushaf")?;
            guard
                .as_ref()
                .map_or_else(MushafEvictionReport::default, |e| {
                    e.on_memory_pressure_detailed()
                })
        };

        let (_, timestamps_freed_bytes) = {
            let guard = read_lock(&self.timestamps, "timestamps")?;
            guard.as_ref().map_or((0, 0), TimestampsDb::clear_caches)
        };

        let (_, timestamps_cache_freed_bytes) = {
            let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
            guard
                .as_ref()
                .map_or((0, 0), LocalTimestampCacheDb::clear_caches)
        };

        let (_, rn_timestamps_cache_freed_bytes) = {
            let guard = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")?;
            guard
                .as_ref()
                .map_or((0, 0), LocalTimestampCacheDb::clear_caches)
        };

        if let Ok(mut svc) = self.timing_numbering.lock() {
            svc.clear_numbering_cache();
        }
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);

        let (_, search_freed_bytes) = {
            let guard = read_lock(&self.search, "search")?;
            guard.as_ref().map_or((0, 0), SearchDb::clear_caches)
        };

        let (evicted_rewayah_units, rewayah_units_freed_bytes) =
            match self.rewayah_units_cache.lock() {
                Ok(mut cache) => {
                    let n = cache.clear();
                    let approx_bytes = n.saturating_mul(16_384);
                    (n, approx_bytes)
                }
                Err(_) => (0, 0),
            };

        let evicted_rn_conns = rn_readonly_pool_open_count();
        clear_rn_readonly_pool();

        let qcf_layout_freed_bytes = match self.qcf_layout_cache.lock() {
            Ok(mut cache) => cache.clear().saturating_mul(8_192),
            Err(_) => 0,
        };
        let (_, qcf_typeface_freed_bytes_u64) = self.qcf_fonts.evict_all();
        let qcf_typeface_freed_bytes =
            usize::try_from(qcf_typeface_freed_bytes_u64).unwrap_or(usize::MAX);

        let extra_freed_bytes = timestamps_freed_bytes
            .saturating_add(timestamps_cache_freed_bytes)
            .saturating_add(rn_timestamps_cache_freed_bytes)
            .saturating_add(search_freed_bytes)
            .saturating_add(rewayah_units_freed_bytes)
            .saturating_add(qcf_layout_freed_bytes)
            .saturating_add(qcf_typeface_freed_bytes);

        let report = FfiMemoryEvictionReport::from_parts(
            mushaf_report,
            evicted_rn_conns,
            evicted_rewayah_units,
            extra_freed_bytes,
        );
        self.emit_event(FfiEngineEvent::MemoryPressureHandled {
            freed_bytes_estimate: report.freed_bytes_estimate,
        });
        Ok(report)
    }

    /// Returns live Mushaf LRU cache telemetry.
    pub fn cache_stats(&self) -> Result<FfiCacheStats, BayaanError> {
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(ref engine) = *guard else {
            return Ok(FfiCacheStats {
                hits: 0,
                misses: 0,
                evictions: 0,
                live_pages: 0,
                capacity: self.memory_tier.max_pages().min(u32::MAX as usize) as u32,
                estimated_bytes: 0,
            });
        };
        Ok(engine.cache_stats().into())
    }

    /// Loads OpenType/TrueType Mushaf fonts from `fonts_dir` into Rust's `FontRegistry`.
    pub fn load_mushaf_fonts(&self, fonts_dir: String) -> Result<u32, BayaanError> {
        let dir = Path::new(&fonts_dir);
        if !dir.is_dir() {
            return Err(BayaanError::NotFound {
                entity: "mushaf fonts directory".to_owned(),
                key: fonts_dir,
            });
        }
        self.ensure_mushaf()?;
        let mut guard = write_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_mut().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let added = load_mushaf_fonts_from_dir(engine, dir);
        let total = engine.fonts().len();
        let count = added.max(total).min(u32::MAX as usize) as u32;
        self.fonts_loaded_count.store(count, Ordering::Release);
        Ok(count)
    }

    /// Loads Bayaan's `QPC Hafs Tajweed 2.json` into Rust's `TajweedEngine` for exact QPC spans.
    pub fn load_qpc_tajweed_json(&self, path: String) -> Result<(), BayaanError> {
        self.ensure_mushaf()?;
        let mut guard = write_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_mut().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        engine.load_qpc_tajweed_file(&path)?;
        self.qpc_tajweed_loaded.store(true, Ordering::Release);
        Ok(())
    }

    /// Shapes a Mushaf page (Hafs default) with `rustybuzz` OpenType + Digital Khatt kashida
    /// justification and slim [`FfiShapedPage`] payload (`RwLock::read`).
    pub fn shape_mushaf_page(
        &self,
        script: MushafScript,
        page: u16,
        width_px: f32,
        font_size_px: f32,
        dark_mode: bool,
        tajweed_enabled: bool,
    ) -> Result<FfiShapedPage, BayaanError> {
        self.shape_mushaf_page_for_rewayah(
            script,
            RewayahId::Hafs,
            page,
            width_px,
            font_size_px,
            dark_mode,
            tajweed_enabled,
            None,
        )
    }

    /// Shapes a Mushaf page for an explicit `rewayah` with cooperative cancellation (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(cancel = None))]
    pub fn shape_mushaf_page_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        width_px: f32,
        font_size_px: f32,
        dark_mode: bool,
        tajweed_enabled: bool,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiShapedPage, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_mushaf()?;
        check_cancelled(&cancel)?;

        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let safe_w = if width_px.is_finite() && width_px > 0.0 {
            width_px
        } else {
            NORMALIZED_VIEWPORT_WIDTH
        };
        let height_px = safe_w * 1.55;
        let mut metrics = digital_khatt_metrics(safe_w, height_px);
        if font_size_px.is_finite() && font_size_px > 0.0 {
            // Callers passing explicit `width_px` and `font_size_px` (iOS/Android Mushaf canvases)
            // already pass the exact inner line width (`contentWidth - 2 * dkMargin`).
            // Zero out internal padding so Rust shapes 1:1 edge-to-edge across `safe_w`
            // instead of double-subtracting horizontal margins.
            metrics.padding_horizontal = 0.0;
            metrics.padding_top = 0.0;
            metrics.padding_bottom = 0.0;
            metrics.font_size = font_size_px;
            metrics.min_word_gap = (font_size_px * 0.08).max(1.5);
            metrics.preferred_word_gap = (font_size_px * 0.16).max(3.0);
        }

        let shaped = engine.shape_page_arc(script, rewayah, page, safe_w, height_px, &metrics)?;
        check_cancelled(&cancel)?;

        let tajweed_map = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            let cfg = TajweedConfig::for_theme(dark_mode);
            let spans = engine.page_tajweed_spans(script, rewayah, page, &cfg)?;
            spans
                .into_iter()
                .map(|(ln, sp)| (ln, convert_tajweed_spans(sp)))
                .collect()
        } else {
            HashMap::new()
        };
        Ok(FfiShapedPage::from_shaped(&shaped, &tajweed_map))
    }

    /// Computes structured Mushaf page-chrome descriptors for Hafs (`NumberingSystem::Arab`).
    pub fn get_page_decorations(
        &self,
        script: MushafScript,
        page: u16,
    ) -> Result<FfiPageDecorations, BayaanError> {
        self.get_page_decorations_for_rewayah(script, RewayahId::Hafs, page, NumberingSystem::Arab)
    }

    /// Computes structured Mushaf page-chrome descriptors parameterized by `rewayah` and `numbering`.
    pub fn get_page_decorations_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        numbering: NumberingSystem,
    ) -> Result<FfiPageDecorations, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = digital_khatt_metrics(NORMALIZED_VIEWPORT_WIDTH, NORMALIZED_VIEWPORT_HEIGHT);
        let dec = engine.page_decorations(
            script,
            rewayah,
            page,
            NORMALIZED_VIEWPORT_WIDTH,
            NORMALIZED_VIEWPORT_HEIGHT,
            &metrics,
            numbering,
        )?;
        Ok(dec.into())
    }

    /// Computes theme-calibrated Tajweed spans per Mushaf line for Hafs `page`.
    pub fn get_page_tajweed_spans(
        &self,
        script: MushafScript,
        page: u16,
        dark_mode: bool,
    ) -> Result<Vec<FfiLineTajweedSpans>, BayaanError> {
        self.get_page_tajweed_spans_for_rewayah(script, RewayahId::Hafs, page, dark_mode)
    }

    /// Computes theme-calibrated Tajweed spans parameterized by `rewayah` (Hafs-only gated).
    pub fn get_page_tajweed_spans_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        dark_mode: bool,
    ) -> Result<Vec<FfiLineTajweedSpans>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let cfg = if is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let lines = engine.page_tajweed_spans(script, rewayah, page, &cfg)?;
        Ok(lines
            .into_iter()
            .map(|(line_number, spans)| FfiLineTajweedSpans {
                line_number,
                spans: convert_tajweed_spans(spans),
            })
            .collect())
    }

    /// Computes Allah/Rabb name highlight spans across `page` for `(script, rewayah)`.
    pub fn get_page_allah_name_spans(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Vec<FfiAllahNameSpan>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let layout = engine.get_page(script, rewayah, page)?;
        let mut out = Vec::new();
        for line in &layout.lines {
            let line_text = line
                .words
                .iter()
                .map(|w| w.text.as_str())
                .collect::<Vec<_>>()
                .join(" ");
            for span in find_allah_name_spans(&line_text) {
                out.push(span.into());
            }
        }
        Ok(out)
    }

    /// Returns the first Basmala marker appearing on `page` for `(script, rewayah)`, if any.
    pub fn get_page_basmala_meta(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Option<FfiBasmalaMarker>, BayaanError> {
        let dec =
            self.get_page_decorations_for_rewayah(script, rewayah, page, NumberingSystem::Arab)?;
        Ok(dec.basmala_markers.into_iter().next())
    }

    /// Resolves the dual-page tablet spread containing `page`.
    pub fn get_page_spread(
        &self,
        script: MushafScript,
        page: u16,
    ) -> Result<FfiPageSpread, BayaanError> {
        MushafEngine::spread_for_page(script, page).map(Into::into)
    }

    /// Projects a Mushaf page into Verse-by-Verse reading entries (Hafs default).
    pub fn get_verse_by_verse_page(
        &self,
        script: MushafScript,
        page: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
    ) -> Result<FfiReadingPageProjection, BayaanError> {
        self.get_verse_by_verse_page_for_rewayah(
            script,
            RewayahId::Hafs,
            page,
            dark_mode,
            tajweed_enabled,
            NumberingSystem::Arab,
        )
    }

    /// Projects a Mushaf page into Verse-by-Verse reading entries parameterized by `rewayah` and `numbering`.
    pub fn get_verse_by_verse_page_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
        numbering: NumberingSystem,
    ) -> Result<FfiReadingPageProjection, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let cfg = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let proj = engine.project_page_verses(script, rewayah, page, &cfg, numbering, &[])?;
        Ok(proj.into())
    }

    /// Projects an entire Surah (`1..=114`) into stitched Verse-by-Verse entries (`NumberingSystem::Arab`).
    pub fn get_verse_by_verse_surah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        surah: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
    ) -> Result<FfiReadingSurahProjection, BayaanError> {
        self.get_verse_by_verse_surah_numbered(
            script,
            rewayah,
            surah,
            dark_mode,
            tajweed_enabled,
            NumberingSystem::Arab,
            None,
        )
    }

    /// Projects an entire Surah (`1..=114`) with explicit [`NumberingSystem`] and per-page
    /// cooperative cancellation (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(cancel = None))]
    pub fn get_verse_by_verse_surah_numbered(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        surah: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
        numbering: NumberingSystem,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiReadingSurahProjection, BayaanError> {
        check_cancelled(&cancel)?;
        let max_ayah = VerseKey::max_ayah_for_surah(surah)?;
        self.ensure_mushaf()?;

        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let start_page = engine.page_for_verse(script, VerseKey::new(surah, 1)?)?;
        let mut end_page = engine.page_for_verse(script, VerseKey::new(surah, max_ayah)?)?;

        let mut pages = Vec::with_capacity(usize::from(end_page.saturating_sub(start_page)) + 2);
        for p in start_page..=end_page {
            check_cancelled(&cancel)?;
            pages.push((*engine.get_page(script, rewayah, p)?).clone());
        }

        let last_verse_key = VerseKey {
            surah,
            ayah: max_ayah,
        };
        let has_final_medallion = pages.iter().any(|p| {
            p.lines.iter().any(|l| {
                l.words
                    .iter()
                    .any(|w| w.verse_key == last_verse_key && w.is_ayah_end)
            })
        });
        if !has_final_medallion && end_page < script.total_pages() {
            check_cancelled(&cancel)?;
            end_page += 1;
            pages.push((*engine.get_page(script, rewayah, end_page)?).clone());
        }

        check_cancelled(&cancel)?;
        let cfg = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let basmala = engine.reader().rewayah_basmala(rewayah);
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            engine
                .reader()
                .rewayah_verse_units_for_surahs(rewayah, &[surah])
                .ok()
        };
        let proj = project_surah_verses_with_units(
            surah,
            &pages,
            engine.tajweed(),
            &cfg,
            numbering,
            &[],
            Some(&basmala),
            units.as_deref(),
        )?;
        Ok(proj.into())
    }

    /// Projects an inclusive page range `[start_page..=end_page]` into Verse-by-Verse reading
    /// entries with cooperative cancellation between every page (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(cancel = None))]
    pub fn get_verse_by_verse_page_range(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        start_page: u16,
        end_page: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
        numbering: NumberingSystem,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiReadingPageProjection>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let cfg = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let projections = engine.project_page_range_verses(
            script,
            rewayah,
            start_page,
            end_page,
            &cfg,
            numbering,
            &[],
            || cancel.as_deref().is_some_and(|c| c.is_cancelled()),
        )?;
        Ok(projections.into_iter().map(Into::into).collect())
    }

    /// Builds a word-weighted auto-scroll timeline for Hafs `page` at `wpm` words per minute.
    pub fn get_auto_scroll_plan(
        &self,
        script: MushafScript,
        page: u16,
        wpm: f32,
    ) -> Result<FfiAutoScrollPlan, BayaanError> {
        self.get_auto_scroll_plan_for_rewayah(script, RewayahId::Hafs, page, wpm)
    }

    /// Builds a word-weighted auto-scroll timeline parameterized by `rewayah` (`RwLock::read`).
    pub fn get_auto_scroll_plan_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        wpm: f32,
    ) -> Result<FfiAutoScrollPlan, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = digital_khatt_metrics(NORMALIZED_VIEWPORT_WIDTH, NORMALIZED_VIEWPORT_HEIGHT);
        let cfg = AutoScrollConfig {
            words_per_minute: wpm,
            ..AutoScrollConfig::default()
        };
        let plan = engine.auto_scroll_plan_for_page(
            script,
            rewayah,
            page,
            NORMALIZED_VIEWPORT_WIDTH,
            NORMALIZED_VIEWPORT_HEIGHT,
            &metrics,
            &cfg,
        )?;
        Ok(plan.into())
    }

    // ── Quran Search (Cancellable) ──────────────────────────────────────────

    /// Executes a structured Quran search (`Exact`, `Prefix`, `Phrase`, `AllWords`, `Root`, `Lemma`).
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran(
        &self,
        query: SearchQuery,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<SearchHit>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        let hits = match cancel.as_deref() {
            Some(tok) => db.search_cancellable(&query, tok.atomic_flag())?,
            None => db.search(&query)?,
        };
        check_cancelled(&cancel)?;
        Ok(hits)
    }

    /// Convenience free-text Quran search with automatic query normalization and pagination.
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran_text(
        &self,
        text: String,
        limit: u32,
        offset: u32,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<SearchHit>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        let hits = match cancel.as_deref() {
            Some(tok) => db.search_text_cancellable(&text, limit, offset, tok.atomic_flag())?,
            None => db.search_text(&text, limit, offset)?,
        };
        check_cancelled(&cancel)?;
        Ok(hits)
    }

    // ── Word Study, I'rab & WBW ─────────────────────────────────────────────

    /// Returns word-level I'rab & morphology analyses for `verse_key` from `irab-v2.db`.
    pub fn irab_for_verse(&self, verse_key: VerseKey) -> Result<Vec<IrabWord>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "irab-v2.db".to_owned(),
        })?;
        db.irab_for_verse(verse_key)
    }

    /// Returns classical I'rab commentary passages for `verse_key`.
    pub fn irab_passages_for_verse(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<IrabPassage>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "irab-v2.db".to_owned(),
        })?;
        db.passages_for_verse(verse_key)
    }

    /// Returns Gharib al-Quran vocabulary entries for `verse_key`.
    pub fn gharib_for_verse(&self, verse_key: VerseKey) -> Result<Vec<GharibEntry>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "gharib-v1.db".to_owned(),
        })?;
        db.gharib_for_verse(verse_key)
    }

    /// Returns confirmed orthographic Rasm notes for `verse_key`.
    pub fn rasm_for_verse(&self, verse_key: VerseKey) -> Result<Vec<RasmNote>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "rasm-v1.db".to_owned(),
        })?;
        db.rasm_for_verse(verse_key)
    }

    /// Returns unified similar-verse groups for `verse_key`.
    pub fn similar_verses(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<SimilarVerseGroup>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "matching-ayah.db / mutashabihat.db".to_owned(),
        })?;
        db.similar_verses_for_verse(verse_key)
    }

    /// Returns thematic ayah ranges covering `verse_key` from `ayah-themes.db`.
    pub fn themes_for_verse(&self, verse_key: VerseKey) -> Result<Vec<FfiAyahTheme>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "ayah-themes.db".to_owned(),
        })?;
        Ok(db
            .themes_for_verse(verse_key)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns Word-by-Word (WBW) rows for `verse_key`.
    pub fn wbw_for_verse(
        &self,
        verse_key: VerseKey,
        language: Option<LanguageCode>,
    ) -> Result<Vec<WbwWord>, BayaanError> {
        self.ensure_wbw()?;
        let guard = read_lock(&self.wbw, "wbw")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "wbw-en.db".to_owned(),
        })?;
        let lang = language.unwrap_or(read_lock(&self.locales, "locales")?.active_language());
        if lang != LanguageCode::En
            && let Some(ref dir) = *read_lock(&self.wbw_overlay_dir, "wbw_overlay_dir")?
        {
            let _ = db.attach_language_dir(lang.as_bcp47(), dir);
        }
        db.words_for_verse_in_lang(verse_key, lang.as_bcp47())
    }

    /// Parses and atomically caches a downloaded Quran.com API v4 WBW chapter JSON payload.
    pub fn cache_wbw_chapter_json(
        &self,
        language: LanguageCode,
        surah: u16,
        json: String,
        fetched_at_ms: i64,
    ) -> Result<u32, BayaanError> {
        self.ensure_wbw()?;
        let guard = read_lock(&self.wbw, "wbw")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "wbw-en.db".to_owned(),
        })?;
        if let Some(ref dir) = *read_lock(&self.wbw_overlay_dir, "wbw_overlay_dir")? {
            db.attach_language_dir(language.as_bcp47(), dir)?;
        }
        let written =
            db.cache_quran_com_chapter_json(language.as_bcp47(), surah, &json, fetched_at_ms)?;
        Ok(written.min(u32::MAX as usize) as u32)
    }

    // ── Follow-Along Audio Timestamps ───────────────────────────────────────

    /// O(log n) binary search returning the active ayah timing at `position_ms` for Follow-Along.
    pub fn verse_at_position_ms(
        &self,
        reciter_id: String,
        surah: u16,
        position_ms: u64,
    ) -> Result<Option<FfiAyahTiming>, BayaanError> {
        self.ensure_timestamps()?;
        let guard = read_lock(&self.timestamps, "timestamps")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "timestamps.db".to_owned(),
        })?;
        Ok(db
            .verse_at_position_ms(&reciter_id, surah, position_ms)?
            .map(Into::into))
    }

    /// Returns the seek millisecond timing bounds for `verse_key`.
    pub fn position_for_verse(
        &self,
        reciter_id: String,
        verse_key: VerseKey,
    ) -> Result<Option<FfiAyahTiming>, BayaanError> {
        self.ensure_timestamps()?;
        let guard = read_lock(&self.timestamps, "timestamps")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "timestamps.db".to_owned(),
        })?;
        Ok(db
            .position_for_verse(&reciter_id, verse_key)?
            .map(Into::into))
    }

    /// Lists all reciter timing streams registered in `timestamps.db`.
    pub fn timestamp_reciters(&self) -> Result<Vec<FfiTimestampMeta>, BayaanError> {
        self.ensure_timestamps()?;
        let guard = read_lock(&self.timestamps, "timestamps")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "timestamps.db".to_owned(),
        })?;
        Ok(db.list_reciters().into_iter().map(Into::into).collect())
    }

    /// Configures an explicit writable local `timestamps_v5.db` cache path (for iOS/Android
    /// app containers or tests where `user_db_path` is in-memory).
    pub fn configure_timestamps_cache_db(&self, db_path: String) -> Result<(), BayaanError> {
        let db = LocalTimestampCacheDb::open_read_write(&db_path)?;
        *write_lock(&self.timestamps_cache, "timestamps_cache")? = Some(db);
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        Ok(())
    }

    /// Parses raw CDN/local timestamp JSON (preserving `ayah == 0` pre-roll and non-Hafs
    /// rewayah ayah counts like Bazzi `112:5`) and atomically caches it into `timestamps_v5.db`
    /// under `TIMESTAMP_DATA_VERSION = 2`.
    pub fn timestamps_cache_surah_json(
        &self,
        rewayat_id: String,
        surah: u16,
        json: String,
        source: String,
    ) -> Result<u32, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let parsed = parse_raw_timestamps_json(&json)?;
        let rows: Vec<RawAyahTiming> = parsed
            .into_iter()
            .map(|r| RawAyahTiming {
                surah: if r.surah_number == 0 {
                    surah
                } else {
                    r.surah_number
                },
                ayah: r.ayah_number,
                timestamp_from_ms: r.timestamp_from_ms,
                timestamp_to_ms: r.timestamp_to_ms,
                duration_ms: r.duration_ms,
            })
            .collect();
        let count = rows.len().min(u32::MAX as usize) as u32;
        let src = if source.trim().is_empty() {
            "r2"
        } else {
            source.trim()
        };
        let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: TIMESTAMPS_CACHE_DB_FILENAME.to_owned(),
        })?;
        db.write_surah_timings(
            &rewayat_id,
            surah,
            &rows,
            src,
            current_unix_ms(),
            TIMESTAMP_DATA_VERSION,
        )?;
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        Ok(count)
    }

    /// Returns `true` if `(rewayat_id, surah)` is completely cached offline in local
    /// `timestamps_v5.db`, RN `timestamps_v5.db`, or bundled `timestamps.db`.
    pub fn timestamps_is_surah_cached_locally(&self, rewayat_id: String, surah: u16) -> bool {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        self.has_local_surah_timings(&rewayat_id, surah)
    }

    /// Returns `true` iff `(rewayat_id, surah)` is cached locally with fresh
    /// `data_version >= TIMESTAMP_DATA_VERSION` (`2`) or in bundled `timestamps.db`.
    ///
    /// Stale v0/v1 rows in `timestamps_v5.db` return `false` here so online callers can
    /// upgrade them in the background while still serving them offline.
    pub fn timestamps_is_surah_fresh_locally(&self, rewayat_id: String, surah: u16) -> bool {
        self.timestamps_local_surah_status(rewayat_id, surah)
            .is_fresh
    }

    /// Returns complete offline cache availability & `data_version` freshness metadata for
    /// `(rewayat_id, surah)` across native `timestamps_v5.db`, pooled RN `timestamps_v5.db`,
    /// and bundled `timestamps.db`.
    pub fn timestamps_local_surah_status(
        &self,
        rewayat_id: String,
        surah: u16,
    ) -> FfiLocalTimestampsStatus {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();

        let mut stale_fallback: Option<(String, u32)> = None;

        if let Ok(cache_guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = cache_guard.as_ref()
            && let Ok(Some((src, ver, is_fresh))) = db.surah_cache_status(&rewayat_id, surah)
        {
            if is_fresh {
                return FfiLocalTimestampsStatus {
                    is_cached: true,
                    is_fresh: true,
                    data_version: ver,
                    source: Some(src),
                };
            }
            stale_fallback = Some((src, ver));
        }

        if let Ok(rn_guard) = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && let Some(db) = rn_guard.as_ref()
            && let Ok(Some((src, ver, is_fresh))) = db.surah_cache_status(&rewayat_id, surah)
        {
            if is_fresh {
                return FfiLocalTimestampsStatus {
                    is_cached: true,
                    is_fresh: true,
                    data_version: ver,
                    source: Some(src),
                };
            }
            if stale_fallback.is_none() {
                stale_fallback = Some((src, ver));
            }
        }

        if let Ok(ts_guard) = read_lock(&self.timestamps, "timestamps")
            && let Some(db) = ts_guard.as_ref()
            && db.has_surah(&rewayat_id, surah).unwrap_or(false)
        {
            let ver = db
                .reciter_meta(&rewayat_id)
                .map(|m| m.version)
                .unwrap_or(TIMESTAMP_DATA_VERSION);
            return FfiLocalTimestampsStatus {
                is_cached: true,
                is_fresh: true,
                data_version: ver,
                source: Some("bundled".to_owned()),
            };
        }

        if let Some((src, ver)) = stale_fallback {
            FfiLocalTimestampsStatus {
                is_cached: true,
                is_fresh: false,
                data_version: ver,
                source: Some(src),
            }
        } else {
            FfiLocalTimestampsStatus {
                is_cached: false,
                is_fresh: false,
                data_version: 0,
                source: None,
            }
        }
    }

    /// Returns all offline raw ayah timings for `(rewayat_id, surah)` preserving `ayah == 0`
    /// pre-roll entries and rewayah counts > Hafs (e.g. Bazzi `112:5`).
    pub fn timestamps_raw_for_surah(
        &self,
        rewayat_id: String,
        surah: u16,
    ) -> Result<Vec<FfiRawAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        Ok(self
            .lookup_local_raw_timings(&rewayat_id, surah)
            .unwrap_or_default()
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns all offline ayah timings for `(reciter_id, surah)` from local
    /// `timestamps_v5.db` or bundled `timestamps.db`, sorted ascending.
    pub fn timestamps_for_surah(
        &self,
        reciter_id: String,
        surah: u16,
    ) -> Result<Vec<FfiAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        if let Some(rows) = self.lookup_local_mushaf_timings(&reciter_id, surah) {
            let mut out = Vec::with_capacity(rows.len());
            for row in rows {
                if let Ok(verse_key) = VerseKey::new(surah, row.ayah) {
                    out.push(FfiAyahTiming {
                        verse_key,
                        timestamp_from_ms: row.start_ms,
                        timestamp_to_ms: row.end_ms,
                        duration_ms: row.end_ms.saturating_sub(row.start_ms),
                    });
                }
            }
            return Ok(out);
        }
        Ok(Vec::new())
    }

    /// Parses Bayaan CDN timestamp JSON into sorted [`FfiAyahTiming`] entries in pure Rust.
    pub fn parse_cdn_timestamps_json(
        &self,
        surah: u16,
        json: String,
    ) -> Result<Vec<FfiAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let parsed = bayaan_audio::parse_cdn_timestamps_json(&json)?;
        let mut out = Vec::with_capacity(parsed.len());
        for row in parsed {
            if let Ok(verse_key) = VerseKey::new(surah, row.ayah) {
                out.push(FfiAyahTiming {
                    verse_key,
                    timestamp_from_ms: row.start_ms,
                    timestamp_to_ms: row.end_ms,
                    duration_ms: row.end_ms.saturating_sub(row.start_ms),
                });
            }
        }
        Ok(out)
    }

    // ── TimingNumberingService & O(log n) Word/Verse Synchronization (M4) ───

    /// Maps Hafs-numbered timing entries onto `rewayah`'s Mushaf verse units and display labels
    /// using embedded contract-C3 verse maps (`RewayahVerseMapService`).
    pub fn timing_map_hafs_to_rewayah(
        &self,
        rewayah: RewayahId,
        surah: u16,
        timings: Vec<FfiAyahTiming>,
    ) -> Result<FfiSurahTimingMapping, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let raw: Vec<RawAyahTimestamp> = timings
            .into_iter()
            .map(|t| RawAyahTimestamp {
                surah_number: surah,
                ayah_number: t.verse_key.ayah,
                timestamp_from_ms: t.timestamp_from_ms,
                timestamp_to_ms: t.timestamp_to_ms,
                duration_ms: t.duration_ms,
            })
            .collect();
        let target_rw = CanonicalRewayah::from_rewayah_id(rewayah);
        let svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        let numbering = TimingNumbering::create(
            surah,
            bayaan_audio::TimingNumberingMode::Hafs,
            Some(CanonicalRewayah::Hafs),
            "hafs-to-rewayah-map",
            &raw,
            svc.verse_map(),
        );
        Ok(build_ffi_surah_timing_mapping(
            &numbering,
            false,
            target_rw,
            svc.verse_map(),
        ))
    }

    /// Runs complete `TimingNumberingService` resolution (`Hafs` / `Riwayah` / `Disabled`) on
    /// `timings_json` for `(rewayat_id, surah)`, consulting local discriminating surahs WITHOUT
    /// poisoning the 5-minute retry cooldown when fewer than 3 sample surahs are cached yet.
    pub fn timing_resolve_surah_numbering(
        &self,
        rewayat_id: String,
        surah: u16,
        timings_json: String,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<FfiSurahTimingMapping, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw: Vec<RawAyahTimestamp> = parse_raw_timestamps_json(&timings_json)?
            .into_iter()
            .map(|mut r| {
                if r.surah_number == 0 {
                    r.surah_number = surah;
                }
                r
            })
            .collect();
        let reciter_rw =
            self.resolve_reciter_rewayah_for_id(&rewayat_id, reciter_rewayah_name.as_deref())?;
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        let data_version = self.timestamps_cache_epoch.load(Ordering::Acquire);

        let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        let initial = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: reciter_rw,
                surah,
                entries: &raw,
                set_class: None,
            },
            svc.verse_map(),
        );
        let numbering = self.resolve_numbering_without_poisoning_cooldown(
            &mut svc,
            &rewayat_id,
            surah,
            &raw,
            reciter_rw,
            catalog_surahs.as_deref(),
            now_ms,
        );
        let effective_set_class =
            reciter_rw.and_then(|rw| svc.known_set_class(&rewayat_id, rw, now_ms));
        let arc = Arc::new(numbering);
        svc.cache_numbering(
            SurahNumberingCacheKey {
                rewayat_id,
                surah,
                reciter_rewayah: reciter_rw,
                set_class: effective_set_class,
                data_version,
            },
            Arc::clone(&arc),
        );
        Ok(build_ffi_surah_timing_mapping(
            &arc,
            initial.needs_set_class,
            displayed,
            svc.verse_map(),
        ))
    }

    /// Resolves per-surah `TimingNumbering` directly from locally cached `timestamps_v5.db` /
    /// bundled `timestamps.db` (populating the active in-memory cache without JSON round-trip).
    pub fn timing_resolve_local_surah_numbering(
        &self,
        rewayat_id: String,
        surah: u16,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<Option<FfiSurahTimingMapping>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, needs_set_class)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        let svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        Ok(Some(build_ffi_surah_timing_mapping(
            &numbering,
            needs_set_class,
            displayed,
            svc.verse_map(),
        )))
    }

    /// O(log n) cached lookup of the active translated ayah at `position_ms` for `(rewayat_id, surah)`
    /// with ZERO SQLite reads and ZERO `TimingNumbering` rebuilds on steady-state 20 Hz ticks.
    pub fn timing_lookup_ayah_at_position(
        &self,
        rewayat_id: String,
        surah: u16,
        position_ms: u64,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<Option<FfiMappedAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        Ok(numbering
            .track_position_ms(position_ms, displayed)
            .map(Into::into))
    }

    /// Single-call O(log n) cached Follow-Along tick returning numbering mode, Basmala intro
    /// state, and active translated ayah with ZERO SQLite reads and ZERO per-tick allocations.
    pub fn timing_track_position_cached(
        &self,
        rewayat_id: String,
        surah: u16,
        position_ms: u64,
        reciter_rewayah_name: Option<String>,
        mushaf_rewayah: RewayahId,
    ) -> Result<FfiTrackedPositionResult, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(FfiTrackedPositionResult {
                mode: FfiTimingNumberingMode::Disabled,
                in_basmala_intro: false,
                active_ayah: None,
            });
        };
        let mode = numbering.mode();
        if mode == TimingNumberingMode::Disabled {
            return Ok(FfiTrackedPositionResult {
                mode: FfiTimingNumberingMode::Disabled,
                in_basmala_intro: false,
                active_ayah: None,
            });
        }
        let in_basmala_intro = numbering.is_in_basmala_intro(position_ms);
        if in_basmala_intro {
            return Ok(FfiTrackedPositionResult {
                mode: mode.into(),
                in_basmala_intro: true,
                active_ayah: None,
            });
        }
        let displayed = CanonicalRewayah::from_rewayah_id(mushaf_rewayah);
        let active_ayah = numbering
            .track_position_ms(position_ms, displayed)
            .map(Into::into);
        Ok(FfiTrackedPositionResult {
            mode: mode.into(),
            in_basmala_intro: false,
            active_ayah,
        })
    }

    /// O(log n) word-level timestamp synchronization lookup inside an ayah's word segments.
    pub fn timing_lookup_word_at_position(
        &self,
        segments: Vec<FfiWordTimingSegment>,
        position_ms: u64,
    ) -> Option<FfiWordTimingSegment> {
        let mut rust_segs: Vec<WordTimingSegment> = segments.into_iter().map(Into::into).collect();
        rust_segs.sort_by_key(|s| (s.timestamp_from_ms, s.word_position));
        binary_search_word(&rust_segs, position_ms)
            .copied()
            .map(Into::into)
    }

    /// Returns `true` when `position_ms` falls inside a surah's Basmala intro before verse 1
    /// (`isInBasmalaIntro` 1:1 parity — always `false` for Al-Fatihah 1 and At-Tawbah 9).
    pub fn timing_is_in_basmala_intro(
        &self,
        surah: u16,
        timings: Vec<FfiRawAyahTiming>,
        position_ms: u64,
    ) -> bool {
        let raw: Vec<RawAyahTimestamp> = timings.into_iter().map(Into::into).collect();
        is_in_basmala_intro(&raw, position_ms, surah)
    }

    /// Returns the raw timing entry where playback of `hafs_ayah` starts (including nearest
    /// reciter-verse fallback for Fatiha `1:1` on Warsh/Qalun/Duri/Susi).
    pub fn timing_start_entry_for_hafs_ayah(
        &self,
        rewayat_id: String,
        surah: u16,
        hafs_ayah: u16,
        reciter_rewayah_name: Option<String>,
    ) -> Result<Option<FfiRawAyahTiming>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        Ok(numbering
            .start_entry_for_hafs_ayah(hafs_ayah)
            .map(Into::into))
    }

    /// Returns the inclusive upstream entry-ayah range covering `hafs_ayah` (spanning split
    /// rewayah entries such as Warsh `2:255` -> `253..=254` or Bazzi `112:3` -> `3..=4`).
    pub fn timing_entry_range_for_hafs_ayah(
        &self,
        rewayat_id: String,
        surah: u16,
        hafs_ayah: u16,
        reciter_rewayah_name: Option<String>,
    ) -> Result<Option<FfiEntryAyahRange>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let Some((numbering, _)) = self.get_or_build_cached_local_numbering(
            &rewayat_id,
            surah,
            reciter_rewayah_name.as_deref(),
        )?
        else {
            return Ok(None);
        };
        Ok(numbering
            .entry_range_for_hafs_ayah(hafs_ayah)
            .map(Into::into))
    }

    /// Returns the deterministic discriminating sample surahs used by set-level voting for `rewayah`.
    pub fn timing_discriminating_sample_surahs(&self, rewayah: RewayahId) -> Vec<u16> {
        let Ok(svc) = lock_state(&self.timing_numbering, "timing_numbering") else {
            return Vec::new();
        };
        svc.discriminating_sample_surahs(CanonicalRewayah::from_rewayah_id(rewayah), |_| true)
    }

    /// Returns the deterministic discriminating sample surahs for `(rewayat_id, rewayah)`
    /// filtered by `ReciterCatalog` surah coverage for partial reciters (`MAJOR-4`).
    pub fn timing_discriminating_sample_surahs_for_rewayat(
        &self,
        rewayat_id: String,
        rewayah: RewayahId,
    ) -> Vec<u16> {
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let Ok(svc) = lock_state(&self.timing_numbering, "timing_numbering") else {
            return Vec::new();
        };
        svc.discriminating_sample_surahs(CanonicalRewayah::from_rewayah_id(rewayah), |s| {
            Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
        })
    }

    /// Returns discriminating sample surahs NOT yet cached locally for `(rewayat_id, reciter_rewayah_name)`
    /// when a set-level vote is still needed (consulting catalog `surah_list` for partial reciters,
    /// returning empty if set class is already known or in cooldown).
    pub fn timing_missing_sample_surahs(
        &self,
        rewayat_id: String,
        reciter_rewayah_name: Option<String>,
    ) -> Vec<u16> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let Ok(Some(rw)) =
            self.resolve_reciter_rewayah_for_id(&rewayat_id, reciter_rewayah_name.as_deref())
        else {
            return Vec::new();
        };
        if rw == CanonicalRewayah::Hafs {
            return Vec::new();
        }
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let Ok(mut svc) = lock_state(&self.timing_numbering, "timing_numbering") else {
            return Vec::new();
        };
        svc.missing_discriminating_sample_surahs(
            &rewayat_id,
            rw,
            |s| Self::catalog_allows_surah(catalog_surahs.as_deref(), s),
            |s| self.has_local_surah_timings(&rewayat_id, s),
            now_ms,
        )
    }

    /// Finalizes a set-level numbering vote after fetching missing discriminating sample surahs
    /// into local `timestamps_v5.db` (stamping the 5-minute retry cooldown ONLY if the vote still
    /// has fewer than 3 observations or timed out).
    pub fn timing_complete_set_vote(
        &self,
        rewayat_id: String,
        reciter_rewayah_name: Option<String>,
        timed_out: bool,
    ) -> Result<FfiTimingSetClass, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let Some(rw) =
            self.resolve_reciter_rewayah_for_id(&rewayat_id, reciter_rewayah_name.as_deref())?
        else {
            return Ok(FfiTimingSetClass::Unknown);
        };
        if rw == CanonicalRewayah::Hafs {
            return Ok(FfiTimingSetClass::Hafs);
        }
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let verdict = {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let v = svc.complete_vote_with_loader(
                &rewayat_id,
                rw,
                |s| {
                    Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
                        && self.has_local_surah_timings(&rewayat_id, s)
                },
                |id, s| self.lookup_local_raw_timings(id, s),
                timed_out,
                now_ms,
            );
            svc.invalidate_rewayat(&rewayat_id);
            v
        };
        // Also propagate resolved set class into active Mushaf controller if matching.
        {
            let mut audio = lock_state(&self.audio, "audio")?;
            if audio.mushaf_player().rewayat_id() == rewayat_id {
                audio.mushaf_set_timing_set_class(&rewayat_id, Some(verdict));
            }
        }
        Ok(verdict.into())
    }

    /// Remembers `rewayat_id -> rewayah_name` in `TimingNumberingService` (`timing-set-rewayah`)
    /// and persists the updated map to `UserDb`. Returns the canonical slug remembered, if any.
    pub fn timing_remember_rewayah(
        &self,
        rewayat_id: String,
        rewayah_name: String,
    ) -> Result<Option<String>, BayaanError> {
        let parsed = CanonicalRewayah::resolve_from_name(&rewayah_name);
        let (changed, snapshot_json) = {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let changed = svc.rewayah_memory_mut().set(&rewayat_id, parsed);
            if changed {
                svc.invalidate_resolved_rewayah(&rewayat_id);
                svc.invalidate_rewayat(&rewayat_id);
            }
            let json = if changed {
                Some(
                    serde_json::to_string(&svc.rewayah_memory().to_string_map()).map_err(|e| {
                        BayaanError::SerializationError {
                            message: format!("failed to serialize timing-set-rewayah: {e}"),
                        }
                    })?,
                )
            } else {
                None
            };
            (changed, json)
        };
        if changed && let Some(json) = snapshot_json {
            self.user_db
                .set_preference(REWAYAH_MEMORY_STORAGE_ID, &json, current_unix_ms())?;
        }
        Ok(parsed.map(|r| r.as_slug().to_owned()))
    }

    /// Returns the remembered canonical rewayah slug for `rewayat_id`, if any.
    pub fn timing_get_remembered_rewayah(&self, rewayat_id: String) -> Option<String> {
        let svc = lock_state(&self.timing_numbering, "timing_numbering").ok()?;
        svc.rewayah_memory()
            .get(&rewayat_id)
            .map(|r| r.as_slug().to_owned())
    }

    /// Returns the already-cached set-level classification (`Hafs` / `Riwayah` / `Unknown`) for
    /// `(rewayat_id, reciter_rewayah_name)` without triggering I/O.
    pub fn timing_known_set_class(
        &self,
        rewayat_id: String,
        reciter_rewayah_name: Option<String>,
    ) -> Option<FfiTimingSetClass> {
        let now_ms = current_unix_ms().max(0) as u64;
        let mut svc = lock_state(&self.timing_numbering, "timing_numbering").ok()?;
        let rw = reciter_rewayah_name
            .as_deref()
            .and_then(CanonicalRewayah::resolve_from_name)
            .or_else(|| svc.rewayah_memory().get(&rewayat_id))?;
        svc.known_set_class(&rewayat_id, rw, now_ms).map(Into::into)
    }

    // ── bayaan-content: Adhkar (29 Super-Categories + Daily Progress) ───────

    /// Loads or replaces the Adhkar catalog directly from an `adhkar.json` string.
    pub fn load_adhkar_json(&self, json: String) -> Result<u32, BayaanError> {
        let engine = AdhkarEngine::from_json_str(&json)?;
        let count = engine.all_adhkar().len().min(u32::MAX as usize) as u32;
        *write_lock(&self.adhkar, "adhkar")? = Some(engine);
        Ok(count)
    }

    /// Returns all 29 curated Adhkar super-categories in canonical order.
    pub fn list_adhkar_super_categories(&self) -> Result<Vec<FfiAdhkarSuperCategory>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine
            .super_categories()
            .iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Resolves all subcategory groups and dhikr items inside `super_id` (with audio overrides).
    pub fn get_adhkar_for_super_category(
        &self,
        super_id: String,
    ) -> Result<FfiSuperCategoryAdhkar, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        engine
            .adhkar_for_super_category(&super_id)
            .map(Into::into)
            .ok_or_else(|| BayaanError::NotFound {
                entity: "adhkar_super_category".to_owned(),
                key: super_id,
            })
    }

    /// Searches across super-categories, categories, and dhikr items (Arabic diacritics-aware).
    pub fn search_adhkar(&self, query: String) -> Result<FfiAdhkarSearchResults, BayaanError> {
        self.search_adhkar_limited(query, DEFAULT_ADHKAR_SEARCH_LIMIT)
    }

    /// Searches Adhkar with an explicit result limit per section.
    pub fn search_adhkar_limited(
        &self,
        query: String,
        limit: u32,
    ) -> Result<FfiAdhkarSearchResults, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine.search(&query, limit as usize).into())
    }

    /// Resolves the audio filename and remote fallback URL for `dhikr_id`, applying
    /// per-super-category overrides (such as evening audio filenames).
    pub fn resolve_adhkar_audio(
        &self,
        super_id: Option<String>,
        dhikr_id: String,
    ) -> Result<Option<FfiAdhkarAudioRef>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine
            .resolve_audio(&dhikr_id, super_id.as_deref())
            .map(Into::into))
    }

    /// Increments daily Tasbih progress for `dhikr_id` (scoped to `super_category_id` when set).
    pub fn increment_tasbih(
        &self,
        dhikr_id: String,
        super_category_id: Option<String>,
        date_ymd: String,
        now_ms: i64,
    ) -> Result<FfiTasbihProgress, BayaanError> {
        self.ensure_adhkar()?;
        let progress = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "adhkar.json".to_owned(),
            })?;
            engine
                .increment_tasbih(
                    &self.user_db,
                    &dhikr_id,
                    super_category_id.as_deref(),
                    &date_ymd,
                    now_ms,
                )?
                .into()
        };
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(progress)
    }

    /// Resets daily Tasbih progress for `dhikr_id` on `date_ymd`.
    pub fn reset_tasbih(
        &self,
        dhikr_id: String,
        super_category_id: Option<String>,
        date_ymd: String,
        now_ms: i64,
    ) -> Result<(), BayaanError> {
        self.ensure_adhkar()?;
        {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "adhkar.json".to_owned(),
            })?;
            engine.reset_tasbih(
                &self.user_db,
                &dhikr_id,
                super_category_id.as_deref(),
                &date_ymd,
                now_ms,
            )?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(())
    }

    /// Computes daily Tasbih completion progress across every dhikr inside `super_id`.
    pub fn get_tasbih_daily_progress(
        &self,
        super_id: String,
        date_ymd: String,
    ) -> Result<FfiSuperCategoryDailyProgress, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        engine
            .daily_progress_for_super_category(&self.user_db, &super_id, &date_ymd)
            .map(Into::into)
    }

    /// Returns global daily & lifetime Tasbih streak statistics.
    pub fn get_tasbih_stats(&self, today_ymd: String) -> Result<FfiTasbihStats, BayaanError> {
        self.user_db.tasbih_stats(&today_ymd).map(Into::into)
    }

    /// Increments Adhkar daily progress directly inside `UserDb` using deterministic
    /// [`FfiLocalTimeContext`] (replaces Swift `AdhkarDailyProgressStore`).
    pub fn increment_adhkar_progress(
        &self,
        dhikr_key: String,
        time: FfiLocalTimeContext,
        target_count: u32,
        wrap_at_target: bool,
    ) -> Result<AdhkarDailyEntry, BayaanError> {
        let model = time.to_model()?;
        let entry = self.user_db.increment_adhkar_progress(
            &dhikr_key,
            &model,
            target_count,
            wrap_at_target,
            time.now_unix_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(entry)
    }

    /// Resets a single Adhkar/Tasbih item's daily count for `dhikr_key` on `time.date_ymd()` to 0
    /// without altering its persisted `target_count` (or incrementing when absent).
    pub fn reset_adhkar_progress(
        &self,
        dhikr_key: String,
        time: FfiLocalTimeContext,
    ) -> Result<(), BayaanError> {
        let model = time.to_model()?;
        let date_ymd = model.date_ymd();
        self.user_db
            .reset_tasbih(&dhikr_key, &date_ymd, time.now_unix_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(())
    }

    /// Resets every Adhkar counter recorded for `date_ymd` to zero.
    pub fn reset_all_adhkar_for_date(&self, date_ymd: String) -> Result<u32, BayaanError> {
        let count = self
            .user_db
            .reset_all_adhkar_for_date(&date_ymd, current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(count.min(u32::MAX as usize) as u32)
    }

    /// Returns the complete daily Adhkar progress & streak summary for `time`.
    pub fn get_adhkar_daily_summary(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<AdhkarDailySummary, BayaanError> {
        let model = time.to_model()?;
        self.user_db.get_adhkar_daily_summary(&model)
    }

    /// Returns the deterministic active Adhkar clock window (`Morning` vs `Evening`) for `time`.
    pub fn get_adhkar_time_window(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<AdhkarTimeWindow, BayaanError> {
        let model = time.to_model()?;
        Ok(AdhkarEngine::active_time_window(&model))
    }

    /// Returns the situational highlighted Adhkar super-category ID for `time`
    /// (`"morning-adhkar"`, `"evening-adhkar"`, `"before-sleep"`, or `None` during midday).
    pub fn get_situational_adhkar_super_category(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<Option<String>, BayaanError> {
        let model = time.to_model()?;
        Ok(AdhkarEngine::situational_super_category_id(&model).map(str::to_owned))
    }

    // ── bayaan-content: Reciters Catalog (224+ Reciters) & System Playlists ─

    /// Loads or hot-merges a reciters JSON payload (`[...]`, `{"data": [...]}`) into memory.
    pub fn load_reciters_json(&self, json: String) -> Result<u32, BayaanError> {
        // Ensure bundled `timestamps.db` is open (when available) so hot-loaded reciters receive
        // `has_timestamps` badges even if invoked before `hydrate_background` reaches Stage 4.
        let _ = self.ensure_timestamps();
        // Lock hierarchy Rule 6: snapshot `ts_ids` and DROP `timestamps` before locking `reciters`.
        let ts_ids = self.snapshot_timestamp_rewayat_ids()?;

        let mut guard = write_lock(&self.reciters, "reciters")?;
        if let Some(ref mut catalog) = *guard {
            let _ = catalog.merge_api_json(&json)?;
            if !ts_ids.is_empty() {
                catalog.mark_timestamp_rewayat_ids(&ts_ids);
            }
            self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
            return Ok(catalog.len().min(u32::MAX as usize) as u32);
        }

        let mut catalog = ReciterCatalog::from_json_str(&json, None)?;
        if !ts_ids.is_empty() {
            catalog.mark_timestamp_rewayat_ids(&ts_ids);
        }
        let count = catalog.len().min(u32::MAX as usize) as u32;
        *guard = Some(catalog);
        self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
        Ok(count)
    }

    /// Searches and filters the reciters catalog.
    pub fn search_reciters(
        &self,
        query: Option<String>,
        rewayah_filter: Option<String>,
        style_filter: Option<RecitationStyle>,
        favorites_only: bool,
    ) -> Result<Vec<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let fav_ids: HashSet<String> = if favorites_only {
            self.user_db
                .list_favorite_reciters()?
                .into_iter()
                .map(|f| f.reciter_id)
                .collect()
        } else {
            HashSet::new()
        };
        let filter = ReciterFilter {
            query,
            rewayah_slug: rewayah_filter,
            style: style_filter,
            favorites_only,
            ..ReciterFilter::default()
        };
        Ok(catalog
            .search_and_filter(&filter, &fav_ids)
            .into_iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Looks up a single reciter by ID (falling back to canonical merged reciter ID).
    pub fn get_reciter(&self, id: String) -> Result<Option<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let found = catalog
            .get(&id)
            .or_else(|| catalog.get(canonical_reciter_id(&id)));
        Ok(found.cloned().map(Into::into))
    }

    /// Looks up a single reciter by URL slug (transparently resolving merged legacy slugs such as
    /// `"yaser-salamah"` -> `"yasser-salamah"` via `ReciterCatalog::get_by_slug`).
    pub fn get_reciter_by_slug(
        &self,
        slug: String,
    ) -> Result<Option<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog.get_by_slug(&slug).cloned().map(Into::into))
    }

    /// Returns reciters belonging to one of Bayaan's 7 curated editorial collections.
    pub fn get_reciter_collections(
        &self,
        kind: FfiReciterCollectionKind,
        limit: Option<u32>,
    ) -> Result<Vec<FfiCatalogReciter>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(catalog
            .collection(kind.into(), limit.map(|l| l as usize))
            .into_iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Builds the authoritative MP3 streaming URL (with Cloudflare R2 `?v=` cache-buster).
    pub fn build_surah_audio_url(
        &self,
        reciter_id: String,
        rewayah_id: Option<String>,
        surah: u16,
    ) -> Result<String, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let canonical = canonical_reciter_id(&reciter_id);
        if let Ok(url) = catalog.surah_audio_url(&reciter_id, surah, rewayah_id.as_deref()) {
            return Ok(url);
        }
        if canonical != reciter_id
            && let Ok(url) = catalog.surah_audio_url(canonical, surah, rewayah_id.as_deref())
        {
            return Ok(url);
        }
        if let Some(ref rid) = rewayah_id {
            return catalog.surah_audio_url_for_rewayat(rid, surah);
        }
        Err(BayaanError::NotFound {
            entity: "reciter".to_owned(),
            key: reciter_id,
        })
    }

    /// Builds a direct MP3 streaming URL from an explicit `server_url`, `rewayat_id`, and `surah`.
    pub fn build_surah_audio_url_from_server(
        &self,
        server_url: String,
        rewayat_id: String,
        surah: u16,
    ) -> Result<String, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        Ok(content_build_surah_audio_url(
            &server_url,
            &rewayat_id,
            surah,
        ))
    }

    /// Builds the QuranCDN Word-by-Word audio URL (`https://audio.qurancdn.com/wbw/{S3}_{A3}_{P3}.mp3`).
    pub fn build_wbw_audio_url(
        &self,
        surah: u16,
        ayah: u16,
        word_pos: u16,
    ) -> Result<String, BayaanError> {
        wbw_word_audio_url(VerseKey::new(surah, ayah)?, word_pos)
    }

    /// Builds the canonical 1-based word-only Hafs WBW pronunciation URL matching
    /// `origin/develop` `services/wbw/wordAudio.ts:6-31` (explicitly NOT reading the DB
    /// total-token `audio_url` column).
    pub fn build_wbw_word_audio_url(
        &self,
        surah: u16,
        ayah: u16,
        position: u16,
    ) -> Result<String, BayaanError> {
        build_hafs_word_audio_url(VerseKey::new(surah, ayah)?, position)
    }

    /// Builds the Follow-Along Timestamps CDN URL (`https://cdn.thebayaan.com/timestamps/{rewayah_id}/{surah:03}.json?v=2`).
    pub fn build_timestamps_cdn_url(
        &self,
        rewayah_id: String,
        surah: u16,
    ) -> Result<String, BayaanError> {
        timestamps_cdn_url(&rewayah_id, surah, None)
    }

    /// Lists all 12 curated Bayaan system playlists.
    pub fn list_system_playlists(&self) -> Vec<FfiSystemPlaylistSpec> {
        SYSTEM_PLAYLISTS.iter().map(Into::into).collect()
    }

    /// Compares `remote_version` against persisted `bayaan:lastSeenCatalogVersion`; returns `true`
    /// and updates the watermark (emitting [`FfiEngineEvent::CatalogUpdated`]) when newer.
    pub fn catalog_check_version(&self, remote_version: String) -> Result<bool, BayaanError> {
        let last_seen = self.user_db.get_user_meta(CATALOG_LAST_SEEN_VERSION_KEY)?;
        if catalog_has_newer_version(last_seen.as_deref(), &remote_version) {
            let trimmed = remote_version.trim().to_owned();
            self.user_db
                .set_user_meta(CATALOG_LAST_SEEN_VERSION_KEY, &trimmed)?;
            self.emit_event(FfiEngineEvent::CatalogUpdated {
                catalog_version: trimmed,
            });
            return Ok(true);
        }
        Ok(false)
    }

    /// Reads the persisted `bayaan:lastSeenCatalogVersion` watermark from `UserDb`.
    pub fn catalog_last_seen_version(&self) -> Result<Option<String>, BayaanError> {
        self.user_db.get_user_meta(CATALOG_LAST_SEEN_VERSION_KEY)
    }

    /// Plans an optional `catalogVersionPoll` fetch (`services/catalogVersionPoll.ts`).
    /// Unconfigured endpoints return `should_poll = false` (strict no-op).
    pub fn catalog_plan_version_poll(
        &self,
        endpoint_url: Option<String>,
        last_polled_at_ms: Option<i64>,
        now_ms: i64,
    ) -> FfiCatalogPollPlan {
        catalog_poll_plan(endpoint_url.as_deref(), last_polled_at_ms, now_ms).into()
    }

    /// Evaluates an HTTP response from `catalogVersionEndpoint` against persisted
    /// `bayaan:lastSeenCatalogVersion` (fail-open on non-2xx / malformed payloads).
    pub fn catalog_evaluate_version_poll_response(
        &self,
        http_status: u16,
        body: String,
    ) -> Result<FfiCatalogVersionPollDecision, BayaanError> {
        let last_seen = self.user_db.get_user_meta(CATALOG_LAST_SEEN_VERSION_KEY)?;
        Ok(parse_catalog_version_poll_decision(last_seen.as_deref(), http_status, &body).into())
    }

    /// Restores the in-memory reciters catalog strictly from the bundled `reciters-fallback.json`
    /// (bypassing `reciters_cache.json` and any previously merged API records), preserving
    /// `timestamps.db` capability badges (`F-CT-01` remote killswitch fallback).
    pub fn catalog_restore_bundled_fallback_reciters(&self) -> Result<u32, BayaanError> {
        let paths = read_lock(&self.asset_paths, "asset_paths")?.clone();
        let Some(paths) = paths else {
            return Err(BayaanError::DatabaseNotOpen {
                name: "reciters-fallback.json".to_owned(),
            });
        };
        let _ = self.ensure_timestamps();
        // Lock hierarchy Rule 6: snapshot `ts_ids` and DROP `timestamps` before locking `reciters`.
        let ts_ids = self.snapshot_timestamp_rewayat_ids()?;

        let mut bundled = load_bundled_fallback_reciters_from_paths(&paths).ok_or_else(|| {
            BayaanError::DatabaseNotOpen {
                name: "reciters-fallback.json".to_owned(),
            }
        })?;
        if !ts_ids.is_empty() {
            bundled.mark_timestamp_rewayat_ids(&ts_ids);
        }
        let count = bundled.len().min(u32::MAX as usize) as u32;
        {
            let mut guard = write_lock(&self.reciters, "reciters")?;
            *guard = Some(bundled);
        }
        self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
        self.emit_event(FfiEngineEvent::CatalogUpdated {
            catalog_version: "bundled-fallback".to_owned(),
        });
        Ok(count)
    }

    /// Evaluates a remote killswitch HTTP response (`services/dataService.ts:31-50`).
    ///
    /// When `2xx` and `{"useBackendApi": false}`, automatically restores the bundled
    /// 224-reciter fallback (`reciters-fallback.json`) when bundled assets are configured and
    /// returns `use_backend_api = false`. All errors / non-2xx / other payloads fail open (`true`).
    pub fn catalog_evaluate_killswitch_response(
        &self,
        http_status: u16,
        body: String,
    ) -> Result<FfiCatalogKillswitchResult, BayaanError> {
        let decision = parse_backend_killswitch_http_response(http_status, &body);
        if decision.fallback_to_bundled {
            match self.catalog_restore_bundled_fallback_reciters() {
                Ok(count) => {
                    return Ok(FfiCatalogKillswitchResult {
                        use_backend_api: false,
                        fallback_applied: true,
                        active_reciter_count: count,
                    });
                }
                Err(BayaanError::DatabaseNotOpen { .. }) => {
                    let count = read_lock(&self.reciters, "reciters")?
                        .as_ref()
                        .map_or(0, |cat| cat.len().min(u32::MAX as usize) as u32);
                    return Ok(FfiCatalogKillswitchResult {
                        use_backend_api: false,
                        fallback_applied: false,
                        active_reciter_count: count,
                    });
                }
                Err(err) => return Err(err),
            }
        }
        let count = read_lock(&self.reciters, "reciters")?
            .as_ref()
            .map_or(0, |cat| cat.len().min(u32::MAX as usize) as u32);
        Ok(FfiCatalogKillswitchResult {
            use_backend_api: true,
            fallback_applied: false,
            active_reciter_count: count,
        })
    }

    /// Computes whether optional live API reciter catalog sync is configured and due right now
    /// (`services/dataService.ts:64-80, 240, 406-413`).
    pub fn catalog_plan_api_sync(
        &self,
        api_base_url: Option<String>,
        api_key: Option<String>,
        killswitch_url: Option<String>,
        last_refresh_at_ms: Option<i64>,
        is_disrupted: bool,
        now_ms: i64,
    ) -> FfiCatalogApiSyncPlan {
        catalog_api_sync_plan(
            api_base_url.as_deref(),
            api_key.as_deref(),
            killswitch_url.as_deref(),
            last_refresh_at_ms,
            is_disrupted,
            now_ms,
        )
        .into()
    }

    /// Builds `{api_base_url}/v1/reciters?page={page}&limit={limit}` (`services/dataService.ts:149`).
    pub fn catalog_build_reciters_api_page_url(
        &self,
        api_base_url: String,
        page: u32,
        limit: u32,
    ) -> Option<String> {
        build_reciters_api_page_url(&api_base_url, page, limit)
    }

    /// Extracts the next page number from a paginated `/v1/reciters` JSON envelope (`dataService.ts:165-167`).
    pub fn catalog_parse_reciters_api_next_page(
        &self,
        page_json: String,
        current_page: u32,
    ) -> Option<u32> {
        parse_reciters_api_next_page(&page_json, current_page)
    }

    /// Rewrites any merged legacy reciter IDs in `UserDb` favorites, playlists, uploads,
    /// downloads, and listening history using canonical `RECITER_MERGES`. Returns the total
    /// number of migrated rows.
    pub fn apply_reciter_merges(&self) -> Result<u32, BayaanError> {
        let mut updated = 0u32;

        // 1. Atomic remap across favorite_reciters, favorite_surahs, playlist_items,
        //    user_uploads, and downloaded_surahs.
        for merge in RECITER_MERGES {
            let report = self.user_db.remap_reciter_id(merge.from_id, merge.to_id)?;
            let count = report
                .favorite_reciters_updated
                .saturating_add(report.favorite_surahs_updated)
                .saturating_add(report.playlist_items_updated)
                .saturating_add(report.user_uploads_updated)
                .saturating_add(report.downloaded_surahs_updated);
            updated = updated.saturating_add(count.min(u32::MAX as usize) as u32);
        }

        // 2. Listening history
        let history = self.user_db.list_listening_history(500)?;
        for mut entry in history {
            let target = canonical_reciter_id(&entry.reciter_id);
            if target != entry.reciter_id {
                let old_id = entry.id.clone();
                let _ = self.user_db.remove_listening_history_entry(&old_id)?;
                entry.reciter_id = target.to_owned();
                entry.id = format!(
                    "hist:{}:{}:{}",
                    entry.reciter_id,
                    entry.rewayat_id.as_deref().unwrap_or(""),
                    entry.surah_number.unwrap_or(0)
                );
                self.user_db.record_listening_history(&entry, false)?;
                updated = updated.saturating_add(1);
            }
        }

        if updated > 0 {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::FavoriteReciters,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::Downloads,
                FfiUserDataDomain::RecentlyPlayed,
            ]);
        }
        Ok(updated)
    }

    // ── bayaan-content: Multi-Translation, O(N) Multi-Tafseer & Recommended ─

    /// Lists the merged Translation catalog manifest (bundled + 117 curated + custom), ranked for `lang`.
    pub fn list_translation_catalog(
        &self,
        lang: Option<LanguageCode>,
    ) -> Result<Vec<FfiTranslationCatalogEntry>, BayaanError> {
        self.ensure_translations()?;
        let guard = read_lock(&self.translations, "translations")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "translations.db".to_owned(),
        })?;
        Ok(engine.catalog(lang)?.into_iter().map(Into::into).collect())
    }

    /// Fetches translations for `(surah, ayah)` across multiple active `edition_ids` in caller order.
    pub fn get_verse_translations(
        &self,
        surah: u16,
        ayah: u16,
        edition_ids: Vec<String>,
    ) -> Result<Vec<FfiVerseTranslation>, BayaanError> {
        self.ensure_translations()?;
        let guard = read_lock(&self.translations, "translations")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "translations.db".to_owned(),
        })?;
        let vk = VerseKey::new(surah, ayah)?;
        let refs: Vec<&str> = edition_ids.iter().map(String::as_str).collect();
        Ok(engine
            .get_verse_translations(vk, &refs)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Imports a translation JSON payload (`"saheeh"`, `"clear-quran"`, or AlQuran.cloud `/v1/quran/{id}`).
    pub fn import_translation_json(
        &self,
        edition_id: String,
        json: String,
    ) -> Result<u32, BayaanError> {
        self.ensure_translations()?;
        let guard = read_lock(&self.translations, "translations")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "translations.db".to_owned(),
        })?;
        let now_ms = current_unix_ms();
        let count = match edition_id.as_str() {
            "saheeh" => engine.import_saheeh_json_str(&json, now_ms)?,
            "clear-quran" => engine.import_clear_quran_json_str(&json, now_ms)?,
            _ => engine.import_alquran_cloud_json_str(&json, now_ms)?,
        };
        Ok(count.min(u32::MAX as usize) as u32)
    }

    /// Removes a downloaded translation edition from `translations.db` (and FTS index).
    pub fn delete_downloaded_translation(&self, edition_id: String) -> Result<bool, BayaanError> {
        self.ensure_translations()?;
        let deleted = {
            let guard = read_lock(&self.translations, "translations")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "translations.db".to_owned(),
            })?;
            engine.delete_translation(&edition_id)?
        };
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(deleted)
    }

    /// FTS5 full-text search across installed translations (with cooperative cancellation).
    #[uniffi::method(default(cancel = None))]
    pub fn search_translations(
        &self,
        query: String,
        edition_ids: Vec<String>,
        limit: u32,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiTranslationSearchHit>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_translations()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.translations, "translations")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "translations.db".to_owned(),
        })?;
        let refs: Vec<&str> = edition_ids.iter().map(String::as_str).collect();
        let scope = if refs.is_empty() {
            None
        } else {
            Some(refs.as_slice())
        };
        let hits: Vec<FfiTranslationSearchHit> = engine
            .search(&query, scope, None, limit as usize, 0)?
            .into_iter()
            .map(Into::into)
            .collect();
        check_cancelled(&cancel)?;
        Ok(hits)
    }

    /// Lists the unified Tafseer catalog manifest (20 curated + custom), ranked for `lang`.
    pub fn list_tafseer_catalog(
        &self,
        lang: Option<LanguageCode>,
    ) -> Result<Vec<FfiTafseerCatalogEntry>, BayaanError> {
        self.ensure_tafseer()?;
        let guard = read_lock(&self.tafseer, "tafseer")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "tafaseer.db".to_owned(),
        })?;
        Ok(engine.catalog(lang)?.into_iter().map(Into::into).collect())
    }

    /// Fetches sanitized & structured tafaseer for `(surah, ayah)` across multiple `edition_ids`.
    pub fn get_verse_tafaseer(
        &self,
        surah: u16,
        ayah: u16,
        edition_ids: Vec<String>,
    ) -> Result<Vec<FfiVerseTafseer>, BayaanError> {
        self.ensure_tafseer()?;
        let guard = read_lock(&self.tafseer, "tafseer")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "tafaseer.db".to_owned(),
        })?;
        let vk = VerseKey::new(surah, ayah)?;
        let refs: Vec<&str> = edition_ids.iter().map(String::as_str).collect();
        Ok(engine
            .get_verse_tafaseer(vk, &refs)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Incrementally imports a single chapter JSON payload (Quran.com v4 `/tafsirs/{id}/by_chapter/{ch}`
    /// or compact JSON) into `edition_id` in **O(chapter_size)** time via
    /// [`TafseerEngine::save_tafseer_chapter`] without accumulating chapters in RAM or rewriting
    /// previously imported surahs.
    pub fn import_tafseer_chapter_json(
        &self,
        edition_id: String,
        surah: u16,
        json: String,
    ) -> Result<u32, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let chapter_verses = parse_tafseer_chapter_or_compact(&json)?;
        let meta = resolve_tafseer_meta(&edition_id);

        self.ensure_tafseer()?;
        let guard = read_lock(&self.tafseer, "tafseer")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "tafaseer.db".to_owned(),
        })?;
        let written =
            engine.save_tafseer_chapter(&meta, surah, &chapter_verses, current_unix_ms())?;
        Ok(written.min(u32::MAX as usize) as u32)
    }

    /// Parses ALL paginated Quran.com v4 JSON responses (`page=1..N`) for a single surah,
    /// links grouped empty/null verses across page boundaries, and persists the full chapter
    /// atomically in one `save_tafseer_chapter` transaction so earlier pages are never
    /// overwritten (`M8-B1`).
    pub fn import_tafseer_chapter_pages_json(
        &self,
        edition_id: String,
        surah: u16,
        pages_json: Vec<String>,
    ) -> Result<u32, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let chapter_verses = parse_tafseer_chapter_pages_or_compact(&pages_json)?;
        let meta = resolve_tafseer_meta(&edition_id);

        self.ensure_tafseer()?;
        let guard = read_lock(&self.tafseer, "tafseer")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "tafaseer.db".to_owned(),
        })?;
        let written =
            engine.save_tafseer_chapter(&meta, surah, &chapter_verses, current_unix_ms())?;
        Ok(written.min(u32::MAX as usize) as u32)
    }

    /// Extracts `pagination.next_page` from a Quran.com v4 chapter tafseer JSON response
    /// (`None` on the final page or when `next_page` is absent/`null`) (`M8-B1`).
    pub fn tafseer_chapter_next_page(&self, page_json: String) -> Result<Option<u32>, BayaanError> {
        TafseerEngine::extract_quran_com_next_page(&page_json)
    }

    /// Removes a downloaded tafseer edition from `tafaseer.db` (and FTS index).
    pub fn delete_downloaded_tafseer(&self, edition_id: String) -> Result<bool, BayaanError> {
        self.ensure_tafseer()?;
        let deleted = {
            let guard = read_lock(&self.tafseer, "tafseer")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "tafaseer.db".to_owned(),
            })?;
            engine.delete_tafseer(&edition_id)?
        };
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(deleted)
    }

    /// Returns PR #589 smart language-specific recommended Translation & Tafseer defaults and
    /// pending offline downloads for `lang`.
    pub fn get_recommended_content(
        &self,
        lang: LanguageCode,
    ) -> Result<FfiRecommendedContent, BayaanError> {
        self.ensure_translations()?;
        self.ensure_tafseer()?;
        let installed_trans = read_lock(&self.translations, "translations")?
            .as_ref()
            .ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "translations.db".to_owned(),
            })?
            .installed_edition_ids()?;
        let installed_tf = read_lock(&self.tafseer, "tafseer")?
            .as_ref()
            .ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "tafaseer.db".to_owned(),
            })?
            .installed_edition_ids()?;
        let rec = recommended_content_for_language(lang);
        let pending = pending_recommended_downloads(lang, &installed_trans, &installed_tf);

        Ok(FfiRecommendedContent {
            language: rec.language,
            translation_id: rec.translation_id.map(str::to_owned),
            tafseer_id: rec.tafseer_id.map(str::to_owned),
            needs_translation: rec.needs_translation,
            default_active_translations: default_active_translations(lang, &installed_trans),
            default_active_tafseer: default_active_tafseer(lang, &installed_tf),
            has_pending_downloads: pending.has_pending_downloads,
            pending_translation_id: pending.translation.map(|t| t.identifier.to_owned()),
            pending_tafseer_id: pending.tafseer.map(|t| t.identifier.to_owned()),
        })
    }

    // ── Unified Deterministic Audio & Microphone Arbitration (M-3) ──────────

    /// Enters or exits exclusive Tilawa / Hifz microphone capture (`FFI_SPEC.md` §3.5).
    ///
    /// Atomically pauses `Main`, `Mushaf`, `Adhkar`, stops `Word`, pauses audible `Ambient`
    /// overlay tracks, and emits `ConfigureAudioSession { mode: MicCapture | Playback }`.
    pub fn set_mic_active(&self, active: bool) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let (changed, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            let before_seq = audio.transition_seq();
            let t = audio.set_mic_active(active);
            (t.transition_seq != before_seq, t.into())
        };
        if changed {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Returns a read-only unified snapshot across all audio channels, ambient mixer, and mic state.
    pub fn audio_unified_snapshot(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.snapshot().into())
    }

    /// Dispatches a [`PlayerCommand`] into Rust's unified audio state machine, consulting local
    /// timestamps (`timestamps_v5.db` / bundled `timestamps.db`) if Mushaf handles `SkipNext`/`SkipPrevious`.
    pub fn audio_unified_dispatch(
        &self,
        command: PlayerCommand,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let rewayat_hints = match &command {
            PlayerCommand::LoadQueue { tracks, .. } => {
                self.resolve_catalog_rewayat_names_for_tracks(tracks)
            }
            _ => Vec::new(),
        };
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in rewayat_hints {
                audio.register_rewayat_name(id, name);
            }
            audio.dispatch_command_with_lookup(command, |rw, s| {
                self.lookup_local_mushaf_timings(rw, s)
            })
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Loads a track queue onto `source` atomically in the unified audio state machine.
    pub fn audio_unified_load_queue(
        &self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        self.audio_unified_dispatch(PlayerCommand::LoadQueue {
            source,
            tracks,
            start_index,
            auto_play,
        })
    }

    /// Starts a structured Hisnul Muslim Adhkar playback session atomically.
    pub fn audio_unified_start_adhkar_session(
        &self,
        category_id: String,
        category_title: String,
        items: Vec<FfiAdhkarItemSpec>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let specs: Vec<AdhkarItemSpec> = items.into_iter().map(Into::into).collect();
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .start_adhkar_session(
                    category_id,
                    category_title,
                    specs,
                    start_index as usize,
                    auto_play,
                )?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Syncs playback position (ms) into the unified state machine (never emits `AudioTransition` spam).
    ///
    /// Automatically evaluates Rust-owned Main/Queue [`RepeatStudioController`] with the 2,000 ms
    /// seek-settle guard when active.
    pub fn audio_unified_sync_position_ms(
        &self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let mut audio = lock_state(&self.audio, "audio")?;
        Ok(audio
            .sync_position_ms_at(source, position_ms, Some(now_ms), true)
            .into())
    }

    /// Notifies the unified state machine that `source` finished loading and is ready/playing.
    pub fn audio_unified_on_track_ready(
        &self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ready(source, duration_ms).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Notifies the unified state machine that the active track on `source` ended naturally.
    pub fn audio_unified_on_track_ended(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ended_at(source, Some(now_ms)).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Notifies the unified state machine that `source` failed to load.
    pub fn audio_unified_on_load_failed(
        &self,
        source: AudioSourceKind,
        error_message: String,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_load_failed(source, error_message).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Notifies the unified state machine of native buffering transitions on `source`
    /// (`PlaybackStatus::Buffering` <-> `PlaybackStatus::Playing`).
    pub fn audio_unified_on_buffering(
        &self,
        source: AudioSourceKind,
        buffering: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let (changed, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            let before_seq = audio.transition_seq();
            let t = audio.on_buffering(source, buffering);
            (t.transition_seq != before_seq, t.into())
        };
        if changed {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Records an external OS pause (headphones unplugged, call, another app) on `source`
    /// without emitting a redundant imperative `Pause` effect (`audio_contract_reference.json:157`).
    pub fn audio_unified_on_external_pause(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let (changed, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            let before_seq = audio.transition_seq();
            let t = audio.on_external_pause(source);
            (t.transition_seq != before_seq, t.into())
        };
        if changed {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Configures one of the 7 concurrent ambient overlay tracks without stealing `active_channel`
    /// or lock-screen ownership (and never starting audio while `MicActive` is true).
    pub fn audio_set_ambient(
        &self,
        sound_id: FfiAmbientSoundId,
        volume: f32,
        enabled: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_ambient(sound_id.into(), volume, enabled).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Stops and disables all 7 ambient overlay tracks without touching primary playback.
    pub fn audio_stop_all_ambient(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.stop_all_ambient().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Configures or cancels the sleep timer (`EndOfSurah` or `Minutes`).
    pub fn audio_set_sleep_timer(
        &self,
        mode: Option<FfiSleepTimerMode>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_sleep_timer(mode.map(Into::into))?.into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Advances a `Minutes` sleep timer by `elapsed_ms`, pausing all playback channels on expiry.
    pub fn audio_on_sleep_timer_tick(
        &self,
        elapsed_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_sleep_timer_tick(elapsed_ms).into()
        };
        if !transition.effects.is_empty() {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Plays an ephemeral Word Study pronunciation clip (atomically pausing competing playback/mic).
    pub fn audio_play_word(
        &self,
        verse_key: VerseKey,
        position: u16,
        url_override: Option<String>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.play_word(verse_key, position, url_override)?.into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Marks the active Word Study pronunciation clip as finished.
    pub fn audio_on_word_ended(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_word_ended().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Explicitly stops any active Word Study pronunciation clip.
    pub fn audio_stop_word(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.stop_word().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    // ── Legacy Coordinator Projections (Android CI Backward Compatibility) ──

    /// Dispatches a [`PlayerCommand`] into Rust's unified audio state machine, returning the
    /// backward-compatible [`FfiAudioTransition`] projection.
    pub fn audio_dispatch(
        &self,
        command: PlayerCommand,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let rewayat_hints = match &command {
            PlayerCommand::LoadQueue { tracks, .. } => {
                self.resolve_catalog_rewayat_names_for_tracks(tracks)
            }
            _ => Vec::new(),
        };
        let raw_unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in rewayat_hints {
                audio.register_rewayat_name(id, name);
            }
            audio.dispatch_command_with_lookup(command, |rw, s| {
                self.lookup_local_mushaf_timings(rw, s)
            })
        };
        let unified = self.finalize_mushaf_timing_vote_if_local(raw_unified)?;
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: unified.into(),
        });
        Ok(legacy)
    }

    /// Convenience helper loading a track queue onto `source` (backward-compatible projection).
    pub fn audio_load_queue(
        &self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiAudioTransition, BayaanError> {
        self.audio_dispatch(PlayerCommand::LoadQueue {
            source,
            tracks,
            start_index,
            auto_play,
        })
    }

    /// Starts a structured Hisnul Muslim Adhkar session (backward-compatible projection).
    pub fn audio_start_adhkar_session(
        &self,
        category_id: String,
        category_title: String,
        items: Vec<FfiAdhkarItemSpec>,
        start_index: u32,
        auto_play: bool,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let specs: Vec<AdhkarItemSpec> = items.into_iter().map(Into::into).collect();
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.start_adhkar_session(
                category_id,
                category_title,
                specs,
                start_index as usize,
                auto_play,
            )?
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: unified.into(),
        });
        Ok(legacy)
    }

    /// Returns the authoritative current [`PlaybackState`] snapshot.
    pub fn audio_state(&self) -> Result<PlaybackState, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.playback_state())
    }

    /// Returns the authoritative remote transport capabilities.
    pub fn audio_remote_capabilities(&self) -> Result<FfiRemoteCapabilities, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.remote_capabilities().into())
    }

    /// Returns the authoritative lock-screen metadata for the active primary audio owner.
    pub fn audio_lock_screen_metadata(&self) -> Result<Option<LockScreenMetadata>, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.lock_screen_metadata())
    }

    /// Syncs the native player's current playback position (ms) into the unified state machine.
    pub fn audio_sync_position_ms(
        &self,
        source: AudioSourceKind,
        position_ms: u64,
    ) -> Result<Vec<FfiAudioEffect>, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let mut audio = lock_state(&self.audio, "audio")?;
        let unified = audio.sync_position_ms_at(source, position_ms, Some(now_ms), true);
        Ok(legacy_transition_from_unified(&unified).effects)
    }

    /// Notifies the unified state machine that `source` finished preparing and is ready/playing.
    pub fn audio_on_track_ready(
        &self,
        source: AudioSourceKind,
        duration_ms: u64,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ready(source, duration_ms)
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: unified.into(),
        });
        Ok(legacy)
    }

    /// Notifies the unified state machine that the active track on `source` finished playing.
    pub fn audio_on_track_ended(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_track_ended_at(source, Some(now_ms))
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: unified.into(),
        });
        Ok(legacy)
    }

    /// Notifies the unified state machine that `source` failed to load.
    pub fn audio_on_load_failed(
        &self,
        source: AudioSourceKind,
        error_message: String,
    ) -> Result<FfiAudioTransition, BayaanError> {
        let unified = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.on_load_failed(source, error_message)
        };
        let legacy = legacy_transition_from_unified(&unified);
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: unified.into(),
        });
        Ok(legacy)
    }

    // ── Mushaf Ayah-by-Ayah Playback (Unified + Offline Local Timestamps) ───

    /// Starts Mushaf ayah-by-ayah playback atomically, consulting local `timestamps_v5.db` /
    /// bundled `timestamps.db` BEFORE CDN `FetchTimestamps`, auto-resolving `reciter_id` from
    /// `ReciterCatalog` for offline MP3 lookup, and running set-level voting ONLY when required.
    pub fn mushaf_player_start(
        &self,
        req: FfiMushafPlaybackRequest,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let mut cfg: MushafPlaybackConfig = req.into();

        // Auto-resolve catalog `reciter_id` when omitted so offline downloaded MP3s resolve locally (`BLOCKER-2`).
        if cfg
            .reciter_id
            .as_deref()
            .is_none_or(|id| id.trim().is_empty())
        {
            let _ = self.ensure_reciters();
            let guard = read_lock(&self.reciters, "reciters")?;
            if let Some(catalog) = guard.as_ref()
                && let Some((reciter, _)) = catalog.find_rewayat(&cfg.rewayat_id)
            {
                cfg.reciter_id = Some(reciter.id.clone());
            }
        }

        // Resolve reciter rewayah & ALREADY-KNOWN set class BEFORE locking `audio` (Rule 7).
        // Do NOT run set-level voting unconditionally here — only vote if `decision.needs_set_class`
        // actually fires (preventing 5-minute cooldown poisoning on cold caches, `MAJOR-1`).
        let resolved_rw = self
            .resolve_reciter_rewayah_for_id(&cfg.rewayat_id, cfg.reciter_rewayah_name.as_deref())?;
        if cfg.reciter_rewayah_name.is_none()
            && let Some(rw) = resolved_rw
        {
            cfg.reciter_rewayah_name = Some(rw.as_slug().to_owned());
        }
        let known_set_class = match resolved_rw {
            Some(rw) if rw != CanonicalRewayah::Hafs => {
                let now_ms = current_unix_ms().max(0) as u64;
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                svc.known_set_class(&cfg.rewayat_id, rw, now_ms)
            }
            _ => None,
        };
        let catalog_surahs = self.snapshot_catalog_available_surahs(&cfg.rewayat_id);

        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_set_timing_set_class(&cfg.rewayat_id, known_set_class);
            audio.mushaf_set_available_surahs(&cfg.rewayat_id, catalog_surahs);
            audio.mushaf_start_with_lookup(cfg, |rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Feeds downloaded CDN timestamps JSON into the active Mushaf playback session and
    /// best-effort persists them into local `timestamps_v5.db` for future offline cross-surah use.
    pub fn mushaf_player_provide_timestamps_json(
        &self,
        rewayat_id: String,
        surah: u16,
        json: String,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let parsed_raw: Vec<RawAyahTimestamp> = parse_raw_timestamps_json(&json)?
            .into_iter()
            .map(|mut r| {
                if r.surah_number == 0 {
                    r.surah_number = surah;
                }
                r
            })
            .collect();
        // Persist best-effort into local `timestamps_v5.db` BEFORE acquiring `audio`.
        if !parsed_raw.is_empty()
            && let Ok(guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = guard.as_ref()
        {
            let rows: Vec<RawAyahTiming> = parsed_raw
                .iter()
                .map(|r| RawAyahTiming {
                    surah: r.surah_number,
                    ayah: r.ayah_number,
                    timestamp_from_ms: r.timestamp_from_ms,
                    timestamp_to_ms: r.timestamp_to_ms,
                    duration_ms: r.duration_ms,
                })
                .collect();
            if db
                .write_surah_timings(
                    &rewayat_id,
                    surah,
                    &rows,
                    "r2",
                    current_unix_ms(),
                    TIMESTAMP_DATA_VERSION,
                )
                .is_ok()
            {
                self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
            }
        }
        // Check already-known set class BEFORE locking `audio` (Rule 7).
        let known_set_class = {
            let resolved_rw = self.resolve_reciter_rewayah_for_id(&rewayat_id, None)?;
            match resolved_rw {
                Some(rw) if rw != CanonicalRewayah::Hafs => {
                    let now_ms = current_unix_ms().max(0) as u64;
                    let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                    svc.known_set_class(&rewayat_id, rw, now_ms)
                }
                _ => None,
            }
        };
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let mushaf_timings: Vec<MushafAyahTiming> = parsed_raw
            .into_iter()
            .map(|r| MushafAyahTiming {
                ayah: r.ayah_number,
                start_ms: r.timestamp_from_ms,
                end_ms: r.timestamp_to_ms,
            })
            .collect();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            if known_set_class.is_some() {
                audio.mushaf_set_timing_set_class(&rewayat_id, known_set_class);
            }
            if catalog_surahs.is_some() {
                audio.mushaf_set_available_surahs(&rewayat_id, catalog_surahs);
            }
            audio.mushaf_provide_timestamps(&rewayat_id, surah, mushaf_timings)
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Completes a Mushaf set-level timing vote after fetching missing discriminating sample
    /// surahs into local `timestamps_v5.db` (or on 5-second timeout/offline failure), activating
    /// any waiting surah (`MAJOR-1`).
    pub fn mushaf_player_complete_timing_vote(
        &self,
        rewayat_id: String,
        timed_out: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let reciter_rw = {
            let from_mushaf = {
                let audio = lock_state(&self.audio, "audio")?;
                if audio.mushaf_player().rewayat_id() == rewayat_id {
                    audio.mushaf_player().reciter_rewayah()
                } else {
                    None
                }
            };
            match from_mushaf {
                Some(rw) => Some(rw),
                None => self.resolve_reciter_rewayah_for_id(&rewayat_id, None)?,
            }
        };
        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let now_ms = current_unix_ms().max(0) as u64;
        let verdict = match reciter_rw {
            Some(CanonicalRewayah::Hafs) => TimingSetClass::Hafs,
            Some(rw) => {
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                let v = svc.complete_vote_with_loader(
                    &rewayat_id,
                    rw,
                    |s| {
                        Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
                            && self.has_local_surah_timings(&rewayat_id, s)
                    },
                    |id, s| self.lookup_local_raw_timings(id, s),
                    timed_out,
                    now_ms,
                );
                svc.invalidate_rewayat(&rewayat_id);
                v
            }
            None => TimingSetClass::Unknown,
        };
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .mushaf_complete_timing_vote(&rewayat_id, verdict)
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Updates verse and range repeat counts on the Mushaf A-B repeat studio (cleanly resetting
    /// play counters).
    pub fn mushaf_player_set_repeat_counts(
        &self,
        verse_repeat: u32,
        range_repeat: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .mushaf_set_repeat_counts(verse_repeat, range_repeat)
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Updates or clears the inclusive A-B verse range on the Mushaf player (cleanly resetting
    /// play counters).
    pub fn mushaf_player_set_range(
        &self,
        range_start_surah: Option<u16>,
        range_start_ayah: Option<u16>,
        range_end_surah: Option<u16>,
        range_end_ayah: Option<u16>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let start = match (range_start_surah, range_start_ayah) {
            (Some(s), Some(a)) => Some(MushafVerseEndpoint { surah: s, ayah: a }),
            _ => None,
        };
        let end = match (range_end_surah, range_end_ayah) {
            (Some(s), Some(a)) => Some(MushafVerseEndpoint { surah: s, ayah: a }),
            _ => None,
        };
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_set_range(start, end).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Handles a Mushaf audio or timestamp load failure (`#503` Invariant 5), cleanly stopping
    /// Mushaf and restoring the prior owner (`Main` or `Adhkar`) in `Paused` state when available.
    pub fn mushaf_player_on_load_failed(
        &self,
        error_message: String,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_on_load_failed(error_message).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Advances Mushaf follow-along tick, consulting local timestamps BEFORE CDN on cross-surah
    /// range loops. Emits [`FfiEngineEvent::AudioTransition`] ONLY when discrete effects occur.
    pub fn mushaf_player_tick(
        &self,
        position_ms: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_tick_with_lookup(position_ms, |rw, s| {
                self.lookup_local_mushaf_timings(rw, s)
            })
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        if !transition.effects.is_empty() {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Steps Mushaf playback to the next verse, consulting local timestamps offline across surahs.
    pub fn mushaf_player_next_verse(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_next_verse_with_lookup(|rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Steps Mushaf playback to the previous verse, consulting local timestamps offline across surahs.
    pub fn mushaf_player_previous_verse(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_previous_verse_with_lookup(|rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Handles natural end-of-surah in Mushaf playback, consulting local timestamps offline
    /// BEFORE falling back to CDN `FetchTimestamps`.
    pub fn mushaf_player_on_surah_ended(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let raw_transition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_on_surah_ended_with_lookup(|rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let transition: FfiUnifiedAudioTransition = self
            .finalize_mushaf_timing_vote_if_local(raw_transition)?
            .into();
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Updates playback rate on the Mushaf player.
    pub fn mushaf_player_set_rate(
        &self,
        rate: f32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_set_rate(rate).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Pauses the active Mushaf playback session.
    pub fn mushaf_player_pause(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_pause().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Resumes a paused Mushaf playback session (atomically pausing competing playback/mic).
    pub fn mushaf_player_resume(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_resume().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Stops and clears the Mushaf playback session.
    pub fn mushaf_player_stop(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.mushaf_stop().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    // ── Queue Management, Shuffle, Repeat, CarPlay, Presets & Rewayah Notices (M4) ──

    /// Returns a snapshot of `source`'s audio queue (`Main` or `Mushaf`).
    pub fn audio_queue_snapshot(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiAudioQueueSnapshot, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        let Some((queue, repeat_mode)) = audio.queue_for(source) else {
            return Ok(FfiAudioQueueSnapshot {
                tracks: Vec::new(),
                current_index: 0,
                shuffled: false,
                repeat_mode: bayaan_models::RepeatMode::Off,
            });
        };
        Ok(FfiAudioQueueSnapshot {
            tracks: queue.tracks().to_vec(),
            current_index: queue.current_index().min(u32::MAX as usize) as u32,
            shuffled: queue.is_shuffled(),
            repeat_mode,
        })
    }

    /// Inserts `track` immediately after the currently playing track on `source` ("Play Next").
    pub fn audio_queue_play_next(
        &self,
        source: AudioSourceKind,
        track: AudioTrack,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let hints = self.resolve_catalog_rewayat_names_for_tracks(std::slice::from_ref(&track));
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in hints {
                audio.register_rewayat_name(id, name);
            }
            audio.queue_play_next(source, track).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Appends `tracks` to the tail of `source`'s queue ("Add to Queue").
    pub fn audio_queue_add(
        &self,
        source: AudioSourceKind,
        tracks: Vec<AudioTrack>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let hints = self.resolve_catalog_rewayat_names_for_tracks(&tracks);
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            for (id, name) in hints {
                audio.register_rewayat_name(id, name);
            }
            audio.queue_add(source, tracks).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Removes the track at `index` from `source`'s queue.
    pub fn audio_queue_remove(
        &self,
        source: AudioSourceKind,
        index: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_remove(source, index as usize).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Reorders `source`'s queue by moving the item at `from_index` to `to_index`.
    pub fn audio_queue_reorder(
        &self,
        source: AudioSourceKind,
        from_index: u32,
        to_index: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .queue_reorder(source, from_index as usize, to_index as usize)?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Jumps directly to `index` in `source`'s queue.
    pub fn audio_queue_jump_to(
        &self,
        source: AudioSourceKind,
        index: u32,
        auto_play: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .queue_jump_to(source, index as usize, auto_play)?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Clears `source`'s queue completely and stops playback if `source` is active.
    pub fn audio_queue_clear(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_clear(source).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Atomically removes all upcoming tracks strictly after `current_index` ("Clear Up Next").
    pub fn audio_queue_clear_up_next(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_clear_up_next(source).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Fisher-Yates shuffles `source`'s queue keeping the current track pinned at index 0.
    pub fn audio_queue_shuffle(
        &self,
        source: AudioSourceKind,
        seed: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_shuffle(source, seed).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Restores `source`'s original pre-shuffle queue order while keeping the current track selected.
    pub fn audio_queue_unshuffle(
        &self,
        source: AudioSourceKind,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_unshuffle(source).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Shuffles ONLY tracks strictly after the current track ("Shuffle Up Next").
    pub fn audio_queue_shuffle_up_next(
        &self,
        source: AudioSourceKind,
        seed: u64,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.queue_shuffle_up_next(source, seed).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Cycles the active channel's repeat mode (`Off -> All -> One -> Off`).
    pub fn audio_cycle_repeat_mode(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.cycle_repeat_mode().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Configures a Hifz verse A-B repeat range on `source`.
    pub fn audio_set_verse_repeat_range(
        &self,
        source: AudioSourceKind,
        start: VerseKey,
        end: VerseKey,
        remaining_repeats: u32,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .set_verse_repeat_range(source, start, end, remaining_repeats)?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Starts or reconfigures Rust-owned Main/Queue Verse A-B Repeat Studio (`MAJOR-3`),
    /// resolving `TimingNumbering` (including non-Hafs split/merged verses) and arming the
    /// 2,000 ms seek-settle guard atomically in Rust.
    pub fn audio_repeat_studio_start(
        &self,
        req: FfiRepeatStudioRequest,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(req.surah)?;
        let target_source = if matches!(req.source, AudioSourceKind::Main | AudioSourceKind::Mushaf)
        {
            req.source
        } else {
            AudioSourceKind::Main
        };
        // Infer rewayat_id from the active queue track when omitted (Rule 7: drop `audio` before `timing_numbering`).
        let inferred_rewayat_id = if req
            .rewayat_id
            .as_deref()
            .is_some_and(|s| !s.trim().is_empty())
        {
            req.rewayat_id.clone()
        } else {
            let audio = lock_state(&self.audio, "audio")?;
            audio
                .queue_for(target_source)
                .and_then(|(q, _)| q.current_track().and_then(|t| t.rewayah_id.clone()))
        };

        let numbering = self.resolve_numbering_for_repeat_studio(
            req.surah,
            inferred_rewayat_id.as_deref(),
            req.reciter_rewayah_name.as_deref(),
            &req.raw_timings,
        )?;
        let now_ms = current_unix_ms().max(0) as u64;
        let cfg = RepeatStudioConfig {
            source: target_source,
            surah: req.surah,
            from_ayah: req.from_ayah,
            to_ayah: req.to_ayah,
            verse_repeat_count: req.verse_repeat_count,
            range_repeat_count: req.range_repeat_count,
            mushaf_rewayah: req.mushaf_rewayah.unwrap_or(RewayahId::Hafs),
        };
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .start_repeat_studio(cfg, numbering, req.seek_to_start, Some(now_ms))?
                .into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Attaches or refreshes resolved `TimingNumbering` on an active Main/Queue Repeat Studio
    /// session (e.g. after CDN timings download or caller supplies in-memory timings).
    ///
    /// Preserves any pending deferred initial seek (`from_ayah > 1` on an uncached surah) so the
    /// next `audio_repeat_studio_tick` / `audio_unified_sync_position_ms` emits `SeekToMs`, or
    /// prefer [`Self::audio_repeat_studio_attach_timings`] to receive the deferred `SeekToMs`
    /// transition immediately on timestamp arrival (`MAJOR-4`).
    pub fn audio_repeat_studio_set_timings(
        &self,
        surah: u16,
        rewayat_id: Option<String>,
        reciter_rewayah_name: Option<String>,
        raw_timings: Vec<FfiRawAyahTiming>,
    ) -> Result<FfiRepeatStudioSnapshot, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let numbering = self.resolve_numbering_for_repeat_studio(
            surah,
            rewayat_id.as_deref(),
            reciter_rewayah_name.as_deref(),
            &raw_timings,
        )?;
        let mut audio = lock_state(&self.audio, "audio")?;
        if let Some(n) = numbering {
            Ok(audio.set_repeat_studio_timings(n).into())
        } else {
            Ok(audio.repeat_studio_snapshot().into())
        }
    }

    /// Attaches or refreshes resolved `TimingNumbering` on an active Main/Queue Repeat Studio
    /// session and immediately emits `AudioEffect::SeekToMs` if a deferred initial seek
    /// (`from_ayah > 1` on an uncached surah, `MAJOR-4`) was pending.
    pub fn audio_repeat_studio_attach_timings(
        &self,
        surah: u16,
        rewayat_id: Option<String>,
        reciter_rewayah_name: Option<String>,
        raw_timings: Vec<FfiRawAyahTiming>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let numbering = self.resolve_numbering_for_repeat_studio(
            surah,
            rewayat_id.as_deref(),
            reciter_rewayah_name.as_deref(),
            &raw_timings,
        )?;
        let now_ms = current_unix_ms().max(0) as u64;
        let (emitted_seek, transition): (bool, FfiUnifiedAudioTransition) = {
            let mut audio = lock_state(&self.audio, "audio")?;
            if let Some(n) = numbering {
                let before_seq = audio.transition_seq();
                let t = audio.set_repeat_studio_timings_with_seek(n, Some(now_ms));
                (t.transition_seq != before_seq, t.into())
            } else {
                (false, audio.snapshot().into())
            }
        };
        if emitted_seek {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(transition)
    }

    /// Stops Rust-owned Main/Queue Verse A-B Repeat Studio and clears `RepeatMode::AyahRange`.
    pub fn audio_repeat_studio_stop(&self) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.stop_repeat_studio().into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Returns a read-only snapshot of Rust-owned Main/Queue Verse A-B Repeat Studio state.
    pub fn audio_repeat_studio_snapshot(&self) -> Result<FfiRepeatStudioSnapshot, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        Ok(audio.repeat_studio_snapshot().into())
    }

    /// Evaluates one Main/Queue position tick against Rust-owned Repeat Studio with explicit clock
    /// timestamp and 2,000 ms seek-settle control (never emits observer `AudioTransition` spam).
    pub fn audio_repeat_studio_tick(
        &self,
        source: AudioSourceKind,
        position_ms: u64,
        now_ms: Option<u64>,
        enforce_seek_settle: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let effective_now = now_ms.or_else(|| Some(current_unix_ms().max(0) as u64));
        let mut audio = lock_state(&self.audio, "audio")?;
        Ok(audio
            .sync_position_ms_at(source, position_ms, effective_now, enforce_seek_settle)
            .into())
    }

    /// Enables or disables CarPlay / car mode (`LockScreenService.setCarMode`).
    pub fn audio_set_car_mode(
        &self,
        enabled: bool,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_car_mode(enabled).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Sets the CarPlay Now Playing ayah label for Main playback (`LockScreenService.setCarAyahLabel`).
    pub fn audio_set_car_ayah_label(
        &self,
        label: Option<String>,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.set_car_ayah_label(label).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    /// Routes CarPlay Next/Previous directly to Mushaf verse stepping while Mushaf holds the
    /// lock screen (`LockScreenService.skipMushafVerseIfHeld`). Returns `None` otherwise.
    pub fn audio_skip_mushaf_verse_if_held(
        &self,
        forward: bool,
    ) -> Result<Option<FfiUnifiedAudioTransition>, BayaanError> {
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let maybe_raw = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio
                .skip_mushaf_verse_if_held(forward, |rw, s| self.lookup_local_mushaf_timings(rw, s))
        };
        let maybe_transition: Option<FfiUnifiedAudioTransition> = match maybe_raw {
            Some(t) => Some(self.finalize_mushaf_timing_vote_if_local(t)?.into()),
            None => None,
        };
        if let Some(ref transition) = maybe_transition {
            self.emit_event(FfiEngineEvent::AudioTransition {
                transition: transition.clone(),
            });
        }
        Ok(maybe_transition)
    }

    /// Returns exact `origin/develop` playback speed presets (`ListeningMenus.tsx` & CarPlay).
    pub fn audio_playback_speed_presets(&self) -> FfiPlaybackSpeedPresets {
        FfiPlaybackSpeedPresets {
            options: PLAYBACK_SPEED_PRESETS.to_vec(),
            carplay_cycle_rates: CARPLAY_PLAYBACK_SPEED_PRESETS.to_vec(),
            min_rate: MIN_PLAYBACK_SPEED,
            max_rate: MAX_PLAYBACK_SPEED,
            default_rate: DEFAULT_PLAYBACK_SPEED,
        }
    }

    /// Returns exact `origin/develop` sleep timer presets (`constants/playback.ts`).
    pub fn audio_sleep_timer_presets(&self) -> FfiSleepTimerPresets {
        FfiSleepTimerPresets {
            preset_minutes: SLEEP_TIMER_PRESET_MINUTES.to_vec(),
            tolerance_minutes: SLEEP_TIMER_OPTION_TOLERANCE_MINUTES,
            supports_end_of_surah: true,
        }
    }

    /// Returns the highlighted sleep-timer UI option (`"endOfSurah"` or `"5"`..`"60"`), if any.
    pub fn audio_selected_sleep_timer_option(&self) -> Result<Option<String>, BayaanError> {
        let audio = lock_state(&self.audio, "audio")?;
        let Some(timer) = audio.coordinator().sleep_timer() else {
            return Ok(None);
        };
        let label = match timer.timer {
            SleepTimer::EndOfSurah => Some("endOfSurah".to_owned()),
            SleepTimer::Minutes(chosen) => {
                let remaining_mins = timer.remaining_ms.map(|ms| (ms as f64) / 60_000.0);
                selected_sleep_timer_option(remaining_mins, chosen).map(|m| m.to_string())
            }
        };
        Ok(label)
    }

    /// Resolves a track's display rewayah and fallback flag (`useCurrentTrackRewayah.ts`).
    ///
    /// When `rewayah_name` is absent and `raw_rewayah_id` is a catalog/mp3quran `rewayat_id`
    /// (e.g. `"101"` or `"14"`), automatically resolves the catalog rewayat name via
    /// `ReciterCatalog` / `RewayahMemory` before deciding fallback.
    pub fn audio_resolve_track_rewayah(
        &self,
        rewayah_name: Option<String>,
        raw_rewayah_id: Option<String>,
        had_explicit_rewayah: bool,
    ) -> FfiResolvedTrackRewayah {
        let mut effective_name = rewayah_name.filter(|s| !s.trim().is_empty());
        if effective_name.is_none()
            && let Some(ref raw_id) = raw_rewayah_id
            && !raw_id.trim().is_empty()
            && CanonicalRewayah::resolve_from_name(raw_id).is_none()
        {
            effective_name = self.lookup_catalog_rewayat_name(raw_id);
        }
        resolve_track_rewayah(
            effective_name.as_deref(),
            raw_rewayah_id.as_deref(),
            had_explicit_rewayah,
        )
        .into()
    }

    /// Emits a startup saved-rewayah fallback notice (`rewayahFallbackNotice.ts`) for Swift UI.
    pub fn audio_report_saved_rewayah_fallback(
        &self,
        from_rewayah: RewayahId,
    ) -> Result<FfiUnifiedAudioTransition, BayaanError> {
        let transition: FfiUnifiedAudioTransition = {
            let mut audio = lock_state(&self.audio, "audio")?;
            audio.report_saved_rewayah_fallback(from_rewayah).into()
        };
        self.emit_event(FfiEngineEvent::AudioTransition {
            transition: transition.clone(),
        });
        Ok(transition)
    }

    // ── WAL-Mode User Database (v1 + v2 + v3 Settings/Analytics/RecitationLog) ──

    /// Returns the persisted canonical app & Mushaf settings snapshot from `UserDb`.
    pub fn get_app_settings(&self) -> Result<FfiAppSettingsSnapshot, BayaanError> {
        let mut settings = match self.user_db.get_preference(APP_SETTINGS_PREF_KEY)? {
            Some(json) => serde_json::from_str::<FfiAppSettingsSnapshot>(&json).unwrap_or_default(),
            None => FfiAppSettingsSnapshot {
                language: self.current_language(),
                ..FfiAppSettingsSnapshot::default()
            },
        };
        settings.analytics_consent = self.user_db.analytics_get_consent()?;
        Ok(settings)
    }

    /// Applies a validated sparse patch to persisted app settings inside `UserDb`,
    /// synchronizes active language & analytics consent, and emits `UserDataChanged([Settings])`.
    ///
    /// Serializes the read-modify-write cycle under `app_settings_lock` so concurrent disjoint
    /// patches never clobber each other, and releases the lock BEFORE emitting observer events.
    pub fn update_app_settings(
        &self,
        patch: FfiAppSettingsPatch,
    ) -> Result<FfiAppSettingsSnapshot, BayaanError> {
        let next = {
            let _settings_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            let current = self.get_app_settings()?;
            let lang_changed = patch.language;
            let consent_changed = patch.analytics_consent;
            let appearance_changed = patch.appearance_mode.is_some();
            let now_ms = current_unix_ms();
            let next = apply_settings_patch(current, patch, now_ms)?;
            let encoded =
                serde_json::to_string(&next).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to serialize app settings: {e}"),
                })?;
            self.user_db
                .set_preference(APP_SETTINGS_PREF_KEY, &encoded, now_ms)?;
            if appearance_changed {
                self.user_db.set_preference(
                    LEGACY_APPEARANCE_MODE_PREF_KEY,
                    &next.appearance_mode,
                    now_ms,
                )?;
            }
            if let Some(consent) = consent_changed {
                self.user_db.analytics_set_consent(consent)?;
            }
            if let Some(lang) = lang_changed {
                self.set_language(lang);
            }
            next
        };
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(next)
    }

    /// Returns the default per-language reading-aid toggles (`readingAidsByLanguage.{en,ar}`):
    /// English defaults `show_translation=true, wbw_show_translation=true`; Arabic defaults all
    /// four reading-aid flags to `false` (`M8-B3`).
    pub fn default_reading_aids_for_language(
        &self,
        language: LanguageCode,
    ) -> FfiReadingAidsSettings {
        default_reading_aids_for_lang(language)
    }

    /// Loads persisted per-language reading-aid toggles for `language`, falling back to
    /// [`Self::default_reading_aids_for_language`] for any unsaved flag (`M8-B3`).
    pub fn get_reading_aids_for_language(
        &self,
        language: LanguageCode,
    ) -> Result<FfiReadingAidsSettings, BayaanError> {
        load_reading_aids_for_lang(&self.user_db, language)
    }

    /// Applies a sparse patch to `language`'s isolated reading-aid toggles in `UserDb`
    /// without mutating any other UI language's saved preferences (`M8-B3`).
    pub fn update_reading_aids_for_language(
        &self,
        language: LanguageCode,
        patch: FfiReadingAidsPatch,
    ) -> Result<FfiReadingAidsSettings, BayaanError> {
        let updated = {
            let _settings_guard = lock_state(&self.app_settings_lock, "app_settings")?;
            save_reading_aids_patch_for_lang(&self.user_db, language, patch, current_unix_ms())?
        };
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(updated)
    }

    /// Reads the persisted Mushaf reader session restore snapshot.
    pub fn get_mushaf_session_state(&self) -> Result<Option<FfiMushafSessionState>, BayaanError> {
        let Some(json) = self.user_db.get_preference(MUSHAF_SESSION_PREF_KEY)? else {
            return Ok(None);
        };
        let state = serde_json::from_str::<FfiMushafSessionState>(&json).map_err(|e| {
            BayaanError::SerializationError {
                message: format!("invalid mushaf session JSON: {e}"),
            }
        })?;
        Ok(Some(state))
    }

    /// Persists the Mushaf reader session restore snapshot after validating page bounds.
    pub fn save_mushaf_session_state(
        &self,
        state: FfiMushafSessionState,
    ) -> Result<(), BayaanError> {
        state.script.validate_page(state.page)?;
        if let Some(vk) = state.last_verse_key {
            vk.validate()?;
        }
        let encoded =
            serde_json::to_string(&state).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize mushaf session: {e}"),
            })?;
        self.user_db
            .set_preference(MUSHAF_SESSION_PREF_KEY, &encoded, state.updated_at_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(())
    }

    /// Returns `true` when the What's New modal should be shown for `current_version`.
    pub fn whats_new_should_show(&self, current_version: String) -> Result<bool, BayaanError> {
        self.user_db.whats_new_should_show(&current_version)
    }

    /// Marks `version` as seen for the What's New modal.
    pub fn whats_new_mark_seen(&self, version: String) -> Result<(), BayaanError> {
        self.user_db.whats_new_mark_seen(&version)
    }

    /// Returns the opt-out analytics consent flag (`true` by default).
    pub fn analytics_get_consent(&self) -> Result<bool, BayaanError> {
        self.user_db.analytics_get_consent()
    }

    /// Updates the analytics consent preference inside `UserDb`.
    pub fn analytics_set_consent(&self, enabled: bool) -> Result<(), BayaanError> {
        self.user_db.analytics_set_consent(enabled)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Analytics]);
        Ok(())
    }

    /// Increments local daily reading page count for `date_ymd` (no-op returning `0` if opted out).
    pub fn analytics_record_daily_reading(
        &self,
        date_ymd: String,
        pages: u32,
    ) -> Result<u32, BayaanError> {
        if !self.user_db.analytics_get_consent()? {
            return Ok(0);
        }
        let key = format!("analytics:daily:reading:{date_ymd}");
        let prev = self
            .user_db
            .get_preference(&key)?
            .and_then(|s| s.parse::<u32>().ok())
            .unwrap_or(0);
        let next = prev.saturating_add(pages);
        self.user_db
            .set_preference(&key, &next.to_string(), current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Analytics]);
        Ok(next)
    }

    /// Increments local daily listening duration (ms) for `date_ymd` (no-op returning `0` if opted out).
    pub fn analytics_record_daily_listening(
        &self,
        date_ymd: String,
        duration_ms: u64,
    ) -> Result<u64, BayaanError> {
        if !self.user_db.analytics_get_consent()? {
            return Ok(0);
        }
        let key = format!("analytics:daily:listening:{date_ymd}");
        let prev = self
            .user_db
            .get_preference(&key)?
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(0);
        let next = prev.saturating_add(duration_ms);
        self.user_db
            .set_preference(&key, &next.to_string(), current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Analytics]);
        Ok(next)
    }

    /// Computes categorized on-disk storage usage across `Documents/`, `SQLite/`, and `Caches/`.
    pub fn storage_usage_breakdown(
        &self,
        paths: FfiStoragePaths,
    ) -> Result<FfiStorageBreakdown, BayaanError> {
        Ok(compute_storage_breakdown(&paths))
    }

    /// Returns the protected `Library/Caches` entry names that "Clear cache" MUST NEVER delete.
    pub fn storage_protected_cache_exclusions(&self) -> Vec<String> {
        PROTECTED_CACHE_ENTRIES
            .iter()
            .map(|s| (*s).to_owned())
            .collect()
    }

    /// Lists recent search queries for `scope` (e.g. `"quran"`, `"adhkar"`, `"reciters"`), newest first.
    pub fn search_history_list(&self, scope: String) -> Result<Vec<String>, BayaanError> {
        let rows = self
            .user_db
            .list_search_history(&scope, SEARCH_HISTORY_MAX_ITEMS)?;
        Ok(rows.into_iter().map(|e| e.query).collect())
    }

    /// Pushes a search query to the front of `scope`'s deduplicated history (max 25 entries).
    pub fn search_history_push(
        &self,
        scope: String,
        query: String,
    ) -> Result<Vec<String>, BayaanError> {
        if scope.trim().is_empty() {
            return Ok(Vec::new());
        }
        let now_ms = self.next_monotonic_ms();
        let rows = self.user_db.push_search_history(
            &scope,
            &query,
            None,
            SEARCH_HISTORY_MAX_ITEMS,
            now_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(rows.into_iter().map(|e| e.query).collect())
    }

    /// Clears all saved search history entries for `scope`.
    pub fn search_history_clear(&self, scope: String) -> Result<(), BayaanError> {
        let _ = self.user_db.clear_search_history(&scope)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(())
    }

    // ── RecitationLog v4 & Tilawa Asset Manifest (`FFI_SPEC.md` §3.4) ───────

    /// Returns the canonical Tilawa `'v1'` + `secondLook` asset download manifest and bundled
    /// resource relative paths rooted at `docs_dir`.
    pub fn tilawa_asset_manifest(&self, docs_dir: String) -> FfiTilawaAssetManifest {
        let docs = Path::new(&docs_dir);
        FfiTilawaAssetManifest {
            v1_model: plan_tilawa_asset_download(docs, &TILAWA_V1_MODEL_SPEC),
            v1_reference: plan_tilawa_asset_download(docs, &TILAWA_V1_REFERENCE_SPEC),
            second_look_model: plan_tilawa_asset_download(docs, &TILAWA_SECOND_LOOK_SPEC),
            bundled_alternatives_relpath: "data/secondLook/alternatives.json".to_owned(),
            bundled_v1_constants_relpath: "data/v1/constants.json".to_owned(),
            bundled_follower_constants_relpath: "data/followerConstants.npl.json".to_owned(),
            legacy_v0_cleanup_relpaths: vec![
                TILAWA_V0_MODEL_SPEC.relative_path.to_owned(),
                TILAWA_V0_REFERENCE_SPEC.relative_path.to_owned(),
            ],
        }
    }

    /// Atomically persists a finished `RecitationLog` v4 take into `UserDb`.
    /// Returns `Ok(false)` if the take touched zero ayat (dropped per `RecitationLogDatabase.recordTake`).
    pub fn log_recitation_take_v4(&self, take: RecitationTakeRecord) -> Result<bool, BayaanError> {
        let saved = self.user_db.record_recitation_take(&take)?;
        if saved {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        }
        Ok(saved)
    }

    /// Lists recent recitation take summaries newest-first (with pagination via `offset`).
    pub fn list_recitation_takes(
        &self,
        limit: u32,
        offset: u32,
    ) -> Result<Vec<RecitationTakeSummary>, BayaanError> {
        let fetch = limit.saturating_add(offset).max(1);
        let all = self.user_db.list_recitation_takes(fetch)?;
        Ok(all
            .into_iter()
            .skip(offset as usize)
            .take(limit as usize)
            .collect())
    }

    /// Loads one complete `RecitationTakeRecord` by `take_id`.
    pub fn get_recitation_take(
        &self,
        take_id: String,
    ) -> Result<Option<RecitationTakeRecord>, BayaanError> {
        self.user_db.get_recitation_take(&take_id)
    }

    /// Returns every recitation take that started at or after `since_unix_ms`, oldest first.
    pub fn recitation_takes_since(
        &self,
        since_unix_ms: i64,
    ) -> Result<Vec<RecitationTakeRecord>, BayaanError> {
        self.user_db.recitation_takes_since(since_unix_ms)
    }

    /// Returns every take that touched `(surah, ayah)`, newest first.
    pub fn get_ayah_history(
        &self,
        surah: u16,
        ayah: u16,
        limit: u32,
    ) -> Result<Vec<RecitationAyahHistoryRow>, BayaanError> {
        self.user_db.get_ayah_recitation_history(surah, ayah, limit)
    }

    /// Returns every mistake marked across takes, newest first.
    pub fn list_recitation_mistakes(
        &self,
        include_corrected: bool,
        limit: Option<u32>,
    ) -> Result<Vec<RecitationWordResult>, BayaanError> {
        self.user_db
            .list_recitation_mistakes(include_corrected, limit)
    }

    /// Returns every judged word of `(surah, ayah)`, oldest first.
    pub fn get_word_results(
        &self,
        surah: u16,
        ayah: u16,
    ) -> Result<Vec<RecitationWordResult>, BayaanError> {
        self.user_db.get_recitation_word_results(surah, ayah)
    }

    /// Dismisses a marked word (or its coexisting `added` extra-word mark) using exact
    /// `PRIMARY KEY (take_id, surah, ayah, word, added)` and updates both `recitation_word_results`
    /// and `recitation_takes.payload` atomically.
    pub fn dismiss_recitation_word(
        &self,
        take_id: String,
        surah: u16,
        ayah: u16,
        word: u16,
        added: bool,
    ) -> Result<bool, BayaanError> {
        let dismissed = self
            .user_db
            .dismiss_recitation_word(&take_id, surah, ayah, word, added)?;
        if dismissed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        }
        Ok(dismissed)
    }

    /// Records a dismissed recitation flag ("I read it correctly").
    pub fn dismiss_recitation_flag(&self, flag: RecitationShownFlag) -> Result<(), BayaanError> {
        self.user_db
            .dismiss_recitation_flag(&flag, current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        Ok(())
    }

    /// Lists all dismissed recitation flag keys.
    pub fn list_dismissed_recitation_flags(&self) -> Result<Vec<String>, BayaanError> {
        self.user_db.list_dismissed_recitation_flags()
    }

    /// Computes offline recitation analytics & session summary metrics over persisted takes
    /// (optionally filtered to takes started at or after `since_unix_ms`).
    pub fn get_recitation_analytics_summary(
        &self,
        since_unix_ms: Option<i64>,
    ) -> Result<RecitationAnalyticsSummary, BayaanError> {
        self.user_db.get_recitation_analytics_summary(since_unix_ms)
    }

    /// Deletes all recitation takes, per-ayah history, word results, and dismissed flags.
    pub fn clear_recitation_history(&self) -> Result<(), BayaanError> {
        self.user_db.clear_recitation_history()?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        Ok(())
    }

    // ── Pure-Rust Download Coordinator (`FFI_SPEC.md` §3.7, ADR-009) ────────

    /// Plans a single QCF V4 Tajweed font download (`p{page}.ttf` -> `{documents_dir}/qcf-fonts/p{page}-v4.ttf`).
    pub fn download_plan_qcf_font(
        &self,
        page: u16,
        documents_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_qcf_font_download(Path::new(&documents_dir), page)
    }

    /// Builds the exact QCF V4 font [`DownloadSpec`] targeting `{fonts_dir}/p{page}-v4.ttf`
    /// (`FFI_SPEC.md` §3.3 — `Documents/qcf-fonts/p{page}-v4.ttf`).
    pub fn qcf_font_download_spec(
        &self,
        page_number: u16,
        fonts_dir: String,
    ) -> Result<DownloadSpec, BayaanError> {
        let url = qcf_v4_cdn_url(page_number)?;
        let relative_path = qcf_v4_relative_path(page_number)?;
        let final_path = Path::new(&fonts_dir).join(format!("p{page_number}-v4.ttf"));
        let part_path = part_staging_path(&final_path);
        Ok(DownloadSpec {
            task_id: format!("qcf-v4:p{page_number}"),
            kind: bayaan_models::DownloadKind::QcfFont,
            url,
            part_path: part_path.to_string_lossy().into_owned(),
            final_path: final_path.to_string_lossy().into_owned(),
            relative_path,
            expected_bytes: None,
            expected_sha256: None,
            allow_cellular: true,
            metadata_json: format!(r#"{{"page":{page_number},"version":"v4"}}"#),
        })
    }

    /// Plans a deduplicated batch download of multiple QCF V4 font pages.
    pub fn download_plan_qcf_font_batch(
        &self,
        pages: Vec<u16>,
        documents_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_qcf_font_batch(Path::new(&documents_dir), &pages)
    }

    /// Plans a Tilawa asset/bundle download (`"v1"`, `"v1+second-look"`, `"tilawa-v1-model"`,
    /// `"tilawa-v1-reference"`, `"tilawa-second-look"`, `"v0"`, `"tilawa-v0-model"`, `"tilawa-v0-reference"`).
    pub fn download_plan_tilawa_model(
        &self,
        model_id: String,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        let docs = Path::new(&docs_dir);
        match model_id.trim().to_ascii_lowercase().as_str() {
            "v5" | "v5-full" | "v5_full" => Ok(plan_tilawa_v5_bundle(docs, true)),
            "v5-lite" | "v5_lite" => Ok(plan_tilawa_v5_bundle(docs, false)),
            "tilawa-v3-full" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V3_FULL_MODEL_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v3-full".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v3-lite" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V3_LITE_MODEL_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v3-lite".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v5-verifier" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V5_VERIFIER_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v5-verifier".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v5-reference" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V5_REFERENCE_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v5-reference".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "v1" => Ok(plan_tilawa_v1_bundle(docs, false)),
            "v1+second-look" | "v1_second_look" => Ok(plan_tilawa_v1_bundle(docs, true)),
            "tilawa-v1-model" | "v1-model" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V1_MODEL_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v1-model".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v1-reference" | "v1-reference" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V1_REFERENCE_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v1-reference".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-second-look" | "second-look" | "secondlook" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_SECOND_LOOK_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-second-look".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "v0" => {
                let m = plan_tilawa_asset_download(docs, &TILAWA_V0_MODEL_SPEC);
                let r = plan_tilawa_asset_download(docs, &TILAWA_V0_REFERENCE_SPEC);
                let total =
                    TILAWA_V0_MODEL_SPEC.expected_bytes + TILAWA_V0_REFERENCE_SPEC.expected_bytes;
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa:v0".to_owned(),
                    kind: m.kind,
                    specs: vec![m, r],
                    total_expected_bytes: Some(total),
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v0-model" | "v0-model" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V0_MODEL_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v0-model".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            "tilawa-v0-reference" | "v0-reference" => {
                let spec = plan_tilawa_asset_download(docs, &TILAWA_V0_REFERENCE_SPEC);
                Ok(DownloadPlan {
                    plan_id: "plan:tilawa-v0-reference".to_owned(),
                    kind: spec.kind,
                    total_expected_bytes: spec.expected_bytes,
                    specs: vec![spec],
                    legacy_cleanup_patterns: Vec::new(),
                })
            }
            _ => Err(BayaanError::NotFound {
                entity: "tilawa_model".to_owned(),
                key: model_id,
            }),
        }
    }

    /// Plans the complete Tilawa `'v1'` bundle (plus optional `secondLook` judge model).
    pub fn download_plan_tilawa_v1_bundle(
        &self,
        docs_dir: String,
        include_second_look: bool,
    ) -> DownloadPlan {
        plan_tilawa_v1_bundle(Path::new(&docs_dir), include_second_look)
    }

    /// Plans the Tilawa v5 (`@tilawa/core@2.5.1`) bundle (`ref-v3.json`, RAM-tiered `full`/`lite`
    /// v3 streaming model, and V5 word verifier; all MIT, zero `secondLook` download).
    pub fn download_plan_tilawa_v5_bundle(
        &self,
        docs_dir: String,
        full_tier: bool,
    ) -> DownloadPlan {
        plan_tilawa_v5_bundle(Path::new(&docs_dir), full_tier)
    }

    /// Plans an offline surah MP3 download by resolving the reciter's stream server from `ReciterCatalog`.
    pub fn download_plan_surah(
        &self,
        reciter_id: String,
        rewayat_id: Option<String>,
        surah: u16,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        self.ensure_reciters()?;
        let (canonical_id, stream_id, server_url) = {
            let guard = read_lock(&self.reciters, "reciters")?;
            let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "reciters-fallback.json".to_owned(),
            })?;
            let reciter = catalog
                .get(&reciter_id)
                .or_else(|| catalog.get(canonical_reciter_id(&reciter_id)))
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "reciter".to_owned(),
                    key: reciter_id.clone(),
                })?;
            let stream = if let Some(ref rw_id) = rewayat_id {
                reciter
                    .rewayat
                    .iter()
                    .find(|rw| rw.id == *rw_id || rw.slug == *rw_id)
                    .or_else(|| reciter.rewayat.first())
            } else {
                reciter
                    .rewayat
                    .iter()
                    .find(|rw| rw.has_surah(surah))
                    .or_else(|| reciter.rewayat.first())
            }
            .ok_or_else(|| BayaanError::NotFound {
                entity: "rewayah_stream".to_owned(),
                key: rewayat_id.clone().unwrap_or_else(|| reciter_id.clone()),
            })?;
            (
                reciter.id.clone(),
                stream.id.clone(),
                stream.server_url.clone(),
            )
        };
        plan_surah_download(
            Path::new(&docs_dir),
            &server_url,
            &canonical_id,
            Some(&stream_id),
            surah,
        )
    }

    /// Plans an offline surah MP3 download directly from an explicit `server_url`.
    pub fn download_plan_surah_with_server(
        &self,
        server_url: String,
        reciter_id: String,
        rewayat_id: Option<String>,
        surah: u16,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_surah_download(
            Path::new(&docs_dir),
            &server_url,
            &reciter_id,
            rewayat_id.as_deref(),
            surah,
        )
    }

    /// Plans a full-Quran AlQuran.cloud translation JSON download.
    pub fn download_plan_translation(
        &self,
        edition_id: String,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_translation_download(Path::new(&docs_dir), &edition_id)
    }

    /// Plans a single-chapter Quran.com v4 tafseer JSON download.
    pub fn download_plan_tafseer_chapter(
        &self,
        edition_id: String,
        surah: u16,
        docs_dir: String,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_tafseer_chapter_download(Path::new(&docs_dir), &edition_id, surah)
    }

    /// Enqueues a single [`DownloadSpec`] into Rust's download coordinator (deduplicating active tasks).
    pub fn download_enqueue(&self, spec: DownloadSpec) -> Result<DownloadStatus, BayaanError> {
        self.downloads.enqueue(spec, current_unix_ms())
    }

    /// Enqueues every spec inside a [`DownloadPlan`] into Rust's download coordinator.
    pub fn download_enqueue_plan(
        &self,
        plan: DownloadPlan,
    ) -> Result<Vec<DownloadStatus>, BayaanError> {
        self.downloads.enqueue_plan(&plan, current_unix_ms())
    }

    /// Marks `task_id` as actively downloading, incrementing its attempt counter.
    pub fn download_mark_started(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let status = self.downloads.mark_started(&task_id, current_unix_ms())?;
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Records byte progress from the platform HTTP executor, coalescing emissions at
    /// `<= 10 Hz` (`100 ms`) or `>= 2%` delta.
    pub fn download_on_progress(
        &self,
        task_id: String,
        bytes_done: u64,
        bytes_total: Option<u64>,
    ) -> Result<Option<DownloadStatus>, BayaanError> {
        let maybe_status =
            self.downloads
                .on_progress(&task_id, bytes_done, bytes_total, current_unix_ms())?;
        if let Some(ref status) = maybe_status {
            self.emit_download_status(status);
        }
        Ok(maybe_status)
    }

    /// Verifies the staged `.part` file (size + pure-Rust SHA-256), promotes it atomically
    /// to `final_path` (or deletes corrupt `.part`), records completed surah downloads
    /// authoritatively into `UserDb.downloaded_surahs`, and emits terminal observer events.
    pub fn download_on_completed(
        &self,
        task_id: String,
        header_expected_bytes: Option<u64>,
    ) -> Result<DownloadCommitAction, BayaanError> {
        let now_ms = current_unix_ms();
        let (action, status) =
            self.downloads
                .on_completed(&task_id, header_expected_bytes, now_ms)?;
        self.emit_download_status(&status);
        match &action {
            DownloadCommitAction::CommitAtomicRename {
                final_path,
                verified_bytes,
                ..
            }
            | DownloadCommitAction::AlreadyComplete {
                final_path,
                verified_bytes,
                ..
            } if status.state == DownloadState::Completed => {
                if status.kind == DownloadKind::SurahAudio
                    && let Ok(Some(spec)) = self.downloads.spec(&task_id)
                {
                    self.record_completed_surah_download(
                        &spec,
                        final_path,
                        *verified_bytes,
                        now_ms,
                    )?;
                }
                self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
            }
            _ => {}
        }
        Ok(action)
    }

    /// Records a transfer failure and evaluates Rust's exponential retry/backoff state machine.
    pub fn download_on_failed(
        &self,
        task_id: String,
        error_code: String,
        error_message: String,
        http_status: Option<u16>,
    ) -> Result<DownloadRetryDecision, BayaanError> {
        let (decision, status) = self.downloads.on_failed(
            &task_id,
            http_status,
            &error_code,
            &error_message,
            current_unix_ms(),
        )?;
        self.emit_download_status(&status);
        Ok(decision)
    }

    /// Pauses an active or pending download.
    pub fn download_pause(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let status = self.downloads.pause(&task_id, current_unix_ms())?;
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Resumes a paused download back to `Pending`.
    pub fn download_resume(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let status = self.downloads.resume(&task_id, current_unix_ms())?;
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Cancels a download, deletes its staged `.part` file, and releases its destination lock.
    pub fn download_cancel(&self, task_id: String) -> Result<DownloadStatus, BayaanError> {
        let status = self.downloads.cancel(&task_id, current_unix_ms())?;
        self.emit_download_status(&status);
        Ok(status)
    }

    /// Lists all tracked download statuses sorted by `task_id`.
    pub fn download_list_tasks(&self) -> Result<Vec<DownloadStatus>, BayaanError> {
        self.downloads.list_tasks()
    }

    /// Plans a safe orphan sweep (legacy `QCF2\d{3}.ttf(.download)?`, stale `.part`/`.download`
    /// excluding active transfers, and iOS `CFNetworkDownload_*.tmp`) plus protected cache entries.
    pub fn download_plan_orphan_sweep(
        &self,
        docs_dir: String,
        caches_dir: Option<String>,
    ) -> Result<OrphanSweepPlan, BayaanError> {
        self.downloads
            .plan_orphan_sweep(Path::new(&docs_dir), caches_dir.as_deref().map(Path::new))
    }

    // ── Deterministic LocalTimeContext Snapshots (Home, CarPlay, Widgets) ───

    /// Builds the complete 12-shelf Home feed deterministically for `time` (NO Khatmah shelf).
    pub fn get_home_feed(&self, time: FfiLocalTimeContext) -> Result<FfiHomeFeed, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let _ = self.ensure_adhkar();
        // Acquire `adhkar` and `reciters` sequentially — never nest them.
        let adhkar_categories = {
            let adhkar_guard = read_lock(&self.adhkar, "adhkar")?;
            extract_home_adhkar_categories(&model, adhkar_guard.as_ref())
        };
        let reciters_guard = read_lock(&self.reciters, "reciters")?;
        build_home_feed(
            &time,
            &model,
            &self.user_db,
            reciters_guard.as_ref(),
            adhkar_categories,
        )
    }

    /// Builds the deterministic CarPlay & Android Auto snapshot (`IR-AND-003`: 4 root tabs,
    /// `surahArtworkBase`, reciters capped at 250, 30 Juz groupings, download & completion state,
    /// 6 search recents, and voice-search metadata/aliases).
    pub fn car_build_snapshot(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiCarSnapshot, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let default_reciter_id = self
            .get_app_settings()
            .ok()
            .and_then(|s| s.default_reciter_id);
        let reciters_guard = read_lock(&self.reciters, "reciters")?;
        build_car_snapshot(
            &time,
            &model,
            &self.user_db,
            reciters_guard.as_ref(),
            default_reciter_id,
        )
    }

    /// Builds the deterministic Widget snapshot from `UserDb` + `UnifiedAudioState` + catalogs
    /// covering all 14 iOS widgets, 12 Android Glance widgets, 5 config activities, 2 ControlWidgets,
    /// and 2 Live Activities (`IR-AND-003`).
    pub fn build_widget_snapshot(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiWidgetSnapshot, BayaanError> {
        self.build_widget_snapshot_with_options(time, FfiWidgetSnapshotOptions::default())
    }

    /// Builds the deterministic Widget snapshot with caller-supplied cached artwork IDs,
    /// configured ControlWidget surah ID, and optional widget feature flags (`M9-M2`, `M9-m3`).
    pub fn build_widget_snapshot_with_options(
        &self,
        time: FfiLocalTimeContext,
        options: FfiWidgetSnapshotOptions,
    ) -> Result<FfiWidgetSnapshot, BayaanError> {
        let model = time.to_model()?;
        let sotd = bayaan_content::surah_of_the_day(&model);
        let situational_surah =
            bayaan_content::situational_surah_for_time(&model).map(|p| FfiSituationalSurahPrompt {
                surah: p.surah,
                reason_key: p.reason_key.to_owned(),
            });
        let adhkar_time_window = AdhkarEngine::active_time_window(&model);
        let situational_adhkar_super_id =
            AdhkarEngine::situational_super_category_id(&model).map(str::to_owned);
        let adhkar_daily_summary = self.user_db.get_adhkar_daily_summary(&model)?;
        let last_listened = self.user_db.last_listened()?.map(Into::into);
        let reading_progress = self
            .user_db
            .get_reading_progress("default")?
            .map(Into::into);
        let (active_channel, playback_state) = {
            let audio = lock_state(&self.audio, "audio")?;
            (audio.active_channel().into(), audio.playback_state())
        };

        let bundle = self.build_complete_widget_bundle_sequential(&time, &model, &options)?;
        let coverage =
            bayaan_content::widget_car_planner::validate_widget_snapshot_coverage(&bundle);
        let snapshot_json = serde_json::to_string(&bundle.snapshot).unwrap_or_default();
        let content_json = serde_json::to_string(&bundle.content).unwrap_or_default();
        let catalog_json = serde_json::to_string(&bundle.catalog).unwrap_or_default();

        Ok(FfiWidgetSnapshot {
            generated_at_ms: time.now_unix_ms,
            local_ymd: model.date_ymd(),
            surah_of_the_day: sotd,
            situational_surah,
            adhkar_time_window,
            situational_adhkar_super_id,
            adhkar_daily_summary,
            last_listened,
            reading_progress,
            active_channel,
            playback_state,
            bundle: Some(bundle.into()),
            snapshot_json,
            content_json,
            catalog_json,
            covered_ios_widgets: coverage
                .ios_widget_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            covered_android_glance_widgets: coverage
                .android_glance_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            configurable_widgets: coverage
                .android_configure_activities_covered
                .into_iter()
                .map(Into::into)
                .collect(),
        })
    }

    /// Drains queued App Group / SharedPreferences widget Tasbeeh tap deltas (`pending_json`)
    /// into `UserDb` deterministically using `time`, honoring `day` filtering and `reset: true`.
    /// Returns the total number of increment taps applied.
    pub fn drain_pending_widget_tasbeeh(
        &self,
        pending_json: String,
        time: FfiLocalTimeContext,
    ) -> Result<u32, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_adhkar();
        let default_targets = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            adhkar_default_tasbeeh_targets(guard.as_ref())
        };
        let report = bayaan_content::widget_car_planner::reconcile_pending_widget_tasbeeh_into_db(
            &self.user_db,
            &pending_json,
            &model,
            time.now_unix_ms,
            &default_targets,
        )?;
        if report.applied_increments > 0 || report.resets_applied > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        }
        Ok(report.applied_increments)
    }

    // ── Flat Bookmarks, Notes, Highlights & Reading Progress ────────────────

    /// Adds or updates a verse bookmark (strictly flat; zero bookmark folders).
    pub fn add_bookmark(&self, bookmark: Bookmark) -> Result<(), BayaanError> {
        self.user_db.add_bookmark(&bookmark)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Bookmarks]);
        Ok(())
    }

    /// Removes the bookmark for `verse_key`.
    pub fn remove_bookmark(&self, verse_key: VerseKey) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_bookmark(verse_key)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Bookmarks]);
        }
        Ok(removed)
    }

    /// Lists all saved bookmarks ordered newest-first.
    pub fn list_bookmarks(&self) -> Result<Vec<Bookmark>, BayaanError> {
        self.user_db.list_bookmarks()
    }

    /// Inserts or updates a verse reflection note.
    pub fn upsert_note(&self, note: VerseNote) -> Result<(), BayaanError> {
        self.user_db.upsert_note(&note)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Notes]);
        Ok(())
    }

    /// Retrieves a single note by its `id`.
    pub fn get_note(&self, id: String) -> Result<Option<VerseNote>, BayaanError> {
        self.user_db.get_note(&id)
    }

    /// Returns all notes attached to `verse_key`.
    pub fn notes_for_verse(&self, verse_key: VerseKey) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.notes_for_verse(verse_key)
    }

    /// Returns all notes in `surah` (`1..=114`).
    pub fn notes_for_surah(&self, surah: u16) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.notes_for_surah(surah)
    }

    /// Returns the number of notes attached to `verse_key`.
    pub fn notes_count_for_verse(&self, verse_key: VerseKey) -> Result<u32, BayaanError> {
        self.user_db.notes_count_for_verse(verse_key)
    }

    /// Lists all reflection notes newest-first.
    pub fn list_notes(&self) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.list_notes()
    }

    /// Searches reflection notes by body or tags (case-insensitive substring match).
    pub fn search_notes(&self, query: String) -> Result<Vec<VerseNote>, BayaanError> {
        self.user_db.search_notes(&query)
    }

    /// Deletes a note by `id`.
    pub fn delete_note(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_note(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Notes]);
        }
        Ok(deleted)
    }

    /// Inserts or updates a verse/word highlight with optional `page_number`.
    pub fn upsert_highlight(
        &self,
        highlight: VerseHighlight,
        page_number: Option<u16>,
    ) -> Result<(), BayaanError> {
        self.user_db.upsert_highlight(&highlight, page_number)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        Ok(())
    }

    /// Sets or updates a verse highlight using one of Bayaan's 5 canonical highlight colors.
    pub fn set_verse_highlight_color(
        &self,
        id: String,
        verse_key: VerseKey,
        color: FfiHighlightColor,
        page_number: Option<u16>,
        now_ms: i64,
    ) -> Result<VerseHighlight, BayaanError> {
        let hl = self.user_db.set_verse_highlight_color(
            &id,
            verse_key,
            color.into(),
            page_number,
            now_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        Ok(hl)
    }

    /// Lists all highlights matching one of the 5 canonical colors.
    pub fn highlights_by_color(
        &self,
        color: FfiHighlightColor,
    ) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_by_color(color.into())
    }

    /// Lists all highlights belonging to `verse_key`.
    pub fn highlights_for_verse(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_for_verse(verse_key)
    }

    /// Lists all highlights belonging to `surah` (`1..=114`).
    pub fn highlights_for_surah(&self, surah: u16) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_for_surah(surah)
    }

    /// Lists all highlights on `page_number`.
    pub fn highlights_for_page(
        &self,
        page_number: u16,
    ) -> Result<Vec<VerseHighlight>, BayaanError> {
        self.user_db.highlights_for_page(page_number)
    }

    /// Deletes a highlight by `id`.
    pub fn delete_highlight(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_highlight(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        }
        Ok(deleted)
    }

    /// Deletes all highlights attached to `verse_key`.
    pub fn delete_highlights_for_verse(&self, verse_key: VerseKey) -> Result<u32, BayaanError> {
        let count = self.user_db.delete_highlights_for_verse(verse_key)?;
        if count > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Highlights]);
        }
        Ok(count.min(u32::MAX as usize) as u32)
    }

    /// Persists reading position and Khatm completion state.
    pub fn save_reading_progress(&self, progress: FfiReadingProgress) -> Result<(), BayaanError> {
        self.user_db.save_reading_progress(&progress.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Settings]);
        Ok(())
    }

    /// Loads reading progress for profile `id` (e.g. `"default"`).
    pub fn get_reading_progress(
        &self,
        id: String,
    ) -> Result<Option<FfiReadingProgress>, BayaanError> {
        Ok(self.user_db.get_reading_progress(&id)?.map(Into::into))
    }

    // ── Playlists CRUD + Tracks ─────────────────────────────────────────────

    /// Creates a user audio playlist.
    pub fn create_playlist(&self, playlist: FfiUserPlaylist) -> Result<(), BayaanError> {
        self.user_db.create_playlist(&playlist.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        Ok(())
    }

    /// Updates a playlist's name, description, and accent color.
    pub fn update_playlist(
        &self,
        playlist_id: String,
        name: String,
        description: Option<String>,
        color: String,
        updated_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        let updated = self.user_db.update_playlist(
            &playlist_id,
            &name,
            description.as_deref(),
            &color,
            updated_at_ms,
        )?;
        if updated {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        }
        Ok(updated)
    }

    /// Deletes a playlist and all of its tracks.
    pub fn delete_playlist(&self, playlist_id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_playlist(&playlist_id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        }
        Ok(deleted)
    }

    /// Retrieves a single playlist by ID.
    pub fn get_playlist(
        &self,
        playlist_id: String,
    ) -> Result<Option<FfiUserPlaylist>, BayaanError> {
        Ok(self.user_db.get_playlist(&playlist_id)?.map(Into::into))
    }

    /// Lists all user playlists with track counts.
    pub fn list_playlists(&self) -> Result<Vec<FfiUserPlaylist>, BayaanError> {
        Ok(self
            .user_db
            .list_playlists()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Adds a track (reciter surah or user upload) to a playlist.
    pub fn add_playlist_track(&self, track: FfiPlaylistTrack) -> Result<(), BayaanError> {
        self.user_db.add_playlist_track(&track.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        Ok(())
    }

    /// Removes a track item from a playlist by `item_id`.
    pub fn remove_playlist_item(&self, item_id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_playlist_item(&item_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        }
        Ok(removed)
    }

    /// Lists all tracks in `playlist_id` ordered by `order_index ASC`.
    pub fn list_playlist_tracks(
        &self,
        playlist_id: String,
    ) -> Result<Vec<FfiPlaylistTrack>, BayaanError> {
        Ok(self
            .user_db
            .list_playlist_tracks(&playlist_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Reorders playlist items according to `ordered_item_ids`.
    pub fn reorder_playlist_items(
        &self,
        playlist_id: String,
        ordered_item_ids: Vec<String>,
        updated_at_ms: i64,
    ) -> Result<(), BayaanError> {
        let refs: Vec<&str> = ordered_item_ids.iter().map(String::as_str).collect();
        self.user_db
            .reorder_playlist_items(&playlist_id, &refs, updated_at_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Playlists]);
        Ok(())
    }

    // ── Favorites (Reciters, Surahs, Adhkar) ────────────────────────────────

    pub fn add_favorite_reciter(&self, fav: FfiFavoriteReciter) -> Result<(), BayaanError> {
        self.user_db.add_favorite_reciter(&fav.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::FavoriteReciters]);
        Ok(())
    }

    pub fn remove_favorite_reciter(&self, reciter_id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_favorite_reciter(&reciter_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::FavoriteReciters]);
        }
        Ok(removed)
    }

    pub fn toggle_favorite_reciter(
        &self,
        reciter_id: String,
        rewayat_id: Option<String>,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let now_fav =
            self.user_db
                .toggle_favorite_reciter(&reciter_id, rewayat_id.as_deref(), now_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::FavoriteReciters]);
        Ok(now_fav)
    }

    pub fn is_favorite_reciter(&self, reciter_id: String) -> Result<bool, BayaanError> {
        self.user_db.is_favorite_reciter(&reciter_id)
    }

    pub fn list_favorite_reciters(&self) -> Result<Vec<FfiFavoriteReciter>, BayaanError> {
        Ok(self
            .user_db
            .list_favorite_reciters()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn add_favorite_surah(&self, fav: FfiFavoriteSurah) -> Result<(), BayaanError> {
        self.user_db.add_favorite_surah(&fav.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        Ok(())
    }

    pub fn remove_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
    ) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_favorite_surah(
            surah_number,
            reciter_id.as_deref(),
            rewayat_id.as_deref(),
        )?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        }
        Ok(removed)
    }

    pub fn toggle_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        user_recitation_id: Option<String>,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let now_fav = self.user_db.toggle_favorite_surah(
            surah_number,
            reciter_id.as_deref(),
            rewayat_id.as_deref(),
            user_recitation_id.as_deref(),
            now_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::LovedTracks]);
        Ok(now_fav)
    }

    pub fn is_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
    ) -> Result<bool, BayaanError> {
        self.user_db
            .is_favorite_surah(surah_number, reciter_id.as_deref(), rewayat_id.as_deref())
    }

    pub fn list_favorite_surahs(&self) -> Result<Vec<FfiFavoriteSurah>, BayaanError> {
        Ok(self
            .user_db
            .list_favorite_surahs()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn add_favorite_dhikr(
        &self,
        dhikr_id: String,
        created_at_ms: i64,
    ) -> Result<(), BayaanError> {
        self.user_db.add_favorite_dhikr(&dhikr_id, created_at_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(())
    }

    pub fn remove_favorite_dhikr(&self, dhikr_id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_favorite_dhikr(&dhikr_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        }
        Ok(removed)
    }

    pub fn toggle_favorite_dhikr(
        &self,
        dhikr_id: String,
        now_ms: i64,
    ) -> Result<bool, BayaanError> {
        let now_fav = self.user_db.toggle_favorite_dhikr(&dhikr_id, now_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(now_fav)
    }

    pub fn is_favorite_dhikr(&self, dhikr_id: String) -> Result<bool, BayaanError> {
        self.user_db.is_favorite_dhikr(&dhikr_id)
    }

    pub fn list_favorite_adhkar(&self) -> Result<Vec<FfiFavoriteDhikr>, BayaanError> {
        Ok(self
            .user_db
            .list_favorite_adhkar()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    // ── Listening History ───────────────────────────────────────────────────

    pub fn record_listening_history(
        &self,
        entry: FfiListeningHistoryEntry,
        increment_plays: bool,
    ) -> Result<(), BayaanError> {
        self.user_db
            .record_listening_history(&entry.into(), increment_plays)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        Ok(())
    }

    pub fn update_listening_position(
        &self,
        reciter_id: String,
        rewayat_id: Option<String>,
        surah_number: u16,
        position_ms: u64,
        duration_ms: u64,
        updated_at_ms: i64,
    ) -> Result<(), BayaanError> {
        self.user_db.update_listening_position(
            &reciter_id,
            rewayat_id.as_deref(),
            surah_number,
            position_ms,
            duration_ms,
            updated_at_ms,
        )
    }

    pub fn last_listened(&self) -> Result<Option<FfiListeningHistoryEntry>, BayaanError> {
        Ok(self.user_db.last_listened()?.map(Into::into))
    }

    pub fn list_listening_history(
        &self,
        limit: u32,
    ) -> Result<Vec<FfiListeningHistoryEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_listening_history(limit)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn remove_listening_history_entry(&self, id: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_listening_history_entry(&id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        }
        Ok(removed)
    }

    pub fn clear_listening_history(&self) -> Result<u32, BayaanError> {
        let count = self.user_db.clear_listening_history()?;
        if count > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecentlyPlayed]);
        }
        Ok(count.min(u32::MAX as usize) as u32)
    }

    // ── Khatmah Plans & Reading Stats (Existing Android/DB API Retained) ────

    pub fn upsert_khatmah_plan(&self, plan: FfiKhatmahPlan) -> Result<(), BayaanError> {
        self.user_db.upsert_khatmah_plan(&plan.into())
    }

    pub fn get_khatmah_plan(&self, id: String) -> Result<Option<FfiKhatmahPlan>, BayaanError> {
        Ok(self.user_db.get_khatmah_plan(&id)?.map(Into::into))
    }

    pub fn list_khatmah_plans(
        &self,
        active_only: bool,
    ) -> Result<Vec<FfiKhatmahPlan>, BayaanError> {
        Ok(self
            .user_db
            .list_khatmah_plans(active_only)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_khatmah_plan(&self, plan_id: String) -> Result<bool, BayaanError> {
        self.user_db.delete_khatmah_plan(&plan_id)
    }

    #[allow(clippy::too_many_arguments)]
    pub fn log_khatmah_reading(
        &self,
        log_id: String,
        plan_id: String,
        date_ymd: String,
        from_page: u16,
        to_page: u16,
        duration_ms: u64,
        logged_at_ms: i64,
    ) -> Result<FfiKhatmahPlanSummary, BayaanError> {
        self.user_db
            .log_khatmah_reading(
                &log_id,
                &plan_id,
                &date_ymd,
                from_page,
                to_page,
                duration_ms,
                logged_at_ms,
            )
            .map(Into::into)
    }

    pub fn list_khatmah_logs(
        &self,
        plan_id: String,
    ) -> Result<Vec<FfiKhatmahDailyLog>, BayaanError> {
        Ok(self
            .user_db
            .list_khatmah_logs(&plan_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn khatmah_plan_summary(
        &self,
        plan_id: String,
        today_ymd: String,
    ) -> Result<Option<FfiKhatmahPlanSummary>, BayaanError> {
        Ok(self
            .user_db
            .khatmah_plan_summary(&plan_id, &today_ymd)?
            .map(Into::into))
    }

    pub fn reading_stats(&self, today_ymd: String) -> Result<FfiReadingStats, BayaanError> {
        self.user_db.reading_stats(&today_ymd).map(Into::into)
    }

    // ── User Audio Uploads & Custom Reciters ────────────────────────────────

    pub fn upsert_custom_reciter(&self, reciter: FfiCustomReciter) -> Result<(), BayaanError> {
        self.user_db.upsert_custom_reciter(&reciter.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        Ok(())
    }

    pub fn list_custom_reciters(&self) -> Result<Vec<FfiCustomReciter>, BayaanError> {
        Ok(self
            .user_db
            .list_custom_reciters()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_custom_reciter(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_custom_reciter(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        }
        Ok(deleted)
    }

    pub fn upsert_user_upload(&self, upload: FfiUserUpload) -> Result<(), BayaanError> {
        self.user_db.upsert_user_upload(&upload.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        Ok(())
    }

    pub fn get_user_upload(&self, id: String) -> Result<Option<FfiUserUpload>, BayaanError> {
        Ok(self.user_db.get_user_upload(&id)?.map(Into::into))
    }

    pub fn list_user_uploads(&self) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn list_user_uploads_by_surah(
        &self,
        surah_number: u16,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_surah(surah_number)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn list_user_uploads_by_reciter(
        &self,
        reciter_id: String,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_reciter(&reciter_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_user_upload(&self, id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_user_upload(&id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        }
        Ok(deleted)
    }

    // ── Offline Download Pack Registry (`UserDb`) ───────────────────────────

    pub fn upsert_download_pack(&self, record: FfiDownloadPackRecord) -> Result<(), BayaanError> {
        self.user_db.upsert_download_pack(&record.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(())
    }

    pub fn update_download_progress(
        &self,
        pack_id: String,
        status: FfiDownloadStatus,
        bytes_downloaded: u64,
        total_bytes: u64,
        error_message: Option<String>,
        updated_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        self.user_db.update_download_progress(
            &pack_id,
            status.into(),
            bytes_downloaded,
            total_bytes,
            error_message.as_deref(),
            updated_at_ms,
        )
    }

    pub fn mark_download_completed(
        &self,
        pack_id: String,
        local_path: String,
        total_bytes: u64,
        sha256: Option<String>,
        updated_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        let ok = self.user_db.mark_download_completed(
            &pack_id,
            &local_path,
            total_bytes,
            sha256.as_deref(),
            updated_at_ms,
        )?;
        if ok {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(ok)
    }

    pub fn get_download_pack(
        &self,
        pack_id: String,
    ) -> Result<Option<FfiDownloadPackRecord>, BayaanError> {
        Ok(self.user_db.get_download_pack(&pack_id)?.map(Into::into))
    }

    pub fn list_download_packs(
        &self,
        kind: Option<FfiDownloadPackKind>,
        status: Option<FfiDownloadStatus>,
    ) -> Result<Vec<FfiDownloadPackRecord>, BayaanError> {
        Ok(self
            .user_db
            .list_download_packs(kind.map(Into::into), status.map(Into::into))?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    pub fn delete_download_pack(&self, pack_id: String) -> Result<bool, BayaanError> {
        let deleted = self.user_db.delete_download_pack(&pack_id)?;
        if deleted {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(deleted)
    }

    pub fn download_storage_summary(&self) -> Result<FfiDownloadStorageSummary, BayaanError> {
        self.user_db.download_storage_summary().map(Into::into)
    }

    // ── Generic Key-Value User Preferences ──────────────────────────────────

    pub fn set_preference(
        &self,
        key: String,
        value: String,
        updated_at_ms: i64,
    ) -> Result<(), BayaanError> {
        self.user_db.set_preference(&key, &value, updated_at_ms)
    }

    pub fn get_preference(&self, key: String) -> Result<Option<String>, BayaanError> {
        self.user_db.get_preference(&key)
    }

    pub fn list_preferences(&self) -> Result<Vec<FfiPreferenceEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_preferences()?
            .into_iter()
            .map(|(key, value)| FfiPreferenceEntry { key, value })
            .collect())
    }

    pub fn delete_preference(&self, key: String) -> Result<bool, BayaanError> {
        self.user_db.delete_preference(&key)
    }

    // ── Legacy React Native v2 -> Bayaan 4.0 Migrations ─────────────────────

    /// Non-destructively migrates user data from a legacy React Native v2 SQLite DB.
    pub fn migrate_from_rn_v2(
        &self,
        legacy_db_path: String,
    ) -> Result<FfiV2MigrationReport, BayaanError> {
        Ok(self.user_db.migrate_from_rn_v2(legacy_db_path)?.into())
    }

    /// Non-destructively migrates AsyncStorage / Zustand stores from Android `RKStorage`.
    pub fn migrate_from_android_rk_storage(
        &self,
        rk_storage_path: String,
        migrated_at_ms: i64,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        Ok(self
            .user_db
            .migrate_from_android_rk_storage(rk_storage_path, migrated_at_ms)?
            .into())
    }

    /// Runs full non-destructive RN v2 -> Bayaan 4.0 migration from a serialized [`RnV2MigrationBundle`] JSON.
    pub fn migrate_rn_v2_json(
        &self,
        bundle_json: String,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        let bundle: RnV2MigrationBundle =
            serde_json::from_str(&bundle_json).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid RN v2 migration bundle JSON: {e}"),
            })?;
        Ok(self.user_db.migrate_rn_v2_bundle(&bundle)?.into())
    }

    /// Non-destructively migrates iOS React Native v2.x storage into `UserDb` across 10 atomic
    /// `BEGIN IMMEDIATE` journaled stages:
    /// - All 8 user-migratable SQLite DBs (skipping bundled & retired DBs)
    /// - `RCTAsyncLocalStorage_V1` (`manifest.json` + MD5 overflow files & `<Documents>` fallbacks)
    /// - MMKVCore 2.4.0 Meta v4 stores (`app_group_dir` primary + `<Documents>/mmkv` fallback,
    ///   skipping `mushaf-layouts` & `mushaf-line-fits`)
    /// - App Group `UserDefaults` JSON (9 keys) + on-disk media continuity (`fileSize == 0` recompute)
    ///
    /// Checks `cancel` between every stage and emits [`FfiEngineEvent::MigrationProgress`] and
    /// [`FfiEngineEvent::UserDataChanged`] with zero locks held.
    #[uniffi::method(default(cancel = None))]
    pub fn migrate_ios_rn_v2(
        &self,
        request: FfiIosMigrationPaths,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        check_cancelled(&cancel)?;
        let now_ms = current_unix_ms();
        let paths: bayaan_db::IosMigrationPaths = (&request).into();
        let cancel_flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let report = self
            .user_db
            .migrate_ios_rn_v2(&paths, now_ms, cancel_flag, |update| {
                self.emit_event(FfiEngineEvent::MigrationProgress {
                    stage: update.stage_name,
                    completed_stages: update.completed_stages,
                    total_stages: update.total_stages,
                });
            })?;

        self.finalize_live_post_migration_hydration(
            &request.current_apple_languages,
            now_ms,
            &cancel,
        )?;

        self.emit_all_migration_user_data_changed();
        Ok(report.into())
    }

    /// Verifies that an iOS React Native v2.x upgrade migration is complete and lossless across
    /// all 8 SQLite DBs, live `TafseerEngine`/`TranslationEngine`/`LocalTimestampCacheDb` stores,
    /// AsyncStorage, MMKV v4, `RECITER_MERGES`, `rewayah_id` canonicalization, `migration_journal`,
    /// and read-only on-disk media continuity.
    pub fn verify_ios_rn_v2_migration(
        &self,
        request: FfiIosMigrationPaths,
    ) -> Result<FfiMigrationVerificationReport, BayaanError> {
        let paths: bayaan_db::IosMigrationPaths = (&request).into();
        let mut report = self.user_db.verify_ios_rn_v2_migration(&paths)?;
        self.verify_live_migrated_content(&mut report)?;
        Ok(report.into())
    }

    /// Lightweight read-only probe returning `true` if any migratable iOS React Native v2.x
    /// legacy storage source exists on disk (ignoring bundled/retired SQLite DBs & MMKV caches).
    pub fn has_ios_rn_v2_legacy_data(&self, request: FfiIosMigrationPaths) -> bool {
        let paths: bayaan_db::IosMigrationPaths = (&request).into();
        bayaan_db::user_migrate::has_ios_rn_v2_legacy_data(&paths)
    }

    /// Non-destructively migrates Android React Native v2.x storage into `UserDb` (`IR-AND-001`)
    /// across 10 atomic `BEGIN IMMEDIATE` journaled stages:
    /// - All 8 user-migratable SQLite DBs (skipping bundled & retired DBs)
    /// - `<databasesDir>/RKStorage` (`catalystLocalStorage`, all 31 keys including all 5 fixed Zustand keys)
    /// - `<filesDir>/mmkv` MMKVCore 2.4.0 Meta v4 stores (skipping `mushaf-layouts` & `mushaf-line-fits`)
    /// - `bayaan_widgets.xml` JSON (draining `pendingTasbeeh`, `adhkarSession`, `pendingEvents`
    ///   while preserving `config.<appWidgetId>` untouched), `i18n_util_prefs_json`, and `current_system_locales`
    ///
    /// Checks `cancel` between every stage and emits [`FfiEngineEvent::MigrationProgress`] and
    /// [`FfiEngineEvent::UserDataChanged`] with zero locks held.
    #[uniffi::method(default(cancel = None))]
    pub fn migrate_android_rn_v2(
        &self,
        request: FfiAndroidMigrationPaths,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRnV2FullMigrationReport, BayaanError> {
        check_cancelled(&cancel)?;
        let now_ms = current_unix_ms();
        let paths: bayaan_db::AndroidMigrationPaths = (&request).into();
        let cancel_flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let report = self
            .user_db
            .migrate_android_rn_v2(&paths, now_ms, cancel_flag, |update| {
                self.emit_event(FfiEngineEvent::MigrationProgress {
                    stage: update.stage_name,
                    completed_stages: update.completed_stages,
                    total_stages: update.total_stages,
                });
            })?;

        self.finalize_live_post_migration_hydration(
            &request.current_system_locales,
            now_ms,
            &cancel,
        )?;

        self.emit_all_migration_user_data_changed();
        Ok(report.into())
    }

    /// Verifies that an Android React Native v2.x upgrade migration (`IR-AND-001`) is complete and
    /// lossless across all 8 SQLite DBs, live `TafseerEngine`/`TranslationEngine`/`LocalTimestampCacheDb`
    /// stores, `RKStorage`, MMKV v4, `RECITER_MERGES`, `rewayah_id` canonicalization,
    /// `migration_journal`, and read-only on-disk media continuity.
    pub fn verify_android_rn_v2_migration(
        &self,
        request: FfiAndroidMigrationPaths,
    ) -> Result<FfiMigrationVerificationReport, BayaanError> {
        let paths: bayaan_db::AndroidMigrationPaths = (&request).into();
        let mut report = self.user_db.verify_android_rn_v2_migration(&paths)?;
        self.verify_live_migrated_content(&mut report)?;
        Ok(report.into())
    }

    /// Lightweight read-only probe returning `true` if any migratable Android React Native v2.x
    /// legacy storage source (`IR-AND-001`) exists on disk.
    pub fn has_android_rn_v2_legacy_data(&self, request: FfiAndroidMigrationPaths) -> bool {
        let paths: bayaan_db::AndroidMigrationPaths = (&request).into();
        bayaan_db::user_migrate::has_android_rn_v2_legacy_data(&paths)
    }

    /// Returns `true` if the full RN v2 -> Bayaan 4.0 migration (including live content DB sync
    /// for migrated offline tafaseer, translations, and timestamps) has completed on this engine.
    pub fn is_rn_v2_migration_completed(&self) -> Result<bool, BayaanError> {
        if !self.user_db.is_full_v2_migration_completed()? {
            return Ok(false);
        }
        let has_offline_content = self.user_db.count_migrated_timestamp_cached_surahs()? > 0
            || self.user_db.count_migrated_tafaseer_verses()? > 0
            || self.user_db.count_migrated_translation_verses()? > 0;
        if has_offline_content {
            let expected_sig = self.compute_live_content_sync_signature()?;
            let actual_sig = self
                .user_db
                .get_migration_meta(LIVE_CONTENT_SYNC_SIG_META_KEY)?;
            if expected_sig.is_some() && actual_sig != expected_sig {
                return Ok(false);
            }
        }
        Ok(true)
    }

    /// Returns all committed rows from `UserDb`'s `migration_journal` table ordered by stage.
    pub fn list_migration_journal(&self) -> Result<Vec<FfiMigrationJournalEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_migration_journal()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Classifies keys inside an Android `bayaan_widgets.xml` or iOS App Group `UserDefaults` JSON
    /// object into drainable transient keys vs preserved `config.<appWidgetId>` widget configs.
    pub fn classify_widget_prefs_keys(&self, raw_json: String) -> FfiWidgetPrefsKeyClassification {
        let (drainable_keys, preserved_config_keys) =
            bayaan_db::user_migrate::classify_widget_prefs_keys(&raw_json);
        FfiWidgetPrefsKeyClassification {
            drainable_keys,
            preserved_config_keys,
        }
    }

    // ── Global Localization (20 Shipped Languages) ──────────────────────────

    /// Switches the active UI language, immediately evicting the previous non-English bundle.
    pub fn set_language(&self, language: LanguageCode) {
        if let Ok(guard) = read_lock(&self.locales, "locales") {
            guard.set_active_language(language);
        }
    }

    /// Returns the active UI [`LanguageCode`].
    pub fn current_language(&self) -> LanguageCode {
        read_lock(&self.locales, "locales")
            .map(|g| g.active_language())
            .unwrap_or(LanguageCode::En)
    }

    /// Translates `"ns:key.path"` (or `"key.path"` under `"common"`) with English fallback.
    pub fn translate(&self, key: String) -> String {
        read_lock(&self.locales, "locales")
            .map(|g| g.t(&key))
            .unwrap_or(key)
    }

    /// Translates `"ns:key.path"` and interpolates `{{var}}` placeholders.
    pub fn translate_with(&self, key: String, params: Vec<FfiTranslationParam>) -> String {
        let pairs: Vec<(&str, &str)> = params
            .iter()
            .map(|p| (p.key.as_str(), p.value.as_str()))
            .collect();
        read_lock(&self.locales, "locales")
            .map(|g| g.t_with(&key, &pairs))
            .unwrap_or(key)
    }

    /// Translates a pluralized key using exact CLDR rules for the active language.
    pub fn translate_plural(
        &self,
        key: String,
        count: i64,
        params: Vec<FfiTranslationParam>,
    ) -> String {
        let pairs: Vec<(&str, &str)> = params
            .iter()
            .map(|p| (p.key.as_str(), p.value.as_str()))
            .collect();
        read_lock(&self.locales, "locales")
            .map(|g| g.t_plural(&key, count, &pairs))
            .unwrap_or(key)
    }

    /// Formats an integer with localized digits and grouping separators for the active language.
    pub fn format_number(&self, value: i64) -> String {
        let lang = self.current_language();
        format_number(lang, value)
    }

    /// Returns all 20 shipped UI languages in display order.
    pub fn supported_languages(&self) -> Vec<LanguageCode> {
        bayaan_i18n::supported_languages()
    }

    /// Returns complete static configuration metadata for all 20 shipped languages.
    pub fn language_configs(&self) -> Vec<FfiLanguageConfig> {
        all_language_configs().iter().map(Into::into).collect()
    }

    // ── QCF 1440 Pure-Rust Engine & Off-Main-Thread Em Layout ───────────────

    /// Loads `qcf-pages.json` from an explicit path into the Rust QCF index.
    pub fn load_qcf_pages_json_file(&self, path: String) -> Result<u32, BayaanError> {
        let index = QcfPagesIndex::from_file(&path)?;
        let count = index.page_count() as u32;
        *write_lock(&self.qcf_pages, "qcf_pages")? = Some(index);
        Ok(count)
    }

    /// Returns a parsed QCF 1440 page model (`1..=604`) from the Rust QCF index.
    pub fn qcf_get_page(&self, page_number: u16) -> Option<FfiQcfPage> {
        let _ = self.ensure_qcf_pages();
        read_lock(&self.qcf_pages, "qcf_pages")
            .ok()?
            .as_ref()?
            .page(page_number)
            .map(Into::into)
    }

    /// Returns the number of lines on a QCF 1440 page.
    pub fn qcf_line_count(&self, page_number: u16) -> u8 {
        let _ = self.ensure_qcf_pages();
        read_lock(&self.qcf_pages, "qcf_pages")
            .ok()
            .and_then(|g| g.as_ref().map(|idx| idx.line_count(page_number)))
            .unwrap_or(if page_number <= 2 { 8 } else { 15 })
    }

    /// Computes complete QCF 1440 line & word X placements off the main thread directly from
    /// Rust's `qcf_pages` index + optional per-page TTF font bytes via a SINGLE `ttf-parser`
    /// `hmtx` pass (`QCFPageLayout.ts` 1:1), caching the placed layout in a 24-entry LRU for
    /// O(1) `hit_test_qcf_page` and eliminating `FfiQcfPage` round-trips inside `UIView.draw(_:)`.
    #[allow(clippy::too_many_arguments)]
    pub fn layout_qcf_page_by_number(
        &self,
        page_number: u16,
        font_ttf_bytes: Option<Vec<u8>>,
        content_width: f32,
        content_height: f32,
        content_margin_left: f32,
        padding_top: f32,
        base_line_height: f32,
        center_opening_pages: bool,
    ) -> Result<Vec<FfiQcfPlacedLine>, BayaanError> {
        if page_number == 0 || page_number > 604 {
            return Err(BayaanError::InvalidPage {
                page: page_number,
                max_page: 604,
            });
        }
        self.ensure_qcf_pages()?;

        let page_model = {
            let guard = read_lock(&self.qcf_pages, "qcf_pages")?;
            let index = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "qcf-pages.json".to_owned(),
            })?;
            index
                .page(page_number)
                .cloned()
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "qcf_page".to_owned(),
                    key: page_number.to_string(),
                })?
        };

        let has_font = font_ttf_bytes.as_ref().is_some_and(|b| !b.is_empty());
        let cached = Arc::new(layout_qcf_page_from_ttf_bytes(
            &page_model,
            font_ttf_bytes.as_deref(),
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
        )?);

        let cache_key = QcfLayoutCacheKey::new(
            page_number,
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
            has_font,
        );
        if let Ok(mut cache) = self.qcf_layout_cache.lock() {
            let _ = cache.insert(cache_key, Arc::clone(&cached));
        }

        Ok(cached.lines.iter().cloned().map(Into::into).collect())
    }

    /// Computes complete QCF 1440 line & word X placements off the main thread directly from an
    /// on-disk `Documents/qcf-fonts/p{page}-v4.ttf` path via `ttf-parser` `hmtx` advances
    /// (with O(1) 24-page LRU lookup & caching so `UIView.draw(_:)` never round-trips glyphs).
    #[allow(clippy::too_many_arguments)]
    pub fn layout_qcf_page_from_font_file(
        &self,
        page_number: u16,
        font_path: Option<String>,
        content_width: f32,
        content_height: f32,
        content_margin_left: f32,
        padding_top: f32,
        base_line_height: f32,
        center_opening_pages: bool,
    ) -> Result<Vec<FfiQcfPlacedLine>, BayaanError> {
        if page_number == 0 || page_number > 604 {
            return Err(BayaanError::InvalidPage {
                page: page_number,
                max_page: 604,
            });
        }

        let path_ref = font_path
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(Path::new);
        let has_font = path_ref.is_some();
        let cache_key = QcfLayoutCacheKey::new(
            page_number,
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
            has_font,
        );

        // Phase 1: O(1) layout cache lookup (dropped before any file/JSON I/O).
        if let Ok(mut cache) = self.qcf_layout_cache.lock()
            && let Some(hit) = cache.get(&cache_key)
        {
            return Ok(hit.lines.iter().cloned().map(Into::into).collect());
        }

        // Phase 2: Load page model & parse TTF outside layout cache mutex.
        self.ensure_qcf_pages()?;
        let page_model = {
            let guard = read_lock(&self.qcf_pages, "qcf_pages")?;
            let index = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "qcf-pages.json".to_owned(),
            })?;
            index
                .page(page_number)
                .cloned()
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "qcf_page".to_owned(),
                    key: page_number.to_string(),
                })?
        };

        let cached = Arc::new(layout_qcf_page_from_ttf_file(
            &page_model,
            path_ref,
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
        )?);

        // Phase 3: Insert into bounded 24-entry LRU for O(1) subsequent renders & hit-tests.
        if let Ok(mut cache) = self.qcf_layout_cache.lock() {
            let _ = cache.insert(cache_key, Arc::clone(&cached));
        }

        Ok(cached.lines.iter().cloned().map(Into::into).collect())
    }

    /// O(1) cached QCF 1440 tap hit-test (`QCFPageLayout.ts::qcfWordAt` 1:1) against the most
    /// recently computed placed layout for `page_number`.
    pub fn hit_test_qcf_page(
        &self,
        page_number: u16,
        x: f32,
        y: f32,
    ) -> Result<Option<FfiQcfWordHit>, BayaanError> {
        if page_number == 0 || page_number > 604 {
            return Err(BayaanError::InvalidPage {
                page: page_number,
                max_page: 604,
            });
        }
        let cached = {
            let cache = lock_state(&self.qcf_layout_cache, "qcf_layout_cache")?;
            cache.latest_for_page(page_number)
        };
        let Some(layout) = cached else {
            return Ok(None);
        };
        Ok(hit_test_qcf_placed_lines(&layout.page, &layout.lines, x, y).map(Into::into))
    }

    // ── QCF V4 Font Manager (`Documents/qcf-fonts/p{page}-v4.ttf` + 24-Typeface LRU) ──

    /// Returns `true` if `Documents/qcf-fonts/p{page}-v4.ttf` is ready on disk.
    pub fn is_qcf_page_ready(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<bool, BayaanError> {
        is_qcf_page_ready_on_disk(Path::new(&documents_dir), page_number)
    }

    /// Returns the exact local cache path `{documents_dir}/qcf-fonts/p{page}-v4.ttf`
    /// (`origin/develop` `QCFFontLoader.ts:169` parity).
    pub fn qcf_font_path_for_page(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<String, BayaanError> {
        let path = content_qcf_font_path_for_page(Path::new(&documents_dir), page_number)?;
        Ok(path.to_string_lossy().into_owned())
    }

    /// Plans a single-page QCF V4 font download (`https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p{page}.ttf`
    /// -> `.part` staging -> atomic rename to `{documents_dir}/qcf-fonts/p{page}-v4.ttf`).
    pub fn plan_qcf_page_download(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_qcf_font_download(Path::new(&documents_dir), page_number)
    }

    /// Validates the staged `.part` file's sfnt header and atomically renames it to
    /// `{documents_dir}/qcf-fonts/p{page}-v4.ttf`.
    pub fn qcf_commit_staged_font(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<String, BayaanError> {
        let final_path = commit_staged_qcf_font(Path::new(&documents_dir), page_number)?;
        Ok(final_path.to_string_lossy().into_owned())
    }

    /// Records a native QCF typeface load in Rust's 24-typeface LRU across `v4` / `v4-dark` / `v4-mono`,
    /// returning the evicted `(page, variant)` key (if any) so Swift/Kotlin can release that CGFont/Typeface.
    pub fn qcf_record_typeface_loaded(
        &self,
        page_number: u16,
        variant: String,
        byte_size: u64,
    ) -> Result<FfiQcfTypefaceInsertResult, BayaanError> {
        let parsed_variant = QcfFontCacheVariant::parse(&variant);
        let evicted =
            self.qcf_fonts
                .record_typeface_loaded(page_number, parsed_variant, byte_size)?;
        let stats = self.qcf_fonts.cache_stats(None)?;
        Ok(FfiQcfTypefaceInsertResult {
            evicted_page: evicted.map(|k| k.page_number),
            evicted_variant: evicted.map(|k| k.variant.as_str().to_owned()),
            live_count: stats.loaded_typefaces.min(u32::MAX as usize) as u32,
            capacity: stats.capacity.min(u32::MAX as usize) as u32,
        })
    }

    /// Returns live QCF V4 font cache telemetry across disk and the 24-typeface memory LRU.
    pub fn qcf_cache_stats(&self, documents_dir: String) -> Result<FfiQcfCacheStats, BayaanError> {
        Ok(self
            .qcf_fonts
            .cache_stats(Some(Path::new(&documents_dir)))?
            .into())
    }

    /// Scans `{documents_dir}/qcf-fonts/` for legacy `QCF2\d{3}\.ttf(\.download)?` files and stale `.part`s.
    pub fn qcf_plan_legacy_cleanup(&self, documents_dir: String) -> FfiQcfLegacyCleanupPlan {
        plan_legacy_qcf_cleanup(Path::new(&documents_dir)).into()
    }

    /// Removes legacy `QCF2\d{3}\.ttf(\.download)?` files and stale `.part` staging files while
    /// preserving valid `p{page}-v4.ttf` fonts.
    pub fn qcf_sweep_legacy_fonts(
        &self,
        documents_dir: String,
    ) -> Result<FfiQcfLegacyCleanupReport, BayaanError> {
        Ok(sweep_legacy_qcf_fonts(Path::new(&documents_dir))?.into())
    }

    // ── Deprecated RN Live SQLite Dir, Annotations & Downloaded Content ─────
    // Retained strictly for legacy test coverage and M10 read-only migration
    // until dead FFI retirement in M11 (`FFI_SPEC.md` §2.4).

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use unified UserDb / TranslationEngine / TafseerEngine endpoints instead (retiring in M11)"
    )]
    pub fn configure_rn_sqlite_dir(&self, sqlite_dir: String) -> Result<(), BayaanError> {
        let dir = PathBuf::from(sqlite_dir);
        let ann_path = dir.join("verse-annotations.db");
        let db = RnAnnotationsDb::open(&ann_path)?;
        let rn_ts_path = dir.join(TIMESTAMPS_CACHE_DB_FILENAME);
        let rn_ts = if rn_ts_path.is_file() {
            LocalTimestampCacheDb::open_read_only(&rn_ts_path).ok()
        } else {
            None
        };
        *write_lock(&self.rn_sqlite_dir, "rn_sqlite_dir")? = Some(dir);
        *write_lock(&self.rn_annotations, "rn_annotations")? = Some(db);
        *write_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")? = rn_ts;
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        Ok(())
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use list_bookmarks() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_list_bookmarks(&self) -> Result<Vec<FfiRnBookmark>, BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db.list_bookmarks()?.into_iter().map(Into::into).collect())
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use add_bookmark()/remove_bookmark() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_set_bookmarks(
        &self,
        verse_keys: Vec<String>,
        bookmarked: bool,
        rewayah_id: String,
    ) -> Result<(), BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        if let Some(db) = guard.as_ref() {
            db.set_bookmarks(&verse_keys, bookmarked, &rewayah_id)?;
        }
        Ok(())
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use highlights_for_surah() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_get_highlights_for_surah(
        &self,
        surah: u16,
    ) -> Result<Vec<FfiRnHighlightEntry>, BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .get_highlights_for_surah(surah)?
            .into_iter()
            .map(|(verse_key, color)| FfiRnHighlightEntry { verse_key, color })
            .collect())
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use set_verse_highlight_color()/delete_highlights_for_verse() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_set_highlights(
        &self,
        verse_keys: Vec<String>,
        color: Option<String>,
        rewayah_id: String,
    ) -> Result<(), BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        if let Some(db) = guard.as_ref() {
            db.set_highlights(&verse_keys, color.as_deref(), &rewayah_id)?;
        }
        Ok(())
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use notes_for_verse() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_get_note(&self, verse_key: String) -> Result<Option<FfiRnNote>, BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        let Some(db) = guard.as_ref() else {
            return Ok(None);
        };
        Ok(db.get_note(&verse_key)?.map(Into::into))
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use notes_for_surah() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_get_note_keys_for_surah(&self, surah: u16) -> Result<Vec<String>, BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.get_note_keys_for_surah(surah)
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use upsert_note() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_save_note(
        &self,
        verse_key: String,
        verse_keys: Vec<String>,
        content: String,
        rewayah_id: String,
    ) -> Result<(), BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        if let Some(db) = guard.as_ref() {
            db.save_note(&verse_key, &verse_keys, &content, &rewayah_id)?;
        }
        Ok(())
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use delete_note() on UserDb instead (retiring in M11)"
    )]
    pub fn rn_delete_note(&self, verse_key: String) -> Result<(), BayaanError> {
        let guard = read_lock(&self.rn_annotations, "rn_annotations")?;
        if let Some(db) = guard.as_ref() {
            db.delete_note(&verse_key)?;
        }
        Ok(())
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use list_translation_catalog() instead (retiring in M11)"
    )]
    pub fn rn_list_downloaded_translations(&self) -> Vec<FfiRnEditionMeta> {
        let Ok(guard) = read_lock(&self.rn_sqlite_dir, "rn_sqlite_dir") else {
            return Vec::new();
        };
        let Some(dir) = guard.as_ref() else {
            return Vec::new();
        };
        list_rn_downloaded_editions(dir, "translations.db", "translation_metadata")
            .into_iter()
            .map(Into::into)
            .collect()
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use get_verse_translations() instead (retiring in M11)"
    )]
    pub fn rn_get_downloaded_translation(
        &self,
        edition_id: String,
        verse_key: String,
    ) -> Option<FfiRnTranslationText> {
        let guard = read_lock(&self.rn_sqlite_dir, "rn_sqlite_dir").ok()?;
        let dir = guard.as_ref()?;
        get_rn_downloaded_translation(dir, &edition_id, &verse_key).map(
            |(text, edition_name, is_rtl)| FfiRnTranslationText {
                text,
                edition_name,
                is_rtl,
            },
        )
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use list_tafseer_catalog() instead (retiring in M11)"
    )]
    pub fn rn_list_downloaded_tafaseer(&self) -> Vec<FfiRnEditionMeta> {
        let Ok(guard) = read_lock(&self.rn_sqlite_dir, "rn_sqlite_dir") else {
            return Vec::new();
        };
        let Some(dir) = guard.as_ref() else {
            return Vec::new();
        };
        list_rn_downloaded_editions(dir, "tafaseer.db", "tafseer_metadata")
            .into_iter()
            .map(Into::into)
            .collect()
    }

    #[deprecated(
        since = "0.2.0",
        note = "Legacy RN SQLite shim; use get_verse_tafaseer() instead (retiring in M11)"
    )]
    pub fn rn_get_downloaded_tafseer(
        &self,
        edition_id: Option<String>,
        verse_key: String,
    ) -> Option<FfiRnTafseerText> {
        let guard = read_lock(&self.rn_sqlite_dir, "rn_sqlite_dir").ok()?;
        let dir = guard.as_ref()?;
        get_rn_downloaded_tafseer(dir, edition_id.as_deref(), &verse_key).map(Into::into)
    }

    // ── Mushaf, Study & Search Read Helpers (Zero SQLite in Swift) ──────────

    pub fn mushaf_verse_words(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> Result<Vec<bayaan_models::MushafWord>, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        engine.verse_words(script, rewayah, verse_key)
    }

    pub fn mushaf_page_line_count(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> Result<u8, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(if page_number <= 2 { 8 } else { 15 });
        };
        engine.page_line_count(script, page_number)
    }

    pub fn mushaf_first_verse_on_page(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> Result<Option<VerseKey>, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(None);
        };
        engine.first_verse_on_page(script, page_number)
    }

    pub fn mushaf_word_readings(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> Result<Option<FfiWordReadingSlot>, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(None);
        };
        Ok(engine
            .read_word_readings(verse_key, position)?
            .map(Into::into))
    }

    pub fn search_all_roots(&self) -> Result<Vec<FfiQuranRoot>, BayaanError> {
        let _ = self.ensure_search();
        let guard = read_lock(&self.search, "search")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db.all_roots().into_iter().map(Into::into).collect())
    }

    pub fn search_root_lemmas(&self, root_id: u32) -> Result<Vec<FfiQuranRootLemma>, BayaanError> {
        let _ = self.ensure_search();
        let guard = read_lock(&self.search, "search")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .lemmas_with_postings_for_root(root_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Executes an exact morphological root search against `quran-search-v1.db` lemma postings
    /// for `root_id`, optionally narrowed to a single `lemma_id` (`SearchDb::search_root_by_id`).
    #[uniffi::method(default(lemma_id = None))]
    pub fn search_root_by_id(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
    ) -> Result<FfiRootSearchHits, BayaanError> {
        self.ensure_search()?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        Ok(db.search_root_by_id(root_id, lemma_id)?.into())
    }

    /// Resolves a spaced or unspaced Arabic root string (e.g. `"ر ح م"`, `"رحم"`, or `"root:رحم"`)
    /// to its canonical root entry and decodes all morphological verse postings across its lemmas.
    pub fn search_root(&self, root_text: String) -> Result<Option<FfiRootSearchHits>, BayaanError> {
        self.ensure_search()?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        Ok(db.root_details(&root_text)?.map(Into::into))
    }

    /// Lists all thematic passage ranges in `surah` (`1..=114`) from `ayah-themes.db`.
    pub fn themes_for_surah(&self, surah: u16) -> Result<Vec<FfiAyahTheme>, BayaanError> {
        let _ = self.ensure_word_study();
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .themes_for_surah(surah)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Computes Layer 0 `theme_zebra` verse theme indices for `page` from `ayah-themes.db`
    /// (`ThemeDataService.ts` 1:1 parity — even `theme_index` paints `Color(textColor).alpha(0.12)`).
    pub fn get_page_theme_zebra_entries(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Vec<FfiPageThemeZebraEntry>, BayaanError> {
        self.ensure_mushaf()?;
        // Snapshot distinct verses & surahs on this page, then DROP `mushaf` lock BEFORE
        // acquiring `word_study` (strict acyclic lock hierarchy).
        let (ordered_verses, surahs) = {
            let guard = read_lock(&self.mushaf, "mushaf")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "mushaf".to_owned(),
            })?;
            let layout = engine.get_page(script, rewayah, page)?;
            let mut verses: Vec<VerseKey> = Vec::new();
            let mut seen_verses: HashSet<VerseKey> = HashSet::new();
            let mut surah_list: Vec<u16> = Vec::new();
            for line in &layout.lines {
                if line.line_type != bayaan_models::MushafLineType::Ayah {
                    continue;
                }
                for w in &line.words {
                    if seen_verses.insert(w.verse_key) {
                        verses.push(w.verse_key);
                    }
                    if !surah_list.contains(&w.verse_key.surah) {
                        surah_list.push(w.verse_key.surah);
                    }
                }
            }
            (verses, surah_list)
        };

        let _ = self.ensure_word_study();
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };

        let mut themes_by_surah: HashMap<u16, Vec<bayaan_db::AyahTheme>> = HashMap::new();
        for s in surahs {
            let surah_themes = db.themes_for_surah(s)?;
            themes_by_surah.insert(s, surah_themes);
        }

        let mut out = Vec::new();
        for vk in ordered_verses {
            let Some(surah_themes) = themes_by_surah.get(&vk.surah) else {
                continue;
            };
            if let Some((idx, theme)) = surah_themes
                .iter()
                .enumerate()
                .find(|(_, t)| vk.ayah >= t.ayah_from && vk.ayah <= t.ayah_to)
            {
                let theme_index = idx as u32;
                out.push(FfiPageThemeZebraEntry {
                    verse_key: vk,
                    theme_index,
                    is_even_theme: theme_index.is_multiple_of(2),
                    theme: theme.theme.clone(),
                    ayah_from: theme.ayah_from,
                    ayah_to: theme.ayah_to,
                });
            }
        }
        Ok(out)
    }

    /// Computes Hafs Tajweed spans for a single word at exact 1-based `word_position` within
    /// `verse_key` (using QPC Hafs Tajweed data when loaded, falling back to Rust's algorithmic
    /// Hafs Tajweed analyzer).
    pub fn get_word_tajweed_spans(
        &self,
        verse_key: VerseKey,
        word_position: u16,
        text: String,
        dark_mode: bool,
    ) -> Result<Vec<FfiTajweedSpan>, BayaanError> {
        if text.is_empty() {
            return Ok(Vec::new());
        }
        let cfg = TajweedConfig::for_theme(dark_mode);
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        if let Some(engine) = guard.as_ref()
            && word_position > 0
        {
            let dk_positions = bayaan_quran::qul_to_dk_positions(verse_key, word_position);
            return Ok(convert_tajweed_spans(
                engine
                    .tajweed()
                    .analyze_word_positions(verse_key, &dk_positions, &text, &cfg),
            ));
        }
        Ok(convert_tajweed_spans(analyze_text_tajweed(&text, &cfg)))
    }

    /// Computes Hafs Tajweed spans for a single verse text (using QPC Hafs Tajweed data when
    /// loaded, falling back to Rust's algorithmic Hafs Tajweed analyzer).
    pub fn get_verse_tajweed_spans(
        &self,
        verse_key: VerseKey,
        text: String,
        dark_mode: bool,
    ) -> Result<Vec<FfiTajweedSpan>, BayaanError> {
        if text.is_empty() {
            return Ok(Vec::new());
        }
        let cfg = TajweedConfig::for_theme(dark_mode);
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        if let Some(engine) = guard.as_ref() {
            return Ok(convert_tajweed_spans(
                engine.tajweed().analyze_verse_text(verse_key, &text, &cfg),
            ));
        }
        Ok(convert_tajweed_spans(analyze_text_tajweed(&text, &cfg)))
    }

    /// Resolves exact `"surah:ayah:position"` word keys containing Allah/Rabb divine names on
    /// `page` in pure Rust (drives QCF 1440 mono-overlay highlighting without Swift regexes).
    pub fn get_page_allah_name_word_keys(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Vec<String>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        // For QCF layouts, inspect Digital Khatt Arabic word texts on the same 604p page
        // because QCF `words` carry PUA glyph codes rather than Unicode Arabic text.
        let text_script = match script {
            MushafScript::QcfV1 | MushafScript::QcfV2 => MushafScript::Madani1421,
            other => other,
        };
        let layout = engine.get_page(text_script, rewayah, page)?;
        let mut keys = Vec::new();
        for line in &layout.lines {
            if line.line_type != bayaan_models::MushafLineType::Ayah {
                continue;
            }
            for w in &line.words {
                if !w.is_ayah_end && word_contains_allah_name(&w.text) {
                    keys.push(format!(
                        "{}:{}:{}",
                        w.verse_key.surah, w.verse_key.ayah, w.position
                    ));
                }
            }
        }
        Ok(keys)
    }

    pub fn study_matching_ayahs(
        &self,
        verse_key: VerseKey,
        limit: u16,
    ) -> Result<Vec<bayaan_models::SimilarVerseMatch>, BayaanError> {
        let _ = self.ensure_word_study();
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.matching_ayahs_for_verse(verse_key, limit)
    }

    pub fn study_mutashabihat(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<SimilarVerseGroup>, BayaanError> {
        let _ = self.ensure_word_study();
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.mutashabihat_for_verse(verse_key)
    }

    // ── M2: 4 Renderers, 20-Rewayah Taxonomy, Diffs/Silah, Basmala, Palettes & Drag Selection ──

    /// Resolves exact rendering, font family, page count (`604`), and Hafs-only gating metadata
    /// for one of the 4 `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`).
    pub fn resolve_mushaf_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
    ) -> FfiRendererResolution {
        resolve_renderer_for_rewayah(renderer, rewayah).into()
    }

    /// Returns the complete 20-rewayah taxonomy (8 bundled + 12 taxonomy-only) matching
    /// `origin/develop` `services/rewayah/RewayahIdentity.ts`.
    pub fn rewayah_taxonomy(&self) -> Vec<FfiRewayahTaxonomyEntry> {
        all_rewayah_taxonomy().iter().map(Into::into).collect()
    }

    /// Resolves any canonical slug or legacy/registry alias into its [`FfiRewayahTaxonomyEntry`].
    pub fn resolve_rewayah_slug(&self, input: String) -> Option<FfiRewayahTaxonomyEntry> {
        resolve_rewayah_taxonomy(&input).map(Into::into)
    }

    /// Loads a page through one of the 4 canonical `origin/develop` renderers (all strictly
    /// 604 pages), returning BOTH the [`PageLayout`] and exact gating/fallback metadata.
    pub fn load_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
    ) -> Result<FfiRendererPageBundle, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let (layout, resolution) = engine.get_page_for_renderer(renderer, rewayah, page_number)?;
        Ok(FfiRendererPageBundle {
            layout: (*layout).clone(),
            resolution: resolution.into(),
        })
    }

    /// Loads and shapes a page for one of the 4 canonical `origin/develop` renderers (`dk_v1`,
    /// `dk_v2`, `dk_indopak`, `qcf_v2`), automatically binding `DigitalKhattIndoPak` for Hafs
    /// `dk_indopak`, auto-gating non-Hafs `dk_indopak` -> `dk_v2`, applying Hafs-only Tajweed
    /// gating, honoring explicit `font_size_px` & cooperative cancellation, zeroing double-counted
    /// horizontal padding, and substituting authentic rewayah Basmala spellings (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(font_size_px = None, cancel = None))]
    pub fn shape_mushaf_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        dark_mode: bool,
        tajweed_enabled: bool,
        font_size_px: Option<f32>,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRendererShapedPageBundle, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_mushaf()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let safe_w = if viewport_width.is_finite() && viewport_width > 0.0 {
            viewport_width
        } else {
            NORMALIZED_VIEWPORT_WIDTH
        };
        let safe_h = if viewport_height.is_finite() && viewport_height > 0.0 {
            viewport_height
        } else {
            safe_w * 1.55
        };
        let mut metrics = digital_khatt_metrics(safe_w, safe_h);
        // Zero out internal padding so Rust shapes 1:1 edge-to-edge across the caller's
        // inner line width (`safe_w`) instead of double-subtracting horizontal margins.
        metrics.padding_horizontal = 0.0;
        metrics.padding_top = 0.0;
        metrics.padding_bottom = 0.0;
        if let Some(fs) = font_size_px
            && fs.is_finite()
            && fs > 0.0
        {
            metrics.font_size = fs;
            metrics.min_word_gap = (fs * 0.08).max(1.5);
            metrics.preferred_word_gap = (fs * 0.16).max(3.0);
        }
        let (shaped, resolution) = engine.shape_page_for_renderer_arc(
            renderer,
            rewayah,
            page_number,
            safe_w,
            safe_h,
            &metrics,
        )?;
        check_cancelled(&cancel)?;
        let tajweed_by_line = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            let cfg = TajweedConfig::for_theme(dark_mode);
            engine
                .page_tajweed_spans(resolution.layout_script, rewayah, page_number, &cfg)?
                .into_iter()
                .map(|(line_num, spans)| (line_num, convert_tajweed_spans(spans)))
                .collect()
        } else {
            HashMap::new()
        };
        Ok(FfiRendererShapedPageBundle {
            page: FfiShapedPage::from_shaped(&shaped, &tajweed_by_line),
            resolution: resolution.into(),
        })
    }

    /// Computes page-level cross-rewayah whole-word diff background spans (`#FF6B35` @ 30%)
    /// and foreground Silah (`#8A4FFF`) spans from `<prefix>-diff.json` (always empty for Hafs).
    pub fn get_page_rewayah_diffs(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> Result<FfiPageRewayahDiffs, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        Ok(engine
            .page_rewayah_diffs(script, rewayah, page_number)?
            .into())
    }

    /// Returns the authentic Digital Khatt surah-opening Basmala text for `(rewayah, surah)`
    /// from `<prefix>-basmala.json` (e.g. Susi surah 14/15 `بِّسْمِ`, Hafs default otherwise).
    pub fn get_rewayah_basmala_text(
        &self,
        rewayah: RewayahId,
        surah: Option<u16>,
    ) -> Result<String, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        Ok(engine.rewayah_basmala_text(rewayah, surah))
    }

    /// Returns the 4 canonical Allah/Rabb highlight color options (Gold, Emerald, Crimson, Indigo).
    pub fn allah_name_highlight_options(&self) -> Vec<FfiAllahNameHighlightOption> {
        ALLAH_NAME_HIGHLIGHT_OPTIONS
            .iter()
            .map(Into::into)
            .collect()
    }

    /// Returns all 5 verse highlight colors (Yellow, Green, Blue, Orange, Purple) plus
    /// Bookmark Teal (`#40BEBE`, `0x5740_BEBE`).
    pub fn verse_highlight_palette(&self) -> Vec<FfiVerseHighlightColorSpec> {
        all_verse_highlight_colors()
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Computes per-line Allah/Rabb name spans paired with the resolved light/dark hex color
    /// for `color_key` (`"gold"` | `"emerald"` | `"blue"` | `"rose"`).
    pub fn get_page_allah_name_spans_colored(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        color_key: String,
        dark_mode: bool,
    ) -> Result<Vec<FfiLineAllahNameSpans>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let color = match color_key.trim().to_ascii_lowercase().as_str() {
            "emerald" | "green" => AllahNameColor::Emerald,
            "blue" | "indigo" => AllahNameColor::Blue,
            "rose" | "crimson" | "red" => AllahNameColor::Rose,
            _ => AllahNameColor::Gold,
        };
        let color_hex = allah_name_color_hex(color, dark_mode).to_owned();
        let layout = engine.get_page(script, rewayah, page)?;
        let mut out = Vec::new();
        for line in &layout.lines {
            let line_text = line
                .words
                .iter()
                .map(|w| w.text.as_str())
                .collect::<Vec<_>>()
                .join(" ");
            let spans: Vec<FfiAllahNameSpan> = find_allah_name_spans(&line_text)
                .into_iter()
                .map(Into::into)
                .collect();
            if !spans.is_empty() {
                out.push(FfiLineAllahNameSpans {
                    line_number: line.line_number,
                    color_hex: color_hex.clone(),
                    spans,
                });
            }
        }
        Ok(out)
    }

    /// O(1)-cached detailed tap hit-test returning BOTH exact word + line character index
    /// AND rewayah verse-unit key (`None` with `is_unnumbered_fatiha_basmala = true` on `1:0`).
    #[allow(clippy::too_many_arguments)]
    pub fn hit_test_detailed(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        x: f32,
        y: f32,
    ) -> Result<Option<FfiMushafTapHit>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        Ok(engine
            .hit_test_detailed(
                script,
                rewayah,
                page_number,
                viewport_width,
                viewport_height,
                &metrics,
                x,
                y,
            )?
            .map(Into::into))
    }

    /// Computes forward-only rewayah verse-unit drag selection across `page_number` between
    /// `start_word_id` and `current_word_id` (`verseUnitDragSelect.ts` 1:1 parity).
    ///
    /// Explicitly returns an EMPTY selection with `is_unnumbered_fatiha_basmala = true` on `1:0`.
    pub fn select_verse_units_in_range(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        start_word_id: u32,
        current_word_id: Option<u32>,
    ) -> Result<FfiVerseUnitSelection, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        Ok(engine
            .select_verse_units_in_range(
                script,
                rewayah,
                page_number,
                start_word_id,
                current_word_id,
            )?
            .into())
    }

    /// Combines O(1)-cached tap hit-testing at `(start_x, start_y)` and `(current_x, current_y)`
    /// with forward-only rewayah verse-unit drag selection (`verseUnitDragSelect.ts` 1:1).
    #[allow(clippy::too_many_arguments)]
    pub fn select_verse_units_by_points(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        start_x: f32,
        start_y: f32,
        current_x: f32,
        current_y: f32,
    ) -> Result<FfiVerseUnitSelection, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        Ok(engine
            .select_verse_units_by_points(
                script,
                rewayah,
                page_number,
                viewport_width,
                viewport_height,
                &metrics,
                start_x,
                start_y,
                current_x,
                current_y,
            )?
            .into())
    }

    // ── M2: Complete Study ('similar' vs 'phrases'), Word Study ('words' vs 'books'), WBW Audio ──

    /// Constructs the canonical 1-based word-only Hafs WBW audio URL
    /// (`https://audio.qurancdn.com/wbw/{surah:03}_{ayah:03}_{word_position:03}.mp3`),
    /// strictly skipping stop marks (`origin/develop` `services/wbw/wordAudio.ts:6-31`).
    pub fn word_audio_url(
        &self,
        surah: u16,
        ayah: u16,
        word_position: u16,
    ) -> Result<String, BayaanError> {
        bayaan_db::word_audio_url(surah, ayah, word_position)
    }

    /// Returns Similar Verses (`'similar'` tab from `matching-ayah.db`) scored >= `min_score`.
    pub fn study_similar_verses(
        &self,
        verse_key: VerseKey,
        min_score: u16,
    ) -> Result<Vec<SimilarVerseMatch>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.matching_ayahs_for_verse(verse_key, min_score)
    }

    /// Returns Shared Phrases (`'phrases'` tab from `mutashabihat.db`) with exact occurrence counts.
    pub fn study_shared_phrases(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<FfiSharedPhraseGroup>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .shared_phrases_for_verse(verse_key)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns `true` if `verse_key` has at least one Similar Verse (`'similar'` tab badge).
    pub fn study_has_similar_verses(&self, verse_key: VerseKey) -> Result<bool, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(false);
        };
        db.has_similar_verses(verse_key)
    }

    /// Returns `true` if `verse_key` has at least one Shared Phrase (`'phrases'` tab badge).
    pub fn study_has_shared_phrases(&self, verse_key: VerseKey) -> Result<bool, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(false);
        };
        db.has_shared_phrases(verse_key)
    }

    /// Lists all classical I'rab commentary books in `irab-v2.db`.
    pub fn irab_books(&self) -> Result<Vec<FfiIrabBookInfo>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db.books().into_iter().map(Into::into).collect())
    }

    /// Returns classical I'rab commentary passages grouped & deduplicated by book across `verse_keys`
    /// (Word Study `'books'` tab).
    pub fn irab_book_passages_for_verses(
        &self,
        verse_keys: Vec<VerseKey>,
    ) -> Result<Vec<FfiIrabBookPassages>, BayaanError> {
        self.ensure_irab()?;
        let guard = read_lock(&self.irab, "irab")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(db
            .book_passages_for_verses(&verse_keys)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists all Gharib al-Quran dictionary sources in `gharib-v1.db`.
    pub fn gharib_sources(&self) -> Result<Vec<WordStudySource>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.gharib_sources()
    }

    /// Lists all Rasm orthographic note sources in `rasm-v1.db`.
    pub fn rasm_sources(&self) -> Result<Vec<WordStudySource>, BayaanError> {
        self.ensure_word_study()?;
        let guard = read_lock(&self.word_study, "word_study")?;
        let Some(db) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        db.rasm_sources()
    }

    /// Returns all cross-rewayah reading differences across `verse_key` from `dk_readings.db`.
    pub fn mushaf_verse_readings(
        &self,
        verse_key: VerseKey,
    ) -> Result<Vec<FfiWordReadingSlot>, BayaanError> {
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(engine) = guard.as_ref() else {
            return Ok(Vec::new());
        };
        Ok(engine
            .read_verse_readings(verse_key)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns space-joined Latin transliteration for `verse_key` from `wbw-en.db`.
    pub fn get_verse_transliteration(&self, verse_key: VerseKey) -> Result<String, BayaanError> {
        self.ensure_wbw()?;
        let guard = read_lock(&self.wbw, "wbw")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "wbw-en.db".to_owned(),
        })?;
        db.verse_transliteration(verse_key)
    }

    /// Returns the complete Word Study `'words'` tab payload for `verse_key` (WBW words with
    /// 1-based word-only audio URLs, per-word I'rab, Gharib glosses, Rasm notes, cross-rewayah
    /// readings, and verse transliteration). Acquires each subsystem lock sequentially (never nested).
    pub fn get_word_study_words_tab(
        &self,
        verse_key: VerseKey,
        language: Option<LanguageCode>,
    ) -> Result<FfiWordStudyWordsTab, BayaanError> {
        verse_key.validate()?;
        let wbw_words = self.wbw_for_verse(verse_key, language).unwrap_or_default();
        let transliteration = wbw_words
            .iter()
            .filter_map(|w| w.transliteration.as_deref())
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .collect::<Vec<_>>()
            .join(" ");
        let irab_words = self.irab_for_verse(verse_key).unwrap_or_default();
        let gharib_entries = self.gharib_for_verse(verse_key).unwrap_or_default();
        let rasm_notes = self.rasm_for_verse(verse_key).unwrap_or_default();
        let rewayah_readings = self.mushaf_verse_readings(verse_key).unwrap_or_default();

        Ok(FfiWordStudyWordsTab {
            verse_key,
            wbw_words,
            irab_words,
            gharib_entries,
            rasm_notes,
            rewayah_readings,
            transliteration,
        })
    }

    /// Returns the complete Word Study `'books'` tab payload (classical I'rab books & passages)
    /// across one or more selected `verse_keys`.
    pub fn get_word_study_books_tab(
        &self,
        verse_keys: Vec<VerseKey>,
    ) -> Result<FfiWordStudyBooksTab, BayaanError> {
        for vk in &verse_keys {
            vk.validate()?;
        }
        let books = self.irab_book_passages_for_verses(verse_keys.clone())?;
        Ok(FfiWordStudyBooksTab { verse_keys, books })
    }
}

// ── Internal Lazy-Open, Observer Delivery & Timestamps Lookup Helpers ───────

impl BayaanEngine {
    fn snapshot_asset_paths(&self) -> Result<Option<ResolvedAssetPaths>, BayaanError> {
        Ok(read_lock(&self.asset_paths, "asset_paths")?.clone())
    }

    /// Rule 8: clone the `Arc<dyn BayaanEngineObserver>` and DROP `observer` lock BEFORE
    /// invoking `on_engine_event`. Callers MUST hold zero other engine locks when calling this.
    fn emit_event(&self, event: FfiEngineEvent) {
        let maybe_obs = match self.observer.read() {
            Ok(guard) => guard.clone(),
            Err(_) => None,
        };
        if let Some(obs) = maybe_obs {
            obs.on_engine_event(event);
        }
    }

    pub(crate) fn next_monotonic_ms(&self) -> i64 {
        let wall = current_unix_ms();
        let mut prev = self.monotonic_clock_ms.load(Ordering::Acquire);
        loop {
            let next = wall.max(prev.saturating_add(1));
            match self.monotonic_clock_ms.compare_exchange_weak(
                prev,
                next,
                Ordering::AcqRel,
                Ordering::Acquire,
            ) {
                Ok(_) => return next,
                Err(actual) => prev = actual,
            }
        }
    }

    pub(crate) fn emit_user_data_changed(&self, domains: Vec<FfiUserDataDomain>) {
        if !domains.is_empty() {
            self.emit_event(FfiEngineEvent::UserDataChanged { domains });
        }
    }

    fn emit_all_migration_user_data_changed(&self) {
        self.emit_user_data_changed(vec![
            FfiUserDataDomain::Settings,
            FfiUserDataDomain::Bookmarks,
            FfiUserDataDomain::Highlights,
            FfiUserDataDomain::Notes,
            FfiUserDataDomain::Playlists,
            FfiUserDataDomain::LovedTracks,
            FfiUserDataDomain::FavoriteReciters,
            FfiUserDataDomain::RecentlyPlayed,
            FfiUserDataDomain::Adhkar,
            FfiUserDataDomain::Downloads,
            FfiUserDataDomain::Uploads,
            FfiUserDataDomain::RecitationLog,
            FfiUserDataDomain::SearchHistory,
            FfiUserDataDomain::Analytics,
        ]);
    }

    fn emit_download_status(&self, status: &DownloadStatus) {
        self.emit_event(FfiEngineEvent::DownloadProgress {
            task_id: status.task_id.clone(),
            kind: status.kind,
            bytes_done: status.bytes_done,
            bytes_total: status.bytes_total,
            state: status.state,
        });
    }

    fn build_asset_report(&self) -> Result<FfiAssetLoadReport, BayaanError> {
        let mushaf_loaded = read_lock(&self.mushaf, "mushaf")?.is_some();
        let search_loaded = read_lock(&self.search, "search")?.is_some();
        let irab_loaded = read_lock(&self.irab, "irab")?.is_some();
        let word_study_loaded = read_lock(&self.word_study, "word_study")?.is_some();
        let wbw_loaded = read_lock(&self.wbw, "wbw")?.is_some();
        let timestamps_loaded = read_lock(&self.timestamps, "timestamps")?.is_some();
        let (adhkar_loaded, adhkar_count) = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            (
                guard.is_some(),
                guard
                    .as_ref()
                    .map_or(0, |a| a.all_adhkar().len().min(u32::MAX as usize) as u32),
            )
        };
        let (reciters_loaded, reciters_count) = {
            let guard = read_lock(&self.reciters, "reciters")?;
            (
                guard.is_some(),
                guard
                    .as_ref()
                    .map_or(0, |c| c.len().min(u32::MAX as usize) as u32),
            )
        };

        Ok(FfiAssetLoadReport {
            mushaf_loaded,
            fonts_loaded_count: self.fonts_loaded_count.load(Ordering::Acquire),
            qpc_tajweed_loaded: self.qpc_tajweed_loaded.load(Ordering::Acquire),
            locales_loaded: self.locales_from_disk.load(Ordering::Acquire),
            search_loaded,
            irab_loaded,
            word_study_loaded,
            wbw_loaded,
            timestamps_loaded,
            adhkar_loaded,
            adhkar_count,
            reciters_loaded,
            reciters_count,
            bundled_translations_imported: self
                .bundled_translations_imported
                .load(Ordering::Acquire),
            bundled_tafaseer_imported: self.bundled_tafaseer_imported.load(Ordering::Acquire),
        })
    }

    // ── Transparent Lazy-Open Helpers (Zero Locks Held During Disk/SQLite I/O) ─

    pub(crate) fn ensure_mushaf(&self) -> Result<(), BayaanError> {
        if read_lock(&self.mushaf, "mushaf")?.is_some() {
            return Ok(());
        }
        let Some(paths) = self.snapshot_asset_paths()? else {
            return Ok(());
        };
        if paths.mushaf_dir.is_none() {
            return Ok(());
        }
        let (opened, fonts_loaded, qpc_loaded) = open_mushaf_from_paths(&paths, self.memory_tier)?;
        if let Some(engine) = opened {
            let mut guard = write_lock(&self.mushaf, "mushaf")?;
            if guard.is_none() {
                *guard = Some(engine);
                self.fonts_loaded_count
                    .store(fonts_loaded, Ordering::Release);
                self.qpc_tajweed_loaded.store(qpc_loaded, Ordering::Release);
            }
        }
        Ok(())
    }

    fn ensure_qcf_pages(&self) -> Result<(), BayaanError> {
        if read_lock(&self.qcf_pages, "qcf_pages")?.is_some() {
            return Ok(());
        }
        let Some(qcf_path) = self
            .snapshot_asset_paths()?
            .and_then(|p| p.qcf_pages_json)
            .filter(|p| p.is_file())
        else {
            return Ok(());
        };
        if let Ok(index) = QcfPagesIndex::from_file(&qcf_path) {
            let mut guard = write_lock(&self.qcf_pages, "qcf_pages")?;
            if guard.is_none() {
                *guard = Some(index);
            }
        }
        Ok(())
    }

    pub(crate) fn ensure_search(&self) -> Result<(), BayaanError> {
        if read_lock(&self.search, "search")?.is_some() {
            return Ok(());
        }
        let Some(paths) = self.snapshot_asset_paths()? else {
            return Ok(());
        };
        let opened = match (&paths.search_db, &paths.search_text_db) {
            (Some(s), Some(t)) => Some(SearchDb::open_with_text_db(s, t)?),
            (Some(s), None) => Some(SearchDb::open(s)?),
            (None, _) => None,
        };
        if let Some(db) = opened {
            let mut guard = write_lock(&self.search, "search")?;
            if guard.is_none() {
                *guard = Some(db);
            }
        }
        Ok(())
    }

    fn ensure_irab(&self) -> Result<(), BayaanError> {
        if read_lock(&self.irab, "irab")?.is_some() {
            return Ok(());
        }
        let Some(path) = self.snapshot_asset_paths()?.and_then(|p| p.irab_db) else {
            return Ok(());
        };
        let db = IrabDb::open(&path)?;
        let mut guard = write_lock(&self.irab, "irab")?;
        if guard.is_none() {
            *guard = Some(db);
        }
        Ok(())
    }

    fn ensure_word_study(&self) -> Result<(), BayaanError> {
        if read_lock(&self.word_study, "word_study")?.is_some() {
            return Ok(());
        }
        let Some(ws_paths) = self
            .snapshot_asset_paths()?
            .and_then(|p| p.word_study_paths)
        else {
            return Ok(());
        };
        let db = WordStudyDb::open(ws_paths)?;
        let mut guard = write_lock(&self.word_study, "word_study")?;
        if guard.is_none() {
            *guard = Some(db);
        }
        Ok(())
    }

    fn ensure_wbw(&self) -> Result<(), BayaanError> {
        if read_lock(&self.wbw, "wbw")?.is_some() {
            return Ok(());
        }
        let Some(paths) = self.snapshot_asset_paths()? else {
            return Ok(());
        };
        let Some(base) = paths.wbw_base_db else {
            return Ok(());
        };
        let db = WbwDb::open(&base)?;
        let mut guard = write_lock(&self.wbw, "wbw")?;
        if guard.is_none() {
            *guard = Some(db);
        }
        drop(guard);
        if let Some(dir) = paths.wbw_overlay_dir {
            let mut overlay = write_lock(&self.wbw_overlay_dir, "wbw_overlay_dir")?;
            if overlay.is_none() {
                *overlay = Some(dir);
            }
        }
        Ok(())
    }

    fn snapshot_timestamp_rewayat_ids(&self) -> Result<HashSet<String>, BayaanError> {
        let guard = read_lock(&self.timestamps, "timestamps")?;
        Ok(guard
            .as_ref()
            .map(|ts| {
                ts.list_reciters()
                    .into_iter()
                    .map(|m| m.rewayat_id)
                    .collect()
            })
            .unwrap_or_default())
    }

    fn ensure_timestamps(&self) -> Result<(), BayaanError> {
        if read_lock(&self.timestamps, "timestamps")?.is_some() {
            return Ok(());
        }
        let Some(path) = self.snapshot_asset_paths()?.and_then(|p| p.timestamps_db) else {
            return Ok(());
        };
        let db = TimestampsDb::open(&path)?;
        let ts_ids: HashSet<String> = db
            .list_reciters()
            .into_iter()
            .map(|m| m.rewayat_id)
            .collect();
        let installed = {
            let mut guard = write_lock(&self.timestamps, "timestamps")?;
            if guard.is_none() {
                *guard = Some(db);
                self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
                true
            } else {
                false
            }
        };
        // Rule 6: `timestamps` write lock is dropped above before acquiring `reciters` write lock.
        if installed && !ts_ids.is_empty() {
            let mut reciters_guard = write_lock(&self.reciters, "reciters")?;
            if let Some(ref mut catalog) = *reciters_guard {
                catalog.mark_timestamp_rewayat_ids(&ts_ids);
            }
        }
        Ok(())
    }

    pub(crate) fn ensure_adhkar(&self) -> Result<(), BayaanError> {
        if read_lock(&self.adhkar, "adhkar")?.is_some() {
            return Ok(());
        }
        let Some(paths) = self.snapshot_asset_paths()? else {
            return Ok(());
        };
        if let Some(engine) = load_adhkar_from_paths(&paths) {
            let mut guard = write_lock(&self.adhkar, "adhkar")?;
            if guard.is_none() {
                *guard = Some(engine);
            }
        }
        Ok(())
    }

    pub(crate) fn ensure_reciters(&self) -> Result<(), BayaanError> {
        if read_lock(&self.reciters, "reciters")?.is_some() {
            return Ok(());
        }
        let Some(paths) = self.snapshot_asset_paths()? else {
            return Ok(());
        };
        let Some(mut catalog) = load_reciters_from_paths(&paths) else {
            return Ok(());
        };
        // Ensure bundled `timestamps.db` is opened before snapshotting `ts_ids` so cold-launch
        // reciter queries (`search_reciters`, `get_home_feed`, etc.) after `open_fast` never
        // permanently miss `has_timestamps` badges while `hydrate_background` is still running.
        let _ = self.ensure_timestamps();
        // Rule 6: snapshot `ts_ids` and DROP `timestamps` before acquiring `reciters` write lock.
        let ts_ids = self.snapshot_timestamp_rewayat_ids()?;
        if !ts_ids.is_empty() {
            catalog.mark_timestamp_rewayat_ids(&ts_ids);
        }
        let mut guard = write_lock(&self.reciters, "reciters")?;
        if guard.is_none() {
            *guard = Some(catalog);
            self.reciters_epoch.fetch_add(1, Ordering::AcqRel);
        } else if !ts_ids.is_empty()
            && let Some(ref mut existing) = *guard
        {
            existing.mark_timestamp_rewayat_ids(&ts_ids);
        }
        Ok(())
    }

    fn ensure_translations(&self) -> Result<(), BayaanError> {
        if read_lock(&self.translations, "translations")?.is_some() {
            return Ok(());
        }
        let _init_guard = lock_state(&self.translations_init, "translations_init")?;
        if read_lock(&self.translations, "translations")?.is_some() {
            return Ok(());
        }
        let opened = match &self.content_db_dir {
            Some(dir) => TranslationEngine::open(dir.join("translations.db"))?,
            None => TranslationEngine::open_in_memory()?,
        };
        if let Some(paths) = self.snapshot_asset_paths()? {
            let imported = import_bundled_translations(&opened, &paths, current_unix_ms());
            if imported > 0 {
                self.bundled_translations_imported
                    .fetch_add(imported, Ordering::AcqRel);
            }
        }
        let mut guard = write_lock(&self.translations, "translations")?;
        if guard.is_none() {
            *guard = Some(opened);
        }
        Ok(())
    }

    fn ensure_tafseer(&self) -> Result<(), BayaanError> {
        if read_lock(&self.tafseer, "tafseer")?.is_some() {
            return Ok(());
        }
        let _init_guard = lock_state(&self.tafseer_init, "tafseer_init")?;
        if read_lock(&self.tafseer, "tafseer")?.is_some() {
            return Ok(());
        }
        let opened = match &self.content_db_dir {
            Some(dir) => TafseerEngine::open(dir.join("tafaseer.db"))?,
            None => TafseerEngine::open_in_memory()?,
        };
        if let Some(paths) = self.snapshot_asset_paths()? {
            let imported = import_bundled_tafaseer(&opened, &paths, current_unix_ms());
            if imported > 0 {
                self.bundled_tafaseer_imported
                    .fetch_add(imported, Ordering::AcqRel);
            }
        }
        let mut guard = write_lock(&self.tafseer, "tafseer")?;
        if guard.is_none() {
            *guard = Some(opened);
        }
        Ok(())
    }

    fn compute_live_content_sync_signature(&self) -> Result<Option<String>, BayaanError> {
        let ts_sig = self
            .user_db
            .migration_stage_checksum(bayaan_db::MigrationStage::TimestampsCache)?;
        let ed_sig = self
            .user_db
            .migration_stage_checksum(bayaan_db::MigrationStage::OfflineEditions)?;
        match (ts_sig, ed_sig) {
            (Some(t), Some(e)) => Ok(Some(format!("{t}:{e}"))),
            _ => Ok(None),
        }
    }

    fn ensure_timestamps_cache_open(&self) -> Result<(), BayaanError> {
        if read_lock(&self.timestamps_cache, "timestamps_cache")?.is_some() {
            return Ok(());
        }
        let opened = match &self.content_db_dir {
            Some(dir) => {
                LocalTimestampCacheDb::open_read_write(dir.join(TIMESTAMPS_CACHE_DB_FILENAME))?
            }
            None => LocalTimestampCacheDb::open_in_memory()?,
        };
        let mut guard = write_lock(&self.timestamps_cache, "timestamps_cache")?;
        if guard.is_none() {
            *guard = Some(opened);
        }
        Ok(())
    }

    /// Synchronizes migrated offline Tafaseer, Translations, and Surah Timestamps from
    /// `UserDb`'s staging tables into the live `TafseerEngine` (`tafaseer.db`), `TranslationEngine`
    /// (`translations.db`), and `LocalTimestampCacheDb` (`timestamps_v5.db`) with full FTS5
    /// indexing, idempotent `user_meta` gating, and strict acyclic lock discipline.
    fn sync_migrated_offline_content_to_live_engines(
        &self,
        now_ms: i64,
        cancel: &Option<Arc<FfiCancellationToken>>,
    ) -> Result<(), BayaanError> {
        check_cancelled(cancel)?;
        let expected_sig = self.compute_live_content_sync_signature()?;
        if expected_sig.is_some()
            && self
                .user_db
                .get_migration_meta(LIVE_CONTENT_SYNC_SIG_META_KEY)?
                == expected_sig
        {
            return Ok(());
        }

        // 1. Live `LocalTimestampCacheDb` (`Application Support/Bayaan/timestamps_v5.db`)
        let cached_surahs = self.user_db.list_migrated_cached_surahs()?;
        if !cached_surahs.is_empty() {
            let mut payloads = Vec::with_capacity(cached_surahs.len());
            for meta in cached_surahs {
                let rows = self
                    .user_db
                    .list_migrated_ayah_timestamps_for_surah(&meta.rewayat_id, meta.surah_number)?;
                if !rows.is_empty() {
                    payloads.push((meta, rows));
                }
            }
            if !payloads.is_empty() {
                self.ensure_timestamps_cache_open()?;
                let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
                if let Some(cache_db) = guard.as_ref() {
                    let mut wrote_any = false;
                    for (meta, rows) in &payloads {
                        if cache_db.is_surah_cached(&meta.rewayat_id, meta.surah_number)? {
                            continue;
                        }
                        let raw_timings: Vec<RawAyahTiming> = rows
                            .iter()
                            .map(|r| RawAyahTiming {
                                surah: r.surah_number,
                                ayah: r.ayah_number,
                                timestamp_from_ms: r.timestamp_from_ms,
                                timestamp_to_ms: r.timestamp_to_ms,
                                duration_ms: r.duration_ms,
                            })
                            .collect();
                        cache_db.write_surah_timings(
                            &meta.rewayat_id,
                            meta.surah_number,
                            &raw_timings,
                            &meta.source,
                            meta.fetched_at_ms,
                            meta.data_version,
                        )?;
                        wrote_any = true;
                    }
                    if wrote_any {
                        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
                    }
                }
            }
        }
        check_cancelled(cancel)?;

        // 2. Live `TafseerEngine` (`Application Support/Bayaan/tafaseer.db` + FTS5)
        let taf_editions = self.user_db.list_migrated_tafseer_editions()?;
        if !taf_editions.is_empty() {
            self.ensure_tafseer()?;
            for ed in taf_editions {
                check_cancelled(cancel)?;
                let raw_verses = self
                    .user_db
                    .list_migrated_tafaseer_verses_for_edition(&ed.identifier)?;
                let mut verse_inputs = Vec::with_capacity(raw_verses.len());
                for row in raw_verses {
                    let Ok(vk) = VerseKey::new(row.surah_number, row.ayah_number) else {
                        continue;
                    };
                    verse_inputs.push(TafseerVerseInput {
                        verse_key: vk,
                        text_html: row.text,
                        group_verse_key: row.group_verse_key,
                        from_ayah: row.from_ayah,
                        to_ayah: row.to_ayah,
                    });
                }
                if verse_inputs.is_empty() {
                    continue;
                }
                let static_match = AVAILABLE_TAFASEER
                    .iter()
                    .find(|s| s.identifier == ed.identifier);
                let direction = match ed.direction.trim().to_ascii_lowercase().as_str() {
                    "ltr" => TextDirection::Ltr,
                    "rtl" => TextDirection::Rtl,
                    _ => direction_for_language(&ed.language),
                };
                let meta = TafseerEditionMeta {
                    identifier: ed.identifier.clone(),
                    name: if ed.name.trim().is_empty() {
                        static_match
                            .map(|s| s.name.to_owned())
                            .unwrap_or_else(|| ed.identifier.clone())
                    } else {
                        ed.name
                    },
                    english_name: if ed.english_name.trim().is_empty() {
                        static_match
                            .map(|s| s.english_name.to_owned())
                            .unwrap_or_else(|| ed.identifier.clone())
                    } else {
                        ed.english_name
                    },
                    author_name: static_match.map(|s| s.author_name.to_owned()),
                    language: if ed.language.trim().is_empty() {
                        static_match
                            .map(|s| s.language.to_owned())
                            .unwrap_or_else(|| "Arabic".to_owned())
                    } else {
                        ed.language
                    },
                    direction,
                };
                let dl_ms = if ed.downloaded_at_ms > 0 {
                    ed.downloaded_at_ms
                } else {
                    now_ms
                };
                let guard = read_lock(&self.tafseer, "tafseer")?;
                if let Some(engine) = guard.as_ref() {
                    let existing_count = engine.edition_verse_count(&ed.identifier)?;
                    if existing_count.is_none_or(|n| (n as usize) < verse_inputs.len()) {
                        engine.save_tafseer_verses(&meta, &verse_inputs, dl_ms)?;
                    }
                }
            }
        }
        check_cancelled(cancel)?;

        // 3. Live `TranslationEngine` (`Application Support/Bayaan/translations.db` + FTS5)
        let tr_editions = self.user_db.list_migrated_translation_editions()?;
        if !tr_editions.is_empty() {
            self.ensure_translations()?;
            for ed in tr_editions {
                check_cancelled(cancel)?;
                let raw_verses = self
                    .user_db
                    .list_migrated_translation_verses_for_edition(&ed.identifier)?;
                let mut verse_inputs = Vec::with_capacity(raw_verses.len());
                for row in raw_verses {
                    let Ok(vk) = VerseKey::new(row.surah_number, row.ayah_number) else {
                        continue;
                    };
                    verse_inputs.push(TranslationVerseInput {
                        verse_key: vk,
                        text: row.text,
                        footnotes: BTreeMap::new(),
                    });
                }
                if verse_inputs.is_empty() {
                    continue;
                }
                let direction = match ed.direction.trim().to_ascii_lowercase().as_str() {
                    "rtl" => TextDirection::Rtl,
                    "ltr" => TextDirection::Ltr,
                    _ => direction_for_language(&ed.language),
                };
                let meta = TranslationEditionMeta {
                    identifier: ed.identifier.clone(),
                    name: if ed.name.trim().is_empty() {
                        ed.identifier.clone()
                    } else {
                        ed.name
                    },
                    english_name: if ed.english_name.trim().is_empty() {
                        ed.identifier.clone()
                    } else {
                        ed.english_name
                    },
                    language: if ed.language.trim().is_empty() {
                        "en".to_owned()
                    } else {
                        ed.language
                    },
                    direction,
                };
                let dl_ms = if ed.downloaded_at_ms > 0 {
                    ed.downloaded_at_ms
                } else {
                    now_ms
                };
                let guard = read_lock(&self.translations, "translations")?;
                if let Some(engine) = guard.as_ref() {
                    let existing_count = engine.edition_verse_count(&ed.identifier)?;
                    if existing_count.is_none_or(|n| (n as usize) < verse_inputs.len()) {
                        engine.save_translation_verses(&meta, &verse_inputs, dl_ms)?;
                    }
                }
            }
        }

        if let Some(sig) = expected_sig {
            self.user_db
                .set_migration_meta(LIVE_CONTENT_SYNC_SIG_META_KEY, &sig)?;
        }
        Ok(())
    }

    /// Runs all post-migration live engine hydration steps shared identically by iOS and
    /// Android (`IR-AND-001`):
    /// 1. Live `TafseerEngine` / `TranslationEngine` / `LocalTimestampCacheDb` sync (BLOCKER-2)
    /// 2. Canonical `app:settings:v1` / `mushaf:session:v1` / `BayaanUI` pref hydration
    /// 3. Live `TimingNumberingService` reload from `timing-set-rewayah`
    /// 4. Catalog `tasbih_daily_counts` target reconciliation when `AdhkarEngine` is available
    fn finalize_live_post_migration_hydration(
        &self,
        current_locales: &[String],
        now_ms: i64,
        cancel: &Option<Arc<FfiCancellationToken>>,
    ) -> Result<(), BayaanError> {
        self.sync_migrated_offline_content_to_live_engines(now_ms, cancel)?;

        if let Some(lang) =
            hydrate_canonical_settings_from_migrated_prefs(&self.user_db, current_locales, now_ms)?
        {
            self.set_language(lang);
        }

        // Reload in-memory `TimingNumberingService` from the newly migrated `timing-set-rewayah` map.
        let refreshed_timing = hydrate_timing_numbering_service(&self.user_db);
        {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            *svc = refreshed_timing;
        }

        // Reconcile migrated `adhkar.db` `dhikr_counts` against catalog repeat targets if available.
        let _ = self.ensure_adhkar();
        let targets = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            if guard.is_some() {
                Some(adhkar_default_tasbeeh_targets(guard.as_ref()))
            } else {
                None
            }
        };
        if let Some(target_map) = targets {
            let _ = self
                .user_db
                .reconcile_tasbih_targets_from_catalog(&target_map);
        }

        Ok(())
    }

    /// Verifies that every migrated offline tafseer edition, translation edition, and cached surah
    /// timestamp is actually readable from the live `TafseerEngine`, `TranslationEngine`, and
    /// `LocalTimestampCacheDb` (preventing false-positive `passed == true` if live engines lack data).
    fn verify_live_migrated_content(
        &self,
        report: &mut bayaan_db::MigrationVerificationReport,
    ) -> Result<(), BayaanError> {
        if !report.migration_completed {
            return Ok(());
        }

        // 1. Live `LocalTimestampCacheDb` check
        let cached_surahs = self.user_db.list_migrated_cached_surahs()?;
        if !cached_surahs.is_empty() {
            let mut expected_surahs = Vec::with_capacity(cached_surahs.len());
            for meta in cached_surahs {
                let rows = self
                    .user_db
                    .list_migrated_ayah_timestamps_for_surah(&meta.rewayat_id, meta.surah_number)?;
                if !rows.is_empty() {
                    expected_surahs.push((meta.rewayat_id, meta.surah_number, rows.len()));
                }
            }
            if !expected_surahs.is_empty() {
                let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
                match guard.as_ref() {
                    None => {
                        report.passed = false;
                        report.mismatches.push(format!(
                            "live timestamps_v5.db is not open ({} migrated cached surahs missing)",
                            expected_surahs.len()
                        ));
                    }
                    Some(cache_db) => {
                        for (rewayat_id, surah_num, expected_len) in expected_surahs {
                            match cache_db.get_surah_timings(&rewayat_id, surah_num)? {
                                Some(cached) if cached.timings.len() >= expected_len => {}
                                Some(cached) => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live timestamps_v5.db ({rewayat_id}, surah {surah_num}): expected >= {expected_len} ayahs, got {}",
                                        cached.timings.len()
                                    ));
                                }
                                None => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live timestamps_v5.db missing migrated cached surah ({rewayat_id}, surah {surah_num})"
                                    ));
                                }
                            }
                        }
                    }
                }
            }
        }

        // 2. Live `TafseerEngine` check
        let taf_editions = self.user_db.list_migrated_tafseer_editions()?;
        if !taf_editions.is_empty() {
            let mut expected_taf = Vec::with_capacity(taf_editions.len());
            for ed in taf_editions {
                let valid_count = self
                    .user_db
                    .list_migrated_tafaseer_verses_for_edition(&ed.identifier)?
                    .into_iter()
                    .filter(|r| VerseKey::new(r.surah_number, r.ayah_number).is_ok())
                    .count();
                if valid_count > 0 {
                    expected_taf.push((ed.identifier, valid_count));
                }
            }
            if !expected_taf.is_empty() {
                self.ensure_tafseer()?;
                let guard = read_lock(&self.tafseer, "tafseer")?;
                match guard.as_ref() {
                    None => {
                        report.passed = false;
                        report.mismatches.push(format!(
                            "live tafaseer.db is not open ({} migrated tafseer editions missing)",
                            expected_taf.len()
                        ));
                    }
                    Some(engine) => {
                        for (edition_id, expected_count) in expected_taf {
                            match engine.edition_verse_count(&edition_id)? {
                                Some(live_count) if (live_count as usize) >= expected_count => {}
                                Some(live_count) => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live tafaseer.db edition '{edition_id}': expected >= {expected_count} verses, got {live_count}"
                                    ));
                                }
                                None => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live tafaseer.db missing migrated edition '{edition_id}'"
                                    ));
                                }
                            }
                        }
                    }
                }
            }
        }

        // 3. Live `TranslationEngine` check
        let tr_editions = self.user_db.list_migrated_translation_editions()?;
        if !tr_editions.is_empty() {
            let mut expected_tr = Vec::with_capacity(tr_editions.len());
            for ed in tr_editions {
                let valid_count = self
                    .user_db
                    .list_migrated_translation_verses_for_edition(&ed.identifier)?
                    .into_iter()
                    .filter(|r| VerseKey::new(r.surah_number, r.ayah_number).is_ok())
                    .count();
                if valid_count > 0 {
                    expected_tr.push((ed.identifier, valid_count));
                }
            }
            if !expected_tr.is_empty() {
                self.ensure_translations()?;
                let guard = read_lock(&self.translations, "translations")?;
                match guard.as_ref() {
                    None => {
                        report.passed = false;
                        report.mismatches.push(format!(
                            "live translations.db is not open ({} migrated translation editions missing)",
                            expected_tr.len()
                        ));
                    }
                    Some(engine) => {
                        for (edition_id, expected_count) in expected_tr {
                            match engine.edition_verse_count(&edition_id)? {
                                Some(live_count) if (live_count as usize) >= expected_count => {}
                                Some(live_count) => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live translations.db edition '{edition_id}': expected >= {expected_count} verses, got {live_count}"
                                    ));
                                }
                                None => {
                                    report.passed = false;
                                    report.mismatches.push(format!(
                                        "live translations.db missing migrated edition '{edition_id}'"
                                    ));
                                }
                            }
                        }
                    }
                }
            }
        }

        Ok(())
    }

    fn get_or_build_rewayah_units(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> Result<Arc<RewayahVerseUnits>, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        if let Some(hit) =
            lock_state(&self.rewayah_units_cache, "rewayah_units_cache")?.get(&(rewayah, surah))
        {
            return Ok(hit);
        }

        self.ensure_mushaf()?;
        let built = {
            let guard = read_lock(&self.mushaf, "mushaf")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "mushaf".to_owned(),
            })?;
            engine.reader().rewayah_verse_units(rewayah, surah)?
        };

        let mut cache = lock_state(&self.rewayah_units_cache, "rewayah_units_cache")?;
        if let Some(existing) = cache.get(&(rewayah, surah)) {
            return Ok(existing);
        }
        Ok(cache.insert((rewayah, surah), built))
    }

    /// Resolves `rewayat_id`'s canonical rewayah using explicit input -> reciter catalog ->
    /// persisted `timing-set-rewayah` memory, persisting any memory updates to `UserDb` AFTER
    /// dropping `timing_numbering`. Never holds `audio` or `reciters` while locking `timing_numbering`.
    fn resolve_reciter_rewayah_for_id(
        &self,
        rewayat_id: &str,
        explicit_rewayah_name: Option<&str>,
    ) -> Result<Option<CanonicalRewayah>, BayaanError> {
        let (catalog_loaded, catalog_name) = if let Some(name) = explicit_rewayah_name
            && !name.trim().is_empty()
        {
            (true, Some(name.to_owned()))
        } else {
            let _ = self.ensure_reciters();
            let guard = read_lock(&self.reciters, "reciters")?;
            match guard.as_ref() {
                Some(catalog) => {
                    let found = catalog
                        .find_rewayat(rewayat_id)
                        .map(|(_, rw)| rw.raw_name.clone());
                    (true, found)
                }
                None => (self.hydrated.load(Ordering::Acquire), None),
            }
        };

        let (resolved, snapshot_json) = {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let before = svc.rewayah_memory().get(rewayat_id);
            let resolved =
                svc.resolve_reciter_rewayah(rewayat_id, catalog_name.as_deref(), catalog_loaded);
            let after = svc.rewayah_memory().get(rewayat_id);
            let json = if before != after {
                serde_json::to_string(&svc.rewayah_memory().to_string_map()).ok()
            } else {
                None
            };
            (resolved, json)
        };
        if let Some(json) = snapshot_json {
            let _ =
                self.user_db
                    .set_preference(REWAYAH_MEMORY_STORAGE_ID, &json, current_unix_ms());
        }
        Ok(resolved)
    }

    /// Lazily opens and caches a read-only [`LocalTimestampCacheDb`] handle for RN's
    /// `Documents/SQLite/timestamps_v5.db` (Rule 9: ZERO engine locks held during SQLite open).
    fn ensure_rn_timestamps_cache(&self) {
        if read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            .ok()
            .is_some_and(|g| g.is_some())
        {
            return;
        }
        let Some(rn_path) = read_lock(&self.rn_sqlite_dir, "rn_sqlite_dir")
            .ok()
            .and_then(|g| g.as_ref().map(|d| d.join(TIMESTAMPS_CACHE_DB_FILENAME)))
        else {
            return;
        };
        if !rn_path.is_file() {
            return;
        }
        let Ok(opened) = LocalTimestampCacheDb::open_read_only(&rn_path) else {
            return;
        };
        if let Ok(mut guard) = write_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && guard.is_none()
        {
            *guard = Some(opened);
            self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);
        }
    }

    /// Resolves a catalog `rewayat_id` (e.g. `"101"`, `"14"`) to its raw rewayat name via
    /// `ReciterCatalog` or persisted `timing-set-rewayah` memory. Drops all locks before returning.
    fn lookup_catalog_rewayat_name(&self, rewayat_id: &str) -> Option<String> {
        let _ = self.ensure_reciters();
        if let Ok(guard) = read_lock(&self.reciters, "reciters")
            && let Some(catalog) = guard.as_ref()
            && let Some((_, rw)) = catalog.find_rewayat(rewayat_id)
        {
            return Some(rw.raw_name.clone());
        }
        lock_state(&self.timing_numbering, "timing_numbering")
            .ok()
            .and_then(|svc| {
                svc.rewayah_memory()
                    .get(rewayat_id)
                    .map(|rw| rw.as_slug().to_owned())
            })
    }

    /// Resolves catalog rewayat names for any tracks carrying opaque/numeric `rewayah_id`s
    /// BEFORE locking `audio` (Rule 7).
    fn resolve_catalog_rewayat_names_for_tracks(
        &self,
        tracks: &[AudioTrack],
    ) -> Vec<(String, String)> {
        let mut needed: Vec<String> = Vec::new();
        for track in tracks {
            if let Some(ref id) = track.rewayah_id
                && !id.trim().is_empty()
                && CanonicalRewayah::resolve_from_name(id).is_none()
                && !needed.iter().any(|existing| existing == id)
            {
                needed.push(id.clone());
            }
        }
        if needed.is_empty() {
            return Vec::new();
        }
        let mut resolved = Vec::with_capacity(needed.len());
        for id in needed {
            if let Some(name) = self.lookup_catalog_rewayat_name(&id) {
                resolved.push((id, name));
            }
        }
        resolved
    }

    /// Composite epoch invalidated whenever `self.reciters` loads/merges OR `self.hydrated` flips.
    fn current_reciters_epoch(&self) -> u64 {
        (self.reciters_epoch.load(Ordering::Acquire) << 1)
            | u64::from(self.hydrated.load(Ordering::Acquire))
    }

    /// Snapshots the catalog surah allow-list for `rewayat_id` (when known and partial) BEFORE
    /// locking `audio` or `timing_numbering` (Rule 7).
    ///
    /// Priority matches `TimestampFetchService.ts:131-137`:
    /// 1. `timestamps_surah_list` when non-empty
    /// 2. `surah_list` when non-empty
    /// 3. `None` when absent from catalog or empty (defaults to all 114 surahs)
    fn snapshot_catalog_available_surahs(&self, rewayat_id: &str) -> Option<Vec<u16>> {
        let _ = self.ensure_reciters();
        let guard = read_lock(&self.reciters, "reciters").ok()?;
        let catalog = guard.as_ref()?;
        let (_, stream) = catalog.find_rewayat(rewayat_id)?;
        if !stream.timestamps_surah_list.is_empty() {
            let mut list = stream.timestamps_surah_list.clone();
            list.sort_unstable();
            list.dedup();
            return Some(list);
        }
        if !stream.surah_list.is_empty() {
            let mut list = stream.surah_list.clone();
            list.sort_unstable();
            list.dedup();
            return Some(list);
        }
        None
    }

    fn catalog_allows_surah(catalog_surahs: Option<&[u16]>, surah: u16) -> bool {
        match catalog_surahs {
            Some(list) if !list.is_empty() => list.binary_search(&surah).is_ok(),
            _ => true,
        }
    }

    /// Resolves `Arc<TimingNumbering>` for Main/Queue Repeat Studio from caller-supplied raw timings
    /// or local `timestamps_v5.db` / bundled `timestamps.db` BEFORE locking `audio` (Rule 7).
    fn resolve_numbering_for_repeat_studio(
        &self,
        surah: u16,
        rewayat_id: Option<&str>,
        reciter_rewayah_name: Option<&str>,
        raw_timings: &[FfiRawAyahTiming],
    ) -> Result<Option<Arc<TimingNumbering>>, BayaanError> {
        if !raw_timings.is_empty() {
            let raw: Vec<RawAyahTimestamp> = raw_timings
                .iter()
                .copied()
                .map(|t| {
                    let mut r: RawAyahTimestamp = t.into();
                    if r.surah_number == 0 {
                        r.surah_number = surah;
                    }
                    r
                })
                .collect();
            let reciter_rw = if let Some(rid) = rewayat_id.filter(|s| !s.trim().is_empty()) {
                self.resolve_reciter_rewayah_for_id(rid, reciter_rewayah_name)?
            } else {
                reciter_rewayah_name.and_then(CanonicalRewayah::resolve_from_name)
            };
            let catalog_surahs = rewayat_id
                .filter(|s| !s.trim().is_empty())
                .and_then(|rid| self.snapshot_catalog_available_surahs(rid));
            let now_ms = current_unix_ms().max(0) as u64;
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let numbering = if let Some(rid) = rewayat_id.filter(|s| !s.trim().is_empty()) {
                self.resolve_numbering_without_poisoning_cooldown(
                    &mut svc,
                    rid,
                    surah,
                    &raw,
                    reciter_rw,
                    catalog_surahs.as_deref(),
                    now_ms,
                )
            } else {
                let decision = decide_surah_numbering(
                    SurahNumberingInput {
                        reciter_rewayah: reciter_rw,
                        surah,
                        entries: &raw,
                        set_class: None,
                    },
                    svc.verse_map(),
                );
                TimingNumbering::create(
                    surah,
                    decision.mode,
                    reciter_rw,
                    decision.reason,
                    &raw,
                    svc.verse_map(),
                )
            };
            return Ok(Some(Arc::new(numbering)));
        }

        if let Some(rid) = rewayat_id.filter(|s| !s.trim().is_empty())
            && let Some((numbering, _)) =
                self.get_or_build_cached_local_numbering(rid, surah, reciter_rewayah_name)?
        {
            return Ok(Some(numbering));
        }
        Ok(None)
    }

    /// Resolves per-surah [`TimingNumbering`] using local sample surahs WITHOUT stamping
    /// the 5-minute retry cooldown when fewer than 3 sample surahs exist locally (`MAJOR-1`),
    /// consulting `catalog_surahs` for partial reciters (`MAJOR-4`).
    #[allow(clippy::too_many_arguments)]
    fn resolve_numbering_without_poisoning_cooldown(
        &self,
        svc: &mut TimingNumberingService,
        rewayat_id: &str,
        surah: u16,
        raw: &[RawAyahTimestamp],
        reciter_rw: Option<CanonicalRewayah>,
        catalog_surahs: Option<&[u16]>,
        now_ms: u64,
    ) -> TimingNumbering {
        if let Some(sync) = svc.resolve_sync(rewayat_id, surah, raw, reciter_rw, now_ms) {
            return sync;
        }
        let voted = reciter_rw.and_then(|rw| {
            svc.try_local_set_class_with_loader(
                rewayat_id,
                rw,
                |s| {
                    Self::catalog_allows_surah(catalog_surahs, s)
                        && self.has_local_surah_timings(rewayat_id, s)
                },
                |id, s| self.lookup_local_raw_timings(id, s),
                now_ms,
            )
        });
        let decision = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: reciter_rw,
                surah,
                entries: raw,
                set_class: voted,
            },
            svc.verse_map(),
        );
        TimingNumbering::create(
            surah,
            decision.mode,
            reciter_rw,
            decision.reason,
            raw,
            svc.verse_map(),
        )
    }

    /// Returns the cached [`Arc<TimingNumbering>`] for `(rewayat_id, surah)` from local SQLite
    /// with ZERO SQLite reads, ZERO `reciters` catalog lock/scans, and a SINGLE `timing_numbering`
    /// mutex acquisition on 20 Hz steady-state ticks (`BLOCKER-4`, `MINOR-5`).
    fn get_or_build_cached_local_numbering(
        &self,
        rewayat_id: &str,
        surah: u16,
        reciter_rewayah_name: Option<&str>,
    ) -> Result<Option<(Arc<TimingNumbering>, bool)>, BayaanError> {
        let now_ms = current_unix_ms().max(0) as u64;
        let data_version = self.timestamps_cache_epoch.load(Ordering::Acquire);
        let catalog_epoch = self.current_reciters_epoch();
        let explicit_name = reciter_rewayah_name.filter(|s| !s.trim().is_empty());

        // 20 Hz single-lock hot path: ZERO `reciters` / `timestamps` / `rn_timestamps_cache` locks!
        let cached_rw_for_cold: Option<Option<CanonicalRewayah>> = {
            let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
            let fast_rw = match explicit_name {
                Some(name) => {
                    let parsed = CanonicalRewayah::resolve_from_name(name);
                    if svc.rewayah_memory().get(rewayat_id) == parsed {
                        Some(parsed)
                    } else {
                        None
                    }
                }
                None => svc.get_cached_resolved_rewayah(rewayat_id, catalog_epoch),
            };
            if let Some(reciter_rw) = fast_rw {
                let set_class =
                    reciter_rw.and_then(|rw| svc.known_set_class(rewayat_id, rw, now_ms));
                let key = SurahNumberingCacheKey {
                    rewayat_id: rewayat_id.to_owned(),
                    surah,
                    reciter_rewayah: reciter_rw,
                    set_class,
                    data_version,
                };
                if let Some(hit) = svc.get_cached_numbering(&key) {
                    let needs_vote = hit.mode() == TimingNumberingMode::Disabled
                        && set_class.is_none()
                        && reciter_rw.is_some();
                    return Ok(Some((hit, needs_vote)));
                }
                Some(reciter_rw)
            } else {
                None
            }
        };

        // Cold path (first tick for this surah or after catalog/timestamps epoch bump):
        // Rule 7: all lazy DB opens and `reciters` snapshots run with ZERO `timing_numbering` lock held.
        let _ = self.ensure_timestamps();
        self.ensure_rn_timestamps_cache();
        let reciter_rw = match (explicit_name, cached_rw_for_cold) {
            (None, Some(rw)) => rw,
            _ => self.resolve_reciter_rewayah_for_id(rewayat_id, explicit_name)?,
        };
        let post_catalog_epoch = self.current_reciters_epoch();
        let post_data_version = self.timestamps_cache_epoch.load(Ordering::Acquire);
        let catalog_surahs = self.snapshot_catalog_available_surahs(rewayat_id);

        let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
        if explicit_name.is_none() {
            svc.cache_resolved_rewayah(rewayat_id, post_catalog_epoch, reciter_rw);
        }
        let set_class = reciter_rw.and_then(|rw| svc.known_set_class(rewayat_id, rw, now_ms));
        let key = SurahNumberingCacheKey {
            rewayat_id: rewayat_id.to_owned(),
            surah,
            reciter_rewayah: reciter_rw,
            set_class,
            data_version: post_data_version,
        };
        if let Some(hit) = svc.get_cached_numbering(&key) {
            let needs_vote = hit.mode() == TimingNumberingMode::Disabled
                && set_class.is_none()
                && reciter_rw.is_some();
            return Ok(Some((hit, needs_vote)));
        }

        let Some(raw) = self.lookup_local_raw_timings(rewayat_id, surah) else {
            return Ok(None);
        };
        let initial = decide_surah_numbering(
            SurahNumberingInput {
                reciter_rewayah: reciter_rw,
                surah,
                entries: &raw,
                set_class: None,
            },
            svc.verse_map(),
        );
        let numbering = self.resolve_numbering_without_poisoning_cooldown(
            &mut svc,
            rewayat_id,
            surah,
            &raw,
            reciter_rw,
            catalog_surahs.as_deref(),
            now_ms,
        );
        let effective_set_class =
            reciter_rw.and_then(|rw| svc.known_set_class(rewayat_id, rw, now_ms));
        let arc = Arc::new(numbering);
        svc.cache_numbering(
            SurahNumberingCacheKey {
                rewayat_id: rewayat_id.to_owned(),
                surah,
                reciter_rewayah: reciter_rw,
                set_class: effective_set_class,
                data_version: post_data_version,
            },
            Arc::clone(&arc),
        );
        Ok(Some((arc, initial.needs_set_class)))
    }

    /// Inspects a Mushaf transition for `FetchTimingVoteSamples`:
    /// - If >= 3 discriminating sample surahs are already cached locally (or a verdict is known),
    ///   completes the vote immediately without touching the network or poisoning the cooldown.
    /// - Otherwise filters `FetchTimingVoteSamples` to ONLY the missing sample surahs not yet
    ///   cached locally so Swift fetches only what is absent from CDN (`MAJOR-1`).
    fn finalize_mushaf_timing_vote_if_local(
        &self,
        mut transition: UnifiedAudioTransition,
    ) -> Result<UnifiedAudioTransition, BayaanError> {
        let vote_rewayat_id = transition.effects.iter().find_map(|e| match e {
            UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimingVoteSamples {
                rewayat_id,
                ..
            }) => Some(rewayat_id.clone()),
            _ => None,
        });
        let Some(rewayat_id) = vote_rewayat_id else {
            return Ok(transition);
        };

        let reciter_rw = {
            let from_mushaf = {
                let audio = lock_state(&self.audio, "audio")?;
                if audio.mushaf_player().rewayat_id() == rewayat_id {
                    audio.mushaf_player().reciter_rewayah()
                } else {
                    None
                }
            };
            match from_mushaf {
                Some(rw) => Some(rw),
                None => self.resolve_reciter_rewayah_for_id(&rewayat_id, None)?,
            }
        };

        let catalog_surahs = self.snapshot_catalog_available_surahs(&rewayat_id);
        let local_verdict = match reciter_rw {
            Some(CanonicalRewayah::Hafs) => Some(TimingSetClass::Hafs),
            Some(rw) => {
                let now_ms = current_unix_ms().max(0) as u64;
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                svc.try_local_set_class_with_loader(
                    &rewayat_id,
                    rw,
                    |s| {
                        Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
                            && self.has_local_surah_timings(&rewayat_id, s)
                    },
                    |id, s| self.lookup_local_raw_timings(id, s),
                    now_ms,
                )
            }
            None => Some(TimingSetClass::Unknown),
        };

        if let Some(verdict) = local_verdict {
            let mut completed = {
                let mut audio = lock_state(&self.audio, "audio")?;
                audio.mushaf_complete_timing_vote(&rewayat_id, verdict)
            };
            // Preserve any handover/pause/session effects from the triggering transition while
            // replacing `FetchTimingVoteSamples` with the activated surah's effects.
            let mut merged_effects: Vec<UnifiedAudioEffect> = transition
                .effects
                .into_iter()
                .filter(|e| {
                    !matches!(
                        e,
                        UnifiedAudioEffect::MushafPlayer(
                            MushafPlayerEffect::FetchTimingVoteSamples { .. }
                        )
                    )
                })
                .collect();
            merged_effects.extend(completed.effects);
            completed.effects = merged_effects;
            let mut merged_notices = transition.notices;
            merged_notices.extend(completed.notices);
            completed.notices = merged_notices;
            return Ok(completed);
        }

        // Cold cache (< 3 local discriminating surahs): strip already-cached sample surahs
        // so Swift fetches ONLY the missing discriminating surahs from CDN. If every sample
        // surah is already local yet the vote was genuinely inconclusive (e.g. tied/corrupt),
        // finalize immediately with `Unknown` rather than emitting an empty CDN fetch list.
        let mut any_missing_samples = false;
        for effect in &mut transition.effects {
            if let UnifiedAudioEffect::MushafPlayer(MushafPlayerEffect::FetchTimingVoteSamples {
                rewayat_id: rid,
                surahs,
                cdn_urls,
            }) = effect
            {
                let mut filtered_surahs = Vec::with_capacity(surahs.len());
                let mut filtered_urls = Vec::with_capacity(cdn_urls.len());
                for (s, url) in surahs.iter().copied().zip(cdn_urls.iter().cloned()) {
                    if !self.has_local_surah_timings(rid, s) {
                        filtered_surahs.push(s);
                        filtered_urls.push(url);
                    }
                }
                if !filtered_surahs.is_empty() {
                    any_missing_samples = true;
                }
                *surahs = filtered_surahs;
                *cdn_urls = filtered_urls;
            }
        }
        if !any_missing_samples {
            if let Some(rw) = reciter_rw
                && rw != CanonicalRewayah::Hafs
            {
                let now_ms = current_unix_ms().max(0) as u64;
                let mut svc = lock_state(&self.timing_numbering, "timing_numbering")?;
                let _ = svc.get_set_class_with_loader(
                    &rewayat_id,
                    rw,
                    |s| {
                        Self::catalog_allows_surah(catalog_surahs.as_deref(), s)
                            && self.has_local_surah_timings(&rewayat_id, s)
                    },
                    |id, s| self.lookup_local_raw_timings(id, s),
                    now_ms,
                );
            }
            let mut completed = {
                let mut audio = lock_state(&self.audio, "audio")?;
                audio.mushaf_complete_timing_vote(&rewayat_id, TimingSetClass::Unknown)
            };
            let mut merged_effects: Vec<UnifiedAudioEffect> = transition
                .effects
                .into_iter()
                .filter(|e| {
                    !matches!(
                        e,
                        UnifiedAudioEffect::MushafPlayer(
                            MushafPlayerEffect::FetchTimingVoteSamples { .. }
                        )
                    )
                })
                .collect();
            merged_effects.extend(completed.effects);
            completed.effects = merged_effects;
            let mut merged_notices = transition.notices;
            merged_notices.extend(completed.notices);
            completed.notices = merged_notices;
            return Ok(completed);
        }
        Ok(transition)
    }

    /// Returns `true` if `(rewayat_id, surah)` exists offline in native `timestamps_v5.db`,
    /// pooled RN `timestamps_v5.db` (enforcing `cached_surahs` atomic guard), or bundled `timestamps.db`.
    fn has_local_surah_timings(&self, rewayat_id: &str, surah: u16) -> bool {
        if let Ok(cache_guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = cache_guard.as_ref()
            && db.is_surah_cached(rewayat_id, surah).unwrap_or(false)
        {
            return true;
        }
        if let Ok(rn_guard) = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && let Some(db) = rn_guard.as_ref()
            && db.is_surah_cached(rewayat_id, surah).unwrap_or(false)
        {
            return true;
        }
        if let Ok(ts_guard) = read_lock(&self.timestamps, "timestamps")
            && let Some(db) = ts_guard.as_ref()
            && db.has_surah(rewayat_id, surah).unwrap_or(false)
        {
            return true;
        }
        false
    }

    /// Looks up raw offline ayah timings for `(rewayat_id, surah)` preserving `ayah == 0`
    /// pre-roll entries and non-Hafs rewayah counts (e.g. Bazzi `112:5`), strictly enforcing
    /// the atomic `cached_surahs` guard and preferring fresh (`data_version >= 2`) sources over
    /// stale offline fallback rows (`MAJOR-2`):
    /// 1. Native writable `timestamps_v5.db` (`LocalTimestampCacheDb`)
    /// 2. Pooled read-only RN `Documents/SQLite/timestamps_v5.db` (`LocalTimestampCacheDb`)
    /// 3. Bundled `TimestampsDb` (`timestamps.db`, O(log n) LRU-cached `raw_surah_timings`)
    fn lookup_local_raw_timings(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> Option<Vec<RawAyahTimestamp>> {
        let mut stale_fallback: Option<Vec<RawAyahTimestamp>> = None;

        if let Ok(cache_guard) = read_lock(&self.timestamps_cache, "timestamps_cache")
            && let Some(db) = cache_guard.as_ref()
            && let Ok(Some(cached)) = db.get_surah_timings(rewayat_id, surah)
            && !cached.timings.is_empty()
        {
            let converted: Vec<RawAyahTimestamp> = cached
                .timings
                .into_iter()
                .map(|t| RawAyahTimestamp {
                    surah_number: t.surah,
                    ayah_number: t.ayah,
                    timestamp_from_ms: t.timestamp_from_ms,
                    timestamp_to_ms: t.timestamp_to_ms,
                    duration_ms: t.duration_ms,
                })
                .collect();
            if cached.is_fresh {
                return Some(converted);
            }
            stale_fallback = Some(converted);
        }

        if let Ok(rn_guard) = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")
            && let Some(db) = rn_guard.as_ref()
            && let Ok(Some(cached)) = db.get_surah_timings(rewayat_id, surah)
            && !cached.timings.is_empty()
        {
            let converted: Vec<RawAyahTimestamp> = cached
                .timings
                .into_iter()
                .map(|t| RawAyahTimestamp {
                    surah_number: t.surah,
                    ayah_number: t.ayah,
                    timestamp_from_ms: t.timestamp_from_ms,
                    timestamp_to_ms: t.timestamp_to_ms,
                    duration_ms: t.duration_ms,
                })
                .collect();
            if cached.is_fresh {
                return Some(converted);
            }
            if stale_fallback.is_none() {
                stale_fallback = Some(converted);
            }
        }

        if let Ok(ts_guard) = read_lock(&self.timestamps, "timestamps")
            && let Some(db) = ts_guard.as_ref()
            && let Ok(rows) = db.raw_surah_timings(rewayat_id, surah)
            && !rows.is_empty()
        {
            return Some(
                rows.into_iter()
                    .map(|t| RawAyahTimestamp {
                        surah_number: t.surah,
                        ayah_number: t.ayah,
                        timestamp_from_ms: t.timestamp_from_ms,
                        timestamp_to_ms: t.timestamp_to_ms,
                        duration_ms: t.duration_ms,
                    })
                    .collect(),
            );
        }

        stale_fallback
    }

    /// Looks up local ayah timings for `(rewayat_id, surah)` across `timestamps_v5.db`
    /// and bundled `timestamps.db` BEFORE any CDN fallback.
    fn lookup_local_mushaf_timings(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> Option<Vec<MushafAyahTiming>> {
        self.lookup_local_raw_timings(rewayat_id, surah)
            .map(|rows| {
                rows.into_iter()
                    .map(|r| MushafAyahTiming {
                        ayah: r.ayah_number,
                        start_ms: r.timestamp_from_ms,
                        end_ms: r.timestamp_to_ms,
                    })
                    .collect()
            })
    }
    fn record_completed_surah_download(
        &self,
        spec: &DownloadSpec,
        final_path: &str,
        verified_bytes: u64,
        now_ms: i64,
    ) -> Result<(), BayaanError> {
        let (reciter_id, rewayat_id, surah_number) = parse_surah_download_identity(spec)
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: format!(
                    "completed SurahAudio task '{}' missing reciter_id/surah metadata",
                    spec.task_id
                ),
            })?;
        let local_path = if !spec.relative_path.trim().is_empty() {
            spec.relative_path.clone()
        } else {
            final_path.to_owned()
        };
        self.user_db.record_downloaded_surah(&DownloadedSurah {
            reciter_id,
            rewayat_id,
            surah_number,
            local_path,
            file_size_bytes: verified_bytes,
            downloaded_at_ms: now_ms,
        })
    }
}

fn parse_surah_download_identity(spec: &DownloadSpec) -> Option<(String, String, u16)> {
    if let Ok(val) = serde_json::from_str::<serde_json::Value>(&spec.metadata_json)
        && let Some(reciter_id) = val
            .get("reciter_id")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .filter(|s| !s.is_empty())
        && let Some(surah_u64) = val.get("surah").and_then(|v| v.as_u64())
        && let Ok(surah) = u16::try_from(surah_u64)
        && (1..=114).contains(&surah)
    {
        let rewayat_id = val
            .get("rewayat_id")
            .and_then(|v| v.as_str())
            .map(str::trim)
            .unwrap_or("")
            .to_owned();
        return Some((reciter_id.to_owned(), rewayat_id, surah));
    }

    // Fallback: parse canonical task_id `"surah:{reciter_id}:{surah:03}"` or
    // `"surah:{reciter_id}:{rewayat_id}:{surah:03}"`.
    let rest = spec.task_id.strip_prefix("surah:")?;
    let parts: Vec<&str> = rest.split(':').collect();
    match parts.as_slice() {
        [reciter_id, surah_str] => {
            let surah = surah_str.parse::<u16>().ok()?;
            if reciter_id.is_empty() || !(1..=114).contains(&surah) {
                return None;
            }
            Some(((*reciter_id).to_owned(), String::new(), surah))
        }
        [reciter_id, rewayat_id, surah_str] => {
            let surah = surah_str.parse::<u16>().ok()?;
            if reciter_id.is_empty() || !(1..=114).contains(&surah) {
                return None;
            }
            Some(((*reciter_id).to_owned(), (*rewayat_id).to_owned(), surah))
        }
        _ => None,
    }
}

pub(crate) fn read_verse_words_with_script_fallback(
    engine: &MushafEngine,
    rewayah: RewayahId,
    verse_key: VerseKey,
) -> Result<Vec<bayaan_models::MushafWord>, BayaanError> {
    let primary = default_script_for_rewayah(rewayah);
    match engine.verse_words(primary, rewayah, verse_key) {
        Ok(words) => Ok(words),
        Err(BayaanError::DatabaseNotOpen { .. }) => {
            for alt in [
                MushafScript::Madani1421,
                MushafScript::Madani1405,
                MushafScript::Madani1441,
            ] {
                if alt == primary {
                    continue;
                }
                if let Ok(words) = engine.verse_words(alt, rewayah, verse_key) {
                    return Ok(words);
                }
            }
            Err(BayaanError::DatabaseNotOpen {
                name: rewayah.words_db_filename().to_owned(),
            })
        }
        Err(other) => Err(other),
    }
}

#[cfg(test)]
mod tests {
    use std::sync::{Arc, Barrier};
    use std::thread;

    use bayaan_mushaf::MushafReader;
    use bayaan_mushaf::reader::REWAYAH_UNITS_CACHE_CAPACITY;
    use rusqlite::Connection;

    use super::*;

    #[test]
    fn default_app_settings_mushaf_script_is_madani_1405() {
        assert_eq!(
            FfiAppSettingsSnapshot::default().mushaf_script,
            MushafScript::Madani1405
        );
        let engine = BayaanEngine::in_memory().expect("in-memory engine");
        let snapshot = engine.get_app_settings().expect("default settings");
        assert_eq!(snapshot.mushaf_script, MushafScript::Madani1405);
    }

    #[test]
    fn concurrent_update_app_settings_disjoint_patches_never_clobber_and_callback_is_lock_free() {
        struct ReentrantObserver {
            engine: Arc<BayaanEngine>,
            calls: Arc<AtomicU32>,
            did_reentrant_write: Arc<AtomicBool>,
        }
        impl BayaanEngineObserver for ReentrantObserver {
            fn on_engine_event(&self, event: FfiEngineEvent) {
                if matches!(event, FfiEngineEvent::UserDataChanged { .. }) {
                    // Must not deadlock when observer reads or writes settings during callback!
                    let _ = self.engine.get_app_settings().expect("reentrant get");
                    if !self.did_reentrant_write.swap(true, Ordering::AcqRel) {
                        let _ = self
                            .engine
                            .update_app_settings(FfiAppSettingsPatch {
                                keep_screen_awake: Some(false),
                                ..FfiAppSettingsPatch::default()
                            })
                            .expect("reentrant write must not deadlock on app_settings_lock");
                    }
                    self.calls.fetch_add(1, Ordering::AcqRel);
                }
            }
        }

        // Run multiple barrier-synchronized rounds to stress the read-modify-write race.
        for round in 0..25u32 {
            let engine = BayaanEngine::in_memory().expect("in-memory engine");
            let calls = Arc::new(AtomicU32::new(0));
            let did_reentrant_write = Arc::new(AtomicBool::new(false));
            engine
                .set_observer(Box::new(ReentrantObserver {
                    engine: Arc::clone(&engine),
                    calls: Arc::clone(&calls),
                    did_reentrant_write: Arc::clone(&did_reentrant_write),
                }))
                .expect("set observer");

            let barrier = Arc::new(Barrier::new(4));
            let e1 = Arc::clone(&engine);
            let b1 = Arc::clone(&barrier);
            let t1 = thread::spawn(move || {
                b1.wait();
                e1.update_app_settings(FfiAppSettingsPatch {
                    language: Some(LanguageCode::Ar),
                    ..FfiAppSettingsPatch::default()
                })
                .expect("patch language");
            });

            let e2 = Arc::clone(&engine);
            let b2 = Arc::clone(&barrier);
            let t2 = thread::spawn(move || {
                b2.wait();
                e2.update_app_settings(FfiAppSettingsPatch {
                    tajweed_enabled: Some(true),
                    ..FfiAppSettingsPatch::default()
                })
                .expect("patch tajweed");
            });

            let e3 = Arc::clone(&engine);
            let b3 = Arc::clone(&barrier);
            let t3 = thread::spawn(move || {
                b3.wait();
                e3.update_app_settings(FfiAppSettingsPatch {
                    playback_speed: Some(1.5),
                    ..FfiAppSettingsPatch::default()
                })
                .expect("patch speed");
            });

            let e4 = Arc::clone(&engine);
            let b4 = Arc::clone(&barrier);
            let t4 = thread::spawn(move || {
                b4.wait();
                e4.update_app_settings(FfiAppSettingsPatch {
                    haptics_enabled: Some(false),
                    ..FfiAppSettingsPatch::default()
                })
                .expect("patch haptics");
            });

            t1.join().expect("join t1");
            t2.join().expect("join t2");
            t3.join().expect("join t3");
            t4.join().expect("join t4");

            let final_settings = engine.get_app_settings().expect("final settings");
            assert_eq!(
                final_settings.language,
                LanguageCode::Ar,
                "round {round}: language clobbered"
            );
            assert!(
                final_settings.tajweed_enabled,
                "round {round}: tajweed_enabled clobbered"
            );
            assert!(
                (final_settings.playback_speed - 1.5).abs() < 1e-4,
                "round {round}: playback_speed clobbered ({})",
                final_settings.playback_speed
            );
            assert!(
                !final_settings.haptics_enabled,
                "round {round}: haptics_enabled clobbered"
            );
            assert!(
                !final_settings.keep_screen_awake,
                "round {round}: reentrant observer write clobbered"
            );
            assert_eq!(calls.load(Ordering::Acquire), 5);
            engine.clear_observer().expect("clear observer");
        }
    }

    #[test]
    fn rewayah_units_cache_is_bounded_lru_uses_batched_reader_and_evicts_on_memory_pressure() {
        let layout_conn = Connection::open_in_memory().expect("layout conn");
        let words_conn = Connection::open_in_memory().expect("words conn");
        layout_conn
            .execute_batch(
                "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
                 INSERT INTO info VALUES ('Synthetic', 604, 15, 'digitalkhatt');
                 CREATE TABLE pages (
                   page_number INTEGER, line_number INTEGER, line_type TEXT,
                   is_centered INTEGER, first_word_id INTEGER, last_word_id INTEGER, surah_number INTEGER
                 );",
            )
            .expect("layout schema");
        words_conn
            .execute_batch(
                "CREATE TABLE words (
                   id INTEGER PRIMARY KEY, location TEXT, surah INTEGER,
                   ayah INTEGER, word INTEGER, text TEXT
                 );",
            )
            .expect("words schema");

        // Seed 40 surahs (> REWAYAH_UNITS_CACHE_CAPACITY = 32), with multiple ayahs each.
        let mut next_id = 1i64;
        let total_surahs = (REWAYAH_UNITS_CACHE_CAPACITY as u16) + 8;
        for surah in 1..=total_surahs {
            let ayahs = if surah == 2 { 5 } else { 2 };
            for ayah in 1..=ayahs {
                let marker = format!("\u{06DD}{}", bayaan_mushaf::to_arabic_indic_digits(ayah));
                for (w, text) in [(1, "بِسْمِ"), (2, marker.as_str())] {
                    words_conn
                        .execute(
                            "INSERT INTO words VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                            rusqlite::params![
                                next_id,
                                format!("{surah}:{ayah}:{w}"),
                                surah,
                                ayah,
                                w,
                                text
                            ],
                        )
                        .expect("insert word");
                    next_id += 1;
                }
            }
        }

        let reader = MushafReader::from_connections(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            layout_conn,
            words_conn,
            None,
        );
        let mushaf = MushafEngine::new(reader, MemoryTier::Standard4Gb);
        let engine = BayaanEngine::in_memory().expect("in-memory engine");
        *write_lock(&engine.mushaf, "mushaf").expect("write mushaf") = Some(mushaf);

        for surah in 1..=total_surahs {
            let units = engine
                .rewayah_verse_units_for_surah(RewayahId::Hafs, surah)
                .expect("load surah units");
            let expected_ayahs = if surah == 2 { 5 } else { 2 };
            assert_eq!(units.len(), expected_ayahs);

            let cache_len = engine
                .rewayah_units_cache
                .lock()
                .expect("lock units cache")
                .len();
            assert!(
                cache_len <= REWAYAH_UNITS_CACHE_CAPACITY,
                "rewayah_units_cache must stay bounded <= {REWAYAH_UNITS_CACHE_CAPACITY}, got {cache_len}"
            );
        }

        let cache_len_before = engine
            .rewayah_units_cache
            .lock()
            .expect("lock units cache")
            .len();
        assert_eq!(cache_len_before, REWAYAH_UNITS_CACHE_CAPACITY);

        let report = engine.on_memory_pressure().expect("memory pressure");
        assert_eq!(
            report.evicted_rewayah_units,
            REWAYAH_UNITS_CACHE_CAPACITY as u32
        );
        assert!(
            engine
                .rewayah_units_cache
                .lock()
                .expect("lock units cache")
                .is_empty()
        );
    }

    #[test]
    fn page_for_verse_uses_static_o1_table_without_locking_mushaf_for_madani_and_qcf() {
        let engine = BayaanEngine::in_memory().expect("in-memory engine");

        // Hold an exclusive write lock on `self.mushaf` while a worker thread resolves pages
        // across all 5 Madani/QCF scripts. If `page_for_verse` touched `self.mushaf` or SQLite,
        // the worker thread would block indefinitely!
        let _exclusive_mushaf_guard = engine.mushaf.write().expect("hold mushaf write lock");

        let eng = Arc::clone(&engine);
        let worker = thread::spawn(move || {
            let cases = [
                (VerseKey { surah: 1, ayah: 1 }, 1),
                (VerseKey { surah: 2, ayah: 1 }, 2),
                (
                    VerseKey {
                        surah: 2,
                        ayah: 255,
                    },
                    42,
                ),
                (VerseKey { surah: 18, ayah: 1 }, 293),
                (
                    VerseKey {
                        surah: 114,
                        ayah: 6,
                    },
                    604,
                ),
            ];
            for script in [
                MushafScript::Madani1405,
                MushafScript::Madani1421,
                MushafScript::Madani1441,
                MushafScript::QcfV1,
                MushafScript::QcfV2,
            ] {
                for (vk, expected_page) in cases {
                    assert_eq!(
                        eng.page_for_verse(script, vk)
                            .expect("static page_for_verse"),
                        expected_page,
                        "mismatch for {script:?} {vk:?}"
                    );
                }
                assert!(
                    eng.page_for_verse(script, VerseKey { surah: 0, ayah: 1 })
                        .is_err()
                );
            }
        });
        worker
            .join()
            .expect("page_for_verse must complete without waiting on self.mushaf lock");
    }
}
