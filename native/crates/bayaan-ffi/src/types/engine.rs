//! Engine configuration, asset report, cancellation and memory reports.

use std::path::PathBuf;
use std::sync::Arc;
use std::sync::atomic::{AtomicBool, Ordering};

use bayaan_db::WordStudyPaths;
use bayaan_models::{DownloadSpec, LanguageCode};
use bayaan_mushaf::{CacheStats, MemoryTier, MushafEvictionReport};

/// Device RAM tier controlling the strict live-page ceiling of Rust's bounded
/// Mushaf LRU cache (`LowRam2Gb = 6`, `Standard4Gb = 12`, `Tablet = 24`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiMemoryTier {
    /// 2 GB RAM devices: hard cap of 6 live Mushaf pages.
    LowRam2Gb,
    /// Standard 4 GB+ smartphones: hard cap of 12 live Mushaf pages.
    #[default]
    Standard4Gb,
    /// Tablets / two-page spreads: hard cap of 24 live Mushaf pages.
    Tablet,
}

impl From<FfiMemoryTier> for MemoryTier {
    fn from(value: FfiMemoryTier) -> Self {
        match value {
            FfiMemoryTier::LowRam2Gb => Self::LowRam2Gb,
            FfiMemoryTier::Standard4Gb => Self::Standard4Gb,
            FfiMemoryTier::Tablet => Self::Tablet,
        }
    }
}

impl From<MemoryTier> for FfiMemoryTier {
    fn from(value: MemoryTier) -> Self {
        match value {
            MemoryTier::LowRam2Gb => Self::LowRam2Gb,
            MemoryTier::Standard4Gb => Self::Standard4Gb,
            MemoryTier::Tablet => Self::Tablet,
        }
    }
}

/// Configuration passed to [`crate::BayaanEngine::new`].
///
/// Every asset path is optional so clients can boot cleanly in minimal environments,
/// staged downloads, or unit tests, opening only the databases present on disk.
/// When `user_db_path` is `None`, an in-memory SQLite `UserDb` is opened automatically.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct BayaanEngineConfig {
    /// Directory containing Mushaf databases & JSON layouts (e.g. `assets-linked/mushaf`).
    pub mushaf_dir: Option<String>,
    /// Root locales directory containing `<lang>/<ns>.json` bundles.
    pub locales_dir: Option<String>,
    /// Path to `quran-search-v1.db`.
    pub search_db_path: Option<String>,
    /// Optional companion verse-text database for enriched search snippets.
    pub search_text_db_path: Option<String>,
    /// Path to `irab-v2.db`.
    pub irab_db_path: Option<String>,
    /// Directory scanned for optional word-study DBs (`gharib-v1.db`, `rasm-v1.db`,
    /// `matching-ayah.db`, `mutashabihat.db`, `ayah-themes.db`).
    pub word_study_dir: Option<String>,
    /// Explicit override path to `gharib-v1.db`.
    pub gharib_db_path: Option<String>,
    /// Explicit override path to `rasm-v1.db`.
    pub rasm_db_path: Option<String>,
    /// Explicit override path to `matching-ayah.db`.
    pub matching_ayah_db_path: Option<String>,
    /// Explicit override path to `mutashabihat.db`.
    pub mutashabihat_db_path: Option<String>,
    /// Explicit override path to `ayah-themes.db`.
    pub themes_db_path: Option<String>,
    /// Path to bundled `wbw-en.db`.
    pub wbw_base_db_path: Option<String>,
    /// Writable directory storing per-language WBW cache overlays (`wbw-cache-<lang>.db`).
    pub wbw_overlay_dir: Option<String>,
    /// Path to `timestamps.db`.
    pub timestamps_db_path: Option<String>,
    /// Path to persistent WAL-mode `UserDb` SQLite file (in-memory if `None`).
    pub user_db_path: Option<String>,
    /// Initial active UI language.
    pub initial_language: LanguageCode,
    /// RAM tier governing the Mushaf LRU cache ceiling.
    pub memory_tier: FfiMemoryTier,
}

impl Default for BayaanEngineConfig {
    fn default() -> Self {
        Self {
            mushaf_dir: None,
            locales_dir: None,
            search_db_path: None,
            search_text_db_path: None,
            irab_db_path: None,
            word_study_dir: None,
            gharib_db_path: None,
            rasm_db_path: None,
            matching_ayah_db_path: None,
            mutashabihat_db_path: None,
            themes_db_path: None,
            wbw_base_db_path: None,
            wbw_overlay_dir: None,
            timestamps_db_path: None,
            user_db_path: None,
            initial_language: LanguageCode::En,
            memory_tier: FfiMemoryTier::Standard4Gb,
        }
    }
}

impl BayaanEngineConfig {
    /// Resolves effective [`WordStudyPaths`] combining `word_study_dir` auto-discovery
    /// with any explicitly supplied per-database overrides.
    pub(crate) fn resolved_word_study_paths(&self) -> Option<WordStudyPaths> {
        let mut paths = self
            .word_study_dir
            .as_deref()
            .map(WordStudyPaths::from_dir)
            .unwrap_or_default();

        if let Some(p) = &self.gharib_db_path {
            paths.gharib = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.rasm_db_path {
            paths.rasm = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.matching_ayah_db_path {
            paths.matching_ayah = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.mutashabihat_db_path {
            paths.mutashabihat = Some(PathBuf::from(p));
        }
        if let Some(p) = &self.themes_db_path {
            paths.ayah_themes = Some(PathBuf::from(p));
        }

        let any_present = paths.gharib.is_some()
            || paths.rasm.is_some()
            || paths.matching_ayah.is_some()
            || paths.mutashabihat.is_some()
            || paths.ayah_themes.is_some();

        any_present.then_some(paths)
    }
}

/// Live telemetry snapshot for Rust's bounded Mushaf LRU cache.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiCacheStats {
    pub hits: u64,
    pub misses: u64,
    pub evictions: u64,
    pub live_pages: u32,
    pub capacity: u32,
    pub estimated_bytes: u64,
}

impl From<CacheStats> for FfiCacheStats {
    fn from(stats: CacheStats) -> Self {
        Self {
            hits: stats.hits,
            misses: stats.misses,
            evictions: stats.evictions,
            live_pages: stats.live_pages.min(u32::MAX as usize) as u32,
            capacity: stats.capacity.min(u32::MAX as usize) as u32,
            estimated_bytes: stats.estimated_bytes as u64,
        }
    }
}

/// Diagnostic summary returned by `BayaanEngine::reload_assets_dir`, `hydrate_background`,
/// and `asset_status`.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiAssetLoadReport {
    pub mushaf_loaded: bool,
    pub fonts_loaded_count: u32,
    pub qpc_tajweed_loaded: bool,
    pub locales_loaded: bool,
    pub search_loaded: bool,
    pub irab_loaded: bool,
    pub word_study_loaded: bool,
    pub wbw_loaded: bool,
    pub timestamps_loaded: bool,
    pub adhkar_loaded: bool,
    pub adhkar_count: u32,
    pub reciters_loaded: bool,
    pub reciters_count: u32,
    pub bundled_translations_imported: u32,
    pub bundled_tafaseer_imported: u32,
}

/// Cooperative atomic cancellation token shared across Swift/Kotlin and Rust background tasks.
#[derive(uniffi::Object)]
pub struct FfiCancellationToken {
    cancelled: AtomicBool,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync + 'static>() {}
    assert_send_sync::<FfiCancellationToken>();
};

impl FfiCancellationToken {
    pub(crate) fn atomic_flag(&self) -> &AtomicBool {
        &self.cancelled
    }
}

#[uniffi::export]
impl FfiCancellationToken {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Arc::new(Self {
            cancelled: AtomicBool::new(false),
        })
    }

    pub fn cancel(&self) {
        self.cancelled.store(true, Ordering::Release);
    }

    pub fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::Acquire)
    }
}

/// Detailed telemetry returned by `BayaanEngine::on_memory_pressure`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiMemoryEvictionReport {
    pub evicted_pages: u32,
    pub evicted_geometries: u32,
    pub evicted_idle_connections: u32,
    pub evicted_rewayah_units: u32,
    pub freed_bytes_estimate: u64,
}

impl FfiMemoryEvictionReport {
    pub(crate) fn from_parts(
        mushaf: MushafEvictionReport,
        evicted_rn_connections: usize,
        evicted_rewayah_units: usize,
        extra_freed_bytes: usize,
    ) -> Self {
        let clamp = |v: usize| v.min(u32::MAX as usize) as u32;
        Self {
            evicted_pages: clamp(mushaf.evicted_pages),
            evicted_geometries: clamp(mushaf.evicted_geometries),
            evicted_idle_connections: clamp(
                mushaf
                    .evicted_idle_connections
                    .saturating_add(evicted_rn_connections),
            ),
            evicted_rewayah_units: clamp(evicted_rewayah_units),
            freed_bytes_estimate: (mushaf.freed_bytes_estimate as u64)
                .saturating_add(extra_freed_bytes as u64),
        }
    }
}

/// Filesystem paths supplied by the native platform for Rust storage usage inspection (`IR-AND-002`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStoragePaths {
    pub documents_dir: String,
    pub caches_dir: Option<String>,
    pub sqlite_dir: Option<String>,
    /// Optional explicit read-only bundled assets directory (e.g., Android `<filesDir>/bayaan_data/`).
    /// Always excluded from `other_bytes` and cache/orphan sweeps alongside `<documents_dir>/bayaan_data/`.
    #[uniffi(default = None)]
    pub bundled_assets_dir: Option<String>,
}

/// Categorized on-disk storage usage breakdown computed in pure Rust.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiStorageBreakdown {
    pub total_bytes: u64,
    pub qcf_fonts_bytes: u64,
    pub qcf_fonts_count: u32,
    pub tilawa_models_bytes: u64,
    pub surah_audio_bytes: u64,
    pub surah_audio_count: u32,
    pub uploads_bytes: u64,
    pub uploads_count: u32,
    pub databases_bytes: u64,
    pub caches_bytes: u64,
    pub other_bytes: u64,
}

impl From<bayaan_content::DiskStorageBreakdown> for FfiStorageBreakdown {
    fn from(b: bayaan_content::DiskStorageBreakdown) -> Self {
        Self {
            total_bytes: b.total_bytes,
            qcf_fonts_bytes: b.qcf_fonts_bytes,
            qcf_fonts_count: b.qcf_fonts_count,
            tilawa_models_bytes: b.tilawa_models_bytes,
            surah_audio_bytes: b.surah_audio_bytes,
            surah_audio_count: b.surah_audio_count,
            uploads_bytes: b.uploads_bytes,
            uploads_count: b.uploads_count,
            databases_bytes: b.databases_bytes,
            caches_bytes: b.caches_bytes,
            other_bytes: b.other_bytes,
        }
    }
}

/// Tilawa `'v1'` + `secondLook` asset manifest (`FFI_SPEC.md` §3.4).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTilawaAssetManifest {
    pub v1_model: DownloadSpec,
    pub v1_reference: DownloadSpec,
    pub second_look_model: DownloadSpec,
    pub bundled_alternatives_relpath: String,
    pub bundled_v1_constants_relpath: String,
    pub bundled_follower_constants_relpath: String,
    pub legacy_v0_cleanup_relpaths: Vec<String>,
}
