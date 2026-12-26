//! Bookmarks, verse notes and verse highlights: their [`UserDb`] methods and row readers.

use super::UserDb;
use crate::sqlite::{i64_to_u16, lock_mutex, map_sqlite_err};
use crate::user_v2::{NOTE_COVERS_VERSE, single_whole_verse_highlight, split_verse_range_tag};
use bayaan_models::{BayaanError, BayaanResult, Bookmark, VerseHighlight, VerseKey, VerseNote};
use rusqlite::OptionalExtension;

impl UserDb {
    // ── Bookmarks ───────────────────────────────────────────────────────────

    /// Inserts or updates a bookmark (unique per `verse_key`).
    pub fn add_bookmark(&self, bookmark: &Bookmark) -> BayaanResult<()> {
        bookmark.verse_key.validate()?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO bookmarks (
                id, verse_key, surah_number, ayah_number,
                page_number, folder_id, label, created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
             ON CONFLICT(verse_key) DO UPDATE SET
                page_number = excluded.page_number,
                folder_id = excluded.folder_id,
                label = excluded.label,
                updated_at_ms = excluded.updated_at_ms",
            (
                &bookmark.id,
                bookmark.verse_key.as_key_string(),
                i64::from(bookmark.verse_key.surah),
                i64::from(bookmark.verse_key.ayah),
                bookmark.page_number.map(i64::from),
                bookmark.folder_id.as_deref(),
                bookmark.label.as_deref(),
                bookmark.created_at_ms,
                bookmark.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Removes a bookmark by [`VerseKey`]. Returns `true` if a row was deleted.
    pub fn remove_bookmark(&self, verse_key: VerseKey) -> BayaanResult<bool> {
        verse_key.validate()?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM bookmarks WHERE verse_key = ?1",
                [verse_key.as_key_string()],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Removes a bookmark by its `id`. Returns `true` if a row was deleted.
    pub fn remove_bookmark_by_id(&self, id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM bookmarks WHERE id = ?1", [id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Returns `true` if `verse_key` is bookmarked.
    pub fn is_bookmarked(&self, verse_key: VerseKey) -> BayaanResult<bool> {
        verse_key.validate()?;
        self.with_read_conn(|conn| {
            let found: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM bookmarks WHERE verse_key = ?1 LIMIT 1",
                    [verse_key.as_key_string()],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            Ok(found.is_some())
        })
    }

    /// Lists all bookmarks as a strict flat chronological list ordered by `created_at_ms DESC`.
    ///
    /// Never queries `folder_id` — bookmark folders do not exist in `origin/develop`.
    pub fn list_bookmarks(&self) -> BayaanResult<Vec<Bookmark>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, page_number, label,
                            created_at_ms, updated_at_ms
                       FROM bookmarks
                      ORDER BY created_at_ms DESC, id",
                )
                .map_err(map_sqlite_err)?;
            read_bookmarks(&mut stmt, [])
        })
    }

    /// Lists flat bookmarks in a single surah, ordered by `ayah_number ASC`.
    ///
    /// Never queries `folder_id` — bookmark folders do not exist in `origin/develop`.
    pub fn bookmarks_for_surah(&self, surah: u16) -> BayaanResult<Vec<Bookmark>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, page_number, label,
                            created_at_ms, updated_at_ms
                       FROM bookmarks
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            read_bookmarks(&mut stmt, [i64::from(surah)])
        })
    }

    // ── Verse Notes ─────────────────────────────────────────────────────────

    /// Inserts a reflection note, or edits the one with `note.id`.
    ///
    /// An edit changes the body (and the tags, when any are given) but never the verses the note
    /// is attached to, as RN `updateNote`: the caller may have opened it from any verse in its range.
    /// A `verse_keys:S:A,S:A,...` tag on a new note is stored as its verse range.
    pub fn upsert_note(&self, note: &VerseNote) -> BayaanResult<()> {
        note.verse_key.validate()?;
        let (verse_keys, tags) = match split_verse_range_tag(&note.tags) {
            Some((keys, rest)) => (Some(keys), rest),
            None => (None, note.tags.clone()),
        };
        let tags_json =
            serde_json::to_string(&tags).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize note tags: {e}"),
            })?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO verse_notes (
                id, verse_key, surah_number, ayah_number, body, tags_json,
                created_at_ms, updated_at_ms, verse_keys
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9)
             ON CONFLICT(id) DO UPDATE SET
                body = excluded.body,
                tags_json = CASE WHEN excluded.tags_json = '[]'
                                 THEN verse_notes.tags_json ELSE excluded.tags_json END,
                updated_at_ms = excluded.updated_at_ms",
            (
                &note.id,
                note.verse_key.as_key_string(),
                i64::from(note.verse_key.surah),
                i64::from(note.verse_key.ayah),
                &note.body,
                tags_json,
                note.created_at_ms,
                note.updated_at_ms,
                verse_keys,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Deletes a note by `id`. Returns `true` if a row was deleted.
    pub fn delete_note(&self, id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM verse_notes WHERE id = ?1", [id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Retrieves a single note by `id`.
    pub fn get_note(&self, id: &str) -> BayaanResult<Option<VerseNote>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, body, tags_json, created_at_ms, updated_at_ms
                       FROM verse_notes
                      WHERE id = ?1",
                )
                .map_err(map_sqlite_err)?;
            let mut notes = read_notes(&mut stmt, [id])?;
            Ok(notes.pop())
        })
    }

    /// Lists all notes attached to `verse_key`, ordered by `updated_at_ms DESC`: notes on the verse
    /// or on a part of it (`"S:A:W"`), and multi-verse notes whose `verse_keys` cover it.
    pub fn notes_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<VerseNote>> {
        verse_key.validate()?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "SELECT id, surah_number, ayah_number, body, tags_json, created_at_ms, updated_at_ms
                       FROM verse_notes
                      WHERE {NOTE_COVERS_VERSE}
                      ORDER BY updated_at_ms DESC, id"
                ))
                .map_err(map_sqlite_err)?;
            read_notes(&mut stmt, (verse_key.surah, verse_key.ayah))
        })
    }

    /// Lists all notes ordered by `updated_at_ms DESC`.
    pub fn list_notes(&self) -> BayaanResult<Vec<VerseNote>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, body, tags_json, created_at_ms, updated_at_ms
                       FROM verse_notes
                      ORDER BY updated_at_ms DESC, id",
                )
                .map_err(map_sqlite_err)?;
            read_notes(&mut stmt, [])
        })
    }

    // ── Verse Highlights ────────────────────────────────────────────────────

    /// Saves a highlight, with optional `page_number`, and returns the row as stored.
    ///
    /// A verse has one whole-verse highlight (RN: `verse_key` is UNIQUE), so saving one recolours
    /// the row the verse already has, whatever its id. Word-range highlights are keyed by `id`.
    pub fn upsert_highlight(
        &self,
        highlight: &VerseHighlight,
        page_number: Option<u16>,
    ) -> BayaanResult<VerseHighlight> {
        highlight.verse_key.validate()?;
        let anchor = highlight.verse_key.as_key_string();
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let existing = if highlight.word_from.is_none() && highlight.word_to.is_none() {
            single_whole_verse_highlight(&tx, &anchor)?
        } else {
            None
        };
        let mut saved = highlight.clone();
        if let Some((id, created_at_ms)) = existing {
            tx.execute(
                "UPDATE verse_highlights
                    SET color_hex = ?1,
                        page_number = COALESCE(?2, page_number),
                        updated_at_ms = ?3
                  WHERE id = ?4",
                (
                    &highlight.color_hex,
                    page_number.map(i64::from),
                    highlight.updated_at_ms,
                    &id,
                ),
            )
            .map_err(map_sqlite_err)?;
            saved.id = id;
            saved.created_at_ms = created_at_ms;
        } else {
            tx.execute(
                "INSERT INTO verse_highlights (
                    id, verse_key, surah_number, ayah_number, page_number,
                    word_from, word_to, color_hex, created_at_ms, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
                 ON CONFLICT(id) DO UPDATE SET
                    verse_key = excluded.verse_key,
                    surah_number = excluded.surah_number,
                    ayah_number = excluded.ayah_number,
                    page_number = COALESCE(excluded.page_number, verse_highlights.page_number),
                    word_from = excluded.word_from,
                    word_to = excluded.word_to,
                    color_hex = excluded.color_hex,
                    updated_at_ms = excluded.updated_at_ms",
                (
                    &highlight.id,
                    &anchor,
                    i64::from(highlight.verse_key.surah),
                    i64::from(highlight.verse_key.ayah),
                    page_number.map(i64::from),
                    highlight.word_from.map(i64::from),
                    highlight.word_to.map(i64::from),
                    &highlight.color_hex,
                    highlight.created_at_ms,
                    highlight.updated_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(saved)
    }

    /// Deletes a highlight by `id`. Returns `true` if a row was deleted.
    pub fn delete_highlight(&self, id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM verse_highlights WHERE id = ?1", [id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Deletes the whole-verse highlights of `verse_key`. Returns count deleted.
    ///
    /// A highlight on a part of the verse (`"S:A:W"`) stays: in another rewayah it belongs to a
    /// different verse. Remove those by their anchor.
    pub fn delete_highlights_for_verse(&self, verse_key: VerseKey) -> BayaanResult<usize> {
        verse_key.validate()?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "DELETE FROM verse_highlights WHERE verse_key = ?1",
            [verse_key.as_key_string()],
        )
        .map_err(map_sqlite_err)
    }

    /// Lists highlights on a single verse or on a part of it (`"S:A:W"`).
    pub fn highlights_for_verse(&self, verse_key: VerseKey) -> BayaanResult<Vec<VerseHighlight>> {
        verse_key.validate()?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, word_from, word_to, color_hex,
                            created_at_ms, updated_at_ms
                       FROM verse_highlights
                      WHERE surah_number = ?1 AND ayah_number = ?2
                      ORDER BY word_from ASC, created_at_ms ASC",
                )
                .map_err(map_sqlite_err)?;
            read_highlights(&mut stmt, (verse_key.surah, verse_key.ayah))
        })
    }

    /// Lists all highlights in `surah` (1..=114), ordered by ayah then word span.
    pub fn highlights_for_surah(&self, surah: u16) -> BayaanResult<Vec<VerseHighlight>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, word_from, word_to, color_hex,
                            created_at_ms, updated_at_ms
                       FROM verse_highlights
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC, word_from ASC, id",
                )
                .map_err(map_sqlite_err)?;
            read_highlights(&mut stmt, [i64::from(surah)])
        })
    }

    /// Lists all highlights recorded on mushaf `page_number`.
    pub fn highlights_for_page(&self, page_number: u16) -> BayaanResult<Vec<VerseHighlight>> {
        if page_number == 0 {
            return Err(BayaanError::InvalidArgument {
                message: "page_number must be >= 1".to_owned(),
            });
        }
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, word_from, word_to, color_hex,
                            created_at_ms, updated_at_ms
                       FROM verse_highlights
                      WHERE page_number = ?1
                      ORDER BY surah_number ASC, ayah_number ASC, word_from ASC, id",
                )
                .map_err(map_sqlite_err)?;
            read_highlights(&mut stmt, [i64::from(page_number)])
        })
    }

    /// Lists all highlights ordered by `updated_at_ms DESC`.
    pub fn list_highlights(&self) -> BayaanResult<Vec<VerseHighlight>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, surah_number, ayah_number, word_from, word_to, color_hex,
                            created_at_ms, updated_at_ms
                       FROM verse_highlights
                      ORDER BY updated_at_ms DESC, id",
                )
                .map_err(map_sqlite_err)?;
            read_highlights(&mut stmt, [])
        })
    }
}

pub(crate) fn read_notes_pub<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<VerseNote>> {
    read_notes(stmt, params)
}

pub(crate) fn read_highlights_pub<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<VerseHighlight>> {
    read_highlights(stmt, params)
}

// ── Row Readers ─────────────────────────────────────────────────────────────

fn read_bookmarks<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<Bookmark>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, i64>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, Option<String>>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, surah_i, ayah_i, page_opt, label, created_at_ms, updated_at_ms) =
            row.map_err(map_sqlite_err)?;
        let verse_key = VerseKey::new(
            i64_to_u16(surah_i, "bookmarks.surah_number")?,
            i64_to_u16(ayah_i, "bookmarks.ayah_number")?,
        )?;
        let page_number = page_opt
            .map(|p| i64_to_u16(p, "bookmarks.page_number"))
            .transpose()?;
        out.push(Bookmark {
            id,
            verse_key,
            page_number,
            // Bookmarks are strictly flat (zero bookmark folders in origin/develop).
            folder_id: None,
            label,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

fn read_notes<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<VerseNote>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, i64>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, String>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, surah_i, ayah_i, body, tags_json, created_at_ms, updated_at_ms) =
            row.map_err(map_sqlite_err)?;
        let verse_key = VerseKey::new(
            i64_to_u16(surah_i, "verse_notes.surah_number")?,
            i64_to_u16(ayah_i, "verse_notes.ayah_number")?,
        )?;
        let tags: Vec<String> = serde_json::from_str(&tags_json).unwrap_or_default();
        out.push(VerseNote {
            id,
            verse_key,
            body,
            tags,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

fn read_highlights<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<VerseHighlight>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, i64>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, Option<i64>>(3)?,
                row.get::<_, Option<i64>>(4)?,
                row.get::<_, String>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, i64>(7)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, surah_i, ayah_i, wf_opt, wt_opt, color_hex, created_at_ms, updated_at_ms) =
            row.map_err(map_sqlite_err)?;
        let verse_key = VerseKey::new(
            i64_to_u16(surah_i, "verse_highlights.surah_number")?,
            i64_to_u16(ayah_i, "verse_highlights.ayah_number")?,
        )?;
        let word_from = wf_opt
            .map(|w| i64_to_u16(w, "verse_highlights.word_from"))
            .transpose()?;
        let word_to = wt_opt
            .map(|w| i64_to_u16(w, "verse_highlights.word_to"))
            .transpose()?;
        out.push(VerseHighlight {
            id,
            verse_key,
            word_from,
            word_to,
            color_hex,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}
