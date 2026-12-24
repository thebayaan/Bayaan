//! WAL-mode read/write SQLite store for user data (`UserDb`) + non-destructive RN v2 migrator.
//!
//! Configured with `PRAGMA journal_mode = WAL`, `PRAGMA foreign_keys = ON`, and versioned
//! schema migrations tracked via `PRAGMA user_version`.

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering};

use bayaan_models::{
    BayaanError, BayaanResult, Bookmark, RewayahId, VerseHighlight, VerseKey, VerseNote,
};
use rusqlite::{Connection, OptionalExtension};
use serde::{Deserialize, Serialize};

use crate::sqlite::{
    column_exists, configure_wal, i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex,
    map_sqlite_err, open_read_only, open_read_write_wal, table_exists,
};
use crate::user_v2::{NOTE_COVERS_VERSE, single_whole_verse_highlight, split_verse_range_tag};

/// Current SQLite `PRAGMA user_version` for [`UserDb`].
pub const USER_DB_SCHEMA_VERSION: u32 = 3;

/// Maximum number of idle WAL read-only connections kept warm per file-backed [`UserDb`].
pub const USER_DB_READ_POOL_CAPACITY: usize = 4;

/// User reading position and Khatm completion tracker.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingProgress {
    /// Profile/session identifier (e.g. `"default"`).
    pub id: String,
    pub last_page: u16,
    pub last_verse_key: Option<VerseKey>,
    pub rewayah: RewayahId,
    pub scroll_offset: f64,
    /// Sorted unique 1-based page numbers completed in the current khatm.
    pub pages_read: Vec<u16>,
    /// Total completed khatms.
    pub khatm_count: u32,
    pub updated_at_ms: i64,
}

/// Favorited reciter entry.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FavoriteReciter {
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub created_at_ms: i64,
}

/// User-created audio playlist metadata.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserPlaylist {
    pub id: String,
    pub name: String,
    pub description: Option<String>,
    pub color: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
    pub item_count: u32,
}

/// One track inside a [`UserPlaylist`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserPlaylistItem {
    pub id: String,
    pub playlist_id: String,
    pub surah_number: u16,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub order_index: u32,
    pub added_at_ms: i64,
}

/// Offline downloaded surah audio record.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadedSurah {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_number: u16,
    pub local_path: String,
    pub file_size_bytes: u64,
    pub downloaded_at_ms: i64,
}

/// Summary returned by [`UserDb::migrate_from_rn_v2`].
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct V2MigrationReport {
    pub bookmarks_imported: usize,
    pub notes_imported: usize,
    pub highlights_imported: usize,
    pub playlists_imported: usize,
    pub playlist_items_imported: usize,
    pub skipped_invalid: usize,
}

/// Bounded pool of WAL read-only connections for concurrent readers without blocking writers.
struct ReadConnectionPool {
    db_path: PathBuf,
    capacity: usize,
    idle: Mutex<Vec<Connection>>,
    total_opened: AtomicUsize,
}

impl ReadConnectionPool {
    fn new(db_path: PathBuf, capacity: usize) -> Self {
        Self {
            db_path,
            capacity: capacity.max(1),
            idle: Mutex::new(Vec::with_capacity(capacity.max(1))),
            total_opened: AtomicUsize::new(0),
        }
    }

    fn checkout(&self) -> BayaanResult<Connection> {
        {
            let mut idle = lock_mutex(&self.idle, "user-read-pool")?;
            if let Some(conn) = idle.pop() {
                return Ok(conn);
            }
        }
        let conn = open_read_only(&self.db_path)?;
        self.total_opened.fetch_add(1, Ordering::Relaxed);
        Ok(conn)
    }

    fn checkin(&self, conn: Connection) {
        if let Ok(mut idle) = self.idle.lock()
            && idle.len() < self.capacity
        {
            idle.push(conn);
        }
    }

    fn total_opened(&self) -> usize {
        self.total_opened.load(Ordering::Relaxed)
    }

    fn idle_count(&self) -> usize {
        self.idle.lock().map(|g| g.len()).unwrap_or(0)
    }
}

/// Thread-safe WAL-mode SQLite user database with a bounded read-only connection pool.
pub struct UserDb {
    pub(crate) conn: Mutex<Connection>,
    read_pool: Option<ReadConnectionPool>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<UserDb>();
};

impl UserDb {
    /// Opens (or creates) `UserDb` at `path` in WAL mode with `synchronous = NORMAL`,
    /// `foreign_keys = ON`, runs pending `PRAGMA user_version` migrations, and initializes
    /// a bounded WAL read-only connection pool.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_buf = path.as_ref().to_path_buf();
        let mut conn = open_read_write_wal(&path_buf)?;
        run_migrations(&mut conn)?;
        Ok(Self {
            conn: Mutex::new(conn),
            read_pool: Some(ReadConnectionPool::new(
                path_buf,
                USER_DB_READ_POOL_CAPACITY,
            )),
        })
    }

    /// Opens an in-memory `UserDb` (for synthetic unit tests).
    pub fn open_in_memory() -> BayaanResult<Self> {
        let conn = Connection::open_in_memory().map_err(map_sqlite_err)?;
        configure_wal(&conn)?;
        Self::from_connection(conn)
    }

    /// Wraps an already-open connection, enforcing WAL/FK pragmas and running schema migrations.
    pub fn from_connection(mut conn: Connection) -> BayaanResult<Self> {
        configure_wal(&conn)?;
        run_migrations(&mut conn)?;
        Ok(Self {
            conn: Mutex::new(conn),
            read_pool: None,
        })
    }

    /// Executes a read-only closure using a pooled WAL reader connection (for file-backed DBs)
    /// or the primary connection (for in-memory DBs).
    pub(crate) fn with_read_conn<T, F>(&self, f: F) -> BayaanResult<T>
    where
        F: FnOnce(&Connection) -> BayaanResult<T>,
    {
        if let Some(pool) = &self.read_pool {
            let conn = pool.checkout()?;
            let result = f(&conn);
            pool.checkin(conn);
            result
        } else {
            let conn = lock_mutex(&self.conn, "user")?;
            f(&conn)
        }
    }

    /// Returns the active SQLite `PRAGMA synchronous` value (`1` == `NORMAL`).
    pub fn synchronous_mode(&self) -> BayaanResult<i64> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.pragma_query_value(None, "synchronous", |row| row.get(0))
            .map_err(map_sqlite_err)
    }

    /// Returns the bounded WAL read-pool capacity (`0` for in-memory DBs).
    pub fn read_pool_capacity(&self) -> usize {
        self.read_pool.as_ref().map_or(0, |p| p.capacity)
    }

    /// Returns total read-only connections opened by the WAL read pool (for reuse verification).
    pub fn read_pool_opened_count(&self) -> usize {
        self.read_pool
            .as_ref()
            .map_or(0, ReadConnectionPool::total_opened)
    }

    /// Returns current idle connections cached inside the WAL read pool.
    pub fn read_pool_idle_count(&self) -> usize {
        self.read_pool
            .as_ref()
            .map_or(0, ReadConnectionPool::idle_count)
    }

    /// Reads an arbitrary value from the `user_meta` key-value table.
    pub fn get_user_meta(&self, key: &str) -> BayaanResult<Option<String>> {
        self.with_read_conn(|conn| {
            conn.query_row("SELECT value FROM user_meta WHERE key = ?1", [key], |row| {
                row.get(0)
            })
            .optional()
            .map_err(map_sqlite_err)
        })
    }

    /// Upserts an arbitrary key-value pair in `user_meta`.
    pub fn set_user_meta(&self, key: &str, value: &str) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES (?1, ?2)",
            (key, value),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Deletes a key from `user_meta`. Returns `true` if a row was removed.
    pub fn delete_user_meta(&self, key: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM user_meta WHERE key = ?1", [key])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Returns the current `PRAGMA user_version`.
    pub fn schema_version(&self) -> BayaanResult<u32> {
        let conn = lock_mutex(&self.conn, "user")?;
        let ver: i64 = conn
            .pragma_query_value(None, "user_version", |row| row.get(0))
            .map_err(map_sqlite_err)?;
        i64_to_u32(ver.max(0), "PRAGMA user_version")
    }

    /// Returns the active SQLite `PRAGMA journal_mode` (e.g. `"wal"` for file-backed DBs).
    pub fn journal_mode(&self) -> BayaanResult<String> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.pragma_query_value(None, "journal_mode", |row| row.get(0))
            .map_err(map_sqlite_err)
    }

    /// Returns true if `PRAGMA foreign_keys` is currently enabled.
    pub fn foreign_keys_enabled(&self) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let enabled: i64 = conn
            .pragma_query_value(None, "foreign_keys", |row| row.get(0))
            .map_err(map_sqlite_err)?;
        Ok(enabled != 0)
    }

    /// Returns true if `migrate_from_rn_v2` has previously completed on this DB.
    pub fn is_v2_migration_completed(&self) -> BayaanResult<bool> {
        Ok(self.get_user_meta("migration_v2_completed")?.as_deref() == Some("1"))
    }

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

    // ── Reading Progress & Khatm ────────────────────────────────────────────

    /// Persists reading progress (last page, rewayah, scroll offset, khatm pages).
    pub fn save_reading_progress(&self, progress: &ReadingProgress) -> BayaanResult<()> {
        if let Some(vk) = progress.last_verse_key {
            vk.validate()?;
        }
        let sorted_pages: Vec<u16> = progress
            .pages_read
            .iter()
            .copied()
            .collect::<BTreeSet<_>>()
            .into_iter()
            .collect();
        let pages_json =
            serde_json::to_string(&sorted_pages).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to serialize pages_read: {e}"),
            })?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO reading_progress (
                id, last_page, last_verse_key, rewayah, scroll_offset,
                pages_read_json, khatm_count, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
             ON CONFLICT(id) DO UPDATE SET
                last_page = excluded.last_page,
                last_verse_key = excluded.last_verse_key,
                rewayah = excluded.rewayah,
                scroll_offset = excluded.scroll_offset,
                pages_read_json = excluded.pages_read_json,
                khatm_count = excluded.khatm_count,
                updated_at_ms = excluded.updated_at_ms",
            (
                &progress.id,
                i64::from(progress.last_page),
                progress.last_verse_key.map(|vk| vk.as_key_string()),
                progress.rewayah.canonical_slug(),
                progress.scroll_offset,
                pages_json,
                i64::from(progress.khatm_count),
                progress.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Loads reading progress by profile `id` (e.g. `"default"`).
    pub fn get_reading_progress(&self, id: &str) -> BayaanResult<Option<ReadingProgress>> {
        self.with_read_conn(|conn| {
            let row = conn
                .query_row(
                    "SELECT id, last_page, last_verse_key, rewayah, scroll_offset,
                            pages_read_json, khatm_count, updated_at_ms
                       FROM reading_progress
                      WHERE id = ?1",
                    [id],
                    |row| {
                        Ok((
                            row.get::<_, String>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, Option<String>>(2)?,
                            row.get::<_, String>(3)?,
                            row.get::<_, f64>(4)?,
                            row.get::<_, String>(5)?,
                            row.get::<_, i64>(6)?,
                            row.get::<_, i64>(7)?,
                        ))
                    },
                )
                .optional()
                .map_err(map_sqlite_err)?;

            let Some((
                row_id,
                last_page_i,
                last_vk_opt,
                rewayah_str,
                scroll_offset,
                pages_json,
                khatm_i,
                updated_at_ms,
            )) = row
            else {
                return Ok(None);
            };

            let last_verse_key = last_vk_opt.as_deref().map(VerseKey::parse).transpose()?;
            let rewayah = RewayahId::parse(&rewayah_str).unwrap_or(RewayahId::Hafs);
            let pages_read: Vec<u16> = serde_json::from_str(&pages_json).unwrap_or_default();

            Ok(Some(ReadingProgress {
                id: row_id,
                last_page: i64_to_u16(last_page_i.max(1), "reading_progress.last_page")?,
                last_verse_key,
                rewayah,
                scroll_offset,
                pages_read,
                khatm_count: i64_to_u32(khatm_i.max(0), "reading_progress.khatm_count")?,
                updated_at_ms,
            }))
        })
    }

    /// Marks `page` as read toward the current Khatm; increments `khatm_count` and resets
    /// `pages_read` when `pages_read.len() >= total_pages`.
    pub fn mark_page_read(
        &self,
        id: &str,
        page: u16,
        total_pages: u16,
        updated_at_ms: i64,
    ) -> BayaanResult<ReadingProgress> {
        if page == 0 || total_pages == 0 || page > total_pages {
            return Err(BayaanError::InvalidPage {
                page,
                max_page: total_pages,
            });
        }
        let mut progress = self
            .get_reading_progress(id)?
            .unwrap_or_else(|| ReadingProgress {
                id: id.to_owned(),
                last_page: page,
                last_verse_key: None,
                rewayah: RewayahId::Hafs,
                scroll_offset: 0.0,
                pages_read: Vec::new(),
                khatm_count: 0,
                updated_at_ms,
            });
        progress.last_page = page;
        progress.updated_at_ms = updated_at_ms;
        let mut set: BTreeSet<u16> = progress.pages_read.into_iter().collect();
        set.insert(page);
        if set.len() >= usize::from(total_pages) {
            progress.khatm_count = progress.khatm_count.saturating_add(1);
            progress.pages_read = Vec::new();
        } else {
            progress.pages_read = set.into_iter().collect();
        }
        self.save_reading_progress(&progress)?;
        Ok(progress)
    }

    // ── Favorite Reciters ───────────────────────────────────────────────────

    pub fn add_favorite_reciter(&self, fav: &FavoriteReciter) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
             VALUES (?1, ?2, ?3)
             ON CONFLICT(reciter_id) DO UPDATE SET
                rewayat_id = excluded.rewayat_id,
                created_at_ms = excluded.created_at_ms",
            (
                &fav.reciter_id,
                fav.rewayat_id.as_deref(),
                fav.created_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    pub fn remove_favorite_reciter(&self, reciter_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM favorite_reciters WHERE reciter_id = ?1",
                [reciter_id],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn is_favorite_reciter(&self, reciter_id: &str) -> BayaanResult<bool> {
        self.with_read_conn(|conn| {
            let found: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM favorite_reciters WHERE reciter_id = ?1 LIMIT 1",
                    [reciter_id],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            Ok(found.is_some())
        })
    }

    /// Lists favorite reciters in the order they were added (`favoriteRecitersStore.ts`).
    pub fn list_favorite_reciters(&self) -> BayaanResult<Vec<FavoriteReciter>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, created_at_ms
                       FROM favorite_reciters
                      ORDER BY created_at_ms ASC, rowid ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(FavoriteReciter {
                        reciter_id: row.get(0)?,
                        rewayat_id: row.get(1)?,
                        created_at_ms: row.get(2)?,
                    })
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                out.push(row.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })
    }

    // ── Playlists & Items (CASCADE via foreign_keys = ON) ───────────────────

    pub fn create_playlist(&self, playlist: &UserPlaylist) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO playlists (id, name, description, color, created_at_ms, updated_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                description = excluded.description,
                color = excluded.color,
                updated_at_ms = excluded.updated_at_ms",
            (
                &playlist.id,
                &playlist.name,
                playlist.description.as_deref(),
                &playlist.color,
                playlist.created_at_ms,
                playlist.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    pub fn delete_playlist(&self, playlist_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM playlists WHERE id = ?1", [playlist_id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn get_playlist(&self, playlist_id: &str) -> BayaanResult<Option<UserPlaylist>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT p.id, p.name, p.description, p.color, p.created_at_ms, p.updated_at_ms,
                            COUNT(pi.id) AS item_count
                       FROM playlists p
                       LEFT JOIN playlist_items pi ON pi.playlist_id = p.id
                      WHERE p.id = ?1
                      GROUP BY p.id",
                )
                .map_err(map_sqlite_err)?;
            let mut list = read_playlists(&mut stmt, [playlist_id])?;
            Ok(list.pop())
        })
    }

    pub fn list_playlists(&self) -> BayaanResult<Vec<UserPlaylist>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT p.id, p.name, p.description, p.color, p.created_at_ms, p.updated_at_ms,
                            COUNT(pi.id) AS item_count
                       FROM playlists p
                       LEFT JOIN playlist_items pi ON pi.playlist_id = p.id
                      GROUP BY p.id
                      ORDER BY p.updated_at_ms DESC, p.id",
                )
                .map_err(map_sqlite_err)?;
            read_playlists(&mut stmt, [])
        })
    }

    pub fn add_playlist_item(&self, item: &UserPlaylistItem) -> BayaanResult<()> {
        let _ = VerseKey::max_ayah_for_surah(item.surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO playlist_items (
                id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
             ON CONFLICT(id) DO UPDATE SET
                surah_number = excluded.surah_number,
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                order_index = excluded.order_index",
            (
                &item.id,
                &item.playlist_id,
                i64::from(item.surah_number),
                &item.reciter_id,
                item.rewayat_id.as_deref(),
                i64::from(item.order_index),
                item.added_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    pub fn remove_playlist_item(&self, item_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM playlist_items WHERE id = ?1", [item_id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn list_playlist_items(&self, playlist_id: &str) -> BayaanResult<Vec<UserPlaylistItem>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms
                       FROM playlist_items
                      WHERE playlist_id = ?1
                      ORDER BY order_index ASC, added_at_ms ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([playlist_id], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, String>(3)?,
                        row.get::<_, Option<String>>(4)?,
                        row.get::<_, i64>(5)?,
                        row.get::<_, i64>(6)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                let (id, pid, surah_i, reciter_id, rewayat_id, order_i, added_at_ms) =
                    row.map_err(map_sqlite_err)?;
                out.push(UserPlaylistItem {
                    id,
                    playlist_id: pid,
                    surah_number: i64_to_u16(surah_i, "playlist_items.surah_number")?,
                    reciter_id,
                    rewayat_id,
                    order_index: i64_to_u32(order_i.max(0), "playlist_items.order_index")?,
                    added_at_ms,
                });
            }
            Ok(out)
        })
    }

    // ── Downloaded Surahs ───────────────────────────────────────────────────

    pub fn record_downloaded_surah(&self, record: &DownloadedSurah) -> BayaanResult<()> {
        let _ = VerseKey::max_ayah_for_surah(record.surah_number)?;
        let size_i =
            i64::try_from(record.file_size_bytes).map_err(|_| BayaanError::InvalidArgument {
                message: format!(
                    "file_size_bytes exceeds i64::MAX: {}",
                    record.file_size_bytes
                ),
            })?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO downloaded_surahs (
                reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(reciter_id, rewayat_id, surah_number) DO UPDATE SET
                local_path = excluded.local_path,
                file_size_bytes = excluded.file_size_bytes,
                downloaded_at_ms = excluded.downloaded_at_ms",
            (
                &record.reciter_id,
                &record.rewayat_id,
                i64::from(record.surah_number),
                &record.local_path,
                size_i,
                record.downloaded_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    pub fn remove_downloaded_surah(
        &self,
        reciter_id: &str,
        rewayat_id: &str,
        surah_number: u16,
    ) -> BayaanResult<bool> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM downloaded_surahs
                  WHERE reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3",
                (reciter_id, rewayat_id, i64::from(surah_number)),
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn get_downloaded_surah(
        &self,
        reciter_id: &str,
        rewayat_id: &str,
        surah_number: u16,
    ) -> BayaanResult<Option<DownloadedSurah>> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      WHERE reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3",
                )
                .map_err(map_sqlite_err)?;
            let mut list = read_downloaded_surahs(
                &mut stmt,
                (reciter_id, rewayat_id, i64::from(surah_number)),
            )?;
            Ok(list.pop())
        })
    }

    /// Lists downloads in the order they were added, oldest first (`downloadStore.ts` appends).
    pub fn list_downloaded_surahs(&self) -> BayaanResult<Vec<DownloadedSurah>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      ORDER BY downloaded_at_ms ASC, rowid ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [])
        })
    }

    pub fn list_downloaded_surahs_for_reciter(
        &self,
        reciter_id: &str,
    ) -> BayaanResult<Vec<DownloadedSurah>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      WHERE reciter_id = ?1
                      ORDER BY surah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [reciter_id])
        })
    }

    /// Atomically removes all downloaded surahs for `reciter_id` and returns the deleted records
    /// so the caller can remove the corresponding MP3 files from `Documents/`.
    pub fn remove_downloaded_surahs_for_reciter(
        &self,
        reciter_id: &str,
    ) -> BayaanResult<Vec<DownloadedSurah>> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let removed = {
            let mut stmt = tx
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      WHERE reciter_id = ?1
                      ORDER BY surah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [reciter_id])?
        };
        tx.execute(
            "DELETE FROM downloaded_surahs WHERE reciter_id = ?1",
            [reciter_id],
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }

    /// Atomically removes ALL downloaded surahs and returns the deleted records so the caller
    /// can delete their MP3 files from `Documents/`.
    pub fn clear_all_downloaded_surahs(&self) -> BayaanResult<Vec<DownloadedSurah>> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let removed = {
            let mut stmt = tx
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      ORDER BY downloaded_at_ms DESC, surah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [])?
        };
        tx.execute("DELETE FROM downloaded_surahs", [])
            .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }

    /// Returns total count of downloaded surah rows.
    pub fn count_downloaded_surahs(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM downloaded_surahs", [], |row| {
                    row.get(0)
                })
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "downloaded_surahs.count")
        })
    }

    /// Returns total recorded `file_size_bytes` across all rows in `downloaded_surahs`.
    pub fn total_downloaded_surahs_bytes(&self) -> BayaanResult<u64> {
        self.with_read_conn(|conn| {
            let total: i64 = conn
                .query_row(
                    "SELECT COALESCE(SUM(file_size_bytes), 0) FROM downloaded_surahs",
                    [],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            Ok(i64_to_u64_clamped(total))
        })
    }

    // ── Non-Destructive RN v2 Migration Reader ──────────────────────────────

    /// Non-destructively reads an existing React Native v2 SQLite database (such as
    /// `verse-annotations.db` or `playlists.db`) in strict **`SQLITE_OPEN_READ_ONLY`** mode
    /// and imports bookmarks, notes, highlights, and playlists inside one atomic transaction.
    ///
    /// Safe to run multiple times (`INSERT OR IGNORE` preserves existing v3 records and prevents
    /// duplicates). The legacy SQLite file is never modified or deleted.
    pub fn migrate_from_rn_v2(
        &self,
        legacy_db_path: impl AsRef<Path>,
    ) -> BayaanResult<V2MigrationReport> {
        let legacy = open_read_only(legacy_db_path)?;
        self.migrate_from_rn_v2_connection(&legacy)
    }

    /// Runs the non-destructive v2 migration from an already-open read-only legacy connection.
    pub fn migrate_from_rn_v2_connection(
        &self,
        legacy: &Connection,
    ) -> BayaanResult<V2MigrationReport> {
        let mut report = V2MigrationReport::default();

        let legacy_bookmarks = read_legacy_bookmarks(legacy, &mut report.skipped_invalid)?;
        let legacy_notes = read_legacy_notes(legacy, &mut report.skipped_invalid)?;
        let legacy_highlights = read_legacy_highlights(legacy, &mut report.skipped_invalid)?;
        let (legacy_playlists, legacy_playlist_items) =
            read_legacy_playlists(legacy, &mut report.skipped_invalid)?;

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        for b in &legacy_bookmarks {
            let rewayah_slug = b
                .label
                .as_deref()
                .and_then(|lbl| lbl.strip_prefix("rewayah:"))
                .map(crate::rn_annotations::canonicalize_persisted_rewayah_id)
                .unwrap_or("hafs");
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO bookmarks (
                        id, verse_key, surah_number, ayah_number,
                        page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, ?6, ?7, ?8, ?9)",
                    (
                        &b.id,
                        b.verse_key.as_key_string(),
                        i64::from(b.verse_key.surah),
                        i64::from(b.verse_key.ayah),
                        b.page_number.map(i64::from),
                        b.label.as_deref(),
                        rewayah_slug,
                        b.created_at_ms,
                        b.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.bookmarks_imported += changed;
        }

        for n in &legacy_notes {
            let tags_json = serde_json::to_string(&n.tags).unwrap_or_else(|_| "[]".to_owned());
            let rewayah_slug = n
                .tags
                .iter()
                .find_map(|t| t.strip_prefix("rewayah:"))
                .map(crate::rn_annotations::canonicalize_persisted_rewayah_id)
                .unwrap_or("hafs");
            let linked_verses: Vec<&str> = n
                .tags
                .iter()
                .filter_map(|t| t.strip_prefix("verse:"))
                .collect();
            let verse_keys_csv = if linked_verses.is_empty() {
                None
            } else {
                Some(linked_verses.join(","))
            };
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_notes (
                        id, verse_key, surah_number, ayah_number, body, tags_json,
                        verse_keys, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    (
                        &n.id,
                        n.verse_key.as_key_string(),
                        i64::from(n.verse_key.surah),
                        i64::from(n.verse_key.ayah),
                        &n.body,
                        tags_json,
                        verse_keys_csv.as_deref(),
                        rewayah_slug,
                        n.created_at_ms,
                        n.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.notes_imported += changed;
        }

        for h in &legacy_highlights {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_highlights (
                        id, verse_key, surah_number, ayah_number, page_number,
                        word_from, word_to, color_hex, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, ?5, ?6, ?7, ?8, ?9)",
                    (
                        &h.id,
                        h.verse_key.as_key_string(),
                        i64::from(h.verse_key.surah),
                        i64::from(h.verse_key.ayah),
                        h.word_from.map(i64::from),
                        h.word_to.map(i64::from),
                        &h.color_hex,
                        h.created_at_ms,
                        h.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.highlights_imported += changed;
        }

        for p in &legacy_playlists {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlists (
                        id, name, description, color, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    (
                        &p.id,
                        &p.name,
                        p.description.as_deref(),
                        &p.color,
                        p.created_at_ms,
                        p.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.playlists_imported += changed;
        }

        for item in &legacy_playlist_items {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlist_items (
                        id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                    (
                        &item.id,
                        &item.playlist_id,
                        i64::from(item.surah_number),
                        &item.reciter_id,
                        item.rewayat_id.as_deref(),
                        i64::from(item.order_index),
                        item.added_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.playlist_items_imported += changed;
        }

        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES ('migration_v2_completed', '1')",
            [],
        )
        .map_err(map_sqlite_err)?;

        tx.commit().map_err(map_sqlite_err)?;
        Ok(report)
    }
}

// ── Schema Migrations (`PRAGMA user_version`) ───────────────────────────────

fn run_migrations(conn: &mut Connection) -> BayaanResult<()> {
    let current: i64 = conn
        .pragma_query_value(None, "user_version", |row| row.get(0))
        .map_err(map_sqlite_err)?;

    if current < 1 {
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        tx.execute_batch(
            "CREATE TABLE IF NOT EXISTS user_meta (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL
             );

             CREATE TABLE IF NOT EXISTS bookmarks (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL UNIQUE,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                page_number INTEGER,
                folder_id TEXT,
                label TEXT,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX IF NOT EXISTS idx_bookmarks_surah
                ON bookmarks(surah_number, ayah_number);

             CREATE TABLE IF NOT EXISTS verse_notes (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                body TEXT NOT NULL,
                tags_json TEXT NOT NULL DEFAULT '[]',
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX IF NOT EXISTS idx_verse_notes_verse
                ON verse_notes(verse_key);
             CREATE INDEX IF NOT EXISTS idx_verse_notes_surah
                ON verse_notes(surah_number, ayah_number);

             CREATE TABLE IF NOT EXISTS verse_highlights (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                page_number INTEGER,
                word_from INTEGER,
                word_to INTEGER,
                color_hex TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE INDEX IF NOT EXISTS idx_verse_highlights_verse
                ON verse_highlights(verse_key);
             CREATE INDEX IF NOT EXISTS idx_verse_highlights_surah
                ON verse_highlights(surah_number, ayah_number);
             CREATE INDEX IF NOT EXISTS idx_verse_highlights_page
                ON verse_highlights(page_number);

             CREATE TABLE IF NOT EXISTS reading_progress (
                id TEXT PRIMARY KEY,
                last_page INTEGER NOT NULL,
                last_verse_key TEXT,
                rewayah TEXT NOT NULL DEFAULT 'hafs',
                scroll_offset REAL NOT NULL DEFAULT 0.0,
                pages_read_json TEXT NOT NULL DEFAULT '[]',
                khatm_count INTEGER NOT NULL DEFAULT 0,
                updated_at_ms INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS favorite_reciters (
                reciter_id TEXT PRIMARY KEY,
                rewayat_id TEXT,
                created_at_ms INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS playlists (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                description TEXT,
                color TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );

             CREATE TABLE IF NOT EXISTS playlist_items (
                id TEXT PRIMARY KEY,
                playlist_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                reciter_id TEXT NOT NULL,
                rewayat_id TEXT,
                order_index INTEGER NOT NULL,
                added_at_ms INTEGER NOT NULL,
                FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
             );
             CREATE INDEX IF NOT EXISTS idx_playlist_items_playlist
                ON playlist_items(playlist_id, order_index);

             CREATE TABLE IF NOT EXISTS downloaded_surahs (
                reciter_id TEXT NOT NULL,
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                local_path TEXT NOT NULL,
                file_size_bytes INTEGER NOT NULL,
                downloaded_at_ms INTEGER NOT NULL,
                PRIMARY KEY (reciter_id, rewayat_id, surah_number)
             );
             CREATE INDEX IF NOT EXISTS idx_downloaded_surahs_reciter
                ON downloaded_surahs(reciter_id, surah_number);

             PRAGMA user_version = 1;",
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
    }

    if current < 2 {
        crate::user_v2::run_v2_migration(conn)?;
    }

    if current < 3 {
        crate::recitation_log::run_v3_migration(conn)?;
    }

    // Additive, idempotent M7 schema extensions (rewayah_id / verse_keys columns,
    // upload-isolated favorite_surahs indexes, search_history & share_extension_handoffs tables)
    // preserving PRAGMA user_version = 3 compatibility.
    crate::user_v2::ensure_m7_schema(conn)?;

    Ok(())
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

fn read_playlists<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<UserPlaylist>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<String>>(2)?,
                row.get::<_, String>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, name, description, color, created_at_ms, updated_at_ms, item_count_i) =
            row.map_err(map_sqlite_err)?;
        out.push(UserPlaylist {
            id,
            name,
            description,
            color,
            created_at_ms,
            updated_at_ms,
            item_count: i64_to_u32(item_count_i.max(0), "playlists.item_count")?,
        });
    }
    Ok(out)
}

fn read_downloaded_surahs<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<DownloadedSurah>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, String>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (reciter_id, rewayat_id, surah_i, local_path, size_i, downloaded_at_ms) =
            row.map_err(map_sqlite_err)?;
        out.push(DownloadedSurah {
            reciter_id,
            rewayat_id,
            surah_number: i64_to_u16(surah_i, "downloaded_surahs.surah_number")?,
            local_path,
            file_size_bytes: i64_to_u64_clamped(size_i),
            downloaded_at_ms,
        });
    }
    Ok(out)
}

// ── RN v2 Legacy Schema Readers ─────────────────────────────────────────────

fn read_legacy_bookmarks(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<Bookmark>> {
    if !table_exists(legacy, "bookmarks")? {
        return Ok(Vec::new());
    }
    let has_rewayah = column_exists(legacy, "bookmarks", "rewayah_id")?;
    let sql = if has_rewayah {
        "SELECT id, verse_key, created_at, rewayah_id FROM bookmarks"
    } else {
        "SELECT id, verse_key, created_at, NULL FROM bookmarks"
    };
    let mut stmt = legacy.prepare(sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, Option<String>>(3)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_str, created_at, rewayah_id) = row.map_err(map_sqlite_err)?;
        let Ok(verse_key) = VerseKey::parse(&vk_str) else {
            *skipped_invalid += 1;
            continue;
        };
        let label = rewayah_id
            .filter(|s| !s.is_empty())
            .map(|r| format!("rewayah:{r}"));
        out.push(Bookmark {
            id,
            verse_key,
            page_number: None,
            folder_id: None,
            label,
            created_at_ms: created_at,
            updated_at_ms: created_at,
        });
    }
    Ok(out)
}

fn read_legacy_notes(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<VerseNote>> {
    if !table_exists(legacy, "notes")? {
        return Ok(Vec::new());
    }
    let has_verse_keys = column_exists(legacy, "notes", "verse_keys")?;
    let has_rewayah = column_exists(legacy, "notes", "rewayah_id")?;
    let vk_col = if has_verse_keys { "verse_keys" } else { "NULL" };
    let rew_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let sql = format!(
        "SELECT id, verse_key, content, created_at, updated_at, {vk_col}, {rew_col} FROM notes"
    );
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, Option<String>>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_str, body, created_at, updated_at, verse_keys_csv, rewayah_id) =
            row.map_err(map_sqlite_err)?;
        let Ok(verse_key) = VerseKey::parse(&vk_str) else {
            *skipped_invalid += 1;
            continue;
        };
        let mut tags = Vec::new();
        if let Some(rew) = rewayah_id.filter(|s| !s.is_empty()) {
            tags.push(format!("rewayah:{rew}"));
        }
        if let Some(csv) = verse_keys_csv.filter(|s| !s.is_empty()) {
            for linked in csv.split(',').map(str::trim).filter(|s| !s.is_empty()) {
                tags.push(format!("verse:{linked}"));
            }
        }
        out.push(VerseNote {
            id,
            verse_key,
            body,
            tags,
            created_at_ms: created_at,
            updated_at_ms: updated_at,
        });
    }
    Ok(out)
}

fn read_legacy_highlights(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<VerseHighlight>> {
    if !table_exists(legacy, "highlights")? {
        return Ok(Vec::new());
    }
    let mut stmt = legacy
        .prepare("SELECT id, verse_key, color, created_at FROM highlights")
        .map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_str, color_raw, created_at) = row.map_err(map_sqlite_err)?;
        let Ok(verse_key) = VerseKey::parse(&vk_str) else {
            *skipped_invalid += 1;
            continue;
        };
        out.push(VerseHighlight {
            id,
            verse_key,
            word_from: None,
            word_to: None,
            color_hex: normalize_legacy_highlight_color(&color_raw),
            created_at_ms: created_at,
            updated_at_ms: created_at,
        });
    }
    Ok(out)
}

fn read_legacy_playlists(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<(Vec<UserPlaylist>, Vec<UserPlaylistItem>)> {
    if !table_exists(legacy, "user_playlists")? {
        return Ok((Vec::new(), Vec::new()));
    }
    let mut playlists = Vec::new();
    {
        let mut stmt = legacy
            .prepare(
                "SELECT id, name, description, color, created_at, updated_at FROM user_playlists",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok(UserPlaylist {
                    id: row.get(0)?,
                    name: row.get(1)?,
                    description: row.get(2)?,
                    color: row.get(3)?,
                    created_at_ms: row.get(4)?,
                    updated_at_ms: row.get(5)?,
                    item_count: 0,
                })
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            playlists.push(row.map_err(map_sqlite_err)?);
        }
    }

    let mut items = Vec::new();
    if table_exists(legacy, "playlist_items")? {
        let mut stmt = legacy
            .prepare(
                "SELECT id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at
                   FROM playlist_items",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            let (id, playlist_id, surah_str, reciter_id, rewayat_id, order_i, added_at_ms) =
                row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = surah_str.trim().parse::<u16>() else {
                *skipped_invalid += 1;
                continue;
            };
            if VerseKey::max_ayah_for_surah(surah_number).is_err() {
                *skipped_invalid += 1;
                continue;
            }
            items.push(UserPlaylistItem {
                id,
                playlist_id,
                surah_number,
                reciter_id,
                rewayat_id,
                order_index: i64_to_u32(order_i.max(0), "playlist_items.order_index")?,
                added_at_ms,
            });
        }
    }

    Ok((playlists, items))
}

/// Maps RN v2 named highlight tokens (`yellow | green | blue | orange | purple`) to canonical
/// hex colors while passing through existing `#...` hex codes verbatim.
fn normalize_legacy_highlight_color(raw: &str) -> String {
    match raw.trim().to_ascii_lowercase().as_str() {
        "yellow" => "#FFF3B0".to_owned(),
        "green" => "#B8F0C0".to_owned(),
        "blue" => "#B0D4FF".to_owned(),
        "orange" => "#FFD4B0".to_owned(),
        "purple" => "#D4B0FF".to_owned(),
        other if other.starts_with('#') => raw.trim().to_owned(),
        _ => raw.trim().to_owned(),
    }
}
