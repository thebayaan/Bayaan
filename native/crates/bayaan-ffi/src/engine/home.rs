//! Home feed, hero cards and card options.

use bayaan_content::{
    HomeFeedOptions, build_home_feed as content_build_home_feed, compute_ipad_shelf_layout,
    format_remaining_time, mesh_palette_for_key, mesh_palette_for_surah, pick_hero_theme,
    pick_random_recitations, resolve_home_card_options,
};
use bayaan_models::BayaanError;

use crate::engine::{BayaanEngine, read_lock};
use crate::types::{
    FfiHeroColorTheme, FfiHomeCardOptionsInput, FfiHomeCardOptionsPlan, FfiHomeFeedOptions,
    FfiHomeRichFeed, FfiIpadShelfLayout, FfiLocalTimeContext, FfiRandomRecitationPick,
    FfiSurahMeshPalette,
};

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M6: Rich 12-Shelf Home Feed, Hero Cards, Situational Picks & Adhkar v9
    // ════════════════════════════════════════════════════════════════════════

    /// Builds the full deterministic M6 Home feed covering all 12 `branding.js` shelves
    /// (NO Khatmah shelf), Hero cards, situational picks/ordering, Continue Reading,
    /// Recent Activity, and Pinned items.
    pub fn build_rich_home_feed(
        &self,
        time: FfiLocalTimeContext,
        options: FfiHomeFeedOptions,
    ) -> Result<FfiHomeRichFeed, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_adhkar();
        let _ = self.ensure_reciters();
        let opts: HomeFeedOptions = options.into();
        // Acyclic read-lock order: `adhkar` -> `reciters`.
        let adhkar_guard = read_lock(&self.adhkar, "adhkar")?;
        let reciters_guard = read_lock(&self.reciters, "reciters")?;
        let feed = content_build_home_feed(
            &model,
            Some(&self.user_db),
            reciters_guard.as_ref(),
            adhkar_guard.as_ref(),
            &opts,
        )?;
        Ok(feed.into())
    }

    /// Generates `count` deterministic weighted random recitation picks (`RandomRecitationHero`).
    pub fn pick_random_recitations(
        &self,
        count: u32,
        seed: i64,
    ) -> Result<Vec<FfiRandomRecitationPick>, BayaanError> {
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        Ok(pick_random_recitations(catalog, count as usize, seed)
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Computes exact iPad horizontal shelf column/card/avatar metrics for `pane_width`.
    pub fn compute_ipad_shelf_layout(&self, pane_width: f64) -> FfiIpadShelfLayout {
        compute_ipad_shelf_layout(pane_width).into()
    }

    /// Resolves `HomeCardOptionsSheet` capability flags and ordered actions.
    pub fn resolve_home_card_options(
        &self,
        input: FfiHomeCardOptionsInput,
    ) -> FfiHomeCardOptionsPlan {
        resolve_home_card_options(&input.into()).into()
    }

    /// Deterministically picks one of the 6 shared Hero color themes from `session_seed`.
    pub fn pick_hero_theme(&self, session_seed: i64) -> FfiHeroColorTheme {
        pick_hero_theme(session_seed).into()
    }

    /// Returns the deterministic 4-blob Surah gradient mesh palette for `surah_id`.
    pub fn mesh_palette_for_surah(&self, surah_id: u16) -> FfiSurahMeshPalette {
        mesh_palette_for_surah(surah_id).into()
    }

    /// Returns the deterministic 4-blob gradient mesh palette for an arbitrary string `key`.
    pub fn mesh_palette_for_key(&self, key: String) -> FfiSurahMeshPalette {
        mesh_palette_for_key(&key).into()
    }

    /// Formats remaining listening time label for `RecentReciterCard`.
    pub fn format_remaining_time(
        &self,
        remaining_seconds: f64,
        effective_duration_seconds: f64,
    ) -> String {
        format_remaining_time(remaining_seconds, effective_duration_seconds)
    }
}
