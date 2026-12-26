//! Verse notes: search, per-verse counts and notes spanning several verses.

use super::annotations::parse_rewayah_or_hafs;
use super::validate_hafs_anchor;
use crate::sqlite::{i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err};
use crate::user::{UserDb, read_notes_pub};
use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseKey, VerseNote};
use serde::{Deserialize, Serialize};

/// Production M7 multi-verse note model matching `origin/develop` `VerseNote`
/// (supports multiple notes per verse, multi-verse anchor lists, and `rewayah_id`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MultiVerseNote {
    pub id: String,
    /// Primary Hafs storage anchor (`"S:A"` or `"S:A:W"`).
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub content: String,
    /// All Hafs storage anchors covered by a multi-verse note (empty for single-verse notes).
    pub verse_keys: Vec<String>,
    pub tags: Vec<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl UserDb {
    /// Lists all reflection notes in `surah` (`1..=114`), ordered by ayah ascending.
    pub fn notes_for_surah(&self, surah: u16) -> BayaanResult<Vec<VerseNote>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, ayah_number, body, tags_json, created_at_ms, updated_at_ms
                   FROM verse_notes
                  WHERE surah_number = ?1
                  ORDER BY ayah_number ASC, updated_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        read_notes_pub(&mut stmt, [i64::from(surah)])
    }

    /// Returns the number of notes that [`Self::notes_for_verse`] lists for `verse_key`.
    pub fn notes_count_for_verse(&self, verse_key: VerseKey) -> BayaanResult<u32> {
        verse_key.validate()?;
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row(
                    &format!("SELECT COUNT(*) FROM verse_notes WHERE {NOTE_COVERS_VERSE}"),
                    (verse_key.surah, verse_key.ayah),
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "verse_notes.count")
        })
    }

    /// Case-insensitive substring search across note body and tags.
    pub fn search_notes(&self, query: &str) -> BayaanResult<Vec<VerseNote>> {
        let q = query.trim();
        if q.is_empty() {
            return self.list_notes();
        }
        let pattern = format!("%{}%", q.to_lowercase());
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, ayah_number, body, tags_json, created_at_ms, updated_at_ms
                   FROM verse_notes
                  WHERE LOWER(body) LIKE ?1 OR LOWER(tags_json) LIKE ?1
                  ORDER BY updated_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        read_notes_pub(&mut stmt, [pattern])
    }

    /// Inserts or updates a [`MultiVerseNote`] (supports multiple notes per verse, multi-verse
    /// comma-separated `verse_keys`, and `rewayah_id`).
    pub fn add_multi_verse_note(&self, note: &MultiVerseNote) -> BayaanResult<()> {
        if note.id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "note id must be non-empty".to_owned(),
            });
        }
        let (surah, ayah, _) = validate_hafs_anchor(&note.verse_key)?;
        let mut cleaned_keys = Vec::with_capacity(note.verse_keys.len());
        for vk in &note.verse_keys {
            let trimmed = vk.trim();
            if trimmed.is_empty() {
                continue;
            }
            let _ = validate_hafs_anchor(trimmed)?;
            cleaned_keys.push(trimmed.to_owned());
        }
        let verse_keys_csv = if cleaned_keys.is_empty() {
            None
        } else {
            Some(cleaned_keys.join(","))
        };
        let tags_json =
            serde_json::to_string(&note.tags).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize note tags: {e}"),
            })?;

        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO verse_notes (
                id, verse_key, surah_number, ayah_number, body, tags_json,
                verse_keys, rewayah_id, created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)
             ON CONFLICT(id) DO UPDATE SET
                verse_key = excluded.verse_key,
                surah_number = excluded.surah_number,
                ayah_number = excluded.ayah_number,
                body = excluded.body,
                tags_json = excluded.tags_json,
                verse_keys = excluded.verse_keys,
                rewayah_id = excluded.rewayah_id,
                updated_at_ms = excluded.updated_at_ms",
            (
                &note.id,
                note.verse_key.trim(),
                i64::from(surah),
                i64::from(ayah),
                &note.content,
                tags_json,
                verse_keys_csv.as_deref(),
                note.rewayah_id.canonical_slug(),
                note.created_at_ms,
                note.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Updates the body text of an existing note by `note_id`, bumping `updated_at_ms`.
    pub fn update_note_content(
        &self,
        note_id: &str,
        content: &str,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE verse_notes SET body = ?1, updated_at_ms = ?2 WHERE id = ?3",
                (content, updated_at_ms, note_id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Loads one [`MultiVerseNote`] by `note_id`.
    pub fn get_multi_verse_note(&self, note_id: &str) -> BayaanResult<Option<MultiVerseNote>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!("{MULTI_VERSE_NOTE_SELECT} WHERE id = ?1"))
                .map_err(map_sqlite_err)?;
            let mut list = read_multi_verse_notes(&mut stmt, [note_id])?;
            Ok(list.pop())
        })
    }

    /// Lists all [`MultiVerseNote`] rows ordered by `updated_at_ms DESC, id ASC`.
    pub fn list_multi_verse_notes(&self) -> BayaanResult<Vec<MultiVerseNote>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{MULTI_VERSE_NOTE_SELECT} ORDER BY updated_at_ms DESC, id ASC"
                ))
                .map_err(map_sqlite_err)?;
            read_multi_verse_notes(&mut stmt, [])
        })
    }

    /// Lists all notes covering Hafs storage anchor `verse_key` (matching either primary
    /// `verse_key` or multi-verse CSV `verse_keys`), ordered by `created_at_ms DESC, id ASC`.
    pub fn multi_verse_notes_for_verse(
        &self,
        verse_key: &str,
    ) -> BayaanResult<Vec<MultiVerseNote>> {
        let _ = validate_hafs_anchor(verse_key)?;
        let anchor = verse_key.trim();
        let like_pattern = format!("%,{anchor},%");
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{MULTI_VERSE_NOTE_SELECT}
                      WHERE verse_key = ?1
                         OR (verse_keys IS NOT NULL AND (',' || verse_keys || ',') LIKE ?2)
                      ORDER BY created_at_ms DESC, id ASC"
                ))
                .map_err(map_sqlite_err)?;
            read_multi_verse_notes(&mut stmt, (anchor, &like_pattern))
        })
    }

    /// Counts all notes covering Hafs storage anchor `verse_key` (primary or multi-verse CSV).
    pub fn multi_verse_notes_count_for_verse(&self, verse_key: &str) -> BayaanResult<u32> {
        let _ = validate_hafs_anchor(verse_key)?;
        let anchor = verse_key.trim();
        let like_pattern = format!("%,{anchor},%");
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row(
                    "SELECT COUNT(*) FROM verse_notes
                      WHERE verse_key = ?1
                         OR (verse_keys IS NOT NULL AND (',' || verse_keys || ',') LIKE ?2)",
                    (anchor, &like_pattern),
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "verse_notes.count")
        })
    }

    /// Lists all [`MultiVerseNote`] rows anchored in `surah`, ordered by `ayah_number ASC`.
    pub fn multi_verse_notes_for_surah(&self, surah: u16) -> BayaanResult<Vec<MultiVerseNote>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{MULTI_VERSE_NOTE_SELECT}
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC, created_at_ms DESC, id ASC"
                ))
                .map_err(map_sqlite_err)?;
            read_multi_verse_notes(&mut stmt, [i64::from(surah)])
        })
    }

    /// Returns total count of saved reflection notes.
    pub fn count_notes(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM verse_notes", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "verse_notes.count")
        })
    }
}

const MULTI_VERSE_NOTE_SELECT: &str = "SELECT id, verse_key, surah_number, ayah_number, body,
    COALESCE(verse_keys, ''), tags_json, COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
    FROM verse_notes";

fn parse_verse_keys_csv(raw: &str) -> Vec<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    trimmed
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

fn read_multi_verse_notes<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<MultiVerseNote>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, String>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, String>(7)?,
                row.get::<_, i64>(8)?,
                row.get::<_, i64>(9)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            verse_key,
            surah_i,
            ayah_i,
            content,
            verse_keys_raw,
            tags_json,
            rewayah_str,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let tags: Vec<String> = serde_json::from_str(&tags_json).unwrap_or_default();
        out.push(MultiVerseNote {
            id,
            verse_key,
            surah_number: i64_to_u16(surah_i.max(1), "verse_notes.surah_number")?,
            ayah_number: i64_to_u16(ayah_i.max(1), "verse_notes.ayah_number")?,
            content,
            verse_keys: parse_verse_keys_csv(&verse_keys_raw),
            tags,
            rewayah_id: parse_rewayah_or_hafs(&rewayah_str),
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}

/// SQL condition on `verse_notes` for a note that covers verse `?1:?2` or a part of it.
pub(crate) const NOTE_COVERS_VERSE: &str = "((surah_number = ?1 AND ayah_number = ?2)
    OR (',' || verse_keys || ',') LIKE '%,' || ?1 || ':' || ?2 || ',%'
    OR (',' || verse_keys || ',') LIKE '%,' || ?1 || ':' || ?2 || ':%')";

/// Splits a `verse_keys:S:A,S:A,...` tag off `tags`: the range as stored in `verse_notes.verse_keys`
/// and the other tags. `None` if there is no such tag or one of its keys is invalid.
pub(crate) fn split_verse_range_tag(tags: &[String]) -> Option<(String, Vec<String>)> {
    let at = tags.iter().position(|t| t.starts_with("verse_keys:"))?;
    let keys: Vec<&str> = tags[at]
        .strip_prefix("verse_keys:")?
        .split(',')
        .map(str::trim)
        .collect();
    if keys.iter().any(|key| validate_hafs_anchor(key).is_err()) {
        return None;
    }
    let mut rest = tags.to_vec();
    rest.remove(at);
    Some((keys.join(","), rest))
}
