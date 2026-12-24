//! Favorited reciters.

use super::UserDb;
use crate::sqlite::{lock_mutex, map_sqlite_err};
use bayaan_models::BayaanResult;
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

/// Favorited reciter entry.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct FavoriteReciter {
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub created_at_ms: i64,
}

impl UserDb {
    // ── Favorite Reciters ───────────────────────────────────────────────────

    pub fn add_favorite_reciter(&self, fav: &FavoriteReciter) -> BayaanResult<()> {
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO favorite_reciters (reciter_id, rewayat_id, created_at_ms)
             VALUES (?1, ?2, ?3)
             ON CONFLICT(reciter_id) DO UPDATE SET
                rewayat_id = excluded.rewayat_id,
                created_at_ms = excluded.created_at_ms",
            (
                &fav.reciter_id,
                fav.rewayat_id.as_deref(),
                fav.created_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    pub fn remove_favorite_reciter(&self, reciter_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM favorite_reciters WHERE reciter_id = ?1",
                [reciter_id],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn is_favorite_reciter(&self, reciter_id: &str) -> BayaanResult<bool> {
        self.with_read_conn(|conn| {
            let found: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM favorite_reciters WHERE reciter_id = ?1 LIMIT 1",
                    [reciter_id],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            Ok(found.is_some())
        })
    }

    /// Lists favorite reciters in the order they were added (`favoriteRecitersStore.ts`).
    pub fn list_favorite_reciters(&self) -> BayaanResult<Vec<FavoriteReciter>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, created_at_ms
                       FROM favorite_reciters
                      ORDER BY created_at_ms ASC, rowid ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok(FavoriteReciter {
                        reciter_id: row.get(0)?,
                        rewayat_id: row.get(1)?,
                        created_at_ms: row.get(2)?,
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
}
