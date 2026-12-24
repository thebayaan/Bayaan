//! Real Multi-Translation storage, catalog, parallel query, and FTS5 search engine.
//!
//! Schema-compatible with Bayaan's `TranslationDbService.ts` (`translations.db`) while
//! adding FTS5 full-text search, structured footnote preservation (Saheeh International),
//! Clear Quran global-index ingestion, AlQuran.cloud API ingestion, multi-edition
//! parallel queries, and PR #589 smart language catalog ranking.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult, LanguageCode, TextDirection, VerseKey};
use rusqlite::{Connection, ErrorCode, OpenFlags, OptionalExtension};
use serde::{Deserialize, Serialize};

use crate::catalog_data::{AVAILABLE_TRANSLATIONS, BUNDLED_TRANSLATIONS};
use crate::downloads::sha256_hex_file;
use crate::recommended::{is_bundled_translation, is_recommended_translation};

/// Default AlQuran.cloud REST API base URL (`AlQuranCloudTranslationProvider.ts`).
pub const ALQURAN_CLOUD_API_BASE: &str = "https://api.alquran.cloud/v1";

/// Number of offline bundled English translations (`saheeh`, `clear-quran`).
pub const BUNDLED_TRANSLATIONS_COUNT: usize = 2;

/// Number of static downloadable translation editions (`data/availableTranslations.ts`).
pub const STATIC_REMOTE_TRANSLATIONS_COUNT: usize = 117;

/// Number of distinct ISO-639 language codes across [`AVAILABLE_TRANSLATIONS`].
pub const STATIC_REMOTE_TRANSLATION_LANGUAGES_COUNT: usize = 48;

/// Fallback translation identifier selected if the user deletes the currently active translation
/// (`components/screens/TranslationsContent.tsx:334-336`).
pub const DELETE_ACTIVE_TRANSLATION_FALLBACK_ID: &str = "saheeh";

const SAHEEH_ID: &str = "saheeh";
const CLEAR_QURAN_ID: &str = "clear-quran";

/// Exact RTL language codes recognized by `AlQuranCloudTranslationProvider.ts`.
pub const RTL_TRANSLATION_LANGUAGES: [&str; 9] =
    ["ar", "fa", "ur", "he", "ps", "sd", "ku", "ug", "dv"];

/// Install state of a translation or tafseer edition in the catalog manifest.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum EditionInstallState {
    /// Bundled offline edition (e.g. `saheeh`, `clear-quran`, Ibn Kathir `169`).
    Bundled,
    /// Downloaded and persisted in local SQLite.
    Installed,
    /// Available for on-demand download from remote provider.
    Available,
}

/// Metadata for a translation edition stored in SQLite or fetched from API.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationEditionMeta {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub language: String,
    pub direction: TextDirection,
}

/// One entry in the unified Translation catalog manifest.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationCatalogEntry {
    pub identifier: String,
    pub language: String,
    pub name: String,
    pub english_name: String,
    pub direction: TextDirection,
    pub install_state: EditionInstallState,
    pub is_recommended: bool,
    pub verse_count: u32,
    pub downloaded_at_ms: Option<i64>,
}

/// Input row for saving a batch of translated verses.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationVerseInput {
    pub verse_key: VerseKey,
    pub text: String,
    pub footnotes: BTreeMap<String, String>,
}

/// One translated verse result returned for an active translation edition.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct VerseTranslation {
    pub edition_id: String,
    /// Catalogue English name (RN `getTranslationName`), or the native name when it has none.
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub verse_key: VerseKey,
    /// Clean display text with `<sup foot_note=...>` and HTML tags stripped.
    pub text: String,
    /// Original raw text (retaining `<sup foot_note="...">` markers when present). The Clear
    /// Quran has no footnote texts to open, so its markers are removed as in RN.
    pub raw_text: String,
    /// Footnote map (`footnote_id -> footnote_text`, populated for Saheeh International).
    pub footnotes: BTreeMap<String, String>,
}

/// Parallel multi-translation projection for one verse inside a surah batch query.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SurahVerseTranslations {
    pub verse_key: VerseKey,
    pub translations: Vec<VerseTranslation>,
}

/// Full-text search hit across installed translations.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TranslationSearchHit {
    pub edition_id: String,
    /// Same caption as [`VerseTranslation::edition_name`].
    pub edition_name: String,
    pub language: String,
    pub direction: TextDirection,
    pub verse_key: VerseKey,
    pub text: String,
    pub snippet: String,
}

/// Thread-safe WAL-mode SQLite + FTS5 multi-translation engine.
pub struct TranslationEngine {
    conn: Mutex<Connection>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<TranslationEngine>();
};

impl TranslationEngine {
    /// Opens (or creates) `translations.db` at `path` in WAL mode.
    ///
    /// A file that is not a database, or is corrupt, is moved to `<path>.corrupt` and replaced by
    /// an empty one, so that the bundled editions can be imported again.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        if let Some(parent) = path_ref.parent()
            && !parent.as_os_str().is_empty()
        {
            std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
                message: format!("failed to create directory '{}': {e}", parent.display()),
            })?;
        }
        let conn = match open_initialized(path_ref) {
            Err(e) if is_corruption(&e) => {
                set_corrupt_db_aside(path_ref)?;
                open_initialized(path_ref)
            }
            opened => opened,
        }
        .map_err(map_db)?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    /// Opens an in-memory [`TranslationEngine`] (ideal for unit tests).
    pub fn open_in_memory() -> BayaanResult<Self> {
        let conn = Connection::open_in_memory().map_err(map_db)?;
        Self::from_connection(conn)
    }

    /// Initializes schema & FTS5 index on an existing SQLite connection.
    pub fn from_connection(conn: Connection) -> BayaanResult<Self> {
        init_schema(&conn).map_err(map_db)?;
        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    // ── Ingestion / Persistence ─────────────────────────────────────────────

    /// Atomically saves a full translation edition and updates its FTS5 search index.
    pub fn save_translation_verses(
        &self,
        meta: &TranslationEditionMeta,
        verses: &[TranslationVerseInput],
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        if meta.identifier.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "translation identifier must be non-empty".to_owned(),
            });
        }

        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;

        tx.execute(
            "DELETE FROM translations WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM translations_fts WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM translation_metadata WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        // Whatever is saved here is no longer known to come from the recorded bundled file.
        tx.execute(
            "DELETE FROM bundled_sources WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;

        let mut inserted = 0usize;
        {
            let mut insert_row = tx
                .prepare(
                    "INSERT INTO translations (
                        identifier, verse_key, surah_number, ayah_number,
                        text, plain_text, footnotes_json
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                )
                .map_err(map_db)?;
            let mut insert_fts = tx
                .prepare(
                    "INSERT INTO translations_fts (
                        identifier, verse_key, surah_number, ayah_number, plain_text
                     ) VALUES (?1, ?2, ?3, ?4, ?5)",
                )
                .map_err(map_db)?;

            for v in verses {
                v.verse_key.validate()?;
                let vk_str = v.verse_key.as_key_string();
                let plain = strip_translation_markup(&v.text);
                let footnotes_json = if v.footnotes.is_empty() {
                    None
                } else {
                    Some(serde_json::to_string(&v.footnotes).map_err(|e| {
                        BayaanError::SerializationError {
                            message: format!("failed to serialize footnotes: {e}"),
                        }
                    })?)
                };

                insert_row
                    .execute((
                        &meta.identifier,
                        &vk_str,
                        i64::from(v.verse_key.surah),
                        i64::from(v.verse_key.ayah),
                        &v.text,
                        &plain,
                        footnotes_json.as_deref(),
                    ))
                    .map_err(map_db)?;

                insert_fts
                    .execute((
                        &meta.identifier,
                        &vk_str,
                        i64::from(v.verse_key.surah),
                        i64::from(v.verse_key.ayah),
                        &plain,
                    ))
                    .map_err(map_db)?;

                inserted += 1;
            }
        }

        let dir_str = match meta.direction {
            TextDirection::Ltr => "ltr",
            TextDirection::Rtl => "rtl",
        };
        tx.execute(
            "INSERT INTO translation_metadata (
                identifier, name, english_name, language, direction, downloaded_at, verse_count
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            (
                &meta.identifier,
                &meta.name,
                &meta.english_name,
                &meta.language,
                dir_str,
                downloaded_at_ms,
                inserted as i64,
            ),
        )
        .map_err(map_db)?;

        tx.commit().map_err(map_db)?;
        Ok(inserted)
    }

    /// Imports Bayaan's bundled `SaheehInternational.translation-with-footnote-tags.json`.
    pub fn import_saheeh_json_str(&self, json: &str, downloaded_at_ms: i64) -> BayaanResult<usize> {
        let raw: HashMap<String, RawSaheehEntry> =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse Saheeh International JSON: {e}"),
            })?;

        let mut verses = Vec::with_capacity(raw.len());
        for (vk_str, entry) in raw {
            let Ok(vk) = VerseKey::parse(&vk_str) else {
                continue;
            };
            verses.push(TranslationVerseInput {
                verse_key: vk,
                text: entry.t,
                footnotes: entry.f.unwrap_or_default(),
            });
        }
        verses.sort_by_key(|v| (v.verse_key.surah, v.verse_key.ayah));

        let meta = TranslationEditionMeta {
            identifier: SAHEEH_ID.to_owned(),
            name: "Saheeh International".to_owned(),
            english_name: "Saheeh International".to_owned(),
            language: "en".to_owned(),
            direction: TextDirection::Ltr,
        };
        self.save_translation_verses(&meta, &verses, downloaded_at_ms)
    }

    /// Imports Saheeh International from a JSON file path.
    pub fn import_saheeh_json_file(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}': {e}", path.as_ref().display()),
        })?;
        self.import_saheeh_json_str(&content, downloaded_at_ms)
    }

    /// Imports Bayaan's bundled `clear-quran-translation.json` (0-indexed by global verse ID).
    pub fn import_clear_quran_json_str(
        &self,
        json: &str,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let raw: RawClearQuran =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse Clear Quran JSON: {e}"),
            })?;

        let mut verses = Vec::with_capacity(raw.translations.len());
        for (idx, item) in raw.translations.into_iter().enumerate() {
            let Ok(idx_u16) = u16::try_from(idx) else {
                break;
            };
            let Ok(vk) = VerseKey::from_verse_index(idx_u16) else {
                break;
            };
            verses.push(TranslationVerseInput {
                verse_key: vk,
                text: item.text,
                footnotes: BTreeMap::new(),
            });
        }

        let meta = TranslationEditionMeta {
            identifier: CLEAR_QURAN_ID.to_owned(),
            name: "The Clear Quran".to_owned(),
            english_name: "The Clear Quran".to_owned(),
            language: "en".to_owned(),
            direction: TextDirection::Ltr,
        };
        self.save_translation_verses(&meta, &verses, downloaded_at_ms)
    }

    /// Imports Clear Quran from a JSON file path.
    pub fn import_clear_quran_json_file(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}': {e}", path.as_ref().display()),
        })?;
        self.import_clear_quran_json_str(&content, downloaded_at_ms)
    }

    /// Imports the bundled Saheeh International file unless this exact file is already imported,
    /// so that a text corrected in an app update reaches existing installs. Returns whether it
    /// imported; on an error the stored text is unchanged.
    pub fn import_saheeh_if_changed(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<bool> {
        let path = path.as_ref();
        self.import_bundled_if_changed(SAHEEH_ID, path, || {
            self.import_saheeh_json_file(path, downloaded_at_ms)
        })
    }

    /// The Clear Quran counterpart of [`Self::import_saheeh_if_changed`].
    pub fn import_clear_quran_if_changed(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<bool> {
        let path = path.as_ref();
        self.import_bundled_if_changed(CLEAR_QURAN_ID, path, || {
            self.import_clear_quran_json_file(path, downloaded_at_ms)
        })
    }

    fn import_bundled_if_changed(
        &self,
        edition_id: &str,
        path: &Path,
        import: impl FnOnce() -> BayaanResult<usize>,
    ) -> BayaanResult<bool> {
        let (_, sha256) = sha256_hex_file(path)?;
        let stored: Option<String> = lock_conn(&self.conn)?
            .query_row(
                "SELECT s.sha256 FROM bundled_sources s
                   JOIN translation_metadata m ON m.identifier = s.identifier
                  WHERE s.identifier = ?1",
                [edition_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        if stored.as_deref() == Some(sha256.as_str()) {
            return Ok(false);
        }

        import()?;
        lock_conn(&self.conn)?
            .execute(
                "INSERT OR REPLACE INTO bundled_sources (identifier, sha256) VALUES (?1, ?2)",
                [edition_id, sha256.as_str()],
            )
            .map_err(map_db)?;
        Ok(true)
    }

    /// Imports a live AlQuran.cloud `/v1/quran/{editionId}` JSON response payload directly.
    pub fn import_alquran_cloud_json_str(
        &self,
        json: &str,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let resp: RawAlQuranResponse =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse AlQuran.cloud JSON: {e}"),
            })?;
        if resp.code != 200 {
            return Err(BayaanError::SerializationError {
                message: format!("AlQuran.cloud response code {}: {}", resp.code, resp.status),
            });
        }

        let direction = resp
            .data
            .edition
            .direction
            .as_deref()
            .map(parse_direction)
            .unwrap_or_else(|| direction_for_language(&resp.data.edition.language));

        let meta = TranslationEditionMeta {
            identifier: resp.data.edition.identifier,
            name: resp.data.edition.name,
            english_name: resp.data.edition.english_name,
            language: resp.data.edition.language,
            direction,
        };

        let mut verses = Vec::with_capacity(6236);
        for surah in resp.data.surahs {
            for ayah in surah.ayahs {
                if let Ok(vk) = VerseKey::new(surah.number, ayah.number_in_surah) {
                    verses.push(TranslationVerseInput {
                        verse_key: vk,
                        text: ayah.text,
                        footnotes: BTreeMap::new(),
                    });
                }
            }
        }
        self.save_translation_verses(&meta, &verses, downloaded_at_ms)
    }

    /// Deletes an installed translation edition and its FTS5 search index rows.
    pub fn delete_translation(&self, edition_id: &str) -> BayaanResult<bool> {
        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;
        tx.execute(
            "DELETE FROM translations WHERE identifier = ?1",
            [edition_id],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM translations_fts WHERE identifier = ?1",
            [edition_id],
        )
        .map_err(map_db)?;
        let deleted = tx
            .execute(
                "DELETE FROM translation_metadata WHERE identifier = ?1",
                [edition_id],
            )
            .map_err(map_db)?;
        tx.commit().map_err(map_db)?;
        Ok(deleted > 0)
    }

    // ── Catalog Manifest & Installation State ───────────────────────────────

    /// Returns the set of all currently installed edition IDs in SQLite.
    pub fn installed_edition_ids(&self) -> BayaanResult<HashSet<String>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare("SELECT identifier FROM translation_metadata")
            .map_err(map_db)?;
        let rows = stmt
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(map_db)?;
        let mut out = HashSet::new();
        for r in rows {
            out.insert(r.map_err(map_db)?);
        }
        Ok(out)
    }

    /// Returns `true` if `edition_id` is stored offline in SQLite.
    pub fn is_installed(&self, edition_id: &str) -> BayaanResult<bool> {
        let conn = lock_conn(&self.conn)?;
        let found: Option<i64> = conn
            .query_row(
                "SELECT 1 FROM translation_metadata WHERE identifier = ?1 LIMIT 1",
                [edition_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        Ok(found.is_some())
    }

    /// Returns the persisted verse count for `edition_id`, or `None` if not installed.
    pub fn edition_verse_count(&self, edition_id: &str) -> BayaanResult<Option<u32>> {
        let conn = lock_conn(&self.conn)?;
        let found: Option<i64> = conn
            .query_row(
                "SELECT verse_count FROM translation_metadata WHERE identifier = ?1 LIMIT 1",
                [edition_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        Ok(found.map(|n| u32::try_from(n.max(0)).unwrap_or(u32::MAX)))
    }

    /// Returns the complete merged translation catalog manifest (2 bundled + 117 curated +
    /// any custom installed editions), tagged with `Bundled`/`Installed`/`Available` and
    /// smart-ranked for `user_lang` (PR #589 recommended edition pinned first).
    pub fn catalog(
        &self,
        user_lang: Option<LanguageCode>,
    ) -> BayaanResult<Vec<TranslationCatalogEntry>> {
        let installed_meta = self.read_all_metadata()?;
        let mut seen = HashSet::new();
        let mut entries = Vec::with_capacity(
            BUNDLED_TRANSLATIONS.len() + AVAILABLE_TRANSLATIONS.len() + installed_meta.len(),
        );

        for static_ed in BUNDLED_TRANSLATIONS
            .iter()
            .chain(AVAILABLE_TRANSLATIONS.iter())
        {
            seen.insert(static_ed.identifier);
            let db_row = installed_meta.get(static_ed.identifier);
            let install_state = if static_ed.is_bundled {
                EditionInstallState::Bundled
            } else if db_row.is_some() {
                EditionInstallState::Installed
            } else {
                EditionInstallState::Available
            };
            entries.push(TranslationCatalogEntry {
                identifier: static_ed.identifier.to_owned(),
                language: static_ed.language.to_owned(),
                name: static_ed.name.to_owned(),
                english_name: static_ed.english_name.to_owned(),
                direction: static_ed.direction,
                install_state,
                is_recommended: user_lang
                    .is_some_and(|l| is_recommended_translation(static_ed.identifier, l)),
                verse_count: db_row.map_or(0, |m| m.verse_count),
                downloaded_at_ms: db_row.map(|m| m.downloaded_at_ms),
            });
        }

        // Include any custom/remote editions downloaded beyond the static catalog
        for (ident, row) in &installed_meta {
            if seen.contains(ident.as_str()) {
                continue;
            }
            entries.push(TranslationCatalogEntry {
                identifier: ident.clone(),
                language: row.meta.language.clone(),
                name: row.meta.name.clone(),
                english_name: row.meta.english_name.clone(),
                direction: row.meta.direction,
                install_state: if is_bundled_translation(ident) {
                    EditionInstallState::Bundled
                } else {
                    EditionInstallState::Installed
                },
                is_recommended: user_lang.is_some_and(|l| is_recommended_translation(ident, l)),
                verse_count: row.verse_count,
                downloaded_at_ms: Some(row.downloaded_at_ms),
            });
        }

        let lang_bcp47 = user_lang.map(LanguageCode::as_bcp47);
        entries.sort_by(|a, b| {
            let rank = |e: &TranslationCatalogEntry| -> (u8, u8, u8) {
                let rec = if e.is_recommended { 0 } else { 1 };
                let lang_match = if lang_bcp47 == Some(e.language.as_str()) {
                    0
                } else {
                    1
                };
                let state = match e.install_state {
                    EditionInstallState::Bundled => 0,
                    EditionInstallState::Installed => 1,
                    EditionInstallState::Available => 2,
                };
                (rec, lang_match, state)
            };
            rank(a)
                .cmp(&rank(b))
                .then_with(|| a.language.cmp(&b.language))
                .then_with(|| {
                    a.english_name
                        .to_lowercase()
                        .cmp(&b.english_name.to_lowercase())
                })
        });

        Ok(entries)
    }

    // ── Multi-Translation Parallel Queries ──────────────────────────────────

    /// Fetches translations for `verse_key` across MULTIPLE active `edition_ids` in exact caller order.
    pub fn get_verse_translations(
        &self,
        verse_key: VerseKey,
        edition_ids: &[&str],
    ) -> BayaanResult<Vec<VerseTranslation>> {
        verse_key.validate()?;
        if edition_ids.is_empty() {
            return Ok(Vec::new());
        }

        let meta_map = self.read_all_metadata()?;
        let vk_str = verse_key.as_key_string();
        let conn = lock_conn(&self.conn)?;

        let mut stmt = conn
            .prepare(
                "SELECT text, plain_text, footnotes_json
                   FROM translations
                  WHERE identifier = ?1 AND verse_key = ?2",
            )
            .map_err(map_db)?;

        let mut out = Vec::with_capacity(edition_ids.len());
        for &ed_id in edition_ids {
            let row = stmt
                .query_row((ed_id, &vk_str), |r| {
                    Ok((
                        r.get::<_, String>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, Option<String>>(2)?,
                    ))
                })
                .optional()
                .map_err(map_db)?;

            let Some((raw_text, stored_plain, footnotes_opt)) = row else {
                continue;
            };
            let (text, raw_text, footnotes) =
                resolve_verse_text(ed_id, raw_text, stored_plain, footnotes_opt.as_deref());

            let (name, language, direction) = resolve_edition_display(ed_id, &meta_map);
            out.push(VerseTranslation {
                edition_id: ed_id.to_owned(),
                edition_name: name,
                language,
                direction,
                verse_key,
                text,
                raw_text,
                footnotes,
            });
        }
        Ok(out)
    }

    /// Batch-loads every verse of `surah` (`1..=114`) with all active `edition_ids` aligned per ayah.
    pub fn get_surah_translations(
        &self,
        surah: u16,
        edition_ids: &[&str],
    ) -> BayaanResult<Vec<SurahVerseTranslations>> {
        let max_ayah = VerseKey::max_ayah_for_surah(surah)?;
        if edition_ids.is_empty() {
            return Ok(Vec::new());
        }

        let meta_map = self.read_all_metadata()?;
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare(
                "SELECT ayah_number, text, plain_text, footnotes_json
                   FROM translations
                  WHERE identifier = ?1 AND surah_number = ?2
                  ORDER BY ayah_number ASC",
            )
            .map_err(map_db)?;

        let mut per_ayah: Vec<Vec<VerseTranslation>> = vec![Vec::new(); usize::from(max_ayah)];

        for &ed_id in edition_ids {
            let (name, language, direction) = resolve_edition_display(ed_id, &meta_map);
            let rows = stmt
                .query_map((ed_id, i64::from(surah)), |r| {
                    Ok((
                        r.get::<_, i64>(0)?,
                        r.get::<_, String>(1)?,
                        r.get::<_, String>(2)?,
                        r.get::<_, Option<String>>(3)?,
                    ))
                })
                .map_err(map_db)?;

            for row in rows {
                let (ayah_i, raw_text, stored_plain, footnotes_opt) = row.map_err(map_db)?;
                let Ok(ayah) = u16::try_from(ayah_i) else {
                    continue;
                };
                if ayah == 0 || ayah > max_ayah {
                    continue;
                }
                let (text, raw_text, footnotes) =
                    resolve_verse_text(ed_id, raw_text, stored_plain, footnotes_opt.as_deref());

                per_ayah[usize::from(ayah - 1)].push(VerseTranslation {
                    edition_id: ed_id.to_owned(),
                    edition_name: name.clone(),
                    language: language.clone(),
                    direction,
                    verse_key: VerseKey { surah, ayah },
                    text,
                    raw_text,
                    footnotes,
                });
            }
        }

        let mut out = Vec::with_capacity(usize::from(max_ayah));
        for (idx, translations) in per_ayah.into_iter().enumerate() {
            out.push(SurahVerseTranslations {
                verse_key: VerseKey {
                    surah,
                    ayah: (idx as u16) + 1,
                },
                translations,
            });
        }
        Ok(out)
    }

    // ── Full-Text Translation Search (SQLite FTS5) ──────────────────────────

    /// Performs full-text search across installed translations using SQLite FTS5.
    ///
    /// Supports multi-word queries, safe punctuation escaping, optional `edition_ids`
    /// scope, optional `surah_filter`, and pagination (`limit` / `offset`).
    pub fn search(
        &self,
        query: &str,
        edition_ids: Option<&[&str]>,
        surah_filter: Option<u16>,
        limit: usize,
        offset: usize,
    ) -> BayaanResult<Vec<TranslationSearchHit>> {
        if let Some(s) = surah_filter {
            let _ = VerseKey::max_ayah_for_surah(s)?;
        }
        if limit == 0 {
            return Ok(Vec::new());
        }
        let Some(fts_query) = build_fts5_query(query) else {
            return Ok(Vec::new());
        };

        let meta_map = self.read_all_metadata()?;
        let conn = lock_conn(&self.conn)?;

        let mut sql = String::from(
            "SELECT identifier, surah_number, ayah_number, plain_text,
                    snippet(translations_fts, 4, '«', '»', '…', 18)
               FROM translations_fts
              WHERE translations_fts MATCH ?1",
        );
        let mut params: Vec<rusqlite::types::Value> = vec![fts_query.into()];

        if let Some(ed_list) = edition_ids
            && !ed_list.is_empty()
        {
            let placeholders: Vec<String> = ed_list
                .iter()
                .map(|id| {
                    params.push((*id).to_owned().into());
                    format!("?{}", params.len())
                })
                .collect();
            sql.push_str(&format!(" AND identifier IN ({})", placeholders.join(",")));
        }

        if let Some(surah) = surah_filter {
            params.push(i64::from(surah).into());
            sql.push_str(&format!(" AND surah_number = ?{}", params.len()));
        }

        params.push((limit as i64).into());
        let limit_idx = params.len();
        params.push((offset as i64).into());
        let offset_idx = params.len();
        sql.push_str(&format!(
            " ORDER BY bm25(translations_fts), surah_number ASC, ayah_number ASC LIMIT ?{limit_idx} OFFSET ?{offset_idx}"
        ));

        let mut stmt = conn.prepare(&sql).map_err(map_db)?;
        let rows = stmt
            .query_map(rusqlite::params_from_iter(params), |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, i64>(1)?,
                    r.get::<_, i64>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                ))
            })
            .map_err(map_db)?;

        let mut hits = Vec::new();
        for row in rows {
            let (ed_id, surah_i, ayah_i, plain_text, snippet) = row.map_err(map_db)?;
            let Ok(vk) = VerseKey::new(surah_i as u16, ayah_i as u16) else {
                continue;
            };
            let (name, language, direction) = resolve_edition_display(&ed_id, &meta_map);
            hits.push(TranslationSearchHit {
                edition_id: ed_id,
                edition_name: name,
                language,
                direction,
                verse_key: vk,
                text: plain_text,
                snippet,
            });
        }
        Ok(hits)
    }

    fn read_all_metadata(&self) -> BayaanResult<HashMap<String, StoredTranslationMeta>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, name, english_name, language, direction, downloaded_at, verse_count
                   FROM translation_metadata",
            )
            .map_err(map_db)?;
        let rows = stmt
            .query_map([], |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, String>(2)?,
                    r.get::<_, String>(3)?,
                    r.get::<_, String>(4)?,
                    r.get::<_, i64>(5)?,
                    r.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_db)?;

        let mut out = HashMap::new();
        for row in rows {
            let (identifier, name, english_name, language, dir_s, downloaded_at_ms, vc_i) =
                row.map_err(map_db)?;
            out.insert(
                identifier.clone(),
                StoredTranslationMeta {
                    meta: TranslationEditionMeta {
                        identifier,
                        name,
                        english_name,
                        language,
                        direction: parse_direction(&dir_s),
                    },
                    downloaded_at_ms,
                    verse_count: u32::try_from(vc_i.max(0)).unwrap_or(0),
                },
            );
        }
        Ok(out)
    }
}

// ── Public URL & Text Sanitization Helpers ──────────────────────────────────

/// Returns AlQuran.cloud editions discovery URL.
pub fn alquran_cloud_editions_url() -> String {
    format!("{ALQURAN_CLOUD_API_BASE}/edition?format=text&type=translation")
}

/// Returns AlQuran.cloud full-Quran download URL for `edition_id`.
pub fn alquran_cloud_download_url(edition_id: &str) -> String {
    format!("{ALQURAN_CLOUD_API_BASE}/quran/{edition_id}")
}

/// Derives text direction for an ISO-639 translation language code
/// (matches `RTL_LANGUAGES` in `AlQuranCloudTranslationProvider.ts`).
pub fn direction_for_language(language: &str) -> TextDirection {
    match language.trim().to_ascii_lowercase().as_str() {
        "ar" | "arabic" | "fa" | "persian" | "ur" | "urdu" | "he" | "hebrew" | "ps" | "pashto"
        | "sd" | "sindhi" | "ku" | "kurdish" | "ug" | "uyghur" | "dv" | "divehi" => {
            TextDirection::Rtl
        }
        _ => TextDirection::Ltr,
    }
}

/// Returns `true` when `edition_id` can be deleted by the user (bundled editions `saheeh` and
/// `clear-quran` are non-deletable in Settings -> Translations & Tafaseer).
pub fn is_translation_deletable(edition_id: &str) -> bool {
    !is_bundled_translation(edition_id)
}

/// Resolves the next active translation ID after deleting `deleted_id`
/// (`components/screens/TranslationsContent.tsx:334-336`: falls back to `"saheeh"`).
pub fn resolve_translation_fallback_after_delete(active_id: &str, deleted_id: &str) -> String {
    if active_id == deleted_id {
        DELETE_ACTIVE_TRANSLATION_FALLBACK_ID.to_owned()
    } else {
        active_id.to_owned()
    }
}

/// Fallback display name when a language code is not present in `home:languages.*`
/// (`components/screens/TranslationsContent.tsx:174`: uppercase first character).
pub fn capitalize_language_code_fallback(code: &str) -> String {
    let trimmed = code.trim().to_ascii_lowercase();
    let mut chars = trimmed.chars();
    match chars.next() {
        Some(first) => {
            let mut out = first.to_uppercase().to_string();
            out.push_str(chars.as_str());
            out
        }
        None => String::new(),
    }
}

/// Returns the canonical English display name (`en/home.json::languages.*`) for a translation
/// language code, falling back to [`capitalize_language_code_fallback`] for unmapped codes.
pub fn english_translation_language_display_name(code: &str) -> String {
    let normalized = code.trim().to_ascii_lowercase();
    let known = match normalized.as_str() {
        "en" => Some("English"),
        "ar" => Some("Arabic"),
        "fr" => Some("French"),
        "de" => Some("German"),
        "es" => Some("Spanish"),
        "pt" => Some("Portuguese"),
        "ru" => Some("Russian"),
        "tr" => Some("Turkish"),
        "ur" => Some("Urdu"),
        "id" => Some("Indonesian"),
        "ms" => Some("Malay"),
        "bn" => Some("Bengali"),
        "hi" => Some("Hindi"),
        "fa" => Some("Persian"),
        "zh" => Some("Chinese"),
        "ja" => Some("Japanese"),
        "ko" => Some("Korean"),
        "it" => Some("Italian"),
        "nl" => Some("Dutch"),
        "pl" => Some("Polish"),
        "sv" => Some("Swedish"),
        "th" => Some("Thai"),
        "vi" => Some("Vietnamese"),
        "ha" => Some("Hausa"),
        "so" => Some("Somali"),
        "sw" => Some("Swahili"),
        "am" => Some("Amharic"),
        "az" => Some("Azerbaijani"),
        "bs" => Some("Bosnian"),
        "cs" => Some("Czech"),
        "dv" => Some("Dhivehi"),
        "ku" => Some("Kurdish"),
        "ml" => Some("Malayalam"),
        "no" => Some("Norwegian"),
        "ro" => Some("Romanian"),
        "sq" => Some("Albanian"),
        "ta" => Some("Tamil"),
        "tt" => Some("Tatar"),
        "ug" => Some("Uyghur"),
        "uz" => Some("Uzbek"),
        _ => None,
    };
    match known {
        Some(label) => label.to_owned(),
        None => capitalize_language_code_fallback(&normalized),
    }
}

/// Builds a locale-friendly collation key for comparing localized language names across
/// Latin and Arabic scripts (`localeCompare` parity for `TranslationsContent.tsx:466-470`).
///
/// Normalizes case and Arabic Alef hamza/madda forms (`أ`, `إ`, `آ`, `ٱ` -> `ا`) while
/// ignoring Arabic tashkeel diacritics so Arabic language names sort alphabetically by letter.
pub fn normalize_language_sort_key(display_name: &str) -> String {
    let mut out = String::with_capacity(display_name.len());
    for ch in display_name.trim().chars() {
        match ch {
            '\u{0622}' | '\u{0623}' | '\u{0625}' | '\u{0671}' => out.push('\u{0627}'),
            '\u{064B}'..='\u{065F}' | '\u{0670}' => {}
            _ => {
                for lower in ch.to_lowercase() {
                    out.push(lower);
                }
            }
        }
    }
    out
}

/// Sorts arbitrary translation language codes for the Settings picker using a caller-supplied
/// localized display-name resolver (`home:languages.{code}` in active UI language): English
/// (`"en"`) is pinned first, remaining codes are deduplicated and ordered alphabetically by
/// their localized display name (`TranslationsContent.tsx:466-470`).
pub fn sort_translation_language_codes_by_display_name<F>(
    codes: &[&str],
    display_name: F,
) -> Vec<String>
where
    F: Fn(&str) -> String,
{
    let mut seen = HashSet::new();
    let mut keyed: Vec<(String, String, String)> = codes
        .iter()
        .map(|c| c.trim().to_ascii_lowercase())
        .filter(|c| !c.is_empty() && seen.insert(c.clone()))
        .map(|code| {
            let label = display_name(&code);
            let sort_key = normalize_language_sort_key(&label);
            (code, sort_key, label)
        })
        .collect();
    keyed.sort_by(|a, b| match (a.0 == "en", b.0 == "en") {
        (true, false) => std::cmp::Ordering::Less,
        (false, true) => std::cmp::Ordering::Greater,
        _ => {
            a.1.cmp(&b.1)
                .then_with(|| a.2.cmp(&b.2))
                .then_with(|| a.0.cmp(&b.0))
        }
    });
    keyed.into_iter().map(|(code, _, _)| code).collect()
}

/// Returns all 48 distinct language codes from [`AVAILABLE_TRANSLATIONS`] with English (`"en"`)
/// pinned first and remaining codes sorted alphabetically by their English display name
/// (`TranslationsContent.tsx:466-470`).
pub fn static_translation_language_codes() -> Vec<&'static str> {
    let mut seen = HashSet::new();
    let mut codes: Vec<&'static str> = AVAILABLE_TRANSLATIONS
        .iter()
        .filter_map(|ed| seen.insert(ed.language).then_some(ed.language))
        .collect();
    codes.sort_by(|a, b| match (*a == "en", *b == "en") {
        (true, false) => std::cmp::Ordering::Less,
        (false, true) => std::cmp::Ordering::Greater,
        _ => {
            let a_label = english_translation_language_display_name(a);
            let b_label = english_translation_language_display_name(b);
            normalize_language_sort_key(&a_label)
                .cmp(&normalize_language_sort_key(&b_label))
                .then_with(|| a_label.cmp(&b_label))
                .then_with(|| a.cmp(b))
        }
    });
    codes
}

/// Sorts arbitrary translation language codes for the Settings picker: English (`"en"`) pinned
/// first, remaining codes deduplicated and ordered alphabetically by English display name
/// (`TranslationsContent.tsx:466-470`). Use [`sort_translation_language_codes_by_display_name`]
/// when sorting for a non-English UI locale (e.g., Arabic via `bayaan-i18n`).
pub fn sort_translation_language_codes_for_picker(codes: &[&str]) -> Vec<String> {
    sort_translation_language_codes_by_display_name(
        codes,
        english_translation_language_display_name,
    )
}

/// Strips footnote `<sup ...>...</sup>` elements and inline HTML tags from translation text
/// and decodes common HTML entities.
pub fn strip_translation_markup(raw: &str) -> String {
    let mut no_sup = String::with_capacity(raw.len());
    let bytes = raw.as_bytes();
    let mut i = 0;

    while i < bytes.len() {
        if bytes[i] == b'<' {
            let rest = &raw[i..];
            if starts_with_ignore_ascii_case(rest, "<sup")
                && let Some(close_idx) = find_ignore_ascii_case(rest, "</sup>")
            {
                i += close_idx + "</sup>".len();
                continue;
            }
            if let Some(gt) = rest.find('>') {
                i += gt + 1;
                continue;
            }
        }
        if let Some(ch) = raw[i..].chars().next() {
            no_sup.push(ch);
            i += ch.len_utf8();
        } else {
            break;
        }
    }

    let decoded = decode_html_entities(&no_sup);
    decoded.split_whitespace().collect::<Vec<_>>().join(" ")
}

/// Decodes common named and numeric HTML entities (`&amp;`, `&nbsp;`, `&#39;`, `&#x...;`).
pub(crate) fn decode_html_entities(input: &str) -> String {
    if !input.contains('&') {
        return input.replace('\u{00A0}', " ");
    }
    let mut out = String::with_capacity(input.len());
    let mut rest = input;

    while let Some(amp) = rest.find('&') {
        out.push_str(&rest[..amp]);
        rest = &rest[amp..];
        if let Some(semi) = rest.as_bytes()[..rest.len().min(16)]
            .iter()
            .position(|&b| b == b';')
        {
            let entity = &rest[1..semi];
            let replacement = match entity {
                "amp" => Some("&".to_owned()),
                "lt" => Some("<".to_owned()),
                "gt" => Some(">".to_owned()),
                "quot" => Some("\"".to_owned()),
                "apos" | "#39" => Some("'".to_owned()),
                "nbsp" | "#160" => Some(" ".to_owned()),
                "mdash" => Some("—".to_owned()),
                "ndash" => Some("–".to_owned()),
                "lsquo" => Some("‘".to_owned()),
                "rsquo" => Some("’".to_owned()),
                "ldquo" => Some("“".to_owned()),
                "rdquo" => Some("”".to_owned()),
                s if s.starts_with("#x") || s.starts_with("#X") => u32::from_str_radix(&s[2..], 16)
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string()),
                s if s.starts_with('#') => s[1..]
                    .parse::<u32>()
                    .ok()
                    .and_then(char::from_u32)
                    .map(|c| c.to_string()),
                _ => None,
            };
            if let Some(rep) = replacement {
                out.push_str(&rep);
                rest = &rest[semi + 1..];
                continue;
            }
        }
        out.push('&');
        rest = &rest[1..];
    }
    out.push_str(rest);
    out.replace('\u{00A0}', " ")
}

/// Safely escapes a user query into a valid SQLite FTS5 `MATCH` expression.
///
/// Each word is quoted verbatim, so FTS5 splits its punctuation and combining marks exactly as
/// it did when it indexed the text.
pub(crate) fn build_fts5_query(raw: &str) -> Option<String> {
    let quoted: Vec<String> = raw
        .split_whitespace()
        .filter(|tok| tok.chars().any(char::is_alphanumeric))
        // FTS5 reads the expression as a C string, so a NUL would cut it short.
        .map(|tok| format!("\"{}\"*", tok.replace('\0', "").replace('"', "\"\"")))
        .collect();
    (!quoted.is_empty()).then(|| quoted.join(" "))
}

pub(crate) fn starts_with_ignore_ascii_case(haystack: &str, needle: &str) -> bool {
    haystack.len() >= needle.len()
        && haystack.is_char_boundary(needle.len())
        && haystack[..needle.len()].eq_ignore_ascii_case(needle)
}

pub(crate) fn find_ignore_ascii_case(haystack: &str, needle: &str) -> Option<usize> {
    if needle.is_empty() {
        return Some(0);
    }
    let lower_h = haystack.to_ascii_lowercase();
    let lower_n = needle.to_ascii_lowercase();
    lower_h.find(&lower_n)
}

// ── Private Helpers ─────────────────────────────────────────────────────────

struct StoredTranslationMeta {
    meta: TranslationEditionMeta,
    downloaded_at_ms: i64,
    verse_count: u32,
}

#[derive(Debug, Deserialize)]
struct RawSaheehEntry {
    t: String,
    #[serde(default)]
    f: Option<BTreeMap<String, String>>,
}

#[derive(Debug, Deserialize)]
struct RawClearQuran {
    translations: Vec<RawClearQuranItem>,
}

#[derive(Debug, Deserialize)]
struct RawClearQuranItem {
    text: String,
}

#[derive(Debug, Deserialize)]
struct RawAlQuranResponse {
    code: u16,
    status: String,
    data: RawAlQuranData,
}

#[derive(Debug, Deserialize)]
struct RawAlQuranData {
    surahs: Vec<RawAlQuranSurah>,
    edition: RawAlQuranEdition,
}

#[derive(Debug, Deserialize)]
struct RawAlQuranSurah {
    number: u16,
    ayahs: Vec<RawAlQuranAyah>,
}

#[derive(Debug, Deserialize)]
struct RawAlQuranAyah {
    #[serde(rename = "numberInSurah")]
    number_in_surah: u16,
    text: String,
}

#[derive(Debug, Deserialize)]
struct RawAlQuranEdition {
    identifier: String,
    language: String,
    name: String,
    #[serde(rename = "englishName")]
    english_name: String,
    #[serde(default)]
    direction: Option<String>,
}

/// RN captions every translation with its `englishName` (`store/translationStore.ts`).
fn caption_name<'a>(english_name: &'a str, name: &'a str) -> &'a str {
    if english_name.trim().is_empty() {
        name
    } else {
        english_name
    }
}

fn resolve_edition_display(
    ed_id: &str,
    meta_map: &HashMap<String, StoredTranslationMeta>,
) -> (String, String, TextDirection) {
    if let Some(m) = meta_map.get(ed_id) {
        return (
            caption_name(&m.meta.english_name, &m.meta.name).to_owned(),
            m.meta.language.clone(),
            m.meta.direction,
        );
    }
    if let Some(s) = BUNDLED_TRANSLATIONS
        .iter()
        .chain(AVAILABLE_TRANSLATIONS.iter())
        .find(|e| e.identifier == ed_id)
    {
        return (
            caption_name(s.english_name, s.name).to_owned(),
            s.language.to_owned(),
            s.direction,
        );
    }
    (ed_id.to_owned(), "en".to_owned(), TextDirection::Ltr)
}

/// Returns `(text, raw_text, footnotes)` for one stored row.
fn resolve_verse_text(
    ed_id: &str,
    raw_text: String,
    stored_plain: String,
    footnotes_json: Option<&str>,
) -> (String, String, BTreeMap<String, String>) {
    let text = if stored_plain.is_empty() && !raw_text.is_empty() {
        strip_translation_markup(&raw_text)
    } else {
        stored_plain
    };
    let footnotes: BTreeMap<String, String> = footnotes_json
        .and_then(|s| serde_json::from_str(s).ok())
        .unwrap_or_default();
    // Done on read so that databases filled before this rule are corrected too.
    let raw_text = if ed_id == CLEAR_QURAN_ID && footnotes.is_empty() {
        text.clone()
    } else {
        raw_text
    };
    (text, raw_text, footnotes)
}

fn parse_direction(raw: &str) -> TextDirection {
    if raw.trim().eq_ignore_ascii_case("rtl") {
        TextDirection::Rtl
    } else {
        TextDirection::Ltr
    }
}

fn map_db(e: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: e.to_string(),
    }
}

fn lock_conn(mutex: &Mutex<Connection>) -> BayaanResult<std::sync::MutexGuard<'_, Connection>> {
    mutex.lock().map_err(|_| BayaanError::DatabaseError {
        message: "translations database mutex poisoned".to_owned(),
    })
}

fn col_exists(conn: &Connection, table: &str, col: &str) -> rusqlite::Result<bool> {
    let sql = format!("PRAGMA table_info(\"{}\")", table.replace('"', "\"\""));
    let mut stmt = conn.prepare(&sql)?;
    let rows = stmt.query_map([], |r| r.get::<_, String>(1))?;
    for r in rows {
        if r? == col {
            return Ok(true);
        }
    }
    Ok(false)
}

fn open_initialized(path: &Path) -> rusqlite::Result<Connection> {
    let conn = Connection::open_with_flags(
        path,
        OpenFlags::SQLITE_OPEN_READ_WRITE
            | OpenFlags::SQLITE_OPEN_CREATE
            | OpenFlags::SQLITE_OPEN_NO_MUTEX,
    )?;
    init_schema(&conn)?;
    // The schema batch reads little beyond page 1. Every query needs this table, so damage in it
    // makes the whole file useless.
    conn.query_row(
        "SELECT COUNT(identifier || name) FROM translation_metadata",
        [],
        |_| Ok(()),
    )?;
    Ok(conn)
}

fn init_schema(conn: &Connection) -> rusqlite::Result<()> {
    conn.execute_batch(
        "PRAGMA journal_mode = WAL;
         PRAGMA synchronous = NORMAL;
         PRAGMA busy_timeout = 5000;

         CREATE TABLE IF NOT EXISTS translation_metadata (
            identifier TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            english_name TEXT NOT NULL,
            language TEXT NOT NULL,
            direction TEXT NOT NULL DEFAULT 'ltr',
            downloaded_at INTEGER NOT NULL,
            verse_count INTEGER NOT NULL DEFAULT 0
         );

         CREATE TABLE IF NOT EXISTS bundled_sources (
            identifier TEXT PRIMARY KEY,
            sha256 TEXT NOT NULL
         );

         CREATE TABLE IF NOT EXISTS translations (
            identifier TEXT NOT NULL,
            verse_key TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            text TEXT NOT NULL,
            plain_text TEXT NOT NULL DEFAULT '',
            footnotes_json TEXT,
            PRIMARY KEY (identifier, verse_key)
         );

         CREATE INDEX IF NOT EXISTS idx_translations_surah
            ON translations (identifier, surah_number, ayah_number);

         CREATE VIRTUAL TABLE IF NOT EXISTS translations_fts USING fts5(
            identifier UNINDEXED,
            verse_key UNINDEXED,
            surah_number UNINDEXED,
            ayah_number UNINDEXED,
            plain_text,
            tokenize = 'unicode61 remove_diacritics 2'
         );",
    )?;

    // Backwards-compatible additive columns for legacy RN `translations.db` files
    if !col_exists(conn, "translations", "plain_text")? {
        conn.execute_batch(
            "ALTER TABLE translations ADD COLUMN plain_text TEXT NOT NULL DEFAULT '';",
        )?;
    }
    if !col_exists(conn, "translations", "footnotes_json")? {
        conn.execute_batch("ALTER TABLE translations ADD COLUMN footnotes_json TEXT;")?;
    }

    Ok(())
}

fn is_corruption(e: &rusqlite::Error) -> bool {
    matches!(
        e.sqlite_error_code(),
        Some(ErrorCode::NotADatabase | ErrorCode::DatabaseCorrupt)
    )
}

/// Renames a damaged database to `<path>.corrupt`, replacing an earlier one. The WAL files go
/// first so that a new database can never pick up the old log.
fn set_corrupt_db_aside(path: &Path) -> BayaanResult<()> {
    let sibling = |suffix: &str| {
        let mut name = path.as_os_str().to_owned();
        name.push(suffix);
        PathBuf::from(name)
    };
    for suffix in ["-wal", "-shm", ""] {
        let from = sibling(suffix);
        match std::fs::rename(&from, sibling(&format!(".corrupt{suffix}"))) {
            Err(e) if !(suffix.starts_with('-') && e.kind() == std::io::ErrorKind::NotFound) => {
                return Err(BayaanError::IoError {
                    message: format!("failed to set aside '{}': {e}", from.display()),
                });
            }
            _ => {}
        }
    }
    Ok(())
}
