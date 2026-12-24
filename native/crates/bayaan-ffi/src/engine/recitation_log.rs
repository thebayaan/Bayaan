//! Recitation history and the Tilawa asset manifest.

use std::path::Path;

use bayaan_content::{
    TILAWA_SECOND_LOOK_SPEC, TILAWA_V0_MODEL_SPEC, TILAWA_V0_REFERENCE_SPEC, TILAWA_V1_MODEL_SPEC,
    TILAWA_V1_REFERENCE_SPEC, plan_tilawa_asset_download,
};
use bayaan_models::{
    BayaanError, RecitationAnalyticsSummary, RecitationAyahHistoryRow, RecitationShownFlag,
    RecitationTakeRecord, RecitationTakeSummary, RecitationWordResult,
};

use crate::types::{FfiTilawaAssetManifest, FfiUserDataDomain};

use super::{BayaanEngine, current_unix_ms};

#[uniffi::export]
impl BayaanEngine {
    /// Returns the canonical Tilawa `'v1'` + `secondLook` asset download manifest and bundled
    /// resource relative paths rooted at `docs_dir`.
    pub fn tilawa_asset_manifest(&self, docs_dir: String) -> FfiTilawaAssetManifest {
        let docs = Path::new(&docs_dir);
        FfiTilawaAssetManifest {
            v1_model: plan_tilawa_asset_download(docs, &TILAWA_V1_MODEL_SPEC),
            v1_reference: plan_tilawa_asset_download(docs, &TILAWA_V1_REFERENCE_SPEC),
            second_look_model: plan_tilawa_asset_download(docs, &TILAWA_SECOND_LOOK_SPEC),
            bundled_alternatives_relpath: "data/secondLook/alternatives.json".to_owned(),
            bundled_v1_constants_relpath: "data/v1/constants.json".to_owned(),
            bundled_follower_constants_relpath: "data/followerConstants.npl.json".to_owned(),
            legacy_v0_cleanup_relpaths: vec![
                TILAWA_V0_MODEL_SPEC.relative_path.to_owned(),
                TILAWA_V0_REFERENCE_SPEC.relative_path.to_owned(),
            ],
        }
    }

    /// Atomically persists a finished `RecitationLog` v4 take into `UserDb`.
    /// Returns `Ok(false)` if the take touched zero ayat (dropped per `RecitationLogDatabase.recordTake`).
    pub fn log_recitation_take_v4(&self, take: RecitationTakeRecord) -> Result<bool, BayaanError> {
        let saved = self.user_db.record_recitation_take(&take)?;
        if saved {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        }
        Ok(saved)
    }

    /// Lists recent recitation take summaries newest-first (with pagination via `offset`).
    pub fn list_recitation_takes(
        &self,
        limit: u32,
        offset: u32,
    ) -> Result<Vec<RecitationTakeSummary>, BayaanError> {
        let fetch = limit.saturating_add(offset).max(1);
        let all = self.user_db.list_recitation_takes(fetch)?;
        Ok(all
            .into_iter()
            .skip(offset as usize)
            .take(limit as usize)
            .collect())
    }

    /// Loads one complete `RecitationTakeRecord` by `take_id`.
    pub fn get_recitation_take(
        &self,
        take_id: String,
    ) -> Result<Option<RecitationTakeRecord>, BayaanError> {
        self.user_db.get_recitation_take(&take_id)
    }

    /// Returns every recitation take that started at or after `since_unix_ms`, oldest first.
    pub fn recitation_takes_since(
        &self,
        since_unix_ms: i64,
    ) -> Result<Vec<RecitationTakeRecord>, BayaanError> {
        self.user_db.recitation_takes_since(since_unix_ms)
    }

    /// Returns every take that touched `(surah, ayah)`, newest first.
    pub fn get_ayah_history(
        &self,
        surah: u16,
        ayah: u16,
        limit: u32,
    ) -> Result<Vec<RecitationAyahHistoryRow>, BayaanError> {
        self.user_db.get_ayah_recitation_history(surah, ayah, limit)
    }

    /// Returns every mistake marked across takes, newest first.
    pub fn list_recitation_mistakes(
        &self,
        include_corrected: bool,
        limit: Option<u32>,
    ) -> Result<Vec<RecitationWordResult>, BayaanError> {
        self.user_db
            .list_recitation_mistakes(include_corrected, limit)
    }

    /// Returns every judged word of `(surah, ayah)`, oldest first.
    pub fn get_word_results(
        &self,
        surah: u16,
        ayah: u16,
    ) -> Result<Vec<RecitationWordResult>, BayaanError> {
        self.user_db.get_recitation_word_results(surah, ayah)
    }

    /// Dismisses a marked word (or its coexisting `added` extra-word mark) using exact
    /// `PRIMARY KEY (take_id, surah, ayah, word, added)` and updates both `recitation_word_results`
    /// and `recitation_takes.payload` atomically.
    pub fn dismiss_recitation_word(
        &self,
        take_id: String,
        surah: u16,
        ayah: u16,
        word: u16,
        added: bool,
    ) -> Result<bool, BayaanError> {
        let dismissed = self
            .user_db
            .dismiss_recitation_word(&take_id, surah, ayah, word, added)?;
        if dismissed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        }
        Ok(dismissed)
    }

    /// Records a dismissed recitation flag ("I read it correctly").
    pub fn dismiss_recitation_flag(&self, flag: RecitationShownFlag) -> Result<(), BayaanError> {
        self.user_db
            .dismiss_recitation_flag(&flag, current_unix_ms())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        Ok(())
    }

    /// Lists all dismissed recitation flag keys.
    pub fn list_dismissed_recitation_flags(&self) -> Result<Vec<String>, BayaanError> {
        self.user_db.list_dismissed_recitation_flags()
    }

    /// Computes offline recitation analytics & session summary metrics over persisted takes
    /// (optionally filtered to takes started at or after `since_unix_ms`).
    pub fn get_recitation_analytics_summary(
        &self,
        since_unix_ms: Option<i64>,
    ) -> Result<RecitationAnalyticsSummary, BayaanError> {
        self.user_db.get_recitation_analytics_summary(since_unix_ms)
    }

    /// Deletes all recitation takes, per-ayah history, word results, and dismissed flags.
    pub fn clear_recitation_history(&self) -> Result<(), BayaanError> {
        self.user_db.clear_recitation_history()?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::RecitationLog]);
        Ok(())
    }
}
