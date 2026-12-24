//! Bounded LRU cache of derived rewayah verse-unit indices.

use bayaan_models::RewayahId;
use bayaan_quran::RewayahVerseUnits;
use lru::LruCache;
use std::num::NonZeroUsize;
use std::sync::Arc;

/// Default maximum number of `(RewayahId, surah)` verse-unit indices retained in LRU memory.
pub const REWAYAH_UNITS_CACHE_CAPACITY: usize = 32;

/// Strictly bounded LRU cache of derived [`RewayahVerseUnits`] keyed by `(RewayahId, surah)`.
///
/// Prevents unbounded memory growth across multi-rewayah / multi-surah sessions and supports
/// clean eviction under OS memory pressure.
pub struct BoundedRewayahUnitsCache {
    cache: LruCache<(RewayahId, u16), Arc<RewayahVerseUnits>>,
}

impl Default for BoundedRewayahUnitsCache {
    fn default() -> Self {
        Self::new(REWAYAH_UNITS_CACHE_CAPACITY)
    }
}

impl BoundedRewayahUnitsCache {
    pub fn new(capacity: usize) -> Self {
        let cap = NonZeroUsize::new(capacity.max(1)).unwrap_or(NonZeroUsize::MIN);
        Self {
            cache: LruCache::new(cap),
        }
    }

    pub fn get(&mut self, key: &(RewayahId, u16)) -> Option<Arc<RewayahVerseUnits>> {
        self.cache.get(key).cloned()
    }

    pub fn insert(
        &mut self,
        key: (RewayahId, u16),
        units: Arc<RewayahVerseUnits>,
    ) -> Arc<RewayahVerseUnits> {
        self.cache.put(key, Arc::clone(&units));
        units
    }

    pub fn len(&self) -> usize {
        self.cache.len()
    }

    pub fn capacity(&self) -> usize {
        self.cache.cap().get()
    }

    pub fn is_empty(&self) -> bool {
        self.cache.is_empty()
    }

    pub fn clear(&mut self) -> usize {
        let count = self.cache.len();
        self.cache.clear();
        count
    }
}
