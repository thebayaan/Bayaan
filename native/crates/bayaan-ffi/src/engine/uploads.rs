//! Uploaded recitations: organise, delete, orphan checks and share sheet hand-off.

use std::path::Path;

use bayaan_db::{
    parse_share_extension_payload, share_extension_post_import_action,
    upload_requires_large_file_warning,
};
use bayaan_models::BayaanError;

use crate::engine::BayaanEngine;
use crate::types::{
    FfiShareExtensionHandoff, FfiShareExtensionHandoffRecord, FfiShareExtensionPostImportAction,
    FfiUploadDeletionCascadeReport, FfiUploadOrphanReport, FfiUserDataDomain,
    FfiUserUploadOrganizeUpdate,
};
use crate::user_v2_types::{FfiUserUpload, FfiUserUploadType};

#[uniffi::export]
impl BayaanEngine {
    /// Lists user uploads attributed to `custom_reciter_id`.
    pub fn list_user_uploads_by_custom_reciter(
        &self,
        custom_reciter_id: String,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_custom_reciter(&custom_reciter_id)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists user uploads filtered by `upload_type` (`Surah` or `Other`).
    pub fn list_user_uploads_by_type(
        &self,
        upload_type: FfiUserUploadType,
    ) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_user_uploads_by_type(upload_type.into())?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Lists all `'other'` user uploads (duas, lectures, tafsir, other).
    pub fn list_other_user_uploads(&self) -> Result<Vec<FfiUserUpload>, BayaanError> {
        Ok(self
            .user_db
            .list_other_user_uploads()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Applies a partial metadata organize update (`OrganizeRecitationSheet.tsx`).
    pub fn organize_user_upload(
        &self,
        upload_id: String,
        update: FfiUserUploadOrganizeUpdate,
        now_ms: i64,
    ) -> Result<Option<FfiUserUpload>, BayaanError> {
        let updated = self
            .user_db
            .organize_user_upload(&upload_id, &update.into(), now_ms)?;
        if updated.is_some() {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Uploads]);
        }
        Ok(updated.map(Into::into))
    }

    /// Deletes uploaded recitations and cascades removal across Loved, Playlists, and Listening History.
    pub fn delete_user_uploads_cascade(
        &self,
        upload_ids: Vec<String>,
    ) -> Result<FfiUploadDeletionCascadeReport, BayaanError> {
        let refs: Vec<&str> = upload_ids.iter().map(String::as_str).collect();
        let report = self.user_db.delete_user_uploads_cascade(&refs)?;
        if report.uploads_deleted > 0 {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::RecentlyPlayed,
            ]);
        }
        Ok(report.into())
    }

    /// Deletes ALL uploaded recitations with full cascade (`confirmRemoveAllUploads`).
    pub fn delete_all_user_uploads_cascade(
        &self,
    ) -> Result<FfiUploadDeletionCascadeReport, BayaanError> {
        let report = self.user_db.delete_all_user_uploads_cascade()?;
        if report.uploads_deleted > 0 {
            self.emit_user_data_changed(vec![
                FfiUserDataDomain::Uploads,
                FfiUserDataDomain::LovedTracks,
                FfiUserDataDomain::Playlists,
                FfiUserDataDomain::RecentlyPlayed,
            ]);
        }
        Ok(report.into())
    }

    /// Returns `true` when `>= 7 days` have elapsed since the last upload orphan check.
    pub fn should_run_upload_orphan_check(&self, now_ms: i64) -> Result<bool, BayaanError> {
        self.user_db.should_run_upload_orphan_check(now_ms)
    }

    /// Records `now_ms` as the timestamp of the latest upload orphan check.
    pub fn mark_upload_orphan_check_ran(&self, now_ms: i64) -> Result<(), BayaanError> {
        self.user_db.mark_upload_orphan_check_ran(now_ms)
    }

    /// Scans `Documents/user-recitations/` against `user_uploads` to report orphan & missing files.
    pub fn detect_orphan_upload_files(
        &self,
        documents_dir: String,
    ) -> Result<FfiUploadOrphanReport, BayaanError> {
        let uploads_dir = Path::new(&documents_dir).join(bayaan_db::UPLOADS_SUBDIR);
        Ok(self
            .user_db
            .detect_orphan_upload_files(&uploads_dir)?
            .into())
    }

    /// Computes total disk bytes occupied by tracked user uploads under `Documents/user-recitations/`.
    pub fn compute_uploads_storage_bytes(&self, documents_dir: String) -> Result<u64, BayaanError> {
        self.user_db
            .compute_uploads_storage_bytes(Path::new(&documents_dir))
    }

    /// Returns `true` when an imported audio file exceeds the 100 MiB warning threshold.
    pub fn upload_requires_large_file_warning(&self, file_size_bytes: u64) -> bool {
        upload_requires_large_file_warning(file_size_bytes)
    }

    /// Parses an iOS ShareExtension handoff URL (`bayaan://dataUrl=bayaanShareKey?nonce=...`)
    /// and App Group UserDefaults JSON payload, filtering strictly to `audio/*` files (max 10).
    pub fn parse_share_extension_handoff(
        &self,
        handoff_url: Option<String>,
        payload_json: String,
    ) -> Result<FfiShareExtensionHandoff, BayaanError> {
        let handoff = parse_share_extension_payload(&payload_json, handoff_url.as_deref())?;
        Ok(handoff.into())
    }

    /// Records a ShareExtension handoff in `UserDb` (deduplicated by `nonce`). Returns `true` if new.
    pub fn record_share_extension_handoff(
        &self,
        id: String,
        handoff: FfiShareExtensionHandoff,
        received_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        self.user_db
            .record_share_extension_handoff(&id, &handoff.into(), received_at_ms)
    }

    /// Lists unprocessed iOS ShareExtension handoffs awaiting host import.
    pub fn list_pending_share_extension_handoffs(
        &self,
    ) -> Result<Vec<FfiShareExtensionHandoffRecord>, BayaanError> {
        Ok(self
            .user_db
            .list_pending_share_extension_handoffs()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Marks a ShareExtension handoff record as processed.
    pub fn mark_share_extension_handoff_processed(
        &self,
        id: String,
        processed_at_ms: i64,
    ) -> Result<bool, BayaanError> {
        self.user_db
            .mark_share_extension_handoff_processed(&id, processed_at_ms)
    }

    /// Determines post-import UX routing (`OpenOrganizeSheet` for 1 file, `NavigateToUploadsList` for >1).
    pub fn share_extension_post_import_action(
        &self,
        imported_upload_ids: Vec<String>,
    ) -> FfiShareExtensionPostImportAction {
        share_extension_post_import_action(&imported_upload_ids).into()
    }
}
