//! [`RnAnnotationsDb`]: opening `verse-annotations.db`, its schema and the legacy `notes` rebuild.

use std::path::Path;
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, OpenFlags, params};

use super::*;
use crate::sqlite::{lock_mutex, map_sqlite_err, table_exists};

const NOTES_BASE_COLUMNS: [&str; 7] = [
    "id",
    "verse_key",
    "surah_number",
    "ayah_number",
    "content",
    "created_at",
    "updated_at",
];

fn quote_sql_identifier(name: &str) -> String {
    format!("\"{}\"", name.replace('"', "\"\""))
}

/// Cleans up leftover empty `notes_new` table from interrupted earlier schema rebuilds
/// (`VerseAnnotationDatabaseService.ts::dropEmptyNotesOrphan`). Leaves non-empty tables untouched.
fn drop_empty_notes_orphan(conn: &Connection) -> BayaanResult<()> {
    if !table_exists(conn, "notes_new")? || !table_exists(conn, "notes")? {
        return Ok(());
    }
    let count: i64 = conn
        .query_row("SELECT COUNT(*) FROM notes_new", [], |row| row.get(0))
        .map_err(map_sqlite_err)?;
    if count == 0 {
        conn.execute_batch("DROP TABLE notes_new;")
            .map_err(map_sqlite_err)?;
    }
    Ok(())
}

/// True only for a real `UNIQUE` constraint on `notes.verse_key` (`origin = 'u'` and `unique = 1`).
fn has_notes_verse_key_unique_constraint(conn: &Connection) -> BayaanResult<bool> {
    let mut stmt = conn
        .prepare("SELECT name, \"unique\", origin FROM pragma_index_list('notes')")
        .map_err(map_sqlite_err)?;
    let indexes: Vec<(String, i64, String)> = stmt
        .query_map([], |row| Ok((row.get(0)?, row.get(1)?, row.get(2)?)))
        .map_err(map_sqlite_err)?
        .collect::<Result<Vec<_>, _>>()
        .map_err(map_sqlite_err)?;

    for (name, unique, origin) in indexes {
        if origin != "u" || unique != 1 {
            continue;
        }
        let mut info_stmt = conn
            .prepare("SELECT name FROM pragma_index_info(?1)")
            .map_err(map_sqlite_err)?;
        let cols: Vec<Option<String>> = info_stmt
            .query_map([&name], |row| row.get(0))
            .map_err(map_sqlite_err)?
            .collect::<Result<Vec<_>, _>>()
            .map_err(map_sqlite_err)?;
        if cols.iter().any(|c| c.as_deref() == Some("verse_key")) {
            return Ok(true);
        }
    }
    Ok(false)
}

/// Rebuilds legacy `notes` table that had `UNIQUE(verse_key)` so multiple notes per verse are
/// permitted (`VerseAnnotationDatabaseService.ts::dropNotesUniqueConstraint`).
fn drop_notes_unique_constraint(conn: &mut Connection) -> BayaanResult<()> {
    if !has_notes_verse_key_unique_constraint(conn)? {
        return Ok(());
    }
    let extras: Vec<(String, String)> = {
        let mut stmt = conn
            .prepare("SELECT name, type FROM pragma_table_info('notes')")
            .map_err(map_sqlite_err)?;
        let rows: Vec<(String, String)> = stmt
            .query_map([], |row| Ok((row.get(0)?, row.get(1)?)))
            .map_err(map_sqlite_err)?
            .collect::<Result<Vec<_>, _>>()
            .map_err(map_sqlite_err)?;
        rows.into_iter()
            .filter(|(name, _)| !NOTES_BASE_COLUMNS.contains(&name.as_str()))
            .collect()
    };

    let mut all_cols: Vec<String> = NOTES_BASE_COLUMNS
        .iter()
        .map(|c| quote_sql_identifier(c))
        .collect();
    let mut extra_defs = String::new();
    for (name, col_type) in &extras {
        all_cols.push(quote_sql_identifier(name));
        let safe_type = if col_type.trim().is_empty() {
            "TEXT"
        } else {
            col_type.as_str()
        };
        extra_defs.push_str(&format!(
            ",\n          {} {safe_type}",
            quote_sql_identifier(name)
        ));
    }
    let col_list = all_cols.join(", ");

    let tx = conn.transaction().map_err(map_sqlite_err)?;
    tx.execute_batch(&format!(
        "DROP TABLE IF EXISTS notes_rebuild;
         CREATE TABLE notes_rebuild (
             id TEXT PRIMARY KEY NOT NULL,
             verse_key TEXT NOT NULL,
             surah_number INTEGER NOT NULL,
             ayah_number INTEGER NOT NULL,
             content TEXT NOT NULL,
             created_at INTEGER NOT NULL,
             updated_at INTEGER NOT NULL{extra_defs}
         );
         INSERT INTO notes_rebuild ({col_list}) SELECT {col_list} FROM notes;
         DROP TABLE notes;
         ALTER TABLE notes_rebuild RENAME TO notes;"
    ))
    .map_err(map_sqlite_err)?;
    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

/// Thread-safe Rust WAL SQLite store operating directly on `Documents/SQLite/verse-annotations.db`.
///
/// Strictly contains ONLY the 3 canonical tables (`bookmarks`, `notes`, `highlights`) —
/// ZERO bookmark folders or `folder_id` columns (`no_bookmark_folders_invariant`).
pub struct RnAnnotationsDb {
    pub(super) conn: Mutex<Connection>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<RnAnnotationsDb>();
};

impl RnAnnotationsDb {
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let p = path.as_ref();
        if let Some(parent) = p.parent()
            && !parent.as_os_str().is_empty()
        {
            std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
                message: format!("failed to create annotations dir: {e}"),
            })?;
        }
        let conn = Connection::open_with_flags(
            p,
            OpenFlags::SQLITE_OPEN_READ_WRITE
                | OpenFlags::SQLITE_OPEN_CREATE
                | OpenFlags::SQLITE_OPEN_NO_MUTEX,
        )
        .map_err(map_sqlite_err)?;
        Self::init_connection(conn)
    }

    pub fn open_in_memory() -> BayaanResult<Self> {
        let conn = Connection::open_in_memory().map_err(map_sqlite_err)?;
        Self::init_connection(conn)
    }

    fn init_connection(mut conn: Connection) -> BayaanResult<Self> {
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             PRAGMA synchronous = NORMAL;
             PRAGMA foreign_keys = ON;
             PRAGMA busy_timeout = 5000;
             CREATE TABLE IF NOT EXISTS bookmarks (
                 id TEXT PRIMARY KEY NOT NULL,
                 verse_key TEXT NOT NULL UNIQUE,
                 surah_number INTEGER NOT NULL,
                 ayah_number INTEGER NOT NULL,
                 created_at INTEGER NOT NULL,
                 rewayah_id TEXT
             );
             CREATE TABLE IF NOT EXISTS notes (
                 id TEXT PRIMARY KEY NOT NULL,
                 verse_key TEXT NOT NULL,
                 surah_number INTEGER NOT NULL,
                 ayah_number INTEGER NOT NULL,
                 content TEXT NOT NULL,
                 verse_keys TEXT,
                 created_at INTEGER NOT NULL,
                 updated_at INTEGER NOT NULL,
                 rewayah_id TEXT
             );
             CREATE TABLE IF NOT EXISTS highlights (
                 id TEXT PRIMARY KEY NOT NULL,
                 verse_key TEXT NOT NULL UNIQUE,
                 surah_number INTEGER NOT NULL,
                 ayah_number INTEGER NOT NULL,
                 color TEXT NOT NULL,
                 created_at INTEGER NOT NULL,
                 rewayah_id TEXT
             );",
        )
        .map_err(map_sqlite_err)?;

        drop_empty_notes_orphan(&conn)?;
        drop_notes_unique_constraint(&mut conn)?;

        // Additive column migrations matching RN VerseAnnotationDatabaseService.ts
        for alter in [
            "ALTER TABLE notes ADD COLUMN verse_keys TEXT",
            "ALTER TABLE bookmarks ADD COLUMN rewayah_id TEXT",
            "ALTER TABLE notes ADD COLUMN rewayah_id TEXT",
            "ALTER TABLE highlights ADD COLUMN rewayah_id TEXT",
        ] {
            if let Err(err) = conn.execute(alter, []) {
                let msg = err.to_string().to_ascii_lowercase();
                if !msg.contains("duplicate column") {
                    return Err(map_sqlite_err(err));
                }
            }
        }

        // Backfill NULL rewayah_id -> 'hafs' and migrate pre-canonical TestFlight slugs.
        for table in RN_ANNOTATIONS_TABLES {
            conn.execute(
                &format!("UPDATE {table} SET rewayah_id = 'hafs' WHERE rewayah_id IS NULL"),
                [],
            )
            .map_err(map_sqlite_err)?;
            for (old_id, new_id) in REWAYAH_PERSISTED_ID_MIGRATIONS {
                conn.execute(
                    &format!("UPDATE {table} SET rewayah_id = ?1 WHERE rewayah_id = ?2"),
                    params![new_id, old_id],
                )
                .map_err(map_sqlite_err)?;
            }
        }

        conn.execute_batch(
            "CREATE INDEX IF NOT EXISTS idx_bookmarks_surah ON bookmarks(surah_number);
             CREATE INDEX IF NOT EXISTS idx_bookmarks_verse_key ON bookmarks(verse_key);
             CREATE INDEX IF NOT EXISTS idx_notes_surah ON notes(surah_number);
             CREATE INDEX IF NOT EXISTS idx_notes_verse_key ON notes(verse_key);
             CREATE INDEX IF NOT EXISTS idx_highlights_surah ON highlights(surah_number);
             CREATE INDEX IF NOT EXISTS idx_highlights_verse_key ON highlights(verse_key);",
        )
        .map_err(map_sqlite_err)?;

        Ok(Self {
            conn: Mutex::new(conn),
        })
    }

    /// Returns all non-internal table names in `verse-annotations.db` (strictly `bookmarks`,
    /// `highlights`, `notes` — zero bookmark folder tables).
    pub fn schema_table_names(&self) -> BayaanResult<Vec<String>> {
        let conn = lock_mutex(&self.conn, "rn-annotations")?;
        let mut stmt = conn
            .prepare(
                "SELECT name FROM sqlite_master
                  WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
                  ORDER BY name ASC",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r.map_err(map_sqlite_err)?);
        }
        Ok(out)
    }

    // ── Flat Bookmarks ──────────────────────────────────────────────────────

    /// Idempotently adds a flat bookmark (`INSERT OR IGNORE` matching `VerseAnnotationDatabaseService.ts`).
    /// Batch-fetches bookmarks, notes, and highlights for `surah`.
    pub fn get_annotations_for_surah(&self, surah: u16) -> BayaanResult<RnSurahAnnotations> {
        Ok(RnSurahAnnotations {
            bookmarks: self.get_bookmarks_by_surah(surah)?,
            notes: self.get_notes_by_surah(surah)?,
            highlights: self.get_highlights_records_for_surah(surah)?,
        })
    }
}
