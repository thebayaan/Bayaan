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
//!    DBs (`translations`, `tafseer`) serialize their first open through dedicated single-flight
//!    init mutexes (`translations_init -> translations`, `tafseer_init -> tafseer`).
//! 10. `editions_write` is taken BEFORE any of the locks in 9 by whatever writes an edition. The
//!     bundled editions are imported over connections of their own, so readers never wait for it.

#![allow(deprecated)]

mod adhkar;
mod adhkar_sessions;
mod annotations;
mod audio;
mod browse;
mod car;
mod default_reciter;
mod download_lists;
mod downloads;
mod events;
mod home;
mod home_feed;
mod launch;
mod lazy_open;
mod library;
mod library_lookup;
mod localization;
mod migration;
mod mushaf_layout;
mod mushaf_playback;
mod mushaf_rewayat;
mod planner_inputs;
mod qcf;
mod queue;
mod quran;
mod recent_reads;
mod recitation_log;
mod reciters;
mod reminders;
mod rn_legacy;
mod saved_verses;
mod search;
mod settings_import;
mod settings_pages;
mod settings_store;
mod share_studio;
mod shell;
mod snapshots;
mod study;
mod surah_lists;
mod tafseer_json;
#[cfg(test)]
mod tests;
mod timestamps;
mod timing_lookup;
mod timings;
mod translations;
mod transliteration;
mod universal_search;
mod uploads;
mod user_data;
mod widgets;

pub use saved_verses::FfiSavedVerse;

use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU32, AtomicU64};
use std::sync::{Arc, Mutex, MutexGuard, OnceLock, RwLock, RwLockReadGuard, RwLockWriteGuard};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_audio::{
    CanonicalRewayah, REWAYAH_MEMORY_STORAGE_ID, TimingNumbering, TimingNumberingService,
    UnifiedAudioEffect, UnifiedAudioState, UnifiedAudioTransition, format_playback_verse_label,
    parse_unbounded_verse_key, surah_has_basmala_intro,
};
use bayaan_content::{
    AdhkarEngine, DownloadCoordinator, QcfFontManager, ReciterCatalog, TafseerEngine,
    TranslationEngine,
};
use bayaan_db::{
    IrabDb, LocalTimestampCacheDb, SearchDb, TIMESTAMPS_CACHE_DB_FILENAME, TimestampsDb, UserDb,
    WbwDb, WordStudyDb,
};
use bayaan_i18n::LocaleStore;
use bayaan_models::BayaanError;
use bayaan_mushaf::reader::BoundedRewayahUnitsCache;
use bayaan_mushaf::{BoundedQcfLayoutCache, MemoryTier, MushafEngine, QcfPagesIndex};

use crate::assets::ResolvedAssetPaths;
use crate::audio_types::{FfiMappedAyahTiming, FfiSurahTimingMapping};
use crate::types::{
    BayaanEngineObserver, FfiAudioEffect, FfiAudioTransition, FfiCancellationToken,
};

/// Canonical reference viewport used by normalized hit-testing (`0.0..=1.0`).
pub(super) const NORMALIZED_VIEWPORT_WIDTH: f32 = 1000.0;
pub(super) const NORMALIZED_VIEWPORT_HEIGHT: f32 = 1500.0;
pub(super) const DEFAULT_ADHKAR_SEARCH_LIMIT: u32 = 50;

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
    /// The list the app was shipped with, read once a reciter is missing from [`Self::reciters`].
    bundled_reciters: OnceLock<ReciterCatalog>,
    reciters_epoch: AtomicU64,
    translations: RwLock<Option<TranslationEngine>>,
    translations_init: Mutex<()>,
    tafseer: RwLock<Option<TafseerEngine>>,
    tafseer_init: Mutex<()>,
    editions_write: Mutex<()>,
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
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync + 'static>() {}
    assert_send_sync::<BayaanEngine>();
};

pub(super) fn current_unix_ms() -> i64 {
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

pub(super) fn legacy_transition_from_unified(
    unified: &UnifiedAudioTransition,
) -> FfiAudioTransition {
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

pub(super) const LIVE_CONTENT_SYNC_SIG_META_KEY: &str = "migration_v2_live_content_sync_sig";

pub(super) fn content_dir_from_user_db(user_db_path: Option<&str>) -> Option<PathBuf> {
    user_db_path
        .and_then(|p| Path::new(p).parent())
        .filter(|p| !p.as_os_str().is_empty())
        .map(Path::to_path_buf)
}

pub(super) fn open_default_timestamps_cache(
    content_db_dir: Option<&Path>,
) -> Option<LocalTimestampCacheDb> {
    let dir = content_db_dir?;
    LocalTimestampCacheDb::open_read_write(dir.join(TIMESTAMPS_CACHE_DB_FILENAME)).ok()
}

pub(super) fn hydrate_timing_numbering_service(user_db: &UserDb) -> TimingNumberingService {
    let mut service = TimingNumberingService::new();
    if let Ok(Some(json)) = user_db.get_preference(REWAYAH_MEMORY_STORAGE_ID)
        && let Ok(map) = serde_json::from_str::<BTreeMap<String, String>>(&json)
    {
        *service.rewayah_memory_mut() = bayaan_audio::RewayahMemory::from_string_map(&map);
    }
    service
}

pub(super) fn build_ffi_surah_timing_mapping(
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

pub(crate) use home_feed::*;
pub(crate) use planner_inputs::*;
pub(crate) use settings_import::*;
pub(crate) use settings_store::*;
pub(crate) use study::read_verse_words_with_script_fallback;
pub(crate) use tafseer_json::*;
