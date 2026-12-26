// @ai-generated
//! Verse timings and the user database.

use super::*;

// ── TimestampsDb Synthetic Tests ────────────────────────────────────────────

#[test]
fn timestamps_db_binary_search_edges_and_negative_clamping() {
    let conn = Connection::open_in_memory().expect("ts mem");
    conn.execute_batch(
        "CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY,
            slug TEXT NOT NULL,
            source TEXT NOT NULL DEFAULT 'qurancom',
            audio_source TEXT NOT NULL DEFAULT 'quranicaudio',
            version INTEGER NOT NULL DEFAULT 1,
            total_ayahs INTEGER NOT NULL,
            has_word_segments INTEGER NOT NULL DEFAULT 0,
            audio_url_pattern TEXT,
            url_padding TEXT NOT NULL DEFAULT 'padded'
         );
         CREATE TABLE ayah_timestamps (
            rewayat_id TEXT NOT NULL,
            surah_number INTEGER NOT NULL,
            ayah_number INTEGER NOT NULL,
            timestamp_from INTEGER NOT NULL,
            timestamp_to INTEGER NOT NULL,
            duration_ms INTEGER NOT NULL,
            PRIMARY KEY (rewayat_id, surah_number, ayah_number)
         );
         INSERT INTO timestamp_meta VALUES ('rec-uuid-1', 'alafasy-murattal', 'qurancom', 'quranicaudio', 1, 6236, 0, NULL, 'padded');
         INSERT INTO ayah_timestamps VALUES
            ('rec-uuid-1', 2, 1, 4000, 8000, 4000),
            ('rec-uuid-1', 2, 2, 8000, 15000, 7000),
            ('rec-uuid-1', 2, 3, 15000, 22000, 7000),
            ('rec-uuid-1', 19, 1, -170, 12296, 12466),
            ('rec-uuid-1', 19, 2, 12296, 10000, -2296);",
    )
    .expect("seed ts");

    let db = TimestampsDb::from_connection(conn).expect("TimestampsDb");
    assert_eq!(db.list_reciters().len(), 1);
    assert!(db.reciter_meta("alafasy-murattal").is_some());

    // Both UUID and slug resolve identically
    let t_uuid = db.verse_timings("rec-uuid-1", 2).expect("uuid timings");
    let t_slug = db
        .verse_timings("alafasy-murattal", 2)
        .expect("slug timings");
    assert_eq!(t_uuid, t_slug);
    assert_eq!(t_uuid.len(), 3);

    // Before first ayah (Bismillah intro: 0..3999ms) -> None
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 0)
            .expect("0ms"),
        None
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 3999)
            .expect("3999ms"),
        None
    );
    // Exact boundary and mid-ayah checks
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 4000)
            .expect("4000ms")
            .expect("2:1")
            .verse_key,
        VerseKey { surah: 2, ayah: 1 }
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 7999)
            .expect("7999ms")
            .expect("2:1")
            .verse_key,
        VerseKey { surah: 2, ayah: 1 }
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 8000)
            .expect("8000ms")
            .expect("2:2")
            .verse_key,
        VerseKey { surah: 2, ayah: 2 }
    );
    assert_eq!(
        db.verse_at_position_ms("alafasy-murattal", 2, 99999)
            .expect("past end")
            .expect("2:3")
            .verse_key,
        VerseKey { surah: 2, ayah: 3 }
    );

    // Direct seek lookup
    let seek = db
        .position_for_verse("alafasy-murattal", VerseKey::new(2, 2).expect("2:2"))
        .expect("seek")
        .expect("exists");
    assert_eq!(seek.timestamp_from_ms, 8000);

    // Negative upstream values clamped safely to 0
    let neg_timings = db.verse_timings("rec-uuid-1", 19).expect("surah 19");
    assert_eq!(neg_timings[0].timestamp_from_ms, 0);
    assert_eq!(neg_timings[1].duration_ms, 0);
    assert_eq!(
        find_timing_at_position(&neg_timings, 0)
            .expect("0ms")
            .verse_key,
        VerseKey { surah: 19, ayah: 1 }
    );

    // Empty slice edge case
    let empty: [AyahTiming; 0] = [];
    assert_eq!(find_timing_at_position(&empty, 100), None);

    // Cache eviction clears surah_cache LRU cleanly
    assert!(db.cached_surah_count() >= 2);
    let (evicted, freed_bytes) = db.clear_caches();
    assert!(evicted >= 2);
    assert!(freed_bytes > 0);
    assert_eq!(db.cached_surah_count(), 0);
    // Subsequent lookups still succeed after eviction
    assert_eq!(
        db.verse_timings("alafasy-murattal", 2)
            .expect("post-eviction timings")
            .len(),
        3
    );
}

// ── UserDb WAL CRUD + Non-Destructive RN v2 Migration Tests ─────────────────

#[test]
fn user_db_wal_crud_fk_cascade_and_khatm_progress() {
    let path = unique_temp_db("user_wal");
    cleanup_sqlite_files(&path);

    let db = UserDb::open(&path).expect("open UserDb WAL");
    assert_eq!(
        db.journal_mode()
            .expect("journal_mode")
            .to_ascii_lowercase(),
        "wal"
    );
    assert!(db.foreign_keys_enabled().expect("fk on"));
    assert_eq!(
        db.schema_version().expect("user_version"),
        USER_DB_SCHEMA_VERSION
    );

    // Bookmarks
    let k2_255 = VerseKey::new(2, 255).expect("2:255");
    assert!(!db.is_bookmarked(k2_255).expect("not bookmarked"));
    db.add_bookmark(&Bookmark {
        id: "bm-1".to_owned(),
        verse_key: k2_255,
        page_number: Some(42),
        folder_id: Some("favorites".to_owned()),
        label: Some("Ayat al-Kursi".to_owned()),
        created_at_ms: 1000,
        updated_at_ms: 1000,
    })
    .expect("add bm");
    assert!(db.is_bookmarked(k2_255).expect("is bookmarked"));
    assert_eq!(db.bookmarks_for_surah(2).expect("surah 2").len(), 1);
    assert!(db.remove_bookmark(k2_255).expect("remove bm"));
    assert!(!db.is_bookmarked(k2_255).expect("removed"));

    // Multiple notes per verse + upsert
    db.upsert_note(&VerseNote {
        id: "n-1".to_owned(),
        verse_key: k2_255,
        body: "First reflection".to_owned(),
        tags: vec!["aqeedah".to_owned(), "memorize".to_owned()],
        created_at_ms: 100,
        updated_at_ms: 100,
    })
    .expect("insert note 1");
    db.upsert_note(&VerseNote {
        id: "n-2".to_owned(),
        verse_key: k2_255,
        body: "Second reflection".to_owned(),
        tags: vec![],
        created_at_ms: 200,
        updated_at_ms: 200,
    })
    .expect("insert note 2");
    db.upsert_note(&VerseNote {
        id: "n-1".to_owned(),
        verse_key: k2_255,
        body: "Updated reflection".to_owned(),
        tags: vec!["updated".to_owned()],
        created_at_ms: 100,
        updated_at_ms: 300,
    })
    .expect("update note 1");
    let fetched = db.get_note("n-1").expect("get").expect("exists");
    assert_eq!(fetched.body, "Updated reflection");
    assert_eq!(fetched.tags, vec!["updated"]);
    assert_eq!(db.notes_for_verse(k2_255).expect("verse notes").len(), 2);
    assert!(db.delete_note("n-2").expect("del note"));
    assert_eq!(db.list_notes().expect("list").len(), 1);

    // Highlights by surah and page
    db.upsert_highlight(
        &VerseHighlight {
            id: "hl-1".to_owned(),
            verse_key: k2_255,
            word_from: Some(1),
            word_to: Some(5),
            color_hex: "#FFF3B0".to_owned(),
            created_at_ms: 500,
            updated_at_ms: 500,
        },
        Some(42),
    )
    .expect("upsert hl");
    assert_eq!(db.highlights_for_surah(2).expect("hl surah").len(), 1);
    assert_eq!(db.highlights_for_page(42).expect("hl page").len(), 1);
    assert!(db.delete_highlight("hl-1").expect("del hl"));

    // Reading progress + Khatm rollover
    db.save_reading_progress(&ReadingProgress {
        id: "default".to_owned(),
        last_page: 1,
        last_verse_key: Some(VerseKey::new(1, 1).expect("1:1")),
        rewayah: RewayahId::Warsh,
        scroll_offset: 120.5,
        pages_read: vec![1, 2],
        khatm_count: 0,
        updated_at_ms: 1000,
    })
    .expect("save progress");
    let prog = db
        .mark_page_read("default", 3, 3, 2000)
        .expect("complete 3-page khatm");
    assert_eq!(prog.khatm_count, 1);
    assert!(prog.pages_read.is_empty());
    assert_eq!(prog.rewayah, RewayahId::Warsh);

    // Favorite reciters
    db.add_favorite_reciter(&FavoriteReciter {
        reciter_id: "husary".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        created_at_ms: 100,
    })
    .expect("add fav");
    assert!(db.is_favorite_reciter("husary").expect("is fav"));
    assert_eq!(db.list_favorite_reciters().expect("list favs").len(), 1);
    assert!(db.remove_favorite_reciter("husary").expect("rm fav"));

    // Playlists + FK ON DELETE CASCADE verification
    db.create_playlist(&UserPlaylist {
        id: "pl-1".to_owned(),
        name: "Night Recitations".to_owned(),
        description: Some("Calm surahs".to_owned()),
        color: "#1B5E20".to_owned(),
        created_at_ms: 100,
        updated_at_ms: 100,
        item_count: 0,
    })
    .expect("create pl");
    db.add_playlist_item(&UserPlaylistItem {
        id: "pli-1".to_owned(),
        playlist_id: "pl-1".to_owned(),
        surah_number: 67,
        reciter_id: "alafasy".to_owned(),
        rewayat_id: Some("hafs".to_owned()),
        order_index: 0,
        added_at_ms: 101,
    })
    .expect("add item");
    assert_eq!(
        db.get_playlist("pl-1")
            .expect("get pl")
            .expect("exists")
            .item_count,
        1
    );
    // Deleting playlist cascades items via foreign_keys = ON
    assert!(db.delete_playlist("pl-1").expect("delete pl"));
    assert!(db.list_playlist_items("pl-1").expect("cascaded").is_empty());

    // Downloaded surahs
    db.record_downloaded_surah(&DownloadedSurah {
        reciter_id: "alafasy".to_owned(),
        rewayat_id: "hafs".to_owned(),
        surah_number: 18,
        local_path: "/data/audio/alafasy/018.mp3".to_owned(),
        file_size_bytes: 12_345_678,
        downloaded_at_ms: 5000,
    })
    .expect("record dl");
    let dl = db
        .get_downloaded_surah("alafasy", "hafs", 18)
        .expect("get dl")
        .expect("exists");
    assert_eq!(dl.file_size_bytes, 12_345_678);
    assert_eq!(
        db.list_downloaded_surahs_for_reciter("alafasy")
            .expect("list reciter")
            .len(),
        1
    );
    assert!(
        db.remove_downloaded_surah("alafasy", "hafs", 18)
            .expect("rm dl")
    );

    // Concurrent Send + Sync access across threads
    let shared = Arc::new(db);
    let mut handles = Vec::new();
    for i in 1u16..=4 {
        let clone = Arc::clone(&shared);
        handles.push(std::thread::spawn(move || {
            let vk = VerseKey::new(1, i).expect("vk");
            clone
                .add_bookmark(&Bookmark {
                    id: format!("t-bm-{i}"),
                    verse_key: vk,
                    page_number: Some(1),
                    folder_id: None,
                    label: None,
                    created_at_ms: i64::from(i),
                    updated_at_ms: i64::from(i),
                })
                .expect("thread bookmark");
        }));
    }
    for h in handles {
        h.join().expect("join thread");
    }
    assert_eq!(shared.list_bookmarks().expect("threaded bms").len(), 4);

    drop(shared);
    cleanup_sqlite_files(&path);
}

#[test]
fn user_db_non_destructive_rn_v2_migration_and_idempotency() {
    let legacy_path = unique_temp_db("legacy_rn_v2");
    let v3_path = unique_temp_db("v3_target");
    cleanup_sqlite_files(&legacy_path);
    cleanup_sqlite_files(&v3_path);

    // Build a realistic RN v2 DB matching VerseAnnotationDatabaseService.ts + DatabaseService.ts
    {
        let legacy = Connection::open(&legacy_path).expect("create legacy db");
        legacy
            .execute_batch(
                "CREATE TABLE bookmarks (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL UNIQUE,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    created_at INTEGER NOT NULL,
                    rewayah_id TEXT
                 );
                 CREATE TABLE notes (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    content TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL,
                    verse_keys TEXT,
                    rewayah_id TEXT
                 );
                 CREATE TABLE highlights (
                    id TEXT PRIMARY KEY,
                    verse_key TEXT NOT NULL UNIQUE,
                    surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    rewayah_id TEXT
                 );
                 CREATE TABLE user_playlists (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    description TEXT,
                    color TEXT NOT NULL,
                    created_at INTEGER NOT NULL,
                    updated_at INTEGER NOT NULL
                 );
                 CREATE TABLE playlist_items (
                    id TEXT PRIMARY KEY,
                    playlist_id TEXT NOT NULL,
                    surah_id TEXT NOT NULL,
                    reciter_id TEXT NOT NULL,
                    rewayat_id TEXT,
                    order_index INTEGER NOT NULL,
                    added_at INTEGER NOT NULL
                 );

                 INSERT INTO bookmarks VALUES
                    ('b1', '2:255', 2, 255, 1700000001, 'hafs'),
                    ('b2', '18:10', 18, 10, 1700000002, 'warsh'),
                    ('b_bad', '999:999', 999, 999, 1700000003, 'hafs');
                 INSERT INTO notes VALUES
                    ('n1', '2:255', 2, 255, 'Greatest verse', 1700000010, 1700000020, '2:255,2:256', 'hafs');
                 INSERT INTO highlights VALUES
                    ('h1', '1:1', 1, 1, 'yellow', 1700000030, 'hafs'),
                    ('h2', '1:2', 1, 2, '#AABBCC', 1700000031, 'hafs');
                 INSERT INTO user_playlists VALUES
                    ('p1', 'Friday Kahf', 'Weekly', '#004D40', 1700000040, 1700000045);
                 INSERT INTO playlist_items VALUES
                    ('pi1', 'p1', '18', 'rec-1', 'hafs', 0, 1700000041);",
            )
            .expect("seed legacy rn v2");
    }

    let bytes_before = std::fs::read(&legacy_path).expect("read legacy bytes before");

    let user_db = UserDb::open(&v3_path).expect("open v3 UserDb");
    assert!(!user_db.is_v2_migration_completed().expect("not yet"));

    let report1 = user_db
        .migrate_from_rn_v2(&legacy_path)
        .expect("first v2 migration");
    assert_eq!(report1.bookmarks_imported, 2);
    assert_eq!(report1.notes_imported, 1);
    assert_eq!(report1.highlights_imported, 2);
    assert_eq!(report1.playlists_imported, 1);
    assert_eq!(report1.playlist_items_imported, 1);
    assert_eq!(report1.skipped_invalid, 1);
    assert!(user_db.is_v2_migration_completed().expect("completed"));

    // Non-destructive proof: legacy file bytes are 100% identical!
    let bytes_after = std::fs::read(&legacy_path).expect("read legacy bytes after");
    assert_eq!(bytes_before, bytes_after);

    // Verify migrated records & color normalization
    let hls = user_db.highlights_for_surah(1).expect("migrated hl");
    assert_eq!(hls.len(), 2);
    assert_eq!(hls[0].color_hex, "#FFF3B0"); // yellow -> canonical hex
    assert_eq!(hls[1].color_hex, "#AABBCC"); // hex preserved verbatim

    let note = user_db.get_note("n1").expect("note").expect("exists");
    assert_eq!(note.body, "Greatest verse");
    assert!(note.tags.contains(&"rewayah:hafs".to_owned()));
    assert!(note.tags.contains(&"verse:2:256".to_owned()));

    let pls = user_db.list_playlists().expect("playlists");
    assert_eq!(pls.len(), 1);
    assert_eq!(pls[0].item_count, 1);

    // Second run is 100% idempotent (0 duplicates imported)
    let report2 = user_db
        .migrate_from_rn_v2(&legacy_path)
        .expect("second migration");
    assert_eq!(report2.bookmarks_imported, 0);
    assert_eq!(report2.notes_imported, 0);
    assert_eq!(report2.highlights_imported, 0);
    assert_eq!(report2.playlists_imported, 0);
    assert_eq!(report2.playlist_items_imported, 0);
    assert_eq!(user_db.list_bookmarks().expect("no dup bms").len(), 2);

    drop(user_db);
    cleanup_sqlite_files(&legacy_path);
    cleanup_sqlite_files(&v3_path);
}
