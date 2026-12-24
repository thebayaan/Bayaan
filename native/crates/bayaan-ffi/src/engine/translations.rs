//! Translations, tafseer and recommended content.

use std::collections::{BTreeSet, HashSet};
use std::sync::Arc;

use bayaan_content::{
    TafseerEngine, TafseerVerseInput, default_active_tafseer, default_active_translations,
    pending_recommended_downloads, recommended_content_for_language,
};
use bayaan_models::{BayaanError, LanguageCode, TOTAL_SURAHS, VerseKey};

use crate::content_types::{
    FfiEditionInstallState, FfiRecommendedContent, FfiTafseerCatalogEntry,
    FfiTranslationCatalogEntry, FfiTranslationSearchHit, FfiVerseTafseer, FfiVerseTranslation,
};
use crate::engine_helpers::{
    parse_tafseer_chapter_or_compact, parse_tafseer_chapter_pages_or_compact, resolve_tafseer_meta,
};
use crate::types::{FfiCancellationToken, FfiUserDataDomain};

use super::{BayaanEngine, check_cancelled, current_unix_ms, lock_state, read_lock};

/// `user_meta` key listing the surahs imported so far (comma separated) for a tafseer whose
/// download has not finished. Removed once all 114 are in, and only changed under `tafseer_init`.
/// Means nothing for an edition without saved surahs: its next import starts a new list.
pub(super) fn partial_tafseer_meta_key(edition_id: &str) -> String {
    format!("tafseer_partial_import:{edition_id}")
}

#[uniffi::export]
impl BayaanEngine {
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
        // Marked first: if the app stops in between, the edition is still there to delete again.
        self.mark_migrated_translation_deleted(&edition_id)?;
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
        let mut entries: Vec<FfiTafseerCatalogEntry> = {
            let guard = read_lock(&self.tafseer, "tafseer")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "tafaseer.db".to_owned(),
            })?;
            engine.catalog(lang)?.into_iter().map(Into::into).collect()
        };
        for entry in &mut entries {
            if entry.install_state != FfiEditionInstallState::Available
                && self.is_tafseer_partial(&entry.identifier)?
            {
                entry.install_state = FfiEditionInstallState::Available;
                entry.verse_count = 0;
                entry.downloaded_at_ms = None;
            }
        }
        Ok(entries)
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
    /// previously imported surahs. The edition counts as installed once all 114 surahs are in.
    pub fn import_tafseer_chapter_json(
        &self,
        edition_id: String,
        surah: u16,
        json: String,
    ) -> Result<u32, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let chapter_verses = parse_tafseer_chapter_or_compact(&json)?;
        self.save_downloaded_tafseer_chapter(&edition_id, surah, &chapter_verses)
    }

    /// Parses ALL paginated Quran.com v4 JSON responses (`page=1..N`) for a single surah,
    /// links grouped empty/null verses across page boundaries, and persists the full chapter
    /// atomically in one `save_tafseer_chapter` transaction so earlier pages are never
    /// overwritten (`M8-B1`). The edition counts as installed once all 114 surahs are in.
    pub fn import_tafseer_chapter_pages_json(
        &self,
        edition_id: String,
        surah: u16,
        pages_json: Vec<String>,
    ) -> Result<u32, BayaanError> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let chapter_verses = parse_tafseer_chapter_pages_or_compact(&pages_json)?;
        self.save_downloaded_tafseer_chapter(&edition_id, surah, &chapter_verses)
    }

    /// Extracts `pagination.next_page` from a Quran.com v4 chapter tafseer JSON response
    /// (`None` on the final page or when `next_page` is absent/`null`) (`M8-B1`).
    pub fn tafseer_chapter_next_page(&self, page_json: String) -> Result<Option<u32>, BayaanError> {
        TafseerEngine::extract_quran_com_next_page(&page_json)
    }

    /// Removes a downloaded tafseer edition from `tafaseer.db` (and FTS index).
    pub fn delete_downloaded_tafseer(&self, edition_id: String) -> Result<bool, BayaanError> {
        self.ensure_tafseer()?;
        // Marked first: if the app stops in between, the edition is still there to delete again.
        self.mark_migrated_tafseer_deleted(&edition_id)?;
        let deleted = {
            // Not in the middle of a chapter import, which counts on the surahs saved before it.
            let _import_guard = lock_state(&self.tafseer_init, "tafseer_init")?;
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
        let saved_tf = read_lock(&self.tafseer, "tafseer")?
            .as_ref()
            .ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "tafaseer.db".to_owned(),
            })?
            .installed_edition_ids()?;
        let mut installed_tf = HashSet::with_capacity(saved_tf.len());
        for edition_id in saved_tf {
            if !self.is_tafseer_partial(&edition_id)? {
                installed_tf.insert(edition_id);
            }
        }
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
}

impl BayaanEngine {
    /// Returns `true` if `edition_id`, which has saved surahs, is still missing some of them
    /// because its download never finished.
    pub(super) fn is_tafseer_partial(&self, edition_id: &str) -> Result<bool, BayaanError> {
        Ok(self
            .user_db
            .get_user_meta(&partial_tafseer_meta_key(edition_id))?
            .is_some())
    }

    /// Saves one downloaded surah of `edition_id` and keeps track of which ones are in.
    ///
    /// React Native saves a tafseer only after fetching all 114 surahs. Here every surah is saved
    /// as it arrives, and the first one already creates the edition's metadata row, so an edition
    /// with surahs still missing is recorded as partial until the last one is in.
    fn save_downloaded_tafseer_chapter(
        &self,
        edition_id: &str,
        surah: u16,
        verses: &[TafseerVerseInput],
    ) -> Result<u32, BayaanError> {
        let meta = resolve_tafseer_meta(edition_id);
        let partial_key = partial_tafseer_meta_key(edition_id);

        self.ensure_tafseer()?;
        // Android imports the surahs of one edition from several workers at once.
        let _import_guard = lock_state(&self.tafseer_init, "tafseer_init")?;
        let is_saved = {
            let guard = read_lock(&self.tafseer, "tafseer")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "tafaseer.db".to_owned(),
            })?;
            engine.is_installed(edition_id)?
        };
        // The surahs imported before this one, or `None` if the edition is complete and this only
        // refreshes one of its surahs.
        let imported: Option<BTreeSet<u16>> = if is_saved {
            self.user_db
                .get_user_meta(&partial_key)?
                .map(|surahs| surahs.split(',').filter_map(|s| s.parse().ok()).collect())
        } else {
            // Before the save below creates the metadata row that makes an edition look installed.
            self.user_db.set_user_meta(&partial_key, "")?;
            Some(BTreeSet::new())
        };

        let written = {
            let guard = read_lock(&self.tafseer, "tafseer")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "tafaseer.db".to_owned(),
            })?;
            engine.save_tafseer_chapter(&meta, surah, verses, current_unix_ms())?
        };

        if let Some(mut imported) = imported {
            imported.insert(surah);
            if imported.len() == usize::from(TOTAL_SURAHS) {
                self.user_db.delete_user_meta(&partial_key)?;
            } else {
                let surahs: Vec<String> = imported.iter().map(u16::to_string).collect();
                self.user_db
                    .set_user_meta(&partial_key, &surahs.join(","))?;
            }
        }
        Ok(written.min(u32::MAX as usize) as u32)
    }
}
