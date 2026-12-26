//! Rects, page metrics, word, line and verse geometry types.

use bayaan_models::{MushafLineType, MushafScript, RewayahId, VerseKey};
use serde::{Deserialize, Serialize};

/// Axis-aligned rectangle in pixel or normalized `[0.0, 1.0]` coordinates.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct Rect {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

impl Rect {
    /// Constructs a rectangle from origin and dimensions.
    pub const fn new(x: f32, y: f32, width: f32, height: f32) -> Self {
        Self {
            x,
            y,
            width,
            height,
        }
    }

    /// Right edge (`x + width`).
    pub fn right(self) -> f32 {
        self.x + self.width
    }

    /// Bottom edge (`y + height`).
    pub fn bottom(self) -> f32 {
        self.y + self.height
    }

    /// Horizontal center.
    pub fn center_x(self) -> f32 {
        self.x + self.width * 0.5
    }

    /// Vertical center.
    pub fn center_y(self) -> f32 {
        self.y + self.height * 0.5
    }

    /// Returns true if `(px, py)` lies inside or on the border of this rectangle.
    pub fn contains(self, px: f32, py: f32) -> bool {
        px >= self.x && px <= self.right() && py >= self.y && py <= self.bottom()
    }

    /// Returns the smallest rectangle enclosing both `self` and `other`.
    pub fn union(self, other: Self) -> Self {
        let min_x = self.x.min(other.x);
        let min_y = self.y.min(other.y);
        let max_x = self.right().max(other.right());
        let max_y = self.bottom().max(other.bottom());
        Self {
            x: min_x,
            y: min_y,
            width: (max_x - min_x).max(0.0),
            height: (max_y - min_y).max(0.0),
        }
    }

    /// Converts pixel coordinates to `[0.0, 1.0]` viewport-normalized coordinates.
    pub fn normalize(self, viewport_width: f32, viewport_height: f32) -> Self {
        Self {
            x: self.x / viewport_width,
            y: self.y / viewport_height,
            width: self.width / viewport_width,
            height: self.height / viewport_height,
        }
    }

    /// Euclidean distance from point `(px, py)` to the nearest point inside this rect (`0.0` if inside).
    pub fn distance_to_point(self, px: f32, py: f32) -> f32 {
        let dx = if px < self.x {
            self.x - px
        } else if px > self.right() {
            px - self.right()
        } else {
            0.0
        };
        let dy = if py < self.y {
            self.y - py
        } else if py > self.bottom() {
            py - self.bottom()
        } else {
            0.0
        };
        dx.hypot(dy)
    }
}

/// Configurable typography & margin metrics for Mushaf page geometry calculation.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PageMetrics {
    pub padding_top: f32,
    pub padding_bottom: f32,
    pub padding_horizontal: f32,
    /// Base Mushaf font size in logical pixels.
    pub font_size: f32,
    /// Minimum inter-word spacing on crowded justified lines.
    pub min_word_gap: f32,
    /// Preferred inter-word spacing on centered lines (Al-Fatiha, Al-Baqara p.2, short endings).
    pub preferred_word_gap: f32,
    /// Fraction of the line slot height occupied by glyph bounds (`0.1..=1.0`).
    pub line_height_ratio: f32,
    /// Fraction of the line slot height occupied by a Surah header banner.
    pub surah_header_height_ratio: f32,
    /// Fraction of the line slot height occupied by a Basmala ornament.
    pub basmala_height_ratio: f32,
    /// Deterministic width multiplier per base Arabic letter relative to `font_size`.
    pub char_advance_factor: f32,
    /// Deterministic width multiplier for ayah-end marker ornaments relative to `font_size`.
    pub ayah_end_width_factor: f32,
}

impl Default for PageMetrics {
    fn default() -> Self {
        Self {
            padding_top: 24.0,
            padding_bottom: 24.0,
            padding_horizontal: 16.0,
            font_size: 22.0,
            min_word_gap: 3.0,
            preferred_word_gap: 6.0,
            line_height_ratio: 0.84,
            surah_header_height_ratio: 0.92,
            basmala_height_ratio: 0.80,
            char_advance_factor: 0.46,
            ayah_end_width_factor: 1.10,
        }
    }
}

impl PageMetrics {
    /// Derives responsive metrics scaled cleanly for a given viewport size.
    pub fn for_viewport(viewport_width: f32, viewport_height: f32) -> Self {
        let base_font = (viewport_width / 17.5).clamp(14.0, 40.0);
        Self {
            padding_top: (viewport_height * 0.03).clamp(12.0, 48.0),
            padding_bottom: (viewport_height * 0.03).clamp(12.0, 48.0),
            padding_horizontal: (viewport_width * 0.045).clamp(10.0, 48.0),
            font_size: base_font,
            min_word_gap: (base_font * 0.14).max(2.0),
            preferred_word_gap: (base_font * 0.28).max(4.0),
            ..Self::default()
        }
    }
}

/// Horizontal RTL alignment mode applied to a Mushaf line.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LineAlignment {
    /// Full edge-to-edge justification across the page column (standard 15-line full Mushaf lines).
    JustifiedRtl,
    /// Centered horizontally inside the page column (Al-Fatiha p.1, Al-Baqara p.2, short ending lines).
    CenteredRtl,
    /// Right-aligned RTL (single-word non-centered line).
    RightAlignedRtl,
}

/// Positioned word bounding box in both pixel and normalized coordinates.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct WordBox {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_number: u8,
    pub is_ayah_end: bool,
    pub rect: Rect,
    pub normalized: Rect,
}

/// Positioned Mushaf line geometry.
///
/// `words` are stored in **RTL reading order**: `words[0]` is the rightmost word
/// (largest `rect.x`) and `words[last]` is the leftmost word (smallest `rect.x`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LineGeometry {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub alignment: LineAlignment,
    pub surah_number: Option<u16>,
    /// Full vertical line slot rectangle spanning the column width.
    pub rect: Rect,
    /// Tight bounding rectangle of the rendered words or ornament on this line.
    pub content_rect: Rect,
    pub normalized_rect: Rect,
    pub words: Vec<WordBox>,
}

/// One per-line highlight segment belonging to a verse.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VerseHighlightRect {
    pub verse_key: VerseKey,
    pub line_number: u8,
    pub rect: Rect,
    pub normalized: Rect,
}

/// Aggregated highlight geometry for one verse on a page.
///
/// Use `line_rects` for crisp line-by-line highlights (tap, follow-along playback,
/// search flash, bookmark/note highlight) and `bounding_rect` for scroll/popover anchoring.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VerseGeometry {
    pub verse_key: VerseKey,
    pub line_rects: Vec<VerseHighlightRect>,
    pub bounding_rect: Rect,
    pub normalized_bounding_rect: Rect,
}

/// Complete deterministic geometry for one rendered Mushaf page.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PageGeometry {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub viewport_width: f32,
    pub viewport_height: f32,
    pub content_rect: Rect,
    /// Sorted strictly ascending by `rect.y` for O(log L) vertical binary search.
    pub lines: Vec<LineGeometry>,
    /// All verses appearing on this page in reading order.
    pub verses: Vec<VerseGeometry>,
}

impl PageGeometry {
    /// Looks up highlight geometry for `verse_key` on this page.
    pub fn verse_geometry(&self, verse_key: VerseKey) -> Option<&VerseGeometry> {
        self.verses.iter().find(|v| v.verse_key == verse_key)
    }

    /// Looks up a positioned word box by its Digital Khatt `word_id`.
    pub fn word_box(&self, word_id: u32) -> Option<&WordBox> {
        self.lines
            .iter()
            .flat_map(|line| line.words.iter())
            .find(|w| w.word_id == word_id)
    }
}

/// Result of tapping a word on a rendered Mushaf page.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct WordHit {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_number: u8,
    pub is_ayah_end: bool,
    pub rect: Rect,
}

impl From<&WordBox> for WordHit {
    fn from(w: &WordBox) -> Self {
        Self {
            word_id: w.word_id,
            verse_key: w.verse_key,
            position: w.position,
            line_number: w.line_number,
            is_ayah_end: w.is_ayah_end,
            rect: w.rect,
        }
    }
}
