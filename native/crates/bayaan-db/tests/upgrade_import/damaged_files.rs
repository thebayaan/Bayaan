// @ai-generated
//! Old files that are damaged, locked or half written.

use super::*;

#[test]
fn damaged_caches_do_not_block_user_data() {
    let sb = Sandbox::new();
    let damaged = |name: &str| {
        std::fs::write(sb.path(name), [0xFFu8; 4096]).expect("damage");
        Some(sb.path(name))
    };
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 1)),
        timestamps_v5_db: damaged("timestamps_v5.db"),
        tafaseer_db: damaged("tafaseer.db"),
        translations_db: Some(sb.db(
            "translations.db",
            &edition_ddl("translation_metadata", "translations"),
        )),
        favorite_reciters_json: Some(json!(["rec-1"]).to_string()),
        ..bundle()
    };
    let before = files(&sb.0);
    let db = migrated(&b);

    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 1);
    assert_eq!(db.list_favorite_reciters().expect("reciters").len(), 1);
    // One damaged file does not take the other one's editions with it.
    assert_eq!(db.count_migrated_translation_verses().expect("verses"), 1);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
    let skipped = db
        .get_migration_meta("migration_v2_skipped_sources")
        .expect("meta")
        .expect("recorded");
    assert!(skipped.contains("tafaseer.db") && skipped.contains("timestamps_v5.db"));
    assert_eq!(files(&sb.0), before);

    let again = db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(again, Default::default());
}

#[test]
fn a_damaged_user_database_does_not_keep_the_rest_out() {
    let sb = Sandbox::new();
    let good = annotations(&sb, 3);
    let bad = sb.path("playlists.db");
    std::fs::write(&bad, [0xFFu8; 4096]).expect("damage");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(good),
        playlists_db: Some(bad.clone()),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 3);
    assert_eq!(skipped(&db), ["playlists.db"]);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
    assert_eq!(
        std::fs::read(&bad).expect("kept"),
        [0xFFu8; 4096],
        "the damaged file stays"
    );
}

#[test]
fn recordings_stay_when_their_old_list_is_damaged() {
    let sb = Sandbox::new();
    let list = sb.path("uploads.db");
    std::fs::write(&list, [0xFFu8; 4096]).expect("damage");
    let recordings = sb.path("user-recitations");
    std::fs::create_dir_all(&recordings).expect("mkdir");
    std::fs::write(recordings.join("mine.mp3"), b"audio").expect("recording");
    let orphans = |db: &UserDb| {
        let report = db.detect_orphan_upload_files(&recordings).expect("report");
        (report.orphan_paths.len(), report.orphan_bytes)
    };

    let damaged = migrated(&RnV2MigrationBundle {
        uploads_db: Some(list),
        ..bundle()
    });
    assert_eq!(skipped(&damaged), ["uploads.db"]);
    assert_eq!(orphans(&damaged), (0, 0));

    // A list that could be read names every recording, so the same file is a leftover then.
    assert_eq!(orphans(&migrated(&bundle())), (1, 5));
}

#[test]
fn damage_past_the_first_page_is_found() {
    let sb = Sandbox::new();
    let path = annotations(&sb, 2000);
    let mut bytes = std::fs::read(&path).expect("read");
    let from = bytes.len() / 2;
    bytes[from..].fill(0xFF);
    std::fs::write(&path, bytes).expect("damage");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(path),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(skipped(&db), ["verse-annotations.db"]);
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);
}

/// Another process holding the file is not damage: giving up would lose the user's data.
#[test]
fn a_locked_user_database_is_not_skipped() {
    let sb = Sandbox::new();
    let path = annotations(&sb, 2);
    let holder = Connection::open(&path).expect("open");
    holder
        .execute_batch("PRAGMA locking_mode = EXCLUSIVE; BEGIN EXCLUSIVE;")
        .expect("lock");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(path),
        ..bundle()
    };
    let db = user_db();
    assert!(db.migrate_rn_v2_bundle(&b).is_err());
    assert!(skipped(&db).is_empty());
    drop(holder);
    db.migrate_rn_v2_bundle(&b).expect("second try");
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 2);
}

#[test]
fn databases_left_mid_write_are_recovered_without_touching_them() {
    let sb = Sandbox::new();
    let timestamps = interrupted_write(&sb, "timestamps_v5.db", TIMESTAMPS_DDL, "cached_surahs");
    let rk = interrupted_write(
        &sb,
        "RKStorage",
        "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);
         INSERT INTO catalystLocalStorage VALUES ('favoriteReciters', '[\"rec-1\"]');",
        "catalystLocalStorage",
    );
    let marks = interrupted_write(
        &sb,
        "verse-annotations.db",
        &format!(
            "{ANNOTATIONS_DDL} INSERT INTO bookmarks VALUES ('b1', '2:1', 2, 1, 1750000000000);"
        ),
        "bookmarks",
    );
    // A read-only connection cannot roll these journals back.
    assert!(
        Connection::open_with_flags(&rk, rusqlite::OpenFlags::SQLITE_OPEN_READ_ONLY)
            .and_then(|c| c.query_row("SELECT COUNT(*) FROM sqlite_master", [], |_| Ok(())))
            .is_err()
    );
    let before = files(&sb.0);
    let b = RnV2MigrationBundle {
        timestamps_v5_db: Some(timestamps),
        android_rk_storage_db: Some(rk),
        verse_annotations_db: Some(marks),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(db.count_migrated_timestamp_cached_surahs().expect("ts"), 1);
    assert_eq!(db.list_favorite_reciters().expect("reciters").len(), 1);
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 1);
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);
    assert_eq!(files(&sb.0), before, "originals, and no copies left behind");
}

#[test]
fn damaged_key_value_storage_counts_as_empty() {
    let sb = Sandbox::new();
    std::fs::write(sb.path("RKStorage"), [0xFFu8; 4096]).expect("damage");
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 1)),
        android_rk_storage_db: Some(sb.path("RKStorage")),
        ..bundle()
    };
    let db = migrated(&b);
    assert_eq!(db.list_bookmarks().expect("bookmarks").len(), 1);
    assert!(db.verify_rn_v2_migration(&b).expect("verify").passed);

    let storage = sb.path("RCTAsyncLocalStorage_V1");
    std::fs::create_dir_all(&storage).expect("mkdir");
    std::fs::write(storage.join("manifest.json"), "{\"torn").expect("manifest");
    let ios = load_ios_rn_v2_bundle(
        &IosMigrationPaths {
            async_storage_dir: storage.to_string_lossy().into_owned(),
            ..Default::default()
        },
        NOW_MS,
    )
    .expect("a torn manifest does not stop the import");
    assert!(ios.async_storage_kv.is_empty());
    assert!(ios.unreadable_sources.contains_key("async_storage"));
}
