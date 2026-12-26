//! Strictly bounded LRU Mushaf page cache eliminating RN #482 OOM by construction.
//!
//! Enforces fixed per-device page ceilings (`LowRam2Gb` = 6, `Standard4Gb` = 12,
//! `Tablet` = 24), a bounded 3-page prefetch window (`[current-1, current, current+1]`),
//! immediate OS memory-pressure eviction keeping only the active page, and exact
//! hit/miss/eviction/byte telemetry.

use bayaan_models::{MushafScript, RewayahId};
use serde::{Deserialize, Serialize};

#[cfg(doc)]
use bayaan_models::PageLayout;

mod geometry;
mod page;
mod shaped;
#[cfg(test)]
mod tests;

pub use geometry::{
    BoundedGeometryCache, GeometryCacheKey, GeometryCacheStats, estimate_page_geometry_bytes,
};
pub use page::{BoundedMushafCache, estimate_page_layout_bytes};
pub use shaped::{BoundedShapedPageCache, ShapedPageCacheKey, estimate_shaped_page_bytes};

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
