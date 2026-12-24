//! Uploaded recitations and files received from the share sheet.

use bayaan_db::{
    FieldPatch, ShareExtensionHandoff, ShareExtensionHandoffRecord, ShareExtensionMediaFile,
    ShareExtensionPostImportAction, UploadDeletionCascadeReport, UploadOrphanReport,
    UserUploadOrganizeUpdate,
};

use crate::user_v2_types::{FfiUploadRecordingType, FfiUserUploadCategory, FfiUserUploadType};

use super::clamp_u32;

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiStringPatch {
    #[default]
    Keep,
    Set {
        value: String,
    },
    Clear,
}

impl From<FfiStringPatch> for FieldPatch<String> {
    fn from(p: FfiStringPatch) -> Self {
        match p {
            FfiStringPatch::Keep => Self::Keep,
            FfiStringPatch::Set { value } => Self::Set(value),
            FfiStringPatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiU16Patch {
    #[default]
    Keep,
    Set {
        value: u16,
    },
    Clear,
}

impl From<FfiU16Patch> for FieldPatch<u16> {
    fn from(p: FfiU16Patch) -> Self {
        match p {
            FfiU16Patch::Keep => Self::Keep,
            FfiU16Patch::Set { value } => Self::Set(value),
            FfiU16Patch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiU64Patch {
    #[default]
    Keep,
    Set {
        value: u64,
    },
    Clear,
}

impl From<FfiU64Patch> for FieldPatch<u64> {
    fn from(p: FfiU64Patch) -> Self {
        match p {
            FfiU64Patch::Keep => Self::Keep,
            FfiU64Patch::Set { value } => Self::Set(value),
            FfiU64Patch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUploadTypePatch {
    #[default]
    Keep,
    Set {
        value: FfiUserUploadType,
    },
    Clear,
}

impl From<FfiUploadTypePatch> for FieldPatch<bayaan_db::UserUploadType> {
    fn from(p: FfiUploadTypePatch) -> Self {
        match p {
            FfiUploadTypePatch::Keep => Self::Keep,
            FfiUploadTypePatch::Set { value } => Self::Set(value.into()),
            FfiUploadTypePatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUploadCategoryPatch {
    #[default]
    Keep,
    Set {
        value: FfiUserUploadCategory,
    },
    Clear,
}

impl From<FfiUploadCategoryPatch> for FieldPatch<bayaan_db::UserUploadCategory> {
    fn from(p: FfiUploadCategoryPatch) -> Self {
        match p {
            FfiUploadCategoryPatch::Keep => Self::Keep,
            FfiUploadCategoryPatch::Set { value } => Self::Set(value.into()),
            FfiUploadCategoryPatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Enum)]
pub enum FfiUploadRecordingTypePatch {
    #[default]
    Keep,
    Set {
        value: FfiUploadRecordingType,
    },
    Clear,
}

impl From<FfiUploadRecordingTypePatch> for FieldPatch<bayaan_db::UploadRecordingType> {
    fn from(p: FfiUploadRecordingTypePatch) -> Self {
        match p {
            FfiUploadRecordingTypePatch::Keep => Self::Keep,
            FfiUploadRecordingTypePatch::Set { value } => Self::Set(value.into()),
            FfiUploadRecordingTypePatch::Clear => Self::Clear,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiUserUploadOrganizeUpdate {
    pub upload_type: FfiUploadTypePatch,
    pub title: FfiStringPatch,
    pub category: FfiUploadCategoryPatch,
    pub reciter_id: FfiStringPatch,
    pub custom_reciter_id: FfiStringPatch,
    pub surah_number: FfiU16Patch,
    pub start_verse: FfiU16Patch,
    pub end_verse: FfiU16Patch,
    pub rewayah: FfiStringPatch,
    pub style: FfiStringPatch,
    pub recording_type: FfiUploadRecordingTypePatch,
    pub duration_ms: FfiU64Patch,
    pub is_personal: Option<bool>,
}

impl From<FfiUserUploadOrganizeUpdate> for UserUploadOrganizeUpdate {
    fn from(u: FfiUserUploadOrganizeUpdate) -> Self {
        Self {
            upload_type: u.upload_type.into(),
            title: u.title.into(),
            category: u.category.into(),
            reciter_id: u.reciter_id.into(),
            custom_reciter_id: u.custom_reciter_id.into(),
            surah_number: u.surah_number.into(),
            start_verse: u.start_verse.into(),
            end_verse: u.end_verse.into(),
            rewayah: u.rewayah.into(),
            style: u.style.into(),
            recording_type: u.recording_type.into(),
            duration_ms: u.duration_ms.into(),
            is_personal: u.is_personal,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiUploadDeletionCascadeReport {
    pub uploads_deleted: u32,
    pub loved_removed: u32,
    pub playlist_items_removed: u32,
    pub listening_history_removed: u32,
    pub file_paths_to_delete: Vec<String>,
}

impl From<UploadDeletionCascadeReport> for FfiUploadDeletionCascadeReport {
    fn from(r: UploadDeletionCascadeReport) -> Self {
        Self {
            uploads_deleted: clamp_u32(r.uploads_deleted),
            loved_removed: clamp_u32(r.loved_removed),
            playlist_items_removed: clamp_u32(r.playlist_items_removed),
            listening_history_removed: clamp_u32(r.listening_history_removed),
            file_paths_to_delete: r.file_paths_to_delete,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiUploadOrphanReport {
    pub orphan_paths: Vec<String>,
    pub orphan_bytes: u64,
    pub tracked_file_count: u32,
    pub missing_tracked_ids: Vec<String>,
    pub tracked_total_bytes: u64,
}

impl From<UploadOrphanReport> for FfiUploadOrphanReport {
    fn from(r: UploadOrphanReport) -> Self {
        Self {
            orphan_paths: r.orphan_paths,
            orphan_bytes: r.orphan_bytes,
            tracked_file_count: clamp_u32(r.tracked_file_count),
            missing_tracked_ids: r.missing_tracked_ids,
            tracked_total_bytes: r.tracked_total_bytes,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareExtensionMediaFile {
    pub path: String,
    pub mime_type: Option<String>,
    pub file_name: Option<String>,
    pub file_size: Option<u64>,
    pub duration_ms: Option<u64>,
}

impl From<ShareExtensionMediaFile> for FfiShareExtensionMediaFile {
    fn from(f: ShareExtensionMediaFile) -> Self {
        Self {
            path: f.path,
            mime_type: f.mime_type,
            file_name: f.file_name,
            file_size: f.file_size,
            duration_ms: f.duration_ms,
        }
    }
}

impl From<FfiShareExtensionMediaFile> for ShareExtensionMediaFile {
    fn from(f: FfiShareExtensionMediaFile) -> Self {
        Self {
            path: f.path,
            mime_type: f.mime_type,
            file_name: f.file_name,
            file_size: f.file_size,
            duration_ms: f.duration_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareExtensionHandoff {
    pub app_group_id: String,
    pub defaults_key: String,
    pub nonce: Option<String>,
    pub redirect_type: Option<String>,
    pub audio_files: Vec<FfiShareExtensionMediaFile>,
    pub skipped_non_audio_count: u32,
}

impl From<ShareExtensionHandoff> for FfiShareExtensionHandoff {
    fn from(h: ShareExtensionHandoff) -> Self {
        Self {
            app_group_id: h.app_group_id,
            defaults_key: h.defaults_key,
            nonce: h.nonce,
            redirect_type: h.redirect_type,
            audio_files: h.audio_files.into_iter().map(Into::into).collect(),
            skipped_non_audio_count: clamp_u32(h.skipped_non_audio_count),
        }
    }
}

impl From<FfiShareExtensionHandoff> for ShareExtensionHandoff {
    fn from(h: FfiShareExtensionHandoff) -> Self {
        Self {
            app_group_id: h.app_group_id,
            defaults_key: h.defaults_key,
            nonce: h.nonce,
            redirect_type: h.redirect_type,
            audio_files: h.audio_files.into_iter().map(Into::into).collect(),
            skipped_non_audio_count: h.skipped_non_audio_count as usize,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareExtensionHandoffRecord {
    pub id: String,
    pub handoff: FfiShareExtensionHandoff,
    pub received_at_ms: i64,
    pub processed_at_ms: Option<i64>,
}

impl From<ShareExtensionHandoffRecord> for FfiShareExtensionHandoffRecord {
    fn from(r: ShareExtensionHandoffRecord) -> Self {
        Self {
            id: r.id,
            handoff: r.handoff.into(),
            received_at_ms: r.received_at_ms,
            processed_at_ms: r.processed_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiShareExtensionPostImportAction {
    OpenOrganizeSheet { upload_id: String },
    NavigateToUploadsList { imported_count: u32 },
    None,
}

impl From<ShareExtensionPostImportAction> for FfiShareExtensionPostImportAction {
    fn from(a: ShareExtensionPostImportAction) -> Self {
        match a {
            ShareExtensionPostImportAction::OpenOrganizeSheet { upload_id } => {
                Self::OpenOrganizeSheet { upload_id }
            }
            ShareExtensionPostImportAction::NavigateToUploadsList { imported_count } => {
                Self::NavigateToUploadsList {
                    imported_count: clamp_u32(imported_count),
                }
            }
            ShareExtensionPostImportAction::None => Self::None,
        }
    }
}
