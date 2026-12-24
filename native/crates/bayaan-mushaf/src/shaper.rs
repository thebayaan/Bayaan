//! Pure-Rust OpenType shaping (`rustybuzz` + `ttf-parser`) and Digital Khatt
//! kashida justification engine.
//!
//! Zero C++ build dependencies (100% NDK-safe for Android `arm64-v8a`/`x86_64`
//! and iOS/macOS). Shapes Arabic Mushaf lines for Digital Khatt
//! (`DigitalKhatt*.otf`) and IndoPak (`DigitalKhattIndoPak.otf`) fonts into
//! positioned glyph runs with exact kashida/alternate justification metrics,
//! while gracefully falling back to unshaped text runs when a font file has not
//! been loaded yet.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::fs;
use std::path::Path;
use std::str::FromStr;
use std::sync::Arc;

use bayaan_models::{
    BayaanError, BayaanResult, MushafLine, MushafLineType, MushafRenderer, MushafScript,
    MushafWord, PageLayout, RewayahId, VerseKey,
};
use rustybuzz::{
    BufferClusterLevel, Direction, Feature, Language, ShapePlan, UnicodeBuffer, script,
};
use serde::{Deserialize, Serialize};
use ttf_parser::{Face as TtfFace, Tag};

use crate::justify::{
    LineAlignment, PageGeometry, PageMetrics, estimate_word_width, layout_page_geometry_with_widths,
};
use crate::rewayah_overlays::RewayahBasmalaOverlay;

/// Canonical Digital Khatt reference coordinate constants (matching Bayaan's `QuranTextService.ts`).
pub const DK_PAGE_WIDTH: f32 = 17_000.0;
pub const DK_INTERLINE: f32 = 1_800.0;
pub const DK_TOP: f32 = 200.0;
pub const DK_MARGIN: f32 = 400.0;
pub const DK_FONTSIZE: f32 = 1_000.0;
pub const DK_SPACEWIDTH: f32 = 100.0;

/// Canonical Basmala text rendered on `MushafLineType::Basmallah` lines (matching `DigitalKhattDataService.ts`).
pub const BASMALLAH_TEXT: &str = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ";

const DUAL_JOIN_LETTERS: &str = "بتثجحخسشصضطظعغفقكلمنهيئى";
const RIGHT_NO_JOIN_LETTERS: &str = "ادذرزوؤأٱإءة";
const FINAL_ASCENDANT_LETTERS: &str = "آادذٱأإكلهة";
const KASHIDA_RIGHT_LETTERS: &str = "بتثنيئجحخسشصضطظعغفقمه";
const KASHIDA_LEFT_WITHOUT_RZ: &str = "ئبتثنيجحخطظعغفقةلم";
const BEH_LEFT_PAIR_FIRST: &str = "بتثنيسشصض";
const BEH_LEFT_PAIR_SECOND: &str = "بتثنيم";

/// Font slot role in [`FontRegistry`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum MushafFontRole {
    /// Primary Madani / Digital Khatt V2 font (`DigitalKhattFont.otf`).
    DigitalKhattV2,
    /// Legacy 1405H Madani / Digital Khatt V1 font (`DigitalKhattQuranicV1.otf`).
    DigitalKhattV1,
    /// IndoPak Nastaleeq Digital Khatt font (`DigitalKhattIndoPak.otf`).
    IndoPak,
    /// Ornamental Surah divider frame font (`quran-common.ttf`, glyph `U+E000`).
    QuranCommon,
    /// King Fahd Complex QCF surah-name calligraphy font (`surah-name-qcf.ttf`).
    SurahNameQcf,
    /// V4 ligature-based surah-name calligraphy font (`surah-name-v4.ttf`).
    SurahNameV4,
}

impl MushafFontRole {
    /// Returns the preferred text-shaping font role for a [`MushafScript`].
    pub const fn for_script(script_variant: MushafScript) -> Self {
        match script_variant {
            MushafScript::IndoPak => Self::IndoPak,
            MushafScript::Madani1405 => Self::DigitalKhattV1,
            MushafScript::Madani1421
            | MushafScript::Madani1441
            | MushafScript::QcfV1
            | MushafScript::QcfV2 => Self::DigitalKhattV2,
        }
    }

    /// Returns the preferred text-shaping font role for `(script, rewayah)`, enforcing
    /// Hafs-only gating on IndoPak (`non-Hafs` falls back to `DigitalKhattV2`).
    pub const fn for_script_and_rewayah(script_variant: MushafScript, rewayah: RewayahId) -> Self {
        if !matches!(rewayah, RewayahId::Hafs)
            && matches!(script_variant, MushafScript::IndoPak | MushafScript::QcfV2)
        {
            return Self::DigitalKhattV2;
        }
        Self::for_script(script_variant)
    }

    /// Returns the preferred Digital Khatt shaping font role for `(renderer, rewayah)`
    /// (`mushafSettingsStore.ts::getDkFontFamily` 1:1 parity).
    pub const fn for_renderer_and_rewayah(renderer: MushafRenderer, rewayah: RewayahId) -> Self {
        match renderer.effective_for_rewayah(rewayah) {
            MushafRenderer::DkV1 => Self::DigitalKhattV1,
            MushafRenderer::DkIndopak => Self::IndoPak,
            MushafRenderer::DkV2 | MushafRenderer::QcfV2 => Self::DigitalKhattV2,
        }
    }
}

/// Parsed OpenType font metrics and feature capability summary.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct FontMetrics {
    pub family_name: String,
    pub units_per_em: u16,
    pub ascender: i16,
    pub descender: i16,
    pub line_gap: i16,
    /// Advance width of ASCII space `' '` in font design units (fallback `units_per_em / 4`).
    pub space_advance_units: u16,
    /// Distinct 4-byte OpenType GSUB/GPOS feature tags present in this font (sorted).
    pub opentype_features: Vec<String>,
}

impl FontMetrics {
    /// Returns true if the font declares the given 4-byte OpenType feature tag (e.g. `b"cv01"` or `b"basm"`).
    pub fn has_feature(&self, tag: [u8; 4]) -> bool {
        let Ok(tag_str) = std::str::from_utf8(&tag) else {
            return false;
        };
        self.opentype_features
            .binary_search_by(|s| s.as_str().cmp(tag_str))
            .is_ok()
    }
}

/// Thread-safe, zero-C++ OpenType font container backed by `ttf-parser` and `rustybuzz`.
#[derive(Clone)]
pub struct MushafFont {
    bytes: Arc<Vec<u8>>,
    face_index: u32,
    metrics: FontMetrics,
    /// Pre-compiled reusable `rustybuzz::ShapePlan` for `(RTL, ARABIC, "ar", &[])`.
    default_plan: Arc<ShapePlan>,
    /// Pre-compiled reusable `rustybuzz::ShapePlan` for global `basm=1` (when supported).
    basm_plan: Option<Arc<ShapePlan>>,
}

impl std::fmt::Debug for MushafFont {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("MushafFont")
            .field("face_index", &self.face_index)
            .field("metrics", &self.metrics)
            .finish_non_exhaustive()
    }
}

impl MushafFont {
    /// Parses and validates OpenType/TrueType font bytes in memory.
    pub fn from_bytes(bytes: Vec<u8>, face_index: u32) -> BayaanResult<Self> {
        let face = TtfFace::parse(&bytes, face_index).map_err(|err| BayaanError::IoError {
            message: format!("invalid OpenType font data (face {face_index}): {err}"),
        })?;
        // Verify rustybuzz can construct a face on these bytes and pre-compile reusable ShapePlans.
        let Some(rb_face) = rustybuzz::Face::from_slice(&bytes, face_index) else {
            return Err(BayaanError::IoError {
                message: format!("rustybuzz failed to initialize font face {face_index}"),
            });
        };

        let units_per_em = face.units_per_em().max(1);
        let ascender = face.ascender();
        let descender = face.descender();
        let line_gap = face.line_gap();

        let family_name = face
            .names()
            .into_iter()
            .find(|n| n.name_id == ttf_parser::name_id::FAMILY && n.is_unicode())
            .and_then(|n| n.to_string())
            .or_else(|| {
                face.names()
                    .into_iter()
                    .find(|n| n.name_id == ttf_parser::name_id::POST_SCRIPT_NAME && n.is_unicode())
                    .and_then(|n| n.to_string())
            })
            .unwrap_or_else(|| "UnknownMushafFont".to_owned());

        let space_advance_units = face
            .glyph_index(' ')
            .and_then(|gid| face.glyph_hor_advance(gid))
            .unwrap_or(units_per_em / 4);

        let mut feature_set = HashSet::new();
        if let Some(gsub) = face.tables().gsub {
            for feature in gsub.features {
                feature_set.insert(feature.tag.to_string());
            }
        }
        if let Some(gpos) = face.tables().gpos {
            for feature in gpos.features {
                feature_set.insert(feature.tag.to_string());
            }
        }
        let mut opentype_features: Vec<String> = feature_set.into_iter().collect();
        opentype_features.sort();

        let arabic_lang = Language::from_str("ar").ok();
        let default_plan = Arc::new(ShapePlan::new(
            &rb_face,
            Direction::RightToLeft,
            Some(script::ARABIC),
            arabic_lang.as_ref(),
            &[],
        ));
        let metrics = FontMetrics {
            family_name,
            units_per_em,
            ascender,
            descender,
            line_gap,
            space_advance_units,
            opentype_features,
        };
        let basm_plan = if metrics.has_feature(*b"basm") {
            let basm_feat = [Feature {
                tag: Tag::from_bytes(b"basm"),
                value: 1,
                start: 0,
                end: u32::MAX,
            }];
            Some(Arc::new(ShapePlan::new(
                &rb_face,
                Direction::RightToLeft,
                Some(script::ARABIC),
                arabic_lang.as_ref(),
                &basm_feat,
            )))
        } else {
            None
        };

        Ok(Self {
            bytes: Arc::new(bytes),
            face_index,
            metrics,
            default_plan,
            basm_plan,
        })
    }

    /// Loads an OpenType/TrueType font file from disk.
    pub fn from_file(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let path_ref = path.as_ref();
        let bytes = fs::read(path_ref).map_err(|err| BayaanError::IoError {
            message: format!("failed to read font '{}': {err}", path_ref.display()),
        })?;
        Self::from_bytes(bytes, 0)
    }

    /// Returns parsed OpenType font metrics and feature list.
    pub fn metrics(&self) -> &FontMetrics {
        &self.metrics
    }

    /// Returns true if the font supports the 4-byte OpenType feature tag.
    pub fn has_feature(&self, tag: [u8; 4]) -> bool {
        self.metrics.has_feature(tag)
    }

    /// Returns true if the font's `cmap` maps `ch` to a glyph ID.
    pub fn has_glyph(&self, ch: char) -> bool {
        TtfFace::parse(&self.bytes, self.face_index)
            .ok()
            .and_then(|face| face.glyph_index(ch))
            .is_some()
    }

    /// Returns the horizontal advance of `ch` in em units (`advance / units_per_em`).
    pub fn glyph_advance_em(&self, ch: char) -> Option<f32> {
        let face = TtfFace::parse(&self.bytes, self.face_index).ok()?;
        let gid = face.glyph_index(ch)?;
        let adv = face.glyph_hor_advance(gid)?;
        Some(f32::from(adv) / f32::from(self.metrics.units_per_em))
    }

    /// Creates a reusable shaping session holding a single parsed `rustybuzz::Face`
    /// and a recycled `UnicodeBuffer` to avoid re-parsing the 2.5 MB OpenType font tables
    /// on every word or kashida trial.
    fn start_session(&self) -> Option<MushafShaperSession<'_>> {
        MushafShaperSession::new(self)
    }

    /// Measures the shaped RTL advance width of `text` in logical pixels at `font_size`.
    pub fn measure_rtl_width(&self, text: &str, font_size: f32, features: &[Feature]) -> f32 {
        if text.is_empty() || font_size <= 0.0 {
            return 0.0;
        }
        let Some(mut session) = self.start_session() else {
            return 0.0;
        };
        session.measure_rtl_width(text, font_size, features)
    }

    /// Shapes a single Arabic string into positioned glyphs at `font_size` (origin `x = 0.0`).
    ///
    /// Characters the font has no glyph for are left out.
    pub fn shape_text_rtl(
        &self,
        text: &str,
        font_size: f32,
        features: &[OpenTypeFeatureSpan],
    ) -> Vec<PositionedGlyph> {
        let Some(mut session) = self.start_session() else {
            return Vec::new();
        };
        let mut glyphs = session.shape_text_rtl(text, font_size, features);
        glyphs.retain(|g| g.glyph_id != 0);
        glyphs
    }
}

/// How a mark the line font may lack is laid out (see [`MARK_MODELS`]).
struct MarkModel {
    missing: char,
    /// Mark of the same kind that the line font has. It is shaped in place of
    /// `missing`, so the line font's own anchors, stacking and reserved widths
    /// decide where the mark goes.
    model: char,
    /// Width and height of the model's ink above and right of its origin, in 1/1000 em.
    /// Written down because `ttf-parser` cannot read the outlines of this font (CFF2
    /// without a variation store).
    model_ink: (f32, f32),
    /// The mark hangs below its letter: align the tops of the ink, not the bottoms.
    below: bool,
    /// The character takes its own slot in the line instead of sitting on a letter.
    spacing: bool,
    /// Extra displacement from the model's place, in 1/1000 em (`+y` up).
    nudge: (f32, f32),
    /// Lift over a fatha written before the mark, in 1/1000 em, for a model that the
    /// line font anchors to the letter whether or not a fatha is there already.
    lift_over_fatha: f32,
}

impl MarkModel {
    const fn above(missing: char, model: char, model_ink: (f32, f32)) -> Self {
        Self {
            missing,
            model,
            model_ink,
            below: false,
            spacing: false,
            nudge: (0.0, 0.0),
            lift_over_fatha: 0.0,
        }
    }
}

/// The marks of the Hafs words that `DigitalKhattIndoPak.otf` has no glyph for.
///
/// Every model has the joining type and the bidi class of the character it stands
/// for, so the letters around it join as they would around the character itself.
const MARK_MODELS: [MarkModel; 8] = [
    // Small waw: small yeh is the other spacing letter of the same kind.
    MarkModel {
        spacing: true,
        ..MarkModel::above('\u{06E5}', '\u{06E6}', (538.0, 378.0))
    },
    // Waqf sign "qaf-lam-alef maksura": "sad-lam-alef maksura".
    MarkModel::above('\u{06D7}', '\u{06D6}', (373.0, 309.0)),
    // Rectangular zero and filled dot: small high rounded zero. The dot also follows a
    // fatha (12:11), over which the font puts a madda 224 units higher.
    MarkModel::above('\u{06E0}', '\u{06DF}', (191.0, 230.0)),
    MarkModel {
        lift_over_fatha: 224.0,
        ..MarkModel::above('\u{06EC}', '\u{06DF}', (191.0, 230.0))
    },
    // Small high yeh over a tatweel. The font leaves its small high noon
    // unanchored there, and anchors the rounded zero.
    MarkModel::above('\u{06E7}', '\u{06DF}', (191.0, 230.0)),
    // Dot and small seen below: kasra.
    MarkModel {
        below: true,
        ..MarkModel::above('\u{065C}', '\u{0650}', (258.0, 226.0))
    },
    MarkModel {
        below: true,
        ..MarkModel::above('\u{06E3}', '\u{0650}', (258.0, 226.0))
    },
    // Small high waw (17:7 only). The superscript alef opens the seen for it;
    // the waw itself sits beside the damma, right above the stroke.
    MarkModel {
        nudge: (-230.0, -383.0),
        ..MarkModel::above('\u{08F3}', '\u{0670}', (106.0, 283.0))
    },
];

/// Madda, the one mark that stacks on a small waw.
const MADDA: char = '\u{0653}';
const FATHA: char = '\u{064E}';

/// A [`MarkModel`] measured for one line font and one fallback font, in the
/// line font's design units (`+y` up).
struct MeasuredModel {
    missing: char,
    model: char,
    model_glyph: u32,
    madda_glyph: Option<u32>,
    /// Added to the model's advance to reserve the fallback glyph's own width.
    advance_delta: i32,
    /// From the model's origin to the fallback glyph's origin.
    offset: (i32, i32),
    /// Displacement of a madda that the line font stacked on the model.
    madda_shift: (i32, i32),
    lift_over_fatha: i32,
}

impl MeasuredModel {
    /// Returns `None` when the line font has the character itself, or when either
    /// font cannot supply its part.
    fn measure(rule: &MarkModel, line: &TtfFace<'_>, fallback: &TtfFace<'_>) -> Option<Self> {
        if line.glyph_index(rule.missing).is_some() {
            return None;
        }
        let model_glyph = line.glyph_index(rule.model)?;
        let glyph = fallback.glyph_index(rule.missing)?;
        let ink = fallback.glyph_bounding_box(glyph)?;
        let upem = f32::from(line.units_per_em());
        let scale = upem / f32::from(fallback.units_per_em().max(1));

        let model_center = rule.model_ink.0 * 0.5 * upem / 1000.0;
        let model_top = rule.model_ink.1 * upem / 1000.0;
        let center = (f32::from(ink.x_min) + f32::from(ink.x_max)) * 0.5 * scale;
        let (mut dx, mut dy) = if rule.spacing {
            (0.0, 0.0)
        } else if rule.below {
            (
                model_center - center,
                model_top - f32::from(ink.y_max) * scale,
            )
        } else {
            (model_center - center, -f32::from(ink.y_min) * scale)
        };
        dx += rule.nudge.0 * upem / 1000.0;
        dy += rule.nudge.1 * upem / 1000.0;

        let advance_delta = if rule.spacing {
            f32::from(fallback.glyph_hor_advance(glyph)?) * scale
                - f32::from(line.glyph_hor_advance(model_glyph)?)
        } else {
            0.0
        };
        Some(Self {
            missing: rule.missing,
            model: rule.model,
            model_glyph: u32::from(model_glyph.0),
            madda_glyph: line.glyph_index(MADDA).map(|gid| u32::from(gid.0)),
            advance_delta: advance_delta.round() as i32,
            offset: (dx.round() as i32, dy.round() as i32),
            madda_shift: (
                (center + dx - model_center).round() as i32,
                (f32::from(ink.y_max) * scale + dy - model_top).round() as i32,
            ),
            lift_over_fatha: (rule.lift_over_fatha * upem / 1000.0).round() as i32,
        })
    }
}

/// One shaped glyph after [`MushafShaperSession::place`], in design units.
struct PlacedGlyph {
    /// `0` marks the slot of a character the line font lacks; [`split_fallback_glyphs`]
    /// takes these out of the finished line.
    glyph_id: u32,
    x_advance: i32,
    x_offset: i32,
    y_offset: i32,
}

/// Moves the slots of characters the line font lacks from the line's and its words'
/// glyphs to [`ShapedLine::fallback_glyphs`], with the glyph ids of `fallback`.
/// Without a fallback font (or a glyph in it) the slots are dropped.
fn split_fallback_glyphs(line: &mut ShapedLine, fallback: Option<&MushafFont>) {
    if line.glyphs.iter().all(|g| g.glyph_id != 0) {
        return;
    }
    for word in &mut line.words {
        word.glyphs.retain(|g| g.glyph_id != 0);
    }
    let (kept, slots): (Vec<_>, Vec<_>) = std::mem::take(&mut line.glyphs)
        .into_iter()
        .partition(|g| g.glyph_id != 0);
    line.glyphs = kept;

    let Some(font) = fallback else {
        return;
    };
    let Ok(face) = TtfFace::parse(&font.bytes, font.face_index) else {
        return;
    };
    let chars: Vec<char> = line.text.chars().collect();
    line.fallback_glyphs = slots
        .into_iter()
        .filter_map(|mut slot| {
            let ch = *chars.get(slot.cluster as usize)?;
            slot.glyph_id = face.glyph_index(ch)?.0;
            Some(slot)
        })
        .collect();
    if !line.fallback_glyphs.is_empty() {
        line.fallback_font_family = Some(font.metrics.family_name.clone());
    }
}

/// Per-page/per-line reusable OpenType shaping session keeping a single parsed
/// `rustybuzz::Face` and a recycled `UnicodeBuffer` across all word measurements,
/// 19-stage kashida trials, and final glyph runs (eliminating ~600–900 redundant
/// full font parses per Mushaf page).
struct MushafShaperSession<'a> {
    font: &'a MushafFont,
    face: rustybuzz::Face<'a>,
    arabic_lang: Option<Language>,
    buffer: Option<UnicodeBuffer>,
    rb_features_scratch: Vec<Feature>,
    /// Font that draws the characters `font` lacks.
    fallback: Option<&'a MushafFont>,
    /// Models for the characters `font` lacks (empty for a font that has them all).
    models: Vec<MeasuredModel>,
    /// `(cluster, index into models, follows a fatha)` of the characters replaced in the
    /// current buffer.
    replaced: Vec<(u32, usize, bool)>,
}

impl<'a> MushafShaperSession<'a> {
    fn new(font: &'a MushafFont) -> Option<Self> {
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
    fn with_fallback(mut self, fallback: Option<&'a MushafFont>) -> Self {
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
        for &(cluster, model_idx, after_fatha) in &self.replaced {
            let model = &self.models[model_idx];
            if info.cluster == cluster && info.glyph_id == model.model_glyph {
                placed.glyph_id = 0;
                placed.x_advance += model.advance_delta;
                placed.x_offset += model.offset.0;
                placed.y_offset += model.offset.1;
                if after_fatha {
                    placed.y_offset += model.lift_over_fatha;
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
        let mut after_fatha = false;
        for (char_idx, ch) in text.chars().enumerate() {
            let model_idx = self.models.iter().position(|m| m.missing == ch);
            if let Some(idx) = model_idx {
                self.replaced.push((char_idx as u32, idx, after_fatha));
            }
            after_fatha = ch == FATHA;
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
    fn measure_rtl_width(&mut self, text: &str, font_size: f32, features: &[Feature]) -> f32 {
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
    fn shape_text_rtl(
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

/// Registry holding optional loaded Mushaf fonts for pure-Rust shaping.
///
/// Missing fonts are tolerated gracefully so the Mushaf engine can render
/// unshaped text runs before on-demand font packs finish downloading.
#[derive(Debug, Clone, Default)]
pub struct FontRegistry {
    fonts: HashMap<MushafFontRole, Arc<MushafFont>>,
}

impl FontRegistry {
    /// Creates an empty font registry (all shaping calls gracefully fall back to unshaped runs).
    pub fn new() -> Self {
        Self::default()
    }

    /// Loads all recognized Mushaf fonts found under `mushaf_dir` (e.g. `assets-linked/mushaf`).
    ///
    /// Missing files are silently skipped; corrupt files return an error only if
    /// loaded directly via [`Self::load_role_from_file`]. Returns the count of loaded fonts.
    pub fn load_from_assets_dir(&mut self, mushaf_dir: impl AsRef<Path>) -> usize {
        let dir = mushaf_dir.as_ref();
        let candidates: &[(MushafFontRole, &[&str])] = &[
            (
                MushafFontRole::DigitalKhattV2,
                &[
                    "digitalkhatt/DigitalKhattFont.otf",
                    "digitalkhatt/DigitalKhattV2.otf",
                    "DigitalKhattFont.otf",
                ],
            ),
            (
                MushafFontRole::DigitalKhattV1,
                &[
                    "legacy/DigitalKhattQuranicV1.otf",
                    "digitalkhatt/DigitalKhattQuranicV1.otf",
                ],
            ),
            (
                MushafFontRole::IndoPak,
                &["indopak/DigitalKhattIndoPak.otf", "DigitalKhattIndoPak.otf"],
            ),
            (MushafFontRole::QuranCommon, &["quran-common.ttf"]),
            (MushafFontRole::SurahNameQcf, &["surah-name-qcf.ttf"]),
            (MushafFontRole::SurahNameV4, &["surah-name-v4.ttf"]),
        ];

        let mut loaded = 0usize;
        for &(role, rel_paths) in candidates {
            for rel in rel_paths {
                let candidate = dir.join(rel);
                if candidate.is_file()
                    && let Ok(font) = MushafFont::from_file(&candidate)
                {
                    self.fonts.insert(role, Arc::new(font));
                    loaded += 1;
                    break;
                }
            }
        }
        loaded
    }

    /// Registers an already-parsed [`MushafFont`] for `role`.
    pub fn insert(&mut self, role: MushafFontRole, font: Arc<MushafFont>) {
        self.fonts.insert(role, font);
    }

    /// Loads a font from `path` and registers it under `role`.
    pub fn load_role_from_file(
        &mut self,
        role: MushafFontRole,
        path: impl AsRef<Path>,
    ) -> BayaanResult<Arc<MushafFont>> {
        let font = Arc::new(MushafFont::from_file(path)?);
        self.fonts.insert(role, Arc::clone(&font));
        Ok(font)
    }

    /// Retrieves the loaded font for `role`, if present.
    pub fn get(&self, role: MushafFontRole) -> Option<&Arc<MushafFont>> {
        self.fonts.get(&role)
    }

    /// Resolves the best available shaping font for `role`, falling back from
    /// `DigitalKhattV1` / `IndoPak` to `DigitalKhattV2` when only the primary font is bundled.
    pub fn font_for_role_with_fallback(&self, role: MushafFontRole) -> Option<&Arc<MushafFont>> {
        if let Some(font) = self.fonts.get(&role) {
            return Some(font);
        }
        if matches!(
            role,
            MushafFontRole::DigitalKhattV1 | MushafFontRole::IndoPak
        ) {
            return self.fonts.get(&MushafFontRole::DigitalKhattV2);
        }
        None
    }

    /// Resolves the best available shaping font for `script_variant`.
    ///
    /// Falls back from `DigitalKhattV1` -> `DigitalKhattV2` when only the primary
    /// Digital Khatt font is bundled.
    pub fn font_for_script(&self, script_variant: MushafScript) -> Option<&Arc<MushafFont>> {
        let preferred = MushafFontRole::for_script(script_variant);
        if let Some(font) = self.fonts.get(&preferred) {
            return Some(font);
        }
        if preferred == MushafFontRole::DigitalKhattV1 {
            return self.fonts.get(&MushafFontRole::DigitalKhattV2);
        }
        None
    }

    /// Returns the number of loaded fonts.
    pub fn len(&self) -> usize {
        self.fonts.len()
    }

    /// Returns true if no fonts have been loaded yet.
    pub fn is_empty(&self) -> bool {
        self.fonts.is_empty()
    }
}

/// Space classification in a Mushaf line (matching `QuranTextService.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum SpaceKind {
    /// Standard inter-word space.
    Simple,
    /// Space adjacent to an Ayah-end medallion (`U+06DD` or Arabic-Indic digit).
    Aya,
}

/// Connected Arabic subword inside a word (split at right-non-joining letters and hamza `ء`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SubWordInfo {
    pub base_chars: Vec<char>,
    /// Character indices relative to the parent word's start.
    pub base_char_indices: Vec<usize>,
}

/// Analyzed Arabic word within a Mushaf line.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AnalyzedWord {
    pub start_char: usize,
    pub end_char: usize,
    pub text: String,
    pub base_chars: Vec<char>,
    pub base_char_indices: Vec<usize>,
    pub subwords: Vec<SubWordInfo>,
}

/// Structural analysis of a Mushaf line for Digital Khatt justification.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AnalyzedLine {
    pub chars: Vec<char>,
    pub words: Vec<AnalyzedWord>,
    /// Map from space character index in `chars` to [`SpaceKind`].
    pub spaces: BTreeMap<usize, SpaceKind>,
    pub simple_space_count: usize,
    pub aya_space_count: usize,
}

/// Returns true if `ch` is a dual-joining Arabic base letter.
pub fn is_dual_join_letter(ch: char) -> bool {
    DUAL_JOIN_LETTERS.contains(ch)
}

/// Returns true if `ch` is a right-only / non-left-joining Arabic base letter.
pub fn is_right_no_join_letter(ch: char) -> bool {
    RIGHT_NO_JOIN_LETTERS.contains(ch)
}

/// Returns true if `ch` is an Arabic base letter (dual-join or right-no-join).
pub fn is_arabic_base_letter(ch: char) -> bool {
    is_dual_join_letter(ch) || is_right_no_join_letter(ch)
}

/// Returns the canonical Digital Khatt line-width ratio (`0.0..=1.0`) for special
/// narrow/centered Madani Mushaf lines (matching `QuranTextService.ts`).
pub fn madina_line_width_ratio(page_number: u16, line_number: u8) -> f32 {
    match (page_number, line_number) {
        (1 | 2, 2) => 0.9 * 0.5,
        (1 | 2, 3) => 0.9 * 0.7,
        (1 | 2, 4) => 0.9 * 0.9,
        (1 | 2, 5) => 0.9,
        (1 | 2, 6) => 0.9 * 0.9,
        (1 | 2, 7) => 0.9 * 0.7,
        (1 | 2, 8) => 0.9 * 0.4,
        (600, 10) => 0.84,
        (602, 5) => 0.61,
        (602, 15) => 0.59,
        (603, 10) => 0.68,
        (604, 4) | (604, 9) => 0.836,
        (604, 14) => 0.717,
        (604, 15) => 0.54,
        _ => 1.0,
    }
}

/// Tokenizes an Arabic Mushaf line into words, subwords, and classified spaces
/// (direct port of `QuranTextService.analyzeText`).
pub fn analyze_quran_line(line_text: &str) -> AnalyzedLine {
    let chars: Vec<char> = line_text.chars().collect();
    let mut words = Vec::new();
    let mut spaces = BTreeMap::new();
    let mut simple_space_count = 0usize;
    let mut aya_space_count = 0usize;

    if chars.is_empty() {
        return AnalyzedLine {
            chars,
            words,
            spaces,
            simple_space_count,
            aya_space_count,
        };
    }

    let mut current = AnalyzedWord {
        start_char: 0,
        end_char: 0,
        text: String::new(),
        base_chars: Vec::new(),
        base_char_indices: Vec::new(),
        subwords: vec![SubWordInfo {
            base_chars: Vec::new(),
            base_char_indices: Vec::new(),
        }],
    };
    let mut has_chars = false;

    for (i, &ch) in chars.iter().enumerate() {
        if ch == ' ' {
            let prev = i.checked_sub(1).and_then(|idx| chars.get(idx)).copied();
            let next = chars.get(i + 1).copied();
            let is_aya_space = prev.is_some_and(|c| ('\u{0660}'..='\u{0669}').contains(&c))
                || next == Some('\u{06DD}');
            if is_aya_space {
                spaces.insert(i, SpaceKind::Aya);
                aya_space_count += 1;
            } else {
                spaces.insert(i, SpaceKind::Simple);
                simple_space_count += 1;
            }

            if has_chars {
                words.push(current);
            }
            current = AnalyzedWord {
                start_char: i + 1,
                end_char: i + 1,
                text: String::new(),
                base_chars: Vec::new(),
                base_char_indices: Vec::new(),
                subwords: vec![SubWordInfo {
                    base_chars: Vec::new(),
                    base_char_indices: Vec::new(),
                }],
            };
            has_chars = false;
        } else {
            if !has_chars {
                current.start_char = i;
                has_chars = true;
            }
            current.end_char = i;
            current.text.push(ch);

            if is_arabic_base_letter(ch) {
                let pos_in_word = i - current.start_char;
                current.base_chars.push(ch);
                current.base_char_indices.push(pos_in_word);

                let is_hamza = ch == 'ء';
                if is_hamza {
                    current.subwords.push(SubWordInfo {
                        base_chars: Vec::new(),
                        base_char_indices: Vec::new(),
                    });
                }

                if let Some(sub) = current.subwords.last_mut() {
                    sub.base_chars.push(ch);
                    sub.base_char_indices.push(pos_in_word);
                }

                if i + 1 < chars.len() && is_right_no_join_letter(ch) && !is_hamza {
                    current.subwords.push(SubWordInfo {
                        base_chars: Vec::new(),
                        base_char_indices: Vec::new(),
                    });
                }
            }
        }
    }

    if has_chars {
        words.push(current);
    }

    AnalyzedLine {
        chars,
        words,
        spaces,
        simple_space_count,
        aya_space_count,
    }
}

/// An OpenType feature applied over a character index range `[start_char, end_char)`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct OpenTypeFeatureSpan {
    /// 4-character OpenType feature tag (e.g. `"cv01"`, `"cv02"`, `"cv10"`, `"basm"`).
    pub tag: String,
    pub value: u32,
    /// Inclusive start character index (`0` for global).
    pub start_char: u32,
    /// Exclusive end character index (`u32::MAX` for global).
    pub end_char: u32,
}

impl OpenTypeFeatureSpan {
    /// Creates a global OpenType feature enabled across the entire shaped string.
    pub fn global(tag: &str, value: u32) -> Self {
        Self {
            tag: tag.to_owned(),
            value,
            start_char: 0,
            end_char: u32::MAX,
        }
    }

    /// Creates a single-character OpenType feature at `char_index`.
    pub fn for_char(tag: &str, value: u32, char_index: usize) -> Self {
        let start = char_index as u32;
        Self {
            tag: tag.to_owned(),
            value,
            start_char: start,
            end_char: start.saturating_add(1),
        }
    }

    fn to_rb(&self) -> Feature {
        let bytes = self.tag.as_bytes();
        let tag = if bytes.len() == 4 {
            Tag::from_bytes(&[bytes[0], bytes[1], bytes[2], bytes[3]])
        } else {
            Tag::from_bytes(b"dlig")
        };
        Feature {
            tag,
            value: self.value,
            start: self.start_char,
            end: self.end_char,
        }
    }
}

/// Per-character OpenType feature assignment produced by kashida justification.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CharFeatureAssignment {
    pub char_index: u32,
    pub tag: String,
    pub value: u32,
}

/// Positioned glyph emitted by `rustybuzz` in visual left-to-right draw order.
///
/// Coordinates `x` and `y` are in logical viewport pixels relative to the line's
/// `(x_offset, baseline_y)` origin (`+x` right, `+y` down for screen Canvas).
/// `x_offset` and `y_offset` retain OpenType GPOS convention (`+y` up).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PositionedGlyph {
    pub glyph_id: u16,
    /// 0-based character index into the shaped line's `text`.
    pub cluster: u32,
    pub x_advance: f32,
    pub y_advance: f32,
    pub x_offset: f32,
    pub y_offset: f32,
    /// Final visual X position in logical pixels relative to the viewport left edge.
    pub x: f32,
    /// Final visual Y offset from the line baseline (`-y_offset`, `+y` downward).
    pub y: f32,
    /// Owning Digital Khatt `word_id` when mapped to a [`MushafWord`].
    pub word_id: Option<u32>,
}

/// Justification and kashida-stretching metrics computed for one Mushaf line.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct KashidaStretchMetrics {
    pub desired_width: f32,
    pub natural_width: f32,
    pub justified_width: f32,
    /// Scale factor applied to `font_size` (`< 1.0` when overflowing, `1.0` otherwise).
    pub font_size_ratio: f32,
    /// Computed pixel width of regular inter-word spaces.
    pub simple_space_width: f32,
    /// Computed pixel width of ayah-medallion spaces.
    pub aya_space_width: f32,
    /// Digital Khatt normalized spacing in `1000`-unit space (`SPACEWIDTH = 100`).
    pub simple_spacing_em: f32,
    /// Digital Khatt normalized ayah spacing in `1000`-unit space.
    pub aya_spacing_em: f32,
    /// Canonical line width ratio applied (e.g. `1.0` on standard lines, `< 1.0` on pp. 1–2, 600–604).
    pub line_width_ratio: f32,
    /// Number of kashida/alternate OpenType expansions accepted on this line.
    pub kashida_expansions_applied: u16,
    /// Character-level OpenType features (`cv01`–`cv18`, `basm`) applied to justify this line.
    pub char_features: Vec<CharFeatureAssignment>,
}

/// One word within a [`ShapedLine`], ordered in RTL reading order.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ShapedWordRun {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub text: String,
    pub is_ayah_end: bool,
    /// Left X coordinate in logical viewport pixels.
    pub x: f32,
    /// Visual width of this word run in logical viewport pixels.
    pub width: f32,
    /// Positioned glyphs for this word (empty in graceful unshaped fallback mode).
    pub glyphs: Vec<PositionedGlyph>,
    /// OpenType feature spans active on this word (word-relative character indices).
    pub features: Vec<OpenTypeFeatureSpan>,
}

/// Fully shaped (or gracefully unshaped) Mushaf line ready for native Canvas / CoreText.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ShapedLine {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub alignment: LineAlignment,
    pub surah_number: Option<u16>,
    /// `true` when shaped with `rustybuzz` using a loaded font; `false` in graceful unshaped fallback.
    pub is_shaped: bool,
    /// Full logical Arabic line string (words separated by `' '`, or `BASMALLAH_TEXT`).
    pub text: String,
    pub font_family: Option<String>,
    pub font_size: f32,
    pub effective_font_size: f32,
    pub ascent: f32,
    pub descent: f32,
    /// Left X coordinate of the line's visual content in logical viewport pixels.
    pub x_offset: f32,
    /// Top Y coordinate of the line slot in logical viewport pixels.
    pub y: f32,
    pub width: f32,
    pub height: f32,
    pub basm_feature_enabled: bool,
    pub stretch: KashidaStretchMetrics,
    /// Words in RTL reading order (`words[0]` is rightmost).
    pub words: Vec<ShapedWordRun>,
    /// All positioned glyphs for the line in visual LTR draw order (empty if `!is_shaped`).
    pub glyphs: Vec<PositionedGlyph>,
    /// Glyphs of the characters `font_family` has no glyph for, positioned like `glyphs`.
    /// Their ids belong to `fallback_font_family`; draw them at `effective_font_size`.
    pub fallback_glyphs: Vec<PositionedGlyph>,
    /// Family name of the font owning `fallback_glyphs` (`None` when there are none).
    pub fallback_font_family: Option<String>,
}

/// Complete shaped page snapshot pairing positioned glyph runs with deterministic [`PageGeometry`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ShapedPage {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: bayaan_models::RewayahId,
    /// `true` when at least one line was shaped with a loaded OpenType font.
    pub is_shaped: bool,
    pub viewport_width: f32,
    pub viewport_height: f32,
    pub lines: Vec<ShapedLine>,
    pub geometry: PageGeometry,
}

// ---------------------------------------------------------------------------
// Digital Khatt 19-stage Kashida Justification Engine (pure Rust + rustybuzz)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
enum StretchType {
    Beh,
    FinaAscendant,
    OtherKashidas,
    Kaf,
    SecondKashidaNotSameSubWord,
    SecondKashidaSameSubWord,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum AppliedResult {
    NoChange,
    Positive,
    Overflow,
    Forbidden,
}

#[derive(Debug, Clone)]
struct WordJustState {
    width: f32,
    applied_kashidas: HashMap<StretchType, (usize, usize)>,
}

struct JustContext<'a, 's, 'l> {
    shaper: &'s mut MushafShaperSession<'a>,
    font_size: f32,
    analyzed: &'l AnalyzedLine,
    desired_width: f32,
    text_line_width: f32,
    word_states: Vec<WordJustState>,
    /// Map from line char index -> list of static `(tag, value)` feature pairs.
    char_features: BTreeMap<usize, Vec<(&'static str, u32)>>,
    rb_features_scratch: Vec<Feature>,
    expansions_applied: u16,
}

impl<'a, 's, 'l> JustContext<'a, 's, 'l> {
    fn shape_word_width_with_overrides(
        &mut self,
        word_index: usize,
        overrides: &[(usize, Vec<(&'static str, u32)>)],
    ) -> f32 {
        let Some(word) = self.analyzed.words.get(word_index) else {
            return 0.0;
        };
        self.rb_features_scratch.clear();
        for line_idx in word.start_char..=word.end_char {
            let feats = overrides
                .iter()
                .find(|(idx, _)| *idx == line_idx)
                .map(|(_, list)| list.as_slice())
                .or_else(|| self.char_features.get(&line_idx).map(Vec::as_slice));
            if let Some(feats) = feats {
                let rel = (line_idx - word.start_char) as u32;
                for &(tag_str, value) in feats {
                    let b = tag_str.as_bytes();
                    if b.len() == 4 {
                        self.rb_features_scratch.push(Feature {
                            tag: Tag::from_bytes(&[b[0], b[1], b[2], b[3]]),
                            value,
                            start: rel,
                            end: rel + 1,
                        });
                    }
                }
            }
        }
        self.shaper
            .measure_rtl_width(&word.text, self.font_size, &self.rb_features_scratch)
    }

    fn try_apply_overrides(
        &mut self,
        word_index: usize,
        overrides: Vec<(usize, Vec<(&'static str, u32)>)>,
    ) -> AppliedResult {
        let prev_width = match self.word_states.get(word_index) {
            Some(ws) => ws.width,
            None => return AppliedResult::Forbidden,
        };
        let new_width = self.shape_word_width_with_overrides(word_index, &overrides);
        let diff = new_width - prev_width;

        if diff.abs() <= 1e-4 {
            return AppliedResult::NoChange;
        }
        if self.text_line_width + diff < self.desired_width {
            self.text_line_width += diff;
            if let Some(ws) = self.word_states.get_mut(word_index) {
                ws.width = new_width;
            }
            for (idx, list) in overrides {
                self.char_features.insert(idx, list);
            }
            self.expansions_applied = self.expansions_applied.saturating_add(1);
            AppliedResult::Positive
        } else {
            AppliedResult::Overflow
        }
    }

    /// Runs the exact 19-stage Digital Khatt justification sequence from `JustificationService.ts`.
    fn apply_experimental_just(&mut self) {
        let _ = self.apply_kashidas_subwords(StretchType::Beh, 2)
            || self.apply_alternates_subwords("بتثكن", 2)
            || self.apply_kashidas_subwords(StretchType::FinaAscendant, 3)
            || self.apply_kashidas_subwords(StretchType::OtherKashidas, 2)
            || self.apply_alternates_subwords("ىصضسشفقيئ", 2)
            || self.apply_kashidas_subwords(StretchType::Kaf, 1)
            || self.apply_kashidas_subwords(StretchType::Beh, 1)
            || self.apply_alternates_subwords("بتثكن", 1)
            || self.apply_kashidas_subwords(StretchType::FinaAscendant, 1)
            || self.apply_kashidas_subwords(StretchType::OtherKashidas, 1)
            || self.apply_alternates_subwords("ىصضسشفقيئ", 1)
            || self.apply_alternates_subwords("بتثكن", 2)
            || self.apply_alternates_subwords("ىصضسشفقيئبتثكن", 2)
            || self.apply_kashidas_subwords(StretchType::Beh, 1)
            || self.apply_kashidas_subwords(StretchType::FinaAscendant, 1)
            || self.apply_kashidas_subwords(StretchType::OtherKashidas, 1)
            || self.apply_alternates_subwords("ىصضسشفقيئبتثكن", 2)
            || self.apply_kashidas_subwords(StretchType::SecondKashidaNotSameSubWord, 2)
            || self.apply_kashidas_subwords(StretchType::SecondKashidaSameSubWord, 2);
    }

    fn apply_kashidas_subwords(&mut self, stretch_type: StretchType, nb_levels: usize) -> bool {
        let word_count = self.analyzed.words.len();
        let all_matches: Vec<Vec<(usize, Vec<usize>)>> = self
            .analyzed
            .words
            .iter()
            .map(|word| match_subwords_for_kashida(word, stretch_type))
            .collect();

        for _level in 1..=nb_levels {
            for word_index in 0..word_count {
                let (t1, t2, t3, t5) = match self.word_states.get(word_index) {
                    Some(ws) => (
                        ws.applied_kashidas.get(&StretchType::Beh).copied(),
                        ws.applied_kashidas
                            .get(&StretchType::FinaAscendant)
                            .copied(),
                        ws.applied_kashidas
                            .get(&StretchType::OtherKashidas)
                            .copied(),
                        ws.applied_kashidas
                            .get(&StretchType::SecondKashidaNotSameSubWord)
                            .copied(),
                    ),
                    None => continue,
                };

                // Mutual exclusivity between primary stretch classes.
                if stretch_type == StretchType::Beh && (t2.is_some() || t3.is_some()) {
                    continue;
                }
                if stretch_type == StretchType::FinaAscendant && (t1.is_some() || t3.is_some()) {
                    continue;
                }
                if stretch_type == StretchType::OtherKashidas && (t1.is_some() || t2.is_some()) {
                    continue;
                }

                let mut done = false;
                if let Some(sub_matches) = all_matches.get(word_index) {
                    for &(sub_idx, ref match_positions) in sub_matches.iter().rev() {
                        if done {
                            break;
                        }
                        for &first_sub_match in match_positions {
                            let second_sub_match = first_sub_match + 1;
                            if stretch_type == StretchType::SecondKashidaNotSameSubWord {
                                let t123 = t1.or(t2).or(t3);
                                if t123.is_some_and(|(s, _)| s == sub_idx) {
                                    continue;
                                }
                            } else if stretch_type == StretchType::SecondKashidaSameSubWord {
                                let t123 = t1.or(t2).or(t3);
                                if t123 == Some((sub_idx, first_sub_match))
                                    || t5 == Some((sub_idx, first_sub_match))
                                {
                                    continue;
                                }
                            }

                            let res = if stretch_type == StretchType::Kaf {
                                self.apply_kaf(
                                    word_index,
                                    sub_idx,
                                    first_sub_match,
                                    second_sub_match,
                                )
                            } else {
                                self.apply_kashida(
                                    word_index,
                                    sub_idx,
                                    first_sub_match,
                                    second_sub_match,
                                )
                            };

                            match res {
                                AppliedResult::Positive => {
                                    if let Some(ws) = self.word_states.get_mut(word_index) {
                                        ws.applied_kashidas
                                            .insert(stretch_type, (sub_idx, first_sub_match));
                                    }
                                    done = true;
                                    break;
                                }
                                AppliedResult::Overflow => return true,
                                AppliedResult::Forbidden => continue,
                                AppliedResult::NoChange => {
                                    done = true;
                                    break;
                                }
                            }
                        }
                    }
                }
            }
        }
        false
    }

    fn apply_alternates_subwords(&mut self, eligible_chars: &str, nb_levels: usize) -> bool {
        let word_count = self.analyzed.words.len();
        let all_matches: Vec<Vec<(usize, usize)>> = self
            .analyzed
            .words
            .iter()
            .map(|word| {
                let mut pairs = Vec::new();
                for (sub_idx, sub) in word.subwords.iter().enumerate() {
                    if let Some(&last_ch) = sub.base_chars.last()
                        && eligible_chars.contains(last_ch)
                        && let Some(&rel_char_idx) = sub.base_char_indices.last()
                    {
                        pairs.push((sub_idx, word.start_char + rel_char_idx));
                    }
                }
                pairs
            })
            .collect();

        for _level in 1..=nb_levels {
            for word_index in 0..word_count {
                if let Some(sub_matches) = all_matches.get(word_index) {
                    for &(_sub_idx, line_char_idx) in sub_matches.iter().rev() {
                        match self.apply_alternate(word_index, line_char_idx) {
                            AppliedResult::Overflow => return true,
                            AppliedResult::Forbidden => continue,
                            AppliedResult::Positive | AppliedResult::NoChange => break,
                        }
                    }
                }
            }
        }
        false
    }

    fn apply_kashida(
        &mut self,
        word_index: usize,
        sub_word_index: usize,
        first_sub_match: usize,
        second_sub_match: usize,
    ) -> AppliedResult {
        let Some(word) = self.analyzed.words.get(word_index) else {
            return AppliedResult::Forbidden;
        };
        let Some(sub) = word.subwords.get(sub_word_index) else {
            return AppliedResult::Forbidden;
        };
        let (Some(&first_rel), Some(&second_rel)) = (
            sub.base_char_indices.get(first_sub_match),
            sub.base_char_indices.get(second_sub_match),
        ) else {
            return AppliedResult::Forbidden;
        };
        let first_line_idx = word.start_char + first_rel;
        let second_line_idx = word.start_char + second_rel;

        // Block double-kashida on same character.
        if self
            .char_features
            .get(&second_line_idx)
            .is_some_and(|f| f.iter().any(|&(name, _)| name == "cv01"))
        {
            return AppliedResult::Forbidden;
        }

        let (Some(&ch3), Some(&ch4)) = (
            self.analyzed.chars.get(first_line_idx),
            self.analyzed.chars.get(second_line_idx),
        ) else {
            return AppliedResult::Forbidden;
        };

        let last_base_rel = sub.base_char_indices.last().copied();
        let first_base_rel = sub.base_char_indices.first().copied();
        let final_subword_match = last_base_rel == Some(second_rel);

        // Forbidden pairs (matching JustificationService.ts lines 531–549).
        if ch4 == 'ق' && final_subword_match {
            return AppliedResult::Forbidden;
        }
        if ch3 == 'ل'
            && (matches!(ch4, 'ك' | 'د' | 'ذ' | 'ة') || (ch4 == 'ه' && final_subword_match))
        {
            return AppliedResult::Forbidden;
        }
        if "ئبتثنيى".contains(ch3) && first_base_rel != Some(first_rel) && matches!(ch4, 'ر' | 'ز')
        {
            return AppliedResult::Forbidden;
        }

        let prev_cv01 = self
            .char_features
            .get(&first_line_idx)
            .and_then(|list| list.iter().find(|&&(n, _)| n == "cv01").map(|&(_, v)| v))
            .unwrap_or(0);
        let cv01_value = (prev_cv01 + 1).min(6);

        let mut first_updates = Vec::with_capacity(3);
        first_updates.push(("cv01", cv01_value));
        let mut second_new_features: Vec<(&'static str, u32)> = Vec::with_capacity(2);

        if "بتثنيئ".contains(ch3) {
            first_updates.push(("cv10", 1));
        }

        // OpenType decomposition features cv11–cv18 (matching JustificationService.ts lines 572–632).
        let second_from_end_rel = sub
            .base_char_indices
            .len()
            .checked_sub(2)
            .and_then(|idx| sub.base_char_indices.get(idx).copied());

        if ch3 == 'ه' && ch4 == 'م' && final_subword_match {
            first_updates.push(("cv11", 1));
            second_new_features.push(("cv11", 1));
        } else if "بتثنيئ".contains(ch3) && first_base_rel == Some(first_rel) && "جحخ".contains(ch4)
        {
            first_updates.push(("cv12", 1));
            second_new_features.push(("cv12", 1));
        } else if ch3 == 'م' && first_base_rel == Some(first_rel) && "جحخ".contains(ch4) {
            first_updates.push(("cv13", 1));
            second_new_features.push(("cv13", 1));
        } else if matches!(ch3, 'ف' | 'ق')
            && first_base_rel == Some(first_rel)
            && "جحخ".contains(ch4)
        {
            first_updates.push(("cv14", 1));
            second_new_features.push(("cv14", 1));
        } else if ch3 == 'ل' && first_base_rel == Some(first_rel) && "جحخ".contains(ch4) {
            first_updates.push(("cv15", 1));
            second_new_features.push(("cv15", 1));
        } else if matches!(ch3, 'ع' | 'غ')
            && first_base_rel == Some(first_rel)
            && ("آادذٱأإل".contains(ch4)
                || ("بتثنيئ".contains(ch4)
                    && sub
                        .base_chars
                        .get(2)
                        .is_some_and(|c| matches!(c, 'س' | 'ش'))))
        {
            first_updates.push(("cv16", 1));
            second_new_features.push(("cv16", 1));
        } else if "جحخ".contains(ch3) {
            if "آادذٱأإل".contains(ch4)
                || (matches!(ch4, 'ه' | 'ة') && final_subword_match)
                || ("بتثنيئ".contains(ch4)
                    && second_from_end_rel == Some(second_rel)
                    && sub.base_chars.last().is_some_and(|c| "رزن".contains(*c)))
            {
                first_updates.push(("cv16", 1));
                second_new_features.push(("cv16", 1));
            } else if first_base_rel == Some(first_rel) && ch4 == 'م' {
                first_updates.push(("cv18", 1));
                second_new_features.push(("cv18", 1));
            }
        } else if "سشصض".contains(ch3) && matches!(ch4, 'ر' | 'ز') {
            first_updates.push(("cv17", 1));
            second_new_features.push(("cv17", 1));
        }

        let merged_first =
            merge_char_features(self.char_features.get(&first_line_idx), &first_updates);
        let cv02_value = if FINAL_ASCENDANT_LETTERS.contains(ch4) && final_subword_match {
            cv01_value
        } else {
            2 * cv01_value
        };
        second_new_features.push(("cv02", cv02_value));

        self.try_apply_overrides(
            word_index,
            vec![
                (first_line_idx, merged_first),
                (second_line_idx, second_new_features),
            ],
        )
    }

    fn apply_kaf(
        &mut self,
        word_index: usize,
        sub_word_index: usize,
        first_sub_match: usize,
        second_sub_match: usize,
    ) -> AppliedResult {
        let Some(word) = self.analyzed.words.get(word_index) else {
            return AppliedResult::Forbidden;
        };
        let Some(sub) = word.subwords.get(sub_word_index) else {
            return AppliedResult::Forbidden;
        };
        let (Some(&first_rel), Some(&second_rel)) = (
            sub.base_char_indices.get(first_sub_match),
            sub.base_char_indices.get(second_sub_match),
        ) else {
            return AppliedResult::Forbidden;
        };
        let first_line_idx = word.start_char + first_rel;
        let second_line_idx = word.start_char + second_rel;

        let merged_first =
            merge_char_features(self.char_features.get(&first_line_idx), &[("cv03", 1)]);
        let merged_second =
            merge_char_features(self.char_features.get(&second_line_idx), &[("cv03", 1)]);

        let second_cv01 = merged_second
            .iter()
            .find(|&&(n, _)| n == "cv01")
            .map(|&(_, v)| v)
            .unwrap_or(0);

        let mut overrides = Vec::with_capacity(3);
        overrides.push((first_line_idx, merged_first));
        overrides.push((second_line_idx, merged_second));

        if let Some(fatha_idx) = find_following_fatha(&self.analyzed.chars, first_line_idx) {
            overrides.push((fatha_idx, vec![("cv01", 1 + second_cv01 / 3)]));
        }

        self.try_apply_overrides(word_index, overrides)
    }

    fn apply_alternate(&mut self, word_index: usize, line_char_idx: usize) -> AppliedResult {
        let prev = self.char_features.get(&line_char_idx);
        if prev.is_some_and(|list| list.iter().any(|&(n, v)| n == "cv02" && v > 0)) {
            return AppliedResult::Forbidden;
        }
        let prev_cv01 = prev
            .and_then(|list| list.iter().find(|&&(n, _)| n == "cv01").map(|&(_, v)| v))
            .unwrap_or(0);
        let new_cv01 = (prev_cv01 + 1).min(12);
        let merged = merge_char_features(prev, &[("cv01", new_cv01)]);

        let mut overrides = Vec::with_capacity(2);
        overrides.push((line_char_idx, merged));

        if let Some(fatha_idx) = find_following_fatha(&self.analyzed.chars, line_char_idx) {
            overrides.push((fatha_idx, vec![("cv01", 1 + new_cv01 / 3)]));
        }

        self.try_apply_overrides(word_index, overrides)
    }
}

fn find_following_fatha(chars: &[char], idx: usize) -> Option<usize> {
    if chars.get(idx + 1) == Some(&'\u{064E}') {
        Some(idx + 1)
    } else if chars.get(idx + 1) == Some(&'\u{0651}') && chars.get(idx + 2) == Some(&'\u{064E}') {
        Some(idx + 2)
    } else {
        None
    }
}

fn merge_char_features(
    prev: Option<&Vec<(&'static str, u32)>>,
    updates: &[(&'static str, u32)],
) -> Vec<(&'static str, u32)> {
    let mut merged = prev.cloned().unwrap_or_default();
    for &(name, val) in updates {
        if let Some(entry) = merged.iter_mut().find(|(n, _)| *n == name) {
            entry.1 = val;
        } else {
            merged.push((name, val));
        }
    }
    merged
}

/// Finds candidate adjacent base-character indices per subword for a given [`StretchType`].
fn match_subwords_for_kashida(
    word: &AnalyzedWord,
    stretch_type: StretchType,
) -> Vec<(usize, Vec<usize>)> {
    let mut out = Vec::new();
    for (sub_idx, sub) in word.subwords.iter().enumerate() {
        let len = sub.base_chars.len();
        if len < 2 {
            continue;
        }
        let mut positions = Vec::new();
        let is_beh = |i: usize| -> bool {
            i > 0
                && i + 2 < len
                && BEH_LEFT_PAIR_FIRST.contains(sub.base_chars[i])
                && BEH_LEFT_PAIR_SECOND.contains(sub.base_chars[i + 1])
        };
        let is_fina_asc = |i: usize| -> bool {
            i + 2 == len
                && KASHIDA_RIGHT_LETTERS.contains(sub.base_chars[i])
                && FINAL_ASCENDANT_LETTERS.contains(sub.base_chars[i + 1])
        };
        let is_other_rz = |i: usize| -> bool {
            KASHIDA_RIGHT_LETTERS.contains(sub.base_chars[i])
                && matches!(sub.base_chars[i + 1], 'ر' | 'ز')
        };
        let is_other_left = |i: usize| -> bool {
            KASHIDA_RIGHT_LETTERS.contains(sub.base_chars[i])
                && (sub.base_chars[i + 1] == 'ل'
                    || KASHIDA_LEFT_WITHOUT_RZ.contains(sub.base_chars[i + 1]))
        };
        let is_kaf = |i: usize| -> bool { sub.base_chars[i] == 'ك' };

        match stretch_type {
            StretchType::Beh => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_beh(i)) {
                    positions.push(pos);
                }
            }
            StretchType::FinaAscendant => {
                let i = len - 2;
                if is_fina_asc(i) {
                    positions.push(i);
                }
            }
            StretchType::OtherKashidas => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_rz(i)) {
                    positions.push(pos);
                }
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_left(i))
                    && !positions.contains(&pos)
                {
                    positions.push(pos);
                }
            }
            StretchType::Kaf => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_kaf(i)) {
                    positions.push(pos);
                }
            }
            StretchType::SecondKashidaNotSameSubWord => {
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_beh(i)) {
                    positions.push(pos);
                }
                let last = len - 2;
                if is_fina_asc(last) && !positions.contains(&last) {
                    positions.push(last);
                }
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_rz(i))
                    && !positions.contains(&pos)
                {
                    positions.push(pos);
                }
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_other_left(i))
                    && !positions.contains(&pos)
                {
                    positions.push(pos);
                }
            }
            StretchType::SecondKashidaSameSubWord => {
                // Exact parity with `JustificationService.ts:335-348`:
                // 1) `^.+(?<k1>[بتثنيسشصض][بتثنيم]).+$` (greedy, rightmost `is_beh`)
                // 2) `(?<k1>[right][آادذٱأإكلهة])$` (final ascendant at `len - 2`)
                // 3) `(?<k1>[right][رز])` (unanchored forward `matchAll`, non-overlapping)
                // 4) `(?<k1>[right](?:[ل]|[left_no_rz]))` (unanchored forward `matchAll`, non-overlapping)
                if let Some(pos) = (0..len - 1).rev().find(|&i| is_beh(i)) {
                    positions.push(pos);
                }
                let last = len - 2;
                if is_fina_asc(last) && !positions.contains(&last) {
                    positions.push(last);
                }
                let mut i = 0;
                while i + 1 < len {
                    if is_other_rz(i) {
                        if !positions.contains(&i) {
                            positions.push(i);
                        }
                        i += 2;
                    } else {
                        i += 1;
                    }
                }
                let mut i = 0;
                while i + 1 < len {
                    if is_other_left(i) {
                        if !positions.contains(&i) {
                            positions.push(i);
                        }
                        i += 2;
                    } else {
                        i += 1;
                    }
                }
            }
        }

        if !positions.is_empty() {
            out.push((sub_idx, positions));
        }
    }
    out
}

// ---------------------------------------------------------------------------
// High-Level Line & Page Shaping APIs
// ---------------------------------------------------------------------------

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
fn shape_mushaf_line_with_session<'a>(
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

#[allow(clippy::too_many_arguments)]
fn shape_ayah_line_with_font<'a>(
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

#[allow(clippy::too_many_arguments)]
fn build_unshaped_fallback_line(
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

fn neutral_stretch_metrics(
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
fn join_word_texts_with_spans(words: &[MushafWord]) -> (String, Vec<Option<(usize, usize)>>) {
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

fn owner_word_index(word_char_spans: &[Option<(usize, usize)>], char_idx: usize) -> Option<usize> {
    word_char_spans
        .iter()
        .position(|span| span.is_some_and(|(start, end)| char_idx >= start && char_idx <= end))
}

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

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use bayaan_models::RewayahId;

    use super::*;
    use crate::reader::MushafReader;

    fn assets_mushaf_dir() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("assets-linked")
            .join("mushaf")
    }

    #[test]
    fn analyze_quran_line_classifies_spaces_and_subwords() {
        let analyzed = analyze_quran_line("بِسْمِ ٱللَّهِ ۝١");
        assert_eq!(analyzed.words.len(), 3);
        assert_eq!(analyzed.simple_space_count, 1);
        assert_eq!(analyzed.aya_space_count, 1);
        assert_eq!(analyzed.words[0].base_chars, vec!['ب', 'س', 'م']);
        assert_eq!(analyzed.words[1].base_chars, vec!['ٱ', 'ل', 'ل', 'ه']);
        // ٱ is right-non-joining, so it terminates the first subword.
        assert!(analyzed.words[1].subwords.len() >= 2);
    }

    #[test]
    fn madina_line_width_ratios_match_production_bayaan() {
        assert!((madina_line_width_ratio(1, 2) - 0.45).abs() < 1e-5);
        assert!((madina_line_width_ratio(2, 8) - 0.36).abs() < 1e-5);
        assert!((madina_line_width_ratio(600, 10) - 0.84).abs() < 1e-5);
        assert!((madina_line_width_ratio(604, 15) - 0.54).abs() < 1e-5);
        assert!((madina_line_width_ratio(3, 1) - 1.0).abs() < 1e-5);
    }

    #[test]
    fn unshaped_fallback_succeeds_without_any_font_loaded() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
        let page = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
            .expect("load p.3");
        let empty_registry = FontRegistry::new();
        let metrics = PageMetrics::for_viewport(390.0, 844.0);

        let shaped = shape_page(&page, &empty_registry, 390.0, 844.0, &metrics)
            .expect("unshaped fallback must succeed");
        assert!(!shaped.is_shaped);
        assert_eq!(shaped.lines.len(), 15);
        for line in &shaped.lines {
            assert!(!line.is_shaped);
            assert!(line.glyphs.is_empty());
            if line.line_type == MushafLineType::Ayah {
                assert!(!line.words.is_empty());
                assert!(line.width > 0.0);
                // RTL reading order: first word has larger x than last word.
                if line.words.len() >= 2 {
                    let first = line.words.first().expect("first");
                    let last = line.words.last().expect("last");
                    assert!(first.x > last.x);
                }
            }
        }
    }

    #[test]
    fn real_digital_khatt_and_indopak_fonts_shape_and_justify() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }

        let mut registry = FontRegistry::new();
        let loaded = registry.load_from_assets_dir(&dir);
        assert!(loaded >= 2, "expected DigitalKhatt + IndoPak fonts loaded");

        let dk_font = registry
            .get(MushafFontRole::DigitalKhattV2)
            .expect("DigitalKhattFont.otf loaded");
        assert!(dk_font.metrics().units_per_em > 0);
        assert!(dk_font.has_feature(*b"cv01"));
        assert!(dk_font.has_feature(*b"cv02"));
        assert!(dk_font.has_feature(*b"basm"));

        // Verify Digital Khatt `cv01` kashida actually widens a word when shaped with rustybuzz!
        let sample_word = "ٱلْمُسْتَقِيمَ";
        let base_w = dk_font.measure_rtl_width(sample_word, 24.0, &[]);
        // Apply cv01=3 on س (char index 5) and cv02=6 on ت (char index 7)
        let chars: Vec<char> = sample_word.chars().collect();
        let sin_idx = chars.iter().position(|&c| c == 'س').expect("sin");
        let ta_idx = chars.iter().position(|&c| c == 'ت').expect("ta");
        let stretched_w = dk_font.measure_rtl_width(
            sample_word,
            24.0,
            &[
                Feature {
                    tag: Tag::from_bytes(b"cv01"),
                    value: 3,
                    start: sin_idx as u32,
                    end: (sin_idx + 1) as u32,
                },
                Feature {
                    tag: Tag::from_bytes(b"cv02"),
                    value: 6,
                    start: ta_idx as u32,
                    end: (ta_idx + 1) as u32,
                },
            ],
        );
        assert!(
            stretched_w > base_w,
            "expected cv01/cv02 kashida to widen '{sample_word}' ({stretched_w} > {base_w})"
        );

        let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
        let metrics = PageMetrics::for_viewport(390.0, 844.0);

        // Shape full 15-line Madani page 3 (Al-Baqarah)
        let page3 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
            .expect("load p.3");
        let shaped3 = shape_page(&page3, &registry, 390.0, 844.0, &metrics).expect("shape p.3");
        assert!(shaped3.is_shaped);
        assert_eq!(shaped3.lines.len(), 15);
        for line in &shaped3.lines {
            assert!(line.is_shaped);
            assert!(!line.glyphs.is_empty());
            assert!(!line.words.is_empty());
            assert!(line.stretch.font_size_ratio > 0.0 && line.stretch.font_size_ratio <= 1.0);
            // Verify positioned glyphs have strictly non-decreasing visual X across words
            assert!(line.width > 0.0);
        }

        // Verify kashida justification expands lines at production Digital Khatt scale
        let dk_metrics = digital_khatt_metrics(390.0, 844.0);
        let shaped3_dk = shape_page(&page3, &registry, 390.0, 844.0, &dk_metrics)
            .expect("shape p.3 at DK scale");
        let total_kashida_expansions: u32 = shaped3_dk
            .lines
            .iter()
            .map(|l| u32::from(l.stretch.kashida_expansions_applied))
            .sum();
        assert!(
            total_kashida_expansions > 0,
            "expected Digital Khatt kashida expansions on p.3 at DK scale"
        );
        assert!(
            shaped3_dk.lines.iter().any(|l| l
                .stretch
                .char_features
                .iter()
                .any(|f| f.tag == "cv01")),
            "expected cv01 OpenType kashida feature assignments on p.3"
        );

        // Verify overflow scaling cleanly shrinks oversized font without clipping
        let huge_metrics = PageMetrics {
            font_size: 36.0,
            ..metrics.clone()
        };
        let shaped3_huge = shape_page(&page3, &registry, 390.0, 844.0, &huge_metrics)
            .expect("shape p.3 oversized");
        assert!(
            shaped3_huge
                .lines
                .iter()
                .any(|l| l.stretch.font_size_ratio < 1.0),
            "expected font_size_ratio shrink on oversized font"
        );

        // Shape page 604 (has SurahName banners, Basmallah lines with `basm`, and narrow ayah lines)
        let page604 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
            .expect("load p.604");
        let shaped604 =
            shape_page(&page604, &registry, 390.0, 844.0, &metrics).expect("shape p.604");
        assert!(shaped604.is_shaped);
        let basmala_lines: Vec<&ShapedLine> = shaped604
            .lines
            .iter()
            .filter(|l| l.line_type == MushafLineType::Basmallah)
            .collect();
        assert_eq!(basmala_lines.len(), 3);
        for basm in basmala_lines {
            assert!(basm.is_shaped);
            assert!(basm.basm_feature_enabled);
            assert!(!basm.glyphs.is_empty());
        }

        // Shape IndoPak page 604 using DigitalKhattIndoPak.otf (strictly 604 pages)
        let indopak_font = registry
            .get(MushafFontRole::IndoPak)
            .expect("DigitalKhattIndoPak.otf loaded");
        assert!(indopak_font.metrics().units_per_em > 0);
        let page_ip = reader
            .load_page(MushafScript::IndoPak, RewayahId::Hafs, 604)
            .expect("load IndoPak p.604");
        let shaped_ip =
            shape_page(&page_ip, &registry, 390.0, 844.0, &metrics).expect("shape IndoPak p.604");
        assert!(shaped_ip.is_shaped);
        assert!(shaped_ip.lines.iter().any(|l| !l.glyphs.is_empty()));

        // MINOR-3: Direct MushafScript::IndoPak callers on opening pages 1 & 2 must apply
        // Madani opening-page narrow `madina_line_width_ratio` identically to Madani1421.
        for opening_page in [1u16, 2u16] {
            let madani_p = reader
                .load_page(MushafScript::Madani1421, RewayahId::Hafs, opening_page)
                .expect("load Madani opening page");
            let indopak_p = reader
                .load_page(MushafScript::IndoPak, RewayahId::Hafs, opening_page)
                .expect("load IndoPak opening page");
            let shaped_madani = shape_page(&madani_p, &registry, 390.0, 844.0, &metrics)
                .expect("shape Madani opening page");
            let shaped_indopak = shape_page(&indopak_p, &registry, 390.0, 844.0, &metrics)
                .expect("shape IndoPak opening page");
            assert!(
                shaped_indopak
                    .lines
                    .iter()
                    .any(|l| l.stretch.line_width_ratio < 0.9),
                "IndoPak opening page {opening_page} must apply narrow madina_line_width_ratio"
            );
            for (ml, il) in shaped_madani.lines.iter().zip(shaped_indopak.lines.iter()) {
                assert!(
                    (ml.stretch.line_width_ratio - il.stretch.line_width_ratio).abs() < 1e-5,
                    "opening page {opening_page} line {} ratio mismatch: {} vs {}",
                    ml.line_number,
                    ml.stretch.line_width_ratio,
                    il.stretch.line_width_ratio
                );
            }
        }

        // Verify ornamental surah fonts loaded and contain expected glyphs
        if let Some(qc) = registry.get(MushafFontRole::QuranCommon) {
            assert!(qc.has_glyph('\u{E000}'));
            assert!(qc.glyph_advance_em('\u{E000}').is_some_and(|w| w > 0.0));
        }
        if let Some(qcf_sn) = registry.get(MushafFontRole::SurahNameQcf) {
            assert!(qcf_sn.has_glyph('\u{FC45}')); // Al-Fatihah
            assert!(qcf_sn.has_glyph('\u{FBEB}')); // An-Nas
        }
    }

    #[test]
    fn second_kashida_same_subword_matches_origin_develop_forward_order() {
        // [F-08]: `ٱلْعَٰلَمِينَ` has subword 1 = `['ل', 'ع', 'ل', 'م', 'ي', 'ن']`.
        // `JustificationService.ts:335-348` matches `OtherLeft` in forward non-overlapping
        // order: `ع+ل` (index 1) BEFORE `م+ي` (index 3).
        let analyzed = analyze_quran_line("ٱلْعَٰلَمِينَ");
        let matches =
            match_subwords_for_kashida(&analyzed.words[0], StretchType::SecondKashidaSameSubWord);
        assert_eq!(matches, vec![(1, vec![1, 3])]);

        // Verify Beh (rightmost greedy) precedes forward non-overlapping OtherLeft,
        // matching `JustificationService.ts:336-347` `matchAll` semantics 1:1.
        let analyzed_beh = analyze_quran_line("بَبَبَبَبَ");
        let beh_matches = match_subwords_for_kashida(
            &analyzed_beh.words[0],
            StretchType::SecondKashidaSameSubWord,
        );
        // `^.+(?<k1>[بتثنيسشصض][بتثنيم]).+$` matches index 2 (rightmost), then
        // unanchored `OtherLeft` matches non-overlapping [0, 2] -> deduplicated [2, 0].
        assert_eq!(beh_matches, vec![(0, vec![2, 0])]);
    }

    #[test]
    fn f08_al_alamin_stretches_ain_lam_not_mim_ya() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let mut registry = FontRegistry::new();
        registry.load_from_assets_dir(&dir);
        let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");

        // Exact iPhone 16 Pro Digital Khatt inner line geometry (`SkiaPage.tsx:187-189` /
        // `engine.rs:7261-7274`): `contentWidth = 386pt`, `lineWidth = 367.84pt`,
        // `fontSize = 1000 * (386 / 17000) * 0.9 = 20.435pt`, zero internal padding.
        let mut v1_metrics = digital_khatt_metrics(367.84, 700.0);
        v1_metrics.padding_horizontal = 0.0;
        v1_metrics.padding_top = 0.0;
        v1_metrics.padding_bottom = 0.0;
        v1_metrics.font_size = 1000.0 * (386.0 / DK_PAGE_WIDTH) * 0.9;

        // DigitalKhattV2 (`DigitalKhattFont.otf`) has ~10% wider natural advances than V1,
        // so use `digital_khatt_metrics(402.0, 874.0)` where V2 also enters Stage 19
        // (`SecondKashidaSameSubWord`) on `ٱلْعَٰلَمِينَ`.
        let v2_metrics = digital_khatt_metrics(402.0, 874.0);

        let mut tested = 0usize;
        for (script, rewayah, role, expected_word, vp_w, vp_h, metrics) in [
            (
                MushafScript::Madani1405,
                RewayahId::Hafs,
                MushafFontRole::DigitalKhattV1,
                "ٱلْعَٰلَمِينَ",
                367.84_f32,
                700.0_f32,
                &v1_metrics,
            ),
            (
                MushafScript::Madani1405,
                RewayahId::Warsh,
                MushafFontRole::DigitalKhattV1,
                "اِ۬ل۟عَٰلَمِينَ",
                367.84_f32,
                700.0_f32,
                &v1_metrics,
            ),
            (
                MushafScript::Madani1421,
                RewayahId::Hafs,
                MushafFontRole::DigitalKhattV2,
                "ٱلْعَٰلَمِينَ",
                402.0_f32,
                874.0_f32,
                &v2_metrics,
            ),
        ] {
            assert!(
                registry.get(role).is_some(),
                "expected bundled font for {role:?}"
            );
            tested += 1;
            let page1 = reader.load_page(script, rewayah, 1).expect("load page 1");
            let shaped = shape_page_with_role_and_basmala(
                &page1, &registry, role, None, vp_w, vp_h, metrics,
            )
            .expect("shape page 1");

            // DB line_number 3 = Ayah Line 2 (`ٱلْحَمْدُ لِلَّهِ رَبِّ ٱلْعَٰلَمِينَ ۝٢`).
            let line = shaped
                .lines
                .iter()
                .find(|l| l.line_number == 3)
                .expect("line 3");
            let word = line
                .words
                .iter()
                .find(|w| w.text == expected_word)
                .unwrap_or_else(|| panic!("missing '{expected_word}' on {rewayah:?} p.1 L3"));

            let chars: Vec<char> = word.text.chars().collect();
            let ain_idx = chars.iter().position(|&c| c == 'ع').expect("ع") as u32;
            let lam_after_ain_idx = chars[(ain_idx as usize) + 1..]
                .iter()
                .position(|&c| c == 'ل')
                .map(|off| ain_idx + 1 + off as u32)
                .expect("ل after ع");
            let mim_idx = chars.iter().position(|&c| c == 'م').expect("م") as u32;
            let ya_idx = chars.iter().position(|&c| c == 'ي').expect("ي") as u32;

            let has_feat = |char_idx: u32, tag: &str| {
                word.features
                    .iter()
                    .any(|f| f.start_char == char_idx && f.tag == tag && f.value > 0)
            };

            assert!(
                has_feat(ain_idx, "cv01"),
                "[{rewayah:?}/{role:?}] expected cv01 kashida on 'ع' (idx {ain_idx}) in '{expected_word}', got {:?}",
                word.features
            );
            assert!(
                has_feat(lam_after_ain_idx, "cv02"),
                "[{rewayah:?}/{role:?}] expected cv02 kashida on 'ل' (idx {lam_after_ain_idx}) in '{expected_word}', got {:?}",
                word.features
            );
            assert!(
                !has_feat(mim_idx, "cv01"),
                "[{rewayah:?}/{role:?}] must NOT stretch 'م' (idx {mim_idx}) in '{expected_word}', got {:?}",
                word.features
            );
            assert!(
                !has_feat(ya_idx, "cv02"),
                "[{rewayah:?}/{role:?}] must NOT apply cv02 on 'ي' (idx {ya_idx}) in '{expected_word}', got {:?}",
                word.features
            );
        }
        assert_eq!(tested, 3);
    }

    #[test]
    fn f04_warsh_page1_line6_preserves_u06ec_dot_and_word_alignment() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let mut registry = FontRegistry::new();
        registry.load_from_assets_dir(&dir);
        let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");

        let mut dk_metrics = digital_khatt_metrics(367.84, 700.0);
        dk_metrics.padding_horizontal = 0.0;
        dk_metrics.padding_top = 0.0;
        dk_metrics.padding_bottom = 0.0;
        dk_metrics.font_size = 1000.0 * (386.0 / DK_PAGE_WIDTH) * 0.9;

        let shrunk_metrics = PageMetrics {
            font_size: 38.0,
            ..dk_metrics.clone()
        };

        let mut tested = 0usize;
        for (script, role, expect_last_word_kashida) in [
            (
                MushafScript::Madani1405,
                MushafFontRole::DigitalKhattV1,
                true,
            ),
            (
                MushafScript::Madani1421,
                MushafFontRole::DigitalKhattV2,
                false,
            ),
        ] {
            let font = registry
                .get(role)
                .unwrap_or_else(|| panic!("expected bundled font for {role:?}"));
            tested += 1;
            let page1 = reader
                .load_page(script, RewayahId::Warsh, 1)
                .expect("load Warsh page 1");

            // 1. Widened / justified path (production iPhone 16 Pro DK metrics).
            let shaped = shape_page_with_role_and_basmala(
                &page1,
                &registry,
                role,
                None,
                367.84,
                700.0,
                &dk_metrics,
            )
            .expect("shape Warsh page 1");

            // DB line_number 7 = Ayah Line 6 (`عَلَي۟هِم۟ ۝٦ غَي۟رِ اِ۬ل۟مَغ۟ضُوبِ عَلَي۟هِم۟`).
            let line = shaped
                .lines
                .iter()
                .find(|l| l.line_number == 7)
                .expect("Warsh p.1 line_number 7 (Ayah L6)");
            let raw_line = page1
                .lines
                .iter()
                .find(|l| l.line_number == 7)
                .expect("raw Warsh line 7");

            // 4 DB MushafWords vs 5 whitespace-delimited tokens (embedded space in `1:7:4`).
            assert_eq!(line.words.len(), 4);
            assert!(line.words[0].text.contains(' '));
            let analyzed = analyze_quran_line(&line.text);
            assert_eq!(analyzed.words.len(), 5);
            assert_eq!(analyzed.aya_space_count, 2);
            assert_eq!(analyzed.simple_space_count, 2);

            // Drawn justified width must match `desired_width` (eliminates -27px shrinkage).
            assert!(
                (line.width - line.stretch.desired_width).abs() < 0.5,
                "[{role:?}] Warsh P1 L6 width {} drifted from desired_width {}",
                line.width,
                line.stretch.desired_width
            );

            // Verify `1:7:6` (`اِ۬ل۟مَغ۟ضُوبِ`) preserves U+06EC dot cleanly at its exact anchor!
            let (_, word_spans) = join_word_texts_with_spans(&raw_line.words);
            let maghdub_word = &line.words[2];
            assert_eq!(maghdub_word.text, "اِ۬ل۟مَغ۟ضُوبِ");
            let (maghdub_start, maghdub_end) = word_spans[2].expect("maghdub span");
            let dot_rel_idx = maghdub_word
                .text
                .chars()
                .position(|c| c == '\u{06EC}')
                .expect("U+06EC in اِ۬ل۟مَغ۟ضُوبِ");
            let dot_line_cluster = (maghdub_start + dot_rel_idx) as u32;
            let alif_line_cluster = maghdub_start as u32;

            // Must NOT misapply `غَي۟رِ`'s char 0/2 features onto `ا` or `U+06EC`!
            assert!(
                !maghdub_word
                    .features
                    .iter()
                    .any(|f| f.start_char <= dot_rel_idx as u32),
                "[{role:?}] corrupted features applied to Alif/U+06EC prefix of اِ۬ل۟مَغ۟ضُوبِ: {:?}",
                maghdub_word.features
            );

            // Compare shaped Alif and U+06EC glyph IDs and y_offset against clean shaping.
            let clean_glyphs =
                font.shape_text_rtl(&maghdub_word.text, line.effective_font_size, &[]);
            let clean_dot = clean_glyphs
                .iter()
                .find(|g| g.cluster == dot_rel_idx as u32)
                .expect("clean U+06EC glyph");
            let clean_alif = clean_glyphs
                .iter()
                .find(|g| g.cluster == 0)
                .expect("clean Alif glyph");

            let shaped_dot = maghdub_word
                .glyphs
                .iter()
                .find(|g| g.cluster == dot_line_cluster)
                .expect("U+06EC glyph must be preserved in shaped اِ۬ل۟مَغ۟ضُوبِ");
            let shaped_alif = maghdub_word
                .glyphs
                .iter()
                .find(|g| g.cluster == alif_line_cluster)
                .expect("Alif glyph in shaped اِ۬ل۟مَغ۟ضُوبِ");

            assert_eq!(
                shaped_dot.glyph_id, clean_dot.glyph_id,
                "[{role:?}] U+06EC glyph_id mismatch"
            );
            assert!(
                (shaped_dot.y_offset - clean_dot.y_offset).abs() < 1e-3,
                "[{role:?}] U+06EC y_offset corrupted: got {}, expected {} (misapplied cv01 on Alif pushes dot to ~1415 em!)",
                shaped_dot.y_offset,
                clean_dot.y_offset
            );
            assert_eq!(
                shaped_alif.glyph_id, clean_alif.glyph_id,
                "[{role:?}] Alif glyph_id substituted by misapplied cv feature"
            );
            assert!(
                line.glyphs.iter().any(|g| g.cluster == dot_line_cluster
                    && g.glyph_id == clean_dot.glyph_id
                    && g.word_id == Some(maghdub_word.word_id)),
                "[{role:?}] line.glyphs must contain preserved U+06EC owned by 1:7:6"
            );

            // On DK V1 (matching `17_mushaf_dk_v1_warsh_page_001_light.png`), left `عَلَي۟هِم۟`
            // (1:7:7, words[3]) receives its own kashida stretching instead of being skipped
            // by the off-by-one shift.
            let last_word = &line.words[3];
            assert_eq!(last_word.text, "عَلَي۟هِم۟");
            if expect_last_word_kashida {
                assert!(
                    last_word
                        .features
                        .iter()
                        .any(|f| f.tag == "cv01" && f.value > 0),
                    "[{role:?}] left عَلَي۟هِم۟ (1:7:7) must receive its own cv01 kashida, got {:?}",
                    last_word.features
                );
                let unstretched_last_w =
                    font.measure_rtl_width(&last_word.text, line.effective_font_size, &[]);
                assert!(
                    last_word.width > unstretched_last_w,
                    "[{role:?}] left عَلَي۟هِم۟ width ({}) must exceed unstretched width ({})",
                    last_word.width,
                    unstretched_last_w
                );
            }

            // Verify right-most `1:7:4` (`عَلَي۟هِم۟ ۝٦`) spans BOTH tokens with justified
            // `aya_space_width` between them.
            let first_word = &line.words[0];
            assert!(
                first_word.glyphs.iter().any(|g| g.cluster == 0)
                    && first_word.glyphs.iter().any(|g| g.cluster == 11),
                "[{role:?}] 1:7:4 must include glyphs for both 'عَلَي۟هِم۟' and '۝٦'"
            );
            let w0_token0_w = font.measure_rtl_width("عَلَي۟هِم۟", line.effective_font_size, &[]);
            let w0_token1_w = font.measure_rtl_width("۝٦", line.effective_font_size, &[]);
            assert!(
                first_word.width > w0_token0_w + w0_token1_w,
                "[{role:?}] 1:7:4 width ({}) must include justified aya_space_width between tokens",
                first_word.width
            );

            // Verify EVERY glyph's cluster falls inside its owning MushafWord's exact char span,
            // and EVERY word_id forms a single contiguous slice in `line.glyphs`.
            let mut seen_word_ids = Vec::new();
            let mut prev_wid: Option<u32> = None;
            for g in &line.glyphs {
                let wid = g.word_id.expect("widened glyph must have word_id");
                let word_idx = line
                    .words
                    .iter()
                    .position(|w| w.word_id == wid)
                    .expect("known word_id");
                let (s, e) = word_spans[word_idx].expect("span");
                let c = g.cluster as usize;
                assert!(
                    c >= s && c <= e,
                    "[{role:?}] glyph cluster {c} outside owning word[{word_idx}] span {s}..={e}"
                );
                if prev_wid != Some(wid) {
                    assert!(
                        !seen_word_ids.contains(&wid),
                        "[{role:?}] word_id {wid} is non-contiguous in line.glyphs"
                    );
                    seen_word_ids.push(wid);
                    prev_wid = Some(wid);
                }
            }
            assert_eq!(seen_word_ids.len(), 4);
            assert!(
                (maghdub_start..=maghdub_end).contains(&(dot_line_cluster as usize)),
                "dot cluster in maghdub span"
            );

            // 2. Shrunk-font (`else`) path must also align clusters & word_ids 1:1 with `line.words`.
            let shaped_shrunk = shape_page_with_role_and_basmala(
                &page1,
                &registry,
                role,
                None,
                367.84,
                700.0,
                &shrunk_metrics,
            )
            .expect("shape shrunk Warsh page 1");
            let shrunk_line = shaped_shrunk
                .lines
                .iter()
                .find(|l| l.line_number == 7)
                .expect("shrunk line 7");
            assert!(shrunk_line.stretch.font_size_ratio < 1.0);
            let shrunk_maghdub = &shrunk_line.words[2];
            assert_eq!(shrunk_maghdub.text, "اِ۬ل۟مَغ۟ضُوبِ");
            assert!(
                shrunk_maghdub
                    .glyphs
                    .iter()
                    .any(|g| g.cluster == dot_line_cluster && g.glyph_id == clean_dot.glyph_id),
                "[{role:?}] shrunk path must preserve U+06EC glyph ownership on 1:7:6"
            );
            assert!(
                !shrunk_line.words[3].glyphs.is_empty(),
                "[{role:?}] shrunk path must populate glyphs for 1:7:7"
            );
        }
        assert_eq!(tested, 2);
    }

    #[test]
    fn m9_2v_03_page42_line1_rub_el_hizb_tilka_matches_justification_service() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let mut registry = FontRegistry::new();
        registry.load_from_assets_dir(&dir);
        let Some(font) = registry.get(MushafFontRole::DigitalKhattV1) else {
            return;
        };
        let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
        let page42 = reader
            .load_page(MushafScript::Madani1405, RewayahId::Hafs, 42)
            .expect("load page 42");

        // Exact iPhone 17 Pro (`402pt`, `contentWidth = 386pt`, `lineWidth = 367.84pt`) DK V1 metrics.
        let mut metrics = digital_khatt_metrics(367.84, 700.0);
        metrics.padding_horizontal = 0.0;
        metrics.padding_top = 0.0;
        metrics.padding_bottom = 0.0;
        metrics.font_size = 1000.0 * (386.0 / DK_PAGE_WIDTH) * 0.9;

        let shaped = shape_page_with_role_and_basmala(
            &page42,
            &registry,
            MushafFontRole::DigitalKhattV1,
            None,
            367.84,
            700.0,
            &metrics,
        )
        .expect("shape page 42");

        let line1 = shaped
            .lines
            .iter()
            .find(|l| l.line_number == 1)
            .expect("page 42 line 1");
        let tilka = &line1.words[0];
        assert_eq!(tilka.text, "۞تِلْكَ");

        let has_feat = |char_idx: u32, tag: &str, val: u32| {
            tilka
                .features
                .iter()
                .any(|f| f.start_char == char_idx && f.tag == tag && f.value == val)
        };

        // Stage 2: final Kaf (index 5) receives cv01 = 2; Fatha (index 6) receives cv01 = 1.
        assert!(
            has_feat(5, "cv01", 2),
            "expected Stage 2 cv01=2 on final Kaf (idx 5) of ۞تِلْكَ, got {:?}",
            tilka.features
        );
        // Stage 4: OtherKashidas(1) stretches ت (idx 1) + ل (idx 3) matching develop-ref Skia.
        assert!(
            has_feat(1, "cv01", 1) && has_feat(1, "cv10", 1) && has_feat(3, "cv02", 2),
            "expected Stage 4 OtherKashida(1) on ت+ل of ۞تِلْكَ, got {:?}",
            tilka.features
        );
        // Width matches desired_width cleanly after spaceFitExtra.
        assert!(
            (line1.width - line1.stretch.desired_width).abs() < 0.5,
            "page 42 line 1 width {} drifted from desired {}",
            line1.width,
            line1.stretch.desired_width
        );
        let base_tilka_w = font.measure_rtl_width(&tilka.text, line1.effective_font_size, &[]);
        assert!(
            tilka.width > base_tilka_w + 10.0,
            "expected extended ۞تِلْكَ width ({}) well above base ({})",
            tilka.width,
            base_tilka_w
        );
    }

    // @ai-start
    #[test]
    fn indopak_space_elasticity_matches_the_fixed_space_width() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let mut registry = FontRegistry::new();
        registry.load_from_assets_dir(&dir);
        let reader = MushafReader::open_assets_dir(&dir).expect("open mushaf reader");
        let page = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 3)
            .expect("load p.3");
        let metrics = digital_khatt_metrics(390.0, 844.0);
        let shaped = shape_page_with_role_and_basmala(
            &page,
            &registry,
            MushafFontRole::IndoPak,
            None,
            390.0,
            844.0,
            &metrics,
        )
        .expect("shape IndoPak p.3");

        let line8 = shaped
            .lines
            .iter()
            .find(|l| l.line_number == 8)
            .expect("page 3 line 8");
        assert!(line8.stretch.kashida_expansions_applied > 0);
        assert!((line8.width - line8.stretch.desired_width).abs() < 0.5);
    }
    // @ai-end
}
