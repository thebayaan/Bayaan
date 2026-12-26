//! End-to-end integration tests for the UniFFI [`BayaanEngine`] facade.
//!
//! Includes:
//! - CI-safe synthetic tests covering Quran catalog, navigation parsing, AudioCoordinator
//!   state machine, WAL UserDb + RN v2 migration, lazy LocaleStore i18n, and closed-DB errors.
//! - Real-assets end-to-end test exercising every database under `assets-linked/` when present.

#![deny(clippy::unwrap_used)]

use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAdhkarItemSpec, FfiAudioEffect, FfiLineAlignment,
    FfiMemoryTier, FfiNavigationCommand, FfiReadingProgress, FfiTranslationParam,
    default_engine_config,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, BayaanError, Bookmark, LanguageCode, MushafScript, PlaybackStatus,
    PlayerCommand, RewayahId, SearchQuery, SearchQueryKind, VerseHighlight, VerseKey, VerseNote,
};
use rusqlite::Connection;

struct TempDirGuard {
    path: PathBuf,
}

impl TempDirGuard {
    fn new(label: &str) -> Self {
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0);
        let dir = std::env::temp_dir().join(format!(
            "bayaan_ffi_test_{label}_{}_{nanos}",
            std::process::id()
        ));
        fs::create_dir_all(&dir).expect("create temp test directory");
        Self { path: dir }
    }

    fn path(&self) -> &Path {
        &self.path
    }
}

impl Drop for TempDirGuard {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.path);
    }
}

fn sample_track(id: &str, source: AudioSourceKind, surah: u16, title: &str) -> AudioTrack {
    AudioTrack {
        id: id.to_owned(),
        source,
        title: title.to_owned(),
        subtitle: "Mishary Rashid Alafasy".to_owned(),
        artist: "Mishary Rashid Alafasy".to_owned(),
        artwork_url: None,
        url: format!("https://cdn.thebayaan.com/audio/{id}.mp3"),
        local_path: None,
        duration_ms: Some(120_000),
        surah: Some(surah),
        ayah: Some(1),
        reciter_id: Some("alafasy".to_owned()),
        rewayah_id: Some("hafs".to_owned()),
    }
}

fn create_synthetic_locales(root: &Path) {
    let en_dir = root.join("en");
    let ar_dir = root.join("ar");
    fs::create_dir_all(&en_dir).expect("create en locales dir");
    fs::create_dir_all(&ar_dir).expect("create ar locales dir");

    fs::write(
        en_dir.join("common.json"),
        r#"{
            "greeting": "Assalamu Alaikum, {{name}}",
            "verses_one": "{{count}} verse",
            "verses_other": "{{count}} verses",
            "only_en": "English Fallback"
        }"#,
    )
    .expect("write en/common.json");

    fs::write(
        ar_dir.join("common.json"),
        r#"{
            "greeting": "السلام عليكم {{name}}",
            "verses_one": "آية واحدة",
            "verses_two": "آيتان",
            "verses_few": "{{count}} آيات",
            "verses_other": "{{count}} آية"
        }"#,
    )
    .expect("write ar/common.json");
}

fn create_legacy_rn_v2_db(path: &Path) {
    let conn = Connection::open(path).expect("open legacy rn v2 sqlite db");
    conn.execute_batch(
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
         INSERT INTO bookmarks VALUES ('v2-bm-1', '2:255', 2, 255, 1700000000, 'hafs');
         INSERT INTO notes VALUES ('v2-note-1', '1:1', 1, 1, 'Legacy reflection', 1700000000, 1700000001, NULL, 'hafs');
         INSERT INTO highlights VALUES ('v2-hl-1', '18:10', 18, 10, '#FFE082', 1700000000, 'hafs');",
    )
    .expect("seed legacy v2 tables");
}

#[test]
fn synthetic_full_facade_lifecycle() {
    let tmp = TempDirGuard::new("synthetic");
    let locales_dir = tmp.path().join("locales");
    let user_db_path = tmp.path().join("bayaan_user.db");
    let legacy_db_path = tmp.path().join("legacy_rn_v2.db");

    create_synthetic_locales(&locales_dir);
    create_legacy_rn_v2_db(&legacy_db_path);

    let config = BayaanEngineConfig {
        locales_dir: Some(locales_dir.to_string_lossy().into_owned()),
        user_db_path: Some(user_db_path.to_string_lossy().into_owned()),
        initial_language: LanguageCode::En,
        memory_tier: FfiMemoryTier::LowRam2Gb,
        ..default_engine_config()
    };

    let engine = BayaanEngine::new(config).expect("initialize BayaanEngine");

    // 1. Surahs, Rewayat & Multi-Language Navigation Parser
    let surahs = engine.surahs();
    assert_eq!(surahs.len(), 114);
    assert_eq!(engine.surah(1).expect("Al-Fatihah").name, "Al-Fatihah");
    assert_eq!(
        engine
            .page_for_verse(
                MushafScript::Madani1421,
                VerseKey {
                    surah: 2,
                    ayah: 255
                }
            )
            .expect("Ayat al-Kursi page"),
        42
    );
    assert_eq!(
        engine
            .page_for_juz(30, MushafScript::Madani1421)
            .expect("Juz 30 start page"),
        582
    );
    assert_eq!(engine.rewayat().len(), 8);
    assert_eq!(
        engine.rewayah_meta(RewayahId::Warsh).words_db_filename,
        "dk_words_warsh.db"
    );
    assert_eq!(
        engine.parse_navigation_command("2:255".into(), None),
        Some(FfiNavigationCommand::Verse {
            verse_key: VerseKey {
                surah: 2,
                ayah: 255
            }
        })
    );
    assert_eq!(
        engine.parse_navigation_command("page 604".into(), Some(MushafScript::Madani1421)),
        Some(FfiNavigationCommand::Page { page: 604 })
    );
    assert_eq!(
        engine.parse_navigation_command("juz 30".into(), None),
        Some(FfiNavigationCommand::Juz { juz: 30 })
    );

    // 2. Closed content DBs fail cleanly with DatabaseNotOpen (never panic)
    assert!(matches!(
        engine.load_page(MushafScript::Madani1421, RewayahId::Hafs, 1),
        Err(BayaanError::DatabaseNotOpen { .. })
    ));
    assert!(matches!(
        engine.search_quran_text("الرحمن".into(), 10, 0, None),
        Err(BayaanError::DatabaseNotOpen { .. })
    ));
    assert!(matches!(
        engine.irab_for_verse(VerseKey { surah: 1, ayah: 1 }),
        Err(BayaanError::DatabaseNotOpen { .. })
    ));
    assert_eq!(
        engine
            .on_memory_pressure()
            .expect("no-op trim")
            .evicted_pages,
        0
    );
    assert_eq!(engine.cache_stats().expect("stats").capacity, 6);

    // 3. Audio Coordinator state machine (Main -> Mushaf -> Adhkar -> Lock Screen)
    let tracks = vec![
        sample_track("s1", AudioSourceKind::Main, 1, "Al-Fatihah"),
        sample_track("s2", AudioSourceKind::Main, 2, "Al-Baqarah"),
    ];
    let loaded = engine
        .audio_load_queue(AudioSourceKind::Main, tracks, 0, true)
        .expect("load Main queue");
    assert_eq!(loaded.state.active_source, Some(AudioSourceKind::Main));
    assert_eq!(loaded.state.status, PlaybackStatus::Loading);
    assert!(loaded.effects.iter().any(|e| matches!(
        e,
        FfiAudioEffect::LoadAndPlay {
            source: AudioSourceKind::Main,
            ..
        }
    )));

    let ready = engine
        .audio_on_track_ready(AudioSourceKind::Main, 45_000)
        .expect("track ready");
    assert_eq!(ready.state.status, PlaybackStatus::Playing);
    assert_eq!(ready.state.duration_ms, 45_000);
    assert!(ready.capabilities.can_next);

    let _ = engine
        .audio_sync_position_ms(AudioSourceKind::Main, 12_345)
        .expect("sync position");
    assert_eq!(
        engine.audio_state().expect("audio state").position_ms,
        12_345
    );

    let skipped = engine
        .audio_dispatch(PlayerCommand::SkipNext)
        .expect("skip next");
    assert_eq!(skipped.state.queue_index, 1);

    let adhkar = engine
        .audio_start_adhkar_session(
            "morning".into(),
            "Morning Adhkar".into(),
            vec![FfiAdhkarItemSpec {
                track: sample_track("dhikr-1", AudioSourceKind::Adhkar, 1, "Ayat al-Kursi"),
                repeat_count: 3,
            }],
            0,
            true,
        )
        .expect("start adhkar session");
    assert_eq!(adhkar.state.active_source, Some(AudioSourceKind::Adhkar));
    assert!(adhkar.lock_screen.is_some());

    // 4. WAL UserDb CRUD + Non-Destructive RN v2 Migration
    let vk = VerseKey { surah: 36, ayah: 1 };
    engine
        .add_bookmark(Bookmark {
            id: "bm-yasin".into(),
            verse_key: vk,
            page_number: Some(440),
            folder_id: None,
            label: Some("Ya-Sin".into()),
            created_at_ms: 1_700_000_000_000,
            updated_at_ms: 1_700_000_000_000,
        })
        .expect("add bookmark");
    assert_eq!(engine.list_bookmarks().expect("list bookmarks").len(), 1);

    engine
        .upsert_note(VerseNote {
            id: "note-1".into(),
            verse_key: vk,
            body: "Heart of the Quran".into(),
            tags: vec!["tafsir".into()],
            created_at_ms: 1_700_000_000_000,
            updated_at_ms: 1_700_000_005_000,
        })
        .expect("upsert note");
    assert_eq!(
        engine
            .get_note("note-1".into())
            .expect("get note")
            .expect("note exists")
            .body,
        "Heart of the Quran"
    );

    engine
        .upsert_highlight(
            VerseHighlight {
                id: "hl-1".into(),
                verse_key: vk,
                word_from: Some(1),
                word_to: Some(2),
                color_hex: "#A5D6A7".into(),
                created_at_ms: 1_700_000_000_000,
                updated_at_ms: 1_700_000_000_000,
            },
            Some(440),
        )
        .expect("upsert highlight");
    assert_eq!(
        engine.highlights_for_surah(36).expect("highlights").len(),
        1
    );

    engine
        .save_reading_progress(FfiReadingProgress {
            id: "default".into(),
            last_page: 440,
            last_verse_key: Some(vk),
            rewayah: RewayahId::Hafs,
            scroll_offset: 0.0,
            pages_read: vec![1, 2, 440],
            khatm_count: 1,
            updated_at_ms: 1_700_000_010_000,
        })
        .expect("save reading progress");
    let loaded_progress = engine
        .get_reading_progress("default".into())
        .expect("get reading progress")
        .expect("progress exists");
    assert_eq!(loaded_progress.last_page, 440);
    assert_eq!(loaded_progress.khatm_count, 1);

    let migration = engine
        .migrate_from_rn_v2(legacy_db_path.to_string_lossy().into_owned())
        .expect("migrate from rn v2");
    assert_eq!(migration.bookmarks_imported, 1);
    assert_eq!(migration.notes_imported, 1);
    assert_eq!(migration.highlights_imported, 1);
    assert_eq!(engine.list_bookmarks().expect("merged bookmarks").len(), 2);

    assert!(engine.remove_bookmark(vk).expect("remove bookmark"));
    assert_eq!(
        engine.list_bookmarks().expect("remaining bookmarks").len(),
        1
    );

    // 5. Localization (lazy loading, switching, CLDR plurals, fallback, digit formatting)
    assert_eq!(engine.supported_languages().len(), 20);
    assert_eq!(engine.language_configs().len(), 20);
    assert_eq!(engine.current_language(), LanguageCode::En);
    assert_eq!(
        engine.translate_with(
            "common:greeting".into(),
            vec![FfiTranslationParam {
                key: "name".into(),
                value: "Omar".into(),
            }]
        ),
        "Assalamu Alaikum, Omar"
    );
    assert_eq!(engine.format_number(1234), "1,234");

    engine.set_language(LanguageCode::Ar);
    assert_eq!(engine.current_language(), LanguageCode::Ar);
    assert_eq!(
        engine.translate("common:only_en".into()),
        "English Fallback"
    );
    assert_eq!(
        engine.translate_plural("common:verses".into(), 2, Vec::new()),
        "آيتان"
    );
    assert_eq!(engine.format_number(255), "٢٥٥");
}

#[test]
fn real_assets_end_to_end_bayaan_engine() {
    let assets_root = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked");

    let mushaf_dir = assets_root.join("mushaf");
    let db_dir = assets_root.join("db");
    let wbw_db = assets_root.join("wbw").join("wbw-en.db");
    let locales_dir = assets_root.join("locales").join("i18n-locales");
    let timestamps_db = db_dir.join("timestamps.db"); // @ai

    if !mushaf_dir.is_dir() || !db_dir.is_dir() || !wbw_db.exists() {
        // CI runners without external assets-linked symlinks cleanly skip this test.
        return;
    }

    let tmp = TempDirGuard::new("real_assets");
    let wbw_overlay_dir = tmp.path().join("wbw-overlays");
    fs::create_dir_all(&wbw_overlay_dir).expect("create wbw overlay dir");

    let config = BayaanEngineConfig {
        mushaf_dir: Some(mushaf_dir.to_string_lossy().into_owned()),
        locales_dir: locales_dir
            .is_dir()
            .then(|| locales_dir.to_string_lossy().into_owned()),
        search_db_path: Some(
            db_dir
                .join("quran-search-v1.db")
                .to_string_lossy()
                .into_owned(),
        ),
        irab_db_path: Some(db_dir.join("irab-v2.db").to_string_lossy().into_owned()),
        word_study_dir: Some(db_dir.to_string_lossy().into_owned()),
        wbw_base_db_path: Some(wbw_db.to_string_lossy().into_owned()),
        wbw_overlay_dir: Some(wbw_overlay_dir.to_string_lossy().into_owned()),
        // @ai-start
        // timestamps.db is not in the repository; the app downloads timings on demand.
        timestamps_db_path: timestamps_db
            .is_file()
            .then(|| timestamps_db.to_string_lossy().into_owned()),
        // @ai-end
        user_db_path: Some(tmp.path().join("user.db").to_string_lossy().into_owned()),
        initial_language: LanguageCode::En,
        memory_tier: FfiMemoryTier::LowRam2Gb,
        ..default_engine_config()
    };

    let engine = BayaanEngine::new(config).expect("open full real-assets BayaanEngine");

    // Mushaf load_page, layout_page, hit_test, prefetch_pages, memory pressure & cache stats
    let page1 = engine
        .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
        .expect("load real Madani p.1");
    assert_eq!(page1.page_number, 1);
    assert_eq!(page1.lines.len(), 8);

    let geom1 = engine
        .layout_page(MushafScript::Madani1421, RewayahId::Hafs, 1, 390.0, 844.0)
        .expect("layout real Madani p.1");
    assert_eq!(geom1.lines[1].alignment, FfiLineAlignment::CenteredRtl);

    let first_word = geom1.lines[1]
        .words
        .first()
        .expect("first word of Al-Fatihah");
    let hit = engine
        .hit_test(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            390.0,
            844.0,
            first_word.rect.x + first_word.rect.width * 0.5,
            first_word.rect.y + first_word.rect.height * 0.5,
        )
        .expect("hit_test")
        .expect("hit first word");
    assert_eq!(hit.verse_key, VerseKey { surah: 1, ayah: 1 });
    assert_eq!(hit.position, 1);

    let prefetched = engine
        .prefetch_pages(MushafScript::Madani1421, RewayahId::Hafs, 10)
        .expect("prefetch window around p.10");
    assert_eq!(prefetched, vec![9, 10, 11]);
    assert!(engine.cache_stats().expect("cache stats").live_pages <= 6);
    let evicted = engine.on_memory_pressure().expect("memory pressure trim");
    assert!(evicted.evicted_pages >= 1);
    assert!(engine.cache_stats().expect("post-trim stats").live_pages <= 1);

    // Search
    let hits = engine
        .search_quran(
            SearchQuery {
                raw: "الرحمن الرحيم".into(),
                normalized: "الرحمن الرحيم".into(),
                kind: SearchQueryKind::Text,
                limit: 10,
                offset: 0,
            },
            None,
        )
        .expect("phrase search");
    assert!(!hits.is_empty());

    // Study: I'rab (+ raw-deflate passages), Gharib, Rasm, Similar Verses, Themes
    let fatiha1 = VerseKey { surah: 1, ayah: 1 };
    let kursi = VerseKey {
        surah: 2,
        ayah: 255,
    };
    assert!(!engine.irab_for_verse(fatiha1).expect("irab").is_empty());
    assert!(
        !engine
            .irab_passages_for_verse(fatiha1)
            .expect("irab passages")
            .is_empty()
    );
    assert!(!engine.gharib_for_verse(kursi).expect("gharib").is_empty());
    assert!(engine.rasm_for_verse(fatiha1).is_ok());
    assert!(
        !engine
            .similar_verses(VerseKey { surah: 1, ayah: 2 })
            .expect("similar verses")
            .is_empty()
    );
    assert!(!engine.themes_for_verse(fatiha1).expect("themes").is_empty());

    // @ai-start
    // Theme titles follow the app language.
    let is_arabic = |text: &str| text.chars().any(|c| ('\u{0621}'..='\u{064A}').contains(&c));
    let previous = engine.current_language();
    for (language, arabic) in [(LanguageCode::Ar, true), (LanguageCode::En, false)] {
        engine.set_language(language);
        let verse = engine.themes_for_verse(fatiha1).expect("themes");
        let surah = engine.themes_for_surah(1).expect("surah themes");
        assert_eq!(is_arabic(&verse[0].theme), arabic);
        assert_eq!(is_arabic(&surah[0].theme), arabic);
    }
    engine.set_language(previous);
    // @ai-end

    // WBW + Quran.com v4 overlay caching
    let wbw_en = engine
        .wbw_for_verse(fatiha1, Some(LanguageCode::En))
        .expect("wbw en");
    assert_eq!(wbw_en.len(), 4);
    let sample_fr_json = r#"{
        "verses": [{
            "verse_key": "1:1",
            "words": [
                {"position": 1, "char_type_name": "word", "translation": {"text": "Au nom"}},
                {"position": 2, "char_type_name": "word", "translation": {"text": "d'Allah"}},
                {"position": 3, "char_type_name": "word", "translation": {"text": "le Tout Miséricordieux"}},
                {"position": 4, "char_type_name": "word", "translation": {"text": "le Très Miséricordieux"}}
            ]
        }]
    }"#;
    let cached_count = engine
        .cache_wbw_chapter_json(
            LanguageCode::Fr,
            1,
            sample_fr_json.into(),
            1_700_000_000_000,
        )
        .expect("cache French WBW surah 1");
    assert_eq!(cached_count, 4);
    let wbw_fr = engine
        .wbw_for_verse(fatiha1, Some(LanguageCode::Fr))
        .expect("wbw fr");
    assert_eq!(wbw_fr[0].translation, "Au nom");

    // Timestamps
    // @ai-start
    if !timestamps_db.is_file() {
        return;
    }
    // @ai-end
    let reciters = engine.timestamp_reciters().expect("timestamp reciters");
    assert!(!reciters.is_empty());
    let first_slug = reciters[0].slug.clone();
    let pos = engine
        .position_for_verse(first_slug.clone(), fatiha1)
        .expect("position for 1:1")
        .expect("1:1 timing exists");
    let at_ms = engine
        .verse_at_position_ms(first_slug, 1, pos.timestamp_from_ms + 10)
        .expect("verse at position")
        .expect("timing hit");
    assert_eq!(at_ms.verse_key, fatiha1);
}
