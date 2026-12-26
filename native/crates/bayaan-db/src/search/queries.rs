//! [`SearchDb`] query execution: text, prefix and root search, postings fetches, snippets and
//! pagination.

use super::db::SearchDb;
use super::join::{
    HamzaRule, PostingList, TokenPostings, build_text_result, hits_of_codes, is_more_specific,
    join_all_words, join_phrase,
};
use super::posting::decode_postings;
use super::{
    PREFIX_FORM_LIMIT, PREFIX_MIN_CHARS, QuranLemma, QuranSearchOutcome, QuranTextMatchKind,
    QuranTextSearchResult, RootSearchHits, check_cancelled,
};
use crate::search_norm::{
    ParsedQuranQuery, QURAN_QUERY_MAX_TOKENS, QuranQueryToken, fold_quran_query_word,
    preprocess_input, strip_root_prefix,
};
use crate::sqlite::{i64_to_u32, lock_mutex, map_sqlite_err};
use bayaan_models::{
    BayaanError, BayaanResult, SearchHit, SearchQuery, SearchQueryKind, TOTAL_VERSES, VerseKey,
};
use rusqlite::params_from_iter;
use std::collections::{HashMap, HashSet};
use std::sync::atomic::AtomicBool;

impl SearchDb {
    /// Executes a structured [`SearchQuery`] returning paginated [`SearchHit`]s.
    pub fn search(&self, query: &SearchQuery) -> BayaanResult<Vec<SearchHit>> {
        self.search_inner(query, None)
    }

    /// Cancellable variant of [`SearchDb::search`].
    pub fn search_cancellable(
        &self,
        query: &SearchQuery,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_inner(query, Some(cancel))
    }

    fn search_inner(
        &self,
        query: &SearchQuery,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        let input = if query.raw.trim().is_empty() {
            query.normalized.as_str()
        } else {
            query.raw.as_str()
        };
        match query.kind {
            SearchQueryKind::Text => {
                self.search_text_inner(input, query.limit, query.offset, cancel)
            }
            SearchQueryKind::Root => {
                self.search_root_inner(input, query.limit, query.offset, cancel)
            }
            SearchQueryKind::SurahRef => {
                let key = VerseKey::parse(input)?;
                let verse_index = key.to_verse_index()?;
                let mut hits = vec![SearchHit {
                    verse_key: key,
                    verse_index,
                    score: 1000,
                    matches: Vec::new(),
                    snippet: None,
                }];
                self.attach_snippets(&mut hits, cancel)?;
                Ok(paginate(hits, query.limit, query.offset))
            }
            SearchQueryKind::PageRef => Ok(Vec::new()),
        }
    }

    /// Full Quran search returning structured [`QuranSearchOutcome`] (`None` / `Text` / `Root`),
    /// matching `QuranSearchDataService.search(query)` 1:1 with cooperative cancellation.
    pub fn search_quran_outcome(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<QuranSearchOutcome> {
        check_cancelled(cancel)?;
        match self.parse_query(query) {
            ParsedQuranQuery::None => Ok(QuranSearchOutcome::None),
            ParsedQuranQuery::Root { letters, .. } => {
                let candidates = self.root_suggestions(&letters);
                let result = match candidates.first() {
                    Some(top) => Some(self.search_root_by_id_inner(top.id, None, cancel)?),
                    None => None,
                };
                Ok(QuranSearchOutcome::Root {
                    letters,
                    candidates,
                    result,
                })
            }
            ParsedQuranQuery::Text {
                tokens,
                root_letters,
            } => {
                let mut text_result = self.execute_tokens(&tokens, cancel)?;
                self.attach_snippets(&mut text_result.hits, cancel)?;
                let root_suggestions = root_letters
                    .as_deref()
                    .map(|l| self.root_suggestions(l))
                    .unwrap_or_default();
                Ok(QuranSearchOutcome::Text {
                    result: text_result,
                    root_suggestions,
                })
            }
        }
    }

    /// Full Arabic text, phrase, prefix, or auto-detected root search.
    pub fn search_text(&self, text: &str, limit: u32, offset: u32) -> BayaanResult<Vec<SearchHit>> {
        self.search_text_inner(text, limit, offset, None)
    }

    /// Cancellable variant of [`SearchDb::search_text`].
    pub fn search_text_cancellable(
        &self,
        text: &str,
        limit: u32,
        offset: u32,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_text_inner(text, limit, offset, Some(cancel))
    }

    fn search_text_inner(
        &self,
        text: &str,
        limit: u32,
        offset: u32,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        match self.parse_query(text) {
            ParsedQuranQuery::None => Ok(Vec::new()),
            ParsedQuranQuery::Root { letters, .. } => {
                self.search_root_inner(&letters, limit, offset, cancel)
            }
            ParsedQuranQuery::Text { tokens, .. } => {
                let res = self.execute_tokens(&tokens, cancel)?;
                let mut page = paginate(res.hits, limit, offset);
                self.attach_snippets(&mut page, cancel)?;
                Ok(page)
            }
        }
    }

    /// Explicit prefix search matching exact + `form > prefix AND form < prefix\u{FFFF} AND whole = 0`.
    pub fn search_prefix(&self, prefix: &str, limit: u32) -> BayaanResult<Vec<SearchHit>> {
        self.search_prefix_inner(prefix, limit, None)
    }

    /// Cancellable variant of [`SearchDb::search_prefix`].
    pub fn search_prefix_cancellable(
        &self,
        prefix: &str,
        limit: u32,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_prefix_inner(prefix, limit, Some(cancel))
    }

    fn search_prefix_inner(
        &self,
        prefix: &str,
        limit: u32,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        let folded = fold_quran_query_word(prefix);
        if folded.is_empty() {
            return Ok(Vec::new());
        }
        let exact_map = self.fetch_exact(std::slice::from_ref(&folded), cancel)?;
        let prefix_lists = self.fetch_prefix(&folded, PREFIX_FORM_LIMIT, cancel)?;
        let mut lists = Vec::new();
        if let Some(codes) = exact_map.get(&folded)
            && !codes.is_empty()
        {
            lists.push(PostingList { codes, exact: true });
        }
        for codes in &prefix_lists {
            if !codes.is_empty() {
                lists.push(PostingList {
                    codes,
                    exact: false,
                });
            }
        }
        let token_postings = [TokenPostings {
            lists,
            hamza: HamzaRule::Any,
        }];
        let hits = join_phrase(&token_postings, &self.one_word_verses, cancel)?;
        let mut page = paginate(hits, limit, 0);
        self.attach_snippets(&mut page, cancel)?;
        Ok(page)
    }

    /// Searches by Arabic root (accepts `"رحم"`, `"ر ح م"`, `"root:رحم"`, or `"جذر: رحم"`).
    pub fn search_root(
        &self,
        root_query: &str,
        limit: u32,
        offset: u32,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_root_inner(root_query, limit, offset, None)
    }

    /// Cancellable variant of [`SearchDb::search_root`].
    pub fn search_root_cancellable(
        &self,
        root_query: &str,
        limit: u32,
        offset: u32,
        cancel: &AtomicBool,
    ) -> BayaanResult<Vec<SearchHit>> {
        self.search_root_inner(root_query, limit, offset, Some(cancel))
    }

    fn search_root_inner(
        &self,
        root_query: &str,
        limit: u32,
        offset: u32,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<SearchHit>> {
        check_cancelled(cancel)?;
        let Some(details) = self.root_details_inner(root_query, cancel)? else {
            return Ok(Vec::new());
        };
        let mut page = paginate(details.hits, limit, offset);
        self.attach_snippets(&mut page, cancel)?;
        Ok(page)
    }

    /// Returns the top matching root, its lemmas, and all verse hits (in mushaf order).
    pub fn root_details(&self, root_query: &str) -> BayaanResult<Option<RootSearchHits>> {
        self.root_details_inner(root_query, None)
    }

    fn root_details_inner(
        &self,
        root_query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Option<RootSearchHits>> {
        check_cancelled(cancel)?;
        let pre = preprocess_input(root_query);
        let raw = strip_root_prefix(&pre).unwrap_or(&pre);
        let candidates = self.root_suggestions(raw);
        let Some(top) = candidates.into_iter().next() else {
            return Ok(None);
        };
        Ok(Some(self.search_root_by_id_inner(top.id, None, cancel)?))
    }

    /// Returns verse hits for a specific `root_id`, optionally filtered to one `lemma_id`.
    pub fn search_root_by_id(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
    ) -> BayaanResult<RootSearchHits> {
        self.search_root_by_id_inner(root_id, lemma_id, None)
    }

    /// Cancellable variant of [`SearchDb::search_root_by_id`].
    pub fn search_root_by_id_cancellable(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
        cancel: &AtomicBool,
    ) -> BayaanResult<RootSearchHits> {
        self.search_root_by_id_inner(root_id, lemma_id, Some(cancel))
    }

    fn search_root_by_id_inner(
        &self,
        root_id: u32,
        lemma_id: Option<u32>,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<RootSearchHits> {
        check_cancelled(cancel)?;
        let root =
            self.roots_by_id
                .get(&root_id)
                .cloned()
                .ok_or_else(|| BayaanError::NotFound {
                    entity: "root".to_owned(),
                    key: root_id.to_string(),
                })?;

        let mut lemmas = Vec::new();
        let mut all_codes = Vec::new();
        {
            let inner = lock_mutex(&self.inner, "quran-search")?;
            let mut stmt = inner
                .conn
                .prepare(
                    "SELECT id, lemma, words, ayahs, postings FROM lemmas WHERE root_id = ?1 ORDER BY words DESC, id",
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
            for row in rows {
                check_cancelled(cancel)?;
                let (id_i, lemma, words_i, ayahs_i, postings_str) = row.map_err(map_sqlite_err)?;
                let id = i64_to_u32(id_i, "lemmas.id")?;
                lemmas.push(QuranLemma {
                    id,
                    root_id,
                    lemma,
                    words: i64_to_u32(words_i, "lemmas.words")?,
                    ayahs: i64_to_u32(ayahs_i, "lemmas.ayahs")?,
                });
                if lemma_id.is_none() || lemma_id == Some(id) {
                    let decoded = decode_postings(&postings_str)?;
                    all_codes.extend(decoded);
                }
            }
        }

        let mut hits = hits_of_codes(&all_codes, cancel)?;
        self.attach_snippets(&mut hits, cancel)?;
        Ok(RootSearchHits { root, lemmas, hits })
    }

    fn execute_tokens(
        &self,
        tokens: &[QuranQueryToken],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<QuranTextSearchResult> {
        check_cancelled(cancel)?;
        let capped = &tokens[..tokens.len().min(QURAN_QUERY_MAX_TOKENS)];
        if capped.is_empty() {
            return Ok(build_text_result(QuranTextMatchKind::Phrase, Vec::new()));
        }

        let mut all_keys = Vec::new();
        let mut seen = HashSet::new();
        for tok in capped {
            for k in tok.all_keys() {
                if seen.insert(k.clone()) {
                    all_keys.push(k);
                }
            }
        }

        let exact_map = self.fetch_exact(&all_keys, cancel)?;

        let Some(last) = capped.last() else {
            return Ok(build_text_result(QuranTextMatchKind::Phrase, Vec::new()));
        };
        let mut prefix_map: HashMap<String, Vec<Vec<u32>>> = HashMap::new();
        if !last.opening && !last.ayah_end {
            for key in last.all_keys() {
                check_cancelled(cancel)?;
                if key.chars().count() >= PREFIX_MIN_CHARS && !prefix_map.contains_key(&key) {
                    let lists = self.fetch_prefix(&key, PREFIX_FORM_LIMIT, cancel)?;
                    prefix_map.insert(key, lists);
                }
            }
        }

        let build_lists = |k: usize, keys: &[String]| -> Vec<PostingList<'_>> {
            let mut lists = Vec::new();
            for key in keys {
                if let Some(codes) = exact_map.get(key)
                    && !codes.is_empty()
                {
                    lists.push(PostingList { codes, exact: true });
                }
                if k + 1 == capped.len()
                    && let Some(p_lists) = prefix_map.get(key)
                {
                    for codes in p_lists {
                        if !codes.is_empty() {
                            lists.push(PostingList {
                                codes,
                                exact: false,
                            });
                        }
                    }
                }
            }
            lists
        };

        let mut gated = Vec::with_capacity(capped.len());
        let mut every = Vec::with_capacity(capped.len());
        let mut left_out = false;

        for (k, tok) in capped.iter().enumerate() {
            let hamza = HamzaRule::for_token(tok);
            let all_tok_keys = tok.all_keys();
            let all_tp = TokenPostings {
                lists: build_lists(k, &all_tok_keys),
                hamza,
            };

            let mut as_typed = Vec::with_capacity(1 + tok.case_keys.len());
            if let Some(first) = tok.keys.first() {
                as_typed.push(first.clone());
            }
            as_typed.extend(tok.case_keys.iter().cloned());

            let is_word = as_typed.iter().any(|key| {
                exact_map
                    .get(key)
                    .is_some_and(|codes| codes.iter().any(|&c| hamza.allows(c)))
            });

            if is_word && tok.keys.len() > 1 {
                gated.push(TokenPostings {
                    lists: build_lists(k, &as_typed),
                    hamza,
                });
                left_out = true;
            } else {
                gated.push(TokenPostings {
                    lists: build_lists(k, &all_tok_keys),
                    hamza,
                });
            }
            every.push(all_tp);
        }

        let mut phrase_hits = join_phrase(&gated, &self.one_word_verses, cancel)?;
        if phrase_hits.is_empty() && capped.len() > 1 && left_out {
            let with_every = join_phrase(&every, &self.one_word_verses, cancel)?;
            if !with_every.is_empty() {
                phrase_hits = with_every;
            }
        }
        if !phrase_hits.is_empty() || capped.len() < 2 {
            return Ok(build_text_result(QuranTextMatchKind::Phrase, phrase_hits));
        }

        // Handle multiple pasted ayahs separated by verse numbers (`mostSpecific` parity)
        let mut ayahs: Vec<Vec<QuranQueryToken>> = Vec::new();
        for (idx, tok) in capped.iter().enumerate() {
            if idx == 0 || tok.ayah_start {
                ayahs.push(Vec::new());
            }
            if let Some(cur) = ayahs.last_mut() {
                cur.push(tok.clone());
            }
        }
        if ayahs.len() > 1 {
            let mut best: Option<QuranTextSearchResult> = None;
            for ayah_tokens in &ayahs {
                check_cancelled(cancel)?;
                let res = self.execute_tokens(ayah_tokens, cancel)?;
                let replace = match &best {
                    None => true,
                    Some(prev) => is_more_specific(&res, prev),
                };
                if replace {
                    best = Some(res);
                }
            }
            if let Some(best_res) = best {
                return Ok(best_res);
            }
        }

        // All-words proximity fallback
        let all_words = join_all_words(&gated, cancel)?;
        Ok(build_text_result(QuranTextMatchKind::AllWords, all_words))
    }

    fn fetch_exact(
        &self,
        forms: &[String],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<HashMap<String, Vec<u32>>> {
        check_cancelled(cancel)?;
        let mut inner = lock_mutex(&self.inner, "quran-search")?;
        let mut out = HashMap::new();
        let mut missing = Vec::new();

        for form in forms {
            if out.contains_key(form) {
                continue;
            }
            if let Some(cached) = inner.exact_cache.get(form) {
                if !cached.is_empty() {
                    out.insert(form.clone(), cached.clone());
                }
            } else {
                missing.push(form.clone());
            }
        }

        if !missing.is_empty() {
            check_cancelled(cancel)?;
            let placeholders = vec!["?"; missing.len()].join(", ");
            let sql = format!("SELECT form, postings FROM forms WHERE form IN ({placeholders})");
            let mut stmt = inner.conn.prepare(&sql).map_err(map_sqlite_err)?;
            let mut found = HashMap::new();
            let rows = stmt
                .query_map(params_from_iter(missing.iter()), |row| {
                    Ok((row.get::<_, String>(0)?, row.get::<_, String>(1)?))
                })
                .map_err(map_sqlite_err)?;
            for row in rows {
                check_cancelled(cancel)?;
                let (form, encoded) = row.map_err(map_sqlite_err)?;
                found.insert(form, encoded);
            }
            drop(stmt);

            for form in missing {
                check_cancelled(cancel)?;
                let codes = match found.get(&form) {
                    Some(encoded) => decode_postings(encoded)?,
                    None => Vec::new(),
                };
                if !codes.is_empty() {
                    out.insert(form.clone(), codes.clone());
                }
                inner.exact_cache.put(form, codes);
            }
        }

        Ok(out)
    }

    fn fetch_prefix(
        &self,
        prefix: &str,
        limit: usize,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<Vec<u32>>> {
        check_cancelled(cancel)?;
        let mut inner = lock_mutex(&self.inner, "quran-search")?;
        let cache_key = (prefix.to_owned(), limit);
        if let Some(cached) = inner.prefix_cache.get(&cache_key) {
            return Ok(cached.clone());
        }

        let upper = format!("{prefix}\u{FFFF}");
        let mut stmt = inner
            .conn
            .prepare(
                "SELECT postings FROM forms WHERE form > ?1 AND form < ?2 AND whole = 0 ORDER BY form LIMIT ?3",
            )
            .map_err(map_sqlite_err)?;
        let rows = stmt
            .query_map((prefix, upper.as_str(), limit as i64), |row| {
                row.get::<_, String>(0)
            })
            .map_err(map_sqlite_err)?;
        let mut lists = Vec::new();
        for (idx, row) in rows.enumerate() {
            if (idx & 0x3F) == 0 {
                check_cancelled(cancel)?;
            }
            let encoded = row.map_err(map_sqlite_err)?;
            lists.push(decode_postings(&encoded)?);
        }
        drop(stmt);

        inner.prefix_cache.put(cache_key, lists.clone());
        Ok(lists)
    }

    fn attach_snippets(
        &self,
        hits: &mut [SearchHit],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<()> {
        check_cancelled(cancel)?;
        if hits.is_empty() {
            return Ok(());
        }
        let mut inner = lock_mutex(&self.inner, "quran-search")?;
        if inner.verse_snippets.is_none() {
            let Some(words_conn) = inner.words_conn.take() else {
                return Ok(());
            };
            let mut verses = vec![String::new(); usize::from(TOTAL_VERSES)];
            let load_result: BayaanResult<()> = (|| {
                let mut stmt = words_conn
                    .prepare("SELECT surah, ayah, text FROM words ORDER BY id")
                    .map_err(map_sqlite_err)?;
                let rows = stmt
                    .query_map([], |row| {
                        Ok((
                            row.get::<_, i64>(0)?,
                            row.get::<_, i64>(1)?,
                            row.get::<_, String>(2)?,
                        ))
                    })
                    .map_err(map_sqlite_err)?;
                for (idx, row) in rows.enumerate() {
                    if (idx & 0x3FF) == 0 {
                        check_cancelled(cancel)?;
                    }
                    let (surah_i, ayah_i, word) = row.map_err(map_sqlite_err)?;
                    if word.starts_with('\u{06DD}') {
                        continue;
                    }
                    let (Ok(surah), Ok(ayah)) = (u16::try_from(surah_i), u16::try_from(ayah_i))
                    else {
                        continue;
                    };
                    let Ok(vk) = VerseKey::new(surah, ayah) else {
                        continue;
                    };
                    let Ok(v_idx) = vk.to_verse_index() else {
                        continue;
                    };
                    if let Some(slot) = verses.get_mut(usize::from(v_idx)) {
                        if !slot.is_empty() {
                            slot.push(' ');
                        }
                        slot.push_str(&word);
                    }
                }
                Ok(())
            })();
            match load_result {
                Ok(()) => {
                    inner.verse_snippets = Some(verses);
                }
                Err(e) => {
                    // Restore connection on cancellation/error so future calls can still load snippets.
                    inner.words_conn = Some(words_conn);
                    return Err(e);
                }
            }
        }

        if let Some(snippets) = &inner.verse_snippets {
            for hit in hits {
                if let Some(text) = snippets.get(usize::from(hit.verse_index))
                    && !text.is_empty()
                {
                    hit.snippet = Some(text.clone());
                }
            }
        }
        Ok(())
    }
}

fn paginate(hits: Vec<SearchHit>, limit: u32, offset: u32) -> Vec<SearchHit> {
    let start = offset as usize;
    if start >= hits.len() {
        return Vec::new();
    }
    if limit == 0 {
        return hits.into_iter().skip(start).collect();
    }
    hits.into_iter().skip(start).take(limit as usize).collect()
}
