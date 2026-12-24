//! Hit testing words in placed QCF lines.

use bayaan_models::VerseKey;

use super::{QcfLineType, QcfPageModel, QcfPlacedLineMetrics, QcfWordHit};

/// Exact QCF tap hit-test matching `develop-ref/services/mushaf/QCFPageLayout.ts::qcfWordAt` 1:1.
///
/// Finds the line slot containing `y`, then the word nearest `x` on that line, returning `None`
/// on surah/basmala lines or when `x` is farther than `max(gap, font_size * 0.25)` from any word.
pub fn hit_test_qcf_placed_lines(
    page: &QcfPageModel,
    lines: &[QcfPlacedLineMetrics],
    x: f32,
    y: f32,
) -> Option<QcfWordHit> {
    let placed = lines
        .iter()
        .find(|line| y >= line.y_top && y < line.y_top + line.height)?;
    if placed.line_type != QcfLineType::Ayah || placed.word_xs.is_empty() {
        return None;
    }
    let model_line = page.lines.get(placed.line_index as usize)?;
    let word_count = placed
        .word_xs
        .len()
        .min(placed.word_widths.len())
        .min(model_line.words.len());
    if word_count == 0 {
        return None;
    }

    let slack = placed.gap.max(placed.font_size * 0.25);
    let mut best_idx: Option<usize> = None;
    let mut best_dist = f32::INFINITY;

    for idx in 0..word_count {
        let left = placed.word_xs[idx];
        let width = placed.word_widths[idx];
        let distance = if x < left {
            left - x
        } else if x > left + width {
            x - (left + width)
        } else {
            0.0
        };
        if distance < best_dist {
            best_dist = distance;
            best_idx = Some(idx);
        }
    }

    let idx = best_idx?;
    if best_dist > slack {
        return None;
    }
    let word = &model_line.words[idx];
    let verse_key = VerseKey::new(word.surah, word.ayah).ok()?;
    Some(QcfWordHit {
        line_index: placed.line_index,
        line_number: placed.line_number,
        word_index: idx as u32,
        word_id: word.id,
        verse_key,
        position: word.position,
        glyph: word.glyph.clone(),
        is_ayah_end: word.is_ayah_end,
        x: placed.word_xs[idx],
        y_top: placed.y_top,
        width: placed.word_widths[idx],
        height: placed.height,
    })
}
