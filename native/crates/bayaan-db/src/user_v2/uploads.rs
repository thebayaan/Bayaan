//! User audio uploads and custom reciters: registry, organising, cascading deletion and orphan detection.

use crate::sqlite::{i64_to_u16, i64_to_u32, i64_to_u64_clamped, lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult, VerseKey};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};
use std::collections::HashSet;
use std::path::{Path, PathBuf};

/// Subdirectory under `Documents/` holding uploaded audio files (`UploadsService.ts`).
pub const UPLOADS_SUBDIR: &str = "user-recitations";

/// Non-blocking large upload warning threshold (100 MiB, `UploadsService.ts`).
pub const UPLOAD_LARGE_FILE_WARNING_BYTES: u64 = 100 * 1024 * 1024;

/// Interval between automatic upload orphan sweeps (7 days, `UploadsService.ts`).
pub const UPLOAD_ORPHAN_CHECK_INTERVAL_MS: i64 = 7 * 24 * 60 * 60 * 1_000;

/// Post-boot delay before running orphan upload cleanup (`UploadsService.ts`).
pub const UPLOAD_ORPHAN_CHECK_DELAY_MS: u64 = 3_000;

/// `user_meta` key storing the Unix-ms timestamp of the last upload orphan check (`UploadsService.ts`).
pub const UPLOAD_ORPHAN_CHECK_META_KEY: &str = "uploads_last_orphan_check";

/// Maximum title length for `"other"` uploaded audio (`OrganizeRecitationSheet.tsx`).
pub const UPLOAD_OTHER_TITLE_MAX_LEN: usize = 100;

/// Allowed audio MIME types in document picker (`utils/importAudio.ts`).
pub const UPLOAD_ALLOWED_MIME_TYPES: [&str; 5] = [
    "audio/mpeg",
    "audio/mp4",
    "audio/x-m4a",
    "audio/wav",
    "audio/aac",
];

/// Canonical recitation styles for uploaded audio (`constants/recitationOptions.ts`).
pub const UPLOAD_STYLE_OPTIONS: [&str; 4] = ["murattal", "mojawwad", "molim", "hadr"];

// ── Upload Organization, Deletion Cascade, Orphan Detection & ShareExtension ─

/// Three-state patch field for partial metadata updates (distinguishes unchanged vs explicit clear).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub enum FieldPatch<T> {
    #[default]
    Keep,
    Set(T),
    Clear,
}

/// Metadata update payload mirroring `OrganizeRecitationSheet.tsx` & `UploadsDatabaseService.updateTags`.
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserUploadOrganizeUpdate {
    pub upload_type: FieldPatch<UserUploadType>,
    pub title: FieldPatch<String>,
    pub category: FieldPatch<UserUploadCategory>,
    pub reciter_id: FieldPatch<String>,
    pub custom_reciter_id: FieldPatch<String>,
    pub surah_number: FieldPatch<u16>,
    pub start_verse: FieldPatch<u16>,
    pub end_verse: FieldPatch<u16>,
    pub rewayah: FieldPatch<String>,
    pub style: FieldPatch<String>,
    pub recording_type: FieldPatch<UploadRecordingType>,
    pub duration_ms: FieldPatch<u64>,
    pub is_personal: Option<bool>,
}

/// Summary returned by [`UserDb::delete_user_uploads_cascade`] (`forgetDeletedUploads.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UploadDeletionCascadeReport {
    pub uploads_deleted: usize,
    pub loved_removed: usize,
    pub playlist_items_removed: usize,
    pub listening_history_removed: usize,
    pub file_paths_to_delete: Vec<String>,
}

/// Result of scanning `Documents/user-recitations/` against `user_uploads` (`UploadsService.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct UploadOrphanReport {
    /// Absolute file paths on disk not referenced by any `user_uploads` row.
    pub orphan_paths: Vec<String>,
    /// Total bytes reclaimable by deleting `orphan_paths`.
    pub orphan_bytes: u64,
    /// Number of referenced upload files present on disk.
    pub tracked_file_count: usize,
    /// Upload IDs whose referenced audio file is missing on disk.
    pub missing_tracked_ids: Vec<String>,
    /// Total bytes occupied on disk by referenced upload files.
    pub tracked_total_bytes: u64,
}

/// Returns `true` when an imported audio file exceeds the 100 MiB soft warning threshold
/// (`UploadsService.ts::LARGE_FILE_WARNING_BYTES`).
pub const fn upload_requires_large_file_warning(file_size_bytes: u64) -> bool {
    file_size_bytes > UPLOAD_LARGE_FILE_WARNING_BYTES
}

// ── User Audio Uploads Registry ─────────────────────────────────────────────

/// Upload classification matching `Bayaan/types/uploads.ts`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UserUploadType {
    Surah,
    Other,
}

impl UserUploadType {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Surah => "surah",
            Self::Other => "other",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "surah" => Some(Self::Surah),
            "other" => Some(Self::Other),
            _ => None,
        }
    }
}

/// Category for non-surah uploads (`"dua" | "lecture" | "tafsir" | "other"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UserUploadCategory {
    Dua,
    Lecture,
    Tafsir,
    Other,
}

impl UserUploadCategory {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Dua => "dua",
            Self::Lecture => "lecture",
            Self::Tafsir => "tafsir",
            Self::Other => "other",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "dua" => Some(Self::Dua),
            "lecture" => Some(Self::Lecture),
            "tafsir" => Some(Self::Tafsir),
            "other" => Some(Self::Other),
            _ => None,
        }
    }
}

/// Recording environment classification (`"studio" | "salah"`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum UploadRecordingType {
    Studio,
    Salah,
}

impl UploadRecordingType {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Studio => "studio",
            Self::Salah => "salah",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "studio" => Some(Self::Studio),
            "salah" => Some(Self::Salah),
            _ => None,
        }
    }
}

/// User-defined custom reciter for personal audio imports (`uploads.db` `custom_reciters`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CustomReciter {
    pub id: String,
    pub name: String,
    pub image_uri: Option<String>,
    pub created_at_ms: i64,
}

/// Imported local audio file metadata (mirrors `UploadedRecitation` in `Bayaan/types/uploads.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct UserUpload {
    pub id: String,
    pub local_path: String,
    pub original_filename: String,
    pub title: Option<String>,
    pub reciter_id: Option<String>,
    pub custom_reciter_id: Option<String>,
    pub surah_number: Option<u16>,
    pub start_verse: Option<u16>,
    pub end_verse: Option<u16>,
    pub duration_ms: Option<u64>,
    pub upload_type: Option<UserUploadType>,
    pub category: Option<UserUploadCategory>,
    pub rewayah: Option<String>,
    pub style: Option<String>,
    pub recording_type: Option<UploadRecordingType>,
    pub is_personal: bool,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl UserDb {
    // ── User Audio Uploads Registry ─────────────────────────────────────────

    /// Inserts or updates a custom reciter for user uploads.
    pub fn upsert_custom_reciter(&self, reciter: &CustomReciter) -> BayaanResult<()> {
        if reciter.id.trim().is_empty() || reciter.name.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "custom reciter id and name must be non-empty".to_owned(),
            });
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO custom_reciters (id, name, image_uri, created_at_ms)
             VALUES (?1, ?2, ?3, ?4)
             ON CONFLICT(id) DO UPDATE SET
                name = excluded.name,
                image_uri = excluded.image_uri",
            (
                &reciter.id,
                &reciter.name,
                reciter.image_uri.as_deref(),
                reciter.created_at_ms,
            ),
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Lists all custom reciters newest-first.
    pub fn list_custom_reciters(&self) -> BayaanResult<Vec<CustomReciter>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(
                "SELECT id, name, image_uri, created_at_ms
                   FROM custom_reciters
                  ORDER BY created_at_ms DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok(CustomReciter {
                    id: row.get(0)?,
                    name: row.get(1)?,
                    image_uri: row.get(2)?,
                    created_at_ms: row.get(3)?,
                })
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for r in rows {
            out.push(r.map_err(map_sqlite_err)?);
        }
        Ok(out)
    }

    /// Deletes a custom reciter (cascades `custom_reciter_id = NULL` on uploads).
    pub fn delete_custom_reciter(&self, id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM custom_reciters WHERE id = ?1", [id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Inserts or updates a user-uploaded audio recording in the uploads registry.
    pub fn upsert_user_upload(&self, upload: &UserUpload) -> BayaanResult<()> {
        if let Some(surah) = upload.surah_number {
            let max_ayah = VerseKey::max_ayah_for_surah(surah)?;
            if let Some(start) = upload.start_verse
                && (start == 0 || start > max_ayah)
            {
                return Err(BayaanError::InvalidAyah {
                    surah,
                    ayah: start,
                    max_ayah,
                });
            }
            if let Some(end) = upload.end_verse
                && (end == 0 || end > max_ayah)
            {
                return Err(BayaanError::InvalidAyah {
                    surah,
                    ayah: end,
                    max_ayah,
                });
            }
        }
        let duration_i = upload
            .duration_ms
            .map(|d| i64::try_from(d).unwrap_or(i64::MAX));
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute(
            "INSERT INTO user_uploads (
                id, local_path, original_filename, title, reciter_id, custom_reciter_id,
                surah_number, start_verse, end_verse, duration_ms, upload_type, category,
                rewayah, style, recording_type, is_personal, created_at_ms, updated_at_ms
             ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18)
             ON CONFLICT(id) DO UPDATE SET
                local_path = excluded.local_path,
                original_filename = excluded.original_filename,
                title = excluded.title,
                reciter_id = excluded.reciter_id,
                custom_reciter_id = excluded.custom_reciter_id,
                surah_number = excluded.surah_number,
                start_verse = excluded.start_verse,
                end_verse = excluded.end_verse,
                duration_ms = excluded.duration_ms,
                upload_type = excluded.upload_type,
                category = excluded.category,
                rewayah = excluded.rewayah,
                style = excluded.style,
                recording_type = excluded.recording_type,
                is_personal = excluded.is_personal,
                updated_at_ms = excluded.updated_at_ms",
            rusqlite::params![
                &upload.id,
                &upload.local_path,
                &upload.original_filename,
                upload.title.as_deref(),
                upload.reciter_id.as_deref(),
                upload.custom_reciter_id.as_deref(),
                upload.surah_number.map(i64::from),
                upload.start_verse.map(i64::from),
                upload.end_verse.map(i64::from),
                duration_i,
                upload.upload_type.map(UserUploadType::as_str),
                upload.category.map(UserUploadCategory::as_str),
                upload.rewayah.as_deref(),
                upload.style.as_deref(),
                upload.recording_type.map(UploadRecordingType::as_str),
                if upload.is_personal { 1i64 } else { 0i64 },
                upload.created_at_ms,
                upload.updated_at_ms,
            ],
        )
        .map_err(map_sqlite_err)?;
        Ok(())
    }

    /// Loads one user upload by `id`.
    pub fn get_user_upload(&self, id: &str) -> BayaanResult<Option<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!("{USER_UPLOAD_SELECT} WHERE id = ?1"))
            .map_err(map_sqlite_err)?;
        let mut list = read_user_uploads(&mut stmt, [id])?;
        Ok(list.pop())
    }

    /// Lists all user audio uploads newest-first.
    pub fn list_user_uploads(&self) -> BayaanResult<Vec<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [])
    }

    /// Lists user uploads tagged with `surah_number`.
    pub fn list_user_uploads_by_surah(&self, surah_number: u16) -> BayaanResult<Vec<UserUpload>> {
        let _ = VerseKey::max_ayah_for_surah(surah_number)?;
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} WHERE surah_number = ?1 ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [i64::from(surah_number)])
    }

    /// Lists user uploads associated with a system reciter `reciter_id`.
    pub fn list_user_uploads_by_reciter(&self, reciter_id: &str) -> BayaanResult<Vec<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} WHERE reciter_id = ?1 ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [reciter_id])
    }

    /// Lists untagged user uploads (`upload_type IS NULL`).
    pub fn list_untagged_user_uploads(&self) -> BayaanResult<Vec<UserUpload>> {
        let conn = lock_mutex(&self.conn, "user")?;
        let mut stmt = conn
            .prepare(&format!(
                "{USER_UPLOAD_SELECT} WHERE upload_type IS NULL ORDER BY created_at_ms DESC, id"
            ))
            .map_err(map_sqlite_err)?;
        read_user_uploads(&mut stmt, [])
    }

    /// Deletes a user upload record by `id`.
    pub fn delete_user_upload(&self, id: &str) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute("DELETE FROM user_uploads WHERE id = ?1", [id])
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    // ── Uploaded Audio Full `uploads.db` Parity, Organize, Cascade, Orphans & ShareExtension ──

    /// Loads one custom reciter by `id` (`UploadsDatabaseService.ts::getCustomReciterById`).
    pub fn get_custom_reciter(&self, id: &str) -> BayaanResult<Option<CustomReciter>> {
        self.with_read_conn(|conn| {
            conn.query_row(
                "SELECT id, name, image_uri, created_at_ms FROM custom_reciters WHERE id = ?1",
                [id],
                |row| {
                    Ok(CustomReciter {
                        id: row.get(0)?,
                        name: row.get(1)?,
                        image_uri: row.get(2)?,
                        created_at_ms: row.get(3)?,
                    })
                },
            )
            .optional()
            .map_err(map_sqlite_err)
        })
    }

    /// Lists uploads associated with a custom reciter (`UploadsDatabaseService.ts::getByCustomReciter`).
    pub fn list_user_uploads_by_custom_reciter(
        &self,
        custom_reciter_id: &str,
    ) -> BayaanResult<Vec<UserUpload>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{USER_UPLOAD_SELECT} WHERE custom_reciter_id = ?1 ORDER BY created_at_ms DESC, id"
                ))
                .map_err(map_sqlite_err)?;
            read_user_uploads(&mut stmt, [custom_reciter_id])
        })
    }

    /// Lists uploads matching `upload_type` (`UploadsDatabaseService.ts::getByType`).
    pub fn list_user_uploads_by_type(
        &self,
        upload_type: UserUploadType,
    ) -> BayaanResult<Vec<UserUpload>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(&format!(
                    "{USER_UPLOAD_SELECT} WHERE upload_type = ?1 ORDER BY created_at_ms DESC, id"
                ))
                .map_err(map_sqlite_err)?;
            read_user_uploads(&mut stmt, [upload_type.as_str()])
        })
    }

    /// Lists non-surah (`upload_type = 'other'`) uploads (`UploadsDatabaseService.ts::getOther`).
    pub fn list_other_user_uploads(&self) -> BayaanResult<Vec<UserUpload>> {
        self.list_user_uploads_by_type(UserUploadType::Other)
    }

    /// Returns total count of uploaded audio records (`UploadsDatabaseService.ts::getTotalCount`).
    pub fn count_user_uploads(&self) -> BayaanResult<u32> {
        self.with_read_conn(|conn| {
            let count: i64 = conn
                .query_row("SELECT COUNT(*) FROM user_uploads", [], |row| row.get(0))
                .map_err(map_sqlite_err)?;
            i64_to_u32(count.max(0), "user_uploads.count")
        })
    }

    /// Applies an [`OrganizeRecitationSheet`]-compatible metadata update to an existing upload
    /// (validating surah/verse bounds, supporting explicit clear of optional fields) and returns
    /// the updated [`UserUpload`]. A new title is cut at [`UPLOAD_OTHER_TITLE_MAX_LEN`] characters,
    /// as RN's `maxLength` does; the imported file name, which may be longer, is kept.
    pub fn organize_user_upload(
        &self,
        id: &str,
        update: &UserUploadOrganizeUpdate,
        updated_at_ms: i64,
    ) -> BayaanResult<Option<UserUpload>> {
        let Some(mut upload) = self.get_user_upload(id)? else {
            return Ok(None);
        };

        let stored_title = upload.title.clone();
        apply_field_patch(&mut upload.upload_type, &update.upload_type);
        apply_field_patch(&mut upload.title, &update.title);
        apply_field_patch(&mut upload.category, &update.category);
        apply_field_patch(&mut upload.reciter_id, &update.reciter_id);
        apply_field_patch(&mut upload.custom_reciter_id, &update.custom_reciter_id);
        apply_field_patch(&mut upload.surah_number, &update.surah_number);
        apply_field_patch(&mut upload.start_verse, &update.start_verse);
        apply_field_patch(&mut upload.end_verse, &update.end_verse);
        apply_field_patch(&mut upload.rewayah, &update.rewayah);
        apply_field_patch(&mut upload.style, &update.style);
        apply_field_patch(&mut upload.recording_type, &update.recording_type);
        apply_field_patch(&mut upload.duration_ms, &update.duration_ms);
        if let Some(personal) = update.is_personal {
            upload.is_personal = personal;
        }

        if let Some(title) = upload.title.take() {
            let trimmed = title.trim();
            let kept = if stored_title.as_deref().map(str::trim) == Some(trimmed) {
                trimmed.to_owned()
            } else {
                let cut: String = trimmed.chars().take(UPLOAD_OTHER_TITLE_MAX_LEN).collect();
                cut.trim_end().to_owned()
            };
            upload.title = (!kept.is_empty()).then_some(kept);
        }

        if let (Some(start), Some(end)) = (upload.start_verse, upload.end_verse)
            && start > end
        {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid verse range {start}..={end}: start_verse > end_verse"),
            });
        }

        upload.updated_at_ms = updated_at_ms;
        self.upsert_user_upload(&upload)?;
        Ok(Some(upload))
    }

    /// Atomically deletes the specified uploads and cascades removals across `favorite_surahs`
    /// (Loved), `playlist_items`, and `listening_history` (`forgetDeletedUploads.ts`), returning
    /// the local filenames so the caller can delete them from `Documents/user-recitations/`.
    pub fn delete_user_uploads_cascade(
        &self,
        upload_ids: &[&str],
    ) -> BayaanResult<UploadDeletionCascadeReport> {
        if upload_ids.is_empty() {
            return Ok(UploadDeletionCascadeReport::default());
        }
        let mut conn = lock_mutex(&self.conn, "user")?;
        let tx = conn.transaction().map_err(map_sqlite_err)?;
        let mut report = UploadDeletionCascadeReport::default();

        for &uid in upload_ids {
            if uid.trim().is_empty() {
                continue;
            }
            if let Some(local_path) = tx
                .query_row(
                    "SELECT local_path FROM user_uploads WHERE id = ?1",
                    [uid],
                    |row| row.get::<_, String>(0),
                )
                .optional()
                .map_err(map_sqlite_err)?
            {
                report.file_paths_to_delete.push(local_path);
            }
            report.uploads_deleted += tx
                .execute("DELETE FROM user_uploads WHERE id = ?1", [uid])
                .map_err(map_sqlite_err)?;
            report.loved_removed += tx
                .execute(
                    "DELETE FROM favorite_surahs WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
            report.playlist_items_removed += tx
                .execute(
                    "DELETE FROM playlist_items WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
            report.listening_history_removed += tx
                .execute(
                    "DELETE FROM listening_history WHERE user_recitation_id = ?1",
                    [uid],
                )
                .map_err(map_sqlite_err)?;
        }

        tx.commit().map_err(map_sqlite_err)?;
        Ok(report)
    }

    /// Atomically deletes ALL uploaded audio records and cascades removals across Loved,
    /// playlists, and listening history ("Remove All Uploads").
    pub fn delete_all_user_uploads_cascade(&self) -> BayaanResult<UploadDeletionCascadeReport> {
        let all_ids: Vec<String> = self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare("SELECT id FROM user_uploads ORDER BY created_at_ms DESC")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| row.get::<_, String>(0))
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for r in rows {
                out.push(r.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })?;
        let refs: Vec<&str> = all_ids.iter().map(String::as_str).collect();
        self.delete_user_uploads_cascade(&refs)
    }

    /// Returns `true` if no upload orphan check has ever run OR `> 7 days` have elapsed since the
    /// last check (`UploadsService.ts::maybeRunOrphanCleanup`).
    pub fn should_run_upload_orphan_check(&self, now_ms: i64) -> BayaanResult<bool> {
        let Some(last_ms) = self
            .get_user_meta(UPLOAD_ORPHAN_CHECK_META_KEY)?
            .and_then(|s| s.trim().parse::<i64>().ok())
        else {
            return Ok(true);
        };
        Ok(now_ms.saturating_sub(last_ms) > UPLOAD_ORPHAN_CHECK_INTERVAL_MS)
    }

    /// Records `now_ms` as the timestamp of the latest upload orphan file check.
    pub fn mark_upload_orphan_check_ran(&self, now_ms: i64) -> BayaanResult<()> {
        self.set_user_meta(UPLOAD_ORPHAN_CHECK_META_KEY, &now_ms.to_string())
    }

    /// Scans `uploads_dir` (`Documents/user-recitations/`) against all tracked `user_uploads`
    /// rows to identify unreferenced orphan files on disk and missing tracked files
    /// (`UploadsService.ts::cleanupOrphanFiles`).
    ///
    /// No file is an orphan when the upgrade could not read the old app's `uploads.db`: the files
    /// without a row are then the user's own recordings.
    pub fn detect_orphan_upload_files(
        &self,
        uploads_dir: &Path,
    ) -> BayaanResult<UploadOrphanReport> {
        // Directory first, rows second: a file whose row is committed in between is tracked.
        let mut files: Vec<(PathBuf, String)> = Vec::new();
        if let Ok(entries) = std::fs::read_dir(uploads_dir) {
            for path in entries.flatten().map(|entry| entry.path()) {
                if path.is_file()
                    && let Some(name) = path.file_name().and_then(|n| n.to_str())
                {
                    let name = name.to_owned();
                    files.push((path, name));
                }
            }
        }

        let tracked: Vec<(String, String)> = self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare("SELECT id, local_path FROM user_uploads")
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for r in rows {
                out.push(r.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })?;

        let mut known_filenames: HashSet<String> = HashSet::with_capacity(tracked.len());
        let mut report = UploadOrphanReport::default();

        for (id, local_path) in &tracked {
            let fname = extract_basename(local_path);
            known_filenames.insert(fname.to_owned());
            let disk_path = uploads_dir.join(fname);
            match std::fs::metadata(&disk_path) {
                Ok(meta) if meta.is_file() => {
                    report.tracked_file_count += 1;
                    report.tracked_total_bytes =
                        report.tracked_total_bytes.saturating_add(meta.len());
                }
                _ => {
                    report.missing_tracked_ids.push(id.clone());
                }
            }
        }
        report.missing_tracked_ids.sort();

        if self.upgrade_skipped_source("uploads.db")? {
            return Ok(report);
        }
        for (path, name) in files {
            if !known_filenames.contains(&name) {
                let bytes = std::fs::metadata(&path).map_or(0, |m| m.len());
                report.orphan_bytes = report.orphan_bytes.saturating_add(bytes);
                report
                    .orphan_paths
                    .push(path.to_string_lossy().into_owned());
            }
        }
        report.orphan_paths.sort();

        Ok(report)
    }

    /// Computes total storage consumed on disk by tracked files in `Documents/user-recitations/`
    /// (`UploadsService.ts::getTotalStorageSize`).
    pub fn compute_uploads_storage_bytes(&self, documents_dir: &Path) -> BayaanResult<u64> {
        let uploads_dir = documents_dir.join(UPLOADS_SUBDIR);
        let report = self.detect_orphan_upload_files(&uploads_dir)?;
        Ok(report.tracked_total_bytes)
    }
}

fn apply_field_patch<T: Clone>(slot: &mut Option<T>, patch: &FieldPatch<T>) {
    match patch {
        FieldPatch::Keep => {}
        FieldPatch::Set(val) => *slot = Some(val.clone()),
        FieldPatch::Clear => *slot = None,
    }
}

fn extract_basename(path: &str) -> &str {
    let trimmed = path.trim();
    trimmed
        .rsplit(['/', '\\'])
        .find(|seg| !seg.is_empty())
        .unwrap_or(trimmed)
}

// ── Private Helpers & Row Readers ───────────────────────────────────────────

const USER_UPLOAD_SELECT: &str = "SELECT id, local_path, original_filename, title, reciter_id,
    custom_reciter_id, surah_number, start_verse, end_verse, duration_ms, upload_type,
    category, rewayah, style, recording_type, is_personal, created_at_ms, updated_at_ms
    FROM user_uploads";

fn read_user_uploads<P: rusqlite::Params>(
    stmt: &mut rusqlite::Statement<'_>,
    params: P,
) -> BayaanResult<Vec<UserUpload>> {
    let rows = stmt
        .query_map(params, |row| {
            Ok((
                row.get::<_, String>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, String>(2)?,
                row.get::<_, Option<String>>(3)?,
                row.get::<_, Option<String>>(4)?,
                row.get::<_, Option<String>>(5)?,
                row.get::<_, Option<i64>>(6)?,
                row.get::<_, Option<i64>>(7)?,
                row.get::<_, Option<i64>>(8)?,
                row.get::<_, Option<i64>>(9)?,
                row.get::<_, Option<String>>(10)?,
                row.get::<_, Option<String>>(11)?,
                row.get::<_, Option<String>>(12)?,
                row.get::<_, Option<String>>(13)?,
                row.get::<_, Option<String>>(14)?,
                row.get::<_, i64>(15)?,
                row.get::<_, i64>(16)?,
                row.get::<_, i64>(17)?,
            ))
        })
        .map_err(map_sqlite_err)?;

    let mut out = Vec::new();
    for row in rows {
        let (
            id,
            local_path,
            original_filename,
            title,
            reciter_id,
            custom_reciter_id,
            surah_opt,
            start_opt,
            end_opt,
            dur_opt,
            type_opt,
            cat_opt,
            rewayah,
            style,
            rec_type_opt,
            personal_i,
            created_at_ms,
            updated_at_ms,
        ) = row.map_err(map_sqlite_err)?;
        out.push(UserUpload {
            id,
            local_path,
            original_filename,
            title,
            reciter_id,
            custom_reciter_id,
            surah_number: surah_opt
                .map(|v| i64_to_u16(v, "user_uploads.surah_number"))
                .transpose()?,
            start_verse: start_opt
                .map(|v| i64_to_u16(v, "user_uploads.start_verse"))
                .transpose()?,
            end_verse: end_opt
                .map(|v| i64_to_u16(v, "user_uploads.end_verse"))
                .transpose()?,
            duration_ms: dur_opt.map(i64_to_u64_clamped),
            upload_type: type_opt.as_deref().and_then(UserUploadType::parse),
            category: cat_opt.as_deref().and_then(UserUploadCategory::parse),
            rewayah,
            style,
            recording_type: rec_type_opt.as_deref().and_then(UploadRecordingType::parse),
            is_personal: personal_i != 0,
            created_at_ms,
            updated_at_ms,
        });
    }
    Ok(out)
}
