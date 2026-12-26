// @ai-generated
//! The shelves of the Home screen.

use super::*;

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
