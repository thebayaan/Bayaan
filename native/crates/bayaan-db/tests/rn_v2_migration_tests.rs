//! End-to-end non-destructive React Native v2 -> Bayaan 4.0 migration tests.
//!
//! Verifies byte-for-byte immutability of every legacy SQLite file (`verse-annotations.db`,
//! `playlists.db`, `adhkar.db`, `uploads.db`, Android `RKStorage`), accurate import of
//! bookmarks, notes, highlights, reading progress, listening history, playlists, uploads,
//! adhkar, downloads, khatmah, and preferences, plus strict idempotency & preservation of
//! existing Bayaan 4.0 records.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::atomic::{AtomicU64, Ordering};

use bayaan_db::{DownloadPackKind, RnV2MigrationBundle, UserDb};
use bayaan_models::{RewayahId, VerseKey};
use rusqlite::Connection;

static SEQ: AtomicU64 = AtomicU64::new(0);

fn temp_file(tag: &str) -> PathBuf {
    let n = SEQ.fetch_add(1, Ordering::Relaxed);
    std::env::temp_dir().join(format!("bayaan_rn_mig_{tag}_{}_{n}.db", std::process::id()))
}

fn cleanup(path: &PathBuf) {
    let _ = std::fs::remove_file(path);
    let _ = std::fs::remove_file(format!("{}-wal", path.display()));
    let _ = std::fs::remove_file(format!("{}-shm", path.display()));
}

#[test]
fn full_rn_v2_bundle_migration_is_non_destructive_and_idempotent() {
    let annotations_path = temp_file("annotations");
    let playlists_path = temp_file("playlists");
    let adhkar_path = temp_file("adhkar");
    let uploads_path = temp_file("uploads");
    let rk_storage_path = temp_file("rk_storage");
    let target_v4_path = temp_file("v4_user");

    for p in [
        &annotations_path,
        &playlists_path,
        &adhkar_path,
        &uploads_path,
        &rk_storage_path,
        &target_v4_path,
    ] {
        cleanup(p);
    }

    // 1. Seed legacy verse-annotations.db
    {
        let conn = Connection::open(&annotations_path).expect("annotations");
        conn.execute_batch(
            "CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);
             CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, verse_keys TEXT, rewayah_id TEXT);
             CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL, rewayah_id TEXT);
             INSERT INTO bookmarks VALUES ('b1', '2:255', 2, 255, 1700000001000, 'hafs');
             INSERT INTO notes VALUES ('n1', '18:10', 18, 10, 'Mercy dua', 1700000002000, 1700000003000, '18:10,18:11', 'warsh');
             INSERT INTO highlights VALUES ('h1', '1:1', 1, 1, 'green', 1700000004000, 'hafs');",
        )
        .expect("seed annotations");
    }

    // 2. Seed legacy playlists.db (with user_recitation_id column)
    {
        let conn = Connection::open(&playlists_path).expect("playlists");
        conn.execute_batch(
            "CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
             CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL, user_recitation_id TEXT);
             INSERT INTO user_playlists VALUES ('pl1', 'Jumuah', 'Friday surahs', '#059669', 1700000010000, 1700000015000);
             INSERT INTO playlist_items VALUES ('pi1', 'pl1', '18', 'rec-alafasy', 'hafs-1', 0, 1700000011000, NULL);
             INSERT INTO playlist_items VALUES ('pi2', 'pl1', '0', 'upload', NULL, 1, 1700000012000, 'up-1');",
        )
        .expect("seed playlists");
    }

    // 3. Seed legacy adhkar.db
    {
        let conn = Connection::open(&adhkar_path).expect("adhkar");
        conn.execute_batch(
            "CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER);
             CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER DEFAULT 0, last_updated INTEGER);
             INSERT INTO dhikr_favorites VALUES ('75', 1700000000);
             INSERT INTO dhikr_counts VALUES ('morning-adhkar:75', 3, 1714521600000);",
        )
        .expect("seed adhkar");
    }

    // 4. Seed legacy uploads.db
    {
        let conn = Connection::open(&uploads_path).expect("uploads");
        conn.execute_batch(
            "CREATE TABLE custom_reciters (id TEXT PRIMARY KEY, name TEXT NOT NULL, image_uri TEXT, created_at INTEGER NOT NULL);
             CREATE TABLE uploaded_recitations (
                id TEXT PRIMARY KEY, file_path TEXT NOT NULL, original_filename TEXT NOT NULL,
                duration REAL, date_added INTEGER NOT NULL, type TEXT, surah_number INTEGER,
                start_verse INTEGER, end_verse INTEGER, title TEXT, category TEXT,
                reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER DEFAULT 0,
                rewayah TEXT, style TEXT, recording_type TEXT
             );
             INSERT INTO custom_reciters VALUES ('cr-1', 'Local Imam', NULL, 1700000020000);
             INSERT INTO uploaded_recitations VALUES (
                'up-1', 'up1.mp3', 'taraweeh.mp3', 245.5, 1700000021000, 'surah', 19,
                1, 15, 'Taraweeh Maryam', NULL, NULL, 'cr-1', 1, 'hafs', 'murattal', 'salah'
             );",
        )
        .expect("seed uploads");
    }

    // 5. Seed legacy Android RKStorage SQLite DB (catalystLocalStorage)
    {
        let conn = Connection::open(&rk_storage_path).expect("rk_storage");
        conn.execute_batch("CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);")
            .expect("create rk");

        let mushaf_settings = serde_json::json!({
            "state": {
                "showTranslation": true,
                "showTajweed": true,
                "mushafRenderer": "dk_v2",
                "selectedTranslationId": "clear-quran",
                "rewayah": "qaloon",
                "lightThemeId": "sepia",
                "recentPages": [
                    { "surahId": 18, "page": 293, "timestamp": 1700000050000_i64 },
                    { "surahId": 2, "page": 42, "timestamp": 1700000040000_i64 }
                ]
            },
            "version": 1
        })
        .to_string();

        let recently_played = serde_json::json!({
            "state": {
                "recentTracks": [
                    {
                        "reciter": { "id": "rec-hussary", "name": "Al-Hussary" },
                        "surah": { "id": 36, "name": "Ya-Sin" },
                        "rewayatId": "rw-hafs",
                        "progress": 124.5,
                        "duration": 900.0,
                        "timestamp": 1700000060000_i64
                    }
                ]
            },
            "version": 0
        })
        .to_string();

        let fav_reciters = serde_json::json!(["rec-hussary", "rec-alafasy"]).to_string();
        let fav_timestamps = serde_json::json!({"rec-hussary": 1700000061000_i64}).to_string();

        let loved_tracks = serde_json::json!({
            "state": {
                "tracks": [
                    { "reciterId": "rec-hussary", "surahId": "67", "rewayatId": "rw-hafs", "timestamp": 1700000062000_i64 }
                ]
            }
        })
        .to_string();

        let downloads = serde_json::json!({
            "state": {
                "downloads": [
                    {
                        "reciterId": "rec-hussary",
                        "surahId": "36",
                        "rewayatId": "rw-hafs",
                        "filePath": "rec-hussary_036.mp3",
                        "fileSize": 8421000,
                        "downloadDate": 1700000063000_i64,
                        "status": "completed"
                    }
                ]
            }
        })
        .to_string();

        let tafseer_store = serde_json::json!({
            "state": { "selectedTafseerId": "16" },
            "version": 3
        })
        .to_string();

        for (k, v) in [
            ("mushaf-settings-storage", mushaf_settings),
            ("player-recently-played-storage", recently_played),
            ("favoriteReciters", fav_reciters),
            ("favoriteRecitersTimestamps", fav_timestamps),
            ("loved-tracks-store", loved_tracks),
            ("downloads-store", downloads),
            ("tafseer-store", tafseer_store),
            ("app-language", "\"ar\"".to_owned()),
        ] {
            conn.execute(
                "INSERT INTO catalystLocalStorage (key, value) VALUES (?1, ?2)",
                (k, v),
            )
            .expect("insert rk");
        }
    }

    // Snapshot raw bytes of all 5 legacy SQLite files before migration
    let legacy_paths = [
        &annotations_path,
        &playlists_path,
        &adhkar_path,
        &uploads_path,
        &rk_storage_path,
    ];
    let snapshots_before: Vec<Vec<u8>> = legacy_paths
        .iter()
        .map(|p| std::fs::read(p).expect("read before"))
        .collect();

    // Open Bayaan 4.0 UserDb & pre-populate one v4 preference that MUST NOT be overwritten
    let user_db = UserDb::open(&target_v4_path).expect("open v4 db");
    user_db
        .set_preference("mushaf.lightThemeId", "\"v4-parchment\"", 1800000000000)
        .expect("pre-existing v4 pref");

    let mut extra = BTreeMap::new();
    extra.insert("onboarding.completed".to_owned(), "true".to_owned());

    let bundle = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations_path.clone()),
        playlists_db: Some(playlists_path.clone()),
        adhkar_db: Some(adhkar_path.clone()),
        uploads_db: Some(uploads_path.clone()),
        android_rk_storage_db: Some(rk_storage_path.clone()),
        khatmah_json: Some(
            serde_json::json!({
                "id": "khatm-rn-1",
                "startedAt": "2026-04-01T00:00:00.000Z",
                "surahsCompleted": ["1", "2", "3"]
            })
            .to_string(),
        ),
        extra_preferences: extra,
        migrated_at_ms: 1750000000000,
        ..Default::default()
    };

    let report1 = user_db.migrate_rn_v2_bundle(&bundle).expect("migrate 1");
    assert_eq!(report1.bookmarks_imported, 1);
    assert_eq!(report1.notes_imported, 1);
    assert_eq!(report1.highlights_imported, 1);
    assert_eq!(report1.playlists_imported, 1);
    assert_eq!(report1.playlist_items_imported, 2);
    assert_eq!(report1.reading_progress_imported, 1);
    assert_eq!(report1.listening_history_imported, 1);
    assert_eq!(report1.favorite_reciters_imported, 2);
    assert_eq!(report1.favorite_surahs_imported, 1);
    assert_eq!(report1.favorite_adhkar_imported, 1);
    assert_eq!(report1.tasbih_counts_imported, 1);
    assert_eq!(report1.khatmah_plans_imported, 1);
    assert_eq!(report1.custom_reciters_imported, 1);
    assert_eq!(report1.user_uploads_imported, 1);
    assert_eq!(report1.downloads_imported, 1);
    assert!(report1.preferences_imported >= 7);
    assert_eq!(report1.skipped_invalid, 0);
    assert!(user_db.is_full_v2_migration_completed().expect("flag"));

    // Prove byte-for-byte non-destructiveness across ALL 5 legacy DBs!
    for (p, before) in legacy_paths.iter().zip(snapshots_before.iter()) {
        let after = std::fs::read(p).expect("read after");
        assert_eq!(before, &after, "legacy DB '{}' was mutated!", p.display());
    }

    // Verify migrated domain records
    let progress = user_db
        .get_reading_progress("default")
        .expect("progress")
        .expect("exists");
    assert_eq!(progress.last_page, 293);
    assert_eq!(progress.rewayah, RewayahId::Qalun); // pre-canonical 'qaloon' -> Qalun!

    // Existing v4 preference preserved (not overwritten by legacy 'sepia')
    assert_eq!(
        user_db
            .get_preference("mushaf.lightThemeId")
            .expect("pref")
            .as_deref(),
        Some("\"v4-parchment\"")
    );
    assert_eq!(
        user_db
            .get_preference("mushaf.selectedTranslationId")
            .expect("pref")
            .as_deref(),
        Some("\"clear-quran\"")
    );
    assert_eq!(
        user_db
            .get_preference("tafseer.selectedTafseerId")
            .expect("pref")
            .as_deref(),
        Some("\"16\"")
    );

    let last = user_db.last_listened().expect("last").expect("exists");
    assert_eq!(last.reciter_id, "rec-hussary");
    assert_eq!(last.surah_number, Some(36));
    assert_eq!(last.position_ms, 124_500); // 124.5s -> 124,500ms

    let upload = user_db
        .get_user_upload("up-1")
        .expect("upload")
        .expect("exists");
    assert_eq!(upload.duration_ms, Some(245_500));
    assert_eq!(upload.surah_number, Some(19));

    let tracks = user_db.list_playlist_tracks("pl1").expect("tracks");
    assert_eq!(tracks.len(), 2);
    // ORDER BY order_index DESC puts pi2 (order_index=1, upload up-1) first
    assert_eq!(tracks[0].user_recitation_id.as_deref(), Some("up-1"));
    assert_eq!(tracks[1].user_recitation_id, None);

    let dl_packs = user_db
        .list_download_packs(Some(DownloadPackKind::AudioSurah), None)
        .expect("downloads");
    assert_eq!(dl_packs.len(), 1);
    assert_eq!(dl_packs[0].total_bytes, 8_421_000);

    assert!(
        user_db
            .is_bookmarked(VerseKey {
                surah: 2,
                ayah: 255
            })
            .expect("bm")
    );

    // Idempotency proof: second run imports 0 duplicate rows across every category!
    let report2 = user_db.migrate_rn_v2_bundle(&bundle).expect("migrate 2");
    assert_eq!(report2, Default::default());

    drop(user_db);
    for p in [
        &annotations_path,
        &playlists_path,
        &adhkar_path,
        &uploads_path,
        &rk_storage_path,
        &target_v4_path,
    ] {
        cleanup(p);
    }
}
