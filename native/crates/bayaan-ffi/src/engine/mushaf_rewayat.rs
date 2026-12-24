//! Renderers, the rewayah taxonomy, reading differences, basmala, palettes and drag selection.

use std::collections::HashMap;
use std::sync::Arc;

use bayaan_models::{
    BayaanError, MushafLineType, MushafRenderer, MushafScript, RewayahId,
    all_verse_highlight_colors,
};
use bayaan_mushaf::{
    ALLAH_NAME_HIGHLIGHT_OPTIONS, AllahNameColor, PageMetrics, TajweedConfig, all_rewayah_taxonomy,
    allah_name_color_hex, digital_khatt_metrics, find_allah_name_spans,
    resolve_renderer_for_rewayah, resolve_rewayah_taxonomy,
};
use bayaan_quran::is_tajweed_allowed_for_rewayah;

use crate::mushaf_types::{
    FfiAllahNameHighlightOption, FfiAllahNameSpan, FfiLineAllahNameSpans, FfiMushafTapHit,
    FfiPageRewayahDiffs, FfiRendererPageBundle, FfiRendererResolution, FfiRendererShapedPageBundle,
    FfiRewayahTaxonomyEntry, FfiShapedPage, FfiVerseHighlightColorSpec, FfiVerseUnitSelection,
    convert_tajweed_spans,
};
use crate::types::FfiCancellationToken;

use super::{BayaanEngine, NORMALIZED_VIEWPORT_WIDTH, check_cancelled, read_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Resolves exact rendering, font family, page count (`604`), and Hafs-only gating metadata
    /// for one of the 4 `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`).
    pub fn resolve_mushaf_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
    ) -> FfiRendererResolution {
        resolve_renderer_for_rewayah(renderer, rewayah).into()
    }

    /// Returns the complete 20-rewayah taxonomy (8 bundled + 12 taxonomy-only) matching
    /// `origin/develop` `services/rewayah/RewayahIdentity.ts`.
    pub fn rewayah_taxonomy(&self) -> Vec<FfiRewayahTaxonomyEntry> {
        all_rewayah_taxonomy().iter().map(Into::into).collect()
    }

    /// Resolves any canonical slug or legacy/registry alias into its [`FfiRewayahTaxonomyEntry`].
    pub fn resolve_rewayah_slug(&self, input: String) -> Option<FfiRewayahTaxonomyEntry> {
        resolve_rewayah_taxonomy(&input).map(Into::into)
    }

    /// Loads a page through one of the 4 canonical `origin/develop` renderers (all strictly
    /// 604 pages), returning BOTH the [`PageLayout`] and exact gating/fallback metadata.
    pub fn load_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
    ) -> Result<FfiRendererPageBundle, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let (layout, resolution) = engine.get_page_for_renderer(renderer, rewayah, page_number)?;
        Ok(FfiRendererPageBundle {
            layout: (*layout).clone(),
            resolution: resolution.into(),
        })
    }

    /// Loads and shapes a page for one of the 4 canonical `origin/develop` renderers (`dk_v1`,
    /// `dk_v2`, `dk_indopak`, `qcf_v2`), automatically binding `DigitalKhattIndoPak` for Hafs
    /// `dk_indopak`, auto-gating non-Hafs `dk_indopak` -> `dk_v2`, applying Hafs-only Tajweed
    /// gating, honoring explicit `font_size_px` & cooperative cancellation, zeroing double-counted
    /// horizontal padding, and substituting authentic rewayah Basmala spellings (`RwLock::read`).
    #[allow(clippy::too_many_arguments)]
    #[uniffi::method(default(font_size_px = None, cancel = None))]
    pub fn shape_mushaf_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        dark_mode: bool,
        tajweed_enabled: bool,
        font_size_px: Option<f32>,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiRendererShapedPageBundle, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_mushaf()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let safe_w = if viewport_width.is_finite() && viewport_width > 0.0 {
            viewport_width
        } else {
            NORMALIZED_VIEWPORT_WIDTH
        };
        let safe_h = if viewport_height.is_finite() && viewport_height > 0.0 {
            viewport_height
        } else {
            safe_w * 1.55
        };
        let mut metrics = digital_khatt_metrics(safe_w, safe_h);
        // Zero out internal padding so Rust shapes 1:1 edge-to-edge across the caller's
        // inner line width (`safe_w`) instead of double-subtracting horizontal margins.
        metrics.padding_horizontal = 0.0;
        metrics.padding_top = 0.0;
        metrics.padding_bottom = 0.0;
        if let Some(fs) = font_size_px
            && fs.is_finite()
            && fs > 0.0
        {
            metrics.font_size = fs;
            metrics.min_word_gap = (fs * 0.08).max(1.5);
            metrics.preferred_word_gap = (fs * 0.16).max(3.0);
        }
        let (shaped, resolution) = engine.shape_page_for_renderer_arc(
            renderer,
            rewayah,
            page_number,
            safe_w,
            safe_h,
            &metrics,
        )?;
        check_cancelled(&cancel)?;
        let tajweed_by_line = if tajweed_enabled && is_tajweed_allowed_for_rewayah(rewayah) {
            let cfg = TajweedConfig::for_theme(dark_mode);
            engine
                .page_tajweed_spans(resolution.layout_script, rewayah, page_number, &cfg)?
                .into_iter()
                .map(|(line_num, spans)| (line_num, convert_tajweed_spans(spans)))
                .collect()
        } else {
            HashMap::new()
        };
        Ok(FfiRendererShapedPageBundle {
            page: FfiShapedPage::from_shaped(&shaped, &tajweed_by_line),
            resolution: resolution.into(),
        })
    }

    /// Computes page-level cross-rewayah whole-word diff background spans (`#FF6B35` @ 30%)
    /// and foreground Silah (`#8A4FFF`) spans from `<prefix>-diff.json` (always empty for Hafs).
    pub fn get_page_rewayah_diffs(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> Result<FfiPageRewayahDiffs, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        Ok(engine
            .page_rewayah_diffs(script, rewayah, page_number)?
            .into())
    }

    /// Returns the authentic Digital Khatt surah-opening Basmala text for `(rewayah, surah)`
    /// from `<prefix>-basmala.json` (e.g. Susi surah 14/15 `بِّسْمِ`, Hafs default otherwise).
    pub fn get_rewayah_basmala_text(
        &self,
        rewayah: RewayahId,
        surah: Option<u16>,
    ) -> Result<String, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        Ok(engine.rewayah_basmala_text(rewayah, surah))
    }

    /// Returns the 4 canonical Allah/Rabb highlight color options (Gold, Emerald, Crimson, Indigo).
    pub fn allah_name_highlight_options(&self) -> Vec<FfiAllahNameHighlightOption> {
        ALLAH_NAME_HIGHLIGHT_OPTIONS
            .iter()
            .map(Into::into)
            .collect()
    }

    /// Returns all 5 verse highlight colors (Yellow, Green, Blue, Orange, Purple) plus
    /// Bookmark Teal (`#40BEBE`, `0x5740_BEBE`).
    pub fn verse_highlight_palette(&self) -> Vec<FfiVerseHighlightColorSpec> {
        all_verse_highlight_colors()
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Computes per-line Allah/Rabb name spans paired with the resolved light/dark hex color
    /// for `color_key` (`"gold"` | `"emerald"` | `"blue"` | `"rose"`). The spans of a basmallah
    /// line index the text of [`Self::get_rewayah_basmala_text`] for the surah it opens.
    pub fn get_page_allah_name_spans_colored(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page: u16,
        color_key: String,
        dark_mode: bool,
    ) -> Result<Vec<FfiLineAllahNameSpans>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let color = match color_key.trim().to_ascii_lowercase().as_str() {
            "emerald" | "green" => AllahNameColor::Emerald,
            "blue" | "indigo" => AllahNameColor::Blue,
            "rose" | "crimson" | "red" => AllahNameColor::Rose,
            _ => AllahNameColor::Gold,
        };
        let color_hex = allah_name_color_hex(color, dark_mode).to_owned();
        let layout = engine.get_page(script, rewayah, page)?;
        let mut out = Vec::new();
        for line in &layout.lines {
            // A basmallah line holds no words: the shaper draws the rewayah's basmala there.
            let line_text = if line.line_type == MushafLineType::Basmallah {
                engine.rewayah_basmala_text(rewayah, line.surah_number)
            } else {
                line.words
                    .iter()
                    .map(|w| w.text.as_str())
                    .collect::<Vec<_>>()
                    .join(" ")
            };
            let spans: Vec<FfiAllahNameSpan> = find_allah_name_spans(&line_text)
                .into_iter()
                .map(Into::into)
                .collect();
            if !spans.is_empty() {
                out.push(FfiLineAllahNameSpans {
                    line_number: line.line_number,
                    color_hex: color_hex.clone(),
                    spans,
                });
            }
        }
        Ok(out)
    }

    /// O(1)-cached detailed tap hit-test returning BOTH exact word + line character index
    /// AND rewayah verse-unit key (`None` with `is_unnumbered_fatiha_basmala = true` on `1:0`).
    #[allow(clippy::too_many_arguments)]
    pub fn hit_test_detailed(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        x: f32,
        y: f32,
    ) -> Result<Option<FfiMushafTapHit>, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        Ok(engine
            .hit_test_detailed(
                script,
                rewayah,
                page_number,
                viewport_width,
                viewport_height,
                &metrics,
                x,
                y,
            )?
            .map(Into::into))
    }

    /// Computes forward-only rewayah verse-unit drag selection across `page_number` between
    /// `start_word_id` and `current_word_id` (`verseUnitDragSelect.ts` 1:1 parity).
    ///
    /// Explicitly returns an EMPTY selection with `is_unnumbered_fatiha_basmala = true` on `1:0`.
    pub fn select_verse_units_in_range(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        start_word_id: u32,
        current_word_id: Option<u32>,
    ) -> Result<FfiVerseUnitSelection, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        Ok(engine
            .select_verse_units_in_range(
                script,
                rewayah,
                page_number,
                start_word_id,
                current_word_id,
            )?
            .into())
    }

    /// Combines O(1)-cached tap hit-testing at `(start_x, start_y)` and `(current_x, current_y)`
    /// with forward-only rewayah verse-unit drag selection (`verseUnitDragSelect.ts` 1:1).
    #[allow(clippy::too_many_arguments)]
    pub fn select_verse_units_by_points(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
        viewport_width: f32,
        viewport_height: f32,
        start_x: f32,
        start_y: f32,
        current_x: f32,
        current_y: f32,
    ) -> Result<FfiVerseUnitSelection, BayaanError> {
        self.ensure_mushaf()?;
        let guard = read_lock(&self.mushaf, "mushaf")?;
        let engine = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "mushaf".to_owned(),
        })?;
        let metrics = PageMetrics::for_viewport(viewport_width, viewport_height);
        Ok(engine
            .select_verse_units_by_points(
                script,
                rewayah,
                page_number,
                viewport_width,
                viewport_height,
                &metrics,
                start_x,
                start_y,
                current_x,
                current_y,
            )?
            .into())
    }
}
