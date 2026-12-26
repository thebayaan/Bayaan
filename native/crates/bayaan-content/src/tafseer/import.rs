//! Saving and importing tafseer editions: full saves, Quran.com chapter pages and the bundled
//! compact Ibn Kathir dataset.

use std::collections::HashMap;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult, TextDirection, VerseKey};
use rusqlite::OptionalExtension;
use serde::Deserialize;

use super::html::sanitize_tafseer_html;
use super::model::{TafseerEditionMeta, TafseerVerseInput};
use super::{
    BUNDLED_IBN_KATHIR_ID, SURAH_COUNT, TafseerEngine, bundled_ibn_kathir_meta, lock_conn, map_db,
};
use crate::downloads::sha256_hex_file;

/// The text to store with verse `v`: empty when the first verse of its group holds the same one.
///
/// A commentary on several verses comes with each of them. Stored every time, Ibn Kathir's 11 MB
/// became 44 MB, all of it written during the first start of the app.
fn stored_text<'a>(
    v: &'a TafseerVerseInput,
    group_key: &str,
    groups: &HashMap<String, &TafseerVerseInput>,
) -> &'a str {
    match groups.get(group_key) {
        Some(first)
            if first.verse_key.as_key_string() == group_key && first.text_html == v.text_html =>
        {
            ""
        }
        _ => &v.text_html,
    }
}

impl TafseerEngine {
    // ── Ingestion / Persistence ─────────────────────────────────────────────

    /// Atomically saves a full tafseer edition and indexes deduplicated groups in FTS5.
    pub fn save_tafseer_verses(
        &self,
        meta: &TafseerEditionMeta,
        verses: &[TafseerVerseInput],
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        if meta.identifier.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "tafseer identifier must be non-empty".to_owned(),
            });
        }

        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;

        tx.execute(
            "DELETE FROM tafaseer WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafaseer_fts WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafseer_metadata WHERE identifier = ?1",
            [&meta.identifier],
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafseer_import_progress WHERE identifier = ?1",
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
        let mut groups: HashMap<String, &TafseerVerseInput> = HashMap::new();
        {
            let mut insert_row = tx
                .prepare(
                    "INSERT OR REPLACE INTO tafaseer (
                        identifier, verse_key, surah_number, ayah_number,
                        text, group_verse_key, from_ayah, to_ayah
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                )
                .map_err(map_db)?;
            let mut insert_fts = tx
                .prepare(
                    "INSERT INTO tafaseer_fts (
                        identifier, group_verse_key, surah_number, from_ayah, to_ayah, plain_text
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                )
                .map_err(map_db)?;

            for v in verses {
                v.verse_key.validate()?;
                let vk_str = v.verse_key.as_key_string();
                let from_ayah = v.from_ayah.unwrap_or(v.verse_key.ayah);
                let to_ayah = v.to_ayah.unwrap_or(v.verse_key.ayah);
                let group_key = v
                    .group_verse_key
                    .clone()
                    .unwrap_or_else(|| format!("{}:{from_ayah}", v.verse_key.surah));

                insert_row
                    .execute((
                        &meta.identifier,
                        &vk_str,
                        i64::from(v.verse_key.surah),
                        i64::from(v.verse_key.ayah),
                        stored_text(v, &group_key, &groups),
                        &group_key,
                        i64::from(from_ayah),
                        i64::from(to_ayah),
                    ))
                    .map_err(map_db)?;

                if !groups.contains_key(&group_key) {
                    groups.insert(group_key.clone(), v);
                    let sanitized = sanitize_tafseer_html(&v.text_html);
                    insert_fts
                        .execute((
                            &meta.identifier,
                            &group_key,
                            i64::from(v.verse_key.surah),
                            i64::from(from_ayah),
                            i64::from(to_ayah),
                            &sanitized.plain_text,
                        ))
                        .map_err(map_db)?;
                }

                inserted += 1;
            }
        }

        let dir_str = match meta.direction {
            TextDirection::Ltr => "ltr",
            TextDirection::Rtl => "rtl",
        };
        tx.execute(
            "INSERT INTO tafseer_metadata (
                identifier, name, english_name, language, direction,
                downloaded_at, verse_count, author_name
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            (
                &meta.identifier,
                &meta.name,
                &meta.english_name,
                &meta.language,
                dir_str,
                downloaded_at_ms,
                inserted as i64,
                meta.author_name.as_deref(),
            ),
        )
        .map_err(map_db)?;

        tx.commit().map_err(map_db)?;
        Ok(inserted)
    }

    /// Incrementally saves or replaces ONE surah chapter (`1..=114`) of a tafseer edition
    /// in O(chapter_size) time without rewriting other already-imported surahs.
    ///
    /// Replaces only rows matching `(meta.identifier, surah)` in `tafaseer` and `tafaseer_fts`
    /// and updates `tafseer_metadata.verse_count` incrementally in O(1) via delta arithmetic.
    ///
    /// A new edition only counts as installed once all 114 surahs have been saved, so an
    /// interrupted download stays available for download (RN's `saveTafseer` writes the whole
    /// edition or nothing). Its saved surahs stay readable.
    pub fn save_tafseer_chapter(
        &self,
        meta: &TafseerEditionMeta,
        surah: u16,
        verses: &[TafseerVerseInput],
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        if meta.identifier.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "tafseer identifier must be non-empty".to_owned(),
            });
        }
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        for v in verses {
            v.verse_key.validate()?;
            if v.verse_key.surah != surah {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "save_tafseer_chapter(surah={surah}) received verse {}",
                        v.verse_key
                    ),
                });
            }
        }

        let mut conn = lock_conn(&self.conn)?;
        let tx = conn.transaction().map_err(map_db)?;

        let surah_i = i64::from(surah);
        let old_chapter_count: i64 = tx
            .query_row(
                "SELECT COUNT(*) FROM tafaseer WHERE identifier = ?1 AND surah_number = ?2",
                (&meta.identifier, surah_i),
                |row| row.get(0),
            )
            .map_err(map_db)?;

        tx.execute(
            "DELETE FROM tafaseer WHERE identifier = ?1 AND surah_number = ?2",
            (&meta.identifier, surah_i),
        )
        .map_err(map_db)?;
        tx.execute(
            "DELETE FROM tafaseer_fts WHERE identifier = ?1 AND surah_number = ?2",
            (&meta.identifier, surah_i),
        )
        .map_err(map_db)?;

        let mut inserted = 0usize;
        let mut groups: HashMap<String, &TafseerVerseInput> = HashMap::new();
        {
            let mut insert_row = tx
                .prepare(
                    "INSERT OR REPLACE INTO tafaseer (
                        identifier, verse_key, surah_number, ayah_number,
                        text, group_verse_key, from_ayah, to_ayah
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                )
                .map_err(map_db)?;
            let mut insert_fts = tx
                .prepare(
                    "INSERT INTO tafaseer_fts (
                        identifier, group_verse_key, surah_number, from_ayah, to_ayah, plain_text
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                )
                .map_err(map_db)?;

            for v in verses {
                let vk_str = v.verse_key.as_key_string();
                let from_ayah = v.from_ayah.unwrap_or(v.verse_key.ayah);
                let to_ayah = v.to_ayah.unwrap_or(v.verse_key.ayah);
                let group_key = v
                    .group_verse_key
                    .clone()
                    .unwrap_or_else(|| format!("{}:{from_ayah}", v.verse_key.surah));

                insert_row
                    .execute((
                        &meta.identifier,
                        &vk_str,
                        surah_i,
                        i64::from(v.verse_key.ayah),
                        stored_text(v, &group_key, &groups),
                        &group_key,
                        i64::from(from_ayah),
                        i64::from(to_ayah),
                    ))
                    .map_err(map_db)?;

                if !groups.contains_key(&group_key) {
                    groups.insert(group_key.clone(), v);
                    let sanitized = sanitize_tafseer_html(&v.text_html);
                    insert_fts
                        .execute((
                            &meta.identifier,
                            &group_key,
                            surah_i,
                            i64::from(from_ayah),
                            i64::from(to_ayah),
                            &sanitized.plain_text,
                        ))
                        .map_err(map_db)?;
                }

                inserted += 1;
            }
        }

        let dir_str = match meta.direction {
            TextDirection::Ltr => "ltr",
            TextDirection::Rtl => "rtl",
        };
        let inserted_i = i64::try_from(inserted).unwrap_or(i64::MAX);
        let delta = inserted_i.saturating_sub(old_chapter_count);
        tx.execute(
            "INSERT INTO tafseer_metadata (
                identifier, name, english_name, language, direction,
                downloaded_at, verse_count, author_name, is_complete
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, 0)
             ON CONFLICT(identifier) DO UPDATE SET
                name = excluded.name,
                english_name = excluded.english_name,
                language = excluded.language,
                direction = excluded.direction,
                downloaded_at = excluded.downloaded_at,
                verse_count = MAX(0, tafseer_metadata.verse_count + ?9),
                author_name = COALESCE(excluded.author_name, tafseer_metadata.author_name)",
            (
                &meta.identifier,
                &meta.name,
                &meta.english_name,
                &meta.language,
                dir_str,
                downloaded_at_ms,
                inserted_i,
                meta.author_name.as_deref(),
                delta,
            ),
        )
        .map_err(map_db)?;

        // Progress is recorded per saved surah, not per stored row: a surah whose entries are all
        // empty upstream (edition 157, surah 114) stores no rows.
        tx.execute(
            "INSERT OR IGNORE INTO tafseer_import_progress (identifier, surah_number)
             VALUES (?1, ?2)",
            (&meta.identifier, surah_i),
        )
        .map_err(map_db)?;
        tx.execute(
            "UPDATE tafseer_metadata SET is_complete = 1
              WHERE identifier = ?1
                AND (SELECT COUNT(*) FROM tafseer_import_progress WHERE identifier = ?1) = ?2",
            (&meta.identifier, SURAH_COUNT),
        )
        .map_err(map_db)?;

        tx.commit().map_err(map_db)?;
        Ok(inserted)
    }

    /// Parses a Quran.com v4 chapter JSON payload and persists ONLY that surah incrementally
    /// via [`Self::save_tafseer_chapter`] (O(chapter_size)).
    pub fn import_quran_com_chapter_json(
        &self,
        meta: &TafseerEditionMeta,
        surah: u16,
        chapter_json: &str,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let verses = Self::parse_quran_com_chapter_json(chapter_json)?;
        self.save_tafseer_chapter(meta, surah, &verses, downloaded_at_ms)
    }

    /// Parses ALL paginated Quran.com v4 chapter JSON responses (`page=1..N`) for a single
    /// surah, links empty/null grouped verses across page boundaries, and persists the full
    /// surah atomically in a single [`Self::save_tafseer_chapter`] transaction so earlier pages
    /// are never overwritten (`M8-B1`).
    pub fn import_quran_com_chapter_pages_json(
        &self,
        meta: &TafseerEditionMeta,
        surah: u16,
        pages_json: &[&str],
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let verses = Self::parse_quran_com_chapter_pages_json(pages_json)?;
        self.save_tafseer_chapter(meta, surah, &verses, downloaded_at_ms)
    }

    /// Extracts `pagination.next_page` from a Quran.com v4 `/api/v4/tafsirs/{id}/by_chapter/{ch}`
    /// response payload (`None` on the final page or when `pagination.next_page` is `null`).
    pub fn extract_quran_com_next_page(page_json: &str) -> BayaanResult<Option<u32>> {
        let resp: RawQfTafsirResponse =
            serde_json::from_str(page_json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse Quran.com tafsir JSON: {e}"),
            })?;
        Ok(resp
            .pagination
            .and_then(|p| p.next_page)
            .filter(|&next| next > 0))
    }

    /// Lists sorted surah numbers (`1..=114`) currently persisted for `edition_id`.
    pub fn installed_chapters(&self, edition_id: &str) -> BayaanResult<Vec<u16>> {
        let conn = lock_conn(&self.conn)?;
        let mut stmt = conn
            .prepare(
                "SELECT DISTINCT surah_number
                   FROM tafaseer
                  WHERE identifier = ?1
                  ORDER BY surah_number ASC",
            )
            .map_err(map_db)?;
        let rows = stmt
            .query_map([edition_id], |row| row.get::<_, i64>(0))
            .map_err(map_db)?;
        let mut out = Vec::new();
        for r in rows {
            let s = r.map_err(map_db)?;
            if let Ok(surah) = u16::try_from(s)
                && (1..=114).contains(&surah)
            {
                out.push(surah);
            }
        }
        Ok(out)
    }

    /// Expands & imports compact grouped tafseer JSON (`[{"s":1,"f":1,"t":1,"text":"..."}]`,
    /// such as `ibn-kathir-tafseer-compact.json`) into per-verse SQLite rows.
    pub fn import_compact_json_str(
        &self,
        meta: &TafseerEditionMeta,
        json: &str,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let compact: Vec<RawCompactTafseerEntry> =
            serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse compact tafseer JSON: {e}"),
            })?;

        let mut verses = Vec::with_capacity(compact.len() * 3);
        for entry in compact {
            let group_key = format!("{}:{}", entry.s, entry.f);
            for ayah in entry.f..=entry.t {
                if let Ok(vk) = VerseKey::new(entry.s, ayah) {
                    verses.push(TafseerVerseInput {
                        verse_key: vk,
                        text_html: entry.text.clone(),
                        group_verse_key: Some(group_key.clone()),
                        from_ayah: Some(entry.f),
                        to_ayah: Some(entry.t),
                    });
                }
            }
        }

        self.save_tafseer_verses(meta, &verses, downloaded_at_ms)
    }

    /// Imports Bayaan's bundled Ibn Kathir Abridged (`"169"`) from `ibn-kathir-tafseer-compact.json`.
    pub fn import_bundled_ibn_kathir_file(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<usize> {
        let content = std::fs::read_to_string(path.as_ref()).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}': {e}", path.as_ref().display()),
        })?;
        let meta = bundled_ibn_kathir_meta();
        self.import_compact_json_str(&meta, &content, downloaded_at_ms)
    }

    /// Imports the bundled Ibn Kathir file unless this exact file is already imported, so that a
    /// text corrected in an app update reaches existing installs. Returns whether it imported;
    /// on an error the stored text is unchanged.
    pub fn import_bundled_ibn_kathir_if_changed(
        &self,
        path: impl AsRef<Path>,
        downloaded_at_ms: i64,
    ) -> BayaanResult<bool> {
        let path = path.as_ref();
        let (_, sha256) = sha256_hex_file(path)?;
        let stored: Option<String> = lock_conn(&self.conn)?
            .query_row(
                "SELECT s.sha256 FROM bundled_sources s
                   JOIN tafseer_metadata m ON m.identifier = s.identifier
                  WHERE s.identifier = ?1 AND m.is_complete = 1",
                [BUNDLED_IBN_KATHIR_ID],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_db)?;
        if stored.as_deref() == Some(sha256.as_str()) {
            return Ok(false);
        }

        self.import_bundled_ibn_kathir_file(path, downloaded_at_ms)?;
        lock_conn(&self.conn)?
            .execute(
                "INSERT OR REPLACE INTO bundled_sources (identifier, sha256) VALUES (?1, ?2)",
                [BUNDLED_IBN_KATHIR_ID, sha256.as_str()],
            )
            .map_err(map_db)?;
        Ok(true)
    }

    /// Parses a Quran.com v4 `/api/v4/tafsirs/{id}/by_chapter/{ch}` JSON response into
    /// grouped [`TafseerVerseInput`] records (handling empty/null grouped members identically
    /// to `QuranComTafsirProvider.ts`). A page that is not the last one is an error.
    pub fn parse_quran_com_chapter_json(
        chapter_json: &str,
    ) -> BayaanResult<Vec<TafseerVerseInput>> {
        Self::parse_quran_com_chapter_pages_json(&[chapter_json])
    }

    /// Parses one or more paginated Quran.com v4 `/api/v4/tafsirs/{id}/by_chapter/{ch}?page=N`
    /// JSON responses in page order into grouped [`TafseerVerseInput`] records, linking
    /// empty/null grouped members even when a commentary group spans across page boundaries.
    ///
    /// The last page must not name a next one. A surah saved without its last verses would show
    /// the commentary of an earlier verse for them.
    pub fn parse_quran_com_chapter_pages_json(
        pages_json: &[&str],
    ) -> BayaanResult<Vec<TafseerVerseInput>> {
        if pages_json.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "tafseer chapter pages_json must be non-empty".to_owned(),
            });
        }

        let mut all_items: Vec<RawQfTafsirItem> = Vec::new();
        let mut missing_page = None;
        for page_json in pages_json {
            let resp: RawQfTafsirResponse =
                serde_json::from_str(page_json).map_err(|e| BayaanError::SerializationError {
                    message: format!("failed to parse Quran.com tafsir JSON: {e}"),
                })?;
            missing_page = resp.pagination.and_then(|p| p.next_page);
            all_items.extend(resp.tafsirs);
        }
        if let Some(page) = missing_page.filter(|&next| next > 0) {
            return Err(BayaanError::InvalidArgument {
                message: format!("tafseer chapter is truncated: page {page} is missing"),
            });
        }

        let mut groups: Vec<(VerseKey, String, Vec<VerseKey>)> = Vec::new();
        for item in all_items {
            let Ok(vk) = VerseKey::parse(&item.verse_key) else {
                continue;
            };
            let text_opt = item.text.filter(|t| !t.trim().is_empty());
            if let Some(text) = text_opt {
                groups.push((vk, text, vec![vk]));
            } else if let Some(last_group) = groups.last_mut()
                && last_group.0.surah == vk.surah
            {
                last_group.2.push(vk);
            }
        }

        let mut out = Vec::new();
        for (leader_vk, html, members) in groups {
            let from_ayah = leader_vk.ayah;
            let to_ayah = members.last().map_or(leader_vk.ayah, |m| m.ayah);
            let group_key = leader_vk.as_key_string();
            for member in members {
                out.push(TafseerVerseInput {
                    verse_key: member,
                    text_html: html.clone(),
                    group_verse_key: Some(group_key.clone()),
                    from_ayah: Some(from_ayah),
                    to_ayah: Some(to_ayah),
                });
            }
        }
        Ok(out)
    }
}

#[derive(Debug, Deserialize)]
struct RawCompactTafseerEntry {
    s: u16,
    f: u16,
    t: u16,
    text: String,
}

#[derive(Debug, Deserialize)]
struct RawQfPagination {
    #[serde(default)]
    next_page: Option<u32>,
}

#[derive(Debug, Deserialize)]
struct RawQfTafsirResponse {
    /// Required: an error body has none, and must not count as an empty surah.
    tafsirs: Vec<RawQfTafsirItem>,
    #[serde(default)]
    pagination: Option<RawQfPagination>,
}

#[derive(Debug, Deserialize)]
struct RawQfTafsirItem {
    verse_key: String,
    #[serde(default)]
    text: Option<String>,
}
