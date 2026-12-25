// @ai-generated
//! Opening the engine and hydrating it.

use super::*;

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
