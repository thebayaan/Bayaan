//! Surah, reciter and unified Surahs + Reciters search built on [`CatalogSearchIndex`].

use super::catalog_index::{
    CatalogFieldSpec, CatalogSearchHit, CatalogSearchIndex, CatalogSearchOptions,
};
use super::catalog_terms::{
    CATALOG_FEATURED_RECITER_NAMES, CATALOG_RECITER_FILLER_WORDS, CATALOG_SURAH_LINK_WORDS,
    CATALOG_SURAH_WORDS, CATALOG_TIER_EXACT, rewayah_display_label, rewayah_display_label_ar,
    surah_aliases, surah_name_spellings,
};
use super::check_cancelled;
use bayaan_models::BayaanResult;
use bayaan_quran::catalog::SURAH_ENTRIES;
use bayaan_quran::normalize::{catalog_to_search_key, tokenize_search_key};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::sync::atomic::AtomicBool;

fn is_ascii_digits(s: &str) -> bool {
    !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit())
}

fn strip_surah_words(key: &str) -> String {
    let tokens = tokenize_search_key(key);
    let mut kept = Vec::with_capacity(tokens.len());
    for (i, token) in tokens.iter().enumerate() {
        let is_surah_word = CATALOG_SURAH_WORDS.contains(&token.as_str());
        let is_link_after_surah = CATALOG_SURAH_LINK_WORDS.contains(&token.as_str())
            && i > 0
            && CATALOG_SURAH_WORDS.contains(&tokens[i - 1].as_str())
            && i + 1 < tokens.len();
        if !is_surah_word && !is_link_after_surah {
            kept.push(token.as_str());
        }
    }
    if kept.is_empty() {
        key.to_owned()
    } else {
        kept.join(" ")
    }
}

/// Surah fuzzy search index matching `utils/search/catalog.ts` `createSurahSearch` verbatim.
#[derive(Debug, Clone)]
pub struct SurahSearchIndex {
    surah_ids: Vec<u16>,
    index: CatalogSearchIndex<u16>,
}

impl SurahSearchIndex {
    /// Builds the canonical 114-surah search index.
    pub fn default_catalog() -> Self {
        let ids: Vec<u16> = SURAH_ENTRIES.iter().map(|s| s.id).collect();
        Self::for_surah_ids(&ids)
    }

    /// Builds a surah search index restricted to `surah_ids` (in caller order).
    pub fn for_surah_ids(surah_ids: &[u16]) -> Self {
        let valid_ids: Vec<u16> = surah_ids
            .iter()
            .copied()
            .filter(|&id| (1..=114).contains(&id))
            .collect();
        let index = CatalogSearchIndex::new(
            valid_ids.clone(),
            |&id| {
                let Some(entry) = SURAH_ENTRIES.get(usize::from(id - 1)) else {
                    return Vec::new();
                };
                vec![
                    CatalogFieldSpec {
                        texts: vec![entry.name.to_owned()],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: vec![entry.name_arabic.to_owned()],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: vec![entry.translated_name_english.to_owned()],
                        weight: 0.8,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: surah_aliases(id).iter().map(|&s| s.to_owned()).collect(),
                        weight: 0.9,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: surah_name_spellings(id)
                            .iter()
                            .map(|&s| s.to_owned())
                            .collect(),
                        weight: 1.0,
                        article_spellings: true,
                    },
                ]
            },
            |_| 0.0,
            true,
            &[],
        );
        Self {
            surah_ids: valid_ids,
            index,
        }
    }

    /// Searches surahs matching `query`, returning scored 1-based surah IDs.
    pub fn search(
        &self,
        query: &str,
        limit: Option<usize>,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<u16>>> {
        check_cancelled(cancel)?;
        let key = catalog_to_search_key(query);
        let unprefixed = strip_surah_words(&key);
        if is_ascii_digits(&unprefixed) {
            if let Ok(num) = unprefixed.parse::<u16>()
                && self.surah_ids.contains(&num)
            {
                return Ok(vec![CatalogSearchHit {
                    item: num,
                    score: CATALOG_TIER_EXACT,
                }]);
            }
            return Ok(Vec::new());
        }
        let tokens = tokenize_search_key(&unprefixed);
        let numbers: HashSet<u16> = tokens
            .iter()
            .filter(|t| is_ascii_digits(t))
            .filter_map(|t| t.parse::<u16>().ok())
            .collect();

        if numbers.is_empty() && unprefixed == key {
            return self
                .index
                .search(query, limit, CatalogSearchOptions::default(), cancel);
        }

        let text = tokens
            .iter()
            .filter(|t| !is_ascii_digits(t))
            .map(String::as_str)
            .collect::<Vec<_>>()
            .join(" ");
        let hits = self
            .index
            .search(&text, None, CatalogSearchOptions::default(), cancel)?;
        let numbered: Vec<CatalogSearchHit<u16>> = hits
            .iter()
            .filter(|h| numbers.contains(&h.item))
            .cloned()
            .collect();
        let chosen = if numbered.is_empty() { hits } else { numbered };
        Ok(match limit {
            Some(max) => chosen.into_iter().take(max).collect(),
            None => chosen,
        })
    }
}

/// One rewayah entry attached to a [`ReciterSearchDoc`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterSearchRewayah {
    /// Raw API rewayah name (e.g. `"Hafs A'n Assem"`).
    pub raw_name: String,
    /// Raw API style string (e.g. `"murattal"`, `"mojawwad"`, `"molim"`).
    pub style: String,
}

/// Reciter document fed into [`ReciterSearchIndex`] and [`UnifiedCatalogSearch`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReciterSearchDoc {
    pub id: String,
    pub name: String,
    pub name_arabic: Option<String>,
    pub rewayat: Vec<ReciterSearchRewayah>,
}

/// Reciter fuzzy search index matching `utils/search/catalog.ts` `createReciterSearch` & `rankReciters`.
#[derive(Debug, Clone)]
pub struct ReciterSearchIndex {
    index: CatalogSearchIndex<String>,
}

impl ReciterSearchIndex {
    /// Builds a reciter search index over `docs`.
    pub fn new(docs: &[ReciterSearchDoc]) -> Self {
        let featured: HashSet<&str> = CATALOG_FEATURED_RECITER_NAMES.iter().copied().collect();
        let doc_map: HashMap<&str, &ReciterSearchDoc> =
            docs.iter().map(|d| (d.id.as_str(), d)).collect();
        let ids: Vec<String> = docs.iter().map(|d| d.id.clone()).collect();

        let index = CatalogSearchIndex::new(
            ids,
            |id| {
                let Some(doc) = doc_map.get(id.as_str()) else {
                    return Vec::new();
                };
                let ar_display = doc
                    .name_arabic
                    .as_deref()
                    .filter(|s| !s.is_empty())
                    .unwrap_or(doc.name.as_str())
                    .to_owned();
                let raw_names: Vec<String> =
                    doc.rewayat.iter().map(|r| r.raw_name.clone()).collect();
                let display_labels: Vec<String> = doc
                    .rewayat
                    .iter()
                    .map(|r| rewayah_display_label(&r.raw_name).to_owned())
                    .collect();
                // RN indexes the label in the app language. Both are indexed here, so the index
                // needs no language and an Arabic screen finds the label it shows.
                let display_labels_ar: Vec<String> = doc
                    .rewayat
                    .iter()
                    .filter_map(|r| rewayah_display_label_ar(&r.raw_name))
                    .map(str::to_owned)
                    .collect();
                let styles: Vec<String> = doc.rewayat.iter().map(|r| r.style.clone()).collect();
                vec![
                    CatalogFieldSpec {
                        texts: vec![doc.name.clone()],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: vec![ar_display],
                        weight: 1.0,
                        article_spellings: true,
                    },
                    CatalogFieldSpec {
                        texts: raw_names,
                        weight: 0.6,
                        article_spellings: false,
                    },
                    CatalogFieldSpec {
                        texts: display_labels,
                        weight: 0.6,
                        article_spellings: false,
                    },
                    CatalogFieldSpec {
                        texts: display_labels_ar,
                        weight: 0.6,
                        article_spellings: false,
                    },
                    CatalogFieldSpec {
                        texts: styles,
                        weight: 0.4,
                        article_spellings: true,
                    },
                ]
            },
            |id| {
                doc_map
                    .get(id.as_str())
                    .filter(|doc| featured.contains(doc.name.as_str()))
                    .map_or(0.0, |_| 1.0)
            },
            true,
            CATALOG_RECITER_FILLER_WORDS,
        );
        Self { index }
    }

    /// Direct `createReciterSearch().search(query, limit, options)` parity.
    pub fn search(
        &self,
        query: &str,
        limit: Option<usize>,
        options: CatalogSearchOptions,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<String>>> {
        self.index.search(query, limit, options, cancel)
    }

    /// Full `rankReciters(query)` parity: runs normal search and falls back to
    /// `allow_one_missing_word` when 0 hits are returned.
    pub fn rank(
        &self,
        query: &str,
        limit: Option<usize>,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<CatalogSearchHit<String>>> {
        let hits = self
            .index
            .search(query, limit, CatalogSearchOptions::default(), cancel)?;
        if !hits.is_empty() {
            return Ok(hits);
        }
        self.index.search(
            query,
            limit,
            CatalogSearchOptions {
                allow_one_missing_word: true,
            },
            cancel,
        )
    }
}

/// Ranks plain `names` for `query` with the catalog matcher (Arabic folding, accents, typos,
/// wrong keyboard layout) and returns the indices of the matching names, best first. Same as the
/// custom-reciter index in `components/sheets/OrganizeRecitationSheet.tsx`.
pub fn rank_names(
    names: &[String],
    query: &str,
    limit: Option<usize>,
    cancel: Option<&AtomicBool>,
) -> BayaanResult<Vec<usize>> {
    let index = CatalogSearchIndex::new(
        (0..names.len()).collect(),
        |&i: &usize| {
            vec![CatalogFieldSpec {
                texts: names.get(i).cloned().into_iter().collect(),
                weight: 1.0,
                article_spellings: true,
            }]
        },
        |_| 0.0,
        true,
        &[],
    );
    let hits = index.search(query, limit, CatalogSearchOptions::default(), cancel)?;
    Ok(hits.into_iter().map(|hit| hit.item).collect())
}

/// Merged Home / Universal Search catalog hit (`utils/search/catalog.ts` `CatalogSearchResult`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub enum UnifiedCatalogHit {
    Surah { surah_id: u16, score: f64 },
    Reciter { reciter_id: String, score: f64 },
}

impl UnifiedCatalogHit {
    pub fn score(&self) -> f64 {
        match self {
            Self::Surah { score, .. } | Self::Reciter { score, .. } => *score,
        }
    }
}

/// Unified Surahs + Reciters search matching `utils/search/catalog.ts` `createCatalogSearch` 1:1.
#[derive(Debug, Clone)]
pub struct UnifiedCatalogSearch {
    surahs: SurahSearchIndex,
    reciters: ReciterSearchIndex,
}

impl UnifiedCatalogSearch {
    /// Builds a unified catalog search over all 114 surahs and `reciters`.
    pub fn new(reciters: &[ReciterSearchDoc]) -> Self {
        Self {
            surahs: SurahSearchIndex::default_catalog(),
            reciters: ReciterSearchIndex::new(reciters),
        }
    }

    /// Builds a unified catalog search with custom surah IDs and `reciters`.
    pub fn with_surah_ids(surah_ids: &[u16], reciters: &[ReciterSearchDoc]) -> Self {
        Self {
            surahs: SurahSearchIndex::for_surah_ids(surah_ids),
            reciters: ReciterSearchIndex::new(reciters),
        }
    }

    /// Borrows the underlying 114-surah fuzzy index.
    pub fn surahs(&self) -> &SurahSearchIndex {
        &self.surahs
    }

    /// Borrows the underlying reciter fuzzy index.
    pub fn reciters(&self) -> &ReciterSearchIndex {
        &self.reciters
    }

    /// Executes unified catalog search (`createCatalogSearch().search(query)`) with cancellation.
    pub fn search(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<UnifiedCatalogHit>> {
        check_cancelled(cancel)?;
        let surah_hits = self.surahs.search(query, None, cancel)?;
        let key = catalog_to_search_key(query);
        let is_bare_surah_word = !key.is_empty()
            && tokenize_search_key(&key)
                .iter()
                .all(|t| CATALOG_SURAH_WORDS.contains(&t.as_str()));
        if is_ascii_digits(&key) || is_bare_surah_word {
            return Ok(surah_hits
                .into_iter()
                .map(|h| UnifiedCatalogHit::Surah {
                    surah_id: h.item,
                    score: h.score,
                })
                .collect());
        }

        let reciter_hits =
            self.reciters
                .search(query, None, CatalogSearchOptions::default(), cancel)?;
        if surah_hits.is_empty() && reciter_hits.is_empty() {
            let relaxed = self.reciters.search(
                query,
                None,
                CatalogSearchOptions {
                    allow_one_missing_word: true,
                },
                cancel,
            )?;
            return Ok(relaxed
                .into_iter()
                .map(|h| UnifiedCatalogHit::Reciter {
                    reciter_id: h.item,
                    score: h.score,
                })
                .collect());
        }

        let mut merged = Vec::with_capacity(surah_hits.len() + reciter_hits.len());
        for h in surah_hits {
            merged.push(UnifiedCatalogHit::Surah {
                surah_id: h.item,
                score: h.score,
            });
        }
        for h in reciter_hits {
            merged.push(UnifiedCatalogHit::Reciter {
                reciter_id: h.item,
                score: h.score,
            });
        }
        // Stable sort preserves Surahs ahead of Reciters on exact score tie (matching JS Array.sort).
        merged.sort_by(|a, b| b.score().total_cmp(&a.score()));
        Ok(merged)
    }
}
