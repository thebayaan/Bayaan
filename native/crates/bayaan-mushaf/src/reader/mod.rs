//! SQLite & JSON Mushaf layout, words, and cross-rewayah readings reader.
//!
//! Supports all verified Bayaan production asset layouts documented in `docs/SCHEMAS.md`:
//! - 604-page Madani (`Madani1405`, `Madani1421` via `digital-khatt-15-lines.db`; `Madani1441` via `qcf-pages.json`)
//! - 604-page IndoPak (`digital-khatt-15-lines.db` + `digital-khatt-v2.db`, rendered with `DigitalKhattIndoPak.otf`)
//! - 604-page QCF (`qcf-pages.json`, or `qpc-mushaf-layout.db` without it, + Digital Khatt words)
//! - All 8 Digital Khatt Rewayat word databases (`digital-khatt-v2.db`, `dk_words_*.db`)
//! - Cross-rewayah word comparison index (`dk_readings.db`)

use bayaan_models::{BayaanError, BayaanResult, MushafScript, RewayahId};
use rusqlite::Connection;
use std::path::Path;
use std::sync::{Arc, Mutex};

mod assets_backend;
mod lookups;
mod page_assembly;
mod page_loading;
mod paths;
mod pool;
mod qcf_layout;
mod queries;
mod readings;
#[cfg(test)]
mod tests;
mod types;
mod units_cache;

use assets_backend::*;
use page_assembly::*;
use paths::*;
use pool::*;
use qcf_layout::*;
use queries::*;
use readings::*;
pub use types::{
    MemberReadingOverride, MushafLayoutInfo, ReadingGroup, ReadingGroupKind, ReadingsDbInfo,
    WordReadingSlot,
};
pub use units_cache::{BoundedRewayahUnitsCache, REWAYAH_UNITS_CACHE_CAPACITY};

/// Arabic End-of-Ayah ornament codepoint (`U+06DD`).
const ARABIC_END_OF_AYAH: char = '\u{06DD}';

struct SinglePairConnectionsBackend {
    script: MushafScript,
    rewayah: RewayahId,
    layout_conn: Mutex<Connection>,
    words_conn: Mutex<Connection>,
    readings_conn: Option<Mutex<Connection>>,
}

struct SingleFilePoolsBackend {
    script: MushafScript,
    rewayah: RewayahId,
    layout_pool: Arc<SqliteConnectionPool>,
    words_pool: Arc<SqliteConnectionPool>,
    readings_pool: Option<Arc<SqliteConnectionPool>>,
}

enum ReaderBackend {
    /// Root `mushaf/` assets directory (`assets-linked/mushaf`) with lazy pooled read-only DBs.
    AssetsDir(Box<AssetsDirBackend>),
    /// Explicit single-pair file-backed SQLite pools (concurrent read-only handles).
    SingleFilePools(SingleFilePoolsBackend),
    /// Explicit caller-provided SQLite connections (e.g. synthetic in-memory DBs in tests).
    SinglePairConnections(Box<SinglePairConnectionsBackend>),
}

/// Read-only Mushaf layout, word, and cross-rewayah readings database engine.
///
/// Safe to share across threads (`Send + Sync`); read-only SQLite handles are pooled
/// per database file so concurrent Mushaf page loads execute in parallel without
/// serializing on a single coarse reader mutex.
pub struct MushafReader {
    backend: ReaderBackend,
}

impl MushafReader {
    /// Opens a Mushaf reader rooted at Bayaan's `mushaf/` assets directory
    /// (e.g. `assets-linked/mushaf`).
    ///
    /// Databases are opened lazily on first query so constructing a reader does
    /// not pay file-descriptor or page-cache overhead for unused scripts or rewayat.
    pub fn open_assets_dir(mushaf_dir: impl AsRef<Path>) -> BayaanResult<Self> {
        Self::open_assets_dir_with_qcf_pages(mushaf_dir, None)
    }

    /// Opens a Mushaf reader rooted at `mushaf_dir` with an optional explicit path to
    /// `qcf-pages.json` (used when `qcf-pages.json` lives outside `mushaf_dir/qcf/`, e.g.
    /// staged `bayaan_data/data/qcf-pages.json`).
    pub fn open_assets_dir_with_qcf_pages(
        mushaf_dir: impl AsRef<Path>,
        qcf_pages_path: Option<&Path>,
    ) -> BayaanResult<Self> {
        let root = mushaf_dir.as_ref().to_path_buf();
        if !root.is_dir() {
            return Err(BayaanError::NotFound {
                entity: "mushaf assets directory".to_owned(),
                key: root.display().to_string(),
            });
        }
        Ok(Self {
            backend: ReaderBackend::AssetsDir(Box::new(AssetsDirBackend::new(
                root,
                qcf_pages_path.map(Path::to_path_buf),
            ))),
        })
    }

    /// Opens a Mushaf reader bound directly to explicit layout and words SQLite files.
    pub fn open_sqlite(
        script: MushafScript,
        rewayah: RewayahId,
        layout_db_path: impl AsRef<Path>,
        words_db_path: impl AsRef<Path>,
    ) -> BayaanResult<Self> {
        Self::open_sqlite_with_readings(script, rewayah, layout_db_path, words_db_path, None)
    }

    /// Opens a Mushaf reader from explicit layout, words, and optional `dk_readings.db` files.
    pub fn open_sqlite_with_readings(
        script: MushafScript,
        rewayah: RewayahId,
        layout_db_path: impl AsRef<Path>,
        words_db_path: impl AsRef<Path>,
        readings_db_path: Option<&Path>,
    ) -> BayaanResult<Self> {
        let layout_path = layout_db_path.as_ref().to_path_buf();
        let words_path = words_db_path.as_ref().to_path_buf();
        let layout_conn = open_readonly_sqlite(&layout_path)?;
        let words_conn = open_readonly_sqlite(&words_path)?;
        let readings_pool = match readings_db_path {
            Some(p) => {
                let conn = open_readonly_sqlite(p)?;
                Some(Arc::new(SqliteConnectionPool::with_initial(
                    p.to_path_buf(),
                    conn,
                    MAX_IDLE_CONNS_PER_DB,
                )))
            }
            None => None,
        };
        Ok(Self {
            backend: ReaderBackend::SingleFilePools(SingleFilePoolsBackend {
                script,
                rewayah,
                layout_pool: Arc::new(SqliteConnectionPool::with_initial(
                    layout_path,
                    layout_conn,
                    MAX_IDLE_CONNS_PER_DB,
                )),
                words_pool: Arc::new(SqliteConnectionPool::with_initial(
                    words_path,
                    words_conn,
                    MAX_IDLE_CONNS_PER_DB,
                )),
                readings_pool,
            }),
        })
    }

    /// Creates a Mushaf reader backed by caller-provided SQLite connections
    /// (ideal for synthetic in-memory unit tests).
    pub fn from_connections(
        script: MushafScript,
        rewayah: RewayahId,
        layout_conn: Connection,
        words_conn: Connection,
        readings_conn: Option<Connection>,
    ) -> Self {
        Self {
            backend: ReaderBackend::SinglePairConnections(Box::new(SinglePairConnectionsBackend {
                script,
                rewayah,
                layout_conn: Mutex::new(layout_conn),
                words_conn: Mutex::new(words_conn),
                readings_conn: readings_conn.map(Mutex::new),
            })),
        }
    }

    /// Releases idle pooled read-only SQLite handles (called on OS memory warnings).
    ///
    /// Returns the number of idle connections closed.
    pub fn shrink_pools(&self) -> usize {
        match &self.backend {
            ReaderBackend::AssetsDir(dir) => dir.shrink_pools(),
            ReaderBackend::SingleFilePools(pools) => {
                let mut closed = pools.layout_pool.shrink_idle() + pools.words_pool.shrink_idle();
                if let Some(ref rp) = pools.readings_pool {
                    closed += rp.shrink_idle();
                }
                closed
            }
            ReaderBackend::SinglePairConnections(_) => 0,
        }
    }
}

fn validate_single_script(expected: MushafScript, requested: MushafScript) -> BayaanResult<()> {
    if expected != requested {
        return Err(BayaanError::InvalidArgument {
            message: format!("reader opened for {expected:?}, requested {requested:?}"),
        });
    }
    Ok(())
}

fn validate_single_pair(
    expected_script: MushafScript,
    expected_rewayah: RewayahId,
    requested_script: MushafScript,
    requested_rewayah: RewayahId,
) -> BayaanResult<()> {
    validate_single_script(expected_script, requested_script)?;
    if expected_rewayah != requested_rewayah {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "reader opened for {expected_rewayah:?}, requested {requested_rewayah:?}"
            ),
        });
    }
    Ok(())
}
