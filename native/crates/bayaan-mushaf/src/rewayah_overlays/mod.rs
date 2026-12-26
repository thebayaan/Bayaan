//! Rewayah identity taxonomy (20 canonical slugs: 8 bundled + 12 taxonomy-only),
//! 4-renderer gating (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2`), Rewayah diff & Silah
//! overlays (`<prefix>-diff.json`), Rewayah Basmala overlays (`<prefix>-basmala.json`),
//! and Rewayah verse-unit drag-selection (`verseUnitDragSelect.ts` 1:1 parity).

mod basmala;
mod diff;
mod renderer;
mod selection;
mod taxonomy;

pub use basmala::{RewayahBasmalaOverlay, is_unnumbered_fatiha_basmala, is_valid_basmala_text};
pub use diff::{PageRewayahDiffs, RewayahDiffOverlay, RewayahSilahSpan, RewayahWordDiffSpan};
pub use renderer::{RendererResolution, resolve_renderer_for_rewayah};
pub use selection::{
    MushafTapHit, VerseUnitSelection, hit_test_detailed, select_verse_units_in_range,
};
pub use taxonomy::{
    REWAYAH_TAXONOMY, RewayahTaxonomyEntry, all_rewayah_taxonomy, resolve_rewayah_taxonomy,
};
