//! WAL-mode read/write SQLite store for user data (`UserDb`) + non-destructive RN v2 migrator.
//!
//! Configured with `PRAGMA journal_mode = WAL`, `PRAGMA foreign_keys = ON`, and versioned
//! schema migrations tracked via `PRAGMA user_version`.

use self::schema::run_migrations;
use crate::sqlite::{
    configure_wal, i64_to_u32, lock_mutex, map_sqlite_err, open_read_only, open_read_write_wal,
};
use bayaan_models::BayaanResult;
use rusqlite::{Connection, OptionalExtension};
use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::sync::atomic::{AtomicUsize, Ordering};

mod annotations;
mod downloads;
mod favorite_reciters;
mod playlists;
mod reading_progress;
mod rn_v2_import;
mod schema;

pub(crate) use annotations::{read_highlights_pub, read_notes_pub};
pub use downloads::DownloadedSurah;
pub use favorite_reciters::FavoriteReciter;
pub use playlists::{UserPlaylist, UserPlaylistItem};
pub use reading_progress::ReadingProgress;
pub use rn_v2_import::V2MigrationReport;

/// Current SQLite `PRAGMA user_version` for [`UserDb`].
pub const USER_DB_SCHEMA_VERSION: u32 = 3;

/// Maximum number of idle WAL read-only connections kept warm per file-backed [`UserDb`].
pub const USER_DB_READ_POOL_CAPACITY: usize = 4;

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
}
