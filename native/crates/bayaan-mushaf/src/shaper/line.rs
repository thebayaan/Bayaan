//! Shaping one Mushaf line: dispatch, basmala lines and ayah line font choice.

use bayaan_models::{MushafLine, MushafLineType, MushafScript, MushafWord, VerseKey};
use rustybuzz::Feature;
use ttf_parser::Tag;

use crate::justify::{LineAlignment, PageMetrics};

use super::{
    BASMALLAH_TEXT, CharFeatureAssignment, DK_FONTSIZE, DK_SPACEWIDTH, KashidaStretchMetrics,
    MushafFont, MushafShaperSession, OpenTypeFeatureSpan, ShapedLine, build_unshaped_fallback_line,
    join_word_texts_with_spans, madina_line_width_ratio, neutral_stretch_metrics,
    shape_ayah_line_with_font, split_fallback_glyphs,
};

/// Shapes and justifies a single Mushaf line, with graceful fallback to unshaped
/// text runs when `font` is `None`.
///
/// Only `font` is at hand here, so characters it lacks are left out; [`shape_page`] draws
/// them from the Madani font.
#[allow(clippy::too_many_arguments)]
pub fn shape_mushaf_line(
    line: &MushafLine,
    page_number: u16,
    script_variant: MushafScript,
    font: Option<&MushafFont>,
    content_left: f32,
    content_width: f32,
    line_y: f32,
    line_height: f32,
    metrics: &PageMetrics,
) -> ShapedLine {
    shape_mushaf_line_with_basmala(
        line,
        page_number,
        script_variant,
        font,
        None,
        content_left,
        content_width,
        line_y,
        line_height,
        metrics,
    )
}

/// Shapes and justifies a single Mushaf line using an optional rewayah-authentic Basmala spelling.
#[allow(clippy::too_many_arguments)]
pub fn shape_mushaf_line_with_basmala(
    line: &MushafLine,
    page_number: u16,
    script_variant: MushafScript,
    font: Option<&MushafFont>,
    basmala_text: Option<&str>,
    content_left: f32,
    content_width: f32,
    line_y: f32,
    line_height: f32,
    metrics: &PageMetrics,
) -> ShapedLine {
    let mut session = font.and_then(MushafFont::start_session);
    shape_mushaf_line_with_session(
        line,
        page_number,
        script_variant,
        font,
        session.as_mut(),
        basmala_text,
        content_left,
        content_width,
        line_y,
        line_height,
        metrics,
    )
}

#[allow(clippy::too_many_arguments)]
pub(super) fn shape_mushaf_line_with_session<'a>(
    line: &MushafLine,
    page_number: u16,
    script_variant: MushafScript,
    font: Option<&'a MushafFont>,
    shaper: Option<&mut MushafShaperSession<'a>>,
    basmala_text: Option<&str>,
    content_left: f32,
    content_width: f32,
    line_y: f32,
    line_height: f32,
    metrics: &PageMetrics,
) -> ShapedLine {
    let resolved_basmala = basmala_text.unwrap_or(BASMALLAH_TEXT);
    let is_madani_line_ratio = matches!(
        script_variant,
        MushafScript::Madani1405
            | MushafScript::Madani1421
            | MushafScript::Madani1441
            | MushafScript::IndoPak
    );
    let line_width_ratio = if is_madani_line_ratio
        && (line.line_type == MushafLineType::Ayah
            || (line.line_type == MushafLineType::Basmallah && page_number <= 2))
    {
        madina_line_width_ratio(page_number, line.line_number)
    } else {
        1.0
    };

    let fallback = shaper.as_ref().and_then(|session| session.fallback);
    let mut shaped_line = match line.line_type {
        MushafLineType::SurahName => ShapedLine {
            line_number: line.line_number,
            line_type: MushafLineType::SurahName,
            alignment: LineAlignment::CenteredRtl,
            surah_number: line.surah_number,
            is_shaped: false,
            text: String::new(),
            font_family: font.map(|f| f.metrics.family_name.clone()),
            font_size: metrics.font_size,
            effective_font_size: metrics.font_size,
            ascent: metrics.font_size * 0.8,
            descent: metrics.font_size * 0.2,
            x_offset: content_left + content_width * 0.06,
            y: line_y,
            width: content_width * 0.88,
            height: line_height,
            basm_feature_enabled: false,
            stretch: neutral_stretch_metrics(content_width, line_width_ratio, metrics.font_size),
            words: Vec::new(),
            glyphs: Vec::new(),
            fallback_glyphs: Vec::new(),
            fallback_font_family: None,
        },
        MushafLineType::Basmallah if page_number <= 2 => {
            // Pages 1–2 render Basmallah as a justified narrow line (no `basm` ligature),
            // matching JustificationService.ts line 887 & SkiaLine.tsx line 138 1:1.
            let surah = line.surah_number.unwrap_or(2);
            let fallback_vk = VerseKey::new(surah, 1).unwrap_or(VerseKey { surah: 2, ayah: 1 });
            let synth_words: Vec<MushafWord> = resolved_basmala
                .split(' ')
                .enumerate()
                .map(|(i, token)| MushafWord {
                    id: 0,
                    location: format!("{surah}:0:{}", i + 1),
                    verse_key: fallback_vk,
                    position: (i + 1) as u16,
                    text: token.to_owned(),
                    is_ayah_end: false,
                    page_number,
                    line_number: line.line_number,
                })
                .collect();
            let synth_line = MushafLine {
                page_number,
                line_number: line.line_number,
                line_type: MushafLineType::Ayah,
                is_centered: line.is_centered,
                surah_number: line.surah_number,
                first_word_id: None,
                last_word_id: None,
                words: synth_words,
            };
            let mut shaped = shape_ayah_line(
                &synth_line,
                line_width_ratio,
                shaper,
                content_left,
                content_width,
                line_y,
                line_height,
                metrics,
            );
            shaped.line_type = MushafLineType::Basmallah;
            shaped.words.clear();
            for g in &mut shaped.glyphs {
                g.word_id = None;
            }
            shaped
        }
        MushafLineType::Basmallah => shape_basmala_line(
            line,
            page_number,
            shaper,
            resolved_basmala,
            content_left,
            content_width,
            line_y,
            line_height,
            metrics,
        ),
        MushafLineType::Ayah => shape_ayah_line(
            line,
            line_width_ratio,
            shaper,
            content_left,
            content_width,
            line_y,
            line_height,
            metrics,
        ),
    };
    split_fallback_glyphs(&mut shaped_line, fallback);
    shaped_line
}

#[allow(clippy::too_many_arguments)]
fn shape_basmala_line<'a>(
    line: &MushafLine,
    page_number: u16,
    shaper: Option<&mut MushafShaperSession<'a>>,
    basmala_text: &str,
    content_left: f32,
    content_width: f32,
    line_y: f32,
    line_height: f32,
    metrics: &PageMetrics,
) -> ShapedLine {
    let text = basmala_text.to_owned();
    let use_basm = page_number > 2;

    if let Some(session) = shaper {
        let loaded_font = session.font;
        let basm_supported = use_basm && loaded_font.has_feature(*b"basm");
        let features = if basm_supported {
            vec![Feature {
                tag: Tag::from_bytes(b"basm"),
                value: 1,
                start: 0,
                end: u32::MAX,
            }]
        } else {
            Vec::new()
        };

        let natural_width = session.measure_rtl_width(&text, metrics.font_size, &features);
        let font_size_ratio = if natural_width > content_width && natural_width > 0.0 {
            content_width / natural_width
        } else {
            1.0
        };
        let effective_font_size = metrics.font_size * font_size_ratio;
        let final_width = (natural_width * font_size_ratio).min(content_width);
        let x_offset = content_left + ((content_width - final_width) * 0.5).max(0.0);

        let feature_spans = if basm_supported {
            vec![OpenTypeFeatureSpan::global("basm", 1)]
        } else {
            Vec::new()
        };
        let mut glyphs = session.shape_text_rtl(&text, effective_font_size, &feature_spans);
        for g in &mut glyphs {
            g.x += x_offset;
        }

        let scale = effective_font_size / f32::from(loaded_font.metrics.units_per_em);
        let ascent = f32::from(loaded_font.metrics.ascender) * scale;
        let descent = f32::from(loaded_font.metrics.descender.unsigned_abs()) * scale;
        let default_space_px = (DK_SPACEWIDTH / DK_FONTSIZE) * effective_font_size;

        let char_features = if basm_supported {
            vec![CharFeatureAssignment {
                char_index: 0,
                tag: "basm".to_owned(),
                value: 1,
            }]
        } else {
            Vec::new()
        };

        ShapedLine {
            line_number: line.line_number,
            line_type: MushafLineType::Basmallah,
            alignment: LineAlignment::CenteredRtl,
            surah_number: line.surah_number,
            is_shaped: true,
            text,
            font_family: Some(loaded_font.metrics.family_name.clone()),
            font_size: metrics.font_size,
            effective_font_size,
            ascent,
            descent,
            x_offset,
            y: line_y,
            width: final_width,
            height: line_height,
            basm_feature_enabled: basm_supported,
            stretch: KashidaStretchMetrics {
                desired_width: content_width,
                natural_width,
                justified_width: final_width,
                font_size_ratio,
                simple_space_width: default_space_px,
                aya_space_width: default_space_px,
                simple_spacing_em: DK_SPACEWIDTH,
                aya_spacing_em: DK_SPACEWIDTH,
                line_width_ratio: 1.0,
                kashida_expansions_applied: 0,
                char_features,
            },
            words: Vec::new(),
            glyphs,
            fallback_glyphs: Vec::new(),
            fallback_font_family: None,
        }
    } else {
        let est_width = (content_width * 0.62).min(content_width);
        let x_offset = content_left + (content_width - est_width) * 0.5;
        ShapedLine {
            line_number: line.line_number,
            line_type: MushafLineType::Basmallah,
            alignment: LineAlignment::CenteredRtl,
            surah_number: line.surah_number,
            is_shaped: false,
            text,
            font_family: None,
            font_size: metrics.font_size,
            effective_font_size: metrics.font_size,
            ascent: metrics.font_size * 0.8,
            descent: metrics.font_size * 0.2,
            x_offset,
            y: line_y,
            width: est_width,
            height: line_height,
            basm_feature_enabled: use_basm,
            stretch: neutral_stretch_metrics(content_width, 1.0, metrics.font_size),
            words: Vec::new(),
            glyphs: Vec::new(),
            fallback_glyphs: Vec::new(),
            fallback_font_family: None,
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn shape_ayah_line<'a>(
    line: &MushafLine,
    line_width_ratio: f32,
    shaper: Option<&mut MushafShaperSession<'a>>,
    content_left: f32,
    content_width: f32,
    line_y: f32,
    line_height: f32,
    metrics: &PageMetrics,
) -> ShapedLine {
    let (line_text, word_char_spans) = join_word_texts_with_spans(&line.words);
    let desired_width = (content_width * line_width_ratio).max(1.0);
    // Exact parity with `justifiedSpace.ts::isNaturalWidthLine`:
    // A centered line WITHOUT a custom line-width ratio (e.g. a short surah ending
    // like 586:1) is drawn at its natural width centered on the page, never stretched.
    // Centered lines WITH a custom `line_width_ratio < 1.0` (Al-Fatiha p.1, Al-Baqarah
    // p.2, and narrow lines on pp. 600–604) ARE justified across `desired_width` and
    // centered inside `content_width`.
    let is_natural_width = line.is_centered && (line_width_ratio - 1.0).abs() < 1e-4;
    let alignment = if is_natural_width {
        LineAlignment::CenteredRtl
    } else if !line_text.contains(' ') {
        LineAlignment::RightAlignedRtl
    } else {
        LineAlignment::JustifiedRtl
    };

    if line.words.is_empty() {
        return ShapedLine {
            line_number: line.line_number,
            line_type: MushafLineType::Ayah,
            alignment,
            surah_number: line.surah_number,
            is_shaped: shaper.is_some(),
            text: line_text,
            font_family: shaper.map(|s| s.font.metrics.family_name.clone()),
            font_size: metrics.font_size,
            effective_font_size: metrics.font_size,
            ascent: metrics.font_size * 0.8,
            descent: metrics.font_size * 0.2,
            x_offset: content_left,
            y: line_y,
            width: 0.0,
            height: line_height,
            basm_feature_enabled: false,
            stretch: neutral_stretch_metrics(desired_width, line_width_ratio, metrics.font_size),
            words: Vec::new(),
            glyphs: Vec::new(),
            fallback_glyphs: Vec::new(),
            fallback_font_family: None,
        };
    }

    match shaper {
        Some(session) => shape_ayah_line_with_font(
            line,
            &line_text,
            &word_char_spans,
            alignment,
            line_width_ratio,
            desired_width,
            session,
            content_left,
            content_width,
            line_y,
            line_height,
            metrics,
        ),
        None => build_unshaped_fallback_line(
            line,
            &line_text,
            alignment,
            line_width_ratio,
            desired_width,
            content_left,
            content_width,
            line_y,
            line_height,
            metrics,
        ),
    }
}
