//! Registry of downloaded surah audio.

use super::UserDb;
use crate::sqlite::{i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err};
use bayaan_models::{BayaanError, BayaanResult, VerseKey};
use serde::{Deserialize, Serialize};

/// Offline downloaded surah audio record.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadedSurah {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_number: u16,
    pub local_path: String,
    pub file_size_bytes: u64,
    pub downloaded_at_ms: i64,
}

impl UserDb {
    // ── Downloaded Surahs ───────────────────────────────────────────────────

    pub fn record_downloaded_surah(&self, record: &DownloadedSurah) -> BayaanResult<()> {
        let _ = VerseKey::max_ayah_for_surah(record.surah_number)?;
        let size_i =
            i64::try_from(record.file_size_bytes).map_err(|_| BayaanError::InvalidArgument {
                message: format!(
                    "file_size_bytes exceeds i64::MAX: {}",
                    record.file_size_bytes
                ),
            })?;
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO downloaded_surahs (
                reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6)
             ON CONFLICT(reciter_id, rewayat_id, surah_number) DO UPDATE SET
                local_path = excluded.local_path,
                file_size_bytes = excluded.file_size_bytes,
                downloaded_at_ms = excluded.downloaded_at_ms",
            (
                &record.reciter_id,
                &record.rewayat_id,
                i64::from(record.surah_number),
                &record.local_path,
                size_i,
                record.downloaded_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    pub fn remove_downloaded_surah(
        &self,
        reciter_id: &str,
        rewayat_id: &str,
        surah_number: u16,
    ) -> BayaanResult<bool> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM downloaded_surahs
                  WHERE reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3",
                (reciter_id, rewayat_id, i64::from(surah_number)),
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    pub fn get_downloaded_surah(
        &self,
        reciter_id: &str,
        rewayat_id: &str,
        surah_number: u16,
    ) -> BayaanResult<Option<DownloadedSurah>> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      WHERE reciter_id = ?1 AND rewayat_id = ?2 AND surah_number = ?3",
                )
                .map_err(map_sqlite_err)?;
            let mut list = read_downloaded_surahs(
                &mut stmt,
                (reciter_id, rewayat_id, i64::from(surah_number)),
            )?;
            Ok(list.pop())
        })
    }

    /// Lists downloads in the order they were added, oldest first (`downloadStore.ts` appends).
    pub fn list_downloaded_surahs(&self) -> BayaanResult<Vec<DownloadedSurah>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      ORDER BY downloaded_at_ms ASC, rowid ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [])
        })
    }

    pub fn list_downloaded_surahs_for_reciter(
        &self,
        reciter_id: &str,
    ) -> BayaanResult<Vec<DownloadedSurah>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      WHERE reciter_id = ?1
                      ORDER BY surah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [reciter_id])
        })
    }

    /// Atomically removes all downloaded surahs for `reciter_id` and returns the deleted records
    /// so the caller can remove the corresponding MP3 files from `Documents/`.
    pub fn remove_downloaded_surahs_for_reciter(
        &self,
        reciter_id: &str,
    ) -> BayaanResult<Vec<DownloadedSurah>> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let removed = {
            let mut stmt = tx
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      WHERE reciter_id = ?1
                      ORDER BY surah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [reciter_id])?
        };
        tx.execute(
            "DELETE FROM downloaded_surahs WHERE reciter_id = ?1",
            [reciter_id],
        )
        .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }

    /// Atomically removes ALL downloaded surahs and returns the deleted records so the caller
    /// can delete their MP3 files from `Documents/`.
    pub fn clear_all_downloaded_surahs(&self) -> BayaanResult<Vec<DownloadedSurah>> {
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let removed = {
            let mut stmt = tx
                .prepare(
                    "SELECT reciter_id, rewayat_id, surah_number, local_path, file_size_bytes, downloaded_at_ms
                       FROM downloaded_surahs
                      ORDER BY downloaded_at_ms DESC, surah_number ASC",
                )
                .map_err(map_sqlite_err)?;
            read_downloaded_surahs(&mut stmt, [])?
        };
        tx.execute("DELETE FROM downloaded_surahs", [])
            .map_err(map_sqlite_err)?;
        tx.commit().map_err(map_sqlite_err)?;
        Ok(removed)
    }

    /// Returns total count of downloaded surah rows.
    pub fn count_downloaded_surahs(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM downloaded_surahs", [], |row| {
                    row.get(0)
                })
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "downloaded_surahs.count")
        })
    }

    /// Returns total recorded `file_size_bytes` across all rows in `downloaded_surahs`.
    pub fn total_downloaded_surahs_bytes(&self) -> BayaanResult<u64> {
        self.with_read_conn(|conn| {
            let total: i64 = conn
                .query_row(
                    "SELECT COALESCE(SUM(file_size_bytes), 0) FROM downloaded_surahs",
                    [],
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            Ok(i64_to_u64_clamped(total))
        })
    }
}

fn read_downloaded_surahs<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<DownloadedSurah>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, i64>(2)?,
                row.get::<_, String>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, i64>(5)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (reciter_id, rewayat_id, surah_i, local_path, size_i, downloaded_at_ms) =
            row.map_err(map_sqlite_err)?;
        out.push(DownloadedSurah {
            reciter_id,
            rewayat_id,
            surah_number: i64_to_u16(surah_i, "downloaded_surahs.surah_number")?,
            local_path,
            file_size_bytes: i64_to_u64_clamped(size_i),
            downloaded_at_ms,
        });
    }
    Ok(out)
}
