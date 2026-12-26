// @ai-generated
//! Surahs, search and the Home screen.

use super::*;

#[test]
fn m5_surahs_juz_universal_search_cancellation_playlists_and_history() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    engine.load_reciters_json(sample_reciters_json().to_owned())?;

    // 1. 30 Juz sections + 28 Asc/Desc Juz breakpoints + Juz 30 "Juz 'Amma".
    let all30 = engine.all_juz_sections();
    assert_eq!(all30.len(), 30);
    assert_eq!(all30[0].juz, 1);
    assert_eq!(all30[0].start_page, 1);
    assert_eq!(all30[29].juz, 30);
    assert_eq!(all30[29].start_page, 582);
    assert_eq!(all30[29].label_en, "Juz 'Amma");
    assert_eq!(engine.juz_display_name(30, false), "Juz 'Amma");
    assert_eq!(engine.juz_display_name(30, true), "جزء عمّ");

    let asc_sections = engine.surah_juz_sections(FfiSurahSortMode::Asc);
    let desc_sections = engine.surah_juz_sections(FfiSurahSortMode::Desc);
    let rev_sections = engine.surah_juz_sections(FfiSurahSortMode::Revelation);
    assert_eq!(asc_sections.len(), 28);
    assert_eq!(desc_sections.len(), 28);
    assert!(rev_sections.is_empty());

    let built = engine.build_surah_list_items(FfiSurahSortMode::Asc, None, true, 1, true);
    assert_eq!(built.sticky_indices.len(), 28);
    assert_eq!(built.items.len(), 28 + 114);
    assert!(matches!(
        built.items.first(),
        Some(FfiSurahListRow::JuzHeader { juz: 1, .. })
    ));

    // 2. Fuzzy Surah search, Reciter rank, Universal search + cooperative cancellation.
    let surah_hits = engine.search_surahs("fatiha".to_owned(), Some(5), None)?;
    assert!(!surah_hits.is_empty());
    assert_eq!(surah_hits[0].surah_id, 1);

    let reciter_hits = engine.rank_reciters("mishary".to_owned(), Some(5), None)?;
    assert!(!reciter_hits.is_empty());
    assert_eq!(reciter_hits[0].reciter_id, "mishary-rashid-alafasy");

    let catalog_hits = engine.search_universal_catalog("kahf".to_owned(), None)?;
    assert!(
        catalog_hits
            .iter()
            .any(|h| matches!(h, FfiUnifiedCatalogHit::Surah { surah_id: 18, .. }))
    );

    let universal = engine.search_universal("mishary".to_owned(), None)?;
    assert!(!universal.is_quran_query);
    assert!(matches!(
        universal.quran_outcome,
        FfiQuranSearchOutcome::None
    ));
    assert!(universal.catalog_hits.iter().any(|h| matches!(
        h,
        FfiUnifiedCatalogHit::Reciter { reciter_id, .. } if reciter_id == "mishary-rashid-alafasy"
    )));

    // Pre-cancelled FfiCancellationToken returns BayaanError::Cancelled across all search APIs.
    let cancel = FfiCancellationToken::new();
    cancel.cancel();
    assert!(cancel.is_cancelled());
    assert!(matches!(
        engine.search_surahs("fatiha".to_owned(), None, Some(cancel.clone())),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.rank_reciters("mishary".to_owned(), None, Some(cancel.clone())),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.search_universal("fatiha".to_owned(), Some(cancel.clone())),
        Err(BayaanError::Cancelled)
    ));

    // Query classification & keyboard-layout swap helpers.
    assert!(engine.is_quran_query("الرحمن الرحيم".to_owned()));
    assert!(engine.may_be_root_query("ر ح م".to_owned()));
    let swapped = engine.swapped_quran_query("hgvplk".to_owned(), 0);
    assert!(swapped.is_some());

    // 3. Reciters localized display name, profile rewayat sort (Hafs first), 12 System Playlists.
    assert_eq!(
        engine.reciter_display_name("mishary-rashid-alafasy".to_owned(), true)?,
        Some("مشاري راشد العفاسي".to_owned())
    );
    let sorted_en = engine.list_reciters_sorted_by_name(false)?;
    assert_eq!(sorted_en.len(), 2);
    assert_eq!(sorted_en[0].id, "abdul-basit");

    let profile_rewayat = engine.sort_reciter_rewayat_for_profile("abdul-basit".to_owned())?;
    assert_eq!(profile_rewayat[0].id, "hafs");

    let playlists = engine.list_system_playlists_localized();
    assert_eq!(playlists.len(), 12);
    assert!(playlists.iter().all(|p| !p.title_ar.is_empty()));
    assert!(playlists.iter().all(|p| p.estimated_duration_secs > 0));
    let friday = engine.get_system_playlist("friday-essentials".to_owned());
    assert!(friday.is_some());

    let resolved = engine.resolve_reciter_for_system_playlist("friday-essentials".to_owned())?;
    assert!(resolved.is_some());

    // 4. Search history & typed recent search items (capped at 10, deduplicated).
    engine.search_history_push("universal".to_owned(), "Al-Kahf".to_owned())?;
    engine.search_history_push("universal".to_owned(), "Mishary".to_owned())?;
    let entries = engine.search_history_entries("universal".to_owned())?;
    assert_eq!(entries.len(), 2);
    assert_eq!(entries[0].query, "Mishary");
    assert!(engine.search_history_remove("universal".to_owned(), "al-kahf".to_owned())?);
    assert_eq!(
        engine.search_history_entries("universal".to_owned())?.len(),
        1
    );

    for i in 0..12 {
        let _ = engine.recent_search_items_push(FfiRecentSearchItem {
            kind: FfiRecentSearchItemKind::Surah,
            target_id: format!("{}", i + 1),
            positions: Vec::new(),
            display_label: Some(format!("Surah {}", i + 1)),
            payload_json: None,
            timestamp_ms: 1_000 + i64::from(i),
        })?;
    }
    let recents = engine.recent_search_items_list()?;
    assert_eq!(recents.len(), 10);
    assert_eq!(recents[0].target_id, "12");
    assert!(engine.recent_search_items_remove(FfiRecentSearchItemKind::Surah, "12".to_owned())?);
    assert_eq!(engine.recent_search_items_clear()?, 9);

    Ok(())
}

#[test]
fn m6_rich_home_feed_shelves_heroes_and_adhkar_v9_ffi() -> TestResult {
    let engine = BayaanEngine::in_memory()?;
    engine.load_reciters_json(sample_reciters_json().to_owned())?;
    engine.load_adhkar_json(sample_adhkar_json().to_owned())?;

    // Friday morning local context: 2026-04-10 08:30 UTC (1=Sun .. 7=Sat -> Friday = 6).
    let friday_morning = FfiLocalTimeContext {
        now_unix_ms: 1_775_809_800_000,
        local_ymd: "2026-04-10".to_owned(),
        local_hour: 8,
        local_weekday: 6,
        tz_offset_minutes: 0,
    };

    let feed = engine.build_rich_home_feed(friday_morning.clone(), default_home_options(42))?;
    // Strictly 12 branding.js shelves (NO Khatmah shelf!).
    assert_eq!(feed.shelves.len(), 12);
    assert!(feed.shelves.iter().all(|s| s.id != "khatmah"));
    assert_eq!(feed.shelves[0].kind, FfiHomeShelfKind::ContinueListening);
    assert_eq!(feed.shelves[11].kind, FfiHomeShelfKind::Collection);
    assert!(feed.situational.is_friday_kahf_window);
    assert!(!feed.situational.is_bedtime_mulk_window);
    assert_eq!(
        feed.situational.adhkar_clock_window,
        AdhkarTimeWindow::Morning
    );
    assert!(!feed.hero_cards.browse_all_hero.title_en.is_empty());

    // Bedtime window: 22:30 Tuesday -> Bedtime Al-Mulk (Tuesday = 3).
    let bedtime = FfiLocalTimeContext {
        now_unix_ms: 1_775_601_000_000,
        local_ymd: "2026-04-07".to_owned(),
        local_hour: 22,
        local_weekday: 3,
        tz_offset_minutes: 0,
    };
    let night_feed = engine.build_rich_home_feed(bedtime, default_home_options(42))?;
    assert!(night_feed.situational.is_bedtime_mulk_window);
    assert!(!night_feed.situational.is_friday_kahf_window);

    // Random recitation picks, iPad layout, Hero theme, Mesh palettes, HomeCardOptionsSheet.
    let picks = engine.pick_random_recitations(5, 77)?;
    assert_eq!(picks.len(), 5);
    let ipad = engine.compute_ipad_shelf_layout(1024.0);
    assert!(ipad.num_columns >= 4);
    assert!(ipad.card_width > 120.0);
    let theme = engine.pick_hero_theme(42);
    assert!(!theme.key.is_empty());
    let mesh = engine.mesh_palette_for_surah(18);
    assert_eq!(mesh.colors.len(), 4);
    assert_eq!(
        engine
            .mesh_palette_for_key("friday-sunnah".to_owned())
            .colors
            .len(),
        4
    );
    assert!(!engine.format_remaining_time(125.0, 300.0).is_empty());

    let card_plan = engine.resolve_home_card_options(FfiHomeCardOptionsInput {
        reciter_id: "mishary-rashid-alafasy".to_owned(),
        reciter_name: "Mishary Rashid Alafasy".to_owned(),
        surah_id: Some(18),
        surah_name: Some("Al-Kahf".to_owned()),
        rewayat_id: Some("hafs".to_owned()),
        user_recitation_id: None,
        upload_resolved: false,
        upload_reciter_id: None,
        upload_surah_id: None,
        is_favorite_reciter: false,
        is_loved: false,
        variant: FfiHomeCardVariant::Recent,
    });
    assert!(card_plan.can_share);
    assert!(
        card_plan
            .actions
            .iter()
            .any(|a| a.id == FfiHomeCardActionId::Continue)
    );

    // Adhkar v9: 29 illustration sets (58 illustrations), evening override, segments, Play-All & reducer.
    let all_illus = engine.adhkar_all_illustrations();
    assert_eq!(all_illus.len(), 29);
    assert!(
        engine
            .adhkar_illustration_for_super_category("morning-adhkar".to_owned())
            .is_some()
    );

    let main_bento = engine.adhkar_bento_interleaved(FfiSuperCategorySection::Main)?;
    let other_bento = engine.adhkar_bento_interleaved(FfiSuperCategorySection::Other)?;
    assert_eq!(main_bento.len(), 13);
    assert_eq!(other_bento.len(), 16);

    let evening_audio =
        engine.resolve_adhkar_audio_detailed(Some("evening-adhkar".to_owned()), "d1".to_owned())?;
    let evening_audio = evening_audio.ok_or("expected evening audio")?;
    assert!(evening_audio.is_override);
    assert_eq!(
        evening_audio.audio_file.as_deref(),
        Some("adhkar_evening_d1.mp3")
    );

    let segments = engine.adhkar_parse_arabic_segments(
        "يقول: ((أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ)) [ثلاثاً]".to_owned(),
        Vec::new(),
    );
    assert!(segments.len() >= 2);
    let copy = engine.adhkar_copy_text("يقول: ((أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ))".to_owned());
    assert!(!copy.contains("(("));
    assert!(copy.contains("أَصْبَحْنَا"));
    assert!(
        !engine
            .adhkar_preview_text("سُبْحَانَ اللَّهِ".to_owned())
            .is_empty()
    );

    let queue =
        engine.adhkar_build_play_all_queue_for_super_category("morning-adhkar".to_owned())?;
    assert_eq!(queue.items.len(), 2);
    assert_eq!(queue.playable_count, 2);

    let time_queue = engine.adhkar_build_play_all_queue_for_time_window(friday_morning.clone())?;
    assert_eq!(time_queue.list_id, "morning-adhkar");

    let widget_period = engine.adhkar_widget_period(friday_morning.clone())?;
    assert_eq!(widget_period, AdhkarTimeWindow::Morning);
    let period_spec = engine.adhkar_period_spec(widget_period);
    assert_eq!(period_spec.super_category_id, "morning-adhkar");
    assert!(
        engine.adhkar_next_window_boundary_ms(friday_morning.clone())? > friday_morning.now_unix_ms
    );

    let session = engine.adhkar_reduce_session(
        None,
        FfiAdhkarSessionEvent::PressPlayAll {
            queue: queue.clone(),
        },
        10_000,
    );
    let session = session.ok_or("expected active session")?;
    assert_eq!(session.mode, FfiAdhkarPlaybackMode::All);
    assert_eq!(session.status, FfiAdhkarPlaybackStatus::Loading);
    let playing = engine
        .adhkar_reduce_session(
            Some(session.clone()),
            FfiAdhkarSessionEvent::PlayStarted {
                token: session.track_token,
            },
            11_000,
        )
        .ok_or("expected playing session")?;
    assert_eq!(playing.status, FfiAdhkarPlaybackStatus::Playing);
    assert_eq!(
        engine.adhkar_play_all_button_state(Some(playing.clone()), "morning-adhkar".to_owned()),
        FfiPlayAllButtonState::Playing
    );
    let paused = engine
        .adhkar_reduce_session(Some(playing), FfiAdhkarSessionEvent::PlayerPaused, 12_000)
        .ok_or("expected paused session")?;
    assert_eq!(paused.status, FfiAdhkarPlaybackStatus::Paused);
    assert_eq!(
        engine.adhkar_play_all_button_state(Some(paused), "morning-adhkar".to_owned()),
        FfiPlayAllButtonState::Paused
    );
    assert!(!engine.adhkar_is_session_expired("sleep".to_owned(), 10_000, 0, 10_000 + 60_000));
    assert!(engine.adhkar_is_session_expired(
        "sleep".to_owned(),
        10_000,
        0,
        10_000 + 25 * 3_600_000
    ));

    // Verify the staged production v9 adhkar.json (SHA-256 + 425-MP3 + 55 Quran rows) when present.
    let prod_adhkar = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../ios/BayaanApp/Resources/bayaan_data/data/adhkar.json");
    if prod_adhkar.is_file() {
        let raw = fs::read_to_string(&prod_adhkar)?;
        let loaded = engine.load_adhkar_json_verified_v9(raw)?;
        assert_eq!(loaded, 412);
        assert!(engine.adhkar_is_verified_v9()?);
        let audit = engine.audit_adhkar_bundled_audio()?;
        assert_eq!(audit.total_bundled_mp3s, 425);
        assert_eq!(audit.regular_mp3s, 406);
        assert_eq!(audit.evening_mp3s, 19);
        assert_eq!(audit.active_evening_overrides, 13);
        let quran_passages = engine
            .adhkar_quran_passages_for_dhikr("75".to_owned())?
            .ok_or("expected Ayat al-Kursi passage for dhikr 75")?;
        assert_eq!(quran_passages.spans[0].surah, 2);
        assert_eq!(quran_passages.spans[0].ayah_from, 255);
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): ios/BayaanApp/Resources/bayaan_data/data/adhkar.json"
        );
    }

    Ok(())
}
