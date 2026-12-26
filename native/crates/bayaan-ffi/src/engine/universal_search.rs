//! Search across surahs, reciters, adhkar and Quran text, with recent searches.

use std::sync::Arc;

use bayaan_db::{
    SEARCH_HISTORY_MAX_ITEMS, is_quran_query, may_be_root_query,
    root_query_string as db_root_query_string, swapped_quran_query,
};
use bayaan_models::{BayaanError, SearchHit};

use crate::engine::{BayaanEngine, check_cancelled, read_lock};
use crate::types::{
    FfiCancellationToken, FfiCatalogSearchHitReciter, FfiCatalogSearchHitSurah,
    FfiQuranSearchOutcome, FfiRecentSearchItem, FfiRecentSearchItemKind, FfiSearchHistoryEntry,
    FfiUnifiedCatalogHit, FfiUniversalSearchResult, FfiUserDataDomain,
};

use super::surah_lists::{clamp_u32, default_surah_search_index};

#[uniffi::export]
impl BayaanEngine {
    /// Formats an explicit root search query (`root:ر ح م` / `جذر:ر ح م`) without triple-spacing
    /// already space-separated roots (`utils/search/quranText.ts::rootQuery`).
    #[uniffi::method(default(keyword = None))]
    pub fn root_query_string(&self, root: String, keyword: Option<String>) -> String {
        let normalized = root.split_whitespace().collect::<Vec<_>>().join(" ");
        db_root_query_string(&normalized, keyword.as_deref())
    }

    /// Executes full `origin/develop` Quran search (`Text` Phrase/AllWords OR `Root` hits)
    /// with cooperative cancellation.
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran_outcome(
        &self,
        query: String,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiQuranSearchOutcome, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let outcome = db.search_quran_outcome(&query, flag)?;
        check_cancelled(&cancel)?;
        Ok(outcome.into())
    }

    /// Executes cancellable Arabic prefix search against `quran-search-v1.db`.
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran_prefix(
        &self,
        prefix: String,
        limit: u32,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<SearchHit>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        match cancel.as_deref() {
            Some(tok) => db.search_prefix_cancellable(&prefix, limit, tok.atomic_flag()),
            None => db.search_prefix(&prefix, limit),
        }
    }

    /// Executes fuzzy Surah search (EN/AR/transliteration/aliases/typos/keyboard-swap) with cancellation.
    #[uniffi::method(default(limit = None, cancel = None))]
    pub fn search_surahs(
        &self,
        query: String,
        limit: Option<u32>,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiCatalogSearchHitSurah>, BayaanError> {
        check_cancelled(&cancel)?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let hits = default_surah_search_index().search(&query, limit.map(|l| l as usize), flag)?;
        Ok(hits
            .into_iter()
            .map(|h| FfiCatalogSearchHitSurah {
                surah_id: h.item,
                score: h.score,
            })
            .collect())
    }

    /// Ranks reciters with exact `origin/develop` `rankReciters` fuzzy engine (`allow_one_missing_word`
    /// fallback + featured tie-break + cancellation).
    #[uniffi::method(default(limit = None, cancel = None))]
    pub fn rank_reciters(
        &self,
        query: String,
        limit: Option<u32>,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiCatalogSearchHitReciter>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_reciters()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let hits = catalog
            .reciter_search_index()
            .rank(&query, limit.map(|l| l as usize), flag)?;
        Ok(hits
            .into_iter()
            .map(|h| FfiCatalogSearchHitReciter {
                reciter_id: h.item,
                score: h.score,
            })
            .collect())
    }

    /// The ids of `reciter_ids` that match `query`, best first (RN `rankReciters(query, within)`).
    ///
    /// Use this for a list that holds only some reciters, such as the favourites. Ranking the whole
    /// catalogue first can leave nothing: its retries for a missing word or the wrong keyboard stop
    /// at a match outside the list.
    #[uniffi::method(default(cancel = None))]
    pub fn rank_reciters_within(
        &self,
        query: String,
        reciter_ids: Vec<String>,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<String>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_reciters()?;
        let guard = read_lock(&self.reciters, "reciters")?;
        let catalog = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "reciters-fallback.json".to_owned(),
        })?;
        let within: Vec<_> = reciter_ids
            .iter()
            .filter_map(|id| catalog.get(id))
            .collect();
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let hits = catalog.rank_reciters_within(&query, &within, flag)?;
        Ok(hits.into_iter().map(|r| r.id.clone()).collect())
    }

    /// Executes unified Surahs + Reciters fuzzy catalog search (`createCatalogSearch`) with cancellation.
    #[uniffi::method(default(cancel = None))]
    pub fn search_universal_catalog(
        &self,
        query: String,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<FfiUnifiedCatalogHit>, BayaanError> {
        check_cancelled(&cancel)?;
        let _ = self.ensure_reciters();
        check_cancelled(&cancel)?;
        let flag = cancel.as_deref().map(FfiCancellationToken::atomic_flag);
        let guard = read_lock(&self.reciters, "reciters")?;
        if let Some(catalog) = guard.as_ref() {
            let hits = catalog.search_universal_catalog(&query, flag)?;
            Ok(hits.into_iter().map(Into::into).collect())
        } else {
            let surahs = default_surah_search_index().search(&query, None, flag)?;
            Ok(surahs
                .into_iter()
                .map(|h| FfiUnifiedCatalogHit::Surah {
                    surah_id: h.item,
                    score: h.score,
                })
                .collect())
        }
    }

    /// Executes complete Universal Search (Surahs + Reciters + keyboard-swapped/direct Quran
    /// text/root outcome) in one cooperatively cancellable Rust pass.
    #[uniffi::method(default(cancel = None))]
    pub fn search_universal(
        &self,
        query: String,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<FfiUniversalSearchResult, BayaanError> {
        check_cancelled(&cancel)?;
        let catalog_hits = self.search_universal_catalog(query.clone(), cancel.clone())?;
        check_cancelled(&cancel)?;

        let direct_quran = is_quran_query(&query);
        let swapped = swapped_quran_query(&query, catalog_hits.len());
        let effective_quran_query = if direct_quran {
            Some(query.as_str())
        } else {
            swapped.as_deref()
        };

        let (quran_outcome, quran_search_failed) = match effective_quran_query {
            None => (FfiQuranSearchOutcome::None, false),
            Some(q) => match self.search_quran_outcome(q.to_owned(), cancel) {
                Ok(outcome) => (outcome, false),
                Err(BayaanError::Cancelled) => return Err(BayaanError::Cancelled),
                // The catalog hits still stand (`useQuranSearch.ts` status `'error'`).
                Err(_) => (FfiQuranSearchOutcome::None, true),
            },
        };

        // Per `SearchView.tsx:311-314` (`showsOwnRows`), root outcomes hide catalog hits.
        let catalog_hits = if matches!(quran_outcome, FfiQuranSearchOutcome::Root { .. }) {
            Vec::new()
        } else {
            catalog_hits
        };

        Ok(FfiUniversalSearchResult {
            catalog_hits,
            quran_outcome,
            swapped_quran_query: swapped,
            is_quran_query: direct_quran,
            quran_search_failed,
        })
    }

    /// Returns `true` when `query` is eligible for Quran text/root search.
    pub fn is_quran_query(&self, query: String) -> bool {
        is_quran_query(&query)
    }

    /// Returns `true` when `query` may be interpreted as an Arabic root query.
    pub fn may_be_root_query(&self, query: String) -> bool {
        may_be_root_query(&query)
    }

    /// Returns the Arabic keyboard-layout swapped query when `catalog_hit_count == 0` and
    /// `query` was typed on an English QWERTY keyboard instead of Arabic.
    pub fn swapped_quran_query(&self, query: String, catalog_hit_count: u32) -> Option<String> {
        swapped_quran_query(&query, catalog_hit_count as usize)
    }

    /// Lists structured search history rows for `scope` newest-first.
    pub fn search_history_entries(
        &self,
        scope: String,
    ) -> Result<Vec<FfiSearchHistoryEntry>, BayaanError> {
        Ok(self
            .user_db
            .list_search_history(&scope, SEARCH_HISTORY_MAX_ITEMS)?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Removes one query from `scope`'s search history (case-insensitive).
    pub fn search_history_remove(&self, scope: String, query: String) -> Result<bool, BayaanError> {
        let removed = self.user_db.remove_search_history_entry(&scope, &query)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        }
        Ok(removed)
    }

    /// Lists typed recent search items (Surah / Reciter / Verse, capped at 10) newest-first.
    pub fn recent_search_items_list(&self) -> Result<Vec<FfiRecentSearchItem>, BayaanError> {
        Ok(self
            .user_db
            .list_recent_search_items()?
            .into_iter()
            .map(Into::into)
            .collect())
    }

    /// Pushes a typed recent search item to the front of the deduplicated recents list (max 10).
    pub fn recent_search_items_push(
        &self,
        item: FfiRecentSearchItem,
    ) -> Result<Vec<FfiRecentSearchItem>, BayaanError> {
        let updated = self.user_db.push_recent_search_item(&item.into())?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(updated.into_iter().map(Into::into).collect())
    }

    /// Removes one typed recent search item by `(kind, target_id)`.
    pub fn recent_search_items_remove(
        &self,
        kind: FfiRecentSearchItemKind,
        target_id: String,
    ) -> Result<bool, BayaanError> {
        let removed = self
            .user_db
            .remove_recent_search_item(kind.into(), &target_id)?;
        if removed {
            self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        }
        Ok(removed)
    }

    /// Clears all typed recent search items.
    pub fn recent_search_items_clear(&self) -> Result<u32, BayaanError> {
        let count = self.user_db.clear_recent_search_items()?;
        self.emit_user_data_changed(vec![FfiUserDataDomain::SearchHistory]);
        Ok(clamp_u32(count))
    }
}
