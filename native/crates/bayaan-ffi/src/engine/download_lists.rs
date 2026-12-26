//! Download lists, play queues, deletion and storage use.

use std::path::Path;

use bayaan_content::widget_car_planner::car_download_key;
use bayaan_content::{
    build_downloads_play_all_queue, build_downloads_shuffle_queue,
    build_reciter_downloads_play_all_queue, build_reciter_downloads_queue_from_track,
    clear_cache_directory_safe, compute_cache_storage_bytes, compute_downloads_storage_bytes,
    compute_storage_bar_segments, downloads_for_reciter_sorted, execute_download_delete_plan,
    group_downloads_for_view, plan_delete_all_downloads, plan_delete_download_track,
    plan_delete_reciter_downloads,
};
use bayaan_db::{DownloadedSurah, UserDb};
use bayaan_models::{BayaanError, OrphanSweepPlan};

use crate::engine::BayaanEngine;
use crate::types::{
    FfiDownloadDeleteReport, FfiDownloadQueueItem, FfiDownloadedSurah, FfiDownloadsListRow,
    FfiStorageBarSegments, FfiStorageUsageBreakdownInput, FfiUserDataDomain,
};

#[uniffi::export]
impl BayaanEngine {
    /// Lists all downloaded surah records from `UserDb`.
    pub fn list_downloaded_surahs(&self) -> Result<Vec<FfiDownloadedSurah>, BayaanError> {
        Ok(self
            .user_db
            .list_downloaded_surahs()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Records or updates a downloaded surah entry in `UserDb`.
    pub fn upsert_downloaded_surah(&self, download: FfiDownloadedSurah) -> Result<(), BayaanError> {
        self.user_db.record_downloaded_surah(&download.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(())
    }

    /// Removes one downloaded surah record from `UserDb` (metadata only).
    pub fn remove_downloaded_surah(
        &self,
        reciter_id: String,
        rewayat_id: String,
        surah_number: u16,
    ) -> Result<bool, BayaanError> {
        let removed =
            self.user_db
                .remove_downloaded_surah(&reciter_id, &rewayat_id, surah_number)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        }
        Ok(removed)
    }

    /// Groups downloaded surahs for the root Downloads screen, reciters in the order of their first
    /// download: 1 download for a reciter -> `SingleTrack`; `>= 2` -> `ReciterGroup` sorted by surah.
    pub fn group_downloads_for_view(&self) -> Result<Vec<FfiDownloadsListRow>, BayaanError> {
        let all = downloads_oldest_first(&self.user_db)?;
        Ok(group_downloads_for_view(&all)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Returns a reciter's downloaded surahs sorted ascending by surah number.
    pub fn downloads_for_reciter_sorted(
        &self,
        reciter_id: String,
    ) -> Result<Vec<FfiDownloadedSurah>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(downloads_for_reciter_sorted(&all, &reciter_id)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Builds a Play-All queue across all downloaded surahs resolved under `documents_dir`, in the
    /// order they were downloaded.
    pub fn build_downloads_play_all_queue(
        &self,
        documents_dir: String,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = downloads_oldest_first(&self.user_db)?;
        Ok(
            build_downloads_play_all_queue(&all, Path::new(&documents_dir))
                .into_iter()
                .map(Into::into)
                .collect(),
        )
    }

    /// Builds a Play-All queue for one reciter's downloaded surahs sorted ascending by surah.
    pub fn build_reciter_downloads_play_all_queue(
        &self,
        reciter_id: String,
        documents_dir: String,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(
            build_reciter_downloads_play_all_queue(&all, &reciter_id, Path::new(&documents_dir))
                .into_iter()
                .map(Into::into)
                .collect(),
        )
    }

    /// Builds a rotated queue `[selected, ...after, ...before]` starting from a tapped download.
    pub fn build_reciter_downloads_queue_from_track(
        &self,
        reciter_id: String,
        surah_number: u16,
        rewayat_id: String,
        documents_dir: String,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(build_reciter_downloads_queue_from_track(
            &all,
            &reciter_id,
            surah_number,
            &rewayat_id,
            Path::new(&documents_dir),
        )
        .into_iter()
        .map(Into::into)
        .collect())
    }

    /// Builds a deterministic Fisher-Yates shuffled download queue (optionally scoped to `reciter_id`).
    pub fn build_downloads_shuffle_queue(
        &self,
        reciter_id: Option<String>,
        documents_dir: String,
        seed: u64,
    ) -> Result<Vec<FfiDownloadQueueItem>, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(build_downloads_shuffle_queue(
            &all,
            reciter_id.as_deref(),
            Path::new(&documents_dir),
            seed,
        )
        .into_iter()
        .map(Into::into)
        .collect())
    }

    /// Deletes one downloaded surah's files on disk and removes its DB row.
    pub fn delete_downloaded_surah_and_files(
        &self,
        reciter_id: String,
        rewayat_id: String,
        surah_number: u16,
        documents_dir: String,
    ) -> Result<FfiDownloadDeleteReport, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        let plan = plan_delete_download_track(
            &all,
            &reciter_id,
            surah_number,
            &rewayat_id,
            Path::new(&documents_dir),
        );
        let report = execute_download_delete_plan(&plan);
        if report.errors.is_empty() {
            let _ = self
                .user_db
                .remove_downloaded_surah(&reciter_id, &rewayat_id, surah_number)?;
        } else {
            self.remove_rows_of_deleted_files(&all, &documents_dir, |d| {
                d.reciter_id == reciter_id
                    && d.rewayat_id == rewayat_id
                    && d.surah_number == surah_number
            })?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(report.into())
    }

    /// Deletes all downloaded surah files and DB rows for `reciter_id`.
    pub fn delete_reciter_downloads_and_files(
        &self,
        reciter_id: String,
        documents_dir: String,
    ) -> Result<FfiDownloadDeleteReport, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        let plan = plan_delete_reciter_downloads(&all, &reciter_id, Path::new(&documents_dir));
        let report = execute_download_delete_plan(&plan);
        if report.errors.is_empty() {
            let _ = self
                .user_db
                .remove_downloaded_surahs_for_reciter(&reciter_id)?;
        } else {
            self.remove_rows_of_deleted_files(&all, &documents_dir, |d| {
                d.reciter_id == reciter_id
            })?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(report.into())
    }

    /// Deletes ALL downloaded surah files on disk and clears the `downloaded_surahs` table.
    pub fn delete_all_downloads_and_files(
        &self,
        documents_dir: String,
    ) -> Result<FfiDownloadDeleteReport, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        let plan = plan_delete_all_downloads(&all, Path::new(&documents_dir));
        let report = execute_download_delete_plan(&plan);
        if report.errors.is_empty() {
            let _ = self.user_db.clear_all_downloaded_surahs()?;
        } else {
            self.remove_rows_of_deleted_files(&all, &documents_dir, |_| true)?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Downloads]);
        Ok(report.into())
    }

    /// Computes total downloaded surah audio bytes (statting disk when `file_size_bytes == 0`).
    pub fn compute_downloads_storage_bytes(
        &self,
        documents_dir: String,
    ) -> Result<u64, BayaanError> {
        let all = self.user_db.list_downloaded_surahs()?;
        Ok(compute_downloads_storage_bytes(
            &all,
            Path::new(&documents_dir),
        ))
    }

    /// Computes cache storage bytes while excluding the 4 `PROTECTED_CACHE_ENTRIES`.
    pub fn compute_cache_storage_bytes(&self, caches_dir: String) -> u64 {
        compute_cache_storage_bytes(Path::new(&caches_dir))
    }

    /// Clears non-protected entries inside `caches_dir` and returns reclaimed bytes.
    pub fn clear_cache_directory_safe(&self, caches_dir: String) -> Result<u64, BayaanError> {
        clear_cache_directory_safe(Path::new(&caches_dir))
    }

    /// Computes the 5-segment stacked storage bar percentages with the exact 2% min-sliver rule.
    pub fn compute_storage_bar_segments(
        &self,
        breakdown: FfiStorageUsageBreakdownInput,
    ) -> FfiStorageBarSegments {
        compute_storage_bar_segments(&breakdown.into()).into()
    }

    // ════════════════════════════════════════════════════════════════════════
    // M8: Storage Manager & Android `IR-AND-002` Helpers
    // ════════════════════════════════════════════════════════════════════════

    /// Plans a safe orphan sweep across `docs_dir`, optional `caches_dir`, and optional explicit
    /// `bundled_assets_dir` (`IR-AND-002`), never touching `<docs_dir>/bayaan_data/`,
    /// `bundled_assets_dir`, or any of the 6 `PROTECTED_CACHE_ENTRIES`.
    pub fn download_plan_orphan_sweep_with_bundled_assets(
        &self,
        docs_dir: String,
        caches_dir: Option<String>,
        bundled_assets_dir: Option<String>,
    ) -> Result<OrphanSweepPlan, BayaanError> {
        self.downloads.plan_orphan_sweep_with_bundled_assets(
            Path::new(&docs_dir),
            caches_dir.as_deref().map(Path::new),
            bundled_assets_dir.as_deref().map(Path::new),
        )
    }

    /// Builds the canonical Car download lookup key (`"{reciter_id}:{rewayat_id}:{surah_id}"`).
    pub fn car_download_key(
        &self,
        reciter_id: String,
        rewayat_id: String,
        surah_id: u16,
    ) -> String {
        car_download_key(&reciter_id, &rewayat_id, surah_id)
    }
}

/// Downloads in the order they finished, as `downloadStore.ts` appends them.
fn downloads_oldest_first(user_db: &UserDb) -> Result<Vec<DownloadedSurah>, BayaanError> {
    let mut downloads = user_db.list_downloaded_surahs()?;
    downloads.sort_by_key(|d| (d.downloaded_at_ms, d.surah_number));
    Ok(downloads)
}
