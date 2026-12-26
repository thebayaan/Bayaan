//! Read-only SQLite connection pooling and connection helpers.

use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::{Connection, OpenFlags};
use std::ops::Deref;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};

/// Maximum number of idle read-only SQLite connections retained per database path.
pub(super) const MAX_IDLE_CONNS_PER_DB: usize = 4;

/// Thread-safe pool of read-only SQLite connections for a single database file.
///
/// Connections are checked out exclusively for the duration of a query (satisfying
/// `SQLITE_OPEN_NO_MUTEX` single-thread-per-handle semantics) and returned on drop.
/// Opening a new read-only handle on contention happens OUTSIDE the idle-list mutex
/// so concurrent Mushaf readers never serialize on SQLite I/O.
pub(super) struct SqliteConnectionPool {
    path: PathBuf,
    idle: Mutex<Vec<Connection>>,
    max_idle: usize,
}

impl SqliteConnectionPool {
    pub(super) fn new(path: PathBuf, max_idle: usize) -> Self {
        Self {
            path,
            idle: Mutex::new(Vec::with_capacity(max_idle)),
            max_idle,
        }
    }

    pub(super) fn with_initial(path: PathBuf, conn: Connection, max_idle: usize) -> Self {
        let mut idle = Vec::with_capacity(max_idle);
        idle.push(conn);
        Self {
            path,
            idle: Mutex::new(idle),
            max_idle,
        }
    }

    pub(super) fn checkout(self: &Arc<Self>) -> BayaanResult<PooledConnection> {
        let cached = {
            let mut guard = self.idle.lock().map_err(|_| BayaanError::DatabaseError {
                message: "mushaf sqlite pool mutex poisoned".to_owned(),
            })?;
            guard.pop()
        };
        // Open outside any mutex so concurrent readers proceed in parallel.
        let conn = match cached {
            Some(c) => c,
            None => open_readonly_sqlite(&self.path)?,
        };
        Ok(PooledConnection {
            pool: Arc::clone(self),
            conn: Some(conn),
        })
    }

    pub(super) fn shrink_idle(&self) -> usize {
        match self.idle.lock() {
            Ok(mut guard) => {
                let count = guard.len();
                guard.clear();
                count
            }
            Err(_) => 0,
        }
    }
}

pub(super) struct PooledConnection {
    pool: Arc<SqliteConnectionPool>,
    conn: Option<Connection>,
}

impl Deref for PooledConnection {
    type Target = Connection;

    fn deref(&self) -> &Self::Target {
        // `conn` is always `Some` until `Drop` takes it.
        match self.conn.as_ref() {
            Some(c) => c,
            None => unreachable!("PooledConnection accessed after drop"),
        }
    }
}

impl Drop for PooledConnection {
    fn drop(&mut self) {
        if let Some(conn) = self.conn.take()
            && let Ok(mut guard) = self.pool.idle.lock()
            && guard.len() < self.pool.max_idle
        {
            guard.push(conn);
        }
    }
}

pub(super) fn lock_conn<'a>(
    mutex: &'a Mutex<Connection>,
    label: &str,
) -> BayaanResult<std::sync::MutexGuard<'a, Connection>> {
    mutex.lock().map_err(|_| BayaanError::DatabaseError {
        message: format!("mushaf {label} sqlite mutex poisoned"),
    })
}

pub(super) fn open_readonly_sqlite(path: &Path) -> BayaanResult<Connection> {
    if !path.is_file() {
        return Err(BayaanError::NotFound {
            entity: "mushaf sqlite database".to_owned(),
            key: path.display().to_string(),
        });
    }
    let flags = OpenFlags::SQLITE_OPEN_READ_ONLY | OpenFlags::SQLITE_OPEN_NO_MUTEX;
    Connection::open_with_flags(path, flags).map_err(|e| BayaanError::DatabaseError {
        message: format!("failed to open '{}': {e}", path.display()),
    })
}

pub(super) fn map_sqlite_err(err: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: err.to_string(),
    }
}
