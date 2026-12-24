//! The bounded `PageGeometry` LRU cache for hit-testing.

use super::*;
use crate::justify::{
    LineGeometry, PageGeometry, PageMetrics, VerseGeometry, VerseHighlightRect, WordBox,
};
use bayaan_models::{BayaanError, BayaanResult, MushafScript, RewayahId};
use lru::LruCache;
use serde::{Deserialize, Serialize};
use std::mem::size_of;
use std::num::NonZeroUsize;
use std::sync::Arc;

// ── Bounded PageGeometry LRU Cache (O(1) Hit-Testing) ────────────────────────

/// Composite cache key uniquely identifying one viewport-resolved [`PageGeometry`].
///
/// Keyed by `(script, rewayah, page_number, viewport_w_tenths, viewport_h_tenths, metrics_hash)`
/// so repeated taps/drags hit cached geometry in O(1) without recomputing page layout,
/// while differing typography metrics at the same viewport dimensions never collide.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct GeometryCacheKey {
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub page_number: u16,
    pub viewport_w_tenths: u32,
    pub viewport_h_tenths: u32,
    pub metrics_hash: u64,
}

impl GeometryCacheKey {
    /// Builds a canonical geometry cache key quantized to 0.1 px viewport tenths.
    pub fn new(
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        metrics: &PageMetrics,
    ) -> Self {
        let viewport_w_tenths = quantize_tenths(viewport_width);
        let viewport_h_tenths = quantize_tenths(viewport_height);
        Self {
            script,
            rewayah,
            page_number,
            viewport_w_tenths,
            viewport_h_tenths,
            metrics_hash: fingerprint_page_metrics(metrics),
        }
    }

    /// Returns the underlying page key `(script, rewayah, page_number)`.
    pub const fn page_key(self) -> PageCacheKey {
        PageCacheKey {
            script: self.script,
            rewayah: self.rewayah,
            page_number: self.page_number,
        }
    }
}

fn quantize_tenths(v: f32) -> u32 {
    if !v.is_finite() || v <= 0.0 {
        return 0;
    }
    let scaled = (v * 10.0).round();
    if scaled >= u32::MAX as f32 {
        u32::MAX
    } else {
        scaled as u32
    }
}

fn fingerprint_page_metrics(m: &PageMetrics) -> u64 {
    // 64-bit FNV-1a over canonical IEEE-754 bit representations (normalizing -0.0 -> +0.0).
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    let fields = [
        m.padding_top,
        m.padding_bottom,
        m.padding_horizontal,
        m.font_size,
        m.min_word_gap,
        m.preferred_word_gap,
        m.line_height_ratio,
        m.surah_header_height_ratio,
        m.basmala_height_ratio,
        m.char_advance_factor,
        m.ayah_end_width_factor,
    ];
    for f in fields {
        let bits = if f == 0.0 { 0u32 } else { f.to_bits() };
        for b in bits.to_le_bytes() {
            hash ^= u64::from(b);
            hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
        }
    }
    hash
}

/// Live telemetry snapshot for [`BoundedGeometryCache`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct GeometryCacheStats {
    pub hits: u64,
    pub misses: u64,
    pub evictions: u64,
    pub live_entries: usize,
    pub capacity: usize,
    pub estimated_bytes: usize,
}

/// Estimates the resident heap + struct memory footprint (in bytes) of a [`PageGeometry`].
pub fn estimate_page_geometry_bytes(geom: &PageGeometry) -> usize {
    let mut bytes = size_of::<PageGeometry>();
    bytes += geom.lines.capacity() * size_of::<LineGeometry>();
    for line in &geom.lines {
        bytes += line.words.capacity() * size_of::<WordBox>();
    }
    bytes += geom.verses.capacity() * size_of::<VerseGeometry>();
    for verse in &geom.verses {
        bytes += verse.line_rects.capacity() * size_of::<VerseHighlightRect>();
    }
    bytes
}

#[derive(Debug, Clone)]
struct CachedGeometry {
    geometry: Arc<PageGeometry>,
    estimated_bytes: usize,
}

/// Strictly bounded LRU cache of [`PageGeometry`] snapshots for O(1) tap hit-testing.
pub struct BoundedGeometryCache {
    cache: LruCache<GeometryCacheKey, CachedGeometry>,
    hits: u64,
    misses: u64,
    evictions: u64,
    estimated_bytes: usize,
}

impl BoundedGeometryCache {
    /// Creates a bounded geometry cache sized for `tier`.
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

    /// Creates a geometry cache with an explicit non-zero capacity.
    pub fn with_capacity(max_entries: usize) -> BayaanResult<Self> {
        let cap = NonZeroUsize::new(max_entries).ok_or_else(|| BayaanError::InvalidArgument {
            message: "geometry cache capacity must be >= 1".to_owned(),
        })?;
        Ok(Self {
            cache: LruCache::new(cap),
            hits: 0,
            misses: 0,
            evictions: 0,
            estimated_bytes: 0,
        })
    }

    /// O(1) lookup of a cached [`PageGeometry`], updating hit/miss counters and LRU recency.
    pub fn get(&mut self, key: &GeometryCacheKey) -> Option<Arc<PageGeometry>> {
        if let Some(entry) = self.cache.get(key) {
            self.hits = self.hits.saturating_add(1);
            Some(Arc::clone(&entry.geometry))
        } else {
            self.misses = self.misses.saturating_add(1);
            None
        }
    }

    /// Inserts a computed [`PageGeometry`] into the bounded LRU cache.
    pub fn insert(
        &mut self,
        key: GeometryCacheKey,
        geometry: Arc<PageGeometry>,
    ) -> Arc<PageGeometry> {
        let entry_bytes = estimate_page_geometry_bytes(&geometry);
        let entry = CachedGeometry {
            geometry: Arc::clone(&geometry),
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
        geometry
    }

    /// Evicts all cached geometries except the most recent entry matching `keep_page` (if any).
    ///
    /// Returns `(evicted_entries, freed_bytes_estimate)`.
    pub fn on_memory_pressure(&mut self, keep_page: Option<PageCacheKey>) -> (usize, usize) {
        if self.cache.is_empty() {
            return (0, 0);
        }
        let bytes_before = self.estimated_bytes;
        let keep_key = keep_page.and_then(|pk| {
            self.cache
                .iter()
                .find(|(gk, _)| gk.page_key() == pk)
                .map(|(gk, _)| *gk)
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

    /// Evicts all cached geometries cleanly.
    pub fn clear(&mut self) {
        let count = self.cache.len();
        self.cache.clear();
        self.evictions = self.evictions.saturating_add(count as u64);
        self.estimated_bytes = 0;
    }

    /// Returns a consistent snapshot of geometry cache counters and live memory estimate.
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
