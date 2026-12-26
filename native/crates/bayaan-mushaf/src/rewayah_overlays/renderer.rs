//! 4-renderer gating resolver (`mushafSettingsStore.ts` parity).

use bayaan_models::{MushafRenderer, MushafScript, RewayahId};
use bayaan_quran::{is_tajweed_allowed_for_rewayah, rewayah_counts_fatihah_basmala};
use serde::{Deserialize, Serialize};

// ============================================================================
// 2. 4-Renderer Gating Resolver (`mushafSettingsStore.ts` 1:1 Parity)
// ============================================================================

/// Complete gating & rendering resolution for a `(MushafRenderer, RewayahId)` pair.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RendererResolution {
    pub requested_renderer: MushafRenderer,
    pub effective_renderer: MushafRenderer,
    pub rewayah: RewayahId,
    /// Always `604` across all 4 `origin/develop` renderers (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`).
    pub total_pages: u16,
    /// False only for `(DkIndopak, non-Hafs)`.
    pub is_compatible: bool,
    /// True when `dk_indopak` was requested for a non-Hafs rewayah and auto-gated to `dk_v2`.
    pub hafs_only_gated: bool,
    /// True iff QCF 1440 `COLR`/`CPAL` glyphs are drawn (`QcfV2` + `Hafs`).
    pub uses_qcf_glyphs: bool,
    /// True iff `qcf_v2` automatically draws Digital Khatt Madani fallback for a non-Hafs rewayah.
    pub uses_dk_fallback: bool,
    /// Active Digital Khatt font family (`"DigitalKhattV1"` | `"DigitalKhattV2"` | `"DigitalKhattIndoPak"`).
    pub dk_font_family: String,
    /// Effective 604-page [`MushafScript`] for layout & words queries.
    pub layout_script: MushafScript,
    /// True iff 20-rule Tajweed coloring is permitted (strictly Hafs-only).
    pub tajweed_allowed: bool,
    /// True iff the rewayah counts al-Fatihah's Basmala (`1:1`) as a numbered verse.
    pub counts_fatihah_basmala: bool,
    /// Machine-readable reason when gated/fallback applies (`"dk_indopak_hafs_only"`, `"qcf_non_hafs_dk_fallback"`).
    pub fallback_reason: Option<String>,
}

/// Resolves exact rendering, font family, page count (`604`), and Hafs-only gating metadata
/// for `(renderer, rewayah)` matching `origin/develop` `store/mushafSettingsStore.ts:42-90`.
pub fn resolve_renderer_for_rewayah(
    renderer: MushafRenderer,
    rewayah: RewayahId,
) -> RendererResolution {
    let is_compatible = renderer.is_compatible_with_rewayah(rewayah);
    let effective_renderer = renderer.effective_for_rewayah(rewayah);
    let hafs_only_gated = !is_compatible;
    let uses_qcf_glyphs = effective_renderer.uses_qcf_glyphs(rewayah);
    let uses_dk_fallback = effective_renderer.uses_dk_fallback(rewayah);
    let dk_font_family = effective_renderer.dk_font_family(rewayah).to_owned();
    let layout_script = effective_renderer.layout_script(rewayah);
    let tajweed_allowed = is_tajweed_allowed_for_rewayah(rewayah);
    let counts_fatihah_basmala = rewayah_counts_fatihah_basmala(rewayah);
    let fallback_reason = if hafs_only_gated {
        Some("dk_indopak_hafs_only".to_owned())
    } else if uses_dk_fallback {
        Some("qcf_non_hafs_dk_fallback".to_owned())
    } else {
        None
    };

    RendererResolution {
        requested_renderer: renderer,
        effective_renderer,
        rewayah,
        total_pages: MushafRenderer::TOTAL_PAGES,
        is_compatible,
        hafs_only_gated,
        uses_qcf_glyphs,
        uses_dk_fallback,
        dk_font_family,
        layout_script,
        tajweed_allowed,
        counts_fatihah_basmala,
        fallback_reason,
    }
}
