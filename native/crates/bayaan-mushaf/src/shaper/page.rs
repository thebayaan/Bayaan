//! Digital Khatt page metrics and whole-page shaping.

use std::collections::HashMap;
use std::sync::Arc;

use bayaan_models::{BayaanResult, MushafLine, MushafLineType, PageLayout};

use crate::justify::{PageMetrics, layout_page_geometry_with_widths};
use crate::rewayah_overlays::RewayahBasmalaOverlay;

use super::{
    DK_FONTSIZE, DK_MARGIN, DK_PAGE_WIDTH, FontRegistry, MushafFont, MushafFontRole, ShapedPage,
    shape_mushaf_line_with_session,
};

/// Derives [`PageMetrics`] calibrated to production Bayaan's Digital Khatt scale
/// (`SkiaPage.tsx`: `scale = content_width / 17000`, `font_size = 1000 * scale * 0.9`).
pub fn digital_khatt_metrics(viewport_width: f32, viewport_height: f32) -> PageMetrics {
    let base = PageMetrics::for_viewport(viewport_width, viewport_height);
    let content_width = (viewport_width - 2.0 * base.padding_horizontal).max(1.0);
    let scale = content_width / DK_PAGE_WIDTH;
    let margin = DK_MARGIN * scale;
    let line_width = (content_width - 2.0 * margin).max(1.0);
    let dk_font_size =
        (DK_FONTSIZE * (line_width / (DK_PAGE_WIDTH - 2.0 * DK_MARGIN)) * 0.9).clamp(12.0, 42.0);
    PageMetrics {
        font_size: dk_font_size,
        min_word_gap: (dk_font_size * 0.08).max(1.5),
        preferred_word_gap: (dk_font_size * 0.16).max(3.0),
        ..base
    }
}

/// Shapes an entire [`PageLayout`] using the best available font in `fonts`
/// (or gracefully falling back to unshaped text runs if no font is loaded) and
/// computes exact [`PageGeometry`] using the shaped word advances.
pub fn shape_page(
    page: &PageLayout,
    fonts: &FontRegistry,
    viewport_width: f32,
    viewport_height: f32,
    metrics: &PageMetrics,
) -> BayaanResult<ShapedPage> {
    let role = MushafFontRole::for_script_and_rewayah(page.script, page.rewayah);
    shape_page_with_role_and_basmala(
        page,
        fonts,
        role,
        None,
        viewport_width,
        viewport_height,
        metrics,
    )
}

/// Shapes an entire [`PageLayout`] with an explicit [`MushafFontRole`] (e.g. `MushafFontRole::IndoPak`
/// for 604-page `dk_indopak`) and optional rewayah-authentic [`RewayahBasmalaOverlay`].
pub fn shape_page_with_role_and_basmala(
    page: &PageLayout,
    fonts: &FontRegistry,
    preferred_role: MushafFontRole,
    basmala_overlay: Option<&RewayahBasmalaOverlay>,
    viewport_width: f32,
    viewport_height: f32,
    metrics: &PageMetrics,
) -> BayaanResult<ShapedPage> {
    // Validate viewport & get vertical line slot bands first.
    let base_geometry =
        layout_page_geometry_with_widths(page, viewport_width, viewport_height, metrics, None)?;
    let font = fonts
        .font_for_role_with_fallback(preferred_role)
        .map(Arc::as_ref);
    let fallback_font = fonts.get(MushafFontRole::DigitalKhattV2).map(Arc::as_ref);
    let mut shaper_session = font
        .and_then(MushafFont::start_session)
        .map(|session| session.with_fallback(fallback_font));

    let mut ordered_lines: Vec<&MushafLine> = page.lines.iter().collect();
    ordered_lines.sort_by_key(|l| l.line_number);

    let content_left = base_geometry.content_rect.x;
    let content_width = base_geometry.content_rect.width;

    let mut shaped_lines = Vec::with_capacity(ordered_lines.len());
    let mut custom_widths: HashMap<u32, f32> = HashMap::new();
    let mut any_shaped = false;

    let mut last_banner_surah: Option<u16> = None;
    for (idx, (line, geom_line)) in ordered_lines
        .iter()
        .zip(base_geometry.lines.iter())
        .enumerate()
    {
        if line.line_type == MushafLineType::SurahName {
            last_banner_surah = line.surah_number;
        }
        let resolved_surah = if line.line_type == MushafLineType::Basmallah {
            line.surah_number.or(last_banner_surah).or_else(|| {
                ordered_lines[idx + 1..]
                    .iter()
                    .find_map(|l| l.words.first().map(|w| w.verse_key.surah))
            })
        } else {
            line.surah_number
        };
        let basmala_text = if line.line_type == MushafLineType::Basmallah {
            basmala_overlay.map(|ov| ov.text_for_surah(resolved_surah))
        } else {
            None
        };
        let mut shaped = shape_mushaf_line_with_session(
            line,
            page.page_number,
            page.script,
            font,
            shaper_session.as_mut(),
            basmala_text,
            content_left,
            content_width,
            geom_line.rect.y,
            geom_line.rect.height,
            metrics,
        );
        if line.line_type == MushafLineType::Basmallah && shaped.surah_number.is_none() {
            shaped.surah_number = resolved_surah;
        }
        if line.line_type == MushafLineType::Ayah {
            last_banner_surah = None;
        }
        if shaped.is_shaped {
            any_shaped = true;
            for word in &shaped.words {
                if word.width > 0.0 {
                    custom_widths.insert(word.word_id, word.width);
                }
            }
        }
        shaped_lines.push(shaped);
    }

    let geometry = if custom_widths.is_empty() {
        base_geometry
    } else {
        layout_page_geometry_with_widths(
            page,
            viewport_width,
            viewport_height,
            metrics,
            Some(&custom_widths),
        )?
    };

    Ok(ShapedPage {
        page_number: page.page_number,
        script: page.script,
        rewayah: page.rewayah,
        is_shaped: any_shaped,
        viewport_width,
        viewport_height,
        lines: shaped_lines,
        geometry,
    })
}
