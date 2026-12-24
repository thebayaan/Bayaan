//! Strictly bounded LRU Mushaf page cache eliminating RN #482 OOM by construction.
//!
//! Enforces fixed per-device page ceilings (`LowRam2Gb` = 6, `Standard4Gb` = 12,
//! `Tablet` = 24), a bounded 3-page prefetch window (`[current-1, current, current+1]`),
//! immediate OS memory-pressure eviction keeping only the active page, and exact
//! hit/miss/eviction/byte telemetry.

use std::mem::size_of;
use std::num::NonZeroUsize;
use std::sync::Arc;

use crate::justify::{
    LineGeometry, PageGeometry, PageMetrics, VerseGeometry, VerseHighlightRect, WordBox,
};
use crate::shaper::{
    CharFeatureAssignment, MushafFontRole, OpenTypeFeatureSpan, PositionedGlyph, ShapedLine,
    ShapedPage, ShapedWordRun,
};
use bayaan_models::{
    BayaanError, BayaanResult, MushafLine, MushafScript, MushafWord, PageLayout, RewayahId,
};
use lru::LruCache;
use serde::{Deserialize, Serialize};

/// Device RAM tier determining the maximum number of live Mushaf pages in memory.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum MemoryTier {
    /// 2 GB RAM phones (RN #482 target devices): strict cap of 6 live pages.
    LowRam2Gb,
    /// Standard 4 GB+ smartphones: cap of 12 live pages.
    Standard4Gb,
    /// iPads & Android tablets (including two-page spread mode): cap of 24 live pages.
    Tablet,
}

impl MemoryTier {
    /// Maximum number of cached [`PageLayout`] entries allowed in this tier.
    pub const fn max_pages(self) -> usize {
        match self {
            Self::LowRam2Gb => 6,
            Self::Standard4Gb => 12,
            Self::Tablet => 24,
        }
    }

    /// Selects the appropriate tier from physical device RAM in MiB.
    pub const fn from_ram_mb(ram_mb: u32) -> Self {
        if ram_mb <= 2560 {
            Self::LowRam2Gb
        } else if ram_mb <= 5120 {
            Self::Standard4Gb
        } else {
            Self::Tablet
        }
    }
}

/// Composite cache key uniquely identifying one rendered Mushaf page.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct PageCacheKey {
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub page_number: u16,
}

impl PageCacheKey {
    /// Creates a new composite page cache key.
    pub const fn new(script: MushafScript, rewayah: RewayahId, page_number: u16) -> Self {
        Self {
            script,
            rewayah,
            page_number,
        }
    }
}

/// Live telemetry snapshot for [`BoundedMushafCache`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct CacheStats {
    pub hits: u64,
    pub misses: u64,
    pub evictions: u64,
    pub live_pages: usize,
    pub capacity: usize,
    pub estimated_bytes: usize,
}

/// Computes the bounded prefetch window `[current - 1, current, current + 1]`
/// (strictly <= 3 pages) clamped to `1..=total_pages`.
pub fn prefetch_pages(current_page: u16, total_pages: u16) -> Vec<u16> {
    if total_pages == 0 || current_page == 0 || current_page > total_pages {
        return Vec::new();
    }
    let mut pages = Vec::with_capacity(3);
    if current_page > 1 {
        pages.push(current_page - 1);
    }
    pages.push(current_page);
    if current_page < total_pages {
        pages.push(current_page + 1);
    }
    pages
}

/// Estimates the total resident heap + struct memory footprint (in bytes) of a [`PageLayout`].
pub fn estimate_page_layout_bytes(layout: &PageLayout) -> usize {
    let mut bytes = size_of::<PageLayout>();
    bytes += layout.lines.capacity() * size_of::<MushafLine>();
    for line in &layout.lines {
        bytes += line.words.capacity() * size_of::<MushafWord>();
        for word in &line.words {
            bytes += word.location.capacity();
            bytes += word.text.capacity();
        }
    }
    bytes
}

#[derive(Debug, Clone)]
struct CachedPage {
    layout: Arc<PageLayout>,
    estimated_bytes: usize,
}

/// Strictly bounded LRU cache of [`PageLayout`] objects with deterministic eviction.
pub struct BoundedMushafCache {
    tier: MemoryTier,
    cache: LruCache<PageCacheKey, CachedPage>,
    current_key: Option<PageCacheKey>,
    hits: u64,
    misses: u64,
    evictions: u64,
    estimated_bytes: usize,
}

impl BoundedMushafCache {
    /// Creates a new bounded page cache sized for `tier`.
    pub fn new(tier: MemoryTier) -> Self {
        let cap = NonZeroUsize::new(tier.max_pages()).unwrap_or(NonZeroUsize::MIN);
        Self {
            tier,
            cache: LruCache::new(cap),
            current_key: None,
            hits: 0,
            misses: 0,
            evictions: 0,
            estimated_bytes: 0,
        }
    }

    /// Creates a cache with an explicit non-zero capacity (e.g. for custom tests).
    pub fn with_capacity(max_pages: usize) -> BayaanResult<Self> {
        let cap = NonZeroUsize::new(max_pages).ok_or_else(|| BayaanError::InvalidArgument {
            message: "cache capacity must be >= 1".to_owned(),
        })?;
        let tier = if max_pages <= MemoryTier::LowRam2Gb.max_pages() {
            MemoryTier::LowRam2Gb
        } else if max_pages <= MemoryTier::Standard4Gb.max_pages() {
            MemoryTier::Standard4Gb
        } else {
            MemoryTier::Tablet
        };
        Ok(Self {
            tier,
            cache: LruCache::new(cap),
            current_key: None,
            hits: 0,
            misses: 0,
            evictions: 0,
            estimated_bytes: 0,
        })
    }

    /// Returns the configured device [`MemoryTier`].
    pub const fn tier(&self) -> MemoryTier {
        self.tier
    }

    /// Returns the hard page capacity ceiling.
    pub fn capacity(&self) -> usize {
        self.cache.cap().get()
    }

    /// Returns the currently active page key (retained across [`Self::on_memory_pressure`]).
    pub const fn current_key(&self) -> Option<PageCacheKey> {
        self.current_key
    }

    /// Marks `key` as the active foreground page (retained across memory pressure).
    pub fn set_current_page(&mut self, key: PageCacheKey) {
        self.current_key = Some(key);
        let _ = self.cache.promote(&key);
    }

    /// Looks up a page in the cache, recording hit/miss stats and updating LRU recency.
    pub fn get(&mut self, key: &PageCacheKey) -> Option<Arc<PageLayout>> {
        if let Some(entry) = self.cache.get(key) {
            self.hits = self.hits.saturating_add(1);
            Some(Arc::clone(&entry.layout))
        } else {
            self.misses = self.misses.saturating_add(1);
            None
        }
    }

    /// Checks whether `key` is currently cached without updating recency or hit/miss counters.
    pub fn contains(&self, key: &PageCacheKey) -> bool {
        self.cache.contains(key)
    }

    /// Inserts a page into the cache and sets it as the active foreground page.
    ///
    /// If the cache is already at capacity, the least-recently-used page is evicted
    /// deterministically and accounted for in `stats().evictions` and `estimated_bytes`.
    pub fn insert(&mut self, key: PageCacheKey, layout: PageLayout) -> Arc<PageLayout> {
        self.current_key = Some(key);
        self.insert_internal(key, Arc::new(layout))
    }

    /// Inserts a prefetched neighbor page without changing `current_key`.
    pub fn insert_prefetch(&mut self, key: PageCacheKey, layout: PageLayout) -> Arc<PageLayout> {
        self.insert_internal(key, Arc::new(layout))
    }

    /// Marks `key` as active foreground page and performs an O(1) cache lookup.
    ///
    /// Designed for non-blocking `Mutex<BoundedMushafCache>` callers that acquire the lock,
    /// call `lookup_active`, **drop the lock before executing SQLite I/O**, and then call
    /// [`Self::insert_after_miss`] on a cache miss.
    pub fn lookup_active(&mut self, key: PageCacheKey) -> Option<Arc<PageLayout>> {
        self.current_key = Some(key);
        self.get(&key)
    }

    /// Inserts a page loaded outside the cache mutex after a miss.
    ///
    /// If another concurrent reader already populated `key` while SQLite I/O was in flight,
    /// returns the existing cached `Arc<PageLayout>` (promoting it and updating `current_key`
    /// when `set_current` is `true`) without double-counting evictions.
    pub fn insert_after_miss(
        &mut self,
        key: PageCacheKey,
        layout: PageLayout,
        set_current: bool,
    ) -> Arc<PageLayout> {
        if set_current {
            self.current_key = Some(key);
        }
        if let Some(existing) = self.cache.get(&key) {
            return Arc::clone(&existing.layout);
        }
        self.insert_internal(key, Arc::new(layout))
    }

    /// Computes which keys in the bounded `[current-1, current, current+1]` window are not
    /// currently cached (neighbors first, then `current`), without executing any I/O.
    ///
    /// Callers drop the cache mutex before loading these missing keys from SQLite.
    pub fn missing_in_window(&mut self, current: PageCacheKey) -> BayaanResult<Vec<PageCacheKey>> {
        current.script.validate_page(current.page_number)?;
        self.current_key = Some(current);

        let window = prefetch_pages(current.page_number, current.script.total_pages());
        let mut missing = Vec::with_capacity(window.len());
        for &page_num in &window {
            if page_num == current.page_number {
                continue;
            }
            let neighbor_key = PageCacheKey::new(current.script, current.rewayah, page_num);
            if !self.cache.contains(&neighbor_key) {
                missing.push(neighbor_key);
            }
        }
        if !self.cache.contains(&current) {
            missing.push(current);
        }
        Ok(missing)
    }

    /// Fetches `key` from cache or loads it via `loader`, promoting `key` as current page.
    pub fn get_or_load<F>(&mut self, key: PageCacheKey, loader: F) -> BayaanResult<Arc<PageLayout>>
    where
        F: FnOnce(PageCacheKey) -> BayaanResult<PageLayout>,
    {
        self.current_key = Some(key);
        if let Some(existing) = self.get(&key) {
            return Ok(existing);
        }
        let loaded = loader(key)?;
        Ok(self.insert_internal(key, Arc::new(loaded)))
    }

    /// Ensures the bounded prefetch window `[current-1, current, current+1]` is cached
    /// without exceeding the cache's hard ceiling.
    ///
    /// Returns the number of pages newly loaded from `loader`.
    pub fn prefetch_window<F>(
        &mut self,
        current: PageCacheKey,
        mut loader: F,
    ) -> BayaanResult<usize>
    where
        F: FnMut(PageCacheKey) -> BayaanResult<PageLayout>,
    {
        current.script.validate_page(current.page_number)?;
        self.current_key = Some(current);

        let window = prefetch_pages(current.page_number, current.script.total_pages());
        let mut loaded_count = 0usize;

        // Load neighbors first, then current page last so current page is strictly MRU.
        for &page_num in &window {
            if page_num == current.page_number {
                continue;
            }
            let neighbor_key = PageCacheKey::new(current.script, current.rewayah, page_num);
            if !self.cache.contains(&neighbor_key) {
                let page = loader(neighbor_key)?;
                self.insert_internal(neighbor_key, Arc::new(page));
                loaded_count += 1;
            }
        }

        if !self.cache.contains(&current) {
            let page = loader(current)?;
            self.insert_internal(current, Arc::new(page));
            loaded_count += 1;
        } else {
            let _ = self.cache.promote(&current);
        }

        Ok(loaded_count)
    }

    /// Immediately evicts all cached pages except the active foreground page.
    ///
    /// Called on iOS `didReceiveMemoryWarning` and Android `ComponentCallbacks2.onTrimMemory`.
    /// Returns the number of evicted pages.
    pub fn on_memory_pressure(&mut self) -> usize {
        self.on_memory_pressure_with_freed_bytes().0
    }

    /// Evicts all cached pages except the active foreground page, returning
    /// `(evicted_pages, freed_bytes_estimate, retained_page_key)`.
    pub fn on_memory_pressure_with_freed_bytes(&mut self) -> (usize, usize, Option<PageCacheKey>) {
        if self.cache.is_empty() {
            return (0, 0, self.current_key);
        }

        let bytes_before = self.estimated_bytes;
        let keep_key = self
            .current_key
            .filter(|k| self.cache.contains(k))
            .or_else(|| self.cache.peek_mru().map(|(k, _)| *k));

        let kept = keep_key.and_then(|k| self.cache.pop(&k).map(|entry| (k, entry)));
        let evicted_count = self.cache.len();
        self.cache.clear();
        self.evictions = self.evictions.saturating_add(evicted_count as u64);

        let retained_key = if let Some((k, entry)) = kept {
            self.estimated_bytes = entry.estimated_bytes;
            let _ = self.cache.push(k, entry);
            Some(k)
        } else {
            self.estimated_bytes = 0;
            None
        };

        let freed_bytes = bytes_before.saturating_sub(self.estimated_bytes);
        (evicted_count, freed_bytes, retained_key)
    }

    /// Dynamically switches RAM tier, immediately evicting excess LRU pages if shrinking.
    pub fn set_tier(&mut self, new_tier: MemoryTier) {
        self.tier = new_tier;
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

    /// Evicts all pages from the cache cleanly (e.g. when switching script/rewayah or closing reader).
    pub fn clear(&mut self) {
        let count = self.cache.len();
        self.cache.clear();
        self.evictions = self.evictions.saturating_add(count as u64);
        self.estimated_bytes = 0;
        self.current_key = None;
    }

    /// Returns a consistent snapshot of cache counters and live memory estimate.
    pub fn stats(&self) -> CacheStats {
        CacheStats {
            hits: self.hits,
            misses: self.misses,
            evictions: self.evictions,
            live_pages: self.cache.len(),
            capacity: self.cache.cap().get(),
            estimated_bytes: self.estimated_bytes,
        }
    }

    fn insert_internal(&mut self, key: PageCacheKey, layout: Arc<PageLayout>) -> Arc<PageLayout> {
        let entry_bytes = estimate_page_layout_bytes(&layout);
        let entry = CachedPage {
            layout: Arc::clone(&layout),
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
        layout
    }
}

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

#[cfg(test)]
mod tests {
    use super::*;
    use bayaan_models::{MushafLineType, VerseKey};

    fn make_synthetic_page(script: MushafScript, rewayah: RewayahId, page: u16) -> PageLayout {
        let mut lines = Vec::with_capacity(15);
        for ln in 1..=15u8 {
            let mut words = Vec::with_capacity(9);
            for w in 1..=9u16 {
                let id = u32::from(page) * 200 + u32::from(ln) * 10 + u32::from(w);
                words.push(MushafWord {
                    id,
                    location: format!("2:{}:{}", (page % 280) + 1, w),
                    verse_key: VerseKey {
                        surah: 2,
                        ayah: (page % 280) + 1,
                    },
                    position: w,
                    text: "ٱلْمُفْلِحُونَ".to_owned(),
                    is_ayah_end: w == 9,
                    page_number: page,
                    line_number: ln,
                });
            }
            lines.push(MushafLine {
                page_number: page,
                line_number: ln,
                line_type: MushafLineType::Ayah,
                is_centered: false,
                surah_number: None,
                first_word_id: words.first().map(|w| w.id),
                last_word_id: words.last().map(|w| w.id),
                words,
            });
        }
        PageLayout {
            page_number: page,
            script,
            rewayah,
            juz_number: Some(((page - 1) / 20 + 1).min(30) as u8),
            hizb_number: Some(((page - 1) / 10 + 1).min(60) as u8),
            lines,
        }
    }

    #[test]
    fn memory_tier_caps_and_ram_detection() {
        assert_eq!(MemoryTier::LowRam2Gb.max_pages(), 6);
        assert_eq!(MemoryTier::Standard4Gb.max_pages(), 12);
        assert_eq!(MemoryTier::Tablet.max_pages(), 24);

        assert_eq!(MemoryTier::from_ram_mb(2048), MemoryTier::LowRam2Gb);
        assert_eq!(MemoryTier::from_ram_mb(4096), MemoryTier::Standard4Gb);
        assert_eq!(MemoryTier::from_ram_mb(8192), MemoryTier::Tablet);
        assert!(BoundedMushafCache::with_capacity(0).is_err());
    }

    #[test]
    fn prefetch_window_strictly_bounded_to_three_pages() {
        assert_eq!(prefetch_pages(1, 604), vec![1, 2]);
        assert_eq!(prefetch_pages(2, 604), vec![1, 2, 3]);
        assert_eq!(prefetch_pages(300, 604), vec![299, 300, 301]);
        assert_eq!(prefetch_pages(604, 604), vec![603, 604]);
        assert_eq!(prefetch_pages(1, 1), vec![1]);
        assert!(prefetch_pages(0, 604).is_empty());
        assert!(prefetch_pages(605, 604).is_empty());
        assert!(prefetch_pages(1, 0).is_empty());
    }

    #[test]
    fn memory_pressure_retains_only_current_page_and_resets_bytes() {
        let mut cache = BoundedMushafCache::new(MemoryTier::LowRam2Gb);
        for p in 1..=6u16 {
            let key = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, p);
            cache.insert(
                key,
                make_synthetic_page(MushafScript::Madani1421, RewayahId::Hafs, p),
            );
        }
        let active_key = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 3);
        cache.set_current_page(active_key);
        let bytes_before = cache.stats().estimated_bytes;
        assert_eq!(cache.stats().live_pages, 6);

        let evicted = cache.on_memory_pressure();
        assert_eq!(evicted, 5);
        let stats = cache.stats();
        assert_eq!(stats.live_pages, 1);
        assert_eq!(stats.evictions, 5);
        assert!(stats.estimated_bytes > 0 && stats.estimated_bytes < bytes_before / 3);

        // Active foreground page must still be a cache hit.
        assert!(cache.get(&active_key).is_some());
        assert_eq!(cache.stats().hits, 1);
        // Other pages must be evicted (misses).
        let evicted_key = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 1);
        assert!(cache.get(&evicted_key).is_none());
        assert_eq!(cache.stats().misses, 1);
    }

    #[test]
    fn stress_test_1000_page_turns_proves_bounded_live_pages_and_memory() {
        // Test all 3 device tiers across 1,000 simulated page turns (RN #482 proof).
        for tier in [
            MemoryTier::LowRam2Gb,
            MemoryTier::Standard4Gb,
            MemoryTier::Tablet,
        ] {
            let mut cache = BoundedMushafCache::new(tier);
            let cap = tier.max_pages();
            let single_page_bytes = estimate_page_layout_bytes(&make_synthetic_page(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                1,
            ));
            // Allow generous 25% slack for slight string capacity variation, still strictly O(cap).
            let max_allowed_bytes = single_page_bytes * cap + (single_page_bytes / 4) * cap;

            let mut peak_live_pages = 0usize;
            let mut peak_bytes = 0usize;
            let mut current_page = 1u16;

            for turn in 0..1000u32 {
                // Mix sequential reading, backward flipping, and large Juz jumps.
                current_page = match turn % 10 {
                    0..=6 => (current_page % 604) + 1,
                    7 => {
                        if current_page > 1 {
                            current_page - 1
                        } else {
                            604
                        }
                    }
                    _ => (((turn * 37) % 604) + 1) as u16,
                };

                let key =
                    PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, current_page);
                let loaded_page = cache
                    .get_or_load(key, |k| {
                        Ok(make_synthetic_page(k.script, k.rewayah, k.page_number))
                    })
                    .expect("get_or_load succeeds");
                assert_eq!(loaded_page.page_number, current_page);

                cache
                    .prefetch_window(key, |k| {
                        Ok(make_synthetic_page(k.script, k.rewayah, k.page_number))
                    })
                    .expect("prefetch_window succeeds");

                let stats = cache.stats();
                assert!(
                    stats.live_pages <= cap,
                    "turn {turn} ({tier:?}): live_pages {} exceeded cap {cap}",
                    stats.live_pages
                );
                assert!(
                    stats.estimated_bytes <= max_allowed_bytes,
                    "turn {turn} ({tier:?}): estimated_bytes {} exceeded ceiling {max_allowed_bytes}",
                    stats.estimated_bytes
                );

                peak_live_pages = peak_live_pages.max(stats.live_pages);
                peak_bytes = peak_bytes.max(stats.estimated_bytes);

                // Trigger simulated OS memory warning every 250 turns.
                if turn > 0 && turn % 250 == 0 {
                    cache.on_memory_pressure();
                    let after_pressure = cache.stats();
                    assert_eq!(after_pressure.live_pages, 1);
                    assert!(cache.contains(&key));
                }
            }

            let final_stats = cache.stats();
            assert_eq!(peak_live_pages, cap);
            assert!(peak_bytes <= max_allowed_bytes);
            assert!(final_stats.live_pages <= cap);
            assert!(
                final_stats.hits > 500,
                "sequential turns should benefit from prefetch hits"
            );
            assert!(
                final_stats.evictions > 500,
                "LRU must have evicted pages continuously"
            );
        }
    }

    #[test]
    fn tier_resize_clear_and_script_rewayah_key_isolation() {
        let mut cache = BoundedMushafCache::new(MemoryTier::Standard4Gb);
        for p in 1..=10u16 {
            let k = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, p);
            cache.insert(
                k,
                make_synthetic_page(MushafScript::Madani1421, RewayahId::Hafs, p),
            );
        }
        assert_eq!(cache.stats().live_pages, 10);

        // Prefetch insert must NOT steal current_key.
        let current = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 10);
        let neighbor = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Hafs, 11);
        cache.insert_prefetch(
            neighbor,
            make_synthetic_page(MushafScript::Madani1421, RewayahId::Hafs, 11),
        );
        assert_eq!(cache.current_key(), Some(current));

        // Shrinking from Standard4Gb (12) -> LowRam2Gb (6) evicts excess LRU pages immediately.
        cache.set_tier(MemoryTier::LowRam2Gb);
        assert_eq!(cache.capacity(), 6);
        assert_eq!(cache.stats().live_pages, 6);
        assert_eq!(cache.stats().evictions, 5);

        // Distinct (script, rewayah) keys on same page number do not collide.
        let warsh_p1 = PageCacheKey::new(MushafScript::Madani1421, RewayahId::Warsh, 1);
        let indopak_p1 = PageCacheKey::new(MushafScript::IndoPak, RewayahId::Hafs, 1);
        cache.insert(
            warsh_p1,
            make_synthetic_page(MushafScript::Madani1421, RewayahId::Warsh, 1),
        );
        cache.insert(
            indopak_p1,
            make_synthetic_page(MushafScript::IndoPak, RewayahId::Hafs, 1),
        );
        assert_eq!(
            cache.get(&warsh_p1).expect("warsh p1").rewayah,
            RewayahId::Warsh
        );
        assert_eq!(
            cache.get(&indopak_p1).expect("indopak p1").script,
            MushafScript::IndoPak
        );

        cache.clear();
        assert_eq!(cache.stats().live_pages, 0);
        assert_eq!(cache.stats().estimated_bytes, 0);
        assert_eq!(cache.current_key(), None);
    }
}
