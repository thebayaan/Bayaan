// @ai-generated
//! Saved searches, recitation settings and the player's queue.

use super::*;

#[test]
fn mushaf_search_history_is_imported_from_the_saved_objects() {
    let saved = json!([
        {"type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_006_000_i64},
        {"type": "verse", "label": "Al-Baqarah 2:255", "surahId": 2, "verse": 255,
         "timestamp": 1_760_000_005_000_i64},
        {"type": "verse", "label": "Al-Baqarah 2:254 (Warsh)", "surahId": 2, "anchor": "2:255:1",
         "rewayah": "warsh", "timestamp": 1_760_000_004_000_i64},
        {"type": "verse", "label": "Al-Fatihah 1:1 (Warsh)", "surahId": 1, "anchor": "1:2",
         "rewayah": "warsh", "timestamp": 1_760_000_003_000_i64},
        {"type": "page", "label": "Page 50", "page": 50, "timestamp": 1_760_000_002_000_i64},
        {"type": "juz", "label": "Juz 3", "juz": 3, "page": 42, "timestamp": 1_760_000_001_000_i64},
        {"type": "surah"}
    ]);
    let db = user_db();
    let report = db
        .migrate_rn_v2_bundle(&kv(&[("mushaf-search-history", saved.clone())]))
        .expect("migrate");
    assert_eq!(report.skipped_invalid, 1);
    let rows = db.list_search_history("mushaf", 10).expect("history");
    let got: Vec<_> = rows
        .iter()
        .map(|r| (r.query.as_str(), r.updated_at_ms))
        .collect();
    assert_eq!(
        got,
        [
            ("Al-Kahf", 1_760_000_006_000),
            ("2:255", 1_760_000_005_000),
            ("1:2", 1_760_000_003_000),
            ("Page 50", 1_760_000_002_000),
            ("Juz 3", 1_760_000_001_000),
        ]
    );
    // Tapping a row puts its text back in the search field, which must find the same place.
    assert_eq!(
        parse_navigation_command(&rows[3].query),
        Some(NavigationCommand::Page(50))
    );
    assert_eq!(
        parse_navigation_command(&rows[4].query),
        Some(NavigationCommand::Juz(3))
    );
    assert_eq!(pref_json(&db, "mushaf-search-history"), saved);

    let plain = migrated(&kv(&[(
        "mushaf-search-history",
        json!(["الرحمن", "الكهف"]),
    )]));
    assert_eq!(
        plain.list_search_history("mushaf", 10).expect("rows").len(),
        2
    );
    let empty = migrated(&kv(&[("mushaf-search-history", json!([]))]));
    assert!(
        empty
            .list_search_history("mushaf", 10)
            .expect("rows")
            .is_empty()
    );
}

#[test]
fn recitation_switches_ambient_volume_and_repeat_mode_carry_over() {
    let db = migrated(&kv(&[
        (
            "mushaf-settings",
            json!({"state": {"recitationCheckMistakes": false,
                             "recitationMistakeHaptics": false}, "version": 22}),
        ),
        (
            "ambient-store",
            json!({"state": {"currentSound": "rain", "volume": 0.35}, "version": 0}),
        ),
        (
            "player-store",
            json!({"state": {"settings": {"repeatMode": "track"}}, "version": 0}),
        ),
    ]));
    for key in [
        "mushaf.recitationCheckMistakes",
        "mushaf.recitationMistakeHaptics",
    ] {
        assert_eq!(pref(&db, key).as_deref(), Some("false"));
    }
    let ambient = pref_json(&db, "ambient-store");
    assert_eq!(
        ambient["state"],
        json!({"currentSound": null, "volume": 0.35})
    );
    assert_eq!(pref(&db, "player.repeatMode").as_deref(), Some("one"));

    let repeat = |mode: &str| {
        let store = json!({"state": {"settings": {"repeatMode": mode}}, "version": 0});
        pref(
            &migrated(&kv(&[("player-store", store)])),
            "player.repeatMode",
        )
    };
    assert_eq!(repeat("queue").as_deref(), Some("all"));
    assert_eq!(repeat("none"), None);
    assert_eq!(
        pref(
            &migrated(&kv(&[(
                "mushaf-settings",
                json!({"state": {}, "version": 22})
            )])),
            "mushaf.recitationCheckMistakes"
        ),
        None
    );
}

#[test]
fn old_mushaf_repeat_counts_follow_the_rn_rule() {
    let saved = |state: Value, version: u64| {
        let db = migrated(&kv(&[(
            "mushaf-player-store",
            json!({"state": state, "version": version}),
        )]));
        let state = pref_json(&db, "mushaf-player-store")["state"].clone();
        assert!(state.get("verseRepeatCount").is_none());
        assert!(state.get("rangeRepeatCount").is_none());
        (
            state["savedVerseRepeatCount"].as_u64().expect("verse"),
            state["savedRangeRepeatCount"].as_u64().expect("range"),
        )
    };
    for (verse, range, want) in [
        (json!(0), 0, (1, 1)),
        (json!(1), 0, (1, 1)),
        (json!(3), 2, (3, 2)),
        (json!(2), 0, (2, 0)),
        (json!(null), 2, (1, 1)),
    ] {
        let state = json!({"verseRepeatCount": verse, "rangeRepeatCount": range});
        assert_eq!(saved(state, 0), want);
    }
    let v1 = json!({"savedVerseRepeatCount": 1, "savedRangeRepeatCount": 0});
    assert_eq!(saved(v1, 1), (1, 0));
}

#[test]
fn the_saved_queue_becomes_the_native_paused_session() {
    let sb = Sandbox::new();
    let track = |surah: u16, url: &str| {
        json!({"id": format!("rec:{surah}"), "url": url, "title": format!("S{surah}"),
               "artist": "Reciter", "artwork": "https://cdn/a.jpg", "reciterId": "rec",
               "reciterName": "Reciter", "surahId": surah.to_string(), "rewayatId": "rw"})
    };
    let upload = |id: &str| {
        json!({"id": format!("upload-{id}"), "url": "/old/container/x.mp3", "title": "Mine",
               "artist": "Me", "reciterId": "", "reciterName": "Me", "isUserUpload": true,
               "userRecitationId": id})
    };
    let store = |tracks: Vec<Value>, index: usize, position: f64| {
        json!({"state": {
            "queue": {"tracks": tracks, "currentIndex": index},
            "playback": {"position": position, "duration": 1800.0, "rate": 1.25},
            "settings": {"repeatMode": "queue"}}, "version": 0})
    };
    let import = |player: Value| {
        let mut b = kv(&[
            ("player-store", player),
            (
                "downloads-store",
                json!({"state": {"downloads": [{"reciterId": "rec", "surahId": 2,
                    "rewayatId": "rw", "filePath": "/old/container/002_rec_rw.mp3", "fileSize": 9,
                    "status": "completed"}]}, "version": 0}),
            ),
            (
                "player-recently-played-storage",
                json!({"state": {"recentTracks": [{"reciter": {"id": "rec"}, "surah": {"id": 1},
                    "rewayatId": "rw", "progress": 0.5, "duration": 60,
                    "timestamp": 1_760_000_000_000_i64}]}, "version": 0}),
            ),
        ]);
        b.uploads_db = Some(sb.path("uploads.db"));
        let db = migrated(&b);
        db.build_rn_main_player_session(
            |reciter, rewayat, surah| {
                (reciter == "rec" && surah != 3)
                    .then(|| format!("https://cdn/{}/{surah:03}.mp3?v=2", rewayat.unwrap_or("-")))
            },
            NOW_MS,
        )
        .expect("session")
        .map(|raw| serde_json::from_str::<Value>(&raw).expect("json"))
    };
    sb.db(
        "uploads.db",
        "CREATE TABLE uploaded_recitations (id TEXT PRIMARY KEY, file_path TEXT, \
            original_filename TEXT, duration REAL, date_added INTEGER, type TEXT, \
            surah_number INTEGER, start_verse INTEGER, end_verse INTEGER, title TEXT, \
            category TEXT, reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER, \
            rewayah TEXT);
         INSERT INTO uploaded_recitations (id, file_path, original_filename, date_added)
         VALUES ('u1', 'user-recitations/x.mp3', 'x', 1);",
    );

    let queue = vec![
        upload("deleted"),
        track(1, "https://cdn/rw/001.mp3"),
        track(2, "/old/container/002_rec_rw.mp3"),
        track(4, "https://elsewhere/004.mp3"),
        upload("u1"),
    ];
    let session = import(store(queue.clone(), 2, 750.0)).expect("session");
    assert_eq!(session["currentIndex"], 1, "the deleted upload is gone");
    assert_eq!(session["positionMs"], 750_000);
    assert_eq!(session["durationMs"], 1_800_000);
    assert_eq!(session["playbackRate"], 1.25);
    assert_eq!(session["repeatModeRaw"], "all");
    let tracks = session["tracks"].as_array().expect("tracks");
    let urls: Vec<_> = tracks
        .iter()
        .map(|t| t["url"].as_str().expect("url"))
        .collect();
    assert_eq!(
        urls,
        [
            "https://cdn/rw/001.mp3?v=2",
            "https://cdn/rw/002.mp3?v=2",
            "https://elsewhere/004.mp3",
            "user-recitations/x.mp3",
        ]
    );
    assert_eq!(
        tracks[1],
        json!({"id": "rec-rw-2", "source": "main", "title": "S2", "subtitle": "",
               "artist": "Reciter", "artworkUrl": "https://cdn/a.jpg",
               "url": "https://cdn/rw/002.mp3?v=2", "surah": 2, "localPath": "002_rec_rw.mp3",
               "reciterId": "rec", "rewayahId": "rw"})
    );
    assert_eq!(tracks[3]["id"], "upload-u1");
    assert_eq!(tracks[3]["localPath"], "x.mp3");

    // 0:00 in the store and part-way in the recent card of the same recording: the card's place.
    let from_card = import(store(queue.clone(), 1, 0.0)).expect("session");
    assert_eq!(from_card["positionMs"], 30_000);
    assert_eq!(from_card["durationMs"], 60_000);

    assert!(
        import(store(queue, 0, 5.0)).is_none(),
        "current track is gone"
    );
    let stale = vec![track(1, "https://server8.mp3quran.net/a/001.mp3")];
    assert!(import(store(stale, 0, 5.0)).is_none());
}
