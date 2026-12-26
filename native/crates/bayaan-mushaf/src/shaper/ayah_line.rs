//! Shaping and justifying an ayah line with a loaded font.

use std::collections::{BTreeMap, HashMap};

use bayaan_models::{MushafLine, MushafLineType};

use crate::justify::{LineAlignment, PageMetrics};

use super::{
    CharFeatureAssignment, DK_FONTSIZE, DK_SPACEWIDTH, JustContext, KashidaStretchMetrics,
    MushafShaperSession, OpenTypeFeatureSpan, PositionedGlyph, ShapedLine, ShapedWordRun,
    SpaceKind, WordJustState, analyze_quran_line, owner_word_index,
};

#[allow(clippy::too_many_arguments)]
pub(super) fn shape_ayah_line_with_font<'a>(
    line: &MushafLine,
    line_text: &str,
    word_char_spans: &[Option<(usize, usize)>],
    alignment: LineAlignment,
    line_width_ratio: f32,
    desired_width: f32,
    shaper: &mut MushafShaperSession<'a>,
    content_left: f32,
    content_width: f32,
    line_y: f32,
    line_height: f32,
    metrics: &PageMetrics,
) -> ShapedLine {
    let font = shaper.font;
    let analyzed = analyze_quran_line(line_text);
    let scale_dk = metrics.font_size / DK_FONTSIZE;
    let default_space_width = (f32::from(font.metrics.space_advance_units)
        / f32::from(font.metrics.units_per_em)
        * metrics.font_size)
        .max(DK_SPACEWIDTH * scale_dk * 0.5);
    let min_space_px = (1.0 / DK_FONTSIZE) * metrics.font_size; // MIN_SPACING = 1 in justifiedSpace.ts

    let total_spaces = analyzed.simple_space_count + analyzed.aya_space_count;
    // Measure FULL line width first (including Digital Khatt cross-word contextual GPOS spacing,
    // matching JustificationService.ts lines 166–179). Only measure individual words lazily if
    // `full_line_natural == 0.0` or kashida justification actually runs (`desired_width > current_line_width`).
    //
    // Note: `JustificationService.ts` measures `this.lineText` inside a default-LTR Skia
    // `Paragraph` (`lineParStyle = { textAlign: TextAlign.Left }`). Per Unicode UAX #9 Rule N2,
    // a leading BiDi-neutral Rub el Hizb (`۞`, U+06DE, Bidi class `ON`) at index 0 resolves to
    // its own isolated LTR run before the RTL Arabic run (690 em instead of 790 em in Digital
    // Khatt V1/V2 — omitting the +100 em contextual GPOS kern against the following Arabic
    // letter during justification budget measurement), while at render time (`SkiaLine.tsx`,
    // `TextDirection.RTL`) the full RTL word shapes together and `spaceFitExtra` absorbs the
    // 100 em delta across spaces. Matching this exact measurement reproduces Page 42 Line 1
    // (`۞تِلْكَ ...`) and all other Rub el Hizb opening lines glyph-for-glyph.
    let full_line_natural = if let Some(rest) = line_text.strip_prefix('\u{06DE}') {
        shaper.measure_rtl_width("\u{06DE}", metrics.font_size, &[])
            + shaper.measure_rtl_width(rest, metrics.font_size, &[])
    } else {
        shaper.measure_rtl_width(line_text, metrics.font_size, &[])
    };
    let mut cached_word_states: Option<Vec<WordJustState>> = None;
    let natural_width = if full_line_natural > 0.0 {
        full_line_natural
    } else {
        let mut states = Vec::with_capacity(analyzed.words.len());
        let mut sum_word_widths = 0.0_f32;
        for w in &analyzed.words {
            let w_px = shaper.measure_rtl_width(&w.text, metrics.font_size, &[]);
            sum_word_widths += w_px;
            states.push(WordJustState {
                width: w_px,
                applied_kashidas: HashMap::new(),
            });
        }
        cached_word_states = Some(states);
        sum_word_widths + default_space_width * (total_spaces as f32)
    };
    let diff = desired_width - natural_width;

    let mut font_size_ratio = 1.0_f32;
    let mut simple_space_width = default_space_width;
    let mut aya_space_width = default_space_width;
    let mut char_features_map: BTreeMap<usize, Vec<(&'static str, u32)>> = BTreeMap::new();
    let mut expansions_applied = 0_u16;

    let should_justify = alignment == LineAlignment::JustifiedRtl && total_spaces > 0;
    let mut is_widened = false;

    if diff > 0.0 && should_justify {
        is_widened = true;
        // Step 1: initial space elasticity (matches JustificationService.ts lines 186–204).
        // The budget is based on the fixed SPACEWIDTH, not the font's own space, which is
        // twice as wide in the IndoPak font.
        let elastic_space_width = DK_SPACEWIDTH * scale_dk;
        let max_stretch_simple = elastic_space_width * 0.5;
        let max_stretch_aya = elastic_space_width * 2.0;
        let max_stretch = max_stretch_simple * (analyzed.simple_space_count as f32)
            + max_stretch_aya * (analyzed.aya_space_count as f32);

        let stretch = diff.min(max_stretch);
        let space_ratio = if max_stretch > 0.0 {
            stretch / max_stretch
        } else {
            0.0
        };
        simple_space_width = default_space_width + space_ratio * max_stretch_simple;
        aya_space_width = default_space_width + space_ratio * max_stretch_aya;
        let mut current_line_width = natural_width + stretch;

        // Step 2: OpenType kashida & alternate expansion when the font supports `cv01`.
        if desired_width > current_line_width && font.has_feature(*b"cv01") {
            let word_states = cached_word_states.unwrap_or_else(|| {
                analyzed
                    .words
                    .iter()
                    .map(|w| WordJustState {
                        width: shaper.measure_rtl_width(&w.text, metrics.font_size, &[]),
                        applied_kashidas: HashMap::new(),
                    })
                    .collect()
            });
            let mut ctx = JustContext {
                shaper,
                font_size: metrics.font_size,
                analyzed: &analyzed,
                desired_width,
                text_line_width: current_line_width,
                word_states,
                char_features: BTreeMap::new(),
                rb_features_scratch: Vec::with_capacity(8),
                expansions_applied: 0,
            };
            ctx.apply_experimental_just();
            current_line_width = ctx.text_line_width;
            expansions_applied = ctx.expansions_applied;
            char_features_map = ctx.char_features;
        }

        // Step 3: distribute any leftover deficit (or slight overshoot) evenly across spaces
        // (matching JustificationService.ts lines 219–222 + justifiedSpace.ts MIN_SPACING).
        let add_to_space = (desired_width - current_line_width) / (total_spaces as f32);
        simple_space_width = (simple_space_width + add_to_space).max(min_space_px);
        aya_space_width = (aya_space_width + add_to_space).max(min_space_px);
    } else if diff < 0.0 && natural_width > 0.0 {
        // Line overflows desired_width: scale font size down uniformly so nothing clips.
        font_size_ratio = (desired_width / natural_width).clamp(0.4, 1.0);
        simple_space_width = default_space_width * font_size_ratio;
        aya_space_width = default_space_width * font_size_ratio;
    }

    let mut effective_font_size = metrics.font_size * font_size_ratio;
    let mut shaped_words = Vec::with_capacity(line.words.len());
    let mut all_glyphs: Vec<PositionedGlyph> = Vec::new();
    let justified_width: f32;
    let line_x_offset: f32;

    if is_widened {
        // Widened line (matches SkiaLine.tsx: spaces are set at custom widths so each
        // whitespace-delimited token in `analyzed.words` is shaped independently, followed
        // by the `spaceFitExtra` final fit pass so drawn width matches `desired_width`
        // within 0.25pt). Shaping `analyzed.words` (rather than zipping `line.words` 1:1)
        // preserves exact char-feature alignment and justified `aya_space_width` even when
        // a `MushafWord` slot contains an embedded space (e.g. Warsh `1:7:4` `"عَلَي۟هِم۟ ۝٦"`).
        let mut raw_token_runs: Vec<(Vec<PositionedGlyph>, Vec<OpenTypeFeatureSpan>, f32)> =
            Vec::with_capacity(analyzed.words.len());
        let mut drawn_tokens_sum = 0.0_f32;

        for wi in &analyzed.words {
            let mut token_features = Vec::new();
            for line_c in wi.start_char..=wi.end_char {
                if let Some(feats) = char_features_map.get(&line_c) {
                    let rel = line_c - wi.start_char;
                    for &(tag, val) in feats {
                        token_features.push(OpenTypeFeatureSpan::for_char(tag, val, rel));
                    }
                }
            }

            let token_glyphs =
                shaper.shape_text_rtl(&wi.text, effective_font_size, &token_features);
            let measured_w: f32 = token_glyphs.iter().map(|g| g.x_advance).sum();
            drawn_tokens_sum += measured_w;
            raw_token_runs.push((token_glyphs, token_features, measured_w));
        }

        // Final fit pass (`SkiaLine.tsx` lines 270–285, `spaceFitExtra`):
        // absorbs any difference between full-line contextual spacing and per-token shaping.
        let initial_drawn_width = drawn_tokens_sum
            + simple_space_width * (analyzed.simple_space_count as f32)
            + aya_space_width * (analyzed.aya_space_count as f32);
        let residue = desired_width - initial_drawn_width;
        if total_spaces > 0 && residue.abs() > 0.25 {
            let space_extra = residue / (total_spaces as f32);
            simple_space_width = (simple_space_width + space_extra).max(min_space_px);
            aya_space_width = (aya_space_width + space_extra).max(min_space_px);
        }

        justified_width = drawn_tokens_sum
            + simple_space_width * (analyzed.simple_space_count as f32)
            + aya_space_width * (analyzed.aya_space_count as f32);

        let right_margin = (content_width - desired_width) * 0.5;
        line_x_offset =
            (content_left + content_width - right_margin - justified_width).max(content_left);

        let mut cursor_right = line_x_offset + justified_width;
        let mut token_glyph_groups: Vec<Vec<PositionedGlyph>> =
            Vec::with_capacity(analyzed.words.len());
        let mut per_word_glyph_groups: Vec<Vec<Vec<PositionedGlyph>>> =
            vec![Vec::new(); line.words.len()];
        let mut per_word_features: Vec<Vec<OpenTypeFeatureSpan>> =
            vec![Vec::new(); line.words.len()];
        let mut per_word_bounds: Vec<(f32, f32)> =
            vec![(f32::INFINITY, f32::NEG_INFINITY); line.words.len()];

        for (token_idx, (wi, (mut token_glyphs, token_features, token_w))) in
            analyzed.words.iter().zip(raw_token_runs).enumerate()
        {
            let token_left = cursor_right - token_w;
            let line_char_offset = wi.start_char as u32;
            let owner_idx = owner_word_index(word_char_spans, wi.start_char);
            let owner_word_id = owner_idx.map(|idx| line.words[idx].id);

            for g in &mut token_glyphs {
                g.x += token_left;
                g.cluster += line_char_offset;
                g.word_id = owner_word_id;
            }

            if let Some(word_idx) = owner_idx {
                let bounds = &mut per_word_bounds[word_idx];
                bounds.0 = bounds.0.min(token_left);
                bounds.1 = bounds.1.max(token_left + token_w);

                let word_start = word_char_spans[word_idx].map_or(wi.start_char, |(s, _)| s);
                let token_rel_to_word = (wi.start_char.saturating_sub(word_start)) as u32;
                for mut feat in token_features {
                    if feat.end_char != u32::MAX {
                        feat.start_char = feat.start_char.saturating_add(token_rel_to_word);
                        feat.end_char = feat.end_char.saturating_add(token_rel_to_word);
                    }
                    per_word_features[word_idx].push(feat);
                }

                per_word_glyph_groups[word_idx].push(token_glyphs.clone());
            }

            token_glyph_groups.push(token_glyphs);

            let next_start = analyzed
                .words
                .get(token_idx + 1)
                .map_or(analyzed.chars.len(), |next| next.start_char);
            let mut gap_after = 0.0_f32;
            for space_idx in (wi.end_char + 1)..next_start {
                if let Some(kind) = analyzed.spaces.get(&space_idx) {
                    gap_after += match kind {
                        SpaceKind::Aya => aya_space_width,
                        SpaceKind::Simple => simple_space_width,
                    };
                }
            }
            cursor_right = token_left - gap_after;
        }

        for group in token_glyph_groups.into_iter().rev() {
            all_glyphs.extend(group);
        }

        for (word_idx, ((mushaf_word, glyph_groups), features)) in line
            .words
            .iter()
            .zip(per_word_glyph_groups)
            .zip(per_word_features)
            .enumerate()
        {
            let (min_x, max_x) = per_word_bounds[word_idx];
            let (wx, ww) = if min_x.is_finite() && max_x >= min_x {
                (min_x, (max_x - min_x).max(0.0))
            } else {
                (line_x_offset, 0.0)
            };
            let mut word_glyphs = Vec::new();
            for group in glyph_groups.into_iter().rev() {
                word_glyphs.extend(group);
            }
            shaped_words.push(ShapedWordRun {
                word_id: mushaf_word.id,
                verse_key: mushaf_word.verse_key,
                position: mushaf_word.position,
                text: mushaf_word.text.clone(),
                is_ayah_end: mushaf_word.is_ayah_end,
                x: wx,
                width: ww,
                glyphs: word_glyphs,
                features,
            });
        }
    } else {
        // Shrunk, natural-width centered, or single-word line:
        // Shape the ENTIRE `line_text` in a single HarfBuzz/rustybuzz run so spaces stay
        // in the words' runs and Digital Khatt cross-word contextual GPOS stays 100% intact
        // (matching SkiaLine.tsx + justifiedSpace.ts::fitWordSize 1:1).
        let mut line_glyphs = shaper.shape_text_rtl(line_text, effective_font_size, &[]);
        let mut drawn_width: f32 = line_glyphs.iter().map(|g| g.x_advance).sum();

        if should_justify && drawn_width > 0.0 && (desired_width - drawn_width).abs() > 0.25 {
            effective_font_size = (effective_font_size * (desired_width / drawn_width))
                .clamp(metrics.font_size * 0.4, metrics.font_size * 1.05);
            font_size_ratio = effective_font_size / metrics.font_size;
            simple_space_width = default_space_width * font_size_ratio;
            aya_space_width = default_space_width * font_size_ratio;
            line_glyphs = shaper.shape_text_rtl(line_text, effective_font_size, &[]);
            drawn_width = line_glyphs.iter().map(|g| g.x_advance).sum();
        }

        justified_width = drawn_width;
        line_x_offset = match alignment {
            LineAlignment::CenteredRtl => {
                content_left + ((content_width - justified_width) * 0.5).max(0.0)
            }
            LineAlignment::JustifiedRtl | LineAlignment::RightAlignedRtl => {
                let right_margin = (content_width - desired_width) * 0.5;
                (content_left + content_width - right_margin - justified_width).max(content_left)
            }
        };

        // Map each glyph cluster back to its owning MushafWord via `word_char_spans`
        // (preserving exact ownership even when a MushafWord contains embedded spaces).
        let mut per_word_glyphs: Vec<Vec<PositionedGlyph>> = vec![Vec::new(); line.words.len()];
        let mut per_word_bounds: Vec<(f32, f32)> =
            vec![(f32::INFINITY, f32::NEG_INFINITY); line.words.len()];

        for mut g in line_glyphs {
            g.x += line_x_offset;
            let c = g.cluster as usize;
            if let Some(word_idx) = owner_word_index(word_char_spans, c)
                && let Some(mushaf_word) = line.words.get(word_idx)
            {
                g.word_id = Some(mushaf_word.id);
                let gx0 = g.x;
                let gx1 = g.x + g.x_advance.max(0.0);
                let bounds = &mut per_word_bounds[word_idx];
                bounds.0 = bounds.0.min(gx0);
                bounds.1 = bounds.1.max(gx1);
                per_word_glyphs[word_idx].push(g.clone());
            }
            all_glyphs.push(g);
        }

        for (word_idx, (mushaf_word, word_glyphs)) in
            line.words.iter().zip(per_word_glyphs).enumerate()
        {
            let (min_x, max_x) = per_word_bounds[word_idx];
            let (wx, ww) = if min_x.is_finite() && max_x >= min_x {
                (min_x, (max_x - min_x).max(0.0))
            } else {
                (line_x_offset, 0.0)
            };
            shaped_words.push(ShapedWordRun {
                word_id: mushaf_word.id,
                verse_key: mushaf_word.verse_key,
                position: mushaf_word.position,
                text: mushaf_word.text.clone(),
                is_ayah_end: mushaf_word.is_ayah_end,
                x: wx,
                width: ww,
                glyphs: word_glyphs,
                features: Vec::new(),
            });
        }
    }

    let em_scale = effective_font_size / f32::from(font.metrics.units_per_em);
    let ascent = f32::from(font.metrics.ascender) * em_scale;
    let descent = f32::from(font.metrics.descender.unsigned_abs()) * em_scale;

    let dk_scale = (effective_font_size / DK_FONTSIZE).max(1e-6);
    let char_features: Vec<CharFeatureAssignment> = char_features_map
        .into_iter()
        .flat_map(|(idx, feats)| {
            feats
                .into_iter()
                .map(move |(tag, value)| CharFeatureAssignment {
                    char_index: idx as u32,
                    tag: tag.to_owned(),
                    value,
                })
        })
        .collect();

    ShapedLine {
        line_number: line.line_number,
        line_type: MushafLineType::Ayah,
        alignment,
        surah_number: line.surah_number,
        is_shaped: true,
        text: line_text.to_owned(),
        font_family: Some(font.metrics.family_name.clone()),
        font_size: metrics.font_size,
        effective_font_size,
        ascent,
        descent,
        x_offset: line_x_offset,
        y: line_y,
        width: justified_width,
        height: line_height,
        basm_feature_enabled: false,
        stretch: KashidaStretchMetrics {
            desired_width,
            natural_width,
            justified_width,
            font_size_ratio,
            simple_space_width,
            aya_space_width,
            simple_spacing_em: simple_space_width / dk_scale,
            aya_spacing_em: aya_space_width / dk_scale,
            line_width_ratio,
            kashida_expansions_applied: expansions_applied,
            char_features,
        },
        words: shaped_words,
        glyphs: all_glyphs,
        fallback_glyphs: Vec::new(),
        fallback_font_family: None,
    }
}
