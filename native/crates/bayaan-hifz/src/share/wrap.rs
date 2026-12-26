//! Greedy word wrap driven by Paint-measured advance widths supplied by the host.
//!
//! Widths are in logical (reading) order, so the same routine serves RTL Arabic and LTR
//! translations: line `i` holds words `start..end` of the logical sequence and the host
//! draws it centered / right-aligned with the platform's bidi shaping.

/// Tolerance so a line that fits exactly is not broken by float noise.
const EPS: f32 = 1e-3;

/// One wrapped line: words `start..end` (exclusive end) and the line's total width.
#[derive(Debug, Clone, Copy, PartialEq)]
pub struct LineBreak {
    pub start: u32,
    pub end: u32,
    pub width: f32,
}

fn sane(v: f32) -> f32 {
    if v.is_finite() && v > 0.0 { v } else { 0.0 }
}

/// Greedy wrap of words with the given advance widths and inter-word `space` into lines of at
/// most `max_width`. A word wider than `max_width` gets a line of its own (never dropped).
/// Non-finite / negative inputs are treated as `0`.
pub fn wrap_words(advance_widths: &[f32], space: f32, max_width: f32) -> Vec<LineBreak> {
    wrap_scaled(advance_widths, space, 1.0, max_width)
}

/// Like [`wrap_words`] with every width multiplied by `factor` first (used to re-wrap
/// reference-size measurements at a candidate font size without allocating).
pub fn wrap_scaled(
    advance_widths: &[f32],
    space: f32,
    factor: f32,
    max_width: f32,
) -> Vec<LineBreak> {
    let space = sane(space) * factor;
    let max = sane(max_width);
    let mut lines: Vec<LineBreak> = Vec::new();
    let mut start = 0usize;
    let mut cur = 0.0f32;
    for (i, &raw) in advance_widths.iter().enumerate() {
        let w = sane(raw) * factor;
        if i == start {
            cur = w;
            continue;
        }
        let next = cur + space + w;
        if next <= max + EPS {
            cur = next;
        } else {
            lines.push(LineBreak {
                start: start as u32,
                end: i as u32,
                width: cur,
            });
            start = i;
            cur = w;
        }
    }
    if start < advance_widths.len() {
        lines.push(LineBreak {
            start: start as u32,
            end: advance_widths.len() as u32,
            width: cur,
        });
    }
    lines
}

/// Owned-`Vec` variant of [`wrap_words`].
pub fn wrap_words_vec(advance_widths: Vec<f32>, space: f32, max_width: f32) -> Vec<LineBreak> {
    wrap_words(&advance_widths, space, max_width)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn empty_input_no_lines() {
        assert!(wrap_words(&[], 5.0, 100.0).is_empty());
    }

    #[test]
    fn single_line_when_fits() {
        let l = wrap_words(&[30.0, 30.0, 30.0], 5.0, 100.0);
        assert_eq!(l.len(), 1);
        assert_eq!((l[0].start, l[0].end), (0, 3));
        assert!((l[0].width - 100.0).abs() < 1e-4);
    }

    #[test]
    fn exact_fit_does_not_break() {
        let l = wrap_words(&[45.0, 50.0], 5.0, 100.0);
        assert_eq!(l.len(), 1);
    }

    #[test]
    fn breaks_greedily_and_covers_all_words() {
        let widths = [40.0; 9];
        let l = wrap_words(&widths, 10.0, 100.0);
        // 40+10+40 = 90 fits, a third word (140) does not -> 2 words per line.
        assert_eq!(l.len(), 5);
        let mut next = 0;
        for line in &l {
            assert_eq!(line.start, next);
            assert!(line.end > line.start);
            assert!(line.width <= 100.0 + 1e-3);
            next = line.end;
        }
        assert_eq!(next, 9);
    }

    #[test]
    fn oversized_word_gets_own_line() {
        let l = wrap_words(&[20.0, 500.0, 20.0], 5.0, 100.0);
        assert_eq!(l.len(), 3);
        assert_eq!(l[1].width, 500.0);
    }

    #[test]
    fn degenerate_inputs_do_not_panic() {
        let l = wrap_words(&[f32::NAN, -3.0, f32::INFINITY], f32::NAN, f32::NAN);
        // All widths sanitise to 0, so they trivially fit one line.
        assert_eq!(l.len(), 1);
        assert_eq!((l[0].start, l[0].end), (0, 3));
        assert!(wrap_words(&[1.0], 1.0, -5.0).len() == 1);
    }

    #[test]
    fn scaled_matches_prescaled() {
        let base = [12.0, 33.0, 8.0, 41.0, 27.0, 19.0];
        let scaled: Vec<f32> = base.iter().map(|w| w * 2.5).collect();
        assert_eq!(
            wrap_scaled(&base, 4.0, 2.5, 120.0),
            wrap_words(&scaled, 10.0, 120.0)
        );
    }
}
