//! Print-grade Quran typography, Mushaf page layout engine, OpenType shaping,
//! Tajweed analysis, decoration descriptors, and bounded LRU cache for Bayaan 4.0.
//!
//! Structurally eliminates RN #482 (unbounded page-turn memory growth) by serving
//! immutable [`PageLayout`] and [`PageGeometry`] snapshots from a strictly bounded
//! Rust `lru::LruCache` with device RAM tiers (`6` / `12` / `24` live pages).
//!
//! Modules:
//! - [`reader`]: Read-only SQLite/JSON loader for Madani 1405/1421/1441, IndoPak 604p, QCF,
//!   all 8 Digital Khatt Rewayat, and `dk_readings.db`.
//! - [`justify`]: Deterministic RTL line justification, normalized/pixel word boxes,
//!   per-line verse highlight geometry, and O(log n) tap hit-testing.
//! - [`shaper`]: Pure-Rust OpenType shaping (`rustybuzz` + `ttf-parser`, zero C++) for
//!   Digital Khatt (`DigitalKhatt*.otf`) & IndoPak fonts with 19-stage kashida justification
//!   and graceful unshaped text fallback.
//! - [`tajweed`]: Exact Quranic Tajweed rule analyzer, QPC markup parser & Digital Khatt
//!   aligner, production Bayaan light/dark palette, and Allah/Rabb name highlighting.
//! - [`decorations`]: Structured page-chrome descriptors (Surah ornamental header banners,
//!   Basmala markers, localized Ayah-end medallions, Juz/Hizb/Rub' markers, 15 Sajdah verses,
//!   book page-edge chrome) and Dual-Page tablet spread pairing (`get_spread_for_page`).
//! - [`reading`]: Verse-by-Verse reading mode data projection (page & full surah), word-level
//!   audio karaoke highlight mapping, and weighted auto-scroll line cadence helper.
//! - [`cache`]: Strictly bounded LRU page cache, 3-page prefetch window, and memory-pressure trim.
//! - [`metadata`]: Canonical 30-Juz, 60-Hizb, and 114-Surah page header labels.

#![deny(clippy::unwrap_used)]

pub mod cache;
pub mod decorations;
mod engine;
pub mod justify;
pub mod metadata;
pub mod qcf;
pub mod reader;
pub mod reading;
pub mod rewayah_overlays;
pub mod shaper;
pub mod tajweed;

#[cfg(doc)]
use bayaan_models::PageLayout;

pub use cache::{
    BoundedGeometryCache, BoundedMushafCache, BoundedShapedPageCache, CacheStats, GeometryCacheKey,
    GeometryCacheStats, MemoryTier, PageCacheKey, ShapedPageCacheKey, estimate_page_geometry_bytes,
    estimate_page_layout_bytes, estimate_shaped_page_bytes, prefetch_pages,
};
pub use decorations::{
    ARABIC_END_OF_AYAH_CHAR, AyahMedallionToken, BasmalaMarker, DEFAULT_FACING_GAP, DivisionMarker,
    DivisionMarkerKind, PageDecorations, PageEdgeChrome, PageSpread, QCF_SURAH_CODEPOINTS,
    RUB_EL_HIZB_CHAR, RubQuarter, SAJDAH_SYMBOL_CHAR, SAJDAH_VERSES, SURAH_DIVIDER_CHAR,
    SURAH_ICON_LIGATURE, SajdahInfo, SajdahMarker, SajdahObligation, SurahBannerDescriptor,
    all_spreads_for_script, extract_page_decorations, extract_page_decorations_with_basmala,
    format_localized_number, get_spread_by_index, get_spread_for_page, has_ayah_marker,
    is_sajdah_verse, qcf_surah_name_char, sajdah_for_verse, sajdahs_on_madani_page,
    spread_index_for_page, surah_banner_for_surah, total_spreads_for_script,
    v4_surah_name_ligature,
};
pub use engine::{MushafEngine, MushafEvictionReport, rewayah_words_db, validate_mushaf_page};
pub use justify::{
    LineAlignment, LineGeometry, PageGeometry, PageMetrics, Rect, VerseGeometry,
    VerseHighlightRect, WordBox, WordHit, estimate_word_width, hit_test, hit_test_nearest,
    layout_page_geometry, layout_page_geometry_with_widths,
};
pub use metadata::{
    HIZB_STARTS, JUZ_STARTS, PageHeaderLabels, SURAH_NAMES, hizb_for_page, hizb_for_verse,
    juz_for_page, juz_for_verse, page_header_labels, rub_for_page, surah_for_page, surah_name_ar,
    surah_name_en, surah_names, to_arabic_indic_digits,
};
pub use qcf::{
    BoundedQcfLayoutCache, CachedQcfPageLayout, QCF_DEFAULT_LINE_EM, QCF_INK_ABOVE_EM,
    QCF_INK_BELOW_EM, QCF_LAYOUT_CACHE_CAPACITY, QCF_LINE_WIDTH_RATIO, QCF_MAX_LINE_EM,
    QCF_MAX_SQUEEZE, QCF_MIN_LINE_EM, QCF_REFERENCE_TOLERANCE, QcfFontVariant, QcfLayoutCacheKey,
    QcfLine, QcfLineType, QcfPageModel, QcfPagesIndex, QcfPlacedLineMetrics, QcfWord, QcfWordHit,
    estimate_qcf_page_advances_fallback, hit_test_qcf_placed_lines, layout_qcf_page_em,
    layout_qcf_page_from_ttf_bytes, layout_qcf_page_from_ttf_file,
    measure_qcf_page_advances_from_ttf, patch_qcf_font_bytes, qcf_baseline,
};
pub use reader::{
    MemberReadingOverride, MushafLayoutInfo, MushafReader, ReadingGroup, ReadingGroupKind,
    ReadingsDbInfo, WordReadingSlot,
};
pub use reading::{
    ActiveAudioHighlight, AudioWordCue, AutoScrollConfig, AutoScrollLineCue, AutoScrollPlan,
    AutoScrollPreset, AutoScrollSample, ReadingEntry, ReadingPageProjection,
    ReadingSurahProjection, ReadingVerse, ReadingWord, UNNUMBERED_BASMALA_ROW_KEY, WordAudioTiming,
    project_page_verses, project_page_verses_with_basmala, project_page_verses_with_units,
    project_surah_verses, project_surah_verses_with_basmala, project_surah_verses_with_units,
};
pub use rewayah_overlays::{
    MushafTapHit, PageRewayahDiffs, REWAYAH_TAXONOMY, RendererResolution, RewayahBasmalaOverlay,
    RewayahDiffOverlay, RewayahSilahSpan, RewayahTaxonomyEntry, RewayahWordDiffSpan,
    VerseUnitSelection, all_rewayah_taxonomy, hit_test_detailed, is_unnumbered_fatiha_basmala,
    is_valid_basmala_text, resolve_renderer_for_rewayah, resolve_rewayah_taxonomy,
    select_verse_units_in_range,
};
pub use shaper::{
    AnalyzedLine, AnalyzedWord, BASMALLAH_TEXT, CharFeatureAssignment, DK_FONTSIZE, DK_INTERLINE,
    DK_MARGIN, DK_PAGE_WIDTH, DK_SPACEWIDTH, DK_TOP, FontMetrics, FontRegistry,
    KashidaStretchMetrics, MushafFont, MushafFontRole, OpenTypeFeatureSpan, PositionedGlyph,
    ShapedLine, ShapedPage, ShapedWordRun, SpaceKind, SubWordInfo, analyze_quran_line,
    digital_khatt_metrics, is_arabic_base_letter, is_dual_join_letter, is_right_no_join_letter,
    madina_line_width_ratio, shape_mushaf_line, shape_mushaf_line_with_basmala, shape_page,
    shape_page_with_role_and_basmala,
};
pub use tajweed::{
    ALLAH_NAME_HIGHLIGHT_OPTIONS, AllahNameColor, AllahNameHighlightOption, AllahNameSpan,
    QpcTajweedSegment, QpcTajweedWord, REWAYAH_DIFF_BACKGROUND_ARGB, REWAYAH_DIFF_BACKGROUND_CSS,
    TajweedCategory, TajweedConfig, TajweedEngine, TajweedPalette, TajweedRule, TajweedSpan,
    align_word_tajweed, allah_name_color_hex, analyze_text_tajweed, find_allah_name_spans,
    parse_qpc_tajweed_markup, word_contains_allah_name,
};
