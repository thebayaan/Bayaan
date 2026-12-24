//! Hit testing words in a page geometry.

use super::{PageGeometry, WordHit};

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
