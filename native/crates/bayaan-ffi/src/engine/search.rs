//! Cancellable full-text Quran search.

use std::sync::Arc;

use bayaan_models::{BayaanError, SearchHit, SearchQuery};

use crate::types::FfiCancellationToken;

use super::{BayaanEngine, check_cancelled, read_lock};

#[uniffi::export]
impl BayaanEngine {
    /// Executes a structured Quran search (`Exact`, `Prefix`, `Phrase`, `AllWords`, `Root`, `Lemma`).
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran(
        &self,
        query: SearchQuery,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<SearchHit>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        let hits = match cancel.as_deref() {
            Some(tok) => db.search_cancellable(&query, tok.atomic_flag())?,
            None => db.search(&query)?,
        };
        check_cancelled(&cancel)?;
        Ok(hits)
    }

    /// Convenience free-text Quran search with automatic query normalization and pagination.
    #[uniffi::method(default(cancel = None))]
    pub fn search_quran_text(
        &self,
        text: String,
        limit: u32,
        offset: u32,
        cancel: Option<Arc<FfiCancellationToken>>,
    ) -> Result<Vec<SearchHit>, BayaanError> {
        check_cancelled(&cancel)?;
        self.ensure_search()?;
        check_cancelled(&cancel)?;
        let guard = read_lock(&self.search, "search")?;
        let db = guard.as_ref().ok_or_else(|| BayaanError::DatabaseNotOpen {
            name: "quran-search-v1.db".to_owned(),
        })?;
        let hits = match cancel.as_deref() {
            Some(tok) => db.search_text_cancellable(&text, limit, offset, tok.atomic_flag())?,
            None => db.search_text(&text, limit, offset)?,
        };
        check_cancelled(&cancel)?;
        Ok(hits)
    }
}
