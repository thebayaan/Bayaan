//! Milestone 6 (Home 12 Shelves & Adhkar Engine) authoritative contract & fixture tests.
//!
//! Verifies 1:1 parity against optional migration fixtures (`BAYAAN_MIGRATION_DIR`):
//! - `m0_baseline/m6_fixtures/adhkar-data-fingerprints.json`
//! - `m0_baseline/m6_fixtures/adhkar_catalog_reference.json`
//! - `m0_baseline/m6_fixtures/home_adhkar_contract_reference.json`
//! - Production v9 `data/adhkar.json` and `reciters-fallback.json`.

use std::collections::{BTreeMap, HashMap, HashSet};
use std::error::Error;
use std::path::PathBuf;

use bayaan_content::adhkar::{
    ADHKAR_DATA_FINGERPRINTS, ADHKAR_DATA_SHA256_V9, ADHKAR_DATA_VERSION,
    ADHKAR_QURAN_MAPPED_ROW_COUNT, ADHKAR_SESSION_MAX_AGE_MS, AdhkarEngine,
    AdhkarIllustrationTheme, AdhkarPlaybackMode, AdhkarPlaybackStatus, AdhkarSessionEvent,
    BUNDLED_ADHKAR_AUDIO_COUNT, BUNDLED_ADHKAR_EVENING_AUDIO_COUNT,
    BUNDLED_ADHKAR_ILLUSTRATION_COUNT, BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT,
    BUNDLED_EVENING_AUDIO_FILES, BentoColumn, EVENING_AUDIO_OVERRIDE_COUNT,
    EVENING_AUDIO_OVERRIDES, EVENING_VARIANT_ROW_AUDIO_COUNT, EVENING_VARIANT_ROW_AUDIO_FILES,
    PlayAllButtonState, SuperCategorySection, adhkar_copy_text, adhkar_data_sha256,
    adhkar_data_version_for_sha256, adhkar_period_spec, all_adhkar_illustration_keys,
    all_adhkar_illustration_sets, all_bundled_adhkar_audio_files, all_quran_mapped_dhikr_ids,
    has_bundled_adhkar_audio, illustration_key_for_super_category, is_adhkar_session_expired,
    join_quran_span_text, next_adhkar_window_boundary_ms, play_all_button_state,
    reduce_adhkar_session, verify_adhkar_v9_fingerprint, widget_adhkar_period,
};
use bayaan_content::reciters::ReciterCatalog;
use bayaan_content::recommended::{
    ALL_SURAHS_GRADIENT_PALETTE, ALL_SURAHS_HERO_DEFAULT_SEED_ID, ActiveAdhkarSessionSummary,
    BROWSE_ALL_HERO_TILE_COLORS, BayaanNowMode, DEFAULT_HOME_ROW_CONFIG, HERO_THEMES,
    HOME_SHELF_COUNT, HomeCardActionId, HomeCardOptionsInput, HomeCardVariant, HomeFeed,
    HomeFeedOptions, HomePinnedItem, HomePinnedKind, HomeRowConfigEntry, HomeShelfKind,
    LastCompletedRecitation, LocalDayPart, MAX_SITUATIONAL_PICKS, NEW_TO_QURAN_MAX_OPENS,
    RANDOM_RECITATION_DEFAULT_PICKS, SURAH_MESH_PALETTES, bayaan_now_mode_for_time,
    build_home_feed, build_situational_picks, compute_ipad_shelf_layout, format_remaining_time,
    get_home_feed, is_valid_recent_track, last_read_surah_for_page, mesh_palette_for_key,
    mesh_palette_for_surah, mesh_palette_for_surah_hero, pick_hero_theme, pick_random_recitations,
    resolve_home_card_options, seeded_shuffle, surah_of_the_day_for_time,
};
use bayaan_db::{
    DownloadedSurah, FavoriteReciter, FavoriteSurah, ListeningHistoryEntry, ReadingProgress,
    UserDb, UserPlaylist,
};
use bayaan_models::{AdhkarTimeWindow, Bookmark, LocalTimeContext, RewayahId, VerseKey};
use serde_json::Value;

type TestResult = Result<(), Box<dyn Error>>;

fn migration_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_MIGRATION_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(root) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
    {
        let relative = root.join(".bayaan-migration");
        if relative.is_dir() {
            return Some(relative);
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
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(parent) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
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

fn fixtures_dir() -> Option<PathBuf> {
    migration_root()
        .map(|r| r.join("m0_baseline/m6_fixtures"))
        .filter(|p| p.is_dir())
}

fn real_adhkar_json_path() -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let mut candidates = Vec::new();
    if let Some(native_root) = manifest.parent().and_then(|p| p.parent()) {
        candidates.push(native_root.join("assets-linked/catalogs/adhkar.json"));
    }
    if let Some(dev_root) = develop_ref_root() {
        candidates.push(dev_root.join("data/adhkar.json"));
    }
    candidates.into_iter().find(|p| p.is_file())
}

fn real_reciters_json_path() -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let native_root = manifest.parent()?.parent()?;
    let candidate = native_root.join("assets-linked/catalogs/reciters-fallback.json");
    candidate.exists().then_some(candidate)
}

fn load_fixture_json(filename: &str) -> Result<Option<Value>, Box<dyn Error>> {
    let Some(path) = fixtures_dir()
        .map(|d| d.join(filename))
        .filter(|p| p.is_file())
    else {
        return Ok(None);
    };
    let raw = std::fs::read_to_string(&path)?;
    Ok(Some(serde_json::from_str(&raw)?))
}

fn make_time(year: i32, month: u8, day: u8, weekday: u8, hour: u8, minute: u8) -> LocalTimeContext {
    LocalTimeContext {
        year,
        month,
        day,
        weekday,
        hour,
        minute,
        tz_offset_seconds: 0,
    }
}

fn synthetic_reciter_catalog() -> Result<ReciterCatalog, Box<dyn Error>> {
    let json = r#"[
        {
            "id": "rec-mishary",
            "name": "Mishary Alafasi",
            "slug": "mishary-alafasi",
            "rewayat": [
                {
                    "id": "rw-mishary-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/mishary",
                    "surah_total": 114,
                    "surah_list": [1, 2, 18, 36, 55, 67, 112, 113, 114],
                    "has_timestamps": true
                }
            ]
        },
        {
            "id": "rec-qarafi",
            "name": "Abdullah Qarafi",
            "slug": "abdullah-qarafi",
            "rewayat": [
                {
                    "id": "rw-qarafi-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/qarafi",
                    "surah_total": 114,
                    "surah_list": [1, 18, 67]
                }
            ]
        },
        {
            "id": "rec-hussary",
            "name": "Mahmoud Khalil Al-Hussary",
            "slug": "mahmoud-khalil-al-hussary",
            "rewayat": [
                {
                    "id": "rw-hussary-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/hussary-hafs",
                    "surah_total": 114,
                    "surah_list": [1, 2, 18, 67],
                    "has_timestamps": true
                },
                {
                    "id": "rw-hussary-warsh",
                    "name": "Warsh A'n Nafi'",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/hussary-warsh",
                    "surah_total": 114,
                    "surah_list": [1, 2, 18, 67]
                }
            ]
        },
        {
            "id": "rec-basfar",
            "name": "Albaraa Basfar",
            "slug": "albaraa-basfar",
            "rewayat": [
                {
                    "id": "rw-basfar-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/basfar",
                    "surah_total": 114,
                    "surah_list": [1, 18, 67]
                }
            ]
        },
        {
            "id": "rec-bandar",
            "name": "Bandar Balilah",
            "slug": "bandar-balilah",
            "rewayat": [
                {
                    "id": "rw-bandar-hafs",
                    "name": "Hafs A'n Assem",
                    "style": "Murattal",
                    "server": "https://cdn.example.com/bandar",
                    "surah_total": 114,
                    "surah_list": [1, 18, 67]
                }
            ]
        }
    ]"#;
    Ok(ReciterCatalog::from_json_str(json, None)?)
}

#[test]
fn m6_adhkar_v9_fingerprint_and_exact_catalog_counts() -> TestResult {
    let Some(fingerprints) = load_fixture_json("adhkar-data-fingerprints.json")? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m6_fixtures/adhkar-data-fingerprints.json"
        );
        return Ok(());
    };
    let Some(catalog_ref) = load_fixture_json("adhkar_catalog_reference.json")? else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m6_fixtures/adhkar_catalog_reference.json"
        );
        return Ok(());
    };
    let Some(adhkar_path) = real_adhkar_json_path() else {
        eprintln!("skipping external fixture test (path not present in CI): adhkar.json");
        return Ok(());
    };
    let raw_json = std::fs::read_to_string(&adhkar_path)?;

    // 1. Verify all 4 historical pinned fingerprints match adhkar-data-fingerprints.json
    for &(version, fp) in &ADHKAR_DATA_FINGERPRINTS {
        let key = version.to_string();
        assert_eq!(fingerprints[key.as_str()].as_str(), Some(fp));
        assert_eq!(adhkar_data_version_for_sha256(fp), Some(version));
    }

    // 2. Verify exact v9 SHA-256 fingerprint
    let verified_sha = verify_adhkar_v9_fingerprint(&raw_json)?;
    assert_eq!(verified_sha, ADHKAR_DATA_SHA256_V9);
    assert_eq!(
        verified_sha,
        "4e4a564618f2b11aabf89d574329dd71ef7fabaf06f059fb937239097c1c1291"
    );
    assert_eq!(
        catalog_ref["source_verifications"]["data_adhkar_json"]["sha256"].as_str(),
        Some(ADHKAR_DATA_SHA256_V9)
    );
    assert_eq!(ADHKAR_DATA_VERSION, 9);

    // Reject tampered payload
    let tampered = format!("{raw_json} ");
    assert!(AdhkarEngine::from_json_str_verified_v9(&tampered).is_err());

    // 3. Load verified v9 catalog and check exact counts: 29 / 13 / 16 / 134 / 412
    let engine = AdhkarEngine::from_json_file_verified_v9(&adhkar_path)?;
    assert!(engine.is_verified_v9());
    assert_eq!(engine.verified_data_version(), Some(9));
    assert_eq!(engine.source_sha256(), Some(ADHKAR_DATA_SHA256_V9));

    let verified_counts = &catalog_ref["verified_counts"];
    assert_eq!(
        engine.super_categories().len() as u64,
        verified_counts["super_categories_total"]
            .as_u64()
            .unwrap_or(0)
    );
    assert_eq!(engine.super_categories().len(), 29);
    assert_eq!(
        engine
            .super_categories_by_section(SuperCategorySection::Main)
            .len(),
        13
    );
    assert_eq!(
        engine
            .super_categories_by_section(SuperCategorySection::Other)
            .len(),
        16
    );
    assert_eq!(engine.categories().len(), 134);
    assert_eq!(engine.all_adhkar().len(), 412);
    assert_eq!(engine.meta().total_categories, 134);
    assert_eq!(engine.meta().total_duas, 412);

    // 4. Verify repeat-count distribution (28 items with repeat_count > 1)
    let mut dist: BTreeMap<u16, u64> = BTreeMap::new();
    let mut repeat_gt_1 = 0usize;
    for item in engine.all_adhkar() {
        *dist.entry(item.repeat_count).or_insert(0) += 1;
        if item.repeat_count > 1 {
            repeat_gt_1 += 1;
        }
    }
    assert_eq!(repeat_gt_1, 28);
    assert_eq!(dist.get(&1).copied(), Some(384));
    assert_eq!(dist.get(&3).copied(), Some(12));
    assert_eq!(dist.get(&4).copied(), Some(2));
    assert_eq!(dist.get(&7).copied(), Some(2));
    assert_eq!(dist.get(&10).copied(), Some(4));
    assert_eq!(dist.get(&33).copied(), Some(2));
    assert_eq!(dist.get(&100).copied(), Some(6));

    // 5. Verify exact interleaved bento order for Main (13) and Other (16)
    let main_interleaved: Vec<&str> = engine
        .bento_interleaved(SuperCategorySection::Main)
        .into_iter()
        .map(|sc| sc.id.as_str())
        .collect();
    let expected_main: Vec<&str> =
        catalog_ref["super_category_bento_interleaved_order"]["main_row_major_ids"]
            .as_array()
            .ok_or("missing main_row_major_ids")?
            .iter()
            .filter_map(Value::as_str)
            .collect();
    assert_eq!(main_interleaved, expected_main);

    let other_interleaved: Vec<&str> = engine
        .bento_interleaved(SuperCategorySection::Other)
        .into_iter()
        .map(|sc| sc.id.as_str())
        .collect();
    let expected_other: Vec<&str> =
        catalog_ref["super_category_bento_interleaved_order"]["other_row_major_ids"]
            .as_array()
            .ok_or("missing other_row_major_ids")?
            .iter()
            .filter_map(Value::as_str)
            .collect();
    assert_eq!(other_interleaved, expected_other);

    // 6. Verify every single one of the 29 super-categories matches fixture verbatim
    let ref_supers = catalog_ref["super_categories"]
        .as_array()
        .ok_or("missing super_categories")?;
    assert_eq!(ref_supers.len(), 29);
    for ref_sc in ref_supers {
        let id = ref_sc["id"].as_str().ok_or("missing sc id")?;
        let sc = engine
            .super_category(id)
            .ok_or_else(|| format!("missing super category '{id}'"))?;
        assert_eq!(sc.title.as_str(), ref_sc["title"].as_str().unwrap_or(""));
        assert_eq!(
            sc.arabic_title.as_str(),
            ref_sc["arabic_title"].as_str().unwrap_or("")
        );
        assert_eq!(sc.color.as_str(), ref_sc["color"].as_str().unwrap_or(""));
        assert_eq!(
            u64::from(sc.height_multiplier),
            ref_sc["height_multiplier"].as_u64().unwrap_or(0)
        );
        let expected_col = match ref_sc["column"].as_str().unwrap_or("") {
            "left" => BentoColumn::Left,
            _ => BentoColumn::Right,
        };
        assert_eq!(sc.column, expected_col);
        assert_eq!(
            u64::from(sc.sort_order),
            ref_sc["sort_order"].as_u64().unwrap_or(999)
        );
        let expected_cats: Vec<&str> = ref_sc["category_ids"]
            .as_array()
            .ok_or("missing category_ids")?
            .iter()
            .filter_map(Value::as_str)
            .collect();
        let actual_cats: Vec<&str> = sc.category_ids.iter().map(String::as_str).collect();
        assert_eq!(
            actual_cats, expected_cats,
            "category_ids mismatch for '{id}'"
        );

        let resolved = engine
            .adhkar_for_super_category(id)
            .ok_or_else(|| format!("failed to resolve '{id}'"))?;
        assert_eq!(
            u64::from(resolved.total_items),
            ref_sc["resolved_dhikr_count"].as_u64().unwrap_or(0),
            "resolved_dhikr_count mismatch for '{id}'"
        );
        assert_eq!(sc.item_count, resolved.total_items);
    }

    // Explicitly check "home" includes category "132" (v8/v9 fix -> 6 items)
    let home_sc = engine.super_category("home").ok_or("missing home")?;
    assert!(home_sc.category_ids.iter().any(|c| c == "132"));
    assert_eq!(home_sc.item_count, 6);

    // 7. Verify all 412 dhikr items match fixture index including arabic SHA-256
    let ref_items = catalog_ref["dhikr_items_index"]
        .as_array()
        .ok_or("missing dhikr_items_index")?;
    assert_eq!(ref_items.len(), 412);
    for ref_item in ref_items {
        let id = ref_item["id"].as_str().ok_or("missing item id")?;
        let entry = engine
            .dhikr(id)
            .ok_or_else(|| format!("missing dhikr '{id}'"))?;
        assert_eq!(
            entry.category_id.as_str(),
            ref_item["category_id"].as_str().unwrap_or("")
        );
        assert_eq!(
            u64::from(entry.order_index),
            ref_item["order_index"].as_u64().unwrap_or(9999)
        );
        assert_eq!(
            u64::from(entry.repeat_count),
            ref_item["repeat_count"].as_u64().unwrap_or(0)
        );
        assert_eq!(entry.audio_file.as_deref(), ref_item["audio_file"].as_str());
        assert_eq!(
            adhkar_data_sha256(&entry.arabic).as_str(),
            ref_item["arabic_sha256"].as_str().unwrap_or(""),
            "arabic_sha256 mismatch for dhikr '{id}'"
        );
    }

    Ok(())
}

#[test]
fn m6_adhkar_425_bundled_mp3s_19_evening_13_overrides_and_play_all_queue() -> TestResult {
    // 1. Exact bundled MP3 registry counts (425 = 406 regular + 19 evening)
    assert_eq!(BUNDLED_ADHKAR_AUDIO_COUNT, 425);
    assert_eq!(BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT, 406);
    assert_eq!(BUNDLED_ADHKAR_EVENING_AUDIO_COUNT, 19);
    assert_eq!(EVENING_AUDIO_OVERRIDE_COUNT, 13);
    assert_eq!(EVENING_VARIANT_ROW_AUDIO_COUNT, 6);

    let all_files = all_bundled_adhkar_audio_files();
    assert_eq!(all_files.len(), 425);
    let actual_set: HashSet<String> = all_files.into_iter().collect();
    assert_eq!(actual_set.len(), 425);

    // Reject invalid audio filenames
    assert!(!has_bundled_adhkar_audio("adhkar_0.mp3"));
    assert!(!has_bundled_adhkar_audio("adhkar_01.mp3"));
    assert!(!has_bundled_adhkar_audio("adhkar_407.mp3"));
    assert!(!has_bundled_adhkar_audio("adhkar_evening_96.mp3"));
    assert!(!has_bundled_adhkar_audio("adhkar_evening_97.mp3"));

    let catalog_ref = load_fixture_json("adhkar_catalog_reference.json")?;
    if let Some(ref catalog_ref) = catalog_ref {
        let ref_mp3s: HashSet<String> = catalog_ref["bundled_audio_mp3_files"]["filenames"]
            .as_array()
            .ok_or("missing bundled_audio_mp3_files.filenames")?
            .iter()
            .filter_map(|v| v.as_str().map(str::to_owned))
            .collect();
        assert_eq!(ref_mp3s.len(), 425);
        assert_eq!(actual_set, ref_mp3s);
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m6_fixtures/adhkar_catalog_reference.json"
        );
    }

    let Some(adhkar_path) = real_adhkar_json_path() else {
        eprintln!("skipping external fixture check (path not present in CI): adhkar.json");
        return Ok(());
    };
    let engine = AdhkarEngine::from_json_file_verified_v9(adhkar_path)?;

    // 2. Full catalog audio audit must report zero missing, zero unbundled, zero unreferenced
    let audit = engine.audit_bundled_audio();
    assert_eq!(audit.total_bundled_mp3s, 425);
    assert_eq!(audit.regular_mp3s, 406);
    assert_eq!(audit.evening_mp3s, 19);
    assert_eq!(audit.active_evening_overrides, 13);
    assert_eq!(audit.evening_variant_row_mp3s, 6);
    assert_eq!(audit.referenced_unique_mp3s, 425);
    assert!(audit.dhikr_with_missing_audio_file.is_empty());
    assert!(audit.unbundled_referenced_files.is_empty());
    assert!(audit.unreferenced_bundled_files.is_empty());

    // 3. Verify all 13 active evening overrides + 6 evening-variant rows + 96/97 exceptions
    let ref_overrides = catalog_ref
        .as_ref()
        .map(|c| {
            c["evening_audio_overrides"]["super_category_audio_overrides"]["evening-adhkar"]
                .as_object()
                .ok_or("missing evening overrides")
        })
        .transpose()?;
    if let Some(ref_overrides) = ref_overrides {
        assert_eq!(ref_overrides.len(), 13);
    }

    for &(dhikr_id, expected_evening_file) in &EVENING_AUDIO_OVERRIDES {
        if let Some(ref_overrides) = ref_overrides {
            assert_eq!(
                ref_overrides.get(dhikr_id).and_then(Value::as_str),
                Some(expected_evening_file)
            );
        }
        let morning_res = engine
            .resolve_audio_detailed(dhikr_id, Some("morning-adhkar"))
            .ok_or("morning resolve failed")?;
        assert!(!morning_res.is_override);
        assert!(morning_res.is_bundled);
        assert!(!morning_res.is_evening_file);
        assert_eq!(
            morning_res.audio_file.as_deref(),
            Some(format!("adhkar_{dhikr_id}.mp3").as_str())
        );

        let evening_res = engine
            .resolve_audio_detailed(dhikr_id, Some("evening-adhkar"))
            .ok_or("evening resolve failed")?;
        assert!(evening_res.is_override);
        assert!(evening_res.is_bundled);
        assert!(evening_res.is_evening_file);
        assert_eq!(
            evening_res.audio_file.as_deref(),
            Some(expected_evening_file)
        );

        let simple_ref = engine
            .resolve_audio(dhikr_id, Some("evening-adhkar"))
            .ok_or("simple audio resolve failed")?;
        assert!(simple_ref.is_bundled());
        assert!(simple_ref.is_evening_audio());
        assert_eq!(
            simple_ref.audio_file.as_deref(),
            Some(expected_evening_file)
        );
    }

    for &(dhikr_id, expected_evening_file) in &EVENING_VARIANT_ROW_AUDIO_FILES {
        let res = engine
            .resolve_audio_detailed(dhikr_id, Some("evening-adhkar"))
            .ok_or("evening variant resolve failed")?;
        assert!(!res.is_override);
        assert!(res.is_bundled);
        assert!(res.is_evening_file);
        assert_eq!(res.audio_file.as_deref(), Some(expected_evening_file));
    }

    // Shared exceptions 96 & 97 have NO evening override
    for (id, expected) in [("96", "adhkar_96.mp3"), ("97", "adhkar_97.mp3")] {
        let res = engine
            .resolve_audio_detailed(id, Some("evening-adhkar"))
            .ok_or("exception resolve failed")?;
        assert!(!res.is_override);
        assert!(res.is_bundled);
        assert!(!res.is_evening_file);
        assert_eq!(res.audio_file.as_deref(), Some(expected));
    }

    // 4. Play-All queue generation for morning (23), evening (21 with overrides), and saved
    let morning_q = engine
        .build_play_all_queue_for_super_category("morning-adhkar")
        .ok_or("morning queue")?;
    assert_eq!(morning_q.items.len(), 23);
    assert_eq!(morning_q.playable_count, 23);
    assert_eq!(morning_q.first_playable_index, Some(0));
    assert_eq!(morning_q.items[0].dhikr_id, "75");
    assert_eq!(
        morning_q.items[0].audio_file.as_deref(),
        Some("adhkar_75.mp3")
    );
    assert!(!morning_q.items[0].preview.is_empty());

    let evening_q = engine
        .build_play_all_queue_for_super_category("evening-adhkar")
        .ok_or("evening queue")?;
    assert_eq!(evening_q.items.len(), 21);
    assert_eq!(evening_q.playable_count, 21);
    assert_eq!(evening_q.items[0].dhikr_id, "75");
    assert_eq!(
        evening_q.items[0].audio_file.as_deref(),
        Some("adhkar_evening_75.mp3")
    );
    let evening_mp3_count = evening_q
        .items
        .iter()
        .filter(|i| {
            i.audio_file
                .as_deref()
                .is_some_and(|f| BUNDLED_EVENING_AUDIO_FILES.contains(&f))
        })
        .count();
    assert_eq!(evening_mp3_count, 19);

    // Saved adhkar queue from UserDb (newest first)
    let user_db = UserDb::open_in_memory()?;
    user_db.add_favorite_dhikr("75", 1_000)?;
    user_db.add_favorite_dhikr("quranic-1", 2_000)?;
    let saved_q = engine.build_play_all_queue_for_saved_db(&user_db)?;
    assert_eq!(saved_q.list_id, "saved");
    assert_eq!(saved_q.items.len(), 2);
    assert_eq!(saved_q.items[0].dhikr_id, "quranic-1");
    assert_eq!(saved_q.items[1].dhikr_id, "75");

    // 5. Pure Play-All session state machine (auto-advance, pause/resume, swipe vs skip, single loop)
    let mut session = reduce_adhkar_session(
        None,
        AdhkarSessionEvent::PressPlayAll {
            queue: evening_q.clone(),
        },
        10_000,
    );
    assert_eq!(
        play_all_button_state(session.as_ref(), "evening-adhkar"),
        PlayAllButtonState::Playing
    );
    assert_eq!(
        play_all_button_state(session.as_ref(), "morning-adhkar"),
        PlayAllButtonState::Idle
    );
    let tok1 = session.as_ref().map(|s| s.track_token).unwrap_or(0);
    session = reduce_adhkar_session(
        session,
        AdhkarSessionEvent::PlayStarted { token: tok1 },
        10_100,
    );
    assert_eq!(
        session.as_ref().map(|s| s.status),
        Some(AdhkarPlaybackStatus::Playing)
    );
    // TrackEnded advances to index 1 ("76" -> adhkar_evening_76.mp3)
    session = reduce_adhkar_session(
        session,
        AdhkarSessionEvent::TrackEnded { token: tok1 },
        15_000,
    );
    assert_eq!(session.as_ref().map(|s| s.index), Some(1));
    assert_eq!(
        session
            .as_ref()
            .and_then(|s| s.current_item())
            .and_then(|i| i.audio_file.as_deref()),
        Some("adhkar_evening_76.mp3")
    );
    // Pause then SwipedTo preserves paused state; TrackSkipped resumes playback
    session = reduce_adhkar_session(session, AdhkarSessionEvent::Toggle, 15_500);
    assert_eq!(
        play_all_button_state(session.as_ref(), "evening-adhkar"),
        PlayAllButtonState::Paused
    );
    session = reduce_adhkar_session(
        session,
        AdhkarSessionEvent::SwipedTo {
            list_id: "evening-adhkar".to_owned(),
            dhikr_id: "evening-77".to_owned(),
        },
        16_000,
    );
    assert_eq!(
        session.as_ref().map(|s| s.status),
        Some(AdhkarPlaybackStatus::Paused)
    );
    session = reduce_adhkar_session(
        session,
        AdhkarSessionEvent::TrackSkipped {
            list_id: "evening-adhkar".to_owned(),
            dhikr_id: "79".to_owned(),
        },
        16_500,
    );
    assert_eq!(
        session.as_ref().map(|s| s.status),
        Some(AdhkarPlaybackStatus::Loading)
    );
    // ToggleLoop is ignored in Play-All mode
    session = reduce_adhkar_session(session, AdhkarSessionEvent::ToggleLoop, 16_600);
    assert_eq!(session.as_ref().map(|s| s.loop_single), Some(false));

    // Single mode honors loop_single & ToggleLoop
    let single = reduce_adhkar_session(
        None,
        AdhkarSessionEvent::PressCard {
            queue: morning_q,
            index: 0,
            loop_single: true,
        },
        20_000,
    );
    assert_eq!(
        single.as_ref().map(|s| s.mode),
        Some(AdhkarPlaybackMode::Single)
    );
    assert_eq!(single.as_ref().map(|s| s.loop_single), Some(true));
    let toggled_single = reduce_adhkar_session(single, AdhkarSessionEvent::ToggleLoop, 20_100);
    assert_eq!(toggled_single.as_ref().map(|s| s.loop_single), Some(false));

    Ok(())
}

#[test]
fn m6_adhkar_58_illustrations_and_55_quran_verse_passages() -> TestResult {
    // 1. All 58 dark/light illustration keys (29 x 2)
    assert_eq!(BUNDLED_ADHKAR_ILLUSTRATION_COUNT, 58);
    let keys = all_adhkar_illustration_keys();
    assert_eq!(keys.len(), 58);
    let unique_keys: HashSet<&str> = keys.iter().map(String::as_str).collect();
    assert_eq!(unique_keys.len(), 58);

    let sets = all_adhkar_illustration_sets();
    assert_eq!(sets.len(), 29);

    // 2. All 55 Quran-passage mapped dhikr rows (`utils/adhkarQuran.ts`)
    assert_eq!(ADHKAR_QURAN_MAPPED_ROW_COUNT, 55);
    let mapped_ids = all_quran_mapped_dhikr_ids();
    assert_eq!(mapped_ids.len(), 55);

    // Clean Arabic copy text strips (( )) markers
    assert_eq!(adhkar_copy_text("((سُبْحَانَ اللَّهِ))"), "سُبْحَانَ اللَّهِ");

    let catalog_ref = load_fixture_json("adhkar_catalog_reference.json")?;
    if let Some(ref catalog_ref) = catalog_ref {
        let ref_quran_ids: Vec<&str> = catalog_ref["quran_passage_mapped_dhikr_ids"]["ids"]
            .as_array()
            .ok_or("missing quran_passage_mapped_dhikr_ids")?
            .iter()
            .filter_map(Value::as_str)
            .collect();
        assert_eq!(mapped_ids, ref_quran_ids);
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m6_fixtures/adhkar_catalog_reference.json"
        );
    }

    let Some(adhkar_path) = real_adhkar_json_path() else {
        eprintln!("skipping external fixture check (path not present in CI): adhkar.json");
        return Ok(());
    };
    let engine = AdhkarEngine::from_json_file_verified_v9(adhkar_path)?;

    if let Some(ref catalog_ref) = catalog_ref {
        let ref_supers = catalog_ref["super_categories"]
            .as_array()
            .ok_or("missing super_categories")?;
        for ref_sc in ref_supers {
            let id = ref_sc["id"].as_str().ok_or("missing sc id")?;
            let ill = engine
                .illustration_for_super_category(id)
                .ok_or_else(|| format!("missing illustration for '{id}'"))?;
            assert_eq!(
                ill.dark_asset_path.as_str(),
                ref_sc["illustration_dark"].as_str().unwrap_or("")
            );
            assert_eq!(
                ill.light_asset_path.as_str(),
                ref_sc["illustration_light"].as_str().unwrap_or("")
            );
            assert_eq!(
                illustration_key_for_super_category(id, AdhkarIllustrationTheme::Dark).as_deref(),
                Some(ill.dark_key.as_str())
            );
            assert_eq!(
                illustration_key_for_super_category(id, AdhkarIllustrationTheme::Light).as_deref(),
                Some(ill.light_key.as_str())
            );
        }
    }
    assert!(
        engine
            .illustration_for_super_category("nonexistent")
            .is_none()
    );

    for id in &mapped_ids {
        let entry = engine
            .dhikr(id)
            .ok_or_else(|| format!("mapped quran dhikr '{id}' missing from v9 catalog"))?;
        let passages = engine
            .quran_passages_for_dhikr(id)
            .ok_or_else(|| format!("failed to resolve quran passages for '{id}'"))?;
        assert_eq!(passages.ranges.len(), passages.spans.len());
        assert!(!passages.spans.is_empty());
        for range in &passages.ranges {
            assert!(range.start <= range.end);
            assert!(range.end <= entry.arabic.len());
            assert!(entry.arabic.is_char_boundary(range.start));
            assert!(entry.arabic.is_char_boundary(range.end));
        }
        for span in &passages.spans {
            assert!(!span.verse_keys().is_empty());
        }
    }

    // Spot-check Ayat al-Kursi ("75"), Three Quls ("76"), and partial span joining
    let kursi = engine
        .quran_passages_for_dhikr("75")
        .ok_or("missing kursi")?;
    assert_eq!(kursi.spans.len(), 1);
    assert_eq!(kursi.spans[0].verse_key_strings(), vec!["2:255"]);

    let quls = engine
        .quran_passages_for_dhikr("76")
        .ok_or("missing quls")?;
    assert_eq!(quls.spans.len(), 3);
    assert_eq!(quls.spans[0].surah, 112);
    assert_eq!(quls.spans[1].surah, 113);
    assert_eq!(quls.spans[2].surah, 114);

    let rabbana = engine
        .quran_passages_for_dhikr("quranic-1")
        .ok_or("missing quranic-1")?;
    let joined = join_quran_span_text(&rabbana.spans[0], |key| {
        if key == "2:127" {
            vec![
                (7, "ignored".to_owned()),
                (8, "رَبَّنَا".to_owned()),
                (9, "تَقَبَّلْ".to_owned()),
                (10, "مِنَّا".to_owned()),
            ]
        } else {
            Vec::new()
        }
    });
    assert_eq!(joined, "رَبَّنَا تَقَبَّلْ مِنَّا");
    assert_eq!(join_quran_span_text(&rabbana.spans[0], |_| Vec::new()), "");

    // Clean Arabic copy text strips (( )) markers
    assert_eq!(adhkar_copy_text("((سُبْحَانَ اللَّهِ))"), "سُبْحَانَ اللَّهِ");

    Ok(())
}

#[test]
fn m6_adhkar_morning_evening_periods_and_session_expiry() -> TestResult {
    // App clock window: [04:00, 15:00) Morning, [15:00, 04:00) Evening
    assert_eq!(
        AdhkarEngine::active_time_window(&make_time(2026, 6, 10, 4, 3, 59)),
        AdhkarTimeWindow::Evening
    );
    assert_eq!(
        AdhkarEngine::active_time_window(&make_time(2026, 6, 10, 4, 4, 0)),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        AdhkarEngine::active_time_window(&make_time(2026, 6, 10, 4, 14, 59)),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        AdhkarEngine::active_time_window(&make_time(2026, 6, 10, 4, 15, 0)),
        AdhkarTimeWindow::Evening
    );

    // Widget period: [04:00, 12:00) Morning, [12:00, 04:00) Evening
    assert_eq!(
        widget_adhkar_period(&make_time(2026, 6, 10, 4, 11, 59)),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        widget_adhkar_period(&make_time(2026, 6, 10, 4, 12, 0)),
        AdhkarTimeWindow::Evening
    );

    // Featured period IDs match adhkar_catalog_reference.json["adhkar_periods_widget_source"]
    let morning_spec = adhkar_period_spec(AdhkarTimeWindow::Morning);
    let evening_spec = adhkar_period_spec(AdhkarTimeWindow::Evening);
    if let Some(catalog_ref) = load_fixture_json("adhkar_catalog_reference.json")? {
        let ref_morning_featured: Vec<&str> =
            catalog_ref["adhkar_periods_widget_source"]["periods"]["morning"]["featured"]
                .as_array()
                .ok_or("missing morning featured")?
                .iter()
                .filter_map(Value::as_str)
                .collect();
        let ref_evening_featured: Vec<&str> =
            catalog_ref["adhkar_periods_widget_source"]["periods"]["evening"]["featured"]
                .as_array()
                .ok_or("missing evening featured")?
                .iter()
                .filter_map(Value::as_str)
                .collect();
        assert_eq!(
            morning_spec
                .featured_dhikr_ids
                .iter()
                .map(String::as_str)
                .collect::<Vec<_>>(),
            ref_morning_featured
        );
        assert_eq!(
            evening_spec
                .featured_dhikr_ids
                .iter()
                .map(String::as_str)
                .collect::<Vec<_>>(),
            ref_evening_featured
        );
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m6_fixtures/adhkar_catalog_reference.json"
        );
    }

    // Evening featured items carry evening audio overrides!
    if let Some(adhkar_path) = real_adhkar_json_path() {
        let engine = AdhkarEngine::from_json_file_verified_v9(adhkar_path)?;
        let evening_featured = engine.featured_dhikr_for_period(AdhkarTimeWindow::Evening);
        assert_eq!(evening_featured.len(), 9);
        assert_eq!(
            evening_featured[0].audio_file.as_deref(),
            Some("adhkar_evening_83.mp3")
        );
    } else {
        eprintln!("skipping external fixture check (path not present in CI): adhkar.json");
    }

    // Period session expiry at next 04:00 or 15:00 local boundary vs 24h for non-period lists
    let morning_8am = make_time(2026, 6, 10, 4, 8, 0);
    let boundary_15 = next_adhkar_window_boundary_ms(&morning_8am);
    let expected_15 = make_time(2026, 6, 10, 4, 15, 0).to_unix_ms();
    assert_eq!(boundary_15, expected_15);
    assert!(!is_adhkar_session_expired(
        "morning-adhkar",
        morning_8am.to_unix_ms(),
        0,
        expected_15 - 1
    ));
    assert!(is_adhkar_session_expired(
        "morning-adhkar",
        morning_8am.to_unix_ms(),
        0,
        expected_15
    ));

    let night_22 = make_time(2026, 6, 10, 4, 22, 0);
    let expected_next_4 = make_time(2026, 6, 11, 5, 4, 0).to_unix_ms();
    assert_eq!(next_adhkar_window_boundary_ms(&night_22), expected_next_4);
    assert!(is_adhkar_session_expired(
        "evening-adhkar",
        night_22.to_unix_ms(),
        0,
        expected_next_4
    ));

    // Non-period list ("salah") expires after 24h (86_400_000 ms)
    assert!(!is_adhkar_session_expired(
        "salah",
        morning_8am.to_unix_ms(),
        0,
        morning_8am.to_unix_ms() + ADHKAR_SESSION_MAX_AGE_MS - 1
    ));
    assert!(is_adhkar_session_expired(
        "salah",
        morning_8am.to_unix_ms(),
        0,
        morning_8am.to_unix_ms() + ADHKAR_SESSION_MAX_AGE_MS
    ));

    Ok(())
}

#[test]
fn m6_home_all_12_branding_shelves_no_khatmah_and_contract_parity() -> TestResult {
    let contract = load_fixture_json("home_adhkar_contract_reference.json")?;
    let Some(adhkar_path) = real_adhkar_json_path() else {
        eprintln!("skipping external fixture test (path not present in CI): adhkar.json");
        return Ok(());
    };
    let adhkar = AdhkarEngine::from_json_file_verified_v9(adhkar_path)?;
    let mut reciters = match real_reciters_json_path() {
        Some(path) => {
            let mut cat = ReciterCatalog::from_json_file(path)?;
            // Offline reciters-fallback.json contains the 224 base reciters; merge a Bayaan
            // Originals API entry (Albaraa Basfar) so the `exclusives` shelf is populated too.
            cat.merge_api_json(
                r#"[{
                    "id": "rec-bayaan-original-albaraa",
                    "name": "Albaraa Basfar",
                    "slug": "albaraa-basfar",
                    "rewayat": [{
                        "id": "rw-albaraa-hafs",
                        "name": "Hafs A'n Assem",
                        "style": "Murattal",
                        "server": "https://cdn.thebayaan.com/reciters/albaraa-basfar",
                        "surah_total": 114,
                        "surah_list": [1, 18, 67]
                    }]
                }]"#,
            )?;
            cat
        }
        None => synthetic_reciter_catalog()?,
    };

    // Ensure at least one reciter has follow-along timestamps marked
    if let Some(first_rw_id) = reciters
        .all()
        .first()
        .and_then(|r| r.rewayat.first())
        .map(|rw| rw.id.clone())
    {
        let mut ts_ids = HashSet::new();
        ts_ids.insert(first_rw_id);
        reciters.mark_timestamp_rewayat_ids(&ts_ids);
    }

    // Pick 3 real reciters from the loaded catalog for favorites / loved / downloads union
    let rec_a = reciters.all().first().ok_or("no reciter 0")?.clone();
    let rec_b = reciters.all().get(1).ok_or("no reciter 1")?.clone();
    let rec_c = reciters.all().get(2).ok_or("no reciter 2")?.clone();

    let user_db = UserDb::open_in_memory()?;
    user_db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: rec_a.id.clone(),
        rewayat_id: rec_a.default_rewayah().map(|rw| rw.id.clone()),
        created_at_ms: 1_000,
    })?;
    user_db.add_favorite_surah(&FavoriteSurah {
        id: "loved-1".to_owned(),
        surah_number: 18,
        reciter_id: Some(rec_b.id.clone()),
        rewayat_id: rec_b.default_rewayah().map(|rw| rw.id.clone()),
        user_recitation_id: None,
        created_at_ms: 2_000,
    })?;
    user_db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: rec_c.id.clone(),
        rewayat_id: rec_c
            .default_rewayah()
            .map(|rw| rw.id.clone())
            .unwrap_or_else(|| "rw-c".to_owned()),
        surah_number: 67,
        local_path: "/tmp/067.mp3".to_owned(),
        file_size_bytes: 123_456,
        downloaded_at_ms: 3_000,
    })?;
    user_db.create_playlist(&UserPlaylist {
        id: "pl-1".to_owned(),
        name: "Friday Drive".to_owned(),
        description: None,
        color: "#059669".to_owned(),
        created_at_ms: 4_000,
        updated_at_ms: 4_000,
        item_count: 2,
    })?;
    // Valid catalogue recent + valid upload recent + corrupted recent (filtered out!)
    user_db.record_listening_history(
        &ListeningHistoryEntry {
            id: "hist-valid".to_owned(),
            reciter_id: rec_a.id.clone(),
            rewayat_id: rec_a.default_rewayah().map(|rw| rw.id.clone()),
            surah_number: Some(18),
            position_ms: 120_000,
            duration_ms: 600_000,
            is_user_upload: false,
            user_recitation_id: None,
            title_override: None,
            artist_override: None,
            play_count: 2,
            updated_at_ms: 5_000,
        },
        true,
    )?;
    user_db.record_listening_history(
        &ListeningHistoryEntry {
            id: "hist-corrupt".to_owned(),
            reciter_id: String::new(),
            rewayat_id: None,
            surah_number: None,
            position_ms: 0,
            duration_ms: 0,
            is_user_upload: false,
            user_recitation_id: None,
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms: 6_000,
        },
        true,
    )?;
    user_db.save_reading_progress(&ReadingProgress {
        id: "default".to_owned(),
        last_page: 440,
        last_verse_key: None,
        rewayah: RewayahId::Hafs,
        scroll_offset: 0.0,
        pages_read: vec![1, 2, 440],
        khatm_count: 0,
        updated_at_ms: 7_000,
    })?;
    user_db.add_favorite_dhikr("75", 8_000)?;
    user_db.add_bookmark(&Bookmark {
        id: "bm-1".to_owned(),
        verse_key: VerseKey::new(18, 10)?,
        page_number: Some(294),
        folder_id: None,
        label: Some("Cave Dua".to_owned()),
        created_at_ms: 9_000,
        updated_at_ms: 9_000,
    })?;

    let time = make_time(2026, 6, 12, 6, 9, 30); // Friday 09:30
    let options = HomeFeedOptions {
        session_seed: 1_700_000_042,
        reciters_view_open_count: 2,
        timestamps_registry_loaded: true,
        active_adhkar_session: Some(ActiveAdhkarSessionSummary {
            list_id: "morning-adhkar".to_owned(),
            list_title: "Morning".to_owned(),
            dhikr_id: "75".to_owned(),
            current_index: 2,
            total_items: 23,
            is_playing: true,
        }),
        ..HomeFeedOptions::default()
    };

    let feed = build_home_feed(
        &time,
        Some(&user_db),
        Some(&reciters),
        Some(&adhkar),
        &options,
    )?;

    // 1. Strict 12 branding.js shelves & NO Khatmah shelf invariant
    assert_eq!(HOME_SHELF_COUNT, 12);
    assert_eq!(DEFAULT_HOME_ROW_CONFIG.len(), 12);
    assert_eq!(feed.shelves.len(), 12);
    assert!(!feed.has_khatmah_shelf());

    if let Some(ref contract) = contract {
        let ref_shelves = contract["home_screen"]["shelves_ordered"]
            .as_array()
            .ok_or("missing shelves_ordered")?;
        assert_eq!(ref_shelves.len(), 12);
        for (idx, ref_shelf) in ref_shelves.iter().enumerate() {
            let actual = &feed.shelves[idx];
            assert_eq!(
                u64::from(actual.order),
                ref_shelf["order"].as_u64().unwrap_or(0)
            );
            assert_eq!(actual.id.as_str(), ref_shelf["id"].as_str().unwrap_or(""));
            assert_eq!(
                actual.title_i18n_key.as_str(),
                ref_shelf["title_i18n_key"].as_str().unwrap_or("")
            );
            assert_eq!(
                actual.title_en.as_str(),
                ref_shelf["title_en"].as_str().unwrap_or("")
            );
            assert!(actual.is_visible, "shelf '{}' should be visible", actual.id);
        }
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m6_fixtures/home_adhkar_contract_reference.json"
        );
    }

    // 2. Continue Listening filtered out corrupted track and carries active adhkar tile + Clear action
    let continue_shelf = feed
        .shelf(HomeShelfKind::ContinueListening)
        .ok_or("missing continue-listening")?;
    assert_eq!(continue_shelf.listening_history.len(), 1);
    assert_eq!(continue_shelf.listening_history[0].id, "hist-valid");
    assert!(continue_shelf.show_adhkar_session_tile);
    assert_eq!(
        continue_shelf
            .header_action
            .as_ref()
            .map(|a| a.label_en.as_str()),
        Some("Clear")
    );
    assert_eq!(feed.recent_activity.len(), 1);
    assert_eq!(feed.recent_activity[0].remaining_label, "8m");

    // 3. Adhkar shelf contains all 13 main super-categories in interleaved order + "See More" action
    let adhkar_shelf = feed.shelf(HomeShelfKind::Adhkar).ok_or("missing adhkar")?;
    assert_eq!(adhkar_shelf.adhkar_categories.len(), 13);
    assert_eq!(adhkar_shelf.adhkar_categories[0].id, "morning-adhkar");
    assert_eq!(adhkar_shelf.adhkar_categories[1].id, "evening-adhkar");
    assert_eq!(adhkar_shelf.adhkar_categories[12].id, "quranic-duas");
    assert_eq!(
        adhkar_shelf
            .header_action
            .as_ref()
            .and_then(|a| a.route.as_deref()),
        Some("/(tabs)/(a.home)/adhkar")
    );

    // 4. Featured <= 8 reciters; Rewayat excludes Hafs; Collection is exact union of fav + loved + downloaded
    let featured_shelf = feed
        .shelf(HomeShelfKind::Featured)
        .ok_or("missing featured")?;
    assert!(!featured_shelf.reciters.is_empty());
    assert!(featured_shelf.reciters.len() <= 8);

    let rewayat_shelf = feed
        .shelf(HomeShelfKind::Rewayat)
        .ok_or("missing rewayat")?;
    assert!(!rewayat_shelf.rewayat.is_empty());
    assert!(
        rewayat_shelf
            .rewayat
            .iter()
            .all(|rw| rw.slug != "hafs" && rw.reciter_count > 0)
    );

    let collection_shelf = feed
        .shelf(HomeShelfKind::Collection)
        .ok_or("missing collection")?;
    let coll_ids: HashSet<&str> = collection_shelf
        .reciters
        .iter()
        .map(|r| r.id.as_str())
        .collect();
    assert!(coll_ids.contains(rec_a.id.as_str()));
    assert!(coll_ids.contains(rec_b.id.as_str()));
    assert!(coll_ids.contains(rec_c.id.as_str()));
    assert_eq!(coll_ids.len(), collection_shelf.reciters.len());

    // 5. Visibility gates: new-to-quran hides at open_count >= 5; follow-along hides when registry unloaded
    let mut gated_opts = options.clone();
    gated_opts.reciters_view_open_count = NEW_TO_QURAN_MAX_OPENS;
    gated_opts.timestamps_registry_loaded = false;
    let gated_feed = build_home_feed(
        &time,
        Some(&user_db),
        Some(&reciters),
        Some(&adhkar),
        &gated_opts,
    )?;
    assert!(
        !gated_feed
            .shelf(HomeShelfKind::NewToQuran)
            .ok_or("missing new-to-quran")?
            .is_visible
    );
    assert!(
        !gated_feed
            .shelf(HomeShelfKind::FollowAlong)
            .ok_or("missing follow-along")?
            .is_visible
    );

    // Continue Listening stays visible with 0 recents when active adhkar session tile is present!
    let empty_db = UserDb::open_in_memory()?;
    let tile_only_feed = build_home_feed(
        &time,
        Some(&empty_db),
        Some(&reciters),
        Some(&adhkar),
        &options,
    )?;
    let tile_only_cl = tile_only_feed
        .shelf(HomeShelfKind::ContinueListening)
        .ok_or("missing continue-listening")?;
    assert!(tile_only_cl.is_visible);
    assert!(tile_only_cl.listening_history.is_empty());
    assert!(tile_only_cl.header_action.is_none());

    // Custom branding row_config override hides disabled rows
    let mut custom_opts = options.clone();
    custom_opts.row_config = Some(vec![
        HomeRowConfigEntry {
            kind: HomeShelfKind::Adhkar,
            enabled: true,
        },
        HomeRowConfigEntry {
            kind: HomeShelfKind::Featured,
            enabled: false,
        },
    ]);
    let custom_feed = build_home_feed(
        &time,
        Some(&user_db),
        Some(&reciters),
        Some(&adhkar),
        &custom_opts,
    )?;
    assert_eq!(custom_feed.visible_shelves().len(), 1);
    assert_eq!(custom_feed.visible_shelves()[0].id, "adhkar");

    // 6. Seeded LCG shuffle is deterministic and matches identical repeated runs
    let seed_input = vec![1, 2, 3, 4, 5, 6, 7, 8];
    let s1 = seeded_shuffle(&seed_input, 42);
    let s2 = seeded_shuffle(&seed_input, 42);
    assert_eq!(s1, s2);
    assert_ne!(s1, seed_input);
    let mut sorted = s1.clone();
    sorted.sort_unstable();
    assert_eq!(sorted, seed_input);

    // 7. Full HomeFeed serde JSON round-trip
    let serialized = serde_json::to_string(&feed)?;
    let deserialized: HomeFeed = serde_json::from_str(&serialized)?;
    assert_eq!(deserialized, feed);

    Ok(())
}

#[test]
fn m6_home_situational_morning_evening_bedtime_and_friday_kahf_ordering() -> TestResult {
    let adhkar = real_adhkar_json_path()
        .map(AdhkarEngine::from_json_file_verified_v9)
        .transpose()?;
    let reciters = synthetic_reciter_catalog()?;

    // Wednesday 07:30 -> Morning window (NOT Friday)
    let wed_morning = make_time(2026, 6, 10, 4, 7, 30);
    let feed_m = get_home_feed(&wed_morning)?;
    assert_eq!(feed_m.shelves.len(), 12);
    assert!(!feed_m.has_khatmah_shelf());
    assert_eq!(feed_m.situational.day_part, LocalDayPart::Morning);
    assert!(!feed_m.situational.is_friday_kahf_window);
    assert!(!feed_m.situational.is_bedtime_mulk_window);
    assert_eq!(
        feed_m.situational.adhkar_clock_window,
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        feed_m.situational.adhkar_widget_period,
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        feed_m.situational.situational_adhkar_super_id.as_deref(),
        Some("morning-adhkar")
    );
    assert_eq!(
        feed_m.situational.bayaan_now_mode,
        BayaanNowMode::MorningAdhkar
    );
    assert_eq!(feed_m.situational.situational_picks[0].id, "now:morning");
    assert_eq!(
        feed_m.situational.situational_adhkar_order[0],
        "morning-adhkar"
    );
    assert_eq!(
        feed_m.situational.situational_playlist_order[0].id,
        "morning-reflections"
    );

    // Wednesday 13:30 -> Afternoon window (app clock=Morning, widget=Evening, playlist=quick-listen)
    let wed_afternoon = make_time(2026, 6, 10, 4, 13, 30);
    let feed_a = get_home_feed(&wed_afternoon)?;
    assert_eq!(feed_a.situational.day_part, LocalDayPart::Afternoon);
    assert_eq!(
        feed_a.situational.adhkar_clock_window,
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        feed_a.situational.adhkar_widget_period,
        AdhkarTimeWindow::Evening
    );
    assert_eq!(feed_a.situational.situational_adhkar_super_id, None);
    assert_eq!(feed_a.situational.situational_picks[0].id, "now:afternoon");
    assert_eq!(
        feed_a.situational.situational_playlist_order[0].id,
        "quick-listen"
    );

    // Wednesday 18:30 -> Evening window
    let wed_evening = make_time(2026, 6, 10, 4, 18, 30);
    let feed_e = get_home_feed(&wed_evening)?;
    assert_eq!(feed_e.situational.day_part, LocalDayPart::Evening);
    assert_eq!(
        feed_e.situational.adhkar_clock_window,
        AdhkarTimeWindow::Evening
    );
    assert_eq!(
        feed_e.situational.situational_adhkar_super_id.as_deref(),
        Some("evening-adhkar")
    );
    assert_eq!(
        feed_e.situational.bayaan_now_mode,
        BayaanNowMode::EveningAdhkar
    );
    assert_eq!(feed_e.situational.situational_picks[0].id, "now:evening");
    assert_eq!(
        feed_e.situational.situational_adhkar_order[0],
        "evening-adhkar"
    );
    assert_eq!(
        feed_e.situational.situational_playlist_order[0].id,
        "evening-serenity"
    );

    // Wednesday 22:30 -> Night / Bedtime window (Al-Mulk 67 + before-sleep + evening-serenity)
    let wed_night = make_time(2026, 6, 10, 4, 22, 30);
    let feed_n = get_home_feed(&wed_night)?;
    assert_eq!(feed_n.situational.day_part, LocalDayPart::Night);
    assert!(feed_n.situational.is_bedtime_mulk_window);
    assert_eq!(
        feed_n
            .situational
            .situational_surah
            .as_ref()
            .map(|s| s.surah),
        Some(67)
    );
    assert_eq!(
        feed_n.situational.situational_adhkar_super_id.as_deref(),
        Some("before-sleep")
    );
    assert_eq!(feed_n.situational.bayaan_now_mode, BayaanNowMode::Bedtime);
    let night_pick_ids: Vec<&str> = feed_n
        .situational
        .situational_picks
        .iter()
        .map(|p| p.id.as_str())
        .collect();
    assert_eq!(night_pick_ids, vec!["now:mulk", "now:evening"]);
    assert_eq!(
        feed_n.situational.situational_adhkar_order[0],
        "before-sleep"
    );
    assert_eq!(
        feed_n.situational.situational_adhkar_order[1],
        "evening-adhkar"
    );

    // Thursday 17:59 is NOT Friday Al-Kahf window; Thursday 18:00 IS!
    let thu_1759 = make_time(2026, 6, 11, 5, 17, 59);
    let thu_1800 = make_time(2026, 6, 11, 5, 18, 0);
    assert!(!get_home_feed(&thu_1759)?.situational.is_friday_kahf_window);
    let feed_thu_18 = get_home_feed(&thu_1800)?;
    assert!(feed_thu_18.situational.is_friday_kahf_window);
    assert_eq!(
        feed_thu_18
            .situational
            .situational_surah
            .as_ref()
            .map(|s| (s.surah, s.reason_key.as_str())),
        Some((18, "friday_kahf"))
    );
    assert_eq!(feed_thu_18.situational.situational_picks[0].id, "now:kahf");
    assert_eq!(
        feed_thu_18.situational.situational_picks[1].id,
        "now:evening"
    );
    assert_eq!(
        feed_thu_18.situational.situational_playlist_order[0].id,
        "friday-essentials"
    );

    // Friday 09:00 -> Kahf priority 1 BEFORE Morning priority 2; Friday Essentials BEFORE Morning Reflections
    let fri_morning = make_time(2026, 6, 12, 6, 9, 0);
    let feed_fri = build_home_feed(
        &fri_morning,
        None,
        Some(&reciters),
        adhkar.as_ref(),
        &HomeFeedOptions::for_time(&fri_morning),
    )?;
    assert_eq!(feed_fri.shelves.len(), 12);
    assert_eq!(feed_fri.shelves[0].id, "continue-listening");
    assert_eq!(feed_fri.shelves[4].id, "adhkar");
    assert_eq!(feed_fri.shelves[11].id, "collection");
    let fri_pick_ids: Vec<&str> = feed_fri
        .situational
        .situational_picks
        .iter()
        .map(|p| p.id.as_str())
        .collect();
    assert_eq!(fri_pick_ids, vec!["now:kahf", "now:morning"]);
    assert_eq!(
        feed_fri.situational.situational_playlist_order[0].id,
        "friday-essentials"
    );
    assert_eq!(
        feed_fri.situational.situational_playlist_order[1].id,
        "morning-reflections"
    );

    // Friday 18:59 IS Friday window; Friday 19:00 is NOT
    let fri_1859 = make_time(2026, 6, 12, 6, 18, 59);
    let fri_1900 = make_time(2026, 6, 12, 6, 19, 0);
    assert!(get_home_feed(&fri_1859)?.situational.is_friday_kahf_window);
    assert!(!get_home_feed(&fri_1900)?.situational.is_friday_kahf_window);

    // Thursday 22:30 with completed surah -> exact 4 picks capped at MAX_SITUATIONAL_PICKS
    let thu_night = make_time(2026, 6, 11, 5, 22, 30);
    let last_completed = LastCompletedRecitation {
        reciter_id: "rec-mishary".to_owned(),
        rewayat_id: "rw-mishary-hafs".to_owned(),
        surah_id: 2,
        available_surah_ids: vec![1, 2, 18, 36, 67],
    };
    let picks = build_situational_picks(
        &thu_night,
        reciters.get("rec-mishary"),
        Some(&last_completed),
    );
    assert_eq!(picks.len(), MAX_SITUATIONAL_PICKS);
    let ids: Vec<&str> = picks.iter().map(|p| p.id.as_str()).collect();
    assert_eq!(
        ids,
        vec!["now:kahf", "now:mulk", "now:evening", "now:upnext"]
    );

    // Playing audio overrides BayaanNowMode to Listening (relevance 1.0)
    let (playing_mode, playing_rel) = bayaan_now_mode_for_time(&wed_morning, true);
    assert_eq!(playing_mode, BayaanNowMode::Listening);
    assert!((playing_rel - 1.0).abs() < f64::EPSILON);

    Ok(())
}

#[test]
fn m6_home_hero_cards_continue_reading_recent_activity_pinned_and_card_options() -> TestResult {
    let contract = load_fixture_json("home_adhkar_contract_reference.json")?;
    let reciters = synthetic_reciter_catalog()?;
    let user_db = UserDb::open_in_memory()?;

    // 1. Verify all 6 HERO_THEMES & 6 SURAH_MESH_PALETTES match contract hex-for-hex
    assert_eq!(HERO_THEMES.len(), 6);
    assert_eq!(SURAH_MESH_PALETTES.len(), 6);
    if let Some(ref contract) = contract {
        let ref_themes = contract["hero_cards"]["shared_hero_themes"]["themes"]
            .as_array()
            .ok_or("missing hero themes")?;
        assert_eq!(ref_themes.len(), 6);
        for (idx, ref_t) in ref_themes.iter().enumerate() {
            let t = HERO_THEMES[idx];
            assert_eq!(t.key, ref_t["key"].as_str().unwrap_or(""));
            assert_eq!(t.accent, ref_t["accent"].as_str().unwrap_or(""));
            assert_eq!(t.bg[0], ref_t["bg"][0].as_str().unwrap_or(""));
            assert_eq!(t.bg_light[1], ref_t["bgLight"][1].as_str().unwrap_or(""));
        }

        let ref_meshes = contract["surah_gradient_mesh"]["palettes_6"]
            .as_array()
            .ok_or("missing mesh palettes")?;
        for (idx, ref_m) in ref_meshes.iter().enumerate() {
            let m = SURAH_MESH_PALETTES[idx];
            assert_eq!(m.name, ref_m["name"].as_str().unwrap_or(""));
            for c in 0..4 {
                assert_eq!(m.colors[c], ref_m["colors"][c].as_str().unwrap_or(""));
            }
        }
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m6_fixtures/home_adhkar_contract_reference.json"
        );
    }
    assert_eq!(mesh_palette_for_surah(1).index, 0);
    assert_eq!(mesh_palette_for_surah(7).index, 0);
    assert_eq!(mesh_palette_for_surah_hero(0).index, 2);
    assert_eq!(
        mesh_palette_for_key("al-fatihah"),
        mesh_palette_for_key("al-fatihah")
    );
    assert_eq!(BROWSE_ALL_HERO_TILE_COLORS.len(), 12);
    assert_eq!(ALL_SURAHS_GRADIENT_PALETTE.len(), 10);

    // 2. Hero cards: BrowseAllHero, RandomRecitationHero, AllSurahsHero, SurahOfTheDay vs ContinueReading, SavedAdhkarHero
    let jan1 = make_time(2026, 1, 1, 5, 8, 0);
    // Jan 1 -> dayOfYear = 1 -> SURAHS[1 % 114] = Surah 2 (Al-Baqarah) per utils/quranPages.ts
    assert_eq!(surah_of_the_day_for_time(&jan1), 2);
    // April 24 (non-leap) -> dayOfYear = 114 -> SURAHS[114 % 114] = Surah 1 (Al-Fatihah)
    assert_eq!(
        surah_of_the_day_for_time(&make_time(2026, 4, 24, 6, 8, 0)),
        1
    );

    // Without ReadingProgress or saved adhkar -> Surah of the Day & SavedAdhkarHero == None
    let base_feed = build_home_feed(
        &jan1,
        Some(&user_db),
        Some(&reciters),
        None,
        &HomeFeedOptions {
            session_seed: 0,
            ..HomeFeedOptions::default()
        },
    )?;
    assert_eq!(base_feed.hero_cards.shared_theme, pick_hero_theme(0));
    assert_eq!(
        base_feed.hero_cards.browse_all_hero.route,
        "/(tabs)/(a.home)/browse-all"
    );
    assert_eq!(
        base_feed.hero_cards.browse_all_hero.title_en,
        "Browse the Full Collection"
    );
    assert_eq!(
        base_feed.hero_cards.browse_all_hero.label_en,
        "All Reciters"
    );
    assert_eq!(base_feed.hero_cards.browse_all_hero.height_pt, 150);
    assert_eq!(
        base_feed.hero_cards.browse_all_hero.animated_column_count,
        20
    );

    assert_eq!(
        base_feed
            .hero_cards
            .random_recitation_hero
            .background_design,
        "fw-ribbon"
    );
    assert_eq!(
        base_feed.hero_cards.random_recitation_hero.picks_count,
        RANDOM_RECITATION_DEFAULT_PICKS
    );
    assert_eq!(base_feed.hero_cards.random_recitation_hero.height_pt, 75);

    assert_eq!(
        base_feed.hero_cards.all_surahs_hero.route,
        "/(tabs)/(a.home)/browse-all-surahs"
    );
    assert_eq!(base_feed.hero_cards.all_surahs_hero.title_en, "All Surahs");
    assert_eq!(
        base_feed.hero_cards.all_surahs_hero.subtitle_en,
        "Browse all 114 surahs"
    );
    assert_eq!(
        base_feed.hero_cards.all_surahs_hero.default_seed_id,
        ALL_SURAHS_HERO_DEFAULT_SEED_ID
    );

    assert!(
        !base_feed
            .hero_cards
            .continue_reading_hero
            .is_continue_reading
    );
    assert_eq!(
        base_feed.hero_cards.continue_reading_hero.header_label,
        "SURAH OF THE DAY"
    );
    assert_eq!(base_feed.hero_cards.continue_reading_hero.surah_id, 2);
    assert!(base_feed.hero_cards.saved_adhkar_hero.is_none());

    // Mid-page surah start: page 440 starts Ya-Sin (surah 36), even if no verse key saved!
    assert_eq!(last_read_surah_for_page(440, None), 36);
    assert_eq!(last_read_surah_for_page(440, Some(35)), 35);

    // With ReadingProgress + Saved Adhkar + Custom Pinned Item
    user_db.save_reading_progress(&ReadingProgress {
        id: "default".to_owned(),
        last_page: 440,
        last_verse_key: None,
        rewayah: RewayahId::Hafs,
        scroll_offset: 0.0,
        pages_read: vec![440],
        khatm_count: 0,
        updated_at_ms: 100,
    })?;
    user_db.add_favorite_dhikr("75", 100)?;
    user_db.add_favorite_dhikr("76", 200)?;

    let hydrated_feed = build_home_feed(
        &jan1,
        Some(&user_db),
        Some(&reciters),
        None,
        &HomeFeedOptions {
            session_seed: 3,
            custom_pinned_items: vec![HomePinnedItem {
                id: "pin:kahf".to_owned(),
                kind: HomePinnedKind::Custom,
                title: "Surah Al-Kahf".to_owned(),
                subtitle: Some("Friday habit".to_owned()),
                route: "/mushaf?surah=18".to_owned(),
            }],
            ..HomeFeedOptions::default()
        },
    )?;
    assert!(
        hydrated_feed
            .hero_cards
            .continue_reading_hero
            .is_continue_reading
    );
    assert_eq!(
        hydrated_feed.hero_cards.continue_reading_hero.header_label,
        "CONTINUE READING"
    );
    assert_eq!(hydrated_feed.hero_cards.continue_reading_hero.surah_id, 36);
    assert_eq!(
        hydrated_feed.hero_cards.continue_reading_hero.resume_page,
        Some(440)
    );
    assert_eq!(
        hydrated_feed
            .continue_reading
            .as_ref()
            .map(|c| (c.surah_id, c.page)),
        Some((36, 440))
    );
    let saved_hero = hydrated_feed
        .hero_cards
        .saved_adhkar_hero
        .as_ref()
        .ok_or("expected saved adhkar hero")?;
    assert_eq!(saved_hero.saved_count, 2);
    assert_eq!(saved_hero.route, "/(tabs)/(a.home)/adhkar/saved");
    assert!(
        hydrated_feed
            .pinned_items
            .iter()
            .any(|p| p.kind == HomePinnedKind::SavedAdhkarCollection)
    );
    assert!(
        hydrated_feed
            .pinned_items
            .iter()
            .any(|p| p.id == "pin:kahf" && p.kind == HomePinnedKind::Custom)
    );

    // 3. Weighted random recitation picks (deterministic, 15 picks)
    let random_picks = pick_random_recitations(&reciters, RANDOM_RECITATION_DEFAULT_PICKS, 12345);
    assert_eq!(random_picks.len(), 15);
    assert_eq!(random_picks, pick_random_recitations(&reciters, 15, 12345));
    assert!(random_picks.iter().all(|p| (1..=114).contains(&p.surah_id)));

    // 4. Remaining time formatting & recent track validation
    assert_eq!(format_remaining_time(10.0, 0.0), "—");
    assert_eq!(format_remaining_time(0.0, 100.0), "0s");
    assert_eq!(format_remaining_time(0.2, 100.0), "1s");
    assert_eq!(format_remaining_time(59.0, 100.0), "59s");
    assert_eq!(format_remaining_time(120.0, 300.0), "2m");
    assert_eq!(format_remaining_time(3600.0, 7200.0), "1h");

    let valid_upload = ListeningHistoryEntry {
        id: "u1".to_owned(),
        reciter_id: String::new(),
        rewayat_id: None,
        surah_number: None,
        position_ms: 0,
        duration_ms: 1000,
        is_user_upload: true,
        user_recitation_id: Some("upload-1".to_owned()),
        title_override: Some("My Recitation".to_owned()),
        artist_override: None,
        play_count: 1,
        updated_at_ms: 1,
    };
    assert!(is_valid_recent_track(&valid_upload));

    // 5. HomeCardOptionsSheet capability resolution (catalogue recent vs upload vs reciter)
    let recent_plan = resolve_home_card_options(&HomeCardOptionsInput {
        reciter_id: "rec-mishary".to_owned(),
        reciter_name: "Mishary Alafasi".to_owned(),
        surah_id: Some(18),
        surah_name: Some("Al-Kahf".to_owned()),
        rewayat_id: Some("rw-mishary-hafs".to_owned()),
        user_recitation_id: None,
        upload_resolved: false,
        upload_reciter_id: None,
        upload_surah_id: None,
        is_favorite_reciter: false,
        is_loved: false,
        variant: HomeCardVariant::Recent,
    });
    assert!(recent_plan.can_share);
    assert_eq!(recent_plan.title, "Al-Kahf");
    assert_eq!(recent_plan.subtitle.as_deref(), Some("Mishary Alafasi"));
    let recent_ids: Vec<HomeCardActionId> = recent_plan.actions.iter().map(|a| a.id).collect();
    assert_eq!(
        recent_ids,
        vec![
            HomeCardActionId::Continue,
            HomeCardActionId::Queue,
            HomeCardActionId::Reciter,
            HomeCardActionId::Favorite,
            HomeCardActionId::Love,
            HomeCardActionId::Collection,
            HomeCardActionId::Share,
            HomeCardActionId::Remove,
        ]
    );
    assert!(recent_plan.actions.last().is_some_and(|a| a.destructive));

    // Upload cards cannot be shared
    let upload_plan = resolve_home_card_options(&HomeCardOptionsInput {
        reciter_id: String::new(),
        reciter_name: "My Recitation".to_owned(),
        surah_id: None,
        surah_name: None,
        rewayat_id: None,
        user_recitation_id: Some("upload-1".to_owned()),
        upload_resolved: true,
        upload_reciter_id: None,
        upload_surah_id: None,
        is_favorite_reciter: false,
        is_loved: false,
        variant: HomeCardVariant::Recent,
    });
    assert!(upload_plan.is_upload);
    assert!(!upload_plan.can_share);
    assert!(upload_plan.can_add_to_queue);
    assert!(!upload_plan.can_use_reciter);

    // 6. Responsive iPad shelf layout calculation
    let ipad_layout = compute_ipad_shelf_layout(1024.0);
    assert!(ipad_layout.num_columns >= 2);
    assert!(ipad_layout.card_width > 150.0);
    assert!(ipad_layout.avatar_width > 96.0);

    // 7. Lookup helper on all 12 HomeShelfKind variants
    let id_map: HashMap<&str, HomeShelfKind> =
        HomeShelfKind::ALL.iter().map(|&k| (k.id(), k)).collect();
    assert_eq!(id_map.len(), 12);
    for (id, kind) in id_map {
        assert_eq!(HomeShelfKind::parse_id(id), Some(kind));
    }
    assert_eq!(HomeShelfKind::parse_id("khatmah"), None);

    Ok(())
}
