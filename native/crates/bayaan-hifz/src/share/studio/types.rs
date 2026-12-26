//! Surah grouping, the planner request and the planned card.

use serde::{Deserialize, Serialize};

use super::*;
use crate::share::plan::{Rect, TextMeasure};
use crate::share::starburst::StarburstPlacement;
use crate::share::wrap::LineBreak;

// ── Multi-Surah Grouping & Dynamic-Height Studio Planner ────────────────────

/// One input verse supplied to [`plan_studio_share_card`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StudioVerseEntry {
    pub surah_number: u16,
    pub verse_key: String,
    /// Already resolved for the card's active rewayah.
    pub text: String,
    /// Rewayah-specific Basmallah opening for `surah_number` (ignored for Surahs 1 & 9).
    pub basmallah_text: Option<String>,
}

/// Sequential group of verses sharing one `surah_number` (`buildShareCardParagraphs.ts::groupBySurah`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StudioSurahGroup {
    pub surah_number: u16,
    pub verse_keys: Vec<String>,
    pub verse_texts: Vec<String>,
    pub basmallah_text: Option<String>,
}

/// Groups consecutive verses by surah number, preserving order (`groupBySurah`).
pub fn group_verses_by_surah(entries: &[StudioVerseEntry]) -> Vec<StudioSurahGroup> {
    let mut groups: Vec<StudioSurahGroup> = Vec::new();
    for entry in entries {
        let same_surah = groups
            .last()
            .is_some_and(|g| g.surah_number == entry.surah_number);
        if !same_surah {
            groups.push(StudioSurahGroup {
                surah_number: entry.surah_number,
                verse_keys: Vec::new(),
                verse_texts: Vec::new(),
                basmallah_text: entry.basmallah_text.clone(),
            });
        }
        if let Some(group) = groups.last_mut() {
            group.verse_keys.push(entry.verse_key.clone());
            if !entry.text.is_empty() {
                group.verse_texts.push(entry.text.clone());
            }
            if group.basmallah_text.is_none() && entry.basmallah_text.is_some() {
                group.basmallah_text = entry.basmallah_text.clone();
            }
        }
    }
    groups
}

/// Host font measurements fed into [`plan_studio_share_card`].
///
/// Any zero/omitted measurement falls back to deterministic typography-proportioned metrics so
/// pure-Rust layout tests and hosts without an extra pre-measure pass still produce accurate geometry.
#[derive(Debug, Clone, PartialEq, Default)]
pub struct StudioHostMetrics {
    /// Width of `U+E000` (`QuranCommon`) measured at `MEASURE_REF_SIZE` (`100 px`).
    /// When `<= 0`, falls back to `divider_font_size = verse_font_size * 1.8`.
    pub divider_glyph_width_at_100: f32,
    /// Measured height of the divider paragraph at `divider_font_size` (0 = fallback estimate).
    pub divider_height: f32,
    /// Measured height of the `SurahNameQCF` paragraph at `name_font_size` (0 = fallback estimate).
    pub name_height: f32,
    /// Optional per-surah-section measured Basmallah heights (indexed by grouped section).
    pub section_basmallah_heights: Vec<f32>,
    /// Optional per-surah-section measured verse paragraph heights (indexed by grouped section).
    pub section_verse_heights: Vec<f32>,
    /// Optional per-surah-section word widths measured at `100 px` for deterministic Rust line wrap.
    pub section_verse_measures: Vec<TextMeasure>,
    /// Measured height of the non-Hafs rewayah disclosure label (0 = fallback estimate).
    pub rewayah_label_height: f32,
    /// Measured width of the watermark text at `watermark_font_size` (0 = fallback estimate).
    pub watermark_text_width: f32,
    /// Measured height of the watermark text at `watermark_font_size` (0 = fallback estimate).
    pub watermark_text_height: f32,
}

/// Complete request for [`plan_studio_share_card`].
#[derive(Debug, Clone, PartialEq)]
pub struct StudioShareCardRequest {
    pub verses: Vec<StudioVerseEntry>,
    /// Target canvas width in px/pt (`<= 0` defaults to `1080.0`).
    pub canvas_width: f32,
    /// Strictly follows app `isDarkMode` (2 themes: `#f4f3ec` light / `#050b10` dark).
    pub is_dark_mode: bool,
    pub show_watermark: bool,
    pub show_basmallah: bool,
    /// Canonical rewayah slug (e.g. `"hafs"`, `"warsh"`, `"qalun"`).
    pub rewayah_slug: String,
    /// Localized short label for non-Hafs disclosure (e.g. `"Warsh"`).
    pub rewayah_short_label: Option<String>,
    /// Localized watermark label (default `"made with Bayaan"` when empty).
    pub watermark_text: String,
    pub metrics: StudioHostMetrics,
}

/// Planned Basmallah block inside one [`StudioSurahSectionPlan`].
#[derive(Debug, Clone, PartialEq)]
pub struct StudioBasmallahPlan {
    pub text: String,
    pub font_size: f32,
    /// Always `true` — host applies OpenType feature `basm = 1`.
    pub opentype_basm_feature: bool,
    pub rect: Rect,
}

/// One surah section inside [`StudioShareCardPlan`].
#[derive(Debug, Clone, PartialEq)]
pub struct StudioSurahSectionPlan {
    pub surah_number: u16,
    pub verse_keys: Vec<String>,
    pub divider_char: String,
    pub divider_font_size: f32,
    pub divider_rect: Rect,
    pub qcf_surah_char: String,
    pub name_font_size: f32,
    pub name_rect: Rect,
    /// Always `true` — `SurahNameQCF` hardcoded black SVG glyphs must be recolored via `SrcIn`.
    pub name_recolor_src_in: bool,
    pub basmallah: Option<StudioBasmallahPlan>,
    pub verse_text: String,
    pub verse_runs: Vec<StudioVerseTextRun>,
    pub verse_font_size: f32,
    pub verse_line_height: f32,
    pub verse_rect: Rect,
    pub verse_lines: Vec<LineBreak>,
}

/// Planned non-Hafs rewayah disclosure label directly above the watermark.
#[derive(Debug, Clone, PartialEq)]
pub struct StudioRewayahLabelPlan {
    pub text: String,
    pub font_size: f32,
    pub rect: Rect,
}

/// Planned centered starburst + `"made with Bayaan"` watermark block.
#[derive(Debug, Clone, PartialEq)]
pub struct StudioWatermarkPlan {
    pub icon: StarburstPlacement,
    pub text: String,
    pub text_font_size: f32,
    pub text_rect: Rect,
    pub block_height: f32,
    pub gap: f32,
}

/// Complete dynamic-height Share Card Studio layout matching `ShareCardPreview.tsx` 1:1.
#[derive(Debug, Clone, PartialEq)]
pub struct StudioShareCardPlan {
    pub width: f32,
    pub total_height: f32,
    pub padding: f32,
    pub content_width: f32,
    pub scale: f32,
    pub is_dark_mode: bool,
    pub colors: StudioCardColors,
    pub sections: Vec<StudioSurahSectionPlan>,
    pub rewayah_label: Option<StudioRewayahLabelPlan>,
    pub watermark: Option<StudioWatermarkPlan>,
}
