//! Share card plans, share links and shared text.

use bayaan_hifz::share::{
    BasmallahPlan, CanvasSize, CardAspect, CardBackground, CardPalette, CardPlan, CardRequest,
    CardTheme, HeaderPlan, LineBreak, ReadingTheme, ResolvedTheme, ShareUrlContentType,
    StarburstPlacement, StudioBasmallahPlan, StudioCardColors, StudioHostMetrics,
    StudioRewayahLabelPlan, StudioShareCardPlan, StudioShareCardRequest, StudioSurahSectionPlan,
    StudioVerseEntry, StudioVerseTextRun, StudioWatermarkPlan, TextBlockPlan, TextMeasure,
    ThemeMode, WatermarkPlan, adhkar_share_url, anchor_share_url, canvas_size, dhikr_share_url,
    extract_surah_id_from_url, format_citation, format_quran_text_citation,
    format_share_as_text_message, infer_share_content_type, mushaf_share_url, plan_card_ref,
    plan_studio_share_card as core_plan_studio_share_card, reading_themes, recitation_share_url,
    reciter_share_url, resolve_theme, starburst_path_data,
    studio_add_verse_marker as core_studio_add_verse_marker, studio_card_colors,
    studio_qcf_surah_char, surah_share_url, verse_share_url, wrap_words,
};
use bayaan_models::RewayahId;

use crate::types::FfiRect;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiShareCardAspect {
    Square1x1,
    Story9x16,
    Landscape16x9,
}

impl From<FfiShareCardAspect> for CardAspect {
    fn from(a: FfiShareCardAspect) -> Self {
        match a {
            FfiShareCardAspect::Square1x1 => Self::Square1x1,
            FfiShareCardAspect::Story9x16 => Self::Story9x16,
            FfiShareCardAspect::Landscape16x9 => Self::Landscape16x9,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiShareThemeMode {
    Light,
    Dark,
}

impl From<FfiShareThemeMode> for ThemeMode {
    fn from(m: FfiShareThemeMode) -> Self {
        match m {
            FfiShareThemeMode::Light => Self::Light,
            FfiShareThemeMode::Dark => Self::Dark,
        }
    }
}

impl From<ThemeMode> for FfiShareThemeMode {
    fn from(m: ThemeMode) -> Self {
        match m {
            ThemeMode::Light => Self::Light,
            ThemeMode::Dark => Self::Dark,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiShareCardTheme {
    Classic { mode: FfiShareThemeMode },
    Reading { theme_id: String },
    CustomGradient { from: u32, to: u32, angle_deg: f32 },
}

impl From<FfiShareCardTheme> for CardTheme {
    fn from(t: FfiShareCardTheme) -> Self {
        match t {
            FfiShareCardTheme::Classic { mode } => Self::Classic { mode: mode.into() },
            FfiShareCardTheme::Reading { theme_id } => Self::Reading { theme_id },
            FfiShareCardTheme::CustomGradient {
                from,
                to,
                angle_deg,
            } => Self::CustomGradient {
                from,
                to,
                angle_deg,
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Enum)]
pub enum FfiShareCardBackground {
    Solid { color: u32 },
    Linear { from: u32, to: u32, angle_deg: f32 },
}

impl From<CardBackground> for FfiShareCardBackground {
    fn from(b: CardBackground) -> Self {
        match b {
            CardBackground::Solid { color } => Self::Solid { color },
            CardBackground::Linear {
                from,
                to,
                angle_deg,
            } => Self::Linear {
                from,
                to,
                angle_deg,
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareCardPalette {
    pub mode: FfiShareThemeMode,
    pub text: u32,
    pub secondary: u32,
    pub divider: u32,
}

impl From<CardPalette> for FfiShareCardPalette {
    fn from(p: CardPalette) -> Self {
        Self {
            mode: p.mode.into(),
            text: p.text,
            secondary: p.secondary,
            divider: p.divider,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareReadingTheme {
    pub id: String,
    pub name: String,
    pub mode: FfiShareThemeMode,
    pub background: u32,
    pub background_secondary: u32,
    pub text: u32,
    pub text_secondary: u32,
    pub card: u32,
}

impl From<ReadingTheme> for FfiShareReadingTheme {
    fn from(t: ReadingTheme) -> Self {
        Self {
            id: t.id,
            name: t.name,
            mode: t.mode.into(),
            background: t.background,
            background_secondary: t.background_secondary,
            text: t.text,
            text_secondary: t.text_secondary,
            card: t.card,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareResolvedTheme {
    pub background: FfiShareCardBackground,
    pub palette: FfiShareCardPalette,
}

impl From<ResolvedTheme> for FfiShareResolvedTheme {
    fn from(r: ResolvedTheme) -> Self {
        Self {
            background: r.background.into(),
            palette: r.palette.into(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiShareCanvasSize {
    pub width: u32,
    pub height: u32,
}

impl From<CanvasSize> for FfiShareCanvasSize {
    fn from(s: CanvasSize) -> Self {
        Self {
            width: s.width,
            height: s.height,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareLineBreak {
    pub start: u32,
    pub end: u32,
    pub width: f32,
}

impl From<LineBreak> for FfiShareLineBreak {
    fn from(b: LineBreak) -> Self {
        Self {
            start: b.start,
            end: b.end,
            width: b.width,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct FfiShareTextMeasure {
    pub word_widths: Vec<f32>,
    pub space_width: f32,
}

impl From<FfiShareTextMeasure> for TextMeasure {
    fn from(m: FfiShareTextMeasure) -> Self {
        Self {
            word_widths: m.word_widths,
            space_width: m.space_width,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareStarburstPlacement {
    pub x: f32,
    pub y: f32,
    pub scale: f32,
    pub width: f32,
    pub height: f32,
}

impl From<StarburstPlacement> for FfiShareStarburstPlacement {
    fn from(p: StarburstPlacement) -> Self {
        Self {
            x: p.x,
            y: p.y,
            scale: p.scale,
            width: p.width,
            height: p.height,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareHeaderPlan {
    pub citation_font_size: f32,
    pub citation_rect: FfiRect,
    pub rule_rect: FfiRect,
}

impl From<HeaderPlan> for FfiShareHeaderPlan {
    fn from(h: HeaderPlan) -> Self {
        Self {
            citation_font_size: h.citation_font_size,
            citation_rect: FfiRect {
                x: h.citation_rect.x,
                y: h.citation_rect.y,
                width: h.citation_rect.width,
                height: h.citation_rect.height,
            },
            rule_rect: FfiRect {
                x: h.rule_rect.x,
                y: h.rule_rect.y,
                width: h.rule_rect.width,
                height: h.rule_rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareBasmallahPlan {
    pub font_size: f32,
    pub rect: FfiRect,
}

impl From<BasmallahPlan> for FfiShareBasmallahPlan {
    fn from(b: BasmallahPlan) -> Self {
        Self {
            font_size: b.font_size,
            rect: FfiRect {
                x: b.rect.x,
                y: b.rect.y,
                width: b.rect.width,
                height: b.rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShareTextBlockPlan {
    pub font_size: f32,
    pub line_height: f32,
    pub rect: FfiRect,
    pub lines: Vec<FfiShareLineBreak>,
}

impl From<TextBlockPlan> for FfiShareTextBlockPlan {
    fn from(t: TextBlockPlan) -> Self {
        Self {
            font_size: t.font_size,
            line_height: t.line_height,
            rect: FfiRect {
                x: t.rect.x,
                y: t.rect.y,
                width: t.rect.width,
                height: t.rect.height,
            },
            lines: t.lines.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiShareWatermarkPlan {
    pub icon: FfiShareStarburstPlacement,
    pub text_font_size: f32,
    pub text_rect: FfiRect,
}

impl From<WatermarkPlan> for FfiShareWatermarkPlan {
    fn from(w: WatermarkPlan) -> Self {
        Self {
            icon: w.icon.into(),
            text_font_size: w.text_font_size,
            text_rect: FfiRect {
                x: w.text_rect.x,
                y: w.text_rect.y,
                width: w.text_rect.width,
                height: w.text_rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShareCardRequest {
    pub aspect: FfiShareCardAspect,
    pub theme: FfiShareCardTheme,
    pub surah_number: u32,
    pub surah_name: String,
    pub ayah_start: u32,
    pub ayah_end: u32,
    pub verse: FfiShareTextMeasure,
    pub translations: Vec<FfiShareTextMeasure>,
    pub basmallah_width: f32,
    pub surah_name_width: f32,
    pub show_watermark: bool,
    pub watermark_text_width: f32,
}

impl From<FfiShareCardRequest> for CardRequest {
    fn from(r: FfiShareCardRequest) -> Self {
        Self {
            aspect: r.aspect.into(),
            theme: r.theme.into(),
            surah_number: r.surah_number,
            surah_name: r.surah_name,
            ayah_start: r.ayah_start,
            ayah_end: r.ayah_end,
            verse: r.verse.into(),
            translations: r.translations.into_iter().map(Into::into).collect(),
            basmallah_width: r.basmallah_width,
            surah_name_width: r.surah_name_width,
            show_watermark: r.show_watermark,
            watermark_text_width: r.watermark_text_width,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiShareCardPlan {
    pub width: u32,
    pub height: u32,
    pub padding: f32,
    pub content_rect: FfiRect,
    pub background: FfiShareCardBackground,
    pub palette: FfiShareCardPalette,
    pub citation: String,
    pub header: FfiShareHeaderPlan,
    pub basmallah: Option<FfiShareBasmallahPlan>,
    pub verse: FfiShareTextBlockPlan,
    pub translations: Vec<FfiShareTextBlockPlan>,
    pub watermark: Option<FfiShareWatermarkPlan>,
    pub backdrop: FfiShareStarburstPlacement,
    pub backdrop_alpha: f32,
    pub overflow: bool,
}

impl From<CardPlan> for FfiShareCardPlan {
    fn from(p: CardPlan) -> Self {
        Self {
            width: p.width,
            height: p.height,
            padding: p.padding,
            content_rect: FfiRect {
                x: p.content_rect.x,
                y: p.content_rect.y,
                width: p.content_rect.width,
                height: p.content_rect.height,
            },
            background: p.background.into(),
            palette: p.palette.into(),
            citation: p.citation,
            header: p.header.into(),
            basmallah: p.basmallah.map(Into::into),
            verse: p.verse.into(),
            translations: p.translations.into_iter().map(Into::into).collect(),
            watermark: p.watermark.map(Into::into),
            backdrop: p.backdrop.into(),
            backdrop_alpha: p.backdrop_alpha,
            overflow: p.overflow,
        }
    }
}

/// Plans a complete Share Card layout from host-measured word widths (at 100 px reference size).
#[uniffi::export]
pub fn plan_share_card(request: FfiShareCardRequest) -> FfiShareCardPlan {
    let req: CardRequest = request.into();
    plan_card_ref(&req).into()
}

/// Greedy RTL/LTR word wrapper operating on Paint-measured advance widths.
#[uniffi::export]
pub fn wrap_share_words(
    advance_widths: Vec<f32>,
    space_width: f32,
    max_width: f32,
) -> Vec<FfiShareLineBreak> {
    wrap_words(&advance_widths, space_width, max_width)
        .into_iter()
        .map(Into::into)
        .collect()
}

/// Returns all 14 reading themes available for Share Cards in picker order.
#[uniffi::export]
pub fn list_share_reading_themes() -> Vec<FfiShareReadingTheme> {
    reading_themes().into_iter().map(Into::into).collect()
}

/// Returns the SVG path data `d` for the Bayaan starburst watermark (`0 0 1023 872`).
#[uniffi::export]
pub fn share_starburst_path_data() -> String {
    starburst_path_data()
}

/// Returns pixel dimensions for a Share Card aspect preset.
#[uniffi::export]
pub fn share_canvas_size(aspect: FfiShareCardAspect) -> FfiShareCanvasSize {
    canvas_size(aspect.into()).into()
}

/// Formats a Share Card citation (`"Al-Baqarah 2:255"` or `"Al-Baqarah 2:255–257"`).
#[uniffi::export]
pub fn share_format_citation(
    surah_name: String,
    surah_number: u32,
    ayah_start: u32,
    ayah_end: u32,
) -> String {
    format_citation(surah_name, surah_number, ayah_start, ayah_end)
}

/// Resolves a [`FfiShareCardTheme`] to concrete background & foreground palette colors.
#[uniffi::export]
pub fn share_resolve_theme(theme: FfiShareCardTheme) -> FfiShareResolvedTheme {
    resolve_theme(theme.into()).into()
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStudioCardColors {
    pub mode: FfiShareThemeMode,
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

impl From<StudioCardColors> for FfiStudioCardColors {
    fn from(c: StudioCardColors) -> Self {
        Self {
            mode: c.mode.into(),
            is_dark_mode: c.is_dark_mode,
            background: c.background,
            text: c.text,
            secondary: c.secondary,
            divider: c.divider,
            background_hex: c.background_hex,
            text_hex: c.text_hex,
            secondary_hex: c.secondary_hex,
            divider_hex: c.divider_hex,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioVerseTextRun {
    pub text: String,
    pub letter_spacing: f32,
    pub is_ayah_space: bool,
}

impl From<StudioVerseTextRun> for FfiStudioVerseTextRun {
    fn from(r: StudioVerseTextRun) -> Self {
        Self {
            text: r.text,
            letter_spacing: r.letter_spacing,
            is_ayah_space: r.is_ayah_space,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStudioVerseEntry {
    pub surah_number: u16,
    pub verse_key: String,
    pub text: String,
    pub basmallah_text: Option<String>,
}

impl From<FfiStudioVerseEntry> for StudioVerseEntry {
    fn from(e: FfiStudioVerseEntry) -> Self {
        Self {
            surah_number: e.surah_number,
            verse_key: e.verse_key,
            text: e.text,
            basmallah_text: e.basmallah_text,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Default, uniffi::Record)]
pub struct FfiStudioHostMetrics {
    pub divider_glyph_width_at_100: f32,
    pub divider_height: f32,
    pub name_height: f32,
    pub section_basmallah_heights: Vec<f32>,
    pub section_verse_heights: Vec<f32>,
    pub section_verse_measures: Vec<FfiShareTextMeasure>,
    pub rewayah_label_height: f32,
    pub watermark_text_width: f32,
    pub watermark_text_height: f32,
}

impl From<FfiStudioHostMetrics> for StudioHostMetrics {
    fn from(m: FfiStudioHostMetrics) -> Self {
        Self {
            divider_glyph_width_at_100: m.divider_glyph_width_at_100,
            divider_height: m.divider_height,
            name_height: m.name_height,
            section_basmallah_heights: m.section_basmallah_heights,
            section_verse_heights: m.section_verse_heights,
            section_verse_measures: m
                .section_verse_measures
                .into_iter()
                .map(Into::into)
                .collect(),
            rewayah_label_height: m.rewayah_label_height,
            watermark_text_width: m.watermark_text_width,
            watermark_text_height: m.watermark_text_height,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioShareCardRequest {
    pub verses: Vec<FfiStudioVerseEntry>,
    pub canvas_width: f32,
    pub is_dark_mode: bool,
    pub show_watermark: bool,
    pub show_basmallah: bool,
    pub rewayah_slug: String,
    pub rewayah_short_label: Option<String>,
    pub watermark_text: String,
    pub metrics: FfiStudioHostMetrics,
}

impl From<FfiStudioShareCardRequest> for StudioShareCardRequest {
    fn from(r: FfiStudioShareCardRequest) -> Self {
        Self {
            verses: r.verses.into_iter().map(Into::into).collect(),
            canvas_width: r.canvas_width,
            is_dark_mode: r.is_dark_mode,
            show_watermark: r.show_watermark,
            show_basmallah: r.show_basmallah,
            rewayah_slug: r.rewayah_slug,
            rewayah_short_label: r.rewayah_short_label,
            watermark_text: r.watermark_text,
            metrics: r.metrics.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioBasmallahPlan {
    pub text: String,
    pub font_size: f32,
    pub opentype_basm_feature: bool,
    pub rect: FfiRect,
}

impl From<StudioBasmallahPlan> for FfiStudioBasmallahPlan {
    fn from(b: StudioBasmallahPlan) -> Self {
        Self {
            text: b.text,
            font_size: b.font_size,
            opentype_basm_feature: b.opentype_basm_feature,
            rect: FfiRect {
                x: b.rect.x,
                y: b.rect.y,
                width: b.rect.width,
                height: b.rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioSurahSectionPlan {
    pub surah_number: u16,
    pub verse_keys: Vec<String>,
    pub divider_char: String,
    pub divider_font_size: f32,
    pub divider_rect: FfiRect,
    pub qcf_surah_char: String,
    pub name_font_size: f32,
    pub name_rect: FfiRect,
    pub name_recolor_src_in: bool,
    pub basmallah: Option<FfiStudioBasmallahPlan>,
    pub verse_text: String,
    pub verse_runs: Vec<FfiStudioVerseTextRun>,
    pub verse_font_size: f32,
    pub verse_line_height: f32,
    pub verse_rect: FfiRect,
    pub verse_lines: Vec<FfiShareLineBreak>,
}

impl From<StudioSurahSectionPlan> for FfiStudioSurahSectionPlan {
    fn from(s: StudioSurahSectionPlan) -> Self {
        Self {
            surah_number: s.surah_number,
            verse_keys: s.verse_keys,
            divider_char: s.divider_char,
            divider_font_size: s.divider_font_size,
            divider_rect: FfiRect {
                x: s.divider_rect.x,
                y: s.divider_rect.y,
                width: s.divider_rect.width,
                height: s.divider_rect.height,
            },
            qcf_surah_char: s.qcf_surah_char,
            name_font_size: s.name_font_size,
            name_rect: FfiRect {
                x: s.name_rect.x,
                y: s.name_rect.y,
                width: s.name_rect.width,
                height: s.name_rect.height,
            },
            name_recolor_src_in: s.name_recolor_src_in,
            basmallah: s.basmallah.map(Into::into),
            verse_text: s.verse_text,
            verse_runs: s.verse_runs.into_iter().map(Into::into).collect(),
            verse_font_size: s.verse_font_size,
            verse_line_height: s.verse_line_height,
            verse_rect: FfiRect {
                x: s.verse_rect.x,
                y: s.verse_rect.y,
                width: s.verse_rect.width,
                height: s.verse_rect.height,
            },
            verse_lines: s.verse_lines.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioRewayahLabelPlan {
    pub text: String,
    pub font_size: f32,
    pub rect: FfiRect,
}

impl From<StudioRewayahLabelPlan> for FfiStudioRewayahLabelPlan {
    fn from(r: StudioRewayahLabelPlan) -> Self {
        Self {
            text: r.text,
            font_size: r.font_size,
            rect: FfiRect {
                x: r.rect.x,
                y: r.rect.y,
                width: r.rect.width,
                height: r.rect.height,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioWatermarkPlan {
    pub icon: FfiShareStarburstPlacement,
    pub text: String,
    pub text_font_size: f32,
    pub text_rect: FfiRect,
    pub block_height: f32,
    pub gap: f32,
}

impl From<StudioWatermarkPlan> for FfiStudioWatermarkPlan {
    fn from(w: StudioWatermarkPlan) -> Self {
        Self {
            icon: w.icon.into(),
            text: w.text,
            text_font_size: w.text_font_size,
            text_rect: FfiRect {
                x: w.text_rect.x,
                y: w.text_rect.y,
                width: w.text_rect.width,
                height: w.text_rect.height,
            },
            block_height: w.block_height,
            gap: w.gap,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStudioShareCardPlan {
    pub width: f32,
    pub total_height: f32,
    pub padding: f32,
    pub content_width: f32,
    pub scale: f32,
    pub is_dark_mode: bool,
    pub colors: FfiStudioCardColors,
    pub sections: Vec<FfiStudioSurahSectionPlan>,
    pub rewayah_label: Option<FfiStudioRewayahLabelPlan>,
    pub watermark: Option<FfiStudioWatermarkPlan>,
}

impl From<StudioShareCardPlan> for FfiStudioShareCardPlan {
    fn from(p: StudioShareCardPlan) -> Self {
        Self {
            width: p.width,
            total_height: p.total_height,
            padding: p.padding,
            content_width: p.content_width,
            scale: p.scale,
            is_dark_mode: p.is_dark_mode,
            colors: p.colors.into(),
            sections: p.sections.into_iter().map(Into::into).collect(),
            rewayah_label: p.rewayah_label.map(Into::into),
            watermark: p.watermark.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiShareUrlContentType {
    Verse,
    Surah,
    Mushaf,
    Reciter,
    Adhkar,
}

impl From<ShareUrlContentType> for FfiShareUrlContentType {
    fn from(c: ShareUrlContentType) -> Self {
        match c {
            ShareUrlContentType::Verse => Self::Verse,
            ShareUrlContentType::Surah => Self::Surah,
            ShareUrlContentType::Mushaf => Self::Mushaf,
            ShareUrlContentType::Reciter => Self::Reciter,
            ShareUrlContentType::Adhkar => Self::Adhkar,
        }
    }
}

/// Plans an authoritative `origin/develop` dynamic-height 1080px 2-theme Share Card Studio layout.
#[uniffi::export]
pub fn plan_studio_share_card(request: FfiStudioShareCardRequest) -> FfiStudioShareCardPlan {
    let req: StudioShareCardRequest = request.into();
    core_plan_studio_share_card(&req).into()
}

/// Returns strictly Light (`#f4f3ec`) or Dark (`#050b10`) Share Card Studio colors.
#[uniffi::export]
pub fn studio_share_card_colors(is_dark_mode: bool) -> FfiStudioCardColors {
    studio_card_colors(is_dark_mode).into()
}

/// Returns the `SurahNameQCF` calligraphy glyph string for `surah_number` (`1..=114`).
#[uniffi::export]
pub fn studio_qcf_surah_name_char(surah_number: u16) -> Option<String> {
    studio_qcf_surah_char(surah_number).map(|ch| ch.to_string())
}

/// Prepends `U+06DD` before trailing Arabic-Indic digits ONLY when not already preceded by `U+06DD`.
#[uniffi::export]
pub fn studio_add_verse_marker(text: String) -> String {
    core_studio_add_verse_marker(&text)
}

/// Builds `https://app.thebayaan.com/reciter/{slug}`.
#[uniffi::export]
pub fn share_reciter_url(slug: String) -> String {
    reciter_share_url(&slug)
}

/// Builds `https://app.thebayaan.com/reciter/{slug}/{surahNum}[?rewayah=...][&t=...]`.
#[uniffi::export]
pub fn share_recitation_url(
    reciter_slug: String,
    surah_num: u16,
    rewayah_id: Option<String>,
    timestamp_sec: Option<u64>,
) -> String {
    recitation_share_url(
        &reciter_slug,
        surah_num,
        rewayah_id.as_deref(),
        timestamp_sec,
    )
}

/// Builds `https://app.thebayaan.com/quran/{surah}[?v={ayah}]`.
#[uniffi::export]
pub fn share_surah_url(surah: u16, ayah: Option<u16>) -> String {
    surah_share_url(surah, ayah)
}

/// The canonical id of a Mushaf rewayah named by any alias (`duri`), for share links. Rewayat
/// without a Mushaf pass through unchanged.
fn canonical_rewayah_id(rewayah: Option<String>) -> Option<String> {
    rewayah.map(|raw| match RewayahId::parse(&raw) {
        Ok(id) => id.canonical_slug().to_owned(),
        Err(_) => raw,
    })
}

/// Builds `https://app.thebayaan.com/quran/{surah}/{ayah}[?theme=light][&rewayah=...]`.
#[uniffi::export]
pub fn share_verse_url(
    surah: u16,
    ayah: u16,
    is_light_theme: bool,
    rewayah: Option<String>,
) -> String {
    let rewayah = canonical_rewayah_id(rewayah);
    verse_share_url(surah, ayah, is_light_theme, rewayah.as_deref())
}

/// Builds a Hafs-anchor verse URL (`&word=W` appended for non-Hafs split anchors with `W > 1`).
#[uniffi::export]
pub fn share_anchor_url(
    anchor_key: String,
    is_light_theme: bool,
    rewayah: Option<String>,
) -> Option<String> {
    let rewayah = canonical_rewayah_id(rewayah);
    anchor_share_url(&anchor_key, is_light_theme, rewayah.as_deref())
}

/// Builds `https://app.thebayaan.com/mushaf/{page}[?theme=light]`.
#[uniffi::export]
pub fn share_mushaf_url(page: u16, is_light_theme: bool) -> String {
    mushaf_share_url(page, is_light_theme)
}

/// Builds `https://app.thebayaan.com/adhkar/{superId}`.
#[uniffi::export]
pub fn share_adhkar_url(super_id: String) -> String {
    adhkar_share_url(&super_id)
}

/// Builds `https://app.thebayaan.com/adhkar/{superId}/{dhikrId}`.
#[uniffi::export]
pub fn share_dhikr_url(super_id: String, dhikr_id: String) -> String {
    dhikr_share_url(&super_id, &dhikr_id)
}

/// Infers analytics content type from a Bayaan share URL.
#[uniffi::export]
pub fn share_infer_content_type(url: String) -> FfiShareUrlContentType {
    infer_share_content_type(&url).into()
}

/// Extracts surah ID from `/quran/{surah}` or `/reciter/{slug}/{surah}`.
#[uniffi::export]
pub fn share_extract_surah_id_from_url(url: String) -> Option<u16> {
    extract_surah_id_from_url(&url)
}

/// Formats `"Quran {ref}"` (Hafs) or `"Quran {ref} · {rewayah}"` (non-Hafs).
#[uniffi::export]
pub fn share_format_quran_text_citation(
    verse_ref: String,
    rewayah_slug: Option<String>,
    rewayah_short_label: Option<String>,
) -> String {
    format_quran_text_citation(
        &verse_ref,
        rewayah_slug.as_deref(),
        rewayah_short_label.as_deref(),
    )
}

/// Formats a complete Share-as-Text payload (`[joined_verses, translation?, "-- " + citation].join("\n\n")`).
#[uniffi::export]
pub fn share_format_as_text_message(
    verse_texts: Vec<String>,
    translation: Option<String>,
    verse_ref: String,
    rewayah_slug: Option<String>,
    rewayah_short_label: Option<String>,
) -> String {
    format_share_as_text_message(
        &verse_texts,
        translation.as_deref(),
        &verse_ref,
        rewayah_slug.as_deref(),
        rewayah_short_label.as_deref(),
    )
}
