//! Verse-by-verse reading projections and auto-scroll planning.

use bayaan_models::{
    BayaanError, BayaanResult, MushafScript, NumberingSystem, PageLayout, RewayahId, VerseKey,
};

use crate::{
    AudioWordCue, AutoScrollConfig, AutoScrollPlan, PageMetrics, ReadingPageProjection,
    ReadingSurahProjection, RewayahBasmalaOverlay, TajweedConfig, has_ayah_marker,
    project_page_verses_with_units, project_surah_verses_with_units,
};

use super::*;

impl MushafEngine {
    /// Projects a single Mushaf page into Verse-by-Verse reading entries (a neighbour page is
    /// loaded only to complete a verse that crosses onto it), using authentic rewayah Basmala
    /// spellings, Rewayah [`bayaan_quran::RewayahVerseUnits`] grouping, and Hafs-only Tajweed gating.
    pub fn project_page_verses(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
    ) -> BayaanResult<ReadingPageProjection> {
        let basmala = self.reader.rewayah_basmala(rewayah);
        self.project_page_verses_with_basmala(
            script,
            rewayah,
            page_number,
            tajweed_config,
            numbering,
            audio_cues,
            &basmala,
        )
    }

    #[allow(clippy::too_many_arguments)]
    fn project_page_verses_with_basmala(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
        basmala: &RewayahBasmalaOverlay,
    ) -> BayaanResult<ReadingPageProjection> {
        let page = self.get_page(script, rewayah, page_number)?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        let mut neighbor_pages = Vec::new();
        if let Some(units) = units.as_deref() {
            let (continues_from_previous, continues_onto_next) = page_crossing_units(&page, units);
            if continues_from_previous && page_number > 1 {
                neighbor_pages.push(self.get_page(script, rewayah, page_number - 1)?);
            }
            if continues_onto_next && page_number < script.total_pages() {
                neighbor_pages.push(self.get_page(script, rewayah, page_number + 1)?);
            }
        }
        Ok(project_page_verses_with_units(
            &page,
            &self.tajweed,
            tajweed_config,
            numbering,
            audio_cues,
            Some(basmala),
            units.as_deref(),
            &neighbor_pages,
        ))
    }

    /// Projects an inclusive page range `[start_page..=end_page]` into Verse-by-Verse reading
    /// entries with cooperative cancellation checks between every page.
    #[allow(clippy::too_many_arguments)]
    pub fn project_page_range_verses(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        start_page: u16,
        end_page: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
        is_cancelled: impl Fn() -> bool,
    ) -> BayaanResult<Vec<ReadingPageProjection>> {
        script.validate_page(start_page)?;
        script.validate_page(end_page)?;
        if start_page > end_page {
            return Err(BayaanError::InvalidArgument {
                message: format!("start_page ({start_page}) > end_page ({end_page})"),
            });
        }
        let basmala = self.reader.rewayah_basmala(rewayah);
        let mut out = Vec::with_capacity(usize::from(end_page - start_page) + 1);
        for page_num in start_page..=end_page {
            if is_cancelled() {
                return Err(BayaanError::Cancelled);
            }
            out.push(self.project_page_verses_with_basmala(
                script,
                rewayah,
                page_num,
                tajweed_config,
                numbering,
                audio_cues,
                &basmala,
            )?);
        }
        Ok(out)
    }

    /// Projects an entire Surah (`1..=114`) into stitched Verse-by-Verse entries,
    /// loading only the pages spanned by the surah (ZERO neighbor prefetch).
    pub fn project_surah_verses(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        surah_number: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
    ) -> BayaanResult<ReadingSurahProjection> {
        let max_ayah = VerseKey::max_ayah_for_surah(surah_number)?;
        let start_page = self
            .reader
            .page_for_verse(script, VerseKey::new(surah_number, 1)?)?;
        let mut end_page = self
            .reader
            .page_for_verse(script, VerseKey::new(surah_number, max_ayah)?)?;

        let mut pages = Vec::new();
        for p in start_page..=end_page {
            pages.push((*self.get_page(script, rewayah, p)?).clone());
        }

        // If the final verse of the surah crosses onto the following page, include it too.
        let last_verse_key = VerseKey {
            surah: surah_number,
            ayah: max_ayah,
        };
        let has_final_medallion = pages.iter().any(|p| {
            p.lines.iter().any(|l| {
                l.words
                    .iter()
                    .any(|w| w.verse_key == last_verse_key && has_ayah_marker(w))
            })
        });
        if !has_final_medallion && end_page < script.total_pages() {
            end_page += 1;
            pages.push((*self.get_page(script, rewayah, end_page)?).clone());
        }

        let basmala = self.reader.rewayah_basmala(rewayah);
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &[surah_number])
                .ok()
        };
        project_surah_verses_with_units(
            surah_number,
            &pages,
            &self.tajweed,
            tajweed_config,
            numbering,
            audio_cues,
            Some(&basmala),
            units.as_deref(),
        )
    }

    /// Builds a word-weighted [`AutoScrollPlan`] anchored to cached line geometry for `page_number`
    /// (ZERO neighbor prefetch).
    #[allow(clippy::too_many_arguments)]
    pub fn auto_scroll_plan_for_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        config: &AutoScrollConfig,
    ) -> BayaanResult<AutoScrollPlan> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        Ok(AutoScrollPlan::build_for_page(&page, Some(&geom), config))
    }
}

pub(super) fn page_surahs(page: &PageLayout) -> Vec<u16> {
    let mut surahs = Vec::new();
    for line in &page.lines {
        for word in &line.words {
            if !surahs.contains(&word.verse_key.surah) {
                surahs.push(word.verse_key.surah);
            }
        }
    }
    surahs
}

/// Whether the first verse unit of `page` starts on an earlier page, and whether its last one
/// continues onto a later page.
fn page_crossing_units(page: &PageLayout, units: &bayaan_quran::RewayahVerseUnits) -> (bool, bool) {
    // The line bounds include blank slots, which `words` leaves out.
    let first_id = page.lines.iter().filter_map(|l| l.first_word_id).min();
    let last_id = page.lines.iter().filter_map(|l| l.last_word_id).max();
    let starts_before = first_id.is_some_and(|id| {
        units
            .unit_for_word_id(id)
            .is_some_and(|u| u.first_word_id < id)
    });
    let ends_after = last_id.is_some_and(|id| {
        units
            .unit_for_word_id(id)
            .is_some_and(|u| u.last_word_id > id)
    });
    (starts_before, ends_after)
}
