//! CarPlay and Android Auto voice search, tabs and artwork.

use bayaan_content::widget_car_planner::{
    CarVoiceSurface, build_car_surah_artwork_url, build_car_surah_artwork_url_for_style,
    car_next_playback_rate, car_voice_search, resolve_carplay_tab_bar,
    validate_car_snapshot_coverage,
};
use bayaan_models::BayaanError;

use crate::engine::{BayaanEngine, build_car_snapshot_document, read_lock};
use crate::types::{
    FfiCarCoverageReport, FfiCarPlayTabBarPlan, FfiCarVoiceMatch, FfiLocalTimeContext,
};

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M9: CarPlay & Android Auto Voice Search & Helpers (`IR-AND-003`)
    // ════════════════════════════════════════════════════════════════════════

    /// Runs CarPlay / Siri / Android Auto fuzzy voice search against the live Car snapshot.
    pub fn car_voice_search(
        &self,
        query: Option<String>,
        artist_hint: Option<String>,
        wants_playlist: bool,
        shuffle: bool,
        max_results: u32,
        time: FfiLocalTimeContext,
    ) -> Result<Vec<FfiCarVoiceMatch>, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let default_reciter_id = self
            .get_app_settings()
            .ok()
            .and_then(|s| s.default_reciter_id);
        let doc = {
            let reciters_guard = read_lock(&self.reciters, "reciters")?;
            build_car_snapshot_document(
                &time,
                &model,
                &self.user_db,
                reciters_guard.as_ref(),
                default_reciter_id,
                self.current_language(),
            )?
        };
        let surface = if cfg!(target_os = "android") {
            CarVoiceSurface::AndroidAuto
        } else {
            CarVoiceSurface::Siri
        };
        Ok(car_voice_search(
            &doc,
            surface,
            query.as_deref(),
            artist_hint.as_deref(),
            wants_playlist,
            shuffle,
            max_results as usize,
        )
        .into_iter()
        .map(Into::into)
        .collect())
    }

    /// Resolves the CarPlay root tab bar plan honoring `CPTabBarTemplate.maximumTabCount`.
    pub fn car_resolve_tab_bar(
        &self,
        siri_enabled: bool,
        max_tab_count: u32,
    ) -> FfiCarPlayTabBarPlan {
        resolve_carplay_tab_bar(siri_enabled, max_tab_count as usize).into()
    }

    /// Returns the next playback rate in the CarPlay cycle (`0.75 -> 1.0 -> 1.25 -> 1.5 -> 0.75`).
    pub fn car_next_playback_rate(&self, current: f64) -> f64 {
        car_next_playback_rate(current)
    }

    /// Builds the canonical Car Surah artwork CDN URL (`https://cdn.thebayaan.com/assets/car/surah/{id}.png`) (`M9-B2`).
    pub fn car_build_surah_artwork_url(
        &self,
        base_override: Option<String>,
        surah_id: u16,
    ) -> Option<String> {
        build_car_surah_artwork_url(base_override.as_deref(), surah_id)
    }

    /// Builds a style-aware CarPlay / Android Auto Surah artwork CDN URL:
    /// `{base}{surah_id}-light.png` when `is_light == true`, or `{base}{surah_id}.png` for
    /// dark/default style (`M9-B2`).
    pub fn car_build_surah_artwork_url_for_style(
        &self,
        base_override: Option<String>,
        surah_id: u16,
        is_light: bool,
    ) -> Option<String> {
        build_car_surah_artwork_url_for_style(base_override.as_deref(), surah_id, is_light)
    }

    /// Validates that the live Car snapshot covers all 4 root tabs, reciter cap <= 250,
    /// 30 Juz groupings, valid CDN `surahArtworkBase`, and voice-search aliases (`IR-AND-003`).
    pub fn car_validate_snapshot_coverage(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiCarCoverageReport, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let default_reciter_id = self
            .get_app_settings()
            .ok()
            .and_then(|s| s.default_reciter_id);
        let doc = {
            let reciters_guard = read_lock(&self.reciters, "reciters")?;
            build_car_snapshot_document(
                &time,
                &model,
                &self.user_db,
                reciters_guard.as_ref(),
                default_reciter_id,
                self.current_language(),
            )?
        };
        Ok(validate_car_snapshot_coverage(&doc).into())
    }
}
