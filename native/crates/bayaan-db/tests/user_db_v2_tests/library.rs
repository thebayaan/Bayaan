// @ai-generated
//! Annotations, playlists, history, the upgrade from version 1 and adhkar.

use super::*;

#[test]
fn v1_database_upgrades_cleanly_to_v2_without_data_loss() {
    let path = temp_db_path("upgrade_v1_v2");
    cleanup_db(&path);

    // Seed an exact v1 UserDb schema (PRAGMA user_version = 1) with live data.
    {
        let conn = Connection::open(&path).expect("open v1 db");
        conn.execute_batch(
            "PRAGMA journal_mode = WAL;
             PRAGMA foreign_keys = ON;
             CREATE TABLE user_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
             CREATE TABLE bookmarks (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL UNIQUE,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                page_number INTEGER,
                folder_id TEXT,
                label TEXT,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE verse_notes (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                body TEXT NOT NULL,
                tags_json TEXT NOT NULL DEFAULT '[]',
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE verse_highlights (
                id TEXT PRIMARY KEY,
                verse_key TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                ayah_number INTEGER NOT NULL,
                page_number INTEGER,
                word_from INTEGER,
                word_to INTEGER,
                color_hex TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE reading_progress (
                id TEXT PRIMARY KEY,
                last_page INTEGER NOT NULL,
                last_verse_key TEXT,
                rewayah TEXT NOT NULL DEFAULT 'hafs',
                scroll_offset REAL NOT NULL DEFAULT 0.0,
                pages_read_json TEXT NOT NULL DEFAULT '[]',
                khatm_count INTEGER NOT NULL DEFAULT 0,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE favorite_reciters (
                reciter_id TEXT PRIMARY KEY,
                rewayat_id TEXT,
                created_at_ms INTEGER NOT NULL
             );
             CREATE TABLE playlists (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                description TEXT,
                color TEXT NOT NULL,
                created_at_ms INTEGER NOT NULL,
                updated_at_ms INTEGER NOT NULL
             );
             CREATE TABLE playlist_items (
                id TEXT PRIMARY KEY,
                playlist_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                reciter_id TEXT NOT NULL,
                rewayat_id TEXT,
                order_index INTEGER NOT NULL,
                added_at_ms INTEGER NOT NULL,
                FOREIGN KEY (playlist_id) REFERENCES playlists(id) ON DELETE CASCADE
             );
             CREATE TABLE downloaded_surahs (
                reciter_id TEXT NOT NULL,
                rewayat_id TEXT NOT NULL,
                surah_number INTEGER NOT NULL,
                local_path TEXT NOT NULL,
                file_size_bytes INTEGER NOT NULL,
                downloaded_at_ms INTEGER NOT NULL,
                PRIMARY KEY (reciter_id, rewayat_id, surah_number)
             );

             INSERT INTO bookmarks VALUES ('bm-v1', '2:255', 2, 255, 42, NULL, 'Kursi', 100, 100);
             INSERT INTO playlists VALUES ('pl-v1', 'Morning', NULL, '#10B981', 100, 100);
             INSERT INTO playlist_items VALUES ('pi-v1', 'pl-v1', 36, 'rec-1', 'hafs', 0, 100);
             PRAGMA user_version = 1;",
        )
        .expect("seed v1");
    }

    let db = UserDb::open(&path).expect("upgrade to v3");
    assert_eq!(
        db.schema_version().expect("version"),
        USER_DB_SCHEMA_VERSION
    );
    assert_eq!(USER_DB_SCHEMA_VERSION, 3);

    // Existing v1 data preserved
    let bms = db.list_bookmarks().expect("bookmarks");
    assert_eq!(bms.len(), 1);
    assert_eq!(
        bms[0].verse_key,
        VerseKey {
            surah: 2,
            ayah: 255
        }
    );

    let tracks = db.list_playlist_tracks("pl-v1").expect("tracks");
    assert_eq!(tracks.len(), 1);
    assert_eq!(tracks[0].user_recitation_id, None);

    // Re-opening is completely idempotent
    drop(db);
    let db2 = UserDb::open(&path).expect("reopen v3");
    assert_eq!(db2.schema_version().expect("version"), 3);
    assert_eq!(db2.list_bookmarks().expect("bookmarks").len(), 1);

    drop(db2);
    cleanup_db(&path);
}

#[test]
fn highlights_5_colors_notes_search_and_flat_bookmarks() {
    let db = UserDb::open_in_memory().expect("mem db");

    // All 5 highlight colors
    for (idx, color) in HighlightColor::ALL.iter().enumerate() {
        let vk = VerseKey::new(2, (idx + 1) as u16).expect("vk");
        assert_eq!(HighlightColor::parse(color.as_name()), Some(*color));
        assert_eq!(HighlightColor::parse(color.hex()), Some(*color));
        db.set_verse_highlight_color(&format!("hl-{idx}"), vk, *color, Some(2), 1000 + idx as i64)
            .expect("set color");
        let by_color = db.highlights_by_color(*color).expect("query by color");
        assert_eq!(by_color.len(), 1);
        assert_eq!(by_color[0].color_hex, color.hex());
    }

    // Notes by surah, count, and case-insensitive search
    let k18_10 = VerseKey::new(18, 10).expect("18:10");
    db.upsert_note(&VerseNote {
        id: "n-kahf-1".to_owned(),
        verse_key: k18_10,
        body: "Dua of the youth in Al-Kahf for Mercy and Guidance".to_owned(),
        tags: vec!["friday".to_owned(), "dua".to_owned()],
        created_at_ms: 100,
        updated_at_ms: 100,
    })
    .expect("note 1");
    db.upsert_note(&VerseNote {
        id: "n-kahf-2".to_owned(),
        verse_key: k18_10,
        body: "Second reflection".to_owned(),
        tags: vec!["study".to_owned()],
        created_at_ms: 200,
        updated_at_ms: 200,
    })
    .expect("note 2");
    assert_eq!(db.notes_count_for_verse(k18_10).expect("count"), 2);
    assert_eq!(db.notes_for_surah(18).expect("surah notes").len(), 2);
    assert_eq!(db.search_notes("MERCY").expect("search body").len(), 1);
    assert_eq!(db.search_notes("friday").expect("search tag").len(), 1);

    // Flat bookmarks (strictly zero bookmark folders in M7)
    let inserted = db
        .add_flat_bookmark(&FlatBookmark {
            id: "bm-18-10".to_owned(),
            verse_key: "18:10".to_owned(),
            surah_number: 18,
            ayah_number: 10,
            page_number: Some(294),
            label: Some("Kahf Dua".to_owned()),
            rewayah_id: RewayahId::Hafs,
            created_at_ms: 100,
            updated_at_ms: 100,
        })
        .expect("add flat bookmark");
    assert!(inserted);
    assert!(db.is_flat_bookmarked("18:10").expect("bookmarked"));
    let all = db.list_bookmarks().expect("flat list");
    assert_eq!(all.len(), 1);
    assert!(all[0].folder_id.is_none());
    assert_eq!(db.flat_bookmarks_for_surah(18).expect("surah").len(), 1);
}

#[test]
fn playlists_reordering_favorites_and_tasbih_streaks() {
    let db = UserDb::open_in_memory().expect("mem db");

    // Playlist edit, upload track, reorder
    db.create_playlist(&UserPlaylist {
        id: "pl-1".to_owned(),
        name: "Evening".to_owned(),
        description: None,
        color: "#4F46E5".to_owned(),
        created_at_ms: 100,
        updated_at_ms: 100,
        item_count: 0,
    })
    .expect("create pl");
    assert!(
        db.update_playlist("pl-1", "Evening Calm", Some("Before sleep"), "#6366F1", 150)
            .expect("update pl")
    );
    db.add_playlist_track(&PlaylistTrack {
        id: "t-1".to_owned(),
        playlist_id: "pl-1".to_owned(),
        surah_number: 67,
        reciter_id: "rec-1".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        user_recitation_id: None,
        order_index: 0,
        added_at_ms: 101,
    })
    .expect("track 1");
    db.add_playlist_track(&PlaylistTrack {
        id: "t-2".to_owned(),
        playlist_id: "pl-1".to_owned(),
        surah_number: 32,
        reciter_id: "upload".to_owned(),
        rewayat_id: None,
        user_recitation_id: Some("up-42".to_owned()),
        order_index: 1,
        added_at_ms: 102,
    })
    .expect("track 2");
    db.reorder_playlist_items("pl-1", &["t-2", "t-1"], 200)
        .expect("reorder");
    let ordered = db.list_playlist_tracks("pl-1").expect("list tracks");
    assert_eq!(ordered[0].id, "t-2");
    assert_eq!(ordered[0].user_recitation_id.as_deref(), Some("up-42"));
    assert_eq!(ordered[1].id, "t-1");

    // Favorite reciters, surahs, and adhkar toggles
    assert!(
        db.toggle_favorite_reciter("rec-1", Some("hafs"), 100)
            .expect("fav reciter on")
    );
    assert!(
        !db.toggle_favorite_reciter("rec-1", Some("hafs"), 101)
            .expect("fav reciter off")
    );
    assert!(
        db.toggle_favorite_surah(18, Some("rec-1"), Some("hafs"), None, 100)
            .expect("fav surah on")
    );
    assert_eq!(db.list_favorite_surahs().expect("list surahs").len(), 1);
    assert!(db.toggle_favorite_dhikr("75", 100).expect("fav dhikr on"));
    assert!(db.is_favorite_dhikr("75").expect("is fav dhikr"));
    assert_eq!(db.list_favorite_adhkar().expect("list adhkar").len(), 1);

    // Daily Tasbih counts & streak math (including morning-adhkar:75 vs evening-adhkar:75)
    for _ in 0..3 {
        db.increment_tasbih("morning-adhkar:75", "2026-05-01", 3, 1000)
            .expect("day 1");
    }
    db.increment_tasbih("evening-adhkar:75", "2026-05-02", 1, 2000)
        .expect("day 2");
    let p3 = db
        .increment_tasbih("morning-adhkar:75", "2026-05-03", 3, 3000)
        .expect("day 3");
    assert_eq!(p3.count, 1);
    assert!(!p3.completed);

    let stats = db.tasbih_stats("2026-05-03").expect("tasbih stats");
    assert_eq!(stats.current_streak_days, 3);
    assert_eq!(stats.longest_streak_days, 3);
    assert_eq!(stats.today_total_taps, 1);
    assert_eq!(stats.today_completed_items, 0);
    assert_eq!(stats.lifetime_total_taps, 5);
    assert_eq!(stats.active_days_count, 3);

    db.reset_tasbih("morning-adhkar:75", "2026-05-03", 3500)
        .expect("reset");
    assert_eq!(
        db.get_tasbih_progress("morning-adhkar:75", "2026-05-03")
            .expect("get")
            .expect("exists")
            .count,
        0
    );
}

#[test]
fn listening_history_khatmah_plans_uploads_downloads_and_preferences() {
    let db = UserDb::open_in_memory().expect("mem db");

    // Listening history & resume-last
    db.update_listening_position("rec-1", Some("hafs"), 18, 125_000, 900_000, 1000)
        .expect("listen 18");
    db.record_listening_history(
        &ListeningHistoryEntry {
            id: "rec-2:warsh:36".to_owned(),
            reciter_id: "rec-2".to_owned(),
            rewayat_id: Some("warsh".to_owned()),
            surah_number: Some(36),
            position_ms: 45_000,
            duration_ms: 600_000,
            is_user_upload: false,
            user_recitation_id: None,
            title_override: None,
            artist_override: None,
            play_count: 1,
            updated_at_ms: 2000,
        },
        true,
    )
    .expect("listen 36");

    let last = db.last_listened().expect("last").expect("exists");
    assert_eq!(last.surah_number, Some(36));
    assert_eq!(last.position_ms, 45_000);
    assert_eq!(db.list_listening_history(10).expect("list").len(), 2);

    // Khatmah plans, dynamic daily targets, completion, and reading stats
    db.upsert_khatmah_plan(&KhatmahPlan {
        id: "ramadan-30".to_owned(),
        title: "Ramadan 30-Day Khatmah".to_owned(),
        start_page: 1,
        end_page: 604,
        current_page: 0,
        target_days: 30,
        start_date_ymd: "2026-03-01".to_owned(),
        completed_at_ms: None,
        is_active: true,
        rewayah: RewayahId::Hafs,
        reminder_time: Some("06:00".to_owned()),
        created_at_ms: 1000,
        updated_at_ms: 1000,
    })
    .expect("create plan");

    let s1 = db
        .log_khatmah_reading("log-1", "ramadan-30", "2026-03-01", 1, 20, 1_200_000, 1100)
        .expect("day 1 log");
    assert_eq!(s1.total_pages, 604);
    assert_eq!(s1.pages_completed, 20);
    assert_eq!(s1.pages_remaining, 584);
    assert_eq!(s1.original_daily_target, 21); // ceil(604 / 30) = 21
    assert_eq!(s1.pages_read_today, 20);
    assert!(s1.is_on_track);
    assert!(!s1.is_completed);
    assert_eq!(s1.current_streak_days, 1);

    let s2 = db
        .log_khatmah_reading("log-2", "ramadan-30", "2026-03-02", 21, 45, 1_500_000, 2100)
        .expect("day 2 log");
    assert_eq!(s2.pages_completed, 45);
    assert_eq!(s2.current_streak_days, 2);
    assert_eq!(s2.longest_streak_days, 2);

    // Second short plan that completes immediately
    db.upsert_khatmah_plan(&KhatmahPlan {
        id: "juz-amma".to_owned(),
        title: "Juz Amma Review".to_owned(),
        start_page: 582,
        end_page: 604,
        current_page: 581,
        target_days: 3,
        start_date_ymd: "2026-03-02".to_owned(),
        completed_at_ms: None,
        is_active: true,
        rewayah: RewayahId::Hafs,
        reminder_time: None,
        created_at_ms: 2000,
        updated_at_ms: 2000,
    })
    .expect("create short plan");
    let s_done = db
        .log_khatmah_reading("log-3", "juz-amma", "2026-03-02", 582, 604, 900_000, 2200)
        .expect("complete juz amma");
    assert!(s_done.is_completed);
    assert_eq!(s_done.pages_remaining, 0);
    assert_eq!(s_done.adjusted_daily_target, 0);

    let rstats = db.reading_stats("2026-03-02").expect("reading stats");
    assert_eq!(rstats.total_pages_read, 68); // 20 + 25 + 23
    assert_eq!(rstats.total_khatmahs_completed, 1);
    assert_eq!(rstats.active_plans_count, 1);
    assert_eq!(rstats.current_streak_days, 2);

    // User uploads + custom reciters
    db.upsert_custom_reciter(&CustomReciter {
        id: "cr-1".to_owned(),
        name: "My Teacher".to_owned(),
        image_uri: None,
        created_at_ms: 100,
    })
    .expect("custom reciter");
    db.upsert_user_upload(&UserUpload {
        id: "up-1".to_owned(),
        local_path: "uploads/fajr_kahf.mp3".to_owned(),
        original_filename: "fajr_kahf.mp3".to_owned(),
        title: Some("Fajr Al-Kahf".to_owned()),
        reciter_id: None,
        custom_reciter_id: Some("cr-1".to_owned()),
        surah_number: Some(18),
        start_verse: Some(1),
        end_verse: Some(10),
        duration_ms: Some(185_000),
        upload_type: Some(UserUploadType::Surah),
        category: Some(UserUploadCategory::Other),
        rewayah: Some("hafs".to_owned()),
        style: Some("murattal".to_owned()),
        recording_type: Some(UploadRecordingType::Salah),
        is_personal: true,
        created_at_ms: 500,
        updated_at_ms: 500,
    })
    .expect("upload");
    assert_eq!(
        db.list_user_uploads_by_surah(18).expect("by surah").len(),
        1
    );
    assert!(
        db.delete_custom_reciter("cr-1")
            .expect("del custom reciter")
    );
    let up = db.get_user_upload("up-1").expect("get").expect("exists");
    assert_eq!(up.custom_reciter_id, None); // ON DELETE SET NULL preserved upload!

    // Offline download registry covering all 7 DownloadPackKinds
    for (idx, kind) in DownloadPackKind::ALL.iter().enumerate() {
        let pack_id = format!("pack-{}", kind.as_str());
        db.upsert_download_pack(&DownloadPackRecord {
            pack_id: pack_id.clone(),
            kind: *kind,
            status: DownloadStatus::Downloading,
            bytes_downloaded: 500,
            total_bytes: 1000 * (idx as u64 + 1),
            local_path: None,
            sha256: None,
            metadata_json: "{}".to_owned(),
            error_message: None,
            created_at_ms: 100,
            updated_at_ms: 100,
        })
        .expect("upsert pack");
        assert!(
            db.mark_download_completed(
                &pack_id,
                &format!("/data/{pack_id}.bin"),
                1000 * (idx as u64 + 1),
                Some("deadbeef"),
                200,
            )
            .expect("complete pack")
        );
    }

    let storage = db.download_storage_summary().expect("storage summary");
    assert_eq!(storage.total_packs, 7);
    assert_eq!(storage.total_bytes, 28_000); // 1000*(1+2+3+4+5+6+7)
    assert_eq!(storage.audio_surah_bytes, 1000);
    assert_eq!(storage.adhkar_bytes, 7000);

    // Preferences KV store
    db.set_preference("theme", "\"dark-default\"", 100)
        .expect("set pref");
    assert_eq!(
        db.get_preference("theme").expect("get pref").as_deref(),
        Some("\"dark-default\"")
    );
    assert_eq!(db.list_preferences().expect("list prefs").len(), 1);
    assert!(db.delete_preference("theme").expect("del pref"));
}

#[test]
fn pooled_wal_user_db_and_rn_readonly_pool_reuse_connections() {
    use bayaan_db::{
        USER_DB_READ_POOL_CAPACITY, clear_rn_readonly_pool, get_rn_downloaded_translation,
        list_rn_downloaded_editions, rn_readonly_pool_open_count,
    };

    let path = temp_db_path("wal_pool");
    let db = UserDb::open(&path).expect("open wal user db");
    assert_eq!(
        db.journal_mode().expect("journal").to_ascii_lowercase(),
        "wal"
    );
    assert_eq!(db.synchronous_mode().expect("sync"), 1); // NORMAL
    assert!(db.foreign_keys_enabled().expect("fk"));
    assert_eq!(db.read_pool_capacity(), USER_DB_READ_POOL_CAPACITY);

    // Repeated sequential reads reuse the single pooled read-only connection instead of reopening.
    for _ in 0..10 {
        let _ = db.list_bookmarks().expect("list bookmarks");
    }
    assert_eq!(db.read_pool_opened_count(), 1);
    assert_eq!(db.read_pool_idle_count(), 1);

    drop(db);
    cleanup_db(&path);

    // Verify RN dynamic SQLite pooled read-only cache reuses connections across repeated reads.
    let dir = std::env::temp_dir().join(format!(
        "bayaan_rn_pool_{}",
        std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_or(0, |d| d.as_nanos())
    ));
    std::fs::create_dir_all(&dir).expect("mkdir");
    let tr_db = dir.join("translations.db");
    {
        let conn = rusqlite::Connection::open(&tr_db).expect("create translations.db");
        conn.execute_batch(
            "CREATE TABLE translation_metadata (identifier TEXT PRIMARY KEY, name TEXT, english_name TEXT, language TEXT, direction TEXT);
             CREATE TABLE translations (identifier TEXT, verse_key TEXT, text TEXT);
             INSERT INTO translation_metadata VALUES ('en.sahih', 'Saheeh', 'Saheeh International', 'en', 'ltr');
             INSERT INTO translations VALUES ('en.sahih', '1:1', 'In the name of Allah');",
        )
        .expect("seed translations");
    }

    clear_rn_readonly_pool();
    let opens_before = rn_readonly_pool_open_count();
    for _ in 0..8 {
        let eds = list_rn_downloaded_editions(&dir, "translations.db", "translation_metadata");
        assert_eq!(eds.len(), 1);
        let tr = get_rn_downloaded_translation(&dir, "en.sahih", "1:1").expect("tr");
        assert_eq!(tr.0, "In the name of Allah");
    }
    let opens_after = rn_readonly_pool_open_count();
    assert_eq!(
        opens_after - opens_before,
        1,
        "expected exactly 1 pooled open across 16 reads"
    );

    clear_rn_readonly_pool();
    let _ = std::fs::remove_dir_all(&dir);
}

#[test]
fn adhkar_daily_progress_streaks_and_develop_kv_slots() {
    use bayaan_models::LocalTimeContext;

    let db = UserDb::open_in_memory().expect("mem db");
    let day1 = LocalTimeContext {
        year: 2026,
        month: 4,
        day: 15,
        weekday: 4,
        hour: 7,
        minute: 30,
        tz_offset_seconds: 0,
    };
    let day2 = LocalTimeContext {
        day: 16,
        weekday: 5,
        ..day1
    };

    // Day 1: complete one dhikr (target 3).
    for step in 1..=3 {
        let entry = db
            .increment_adhkar_progress("morning-adhkar:75", &day1, 3, true, 1_000 + i64::from(step))
            .expect("inc day1");
        assert_eq!(entry.count, step);
        assert_eq!(entry.completed, step == 3);
    }
    // Cycling wrap at target (matches AdhkarDailyProgressStore.increment).
    let wrapped = db
        .increment_adhkar_progress("morning-adhkar:75", &day1, 3, true, 2_000)
        .expect("wrap");
    assert_eq!(wrapped.count, 0);
    assert!(!wrapped.completed);
    // Tap once more on day1 so day1 counts as an active streak day.
    let _ = db
        .increment_adhkar_progress("morning-adhkar:75", &day1, 3, false, 2_100)
        .expect("re-tap day1");

    // Day 2: complete one dhikr -> 2-day streak!
    let _ = db
        .increment_adhkar_progress("evening-adhkar:76", &day2, 1, false, 3_000)
        .expect("inc day2");
    let summary = db.get_adhkar_daily_summary(&day2).expect("summary");
    assert_eq!(summary.date_ymd, "2026-04-16");
    assert_eq!(summary.today_total_taps, 1);
    assert_eq!(summary.today_completed_items, 1);
    assert_eq!(summary.current_streak_days, 2);
    assert_eq!(summary.longest_streak_days, 2);
    assert_eq!(summary.entries.len(), 1);

    // Reset all adhkar for day2.
    assert_eq!(
        db.reset_all_adhkar_for_date("2026-04-16", 4_000)
            .expect("reset"),
        1
    );
    let after_reset = db
        .get_adhkar_daily_summary(&day2)
        .expect("summary after reset");
    assert_eq!(after_reset.today_total_taps, 0);
    assert!(after_reset.entries.is_empty());

    // origin/develop compatibility KV slots (analytics:khatmah:current, What's New, analytics consent).
    assert!(db.get_analytics_khatmah_slot().expect("get slot").is_none());
    db.set_analytics_khatmah_slot(r#"{"active":true,"pagesRead":12}"#)
        .expect("set slot");
    assert_eq!(
        db.get_analytics_khatmah_slot()
            .expect("read slot")
            .as_deref(),
        Some(r#"{"active":true,"pagesRead":12}"#)
    );
    assert!(db.whats_new_should_show("4.0.0").expect("whats new before"));
    db.whats_new_mark_seen("4.0.0").expect("mark seen");
    assert!(!db.whats_new_should_show("4.0.0").expect("whats new after"));
    assert!(db.analytics_get_consent().expect("default opt-out enabled"));
    db.analytics_set_consent(false).expect("disable consent");
    assert!(!db.analytics_get_consent().expect("consent disabled"));
}
