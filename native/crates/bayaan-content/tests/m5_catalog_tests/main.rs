//! M5 Catalog, 3-Way Surah Sorting, 30 Juz Headers, 224 Reciters + Arabic Names,
//! `RECITER_MERGES`, and 12 Curated System Playlists Parity Tests against
//! `surahs_search_contract_reference.json` and `search_golden_vectors.json`.

mod reciters;
mod surahs;

use std::collections::{HashMap, HashSet};
use std::path::PathBuf;
use std::sync::atomic::AtomicBool;

use bayaan_content::adhkar::BentoColumn;
use bayaan_content::catalog_data::{
    RECITER_EN_KEY_TO_AR, RECITER_NAMES_AR, SYSTEM_PLAYLISTS, SYSTEM_PLAYLISTS_AR,
    estimate_playlist_duration_secs, estimate_surah_duration_secs, system_playlist_arabic_meta,
    system_playlist_by_id, system_playlists_by_column,
};
use bayaan_content::reciters::{
    RECITER_MERGES, ReciterCatalog, best_rewayah_for_surahs, canonical_reciter_id,
    canonical_reciter_slug, reciter_arabic_name_by_id, reciter_arabic_name_for,
    reciter_display_name, remap_merged_reciter_json, remap_merged_reciter_value,
    sort_reciters_by_name, sort_rewayat_for_profile,
};
use bayaan_db::search::UnifiedCatalogHit;
use bayaan_models::{BayaanError, RecitationStyle, RevelationPlace};
use bayaan_quran::catalog::{
    SURAH_ENTRIES, SurahListRow, SurahSortMode, all_30_juz_sections, all_juz_start_pages,
    build_surah_list_items, juz_display_name, juz_start_page, sorted_surah_entries,
    sorted_surah_ids, surah_juz_sections,
};
use bayaan_quran::normalize::catalog_to_search_key;
use serde::Deserialize;
use serde_json::json;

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

fn load_contract_ref() -> Result<Option<ContractReference>, String> {
    let Some(path) = migration_root()
        .map(|r| r.join("m0_baseline/m5_fixtures/surahs_search_contract_reference.json"))
        .filter(|p| p.is_file())
    else {
        return Ok(None);
    };
    let raw = std::fs::read_to_string(&path)
        .map_err(|e| format!("failed to read {}: {e}", path.display()))?;
    let parsed = serde_json::from_str(&raw)
        .map_err(|e| format!("failed to parse contract reference JSON: {e}"))?;
    Ok(Some(parsed))
}

fn load_golden_vectors() -> Result<Option<GoldenCatalogFile>, String> {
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

fn load_real_reciter_catalog() -> Result<Option<ReciterCatalog>, String> {
    let root = repo_root()?;
    let reciters_path = root.join("assets-linked/catalogs/reciters-fallback.json");
    if !reciters_path.is_file() {
        return Ok(None);
    }
    let slugs_path = root.join("assets-linked/catalogs/rewayat-slugs.json");
    let slugs = slugs_path.exists().then_some(slugs_path.as_path());
    let catalog = ReciterCatalog::from_json_files(&reciters_path, slugs)
        .map_err(|e| format!("failed to load reciters catalog: {e}"))?;
    Ok(Some(catalog))
}

// ── Deserialization Schemas ──────────────────────────────────────────────────

#[derive(Debug, Deserialize)]
struct ContractReference {
    mushaf_search_view: MushafSearchRef,
    surahs_view: SurahsViewRef,
    browse_reciters: BrowseRecitersRef,
    system_playlists: SystemPlaylistsRef,
    reciter_merges: ReciterMergesRef,
}

#[derive(Debug, Deserialize)]
struct MushafSearchRef {
    juz_start_pages_1_to_30: Vec<u16>,
}

#[derive(Debug, Deserialize)]
struct SurahsViewRef {
    juz_section_headers: JuzSectionHeadersRef,
    exact_surah_to_juz_1_to_114: HashMap<String, u8>,
    exact_revelation_order: ExactRevelationOrderRef,
}

#[derive(Debug, Deserialize)]
struct JuzSectionHeadersRef {
    distinct_juz_header_count: usize,
    juz_numbers_with_no_starting_surah: Vec<u8>,
    asc_header_breakpoints: Vec<HeaderBreakpointRef>,
    desc_header_breakpoints: Vec<HeaderBreakpointRef>,
}

#[derive(Debug, Deserialize)]
struct HeaderBreakpointRef {
    before_surah_id: u16,
    juz: u8,
}

#[derive(Debug, Deserialize)]
struct ExactRevelationOrderRef {
    surah_count: usize,
    surah_ids_in_revelation_order: Vec<u16>,
    revelation_order_by_surah_id: HashMap<String, u16>,
    surahs_table: Vec<SurahRowRef>,
}

#[derive(Debug, Deserialize)]
struct SurahRowRef {
    id: u16,
    name: String,
    name_arabic: String,
    translated_name_english: String,
    revelation_order: u16,
    revelation_place: String,
    verses_count: u16,
    pages: String,
    bismillah_pre: bool,
}

#[derive(Debug, Deserialize)]
struct BrowseRecitersRef {
    catalog_completeness_and_pagination: CatalogCompletenessRef,
}

#[derive(Debug, Deserialize)]
struct CatalogCompletenessRef {
    fallback_bundle: FallbackBundleRef,
    arabic_names_bundle: ArabicNamesBundleRef,
}

#[derive(Debug, Deserialize)]
struct FallbackBundleRef {
    reciter_count: usize,
    rewayat_entry_count: usize,
}

#[derive(Debug, Deserialize)]
struct ArabicNamesBundleRef {
    entry_count: usize,
}

#[derive(Debug, Deserialize)]
struct SystemPlaylistsRef {
    count: usize,
    duration_estimation_contract: DurationEstimationRef,
    playlists: Vec<SystemPlaylistRef>,
}

#[derive(Debug, Deserialize)]
struct DurationEstimationRef {
    default_unlisted_surah_duration_sec: u32,
    surah_duration_estimates_sec: HashMap<String, u32>,
}

#[derive(Debug, Deserialize)]
struct SystemPlaylistRef {
    id: String,
    column: String,
    order: u8,
    height_multiplier: u8,
    background_color: String,
    surah_ids: Vec<u16>,
    surah_count: usize,
    estimated_duration_sec: u32,
    title_en: String,
    title_ar: String,
    subtitle_en: Option<String>,
    subtitle_ar: Option<String>,
    description_en: String,
    description_ar: String,
}

#[derive(Debug, Deserialize)]
struct ReciterMergesRef {
    merges: Vec<ReciterMergeRef>,
}

#[derive(Debug, Deserialize)]
struct ReciterMergeRef {
    #[serde(rename = "fromId")]
    from_id: String,
    #[serde(rename = "fromSlug")]
    from_slug: String,
    #[serde(rename = "fromName")]
    from_name: String,
    #[serde(rename = "toId")]
    to_id: String,
    #[serde(rename = "toSlug")]
    to_slug: String,
    #[serde(rename = "toName")]
    to_name: String,
}

#[derive(Debug, Deserialize)]
struct GoldenCatalogFile {
    catalog_reciter_golden_vectors: GoldenReciterSection,
    catalog_surah_golden_vectors: GoldenSurahSection,
}

#[derive(Debug, Deserialize)]
struct GoldenReciterSection {
    top_result_vectors: Vec<GoldenReciterTop1>,
    top_k_and_regression_vectors: Vec<GoldenReciterRegression>,
}

#[derive(Debug, Deserialize)]
struct GoldenReciterTop1 {
    query: String,
    expected_top_id: String,
}

#[derive(Debug, Deserialize)]
struct GoldenReciterRegression {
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
struct GoldenSurahSection {
    top_result_vectors: Vec<GoldenSurahTop1>,
}

#[derive(Debug, Deserialize)]
struct GoldenSurahTop1 {
    query: String,
    #[serde(default)]
    expected_top_surah_id: Option<u16>,
    #[serde(default)]
    expected_exact_surah_ids: Option<Vec<u16>>,
}
