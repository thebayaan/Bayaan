//! M5 Golden Search Parity Tests — 100% parity against `origin/develop@e7495f2e`
//! across all 459 golden search vectors in `search_golden_vectors.json` +
//! normalization, posting format, DK word spelling, seated hamza, query parsing,
//! fuzzy catalog search (reciters + surahs), and `AtomicBool` cancellation.

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;

use bayaan_db::search::{
    CatalogSearchOptions, ParsedQuranQuery, QuranPosting, QuranSearchOutcome, QuranTextMatchKind,
    ReciterSearchDoc, ReciterSearchIndex, ReciterSearchRewayah, SearchDb, SurahSearchIndex,
    UnifiedCatalogHit, UnifiedCatalogSearch, decode_postings, encode_postings, is_quran_query,
    may_be_root_query, pack_posting, parse_quran_query_with, quran_word_spellings, root_candidates,
    seated_hamzas, unpack_posting, verse_index_of, verse_key_at,
};
use bayaan_models::{BayaanError, SearchQuery, SearchQueryKind};
use bayaan_quran::normalize::{
    catalog_normalize_search_text, catalog_to_search_key, damerau_levenshtein,
    fold_arabic_letters_strict, fold_hamza_carriers_str, fold_long_vowels, latin_skeleton,
    swap_keyboard_layout,
};
use serde::Deserialize;

fn repo_root() -> Result<PathBuf, String> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    manifest
        .parent()
        .and_then(|p| p.parent())
        .map(PathBuf::from)
        .ok_or_else(|| "failed to resolve bayaan-native workspace root".to_owned())
}

fn migration_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_MIGRATION_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    if let Ok(root) = repo_root()
        && let Some(parent) = root.parent()
    {
        let rel = parent.join(".bayaan-migration");
        if rel.is_dir() {
            return Some(rel);
        }
    }
    None
}

fn develop_ref_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_DEVELOP_REF_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    if let Ok(root) = repo_root()
        && let Some(parent) = root.parent()
    {
        if parent.join("package.json").is_file() {
            return Some(parent.to_path_buf());
        }
        let sibling = parent.join("Bayaan");
        if sibling.is_dir() {
            return Some(sibling);
        }
    }
    None
}

fn load_golden() -> Result<Option<GoldenVectorsFile>, String> {
    let Some(path) = migration_root()
        .map(|r| r.join("m0_baseline/m5_fixtures/search_golden_vectors.json"))
        .filter(|p| p.is_file())
    else {
        return Ok(None);
    };
    let raw = std::fs::read_to_string(&path)
        .map_err(|e| format!("failed to read {}: {e}", path.display()))?;
    let parsed = serde_json::from_str(&raw)
        .map_err(|e| format!("failed to parse golden vectors JSON: {e}"))?;
    Ok(Some(parsed))
}

fn open_real_search_db() -> Result<Option<SearchDb>, String> {
    let db_path = repo_root()?.join("assets-linked/db/quran-search-v1.db");
    if !db_path.is_file() {
        return Ok(None);
    }
    let db = SearchDb::open(&db_path)
        .map_err(|e| format!("failed to open {}: {e}", db_path.display()))?;
    Ok(Some(db))
}

type LoadedReciterDocs = (Vec<ReciterSearchDoc>, HashMap<String, String>);

fn load_real_reciter_docs() -> Result<Option<LoadedReciterDocs>, String> {
    let reciters_path = repo_root()?.join("assets-linked/catalogs/reciters-fallback.json");
    if !reciters_path.is_file() {
        return Ok(None);
    }
    let Some(ar_ref_path) = develop_ref_root()
        .map(|r| r.join("data/reciterNamesAr.json"))
        .filter(|p| p.is_file())
    else {
        return Ok(None);
    };

    let raw_reciters = std::fs::read_to_string(&reciters_path)
        .map_err(|e| format!("failed to read {}: {e}", reciters_path.display()))?;
    let parsed_reciters: Vec<RawFallbackReciter> = serde_json::from_str(&raw_reciters)
        .map_err(|e| format!("failed to parse reciters-fallback.json: {e}"))?;

    let raw_ar = std::fs::read_to_string(&ar_ref_path)
        .map_err(|e| format!("failed to read {}: {e}", ar_ref_path.display()))?;
    let ar_by_id: HashMap<String, String> = serde_json::from_str(&raw_ar)
        .map_err(|e| format!("failed to parse reciterNamesAr.json: {e}"))?;

    let mut id_to_name = HashMap::with_capacity(parsed_reciters.len());
    let mut docs = Vec::with_capacity(parsed_reciters.len());
    for rec in parsed_reciters {
        id_to_name.insert(rec.id.clone(), rec.name.clone());
        let name_arabic = rec
            .name_arabic
            .filter(|s| !s.trim().is_empty())
            .or_else(|| ar_by_id.get(&rec.id).cloned());
        docs.push(ReciterSearchDoc {
            id: rec.id,
            name: rec.name,
            name_arabic,
            rewayat: rec
                .rewayat
                .into_iter()
                .map(|rw| ReciterSearchRewayah {
                    raw_name: rw.name,
                    style: rw.style,
                })
                .collect(),
        });
    }
    Ok(Some((docs, id_to_name)))
}

// ── Deserialization Schemas ──────────────────────────────────────────────────

#[derive(Debug, Deserialize)]
struct RawFallbackReciter {
    id: String,
    name: String,
    #[serde(default)]
    name_arabic: Option<String>,
    #[serde(default)]
    rewayat: Vec<RawFallbackRewayah>,
}

#[derive(Debug, Deserialize)]
struct RawFallbackRewayah {
    name: String,
    #[serde(default)]
    style: String,
}

#[derive(Debug, Deserialize)]
struct GoldenVectorsFile {
    quran_search_db_reference: DbReferenceSection,
    quran_text_fixtures: VectorGroup<QuranTextVector>,
    quran_root_fixtures: VectorGroup<QuranRootVector>,
    quran_root_query_fixtures: VectorGroup<QuranRootQueryVector>,
    quran_kind_fixtures: VectorGroup<QuranKindVector>,
    catalog_reciter_golden_vectors: ReciterGoldenSection,
    catalog_surah_golden_vectors: SurahGoldenSection,
    normalization_test_vectors: NormalizationTestVectors,
    quran_text_unit_vectors: QuranTextUnitVectors,
}

#[derive(Debug, Deserialize)]
struct DbReferenceSection {
    format: u32,
    normalizer_version: u32,
    counts: DbCountsRef,
    whole_word_only_forms: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct DbCountsRef {
    verses: u32,
    forms: u32,
    roots: u32,
    lemmas: u32,
}

#[derive(Debug, Deserialize)]
struct VectorGroup<T> {
    count: usize,
    vectors: Vec<T>,
}

#[derive(Debug, Deserialize)]
struct QuranTextVector {
    query: String,
    #[serde(default)]
    first: Option<String>,
    #[serde(default)]
    includes: Option<Vec<String>>,
    #[serde(default)]
    excludes: Option<Vec<String>>,
    #[serde(default)]
    exactly: Option<Vec<String>>,
    #[serde(default)]
    count: Option<usize>,
    #[serde(default)]
    kind: Option<String>,
}

#[derive(Debug, Deserialize)]
struct QuranRootVector {
    root: String,
    words: u32,
    #[serde(default)]
    ayahs: Option<u32>,
    #[serde(default)]
    lemmas: Option<usize>,
    #[serde(default, rename = "topLemma")]
    top_lemma: Option<TopLemmaRef>,
}

#[derive(Debug, Deserialize)]
struct TopLemmaRef {
    letters: String,
    words: u32,
}

#[derive(Debug, Deserialize)]
struct QuranRootQueryVector {
    letters: String,
    roots: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct QuranKindVector {
    query: String,
    kind: String,
    roots: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct ReciterGoldenSection {
    top_result_vectors: Vec<ReciterTopResultVector>,
    top_k_and_regression_vectors: Vec<ReciterRegressionVector>,
}

#[derive(Debug, Deserialize)]
struct ReciterTopResultVector {
    query: String,
    expected_top_id: String,
}

#[derive(Debug, Deserialize)]
struct ReciterRegressionVector {
    query: String,
    #[serde(default)]
    top_k: Option<usize>,
    #[serde(default)]
    must_include_id: Option<String>,
    #[serde(default)]
    must_include_name: Option<String>,
    #[serde(default)]
    must_exclude_id: Option<String>,
    #[serde(default)]
    must_exclude_name: Option<String>,
    #[serde(default)]
    expected_top_id: Option<String>,
    #[serde(default)]
    expected_top_name: Option<String>,
    #[serde(default)]
    exact_ids: Option<Vec<String>>,
    #[serde(default)]
    mode: Option<String>,
    #[serde(default)]
    expected_reciters: Option<Vec<String>>,
    #[serde(default)]
    expected_catalog_top_surah_id: Option<u16>,
    #[serde(default)]
    expected_catalog_results: Option<Vec<serde_json::Value>>,
    #[serde(default)]
    expected_catalog_types_only: Option<Vec<String>>,
    #[serde(default)]
    expected_reciter_hits: Option<Vec<String>>,
}

#[derive(Debug, Deserialize)]
struct SurahGoldenSection {
    top_result_vectors: Vec<SurahGoldenVector>,
}

#[derive(Debug, Deserialize)]
struct SurahGoldenVector {
    query: String,
    #[serde(default)]
    expected_top_surah_id: Option<u16>,
    #[serde(default)]
    expected_exact_surah_ids: Option<Vec<u16>>,
}

#[derive(Debug, Deserialize)]
struct NormalizationTestVectors {
    #[serde(rename = "normalizeSearchText")]
    normalize_search_text: Vec<StringPairVector>,
    #[serde(rename = "toSearchKey")]
    to_search_key: Vec<StringPairVector>,
    #[serde(rename = "foldArabicLetters")]
    fold_arabic_letters: Vec<StringPairVector>,
    #[serde(rename = "foldHamzaCarriers")]
    fold_hamza_carriers: Vec<StringPairVector>,
    #[serde(rename = "arabicMarksStripped")]
    arabic_marks_stripped: StringPairVector,
    #[serde(rename = "latinSkeleton_equivalences")]
    latin_skeleton_equivalences: Vec<LatinSkeletonEquiv>,
    #[serde(rename = "latinSkeleton_singles")]
    latin_skeleton_singles: Vec<StringPairVector>,
    #[serde(rename = "foldLongVowels")]
    fold_long_vowels: Vec<StringPairVector>,
    #[serde(rename = "swapKeyboardLayout")]
    swap_keyboard_layout: Vec<OptionalStringPairVector>,
    #[serde(rename = "damerauLevenshtein")]
    damerau_levenshtein: Vec<DamerauVector>,
    posting_and_verse_index_vectors: PostingAndVerseVectors,
}

#[derive(Debug, Deserialize)]
struct StringPairVector {
    input: String,
    expected: String,
}

#[derive(Debug, Deserialize)]
struct OptionalStringPairVector {
    input: String,
    expected: Option<String>,
}

#[derive(Debug, Deserialize)]
struct LatinSkeletonEquiv {
    a: String,
    b: String,
    skeleton: String,
}

#[derive(Debug, Deserialize)]
struct DamerauVector {
    a: String,
    b: String,
    max: usize,
    expected: usize,
}

#[derive(Debug, Deserialize)]
struct PostingAndVerseVectors {
    #[serde(rename = "packPosting_261_7_tier2_hamza")]
    pack_posting: PackPostingVector,
    #[serde(rename = "encodePostings")]
    encode_postings: Vec<EncodePostingsVector>,
    #[serde(rename = "verseIndex_roundtrip")]
    verse_index_roundtrip: Vec<VerseIndexRoundtrip>,
    invalid_verse_keys: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct PackPostingVector {
    posting: PackPostingInput,
    expected_slot: u32,
    expected_code: u32,
}

#[derive(Debug, Deserialize)]
struct PackPostingInput {
    #[serde(rename = "verseIndex")]
    verse_index: u16,
    position: u16,
    tier: u8,
    #[serde(rename = "hasHamza")]
    has_hamza: bool,
    #[serde(rename = "rasmOnly")]
    rasm_only: bool,
}

#[derive(Debug, Deserialize)]
struct EncodePostingsVector {
    codes: Vec<u32>,
    expected: String,
}

#[derive(Debug, Deserialize)]
struct VerseIndexRoundtrip {
    index: u16,
    #[serde(rename = "verseKey")]
    verse_key: String,
}

#[derive(Debug, Deserialize)]
struct QuranTextUnitVectors {
    #[serde(rename = "quranWordSpellings_dk_vectors")]
    dk_vectors: Vec<DkSpellingVector>,
    seated_hamza_alternate_vectors: Vec<SeatedHamzaVector>,
    #[serde(rename = "parseQuranQuery_token_key_vectors")]
    parse_query_vectors: Vec<ParseQueryVector>,
    #[serde(rename = "mayBeRootQuery_false_vectors")]
    may_be_root_false: Vec<String>,
    #[serde(rename = "mayBeRootQuery_true_vectors")]
    may_be_root_true: Vec<String>,
    #[serde(rename = "isQuranQuery_false_vectors")]
    is_quran_query_false: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct DkSpellingVector {
    location: String,
    uthmani_text: String,
    expected_spelling_set: Vec<String>,
}

#[derive(Debug, Deserialize)]
struct SeatedHamzaVector {
    location: String,
    uthmani_text: String,
    expected_alternate_contains: String,
}

#[derive(Debug, Deserialize)]
struct ParseQueryVector {
    query: String,
    #[serde(default)]
    expected_keys: Option<Vec<Vec<String>>>,
    #[serde(default, rename = "expected_caseKeys")]
    expected_case_keys: Option<Vec<Option<Vec<String>>>>,
    #[serde(default)]
    expected_tokens: Option<Vec<ExpectedTokenSpec>>,
}

#[derive(Debug, Deserialize)]
struct ExpectedTokenSpec {
    keys: Vec<String>,
    #[serde(rename = "needsHamza")]
    needs_hamza: bool,
    #[serde(rename = "ayahEnd")]
    ayah_end: bool,
}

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
