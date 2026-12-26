// @ai-generated
//! The situational and hero cards of the Home screen.

use super::*;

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
