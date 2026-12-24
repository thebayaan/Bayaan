//! Deterministic Mushaf line-justification, page geometry, and O(log n) hit-testing.
//!
//! Computes resolution-independent normalized rects (`0.0..=1.0`) and exact pixel
//! rects for every line, word, and verse highlight span so Android Canvas and iOS
//! CoreText render identically with zero layout drift.

mod geometry;
mod hit_test;
mod layout;
#[cfg(test)]
mod tests;

pub use geometry::{
    LineAlignment, LineGeometry, PageGeometry, PageMetrics, Rect, VerseGeometry,
    VerseHighlightRect, WordBox, WordHit,
};
pub use hit_test::{hit_test, hit_test_nearest};
pub use layout::{estimate_word_width, layout_page_geometry, layout_page_geometry_with_widths};
