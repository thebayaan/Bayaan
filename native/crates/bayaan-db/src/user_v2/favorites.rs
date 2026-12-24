//! Favourite reciters, surahs (loved tracks) and adhkar, including reciter id remapping.

use super::listening_history::{dismissed_recitations, set_dismissed_recitations};
use crate::sqlite::{i64_to_u16, i64_to_u32, lock_mutex, map_sqlite_err};
use crate::user::{FavoriteReciter, UserDb};
use bayaan_models::{BayaanResult, VerseKey};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;

/// Summary of rows updated when remapping a merged reciter ID across all user tables.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterRemapReport {
    pub favorite_reciters_updated: usize,
    pub favorite_surahs_updated: usize,
    pub playlist_items_updated: usize,
    pub user_uploads_updated: usize,
    pub downloaded_surahs_updated: usize,
    pub listening_history_updated: usize,
}

// ── Favorites (Surahs / Loved Tracks & Adhkar) ──────────────────────────────

/// Favorited surah or loved `(surah, reciter, rewayat)` track (mirrors `lovedStore.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FavoriteSurah {
    pub id: String,
    pub surah_number: u16,
    pub reciter_id: Option<String>,
    pub rewayat_id: Option<String>,
    pub user_recitation_id: Option<String>,
    pub created_at_ms: i64,
}

/// Saved / favorited dhikr item (mirrors `AdhkarDatabaseService.ts` `dhikr_favorites`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FavoriteDhikr {
    pub dhikr_id: String,
    pub created_at_ms: i64,
}

impl UserDb {
    // ── Favorite Reciters / Surahs / Adhkar ─────────────────────────────────

    /// Toggles a favorite reciter. Returns `true` if now favorited, `false` if removed.
    pub fn toggle_favorite_reciter(
        &self,
        reciter_id: &str,
        rewayat_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<bool> {
        if self.is_favorite_reciter(reciter_id)? {
            self.remove_favorite_reciter(reciter_id)?;
            Ok(false)
        } else {
            self.add_favorite_reciter(&FavoriteReciter {
                reciter_id: reciter_id.to_owned(),
                rewayat_id: rewayat_id.map(str::to_owned),
                created_at_ms: now_ms,
            })?;
            Ok(true)
        }
    }

    /// Atomically replaces the set of favorited reciters (for `ReciterPickerSheet` Done action),
    /// preserving original `created_at_ms` timestamps for already-favorited reciters.
    pub fn set_favorite_reciters_batch(
        &self,
        reciter_ids: &[&str],
        now_ms: i64,
    ) -> BayaanResult<Vec<FavoriteReciter>> {
        let mut wanted: Vec<&str> = Vec::with_capacity(reciter_ids.len());
        let mut seen: HashSet<&str> = HashSet::with_capacity(reciter_ids.len());
        for &id in reciter_ids {
            let trimmed = id.trim();
            if !trimmed.is_empty() && seen.insert(trimmed) {
                wanted.push(trimmed);
            }
        }

        {
            let mut conn = lock_mutex(&self.conn, "user")?;
            let tx = conn.transaction().map_err(map_sqlite_err)?;

            let existing_ids: Vec<String> = {
                let mut stmt = tx
                    .prepare("SELECT reciter_id FROM favorite_reciters")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| row.get::<_, String>(0))
                    .map_err(map_sqlite_err)?;
                let mut out = Vec::new();
                for r in rows {
                    out.push(r.map_err(map_sqlite_err)?);
                }
                out
            };

            for old in &existing_ids {
                if !seen.contains(old.as_str()) {
                    tx.execute("DELETE FROM favorite_reciters WHERE reciter_id = ?1", [old])
                        .map_err(map_sqlite_err)?;
                }
            }

            for (offset, &rid) in wanted.iter().enumerate() {
                let ts = now_ms.saturating_add(i64::try_from(offset).unwrap_or(0));
                tx.execute(
                    "INSERT OR IGNORE INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
                     VALUES (?1, NULL, ?2)",
                    (rid, ts),
                )
                .map_err(map_sqlite_err)?;
            }

            tx.commit().map_err(map_sqlite_err)?;
        }

        self.list_favorite_reciters()
    }

    /// Returns total count of favorited reciters.
    pub fn count_favorite_reciters(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM favorite_reciters", [], |row| {
                    row.get(0)
                })
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "favorite_reciters.count")
        })
    }

    /// Remaps a merged reciter ID across playlists, uploads, favorites, loved surahs, downloaded
    /// surahs and listening history in one atomic transaction (`DatabaseService.remapReciterId` +
    /// `UploadsDatabaseService.remapReciterId`).
    pub fn remap_reciter_id(&self, from_id: &str, to_id: &str) -> BayaanResult<ReciterRemapReport> {
        if from_id.trim().is_empty() || to_id.trim().is_empty() || from_id == to_id {
            return Ok(ReciterRemapReport::default());
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let fav_reciters = tx
            .execute(
                "INSERT OR IGNORE INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
                 SELECT ?1, rewayat_id, created_at_ms FROM favorite_reciters WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        let _ = tx
            .execute(
                "DELETE FROM favorite_reciters WHERE reciter_id = ?1",
                [from_id],
            )
            .map_err(map_sqlite_err)?;

        // Update loved surahs safely skipping any catalogue row that would collide with target.
        let fav_surahs = tx
            .execute(
                "UPDATE OR IGNORE favorite_surahs SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        let _ = tx
            .execute(
                "DELETE FROM favorite_surahs WHERE reciter_id = ?1",
                [from_id],
            )
            .map_err(map_sqlite_err)?;

        let playlist_items = tx
            .execute(
                "UPDATE playlist_items SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;

        let user_uploads = tx
            .execute(
                "UPDATE user_uploads SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;

        let downloaded_surahs = tx
            .execute(
                "UPDATE OR IGNORE downloaded_surahs SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        let _ = tx
            .execute(
                "DELETE FROM downloaded_surahs WHERE reciter_id = ?1",
                [from_id],
            )
            .map_err(map_sqlite_err)?;

        let listening_history = tx
            .execute(
                "UPDATE listening_history SET reciter_id = ?1 WHERE reciter_id = ?2",
                (to_id, from_id),
            )
            .map_err(map_sqlite_err)?;
        // Both ids may hold the same recitation: keep the newest position.
        tx.execute(
            "DELETE FROM listening_history AS old
              WHERE old.reciter_id = ?1 AND old.is_user_upload = 0 AND EXISTS (
                    SELECT 1 FROM listening_history AS new
                     WHERE new.reciter_id = old.reciter_id AND new.is_user_upload = 0
                       AND new.rewayat_id = old.rewayat_id AND new.surah_number = old.surah_number
                       AND (new.updated_at_ms, new.id) > (old.updated_at_ms, old.id))",
            [to_id],
        )
        .map_err(map_sqlite_err)?;
        let from_prefix = format!("{from_id}:");
        let mut dismissed = dismissed_recitations(&tx)?;
        if dismissed.iter().any(|key| key.starts_with(&from_prefix)) {
            for key in &mut dismissed {
                if let Some(surah) = key.strip_prefix(&from_prefix) {
                    *key = format!("{to_id}:{surah}");
                }
            }
            set_dismissed_recitations(&tx, &dismissed)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(ReciterRemapReport {
            favorite_reciters_updated: fav_reciters,
            favorite_surahs_updated: fav_surahs,
            playlist_items_updated: playlist_items,
            user_uploads_updated: user_uploads,
            downloaded_surahs_updated: downloaded_surahs,
            listening_history_updated: listening_history,
        })
    }

    /// Adds or updates a favorite surah (or loved surah+reciter+rewayat track) while strictly
    /// isolating personal uploads (`user_recitation_id`) from catalogue recitations
    /// (`lovedStore.ts::isSameLovedRecitation`).
    pub fn add_favorite_surah(&self, fav: &FavoriteSurah) -> BayaanResult<()> {
        let reciter = fav.reciter_id.as_deref().unwrap_or("");
        let rewayat = fav.rewayat_id.as_deref().unwrap_or("");
        let upload_id = fav
            .user_recitation_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty());
        validate_loved_surah_number(fav.surah_number, upload_id)?;

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        if let Some(uid) = upload_id {
            let existing: Option<String> = tx
                .query_row(
                    "SELECT id FROM favorite_surahs WHERE user_recitation_id = ?1 LIMIT 1",
                    [uid],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if let Some(existing_id) = existing {
                tx.execute(
                    "UPDATE favorite_surahs
                        SET surah_number = ?1, reciter_id = ?2, rewayat_id = ?3, created_at_ms = ?4
                      WHERE id = ?5",
                    (
                        i64::from(fav.surah_number),
                        reciter,
                        rewayat,
                        fav.created_at_ms,
                        existing_id,
                    ),
                )
                .map_err(map_sqlite_err)?;
            } else {
                tx.execute(
                    "INSERT INTO favorite_surahs (
                        id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                     ON CONFLICT(id) DO UPDATE SET
                        surah_number = excluded.surah_number,
                        reciter_id = excluded.reciter_id,
                        rewayat_id = excluded.rewayat_id,
                        user_recitation_id = excluded.user_recitation_id,
                        created_at_ms = excluded.created_at_ms",
                    (
                        &fav.id,
                        i64::from(fav.surah_number),
                        reciter,
                        rewayat,
                        Some(uid),
                        fav.created_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        } else {
            let existing: Option<String> = tx
                .query_row(
                    "SELECT id FROM favorite_surahs
                      WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ?3
                        AND (user_recitation_id IS NULL OR user_recitation_id = '')
                      LIMIT 1",
                    (i64::from(fav.surah_number), reciter, rewayat),
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if let Some(existing_id) = existing {
                tx.execute(
                    "UPDATE favorite_surahs SET created_at_ms = ?1 WHERE id = ?2",
                    (fav.created_at_ms, existing_id),
                )
                .map_err(map_sqlite_err)?;
            } else {
                tx.execute(
                    "INSERT INTO favorite_surahs (
                        id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                     ) VALUES (?1, ?2, ?3, ?4, NULL, ?5)
                     ON CONFLICT(id) DO UPDATE SET
                        surah_number = excluded.surah_number,
                        reciter_id = excluded.reciter_id,
                        rewayat_id = excluded.rewayat_id,
                        user_recitation_id = NULL,
                        created_at_ms = excluded.created_at_ms",
                    (
                        &fav.id,
                        i64::from(fav.surah_number),
                        reciter,
                        rewayat,
                        fav.created_at_ms,
                    ),
                )
                .map_err(map_sqlite_err)?;
            }
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Removes a catalogue favorite surah / loved track matching `(surah_number, reciter_id, rewayat_id)`.
    /// Never removes personal uploads (`user_recitation_id IS NOT NULL`).
    pub fn remove_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<bool> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM favorite_surahs
                  WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ?3
                    AND (user_recitation_id IS NULL OR user_recitation_id = '')",
                (
                    i64::from(surah_number),
                    reciter_id.unwrap_or(""),
                    rewayat_id.unwrap_or(""),
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Toggles a favorite surah / loved track with strict upload isolation
    /// (`lovedStore.ts::toggleLoved` + `isSameLovedRecitation`). Returns `true` if now loved.
    pub fn toggle_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
        user_recitation_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<bool> {
        self.toggle_loved_recitation(
            surah_number,
            reciter_id,
            rewayat_id,
            user_recitation_id,
            now_ms,
        )
    }

    /// Returns `true` if the recitation is loved, implementing exact `lovedStore.ts::isSameLovedRecitation`:
    /// - Uploads (`user_recitation_id` present) match EXCLUSIVELY by `user_recitation_id`.
    /// - Catalogue tracks with a non-empty `rewayat_id` match exact `rewayat_id` OR legacy empty
    ///   `rewayat_id`, explicitly skipping uploads.
    /// - Catalogue tracks with empty `rewayat_id` match only non-upload rows with empty `rewayat_id`.
    pub fn is_loved_recitation(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
        user_recitation_id: Option<&str>,
    ) -> BayaanResult<bool> {
        let upload_id = user_recitation_id.map(str::trim).filter(|s| !s.is_empty());
        validate_loved_surah_number(surah_number, upload_id)?;
        let reciter = reciter_id.unwrap_or("");
        let rewayat = rewayat_id.unwrap_or("");

        self.with_read_conn(|conn| {
            let found: Option<i64> = if let Some(uid) = upload_id {
                conn.query_row(
                    "SELECT 1 FROM favorite_surahs WHERE user_recitation_id = ?1 LIMIT 1",
                    [uid],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            } else if rewayat.is_empty() {
                conn.query_row(
                    "SELECT 1 FROM favorite_surahs
                      WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ''
                        AND (user_recitation_id IS NULL OR user_recitation_id = '')
                      LIMIT 1",
                    (i64::from(surah_number), reciter),
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            } else {
                conn.query_row(
                    "SELECT 1 FROM favorite_surahs
                      WHERE surah_number = ?1 AND reciter_id = ?2
                        AND (rewayat_id = ?3 OR rewayat_id = '')
                        AND (user_recitation_id IS NULL OR user_recitation_id = '')
                      LIMIT 1",
                    (i64::from(surah_number), reciter, rewayat),
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            };
            Ok(found.is_some())
        })
    }

    /// Toggles a loved recitation with exact `lovedStore.ts::isSameLovedRecitation` isolation.
    pub fn toggle_loved_recitation(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
        user_recitation_id: Option<&str>,
        now_ms: i64,
    ) -> BayaanResult<bool> {
        let upload_id = user_recitation_id.map(str::trim).filter(|s| !s.is_empty());
        validate_loved_surah_number(surah_number, upload_id)?;
        let reciter = reciter_id.unwrap_or("");
        let rewayat = rewayat_id.unwrap_or("");

        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;

        let existing_id: Option<String> = if let Some(uid) = upload_id {
            tx.query_row(
                "SELECT id FROM favorite_surahs WHERE user_recitation_id = ?1 LIMIT 1",
                [uid],
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
        } else if rewayat.is_empty() {
            tx.query_row(
                "SELECT id FROM favorite_surahs
                  WHERE surah_number = ?1 AND reciter_id = ?2 AND rewayat_id = ''
                    AND (user_recitation_id IS NULL OR user_recitation_id = '')
                  LIMIT 1",
                (i64::from(surah_number), reciter),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
        } else {
            tx.query_row(
                "SELECT id FROM favorite_surahs
                  WHERE surah_number = ?1 AND reciter_id = ?2
                    AND (rewayat_id = ?3 OR rewayat_id = '')
                    AND (user_recitation_id IS NULL OR user_recitation_id = '')
                  ORDER BY CASE WHEN rewayat_id = ?3 THEN 0 ELSE 1 END
                  LIMIT 1",
                (i64::from(surah_number), reciter, rewayat),
                |row| row.get(0),
            )
            .optional()
            .map_err(map_sqlite_err)?
        };

        if let Some(id) = existing_id {
            tx.execute("DELETE FROM favorite_surahs WHERE id = ?1", [id])
                .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
            Ok(false)
        } else {
            let id = if let Some(uid) = upload_id {
                format!("fav-upload:{uid}")
            } else {
                format!("fav-surah:{surah_number}:{reciter}:{rewayat}")
            };
            tx.execute(
                "INSERT INTO favorite_surahs (
                    id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                (
                    id,
                    i64::from(surah_number),
                    reciter,
                    rewayat,
                    upload_id,
                    now_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
            Ok(true)
        }
    }

    /// Removes all loved surahs ("Unlove All Surahs" action). Returns count removed.
    pub fn clear_favorite_surahs(&self) -> BayaanResult<usize> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute("DELETE FROM favorite_surahs", [])
            .map_err(map_sqlite_err)
    }

    /// Removes loved entries belonging to deleted personal uploads (`lovedStore.ts::removeUploads`).
    pub fn remove_favorite_surahs_for_uploads(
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
                    "DELETE FROM favorite_surahs WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
        }
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }

    /// Returns `true` if catalogue `(surah_number, reciter_id, rewayat_id)` is favorited.
    pub fn is_favorite_surah(
        &self,
        surah_number: u16,
        reciter_id: Option<&str>,
        rewayat_id: Option<&str>,
    ) -> BayaanResult<bool> {
        self.is_loved_recitation(surah_number, reciter_id, rewayat_id, None)
    }

    /// Lists all favorited surahs / loved tracks newest-first.
    pub fn list_favorite_surahs(&self) -> BayaanResult<Vec<FavoriteSurah>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, surah_number, reciter_id, rewayat_id, user_recitation_id, created_at_ms
                   FROM favorite_surahs
                  ORDER BY created_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, String>(2)?,
                    row.get::<_, String>(3)?,
                    row.get::<_, Option<String>>(4)?,
                    row.get::<_, i64>(5)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut out = Vec::new();
        for row in rows {
            let (id, surah_i, reciter_s, rewayat_s, upload_id, created_at_ms) =
                row.map_err(map_sqlite_err)?;
            out.push(FavoriteSurah {
                id,
                surah_number: i64_to_u16(surah_i, "favorite_surahs.surah_number")?,
                reciter_id: if reciter_s.is_empty() {
                    None
                } else {
                    Some(reciter_s)
                },
                rewayat_id: if rewayat_s.is_empty() {
                    None
                } else {
                    Some(rewayat_s)
                },
                user_recitation_id: upload_id,
                created_at_ms,
            });
        }
        Ok(out)
    }

    /// Saves a dhikr as favorite.
    pub fn add_favorite_dhikr(&self, dhikr_id: &str, created_at_ms: i64) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO favorite_adhkar (dhikr_id, created_at_ms)
             VALUES (?1, ?2)
             ON CONFLICT(dhikr_id) DO UPDATE SET created_at_ms = excluded.created_at_ms",
            (dhikr_id, created_at_ms),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Removes a dhikr from favorites. Returns `true` if deleted.
    pub fn remove_favorite_dhikr(&self, dhikr_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM favorite_adhkar WHERE dhikr_id = ?1",
                [dhikr_id],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Toggles a favorite dhikr. Returns `true` if now favorited.
    pub fn toggle_favorite_dhikr(&self, dhikr_id: &str, now_ms: i64) -> BayaanResult<bool> {
        if self.is_favorite_dhikr(dhikr_id)? {
            self.remove_favorite_dhikr(dhikr_id)?;
            Ok(false)
        } else {
            self.add_favorite_dhikr(dhikr_id, now_ms)?;
            Ok(true)
        }
    }

    /// Returns `true` if `dhikr_id` is saved as favorite.
    pub fn is_favorite_dhikr(&self, dhikr_id: &str) -> BayaanResult<bool> {
        self.with_read_conn(|conn| {
            let found: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM favorite_adhkar WHERE dhikr_id = ?1 LIMIT 1",
                    [dhikr_id],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            Ok(found.is_some())
        })
    }

    /// Lists all favorite adhkar newest-first.
    pub fn list_favorite_adhkar(&self) -> BayaanResult<Vec<FavoriteDhikr>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT dhikr_id, created_at_ms
                       FROM favorite_adhkar
                      ORDER BY created_at_ms DESC, dhikr_id",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(FavoriteDhikr {
                        dhikr_id: row.get(0)?,
                        created_at_ms: row.get(1)?,
                    })
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for row in rows {
                out.push(row.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })
    }

    /// Returns total count of saved/favorite adhkar.
    pub fn count_favorite_adhkar(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM favorite_adhkar", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "favorite_adhkar.count")
        })
    }
}

/// Validates `surah_number` for loved/favorite recitation rows.
///
/// Catalogue recitations (`upload_id.is_none()`) must always reference a valid surah (`1..=114`).
/// Personal uploads (`upload_id.is_some()`) may legitimately carry `surah_number == 0`
/// (e.g., `upload_type == "other"` non-surah audio), while any non-zero `surah_number` is still
/// validated against `1..=114`.
fn validate_loved_surah_number(surah_number: u16, upload_id: Option<&str>) -> BayaanResult<()> {
    if upload_id.is_none() || surah_number != 0 {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
    }
    Ok(())
}
