//! Mushaf font roles, parsed font metrics and the loaded `MushafFont`.

use std::collections::HashSet;
use std::fs;
use std::path::Path;
use std::str::FromStr;
use std::sync::Arc;

use bayaan_models::{BayaanError, BayaanResult, MushafRenderer, MushafScript, RewayahId};
use rustybuzz::{Direction, Feature, Language, ShapePlan, script};
use serde::{Deserialize, Serialize};
use ttf_parser::{Face as TtfFace, Tag};

use super::{MushafShaperSession, OpenTypeFeatureSpan, PositionedGlyph};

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
    pub(super) bytes: Arc<Vec<u8>>,
    pub(super) face_index: u32,
    pub(super) metrics: FontMetrics,
    /// Pre-compiled reusable `rustybuzz::ShapePlan` for `(RTL, ARABIC, "ar", &[])`.
    pub(super) default_plan: Arc<ShapePlan>,
    /// Pre-compiled reusable `rustybuzz::ShapePlan` for global `basm=1` (when supported).
    pub(super) basm_plan: Option<Arc<ShapePlan>>,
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
    pub(super) fn start_session(&self) -> Option<MushafShaperSession<'_>> {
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
