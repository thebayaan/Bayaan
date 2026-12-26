//! Search history and recently opened search results.

use crate::sqlite::{lock_mutex, map_sqlite_err};
use crate::user::UserDb;
use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

/// Default maximum scoped search history queries retained per scope.
pub const SEARCH_HISTORY_MAX_ITEMS: usize = 25;

/// Maximum typed recent search items retained (`SearchView.tsx::MAX_RECENT_SEARCHES`).
pub const RECENT_SEARCH_ITEMS_MAX: usize = 10;

// ── Search History (for M5 Search & Explore) ────────────────────────────────

/// One persisted search query row scoped by surface (`"quran"`, `"adhkar"`, `"reciters"`, etc.).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SearchHistoryEntry {
    pub scope: String,
    pub query: String,
    pub payload_json: Option<String>,
    pub updated_at_ms: i64,
}

/// Typed recent search target matching `SearchView.tsx::RecentSearchItem`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum RecentSearchItemKind {
    Surah,
    Reciter,
    Verse,
}

impl RecentSearchItemKind {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Surah => "surah",
            Self::Reciter => "reciter",
            Self::Verse => "verse",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "surah" => Some(Self::Surah),
            "reciter" => Some(Self::Reciter),
            "verse" => Some(Self::Verse),
            _ => None,
        }
    }
}

/// Persisted recent search hit (`SearchView.tsx`, capped at [`RECENT_SEARCH_ITEMS_MAX`] = 10).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RecentSearchItem {
    pub kind: RecentSearchItemKind,
    /// Surah number string, reciter ID, or Hafs verse key (`"2:255"`).
    pub target_id: String,
    /// Matched Digital Khatt word slot positions (used when `kind == Verse`).
    pub positions: Vec<u32>,
    pub display_label: Option<String>,
    pub payload_json: Option<String>,
    pub timestamp_ms: i64,
}

impl UserDb {
    // ── Search History & Recent Search Items (for M5) ───────────────────────

    /// Pushes a query to the front of `scope`'s case-insensitively deduplicated search history,
    /// pruning oldest rows beyond `max_items` (minimum 1, default [`SEARCH_HISTORY_MAX_ITEMS`]).
    pub fn push_search_history(
        &self,
        scope: &str,
        query: &str,
        payload_json: Option<&str>,
        max_items: usize,
        now_ms: i64,
    ) -> BayaanResult<Vec<SearchHistoryEntry>> {
        let scope_clean = scope.trim();
        if scope_clean.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "search history scope must be non-empty".to_owned(),
            });
        }
        let query_clean = query.trim();
        let cap = max_items.max(1);
        if query_clean.is_empty() {
            return self.list_search_history(scope_clean, cap);
        }
        let query_norm = query_clean.to_lowercase();

        {
            let mut conn = lock_mutex(&self.conn, "user")?;
            let tx = conn.transaction().map_err(map_sqlite_err)?;
            // The new entry is always first, even if the clock was ahead when older ones were saved.
            let newest_other: Option<i64> = tx
                .query_row(
                    "SELECT MAX(updated_at_ms) FROM search_history
                      WHERE scope = ?1 AND query_norm != ?2",
                    (scope_clean, &query_norm),
                    |row| row.get(0),
                )
                .map_err(map_sqlite_err)?;
            let updated_at_ms = newest_other.map_or(now_ms, |ts| now_ms.max(ts.saturating_add(1)));
            tx.execute(
                "INSERT INTO search_history (scope, query, query_norm, payload_json, updated_at_ms)
                 VALUES (?1, ?2, ?3, ?4, ?5)
                 ON CONFLICT(scope, query_norm) DO UPDATE SET
                    query = excluded.query,
                    payload_json = COALESCE(excluded.payload_json, search_history.payload_json),
                    updated_at_ms = excluded.updated_at_ms",
                (
                    scope_clean,
                    query_clean,
                    &query_norm,
                    payload_json,
                    updated_at_ms,
                ),
            )
            .map_err(map_sqlite_err)?;

            tx.execute(
                "DELETE FROM search_history
                  WHERE scope = ?1
                    AND query_norm NOT IN (
                        SELECT query_norm FROM search_history
                         WHERE scope = ?1
                         ORDER BY updated_at_ms DESC, query_norm ASC
                         LIMIT ?2
                    )",
                (scope_clean, i64::try_from(cap).unwrap_or(i64::MAX)),
            )
            .map_err(map_sqlite_err)?;
            tx.commit().map_err(map_sqlite_err)?;
        }

        self.list_search_history(scope_clean, cap)
    }

    /// Lists search history entries for `scope` newest-first.
    pub fn list_search_history(
        &self,
        scope: &str,
        limit: usize,
    ) -> BayaanResult<Vec<SearchHistoryEntry>> {
        let scope_clean = scope.trim();
        if scope_clean.is_empty() || limit == 0 {
            return Ok(Vec::new());
        }
        self.with_read_conn(|conn| {
            let mut stmt = conn
                .prepare(
                    "SELECT scope, query, payload_json, updated_at_ms
                       FROM search_history
                      WHERE scope = ?1
                      ORDER BY updated_at_ms DESC, query ASC
                      LIMIT ?2",
                )
                .map_err(map_sqlite_err)?;
            let rows = stmt
                .query_map(
                    (scope_clean, i64::try_from(limit).unwrap_or(i64::MAX)),
                    |row| {
                        Ok(SearchHistoryEntry {
                            scope: row.get(0)?,
                            query: row.get(1)?,
                            payload_json: row.get(2)?,
                            updated_at_ms: row.get(3)?,
                        })
                    },
                )
                .map_err(map_sqlite_err)?;
            let mut out = Vec::new();
            for r in rows {
                out.push(r.map_err(map_sqlite_err)?);
            }
            Ok(out)
        })
    }

    /// Removes one search query from `scope`'s history (case-insensitive).
    pub fn remove_search_history_entry(&self, scope: &str, query: &str) -> BayaanResult<bool> {
        let scope_clean = scope.trim();
        let query_norm = query.trim().to_lowercase();
        if scope_clean.is_empty() || query_norm.is_empty() {
            return Ok(false);
        }
        let conn = lock_mutex(&self.conn, "user")?;
        let deleted = conn
            .execute(
                "DELETE FROM search_history WHERE scope = ?1 AND query_norm = ?2",
                (scope_clean, &query_norm),
            )
            .map_err(map_sqlite_err)?;
        Ok(deleted > 0)
    }

    /// Clears all search history entries for `scope`. Returns count removed.
    pub fn clear_search_history(&self, scope: &str) -> BayaanResult<usize> {
        let scope_clean = scope.trim();
        if scope_clean.is_empty() {
            return Ok(0);
        }
        let conn = lock_mutex(&self.conn, "user")?;
        conn.execute("DELETE FROM search_history WHERE scope = ?1", [scope_clean])
            .map_err(map_sqlite_err)
    }

    /// Pushes a typed recent search item (Surah / Reciter / Verse with matched positions) to
    /// the front of the deduplicated recents list, capped at [`RECENT_SEARCH_ITEMS_MAX`] (10).
    pub fn push_recent_search_item(
        &self,
        item: &RecentSearchItem,
    ) -> BayaanResult<Vec<RecentSearchItem>> {
        let target = item.target_id.trim();
        if target.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "recent search target_id must be non-empty".to_owned(),
            });
        }
        let key = format!("{}:{target}", item.kind.as_str());
        let encoded = serde_json::to_string(item).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to serialize recent search item: {e}"),
        })?;
        let _ = self.push_search_history(
            RECENT_SEARCH_ITEMS_SCOPE,
            &key,
            Some(&encoded),
            RECENT_SEARCH_ITEMS_MAX,
            item.timestamp_ms,
        )?;
        self.list_recent_search_items()
    }

    /// Lists typed recent search items newest-first (max [`RECENT_SEARCH_ITEMS_MAX`] = 10).
    pub fn list_recent_search_items(&self) -> BayaanResult<Vec<RecentSearchItem>> {
        let rows = self.list_search_history(RECENT_SEARCH_ITEMS_SCOPE, RECENT_SEARCH_ITEMS_MAX)?;
        let mut out = Vec::with_capacity(rows.len());
        for row in rows {
            if let Some(raw) = row.payload_json
                && let Ok(parsed) = serde_json::from_str::<RecentSearchItem>(&raw)
            {
                out.push(parsed);
            }
        }
        Ok(out)
    }

    /// Removes one typed recent search item by `(kind, target_id)`.
    pub fn remove_recent_search_item(
        &self,
        kind: RecentSearchItemKind,
        target_id: &str,
    ) -> BayaanResult<bool> {
        let key = format!("{}:{}", kind.as_str(), target_id.trim());
        self.remove_search_history_entry(RECENT_SEARCH_ITEMS_SCOPE, &key)
    }

    /// Clears all typed recent search items.
    pub fn clear_recent_search_items(&self) -> BayaanResult<usize> {
        self.clear_search_history(RECENT_SEARCH_ITEMS_SCOPE)
    }
}

const RECENT_SEARCH_ITEMS_SCOPE: &str = "__recent_items__";
