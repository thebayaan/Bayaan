//! Page loading, rewayah overlays and layout lookups on MushafReader.

use super::*;
use crate::rewayah_overlays::{
    RendererResolution, RewayahBasmalaOverlay, RewayahDiffOverlay, resolve_renderer_for_rewayah,
};
use bayaan_models::{
    BayaanError, BayaanResult, MushafRenderer, MushafScript, PageLayout, RewayahId, VerseKey,
};
use bayaan_quran::RewayahVerseUnits;
use std::sync::Arc;

impl MushafReader {
    /// Builds a structured [`PageLayout`] for `(script, rewayah, page_number)`.
    pub fn load_page(
        &self,
        script: MushafScript,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<PageLayout> {
        script.validate_page(page_number)?;

        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                validate_single_pair(pair.script, pair.rewayah, script, rewayah)?;
                let raw_lines = {
                    let conn = lock_conn(&pair.layout_conn, "layout")?;
                    query_raw_page_lines(&conn, page_number)?
                };
                let words_conn = lock_conn(&pair.words_conn, "words")?;
                assemble_page_layout(raw_lines, &words_conn, script, rewayah, page_number)
            }
            ReaderBackend::SingleFilePools(pair) => {
                validate_single_pair(pair.script, pair.rewayah, script, rewayah)?;
                let raw_lines = {
                    let layout_conn = pair.layout_pool.checkout()?;
                    query_raw_page_lines(&layout_conn, page_number)?
                };
                let words_conn = pair.words_pool.checkout()?;
                assemble_page_layout(raw_lines, &words_conn, script, rewayah, page_number)
            }
            ReaderBackend::AssetsDir(dir) => {
                // Enforce origin/develop Hafs-only gating & non-Hafs DK fallback:
                // - QcfV2 + non-Hafs -> automatic 604p Digital Khatt Madani fallback.
                // - IndoPak + non-Hafs -> Hafs-only gated to 604p Digital Khatt Madani.
                let effective_script = if rewayah != RewayahId::Hafs
                    && matches!(script, MushafScript::QcfV2 | MushafScript::IndoPak)
                {
                    MushafScript::Madani1421.validate_page(page_number)?;
                    MushafScript::Madani1421
                } else {
                    script
                };

                if uses_qcf_json_layout(effective_script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    let words_conn = resolve_words_db_path(&dir.root, effective_script, rewayah)
                        .or_else(|_| {
                            resolve_words_db_path(&dir.root, MushafScript::Madani1421, rewayah)
                        })
                        .ok()
                        .and_then(|p| dir.checkout_path(&p).ok());
                    return build_page_from_qcf_json(
                        &qcf_data,
                        words_conn.as_deref(),
                        effective_script,
                        rewayah,
                        page_number,
                    );
                }

                let layout_path = resolve_layout_db_path(&dir.root, effective_script)?;
                let words_path = resolve_words_db_path(&dir.root, effective_script, rewayah)?;

                let raw_lines = {
                    let layout_conn = dir.checkout_path(&layout_path)?;
                    query_raw_page_lines(&layout_conn, page_number)?
                };
                let words_conn = dir.checkout_path(&words_path)?;
                assemble_page_layout(
                    raw_lines,
                    &words_conn,
                    effective_script,
                    rewayah,
                    page_number,
                )
            }
        }
    }

    /// Loads a page using one of the 4 canonical `origin/develop` Mushaf renderers
    /// (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`), strictly validated to `1..=604`,
    /// returning BOTH the [`PageLayout`] and exact Hafs-gating / DK-fallback [`RendererResolution`].
    ///
    /// Parity rules (`store/mushafSettingsStore.ts` + `DigitalKhattDataService.ts`):
    /// - `dk_indopak` is strictly 604-page Hafs-only (`digital-khatt-15-lines.db` + Hafs DK words
    ///   rendered with `DigitalKhattIndoPak.otf`). Non-Hafs requests auto-gate to `dk_v2` with
    ///   `resolution.hafs_only_gated == true`.
    /// - `qcf_v2` renders QCF 1440 for Hafs and automatically falls back to 604-page DK Madani
    ///   for non-Hafs (`resolution.uses_dk_fallback == true`).
    pub fn load_page_for_renderer(
        &self,
        renderer: MushafRenderer,
        rewayah: RewayahId,
        page_number: u16,
    ) -> BayaanResult<(PageLayout, RendererResolution)> {
        renderer.validate_page(page_number)?;
        let resolution = resolve_renderer_for_rewayah(renderer, rewayah);
        let layout = self.load_page(resolution.layout_script, rewayah, page_number)?;
        Ok((layout, resolution))
    }

    /// Returns the validated surah-opening Basmala text overlay (`<prefix>-basmala.json`)
    /// for `rewayah` (built-in Hafs overlay when `rewayah == RewayahId::Hafs` or file absent).
    pub fn rewayah_basmala(&self, rewayah: RewayahId) -> Arc<RewayahBasmalaOverlay> {
        match &self.backend {
            ReaderBackend::AssetsDir(dir) => dir.load_rewayah_basmala(rewayah),
            ReaderBackend::SingleFilePools(_) | ReaderBackend::SinglePairConnections(_) => {
                Arc::new(RewayahBasmalaOverlay::hafs_builtin())
            }
        }
    }

    /// Returns the parsed cross-rewayah diff & Silah overlay (`<prefix>-diff.json`)
    /// for `rewayah` (empty overlay for Hafs or synthetic readers without JSON files).
    pub fn rewayah_diff(&self, rewayah: RewayahId) -> Arc<RewayahDiffOverlay> {
        match &self.backend {
            ReaderBackend::AssetsDir(dir) => dir.load_rewayah_diff(rewayah),
            ReaderBackend::SingleFilePools(_) | ReaderBackend::SinglePairConnections(_) => {
                Arc::new(RewayahDiffOverlay::empty(rewayah))
            }
        }
    }

    /// Builds (and caches for `AssetsDir`) authentic [`RewayahVerseUnits`] for `(rewayah, surah)`
    /// by scanning `۝` end-of-ayah markers in the rewayah's Digital Khatt words database.
    pub fn rewayah_verse_units(
        &self,
        rewayah: RewayahId,
        surah: u16,
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if !(1..=114).contains(&surah) {
            return Err(BayaanError::InvalidSurah { surah });
        }
        self.rewayah_verse_units_for_surahs(rewayah, &[surah])
    }

    /// Builds [`RewayahVerseUnits`] covering all specified `surahs` (needed for multi-surah
    /// pages such as pp. 587–604 where a single drag gesture can span across surahs).
    pub fn rewayah_verse_units_for_surahs(
        &self,
        rewayah: RewayahId,
        surahs: &[u16],
    ) -> BayaanResult<Arc<RewayahVerseUnits>> {
        if surahs.is_empty() {
            return Ok(Arc::new(RewayahVerseUnits::build(
                rewayah,
                &[],
                format!("{}:empty", rewayah.canonical_slug()),
            )?));
        }
        for &s in surahs {
            if !(1..=114).contains(&s) {
                return Err(BayaanError::InvalidSurah { surah: s });
            }
        }
        match &self.backend {
            ReaderBackend::AssetsDir(dir) => {
                dir.load_rewayah_verse_units_for_surahs(rewayah, surahs)
            }
            ReaderBackend::SingleFilePools(pair) => {
                let conn = pair.words_pool.checkout()?;
                let slots = query_surah_verse_unit_slots(&conn, surahs)?;
                Ok(Arc::new(RewayahVerseUnits::build(
                    rewayah,
                    &slots,
                    rewayah.canonical_slug(),
                )?))
            }
            ReaderBackend::SinglePairConnections(pair) => {
                let conn = lock_conn(&pair.words_conn, "words")?;
                let slots = query_surah_verse_unit_slots(&conn, surahs)?;
                Ok(Arc::new(RewayahVerseUnits::build(
                    rewayah,
                    &slots,
                    rewayah.canonical_slug(),
                )?))
            }
        }
    }

    /// Reads the `info` metadata for a Mushaf script's layout source.
    pub fn layout_info(&self, script: MushafScript) -> BayaanResult<MushafLayoutInfo> {
        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                validate_single_script(pair.script, script)?;
                let conn = lock_conn(&pair.layout_conn, "layout")?;
                query_layout_info(&conn, script)
            }
            ReaderBackend::SingleFilePools(pair) => {
                validate_single_script(pair.script, script)?;
                let conn = pair.layout_pool.checkout()?;
                query_layout_info(&conn, script)
            }
            ReaderBackend::AssetsDir(dir) => {
                if uses_qcf_json_layout(script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    return Ok(MushafLayoutInfo {
                        name: qcf_data.layout.clone(),
                        number_of_pages: qcf_data.pages.len() as u16,
                        lines_per_page: script.lines_per_page(),
                        font_name: "digitalkhatt".to_owned(),
                    });
                }
                let layout_path = resolve_layout_db_path(&dir.root, script)?;
                let layout_conn = dir.checkout_path(&layout_path)?;
                query_layout_info(&layout_conn, script)
            }
        }
    }

    /// Resolves the 1-based page number containing `verse_key` for `script`.
    pub fn page_for_verse(&self, script: MushafScript, verse_key: VerseKey) -> BayaanResult<u16> {
        verse_key.validate()?;

        match &self.backend {
            ReaderBackend::SinglePairConnections(pair) => {
                validate_single_script(pair.script, script)?;
                let first_word_id = {
                    let conn = lock_conn(&pair.words_conn, "words")?;
                    query_first_word_id_for_verse(&conn, verse_key)?
                };
                let layout_conn = lock_conn(&pair.layout_conn, "layout")?;
                query_page_for_word_id(&layout_conn, first_word_id, verse_key)
            }
            ReaderBackend::SingleFilePools(pair) => {
                validate_single_script(pair.script, script)?;
                let first_word_id = {
                    let conn = pair.words_pool.checkout()?;
                    query_first_word_id_for_verse(&conn, verse_key)?
                };
                let layout_conn = pair.layout_pool.checkout()?;
                query_page_for_word_id(&layout_conn, first_word_id, verse_key)
            }
            ReaderBackend::AssetsDir(dir) => {
                if uses_qcf_json_layout(script)
                    && let Some(qcf_path) = dir.resolve_qcf_pages_path()
                {
                    let qcf_data = dir.load_qcf_pages(&qcf_path)?;
                    let prefix = format!("{}:{}:", verse_key.surah, verse_key.ayah);
                    for page in &qcf_data.pages {
                        for line in &page.l {
                            if let Some(words) = &line.w
                                && words.iter().any(|(_, loc, _)| loc.starts_with(&prefix))
                            {
                                return Ok(page.p);
                            }
                        }
                    }
                    return Err(BayaanError::NotFound {
                        entity: "verse page".to_owned(),
                        key: verse_key.as_key_string(),
                    });
                }

                let words_path = resolve_words_db_path(&dir.root, script, RewayahId::Hafs)?;
                let first_word_id = {
                    let words_conn = dir.checkout_path(&words_path)?;
                    query_first_word_id_for_verse(&words_conn, verse_key)?
                };
                let layout_path = resolve_layout_db_path(&dir.root, script)?;
                let layout_conn = dir.checkout_path(&layout_path)?;
                query_page_for_word_id(&layout_conn, first_word_id, verse_key)
            }
        }
    }
}
