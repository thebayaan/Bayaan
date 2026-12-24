//! Surah lists, juz headers and the surah of the day.

use std::sync::OnceLock;

use bayaan_content::{
    last_read_surah_for_page as content_last_read_surah_for_page, surah_of_the_day_for_time,
};
use bayaan_db::SurahSearchIndex;
use bayaan_models::BayaanError;
use bayaan_quran::{
    all_30_juz_sections, build_surah_list_items, juz_display_name, sort_surah_ids,
    sorted_surah_ids, surah_juz_sections,
};

use crate::engine::BayaanEngine;
use crate::types::{FfiBuiltSurahList, FfiJuzHeaderSection, FfiLocalTimeContext, FfiSurahSortMode};

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M5: Surahs, 30 Juz Sections, Universal Search, Reciters & System Playlists
    // ════════════════════════════════════════════════════════════════════════

    /// Returns all 30 Juz sections (`1..=30`) with exact Madani start pages & EN/AR labels.
    pub fn all_juz_sections(&self) -> Vec<FfiJuzHeaderSection> {
        all_30_juz_sections().into_iter().map(Into::into).collect()
    }

    /// Returns contiguous Juz header sections for `mode` (28 for `Asc`/`Desc`, empty for `Revelation`).
    pub fn surah_juz_sections(&self, mode: FfiSurahSortMode) -> Vec<FfiJuzHeaderSection> {
        surah_juz_sections(mode.into())
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Builds flattened Surah list/grid rows and sticky Juz header indices (`buildSurahListItems`),
    /// always sorting `surah_ids_override` (when provided) according to `mode` (`Asc`/`Desc`/`Revelation`).
    pub fn build_surah_list_items(
        &self,
        mode: FfiSurahSortMode,
        surah_ids_override: Option<Vec<u16>>,
        is_list_view: bool,
        num_columns: u32,
        juz_headers: bool,
    ) -> FfiBuiltSurahList {
        let qmode: bayaan_quran::SurahSortMode = mode.into();
        let ids = match surah_ids_override {
            Some(override_ids) => sort_surah_ids(&override_ids, qmode),
            None => sorted_surah_ids(qmode),
        };
        let show_juz = juz_headers && qmode.shows_juz_headers();
        build_surah_list_items(&ids, is_list_view, (num_columns as usize).max(1), show_juz).into()
    }

    /// Builds flattened Surah list/grid rows preserving the exact caller-supplied relevance order
    /// of `surah_ids` (for active search results in `ReciterProfile` / `BrowseAllSurahs`).
    pub fn build_surah_list_items_preserving_order(
        &self,
        surah_ids: Vec<u16>,
        is_list_view: bool,
        num_columns: u32,
        juz_headers: bool,
    ) -> FfiBuiltSurahList {
        build_surah_list_items(
            &surah_ids,
            is_list_view,
            (num_columns as usize).max(1),
            juz_headers,
        )
        .into()
    }

    /// Sorts an arbitrary subset of surah IDs (`1..=114`) according to `mode` (`Asc`/`Desc`/`Revelation`).
    pub fn sort_surah_ids(&self, surah_ids: Vec<u16>, mode: FfiSurahSortMode) -> Vec<u16> {
        sort_surah_ids(&surah_ids, mode.into())
    }

    /// Returns the exact Surah of the Day (`1..=114`) matching `utils/quranPages.ts:17-23`.
    pub fn surah_of_the_day(&self, time: FfiLocalTimeContext) -> Result<u16, BayaanError> {
        let model = time.to_model()?;
        Ok(surah_of_the_day_for_time(&model))
    }

    /// Resolves the last-read surah for a Mushaf page (`utils/quranPages.ts:46-60`), fixing
    /// mid-page surah starts (e.g., page 440 -> Ya-Sin 36 rather than Fatir 35).
    #[uniffi::method(default(saved_surah_id = None))]
    pub fn last_read_surah_for_page(&self, page: u16, saved_surah_id: Option<u16>) -> u16 {
        content_last_read_surah_for_page(page, saved_surah_id)
    }

    /// Returns the canonical display name for `juz` (`1..=30`), using `"Juz 'Amma"` / `"جزء عمّ"` for 30.
    pub fn juz_display_name(&self, juz: u8, arabic: bool) -> String {
        juz_display_name(juz, arabic)
    }
}

pub(super) fn default_surah_search_index() -> &'static SurahSearchIndex {
    static INDEX: OnceLock<SurahSearchIndex> = OnceLock::new();
    INDEX.get_or_init(SurahSearchIndex::default_catalog)
}

pub(super) fn clamp_u32(v: usize) -> u32 {
    v.min(u32::MAX as usize) as u32
}
