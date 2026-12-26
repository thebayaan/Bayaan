//! Installed translation editions: deletion, install state, the catalog manifest and the
//! display names stored for them.

use std::collections::{HashMap, HashSet};

use bayaan_models::{BayaanResult, LanguageCode, TextDirection};
use rusqlite::OptionalExtension;

use super::model::{EditionInstallState, TranslationCatalogEntry, TranslationEditionMeta};
use super::{TranslationEngine, lock_conn, map_db, parse_direction};
use crate::catalog_data::{AVAILABLE_TRANSLATIONS, BUNDLED_TRANSLATIONS};
use crate::recommended::{is_bundled_translation, is_recommended_translation};

impl TranslationEngine {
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

    pub(super) fn read_all_metadata(&self) -> BayaanResult<HashMap<String, StoredTranslationMeta>> {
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

pub(super) struct StoredTranslationMeta {
    pub(super) meta: TranslationEditionMeta,
    pub(super) downloaded_at_ms: i64,
    pub(super) verse_count: u32,
}

/// RN captions every translation with its `englishName` (`store/translationStore.ts`).
fn caption_name<'a>(english_name: &'a str, name: &'a str) -> &'a str {
    if english_name.trim().is_empty() {
        name
    } else {
        english_name
    }
}

pub(super) fn resolve_edition_display(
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
