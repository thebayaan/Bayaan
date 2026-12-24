//! Deprecated read access to live React Native databases, kept for the migration tests.

use std::path::PathBuf;
use std::sync::atomic::Ordering;

use bayaan_db::{
    LocalTimestampCacheDb, RnAnnotationsDb, TIMESTAMPS_CACHE_DB_FILENAME,
    get_rn_downloaded_tafseer, get_rn_downloaded_translation, list_rn_downloaded_editions,
};
use bayaan_models::BayaanError;

use crate::mushaf_native_ffi::{
    FfiRnBookmark, FfiRnEditionMeta, FfiRnHighlightEntry, FfiRnNote, FfiRnTafseerText,
    FfiRnTranslationText,
};

use super::{BayaanEngine, read_lock, write_lock};

#[uniffi::export]
impl BayaanEngine {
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
}
