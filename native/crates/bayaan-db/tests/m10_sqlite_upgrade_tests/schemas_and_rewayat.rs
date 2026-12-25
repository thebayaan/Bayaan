// @ai-generated
//! Older database schemas, rewayah ids, merged reciters and media files.

use super::*;

// ── Test 3: Schema Evolution Variants Across All 8 SQLite DBs ───────────────

#[test]
fn all_eight_sqlite_dbs_schema_evolution_variants_and_strict_v3_v4_timestamp_exclusion()
-> TestResult {
    let sandbox = TempSandbox::new("schema_evolution")?;

    // 1. verse-annotations.db: pre-v2.3 (no rewayah_id), split-verse S:A:W anchor, AND non-empty orphan `notes_new`!
    let ann_path = sandbox.path().join("verse-annotations.db");
    {
        let conn = must_ok(Connection::open(&ann_path), "create ann")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE bookmarks (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, created_at INTEGER NOT NULL);
                 CREATE TABLE highlights (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL UNIQUE, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, color TEXT NOT NULL, created_at INTEGER NOT NULL);
                 CREATE TABLE notes (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
                 CREATE TABLE notes_new (id TEXT PRIMARY KEY, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, content TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
                 INSERT INTO bookmarks VALUES ('bm-split', '2:1:3', 2, 1, 1700000000);
                 INSERT INTO highlights VALUES ('hl-1', '2:1:3', 2, 1, 'purple', 1700000000);
                 INSERT INTO notes VALUES ('n-main', '1:1', 1, 1, 'Main table note', 1700000000, 1700000001);
                 INSERT INTO notes_new VALUES ('n-main', '1:1', 1, 1, 'Duplicate id in orphan', 1700000000, 1700000001);
                 INSERT INTO notes_new VALUES ('n-orphan-only', '3:7', 3, 7, 'Recovered from orphan notes_new!', 1700000002, 1700000003);",
            ),
            "seed ann",
        )?;
    }

    // 2. playlists.db: old schema WITHOUT `user_recitation_id` + RECITER_MERGES!
    let pl_path = sandbox.path().join("playlists.db");
    {
        let conn = must_ok(Connection::open(&pl_path), "create pl")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE user_playlists (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT, color TEXT NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL);
                 CREATE TABLE playlist_items (id TEXT PRIMARY KEY, playlist_id TEXT NOT NULL, surah_id TEXT NOT NULL, reciter_id TEXT NOT NULL, rewayat_id TEXT, order_index INTEGER NOT NULL, added_at INTEGER NOT NULL);
                 INSERT INTO user_playlists VALUES ('pl-old', 'Old Schema', NULL, '#10B981', 1700000000, 1700000000);
                 INSERT INTO playlist_items VALUES ('pi-merged', 'pl-old', '18', '{MERGED_FROM_ID}', 'hadr', 0, 1700000001);"
            )),
            "seed pl",
        )?;
    }

    // 3. adhkar.db: composite `<superId>:<dhikrId>` + seconds timestamp
    let adhkar_path = sandbox.path().join("adhkar.db");
    {
        let conn = must_ok(Connection::open(&adhkar_path), "create adhkar")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER);
                 CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER DEFAULT 0, last_updated INTEGER);
                 INSERT INTO dhikr_favorites VALUES ('75', 1700000000);
                 INSERT INTO dhikr_counts VALUES ('morning-adhkar:75', 11, 1714521600000);
                 INSERT INTO dhikr_counts VALUES ('evening-adhkar:75', 7, 1714521600000);",
            ),
            "seed adhkar",
        )?;
    }

    // 4. uploads.db: old schema WITHOUT `style` and `recording_type` columns + RECITER_MERGES + legacy rewayah!
    let uploads_path = sandbox.path().join("uploads.db");
    {
        let conn = must_ok(Connection::open(&uploads_path), "create uploads")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE custom_reciters (id TEXT PRIMARY KEY, name TEXT NOT NULL, image_uri TEXT, created_at INTEGER NOT NULL);
                 CREATE TABLE uploaded_recitations (
                    id TEXT PRIMARY KEY, file_path TEXT NOT NULL, original_filename TEXT NOT NULL,
                    duration INTEGER, date_added INTEGER NOT NULL, type TEXT, surah_number INTEGER,
                    start_verse INTEGER, end_verse INTEGER, title TEXT, category TEXT,
                    reciter_id TEXT, custom_reciter_id TEXT, is_personal INTEGER DEFAULT 0, rewayah TEXT
                 );
                 INSERT INTO uploaded_recitations VALUES (
                    'up-old', '/old/Documents/user-recitations/abc.mp3', 'abc.mp3', 90, 1700000000,
                    'surah', 1, NULL, NULL, 'Old upload', NULL, '{MERGED_FROM_ID}', NULL, 0, 'shouba'
                 );"
            )),
            "seed uploads",
        )?;
    }

    // 5. recitation-log.db: test v1, v2, v3 (no `added`), and v4 (with `added=0` & `added=1`)!
    for ver in 1u8..=4u8 {
        let log_path = sandbox.path().join(format!("recitation-log-v{ver}.db"));
        {
            let conn = must_ok(Connection::open(&log_path), "create log")?;
            must_ok(
                conn.execute_batch(
                    "CREATE TABLE takes (
                        id TEXT PRIMARY KEY, purpose TEXT NOT NULL, started_at INTEGER NOT NULL,
                        ended_at INTEGER NOT NULL, hidden INTEGER NOT NULL, stop_reason TEXT NOT NULL,
                        ayat_count INTEGER NOT NULL, flag_count INTEGER NOT NULL, peek_count INTEGER NOT NULL,
                        stall_count INTEGER NOT NULL, payload TEXT NOT NULL
                     );
                     CREATE TABLE take_ayat (
                        take_id TEXT NOT NULL, ordinal INTEGER NOT NULL, surah INTEGER NOT NULL,
                        ayah INTEGER NOT NULL, recited INTEGER NOT NULL, hidden INTEGER NOT NULL,
                        flags INTEGER NOT NULL, peeks INTEGER NOT NULL, stalls INTEGER NOT NULL,
                        recited_at INTEGER NOT NULL, PRIMARY KEY (take_id, ordinal)
                     );
                     INSERT INTO takes VALUES ('t1', 'practice', 1750000000000, 1750000060000, 1, 'done', 1, 1, 0, 0, '{}');
                     INSERT INTO take_ayat VALUES ('t1', 0, 1, 1, 1, 1, 1, 0, 0, 1750000000000);",
                ),
                "seed log v1",
            )?;
            if ver >= 2 {
                must_ok(
                    conn.execute_batch(
                        "CREATE TABLE dismissed_flags (
                            key TEXT PRIMARY KEY, kind TEXT NOT NULL, surah INTEGER NOT NULL,
                            ayah INTEGER NOT NULL, word INTEGER NOT NULL, dismissed_at INTEGER NOT NULL
                         );
                         INSERT INTO dismissed_flags VALUES ('wrong:1:1:2', 'wrong', 1, 1, 2, 1750000061000);",
                    ),
                    "seed log v2",
                )?;
            }
            if ver == 3 {
                must_ok(
                    conn.execute_batch(
                        "CREATE TABLE word_results (
                            take_id TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL,
                            word INTEGER NOT NULL, result TEXT NOT NULL, kind TEXT, hidden INTEGER NOT NULL,
                            at INTEGER NOT NULL, PRIMARY KEY (take_id, surah, ayah, word)
                         );
                         INSERT INTO word_results VALUES ('t1', 1, 1, 2, 'mistake', 'wrong', 1, 1750000010000);",
                    ),
                    "seed log v3",
                )?;
            } else if ver == 4 {
                must_ok(
                    conn.execute_batch(
                        "CREATE TABLE word_results (
                            take_id TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL,
                            word INTEGER NOT NULL, result TEXT NOT NULL, kind TEXT, hidden INTEGER NOT NULL,
                            at INTEGER NOT NULL, added INTEGER NOT NULL DEFAULT 0,
                            PRIMARY KEY (take_id, surah, ayah, word, added)
                         );
                         INSERT INTO word_results VALUES ('t1', 1, 1, 2, 'correct', NULL, 1, 1750000010000, 0);
                         INSERT INTO word_results VALUES ('t1', 1, 1, 2, 'mistake', 'added', 1, 1750000011000, 1);",
                    ),
                    "seed log v4",
                )?;
            }
        }
        let db = must_ok(UserDb::open_in_memory(), "open mem db for log")?;
        let b = RnV2MigrationBundle {
            recitation_log_db: Some(log_path),
            migrated_at_ms: 1_792_000_000_000,
            ..Default::default()
        };
        let rep = must_ok(db.migrate_rn_v2_bundle(&b), "migrate log")?;
        assert_eq!(rep.recitation_takes_imported, 1, "v{ver} takes");
        assert_eq!(rep.recitation_take_ayat_imported, 1, "v{ver} take_ayat");
        assert_eq!(
            rep.recitation_dismissed_flags_imported,
            usize::from(ver >= 2),
            "v{ver} dismissed"
        );
        assert_eq!(
            rep.recitation_word_results_imported,
            match ver {
                1 | 2 => 0,
                3 => 1,
                _ => 2,
            },
            "v{ver} word_results"
        );
        if ver == 4 {
            let wrs = must_ok(db.get_recitation_word_results(1, 1), "word results v4")?;
            assert_eq!(wrs.len(), 2);
            assert!(wrs.iter().any(|w| !w.added));
            assert!(wrs.iter().any(|w| w.added));
        }
        let v = must_ok(db.verify_rn_v2_migration(&b), "verify log")?;
        assert!(v.passed, "log v{ver} verify failed: {:?}", v.mismatches);
    }

    // 6. timestamps_v5.db (with partial uncommitted surah ignored!) + timestamps_v3/v4 strictly ignored!
    let ts_v5_path = sandbox.path().join("timestamps_v5.db");
    let ts_v3_path = sandbox.path().join("timestamps_v3.db");
    let ts_v4_path = sandbox.path().join("timestamps_v4.db");
    for p in [&ts_v5_path, &ts_v3_path, &ts_v4_path] {
        let conn = must_ok(Connection::open(p), "create ts")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE ayah_timestamps (
                    rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL,
                    timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL,
                    PRIMARY KEY (rewayat_id, surah_number, ayah_number)
                 );
                 CREATE TABLE cached_surahs (
                    rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, source TEXT NOT NULL,
                    fetched_at INTEGER NOT NULL, PRIMARY KEY (rewayat_id, surah_number)
                 );
                 -- Committed surah 1 (includes ayah 0 Basmala pre-roll + legacy 'mp3quran' source, no data_version col)
                 INSERT INTO cached_surahs VALUES ('rw-1', 1, 'mp3quran', 1750000000000);
                 INSERT INTO ayah_timestamps VALUES ('rw-1', 1, 0, 0, 3500, 3500);
                 INSERT INTO ayah_timestamps VALUES ('rw-1', 1, 1, 3500, 8000, 4500);
                 -- Uncommitted partial write for surah 2 (NO cached_surahs row -> MUST BE IGNORED!)
                 INSERT INTO ayah_timestamps VALUES ('rw-1', 2, 1, 0, 5000, 5000);",
            ),
            "seed ts",
        )?;
    }

    // Verify timestamps_v3.db & timestamps_v4.db are STRICTLY IGNORED even if explicitly passed!
    for legacy_ts in [&ts_v3_path, &ts_v4_path] {
        let db = must_ok(UserDb::open_in_memory(), "mem db for v3/v4")?;
        let b = RnV2MigrationBundle {
            timestamps_v5_db: Some(legacy_ts.clone()),
            migrated_at_ms: 1_792_000_000_000,
            ..Default::default()
        };
        let rep = must_ok(db.migrate_rn_v2_bundle(&b), "migrate v3/v4")?;
        assert_eq!(rep.timestamps_cached_surahs_imported, 0);
        assert_eq!(rep.timestamps_ayahs_imported, 0);
        assert_eq!(must_ok(db.count_migrated_timestamp_ayahs(), "cnt")?, 0);
    }

    // 7. tafaseer.db schema_version = 0 (WITHOUT group_verse_key, from_ayah, to_ayah columns!)
    let taf_path = sandbox.path().join("tafaseer.db");
    {
        let conn = must_ok(Connection::open(&taf_path), "create taf v0")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE tafseer_metadata (
                    identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL,
                    language TEXT NOT NULL, direction TEXT NOT NULL DEFAULT 'rtl',
                    downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL DEFAULT 0
                 );
                 CREATE TABLE tafaseer (
                    identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL, text TEXT NOT NULL,
                    PRIMARY KEY (identifier, verse_key)
                 );
                 INSERT INTO tafseer_metadata VALUES ('169', 'ابن كثير', 'Ibn Kathir', 'ar', 'rtl', 1750000000000, 1);
                 INSERT INTO tafaseer VALUES ('169', '1:1', 1, 1, 'Tafsir v0 text');",
            ),
            "seed taf v0",
        )?;
    }

    // 8. translations.db
    let tr_path = sandbox.path().join("translations.db");
    {
        let conn = must_ok(Connection::open(&tr_path), "create tr")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE translation_metadata (
                    identifier TEXT PRIMARY KEY, name TEXT NOT NULL, english_name TEXT NOT NULL,
                    language TEXT NOT NULL, direction TEXT NOT NULL DEFAULT 'ltr',
                    downloaded_at INTEGER NOT NULL, verse_count INTEGER NOT NULL DEFAULT 0
                 );
                 CREATE TABLE translations (
                    identifier TEXT NOT NULL, verse_key TEXT NOT NULL, surah_number INTEGER NOT NULL,
                    ayah_number INTEGER NOT NULL, text TEXT NOT NULL,
                    PRIMARY KEY (identifier, verse_key)
                 );
                 INSERT INTO translation_metadata VALUES ('saheeh', 'Saheeh', 'Saheeh International', 'en', 'ltr', 1750000000000, 1);
                 INSERT INTO translations VALUES ('saheeh', '1:1', 1, 1, 'In the name of Allah');",
            ),
            "seed tr",
        )?;
    }

    let bundle = RnV2MigrationBundle {
        verse_annotations_db: Some(ann_path),
        playlists_db: Some(pl_path),
        adhkar_db: Some(adhkar_path),
        uploads_db: Some(uploads_path),
        timestamps_v5_db: Some(ts_v5_path),
        tafaseer_db: Some(taf_path),
        translations_db: Some(tr_path),
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };

    let user_db = must_ok(UserDb::open_in_memory(), "open mem UserDb")?;
    let report = must_ok(
        user_db.migrate_rn_v2_bundle(&bundle),
        "migrate all 8 evolution",
    )?;

    // Check split-verse anchor + orphan notes_new preservation!
    assert_eq!(report.bookmarks_imported, 1);
    assert_eq!(report.highlights_imported, 1);
    assert_eq!(report.notes_imported, 2); // n-main + n-orphan-only (duplicate skipped!)
    let bms = must_ok(user_db.list_flat_bookmarks(), "bms")?;
    assert_eq!(bms[0].verse_key, "2:1:3");
    assert_eq!(bms[0].rewayah_id, RewayahId::Hafs);

    // Check playlists + uploads RECITER_MERGES & rewayah normalization!
    let pl_tracks = must_ok(user_db.list_playlist_tracks("pl-old"), "pl tracks")?;
    assert_eq!(pl_tracks.len(), 1);
    assert_eq!(pl_tracks[0].reciter_id, MERGED_TO_ID);

    let up = must_some(
        must_ok(user_db.get_user_upload("up-old"), "get upload")?,
        "upload exists",
    )?;
    assert_eq!(up.reciter_id.as_deref(), Some(MERGED_TO_ID));
    assert_eq!(up.rewayah.as_deref(), Some("shubah"));
    assert_eq!(up.local_path, "abc.mp3");
    assert_eq!(up.duration_ms, Some(90_000));

    // Check timestamps_v5: ONLY the committed surah (2 ayahs: 0 and 1), NOT the partial surah 2!
    assert_eq!(report.timestamps_cached_surahs_imported, 1);
    assert_eq!(report.timestamps_ayahs_imported, 2);
    assert_eq!(
        must_ok(user_db.count_migrated_timestamp_cached_surahs(), "cs")?,
        1
    );
    assert_eq!(must_ok(user_db.count_migrated_timestamp_ayahs(), "ay")?, 2);

    // Check offline editions in offline_downloads too
    let taf_packs = must_ok(
        user_db.list_download_packs(Some(DownloadPackKind::Tafseer), None),
        "taf packs",
    )?;
    assert_eq!(taf_packs.len(), 1);
    let tr_packs = must_ok(
        user_db.list_download_packs(Some(DownloadPackKind::Translation), None),
        "tr packs",
    )?;
    assert_eq!(tr_packs.len(), 1);

    let verify = must_ok(user_db.verify_rn_v2_migration(&bundle), "verify evolution")?;
    assert!(
        verify.passed,
        "evolution verify failed: {:?}",
        verify.mismatches
    );

    Ok(())
}

// ── Test 4: ALL 8 Rewayah Migrations, RECITER_MERGES, DB Classification & Media Continuity ──

#[test]
fn rewayah_all_8_migrations_reciter_merges_and_media_continuity_audit() -> TestResult {
    // 1. All 8 persisted rewayah ID migrations + unknown_fallback
    assert_eq!(REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8.len(), 8);
    for (legacy, expected) in REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8 {
        assert_eq!(migrate_persisted_rewayah_id(legacy), expected);
        assert_eq!(
            migrate_persisted_rewayah_id(&legacy.to_uppercase()),
            expected
        );
    }
    assert_eq!(migrate_persisted_rewayah_id(""), REWAYAH_UNKNOWN_FALLBACK);
    assert_eq!(
        migrate_persisted_rewayah_id("unknown-rewayah-slug"),
        REWAYAH_UNKNOWN_FALLBACK
    );

    // 2. RECITER_MERGES exact, prefixed, array dedup, object collision, MP3 filename preservation
    assert_eq!(RECITER_MERGES.len(), 1);
    assert_eq!(canonical_reciter_id(MERGED_FROM_ID), MERGED_TO_ID);
    assert_eq!(remap_reciter_string("yaser-salamah"), "yasser-salamah");
    assert_eq!(remap_reciter_string("Yaser Salamah"), "Yasser Salamah");
    assert_eq!(
        remap_reciter_string(&format!("{MERGED_FROM_ID}-1-123")),
        format!("{MERGED_TO_ID}-1-123")
    );
    assert_eq!(
        remap_reciter_string(&format!("{MERGED_FROM_ID}:36")),
        format!("{MERGED_TO_ID}:36")
    );
    // CRITICAL: MP3 filename containing fromId elsewhere MUST NOT be rewritten!
    let mp3_filename = format!("001_{MERGED_FROM_ID}_123.mp3");
    assert_eq!(remap_reciter_string(&mp3_filename), mp3_filename);

    let (deduped, changed) =
        remap_merged_reciter_value(&json!([MERGED_FROM_ID, MERGED_TO_ID, "other"]));
    assert!(changed);
    assert_eq!(deduped, json!([MERGED_TO_ID, "other"]));

    // Object key collision preserves existing target entry
    let (obj_mapped, obj_changed) = remap_merged_reciter_value(&json!({
        MERGED_FROM_ID: "old_val",
        MERGED_TO_ID: "keep_existing"
    }));
    assert!(obj_changed);
    assert_eq!(obj_mapped, json!({ MERGED_TO_ID: "keep_existing" }));

    // Analytics daily reciters sums milliseconds
    let (agg, agg_changed) = remap_analytics_daily_reciters(&json!({
        "date": "2026-10-07",
        "reciters": { MERGED_FROM_ID: 12_000, MERGED_TO_ID: 8_000 }
    }));
    assert!(agg_changed);
    assert_eq!(agg["reciters"][MERGED_TO_ID], 20_000);
    assert!(agg["reciters"].get(MERGED_FROM_ID).is_none());

    // 3. Bundled & retired SQLite classification
    assert_eq!(
        classify_legacy_sqlite_db("timestamps_v5.db"),
        LegacySqliteDbClass::UserMigratable
    );
    assert_eq!(
        classify_legacy_sqlite_db("timestamps_v3.db"),
        LegacySqliteDbClass::RetiredLegacy
    );
    assert_eq!(
        classify_legacy_sqlite_db("timestamps_v4.db"),
        LegacySqliteDbClass::RetiredLegacy
    );
    assert_eq!(
        classify_legacy_sqlite_db("dk_layout.1a2b3c4d.db"),
        LegacySqliteDbClass::RetiredLegacy
    );
    assert_eq!(
        classify_legacy_sqlite_db("irab-v1.db"),
        LegacySqliteDbClass::RetiredLegacy
    );
    assert_eq!(
        classify_legacy_sqlite_db("dk_words.1a2b3c4d.db"),
        LegacySqliteDbClass::BundledReadOnly
    );
    assert_eq!(
        classify_legacy_sqlite_db("quran-search-v1.db"),
        LegacySqliteDbClass::BundledReadOnly
    );

    // 4. Media continuity read-only audit (MP3s, QCF v4 fonts, user-recitations/, Tilawa ONNX)
    let sandbox = TempSandbox::new("media_continuity")?;
    let docs = sandbox.path().join("Documents");
    let qcf_dir = docs.join("qcf-fonts");
    let uploads_dir = docs.join("user-recitations");
    let models_dir = docs.join("models");
    for d in [&qcf_dir, &uploads_dir, &models_dir] {
        std::fs::create_dir_all(d).map_err(|e| format!("mkdir: {e}"))?;
    }

    let mp3_file = docs.join(&mp3_filename);
    let part_file = docs.join("002_reciter.mp3.part");
    let font_v4_1 = qcf_dir.join("p1-v4.ttf");
    let font_v4_604 = qcf_dir.join("p604-v4.ttf");
    let font_v2_old = qcf_dir.join("QCF2001.ttf");
    let upload_file = uploads_dir.join("rec1.mp3");
    let onnx_file = models_dir.join("tilawa_vad.onnx");

    let all_files: [(&PathBuf, &[u8]); 7] = [
        (&mp3_file, b"mp3-audio-payload"),
        (&part_file, b"partial"),
        (&font_v4_1, b"ttf-p1"),
        (&font_v4_604, b"ttf-p604"),
        (&font_v2_old, b"ttf-v2"),
        (&upload_file, b"upload-audio"),
        (&onnx_file, b"onnx-weights"),
    ];
    let mut hashes_before = Vec::new();
    for (p, data) in all_files {
        std::fs::write(p, data).map_err(|e| format!("write {}: {e}", p.display()))?;
        hashes_before.push((p.clone(), sha256_file(p)?));
    }

    let media = inspect_media_continuity(
        &docs,
        None,
        &["rec1.mp3".to_owned(), "missing_upload.mp3".to_owned()],
    );
    assert_eq!(media.downloaded_mp3_files_found, 1);
    assert_eq!(
        media.downloaded_mp3_total_bytes,
        b"mp3-audio-payload".len() as u64
    );
    assert_eq!(media.stale_part_files_detected, 1);
    assert_eq!(media.qcf_v4_fonts_preserved, 2);
    assert_eq!(media.legacy_qcf_v2_fonts_detected, 1);
    assert_eq!(media.user_recitation_files_found, 1);
    assert_eq!(media.tilawa_onnx_models_found, 1);
    assert_eq!(
        media.missing_tracked_upload_files,
        vec!["missing_upload.mp3".to_owned()]
    );

    // Prove EVERY media file stayed byte-for-byte untouched!
    for (p, before) in hashes_before {
        assert_eq!(sha256_file(&p)?, before);
    }

    Ok(())
}
