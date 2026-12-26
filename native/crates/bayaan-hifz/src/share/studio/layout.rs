//! The dynamic-height Studio card planner.

use super::*;
use crate::share::plan::{MEASURE_REF_SIZE, Rect};
use crate::share::starburst::starburst_in_box;
use crate::share::wrap::wrap_scaled;

pub(super) fn sane(v: f32) -> f32 {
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
