//! Golden parity against the frozen M2 baseline fixtures.

mod common;

use bayaan_models::{MushafRenderer, MushafScript, NumberingSystem, RewayahId, all_reading_themes};
use bayaan_mushaf::{
    MemoryTier, MushafEngine, MushafReader, QcfPagesIndex, REWAYAH_TAXONOMY, ReadingEntry,
    TajweedConfig, is_unnumbered_fatiha_basmala,
};
use common::assets_mushaf_dir;
use serde_json::Value as JsonValue;
use std::fs;
use std::path::PathBuf;

fn m2_fixtures_dir() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("..")
        .join(".bayaan-migration")
        .join("m0_baseline")
        .join("m2_fixtures")
}

fn qcf_pages_json_path() -> PathBuf {
    let staged = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("ios")
        .join("BayaanApp")
        .join("Resources")
        .join("bayaan_data")
        .join("data")
        .join("qcf-pages.json");
    if staged.is_file() {
        return staged;
    }
    PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf")
        .join("qcf")
        .join("qcf-pages.json")
}

/// Validates Rust Mushaf engine outputs directly against the 3 frozen immutable M2 baseline
/// golden fixtures under `.bayaan-migration/m0_baseline/m2_fixtures/`:
/// 1. `rewayahOverlayFixture.json` (11 pages × 8 rewayat words, 5 sampled pages `VerseUnit`s & Basmalas, QCF sampled pages)
/// 2. `readingViewsHafs.golden.json` (Pages 1, 371, 403 Reading List entries)
/// 3. `mushaf_contract_reference.json` (4 × 604p renderers, 20 canonical rewayah slugs, 14 themes, 4 Allah palettes)
#[test]
fn frozen_m2_fixtures_golden_parity_rewayah_overlay_qcf_reading_and_contract() {
    let fixtures_dir = m2_fixtures_dir();
    let mushaf_dir = assets_mushaf_dir();
    if !fixtures_dir.is_dir() || !mushaf_dir.is_dir() {
        return;
    }

    let reader = MushafReader::open_assets_dir(&mushaf_dir).expect("open reader");
    let engine = MushafEngine::open_assets_dir_with_fonts(&mushaf_dir, MemoryTier::Standard4Gb)
        .expect("eng");

    // ── 1. Validate against `rewayahOverlayFixture.json` ─────────────────────
    let overlay_raw =
        fs::read_to_string(fixtures_dir.join("rewayahOverlayFixture.json")).expect("read overlay");
    let overlay_json: JsonValue = serde_json::from_str(&overlay_raw).expect("parse overlay");

    let db_key_to_rewayah = |k: &str| -> RewayahId {
        match k {
            "hafs" => RewayahId::Hafs,
            "shouba" => RewayahId::Shubah,
            "bazzi" => RewayahId::Bazzi,
            "qumbul" => RewayahId::Qunbul,
            "warsh" => RewayahId::Warsh,
            "qaloon" => RewayahId::Qalun,
            "doori" => RewayahId::Duri,
            "soosi" => RewayahId::Susi,
            other => panic!("unexpected fixture db key {other}"),
        }
    };

    // 1a. All 11 fixture pages × all 8 rewayat: exact line counts and non-empty word texts
    let pages_arr = overlay_json["pages"]
        .as_array()
        .expect("fixture pages array");
    assert_eq!(pages_arr.len(), 11);
    for page_obj in pages_arr {
        let page_num = page_obj["page"].as_u64().expect("page num") as u16;
        let expected_lines = page_obj["lines"].as_array().expect("lines").len();
        let texts_map = page_obj["texts"].as_object().expect("texts map");

        for (db_key, expected_words_val) in texts_map {
            let rewayah = db_key_to_rewayah(db_key);
            let layout = reader
                .load_page(MushafScript::Madani1421, rewayah, page_num)
                .expect("load fixture page");
            assert_eq!(
                layout.lines.len(),
                expected_lines,
                "line count mismatch on p.{page_num} {rewayah:?}"
            );

            let expected_non_empty: Vec<&str> = expected_words_val
                .as_array()
                .expect("words array")
                .iter()
                .filter_map(JsonValue::as_str)
                .filter(|s| !s.is_empty())
                .collect();
            let actual_words: Vec<&str> = layout
                .lines
                .iter()
                .flat_map(|l| l.words.iter().map(|w| w.text.as_str()))
                .collect();
            assert_eq!(
                actual_words, expected_non_empty,
                "word text mismatch vs rewayahOverlayFixture.json on p.{page_num} {rewayah:?}"
            );
        }
    }

    // 1b. All 5 `sampledPagesVerseUnits` (pages 1, 2, 50, 300, 604) × all 8 rewayat
    let sampled_units = overlay_json["sampledPagesVerseUnits"]
        .as_object()
        .expect("sampledPagesVerseUnits");
    assert_eq!(sampled_units.len(), 5);
    for (page_str, page_entry) in sampled_units {
        let page_num: u16 = page_str.parse().expect("page number");
        let by_rewayah = page_entry["byRewayah"].as_object().expect("byRewayah");
        for (slug, rew_entry) in by_rewayah {
            let rewayah = RewayahId::parse(slug).expect("parse rewayah slug");
            let expected_unit_keys: Vec<&str> = rew_entry["orderedUnitKeys"]
                .as_array()
                .expect("orderedUnitKeys")
                .iter()
                .filter_map(JsonValue::as_str)
                .collect();

            let layout = engine
                .get_page(MushafScript::Madani1421, rewayah, page_num)
                .expect("get_page");
            let first_word_id = layout
                .lines
                .iter()
                .flat_map(|l| l.words.iter())
                .find(|w| {
                    !is_unnumbered_fatiha_basmala(rewayah, w.verse_key.surah, w.verse_key.ayah)
                })
                .expect("first selectable word")
                .id;
            let sel = engine
                .select_verse_units_in_range(
                    MushafScript::Madani1421,
                    rewayah,
                    page_num,
                    first_word_id,
                    None,
                )
                .expect("select_verse_units_in_range");
            let actual_unit_keys: Vec<&str> = sel
                .ordered_page_unit_keys
                .iter()
                .map(String::as_str)
                .collect();
            assert_eq!(
                actual_unit_keys, expected_unit_keys,
                "orderedUnitKeys mismatch vs frozen fixture on p.{page_num} {rewayah:?}"
            );

            // Also verify Reading List projection produces the exact same ordered numbered unit keys!
            let proj = engine
                .project_page_verses(
                    MushafScript::Madani1421,
                    rewayah,
                    page_num,
                    &TajweedConfig::disabled(),
                    NumberingSystem::Arab,
                    &[],
                )
                .expect("project_page_verses");
            let reading_unit_keys: Vec<&str> = proj
                .verses()
                .filter_map(|v| v.unit_key.as_deref())
                .collect();
            assert_eq!(
                reading_unit_keys, expected_unit_keys,
                "Reading List unit_keys mismatch vs frozen fixture on p.{page_num} {rewayah:?}"
            );
        }
    }

    // 1c. Real `qcf-pages.json` parity against `qcfSampledPages` + 6,236 `is_ayah_end` invariant (MAJOR-1)
    let qcf_path = qcf_pages_json_path();
    if qcf_path.is_file() {
        let qcf_index = QcfPagesIndex::from_file(&qcf_path).expect("parse real qcf-pages.json");
        assert_eq!(qcf_index.page_count(), 604);

        let total_qcf_ends: usize = (1..=604u16)
            .filter_map(|p| qcf_index.page(p))
            .flat_map(|p| p.lines.iter())
            .flat_map(|l| l.words.iter())
            .filter(|w| w.is_ayah_end)
            .count();
        assert_eq!(
            total_qcf_ends, 6236,
            "compact qcf-pages.json must mark all 6,236 ayah-end medallions as is_ayah_end = true"
        );

        let p1 = qcf_index.page(1).expect("QCF page 1");
        let p1_l2 = &p1.lines[1];
        assert_eq!(p1_l2.words.len(), 5);
        assert!(p1_l2.words[0..4].iter().all(|w| !w.is_ayah_end));
        assert!(p1_l2.words[4].is_ayah_end);

        let qcf_sampled = overlay_json["qcfSampledPages"]
            .as_object()
            .expect("qcfSampledPages");
        for (page_str, sample) in qcf_sampled {
            let page_num: u16 = page_str.parse().expect("page num");
            let page = qcf_index.page(page_num).expect("sampled QCF page");
            assert_eq!(
                page.lines.len(),
                sample["lineCount"].as_u64().expect("lineCount") as usize
            );
            let word_count: usize = page.lines.iter().map(|l| l.words.len()).sum();
            assert_eq!(
                word_count,
                sample["wordCount"].as_u64().expect("wordCount") as usize
            );
        }
    }

    // ── 2. Validate against `readingViewsHafs.golden.json` ───────────────────
    // Note: In RN's `readingViews.hafsGolden.test.tsx`, synthetic test keys `reading 1 idle`
    // (Surah 1, page 1), `reading 371 idle` (Surah 71, page 570), and `reading 403 idle`
    // (Surah 103, page 601) capture the Reading List rows for Surahs 1, 71, and 103.
    let reading_raw =
        fs::read_to_string(fixtures_dir.join("readingViewsHafs.golden.json")).expect("read golden");
    let reading_json: JsonValue = serde_json::from_str(&reading_raw).expect("parse golden");
    for (golden_key, real_page_num) in [
        ("reading 1 idle", 1u16),
        ("reading 371 idle", 570u16),
        ("reading 403 idle", 601u16),
    ] {
        let head = reading_json[golden_key]["head"]
            .as_array()
            .expect("golden head array");
        let expected_vks: Vec<&str> = head
            .iter()
            .filter_map(|item| {
                let arr = item.as_array()?;
                match arr.first()?.as_str()? {
                    "VerseItem" => arr.get(1)?["verse"]["verse_key"].as_str(),
                    "getThemeForVerse" => arr.get(1)?.as_str(),
                    _ => None,
                }
            })
            .collect();
        assert!(!expected_vks.is_empty());
        let proj = engine
            .project_page_verses(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                real_page_num,
                &TajweedConfig::disabled(),
                NumberingSystem::Arab,
                &[],
            )
            .expect("project golden page");
        let actual_vks: Vec<String> = proj
            .entries
            .iter()
            .filter_map(|e| match e {
                ReadingEntry::Verse(v) => Some(v.row_key.clone()),
                ReadingEntry::SurahHeader { .. } => None,
            })
            .collect();
        for expected_vk in &expected_vks {
            assert!(
                actual_vks.iter().any(|k| k == expected_vk),
                "readingViewsHafs.golden.json {golden_key}: expected {expected_vk} on page {real_page_num}, got {actual_vks:?}"
            );
        }
        // Verify ordering matches reading order
        let positions: Vec<usize> = expected_vks
            .iter()
            .map(|exp| {
                actual_vks
                    .iter()
                    .position(|k| k == exp)
                    .expect("expected verse present")
            })
            .collect();
        assert!(
            positions.windows(2).all(|w| w[0] < w[1]),
            "readingViewsHafs.golden.json {golden_key}: verse ordering mismatch"
        );
    }

    // ── 3. Validate against `mushaf_contract_reference.json` ─────────────────
    let contract_raw = fs::read_to_string(fixtures_dir.join("mushaf_contract_reference.json"))
        .expect("read contract");
    let contract_json: JsonValue = serde_json::from_str(&contract_raw).expect("parse contract");

    assert_eq!(
        contract_json["renderers"]["total_pages_all_renderers"]
            .as_u64()
            .expect("total pages"),
        604
    );
    for r in MushafRenderer::ALL {
        assert_eq!(r.total_pages(), 604);
    }
    assert_eq!(MushafScript::IndoPak.total_pages(), 604);

    // 20 canonical rewayah taxonomy slugs
    let bundled_ids: Vec<&str> = contract_json["rewayat"]["bundled_dk_rewayat"]
        .as_array()
        .expect("bundled_dk_rewayat")
        .iter()
        .filter_map(|r| r["id"].as_str())
        .collect();
    let rust_bundled_ids: Vec<&str> = REWAYAH_TAXONOMY
        .iter()
        .filter(|e| e.has_text_data)
        .map(|e| e.slug)
        .collect();
    assert_eq!(rust_bundled_ids, bundled_ids);

    // All 14 reading themes match hex-for-hex
    let rust_themes = all_reading_themes();
    assert_eq!(rust_themes.len(), 14);
    for mode_key in ["light", "dark"] {
        let items = contract_json["colors"]["reading_themes"][mode_key]
            .as_array()
            .expect("themes mode array");
        for item in items {
            let id = item["id"].as_str().expect("theme id");
            let bg = item["colors"]["background"].as_str().expect("bg");
            let text = item["colors"]["text"].as_str().expect("text");
            let found = rust_themes
                .iter()
                .find(|t| t.id == id)
                .unwrap_or_else(|| panic!("missing theme {id} in Rust all_reading_themes()"));
            assert!(
                found.background_hex.eq_ignore_ascii_case(bg),
                "theme {id} background mismatch: {} vs {bg}",
                found.background_hex
            );
            assert!(
                found.text_hex.eq_ignore_ascii_case(text),
                "theme {id} text mismatch: {} vs {text}",
                found.text_hex
            );
        }
    }
}
