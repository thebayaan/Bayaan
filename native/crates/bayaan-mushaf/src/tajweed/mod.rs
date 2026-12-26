//! Exact Quranic Tajweed rule analyzer, QPC markup aligner, Bayaan color palette,
//! and Allah/Rabb name highlighting.
//!
//! Mirrors production Bayaan's `constants/tajweedColors.ts`,
//! `services/mushaf/TajweedAlignmentService.ts`, `utils/tajweedLoader.ts`, and
//! `services/mushaf/AllahNameHighlightService.ts`, while also providing a
//! zero-asset, pure-Rust algorithmic Tajweed analyzer so Tajweed coloring works
//! offline even when `QPC Hafs Tajweed 2.json` is not bundled.

mod allah_name;
mod analyze;
mod chars;
mod engine;
mod palette;
mod qpc;
mod rules;
#[cfg(test)]
mod tests;

pub use allah_name::{
    ALLAH_NAME_HIGHLIGHT_OPTIONS, AllahNameColor, AllahNameHighlightOption, AllahNameSpan,
    allah_name_color_hex, find_allah_name_spans, word_contains_allah_name,
};
pub use analyze::analyze_text_tajweed;
use analyze::{apply_tafkhim, build_spans_from_char_rules, strip_waqf_and_markers};
use chars::{
    is_dk_qpc_equiv, is_idgham_ghunnah_letter, is_ikhfa_letter, is_non_letter_marker,
    is_open_tanween_mark, is_qalqalah_letter, is_standalone_non_word_marker, is_sun_letter,
    is_tafkhim_letter, is_tashkeel, is_waqf_mark, split_whitespace_with_offsets,
};
pub use engine::TajweedEngine;
pub use palette::{TajweedConfig, TajweedPalette};
use qpc::RawQpcTajweedWord;
pub use qpc::{QpcTajweedSegment, QpcTajweedWord, align_word_tajweed, parse_qpc_tajweed_markup};
pub use rules::{TajweedCategory, TajweedRule, TajweedSpan};

/// Background tint applied to whole-word cross-rewayah diffs (`rgba(255, 107, 53, 0.3)`).
pub const REWAYAH_DIFF_BACKGROUND_CSS: &str = "rgba(255, 107, 53, 0.3)";

/// Packed `0xAARRGGBB` equivalent of [`REWAYAH_DIFF_BACKGROUND_CSS`].
pub const REWAYAH_DIFF_BACKGROUND_ARGB: u32 = 0x4DFF_6B35;
