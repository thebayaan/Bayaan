//! Shared SQLite connection helpers, locking, and safe integer conversions.

use std::ops::Deref;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{Mutex, MutexGuard};

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, ErrorCode, OpenFlags};

/// Opens an existing SQLite database in strict read-only mode.
///
/// Uses `SQLITE_OPEN_READ_ONLY | SQLITE_OPEN_NO_MUTEX` because all connections in
/// `bayaan-db` are synchronized at the Rust layer via `std::sync::Mutex`.
pub(crate) fn open_read_only(path: impl AsRef<Path>) -> BayaanResult<Connection> {
    let path_ref = path.as_ref();
    if !path_ref.exists() {
        return Err(BayaanError::IoError {
            message: format!("database file does not exist: {}", path_ref.display()),
        });
    }
    let flags = OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let conn =
        Connection::open_with_flags(path_ref, flags).map_err(|e| BayaanError::DatabaseError {
            message: format!("failed to open '{}' read-only: {e}", path_ref.display()),
        })?;
    conn.execute_batch(
        "PRAGMA query_only = ON;
         PRAGMA busy_timeout = 5000;",
    )
    .map_err(map_sqlite_err)?;
    Ok(conn)
}

/// A legacy database opened for reading, together with the private copy it was recovered from
/// (removed when the connection is dropped).
pub(crate) struct LegacyDb {
    // Declared first, so the connection closes before its files are removed.
    conn: Connection,
    _copy: Option<PrivateCopy>,
}

impl Deref for LegacyDb {
    type Target = Connection;

    fn deref(&self) -> &Connection {
        &self.conn
    }
}

const PRIVATE_COPY_DIR_PREFIX: &str = ".bayaan-import-";
static PRIVATE_COPY_SEQ: AtomicU64 = AtomicU64::new(0);

/// Directory holding a throwaway copy of a legacy database and its journal.
struct PrivateCopy {
    dir: PathBuf,
}

impl PrivateCopy {
    /// Creates an empty directory beside `source` (on Android the system temp directory is not
    /// writable by apps), or in the system temp directory when that fails.
    fn create(source: &Path) -> BayaanResult<Self> {
        let pid = std::process::id();
        let own_prefix = format!("{PRIVATE_COPY_DIR_PREFIX}{pid}-");
        let name = format!(
            "{own_prefix}{}",
            PRIVATE_COPY_SEQ.fetch_add(1, Ordering::Relaxed)
        );
        if let Some(parent) = source.parent() {
            // Copies left behind by a process that was killed mid-import.
            if let Ok(entries) = std::fs::read_dir(parent) {
                for entry in entries.flatten() {
                    let file_name = entry.file_name();
                    let stale = file_name.to_str().is_some_and(|n| {
                        n.starts_with(PRIVATE_COPY_DIR_PREFIX) && !n.starts_with(&own_prefix)
                    });
                    if stale {
                        let _ = std::fs::remove_dir_all(entry.path());
                    }
                }
            }
            let dir = parent.join(&name);
            if std::fs::create_dir(&dir).is_ok() {
                return Ok(Self { dir });
            }
        }
        let dir = std::env::temp_dir().join(&name);
        std::fs::create_dir(&dir).map_err(|e| BayaanError::IoError {
            message: format!("failed to create '{}': {e}", dir.display()),
        })?;
        Ok(Self { dir })
    }
}

impl Drop for PrivateCopy {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.dir);
    }
}

/// Opens a database written by the React Native app, without ever changing it.
///
/// A process killed while writing leaves a journal that SQLite has to roll back (or a WAL it has
/// to index) before the database can be read, which a read-only connection cannot do. The
/// database and its journal are then copied to a private directory and recovered there, as the
/// old app would have done in place on its next launch.
pub(crate) fn open_legacy_read_only(path: impl AsRef<Path>) -> BayaanResult<LegacyDb> {
    let path_ref = path.as_ref();
    let conn = open_read_only(path_ref)?;
    let probe = conn.query_row("SELECT COUNT(*) FROM sqlite_master", [], |row| {
        row.get::<_, i64>(0)
    });
    match probe {
        Ok(_) => Ok(LegacyDb { conn, _copy: None }),
        Err(rusqlite::Error::SqliteFailure(e, _))
            if matches!(e.code, ErrorCode::ReadOnly | ErrorCode::CannotOpen) =>
        {
            drop(conn);
            open_recovered_copy(path_ref)
        }
        Err(e) => Err(map_sqlite_err(e)),
    }
}

fn open_recovered_copy(source: &Path) -> BayaanResult<LegacyDb> {
    let Some(name) = source.file_name().and_then(|n| n.to_str()) else {
        return Err(BayaanError::IoError {
            message: format!("invalid database path '{}'", source.display()),
        });
    };
    let copy = PrivateCopy::create(source)?;
    let target = copy.dir.join(name);
    for suffix in ["", "-journal", "-wal"] {
        let from = source.with_file_name(format!("{name}{suffix}"));
        if suffix.is_empty() || from.is_file() {
            let to = copy.dir.join(format!("{name}{suffix}"));
            std::fs::copy(&from, &to).map_err(|e| BayaanError::IoError {
                message: format!("failed to copy '{}': {e}", from.display()),
            })?;
        }
    }
    let flags = OpenFlags::SQLITE_OPEN_READ_WRITE | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let conn = Connection::open_with_flags(&target, flags).map_err(map_sqlite_err)?;
    // The first read rolls the journal back.
    conn.query_row("SELECT COUNT(*) FROM sqlite_master", [], |row| {
        row.get::<_, i64>(0)
    })
    .map_err(map_sqlite_err)?;
    conn.execute_batch("PRAGMA query_only = ON;")
        .map_err(map_sqlite_err)?;
    Ok(LegacyDb {
        conn,
        _copy: Some(copy),
    })
}

/// Opens (or creates) a read-write SQLite database in WAL mode with foreign keys enabled.
pub(crate) fn open_read_write_wal(path: impl AsRef<Path>) -> BayaanResult<Connection> {
    let path_ref = path.as_ref();
    if let Some(parent) = path_ref.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to create parent directory '{}': {e}",
                parent.display()
            ),
        })?;
    }
    let flags = OpenFlags::SQLITE_OPEN_READ_WRITE
        | OpenFlags::SQLITE_OPEN_CREATE
        | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let conn =
        Connection::open_with_flags(path_ref, flags).map_err(|e| BayaanError::DatabaseError {
            message: format!("failed to open '{}' read-write: {e}", path_ref.display()),
        })?;
    configure_wal(&conn)?;
    Ok(conn)
}

/// Configures WAL journal mode, foreign-key enforcement, and busy timeout on a read-write DB.
pub(crate) fn configure_wal(conn: &Connection) -> BayaanResult<()> {
    conn.execute_batch(
        "PRAGMA journal_mode = WAL;
         PRAGMA synchronous = NORMAL;
         PRAGMA foreign_keys = ON;
         PRAGMA busy_timeout = 5000;",
    )
    .map_err(map_sqlite_err)?;
    Ok(())
}

/// Converts a `rusqlite::Error` into a `BayaanError::DatabaseError`.
pub(crate) fn map_sqlite_err(err: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: err.to_string(),
    }
}

/// Acquires a mutex guard without panicking on poison.
pub(crate) fn lock_mutex<'a, T>(
    mutex: &'a Mutex<T>,
    db_name: &str,
) -> BayaanResult<MutexGuard<'a, T>> {
    mutex.lock().map_err(|_| BayaanError::DatabaseError {
        message: format!("database '{db_name}' mutex poisoned"),
    })
}

/// Checks whether a table exists in `sqlite_master`.
pub(crate) fn table_exists(conn: &Connection, table: &str) -> BayaanResult<bool> {
    let count: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1",
            [table],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)?;
    Ok(count > 0)
}

/// Checks whether a column exists on a table via `PRAGMA table_info`.
pub(crate) fn column_exists(conn: &Connection, table: &str, column: &str) -> BayaanResult<bool> {
    let sql = format!("PRAGMA table_info(\"{}\")", table.replace('"', "\"\""));
    let mut stmt = conn.prepare(&sql).map_err(map_sqlite_err)?;
    let names = stmt
        .query_map([], |row| row.get::<_, String>(1))
        .map_err(map_sqlite_err)?;
    for name in names {
        if name.map_err(map_sqlite_err)? == column {
            return Ok(true);
        }
    }
    Ok(false)
}

/// Safely converts a SQLite `i64` into `u32`.
pub(crate) fn i64_to_u32(val: i64, field: &str) -> BayaanResult<u32> {
    u32::try_from(val).map_err(|_| BayaanError::DatabaseError {
        message: format!("integer overflow converting {field}={val} to u32"),
    })
}

/// Safely converts a SQLite `i64` into `u16`.
pub(crate) fn i64_to_u16(val: i64, field: &str) -> BayaanResult<u16> {
    u16::try_from(val).map_err(|_| BayaanError::DatabaseError {
        message: format!("integer overflow converting {field}={val} to u16"),
    })
}

/// Safely converts a SQLite `i64` into `u8`.
pub(crate) fn i64_to_u8(val: i64, field: &str) -> BayaanResult<u8> {
    u8::try_from(val).map_err(|_| BayaanError::DatabaseError {
        message: format!("integer overflow converting {field}={val} to u8"),
    })
}

/// Safely converts a SQLite `i64` into `u64` (clamping negative values to 0 when specified).
pub(crate) fn i64_to_u64_clamped(val: i64) -> u64 {
    if val <= 0 { 0 } else { val as u64 }
}

/// Safely creates a `NonZeroUsize` for bounded LRU caches without `unwrap()`.
pub(crate) const fn nonzero_cap(cap: usize) -> std::num::NonZeroUsize {
    match std::num::NonZeroUsize::new(cap) {
        Some(n) => n,
        None => std::num::NonZeroUsize::MIN,
    }
}
