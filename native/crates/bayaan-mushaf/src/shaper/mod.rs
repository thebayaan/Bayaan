//! Pure-Rust OpenType shaping (`rustybuzz` + `ttf-parser`) and Digital Khatt
//! kashida justification engine.
//!
//! Zero C++ build dependencies (100% NDK-safe for Android `arm64-v8a`/`x86_64`
//! and iOS/macOS). Shapes Arabic Mushaf lines for Digital Khatt
//! (`DigitalKhatt*.otf`) and IndoPak (`DigitalKhattIndoPak.otf`) fonts into
//! positioned glyph runs with exact kashida/alternate justification metrics,
//! while gracefully falling back to unshaped text runs when a font file has not
//! been loaded yet.

mod analyze;
mod ayah_line;
mod fallback;
mod font;
mod justification;
mod line;
mod output;
mod page;
mod registry;
mod session;
#[cfg(test)]
mod tests;
mod unshaped;

pub use analyze::{
    AnalyzedLine, AnalyzedWord, SpaceKind, SubWordInfo, analyze_quran_line, is_arabic_base_letter,
    is_dual_join_letter, is_right_no_join_letter, madina_line_width_ratio,
};
use ayah_line::shape_ayah_line_with_font;
use fallback::{
    FATHA, HAMZA, HIGH_VOWELS, MARK_MODELS, MeasuredModel, PlacedGlyph, split_fallback_glyphs,
};
pub use font::{FontMetrics, MushafFont, MushafFontRole};
use justification::{JustContext, WordJustState};
#[cfg(test)]
use justification::{StretchType, match_subwords_for_kashida};
use line::shape_mushaf_line_with_session;
pub use line::{shape_mushaf_line, shape_mushaf_line_with_basmala};
pub use output::{
    CharFeatureAssignment, KashidaStretchMetrics, OpenTypeFeatureSpan, PositionedGlyph, ShapedLine,
    ShapedPage, ShapedWordRun,
};
pub use page::{digital_khatt_metrics, shape_page, shape_page_with_role_and_basmala};
pub use registry::FontRegistry;
use session::MushafShaperSession;
use unshaped::{
    build_unshaped_fallback_line, join_word_texts_with_spans, neutral_stretch_metrics,
    owner_word_index,
};

/// Canonical Digital Khatt reference coordinate constants (matching Bayaan's `QuranTextService.ts`).
pub const DK_PAGE_WIDTH: f32 = 17_000.0;
pub const DK_INTERLINE: f32 = 1_800.0;
pub const DK_TOP: f32 = 200.0;
pub const DK_MARGIN: f32 = 400.0;
pub const DK_FONTSIZE: f32 = 1_000.0;
pub const DK_SPACEWIDTH: f32 = 100.0;

/// Canonical Basmala text rendered on `MushafLineType::Basmallah` lines (matching `DigitalKhattDataService.ts`).
pub const BASMALLAH_TEXT: &str = "بِسْمِ ٱللَّهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ";

const DUAL_JOIN_LETTERS: &str = "بتثجحخسشصضطظعغفقكلمنهيئى";
const RIGHT_NO_JOIN_LETTERS: &str = "ادذرزوؤأٱإءة";
const FINAL_ASCENDANT_LETTERS: &str = "آادذٱأإكلهة";
const KASHIDA_RIGHT_LETTERS: &str = "بتثنيئجحخسشصضطظعغفقمه";
const KASHIDA_LEFT_WITHOUT_RZ: &str = "ئبتثنيجحخطظعغفقةلم";
const BEH_LEFT_PAIR_FIRST: &str = "بتثنيسشصض";
const BEH_LEFT_PAIR_SECOND: &str = "بتثنيم";
