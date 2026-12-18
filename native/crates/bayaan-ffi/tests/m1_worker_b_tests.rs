//! End-to-end M1 Worker B integration tests covering:
//! 1. Phased non-blocking cold launch (`open_fast` + lazy open + `hydrate_background`)
//! 2. `BayaanEngineObserver` (`set_observer`, zero-lock callback delivery, `clear_observer`)
//! 3. `FfiCancellationToken` across hydration, reload, shaping, surah projection, search, migration
//! 4. Non-blocking Mushaf `RwLock::read`, concurrent readers, explicit `prefetch_mushaf_neighbors`,
//!    slim `FfiShapedPage`, QCF off-main-thread layout, 21 Tajweed rules & 14 Reading Themes
//! 5. Packed little-endian `Vec<u8>` FFI on `FfiHifzEngine` + invalid length validation
//! 6. Unified Audio & Mic mutual exclusion + Offline cross-surah Mushaf playback (0 CDN fetches)
//! 7. O(N) Tafseer chapter upsert, UserDb settings/analytics/search history, RecitationLog v4
//!    `added: bool` PK dismissal, Adhkar daily progress, DownloadCoordinator SHA-256 + orphan sweep,
//!    and deterministic `FfiLocalTimeContext` snapshots (Home 12 shelves, CarPlay, Widgets)

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineObserver, FfiAmbientSoundId, FfiAppSettingsPatch, FfiAudioChannel,
    FfiAudioSessionMode, FfiCancellationToken, FfiCarTabKind, FfiEngineEvent, FfiHifzEngine,
    FfiHifzMode, FfiHifzPipelineConfig, FfiHomeShelfKind, FfiIosMigrationPaths,
    FfiLocalTimeContext, FfiMemoryTier, FfiMushafPlaybackRequest, FfiMushafPlayerEffect,
    FfiStoragePaths, FfiSurahSortMode, FfiUnifiedAudioEffect,
};
use bayaan_models::{
    AdhkarTimeWindow, AudioSourceKind, AudioTrack, BayaanError, DownloadCommitAction, DownloadKind,
    DownloadSpec, DownloadState, LanguageCode, MushafScript, NumberingSystem, ReadingThemeMode,
    RecitationMistakeKind, RecitationPurpose, RecitationShownFlag, RecitationTakeAyah,
    RecitationTakeRecord, RecitationWordResult, RecitationWordResultKind, RewayahId, SearchQuery,
    SearchQueryKind, VerseKey,
};
use rusqlite::Connection;

static TEST_DIR_SEQ: AtomicU64 = AtomicU64::new(0);

struct TempDir {
    path: PathBuf,
}

impl TempDir {
    fn new() -> std::io::Result<Self> {
        let seq = TEST_DIR_SEQ.fetch_add(1, Ordering::Relaxed);
        let path = std::env::temp_dir().join(format!(
            "bayaan-ffi-m1-worker-b-{}-{seq}",
            std::process::id()
        ));
        let _ = std::fs::remove_dir_all(&path);
        std::fs::create_dir_all(&path)?;
        Ok(Self { path })
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDir {
    fn drop(&mut self) {
        let _ = std::fs::remove_dir_all(&self.path);
    }
}

struct RecordingObserver {
    events: Arc<Mutex<Vec<FfiEngineEvent>>>,
    engine_for_reentrancy_check: Option<Arc<BayaanEngine>>,
    dropped: Arc<AtomicBool>,
}

impl Drop for RecordingObserver {
    fn drop(&mut self) {
        self.dropped.store(true, Ordering::Release);
    }
}

impl BayaanEngineObserver for RecordingObserver {
    fn on_engine_event(&self, event: FfiEngineEvent) {
        // Prove Rust holds ZERO engine locks across callback delivery by calling locking
        // read methods back into BayaanEngine directly from inside on_engine_event!
        if let Some(ref eng) = self.engine_for_reentrancy_check {
            let _ = eng.is_hydrated();
            let _ = eng.asset_status();
            let _ = eng.audio_unified_snapshot();
        }
        if let Ok(mut guard) = self.events.lock() {
            guard.push(event);
        }
    }
}

fn friday_afternoon_time() -> FfiLocalTimeContext {
    // 2026-04-17 is a Friday (Gregorian weekday 6 = Fri), 14:30 UTC
    FfiLocalTimeContext {
        now_unix_ms: 1_776_436_200_000,
        local_ymd: "2026-04-17".to_owned(),
        local_hour: 14,
        local_weekday: 6,
        tz_offset_minutes: 0,
    }
}

fn bedtime_monday_time() -> FfiLocalTimeContext {
    // 2026-04-13 is a Monday (weekday 2), 22:00 UTC
    FfiLocalTimeContext {
        now_unix_ms: 1_776_117_600_000,
        local_ymd: "2026-04-13".to_owned(),
        local_hour: 22,
        local_weekday: 2,
        tz_offset_minutes: 0,
    }
}

fn create_synthetic_timestamps_db(path: &std::path::Path) {
    let conn = Connection::open(path).expect("create timestamps.db");
    conn.execute_batch(
        "CREATE TABLE timestamp_meta (
            rewayat_id TEXT PRIMARY KEY,
            slug TEXT NOT NULL,
            source TEXT NOT NULL,
            audio_source TEXT NOT NULL,
            version INTEGER NOT NULL,
            total_ayahs INTEGER NOT NULL,
            has_word_segments INTEGER NOT NULL,
            audio_url_pattern TEXT,
            url_padding TEXT NOT NULL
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
         INSERT INTO timestamp_meta VALUES ('hafs-1', 'alafasy', 'qdc', 'r2', 2, 12, 0, NULL, '3');",
    )
    .expect("timestamps schema");

    // Surah 1: 7 ayahs (0..35_000 ms)
    for ayah in 1..=7u16 {
        let from = i64::from(ayah - 1) * 5_000;
        let to = i64::from(ayah) * 5_000;
        conn.execute(
            "INSERT INTO ayah_timestamps VALUES ('hafs-1', 1, ?1, ?2, ?3, 5000)",
            (i64::from(ayah), from, to),
        )
        .expect("insert s1 timing");
    }
    // Surah 2: 5 ayahs (0..25_000 ms)
    for ayah in 1..=5u16 {
        let from = i64::from(ayah - 1) * 5_000;
        let to = i64::from(ayah) * 5_000;
        conn.execute(
            "INSERT INTO ayah_timestamps VALUES ('hafs-1', 2, ?1, ?2, ?3, 5000)",
            (i64::from(ayah), from, to),
        )
        .expect("insert s2 timing");
    }
}

fn create_synthetic_mushaf_dir(mushaf_dir: &std::path::Path) {
    let dk_dir = mushaf_dir.join("digitalkhatt");
    std::fs::create_dir_all(&dk_dir).expect("mkdir digitalkhatt");

    let layout_conn =
        Connection::open(dk_dir.join("digital-khatt-15-lines.db")).expect("layout db");
    layout_conn
        .execute_batch(
            "CREATE TABLE info (name TEXT, value TEXT);
             CREATE TABLE pages (
                page_number INTEGER,
                line_number INTEGER,
                line_type TEXT,
                is_centered INTEGER,
                first_word_id INTEGER,
                last_word_id INTEGER,
                surah_number INTEGER
             );",
        )
        .expect("layout schema");

    let hafs_words_path = dk_dir.join(RewayahId::Hafs.words_db_filename());
    let words_conn = Connection::open(&hafs_words_path).expect("words db");
    words_conn
        .execute_batch(
            "CREATE TABLE words (
                id INTEGER PRIMARY KEY,
                location TEXT,
                surah INTEGER,
                ayah INTEGER,
                word INTEGER,
                text TEXT
             );",
        )
        .expect("words schema");

    // Populate 4 pages: page 1 (Fatiha 1:1..1:7), pages 2..4 (Baqarah 2:1..2:3)
    let fatiha_words: [(u16, u16, &str); 14] = [
        (1, 1, "بِسْمِ"),
        (1, 2, "ٱللَّهِ"),
        (1, 3, "ٱلرَّحْمَٰنِ"),
        (1, 4, "ٱلرَّحِيمِ"),
        (1, 5, "۝١"),
        (2, 1, "ٱلْحَمْدُ"),
        (2, 2, "لِلَّهِ"),
        (2, 3, "۝٢"),
        (3, 1, "ٱلرَّحْمَٰنِ"),
        (3, 2, "۝٣"),
        (4, 1, "مَٰلِكِ"),
        (4, 2, "۝٤"),
        (5, 1, "إِيَّاكَ"),
        (5, 2, "۝٥"),
    ];
    let mut id = 1u32;
    for (ayah, pos, txt) in fatiha_words {
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 1, ?3, ?4, ?5)",
                (
                    id,
                    format!("1:{ayah}:{pos}"),
                    i64::from(ayah),
                    i64::from(pos),
                    txt,
                ),
            )
            .expect("insert word");
        id += 1;
    }
    // Remaining 2 verses of Fatiha (1:6, 1:7) so surah 1 has all 7 verses
    for (ayah, txt, mark) in [(6u16, "ٱهْدِنَا", "۝٦"), (7u16, "صِرَٰطَ", "۝٧")]
    {
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 1, ?3, 1, ?4)",
                (id, format!("1:{ayah}:1"), i64::from(ayah), txt),
            )
            .expect("insert w1");
        id += 1;
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 1, ?3, 2, ?4)",
                (id, format!("1:{ayah}:2"), i64::from(ayah), mark),
            )
            .expect("insert w2");
        id += 1;
    }
    let page1_last_id = id - 1;

    layout_conn
        .execute(
            "INSERT INTO pages VALUES (1, 1, 'surah_name', 1, NULL, NULL, 1)",
            [],
        )
        .expect("p1 banner");
    layout_conn
        .execute(
            "INSERT INTO pages VALUES (1, 2, 'ayah', 1, 1, ?1, 1)",
            [page1_last_id],
        )
        .expect("p1 ayah line");

    // Pages 2, 3, 4 each have one verse from Surah 2
    for page in 2..=4u16 {
        let ayah = page - 1;
        let first_id = id;
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 2, ?3, 1, 'الٓمٓ')",
                (id, format!("2:{ayah}:1"), i64::from(ayah)),
            )
            .expect("insert p2..4 word");
        id += 1;
        words_conn
            .execute(
                "INSERT INTO words VALUES (?1, ?2, 2, ?3, 2, ?4)",
                (
                    id,
                    format!("2:{ayah}:2"),
                    i64::from(ayah),
                    format!("۝{ayah}"),
                ),
            )
            .expect("insert p2..4 end");
        let last_id = id;
        id += 1;
        layout_conn
            .execute(
                "INSERT INTO pages VALUES (?1, 1, 'ayah', 0, ?2, ?3, 2)",
                (i64::from(page), first_id, last_id),
            )
            .expect("insert page line");
    }
    drop(words_conn);
    std::fs::copy(
        &hafs_words_path,
        dk_dir.join(RewayahId::Warsh.words_db_filename()),
    )
    .expect("copy warsh words db");
}

fn create_synthetic_assets_dir(root: &std::path::Path) {
    let db_dir = root.join("databases");
    let data_dir = root.join("data");
    std::fs::create_dir_all(&db_dir).expect("mkdir databases");
    std::fs::create_dir_all(&data_dir).expect("mkdir data");

    create_synthetic_mushaf_dir(&db_dir.join("mushaf"));
    create_synthetic_timestamps_db(&db_dir.join("timestamps.db"));

    std::fs::write(
        data_dir.join("qcf-pages.json"),
        r#"{
          "pages": {
            "1": [
              {"line_number": 1, "line_type": "surah_name", "is_centered": true, "surah_number": 1, "words": []},
              {"line_number": 2, "line_type": "ayah", "is_centered": true, "surah_number": 1, "words": [
                {"id": 1, "surah": 1, "ayah": 1, "position": 1, "glyph": "\uFC01", "is_ayah_end": false},
                {"id": 2, "surah": 1, "ayah": 1, "position": 2, "glyph": "\uFC02", "is_ayah_end": true}
              ]}
            ]
          }
        }"#,
    )
    .expect("write qcf-pages.json");

    std::fs::write(
        data_dir.join("adhkar.json"),
        r#"{
          "categories": [
            {"id": "27", "title": "Words of remembrance for morning and evening", "broad_tags": ["Morning", "Evening"], "dhikr_count": 1}
          ],
          "adhkar": [
            {"id": "dhikr-1", "category_id": "27", "arabic": "سُبْحَانَ اللَّهِ", "translation": "Glory be to Allah", "repeat_count": 33, "order_index": 0}
          ],
          "super_category_dhikr_ids": {
            "morning-adhkar": ["dhikr-1"],
            "evening-adhkar": ["dhikr-1"]
          },
          "super_category_audio_overrides": {}
        }"#,
    )
    .expect("write adhkar.json");

    std::fs::write(
        data_dir.join("reciters-fallback.json"),
        r#"[
          {
            "id": "alafasy",
            "name": "Mishary Alafasi",
            "name_arabic": "مشاري العفاسي",
            "slug": "mishary-alafasy",
            "rewayat": [
              {
                "id": "hafs-1",
                "name": "Hafs A'n Assem",
                "style": "murattal",
                "server": "https://server8.mp3quran.net/afs",
                "surah_total": 114,
                "surah_list": [1, 2, 18, 67, 114]
              }
            ]
          }
        ]"#,
    )
    .expect("write reciters-fallback.json");
}

#[test]
fn phased_cold_launch_lazy_open_observer_and_cancellation() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);
    let user_db_path = tmp.path().join("user.db");

    // Phase 1: open_fast opens ONLY UserDb + embedded en/ar locales (zero read-only DBs yet!)
    let engine = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        Some(user_db_path.to_string_lossy().into_owned()),
        LanguageCode::En,
        FfiMemoryTier::LowRam2Gb,
    )
    .expect("open_fast");

    assert!(!engine.is_hydrated());
    let before = engine.asset_status().expect("asset_status before");
    assert!(!before.mushaf_loaded);
    assert!(!before.adhkar_loaded);
    assert!(!before.reciters_loaded);
    assert!(!before.timestamps_loaded);
    // Embedded en/ar locales work immediately before hydrate_background!
    assert_eq!(engine.current_language(), LanguageCode::En);
    assert!(!engine.translate("common:cancel".into()).is_empty());

    // Transparent lazy-open: query Adhkar BEFORE hydrate_background -> opens ONLY Adhkar!
    let supers = engine
        .list_adhkar_super_categories()
        .expect("lazy open adhkar");
    assert_eq!(supers.len(), 29);
    let mid = engine.asset_status().expect("asset_status mid");
    assert!(mid.adhkar_loaded);
    assert!(!mid.mushaf_loaded);

    // Pre-cancelled token cancels hydrate_background promptly
    let pre_cancel = FfiCancellationToken::new();
    pre_cancel.cancel();
    assert!(pre_cancel.is_cancelled());
    assert!(matches!(
        engine.hydrate_background(Some(Arc::clone(&pre_cancel))),
        Err(BayaanError::Cancelled)
    ));
    assert!(!engine.is_hydrated());

    // Register observer with re-entrancy check to verify ZERO locks held across on_engine_event
    let events = Arc::new(Mutex::new(Vec::new()));
    let dropped = Arc::new(AtomicBool::new(false));
    engine
        .set_observer(Box::new(RecordingObserver {
            events: Arc::clone(&events),
            engine_for_reentrancy_check: Some(Arc::clone(&engine)),
            dropped: Arc::clone(&dropped),
        }))
        .expect("set_observer");

    // Phase 2: hydrate_background completes & emits AssetsHydrated
    let report = engine.hydrate_background(None).expect("hydrate_background");
    assert!(engine.is_hydrated());
    assert!(report.mushaf_loaded);
    assert!(report.timestamps_loaded);
    assert!(report.adhkar_loaded);
    assert!(report.reciters_loaded);
    assert!(
        events
            .lock()
            .expect("events")
            .iter()
            .any(|e| matches!(e, FfiEngineEvent::AssetsHydrated { .. }))
    );

    // Cancellation on reload_assets_dir, shaping, surah projection, search, migration
    assert!(matches!(
        engine.reload_assets_dir(
            assets_dir.to_string_lossy().into_owned(),
            Some(Arc::clone(&pre_cancel))
        ),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.shape_mushaf_page_for_rewayah(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            390.0,
            24.0,
            false,
            true,
            Some(Arc::clone(&pre_cancel))
        ),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.get_verse_by_verse_surah_numbered(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            false,
            true,
            NumberingSystem::Arab,
            Some(Arc::clone(&pre_cancel))
        ),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.search_quran(
            SearchQuery {
                raw: "الله".into(),
                normalized: "الله".into(),
                kind: SearchQueryKind::Text,
                limit: 10,
                offset: 0,
            },
            Some(Arc::clone(&pre_cancel))
        ),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.search_quran_text("الله".into(), 10, 0, Some(Arc::clone(&pre_cancel))),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.search_translations("Allah".into(), vec![], 10, Some(Arc::clone(&pre_cancel))),
        Err(BayaanError::Cancelled)
    ));
    assert!(matches!(
        engine.migrate_ios_rn_v2(
            FfiIosMigrationPaths {
                documents_dir: tmp.path().to_string_lossy().into_owned(),
                sqlite_dir: tmp.path().to_string_lossy().into_owned(),
                async_storage_dir: tmp.path().to_string_lossy().into_owned(),
                app_group_dir: tmp.path().to_string_lossy().into_owned(),
                legacy_documents_mmkv_dir: None,
                app_group_defaults_json: None,
                current_apple_languages: vec!["en".into()],
            },
            Some(Arc::clone(&pre_cancel))
        ),
        Err(BayaanError::Cancelled)
    ));

    // clear_observer drops the observer cleanly (preventing ARC retain cycles)
    assert!(!dropped.load(Ordering::Acquire));
    engine.clear_observer().expect("clear_observer");
    assert!(dropped.load(Ordering::Acquire));
}

#[test]
fn non_blocking_mushaf_reads_slim_shaped_page_qcf_layout_themes_and_tajweed() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);

    let engine = BayaanEngine::open_assets_dir(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::LowRam2Gb,
    )
    .expect("open_assets_dir");

    // 1. Canonical 21 Tajweed rules (20 Hafs + silah #8A4FFF) & 14 Reading Themes (7 Light + 7 Dark)
    let rules = engine.tajweed_rule_definitions();
    assert_eq!(rules.len(), 21);
    assert_eq!(rules[20].key, "silah");
    assert_eq!(rules[20].color_hex, "#8A4FFF");
    assert!(!rules[20].hafs_only);
    assert!(rules[..20].iter().all(|r| r.hafs_only));

    let themes = engine.reading_theme_definitions();
    assert_eq!(themes.len(), 14);
    assert_eq!(themes, engine.get_reading_themes());
    assert_eq!(
        themes
            .iter()
            .filter(|t| t.mode == ReadingThemeMode::Light)
            .count(),
        7
    );
    assert_eq!(
        themes
            .iter()
            .filter(|t| t.mode == ReadingThemeMode::Dark)
            .count(),
        7
    );

    // 2. Non-blocking load_page loads ONLY page 2 (zero sync neighbor prefetch!)
    let _p2 = engine
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 2)
        .expect("load p2");
    assert_eq!(engine.cache_stats().expect("stats").live_pages, 1);

    // Explicit background prefetch_mushaf_neighbors warms [1, 2, 3]
    let newly_loaded = engine
        .prefetch_mushaf_neighbors(MushafScript::Madani1421, RewayahId::Hafs, 2)
        .expect("prefetch neighbors");
    assert_eq!(newly_loaded, 2);
    assert_eq!(engine.cache_stats().expect("stats").live_pages, 3);

    // 3. Concurrent RwLock::read across multiple threads never deadlocks or fails
    let mut handles = Vec::new();
    for page in 1..=4u16 {
        let eng = Arc::clone(&engine);
        handles.push(thread::spawn(move || {
            let shaped = eng
                .shape_mushaf_page_for_rewayah(
                    MushafScript::Madani1421,
                    RewayahId::Hafs,
                    page,
                    390.0,
                    24.0,
                    false,
                    true,
                    None,
                )
                .expect("concurrent shape");
            // Verify slim FfiShapedPage invariant: word glyph ranges index cleanly into line.glyphs
            for line in &shaped.lines {
                for word in &line.words {
                    let end = (word.glyph_start as usize) + (word.glyph_len as usize);
                    assert!(end <= line.glyphs.len());
                }
                for span in &line.tajweed_spans {
                    assert!(span.rule_id <= 20);
                }
            }
            let _geom = eng
                .layout_page(
                    MushafScript::Madani1421,
                    RewayahId::Hafs,
                    page,
                    390.0,
                    844.0,
                )
                .expect("concurrent layout");
        }));
    }
    for h in handles {
        h.join().expect("thread succeeded");
    }

    // 4. Hafs-only Tajweed gating: Warsh returns empty spans while Hafs returns spans
    let warsh_spans = engine
        .get_page_tajweed_spans_for_rewayah(MushafScript::Madani1421, RewayahId::Warsh, 1, false)
        .expect("warsh spans");
    assert!(warsh_spans.iter().all(|line| line.spans.is_empty()));
    let hafs_spans = engine
        .get_page_tajweed_spans_for_rewayah(MushafScript::Madani1421, RewayahId::Hafs, 1, false)
        .expect("hafs spans");
    assert!(!hafs_spans.is_empty());

    // 5. Rewayah verse units derivation + Arabic text + WBW URL builder
    let units = engine
        .rewayah_verse_units_for_surah(RewayahId::Hafs, 1)
        .expect("fatiha units");
    assert_eq!(units.len(), 7);
    assert_eq!(units[0].key, "1:1");
    assert_eq!(units[0].anchor_key, "1:1");

    let mapped = engine
        .map_hafs_to_rewayah_units(RewayahId::Hafs, vec![VerseKey { surah: 1, ayah: 1 }])
        .expect("map hafs");
    assert_eq!(mapped.len(), 1);
    assert_eq!(mapped[0].surah, 1);
    assert_eq!(mapped[0].ayah, 1);

    let text = engine
        .get_verse_arabic_text(RewayahId::Hafs, VerseKey { surah: 1, ayah: 1 })
        .expect("verse arabic text");
    assert!(text.contains("بِسْمِ"));

    assert_eq!(
        engine.build_wbw_word_audio_url(2, 255, 3).expect("wbw url"),
        "https://audio.qurancdn.com/wbw/002_255_003.mp3"
    );
    assert!(matches!(
        engine.build_wbw_word_audio_url(2, 255, 0),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // 6. Off-main-thread QCF layout by page number (zero FfiQcfPage round-trip)
    let placed = engine
        .layout_qcf_page_by_number(1, None, 350.0, 600.0, 20.0, 12.0, 38.0, true)
        .expect("layout_qcf_page_by_number");
    assert_eq!(placed.len(), 2);
    assert_eq!(placed[1].word_xs.len(), 2);

    // 7. on_memory_pressure returns structured FfiMemoryEvictionReport
    let eviction = engine.on_memory_pressure().expect("memory pressure");
    assert!(eviction.evicted_pages >= 2);
    assert!(eviction.evicted_rewayah_units >= 1);
}

#[test]
fn hifz_engine_packed_little_endian_ffi_and_validation() {
    let ref_mini = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("bayaan-hifz")
        .join("tests")
        .join("fixtures")
        .join("ref-mini.json");
    let ref_bytes = std::fs::read(&ref_mini).expect("read ref-mini.json");
    let hifz = FfiHifzEngine::new_from_ref_bytes(ref_bytes).expect("hifz engine from bytes");

    let cfg = FfiHifzPipelineConfig {
        mode: FfiHifzMode::HideAll,
        enable_second_look: false,
        hint_after_ms: 4_000,
        check_mistakes: true,
    };
    let words = hifz
        .start_session_range(1, 1, 1, 1, cfg)
        .expect("start session range");
    assert_eq!(words.len(), 4);

    // Switch mode and toggle hide_text
    let blurred = hifz.set_mode(FfiHifzMode::BlurWords).expect("blur mode");
    assert_eq!(blurred.len(), 4);
    let hidden_again = hifz.set_hide_text(true).expect("hide text again");
    assert_eq!(hidden_again.len(), 4);
    let _ = hifz.set_hide_text(false).expect("disable hide text");

    // Reject odd-length PCM LE bytes with InvalidArgument (zero panics!)
    assert!(matches!(
        hifz.feed_pcm_chunk_le(vec![0u8; 3]),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // Feed valid 480 ms (7,680 samples = 15,360 bytes) of LE PCM
    let pcm_le: Vec<u8> = (0..7_680i16)
        .flat_map(|i| ((i % 200) * 10).to_le_bytes())
        .collect();
    let step = hifz.feed_pcm_chunk_le(pcm_le).expect("feed_pcm_chunk_le");
    assert_eq!(step.fbank_windows_f32_le.len() % 4, 0);

    // Drain tail windows cleanly
    let tail = hifz.drain_tail_windows().expect("drain_tail_windows");
    assert_eq!(tail.fbank_windows_f32_le.len() % 4, 0);

    // Reject misaligned f32 LE logits bytes
    assert!(matches!(
        hifz.feed_ctc_logits_le(vec![0u8; 5], 1, 38),
        Err(BayaanError::InvalidArgument { .. })
    ));
    assert!(matches!(
        hifz.submit_judge_logits_le(0, vec![0u8; 6], 1),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // Feed valid 2-frame blank CTC logits (LE f32, VOCAB_SIZE = 38) & finish session
    let vocab = 38usize;
    let frames = 2usize;
    let mut logits_le = Vec::with_capacity(frames * vocab * 4);
    for _ in 0..frames {
        for v in 0..vocab {
            let val: f32 = if v == 0 { 0.0 } else { -10.0 };
            logits_le.extend_from_slice(&val.to_le_bytes());
        }
    }
    let diff = hifz
        .feed_ctc_logits_le(logits_le, frames as u32, vocab as u32)
        .expect("feed_ctc_logits_le");
    assert!(diff.judge_requests.is_empty());

    let _ = hifz.judge_fail_open_le(0).expect("judge_fail_open_le");
    let _summary = hifz.finish_session_le().expect("finish_session_le");
}

#[test]
fn unified_audio_mic_exclusion_and_offline_cross_surah_mushaf_playback() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);

    let engine = BayaanEngine::open_assets_dir(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_assets_dir");

    let events = Arc::new(Mutex::new(Vec::new()));
    let dropped = Arc::new(AtomicBool::new(false));
    engine
        .set_observer(Box::new(RecordingObserver {
            events: Arc::clone(&events),
            engine_for_reentrancy_check: Some(Arc::clone(&engine)),
            dropped,
        }))
        .expect("set_observer");

    // 1. Start Main surah + enable Ambient Rain (Ambient must NOT steal active_channel!)
    let track = AudioTrack {
        id: "s1".into(),
        source: AudioSourceKind::Main,
        title: "Al-Fatihah".into(),
        subtitle: "Hafs".into(),
        artist: "Alafasy".into(),
        url: "https://server8.mp3quran.net/afs/001.mp3".into(),
        local_path: None,
        artwork_url: None,
        duration_ms: Some(35_000),
        surah: Some(1),
        ayah: None,
        reciter_id: Some("alafasy".into()),
        rewayah_id: Some("hafs-1".into()),
    };
    let t_main = engine
        .audio_unified_load_queue(AudioSourceKind::Main, vec![track], 0, true)
        .expect("load main");
    assert_eq!(t_main.active_channel, FfiAudioChannel::Main);

    let t_rain = engine
        .audio_set_ambient(FfiAmbientSoundId::Rain, 0.35, true)
        .expect("ambient rain");
    assert_eq!(t_rain.active_channel, FfiAudioChannel::Main);

    // Position sync MUST NOT spam observer AudioTransition events
    let event_count_before_sync = events.lock().expect("events").len();
    let _ = engine
        .audio_unified_sync_position_ms(AudioSourceKind::Main, 1_000)
        .expect("sync pos");
    assert_eq!(
        events.lock().expect("events").len(),
        event_count_before_sync
    );

    // 2. Activating Tilawa mic atomically pauses Main + Ambient and switches session to MicCapture
    let t_mic = engine.set_mic_active(true).expect("mic on");
    assert_eq!(t_mic.active_channel, FfiAudioChannel::MicActive);
    assert!(t_mic.mic_active);
    assert_eq!(t_mic.session_mode, FfiAudioSessionMode::MicCapture);
    assert!(t_mic.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::PauseChannel {
            channel: FfiAudioChannel::Main
        }
    )));
    assert!(
        t_mic
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::PauseAllAmbient))
    );

    // 3. Starting Mushaf playback at 1:7 stops Mic & loads local timings (ZERO CDN FetchTimestamps!)
    let t_mushaf = engine
        .mushaf_player_start(FfiMushafPlaybackRequest {
            rewayat_id: "hafs-1".into(),
            reciter_name: "Alafasy".into(),
            server_url: "https://server8.mp3quran.net/afs".into(),
            surah: 1,
            start_ayah: 7,
            range_start_surah: None,
            range_start_ayah: None,
            range_end_surah: None,
            range_end_ayah: None,
            verse_repeat: 1,
            range_repeat: 1,
            rate: 1.0,
            reciter_rewayah_name: Some("Hafs A'n Assem".into()),
            mushaf_rewayah: None,
            reciter_id: None,
        })
        .expect("mushaf start");
    assert_eq!(t_mushaf.active_channel, FfiAudioChannel::Mushaf);
    assert!(!t_mushaf.mic_active);
    assert!(
        t_mushaf
            .effects
            .iter()
            .any(|e| matches!(e, FfiUnifiedAudioEffect::StopRecitation { .. }))
    );
    assert!(!t_mushaf.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));

    // 4. Cross-surah offline transition: 1:7 -> 2:1 via mushaf_player_on_surah_ended (ZERO CDN FetchTimestamps!)
    let t_s2 = engine
        .mushaf_player_on_surah_ended()
        .expect("offline transition to surah 2");
    assert_eq!(t_s2.mushaf_state.current_surah, 2);
    assert_eq!(t_s2.mushaf_state.current_ayah, 1);
    assert!(!t_s2.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));
    assert!(t_s2.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::LoadSurahAudio {
                surah: 2,
                ayah: 1,
                ..
            }
        }
    )));

    // 5. Step backward across surah boundary offline: 2:1 -> 1:7 (ZERO CDN FetchTimestamps!)
    let t_back = engine
        .mushaf_player_previous_verse()
        .expect("offline previous verse to 1:7");
    assert_eq!(t_back.mushaf_state.current_surah, 1);
    assert_eq!(t_back.mushaf_state.current_ayah, 7);
    assert!(!t_back.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::MushafPlayer {
            effect: FfiMushafPlayerEffect::FetchTimestamps { .. }
        }
    )));

    // 6. Playing ephemeral Word Study clip pauses Mushaf
    let t_word = engine
        .audio_play_word(
            VerseKey {
                surah: 2,
                ayah: 255,
            },
            3,
            None,
        )
        .expect("play word");
    assert_eq!(t_word.active_channel, FfiAudioChannel::Word);
    assert!(t_word.effects.iter().any(|e| matches!(
        e,
        FfiUnifiedAudioEffect::PauseChannel {
            channel: FfiAudioChannel::Mushaf
        }
    )));
    let t_word_done = engine.audio_on_word_ended().expect("word ended");
    assert_eq!(t_word_done.active_channel, FfiAudioChannel::Idle);

    engine.clear_observer().expect("clear_observer");
}

#[test]
fn settings_tafseer_recitation_log_v4_downloads_adhkar_and_time_snapshots() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);
    let user_db_path = tmp.path().join("user.db");

    let engine = BayaanEngine::open_assets_dir(
        assets_dir.to_string_lossy().into_owned(),
        Some(user_db_path.to_string_lossy().into_owned()),
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_assets_dir");

    // 1. O(N) incremental Tafseer chapter upsert + delete
    let ch1 = r#"{"tafsirs":[{"verse_key":"1:1","text":"<p>Surah 1</p>"}]}"#;
    let ch2 = r#"{"tafsirs":[{"verse_key":"2:1","text":"<p>Surah 2 v1</p>"}]}"#;
    let ch2_updated = r#"{"tafsirs":[{"verse_key":"2:1","text":"<p>Surah 2 v2</p>"}]}"#;
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 1, ch1.into())
            .expect("ch1"),
        1
    );
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 2, ch2.into())
            .expect("ch2"),
        1
    );
    assert_eq!(
        engine
            .import_tafseer_chapter_json("16".into(), 2, ch2_updated.into())
            .expect("ch2 update"),
        1
    );
    let tf1 = engine
        .get_verse_tafaseer(1, 1, vec!["16".into()])
        .expect("get 1:1");
    let tf2 = engine
        .get_verse_tafaseer(2, 1, vec!["16".into()])
        .expect("get 2:1");
    assert_eq!(tf1.len(), 1);
    assert!(tf2[0].plain_text.contains("Surah 2 v2"));
    assert!(
        engine
            .delete_downloaded_tafseer("16".into())
            .expect("del tf")
    );
    assert!(
        engine
            .get_verse_tafaseer(1, 1, vec!["16".into()])
            .expect("after del")
            .is_empty()
    );

    // 2. Settings, What's New, Analytics Consent, Search History, Catalog Version, Surah Sorting
    assert!(engine.whats_new_should_show("4.0.0".into()).expect("wn1"));
    engine.whats_new_mark_seen("4.0.0".into()).expect("wn mark");
    assert!(!engine.whats_new_should_show("4.0.0".into()).expect("wn2"));

    let initial_settings = engine.get_app_settings().expect("initial settings");
    assert!(initial_settings.recitation_check_mistakes);
    assert!(!initial_settings.recitation_check_tashkeel);
    assert!(!initial_settings.recitation_check_tajweed);
    assert!(initial_settings.recitation_mistake_haptics);
    assert!(initial_settings.haptics_enabled);

    let updated_settings = engine
        .update_app_settings(FfiAppSettingsPatch {
            language: Some(LanguageCode::Ar),
            reading_theme_id: Some("parchment".into()),
            recitation_hide_text: Some(true),
            recitation_check_mistakes: Some(false),
            recitation_check_tashkeel: Some(true),
            recitation_check_tajweed: Some(true),
            recitation_mistake_haptics: Some(false),
            arabic_font_scale: Some(1.35),
            ..FfiAppSettingsPatch::default()
        })
        .expect("update settings");
    assert_eq!(updated_settings.language, LanguageCode::Ar);
    assert_eq!(engine.current_language(), LanguageCode::Ar);
    assert_eq!(updated_settings.reading_theme_id, "parchment");
    assert!(updated_settings.recitation_hide_text);
    assert!(!updated_settings.recitation_check_mistakes);
    assert!(updated_settings.recitation_check_tashkeel);
    assert!(updated_settings.recitation_check_tajweed);
    assert!(!updated_settings.recitation_mistake_haptics);
    assert!(
        updated_settings.haptics_enabled,
        "recitation_mistake_haptics must remain independent from general haptics_enabled"
    );

    // Reload persisted settings from UserDb and verify recitation toggles survive!
    let reloaded_settings = engine.get_app_settings().expect("reloaded settings");
    assert!(!reloaded_settings.recitation_check_mistakes);
    assert!(reloaded_settings.recitation_check_tashkeel);
    assert!(reloaded_settings.recitation_check_tajweed);
    assert!(!reloaded_settings.recitation_mistake_haptics);
    assert!(reloaded_settings.recitation_hide_text);

    // Backward compatibility: legacy `app:settings:v1` JSON without the two new recitation fields
    // MUST deserialize cleanly preserving existing fields and defaulting both new fields to `true`!
    let legacy_json = r#"{
        "language":"En",
        "reading_theme_id":"parchment",
        "dark_reading_theme_id":"obsidian",
        "mushaf_script":"Madani1421",
        "rewayah":"Hafs",
        "tajweed_enabled":true,
        "rewayah_highlights_enabled":true,
        "allah_name_highlight_color":null,
        "keep_screen_awake":true,
        "arabic_font_scale":1.25,
        "translation_font_scale":1.0,
        "active_translation_ids":["saheeh"],
        "active_tafseer_id":"169",
        "default_reciter_id":null,
        "default_rewayat_id":null,
        "playback_speed":1.5,
        "recitation_hide_text":true,
        "haptics_enabled":false,
        "analytics_consent":true,
        "updated_at_ms":12345
    }"#;
    engine
        .set_preference("app:settings:v1".into(), legacy_json.into(), 12345)
        .expect("write legacy settings json");
    let migrated_settings = engine.get_app_settings().expect("migrated settings");
    assert_eq!(migrated_settings.reading_theme_id, "parchment");
    assert!(migrated_settings.tajweed_enabled);
    assert!(migrated_settings.recitation_hide_text);
    assert!(!migrated_settings.haptics_enabled);
    assert!(migrated_settings.recitation_check_mistakes);
    assert!(!migrated_settings.recitation_check_tashkeel);
    assert!(!migrated_settings.recitation_check_tajweed);
    assert!(migrated_settings.recitation_mistake_haptics);
    // Restore expected state for rest of test
    let _ = engine
        .update_app_settings(FfiAppSettingsPatch {
            language: Some(LanguageCode::Ar),
            reading_theme_id: Some("parchment".into()),
            recitation_hide_text: Some(true),
            arabic_font_scale: Some(1.35),
            ..FfiAppSettingsPatch::default()
        })
        .expect("restore settings");

    // Invalid theme ID rejected cleanly
    assert!(matches!(
        engine.update_app_settings(FfiAppSettingsPatch {
            reading_theme_id: Some("nonexistent-theme".into()),
            ..FfiAppSettingsPatch::default()
        }),
        Err(BayaanError::InvalidArgument { .. })
    ));

    // Analytics consent default true, opt-out suppresses recording
    assert!(engine.analytics_get_consent().expect("consent default"));
    assert_eq!(
        engine
            .analytics_record_daily_reading("2026-04-17".into(), 5)
            .expect("rec reading"),
        5
    );
    engine.analytics_set_consent(false).expect("opt out");
    assert_eq!(
        engine
            .analytics_record_daily_reading("2026-04-17".into(), 10)
            .expect("suppressed"),
        0
    );

    let hist = engine
        .search_history_push("quran".into(), "الرحمن".into())
        .expect("push hist");
    assert_eq!(hist, vec!["الرحمن".to_owned()]);
    engine.search_history_clear("quran".into()).expect("clear");
    assert!(
        engine
            .search_history_list("quran".into())
            .expect("empty")
            .is_empty()
    );

    assert!(
        engine
            .catalog_check_version("2026-04-17-v2".into())
            .expect("newer")
    );
    assert!(
        !engine
            .catalog_check_version("2026-04-17-v2".into())
            .expect("same")
    );

    for mode in [
        FfiSurahSortMode::Asc,
        FfiSurahSortMode::Desc,
        FfiSurahSortMode::Revelation,
    ] {
        let sections = engine.list_surahs_sorted(mode);
        let total: usize = sections.iter().map(|s| s.surahs.len()).sum();
        assert_eq!(total, 114);
    }

    // 3. RecitationLog v4 with `added: bool` PK discriminator
    let take = RecitationTakeRecord {
        id: "take-1".into(),
        purpose: RecitationPurpose::Follow,
        started_at_ms: 1_776_436_200_000,
        ended_at_ms: 1_776_436_230_000,
        hidden: true,
        stop_reason: "user".into(),
        expected_json: None,
        ayat: vec![RecitationTakeAyah {
            surah: 1,
            ayah: 1,
            confidence: Some(0.95),
        }],
        flags: Vec::new(),
        peeks: Vec::new(),
        stalls: Vec::new(),
        words: vec![
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 1,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Wrong),
                hidden: true,
                at_ms: 1_776_436_210_000,
                added: false,
            },
            RecitationWordResult {
                take_id: "take-1".into(),
                surah: 1,
                ayah: 1,
                word: 2,
                result: RecitationWordResultKind::Mistake,
                kind: Some(RecitationMistakeKind::Added),
                hidden: true,
                at_ms: 1_776_436_211_000,
                added: true,
            },
        ],
    };
    assert!(engine.log_recitation_take_v4(take).expect("log take"));
    assert_eq!(engine.list_recitation_takes(10, 0).expect("list").len(), 1);
    assert_eq!(engine.get_word_results(1, 1).expect("words").len(), 2);

    // Dismiss ONLY the `added = true` row; `added = false` MUST remain Mistake!
    assert!(
        engine
            .dismiss_recitation_word("take-1".into(), 1, 1, 2, true)
            .expect("dismiss added")
    );
    let remaining_mistakes = engine
        .list_recitation_mistakes(false, None)
        .expect("remaining mistakes");
    assert_eq!(remaining_mistakes.len(), 1);
    assert!(!remaining_mistakes[0].added);

    engine
        .dismiss_recitation_flag(RecitationShownFlag {
            key: String::new(),
            kind: "wrong".into(),
            surah: 1,
            ayah: 1,
            word: 2,
            total_words: Some(4),
        })
        .expect("dismiss flag");
    assert_eq!(
        engine
            .list_dismissed_recitation_flags()
            .expect("dismissed flags"),
        vec!["wrong:1:1:2".to_owned()]
    );

    // 4. DownloadCoordinator: QCF V4 p{page}-v4.ttf, Tilawa pinned SHA-256, atomic commit & orphan sweep
    let docs_dir = tmp.path().join("Documents");
    let caches_dir = tmp.path().join("Caches");
    std::fs::create_dir_all(docs_dir.join("qcf-fonts")).expect("mkdir qcf-fonts");
    std::fs::create_dir_all(caches_dir.join("com.apple.nsurlsessiond/Downloads/com.bayaan.app"))
        .expect("mkdir nsurlsessiond");

    let qcf_spec = engine
        .qcf_font_download_spec(1, docs_dir.join("qcf-fonts").to_string_lossy().into_owned())
        .expect("qcf spec");
    assert_eq!(
        qcf_spec.url,
        "https://static-cdn.tarteel.ai/qul/fonts/quran_fonts/v4-tajweed/ttf/p1.ttf"
    );
    assert!(qcf_spec.final_path.ends_with("qcf-fonts/p1-v4.ttf"));

    let manifest = engine.tilawa_asset_manifest(docs_dir.to_string_lossy().into_owned());
    assert_eq!(manifest.v1_model.expected_bytes, Some(67_805_289));
    assert_eq!(manifest.v1_reference.expected_bytes, Some(8_517_218));
    assert_eq!(manifest.second_look_model.expected_bytes, Some(36_081_762));
    assert_eq!(
        manifest.bundled_alternatives_relpath,
        "data/secondLook/alternatives.json"
    );
    assert_eq!(
        manifest.bundled_v1_constants_relpath,
        "data/v1/constants.json"
    );
    assert_eq!(
        manifest.bundled_follower_constants_relpath,
        "data/followerConstants.npl.json"
    );

    // Verify atomic .part commit with SHA-256 verification
    let payload = b"authentic-qcf-v4-ttf-payload";
    let expected_sha = bayaan_content::sha256_hex_bytes(payload);
    let final_path = docs_dir.join("qcf-fonts/p42-v4.ttf");
    let part_path = docs_dir.join("qcf-fonts/p42-v4.ttf.part");
    std::fs::write(&part_path, payload).expect("write valid part");
    let spec = DownloadSpec {
        task_id: "test-sha-ok".into(),
        kind: DownloadKind::QcfFont,
        url: "https://example.test/p42.ttf".into(),
        part_path: part_path.to_string_lossy().into_owned(),
        final_path: final_path.to_string_lossy().into_owned(),
        relative_path: "qcf-fonts/p42-v4.ttf".into(),
        expected_bytes: Some(payload.len() as u64),
        expected_sha256: Some(expected_sha),
        allow_cellular: true,
        metadata_json: "{}".into(),
    };
    let status = engine.download_enqueue(spec).expect("enqueue");
    assert_eq!(status.state, DownloadState::Pending);
    let _ = engine
        .download_mark_started("test-sha-ok".into())
        .expect("started");
    let commit = engine
        .download_on_completed("test-sha-ok".into(), None)
        .expect("commit");
    assert!(matches!(
        commit,
        DownloadCommitAction::CommitAtomicRename { .. }
    ));
    assert!(final_path.is_file());
    assert!(!part_path.exists());

    // Verify corrupt .part is deleted and rejected
    let bad_final = docs_dir.join("qcf-fonts/p43-v4.ttf");
    let bad_part = docs_dir.join("qcf-fonts/p43-v4.ttf.part");
    std::fs::write(&bad_part, b"corrupt-bytes").expect("write corrupt part");
    let bad_spec = DownloadSpec {
        task_id: "test-sha-bad".into(),
        kind: DownloadKind::QcfFont,
        url: "https://example.test/p43.ttf".into(),
        part_path: bad_part.to_string_lossy().into_owned(),
        final_path: bad_final.to_string_lossy().into_owned(),
        relative_path: "qcf-fonts/p43-v4.ttf".into(),
        expected_bytes: Some(13),
        expected_sha256: Some(
            "0000000000000000000000000000000000000000000000000000000000000000".into(),
        ),
        allow_cellular: true,
        metadata_json: "{}".into(),
    };
    let _ = engine.download_enqueue(bad_spec).expect("enqueue bad");
    let bad_commit = engine
        .download_on_completed("test-sha-bad".into(), None)
        .expect("bad commit");
    assert!(matches!(
        bad_commit,
        DownloadCommitAction::DeleteCorruptAndFail { .. }
    ));
    assert!(!bad_part.exists());
    assert!(!bad_final.exists());

    // Orphan sweep detects legacy QCF2*, stale .part, and iOS CFNetworkDownload_*.tmp
    std::fs::write(docs_dir.join("qcf-fonts/QCF2001.ttf"), b"legacy").expect("qcf2");
    std::fs::write(docs_dir.join("001_alafasy.mp3.part"), b"stale").expect("stale part");
    std::fs::write(
        caches_dir
            .join("com.apple.nsurlsessiond/Downloads/com.bayaan.app/CFNetworkDownload_abc.tmp"),
        b"tmp",
    )
    .expect("cfnet tmp");
    let sweep = engine
        .download_plan_orphan_sweep(
            docs_dir.to_string_lossy().into_owned(),
            Some(caches_dir.to_string_lossy().into_owned()),
        )
        .expect("orphan sweep");
    assert_eq!(sweep.paths_to_delete.len(), 3);
    assert_eq!(
        engine.storage_protected_cache_exclusions(),
        vec![
            "com.apple.nsurlsessiond",
            "io.sentry",
            "sentry",
            "bayaan-car",
            "code_cache",
            "androidx.work"
        ]
    );
    let uploads_dir = docs_dir.join("user-recitations");
    std::fs::create_dir_all(&uploads_dir).expect("mkdir user-recitations");
    std::fs::write(uploads_dir.join("rec-1.m4a"), b"user-recitation-1").expect("write rec-1");
    std::fs::write(uploads_dir.join("rec-2.mp3"), b"user-recitation-two").expect("write rec-2");
    let expected_uploads_bytes = (b"user-recitation-1".len() + b"user-recitation-two".len()) as u64;

    let breakdown = engine
        .storage_usage_breakdown(FfiStoragePaths {
            documents_dir: docs_dir.to_string_lossy().into_owned(),
            caches_dir: Some(caches_dir.to_string_lossy().into_owned()),
            sqlite_dir: None,
            bundled_assets_dir: None,
        })
        .expect("storage breakdown");
    assert!(breakdown.qcf_fonts_bytes >= payload.len() as u64);
    assert_eq!(breakdown.uploads_count, 2);
    assert_eq!(breakdown.uploads_bytes, expected_uploads_bytes);
    // Only the 5-byte `001_alafasy.mp3.part` file sits in `other_bytes`; zero `user-recitations` leaked!
    assert_eq!(breakdown.other_bytes, b"stale".len() as u64);

    // 5. Adhkar Daily Progress + Pending Widget Tasbeeh + LocalTimeContext Snapshots
    let fri = friday_afternoon_time();
    let entry = engine
        .increment_adhkar_progress("morning-adhkar:dhikr-1".into(), fri.clone(), 33, false)
        .expect("increment adhkar");
    assert_eq!(entry.count, 1);
    let drained = engine
        .drain_pending_widget_tasbeeh(
            r#"[{"dhikr_key":"morning-adhkar:dhikr-1","delta":4,"target_count":33}]"#.into(),
            fri.clone(),
        )
        .expect("drain widget tasbeeh");
    assert_eq!(drained, 4);

    let summary = engine
        .get_adhkar_daily_summary(fri.clone())
        .expect("adhkar summary");
    assert_eq!(summary.today_total_taps, 5);
    assert_eq!(
        engine.get_adhkar_time_window(fri.clone()).expect("win"),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        engine
            .get_adhkar_time_window(bedtime_monday_time())
            .expect("evening win"),
        AdhkarTimeWindow::Evening
    );

    let home = engine.get_home_feed(fri.clone()).expect("home feed");
    assert_eq!(home.shelves.len(), 12);
    assert_eq!(home.shelves[0].kind, FfiHomeShelfKind::ContinueListening);
    assert_eq!(home.shelves[11].kind, FfiHomeShelfKind::Collection);
    assert_eq!(
        home.situational_surah.as_ref().map(|p| p.surah),
        Some(18) // Friday Al-Kahf!
    );

    // Every one of the 12 Home shelves must resolve to a real translated string in BOTH en & ar
    for lang in [LanguageCode::En, LanguageCode::Ar] {
        engine.set_language(lang);
        for shelf in &home.shelves {
            let translated = engine.translate(shelf.title_key.clone());
            assert!(
                !translated.is_empty() && translated != shelf.title_key,
                "shelf '{}' ({:?}) has unresolved i18n title_key '{}' in {:?}",
                shelf.id,
                shelf.kind,
                shelf.title_key,
                lang
            );
        }
    }

    let car = engine
        .car_build_snapshot(fri.clone())
        .expect("car snapshot");
    assert_eq!(
        car.tabs,
        vec![
            FfiCarTabKind::Home,
            FfiCarTabKind::Library,
            FfiCarTabKind::Reciters,
            FfiCarTabKind::Surahs
        ]
    );
    assert!(car.search_tab_enabled);
    assert_eq!(car.surahs_count, 114);
    assert_eq!(car.situational_surah.as_ref().map(|p| p.surah), Some(18));

    let widget = engine
        .build_widget_snapshot(bedtime_monday_time())
        .expect("widget snapshot");
    assert_eq!(
        widget.situational_surah.as_ref().map(|p| p.surah),
        Some(67) // Bedtime Al-Mulk!
    );
    assert_eq!(
        widget.situational_adhkar_super_id.as_deref(),
        Some("before-sleep")
    );
}

fn create_synthetic_search_db_file(path: &Path) {
    use bayaan_db::{QuranPosting, encode_postings, pack_posting};

    let conn = Connection::open(path).expect("create search db");
    conn.execute_batch(
        "CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
         CREATE TABLE forms (form TEXT PRIMARY KEY, postings TEXT NOT NULL, whole INTEGER NOT NULL) WITHOUT ROWID;
         CREATE TABLE roots (id INTEGER PRIMARY KEY, root TEXT NOT NULL UNIQUE, words INTEGER NOT NULL, ayahs INTEGER NOT NULL);
         CREATE TABLE lemmas (id INTEGER PRIMARY KEY, root_id INTEGER NOT NULL, lemma TEXT, words INTEGER NOT NULL, ayahs INTEGER NOT NULL, postings TEXT NOT NULL);
         INSERT INTO meta VALUES ('format','2'),('normalizer','3'),('complete','1'),('verses','6236'),('words','2'),('forms','2'),('roots','1'),('lemmas','1');",
    )
    .expect("search schema");

    let p1 = pack_posting(QuranPosting {
        verse_index: 0,
        position: 1,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("pack p1");
    let p2 = pack_posting(QuranPosting {
        verse_index: 0,
        position: 2,
        tier: 3,
        has_hamza: false,
        rasm_only: false,
    })
    .expect("pack p2");

    conn.execute(
        "INSERT INTO forms VALUES ('بسم', ?1, 0)",
        [encode_postings(&[p1]).expect("enc p1")],
    )
    .expect("insert form 1");
    conn.execute(
        "INSERT INTO forms VALUES ('الله', ?1, 0)",
        [encode_postings(&[p2]).expect("enc p2")],
    )
    .expect("insert form 2");
}

#[test]
fn staged_bundle_loads_qpc_tajweed_madani1441_qcf_evicts_db_caches_and_is_concurrency_safe() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);

    // B-3: Stage `data/qpc-hafs-tajweed.json` (exact filename staged by stage-{ios,android}-assets.sh)
    std::fs::write(
        assets_dir.join("data/qpc-hafs-tajweed.json"),
        r#"{
          "1:1:1": {"word_index": 1, "location": "1:1:1", "text": "بِسۡمِ"},
          "1:1:2": {"word_index": 2, "location": "1:1:2", "text": "<rule class=ham_wasl>ٱ</rule>للَّهِ"},
          "1:1:3": {"word_index": 3, "location": "1:1:3", "text": "<rule class=ham_wasl>ٱ</rule><rule class=laam_shamsiyah>ل</rule>رَّحۡمَ<rule class=madda_normal>ـٰ</rule>نِ"}
        }"#,
    )
    .expect("write qpc-hafs-tajweed.json");

    // B-4: Stage compact v2 `data/qcf-pages.json` ONLY under data/ (exact staging script layout)
    // with 3 lines on page 1 vs 2 lines in digital-khatt-15-lines.db.
    std::fs::write(
        assets_dir.join("data/qcf-pages.json"),
        r#"{
          "format": 2,
          "layout": "KFGQPC V4 layout (1441H print)",
          "pages": [
            {
              "p": 1,
              "l": [
                {"n": 1, "k": "s", "s": 1},
                {"n": 2, "k": "a", "c": 1, "w": [[1, "1:1:1", "\uFC41"], [2, "1:1:2", "\uFC42"]]},
                {"n": 3, "k": "a", "c": 1, "w": [[6, "1:2:1", "\uFC46"], [7, "1:2:2", "\uFC47"]]}
              ]
            }
          ]
        }"#,
    )
    .expect("write compact qcf-pages.json");

    // Stage search DB + bundled translations & tafseer + disk locales for M-7 & M-8 checks
    create_synthetic_search_db_file(&assets_dir.join("databases/quran-search-v1.db"));
    std::fs::write(
        assets_dir.join("data/saheeh.json"),
        r#"{"1:1":{"t":"In the name of Allah, the Entirely Merciful, the Especially Merciful."}}"#,
    )
    .expect("write saheeh.json");
    std::fs::write(
        assets_dir.join("data/ibn-kathir-tafseer-compact.json"),
        r#"[{"s":1,"f":1,"t":1,"text":"<p>Opening Basmalah commentary.</p>"}]"#,
    )
    .expect("write ibn-kathir-tafseer-compact.json");

    let en_dir = assets_dir.join("locales/en");
    let ar_dir = assets_dir.join("locales/ar");
    std::fs::create_dir_all(&en_dir).expect("mkdir locales/en");
    std::fs::create_dir_all(&ar_dir).expect("mkdir locales/ar");
    std::fs::write(
        en_dir.join("common.json"),
        r#"{"actions":{"cancel":"Cancel"},"terms":{"adhkar":"Adhkar"}}"#,
    )
    .expect("write en/common.json");
    std::fs::write(
        ar_dir.join("common.json"),
        r#"{"actions":{"cancel":"إلغاء"},"terms":{"adhkar":"الأذكار"}}"#,
    )
    .expect("write ar/common.json");

    let user_db_path = tmp.path().join("user.db");
    let engine = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        Some(user_db_path.to_string_lossy().into_owned()),
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast");

    // M-8: Concurrent set_language(Ar) + concurrent ensure_translations / ensure_tafseer + hydrate_background
    let barrier = Arc::new(std::sync::Barrier::new(6));
    let mut handles = Vec::new();

    // Thread 0: set language to Ar concurrently with hydration
    {
        let eng = Arc::clone(&engine);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            eng.set_language(LanguageCode::Ar);
        }));
    }
    // Thread 1: run hydrate_background
    {
        let eng = Arc::clone(&engine);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let report = eng.hydrate_background(None).expect("hydrate_background");
            assert!(
                report.qpc_tajweed_loaded,
                "B-3: data/qpc-hafs-tajweed.json must load"
            );
        }));
    }
    // Threads 2..4: concurrent cold translation reads triggering single-flight ensure_translations
    for _ in 0..2 {
        let eng = Arc::clone(&engine);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let tr = eng
                .get_verse_translations(1, 1, vec!["saheeh".into()])
                .expect("concurrent get_verse_translations");
            assert_eq!(tr.len(), 1);
            assert!(tr[0].text.contains("Entirely Merciful"));
        }));
    }
    // Threads 4..6: concurrent cold tafseer reads triggering single-flight ensure_tafseer
    for _ in 0..2 {
        let eng = Arc::clone(&engine);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let tf = eng
                .get_verse_tafaseer(1, 1, vec!["169".into()])
                .expect("concurrent get_verse_tafaseer");
            assert_eq!(tf.len(), 1);
            assert!(tf[0].plain_text.contains("Basmalah"));
        }));
    }
    for h in handles {
        h.join().expect("worker thread panicked");
    }

    // M-8: Active language MUST remain Ar (never clobbered back to En by hydrate_background)
    assert_eq!(engine.current_language(), LanguageCode::Ar);
    assert_eq!(engine.translate("common:actions.cancel".into()), "إلغاء");

    // B-3: QPC Tajweed loaded & produces spans on Hafs page 1
    assert!(engine.asset_status().expect("status").qpc_tajweed_loaded);
    let spans = engine
        .get_page_tajweed_spans_for_rewayah(MushafScript::Madani1421, RewayahId::Hafs, 1, false)
        .expect("tajweed spans");
    assert!(spans.iter().any(|l| !l.spans.is_empty()));

    // B-4: Madani1441 loads 3 lines from staged data/qcf-pages.json (NOT 2 lines from 1405H DB!)
    let page_1441 = engine
        .load_page(MushafScript::Madani1441, RewayahId::Hafs, 1)
        .expect("Madani1441 p1");
    assert_eq!(page_1441.lines.len(), 3);
    assert_eq!(page_1441.lines[1].words[0].text, "بِسْمِ");
    assert_eq!(page_1441.lines[2].words[0].text, "ٱلْحَمْدُ");

    let qcf_placed = engine
        .layout_qcf_page_by_number(1, None, 350.0, 600.0, 20.0, 12.0, 38.0, true)
        .expect("layout_qcf_page_by_number");
    assert_eq!(qcf_placed.len(), 3);

    // M-7 + timestamps_for_surah / parse_cdn_timestamps_json:
    // First clear any cached Mushaf pages so we isolate TimestampsDb + SearchDb eviction!
    let _ = engine.on_memory_pressure().expect("initial clear");

    let offline_timings = engine
        .timestamps_for_surah("hafs-1".into(), 1)
        .expect("timestamps_for_surah");
    assert_eq!(offline_timings.len(), 7);
    assert_eq!(offline_timings[0].verse_key, VerseKey { surah: 1, ayah: 1 });

    let parsed_cdn = engine
        .parse_cdn_timestamps_json(
            1,
            r#"{"ayahs":[{"verse_key":"1:1","timestamp_from":0,"timestamp_to":4500},{"ayahNumber":2,"timestampFrom":4500,"timestampTo":9000}]}"#
                .into(),
        )
        .expect("parse_cdn_timestamps_json");
    assert_eq!(parsed_cdn.len(), 2);
    assert_eq!(parsed_cdn[1].verse_key, VerseKey { surah: 1, ayah: 2 });
    assert_eq!(parsed_cdn[1].duration_ms, 4500);

    let search_hits = engine
        .search_quran_text("بسم".into(), 10, 0, None)
        .expect("search_quran_text");
    assert_eq!(search_hits.len(), 1);

    // Now on_memory_pressure MUST evict TimestampsDb + SearchDb LRU caches & report freed bytes!
    let db_eviction = engine.on_memory_pressure().expect("db cache eviction");
    assert!(
        db_eviction.freed_bytes_estimate > 0,
        "M-7: on_memory_pressure must report freed bytes from TimestampsDb & SearchDb caches"
    );
}

#[test]
fn cold_launch_reciters_preserve_has_timestamps_before_during_and_after_hydration() {
    let tmp = TempDir::new().expect("tempdir");
    let assets_dir = tmp.path().join("bayaan_data");
    create_synthetic_assets_dir(&assets_dir);

    // 1. Cold-launch `open_fast` -> `search_reciters` BEFORE `hydrate_background` -> `hydrate_background`
    let engine_search = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast search");

    let before_hydration = engine_search
        .search_reciters(None, None, None, false)
        .expect("cold search_reciters");
    assert_eq!(before_hydration.len(), 1);
    assert!(
        before_hydration[0]
            .rewayat
            .iter()
            .any(|rw| rw.id == "hafs-1" && rw.has_timestamps),
        "cold search_reciters before hydrate_background must mark has_timestamps from timestamps.db"
    );

    let report = engine_search
        .hydrate_background(None)
        .expect("hydrate_background");
    assert!(report.timestamps_loaded);
    assert!(report.reciters_loaded);

    let after_hydration = engine_search
        .search_reciters(None, None, None, false)
        .expect("post-hydration search_reciters");
    assert!(
        after_hydration[0]
            .rewayat
            .iter()
            .any(|rw| rw.id == "hafs-1" && rw.has_timestamps),
        "has_timestamps must remain true after hydrate_background"
    );

    // 2. Cold-launch `open_fast` -> `get_home_feed` BEFORE `hydrate_background` -> `hydrate_background`
    let engine_home = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast home");

    let feed_before = engine_home
        .get_home_feed(friday_afternoon_time())
        .expect("cold get_home_feed");
    let follow_along_before = feed_before
        .shelves
        .iter()
        .find(|s| s.kind == FfiHomeShelfKind::FollowAlong)
        .expect("FollowAlong shelf present");
    assert_eq!(follow_along_before.reciters.len(), 1);
    assert_eq!(follow_along_before.reciters[0].id, "alafasy");
    assert!(
        follow_along_before.reciters[0]
            .rewayat
            .iter()
            .any(|rw| rw.id == "hafs-1" && rw.has_timestamps)
    );

    let _ = engine_home
        .hydrate_background(None)
        .expect("hydrate home engine");
    let feed_after = engine_home
        .get_home_feed(friday_afternoon_time())
        .expect("post-hydration get_home_feed");
    let follow_along_after = feed_after
        .shelves
        .iter()
        .find(|s| s.kind == FfiHomeShelfKind::FollowAlong)
        .expect("FollowAlong shelf after hydration");
    assert_eq!(follow_along_after.reciters.len(), 1);
    assert_eq!(follow_along_after.reciters[0].id, "alafasy");

    // 3. Cold-launch `open_fast` -> `load_reciters_json` BEFORE `hydrate_background`
    let engine_json = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast json");
    let loaded = engine_json
        .load_reciters_json(
            r#"[
              {
                "id": "alafasy",
                "name": "Mishary Alafasi",
                "slug": "mishary-alafasy",
                "rewayat": [
                  {
                    "id": "hafs-1",
                    "name": "Hafs A'n Assem",
                    "style": "murattal",
                    "server": "https://server8.mp3quran.net/afs",
                    "surah_total": 114,
                    "surah_list": [1, 2]
                  }
                ]
              }
            ]"#
            .to_owned(),
        )
        .expect("load_reciters_json");
    assert_eq!(loaded, 1);
    let rec = engine_json
        .get_reciter("alafasy".to_owned())
        .expect("get_reciter")
        .expect("alafasy present");
    assert!(
        rec.rewayat
            .iter()
            .any(|rw| rw.id == "hafs-1" && rw.has_timestamps),
        "load_reciters_json before hydrate_background must also apply has_timestamps"
    );

    // 4. Defense-in-depth: `ensure_timestamps` backfills an already-populated `self.reciters`
    //    catalog if timestamps.db opens after reciters were loaded without timestamps.
    let ts_path = assets_dir.join("databases/timestamps.db");
    let ts_bak = assets_dir.join("databases/timestamps.db.bak");
    let engine_backfill = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast backfill");

    std::fs::rename(&ts_path, &ts_bak).expect("temporarily move timestamps.db");
    let without_ts = engine_backfill
        .search_reciters(None, None, None, false)
        .expect("search_reciters while timestamps.db transiently unavailable");
    assert!(
        without_ts[0].rewayat.iter().all(|rw| !rw.has_timestamps),
        "reciter starts with has_timestamps=false when timestamps.db could not open yet"
    );
    std::fs::rename(&ts_bak, &ts_path).expect("restore timestamps.db");

    let _ = engine_backfill
        .hydrate_background(None)
        .expect("hydrate_background backfills reciters via ensure_timestamps");
    let backfilled = engine_backfill
        .search_reciters(None, None, None, false)
        .expect("search_reciters after backfill");
    assert!(
        backfilled[0]
            .rewayat
            .iter()
            .any(|rw| rw.id == "hafs-1" && rw.has_timestamps),
        "ensure_timestamps must backfill has_timestamps into already-loaded reciters catalog"
    );

    // 5. Concurrent race stress test: Barrier-synchronized cold `hydrate_background`,
    //    `search_reciters`, `get_home_feed`, and `timestamp_reciters` (proves Lock Rule 6).
    let engine_race = BayaanEngine::open_fast(
        assets_dir.to_string_lossy().into_owned(),
        None,
        LanguageCode::En,
        FfiMemoryTier::Standard4Gb,
    )
    .expect("open_fast race");
    let barrier = Arc::new(std::sync::Barrier::new(4));
    let mut handles = Vec::new();

    {
        let eng = Arc::clone(&engine_race);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let r = eng.hydrate_background(None).expect("race hydrate");
            assert!(r.timestamps_loaded);
            assert!(r.reciters_loaded);
        }));
    }
    {
        let eng = Arc::clone(&engine_race);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let recs = eng
                .search_reciters(None, None, None, false)
                .expect("race search_reciters");
            assert!(
                recs[0]
                    .rewayat
                    .iter()
                    .any(|rw| rw.id == "hafs-1" && rw.has_timestamps),
                "concurrent cold search_reciters must see has_timestamps=true"
            );
        }));
    }
    {
        let eng = Arc::clone(&engine_race);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let feed = eng
                .get_home_feed(friday_afternoon_time())
                .expect("race get_home_feed");
            let follow_along = feed
                .shelves
                .iter()
                .find(|s| s.kind == FfiHomeShelfKind::FollowAlong)
                .expect("FollowAlong shelf in race");
            assert_eq!(follow_along.reciters.len(), 1);
        }));
    }
    {
        let eng = Arc::clone(&engine_race);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let ts = eng.timestamp_reciters().expect("race timestamp_reciters");
            assert_eq!(ts.len(), 1);
            assert_eq!(ts[0].rewayat_id, "hafs-1");
        }));
    }

    for h in handles {
        h.join().expect("race thread panicked");
    }
}
