// @ai-generated
//! Storage, languages, themes, tafseer and reading aids.

use super::*;

// ── 1. IR-AND-002: Android `bayaan_data/`, `bundled_assets_dir`, Protected Caches & Orphan Sweep ──

#[test]
fn ir_and_002_storage_exclusions_protected_caches_and_orphan_sweep() -> TestResult {
    let root = make_temp_dir("ir_and_002")?;
    let docs = root.join("files");
    let caches = root.join("cache");
    let bayaan_data = docs.join("bayaan_data");
    let custom_assets = docs.join("extracted_apk_assets");
    std::fs::create_dir_all(&bayaan_data)?;
    std::fs::create_dir_all(&custom_assets)?;
    std::fs::create_dir_all(docs.join("downloads"))?;
    std::fs::create_dir_all(caches.join("downloads"))?;

    // Large read-only extracted APK assets that MUST NEVER be counted as Other or deleted.
    std::fs::write(bayaan_data.join("quran-search-v1.db"), vec![7u8; 4096])?;
    std::fs::write(bayaan_data.join("stale_inside_assets.part"), vec![1u8; 128])?;
    std::fs::write(custom_assets.join("mushaf.db"), vec![9u8; 2048])?;
    std::fs::write(custom_assets.join("never_sweep.part"), vec![2u8; 64])?;

    // User-clearable file + stale Android .part staging files.
    std::fs::write(docs.join("user_note_export.txt"), b"hello-user")?;
    std::fs::write(docs.join("001_mishary.mp3.part"), b"part1")?;
    std::fs::write(docs.join("downloads/trans.json.part"), b"part2")?;
    std::fs::write(caches.join("downloads/tafseer.json.part"), b"part3")?;
    std::fs::write(caches.join("clearable-image.jpg"), vec![3u8; 500])?;

    // All 6 protected cache directories (2 iOS + 4 Android IR-AND-002).
    let protected = [
        "com.apple.nsurlsessiond",
        "io.sentry",
        "sentry",
        "bayaan-car",
        "code_cache",
        "androidx.work",
    ];
    for dir_name in protected {
        let dir = caches.join(dir_name);
        std::fs::create_dir_all(&dir)?;
        std::fs::write(dir.join("keep.dat"), vec![5u8; 300])?;
    }

    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    assert_eq!(
        engine.storage_protected_cache_exclusions(),
        protected
            .iter()
            .map(|s| (*s).to_owned())
            .collect::<Vec<_>>()
    );

    // 1. Default `bundled_assets_dir: None` still excludes `<filesDir>/bayaan_data/`!
    let breakdown_default = engine.storage_usage_breakdown(FfiStoragePaths {
        documents_dir: docs.to_string_lossy().into_owned(),
        caches_dir: Some(caches.to_string_lossy().into_owned()),
        sqlite_dir: None,
        bundled_assets_dir: None,
    })?;
    // `other_bytes` includes `user_note_export.txt` (10) + `001_mishary.mp3.part` (5)
    // + `downloads/trans.json.part` (5) + `extracted_apk_assets` (2048 + 64), NEVER `bayaan_data` (4096 + 128)!
    assert_eq!(breakdown_default.other_bytes, 10 + 5 + 5 + 2048 + 64);
    // `caches_bytes` includes ONLY `clearable-image.jpg` (500) + `downloads/tafseer.json.part` (5);
    // all 6 protected cache dirs contribute 0 bytes!
    assert_eq!(breakdown_default.caches_bytes, 505);

    // 2. Explicit `bundled_assets_dir` ALSO contributes 0 bytes to `other_bytes`!
    let breakdown_explicit = engine.storage_usage_breakdown(FfiStoragePaths {
        documents_dir: docs.to_string_lossy().into_owned(),
        caches_dir: Some(caches.to_string_lossy().into_owned()),
        sqlite_dir: None,
        bundled_assets_dir: Some(custom_assets.to_string_lossy().into_owned()),
    })?;
    assert_eq!(breakdown_explicit.other_bytes, 10 + 5 + 5);
    assert_eq!(breakdown_explicit.caches_bytes, 505);

    // 3. Orphan sweep sweeps Android `.part` files in `documents_dir/`, `documents_dir/downloads/`,
    // and `caches_dir/downloads/` WITHOUT touching `bayaan_data/`, `custom_assets/`, or protected dirs.
    let sweep = engine.download_plan_orphan_sweep_with_bundled_assets(
        docs.to_string_lossy().into_owned(),
        Some(caches.to_string_lossy().into_owned()),
        Some(custom_assets.to_string_lossy().into_owned()),
    )?;
    assert_eq!(sweep.protected_cache_entries.len(), 6);
    assert!(
        sweep
            .paths_to_delete
            .iter()
            .any(|p| p.ends_with("001_mishary.mp3.part"))
    );
    assert!(
        sweep
            .paths_to_delete
            .iter()
            .any(|p| p.ends_with("trans.json.part"))
    );
    assert!(
        sweep
            .paths_to_delete
            .iter()
            .any(|p| p.ends_with("tafseer.json.part"))
    );
    assert!(
        !sweep
            .paths_to_delete
            .iter()
            .any(|p| p.contains("bayaan_data"))
    );
    assert!(
        !sweep
            .paths_to_delete
            .iter()
            .any(|p| p.contains("extracted_apk_assets"))
    );
    for dir_name in protected {
        assert!(!sweep.paths_to_delete.iter().any(|p| p.contains(dir_name)));
    }

    // 4. Resilient cache clear deletes clearable entries & preserves all 6 protected dirs!
    let report = engine.clear_cache_directory_resilient(
        caches.to_string_lossy().into_owned(),
        Some(custom_assets.to_string_lossy().into_owned()),
    );
    assert!(report.errors.is_empty());
    assert_eq!(report.reclaimed_bytes, 505);
    assert!(!caches.join("clearable-image.jpg").exists());
    for dir_name in protected {
        assert!(caches.join(dir_name).join("keep.dat").is_file());
    }

    // 5. Storage categories (5), player cache keys (5 including native session key), localized byte formatting.
    assert_eq!(engine.storage_categories().len(), 5);
    let clear_keys = engine.storage_clear_player_cache_keys();
    assert_eq!(clear_keys.len(), 5);
    assert!(
        clear_keys
            .iter()
            .any(|k| k == "bayaan.mainPlayerSession.v1"),
        "clear cache keys must include live native player session key"
    );
    let formatted_en = engine.format_storage_bytes(1_572_864, Some(LanguageCode::En));
    assert_eq!(formatted_en.value, "1.5");
    assert_eq!(formatted_en.unit_i18n_key, "content:units.mb");
    let formatted_ar = engine.format_storage_bytes(1_572_864, Some(LanguageCode::Ar));
    assert_ne!(formatted_ar.value, "1.5");

    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}

// ── 2. M8 i18n, Content Catalogs, Reading Themes, Credits, Changelog, WhatsNew & Settings ──

#[test]
fn m8_i18n_catalogs_themes_credits_changelog_whats_new_and_settings() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;

    // i18n parity across all 8 namespaces (1,741 base / 1,786 en / 1,966 ar).
    let parity = engine.audit_bundled_en_ar_parity()?;
    assert_eq!(parity.len(), 8);
    let total_base: u32 = parity.iter().map(|r| r.base_key_count).sum();
    let total_en: u32 = parity.iter().map(|r| r.en_key_count).sum();
    let total_ar: u32 = parity.iter().map(|r| r.ar_key_count).sum();
    assert_eq!(total_base, 1_812);
    assert_eq!(total_en, 1_863);
    assert_eq!(total_ar, 2_067);
    assert!(parity.iter().all(|r| r.is_clean));

    // Locale switch & digit preservation.
    assert!(!engine.is_current_language_rtl());
    assert_eq!(
        engine.shipped_ios_languages(),
        vec![LanguageCode::En, LanguageCode::Ar]
    );
    engine.set_language(LanguageCode::Ar);
    assert!(engine.is_current_language_rtl());
    assert!(engine.is_language_rtl(LanguageCode::Ar));
    let with_latin = engine.translate_with_localized(
        "settings:credits.items.contributors".to_owned(),
        vec![FfiTranslationParam {
            key: "appName".to_owned(),
            value: "Bayaan 4.0".to_owned(),
        }],
        false,
    );
    assert!(with_latin.contains("4.0"));
    let with_ar_digits = engine.translate_with_localized(
        "settings:credits.items.contributors".to_owned(),
        vec![FfiTranslationParam {
            key: "appName".to_owned(),
            value: "Bayaan 4.0".to_owned(),
        }],
        true,
    );
    assert!(!with_ar_digits.contains("4.0"));
    engine.set_language(LanguageCode::En);

    let pref = engine.resolve_language_preference(
        Some("system".to_owned()),
        vec!["ar-SA".to_owned(), "en-US".to_owned()],
        true,
    );
    assert_eq!(pref.resolved_language, LanguageCode::Ar);
    assert!(pref.is_rtl);
    assert!(!pref.default_show_english_reading_aids);
    assert!(engine.language_change_requires_restart(
        LanguageCode::En,
        false,
        "ar".to_owned(),
        vec!["en-US".to_owned()],
        true
    ));
    assert_eq!(engine.latin_letter_spacing(LanguageCode::Ar, 0.5), 0.0);
    assert_eq!(engine.latin_letter_spacing(LanguageCode::En, 0.5), 0.5);

    // 117 remote + 2 bundled translations (48 picker languages) & 20 static tafaseer (6 languages).
    let translations = engine.list_translation_catalog(Some(LanguageCode::En))?;
    assert_eq!(translations.len(), 119);
    assert!(!engine.is_translation_deletable("saheeh".to_owned()));
    assert!(!engine.is_translation_deletable("clear-quran".to_owned()));
    assert!(engine.is_translation_deletable("en.pickthall".to_owned()));
    assert_eq!(
        engine.resolve_translation_fallback_after_delete(
            "en.pickthall".to_owned(),
            "en.pickthall".to_owned()
        ),
        "clear-quran"
    );
    let picker_langs = engine.translation_language_codes_for_picker(None);
    assert_eq!(picker_langs.len(), 48);
    assert_eq!(picker_langs.first().map(String::as_str), Some("en"));

    let tafaseer = engine.list_tafseer_catalog(Some(LanguageCode::En))?;
    assert_eq!(tafaseer.len(), 20);
    let ibn_kathir = engine.bundled_ibn_kathir_meta();
    assert_eq!(ibn_kathir.identifier, "169");
    assert_eq!(ibn_kathir.compact_group_count, 1_895);
    assert_eq!(ibn_kathir.compact_bytes, 11_134_698);
    assert!(engine.default_translations_tab_is_tafseer(LanguageCode::Ar));
    assert!(!engine.default_translations_tab_is_tafseer(LanguageCode::En));
    assert_eq!(engine.tafseer_static_languages().len(), 6);
    assert_eq!(
        engine.direction_for_content_language("ar".to_owned()),
        TextDirection::Rtl
    );

    // 14 Reading Themes (7 Light + 7 Dark).
    assert_eq!(engine.reading_theme_definitions().len(), 14);
    assert_eq!(
        engine.paired_reading_theme_id("default".to_owned()),
        Some("dark-default".to_owned())
    );
    let switched = engine.switch_reading_theme_mode("sand".to_owned(), ReadingThemeMode::Dark);
    assert_eq!(switched.mode, ReadingThemeMode::Dark);
    assert!(engine.needs_dark_chip_subtle_border(0xFF0A_0A0A));
    assert!(!engine.needs_dark_chip_subtle_border(0xFFFF_FFFF));
    assert!(
        engine
            .reading_theme_english_label("default".to_owned())
            .is_some()
    );

    // 6 External Links, 6 Credits sections / 26 items, 5 Changelog releases, 21 WhatsNew pages.
    let links = engine.settings_external_links();
    assert_eq!(links.len(), 6);
    let rate_ios = engine
        .settings_resolve_external_link_urls(FfiExternalLinkKind::RateApp, FfiTargetPlatform::Ios);
    assert!(rate_ios.marks_as_rated_before_open);
    assert!(rate_ios.primary_url.contains("6648769980"));
    assert!(engine.settings_can_open_app_store_for_review(
        FfiTargetPlatform::Ios,
        Some("6648769980".to_owned())
    ));

    let credits = engine.settings_credits_sections();
    assert_eq!(credits.len(), 6);
    let total_credit_items: usize = credits.iter().map(|s| s.items.len()).sum();
    assert_eq!(total_credit_items, 26);

    let releases = engine.settings_changelog_releases()?;
    assert_eq!(releases.len(), 5);
    assert_eq!(releases[0].version, "2.3");
    assert_eq!(releases[4].version, "1.3");
    assert_eq!(engine.settings_latest_changelog_release()?.version, "2.3");
    assert_eq!(
        engine
            .settings_missed_changelog_releases(Some("2.1".to_owned()), "2.3".to_owned())?
            .len(),
        2
    );
    assert_eq!(engine.settings_changelog_display_sections().len(), 3);

    assert_eq!(engine.settings_whats_new_all_pages().len(), 21);
    assert_eq!(engine.settings_whats_new_filter_pages(None).len(), 14);
    assert_eq!(
        engine
            .settings_whats_new_filter_pages(Some("2.2".to_owned()))
            .len(),
        7
    );
    assert!(matches!(
        engine.settings_evaluate_whats_new_launch(Some("2.3.0".to_owned()), "2.3.1".to_owned()),
        FfiWhatsNewLaunchDecision::SilentMarkSeen
    ));
    assert!(matches!(
        engine.settings_evaluate_whats_new_launch(Some("2.3".to_owned()), "2.3".to_owned()),
        FfiWhatsNewLaunchDecision::DoNotShow
    ));
    let fresh = engine.settings_evaluate_whats_new_for_current_user("2.3".to_owned())?;
    assert!(matches!(
        fresh,
        FfiWhatsNewLaunchDecision::ShowModal { ref pages } if pages.len() == 14
    ));
    engine.whats_new_mark_seen("2.3".to_owned())?;
    assert!(matches!(
        engine.settings_evaluate_whats_new_for_current_user("2.3".to_owned())?,
        FfiWhatsNewLaunchDecision::DoNotShow
    ));

    // Privacy/Analytics fail-closed & lifecycle + About metadata & Split-View nav.
    let pre_hydrate = engine.settings_evaluate_analytics_policy(true, false, true, true);
    assert!(!pre_hydrate.is_consent_granted);
    assert!(!pre_hydrate.can_capture_posthog);
    assert!(!pre_hydrate.is_sentry_enabled);
    let post_hydrate = engine.settings_evaluate_analytics_policy(true, true, true, true);
    assert!(post_hydrate.is_consent_granted);
    assert!(post_hydrate.can_capture_posthog);
    assert!(post_hydrate.is_sentry_enabled);
    assert_eq!(
        engine.settings_sentry_release_tag(
            "com.bayaan.app".to_owned(),
            "2.3.0".to_owned(),
            "700".to_owned()
        ),
        "com.bayaan.app@2.3.0+700"
    );
    let step = engine.settings_analytics_lifecycle_transition(true, FfiAppLifecycleState::Active);
    assert!(!step.now_backgrounded);
    assert_eq!(
        step.emitted_event,
        Some(FfiAnalyticsLifecycleEvent::AppOpened)
    );

    let about = engine.settings_about_metadata();
    assert_eq!(about.feature_keys.len(), 7);
    assert_eq!(about.coming_soon_keys.len(), 5);
    assert_eq!(about.subpage_routes.len(), 10);
    assert_eq!(about.split_min_width, 900);
    assert!(engine.settings_is_split_view_active(true, 1024));
    assert!(!engine.settings_is_split_view_active(false, 1024));
    assert_eq!(
        engine.settings_selected_route("reading-theme".to_owned()),
        "mushaf-settings"
    );
    assert_eq!(
        engine.settings_plan_split_nav("storage".to_owned(), "index".to_owned()),
        FfiSettingsSplitNavAction::Push {
            route_name: "storage".to_owned()
        }
    );

    Ok(())
}

// ── 5. Round 2 End-to-End FFI Remediation Regressions (M8 & M9) ───────────────

#[test]
fn round2_m8_ffi_tafseer_pages_ibn_kathir_storage_picker_reading_aids_and_telemetry() -> TestResult
{
    let root = make_temp_dir("round2_m8")?;
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(root.join("user.db").to_string_lossy().into_owned()),
        initial_language: LanguageCode::En,
        ..BayaanEngineConfig::default()
    })?;

    // M8-B1: Multi-page Tafseer chapter import retains ALL pages + cross-page groups.
    let p1 = r#"{"tafsirs":[{"verse_key":"2:1","text":"<p>Page one verse 1</p>"},{"verse_key":"2:2","text":"<p>Page one group leader</p>"}],"pagination":{"next_page":2}}"#;
    let p2 = r#"{"tafsirs":[{"verse_key":"2:3","text":""},{"verse_key":"2:4","text":"<p>Page two verse 4</p>"}],"pagination":{"next_page":null}}"#;
    assert_eq!(engine.tafseer_chapter_next_page(p1.to_owned())?, Some(2));
    assert_eq!(engine.tafseer_chapter_next_page(p2.to_owned())?, None);
    let written = engine.import_tafseer_chapter_pages_json(
        "169".to_owned(),
        2,
        vec![p1.to_owned(), p2.to_owned()],
    )?;
    assert_eq!(written, 4);
    let v1 = engine.get_verse_tafaseer(2, 1, vec!["169".to_owned()])?;
    assert_eq!(v1.len(), 1);
    assert!(v1[0].plain_text.contains("Page one verse 1"));
    let v3 = engine.get_verse_tafaseer(2, 3, vec!["169".to_owned()])?;
    assert_eq!(v3.len(), 1);
    assert_eq!(v3[0].from_ayah, 2);
    assert_eq!(v3[0].to_ayah, 3);
    assert!(v3[0].plain_text.contains("Page one group leader"));
    let v4 = engine.get_verse_tafaseer(2, 4, vec!["169".to_owned()])?;
    assert_eq!(v4.len(), 1);
    assert!(v4[0].plain_text.contains("Page two verse 4"));

    // M8-M2: Deleting bundled Ibn Kathir ("169") transitions catalog install_state to Available.
    // @ai-start
    // An edition counts as installed once all 114 surahs are saved.
    for surah in (1..=114u16).filter(|s| *s != 2) {
        engine.import_tafseer_chapter_json(
            "169".to_owned(),
            surah,
            r#"{"tafsirs":[]}"#.to_owned(),
        )?;
    }
    // @ai-end
    let before_del = engine.list_tafseer_catalog(Some(LanguageCode::En))?;
    let ik_before = before_del
        .iter()
        .find(|e| e.identifier == "169")
        .ok_or("missing 169 before delete")?;
    assert_eq!(ik_before.install_state, FfiEditionInstallState::Bundled);
    assert!(engine.delete_downloaded_tafseer("169".to_owned())?);
    let after_del = engine.list_tafseer_catalog(Some(LanguageCode::En))?;
    let ik_after = after_del
        .iter()
        .find(|e| e.identifier == "169")
        .ok_or("missing 169 after delete")?;
    assert_eq!(ik_after.install_state, FfiEditionInstallState::Available);

    // M8-08: Bundled "clear-quran" has single-line english_name == name == "The Clear Quran".
    let tr_cat = engine.list_translation_catalog(Some(LanguageCode::En))?;
    let cq = tr_cat
        .iter()
        .find(|e| e.identifier == "clear-quran")
        .ok_or("missing clear-quran")?;
    assert_eq!(cq.name, "The Clear Quran");
    assert_eq!(cq.english_name, "The Clear Quran");

    // M8-M5: Language picker sorts by localized display name in EN and AR ("en" pinned first).
    let en_langs = engine.translation_language_codes_for_picker(None);
    assert_eq!(en_langs.len(), 48);
    assert_eq!(en_langs[0], "en");
    assert_eq!(en_langs[1], "sq"); // Albanian
    assert_eq!(
        engine.translation_language_display_name("sq".to_owned(), Some(LanguageCode::En)),
        "Albanian"
    );
    assert_eq!(
        engine.translation_language_display_name("sq".to_owned(), Some(LanguageCode::Ar)),
        "الألبانية"
    );
    let ar_subset = engine.translation_language_codes_for_picker_in_language(
        Some(vec![
            "ja".to_owned(),
            "fr".to_owned(),
            "ar".to_owned(),
            "sq".to_owned(),
            "es".to_owned(),
            "en".to_owned(),
        ]),
        LanguageCode::Ar,
    );
    assert_eq!(ar_subset, vec!["en", "es", "sq", "ar", "fr", "ja"]);

    // M8-M1: Storage usage summary excludes QCF from downloads_bytes & scans recitation + tilawa-models.
    let docs = root.join("docs");
    let caches = root.join("caches");
    std::fs::create_dir_all(docs.join("qcf-fonts"))?;
    std::fs::create_dir_all(docs.join("recitation"))?;
    std::fs::create_dir_all(docs.join("tilawa-models"))?;
    std::fs::create_dir_all(&caches)?;
    std::fs::write(docs.join("001_mishary_hafs.mp3"), vec![1u8; 4_000])?;
    std::fs::write(docs.join("qcf-fonts/p1-v4.ttf"), vec![2u8; 10_000])?;
    std::fs::write(docs.join("recitation/m1.onnx"), vec![3u8; 2_500])?;
    std::fs::write(docs.join("tilawa-models/m0.onnx"), vec![4u8; 1_500])?;
    let summary = engine.storage_usage_summary_for_device(
        FfiStoragePaths {
            documents_dir: docs.to_string_lossy().into_owned(),
            caches_dir: Some(caches.to_string_lossy().into_owned()),
            sqlite_dir: None,
            bundled_assets_dir: None,
        },
        100_000,
        50_000,
    );
    assert_eq!(summary.disk.surah_audio_bytes, 4_000);
    assert_eq!(summary.disk.qcf_fonts_bytes, 10_000);
    assert_eq!(summary.disk.tilawa_models_bytes, 4_000);
    assert_eq!(summary.usage.downloads_bytes, 4_000);
    assert_eq!(summary.tilawa_models_subdir, "recitation");
    assert_eq!(summary.legacy_tilawa_models_subdir, "tilawa-models");

    // M8-B3 & M9-M5: Persisted Mushaf settings & per-language readingAidsByLanguage.{en,ar}.
    let default_settings = engine.get_app_settings()?;
    assert_eq!(default_settings.appearance_mode, "system");
    assert_eq!(default_settings.page_design, "book");
    assert_eq!(default_settings.arabic_text_weight, "normal");
    assert!(!default_settings.show_themes);
    assert!(!default_settings.show_wbw);
    assert_eq!(default_settings.view_mode, "mushaf");
    assert_eq!(default_settings.scroll_direction, "horizontal");
    assert!(!default_settings.last_screen_was_mushaf);

    let updated = engine.update_app_settings(FfiAppSettingsPatch {
        appearance_mode: Some("dark".to_owned()),
        page_design: Some("fullscreen".to_owned()),
        arabic_text_weight: Some("bold".to_owned()),
        show_themes: Some(true),
        show_wbw: Some(true),
        view_mode: Some("list".to_owned()),
        scroll_direction: Some("vertical".to_owned()),
        last_screen_was_mushaf: Some(true),
        ..FfiAppSettingsPatch::default()
    })?;
    assert_eq!(updated.appearance_mode, "dark");
    assert_eq!(updated.page_design, "fullscreen");
    assert_eq!(updated.arabic_text_weight, "bold");
    assert!(updated.show_themes);
    assert!(updated.show_wbw);
    assert_eq!(updated.view_mode, "list");
    assert_eq!(updated.scroll_direction, "vertical");
    assert!(updated.last_screen_was_mushaf);
    assert_eq!(engine.get_app_settings()?, updated);

    let en_aids_default = engine.get_reading_aids_for_language(LanguageCode::En)?;
    assert!(en_aids_default.show_translation);
    assert!(!en_aids_default.show_transliteration);
    assert!(en_aids_default.wbw_show_translation);
    assert!(!en_aids_default.wbw_show_transliteration);

    let ar_aids_default = engine.get_reading_aids_for_language(LanguageCode::Ar)?;
    assert!(!ar_aids_default.show_translation);
    assert!(!ar_aids_default.show_transliteration);
    assert!(!ar_aids_default.wbw_show_translation);
    assert!(!ar_aids_default.wbw_show_transliteration);

    // Turning on show_translation in Arabic must NOT alter English, and vice versa.
    let ar_aids_next = engine.update_reading_aids_for_language(
        LanguageCode::Ar,
        FfiReadingAidsPatch {
            show_translation: Some(true),
            ..FfiReadingAidsPatch::default()
        },
    )?;
    assert!(ar_aids_next.show_translation);
    assert!(!ar_aids_next.wbw_show_translation);
    let en_aids_after = engine.update_reading_aids_for_language(
        LanguageCode::En,
        FfiReadingAidsPatch {
            wbw_show_translation: Some(false),
            ..FfiReadingAidsPatch::default()
        },
    )?;
    assert!(en_aids_after.show_translation);
    assert!(!en_aids_after.wbw_show_translation);
    assert!(
        engine
            .get_reading_aids_for_language(LanguageCode::Ar)?
            .show_translation
    );

    // M8-M4: Reading theme preview content (Surah 114 Basmala + 6 verses).
    let preview = engine.reading_theme_preview_content(RewayahId::Hafs);
    assert_eq!(preview.surah_number, 114);
    assert_eq!(preview.verses.len(), 6);
    assert!(!preview.basmala.is_empty());
    assert!(!preview.joined_verses_text.is_empty());

    // M8-B2: Telemetry config & headless background mount lifecycle gating.
    let telemetry = engine.settings_telemetry_config();
    assert_eq!(telemetry.posthog_host, "https://us.i.posthog.com");
    assert_eq!(telemetry.posthog_flush_at, 20);
    assert_eq!(telemetry.posthog_flush_interval_ms, 30_000);
    assert_eq!(telemetry.error_boundary_max_session_retries, 2);
    let bg_mount = engine.settings_analytics_lifecycle_on_mount(FfiAppLifecycleState::Background);
    assert!(bg_mount.now_backgrounded);
    assert_eq!(bg_mount.emitted_event, None);
    let fg_after_bg = engine.settings_analytics_lifecycle_transition(
        bg_mount.now_backgrounded,
        FfiAppLifecycleState::Active,
    );
    assert!(!fg_after_bg.now_backgrounded);
    assert_eq!(
        fg_after_bg.emitted_event,
        Some(FfiAnalyticsLifecycleEvent::AppOpened)
    );

    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}
