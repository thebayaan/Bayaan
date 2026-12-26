//! Searching, filtering, sorting and summarizing the catalog for browse screens.

use super::*;

/// Sorts reciters A–Z in a single flat run by the displayed name (Arabic or English),
/// ignoring case, accents, diacritics, and punctuation, tie-broken by reciter ID
/// (`utils/sortReciters.ts` `sortRecitersByName`).
pub fn sort_reciters_by_name<'a>(
    reciters: &[&'a CatalogReciter],
    arabic: bool,
) -> Vec<&'a CatalogReciter> {
    let mut keyed: Vec<(String, &'a CatalogReciter)> = reciters
        .iter()
        .map(|&r| (catalog_to_search_key(reciter_display_name(r, arabic)), r))
        .collect();
    keyed.sort_by(|a, b| a.0.cmp(&b.0).then_with(|| a.1.id.cmp(&b.1.id)));
    keyed.into_iter().map(|(_, r)| r).collect()
}

pub(super) fn reciter_to_search_doc(reciter: &CatalogReciter) -> ReciterSearchDoc {
    ReciterSearchDoc {
        id: reciter.id.clone(),
        name: reciter.name.clone(),
        name_arabic: reciter.name_arabic.clone(),
        rewayat: reciter
            .rewayat
            .iter()
            .map(|rw| ReciterSearchRewayah {
                raw_name: rw.raw_name.clone(),
                style: rw.raw_style.clone(),
            })
            .collect(),
    }
}

fn check_cancel(cancel: Option<&AtomicBool>) -> BayaanResult<()> {
    if cancel.is_some_and(|flag| flag.load(Ordering::Relaxed)) {
        return Err(BayaanError::Cancelled);
    }
    Ok(())
}

impl ReciterCatalog {
    /// Exports all reciters as [`ReciterSearchDoc`] values for fuzzy catalog indexing.
    pub fn to_search_docs(&self) -> Vec<ReciterSearchDoc> {
        self.reciters.iter().map(reciter_to_search_doc).collect()
    }

    /// Borrows the prebuilt [`ReciterSearchIndex`] zero-copy (avoids cloning all 224 reciters).
    pub fn reciter_search_index(&self) -> &ReciterSearchIndex {
        self.unified_search.reciters()
    }

    /// Returns a cloned [`ReciterSearchIndex`] built over this catalog.
    pub fn build_reciter_search_index(&self) -> ReciterSearchIndex {
        self.unified_search.reciters().clone()
    }

    /// Returns a cloned [`UnifiedCatalogSearch`] (all 114 surahs + this reciter catalog).
    pub fn build_unified_catalog_search(&self) -> UnifiedCatalogSearch {
        self.unified_search.clone()
    }

    /// Ranks reciters against `query` using the exact `origin/develop` `rankReciters`
    /// fuzzy engine (with automatic `allow_one_missing_word` fallback and cancellation).
    pub fn rank_reciters(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<&CatalogReciter>> {
        check_cancel(cancel)?;
        if query.trim().is_empty() {
            return Ok(self.reciters.iter().collect());
        }
        let hits = self.unified_search.reciters().rank(query, None, cancel)?;
        Ok(hits
            .into_iter()
            .filter_map(|h| self.id_index.get(&h.item).map(|&idx| &self.reciters[idx]))
            .collect())
    }

    /// Ranks a subset `within` of reciters against `query` (`rankReciters(query, within)`).
    pub fn rank_reciters_within<'a>(
        &self,
        query: &str,
        within: &[&'a CatalogReciter],
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<&'a CatalogReciter>> {
        check_cancel(cancel)?;
        if query.trim().is_empty() {
            return Ok(within.to_vec());
        }
        let by_id: HashMap<&str, &'a CatalogReciter> =
            within.iter().map(|&r| (r.id.as_str(), r)).collect();
        let docs: Vec<ReciterSearchDoc> = within.iter().map(|r| reciter_to_search_doc(r)).collect();
        let subset_index = ReciterSearchIndex::new(&docs);
        let hits = subset_index.rank(query, None, cancel)?;
        Ok(hits
            .into_iter()
            .filter_map(|h| by_id.get(h.item.as_str()).copied())
            .collect())
    }

    /// Runs Home / Universal catalog search across all 114 surahs and all reciters
    /// (`createCatalogSearch().search(query)`).
    pub fn search_universal_catalog(
        &self,
        query: &str,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<UnifiedCatalogHit>> {
        self.unified_search.search(query, cancel)
    }

    /// Returns all reciters sorted A–Z by their displayed name (Arabic or English).
    pub fn sorted_by_name(&self, arabic: bool) -> Vec<&CatalogReciter> {
        let refs: Vec<&CatalogReciter> = self.reciters.iter().collect();
        sort_reciters_by_name(&refs, arabic)
    }

    /// Searches and filters reciters using composable [`ReciterFilter`] criteria.
    pub fn search_and_filter(
        &self,
        filter: &ReciterFilter,
        favorite_ids: &HashSet<String>,
    ) -> Vec<&CatalogReciter> {
        let collection_set: Option<HashSet<&str>> = filter.collection.map(|kind| {
            self.collection(kind, None)
                .into_iter()
                .map(|r| r.id.as_str())
                .collect()
        });

        let query_norm = filter
            .query
            .as_deref()
            .map(str::trim)
            .filter(|q| !q.is_empty())
            .map(str::to_lowercase);
        let query_alnum = query_norm.as_deref().map(normalize_alnum);

        let rewayah_slug_filter = filter
            .rewayah_slug
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(|s| normalize_rewayah_slug(s, &self.rewayah_slug_map));

        let mut matched: Vec<&CatalogReciter> = self
            .reciters
            .iter()
            .filter(|reciter| {
                if filter.favorites_only && !favorite_ids.contains(&reciter.id) {
                    return false;
                }
                if let Some(ref coll) = collection_set
                    && !coll.contains(reciter.id.as_str())
                {
                    return false;
                }
                if filter.complete_quran_only && !reciter.has_complete_quran() {
                    return false;
                }
                if filter.has_timestamps_only && !reciter.has_timestamps() {
                    return false;
                }

                // Stream-level predicates: require at least one stream satisfying all
                // active stream filters simultaneously.
                let has_stream_constraints = rewayah_slug_filter.is_some()
                    || filter.mushaf_rewayah.is_some()
                    || filter.style.is_some()
                    || filter.has_surah.is_some();
                if has_stream_constraints {
                    let stream_ok = reciter.rewayat.iter().any(|rw| {
                        if let Some(ref slug) = rewayah_slug_filter
                            && rw.slug != *slug
                            && !rw.slug.starts_with(slug.as_str())
                        {
                            return false;
                        }
                        if let Some(mr) = filter.mushaf_rewayah
                            && rw.mushaf_rewayah != Some(mr)
                        {
                            return false;
                        }
                        if let Some(st) = filter.style
                            && rw.style != st
                        {
                            return false;
                        }
                        if let Some(surah) = filter.has_surah
                            && !rw.has_surah(surah)
                        {
                            return false;
                        }
                        true
                    });
                    if !stream_ok {
                        return false;
                    }
                }

                if let Some(ref q) = query_norm {
                    let alnum = query_alnum.as_deref().unwrap_or("");
                    let name_match = reciter.name.to_lowercase().contains(q)
                        || reciter.slug.contains(q)
                        || (!alnum.is_empty() && normalize_alnum(&reciter.name).contains(alnum))
                        || reciter
                            .name_arabic
                            .as_deref()
                            .is_some_and(|ar| ar.contains(q));
                    let stream_match = reciter.rewayat.iter().any(|rw| {
                        rw.raw_name.to_lowercase().contains(q)
                            || rw.display_name.to_lowercase().contains(q)
                            || rw.slug.contains(q)
                            || rw.raw_style.to_lowercase().contains(q)
                    });
                    if !name_match && !stream_match {
                        return false;
                    }
                }

                true
            })
            .collect();

        match filter.sort {
            ReciterSortOrder::Default => {}
            ReciterSortOrder::NameAsc => {
                matched.sort_by_key(|a| a.name.to_lowercase());
            }
            ReciterSortOrder::SurahCountDesc => {
                matched.sort_by(|a, b| {
                    b.max_surah_count()
                        .cmp(&a.max_surah_count())
                        .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
                });
            }
            ReciterSortOrder::FavoritesFirst => {
                matched.sort_by(|a, b| {
                    let fa = favorite_ids.contains(&a.id);
                    let fb = favorite_ids.contains(&b.id);
                    fb.cmp(&fa)
                        .then_with(|| a.name.to_lowercase().cmp(&b.name.to_lowercase()))
                });
            }
        }

        matched
    }

    /// Returns counts of reciters per canonical rewayah, in [`CANONICAL_REWAYAT_REGISTRY`] order.
    pub fn available_rewayat_summary(&self) -> Vec<RewayahCatalogSummary> {
        let mut counts: HashMap<&str, HashSet<&str>> = HashMap::new();
        for reciter in &self.reciters {
            for rw in &reciter.rewayat {
                counts
                    .entry(rw.slug.as_str())
                    .or_default()
                    .insert(reciter.id.as_str());
            }
        }

        let mut summaries = Vec::new();
        for info in CANONICAL_REWAYAT_REGISTRY {
            let mut reciter_ids: HashSet<&str> = HashSet::new();
            for (slug, set) in &counts {
                if *slug == info.slug
                    || (info.slug == "warsh" && slug.starts_with("warsh-"))
                    || (info.slug == "qalon" && slug.starts_with("qalon-"))
                    || (info.slug == "al-bazzi" && *slug == "al-bazzi-qunbul")
                {
                    reciter_ids.extend(set.iter().copied());
                }
            }
            if !reciter_ids.is_empty() {
                summaries.push(RewayahCatalogSummary {
                    slug: info.slug.to_owned(),
                    display_name: info.display_name.to_owned(),
                    teacher: info.teacher.to_owned(),
                    mushaf_rewayah: info.mushaf_rewayah,
                    reciter_count: reciter_ids.len() as u32,
                });
            }
        }
        summaries
    }

    /// Dynamically derives sorted students present in this catalog for `teacher`
    /// (`develop-ref/components/browse/BrowseReciters.tsx:106-125`).
    pub fn students_for_teacher(&self, teacher: &str) -> Vec<String> {
        let mut students: HashSet<String> = HashSet::new();
        for reciter in &self.reciters {
            for rw in &reciter.rewayat {
                if let Some(resolved) = resolve_rewayat_teacher_student(&rw.raw_name)
                    && resolved.teacher == teacher
                    && !resolved.student.is_empty()
                {
                    students.insert(resolved.student);
                }
            }
        }
        let mut list: Vec<String> = students.into_iter().collect();
        list.sort();
        list
    }

    /// Derives deduplicated rewayah filter chips present in this catalog, ordered by
    /// `ALL_CANONICAL_REWAYAH_SLUGS` with any unresolvable combined entries appended
    /// (`develop-ref/components/browse/FilterModal.tsx:69-100`).
    pub fn available_rewayat_chips(&self) -> Vec<AvailableRewayatChip> {
        let mut counts: HashMap<String, HashSet<&str>> = HashMap::new();
        let mut unresolved_order: Vec<String> = Vec::new();
        let mut unresolved_seen: HashSet<String> = HashSet::new();

        for reciter in &self.reciters {
            for rw in &reciter.rewayat {
                let raw = rw.raw_name.trim();
                if raw.is_empty() {
                    continue;
                }
                if let Some(canonical_id) = resolve_rewayah_id_from_name(raw) {
                    counts
                        .entry(canonical_id.to_owned())
                        .or_default()
                        .insert(reciter.id.as_str());
                } else {
                    if unresolved_seen.insert(raw.to_owned()) {
                        unresolved_order.push(raw.to_owned());
                    }
                    counts
                        .entry(raw.to_owned())
                        .or_default()
                        .insert(reciter.id.as_str());
                }
            }
        }

        let mut chips = Vec::new();
        for &cid in &ALL_CANONICAL_REWAYAH_SLUGS {
            if let Some(reciter_set) = counts.get(cid)
                && !reciter_set.is_empty()
            {
                let (label_en, label_ar) = CANONICAL_REWAYAT_REGISTRY
                    .iter()
                    .find(|e| e.canonical_rewayah_id == Some(cid))
                    .map_or((cid, cid), |e| (e.display_name, e.display_name_ar));
                chips.push(AvailableRewayatChip {
                    key: cid.to_owned(),
                    label_en: label_en.to_owned(),
                    label_ar: label_ar.to_owned(),
                    reciter_count: reciter_set.len() as u32,
                });
            }
        }
        for raw in unresolved_order {
            if let Some(reciter_set) = counts.get(&raw)
                && !reciter_set.is_empty()
            {
                let (label_en, label_ar) = resolve_rewayat_entry(&raw)
                    .map_or((raw.as_str(), raw.as_str()), |e| {
                        (e.display_name, e.display_name_ar)
                    });
                chips.push(AvailableRewayatChip {
                    key: raw.clone(),
                    label_en: label_en.to_owned(),
                    label_ar: label_ar.to_owned(),
                    reciter_count: reciter_set.len() as u32,
                });
            }
        }
        chips
    }

    /// Composable Browse All Reciters filter & sort engine matching `BrowseReciters.tsx:272-361`
    /// and `FilterModal.tsx:39-43` (`Featured`, `Alphabetical`, `Favorites`), using exact
    /// canonical Qira'at teacher/student resolution and cooperative search cancellation.
    pub fn browse_reciters(
        &self,
        filter: &BrowseRecitersFilter,
        favorite_ids: &HashSet<String>,
        arabic: bool,
        cancel: Option<&AtomicBool>,
    ) -> BayaanResult<Vec<&CatalogReciter>> {
        check_cancel(cancel)?;

        let trimmed_query = filter.query.as_deref().map(str::trim).unwrap_or("");
        let search_rank: Option<HashMap<String, usize>> = if !trimmed_query.is_empty() {
            let hits = self
                .unified_search
                .reciters()
                .rank(trimmed_query, None, cancel)?;
            Some(
                hits.into_iter()
                    .enumerate()
                    .map(|(idx, hit)| (hit.item, idx))
                    .collect(),
            )
        } else {
            None
        };

        let mut matched: Vec<&CatalogReciter> = self
            .reciters
            .iter()
            .filter(|reciter| {
                if let Some(surah_id) = filter.surah_id
                    && !reciter.rewayat.iter().any(|rw| rw.has_surah(surah_id))
                {
                    return false;
                }

                if let Some(ref ranks) = search_rank
                    && !ranks.contains_key(&reciter.id)
                {
                    return false;
                }

                if let Some(ref teacher) = filter.teacher {
                    let teacher_ok = reciter.rewayat.iter().any(|rw| {
                        let Some(resolved) = resolve_rewayat_teacher_student(&rw.raw_name) else {
                            return false;
                        };
                        if resolved.teacher != *teacher {
                            return false;
                        }
                        if let Some(ref student) = filter.student {
                            return resolved.student == *student;
                        }
                        true
                    });
                    if !teacher_ok {
                        return false;
                    }
                }

                if !filter.styles.is_empty() {
                    let style_ok = reciter.rewayat.iter().any(|rw| {
                        if rw.style == RecitationStyle::Unknown {
                            return false;
                        }
                        filter.styles.iter().any(|wanted| {
                            let target = RecitationStyle::from_raw(wanted);
                            target != RecitationStyle::Unknown && rw.style == target
                        })
                    });
                    if !style_ok {
                        return false;
                    }
                }

                if !filter.rewayat_chip_keys.is_empty() {
                    let rewayat_ok = reciter.rewayat.iter().any(|rw| {
                        let raw = rw.raw_name.trim();
                        if raw.is_empty() {
                            return false;
                        }
                        let key = resolve_rewayah_id_from_name(raw).unwrap_or(raw);
                        filter.rewayat_chip_keys.iter().any(|k| {
                            k == key
                                || k.eq_ignore_ascii_case(raw)
                                || resolve_rewayat_input(k).is_some_and(|e| {
                                    e.canonical_rewayah_id == Some(key)
                                        || e.canonical_api_name.eq_ignore_ascii_case(raw)
                                })
                        })
                    });
                    if !rewayat_ok {
                        return false;
                    }
                }

                true
            })
            .collect();

        if let Some(ranks) = search_rank {
            matched.sort_by_key(|r| ranks.get(&r.id).copied().unwrap_or(usize::MAX));
            return Ok(matched);
        }

        match filter.sort_by {
            ReciterBrowseSortMode::Alphabetical => Ok(sort_reciters_by_name(&matched, arabic)),
            ReciterBrowseSortMode::Featured => {
                let featured_ids: HashMap<&str, usize> = self
                    .collection(ReciterCollectionKind::Featured, None)
                    .into_iter()
                    .enumerate()
                    .map(|(idx, r)| (r.id.as_str(), idx))
                    .collect();
                let mut sorted = sort_reciters_by_name(&matched, arabic);
                sorted.sort_by(|a, b| {
                    let fa = featured_ids.get(a.id.as_str()).copied();
                    let fb = featured_ids.get(b.id.as_str()).copied();
                    match (fa, fb) {
                        (Some(ia), Some(ib)) => ia.cmp(&ib),
                        (Some(_), None) => std::cmp::Ordering::Less,
                        (None, Some(_)) => std::cmp::Ordering::Greater,
                        (None, None) => std::cmp::Ordering::Equal,
                    }
                });
                Ok(sorted)
            }
            ReciterBrowseSortMode::Favorites => {
                let mut sorted = sort_reciters_by_name(&matched, arabic);
                sorted.sort_by(|a, b| {
                    let fa = favorite_ids.contains(&a.id);
                    let fb = favorite_ids.contains(&b.id);
                    fb.cmp(&fa)
                });
                Ok(sorted)
            }
        }
    }
}
