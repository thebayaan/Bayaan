//! Row ids and timestamps, the `verse_keys` encoding, and the readers of annotation rows.

use std::sync::atomic::{AtomicUsize, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_models::BayaanResult;

use super::*;
use crate::sqlite::{i64_to_u16, map_sqlite_err};

static ID_SEQ: AtomicUsize = AtomicUsize::new(1);

pub(super) fn next_unique_id(prefix: &str, verse_key: &str, ts_ms: i64) -> String {
    let seq = ID_SEQ.fetch_add(1, Ordering::Relaxed);
    format!("{prefix}_{}_{ts_ms}_{seq}", verse_key.replace(':', "_"))
}

pub(super) fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| i64::try_from(d.as_millis()).unwrap_or(i64::MAX))
        .unwrap_or(0)
}

/// Parses `notes.verse_keys` stored either in canonical `origin/develop` CSV format (`"2:1,2:2"`)
/// or defensively from legacy JSON array format (`["2:1","2:2"]`).
pub(super) fn parse_rn_verse_keys(raw: &str) -> Vec<String> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if trimmed.starts_with('[')
        && let Ok(parsed) = serde_json::from_str::<Vec<String>>(trimmed)
    {
        return parsed
            .into_iter()
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .collect();
    }
    trimmed
        .split(',')
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned)
        .collect()
}

/// Encodes `verse_keys` in canonical `origin/develop` comma-separated anchor format (`"2:1,2:2"`).
pub(super) fn format_rn_verse_keys(verse_keys: &[String]) -> Option<String> {
    let cleaned: Vec<&str> = verse_keys
        .iter()
        .map(|s| s.trim())
        .filter(|s| !s.is_empty())
        .collect();
    if cleaned.is_empty() {
        None
    } else {
        Some(cleaned.join(","))
    }
}

pub(super) fn read_rn_bookmarks<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<RnBookmarkRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, String>(5)?,
            ))
        })
        .map_err(map_sqlite_err)?;
    let mut out = Vec::new();
    for r in rows {
        let (id, verse_key, s, a, created_at, rewayah_id) = r.map_err(map_sqlite_err)?;
        out.push(RnBookmarkRecord {
            id,
            verse_key,
            surah_number: i64_to_u16(s.max(1), "bookmarks.surah_number")?,
            ayah_number: i64_to_u16(a.max(1), "bookmarks.ayah_number")?,
            created_at,
            rewayah_id: canonicalize_persisted_rewayah_id(&rewayah_id).to_owned(),
        });
    }
    Ok(out)
}

pub(super) fn read_rn_highlights<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<RnHighlightRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, String>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;
    let mut out = Vec::new();
    for r in rows {
        let (id, verse_key, s, a, color, created_at, rewayah_id) = r.map_err(map_sqlite_err)?;
        out.push(RnHighlightRecord {
            id,
            verse_key,
            surah_number: i64_to_u16(s.max(1), "highlights.surah_number")?,
            ayah_number: i64_to_u16(a.max(1), "highlights.ayah_number")?,
            color,
            created_at,
            rewayah_id: canonicalize_persisted_rewayah_id(&rewayah_id).to_owned(),
        });
    }
    Ok(out)
}

pub(super) fn read_rn_notes<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<RnNoteRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, String>(4)?,
                row.get::<_, String>(5)?,
                row.get::<_, i64>(6)?,
                row.get::<_, i64>(7)?,
                row.get::<_, String>(8)?,
            ))
        })
        .map_err(map_sqlite_err)?;
    let mut out = Vec::new();
    for r in rows {
        let (id, vk, s, a, content, keys_raw, created_at, updated_at, rewayah_id) =
            r.map_err(map_sqlite_err)?;
        out.push(RnNoteRecord {
            id,
            verse_key: vk,
            surah_number: i64_to_u16(s.max(1), "notes.surah_number")?,
            ayah_number: i64_to_u16(a.max(1), "notes.ayah_number")?,
            content,
            verse_keys: parse_rn_verse_keys(&keys_raw),
            created_at,
            updated_at,
            rewayah_id: canonicalize_persisted_rewayah_id(&rewayah_id).to_owned(),
        });
    }
    Ok(out)
}

pub(super) fn parse_vk_pair(vk: &str) -> (u16, u16) {
    let mut parts = vk.split(':');
    let s = parts
        .next()
        .and_then(|p| p.parse::<u16>().ok())
        .unwrap_or(1);
    let a = parts
        .next()
        .and_then(|p| p.parse::<u16>().ok())
        .unwrap_or(1);
    (s.max(1), a.max(1))
}
