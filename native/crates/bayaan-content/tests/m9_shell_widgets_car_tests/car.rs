// @ai-generated
//! The car snapshot and voice search.

use super::*;

// ═════════════════════════════════════════════════════════════════════════════
// 4. CarPlay & Android Auto Snapshot, 250-Reciter Cap, 30 Juz, Artwork Base,
//    6 Search Recents Ring Buffer & Voice Search (IR-AND-003)
// ═════════════════════════════════════════════════════════════════════════════

#[test]
fn car_snapshot_enforces_4_tabs_250_reciter_cap_30_juz_artwork_base_and_6_recents() -> TestResult {
    // Build 320 reciters (15 favorites + 305 non-favorites) to verify the 250-reciter cap.
    let mut reciters = Vec::with_capacity(320);
    for i in 0..15 {
        reciters.push(sample_reciter(
            &format!("fav-{i:02}"),
            &format!("Z-Favorite Reciter {i:02}"),
            true,
            false,
        ));
    }
    reciters.push(sample_reciter("rec-mishary", "Mishary Alafasi", true, true));
    for i in 0..304 {
        reciters.push(sample_reciter(
            &format!("rec-{i:03}"),
            &format!("Reciter {i:03}"),
            false,
            false,
        ));
    }

    // @ai-start
    // One recent per reciter: a second surah by the same reciter would replace its card.
    let recent_reciter = |i: u16| match i {
        2 => "rec-mishary".to_owned(),
        _ => format!("rec-{i:03}"),
    };
    // @ai-end
    // Build 10 recent tracks to verify Jump Back In keeps 10 and Search Recents caps at 6.
    let now_ms = 1_796_994_000_000i64;
    let recent_tracks: Vec<PlannerTrackInput> = (1u16..=10)
        .map(|i| PlannerTrackInput {
            surah_id: i,
            surah_name: None,
            reciter_id: recent_reciter(i), // @ai
            reciter_name: "Mishary Alafasi".to_owned(),
            rewayat_id: Some(format!("rw-{}-hafs", recent_reciter(i))), // @ai
            is_user_upload: false,
            user_recitation_id: None,
            progress: if i == 1 {
                0.97 // FullyPlayed
            } else if i == 2 {
                0.45 // PartiallyPlayed
            } else {
                0.0 // NotPlayed
            },
            duration_sec: 600.0,
            timestamp_ms: now_ms - i64::from(i) * 1_000,
        })
        .collect();

    // Friday daytime -> Friday Al-Kahf card must appear in For right now.
    let friday = make_time(2026, 12, 11, 6, 14, 0);
    let input = CarSnapshotInput {
        now_unix_ms: now_ms,
        reciters,
        default_reciter_id: Some("rec-mishary".to_owned()),
        recent_tracks,
        loved_tracks: vec![PlannerLovedTrackInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 18,
            timestamp_ms: now_ms - 500,
            is_user_upload: false,
        }],
        downloads: vec![PlannerDownloadInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 2,
            completed: true,
            download_date_ms: now_ms - 2_000,
        }],
        user_playlists: vec![PlannerUserPlaylistInput {
            id: "pl-commute".to_owned(),
            name: "Commute".to_owned(),
            color: "#0F766E".to_owned(),
            updated_at_ms: now_ms - 3_000,
            items: vec![PlannerPlaylistItemInput {
                id: "item-1".to_owned(),
                surah_id: 36,
                reciter_id: "rec-mishary".to_owned(),
                rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
                order_index: 0,
                user_recitation_id: None,
            }],
        }],
        system_playlists: vec![PlannerSystemPlaylistInput {
            id: "evening-serenity".to_owned(),
            title: "Evening Serenity".to_owned(),
            subtitle: "Calm surahs".to_owned(),
            background_color: "#1D4ED8".to_owned(),
            order: 1,
            items: vec![(67, None), (36, None)],
        }],
        // @ai-start
        uploads: vec![PlannerUploadInput {
            id: "up-1".to_owned(),
            original_filename: "taraweeh-clip.m4a".to_owned(),
            surah_id: Some(18),
            playable: true,
            ..PlannerUploadInput::default()
        }],
        play_counts: Vec::new(),
        // @ai-end
        uploads_enabled: true,
        surah_artwork_base: None,
    };

    let snap = build_car_snapshot(&input, &friday)?;
    let cov = validate_car_snapshot_coverage(&snap);
    assert!(cov.is_valid(), "car coverage failed: {:?}", cov.errors);

    // 1. Exact 4 root tabs + CarPlay tab overflow rule.
    assert_eq!(
        snap.tabs,
        [
            CarTabKind::Home,
            CarTabKind::Library,
            CarTabKind::Reciters,
            CarTabKind::Surahs
        ]
    );
    assert_eq!(CAR_ROOT_TABS.len(), 4);
    assert_eq!(CAR_ROOT_TABS[0].media_id, "tab:home");
    assert_eq!(CAR_ROOT_TABS[3].media_id, "tab:surahs");
    let overflow = resolve_carplay_tab_bar(true, 4);
    assert_eq!(
        overflow.titled_tabs,
        vec![CarTabKind::Home, CarTabKind::Library, CarTabKind::Surahs]
    );
    assert!(overflow.detached_search_tab_enabled);
    let no_siri = resolve_carplay_tab_bar(false, 4);
    assert_eq!(no_siri.titled_tabs.len(), 4);
    assert!(!no_siri.detached_search_tab_enabled);

    // 2. Exact surahArtworkBase & normalization hardening.
    assert_eq!(snap.surah_artwork_base, CAR_SURAH_ARTWORK_BASE);
    assert_eq!(
        snap.surah_artwork_base,
        "https://cdn.thebayaan.com/assets/car/surah/"
    );
    assert_eq!(
        normalize_surah_artwork_base(Some("https://cdn.example.com/cards")),
        "https://cdn.example.com/cards/"
    );
    assert_eq!(
        normalize_surah_artwork_base(Some("http://insecure.example.com/cards/")),
        CAR_SURAH_ARTWORK_BASE
    );
    assert_eq!(
        normalize_surah_artwork_base(Some("https://cdn.example.com/../evil/")),
        CAR_SURAH_ARTWORK_BASE
    );
    assert_eq!(
        build_car_surah_artwork_url(None, 18).as_deref(),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png")
    );
    assert_eq!(
        build_car_surah_artwork_url_for_style(None, 18, false).as_deref(),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png")
    );
    assert_eq!(
        build_car_surah_artwork_url_for_style(None, 18, true).as_deref(),
        Some("https://cdn.thebayaan.com/assets/car/surah/18-light.png")
    );
    assert!(build_car_surah_artwork_url(None, 115).is_none());
    assert!(build_car_surah_artwork_url_for_style(None, 0, true).is_none());

    // 3. Reciters hard-capped at 250 with favorites first.
    assert_eq!(snap.total_reciters_before_cap, 320);
    assert_eq!(snap.reciters.len(), CAR_MAX_RECITERS);
    assert!(snap.reciters[..16].iter().all(|r| r.is_favorite));
    assert!(snap.reciters[16..].iter().all(|r| !r.is_favorite));

    // 4. All 114 surahs grouped across Juz 1..=30.
    assert_eq!(snap.surahs.len(), 114);
    let juz_groups = build_car_juz_groups();
    assert_eq!(juz_groups[0].title, "Juz 1\u{2013}2"); // Juz 2 is all Al-Baqarah
    assert_eq!(juz_groups.last().map(|g| g.end_number), Some(30));
    assert_eq!(build_car_all_30_juz_groups().len(), 30);

    // 5. Download status & completion percentage propagated to items.
    let expected_dl_key = car_download_key("rec-mishary", "rw-rec-mishary-hafs", 2);
    assert_eq!(snap.downloaded_keys, vec![expected_dl_key]);
    let jump_sec = snap
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .ok_or("missing jump-back-in")?;
    assert_eq!(jump_sec.items.len(), 10);
    assert_eq!(
        jump_sec.items[0].completion_status,
        CarCompletionStatus::FullyPlayed
    );
    assert_eq!(jump_sec.items[0].progress, Some(0.97));
    assert_eq!(
        jump_sec.items[1].completion_status,
        CarCompletionStatus::PartiallyPlayed
    );
    assert!(jump_sec.items[1].is_downloaded); // Surah 2 is downloaded!
    assert_eq!(
        jump_sec.items[2].completion_status,
        CarCompletionStatus::NotPlayed
    );
    assert_eq!(
        car_completion_for_progress(Some(1.5)),
        (CarCompletionStatus::FullyPlayed, Some(1.0))
    );

    // Friday Al-Kahf appears in For right now; night snapshot includes Bedtime Al-Mulk.
    let for_now = snap
        .home
        .sections
        .iter()
        .find(|s| s.id == "for-now")
        .ok_or("missing for-now")?;
    assert!(for_now.items.iter().any(|i| i.id == "now:kahf"));

    let night = make_time(2026, 12, 10, 5, 22, 0); // Thursday 22:00 (both Friday window + Bedtime!)
    let night_snap = build_car_snapshot(&input, &night)?;
    let night_for_now = night_snap
        .home
        .sections
        .iter()
        .find(|s| s.id == "for-now")
        .ok_or("missing night for-now")?;
    assert!(night_for_now.items.iter().any(|i| i.id == "now:kahf"));
    assert!(night_for_now.items.iter().any(|i| i.id == "now:mulk"));

    // 6. Search recents cap (6) + CarSearchRecentsBuffer ring-buffer semantics.
    assert_eq!(snap.search_recents.len(), CAR_SEARCH_RECENTS_LIMIT);
    assert_eq!(car_search_recents(&snap).len(), CAR_SEARCH_RECENTS_LIMIT);

    let mut ring = CarSearchRecentsBuffer::new();
    assert_eq!(ring.capacity(), 6);
    assert!(ring.is_empty());
    for i in 1..=8u16 {
        ring.push(CarItem {
            id: format!("item-{i}"),
            title: format!("Surah {i}"),
            subtitle: None,
            artwork: CarArtwork::Surah { surah_id: i },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Random,
            },
        });
    }
    assert_eq!(ring.len(), 6);
    assert_eq!(
        ring.to_vec()
            .iter()
            .map(|i| i.id.as_str())
            .collect::<Vec<_>>(),
        vec!["item-8", "item-7", "item-6", "item-5", "item-4", "item-3"]
    );
    // Pushing existing item-5 moves it to front without eviction.
    ring.push(CarItem {
        id: "item-5".to_owned(),
        title: "Surah 5".to_owned(),
        subtitle: None,
        artwork: CarArtwork::Icon {
            name: CarIconName::Loved,
            hex: None,
        },
        progress: None,
        duration: None,
        completion_status: CarCompletionStatus::NotPlayed,
        is_downloaded: false,
        action: CarItemAction::Play {
            request: CarPlayRequest::Random,
        },
    });
    assert_eq!(ring.len(), 6);
    assert_eq!(ring.to_vec()[0].id, "item-5");
    assert!(ring.remove("item-5"));
    assert_eq!(ring.len(), 5);
    let seeded = CarSearchRecentsBuffer::from_items(&jump_sec.items);
    assert_eq!(seeded.len(), 6);
    ring.clear();
    assert!(ring.is_empty());

    // Rate cycling & page slicing helpers.
    assert_eq!(CAR_PLAYBACK_RATES, [0.75, 1.0, 1.25, 1.5]);
    assert_eq!(car_next_playback_rate(0.75), 1.0);
    assert_eq!(car_next_playback_rate(1.5), 0.75);
    assert_eq!(car_slice_page(&[1, 2, 3, 4, 5], 1, 2), vec![3, 4]);
    assert!(car_slice_page(&[1, 2, 3], 5, 2).is_empty());

    Ok(())
}

#[test]
fn car_voice_search_and_aliases_match_siri_and_android_auto_contract() -> TestResult {
    let now_ms = 1_796_994_000_000i64;
    let time = make_time(2026, 12, 11, 6, 12, 0);
    let input = CarSnapshotInput {
        now_unix_ms: now_ms,
        reciters: vec![
            sample_reciter("rec-mishary", "Mishary Alafasi", true, true),
            sample_reciter("rec-sudais", "Abdulrahman Alsudaes", false, false),
        ],
        default_reciter_id: Some("rec-mishary".to_owned()),
        recent_tracks: vec![PlannerTrackInput {
            surah_id: 18,
            surah_name: Some("Al-Kahf".to_owned()),
            reciter_id: "rec-mishary".to_owned(),
            reciter_name: "Mishary Alafasi".to_owned(),
            rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
            is_user_upload: false,
            user_recitation_id: None,
            progress: 0.25,
            duration_sec: 1200.0,
            timestamp_ms: now_ms - 1_000,
        }],
        loved_tracks: vec![PlannerLovedTrackInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 36,
            timestamp_ms: now_ms - 2_000,
            is_user_upload: false,
        }],
        downloads: vec![PlannerDownloadInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 67,
            completed: true,
            download_date_ms: now_ms - 3_000,
        }],
        user_playlists: Vec::new(),
        system_playlists: Vec::new(),
        // @ai-start
        uploads: vec![PlannerUploadInput {
            id: "up-1".to_owned(),
            original_filename: "my-recitation.m4a".to_owned(),
            playable: true,
            ..PlannerUploadInput::default()
        }],
        play_counts: Vec::new(),
        // @ai-end
        uploads_enabled: true,
        surah_artwork_base: None,
    };

    let snap = build_car_snapshot(&input, &time)?;

    // Text folding / phonetic / fuzzy primitives.
    assert_eq!(car_voice_normalize("Surat Al-Kahf"), "kahf");
    assert_eq!(car_voice_normalize("الكهف"), "كهف");
    assert_eq!(
        car_voice_tokens("Sheikh Mishary Al-Afasy"),
        vec!["mishary", "afasy"]
    );
    assert_eq!(car_voice_phonetic("yaseen"), car_voice_phonetic("yasin"));
    assert_eq!(car_voice_phonetic("baqarah"), car_voice_phonetic("baqara"));
    assert_eq!(car_voice_distance("kahf", "kaf"), 1);
    assert!(car_voice_is_near("mishary", "mishari"));
    assert_eq!(
        car_voice_split_reciter("Al-Kahf by Mishary"),
        ("Al-Kahf".to_owned(), Some("Mishary".to_owned()))
    );

    // 1. "Al-Kahf by Sudais" resolves Surah 18 with Sudais.
    let kahf_sudais = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("Surah Al-Kahf by Sudais"),
        None,
        false,
        false,
        5,
    );
    assert!(!kahf_sudais.is_empty());
    assert_eq!(kahf_sudais[0].kind, CarVoiceMatchKind::Item);
    assert_eq!(
        kahf_sudais[0].artist.as_deref(),
        Some("Abdulrahman Alsudaes")
    );
    assert!(matches!(
        kahf_sudais[0].request,
        CarPlayRequest::Surah {
            surah_id: 18,
            ref reciter_id,
            ..
        } if reciter_id == "rec-sudais"
    ));

    // 2. Phonetic spelling "Yaseen" resolves Surah 36.
    let yaseen = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("Yaseen"),
        None,
        false,
        false,
        5,
    );
    assert!(!yaseen.is_empty());
    assert!(matches!(
        yaseen[0].request,
        CarPlayRequest::Surah { surah_id: 36, .. }
    ));

    // 3. List aliases: "my liked" (with shuffle) -> Loved, "offline" -> Downloads, "recordings" -> Uploads.
    let aliases = car_voice_list_aliases();
    assert!(aliases["loved"].contains(&"liked".to_owned()));
    assert!(aliases["downloads"].contains(&"offline".to_owned()));
    assert!(aliases["uploads"].contains(&"recordings".to_owned()));

    let liked = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("my liked"),
        None,
        false,
        true,
        5,
    );
    assert!(!liked.is_empty());
    assert_eq!(liked[0].kind, CarVoiceMatchKind::Playlist);
    assert_eq!(
        liked[0].request,
        CarPlayRequest::Loved {
            shuffle: Some(true),
            start_index: Some(0)
        }
    );

    let offline = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("offline"),
        None,
        false,
        false,
        5,
    );
    assert!(!offline.is_empty());
    assert_eq!(
        offline[0].request,
        CarPlayRequest::Downloads {
            start_index: Some(0)
        }
    );

    let recordings = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("recordings"),
        None,
        true,
        false,
        5,
    );
    assert!(!recordings.is_empty());
    assert_eq!(
        recordings[0].request,
        CarPlayRequest::Uploads {
            start_index: Some(0)
        }
    );

    // 4. Reciter-only spoken query "Play Mishary" resumes their latest Jump Back In track.
    let mishary = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("Mishary"),
        None,
        false,
        false,
        5,
    );
    assert!(!mishary.is_empty());
    assert_eq!(mishary[0].artist.as_deref(), Some("Mishary Alafasi"));

    // 5. Empty query resumes top Jump Back In entry.
    let resume = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some(""),
        None,
        false,
        false,
        5,
    );
    assert_eq!(resume.len(), 1);
    assert_eq!(
        resume[0].request,
        CarPlayRequest::Resume {
            recitation_id: None
        }
    );

    // Vocabulary metadata donated for Siri & Android Auto.
    assert!(
        snap.voice_search
            .reciter_vocabulary
            .contains(&"Mishary Alafasi".to_owned())
    );
    assert_eq!(snap.voice_search.library_surah_count, 114);
    Ok(())
}
