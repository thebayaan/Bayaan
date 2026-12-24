//! The bounded `ShapedPage` LRU cache for warm page turns.

use super::*;
use crate::justify::PageMetrics;
use crate::shaper::{
    CharFeatureAssignment, MushafFontRole, OpenTypeFeatureSpan, PositionedGlyph, ShapedLine,
    ShapedPage, ShapedWordRun,
};
use bayaan_models::{MushafScript, RewayahId};
use lru::LruCache;
use serde::{Deserialize, Serialize};
use std::mem::size_of;
use std::num::NonZeroUsize;
use std::sync::Arc;

// ── Bounded ShapedPage LRU Cache (O(1) Warm Page Turns) ─────────────────────

/// Composite cache key uniquely identifying one viewport-resolved, font-role-resolved [`ShapedPage`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct ShapedPageCacheKey {
    pub geometry: GeometryCacheKey,
    pub font_role: MushafFontRole,
}

impl ShapedPageCacheKey {
    /// Builds a canonical shaped-page cache key quantized to 0.1 px viewport tenths.
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        script: MushafScript,
        rewayah: RewayahId,
        font_role: MushafFontRole,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> Self {
        Self {
            geometry: GeometryCacheKey::new(
                script,
                rewayah,
                page_number,
                viewport_width,
                viewport_height,
                metrics,
            ),
            font_role,
        }
    }

    /// Returns the underlying page key `(script, rewayah, page_number)`.
    pub const fn page_key(self) -> PageCacheKey {
        self.geometry.page_key()
    }
}

/// Estimates the resident heap + struct memory footprint (in bytes) of a [`ShapedPage`].
pub fn estimate_shaped_page_bytes(shaped: &ShapedPage) -> usize {
    let mut bytes = size_of::<ShapedPage>() + estimate_page_geometry_bytes(&shaped.geometry);
    bytes += shaped.lines.capacity() * size_of::<ShapedLine>();
    for line in &shaped.lines {
        bytes += line.text.capacity();
        if let Some(ref fam) = line.font_family {
            bytes += fam.capacity();
        }
        if let Some(ref fam) = line.fallback_font_family {
            bytes += fam.capacity();
        }
        bytes += line.glyphs.capacity() * size_of::<PositionedGlyph>();
        bytes += line.fallback_glyphs.capacity() * size_of::<PositionedGlyph>();
        bytes += line.stretch.char_features.capacity() * size_of::<CharFeatureAssignment>();
        bytes += line.words.capacity() * size_of::<ShapedWordRun>();
        for word in &line.words {
            bytes += word.text.capacity();
            bytes += word.glyphs.capacity() * size_of::<PositionedGlyph>();
            bytes += word.features.capacity() * size_of::<OpenTypeFeatureSpan>();
        }
    }
    bytes
}

#[derive(Debug, Clone)]
struct CachedShapedPage {
    page: Arc<ShapedPage>,
    estimated_bytes: usize,
}

/// Strictly bounded LRU cache of [`ShapedPage`] snapshots eliminating redundant HarfBuzz/rustybuzz
/// shaping on revisits while honoring `MemoryTier` ceilings (`6 / 12 / 24`) and OS memory warnings.
pub struct BoundedShapedPageCache {
    cache: LruCache<ShapedPageCacheKey, CachedShapedPage>,
    hits: u64,
    misses: u64,
    evictions: u64,
    estimated_bytes: usize,
}

impl BoundedShapedPageCache {
    /// Creates a bounded shaped-page cache sized for `tier`.
    pub fn new(tier: MemoryTier) -> Self {
        let cap = NonZeroUsize::new(tier.max_pages()).unwrap_or(NonZeroUsize::MIN);
        Self {
            cache: LruCache::new(cap),
            hits: 0,
            misses: 0,
            evictions: 0,
            estimated_bytes: 0,
        }
    }

    /// O(1) lookup of a cached [`ShapedPage`], updating hit/miss counters and LRU recency.
    pub fn get(&mut self, key: &ShapedPageCacheKey) -> Option<Arc<ShapedPage>> {
        if let Some(entry) = self.cache.get(key) {
            self.hits = self.hits.saturating_add(1);
            Some(Arc::clone(&entry.page))
        } else {
            self.misses = self.misses.saturating_add(1);
            None
        }
    }

    /// Inserts a computed [`ShapedPage`] into the bounded LRU cache.
    pub fn insert(&mut self, key: ShapedPageCacheKey, page: Arc<ShapedPage>) -> Arc<ShapedPage> {
        let entry_bytes = estimate_shaped_page_bytes(&page);
        let entry = CachedShapedPage {
            page: Arc::clone(&page),
            estimated_bytes: entry_bytes,
        };
        if let Some((old_key, old_entry)) = self.cache.push(key, entry) {
            self.estimated_bytes = self
                .estimated_bytes
                .saturating_sub(old_entry.estimated_bytes);
            if old_key != key {
                self.evictions = self.evictions.saturating_add(1);
            }
        }
        self.estimated_bytes = self.estimated_bytes.saturating_add(entry_bytes);
        page
    }

    /// Evicts all cached shaped pages except the most recent entry matching `keep_page` (if any).
    pub fn on_memory_pressure(&mut self, keep_page: Option<PageCacheKey>) -> (usize, usize) {
        if self.cache.is_empty() {
            return (0, 0);
        }
        let bytes_before = self.estimated_bytes;
        let keep_key = keep_page.and_then(|pk| {
            self.cache
                .iter()
                .find(|(sk, _)| sk.page_key() == pk)
                .map(|(sk, _)| *sk)
        });
        let kept = keep_key.and_then(|k| self.cache.pop(&k).map(|entry| (k, entry)));
        let evicted = self.cache.len();
        self.cache.clear();
        self.evictions = self.evictions.saturating_add(evicted as u64);

        if let Some((k, entry)) = kept {
            self.estimated_bytes = entry.estimated_bytes;
            let _ = self.cache.push(k, entry);
        } else {
            self.estimated_bytes = 0;
        }
        let freed = bytes_before.saturating_sub(self.estimated_bytes);
        (evicted, freed)
    }

    /// Resizes the cache capacity for a new [`MemoryTier`], immediately evicting excess LRU items.
    pub fn set_tier(&mut self, new_tier: MemoryTier) {
        let new_cap = new_tier.max_pages();
        while self.cache.len() > new_cap {
            if let Some((_, evicted)) = self.cache.pop_lru() {
                self.evictions = self.evictions.saturating_add(1);
                self.estimated_bytes = self.estimated_bytes.saturating_sub(evicted.estimated_bytes);
            } else {
                break;
            }
        }
        let nz = NonZeroUsize::new(new_cap).unwrap_or(NonZeroUsize::MIN);
        self.cache.resize(nz);
    }

    /// Evicts all cached shaped pages cleanly.
    pub fn clear(&mut self) {
        let count = self.cache.len();
        self.cache.clear();
        self.evictions = self.evictions.saturating_add(count as u64);
        self.estimated_bytes = 0;
    }

    /// Returns a consistent snapshot of shaped-page cache counters and live memory estimate.
    pub fn stats(&self) -> GeometryCacheStats {
        GeometryCacheStats {
            hits: self.hits,
            misses: self.misses,
            evictions: self.evictions,
            live_entries: self.cache.len(),
            capacity: self.cache.cap().get(),
            estimated_bytes: self.estimated_bytes,
        }
    }
}
