//! Read-only SQLite adapter for `timestamps.db`.
//!
//! Provides surah timing tables (`verse_timings`), seek offsets (`position_for_verse`),
//! and cached O(log n) binary search (`verse_at_position_ms`) designed for 120 Hz
//! Follow-Along Mushaf verse highlighting.

use std::collections::HashMap;
use std::path::Path;
use std::sync::Mutex;

use bayaan_models::{BayaanError, BayaanResult, VerseKey};
use lru::LruCache;
use rusqlite::Connection;
use serde::{Deserialize, Serialize};

use crate::sqlite::{
    column_exists, i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err,
    nonzero_cap, open_read_only, open_read_write_wal, table_exists,
};

const SURAH_TIMINGS_CACHE_CAP: usize = 32;

/// Canonical `timestamps_v5.db` data version matching `origin/develop` (`TIMESTAMP_DATA_VERSION = 2`).
pub const TIMESTAMP_DATA_VERSION: u32 = 2;

/// Canonical filename for the local read-write SQLite timestamp cache.
pub const TIMESTAMPS_CACHE_DB_FILENAME: &str = "timestamps_v5.db";

/// Reciter-stream timing metadata from `timestamps.db` (`timestamp_meta` table).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct TimestampMeta {
    pub rewayat_id: String,
    pub slug: String,
    pub source: String,
    pub audio_source: String,
    pub version: u32,
    pub total_ayahs: u32,
    pub has_word_segments: bool,
    pub audio_url_pattern: Option<String>,
    pub url_padding: String,
}

/// Millisecond timing bounds for a single recited ayah (`ayah_timestamps` table).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AyahTiming {
    pub verse_key: VerseKey,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
}

/// Raw millisecond timing entry preserving upstream numbering (`ayah == 0` pre-roll
/// and non-Hafs rewayah counts exceeding Hafs, e.g. Al-Bazzi `112:5`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct RawAyahTiming {
    pub surah: u16,
    pub ayah: u16,
    pub timestamp_from_ms: u64,
    pub timestamp_to_ms: u64,
    pub duration_ms: u64,
}

/// Cached surah timing payload read from `timestamps_v5.db` (`LocalTimestampCacheDb`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CachedSurahTimings {
    pub timings: Vec<RawAyahTiming>,
    pub source: String,
    pub fetched_at_ms: i64,
    pub data_version: u32,
    /// `true` iff `data_version == TIMESTAMP_DATA_VERSION` (`2`). Stale rows (`false`)
    /// remain usable as offline fallback without being pinned in the fresh memory cache.
    pub is_fresh: bool,
}

struct TimestampsInner {
    conn: Connection,
    surah_cache: LruCache<(String, u16), Vec<AyahTiming>>,
    raw_surah_cache: LruCache<(String, u16), Vec<RawAyahTiming>>,
}

/// Thread-safe, read-only SQLite adapter for `timestamps.db`.
pub struct TimestampsDb {
    inner: Mutex<TimestampsInner>,
    meta_by_id: HashMap<String, TimestampMeta>,
    id_by_slug: HashMap<String, String>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<TimestampsDb>();
};

impl TimestampsDb {
    /// Opens `timestamps.db` in strict read-only mode and caches `timestamp_meta`.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let conn = open_read_only(path)?;
        Self::from_connection(conn)
    }

    /// Wraps an already-open `rusqlite::Connection` (for synthetic in-memory tests).
    pub fn from_connection(conn: Connection) -> BayaanResult<Self> {
        let mut meta_by_id = HashMap::new();
        let mut id_by_slug = HashMap::new();

        {
            let mut stmt = conn
                .prepare(
                    "SELECT rewayat_id, slug, source, audio_source, version,
                            total_ayahs, has_word_segments, audio_url_pattern, url_padding
                       FROM timestamp_meta
                      ORDER BY slug",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, String>(2)?,
                        row.get::<_, String>(3)?,
                        row.get::<_, i64>(4)?,
                        row.get::<_, i64>(5)?,
                        row.get::<_, i64>(6)?,
                        row.get::<_, Option<String>>(7)?,
                        row.get::<_, String>(8)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            for row in rows {
                let (
                    rewayat_id,
                    slug,
                    source,
                    audio_source,
                    version_i,
                    total_ayahs_i,
                    has_word_segments_i,
                    audio_url_pattern,
                    url_padding,
                ) = row.map_err(map_sqlite_err)?;
                let meta = TimestampMeta {
                    rewayat_id: rewayat_id.clone(),
                    slug: slug.clone(),
                    source,
                    audio_source,
                    version: i64_to_u32(version_i.max(0), "timestamp_meta.version")?,
                    total_ayahs: i64_to_u32(total_ayahs_i.max(0), "timestamp_meta.total_ayahs")?,
                    has_word_segments: has_word_segments_i != 0,
                    audio_url_pattern,
                    url_padding,
                };
                id_by_slug.insert(slug, rewayat_id.clone());
                meta_by_id.insert(rewayat_id, meta);
            }
        }

        Ok(Self {
            inner: Mutex::new(TimestampsInner {
                conn,
                surah_cache: LruCache::new(nonzero_cap(SURAH_TIMINGS_CACHE_CAP)),
                raw_surah_cache: LruCache::new(nonzero_cap(SURAH_TIMINGS_CACHE_CAP)),
            }),
            meta_by_id,
            id_by_slug,
        })
    }

    /// Lists all reciter timing streams registered in `timestamp_meta` (sorted by `slug`).
    pub fn list_reciters(&self) -> Vec<TimestampMeta> {
        let mut list: Vec<TimestampMeta> = self.meta_by_id.values().cloned().collect();
        list.sort_by(|a, b| a.slug.cmp(&b.slug).then(a.rewayat_id.cmp(&b.rewayat_id)));
        list
    }

    /// Resolves metadata for a reciter by either `rewayat_id` UUID or `slug`.
    pub fn reciter_meta(&self, reciter_id: &str) -> Option<TimestampMeta> {
        let resolved = self.resolve_rewayat_id(reciter_id);
        self.meta_by_id.get(resolved).cloned()
    }

    /// Returns all ayah timings for `(reciter_id, surah)`, sorted by `(timestamp_from_ms, ayah)`.
    ///
    /// `reciter_id` accepts either `timestamp_meta.rewayat_id` (UUID) or `timestamp_meta.slug`.
    pub fn verse_timings(&self, reciter_id: &str, surah: u16) -> BayaanResult<Vec<AyahTiming>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let resolved = self.resolve_rewayat_id(reciter_id).to_owned();
        let mut inner = lock_mutex(&self.inner, "timestamps")?;
        load_surah_timings(&mut inner, &resolved, surah).cloned()
    }

    /// Returns raw ayah timings for `(reciter_id, surah)` preserving `ayah == 0` pre-roll
    /// and non-Hafs rewayah counts exceeding Hafs (e.g. Al-Bazzi `112:5`).
    pub fn raw_surah_timings(
        &self,
        reciter_id: &str,
        surah: u16,
    ) -> BayaanResult<Vec<RawAyahTiming>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let resolved = self.resolve_rewayat_id(reciter_id).to_owned();
        let mut inner = lock_mutex(&self.inner, "timestamps")?;
        load_raw_surah_timings(&mut inner, &resolved, surah).cloned()
    }

    /// Returns `true` iff `timestamps.db` contains at least one timing row for `(reciter_id, surah)`.
    pub fn has_surah(&self, reciter_id: &str, surah: u16) -> BayaanResult<bool> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let resolved = self.resolve_rewayat_id(reciter_id).to_owned();
        let inner = lock_mutex(&self.inner, "timestamps")?;
        let exists: i64 = inner
            .conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM ayah_timestamps WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1)",
                (&resolved, i64::from(surah)),
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;
        Ok(exists != 0)
    }

    /// O(log n) binary search returning the active ayah at `position_ms` for 120 Hz Follow-Along.
    ///
    /// Returns `Ok(None)` if the reciter has no timings for `surah`, or if `position_ms` is
    /// before the first verse's `timestamp_from_ms` (e.g., during an intro Bismillah).
    pub fn verse_at_position_ms(
        &self,
        reciter_id: &str,
        surah: u16,
        position_ms: u64,
    ) -> BayaanResult<Option<AyahTiming>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let resolved = self.resolve_rewayat_id(reciter_id).to_owned();
        let mut inner = lock_mutex(&self.inner, "timestamps")?;
        let timings = load_surah_timings(&mut inner, &resolved, surah)?;
        Ok(find_timing_at_position(timings, position_ms).copied())
    }

    /// Returns the seek timing entry for a specific [`VerseKey`] (for "Play from here").
    pub fn position_for_verse(
        &self,
        reciter_id: &str,
        verse_key: VerseKey,
    ) -> BayaanResult<Option<AyahTiming>> {
        verse_key.validate()?;
        let resolved = self.resolve_rewayat_id(reciter_id).to_owned();
        let mut inner = lock_mutex(&self.inner, "timestamps")?;
        let timings = load_surah_timings(&mut inner, &resolved, verse_key.surah)?;

        let fast_idx = usize::from(verse_key.ayah.saturating_sub(1));
        if let Some(entry) = timings.get(fast_idx)
            && entry.verse_key == verse_key
        {
            return Ok(Some(*entry));
        }
        Ok(timings
            .iter()
            .find(|entry| entry.verse_key == verse_key)
            .copied())
    }

    /// Evicts all cached per-surah timing tables from the in-memory LRU cache.
    ///
    /// Returns `(evicted_entries, estimated_freed_bytes)`.
    pub fn clear_caches(&self) -> (usize, usize) {
        let Ok(mut inner) = self.inner.lock() else {
            return (0, 0);
        };
        let entries = inner.surah_cache.len() + inner.raw_surah_cache.len();
        let mut freed_bytes = 0usize;
        for ((rewayat_id, _), timings) in inner.surah_cache.iter() {
            freed_bytes = freed_bytes
                .saturating_add(rewayat_id.capacity())
                .saturating_add(
                    timings
                        .capacity()
                        .saturating_mul(std::mem::size_of::<AyahTiming>()),
                )
                .saturating_add(64);
        }
        for ((rewayat_id, _), timings) in inner.raw_surah_cache.iter() {
            freed_bytes = freed_bytes
                .saturating_add(rewayat_id.capacity())
                .saturating_add(
                    timings
                        .capacity()
                        .saturating_mul(std::mem::size_of::<RawAyahTiming>()),
                )
                .saturating_add(64);
        }
        inner.surah_cache.clear();
        inner.raw_surah_cache.clear();
        (entries, freed_bytes)
    }

    /// Returns the number of surah timing tables currently cached in memory.
    pub fn cached_surah_count(&self) -> usize {
        self.inner
            .lock()
            .map(|inner| inner.surah_cache.len())
            .unwrap_or(0)
    }

    fn resolve_rewayat_id<'a>(&'a self, reciter_id: &'a str) -> &'a str {
        if self.meta_by_id.contains_key(reciter_id) {
            reciter_id
        } else {
            self.id_by_slug
                .get(reciter_id)
                .map(String::as_str)
                .unwrap_or(reciter_id)
        }
    }
}

/// Pure O(log n) binary search over a surah's sorted [`AyahTiming`] slice.
///
/// Assumes `timings` is sorted ascending by `timestamp_from_ms` (guaranteed by
/// [`TimestampsDb::verse_timings`]). Returns `None` when empty or when `position_ms`
/// precedes the first ayah's start timestamp.
pub fn find_timing_at_position(timings: &[AyahTiming], position_ms: u64) -> Option<&AyahTiming> {
    let first = timings.first()?;
    if position_ms < first.timestamp_from_ms {
        return None;
    }
    let idx = timings.partition_point(|t| t.timestamp_from_ms <= position_ms);
    timings.get(idx.saturating_sub(1))
}

/// Pure O(log n) binary search over a surah's sorted [`RawAyahTiming`] slice.
pub fn find_raw_timing_at_position(
    timings: &[RawAyahTiming],
    position_ms: u64,
) -> Option<&RawAyahTiming> {
    let first = timings.first()?;
    if position_ms < first.timestamp_from_ms {
        return None;
    }
    let idx = timings.partition_point(|t| t.timestamp_from_ms <= position_ms);
    timings.get(idx.saturating_sub(1))
}

fn load_raw_surah_timings<'a>(
    inner: &'a mut TimestampsInner,
    rewayat_id: &str,
    surah: u16,
) -> BayaanResult<&'a Vec<RawAyahTiming>> {
    let cache_key = (rewayat_id.to_owned(), surah);
    if !inner.raw_surah_cache.contains(&cache_key) {
        let mut timings = Vec::new();
        {
            let mut stmt = inner
                .conn
                .prepare(
                    "SELECT ayah_number, timestamp_from, timestamp_to, duration_ms
                       FROM ayah_timestamps
                      WHERE rewayat_id = ?1 AND surah_number = ?2
                      ORDER BY ayah_number",
                )
                .map_err(map_sqlite_err)?;

            let rows = stmt
                .query_map((rewayat_id, i64::from(surah)), |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            for row in rows {
                let (ayah_i, from_i, to_i, dur_i) = row.map_err(map_sqlite_err)?;
                if ayah_i < 0 {
                    continue;
                }
                let ayah = i64_to_u16(ayah_i, "ayah_timestamps.ayah_number")?;
                let from_ms = i64_to_u64_clamped(from_i);
                let to_ms = i64_to_u64_clamped(to_i).max(from_ms);
                timings.push(RawAyahTiming {
                    surah,
                    ayah,
                    timestamp_from_ms: from_ms,
                    timestamp_to_ms: to_ms,
                    duration_ms: i64_to_u64_clamped(dur_i),
                });
            }
        }
        timings.sort_by_key(|t| (t.timestamp_from_ms, t.ayah));
        inner.raw_surah_cache.put(cache_key.clone(), timings);
    }

    inner
        .raw_surah_cache
        .get(&cache_key)
        .ok_or_else(|| bayaan_models::BayaanError::DatabaseError {
            message: "raw timestamps LRU cache miss immediately after insert".to_owned(),
        })
}

fn load_surah_timings<'a>(
    inner: &'a mut TimestampsInner,
    rewayat_id: &str,
    surah: u16,
) -> BayaanResult<&'a Vec<AyahTiming>> {
    let cache_key = (rewayat_id.to_owned(), surah);
    if !inner.surah_cache.contains(&cache_key) {
        let mut timings = Vec::new();
        {
            let mut stmt = inner
                .conn
                .prepare(
                    "SELECT ayah_number, timestamp_from, timestamp_to, duration_ms
                       FROM ayah_timestamps
                      WHERE rewayat_id = ?1 AND surah_number = ?2
                      ORDER BY ayah_number",
                )
                .map_err(map_sqlite_err)?;

            let rows = stmt
                .query_map((rewayat_id, i64::from(surah)), |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            for row in rows {
                let (ayah_i, from_i, to_i, dur_i) = row.map_err(map_sqlite_err)?;
                if ayah_i <= 0 {
                    continue;
                }
                let ayah = i64_to_u16(ayah_i, "ayah_timestamps.ayah_number")?;
                let Ok(verse_key) = VerseKey::new(surah, ayah) else {
                    continue;
                };
                timings.push(AyahTiming {
                    verse_key,
                    timestamp_from_ms: i64_to_u64_clamped(from_i),
                    timestamp_to_ms: i64_to_u64_clamped(to_i),
                    duration_ms: i64_to_u64_clamped(dur_i),
                });
            }
        }
        timings.sort_by_key(|t| (t.timestamp_from_ms, t.verse_key.ayah));
        inner.surah_cache.put(cache_key.clone(), timings);
    }

    // Key was just confirmed or inserted above.
    inner
        .surah_cache
        .get(&cache_key)
        .ok_or_else(|| bayaan_models::BayaanError::DatabaseError {
            message: "timestamps LRU cache miss immediately after insert".to_owned(),
        })
}

// ── Local Read/Write Timestamp Cache (`timestamps_v5.db`, 1:1 Parity) ────────

struct LocalCacheInner {
    conn: Connection,
    has_cached_surahs: bool,
    has_data_version_col: bool,
    /// In-memory LRU populated ONLY for fresh (`data_version == TIMESTAMP_DATA_VERSION`) surahs.
    fresh_cache: LruCache<(String, u16), CachedSurahTimings>,
}

/// Thread-safe adapter for `timestamps_v5.db` (`TimestampDatabaseService.ts` 1:1 parity).
///
/// Enforces:
/// - Atomic complete-surah visibility (`EXISTS (SELECT 1 FROM cached_surahs ...)`)
/// - Serialized transaction writes (`DELETE cached_surahs` -> `DELETE ayah_timestamps` -> `INSERT` -> `INSERT cached_surahs`)
/// - `data_version` auto-migration & fresh (`== 2`) vs stale offline-fallback semantics
/// - Preservation of `ayah_number == 0` pre-roll and non-Hafs rewayah counts (e.g. Bazzi `112:5`)
pub struct LocalTimestampCacheDb {
    inner: Mutex<LocalCacheInner>,
    read_only: bool,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<LocalTimestampCacheDb>();
};

impl LocalTimestampCacheDb {
    /// Opens or creates `timestamps_v5.db` in WAL read-write mode, initializing schema and
    /// migrating `cached_surahs.data_version` if absent.
    pub fn open_read_write(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let conn = open_read_write_wal(path)?;
        Self::init_read_write(conn)
    }

    /// Opens an existing `timestamps_v5.db` in strict read-only mode (e.g. RN v2 SQLite dir).
    pub fn open_read_only(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let conn = open_read_only(path)?;
        let has_cached_surahs = table_exists(&conn, "cached_surahs")?;
        let has_data_version_col = if has_cached_surahs {
            column_exists(&conn, "cached_surahs", "data_version")?
        } else {
            false
        };
        Ok(Self {
            inner: Mutex::new(LocalCacheInner {
                conn,
                has_cached_surahs,
                has_data_version_col,
                fresh_cache: LruCache::new(nonzero_cap(SURAH_TIMINGS_CACHE_CAP)),
            }),
            read_only: true,
        })
    }

    /// Opens an in-memory `timestamps_v5.db` for deterministic tests.
    pub fn open_in_memory() -> BayaanResult<Self> {
        let conn = Connection::open_in_memory().map_err(map_sqlite_err)?;
        Self::init_read_write(conn)
    }

    fn init_read_write(conn: Connection) -> BayaanResult<Self> {
        conn.execute_batch(
            "CREATE TABLE IF NOT EXISTS ayah_timestamps (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                timestamp_from INTEGER NOT NULL,
                timestamp_to INTEGER NOT NULL,
                duration_ms INTEGER NOT NULL,
                PRIMARY KEY (rewayat_id, surah_number, ayah_number)
             );
             CREATE TABLE IF NOT EXISTS cached_surahs (
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                source TEXT NOT NULL,
                fetched_at INTEGER NOT NULL,
                data_version INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (rewayat_id, surah_number)
             );",
        )
        .map_err(map_sqlite_err)?;

        if !column_exists(&conn, "cached_surahs", "data_version")? {
            conn.execute_batch(
                "ALTER TABLE cached_surahs ADD COLUMN data_version INTEGER NOT NULL DEFAULT 0;",
            )
            .map_err(map_sqlite_err)?;
        }

        Ok(Self {
            inner: Mutex::new(LocalCacheInner {
                conn,
                has_cached_surahs: true,
                has_data_version_col: true,
                fresh_cache: LruCache::new(nonzero_cap(SURAH_TIMINGS_CACHE_CAP)),
            }),
            read_only: false,
        })
    }

    /// Reads cached timings for `(rewayat_id, surah)` enforcing the atomic `cached_surahs` guard.
    ///
    /// Returns `Ok(None)` when not cached (including interrupted partial writes missing their
    /// `cached_surahs` commit row). Fresh rows (`data_version == TIMESTAMP_DATA_VERSION`) are
    /// cached in the in-memory LRU; stale rows are returned uncached as offline fallback.
    pub fn get_surah_timings(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> BayaanResult<Option<CachedSurahTimings>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let cache_key = (rewayat_id.to_owned(), surah);
        let mut inner = lock_mutex(&self.inner, TIMESTAMPS_CACHE_DB_FILENAME)?;
        if let Some(cached) = inner.fresh_cache.get(&cache_key) {
            return Ok(Some(cached.clone()));
        }

        if !table_exists(&inner.conn, "ayah_timestamps")? {
            return Ok(None);
        }

        let (source, fetched_at_ms, data_version) = if inner.has_cached_surahs {
            let meta_sql = if inner.has_data_version_col {
                "SELECT source, fetched_at, data_version FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1"
            } else {
                "SELECT source, fetched_at, 0 FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1"
            };
            let meta: Option<(String, i64, i64)> =
                match inner
                    .conn
                    .query_row(meta_sql, (rewayat_id, i64::from(surah)), |row| {
                        Ok((row.get(0)?, row.get(1)?, row.get(2)?))
                    }) {
                    Ok(m) => Some(m),
                    Err(rusqlite::Error::QueryReturnedNoRows) => None,
                    Err(e) => return Err(map_sqlite_err(e)),
                };
            let Some((src, fetched, ver_i)) = meta else {
                // Atomic complete-surah guard: no `cached_surahs` row => treat as uncached!
                return Ok(None);
            };
            (
                src,
                fetched,
                i64_to_u32(ver_i.max(0), "cached_surahs.data_version")?,
            )
        } else {
            ("local".to_owned(), 0, 0)
        };

        let mut timings = Vec::new();
        {
            let mut stmt = inner
                .conn
                .prepare(
                    "SELECT ayah_number, timestamp_from, timestamp_to, duration_ms
                       FROM ayah_timestamps
                      WHERE rewayat_id = ?1 AND surah_number = ?2
                      ORDER BY ayah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map((rewayat_id, i64::from(surah)), |row| {
                    Ok((
                        row.get::<_, i64>(0)?,
                        row.get::<_, i64>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, i64>(3)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            for row in rows {
                let (ayah_i, from_i, to_i, dur_i) = row.map_err(map_sqlite_err)?;
                if ayah_i < 0 {
                    continue;
                }
                let ayah = i64_to_u16(ayah_i, "ayah_timestamps.ayah_number")?;
                let from_ms = i64_to_u64_clamped(from_i);
                let to_ms = i64_to_u64_clamped(to_i).max(from_ms);
                timings.push(RawAyahTiming {
                    surah,
                    ayah,
                    timestamp_from_ms: from_ms,
                    timestamp_to_ms: to_ms,
                    duration_ms: i64_to_u64_clamped(dur_i),
                });
            }
        }

        if timings.is_empty() {
            return Ok(None);
        }
        timings.sort_by_key(|t| (t.timestamp_from_ms, t.ayah));

        let is_fresh = data_version >= TIMESTAMP_DATA_VERSION;
        let payload = CachedSurahTimings {
            timings,
            source,
            fetched_at_ms,
            data_version,
            is_fresh,
        };
        if is_fresh {
            inner.fresh_cache.put(cache_key, payload.clone());
        }
        Ok(Some(payload))
    }

    /// Atomically writes a complete surah's timing rows inside a single transaction,
    /// inserting the `cached_surahs` commit marker LAST (`TimestampDatabaseService.writeTimestamps`).
    pub fn write_surah_timings(
        &self,
        rewayat_id: &str,
        surah: u16,
        timings: &[RawAyahTiming],
        source: &str,
        fetched_at_ms: i64,
        data_version: u32,
    ) -> BayaanResult<()> {
        if self.read_only {
            return Err(BayaanError::DatabaseError {
                message: "cannot write to read-only timestamps cache".to_owned(),
            });
        }
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let mut inner = lock_mutex(&self.inner, TIMESTAMPS_CACHE_DB_FILENAME)?;
        let tx = inner
            .conn
            .transaction_with_behavior(rusqlite::TransactionBehavior::Immediate)
            .map_err(map_sqlite_err)?;

        tx.execute(
            "DELETE FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2",
            (rewayat_id, i64::from(surah)),
        )
        .map_err(map_sqlite_err)?;
        tx.execute(
            "DELETE FROM ayah_timestamps WHERE rewayat_id = ?1 AND surah_number = ?2",
            (rewayat_id, i64::from(surah)),
        )
        .map_err(map_sqlite_err)?;

        {
            let mut ins = tx
                .prepare(
                    "INSERT INTO ayah_timestamps (
                        rewayat_id, surah_number, ayah_number, timestamp_from, timestamp_to, duration_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                )
                .map_err(map_sqlite_err)?;
            for t in timings {
                let dur = if t.duration_ms > 0 {
                    t.duration_ms
                } else {
                    t.timestamp_to_ms.saturating_sub(t.timestamp_from_ms)
                };
                ins.execute((
                    rewayat_id,
                    i64::from(surah),
                    i64::from(t.ayah),
                    t.timestamp_from_ms.min(i64::MAX as u64) as i64,
                    t.timestamp_to_ms.min(i64::MAX as u64) as i64,
                    dur.min(i64::MAX as u64) as i64,
                ))
                .map_err(map_sqlite_err)?;
            }
        }

        tx.execute(
            "INSERT OR REPLACE INTO cached_surahs (
                rewayat_id, surah_number, source, fetched_at, data_version
             ) VALUES (?1, ?2, ?3, ?4, ?5)",
            (
                rewayat_id,
                i64::from(surah),
                source,
                fetched_at_ms,
                i64::from(data_version),
            ),
        )
        .map_err(map_sqlite_err)?;

        tx.commit().map_err(map_sqlite_err)?;

        let cache_key = (rewayat_id.to_owned(), surah);
        if data_version >= TIMESTAMP_DATA_VERSION && !timings.is_empty() {
            let mut sorted = timings.to_vec();
            sorted.sort_by_key(|t| (t.timestamp_from_ms, t.ayah));
            inner.fresh_cache.put(
                cache_key,
                CachedSurahTimings {
                    timings: sorted,
                    source: source.to_owned(),
                    fetched_at_ms,
                    data_version,
                    is_fresh: true,
                },
            );
        } else {
            inner.fresh_cache.pop(&cache_key);
        }
        Ok(())
    }

    /// Returns `true` iff `(rewayat_id, surah)` is cached (enforcing `cached_surahs` whenever
    /// that table exists; falling back to `ayah_timestamps` strictly for legacy pre-v5 schemas
    /// that lack a `cached_surahs` table).
    pub fn is_surah_cached(&self, rewayat_id: &str, surah: u16) -> BayaanResult<bool> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let inner = lock_mutex(&self.inner, TIMESTAMPS_CACHE_DB_FILENAME)?;
        if inner.fresh_cache.contains(&(rewayat_id.to_owned(), surah)) {
            return Ok(true);
        }
        if inner.has_cached_surahs {
            let exists: i64 = inner
                .conn
                .query_row(
                    "SELECT EXISTS(SELECT 1 FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1)",
                    (rewayat_id, i64::from(surah)),
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            return Ok(exists != 0);
        }
        if !table_exists(&inner.conn, "ayah_timestamps")? {
            return Ok(false);
        }
        let exists: i64 = inner
            .conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM ayah_timestamps WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1)",
                (rewayat_id, i64::from(surah)),
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;
        Ok(exists != 0)
    }

    /// Returns `true` iff `(rewayat_id, surah)` is cached with `data_version >= TIMESTAMP_DATA_VERSION`.
    pub fn is_surah_fresh(&self, rewayat_id: &str, surah: u16) -> BayaanResult<bool> {
        Ok(self
            .cached_data_version(rewayat_id, surah)?
            .is_some_and(|ver| ver >= TIMESTAMP_DATA_VERSION))
    }

    /// Returns `(source, data_version, is_fresh)` if `(rewayat_id, surah)` is cached,
    /// enforcing the atomic `cached_surahs` commit guard whenever `cached_surahs` exists.
    pub fn surah_cache_status(
        &self,
        rewayat_id: &str,
        surah: u16,
    ) -> BayaanResult<Option<(String, u32, bool)>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let inner = lock_mutex(&self.inner, TIMESTAMPS_CACHE_DB_FILENAME)?;
        if let Some(cached) = inner.fresh_cache.peek(&(rewayat_id.to_owned(), surah)) {
            return Ok(Some((
                cached.source.clone(),
                cached.data_version,
                cached.is_fresh,
            )));
        }
        if inner.has_cached_surahs {
            let sql = if inner.has_data_version_col {
                "SELECT source, data_version FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1"
            } else {
                "SELECT source, 0 FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1"
            };
            match inner
                .conn
                .query_row(sql, (rewayat_id, i64::from(surah)), |row| {
                    Ok((row.get::<_, String>(0)?, row.get::<_, i64>(1)?))
                }) {
                Ok((src, ver_i)) => {
                    let ver = i64_to_u32(ver_i.max(0), "cached_surahs.data_version")?;
                    return Ok(Some((src, ver, ver >= TIMESTAMP_DATA_VERSION)));
                }
                Err(rusqlite::Error::QueryReturnedNoRows) => return Ok(None),
                Err(e) => return Err(map_sqlite_err(e)),
            }
        }
        if !table_exists(&inner.conn, "ayah_timestamps")? {
            return Ok(None);
        }
        let exists: i64 = inner
            .conn
            .query_row(
                "SELECT EXISTS(SELECT 1 FROM ayah_timestamps WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1)",
                (rewayat_id, i64::from(surah)),
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;
        if exists != 0 {
            Ok(Some(("local".to_owned(), 0, false)))
        } else {
            Ok(None)
        }
    }

    /// Returns the stored `data_version` for `(rewayat_id, surah)`, or `None` if uncached.
    pub fn cached_data_version(&self, rewayat_id: &str, surah: u16) -> BayaanResult<Option<u32>> {
        let _ = VerseKey::max_ayah_for_surah(surah)?;
        let inner = lock_mutex(&self.inner, TIMESTAMPS_CACHE_DB_FILENAME)?;
        if !inner.has_cached_surahs {
            return Ok(None);
        }
        let sql = if inner.has_data_version_col {
            "SELECT data_version FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1"
        } else {
            "SELECT 0 FROM cached_surahs WHERE rewayat_id = ?1 AND surah_number = ?2 LIMIT 1"
        };
        match inner
            .conn
            .query_row(sql, (rewayat_id, i64::from(surah)), |row| {
                row.get::<_, i64>(0)
            }) {
            Ok(ver) => Ok(Some(i64_to_u32(ver.max(0), "cached_surahs.data_version")?)),
            Err(rusqlite::Error::QueryReturnedNoRows) => Ok(None),
            Err(e) => Err(map_sqlite_err(e)),
        }
    }

    /// Evicts all in-memory cached surahs (called on memory pressure).
    pub fn clear_caches(&self) -> (usize, usize) {
        let Ok(mut inner) = self.inner.lock() else {
            return (0, 0);
        };
        let entries = inner.fresh_cache.len();
        let mut freed_bytes = 0usize;
        for ((rewayat_id, _), payload) in inner.fresh_cache.iter() {
            freed_bytes = freed_bytes
                .saturating_add(rewayat_id.capacity())
                .saturating_add(
                    payload
                        .timings
                        .capacity()
                        .saturating_mul(std::mem::size_of::<RawAyahTiming>()),
                )
                .saturating_add(96);
        }
        inner.fresh_cache.clear();
        (entries, freed_bytes)
    }
}
