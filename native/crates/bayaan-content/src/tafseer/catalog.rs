//! Installed tafseer editions: deletion, install state and the catalog manifest.

use std::collections::{HashMap, HashSet};

use bayaan_models::{BayaanResult, LanguageCode, TextDirection};
use rusqlite::OptionalExtension;

use super::model::{TafseerCatalogEntry, TafseerEditionMeta};
use super::{TafseerEngine, lock_conn, map_db};
use crate::catalog_data::AVAILABLE_TAFASEER;
use crate::recommended::{BUNDLED_TAFSEER_ID, is_recommended_tafseer};
use crate::translations::EditionInstallState;

impl TafseerEngine {
    /// Deletes an installed tafseer edition and its FTS5 search index rows.
    pub fn delete_tafseer(&self, edition_id: &str) -> BayaanResult<bool> {
        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;
        tx.execute("DELETE FROM tafaseer WHERE identifier = ?1", [edition_id])
            .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafaseer_fts WHERE identifier = ?1",
            [edition_id],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafseer_import_progress WHERE identifier = ?1",
            [edition_id],
        )
        .map_err(map_db)?;
        let deleted = tx
            .execute(
                "DELETE FROM tafseer_metadata WHERE identifier = ?1",
                [edition_id],
            )
            .map_err(map_db)?;
        tx.commit().map_err(map_db)?;
        Ok(deleted > 0)
    }

    // ── Catalog Manifest & Installation State ───────────────────────────────

    /// Returns the set of all fully installed tafseer IDs in SQLite.
    pub fn installed_edition_ids(&self) -> BayaanResult<HashSet<String>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare("SELECT identifier FROM tafseer_metadata WHERE is_complete = 1")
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

    /// Returns `true` if `edition_id` is fully installed offline in SQLite.
    pub fn is_installed(&self, edition_id: &str) -> BayaanResult<bool> {
        let conn = lock_conn(&self.conn)?;
        let found: Option<i64> = conn
            .query_row(
                "SELECT 1 FROM tafseer_metadata WHERE identifier = ?1 AND is_complete = 1 LIMIT 1",
                [edition_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        Ok(found.is_some())
    }

    /// Returns the persisted verse count for `edition_id` (counting the surahs saved so far for
    /// an incomplete download), or `None` if nothing is stored.
    pub fn edition_verse_count(&self, edition_id: &str) -> BayaanResult<Option<u32>> {
        let conn = lock_conn(&self.conn)?;
        let found: Option<i64> = conn
            .query_row(
                "SELECT verse_count FROM tafseer_metadata WHERE identifier = ?1 LIMIT 1",
                [edition_id],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        Ok(found.map(|n| u32::try_from(n.max(0)).unwrap_or(u32::MAX)))
    }

    /// Returns the unified Tafseer catalog manifest (all 20 curated editions + any custom
    /// downloaded editions), tagged with `Bundled`/`Installed`/`Available` and ranked for `user_lang`.
    pub fn catalog(
        &self,
        user_lang: Option<LanguageCode>,
    ) -> BayaanResult<Vec<TafseerCatalogEntry>> {
        let installed_meta = self.read_all_metadata()?;
        let mut seen = HashSet::new();
        let mut entries = Vec::with_capacity(AVAILABLE_TAFASEER.len() + installed_meta.len());

        for static_ed in &AVAILABLE_TAFASEER {
            seen.insert(static_ed.identifier);
            let db_row = installed_meta.get(static_ed.identifier);
            let is_complete = db_row.is_some_and(|m| m.is_complete);
            let install_state = match (static_ed.is_bundled, is_complete) {
                (true, true) => EditionInstallState::Bundled,
                (false, true) => EditionInstallState::Installed,
                (_, false) => EditionInstallState::Available,
            };
            entries.push(TafseerCatalogEntry {
                identifier: static_ed.identifier.to_owned(),
                language: static_ed.language.to_owned(),
                name: static_ed.name.to_owned(),
                english_name: static_ed.english_name.to_owned(),
                author_name: Some(static_ed.author_name.to_owned()),
                direction: static_ed.direction,
                install_state,
                is_recommended: user_lang
                    .is_some_and(|l| is_recommended_tafseer(static_ed.identifier, l)),
                verse_count: db_row.map_or(0, |m| m.verse_count),
                downloaded_at_ms: db_row.filter(|m| m.is_complete).map(|m| m.downloaded_at_ms),
            });
        }

        for (ident, row) in &installed_meta {
            if seen.contains(ident.as_str()) {
                continue;
            }
            entries.push(TafseerCatalogEntry {
                identifier: ident.clone(),
                language: row.meta.language.clone(),
                name: row.meta.name.clone(),
                english_name: row.meta.english_name.clone(),
                author_name: row.meta.author_name.clone(),
                direction: row.meta.direction,
                install_state: if !row.is_complete {
                    EditionInstallState::Available
                } else if ident == BUNDLED_TAFSEER_ID {
                    EditionInstallState::Bundled
                } else {
                    EditionInstallState::Installed
                },
                is_recommended: user_lang.is_some_and(|l| is_recommended_tafseer(ident, l)),
                verse_count: row.verse_count,
                downloaded_at_ms: row.is_complete.then_some(row.downloaded_at_ms),
            });
        }

        let target_lang_name = user_lang.map(language_english_name);
        entries.sort_by(|a, b| {
            let rank = |e: &TafseerCatalogEntry| -> (u8, u8, u8) {
                let rec = if e.is_recommended { 0 } else { 1 };
                let lang_match =
                    if target_lang_name.is_some_and(|n| e.language.eq_ignore_ascii_case(n)) {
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
                .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
        });

        Ok(entries)
    }

    pub(super) fn read_all_metadata(&self) -> BayaanResult<HashMap<String, StoredTafseerMeta>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare(
                "SELECT identifier, name, english_name, language, direction,
                        downloaded_at, verse_count, author_name, is_complete
                   FROM tafseer_metadata",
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
                    r.get::<_, Option<String>>(7)?,
                    r.get::<_, bool>(8)?,
                ))
            })
            .map_err(map_db)?;

        let mut out = HashMap::new();
        for row in rows {
            let (
                identifier,
                name,
                english_name,
                language,
                dir_s,
                downloaded_at_ms,
                vc_i,
                author_name,
                is_complete,
            ) = row.map_err(map_db)?;
            let direction = if dir_s.trim().eq_ignore_ascii_case("rtl") {
                TextDirection::Rtl
            } else {
                TextDirection::Ltr
            };
            out.insert(
                identifier.clone(),
                StoredTafseerMeta {
                    meta: TafseerEditionMeta {
                        identifier,
                        name,
                        english_name,
                        author_name,
                        language,
                        direction,
                    },
                    downloaded_at_ms,
                    verse_count: u32::try_from(vc_i.max(0)).unwrap_or(0),
                    is_complete,
                },
            );
        }
        Ok(out)
    }
}

pub(super) struct StoredTafseerMeta {
    pub(super) meta: TafseerEditionMeta,
    pub(super) downloaded_at_ms: i64,
    pub(super) verse_count: u32,
    /// `false` while a surah-by-surah download has not saved all 114 surahs.
    pub(super) is_complete: bool,
}

const fn language_english_name(lang: LanguageCode) -> &'static str {
    match lang {
        LanguageCode::En => "English",
        LanguageCode::Ar => "Arabic",
        LanguageCode::Id => "Indonesian",
        LanguageCode::Ur => "Urdu",
        LanguageCode::Tr => "Turkish",
        LanguageCode::Fr => "French",
        LanguageCode::Bn => "Bengali",
        LanguageCode::Ms => "Malay",
        LanguageCode::Fa => "Persian",
        LanguageCode::Es => "Spanish",
        LanguageCode::De => "German",
        LanguageCode::Ru => "Russian",
        LanguageCode::Hi => "Hindi",
        LanguageCode::Sw => "Swahili",
        LanguageCode::Ha => "Hausa",
        LanguageCode::Uz => "Uzbek",
        LanguageCode::Bs => "Bosnian",
        LanguageCode::Nl => "Dutch",
        LanguageCode::Ml => "Malayalam",
        LanguageCode::Ta => "Tamil",
    }
}
