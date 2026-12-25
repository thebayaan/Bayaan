//! Verse tafseer lookup across installed editions and full-text search.

use std::collections::HashMap;

use bayaan_models::{BayaanResult, TextDirection, VerseKey};
use rusqlite::OptionalExtension;

use super::catalog::StoredTafseerMeta;
use super::html::sanitize_tafseer_html;
use super::model::{TafseerSearchHit, VerseTafseer};
use super::{TafseerEngine, lock_conn, map_db};
use crate::catalog_data::AVAILABLE_TAFASEER;
use crate::translations::{build_fts5_query, direction_for_language};

/// The text of row `t`. A verse whose commentary stands with the first verse of its group has none.
const TEXT_OF_GROUP: &str = "CASE WHEN t.text <> '' THEN t.text ELSE COALESCE(
    (SELECT g.text FROM tafaseer g
      WHERE g.identifier = t.identifier AND g.verse_key = t.group_verse_key), '') END";

/// Editions that Quran.com files under the last verse of each passage: as-Sa'di in Russian, Fathul Majid in
/// Bengali, Tazkirul Quran in English and Urdu. The React Native app takes that verse for the first one, as it
/// is in the other editions, and shows every commentary one passage too late. So does Quran.com for as-Sa'di,
/// but 77:6, for example, explains the oaths of 77:1-6.
const FILED_UNDER_LAST_VERSE: [&str; 4] = ["170", "381", "817", "818"];

/// Row `t` is the verse a commentary is filed under. Two of these editions have a row for every other verse
/// too, which was put to the commentary before it when it was saved.
const HAS_OWN_TEXT: &str =
    "t.text <> '' AND COALESCE(t.group_verse_key, t.verse_key) = t.verse_key";

type GroupRow = (String, i64, Option<String>, Option<i64>, Option<i64>);

fn group_row(r: &rusqlite::Row<'_>) -> rusqlite::Result<GroupRow> {
    Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?, r.get(4)?))
}

impl TafseerEngine {
    // ── Multi-Tafseer Query Engine ──────────────────────────────────────────

    /// Fetches one tafseer edition for `verse_key`, returning sanitized HTML sections + plain text.
    /// A verse without an entry takes the one of its passage: the nearest previous entry in the same
    /// surah, matching `TafseerDbService.ts`, or the next one in an edition [`FILED_UNDER_LAST_VERSE`].
    pub fn get_verse_tafseer(
        &self,
        verse_key: VerseKey,
        edition_id: &str,
    ) -> BayaanResult<Option<VerseTafseer>> {
        let mut results = self.get_verse_tafaseer(verse_key, &[edition_id])?;
        Ok(results.pop())
    }

    /// Queries MULTIPLE active tafaseer for `verse_key` in exact caller order.
    pub fn get_verse_tafaseer(
        &self,
        verse_key: VerseKey,
        edition_ids: &[&str],
    ) -> BayaanResult<Vec<VerseTafseer>> {
        verse_key.validate()?;
        if edition_ids.is_empty() {
            return Ok(Vec::new());
        }

        let meta_map = self.read_all_metadata()?;
        let vk_str = verse_key.as_key_string();
        let conn = lock_conn(&self.conn)?;

        let mut exact_stmt = conn
            .prepare(&format!(
                "SELECT {TEXT_OF_GROUP}, surah_number, group_verse_key, from_ayah, to_ayah
                       FROM tafaseer t
                      WHERE identifier = ?1 AND verse_key = ?2"
            ))
            .map_err(map_db)?;
        let mut fallback_stmt = conn
            .prepare(&format!(
                "SELECT {TEXT_OF_GROUP}, surah_number, group_verse_key, from_ayah, to_ayah
                       FROM tafaseer t
                      WHERE identifier = ?1 AND surah_number = ?2 AND ayah_number < ?3
                      ORDER BY ayah_number DESC
                      LIMIT 1"
            ))
            .map_err(map_db)?;

        // After the last entry of a surah these editions have no text, and the previous one is wrong there.
        let mut last_verse_stmt = conn
            .prepare(&format!(
                "SELECT text, surah_number, group_verse_key,
                        1 + COALESCE((SELECT MAX(ayah_number) FROM tafaseer t
                                       WHERE identifier = ?1 AND surah_number = ?2
                                         AND ayah_number < ?3 AND {HAS_OWN_TEXT}), 0),
                        ayah_number
                       FROM tafaseer t
                      WHERE identifier = ?1 AND surah_number = ?2 AND ayah_number >= ?3
                        AND {HAS_OWN_TEXT}
                      ORDER BY ayah_number
                      LIMIT 1"
            ))
            .map_err(map_db)?;

        let mut out = Vec::with_capacity(edition_ids.len());
        for &ed_id in edition_ids {
            let place = (ed_id, i64::from(verse_key.surah), i64::from(verse_key.ayah));
            let row = if FILED_UNDER_LAST_VERSE.contains(&ed_id) {
                last_verse_stmt.query_row(place, group_row).optional()
            } else {
                match exact_stmt.query_row((ed_id, &vk_str), group_row).optional() {
                    Ok(None) => fallback_stmt.query_row(place, group_row).optional(),
                    exact => exact,
                }
            }
            .map_err(map_db)?;

            let Some((raw_html, surah_i, group_opt, from_opt, to_opt)) = row else {
                continue;
            };

            let surah_number = u16::try_from(surah_i.max(1)).unwrap_or(verse_key.surah);
            let from_ayah = from_opt
                .and_then(|v| u16::try_from(v).ok())
                .unwrap_or(verse_key.ayah);
            let to_ayah = to_opt
                .and_then(|v| u16::try_from(v).ok())
                .unwrap_or(verse_key.ayah);
            let group_verse_key =
                group_opt.unwrap_or_else(|| format!("{surah_number}:{from_ayah}"));
            let sanitized = sanitize_tafseer_html(&raw_html);
            let (name, author_name, language, direction) =
                resolve_tafseer_display(ed_id, &meta_map);

            out.push(VerseTafseer {
                edition_id: ed_id.to_owned(),
                edition_name: name,
                author_name,
                language,
                direction,
                surah_number,
                from_ayah,
                to_ayah,
                group_verse_key,
                raw_html,
                plain_text: sanitized.plain_text,
                sections: sanitized.sections,
            });
        }

        Ok(out)
    }

    /// Full-text FTS5 search across installed tafaseer.
    pub fn search(
        &self,
        query: &str,
        edition_ids: Option<&[&str]>,
        limit: usize,
        offset: usize,
    ) -> BayaanResult<Vec<TafseerSearchHit>> {
        if limit == 0 {
            return Ok(Vec::new());
        }
        let Some(fts_query) = build_fts5_query(query) else {
            return Ok(Vec::new());
        };

        let meta_map = self.read_all_metadata()?;
        let conn = lock_conn(&self.conn)?;

        let mut sql = String::from(
            "SELECT identifier, group_verse_key, surah_number, from_ayah, to_ayah,
                    snippet(tafaseer_fts, 5, '«', '»', '…', 20)
               FROM tafaseer_fts
              WHERE tafaseer_fts MATCH ?1",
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

        params.push((limit as i64).into());
        let limit_idx = params.len();
        params.push((offset as i64).into());
        let offset_idx = params.len();
        sql.push_str(&format!(
            " ORDER BY bm25(tafaseer_fts), surah_number ASC, from_ayah ASC LIMIT ?{limit_idx} OFFSET ?{offset_idx}"
        ));

        let mut stmt = conn.prepare(&sql).map_err(map_db)?;
        let rows = stmt
            .query_map(rusqlite::params_from_iter(params), |r| {
                Ok((
                    r.get::<_, String>(0)?,
                    r.get::<_, String>(1)?,
                    r.get::<_, i64>(2)?,
                    r.get::<_, i64>(3)?,
                    r.get::<_, i64>(4)?,
                    r.get::<_, String>(5)?,
                ))
            })
            .map_err(map_db)?;

        let mut out = Vec::new();
        for row in rows {
            let (ed_id, group_verse_key, surah_i, from_i, to_i, snippet) = row.map_err(map_db)?;
            let (name, _, language, direction) = resolve_tafseer_display(&ed_id, &meta_map);
            out.push(TafseerSearchHit {
                edition_id: ed_id,
                edition_name: name,
                language,
                direction,
                surah_number: u16::try_from(surah_i.max(1)).unwrap_or(1),
                from_ayah: u16::try_from(from_i.max(1)).unwrap_or(1),
                to_ayah: u16::try_from(to_i.max(1)).unwrap_or(1),
                group_verse_key,
                snippet,
            });
        }
        Ok(out)
    }
}

fn resolve_tafseer_display(
    ed_id: &str,
    meta_map: &HashMap<String, StoredTafseerMeta>,
) -> (String, Option<String>, String, TextDirection) {
    if let Some(m) = meta_map.get(ed_id) {
        let author = m.meta.author_name.clone().or_else(|| {
            AVAILABLE_TAFASEER
                .iter()
                .find(|e| e.identifier == ed_id)
                .map(|e| e.author_name.to_owned())
        });
        return (
            m.meta.name.clone(),
            author,
            m.meta.language.clone(),
            m.meta.direction,
        );
    }
    if let Some(s) = AVAILABLE_TAFASEER.iter().find(|e| e.identifier == ed_id) {
        return (
            s.name.to_owned(),
            Some(s.author_name.to_owned()),
            s.language.to_owned(),
            s.direction,
        );
    }
    (
        ed_id.to_owned(),
        None,
        "Arabic".to_owned(),
        direction_for_language("ar"),
    )
}
