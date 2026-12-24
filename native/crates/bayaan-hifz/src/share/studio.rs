//! Authoritative `origin/develop` Share Card Studio layout planner & app-wide URL/text sharing.
//!
//! Pure data in / pure data out (`#![forbid(unsafe_code)]`, `#![deny(clippy::unwrap_used)]`,
//! zero platform dependencies, Android & iOS portable).
//!
//! Implements 1:1 parity with `Bayaan/components/share/shareCardConstants.ts`,
//! `buildShareCardParagraphs.ts`, `ShareCardPreview.tsx`, `ShareContent.tsx`, and
//! `utils/shareUtils.ts`:
//! - Fixed `1080 px` export canvas width (`padding = 60`, `contentWidth = 960`), scalable to
//!   any visible preview width while preserving exact proportions (`scale = contentWidth / 960`).
//! - Dynamic vertical height (NO fixed aspect-ratio selector and NO shrinking verse auto-fit).
//! - Strictly 2 themes matching app `isDarkMode`:
//!   - Light: `#f4f3ec` background, `#06151C` text, `#052c39` secondary/divider
//!   - Dark: `#050b10` background, `#e8e8e8` text, `#B0B0B0` secondary/divider
//!   - Zero custom theme picker and zero backdrop starburst.
//! - Multi-surah sequential grouping (`group_verses_by_surah`) with `QuranCommon` (`U+E000`)
//!   ornamental divider + `SurahNameQCF` calligraphy glyph (`dividerFontSize * 0.4`, SrcIn recolor).
//! - Rewayah-aware Basmallah (excluded for Surahs 1 & 9, OpenType `basm = 1`, ratio `0.85`).
//! - DigitalKhatt verse marker deduplication (`U+06DD`) & ayah-adjacent space widening
//!   (`100 * (verseFontSize / 1000)`).
//! - Centered non-Hafs rewayah disclosure label directly above the centered starburst watermark.
//! - App-wide `https://app.thebayaan.com` URL builders and Share-as-Text citation formatters.

use serde::{Deserialize, Serialize};

use super::plan::{MEASURE_REF_SIZE, Rect, TextMeasure};
use super::starburst::{StarburstPlacement, starburst_in_box};
use super::theme::{CLASSIC_DARK_BACKGROUND, CLASSIC_LIGHT_BACKGROUND, ThemeMode};
use super::wrap::{LineBreak, wrap_scaled};

// ── Production Constants (`shareCardConstants.ts`) ──────────────────────────

pub const STUDIO_CARD_WIDTH: f32 = 1080.0;
pub const STUDIO_CARD_PADDING: f32 = 60.0;
pub const STUDIO_CARD_CONTENT_WIDTH: f32 = STUDIO_CARD_WIDTH - STUDIO_CARD_PADDING * 2.0;

pub const STUDIO_VERSE_FONT_SIZE: f32 = 48.0;
pub const STUDIO_WATERMARK_FONT_SIZE: f32 = 22.0;
pub const STUDIO_WATERMARK_ICON_SIZE: f32 = 28.0;
pub const STUDIO_WATERMARK_GAP: f32 = 8.0;
pub const STUDIO_VERSE_LINE_HEIGHT: f32 = 1.8;

pub const STUDIO_HEADER_NAME_RATIO: f32 = 0.4;

pub const STUDIO_TOP_PADDING: f32 = 50.0;
pub const STUDIO_HEADER_BOTTOM_GAP: f32 = 40.0;
pub const STUDIO_VERSE_BOTTOM_GAP: f32 = 30.0;
pub const STUDIO_BOTTOM_PADDING: f32 = 40.0;
pub const STUDIO_SURAH_GAP: f32 = 30.0;

pub const STUDIO_BASMALLAH_FONT_RATIO: f32 = 0.85;
pub const STUDIO_BASMALLAH_BOTTOM_GAP: f32 = 12.0;

/// DigitalKhatt reference font/space coordinates (`buildShareCardParagraphs.ts:48-49`).
pub const STUDIO_DK_FONT_UNIT: f32 = 1000.0;
pub const STUDIO_DK_SPACE_UNIT: f32 = 100.0;

/// Ornamental Surah divider glyph (`U+E000`) inside `quran-common.ttf`.
pub const STUDIO_DIVIDER_CHAR: char = '\u{E000}';

/// Canonical web share base URL (`config/branding.js::shareBaseUrl`).
pub const SHARE_BASE_URL: &str = "https://app.thebayaan.com";

/// Exact `QCF_FullSurah_HD_COLOR` codepoints for Surahs 1–114 inside `surah-name-qcf.ttf`
/// (verified 1:1 against `constants/surahNameGlyphs.ts` and `bayaan-mushaf::decorations`).
pub const STUDIO_QCF_SURAH_CODEPOINTS: [u32; 114] = [
    // Surahs 1–21: FC45–FC64
    0xFC45, 0xFC46, 0xFC47, 0xFC4A, 0xFC4B, 0xFC4E, 0xFC4F, 0xFC51, 0xFC52, 0xFC53, 0xFC55, 0xFC56,
    0xFC58, 0xFC5A, 0xFC5B, 0xFC5C, 0xFC5D, 0xFC5E, 0xFC61, 0xFC62, 0xFC64,
    // Surahs 22–114: FB51–FBEB
    0xFB51, 0xFB52, 0xFB54, 0xFB55, 0xFB57, 0xFB58, 0xFB5A, 0xFB5B, 0xFB5D, 0xFB5E, 0xFB60, 0xFB61,
    0xFB63, 0xFB64, 0xFB66, 0xFB67, 0xFB69, 0xFB6A, 0xFB6C, 0xFB6D, 0xFB6F, 0xFB70, 0xFB72, 0xFB73,
    0xFB75, 0xFB76, 0xFB78, 0xFB79, 0xFB7B, 0xFB7C, 0xFB7E, 0xFB7F, 0xFB81, 0xFB82, 0xFB84, 0xFB85,
    0xFB87, 0xFB88, 0xFB8A, 0xFB8B, 0xFB8D, 0xFB8E, 0xFB90, 0xFB91, 0xFB93, 0xFB94, 0xFB96, 0xFB97,
    0xFB99, 0xFB9A, 0xFB9C, 0xFB9D, 0xFB9F, 0xFBA0, 0xFBA2, 0xFBA3, 0xFBA5, 0xFBA6, 0xFBA8, 0xFBA9,
    0xFBAB, 0xFBAC, 0xFBAE, 0xFBAF, 0xFBB1, 0xFBB2, 0xFBB4, 0xFBB5, 0xFBB7, 0xFBB8, 0xFBBA, 0xFBBB,
    0xFBBD, 0xFBBE, 0xFBC0, 0xFBC1, 0xFBD3, 0xFBD4, 0xFBD6, 0xFBD7, 0xFBD9, 0xFBDA, 0xFBDC, 0xFBDD,
    0xFBDF, 0xFBE0, 0xFBE2, 0xFBE3, 0xFBE5, 0xFBE6, 0xFBE8, 0xFBE9, 0xFBEB,
];

/// Returns the `SurahNameQCF` glyph character for `surah_number` (`1..=114`).
pub fn studio_qcf_surah_char(surah_number: u16) -> Option<char> {
    let idx = usize::from(surah_number.checked_sub(1)?);
    let cp = *STUDIO_QCF_SURAH_CODEPOINTS.get(idx)?;
    char::from_u32(cp)
}

// ── 2-Theme Palette (`LIGHT_COLORS` / `DARK_COLORS`) ────────────────────────

/// Strictly 2-theme color tokens for Share Card Studio (`shareCardConstants.ts:30-49`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct StudioCardColors {
    pub mode: ThemeMode,
    pub is_dark_mode: bool,
    pub background: u32,
    pub text: u32,
    pub secondary: u32,
    pub divider: u32,
    pub background_hex: String,
    pub text_hex: String,
    pub secondary_hex: String,
    pub divider_hex: String,
}

/// Returns exact Light (`#f4f3ec`) or Dark (`#050b10`) Share Card Studio colors.
pub fn studio_card_colors(is_dark_mode: bool) -> StudioCardColors {
    if is_dark_mode {
        StudioCardColors {
            mode: ThemeMode::Dark,
            is_dark_mode: true,
            background: CLASSIC_DARK_BACKGROUND,
            text: 0xFFE8_E8E8,
            secondary: 0xFFB0_B0B0,
            divider: 0xFFB0_B0B0,
            background_hex: "#050b10".to_owned(),
            text_hex: "#e8e8e8".to_owned(),
            secondary_hex: "#B0B0B0".to_owned(),
            divider_hex: "#B0B0B0".to_owned(),
        }
    } else {
        StudioCardColors {
            mode: ThemeMode::Light,
            is_dark_mode: false,
            background: CLASSIC_LIGHT_BACKGROUND,
            text: 0xFF06_151C,
            secondary: 0xFF05_2C39,
            divider: 0xFF05_2C39,
            background_hex: "#f4f3ec".to_owned(),
            text_hex: "#06151C".to_owned(),
            secondary_hex: "#052c39".to_owned(),
            divider_hex: "#052c39".to_owned(),
        }
    }
}

// ── Verse Marker Deduplication & Space Widening ─────────────────────────────

fn is_arabic_indic_digit(ch: char) -> bool {
    ('\u{0660}'..='\u{0669}').contains(&ch)
}

/// Prepends `U+06DD` (Arabic End of Ayah) before trailing Arabic-Indic digits `[\u0660-\u0669]+`
/// ONLY if not already preceded by `U+06DD` (matching `buildShareCardParagraphs.ts:125-133`).
pub fn studio_add_verse_marker(text: &str) -> String {
    let mut digit_start_byte = text.len();
    for (idx, ch) in text.char_indices().rev() {
        if is_arabic_indic_digit(ch) {
            digit_start_byte = idx;
        } else {
            break;
        }
    }
    if digit_start_byte == text.len() {
        return text.to_owned();
    }
    let prefix = &text[..digit_start_byte];
    let trimmed_prefix = prefix.trim_end();
    if trimmed_prefix.ends_with('\u{06DD}') {
        return text.to_owned();
    }
    let mut out = String::with_capacity(text.len() + 3);
    out.push_str(prefix);
    out.push('\u{06DD}');
    out.push_str(&text[digit_start_byte..]);
    out
}

/// Styled text run emitted for DigitalKhatt verse rendering with exact ayah-adjacent space widening.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct StudioVerseTextRun {
    pub text: String,
    pub letter_spacing: f32,
    pub is_ayah_space: bool,
}

/// Splits a joined verse string into runs applying `100 * (verse_font_size / 1000)` letter spacing
/// to spaces adjacent to Arabic-Indic digits (`0x0660..=0x0669`) or `U+06DD`, and `0.0` to all
/// other text/spaces (`buildShareCardParagraphs.ts:252-285`).
pub fn studio_build_verse_runs(joined_text: &str, verse_font_size: f32) -> Vec<StudioVerseTextRun> {
    if joined_text.is_empty() {
        return Vec::new();
    }
    let chars: Vec<char> = joined_text.chars().collect();
    let aya_spacing = STUDIO_DK_SPACE_UNIT * (sane(verse_font_size) / STUDIO_DK_FONT_UNIT);
    let mut runs: Vec<StudioVerseTextRun> = Vec::new();
    let mut buf = String::new();

    for (i, &ch) in chars.iter().enumerate() {
        if ch == ' ' {
            let prev = if i > 0 { Some(chars[i - 1]) } else { None };
            let next = chars.get(i + 1).copied();
            let is_ayah_space = prev.is_some_and(is_arabic_indic_digit) || next == Some('\u{06DD}');
            if is_ayah_space {
                if !buf.is_empty() {
                    runs.push(StudioVerseTextRun {
                        text: std::mem::take(&mut buf),
                        letter_spacing: 0.0,
                        is_ayah_space: false,
                    });
                }
                runs.push(StudioVerseTextRun {
                    text: " ".to_owned(),
                    letter_spacing: aya_spacing,
                    is_ayah_space: true,
                });
                continue;
            }
        }
        buf.push(ch);
    }
    if !buf.is_empty() {
        runs.push(StudioVerseTextRun {
            text: buf,
            letter_spacing: 0.0,
            is_ayah_space: false,
        });
    }
    runs
}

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

fn sane(v: f32) -> f32 {
    if v.is_finite() && v > 0.0 { v } else { 0.0 }
}

/// Computes the deterministic `origin/develop` dynamic-height Share Card Studio layout.
pub fn plan_studio_share_card(req: &StudioShareCardRequest) -> StudioShareCardPlan {
    let width = if req.canvas_width.is_finite() && req.canvas_width > 0.0 {
        req.canvas_width
    } else {
        STUDIO_CARD_WIDTH
    };
    let padding = (STUDIO_CARD_PADDING / STUDIO_CARD_WIDTH) * width;
    let content_width = (width - padding * 2.0).max(0.0);
    let scale = content_width / STUDIO_CARD_CONTENT_WIDTH;

    let colors = studio_card_colors(req.is_dark_mode);
    let verse_font_size = STUDIO_VERSE_FONT_SIZE * scale;
    let verse_line_height = verse_font_size * STUDIO_VERSE_LINE_HEIGHT;
    let watermark_font_size = STUDIO_WATERMARK_FONT_SIZE * scale;
    let top_padding = STUDIO_TOP_PADDING * scale;
    let header_bottom_gap = STUDIO_HEADER_BOTTOM_GAP * scale;
    let verse_bottom_gap = STUDIO_VERSE_BOTTOM_GAP * scale;
    let bottom_padding = STUDIO_BOTTOM_PADDING * scale;
    let surah_gap = STUDIO_SURAH_GAP * scale;
    let basmallah_bottom_gap = STUDIO_BASMALLAH_BOTTOM_GAP * scale;

    let divider_glyph_w = sane(req.metrics.divider_glyph_width_at_100);
    let divider_font_size = if divider_glyph_w > 0.0 {
        (content_width / divider_glyph_w) * MEASURE_REF_SIZE
    } else {
        verse_font_size * 1.8
    };
    let name_font_size = divider_font_size * STUDIO_HEADER_NAME_RATIO;
    let divider_height = {
        let m = sane(req.metrics.divider_height);
        if m > 0.0 { m } else { divider_font_size }
    };
    let name_height = {
        let m = sane(req.metrics.name_height);
        if m > 0.0 { m } else { name_font_size }
    };

    let groups = group_verses_by_surah(&req.verses);
    let mut y = padding + top_padding;
    let mut sections = Vec::with_capacity(groups.len());

    for (idx, group) in groups.into_iter().enumerate() {
        if idx > 0 {
            y += surah_gap;
        }

        let divider_rect = Rect {
            x: padding,
            y,
            width: content_width,
            height: divider_height,
        };
        let name_y = y + (divider_height - name_height) / 2.0;
        let name_rect = Rect {
            x: padding,
            y: name_y,
            width: content_width,
            height: name_height,
        };
        y += divider_height + header_bottom_gap;

        let skip_basmallah = group.surah_number == 1 || group.surah_number == 9;
        let basmallah = if req.show_basmallah && !skip_basmallah {
            group
                .basmallah_text
                .as_deref()
                .map(str::trim)
                .filter(|t| !t.is_empty())
                .map(|basm_text| {
                    let basmallah_font_size = verse_font_size * STUDIO_BASMALLAH_FONT_RATIO;
                    let measured_h = req
                        .metrics
                        .section_basmallah_heights
                        .get(idx)
                        .copied()
                        .map(sane)
                        .unwrap_or(0.0);
                    let basm_h = if measured_h > 0.0 {
                        measured_h
                    } else {
                        basmallah_font_size * STUDIO_VERSE_LINE_HEIGHT
                    };
                    let rect = Rect {
                        x: padding,
                        y,
                        width: content_width,
                        height: basm_h,
                    };
                    y += basm_h + basmallah_bottom_gap;
                    StudioBasmallahPlan {
                        text: basm_text.to_owned(),
                        font_size: basmallah_font_size,
                        opentype_basm_feature: true,
                        rect,
                    }
                })
        } else {
            None
        };

        let verse_text = group
            .verse_texts
            .iter()
            .map(|t| studio_add_verse_marker(t))
            .collect::<Vec<_>>()
            .join(" ");
        let verse_runs = studio_build_verse_runs(&verse_text, verse_font_size);

        let verse_lines = req
            .metrics
            .section_verse_measures
            .get(idx)
            .filter(|m| !m.word_widths.is_empty())
            .map(|m| {
                wrap_scaled(
                    &m.word_widths,
                    m.space_width,
                    verse_font_size / MEASURE_REF_SIZE,
                    content_width,
                )
            })
            .unwrap_or_default();

        let measured_verse_h = req
            .metrics
            .section_verse_heights
            .get(idx)
            .copied()
            .map(sane)
            .unwrap_or(0.0);
        let verse_height = if measured_verse_h > 0.0 {
            measured_verse_h
        } else if !verse_lines.is_empty() {
            verse_lines.len() as f32 * verse_line_height
        } else if !verse_text.is_empty() {
            verse_line_height
        } else {
            0.0
        };

        let verse_rect = Rect {
            x: padding,
            y,
            width: content_width,
            height: verse_height,
        };
        y += verse_height + verse_bottom_gap;

        let qcf_surah_char = studio_qcf_surah_char(group.surah_number)
            .map(|ch| ch.to_string())
            .unwrap_or_default();

        sections.push(StudioSurahSectionPlan {
            surah_number: group.surah_number,
            verse_keys: group.verse_keys,
            divider_char: STUDIO_DIVIDER_CHAR.to_string(),
            divider_font_size,
            divider_rect,
            qcf_surah_char,
            name_font_size,
            name_rect,
            name_recolor_src_in: true,
            basmallah,
            verse_text,
            verse_runs,
            verse_font_size,
            verse_line_height,
            verse_rect,
            verse_lines,
        });
    }

    // Non-Hafs rewayah disclosure label directly above watermark.
    let rewayah_slug_norm = req.rewayah_slug.trim().to_ascii_lowercase();
    let rewayah_label = if !rewayah_slug_norm.is_empty() && rewayah_slug_norm != "hafs" {
        let label_text = req
            .rewayah_short_label
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or(req.rewayah_slug.trim())
            .to_owned();
        let label_h = {
            let m = sane(req.metrics.rewayah_label_height);
            if m > 0.0 {
                m
            } else {
                watermark_font_size * 1.3
            }
        };
        let rect = Rect {
            x: padding,
            y,
            width: content_width,
            height: label_h,
        };
        y += label_h;
        Some(StudioRewayahLabelPlan {
            text: label_text,
            font_size: watermark_font_size,
            rect,
        })
    } else {
        None
    };

    // Centered starburst + "made with Bayaan" watermark.
    let watermark = if req.show_watermark {
        let wm_text = {
            let t = req.watermark_text.trim();
            if t.is_empty() {
                "made with Bayaan".to_owned()
            } else {
                t.to_owned()
            }
        };
        let icon_size = STUDIO_WATERMARK_ICON_SIZE * scale;
        let gap = STUDIO_WATERMARK_GAP * scale;
        let text_w = {
            let m = sane(req.metrics.watermark_text_width);
            if m > 0.0 {
                m
            } else {
                wm_text.chars().count() as f32 * watermark_font_size * 0.52
            }
        };
        let text_h = {
            let m = sane(req.metrics.watermark_text_height);
            if m > 0.0 {
                m
            } else {
                watermark_font_size * 1.3
            }
        };
        let block_height = icon_size.max(text_h);
        let total_wm_width = icon_size + gap + text_w;
        let wm_start_x = padding + (content_width - total_wm_width) / 2.0;
        let icon_y = y + (block_height - icon_size) / 2.0;
        let icon = starburst_in_box(wm_start_x, icon_y, icon_size);
        let text_rect = Rect {
            x: wm_start_x + icon_size + gap,
            y: y + (block_height - text_h) / 2.0,
            width: text_w,
            height: text_h,
        };
        y += block_height;
        Some(StudioWatermarkPlan {
            icon,
            text: wm_text,
            text_font_size: watermark_font_size,
            text_rect,
            block_height,
            gap,
        })
    } else {
        None
    };

    y += bottom_padding;
    let total_height = y + padding;

    StudioShareCardPlan {
        width,
        total_height,
        padding,
        content_width,
        scale,
        is_dark_mode: req.is_dark_mode,
        colors,
        sections,
        rewayah_label,
        watermark,
    }
}

// ── App-Wide URL Sharing & Share-as-Text Builders (`shareUtils.ts`) ─────────

/// Analytics content category inferred from a Bayaan share URL (`inferShareContentType`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum ShareUrlContentType {
    Verse,
    Surah,
    Mushaf,
    Reciter,
    Adhkar,
}

/// `https://app.thebayaan.com/reciter/{slug}`
pub fn reciter_share_url(slug: &str) -> String {
    format!("{SHARE_BASE_URL}/reciter/{}", slug.trim())
}

/// `https://app.thebayaan.com/reciter/{slug}/{surahNum}[?rewayah={id}][&t={sec}]`
pub fn recitation_share_url(
    reciter_slug: &str,
    surah_num: u16,
    rewayah_id: Option<&str>,
    timestamp_sec: Option<u64>,
) -> String {
    let mut params: Vec<String> = Vec::new();
    if let Some(rw) = rewayah_id.map(str::trim).filter(|s| !s.is_empty()) {
        params.push(format!("rewayah={rw}"));
    }
    if let Some(t) = timestamp_sec.filter(|&secs| secs > 0) {
        params.push(format!("t={t}"));
    }
    let slug = reciter_slug.trim();
    if params.is_empty() {
        format!("{SHARE_BASE_URL}/reciter/{slug}/{surah_num}")
    } else {
        format!(
            "{SHARE_BASE_URL}/reciter/{slug}/{surah_num}?{}",
            params.join("&")
        )
    }
}

/// `https://app.thebayaan.com/quran/{surah}[?v={ayah}]`
pub fn surah_share_url(surah: u16, ayah: Option<u16>) -> String {
    match ayah.filter(|&a| a > 0) {
        Some(a) => format!("{SHARE_BASE_URL}/quran/{surah}?v={a}"),
        None => format!("{SHARE_BASE_URL}/quran/{surah}"),
    }
}

/// `https://app.thebayaan.com/quran/{surah}/{ayah}[?theme=light][&rewayah={nonHafs}]`
pub fn verse_share_url(
    surah: u16,
    ayah: u16,
    is_light_theme: bool,
    rewayah: Option<&str>,
) -> String {
    let mut params: Vec<String> = Vec::new();
    if is_light_theme {
        params.push("theme=light".to_owned());
    }
    if let Some(rw) = rewayah
        .map(str::trim)
        .filter(|s| !s.is_empty() && !s.eq_ignore_ascii_case("hafs"))
    {
        params.push(format!("rewayah={rw}"));
    }
    if params.is_empty() {
        format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}")
    } else {
        format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}?{}", params.join("&"))
    }
}

/// Parses a Hafs storage anchor `"S:A"` or `"S:A:W"` and builds the canonical verse share URL,
/// appending `&word=W` ONLY when `W > 1` and `rewayah` is non-Hafs (`shareUtils.ts:77-87`).
pub fn anchor_share_url(
    anchor_key: &str,
    is_light_theme: bool,
    rewayah: Option<&str>,
) -> Option<String> {
    let parts: Vec<&str> = anchor_key.trim().split(':').collect();
    if parts.len() != 2 && parts.len() != 3 {
        return None;
    }
    let surah: u16 = parts[0].parse().ok()?;
    let ayah: u16 = parts[1].parse().ok()?;
    let word: u16 = if parts.len() == 3 {
        parts[2].parse().ok()?
    } else {
        1
    };
    if surah == 0 || surah > 114 || ayah == 0 || word == 0 {
        return None;
    }
    let url = verse_share_url(surah, ayah, is_light_theme, rewayah);
    let is_non_hafs = rewayah
        .map(str::trim)
        .is_some_and(|r| !r.is_empty() && !r.eq_ignore_ascii_case("hafs"));
    if word == 1 || !is_non_hafs {
        return Some(url);
    }
    let sep = if url.contains('?') { '&' } else { '?' };
    Some(format!("{url}{sep}word={word}"))
}

/// `https://app.thebayaan.com/mushaf/{page}[?theme=light]`
pub fn mushaf_share_url(page: u16, is_light_theme: bool) -> String {
    if is_light_theme {
        format!("{SHARE_BASE_URL}/mushaf/{page}?theme=light")
    } else {
        format!("{SHARE_BASE_URL}/mushaf/{page}")
    }
}

/// `https://app.thebayaan.com/adhkar/{superId}`
pub fn adhkar_share_url(super_id: &str) -> String {
    format!("{SHARE_BASE_URL}/adhkar/{}", super_id.trim())
}

/// `https://app.thebayaan.com/adhkar/{superId}/{dhikrId}`
pub fn dhikr_share_url(super_id: &str, dhikr_id: &str) -> String {
    format!(
        "{SHARE_BASE_URL}/adhkar/{}/{}",
        super_id.trim(),
        dhikr_id.trim()
    )
}

/// Infers analytics content type from a share URL (`shareUtils.ts:104-112`).
pub fn infer_share_content_type(url: &str) -> ShareUrlContentType {
    let path = url.split('?').next().unwrap_or(url);
    if let Some(rest) = path.split("/quran/").nth(1) {
        let mut segs = rest.split('/').filter(|s| !s.is_empty());
        if let Some(s) = segs.next()
            && s.chars().all(|c| c.is_ascii_digit())
        {
            if let Some(a) = segs.next()
                && a.chars().all(|c| c.is_ascii_digit())
            {
                return ShareUrlContentType::Verse;
            }
            return ShareUrlContentType::Surah;
        }
    }
    if path.contains("/mushaf/") {
        return ShareUrlContentType::Mushaf;
    }
    if path.contains("/adhkar/") {
        return ShareUrlContentType::Adhkar;
    }
    ShareUrlContentType::Reciter
}

/// Extracts surah number from `/quran/{surah}` or `/reciter/{slug}/{surah}` (`shareUtils.ts:114-118`).
pub fn extract_surah_id_from_url(url: &str) -> Option<u16> {
    let path = url.split('?').next().unwrap_or(url);
    if let Some(rest) = path.split("/quran/").nth(1)
        && let Some(seg) = rest.split('/').next()
        && let Ok(n) = seg.parse::<u16>()
        && (1..=114).contains(&n)
    {
        return Some(n);
    }
    if let Some(rest) = path.split("/reciter/").nth(1) {
        let mut segs = rest.split('/').filter(|s| !s.is_empty());
        let _slug = segs.next()?;
        if let Some(seg) = segs.next()
            && let Ok(n) = seg.parse::<u16>()
            && (1..=114).contains(&n)
        {
            return Some(n);
        }
    }
    None
}

/// Formats `"Quran {ref}"` (Hafs) or `"Quran {ref} · {rewayah}"` (non-Hafs) matching
/// `ShareContent.tsx:219-273` (`sheets:share.reference` / `referenceWithRewayah`).
pub fn format_quran_text_citation(
    verse_ref: &str,
    rewayah_slug: Option<&str>,
    rewayah_short_label: Option<&str>,
) -> String {
    let trimmed_ref = verse_ref.trim();
    let is_non_hafs = rewayah_slug
        .map(str::trim)
        .is_some_and(|s| !s.is_empty() && !s.eq_ignore_ascii_case("hafs"));
    if is_non_hafs {
        let label = rewayah_short_label
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .or_else(|| rewayah_slug.map(str::trim).filter(|s| !s.is_empty()))
            .unwrap_or("Hafs");
        format!("Quran {trimmed_ref} \u{00B7} {label}")
    } else {
        format!("Quran {trimmed_ref}")
    }
}

/// Joins consecutive verse texts (`rewayahVerseText.ts` `joinVerseTexts`). A line break follows a
/// verse that ends with its number. Without one, the rewayah reads on into the next Hafs verse, so
/// the text continues on the same line.
pub fn join_verse_texts(verse_texts: &[String]) -> String {
    let mut out = String::new();
    for text in verse_texts.iter().map(|t| t.trim()) {
        if text.is_empty() {
            continue;
        }
        if let Some(last) = out.chars().next_back() {
            out.push(if is_arabic_indic_digit(last) {
                '\n'
            } else {
                ' '
            });
        }
        out.push_str(text);
    }
    out
}

/// Formats the complete Share-as-Text payload (`ShareContent.tsx:219-273`):
/// `[joined_verses, translation?, "-- " + citation].join("\n\n")`.
pub fn format_share_as_text_message(
    verse_texts: &[String],
    translation: Option<&str>,
    verse_ref: &str,
    rewayah_slug: Option<&str>,
    rewayah_short_label: Option<&str>,
) -> String {
    let mut parts: Vec<String> = Vec::with_capacity(3);
    let joined_verses = join_verse_texts(verse_texts);
    if !joined_verses.is_empty() {
        parts.push(joined_verses);
    }
    if let Some(tr) = translation.map(str::trim).filter(|s| !s.is_empty()) {
        parts.push(tr.to_owned());
    }
    let citation = format_quran_text_citation(verse_ref, rewayah_slug, rewayah_short_label);
    parts.push(format!("-- {citation}"));
    parts.join("\n\n")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn studio_two_themes_exact_tokens() {
        let light = studio_card_colors(false);
        assert_eq!(light.background, 0xFFF4_F3EC);
        assert_eq!(light.background_hex, "#f4f3ec");
        assert_eq!(light.text, 0xFF06_151C);
        assert_eq!(light.secondary, 0xFF05_2C39);
        assert_eq!(light.divider, 0xFF05_2C39);

        let dark = studio_card_colors(true);
        assert_eq!(dark.background, 0xFF05_0B10);
        assert_eq!(dark.background_hex, "#050b10");
        assert_eq!(dark.text, 0xFFE8_E8E8);
        assert_eq!(dark.secondary, 0xFFB0_B0B0);
        assert_eq!(dark.divider, 0xFFB0_B0B0);
    }

    #[test]
    fn qcf_surah_codepoints_bounds_and_extremes() {
        assert_eq!(studio_qcf_surah_char(0), None);
        assert_eq!(studio_qcf_surah_char(1), char::from_u32(0xFC45));
        assert_eq!(studio_qcf_surah_char(22), char::from_u32(0xFB51));
        assert_eq!(studio_qcf_surah_char(114), char::from_u32(0xFBEB));
        assert_eq!(studio_qcf_surah_char(115), None);
    }

    #[test]
    fn add_verse_marker_deduplicates_u06dd() {
        assert_eq!(studio_add_verse_marker("الرحيم ١"), "الرحيم \u{06DD}١");
        assert_eq!(
            studio_add_verse_marker("الرحيم \u{06DD}١"),
            "الرحيم \u{06DD}١"
        );
        assert_eq!(
            studio_add_verse_marker("الرحيم \u{06DD} ٢٥٥"),
            "الرحيم \u{06DD} ٢٥٥"
        );
        assert_eq!(studio_add_verse_marker("الرحيم"), "الرحيم");
    }

    #[test]
    fn verse_runs_widen_only_ayah_adjacent_spaces() {
        let joined = "بِسْمِ ٱللَّهِ \u{06DD}١ ٱلْحَمْدُ";
        let runs = studio_build_verse_runs(joined, 48.0);
        let expected_spacing = 100.0 * (48.0 / 1000.0);
        let ayah_spaces: Vec<&StudioVerseTextRun> =
            runs.iter().filter(|r| r.is_ayah_space).collect();
        assert_eq!(ayah_spaces.len(), 2);
        for sp in ayah_spaces {
            assert_eq!(sp.text, " ");
            assert!((sp.letter_spacing - expected_spacing).abs() < 1e-5);
        }
        let reconstructed: String = runs.iter().map(|r| r.text.as_str()).collect();
        assert_eq!(reconstructed, joined);
    }

    #[test]
    fn dynamic_height_multi_surah_basmallah_and_non_hafs_disclosure() {
        let req = StudioShareCardRequest {
            verses: vec![
                StudioVerseEntry {
                    surah_number: 1,
                    verse_key: "1:1".into(),
                    text: "بِسْمِ ٱللَّهِ ١".into(),
                    basmallah_text: Some("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ".into()),
                },
                StudioVerseEntry {
                    surah_number: 2,
                    verse_key: "2:1".into(),
                    text: "الم ١".into(),
                    basmallah_text: Some("بِسْمِ ٱللَّهِ ٱلرَّحْمَـٰنِ ٱلرَّحِيمِ".into()),
                },
                StudioVerseEntry {
                    surah_number: 9,
                    verse_key: "9:1".into(),
                    text: "بَرَآءَةٌ ١".into(),
                    basmallah_text: Some("بِسْمِ ٱللَّهِ".into()),
                },
            ],
            canvas_width: 1080.0,
            is_dark_mode: true,
            show_watermark: true,
            show_basmallah: true,
            rewayah_slug: "warsh".into(),
            rewayah_short_label: Some("Warsh".into()),
            watermark_text: "made with Bayaan".into(),
            metrics: StudioHostMetrics {
                divider_glyph_width_at_100: 1000.0,
                divider_height: 100.0,
                name_height: 40.0,
                section_basmallah_heights: vec![50.0, 50.0, 50.0],
                section_verse_heights: vec![80.0, 80.0, 80.0],
                section_verse_measures: vec![],
                rewayah_label_height: 30.0,
                watermark_text_width: 180.0,
                watermark_text_height: 28.0,
            },
        };
        let plan = plan_studio_share_card(&req);
        assert_eq!(plan.width, 1080.0);
        assert_eq!(plan.padding, 60.0);
        assert_eq!(plan.content_width, 960.0);
        assert_eq!(plan.sections.len(), 3);
        // Surahs 1 and 9 MUST exclude basmallah; Surah 2 includes it.
        assert!(plan.sections[0].basmallah.is_none());
        assert!(plan.sections[1].basmallah.is_some());
        assert!(plan.sections[2].basmallah.is_none());
        // Divider font scaled to content_width: (960 / 1000) * 100 = 96.0
        assert!((plan.sections[0].divider_font_size - 96.0).abs() < 1e-4);
        assert!((plan.sections[0].name_font_size - 38.4).abs() < 1e-4);
        // QCF name vertically centered inside divider
        assert!(
            (plan.sections[0].name_rect.y - (plan.sections[0].divider_rect.y + 30.0)).abs() < 1e-4
        );
        // Non-Hafs disclosure label shown directly above watermark
        let rw = plan.rewayah_label.as_ref().expect("rewayah label");
        assert_eq!(rw.text, "Warsh");
        let wm = plan.watermark.as_ref().expect("watermark");
        let expected_path_y_offset = (STUDIO_WATERMARK_ICON_SIZE - wm.icon.height) / 2.0;
        assert!((wm.icon.y - (rw.rect.bottom() + expected_path_y_offset)).abs() < 1e-4);
        // Exact total height:
        // padding(60) + top(50)
        // + s0: div(100) + hgap(40) + v(80) + vgap(30) = 250
        // + sgap(30) + s1: div(100) + hgap(40) + basm(50) + bgap(12) + v(80) + vgap(30) = 342
        // + sgap(30) + s2: div(100) + hgap(40) + v(80) + vgap(30) = 280
        // + rw(30) + wm(28) + bottom(40) + padding(60) = 1140
        assert!((plan.total_height - 1140.0).abs() < 1e-3);
    }

    #[test]
    fn app_wide_share_urls_and_text_citations() {
        assert_eq!(
            reciter_share_url("mishary-rashid-alafasy"),
            "https://app.thebayaan.com/reciter/mishary-rashid-alafasy"
        );
        assert_eq!(
            recitation_share_url("mishary", 18, Some("hafs"), Some(95)),
            "https://app.thebayaan.com/reciter/mishary/18?rewayah=hafs&t=95"
        );
        assert_eq!(
            recitation_share_url("mishary", 18, None, Some(0)),
            "https://app.thebayaan.com/reciter/mishary/18"
        );
        assert_eq!(
            surah_share_url(18, None),
            "https://app.thebayaan.com/quran/18"
        );
        assert_eq!(
            surah_share_url(18, Some(10)),
            "https://app.thebayaan.com/quran/18?v=10"
        );
        assert_eq!(
            verse_share_url(2, 255, false, Some("hafs")),
            "https://app.thebayaan.com/quran/2/255"
        );
        assert_eq!(
            verse_share_url(2, 255, true, Some("warsh")),
            "https://app.thebayaan.com/quran/2/255?theme=light&rewayah=warsh"
        );
        assert_eq!(
            anchor_share_url("1:7:5", false, Some("warsh")).as_deref(),
            Some("https://app.thebayaan.com/quran/1/7?rewayah=warsh&word=5")
        );
        assert_eq!(
            anchor_share_url("1:7:5", false, Some("hafs")).as_deref(),
            Some("https://app.thebayaan.com/quran/1/7")
        );
        assert_eq!(
            anchor_share_url("1:7:1", true, Some("warsh")).as_deref(),
            Some("https://app.thebayaan.com/quran/1/7?theme=light&rewayah=warsh")
        );
        assert_eq!(anchor_share_url("invalid", false, None), None);
        assert_eq!(
            mushaf_share_url(42, true),
            "https://app.thebayaan.com/mushaf/42?theme=light"
        );
        assert_eq!(
            mushaf_share_url(42, false),
            "https://app.thebayaan.com/mushaf/42"
        );
        assert_eq!(
            adhkar_share_url("morning-adhkar"),
            "https://app.thebayaan.com/adhkar/morning-adhkar"
        );
        assert_eq!(
            dhikr_share_url("morning-adhkar", "75"),
            "https://app.thebayaan.com/adhkar/morning-adhkar/75"
        );

        assert_eq!(
            infer_share_content_type("https://app.thebayaan.com/quran/2/255?rewayah=warsh"),
            ShareUrlContentType::Verse
        );
        assert_eq!(
            extract_surah_id_from_url("https://app.thebayaan.com/reciter/mishary/18?t=90"),
            Some(18)
        );
        assert_eq!(
            format_quran_text_citation("2:255", Some("hafs"), None),
            "Quran 2:255"
        );
        assert_eq!(
            format_quran_text_citation("2:255", Some("warsh"), Some("Warsh")),
            "Quran 2:255 \u{00B7} Warsh"
        );
        assert_eq!(
            format_share_as_text_message(
                &["ٱللَّهُ لَآ إِلَـٰهَ إِلَّا هُوَ".into()],
                Some("Allah — there is no deity except Him."),
                "2:255",
                Some("hafs"),
                None,
            ),
            "ٱللَّهُ لَآ إِلَـٰهَ إِلَّا هُوَ\n\nAllah — there is no deity except Him.\n\n-- Quran 2:255"
        );
        // @ai-start
        // One numbered verse per line; a verse without its own end reads on into the next.
        assert_eq!(
            format_share_as_text_message(
                &[
                    "أ \u{06DD}١".into(),
                    "ب".into(),
                    String::new(),
                    "ج \u{06DD}٢".into()
                ],
                None,
                "4:1-3",
                Some("warsh"),
                Some("Warsh"),
            ),
            "أ \u{06DD}١\nب ج \u{06DD}٢\n\n-- Quran 4:1-3 \u{00B7} Warsh"
        );
        // @ai-end
    }
}
