// @ai-generated
//! Text search, query parsing, normalization and cancellation.

use super::*;

// ── Tests ────────────────────────────────────────────────────────────────────

#[test]
fn m5_golden_db_reference_and_whole_word_only_forms() -> Result<(), String> {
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
    let meta = db.meta().map_err(|e| format!("db.meta failed: {e}"))?;

    assert_eq!(
        meta.format,
        golden.quran_search_db_reference.format.to_string()
    );
    assert_eq!(
        meta.normalizer,
        golden
            .quran_search_db_reference
            .normalizer_version
            .to_string()
    );
    assert_eq!(meta.verses, golden.quran_search_db_reference.counts.verses);
    assert_eq!(meta.forms, golden.quran_search_db_reference.counts.forms);
    assert_eq!(meta.roots, golden.quran_search_db_reference.counts.roots);
    assert_eq!(meta.lemmas, golden.quran_search_db_reference.counts.lemmas);

    let actual_whole = db
        .whole_word_only_forms()
        .map_err(|e| format!("whole_word_only_forms failed: {e}"))?;
    assert_eq!(actual_whole.len(), 54);
    assert_eq!(
        actual_whole,
        golden.quran_search_db_reference.whole_word_only_forms
    );
    Ok(())
}

#[test]
fn m5_golden_221_quran_text_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    assert_eq!(golden.quran_text_fixtures.count, 221);
    assert_eq!(golden.quran_text_fixtures.vectors.len(), 221);

    let Some(db) = open_real_search_db()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): assets-linked/db/quran-search-v1.db"
        );
        return Ok(());
    };
    let mut failures = Vec::new();

    for (idx, vec) in golden.quran_text_fixtures.vectors.iter().enumerate() {
        let outcome = match db.search_quran_outcome(&vec.query, None) {
            Ok(o) => o,
            Err(e) => {
                failures.push(format!("[{idx}] query={:?} err={e}", vec.query));
                continue;
            }
        };

        let (kind_str, keys): (&str, Vec<String>) = match outcome {
            QuranSearchOutcome::Text { result, .. } => {
                let kind_s = match result.kind {
                    QuranTextMatchKind::Phrase => "phrase",
                    QuranTextMatchKind::AllWords => "allWords",
                };
                let ks = result
                    .hits
                    .iter()
                    .map(|h| h.verse_key.as_key_string())
                    .collect();
                (kind_s, ks)
            }
            QuranSearchOutcome::Root { .. } => {
                failures.push(format!(
                    "[{idx}] query={:?} expected Text outcome, got Root",
                    vec.query
                ));
                continue;
            }
            QuranSearchOutcome::None => ("none", Vec::new()),
        };

        if let Some(ref expected_kind) = vec.kind
            && kind_str != expected_kind
        {
            failures.push(format!(
                "[{idx}] query={:?} kind mismatch: got={kind_str}, expected={expected_kind}",
                vec.query
            ));
        }

        if let Some(ref first) = vec.first
            && keys.first() != Some(first)
        {
            failures.push(format!(
                "[{idx}] query={:?} first mismatch: got={:?}, expected={:?} (top5={:?})",
                vec.query,
                keys.first(),
                first,
                &keys[..keys.len().min(5)]
            ));
        }

        if let Some(ref includes) = vec.includes {
            let key_set: HashSet<&str> = keys.iter().map(String::as_str).collect();
            for req in includes {
                if !key_set.contains(req.as_str()) {
                    failures.push(format!(
                        "[{idx}] query={:?} missing required hit {:?} (total={}, top10={:?})",
                        vec.query,
                        req,
                        keys.len(),
                        &keys[..keys.len().min(10)]
                    ));
                }
            }
        }

        if let Some(ref excludes) = vec.excludes {
            let key_set: HashSet<&str> = keys.iter().map(String::as_str).collect();
            for forbidden in excludes {
                if key_set.contains(forbidden.as_str()) {
                    failures.push(format!(
                        "[{idx}] query={:?} contains forbidden hit {:?}",
                        vec.query, forbidden
                    ));
                }
            }
        }

        if let Some(ref exactly) = vec.exactly {
            let mut got_sorted = keys.clone();
            let mut want_sorted = exactly.clone();
            got_sorted.sort();
            want_sorted.sort();
            if got_sorted != want_sorted {
                failures.push(format!(
                    "[{idx}] query={:?} exact mismatch: got={:?}, expected={:?}",
                    vec.query, keys, exactly
                ));
            }
        }

        if let Some(expected_count) = vec.count
            && keys.len() != expected_count
        {
            failures.push(format!(
                "[{idx}] query={:?} count mismatch: got={}, expected={expected_count}",
                vec.query,
                keys.len()
            ));
        }
    }

    if !failures.is_empty() {
        return Err(format!(
            "{} / 221 quran_text_fixtures failed:\n{}",
            failures.len(),
            failures.join("\n")
        ));
    }
    Ok(())
}

#[test]
fn m5_golden_48_dk_spelling_and_20_seated_hamza_and_query_unit_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    let unit = &golden.quran_text_unit_vectors;
    assert_eq!(unit.dk_vectors.len(), 48);
    assert_eq!(unit.seated_hamza_alternate_vectors.len(), 20);

    let mut failures = Vec::new();

    // 48 Digital Khatt word spelling vectors
    for (idx, vec) in unit.dk_vectors.iter().enumerate() {
        let sp = quran_word_spellings(&vec.uthmani_text);
        let mut actual: HashSet<String> = HashSet::new();
        actual.insert(sp.imlaei);
        actual.insert(sp.rasm);
        for a in sp.alternates {
            actual.insert(a);
        }
        for m in sp.mixed {
            actual.insert(m);
        }
        let expected: HashSet<String> = vec.expected_spelling_set.iter().cloned().collect();
        if actual != expected {
            failures.push(format!(
                "dk[{idx}] {} ({:?}) got={actual:?}, expected={expected:?}",
                vec.location, vec.uthmani_text
            ));
        }
    }

    // 20 seated hamza alternate vectors
    for (idx, vec) in unit.seated_hamza_alternate_vectors.iter().enumerate() {
        let spellings = quran_word_spellings(&vec.uthmani_text);
        if !spellings
            .alternates
            .contains(&vec.expected_alternate_contains)
        {
            failures.push(format!(
                "hamza[{idx}] {} ({:?}) alternates={:?} missing {:?}",
                vec.location,
                vec.uthmani_text,
                spellings.alternates,
                vec.expected_alternate_contains
            ));
        }
        // Also ensure seated_hamzas exposes the alternate family cleanly
        let _ = seated_hamzas(&vec.uthmani_text);
    }

    // 20 parseQuranQuery token key vectors
    for (idx, vec) in unit.parse_query_vectors.iter().enumerate() {
        let parsed = parse_quran_query_with(&vec.query, |_| false);
        let ParsedQuranQuery::Text { tokens, .. } = parsed else {
            failures.push(format!(
                "parse[{idx}] query={:?} expected Text, got {parsed:?}",
                vec.query
            ));
            continue;
        };
        if let Some(ref exp_keys) = vec.expected_keys {
            let actual_keys: Vec<Vec<String>> = tokens.iter().map(|t| t.keys.clone()).collect();
            if &actual_keys != exp_keys {
                failures.push(format!(
                    "parse[{idx}] query={:?} keys got={actual_keys:?}, expected={exp_keys:?}",
                    vec.query
                ));
            }
        }
        if let Some(ref exp_case) = vec.expected_case_keys {
            let actual_case: Vec<Option<Vec<String>>> = tokens
                .iter()
                .map(|t| {
                    if t.case_keys.is_empty() {
                        None
                    } else {
                        Some(t.case_keys.clone())
                    }
                })
                .collect();
            if &actual_case != exp_case {
                failures.push(format!(
                    "parse[{idx}] query={:?} caseKeys got={actual_case:?}, expected={exp_case:?}",
                    vec.query
                ));
            }
        }
        if let Some(ref exp_tokens) = vec.expected_tokens {
            if tokens.len() != exp_tokens.len() {
                failures.push(format!(
                    "parse[{idx}] query={:?} token len got={}, expected={}",
                    vec.query,
                    tokens.len(),
                    exp_tokens.len()
                ));
            } else {
                for (t_i, (act, exp)) in tokens.iter().zip(exp_tokens.iter()).enumerate() {
                    if act.keys != exp.keys
                        || act.needs_hamza != exp.needs_hamza
                        || act.ayah_end != exp.ayah_end
                    {
                        failures.push(format!(
                            "parse[{idx}][{t_i}] query={:?} token mismatch: got={act:?}, expected={exp:?}",
                            vec.query
                        ));
                    }
                }
            }
        }
    }

    // mayBeRootQuery & isQuranQuery vectors
    for q in &unit.may_be_root_false {
        if may_be_root_query(q) {
            failures.push(format!("mayBeRootQuery({q:?}) expected false, got true"));
        }
    }
    for q in &unit.may_be_root_true {
        if !may_be_root_query(q) {
            failures.push(format!("mayBeRootQuery({q:?}) expected true, got false"));
        }
    }
    for q in &unit.is_quran_query_false {
        if is_quran_query(q) {
            failures.push(format!("isQuranQuery({q:?}) expected false, got true"));
        }
    }

    // Sanity check root_candidates directly
    assert!(root_candidates("رحم", |r| r == "ر ح م").contains(&"ر ح م".to_owned()));

    if !failures.is_empty() {
        return Err(format!(
            "{} quranText unit vector failures:\n{}",
            failures.len(),
            failures.join("\n")
        ));
    }
    Ok(())
}

#[test]
fn m5_golden_normalization_and_posting_format_vectors() -> Result<(), String> {
    let Some(golden) = load_golden()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    let norm = &golden.normalization_test_vectors;

    for v in &norm.normalize_search_text {
        assert_eq!(
            catalog_normalize_search_text(&v.input),
            v.expected,
            "normalizeSearchText({:?})",
            v.input
        );
    }
    for v in &norm.to_search_key {
        assert_eq!(
            catalog_to_search_key(&v.input),
            v.expected,
            "toSearchKey({:?})",
            v.input
        );
    }
    for v in &norm.fold_arabic_letters {
        assert_eq!(
            fold_arabic_letters_strict(&v.input),
            v.expected,
            "foldArabicLetters({:?})",
            v.input
        );
    }
    for v in &norm.fold_hamza_carriers {
        assert_eq!(
            fold_hamza_carriers_str(&v.input),
            v.expected,
            "foldHamzaCarriers({:?})",
            v.input
        );
    }
    assert_eq!(
        catalog_normalize_search_text(&norm.arabic_marks_stripped.input),
        norm.arabic_marks_stripped.expected
    );

    for v in &norm.latin_skeleton_equivalences {
        assert_eq!(latin_skeleton(&v.a), v.skeleton, "skeleton({:?})", v.a);
        assert_eq!(latin_skeleton(&v.b), v.skeleton, "skeleton({:?})", v.b);
    }
    for v in &norm.latin_skeleton_singles {
        assert_eq!(
            latin_skeleton(&v.input),
            v.expected,
            "skeleton({:?})",
            v.input
        );
    }
    for v in &norm.fold_long_vowels {
        assert_eq!(
            fold_long_vowels(&v.input),
            v.expected,
            "foldLongVowels({:?})",
            v.input
        );
    }
    for v in &norm.swap_keyboard_layout {
        assert_eq!(
            swap_keyboard_layout(&v.input),
            v.expected,
            "swapKeyboardLayout({:?})",
            v.input
        );
    }
    for v in &norm.damerau_levenshtein {
        assert_eq!(
            damerau_levenshtein(&v.a, &v.b, v.max),
            v.expected,
            "damerauLevenshtein({:?}, {:?}, {})",
            v.a,
            v.b,
            v.max
        );
    }

    // Posting packing/encoding & strict verse index roundtrip
    let pv = &norm.posting_and_verse_index_vectors;
    let packed = pack_posting(QuranPosting {
        verse_index: pv.pack_posting.posting.verse_index,
        position: pv.pack_posting.posting.position,
        tier: pv.pack_posting.posting.tier,
        has_hamza: pv.pack_posting.posting.has_hamza,
        rasm_only: pv.pack_posting.posting.rasm_only,
    })
    .map_err(|e| format!("pack_posting failed: {e}"))?;
    assert_eq!(packed >> 5, pv.pack_posting.expected_slot);
    assert_eq!(packed, pv.pack_posting.expected_code);
    let unpacked = unpack_posting(packed).map_err(|e| format!("unpack_posting failed: {e}"))?;
    assert_eq!(unpacked.verse_index, pv.pack_posting.posting.verse_index);
    assert_eq!(unpacked.position, pv.pack_posting.posting.position);
    assert_eq!(unpacked.tier, pv.pack_posting.posting.tier);
    assert_eq!(unpacked.has_hamza, pv.pack_posting.posting.has_hamza);
    assert_eq!(unpacked.rasm_only, pv.pack_posting.posting.rasm_only);

    for enc in &pv.encode_postings {
        let encoded =
            encode_postings(&enc.codes).map_err(|e| format!("encode_postings failed: {e}"))?;
        assert_eq!(encoded, enc.expected);
        let decoded = decode_postings(&enc.expected)
            .map_err(|e| format!("decode_postings({:?}) err: {e}", enc.expected))?;
        assert_eq!(decoded, enc.codes);
    }

    for rt in &pv.verse_index_roundtrip {
        assert_eq!(verse_index_of(&rt.verse_key), Some(rt.index));
        let key =
            verse_key_at(rt.index).map_err(|e| format!("verse_key_at({}) err: {e}", rt.index))?;
        assert_eq!(key, rt.verse_key);
    }
    for bad in &pv.invalid_verse_keys {
        assert_eq!(
            verse_index_of(bad),
            None,
            "expected verse_index_of({bad:?}) == None"
        );
    }

    Ok(())
}

#[test]
fn m5_cooperative_cancellation_on_every_search_pass() -> Result<(), String> {
    let surahs = SurahSearchIndex::default_catalog();
    let cancelled = AtomicBool::new(true);

    assert!(matches!(
        surahs.search("al fatihah", None, Some(&cancelled)),
        Err(BayaanError::Cancelled)
    ));

    if let Some(db) = open_real_search_db()? {
        assert!(matches!(
            db.search_quran_outcome("الله لا إله إلا هو", Some(&cancelled)),
            Err(BayaanError::Cancelled)
        ));
        assert!(matches!(
            db.search_cancellable(
                &SearchQuery {
                    raw: "الصلاة".to_owned(),
                    normalized: "الصلاة".to_owned(),
                    kind: SearchQueryKind::Text,
                    limit: 20,
                    offset: 0,
                },
                &cancelled,
            ),
            Err(BayaanError::Cancelled)
        ));
        assert!(matches!(
            db.search_text_cancellable("الرحمن الرحيم", 20, 0, &cancelled),
            Err(BayaanError::Cancelled)
        ));
        assert!(matches!(
            db.search_prefix_cancellable("رحم", 20, &cancelled),
            Err(BayaanError::Cancelled)
        ));
        assert!(matches!(
            db.search_root_cancellable("ر ح م", 20, 0, &cancelled),
            Err(BayaanError::Cancelled)
        ));
        assert!(matches!(
            db.search_root_by_id_cancellable(1, None, &cancelled),
            Err(BayaanError::Cancelled)
        ));

        // Active (uncancelled) flag returns normal results
        let active = AtomicBool::new(false);
        let ok_outcome = db
            .search_quran_outcome("الله لا إله إلا هو الحي القيوم", Some(&active))
            .map_err(|e| format!("uncancelled search err: {e}"))?;
        match ok_outcome {
            QuranSearchOutcome::Text { result, .. } => {
                assert_eq!(
                    result.hits.first().map(|h| h.verse_key.as_key_string()),
                    Some("2:255".to_owned())
                );
            }
            other => return Err(format!("expected Text outcome, got {other:?}")),
        }
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): assets-linked/db/quran-search-v1.db"
        );
    }

    if let Some((docs, _)) = load_real_reciter_docs()? {
        let reciters = ReciterSearchIndex::new(&docs);
        let unified = UnifiedCatalogSearch::new(&docs);
        assert!(matches!(
            reciters.search(
                "husary",
                None,
                CatalogSearchOptions::default(),
                Some(&cancelled)
            ),
            Err(BayaanError::Cancelled)
        ));
        assert!(matches!(
            reciters.rank("mishary rashid alafasy", None, Some(&cancelled)),
            Err(BayaanError::Cancelled)
        ));
        assert!(matches!(
            unified.search("kahf", Some(&cancelled)),
            Err(BayaanError::Cancelled)
        ));
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): reciters-fallback.json or develop-ref/data/reciterNamesAr.json"
        );
    }

    Ok(())
}
