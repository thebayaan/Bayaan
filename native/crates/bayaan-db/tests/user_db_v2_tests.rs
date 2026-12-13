//! Comprehensive tests for `UserDb` v2 migrations and user-data APIs.

use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::{
    CustomReciter, DownloadPackKind, DownloadPackRecord, DownloadStatus, FlatBookmark,
    HighlightColor, KhatmahPlan, ListeningHistoryEntry, PlaylistTrack, USER_DB_SCHEMA_VERSION,
    UploadRecordingType, UserDb, UserPlaylist, UserUpload, UserUploadCategory, UserUploadType,
};
use bayaan_models::{RewayahId, VerseKey, VerseNote};
use rusqlite::Connection;

static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

fn temp_db_path(tag: &str) -> PathBuf {
    let n = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
    std::env::temp_dir().join(format!(
        "bayaan_user_v2_test_{tag}_{}_{n}.db",
        std::process::id()
    ))
}

fn cleanup_db(path: &PathBuf) {
    let _ = std::fs::remove_file(path);
    let _ = std::fs::remove_file(format!("{}-wal", path.display()));
    let _ = std::fs::remove_file(format!("{}-shm", path.display()));
}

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
fn recitation_log_v4_handles_added_pk_discriminator_dismissals_and_history() {
    use bayaan_models::{
        RecitationMistakeKind, RecitationPurpose, RecitationShownFlag, RecitationTakeAyah,
        RecitationTakeFlag, RecitationTakePeek, RecitationTakeRecord, RecitationTakeStall,
        RecitationWordResult, RecitationWordResultKind,
    };

    let db = UserDb::open_in_memory().expect("mem db");

    // Empty take (no ayat/flags/peeks/stalls) is dropped just like RecitationLogDatabase.ts.
    let empty_take = RecitationTakeRecord {
        id: "take-empty".into(),
        purpose: RecitationPurpose::Follow,
        started_at_ms: 1_000,
        ended_at_ms: 1_500,
        hidden: false,
        stop_reason: "user".into(),
        expected_json: None,
        ayat: vec![],
        flags: vec![],
        peeks: vec![],
        stalls: vec![],
        words: vec![],
    };
    assert!(!db.record_recitation_take(&empty_take).expect("drop empty"));
    assert!(db.get_recitation_take("take-empty").expect("get").is_none());

    // Take 1: contains BOTH a normal word judgment (added=false) AND an 'added' extra-word mark
    // (added=true) on the EXACT SAME (take_id, surah=1, ayah=2, word=3)!
    let take1 = RecitationTakeRecord {
        id: "take-1".into(),
        purpose: RecitationPurpose::Practice,
        started_at_ms: 10_000,
        ended_at_ms: 25_000,
        hidden: true,
        stop_reason: "completed".into(),
        expected_json: Some(r#"{"surah":1,"startAyah":1,"endAyah":7}"#.into()),
        ayat: vec![
            RecitationTakeAyah {
                surah: 1,
                ayah: 1,
                confidence: Some(0.98),
            },
            RecitationTakeAyah {
                surah: 1,
                ayah: 2,
                confidence: Some(0.91),
            },
        ],
        flags: vec![RecitationTakeFlag {
            kind: "differentWord".into(),
            surah: 1,
            ayah: 2,
            word: 3,
            source: "word".into(),
        }],
        peeks: vec![RecitationTakePeek {
            surah: 1,
            ayah: 2,
            kind: "word".into(),
            at_ms: 14_000,
        }],
        stalls: vec![RecitationTakeStall {
            surah: 1,
            ayah: 2,
            word_index: 2,
            duration_ms: 3_500,
            at_ms: 15_000,
        }],
        words: vec![
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 2,
                word: 3,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Wrong),
                hidden: true,
                at_ms: 16_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 2,
                word: 3,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Added),
                hidden: true,
                at_ms: 15_500,
                added: true,
            },
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 2,
                word: 4,
                result: RecitationWordResultKind::Corrected,
                kind: Some(RecitationMistakeKind::Missed),
                hidden: true,
                at_ms: 17_000,
                added: false,
            },
        ],
    };
    assert!(db.record_recitation_take(&take1).expect("record take1"));

    // Verify both coexisting rows on (1, 2, 3) are preserved.
    let word_rows = db.get_recitation_word_results(1, 2).expect("word_results");
    assert_eq!(word_rows.len(), 3);
    assert!(
        word_rows
            .iter()
            .any(|w| w.word == 3 && !w.added && w.kind == Some(RecitationMistakeKind::Wrong))
    );
    assert!(
        word_rows
            .iter()
            .any(|w| w.word == 3 && w.added && w.kind == Some(RecitationMistakeKind::Added))
    );

    // Mistakes query: exclude vs include corrected.
    let mistakes_only = db.list_recitation_mistakes(false, None).expect("mistakes");
    assert_eq!(mistakes_only.len(), 2);
    let with_corrected = db
        .list_recitation_mistakes(true, None)
        .expect("mistakes+corrected");
    assert_eq!(with_corrected.len(), 3);

    // Dismiss ONLY the `added=true` row on (1, 2, 3); `added=false` stays a mistake,
    // and `recitation_takes.payload` is updated atomically!
    assert!(
        db.dismiss_recitation_word("take-1", 1, 2, 3, true)
            .expect("dismiss added")
    );
    let remaining_mistakes = db
        .list_recitation_mistakes(false, None)
        .expect("after dismiss");
    assert_eq!(remaining_mistakes.len(), 1);
    assert!(!remaining_mistakes[0].added);
    assert_eq!(
        remaining_mistakes[0].kind,
        Some(RecitationMistakeKind::Wrong)
    );

    let reloaded = db
        .get_recitation_take("take-1")
        .expect("get_take")
        .expect("exists");
    let added_in_payload = reloaded
        .words
        .iter()
        .find(|w| w.word == 3 && w.added)
        .expect("added");
    let normal_in_payload = reloaded
        .words
        .iter()
        .find(|w| w.word == 3 && !w.added)
        .expect("normal");
    assert_eq!(added_in_payload.result, RecitationWordResultKind::Dismissed);
    assert_eq!(normal_in_payload.result, RecitationWordResultKind::Mistake);

    // takes_since, list_recitation_takes, ayah_history
    let recent = db.list_recitation_takes(10).expect("recent");
    assert_eq!(recent.len(), 1);
    assert_eq!(recent[0].ayat_count, 2);
    assert_eq!(recent[0].flag_count, 1);
    assert_eq!(recent[0].peek_count, 1);
    assert_eq!(recent[0].stall_count, 1);
    assert_eq!(db.recitation_takes_since(10_000).expect("since").len(), 1);
    assert_eq!(
        db.recitation_takes_since(10_001)
            .expect("since after")
            .len(),
        0
    );
    let ayah_hist = db.get_ayah_recitation_history(1, 2, 10).expect("ayah hist");
    assert_eq!(ayah_hist.len(), 1);
    assert!(ayah_hist[0].recited);
    assert_eq!(ayah_hist[0].flags, 1);
    assert_eq!(ayah_hist[0].peeks, 1);
    assert_eq!(ayah_hist[0].stalls, 1);

    // Dismissed flags ("I read it correctly")
    let flag = RecitationShownFlag {
        key: RecitationShownFlag::build_key("differentWord", 1, 2, 3),
        kind: "differentWord".into(),
        surah: 1,
        ayah: 2,
        word: 3,
        total_words: Some(4),
    };
    db.dismiss_recitation_flag(&flag, 26_000)
        .expect("dismiss flag");
    assert_eq!(
        db.list_dismissed_recitation_flags().expect("dismissed"),
        vec!["differentWord:1:2:3".to_owned()]
    );

    // clear_recitation_history wipes everything cleanly.
    db.clear_recitation_history().expect("clear");
    assert!(db.list_recitation_takes(10).expect("takes").is_empty());
    assert!(
        db.list_recitation_mistakes(true, None)
            .expect("mistakes")
            .is_empty()
    );
    assert!(
        db.list_dismissed_recitation_flags()
            .expect("flags")
            .is_empty()
    );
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

#[test]
fn recitation_log_v4_added_pk_independent_dismissal_limit_zero_and_analytics() {
    use bayaan_models::{
        RecitationMistakeKind, RecitationPurpose, RecitationShownFlag, RecitationTakeAyah,
        RecitationTakeFlag, RecitationTakePeek, RecitationTakeRecord, RecitationTakeStall,
        RecitationWordResult, RecitationWordResultKind,
    };

    let db = UserDb::open_in_memory().expect("mem db");

    // Take 1 (Follow): word (1, 2, 2) has BOTH a Wrong mark (`added: false`) AND an Added mark
    // (`added: true`) on the exact same `(take_id, surah, ayah, word)` coordinate!
    let take1 = RecitationTakeRecord {
        id: "take-v4-1".to_owned(),
        purpose: RecitationPurpose::Follow,
        started_at_ms: 10_000,
        ended_at_ms: 25_000,
        hidden: true,
        stop_reason: "user".to_owned(),
        expected_json: None,
        ayat: vec![
            RecitationTakeAyah {
                surah: 1,
                ayah: 1,
                confidence: Some(0.99),
            },
            RecitationTakeAyah {
                surah: 1,
                ayah: 2,
                confidence: Some(0.91),
            },
        ],
        flags: vec![RecitationTakeFlag {
            kind: "possible_substitution".to_owned(),
            surah: 1,
            ayah: 2,
            word: 1,
            source: "word".to_owned(),
        }],
        peeks: vec![RecitationTakePeek {
            surah: 1,
            ayah: 2,
            kind: "word".to_owned(),
            at_ms: 14_000,
        }],
        stalls: vec![RecitationTakeStall {
            surah: 1,
            ayah: 2,
            word_index: 1,
            duration_ms: 3_500,
            at_ms: 16_000,
        }],
        words: vec![
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 1,
                result: RecitationWordResultKind::Correct,
                kind: None,
                hidden: true,
                at_ms: 12_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Wrong),
                hidden: true,
                at_ms: 15_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Added),
                hidden: true,
                at_ms: 15_200,
                added: true,
            },
            RecitationWordResult {
                take_id: "take-v4-1".to_owned(),
                surah: 1,
                ayah: 2,
                word: 3,
                result: RecitationWordResultKind::Corrected,
                kind: Some(RecitationMistakeKind::Missed),
                hidden: true,
                at_ms: 18_000,
                added: false,
            },
        ],
    };
    assert!(db.record_recitation_take(&take1).expect("save take 1"));

    // Take 2 (Practice) started later at 50_000 ms, reciting 1:2 cleanly (overlap for unique_ayat).
    let take2 = RecitationTakeRecord {
        id: "take-v4-2".to_owned(),
        purpose: RecitationPurpose::Practice,
        started_at_ms: 50_000,
        ended_at_ms: 62_000,
        hidden: false,
        stop_reason: "completed".to_owned(),
        expected_json: None,
        ayat: vec![RecitationTakeAyah {
            surah: 1,
            ayah: 2,
            confidence: Some(0.98),
        }],
        flags: Vec::new(),
        peeks: Vec::new(),
        stalls: Vec::new(),
        words: vec![RecitationWordResult {
            take_id: "take-v4-2".to_owned(),
            surah: 1,
            ayah: 2,
            word: 2,
            result: RecitationWordResultKind::Correct,
            kind: None,
            hidden: false,
            at_ms: 55_000,
            added: false,
        }],
    };
    assert!(db.record_recitation_take(&take2).expect("save take 2"));

    // `limit = Some(0)` MUST return empty vec (regression check).
    assert!(
        db.list_recitation_mistakes(true, Some(0))
            .expect("limit 0")
            .is_empty()
    );
    assert_eq!(
        db.list_recitation_mistakes(false, None)
            .expect("open")
            .len(),
        2
    );
    assert_eq!(
        db.list_recitation_mistakes(true, None).expect("all").len(),
        3
    );

    // Dismiss ONLY the non-added Wrong mark (`added: false`) on (1, 2, 2):
    // the coexisting `added: true` mark on (1, 2, 2) MUST remain `Mistake`!
    assert!(
        db.dismiss_recitation_word("take-v4-1", 1, 2, 2, false)
            .expect("dismiss added=false")
    );
    let results_after_first = db
        .get_recitation_word_results(1, 2)
        .expect("word results after first dismiss");
    let w2_regular = results_after_first
        .iter()
        .find(|w| w.take_id == "take-v4-1" && w.word == 2 && !w.added)
        .expect("regular row");
    let w2_added = results_after_first
        .iter()
        .find(|w| w.take_id == "take-v4-1" && w.word == 2 && w.added)
        .expect("added row");
    assert_eq!(w2_regular.result, RecitationWordResultKind::Dismissed);
    assert_eq!(w2_added.result, RecitationWordResultKind::Mistake);

    // Payload JSON in `get_recitation_take` must mirror the exact same independent dismissal!
    let reloaded = db
        .get_recitation_take("take-v4-1")
        .expect("get take")
        .expect("exists");
    let p_regular = reloaded
        .words
        .iter()
        .find(|w| w.word == 2 && !w.added)
        .expect("payload regular");
    let p_added = reloaded
        .words
        .iter()
        .find(|w| w.word == 2 && w.added)
        .expect("payload added");
    assert_eq!(p_regular.result, RecitationWordResultKind::Dismissed);
    assert_eq!(p_added.result, RecitationWordResultKind::Mistake);

    // Analytics summary over all takes vs `since_ms = Some(40_000)`.
    db.dismiss_recitation_flag(
        &RecitationShownFlag {
            key: RecitationShownFlag::build_key("differentWord", 1, 2, 1),
            kind: "differentWord".to_owned(),
            surah: 1,
            ayah: 2,
            word: 1,
            total_words: Some(4),
        },
        26_000,
    )
    .expect("dismiss flag");

    let all_stats = db
        .get_recitation_analytics_summary(None)
        .expect("all analytics");
    assert_eq!(all_stats.total_takes, 2);
    assert_eq!(all_stats.follow_takes, 1);
    assert_eq!(all_stats.practice_takes, 1);
    assert_eq!(all_stats.identify_takes, 0);
    assert_eq!(all_stats.total_duration_ms, 15_000 + 12_000);
    assert_eq!(all_stats.total_ayat_recited, 3);
    assert_eq!(all_stats.unique_ayat_recited, 2);
    assert_eq!(all_stats.total_words_judged, 5);
    assert_eq!(all_stats.correct_words, 2);
    assert_eq!(all_stats.mistake_words, 1); // only the remaining `added: true` mistake
    assert_eq!(all_stats.corrected_words, 1);
    assert_eq!(all_stats.dismissed_words, 1);
    assert_eq!(all_stats.added_word_mistakes, 1);
    assert_eq!(all_stats.total_peeks, 1);
    assert_eq!(all_stats.total_stalls, 1);
    assert_eq!(all_stats.dismissed_flags_count, 1);
    // (2 correct + 1 corrected) / (2 + 1 + 1) = 75.0%
    assert!((all_stats.accuracy_percent - 75.0).abs() < 0.01);

    let recent_stats = db
        .get_recitation_analytics_summary(Some(40_000))
        .expect("recent analytics");
    assert_eq!(recent_stats.total_takes, 1);
    assert_eq!(recent_stats.practice_takes, 1);
    assert_eq!(recent_stats.correct_words, 1);
    assert_eq!(recent_stats.mistake_words, 0);
    assert!((recent_stats.accuracy_percent - 100.0).abs() < 0.01);

    // Now dismiss the `added: true` mark too -> zero remaining open mistakes!
    assert!(
        db.dismiss_recitation_word("take-v4-1", 1, 2, 2, true)
            .expect("dismiss added=true")
    );
    assert!(
        db.list_recitation_mistakes(false, None)
            .expect("no open mistakes")
            .is_empty()
    );
}
