//! Deterministic Mushaf line-justification, page geometry, and O(log n) hit-testing.
//!
//! Computes resolution-independent normalized rects (`0.0..=1.0`) and exact pixel
//! rects for every line, word, and verse highlight span so Android Canvas and iOS
//! CoreText render identically with zero layout drift.

use std::collections::HashMap;

use bayaan_models::{
    BayaanError, BayaanResult, MushafLineType, MushafScript, MushafWord, PageLayout, RewayahId,
    VerseKey,
};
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

/// Performs **O(log L + log W) = O(log n)** tap hit-testing on [`PageGeometry`].
///
/// Exploits the layout invariants:
/// - `geometry.lines` is strictly sorted ascending by `rect.y`
/// - Each `line.words` is strictly sorted descending by `rect.x` (RTL order)
pub fn hit_test(geometry: &PageGeometry, x: f32, y: f32) -> Option<WordHit> {
    if !x.is_finite() || !y.is_finite() || geometry.lines.is_empty() {
        return None;
    }

    // 1. O(log L) binary search for the first line whose bottom >= y.
    let line_idx = geometry
        .lines
        .partition_point(|line| line.rect.bottom() < y);
    let line = geometry.lines.get(line_idx)?;
    if y < line.rect.y || y > line.rect.bottom() || line.words.is_empty() {
        return None;
    }

    // 2. O(log W) binary search on RTL-ordered words (rect.x strictly descending).
    // First word with `word.rect.x <= x` is the only word that can contain `x`.
    let word_idx = line.words.partition_point(|word| word.rect.x > x);
    let word = line.words.get(word_idx)?;
    if word.rect.contains(x, y) {
        Some(WordHit::from(word))
    } else {
        None
    }
}

/// Performs O(log n) hit-testing with a fallback touch slop (`max_distance_px`)
/// for imprecise finger taps landing in narrow inter-word or inter-line gaps.
pub fn hit_test_nearest(
    geometry: &PageGeometry,
    x: f32,
    y: f32,
    max_distance_px: f32,
) -> Option<WordHit> {
    if !x.is_finite() || !y.is_finite() || !max_distance_px.is_finite() || max_distance_px < 0.0 {
        return None;
    }
    if let Some(exact) = hit_test(geometry, x, y) {
        return Some(exact);
    }
    if geometry.lines.is_empty() {
        return None;
    }

    // Check at most the two lines bracketing `y`.
    let line_idx = geometry
        .lines
        .partition_point(|line| line.rect.bottom() < y);
    let mut best: Option<(f32, WordHit)> = None;

    for candidate_line_idx in [line_idx.checked_sub(1), Some(line_idx)]
        .into_iter()
        .flatten()
    {
        let Some(line) = geometry.lines.get(candidate_line_idx) else {
            continue;
        };
        if line.words.is_empty() {
            continue;
        }
        // Check at most the two words bracketing `x` in RTL order.
        let word_idx = line.words.partition_point(|word| word.rect.x > x);
        for candidate_word_idx in [word_idx.checked_sub(1), Some(word_idx)]
            .into_iter()
            .flatten()
        {
            if let Some(word) = line.words.get(candidate_word_idx) {
                let dist = word.rect.distance_to_point(x, y);
                if dist <= max_distance_px && best.is_none_or(|(best_d, _)| dist < best_d) {
                    best = Some((dist, WordHit::from(word)));
                }
            }
        }
    }

    best.map(|(_, hit)| hit)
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

#[cfg(test)]
mod tests {
    use super::*;
    use bayaan_models::MushafLine;

    fn make_word(
        id: u32,
        verse_key: VerseKey,
        pos: u16,
        text: &str,
        is_ayah_end: bool,
        page_number: u16,
        line_number: u8,
    ) -> MushafWord {
        MushafWord {
            id,
            location: format!("{}:{}:{pos}", verse_key.surah, verse_key.ayah),
            verse_key,
            position: pos,
            text: text.to_owned(),
            is_ayah_end,
            page_number,
            line_number,
        }
    }

    fn make_fatiha_page() -> PageLayout {
        PageLayout {
            page_number: 1,
            script: MushafScript::Madani1421,
            rewayah: RewayahId::Hafs,
            juz_number: Some(1),
            hizb_number: Some(1),
            lines: vec![
                MushafLine {
                    page_number: 1,
                    line_number: 1,
                    line_type: MushafLineType::SurahName,
                    is_centered: true,
                    surah_number: Some(1),
                    first_word_id: None,
                    last_word_id: None,
                    words: Vec::new(),
                },
                MushafLine {
                    page_number: 1,
                    line_number: 2,
                    line_type: MushafLineType::Ayah,
                    is_centered: true,
                    surah_number: None,
                    first_word_id: Some(1),
                    last_word_id: Some(5),
                    words: vec![
                        make_word(1, VerseKey { surah: 1, ayah: 1 }, 1, "بِسْمِ", false, 1, 2),
                        make_word(2, VerseKey { surah: 1, ayah: 1 }, 2, "ٱللَّهِ", false, 1, 2),
                        make_word(3, VerseKey { surah: 1, ayah: 1 }, 3, "ٱلرَّحْمَٰنِ", false, 1, 2),
                        make_word(4, VerseKey { surah: 1, ayah: 1 }, 4, "ٱلرَّحِيمِ", false, 1, 2),
                        make_word(5, VerseKey { surah: 1, ayah: 1 }, 5, "۝١", true, 1, 2),
                    ],
                },
                MushafLine {
                    page_number: 1,
                    line_number: 3,
                    line_type: MushafLineType::Ayah,
                    is_centered: true,
                    surah_number: None,
                    first_word_id: Some(6),
                    last_word_id: Some(10),
                    words: vec![
                        make_word(6, VerseKey { surah: 1, ayah: 2 }, 1, "ٱلْحَمْدُ", false, 1, 3),
                        make_word(7, VerseKey { surah: 1, ayah: 2 }, 2, "لِلَّهِ", false, 1, 3),
                        make_word(8, VerseKey { surah: 1, ayah: 2 }, 3, "رَبِّ", false, 1, 3),
                        make_word(9, VerseKey { surah: 1, ayah: 2 }, 4, "ٱلْعَٰلَمِينَ", false, 1, 3),
                        make_word(10, VerseKey { surah: 1, ayah: 2 }, 5, "۝٢", true, 1, 3),
                    ],
                },
            ],
        }
    }

    fn make_full_15_line_page() -> PageLayout {
        let mut lines = Vec::new();
        let mut word_id = 100u32;
        for ln in 1..=15u8 {
            let mut words = Vec::new();
            // Spread verse 2:10 across lines 1 & 2 to test multi-line verse geometry
            for pos in 1..=7u16 {
                let ayah = if ln <= 2 { 10 } else { u16::from(ln) + 10 };
                let is_end = pos == 7 && ln != 1;
                words.push(make_word(
                    word_id,
                    VerseKey { surah: 2, ayah },
                    pos,
                    if is_end {
                        "۝"
                    } else {
                        "يُؤْمِنُونَ"
                    },
                    is_end,
                    3,
                    ln,
                ));
                word_id += 1;
            }
            lines.push(MushafLine {
                page_number: 3,
                line_number: ln,
                line_type: MushafLineType::Ayah,
                is_centered: false,
                surah_number: None,
                first_word_id: words.first().map(|w| w.id),
                last_word_id: words.last().map(|w| w.id),
                words,
            });
        }
        PageLayout {
            page_number: 3,
            script: MushafScript::Madani1421,
            rewayah: RewayahId::Hafs,
            juz_number: Some(1),
            hizb_number: Some(1),
            lines,
        }
    }

    #[test]
    fn centered_opening_page_lays_out_rtl_symmetrically() {
        let page = make_fatiha_page();
        let metrics = PageMetrics::for_viewport(390.0, 844.0);
        let geom = layout_page_geometry(&page, 390.0, 844.0, &metrics).expect("layout page 1");

        assert_eq!(geom.lines.len(), 3);
        assert_eq!(geom.lines[0].alignment, LineAlignment::CenteredRtl);
        assert_eq!(geom.lines[1].alignment, LineAlignment::CenteredRtl);

        // Opening frame is vertically centered inside content_rect.
        assert!(geom.lines[0].rect.y > geom.content_rect.y);
        assert!(geom.lines[2].rect.bottom() < geom.content_rect.bottom());

        // Centered line content is horizontally centered inside the viewport.
        let l1 = &geom.lines[1];
        let center_diff = (l1.content_rect.center_x() - geom.content_rect.center_x()).abs();
        assert!(
            center_diff < 0.01,
            "expected centered line, diff={center_diff}"
        );

        // RTL ordering: word 0 is rightmost, word 4 is leftmost, strictly non-overlapping.
        for pair in l1.words.windows(2) {
            assert!(
                pair[0].rect.x > pair[1].rect.right(),
                "expected RTL descending x without overlap"
            );
        }
    }

    #[test]
    fn full_15_line_page_justifies_edge_to_edge_and_computes_multiline_verse_rects() {
        let page = make_full_15_line_page();
        let metrics = PageMetrics::for_viewport(420.0, 900.0);
        let geom =
            layout_page_geometry(&page, 420.0, 900.0, &metrics).expect("layout 15-line page");

        assert_eq!(geom.lines.len(), 15);
        for line in &geom.lines {
            assert_eq!(line.alignment, LineAlignment::JustifiedRtl);
            let first = line.words.first().expect("rightmost word");
            let last = line.words.last().expect("leftmost word");
            assert!(
                (first.rect.right() - geom.content_rect.right()).abs() < 0.5,
                "rightmost word should align flush right"
            );
            assert!(
                (last.rect.x - geom.content_rect.x).abs() < 0.5,
                "leftmost word should align flush left"
            );
            // Normalized coordinates stay strictly within [0.0, 1.0].
            for w in &line.words {
                assert!(w.normalized.x >= 0.0 && w.normalized.right() <= 1.0001);
                assert!(w.normalized.y >= 0.0 && w.normalized.bottom() <= 1.0001);
            }
        }

        // Verse 2:10 spans lines 1 and 2 -> 2 line highlight rects, unioned bounding box.
        let v_2_10 = geom
            .verse_geometry(VerseKey { surah: 2, ayah: 10 })
            .expect("verse 2:10 geometry");
        assert_eq!(v_2_10.line_rects.len(), 2);
        assert_eq!(v_2_10.line_rects[0].line_number, 1);
        assert_eq!(v_2_10.line_rects[1].line_number, 2);
        assert!(v_2_10.bounding_rect.bottom() > v_2_10.line_rects[0].rect.bottom());
    }

    #[test]
    fn hit_test_matches_every_word_and_rejects_gaps_and_out_of_bounds() {
        let page = make_full_15_line_page();
        let metrics = PageMetrics::for_viewport(420.0, 900.0);
        let geom = layout_page_geometry(&page, 420.0, 900.0, &metrics).expect("layout page");

        // Every single word's center must hit itself via O(log n) binary search.
        for line in &geom.lines {
            for word in &line.words {
                let hit = hit_test(&geom, word.rect.center_x(), word.rect.center_y())
                    .expect("center of word must hit");
                assert_eq!(hit.word_id, word.word_id);
                assert_eq!(hit.verse_key, word.verse_key);
                assert_eq!(hit.position, word.position);
                assert_eq!(hit.line_number, word.line_number);
            }
            // Midpoint of inter-word gap must miss exact hit_test, but succeed on hit_test_nearest.
            if line.words.len() >= 2 {
                let gap_x = (line.words[1].rect.right() + line.words[0].rect.x) * 0.5;
                let y = line.words[0].rect.center_y();
                if line.words[0].rect.x - line.words[1].rect.right() > 1.0 {
                    assert!(hit_test(&geom, gap_x, y).is_none());
                    let nearest = hit_test_nearest(&geom, gap_x, y, 30.0)
                        .expect("nearest should resolve gap tap");
                    assert!(
                        nearest.word_id == line.words[0].word_id
                            || nearest.word_id == line.words[1].word_id
                    );
                }
            }
        }

        // Out-of-bounds and non-finite coordinates return None cleanly (never panic).
        assert!(hit_test(&geom, -10.0, 50.0).is_none());
        assert!(hit_test(&geom, 9999.0, 50.0).is_none());
        assert!(hit_test(&geom, f32::NAN, 50.0).is_none());
        assert!(hit_test(&geom, 50.0, f32::INFINITY).is_none());
    }

    #[test]
    fn crowded_line_compresses_cleanly_without_overflow_or_overlap() {
        let mut words = Vec::new();
        for i in 1..=20u16 {
            words.push(make_word(
                u32::from(i),
                VerseKey {
                    surah: 2,
                    ayah: 282,
                },
                i,
                "فَسَيَكْفِيكَهُمُ",
                i == 20,
                48,
                1,
            ));
        }
        let page = PageLayout {
            page_number: 48,
            script: MushafScript::Madani1421,
            rewayah: RewayahId::Hafs,
            juz_number: Some(3),
            hizb_number: Some(5),
            lines: vec![MushafLine {
                page_number: 48,
                line_number: 1,
                line_type: MushafLineType::Ayah,
                is_centered: false,
                surah_number: None,
                first_word_id: Some(1),
                last_word_id: Some(20),
                words,
            }],
        };

        let metrics = PageMetrics::for_viewport(320.0, 568.0);
        let geom = layout_page_geometry(&page, 320.0, 568.0, &metrics).expect("crowded layout");
        let line = &geom.lines[0];
        assert_eq!(line.words.len(), 20);
        for w in &line.words {
            assert!(w.rect.width > 0.0);
            assert!(w.rect.x >= geom.content_rect.x - 0.5);
            assert!(w.rect.right() <= geom.content_rect.right() + 0.5);
        }
        for pair in line.words.windows(2) {
            assert!(pair[0].rect.x >= pair[1].rect.right() - 0.01);
        }
    }

    #[test]
    fn invalid_viewports_return_error() {
        let page = make_fatiha_page();
        let metrics = PageMetrics::default();
        assert!(layout_page_geometry(&page, 0.0, 800.0, &metrics).is_err());
        assert!(layout_page_geometry(&page, 400.0, -1.0, &metrics).is_err());
        assert!(layout_page_geometry(&page, f32::NAN, 800.0, &metrics).is_err());
    }

    #[test]
    fn custom_shaper_widths_single_word_line_and_multiple_verses_per_line() {
        let page = PageLayout {
            page_number: 604,
            script: MushafScript::Madani1421,
            rewayah: RewayahId::Hafs,
            juz_number: Some(30),
            hizb_number: Some(60),
            lines: vec![
                MushafLine {
                    page_number: 604,
                    line_number: 1,
                    line_type: MushafLineType::SurahName,
                    is_centered: true,
                    surah_number: Some(112),
                    first_word_id: None,
                    last_word_id: None,
                    words: Vec::new(),
                },
                MushafLine {
                    page_number: 604,
                    line_number: 2,
                    line_type: MushafLineType::Basmallah,
                    is_centered: true,
                    surah_number: Some(112),
                    first_word_id: None,
                    last_word_id: None,
                    words: Vec::new(),
                },
                MushafLine {
                    page_number: 604,
                    line_number: 3,
                    line_type: MushafLineType::Ayah,
                    is_centered: false,
                    surah_number: None,
                    first_word_id: Some(1),
                    last_word_id: Some(4),
                    words: vec![
                        make_word(
                            1,
                            VerseKey {
                                surah: 112,
                                ayah: 1,
                            },
                            1,
                            "قُلْ",
                            false,
                            604,
                            3,
                        ),
                        make_word(
                            2,
                            VerseKey {
                                surah: 112,
                                ayah: 1,
                            },
                            2,
                            "۝١",
                            true,
                            604,
                            3,
                        ),
                        make_word(
                            3,
                            VerseKey {
                                surah: 112,
                                ayah: 2,
                            },
                            1,
                            "ٱللَّهُ",
                            false,
                            604,
                            3,
                        ),
                        make_word(
                            4,
                            VerseKey {
                                surah: 112,
                                ayah: 2,
                            },
                            2,
                            "۝٢",
                            true,
                            604,
                            3,
                        ),
                    ],
                },
                MushafLine {
                    page_number: 604,
                    line_number: 4,
                    line_type: MushafLineType::Ayah,
                    is_centered: false,
                    surah_number: None,
                    first_word_id: Some(5),
                    last_word_id: Some(5),
                    words: vec![make_word(
                        5,
                        VerseKey {
                            surah: 112,
                            ayah: 3,
                        },
                        1,
                        "لَمْ",
                        false,
                        604,
                        4,
                    )],
                },
            ],
        };

        let mut custom = HashMap::new();
        custom.insert(1, 55.0);
        custom.insert(3, 80.0);
        let metrics = PageMetrics::default();
        let geom = layout_page_geometry_with_widths(&page, 400.0, 800.0, &metrics, Some(&custom))
            .expect("custom layout");

        assert!((geom.word_box(1).expect("word 1").rect.width - 55.0).abs() < 0.01);
        assert!((geom.word_box(3).expect("word 3").rect.width - 80.0).abs() < 0.01);
        assert_eq!(geom.lines[3].alignment, LineAlignment::RightAlignedRtl);
        assert!((geom.lines[3].words[0].rect.right() - geom.content_rect.right()).abs() < 0.01);

        // Two distinct verses sharing line 3 must have disjoint highlight rects.
        let v1 = geom
            .verse_geometry(VerseKey {
                surah: 112,
                ayah: 1,
            })
            .expect("112:1");
        let v2 = geom
            .verse_geometry(VerseKey {
                surah: 112,
                ayah: 2,
            })
            .expect("112:2");
        assert!(v1.bounding_rect.x > v2.bounding_rect.right());

        // Tapping on SurahName or Basmallah lines yields None cleanly.
        assert!(
            hit_test(
                &geom,
                geom.lines[0].rect.center_x(),
                geom.lines[0].rect.center_y()
            )
            .is_none()
        );
        assert!(
            hit_test(
                &geom,
                geom.lines[1].rect.center_x(),
                geom.lines[1].rect.center_y()
            )
            .is_none()
        );
    }
}
