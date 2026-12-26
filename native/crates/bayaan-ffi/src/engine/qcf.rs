//! QCF 1440 page layout and the per-page font manager.

use std::path::Path;
use std::sync::Arc;

use bayaan_content::{
    QcfFontCacheVariant, commit_staged_qcf_font, is_qcf_page_ready_on_disk,
    plan_legacy_qcf_cleanup, plan_qcf_font_download,
    qcf_font_path_for_page as content_qcf_font_path_for_page, sweep_legacy_qcf_fonts,
};
use bayaan_models::{BayaanError, DownloadPlan};
use bayaan_mushaf::{
    QcfLayoutCacheKey, QcfPagesIndex, hit_test_qcf_placed_lines, layout_qcf_page_from_ttf_bytes,
    layout_qcf_page_from_ttf_file,
};

use crate::mushaf_native_ffi::{
    FfiQcfCacheStats, FfiQcfLegacyCleanupPlan, FfiQcfLegacyCleanupReport, FfiQcfPage,
    FfiQcfPlacedLine, FfiQcfTypefaceInsertResult, FfiQcfWordHit,
};

use super::{BayaanEngine, lock_state, read_lock, write_lock};

#[uniffi::export]
impl BayaanEngine {
    // ── QCF 1440 Pure-Rust Engine & Off-Main-Thread Em Layout ───────────────

    /// Loads `qcf-pages.json` from an explicit path into the Rust QCF index.
    pub fn load_qcf_pages_json_file(&self, path: String) -> Result<u32, BayaanError> {
        let index = QcfPagesIndex::from_file(&path)?;
        let count = index.page_count() as u32;
        *write_lock(&self.qcf_pages, "qcf_pages")? = Some(index);
        Ok(count)
    }

    /// Returns a parsed QCF 1440 page model (`1..=604`) from the Rust QCF index.
    pub fn qcf_get_page(&self, page_number: u16) -> Option<FfiQcfPage> {
        let _ = self.ensure_qcf_pages();
        read_lock(&self.qcf_pages, "qcf_pages")
            .ok()?
            .as_ref()?
            .page(page_number)
            .map(Into::into)
    }

    /// Returns the number of lines on a QCF 1440 page.
    pub fn qcf_line_count(&self, page_number: u16) -> u8 {
        let _ = self.ensure_qcf_pages();
        read_lock(&self.qcf_pages, "qcf_pages")
            .ok()
            .and_then(|g| g.as_ref().map(|idx| idx.line_count(page_number)))
            .unwrap_or(if page_number <= 2 { 8 } else { 15 })
    }

    /// Computes complete QCF 1440 line & word X placements off the main thread directly from
    /// Rust's `qcf_pages` index + optional per-page TTF font bytes via a SINGLE `ttf-parser`
    /// `hmtx` pass (`QCFPageLayout.ts` 1:1), caching the placed layout in a 24-entry LRU for
    /// O(1) `hit_test_qcf_page` and eliminating `FfiQcfPage` round-trips inside `UIView.draw(_:)`.
    #[allow(clippy::too_many_arguments)]
    pub fn layout_qcf_page_by_number(
        &self,
        page_number: u16,
        font_ttf_bytes: Option<Vec<u8>>,
        content_width: f32,
        content_height: f32,
        content_margin_left: f32,
        padding_top: f32,
        base_line_height: f32,
        center_opening_pages: bool,
    ) -> Result<Vec<FfiQcfPlacedLine>, BayaanError> {
        if page_number == 0 || page_number > 604 {
            return Err(BayaanError::InvalidPage {
                page: page_number,
                max_page: 604,
            });
        }
        self.ensure_qcf_pages()?;

        let page_model = {
            let guard = read_lock(&self.qcf_pages, "qcf_pages")?;
            let index = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "qcf-pages.json".to_owned(),
            })?;
            index
                .page(page_number)
                .cloned()
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "qcf_page".to_owned(),
                    key: page_number.to_string(),
                })?
        };

        let has_font = font_ttf_bytes.as_ref().is_some_and(|b| !b.is_empty());
        let cached = Arc::new(layout_qcf_page_from_ttf_bytes(
            &page_model,
            font_ttf_bytes.as_deref(),
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
        )?);

        let cache_key = QcfLayoutCacheKey::new(
            page_number,
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
            has_font,
        );
        if let Ok(mut cache) = self.qcf_layout_cache.lock() {
            let _ = cache.insert(cache_key, Arc::clone(&cached));
        }

        Ok(cached.lines.iter().cloned().map(Into::into).collect())
    }

    /// Computes complete QCF 1440 line & word X placements off the main thread directly from an
    /// on-disk `Documents/qcf-fonts/p{page}-v4.ttf` path via `ttf-parser` `hmtx` advances
    /// (with O(1) 24-page LRU lookup & caching so `UIView.draw(_:)` never round-trips glyphs).
    #[allow(clippy::too_many_arguments)]
    pub fn layout_qcf_page_from_font_file(
        &self,
        page_number: u16,
        font_path: Option<String>,
        content_width: f32,
        content_height: f32,
        content_margin_left: f32,
        padding_top: f32,
        base_line_height: f32,
        center_opening_pages: bool,
    ) -> Result<Vec<FfiQcfPlacedLine>, BayaanError> {
        if page_number == 0 || page_number > 604 {
            return Err(BayaanError::InvalidPage {
                page: page_number,
                max_page: 604,
            });
        }

        let path_ref = font_path
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(Path::new);
        let has_font = path_ref.is_some();
        let cache_key = QcfLayoutCacheKey::new(
            page_number,
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
            has_font,
        );

        // Phase 1: O(1) layout cache lookup (dropped before any file/JSON I/O).
        if let Ok(mut cache) = self.qcf_layout_cache.lock()
            && let Some(hit) = cache.get(&cache_key)
        {
            return Ok(hit.lines.iter().cloned().map(Into::into).collect());
        }

        // Phase 2: Load page model & parse TTF outside layout cache mutex.
        self.ensure_qcf_pages()?;
        let page_model = {
            let guard = read_lock(&self.qcf_pages, "qcf_pages")?;
            let index = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
                name: "qcf-pages.json".to_owned(),
            })?;
            index
                .page(page_number)
                .cloned()
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "qcf_page".to_owned(),
                    key: page_number.to_string(),
                })?
        };

        let cached = Arc::new(layout_qcf_page_from_ttf_file(
            &page_model,
            path_ref,
            content_width,
            content_height,
            content_margin_left,
            padding_top,
            base_line_height,
            center_opening_pages,
        )?);

        // Phase 3: Insert into bounded 24-entry LRU for O(1) subsequent renders & hit-tests.
        if let Ok(mut cache) = self.qcf_layout_cache.lock() {
            let _ = cache.insert(cache_key, Arc::clone(&cached));
        }

        Ok(cached.lines.iter().cloned().map(Into::into).collect())
    }

    /// O(1) cached QCF 1440 tap hit-test (`QCFPageLayout.ts::qcfWordAt` 1:1) against the most
    /// recently computed placed layout for `page_number`.
    pub fn hit_test_qcf_page(
        &self,
        page_number: u16,
        x: f32,
        y: f32,
    ) -> Result<Option<FfiQcfWordHit>, BayaanError> {
        if page_number == 0 || page_number > 604 {
            return Err(BayaanError::InvalidPage {
                page: page_number,
                max_page: 604,
            });
        }
        let cached = {
            let cache = lock_state(&self.qcf_layout_cache, "qcf_layout_cache")?;
            cache.latest_for_page(page_number)
        };
        let Some(layout) = cached else {
            return Ok(None);
        };
        Ok(hit_test_qcf_placed_lines(&layout.page, &layout.lines, x, y).map(Into::into))
    }

    // ── QCF V4 Font Manager (`Documents/qcf-fonts/p{page}-v4.ttf` + 24-Typeface LRU) ──

    /// Returns `true` if `Documents/qcf-fonts/p{page}-v4.ttf` is ready on disk.
    pub fn is_qcf_page_ready(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<bool, BayaanError> {
        is_qcf_page_ready_on_disk(Path::new(&documents_dir), page_number)
    }

    /// Returns the exact local cache path `{documents_dir}/qcf-fonts/p{page}-v4.ttf`
    /// (`origin/develop` `QCFFontLoader.ts:169` parity).
    pub fn qcf_font_path_for_page(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<String, BayaanError> {
        let path = content_qcf_font_path_for_page(Path::new(&documents_dir), page_number)?;
        Ok(path.to_string_lossy().into_owned())
    }

    /// Plans a single-page QCF V4 font download (`https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p{page}.ttf`
    /// -> `.part` staging -> atomic rename to `{documents_dir}/qcf-fonts/p{page}-v4.ttf`).
    pub fn plan_qcf_page_download(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<DownloadPlan, BayaanError> {
        plan_qcf_font_download(Path::new(&documents_dir), page_number)
    }

    /// Validates the staged `.part` file's sfnt header and atomically renames it to
    /// `{documents_dir}/qcf-fonts/p{page}-v4.ttf`.
    pub fn qcf_commit_staged_font(
        &self,
        documents_dir: String,
        page_number: u16,
    ) -> Result<String, BayaanError> {
        let final_path = commit_staged_qcf_font(Path::new(&documents_dir), page_number)?;
        Ok(final_path.to_string_lossy().into_owned())
    }

    /// Records a native QCF typeface load in Rust's 24-typeface LRU across `v4` / `v4-dark` / `v4-mono`,
    /// returning the evicted `(page, variant)` key (if any) so Swift/Kotlin can release that CGFont/Typeface.
    pub fn qcf_record_typeface_loaded(
        &self,
        page_number: u16,
        variant: String,
        byte_size: u64,
    ) -> Result<FfiQcfTypefaceInsertResult, BayaanError> {
        let parsed_variant = QcfFontCacheVariant::parse(&variant);
        let evicted =
            self.qcf_fonts
                .record_typeface_loaded(page_number, parsed_variant, byte_size)?;
        let stats = self.qcf_fonts.cache_stats(None)?;
        Ok(FfiQcfTypefaceInsertResult {
            evicted_page: evicted.map(|k| k.page_number),
            evicted_variant: evicted.map(|k| k.variant.as_str().to_owned()),
            live_count: stats.loaded_typefaces.min(u32::MAX as usize) as u32,
            capacity: stats.capacity.min(u32::MAX as usize) as u32,
        })
    }

    /// Returns live QCF V4 font cache telemetry across disk and the 24-typeface memory LRU.
    pub fn qcf_cache_stats(&self, documents_dir: String) -> Result<FfiQcfCacheStats, BayaanError> {
        Ok(self
            .qcf_fonts
            .cache_stats(Some(Path::new(&documents_dir)))?
            .into())
    }

    /// Scans `{documents_dir}/qcf-fonts/` for legacy `QCF2\d{3}\.ttf(\.download)?` files and stale `.part`s.
    pub fn qcf_plan_legacy_cleanup(&self, documents_dir: String) -> FfiQcfLegacyCleanupPlan {
        plan_legacy_qcf_cleanup(Path::new(&documents_dir)).into()
    }

    /// Removes legacy `QCF2\d{3}\.ttf(\.download)?` files and stale `.part` staging files while
    /// preserving valid `p{page}-v4.ttf` fonts.
    pub fn qcf_sweep_legacy_fonts(
        &self,
        documents_dir: String,
    ) -> Result<FfiQcfLegacyCleanupReport, BayaanError> {
        Ok(sweep_legacy_qcf_fonts(Path::new(&documents_dir))?.into())
    }
}
