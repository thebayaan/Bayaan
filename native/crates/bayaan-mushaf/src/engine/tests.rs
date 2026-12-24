//! Unit tests for this module.

use crate::{
    AutoScrollConfig, LineAlignment, PageMetrics, TajweedConfig, digital_khatt_metrics, hit_test,
};
use bayaan_models::{MushafScript, NumberingSystem, RewayahId, VerseKey};
use std::path::PathBuf;
use std::sync::Arc;
use std::thread;

use rusqlite::Connection;

use super::*;

fn assert_send_sync<T: Send + Sync>() {}

fn build_synthetic_multi_page_engine(tier: MemoryTier) -> MushafEngine {
    let layout_conn = Connection::open_in_memory().expect("in-memory layout sqlite should open");
    let words_conn = Connection::open_in_memory().expect("in-memory words sqlite should open");

    layout_conn
        .execute_batch(
            "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
                 INSERT INTO info VALUES ('Synthetic Madani', 604, 15, 'digitalkhatt');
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
        .expect("create layout schema");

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
        .expect("create words schema");

    // Seed 10 synthetic pages (pages 1..=10) so neighbor prefetch, O(1) hit-test,
    // LRU eviction, and concurrent reads run hermetically without external files.
    let mut next_word_id = 1i64;
    for page in 1..=10i64 {
        let ayah = page;
        for line in 1..=3i64 {
            let first = next_word_id;
            for w in 1..=4i64 {
                let text = if w == 4 { "۝١" } else { "بِسْمِ" };
                let loc = format!("2:{ayah}:{}", (line - 1) * 4 + w);
                words_conn
                    .execute(
                        "INSERT INTO words VALUES (?1, ?2, 2, ?3, ?4, ?5)",
                        rusqlite::params![next_word_id, loc, ayah, (line - 1) * 4 + w, text],
                    )
                    .expect("insert word");
                next_word_id += 1;
            }
            let last = next_word_id - 1;
            layout_conn
                .execute(
                    "INSERT INTO pages VALUES (?1, ?2, 'ayah', 0, ?3, ?4, '')",
                    rusqlite::params![page, line, first, last],
                )
                .expect("insert page line");
        }
    }

    let reader = MushafReader::from_connections(
        MushafScript::Madani1421,
        RewayahId::Hafs,
        layout_conn,
        words_conn,
        None,
    );
    MushafEngine::new(reader, tier)
}

#[test]
fn mushaf_engine_and_reader_are_send_sync() {
    assert_send_sync::<MushafReader>();
    assert_send_sync::<MushafEngine>();
}

#[test]
fn mushaf_page_validation_smoke() {
    assert!(validate_mushaf_page(MushafScript::Madani1421, 1).is_ok());
    assert!(validate_mushaf_page(MushafScript::Madani1421, 605).is_err());
    assert!(validate_mushaf_page(MushafScript::IndoPak, 604).is_ok());
    assert!(validate_mushaf_page(MushafScript::IndoPak, 605).is_err());
    assert_eq!(rewayah_words_db(RewayahId::Warsh), "dk_words_warsh.db");
}

#[test]
fn decoupled_prefetch_does_not_load_neighbors_on_sync_reads() {
    let engine = build_synthetic_multi_page_engine(MemoryTier::Standard4Gb);
    let metrics = PageMetrics::for_viewport(390.0, 844.0);

    // 1. Synchronous get_page loads ONLY page 5 (neighbors 4 & 6 must NOT be fetched).
    let p5 = engine
        .get_page(MushafScript::Madani1421, RewayahId::Hafs, 5)
        .expect("get page 5");
    assert_eq!(p5.page_number, 5);
    let stats = engine.cache_stats();
    assert_eq!(
        stats.live_pages, 1,
        "sync get_page must not prefetch neighbors"
    );
    assert_eq!(stats.misses, 1);

    // 2. layout_page, hit_test, page_decorations, and page_tajweed_spans must NOT prefetch.
    let geom = engine
        .layout_page(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            5,
            390.0,
            844.0,
            &metrics,
        )
        .expect("layout page 5");
    let w = &geom.lines[0].words[0];
    let hit = engine
        .hit_test(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            5,
            390.0,
            844.0,
            &metrics,
            w.rect.center_x(),
            w.rect.center_y(),
        )
        .expect("hit_test")
        .expect("hit word");
    assert_eq!(hit.verse_key, VerseKey { surah: 2, ayah: 5 });

    let _ = engine
        .page_decorations(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            5,
            390.0,
            844.0,
            &metrics,
            NumberingSystem::Arab,
        )
        .expect("decorations");
    let _ = engine
        .page_tajweed_spans(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            5,
            &TajweedConfig::for_theme(false),
        )
        .expect("tajweed");
    assert_eq!(
        engine.cache_stats().live_pages,
        1,
        "layout/hit_test/decorations/tajweed must never prefetch neighbor pages"
    );

    // 3. Explicit prefetch_neighbors pre-warms [4, 6] cleanly.
    let newly_loaded = engine
        .prefetch_neighbors(MushafScript::Madani1421, RewayahId::Hafs, 5)
        .expect("prefetch neighbors");
    assert_eq!(newly_loaded, 2);
    assert_eq!(engine.cache_stats().live_pages, 3);

    // 4. Subsequent reads of pages 4 & 6 are immediate cache hits (zero extra misses).
    let misses_before = engine.cache_stats().misses;
    let _ = engine
        .get_page(MushafScript::Madani1421, RewayahId::Hafs, 4)
        .expect("cached p4");
    let _ = engine
        .get_page(MushafScript::Madani1421, RewayahId::Hafs, 6)
        .expect("cached p6");
    assert_eq!(engine.cache_stats().misses, misses_before);
}

#[test]
fn hit_test_uses_bounded_geometry_lru_cache_for_o1_taps() {
    let engine = build_synthetic_multi_page_engine(MemoryTier::LowRam2Gb);
    let metrics = PageMetrics::for_viewport(390.0, 844.0);

    let geom = engine
        .layout_page_arc(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            2,
            390.0,
            844.0,
            &metrics,
        )
        .expect("layout p2");
    assert_eq!(engine.geometry_cache_stats().misses, 1);
    assert_eq!(engine.geometry_cache_stats().hits, 0);

    let first_word = &geom.lines[0].words[0];
    let page_hits_before = engine.cache_stats().hits;

    // 50 repeated hit-tests must hit geometry cache O(1) with ZERO layout recomputations
    // and ZERO page-cache touches!
    for _ in 0..50 {
        let hit = engine
            .hit_test(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                2,
                390.0,
                844.0,
                &metrics,
                first_word.rect.center_x(),
                first_word.rect.center_y(),
            )
            .expect("hit_test")
            .expect("word hit");
        assert_eq!(hit.verse_key, VerseKey { surah: 2, ayah: 2 });
    }

    let gstats = engine.geometry_cache_stats();
    assert_eq!(gstats.misses, 1);
    assert_eq!(gstats.hits, 50);
    assert_eq!(
        engine.cache_stats().hits,
        page_hits_before,
        "O(1) geometry cache hit must bypass page cache & layout recomputation"
    );

    // Bounded LRU ceiling enforced across > capacity pages (LowRam2Gb = 6).
    for p in 1..=10u16 {
        let _ = engine
            .layout_page_arc(
                MushafScript::Madani1421,
                RewayahId::Hafs,
                p,
                390.0,
                844.0,
                &metrics,
            )
            .expect("layout");
    }
    assert!(engine.geometry_cache_stats().live_entries <= MemoryTier::LowRam2Gb.max_pages());
    assert!(engine.geometry_cache_stats().evictions >= 4);

    // Memory pressure retains only active foreground page & geometry.
    let report = engine.on_memory_pressure_detailed();
    assert!(report.evicted_pages >= 5);
    assert!(report.evicted_geometries >= 5);
    assert!(report.freed_bytes_estimate > 0);
    assert_eq!(engine.cache_stats().live_pages, 1);
    assert_eq!(engine.geometry_cache_stats().live_entries, 1);
}

#[test]
fn concurrent_shared_ref_reads_and_hit_tests_are_lock_safe() {
    let engine = Arc::new(build_synthetic_multi_page_engine(MemoryTier::Standard4Gb));
    let mut handles = Vec::new();

    for tid in 0..6u16 {
        let eng = Arc::clone(&engine);
        handles.push(thread::spawn(move || {
            let metrics = PageMetrics::for_viewport(390.0, 844.0);
            for iter in 0..20u16 {
                // Pages 2..=9 ensure neighbors [page-1, page+1] all fall inside 1..=10.
                let page = ((tid + iter) % 8) + 2;
                let layout = eng
                    .get_page(MushafScript::Madani1421, RewayahId::Hafs, page)
                    .expect("concurrent get_page");
                assert_eq!(layout.page_number, page);

                let geom = eng
                    .layout_page_arc(
                        MushafScript::Madani1421,
                        RewayahId::Hafs,
                        page,
                        390.0,
                        844.0,
                        &metrics,
                    )
                    .expect("concurrent layout_page_arc");
                let word = &geom.lines[0].words[0];
                let hit = eng
                    .hit_test(
                        MushafScript::Madani1421,
                        RewayahId::Hafs,
                        page,
                        390.0,
                        844.0,
                        &metrics,
                        word.rect.center_x(),
                        word.rect.center_y(),
                    )
                    .expect("concurrent hit_test");
                assert!(hit.is_some());

                if iter % 5 == 0 {
                    let _ = eng
                        .prefetch_neighbors(MushafScript::Madani1421, RewayahId::Hafs, page)
                        .expect("concurrent prefetch");
                }
            }
        }));
    }

    for h in handles {
        h.join().expect("worker thread must not panic");
    }

    assert!(engine.cache_stats().live_pages <= MemoryTier::Standard4Gb.max_pages());
    assert!(engine.geometry_cache_stats().live_entries <= MemoryTier::Standard4Gb.max_pages());
}

#[test]
fn pooled_file_reader_concurrent_misses_and_memory_pressure_shrink_pools() {
    let tmp_dir =
        std::env::temp_dir().join(format!("bayaan_mushaf_pool_test_{}", std::process::id()));
    let _ = std::fs::remove_dir_all(&tmp_dir);
    std::fs::create_dir_all(&tmp_dir).expect("create temp dir");
    let layout_path = tmp_dir.join("layout.db");
    let words_path = tmp_dir.join("words.db");

    {
        let layout_conn = Connection::open(&layout_path).expect("create layout db");
        let words_conn = Connection::open(&words_path).expect("create words db");
        layout_conn
            .execute_batch(
                "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
                     INSERT INTO info VALUES ('Pooled Test', 604, 15, 'digitalkhatt');
                     CREATE TABLE pages (
                       page_number INTEGER, line_number INTEGER, line_type TEXT,
                       is_centered INTEGER, first_word_id INTEGER, last_word_id INTEGER,
                       surah_number INTEGER
                     );",
            )
            .expect("layout schema");
        words_conn
            .execute_batch(
                "CREATE TABLE words (
                       id INTEGER PRIMARY KEY, location TEXT, surah INTEGER,
                       ayah INTEGER, word INTEGER, text TEXT
                     );",
            )
            .expect("words schema");
        let mut wid = 1i64;
        for p in 1..=8i64 {
            for l in 1..=2i64 {
                let first = wid;
                for w in 1..=3i64 {
                    let txt = if w == 3 { "۝١" } else { "ٱلْحَمْدُ" };
                    words_conn
                        .execute(
                            "INSERT INTO words VALUES (?1, ?2, 2, ?3, ?4, ?5)",
                            rusqlite::params![
                                wid,
                                format!("2:{p}:{}", (l - 1) * 3 + w),
                                p,
                                (l - 1) * 3 + w,
                                txt
                            ],
                        )
                        .expect("insert word");
                    wid += 1;
                }
                layout_conn
                    .execute(
                        "INSERT INTO pages VALUES (?1, ?2, 'ayah', 0, ?3, ?4, '')",
                        rusqlite::params![p, l, first, wid - 1],
                    )
                    .expect("insert line");
            }
        }
    }

    let reader = MushafReader::open_sqlite(
        MushafScript::Madani1421,
        RewayahId::Hafs,
        &layout_path,
        &words_path,
    )
    .expect("open pooled file reader");
    let engine = Arc::new(MushafEngine::new(reader, MemoryTier::LowRam2Gb));

    // Spawn 4 concurrent threads performing cold misses + hit_test_normalized simultaneously.
    let mut handles = Vec::new();
    for tid in 0..4u16 {
        let eng = Arc::clone(&engine);
        handles.push(thread::spawn(move || {
            for offset in 0..4u16 {
                let page = ((tid * 2 + offset) % 8) + 1;
                let p = eng
                    .get_page(MushafScript::Madani1421, RewayahId::Hafs, page)
                    .expect("pooled get_page");
                assert_eq!(p.page_number, page);
                let _ = eng
                    .hit_test_normalized(MushafScript::Madani1421, RewayahId::Hafs, page, 0.5, 0.1)
                    .expect("hit_test_normalized");
            }
        }));
    }
    for h in handles {
        h.join().expect("pooled thread join");
    }

    let report = engine.on_memory_pressure_detailed();
    assert!(
        report.evicted_idle_connections >= 2,
        "expected pooled SQLite idle connections to shrink on memory pressure, got {}",
        report.evicted_idle_connections
    );
    assert_eq!(engine.cache_stats().live_pages, 1);

    let _ = std::fs::remove_dir_all(&tmp_dir);
}

#[test]
fn real_assets_end_to_end_engine_geometry_and_hit_test() {
    let assets_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf");
    if !assets_dir.is_dir() {
        return;
    }

    let engine = MushafEngine::open_assets_dir(&assets_dir, MemoryTier::LowRam2Gb)
        .expect("open real mushaf engine");
    let metrics = PageMetrics::for_viewport(390.0, 844.0);

    // Al-Fatiha (p.1) centered layout + hit test
    let geom1 = engine
        .layout_page(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            390.0,
            844.0,
            &metrics,
        )
        .expect("layout real p.1");
    assert_eq!(geom1.lines.len(), 8);
    assert_eq!(geom1.lines[1].alignment, LineAlignment::CenteredRtl);
    let first_word = geom1.lines[1].words.first().expect("first word of Fatiha");
    let hit = hit_test(
        &geom1,
        first_word.rect.center_x(),
        first_word.rect.center_y(),
    )
    .expect("tap first word of Fatiha");
    assert_eq!(hit.verse_key, VerseKey { surah: 1, ayah: 1 });
    assert_eq!(hit.position, 1);

    // Full 15-line justified page (p.3) + hit test + cache cap <= 6
    let geom3 = engine
        .layout_page(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            3,
            390.0,
            844.0,
            &metrics,
        )
        .expect("layout real p.3");
    assert_eq!(geom3.lines.len(), 15);
    assert_eq!(geom3.lines[0].alignment, LineAlignment::JustifiedRtl);
    assert!(engine.cache_stats().live_pages <= MemoryTier::LowRam2Gb.max_pages());

    // IndoPak strictly 604-page geometry (page 604 succeeds, page 605 fails)
    assert!(
        engine
            .layout_page(
                MushafScript::IndoPak,
                RewayahId::Hafs,
                605,
                390.0,
                844.0,
                &metrics,
            )
            .is_err()
    );
    let geom604 = engine
        .layout_page(
            MushafScript::IndoPak,
            RewayahId::Hafs,
            604,
            390.0,
            844.0,
            &metrics,
        )
        .expect("layout real IndoPak p.604");
    assert_eq!(geom604.page_number, 604);
    assert!(geom604.lines.len() >= 8);
}

#[test]
fn real_assets_end_to_end_typography_pipeline() {
    let assets_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("..")
        .join("..")
        .join("assets-linked")
        .join("mushaf");
    if !assets_dir.is_dir() {
        return;
    }

    let engine = MushafEngine::open_assets_dir_with_fonts(&assets_dir, MemoryTier::Standard4Gb)
        .expect("open mushaf engine with fonts");
    assert!(!engine.fonts().is_empty());

    let dk_metrics = digital_khatt_metrics(390.0, 844.0);

    // 1. OpenType shaping + kashida justification on page 3
    let shaped = engine
        .shape_page(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            3,
            390.0,
            844.0,
            &dk_metrics,
        )
        .expect("shape p.3");
    assert!(shaped.is_shaped);
    assert_eq!(shaped.lines.len(), 15);

    // 2. Tajweed spans (enabled vs disabled)
    let spans_on = engine
        .page_tajweed_spans(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            &TajweedConfig::for_theme(true),
        )
        .expect("tajweed p.1");
    assert!(spans_on.iter().any(|(_, s)| !s.is_empty()));
    let spans_off = engine
        .page_tajweed_spans(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            1,
            &TajweedConfig::disabled(),
        )
        .expect("tajweed off p.1");
    assert!(spans_off.iter().all(|(_, s)| s.is_empty()));

    // 3. Decorations + Spread pairing on page 416 (As-Sajdah)
    let dec416 = engine
        .page_decorations(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            416,
            390.0,
            844.0,
            &dk_metrics,
            NumberingSystem::Arab,
        )
        .expect("decorations p.416");
    assert_eq!(dec416.sajdah_markers.len(), 1);
    let spread416 =
        MushafEngine::spread_for_page(MushafScript::Madani1421, 416).expect("spread 416");
    assert_eq!(spread416.right_page, 415);
    assert_eq!(spread416.left_page, Some(416));

    // 4. Whole-surah Verse-by-Verse projection spanning multiple pages (Surah 67 Al-Mulk, pp. 562–564)
    let mulk = engine
        .project_surah_verses(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            67,
            &TajweedConfig::default(),
            NumberingSystem::Arab,
            &[],
        )
        .expect("project Surah 67 Al-Mulk");
    assert_eq!(mulk.surah_number, 67);
    assert_eq!(mulk.verses.len(), 30);
    assert!(mulk.end_page > mulk.start_page);
    assert!(mulk.basmala.is_some());

    // 5. Auto-scroll plan for page 3
    let plan = engine
        .auto_scroll_plan_for_page(
            MushafScript::Madani1421,
            RewayahId::Hafs,
            3,
            390.0,
            844.0,
            &dk_metrics,
            &AutoScrollConfig::default(),
        )
        .expect("auto-scroll plan p.3");
    assert_eq!(plan.cues.len(), 15);
    assert!(plan.total_duration_ms > 20_000);
    let mid = plan
        .sample_at_ms(plan.total_duration_ms / 2)
        .expect("mid sample");
    assert!(!mid.should_advance_page);
    assert!(mid.normalized_progress > 0.4 && mid.normalized_progress < 0.6);
}
