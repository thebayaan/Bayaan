//! Mushaf page loading, layout geometry, hit testing, glyph shaping and the page cache.

use std::collections::HashMap;
use std::path::Path;
use std::sync::Arc;
use std::sync::atomic::Ordering;

use bayaan_db::{
    LocalTimestampCacheDb, SearchDb, TimestampsDb, clear_rn_readonly_pool,
    rn_readonly_pool_open_count,
};
use bayaan_models::{
    BayaanError, MushafLine, MushafLineType, MushafScript, NumberingSystem, PageLayout, RewayahId,
    VerseKey,
};
use bayaan_mushaf::{
    AutoScrollConfig, MushafEngine, MushafEvictionReport, PageMetrics, TajweedConfig,
    digital_khatt_metrics, find_allah_name_spans, has_ayah_marker, prefetch_pages,
    project_surah_verses_with_units,
};
use bayaan_quran::is_tajweed_allowed_for_rewayah;

use crate::assets::load_mushaf_fonts_from_dir;
use crate::types::{
    FfiAllahNameSpan, FfiAutoScrollPlan, FfiBasmalaMarker, FfiLineTajweedSpans, FfiPageDecorations,
    FfiPageSpread, FfiReadingPageProjection, FfiReadingSurahProjection, FfiShapedPage,
    convert_tajweed_spans,
};
use crate::types::{
    FfiCacheStats, FfiCancellationToken, FfiEngineEvent, FfiMemoryEvictionReport, FfiPageGeometry,
    FfiWordHit,
};

use super::{
    BayaanEngine, NORMALIZED_VIEWPORT_HEIGHT, NORMALIZED_VIEWPORT_WIDTH, check_cancelled,
    read_lock, write_lock,
};

/// The text of `line` that Allah-name spans index: the one the shaper draws.
pub(super) fn allah_name_line_text(
    engine: &MushafEngine,
    rewayah: RewayahId,
    line: &MushafLine,
) -> String {
    // A basmallah line holds no words: the shaper draws the rewayah's basmala there.
    if line.line_type == MushafLineType::Basmallah {
        return engine.rewayah_basmala_text(rewayah, line.surah_number);
    }
    line.words
        .iter()
        .map(|w| w.text.as_str())
        .collect::<Vec<_>>()
        .join(" ")
}

/// Metrics for shaping edge to edge across `line_width`. Callers pass the inner line width
/// (`contentWidth - 2 * dkMargin`), so no padding comes off it again. Without a font size of the
/// caller's, it is `line_width / 18`, as `SkiaPage.tsx` sizes a line.
pub(super) fn line_metrics(line_width: f32, height: f32, font_size: Option<f32>) -> PageMetrics {
    let font_size = font_size
        .filter(|size| size.is_finite() && *size > 0.0)
        .unwrap_or(line_width / 18.0);
    PageMetrics {
        font_size,
        min_word_gap: (font_size * 0.08).max(1.5),
        preferred_word_gap: (font_size * 0.16).max(3.0),
        padding_horizontal: 0.0,
        padding_top: 0.0,
        padding_bottom: 0.0,
        ..digital_khatt_metrics(line_width, height)
    }
}

#[uniffi::export]
impl BayaanEngine {
    /// Loads an immutable [`PageLayout`] through Rust's non-blocking bounded LRU cache
    /// (`RwLock::read`, ZERO synchronous neighbor prefetching).
    pub fn load_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> Result<PageLayout, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let layout = engine.get_page(script, rewayah, page_number)?;
        Ok((*layout).clone())
    }

    /// Loads a page and computes its deterministic RTL [`FfiPageGeometry`] via the O(1)
    /// bounded geometry LRU cache (`RwLock::read`, ZERO synchronous neighbor prefetching).
    pub fn layout_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
    ) -> Result<FfiPageGeometry, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        let geom = engine.layout_page(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            &metrics,
        )?;
        Ok(geom.into())
    }

    /// O(1)-cached tap hit-test at viewport pixels `(x, y)` (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    pub fn hit_test(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        x: f32,
        y: f32,
    ) -> Result<Option<FfiWordHit>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        let hit = engine.hit_test(
            script,
            rewayah,
            page_number,
            viewport_width,
            viewport_height,
            &metrics,
            x,
            y,
        )?;
        Ok(hit.map(Into::into))
    }

    /// O(1)-cached viewport-normalized tap hit-test (`normalized_x`, `normalized_y` in `0.0..=1.0`).
    pub fn hit_test_normalized(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        normalized_x: f32,
        normalized_y: f32,
    ) -> Result<Option<FfiWordHit>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let hit =
            engine.hit_test_normalized(script, rewayah, page_number, normalized_x, normalized_y)?;
        Ok(hit.map(Into::into))
    }

    /// Explicitly pre-warms `[current_page - 1, current_page, current_page + 1]` on a background
    /// thread without blocking concurrent Mushaf renders or hit-tests (`RwLock::read`).
    /// Returns the number of pages newly loaded from storage.
    pub fn prefetch_mushaf_neighbors(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        current_page: u16,
    ) -> Result<u32, BayaanError> {
        script.validate_page(current_page)?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(ref engine) = *guard else {
            return Ok(0);
        };
        let loaded = engine.prefetch_neighbors(script, rewayah, current_page)?;
        Ok(loaded.min(u32::MAX as usize) as u32)
    }

    /// Pre-warms the strictly bounded 3-page window `[current_page - 1, current_page, current_page + 1]`
    /// and returns the window page numbers (backward-compatible helper using non-blocking `RwLock::read`).
    pub fn prefetch_pages(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        current_page: u16,
    ) -> Result<Vec<u16>, BayaanError> {
        script.validate_page(current_page)?;
        let window = prefetch_pages(current_page, script.total_pages());
        let _ = self.ensure_mushaf();
        let guard = read_lock(&self.mushaf, "mushaf")?;
        if let Some(ref engine) = *guard {
            let _ = engine.prefetch_neighbors(script, rewayah, current_page)?;
        }
        Ok(window)
    }

    /// Immediately trims all cached Mushaf pages/geometries (retaining only the active foreground
    /// page), releases idle SQLite reader pools & RN read-only pools, evicts `TimestampsDb` and
    /// `SearchDb` LRU caches, clears derived Rewayah unit caches, and emits
    /// [`FfiEngineEvent::MemoryPressureHandled`].
    pub fn on_memory_pressure(&self) -> Result<FfiMemoryEvictionReport, BayaanError> {
        let mushaf_report = {
            let guard = read_lock(&self.mushaf, "mushaf")?;
            guard
                .as_ref()
                .map_or_else(MushafEvictionReport::default, |e| {
                    e.on_memory_pressure_detailed()
                })
        };

        let (_, timestamps_freed_bytes) = {
            let guard = read_lock(&self.timestamps, "timestamps")?;
            guard.as_ref().map_or((0, 0), TimestampsDb::clear_caches)
        };

        let (_, timestamps_cache_freed_bytes) = {
            let guard = read_lock(&self.timestamps_cache, "timestamps_cache")?;
            guard
                .as_ref()
                .map_or((0, 0), LocalTimestampCacheDb::clear_caches)
        };

        let (_, rn_timestamps_cache_freed_bytes) = {
            let guard = read_lock(&self.rn_timestamps_cache, "rn_timestamps_cache")?;
            guard
                .as_ref()
                .map_or((0, 0), LocalTimestampCacheDb::clear_caches)
        };

        if let Ok(mut svc) = self.timing_numbering.lock() {
            svc.clear_numbering_cache();
        }
        self.timestamps_cache_epoch.fetch_add(1, Ordering::AcqRel);

        let (_, search_freed_bytes) = {
            let guard = read_lock(&self.search, "search")?;
            guard.as_ref().map_or((0, 0), SearchDb::clear_caches)
        };

        let (evicted_rewayah_units, rewayah_units_freed_bytes) =
            match self.rewayah_units_cache.lock() {
                Ok(mut cache) => {
                    let n = cache.clear();
                    let approx_bytes = n.saturating_mul(16_384);
                    (n, approx_bytes)
                }
                Err(_) => (0, 0),
            };

        let evicted_rn_conns = rn_readonly_pool_open_count();
        clear_rn_readonly_pool();

        let qcf_layout_freed_bytes = match self.qcf_layout_cache.lock() {
            Ok(mut cache) => cache.clear().saturating_mul(8_192),
            Err(_) => 0,
        };
        let (_, qcf_typeface_freed_bytes_u64) = self.qcf_fonts.evict_all();
        let qcf_typeface_freed_bytes =
            usize::try_from(qcf_typeface_freed_bytes_u64).unwrap_or(usize::MAX);

        let extra_freed_bytes = timestamps_freed_bytes
            .saturating_add(timestamps_cache_freed_bytes)
            .saturating_add(rn_timestamps_cache_freed_bytes)
            .saturating_add(search_freed_bytes)
            .saturating_add(rewayah_units_freed_bytes)
            .saturating_add(qcf_layout_freed_bytes)
            .saturating_add(qcf_typeface_freed_bytes);

        let report = FfiMemoryEvictionReport::from_parts(
            mushaf_report,
            evicted_rn_conns,
            evicted_rewayah_units,
            extra_freed_bytes,
        );
        self.emit_event(FfiEngineEvent::MemoryPressureHandled {
            freed_bytes_estimate: report.freed_bytes_estimate,
        });
        Ok(report)
    }

    /// Returns live Mushaf LRU cache telemetry.
    pub fn cache_stats(&self) -> Result<FfiCacheStats, BayaanError> {
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let Some(ref engine) = *guard else {
            return Ok(FfiCacheStats {
                hits: 0,
                misses: 0,
                evictions: 0,
                live_pages: 0,
                capacity: self.memory_tier.max_pages().min(u32::MAX as usize) as u32,
                estimated_bytes: 0,
            });
        };
        Ok(engine.cache_stats().into())
    }

    /// Loads OpenType/TrueType Mushaf fonts from `fonts_dir` into Rust's `FontRegistry`.
    pub fn load_mushaf_fonts(&self, fonts_dir: String) -> Result<u32, BayaanError> {
        let dir = Path::new(&fonts_dir);
        if !dir.is_dir() {
            return Err(BayaanError::NotFound {
                entity: "mushaf fonts directory".to_owned(),
                key: fonts_dir,
            });
        }
        self.ensure_mushaf()?;
        let mut guard = write_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_mut().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let added = load_mushaf_fonts_from_dir(engine, dir);
        let total = engine.fonts().len();
        let count = added.max(total).min(u32::MAX as usize) as u32;
        self.fonts_loaded_count.store(count, Ordering::Release);
        Ok(count)
    }

    /// Loads Bayaan's `QPC Hafs Tajweed 2.json` into Rust's `TajweedEngine` for exact QPC spans.
    pub fn load_qpc_tajweed_json(&self, path: String) -> Result<(), BayaanError> {
        self.ensure_mushaf()?;
        let mut guard = write_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_mut().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        engine.load_qpc_tajweed_file(&path)?;
        self.qpc_tajweed_loaded.store(true, Ordering::Release);
        Ok(())
    }

    /// Shapes a Mushaf page (Hafs default) with `rustybuzz` OpenType + Digital Khatt kashida
    /// justification and slim [`FfiShapedPage`] payload (`RwLock::read`).
    pub fn shape_mushaf_page(
        &self,
        script: MushafScript,
        page: u16,
        width_px: f32,
        font_size_px: f32,
        dark_mode: bool,
        tajweed_enabled: bool,
    ) -> Result<FfiShapedPage, BayaanError> {
        self.shape_mushaf_page_for_rewayah(
            script,
            RewayahId::Hafs,
            page,
            width_px,
            font_size_px,
            dark_mode,
            tajweed_enabled,
            None,
        )
    }

    /// Shapes a Mushaf page for an explicit `rewayah` with cooperative cancellation (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(cancel = None))]
    pub fn shape_mushaf_page_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        width_px: f32,
        font_size_px: f32,
        dark_mode: bool,
        tajweed_enabled: bool,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiShapedPage, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_mushaf()?;
        check_cancelled(&cancel)?;

        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let safe_w = if width_px.is_finite() && width_px > 0.0 {
            width_px
        } else {
            NORMALIZED_VIEWPORT_WIDTH
        };
        let height_px = safe_w * 1.55;
        let metrics = line_metrics(safe_w, height_px, Some(font_size_px));

        let shaped = engine.shape_page_arc(script, rewayah, page, safe_w, height_px, &metrics)?;
        check_cancelled(&cancel)?;

        let tajweed_map = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            let cfg = TajweedConfig::for_theme(dark_mode);
            let spans = engine.page_tajweed_spans(script, rewayah, page, &cfg)?;
            spans
                .into_iter()
                .map(|(ln, sp)| (ln, convert_tajweed_spans(sp)))
                .collect()
        } else {
            HashMap::new()
        };
        Ok(FfiShapedPage::from_shaped(&shaped, &tajweed_map))
    }

    /// Computes structured Mushaf page-chrome descriptors for Hafs (`NumberingSystem::Arab`).
    pub fn get_page_decorations(
        &self,
        script: MushafScript,
        page: u16,
    ) -> Result<FfiPageDecorations, BayaanError> {
        self.get_page_decorations_for_rewayah(script, RewayahId::Hafs, page, NumberingSystem::Arab)
    }

    /// Computes structured Mushaf page-chrome descriptors parameterized by `rewayah` and `numbering`.
    pub fn get_page_decorations_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        numbering: NumberingSystem,
    ) -> Result<FfiPageDecorations, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = digital_khatt_metrics(NORMALIZED_VIEWPORT_WIDTH, NORMALIZED_VIEWPORT_HEIGHT);
        let dec = engine.page_decorations(
            script,
            rewayah,
            page,
            NORMALIZED_VIEWPORT_WIDTH,
            NORMALIZED_VIEWPORT_HEIGHT,
            &metrics,
            numbering,
        )?;
        Ok(dec.into())
    }

    /// Computes theme-calibrated Tajweed spans per Mushaf line for Hafs `page`.
    pub fn get_page_tajweed_spans(
        &self,
        script: MushafScript,
        page: u16,
        dark_mode: bool,
    ) -> Result<Vec<FfiLineTajweedSpans>, BayaanError> {
        self.get_page_tajweed_spans_for_rewayah(script, RewayahId::Hafs, page, dark_mode)
    }

    /// Computes theme-calibrated Tajweed spans parameterized by `rewayah` (Hafs-only gated).
    pub fn get_page_tajweed_spans_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        dark_mode: bool,
    ) -> Result<Vec<FfiLineTajweedSpans>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let cfg = if is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let lines = engine.page_tajweed_spans(script, rewayah, page, &cfg)?;
        Ok(lines
            .into_iter()
            .map(|(line_number, spans)| FfiLineTajweedSpans {
                line_number,
                spans: convert_tajweed_spans(spans),
            })
            .collect())
    }

    /// Computes Allah/Rabb name highlight spans across `page` for `(script, rewayah)`.
    pub fn get_page_allah_name_spans(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Vec<FfiAllahNameSpan>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let layout = engine.get_page(script, rewayah, page)?;
        let mut out = Vec::new();
        for line in &layout.lines {
            let line_text = allah_name_line_text(engine, rewayah, line);
            for span in find_allah_name_spans(&line_text) {
                out.push(span.into());
            }
        }
        Ok(out)
    }

    /// Returns the first Basmala marker appearing on `page` for `(script, rewayah)`, if any.
    pub fn get_page_basmala_meta(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
    ) -> Result<Option<FfiBasmalaMarker>, BayaanError> {
        let dec =
            self.get_page_decorations_for_rewayah(script, rewayah, page, NumberingSystem::Arab)?;
        Ok(dec.basmala_markers.into_iter().next())
    }

    /// Resolves the dual-page tablet spread containing `page`.
    pub fn get_page_spread(
        &self,
        script: MushafScript,
        page: u16,
    ) -> Result<FfiPageSpread, BayaanError> {
        MushafEngine::spread_for_page(script, page).map(Into::into)
    }

    /// Projects a Mushaf page into Verse-by-Verse reading entries (Hafs default).
    pub fn get_verse_by_verse_page(
        &self,
        script: MushafScript,
        page: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
    ) -> Result<FfiReadingPageProjection, BayaanError> {
        self.get_verse_by_verse_page_for_rewayah(
            script,
            RewayahId::Hafs,
            page,
            dark_mode,
            tajweed_enabled,
            NumberingSystem::Arab,
        )
    }

    /// Projects a Mushaf page into Verse-by-Verse reading entries parameterized by `rewayah` and `numbering`.
    pub fn get_verse_by_verse_page_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
        numbering: NumberingSystem,
    ) -> Result<FfiReadingPageProjection, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let cfg = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let proj = engine.project_page_verses(script, rewayah, page, &cfg, numbering, &[])?;
        Ok(proj.into())
    }

    /// Projects an entire Surah (`1..=114`) into stitched Verse-by-Verse entries (`NumberingSystem::Arab`).
    pub fn get_verse_by_verse_surah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        surah: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
    ) -> Result<FfiReadingSurahProjection, BayaanError> {
        self.get_verse_by_verse_surah_numbered(
            script,
            rewayah,
            surah,
            dark_mode,
            tajweed_enabled,
            NumberingSystem::Arab,
            None,
        )
    }

    /// Projects an entire Surah (`1..=114`) with explicit [`NumberingSystem`] and per-page
    /// cooperative cancellation (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(cancel = None))]
    pub fn get_verse_by_verse_surah_numbered(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        surah: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
        numbering: NumberingSystem,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiReadingSurahProjection, BayaanError> {
        check_cancelled(&cancel)?;
        let max_ayah = VerseKey::max_ayah_for_surah(surah)?;
        self.ensure_mushaf()?;

        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let start_page = engine.page_for_verse(script, VerseKey::new(surah, 1)?)?;
        let mut end_page = engine.page_for_verse(script, VerseKey::new(surah, max_ayah)?)?;

        let mut pages = Vec::with_capacity(usize::from(end_page.saturating_sub(start_page)) + 2);
        for p in start_page..=end_page {
            check_cancelled(&cancel)?;
            pages.push((*engine.get_page(script, rewayah, p)?).clone());
        }

        let last_verse_key = VerseKey {
            surah,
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
            check_cancelled(&cancel)?;
            end_page += 1;
            pages.push((*engine.get_page(script, rewayah, end_page)?).clone());
        }

        check_cancelled(&cancel)?;
        let cfg = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let basmala = engine.reader().rewayah_basmala(rewayah);
        let units = if rewayah == RewayahId::Hafs {
            None
        } else {
            engine
                .reader()
                .rewayah_verse_units_for_surahs(rewayah, &[surah])
                .ok()
        };
        let proj = project_surah_verses_with_units(
            surah,
            &pages,
            engine.tajweed(),
            &cfg,
            numbering,
            &[],
            Some(&basmala),
            units.as_deref(),
        )?;
        Ok(proj.into())
    }

    /// Projects an inclusive page range `[start_page..=end_page]` into Verse-by-Verse reading
    /// entries with cooperative cancellation between every page (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(cancel = None))]
    pub fn get_verse_by_verse_page_range(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        start_page: u16,
        end_page: u16,
        dark_mode: bool,
        tajweed_enabled: bool,
        numbering: NumberingSystem,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiReadingPageProjection>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let cfg = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            TajweedConfig::for_theme(dark_mode)
        } else {
            TajweedConfig::disabled()
        };
        let projections = engine.project_page_range_verses(
            script,
            rewayah,
            start_page,
            end_page,
            &cfg,
            numbering,
            &[],
            || cancel.as_deref().is_some_and(|c| c.is_cancelled()),
        )?;
        Ok(projections.into_iter().map(Into::into).collect())
    }

    /// Builds a word-weighted auto-scroll timeline for Hafs `page` at `wpm` words per minute.
    pub fn get_auto_scroll_plan(
        &self,
        script: MushafScript,
        page: u16,
        wpm: f32,
    ) -> Result<FfiAutoScrollPlan, BayaanError> {
        self.get_auto_scroll_plan_for_rewayah(script, RewayahId::Hafs, page, wpm)
    }

    /// Builds a word-weighted auto-scroll timeline parameterized by `rewayah` (`RwLock::read`).
    pub fn get_auto_scroll_plan_for_rewayah(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        wpm: f32,
    ) -> Result<FfiAutoScrollPlan, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = digital_khatt_metrics(NORMALIZED_VIEWPORT_WIDTH, NORMALIZED_VIEWPORT_HEIGHT);
        let cfg = AutoScrollConfig {
            words_per_minute: wpm,
            ..AutoScrollConfig::default()
        };
        let plan = engine.auto_scroll_plan_for_page(
            script,
            rewayah,
            page,
            NORMALIZED_VIEWPORT_WIDTH,
            NORMALIZED_VIEWPORT_HEIGHT,
            &metrics,
            &cfg,
        )?;
        Ok(plan.into())
    }
}
