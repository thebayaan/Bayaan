//! Home, car and widget snapshots for a given local time.

use bayaan_content::AdhkarEngine;
use bayaan_models::BayaanError;

use crate::engine::{
    adhkar_default_tasbeeh_targets, build_car_snapshot, build_home_feed,
    extract_home_adhkar_categories,
};
use crate::types::FfiWidgetSnapshotOptions;
use crate::types::{
    FfiCarSnapshot, FfiHomeFeed, FfiLocalTimeContext, FfiSituationalSurahPrompt, FfiUserDataDomain,
    FfiWidgetSnapshot,
};

use super::{BayaanEngine, lock_state, read_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Builds the complete 12-shelf Home feed deterministically for `time` (NO Khatmah shelf).
    pub fn get_home_feed(&self, time: FfiLocalTimeContext) -> Result<FfiHomeFeed, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let _ = self.ensure_adhkar();
        let shipped_reciters = self.bundled_reciters()?;
        // Acquire `adhkar` and `reciters` sequentially — never nest them.
        let adhkar_categories = {
            let adhkar_guard = read_lock(&self.adhkar, "adhkar")?;
            extract_home_adhkar_categories(&model, adhkar_guard.as_ref())
        };
        let reciters_guard = read_lock(&self.reciters, "reciters")?;
        build_home_feed(
            &time,
            &model,
            &self.user_db,
            reciters_guard.as_ref(),
            shipped_reciters,
            adhkar_categories,
        )
    }

    /// Builds the deterministic CarPlay & Android Auto snapshot (`IR-AND-003`: 4 root tabs,
    /// `surahArtworkBase`, reciters capped at 250, 30 Juz groupings, download & completion state,
    /// 6 search recents, and voice-search metadata/aliases).
    pub fn car_build_snapshot(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiCarSnapshot, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let default_reciter_id = self
            .get_app_settings()
            .ok()
            .and_then(|s| s.default_reciter_id);
        let language = self.current_language();
        let reciters_guard = read_lock(&self.reciters, "reciters")?;
        build_car_snapshot(
            &time,
            &model,
            &self.user_db,
            reciters_guard.as_ref(),
            default_reciter_id,
            language,
        )
    }

    /// Builds the deterministic Widget snapshot from `UserDb` + `UnifiedAudioState` + catalogs
    /// covering all 14 iOS widgets, 12 Android Glance widgets, 5 config activities, 2 ControlWidgets,
    /// and 2 Live Activities (`IR-AND-003`).
    pub fn build_widget_snapshot(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiWidgetSnapshot, BayaanError> {
        self.build_widget_snapshot_with_options(time, FfiWidgetSnapshotOptions::default())
    }

    /// Builds the deterministic Widget snapshot with caller-supplied cached artwork IDs,
    /// configured ControlWidget surah ID, and optional widget feature flags (`M9-M2`, `M9-m3`).
    pub fn build_widget_snapshot_with_options(
        &self,
        time: FfiLocalTimeContext,
        options: FfiWidgetSnapshotOptions,
    ) -> Result<FfiWidgetSnapshot, BayaanError> {
        let model = time.to_model()?;
        let sotd = bayaan_content::surah_of_the_day(&model);
        let situational_surah =
            bayaan_content::situational_surah_for_time(&model).map(|p| FfiSituationalSurahPrompt {
                surah: p.surah,
                reason_key: p.reason_key.to_owned(),
            });
        let adhkar_time_window = AdhkarEngine::active_time_window(&model);
        let situational_adhkar_super_id =
            AdhkarEngine::situational_super_category_id(&model).map(str::to_owned);
        let adhkar_daily_summary = self.user_db.get_adhkar_daily_summary(&model)?;
        let last_listened = self.user_db.last_listened()?.map(Into::into);
        let reading_progress = self
            .user_db
            .get_reading_progress("default")?
            .map(Into::into);
        let (active_channel, playback_state) = {
            let audio = lock_state(&self.audio, "audio")?;
            (audio.active_channel().into(), audio.playback_state())
        };

        let bundle = self.build_complete_widget_bundle_sequential(&time, &model, &options)?;
        let coverage =
            bayaan_content::widget_car_planner::validate_widget_snapshot_coverage(&bundle);
        let snapshot_json = serde_json::to_string(&bundle.snapshot).unwrap_or_default();
        let content_json = serde_json::to_string(&bundle.content).unwrap_or_default();
        let catalog_json = serde_json::to_string(&bundle.catalog).unwrap_or_default();

        Ok(FfiWidgetSnapshot {
            generated_at_ms: time.now_unix_ms,
            local_ymd: model.date_ymd(),
            surah_of_the_day: sotd,
            situational_surah,
            adhkar_time_window,
            situational_adhkar_super_id,
            adhkar_daily_summary,
            last_listened,
            reading_progress,
            active_channel,
            playback_state,
            bundle: Some(bundle.into()),
            snapshot_json,
            content_json,
            catalog_json,
            covered_ios_widgets: coverage
                .ios_widget_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            covered_android_glance_widgets: coverage
                .android_glance_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            configurable_widgets: coverage
                .android_configure_activities_covered
                .into_iter()
                .map(Into::into)
                .collect(),
        })
    }

    /// Drains queued App Group / SharedPreferences widget Tasbeeh tap deltas (`pending_json`)
    /// into `UserDb` deterministically using `time`, honoring `day` filtering and `reset: true`.
    /// Returns the total number of increment taps applied.
    pub fn drain_pending_widget_tasbeeh(
        &self,
        pending_json: String,
        time: FfiLocalTimeContext,
    ) -> Result<u32, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_adhkar();
        let default_targets = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            adhkar_default_tasbeeh_targets(guard.as_ref())
        };
        let report = bayaan_content::widget_car_planner::reconcile_pending_widget_tasbeeh_into_db(
            &self.user_db,
            &pending_json,
            &model,
            time.now_unix_ms,
            &default_targets,
        )?;
        if report.applied_increments > 0 || report.resets_applied > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        }
        Ok(report.applied_increments)
    }
}
