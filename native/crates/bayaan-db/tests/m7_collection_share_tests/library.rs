// @ai-generated
//! The shared contract, favorites, playlists, adhkar, searches and downloads.

use super::*;

#[test]
fn m7_fixture_manifest_and_contract_invariants_match_rust_constants() {
    let Some(fixture_dir) = m7_fixtures_dir() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): m0_baseline/m7_fixtures"
        );
        return;
    };
    let manifest_path = fixture_dir.join("MANIFEST.json");
    let manifest_raw = std::fs::read_to_string(&manifest_path).expect("read MANIFEST.json");
    let manifest: serde_json::Value = serde_json::from_str(&manifest_raw).expect("parse manifest");
    assert_eq!(manifest["milestone"].as_str(), Some("M7"));
    assert_eq!(manifest["immutable"].as_bool(), Some(true));

    let contract = load_m7_contract_fixture(&fixture_dir);

    // 1. Collection root has strictly 7 categories and ZERO Highlights screen
    let categories =
        contract["collection_root_and_ipad_shell"]["phone_collection_home"]["categories_ordered"]
            .as_array()
            .expect("categories_ordered");
    let ids: Vec<&str> = categories.iter().filter_map(|c| c["id"].as_str()).collect();
    assert_eq!(
        ids,
        vec![
            "playlists",
            "reciters",
            "downloads",
            "loved",
            "bookmarks",
            "notes",
            "uploads"
        ]
    );
    assert_eq!(
        contract["collection_root_and_ipad_shell"]["no_highlights_collection_screen_invariant"]
            ["verified"]
            .as_bool(),
        Some(true)
    );

    // 2. Strict flat bookmarks invariant (zero bookmark folders!)
    assert_eq!(
        contract["bookmarks_highlights_and_notes"]["no_bookmark_folders_invariant"]["verified"]
            .as_bool(),
        Some(true)
    );
    let bookmark_tint = contract["bookmarks_highlights_and_notes"]["bookmarks_ui_and_mushaf_integration"]
        ["mushaf_persistent_tint"]["color_rgba"]
        .as_str();
    assert_eq!(bookmark_tint, Some(BOOKMARK_HIGHLIGHT_COLOR_RGBA));
    assert_eq!(bookmark_tint, Some(RN_BOOKMARK_TINT_RGBA));

    // 3. 5-color highlights exact RGBA values
    let palette =
        contract["bookmarks_highlights_and_notes"]["highlights_5_colors"]["palette_ordered"]
            .as_array()
            .expect("5 highlight colors");
    assert_eq!(palette.len(), 5);
    for (idx, color) in HighlightColor::ALL.iter().enumerate() {
        assert_eq!(palette[idx]["id"].as_str(), Some(color.as_name()));
        assert_eq!(palette[idx]["id"].as_str(), Some(RN_HIGHLIGHT_COLORS[idx]));
        assert_eq!(palette[idx]["rgba"].as_str(), Some(color.rgba_overlay()));
    }

    // 4. User playlist contract (12 predefined colors + 50 char max name)
    let pl_contract =
        &contract["playlists_user_and_system"]["user_playlists"]["create_and_edit_contract"];
    assert_eq!(
        pl_contract["max_name_length"].as_u64(),
        Some(PLAYLIST_MAX_NAME_LENGTH as u64)
    );
    let colors: Vec<&str> = pl_contract["predefined_colors_12"]
        .as_array()
        .expect("12 colors")
        .iter()
        .filter_map(|c| c.as_str())
        .collect();
    assert_eq!(colors.as_slice(), &PLAYLIST_PREDEFINED_COLORS);

    // 5. Uploads & iOS ShareExtension contract constants
    let uploads = &contract["uploaded_audio_and_share_extension"];
    assert_eq!(
        uploads["storage_and_database"]["large_file_warning_bytes"].as_u64(),
        Some(UPLOAD_LARGE_FILE_WARNING_BYTES)
    );
    assert_eq!(
        uploads["storage_and_database"]["audio_directory"].as_str(),
        Some("Documents/user-recitations/")
    );
    assert_eq!(UPLOADS_SUBDIR, "user-recitations");
    assert_eq!(
        uploads["metadata_editing"]["fields"]["other_mode"]["title_max_length"].as_u64(),
        Some(UPLOAD_OTHER_TITLE_MAX_LEN as u64)
    );
    let mimes: Vec<&str> = uploads["document_import"]["allowed_mime_types"]
        .as_array()
        .expect("mimes")
        .iter()
        .filter_map(|m| m.as_str())
        .collect();
    assert_eq!(mimes.as_slice(), &UPLOAD_ALLOWED_MIME_TYPES);
    let styles: Vec<&str> =
        uploads["metadata_editing"]["fields"]["more_options_collapsible"]["style_options"]
            .as_array()
            .expect("styles")
            .iter()
            .filter_map(|s| s.as_str())
            .collect();
    assert_eq!(styles.as_slice(), &UPLOAD_STYLE_OPTIONS);

    let orphan = &uploads["orphan_check"];
    assert_eq!(
        orphan["async_storage_key"].as_str(),
        Some(UPLOAD_ORPHAN_CHECK_META_KEY)
    );
    assert_eq!(
        orphan["interval_ms"].as_i64(),
        Some(UPLOAD_ORPHAN_CHECK_INTERVAL_MS)
    );
    assert_eq!(
        orphan["post_boot_delay_ms"].as_u64(),
        Some(UPLOAD_ORPHAN_CHECK_DELAY_MS)
    );

    let ext = &uploads["ios_share_extension_handoff"];
    assert_eq!(
        ext["app_group_identifier"].as_str(),
        Some(SHARE_EXTENSION_APP_GROUP)
    );
    assert_eq!(
        ext["shared_user_defaults_key"].as_str(),
        Some(SHARE_EXTENSION_DEFAULTS_KEY)
    );
    assert_eq!(ext["url_scheme"].as_str(), Some(SHARE_EXTENSION_URL_SCHEME));
    assert_eq!(
        ext["extension_config"]["activation_max_files"].as_u64(),
        Some(SHARE_EXTENSION_MAX_FILES as u64)
    );

    // 6. Share Card Studio contract values (2 themes, 1080 width, zero PHPhotoLibrary)
    let share = &contract["share_card_studio_and_sharing"];
    assert_eq!(share["themes_contract"]["theme_count"].as_u64(), Some(2));
    assert_eq!(
        share["themes_contract"]["theme_picker_exists"].as_bool(),
        Some(false)
    );
    assert_eq!(
        share["themes_contract"]["light"]["background"].as_str(),
        Some("#f4f3ec")
    );
    assert_eq!(
        share["themes_contract"]["dark"]["background"].as_str(),
        Some("#050b10")
    );
    assert_eq!(
        share["canvas_and_aspect_ratio_contract"]["fixed_export_width_px"].as_u64(),
        Some(1080)
    );
    assert_eq!(
        share["canvas_and_aspect_ratio_contract"]["aspect_ratio_selector_exists"].as_bool(),
        Some(false)
    );
    assert_eq!(
        share["export_actions_and_zero_photo_library_invariant"]
            ["zero_phphotolibrary_save_to_photos_verified"]
            .as_bool(),
        Some(true)
    );
}

#[test]
fn favorite_reciters_batch_remap_and_loved_surahs_upload_isolation() {
    let db = UserDb::open_in_memory().expect("user db");

    // Favorite reciters batch preserves original timestamp of kept reciters
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "mishary".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        created_at_ms: 100,
    })
    .expect("add mishary");
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "husary".to_owned(),
        rewayat_id: None,
        created_at_ms: 200,
    })
    .expect("add husary");

    let updated_favs = db
        .set_favorite_reciters_batch(&["mishary", "minshawi"], 500)
        .expect("batch set");
    assert_eq!(updated_favs.len(), 2);
    assert!(!db.is_favorite_reciter("husary").expect("husary removed"));
    let mishary = updated_favs
        .iter()
        .find(|f| f.reciter_id == "mishary")
        .expect("mishary kept");
    assert_eq!(mishary.created_at_ms, 100);
    assert_eq!(db.count_favorite_reciters().expect("count"), 2);

    // Loved Surahs: exact upload isolation (`lovedStore.ts::isSameLovedRecitation`)
    // 1. Love catalogue recitation (18, mishary, hafs)
    assert!(
        db.toggle_loved_recitation(18, Some("mishary"), Some("hafs"), None, 1000)
            .expect("love catalogue")
    );
    // 2. Love personal upload up-1 tagged with the SAME reciter & surah (and empty rewayat)
    assert!(
        db.toggle_loved_recitation(18, Some("mishary"), None, Some("up-1"), 1100)
            .expect("love upload 1")
    );
    // 3. Love a second personal upload up-2 also tagged with the SAME reciter & surah
    assert!(
        db.toggle_loved_recitation(18, Some("mishary"), None, Some("up-2"), 1200)
            .expect("love upload 2")
    );
    assert_eq!(db.list_favorite_surahs().expect("all 3 coexist").len(), 3);

    // Catalogue check with another rewayat ("warsh") MUST NOT falsely match upload rows!
    assert!(
        !db.is_loved_recitation(18, Some("mishary"), Some("warsh"), None)
            .expect("warsh must not match uploads")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), Some("hafs"), None)
            .expect("hafs loved")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), None, Some("up-1"))
            .expect("up-1 loved")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), None, Some("up-2"))
            .expect("up-2 loved")
    );

    // Unloving upload up-1 MUST NOT unlove catalogue or up-2!
    assert!(
        !db.toggle_loved_recitation(18, Some("mishary"), None, Some("up-1"), 1300)
            .expect("unlove up-1")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), Some("hafs"), None)
            .expect("catalogue untouched")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary"), None, Some("up-2"))
            .expect("up-2 untouched")
    );

    // Reciter merge remaps across favorites, loved, playlists, uploads, downloads
    let remap = db
        .remap_reciter_id("mishary", "mishary-canonical")
        .expect("remap");
    assert_eq!(remap.favorite_reciters_updated, 1);
    assert_eq!(remap.favorite_surahs_updated, 2);
    assert!(
        db.is_favorite_reciter("mishary-canonical")
            .expect("remapped fav")
    );
    assert!(
        db.is_loved_recitation(18, Some("mishary-canonical"), Some("hafs"), None)
            .expect("remapped loved")
    );

    // Clear all loved surahs
    assert_eq!(db.clear_favorite_surahs().expect("clear loved"), 2);
    assert!(db.list_favorite_surahs().expect("empty loved").is_empty());
}

#[test]
fn user_playlists_crud_dedup_exact_reorder_and_upload_cascade() {
    let db = UserDb::open_in_memory().expect("user db");

    // Playlist name validation & 12-color automatic picker
    assert!(validate_playlist_name("   ").is_err());
    assert!(validate_playlist_name(&"a".repeat(PLAYLIST_MAX_NAME_LENGTH + 1)).is_err());
    assert_eq!(
        validate_playlist_name("  Friday Reflections  ").expect("valid"),
        "Friday Reflections"
    );
    assert_eq!(pick_next_playlist_color(&[]), PLAYLIST_PREDEFINED_COLORS[0]);
    assert_eq!(
        pick_next_playlist_color(&[PLAYLIST_PREDEFINED_COLORS[0]]),
        PLAYLIST_PREDEFINED_COLORS[1]
    );
    // All 12 used wraps deterministically
    let all12: Vec<&str> = PLAYLIST_PREDEFINED_COLORS.to_vec();
    assert_eq!(
        pick_next_playlist_color(&all12),
        PLAYLIST_PREDEFINED_COLORS[0]
    );

    db.create_playlist(&UserPlaylist {
        id: "pl-friday".to_owned(),
        name: "Friday".to_owned(),
        description: None,
        color: PLAYLIST_PREDEFINED_COLORS[0].to_owned(),
        created_at_ms: 100,
        updated_at_ms: 100,
        item_count: 0,
    })
    .expect("create playlist");

    // Deduplicated adds: catalogue track + duplicate rejected + upload of SAME surah ALLOWED!
    assert!(
        db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-1".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 18,
                reciter_id: "mishary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: None,
                order_index: 0,
                added_at_ms: 101,
            },
            101,
        )
        .expect("add catalogue")
    );
    assert!(
        !db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-1-dup".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 18,
                reciter_id: "mishary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: None,
                order_index: 0,
                added_at_ms: 102,
            },
            102,
        )
        .expect("dup blocked")
    );
    assert!(
        db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-2".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 18,
                reciter_id: "mishary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: Some("up-1".to_owned()),
                order_index: 0,
                added_at_ms: 103,
            },
            103,
        )
        .expect("upload allowed alongside catalogue")
    );
    assert!(
        db.add_playlist_track_dedup(
            &PlaylistTrack {
                id: "item-3".to_owned(),
                playlist_id: "pl-friday".to_owned(),
                surah_number: 67,
                reciter_id: "husary".to_owned(),
                rewayat_id: Some("hafs".to_owned()),
                user_recitation_id: None,
                order_index: 0,
                added_at_ms: 104,
            },
            104,
        )
        .expect("add item-3")
    );
    assert_eq!(db.next_playlist_order_index("pl-friday").expect("next"), 3);

    // Newly added tracks appear at top (`ORDER BY order_index DESC`, DatabaseService.ts:357)
    let initial_desc = db.list_playlist_tracks("pl-friday").expect("initial desc");
    let initial_ids: Vec<&str> = initial_desc.iter().map(|t| t.id.as_str()).collect();
    assert_eq!(initial_ids, vec!["item-3", "item-2", "item-1"]);

    // Exact reorder including duplicate ID + partial list (omitted item-1 appended cleanly!)
    db.reorder_playlist_items("pl-friday", &["item-3", "item-3", "item-2"], 500)
        .expect("reorder");
    let reordered = db.list_playlist_tracks("pl-friday").expect("tracks");
    let ids: Vec<&str> = reordered.iter().map(|t| t.id.as_str()).collect();
    let indices: Vec<u32> = reordered.iter().map(|t| t.order_index).collect();
    assert_eq!(ids, vec!["item-3", "item-2", "item-1"]);
    assert_eq!(indices, vec![2, 1, 0]);
    assert_eq!(
        db.get_playlist("pl-friday")
            .expect("get pl")
            .expect("exists")
            .updated_at_ms,
        500
    );

    // Remove deleted uploads from all playlists
    assert_eq!(
        db.remove_playlist_items_for_uploads(&["up-1"])
            .expect("remove upload items"),
        1
    );
    assert_eq!(
        db.list_playlist_tracks("pl-friday").expect("after").len(),
        2
    );
}

#[test]
fn saved_adhkar_and_daily_tasbeeh_counts_prefix_and_wrapping() {
    let db = UserDb::open_in_memory().expect("user db");

    assert!(db.toggle_favorite_dhikr("75", 100).expect("fav on"));
    assert!(db.toggle_favorite_dhikr("82", 200).expect("fav on 2"));
    assert_eq!(db.count_favorite_adhkar().expect("count"), 2);
    assert!(!db.toggle_favorite_dhikr("75", 300).expect("fav off"));
    assert_eq!(db.count_favorite_adhkar().expect("count after"), 1);

    let ctx = LocalTimeContext {
        year: 2026,
        month: 6,
        day: 10,
        hour: 7,
        minute: 30,
        weekday: 3,
        tz_offset_seconds: 0,
    };
    let e1 = db
        .increment_adhkar_progress("morning-adhkar:75", &ctx, 2, true, 1000)
        .expect("tap 1");
    assert_eq!(e1.count, 1);
    assert!(!e1.completed);
    let e2 = db
        .increment_adhkar_progress("morning-adhkar:75", &ctx, 2, true, 1100)
        .expect("tap 2");
    assert_eq!(e2.count, 2);
    assert!(e2.completed);
    // Wrapping at target resets to 0!
    let e3 = db
        .increment_adhkar_progress("morning-adhkar:75", &ctx, 2, true, 1200)
        .expect("wrap");
    assert_eq!(e3.count, 0);
    assert!(!e3.completed);

    // Super-category prefix isolation
    db.set_tasbih_count("morning-adhkar:80", "2026-06-10", 3, 3, 1300)
        .expect("morning 80");
    db.set_tasbih_count("evening-adhkar:80", "2026-06-10", 1, 3, 1400)
        .expect("evening 80");
    let morning = db
        .list_tasbih_for_prefix("morning-adhkar:", "2026-06-10")
        .expect("prefix");
    assert_eq!(morning.len(), 2);
    assert!(
        morning
            .iter()
            .all(|p| p.dhikr_key.starts_with("morning-adhkar:"))
    );
}

#[test]
fn search_history_scoped_queries_and_typed_recent_search_items_for_m5() {
    let db = UserDb::open_in_memory().expect("user db");

    // Push with case-insensitive dedup + cap pruning
    db.push_search_history("quran", "Al-Kursi", None, 3, 100)
        .expect("p1");
    db.push_search_history("quran", "الرحمن", None, 3, 200)
        .expect("p2");
    db.push_search_history("quran", "Kahf", None, 3, 300)
        .expect("p3");
    db.push_search_history("adhkar", "morning", None, 10, 350)
        .expect("adhkar scope");

    // Case-insensitive repeat promotes "al-kursi" to front without adding a 4th item
    let promoted = db
        .push_search_history("quran", "al-kursi", None, 3, 400)
        .expect("promote");
    let qs: Vec<&str> = promoted.iter().map(|e| e.query.as_str()).collect();
    assert_eq!(qs, vec!["al-kursi", "Kahf", "الرحمن"]);

    // Pushing a 4th distinct query prunes the oldest ("الرحمن")
    let pruned = db
        .push_search_history("quran", "Yaseen", None, 3, 500)
        .expect("prune");
    let qs2: Vec<&str> = pruned.iter().map(|e| e.query.as_str()).collect();
    assert_eq!(qs2, vec!["Yaseen", "al-kursi", "Kahf"]);

    // Clearing "quran" leaves "adhkar" intact
    assert_eq!(db.clear_search_history("quran").expect("clear quran"), 3);
    assert!(
        db.list_search_history("quran", 10)
            .expect("empty quran")
            .is_empty()
    );
    assert_eq!(
        db.list_search_history("adhkar", 10)
            .expect("adhkar intact")
            .len(),
        1
    );

    // Typed RecentSearchItem (SearchView.tsx capped at MAX_RECENT_SEARCHES = 10)
    for i in 1..=12u32 {
        db.push_recent_search_item(&RecentSearchItem {
            kind: RecentSearchItemKind::Verse,
            target_id: format!("2:{i}"),
            positions: vec![1, 4],
            display_label: Some(format!("Al-Baqarah 2:{i}")),
            payload_json: None,
            timestamp_ms: i64::from(i) * 100,
        })
        .expect("push recent");
    }
    let recents = db.list_recent_search_items().expect("list recents");
    assert_eq!(recents.len(), RECENT_SEARCH_ITEMS_MAX);
    assert_eq!(recents[0].target_id, "2:12");
    assert_eq!(recents[0].positions, vec![1, 4]);
    assert!(
        db.remove_recent_search_item(RecentSearchItemKind::Verse, "2:12")
            .expect("remove")
    );
    assert_eq!(
        db.list_recent_search_items().expect("after remove").len(),
        9
    );
}

#[test]
fn downloaded_surahs_per_reciter_clear_all_and_collection_counts() {
    let db = UserDb::open_in_memory().expect("user db");

    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "mishary".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 18,
        local_path: "018_mishary_hafs.mp3".to_owned(),
        file_size_bytes: 5_000,
        downloaded_at_ms: 100,
    })
    .expect("dl 1");
    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "mishary".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 36,
        local_path: "036_mishary_hafs.mp3".to_owned(),
        file_size_bytes: 3_000,
        downloaded_at_ms: 200,
    })
    .expect("dl 2");
    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "husary".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 1,
        local_path: "001_husary_hafs.mp3".to_owned(),
        file_size_bytes: 1_000,
        downloaded_at_ms: 300,
    })
    .expect("dl 3");

    assert_eq!(db.count_downloaded_surahs().expect("count"), 3);
    assert_eq!(db.total_downloaded_surahs_bytes().expect("bytes"), 9_000);

    // Seed one item in each of the other 6 Collection categories to verify 7-category counts
    db.create_playlist(&UserPlaylist {
        id: "pl-1".to_owned(),
        name: "Daily".to_owned(),
        description: None,
        color: "#6366F1".to_owned(),
        created_at_ms: 1,
        updated_at_ms: 1,
        item_count: 0,
    })
    .expect("pl");
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "mishary".to_owned(),
        rewayat_id: None,
        created_at_ms: 1,
    })
    .expect("rec");
    db.toggle_loved_recitation(1, Some("mishary"), Some("hafs"), None, 1)
        .expect("loved");
    db.add_flat_bookmark(&FlatBookmark {
        id: "bm-1".to_owned(),
        verse_key: "1:1".to_owned(),
        surah_number: 1,
        ayah_number: 1,
        page_number: Some(1),
        label: None,
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1,
        updated_at_ms: 1,
    })
    .expect("bm");
    db.add_multi_verse_note(&MultiVerseNote {
        id: "n-1".to_owned(),
        verse_key: "1:1".to_owned(),
        surah_number: 1,
        ayah_number: 1,
        content: "Opening".to_owned(),
        verse_keys: vec![],
        tags: vec![],
        rewayah_id: RewayahId::Hafs,
        created_at_ms: 1,
        updated_at_ms: 1,
    })
    .expect("note");
    db.upsert_user_upload(&UserUpload {
        id: "u-1".to_owned(),
        local_path: "u1.mp3".to_owned(),
        original_filename: "u1.mp3".to_owned(),
        title: None,
        reciter_id: None,
        custom_reciter_id: None,
        surah_number: None,
        start_verse: None,
        end_verse: None,
        duration_ms: None,
        upload_type: None,
        category: None,
        rewayah: None,
        style: None,
        recording_type: None,
        is_personal: false,
        created_at_ms: 1,
        updated_at_ms: 1,
    })
    .expect("upload");

    assert_eq!(
        db.collection_counts().expect("counts"),
        CollectionCounts {
            playlists: 1,
            favorite_reciters: 1,
            downloads: 3,
            loved_surahs: 1,
            bookmarks: 1,
            notes: 1,
            uploads: 1,
        }
    );

    // Per-reciter delete removes only mishary's 2 downloads (sorted by surah)
    let removed_mishary = db
        .remove_downloaded_surahs_for_reciter("mishary")
        .expect("remove mishary");
    assert_eq!(removed_mishary.len(), 2);
    assert_eq!(removed_mishary[0].surah_number, 18);
    assert_eq!(removed_mishary[1].surah_number, 36);
    assert_eq!(db.count_downloaded_surahs().expect("1 left"), 1);

    // Clear all removes husary too
    let removed_all = db.clear_all_downloaded_surahs().expect("clear all");
    assert_eq!(removed_all.len(), 1);
    assert_eq!(removed_all[0].reciter_id, "husary");
    assert_eq!(db.count_downloaded_surahs().expect("0 left"), 0);
}
