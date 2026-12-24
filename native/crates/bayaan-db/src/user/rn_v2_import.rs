//! Non-destructive reader that imports the React Native v2 database into [`UserDb`].

use super::{UserDb, UserPlaylist, UserPlaylistItem};
use crate::sqlite::{
    column_exists, i64_to_u32, lock_mutex, map_sqlite_err, open_read_only, table_exists,
};
use bayaan_models::{BayaanResult, Bookmark, VerseHighlight, VerseKey, VerseNote};
use rusqlite::Connection;
use serde::{Deserialize, Serialize};
use std::path::Path;

/// Summary returned by [`UserDb::migrate_from_rn_v2`].
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct V2MigrationReport {
    pub bookmarks_imported: usize,
    pub notes_imported: usize,
    pub highlights_imported: usize,
    pub playlists_imported: usize,
    pub playlist_items_imported: usize,
    pub skipped_invalid: usize,
}

impl UserDb {
    // ── Non-Destructive RN v2 Migration Reader ──────────────────────────────

    /// Non-destructively reads an existing React Native v2 SQLite database (such as
    /// `verse-annotations.db` or `playlists.db`) in strict **`SQLITE_OPEN_READ_ONLY`** mode
    /// and imports bookmarks, notes, highlights, and playlists inside one atomic transaction.
    ///
    /// Safe to run multiple times (`INSERT OR IGNORE` preserves existing v3 records and prevents
    /// duplicates). The legacy SQLite file is never modified or deleted.
    pub fn migrate_from_rn_v2(
        &self,
        legacy_db_path: impl AsRef<Path>,
    ) -> BayaanResult<V2MigrationReport> {
        let legacy = open_read_only(legacy_db_path)?;
        self.migrate_from_rn_v2_connection(&legacy)
    }

    /// Runs the non-destructive v2 migration from an already-open read-only legacy connection.
    pub fn migrate_from_rn_v2_connection(
        &self,
        legacy: &Connection,
    ) -> BayaanResult<V2MigrationReport> {
        let mut report = V2MigrationReport::default();

        let legacy_bookmarks = read_legacy_bookmarks(legacy, &mut report.skipped_invalid)?;
        let legacy_notes = read_legacy_notes(legacy, &mut report.skipped_invalid)?;
        let legacy_highlights = read_legacy_highlights(legacy, &mut report.skipped_invalid)?;
        let (legacy_playlists, legacy_playlist_items) =
            read_legacy_playlists(legacy, &mut report.skipped_invalid)?;

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        for b in &legacy_bookmarks {
            let rewayah_slug = b
                .label
                .as_deref()
                .and_then(|lbl| lbl.strip_prefix("rewayah:"))
                .map(crate::rn_annotations::canonicalize_persisted_rewayah_id)
                .unwrap_or("hafs");
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO bookmarks (
                        id, verse_key, surah_number, ayah_number,
                        page_number, folder_id, label, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, NULL, ?6, ?7, ?8, ?9)",
                    (
                        &b.id,
                        b.verse_key.as_key_string(),
                        i64::from(b.verse_key.surah),
                        i64::from(b.verse_key.ayah),
                        b.page_number.map(i64::from),
                        b.label.as_deref(),
                        rewayah_slug,
                        b.created_at_ms,
                        b.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.bookmarks_imported += changed;
        }

        for n in &legacy_notes {
            let tags_json = serde_json::to_string(&n.tags).unwrap_or_else(|_| "[]".to_owned());
            let rewayah_slug = n
                .tags
                .iter()
                .find_map(|t| t.strip_prefix("rewayah:"))
                .map(crate::rn_annotations::canonicalize_persisted_rewayah_id)
                .unwrap_or("hafs");
            let linked_verses: Vec<&str> = n
                .tags
                .iter()
                .filter_map(|t| t.strip_prefix("verse:"))
                .collect();
            let verse_keys_csv = if linked_verses.is_empty() {
                None
            } else {
                Some(linked_verses.join(","))
            };
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_notes (
                        id, verse_key, surah_number, ayah_number, body, tags_json,
                        verse_keys, rewayah_id, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10)",
                    (
                        &n.id,
                        n.verse_key.as_key_string(),
                        i64::from(n.verse_key.surah),
                        i64::from(n.verse_key.ayah),
                        &n.body,
                        tags_json,
                        verse_keys_csv.as_deref(),
                        rewayah_slug,
                        n.created_at_ms,
                        n.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.notes_imported += changed;
        }

        for h in &legacy_highlights {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO verse_highlights (
                        id, verse_key, surah_number, ayah_number, page_number,
                        word_from, word_to, color_hex, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, ?5, ?6, ?7, ?8, ?9)",
                    (
                        &h.id,
                        h.verse_key.as_key_string(),
                        i64::from(h.verse_key.surah),
                        i64::from(h.verse_key.ayah),
                        h.word_from.map(i64::from),
                        h.word_to.map(i64::from),
                        &h.color_hex,
                        h.created_at_ms,
                        h.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.highlights_imported += changed;
        }

        for p in &legacy_playlists {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlists (
                        id, name, description, color, created_at_ms, updated_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                    (
                        &p.id,
                        &p.name,
                        p.description.as_deref(),
                        &p.color,
                        p.created_at_ms,
                        p.updated_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.playlists_imported += changed;
        }

        for item in &legacy_playlist_items {
            let changed = tx
                .execute(
                    "INSERT OR IGNORE INTO playlist_items (
                        id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
                    (
                        &item.id,
                        &item.playlist_id,
                        i64::from(item.surah_number),
                        &item.reciter_id,
                        item.rewayat_id.as_deref(),
                        i64::from(item.order_index),
                        item.added_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            report.playlist_items_imported += changed;
        }

        tx.execute(
            "INSERT OR REPLACE INTO user_meta (key, value) VALUES ('migration_v2_completed', '1')",
            [],
        )
        .map_err(map_sqlite_err)?;

        tx.commit().map_err(map_sqlite_err)?;
        Ok(report)
    }
}

// ── RN v2 Legacy Schema Readers ─────────────────────────────────────────────

fn read_legacy_bookmarks(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<Bookmark>> {
    if !table_exists(legacy, "bookmarks")? {
        return Ok(Vec::new());
    }
    let has_rewayah = column_exists(legacy, "bookmarks", "rewayah_id")?;
    let sql = if has_rewayah {
        "SELECT id, verse_key, created_at, rewayah_id FROM bookmarks"
    } else {
        "SELECT id, verse_key, created_at, NULL FROM bookmarks"
    };
    let mut stmt = legacy.prepare(sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, Option<String>>(3)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_str, created_at, rewayah_id) = row.map_err(map_sqlite_err)?;
        let Ok(verse_key) = VerseKey::parse(&vk_str) else {
            *skipped_invalid += 1;
            continue;
        };
        let label = rewayah_id
            .filter(|s| !s.is_empty())
            .map(|r| format!("rewayah:{r}"));
        out.push(Bookmark {
            id,
            verse_key,
            page_number: None,
            folder_id: None,
            label,
            created_at_ms: created_at,
            updated_at_ms: created_at,
        });
    }
    Ok(out)
}

fn read_legacy_notes(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<VerseNote>> {
    if !table_exists(legacy, "notes")? {
        return Ok(Vec::new());
    }
    let has_verse_keys = column_exists(legacy, "notes", "verse_keys")?;
    let has_rewayah = column_exists(legacy, "notes", "rewayah_id")?;
    let vk_col = if has_verse_keys { "verse_keys" } else { "NULL" };
    let rew_col = if has_rewayah { "rewayah_id" } else { "NULL" };
    let sql = format!(
        "SELECT id, verse_key, content, created_at, updated_at, {vk_col}, {rew_col} FROM notes"
    );
    let mut stmt = legacy.prepare(&sql).map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, Option<String>>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_str, body, created_at, updated_at, verse_keys_csv, rewayah_id) =
            row.map_err(map_sqlite_err)?;
        let Ok(verse_key) = VerseKey::parse(&vk_str) else {
            *skipped_invalid += 1;
            continue;
        };
        let mut tags = Vec::new();
        if let Some(rew) = rewayah_id.filter(|s| !s.is_empty()) {
            tags.push(format!("rewayah:{rew}"));
        }
        if let Some(csv) = verse_keys_csv.filter(|s| !s.is_empty()) {
            for linked in csv.split(',').map(str::trim).filter(|s| !s.is_empty()) {
                tags.push(format!("verse:{linked}"));
            }
        }
        out.push(VerseNote {
            id,
            verse_key,
            body,
            tags,
            created_at_ms: created_at,
            updated_at_ms: updated_at,
        });
    }
    Ok(out)
}

fn read_legacy_highlights(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<Vec<VerseHighlight>> {
    if !table_exists(legacy, "highlights")? {
        return Ok(Vec::new());
    }
    let mut stmt = legacy
        .prepare("SELECT id, verse_key, color, created_at FROM highlights")
        .map_err(map_sqlite_err)?;
    let rows = stmt
        .query_map([], |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, vk_str, color_raw, created_at) = row.map_err(map_sqlite_err)?;
        let Ok(verse_key) = VerseKey::parse(&vk_str) else {
            *skipped_invalid += 1;
            continue;
        };
        out.push(VerseHighlight {
            id,
            verse_key,
            word_from: None,
            word_to: None,
            color_hex: normalize_legacy_highlight_color(&color_raw),
            created_at_ms: created_at,
            updated_at_ms: created_at,
        });
    }
    Ok(out)
}

fn read_legacy_playlists(
    legacy: &Connection,
    skipped_invalid: &mut usize,
) -> BayaanResult<(Vec<UserPlaylist>, Vec<UserPlaylistItem>)> {
    if !table_exists(legacy, "user_playlists")? {
        return Ok((Vec::new(), Vec::new()));
    }
    let mut playlists = Vec::new();
    {
        let mut stmt = legacy
            .prepare(
                "SELECT id, name, description, color, created_at, updated_at FROM user_playlists",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok(UserPlaylist {
                    id: row.get(0)?,
                    name: row.get(1)?,
                    description: row.get(2)?,
                    color: row.get(3)?,
                    created_at_ms: row.get(4)?,
                    updated_at_ms: row.get(5)?,
                    item_count: 0,
                })
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            playlists.push(row.map_err(map_sqlite_err)?);
        }
    }

    let mut items = Vec::new();
    if table_exists(legacy, "playlist_items")? {
        let mut stmt = legacy
            .prepare(
                "SELECT id, playlist_id, surah_id, reciter_id, rewayat_id, order_index, added_at
                   FROM playlist_items",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                    row.get::<_, i64>(6)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            let (id, playlist_id, surah_str, reciter_id, rewayat_id, order_i, added_at_ms) =
                row.map_err(map_sqlite_err)?;
            let Ok(surah_number) = surah_str.trim().parse::<u16>() else {
                *skipped_invalid += 1;
                continue;
            };
            if VerseKey::max_ayah_for_surah(surah_number).is_err() {
                *skipped_invalid += 1;
                continue;
            }
            items.push(UserPlaylistItem {
                id,
                playlist_id,
                surah_number,
                reciter_id,
                rewayat_id,
                order_index: i64_to_u32(order_i.max(0), "playlist_items.order_index")?,
                added_at_ms,
            });
        }
    }

    Ok((playlists, items))
}

/// Maps RN v2 named highlight tokens (`yellow | green | blue | orange | purple`) to canonical
/// hex colors while passing through existing `#...` hex codes verbatim.
fn normalize_legacy_highlight_color(raw: &str) -> String {
    match raw.trim().to_ascii_lowercase().as_str() {
        "yellow" => "#FFF3B0".to_owned(),
        "green" => "#B8F0C0".to_owned(),
        "blue" => "#B0D4FF".to_owned(),
        "orange" => "#FFD4B0".to_owned(),
        "purple" => "#D4B0FF".to_owned(),
        other if other.starts_with('#') => raw.trim().to_owned(),
        _ => raw.trim().to_owned(),
    }
}
