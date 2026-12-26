//! Cached OpenType page shaping.

use std::sync::Arc;

use bayaan_models::{BayaanResult, MushafRenderer, MushafScript, PageLayout, RewayahId};

use crate::{
    MushafFontRole, PageMetrics, RendererResolution, ShapedPage, ShapedPageCacheKey,
    resolve_renderer_for_rewayah, shape_page_with_role_and_basmala,
};

use super::*;

impl MushafEngine {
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
}
