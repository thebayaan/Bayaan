// @ai-generated
//! The first import failed, the user opened the app without the old data and used it, and imports
//! later from Settings. What they chose here stays; the rest comes from the old app.

use bayaan_db::mmkv_v4::{MMKV_STORE_I18N, MMKV_STORE_MUSHAF_SESSION, MmkvV4Builder};
use bayaan_ffi::{
    FfiAppSettingsPatch, FfiMushafSessionState, FfiReadingAidsPatch, FfiReadingProgress,
};
use bayaan_models::LanguageCode;

use super::*;

const SEARCH_HISTORY: &str = "mushaf-search-history";
const RECENT_READS: &str = "mushaf.recentPages";
const DHIKR_LAYOUT: &str = "adhkar-settings-v1";

/// An install whose user also set the dhikr layout, the reading aids and the language, on a phone
/// that is not in that language.
fn install(tag: &str) -> Install {
    let install = Install::new(tag);
    install.fill();
    let mut stores = stores();
    stores.insert(
        "adhkar-settings".to_owned(),
        json!({"state": {"arabicFontSize": 34, "translationFontSize": 22,
            "readingAidsByLanguage": {
                "en": {"showTranslation": true, "showTransliteration": false},
                "ar": {"showTranslation": true, "showTransliteration": false}}}, "version": 2})
        .to_string(),
    );
    stores.insert(
        SEARCH_HISTORY.to_owned(),
        json!([{"type": "surah", "label": "Maryam", "surahId": 19, "page": 305, "timestamp": T0},
            {"type": "page", "label": "Page 42", "page": 42, "timestamp": T0 - 1}])
        .to_string(),
    );
    let mut mushaf: Value = serde_json::from_str(&stores["mushaf-settings"]).expect("json");
    mushaf["state"]["readingAidsByLanguage"] =
        json!({"en": {"showTranslation": false, "showTransliteration": true}});
    stores.insert("mushaf-settings".to_owned(), mushaf.to_string());
    write_ios_async_storage(&install.0.join("AsyncStorage"), &stores).expect("stores");
    let app_group = install.0.join("AppGroup");
    std::fs::create_dir_all(&app_group).expect("app group");
    MmkvV4Builder::new()
        .put_f64("lastReadPage", 293.0)
        .put_f64("lastReadSurahId", 18.0)
        .put_f64("lastReadSurahPage", 293.0)
        .write_to_dir(&app_group, MMKV_STORE_MUSHAF_SESSION)
        .expect("last read page");
    MmkvV4Builder::new()
        .put_string("language_preference", "en")
        .write_to_dir(&app_group, MMKV_STORE_I18N)
        .expect("language");
    install
}

fn preference(engine: &BayaanEngine, key: &str) -> Value {
    let raw = engine.get_preference(key.to_owned()).expect("preference");
    serde_json::from_str(&raw.expect("saved")).expect("json")
}

fn save(engine: &BayaanEngine, key: &str, value: &Value) {
    engine
        .set_preference(key.to_owned(), value.to_string(), T0)
        .expect("save");
}

fn open_mushaf(engine: &BayaanEngine, page: u16) {
    engine
        .save_mushaf_session_state(FfiMushafSessionState {
            script: MushafScript::Madani1405,
            rewayah: RewayahId::Hafs,
            page,
            view_mode: "mushaf".to_owned(),
            last_verse_key: None,
            updated_at_ms: T0,
        })
        .expect("session");
    engine
        .save_reading_progress(FfiReadingProgress {
            id: "default".to_owned(),
            last_page: page,
            last_verse_key: None,
            rewayah: RewayahId::Hafs,
            scroll_offset: 0.0,
            pages_read: vec![page],
            khatm_count: 0,
            updated_at_ms: T0,
        })
        .expect("progress");
    let read = json!([{"surahId": 1, "page": page, "timestamp": T0 + 5}]);
    save(engine, RECENT_READS, &read);
}

fn pages(reads: &Value) -> Vec<u64> {
    reads
        .as_array()
        .expect("list")
        .iter()
        .filter_map(|read| read["page"].as_u64())
        .collect()
}

#[test]
fn opening_the_app_once_does_not_cost_the_old_settings() {
    let install = install("later_opened");
    let engine = install.open();
    open_mushaf(&engine, 1);
    engine
        .update_app_settings(FfiAppSettingsPatch {
            last_screen_was_mushaf: Some(true),
            ..Default::default()
        })
        .expect("settings");

    install.import(&engine);
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.reading_theme_id, "sand");
    assert_eq!(settings.mushaf_script, MushafScript::IndoPak);
    assert_eq!(settings.appearance_mode, "dark");
    assert_eq!(settings.page_design, "fullscreen");
    assert_eq!(settings.default_reciter_id.as_deref(), Some("reciter-2"));
    assert_eq!(settings.active_translation_ids, ["clear-quran"]);
    assert!((settings.playback_speed - 1.5).abs() < f32::EPSILON);

    let session = engine
        .get_mushaf_session_state()
        .expect("session")
        .expect("saved");
    assert_eq!(session.page, 293, "page 1 is where the Mushaf first opens");
    let progress = engine
        .get_reading_progress("default".to_owned())
        .expect("progress")
        .expect("saved");
    assert_eq!(progress.last_page, 293);
    assert_eq!(session.last_verse_key, progress.last_verse_key);
    assert_eq!(preference(&engine, "lastReadSurahId"), json!(18));
    assert_eq!(pages(&preference(&engine, RECENT_READS)), [1, 293, 42]);
}

#[test]
fn what_was_chosen_before_a_later_import_stays() {
    let install = install("later_chosen");
    let engine = install.open();
    open_mushaf(&engine, 50);
    engine
        .update_app_settings(FfiAppSettingsPatch {
            reading_theme_id: Some("sage".to_owned()),
            page_design: Some("fullscreen".to_owned()),
            set_default_reciter: true,
            default_reciter_id: Some("reciter-1".to_owned()),
            appearance_mode: Some("light".to_owned()),
            ..Default::default()
        })
        .expect("settings");
    engine
        .update_reading_aids_for_language(
            LanguageCode::En,
            FfiReadingAidsPatch {
                show_translation: Some(true),
                ..Default::default()
            },
        )
        .expect("reading aids");
    save(
        &engine,
        DHIKR_LAYOUT,
        &json!({"readingAidsByLanguage": {"en": {"showTranslation": false, "showTransliteration": true}},
            "arabicFontSize": 42.0, "translationFontSize": 18.0, "transliterationFontSize": 14.0}),
    );
    let searched = json!([
        {"type": "page", "label": "p. 42", "page": 42, "timestamp": T0 + 9, "surahId": null}]);
    save(&engine, SEARCH_HISTORY, &searched);

    install.import(&engine);
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.reading_theme_id, "sage");
    assert_eq!(settings.appearance_mode, "light");
    assert_eq!(settings.default_reciter_id.as_deref(), Some("reciter-1"));
    assert_eq!(settings.dark_reading_theme_id, "dark-amber");
    let session = engine.get_mushaf_session_state().expect("session");
    assert_eq!(session.expect("saved").page, 50);

    let aids = engine
        .get_reading_aids_for_language(LanguageCode::En)
        .expect("reading aids");
    assert!(aids.show_translation, "chosen here");
    assert!(aids.show_transliteration, "from the old app");

    let layout = preference(&engine, DHIKR_LAYOUT);
    assert_eq!(layout["arabicFontSize"], 42.0, "chosen here");
    assert_eq!(layout["translationFontSize"], 22.0, "from the old app");
    let aids = &layout["readingAidsByLanguage"];
    assert_eq!(aids["en"]["showTranslation"], false, "chosen here");
    assert_eq!(aids["en"]["showTransliteration"], false, "from the old app");
    assert_eq!(aids["ar"]["showTranslation"], true, "from the old app");

    let searches = preference(&engine, SEARCH_HISTORY);
    assert_eq!(pages(&searches), [42, 305], "each place once, newest first");
    assert_eq!(searches[0]["label"], "p. 42");
}

#[test]
fn a_second_later_import_changes_nothing() {
    let install = install("later_twice");
    let engine = install.open();
    open_mushaf(&engine, 1);
    install.import(&engine);

    // Back to the defaults, by hand.
    engine
        .update_app_settings(FfiAppSettingsPatch {
            appearance_mode: Some("system".to_owned()),
            page_design: Some("book".to_owned()),
            ..Default::default()
        })
        .expect("settings");
    open_mushaf(&engine, 1);
    save(&engine, SEARCH_HISTORY, &json!([]));
    let layout = json!({"arabicFontSize": 26.0, "translationFontSize": 18.0,
        "transliterationFontSize": 14.0});
    save(&engine, DHIKR_LAYOUT, &layout);

    install.import(&engine);
    let settings = engine.get_app_settings().expect("settings");
    assert_eq!(settings.appearance_mode, "system");
    assert_eq!(settings.page_design, "book");
    let session = engine.get_mushaf_session_state().expect("session");
    assert_eq!(session.expect("saved").page, 1);
    assert_eq!(preference(&engine, SEARCH_HISTORY), json!([]));
    assert_eq!(preference(&engine, DHIKR_LAYOUT), layout);
}

#[test]
fn the_language_of_the_phone_is_not_taken_for_a_choice() {
    for chosen_here in [None, Some("ar")] {
        let install = install("later_language");
        let engine = install.open();
        engine.set_language(LanguageCode::Ar);
        engine
            .update_app_settings(FfiAppSettingsPatch {
                last_screen_was_mushaf: Some(true),
                ..Default::default()
            })
            .expect("settings");
        if let Some(choice) = chosen_here {
            engine
                .set_preference("i18n.language_preference".to_owned(), choice.to_owned(), T0)
                .expect("choice");
        }

        install.import(&engine);
        let expected = if chosen_here.is_some() {
            LanguageCode::Ar
        } else {
            LanguageCode::En
        };
        let settings = engine.get_app_settings().expect("settings");
        assert_eq!(settings.language, expected);
        assert_eq!(engine.current_language(), expected);
    }
}

/// The app dies after the merged settings are saved and before the import is marked as done.
#[test]
fn a_later_import_killed_between_its_writes_is_finished_by_the_next() {
    for key in [
        "app:settings:v1",
        "mushaf:session:v1",
        DHIKR_LAYOUT,
        "app:settings:rn_imported",
    ] {
        let whole = install("later_whole");
        let cut = install("later_cut");
        let mut results = Vec::new();
        for (install, is_cut) in [(&whole, false), (&cut, true)] {
            let engine = install.open();
            open_mushaf(&engine, 1);
            save(
                &engine,
                DHIKR_LAYOUT,
                &json!({"arabicFontSize": 26.0, "translationFontSize": 18.0,
                    "transliterationFontSize": 14.0}),
            );
            engine
                .update_app_settings(FfiAppSettingsPatch {
                    tajweed_enabled: Some(true),
                    ..Default::default()
                })
                .expect("settings");
            let engine = if is_cut {
                let db = Connection::open(install.0.join("user.db")).expect("db");
                db.execute_batch(&format!(
                    "CREATE TRIGGER die_i BEFORE INSERT ON user_preferences WHEN NEW.key = '{key}'
                     BEGIN SELECT RAISE(ABORT, 'killed'); END;"
                ))
                .expect("trigger");
                engine
                    .migrate_ios_rn_v2(install.paths(), None)
                    .expect_err("cut short");
                db.execute_batch("DROP TRIGGER die_i").expect("trigger");
                drop(engine);
                install.open()
            } else {
                engine
            };
            install.import(&engine);
            let mut settings = engine.get_app_settings().expect("settings");
            settings.updated_at_ms = 0;
            let session = engine.get_mushaf_session_state().expect("session");
            results.push((
                settings,
                session.expect("saved").page,
                preference(&engine, DHIKR_LAYOUT),
                preference(&engine, RECENT_READS),
            ));
        }
        assert_eq!(results[0], results[1], "{key}");
        assert!(results[0].0.tajweed_enabled, "chosen here");
        assert_eq!(results[0].1, 293);
    }
}
