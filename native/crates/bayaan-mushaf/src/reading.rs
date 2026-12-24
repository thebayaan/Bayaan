//! Verse-by-Verse reading mode data projection, word-level audio karaoke
//! highlight mapping, and linguistically weighted auto-scroll line cadence.
//!
//! Projects Mushaf page layouts (or full multi-page Surahs) into ordered
//! Surah-header and Verse records enriched with Tajweed spans, Allah-name spans,
//! Digital Khatt <-> QUL word positions, Sajdah metadata, localized Ayah
//! medallions, and O(log n) audio highlight lookup.

use std::collections::HashMap;
use std::sync::Arc;

use bayaan_models::{
    BayaanError, BayaanResult, MushafLineType, MushafScript, MushafWord, NumberingSystem,
    PageLayout, RewayahId, VerseKey,
};
use bayaan_quran::{
    RewayahVerseUnits, dk_to_qul_position, hizb_for_verse, is_tajweed_allowed_for_rewayah,
    juz_for_verse, rub_for_verse, shared_translation_note,
};
use serde::{Deserialize, Serialize};

use crate::decorations::{
    ARABIC_END_OF_AYAH_CHAR, AyahMedallionToken, BasmalaMarker, SajdahInfo, SurahBannerDescriptor,
    format_localized_number, has_ayah_marker, is_sajdah_verse, sajdah_for_verse,
    surah_banner_for_surah,
};
use crate::justify::PageGeometry;
use crate::metadata::{hizb_for_page, juz_for_page, rub_for_page};
use crate::rewayah_overlays::{RewayahBasmalaOverlay, is_unnumbered_fatiha_basmala};
use crate::shaper::BASMALLAH_TEXT;
use crate::tajweed::{
    AllahNameSpan, TajweedConfig, TajweedEngine, TajweedSpan, find_allah_name_spans,
};

/// Audio playback time span (`[start_ms, end_ms)`) for a word or verse.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct WordAudioTiming {
    pub start_ms: u64,
    pub end_ms: u64,
}

impl WordAudioTiming {
    /// Returns true if `position_ms` falls within `[start_ms, end_ms)`.
    pub const fn contains_ms(self, position_ms: u64) -> bool {
        position_ms >= self.start_ms && position_ms < self.end_ms
    }
}

/// Caller-supplied word-level audio timing cue (e.g. from Bayaan timestamps CDN/DB).
///
/// `word_position` uses canonical 1-based QUL / WBW content-word numbering
/// (which aligns cleanly via `bayaan_quran::dk_to_qul_position` even on the
/// 3 `بَعْدَ مَا` Digital Khatt split verses).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AudioWordCue {
    pub verse_key: VerseKey,
    pub word_position: u16,
    pub start_ms: u64,
    pub end_ms: u64,
}

/// Active word highlight resolved for an audio playback timestamp.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct ActiveAudioHighlight {
    pub verse_key: VerseKey,
    pub word_id: u32,
    pub dk_position: u16,
    pub qul_position: u16,
    pub page_number: u16,
    pub line_number: u8,
    pub start_byte: usize,
    pub end_byte: usize,
    pub start_char: usize,
    pub end_char: usize,
}

/// One projected word inside a [`ReadingVerse`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingWord {
    pub word_id: u32,
    pub verse_key: VerseKey,
    /// 1-based Digital Khatt word slot within the verse.
    pub dk_position: u16,
    /// 1-based canonical QUL / WBW / audio word position within the verse.
    pub qul_position: u16,
    pub text: String,
    pub is_ayah_end: bool,
    pub page_number: u16,
    pub line_number: u8,
    /// Inclusive UTF-8 byte start inside [`ReadingVerse::arabic_text`] (`0` for ayah-end medallion).
    pub start_byte: usize,
    /// Exclusive UTF-8 byte end inside [`ReadingVerse::arabic_text`].
    pub end_byte: usize,
    /// Inclusive Unicode scalar start inside [`ReadingVerse::arabic_text`].
    pub start_char: usize,
    /// Exclusive Unicode scalar end inside [`ReadingVerse::arabic_text`].
    pub end_char: usize,
    /// Word-relative Tajweed spans (honors [`TajweedConfig::enabled`]).
    pub tajweed_spans: Vec<TajweedSpan>,
    /// Optional synchronized audio highlight timing for karaoke playback.
    pub audio_timing: Option<WordAudioTiming>,
}

/// How the translation of one Hafs verse is shown on a row holding words of it
/// (`verseUnitRows.ts::VerseRowPart`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReadingTranslationPart {
    pub hafs_key: String,
    /// The first row holding this Hafs verse. A list shows its translation under this row only.
    pub owned_here: bool,
    /// The rewayah divides this Hafs verse between rows.
    pub shared: bool,
    /// Shown under every row holding a shared verse.
    pub note: Option<String>,
}

/// Canonical row key for the unnumbered Fatiha Basmala row in Madani/Basri rewayat
/// (Warsh, Qalun, al-Duri, al-Susi), matching `verseUnitRows.ts::UNNUMBERED_BASMALA_ROW_KEY`.
pub const UNNUMBERED_BASMALA_ROW_KEY: &str = "basmala";

/// Complete projected verse for Verse-by-Verse reading mode.
///
/// For non-Hafs rewayat, rows are grouped by the rewayah's authentic [`bayaan_quran::VerseUnit`]s
/// (never Hafs verses relabeled): `row_key`, `unit_key`, `display_label`, `rewayah_ayah`, and
/// `ayah_medallion` carry the rewayah's numbering while `verse_key` and `hafs_keys` preserve
/// valid Hafs coordinates for translations, Tafaseer, and Word Study.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingVerse {
    /// Canonical valid Hafs [`VerseKey`] anchor (e.g. `1:2` for Warsh `1:1`, `1:1` for unnumbered Basmala).
    pub verse_key: VerseKey,
    /// Unique row key: `"basmala"` for unnumbered Fatiha Basmala, else `"S:A"` in rewayah numbering.
    pub row_key: String,
    /// Rewayah-native `"S:A"` unit key (`None` for unnumbered Fatiha Basmala `1:0`).
    pub unit_key: Option<String>,
    /// Display badge label in rewayah numbering (`None` for unnumbered Fatiha Basmala `1:0`).
    pub display_label: Option<String>,
    /// 1-based ayah number in rewayah numbering (`None` for unnumbered Fatiha Basmala `1:0`).
    pub rewayah_ayah: Option<u16>,
    /// True iff this row is the unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi).
    pub is_unnumbered_basmala: bool,
    /// Ordered Hafs `"S:A"` verse keys held by this row (e.g. `["2:1", "2:2"]` for Warsh `2:1`).
    pub hafs_keys: Vec<String>,
    /// The Hafs translations this row draws on, in reading order.
    pub translation_parts: Vec<ReadingTranslationPart>,
    /// Canonical storage anchor (`"S:A"` or `"S:A:W"`), or `None` for unnumbered Basmala.
    pub hafs_anchor: Option<String>,
    /// First Mushaf page on which this verse appears (may precede the page the row was projected for).
    pub page_number: u16,
    /// Last Mushaf page on which this verse appears (differs from `page_number` for cross-page verses).
    pub end_page_number: u16,
    pub juz_number: u8,
    pub hizb_number: u8,
    pub rub_number: u8,
    pub sajdah: Option<SajdahInfo>,
    /// Clean Arabic verse text (content words joined by `' '`, excluding trailing ayah medallion).
    pub arabic_text: String,
    /// Full Arabic verse text including the ayah-end medallion token if present.
    pub arabic_text_with_medallion: String,
    pub ayah_medallion: Option<AyahMedallionToken>,
    /// Tajweed spans indexed over [`Self::arabic_text`].
    pub tajweed_spans: Vec<TajweedSpan>,
    /// Allah/Rabb name spans indexed over [`Self::arabic_text`].
    pub allah_name_spans: Vec<AllahNameSpan>,
    /// All words in reading order (including trailing ayah-end token if present).
    pub words: Vec<ReadingWord>,
    /// Distinct Mushaf line numbers spanned by this verse.
    pub line_numbers: Vec<u8>,
    /// Aggregate audio time span `[min_start_ms, max_end_ms)` derived from word cues.
    pub audio_range_ms: Option<WordAudioTiming>,
    /// True when this verse starts on an earlier page whose words were not given to the projection.
    pub is_partial_start: bool,
    /// True when this verse continues onto a later page whose words were not given to the projection.
    pub is_partial_end: bool,
}

impl ReadingVerse {
    /// Finds the active content word at playback timestamp `position_ms`.
    pub fn active_word_at_ms(&self, position_ms: u64) -> Option<&ReadingWord> {
        self.words.iter().find(|w| {
            !w.is_ayah_end
                && w.audio_timing
                    .is_some_and(|timing| timing.contains_ms(position_ms))
        })
    }

    /// Finds the first word matching a 1-based QUL / WBW word position.
    pub fn word_by_qul_position(&self, qul_position: u16) -> Option<&ReadingWord> {
        self.words
            .iter()
            .find(|w| !w.is_ayah_end && w.qul_position == qul_position)
    }

    /// Returns the number of content words (excluding ayah-end medallion).
    pub fn content_word_count(&self) -> usize {
        self.words.iter().filter(|w| !w.is_ayah_end).count()
    }
}

/// Ordered item inside a Verse-by-Verse reading list (mirrors `ReadingPageItem` in Bayaan).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum ReadingEntry {
    SurahHeader {
        banner: SurahBannerDescriptor,
        basmala: Option<BasmalaMarker>,
    },
    Verse(ReadingVerse),
}

/// Verse-by-Verse reading projection for a single Mushaf page.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingPageProjection {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub juz_number: Option<u8>,
    pub hizb_number: Option<u8>,
    pub rub_number: Option<u8>,
    pub entries: Vec<ReadingEntry>,
}

impl ReadingPageProjection {
    /// Iterates over all projected verses on this page in reading order.
    pub fn verses(&self) -> impl Iterator<Item = &ReadingVerse> {
        self.entries.iter().filter_map(|e| match e {
            ReadingEntry::Verse(v) => Some(v),
            ReadingEntry::SurahHeader { .. } => None,
        })
    }

    /// Looks up a projected verse by `verse_key`.
    pub fn verse(&self, verse_key: VerseKey) -> Option<&ReadingVerse> {
        self.verses().find(|v| v.verse_key == verse_key)
    }

    /// Looks up a projected row by `row_key` (`"basmala"` or rewayah `"S:A"`).
    pub fn row(&self, row_key: &str) -> Option<&ReadingVerse> {
        self.verses().find(|v| v.row_key == row_key)
    }

    /// Resolves the active karaoke word highlight for `position_ms` across this page.
    pub fn active_highlight_at_ms(&self, position_ms: u64) -> Option<ActiveAudioHighlight> {
        for verse in self.verses() {
            if let Some(word) = verse.active_word_at_ms(position_ms) {
                return Some(ActiveAudioHighlight {
                    verse_key: word.verse_key,
                    word_id: word.word_id,
                    dk_position: word.dk_position,
                    qul_position: word.qul_position,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte: word.start_byte,
                    end_byte: word.end_byte,
                    start_char: word.start_char,
                    end_char: word.end_char,
                });
            }
        }
        None
    }
}

/// Complete Verse-by-Verse reading projection for an entire Surah (merging verses across page breaks).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ReadingSurahProjection {
    pub surah_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub start_page: u16,
    pub end_page: u16,
    pub banner: SurahBannerDescriptor,
    pub basmala: Option<BasmalaMarker>,
    pub verses: Vec<ReadingVerse>,
}

impl ReadingSurahProjection {
    /// Looks up a verse by 1-based `ayah` number.
    pub fn verse(&self, ayah: u16) -> Option<&ReadingVerse> {
        self.verses.iter().find(|v| v.verse_key.ayah == ayah)
    }

    /// Resolves the active karaoke word highlight for `position_ms` across this surah.
    pub fn active_highlight_at_ms(&self, position_ms: u64) -> Option<ActiveAudioHighlight> {
        for verse in &self.verses {
            if let Some(range) = verse.audio_range_ms
                && (position_ms < range.start_ms || position_ms >= range.end_ms)
            {
                continue;
            }
            if let Some(word) = verse.active_word_at_ms(position_ms) {
                return Some(ActiveAudioHighlight {
                    verse_key: word.verse_key,
                    word_id: word.word_id,
                    dk_position: word.dk_position,
                    qul_position: word.qul_position,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte: word.start_byte,
                    end_byte: word.end_byte,
                    start_char: word.start_char,
                    end_char: word.end_char,
                });
            }
        }
        None
    }
}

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

struct VerseRowSpec {
    hafs_verse_key: VerseKey,
    row_key: String,
    unit_key: Option<String>,
    display_label: Option<String>,
    rewayah_ayah: Option<u16>,
    is_unnumbered_basmala: bool,
    hafs_keys: Vec<String>,
    hafs_anchor: Option<String>,
    unit_word_bounds: Option<(u32, u32)>,
}

fn resolve_word_row_spec(
    rewayah: RewayahId,
    word: &MushafWord,
    units_index: Option<&RewayahVerseUnits>,
) -> VerseRowSpec {
    if rewayah != RewayahId::Hafs {
        if is_unnumbered_fatiha_basmala(rewayah, word.verse_key.surah, word.verse_key.ayah)
            || units_index.is_some_and(|idx| idx.is_unnumbered_word_id(word.id))
        {
            return VerseRowSpec {
                hafs_verse_key: word.verse_key,
                row_key: UNNUMBERED_BASMALA_ROW_KEY.to_owned(),
                unit_key: None,
                display_label: None,
                rewayah_ayah: None,
                is_unnumbered_basmala: true,
                hafs_keys: vec![word.verse_key.as_key_string()],
                hafs_anchor: None,
                unit_word_bounds: None,
            };
        }
        if let Some(idx) = units_index
            && let Some(unit) = idx.unit_for_word_id(word.id)
        {
            let anchor = idx.hafs_anchor(unit).ok().map(|a| a.key.clone());
            return VerseRowSpec {
                hafs_verse_key: word.verse_key,
                row_key: unit.key.clone(),
                unit_key: Some(unit.key.clone()),
                display_label: Some(unit.key.clone()),
                rewayah_ayah: Some(unit.ayah),
                is_unnumbered_basmala: false,
                hafs_keys: unit.hafs_keys.clone(),
                hafs_anchor: anchor,
                unit_word_bounds: Some((unit.first_word_id, unit.last_word_id)),
            };
        }
    }

    let key = word.verse_key.as_key_string();
    VerseRowSpec {
        hafs_verse_key: word.verse_key,
        row_key: key.clone(),
        unit_key: Some(key.clone()),
        display_label: Some(key.clone()),
        rewayah_ayah: Some(word.verse_key.ayah),
        is_unnumbered_basmala: false,
        hafs_keys: vec![key.clone()],
        hafs_anchor: Some(key),
        unit_word_bounds: None,
    }
}

fn translation_parts_for(
    spec: &VerseRowSpec,
    units_index: Option<&RewayahVerseUnits>,
) -> Vec<ReadingTranslationPart> {
    let unit = units_index
        .zip(spec.unit_key.as_deref())
        .and_then(|(idx, key)| {
            let unit = idx.unit_by_key(key)?;
            Some((unit.rewayah, idx.translation_parts(unit).ok()?))
        });
    if let Some((rewayah, parts)) = unit {
        return parts
            .into_iter()
            .map(|part| ReadingTranslationPart {
                note: part.shared.then(|| shared_translation_note(&part, rewayah)),
                hafs_key: part.hafs_key,
                owned_here: part.owned_here,
                shared: part.shared,
            })
            .collect();
    }
    // A Hafs row owns its verse. The unnumbered basmala owns one that no numbered verse holds.
    spec.hafs_keys
        .iter()
        .filter(|key| {
            !spec.is_unnumbered_basmala
                || units_index.is_none_or(|idx| idx.units_for_hafs_key(key).is_empty())
        })
        .map(|key| ReadingTranslationPart {
            hafs_key: key.clone(),
            owned_here: true,
            shared: false,
            note: None,
        })
        .collect()
}

fn build_audio_cue_map(cues: &[AudioWordCue]) -> HashMap<(VerseKey, u16), WordAudioTiming> {
    let mut map = HashMap::with_capacity(cues.len());
    for cue in cues {
        map.insert(
            (cue.verse_key, cue.word_position),
            WordAudioTiming {
                start_ms: cue.start_ms,
                end_ms: cue.end_ms,
            },
        );
    }
    map
}

fn build_reading_verse(
    spec: VerseRowSpec,
    raw_words: &[&MushafWord],
    tajweed: &TajweedEngine,
    tajweed_config: &TajweedConfig,
    numbering: NumberingSystem,
    cue_map: &HashMap<(VerseKey, u16), WordAudioTiming>,
    units_index: Option<&RewayahVerseUnits>,
) -> ReadingVerse {
    let translation_parts = translation_parts_for(&spec, units_index);
    let verse_key = spec.hafs_verse_key;
    let display_ayah = spec.rewayah_ayah.unwrap_or(verse_key.ayah);

    let mut arabic_text = String::new();
    let mut arabic_text_with_medallion = String::new();
    let mut reading_words = Vec::with_capacity(raw_words.len());
    let mut line_numbers: Vec<u8> = Vec::new();
    let mut ayah_medallion: Option<AyahMedallionToken> = None;
    let mut min_start_ms: Option<u64> = None;
    let mut max_end_ms: Option<u64> = None;

    let first_page = raw_words.first().map_or(1, |w| w.page_number);
    let last_page = raw_words.last().map_or(first_page, |w| w.page_number);

    let mut cur_byte = 0usize;
    let mut cur_char = 0usize;
    let mut content_idx = 0usize;

    for (raw_idx, word) in raw_words.iter().enumerate() {
        if !line_numbers.contains(&word.line_number) {
            line_numbers.push(word.line_number);
        }
        if raw_idx > 0 {
            arabic_text_with_medallion.push(' ');
        }
        arabic_text_with_medallion.push_str(&word.text);

        let word_vk = word.verse_key;
        let qul_position = dk_to_qul_position(word_vk, word.position);

        if has_ayah_marker(word) && !spec.is_unnumbered_basmala {
            // Non-Hafs split verses (e.g. Warsh 1:7:4 `'عَلَي۟هِم۟ ۝٦'`) embed the inline
            // ayah medallion at the end of a real content word. Preserve the content word
            // in `arabic_text` and `words` while also emitting the medallion token.
            let split_inline = word.text.find(ARABIC_END_OF_AYAH_CHAR).and_then(|idx| {
                let prefix = word.text[..idx].trim_end();
                if prefix.is_empty() {
                    None
                } else {
                    Some((prefix, word.text[idx..].trim()))
                }
            });

            if let Some((content_prefix, marker_suffix)) = split_inline {
                if content_idx > 0 {
                    arabic_text.push(' ');
                    cur_byte += 1;
                    cur_char += 1;
                }
                content_idx += 1;

                let start_byte = cur_byte;
                let start_char = cur_char;
                arabic_text.push_str(content_prefix);
                cur_byte += content_prefix.len();
                cur_char += content_prefix.chars().count();

                let audio_timing = cue_map.get(&(word_vk, qul_position)).copied();
                if let Some(timing) = audio_timing {
                    min_start_ms =
                        Some(min_start_ms.map_or(timing.start_ms, |m| m.min(timing.start_ms)));
                    max_end_ms = Some(max_end_ms.map_or(timing.end_ms, |m| m.max(timing.end_ms)));
                }

                let word_tajweed =
                    tajweed.analyze_word(word_vk, word.position, content_prefix, tajweed_config);

                reading_words.push(ReadingWord {
                    word_id: word.id,
                    verse_key: word_vk,
                    dk_position: word.position,
                    qul_position,
                    text: content_prefix.to_owned(),
                    is_ayah_end: false,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte,
                    end_byte: cur_byte,
                    start_char,
                    end_char: cur_char,
                    tajweed_spans: word_tajweed,
                    audio_timing,
                });

                let localized = format_localized_number(display_ayah, numbering);
                let display_token = format!("{ARABIC_END_OF_AYAH_CHAR}{localized}");
                ayah_medallion = Some(AyahMedallionToken {
                    word_id: word.id,
                    verse_key,
                    line_number: word.line_number,
                    ayah_number: display_ayah,
                    raw_text: marker_suffix.to_owned(),
                    ornament_char: ARABIC_END_OF_AYAH_CHAR,
                    localized_numeral: localized,
                    display_token,
                    is_sajdah_verse: is_sajdah_verse(verse_key),
                    rect: None,
                });
                reading_words.push(ReadingWord {
                    word_id: word.id,
                    verse_key: word_vk,
                    dk_position: word.position,
                    qul_position,
                    text: marker_suffix.to_owned(),
                    is_ayah_end: true,
                    page_number: word.page_number,
                    line_number: word.line_number,
                    start_byte: cur_byte,
                    end_byte: cur_byte,
                    start_char: cur_char,
                    end_char: cur_char,
                    tajweed_spans: Vec::new(),
                    audio_timing: None,
                });
                continue;
            }

            let localized = format_localized_number(display_ayah, numbering);
            let display_token = format!("{ARABIC_END_OF_AYAH_CHAR}{localized}");
            ayah_medallion = Some(AyahMedallionToken {
                word_id: word.id,
                verse_key,
                line_number: word.line_number,
                ayah_number: display_ayah,
                raw_text: word.text.clone(),
                ornament_char: ARABIC_END_OF_AYAH_CHAR,
                localized_numeral: localized,
                display_token,
                is_sajdah_verse: is_sajdah_verse(verse_key),
                rect: None,
            });
            reading_words.push(ReadingWord {
                word_id: word.id,
                verse_key: word_vk,
                dk_position: word.position,
                qul_position,
                text: word.text.clone(),
                is_ayah_end: true,
                page_number: word.page_number,
                line_number: word.line_number,
                start_byte: cur_byte,
                end_byte: cur_byte,
                start_char: cur_char,
                end_char: cur_char,
                tajweed_spans: Vec::new(),
                audio_timing: None,
            });
            continue;
        }

        if content_idx > 0 {
            arabic_text.push(' ');
            cur_byte += 1;
            cur_char += 1;
        }
        content_idx += 1;

        let start_byte = cur_byte;
        let start_char = cur_char;
        arabic_text.push_str(&word.text);
        cur_byte += word.text.len();
        cur_char += word.text.chars().count();

        let audio_timing = cue_map.get(&(word_vk, qul_position)).copied();
        if let Some(timing) = audio_timing {
            min_start_ms = Some(min_start_ms.map_or(timing.start_ms, |m| m.min(timing.start_ms)));
            max_end_ms = Some(max_end_ms.map_or(timing.end_ms, |m| m.max(timing.end_ms)));
        }

        let word_tajweed = tajweed.analyze_word(word_vk, word.position, &word.text, tajweed_config);

        reading_words.push(ReadingWord {
            word_id: word.id,
            verse_key: word_vk,
            dk_position: word.position,
            qul_position,
            text: word.text.clone(),
            is_ayah_end: false,
            page_number: word.page_number,
            line_number: word.line_number,
            start_byte,
            end_byte: cur_byte,
            start_char,
            end_char: cur_char,
            tajweed_spans: word_tajweed,
            audio_timing,
        });
    }

    let (is_partial_start, is_partial_end) = if let Some((u_first, u_last)) = spec.unit_word_bounds
    {
        (
            raw_words.first().is_some_and(|w| w.id > u_first),
            raw_words.last().is_some_and(|w| w.id < u_last) && ayah_medallion.is_none(),
        )
    } else if spec.is_unnumbered_basmala {
        (false, false)
    } else {
        (
            raw_words.first().is_some_and(|w| w.position > 1),
            ayah_medallion.is_none(),
        )
    };

    // Verse-level Tajweed spans: if QPC data is loaded, combine exact per-word aligned spans;
    // otherwise run full-verse algorithmic analysis so cross-word Idgham/Ikhfa/Munfasil fire cleanly!
    let tajweed_spans = if !tajweed_config.enabled {
        Vec::new()
    } else if tajweed.has_qpc_data() {
        let mut combined = Vec::new();
        for rw in &reading_words {
            if rw.is_ayah_end {
                continue;
            }
            for sp in &rw.tajweed_spans {
                let mut shifted = sp.clone();
                shifted.start_byte += rw.start_byte;
                shifted.end_byte += rw.start_byte;
                shifted.start_char += rw.start_char;
                shifted.end_char += rw.start_char;
                combined.push(shifted);
            }
        }
        combined
    } else {
        crate::tajweed::analyze_text_tajweed(&arabic_text, tajweed_config)
    };

    let allah_name_spans = find_allah_name_spans(&arabic_text);
    let audio_range_ms = match (min_start_ms, max_end_ms) {
        (Some(start_ms), Some(end_ms)) if end_ms >= start_ms => {
            Some(WordAudioTiming { start_ms, end_ms })
        }
        _ => None,
    };

    ReadingVerse {
        verse_key,
        row_key: spec.row_key,
        unit_key: spec.unit_key,
        display_label: spec.display_label,
        rewayah_ayah: spec.rewayah_ayah,
        is_unnumbered_basmala: spec.is_unnumbered_basmala,
        hafs_keys: spec.hafs_keys,
        translation_parts,
        hafs_anchor: spec.hafs_anchor,
        page_number: first_page,
        end_page_number: last_page,
        juz_number: juz_for_verse(verse_key).unwrap_or(1),
        hizb_number: hizb_for_verse(verse_key).unwrap_or(1),
        rub_number: rub_for_verse(verse_key).unwrap_or(1),
        sajdah: sajdah_for_verse(verse_key),
        arabic_text,
        arabic_text_with_medallion,
        ayah_medallion,
        tajweed_spans,
        allah_name_spans,
        words: reading_words,
        line_numbers,
        audio_range_ms,
        is_partial_start,
        is_partial_end,
    }
}

// ---------------------------------------------------------------------------
// Auto-Scroll Line Cadence Helper (Teleprompter)
// ---------------------------------------------------------------------------

/// Convenient reading pace presets for Mushaf auto-scroll.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AutoScrollPreset {
    /// ~35 WPM — slow, reflective memorization / tajweed focus.
    Slow,
    /// ~60 WPM — standard comfortable recitation cadence.
    Normal,
    /// ~90 WPM — fluent daily wird pace.
    Moderate,
    /// ~130 WPM — brisk hifz revision pace.
    Fast,
}

impl AutoScrollPreset {
    /// Target Arabic words per minute for this preset.
    pub const fn words_per_minute(self) -> f32 {
        match self {
            Self::Slow => 35.0,
            Self::Normal => 60.0,
            Self::Moderate => 90.0,
            Self::Fast => 130.0,
        }
    }
}

/// Configurable timing parameters for Mushaf / Verse-by-Verse auto-scroll cadence.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollConfig {
    /// Target reading speed in Arabic words per minute (`15.0..=300.0`).
    pub words_per_minute: f32,
    /// Visual pause on an ornamental Surah header banner (ms).
    pub surah_header_pause_ms: u64,
    /// Visual pause for reciting the Basmala line (ms).
    pub basmala_pause_ms: u64,
    /// Brief breath pause at each Ayah-end medallion (ms).
    pub ayah_end_pause_ms: u64,
    /// Floor duration for sparse lines so scrolling never jumps abruptly (ms).
    pub min_line_duration_ms: u64,
}

impl Default for AutoScrollConfig {
    fn default() -> Self {
        Self::from_preset(AutoScrollPreset::Normal)
    }
}

impl AutoScrollConfig {
    /// Builds an [`AutoScrollConfig`] calibrated to `preset`.
    pub const fn from_preset(preset: AutoScrollPreset) -> Self {
        Self {
            words_per_minute: preset.words_per_minute(),
            surah_header_pause_ms: 1_200,
            basmala_pause_ms: 1_800,
            ayah_end_pause_ms: 450,
            min_line_duration_ms: 600,
        }
    }

    /// Returns the clamped reading speed in WPM (`15.0..=300.0`).
    pub fn effective_wpm(&self) -> f32 {
        if !self.words_per_minute.is_finite() {
            return 60.0;
        }
        self.words_per_minute.clamp(15.0, 300.0)
    }

    /// Milliseconds allocated per Arabic content word.
    pub fn ms_per_word(&self) -> f32 {
        60_000.0 / self.effective_wpm()
    }
}

/// Timed scroll cue for one Mushaf line (or one verse in Verse-by-Verse mode).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollLineCue {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub start_ms: u64,
    pub end_ms: u64,
    pub duration_ms: u64,
    pub content_word_count: u16,
    pub ayah_end_count: u16,
    pub first_verse_key: Option<VerseKey>,
    pub last_verse_key: Option<VerseKey>,
    pub first_word_id: Option<u32>,
    /// Target vertical scroll coordinate (viewport px when geometry provided, else `normalized_y`).
    pub target_y: f32,
    /// Normalized vertical position (`0.0..=1.0`).
    pub normalized_y: f32,
}

/// Interpolated auto-scroll state sampled at a given elapsed millisecond timestamp.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollSample {
    pub elapsed_ms: u64,
    pub total_duration_ms: u64,
    pub normalized_progress: f32,
    pub scroll_y: f32,
    pub active_line_number: u8,
    pub active_line_index: usize,
    pub active_verse_key: Option<VerseKey>,
    pub active_word_id: Option<u32>,
    /// True once `elapsed_ms >= total_duration_ms`, signaling the UI to turn to the next page.
    pub should_advance_page: bool,
}

/// Deterministic, word-weighted auto-scroll timeline for a Mushaf page or verse list.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AutoScrollPlan {
    pub page_number: u16,
    pub total_duration_ms: u64,
    pub total_content_words: u16,
    pub words_per_minute: f32,
    pub cues: Vec<AutoScrollLineCue>,
}

impl AutoScrollPlan {
    /// Builds a word-weighted auto-scroll plan for a Mushaf [`PageLayout`],
    /// optionally anchored to exact pixel coordinates from [`PageGeometry`].
    pub fn build_for_page(
        layout: &PageLayout,
        geometry: Option<&PageGeometry>,
        config: &AutoScrollConfig,
    ) -> Self {
        let mut ordered_lines: Vec<_> = layout.lines.iter().collect();
        ordered_lines.sort_by_key(|l| l.line_number);

        let line_count = ordered_lines.len().max(1) as f32;
        let ms_per_word = config.ms_per_word();

        let mut cues = Vec::with_capacity(ordered_lines.len());
        let mut cursor_ms = 0_u64;
        let mut total_content_words = 0_u16;

        for (idx, line) in ordered_lines.iter().enumerate() {
            let content_words = line.words.iter().filter(|w| !w.is_ayah_end).count() as u16;
            let ayah_ends = line.words.iter().filter(|w| w.is_ayah_end).count() as u16;
            total_content_words = total_content_words.saturating_add(content_words);

            let duration_ms = match line.line_type {
                MushafLineType::SurahName => config.surah_header_pause_ms,
                MushafLineType::Basmallah => config.basmala_pause_ms,
                MushafLineType::Ayah => {
                    let word_time = (f32::from(content_words) * ms_per_word).round() as u64;
                    let breath_time = u64::from(ayah_ends) * config.ayah_end_pause_ms;
                    (word_time + breath_time).max(config.min_line_duration_ms)
                }
            };

            let geom_line =
                geometry.and_then(|g| g.lines.iter().find(|gl| gl.line_number == line.line_number));
            let normalized_y = geom_line
                .map(|gl| gl.normalized_rect.center_y())
                .unwrap_or_else(|| ((idx as f32) + 0.5) / line_count);
            let target_y = geom_line
                .map(|gl| gl.rect.center_y())
                .unwrap_or(normalized_y);

            let first_word = line.words.first();
            let last_word = line.words.last();
            let end_ms = cursor_ms.saturating_add(duration_ms);

            cues.push(AutoScrollLineCue {
                line_number: line.line_number,
                line_type: line.line_type,
                start_ms: cursor_ms,
                end_ms,
                duration_ms,
                content_word_count: content_words,
                ayah_end_count: ayah_ends,
                first_verse_key: first_word.map(|w| w.verse_key),
                last_verse_key: last_word.map(|w| w.verse_key),
                first_word_id: first_word.map(|w| w.id),
                target_y,
                normalized_y,
            });
            cursor_ms = end_ms;
        }

        Self {
            page_number: layout.page_number,
            total_duration_ms: cursor_ms,
            total_content_words,
            words_per_minute: config.effective_wpm(),
            cues,
        }
    }

    /// Builds a word-weighted auto-scroll plan for a Verse-by-Verse list.
    pub fn build_for_verses(
        page_number: u16,
        verses: &[ReadingVerse],
        verse_y_positions: Option<&[f32]>,
        config: &AutoScrollConfig,
    ) -> Self {
        let count = verses.len().max(1) as f32;
        let ms_per_word = config.ms_per_word();
        let mut cues = Vec::with_capacity(verses.len());
        let mut cursor_ms = 0_u64;
        let mut total_content_words = 0_u16;

        for (idx, verse) in verses.iter().enumerate() {
            let words = verse.content_word_count().min(usize::from(u16::MAX)) as u16;
            total_content_words = total_content_words.saturating_add(words);
            let duration_ms = ((f32::from(words) * ms_per_word).round() as u64
                + config.ayah_end_pause_ms)
                .max(config.min_line_duration_ms);
            let end_ms = cursor_ms.saturating_add(duration_ms);
            let normalized_y = ((idx as f32) + 0.5) / count;
            let target_y = verse_y_positions
                .and_then(|ys| ys.get(idx).copied())
                .unwrap_or(normalized_y);

            cues.push(AutoScrollLineCue {
                line_number: ((idx + 1).min(usize::from(u8::MAX))) as u8,
                line_type: MushafLineType::Ayah,
                start_ms: cursor_ms,
                end_ms,
                duration_ms,
                content_word_count: words,
                ayah_end_count: 1,
                first_verse_key: Some(verse.verse_key),
                last_verse_key: Some(verse.verse_key),
                first_word_id: verse.words.first().map(|w| w.word_id),
                target_y,
                normalized_y,
            });
            cursor_ms = end_ms;
        }

        Self {
            page_number,
            total_duration_ms: cursor_ms,
            total_content_words,
            words_per_minute: config.effective_wpm(),
            cues,
        }
    }

    /// Samples smooth interpolated scroll position and active line/verse at `elapsed_ms`.
    pub fn sample_at_ms(&self, elapsed_ms: u64) -> Option<AutoScrollSample> {
        let last = self.cues.last()?;
        if self.total_duration_ms == 0 {
            return Some(AutoScrollSample {
                elapsed_ms,
                total_duration_ms: 0,
                normalized_progress: 1.0,
                scroll_y: last.target_y,
                active_line_number: last.line_number,
                active_line_index: self.cues.len().saturating_sub(1),
                active_verse_key: last.first_verse_key,
                active_word_id: last.first_word_id,
                should_advance_page: true,
            });
        }

        if elapsed_ms >= self.total_duration_ms {
            return Some(AutoScrollSample {
                elapsed_ms,
                total_duration_ms: self.total_duration_ms,
                normalized_progress: 1.0,
                scroll_y: last.target_y,
                active_line_number: last.line_number,
                active_line_index: self.cues.len().saturating_sub(1),
                active_verse_key: last.last_verse_key.or(last.first_verse_key),
                active_word_id: last.first_word_id,
                should_advance_page: true,
            });
        }

        // O(log L) binary search for the cue containing `elapsed_ms`.
        let idx = self
            .cues
            .partition_point(|c| c.end_ms <= elapsed_ms)
            .min(self.cues.len().saturating_sub(1));
        let cue = &self.cues[idx];
        let local_frac = if cue.duration_ms > 0 {
            (elapsed_ms.saturating_sub(cue.start_ms) as f32 / cue.duration_ms as f32)
                .clamp(0.0, 1.0)
        } else {
            0.0
        };
        let next_y = self
            .cues
            .get(idx + 1)
            .map_or(cue.target_y, |next| next.target_y);
        let scroll_y = cue.target_y + (next_y - cue.target_y) * local_frac;

        Some(AutoScrollSample {
            elapsed_ms,
            total_duration_ms: self.total_duration_ms,
            normalized_progress: (elapsed_ms as f32 / self.total_duration_ms as f32)
                .clamp(0.0, 1.0),
            scroll_y,
            active_line_number: cue.line_number,
            active_line_index: idx,
            active_verse_key: cue.first_verse_key,
            active_word_id: cue.first_word_id,
            should_advance_page: false,
        })
    }
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use super::*;
    use crate::justify::{PageMetrics, layout_page_geometry};
    use crate::reader::MushafReader;

    fn assets_mushaf_dir() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("assets-linked")
            .join("mushaf")
    }

    #[test]
    fn real_page_and_surah_verse_by_verse_projection_with_audio_karaoke() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
        let tajweed = TajweedEngine::new_algorithmic();
        let cfg = TajweedConfig::default();

        // Page 1 (Al-Fatihah): 1 SurahHeader + 7 Verses, with audio karaoke cues on 1:1
        let page1 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
            .expect("load p.1");
        let cues = vec![
            AudioWordCue {
                verse_key: VerseKey { surah: 1, ayah: 1 },
                word_position: 1,
                start_ms: 0,
                end_ms: 600,
            },
            AudioWordCue {
                verse_key: VerseKey { surah: 1, ayah: 1 },
                word_position: 2,
                start_ms: 600,
                end_ms: 1400,
            },
            AudioWordCue {
                verse_key: VerseKey { surah: 1, ayah: 1 },
                word_position: 3,
                start_ms: 1400,
                end_ms: 2300,
            },
            AudioWordCue {
                verse_key: VerseKey { surah: 1, ayah: 1 },
                word_position: 4,
                start_ms: 2300,
                end_ms: 3400,
            },
        ];

        let proj = project_page_verses(&page1, &tajweed, &cfg, NumberingSystem::Arab, &cues);
        assert_eq!(proj.page_number, 1);
        assert_eq!(proj.entries.len(), 8); // 1 header + 7 verses
        assert_eq!(proj.verses().count(), 7);

        let v1 = proj.verse(VerseKey { surah: 1, ayah: 1 }).expect("1:1");
        assert_eq!(v1.content_word_count(), 4);
        assert!(!v1.tajweed_spans.is_empty());
        assert!(!v1.allah_name_spans.is_empty()); // ٱللَّهِ
        assert_eq!(
            v1.audio_range_ms,
            Some(WordAudioTiming {
                start_ms: 0,
                end_ms: 3400
            })
        );
        assert_eq!(
            v1.ayah_medallion
                .as_ref()
                .expect("medallion")
                .localized_numeral,
            "١"
        );

        let hl = proj
            .active_highlight_at_ms(950)
            .expect("active highlight at 950ms");
        assert_eq!(hl.verse_key, VerseKey { surah: 1, ayah: 1 });
        assert_eq!(hl.qul_position, 2);
        assert_eq!(&v1.arabic_text[hl.start_byte..hl.end_byte], "ٱللَّهِ");

        // Page 604: multi-surah projection (Surahs 112, 113, 114 -> 3 headers + 15 verses)
        let page604 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
            .expect("load p.604");
        let proj604 = project_page_verses(
            &page604,
            &tajweed,
            &TajweedConfig::disabled(),
            NumberingSystem::Latn,
            &[],
        );
        let header_count = proj604
            .entries
            .iter()
            .filter(|e| matches!(e, ReadingEntry::SurahHeader { .. }))
            .count();
        assert_eq!(header_count, 3);
        assert_eq!(proj604.verses().count(), 15);
        assert!(proj604.verses().all(|v| v.tajweed_spans.is_empty()));

        // Whole-surah projection for Surah 112 (Al-Ikhlas) on page 604
        let surah112 =
            project_surah_verses(112, &[page604], &tajweed, &cfg, NumberingSystem::Arab, &[])
                .expect("project Surah 112");
        assert_eq!(surah112.surah_number, 112);
        assert!(surah112.basmala.is_some());
        assert_eq!(surah112.verses.len(), 4);

        // Verify DK <-> QUL split-word alignment on 2:181 (page 27)
        let page27 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 27)
            .expect("load p.27");
        let proj27 = project_page_verses(&page27, &tajweed, &cfg, NumberingSystem::Arab, &[]);
        if let Some(v_2_181) = proj27.verse(VerseKey {
            surah: 2,
            ayah: 181,
        }) {
            let slot3 = v_2_181.words.iter().find(|w| w.dk_position == 3);
            let slot4 = v_2_181.words.iter().find(|w| w.dk_position == 4);
            if let (Some(w3), Some(w4)) = (slot3, slot4) {
                assert_eq!(w3.qul_position, 3);
                assert_eq!(w4.qul_position, 3);
            }
        }
    }

    #[test]
    fn auto_scroll_plan_computes_monotonic_word_weighted_cadence() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
        let page3 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
            .expect("load p.3");
        let metrics = PageMetrics::for_viewport(390.0, 844.0);
        let geom3 = layout_page_geometry(&page3, 390.0, 844.0, &metrics).expect("geom p.3");

        let slow = AutoScrollPlan::build_for_page(
            &page3,
            Some(&geom3),
            &AutoScrollConfig::from_preset(AutoScrollPreset::Slow),
        );
        let fast = AutoScrollPlan::build_for_page(
            &page3,
            Some(&geom3),
            &AutoScrollConfig::from_preset(AutoScrollPreset::Fast),
        );

        assert_eq!(slow.cues.len(), 15);
        assert!(slow.total_duration_ms > fast.total_duration_ms);
        assert!(slow.total_content_words > 80);

        // Sampling across timeline produces monotonically non-decreasing scroll_y & progress
        let mut prev_y = -1.0_f32;
        for step in 0..=20 {
            let t = slow.total_duration_ms * step / 20;
            let sample = slow.sample_at_ms(t).expect("sample");
            assert!(
                sample.scroll_y >= prev_y - 1e-4,
                "scroll_y must be monotonic ({} >= {prev_y})",
                sample.scroll_y
            );
            prev_y = sample.scroll_y;
            if step < 20 {
                assert!(!sample.should_advance_page);
            } else {
                assert!(sample.should_advance_page);
            }
        }
    }
}
