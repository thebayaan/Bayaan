//! Page and full-surah verse-by-verse projection.

use super::*;
use crate::decorations::{BasmalaMarker, surah_banner_for_surah};
use crate::metadata::{hizb_for_page, juz_for_page, rub_for_page};
use crate::rewayah_overlays::RewayahBasmalaOverlay;
use crate::shaper::BASMALLAH_TEXT;
use crate::tajweed::{TajweedConfig, TajweedEngine};
use bayaan_models::{
    BayaanError, BayaanResult, MushafLineType, MushafWord, NumberingSystem, PageLayout,
};
use bayaan_quran::{RewayahVerseUnits, is_tajweed_allowed_for_rewayah};
use std::collections::HashMap;
use std::sync::Arc;

/// Projects a single [`PageLayout`] into Verse-by-Verse reading entries with
/// Tajweed spans (strictly Hafs-only gated), Allah-name spans, DK<->QUL word positions, and audio cues.
pub fn project_page_verses(
    layout: &PageLayout,
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    audio_cues: &[AudioWordCue],
) -> ReadingPageProjection {
    project_page_verses_with_basmala(layout, tajweed, tajweed_config, numbering, audio_cues, None)
}

/// Projects a single [`PageLayout`] into Verse-by-Verse reading entries using an optional
/// rewayah-authentic [`RewayahBasmalaOverlay`] and strictly enforcing Hafs-only Tajweed gating.
pub fn project_page_verses_with_basmala(
    layout: &PageLayout,
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    audio_cues: &[AudioWordCue],
    basmala_overlay: Option<&RewayahBasmalaOverlay>,
) -> ReadingPageProjection {
    project_page_verses_with_units(
        layout,
        tajweed,
        tajweed_config,
        numbering,
        audio_cues,
        basmala_overlay,
        None,
        &[],
    )
}

/// Projects a single [`PageLayout`] into Verse-by-Verse reading entries grouped by authentic
/// Rewayah [`RewayahVerseUnits`] for non-Hafs rewayat (preserving unnumbered Fatiha Basmala
/// `1:0`, split verses such as Warsh `1:6`/`1:7`, and merged verses such as Warsh `2:1`).
///
/// `neighbor_pages` completes the rows of verses that cross a page boundary: every verse with a
/// word on `layout` is one whole row, and the neighbours add no rows of their own.
#[allow(clippy::too_many_arguments)]
pub fn project_page_verses_with_units(
    layout: &PageLayout,
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    audio_cues: &[AudioWordCue],
    basmala_overlay: Option<&RewayahBasmalaOverlay>,
    units_index: Option<&RewayahVerseUnits>,
    neighbor_pages: &[Arc<PageLayout>],
) -> ReadingPageProjection {
    let mut effective_tajweed_cfg = tajweed_config.clone();
    if !is_tajweed_allowed_for_rewayah(layout.rewayah) {
        effective_tajweed_cfg.enabled = false;
    }
    let cue_map = build_audio_cue_map(audio_cues);

    // Track explicit surah banners on this page (with their line numbers).
    let mut banner_lines: HashMap<u16, u8> = HashMap::new();
    for line in &layout.lines {
        if line.line_type == MushafLineType::SurahName
            && let Some(surah_num) = line.surah_number
        {
            banner_lines.insert(surah_num, line.line_number);
        }
    }

    // Group words by authentic Rewayah VerseUnit (or Hafs VerseKey) in reading order.
    let mut row_order: Vec<String> = Vec::new();
    let mut row_specs: HashMap<String, VerseRowSpec> = HashMap::new();
    let mut words_by_row: HashMap<String, Vec<&MushafWord>> = HashMap::new();

    for line in &layout.lines {
        if line.line_type != MushafLineType::Ayah {
            continue;
        }
        for word in &line.words {
            if word.verse_key.ayah == 1 && word.position == 1 {
                // 18 surahs have their banner on the last line of the page before.
                banner_lines.entry(word.verse_key.surah).or_insert(1);
            }
            let spec = resolve_word_row_spec(layout.rewayah, word, units_index);
            let key = spec.row_key.clone();
            if !words_by_row.contains_key(&key) {
                row_order.push(key.clone());
                row_specs.insert(key.clone(), spec);
            }
            words_by_row.entry(key).or_default().push(word);
        }
    }

    let neighbor_words = neighbor_pages
        .iter()
        .flat_map(|page| &page.lines)
        .filter(|line| line.line_type == MushafLineType::Ayah)
        .flat_map(|line| &line.words);
    for word in neighbor_words {
        let spec = resolve_word_row_spec(layout.rewayah, word, units_index);
        let Some(row_words) = words_by_row.get_mut(&spec.row_key) else {
            continue;
        };
        let precedes_row = row_words.first().is_some_and(|first| word.id < first.id);
        row_words.push(word);
        row_words.sort_by_key(|w| w.id);
        if precedes_row {
            row_specs.insert(spec.row_key.clone(), spec);
        }
    }

    let mut entries = Vec::new();
    let mut emitted_surah_headers: Vec<u16> = Vec::new();

    for row_key in &row_order {
        let Some(spec) = row_specs.remove(row_key) else {
            continue;
        };
        let surah_num = spec.hafs_verse_key.surah;
        if let Some(&banner_line) = banner_lines.get(&surah_num)
            && !emitted_surah_headers.contains(&surah_num)
        {
            emitted_surah_headers.push(surah_num);
            if let Ok(banner) = surah_banner_for_surah(surah_num, banner_line, numbering, None) {
                let basmala = if banner.bismillah_pre {
                    let basmala_text = basmala_overlay
                        .map(|ov| ov.text_for_surah(Some(surah_num)))
                        .unwrap_or(BASMALLAH_TEXT)
                        .to_owned();
                    Some(BasmalaMarker {
                        line_number: banner_line.saturating_add(1),
                        surah_number: Some(surah_num),
                        text: basmala_text,
                        use_basm_opentype_feature: layout.page_number > 2,
                        is_centered: true,
                        rect: None,
                    })
                } else {
                    None
                };
                entries.push(ReadingEntry::SurahHeader { banner, basmala });
            }
        }

        if let Some(verse_words) = words_by_row.get(row_key) {
            let projected = build_reading_verse(
                spec,
                verse_words,
                tajweed,
                &effective_tajweed_cfg,
                numbering,
                &cue_map,
                units_index,
            );
            entries.push(ReadingEntry::Verse(projected));
        }
    }

    let juz_number = layout
        .juz_number
        .or_else(|| juz_for_page(layout.page_number));
    let hizb_number = layout
        .hizb_number
        .or_else(|| hizb_for_page(layout.page_number));
    let rub_number = rub_for_page(layout.page_number);

    ReadingPageProjection {
        page_number: layout.page_number,
        script: layout.script,
        rewayah: layout.rewayah,
        juz_number,
        hizb_number,
        rub_number,
        entries,
    }
}

/// Projects an entire Surah (`1..=114`) from its spanning Mushaf [`PageLayout`]s,
/// seamlessly stitching verses that cross Mushaf page boundaries.
pub fn project_surah_verses(
    surah_number: u16,
    pages: &[PageLayout],
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    audio_cues: &[AudioWordCue],
) -> BayaanResult<ReadingSurahProjection> {
    project_surah_verses_with_basmala(
        surah_number,
        pages,
        tajweed,
        tajweed_config,
        numbering,
        audio_cues,
        None,
    )
}

/// Projects an entire Surah (`1..=114`) using an optional rewayah-authentic [`RewayahBasmalaOverlay`]
/// and strictly enforcing Hafs-only Tajweed gating.
pub fn project_surah_verses_with_basmala(
    surah_number: u16,
    pages: &[PageLayout],
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    audio_cues: &[AudioWordCue],
    basmala_overlay: Option<&RewayahBasmalaOverlay>,
) -> BayaanResult<ReadingSurahProjection> {
    project_surah_verses_with_units(
        surah_number,
        pages,
        tajweed,
        tajweed_config,
        numbering,
        audio_cues,
        basmala_overlay,
        None,
    )
}

/// Projects an entire Surah (`1..=114`) grouped by authentic Rewayah [`RewayahVerseUnits`]
/// (merging verses seamlessly across page breaks).
#[allow(clippy::too_many_arguments)]
pub fn project_surah_verses_with_units(
    surah_number: u16,
    pages: &[PageLayout],
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    audio_cues: &[AudioWordCue],
    basmala_overlay: Option<&RewayahBasmalaOverlay>,
    units_index: Option<&RewayahVerseUnits>,
) -> BayaanResult<ReadingSurahProjection> {
    let banner = surah_banner_for_surah(surah_number, 1, numbering, None)?;
    let first_page = pages.first().ok_or_else(|| BayaanError::InvalidArgument {
        message: format!(
            "project_surah_verses requires at least one page for surah {surah_number}"
        ),
    })?;
    let script = first_page.script;
    let rewayah = first_page.rewayah;
    let mut effective_tajweed_cfg = tajweed_config.clone();
    if !is_tajweed_allowed_for_rewayah(rewayah) {
        effective_tajweed_cfg.enabled = false;
    }
    let cue_map = build_audio_cue_map(audio_cues);

    let mut ordered_pages: Vec<&PageLayout> = pages.iter().collect();
    ordered_pages.sort_by_key(|p| p.page_number);

    let mut row_order: Vec<String> = Vec::new();
    let mut row_specs: HashMap<String, VerseRowSpec> = HashMap::new();
    let mut words_by_row: HashMap<String, Vec<&MushafWord>> = HashMap::new();
    let mut start_page = u16::MAX;
    let mut end_page = 0_u16;

    for page in &ordered_pages {
        for line in &page.lines {
            if line.line_type == MushafLineType::SurahName
                && line.surah_number == Some(surah_number)
            {
                start_page = start_page.min(page.page_number);
                end_page = end_page.max(page.page_number);
            }
            if line.line_type != MushafLineType::Ayah {
                continue;
            }
            for word in &line.words {
                if word.verse_key.surah != surah_number {
                    continue;
                }
                start_page = start_page.min(word.page_number);
                end_page = end_page.max(word.page_number);
                let spec = resolve_word_row_spec(rewayah, word, units_index);
                let key = spec.row_key.clone();
                if !words_by_row.contains_key(&key) {
                    row_order.push(key.clone());
                    row_specs.insert(key.clone(), spec);
                }
                words_by_row.entry(key).or_default().push(word);
            }
        }
    }

    if start_page == u16::MAX {
        start_page = ordered_pages.first().map_or(1, |p| p.page_number);
        end_page = ordered_pages.last().map_or(start_page, |p| p.page_number);
    }

    let mut verses = Vec::with_capacity(row_order.len());
    for row_key in row_order {
        if let (Some(spec), Some(words)) = (row_specs.remove(&row_key), words_by_row.get(&row_key))
        {
            let mut v = build_reading_verse(
                spec,
                words,
                tajweed,
                &effective_tajweed_cfg,
                numbering,
                &cue_map,
                units_index,
            );
            // Whole-surah projection stitches cross-page verses together.
            v.is_partial_start = false;
            v.is_partial_end = false;
            verses.push(v);
        }
    }

    let basmala = if banner.bismillah_pre {
        let basmala_text = basmala_overlay
            .map(|ov| ov.text_for_surah(Some(surah_number)))
            .unwrap_or(BASMALLAH_TEXT)
            .to_owned();
        Some(BasmalaMarker {
            line_number: 2,
            surah_number: Some(surah_number),
            text: basmala_text,
            use_basm_opentype_feature: start_page > 2,
            is_centered: true,
            rect: None,
        })
    } else {
        None
    };

    Ok(ReadingSurahProjection {
        surah_number,
        script,
        rewayah,
        start_page,
        end_page,
        banner,
        basmala,
        verses,
    })
}
