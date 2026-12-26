//! Real Reciters, Rewayat, and Audio URL Catalog Engine for Bayaan 4.0.
//!
//! Parses both Bayaan's bundled `reciters-fallback.json` (224 reciters) and live
//! paginated `/v1/reciters` API responses, normalizes all 21 Qira'at rewayat via
//! `rewayat-slugs.json` + canonical Qira'at metadata, filters by rewayah / style /
//! surah / favorites / collections / timestamps, and builds authoritative streaming,
//! verse-by-verse, word-by-word, timestamps CDN, and artwork URLs.

use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};

use bayaan_db::search::{
    ReciterSearchDoc, ReciterSearchIndex, ReciterSearchRewayah, UnifiedCatalogHit,
    UnifiedCatalogSearch,
};
use bayaan_models::{
    BayaanError, BayaanResult, LocalTimeContext, RecitationStyle, Reciter, ReciterRewayah,
    RewayahId, VerseKey,
};
use bayaan_quran::normalize::catalog_to_search_key;
use serde::{Deserialize, Deserializer, Serialize};

use crate::catalog_data::{RECITER_EN_KEY_TO_AR, RECITER_NAMES_AR};

mod browse;
mod identity;
mod parsing;
mod playback;
mod rewayat;
mod types;
mod urls;

use browse::reciter_to_search_doc;
pub use browse::sort_reciters_by_name;
use identity::normalize_alnum;
pub use identity::{
    RECITER_MERGES, ReciterMerge, canonical_reciter_id, canonical_reciter_slug,
    fold_merged_reciters, reciter_arabic_name_by_id, reciter_arabic_name_for, reciter_display_name,
    remap_merged_reciter_json, remap_merged_reciter_json_with, remap_merged_reciter_value,
    remap_merged_reciter_value_with,
};
use parsing::normalize_rewayah_slug;
pub use playback::{
    BUILT_IN_DEFAULT_RECITER_ID, SEARCH_FEATURED_RECITER_NAMES, SituationalSurahPrompt,
    best_rewayah_for_surahs, situational_surah_for_time, sort_rewayat_for_profile,
    surah_of_the_day,
};
pub use rewayat::{
    ALL_CANONICAL_REWAYAH_SLUGS, AvailableRewayatChip, CANONICAL_REWAYAT_REGISTRY,
    CanonicalRewayahInfo, QIRAAT_TEACHERS, QiraatTeacherInfo, ResolvedRewayatTeacherStudent,
    qiraat_person_label, qiraat_teachers, resolve_rewayah_id_from_name, resolve_rewayat_entry,
    resolve_rewayat_input, resolve_rewayat_teacher_student,
};
pub use types::{
    BrowseRecitersFilter, CatalogReciter, CatalogRewayahStream, ReciterArtwork,
    ReciterBrowseSortMode, ReciterCollectionKind, ReciterFilter, ReciterSortOrder,
    RewayahCatalogSummary, VerseAudioSource,
};
use urls::normalize_https_url;
pub use urls::{
    BAYAAN_API_BASE_URL, BAYAAN_CAR_SURAH_ARTWORK_BASE, BAYAAN_TIMESTAMPS_CDN_BASE,
    QURANCDN_WBW_AUDIO_BASE, TIMESTAMP_DATA_VERSION, audio_file_cache_version,
    build_surah_audio_url, car_surah_artwork_url, format_reciter_asset_slug,
    offline_surah_filename, timestamps_cdn_url, verse_audio_url, wbw_word_audio_url,
};

// ── Reciter Catalog Engine ──────────────────────────────────────────────────

/// Thread-safe, indexed catalog of Quran reciters, rewayat streams, and audio URL builders.
#[derive(Debug, Clone)]
pub struct ReciterCatalog {
    reciters: Vec<CatalogReciter>,
    id_index: HashMap<String, usize>,
    slug_index: HashMap<String, usize>,
    rewayat_index: HashMap<String, (usize, usize)>,
    rewayah_slug_map: HashMap<String, String>,
    unified_search: UnifiedCatalogSearch,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<ReciterCatalog>();
};

impl ReciterCatalog {
    // ── Queries ─────────────────────────────────────────────────────────────

    /// Returns all reciters in catalog order.
    pub fn all(&self) -> &[CatalogReciter] {
        &self.reciters
    }

    /// Returns the total number of reciters in the catalog.
    pub fn len(&self) -> usize {
        self.reciters.len()
    }

    /// Returns `true` if the catalog has zero reciters.
    pub fn is_empty(&self) -> bool {
        self.reciters.is_empty()
    }

    /// Looks up a reciter by ID (transparently resolving merged IDs via [`canonical_reciter_id`]).
    pub fn get(&self, reciter_id: &str) -> Option<&CatalogReciter> {
        let canonical = canonical_reciter_id(reciter_id);
        self.id_index
            .get(canonical)
            .or_else(|| self.id_index.get(reciter_id))
            .map(|&i| &self.reciters[i])
    }

    /// Looks up a reciter by URL slug (e.g. `"abdulbasit-abdulsamad"`), resolving merged slugs.
    pub fn get_by_slug(&self, slug: &str) -> Option<&CatalogReciter> {
        let normalized = format_reciter_asset_slug(slug);
        let canonical = canonical_reciter_slug(&normalized);
        self.slug_index
            .get(canonical)
            .or_else(|| self.slug_index.get(&normalized))
            .map(|&i| &self.reciters[i])
    }

    /// Looks up a `(CatalogReciter, CatalogRewayahStream)` pair by `rewayat_id`.
    pub fn find_rewayat(
        &self,
        rewayat_id: &str,
    ) -> Option<(&CatalogReciter, &CatalogRewayahStream)> {
        let &(r_idx, rw_idx) = self.rewayat_index.get(rewayat_id)?;
        let reciter = &self.reciters[r_idx];
        let rw = &reciter.rewayat[rw_idx];
        Some((reciter, rw))
    }
}
