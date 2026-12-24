//! Memory-pressure eviction, cache tiers and cache statistics.

use crate::{CacheStats, GeometryCacheStats, MemoryTier};

use super::*;

/// Summary of resources released by [`MushafEngine::on_memory_pressure_detailed`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub struct MushafEvictionReport {
    pub evicted_pages: usize,
    pub evicted_geometries: usize,
    pub evicted_idle_connections: usize,
    pub freed_bytes_estimate: usize,
}

impl MushafEngine {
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
}
