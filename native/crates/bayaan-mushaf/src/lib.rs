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
pub mod justify;
pub mod metadata;
pub mod qcf;
pub mod reader;
pub mod reading;
pub mod rewayah_overlays;
pub mod shaper;
pub mod tajweed;

use std::path::Path;
use std::sync::{Arc, Mutex};

use bayaan_models::{
    BayaanError, BayaanResult, MushafRenderer, MushafScript, NumberingSystem, PageLayout,
    RewayahId, VerseKey,
};
use bayaan_quran::is_tajweed_allowed_for_rewayah;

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

/// Canonical normalized viewport width used by [`MushafEngine::hit_test_normalized`].
const NORMALIZED_VIEWPORT_WIDTH: f32 = 1000.0;
/// Canonical normalized viewport height used by [`MushafEngine::hit_test_normalized`].
const NORMALIZED_VIEWPORT_HEIGHT: f32 = 1500.0;

/// Summary of resources released by [`MushafEngine::on_memory_pressure_detailed`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct MushafEvictionReport {
    pub evicted_pages: usize,
    pub evicted_geometries: usize,
    pub evicted_idle_connections: usize,
    pub freed_bytes_estimate: usize,
}

/// High-level Mushaf facade uniting pooled [`MushafReader`], non-blocking
/// `Mutex<BoundedMushafCache>`, bounded `Mutex<BoundedGeometryCache>` (O(1) hit-testing),
/// pure-Rust [`FontRegistry`] OpenType shaping, and [`TajweedEngine`].
///
/// All read, layout, hit-test, shaping, decoration, Tajweed, prefetch, and memory-pressure
/// operations take `&self` so callers (such as `bayaan-ffi`) can hold `RwLock::read` across
/// concurrent Mushaf renders and taps. Cache mutexes are acquired strictly for O(1) memory
/// lookups/inserts and are ALWAYS dropped before any SQLite I/O or layout computation.
pub struct MushafEngine {
    reader: MushafReader,
    cache: Mutex<BoundedMushafCache>,
    geometry_cache: Mutex<BoundedGeometryCache>,
    shaped_cache: Mutex<BoundedShapedPageCache>,
    fonts: FontRegistry,
    tajweed: TajweedEngine,
}

impl MushafEngine {
    /// Opens a Mushaf engine from an assets directory (e.g. `assets-linked/mushaf`)
    /// with bounded page and geometry LRU caches sized to `tier`.
    ///
    /// Fonts remain unloaded until [`Self::load_fonts_from_assets_dir`] or
    /// [`Self::open_assets_dir_with_fonts`] is called; shaping gracefully falls
    /// back to unshaped text runs until font files are loaded.
    pub fn open_assets_dir(mushaf_dir: impl AsRef<Path>, tier: MemoryTier) -> BayaanResult<Self> {
        Self::open_assets_dir_with_qcf_pages(mushaf_dir, None, tier)
    }

    /// Opens a Mushaf engine from `mushaf_dir` with an optional explicit path to `qcf-pages.json`
    /// (for staged `bayaan_data/data/qcf-pages.json` layouts).
    pub fn open_assets_dir_with_qcf_pages(
        mushaf_dir: impl AsRef<Path>,
        qcf_pages_path: Option<&Path>,
        tier: MemoryTier,
    ) -> BayaanResult<Self> {
        let reader = MushafReader::open_assets_dir_with_qcf_pages(mushaf_dir, qcf_pages_path)?;
        Ok(Self {
            reader,
            cache: Mutex::new(BoundedMushafCache::new(tier)),
            geometry_cache: Mutex::new(BoundedGeometryCache::new(tier)),
            shaped_cache: Mutex::new(BoundedShapedPageCache::new(tier)),
            fonts: FontRegistry::new(),
            tajweed: TajweedEngine::new_algorithmic(),
        })
    }

    /// Opens a Mushaf engine from `mushaf_dir` and eagerly loads all available
    /// Digital Khatt / IndoPak / Surah header fonts found in that directory.
    pub fn open_assets_dir_with_fonts(
        mushaf_dir: impl AsRef<Path>,
        tier: MemoryTier,
    ) -> BayaanResult<Self> {
        let dir = mushaf_dir.as_ref();
        let mut engine = Self::open_assets_dir(dir, tier)?;
        let _ = engine.fonts.load_from_assets_dir(dir);
        if let Some(grandparent) = dir.parent().and_then(Path::parent) {
            let sibling_fonts = grandparent.join("fonts");
            if sibling_fonts.is_dir() {
                let _ = engine.fonts.load_from_assets_dir(&sibling_fonts);
            }
        }
        Ok(engine)
    }

    /// Creates an engine from an already-constructed reader and RAM tier.
    pub fn new(reader: MushafReader, tier: MemoryTier) -> Self {
        Self {
            reader,
            cache: Mutex::new(BoundedMushafCache::new(tier)),
            geometry_cache: Mutex::new(BoundedGeometryCache::new(tier)),
            shaped_cache: Mutex::new(BoundedShapedPageCache::new(tier)),
            fonts: FontRegistry::new(),
            tajweed: TajweedEngine::new_algorithmic(),
        }
    }

    /// Loads all recognized Mushaf fonts found under `mushaf_dir`, returning the count loaded.
    pub fn load_fonts_from_assets_dir(&mut self, mushaf_dir: impl AsRef<Path>) -> usize {
        let loaded = self.fonts.load_from_assets_dir(mushaf_dir);
        if loaded > 0
            && let Ok(mut scache) = self.shaped_cache.lock()
        {
            scache.clear();
        }
        loaded
    }

    /// Loads a specific font file from disk into `role`.
    pub fn load_font_file(
        &mut self,
        role: MushafFontRole,
        path: impl AsRef<Path>,
    ) -> BayaanResult<Arc<MushafFont>> {
        let font = self.fonts.load_role_from_file(role, path)?;
        if let Ok(mut scache) = self.shaped_cache.lock() {
            scache.clear();
        }
        Ok(font)
    }

    /// Loads Bayaan's `QPC Hafs Tajweed 2.json` for exact QPC-aligned Tajweed spans.
    pub fn load_qpc_tajweed_file(&mut self, path: impl AsRef<Path>) -> BayaanResult<()> {
        self.tajweed = TajweedEngine::from_qpc_json_file(path)?;
        Ok(())
    }

    /// Returns a page from the bounded LRU cache, loading ONLY `page_number` from SQLite/JSON
    /// on a cache miss (ZERO neighbor prefetching).
    ///
    /// The internal cache mutex is held strictly for the O(1) lookup and is **dropped before
    /// any SQLite I/O executes**, then briefly re-acquired to insert on a miss.
    pub fn get_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<Arc<PageLayout>> {
        script.validate_page(page_number)?;
        let key = PageCacheKey::new(script, rewayah, page_number);

        // Phase 1: O(1) memory lookup under short-held mutex.
        {
            let mut cache = self.lock_cache()?;
            if let Some(hit) = cache.lookup_active(key) {
                return Ok(hit);
            }
        } // <--- Cache mutex dropped BEFORE SQLite I/O.

        // Phase 2: Read from pooled read-only SQLite/JSON outside the cache lock.
        let loaded = self.reader.load_page(script, rewayah, page_number)?;

        // Phase 3: Briefly re-lock to insert (or deduplicate if another thread raced us).
        let mut cache = self.lock_cache()?;
        Ok(cache.insert_after_miss(key, loaded, true))
    }

    /// Explicitly pre-warms the bounded `[current_page-1, current_page, current_page+1]`
    /// neighbor window without holding the cache mutex across SQLite I/O.
    ///
    /// Intended for background/async prefetch tasks so render and hit-test threads never
    /// stall on neighbor I/O. Returns the number of pages newly loaded from storage.
    pub fn prefetch_neighbors(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        current_page: u16,
    ) -> BayaanResult<usize> {
        script.validate_page(current_page)?;
        let current = PageCacheKey::new(script, rewayah, current_page);

        let missing = {
            let mut cache = self.lock_cache()?;
            cache.missing_in_window(current)?
        }; // <--- Cache mutex dropped BEFORE SQLite I/O.

        let mut loaded_count = 0usize;
        for key in missing {
            let layout = self
                .reader
                .load_page(key.script, key.rewayah, key.page_number)?;
            let mut cache = self.lock_cache()?;
            if !cache.contains(&key) {
                let set_current = key == current;
                let _ = cache.insert_after_miss(key, layout, set_current);
                loaded_count += 1;
            }
        }

        // Ensure `current` stays strictly MRU after neighbor inserts.
        let mut cache = self.lock_cache()?;
        cache.set_current_page(current);
        Ok(loaded_count)
    }

    /// Returns a page from cache and pre-warms its `[page-1, page, page+1]` neighbor window
    /// without holding the cache mutex across SQLite I/O.
    ///
    /// Prefer [`Self::get_page`] on synchronous render/hit-test paths and invoke
    /// [`Self::prefetch_neighbors`] asynchronously off-thread.
    pub fn get_page_with_prefetch(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<Arc<PageLayout>> {
        let layout = self.get_page(script, rewayah, page_number)?;
        let _ = self.prefetch_neighbors(script, rewayah, page_number)?;
        Ok(layout)
    }

    /// Returns the deterministic RTL [`PageGeometry`] for `(script, rewayah, page_number)`
    /// via the bounded `PageGeometry` LRU cache (O(1) on cache hit; ZERO neighbor prefetch).
    pub fn layout_page_arc(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> BayaanResult<Arc<PageGeometry>> {
        script.validate_page(page_number)?;
        let geom_key = GeometryCacheKey::new(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        );

        // Phase 1: O(1) geometry cache lookup.
        {
            let mut geom_cache = self.lock_geometry_cache()?;
            if let Some(hit) = geom_cache.get(&geom_key) {
                return Ok(hit);
            }
        } // <--- Geometry mutex dropped BEFORE page read / layout math.

        // Phase 2: Load page (cache hit or non-blocking SQLite read) & compute geometry outside locks.
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = Arc::new(layout_page_geometry(
            &page,
            viewport_width,
            viewport_height,
            metrics,
        )?);

        // Phase 3: Briefly re-lock geometry cache to insert.
        let mut geom_cache = self.lock_geometry_cache()?;
        Ok(geom_cache.insert(geom_key, geom))
    }

    /// Loads a page and returns its deterministic RTL [`PageGeometry`] (cached via LRU;
    /// ZERO neighbor prefetch).
    pub fn layout_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> BayaanResult<PageGeometry> {
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        Ok((*geom).clone())
    }

    /// O(1)-cached tap hit-test against `(script, rewayah, page_number)` at viewport pixel `(x, y)`.
    ///
    /// Uses the bounded `PageGeometry` LRU cache so repeated taps/drags never recompute full page
    /// layout or trigger neighbor SQLite I/O.
    #[allow(clippy::too_many_arguments)]
    pub fn hit_test(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        x: f32,
        y: f32,
    ) -> BayaanResult<Option<WordHit>> {
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        Ok(hit_test(&geom, x, y))
    }

    /// O(1)-cached viewport-normalized tap hit-test (`normalized_x`, `normalized_y` in `0.0..=1.0`).
    pub fn hit_test_normalized(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        normalized_x: f32,
        normalized_y: f32,
    ) -> BayaanResult<Option<WordHit>> {
        if !(0.0..=1.0).contains(&normalized_x) || !(0.0..=1.0).contains(&normalized_y) {
            return Ok(None);
        }
        let metrics =
            PageMetrics::for_viewport(NORMALIZED_VIEWPORT_WIDTH, NORMALIZED_VIEWPORT_HEIGHT);
        self.hit_test(
            script,
            rewayah,
            page_number,
            NORMALIZED_VIEWPORT_WIDTH,
            NORMALIZED_VIEWPORT_HEIGHT,
            &metrics,
            normalized_x * NORMALIZED_VIEWPORT_WIDTH,
            normalized_y * NORMALIZED_VIEWPORT_HEIGHT,
        )
    }

    /// Loads a page (ZERO neighbor prefetch) and returns an `Arc`-shared shaped page via the
    /// bounded `ShapedPage` LRU cache (O(1) on cache hit; mutex dropped before OpenType shaping).
    #[allow(clippy::too_many_arguments)]
    fn shape_page_cached_arc(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        role: MushafFontRole,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> BayaanResult<Arc<ShapedPage>> {
        script.validate_page(page_number)?;
        let cache_key = ShapedPageCacheKey::new(
            script,
            rewayah,
            role,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        );

        // Phase 1: O(1) shaped-page cache lookup under short-held mutex.
        {
            let mut scache = self.lock_shaped_cache()?;
            if let Some(hit) = scache.get(&cache_key) {
                return Ok(hit);
            }
        } // <--- Mutex dropped BEFORE SQLite load & OpenType shaping.

        // Phase 2: Load page & run OpenType shaping outside cache locks.
        let page = self.get_page(script, rewayah, page_number)?;
        let basmala = self.reader.rewayah_basmala(rewayah);
        let shaped = Arc::new(shape_page_with_role_and_basmala(
            &page,
            &self.fonts,
            role,
            Some(&basmala),
            viewport_width,
            viewport_height,
            metrics,
        )?);

        // Phase 3: Briefly re-lock shaped cache to insert.
        let mut scache = self.lock_shaped_cache()?;
        Ok(scache.insert(cache_key, shaped))
    }

    /// Loads a page (ZERO neighbor prefetch) and shapes every line via `rustybuzz`, returning a
    /// shared `Arc<ShapedPage>` from the bounded shaped-page LRU cache.
    pub fn shape_page_arc(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> BayaanResult<Arc<ShapedPage>> {
        let role = MushafFontRole::for_script_and_rewayah(script, rewayah);
        self.shape_page_cached_arc(
            script,
            rewayah,
            role,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )
    }

    /// Loads a page (ZERO neighbor prefetch) and shapes every line via `rustybuzz`
    /// (with Digital Khatt kashida justification when a font is loaded, authentic rewayah
    /// Basmala spellings, or graceful unshaped fallback otherwise).
    pub fn shape_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> BayaanResult<ShapedPage> {
        let shaped = self.shape_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        Ok((*shaped).clone())
    }

    /// Returns a page using one of the 4 canonical `origin/develop` renderers (`dk_v1`, `dk_v2`,
    /// `dk_indopak`, `qcf_v2` — strictly 604 pages) together with its Hafs-gating / DK-fallback
    /// [`RendererResolution`].
    pub fn get_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<(Arc<PageLayout>, RendererResolution)> {
        renderer.validate_page(page_number)?;
        let resolution = resolve_renderer_for_rewayah(renderer, rewayah);
        let page = self.get_page(resolution.layout_script, rewayah, page_number)?;
        Ok((page, resolution))
    }

    /// Loads and shapes a page for one of the 4 canonical `origin/develop` renderers (`dk_v1`,
    /// `dk_v2`, `dk_indopak`, `qcf_v2`), returning an `Arc`-shared shaped page from the bounded LRU cache.
    #[allow(clippy::too_many_arguments)]
    pub fn shape_page_for_renderer_arc(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> BayaanResult<(Arc<ShapedPage>, RendererResolution)> {
        renderer.validate_page(page_number)?;
        let resolution = resolve_renderer_for_rewayah(renderer, rewayah);
        let role = MushafFontRole::for_renderer_and_rewayah(renderer, rewayah);
        let shaped = self.shape_page_cached_arc(
            resolution.layout_script,
            rewayah,
            role,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        Ok((shaped, resolution))
    }

    /// Loads and shapes a page for one of the 4 canonical `origin/develop` renderers (`dk_v1`,
    /// `dk_v2`, `dk_indopak`, `qcf_v2`), automatically binding `DigitalKhattIndoPak` for Hafs
    /// `dk_indopak`, auto-gating non-Hafs `dk_indopak` -> `dk_v2`, and substituting authentic
    /// rewayah Basmala text.
    #[allow(clippy::too_many_arguments)]
    pub fn shape_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> BayaanResult<(ShapedPage, RendererResolution)> {
        let (shaped, resolution) = self.shape_page_for_renderer_arc(
            renderer,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        Ok(((*shaped).clone(), resolution))
    }

    /// Computes structured page-chrome & decoration descriptors (Surah banners, authentic
    /// rewayah Basmala, localized Ayah medallions, Juz/Hizb/Rub', Sajdah markers, book edge chrome).
    ///
    /// Uses non-blocking [`Self::get_page`] and cached [`Self::layout_page_arc`] with ZERO
    /// neighbor prefetching.
    #[allow(clippy::too_many_arguments)]
    pub fn page_decorations(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        numbering: NumberingSystem,
    ) -> BayaanResult<PageDecorations> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        let basmala = self.reader.rewayah_basmala(rewayah);
        Ok(extract_page_decorations_with_basmala(
            &page,
            Some(&geom),
            numbering,
            Some(&basmala),
        ))
    }

    /// Computes Tajweed color spans per Mushaf line (`(line_number, Vec<TajweedSpan>)`)
    /// strictly enforcing `origin/develop`'s **Hafs-only Tajweed gating** (`RewayahId::Hafs`).
    pub fn page_tajweed_spans(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        config: &TajweedConfig,
    ) -> BayaanResult<Vec<(u8, Vec<TajweedSpan>)>> {
        let page = self.get_page(script, rewayah, page_number)?;
        if !config.enabled || !is_tajweed_allowed_for_rewayah(rewayah) {
            return Ok(page
                .lines
                .iter()
                .map(|l| (l.line_number, Vec::new()))
                .collect());
        }
        Ok(page
            .lines
            .iter()
            .map(|l| {
                (
                    l.line_number,
                    self.tajweed.analyze_line_for_rewayah(l, rewayah, config),
                )
            })
            .collect())
    }

    /// Computes page-level whole-word cross-rewayah diff background spans (`#FF6B35` @ 30%)
    /// and foreground Silah (`#8A4FFF`) spans from `<prefix>-diff.json` (always empty for Hafs).
    pub fn page_rewayah_diffs(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<PageRewayahDiffs> {
        let page = self.get_page(script, rewayah, page_number)?;
        let overlay = self.reader.rewayah_diff(rewayah);
        Ok(overlay.compute_page_diffs(&page))
    }

    /// Returns the authentic Digital Khatt Basmala spelling for `(rewayah, surah)` from
    /// `<prefix>-basmala.json` (or Hafs canonical Basmala when `rewayah == Hafs`).
    pub fn rewayah_basmala_text(&self, rewayah: RewayahId, surah: Option<u16>) -> String {
        let overlay = self.reader.rewayah_basmala(rewayah);
        overlay.text_for_surah(surah).to_owned()
    }

    /// O(1)-cached detailed tap hit-test returning BOTH exact word + line character index
    /// AND rewayah verse-unit key (`None` with `is_unnumbered_fatiha_basmala = true` on `1:0`).
    #[allow(clippy::too_many_arguments)]
    pub fn hit_test_detailed(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        x: f32,
        y: f32,
    ) -> BayaanResult<Option<MushafTapHit>> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        Ok(hit_test_detailed(&page, &geom, units.as_deref(), x, y))
    }

    /// Computes forward-only rewayah verse-unit drag selection across `page_number` between
    /// `start_word_id` and `current_word_id` (`verseUnitDragSelect.ts` 1:1 parity).
    ///
    /// Explicitly returns an EMPTY selection with `is_unnumbered_fatiha_basmala = true` when
    /// `start_word_id` falls on unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi).
    pub fn select_verse_units_in_range(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        start_word_id: u32,
        current_word_id: Option<u32>,
    ) -> BayaanResult<VerseUnitSelection> {
        let page = self.get_page(script, rewayah, page_number)?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        Ok(select_verse_units_in_range(
            &page,
            units.as_deref(),
            start_word_id,
            current_word_id,
        ))
    }

    /// Combines O(1)-cached tap hit-testing at `(start_x, start_y)` and `(current_x, current_y)`
    /// with forward-only rewayah verse-unit drag selection (`verseUnitDragSelect.ts` 1:1).
    #[allow(clippy::too_many_arguments)]
    pub fn select_verse_units_by_points(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        start_x: f32,
        start_y: f32,
        current_x: f32,
        current_y: f32,
    ) -> BayaanResult<VerseUnitSelection> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        let Some(start_hit) = crate::justify::hit_test(&geom, start_x, start_y) else {
            return Ok(VerseUnitSelection {
                rewayah,
                page_number,
                units: Vec::new(),
                hafs_keys: Vec::new(),
                range_label: String::new(),
                is_unnumbered_fatiha_basmala: false,
                ordered_page_unit_keys: Vec::new(),
            });
        };
        let current_word_id =
            crate::justify::hit_test(&geom, current_x, current_y).map(|h| h.word_id);
        Ok(select_verse_units_in_range(
            &page,
            units.as_deref(),
            start_hit.word_id,
            current_word_id,
        ))
    }

    /// Projects a single Mushaf page into Verse-by-Verse reading entries (a neighbour page is
    /// loaded only to complete a verse that crosses onto it), using authentic rewayah Basmala
    /// spellings, Rewayah [`bayaan_quran::RewayahVerseUnits`] grouping, and Hafs-only Tajweed gating.
    pub fn project_page_verses(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
    ) -> BayaanResult<ReadingPageProjection> {
        let basmala = self.reader.rewayah_basmala(rewayah);
        self.project_page_verses_with_basmala(
            script,
            rewayah,
            page_number,
            tajweed_config,
            numbering,
            audio_cues,
            &basmala,
        )
    }

    #[allow(clippy::too_many_arguments)]
    fn project_page_verses_with_basmala(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
        basmala: &RewayahBasmalaOverlay,
    ) -> BayaanResult<ReadingPageProjection> {
        let page = self.get_page(script, rewayah, page_number)?;
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            let surahs = page_surahs(&page);
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &surahs)
                .ok()
        };
        let mut neighbor_pages = Vec::new();
        if let Some(units) = units.as_deref() {
            let (continues_from_previous, continues_onto_next) = page_crossing_units(&page, units);
            if continues_from_previous && page_number > 1 {
                neighbor_pages.push(self.get_page(script, rewayah, page_number - 1)?);
            }
            if continues_onto_next && page_number < script.total_pages() {
                neighbor_pages.push(self.get_page(script, rewayah, page_number + 1)?);
            }
        }
        Ok(project_page_verses_with_units(
            &page,
            &self.tajweed,
            tajweed_config,
            numbering,
            audio_cues,
            Some(basmala),
            units.as_deref(),
            &neighbor_pages,
        ))
    }

    /// Projects an inclusive page range `[start_page..=end_page]` into Verse-by-Verse reading
    /// entries with cooperative cancellation checks between every page.
    #[allow(clippy::too_many_arguments)]
    pub fn project_page_range_verses(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        start_page: u16,
        end_page: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
        is_cancelled: impl Fn() -> bool,
    ) -> BayaanResult<Vec<ReadingPageProjection>> {
        script.validate_page(start_page)?;
        script.validate_page(end_page)?;
        if start_page > end_page {
            return Err(BayaanError::InvalidArgument {
                message: format!("start_page ({start_page}) > end_page ({end_page})"),
            });
        }
        let basmala = self.reader.rewayah_basmala(rewayah);
        let mut out = Vec::with_capacity(usize::from(end_page - start_page) + 1);
        for page_num in start_page..=end_page {
            if is_cancelled() {
                return Err(BayaanError::Cancelled);
            }
            out.push(self.project_page_verses_with_basmala(
                script,
                rewayah,
                page_num,
                tajweed_config,
                numbering,
                audio_cues,
                &basmala,
            )?);
        }
        Ok(out)
    }

    /// Projects an entire Surah (`1..=114`) into stitched Verse-by-Verse entries,
    /// loading only the pages spanned by the surah (ZERO neighbor prefetch).
    pub fn project_surah_verses(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        surah_number: u16,
        tajweed_config: &TajweedConfig,
        numbering: NumberingSystem,
        audio_cues: &[AudioWordCue],
    ) -> BayaanResult<ReadingSurahProjection> {
        let max_ayah = VerseKey::max_ayah_for_surah(surah_number)?;
        let start_page = self
            .reader
            .page_for_verse(script, VerseKey::new(surah_number, 1)?)?;
        let mut end_page = self
            .reader
            .page_for_verse(script, VerseKey::new(surah_number, max_ayah)?)?;

        let mut pages = Vec::new();
        for p in start_page..=end_page {
            pages.push((*self.get_page(script, rewayah, p)?).clone());
        }

        // If the final verse of the surah crosses onto the following page, include it too.
        let last_verse_key = VerseKey {
            surah: surah_number,
            ayah: max_ayah,
        };
        let has_final_medallion = pages.iter().any(|p| {
            p.lines.iter().any(|l| {
                l.words
                    .iter()
                    .any(|w| w.verse_key == last_verse_key && has_ayah_marker(w))
            })
        });
        if !has_final_medallion && end_page < script.total_pages() {
            end_page += 1;
            pages.push((*self.get_page(script, rewayah, end_page)?).clone());
        }

        let basmala = self.reader.rewayah_basmala(rewayah);
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            self.reader
                .rewayah_verse_units_for_surahs(rewayah, &[surah_number])
                .ok()
        };
        project_surah_verses_with_units(
            surah_number,
            &pages,
            &self.tajweed,
            tajweed_config,
            numbering,
            audio_cues,
            Some(&basmala),
            units.as_deref(),
        )
    }

    /// Builds a word-weighted [`AutoScrollPlan`] anchored to cached line geometry for `page_number`
    /// (ZERO neighbor prefetch).
    #[allow(clippy::too_many_arguments)]
    pub fn auto_scroll_plan_for_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
        config: &AutoScrollConfig,
    ) -> BayaanResult<AutoScrollPlan> {
        let page = self.get_page(script, rewayah, page_number)?;
        let geom = self.layout_page_arc(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            metrics,
        )?;
        Ok(AutoScrollPlan::build_for_page(&page, Some(&geom), config))
    }

    /// Resolves the Dual-Page tablet spread containing `page_number`.
    pub fn spread_for_page(script: MushafScript, page_number: u16) -> BayaanResult<PageSpread> {
        get_spread_for_page(script, page_number)
    }

    /// Resolves the page containing `verse_key` for `script`.
    pub fn page_for_verse(&self, script: MushafScript, verse_key: VerseKey) -> BayaanResult<u16> {
        self.reader.page_for_verse(script, verse_key)
    }

    /// Immediately trims all cached pages and geometries except the active foreground page,
    /// and releases idle pooled SQLite reader connections.
    ///
    /// Returns the number of evicted page layouts. See [`Self::on_memory_pressure_detailed`]
    /// for full eviction telemetry including freed byte estimates.
    pub fn on_memory_pressure(&self) -> usize {
        self.on_memory_pressure_detailed().evicted_pages
    }

    /// Immediately trims page & geometry caches (retaining only the active foreground page)
    /// and shrinks idle SQLite reader pools, returning detailed eviction telemetry.
    pub fn on_memory_pressure_detailed(&self) -> MushafEvictionReport {
        let (evicted_pages, freed_page_bytes, retained_key) = match self.cache.lock() {
            Ok(mut cache) => cache.on_memory_pressure_with_freed_bytes(),
            Err(_) => (0, 0, None),
        };
        let (evicted_geometries, freed_geom_bytes) = match self.geometry_cache.lock() {
            Ok(mut gcache) => gcache.on_memory_pressure(retained_key),
            Err(_) => (0, 0),
        };
        let (_, freed_shaped_bytes) = match self.shaped_cache.lock() {
            Ok(mut scache) => scache.on_memory_pressure(retained_key),
            Err(_) => (0, 0),
        };
        let evicted_idle_connections = self.reader.shrink_pools();
        MushafEvictionReport {
            evicted_pages,
            evicted_geometries,
            evicted_idle_connections,
            freed_bytes_estimate: freed_page_bytes
                .saturating_add(freed_geom_bytes)
                .saturating_add(freed_shaped_bytes),
        }
    }

    /// Dynamically updates the device [`MemoryTier`] ceiling on page, geometry, and shaped caches.
    pub fn set_memory_tier(&self, new_tier: MemoryTier) {
        if let Ok(mut cache) = self.cache.lock() {
            cache.set_tier(new_tier);
        }
        if let Ok(mut gcache) = self.geometry_cache.lock() {
            gcache.set_tier(new_tier);
        }
        if let Ok(mut scache) = self.shaped_cache.lock() {
            scache.set_tier(new_tier);
        }
    }

    /// Evicts all entries from page, geometry, and shaped caches cleanly.
    pub fn clear_caches(&self) {
        if let Ok(mut cache) = self.cache.lock() {
            cache.clear();
        }
        if let Ok(mut gcache) = self.geometry_cache.lock() {
            gcache.clear();
        }
        if let Ok(mut scache) = self.shaped_cache.lock() {
            scache.clear();
        }
    }

    /// Returns live page cache statistics.
    pub fn cache_stats(&self) -> CacheStats {
        match self.cache.lock() {
            Ok(cache) => cache.stats(),
            Err(_) => CacheStats {
                hits: 0,
                misses: 0,
                evictions: 0,
                live_pages: 0,
                capacity: 0,
                estimated_bytes: 0,
            },
        }
    }

    /// Returns live `PageGeometry` LRU cache statistics.
    pub fn geometry_cache_stats(&self) -> GeometryCacheStats {
        match self.geometry_cache.lock() {
            Ok(gcache) => gcache.stats(),
            Err(_) => GeometryCacheStats {
                hits: 0,
                misses: 0,
                evictions: 0,
                live_entries: 0,
                capacity: 0,
                estimated_bytes: 0,
            },
        }
    }

    /// Exposes the underlying [`MushafReader`].
    pub const fn reader(&self) -> &MushafReader {
        &self.reader
    }

    /// Exposes the loaded [`FontRegistry`].
    pub const fn fonts(&self) -> &FontRegistry {
        &self.fonts
    }

    /// Exposes the [`FontRegistry`] mutably (clearing cached shaped pages since font availability may change).
    pub fn fonts_mut(&mut self) -> &mut FontRegistry {
        if let Ok(mut scache) = self.shaped_cache.lock() {
            scache.clear();
        }
        &mut self.fonts
    }

    /// Exposes the configured [`TajweedEngine`].
    pub const fn tajweed(&self) -> &TajweedEngine {
        &self.tajweed
    }

    /// Exposes the [`TajweedEngine`] mutably.
    pub fn tajweed_mut(&mut self) -> &mut TajweedEngine {
        &mut self.tajweed
    }

    fn lock_cache(&self) -> BayaanResult<std::sync::MutexGuard<'_, BoundedMushafCache>> {
        self.cache.lock().map_err(|_| BayaanError::DatabaseError {
            message: "mushaf page cache mutex poisoned".to_owned(),
        })
    }

    fn lock_geometry_cache(&self) -> BayaanResult<std::sync::MutexGuard<'_, BoundedGeometryCache>> {
        self.geometry_cache
            .lock()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf geometry cache mutex poisoned".to_owned(),
            })
    }

    fn lock_shaped_cache(&self) -> BayaanResult<std::sync::MutexGuard<'_, BoundedShapedPageCache>> {
        self.shaped_cache
            .lock()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf shaped page cache mutex poisoned".to_owned(),
            })
    }

    /// Reads all Digital Khatt words belonging to `verse_key` for `(script, rewayah)`.
    pub fn verse_words(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        verse_key: VerseKey,
    ) -> BayaanResult<Vec<bayaan_models::MushafWord>> {
        self.reader.verse_words(script, rewayah, verse_key)
    }

    /// Returns the number of Mushaf lines on `page_number` for `script`.
    pub fn page_line_count(&self, script: MushafScript, page_number: u16) -> BayaanResult<u8> {
        self.reader.page_line_count(script, page_number)
    }

    /// Returns the first verse on `page_number` for `script`.
    pub fn first_verse_on_page(
        &self,
        script: MushafScript,
        page_number: u16,
    ) -> BayaanResult<Option<VerseKey>> {
        self.reader.first_verse_on_page(script, page_number)
    }

    /// Reads cross-rewayah reading differences for a single Hafs word slot.
    pub fn read_word_readings(
        &self,
        verse_key: VerseKey,
        position: u16,
    ) -> BayaanResult<Option<WordReadingSlot>> {
        self.reader.read_word_readings(verse_key, position)
    }

    /// Reads all cross-rewayah reading differences across `verse_key`.
    pub fn read_verse_readings(&self, verse_key: VerseKey) -> BayaanResult<Vec<WordReadingSlot>> {
        self.reader.read_verse_readings(verse_key)
    }
}

/// Validates that a page number is within bounds for the given Mushaf script.
pub fn validate_mushaf_page(script: MushafScript, page: u16) -> BayaanResult<()> {
    script.validate_page(page)
}

/// Returns the Digital Khatt SQLite words filename for a rewayah.
pub const fn rewayah_words_db(rewayah: RewayahId) -> &'static str {
    rewayah.words_db_filename()
}

fn page_surahs(page: &PageLayout) -> Vec<u16> {
    let mut surahs = Vec::new();
    for line in &page.lines {
        for word in &line.words {
            if !surahs.contains(&word.verse_key.surah) {
                surahs.push(word.verse_key.surah);
            }
        }
    }
    surahs
}

/// Whether the first verse unit of `page` starts on an earlier page, and whether its last one
/// continues onto a later page.
fn page_crossing_units(page: &PageLayout, units: &bayaan_quran::RewayahVerseUnits) -> (bool, bool) {
    // The line bounds include blank slots, which `words` leaves out.
    let first_id = page.lines.iter().filter_map(|l| l.first_word_id).min();
    let last_id = page.lines.iter().filter_map(|l| l.last_word_id).max();
    let starts_before = first_id.is_some_and(|id| {
        units
            .unit_for_word_id(id)
            .is_some_and(|u| u.first_word_id < id)
    });
    let ends_after = last_id.is_some_and(|id| {
        units
            .unit_for_word_id(id)
            .is_some_and(|u| u.last_word_id > id)
    });
    (starts_before, ends_after)
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;
    use std::sync::Arc;
    use std::thread;

    use rusqlite::Connection;

    use super::*;

    fn assert_send_sync<T: Send + Sync>() {}

    fn build_synthetic_multi_page_engine(tier: MemoryTier) -> MushafEngine {
        let layout_conn =
            Connection::open_in_memory().expect("in-memory layout sqlite should open");
        let words_conn = Connection::open_in_memory().expect("in-memory words sqlite should open");

        layout_conn
            .execute_batch(
                "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
                 INSERT INTO info VALUES ('Synthetic Madani', 604, 15, 'digitalkhatt');
                 CREATE TABLE pages (
                   page_number INTEGER,
                   line_number INTEGER,
                   line_type TEXT,
                   is_centered INTEGER,
                   first_word_id INTEGER,
                   last_word_id INTEGER,
                   surah_number INTEGER
                 );",
            )
            .expect("create layout schema");

        words_conn
            .execute_batch(
                "CREATE TABLE words (
                   id INTEGER PRIMARY KEY,
                   location TEXT,
                   surah INTEGER,
                   ayah INTEGER,
                   word INTEGER,
                   text TEXT
                 );",
            )
            .expect("create words schema");

        // Seed 10 synthetic pages (pages 1..=10) so neighbor prefetch, O(1) hit-test,
        // LRU eviction, and concurrent reads run hermetically without external files.
        let mut next_word_id = 1i64;
        for page in 1..=10i64 {
            let ayah = page;
            for line in 1..=3i64 {
                let first = next_word_id;
                for w in 1..=4i64 {
                    let text = if w == 4 { "۝١" } else { "بِسْمِ" };
                    let loc = format!("2:{ayah}:{}", (line - 1) * 4 + w);
                    words_conn
                        .execute(
                            "INSERT INTO words VALUES (?1, ?2, 2, ?3, ?4, ?5)",
                            rusqlite::params![next_word_id, loc, ayah, (line - 1) * 4 + w, text],
                        )
                        .expect("insert word");
                    next_word_id += 1;
                }
                let last = next_word_id - 1;
                layout_conn
                    .execute(
                        "INSERT INTO pages VALUES (?1, ?2, 'ayah', 0, ?3, ?4, '')",
                        rusqlite::params![page, line, first, last],
                    )
                    .expect("insert page line");
            }
        }

        let reader = MushafReader::from_connections(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            layout_conn,
            words_conn,
            None,
        );
        MushafEngine::new(reader, tier)
    }

    #[test]
    fn mushaf_engine_and_reader_are_send_sync() {
        assert_send_sync::<MushafReader>();
        assert_send_sync::<MushafEngine>();
    }

    #[test]
    fn mushaf_page_validation_smoke() {
        assert!(validate_mushaf_page(MushafScript::Madani1421, 1).is_ok());
        assert!(validate_mushaf_page(MushafScript::Madani1421, 605).is_err());
        assert!(validate_mushaf_page(MushafScript::IndoPak, 604).is_ok());
        assert!(validate_mushaf_page(MushafScript::IndoPak, 605).is_err());
        assert_eq!(rewayah_words_db(RewayahId::Warsh), "dk_words_warsh.db");
    }

    #[test]
    fn decoupled_prefetch_does_not_load_neighbors_on_sync_reads() {
        let engine = build_synthetic_multi_page_engine(MemoryTier::Standard4Gb);
        let metrics = PageMetrics::for_viewport(390.0, 844.0);

        // 1. Synchronous get_page loads ONLY page 5 (neighbors 4 & 6 must NOT be fetched).
        let p5 = engine
            .get_page(MushafScript::Madani1421, RewayahId::Hafs, 5)
            .expect("get page 5");
        assert_eq!(p5.page_number, 5);
        let stats = engine.cache_stats();
        assert_eq!(
            stats.live_pages, 1,
            "sync get_page must not prefetch neighbors"
        );
        assert_eq!(stats.misses, 1);

        // 2. layout_page, hit_test, page_decorations, and page_tajweed_spans must NOT prefetch.
        let geom = engine
            .layout_page(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                5,
                390.0,
                844.0,
                &metrics,
            )
            .expect("layout page 5");
        let w = &geom.lines[0].words[0];
        let hit = engine
            .hit_test(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                5,
                390.0,
                844.0,
                &metrics,
                w.rect.center_x(),
                w.rect.center_y(),
            )
            .expect("hit_test")
            .expect("hit word");
        assert_eq!(hit.verse_key, VerseKey { surah: 2, ayah: 5 });

        let _ = engine
            .page_decorations(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                5,
                390.0,
                844.0,
                &metrics,
                NumberingSystem::Arab,
            )
            .expect("decorations");
        let _ = engine
            .page_tajweed_spans(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                5,
                &TajweedConfig::for_theme(false),
            )
            .expect("tajweed");
        assert_eq!(
            engine.cache_stats().live_pages,
            1,
            "layout/hit_test/decorations/tajweed must never prefetch neighbor pages"
        );

        // 3. Explicit prefetch_neighbors pre-warms [4, 6] cleanly.
        let newly_loaded = engine
            .prefetch_neighbors(MushafScript::Madani1421, RewayahId::Hafs, 5)
            .expect("prefetch neighbors");
        assert_eq!(newly_loaded, 2);
        assert_eq!(engine.cache_stats().live_pages, 3);

        // 4. Subsequent reads of pages 4 & 6 are immediate cache hits (zero extra misses).
        let misses_before = engine.cache_stats().misses;
        let _ = engine
            .get_page(MushafScript::Madani1421, RewayahId::Hafs, 4)
            .expect("cached p4");
        let _ = engine
            .get_page(MushafScript::Madani1421, RewayahId::Hafs, 6)
            .expect("cached p6");
        assert_eq!(engine.cache_stats().misses, misses_before);
    }

    #[test]
    fn hit_test_uses_bounded_geometry_lru_cache_for_o1_taps() {
        let engine = build_synthetic_multi_page_engine(MemoryTier::LowRam2Gb);
        let metrics = PageMetrics::for_viewport(390.0, 844.0);

        let geom = engine
            .layout_page_arc(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                2,
                390.0,
                844.0,
                &metrics,
            )
            .expect("layout p2");
        assert_eq!(engine.geometry_cache_stats().misses, 1);
        assert_eq!(engine.geometry_cache_stats().hits, 0);

        let first_word = &geom.lines[0].words[0];
        let page_hits_before = engine.cache_stats().hits;

        // 50 repeated hit-tests must hit geometry cache O(1) with ZERO layout recomputations
        // and ZERO page-cache touches!
        for _ in 0..50 {
            let hit = engine
                .hit_test(
                    MushafScript::Madani1421,
                    RewayahId::Hafs,
                    2,
                    390.0,
                    844.0,
                    &metrics,
                    first_word.rect.center_x(),
                    first_word.rect.center_y(),
                )
                .expect("hit_test")
                .expect("word hit");
            assert_eq!(hit.verse_key, VerseKey { surah: 2, ayah: 2 });
        }

        let gstats = engine.geometry_cache_stats();
        assert_eq!(gstats.misses, 1);
        assert_eq!(gstats.hits, 50);
        assert_eq!(
            engine.cache_stats().hits,
            page_hits_before,
            "O(1) geometry cache hit must bypass page cache & layout recomputation"
        );

        // Bounded LRU ceiling enforced across > capacity pages (LowRam2Gb = 6).
        for p in 1..=10u16 {
            let _ = engine
                .layout_page_arc(
                    MushafScript::Madani1421,
                    RewayahId::Hafs,
                    p,
                    390.0,
                    844.0,
                    &metrics,
                )
                .expect("layout");
        }
        assert!(engine.geometry_cache_stats().live_entries <= MemoryTier::LowRam2Gb.max_pages());
        assert!(engine.geometry_cache_stats().evictions >= 4);

        // Memory pressure retains only active foreground page & geometry.
        let report = engine.on_memory_pressure_detailed();
        assert!(report.evicted_pages >= 5);
        assert!(report.evicted_geometries >= 5);
        assert!(report.freed_bytes_estimate > 0);
        assert_eq!(engine.cache_stats().live_pages, 1);
        assert_eq!(engine.geometry_cache_stats().live_entries, 1);
    }

    #[test]
    fn concurrent_shared_ref_reads_and_hit_tests_are_lock_safe() {
        let engine = Arc::new(build_synthetic_multi_page_engine(MemoryTier::Standard4Gb));
        let mut handles = Vec::new();

        for tid in 0..6u16 {
            let eng = Arc::clone(&engine);
            handles.push(thread::spawn(move || {
                let metrics = PageMetrics::for_viewport(390.0, 844.0);
                for iter in 0..20u16 {
                    // Pages 2..=9 ensure neighbors [page-1, page+1] all fall inside 1..=10.
                    let page = ((tid + iter) % 8) + 2;
                    let layout = eng
                        .get_page(MushafScript::Madani1421, RewayahId::Hafs, page)
                        .expect("concurrent get_page");
                    assert_eq!(layout.page_number, page);

                    let geom = eng
                        .layout_page_arc(
                            MushafScript::Madani1421,
                            RewayahId::Hafs,
                            page,
                            390.0,
                            844.0,
                            &metrics,
                        )
                        .expect("concurrent layout_page_arc");
                    let word = &geom.lines[0].words[0];
                    let hit = eng
                        .hit_test(
                            MushafScript::Madani1421,
                            RewayahId::Hafs,
                            page,
                            390.0,
                            844.0,
                            &metrics,
                            word.rect.center_x(),
                            word.rect.center_y(),
                        )
                        .expect("concurrent hit_test");
                    assert!(hit.is_some());

                    if iter % 5 == 0 {
                        let _ = eng
                            .prefetch_neighbors(MushafScript::Madani1421, RewayahId::Hafs, page)
                            .expect("concurrent prefetch");
                    }
                }
            }));
        }

        for h in handles {
            h.join().expect("worker thread must not panic");
        }

        assert!(engine.cache_stats().live_pages <= MemoryTier::Standard4Gb.max_pages());
        assert!(engine.geometry_cache_stats().live_entries <= MemoryTier::Standard4Gb.max_pages());
    }

    #[test]
    fn pooled_file_reader_concurrent_misses_and_memory_pressure_shrink_pools() {
        let tmp_dir =
            std::env::temp_dir().join(format!("bayaan_mushaf_pool_test_{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&tmp_dir);
        std::fs::create_dir_all(&tmp_dir).expect("create temp dir");
        let layout_path = tmp_dir.join("layout.db");
        let words_path = tmp_dir.join("words.db");

        {
            let layout_conn = Connection::open(&layout_path).expect("create layout db");
            let words_conn = Connection::open(&words_path).expect("create words db");
            layout_conn
                .execute_batch(
                    "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
                     INSERT INTO info VALUES ('Pooled Test', 604, 15, 'digitalkhatt');
                     CREATE TABLE pages (
                       page_number INTEGER, line_number INTEGER, line_type TEXT,
                       is_centered INTEGER, first_word_id INTEGER, last_word_id INTEGER,
                       surah_number INTEGER
                     );",
                )
                .expect("layout schema");
            words_conn
                .execute_batch(
                    "CREATE TABLE words (
                       id INTEGER PRIMARY KEY, location TEXT, surah INTEGER,
                       ayah INTEGER, word INTEGER, text TEXT
                     );",
                )
                .expect("words schema");
            let mut wid = 1i64;
            for p in 1..=8i64 {
                for l in 1..=2i64 {
                    let first = wid;
                    for w in 1..=3i64 {
                        let txt = if w == 3 { "۝١" } else { "ٱلْحَمْدُ" };
                        words_conn
                            .execute(
                                "INSERT INTO words VALUES (?1, ?2, 2, ?3, ?4, ?5)",
                                rusqlite::params![
                                    wid,
                                    format!("2:{p}:{}", (l - 1) * 3 + w),
                                    p,
                                    (l - 1) * 3 + w,
                                    txt
                                ],
                            )
                            .expect("insert word");
                        wid += 1;
                    }
                    layout_conn
                        .execute(
                            "INSERT INTO pages VALUES (?1, ?2, 'ayah', 0, ?3, ?4, '')",
                            rusqlite::params![p, l, first, wid - 1],
                        )
                        .expect("insert line");
                }
            }
        }

        let reader = MushafReader::open_sqlite(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            &layout_path,
            &words_path,
        )
        .expect("open pooled file reader");
        let engine = Arc::new(MushafEngine::new(reader, MemoryTier::LowRam2Gb));

        // Spawn 4 concurrent threads performing cold misses + hit_test_normalized simultaneously.
        let mut handles = Vec::new();
        for tid in 0..4u16 {
            let eng = Arc::clone(&engine);
            handles.push(thread::spawn(move || {
                for offset in 0..4u16 {
                    let page = ((tid * 2 + offset) % 8) + 1;
                    let p = eng
                        .get_page(MushafScript::Madani1421, RewayahId::Hafs, page)
                        .expect("pooled get_page");
                    assert_eq!(p.page_number, page);
                    let _ = eng
                        .hit_test_normalized(
                            MushafScript::Madani1421,
                            RewayahId::Hafs,
                            page,
                            0.5,
                            0.1,
                        )
                        .expect("hit_test_normalized");
                }
            }));
        }
        for h in handles {
            h.join().expect("pooled thread join");
        }

        let report = engine.on_memory_pressure_detailed();
        assert!(
            report.evicted_idle_connections >= 2,
            "expected pooled SQLite idle connections to shrink on memory pressure, got {}",
            report.evicted_idle_connections
        );
        assert_eq!(engine.cache_stats().live_pages, 1);

        let _ = std::fs::remove_dir_all(&tmp_dir);
    }

    #[test]
    fn real_assets_end_to_end_engine_geometry_and_hit_test() {
        let assets_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("assets-linked")
            .join("mushaf");
        if !assets_dir.is_dir() {
            return;
        }

        let engine = MushafEngine::open_assets_dir(&assets_dir, MemoryTier::LowRam2Gb)
            .expect("open real mushaf engine");
        let metrics = PageMetrics::for_viewport(390.0, 844.0);

        // Al-Fatiha (p.1) centered layout + hit test
        let geom1 = engine
            .layout_page(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                1,
                390.0,
                844.0,
                &metrics,
            )
            .expect("layout real p.1");
        assert_eq!(geom1.lines.len(), 8);
        assert_eq!(geom1.lines[1].alignment, LineAlignment::CenteredRtl);
        let first_word = geom1.lines[1].words.first().expect("first word of Fatiha");
        let hit = hit_test(
            &geom1,
            first_word.rect.center_x(),
            first_word.rect.center_y(),
        )
        .expect("tap first word of Fatiha");
        assert_eq!(hit.verse_key, VerseKey { surah: 1, ayah: 1 });
        assert_eq!(hit.position, 1);

        // Full 15-line justified page (p.3) + hit test + cache cap <= 6
        let geom3 = engine
            .layout_page(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                3,
                390.0,
                844.0,
                &metrics,
            )
            .expect("layout real p.3");
        assert_eq!(geom3.lines.len(), 15);
        assert_eq!(geom3.lines[0].alignment, LineAlignment::JustifiedRtl);
        assert!(engine.cache_stats().live_pages <= MemoryTier::LowRam2Gb.max_pages());

        // IndoPak strictly 604-page geometry (page 604 succeeds, page 605 fails)
        assert!(
            engine
                .layout_page(
                    MushafScript::IndoPak,
                    RewayahId::Hafs,
                    605,
                    390.0,
                    844.0,
                    &metrics,
                )
                .is_err()
        );
        let geom604 = engine
            .layout_page(
                MushafScript::IndoPak,
                RewayahId::Hafs,
                604,
                390.0,
                844.0,
                &metrics,
            )
            .expect("layout real IndoPak p.604");
        assert_eq!(geom604.page_number, 604);
        assert!(geom604.lines.len() >= 8);
    }

    #[test]
    fn real_assets_end_to_end_typography_pipeline() {
        let assets_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("assets-linked")
            .join("mushaf");
        if !assets_dir.is_dir() {
            return;
        }

        let engine = MushafEngine::open_assets_dir_with_fonts(&assets_dir, MemoryTier::Standard4Gb)
            .expect("open mushaf engine with fonts");
        assert!(!engine.fonts().is_empty());

        let dk_metrics = digital_khatt_metrics(390.0, 844.0);

        // 1. OpenType shaping + kashida justification on page 3
        let shaped = engine
            .shape_page(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                3,
                390.0,
                844.0,
                &dk_metrics,
            )
            .expect("shape p.3");
        assert!(shaped.is_shaped);
        assert_eq!(shaped.lines.len(), 15);

        // 2. Tajweed spans (enabled vs disabled)
        let spans_on = engine
            .page_tajweed_spans(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                1,
                &TajweedConfig::for_theme(true),
            )
            .expect("tajweed p.1");
        assert!(spans_on.iter().any(|(_, s)| !s.is_empty()));
        let spans_off = engine
            .page_tajweed_spans(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                1,
                &TajweedConfig::disabled(),
            )
            .expect("tajweed off p.1");
        assert!(spans_off.iter().all(|(_, s)| s.is_empty()));

        // 3. Decorations + Spread pairing on page 416 (As-Sajdah)
        let dec416 = engine
            .page_decorations(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                416,
                390.0,
                844.0,
                &dk_metrics,
                NumberingSystem::Arab,
            )
            .expect("decorations p.416");
        assert_eq!(dec416.sajdah_markers.len(), 1);
        let spread416 =
            MushafEngine::spread_for_page(MushafScript::Madani1421, 416).expect("spread 416");
        assert_eq!(spread416.right_page, 415);
        assert_eq!(spread416.left_page, Some(416));

        // 4. Whole-surah Verse-by-Verse projection spanning multiple pages (Surah 67 Al-Mulk, pp. 562–564)
        let mulk = engine
            .project_surah_verses(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                67,
                &TajweedConfig::default(),
                NumberingSystem::Arab,
                &[],
            )
            .expect("project Surah 67 Al-Mulk");
        assert_eq!(mulk.surah_number, 67);
        assert_eq!(mulk.verses.len(), 30);
        assert!(mulk.end_page > mulk.start_page);
        assert!(mulk.basmala.is_some());

        // 5. Auto-scroll plan for page 3
        let plan = engine
            .auto_scroll_plan_for_page(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                3,
                390.0,
                844.0,
                &dk_metrics,
                &AutoScrollConfig::default(),
            )
            .expect("auto-scroll plan p.3");
        assert_eq!(plan.cues.len(), 15);
        assert!(plan.total_duration_ms > 20_000);
        let mid = plan
            .sample_at_ms(plan.total_duration_ms / 2)
            .expect("mid sample");
        assert!(!mid.should_advance_page);
        assert!(mid.normalized_progress > 0.4 && mid.normalized_progress < 0.6);
    }
}
