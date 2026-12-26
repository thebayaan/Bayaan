//! Unshaped fallback lines and word-span helpers.

use bayaan_models::{MushafLine, MushafLineType, MushafWord};

use crate::justify::{LineAlignment, PageMetrics, estimate_word_width};

use super::{
    DK_FONTSIZE, DK_SPACEWIDTH, KashidaStretchMetrics, ShapedLine, ShapedWordRun,
    analyze_quran_line,
};

#[allow(clippy::too_many_arguments)]
pub(super) fn build_unshaped_fallback_line(
    line: &MushafLine,
    line_text: &str,
    alignment: LineAlignment,
    line_width_ratio: f32,
    desired_width: f32,
    content_left: f32,
    content_width: f32,
    line_y: f32,
    line_height: f32,
    metrics: &PageMetrics,
) -> ShapedLine {
    let analyzed = analyze_quran_line(line_text);
    let raw_widths: Vec<f32> = line
        .words
        .iter()
        .map(|w| estimate_word_width(w, metrics))
        .collect();
    let total_spaces = line.words.len().saturating_sub(1);
    let natural_width: f32 =
        raw_widths.iter().sum::<f32>() + metrics.preferred_word_gap * (total_spaces as f32);

    let (font_size_ratio, scaled_widths, space_w, total_w) =
        if natural_width > desired_width && natural_width > 0.0 {
            let ratio = (desired_width / natural_width).clamp(0.4, 1.0);
            let widths: Vec<f32> = raw_widths.iter().map(|w| w * ratio).collect();
            let gap = (metrics.preferred_word_gap * ratio).max(metrics.min_word_gap);
            let total = widths.iter().sum::<f32>() + gap * (total_spaces as f32);
            (ratio, widths, gap, total)
        } else if alignment == LineAlignment::JustifiedRtl && total_spaces > 0 {
            let sum_w: f32 = raw_widths.iter().sum();
            let gap = ((desired_width - sum_w) / (total_spaces as f32)).max(metrics.min_word_gap);
            let total = sum_w + gap * (total_spaces as f32);
            (1.0, raw_widths, gap, total)
        } else {
            (
                1.0,
                raw_widths,
                metrics.preferred_word_gap,
                natural_width.min(desired_width),
            )
        };

    let line_x_offset = match alignment {
        LineAlignment::CenteredRtl => content_left + ((content_width - total_w) * 0.5).max(0.0),
        LineAlignment::JustifiedRtl | LineAlignment::RightAlignedRtl => {
            let right_margin = (content_width - desired_width) * 0.5;
            (content_left + content_width - right_margin - total_w).max(content_left)
        }
    };

    let mut shaped_words = Vec::with_capacity(line.words.len());
    let mut cursor_right = line_x_offset + total_w;
    for (idx, word) in line.words.iter().enumerate() {
        let w = scaled_widths.get(idx).copied().unwrap_or(0.0);
        let word_left = cursor_right - w;
        shaped_words.push(ShapedWordRun {
            word_id: word.id,
            verse_key: word.verse_key,
            position: word.position,
            text: word.text.clone(),
            is_ayah_end: word.is_ayah_end,
            x: word_left,
            width: w,
            glyphs: Vec::new(),
            features: Vec::new(),
        });
        cursor_right = word_left - space_w;
    }

    let effective_font_size = metrics.font_size * font_size_ratio;
    let dk_scale = (effective_font_size / DK_FONTSIZE).max(1e-6);
    let _ = analyzed;

    ShapedLine {
        line_number: line.line_number,
        line_type: MushafLineType::Ayah,
        alignment,
        surah_number: line.surah_number,
        is_shaped: false,
        text: line_text.to_owned(),
        font_family: None,
        font_size: metrics.font_size,
        effective_font_size,
        ascent: effective_font_size * 0.8,
        descent: effective_font_size * 0.2,
        x_offset: line_x_offset,
        y: line_y,
        width: total_w,
        height: line_height,
        basm_feature_enabled: false,
        stretch: KashidaStretchMetrics {
            desired_width,
            natural_width,
            justified_width: total_w,
            font_size_ratio,
            simple_space_width: space_w,
            aya_space_width: space_w,
            simple_spacing_em: space_w / dk_scale,
            aya_spacing_em: space_w / dk_scale,
            line_width_ratio,
            kashida_expansions_applied: 0,
            char_features: Vec::new(),
        },
        words: shaped_words,
        glyphs: Vec::new(),
        fallback_glyphs: Vec::new(),
        fallback_font_family: None,
    }
}

pub(super) fn neutral_stretch_metrics(
    desired_width: f32,
    line_width_ratio: f32,
    font_size: f32,
) -> KashidaStretchMetrics {
    let default_space = (DK_SPACEWIDTH / DK_FONTSIZE) * font_size;
    KashidaStretchMetrics {
        desired_width,
        natural_width: 0.0,
        justified_width: 0.0,
        font_size_ratio: 1.0,
        simple_space_width: default_space,
        aya_space_width: default_space,
        simple_spacing_em: DK_SPACEWIDTH,
        aya_spacing_em: DK_SPACEWIDTH,
        line_width_ratio,
        kashida_expansions_applied: 0,
        char_features: Vec::new(),
    }
}

/// Joins non-empty `MushafWord` texts with single ASCII spaces (matching `lineWordSpans.ts::joinSlotTexts`)
/// and returns `(line_text, word_char_spans)` where `word_char_spans[i]` is the inclusive character
/// range `(start_char, end_char)` of `words[i]` inside `line_text` (or `None` if `words[i].text` is empty).
pub(super) fn join_word_texts_with_spans(
    words: &[MushafWord],
) -> (String, Vec<Option<(usize, usize)>>) {
    let mut out = String::new();
    let mut spans = Vec::with_capacity(words.len());
    let mut char_cursor = 0usize;
    let mut has_any = false;
    for word in words {
        let len = word.text.chars().count();
        if len == 0 {
            spans.push(None);
            continue;
        }
        if has_any {
            out.push(' ');
            char_cursor += 1;
        }
        let start = char_cursor;
        out.push_str(&word.text);
        char_cursor += len;
        spans.push(Some((start, char_cursor - 1)));
        has_any = true;
    }
    (out, spans)
}

pub(super) fn owner_word_index(
    word_char_spans: &[Option<(usize, usize)>],
    char_idx: usize,
) -> Option<usize> {
    word_char_spans
        .iter()
        .position(|span| span.is_some_and(|(start, end)| char_idx >= start && char_idx <= end))
}
