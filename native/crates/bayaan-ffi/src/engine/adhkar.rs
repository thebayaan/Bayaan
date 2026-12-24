//! Adhkar categories, search, counters and daily progress.

use bayaan_content::AdhkarEngine;
use bayaan_models::{AdhkarDailyEntry, AdhkarDailySummary, AdhkarTimeWindow, BayaanError};

use crate::content_types::{
    FfiAdhkarAudioRef, FfiAdhkarSearchResults, FfiAdhkarSuperCategory, FfiSuperCategoryAdhkar,
    FfiSuperCategoryDailyProgress, FfiTasbihProgress, FfiTasbihStats,
};
use crate::types::{FfiLocalTimeContext, FfiUserDataDomain};

use super::{BayaanEngine, DEFAULT_ADHKAR_SEARCH_LIMIT, current_unix_ms, read_lock, write_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Loads or replaces the Adhkar catalog directly from an `adhkar.json` string.
    pub fn load_adhkar_json(&self, json: String) -> Result<u32, BayaanError> {
        let engine = AdhkarEngine::from_json_str(&json)?;
        let count = engine.all_adhkar().len().min(u32::MAX as usize) as u32;
        *write_lock(&self.adhkar, "adhkar")? = Some(engine);
        Ok(count)
    }

    /// Returns all 29 curated Adhkar super-categories in canonical order.
    pub fn list_adhkar_super_categories(&self) -> Result<Vec<FfiAdhkarSuperCategory>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine
            .super_categories()
            .iter()
            .cloned()
            .map(Into::into)
            .collect())
    }

    /// Resolves all subcategory groups and dhikr items inside `super_id` (with audio overrides).
    pub fn get_adhkar_for_super_category(
        &self,
        super_id: String,
    ) -> Result<FfiSuperCategoryAdhkar, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        engine
            .adhkar_for_super_category(&super_id)
            .map(Into::into)
            .ok_or_else(|| BayaanError::NotFound {
                entity: "adhkar_super_category".to_owned(),
                key: super_id,
            })
    }

    /// Searches across super-categories, categories, and dhikr items (Arabic diacritics-aware).
    pub fn search_adhkar(&self, query: String) -> Result<FfiAdhkarSearchResults, BayaanError> {
        self.search_adhkar_limited(query, DEFAULT_ADHKAR_SEARCH_LIMIT)
    }

    /// Searches Adhkar with an explicit result limit per section.
    pub fn search_adhkar_limited(
        &self,
        query: String,
        limit: u32,
    ) -> Result<FfiAdhkarSearchResults, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine.search(&query, limit as usize).into())
    }

    /// Resolves the audio filename and remote fallback URL for `dhikr_id`, applying
    /// per-super-category overrides (such as evening audio filenames).
    pub fn resolve_adhkar_audio(
        &self,
        super_id: Option<String>,
        dhikr_id: String,
    ) -> Result<Option<FfiAdhkarAudioRef>, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        Ok(engine
            .resolve_audio(&dhikr_id, super_id.as_deref())
            .map(Into::into))
    }

    /// Increments daily Tasbih progress for `dhikr_id` (scoped to `super_category_id` when set).
    pub fn increment_tasbih(
        &self,
        dhikr_id: String,
        super_category_id: Option<String>,
        date_ymd: String,
        now_ms: i64,
    ) -> Result<FfiTasbihProgress, BayaanError> {
        self.ensure_adhkar()?;
        let progress = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "adhkar.json".to_owned(),
            })?;
            engine
                .increment_tasbih(
                    &self.user_db,
                    &dhikr_id,
                    super_category_id.as_deref(),
                    &date_ymd,
                    now_ms,
                )?
                .into()
        };
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(progress)
    }

    /// Resets daily Tasbih progress for `dhikr_id` on `date_ymd`.
    pub fn reset_tasbih(
        &self,
        dhikr_id: String,
        super_category_id: Option<String>,
        date_ymd: String,
        now_ms: i64,
    ) -> Result<(), BayaanError> {
        self.ensure_adhkar()?;
        {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "adhkar.json".to_owned(),
            })?;
            engine.reset_tasbih(
                &self.user_db,
                &dhikr_id,
                super_category_id.as_deref(),
                &date_ymd,
                now_ms,
            )?;
        }
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(())
    }

    /// Computes daily Tasbih completion progress across every dhikr inside `super_id`.
    pub fn get_tasbih_daily_progress(
        &self,
        super_id: String,
        date_ymd: String,
    ) -> Result<FfiSuperCategoryDailyProgress, BayaanError> {
        self.ensure_adhkar()?;
        let guard = read_lock(&self.adhkar, "adhkar")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "adhkar.json".to_owned(),
        })?;
        engine
            .daily_progress_for_super_category(&self.user_db, &super_id, &date_ymd)
            .map(Into::into)
    }

    /// Returns global daily & lifetime Tasbih streak statistics.
    pub fn get_tasbih_stats(&self, today_ymd: String) -> Result<FfiTasbihStats, BayaanError> {
        self.user_db.tasbih_stats(&today_ymd).map(Into::into)
    }

    /// Increments Adhkar daily progress directly inside `UserDb` using deterministic
    /// [`FfiLocalTimeContext`] (replaces Swift `AdhkarDailyProgressStore`).
    pub fn increment_adhkar_progress(
        &self,
        dhikr_key: String,
        time: FfiLocalTimeContext,
        target_count: u32,
        wrap_at_target: bool,
    ) -> Result<AdhkarDailyEntry, BayaanError> {
        let model = time.to_model()?;
        let entry = self.user_db.increment_adhkar_progress(
            &dhikr_key,
            &model,
            target_count,
            wrap_at_target,
            time.now_unix_ms,
        )?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(entry)
    }

    /// Resets a single Adhkar/Tasbih item's daily count for `dhikr_key` on `time.date_ymd()` to 0
    /// without altering its persisted `target_count` (or incrementing when absent).
    pub fn reset_adhkar_progress(
        &self,
        dhikr_key: String,
        time: FfiLocalTimeContext,
    ) -> Result<(), BayaanError> {
        let model = time.to_model()?;
        let date_ymd = model.date_ymd();
        self.user_db
            .reset_tasbih(&dhikr_key, &date_ymd, time.now_unix_ms)?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(())
    }

    /// Resets every Adhkar counter recorded for `date_ymd` to zero.
    pub fn reset_all_adhkar_for_date(&self, date_ymd: String) -> Result<u32, BayaanError> {
        let count = self
            .user_db
            .reset_all_adhkar_for_date(&date_ymd, current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        Ok(count.min(u32::MAX as usize) as u32)
    }

    /// Returns the complete daily Adhkar progress & streak summary for `time`.
    pub fn get_adhkar_daily_summary(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<AdhkarDailySummary, BayaanError> {
        let model = time.to_model()?;
        self.user_db.get_adhkar_daily_summary(&model)
    }

    /// Returns the deterministic active Adhkar clock window (`Morning` vs `Evening`) for `time`.
    pub fn get_adhkar_time_window(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<AdhkarTimeWindow, BayaanError> {
        let model = time.to_model()?;
        Ok(AdhkarEngine::active_time_window(&model))
    }

    /// Returns the situational highlighted Adhkar super-category ID for `time`
    /// (`"morning-adhkar"`, `"evening-adhkar"`, `"before-sleep"`, or `None` during midday).
    pub fn get_situational_adhkar_super_category(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<Option<String>, BayaanError> {
        let model = time.to_model()?;
        Ok(AdhkarEngine::situational_super_category_id(&model).map(str::to_owned))
    }
}
