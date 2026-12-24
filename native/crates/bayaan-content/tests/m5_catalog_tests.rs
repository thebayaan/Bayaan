//! M5 Catalog, 3-Way Surah Sorting, 30 Juz Headers, 224 Reciters + Arabic Names,
//! `RECITER_MERGES`, and 12 Curated System Playlists Parity Tests against
//! `surahs_search_contract_reference.json` and `search_golden_vectors.json`.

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

// ── Tests ────────────────────────────────────────────────────────────────────

#[test]
fn m5_all_114_surahs_revelation_order_and_juz_map_exact_parity() -> Result<(), String> {
    let Some(contract) = load_contract_ref()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/surahs_search_contract_reference.json"
        );
        return Ok(());
    };
    let rev = &contract.surahs_view.exact_revelation_order;

    assert_eq!(SURAH_ENTRIES.len(), 114);
    assert_eq!(rev.surah_count, 114);
    assert_eq!(rev.surahs_table.len(), 114);

    for (entry, expected) in SURAH_ENTRIES.iter().zip(rev.surahs_table.iter()) {
        assert_eq!(entry.id, expected.id);
        assert_eq!(entry.name, expected.name);
        assert_eq!(entry.name_arabic, expected.name_arabic);
        assert_eq!(
            entry.translated_name_english,
            expected.translated_name_english
        );
        assert_eq!(entry.revelation_order, expected.revelation_order);
        let place = match entry.revelation_place {
            RevelationPlace::Makkah => "Makkah",
            RevelationPlace::Madinah => "Madinah",
        };
        assert_eq!(place, expected.revelation_place);
        assert_eq!(entry.verses_count, expected.verses_count);
        assert_eq!(
            format!("{}-{}", entry.start_page, entry.end_page),
            expected.pages
        );
        assert_eq!(entry.bismillah_pre, expected.bismillah_pre);

        let key = entry.id.to_string();
        assert_eq!(
            rev.revelation_order_by_surah_id.get(&key).copied(),
            Some(entry.revelation_order)
        );
        assert_eq!(
            contract
                .surahs_view
                .exact_surah_to_juz_1_to_114
                .get(&key)
                .copied(),
            Some(entry.juz_start)
        );
    }

    // 3-way Surah sort order parity
    assert_eq!(
        sorted_surah_ids(SurahSortMode::Asc),
        (1..=114).collect::<Vec<_>>()
    );
    assert_eq!(
        sorted_surah_ids(SurahSortMode::Desc),
        (1..=114).rev().collect::<Vec<_>>()
    );
    assert_eq!(
        sorted_surah_ids(SurahSortMode::Revelation),
        rev.surah_ids_in_revelation_order
    );
    assert_eq!(sorted_surah_entries(SurahSortMode::Revelation)[0].id, 96);
    assert_eq!(sorted_surah_entries(SurahSortMode::Revelation)[113].id, 110);

    Ok(())
}

#[test]
fn m5_30_juz_start_pages_and_28_header_breakpoints_exact_parity() -> Result<(), String> {
    let Some(contract) = load_contract_ref()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/surahs_search_contract_reference.json"
        );
        return Ok(());
    };

    // All 30 Juz start pages
    let expected_pages = &contract.mushaf_search_view.juz_start_pages_1_to_30;
    assert_eq!(expected_pages.len(), 30);
    assert_eq!(all_juz_start_pages().as_slice(), expected_pages.as_slice());

    for (idx, &exp_page) in expected_pages.iter().enumerate() {
        let juz = (idx + 1) as u8;
        let got = juz_start_page(juz).map_err(|e| format!("juz_start_page({juz}) err: {e}"))?;
        assert_eq!(got, exp_page);
    }
    assert!(juz_start_page(0).is_err());
    assert!(juz_start_page(31).is_err());

    // Juz 30 display labels
    assert_eq!(juz_display_name(30, false), "Juz 'Amma");
    assert_eq!(juz_display_name(30, true), "جزء عمّ");
    assert_eq!(juz_display_name(1, false), "Juz 1");
    // @ai-start
    assert_eq!(juz_display_name(1, true), "الجزء ١");
    assert_eq!(juz_display_name(29, true), "الجزء ٢٩");
    // @ai-end

    // All 30 Juz sections are non-empty and carry exact start pages
    let all_30 = all_30_juz_sections();
    assert_eq!(all_30.len(), 30);
    for (idx, sec) in all_30.iter().enumerate() {
        let juz = (idx + 1) as u8;
        assert_eq!(sec.juz, juz);
        assert_eq!(sec.start_page, expected_pages[idx]);
        assert!(!sec.surah_ids.is_empty());
    }
    assert_eq!(all_30[29].label_en, "Juz 'Amma");
    assert_eq!(all_30[29].label_ar, "جزء عمّ");

    // 28 Asc & 28 Desc Juz header breakpoints (Juz 2 & 5 start mid-surah)
    let hdr = &contract.surahs_view.juz_section_headers;
    assert_eq!(hdr.distinct_juz_header_count, 28);

    let asc_sections = surah_juz_sections(SurahSortMode::Asc);
    assert_eq!(asc_sections.len(), 28);
    let asc_bp: Vec<(u16, u8)> = asc_sections
        .iter()
        .filter_map(|s| s.surah_ids.first().map(|&id| (id, s.juz)))
        .collect();
    let exp_asc_bp: Vec<(u16, u8)> = hdr
        .asc_header_breakpoints
        .iter()
        .map(|b| (b.before_surah_id, b.juz))
        .collect();
    assert_eq!(asc_bp, exp_asc_bp);

    let desc_sections = surah_juz_sections(SurahSortMode::Desc);
    assert_eq!(desc_sections.len(), 28);
    let desc_bp: Vec<(u16, u8)> = desc_sections
        .iter()
        .filter_map(|s| s.surah_ids.first().map(|&id| (id, s.juz)))
        .collect();
    let exp_desc_bp: Vec<(u16, u8)> = hdr
        .desc_header_breakpoints
        .iter()
        .map(|b| (b.before_surah_id, b.juz))
        .collect();
    assert_eq!(desc_bp, exp_desc_bp);

    // Juz 2 & 5 have no starting surah
    let asc_juz_set: HashSet<u8> = asc_sections.iter().map(|s| s.juz).collect();
    for &missing_juz in &hdr.juz_numbers_with_no_starting_surah {
        assert!(!asc_juz_set.contains(&missing_juz));
    }

    // Revelation sort never renders Juz headers
    assert!(!SurahSortMode::Revelation.shows_juz_headers());
    assert!(surah_juz_sections(SurahSortMode::Revelation).is_empty());

    // build_surah_list_items: 1-column phone sticky headers vs iPad 2-column juz_starts
    let asc_ids = sorted_surah_ids(SurahSortMode::Asc);
    let phone_asc = build_surah_list_items(&asc_ids, true, 1, true);
    assert_eq!(phone_asc.sticky_indices.len(), 28);
    assert_eq!(phone_asc.items.len(), 114 + 28);
    let mut phone_bp = Vec::new();
    for &idx in &phone_asc.sticky_indices {
        match (&phone_asc.items[idx], &phone_asc.items[idx + 1]) {
            (SurahListRow::JuzHeader { juz, .. }, SurahListRow::SurahRow { surah_ids, .. }) => {
                if let Some(&first_id) = surah_ids.first() {
                    phone_bp.push((first_id, *juz));
                }
            }
            other => return Err(format!("unexpected sticky row pair at {idx}: {other:?}")),
        }
    }
    assert_eq!(phone_bp, exp_asc_bp);

    let ipad_asc = build_surah_list_items(&asc_ids, true, 2, true);
    assert!(ipad_asc.sticky_indices.is_empty());
    assert_eq!(ipad_asc.items.len(), 57);
    let mut ipad_bp = Vec::new();
    for row in &ipad_asc.items {
        if let SurahListRow::SurahRow {
            surah_ids,
            juz_starts: Some(starts),
            ..
        } = row
        {
            for (&sid, &st) in surah_ids.iter().zip(starts.iter()) {
                if let Some(juz) = st {
                    ipad_bp.push((sid, juz));
                }
            }
        }
    }
    assert_eq!(ipad_bp, exp_asc_bp);

    // Card view disables Juz headers
    let card_view = build_surah_list_items(&asc_ids, false, 2, true);
    assert!(card_view.sticky_indices.is_empty());
    assert_eq!(card_view.items.len(), 57);
    assert!(card_view.items.iter().all(|r| matches!(
        r,
        SurahListRow::SurahRow {
            juz_starts: None,
            ..
        }
    )));

    Ok(())
}

#[test]
fn m5_224_reciters_arabic_names_sorting_and_profile_rewayat() -> Result<(), String> {
    let Some(contract) = load_contract_ref()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/surahs_search_contract_reference.json"
        );
        return Ok(());
    };
    let Some(catalog) = load_real_reciter_catalog()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): assets-linked/catalogs/reciters-fallback.json"
        );
        return Ok(());
    };

    let fb = &contract
        .browse_reciters
        .catalog_completeness_and_pagination
        .fallback_bundle;
    let ar_bundle = &contract
        .browse_reciters
        .catalog_completeness_and_pagination
        .arabic_names_bundle;

    // Zero truncation: exact 224 reciters and 268 rewayat streams
    assert_eq!(catalog.len(), fb.reciter_count);
    assert_eq!(catalog.len(), 224);
    let total_rewayat: usize = catalog.all().iter().map(|r| r.rewayat.len()).sum();
    assert_eq!(total_rewayat, fb.rewayat_entry_count);
    assert_eq!(total_rewayat, 268);

    // Static Arabic names table matches authoritative data/reciterNamesAr.json 1:1
    assert_eq!(RECITER_NAMES_AR.len(), ar_bundle.entry_count);
    assert_eq!(RECITER_EN_KEY_TO_AR.len(), 224);
    if let Some(ar_ref_path) = develop_ref_root()
        .map(|r| r.join("data/reciterNamesAr.json"))
        .filter(|p| p.is_file())
    {
        let raw_ar = std::fs::read_to_string(&ar_ref_path)
            .map_err(|e| format!("failed to read {}: {e}", ar_ref_path.display()))?;
        let ref_ar_map: HashMap<String, String> = serde_json::from_str(&raw_ar)
            .map_err(|e| format!("failed to parse reciterNamesAr.json: {e}"))?;
        assert_eq!(ref_ar_map.len(), 224);

        for rec in catalog.all() {
            let expected_ar = ref_ar_map
                .get(&rec.id)
                .ok_or_else(|| format!("missing Arabic name in reference JSON for {}", rec.id))?;
            assert_eq!(
                rec.name_arabic.as_deref(),
                Some(expected_ar.as_str()),
                "CatalogReciter.name_arabic mismatch for {} ({})",
                rec.id,
                rec.name
            );
            assert_eq!(
                reciter_arabic_name_by_id(&rec.id),
                Some(expected_ar.as_str())
            );
            assert_eq!(
                reciter_arabic_name_for("unknown-api-id", &rec.name),
                Some(expected_ar.as_str()),
                "English-name fallback lookup failed for {}",
                rec.name
            );
            assert_eq!(reciter_display_name(rec, false), rec.name.as_str());
            assert_eq!(reciter_display_name(rec, true), expected_ar.as_str());
        }
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): develop-ref/data/reciterNamesAr.json"
        );
    }

    // Merged ID resolves Arabic name transparently
    assert_eq!(
        reciter_arabic_name_by_id("37761060-bd83-4b46-8fec-e71627eb0531"),
        Some("ياسر سلامة")
    );

    // Single-run A-Z sorting in EN and AR
    let sorted_en = catalog.sorted_by_name(false);
    assert_eq!(sorted_en.len(), 224);
    for pair in sorted_en.windows(2) {
        let ka = catalog_to_search_key(reciter_display_name(pair[0], false));
        let kb = catalog_to_search_key(reciter_display_name(pair[1], false));
        assert!(
            (ka.as_str(), pair[0].id.as_str()) <= (kb.as_str(), pair[1].id.as_str()),
            "EN sort violated: {:?} vs {:?}",
            pair[0].name,
            pair[1].name
        );
    }
    let sorted_ar = catalog.sorted_by_name(true);
    assert_eq!(sorted_ar.len(), 224);
    for pair in sorted_ar.windows(2) {
        let ka = catalog_to_search_key(reciter_display_name(pair[0], true));
        let kb = catalog_to_search_key(reciter_display_name(pair[1], true));
        assert!(
            (ka.as_str(), pair[0].id.as_str()) <= (kb.as_str(), pair[1].id.as_str()),
            "AR sort violated: {:?} vs {:?}",
            pair[0].name_arabic,
            pair[1].name_arabic
        );
    }
    // Standalone helper produces identical order
    let all_refs: Vec<_> = catalog.all().iter().collect();
    assert_eq!(
        sort_reciters_by_name(&all_refs, true)
            .iter()
            .map(|r| r.id.as_str())
            .collect::<Vec<_>>(),
        sorted_ar.iter().map(|r| r.id.as_str()).collect::<Vec<_>>()
    );

    // ReciterProfile rewayat sorting: Hafs+Murattal -> Hafs other -> any Murattal -> other
    let hussary = catalog
        .get("3aed26b2-eb4a-4daf-be85-34284d37bc57")
        .ok_or_else(|| "Hussary missing from catalog".to_owned())?;
    let sorted_rw = sort_rewayat_for_profile(&hussary.rewayat);
    assert!(!sorted_rw.is_empty());
    assert_eq!(sorted_rw[0].slug, "hafs");
    assert_eq!(sorted_rw[0].style, RecitationStyle::Murattal);
    // Verify monotonic priority across all multi-rewayah reciters
    for rec in catalog.all() {
        let ordered = sort_rewayat_for_profile(&rec.rewayat);
        let ranks: Vec<u8> = ordered
            .iter()
            .map(
                |rw| match (rw.slug == "hafs", rw.style == RecitationStyle::Murattal) {
                    (true, true) => 0,
                    (true, false) => 1,
                    (false, true) => 2,
                    (false, false) => 3,
                },
            )
            .collect();
        for w in ranks.windows(2) {
            assert!(w[0] <= w[1], "rewayat priority violated for {}", rec.name);
        }
    }

    Ok(())
}

#[test]
fn m5_reciter_catalog_universal_search_golden_parity_and_cancellation() -> Result<(), String> {
    let Some(golden) = load_golden_vectors()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/search_golden_vectors.json"
        );
        return Ok(());
    };
    let Some(catalog) = load_real_reciter_catalog()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): assets-linked/catalogs/reciters-fallback.json"
        );
        return Ok(());
    };

    // All 33 reciter top-1 golden vectors via ReciterCatalog::rank_reciters
    assert_eq!(
        golden
            .catalog_reciter_golden_vectors
            .top_result_vectors
            .len(),
        33
    );
    for vec in &golden.catalog_reciter_golden_vectors.top_result_vectors {
        let ranked = catalog
            .rank_reciters(&vec.query, None)
            .map_err(|e| format!("rank_reciters({:?}) err: {e}", vec.query))?;
        assert_eq!(
            ranked.first().map(|r| r.id.as_str()),
            Some(vec.expected_top_id.as_str()),
            "ReciterCatalog::rank_reciters({:?}) top-1 mismatch",
            vec.query
        );
    }

    // All 20 reciter regression & unified catalog vectors
    for vec in &golden
        .catalog_reciter_golden_vectors
        .top_k_and_regression_vectors
    {
        let use_rank = vec.mode.as_deref() == Some("allowOneMissingWord");
        let reciter_hits = if use_rank {
            catalog
                .rank_reciters(&vec.query, None)
                .map_err(|e| format!("rank_reciters({:?}) err: {e}", vec.query))?
        } else {
            let idx = catalog.build_reciter_search_index();
            let hits = idx
                .search(&vec.query, None, Default::default(), None)
                .map_err(|e| format!("reciter index search({:?}) err: {e}", vec.query))?;
            hits.into_iter()
                .filter_map(|h| catalog.get(&h.item))
                .collect()
        };

        let ids: Vec<&str> = reciter_hits.iter().map(|r| r.id.as_str()).collect();
        let names: Vec<&str> = reciter_hits.iter().map(|r| r.name.as_str()).collect();

        if let Some(ref exp_id) = vec.expected_top_id {
            assert_eq!(
                ids.first().copied(),
                Some(exp_id.as_str()),
                "q={:?}",
                vec.query
            );
        }
        if let Some(ref exp_name) = vec.expected_top_name {
            assert_eq!(
                names.first().copied(),
                Some(exp_name.as_str()),
                "q={:?}",
                vec.query
            );
        }
        if let Some(ref req_id) = vec.must_include_id {
            let k = vec.top_k.unwrap_or(ids.len());
            assert!(
                ids[..ids.len().min(k)].contains(&req_id.as_str()),
                "q={:?}",
                vec.query
            );
        }
        if let Some(ref req_name) = vec.must_include_name {
            let k = vec.top_k.unwrap_or(names.len());
            assert!(
                names[..names.len().min(k)].contains(&req_name.as_str()),
                "q={:?}",
                vec.query
            );
        }
        if let Some(ref excl_id) = vec.must_exclude_id {
            assert!(!ids.contains(&excl_id.as_str()), "q={:?}", vec.query);
        }
        if let Some(ref excl_name) = vec.must_exclude_name {
            assert!(!names.contains(&excl_name.as_str()), "q={:?}", vec.query);
        }
        if let Some(ref exact_ids) = vec.exact_ids {
            let exp: Vec<&str> = exact_ids.iter().map(String::as_str).collect();
            assert_eq!(ids, exp, "q={:?}", vec.query);
        }
        if let Some(ref exp_rec) = vec.expected_reciters {
            let ranked = catalog
                .rank_reciters(&vec.query, None)
                .map_err(|e| format!("rank_reciters({:?}) err: {e}", vec.query))?;
            let r_ids: Vec<&str> = ranked.iter().map(|r| r.id.as_str()).collect();
            let exp: Vec<&str> = exp_rec.iter().map(String::as_str).collect();
            assert_eq!(r_ids, exp, "q={:?}", vec.query);
        }
        if vec.expected_catalog_top_surah_id.is_some()
            || vec.expected_catalog_results.is_some()
            || vec.expected_catalog_types_only.is_some()
            || vec.expected_reciter_hits.is_some()
        {
            let unified = catalog
                .search_universal_catalog(&vec.query, None)
                .map_err(|e| format!("search_universal_catalog({:?}) err: {e}", vec.query))?;
            if let Some(exp_surah) = vec.expected_catalog_top_surah_id {
                assert!(
                    matches!(unified.first(), Some(UnifiedCatalogHit::Surah { surah_id, .. }) if *surah_id == exp_surah),
                    "q={:?} got {:?}",
                    vec.query,
                    unified.first()
                );
            }
            if let Some(ref exp_res) = vec.expected_catalog_results
                && exp_res.is_empty()
            {
                assert!(unified.is_empty(), "q={:?} expected empty", vec.query);
            }
            if let Some(ref exp_types) = vec.expected_catalog_types_only {
                assert!(!unified.is_empty());
                for hit in &unified {
                    let k = match hit {
                        UnifiedCatalogHit::Surah { .. } => "surah",
                        UnifiedCatalogHit::Reciter { .. } => "reciter",
                    };
                    assert!(
                        exp_types.iter().any(|t| t == k),
                        "q={:?} hit={hit:?}",
                        vec.query
                    );
                }
            }
            if let Some(ref exp_rec_hits) = vec.expected_reciter_hits {
                let rec_ids: Vec<&str> = unified
                    .iter()
                    .filter_map(|h| match h {
                        UnifiedCatalogHit::Reciter { reciter_id, .. } => Some(reciter_id.as_str()),
                        UnifiedCatalogHit::Surah { .. } => None,
                    })
                    .collect();
                let exp: Vec<&str> = exp_rec_hits.iter().map(String::as_str).collect();
                assert_eq!(rec_ids, exp, "q={:?}", vec.query);
            }
        }
    }

    // All 79 surah golden vectors via unified search's SurahSearchIndex
    let unified_search = catalog.build_unified_catalog_search();
    for vec in &golden.catalog_surah_golden_vectors.top_result_vectors {
        let hits = unified_search
            .surahs()
            .search(&vec.query, None, None)
            .map_err(|e| format!("surahs.search({:?}) err: {e}", vec.query))?;
        let ids: Vec<u16> = hits.iter().map(|h| h.item).collect();
        if let Some(exp_top) = vec.expected_top_surah_id {
            assert_eq!(ids.first().copied(), Some(exp_top), "q={:?}", vec.query);
        }
        if let Some(ref exp_exact) = vec.expected_exact_surah_ids {
            assert_eq!(&ids, exp_exact, "q={:?}", vec.query);
        }
    }

    // Subset ranking (`rank_reciters_within`)
    let subset: Vec<_> = catalog
        .all()
        .iter()
        .filter(|r| {
            r.id == "3aed26b2-eb4a-4daf-be85-34284d37bc57"
                || r.id == "b3bca7d8-b004-4511-b46e-f3527f6b1f67"
        })
        .collect();
    assert_eq!(subset.len(), 2);
    let within_hits = catalog
        .rank_reciters_within("mishary rashid", &subset, None)
        .map_err(|e| format!("rank_reciters_within err: {e}"))?;
    assert_eq!(
        within_hits.first().map(|r| r.id.as_str()),
        Some("b3bca7d8-b004-4511-b46e-f3527f6b1f67")
    );

    // Cooperative cancellation
    let cancelled = AtomicBool::new(true);
    assert!(matches!(
        catalog.rank_reciters("husary", Some(&cancelled)),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        catalog.rank_reciters_within("husary", &subset, Some(&cancelled)),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        catalog.search_universal_catalog("kahf", Some(&cancelled)),
        Err(BayaanError::Cancelled)
    ));

    Ok(())
}

#[test]
fn m5_reciter_merges_deep_value_and_json_remapping_parity() -> Result<(), String> {
    assert_eq!(RECITER_MERGES.len(), 1);
    let m = &RECITER_MERGES[0];

    if let Some(contract) = load_contract_ref()? {
        assert_eq!(RECITER_MERGES.len(), contract.reciter_merges.merges.len());
        let exp = &contract.reciter_merges.merges[0];
        assert_eq!(m.from_id, exp.from_id);
        assert_eq!(m.from_slug, exp.from_slug);
        assert_eq!(m.from_name, exp.from_name);
        assert_eq!(m.to_id, exp.to_id);
        assert_eq!(m.to_slug, exp.to_slug);
        assert_eq!(m.to_name, exp.to_name);
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m5_fixtures/surahs_search_contract_reference.json"
        );
    }

    assert_eq!(canonical_reciter_id(m.from_id), m.to_id);
    assert_eq!(canonical_reciter_id("unrelated"), "unrelated");
    assert_eq!(canonical_reciter_slug(m.from_slug), m.to_slug);
    assert_eq!(canonical_reciter_slug("unrelated"), "unrelated");

    // Deep value remapping:
    // - whole-string id/slug/name
    // - "<from_id>-" and "<from_id>:" prefixed strings & keys
    // - preserves download filename "001_<from_id>_rw1.mp3"
    // - deduplicates string arrays keeping first-seen order
    // - preserves existing canonical to_id object entry on key collision
    let input = json!({
        "favoriteIds": [m.to_id, m.from_id, "other-id"],
        "slug": m.from_slug,
        "name": m.from_name,
        "trackKeyDash": format!("{}-18-rw1", m.from_id),
        "trackKeyColon": format!("{}:36", m.from_id),
        "localFilename": format!("001_{}_rw1.mp3", m.from_id),
        "prefs": {
            m.from_id: "old-pref",
            m.to_id: "canonical-pref",
            format!("{}:1", m.from_id): "moved-colon-key"
        }
    });

    let (remapped, changed) = remap_merged_reciter_value(input);
    assert!(changed);
    assert_eq!(
        remapped["favoriteIds"],
        json!([m.to_id, "other-id"]),
        "string array must deduplicate preserving order"
    );
    assert_eq!(remapped["slug"], json!(m.to_slug));
    assert_eq!(remapped["name"], json!(m.to_name));
    assert_eq!(
        remapped["trackKeyDash"],
        json!(format!("{}-18-rw1", m.to_id))
    );
    assert_eq!(remapped["trackKeyColon"], json!(format!("{}:36", m.to_id)));
    assert_eq!(
        remapped["localFilename"],
        json!(format!("001_{}_rw1.mp3", m.from_id)),
        "on-disk download filename must stay untouched"
    );
    assert_eq!(
        remapped["prefs"][m.to_id],
        json!("canonical-pref"),
        "existing canonical key must win over merged key"
    );
    assert!(remapped["prefs"].get(m.from_id).is_none());
    assert_eq!(
        remapped["prefs"][format!("{}:1", m.to_id)],
        json!("moved-colon-key")
    );

    // JSON wrapper: fast-path untouched, non-JSON untouched, filename-only untouched, valid JSON remapped
    let untouched = r#"{"reciter":"someone-else"}"#;
    assert_eq!(remap_merged_reciter_json(untouched), untouched);
    let invalid_json = format!("not-json-but-mentions-{}", m.from_id);
    assert_eq!(remap_merged_reciter_json(&invalid_json), invalid_json);
    let filename_only = format!(r#"{{"file":"001_{}_rw.mp3"}}"#, m.from_id);
    assert_eq!(remap_merged_reciter_json(&filename_only), filename_only);

    let json_with_ref = format!(r#"{{"ids":["{}","{}"]}}"#, m.from_id, m.to_id);
    let remapped_json = remap_merged_reciter_json(&json_with_ref);
    let parsed: serde_json::Value = serde_json::from_str(&remapped_json)
        .map_err(|e| format!("failed to parse remapped JSON: {e}"))?;
    assert_eq!(parsed, json!({"ids": [m.to_id]}));

    Ok(())
}

#[test]
fn m5_all_12_system_playlists_localized_durations_and_reciter_resolution() -> Result<(), String> {
    let Some(contract) = load_contract_ref()? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m5_fixtures/surahs_search_contract_reference.json"
        );
        return Ok(());
    };
    let sp = &contract.system_playlists;

    assert_eq!(SYSTEM_PLAYLISTS.len(), sp.count);
    assert_eq!(SYSTEM_PLAYLISTS.len(), 12);
    assert_eq!(SYSTEM_PLAYLISTS_AR.len(), 12);
    assert_eq!(sp.playlists.len(), 12);

    // Duration estimation table parity
    assert_eq!(
        estimate_surah_duration_secs(99),
        sp.duration_estimation_contract
            .default_unlisted_surah_duration_sec
    );
    for (surah_str, &exp_sec) in &sp.duration_estimation_contract.surah_duration_estimates_sec {
        let surah_id = surah_str
            .parse::<u16>()
            .map_err(|e| format!("invalid surah key {surah_str}: {e}"))?;
        assert_eq!(estimate_surah_duration_secs(surah_id), exp_sec);
    }

    // All 12 playlists field-by-field parity (EN + AR + layout + duration)
    for expected in &sp.playlists {
        let actual = system_playlist_by_id(&expected.id)
            .ok_or_else(|| format!("missing playlist {}", expected.id))?;
        let ar = system_playlist_arabic_meta(&expected.id)
            .ok_or_else(|| format!("missing Arabic meta for playlist {}", expected.id))?;

        let actual_col = match actual.column {
            BentoColumn::Left => "left",
            BentoColumn::Right => "right",
        };
        assert_eq!(actual_col, expected.column, "id={}", expected.id);
        assert_eq!(actual.order, expected.order, "id={}", expected.id);
        assert_eq!(
            actual.height_multiplier, expected.height_multiplier,
            "id={}",
            expected.id
        );
        assert_eq!(
            actual.background_color, expected.background_color,
            "id={}",
            expected.id
        );
        assert_eq!(
            actual.surah_ids,
            expected.surah_ids.as_slice(),
            "id={}",
            expected.id
        );
        assert_eq!(
            actual.surah_ids.len(),
            expected.surah_count,
            "id={}",
            expected.id
        );
        assert_eq!(
            estimate_playlist_duration_secs(actual),
            expected.estimated_duration_sec,
            "duration mismatch for id={}",
            expected.id
        );
        assert_eq!(actual.title, expected.title_en, "id={}", expected.id);
        assert_eq!(
            actual.subtitle,
            expected.subtitle_en.as_deref(),
            "id={}",
            expected.id
        );
        assert_eq!(
            actual.description, expected.description_en,
            "id={}",
            expected.id
        );
        assert_eq!(ar.title_ar, expected.title_ar, "id={}", expected.id);
        assert_eq!(
            ar.subtitle_ar,
            expected.subtitle_ar.as_deref(),
            "id={}",
            expected.id
        );
        assert_eq!(
            ar.description_ar, expected.description_ar,
            "id={}",
            expected.id
        );
    }

    // Two-column split (6 left + 6 right, ordered 1..=6 each)
    let (left, right) = system_playlists_by_column();
    assert_eq!(left.len(), 6);
    assert_eq!(right.len(), 6);
    assert_eq!(
        left.iter().map(|p| p.order).collect::<Vec<_>>(),
        vec![1, 2, 3, 4, 5, 6]
    );
    assert_eq!(
        right.iter().map(|p| p.order).collect::<Vec<_>>(),
        vec![1, 2, 3, 4, 5, 6]
    );

    // Playlist reciter resolution succeeds for all 12 curated system playlists on the real 224-reciter catalog
    if let Some(catalog) = load_real_reciter_catalog()? {
        for pl in &SYSTEM_PLAYLISTS {
            let (reciter, stream) = catalog
                .resolve_reciter_for_playlist(pl.surah_ids)
                .ok_or_else(|| format!("failed to resolve reciter for playlist {}", pl.id))?;
            for &sid in pl.surah_ids {
                assert!(
                    stream.has_surah(sid),
                    "resolved stream {} for {} missing surah {sid}",
                    stream.id,
                    pl.id
                );
            }
            assert!(best_rewayah_for_surahs(reciter, pl.surah_ids).is_some());
        }
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): assets-linked/catalogs/reciters-fallback.json"
        );
    }

    Ok(())
}
