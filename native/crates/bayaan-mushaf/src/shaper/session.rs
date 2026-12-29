//! A `rustybuzz` shaping session: glyph placement, measuring and shaping.

use std::str::FromStr;

use rustybuzz::{BufferClusterLevel, Direction, Feature, Language, UnicodeBuffer, script};
use ttf_parser::{Face as TtfFace, Tag};

use super::{
    FATHA, HAMZA, HIGH_VOWELS, MARK_MODELS, MeasuredModel, MushafFont, OpenTypeFeatureSpan,
    PlacedGlyph, PositionedGlyph,
};

/// Per-page/per-line reusable OpenType shaping session keeping a single parsed
/// `rustybuzz::Face` and a recycled `UnicodeBuffer` across all word measurements,
/// 19-stage kashida trials, and final glyph runs (eliminating ~600–900 redundant
/// full font parses per Mushaf page).
pub(super) struct MushafShaperSession<'a> {
    pub(super) font: &'a MushafFont,
    face: rustybuzz::Face<'a>,
    arabic_lang: Option<Language>,
    buffer: Option<UnicodeBuffer>,
    rb_features_scratch: Vec<Feature>,
    /// Font that draws the characters `font` lacks.
    pub(super) fallback: Option<&'a MushafFont>,
    /// Models for the characters `font` lacks (empty for a font that has them all).
    models: Vec<MeasuredModel>,
    /// `(cluster, index into models, follows a fatha, follows a vowel to move off)` of the
    /// characters replaced in the current buffer.
    replaced: Vec<(u32, usize, bool, bool)>,
}

impl<'a> MushafShaperSession<'a> {
    pub(super) fn new(font: &'a MushafFont) -> Option<Self> {
        let face = rustybuzz::Face::from_slice(&font.bytes, font.face_index)?;
        Some(Self {
            font,
            face,
            arabic_lang: Language::from_str("ar").ok(),
            buffer: Some(UnicodeBuffer::new()),
            rb_features_scratch: Vec::with_capacity(16),
            fallback: None,
            models: Vec::new(),
            replaced: Vec::new(),
        })
    }

    /// Reserves room for the characters `font` lacks, sized for `fallback`'s glyphs.
    pub(super) fn with_fallback(mut self, fallback: Option<&'a MushafFont>) -> Self {
        self.fallback = fallback;
        if let Some(font) = fallback
            && let Ok(face) = TtfFace::parse(&font.bytes, font.face_index)
        {
            self.models = MARK_MODELS
                .iter()
                .filter_map(|rule| MeasuredModel::measure(rule, &self.face, &face))
                .collect();
        }
        self
    }

    /// Final glyph id, advance and offsets of one shaped glyph of `text`.
    #[inline]
    fn place(
        &self,
        text: &str,
        info: &rustybuzz::GlyphInfo,
        pos: &rustybuzz::GlyphPosition,
    ) -> PlacedGlyph {
        let mut placed = PlacedGlyph {
            glyph_id: info.glyph_id,
            x_advance: pos.x_advance,
            x_offset: pos.x_offset,
            y_offset: pos.y_offset,
        };
        if info.glyph_id == 0 {
            // No model for this character: give it the width of its fallback glyph,
            // never the width of the line font's "missing glyph" box.
            placed.x_advance = text
                .chars()
                .nth(info.cluster as usize)
                .and_then(|ch| self.fallback?.glyph_advance_em(ch))
                .map_or(0, |em| {
                    (em * f32::from(self.font.metrics.units_per_em)).round() as i32
                });
            return placed;
        }
        for &(cluster, model_idx, after_fatha, after_vowel) in &self.replaced {
            let model = &self.models[model_idx];
            if info.cluster == cluster && info.glyph_id == model.model_glyph {
                placed.glyph_id = 0;
                placed.x_advance += model.advance_delta;
                placed.x_offset += model.offset.0;
                placed.y_offset += model.offset.1;
                if after_fatha {
                    placed.y_offset += model.lift_over_fatha;
                }
                if after_vowel {
                    placed.x_offset += model.shift_off_vowel;
                }
                if let Some(y) = model.fixed_y {
                    placed.y_offset = y;
                }
            } else if info.cluster == cluster + 1 && Some(info.glyph_id) == model.madda_glyph {
                placed.x_offset += model.madda_shift.0;
                placed.y_offset += model.madda_shift.1;
            }
        }
        placed
    }

    #[inline]
    fn prepare_buffer(&mut self, text: &str) -> UnicodeBuffer {
        let mut buffer = self.buffer.take().unwrap_or_default();
        buffer.set_direction(Direction::RightToLeft);
        buffer.set_script(script::ARABIC);
        if let Some(ref lang) = self.arabic_lang {
            buffer.set_language(lang.clone());
        }
        buffer.set_cluster_level(BufferClusterLevel::Characters);
        self.replaced.clear();
        let (mut after_fatha, mut after_vowel) = (false, false);
        let mut previous = None;
        for (char_idx, ch) in text.chars().enumerate() {
            let model_idx = self.models.iter().position(|m| m.missing == ch);
            if let Some(idx) = model_idx {
                self.replaced
                    .push((char_idx as u32, idx, after_fatha, after_vowel));
            }
            after_fatha = ch == FATHA;
            after_vowel = HIGH_VOWELS.contains(&ch) && previous != Some(HAMZA);
            previous = Some(ch);
            buffer.add(
                model_idx.map_or(ch, |idx| self.models[idx].model),
                char_idx as u32,
            );
        }
        buffer
    }

    #[inline]
    fn shape_buffer(&self, features: &[Feature], buffer: UnicodeBuffer) -> rustybuzz::GlyphBuffer {
        if features.is_empty() {
            rustybuzz::shape_with_plan(&self.face, &self.font.default_plan, buffer)
        } else if features.len() == 1
            && features[0].tag == Tag::from_bytes(b"basm")
            && features[0].value == 1
            && features[0].start == 0
            && features[0].end == u32::MAX
            && let Some(ref basm_plan) = self.font.basm_plan
        {
            rustybuzz::shape_with_plan(&self.face, basm_plan, buffer)
        } else {
            rustybuzz::shape(&self.face, features, buffer)
        }
    }

    /// Measures the shaped RTL advance width of `text` in logical pixels at `font_size`
    /// without allocating a temporary glyph vector.
    pub(super) fn measure_rtl_width(
        &mut self,
        text: &str,
        font_size: f32,
        features: &[Feature],
    ) -> f32 {
        if text.is_empty() || font_size <= 0.0 {
            return 0.0;
        }
        let buffer = self.prepare_buffer(text);
        let glyph_buffer = self.shape_buffer(features, buffer);
        let mut total_advance = 0_i32;
        for (info, pos) in glyph_buffer
            .glyph_infos()
            .iter()
            .zip(glyph_buffer.glyph_positions())
        {
            total_advance += self.place(text, info, pos).x_advance;
        }
        self.buffer = Some(glyph_buffer.clear());
        let scale = font_size / f32::from(self.font.metrics.units_per_em);
        (total_advance as f32 * scale).max(0.0)
    }

    /// Shapes a single Arabic string into positioned glyphs at `font_size` (origin `x = 0.0`).
    ///
    /// A character the font lacks yields a glyph with id 0 at its fallback glyph's place.
    pub(super) fn shape_text_rtl(
        &mut self,
        text: &str,
        font_size: f32,
        features: &[OpenTypeFeatureSpan],
    ) -> Vec<PositionedGlyph> {
        let buffer = self.prepare_buffer(text);
        let glyph_buffer = if features.is_empty() {
            rustybuzz::shape_with_plan(&self.face, &self.font.default_plan, buffer)
        } else {
            self.rb_features_scratch.clear();
            self.rb_features_scratch
                .extend(features.iter().map(OpenTypeFeatureSpan::to_rb));
            self.shape_buffer(&self.rb_features_scratch, buffer)
        };
        let infos = glyph_buffer.glyph_infos();
        let positions = glyph_buffer.glyph_positions();
        let scale = font_size / f32::from(self.font.metrics.units_per_em);
        let mut pen_x = 0.0_f32;
        let mut out = Vec::with_capacity(infos.len());
        for (info, pos) in infos.iter().zip(positions.iter()) {
            let placed = self.place(text, info, pos);
            let x_adv = placed.x_advance as f32 * scale;
            let y_adv = pos.y_advance as f32 * scale;
            let x_off = placed.x_offset as f32 * scale;
            let y_off = placed.y_offset as f32 * scale;
            out.push(PositionedGlyph {
                glyph_id: placed.glyph_id as u16,
                cluster: info.cluster,
                x_advance: x_adv,
                y_advance: y_adv,
                x_offset: x_off,
                y_offset: y_off,
                x: pen_x + x_off,
                y: -y_off,
                word_id: None,
            });
            pen_x += x_adv;
        }
        self.buffer = Some(glyph_buffer.clear());
        out
    }
}
