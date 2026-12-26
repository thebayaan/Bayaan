//! Download lists, queues, deletion plans and storage use.

use bayaan_content::{
    DownloadDeletePlan, DownloadDeleteReport, DownloadQueueItem, DownloadsListRow,
    ReciterDownloadsGroup, StorageBarSegments, StorageUsageBreakdown,
};
use bayaan_db::DownloadedSurah;

use super::clamp_u32;

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadedSurah {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_number: u16,
    pub local_path: String,
    pub file_size_bytes: u64,
    pub downloaded_at_ms: i64,
}

impl From<DownloadedSurah> for FfiDownloadedSurah {
    fn from(d: DownloadedSurah) -> Self {
        Self {
            reciter_id: d.reciter_id,
            rewayat_id: d.rewayat_id,
            surah_number: d.surah_number,
            local_path: d.local_path,
            file_size_bytes: d.file_size_bytes,
            downloaded_at_ms: d.downloaded_at_ms,
        }
    }
}

impl From<FfiDownloadedSurah> for DownloadedSurah {
    fn from(d: FfiDownloadedSurah) -> Self {
        Self {
            reciter_id: d.reciter_id,
            rewayat_id: d.rewayat_id,
            surah_number: d.surah_number,
            local_path: d.local_path,
            file_size_bytes: d.file_size_bytes,
            downloaded_at_ms: d.downloaded_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReciterDownloadsGroup {
    pub reciter_id: String,
    pub download_count: u32,
    pub total_size_bytes: u64,
    pub downloads: Vec<FfiDownloadedSurah>,
}

impl From<ReciterDownloadsGroup> for FfiReciterDownloadsGroup {
    fn from(g: ReciterDownloadsGroup) -> Self {
        Self {
            reciter_id: g.reciter_id,
            download_count: g.download_count,
            total_size_bytes: g.total_size_bytes,
            downloads: g.downloads.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDownloadsListRow {
    SingleTrack {
        reciter_id: String,
        download: FfiDownloadedSurah,
    },
    ReciterGroup {
        group: FfiReciterDownloadsGroup,
    },
}

impl From<DownloadsListRow> for FfiDownloadsListRow {
    fn from(r: DownloadsListRow) -> Self {
        match r {
            DownloadsListRow::SingleTrack {
                reciter_id,
                download,
            } => Self::SingleTrack {
                reciter_id,
                download: download.into(),
            },
            DownloadsListRow::ReciterGroup(group) => Self::ReciterGroup {
                group: group.into(),
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadQueueItem {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_number: u16,
    pub relative_path: String,
    pub resolved_local_path: String,
    pub file_size_bytes: u64,
}

impl From<DownloadQueueItem> for FfiDownloadQueueItem {
    fn from(i: DownloadQueueItem) -> Self {
        Self {
            reciter_id: i.reciter_id,
            rewayat_id: i.rewayat_id,
            surah_number: i.surah_number,
            relative_path: i.relative_path,
            resolved_local_path: i.resolved_local_path,
            file_size_bytes: i.file_size_bytes,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadDeletePlan {
    pub records_to_remove: Vec<FfiDownloadedSurah>,
    pub paths_to_delete: Vec<String>,
    pub reclaimed_bytes: u64,
}

impl From<DownloadDeletePlan> for FfiDownloadDeletePlan {
    fn from(p: DownloadDeletePlan) -> Self {
        Self {
            records_to_remove: p.records_to_remove.into_iter().map(Into::into).collect(),
            paths_to_delete: p.paths_to_delete,
            reclaimed_bytes: p.reclaimed_bytes,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiDownloadDeleteReport {
    pub deleted_files: u32,
    pub missing_files: u32,
    pub reclaimed_bytes: u64,
    pub errors: Vec<String>,
}

impl From<DownloadDeleteReport> for FfiDownloadDeleteReport {
    fn from(r: DownloadDeleteReport) -> Self {
        Self {
            deleted_files: clamp_u32(r.deleted_files),
            missing_files: clamp_u32(r.missing_files),
            reclaimed_bytes: r.reclaimed_bytes,
            errors: r.errors,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiStorageUsageBreakdownInput {
    pub downloads_bytes: u64,
    pub uploads_bytes: u64,
    pub cache_bytes: u64,
    pub device_total_bytes: u64,
    pub device_free_bytes: u64,
    pub other_apps_bytes: u64,
}

impl From<FfiStorageUsageBreakdownInput> for StorageUsageBreakdown {
    fn from(b: FfiStorageUsageBreakdownInput) -> Self {
        Self {
            downloads_bytes: b.downloads_bytes,
            uploads_bytes: b.uploads_bytes,
            cache_bytes: b.cache_bytes,
            device_total_bytes: b.device_total_bytes,
            device_free_bytes: b.device_free_bytes,
            other_apps_bytes: b.other_apps_bytes,
        }
    }
}

impl From<StorageUsageBreakdown> for FfiStorageUsageBreakdownInput {
    fn from(b: StorageUsageBreakdown) -> Self {
        Self {
            downloads_bytes: b.downloads_bytes,
            uploads_bytes: b.uploads_bytes,
            cache_bytes: b.cache_bytes,
            device_total_bytes: b.device_total_bytes,
            device_free_bytes: b.device_free_bytes,
            other_apps_bytes: b.other_apps_bytes,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, uniffi::Record)]
pub struct FfiStorageBarSegments {
    pub other_apps_pct: f64,
    pub downloads_pct: f64,
    pub uploads_pct: f64,
    pub cache_pct: f64,
    pub free_pct: f64,
}

impl From<StorageBarSegments> for FfiStorageBarSegments {
    fn from(s: StorageBarSegments) -> Self {
        Self {
            other_apps_pct: s.other_apps_pct,
            downloads_pct: s.downloads_pct,
            uploads_pct: s.uploads_pct,
            cache_pct: s.cache_pct,
            free_pct: s.free_pct,
        }
    }
}
