//! [`CatalogSearchIndex`]: the generic fuzzy index, with field and query preparation and scoring.

use super::catalog_terms::{
    ARTICLE_SPELLING_COST, CATALOG_MAX_QUERY_LENGTH, CATALOG_TIER_COMPACT, CATALOG_TIER_EXACT,
    CATALOG_TIER_FUZZY, CATALOG_TIER_PREFIX, CATALOG_TIER_SKELETON, CATALOG_TIER_SUBSTRING,
    CATALOG_TIER_WORD_PREFIX,
};
use super::check_cancelled;
use bayaan_models::BayaanResult;
use bayaan_quran::normalize::{
    CATALOG_ARTICLES, CATALOG_DEFINITE_ARTICLES, catalog_to_search_key, damerau_levenshtein,
    fold_long_vowels, latin_skeleton, max_edits_for, strip_arabic_article, strip_latin_article,
    swap_keyboard_layout, tokenize_search_key,
};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::AtomicBool;

/// Weighted field input for building a [`CatalogSearchIndex`].
#[derive(Debug, Clone)]
pub struct CatalogFieldSpec {
    pub texts: Vec<String>,
    pub weight: f64,
    pub article_spellings: bool,
}

/// Options for [`CatalogSearchIndex::search`].
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct CatalogSearchOptions {
    pub allow_one_missing_word: bool,
}

/// Ranked catalog search hit (`item` + relevance `score`).
#[derive(Debug, Clone, PartialEq)]
pub struct CatalogSearchHit<T> {
    pub item: T,
    pub score: f64,
}

#[derive(Debug, Clone)]
struct PreparedField {
    key: String,
    compact: String,
    tokens: Vec<String>,
    folded_tokens: Vec<String>,
    token_skeletons: Vec<String>,
    skeleton_suffixes: Vec<String>,
    raw_suffixes: Vec<String>,
    weight: f64,
    after_article: Option<Box<PreparedField>>,
}

#[derive(Debug, Clone)]
struct PreparedItem<T> {
    item: T,
    index: usize,
    fields: Vec<PreparedField>,
    boost: f64,
}

#[derive(Debug, Clone)]
struct PreparedCatalogQuery {
    key: String,
    tokens: Vec<String>,
    compact: String,
    skeleton: String,
    raw: String,
}

#[inline]
fn is_catalog_article(token: &str) -> bool {
    CATALOG_ARTICLES.contains(&token)
}

#[inline]
fn is_definite_article(token: &str) -> bool {
    CATALOG_DEFINITE_ARTICLES.contains(&token)
}

/// Matches `/^a([tdrzsn])\1[a-z]{3,}$/` (e.g. `"arrifai"`, `"assadan"`, not `"assem"`).
fn is_glued_article(token: &str) -> bool {
    let bytes = token.as_bytes();
    bytes.len() >= 6
        && bytes[0] == b'a'
        && matches!(bytes[1], b't' | b'd' | b'r' | b'z' | b's' | b'n')
        && bytes[2] == bytes[1]
        && bytes[3..].iter().all(u8::is_ascii_lowercase)
}

fn prepare_catalog_field(text: &str, weight: f64, article_spellings: bool) -> PreparedField {
    let key = catalog_to_search_key(text);
    let base_tokens = tokenize_search_key(&key);
    let content: Vec<String> = base_tokens
        .iter()
        .filter(|t| !is_catalog_article(t))
        .map(|t| strip_latin_article(t).to_owned())
        .collect();
    let skeleton: Vec<String> = content.iter().map(|t| latin_skeleton(t)).collect();

    let mut tokens = Vec::with_capacity(base_tokens.len() * 2);
    for token in &base_tokens {
        if is_glued_article(token) {
            tokens.push(token.clone());
            tokens.push(token[2..].to_owned());
        } else {
            let bare = strip_arabic_article(token);
            tokens.push(token.clone());
            if bare != token {
                tokens.push(bare.to_owned());
            }
        }
    }

    let after_article = if article_spellings {
        let mut after = Vec::new();
        for (i, token) in base_tokens.iter().enumerate() {
            if is_glued_article(token) {
                after.push(token[2..].to_owned());
            } else if is_definite_article(token)
                && let Some(next) = base_tokens.get(i + 1)
            {
                after.push(next.clone());
            }
        }
        if after.is_empty() {
            None
        } else {
            Some(Box::new(prepare_catalog_field(
                &after.join(" "),
                weight,
                false,
            )))
        }
    } else {
        None
    };

    let folded_tokens: Vec<String> = tokens.iter().map(|t| fold_long_vowels(t)).collect();
    let token_skeletons: Vec<String> = tokens
        .iter()
        .map(|t| {
            if is_catalog_article(t) {
                String::new()
            } else {
                latin_skeleton(t)
            }
        })
        .collect();
    let skeleton_suffixes: Vec<String> = (0..skeleton.len())
        .map(|i| skeleton[i..].concat())
        .collect();
    let raw_suffixes: Vec<String> = (0..content.len()).map(|i| content[i..].concat()).collect();

    PreparedField {
        key,
        compact: base_tokens.concat(),
        tokens,
        folded_tokens,
        token_skeletons,
        skeleton_suffixes,
        raw_suffixes,
        weight,
        after_article,
    }
}

fn prepare_catalog_query(query: &str) -> PreparedCatalogQuery {
    let capped: String = query.chars().take(CATALOG_MAX_QUERY_LENGTH).collect();
    let key = catalog_to_search_key(&capped);
    let tokens = tokenize_search_key(&key);
    let content: Vec<String> = tokens
        .iter()
        .filter(|t| !is_catalog_article(t))
        .map(|t| strip_latin_article(t).to_owned())
        .collect();
    let skeleton: String = content.iter().map(|t| latin_skeleton(t)).collect();
    let raw = content.concat();
    let compact = tokens.concat();
    PreparedCatalogQuery {
        key,
        tokens,
        compact,
        skeleton,
        raw,
    }
}

fn prefix_distance(query: &str, text: &str) -> usize {
    let q_len = query.chars().count();
    let t_chars: Vec<char> = text.chars().collect();
    let mut best = usize::MAX;
    let lo = q_len.saturating_sub(1).max(1);
    let hi = q_len + 2;
    for length in lo..=hi {
        if length > t_chars.len() {
            continue;
        }
        let prefix: String = t_chars[..length].iter().collect();
        best = best.min(damerau_levenshtein(query, &prefix, 5));
    }
    if best == usize::MAX {
        damerau_levenshtein(query, text, 5)
    } else {
        best
    }
}

#[inline]
fn skeleton_tier(distance: usize, max_distance: f64) -> f64 {
    if (distance as f64) > max_distance {
        return 0.0;
    }
    CATALOG_TIER_SKELETON - (10.0_f64).min(2.0 * (distance as f64))
}

fn score_whole_field(field: &PreparedField, query: &PreparedCatalogQuery) -> f64 {
    if field.key.is_empty() {
        return 0.0;
    }
    if field.key == query.key {
        return CATALOG_TIER_EXACT;
    }
    if field.key.starts_with(&query.key) {
        return CATALOG_TIER_PREFIX;
    }
    if query.compact.chars().count() < 3 {
        return 0.0;
    }
    if field.key.contains(&query.key) {
        return CATALOG_TIER_SUBSTRING;
    }
    if field.compact.contains(&query.compact) {
        return CATALOG_TIER_COMPACT;
    }
    if query.skeleton.chars().count() < 3 {
        return 0.0;
    }
    let mut best = 0.0_f64;
    let max_dist = (query.raw.chars().count() as f64) / 3.0;
    for (i, suffix) in field.skeleton_suffixes.iter().enumerate() {
        if !suffix.starts_with(&query.skeleton) {
            continue;
        }
        let distance = prefix_distance(&query.raw, &field.raw_suffixes[i]);
        best = best.max(skeleton_tier(distance, max_dist));
    }
    best
}

fn score_catalog_token(
    fields: &[PreparedField],
    token: &str,
    is_last: bool,
    allow_typos: bool,
) -> f64 {
    let token_skeleton = latin_skeleton(token);
    let latin_bare = strip_latin_article(token);
    let bare = strip_arabic_article(latin_bare);
    let bare_chars: Vec<char> = bare.chars().collect();
    let max_edits = max_edits_for(bare_chars.len());
    let folded = fold_long_vowels(token);
    let is_folded = folded != token;
    let token_char_len = token.chars().count();
    let skel_char_len = token_skeleton.chars().count();
    let folded_char_len = folded.chars().count();
    let latin_bare_half = (latin_bare.chars().count() as f64) / 2.0;

    let mut best = 0.0_f64;
    for field in fields {
        for (t, field_token) in field.tokens.iter().enumerate() {
            let mut tier = 0.0_f64;
            if field_token == token {
                tier = CATALOG_TIER_EXACT;
            } else if field_token.starts_with(token) {
                tier = CATALOG_TIER_WORD_PREFIX;
            } else if token_char_len >= 3
                && skel_char_len >= 3
                && field.token_skeletons[t].starts_with(&token_skeleton)
            {
                let distance = prefix_distance(latin_bare, strip_latin_article(field_token));
                tier = skeleton_tier(distance, latin_bare_half);
            }

            if is_folded {
                let folded_field = &field.folded_tokens[t];
                if folded_field == &folded {
                    tier = tier.max(CATALOG_TIER_EXACT - 5.0);
                } else if folded_char_len >= 3 && folded_field.starts_with(&folded) {
                    tier = tier.max(CATALOG_TIER_WORD_PREFIX - 5.0);
                }
            }

            if tier == 0.0 && allow_typos && max_edits > 0 {
                let field_bare = strip_arabic_article(strip_latin_article(field_token));
                let field_bare_chars: Vec<char> = field_bare.chars().collect();
                let leading_matches = bare_chars.first() == field_bare_chars.first()
                    || (bare_chars.get(1).is_some()
                        && bare_chars.get(1) == field_bare_chars.get(1));
                if leading_matches {
                    let target = if is_last && field_bare_chars.len() > bare_chars.len() {
                        field_bare_chars[..bare_chars.len()]
                            .iter()
                            .collect::<String>()
                    } else {
                        field_bare.to_owned()
                    };
                    let distance = damerau_levenshtein(bare, &target, max_edits);
                    if distance <= max_edits {
                        tier = CATALOG_TIER_FUZZY - 5.0 * (distance as f64);
                    }
                }
            }

            best = best.max(tier * field.weight);
        }
    }
    best
}

fn article_spelling(
    fields: &[PreparedField],
    tokens: &[String],
    i: usize,
    allow_typos: bool,
) -> f64 {
    let last = tokens.len().saturating_sub(1);
    if i >= last || !is_definite_article(&tokens[i]) {
        return 0.0;
    }
    let mut best = 0.0_f64;
    for field in fields {
        if let Some(ref after) = field.after_article
            && score_catalog_token(
                std::slice::from_ref(after.as_ref()),
                &tokens[i + 1],
                i + 1 == last,
                allow_typos,
            ) > 0.0
        {
            best = best.max((CATALOG_TIER_EXACT - 5.0) * field.weight);
        }
    }
    best
}

struct WordScoreCache<'a> {
    fields: &'a [PreparedField],
    allow_typos: bool,
    cache: HashMap<(String, bool), f64>,
}

impl<'a> WordScoreCache<'a> {
    fn new(fields: &'a [PreparedField], allow_typos: bool) -> Self {
        Self {
            fields,
            allow_typos,
            cache: HashMap::new(),
        }
    }

    fn score(&mut self, token: &str, is_last: bool) -> f64 {
        let key = (token.to_owned(), is_last);
        if let Some(&cached) = self.cache.get(&key) {
            return cached;
        }
        let s = score_catalog_token(self.fields, token, is_last, self.allow_typos);
        self.cache.insert(key, s);
        s
    }
}

/// Generic fuzzy search index mirroring `utils/search/createSearchIndex.ts` verbatim,
/// with cooperative `AtomicBool` cancellation on every item & fallback pass.
#[derive(Debug, Clone)]
pub struct CatalogSearchIndex<T> {
    prepared: Vec<PreparedItem<T>>,
    keyboard_fallback: bool,
    filler_words: HashSet<String>,
}

impl<T: Clone> CatalogSearchIndex<T> {
    /// Builds an index over `items`, extracting weighted fields and optional score boost per item.
    pub fn new<F, B>(
        items: Vec<T>,
        extract_fields: F,
        boost_fn: B,
        keyboard_fallback: bool,
        filler_words: &[&str],
    ) -> Self
    where
        F: Fn(&T) -> Vec<CatalogFieldSpec>,
        B: Fn(&T) -> f64,
    {
        let prepared = items
            .into_iter()
            .enumerate()
            .map(|(index, item)| {
                let boost = boost_fn(&item);
                let mut fields = Vec::new();
                for spec in extract_fields(&item) {
                    for text in spec.texts {
                        if !text.is_empty() {
                            fields.push(prepare_catalog_field(
                                &text,
                                spec.weight,
                                spec.article_spellings,
                            ));
                        }
                    }
                }
                PreparedItem {
                    item,
                    index,
                    fields,
                    boost,
                }
            })
            .collect();
        let filler_words = filler_words.iter().map(|&s| s.to_owned()).collect();
        Self {
            prepared,
            keyboard_fallback,
            filler_words,
        }
    }

    fn without_fillers(&self, query: &PreparedCatalogQuery) -> Option<PreparedCatalogQuery> {
        if self.filler_words.is_empty() {
            return None;
        }
        let kept: Vec<&str> = query
            .tokens
            .iter()
            .map(String::as_str)
            .filter(|t| !self.filler_words.contains(*t))
            .collect();
        if kept.is_empty() || kept.len() == query.tokens.len() {
            return None;
        }
        if kept
            .iter()
            .all(|t| is_catalog_article(&fold_long_vowels(t)))
        {
            return None;
        }
        Some(prepare_catalog_query(&kept.join(" ")))
    }

    fn score_entry(
        entry: &PreparedItem<T>,
        query: &PreparedCatalogQuery,
        scorer: &mut WordScoreCache<'_>,
    ) -> f64 {
        let mut score = 0.0_f64;
        for field in &entry.fields {
            score = score.max(score_whole_field(field, query) * field.weight);
        }
        let last = query.tokens.len().saturating_sub(1);
        let mut plain = f64::INFINITY;
        let mut spelled = f64::INFINITY;
        for (i, token) in query.tokens.iter().enumerate() {
            if spelled <= 0.0 {
                break;
            }
            let word = scorer.score(token, i == last);
            plain = plain.min(word);
            let art = article_spelling(&entry.fields, &query.tokens, i, true);
            spelled = spelled.min(word.max(art));
        }
        score.max(plain).max(spelled - ARTICLE_SPELLING_COST)
    }

    fn score_with_one_missing(
        entry: &PreparedItem<T>,
        query: &PreparedCatalogQuery,
        scorer: &mut WordScoreCache<'_>,
    ) -> f64 {
        if query.tokens.len() < 2 {
            return 0.0;
        }
        let last = query.tokens.len() - 1;
        let mut scores = Vec::with_capacity(query.tokens.len());
        for (i, token) in query.tokens.iter().enumerate() {
            let w = scorer.score(token, i == last);
            let a = article_spelling(&entry.fields, &query.tokens, i, false);
            scores.push(w.max(a));
        }
        let mut matched_count = 0usize;
        let mut matched_chars = 0usize;
        let mut min_positive = f64::INFINITY;
        let mut anchored = false;
        for (i, token) in query.tokens.iter().enumerate() {
            let s = scores[i];
            if s > 0.0 {
                matched_count += 1;
                matched_chars += token.chars().count();
                min_positive = min_positive.min(s);
                if !is_catalog_article(&fold_long_vowels(token)) && s >= CATALOG_TIER_SKELETON - 2.0
                {
                    anchored = true;
                }
            }
        }
        if matched_count != query.tokens.len() - 1 || matched_chars < 3 || !anchored {
            return 0.0;
        }
        min_positive / 2.0
    }

    fn run(
        &self,
        query: &PreparedCatalogQuery,
        limit: Option<usize>,
        one_missing: bool,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<T>>> {
        check_cancelled(cancel)?;
        if query.key.is_empty() {
            return Ok(Vec::new());
        }
        let bare = self.without_fillers(query);
        let mut hits: Vec<(usize, CatalogSearchHit<T>)> = Vec::new();
        for (idx, entry) in self.prepared.iter().enumerate() {
            if (idx & 0x1F) == 0 {
                check_cancelled(cancel)?;
            }
            let mut scorer = WordScoreCache::new(&entry.fields, !one_missing);
            let mut score = if one_missing {
                Self::score_with_one_missing(entry, query, &mut scorer)
            } else {
                Self::score_entry(entry, query, &mut scorer)
            };
            if let Some(ref bare_q) = bare {
                let bare_score = if one_missing {
                    Self::score_with_one_missing(entry, bare_q, &mut scorer)
                } else {
                    Self::score_entry(entry, bare_q, &mut scorer)
                };
                score = score.max(bare_score - 2.0);
            }
            if score > 0.0 {
                hits.push((
                    entry.index,
                    CatalogSearchHit {
                        item: entry.item.clone(),
                        score: score + entry.boost,
                    },
                ));
            }
        }
        hits.sort_by(|(idx_a, a), (idx_b, b)| {
            b.score.total_cmp(&a.score).then_with(|| idx_a.cmp(idx_b))
        });
        let iter = hits.into_iter().map(|(_, hit)| hit);
        Ok(match limit {
            Some(max) => iter.take(max).collect(),
            None => iter.collect(),
        })
    }

    /// Searches the index with optional `limit`, `options`, and cooperative cancellation.
    pub fn search(
        &self,
        query: &str,
        limit: Option<usize>,
        options: CatalogSearchOptions,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<T>>> {
        check_cancelled(cancel)?;
        if options.allow_one_missing_word {
            return self.run(&prepare_catalog_query(query), limit, true, cancel);
        }
        let hits = self.run(&prepare_catalog_query(query), limit, false, cancel)?;
        if !hits.is_empty() || !self.keyboard_fallback {
            return Ok(hits);
        }
        check_cancelled(cancel)?;
        if let Some(swapped) = swap_keyboard_layout(query) {
            return self.run(&prepare_catalog_query(&swapped), limit, false, cancel);
        }
        Ok(hits)
    }
}
