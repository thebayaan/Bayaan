// @ai-generated
//! Every saved key, and the older shapes of some.

use super::*;

#[test]
fn all_31_keys_round_trip_identically_across_ios_and_android() {
    let fixture = build_full_32_key_fixture();
    let root = TempDirGuard::new("parity_31_keys");
    let ios_dir = root.path().join("RCTAsyncLocalStorage_V1");
    let android_db = root.path().join("RKStorage");

    write_ios_async_storage(&ios_dir, &fixture).expect("write ios 32 keys");
    write_android_rk_storage(&android_db, &fixture).expect("write android 32 keys");

    // Verify downloads-store exceeded 1024 chars and actually took the iOS MD5 overflow path
    assert!(
        ios_dir
            .join(ios_async_storage_overflow_filename(KEY_DOWNLOADS_STORE))
            .is_file()
    );

    let ios_parsed = read_and_parse_ios_async_storage(&ios_dir).expect("parse ios");
    let android_parsed = read_and_parse_android_rk_storage(&android_db).expect("parse android");

    // Byte-for-byte semantic parity between iOS RCTAsyncLocalStorage_V1 and Android RKStorage!
    assert_eq!(ios_parsed, android_parsed);

    let p = ios_parsed;
    assert!(p.malformed_keys.is_empty());
    assert!(p.unknown_keys.is_empty());
    assert_eq!(p.zustand_envelopes.len(), 18);
    assert_eq!(p.raw_keys.len(), 14);
    assert_eq!(
        p.skipped_cache_keys_present,
        vec![KEY_CACHE_RECITER_SERVERS, KEY_CACHE_RECITERS]
    );

    // Spot-check all 18 Zustand stores
    let settings = p.settings_storage.as_ref().expect("settings-storage");
    assert_eq!(settings.ask_every_time, Some(false));
    assert_eq!(settings.reciters_view_open_count, Some(7));

    let dl = p.downloads_store.as_ref().expect("downloads-store");
    assert_eq!(dl.downloads.len(), 16);
    assert_eq!(
        dl.downloads[0].file_name,
        "001_37761060-bd83-4b46-8fec-e71627eb0531_123.mp3"
    );
    assert_eq!(dl.downloads[0].file_size, 0);
    assert_eq!(dl.downloads[1].download_date_ms, 1_730_000_100_000);
    assert_eq!(dl.playlists.len(), 1);

    // Authoritative player-favorite-reciters-storage takes precedence over legacy favoriteReciters
    let eff_favs = p.effective_favorite_reciters();
    assert_eq!(eff_favs.len(), 2);
    assert_eq!(eff_favs[0].reciter_id, "rec-a");
    assert!(!eff_favs[0].from_legacy_fallback);
    assert_eq!(eff_favs[1].favorited_at_ms, Some(1_730_002_000_000));

    let loved = p.loved_tracks_store.as_ref().expect("loved-tracks");
    assert_eq!(loved.tracks.len(), 1);
    assert_eq!(loved.tracks[0].surah_id, 36);

    let rp = p.recently_played_store.as_ref().expect("recently-played");
    assert_eq!(rp.recent_tracks.len(), 1);
    assert_eq!(rp.recent_tracks[0].duration_ms(), 120_000);
    assert_eq!(rp.recent_tracks[0].elapsed_ms(), 60_000); // 0.5 * 120s == 60_000ms!
    assert_eq!(rp.dismissed_key.as_deref(), Some("rec-z:1"));

    assert!(
        p.player_store
            .as_ref()
            .expect("player-store")
            .playback
            .is_some()
    );

    let adhkar = p.adhkar_settings.as_ref().expect("adhkar-settings");
    assert_eq!(adhkar.version, Some(1));
    assert!(adhkar.reading_aids_by_language["en"]["showTranslation"]);
    assert_eq!(adhkar.arabic_font_size, Some(26.0));

    let ambient = p.ambient_store.as_ref().expect("ambient-store");
    assert_eq!(ambient.current_sound.as_deref(), Some("rain"));
    assert_eq!(ambient.volume, Some(0.35));

    assert_eq!(
        p.analytics_consent_store
            .as_ref()
            .expect("consent")
            .analytics_enabled,
        Some(false)
    );
    assert_eq!(
        p.dev_settings_store
            .as_ref()
            .expect("dev")
            .random_card_variant_index,
        Some(3)
    );

    let mp = p.mushaf_player_store.as_ref().expect("mushaf-player");
    assert_eq!(mp.saved_verse_repeat_count, Some(3));
    assert_eq!(mp.saved_range_repeat_count, Some(5));

    let ms = p.mushaf_settings.as_ref().expect("mushaf-settings");
    assert_eq!(ms.version, Some(22));
    assert_eq!(ms.rewayah.as_deref(), Some("warsh"));
    assert_eq!(ms.mushaf_renderer.as_deref(), Some("dk_v2"));
    assert_eq!(ms.recent_pages.len(), 1);
    assert_eq!(ms.recent_pages[0].page, 293);
    assert!(ms.reading_aids_by_language["en"]["wbwShowTranslation"]);

    assert_eq!(
        p.play_count_store.as_ref().expect("play-count").play_counts[0].count,
        42
    );
    assert_eq!(
        p.reciter_storage
            .as_ref()
            .expect("reciter")
            .default_reciter_id
            .as_deref(),
        Some("rec-default")
    );
    assert_eq!(
        p.tafseer_store
            .as_ref()
            .expect("tafseer")
            .selected_tafseer_id
            .as_deref(),
        Some("169")
    );
    assert_eq!(
        p.theme_storage
            .as_ref()
            .expect("theme")
            .theme_mode
            .as_deref(),
        Some("dark")
    );
    assert_eq!(
        p.follow_along_store
            .as_ref()
            .expect("follow-along")
            .follow_along_enabled,
        Some(false)
    );
    assert_eq!(
        p.reminders_store,
        Some(RemindersStoreData {
            daily_enabled: Some(true),
            daily_minutes: Some(390),
            kahf_enabled: Some(false),
            kahf_minutes: Some(600),
        })
    );

    // Spot-check all 12 non-cache raw keys
    // @ai-start
    assert_eq!(
        p.mushaf_search_history,
        Some(vec![
            json!({"type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_000_000_i64})
        ])
    );
    // @ai-end
    // Legacy string entry in recentSearches was filtered out, keeping only object entry!
    assert_eq!(p.recent_searches.as_ref().expect("recentSearches").len(), 1);
    let adhkar_sess = p.adhkar_session_v1.as_ref().expect("adhkar-session-v1");
    assert_eq!(adhkar_sess.list_id, "morning-adhkar");
    assert_eq!(adhkar_sess.position_sec, 12.5);
    assert_eq!(p.last_seen_catalog_version, Some(42));
    assert!(p.reciter_merges_applied.is_some());
    assert_eq!(p.uploads_last_orphan_check_ms, Some(1_730_010_000_000));
    assert_eq!(p.has_rated, Some(true));
    assert_eq!(p.last_seen_version.as_deref(), Some("2.3.0"));
    assert_eq!(p.legacy_last_position_sec, Some(91.25));
    assert!(p.legacy_last_track.is_some());
}

#[test]
fn legacy_schema_migrations_fallback_favorites_and_fault_isolation() {
    let mut kv = BTreeMap::new();

    // Legacy pre-Zustand favoriteReciters + favoriteRecitersTimestamps (no authoritative store)
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS.to_owned(),
        json!(["rec-old-1", "rec-old-2"]).to_string(),
    );
    kv.insert(
        KEY_LEGACY_FAVORITE_RECITERS_TIMESTAMPS.to_owned(),
        json!({"rec-old-1": 1_700_000_000i64}).to_string(),
    );

    // Legacy mushaf-settings v8 (top-level reading aids + viewMode: 'reading' -> 'list')
    kv.insert(
        KEY_MUSHAF_SETTINGS.to_owned(),
        json!({
            "state": {
                "showTranslation": true,
                "wbwShowTransliteration": true,
                "viewMode": "reading",
                "rewayah": "qaloon"
            },
            "version": 8
        })
        .to_string(),
    );

    // Legacy adhkar-settings v0 (top-level showTranslation/showTransliteration)
    kv.insert(
        KEY_ADHKAR_SETTINGS.to_owned(),
        json!({
            "state": {
                "showTranslation": false,
                "showTransliteration": true
            },
            "version": 0
        })
        .to_string(),
    );

    // Legacy mushaf-player-store v0 (verseRepeatCount / rangeRepeatCount)
    kv.insert(
        KEY_MUSHAF_PLAYER_STORE.to_owned(),
        json!({
            "state": {
                "verseRepeatCount": 7,
                "rangeRepeatCount": 2
            },
            "version": 0
        })
        .to_string(),
    );

    // Legacy reciter-storage v0 (full defaultReciter object)
    kv.insert(
        KEY_RECITER_STORAGE.to_owned(),
        json!({
            "state": {"defaultReciter": {"id": "legacy-rec-id", "name": "Legacy"}},
            "version": 0
        })
        .to_string(),
    );

    // Legacy tafseer-store v2 (selectedTafseerId: null -> backfills "169")
    kv.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({"state": {"selectedTafseerId": null}, "version": 2}).to_string(),
    );

    // Deliberately malformed Zustand JSON & raw key to verify fault isolation
    kv.insert(KEY_AMBIENT_STORE.to_owned(), "{corrupt!".to_owned());
    kv.insert(KEY_HAS_RATED.to_owned(), "maybe".to_owned());
    kv.insert("custom-unrecognized-key".to_owned(), "keep-me".to_owned());

    let parsed = parse_async_storage_map(&kv);

    let favs = parsed.effective_favorite_reciters();
    assert_eq!(favs.len(), 2);
    assert!(favs[0].from_legacy_fallback);
    assert_eq!(favs[0].reciter_id, "rec-old-1");
    assert_eq!(favs[0].favorited_at_ms, Some(1_700_000_000_000));
    assert_eq!(favs[1].favorited_at_ms, None);

    let ms = parsed.mushaf_settings.as_ref().expect("legacy mushaf");
    assert_eq!(ms.view_mode.as_deref(), Some("list"));
    assert!(ms.reading_aids_by_language["en"]["showTranslation"]);
    assert!(ms.reading_aids_by_language["en"]["wbwShowTransliteration"]);

    let adhkar = parsed.adhkar_settings.as_ref().expect("legacy adhkar");
    assert!(!adhkar.reading_aids_by_language["en"]["showTranslation"]);
    assert!(adhkar.reading_aids_by_language["en"]["showTransliteration"]);

    let mp = parsed.mushaf_player_store.as_ref().expect("legacy mp");
    assert_eq!(mp.saved_verse_repeat_count, Some(7));
    assert_eq!(mp.saved_range_repeat_count, Some(2));

    assert_eq!(
        parsed
            .reciter_storage
            .as_ref()
            .expect("legacy reciter")
            .default_reciter_id
            .as_deref(),
        Some("legacy-rec-id")
    );
    assert_eq!(
        parsed
            .tafseer_store
            .as_ref()
            .expect("legacy tafseer")
            .selected_tafseer_id
            .as_deref(),
        Some(DEFAULT_BUNDLED_TAFSEER_ID)
    );

    // Fault isolation verified
    assert!(parsed.malformed_keys.contains_key(KEY_AMBIENT_STORE));
    assert!(parsed.malformed_keys.contains_key(KEY_HAS_RATED));
    assert_eq!(
        parsed
            .unknown_keys
            .get("custom-unrecognized-key")
            .map(String::as_str),
        Some("keep-me")
    );

    // tafseer-store v3 with explicit null must NOT backfill "169"
    let mut kv_v3 = BTreeMap::new();
    kv_v3.insert(
        KEY_TAFSEER_STORE.to_owned(),
        json!({"state": {"selectedTafseerId": null}, "version": 3}).to_string(),
    );
    let parsed_v3 = parse_async_storage_map(&kv_v3);
    assert_eq!(
        parsed_v3
            .tafseer_store
            .as_ref()
            .expect("v3 tafseer")
            .selected_tafseer_id,
        None
    );

    // Helper edge cases
    assert_eq!(
        extract_download_filename("file:///var/mobile/Documents/001_a_b.mp3"),
        "001_a_b.mp3"
    );
    assert_eq!(
        extract_download_filename("C:\\Users\\x\\002_a.mp3"),
        "002_a.mp3"
    );
    assert_eq!(extract_download_filename("003_a.mp3"), "003_a.mp3");

    let frac_track = LegacyRecentlyPlayedTrack {
        progress: 1.0,
        duration_sec: 300.0,
        ..Default::default()
    };
    assert_eq!(frac_track.elapsed_ms(), 300_000);

    let legacy_sec_track = LegacyRecentlyPlayedTrack {
        progress: 45.0,
        duration_sec: 300.0,
        ..Default::default()
    };
    assert_eq!(legacy_sec_track.elapsed_ms(), 45_000);

    let bare_env = parse_zustand_envelope(r#"{"themeMode":"light"}"#).expect("bare obj");
    assert!(!bare_env.was_wrapped);
    assert_eq!(bare_env.version, None);
    assert!(parse_zustand_envelope("[]").is_err());
    assert!(parse_zustand_envelope(r#"{"state":"not-an-obj"}"#).is_err());
}
