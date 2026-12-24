//! Strict flat bookmarks anchored to a Hafs verse key.

use super::annotations::parse_rewayah_or_hafs;
use super::validate_hafs_anchor;
use crate::sqlite::{i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult, RewayahId, VerseKey};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

// ── Strict Flat Bookmarks, Multi-Verse Notes & Atomic Annotation Batches ────

/// Production M7 flat bookmark model (ZERO `folder_id` — strictly flat chronological list
/// matching `origin/develop` `VerseBookmark` in `types/verse-annotations.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FlatBookmark {
    pub id: String,
    /// Hafs storage anchor (`"S:A"` or `"S:A:W"` when a non-Hafs rewayah splits a Hafs verse).
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl UserDb {
    // ── Production M7 Strict Flat Bookmarks, 5-Color Highlights & Multi-Verse Notes ──

    /// Idempotently adds a strict flat bookmark (`INSERT OR IGNORE`, ALWAYS `folder_id = NULL`,
    /// supports `"S:A"` and `"S:A:W"` Hafs storage anchors and `RewayahId`).
    ///
    /// Returns `true` if newly inserted, `false` if `verse_key` was already bookmarked.
    pub fn add_flat_bookmark(&self, bookmark: &FlatBookmark) -> BayaanResult<bool> {
        if bookmark.id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "bookmark id must be non-empty".to_owned(),
            });
        }
        let (surah, ayah, _) = validate_hafs_anchor(&bookmark.verse_key)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let inserted = conn
            .execute(
                "INSERT OR IGNORE INTO bookmarks (
                    id, verse_key, surah_number, ayah_number,
                    page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, ?6, ?7, ?8, ?9)",
                (
                    &bookmark.id,
                    bookmark.verse_key.trim(),
                    i64::from(surah),
                    i64::from(ayah),
                    bookmark.page_number.map(i64::from),
                    bookmark.label.as_deref(),
                    bookmark.rewayah_id.canonical_slug(),
                    bookmark.created_at_ms,
                    bookmark.updated_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(inserted > 0)
    }

    /// Removes a flat bookmark by Hafs storage anchor (`"S:A"` or `"S:A:W"`).
    pub fn remove_flat_bookmark(&self, verse_key: &str) -> BayaanResult<bool> {
        let _ = validate_hafs_anchor(verse_key)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM bookmarks WHERE verse_key = ?1",
                [verse_key.trim()],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Returns `true` if Hafs storage anchor `verse_key` (`"S:A"` or `"S:A:W"`) is bookmarked.
    pub fn is_flat_bookmarked(&self, verse_key: &str) -> BayaanResult<bool> {
        let _ = validate_hafs_anchor(verse_key)?;
        self.with_read_conn(|conn| {
            let found: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM bookmarks WHERE verse_key = ?1 LIMIT 1",
                    [verse_key.trim()],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            Ok(found.is_some())
        })
    }

    /// Lists all flat bookmarks chronologically newest-first (`ORDER BY created_at_ms DESC, id`).
    /// Zero `folder_id` columns read or exposed.
    pub fn list_flat_bookmarks(&self) -> BayaanResult<Vec<FlatBookmark>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, page_number, label,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM bookmarks
                      ORDER BY created_at_ms DESC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            read_flat_bookmarks(&mut stmt, [])
        })
    }

    /// Lists all flat bookmarks in `surah`, ordered ascending by ayah then anchor key.
    pub fn flat_bookmarks_for_surah(&self, surah: u16) -> BayaanResult<Vec<FlatBookmark>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, verse_key, surah_number, ayah_number, page_number, label,
                            COALESCE(rewayah_id, 'hafs'), created_at_ms, updated_at_ms
                       FROM bookmarks
                      WHERE surah_number = ?1
                      ORDER BY ayah_number ASC, verse_key ASC",
                )
                .map_err(map_sqlite_err)?;
            read_flat_bookmarks(&mut stmt, [i64::from(surah)])
        })
    }

    /// Returns total count of saved flat bookmarks.
    pub fn count_bookmarks(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM bookmarks", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "bookmarks.count")
        })
    }
}

fn read_flat_bookmarks<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<FlatBookmark>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, Option<i64>>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, String>(6)?,
                row.get::<_, i64>(7)?,
                row.get::<_, i64>(8)?,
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
            page_opt,
            label,
            rewayah_str,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let page_number = page_opt
            .map(|p| i64_to_u16(p, "bookmarks.page_number"))
            .transpose()?;
        out.push(FlatBookmark {
            id,
            verse_key,
            surah_number: i64_to_u16(surah_i.max(1), "bookmarks.surah_number")?,
            ayah_number: i64_to_u16(ayah_i.max(1), "bookmarks.ayah_number")?,
            page_number,
            label,
            rewayah_id: parse_rewayah_or_hafs(&rewayah_str),
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}
