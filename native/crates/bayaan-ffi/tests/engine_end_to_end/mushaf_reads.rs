// @ai-generated
//! Shaped pages, layouts, tajweed and staged bundles.

use super::*;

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
    // @ai-start
    // Threads 2..6 read while the bundled editions may not be imported yet. They get an answer at
    // once: nothing, or the text.
    for _ in 0..2 {
        let eng = Arc::clone(&engine);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let tr = eng
                .get_verse_translations(1, 1, vec!["saheeh".into()])
                .expect("concurrent get_verse_translations");
            assert!(tr.iter().all(|t| t.text.contains("Entirely Merciful")));
        }));
    }
    for _ in 0..2 {
        let eng = Arc::clone(&engine);
        let b = Arc::clone(&barrier);
        handles.push(thread::spawn(move || {
            b.wait();
            let tf = eng
                .get_verse_tafaseer(1, 1, vec!["169".into()])
                .expect("concurrent get_verse_tafaseer");
            assert!(tf.iter().all(|t| t.plain_text.contains("Basmalah")));
        }));
    }
    for h in handles {
        h.join().expect("worker thread panicked");
    }
    let translations = engine
        .get_verse_translations(1, 1, vec!["saheeh".into()])
        .expect("translations");
    let tafaseer = engine
        .get_verse_tafaseer(1, 1, vec!["169".into()])
        .expect("tafaseer");
    assert_eq!((translations.len(), tafaseer.len()), (1, 1));
    // @ai-end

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
