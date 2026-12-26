//! The `MushafEngine` facade: its state, construction and accessors.

use std::path::Path;
use std::sync::{Arc, Mutex};

use bayaan_models::{BayaanError, BayaanResult};

use crate::{
    BoundedGeometryCache, BoundedMushafCache, BoundedShapedPageCache, FontRegistry, MemoryTier,
    MushafFont, MushafFontRole, MushafReader, TajweedEngine,
};

mod content;
mod layout;
mod lookups;
mod memory;
mod reading;
mod shaping;
#[cfg(test)]
mod tests;

pub use lookups::{rewayah_words_db, validate_mushaf_page};
pub use memory::MushafEvictionReport;

/// Canonical normalized viewport width used by [`MushafEngine::hit_test_normalized`].
const NORMALIZED_VIEWPORT_WIDTH: f32 = 1000.0;
/// Canonical normalized viewport height used by [`MushafEngine::hit_test_normalized`].
const NORMALIZED_VIEWPORT_HEIGHT: f32 = 1500.0;

/// High-level Mushaf facade uniting pooled [`MushafReader`], non-blocking
/// `Mutex<BoundedMushafCache>`, bounded `Mutex<BoundedGeometryCache>` (O(1) hit-testing),
/// pure-Rust [`FontRegistry`] OpenType shaping, and [`TajweedEngine`].
///
/// All read, layout, hit-test, shaping, decoration, Tajweed, prefetch, and memory-pressure
/// operations take `&self` so callers (such as `bayaan-ffi`) can hold `RwLock::read` across
/// concurrent Mushaf renders and taps. Cache mutexes are acquired strictly for O(1) memory
/// lookups/inserts and are ALWAYS dropped before any SQLite I/O or layout computation.
pub struct MushafEngine {
    reader: MushafReader,
    cache: Mutex<BoundedMushafCache>,
    geometry_cache: Mutex<BoundedGeometryCache>,
    shaped_cache: Mutex<BoundedShapedPageCache>,
    fonts: FontRegistry,
    tajweed: TajweedEngine,
}

impl MushafEngine {
    /// Opens a Mushaf engine from an assets directory (e.g. `assets-linked/mushaf`)
    /// with bounded page and geometry LRU caches sized to `tier`.
    ///
    /// Fonts remain unloaded until [`Self::load_fonts_from_assets_dir`] or
    /// [`Self::open_assets_dir_with_fonts`] is called; shaping gracefully falls
    /// back to unshaped text runs until font files are loaded.
    pub fn open_assets_dir(mushaf_dir: impl AsRef<Path>, tier: MemoryTier) -> BayaanResult<Self> {
        Self::open_assets_dir_with_qcf_pages(mushaf_dir, None, tier)
    }

    /// Opens a Mushaf engine from `mushaf_dir` with an optional explicit path to `qcf-pages.json`
    /// (for staged `bayaan_data/data/qcf-pages.json` layouts).
    pub fn open_assets_dir_with_qcf_pages(
        mushaf_dir: impl AsRef<Path>,
        qcf_pages_path: Option<&Path>,
        tier: MemoryTier,
    ) -> BayaanResult<Self> {
        let reader = MushafReader::open_assets_dir_with_qcf_pages(mushaf_dir, qcf_pages_path)?;
        Ok(Self {
            reader,
            cache: Mutex::new(BoundedMushafCache::new(tier)),
            geometry_cache: Mutex::new(BoundedGeometryCache::new(tier)),
            shaped_cache: Mutex::new(BoundedShapedPageCache::new(tier)),
            fonts: FontRegistry::new(),
            tajweed: TajweedEngine::new_algorithmic(),
        })
    }

    /// Opens a Mushaf engine from `mushaf_dir` and eagerly loads all available
    /// Digital Khatt / IndoPak / Surah header fonts found in that directory.
    pub fn open_assets_dir_with_fonts(
        mushaf_dir: impl AsRef<Path>,
        tier: MemoryTier,
    ) -> BayaanResult<Self> {
        let dir = mushaf_dir.as_ref();
        let mut engine = Self::open_assets_dir(dir, tier)?;
        let _ = engine.fonts.load_from_assets_dir(dir);
        if let Some(grandparent) = dir.parent().and_then(Path::parent) {
            let sibling_fonts = grandparent.join("fonts");
            if sibling_fonts.is_dir() {
                let _ = engine.fonts.load_from_assets_dir(&sibling_fonts);
            }
        }
        Ok(engine)
    }

    /// Creates an engine from an already-constructed reader and RAM tier.
    pub fn new(reader: MushafReader, tier: MemoryTier) -> Self {
        Self {
            reader,
            cache: Mutex::new(BoundedMushafCache::new(tier)),
            geometry_cache: Mutex::new(BoundedGeometryCache::new(tier)),
            shaped_cache: Mutex::new(BoundedShapedPageCache::new(tier)),
            fonts: FontRegistry::new(),
            tajweed: TajweedEngine::new_algorithmic(),
        }
    }

    /// Loads all recognized Mushaf fonts found under `mushaf_dir`, returning the count loaded.
    pub fn load_fonts_from_assets_dir(&mut self, mushaf_dir: impl AsRef<Path>) -> usize {
        let loaded = self.fonts.load_from_assets_dir(mushaf_dir);
        if loaded > 0
            && let Ok(mut scache) = self.shaped_cache.lock()
        {
            scache.clear();
        }
        loaded
    }

    /// Loads a specific font file from disk into `role`.
    pub fn load_font_file(
        &mut self,
        role: MushafFontRole,
        path: impl AsRef<Path>,
    ) -> BayaanResult<Arc<MushafFont>> {
        let font = self.fonts.load_role_from_file(role, path)?;
        if let Ok(mut scache) = self.shaped_cache.lock() {
            scache.clear();
        }
        Ok(font)
    }

    /// Loads Bayaan's `QPC Hafs Tajweed 2.json` for exact QPC-aligned Tajweed spans.
    pub fn load_qpc_tajweed_file(&mut self, path: impl AsRef<Path>) -> BayaanResult<()> {
        self.tajweed = TajweedEngine::from_qpc_json_file(path)?;
        Ok(())
    }
}

impl MushafEngine {
    /// Exposes the underlying [`MushafReader`].
    pub const fn reader(&self) -> &MushafReader {
        &self.reader
    }

    /// Exposes the loaded [`FontRegistry`].
    pub const fn fonts(&self) -> &FontRegistry {
        &self.fonts
    }

    /// Exposes the [`FontRegistry`] mutably (clearing cached shaped pages since font availability may change).
    pub fn fonts_mut(&mut self) -> &mut FontRegistry {
        if let Ok(mut scache) = self.shaped_cache.lock() {
            scache.clear();
        }
        &mut self.fonts
    }

    /// Exposes the configured [`TajweedEngine`].
    pub const fn tajweed(&self) -> &TajweedEngine {
        &self.tajweed
    }

    /// Exposes the [`TajweedEngine`] mutably.
    pub fn tajweed_mut(&mut self) -> &mut TajweedEngine {
        &mut self.tajweed
    }

    fn lock_cache(&self) -> BayaanResult<std::sync::MutexGuard<'_, BoundedMushafCache>> {
        self.cache.lock().map_err(|_| BayaanError::DatabaseError {
            message: "mushaf page cache mutex poisoned".to_owned(),
        })
    }

    fn lock_geometry_cache(&self) -> BayaanResult<std::sync::MutexGuard<'_, BoundedGeometryCache>> {
        self.geometry_cache
            .lock()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf geometry cache mutex poisoned".to_owned(),
            })
    }

    fn lock_shaped_cache(&self) -> BayaanResult<std::sync::MutexGuard<'_, BoundedShapedPageCache>> {
        self.shaped_cache
            .lock()
            .map_err(|_| BayaanError::DatabaseError {
                message: "mushaf shaped page cache mutex poisoned".to_owned(),
            })
    }
}
