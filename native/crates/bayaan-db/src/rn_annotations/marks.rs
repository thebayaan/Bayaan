//! Bookmarks and highlights, including the atomic batch that changes both.

use std::collections::HashMap;

use bayaan_models::BayaanResult;
use rusqlite::params;

use super::*;
use crate::sqlite::{lock_mutex, map_sqlite_err};

const INSERT_BOOKMARK_SQL: &str = "INSERT OR IGNORE INTO bookmarks (id, verse_key, surah_number, ayah_number, created_at, rewayah_id)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6)";

const UPSERT_HIGHLIGHT_SQL: &str = "INSERT INTO highlights (id, verse_key, surah_number, ayah_number, color, created_at, rewayah_id)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
     ON CONFLICT(verse_key) DO UPDATE SET color = excluded.color, rewayah_id = excluded.rewayah_id";

impl RnAnnotationsDb {
    pub fn add_bookmark(
        &self,
        verse_key: &str,
        surah_number: u16,
        ayah_number: u16,
        rewayah_id: Option<&str>,
        created_at_ms: i64,
    ) -> BayaanResult<RnBookmarkRecord> {
        let rewayah = canonicalize_persisted_rewayah_id(rewayah_id.unwrap_or("hafs")).to_owned();
        let id = next_unique_id("bm", verse_key, created_at_ms);
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        conn.execute(
            INSERT_BOOKMARK_SQL,
            params![
                &id,
                verse_key,
                i64::from(surah_number),
                i64::from(ayah_number),
                created_at_ms,
                &rewayah
            ],
        )
        .map_err(map_sqlite_err)?;
        Ok(RnBookmarkRecord {
            id,
            verse_key: verse_key.to_owned(),
            surah_number,
            ayah_number,
            created_at: created_at_ms,
            rewayah_id: rewayah,
        })
    }

    /// Removes a bookmark by Hafs storage anchor `verse_key`.
    pub fn remove_bookmark(&self, verse_key: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let deleted = conn
            .execute("DELETE FROM bookmarks WHERE verse_key = ?1", [verse_key])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Returns `true` if `verse_key` is currently bookmarked.
    pub fn is_bookmarked(&self, verse_key: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare("SELECT id FROM bookmarks WHERE verse_key = ?1 LIMIT 1")
            .map_err(map_sqlite_err)?;
        let mut rows = stmt.query([verse_key]).map_err(map_sqlite_err)?;
        Ok(rows.next().map_err(map_sqlite_err)?.is_some())
    }

    /// Lists all flat bookmarks chronologically newest-first (`ORDER BY created_at DESC`).
    pub fn list_bookmarks(&self) -> BayaanResult<Vec<RnBookmarkRecord>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, created_at, COALESCE(rewayah_id, 'hafs')
                   FROM bookmarks
                  ORDER BY created_at DESC, id ASC",
            )
            .map_err(map_sqlite_err)?;
        read_rn_bookmarks(&mut stmt, [])
    }

    /// Lists flat bookmarks in `surah`, ordered by `ayah_number ASC`.
    pub fn get_bookmarks_by_surah(&self, surah: u16) -> BayaanResult<Vec<RnBookmarkRecord>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, created_at, COALESCE(rewayah_id, 'hafs')
                   FROM bookmarks
                  WHERE surah_number = ?1
                  ORDER BY ayah_number ASC, verse_key ASC",
            )
            .map_err(map_sqlite_err)?;
        read_rn_bookmarks(&mut stmt, [i64::from(surah)])
    }

    pub fn set_bookmarks(
        &self,
        verse_keys: &[String],
        bookmarked: bool,
        rewayah_id: &str,
    ) -> BayaanResult<()> {
        let mut conn = lock_mutex(&self.conn, "rn-annotations")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let ts = now_ms();
        let rewayah = canonicalize_persisted_rewayah_id(rewayah_id);
        for vk in verse_keys {
            if bookmarked {
                let (s, a) = parse_vk_pair(vk);
                let id = next_unique_id("bm", vk, ts);
                tx.execute(
                    INSERT_BOOKMARK_SQL,
                    params![id, vk, i64::from(s), i64::from(a), ts, rewayah],
                )
                .map_err(map_sqlite_err)?;
            } else {
                tx.execute("DELETE FROM bookmarks WHERE verse_key = ?1", params![vk])
                    .map_err(map_sqlite_err)?;
            }
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    // ── 5-Color Highlights ──────────────────────────────────────────────────

    /// Upserts a 5-color highlight by unique `verse_key`, updating color & `rewayah_id` in place.
    pub fn upsert_highlight(
        &self,
        verse_key: &str,
        surah_number: u16,
        ayah_number: u16,
        color: &str,
        rewayah_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<RnHighlightRecord> {
        let canonical_color = normalize_rn_highlight_color(color)?;
        let rewayah = canonicalize_persisted_rewayah_id(rewayah_id.unwrap_or("hafs")).to_owned();
        let id = next_unique_id("hl", verse_key, now_ms);
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        conn.execute(
            UPSERT_HIGHLIGHT_SQL,
            params![
                &id,
                verse_key,
                i64::from(surah_number),
                i64::from(ayah_number),
                canonical_color,
                now_ms,
                &rewayah
            ],
        )
        .map_err(map_sqlite_err)?;
        Ok(RnHighlightRecord {
            id,
            verse_key: verse_key.to_owned(),
            surah_number,
            ayah_number,
            color: canonical_color.to_owned(),
            created_at: now_ms,
            rewayah_id: rewayah,
        })
    }

    /// Removes a highlight by Hafs storage anchor `verse_key`.
    pub fn remove_highlight(&self, verse_key: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let deleted = conn
            .execute("DELETE FROM highlights WHERE verse_key = ?1", [verse_key])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn get_highlights_for_surah(&self, surah: u16) -> BayaanResult<HashMap<String, String>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare("SELECT verse_key, color FROM highlights WHERE surah_number = ?1")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([i64::from(surah)], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })
            .map_err(map_sqlite_err)?;
        let mut out = HashMap::new();
        for r in rows {
            let (vk, col) = r.map_err(map_sqlite_err)?;
            out.insert(vk, col);
        }
        Ok(out)
    }

    /// Lists full highlight records for `surah`, ordered by `ayah_number ASC`.
    pub fn get_highlights_records_for_surah(
        &self,
        surah: u16,
    ) -> BayaanResult<Vec<RnHighlightRecord>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, color, created_at, COALESCE(rewayah_id, 'hafs')
                   FROM highlights
                  WHERE surah_number = ?1
                  ORDER BY ayah_number ASC, verse_key ASC",
            )
            .map_err(map_sqlite_err)?;
        read_rn_highlights(&mut stmt, [i64::from(surah)])
    }

    /// Lists all highlight records newest-first.
    pub fn list_highlights(&self) -> BayaanResult<Vec<RnHighlightRecord>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, color, created_at, COALESCE(rewayah_id, 'hafs')
                   FROM highlights
                  ORDER BY created_at DESC, id ASC",
            )
            .map_err(map_sqlite_err)?;
        read_rn_highlights(&mut stmt, [])
    }

    pub fn set_highlights(
        &self,
        verse_keys: &[String],
        color: Option<&str>,
        rewayah_id: &str,
    ) -> BayaanResult<()> {
        let active_color = match color.map(str::trim).filter(|c| !c.is_empty()) {
            Some(c) => Some(normalize_rn_highlight_color(c)?),
            None => None,
        };
        let mut conn = lock_mutex(&self.conn, "rn-annotations")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let ts = now_ms();
        let rewayah = canonicalize_persisted_rewayah_id(rewayah_id);
        for vk in verse_keys {
            if let Some(col) = active_color {
                let (s, a) = parse_vk_pair(vk);
                let id = next_unique_id("hl", vk, ts);
                tx.execute(
                    UPSERT_HIGHLIGHT_SQL,
                    params![id, vk, i64::from(s), i64::from(a), col, ts, rewayah],
                )
                .map_err(map_sqlite_err)?;
            } else {
                tx.execute("DELETE FROM highlights WHERE verse_key = ?1", params![vk])
                    .map_err(map_sqlite_err)?;
            }
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Applies bookmark/highlight removals and inserts/upserts atomically in ONE SQLite transaction
    /// (deletes first, then inserts/upserts, carrying over `created_at` for `created_at_of` anchors
    /// read before any write — exact `VerseAnnotationDatabaseService.ts::applyAnnotationChanges` parity).
    pub fn apply_annotation_changes(
        &self,
        changes: &RnAnnotationChanges,
        now_ms: i64,
    ) -> BayaanResult<()> {
        // Validate every highlight color up front before touching SQLite.
        let mut validated_colors = Vec::with_capacity(changes.upsert_highlights.len());
        for hl in &changes.upsert_highlights {
            validated_colors.push(normalize_rn_highlight_color(&hl.color)?);
        }

        let mut conn = lock_mutex(&self.conn, "rn-annotations")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let mut carried_created_at: HashMap<String, i64> = HashMap::new();
        for hl in &changes.upsert_highlights {
            if let Some(source_key) = hl.created_at_of.as_deref()
                && !source_key.is_empty()
                && !carried_created_at.contains_key(source_key)
                && let Ok(ts) = tx.query_row(
                    "SELECT created_at FROM highlights WHERE verse_key = ?1",
                    [source_key],
                    |row| row.get::<_, i64>(0),
                )
            {
                carried_created_at.insert(source_key.to_owned(), ts);
            }
        }

        for vk in &changes.remove_bookmarks {
            tx.execute("DELETE FROM bookmarks WHERE verse_key = ?1", [vk])
                .map_err(map_sqlite_err)?;
        }
        for vk in &changes.remove_highlights {
            tx.execute("DELETE FROM highlights WHERE verse_key = ?1", [vk])
                .map_err(map_sqlite_err)?;
        }
        for bm in &changes.add_bookmarks {
            let rewayah = canonicalize_persisted_rewayah_id(&bm.rewayah_id);
            let id = next_unique_id("bm", &bm.verse_key, now_ms);
            tx.execute(
                INSERT_BOOKMARK_SQL,
                params![
                    id,
                    &bm.verse_key,
                    i64::from(bm.surah_number),
                    i64::from(bm.ayah_number),
                    now_ms,
                    rewayah
                ],
            )
            .map_err(map_sqlite_err)?;
        }
        for (hl, canonical_color) in changes.upsert_highlights.iter().zip(validated_colors) {
            let rewayah = canonicalize_persisted_rewayah_id(&hl.rewayah_id);
            let id = next_unique_id("hl", &hl.verse_key, now_ms);
            let created_at = hl
                .created_at_of
                .as_deref()
                .and_then(|k| carried_created_at.get(k).copied())
                .unwrap_or(now_ms);
            tx.execute(
                UPSERT_HIGHLIGHT_SQL,
                params![
                    id,
                    &hl.verse_key,
                    i64::from(hl.surah_number),
                    i64::from(hl.ayah_number),
                    canonical_color,
                    created_at,
                    rewayah
                ],
            )
            .map_err(map_sqlite_err)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }
}
