// @ai-generated
//! Surahs, juz and pages.

use super::*;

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
