//! User-created playlists and their items.

use super::UserDb;
use crate::sqlite::{i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err};
use bayaan_models::{BayaanResult, VerseKey};
use serde::{Deserialize, Serialize};

/// User-created audio playlist metadata.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserPlaylist {
    pub id: String,
    pub name: String,
    pub description: Option<String>,
    pub color: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
    pub item_count: u32,
}

/// One track inside a [`UserPlaylist`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserPlaylistItem {
    pub id: String,
    pub playlist_id: String,
    pub surah_number: u16,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub order_index: u32,
    pub added_at_ms: i64,
}

impl UserDb {
    // ── Playlists & Items (CASCADE via foreign_keys = ON) ───────────────────

    pub fn create_playlist(&self, playlist: &UserPlaylist) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO playlists (id, name, description, color, created_at_ms, updated_at_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                description = excluded.description,
                color = excluded.color,
                updated_at_ms = excluded.updated_at_ms",
            (
                &playlist.id,
                &playlist.name,
                playlist.description.as_deref(),
                &playlist.color,
                playlist.created_at_ms,
                playlist.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    pub fn delete_playlist(&self, playlist_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM playlists WHERE id = ?1", [playlist_id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn get_playlist(&self, playlist_id: &str) -> BayaanResult<Option<UserPlaylist>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT p.id, p.name, p.description, p.color, p.created_at_ms, p.updated_at_ms,
                            COUNT(pi.id) AS item_count
                       FROM playlists p
                       LEFT JOIN playlist_items pi ON pi.playlist_id = p.id
                      WHERE p.id = ?1
                      GROUP BY p.id",
                )
                .map_err(map_sqlite_err)?;
            let mut list = read_playlists(&mut stmt, [playlist_id])?;
            Ok(list.pop())
        })
    }

    pub fn list_playlists(&self) -> BayaanResult<Vec<UserPlaylist>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT p.id, p.name, p.description, p.color, p.created_at_ms, p.updated_at_ms,
                            COUNT(pi.id) AS item_count
                       FROM playlists p
                       LEFT JOIN playlist_items pi ON pi.playlist_id = p.id
                      GROUP BY p.id
                      ORDER BY p.updated_at_ms DESC, p.id",
                )
                .map_err(map_sqlite_err)?;
            read_playlists(&mut stmt, [])
        })
    }

    pub fn add_playlist_item(&self, item: &UserPlaylistItem) -> BayaanResult<()> {
        let _ = VerseKey::max_ayah_for_surah(item.surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO playlist_items (
                id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
             ON CONFLICT(id) DO UPDATE SET
                surah_number = excluded.surah_number,
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                order_index = excluded.order_index",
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
        Ok(())
    }

    pub fn remove_playlist_item(&self, item_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM playlist_items WHERE id = ?1", [item_id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn list_playlist_items(&self, playlist_id: &str) -> BayaanResult<Vec<UserPlaylistItem>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, playlist_id, surah_number, reciter_id, rewayat_id, order_index, added_at_ms
                       FROM playlist_items
                      WHERE playlist_id = ?1
                      ORDER BY order_index ASC, added_at_ms ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([playlist_id], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, String>(1)?,
                        row.get::<_, i64>(2)?,
                        row.get::<_, String>(3)?,
                        row.get::<_, Option<String>>(4)?,
                        row.get::<_, i64>(5)?,
                        row.get::<_, i64>(6)?,
                    ))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                let (id, pid, surah_i, reciter_id, rewayat_id, order_i, added_at_ms) =
                    row.map_err(map_sqlite_err)?;
                out.push(UserPlaylistItem {
                    id,
                    playlist_id: pid,
                    surah_number: i64_to_u16(surah_i, "playlist_items.surah_number")?,
                    reciter_id,
                    rewayat_id,
                    order_index: i64_to_u32(order_i.max(0), "playlist_items.order_index")?,
                    added_at_ms,
                });
            }
            Ok(out)
        })
    }
}

fn read_playlists<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<UserPlaylist>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, Option<String>>(2)?,
                row.get::<_, String>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
                row.get::<_, i64>(6)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (id, name, description, color, created_at_ms, updated_at_ms, item_count_i) =
            row.map_err(map_sqlite_err)?;
        out.push(UserPlaylist {
            id,
            name,
            description,
            color,
            created_at_ms,
            updated_at_ms,
            item_count: i64_to_u32(item_count_i.max(0), "playlists.item_count")?,
        });
    }
    Ok(out)
}
