//! Parallel multi-translation verse queries and FTS5 full-text search.

use std::collections::BTreeMap;

use bayaan_models::{BayaanResult, VerseKey};
use rusqlite::OptionalExtension;

use super::catalog::resolve_edition_display;
use super::markup::{build_fts5_query, strip_translation_markup};
use super::model::{SurahVerseTranslations, TranslationSearchHit, VerseTranslation};
use super::{CLEAR_QURAN_ID, TranslationEngine, lock_conn, map_db};

impl TranslationEngine {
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
