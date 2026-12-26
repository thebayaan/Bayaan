//! Page decorations, Tajweed and rewayah diffs, Basmala text and verse-unit selection.

use super::reading::page_surahs;

use bayaan_models::{BayaanResult, MushafScript, NumberingSystem, RewayahId};
use bayaan_quran::is_tajweed_allowed_for_rewayah;

use crate::{
    MushafTapHit, PageDecorations, PageMetrics, PageRewayahDiffs, TajweedConfig, TajweedSpan,
    VerseUnitSelection, extract_page_decorations_with_basmala, hit_test_detailed,
    select_verse_units_in_range,
};

use super::*;

impl MushafEngine {
    /// Computes structured page-chrome & decoration descriptors (Surah banners, authentic
    /// rewayah Basmala, localized Ayah medallions, Juz/Hizb/Rub', Sajdah markers, book edge chrome).
    ///
    /// Uses non-blocking [`Self::get_page`] and cached [`Self::layout_page_arc`] with ZERO
    /// neighbor prefetching.
    #[allow(clippy::too_many_arguments)]
    pub fn page_decorations(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        numbering: NumberingSystem,
    ) -> BayaanResult<PageDecorations> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        let basmala = self.reader.rewayah_basmala(rewayah);
        Ok(extract_page_decorations_with_basmala(
            &page,
            Some(&geom),
            numbering,
            Some(&basmala),
        ))
    }

    /// Computes Tajweed color spans per Mushaf line (`(line_number, Vec<TajweedSpan>)`)
    /// strictly enforcing `origin/develop`'s **Hafs-only Tajweed gating** (`RewayahId::Hafs`).
    pub fn page_tajweed_spans(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        config: &TajweedConfig,
    ) -> BayaanResult<Vec<(u8, Vec<TajweedSpan>)>> {
        let page = self.get_page(script, rewayah, page_number)?;
        if !config.enabled || !is_tajweed_allowed_for_rewayah(rewayah) {
            return Ok(page
                .lines
                .iter()
                .map(|l| (l.line_number, Vec::new()))
                .collect());
        }
        Ok(page
            .lines
            .iter()
            .map(|l| {
                (
                    l.line_number,
                    self.tajweed.analyze_line_for_rewayah(l, rewayah, config),
                )
            })
            .collect())
    }

    /// Computes page-level whole-word cross-rewayah diff background spans (`#FF6B35` @ 30%)
    /// and foreground Silah (`#8A4FFF`) spans from `<prefix>-diff.json` (always empty for Hafs).
    pub fn page_rewayah_diffs(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<PageRewayahDiffs> {
        let page = self.get_page(script, rewayah, page_number)?;
        let overlay = self.reader.rewayah_diff(rewayah);
        Ok(overlay.compute_page_diffs(&page))
    }

    /// Returns the authentic Digital Khatt Basmala spelling for `(rewayah, surah)` from
    /// `<prefix>-basmala.json` (or Hafs canonical Basmala when `rewayah == Hafs`).
    pub fn rewayah_basmala_text(&self, rewayah: RewayahId, surah: Option<u16>) -> String {
        let overlay = self.reader.rewayah_basmala(rewayah);
        overlay.text_for_surah(surah).to_owned()
    }

    /// O(1)-cached detailed tap hit-test returning BOTH exact word + line character index
    /// AND rewayah verse-unit key (`None` with `is_unnumbered_fatiha_basmala = true` on `1:0`).
    #[allow(clippy::too_many_arguments)]
    pub fn hit_test_detailed(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        x: f32,
        y: f32,
    ) -> BayaanResult<Option<MushafTapHit>> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        Ok(hit_test_detailed(&page, &geom, units.as_deref(), x, y))
    }

    /// Computes forward-only rewayah verse-unit drag selection across `page_number` between
    /// `start_word_id` and `current_word_id` (`verseUnitDragSelect.ts` 1:1 parity).
    ///
    /// Explicitly returns an EMPTY selection with `is_unnumbered_fatiha_basmala = true` when
    /// `start_word_id` falls on unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi).
    pub fn select_verse_units_in_range(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        start_word_id: u32,
        current_word_id: Option<u32>,
    ) -> BayaanResult<VerseUnitSelection> {
        let page = self.get_page(script, rewayah, page_number)?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        Ok(select_verse_units_in_range(
            &page,
            units.as_deref(),
            start_word_id,
            current_word_id,
        ))
    }

    /// Combines O(1)-cached tap hit-testing at `(start_x, start_y)` and `(current_x, current_y)`
    /// with forward-only rewayah verse-unit drag selection (`verseUnitDragSelect.ts` 1:1).
    #[allow(clippy::too_many_arguments)]
    pub fn select_verse_units_by_points(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        start_x: f32,
        start_y: f32,
        current_x: f32,
        current_y: f32,
    ) -> BayaanResult<VerseUnitSelection> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        let Some(start_hit) = crate::justify::hit_test(&geom, start_x, start_y) else {
            return Ok(VerseUnitSelection {
                rewayah,
                page_number,
                units: Vec::new(),
                hafs_keys: Vec::new(),
                range_label: String::new(),
                is_unnumbered_fatiha_basmala: false,
                ordered_page_unit_keys: Vec::new(),
            });
        };
        let current_word_id =
            crate::justify::hit_test(&geom, current_x, current_y).map(|h| h.word_id);
        Ok(select_verse_units_in_range(
            &page,
            units.as_deref(),
            start_hit.word_id,
            current_word_id,
        ))
    }
}
