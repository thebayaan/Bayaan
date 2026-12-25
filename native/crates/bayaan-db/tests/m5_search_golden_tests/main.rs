//! M5 Golden Search Parity Tests — 100% parity against `origin/develop@e7495f2e`
//! across all 459 golden search vectors in `search_golden_vectors.json` +
//! normalization, posting format, DK word spelling, seated hamza, query parsing,
//! fuzzy catalog search (reciters + surahs), and `AtomicBool` cancellation.

mod names;
mod quran_text;
mod roots_and_kinds;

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
