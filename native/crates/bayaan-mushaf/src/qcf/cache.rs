//! Bounded LRU cache of QCF page layouts.

use std::num::NonZeroUsize;
use std::sync::Arc;

use lru::LruCache;

use super::{CachedQcfPageLayout, QCF_LAYOUT_CACHE_CAPACITY};

/// Cache key for [`BoundedQcfLayoutCache`], quantized to `0.1pt` so minor float noise hits O(1).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct QcfLayoutCacheKey {
    pub page_number: u16,
    pub width_tenths: i32,
    pub height_tenths: i32,
    pub margin_left_tenths: i32,
    pub padding_top_tenths: i32,
    pub base_line_height_tenths: i32,
    pub center_opening_pages: bool,
    pub has_font_metrics: bool,
}

impl QcfLayoutCacheKey {
    #[allow(clippy::too_many_arguments)]
    pub fn new(
        page_number: u16,
        content_width: f32,
        content_height: f32,
        content_margin_left: f32,
        padding_top: f32,
        base_line_height: f32,
        center_opening_pages: bool,
        has_font_metrics: bool,
    ) -> Self {
        Self {
            page_number,
            width_tenths: (content_width * 10.0).round() as i32,
            height_tenths: (content_height * 10.0).round() as i32,
            margin_left_tenths: (content_margin_left * 10.0).round() as i32,
            padding_top_tenths: (padding_top * 10.0).round() as i32,
            base_line_height_tenths: (base_line_height * 10.0).round() as i32,
            center_opening_pages,
            has_font_metrics,
        }
    }
}

/// Bounded 24-entry LRU cache of placed QCF layouts enabling O(1) QCF tap hit-testing
/// and zero redundant `ttf-parser` passes during scroll/drag gestures.
pub struct BoundedQcfLayoutCache {
    cache: LruCache<QcfLayoutCacheKey, Arc<CachedQcfPageLayout>>,
}

impl Default for BoundedQcfLayoutCache {
    fn default() -> Self {
        Self::new(QCF_LAYOUT_CACHE_CAPACITY)
    }
}

impl BoundedQcfLayoutCache {
    pub fn new(capacity: usize) -> Self {
        let cap = NonZeroUsize::new(capacity.max(1)).unwrap_or(NonZeroUsize::MIN);
        Self {
            cache: LruCache::new(cap),
        }
    }

    pub fn get(&mut self, key: &QcfLayoutCacheKey) -> Option<Arc<CachedQcfPageLayout>> {
        self.cache.get(key).cloned()
    }

    /// Returns the most recently cached layout for `page_number` (used by O(1) `hit_test_qcf_page`
    /// when Swift/Kotlin passes page coordinates directly without re-passing all geometry params).
    pub fn latest_for_page(&self, page_number: u16) -> Option<Arc<CachedQcfPageLayout>> {
        self.cache
            .iter()
            .find(|(k, _)| k.page_number == page_number)
            .map(|(_, v)| Arc::clone(v))
    }

    pub fn insert(
        &mut self,
        key: QcfLayoutCacheKey,
        layout: Arc<CachedQcfPageLayout>,
    ) -> Arc<CachedQcfPageLayout> {
        self.cache.put(key, Arc::clone(&layout));
        layout
    }

    pub fn len(&self) -> usize {
        self.cache.len()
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
