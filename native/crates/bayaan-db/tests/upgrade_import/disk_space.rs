// @ai-generated
//! A nearly full disk, and the copies the import works on.

use super::*;

#[test]
fn staging_copies_can_be_removed_and_stay_removed() {
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        timestamps_v5_db: Some(sb.db("timestamps_v5.db", TIMESTAMPS_DDL)),
        tafaseer_db: Some(sb.db("tafaseer.db", &edition_ddl("tafseer_metadata", "tafaseer"))),
        ..bundle()
    };
    let db = UserDb::open(sb.path("user.db")).expect("user db");
    db.migrate_rn_v2_bundle(&b).expect("migrate");
    assert_eq!(db.count_migrated_tafaseer_verses().expect("n"), 1);
    let journal = db.list_migration_journal().expect("journal");
    db.clear_migrated_offline_staging().expect("clear");
    db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(db.count_migrated_tafaseer_verses().expect("n"), 0);
    assert_eq!(db.count_migrated_timestamp_ayahs().expect("n"), 0);
    assert_eq!(db.list_migration_journal().expect("journal"), journal);
    let report = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(report.passed, "{:?}", report.mismatches);
}

// ── A full disk ─────────────────────────────────────────────────────────────

/// The user database at `user.db`, unable to grow by more than `spare` pages, as on a nearly
/// full phone.
fn cramped_user_db(sb: &Sandbox, spare: i64) -> UserDb {
    let path = sb.path("user.db");
    UserDb::open(&path)
        .expect("schema")
        .list_migration_journal()
        .expect("journal tables");
    let conn = Connection::open(&path).expect("reopen");
    let pages: i64 = conn
        .query_row("PRAGMA page_count", [], |r| r.get(0))
        .expect("pages");
    conn.query_row(
        &format!("PRAGMA max_page_count = {}", pages + spare),
        [],
        |r| r.get::<_, i64>(0),
    )
    .expect("limit");
    UserDb::from_connection(conn).expect("user db")
}

/// 286 synthetic verses of 8,000 characters, about 2.3 MB, and one translation verse.
fn large_editions(sb: &Sandbox) -> (PathBuf, PathBuf) {
    let tafaseer = format!(
        "{}
         UPDATE tafseer_metadata SET verse_count = 286;
         DELETE FROM tafaseer;
         WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i + 1 FROM n WHERE i < 286)
         INSERT INTO tafaseer SELECT 't', '2:' || i, 2, i, printf('%.*c', 8000, 'x') FROM n;",
        edition_ddl("tafseer_metadata", "tafaseer")
    );
    (
        sb.db("tafaseer.db", &tafaseer),
        sb.db(
            "translations.db",
            &edition_ddl("translation_metadata", "translations"),
        ),
    )
}

#[test]
fn a_full_disk_skips_downloadable_content_and_keeps_user_data() {
    let sb = Sandbox::new();
    let (tafaseer_db, translations_db) = large_editions(&sb);
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 3)),
        timestamps_v5_db: Some(sb.db("timestamps_v5.db", TIMESTAMPS_DDL)),
        tafaseer_db: Some(tafaseer_db),
        translations_db: Some(translations_db),
        favorite_reciters_json: Some(json!(["rec-1"]).to_string()),
        loved_tracks_json: Some(
            json!({"state": {"tracks": [
                {"reciterId": "rec-1", "surahId": "1", "rewayatId": "rw-1"}
            ]}})
            .to_string(),
        ),
        downloads_json: Some(
            json!({"state": {"downloads": [
                {"reciterId": "rec-1", "surahId": "2", "rewayatId": "rw-1", "status": "completed"}
            ]}})
            .to_string(),
        ),
        ..bundle()
    };
    let before = files(&sb.0);

    {
        let db = cramped_user_db(&sb, 120);
        let report = db.migrate_rn_v2_bundle(&b).expect("migrate");
        assert_eq!(report.bookmarks_imported, 3);
        assert_eq!(report.favorite_reciters_imported, 1);
        assert_eq!(report.favorite_surahs_imported, 1);
        assert_eq!(report.downloads_imported, 1);
        assert_eq!(report.timestamps_ayahs_imported, 1);
        // The stage was rolled back as a whole.
        assert_eq!(report.tafaseer_verses_imported, 0);
        assert_eq!(report.translation_verses_imported, 0);
        assert_eq!(db.count_migrated_tafaseer_verses().expect("verses"), 0);
        assert!(
            db.list_migrated_tafseer_editions()
                .expect("editions")
                .is_empty()
        );
        assert!(db.is_full_v2_migration_completed().expect("completed"));
        assert_eq!(skipped(&db), ["tafaseer.db", "translations.db"]);
        let journal = db.list_migration_journal().expect("journal");
        assert_eq!(journal.len(), 10);
        assert!(journal.iter().all(|e| e.status == "completed"));
        let verification = db.verify_rn_v2_migration(&b).expect("verify");
        assert!(verification.passed, "{:?}", verification.mismatches);
        assert_eq!(category(&verification, "downloaded_surahs"), (1, 1, true));
    }
    assert_eq!(files(&sb.0).get("tafaseer.db"), before.get("tafaseer.db"));

    // With room again, a later run brings the skipped content over.
    let db = UserDb::open(sb.path("user.db")).expect("user db");
    let report = db.migrate_rn_v2_bundle(&b).expect("rerun");
    assert_eq!(report.tafaseer_verses_imported, 286);
    assert_eq!(report.translation_verses_imported, 1);
    let verification = db.verify_rn_v2_migration(&b).expect("verify");
    assert!(verification.passed, "{:?}", verification.mismatches);
    assert_eq!(category(&verification, "tafaseer_verses"), (286, 286, true));
}

#[test]
fn a_full_disk_while_user_data_is_written_is_an_error() {
    let sb = Sandbox::new();
    let b = RnV2MigrationBundle {
        verse_annotations_db: Some(annotations(&sb, 286)),
        ..bundle()
    };
    let db = cramped_user_db(&sb, 2);
    let error = db.migrate_rn_v2_bundle(&b).expect_err("no room");
    assert!(
        error.to_string().contains("database or disk is full"),
        "{error}"
    );
    assert!(!db.is_full_v2_migration_completed().expect("completed"));
    assert!(db.list_bookmarks().expect("bookmarks").is_empty());
}

#[test]
fn user_data_is_imported_before_the_downloadable_content() {
    let mut stages = Vec::new();
    user_db()
        .migrate_rn_v2_bundle_with_options(&bundle(), None, |p| {
            stages.push((p.stage_name, p.completed_stages));
        })
        .expect("migrate");
    let names: Vec<&str> = stages.iter().map(|(name, _)| name.as_str()).collect();
    assert_eq!(
        names[5..],
        [
            "key_value_and_mmkv",
            "widgets_and_app_group",
            "timestamps_cache",
            "offline_editions",
            "finalize",
            "finalize"
        ]
    );
    let completed: Vec<u32> = stages.iter().map(|(_, done)| *done).collect();
    assert_eq!(completed, (0..=10).collect::<Vec<u32>>());
}

#[test]
fn stage_checksums_cover_a_whole_file_read_in_pieces() {
    let sb = Sandbox::new();
    let path = annotations(&sb, 3);
    Connection::open(&path)
        .expect("open")
        .execute_batch(
            "CREATE TABLE padding (bytes BLOB); INSERT INTO padding VALUES (randomblob(300000));",
        )
        .expect("pad");
    let db = migrated(&RnV2MigrationBundle {
        verse_annotations_db: Some(path.clone()),
        ..bundle()
    });
    let whole = sha256_hex(&std::fs::read(&path).expect("read"));
    // Journals written by earlier builds must still be recognised.
    assert_eq!(
        db.migration_stage_checksum(MigrationStage::VerseAnnotations)
            .expect("checksum"),
        Some(sha256_hex(format!("verse_annotations:{whole}").as_bytes()))
    );
    assert_eq!(
        sha256_hex(&vec![b'a'; 1_000_000]),
        "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0"
    );
}
