//! The bounded page-layout LRU cache.

use super::*;
use bayaan_models::{BayaanError, BayaanResult, MushafLine, MushafWord, PageLayout};
use lru::LruCache;
use std::mem::size_of;
use std::num::NonZeroUsize;
use std::sync::Arc;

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
