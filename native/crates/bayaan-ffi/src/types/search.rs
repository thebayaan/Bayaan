//! Search results and recent searches.

use bayaan_db::{
    QuranSearchOutcome, QuranTextMatchKind, QuranTextSearchResult, RecentSearchItem,
    RecentSearchItemKind, SearchHistoryEntry, UnifiedCatalogHit,
};
use bayaan_models::SearchHit;

use crate::mushaf_native_ffi::{FfiQuranRoot, FfiRootSearchHits};

use super::clamp_u32;

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiQuranTextMatchKind {
    Phrase,
    AllWords,
}

impl From<QuranTextMatchKind> for FfiQuranTextMatchKind {
    fn from(k: QuranTextMatchKind) -> Self {
        match k {
            QuranTextMatchKind::Phrase => Self::Phrase,
            QuranTextMatchKind::AllWords => Self::AllWords,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiQuranTextSearchResult {
    pub kind: FfiQuranTextMatchKind,
    pub hits: Vec<SearchHit>,
    pub ayah_count: u32,
    pub occurrence_count: u32,
}

impl From<QuranTextSearchResult> for FfiQuranTextSearchResult {
    fn from(r: QuranTextSearchResult) -> Self {
        Self {
            kind: r.kind.into(),
            hits: r.hits,
            ayah_count: clamp_u32(r.ayah_count),
            occurrence_count: clamp_u32(r.occurrence_count),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiQuranSearchOutcome {
    None,
    Text {
        result: FfiQuranTextSearchResult,
        root_suggestions: Vec<FfiQuranRoot>,
    },
    Root {
        letters: String,
        candidates: Vec<FfiQuranRoot>,
        result: Option<FfiRootSearchHits>,
    },
}

impl From<QuranSearchOutcome> for FfiQuranSearchOutcome {
    fn from(o: QuranSearchOutcome) -> Self {
        match o {
            QuranSearchOutcome::None => Self::None,
            QuranSearchOutcome::Text {
                result,
                root_suggestions,
            } => Self::Text {
                result: result.into(),
                root_suggestions: root_suggestions.into_iter().map(Into::into).collect(),
            },
            QuranSearchOutcome::Root {
                letters,
                candidates,
                result,
            } => Self::Root {
                letters,
                candidates: candidates.into_iter().map(Into::into).collect(),
                result: result.map(Into::into),
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiCatalogSearchHitSurah {
    pub surah_id: u16,
    pub score: f64,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCatalogSearchHitReciter {
    pub reciter_id: String,
    pub score: f64,
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiUnifiedCatalogHit {
    Surah { surah_id: u16, score: f64 },
    Reciter { reciter_id: String, score: f64 },
}

impl From<UnifiedCatalogHit> for FfiUnifiedCatalogHit {
    fn from(h: UnifiedCatalogHit) -> Self {
        match h {
            UnifiedCatalogHit::Surah { surah_id, score } => Self::Surah { surah_id, score },
            UnifiedCatalogHit::Reciter { reciter_id, score } => Self::Reciter { reciter_id, score },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiUniversalSearchResult {
    pub catalog_hits: Vec<FfiUnifiedCatalogHit>,
    pub quran_outcome: FfiQuranSearchOutcome,
    pub swapped_quran_query: Option<String>,
    pub is_quran_query: bool,
    /// The Quran text search could not run, so `quran_outcome` is `None` without having looked:
    /// show `reader:quranSearch.loadFailed` beside the catalog hits, not "No results found".
    #[uniffi(default = false)]
    pub quran_search_failed: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSearchHistoryEntry {
    pub scope: String,
    pub query: String,
    pub payload_json: Option<String>,
    pub updated_at_ms: i64,
}

impl From<SearchHistoryEntry> for FfiSearchHistoryEntry {
    fn from(e: SearchHistoryEntry) -> Self {
        Self {
            scope: e.scope,
            query: e.query,
            payload_json: e.payload_json,
            updated_at_ms: e.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiRecentSearchItemKind {
    Surah,
    Reciter,
    Verse,
}

impl From<RecentSearchItemKind> for FfiRecentSearchItemKind {
    fn from(k: RecentSearchItemKind) -> Self {
        match k {
            RecentSearchItemKind::Surah => Self::Surah,
            RecentSearchItemKind::Reciter => Self::Reciter,
            RecentSearchItemKind::Verse => Self::Verse,
        }
    }
}

impl From<FfiRecentSearchItemKind> for RecentSearchItemKind {
    fn from(k: FfiRecentSearchItemKind) -> Self {
        match k {
            FfiRecentSearchItemKind::Surah => Self::Surah,
            FfiRecentSearchItemKind::Reciter => Self::Reciter,
            FfiRecentSearchItemKind::Verse => Self::Verse,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRecentSearchItem {
    pub kind: FfiRecentSearchItemKind,
    pub target_id: String,
    pub positions: Vec<u32>,
    pub display_label: Option<String>,
    pub payload_json: Option<String>,
    pub timestamp_ms: i64,
}

impl From<RecentSearchItem> for FfiRecentSearchItem {
    fn from(i: RecentSearchItem) -> Self {
        Self {
            kind: i.kind.into(),
            target_id: i.target_id,
            positions: i.positions,
            display_label: i.display_label,
            payload_json: i.payload_json,
            timestamp_ms: i.timestamp_ms,
        }
    }
}

impl From<FfiRecentSearchItem> for RecentSearchItem {
    fn from(i: FfiRecentSearchItem) -> Self {
        Self {
            kind: i.kind.into(),
            target_id: i.target_id,
            positions: i.positions,
            display_label: i.display_label,
            payload_json: i.payload_json,
            timestamp_ms: i.timestamp_ms,
        }
    }
}
