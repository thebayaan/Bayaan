// @ai-generated
//! The adhkar catalogue, its audio and its sessions.

use super::*;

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
