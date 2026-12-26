//! Generalized offline download registry with a storage breakdown.

use crate::sqlite::{i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

// ── Offline Download Registry ───────────────────────────────────────────────

/// Asset category stored in the unified offline download registry.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum DownloadPackKind {
    AudioSurah,
    Translation,
    Tafseer,
    Wbw,
    MushafDb,
    Font,
    Adhkar,
}

impl DownloadPackKind {
    pub const ALL: [Self; 7] = [
        Self::AudioSurah,
        Self::Translation,
        Self::Tafseer,
        Self::Wbw,
        Self::MushafDb,
        Self::Font,
        Self::Adhkar,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::AudioSurah => "audio_surah",
            Self::Translation => "translation",
            Self::Tafseer => "tafseer",
            Self::Wbw => "wbw",
            Self::MushafDb => "mushaf_db",
            Self::Font => "font",
            Self::Adhkar => "adhkar",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "audio_surah" | "audiosurah" => Some(Self::AudioSurah),
            "translation" => Some(Self::Translation),
            "tafseer" | "tafsir" => Some(Self::Tafseer),
            "wbw" => Some(Self::Wbw),
            "mushaf_db" | "mushafdb" => Some(Self::MushafDb),
            "font" => Some(Self::Font),
            "adhkar" => Some(Self::Adhkar),
            _ => None,
        }
    }
}

/// Lifecycle state of an offline downloadable asset pack.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum DownloadStatus {
    Queued,
    Downloading,
    Paused,
    Completed,
    Failed,
    Cancelled,
}

impl DownloadStatus {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Queued => "queued",
            Self::Downloading => "downloading",
            Self::Paused => "paused",
            Self::Completed => "completed",
            Self::Failed => "failed",
            Self::Cancelled => "cancelled",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "queued" => Some(Self::Queued),
            "downloading" => Some(Self::Downloading),
            "paused" => Some(Self::Paused),
            "completed" => Some(Self::Completed),
            "failed" | "error" => Some(Self::Failed),
            "cancelled" | "canceled" => Some(Self::Cancelled),
            _ => None,
        }
    }
}

/// Unified offline download entry persisted in `UserDb`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadPackRecord {
    pub pack_id: String,
    pub kind: DownloadPackKind,
    pub status: DownloadStatus,
    pub bytes_downloaded: u64,
    pub total_bytes: u64,
    pub local_path: Option<String>,
    pub sha256: Option<String>,
    /// Arbitrary JSON metadata (e.g. `{reciter_id, rewayat_id, surah_number}` or `{edition_id}`).
    pub metadata_json: String,
    pub error_message: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Storage breakdown across all completed offline downloads.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct DownloadStorageSummary {
    pub total_bytes: u64,
    pub total_packs: u32,
    pub audio_surah_bytes: u64,
    pub translation_bytes: u64,
    pub tafseer_bytes: u64,
    pub wbw_bytes: u64,
    pub mushaf_db_bytes: u64,
    pub font_bytes: u64,
    pub adhkar_bytes: u64,
}

impl UserDb {
    // ── Offline Download Registry ───────────────────────────────────────────

    /// Inserts or updates an offline download pack entry.
    pub fn upsert_download_pack(&self, record: &DownloadPackRecord) -> BayaanResult<()> {
        if record.pack_id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "pack_id must be non-empty".to_owned(),
            });
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO offline_downloads (
                pack_id, kind, status, bytes_downloaded, total_bytes,
                local_path, sha256, metadata_json, error_message,
                created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11)
             ON CONFLICT(pack_id) DO UPDATE SET
                kind = excluded.kind,
                status = excluded.status,
                bytes_downloaded = excluded.bytes_downloaded,
                total_bytes = excluded.total_bytes,
                local_path = COALESCE(excluded.local_path, offline_downloads.local_path),
                sha256 = COALESCE(excluded.sha256, offline_downloads.sha256),
                metadata_json = excluded.metadata_json,
                error_message = excluded.error_message,
                updated_at_ms = excluded.updated_at_ms",
            (
                &record.pack_id,
                record.kind.as_str(),
                record.status.as_str(),
                i64::try_from(record.bytes_downloaded).unwrap_or(i64::MAX),
                i64::try_from(record.total_bytes).unwrap_or(i64::MAX),
                record.local_path.as_deref(),
                record.sha256.as_deref(),
                &record.metadata_json,
                record.error_message.as_deref(),
                record.created_at_ms,
                record.updated_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Updates live byte progress and status for an in-flight download pack.
    pub fn update_download_progress(
        &self,
        pack_id: &str,
        status: DownloadStatus,
        bytes_downloaded: u64,
        total_bytes: u64,
        error_message: Option<&str>,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE offline_downloads
                    SET status = ?1, bytes_downloaded = ?2, total_bytes = ?3,
                        error_message = ?4, updated_at_ms = ?5
                  WHERE pack_id = ?6",
                (
                    status.as_str(),
                    i64::try_from(bytes_downloaded).unwrap_or(i64::MAX),
                    i64::try_from(total_bytes).unwrap_or(i64::MAX),
                    error_message,
                    updated_at_ms,
                    pack_id,
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Marks a download pack completed with its verified local path and optional SHA-256 checksum.
    pub fn mark_download_completed(
        &self,
        pack_id: &str,
        local_path: &str,
        total_bytes: u64,
        sha256: Option<&str>,
        updated_at_ms: i64,
    ) -> BayaanResult<bool> {
        let total_i = i64::try_from(total_bytes).unwrap_or(i64::MAX);
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE offline_downloads
                    SET status = 'completed',
                        bytes_downloaded = ?1,
                        total_bytes = ?1,
                        local_path = ?2,
                        sha256 = COALESCE(?3, sha256),
                        error_message = NULL,
                        updated_at_ms = ?4
                  WHERE pack_id = ?5",
                (total_i, local_path, sha256, updated_at_ms, pack_id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }

    /// Loads one download pack by `pack_id`.
    pub fn get_download_pack(&self, pack_id: &str) -> BayaanResult<Option<DownloadPackRecord>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!("{DOWNLOAD_PACK_SELECT} WHERE pack_id = ?1"))
            .map_err(map_sqlite_err)?;
        let mut list = read_download_packs(&mut stmt, [pack_id])?;
        Ok(list.pop())
    }

    /// Lists download packs optionally filtered by `kind` and/or `status`.
    pub fn list_download_packs(
        &self,
        kind: Option<DownloadPackKind>,
        status: Option<DownloadStatus>,
    ) -> BayaanResult<Vec<DownloadPackRecord>> {
        let conn = lock_mutex(&self.conn, "user")?;
        match (kind, status) {
            (Some(k), Some(s)) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} WHERE kind = ?1 AND status = ?2 ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, (k.as_str(), s.as_str()))
            }
            (Some(k), None) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} WHERE kind = ?1 ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, [k.as_str()])
            }
            (None, Some(s)) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} WHERE status = ?1 ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, [s.as_str()])
            }
            (None, None) => {
                let mut stmt = conn
                    .prepare(&format!(
                        "{DOWNLOAD_PACK_SELECT} ORDER BY updated_at_ms DESC, pack_id"
                    ))
                    .map_err(map_sqlite_err)?;
                read_download_packs(&mut stmt, [])
            }
        }
    }

    /// Deletes an offline download pack entry.
    pub fn delete_download_pack(&self, pack_id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM offline_downloads WHERE pack_id = ?1",
                [pack_id],
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Computes total storage consumed across all completed offline downloads by category.
    pub fn download_storage_summary(&self) -> BayaanResult<DownloadStorageSummary> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT kind, COUNT(*), COALESCE(SUM(CASE WHEN total_bytes > 0 THEN total_bytes ELSE bytes_downloaded END), 0)
                   FROM offline_downloads
                  WHERE status = 'completed'
                  GROUP BY kind",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, String>(0)?,
                    row.get::<_, i64>(1)?,
                    row.get::<_, i64>(2)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut summary = DownloadStorageSummary::default();
        for row in rows {
            let (kind_str, count_i, bytes_i) = row.map_err(map_sqlite_err)?;
            let bytes = i64_to_u64_clamped(bytes_i);
            let count = i64_to_u32(count_i.max(0), "download_storage.count")?;
            summary.total_bytes = summary.total_bytes.saturating_add(bytes);
            summary.total_packs = summary.total_packs.saturating_add(count);
            if let Some(kind) = DownloadPackKind::parse(&kind_str) {
                match kind {
                    DownloadPackKind::AudioSurah => {
                        summary.audio_surah_bytes = summary.audio_surah_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Translation => {
                        summary.translation_bytes = summary.translation_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Tafseer => {
                        summary.tafseer_bytes = summary.tafseer_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Wbw => {
                        summary.wbw_bytes = summary.wbw_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::MushafDb => {
                        summary.mushaf_db_bytes = summary.mushaf_db_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Font => {
                        summary.font_bytes = summary.font_bytes.saturating_add(bytes);
                    }
                    DownloadPackKind::Adhkar => {
                        summary.adhkar_bytes = summary.adhkar_bytes.saturating_add(bytes);
                    }
                }
            }
        }
        Ok(summary)
    }
}

const DOWNLOAD_PACK_SELECT: &str = "SELECT pack_id, kind, status, bytes_downloaded, total_bytes,
    local_path, sha256, metadata_json, error_message, created_at_ms, updated_at_ms
    FROM offline_downloads";

fn read_download_packs<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<DownloadPackRecord>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, i64>(3)?,
                row.get::<_, i64>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, Option<String>>(6)?,
                row.get::<_, String>(7)?,
                row.get::<_, Option<String>>(8)?,
                row.get::<_, i64>(9)?,
                row.get::<_, i64>(10)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            pack_id,
            kind_str,
            status_str,
            dl_i,
            total_i,
            local_path,
            sha256,
            metadata_json,
            error_message,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        let kind =
            DownloadPackKind::parse(&kind_str).ok_or_else(|| BayaanError::DatabaseError {
                message: format!("unrecognized download pack kind '{kind_str}'"),
            })?;
        let status =
            DownloadStatus::parse(&status_str).ok_or_else(|| BayaanError::DatabaseError {
                message: format!("unrecognized download status '{status_str}'"),
            })?;
        out.push(DownloadPackRecord {
            pack_id,
            kind,
            status,
            bytes_downloaded: i64_to_u64_clamped(dl_i),
            total_bytes: i64_to_u64_clamped(total_i),
            local_path,
            sha256,
            metadata_json,
            error_message,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}
