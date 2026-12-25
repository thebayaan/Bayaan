// @ai-generated
//! Reciter and surah names.

use super::*;

#[test]
fn m5_golden_33_reciter_top1_and_20_regression_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    assert_eq!(
        golden
            .catalog_reciter_golden_vectors
            .top_result_vectors
            .len(),
        33
    );
    assert_eq!(
        golden
            .catalog_reciter_golden_vectors
            .top_k_and_regression_vectors
            .len(),
        20
    );

    let Some((docs, id_to_name)) = load_real_reciter_docs()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): reciters-fallback.json or develop-ref/data/reciterNamesAr.json"
        );
        return Ok(());
    };
    assert_eq!(docs.len(), 224);
    let reciter_index = ReciterSearchIndex::new(&docs);
    let unified = UnifiedCatalogSearch::new(&docs);

    let mut failures = Vec::new();

    // 33 top-1 reciter vectors
    for (idx, vec) in golden
        .catalog_reciter_golden_vectors
        .top_result_vectors
        .iter()
        .enumerate()
    {
        let hits = reciter_index
            .search(&vec.query, None, CatalogSearchOptions::default(), None)
            .map_err(|e| format!("reciter search {:?} err: {e}", vec.query))?;
        let top_id = hits.first().map(|h| h.item.as_str());
        if top_id != Some(vec.expected_top_id.as_str()) {
            let got_name = top_id.and_then(|id| id_to_name.get(id)).map(String::as_str);
            let exp_name = id_to_name.get(&vec.expected_top_id).map(String::as_str);
            failures.push(format!(
                "top1[{idx}] query={:?} got={top_id:?} ({got_name:?}), expected={:?} ({exp_name:?})",
                vec.query, vec.expected_top_id
            ));
        }
    }

    // 20 top-k & regression vectors
    for (idx, vec) in golden
        .catalog_reciter_golden_vectors
        .top_k_and_regression_vectors
        .iter()
        .enumerate()
    {
        let allow_missing = vec.mode.as_deref() == Some("allowOneMissingWord");
        let reciter_hits = if allow_missing {
            reciter_index
                .rank(&vec.query, None, None)
                .map_err(|e| format!("reciter rank {:?} err: {e}", vec.query))?
        } else {
            reciter_index
                .search(&vec.query, None, CatalogSearchOptions::default(), None)
                .map_err(|e| format!("reciter search {:?} err: {e}", vec.query))?
        };
        let hit_ids: Vec<&str> = reciter_hits.iter().map(|h| h.item.as_str()).collect();
        let hit_names: Vec<&str> = hit_ids
            .iter()
            .filter_map(|id| id_to_name.get(*id).map(String::as_str))
            .collect();

        if let Some(ref exp_top_id) = vec.expected_top_id
            && hit_ids.first().copied() != Some(exp_top_id.as_str())
        {
            failures.push(format!(
                "reg[{idx}] query={:?} expected_top_id={exp_top_id:?}, got={:?}",
                vec.query,
                hit_ids.first()
            ));
        }

        if let Some(ref exp_top_name) = vec.expected_top_name
            && hit_names.first().copied() != Some(exp_top_name.as_str())
        {
            failures.push(format!(
                "reg[{idx}] query={:?} expected_top_name={exp_top_name:?}, got={:?}",
                vec.query,
                hit_names.first()
            ));
        }

        if let Some(ref req_id) = vec.must_include_id {
            let k = vec.top_k.unwrap_or(hit_ids.len());
            let slice = &hit_ids[..hit_ids.len().min(k)];
            if !slice.contains(&req_id.as_str()) {
                failures.push(format!(
                    "reg[{idx}] query={:?} top_{k} missing id {req_id:?}; got={slice:?}",
                    vec.query
                ));
            }
        }

        if let Some(ref req_name) = vec.must_include_name {
            let k = vec.top_k.unwrap_or(hit_names.len());
            let slice = &hit_names[..hit_names.len().min(k)];
            if !slice.contains(&req_name.as_str()) {
                failures.push(format!(
                    "reg[{idx}] query={:?} top_{k} missing name {req_name:?}; got={slice:?}",
                    vec.query
                ));
            }
        }

        if let Some(ref excl_id) = vec.must_exclude_id
            && hit_ids.contains(&excl_id.as_str())
        {
            failures.push(format!(
                "reg[{idx}] query={:?} unexpectedly included id {excl_id:?}",
                vec.query
            ));
        }

        if let Some(ref excl_name) = vec.must_exclude_name
            && hit_names.contains(&excl_name.as_str())
        {
            failures.push(format!(
                "reg[{idx}] query={:?} unexpectedly included name {excl_name:?}",
                vec.query
            ));
        }

        if let Some(ref exact_ids) = vec.exact_ids {
            let expected_refs: Vec<&str> = exact_ids.iter().map(String::as_str).collect();
            if hit_ids != expected_refs {
                failures.push(format!(
                    "reg[{idx}] query={:?} exact_ids mismatch: got={hit_ids:?}, expected={expected_refs:?}",
                    vec.query
                ));
            }
        }

        if let Some(ref exp_reciters) = vec.expected_reciters {
            let ranked = reciter_index
                .rank(&vec.query, None, None)
                .map_err(|e| format!("rank {:?} err: {e}", vec.query))?;
            let ranked_ids: Vec<&str> = ranked.iter().map(|h| h.item.as_str()).collect();
            let expected_refs: Vec<&str> = exp_reciters.iter().map(String::as_str).collect();
            if ranked_ids != expected_refs {
                failures.push(format!(
                    "reg[{idx}] query={:?} expected_reciters={expected_refs:?}, got={ranked_ids:?}",
                    vec.query
                ));
            }
        }

        if vec.expected_catalog_top_surah_id.is_some()
            || vec.expected_catalog_results.is_some()
            || vec.expected_catalog_types_only.is_some()
            || vec.expected_reciter_hits.is_some()
        {
            let catalog_hits = unified
                .search(&vec.query, None)
                .map_err(|e| format!("unified search {:?} err: {e}", vec.query))?;

            if let Some(exp_surah_id) = vec.expected_catalog_top_surah_id {
                match catalog_hits.first() {
                    Some(UnifiedCatalogHit::Surah { surah_id, .. })
                        if *surah_id == exp_surah_id => {}
                    other => failures.push(format!(
                        "reg[{idx}] query={:?} expected catalog top surah {exp_surah_id}, got {other:?}",
                        vec.query
                    )),
                }
            }

            if let Some(ref exp_res) = vec.expected_catalog_results
                && exp_res.is_empty()
                && !catalog_hits.is_empty()
            {
                failures.push(format!(
                    "reg[{idx}] query={:?} expected empty catalog results, got {:?}",
                    vec.query, catalog_hits
                ));
            }

            if let Some(ref exp_types) = vec.expected_catalog_types_only {
                let allowed: HashSet<&str> = exp_types.iter().map(String::as_str).collect();
                if catalog_hits.is_empty() {
                    failures.push(format!(
                        "reg[{idx}] query={:?} expected non-empty catalog hits with types {exp_types:?}",
                        vec.query
                    ));
                }
                for hit in &catalog_hits {
                    let kind = match hit {
                        UnifiedCatalogHit::Surah { .. } => "surah",
                        UnifiedCatalogHit::Reciter { .. } => "reciter",
                    };
                    if !allowed.contains(kind) {
                        failures.push(format!(
                            "reg[{idx}] query={:?} unexpected hit type {kind:?} (allowed={exp_types:?}): {hit:?}",
                            vec.query
                        ));
                    }
                }
            }

            if let Some(ref exp_rec_hits) = vec.expected_reciter_hits {
                let rec_ids: Vec<&str> = catalog_hits
                    .iter()
                    .filter_map(|h| match h {
                        UnifiedCatalogHit::Reciter { reciter_id, .. } => Some(reciter_id.as_str()),
                        UnifiedCatalogHit::Surah { .. } => None,
                    })
                    .collect();
                let exp_refs: Vec<&str> = exp_rec_hits.iter().map(String::as_str).collect();
                if rec_ids != exp_refs {
                    failures.push(format!(
                        "reg[{idx}] query={:?} expected_reciter_hits={exp_refs:?}, got={rec_ids:?}",
                        vec.query
                    ));
                }
            }
        }
    }

    if !failures.is_empty() {
        return Err(format!(
            "{} reciter golden/regression failures:\n{}",
            failures.len(),
            failures.join("\n")
        ));
    }
    Ok(())
}

#[test]
fn m5_golden_79_surah_top1_and_exact_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    assert_eq!(
        golden.catalog_surah_golden_vectors.top_result_vectors.len(),
        79
    );

    let surah_index = SurahSearchIndex::default_catalog();
    let mut failures = Vec::new();

    for (idx, vec) in golden
        .catalog_surah_golden_vectors
        .top_result_vectors
        .iter()
        .enumerate()
    {
        let hits = surah_index
            .search(&vec.query, None, None)
            .map_err(|e| format!("surah search {:?} err: {e}", vec.query))?;
        let ids: Vec<u16> = hits.iter().map(|h| h.item).collect();

        if let Some(exp_top) = vec.expected_top_surah_id
            && ids.first().copied() != Some(exp_top)
        {
            failures.push(format!(
                "[{idx}] query={:?} got top={:?} (top5={:?}), expected={exp_top}",
                vec.query,
                ids.first(),
                &ids[..ids.len().min(5)]
            ));
        }

        if let Some(ref exp_exact) = vec.expected_exact_surah_ids
            && &ids != exp_exact
        {
            failures.push(format!(
                "[{idx}] query={:?} got exact={ids:?}, expected={exp_exact:?}",
                vec.query
            ));
        }
    }

    if !failures.is_empty() {
        return Err(format!(
            "{} / 79 surah golden vectors failed:\n{}",
            failures.len(),
            failures.join("\n")
        ));
    }
    Ok(())
}
