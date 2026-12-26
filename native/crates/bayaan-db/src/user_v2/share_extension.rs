//! Hand-off of shared media files from the iOS ShareExtension.

use crate::sqlite::{lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult};
use rusqlite::OptionalExtension;
use serde::{Deserialize, Serialize};

/// Authoritative iOS ShareExtension App Group (`ios/ShareExtension/ShareViewController.swift`).
pub const SHARE_EXTENSION_APP_GROUP: &str = "group.com.bayaan.app";

/// Shared `UserDefaults` key written by iOS ShareExtension (`ShareViewController.swift`).
pub const SHARE_EXTENSION_DEFAULTS_KEY: &str = "bayaanShareKey";

/// Host app URL scheme opened by iOS ShareExtension (`ShareViewController.swift`).
pub const SHARE_EXTENSION_URL_SCHEME: &str = "bayaan";

/// Maximum files accepted in one ShareExtension handoff (`ShareExtension-Info.plist`).
pub const SHARE_EXTENSION_MAX_FILES: usize = 10;

/// Single media item serialized by iOS ShareExtension (`ShareViewController.swift::SharedMediaFile`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ShareExtensionMediaFile {
    pub path: String,
    #[serde(default)]
    pub mime_type: Option<String>,
    #[serde(default)]
    pub file_name: Option<String>,
    #[serde(default)]
    pub file_size: Option<u64>,
    #[serde(default)]
    pub duration_ms: Option<u64>,
}

/// Parsed iOS ShareExtension handoff envelope (`group.com.bayaan.app` / `bayaanShareKey`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ShareExtensionHandoff {
    pub app_group_id: String,
    pub defaults_key: String,
    pub nonce: Option<String>,
    pub redirect_type: Option<String>,
    pub audio_files: Vec<ShareExtensionMediaFile>,
    pub skipped_non_audio_count: usize,
}

/// Persisted ShareExtension handoff record stored in `UserDb`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ShareExtensionHandoffRecord {
    pub id: String,
    pub handoff: ShareExtensionHandoff,
    pub received_at_ms: i64,
    pub processed_at_ms: Option<i64>,
}

/// Post-import UX action matching `app/_layout.tsx:400-476`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ShareExtensionPostImportAction {
    /// Single imported audio file -> open `organize-recitation` sheet for `upload_id`.
    OpenOrganizeSheet { upload_id: String },
    /// Multiple imported audio files -> navigate to `/collection/uploads`.
    NavigateToUploadsList { imported_count: usize },
    /// Zero audio files imported.
    None,
}

/// Parses an iOS ShareExtension handoff URL of the form
/// `bayaan://dataUrl=bayaanShareKey?nonce=<UUID>#<type>` into `(defaults_key, nonce, redirect_type)`.
pub fn parse_share_extension_handoff_url(
    url: &str,
) -> Option<(String, Option<String>, Option<String>)> {
    let trimmed = url.trim();
    let prefix = format!("{SHARE_EXTENSION_URL_SCHEME}://");
    let rest = trimmed.strip_prefix(&prefix)?;
    let (before_hash, redirect_type) = match rest.split_once('#') {
        Some((left, frag)) => (
            left,
            if frag.trim().is_empty() {
                None
            } else {
                Some(frag.trim().to_owned())
            },
        ),
        None => (rest, None),
    };
    let (host_part, query_part) = match before_hash.split_once('?') {
        Some((h, q)) => (h, Some(q)),
        None => (before_hash, None),
    };
    let defaults_key = host_part.strip_prefix("dataUrl=")?.trim();
    if defaults_key.is_empty() {
        return None;
    }
    let nonce = query_part.and_then(|q| {
        q.split('&')
            .filter_map(|pair| pair.split_once('='))
            .find_map(|(k, v)| {
                if k == "nonce" && !v.trim().is_empty() {
                    Some(v.trim().to_owned())
                } else {
                    None
                }
            })
    });
    Some((defaults_key.to_owned(), nonce, redirect_type))
}

/// Parses the JSON array `[SharedMediaFile]` written by `ShareViewController.swift`,
/// filtering strictly to `mimeType.startsWith("audio/")` and capping at [`SHARE_EXTENSION_MAX_FILES`].
pub fn parse_share_extension_payload(
    json: &str,
    handoff_url: Option<&str>,
) -> BayaanResult<ShareExtensionHandoff> {
    let all_files: Vec<ShareExtensionMediaFile> =
        serde_json::from_str(json).map_err(|e| BayaanError::SerializationError {
            message: format!("invalid ShareExtension media payload JSON: {e}"),
        })?;
    let (defaults_key, nonce, redirect_type) = handoff_url
        .and_then(parse_share_extension_handoff_url)
        .unwrap_or_else(|| (SHARE_EXTENSION_DEFAULTS_KEY.to_owned(), None, None));

    let mut audio_files = Vec::new();
    let mut skipped_non_audio_count = 0usize;
    for file in all_files {
        let is_audio = file
            .mime_type
            .as_deref()
            .is_some_and(|m| m.trim().to_ascii_lowercase().starts_with("audio/"));
        if is_audio && !file.path.trim().is_empty() {
            if audio_files.len() < SHARE_EXTENSION_MAX_FILES {
                audio_files.push(file);
            }
        } else {
            skipped_non_audio_count += 1;
        }
    }

    Ok(ShareExtensionHandoff {
        app_group_id: SHARE_EXTENSION_APP_GROUP.to_owned(),
        defaults_key,
        nonce,
        redirect_type,
        audio_files,
        skipped_non_audio_count,
    })
}

/// Computes the exact post-import navigation action (`app/_layout.tsx:400-476`).
pub fn share_extension_post_import_action(
    imported_upload_ids: &[String],
) -> ShareExtensionPostImportAction {
    match imported_upload_ids {
        [] => ShareExtensionPostImportAction::None,
        [single] => ShareExtensionPostImportAction::OpenOrganizeSheet {
            upload_id: single.clone(),
        },
        many => ShareExtensionPostImportAction::NavigateToUploadsList {
            imported_count: many.len(),
        },
    }
}

impl UserDb {
    /// Persists an incoming iOS ShareExtension handoff envelope, deduplicating by `nonce` so
    /// repeated launch / re-render events never double-import (`app/_layout.tsx::shareImportRunningRef`).
    ///
    /// Returns `true` if newly recorded, `false` if this `nonce` was already recorded.
    pub fn record_share_extension_handoff(
        &self,
        id: &str,
        handoff: &ShareExtensionHandoff,
        received_at_ms: i64,
    ) -> BayaanResult<bool> {
        if id.trim().is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "share extension handoff id must be non-empty".to_owned(),
            });
        }
        let files_json = serde_json::to_string(&handoff.audio_files).map_err(|e| {
            BayaanError::SerializationError {
                message: format!("failed to serialize share extension files: {e}"),
            }
        })?;
        let conn = lock_mutex(&self.conn, "user")?;
        if let Some(nonce) = handoff.nonce.as_deref().filter(|s| !s.trim().is_empty()) {
            let exists: Option<i64> = conn
                .query_row(
                    "SELECT 1 FROM share_extension_handoffs WHERE nonce = ?1 LIMIT 1",
                    [nonce],
                    |row| row.get(0),
                )
                .optional()
                .map_err(map_sqlite_err)?;
            if exists.is_some() {
                return Ok(false);
            }
        }
        let changed = conn
            .execute(
                "INSERT OR IGNORE INTO share_extension_handoffs (
                    id, nonce, app_group_id, defaults_key, redirect_type,
                    files_json, skipped_non_audio_count, received_at_ms, processed_at_ms
                 ) VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, NULL)",
                (
                    id,
                    handoff.nonce.as_deref(),
                    &handoff.app_group_id,
                    &handoff.defaults_key,
                    handoff.redirect_type.as_deref(),
                    &files_json,
                    i64::try_from(handoff.skipped_non_audio_count).unwrap_or(i64::MAX),
                    received_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;
        Ok(changed > 0)
    }

    /// Lists unprocessed ShareExtension handoff records in FIFO arrival order.
    pub fn list_pending_share_extension_handoffs(
        &self,
    ) -> BayaanResult<Vec<ShareExtensionHandoffRecord>> {
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT id, nonce, app_group_id, defaults_key, redirect_type,
                            files_json, skipped_non_audio_count, received_at_ms, processed_at_ms
                       FROM share_extension_handoffs
                      WHERE processed_at_ms IS NULL
                      ORDER BY received_at_ms ASC, id ASC",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map([], |row| {
                    Ok((
                        row.get::<_, String>(0)?,
                        row.get::<_, Option<String>>(1)?,
                        row.get::<_, String>(2)?,
                        row.get::<_, String>(3)?,
                        row.get::<_, Option<String>>(4)?,
                        row.get::<_, String>(5)?,
                        row.get::<_, i64>(6)?,
                        row.get::<_, i64>(7)?,
                        row.get::<_, Option<i64>>(8)?,
                    ))
                })
                .map_err(map_sqlite_err)?;

            let mut out = Vec::new();
            for row in rows {
                let (
                    id,
                    nonce,
                    app_group_id,
                    defaults_key,
                    redirect_type,
                    files_json,
                    skipped_i,
                    received_at_ms,
                    processed_at_ms,
                ) = row.map_err(map_sqlite_err)?;
                let audio_files: Vec<ShareExtensionMediaFile> =
                    serde_json::from_str(&files_json).unwrap_or_default();
                out.push(ShareExtensionHandoffRecord {
                    id,
                    handoff: ShareExtensionHandoff {
                        app_group_id,
                        defaults_key,
                        nonce,
                        redirect_type,
                        audio_files,
                        skipped_non_audio_count: usize::try_from(skipped_i.max(0)).unwrap_or(0),
                    },
                    received_at_ms,
                    processed_at_ms,
                });
            }
            Ok(out)
        })
    }

    /// Marks a persisted ShareExtension handoff as processed.
    pub fn mark_share_extension_handoff_processed(
        &self,
        id: &str,
        processed_at_ms: i64,
    ) -> BayaanResult<bool> {
        let conn = lock_mutex(&self.conn, "user")?;
        let updated = conn
            .execute(
                "UPDATE share_extension_handoffs SET processed_at_ms = ?1 WHERE id = ?2",
                (processed_at_ms, id),
            )
            .map_err(map_sqlite_err)?;
        Ok(updated > 0)
    }
}
