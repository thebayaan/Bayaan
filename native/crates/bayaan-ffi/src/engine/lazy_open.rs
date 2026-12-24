//! Opens each database on first use, without holding an engine lock during disk or SQLite work.

use std::collections::HashSet;
use std::sync::atomic::Ordering;

use bayaan_content::{BUNDLED_TAFSEER_ID, TafseerEngine, TranslationEngine};
use bayaan_db::{
    IrabDb, LocalTimestampCacheDb, SearchDb, TIMESTAMPS_CACHE_DB_FILENAME, TimestampsDb, WbwDb,
    WordStudyDb,
};
use bayaan_models::BayaanError;
use bayaan_mushaf::QcfPagesIndex;

use crate::assets::{
    import_bundled_tafaseer, import_bundled_translations, load_adhkar_from_paths,
    load_reciters_from_paths, open_mushaf_from_paths,
};

use super::translations::partial_tafseer_meta_key;
use super::{BayaanEngine, current_unix_ms, lock_state, read_lock, write_lock};

impl BayaanEngine {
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

    pub(super) fn ensure_qcf_pages(&self) -> Result<(), BayaanError> {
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

    pub(super) fn ensure_irab(&self) -> Result<(), BayaanError> {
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

    pub(super) fn ensure_word_study(&self) -> Result<(), BayaanError> {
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

    pub(super) fn ensure_wbw(&self) -> Result<(), BayaanError> {
        if read_lock(&self.wbw, "wbw")?.is_some() {
            return Ok(());
        }
        let Some(paths) = self.snapshot_asset_paths()? else {
            return Ok(());
        };
        let Some(base) = paths.wbw_base_db else {
            return Ok(());
        };
        let db = WbwDb::open(&base, paths.search_text_db.as_deref())?;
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

    pub(super) fn snapshot_timestamp_rewayat_ids(&self) -> Result<HashSet<String>, BayaanError> {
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

    pub(super) fn ensure_timestamps(&self) -> Result<(), BayaanError> {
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

    pub(super) fn ensure_translations(&self) -> Result<(), BayaanError> {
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

    pub(super) fn ensure_tafseer(&self) -> Result<(), BayaanError> {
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
            // The bundled copy is imported only while the edition is absent, so an unfinished
            // download of the same edition has to make way for it.
            if paths.ibn_kathir_json.as_ref().is_some_and(|p| p.is_file())
                && self.is_tafseer_partial(BUNDLED_TAFSEER_ID)?
            {
                opened.delete_tafseer(BUNDLED_TAFSEER_ID)?;
            }
            let imported = import_bundled_tafaseer(&opened, &paths, current_unix_ms());
            if imported > 0 {
                self.user_db
                    .delete_user_meta(&partial_tafseer_meta_key(BUNDLED_TAFSEER_ID))?;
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

    pub(super) fn ensure_timestamps_cache_open(&self) -> Result<(), BayaanError> {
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
}
