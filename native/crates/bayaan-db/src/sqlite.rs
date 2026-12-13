//! Shared SQLite connection helpers, locking, and safe integer conversions.

use std::path::Path;
use std::sync::{Mutex, MutexGuard};

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, OpenFlags};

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
