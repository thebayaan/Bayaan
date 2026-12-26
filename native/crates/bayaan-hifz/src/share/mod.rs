//! Share-card layout engine:
//! - Authoritative `origin/develop` Share Card Studio planner (`studio.rs`): dynamic-height 1080px
//!   canvas, 2-theme `#f4f3ec`/`#050b10` palette, multi-surah QCF calligraphy headers, DigitalKhatt
//!   verse marker deduplication & ayah-adjacent space widening, non-Hafs disclosure label, centered
//!   starburst watermark, and app-wide `https://app.thebayaan.com` URL & text share builders.
//! - Legacy multi-aspect auto-fit planner (`plan.rs`) retained for existing callers.
//!
//! Pure data in / pure data out; zero platform dependencies.

mod plan;
mod starburst;
mod studio;
mod theme;
mod wrap;

pub use plan::{
    BACKDROP_ALPHA, BASMALLAH_FONT_RATIO, BasmallahPlan, CITATION_FONT_SIZE, CanvasSize,
    CardAspect, CardPlan, CardRequest, FONT_STEP, HeaderPlan, MEASURE_REF_SIZE,
    MIN_VERSE_FONT_SIZE, Rect, TRANSLATION_LINE_HEIGHT, TextBlockPlan, TextMeasure,
    VERSE_LINE_HEIGHT, WatermarkPlan, canvas_size, format_citation, plan_card, plan_card_ref,
    request_mode,
};
pub use starburst::{
    STARBURST_PATH_DATA, STARBURST_VIEWBOX_H, STARBURST_VIEWBOX_W, StarburstPlacement,
    starburst_centered, starburst_in_box, starburst_path_data,
};
pub use studio::{
    SHARE_BASE_URL, STUDIO_BASMALLAH_BOTTOM_GAP, STUDIO_BASMALLAH_FONT_RATIO,
    STUDIO_BOTTOM_PADDING, STUDIO_CARD_CONTENT_WIDTH, STUDIO_CARD_PADDING, STUDIO_CARD_WIDTH,
    STUDIO_DIVIDER_CHAR, STUDIO_DK_FONT_UNIT, STUDIO_DK_SPACE_UNIT, STUDIO_HEADER_BOTTOM_GAP,
    STUDIO_HEADER_NAME_RATIO, STUDIO_QCF_SURAH_CODEPOINTS, STUDIO_SURAH_GAP, STUDIO_TOP_PADDING,
    STUDIO_VERSE_BOTTOM_GAP, STUDIO_VERSE_FONT_SIZE, STUDIO_VERSE_LINE_HEIGHT,
    STUDIO_WATERMARK_FONT_SIZE, STUDIO_WATERMARK_GAP, STUDIO_WATERMARK_ICON_SIZE,
    ShareUrlContentType, StudioBasmallahPlan, StudioCardColors, StudioHostMetrics,
    StudioRewayahLabelPlan, StudioShareCardPlan, StudioShareCardRequest, StudioSurahGroup,
    StudioSurahSectionPlan, StudioVerseEntry, StudioVerseTextRun, StudioWatermarkPlan,
    adhkar_share_url, anchor_share_url, dhikr_share_url, extract_surah_id_from_url,
    format_quran_text_citation, format_share_as_text_message, group_verses_by_surah,
    infer_share_content_type, mushaf_share_url, plan_studio_share_card, recitation_share_url,
    reciter_share_url, studio_add_verse_marker, studio_build_verse_runs, studio_card_colors,
    studio_qcf_surah_char, surah_share_url, verse_share_url,
};
pub use theme::{
    CLASSIC_DARK_BACKGROUND, CLASSIC_LIGHT_BACKGROUND, CardBackground, CardPalette, CardTheme,
    LIGHT_BACKGROUND_LUMINANCE, ReadingTheme, ResolvedTheme, ThemeMode, card_palette,
    color_luminance, palette_for_gradient, reading_theme, reading_themes, resolve_theme,
};
pub use wrap::{LineBreak, wrap_scaled, wrap_words, wrap_words_vec};
