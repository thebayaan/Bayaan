// @ai-generated
//! The golden databases of released versions, and data already in the new app.

use super::*;

// ── Test 1: ALL 4 Golden Release Snapshots (v2.1.2, v2.2.1-first-launch, v2.2.1, v2.3.0) ──

#[test]
fn golden_release_snapshots_v2_1_2_through_v2_3_0_migrate_losslessly_and_non_destructively()
-> TestResult {
    let Some(golden_dir) = golden_root() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): develop-ref/test-fixtures/golden"
        );
        return Ok(());
    };
    // Pinned SHA-256 checksums from `user_migration_contract_reference.json[golden_sqlite_inventory]`
    let pinned_releases: [(&str, [(&str, &str); 6]); 4] = [
        (
            "v2.1.2",
            [
                (
                    "adhkar.db",
                    "47d8c34cefec2a243dc1c6f5681233980e29734c4780fa0a6118d216ce3568fb",
                ),
                (
                    "playlists.db",
                    "88b14c4348df6c116f1189b9b2aa7f1ffee6cadaeb938cef150f5f4711019af7",
                ),
                (
                    "tafaseer.db",
                    "44a140101df3c73cc50b7592ce01467b943b595727980a43d39a1cea9e140a1f",
                ),
                (
                    "translations.db",
                    "b0600885edf52f06179e7213a555e641de05d35e7a2d0d1dbcede13fb650cfc0",
                ),
                (
                    "uploads.db",
                    "42ea417d60e01dd721af9f20ff28dc7bec757a664342783121a1f367ad075abf",
                ),
                (
                    "verse-annotations.db",
                    "21693d0ab45537a9c61c194ad0ed5bc916b60ab3dfed3b3ed71bb7d6301bcbf1",
                ),
            ],
        ),
        (
            "v2.2.1-first-launch",
            [
                (
                    "adhkar.db",
                    "08212b79604e8cf1f6d9182f12787f3500e9e44cda8a39f05deab893cab2d4b2",
                ),
                (
                    "playlists.db",
                    "176c365255a99283f169a925b77d2fc4f1e0a079ba97f57dbe259b93cf84a11b",
                ),
                (
                    "tafaseer.db",
                    "c5d4dd12636ab235188b9a0d6637c47ecc941503263207cef37a06960cedba95",
                ),
                (
                    "translations.db",
                    "4d4fe3c296d0bb812474f31ff7571dac8fcb13094e58cb9d05fc49a89d05da9e",
                ),
                (
                    "uploads.db",
                    "1b4f4eb596338de854d12c94968b339db1e928661b849ef7761eb44c3c19daca",
                ),
                (
                    "verse-annotations.db",
                    "a5fe42c96f7f7951b0cff00cebd61e4c793be4fbd4a5f339fee05b8556fdeff7",
                ),
            ],
        ),
        (
            "v2.2.1",
            [
                (
                    "adhkar.db",
                    "9cac42d672cc8056523cf1ec7c5eeba57fb8b96effe5f099edcba0ea28aadf56",
                ),
                (
                    "playlists.db",
                    "3f95cc999960b9c337592a06bc181d237350f391e75c1d7f7e495c8099a5ebd1",
                ),
                (
                    "tafaseer.db",
                    "8a0a0c3df966a1a52fb766b7399aa3417b07b5c04f854053d7307835525adcb7",
                ),
                (
                    "translations.db",
                    "649357ee4894189fe41b8380bca5ef2abdb930fad68168831076031a4b6ef42f",
                ),
                (
                    "uploads.db",
                    "081a48e73ee3835348f5b4e578b953d15677433253d5ea3953e0b8388c9c2754",
                ),
                (
                    "verse-annotations.db",
                    "c4ea1dc70f77984ba92a42c3fea90ab2ab75765632287a5f32b48feef7e6071c",
                ),
            ],
        ),
        (
            "v2.3.0",
            [
                (
                    "adhkar.db",
                    "a97b46fae9f0f4a7a818b1ba084752d7f2a4969609dc95e86564682709b7f476",
                ),
                (
                    "playlists.db",
                    "40a3400eadde9ce74446486ffc341358e3a053b3f9483bac1ed674c7685b42ff",
                ),
                (
                    "tafaseer.db",
                    "08fd611f41a7cdeb7ce32416841d6bf3a3dd1526e80eac1127c7d9561447d1c4",
                ),
                (
                    "translations.db",
                    "fcd0ae7a63aa1f9a5ccc8e4af8075aa9a82650dec9b386e608fda8b77350ca1a",
                ),
                (
                    "uploads.db",
                    "b4e3aaf50d33ae7d86cbc51ec5151a181555d669980a999e74c45b6c8b70e734",
                ),
                (
                    "verse-annotations.db",
                    "e30326f59f0252927175c6fd6ef8346faf993709236c37dbc479334f8a7d2a09",
                ),
            ],
        ),
    ];

    for (version, expected_hashes) in pinned_releases {
        let sandbox = TempSandbox::new(&format!("golden_{}", version.replace('.', "_")))?;
        let sqlite_dir = sandbox.path().join("SQLite");
        let before_hashes = copy_golden_snapshot(&golden_dir, version, &sqlite_dir)?;

        // Confirm every copied golden DB matches pinned SHA-256 from contract reference
        for (db_name, pinned_sha) in expected_hashes {
            let actual = must_some(before_hashes.get(db_name), db_name)?;
            assert_eq!(
                actual, pinned_sha,
                "golden {version}/{db_name} sha256 diverged from pinned contract"
            );
        }

        // Plant bundled & retired decoy DBs in the same directory; discovery MUST skip all of them
        let decoy_names = [
            "timestamps_v3.db",
            "timestamps_v4.db",
            "irab-v1.db",
            "dk_layout.deadbeef.db",
            "dk_words.deadbeef.db",
            "dk_words_shouba.12345678.db",
            "dk_readings.abcdef01.db",
            "quran-search-v1.db",
            "qul_themes.db",
        ];
        let mut decoy_hashes = BTreeMap::new();
        for decoy in decoy_names {
            let p = sqlite_dir.join(decoy);
            std::fs::write(&p, format!("decoy:{decoy}"))
                .map_err(|e| format!("write decoy {decoy}: {e}"))?;
            decoy_hashes.insert(decoy.to_owned(), sha256_file(&p)?);
        }

        let discovered = discover_legacy_sqlite_dbs(&sqlite_dir);
        assert!(discovered.verse_annotations_db.is_some());
        assert!(discovered.playlists_db.is_some());
        assert!(discovered.adhkar_db.is_some());
        assert!(discovered.uploads_db.is_some());
        assert!(discovered.tafaseer_db.is_some());
        assert!(discovered.translations_db.is_some());
        assert!(discovered.timestamps_v5_db.is_none());
        assert_eq!(
            discovered.skipped_bundled_or_retired.len(),
            decoy_names.len()
        );

        let bundle = RnV2MigrationBundle {
            verse_annotations_db: discovered.verse_annotations_db,
            playlists_db: discovered.playlists_db,
            adhkar_db: discovered.adhkar_db,
            uploads_db: discovered.uploads_db,
            tafaseer_db: discovered.tafaseer_db,
            translations_db: discovered.translations_db,
            migrated_at_ms: 1_792_000_000_000,
            ..Default::default()
        };

        let target_path = sandbox.path().join("bayaan_user_v4.db");
        let user_db = must_ok(UserDb::open(&target_path), "open target UserDb")?;

        let report1 = must_ok(user_db.migrate_rn_v2_bundle(&bundle), "migrate golden")?;
        assert_eq!(report1.bookmarks_imported, 15, "{version} bookmarks");
        assert_eq!(report1.highlights_imported, 5, "{version} highlights");
        assert_eq!(report1.notes_imported, 6, "{version} notes");
        assert_eq!(report1.playlists_imported, 2, "{version} playlists");
        assert_eq!(
            report1.playlist_items_imported, 6,
            "{version} playlist_items"
        );
        assert_eq!(
            report1.favorite_adhkar_imported, 2,
            "{version} dhikr_favorites"
        );
        assert_eq!(report1.tasbih_counts_imported, 2, "{version} dhikr_counts");
        assert_eq!(
            report1.custom_reciters_imported, 1,
            "{version} custom_reciters"
        );
        assert_eq!(report1.user_uploads_imported, 3, "{version} user_uploads");
        assert_eq!(
            report1.tafaseer_editions_imported, 2,
            "{version} tafseer_metadata"
        );
        assert_eq!(
            report1.tafaseer_verses_imported, 12,
            "{version} tafaseer rows"
        );
        assert_eq!(
            report1.translation_editions_imported, 1,
            "{version} translation_metadata"
        );
        assert_eq!(
            report1.translation_verses_imported, 10,
            "{version} translations rows"
        );
        assert_eq!(report1.skipped_invalid, 0, "{version} zero skipped_invalid");

        // Verify rewayah canonicalization across all migrated bookmarks/notes/highlights
        let flat_bms = must_ok(user_db.list_flat_bookmarks(), "list_flat_bookmarks")?;
        assert_eq!(flat_bms.len(), 15, "{version} flat_bms len");
        if version == "v2.1.2" {
            // Pre-v2.3 schema has no rewayah_id column -> all backfilled to Hafs
            assert!(flat_bms.iter().all(|b| b.rewayah_id == RewayahId::Hafs));
        } else {
            // v2.2.1-first-launch had legacy slugs (shouba/bazzi/qumbul/qaloon/doori/soosi + NULL);
            // all must be remapped to canonical RewayahId variants!
            let slugs: BTreeSet<&str> = flat_bms
                .iter()
                .map(|b| b.rewayah_id.canonical_slug())
                .collect();
            for expected_slug in [
                "hafs",
                "warsh",
                "shubah",
                "al-bazzi",
                "qunbul",
                "qalun",
                "al-duri-abi-amr",
                "al-susi",
            ] {
                assert!(
                    slugs.contains(expected_slug),
                    "{version} missing canonical rewayah slug '{expected_slug}'"
                );
            }
        }

        // Verify multi-verse note (`2:1,2:2,2:3`) and Arabic + emoji note preserved verbatim
        let notes = must_ok(user_db.list_multi_verse_notes(), "list_multi_verse_notes")?;
        assert_eq!(notes.len(), 6, "{version} notes len");
        assert!(notes.iter().any(|n| {
            n.verse_key == "2:1"
                && n.verse_keys == vec!["2:1".to_owned(), "2:2".to_owned(), "2:3".to_owned()]
        }));
        assert!(
            notes
                .iter()
                .any(|n| n.verse_key == "114:1" && n.content.contains("🕋✨")),
            "{version} arabic+emoji note missing"
        );

        // Verify offline tafseer & translation editions preserved cleanly
        let taf_eds = must_ok(user_db.list_migrated_tafseer_editions(), "taf eds")?;
        assert_eq!(taf_eds.len(), 2);
        assert_eq!(
            must_ok(user_db.count_migrated_tafaseer_verses(), "taf cnt")?,
            12
        );
        let tr_eds = must_ok(user_db.list_migrated_translation_editions(), "tr eds")?;
        assert_eq!(tr_eds.len(), 1);
        assert_eq!(tr_eds[0].identifier, "en.itani");
        assert_eq!(
            must_ok(user_db.count_migrated_translation_verses(), "tr cnt")?,
            10
        );

        // Verify `verify_rn_v2_migration` PASSES with zero mismatches!
        let verify = must_ok(user_db.verify_rn_v2_migration(&bundle), "verify golden")?;
        assert!(
            verify.passed,
            "{version} verification failed: {:?}",
            verify.mismatches
        );
        assert!(verify.migration_completed);
        assert_eq!(verify.journal_stages_completed, MigrationStage::ALL.len());
        assert!(verify.mismatches.is_empty());

        // Verify byte-identical SHA-256 on ALL 6 original legacy DBs AND all decoy files!
        for (db_name, before_sha) in &before_hashes {
            let after_sha = sha256_file(&sqlite_dir.join(db_name))?;
            assert_eq!(
                before_sha, &after_sha,
                "golden {version}/{db_name} was mutated during migration!"
            );
        }
        for (decoy_name, before_sha) in &decoy_hashes {
            let after_sha = sha256_file(&sqlite_dir.join(decoy_name))?;
            assert_eq!(
                before_sha, &after_sha,
                "decoy {version}/{decoy_name} was mutated during migration!"
            );
        }

        // Verify repeated re-run idempotency: 2nd run = 0 duplicate rows, instant no-op!
        let report2 = must_ok(user_db.migrate_rn_v2_bundle(&bundle), "migrate golden 2nd")?;
        assert_eq!(
            report2,
            RnV2FullMigrationReport::default(),
            "{version} 2nd run must import 0 rows"
        );
        assert_eq!(must_ok(user_db.list_flat_bookmarks(), "bm 2nd")?.len(), 15);
        assert_eq!(
            must_ok(user_db.list_multi_verse_notes(), "notes 2nd")?.len(),
            6
        );
        assert_eq!(
            must_ok(user_db.list_annotated_highlights(), "hl 2nd")?.len(),
            5
        );
    }

    Ok(())
}

// ── Test 7: Post-Upgrade User Data Protection (Never Overwrite Existing Bayaan 4.0 Data) ──

#[test]
fn migration_never_overwrites_existing_bayaan_v4_user_data() -> TestResult {
    let Some(golden_dir) = golden_root() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): develop-ref/test-fixtures/golden"
        );
        return Ok(());
    };
    let sandbox = TempSandbox::new("preserve_v4")?;
    let sqlite_dir = sandbox.path().join("SQLite");
    let _ = copy_golden_snapshot(&golden_dir, "v2.3.0", &sqlite_dir)?;

    let db = must_ok(
        UserDb::open(sandbox.path().join("v4_existing.db")),
        "open db",
    )?;
    // Pre-populate a Bayaan 4.0 bookmark on 1:1 and preference before upgrading
    must_ok(
        db.add_bookmark(&bayaan_models::Bookmark {
            id: "v4-native-bm-1".to_owned(),
            verse_key: VerseKey { surah: 1, ayah: 1 },
            page_number: Some(1),
            folder_id: None,
            label: Some("My Bayaan 4.0 Bookmark".to_owned()),
            created_at_ms: 1_900_000_000_000,
            updated_at_ms: 1_900_000_000_000,
        }),
        "add v4 bookmark",
    )?;
    must_ok(
        db.set_preference("i18n.language_preference", "\"en\"", 1_900_000_000_000),
        "set v4 lang",
    )?;

    let bundle = RnV2MigrationBundle {
        verse_annotations_db: Some(sqlite_dir.join("verse-annotations.db")),
        language_preference: Some("ar".to_owned()),
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };

    let rep = must_ok(db.migrate_rn_v2_bundle(&bundle), "migrate over existing v4")?;
    // 14 new bookmarks imported; existing 1:1 kept untouched (total 15)!
    assert_eq!(rep.bookmarks_imported, 14);
    let bms = must_ok(db.list_flat_bookmarks(), "list bms")?;
    assert_eq!(bms.len(), 15);
    let bm_1_1 = must_some(bms.iter().find(|b| b.verse_key == "1:1"), "1:1 bookmark")?;
    assert_eq!(bm_1_1.id, "v4-native-bm-1");
    assert_eq!(bm_1_1.label.as_deref(), Some("My Bayaan 4.0 Bookmark"));

    // Existing v4 language preference preserved (not overwritten by legacy "ar")
    assert_eq!(
        must_ok(db.get_preference("i18n.language_preference"), "lang")?.as_deref(),
        Some("\"en\"")
    );

    let verify = must_ok(db.verify_rn_v2_migration(&bundle), "verify")?;
    assert!(verify.passed, "mismatches: {:?}", verify.mismatches);

    Ok(())
}
