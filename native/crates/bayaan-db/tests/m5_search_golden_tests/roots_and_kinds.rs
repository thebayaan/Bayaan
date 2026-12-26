// @ai-generated
//! Root search and the kind of a query.

use super::*;

#[test]
fn m5_golden_10_quran_root_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    assert_eq!(golden.quran_root_fixtures.count, 10);
    assert_eq!(golden.quran_root_fixtures.vectors.len(), 10);

    let Some(db) = open_real_search_db()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): assets-linked/db/quran-search-v1.db"
        );
        return Ok(());
    };
    let mut failures = Vec::new();

    for (idx, vec) in golden.quran_root_fixtures.vectors.iter().enumerate() {
        let Some(details) = db
            .root_details(&vec.root)
            .map_err(|e| format!("root_details({:?}) err: {e}", vec.root))?
        else {
            failures.push(format!("[{idx}] root={:?} not found", vec.root));
            continue;
        };

        if details.root.root != vec.root {
            failures.push(format!(
                "[{idx}] root mismatch: got={:?}, expected={:?}",
                details.root.root, vec.root
            ));
        }
        if details.root.words != vec.words {
            failures.push(format!(
                "[{idx}] root={:?} words mismatch: got={}, expected={}",
                vec.root, details.root.words, vec.words
            ));
        }
        if let Some(exp_ayahs) = vec.ayahs {
            if details.root.ayahs != exp_ayahs {
                failures.push(format!(
                    "[{idx}] root={:?} ayahs mismatch: got={}, expected={exp_ayahs}",
                    vec.root, details.root.ayahs
                ));
            }
            if details.hits.len() as u32 != exp_ayahs {
                failures.push(format!(
                    "[{idx}] root={:?} hits.len() mismatch: got={}, expected={exp_ayahs}",
                    vec.root,
                    details.hits.len()
                ));
            }
        }
        if let Some(exp_lemmas) = vec.lemmas
            && details.lemmas.len() != exp_lemmas
        {
            failures.push(format!(
                "[{idx}] root={:?} lemmas.len() mismatch: got={}, expected={exp_lemmas}",
                vec.root,
                details.lemmas.len()
            ));
        }
        if let Some(ref exp_top) = vec.top_lemma {
            if let Some(top) = details.lemmas.first() {
                let actual_letters = quran_word_spellings(top.lemma.as_deref().unwrap_or("")).rasm;
                if actual_letters != exp_top.letters {
                    failures.push(format!(
                        "[{idx}] root={:?} topLemma.letters mismatch: got={actual_letters:?} (raw={:?}), expected={:?}",
                        vec.root, top.lemma, exp_top.letters
                    ));
                }
                if top.words != exp_top.words {
                    failures.push(format!(
                        "[{idx}] root={:?} topLemma.words mismatch: got={}, expected={}",
                        vec.root, top.words, exp_top.words
                    ));
                }
            } else {
                failures.push(format!("[{idx}] root={:?} returned 0 lemmas", vec.root));
            }
        }
    }

    if !failures.is_empty() {
        return Err(format!(
            "{} / 10 quran_root_fixtures failed:\n{}",
            failures.len(),
            failures.join("\n")
        ));
    }
    Ok(())
}

#[test]
fn m5_golden_15_quran_root_query_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    assert_eq!(golden.quran_root_query_fixtures.count, 15);
    assert_eq!(golden.quran_root_query_fixtures.vectors.len(), 15);

    let Some(db) = open_real_search_db()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): assets-linked/db/quran-search-v1.db"
        );
        return Ok(());
    };
    let mut failures = Vec::new();

    for (idx, vec) in golden.quran_root_query_fixtures.vectors.iter().enumerate() {
        let actual: Vec<String> = db
            .root_suggestions(&vec.letters)
            .into_iter()
            .map(|r| r.root)
            .collect();
        if actual != vec.roots {
            failures.push(format!(
                "[{idx}] letters={:?} got={:?}, expected={:?}",
                vec.letters, actual, vec.roots
            ));
        }
    }

    if !failures.is_empty() {
        return Err(format!(
            "{} / 15 quran_root_query_fixtures failed:\n{}",
            failures.len(),
            failures.join("\n")
        ));
    }
    Ok(())
}

#[test]
fn m5_golden_13_quran_kind_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    assert_eq!(golden.quran_kind_fixtures.count, 13);
    assert_eq!(golden.quran_kind_fixtures.vectors.len(), 13);

    let Some(db) = open_real_search_db()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): assets-linked/db/quran-search-v1.db"
        );
        return Ok(());
    };
    let mut failures = Vec::new();

    for (idx, vec) in golden.quran_kind_fixtures.vectors.iter().enumerate() {
        let parsed = db.parse_query(&vec.query);
        let (actual_kind, actual_roots): (&str, Vec<String>) = match parsed {
            ParsedQuranQuery::None => ("none", Vec::new()),
            ParsedQuranQuery::Root { letters, .. } => (
                "root",
                db.root_suggestions(&letters)
                    .into_iter()
                    .map(|r| r.root)
                    .collect(),
            ),
            ParsedQuranQuery::Text { root_letters, .. } => (
                "text",
                root_letters
                    .as_deref()
                    .map(|l| db.root_suggestions(l).into_iter().map(|r| r.root).collect())
                    .unwrap_or_default(),
            ),
        };

        if actual_kind != vec.kind {
            failures.push(format!(
                "[{idx}] query={:?} kind mismatch: got={actual_kind}, expected={}",
                vec.query, vec.kind
            ));
        }
        if actual_roots != vec.roots {
            failures.push(format!(
                "[{idx}] query={:?} roots mismatch: got={actual_roots:?}, expected={:?}",
                vec.query, vec.roots
            ));
        }
    }

    if !failures.is_empty() {
        return Err(format!(
            "{} / 13 quran_kind_fixtures failed:\n{}",
            failures.len(),
            failures.join("\n")
        ));
    }
    Ok(())
}

#[test]
fn m5_golden_is_quran_query_and_may_be_root_query_invariants() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    let Some(db) = open_real_search_db()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): assets-linked/db/quran-search-v1.db"
        );
        return Ok(());
    };

    let mut queries: Vec<String> = Vec::new();
    queries.extend(
        golden
            .quran_kind_fixtures
            .vectors
            .iter()
            .map(|v| v.query.clone()),
    );
    queries.extend(
        golden
            .quran_text_fixtures
            .vectors
            .iter()
            .map(|v| v.query.clone()),
    );
    queries.extend(
        golden
            .quran_root_query_fixtures
            .vectors
            .iter()
            .map(|v| v.letters.clone()),
    );
    for extra in ["صفحة 5", "juz 30", "root:", ""] {
        queries.push(extra.to_owned());
    }

    for q in &queries {
        let outcome = db
            .search_quran_outcome(q, None)
            .map_err(|e| format!("search_quran_outcome({q:?}) err: {e}"))?;
        let is_non_none = !matches!(outcome, QuranSearchOutcome::None);
        assert_eq!(
            is_quran_query(q),
            is_non_none,
            "is_quran_query({q:?}) disagreed with search_quran_outcome"
        );
    }

    // Spaced Arabic triples + explicit roots: may_be_root_query must NEVER miss a Root outcome.
    let letters: Vec<char> = "ابتثجحخدذرزسشصضطظعغفقكلمنهوي".chars().collect();
    for (i, &a) in letters.iter().enumerate() {
        for &b in letters.iter().skip(i).take(4) {
            queries.push(format!("{a} {b} م"));
        }
    }
    for extra in ["أ ل م", "ك ت ب ه", "جذر:"] {
        queries.push(extra.to_owned());
    }
    let mut observed_roots = HashSet::new();
    for q in &queries {
        if matches!(db.parse_query(q), ParsedQuranQuery::Root { .. }) {
            observed_roots.insert(q.clone());
            assert!(
                may_be_root_query(q),
                "may_be_root_query({q:?}) returned false for Root query"
            );
        }
    }
    for expected_root_q in ["ر ح م", "root:رحم", "جذر: ر ح م", "أ ل م"] {
        assert!(
            observed_roots.contains(expected_root_q),
            "expected {expected_root_q:?} to classify as Root"
        );
    }
    Ok(())
}
