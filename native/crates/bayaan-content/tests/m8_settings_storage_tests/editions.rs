// @ai-generated
//! Translations and tafaseer.

use super::*;

// ── 3. 117 Remote Translations (48 Languages) + 2 Bundled & 20 Static Tafaseer (6 Languages) ──

#[test]
fn translations_117_remote_2_bundled_and_20_tafaseer_match_m8_contract() {
    assert_eq!(BUNDLED_TRANSLATIONS.len(), BUNDLED_TRANSLATIONS_COUNT);
    assert_eq!(BUNDLED_TRANSLATIONS.len(), 2);
    assert_eq!(BUNDLED_TRANSLATIONS[0].identifier, "saheeh");
    assert_eq!(BUNDLED_TRANSLATIONS[1].identifier, "clear-quran");
    assert!(!is_translation_deletable("saheeh"));
    assert!(!is_translation_deletable("clear-quran"));
    assert!(is_translation_deletable("en.asad"));
    assert_eq!(DELETE_ACTIVE_TRANSLATION_FALLBACK_ID, "clear-quran");
    assert_eq!(
        resolve_translation_fallback_after_delete("en.asad", "en.asad"),
        DELETE_ACTIVE_TRANSLATION_FALLBACK_ID
    );
    assert_eq!(
        resolve_translation_fallback_after_delete("en.asad", "fr.hamidullah"),
        "en.asad"
    );

    assert_eq!(
        AVAILABLE_TRANSLATIONS.len(),
        STATIC_REMOTE_TRANSLATIONS_COUNT
    );
    assert_eq!(AVAILABLE_TRANSLATIONS.len(), 117);
    let distinct_tr_langs = static_translation_language_codes();
    assert_eq!(
        distinct_tr_langs.len(),
        STATIC_REMOTE_TRANSLATION_LANGUAGES_COUNT
    );
    assert_eq!(distinct_tr_langs.len(), 48);
    assert_eq!(distinct_tr_langs[0], "en", "English must be pinned first");
    assert_eq!(
        sort_translation_language_codes_for_picker(&["ur", "en", "ar", "en"]),
        vec!["en", "ar", "ur"]
    );
    for rtl_code in RTL_TRANSLATION_LANGUAGES {
        assert_eq!(direction_for_language(rtl_code), TextDirection::Rtl);
    }

    // Tafaseer: 20 static editions across 6 languages + bundled Ibn Kathir 169
    assert_eq!(AVAILABLE_TAFASEER.len(), STATIC_TAFASEER_COUNT);
    assert_eq!(AVAILABLE_TAFASEER.len(), 20);
    let actual_ids: Vec<&str> = AVAILABLE_TAFASEER.iter().map(|t| t.identifier).collect();
    assert_eq!(
        actual_ids,
        vec![
            "169", "381", "16", "165", "166", "93", "14", "15", "164", "90", "168", "91", "170",
            "94", "157", "804", "817", "160", "818", "159"
        ]
    );
    let distinct_tf_langs: BTreeSet<&str> = AVAILABLE_TAFASEER.iter().map(|t| t.language).collect();
    let expected_tf_langs: BTreeSet<&str> = STATIC_TAFASEER_LANGUAGES.into_iter().collect();
    assert_eq!(distinct_tf_langs, expected_tf_langs);
    assert_eq!(distinct_tf_langs.len(), 6);
    for rtl_tf in RTL_TAFSEER_LANGUAGES {
        assert_eq!(direction_for_language(rtl_tf), TextDirection::Rtl);
    }

    let ik = bundled_ibn_kathir_meta();
    assert_eq!(ik.identifier, BUNDLED_IBN_KATHIR_ID);
    assert_eq!(ik.identifier, "169");
    assert_eq!(ik.name, BUNDLED_IBN_KATHIR_NAME);
    assert_eq!(ik.author_name.as_deref(), Some(BUNDLED_IBN_KATHIR_AUTHOR));
    assert_eq!(ik.language, BUNDLED_IBN_KATHIR_LANGUAGE);
    assert_eq!(ik.direction, TextDirection::Ltr);
    assert_eq!(BUNDLED_IBN_KATHIR_COMPACT_GROUP_COUNT, 1_895);
    assert_eq!(BUNDLED_IBN_KATHIR_COMPACT_BYTES, 11_134_698);
    assert_eq!(
        BUNDLED_IBN_KATHIR_COMPACT_SHA256,
        "511692b2f1e9cf01ebe4936cea5990b6152f4337d9bfceb262993cd0b6beee89"
    );

    assert_eq!(
        resolve_tafseer_fallback_after_delete(Some("169"), "169", &["16", "14"]),
        Some("16".to_owned())
    );
    assert_eq!(
        resolve_tafseer_fallback_after_delete(Some("169"), "169", &["169"]),
        None
    );
    assert_eq!(
        resolve_tafseer_fallback_after_delete(Some("16"), "169", &["16"]),
        Some("16".to_owned())
    );
    assert!(default_translations_tab_is_tafseer(LanguageCode::Ar));
    assert!(!default_translations_tab_is_tafseer(LanguageCode::En));
}

// ── Round 2 Remediation Regression Tests (M8-B1, M8-M1, M8-M2, M8-M5, M8-08) ──

#[test]
fn m8_b1_multipage_tafseer_chapter_preserves_all_pages_and_cross_page_groups() {
    let Ok(engine) = TafseerEngine::open_in_memory() else {
        panic!("open_in_memory tafseer");
    };
    let meta = bundled_ibn_kathir_meta();

    let page1 = r#"{
        "tafsirs": [
            {"verse_key": "2:1", "text": "<p>Alif Lam Mim commentary</p>"},
            {"verse_key": "2:2", "text": "<p>Book without doubt</p>"}
        ],
        "pagination": {"current_page": 1, "next_page": 2, "total_pages": 3}
    }"#;
    let page2 = r#"{
        "tafsirs": [
            {"verse_key": "2:3", "text": ""},
            {"verse_key": "2:4", "text": "<p>Those who believe in revelation</p>"}
        ],
        "pagination": {"current_page": 2, "next_page": 3, "total_pages": 3}
    }"#;
    let page3 = r#"{
        "tafsirs": [
            {"verse_key": "2:5", "text": null},
            {"verse_key": "2:6", "text": "<p>Page 3 final commentary</p>"}
        ],
        "pagination": {"current_page": 3, "next_page": null, "total_pages": 3}
    }"#;

    assert_eq!(
        TafseerEngine::extract_quran_com_next_page(page1).ok(),
        Some(Some(2))
    );
    assert_eq!(
        TafseerEngine::extract_quran_com_next_page(page2).ok(),
        Some(Some(3))
    );
    assert_eq!(
        TafseerEngine::extract_quran_com_next_page(page3).ok(),
        Some(None)
    );

    let Ok(inserted) =
        engine.import_quran_com_chapter_pages_json(&meta, 2, &[page1, page2, page3], 10_000)
    else {
        panic!("import multi-page chapter");
    };
    assert_eq!(inserted, 6, "all 6 verses across all 3 pages must survive");

    for ayah in 1..=6u16 {
        let Ok(vk) = VerseKey::new(2, ayah) else {
            panic!("valid key 2:{ayah}");
        };
        let Ok(Some(row)) = engine.get_verse_tafseer(vk, "169") else {
            panic!("verse 2:{ayah} was lost!");
        };
        if ayah == 1 {
            assert!(row.plain_text.contains("Alif Lam Mim"));
        }
        if ayah == 2 || ayah == 3 {
            // Cross-page empty-text group: 2:3 on page 2 must link back to 2:2 on page 1!
            assert_eq!(row.group_verse_key, "2:2");
            assert_eq!(row.from_ayah, 2);
            assert_eq!(row.to_ayah, 3);
            assert!(row.plain_text.contains("Book without doubt"));
        }
        if ayah == 4 || ayah == 5 {
            // Cross-page null-text group: 2:5 on page 3 must link back to 2:4 on page 2!
            assert_eq!(row.group_verse_key, "2:4");
            assert_eq!(row.from_ayah, 4);
            assert_eq!(row.to_ayah, 5);
        }
        if ayah == 6 {
            assert!(row.plain_text.contains("Page 3 final commentary"));
        }
    }

    assert!(
        engine
            .import_quran_com_chapter_pages_json(&meta, 2, &[], 11_000)
            .is_err(),
        "empty pages_json must error instead of wiping chapter"
    );
}

#[test]
fn m8_m2_deleting_bundled_ibn_kathir_transitions_catalog_state_to_available() {
    let Ok(engine) = TafseerEngine::open_in_memory() else {
        panic!("open_in_memory tafseer");
    };
    let meta = bundled_ibn_kathir_meta();

    // Before import, "169" is NOT in SQLite -> Available (not ghost Bundled).
    let Ok(initial) = engine.catalog(Some(LanguageCode::En)) else {
        panic!("catalog");
    };
    let Some(ik_before) = initial.iter().find(|e| e.identifier == "169") else {
        panic!("missing 169");
    };
    assert_eq!(ik_before.install_state, EditionInstallState::Available);

    // Import -> Bundled.
    // @ai-start
    // One surah of a chapter download no longer counts as installed, so import a whole edition.
    let compact = r#"[{"s":1,"f":1,"t":1,"text":"<p>In the name of Allah</p>"}]"#;
    assert_eq!(
        engine.import_compact_json_str(&meta, compact, 5_000).ok(),
        Some(1)
    );
    // @ai-end
    let Ok(after_import) = engine.catalog(Some(LanguageCode::En)) else {
        panic!("catalog after import");
    };
    let Some(ik_installed) = after_import.iter().find(|e| e.identifier == "169") else {
        panic!("missing 169");
    };
    assert_eq!(ik_installed.install_state, EditionInstallState::Bundled);
    assert_eq!(ik_installed.verse_count, 1);

    // Delete -> Available (zero ghost Bundled state).
    assert_eq!(engine.delete_tafseer("169").ok(), Some(true));
    let Ok(after_delete) = engine.catalog(Some(LanguageCode::En)) else {
        panic!("catalog after delete");
    };
    let Some(ik_deleted) = after_delete.iter().find(|e| e.identifier == "169") else {
        panic!("missing 169");
    };
    assert_eq!(ik_deleted.install_state, EditionInstallState::Available);
    assert_eq!(ik_deleted.verse_count, 0);

    // Re-import -> Bundled again.
    // @ai-start
    assert_eq!(
        engine.import_compact_json_str(&meta, compact, 6_000).ok(),
        Some(1)
    );
    // @ai-end
    let Ok(after_reimport) = engine.catalog(Some(LanguageCode::En)) else {
        panic!("catalog after reimport");
    };
    let Some(ik_reimported) = after_reimport.iter().find(|e| e.identifier == "169") else {
        panic!("missing 169");
    };
    assert_eq!(ik_reimported.install_state, EditionInstallState::Bundled);
}

#[test]
fn m8_08_and_m8_m5_clear_quran_title_and_localized_language_picker_sorting() {
    // M8-08: Bundled Clear Quran uses single-line "The Clear Quran" for both name & english_name.
    let Some(clear_quran) = BUNDLED_TRANSLATIONS
        .iter()
        .find(|e| e.identifier == "clear-quran")
    else {
        panic!("missing clear-quran");
    };
    assert_eq!(clear_quran.name, "The Clear Quran");
    assert_eq!(clear_quran.english_name, "The Clear Quran");

    // M8-M5 (English): English pinned first, then alphabetical by display name ("sq" Albanian first!).
    let all_en = static_translation_language_codes();
    assert_eq!(all_en[0], "en");
    assert_eq!(
        all_en[1], "sq",
        "Albanian ('sq') must come right after English in EN display-name order"
    );
    assert_eq!(all_en[2], "am", "Amharic ('am') must follow Albanian");
    assert_eq!(all_en[3], "ar", "Arabic ('ar') must follow Amharic");
    assert_eq!(english_translation_language_display_name("sq"), "Albanian");
    assert_eq!(english_translation_language_display_name("ber"), "Ber");

    let sorted_subset_en =
        sort_translation_language_codes_for_picker(&["zh", "sq", "ar", "en", "de"]);
    // English pinned first, then Albanian (sq), Arabic (ar), Chinese (zh), German (de).
    assert_eq!(sorted_subset_en, vec!["en", "sq", "ar", "zh", "de"]);

    // M8-M5 (Arabic): Alef-normalized Arabic display-name collation pins "en" first then orders
    // الإندونيسية / الإسبانية / الألبانية / العربية / الفرنسية naturally.
    let ar_labels = |code: &str| -> String {
        match code {
            "en" => "الإنجليزية".to_owned(),
            "es" => "الإسبانية".to_owned(),
            "sq" => "الألبانية".to_owned(),
            "ar" => "العربية".to_owned(),
            "fr" => "الفرنسية".to_owned(),
            "ja" => "اليابانية".to_owned(),
            other => other.to_owned(),
        }
    };
    let sorted_subset_ar = sort_translation_language_codes_by_display_name(
        &["ja", "fr", "ar", "sq", "es", "en"],
        ar_labels,
    );
    // In Arabic alphabetical order:
    // en (pinned), es (الاسبان...), sq (الالبان...), ar (العرب...), fr (الفرن...), ja (الياب...)
    assert_eq!(sorted_subset_ar, vec!["en", "es", "sq", "ar", "fr", "ja"]);
}
