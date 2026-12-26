//! Line justification and page geometry layout.

use std::collections::HashMap;

use bayaan_models::{BayaanError, BayaanResult, MushafLineType, MushafWord, PageLayout, VerseKey};

use super::{
    LineAlignment, LineGeometry, PageGeometry, PageMetrics, Rect, VerseGeometry,
    VerseHighlightRect, WordBox,
};

/// Computes deterministic RTL pixel & normalized geometry for a [`PageLayout`].
///
/// Uses Arabic-aware base-glyph width estimation when native text-shaper widths
/// are not provided. For exact HarfBuzz/CoreText measured advances, call
/// [`layout_page_geometry_with_widths`].
pub fn layout_page_geometry(
    page: &PageLayout,
    viewport_width: f32,
    viewport_height: f32,
    metrics: &PageMetrics,
) -> BayaanResult<PageGeometry> {
    layout_page_geometry_with_widths(page, viewport_width, viewport_height, metrics, None)
}

/// Computes deterministic RTL geometry using optional native-measured word widths
/// (keyed by `MushafWord.id`).
pub fn layout_page_geometry_with_widths(
    page: &PageLayout,
    viewport_width: f32,
    viewport_height: f32,
    metrics: &PageMetrics,
    custom_word_widths: Option<&HashMap<u32, f32>>,
) -> BayaanResult<PageGeometry> {
    validate_layout_inputs(viewport_width, viewport_height, metrics)?;

    let content_left = metrics.padding_horizontal;
    let content_top = metrics.padding_top;
    let content_width = viewport_width - 2.0 * metrics.padding_horizontal;
    let content_height = viewport_height - metrics.padding_top - metrics.padding_bottom;
    let content_right = content_left + content_width;
    let content_rect = Rect::new(content_left, content_top, content_width, content_height);

    // Sort lines deterministically by line_number ascending without mutating input.
    let mut ordered_lines: Vec<&_> = page.lines.iter().collect();
    ordered_lines.sort_by_key(|line| line.line_number);

    let max_line_num = ordered_lines
        .iter()
        .map(|l| l.line_number)
        .max()
        .unwrap_or(0);
    let standard_slots = page.script.lines_per_page().max(max_line_num).max(1);

    // Opening illuminated pages (Al-Fatiha p.1, start of Al-Baqara p.2) have <= 8
    // centered lines framed vertically in the center of the Mushaf page.
    let is_opening_centered_frame = page.page_number <= 2
        && !ordered_lines.is_empty()
        && ordered_lines.len() < usize::from(page.script.lines_per_page())
        && ordered_lines.iter().all(|l| l.is_centered);

    let (slot_height, vertical_origin) = if is_opening_centered_frame {
        let count = ordered_lines.len() as f32;
        let slot_h = (content_height / 12.0).min(content_height / count);
        let block_h = slot_h * count;
        let start_y = content_top + (content_height - block_h) * 0.5;
        (slot_h, start_y)
    } else {
        (content_height / f32::from(standard_slots), content_top)
    };

    let mut line_geometries = Vec::with_capacity(ordered_lines.len());
    let mut last_bottom = f32::NEG_INFINITY;

    for (idx, line) in ordered_lines.iter().enumerate() {
        let raw_y = if is_opening_centered_frame {
            vertical_origin + (idx as f32) * slot_height
        } else {
            let slot_index = line.line_number.saturating_sub(1);
            vertical_origin + f32::from(slot_index) * slot_height
        };
        // Guarantee strictly non-overlapping monotonically increasing y bands.
        let line_y = if raw_y < last_bottom {
            last_bottom
        } else {
            raw_y
        };
        let line_rect = Rect::new(content_left, line_y, content_width, slot_height);
        last_bottom = line_rect.bottom();

        let (alignment, word_boxes, line_content_rect) = match line.line_type {
            MushafLineType::SurahName => {
                let h = slot_height * metrics.surah_header_height_ratio.clamp(0.2, 1.0);
                let w = content_width * 0.88;
                let r = Rect::new(
                    content_left + (content_width - w) * 0.5,
                    line_y + (slot_height - h) * 0.5,
                    w,
                    h,
                );
                (LineAlignment::CenteredRtl, Vec::new(), r)
            }
            MushafLineType::Basmallah => {
                let h = slot_height * metrics.basmala_height_ratio.clamp(0.2, 1.0);
                let w = content_width * 0.62;
                let r = Rect::new(
                    content_left + (content_width - w) * 0.5,
                    line_y + (slot_height - h) * 0.5,
                    w,
                    h,
                );
                (LineAlignment::CenteredRtl, Vec::new(), r)
            }
            MushafLineType::Ayah => layout_ayah_words_rtl(
                &line.words,
                line.is_centered,
                line_rect,
                content_left,
                content_right,
                viewport_width,
                viewport_height,
                metrics,
                custom_word_widths,
            ),
        };

        line_geometries.push(LineGeometry {
            line_number: line.line_number,
            line_type: line.line_type,
            alignment,
            surah_number: line.surah_number,
            rect: line_rect,
            content_rect: line_content_rect,
            normalized_rect: line_rect.normalize(viewport_width, viewport_height),
            words: word_boxes,
        });
    }

    let verses = build_verse_geometries(&line_geometries, viewport_width, viewport_height);

    Ok(PageGeometry {
        page_number: page.page_number,
        script: page.script,
        rewayah: page.rewayah,
        viewport_width,
        viewport_height,
        content_rect,
        lines: line_geometries,
        verses,
    })
}

#[allow(clippy::too_many_arguments)]
fn layout_ayah_words_rtl(
    words: &[MushafWord],
    is_centered: bool,
    line_rect: Rect,
    content_left: f32,
    content_right: f32,
    viewport_width: f32,
    viewport_height: f32,
    metrics: &PageMetrics,
    custom_word_widths: Option<&HashMap<u32, f32>>,
) -> (LineAlignment, Vec<WordBox>, Rect) {
    let content_width = content_right - content_left;
    let word_h = line_rect.height * metrics.line_height_ratio.clamp(0.2, 1.0);
    let word_y = line_rect.y + (line_rect.height - word_h) * 0.5;

    if words.is_empty() {
        let empty_rect = Rect::new(content_left, word_y, 0.0, word_h);
        let alignment = if is_centered {
            LineAlignment::CenteredRtl
        } else {
            LineAlignment::JustifiedRtl
        };
        return (alignment, Vec::new(), empty_rect);
    }

    let raw_widths: Vec<f32> = words
        .iter()
        .map(|w| {
            custom_word_widths
                .and_then(|map| map.get(&w.id).copied())
                .filter(|width| width.is_finite() && *width > 0.0)
                .unwrap_or_else(|| estimate_word_width(w, metrics))
        })
        .collect();
    let sum_raw: f32 = raw_widths.iter().copied().sum();
    let count = words.len();
    let gaps_count = count.saturating_sub(1) as f32;

    let (alignment, widths, gap, mut cursor_right) = if is_centered {
        let preferred_gap = metrics.preferred_word_gap.max(0.0);
        let preferred_total = sum_raw + gaps_count * preferred_gap;
        if preferred_total <= content_width {
            let start_right = content_left + (content_width + preferred_total) * 0.5;
            (
                LineAlignment::CenteredRtl,
                raw_widths,
                preferred_gap,
                start_right,
            )
        } else {
            let (scaled, fitted_gap) =
                fit_widths_to_column(&raw_widths, sum_raw, content_width, metrics.min_word_gap);
            (
                LineAlignment::CenteredRtl,
                scaled,
                fitted_gap,
                content_right,
            )
        }
    } else if count == 1 {
        let w0 = raw_widths[0].min(content_width);
        (LineAlignment::RightAlignedRtl, vec![w0], 0.0, content_right)
    } else {
        let min_gap = metrics.min_word_gap.max(0.0);
        if sum_raw + gaps_count * min_gap <= content_width {
            let justified_gap = (content_width - sum_raw) / gaps_count;
            (
                LineAlignment::JustifiedRtl,
                raw_widths,
                justified_gap,
                content_right,
            )
        } else {
            let (scaled, fitted_gap) =
                fit_widths_to_column(&raw_widths, sum_raw, content_width, min_gap);
            (
                LineAlignment::JustifiedRtl,
                scaled,
                fitted_gap,
                content_right,
            )
        }
    };

    let mut boxes = Vec::with_capacity(count);
    for (idx, (word, w)) in words.iter().zip(widths.iter().copied()).enumerate() {
        let mut x = cursor_right - w;
        let mut adjusted_w = w;

        // Pin the final leftmost word cleanly to `content_left` on justified lines
        // to eliminate accumulated floating-point epsilon drift.
        if alignment == LineAlignment::JustifiedRtl && idx + 1 == count {
            let delta = x - content_left;
            if delta.abs() <= 0.5 {
                x = content_left;
                adjusted_w = (cursor_right - x).max(0.5);
            }
        }

        let rect = Rect::new(x, word_y, adjusted_w, word_h);
        boxes.push(WordBox {
            word_id: word.id,
            verse_key: word.verse_key,
            position: word.position,
            line_number: word.line_number,
            is_ayah_end: word.is_ayah_end,
            rect,
            normalized: rect.normalize(viewport_width, viewport_height),
        });
        cursor_right = x - gap;
    }

    let line_content_rect = match (boxes.first(), boxes.last()) {
        (Some(rightmost), Some(leftmost)) => Rect::new(
            leftmost.rect.x,
            word_y,
            (rightmost.rect.right() - leftmost.rect.x).max(0.0),
            word_h,
        ),
        _ => Rect::new(content_left, word_y, 0.0, word_h),
    };

    (alignment, boxes, line_content_rect)
}

fn fit_widths_to_column(
    raw_widths: &[f32],
    sum_raw: f32,
    content_width: f32,
    min_word_gap: f32,
) -> (Vec<f32>, f32) {
    let gaps = raw_widths.len().saturating_sub(1) as f32;
    let max_total_gap = content_width * 0.25;
    let gap = if gaps > 0.0 {
        min_word_gap.max(0.0).min(max_total_gap / gaps)
    } else {
        0.0
    };
    let available_for_words = (content_width - gaps * gap).max(1.0);
    let scale = if sum_raw > 0.0 {
        available_for_words / sum_raw
    } else {
        1.0
    };
    let scaled = raw_widths.iter().map(|&w| (w * scale).max(0.5)).collect();
    (scaled, gap)
}

fn build_verse_geometries(
    lines: &[LineGeometry],
    viewport_width: f32,
    viewport_height: f32,
) -> Vec<VerseGeometry> {
    let mut order: Vec<VerseKey> = Vec::new();
    let mut by_verse: HashMap<VerseKey, Vec<VerseHighlightRect>> = HashMap::new();

    for line in lines {
        if line.words.is_empty() {
            continue;
        }
        // Merge contiguous words belonging to the same verse on this line.
        let mut current_vk: Option<VerseKey> = None;
        let mut current_rect: Option<Rect> = None;

        for word in &line.words {
            match (current_vk, current_rect) {
                (Some(vk), Some(acc)) if vk == word.verse_key => {
                    current_rect = Some(acc.union(word.rect));
                }
                (Some(vk), Some(acc)) => {
                    push_verse_segment(
                        &mut order,
                        &mut by_verse,
                        vk,
                        line.line_number,
                        acc,
                        viewport_width,
                        viewport_height,
                    );
                    current_vk = Some(word.verse_key);
                    current_rect = Some(word.rect);
                }
                _ => {
                    current_vk = Some(word.verse_key);
                    current_rect = Some(word.rect);
                }
            }
        }

        if let (Some(vk), Some(acc)) = (current_vk, current_rect) {
            push_verse_segment(
                &mut order,
                &mut by_verse,
                vk,
                line.line_number,
                acc,
                viewport_width,
                viewport_height,
            );
        }
    }

    order
        .into_iter()
        .filter_map(|vk| {
            let line_rects = by_verse.remove(&vk)?;
            let mut bbox = line_rects.first()?.rect;
            for seg in line_rects.iter().skip(1) {
                bbox = bbox.union(seg.rect);
            }
            Some(VerseGeometry {
                verse_key: vk,
                line_rects,
                bounding_rect: bbox,
                normalized_bounding_rect: bbox.normalize(viewport_width, viewport_height),
            })
        })
        .collect()
}

fn push_verse_segment(
    order: &mut Vec<VerseKey>,
    by_verse: &mut HashMap<VerseKey, Vec<VerseHighlightRect>>,
    verse_key: VerseKey,
    line_number: u8,
    rect: Rect,
    viewport_width: f32,
    viewport_height: f32,
) {
    if !by_verse.contains_key(&verse_key) {
        order.push(verse_key);
    }
    by_verse
        .entry(verse_key)
        .or_default()
        .push(VerseHighlightRect {
            verse_key,
            line_number,
            rect,
            normalized: rect.normalize(viewport_width, viewport_height),
        });
}

/// Estimates horizontal advance width of an Arabic/QCF word deterministically,
/// ignoring zero-width combining Arabic diacritics and Quranic annotation marks.
pub fn estimate_word_width(word: &MushafWord, metrics: &PageMetrics) -> f32 {
    if word.is_ayah_end {
        return (metrics.font_size * metrics.ayah_end_width_factor).max(metrics.font_size * 0.75);
    }
    let base_count = word
        .text
        .chars()
        .filter(|&ch| !is_arabic_combining_mark(ch) && !ch.is_whitespace())
        .count()
        .max(1);
    (base_count as f32) * metrics.font_size * metrics.char_advance_factor
}

fn is_arabic_combining_mark(ch: char) -> bool {
    let cp = ch as u32;
    matches!(
        cp,
        0x0610..=0x061A
            | 0x064B..=0x065F
            | 0x0670
            | 0x06D6..=0x06DC
            | 0x06DF..=0x06E8
            | 0x06EA..=0x06ED
            | 0x08D3..=0x08FF
            | 0x200C..=0x200D
            | 0xFE70..=0xFE7F
    )
}

fn validate_layout_inputs(
    viewport_width: f32,
    viewport_height: f32,
    metrics: &PageMetrics,
) -> BayaanResult<()> {
    if !viewport_width.is_finite() || viewport_width <= 0.0 {
        return Err(BayaanError::InvalidArgument {
            message: format!("viewport_width must be finite and > 0, got {viewport_width}"),
        });
    }
    if !viewport_height.is_finite() || viewport_height <= 0.0 {
        return Err(BayaanError::InvalidArgument {
            message: format!("viewport_height must be finite and > 0, got {viewport_height}"),
        });
    }
    if !metrics.font_size.is_finite() || metrics.font_size <= 0.0 {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "font_size must be finite and > 0, got {}",
                metrics.font_size
            ),
        });
    }
    if !metrics.padding_horizontal.is_finite()
        || !metrics.padding_top.is_finite()
        || !metrics.padding_bottom.is_finite()
        || metrics.padding_horizontal < 0.0
        || metrics.padding_top < 0.0
        || metrics.padding_bottom < 0.0
    {
        return Err(BayaanError::InvalidArgument {
            message: "padding values must be finite and >= 0".to_owned(),
        });
    }
    if metrics.padding_horizontal * 2.0 >= viewport_width {
        return Err(BayaanError::InvalidArgument {
            message: "horizontal padding exceeds viewport width".to_owned(),
        });
    }
    if metrics.padding_top + metrics.padding_bottom >= viewport_height {
        return Err(BayaanError::InvalidArgument {
            message: "vertical padding exceeds viewport height".to_owned(),
        });
    }
    Ok(())
}
