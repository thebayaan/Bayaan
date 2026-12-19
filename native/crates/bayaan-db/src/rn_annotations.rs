//! Pure-Rust `rusqlite` persistence for Bayaan RN's live `verse-annotations.db`
//! plus read-only helpers for RN's live downloaded `translations.db`, `tafaseer.db`,
//! and `timestamps_v5.db` in `Documents/SQLite/`.
//!
//! Ensures Rust owns 100% of SQLite I/O (zero C `sqlite3` in Swift or Kotlin) while
//! remaining byte-for-byte schema-compatible with existing RN user databases.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, OpenFlags, params};
use serde::{Deserialize, Serialize};

use crate::sqlite::{
    i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err, open_read_only,
    table_exists,
};

/// The strictly 3 tables permitted in `verse-annotations.db` (ZERO bookmark folders!).
pub const RN_ANNOTATIONS_TABLES: [&str; 3] = ["bookmarks", "notes", "highlights"];

/// The 5 canonical user highlight colors matching `types/verse-annotations.ts`.
pub const RN_HIGHLIGHT_COLORS: [&str; 5] = ["yellow", "green", "blue", "orange", "purple"];

/// Persistent teal tint for bookmarked verses (`types/verse-annotations.ts::BOOKMARK_HIGHLIGHT_COLOR`).
pub const RN_BOOKMARK_TINT_RGBA: &str = "rgba(64, 190, 190, 0.34)";

/// All 20 canonical `RewayahId` slugs matching `services/rewayah/RewayahIdentity.ts::ALL_REWAYAH_IDS`.
pub const ALL_CANONICAL_REWAYAH_SLUGS: [&str; 20] = [
    "hafs",
    "shubah",
    "al-bazzi",
    "qunbul",
    "warsh",
    "qalun",
    "al-duri-abi-amr",
    "al-susi",
    "hisham",
    "ibn-dhakwan",
    "khalaf-an-hamzah",
    "khallad",
    "al-duri-al-kisai",
    "abu-al-harith",
    "ibn-jammaz",
    "ibn-wardan",
    "rawh",
    "ruwais",
    "idris",
    "ishaq",
];

/// Pre-canonical TestFlight rewayah slug renames (`RewayahIdentity.ts::PERSISTED_ID_MIGRATIONS`).
pub const REWAYAH_PERSISTED_ID_MIGRATIONS: [(&str, &str); 6] = [
    ("shouba", "shubah"),
    ("bazzi", "al-bazzi"),
    ("qumbul", "qunbul"),
    ("qaloon", "qalun"),
    ("doori", "al-duri-abi-amr"),
    ("soosi", "al-susi"),
];

/// Normalizes any persisted rewayah slug (including the 6 pre-canonical TestFlight slugs)
/// to one of the 20 canonical `RewayahIdentity` slugs, defaulting to `"hafs"`.
pub fn canonicalize_persisted_rewayah_id(raw: &str) -> &'static str {
    let trimmed = raw.trim().to_ascii_lowercase();
    for (old_id, new_id) in REWAYAH_PERSISTED_ID_MIGRATIONS {
        if trimmed == old_id {
            return new_id;
        }
    }
    for canonical in ALL_CANONICAL_REWAYAH_SLUGS {
        if trimmed == canonical {
            return canonical;
        }
    }
    "hafs"
}

/// Validates and normalizes a highlight color token (`yellow|green|blue|orange|purple` or its
/// canonical `#RRGGBB` hex) into the canonical lowercase name persisted in `verse-annotations.db`.
pub fn normalize_rn_highlight_color(raw: &str) -> BayaanResult<&'static str> {
    match raw.trim().to_ascii_lowercase().as_str() {
        "yellow" | "#fff3b0" => Ok("yellow"),
        "green" | "#b8f0c0" => Ok("green"),
        "blue" | "#b0d4ff" => Ok("blue"),
        "orange" | "#ffd4b0" => Ok("orange"),
        "purple" | "#d4b0ff" => Ok("purple"),
        _ => Err(BayaanError::InvalidArgument {
            message: format!(
                "invalid highlight color '{raw}': expected one of yellow, green, blue, orange, purple"
            ),
        }),
    }
}

static ID_SEQ: AtomicUsize = AtomicUsize::new(1);

fn next_unique_id(prefix: &str, verse_key: &str, ts_ms: i64) -> String {
    let seq = ID_SEQ.fetch_add(1, Ordering::Relaxed);
    format!("{prefix}_{}_{ts_ms}_{seq}", verse_key.replace(':', "_"))
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| i64::try_from(d.as_millis()).unwrap_or(i64::MAX))
        .unwrap_or(0)
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnBookmarkRecord {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub created_at: i64,
    pub rewayah_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnHighlightRecord {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: String,
    pub created_at: i64,
    pub rewayah_id: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnNoteRecord {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub content: String,
    pub verse_keys: Vec<String>,
    pub created_at: i64,
    pub updated_at: i64,
    pub rewayah_id: String,
}

/// Bookmark row descriptor for [`RnAnnotationsDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnBookmarkInsert {
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub rewayah_id: String,
}

/// Highlight row descriptor for [`RnAnnotationsDb::apply_annotation_changes`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnHighlightUpsert {
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: String,
    pub rewayah_id: String,
    /// Optional existing `verse_key` whose `created_at` timestamp is carried over when creating
    /// a new row (mirrors `VerseAnnotationDatabaseService.ts::applyAnnotationChanges`).
    pub created_at_of: Option<String>,
}

/// Atomic single-transaction batch of bookmark and highlight mutations.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnAnnotationChanges {
    pub remove_bookmarks: Vec<String>,
    pub add_bookmarks: Vec<RnBookmarkInsert>,
    pub remove_highlights: Vec<String>,
    pub upsert_highlights: Vec<RnHighlightUpsert>,
}

/// Batch fetch of all annotations for a single surah (`getAnnotationsForSurah`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnSurahAnnotations {
    pub bookmarks: Vec<RnBookmarkRecord>,
    pub notes: Vec<RnNoteRecord>,
    pub highlights: Vec<RnHighlightRecord>,
}

const INSERT_BOOKMARK_SQL: &str = "INSERT OR IGNORE INTO bookmarks (id, verse_key, surah_number, ayah_number, created_at, rewayah_id)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6)";

const UPSERT_HIGHLIGHT_SQL: &str = "INSERT INTO highlights (id, verse_key, surah_number, ayah_number, color, created_at, rewayah_id)
     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
     ON CONFLICT(verse_key) DO UPDATE SET color = excluded.color, rewayah_id = excluded.rewayah_id";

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

/// Parses `notes.verse_keys` stored either in canonical `origin/develop` CSV format (`"2:1,2:2"`)
/// or defensively from legacy JSON array format (`["2:1","2:2"]`).
fn parse_rn_verse_keys(raw: &str) -> Vec<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if trimmed.starts_with('[')
        && let Ok(parsed) = serde_json::from_str::<Vec<String>>(trimmed)
    {
        return parsed
            .into_iter()
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .collect();
    }
    trimmed
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

/// Encodes `verse_keys` in canonical `origin/develop` comma-separated anchor format (`"2:1,2:2"`).
fn format_rn_verse_keys(verse_keys: &[String]) -> Option<String> {
    let cleaned: Vec<&str> = verse_keys
        .iter()
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect();
    if cleaned.is_empty() {
        None
    } else {
        Some(cleaned.join(","))
    }
}

/// Thread-safe Rust WAL SQLite store operating directly on `Documents/SQLite/verse-annotations.db`.
///
/// Strictly contains ONLY the 3 canonical tables (`bookmarks`, `notes`, `highlights`) —
/// ZERO bookmark folders or `folder_id` columns (`no_bookmark_folders_invariant`).
pub struct RnAnnotationsDb {
    conn: Mutex<Connection>,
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

    /// Batch-fetches bookmarks, notes, and highlights for `surah`.
    pub fn get_annotations_for_surah(&self, surah: u16) -> BayaanResult<RnSurahAnnotations> {
        Ok(RnSurahAnnotations {
            bookmarks: self.get_bookmarks_by_surah(surah)?,
            notes: self.get_notes_by_surah(surah)?,
            highlights: self.get_highlights_records_for_surah(surah)?,
        })
    }
}

fn read_rn_bookmarks<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<RnBookmarkRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, String>(5)?,
            ))
        })
        .map_err(map_sqlite_err)?;
    let mut out = Vec::new();
    for r in rows {
        let (id, verse_key, s, a, created_at, rewayah_id) = r.map_err(map_sqlite_err)?;
        out.push(RnBookmarkRecord {
            id,
            verse_key,
            surah_number: i64_to_u16(s.max(1), "bookmarks.surah_number")?,
            ayah_number: i64_to_u16(a.max(1), "bookmarks.ayah_number")?,
            created_at,
            rewayah_id: canonicalize_persisted_rewayah_id(&rewayah_id).to_owned(),
        });
    }
    Ok(out)
}

fn read_rn_highlights<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<RnHighlightRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, String>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;
    let mut out = Vec::new();
    for r in rows {
        let (id, verse_key, s, a, color, created_at, rewayah_id) = r.map_err(map_sqlite_err)?;
        out.push(RnHighlightRecord {
            id,
            verse_key,
            surah_number: i64_to_u16(s.max(1), "highlights.surah_number")?,
            ayah_number: i64_to_u16(a.max(1), "highlights.ayah_number")?,
            color,
            created_at,
            rewayah_id: canonicalize_persisted_rewayah_id(&rewayah_id).to_owned(),
        });
    }
    Ok(out)
}

fn read_rn_notes<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<RnNoteRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, String>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, i64>(7)?,
                row.get::<_, String>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;
    let mut out = Vec::new();
    for r in rows {
        let (id, vk, s, a, content, keys_raw, created_at, updated_at, rewayah_id) =
            r.map_err(map_sqlite_err)?;
        out.push(RnNoteRecord {
            id,
            verse_key: vk,
            surah_number: i64_to_u16(s.max(1), "notes.surah_number")?,
            ayah_number: i64_to_u16(a.max(1), "notes.ayah_number")?,
            content,
            verse_keys: parse_rn_verse_keys(&keys_raw),
            created_at,
            updated_at,
            rewayah_id: canonicalize_persisted_rewayah_id(&rewayah_id).to_owned(),
        });
    }
    Ok(out)
}

fn parse_vk_pair(vk: &str) -> (u16, u16) {
    let mut parts = vk.split(':');
    let s = parts
        .next()
        .and_then(|p| p.parse::<u16>().ok())
        .unwrap_or(1);
    let a = parts
        .next()
        .and_then(|p| p.parse::<u16>().ok())
        .unwrap_or(1);
    (s.max(1), a.max(1))
}

// ============================================================================
// Pooled Read-Only Connection Cache for RN Dynamic SQLite Files (`Documents/SQLite/*.db`)
// ============================================================================

const RN_READONLY_POOL_MAX_ENTRIES: usize = 16;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
struct FileFingerprint {
    len: u64,
    modified_nanos: u128,
}

fn file_fingerprint(path: &Path) -> Option<FileFingerprint> {
    let meta = std::fs::metadata(path).ok()?;
    let modified_nanos = meta
        .modified()
        .ok()
        .and_then(|t| t.duration_since(UNIX_EPOCH).ok())
        .map_or(0, |d| d.as_nanos());
    Some(FileFingerprint {
        len: meta.len(),
        modified_nanos,
    })
}

struct PooledReadOnlyEntry {
    fingerprint: FileFingerprint,
    conn: Connection,
}

static RN_READONLY_POOL: OnceLock<Mutex<HashMap<PathBuf, PooledReadOnlyEntry>>> = OnceLock::new();
static RN_READONLY_OPEN_COUNT: AtomicUsize = AtomicUsize::new(0);

fn with_pooled_rn_readonly<T, F>(path: &Path, f: F) -> Option<T>
where
    F: FnOnce(&Connection) -> Option<T>,
{
    let fp = file_fingerprint(path)?;
    let pool = RN_READONLY_POOL.get_or_init(|| Mutex::new(HashMap::new()));
    let mut guard = pool.lock().ok()?;

    let needs_reopen = match guard.get(path) {
        Some(entry) => entry.fingerprint != fp,
        None => true,
    };

    if needs_reopen {
        guard.remove(path);
        if guard.len() >= RN_READONLY_POOL_MAX_ENTRIES
            && let Some(evict_key) = guard.keys().next().cloned()
        {
            guard.remove(&evict_key);
        }
        let conn = open_read_only(path).ok()?;
        RN_READONLY_OPEN_COUNT.fetch_add(1, Ordering::Relaxed);
        guard.insert(
            path.to_path_buf(),
            PooledReadOnlyEntry {
                fingerprint: fp,
                conn,
            },
        );
    }

    guard.get(path).and_then(|entry| f(&entry.conn))
}

/// Drops all cached read-only connections for RN dynamic SQLite files (e.g. before clearing caches).
pub fn clear_rn_readonly_pool() {
    if let Some(pool) = RN_READONLY_POOL.get()
        && let Ok(mut guard) = pool.lock()
    {
        guard.clear();
    }
}

/// Returns total read-only connections opened across the RN dynamic SQLite pool
/// (monotonically increasing; used to verify connection reuse without per-call opens).
pub fn rn_readonly_pool_open_count() -> usize {
    RN_READONLY_OPEN_COUNT.load(Ordering::Relaxed)
}

fn is_safe_sql_identifier(name: &str) -> bool {
    !name.is_empty() && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnDownloadedEditionMeta {
    pub identifier: String,
    pub name: String,
    pub english_name: String,
    pub language: String,
    pub direction: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RnDownloadedTafseerText {
    pub edition_id: String,
    pub edition_name: String,
    pub html: String,
    pub group_verse_key: Option<String>,
    pub from_ayah: Option<u16>,
    pub to_ayah: Option<u16>,
    pub is_rtl: bool,
}

/// Lists downloaded edition metadata from RN's `translations.db` or `tafaseer.db` using a pooled connection.
pub fn list_rn_downloaded_editions(
    sqlite_dir: &Path,
    db_filename: &str,
    table_name: &str,
) -> Vec<RnDownloadedEditionMeta> {
    if !is_safe_sql_identifier(table_name) {
        return Vec::new();
    }
    let path: PathBuf = sqlite_dir.join(db_filename);
    with_pooled_rn_readonly(&path, |conn| {
        let sql = format!(
            "SELECT identifier, COALESCE(name, identifier), COALESCE(english_name, name, identifier), COALESCE(language, ''), COALESCE(direction, 'ltr') FROM {table_name} ORDER BY identifier ASC"
        );
        let mut stmt = conn.prepare(&sql).ok()?;
        let rows = stmt
            .query_map([], |row| {
                Ok(RnDownloadedEditionMeta {
                    identifier: row.get::<_, String>(0)?,
                    name: row.get::<_, String>(1)?,
                    english_name: row.get::<_, String>(2)?,
                    language: row.get::<_, String>(3)?,
                    direction: row.get::<_, String>(4)?,
                })
            })
            .ok()?;
        Some(rows.flatten().collect())
    })
    .unwrap_or_default()
}

/// Reads a single verse translation from RN's `Documents/SQLite/translations.db` using a pooled connection.
pub fn get_rn_downloaded_translation(
    sqlite_dir: &Path,
    edition_id: &str,
    verse_key: &str,
) -> Option<(String, String, bool)> {
    let path = sqlite_dir.join("translations.db");
    with_pooled_rn_readonly(&path, |conn| {
        let sql = "SELECT t.text, COALESCE(m.english_name, m.name, t.identifier), COALESCE(m.direction, 'ltr')
                     FROM translations t
                     LEFT JOIN translation_metadata m ON m.identifier = t.identifier
                    WHERE t.identifier = ?1 AND t.verse_key = ?2
                    LIMIT 1";
        conn.query_row(sql, params![edition_id, verse_key], |row| {
            let text: String = row.get(0)?;
            let name: String = row.get(1)?;
            let dir: String = row.get(2)?;
            Ok((text, name, dir.eq_ignore_ascii_case("rtl")))
        })
        .ok()
    })
}

/// Reads a single verse tafseer from RN's `Documents/SQLite/tafaseer.db` using a pooled connection.
pub fn get_rn_downloaded_tafseer(
    sqlite_dir: &Path,
    edition_id: Option<&str>,
    verse_key: &str,
) -> Option<RnDownloadedTafseerText> {
    let editions = list_rn_downloaded_editions(sqlite_dir, "tafaseer.db", "tafseer_metadata");
    let chosen = edition_id
        .and_then(|wanted| editions.iter().find(|e| e.identifier == wanted))
        .or_else(|| editions.first())?;
    let path = sqlite_dir.join("tafaseer.db");
    with_pooled_rn_readonly(&path, |conn| {
        let sql = "SELECT text, group_verse_key, from_ayah, to_ayah
                     FROM tafaseer
                    WHERE identifier = ?1 AND verse_key = ?2
                    LIMIT 1";
        conn.query_row(sql, params![chosen.identifier, verse_key], |row| {
            let html: String = row.get(0)?;
            let group_verse_key: Option<String> = row.get(1)?;
            let from_ayah: Option<i64> = row.get(2)?;
            let to_ayah: Option<i64> = row.get(3)?;
            Ok(RnDownloadedTafseerText {
                edition_id: chosen.identifier.clone(),
                edition_name: if chosen.english_name.is_empty() {
                    chosen.name.clone()
                } else {
                    chosen.english_name.clone()
                },
                html,
                group_verse_key,
                from_ayah: from_ayah.and_then(|v| u16::try_from(v).ok()),
                to_ayah: to_ayah.and_then(|v| u16::try_from(v).ok()),
                is_rtl: chosen.direction.eq_ignore_ascii_case("rtl")
                    || chosen.language.to_ascii_lowercase().contains("arab"),
            })
        })
        .ok()
    })
}

/// Reads local surah ayah timestamps from RN's `Documents/SQLite/timestamps_v5.db` using a pooled connection.
///
/// Enforces the atomic `cached_surahs` commit guard whenever the `cached_surahs` table exists,
/// and preserves `ayah_number == 0` Basmala pre-roll entries.
pub fn load_rn_local_surah_timestamps(
    sqlite_dir: &Path,
    rewayat_id: &str,
    surah: u16,
) -> Vec<(u16, u64, u64)> {
    let path = sqlite_dir.join("timestamps_v5.db");
    with_pooled_rn_readonly(&path, |conn| {
        if !table_exists(conn, "ayah_timestamps").ok()? {
            return Some(Vec::new());
        }
        if table_exists(conn, "cached_surahs").ok()? {
            let committed: i64 = conn
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1)",
                    params![rewayat_id, i64::from(surah)],
                    |row| row.get(0),
                )
                .ok()?;
            if committed == 0 {
                return Some(Vec::new());
            }
        }
        let mut stmt = conn
            .prepare(
                "SELECT ayah_number, timestamp_from, timestamp_to
                   FROM ayah_timestamps
                  WHERE rewayat_id = ?1 AND surah_number = ?2
                  ORDER BY ayah_number ASC",
            )
            .ok()?;
        let rows = stmt
            .query_map(params![rewayat_id, i64::from(surah)], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                ))
            })
            .ok()?;
        let mut out = Vec::new();
        for r in rows.flatten() {
            if r.0 >= 0
                && let Ok(a) = u16::try_from(r.0)
            {
                let from_ms = i64_to_u64_clamped(r.1);
                let to_ms = i64_to_u64_clamped(r.2).max(from_ms);
                out.push((a, from_ms, to_ms));
            }
        }
        out.sort_by_key(|t| (t.1, t.0));
        Some(out)
    })
    .unwrap_or_default()
}

/// Returns the set of downloaded identifiers from RN's dynamic SQLite DB.
pub fn list_rn_downloaded_ids(
    sqlite_dir: &Path,
    db_filename: &str,
    table_name: &str,
) -> HashSet<String> {
    list_rn_downloaded_editions(sqlite_dir, db_filename, table_name)
        .into_iter()
        .map(|m| m.identifier)
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rn_annotations_crud_round_trip() {
        let db = RnAnnotationsDb::open_in_memory().expect("in-memory db");
        db.set_bookmarks(&["2:30".to_owned(), "2:31".to_owned()], true, "hafs")
            .expect("bookmark add");
        assert_eq!(db.list_bookmarks().expect("list").len(), 2);

        db.set_highlights(&["2:30".to_owned()], Some("yellow"), "hafs")
            .expect("hl set");
        let hls = db.get_highlights_for_surah(2).expect("hl surah");
        assert_eq!(hls.get("2:30").map(String::as_str), Some("yellow"));

        db.save_note("2:30", &["2:30".to_owned()], "Reflection note", "hafs")
            .expect("note save");
        let note = db.get_note("2:30").expect("get note").expect("present");
        assert_eq!(note.content, "Reflection note");

        db.delete_note("2:30").expect("delete");
        assert!(db.get_note("2:30").expect("after delete").is_none());
    }
}
