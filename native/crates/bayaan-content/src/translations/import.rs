//! Saving and importing translation editions: full saves, the bundled Saheeh and Clear Quran
//! JSON files and AlQuran.cloud responses.

use std::collections::{BTreeMap, HashMap};
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult, TextDirection, VerseKey};
use rusqlite::OptionalExtension;
use serde::Deserialize;

use super::language::direction_for_language;
use super::markup::strip_translation_markup;
use super::model::{TranslationEditionMeta, TranslationVerseInput};
use super::{CLEAR_QURAN_ID, SAHEEH_ID, TranslationEngine, lock_conn, map_db, parse_direction};
use crate::downloads::sha256_hex_file;

impl TranslationEngine {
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
