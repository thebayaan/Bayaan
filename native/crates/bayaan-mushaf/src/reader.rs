//! SQLite & JSON Mushaf layout, words, and cross-rewayah readings reader.
//!
//! Supports all verified Bayaan production asset layouts documented in `docs/SCHEMAS.md`:
//! - 604-page Madani (`Madani1405`, `Madani1421` via `digital-khatt-15-lines.db`; `Madani1441` via `qcf-pages.json`)
//! - 604-page IndoPak (`digital-khatt-15-lines.db` + `digital-khatt-v2.db`, rendered with `DigitalKhattIndoPak.otf`)
//! - 604-page QCF (`qcf-pages.json`, or `qpc-mushaf-layout.db` without it, + Digital Khatt words)
//! - All 8 Digital Khatt Rewayat word databases (`digital-khatt-v2.db`, `dk_words_*.db`)
//! - Cross-rewayah word comparison index (`dk_readings.db`)

use std::collections::HashMap;
use std::fs;
use std::num::NonZeroUsize;
use std::ops::Deref;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex, RwLock};

use bayaan_models::{
    BayaanError, BayaanResult, MushafLine, MushafLineType, MushafRenderer, MushafScript,
    MushafWord, PageLayout, RewayahId, VerseKey,
};
use bayaan_quran::{RewayahVerseUnits, VerseUnitSlot};
use lru::LruCache;
use rusqlite::types::ValueRef;
use rusqlite::{Connection, OpenFlags, OptionalExtension, Row, params};
use serde::{Deserialize, Serialize};

use crate::metadata::{hizb_for_page, juz_for_page};
use crate::rewayah_overlays::{
    RendererResolution, RewayahBasmalaOverlay, RewayahDiffOverlay, resolve_renderer_for_rewayah,
};

/// Arabic End-of-Ayah ornament codepoint (`U+06DD`).
const ARABIC_END_OF_AYAH: char = '\u{06DD}';

/// Default maximum number of `(RewayahId, surah)` verse-unit indices retained in LRU memory.
pub const REWAYAH_UNITS_CACHE_CAPACITY: usize = 32;

/// Strictly bounded LRU cache of derived [`RewayahVerseUnits`] keyed by `(RewayahId, surah)`.
///
/// Prevents unbounded memory growth across multi-rewayah / multi-surah sessions and supports
/// clean eviction under OS memory pressure.
pub struct BoundedRewayahUnitsCache {
    cache: LruCache<(RewayahId, u16), Arc<RewayahVerseUnits>>,
}

impl Default for BoundedRewayahUnitsCache {
    fn default() -> Self {
        Self::new(REWAYAH_UNITS_CACHE_CAPACITY)
    }
}

impl BoundedRewayahUnitsCache {
    pub fn new(capacity: usize) -> Self {
        let cap = NonZeroUsize::new(capacity.max(1)).unwrap_or(NonZeroUsize::MIN);
        Self {
            cache: LruCache::new(cap),
        }
    }

    pub fn get(&mut self, key: &(RewayahId, u16)) -> Option<Arc<RewayahVerseUnits>> {
        self.cache.get(key).cloned()
    }

    pub fn insert(
        &mut self,
        key: (RewayahId, u16),
        units: Arc<RewayahVerseUnits>,
    ) -> Arc<RewayahVerseUnits> {
        self.cache.put(key, Arc::clone(&units));
        units
    }

    pub fn len(&self) -> usize {
        self.cache.len()
    }

    pub fn capacity(&self) -> usize {
        self.cache.cap().get()
    }

    pub fn is_empty(&self) -> bool {
        self.cache.is_empty()
    }

    pub fn clear(&mut self) -> usize {
        let count = self.cache.len();
        self.cache.clear();
        count
    }
}

/// Metadata row from a Mushaf layout SQLite database's `info` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MushafLayoutInfo {
    pub name: String,
    pub number_of_pages: u16,
    pub lines_per_page: u8,
    pub font_name: String,
}

/// Metadata from `dk_readings.db`'s `info` table.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingsDbInfo {
    pub format: u32,
    pub rewayat: Vec<RewayahId>,
}

/// Group classification inside a `dk_readings.db` slot (`g[][0]`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ReadingGroupKind {
    /// Reads identically to Hafs (`"h"`).
    AsHafs,
    /// Differs from Hafs (`"d"`).
    Differs,
    /// Word omitted / not read (`"o"`).
    Omitted,
}

/// Grouped rewayat sharing one span text in `dk_readings.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingGroup {
    pub kind: ReadingGroupKind,
    pub text: String,
    pub members: Vec<RewayahId>,
}

/// Per-rewayah override metadata in `dk_readings.db` (`m[member_idx]`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct MemberReadingOverride {
    pub rewayah: RewayahId,
    pub own_text: Option<String>,
    pub silah_indices: Vec<u16>,
    pub verse_end_override: Option<i32>,
    pub word_count_override: Option<u16>,
}

/// Decoded cross-rewayah reading record for one Hafs word slot from `dk_readings.db`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordReadingSlot {
    pub verse_key: VerseKey,
    pub position: u16,
    pub word_id: u32,
    pub texts: Vec<String>,
    pub groups: Vec<ReadingGroup>,
    pub member_overrides: Vec<MemberReadingOverride>,
    pub merged_span: Option<(u32, u32)>,
    pub unnumbered_basmala_members: Vec<RewayahId>,
}

/// Internal raw row read from a SQLite `pages` table.
#[derive(Debug, Clone)]
struct RawPageLine {
    line_number: u8,
    line_type: MushafLineType,
    is_centered: bool,
    first_word_id: Option<u32>,
    last_word_id: Option<u32>,
    surah_number: Option<u16>,
}

/// Internal raw word read from a SQLite `words` table.
#[derive(Debug, Clone)]
struct RawWordRow {
    id: u32,
    location: String,
    surah: u16,
    ayah: u16,
    word: u16,
    text: String,
}

/// Compact schema matching `qcf/qcf-pages.json` (`format: 2`).
#[derive(Debug, Deserialize)]
struct QcfPagesFile {
    #[allow(dead_code)]
    format: u32,
    layout: String,
    pages: Vec<QcfPageEntry>,
}

#[derive(Debug, Deserialize)]
struct QcfPageEntry {
    p: u16,
    l: Vec<QcfLineEntry>,
}

#[derive(Debug, Deserialize)]
struct QcfLineEntry {
    n: u8,
    k: String,
    #[serde(default)]
    c: Option<u8>,
    #[serde(default)]
    s: Option<u16>,
    #[serde(default)]
    w: Option<Vec<(u32, String, String)>>,
}

/// Raw JSON shape of `dk_readings.db` `slots.data`.
#[derive(Debug, Deserialize)]
struct RawReadingsData {
    t: Vec<String>,
    g: Vec<(String, usize, Vec<u8>)>,
    #[serde(default)]
    m: HashMap<String, RawMemberOverride>,
    #[serde(default)]
    span: Option<[u32; 2]>,
    #[serde(default)]
    u: Option<Vec<u8>>,
}

#[derive(Debug, Deserialize)]
struct RawMemberOverride {
    #[serde(default)]
    x: Option<usize>,
    #[serde(default)]
    s: Option<Vec<u16>>,
    #[serde(default)]
    v: Option<i32>,
    #[serde(default)]
    w: Option<u16>,
}

/// Maximum number of idle read-only SQLite connections retained per database path.
const MAX_IDLE_CONNS_PER_DB: usize = 4;

/// Thread-safe pool of read-only SQLite connections for a single database file.
///
/// Connections are checked out exclusively for the duration of a query (satisfying
/// `SQLITE_OPEN_NO_MUTEX` single-thread-per-handle semantics) and returned on drop.
/// Opening a new read-only handle on contention happens OUTSIDE the idle-list mutex
/// so concurrent Mushaf readers never serialize on SQLite I/O.
struct SqliteConnectionPool {
    path: PathBuf,
    idle: Mutex<Vec<Connection>>,
    max_idle: usize,
}

impl SqliteConnectionPool {
    fn new(path: PathBuf, max_idle: usize) -> Self {
        Self {
            path,
            idle: Mutex::new(Vec::with_capacity(max_idle)),
            max_idle,
        }
    }

    fn with_initial(path: PathBuf, conn: Connection, max_idle: usize) -> Self {
        let mut idle = Vec::with_capacity(max_idle);
        idle.push(conn);
        Self {
            path,
            idle: Mutex::new(idle),
            max_idle,
        }
    }

    fn checkout(self: &Arc<Self>) -> BayaanResult<PooledConnection> {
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

    fn shrink_idle(&self) -> usize {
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

struct PooledConnection {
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

struct AssetsDirBackend {
    root: PathBuf,
    qcf_pages_override: Option<PathBuf>,
    pools: RwLock<HashMap<PathBuf, Arc<SqliteConnectionPool>>>,
    qcf_pages: RwLock<Option<Arc<QcfPagesFile>>>,
    rewayah_basmalas: RwLock<HashMap<RewayahId, Arc<RewayahBasmalaOverlay>>>,
    rewayah_diffs: RwLock<HashMap<RewayahId, Arc<RewayahDiffOverlay>>>,
    rewayah_units: Mutex<BoundedRewayahUnitsCache>,
}

impl AssetsDirBackend {
    fn new(root: PathBuf, qcf_pages_override: Option<PathBuf>) -> Self {
        Self {
            root,
            qcf_pages_override,
            pools: RwLock::new(HashMap::new()),
            qcf_pages: RwLock::new(None),
            rewayah_basmalas: RwLock::new(HashMap::new()),
            rewayah_diffs: RwLock::new(HashMap::new()),
            rewayah_units: Mutex::new(BoundedRewayahUnitsCache::default()),
        }
    }

    fn resolve_overlay_json_path(&self, filename: &str) -> Option<PathBuf> {
        let in_dk = self.root.join("digitalkhatt").join(filename);
        if in_dk.is_file() {
            return Some(in_dk);
        }
        let in_root = self.root.join(filename);
        if in_root.is_file() {
            return Some(in_root);
        }
        if let Some(parent) = self.root.parent() {
            for cand in [
                parent.join("data").join(filename),
                parent.join("digitalkhatt").join(filename),
                parent.join(filename),
            ] {
                if cand.is_file() {
                    return Some(cand);
                }
            }
            if let Some(grandparent) = parent.parent() {
                for cand in [
                    grandparent.join("data").join(filename),
                    grandparent.join("digitalkhatt").join(filename),
                ] {
                    if cand.is_file() {
                        return Some(cand);
                    }
                }
            }
        }
        None
    }

    fn load_rewayah_basmala(&self, rewayah: RewayahId) -> Arc<RewayahBasmalaOverlay> {
        if let Ok(guard) = self.rewayah_basmalas.read()
            && let Some(cached) = guard.get(&rewayah)
        {
            return Arc::clone(cached);
        }

        let loaded = if rewayah == RewayahId::Hafs {
            Arc::new(RewayahBasmalaOverlay::hafs_builtin())
        } else if let Some(prefix) = rewayah.overlay_prefix()
            && let Some(path) = self.resolve_overlay_json_path(&format!("{prefix}-basmala.json"))
            && let Ok(parsed) = RewayahBasmalaOverlay::from_file(rewayah, &path)
        {
            Arc::new(parsed)
        } else {
            Arc::new(RewayahBasmalaOverlay::hafs_builtin())
        };

        if let Ok(mut guard) = self.rewayah_basmalas.write() {
            return Arc::clone(guard.entry(rewayah).or_insert_with(|| Arc::clone(&loaded)));
        }
        loaded
    }

    fn load_rewayah_diff(&self, rewayah: RewayahId) -> Arc<RewayahDiffOverlay> {
        if let Ok(guard) = self.rewayah_diffs.read()
            && let Some(cached) = guard.get(&rewayah)
        {
            return Arc::clone(cached);
        }

        let loaded = if rewayah == RewayahId::Hafs {
            Arc::new(RewayahDiffOverlay::empty(rewayah))
        } else if let Some(prefix) = rewayah.overlay_prefix()
            && let Some(path) = self.resolve_overlay_json_path(&format!("{prefix}-diff.json"))
            && let Ok(parsed) = RewayahDiffOverlay::from_file(rewayah, &path)
        {
            Arc::new(parsed)
        } else {
            Arc::new(RewayahDiffOverlay::empty(rewayah))
        };

        if let Ok(mut guard) = self.rewayah_diffs.write() {
            return Arc::clone(guard.entry(rewayah).or_insert_with(|| Arc::clone(&loaded)));
        }
        loaded
    }

    fn load_rewayah_verse_units(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if !(1..=114).contains(&surah) {
            return Err(BayaanError::InvalidSurah { surah });
        }
        if let Ok(mut guard) = self.rewayah_units.lock()
            && let Some(cached) = guard.get(&(rewayah, surah))
        {
            return Ok(cached);
        }

        let words_path = resolve_words_db_path(&self.root, MushafScript::Madani1421, rewayah)?;
        let slots = {
            let conn = self.checkout_path(&words_path)?;
            query_surah_verse_unit_slots(&conn, &[surah])?
        };
        let built = Arc::new(RewayahVerseUnits::build(
            rewayah,
            &slots,
            format!("{}:{surah}", rewayah.canonical_slug()),
        )?);

        if let Ok(mut guard) = self.rewayah_units.lock() {
            if let Some(existing) = guard.get(&(rewayah, surah)) {
                return Ok(existing);
            }
            return Ok(guard.insert((rewayah, surah), built));
        }
        Ok(built)
    }

    fn load_rewayah_verse_units_for_surahs(
        &self,
        rewayah: RewayahId,
        surahs: &[u16],
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if surahs.len() == 1 {
            return self.load_rewayah_verse_units(rewayah, surahs[0]);
        }
        let mut sorted: Vec<u16> = surahs
            .iter()
            .copied()
            .filter(|s| (1..=114).contains(s))
            .collect();
        sorted.sort_unstable();
        sorted.dedup();
        if sorted.len() == 1 {
            return self.load_rewayah_verse_units(rewayah, sorted[0]);
        }
        let words_path = resolve_words_db_path(&self.root, MushafScript::Madani1421, rewayah)?;
        let slots = {
            let conn = self.checkout_path(&words_path)?;
            query_surah_verse_unit_slots(&conn, &sorted)?
        };
        let key = format!(
            "{}:{}",
            rewayah.canonical_slug(),
            sorted
                .iter()
                .map(u16::to_string)
                .collect::<Vec<_>>()
                .join(",")
        );
        Ok(Arc::new(RewayahVerseUnits::build(rewayah, &slots, key)?))
    }

    /// Resolves `qcf-pages.json` across both legacy `mushaf/qcf/qcf-pages.json` and
    /// canonical staged `bayaan_data/data/qcf-pages.json` layouts (plus explicit override).
    fn resolve_qcf_pages_path(&self) -> Option<PathBuf> {
        if let Some(ref p) = self.qcf_pages_override
            && p.is_file()
        {
            return Some(p.clone());
        }
        let direct = self.root.join("qcf").join("qcf-pages.json");
        if direct.is_file() {
            return Some(direct);
        }
        let in_root = self.root.join("qcf-pages.json");
        if in_root.is_file() {
            return Some(in_root);
        }
        if let Some(parent) = self.root.parent() {
            for cand in [
                parent.join("data").join("qcf-pages.json"),
                parent.join("qcf-pages.json"),
            ] {
                if cand.is_file() {
                    return Some(cand);
                }
            }
            if let Some(grandparent) = parent.parent() {
                for cand in [
                    grandparent.join("data").join("qcf-pages.json"),
                    grandparent.join("qcf-pages.json"),
                ] {
                    if cand.is_file() {
                        return Some(cand);
                    }
                }
            }
        }
        None
    }

    fn checkout_path(&self, path: &Path) -> BayaanResult<PooledConnection> {
        if let Some(pool) = self
            .pools
            .read()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf reader pools rwlock poisoned".to_owned(),
            })?
            .get(path)
            .cloned()
        {
            return pool.checkout();
        }

        if !path.is_file() {
            return Err(BayaanError::NotFound {
                entity: "mushaf sqlite database".to_owned(),
                key: path.display().to_string(),
            });
        }

        let pool = {
            let mut guard = self.pools.write().map_err(|_| BayaanError::DatabaseError {
                message: "mushaf reader pools rwlock poisoned".to_owned(),
            })?;
            Arc::clone(guard.entry(path.to_path_buf()).or_insert_with(|| {
                Arc::new(SqliteConnectionPool::new(
                    path.to_path_buf(),
                    MAX_IDLE_CONNS_PER_DB,
                ))
            }))
        };
        pool.checkout()
    }

    fn load_qcf_pages(&self, qcf_path: &Path) -> BayaanResult<Arc<QcfPagesFile>> {
        if let Some(existing) = self
            .qcf_pages
            .read()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf qcf_pages rwlock poisoned".to_owned(),
            })?
            .as_ref()
            .cloned()
        {
            return Ok(existing);
        }

        // Read & parse JSON outside any lock.
        let raw = fs::read_to_string(qcf_path).map_err(|e| BayaanError::IoError {
            message: format!("failed to read '{}': {e}", qcf_path.display()),
        })?;
        let parsed: QcfPagesFile =
            serde_json::from_str(&raw).map_err(|e| BayaanError::SerializationError {
                message: format!("failed to parse '{}': {e}", qcf_path.display()),
            })?;
        let arc = Arc::new(parsed);

        let mut guard = self
            .qcf_pages
            .write()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf qcf_pages rwlock poisoned".to_owned(),
            })?;
        Ok(Arc::clone(guard.get_or_insert(arc)))
    }

    fn shrink_pools(&self) -> usize {
        if let Ok(mut units) = self.rewayah_units.lock() {
            units.clear();
        }
        let pools: Vec<Arc<SqliteConnectionPool>> = match self.pools.read() {
            Ok(guard) => guard.values().cloned().collect(),
            Err(_) => return 0,
        };
        pools.into_iter().map(|p| p.shrink_idle()).sum()
    }
}

struct SingleFilePoolsBackend {
    script: MushafScript,
    rewayah: RewayahId,
    layout_pool: Arc<SqliteConnectionPool>,
    words_pool: Arc<SqliteConnectionPool>,
    readings_pool: Option<Arc<SqliteConnectionPool>>,
}

struct SinglePairConnectionsBackend {
    script: MushafScript,
    rewayah: RewayahId,
    layout_conn: Mutex<Connection>,
    words_conn: Mutex<Connection>,
    readings_conn: Option<Mutex<Connection>>,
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

    /// Builds a structured [`PageLayout`] for `(script, rewayah, page_number)`.
    pub fn load_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<PageLayout> {
        script.validate_page(page_number)?;

        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                validate_single_pair(pair.script, pair.rewayah, script, rewayah)?;
                let raw_lines = {
                    let conn = lock_conn(&pair.layout_conn, "layout")?;
                    query_raw_page_lines(&conn, page_number)?
                };
                let words_conn = lock_conn(&pair.words_conn, "words")?;
                assemble_page_layout(raw_lines, &words_conn, script, rewayah, page_number)
            }
            ReaderBackend::SingleFilePools(pair) => {
                validate_single_pair(pair.script, pair.rewayah, script, rewayah)?;
                let raw_lines = {
                    let layout_conn = pair.layout_pool.checkout()?;
                    query_raw_page_lines(&layout_conn, page_number)?
                };
                let words_conn = pair.words_pool.checkout()?;
                assemble_page_layout(raw_lines, &words_conn, script, rewayah, page_number)
            }
            ReaderBackend::AssetsDir(dir) => {
                // Enforce origin/develop Hafs-only gating & non-Hafs DK fallback:
                // - QcfV2 + non-Hafs -> automatic 604p Digital Khatt Madani fallback.
                // - IndoPak + non-Hafs -> Hafs-only gated to 604p Digital Khatt Madani.
                let effective_script = if rewayah != RewayahId::Hafs
                    && matches!(script, MushafScript::QcfV2 | MushafScript::IndoPak)
                {
                    MushafScript::Madani1421.validate_page(page_number)?;
                    MushafScript::Madani1421
                } else {
                    script
                };

                if uses_qcf_json_layout(effective_script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    let words_conn = resolve_words_db_path(&dir.root, effective_script, rewayah)
                        .or_else(|_| {
                            resolve_words_db_path(&dir.root, MushafScript::Madani1421, rewayah)
                        })
                        .ok()
                        .and_then(|p| dir.checkout_path(&p).ok());
                    return build_page_from_qcf_json(
                        &qcf_data,
                        words_conn.as_deref(),
                        effective_script,
                        rewayah,
                        page_number,
                    );
                }

                let layout_path = resolve_layout_db_path(&dir.root, effective_script)?;
                let words_path = resolve_words_db_path(&dir.root, effective_script, rewayah)?;

                let raw_lines = {
                    let layout_conn = dir.checkout_path(&layout_path)?;
                    query_raw_page_lines(&layout_conn, page_number)?
                };
                let words_conn = dir.checkout_path(&words_path)?;
                assemble_page_layout(
                    raw_lines,
                    &words_conn,
                    effective_script,
                    rewayah,
                    page_number,
                )
            }
        }
    }

    /// Loads a page using one of the 4 canonical `origin/develop` Mushaf renderers
    /// (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`), strictly validated to `1..=604`,
    /// returning BOTH the [`PageLayout`] and exact Hafs-gating / DK-fallback [`RendererResolution`].
    ///
    /// Parity rules (`store/mushafSettingsStore.ts` + `DigitalKhattDataService.ts`):
    /// - `dk_indopak` is strictly 604-page Hafs-only (`digital-khatt-15-lines.db` + Hafs DK words
    ///   rendered with `DigitalKhattIndoPak.otf`). Non-Hafs requests auto-gate to `dk_v2` with
    ///   `resolution.hafs_only_gated == true`.
    /// - `qcf_v2` renders QCF 1440 for Hafs and automatically falls back to 604-page DK Madani
    ///   for non-Hafs (`resolution.uses_dk_fallback == true`).
    pub fn load_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<(PageLayout, RendererResolution)> {
        renderer.validate_page(page_number)?;
        let resolution = resolve_renderer_for_rewayah(renderer, rewayah);
        let layout = self.load_page(resolution.layout_script, rewayah, page_number)?;
        Ok((layout, resolution))
    }

    /// Returns the validated surah-opening Basmala text overlay (`<prefix>-basmala.json`)
    /// for `rewayah` (built-in Hafs overlay when `rewayah == RewayahId::Hafs` or file absent).
    pub fn rewayah_basmala(&self, rewayah: RewayahId) -> Arc<RewayahBasmalaOverlay> {
        match &self.backend {
            ReaderBackend::AssetsDir(dir) => dir.load_rewayah_basmala(rewayah),
            ReaderBackend::SingleFilePools(_) | ReaderBackend::SinglePairConnections(_) => {
                Arc::new(RewayahBasmalaOverlay::hafs_builtin())
            }
        }
    }

    /// Returns the parsed cross-rewayah diff & Silah overlay (`<prefix>-diff.json`)
    /// for `rewayah` (empty overlay for Hafs or synthetic readers without JSON files).
    pub fn rewayah_diff(&self, rewayah: RewayahId) -> Arc<RewayahDiffOverlay> {
        match &self.backend {
            ReaderBackend::AssetsDir(dir) => dir.load_rewayah_diff(rewayah),
            ReaderBackend::SingleFilePools(_) | ReaderBackend::SinglePairConnections(_) => {
                Arc::new(RewayahDiffOverlay::empty(rewayah))
            }
        }
    }

    /// Builds (and caches for `AssetsDir`) authentic [`RewayahVerseUnits`] for `(rewayah, surah)`
    /// by scanning `۝` end-of-ayah markers in the rewayah's Digital Khatt words database.
    pub fn rewayah_verse_units(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if !(1..=114).contains(&surah) {
            return Err(BayaanError::InvalidSurah { surah });
        }
        self.rewayah_verse_units_for_surahs(rewayah, &[surah])
    }

    /// Builds [`RewayahVerseUnits`] covering all specified `surahs` (needed for multi-surah
    /// pages such as pp. 587–604 where a single drag gesture can span across surahs).
    pub fn rewayah_verse_units_for_surahs(
        &self,
        rewayah: RewayahId,
        surahs: &[u16],
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if surahs.is_empty() {
            return Ok(Arc::new(RewayahVerseUnits::build(
                rewayah,
                &[],
                format!("{}:empty", rewayah.canonical_slug()),
            )?));
        }
        for &s in surahs {
            if !(1..=114).contains(&s) {
                return Err(BayaanError::InvalidSurah { surah: s });
            }
        }
        match &self.backend {
            ReaderBackend::AssetsDir(dir) => {
                dir.load_rewayah_verse_units_for_surahs(rewayah, surahs)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let conn = pair.words_pool.checkout()?;
                let slots = query_surah_verse_unit_slots(&conn, surahs)?;
                Ok(Arc::new(RewayahVerseUnits::build(
                    rewayah,
                    &slots,
                    rewayah.canonical_slug(),
                )?))
            }
            ReaderBackend::SinglePairConnections(pair) => {
                let conn = lock_conn(&pair.words_conn, "words")?;
                let slots = query_surah_verse_unit_slots(&conn, surahs)?;
                Ok(Arc::new(RewayahVerseUnits::build(
                    rewayah,
                    &slots,
                    rewayah.canonical_slug(),
                )?))
            }
        }
    }

    /// Reads the `info` metadata for a Mushaf script's layout source.
    pub fn layout_info(&self, script: MushafScript) -> BayaanResult<MushafLayoutInfo> {
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                validate_single_script(pair.script, script)?;
                let conn = lock_conn(&pair.layout_conn, "layout")?;
                query_layout_info(&conn, script)
            }
            ReaderBackend::SingleFilePools(pair) => {
                validate_single_script(pair.script, script)?;
                let conn = pair.layout_pool.checkout()?;
                query_layout_info(&conn, script)
            }
            ReaderBackend::AssetsDir(dir) => {
                if uses_qcf_json_layout(script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    return Ok(MushafLayoutInfo {
                        name: qcf_data.layout.clone(),
                        number_of_pages: qcf_data.pages.len() as u16,
                        lines_per_page: script.lines_per_page(),
                        font_name: "digitalkhatt".to_owned(),
                    });
                }
                let layout_path = resolve_layout_db_path(&dir.root, script)?;
                let layout_conn = dir.checkout_path(&layout_path)?;
                query_layout_info(&layout_conn, script)
            }
        }
    }

    /// Resolves the 1-based page number containing `verse_key` for `script`.
    pub fn page_for_verse(&self, script: MushafScript, verse_key: VerseKey) -> BayaanResult<u16> {
        verse_key.validate()?;

        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                validate_single_script(pair.script, script)?;
                let first_word_id = {
                    let conn = lock_conn(&pair.words_conn, "words")?;
                    query_first_word_id_for_verse(&conn, verse_key)?
                };
                let layout_conn = lock_conn(&pair.layout_conn, "layout")?;
                query_page_for_word_id(&layout_conn, first_word_id, verse_key)
            }
            ReaderBackend::SingleFilePools(pair) => {
                validate_single_script(pair.script, script)?;
                let first_word_id = {
                    let conn = pair.words_pool.checkout()?;
                    query_first_word_id_for_verse(&conn, verse_key)?
                };
                let layout_conn = pair.layout_pool.checkout()?;
                query_page_for_word_id(&layout_conn, first_word_id, verse_key)
            }
            ReaderBackend::AssetsDir(dir) => {
                if uses_qcf_json_layout(script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    let prefix = format!("{}:{}:", verse_key.surah, verse_key.ayah);
                    for page in &qcf_data.pages {
                        for line in &page.l {
                            if let Some(words) = &line.w
                                && words.iter().any(|(_, loc, _)| loc.starts_with(&prefix))
                            {
                                return Ok(page.p);
                            }
                        }
                    }
                    return Err(BayaanError::NotFound {
                        entity: "verse page".to_owned(),
                        key: verse_key.as_key_string(),
                    });
                }

                let words_path = resolve_words_db_path(&dir.root, script, RewayahId::Hafs)?;
                let first_word_id = {
                    let words_conn = dir.checkout_path(&words_path)?;
                    query_first_word_id_for_verse(&words_conn, verse_key)?
                };
                let layout_path = resolve_layout_db_path(&dir.root, script)?;
                let layout_conn = dir.checkout_path(&layout_path)?;
                query_page_for_word_id(&layout_conn, first_word_id, verse_key)
            }
        }
    }

    /// Reads the `info` header of `dk_readings.db`.
    pub fn readings_info(&self) -> BayaanResult<ReadingsDbInfo> {
        self.with_readings_conn(query_readings_info)
    }

    /// Looks up cross-rewayah reading differences for a single Hafs word slot
    /// `(verse_key, position)` in `dk_readings.db`.
    ///
    /// Returns `Ok(None)` when all 8 rewayat read this word identically.
    pub fn read_word_readings(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> BayaanResult<Option<WordReadingSlot>> {
        verse_key.validate()?;
        if position == 0 {
            return Err(BayaanError::InvalidArgument {
                message: "word position must be >= 1".to_owned(),
            });
        }

        let key_str = verse_key.as_key_string();
        let row: Option<(u32, String)> = self.with_readings_conn(|conn| {
            conn.query_row(
                "SELECT word_id, data FROM slots WHERE verse_key = ?1 AND position = ?2",
                params![key_str, position],
                |r| Ok((r.get::<_, u32>(0)?, r.get::<_, String>(1)?)),
            )
            .optional()
            .map_err(map_sqlite_err)
        })?;

        match row {
            Some((word_id, data_json)) => {
                decode_reading_slot(verse_key, position, word_id, &data_json).map(Some)
            }
            None => Ok(None),
        }
    }

    /// Looks up all word slots in `verse_key` that differ across the 8 rewayat in `dk_readings.db`.
    pub fn read_verse_readings(&self, verse_key: VerseKey) -> BayaanResult<Vec<WordReadingSlot>> {
        verse_key.validate()?;

        let key_str = verse_key.as_key_string();
        let raw_rows: Vec<(u16, u32, String)> = self.with_readings_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT position, word_id, data FROM slots WHERE verse_key = ?1 ORDER BY position ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map(params![key_str], |r| {
                    Ok((
                        r.get::<_, u16>(0)?,
                        r.get::<_, u32>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            let mut collected = Vec::new();
            for row_res in rows {
                collected.push(row_res.map_err(map_sqlite_err)?);
            }
            Ok(collected)
        })?;

        let mut slots = Vec::with_capacity(raw_rows.len());
        for (position, word_id, data_json) in raw_rows {
            slots.push(decode_reading_slot(
                verse_key, position, word_id, &data_json,
            )?);
        }
        Ok(slots)
    }

    /// Reads all Digital Khatt words belonging to `verse_key` for `(script, rewayah)`.
    pub fn verse_words(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> BayaanResult<Vec<MushafWord>> {
        verse_key.validate()?;
        self.with_words_conn(script, rewayah, |words_conn| {
            let mut stmt = words_conn
                .prepare(
                    "SELECT id, word, text FROM words WHERE surah = ?1 AND ayah = ?2 ORDER BY word ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map(params![verse_key.surah, verse_key.ayah], |r| {
                    Ok((
                        r.get::<_, u32>(0)?,
                        r.get::<_, u16>(1)?,
                        r.get::<_, String>(2)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row_res in rows {
                let (id, position, text) = row_res.map_err(map_sqlite_err)?;
                let trimmed = text.trim();
                let is_ayah_end = !trimmed.is_empty()
                    && trimmed
                        .chars()
                        .all(|c| ('\u{0660}'..='\u{0669}').contains(&c) || c == '\u{06DD}');
                out.push(MushafWord {
                    id,
                    location: format!("{}:{}:{}", verse_key.surah, verse_key.ayah, position),
                    verse_key,
                    position,
                    text,
                    is_ayah_end,
                    page_number: 0,
                    line_number: 0,
                });
            }
            Ok(out)
        })
    }

    /// Returns the number of Mushaf lines on `page_number` for `script`.
    pub fn page_line_count(&self, script: MushafScript, page_number: u16) -> BayaanResult<u8> {
        script.validate_page(page_number)?;
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                let conn = lock_conn(&pair.layout_conn, "layout")?;
                query_page_line_count(&conn, page_number)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let conn = pair.layout_pool.checkout()?;
                query_page_line_count(&conn, page_number)
            }
            ReaderBackend::AssetsDir(dir) => {
                if uses_qcf_json_layout(script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    if let Some(p) = qcf_data.pages.iter().find(|p| p.p == page_number) {
                        return Ok(p.l.len().max(1) as u8);
                    }
                }
                let layout_path = resolve_layout_db_path(&dir.root, script)?;
                let layout_conn = dir.checkout_path(&layout_path)?;
                query_page_line_count(&layout_conn, page_number)
            }
        }
    }

    /// Returns the first verse appearing on `page_number` for `script`.
    pub fn first_verse_on_page(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> BayaanResult<Option<VerseKey>> {
        script.validate_page(page_number)?;
        let layout = self.load_page(script, RewayahId::Hafs, page_number)?;
        for line in &layout.lines {
            if let Some(first_word) = line.words.first() {
                return Ok(Some(first_word.verse_key));
            }
        }
        Ok(None)
    }

    fn with_readings_conn<T, F>(&self, f: F) -> BayaanResult<T>
    where
        F: FnOnce(&Connection) -> BayaanResult<T>,
    {
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                let mutex =
                    pair.readings_conn
                        .as_ref()
                        .ok_or_else(|| BayaanError::DatabaseNotOpen {
                            name: "dk_readings.db".to_owned(),
                        })?;
                let conn = lock_conn(mutex, "readings")?;
                f(&conn)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let pool =
                    pair.readings_pool
                        .as_ref()
                        .ok_or_else(|| BayaanError::DatabaseNotOpen {
                            name: "dk_readings.db".to_owned(),
                        })?;
                let conn = pool.checkout()?;
                f(&conn)
            }
            ReaderBackend::AssetsDir(dir) => {
                let path = dir.root.join("digitalkhatt").join("dk_readings.db");
                let conn = dir.checkout_path(&path)?;
                f(&conn)
            }
        }
    }

    fn with_words_conn<T, F>(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        f: F,
    ) -> BayaanResult<T>
    where
        F: FnOnce(&Connection) -> BayaanResult<T>,
    {
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                let conn = lock_conn(&pair.words_conn, "words")?;
                f(&conn)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let conn = pair.words_pool.checkout()?;
                f(&conn)
            }
            ReaderBackend::AssetsDir(dir) => {
                let words_path = resolve_words_db_path(&dir.root, script, rewayah)?;
                let conn = dir.checkout_path(&words_path)?;
                f(&conn)
            }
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

fn lock_conn<'a>(
    mutex: &'a Mutex<Connection>,
    label: &str,
) -> BayaanResult<std::sync::MutexGuard<'a, Connection>> {
    mutex.lock().map_err(|_| BayaanError::DatabaseError {
        message: format!("mushaf {label} sqlite mutex poisoned"),
    })
}

fn query_page_line_count(conn: &Connection, page_number: u16) -> BayaanResult<u8> {
    let count: i64 = conn
        .query_row(
            "SELECT COUNT(*) FROM pages WHERE page_number = ?1",
            params![page_number],
            |r| r.get(0),
        )
        .map_err(map_sqlite_err)?;
    Ok(u8::try_from(count.max(1)).unwrap_or(15))
}

fn open_readonly_sqlite(path: &Path) -> BayaanResult<Connection> {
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

/// Mushaf 1440 (`QcfV2`) is drawn from `qcf-pages.json`, the 1441H print. The layout databases
/// hold the 1421H print, which breaks 375 pages differently and puts 18 surah titles on another
/// page, so callers use them only when the JSON is not staged.
fn uses_qcf_json_layout(script: MushafScript) -> bool {
    matches!(script, MushafScript::Madani1441 | MushafScript::QcfV2)
}

fn resolve_layout_db_path(root: &Path, script: MushafScript) -> BayaanResult<PathBuf> {
    let candidates: Vec<PathBuf> = match script {
        MushafScript::Madani1405
        | MushafScript::Madani1421
        | MushafScript::Madani1441
        | MushafScript::IndoPak => vec![
            root.join("digitalkhatt").join("digital-khatt-15-lines.db"),
            root.join("legacy").join("mushaf_layout.db"),
        ],
        MushafScript::QcfV1 | MushafScript::QcfV2 => vec![
            root.join("qcf").join("qpc-mushaf-layout.db"),
            root.join("legacy").join("mushaf_layout.db"),
        ],
    };

    candidates
        .into_iter()
        .find(|p| p.is_file())
        .ok_or_else(|| BayaanError::NotFound {
            entity: format!("layout database for {script:?}"),
            key: root.display().to_string(),
        })
}

fn resolve_words_db_path(
    root: &Path,
    script: MushafScript,
    rewayah: RewayahId,
) -> BayaanResult<PathBuf> {
    // Every script reads the Digital Khatt words, which share word ids with the QCF layouts.
    // `qpc-quran-script.db` holds page-font glyph codes, not Arabic text, so it must never
    // supply `MushafWord::text`. QCF glyphs are drawn from `QcfPagesIndex` instead.
    let path = root.join("digitalkhatt").join(rewayah.words_db_filename());
    if path.is_file() {
        Ok(path)
    } else {
        Err(BayaanError::NotFound {
            entity: format!("words database for {script:?}/{rewayah:?}"),
            key: root.display().to_string(),
        })
    }
}

fn query_raw_page_lines(conn: &Connection, page_number: u16) -> BayaanResult<Vec<RawPageLine>> {
    let mut stmt = conn
        .prepare(
            "SELECT line_number, line_type, is_centered, first_word_id, last_word_id, surah_number \
             FROM pages WHERE page_number = ?1 ORDER BY line_number ASC",
        )
        .map_err(map_sqlite_err)?;

    let rows = stmt
        .query_map(params![page_number], |row| {
            let line_num_i64: i64 = row.get(0)?;
            let line_type_str: String = row.get(1)?;
            let is_centered_i64: i64 = row.get(2)?;
            let first_word_id = read_optional_u32(row, 3)?;
            let last_word_id = read_optional_u32(row, 4)?;
            let surah_number = read_optional_u16(row, 5)?;
            Ok((
                line_num_i64,
                line_type_str,
                is_centered_i64 != 0,
                first_word_id,
                last_word_id,
                surah_number,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut result = Vec::new();
    for row_res in rows {
        let (line_num_i64, line_type_str, is_centered, first_word_id, last_word_id, surah_number) =
            row_res.map_err(map_sqlite_err)?;
        let line_number = u8::try_from(line_num_i64).map_err(|_| BayaanError::DatabaseError {
            message: format!("invalid line_number {line_num_i64} on page {page_number}"),
        })?;
        let line_type = MushafLineType::from_db_str(&line_type_str)?;
        result.push(RawPageLine {
            line_number,
            line_type,
            is_centered,
            first_word_id,
            last_word_id,
            surah_number,
        });
    }

    if result.is_empty() {
        return Err(BayaanError::NotFound {
            entity: "mushaf page".to_owned(),
            key: page_number.to_string(),
        });
    }

    Ok(result)
}

/// True for a bare verse-end marker token. A non-Hafs slot can hold a word followed by the marker
/// of a split verse; that slot is still a word.
fn is_ayah_marker_text(text: &str) -> bool {
    text.trim_start().starts_with(ARABIC_END_OF_AYAH)
}

fn assemble_page_layout(
    raw_lines: Vec<RawPageLine>,
    words_conn: &Connection,
    script: MushafScript,
    rewayah: RewayahId,
    page_number: u16,
) -> BayaanResult<PageLayout> {
    // Compute one contiguous [min_id ..= max_id + 1] window so the entire page
    // fetches its words in a single SQLite query (crucial for unindexed QCF/IndoPak DBs).
    let mut min_id: Option<u32> = None;
    let mut max_id: Option<u32> = None;
    for line in &raw_lines {
        if let (Some(first), Some(last)) = (line.first_word_id, line.last_word_id)
            && first <= last
        {
            min_id = Some(min_id.map_or(first, |m| m.min(first)));
            max_id = Some(max_id.map_or(last, |m| m.max(last)));
        }
    }

    let raw_words = match (min_id, max_id) {
        (Some(lo), Some(hi)) => query_words_range(words_conn, lo, hi.saturating_add(1))?,
        _ => Vec::new(),
    };

    // Precompute whether each fetched word id is the last token of its (surah, ayah).
    let mut last_in_verse: HashMap<u32, bool> = HashMap::with_capacity(raw_words.len());
    for i in 0..raw_words.len() {
        let cur = &raw_words[i];
        let is_last = match raw_words.get(i + 1) {
            Some(next) => next.surah != cur.surah || next.ayah != cur.ayah,
            None => true,
        };
        last_in_verse.insert(cur.id, is_last);
    }

    let words_by_id: HashMap<u32, RawWordRow> = raw_words.into_iter().map(|w| (w.id, w)).collect();

    let is_digital_khatt_script = matches!(
        script,
        MushafScript::Madani1405
            | MushafScript::Madani1421
            | MushafScript::Madani1441
            | MushafScript::IndoPak
    );

    let mut lines = Vec::with_capacity(raw_lines.len());
    let mut pending_surah_for_basmala: Option<u16> = None;

    for raw in raw_lines {
        let mut line_words = Vec::new();
        if let (Some(first), Some(last)) = (raw.first_word_id, raw.last_word_id)
            && first <= last
        {
            for id in first..=last {
                if let Some(w) = words_by_id.get(&id) {
                    // Non-Hafs Digital Khatt word DBs store empty strings for
                    // suppressed verse-end markers or merged second-half spans.
                    if w.text.is_empty() {
                        continue;
                    }
                    let verse_key = VerseKey::new(w.surah, w.ayah)?;
                    let is_hafs_verse_end = last_in_verse.get(&id).copied().unwrap_or(false);
                    let is_marker = is_ayah_marker_text(&w.text);
                    let is_ayah_end = if is_digital_khatt_script && rewayah != RewayahId::Hafs {
                        is_marker
                    } else {
                        is_marker || is_hafs_verse_end
                    };

                    line_words.push(MushafWord {
                        id: w.id,
                        location: w.location.clone(),
                        verse_key,
                        position: w.word,
                        text: w.text.clone(),
                        is_ayah_end,
                        page_number,
                        line_number: raw.line_number,
                    });
                }
            }
        }

        let surah_number = match raw.line_type {
            MushafLineType::SurahName => {
                pending_surah_for_basmala = raw.surah_number;
                raw.surah_number
            }
            MushafLineType::Basmallah => raw.surah_number.or(pending_surah_for_basmala),
            MushafLineType::Ayah => {
                pending_surah_for_basmala = None;
                raw.surah_number
            }
        };

        lines.push(MushafLine {
            page_number,
            line_number: raw.line_number,
            line_type: raw.line_type,
            is_centered: raw.is_centered,
            surah_number,
            first_word_id: raw.first_word_id,
            last_word_id: raw.last_word_id,
            words: line_words,
        });
    }

    // Back-fill Basmallah surah_number if a page begins directly with Basmallah
    // followed by an Ayah line.
    for i in 0..lines.len() {
        if lines[i].line_type == MushafLineType::Basmallah && lines[i].surah_number.is_none() {
            let inferred = lines[i + 1..]
                .iter()
                .find_map(|l| l.words.first().map(|w| w.verse_key.surah));
            lines[i].surah_number = inferred;
        }
    }

    Ok(PageLayout {
        page_number,
        script,
        rewayah,
        juz_number: juz_for_page(page_number),
        hizb_number: hizb_for_page(page_number),
        lines,
    })
}

fn build_page_from_qcf_json(
    qcf: &QcfPagesFile,
    words_conn: Option<&Connection>,
    script: MushafScript,
    rewayah: RewayahId,
    page_number: u16,
) -> BayaanResult<PageLayout> {
    let page_entry = qcf
        .pages
        .get(usize::from(page_number.saturating_sub(1)))
        .filter(|entry| entry.p == page_number)
        .or_else(|| qcf.pages.iter().find(|entry| entry.p == page_number))
        .ok_or_else(|| BayaanError::NotFound {
            entity: "qcf-pages.json page".to_owned(),
            key: page_number.to_string(),
        })?;

    // Collect min..=max word id for one batched DB lookup when substituting
    // Digital Khatt word texts onto 1441H line breaks.
    let mut min_id: Option<u32> = None;
    let mut max_id: Option<u32> = None;
    for line in &page_entry.l {
        if let Some(words) = &line.w {
            for (wid, _, _) in words {
                min_id = Some(min_id.map_or(*wid, |m| m.min(*wid)));
                max_id = Some(max_id.map_or(*wid, |m| m.max(*wid)));
            }
        }
    }

    let mut dk_words_by_id: HashMap<u32, RawWordRow> = HashMap::new();
    let mut last_in_verse: HashMap<u32, bool> = HashMap::new();
    if let (Some(conn), Some(lo), Some(hi)) = (words_conn, min_id, max_id) {
        let fetched = query_words_range(conn, lo, hi.saturating_add(1))?;
        for i in 0..fetched.len() {
            let cur = &fetched[i];
            let is_last = match fetched.get(i + 1) {
                Some(next) => next.surah != cur.surah || next.ayah != cur.ayah,
                None => true,
            };
            last_in_verse.insert(cur.id, is_last);
        }
        dk_words_by_id = fetched.into_iter().map(|w| (w.id, w)).collect();
    }

    let mut lines = Vec::with_capacity(page_entry.l.len());
    let mut pending_surah_for_basmala: Option<u16> = None;

    for raw in &page_entry.l {
        let line_type = match raw.k.as_str() {
            "a" => MushafLineType::Ayah,
            "b" => MushafLineType::Basmallah,
            "s" => MushafLineType::SurahName,
            other => {
                return Err(BayaanError::SerializationError {
                    message: format!("unknown qcf-pages.json line kind '{other}'"),
                });
            }
        };
        let is_centered = match line_type {
            MushafLineType::SurahName | MushafLineType::Basmallah => true,
            MushafLineType::Ayah => raw.c.unwrap_or(0) != 0,
        };

        let mut first_word_id = None;
        let mut last_word_id = None;
        let mut words = Vec::new();

        if let Some(raw_words) = &raw.w {
            first_word_id = raw_words.first().map(|(id, _, _)| *id);
            last_word_id = raw_words.last().map(|(id, _, _)| *id);

            for (idx, (wid, loc, glyph)) in raw_words.iter().enumerate() {
                if let Some(db_word) = dk_words_by_id.get(wid) {
                    if db_word.text.is_empty() {
                        continue;
                    }
                    let verse_key = VerseKey::new(db_word.surah, db_word.ayah)?;
                    let is_hafs_end = last_in_verse.get(wid).copied().unwrap_or(false);
                    let is_marker = is_ayah_marker_text(&db_word.text);
                    let is_ayah_end = if rewayah != RewayahId::Hafs {
                        is_marker
                    } else {
                        is_marker || is_hafs_end
                    };
                    words.push(MushafWord {
                        id: *wid,
                        location: db_word.location.clone(),
                        verse_key,
                        position: db_word.word,
                        text: db_word.text.clone(),
                        is_ayah_end,
                        page_number,
                        line_number: raw.n,
                    });
                } else {
                    let (verse_key, position) = parse_word_location(loc)?;
                    let is_ayah_end = raw_words
                        .get(idx + 1)
                        .and_then(|(_, next_loc, _)| parse_word_location(next_loc).ok())
                        .is_none_or(|(next_vk, _)| next_vk != verse_key);
                    words.push(MushafWord {
                        id: *wid,
                        location: loc.clone(),
                        verse_key,
                        position,
                        text: glyph.clone(),
                        is_ayah_end,
                        page_number,
                        line_number: raw.n,
                    });
                }
            }
        }

        let surah_number = match line_type {
            MushafLineType::SurahName => {
                pending_surah_for_basmala = raw.s;
                raw.s
            }
            MushafLineType::Basmallah => raw.s.or(pending_surah_for_basmala),
            MushafLineType::Ayah => {
                pending_surah_for_basmala = None;
                raw.s
            }
        };

        lines.push(MushafLine {
            page_number,
            line_number: raw.n,
            line_type,
            is_centered,
            surah_number,
            first_word_id,
            last_word_id,
            words,
        });
    }

    for i in 0..lines.len() {
        if lines[i].line_type == MushafLineType::Basmallah && lines[i].surah_number.is_none() {
            let inferred = lines[i + 1..]
                .iter()
                .find_map(|l| l.words.first().map(|w| w.verse_key.surah));
            lines[i].surah_number = inferred;
        }
    }

    Ok(PageLayout {
        page_number,
        script,
        rewayah,
        juz_number: juz_for_page(page_number),
        hizb_number: hizb_for_page(page_number),
        lines,
    })
}

fn query_words_range(conn: &Connection, lo: u32, hi: u32) -> BayaanResult<Vec<RawWordRow>> {
    let mut stmt = conn
        .prepare(
            "SELECT id, location, surah, ayah, word, text \
             FROM words WHERE id BETWEEN ?1 AND ?2 ORDER BY id ASC",
        )
        .map_err(map_sqlite_err)?;

    let rows = stmt
        .query_map(params![lo, hi], |row| {
            Ok(RawWordRow {
                id: row.get(0)?,
                location: row.get(1)?,
                surah: row.get(2)?,
                ayah: row.get(3)?,
                word: row.get(4)?,
                text: row.get(5)?,
            })
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row_res in rows {
        out.push(row_res.map_err(map_sqlite_err)?);
    }
    Ok(out)
}

fn query_surah_verse_unit_slots(
    conn: &Connection,
    surahs: &[u16],
) -> BayaanResult<Vec<VerseUnitSlot>> {
    if surahs.is_empty() {
        return Ok(Vec::new());
    }
    let mut sorted: Vec<u16> = surahs.to_vec();
    sorted.sort_unstable();
    sorted.dedup();

    let mut out = Vec::new();
    let mut stmt = conn
        .prepare(
            "SELECT id, surah, ayah, word, text \
             FROM words WHERE surah = ?1 ORDER BY id ASC",
        )
        .map_err(map_sqlite_err)?;

    for surah in sorted {
        let rows = stmt
            .query_map(params![surah], |row| {
                Ok(VerseUnitSlot {
                    id: row.get(0)?,
                    surah: row.get(1)?,
                    ayah: row.get(2)?,
                    word: row.get(3)?,
                    text: row.get(4)?,
                })
            })
            .map_err(map_sqlite_err)?;
        for row_res in rows {
            out.push(row_res.map_err(map_sqlite_err)?);
        }
    }
    Ok(out)
}

fn query_layout_info(conn: &Connection, script: MushafScript) -> BayaanResult<MushafLayoutInfo> {
    let row: Option<(String, u16, u8, String)> = conn
        .query_row(
            "SELECT name, number_of_pages, lines_per_page, font_name FROM info LIMIT 1",
            [],
            |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
        )
        .optional()
        .map_err(map_sqlite_err)?;

    match row {
        Some((name, number_of_pages, lines_per_page, font_name)) => Ok(MushafLayoutInfo {
            name,
            number_of_pages,
            lines_per_page,
            font_name,
        }),
        None => Ok(MushafLayoutInfo {
            name: format!("{script:?}"),
            number_of_pages: script.total_pages(),
            lines_per_page: script.lines_per_page(),
            font_name: String::new(),
        }),
    }
}

fn query_first_word_id_for_verse(conn: &Connection, verse_key: VerseKey) -> BayaanResult<u32> {
    let word_id: Option<u32> = conn
        .query_row(
            "SELECT MIN(id) FROM words WHERE surah = ?1 AND ayah = ?2",
            params![verse_key.surah, verse_key.ayah],
            |r| r.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?
        .flatten();

    word_id.ok_or_else(|| BayaanError::NotFound {
        entity: "verse words".to_owned(),
        key: verse_key.as_key_string(),
    })
}

fn query_page_for_word_id(
    conn: &Connection,
    word_id: u32,
    verse_key: VerseKey,
) -> BayaanResult<u16> {
    // Only filter rows where first_word_id/last_word_id are numeric (ayah lines).
    let page: Option<u16> = conn
        .query_row(
            "SELECT page_number FROM pages \
             WHERE line_type = 'ayah' \
               AND typeof(first_word_id) = 'integer' \
               AND typeof(last_word_id) = 'integer' \
               AND first_word_id <= ?1 AND last_word_id >= ?1 \
             LIMIT 1",
            params![word_id],
            |r| r.get(0),
        )
        .optional()
        .map_err(map_sqlite_err)?;

    page.ok_or_else(|| BayaanError::NotFound {
        entity: "verse page".to_owned(),
        key: verse_key.as_key_string(),
    })
}

fn query_readings_info(conn: &Connection) -> BayaanResult<ReadingsDbInfo> {
    let format_str: String = conn
        .query_row("SELECT value FROM info WHERE key = 'format'", [], |r| {
            r.get(0)
        })
        .map_err(map_sqlite_err)?;
    let format = format_str
        .trim()
        .parse::<u32>()
        .map_err(|_| BayaanError::DatabaseError {
            message: format!("invalid dk_readings.db format '{format_str}'"),
        })?;

    let rewayat_str: String = conn
        .query_row("SELECT value FROM info WHERE key = 'rewayat'", [], |r| {
            r.get(0)
        })
        .map_err(map_sqlite_err)?;

    let mut rewayat = Vec::new();
    for slug in rewayat_str.split(',') {
        let trimmed = slug.trim();
        if !trimmed.is_empty() {
            rewayat.push(RewayahId::parse(trimmed)?);
        }
    }

    Ok(ReadingsDbInfo { format, rewayat })
}

fn decode_reading_slot(
    verse_key: VerseKey,
    position: u16,
    word_id: u32,
    data_json: &str,
) -> BayaanResult<WordReadingSlot> {
    let raw: RawReadingsData =
        serde_json::from_str(data_json).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to parse dk_readings slot {verse_key}:{position}: {e}"),
        })?;

    let mut groups = Vec::with_capacity(raw.g.len());
    for (kind_code, text_idx, member_indices) in raw.g {
        let kind = match kind_code.as_str() {
            "h" => ReadingGroupKind::AsHafs,
            "d" => ReadingGroupKind::Differs,
            "o" => ReadingGroupKind::Omitted,
            other => {
                return Err(BayaanError::SerializationError {
                    message: format!("unknown reading group kind '{other}'"),
                });
            }
        };
        let text = raw.t.get(text_idx).cloned().unwrap_or_default();
        let members = member_indices
            .into_iter()
            .filter_map(RewayahId::from_readings_member_index)
            .collect();
        groups.push(ReadingGroup {
            kind,
            text,
            members,
        });
    }

    let mut member_overrides = Vec::with_capacity(raw.m.len());
    let mut sorted_keys: Vec<u8> = raw.m.keys().filter_map(|k| k.parse::<u8>().ok()).collect();
    sorted_keys.sort_unstable();
    for member_idx in sorted_keys {
        if let (Some(rewayah), Some(ov)) = (
            RewayahId::from_readings_member_index(member_idx),
            raw.m.get(&member_idx.to_string()),
        ) {
            let own_text = ov.x.and_then(|idx| raw.t.get(idx).cloned());
            member_overrides.push(MemberReadingOverride {
                rewayah,
                own_text,
                silah_indices: ov.s.clone().unwrap_or_default(),
                verse_end_override: ov.v,
                word_count_override: ov.w,
            });
        }
    }

    let merged_span = raw.span.map(|[a, b]| (a, b));
    let unnumbered_basmala_members = raw
        .u
        .unwrap_or_default()
        .into_iter()
        .filter_map(RewayahId::from_readings_member_index)
        .collect();

    Ok(WordReadingSlot {
        verse_key,
        position,
        word_id,
        texts: raw.t,
        groups,
        member_overrides,
        merged_span,
        unnumbered_basmala_members,
    })
}

fn parse_word_location(location: &str) -> BayaanResult<(VerseKey, u16)> {
    let mut parts = location.trim().split(':');
    let s = parts
        .next()
        .and_then(|v| v.parse::<u16>().ok())
        .ok_or_else(|| BayaanError::InvalidVerseKey {
            input: location.to_owned(),
        })?;
    let a = parts
        .next()
        .and_then(|v| v.parse::<u16>().ok())
        .ok_or_else(|| BayaanError::InvalidVerseKey {
            input: location.to_owned(),
        })?;
    let w = parts
        .next()
        .and_then(|v| v.parse::<u16>().ok())
        .ok_or_else(|| BayaanError::InvalidVerseKey {
            input: location.to_owned(),
        })?;
    Ok((VerseKey::new(s, a)?, w))
}

fn read_optional_u32(row: &Row<'_>, idx: usize) -> rusqlite::Result<Option<u32>> {
    match row.get_ref(idx)? {
        ValueRef::Null => Ok(None),
        ValueRef::Integer(n) => Ok(u32::try_from(n).ok()),
        ValueRef::Text(bytes) => {
            let text = std::str::from_utf8(bytes).unwrap_or("").trim();
            if text.is_empty() {
                Ok(None)
            } else {
                Ok(text.parse::<u32>().ok())
            }
        }
        ValueRef::Real(_) | ValueRef::Blob(_) => Ok(None),
    }
}

fn read_optional_u16(row: &Row<'_>, idx: usize) -> rusqlite::Result<Option<u16>> {
    read_optional_u32(row, idx).map(|opt| opt.and_then(|v| u16::try_from(v).ok()))
}

fn map_sqlite_err(err: rusqlite::Error) -> BayaanError {
    BayaanError::DatabaseError {
        message: err.to_string(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::metadata::{hizb_for_verse, juz_for_verse, page_header_labels, rub_for_page};

    fn build_synthetic_reader() -> MushafReader {
        let layout_conn =
            Connection::open_in_memory().expect("in-memory layout sqlite should open");
        layout_conn
            .execute_batch(
                "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
                 INSERT INTO info VALUES ('Synthetic Madani', 604, 15, 'digitalkhatt');
                 CREATE TABLE pages (
                   page_number INTEGER,
                   line_number INTEGER,
                   line_type TEXT,
                   is_centered INTEGER,
                   first_word_id INTEGER,
                   last_word_id INTEGER,
                   surah_number INTEGER
                 );
                 -- Note: empty strings mirror real Bayaan SQLite DBs!
                 INSERT INTO pages VALUES (1, 1, 'surah_name', 1, '', '', 1);
                 INSERT INTO pages VALUES (1, 2, 'ayah', 1, 1, 5, '');
                 INSERT INTO pages VALUES (1, 3, 'ayah', 1, 6, 10, '');
                 INSERT INTO pages VALUES (2, 1, 'surah_name', 1, '', '', 2);
                 INSERT INTO pages VALUES (2, 2, 'basmallah', 1, '', '', '');
                 INSERT INTO pages VALUES (2, 3, 'ayah', 1, 37, 38, '');",
            )
            .expect("synthetic layout seed");

        let words_conn = Connection::open_in_memory().expect("in-memory words sqlite should open");
        words_conn
            .execute_batch(
                "CREATE TABLE words (
                   id INTEGER PRIMARY KEY,
                   location TEXT,
                   surah INTEGER,
                   ayah INTEGER,
                   word INTEGER,
                   text TEXT
                 );
                 INSERT INTO words VALUES (1, '1:1:1', 1, 1, 1, 'بِسْمِ');
                 INSERT INTO words VALUES (2, '1:1:2', 1, 1, 2, 'ٱللَّهِ');
                 INSERT INTO words VALUES (3, '1:1:3', 1, 1, 3, 'ٱلرَّحْمَٰنِ');
                 INSERT INTO words VALUES (4, '1:1:4', 1, 1, 4, 'ٱلرَّحِيمِ');
                 INSERT INTO words VALUES (5, '1:1:5', 1, 1, 5, '۝١');
                 INSERT INTO words VALUES (6, '1:2:1', 1, 2, 1, 'ٱلْحَمْدُ');
                 INSERT INTO words VALUES (7, '1:2:2', 1, 2, 2, 'لِلَّهِ');
                 INSERT INTO words VALUES (8, '1:2:3', 1, 2, 3, 'رَبِّ');
                 INSERT INTO words VALUES (9, '1:2:4', 1, 2, 4, 'ٱلْعَٰلَمِينَ');
                 INSERT INTO words VALUES (10, '1:2:5', 1, 2, 5, '۝٢');
                 INSERT INTO words VALUES (37, '2:1:1', 2, 1, 1, 'الٓمٓ');
                 INSERT INTO words VALUES (38, '2:1:2', 2, 1, 2, '۝١');",
            )
            .expect("synthetic words seed");

        let readings_conn =
            Connection::open_in_memory().expect("in-memory readings sqlite should open");
        readings_conn
            .execute_batch(
                "CREATE TABLE info (key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
                 INSERT INTO info VALUES ('format', '1');
                 INSERT INTO info VALUES ('rewayat', 'hafs,shubah,al-bazzi,qunbul,warsh,qalun,al-duri-abi-amr,al-susi');
                 CREATE TABLE slots (
                   verse_key TEXT NOT NULL,
                   position INTEGER NOT NULL,
                   word_id INTEGER NOT NULL,
                   data TEXT NOT NULL,
                   PRIMARY KEY (verse_key, position)
                 ) WITHOUT ROWID;
                 INSERT INTO slots VALUES (
                   '1:1', 4, 4,
                   '{\"g\":[[\"h\",0,[0,1,2,3,4,5,6,7]]],\"m\":{\"4\":{\"v\":0},\"5\":{\"v\":0}},\"t\":[\"ٱلرَّحِيمِ\"],\"u\":[4,5,6,7]}'
                 );
                 INSERT INTO slots VALUES (
                   '101:10', 2, 83318,
                   '{\"g\":[[\"h\",0,[0,2,3,4,5,6,7]],[\"d\",1,[1]]],\"t\":[\"أَدْرَىٰكَ\",\"أَدْرٜىٰكَ\"]}'
                 );",
            )
            .expect("synthetic readings seed");

        MushafReader::from_connections(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            layout_conn,
            words_conn,
            Some(readings_conn),
        )
    }

    #[test]
    fn synthetic_reader_parses_empty_string_columns_and_builds_page_layout() {
        let reader = build_synthetic_reader();
        let info = reader
            .layout_info(MushafScript::Madani1421)
            .expect("layout info");
        assert_eq!(info.number_of_pages, 604);
        assert_eq!(info.lines_per_page, 15);

        let p1 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
            .expect("load synthetic page 1");
        assert_eq!(p1.page_number, 1);
        assert_eq!(p1.juz_number, Some(1));
        assert_eq!(p1.hizb_number, Some(1));
        assert_eq!(p1.lines.len(), 3);
        assert_eq!(p1.lines[0].line_type, MushafLineType::SurahName);
        assert_eq!(p1.lines[0].surah_number, Some(1));
        assert!(p1.lines[0].words.is_empty());

        assert_eq!(p1.lines[1].line_type, MushafLineType::Ayah);
        assert!(p1.lines[1].is_centered);
        assert_eq!(p1.lines[1].words.len(), 5);
        assert!(!p1.lines[1].words[0].is_ayah_end);
        assert!(p1.lines[1].words[4].is_ayah_end);

        let p2 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 2)
            .expect("load synthetic page 2");
        assert_eq!(p2.lines[0].line_type, MushafLineType::SurahName);
        assert_eq!(p2.lines[1].line_type, MushafLineType::Basmallah);
        assert_eq!(p2.lines[1].surah_number, Some(2));

        let labels = page_header_labels(&p2);
        assert_eq!(labels.primary_surah_number, Some(2));
        assert_eq!(labels.primary_surah_name_en.as_deref(), Some("Al-Baqarah"));
        assert_eq!(labels.primary_surah_name_ar.as_deref(), Some("البقرة"));
        assert_eq!(labels.juz_label_en.as_deref(), Some("Juz 1"));
        assert_eq!(labels.juz_label_ar.as_deref(), Some("الجزء ١"));

        assert_eq!(
            reader
                .page_for_verse(MushafScript::Madani1421, VerseKey { surah: 2, ayah: 1 })
                .expect("page_for_verse"),
            2
        );
    }

    #[test]
    fn synthetic_reader_decodes_dk_readings_slots() {
        let reader = build_synthetic_reader();
        let info = reader.readings_info().expect("readings info");
        assert_eq!(info.format, 1);
        assert_eq!(info.rewayat.len(), 8);
        assert_eq!(info.rewayat[0], RewayahId::Hafs);

        let slot = reader
            .read_word_readings(VerseKey { surah: 1, ayah: 1 }, 4)
            .expect("read slot")
            .expect("slot present");
        assert_eq!(slot.word_id, 4);
        assert_eq!(slot.unnumbered_basmala_members.len(), 4);
        assert!(slot.unnumbered_basmala_members.contains(&RewayahId::Warsh));
        assert_eq!(slot.member_overrides.len(), 2);
        assert_eq!(slot.member_overrides[0].verse_end_override, Some(0));

        let diff_slot = reader
            .read_word_readings(
                VerseKey {
                    surah: 101,
                    ayah: 10,
                },
                2,
            )
            .expect("read diff slot")
            .expect("diff slot present");
        assert_eq!(diff_slot.groups.len(), 2);
        assert_eq!(diff_slot.groups[1].kind, ReadingGroupKind::Differs);
        assert_eq!(diff_slot.groups[1].members, vec![RewayahId::Shubah]);

        let identical = reader
            .read_word_readings(VerseKey { surah: 1, ayah: 2 }, 1)
            .expect("query identical slot");
        assert!(identical.is_none());

        // Validation guards: invalid page & position 0
        assert!(
            reader
                .load_page(MushafScript::Madani1421, RewayahId::Hafs, 0)
                .is_err()
        );
        assert!(
            reader
                .load_page(MushafScript::Madani1421, RewayahId::Hafs, 605)
                .is_err()
        );
        assert!(
            reader
                .read_word_readings(VerseKey { surah: 1, ayah: 1 }, 0)
                .is_err()
        );
        assert!(MushafReader::open_assets_dir("/nonexistent/mushaf/path").is_err());
    }

    #[test]
    fn real_assets_integration_all_scripts_and_rewayat() {
        let assets_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("assets-linked")
            .join("mushaf");
        if !assets_dir.is_dir() {
            // Skip gracefully in CI environments without linked binary assets.
            return;
        }

        let reader = MushafReader::open_assets_dir(&assets_dir).expect("open real mushaf assets");

        // 1. Madani 1421H (604 pages) — p.1 (Al-Fatiha), p.2 (Al-Baqara), p.604 (An-Nas)
        let p1 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
            .expect("Madani1421 p.1");
        assert_eq!(p1.juz_number, Some(1));
        assert_eq!(p1.hizb_number, Some(1));
        assert_eq!(p1.lines.len(), 8);
        assert_eq!(p1.lines[0].line_type, MushafLineType::SurahName);
        assert_eq!(p1.lines[0].surah_number, Some(1));

        let p604 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
            .expect("Madani1421 p.604");
        assert_eq!(p604.juz_number, Some(30));
        assert_eq!(p604.hizb_number, Some(60));
        let p604_labels = page_header_labels(&p604);
        assert_eq!(p604_labels.surah_header_banners, vec![112, 113, 114]);

        // 2. Madani 1441H via qcf-pages.json + Digital Khatt Hafs words
        let p1_1441 = reader
            .load_page(MushafScript::Madani1441, RewayahId::Hafs, 1)
            .expect("Madani1441 p.1");
        assert_eq!(p1_1441.script, MushafScript::Madani1441);
        assert_eq!(p1_1441.lines.len(), 8);
        assert_eq!(p1_1441.lines[1].words[0].text, "بِسْمِ");

        // 3. Madani 1405H
        let p2_1405 = reader
            .load_page(MushafScript::Madani1405, RewayahId::Hafs, 2)
            .expect("Madani1405 p.2");
        assert_eq!(p2_1405.lines[0].line_type, MushafLineType::SurahName);
        assert_eq!(p2_1405.lines[1].line_type, MushafLineType::Basmallah);

        // 4. IndoPak strictly 604-page Digital Khatt layout (page 604 holds 112..114; page 605 rejected)
        let indopak_info = reader
            .layout_info(MushafScript::IndoPak)
            .expect("IndoPak layout info");
        assert_eq!(indopak_info.number_of_pages, 604);
        assert!(
            reader
                .load_page(MushafScript::IndoPak, RewayahId::Hafs, 605)
                .is_err()
        );
        let p604_ip = reader
            .load_page(MushafScript::IndoPak, RewayahId::Hafs, 604)
            .expect("IndoPak p.604");
        assert_eq!(p604_ip.page_number, 604);
        assert_eq!(p604_ip.juz_number, Some(30));
        let p604_labels = page_header_labels(&p604_ip);
        assert_eq!(p604_labels.surah_header_banners, vec![112, 113, 114]);

        // 5. QCF V2 layout + Digital Khatt words
        let qcf_p1 = reader
            .load_page(MushafScript::QcfV2, RewayahId::Hafs, 1)
            .expect("QcfV2 p.1");
        assert_eq!(qcf_p1.lines.len(), 8);
        assert_eq!(qcf_p1.lines[1].words.len(), 5);
        assert!(qcf_p1.lines[1].words[4].is_ayah_end);

        // @ai-start
        // Word text is Arabic, never the page-font glyph codes of qpc-quran-script.db, and the
        // lines are the 1441H print's: an-Nisa's title opens page 77 instead of closing page 76.
        assert_eq!(qcf_p1.lines[1].words[0].text, "بِسْمِ");
        for page_number in 1..=604 {
            let page = reader
                .load_page(MushafScript::QcfV2, RewayahId::Hafs, page_number)
                .expect("QcfV2 page");
            for word in page.lines.iter().flat_map(|l| &l.words) {
                assert!(
                    !word
                        .text
                        .chars()
                        .any(|c| ('\u{E000}'..='\u{FDFF}').contains(&c)),
                    "glyph codes in {} on page {page_number}",
                    word.location
                );
            }
        }
        let qcf_p77 = reader
            .load_page(MushafScript::QcfV2, RewayahId::Hafs, 77)
            .expect("QcfV2 p.77");
        assert_eq!(qcf_p77.lines[0].line_type, MushafLineType::SurahName);
        assert_eq!(qcf_p77.lines[0].surah_number, Some(4));
        // @ai-end

        // @ai-start
        // The page tables hold for every script's layout, and the labels follow them.
        for script in [
            MushafScript::Madani1405,
            MushafScript::Madani1421,
            MushafScript::Madani1441,
            MushafScript::QcfV2,
            MushafScript::IndoPak,
        ] {
            for page_number in 1..=604 {
                let page = reader
                    .load_page(script, RewayahId::Hafs, page_number)
                    .expect("page");
                let last = page
                    .lines
                    .iter()
                    .flat_map(|l| &l.words)
                    .next_back()
                    .expect("page has words")
                    .verse_key;
                let at = format!("{script:?} page {page_number}");
                assert_eq!(page.juz_number, Some(juz_for_verse(last)), "{at}");
                assert_eq!(page.hizb_number, Some(hizb_for_verse(last)), "{at}");
                assert_eq!(
                    rub_for_page(page_number),
                    bayaan_quran::rub_for_verse(last).ok(),
                    "{at}"
                );
                assert_eq!(
                    page_header_labels(&page).primary_surah_number,
                    Some(last.surah),
                    "{at}"
                );
            }
        }
        // @ai-end

        // 6. All 8 Digital Khatt Rewayat load cleanly on page 1
        for rewayah in RewayahId::ALL {
            let page = reader
                .load_page(MushafScript::Madani1421, rewayah, 1)
                .expect("load all 8 rewayat p.1");
            assert_eq!(page.rewayah, rewayah);
            assert!(!page.lines[1].words.is_empty());
        }

        // Warsh suppresses 1:1:5 ayah-end marker (empty string filtered out)
        let warsh_p1 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Warsh, 1)
            .expect("Warsh p.1");
        assert_eq!(warsh_p1.lines[1].words.len(), 4);
        assert!(warsh_p1.lines[1].words.iter().all(|w| !w.text.is_empty()));

        // 7. dk_readings.db real queries
        let readings_info = reader.readings_info().expect("real dk_readings info");
        assert_eq!(readings_info.format, 1);
        assert_eq!(readings_info.rewayat.len(), 8);
        let verse_readings = reader
            .read_verse_readings(VerseKey { surah: 1, ayah: 1 })
            .expect("real 1:1 readings");
        assert_eq!(verse_readings.len(), 4);

        // 8. Verse -> page lookup
        assert_eq!(
            reader
                .page_for_verse(
                    MushafScript::Madani1421,
                    VerseKey {
                        surah: 2,
                        ayah: 255
                    }
                )
                .expect("Ayat al-Kursi page"),
            42
        );
    }

    #[test]
    fn madani_1441_loads_from_staged_bayaan_data_qcf_pages_json() {
        let root =
            std::env::temp_dir().join(format!("bayaan-mushaf-qcf-staged-{}", std::process::id()));
        let _ = fs::remove_dir_all(&root);
        let dk_dir = root.join("databases").join("mushaf").join("digitalkhatt");
        let data_dir = root.join("data");
        fs::create_dir_all(&dk_dir).expect("mkdir dk");
        fs::create_dir_all(&data_dir).expect("mkdir data");

        // Digital Khatt 15-lines DB has only 2 lines on page 1 (to prove Madani1441 does NOT
        // silently fall back to it when data/qcf-pages.json is staged!).
        let layout_conn =
            Connection::open(dk_dir.join("digital-khatt-15-lines.db")).expect("layout db");
        layout_conn
            .execute_batch(
                "CREATE TABLE info (name TEXT, value TEXT);
                 INSERT INTO info VALUES ('name', '1405H fallback');
                 CREATE TABLE pages (
                     page_number INTEGER,
                     line_number INTEGER,
                     line_type TEXT,
                     is_centered INTEGER,
                     first_word_id INTEGER,
                     last_word_id INTEGER,
                     surah_number INTEGER
                 );
                 INSERT INTO pages VALUES (1, 1, 'surah_name', 1, NULL, NULL, 1);
                 INSERT INTO pages VALUES (1, 2, 'ayah', 1, 1, 2, 1);",
            )
            .expect("seed layout");

        let words_conn =
            Connection::open(dk_dir.join(RewayahId::Hafs.words_db_filename())).expect("words db");
        words_conn
            .execute_batch(
                "CREATE TABLE words (
                     id INTEGER PRIMARY KEY,
                     location TEXT,
                     surah INTEGER,
                     ayah INTEGER,
                     word INTEGER,
                     text TEXT
                 );
                 INSERT INTO words VALUES (1, '1:1:1', 1, 1, 1, 'بِسْمِ');
                 INSERT INTO words VALUES (2, '1:1:2', 1, 1, 2, 'ٱللَّهِ');
                 INSERT INTO words VALUES (3, '1:2:1', 1, 2, 1, 'ٱلْحَمْدُ');",
            )
            .expect("seed words");
        drop(layout_conn);
        drop(words_conn);

        // Stage qcf-pages.json ONLY at bayaan_data/data/qcf-pages.json (exact staging script layout)
        // with 3 lines on page 1 and distinct layout name so we can verify 1441H used it!
        fs::write(
            data_dir.join("qcf-pages.json"),
            r#"{
              "format": 2,
              "layout": "KFGQPC V4 layout (1441H print)",
              "pages": [
                {
                  "p": 1,
                  "l": [
                    {"n": 1, "k": "s", "s": 1},
                    {"n": 2, "k": "a", "c": 1, "w": [[1, "1:1:1", "\uFC41"], [2, "1:1:2", "\uFC42"]]},
                    {"n": 3, "k": "a", "c": 1, "w": [[3, "1:2:1", "\uFC43"]]}
                  ]
                }
              ]
            }"#,
        )
        .expect("write qcf-pages.json");

        let mushaf_dir = root.join("databases").join("mushaf");
        let reader = MushafReader::open_assets_dir(&mushaf_dir).expect("open staged mushaf_dir");

        let info_1441 = reader
            .layout_info(MushafScript::Madani1441)
            .expect("1441 info");
        assert_eq!(info_1441.name, "KFGQPC V4 layout (1441H print)");

        let page_1441 = reader
            .load_page(MushafScript::Madani1441, RewayahId::Hafs, 1)
            .expect("1441 p1");
        assert_eq!(page_1441.lines.len(), 3);
        assert_eq!(page_1441.lines[1].words[0].text, "بِسْمِ");
        assert_eq!(page_1441.lines[2].words[0].text, "ٱلْحَمْدُ");

        assert_eq!(
            reader
                .page_line_count(MushafScript::Madani1441, 1)
                .expect("line count"),
            3
        );
        assert_eq!(
            reader
                .page_for_verse(MushafScript::Madani1441, VerseKey { surah: 1, ayah: 2 })
                .expect("page for verse 1:2"),
            1
        );

        // RE-02: QcfV2 must also use staged qcf-pages.json when qpc-mushaf-layout.db is absent
        // (iOS bundle layout), returning accurate Juz/Hizb/layout metadata instead of failing.
        let info_qcf = reader.layout_info(MushafScript::QcfV2).expect("qcfv2 info");
        assert_eq!(info_qcf.name, "KFGQPC V4 layout (1441H print)");
        let page_qcf = reader
            .load_page(MushafScript::QcfV2, RewayahId::Hafs, 1)
            .expect("qcfv2 p1");
        assert_eq!(page_qcf.lines.len(), 3);
        assert_eq!(page_qcf.juz_number, Some(1));
        assert_eq!(
            reader
                .page_line_count(MushafScript::QcfV2, 1)
                .expect("qcfv2 line count"),
            3
        );
        assert_eq!(
            reader
                .page_for_verse(MushafScript::QcfV2, VerseKey { surah: 1, ayah: 2 })
                .expect("qcfv2 page for verse 1:2"),
            1
        );

        let _ = fs::remove_dir_all(&root);
    }

    #[test]
    fn bounded_rewayah_units_cache_enforces_lru_cap_and_clears_cleanly() {
        let mut cache = BoundedRewayahUnitsCache::default();
        assert_eq!(cache.capacity(), REWAYAH_UNITS_CACHE_CAPACITY);

        for surah in 1..=(REWAYAH_UNITS_CACHE_CAPACITY as u16 + 10) {
            let base_id = u32::from(surah) * 2;
            let units = Arc::new(
                RewayahVerseUnits::build(
                    RewayahId::Hafs,
                    &[
                        VerseUnitSlot {
                            id: base_id,
                            surah,
                            ayah: 1,
                            word: 1,
                            text: "بِسْمِ".to_owned(),
                        },
                        VerseUnitSlot {
                            id: base_id + 1,
                            surah,
                            ayah: 1,
                            word: 2,
                            text: "۝١".to_owned(),
                        },
                    ],
                    format!("hafs:{surah}"),
                )
                .expect("build unit"),
            );
            cache.insert((RewayahId::Hafs, surah), units);
            assert!(
                cache.len() <= REWAYAH_UNITS_CACHE_CAPACITY,
                "LRU cache must never exceed capacity {REWAYAH_UNITS_CACHE_CAPACITY}"
            );
        }

        assert_eq!(cache.len(), REWAYAH_UNITS_CACHE_CAPACITY);
        assert!(
            cache.get(&(RewayahId::Hafs, 1)).is_none(),
            "oldest surah must have been evicted"
        );
        assert!(
            cache
                .get(&(RewayahId::Hafs, REWAYAH_UNITS_CACHE_CAPACITY as u16 + 10))
                .is_some(),
            "most recently inserted surah must be retained"
        );
        let evicted = cache.clear();
        assert_eq!(evicted, REWAYAH_UNITS_CACHE_CAPACITY);
        assert!(cache.is_empty());
    }
}
