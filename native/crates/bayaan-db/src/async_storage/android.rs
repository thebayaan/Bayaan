//! Reader and writer of the Android `RKStorage` SQLite database.

use std::collections::BTreeMap;
use std::path::Path;

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, OpenFlags, types::ValueRef};

use super::*;
use crate::sqlite::open_legacy_read_only;

// ── Android RKStorage SQLite Reader & Writer ─────────────────────────────────

/// Reads an Android React Native `RKStorage` SQLite database (`catalystLocalStorage` table)
/// in strict `SQLITE_OPEN_READ_ONLY` mode with `PRAGMA query_only = ON`, recovering a private copy
/// when the old app was killed while writing.
///
/// - Never creates, mutates, or touches the source SQLite database file.
/// - Returns `Ok(BTreeMap::new())` if the database is valid SQLite without a `catalystLocalStorage`
///   table (fresh/empty DB).
/// - Returns `Err(BayaanError::IoError)` if `db_path` does not exist.
/// - Returns `Err(BayaanError::DatabaseError)` if `db_path` is corrupt/not a SQLite DB.
pub fn read_android_rk_storage(db_path: &Path) -> BayaanResult<BTreeMap<String, String>> {
    if !db_path.is_file() {
        return Err(BayaanError::IoError {
            message: format!(
                "Android RKStorage database file does not exist: {}",
                db_path.display()
            ),
        });
    }

    let conn = open_legacy_read_only(db_path)?;

    let table_present: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = ?1",
            [ANDROID_RK_STORAGE_TABLE],
            |row| row.get(0),
        )
        .map_err(map_sqlite_err)?;
    if table_present == 0 {
        return Ok(BTreeMap::new());
    }

    let mut stmt = conn
        .prepare("SELECT key, value FROM catalystLocalStorage")
        .map_err(map_sqlite_err)?;

    let mut out = BTreeMap::new();
    let mut rows = stmt.query([]).map_err(map_sqlite_err)?;
    while let Some(row) = rows.next().map_err(map_sqlite_err)? {
        let key_opt = match row.get_ref(0).map_err(map_sqlite_err)? {
            ValueRef::Text(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Blob(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Integer(i) => Some(i.to_string()),
            ValueRef::Real(f) => Some(f.to_string()),
            ValueRef::Null => None,
        };
        let Some(key) = key_opt else {
            continue;
        };

        let val_opt = match row.get_ref(1).map_err(map_sqlite_err)? {
            ValueRef::Text(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Blob(bytes) => std::str::from_utf8(bytes).ok().map(str::to_owned),
            ValueRef::Integer(i) => Some(i.to_string()),
            ValueRef::Real(f) => Some(f.to_string()),
            ValueRef::Null => None,
        };
        if let Some(val) = val_opt {
            out.insert(key, val);
        }
    }

    Ok(out)
}

/// Synthesizes an authentic Android `RKStorage` SQLite DB (`catalystLocalStorage`) for tests/fixtures.
pub fn write_android_rk_storage(
    db_path: &Path,
    entries: &BTreeMap<String, String>,
) -> BayaanResult<()> {
    if let Some(parent) = db_path.parent()
        && !parent.as_os_str().is_empty()
    {
        std::fs::create_dir_all(parent).map_err(|e| BayaanError::IoError {
            message: format!(
                "failed to create RKStorage parent dir '{}': {e}",
                parent.display()
            ),
        })?;
    }

    let flags = OpenFlags::SQLITE_OPEN_READ_WRITE
        | OpenFlags::SQLITE_OPEN_CREATE
        | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    let mut conn =
        Connection::open_with_flags(db_path, flags).map_err(|e| BayaanError::DatabaseError {
            message: format!(
                "failed to open Android RKStorage '{}' for writing: {e}",
                db_path.display()
            ),
        })?;

    conn.execute_batch(
        "CREATE TABLE IF NOT EXISTS catalystLocalStorage (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
         );",
    )
    .map_err(map_sqlite_err)?;

    let tx = conn.transaction().map_err(map_sqlite_err)?;
    {
        let mut stmt = tx
            .prepare("INSERT OR REPLACE INTO catalystLocalStorage (key, value) VALUES (?1, ?2)")
            .map_err(map_sqlite_err)?;
        for (key, value) in entries {
            stmt.execute((key, value)).map_err(map_sqlite_err)?;
        }
    }
    tx.commit().map_err(map_sqlite_err)?;
    Ok(())
}

fn map_sqlite_err(err: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: err.to_string(),
    }
}
