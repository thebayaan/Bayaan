//! Asset path snapshots, engine events and the asset load report.

use std::sync::atomic::Ordering;

use bayaan_models::{BayaanError, DownloadStatus};

use crate::assets::ResolvedAssetPaths;
use crate::types::{FfiAssetLoadReport, FfiEngineEvent, FfiUserDataDomain};

use super::{BayaanEngine, current_unix_ms, read_lock};

impl BayaanEngine {
    pub(super) fn snapshot_asset_paths(&self) -> Result<Option<ResolvedAssetPaths>, BayaanError> {
        Ok(read_lock(&self.asset_paths, "asset_paths")?.clone())
    }

    /// Rule 8: clone the `Arc<dyn BayaanEngineObserver>` and DROP `observer` lock BEFORE
    /// invoking `on_engine_event`. Callers MUST hold zero other engine locks when calling this.
    pub(super) fn emit_event(&self, event: FfiEngineEvent) {
        let maybe_obs = match self.observer.read() {
            Ok(guard) => guard.clone(),
            Err(_) => None,
        };
        if let Some(obs) = maybe_obs {
            obs.on_engine_event(event);
        }
    }

    pub(crate) fn next_monotonic_ms(&self) -> i64 {
        let wall = current_unix_ms();
        let mut prev = self.monotonic_clock_ms.load(Ordering::Acquire);
        loop {
            let next = wall.max(prev.saturating_add(1));
            match self.monotonic_clock_ms.compare_exchange_weak(
                prev,
                next,
                Ordering::AcqRel,
                Ordering::Acquire,
            ) {
                Ok(_) => return next,
                Err(actual) => prev = actual,
            }
        }
    }

    pub(crate) fn emit_user_data_changed(&self, domains: Vec<FfiUserDataDomain>) {
        if !domains.is_empty() {
            self.emit_event(FfiEngineEvent::UserDataChanged { domains });
        }
    }

    pub(super) fn emit_all_migration_user_data_changed(&self) {
        self.emit_user_data_changed(vec![
            FfiUserDataDomain::Settings,
            FfiUserDataDomain::Bookmarks,
            FfiUserDataDomain::Highlights,
            FfiUserDataDomain::Notes,
            FfiUserDataDomain::Playlists,
            FfiUserDataDomain::LovedTracks,
            FfiUserDataDomain::FavoriteReciters,
            FfiUserDataDomain::RecentlyPlayed,
            FfiUserDataDomain::Adhkar,
            FfiUserDataDomain::Downloads,
            FfiUserDataDomain::Uploads,
            FfiUserDataDomain::RecitationLog,
            FfiUserDataDomain::SearchHistory,
            FfiUserDataDomain::Analytics,
        ]);
    }

    pub(super) fn emit_download_status(&self, status: &DownloadStatus) {
        self.emit_event(FfiEngineEvent::DownloadProgress {
            task_id: status.task_id.clone(),
            kind: status.kind,
            bytes_done: status.bytes_done,
            bytes_total: status.bytes_total,
            state: status.state,
        });
    }

    pub(super) fn build_asset_report(&self) -> Result<FfiAssetLoadReport, BayaanError> {
        let mushaf_loaded = read_lock(&self.mushaf, "mushaf")?.is_some();
        let search_loaded = read_lock(&self.search, "search")?.is_some();
        let irab_loaded = read_lock(&self.irab, "irab")?.is_some();
        let word_study_loaded = read_lock(&self.word_study, "word_study")?.is_some();
        let wbw_loaded = read_lock(&self.wbw, "wbw")?.is_some();
        let timestamps_loaded = read_lock(&self.timestamps, "timestamps")?.is_some();
        let (adhkar_loaded, adhkar_count) = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            (
                guard.is_some(),
                guard
                    .as_ref()
                    .map_or(0, |a| a.all_adhkar().len().min(u32::MAX as usize) as u32),
            )
        };
        let (reciters_loaded, reciters_count) = {
            let guard = read_lock(&self.reciters, "reciters")?;
            (
                guard.is_some(),
                guard
                    .as_ref()
                    .map_or(0, |c| c.len().min(u32::MAX as usize) as u32),
            )
        };

        Ok(FfiAssetLoadReport {
            mushaf_loaded,
            fonts_loaded_count: self.fonts_loaded_count.load(Ordering::Acquire),
            qpc_tajweed_loaded: self.qpc_tajweed_loaded.load(Ordering::Acquire),
            locales_loaded: self.locales_from_disk.load(Ordering::Acquire),
            search_loaded,
            irab_loaded,
            word_study_loaded,
            wbw_loaded,
            timestamps_loaded,
            adhkar_loaded,
            adhkar_count,
            reciters_loaded,
            reciters_count,
            bundled_translations_imported: self
                .bundled_translations_imported
                .load(Ordering::Acquire),
            bundled_tafaseer_imported: self.bundled_tafaseer_imported.load(Ordering::Acquire),
        })
    }
}
