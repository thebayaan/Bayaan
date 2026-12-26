//! [`SearchDb`]: opening `quran-search-v1.db`, its caches, metadata, and the root and lemma
//! catalog.

use super::join::one_word_verse_indices;
use super::{POSTINGS_CACHE_CAP, QuranLemma, QuranRoot, SearchMeta};
use crate::search_norm::{ParsedQuranQuery, parse_quran_query_with, root_candidates};
use crate::sqlite::{i64_to_u32, lock_mutex, map_sqlite_err, nonzero_cap, open_read_only};
use bayaan_models::BayaanResult;
#[cfg(doc)]
use bayaan_models::SearchHit;
use lru::LruCache;
use rusqlite::Connection;
use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::Mutex;

// ── SearchDb ────────────────────────────────────────────────────────────────

pub(super) struct SearchInner {
    pub(super) conn: Connection,
    pub(super) words_conn: Option<Connection>,
    /// Lazily loaded 6,236-verse Arabic snippet table indexed by `verse_index` (`0..6236`),
    /// avoiding unindexed per-hit scans of `digital-khatt-v2.db` (83,668 rows, PK `id` only).
    pub(super) verse_snippets: Option<Vec<String>>,
    pub(super) exact_cache: LruCache<String, Vec<u32>>,
    pub(super) prefix_cache: LruCache<(String, usize), Vec<Vec<u32>>>,
}

/// Thread-safe, read-only SQLite adapter for `quran-search-v1.db`.
pub struct SearchDb {
    pub(super) inner: Mutex<SearchInner>,
    pub(super) roots_by_id: HashMap<u32, QuranRoot>,
    roots_by_name: HashMap<String, QuranRoot>,
    pub(super) one_word_verses: HashSet<u16>,
}

const _: fn() = || {
    fn assert_send_sync<T: Send + Sync>() {}
    assert_send_sync::<SearchDb>();
};

impl SearchDb {
    /// Opens `quran-search-v1.db` in strict read-only mode and loads the root index into memory.
    pub fn open(path: impl AsRef<Path>) -> BayaanResult<Self> {
        let conn = open_read_only(path)?;
        Self::from_connections(conn, None)
    }

    /// Opens `quran-search-v1.db` together with a Digital Khatt words database
    /// (e.g. `digital-khatt-v2.db`) so returned [`SearchHit`]s include Arabic verse snippets.
    pub fn open_with_text_db(
        search_path: impl AsRef<Path>,
        words_db_path: impl AsRef<Path>,
    ) -> BayaanResult<Self> {
        let conn = open_read_only(search_path)?;
        let words_conn = open_read_only(words_db_path)?;
        Self::from_connections(conn, Some(words_conn))
    }

    /// Wraps an already-open `rusqlite::Connection` (intended for synthetic in-memory tests).
    pub fn from_connection(conn: Connection) -> BayaanResult<Self> {
        Self::from_connections(conn, None)
    }

    /// Wraps a search connection and an optional words connection (intended for tests).
    pub fn from_connections(
        conn: Connection,
        words_conn: Option<Connection>,
    ) -> BayaanResult<Self> {
        let mut stmt = conn
            .prepare("SELECT id, root, words, ayahs FROM roots ORDER BY id")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, String>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                ))
            })
            .map_err(map_sqlite_err)?;

        let mut roots_by_id = HashMap::new();
        let mut roots_by_name = HashMap::new();
        for row in rows {
            let (id_i, root_str, words_i, ayahs_i) = row.map_err(map_sqlite_err)?;
            let entry = QuranRoot {
                id: i64_to_u32(id_i, "roots.id")?,
                root: root_str.clone(),
                words: i64_to_u32(words_i, "roots.words")?,
                ayahs: i64_to_u32(ayahs_i, "roots.ayahs")?,
            };
            roots_by_id.insert(entry.id, entry.clone());
            roots_by_name.insert(root_str, entry);
        }
        drop(stmt);

        Ok(Self {
            inner: Mutex::new(SearchInner {
                conn,
                words_conn,
                verse_snippets: None,
                exact_cache: LruCache::new(nonzero_cap(POSTINGS_CACHE_CAP)),
                prefix_cache: LruCache::new(nonzero_cap(POSTINGS_CACHE_CAP / 2)),
            }),
            roots_by_id,
            roots_by_name,
            one_word_verses: one_word_verse_indices(),
        })
    }

    /// Evicts all cached exact and prefix posting lists from the in-memory LRU caches.
    ///
    /// Returns `(evicted_entries, estimated_freed_bytes)`.
    pub fn clear_caches(&self) -> (usize, usize) {
        let Ok(mut inner) = self.inner.lock() else {
            return (0, 0);
        };
        let exact_entries = inner.exact_cache.len();
        let prefix_entries = inner.prefix_cache.len();
        let mut freed_bytes = 0usize;
        for (form, postings) in inner.exact_cache.iter() {
            freed_bytes = freed_bytes
                .saturating_add(form.capacity())
                .saturating_add(
                    postings
                        .capacity()
                        .saturating_mul(std::mem::size_of::<u32>()),
                )
                .saturating_add(64);
        }
        for ((prefix, _), lists) in inner.prefix_cache.iter() {
            freed_bytes = freed_bytes
                .saturating_add(prefix.capacity())
                .saturating_add(64);
            for list in lists {
                freed_bytes = freed_bytes
                    .saturating_add(list.capacity().saturating_mul(std::mem::size_of::<u32>()))
                    .saturating_add(std::mem::size_of::<Vec<u32>>());
            }
        }
        inner.exact_cache.clear();
        inner.prefix_cache.clear();
        (exact_entries.saturating_add(prefix_entries), freed_bytes)
    }

    /// Returns the total number of cached posting entries across `exact_cache` and `prefix_cache`.
    pub fn cached_postings_count(&self) -> usize {
        self.inner
            .lock()
            .map(|inner| {
                inner
                    .exact_cache
                    .len()
                    .saturating_add(inner.prefix_cache.len())
            })
            .unwrap_or(0)
    }

    /// Reads the `meta` table summary from `quran-search-v1.db`.
    pub fn meta(&self) -> BayaanResult<SearchMeta> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare("SELECT key, value FROM meta")
            .map_err(map_sqlite_err)?;
        let mut map = HashMap::new();
        let rows = stmt
            .query_map([], |row| {
                Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
            })
            .map_err(map_sqlite_err)?;
        for row in rows {
            let (k, v) = row.map_err(map_sqlite_err)?;
            map.insert(k, v);
        }
        let parse_u32 = |key: &str| -> u32 {
            map.get(key)
                .and_then(|v| v.parse::<u32>().ok())
                .unwrap_or(0)
        };
        Ok(SearchMeta {
            format: map.get("format").cloned().unwrap_or_default(),
            normalizer: map.get("normalizer").cloned().unwrap_or_default(),
            complete: map.get("complete").map(String::as_str) == Some("1"),
            verses: parse_u32("verses"),
            words: parse_u32("words"),
            forms: parse_u32("forms"),
            roots: parse_u32("roots"),
            lemmas: parse_u32("lemmas"),
        })
    }

    /// Lists all `whole = 1` (drawn-form whole-word-only) entries from `forms`, sorted ascending.
    pub fn whole_word_only_forms(&self) -> BayaanResult<Vec<String>> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare("SELECT form FROM forms WHERE whole = 1 ORDER BY form")
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([], |row| row.get::<_, String>(0))
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            out.push(row.map_err(map_sqlite_err)?);
        }
        Ok(out)
    }

    /// Number of indexed roots loaded in memory.
    pub fn root_count(&self) -> usize {
        self.roots_by_id.len()
    }

    /// Returns all indexed Quran roots ordered by word frequency descending.
    pub fn all_roots(&self) -> Vec<QuranRoot> {
        let mut roots: Vec<QuranRoot> = self.roots_by_id.values().cloned().collect();
        roots.sort_by(|a, b| b.words.cmp(&a.words).then(a.id.cmp(&b.id)));
        roots
    }

    /// Lists all lemmas belonging to a root alongside their base-36 delta postings string.
    pub fn lemmas_with_postings_for_root(
        &self,
        root_id: u32,
    ) -> BayaanResult<Vec<(QuranLemma, String)>> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare(
                "SELECT id, lemma, words, ayahs, COALESCE(postings, '') FROM lemmas WHERE root_id = ?1 ORDER BY words DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([i64::from(root_id)], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, Option<String>>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                    row.get::<_, String>(4)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id_i, lemma, words_i, ayahs_i, postings) = row.map_err(map_sqlite_err)?;
            out.push((
                QuranLemma {
                    id: i64_to_u32(id_i, "lemmas.id")?,
                    root_id,
                    lemma,
                    words: i64_to_u32(words_i, "lemmas.words")?,
                    ayahs: i64_to_u32(ayahs_i, "lemmas.ayahs")?,
                },
                postings,
            ));
        }
        Ok(out)
    }

    /// Looks up a root by its exact canonical spaced spelling (e.g. `"ر ح م"`).
    pub fn find_root(&self, root: &str) -> Option<QuranRoot> {
        self.roots_by_name.get(root).cloned()
    }

    /// Returns `true` if `root` (canonical spaced form, e.g. `"ر ح م"`) exists in the index.
    pub fn is_known_root(&self, root: &str) -> bool {
        self.roots_by_name.contains_key(root)
    }

    /// Parses `query` using this database's loaded 1,642-root lexicon.
    pub fn parse_query(&self, query: &str) -> ParsedQuranQuery {
        parse_quran_query_with(query, |r| self.roots_by_name.contains_key(r))
    }

    /// Returns candidate roots for 3–4 Arabic letters, ordered by word count descending.
    pub fn root_suggestions(&self, letters: &str) -> Vec<QuranRoot> {
        let mut roots: Vec<QuranRoot> =
            root_candidates(letters, |r| self.roots_by_name.contains_key(r))
                .into_iter()
                .filter_map(|name| self.roots_by_name.get(&name).cloned())
                .collect();
        roots.sort_by(|a, b| b.words.cmp(&a.words).then(a.id.cmp(&b.id)));
        roots
    }

    /// Lists all lemmas belonging to a root, ordered by word count descending.
    pub fn lemmas_for_root(&self, root_id: u32) -> BayaanResult<Vec<QuranLemma>> {
        let inner = lock_mutex(&self.inner, "quran-search")?;
        let mut stmt = inner
            .conn
            .prepare(
                "SELECT id, lemma, words, ayahs FROM lemmas WHERE root_id = ?1 ORDER BY words DESC, id",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map([i64::from(root_id)], |row| {
                Ok((
                    row.get::<_, i64>(0)?,
                    row.get::<_, Option<String>>(1)?,
                    row.get::<_, i64>(2)?,
                    row.get::<_, i64>(3)?,
                ))
            })
            .map_err(map_sqlite_err)?;
        let mut out = Vec::new();
        for row in rows {
            let (id_i, lemma, words_i, ayahs_i) = row.map_err(map_sqlite_err)?;
            out.push(QuranLemma {
                id: i64_to_u32(id_i, "lemmas.id")?,
                root_id,
                lemma,
                words: i64_to_u32(words_i, "lemmas.words")?,
                ayahs: i64_to_u32(ayahs_i, "lemmas.ayahs")?,
            });
        }
        Ok(out)
    }
}
