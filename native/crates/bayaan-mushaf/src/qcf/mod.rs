//! Pure-Rust QCF 1440 (King Fahd Complex v4) engine:
//! - Parses `qcf-pages.json` (604 pages, lines, glyphs, word metadata)
//! - In-memory OpenType sfnt binary font patcher (`COLR`/`CPAL` for `v4-mono` & `v4-dark`)
//!   with exact OpenType table checksum + `head.checkSumAdjustment` recomputation
//! - Deterministic `em`-based line layout (`QCFPageLayout.ts` 1:1 parity)
//!
//! Shared across iOS (CoreGraphics) and Android (Canvas/Skia) via UniFFI.

mod cache;
mod font_patch;
mod hit_test;
mod layout;
mod model;
mod pages;
#[cfg(test)]
mod tests;

pub use cache::{BoundedQcfLayoutCache, QcfLayoutCacheKey};
pub use font_patch::patch_qcf_font_bytes;
#[cfg(test)]
use font_patch::{read_u16_be, sfnt_checksum, write_u16_be};
pub use hit_test::hit_test_qcf_placed_lines;
pub use layout::{
    estimate_qcf_page_advances_fallback, layout_qcf_page_em, layout_qcf_page_from_ttf_bytes,
    layout_qcf_page_from_ttf_file, measure_qcf_page_advances_from_ttf, qcf_baseline,
};
pub use model::{
    CachedQcfPageLayout, QcfFontVariant, QcfLine, QcfLineType, QcfPageModel, QcfPlacedLineMetrics,
    QcfWord, QcfWordHit,
};
pub use pages::QcfPagesIndex;

/// Line width as a share of content width (matching DigitalKhatt's 400/17000 margins, `QCFPageLayout.ts:32`).
pub const QCF_LINE_WIDTH_RATIO: f32 = 1.0 - (2.0 * 400.0) / 17_000.0;

/// Median natural width of a full 1441H QCF line, in em (`QCFPageLayout.ts:35`).
pub const QCF_DEFAULT_LINE_EM: f32 = 16.09;

/// Lower bound for a page's own reference line width in em (`QCFPageLayout.ts:39`).
pub const QCF_MIN_LINE_EM: f32 = 15.5;

/// Upper bound for a page's own reference line width in em (`QCFPageLayout.ts:40`).
pub const QCF_MAX_LINE_EM: f32 = 16.8;

/// Full lines wider than `median * (1 + QCF_REFERENCE_TOLERANCE)` are excluded from the page reference (`QCFPageLayout.ts:47`).
pub const QCF_REFERENCE_TOLERANCE: f32 = 0.015;

/// Most a full QCF line is squeezed through its word gaps, as a share of line width (`QCFPageLayout.ts:50`).
pub const QCF_MAX_SQUEEZE: f32 = 0.02;

/// Typical QCF line ink above baseline in em (`QCFPageLayout.ts:53`).
pub const QCF_INK_ABOVE_EM: f32 = 1.19;

/// Typical QCF line ink below baseline in em (`QCFPageLayout.ts:54`).
pub const QCF_INK_BELOW_EM: f32 = 0.45;

/// Default bounded LRU capacity for cached QCF page layouts (matches the 24-typeface QCF LRU).
pub const QCF_LAYOUT_CACHE_CAPACITY: usize = 24;
