//! Synthetic + real-asset tests for `bayaan_content::adhkar::AdhkarEngine`.

use std::path::PathBuf;

use bayaan_content::{
    AdhkarBroadTag, AdhkarEngine, SuperCategorySection, dhikr_count_key, shorten_category_title,
};
use bayaan_db::UserDb;

fn find_asset(rel_assets_linked: &str, rel_bayaan: &str) -> Option<PathBuf> {
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let wt_root = manifest.parent()?.parent()?;

    let candidates = [
        wt_root.join("assets-linked").join(rel_assets_linked),
        wt_root
            .parent()?
            .parent()?
            .join("bayaan-native/assets-linked")
            .join(rel_assets_linked),
        wt_root.parent()?.parent()?.join("Bayaan").join(rel_bayaan),
    ];
    candidates.into_iter().find(|p| p.exists())
}

#[test]
fn synthetic_adhkar_engine_all_29_super_categories_search_and_tasbih() {
    let sample_json = r#"{
        "meta": {
            "total_categories": 3,
            "total_duas": 4,
            "audio_source": "hisnmuslim.com",
            "source_book": "Hisnul Muslim"
        },
        "categories": [
            {"id": "27", "title": "Words of remembrance for morning and evening", "broad_tags": ["daily"], "dhikr_count": 2},
            {"id": "quranic-duas", "title": "Quranic Duas (Rabbana)", "broad_tags": ["spiritual"], "dhikr_count": 1},
            {"id": "names-of-allah", "title": "99 Names of Allah", "broad_tags": ["spiritual"], "dhikr_count": 1}
        ],
        "adhkar": [
            {
                "id": "75",
                "category_id": "27",
                "category_name": "Words of remembrance for morning and evening",
                "arabic": "اللَّهُ لَا إِلَٰهَ إِلَّا هُوَ الْحَيُّ الْقَيُّومُ",
                "translation": "Allah - there is no deity except Him, the Ever-Living, the Sustainer.",
                "transliteration": "Allahu la ilaha illa huwa al-hayyu al-qayyum",
                "instruction": "Whoever recites this in the morning is protected until evening.",
                "repeat_count": 1,
                "audio_file": "adhkar_75.mp3",
                "order_index": 0
            },
            {
                "id": "76",
                "category_id": "27",
                "category_name": "Words of remembrance for morning and evening",
                "arabic": "قُلْ هُوَ اللَّهُ أَحَدٌ",
                "translation": "Say, He is Allah, One.",
                "transliteration": "Qul huwa Allahu ahad",
                "instruction": "Recite three times in the morning and evening.",
                "repeat_count": 3,
                "audio_file": "adhkar_76.mp3",
                "order_index": 1
            },
            {
                "id": "quranic-1",
                "category_id": "quranic-duas",
                "arabic": "رَبَّنَا تَقَبَّلْ مِنَّا",
                "translation": "Our Lord, accept from us.",
                "transliteration": "Rabbana taqabbal minna",
                "instruction": "Surah 2, Ayah 127 (2:127)",
                "repeat_count": 1,
                "audio_file": "adhkar_268.mp3",
                "order_index": 0
            },
            {
                "id": "name-1",
                "category_id": "names-of-allah",
                "arabic": "الرَّحْمَنُ",
                "translation": "The Beneficent",
                "transliteration": "Ar-Rahmaan",
                "instruction": "Quran: 1:3, 17:110",
                "repeat_count": 1,
                "audio_file": "adhkar_308.mp3",
                "order_index": 0
            }
        ],
        "super_category_dhikr_ids": {
            "morning-adhkar": ["75", "76"],
            "evening-adhkar": ["75", "76"]
        },
        "super_category_audio_overrides": {
            "evening-adhkar": {
                "75": "adhkar_evening_75.mp3",
                "76": "adhkar_evening_76.mp3"
            }
        }
    }"#;

    let engine = AdhkarEngine::from_json_str(sample_json).expect("parse adhkar");

    // Exact 29 super-categories: 13 Main + 16 Other
    assert_eq!(engine.super_categories().len(), 29);
    assert_eq!(
        engine
            .super_categories_by_section(SuperCategorySection::Main)
            .len(),
        13
    );
    assert_eq!(
        engine
            .super_categories_by_section(SuperCategorySection::Other)
            .len(),
        16
    );

    // Bento column layout
    let (main_left, main_right) = engine.bento_columns(SuperCategorySection::Main);
    assert_eq!(main_left.len() + main_right.len(), 13);

    // Morning vs Evening audio override resolution
    let morning = engine
        .adhkar_for_super_category("morning-adhkar")
        .expect("morning");
    assert_eq!(morning.total_items, 2);
    assert_eq!(
        morning.category_groups[0].adhkar[0].audio_file.as_deref(),
        Some("adhkar_75.mp3")
    );

    let evening = engine
        .adhkar_for_super_category("evening-adhkar")
        .expect("evening");
    assert_eq!(
        evening.category_groups[0].adhkar[0].audio_file.as_deref(),
        Some("adhkar_evening_75.mp3")
    );
    assert_eq!(
        engine
            .resolve_audio("75", Some("evening-adhkar"))
            .expect("audio")
            .audio_file
            .as_deref(),
        Some("adhkar_evening_75.mp3")
    );

    // Arabic search (diacritic-insensitive) & English search
    let ar_hits = engine.search("الحي القيوم", 10);
    assert_eq!(ar_hits.adhkar.len(), 1);
    assert_eq!(ar_hits.adhkar[0].id, "75");

    let en_hits = engine.search("Beneficent", 10);
    assert_eq!(en_hits.adhkar.len(), 1);
    assert_eq!(en_hits.adhkar[0].id, "name-1");

    // Category title shortening
    assert_eq!(
        shorten_category_title("Words of remembrance for morning and evening"),
        "Morning & Evening"
    );
    assert_eq!(
        shorten_category_title("Invocation for entering the mosque"),
        "Entering Mosque"
    );
    assert_eq!(
        dhikr_count_key("75", Some("morning-adhkar")),
        "morning-adhkar:75"
    );
    assert_eq!(dhikr_count_key("75", None), "75");

    // UserDb daily Tasbih progress & morning/evening isolation
    let user_db = UserDb::open_in_memory().expect("user db");
    let p1 = engine
        .increment_tasbih(&user_db, "75", Some("morning-adhkar"), "2026-06-01", 1000)
        .expect("inc morning 75");
    assert!(p1.completed);

    for _ in 0..3 {
        engine
            .increment_tasbih(&user_db, "76", Some("morning-adhkar"), "2026-06-01", 1100)
            .expect("inc morning 76");
    }

    let morning_prog = engine
        .daily_progress_for_super_category(&user_db, "morning-adhkar", "2026-06-01")
        .expect("morning progress");
    assert!(morning_prog.is_fully_completed);
    assert_eq!(morning_prog.completed_items, 2);
    assert_eq!(morning_prog.total_taps, 4);

    // Evening has its own independent scoped counts!
    let evening_prog = engine
        .daily_progress_for_super_category(&user_db, "evening-adhkar", "2026-06-01")
        .expect("evening progress");
    assert_eq!(evening_prog.completed_items, 0);
    assert_eq!(evening_prog.total_taps, 0);

    // Broad tag filter
    assert_eq!(engine.categories_by_tag(AdhkarBroadTag::Daily).len(), 1);
    assert_eq!(engine.categories_by_tag(AdhkarBroadTag::Spiritual).len(), 2);
}

#[test]
fn real_adhkar_json_loads_all_29_super_categories_134_categories_and_400_plus_items() {
    let Some(path) = find_asset("catalogs/adhkar.json", "data/adhkar.json") else {
        eprintln!("skipping real_adhkar_json test: adhkar.json not found");
        return;
    };

    let engine = AdhkarEngine::from_json_file(&path).expect("load real adhkar.json");
    assert_eq!(engine.super_categories().len(), 29);
    assert_eq!(engine.categories().len(), 134);
    assert!(engine.all_adhkar().len() >= 406);

    // Every single one of the 29 super-categories must resolve non-empty adhkar!
    for sc in engine.super_categories() {
        let resolved = engine
            .adhkar_for_super_category(&sc.id)
            .expect("super category resolves");
        assert!(
            resolved.total_items > 0,
            "super category '{}' resolved 0 items!",
            sc.id
        );
    }

    // Verify Quranic Duas (40 items) and 99 Names of Allah (99 items)
    let quranic = engine
        .adhkar_for_super_category("quranic-duas")
        .expect("quranic-duas");
    assert_eq!(quranic.total_items, 40);

    let names = engine
        .adhkar_for_super_category("names-of-allah")
        .expect("names-of-allah");
    assert_eq!(names.total_items, 99);

    // Real Arabic & English search across all 412 items
    let kursi = engine.search("الحي القيوم", 10);
    assert!(!kursi.adhkar.is_empty());

    let travel = engine.search("travel", 10);
    assert!(!travel.super_categories.is_empty());
    assert!(!travel.categories.is_empty());
}

#[test]
fn adhkar_engine_supports_local_time_context_windows_and_daily_summaries() {
    use bayaan_models::{AdhkarTimeWindow, LocalTimeContext};

    let sample_json = r#"{
        "meta": {"total_categories": 1, "total_duas": 1},
        "super_category_dhikr_ids": {
            "morning-adhkar": ["75"],
            "evening-adhkar": ["75"]
        },
        "super_category_audio_overrides": {
            "evening-adhkar": {"75": "adhkar_evening_75.mp3"}
        },
        "categories": [
            {
                "id": "27",
                "title": "Words of remembrance for morning and evening",
                "broad_tags": ["daily"],
                "dhikr_count": 1
            }
        ],
        "adhkar": [
            {
                "id": "75",
                "category_id": "27",
                "category_name": "Words of remembrance for morning and evening",
                "arabic": "أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ",
                "translation": "We have reached the morning...",
                "transliteration": "Asbahna...",
                "instruction": "Once",
                "repeat_count": 1,
                "audio_file": "adhkar_75.mp3",
                "order_index": 0
            }
        ]
    }"#;

    let engine = AdhkarEngine::from_json_str(sample_json).expect("load sample adhkar");
    let morning = LocalTimeContext {
        year: 2026,
        month: 4,
        day: 16,
        weekday: 5,
        hour: 7,
        minute: 15,
        tz_offset_seconds: 0,
    };
    let evening = LocalTimeContext {
        hour: 18,
        ..morning
    };
    let bedtime = LocalTimeContext {
        hour: 22,
        ..morning
    };

    assert_eq!(
        AdhkarEngine::active_time_window(&morning),
        AdhkarTimeWindow::Morning
    );
    assert_eq!(
        AdhkarEngine::active_time_window(&evening),
        AdhkarTimeWindow::Evening
    );
    assert_eq!(
        AdhkarEngine::situational_super_category_id(&morning),
        Some("morning-adhkar")
    );
    assert_eq!(
        AdhkarEngine::situational_super_category_id(&evening),
        Some("evening-adhkar")
    );
    assert_eq!(
        AdhkarEngine::situational_super_category_id(&bedtime),
        Some("before-sleep")
    );

    assert_eq!(
        engine
            .featured_super_category_for_time(&morning)
            .map(|s| s.id.as_str()),
        Some("morning-adhkar")
    );
    assert_eq!(
        engine
            .featured_super_category_for_time(&evening)
            .map(|s| s.id.as_str()),
        Some("evening-adhkar")
    );
    let evening_payload = engine
        .adhkar_for_time_window(&evening)
        .expect("evening payload");
    assert_eq!(evening_payload.super_category.id, "evening-adhkar");
    assert_eq!(evening_payload.total_items, 1);

    let db = UserDb::open_in_memory().expect("user db");
    let tap = engine
        .increment_tasbih_at(&db, "75", Some("morning-adhkar"), &morning, 5_000)
        .expect("inc at morning");
    assert!(tap.completed);
    let prog = engine
        .daily_progress_for_super_category_at(&db, "morning-adhkar", &morning)
        .expect("daily progress");
    assert!(prog.is_fully_completed);
    let summary = engine
        .daily_summary_at(&db, &morning)
        .expect("daily summary");
    assert_eq!(summary.date_ymd, "2026-04-16");
    assert_eq!(summary.today_completed_items, 1);
    assert_eq!(summary.current_streak_days, 1);
}
