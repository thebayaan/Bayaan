//! Page loading, prefetch, geometry layout and hit-testing.

use std::sync::Arc;

use bayaan_models::{BayaanResult, MushafScript, PageLayout, RewayahId};

use crate::{
    GeometryCacheKey, PageCacheKey, PageGeometry, PageMetrics, WordHit, hit_test,
    layout_page_geometry,
};

use super::*;

impl MushafEngine {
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
}
