//! Real Hisnul Muslim, Quranic Duas, and 99 Names of Allah Adhkar engine.
//!
//! Matches production Bayaan's exact schema (`data/adhkar.json` v5/v6 and
//! `AdhkarDatabaseService.ts`):
//! - All **29 super-categories** (13 `Main` + 16 `Other`) with exact bilingual
//!   titles, colors, bento grid column/height metadata, and subcategory mappings.
//! - Explicit ordered `super_category_dhikr_ids` lists (`morning-adhkar`,
//!   `evening-adhkar`) and `super_category_audio_overrides` (evening audio files).
//! - Full category title shortener matching `Bayaan/utils/adhkarUtils.ts`.
//! - Unicode/Arabic-diacritics-aware search across super-categories, categories,
//!   and dhikr items (Arabic, transliteration, translation, virtue/reference).
//! - [`bayaan_db::UserDb`] integration for daily Tasbih counts & streaks
//!   (including `<super_id>:<dhikr_id>` scoped keys per `dhikrCountKey.ts`).

use std::collections::HashMap;

use bayaan_models::AdhkarCategory;

mod arabic_text;
mod assets;
mod audio;
mod load;
mod models;
mod periods;
mod queries;
mod quran;
mod search;
mod seeds;
mod session;
mod tasbih;
mod titles;
mod translation;

pub use arabic_text::*;
pub use assets::*;
pub use models::*;
pub use periods::*;
pub use quran::*;
use seeds::SUPER_CATEGORY_SEEDS;
pub use session::*;
pub use tasbih::*;
pub use titles::*;
pub use translation::*;

// ── Adhkar Engine ───────────────────────────────────────────────────────────

/// Thread-safe, zero-I/O-after-load Adhkar catalog and search engine.
#[derive(Debug, Clone)]
pub struct AdhkarEngine {
    meta: AdhkarCatalogMeta,
    source_sha256: Option<String>,
    super_categories: Vec<AdhkarSuperCategory>,
    super_index: HashMap<String, usize>,
    categories: Vec<AdhkarCategory>,
    category_index: HashMap<String, usize>,
    adhkar: Vec<DhikrEntry>,
    dhikr_index: HashMap<String, usize>,
    by_category: HashMap<String, Vec<usize>>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<AdhkarEngine>();
};
