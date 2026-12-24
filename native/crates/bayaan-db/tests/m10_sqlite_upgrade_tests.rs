//! Comprehensive M10 SQLite upgrade, 5 Zustand key fixes, golden release parity
//! (`v2.1.2`, `v2.2.1-first-launch`, `v2.2.1`, `v2.3.0`), Android `IR-AND-001` sandbox,
//! `RECITER_MERGES`, 8 `rewayah_persisted_id_migrations`, media continuity, and
//! stage-by-stage simulated crash-resume idempotency tests.
//!
//! Strictly zero `unwrap()`, zero `expect()`, zero `unsafe`, zero Apple-only deps.

use std::collections::{BTreeMap, BTreeSet};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};

use bayaan_db::user_migrate::{
    AndroidMigrationPaths, IosMigrationPaths, LegacySqliteDbClass, MigrationProgressUpdate,
    MigrationStage, RECITER_MERGE_APPLIED_KEY, RECITER_MERGE_SIGNATURE, RECITER_MERGES,
    REWAYAH_PERSISTED_ID_MIGRATIONS_ALL_8, REWAYAH_UNKNOWN_FALLBACK, RnV2FullMigrationReport,
    RnV2MigrationBundle, build_android_rn_v2_bundle, build_ios_rn_v2_bundle, canonical_reciter_id,
    classify_legacy_sqlite_db, classify_widget_prefs_keys, discover_legacy_sqlite_dbs,
    inspect_media_continuity, migrate_persisted_rewayah_id, remap_analytics_daily_reciters,
    remap_merged_reciter_value, remap_reciter_string, sha256_hex,
};
use bayaan_db::{DownloadPackKind, UserDb};
use bayaan_models::{BayaanError, RewayahId, VerseKey};
use rusqlite::Connection;
use serde_json::{Value, json};

type TestResult = Result<(), String>;

static SANDBOX_SEQ: AtomicU64 = AtomicU64::new(0);

fn golden_root() -> Option<PathBuf> {
    let dev_root = if let Ok(override_dir) = std::env::var("BAYAAN_DEVELOP_REF_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        PathBuf::from(override_dir)
    } else {
        let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
        let parent = manifest.parent()?.parent()?.parent()?;
        if parent.join("test-fixtures/golden").is_dir() {
            parent.to_path_buf()
        } else {
            parent.join("Bayaan")
        }
    };
    let golden = dev_root.join("test-fixtures/golden");
    golden.is_dir().then_some(golden)
}

const MERGED_FROM_ID: &str = "37761060-bd83-4b46-8fec-e71627eb0531";
const MERGED_TO_ID: &str = "b5312425-cc6b-4e53-b862-5b389c5dea94";

struct TempSandbox {
    root: PathBuf,
}

impl TempSandbox {
    fn new(tag: &str) -> Result<Self, String> {
        let seq = SANDBOX_SEQ.fetch_add(1, Ordering::Relaxed);
        let root =
            std::env::temp_dir().join(format!("bayaan_m10_{tag}_{}_{seq}", std::process::id()));
        if root.exists() {
            let _ = std::fs::remove_dir_all(&root);
        }
        std::fs::create_dir_all(&root).map_err(|e| format!("create sandbox: {e}"))?;
        Ok(Self { root })
    }

    fn path(&self) -> &Path {
        &self.root
    }
}

impl Drop for TempSandbox {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.root);
    }
}

fn sha256_file(path: &Path) -> Result<String, String> {
    let bytes = std::fs::read(path)
        .map_err(|e| format!("failed to read '{}' for sha256: {e}", path.display()))?;
    Ok(sha256_hex(&bytes))
}

fn must_ok<T, E: std::fmt::Display>(res: Result<T, E>, ctx: &str) -> Result<T, String> {
    res.map_err(|e| format!("{ctx}: {e}"))
}

fn must_some<T>(opt: Option<T>, ctx: &str) -> Result<T, String> {
    opt.ok_or_else(|| format!("expected Some for {ctx}"))
}

fn copy_golden_snapshot(
    golden_root: &Path,
    version: &str,
    dest_dir: &Path,
) -> Result<BTreeMap<String, String>, String> {
    let src_dir = golden_root.join(version);
    if !src_dir.is_dir() {
        return Err(format!(
            "golden snapshot dir missing: {}",
            src_dir.display()
        ));
    }
    std::fs::create_dir_all(dest_dir).map_err(|e| format!("create dest dir: {e}"))?;
    let mut hashes = BTreeMap::new();
    for db_name in [
        "verse-annotations.db",
        "playlists.db",
        "adhkar.db",
        "uploads.db",
        "tafaseer.db",
        "translations.db",
    ] {
        let src = src_dir.join(db_name);
        let dst = dest_dir.join(db_name);
        std::fs::copy(&src, &dst)
            .map_err(|e| format!("copy {} -> {}: {e}", src.display(), dst.display()))?;
        hashes.insert(db_name.to_owned(), sha256_file(&dst)?);
    }
    Ok(hashes)
}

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

// ── Test 2: ALL 5 Fixed Zustand Keys, 17 Zustand Stores, 14 Raw Keys, MMKV & Progress Fix ──

#[test]
fn five_fixed_zustand_keys_all_31_rkstorage_keys_mmkv_and_progress_fraction_bug_fix() -> TestResult
{
    let sandbox = TempSandbox::new("zustand_31_keys")?;
    let rk_path = sandbox.path().join("RKStorage");
    let docs_dir = sandbox.path().join("files");
    std::fs::create_dir_all(&docs_dir).map_err(|e| format!("create files: {e}"))?;

    // Plant on-disk MP3 with OLD merged reciter ID so fileSize==0 is recomputed WITHOUT renaming!
    let mp3_name = format!("001_{MERGED_FROM_ID}_123.mp3");
    let mp3_path = docs_dir.join(&mp3_name);
    let mp3_bytes = vec![0x49u8; 4_096];
    std::fs::write(&mp3_path, &mp3_bytes).map_err(|e| format!("write mp3: {e}"))?;
    let mp3_sha_before = sha256_file(&mp3_path)?;

    // Seed RKStorage with ALL 17 persisted Zustand stores + ALL 14 raw AsyncStorage keys
    {
        let conn = must_ok(Connection::open(&rk_path), "open RKStorage")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);",
            ),
            "create catalystLocalStorage",
        )?;

        let all_31_entries: Vec<(&str, String)> = vec![
            // 1. settings-storage
            (
                "settings-storage",
                json!({
                    "state": {
                        "askEveryTime": false,
                        "defaultReciterSelection": MERGED_FROM_ID,
                        "reciterPreferences": { MERGED_FROM_ID: "rw-hadr" },
                        "browseViewMode": "list",
                        "browseSortOption": "revelation"
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 2. downloads-store (legacy file:// path + fileSize==0 + merged reciter!)
            (
                "downloads-store",
                json!({
                    "state": {
                        "downloads": [{
                            "reciterId": MERGED_FROM_ID,
                            "surahId": 1,
                            "rewayatId": "123",
                            "filePath": format!("file:///var/mobile/Containers/Data/Application/OLD/Documents/{mp3_name}"),
                            "fileSize": 0,
                            "downloadDate": 1_750_000_001_000_i64,
                            "status": "completed"
                        }],
                        "playlists": []
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 3. FIXED KEY #2: player-favorite-reciters-storage (primary!)
            (
                "player-favorite-reciters-storage",
                json!({
                    "state": {
                        "favoriteReciterIds": [MERGED_FROM_ID, "rec-alafasy"],
                        "favoriteReciters": {
                            MERGED_FROM_ID: { "id": MERGED_FROM_ID, "name": "Yaser Salamah", "favoritedAt": 1_750_000_002_000_i64 },
                            "rec-alafasy": { "id": "rec-alafasy", "name": "Alafasy", "favoritedAt": 1_750_000_003_000_i64 }
                        }
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 4. loved-tracks-store
            (
                "loved-tracks-store",
                json!({
                    "state": {
                        "tracks": [
                            { "reciterId": MERGED_FROM_ID, "surahId": 67, "rewayatId": "rw-hadr", "timestamp": 1_750_000_004_000_i64 },
                            { "reciterId": "upload", "surahId": 0, "rewayatId": "", "userRecitationId": "up-loved-1", "timestamp": 1_750_000_005_000_i64 }
                        ],
                        "lastSynced": 1_750_000_005_000_i64
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 5. player-recently-played-storage (AUTHENTIC [0.0..1.0] progress fraction!)
            (
                "player-recently-played-storage",
                json!({
                    "state": {
                        "recentTracks": [{
                            "reciter": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" },
                            "surah": { "id": 36, "name": "Ya-Sin" },
                            "rewayatId": "rw-hadr",
                            "progress": 0.4,
                            "duration": 600.0,
                            "timestamp": 1_750_000_006_000_i64
                        }],
                        "dismissedKey": format!("{MERGED_FROM_ID}:18")
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 6. player-store
            (
                "player-store",
                json!({
                    "state": {
                        "settings": { "sleepTimerInterval": 30, "repeatMode": "surah" },
                        "queue": { "tracks": [{ "reciterId": MERGED_FROM_ID, "surahId": "1" }], "currentIndex": 0, "total": 1 },
                        "playback": { "state": "playing", "position": 42, "duration": 100, "rate": 1.0, "buffering": true }
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 7. FIXED KEY #4: adhkar-settings (v0 -> v1 migration test)
            (
                "adhkar-settings",
                json!({
                    "state": {
                        "showTranslation": true,
                        "showTransliteration": false,
                        "arabicFontSize": 26,
                        "translationFontSize": 18,
                        "transliterationFontSize": 14
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 8. FIXED KEY #5: ambient-store (strips isEnabled)
            (
                "ambient-store",
                json!({
                    "state": {
                        "currentSound": "rain",
                        "volume": 0.35,
                        "isEnabled": true
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 9. analytics-consent-store
            (
                "analytics-consent-store",
                json!({ "state": { "analyticsEnabled": true }, "version": 0 }).to_string(),
            ),
            // 10. dev-settings-store
            (
                "dev-settings-store",
                json!({ "state": { "showFloatingDevMenu": false, "forceNetworkBanner": false, "randomCardVariantIndex": -1 }, "version": 0 }).to_string(),
            ),
            // 11. mushaf-player-store (v0 -> v1)
            (
                "mushaf-player-store",
                json!({
                    "state": {
                        "rewayatId": "rw-1",
                        "reciterName": "Yaser Salamah",
                        "rate": 1.25,
                        "verseRepeatCount": 3,
                        "rangeRepeatCount": 2
                    },
                    "version": 0
                })
                .to_string(),
            ),
            // 12. FIXED KEY #1: mushaf-settings (v22!)
            (
                "mushaf-settings",
                json!({
                    "state": {
                        "readingAidsByLanguage": {
                            "en": {
                                "showTranslation": true,
                                "showTransliteration": false,
                                "wbwShowTranslation": true,
                                "wbwShowTransliteration": false
                            }
                        },
                        "arabicFontFamily": "Uthmani",
                        "uthmaniFont": "v2",
                        "mushafRenderer": "dk_v2",
                        "viewMode": "mushaf",
                        "scrollDirection": "horizontal",
                        "pageLayout": "single",
                        "arabicFontSize": 28,
                        "translationFontSize": 16,
                        "transliterationFontSize": 14,
                        "arabicTextWeight": "medium",
                        "showTajweed": true,
                        "showThemes": true,
                        "showWBW": true,
                        "showAllahNameHighlight": true,
                        "allahNameHighlightColor": "gold",
                        "showCommunityReflections": false,
                        "selectedTranslationId": "saheeh",
                        "lightThemeId": "parchment",
                        "darkThemeId": "midnight",
                        "rewayah": "doori",
                        "showRewayahDiffs": true,
                        "recitationHideText": false,
                        "recentPages": [{ "page": 42, "timestamp": 1_750_000_007_000_i64 }]
                    },
                    "version": 22
                })
                .to_string(),
            ),
            // 13. play-count-storage
            (
                "play-count-storage",
                json!({ "state": { "playCounts": [{ "surahId": 18, "count": 12, "lastPlayed": 1_750_000_008_000_i64 }] }, "version": 0 }).to_string(),
            ),
            // 14. reciter-storage (v0 -> v1 extracts defaultReciter.id + RECITER_MERGES)
            (
                "reciter-storage",
                json!({ "state": { "defaultReciter": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" } }, "version": 0 }).to_string(),
            ),
            // 15. tafseer-store (v2 null -> backfills bundled Ibn Kathir '169')
            (
                "tafseer-store",
                json!({ "state": { "selectedTafseerId": null }, "version": 2 }).to_string(),
            ),
            // 16. theme-storage
            (
                "theme-storage",
                json!({ "state": { "themeMode": "dark", "primaryColor": "#10B981" }, "version": 0 }).to_string(),
            ),
            // 17. follow-along-store
            (
                "follow-along-store",
                json!({ "state": { "followAlongEnabled": true }, "version": 0 }).to_string(),
            ),
            // Raw keys (14 total)
            // @ai-start
            (
                "mushaf-search-history",
                json!([
                    { "type": "surah", "label": "Al-Kahf", "surahId": 18, "timestamp": 1_760_000_002_000_i64 },
                    { "type": "page", "label": "Page 50", "page": 50, "timestamp": 1_760_000_001_000_i64 }
                ])
                .to_string(),
            ),
            // @ai-end
            (
                "recentSearches",
                json!([
                    { "type": "reciter", "item": { "id": MERGED_FROM_ID, "name": "Yaser Salamah" }, "timestamp": 1_750_000_009_000_i64 },
                    { "type": "verse", "verseKey": "2:255", "positions": [1, 2], "timestamp": 1_750_000_010_000_i64 }
                ])
                .to_string(),
            ),
            (
                "adhkar-session-v1",
                json!({ "listId": "morning", "listTitle": "Morning", "mode": "all", "loop": false, "dhikrId": "1", "positionSec": 12, "lastActiveAt": 1_750_000_011_000_i64 }).to_string(),
            ),
            ("bayaan:lastSeenCatalogVersion", "42".to_owned()),
            (RECITER_MERGE_APPLIED_KEY, RECITER_MERGE_SIGNATURE.to_owned()),
            ("uploads_last_orphan_check", "1750000012000".to_owned()),
            ("@Bayaan:hasRated", "true".to_owned()),
            ("@bayaan_last_seen_version", "2.3.0".to_owned()),
            // Stale legacy fallback keys (must NOT override primary `player-favorite-reciters-storage`)
            ("favoriteReciters", json!(["legacy-stale-reciter"]).to_string()),
            ("favoriteRecitersTimestamps", json!({ "legacy-stale-reciter": 1_700_000_000_000_i64 }).to_string()),
            ("@bayaan/last_track", json!({ "reciterId": MERGED_FROM_ID, "surahId": 1 }).to_string()),
            ("@bayaan/last_position", "55".to_owned()),
            // Disposable catalog caches (MUST be skipped!)
            ("bayaan_reciters", json!({ "version": "4", "data": [] }).to_string()),
            ("bayaan_reciter_servers", json!({ "version": "4", "data": {} }).to_string()),
            // Legacy app-language (MUST lose to authoritative MMKV `i18n.language_preference`!)
            ("app-language", "\"en\"".to_owned()),
        ];

        for (k, v) in all_31_entries {
            must_ok(
                conn.execute(
                    "INSERT INTO catalystLocalStorage (key, value) VALUES (?1, ?2)",
                    (k, v),
                ),
                "insert rk row",
            )?;
        }
    }

    let rk_sha_before = sha256_file(&rk_path)?;

    // Build all 8 MMKV v4 store maps (including disposable caches that MUST be skipped!)
    let mut mmkv_values: BTreeMap<String, BTreeMap<String, Value>> = BTreeMap::new();
    mmkv_values.insert(
        "i18n".to_owned(),
        BTreeMap::from([("language_preference".to_owned(), json!("ar"))]),
    );
    mmkv_values.insert(
        "tablet-sidebar".to_owned(),
        BTreeMap::from([("collapsed".to_owned(), json!(true))]),
    );
    mmkv_values.insert(
        "analytics".to_owned(),
        BTreeMap::from([(
            "device_id".to_owned(),
            json!("11111111-2222-4333-8444-555555555555"),
        )]),
    );
    mmkv_values.insert(
        "analytics-aggregation".to_owned(),
        BTreeMap::from([
            (
                "analytics:daily:2026-10-07".to_owned(),
                json!({
                    "date": "2026-10-07",
                    "listeningMs": 90_000,
                    "reciters": {
                        MERGED_FROM_ID: 40_000,
                        MERGED_TO_ID: 50_000
                    }
                }),
            ),
            (
                "analytics:khatmah:current".to_owned(),
                json!({
                    "id": "khatm-mmkv-1",
                    "startedAt": "2026-10-01T00:00:00.000Z",
                    "surahsCompleted": ["1", "2", "3", "4"]
                }),
            ),
            ("analytics:goal".to_owned(), json!("15")),
        ]),
    );
    mmkv_values.insert(
        "mushaf-session".to_owned(),
        BTreeMap::from([
            ("lastScreenWasMushaf".to_owned(), json!(true)),
            ("lastReadPage".to_owned(), json!(293)),
            ("lastReadSurahId".to_owned(), json!(18)),
            ("lastReadSurahPage".to_owned(), json!(293)),
            ("lastOpeningPage".to_owned(), json!(293)),
            ("lastOpeningText".to_owned(), json!("الْحَمْدُ لِلَّهِ")),
        ]),
    );
    mmkv_values.insert(
        "timing-set-rewayah".to_owned(),
        BTreeMap::from([("rw-legacy-qaloon".to_owned(), json!("qaloon"))]),
    );
    // Disposable caches MUST be skipped!
    mmkv_values.insert(
        "mushaf-layouts".to_owned(),
        BTreeMap::from([("dk_schema_version".to_owned(), json!(11))]),
    );
    mmkv_values.insert(
        "mushaf-line-fits".to_owned(),
        BTreeMap::from([("#version".to_owned(), json!("1:2.3.0"))]),
    );

    let bundle = RnV2MigrationBundle {
        android_rk_storage_db: Some(rk_path.clone()),
        documents_dir: Some(docs_dir.clone()),
        mmkv_values,
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };

    let target_path = sandbox.path().join("user_v4.db");
    let user_db = must_ok(UserDb::open(&target_path), "open UserDb")?;

    // Track monotonic progress callbacks
    let mut progress_log: Vec<MigrationProgressUpdate> = Vec::new();
    let report = must_ok(
        user_db.migrate_rn_v2_bundle_with_options(&bundle, None, |upd| {
            progress_log.push(upd);
        }),
        "migrate with progress",
    )?;

    // Assert strictly monotonic progress from 0/10 (0.0, 0%) -> 10/10 (1.0, 100%)
    assert_eq!(progress_log.len(), MigrationStage::ALL.len() + 1);
    assert_eq!(progress_log[0].completed_stages, 0);
    assert!((progress_log[0].progress_fraction - 0.0).abs() < 1e-9);
    assert_eq!(progress_log[0].progress_percent, 0);
    let last_upd = must_some(progress_log.last(), "last progress update")?;
    assert_eq!(last_upd.completed_stages, MigrationStage::ALL.len() as u32);
    assert!((last_upd.progress_fraction - 1.0).abs() < 1e-9);
    assert_eq!(last_upd.progress_percent, 100);
    for pair in progress_log.windows(2) {
        assert!(pair[1].completed_stages >= pair[0].completed_stages);
        assert!(pair[1].progress_fraction >= pair[0].progress_fraction);
        assert!(pair[1].progress_percent >= pair[0].progress_percent);
    }

    // 1. Fixed Key #1 (`mushaf-settings` v22) + MMKV `mushaf-session.lastReadPage` precedence!
    let reading = must_some(
        must_ok(user_db.get_reading_progress("default"), "reading progress")?,
        "reading progress row",
    )?;
    assert_eq!(reading.last_page, 293); // from MMKV mushaf-session!
    assert_eq!(reading.rewayah, RewayahId::Duri); // 'doori' -> 'al-duri-abi-amr'!
    assert!(reading.pages_read.contains(&42));
    assert!(reading.pages_read.contains(&293));
    assert_eq!(
        must_ok(
            user_db.get_preference("mushaf.showTranslation"),
            "mushaf.showTranslation"
        )?
        .as_deref(),
        Some("true")
    );
    assert_eq!(
        must_ok(user_db.get_preference("mushaf.rewayah"), "mushaf.rewayah")?.as_deref(),
        Some("\"al-duri-abi-amr\"")
    );

    // 2. Fixed Key #2 (`player-favorite-reciters-storage` wins over stale legacy `favoriteReciters` + RECITER_MERGES!)
    assert_eq!(report.favorite_reciters_imported, 2);
    let fav_reciters = must_ok(user_db.list_favorite_reciters(), "list_favorite_reciters")?;
    let fav_ids: BTreeSet<&str> = fav_reciters.iter().map(|f| f.reciter_id.as_str()).collect();
    assert!(fav_ids.contains(MERGED_TO_ID));
    assert!(fav_ids.contains("rec-alafasy"));
    assert!(!fav_ids.contains(MERGED_FROM_ID));
    assert!(!fav_ids.contains("legacy-stale-reciter"));

    // 3. Fixed Key #3 (MMKV `i18n.language_preference` = "ar" overrides AsyncStorage `app-language` = "en"!)
    assert_eq!(
        must_ok(
            user_db.get_preference("i18n.language_preference"),
            "lang pref"
        )?
        .as_deref(),
        Some("\"ar\"")
    );

    // 4. Fixed Key #4 (`adhkar-settings` v0 -> v1 migrated!)
    let adhkar_pref_raw = must_some(
        must_ok(user_db.get_preference("adhkar-settings"), "adhkar-settings")?,
        "adhkar-settings present",
    )?;
    let adhkar_val: Value = must_ok(serde_json::from_str(&adhkar_pref_raw), "parse adhkar json")?;
    assert_eq!(adhkar_val["version"], 1);
    assert_eq!(
        adhkar_val["state"]["readingAidsByLanguage"]["en"]["showTranslation"],
        true
    );
    assert_eq!(
        adhkar_val["state"]["readingAidsByLanguage"]["en"]["showTransliteration"],
        false
    );

    // 5. Fixed Key #5 (`ambient-store` present AND `isEnabled` stripped!)
    let ambient_pref_raw = must_some(
        must_ok(user_db.get_preference("ambient-store"), "ambient-store")?,
        "ambient-store present",
    )?;
    let ambient_val: Value = must_ok(
        serde_json::from_str(&ambient_pref_raw),
        "parse ambient json",
    )?;
    // @ai-start
    // The saved sound does not say ambient was on, and a native saved sound does.
    assert!(ambient_val["state"]["currentSound"].is_null());
    // @ai-end
    assert_eq!(ambient_val["state"]["volume"], 0.35);
    assert!(ambient_val["state"].get("isEnabled").is_none());

    // 6. Progress unit bug fix: 0.4 * 600s = 240_000 ms (NOT 400 ms!) + RECITER_MERGES!
    let last_listened = must_some(
        must_ok(user_db.last_listened(), "last_listened")?,
        "last listened present",
    )?;
    assert_eq!(last_listened.reciter_id, MERGED_TO_ID);
    assert_eq!(last_listened.surah_number, Some(36));
    assert_eq!(last_listened.duration_ms, 600_000);
    assert_eq!(last_listened.position_ms, 240_000);
    assert_eq!(
        must_ok(
            user_db.get_preference("player.recently_played_dismissed_key"),
            "dismissedKey"
        )?
        .as_deref(),
        Some(format!("\"{MERGED_TO_ID}:18\"").as_str())
    );

    // 7. `downloads-store`: fileSize==0 recomputed from disk (4096 B), reciter merged, MP3 NOT renamed!
    assert_eq!(report.download_sizes_recomputed, 1);
    let dls = must_ok(user_db.list_downloaded_surahs(), "list_downloaded_surahs")?;
    assert_eq!(dls.len(), 1);
    assert_eq!(dls[0].reciter_id, MERGED_TO_ID);
    assert_eq!(dls[0].local_path, mp3_name); // original on-disk filename preserved!
    assert_eq!(dls[0].file_size_bytes, 4_096);
    assert!(mp3_path.is_file());
    assert_eq!(sha256_file(&mp3_path)?, mp3_sha_before);

    // 8. `tafseer-store` v2 null backfilled -> "169"
    assert_eq!(
        must_ok(
            user_db.get_preference("tafseer.selectedTafseerId"),
            "tafseer"
        )?
        .as_deref(),
        Some("\"169\"")
    );

    // 9. `reciter-storage` v0 -> v1 extracted + RECITER_MERGES applied!
    let reciter_storage_raw = must_some(
        must_ok(user_db.get_preference("reciter-storage"), "reciter-storage")?,
        "reciter-storage present",
    )?;
    let reciter_storage_val: Value = must_ok(
        serde_json::from_str(&reciter_storage_raw),
        "parse reciter-storage",
    )?;
    assert_eq!(
        reciter_storage_val["state"]["defaultReciterId"],
        MERGED_TO_ID
    );

    // 10. MMKV `analytics-aggregation` daily reciters summed (40_000 + 50_000 = 90_000) + disposable caches skipped!
    let daily_raw = must_some(
        must_ok(
            user_db.get_preference("analytics:daily:2026-10-07"),
            "daily",
        )?,
        "daily agg present",
    )?;
    let daily_val: Value = must_ok(serde_json::from_str(&daily_raw), "parse daily")?;
    assert_eq!(daily_val["reciters"][MERGED_TO_ID], 90_000);
    assert!(daily_val["reciters"].get(MERGED_FROM_ID).is_none());
    assert_eq!(
        must_ok(
            user_db.get_preference("timing_set_rewayah.rw-legacy-qaloon"),
            "timing set"
        )?
        .as_deref(),
        Some("\"qalun\"")
    );
    // Disposable caches MUST NOT be imported!
    assert!(must_ok(user_db.get_preference("bayaan_reciters"), "skip cache")?.is_none());
    assert!(
        must_ok(
            user_db.get_preference("bayaan_reciter_servers"),
            "skip cache"
        )?
        .is_none()
    );
    assert!(
        must_ok(
            user_db.get_preference("mmkv.mushaf-layouts.dk_schema_version"),
            "skip mmkv"
        )?
        .is_none()
    );
    assert!(
        must_ok(
            user_db.get_preference("mmkv.mushaf-line-fits.#version"),
            "skip mmkv"
        )?
        .is_none()
    );

    // 11. `recentSearches` + `mushaf-search-history` imported into `search_history`!
    let recent_items = must_ok(user_db.list_recent_search_items(), "recent items")?;
    assert_eq!(recent_items.len(), 2);
    assert!(recent_items.iter().any(|it| it.target_id == MERGED_TO_ID));

    // @ai-start
    let mushaf_searches: Vec<String> = must_ok(
        user_db.list_search_history("mushaf", 10),
        "mushaf search history",
    )?
    .into_iter()
    .map(|e| e.query)
    .collect();
    assert_eq!(mushaf_searches, ["Al-Kahf", "Page 50"]);
    // @ai-end

    // 12. Verification PASSES + RKStorage byte-identical!
    let verify = must_ok(user_db.verify_rn_v2_migration(&bundle), "verify 31 keys")?;
    assert!(verify.passed, "mismatches: {:?}", verify.mismatches);
    assert_eq!(sha256_file(&rk_path)?, rk_sha_before);

    Ok(())
}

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

// ── Test 5: Android IR-AND-001 Sandbox + bayaan_widgets.xml + iOS App Group 9 Keys ──

#[test]
fn android_ir_and_001_sandbox_widgets_xml_drain_and_ios_app_group_9_keys() -> TestResult {
    let Some(golden_dir) = golden_root() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): develop-ref/test-fixtures/golden"
        );
        return Ok(());
    };
    let sandbox = TempSandbox::new("android_ir_001")?;
    let files_dir = sandbox.path().join("files");
    let sqlite_dir = sandbox.path().join("databases");
    std::fs::create_dir_all(&files_dir).map_err(|e| format!("mkdir files: {e}"))?;
    std::fs::create_dir_all(&sqlite_dir).map_err(|e| format!("mkdir db: {e}"))?;

    // Copy golden v2.3.0 into Android sqlite_dir
    let golden_before = copy_golden_snapshot(&golden_dir, "v2.3.0", &sqlite_dir)?;
    let rk_path = sqlite_dir.join("RKStorage");
    {
        let conn = must_ok(Connection::open(&rk_path), "create RKStorage")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);
                 INSERT INTO catalystLocalStorage VALUES ('analytics-consent-store', '{\"state\":{\"analyticsEnabled\":true},\"version\":0}');",
            ),
            "seed RKStorage",
        )?;
    }

    let widgets_json = json!({
        "pendingTasbeeh": json!([
            { "dhikrId": "1", "count": 5, "day": "2026-10-07", "reset": false },
            { "dhikrId": "3", "count": 2, "day": "2026-10-07", "reset": true },
            { "dhikrId": "morning-adhkar:99", "count": 10, "day": "2026-10-07" }
        ]).to_string(),
        "adhkarSession": json!({
            "period": "morning",
            "day": "2026-10-07",
            "index": 4,
            "remaining": 2,
            "completed": false,
            "startedAtMs": 1_791_410_422_616_i64
        }).to_string(),
        "pendingEvents": json!([
            { "name": "widget_tasbeeh_tap", "props": { "dhikrId": "1" }, "completedAtMs": 1_791_410_422_700_i64 }
        ]).to_string(),
        "config.42": "{\"mode\":\"morning\"}",
        "config.99": "{\"surahId\":18}"
    })
    .to_string();

    // Verify `classify_widget_prefs_keys` keeps `config.<appWidgetId>` untouched!
    let (drainable, preserved_configs) = classify_widget_prefs_keys(&widgets_json);
    assert_eq!(
        drainable,
        vec![
            "adhkarSession".to_owned(),
            // @ai-start
            // `pendingEvents` is left for the live widget sync, which sends it.
            // @ai-end
            "pendingTasbeeh".to_owned()
        ]
    );
    assert_eq!(
        preserved_configs,
        vec!["config.42".to_owned(), "config.99".to_owned()]
    );

    let android_paths = AndroidMigrationPaths {
        files_dir: files_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        rk_storage_db_path: Some(rk_path.to_string_lossy().into_owned()),
        mmkv_dir: None,
        widgets_prefs_json: Some(widgets_json),
        i18n_util_prefs_json: Some(json!({ "language_preference": "ar" }).to_string()),
        current_system_locales: vec!["ar-SA".to_owned(), "en-US".to_owned()],
    };

    let mut bundle = build_android_rn_v2_bundle(&android_paths, BTreeMap::new(), 1_792_000_000_000);
    // Also attach iOS App Group 9-key payload with ShareExtension audio handoff + commandQueue TTL!
    bundle.app_group_defaults_json = Some(
        json!({
            "widgets.artworkRequests": json!({ "surahIds": [1, 18], "reciterIds": ["rec-1"] }).to_string(),
            "widgets.commandsHandledThrough": 1_791_999_990_000_i64,
            "widgets.adhkarPlaybackOverride": json!({ "isPlaying": false, "at": 1_791_999_995_000_i64 }).to_string(),
            "widgets.playbackOverride": json!({ "isPlaying": true, "at": 1_791_999_996_000_i64 }).to_string(),
            "widgets.commandQueue": json!([
                { "command": { "type": "play" }, "enqueuedAt": 1_791_999_990_000_i64 },
                { "command": { "type": "stale" }, "enqueuedAt": 1_791_000_000_000_i64 }
            ]).to_string(),
            "bayaanShareKey": json!([
                { "path": "/AppGroup/shared_1.mp3", "mimeType": "audio/mpeg", "fileName": "shared_1.mp3", "fileSize": 1024 }
            ]).to_string()
        })
        .to_string(),
    );

    let user_db = must_ok(
        UserDb::open(sandbox.path().join("android_v4.db")),
        "open db",
    )?;
    let report = must_ok(user_db.migrate_rn_v2_bundle(&bundle), "migrate android")?;

    assert_eq!(report.widget_pending_tasbeeh_drained, 3);
    // @ai-start
    assert_eq!(report.widget_pending_events_drained, 0);
    assert!(
        must_ok(
            user_db.get_preference("widgets.drained_pending_events"),
            "events stay in the live queue"
        )?
        .is_none()
    );
    // @ai-end
    assert_eq!(report.share_handoffs_imported, 1);

    // Check adhkar.db counts merged with pendingTasbeeh:
    // dhikr '1' was 33 on 2026-10-07 -> +5 = 38!
    // dhikr '3' was 7 on 2026-10-07 -> reset:true, count:2 = 2!
    // dhikr 'morning-adhkar:99' -> inserted = 10!
    let t1 = must_some(
        must_ok(user_db.get_tasbih_progress("1", "2026-10-07"), "t1")?,
        "t1 exists",
    )?;
    assert_eq!(t1.count, 38);
    let t3 = must_some(
        must_ok(user_db.get_tasbih_progress("3", "2026-10-07"), "t3")?,
        "t3 exists",
    )?;
    assert_eq!(t3.count, 2);
    let t99 = must_some(
        must_ok(
            user_db.get_tasbih_progress("morning-adhkar:99", "2026-10-07"),
            "t99",
        )?,
        "t99 exists",
    )?;
    assert_eq!(t99.count, 10);

    // Check `config.42` / `config.99` were NOT touched/imported into user_preferences
    assert!(must_ok(user_db.get_preference("config.42"), "cfg42")?.is_none());
    assert!(must_ok(user_db.get_preference("config.99"), "cfg99")?.is_none());

    // Check fresh commandQueue kept ONLY the <=60s command and dropped the stale one!
    let cq_raw = must_some(
        must_ok(user_db.get_preference("widgets.commandQueue"), "cq")?,
        "cq present",
    )?;
    let cq: Vec<Value> = must_ok(serde_json::from_str(&cq_raw), "parse cq")?;
    assert_eq!(cq.len(), 1);
    assert_eq!(cq[0]["command"]["type"], "play");

    // Check Android i18n_util fallback & system locales
    assert_eq!(
        must_ok(user_db.get_preference("i18n.language_preference"), "lang")?.as_deref(),
        Some("\"ar\"")
    );

    // Re-running migration MUST NOT double-count pendingTasbeeh (38 stays 38)!
    let report2 = must_ok(user_db.migrate_rn_v2_bundle(&bundle), "migrate android 2nd")?;
    assert_eq!(report2, RnV2FullMigrationReport::default());
    let t1_after = must_some(
        must_ok(user_db.get_tasbih_progress("1", "2026-10-07"), "t1 after")?,
        "t1 exists after",
    )?;
    assert_eq!(t1_after.count, 38);

    // Verify PASS + byte-identical golden files!
    let verify = must_ok(user_db.verify_rn_v2_migration(&bundle), "verify android")?;
    assert!(
        verify.passed,
        "android verify failed: {:?}",
        verify.mismatches
    );
    for (db_name, sha_before) in golden_before {
        assert_eq!(sha256_file(&sqlite_dir.join(&db_name))?, sha_before);
    }

    // Verify analytics consent = false suppresses pendingEvents drain!
    let opt_out_db = must_ok(UserDb::open_in_memory(), "opt out db")?;
    let mut opt_out_kv = BTreeMap::new();
    opt_out_kv.insert(
        "analytics-consent-store".to_owned(),
        json!({ "state": { "analyticsEnabled": false }, "version": 0 }).to_string(),
    );
    let opt_out_bundle = RnV2MigrationBundle {
        async_storage_kv: opt_out_kv,
        widgets_prefs_json: Some(
            json!({
                "pendingEvents": [{ "name": "tap", "props": {}, "completedAtMs": 1_792_000_000_000_i64 }]
            })
            .to_string(),
        ),
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };
    let opt_out_rep = must_ok(opt_out_db.migrate_rn_v2_bundle(&opt_out_bundle), "opt out")?;
    assert_eq!(opt_out_rep.widget_pending_events_drained, 0);
    assert!(
        must_ok(
            opt_out_db.get_preference("widgets.drained_pending_events"),
            "no events"
        )?
        .is_none()
    );

    Ok(())
}

// ── Test 6: Simulated Crash / Cancellation at EVERY Stage Boundary (0..10) + Resume ──

#[test]
fn mid_stage_cancellation_at_every_stage_boundary_resumes_to_identical_final_state() -> TestResult {
    let Some(golden_dir) = golden_root() else {
        eprintln!(
            "skipping external fixture test (path not present in CI): develop-ref/test-fixtures/golden"
        );
        return Ok(());
    };
    let sandbox = TempSandbox::new("crash_resume")?;
    let sqlite_dir = sandbox.path().join("SQLite");
    let _golden_hashes = copy_golden_snapshot(&golden_dir, "v2.3.0", &sqlite_dir)?;

    // Also add recitation-log.db, timestamps_v5.db, and RKStorage so ALL 10 stages do real writes!
    let log_path = sqlite_dir.join("recitation-log.db");
    {
        let conn = must_ok(Connection::open(&log_path), "create log")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE takes (id TEXT PRIMARY KEY, purpose TEXT NOT NULL, started_at INTEGER NOT NULL, ended_at INTEGER NOT NULL, hidden INTEGER NOT NULL, stop_reason TEXT NOT NULL, ayat_count INTEGER NOT NULL, flag_count INTEGER NOT NULL, peek_count INTEGER NOT NULL, stall_count INTEGER NOT NULL, payload TEXT NOT NULL);
                 CREATE TABLE take_ayat (take_id TEXT NOT NULL, ordinal INTEGER NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, recited INTEGER NOT NULL, hidden INTEGER NOT NULL, flags INTEGER NOT NULL, peeks INTEGER NOT NULL, stalls INTEGER NOT NULL, recited_at INTEGER NOT NULL, PRIMARY KEY (take_id, ordinal));
                 CREATE TABLE dismissed_flags (key TEXT PRIMARY KEY, kind TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, dismissed_at INTEGER NOT NULL);
                 CREATE TABLE word_results (take_id TEXT NOT NULL, surah INTEGER NOT NULL, ayah INTEGER NOT NULL, word INTEGER NOT NULL, result TEXT NOT NULL, kind TEXT, hidden INTEGER NOT NULL, at INTEGER NOT NULL, added INTEGER NOT NULL DEFAULT 0, PRIMARY KEY (take_id, surah, ayah, word, added));
                 INSERT INTO takes VALUES ('t-crash', 'follow', 1750000000000, 1750000050000, 0, 'done', 1, 0, 0, 0, '{}');
                 INSERT INTO take_ayat VALUES ('t-crash', 0, 1, 1, 1, 0, 0, 0, 0, 1750000000000);
                 INSERT INTO dismissed_flags VALUES ('wrong:1:1:1', 'wrong', 1, 1, 1, 1750000051000);
                 INSERT INTO word_results VALUES ('t-crash', 1, 1, 1, 'correct', NULL, 0, 1750000010000, 0);",
            ),
            "seed log",
        )?;
    }

    let ts_path = sqlite_dir.join("timestamps_v5.db");
    {
        let conn = must_ok(Connection::open(&ts_path), "create ts")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE cached_surahs (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, source TEXT NOT NULL, fetched_at INTEGER NOT NULL, data_version INTEGER NOT NULL DEFAULT 2, PRIMARY KEY (rewayat_id, surah_number));
                 CREATE TABLE ayah_timestamps (rewayat_id TEXT NOT NULL, surah_number INTEGER NOT NULL, ayah_number INTEGER NOT NULL, timestamp_from INTEGER NOT NULL, timestamp_to INTEGER NOT NULL, duration_ms INTEGER NOT NULL, PRIMARY KEY (rewayat_id, surah_number, ayah_number));
                 INSERT INTO cached_surahs VALUES ('rw-1', 1, 'r2', 1750000000000, 2);
                 INSERT INTO ayah_timestamps VALUES ('rw-1', 1, 1, 0, 4000, 4000);",
            ),
            "seed ts",
        )?;
    }

    let rk_path = sqlite_dir.join("RKStorage");
    {
        let conn = must_ok(Connection::open(&rk_path), "create rk")?;
        must_ok(
            conn.execute_batch(&format!(
                "CREATE TABLE catalystLocalStorage (key TEXT PRIMARY KEY, value TEXT);
                 INSERT INTO catalystLocalStorage VALUES ('mushaf-settings', '{{\"state\":{{\"rewayah\":\"qaloon\",\"recentPages\":[{{\"page\":50,\"timestamp\":1750000000000}}]}},\"version\":22}}');
                 INSERT INTO catalystLocalStorage VALUES ('player-favorite-reciters-storage', '{{\"state\":{{\"favoriteReciterIds\":[\"{MERGED_FROM_ID}\"],\"favoriteReciters\":{{}}}},\"version\":0}}');
                 INSERT INTO catalystLocalStorage VALUES ('player-recently-played-storage', '{{\"state\":{{\"recentTracks\":[{{\"reciter\":{{\"id\":\"{MERGED_FROM_ID}\"}},\"surah\":{{\"id\":1}},\"rewayatId\":\"rw1\",\"progress\":0.5,\"duration\":100.0,\"timestamp\":1750000000000}}]}},\"version\":0}}');"
            )),
            "seed rk",
        )?;
    }

    let discovered = discover_legacy_sqlite_dbs(&sqlite_dir);
    let bundle = RnV2MigrationBundle {
        verse_annotations_db: discovered.verse_annotations_db,
        playlists_db: discovered.playlists_db,
        adhkar_db: discovered.adhkar_db,
        uploads_db: discovered.uploads_db,
        recitation_log_db: discovered.recitation_log_db,
        timestamps_v5_db: discovered.timestamps_v5_db,
        tafaseer_db: discovered.tafaseer_db,
        translations_db: discovered.translations_db,
        android_rk_storage_db: Some(rk_path),
        widgets_prefs_json: Some(
            json!({
                "pendingTasbeeh": [{ "dhikrId": "1", "count": 4, "day": "2026-10-07" }]
            })
            .to_string(),
        ),
        migrated_at_ms: 1_792_000_000_000,
        ..Default::default()
    };

    // 1. Uninterrupted clean reference run
    let ref_db = must_ok(
        UserDb::open(sandbox.path().join("ref_clean.db")),
        "open ref",
    )?;
    let _ref_rep = must_ok(ref_db.migrate_rn_v2_bundle(&bundle), "ref migrate")?;
    let ref_verify = must_ok(ref_db.verify_rn_v2_migration(&bundle), "ref verify")?;
    assert!(
        ref_verify.passed,
        "ref mismatches: {:?}",
        ref_verify.mismatches
    );
    let ref_t1 = must_some(
        must_ok(ref_db.get_tasbih_progress("1", "2026-10-07"), "ref t1")?,
        "ref t1 row",
    )?;
    assert_eq!(ref_t1.count, 37); // 33 from adhkar.db + 4 from pendingTasbeeh

    // 2. Interrupt at EVERY SINGLE stage boundary 0..10, verify incomplete state, then RESUME!
    for cancel_at in 0..MigrationStage::ALL.len() {
        let db_path = sandbox.path().join(format!("crash_stage_{cancel_at}.db"));
        let db = must_ok(UserDb::open(&db_path), "open crash db")?;
        let cancel_flag = AtomicBool::new(false);

        let interrupted =
            db.migrate_rn_v2_bundle_with_options(&bundle, Some(&cancel_flag), |upd| {
                if upd.completed_stages as usize == cancel_at {
                    cancel_flag.store(true, Ordering::SeqCst);
                }
            });
        assert!(
            matches!(interrupted, Err(BayaanError::Cancelled)),
            "stage {cancel_at} should cancel cleanly"
        );
        assert!(
            !must_ok(db.is_full_v2_migration_completed(), "flag after cancel")?,
            "stage {cancel_at} must NOT mark completed"
        );

        let partial_journal = must_ok(db.list_migration_journal(), "partial journal")?;
        assert_eq!(
            partial_journal.len(),
            cancel_at,
            "stage {cancel_at} journal committed count"
        );

        // Verification MUST fail while migration is incomplete!
        let pre_verify = must_ok(db.verify_rn_v2_migration(&bundle), "pre verify")?;
        assert!(
            !pre_verify.passed,
            "incomplete migration at stage {cancel_at} must fail verification!"
        );

        // Simulate app restart (re-open same SQLite file from disk) & RESUME!
        drop(db);
        let resumed_db = must_ok(UserDb::open(&db_path), "reopen db after crash")?;
        let _resume_rep = must_ok(resumed_db.migrate_rn_v2_bundle(&bundle), "resume migrate")?;

        let post_verify = must_ok(resumed_db.verify_rn_v2_migration(&bundle), "post verify")?;
        assert!(
            post_verify.passed,
            "resumed stage {cancel_at} failed verification: {:?}",
            post_verify.mismatches
        );
        assert_eq!(
            post_verify.verification_checksum, ref_verify.verification_checksum,
            "resumed stage {cancel_at} final state diverged from clean reference run!"
        );
        assert_eq!(post_verify.categories, ref_verify.categories);

        // Ensure additive pendingTasbeeh was NEVER double-counted!
        let resumed_t1 = must_some(
            must_ok(
                resumed_db.get_tasbih_progress("1", "2026-10-07"),
                "resumed t1",
            )?,
            "resumed t1 row",
        )?;
        assert_eq!(resumed_t1.count, 37);

        // Re-run one more time: strictly 0 rows imported!
        let noop = must_ok(resumed_db.migrate_rn_v2_bundle(&bundle), "3rd run")?;
        assert_eq!(noop, RnV2FullMigrationReport::default());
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

// ── Test 8: iOS Bundle Builder, Legacy Zustand Fallbacks & Negative Verification ──

#[test]
fn ios_bundle_builder_legacy_store_fallbacks_and_verification_failure_guards() -> TestResult {
    let sandbox = TempSandbox::new("ios_fallbacks")?;
    let docs_dir = sandbox.path().join("Documents");
    let sqlite_dir = docs_dir.join("SQLite");
    std::fs::create_dir_all(&sqlite_dir).map_err(|e| format!("mkdir: {e}"))?;

    // Plant on-disk MP3 with empty filePath in downloads-store to test filename auto-discovery
    let auto_mp3 = format!("018_{MERGED_FROM_ID}_rw9.mp3");
    std::fs::write(docs_dir.join(&auto_mp3), vec![7u8; 2_048])
        .map_err(|e| format!("write mp3: {e}"))?;

    let mut async_kv = BTreeMap::new();
    // Legacy v17 mushaf-settings: dk_indopak + non-Hafs -> dk_v2, viewMode 'reading' -> 'list'
    async_kv.insert(
        "mushaf-settings".to_owned(),
        json!({
            "state": {
                "mushafRenderer": "dk_indopak",
                "viewMode": "reading",
                "rewayah": "bazzi",
                "showTranslation": true
            },
            "version": 17
        })
        .to_string(),
    );
    // Legacy fallback favoriteReciters (when primary `player-favorite-reciters-storage` is absent)
    async_kv.insert(
        "favoriteReciters".to_owned(),
        json!([MERGED_FROM_ID, "rec-minshawi"]).to_string(),
    );
    async_kv.insert(
        "favoriteRecitersTimestamps".to_owned(),
        json!({ MERGED_FROM_ID: 1_750_000_000_000_i64 }).to_string(),
    );
    // Legacy downloads-store with empty filePath and fileSize == 0
    async_kv.insert(
        "downloads-store".to_owned(),
        json!({
            "state": {
                "downloads": [{
                    "reciterId": MERGED_FROM_ID,
                    "surahId": 18,
                    "rewayatId": "rw9",
                    "filePath": "",
                    "fileSize": 0,
                    "status": "completed"
                }]
            },
            "version": 0
        })
        .to_string(),
    );

    let ios_paths = IosMigrationPaths {
        documents_dir: docs_dir.to_string_lossy().into_owned(),
        sqlite_dir: sqlite_dir.to_string_lossy().into_owned(),
        async_storage_dir: sandbox
            .path()
            .join("RCTAsyncLocalStorage_V1")
            .to_string_lossy()
            .into_owned(),
        app_group_dir: sandbox
            .path()
            .join("AppGroup")
            .to_string_lossy()
            .into_owned(),
        legacy_documents_mmkv_dir: None,
        app_group_defaults_json: None,
        current_apple_languages: vec!["en-US".to_owned()],
    };
    let bundle = build_ios_rn_v2_bundle(&ios_paths, async_kv, BTreeMap::new(), 1_792_000_000_000);

    let db_path = sandbox.path().join("ios_v4.db");
    let db = must_ok(UserDb::open(&db_path), "open ios db")?;
    let rep = must_ok(db.migrate_rn_v2_bundle(&bundle), "migrate ios")?;

    assert_eq!(rep.favorite_reciters_imported, 2);
    assert_eq!(rep.download_sizes_recomputed, 1);

    assert_eq!(
        must_ok(db.get_preference("mushaf.mushafRenderer"), "renderer")?.as_deref(),
        Some("\"dk_v2\"")
    );
    assert_eq!(
        must_ok(db.get_preference("mushaf.viewMode"), "viewMode")?.as_deref(),
        Some("\"list\"")
    );
    assert_eq!(
        must_ok(db.get_preference("mushaf.rewayah"), "rewayah")?.as_deref(),
        Some("\"al-bazzi\"")
    );

    let dls = must_ok(db.list_downloaded_surahs(), "list dls")?;
    assert_eq!(dls.len(), 1);
    assert_eq!(dls[0].reciter_id, MERGED_TO_ID);
    assert_eq!(dls[0].local_path, auto_mp3);
    assert_eq!(dls[0].file_size_bytes, 2_048);

    let ok_verify = must_ok(db.verify_rn_v2_migration(&bundle), "verify ok")?;
    assert!(ok_verify.passed, "mismatches: {:?}", ok_verify.mismatches);

    // Negative test: injecting a stale unmerged reciter row into target DB MUST fail verification!
    must_ok(
        db.add_favorite_reciter(&bayaan_db::FavoriteReciter {
            reciter_id: MERGED_FROM_ID.to_owned(),
            rewayat_id: None,
            created_at_ms: 1_792_000_000_000,
        }),
        "inject stale reciter",
    )?;
    let bad_verify = must_ok(db.verify_rn_v2_migration(&bundle), "verify bad")?;
    assert!(!bad_verify.passed);
    assert!(
        bad_verify
            .mismatches
            .iter()
            .any(|m| m.contains("unmerged reciter")),
        "expected unmerged reciter mismatch, got: {:?}",
        bad_verify.mismatches
    );

    Ok(())
}

// ── Test 9: Stage 9 Crash-Resume pendingTasbeeh Anti-Double-Count + Legacy Schema Parity ──

#[test]
fn stage9_crash_resume_with_mutated_widget_keys_never_double_counts_and_legacy_schemas_migrate()
-> TestResult {
    let sandbox = TempSandbox::new("m10_r1_remediation_db")?;

    // 1. Seed adhkar.db with partial count (5 out of 33) -> MUST NOT stamp completed = true!
    let adhkar_db_path = sandbox.path().join("adhkar.db");
    {
        let conn = must_ok(Connection::open(&adhkar_db_path), "open adhkar.db")?;
        must_ok(
            conn.execute_batch(
                "CREATE TABLE dhikr_favorites (dhikr_id TEXT PRIMARY KEY, created_at INTEGER);
                 CREATE TABLE dhikr_counts (dhikr_id TEXT PRIMARY KEY, count INTEGER NOT NULL, last_updated INTEGER);
                 INSERT INTO dhikr_favorites VALUES ('1', 1760000000000);
                 INSERT INTO dhikr_counts VALUES ('morning:1', 5, 1760000000000);",
            ),
            "seed adhkar.db",
        )?;
    }

    // 2. Test MAJOR-4: crash after Stage 9 (before Stage 10), then mutate BOTH unrelated widget keys
    //    (`config.42`, `widgets.adhkarSession`) AND another queue (`widgets.pendingEvents`), then resume!
    let mut bundle_pass1 = RnV2MigrationBundle {
        adhkar_db: Some(adhkar_db_path.clone()),
        app_group_defaults_json: Some(
            json!({
                "widgets.pendingTasbeeh": [
                    { "dhikrId": "subhanallah", "count": 7, "day": "2026-12-12", "reset": false }
                ],
                "widgets.adhkarSession": { "period": "morning", "index": 1 },
                "widgets.pendingEvents": [
                    { "name": "tap", "props": {}, "completedAtMs": 1_760_000_001_000_i64 }
                ]
            })
            .to_string(),
        ),
        widgets_prefs_json: Some(
            json!({
                "pendingTasbeeh": [
                    { "dhikrId": "alhamdulillah", "count": 11, "day": "2026-12-12", "reset": false }
                ],
                "config.42": { "reciterId": "initial-reciter", "theme": "light" }
            })
            .to_string(),
        ),
        migrated_at_ms: 1_760_000_100_000,
        ..Default::default()
    };

    // Add MINOR-1 legacy mushaf-settings v1 (uthmaniFont: 'v1' -> dk_v1),
    // MINOR-3 empty khatmah (`surahsCompleted: []` -> current_page == 1),
    // MAJOR-2 timing-set-rewayah single JSON map, analytics:daily reading/listening projection,
    // and RN `adhkar-session-v1` SavedSession normalization!
    bundle_pass1.async_storage_kv.insert(
        "mushaf-settings".to_owned(),
        json!({
            "state": {
                "arabicFontFamily": "Indopak",
                "uthmaniFont": "v1"
            },
            "version": 2
        })
        .to_string(),
    );
    bundle_pass1.async_storage_kv.insert(
        "adhkar-session-v1".to_owned(),
        json!({
            "listId": "morning-adhkar",
            "listTitle": "Morning Adhkar",
            "mode": "all",
            "loop": true,
            "dhikrId": "1",
            "positionSec": 6.5,
            "durationSec": 20.0,
            "lastActiveAt": 1_760_000_050_000_i64
        })
        .to_string(),
    );
    bundle_pass1.mmkv_values.insert(
        "analytics-aggregation".to_owned(),
        BTreeMap::from([
            (
                "analytics:khatmah:current".to_owned(),
                json!({
                    "id": "khatmah-empty-1",
                    "startedAt": "2026-12-01T00:00:00.000Z",
                    "surahsCompleted": []
                })
                .to_string()
                .into(),
            ),
            (
                "analytics:daily:2026-12-12".to_owned(),
                json!({
                    "date": "2026-12-12",
                    "listeningMs": 48_000,
                    "pagesRead": 4,
                    "pagesOpened": 6,
                    "reciters": {}
                }),
            ),
        ]),
    );
    bundle_pass1.mmkv_values.insert(
        "timing-set-rewayah".to_owned(),
        BTreeMap::from([
            ("rw-warsh-1".to_owned(), json!("warsh")),
            ("rw-shubah-1".to_owned(), json!("shouba")),
        ]),
    );

    let db_path = sandbox.path().join("stage9_resume.db");
    let db = must_ok(UserDb::open(&db_path), "open stage9 db")?;

    // Pass 1: Cancel right AFTER Stage 9 (completed_stages == 9, BEFORE Stage 10 Finalize!)
    let cancel = AtomicBool::new(false);
    let err = db.migrate_rn_v2_bundle_with_options(&bundle_pass1, Some(&cancel), |upd| {
        if upd.completed_stages == 9 {
            cancel.store(true, Ordering::SeqCst);
        }
    });
    assert!(
        matches!(err, Err(bayaan_models::BayaanError::Cancelled)),
        "expected cancellation before stage 10, got: {err:?}"
    );
    assert!(!must_ok(
        db.is_full_v2_migration_completed(),
        "not finished"
    )?);
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("subhanallah", "2026-12-12"),
                "ios tasbeeh"
            )?,
            "ios tasbeeh row"
        )?
        .count,
        7
    );
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("alhamdulillah", "2026-12-12"),
                "android tasbeeh"
            )?,
            "android tasbeeh row"
        )?
        .count,
        11
    );

    // Pass 2: Simulate widget mutations BEFORE resume (mutate `config.42`, `widgets.adhkarSession`,
    // AND even add a new pendingEvent so Stage 9's journal checksum changes and re-runs!)
    let mut bundle_pass2 = bundle_pass1.clone();
    bundle_pass2.app_group_defaults_json = Some(
        json!({
            "widgets.pendingTasbeeh": [
                { "dhikrId": "subhanallah", "count": 7, "day": "2026-12-12", "reset": false }
            ],
            "widgets.adhkarSession": { "period": "evening", "index": 4 },
            "widgets.pendingEvents": [
                { "name": "tap", "props": {}, "completedAtMs": 1_760_000_001_000_i64 },
                { "name": "tap2", "props": {}, "completedAtMs": 1_760_000_002_000_i64 }
            ]
        })
        .to_string(),
    );
    bundle_pass2.widgets_prefs_json = Some(
        json!({
            "pendingTasbeeh": [
                { "dhikrId": "alhamdulillah", "count": 11, "day": "2026-12-12", "reset": false }
            ],
            "config.42": { "reciterId": "updated-reciter", "theme": "dark" }
        })
        .to_string(),
    );

    let rep2 = must_ok(db.migrate_rn_v2_bundle(&bundle_pass2), "resume pass 2")?;
    assert_eq!(rep2.widget_pending_tasbeeh_drained, 0);
    assert!(must_ok(
        db.is_full_v2_migration_completed(),
        "finished after pass 2"
    )?);

    // CRITICAL MAJOR-4 ASSERTION: counts MUST remain 7 and 11 (NEVER doubled to 14 / 22)!
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("subhanallah", "2026-12-12"),
                "ios tasbeeh after"
            )?,
            "ios tasbeeh row after"
        )?
        .count,
        7
    );
    assert_eq!(
        must_some(
            must_ok(
                db.get_tasbih_progress("alhamdulillah", "2026-12-12"),
                "android tasbeeh after"
            )?,
            "android tasbeeh row after"
        )?
        .count,
        11
    );

    // MINOR-2: partial dhikr count (5) is NOT prematurely marked completed = true!
    let morning_1 = must_some(
        must_ok(
            db.get_tasbih_progress("morning:1", "2025-10-09"),
            "morning:1",
        )?,
        "morning:1 row",
    )?;
    assert_eq!(morning_1.count, 5);
    assert!(!morning_1.completed);

    // MINOR-1: v2 `uthmaniFont: "v1"` derived `mushafRenderer = "dk_v1"`, `Indopak` -> `Uthmani`
    assert_eq!(
        must_ok(db.get_preference("mushaf.mushafRenderer"), "v2 renderer")?.as_deref(),
        Some("\"dk_v1\"")
    );
    assert_eq!(
        must_ok(db.get_preference("mushaf.arabicFontFamily"), "v2 family")?.as_deref(),
        Some("\"Uthmani\"")
    );

    // MINOR-1b: v15 `qcf_v2` restores `showTajweed = true` (v19) and `showRewayahDiffs = true` (v21)
    let qcf_db = must_ok(UserDb::open_in_memory(), "qcf v15 db")?;
    let mut qcf_bundle = RnV2MigrationBundle {
        migrated_at_ms: 1_760_000_200_000,
        ..Default::default()
    };
    qcf_bundle.async_storage_kv.insert(
        "mushaf-settings".to_owned(),
        json!({
            "state": {
                "mushafRenderer": "qcf_v2",
                "showTajweed": false,
                "showRewayahDiffs": false,
                "rewayah": "warsh"
            },
            "version": 15
        })
        .to_string(),
    );
    must_ok(qcf_db.migrate_rn_v2_bundle(&qcf_bundle), "migrate qcf v15")?;
    assert_eq!(
        must_ok(qcf_db.get_preference("mushaf.showTajweed"), "qcf tajweed")?.as_deref(),
        Some("true")
    );
    assert_eq!(
        must_ok(
            qcf_db.get_preference("mushaf.showRewayahDiffs"),
            "qcf diffs"
        )?
        .as_deref(),
        Some("true")
    );

    // MINOR-3: empty khatmah_plans has current_page == 1 (matching start_page == 1, never 0!)
    let plans = must_ok(db.list_khatmah_plans(false), "khatmah plans")?;
    assert_eq!(plans.len(), 1);
    assert_eq!(plans[0].start_page, 1);
    assert_eq!(plans[0].current_page, 1);

    // MAJOR-2: `timing-set-rewayah` single JSON map + `analytics:daily:reading/listening` + `adhkar-session-v1`
    let timing_map_raw = must_some(
        must_ok(db.get_preference("timing-set-rewayah"), "timing map")?,
        "timing-set-rewayah map",
    )?;
    let timing_map: BTreeMap<String, String> =
        must_ok(serde_json::from_str(&timing_map_raw), "parse timing map")?;
    assert_eq!(
        timing_map.get("rw-warsh-1").map(String::as_str),
        Some("warsh")
    );
    assert_eq!(
        timing_map.get("rw-shubah-1").map(String::as_str),
        Some("shubah")
    );

    assert_eq!(
        must_ok(
            db.get_preference("analytics:daily:reading:2026-12-12"),
            "daily reading"
        )?
        .as_deref(),
        Some("4")
    );
    assert_eq!(
        must_ok(
            db.get_preference("analytics:daily:listening:2026-12-12"),
            "daily listening"
        )?
        .as_deref(),
        Some("48000")
    );

    let session_raw = must_some(
        must_ok(db.get_preference("adhkar-session-v1"), "adhkar-session-v1")?,
        "adhkar-session-v1 present",
    )?;
    let session_val: Value = must_ok(serde_json::from_str(&session_raw), "parse adhkar session")?;
    assert_eq!(session_val["listId"], "morning-adhkar");
    assert_eq!(session_val["status"], "paused");
    assert_eq!(session_val["error"], false);
    assert_eq!(session_val["trackToken"], 1);
    assert_eq!(session_val["loopSingle"], true);
    assert_eq!(session_val["positionSec"], 6.5);
    assert_eq!(session_val["durationSec"], 20.0);
    assert_eq!(session_val["lastActiveAtMs"], 1_760_000_050_000_i64);
    assert_eq!(session_val["items"][0]["dhikrId"], "1");

    Ok(())
}
