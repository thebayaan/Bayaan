//! Tests that need private engine state.

use std::sync::atomic::Ordering;
use std::sync::{Arc, Barrier};
use std::thread;

use bayaan_models::{LanguageCode, MushafScript, RewayahId, VerseKey};
use bayaan_mushaf::MushafReader;
use bayaan_mushaf::reader::REWAYAH_UNITS_CACHE_CAPACITY;
use rusqlite::Connection;

use super::*;
use crate::types::{FfiAppSettingsPatch, FfiAppSettingsSnapshot, FfiEngineEvent};

#[test]
fn default_app_settings_mushaf_script_is_madani_1405() {
    assert_eq!(
        FfiAppSettingsSnapshot::default().mushaf_script,
        MushafScript::Madani1405
    );
    let engine = BayaanEngine::in_memory().expect("in-memory engine");
    let snapshot = engine.get_app_settings().expect("default settings");
    assert_eq!(snapshot.mushaf_script, MushafScript::Madani1405);
}

#[test]
fn concurrent_update_app_settings_disjoint_patches_never_clobber_and_callback_is_lock_free() {
    struct ReentrantObserver {
        engine: Arc<BayaanEngine>,
        calls: Arc<AtomicU32>,
        did_reentrant_write: Arc<AtomicBool>,
    }
    impl BayaanEngineObserver for ReentrantObserver {
        fn on_engine_event(&self, event: FfiEngineEvent) {
            if matches!(event, FfiEngineEvent::UserDataChanged { .. }) {
                // Must not deadlock when observer reads or writes settings during callback!
                let _ = self.engine.get_app_settings().expect("reentrant get");
                if !self.did_reentrant_write.swap(true, Ordering::AcqRel) {
                    let _ = self
                        .engine
                        .update_app_settings(FfiAppSettingsPatch {
                            keep_screen_awake: Some(false),
                            ..FfiAppSettingsPatch::default()
                        })
                        .expect("reentrant write must not deadlock on app_settings_lock");
                }
                self.calls.fetch_add(1, Ordering::AcqRel);
            }
        }
    }

    // Run multiple barrier-synchronized rounds to stress the read-modify-write race.
    for round in 0..25u32 {
        let engine = BayaanEngine::in_memory().expect("in-memory engine");
        let calls = Arc::new(AtomicU32::new(0));
        let did_reentrant_write = Arc::new(AtomicBool::new(false));
        engine
            .set_observer(Box::new(ReentrantObserver {
                engine: Arc::clone(&engine),
                calls: Arc::clone(&calls),
                did_reentrant_write: Arc::clone(&did_reentrant_write),
            }))
            .expect("set observer");

        let barrier = Arc::new(Barrier::new(4));
        let e1 = Arc::clone(&engine);
        let b1 = Arc::clone(&barrier);
        let t1 = thread::spawn(move || {
            b1.wait();
            e1.update_app_settings(FfiAppSettingsPatch {
                language: Some(LanguageCode::Ar),
                ..FfiAppSettingsPatch::default()
            })
            .expect("patch language");
        });

        let e2 = Arc::clone(&engine);
        let b2 = Arc::clone(&barrier);
        let t2 = thread::spawn(move || {
            b2.wait();
            e2.update_app_settings(FfiAppSettingsPatch {
                tajweed_enabled: Some(true),
                ..FfiAppSettingsPatch::default()
            })
            .expect("patch tajweed");
        });

        let e3 = Arc::clone(&engine);
        let b3 = Arc::clone(&barrier);
        let t3 = thread::spawn(move || {
            b3.wait();
            e3.update_app_settings(FfiAppSettingsPatch {
                playback_speed: Some(1.5),
                ..FfiAppSettingsPatch::default()
            })
            .expect("patch speed");
        });

        let e4 = Arc::clone(&engine);
        let b4 = Arc::clone(&barrier);
        let t4 = thread::spawn(move || {
            b4.wait();
            e4.update_app_settings(FfiAppSettingsPatch {
                haptics_enabled: Some(false),
                ..FfiAppSettingsPatch::default()
            })
            .expect("patch haptics");
        });

        t1.join().expect("join t1");
        t2.join().expect("join t2");
        t3.join().expect("join t3");
        t4.join().expect("join t4");

        let final_settings = engine.get_app_settings().expect("final settings");
        assert_eq!(
            final_settings.language,
            LanguageCode::Ar,
            "round {round}: language clobbered"
        );
        assert!(
            final_settings.tajweed_enabled,
            "round {round}: tajweed_enabled clobbered"
        );
        assert!(
            (final_settings.playback_speed - 1.5).abs() < 1e-4,
            "round {round}: playback_speed clobbered ({})",
            final_settings.playback_speed
        );
        assert!(
            !final_settings.haptics_enabled,
            "round {round}: haptics_enabled clobbered"
        );
        assert!(
            !final_settings.keep_screen_awake,
            "round {round}: reentrant observer write clobbered"
        );
        assert_eq!(calls.load(Ordering::Acquire), 5);
        engine.clear_observer().expect("clear observer");
    }
}

#[test]
fn rewayah_units_cache_is_bounded_lru_uses_batched_reader_and_evicts_on_memory_pressure() {
    let layout_conn = Connection::open_in_memory().expect("layout conn");
    let words_conn = Connection::open_in_memory().expect("words conn");
    layout_conn
        .execute_batch(
            "CREATE TABLE info (name TEXT, number_of_pages INTEGER, lines_per_page INTEGER, font_name TEXT);
             INSERT INTO info VALUES ('Synthetic', 604, 15, 'digitalkhatt');
             CREATE TABLE pages (
               page_number INTEGER, line_number INTEGER, line_type TEXT,
               is_centered INTEGER, first_word_id INTEGER, last_word_id INTEGER, surah_number INTEGER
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

    // Seed 40 surahs (> REWAYAH_UNITS_CACHE_CAPACITY = 32), with multiple ayahs each.
    let mut next_id = 1i64;
    let total_surahs = (REWAYAH_UNITS_CACHE_CAPACITY as u16) + 8;
    for surah in 1..=total_surahs {
        let ayahs = if surah == 2 { 5 } else { 2 };
        for ayah in 1..=ayahs {
            let marker = format!("\u{06DD}{}", bayaan_mushaf::to_arabic_indic_digits(ayah));
            for (w, text) in [(1, "بِسْمِ"), (2, marker.as_str())] {
                words_conn
                    .execute(
                        "INSERT INTO words VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                        rusqlite::params![
                            next_id,
                            format!("{surah}:{ayah}:{w}"),
                            surah,
                            ayah,
                            w,
                            text
                        ],
                    )
                    .expect("insert word");
                next_id += 1;
            }
        }
    }

    let reader = MushafReader::from_connections(
        MushafScript::Madani1421,
        RewayahId::Hafs,
        layout_conn,
        words_conn,
        None,
    );
    let mushaf = MushafEngine::new(reader, MemoryTier::Standard4Gb);
    let engine = BayaanEngine::in_memory().expect("in-memory engine");
    *write_lock(&engine.mushaf, "mushaf").expect("write mushaf") = Some(mushaf);

    for surah in 1..=total_surahs {
        let units = engine
            .rewayah_verse_units_for_surah(RewayahId::Hafs, surah)
            .expect("load surah units");
        let expected_ayahs = if surah == 2 { 5 } else { 2 };
        assert_eq!(units.len(), expected_ayahs);

        let cache_len = engine
            .rewayah_units_cache
            .lock()
            .expect("lock units cache")
            .len();
        assert!(
            cache_len <= REWAYAH_UNITS_CACHE_CAPACITY,
            "rewayah_units_cache must stay bounded <= {REWAYAH_UNITS_CACHE_CAPACITY}, got {cache_len}"
        );
    }

    let cache_len_before = engine
        .rewayah_units_cache
        .lock()
        .expect("lock units cache")
        .len();
    assert_eq!(cache_len_before, REWAYAH_UNITS_CACHE_CAPACITY);

    let report = engine.on_memory_pressure().expect("memory pressure");
    assert_eq!(
        report.evicted_rewayah_units,
        REWAYAH_UNITS_CACHE_CAPACITY as u32
    );
    assert!(
        engine
            .rewayah_units_cache
            .lock()
            .expect("lock units cache")
            .is_empty()
    );
}

#[test]
fn page_for_verse_uses_static_o1_table_without_locking_mushaf_for_madani_and_qcf() {
    let engine = BayaanEngine::in_memory().expect("in-memory engine");

    // Hold an exclusive write lock on `self.mushaf` while a worker thread resolves pages
    // across all 5 Madani/QCF scripts. If `page_for_verse` touched `self.mushaf` or SQLite,
    // the worker thread would block indefinitely!
    let _exclusive_mushaf_guard = engine.mushaf.write().expect("hold mushaf write lock");

    let eng = Arc::clone(&engine);
    let worker = thread::spawn(move || {
        let cases = [
            (VerseKey { surah: 1, ayah: 1 }, 1),
            (VerseKey { surah: 2, ayah: 1 }, 2),
            (
                VerseKey {
                    surah: 2,
                    ayah: 255,
                },
                42,
            ),
            (VerseKey { surah: 18, ayah: 1 }, 293),
            (
                VerseKey {
                    surah: 114,
                    ayah: 6,
                },
                604,
            ),
        ];
        for script in [
            MushafScript::Madani1405,
            MushafScript::Madani1421,
            MushafScript::Madani1441,
            MushafScript::QcfV1,
            MushafScript::QcfV2,
        ] {
            for (vk, expected_page) in cases {
                assert_eq!(
                    eng.page_for_verse(script, vk)
                        .expect("static page_for_verse"),
                    expected_page,
                    "mismatch for {script:?} {vk:?}"
                );
            }
            assert!(
                eng.page_for_verse(script, VerseKey { surah: 0, ayah: 1 })
                    .is_err()
            );
        }
    });
    worker
        .join()
        .expect("page_for_verse must complete without waiting on self.mushaf lock");
}
