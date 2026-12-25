//! Constructors, the phased cold launch, asset hydration and the event observer.

use std::collections::HashSet;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, AtomicI64, AtomicU32, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, OnceLock, RwLock};

use bayaan_audio::UnifiedAudioState;
use bayaan_content::{DownloadCoordinator, QcfFontManager, TafseerEngine, TranslationEngine};
use bayaan_db::{IrabDb, SearchDb, TimestampsDb, UserDb, WbwDb, WordStudyDb};
use bayaan_i18n::LocaleStore;
use bayaan_models::{BayaanError, LanguageCode};
use bayaan_mushaf::reader::BoundedRewayahUnitsCache;
use bayaan_mushaf::{BoundedQcfLayoutCache, MemoryTier, QcfPagesIndex};

use crate::assets::{
    ResolvedAssetPaths, import_bundled_tafaseer, import_bundled_translations,
    load_adhkar_from_paths, load_reciters_from_paths, open_mushaf_from_paths, saved_reciters_cache,
};
use crate::types::{
    BayaanEngineConfig, BayaanEngineObserver, FfiAssetLoadReport, FfiCancellationToken,
    FfiEngineEvent, FfiMemoryTier,
};

use super::{
    BayaanEngine, check_cancelled, content_dir_from_user_db, current_unix_ms,
    hydrate_timing_numbering_service, lock_state, open_default_timestamps_cache, read_lock,
    write_lock,
};

#[uniffi::export]
impl BayaanEngine {
    /// Initializes a [`BayaanEngine`] from `config`, eagerly opening every configured SQLite
    /// database, Mushaf asset directory, locale store, and WAL user store (or an in-memory
    /// `UserDb` when `config.user_db_path` is `None`).
    #[uniffi::constructor]
    pub fn new(config: BayaanEngineConfig) -> Result<Arc<Self>, BayaanError> {
        let memory_tier: MemoryTier = config.memory_tier.into();
        let mut discovered = ResolvedAssetPaths::from_config(&config);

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
            Some(path) => Some(WbwDb::open(path, discovered.search_text_db.as_deref())?),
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
        discovered.reciters_cache_json = saved_reciters_cache(
            content_db_dir.as_deref(),
            discovered.reciters_cache_json.take(),
        );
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
            bundled_reciters: OnceLock::new(),
            reciters_epoch: AtomicU64::new(1),
            translations: RwLock::new(Some(translations)),
            translations_init: Mutex::new(()),
            tafseer: RwLock::new(Some(tafseer)),
            tafseer_init: Mutex::new(()),
            editions_write: Mutex::new(()),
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
        let mut discovered = ResolvedAssetPaths::discover(&root);
        discovered.reciters_cache_json = saved_reciters_cache(
            content_db_dir.as_deref(),
            discovered.reciters_cache_json.take(),
        );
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
            bundled_reciters: OnceLock::new(),
            reciters_epoch: AtomicU64::new(1),
            translations: RwLock::new(None),
            translations_init: Mutex::new(()),
            tafseer: RwLock::new(None),
            tafseer_init: Mutex::new(()),
            editions_write: Mutex::new(()),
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
    ///
    /// A stage that fails is skipped: one damaged database must not keep the rest of the app
    /// waiting (`services/AppInitializer.ts`, non-critical services). The report's `*_loaded` flags
    /// show what is missing, and the next use of that database opens it again or returns the error.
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
                if let Ok(loaded) = LocaleStore::from_directory(&dir, initial) {
                    let mut guard = write_lock(&self.locales, "locales")?;
                    let current = guard.active_language();
                    loaded.set_active_language(current);
                    *guard = loaded;
                    self.locales_from_disk.store(true, Ordering::Release);
                }
            }
        }
        check_cancelled(&cancel)?;

        // Stage 2: Timestamps DB
        let _ = self.ensure_timestamps();
        check_cancelled(&cancel)?;

        // Stage 3: Reciters catalog (with timestamp badges)
        let _ = self.ensure_reciters();
        check_cancelled(&cancel)?;

        // Stage 4: Adhkar catalog
        let _ = self.ensure_adhkar();
        check_cancelled(&cancel)?;

        // Stage 5: Search DB
        let _ = self.ensure_search();
        check_cancelled(&cancel)?;

        // Stage 6: Mushaf + HarfBuzz fonts + QPC Tajweed
        let _ = self.ensure_mushaf();
        check_cancelled(&cancel)?;

        // Stage 7: QCF 1440 pages JSON
        let _ = self.ensure_qcf_pages();
        check_cancelled(&cancel)?;

        // Stage 8: Word Study, I'rab & WBW
        let _ = self.ensure_irab();
        let _ = self.ensure_word_study();
        let _ = self.ensure_wbw();
        check_cancelled(&cancel)?;

        // Stage 9: Translations & Tafaseer
        let _ = self.ensure_translations();
        let _ = self.ensure_tafseer();
        check_cancelled(&cancel)?;

        self.hydrated.store(true, Ordering::Release);
        self.emit_event(FfiEngineEvent::AssetsHydrated {
            report: self.build_asset_report()?,
        });

        // Stage 10: the bundled editions, which nothing above needs.
        self.import_bundled_editions(cancel)?;
        self.build_asset_report()
    }

    /// Copies the bundled translations and the bundled tafseer into the user's databases, unless
    /// these exact files are there already, and returns how many editions it copied. Emits
    /// [`FfiEngineEvent::AssetsHydrated`] once more after copying any.
    ///
    /// The first time this takes longer than everything else together, so call it last. Until then
    /// these editions are not installed; reading does not wait for them. Each edition is copied as a
    /// whole or not at all, and one that is missing after an interruption is copied by the next call.
    #[uniffi::method(default(cancel = None))]
    pub fn import_bundled_editions(
        &self,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<u32, BayaanError> {
        let Some(paths) = self.snapshot_asset_paths()? else {
            return Ok(0);
        };
        self.ensure_translations()?;
        self.ensure_tafseer()?;
        let now_ms = current_unix_ms();
        let (translations, tafaseer) = {
            let _writing = lock_state(&self.editions_write, "editions_write")?;
            check_cancelled(&cancel)?;
            let translations = match &self.content_db_dir {
                Some(dir) => {
                    let own = TranslationEngine::open(dir.join("translations.db"))?;
                    import_bundled_translations(&own, &paths, now_ms)
                }
                None => read_lock(&self.translations, "translations")?
                    .as_ref()
                    .map_or(0, |engine| {
                        import_bundled_translations(engine, &paths, now_ms)
                    }),
            };
            check_cancelled(&cancel)?;
            let tafaseer = match &self.content_db_dir {
                Some(dir) => {
                    let own = TafseerEngine::open(dir.join("tafaseer.db"))?;
                    import_bundled_tafaseer(&own, &paths, now_ms)
                }
                None => read_lock(&self.tafseer, "tafseer")?
                    .as_ref()
                    .map_or(0, |engine| import_bundled_tafaseer(engine, &paths, now_ms)),
            };
            (translations, tafaseer)
        };
        self.bundled_translations_imported
            .fetch_add(translations, Ordering::AcqRel);
        self.bundled_tafaseer_imported
            .fetch_add(tafaseer, Ordering::AcqRel);
        let imported = translations + tafaseer;
        if imported > 0 {
            self.emit_event(FfiEngineEvent::AssetsHydrated {
                report: self.build_asset_report()?,
            });
        }
        Ok(imported)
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
    /// Adhkar and Reciters from `assets_dir` without restarting the app. Follow it with
    /// [`Self::import_bundled_editions`]. Supports both `bayaan_data/` and `assets-linked/` layouts.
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

        let mut paths = ResolvedAssetPaths::discover(&root);
        *write_lock(&self.assets_root, "assets_root")? = Some(root);
        {
            // The saved reciter list belongs to the user, not to the asset root.
            let mut current = write_lock(&self.asset_paths, "asset_paths")?;
            if let Some(open) = current.as_ref() {
                paths.reciters_cache_json = open.reciters_cache_json.clone();
            }
            *current = Some(paths.clone());
        }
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
            Some(p) => Some(WbwDb::open(p, paths.search_text_db.as_deref())?),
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

        // These two are the user's own files. A damaged one says nothing about the new assets.
        let _ = self.ensure_translations();
        let _ = self.ensure_tafseer();

        self.hydrated.store(true, Ordering::Release);

        let mut report = self.build_asset_report()?;
        report.locales_loaded = locales_loaded;
        self.emit_event(FfiEngineEvent::AssetsHydrated {
            report: report.clone(),
        });
        Ok(report)
    }
}
