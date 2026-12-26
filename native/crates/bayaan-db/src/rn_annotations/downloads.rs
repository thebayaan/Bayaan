//! Read-only queries of RN's downloaded translations, tafaseer and timestamps, over a pool of connections.

use std::collections::{HashMap, HashSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::{Mutex, OnceLock};
use std::time::UNIX_EPOCH;

use rusqlite::{Connection, params};
use serde::{Deserialize, Serialize};

use crate::sqlite::{i64_to_u64_clamped, open_read_only, table_exists};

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
