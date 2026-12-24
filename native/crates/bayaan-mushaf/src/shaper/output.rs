//! OpenType feature spans and the shaped glyph, word, line and page records.

use bayaan_models::{MushafLineType, MushafScript, VerseKey};
use rustybuzz::Feature;
use serde::{Deserialize, Serialize};
use ttf_parser::Tag;

use crate::justify::{LineAlignment, PageGeometry};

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

    pub(super) fn to_rb(&self) -> Feature {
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
