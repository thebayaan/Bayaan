//! Playlist editing, ordering, colours and upload-track linking.

use crate::sqlite::{i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult, VerseKey};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

/// Maximum character length for a user playlist name (`CreatePlaylistSheet.tsx`).
pub const PLAYLIST_MAX_NAME_LENGTH: usize = 50;

/// Exact 12 predefined playlist colors (`CreatePlaylistSheet.tsx`).
pub const PLAYLIST_PREDEFINED_COLORS: [&str; 12] = [
    "#6366F1", "#8B5CF6", "#EC4899", "#EF4444", "#F97316", "#EAB308", "#22C55E", "#06B6D4",
    "#3B82F6", "#84CC16", "#F59E0B", "#10B981",
];

/// Picks the next unused playlist accent color from the 12 canonical `CreatePlaylistSheet.tsx`
/// palette colors (wraps deterministically if all 12 are already in use).
pub fn pick_next_playlist_color(existing_colors: &[&str]) -> &'static str {
    let used: HashSet<String> = existing_colors
        .iter()
        .map(|c| c.trim().to_ascii_uppercase())
        .collect();
    for &color in &PLAYLIST_PREDEFINED_COLORS {
        if !used.contains(&color.to_ascii_uppercase()) {
            return color;
        }
    }
    PLAYLIST_PREDEFINED_COLORS[existing_colors.len() % PLAYLIST_PREDEFINED_COLORS.len()]
}

/// Validates and trims a playlist name against `CreatePlaylistSheet.tsx` (`1..=50` chars).
pub fn validate_playlist_name(name: &str) -> BayaanResult<String> {
    let trimmed = name.trim();
    if trimmed.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "playlist name must be non-empty".to_owned(),
        });
    }
    let char_count = trimmed.chars().count();
    if char_count > PLAYLIST_MAX_NAME_LENGTH {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "playlist name length {char_count} exceeds maximum of {PLAYLIST_MAX_NAME_LENGTH} characters"
            ),
        });
    }
    Ok(trimmed.to_owned())
}

// ── Detailed Playlist Track ─────────────────────────────────────────────────

/// Playlist track including optional user-uploaded recitation linkage (`user_recitation_id`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PlaylistTrack {
    pub id: String,
    pub playlist_id: String,
    pub surah_number: u16,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub order_index: u32,
    pub added_at_ms: i64,
}

impl UserDb {
    // ── Playlist Extensions ─────────────────────────────────────────────────

    /// Updates playlist metadata (`name`, `description`, `color`, `updated_at_ms`).
    pub fn update_playlist(
        &self,
        playlist_id: &str,
        name: &str,
        description: Option<&str>,
        color: &str,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE playlists
                    SET name = ?1, description = ?2, color = ?3, updated_at_ms = ?4
                  WHERE id = ?5",
                (name, description, color, updated_at_ms, playlist_id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Inserts or updates a [`PlaylistTrack`] (supporting optional `user_recitation_id`).
    pub fn add_playlist_track(&self, track: &PlaylistTrack) -> BayaanResult<()> {
        if track.surah_number != 0 {
            let _ = VerseKey::max_ayah_for_surah(track.surah_number)?;
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO playlist_items (
                id, playlist_id, surah_number, reciter_id, rewayat_id,
                order_index, added_at_ms, user_recitation_id
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
             ON CONFLICT(id) DO UPDATE SET
                surah_number = excluded.surah_number,
                reciter_id = excluded.reciter_id,
                rewayat_id = excluded.rewayat_id,
                order_index = excluded.order_index,
                user_recitation_id = excluded.user_recitation_id",
            (
                &track.id,
                &track.playlist_id,
                i64::from(track.surah_number),
                &track.reciter_id,
                track.rewayat_id.as_deref(),
                i64::from(track.order_index),
                track.added_at_ms,
                track.user_recitation_id.as_deref(),
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Lists detailed tracks inside a playlist ordered by `order_index DESC, added_at_ms DESC`
    /// (matching `origin/develop` `DatabaseService.ts:357`, where newly appended items appear at top).
    pub fn list_playlist_tracks(&self, playlist_id: &str) -> BayaanResult<Vec<PlaylistTrack>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, playlist_id, surah_number, reciter_id, rewayat_id,
                        user_recitation_id, order_index, added_at_ms
                   FROM playlist_items
                  WHERE playlist_id = ?1
                  ORDER BY order_index DESC, added_at_ms DESC",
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
                    row.get::<_, Option<String>>(5)?,
                    row.get::<_, i64>(6)?,
                    row.get::<_, i64>(7)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (id, pid, surah_i, reciter_id, rewayat_id, upload_id, order_i, added_at_ms) =
                row.map_err(map_sqlite_err)?;
            out.push(PlaylistTrack {
                id,
                playlist_id: pid,
                surah_number: i64_to_u16(surah_i.max(0), "playlist_items.surah_number")?,
                reciter_id,
                rewayat_id,
                user_recitation_id: upload_id,
                order_index: i64_to_u32(order_i.max(0), "playlist_items.order_index")?,
                added_at_ms,
            });
        }
        Ok(out)
    }

    /// Atomically reorders tracks in `playlist_id` according to the slice order of `ordered_item_ids`,
    /// preserving any omitted items at the tail in their previous relative order so every item gets
    /// a collision-free descending `order_index` (`N-1..=0`) matching `ORDER BY order_index DESC`.
    pub fn reorder_playlist_items(
        &self,
        playlist_id: &str,
        ordered_item_ids: &[&str],
        updated_at_ms: i64,
    ) -> BayaanResult<()> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let existing_ids: Vec<String> = {
            let mut stmt = tx
                .prepare(
                    "SELECT id FROM playlist_items
                      WHERE playlist_id = ?1
                      ORDER BY order_index DESC, added_at_ms DESC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([playlist_id], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut ids = Vec::new();
            for r in rows {
                ids.push(r.map_err(map_sqlite_err)?);
            }
            ids
        };

        let existing_set: HashSet<&str> = existing_ids.iter().map(String::as_str).collect();
        let mut seen: HashSet<&str> = HashSet::with_capacity(existing_ids.len());
        let mut final_order: Vec<&str> = Vec::with_capacity(existing_ids.len());

        for &item_id in ordered_item_ids {
            if existing_set.contains(item_id) && seen.insert(item_id) {
                final_order.push(item_id);
            }
        }
        for existing in &existing_ids {
            let s = existing.as_str();
            if seen.insert(s) {
                final_order.push(s);
            }
        }

        let total = final_order.len();
        for (idx, item_id) in final_order.into_iter().enumerate() {
            let desc_idx = total.saturating_sub(1).saturating_sub(idx);
            let idx_i = i64::try_from(desc_idx).unwrap_or(0);
            tx.execute(
                "UPDATE playlist_items SET order_index = ?1 WHERE id = ?2 AND playlist_id = ?3",
                (idx_i, item_id, playlist_id),
            )
            .map_err(map_sqlite_err)?;
        }
        tx.execute(
            "UPDATE playlists SET updated_at_ms = ?1 WHERE id = ?2",
            (updated_at_ms, playlist_id),
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Returns the next `order_index` for appending a new item to `playlist_id`
    /// (`DatabaseService.ts::getNextOrderIndex`).
    pub fn next_playlist_order_index(&self, playlist_id: &str) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let max_order: Option<i64> = conn
                .query_row(
                    "SELECT MAX(order_index) FROM playlist_items WHERE playlist_id = ?1",
                    [playlist_id],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            match max_order {
                Some(m) if m >= 0 => {
                    Ok(i64_to_u32(m, "playlist_items.order_index")?.saturating_add(1))
                }
                _ => Ok(0),
            }
        })
    }

    /// Atomically appends a track to `playlist_id` if no item with the exact duplicate-prevention
    /// tuple `(surah_number, reciter_id, rewayat_id, user_recitation_id)` already exists
    /// (`PlaylistService.ts:123-150`), and bumps `playlists.updated_at_ms`.
    ///
    /// Returns `true` if inserted, `false` if skipped as a duplicate.
    pub fn add_playlist_track_dedup(
        &self,
        track: &PlaylistTrack,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        if track.surah_number != 0 {
            let _ = VerseKey::max_ayah_for_surah(track.surah_number)?;
        }
        let rw_norm = track.rewayat_id.as_deref().unwrap_or("");
        let upload_norm = track.user_recitation_id.as_deref().unwrap_or("");
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let duplicate: Option<i64> = tx
            .query_row(
                "SELECT 1 FROM playlist_items
                  WHERE playlist_id = ?1
                    AND surah_number = ?2
                    AND reciter_id = ?3
                    AND COALESCE(rewayat_id, '') = ?4
                    AND COALESCE(user_recitation_id, '') = ?5
                  LIMIT 1",
                (
                    &track.playlist_id,
                    i64::from(track.surah_number),
                    &track.reciter_id,
                    rw_norm,
                    upload_norm,
                ),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?;

        if duplicate.is_some() {
            tx.commit().map_err(map_sqlite_err)?;
            return Ok(false);
        }

        let next_order: i64 = tx
            .query_row(
                "SELECT COALESCE(MAX(order_index), -1) + 1 FROM playlist_items WHERE playlist_id = ?1",
                [&track.playlist_id],
                |row| row.get(0),
            )
            .map_err(map_sqlite_err)?;

        tx.execute(
            "INSERT INTO playlist_items (
                id, playlist_id, surah_number, reciter_id, rewayat_id,
                order_index, added_at_ms, user_recitation_id
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
            (
                &track.id,
                &track.playlist_id,
                i64::from(track.surah_number),
                &track.reciter_id,
                track.rewayat_id.as_deref().filter(|s| !s.is_empty()),
                next_order.max(0),
                track.added_at_ms,
                track
                    .user_recitation_id
                    .as_deref()
                    .filter(|s| !s.is_empty()),
            ),
        )
        .map_err(map_sqlite_err)?;

        tx.execute(
            "UPDATE playlists SET updated_at_ms = ?1 WHERE id = ?2",
            (updated_at_ms, &track.playlist_id),
        )
        .map_err(map_sqlite_err)?;

        tx.commit().map_err(map_sqlite_err)?;
        Ok(true)
    }

    /// Removes playlist items referencing any deleted upload in `user_recitation_ids`
    /// (`DatabaseService.ts::removeItemsForUploads`). Returns total items removed.
    pub fn remove_playlist_items_for_uploads(
        &self,
        user_recitation_ids: &[&str],
    ) -> BayaanResult<usize> {
        if user_recitation_ids.is_empty() {
            return Ok(0);
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let mut removed = 0usize;
        for &uid in user_recitation_ids {
            if uid.trim().is_empty() {
                continue;
            }
            removed += tx
                .execute(
                    "DELETE FROM playlist_items WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }
}
