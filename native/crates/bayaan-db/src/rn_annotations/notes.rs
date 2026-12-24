//! Notes: adding, editing, listing and deleting them.

use std::collections::HashSet;

use bayaan_models::BayaanResult;
use rusqlite::params;

use super::*;
use crate::sqlite::{i64_to_u32, lock_mutex, map_sqlite_err};

impl RnAnnotationsDb {
    // ── Multi-Verse Notes ───────────────────────────────────────────────────

    /// Inserts a new reflection note (supports multiple notes per verse and multi-verse anchors
    /// stored as canonical comma-separated `verse_keys`, matching `VerseAnnotationDatabaseService.ts`).
    #[allow(clippy::too_many_arguments)]
    pub fn add_note(
        &self,
        verse_key: &str,
        surah_number: u16,
        ayah_number: u16,
        content: &str,
        verse_keys: &[String],
        rewayah_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<RnNoteRecord> {
        let rewayah = canonicalize_persisted_rewayah_id(rewayah_id.unwrap_or("hafs")).to_owned();
        let id = next_unique_id("note", verse_key, now_ms);
        let keys_csv = format_rn_verse_keys(verse_keys);
        let normalized_keys = keys_csv
            .as_deref()
            .map(parse_rn_verse_keys)
            .unwrap_or_default();

        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        conn.execute(
            "INSERT INTO notes (id, verse_key, surah_number, ayah_number, content, verse_keys, created_at, updated_at, rewayah_id)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
            params![
                &id,
                verse_key,
                i64::from(surah_number),
                i64::from(ayah_number),
                content,
                keys_csv.as_deref(),
                now_ms,
                now_ms,
                &rewayah
            ],
        )
        .map_err(map_sqlite_err)?;

        Ok(RnNoteRecord {
            id,
            verse_key: verse_key.to_owned(),
            surah_number,
            ayah_number,
            content: content.to_owned(),
            verse_keys: normalized_keys,
            created_at: now_ms,
            updated_at: now_ms,
            rewayah_id: rewayah,
        })
    }

    /// Updates note text by `note_id`, bumping `updated_at`.
    pub fn update_note_by_id(
        &self,
        note_id: &str,
        content: &str,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let changed = conn
            .execute(
                "UPDATE notes SET content = ?1, updated_at = ?2 WHERE id = ?3",
                params![content, updated_at_ms, note_id],
            )
            .map_err(map_sqlite_err)?;
        Ok(changed > 0)
    }

    /// Loads one note by `note_id`.
    pub fn get_note_by_id(&self, note_id: &str) -> BayaanResult<Option<RnNoteRecord>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, content, COALESCE(verse_keys, ''), created_at, updated_at, COALESCE(rewayah_id, 'hafs')
                   FROM notes
                  WHERE id = ?1",
            )
            .map_err(map_sqlite_err)?;
        let mut list = read_rn_notes(&mut stmt, [note_id])?;
        Ok(list.pop())
    }

    /// Deletes one note by `note_id`.
    pub fn delete_note_by_id(&self, note_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let deleted = conn
            .execute("DELETE FROM notes WHERE id = ?1", [note_id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Lists all notes ordered by `updated_at DESC` (`getAllNotes`).
    pub fn list_notes(&self) -> BayaanResult<Vec<RnNoteRecord>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, content, COALESCE(verse_keys, ''), created_at, updated_at, COALESCE(rewayah_id, 'hafs')
                   FROM notes
                  ORDER BY updated_at DESC, id ASC",
            )
            .map_err(map_sqlite_err)?;
        read_rn_notes(&mut stmt, [])
    }

    /// Lists all notes anchored in `surah`, ordered by `ayah_number ASC`.
    pub fn get_notes_by_surah(&self, surah: u16) -> BayaanResult<Vec<RnNoteRecord>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, content, COALESCE(verse_keys, ''), created_at, updated_at, COALESCE(rewayah_id, 'hafs')
                   FROM notes
                  WHERE surah_number = ?1
                  ORDER BY ayah_number ASC, created_at DESC",
            )
            .map_err(map_sqlite_err)?;
        read_rn_notes(&mut stmt, [i64::from(surah)])
    }

    /// Lists all notes attached to `verse_key` (matching primary `verse_key` OR any entry in
    /// multi-verse CSV `verse_keys`), ordered by `created_at DESC`.
    pub fn get_notes_for_verse(&self, verse_key: &str) -> BayaanResult<Vec<RnNoteRecord>> {
        let like_pattern = format!("%,{verse_key},%");
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, content, COALESCE(verse_keys, ''), created_at, updated_at, COALESCE(rewayah_id, 'hafs')
                   FROM notes
                  WHERE verse_key = ?1 OR (verse_keys IS NOT NULL AND (',' || verse_keys || ',') LIKE ?2)
                  ORDER BY created_at DESC, id ASC",
            )
            .map_err(map_sqlite_err)?;
        read_rn_notes(&mut stmt, params![verse_key, like_pattern])
    }

    /// Counts all notes attached to `verse_key` (including multi-verse notes containing `verse_key`).
    pub fn get_notes_count_for_verse(&self, verse_key: &str) -> BayaanResult<u32> {
        let like_pattern = format!("%,{verse_key},%");
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let count: i64 = conn
            .query_row(
                "SELECT COUNT(*) FROM notes
                  WHERE verse_key = ?1 OR (verse_keys IS NOT NULL AND (',' || verse_keys || ',') LIKE ?2)",
                params![verse_key, like_pattern],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;
        i64_to_u32(count.max(0), "notes.count")
    }

    pub fn get_note(&self, verse_key: &str) -> BayaanResult<Option<RnNoteRecord>> {
        let like_pattern = format!("%,{verse_key},%");
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, verse_key, surah_number, ayah_number, content, COALESCE(verse_keys, ''), created_at, updated_at, COALESCE(rewayah_id, 'hafs')
                   FROM notes
                  WHERE verse_key = ?1 OR (verse_keys IS NOT NULL AND (',' || verse_keys || ',') LIKE ?2)
                  ORDER BY updated_at DESC
                  LIMIT 1",
            )
            .map_err(map_sqlite_err)?;
        let mut list = read_rn_notes(&mut stmt, params![verse_key, like_pattern])?;
        Ok(list.pop())
    }

    pub fn get_note_keys_for_surah(&self, surah: u16) -> BayaanResult<Vec<String>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT verse_key, COALESCE(verse_keys, '') FROM notes WHERE surah_number = ?1",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([i64::from(surah)], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })
            .map_err(map_sqlite_err)?;
        let mut seen = HashSet::new();
        let mut out = Vec::new();
        for r in rows {
            let (vk, keys_raw) = r.map_err(map_sqlite_err)?;
            if seen.insert(vk.clone()) {
                out.push(vk);
            }
            for k in parse_rn_verse_keys(&keys_raw) {
                if seen.insert(k.clone()) {
                    out.push(k);
                }
            }
        }
        Ok(out)
    }

    pub fn save_note(
        &self,
        verse_key: &str,
        verse_keys: &[String],
        content: &str,
        rewayah_id: &str,
    ) -> BayaanResult<()> {
        let trimmed = content.trim();
        if trimmed.is_empty() {
            return self.delete_note(verse_key);
        }
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let ts = now_ms();
        let rewayah = canonicalize_persisted_rewayah_id(rewayah_id);
        let keys_csv = if verse_keys.len() > 1 {
            format_rn_verse_keys(verse_keys)
        } else {
            None
        };
        let existing_id: Option<String> = conn
            .query_row(
                "SELECT id FROM notes WHERE verse_key = ?1 ORDER BY updated_at DESC LIMIT 1",
                [verse_key],
                |row| row.get(0),
            )
            .ok();

        if let Some(id) = existing_id {
            conn.execute(
                "UPDATE notes SET content = ?1, verse_keys = COALESCE(?2, verse_keys), updated_at = ?3 WHERE id = ?4",
                params![trimmed, keys_csv.as_deref(), ts, id],
            )
            .map_err(map_sqlite_err)?;
        } else {
            let (s, a) = parse_vk_pair(verse_key);
            let id = next_unique_id("note", verse_key, ts);
            conn.execute(
                "INSERT INTO notes (id, verse_key, surah_number, ayah_number, content, verse_keys, created_at, updated_at, rewayah_id)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)",
                params![
                    id,
                    verse_key,
                    i64::from(s),
                    i64::from(a),
                    trimmed,
                    keys_csv.as_deref(),
                    ts,
                    ts,
                    rewayah
                ],
            )
            .map_err(map_sqlite_err)?;
        }
        Ok(())
    }

    pub fn delete_note(&self, verse_key: &str) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        conn.execute("DELETE FROM notes WHERE verse_key = ?1", [verse_key])
            .map_err(map_sqlite_err)?;
        Ok(())
    }
}
