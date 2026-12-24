//! End-to-end Rust FFI integration tests for Milestones 8 & 9 and Android IRs
//! (`IR-AND-002` & `IR-AND-003`) exercising `BayaanEngine` across all UniFFI methods.

#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

use std::error::Error;
use std::path::PathBuf;

use bayaan_ffi::{
    BayaanEngine, BayaanEngineConfig, FfiAdhkarItemSpec, FfiAnalyticsLifecycleEvent,
    FfiAppLifecycleState, FfiAppSettingsPatch, FfiCarCompletionStatus, FfiCarTabKind,
    FfiDeepLinkPatternKind, FfiDeepLinkRoute, FfiEditionInstallState, FfiExternalLinkKind,
    FfiListeningHistoryEntry, FfiLocalTimeContext, FfiPrimaryTabId, FfiReadingAidsPatch,
    FfiReadingProgress, FfiSettingsSplitNavAction, FfiSheetClassification, FfiStoragePaths,
    FfiTargetPlatform, FfiTranslationParam, FfiWhatsNewLaunchDecision, FfiWidgetAdhkarPeriodKind,
    FfiWidgetAdhkarSessionAction, FfiWidgetBayaanNowMode, FfiWidgetKind, FfiWidgetSnapshotOptions,
    FfiWidgetThemeMode,
};
use bayaan_models::{
    AudioSourceKind, AudioTrack, LanguageCode, ReadingThemeMode, RewayahId, TextDirection, VerseKey,
};

type TestResult = Result<(), Box<dyn Error>>;

fn make_temp_dir(tag: &str) -> Result<PathBuf, Box<dyn Error>> {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    let dir = std::env::temp_dir().join(format!(
        "bayaan_ffi_m8_m9_{tag}_{}_{nanos}",
        std::process::id()
    ));
    std::fs::create_dir_all(&dir)?;
    Ok(dir)
}

fn friday_time() -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_426_000_000,
        local_ymd: "2026-12-11".to_owned(),
        local_hour: 14,
        local_weekday: 6, // Friday
        tz_offset_minutes: 0,
    }
}

fn bedtime_time() -> FfiLocalTimeContext {
    FfiLocalTimeContext {
        now_unix_ms: 1_797_116_400_000,
        local_ymd: "2026-12-07".to_owned(),
        local_hour: 22,
        local_weekday: 2, // Monday night
        tz_offset_minutes: 0,
    }
}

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
    assert_eq!(total_base, 1_741);
    assert_eq!(total_en, 1_786);
    assert_eq!(total_ar, 1_966);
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
        "saheeh"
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

// ── 3. M9 Shell Contract (5 Tabs, 32 Sheets) & Canonical Deep-Link / Widget Command Router ──

#[test]
fn m9_shell_contract_and_canonical_deep_link_router() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;

    let tabs = engine.shell_primary_tabs();
    assert_eq!(tabs.len(), 5);
    assert_eq!(
        tabs.iter().map(|t| t.id).collect::<Vec<_>>(),
        vec![
            FfiPrimaryTabId::Home,
            FfiPrimaryTabId::Surahs,
            FfiPrimaryTabId::Search,
            FfiPrimaryTabId::Collection,
            FfiPrimaryTabId::Settings,
        ]
    );
    assert!(!engine.shell_hifz_tab_enabled());
    assert!(engine.shell_is_forbidden_route("bayaan://hifz".to_owned()));
    assert!(engine.shell_is_forbidden_route("/(tabs)/khatmah".to_owned()));
    assert!(!engine.shell_is_forbidden_route("bayaan://mushaf/42".to_owned()));

    let sheets = engine.shell_registered_sheets();
    assert_eq!(sheets.len(), 32);
    assert!(matches!(
        engine.shell_classify_sheet_id("verse-actions".to_owned()),
        FfiSheetClassification::Registered { .. }
    ));
    assert_eq!(
        engine.shell_classify_sheet_id("word-detail".to_owned()),
        FfiSheetClassification::Retired {
            replacement_wire_id: "verse-actions".to_owned()
        }
    );

    // Cold vs Warm native-intent rewrite (`app/+native-intent.tsx`).
    let cold_mushaf =
        engine.parse_deep_link_with_context("bayaan://mushaf?page=42".to_owned(), true)?;
    assert_eq!(cold_mushaf.pattern, FfiDeepLinkPatternKind::MushafQuery);
    let warm_mushaf =
        engine.parse_deep_link_with_context("bayaan://mushaf?page=42".to_owned(), false)?;
    assert_eq!(warm_mushaf.pattern, FfiDeepLinkPatternKind::MushafPage);
    assert!(warm_mushaf.reuses_single_mushaf_instance);

    // Universal Link & ShareExtension handoff.
    let ulink =
        engine.parse_deep_link("https://app.thebayaan.com/quran/2/255?rewayah=warsh".to_owned())?;
    assert_eq!(ulink.pattern, FfiDeepLinkPatternKind::QuranVerse);
    assert!(matches!(
        ulink.route,
        FfiDeepLinkRoute::QuranVerse {
            surah: 2,
            ayah: 255,
            ..
        }
    ));
    let roundtrip = engine.build_universal_link_url(ulink.route.clone());
    assert!(
        roundtrip
            .as_deref()
            .is_some_and(|u| u.contains("/quran/2/255"))
    );

    let share =
        engine.parse_deep_link("bayaan://dataUrl=bayaanShareKey?nonce=abc-123#media".to_owned())?;
    assert_eq!(share.pattern, FfiDeepLinkPatternKind::ShareExtensionHandoff);

    // Widget command parsing & deterministic drain.
    let cmd =
        engine.parse_widget_command("bayaan://widget/playTrack?surah=18&ayah=10".to_owned())?;
    assert!(matches!(
        cmd,
        bayaan_ffi::FfiWidgetCommand::PlayTrack {
            surah_id: 18,
            ayah: Some(10),
            ..
        }
    ));
    let queue_json = r#"[
        {"command":{"type":"setPlayback","playing":true},"enqueuedAt":1000},
        {"command":{"type":"setPlayback","playing":false},"enqueuedAt":95000},
        {"command":{"type":"setPlayback","playing":true},"enqueuedAt":96000}
    ]"#;
    let plan = engine.plan_widget_command_drain(queue_json.to_owned(), 100_000, Some(60_000));
    assert_eq!(plan.stale_dropped, 1);
    assert_eq!(plan.handled_through_ms, 96_000);
    assert_eq!(plan.commands.len(), 1);

    Ok(())
}

// ── 4. IR-AND-003: Complete 14 iOS / 12 Android Glance Widgets, Tasbeeh & CarPlay / Android Auto ──

#[test]
fn ir_and_003_widget_snapshot_tasbeeh_and_car_snapshot_full_coverage() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;

    // Load 265 synthetic reciters so we prove the strict 250-reciter Car cap & favorites-first order!
    let mut reciters_json_entries = Vec::with_capacity(265);
    for idx in 1..=265u32 {
        reciters_json_entries.push(format!(
            r#"{{"id":"rec-{idx:03}","name":"Reciter {idx:03}","slug":"reciter-{idx:03}","image_url":"https://cdn.thebayaan.com/reciters/{idx}.jpg","rewayat":[{{"id":"rw-{idx:03}","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/{idx}/","surah_total":114,"surah_list":[1,18,36,67]}}]}}"#
        ));
    }
    let reciters_json = format!("[{}]", reciters_json_entries.join(","));
    let loaded = engine.load_reciters_json(reciters_json)?;
    assert_eq!(loaded, 265);

    // Favorite reciter #265 so it MUST be promoted to index 0 ahead of the 250 cap!
    let fri = friday_time();
    engine.toggle_favorite_reciter(
        "rec-265".to_owned(),
        Some("rw-265".to_owned()),
        fri.now_unix_ms,
    )?;

    // Record 8 listening history entries (verify Car search recents cap at 6) + 1 download.
    for s in 1..=8u16 {
        engine.record_listening_history(
            FfiListeningHistoryEntry {
                id: format!("hist-{s}"),
                reciter_id: format!("rec-{s:03}"),
                rewayat_id: Some(format!("rw-{s:03}")),
                surah_number: Some(s),
                position_ms: 45_000,
                duration_ms: 90_000,
                is_user_upload: false,
                user_recitation_id: None,
                title_override: None,
                artist_override: None,
                play_count: 1,
                updated_at_ms: fri.now_unix_ms + i64::from(s) * 1_000,
            },
            false,
        )?;
    }
    engine.upsert_downloaded_surah(bayaan_ffi::FfiDownloadedSurah {
        reciter_id: "rec-265".to_owned(),
        rewayat_id: "rw-265".to_owned(),
        surah_number: 18,
        local_path: "downloads/rec-265/018.mp3".to_owned(),
        file_size_bytes: 2_000_000,
        downloaded_at_ms: fri.now_unix_ms,
    })?;

    // 1. Verify `FfiWidgetSnapshot` covers ALL 14 iOS widgets, 12 Android Glance widgets, and 5 config activities!
    let widget = engine.build_widget_snapshot(bedtime_time())?;
    assert_eq!(widget.covered_ios_widgets.len(), 14);
    assert_eq!(widget.covered_android_glance_widgets.len(), 12);
    assert_eq!(widget.configurable_widgets.len(), 5);
    assert!(!widget.snapshot_json.is_empty());
    assert!(!widget.content_json.is_empty());
    assert!(!widget.catalog_json.is_empty());
    let bundle = widget
        .bundle
        .as_ref()
        .ok_or("expected populated widget bundle")?;
    assert_eq!(bundle.catalog.surah_defaults, vec![18, 36, 67, 56]);
    assert_eq!(bundle.catalog.sleep_minute_options, vec![15, 30, 45, 60]);
    assert!(bundle.situational.ayah_of_the_day.is_some());

    let widget_coverage = engine.widget_validate_snapshot_coverage(bedtime_time())?;
    assert!(widget_coverage.is_complete);
    assert!(widget_coverage.errors.is_empty());
    assert_eq!(widget_coverage.ios_widgets_covered.len(), 14);
    assert_eq!(widget_coverage.android_glance_widgets_covered.len(), 12);
    assert_eq!(widget_coverage.configurable_widgets_covered.len(), 5);
    assert_eq!(widget_coverage.ios_control_widgets_covered.len(), 2);
    assert_eq!(widget_coverage.ios_live_activities_covered.len(), 2);

    // Reload cascades & interactive Adhkar widget reducer.
    let cascade = engine.widget_expand_reload_cascades(vec![
        FfiWidgetKind::ContinueListening,
        FfiWidgetKind::AyahOfTheDay,
    ]);
    assert!(cascade.widgets.contains(&FfiWidgetKind::ListeningAccessory));
    assert!(
        cascade
            .widgets
            .contains(&FfiWidgetKind::VerseOfTheDayAccessory)
    );
    assert!(
        cascade
            .control_widgets
            .iter()
            .any(|c| c == "PlaybackControl")
    );

    let step = engine.widget_adhkar_session_reduce(
        None,
        FfiWidgetAdhkarSessionAction::Count,
        FfiWidgetAdhkarPeriodKind::Morning,
        "2026-12-11".to_owned(),
        vec![1],
        fri.now_unix_ms,
    );
    assert!(step.state.completed);
    assert!(step.completion.is_some());

    // 2. Verify `drain_pending_widget_tasbeeh` + detailed report (day filter + reset + increments).
    let pending_json = r#"[
        {"dhikrId":"91","count":5,"day":"2026-12-10","reset":false},
        {"dhikrId":"91","count":3,"day":"2026-12-11","reset":false},
        {"dhikrId":"91","count":0,"day":"2026-12-11","reset":true},
        {"dhikrId":"91","count":7,"day":"2026-12-11","reset":false}
    ]"#;
    let tasbeeh_report =
        engine.drain_pending_widget_tasbeeh_detailed(pending_json.to_owned(), fri.clone())?;
    assert_eq!(tasbeeh_report.stale_entries_dropped, 1);
    assert_eq!(tasbeeh_report.resets_applied, 1);
    assert_eq!(tasbeeh_report.applied_increments, 7);
    let summary = engine.get_adhkar_daily_summary(fri.clone())?;
    assert_eq!(summary.today_total_taps, 7);

    // 3. Verify `FfiCarSnapshot` covers ALL 4 Android Auto / CarPlay tabs, 250-reciter cap,
    // `surahArtworkBase`, 30 Juz groupings, download & completion state, 6 search recents, & voice aliases!
    let car = engine.car_build_snapshot(fri.clone())?;
    assert_eq!(
        car.tabs,
        vec![
            FfiCarTabKind::Home,
            FfiCarTabKind::Library,
            FfiCarTabKind::Reciters,
            FfiCarTabKind::Surahs,
        ]
    );
    assert_eq!(
        car.surah_artwork_base,
        "https://cdn.thebayaan.com/assets/car/surah/"
    );
    assert_eq!(car.reciters.len(), 250);
    assert_eq!(car.total_reciters_before_cap, 265);
    assert_eq!(car.reciters[0].id, "rec-265");
    assert!(car.reciters[0].is_favorite);
    assert_eq!(car.surahs.len(), 114);
    assert_eq!(car.juz_30_groups.len(), 30);
    assert_eq!(car.search_recents.len(), 6);
    assert!(
        car.downloaded_keys
            .contains(&"rec-265:rw-265:18".to_owned())
    );
    assert!(!car.snapshot_json.is_empty());

    // Confirm completion percentage & status propagated into Car Home items.
    let has_partial = car.home_sections.iter().any(|sec| {
        sec.items
            .iter()
            .any(|item| item.completion_status == FfiCarCompletionStatus::PartiallyPlayed)
    });
    assert!(has_partial);

    let voice = car
        .voice_search
        .as_ref()
        .ok_or("expected voice_search metadata")?;
    assert_eq!(voice.library_surah_count, 114);
    assert!(voice.list_aliases.contains_key("loved"));
    assert!(voice.list_aliases.contains_key("downloads"));
    assert!(voice.list_aliases.contains_key("uploads"));

    let car_coverage = engine.car_validate_snapshot_coverage(fri.clone())?;
    assert!(car_coverage.is_valid);
    assert!(car_coverage.errors.is_empty());
    assert_eq!(car_coverage.reciters_count, 250);
    assert_eq!(car_coverage.juz_30_count, 30);
    assert!(car_coverage.voice_aliases_present);

    // Car voice search, tab bar, playback rate cycle & artwork URL builder.
    let voice_hits =
        engine.car_voice_search(Some("Surah Al-Kahf".to_owned()), None, false, false, 5, fri)?;
    assert!(!voice_hits.is_empty());
    assert_eq!(
        engine.car_build_surah_artwork_url(None, 18),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png".to_owned())
    );
    assert_eq!(
        engine.car_build_surah_artwork_url_for_style(None, 18, true),
        Some("https://cdn.thebayaan.com/assets/car/surah/18-light.png".to_owned())
    );
    assert_eq!(
        engine.car_build_surah_artwork_url_for_style(None, 18, false),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png".to_owned())
    );
    assert_eq!(
        engine.car_download_key("rec-265".to_owned(), "rw-265".to_owned(), 18),
        "rec-265:rw-265:18"
    );
    assert!((engine.car_next_playback_rate(1.0) - 1.25).abs() < f64::EPSILON);
    let tab_bar = engine.car_resolve_tab_bar(true, 4);
    assert!(tab_bar.detached_search_tab_enabled);
    assert_eq!(tab_bar.titled_tabs.len(), 3);

    Ok(())
}

// @ai-start
/// A tapped system playlist row starts the exported queue at the row's index, so both must list the
/// same surahs.
#[test]
fn system_playlist_ids_match_the_car_rows() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    engine.load_reciters_json(
        r#"[{"id":"rec-1","name":"Partial Reciter","slug":"partial","image_url":null,"rewayat":[{"id":"rw-1","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/1/","surah_total":4,"surah_list":[36,55,67,78]}]}]"#
            .to_owned(),
    )?;
    let car = engine.car_build_snapshot(friday_time())?;
    let playlist = car
        .system_playlists
        .iter()
        .find(|p| p.id == "quick-listen")
        .ok_or("missing quick-listen")?;
    assert_eq!(playlist.surah_ids, [36, 55, 67, 78]);
    let rows = car
        .lists
        .iter()
        .find(|l| l.id == "system:quick-listen")
        .ok_or("missing quick-listen rows")?;
    let row_ids: Vec<&str> = rows.items.iter().map(|i| i.id.as_str()).collect();
    let expected: Vec<String> = playlist
        .surah_ids
        .iter()
        .map(|id| format!("sys:quick-listen:{id}"))
        .collect();
    assert_eq!(row_ids, expected);
    Ok(())
}
// @ai-end

// @ai-start
/// `data/systemPlaylists.ts` names the curated playlists in the app language and gives a row the
/// playlist's subtitle only, never its description.
#[test]
fn car_system_playlists_follow_the_app_language() -> TestResult {
    let engine = BayaanEngine::new(BayaanEngineConfig::default())?;
    engine.load_reciters_json(
        r#"[{"id":"rec-1","name":"Reciter","slug":"reciter","image_url":null,"rewayat":[{"id":"rw-1","name":"Hafs A'n Assem","style":"Murattal","server":"https://cdn.thebayaan.com/audio/1/","surah_total":114}]}]"#
            .to_owned(),
    )?;
    type Rows = Vec<(String, Option<String>)>;
    let rows = || -> Result<Rows, Box<dyn Error>> {
        let car = engine.car_build_snapshot(friday_time())?;
        let playlists = car
            .lists
            .iter()
            .find(|l| l.id == "playlists")
            .ok_or("missing playlists list")?;
        ["system:morning-reflections", "system:quick-listen"]
            .iter()
            .map(|id| {
                let row = playlists.items.iter().find(|i| i.id == *id);
                let row = row.ok_or("missing playlist row")?;
                Ok((row.title.clone(), row.subtitle.clone()))
            })
            .collect()
    };
    let title_in = |language: LanguageCode, key: &str| {
        engine.set_language(language);
        engine.translate(format!("content:systemPlaylists.{key}"))
    };

    for language in [LanguageCode::En, LanguageCode::Ar] {
        let morning = title_in(language, "morningReflections.title");
        let quick = title_in(language, "quickListen.title");
        let minutes = title_in(language, "quickListen.subtitle");
        assert_eq!(rows()?, [(morning, None), (quick, Some(minutes))]);
    }

    // English requests still find the Arabic rows.
    let hits = engine.car_voice_search(
        Some("Morning Reflections".to_owned()),
        None,
        true,
        false,
        5,
        friday_time(),
    )?;
    assert_eq!(
        hits.first().map(|h| h.title.clone()),
        Some(title_in(LanguageCode::Ar, "morningReflections.title"))
    );
    Ok(())
}
// @ai-end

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

#[test]
fn round2_m9_ffi_widget_snapshot_channel_gating_theme_opening_text_artwork_and_ipc() -> TestResult {
    let root = make_temp_dir("round2_m9_widget")?;
    let engine = BayaanEngine::new(BayaanEngineConfig {
        user_db_path: Some(root.join("user.db").to_string_lossy().into_owned()),
        initial_language: LanguageCode::En,
        ..BayaanEngineConfig::default()
    })?;

    // Persist dark appearance mode and last-read progress.
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        appearance_mode: Some("dark".to_owned()),
        ..FfiAppSettingsPatch::default()
    })?;
    engine.save_reading_progress(FfiReadingProgress {
        id: "default".to_owned(),
        last_page: 293,
        last_verse_key: Some(VerseKey::new(18, 1)?),
        rewayah: RewayahId::Hafs,
        scroll_offset: 0.0,
        pages_read: vec![1, 2, 293],
        khatm_count: 0,
        updated_at_ms: 1_797_426_000_000,
    })?;

    // Load a Quran track onto Main queue, then start Adhkar playback and mark it ready/playing:
    // Quran `now_playing.is_playing` MUST stay false while `adhkar.is_playing` is true (`M9-M2`)!
    let _ = engine.audio_load_queue(
        AudioSourceKind::Main,
        vec![AudioTrack {
            id: "quran-18".to_owned(),
            title: "Al-Kahf".to_owned(),
            artist: "Mishary Alafasi".to_owned(),
            subtitle: "Hafs".to_owned(),
            url: "https://cdn.thebayaan.com/018.mp3".to_owned(),
            local_path: None,
            artwork_url: None,
            surah: Some(18),
            ayah: None,
            reciter_id: Some("rec-mishary".to_owned()),
            rewayah_id: Some("rw-hafs".to_owned()),
            source: AudioSourceKind::Main,
            duration_ms: Some(1_200_000),
        }],
        0,
        false,
    )?;
    let _ = engine.audio_start_adhkar_session(
        "morning-adhkar".to_owned(),
        "Morning Adhkar".to_owned(),
        vec![FfiAdhkarItemSpec {
            track: AudioTrack {
                id: "morning-1".to_owned(),
                title: "Ayat al-Kursi".to_owned(),
                artist: "Adhkar".to_owned(),
                subtitle: String::new(),
                url: "file:///adhkar/morning-1.mp3".to_owned(),
                local_path: Some("/adhkar/morning-1.mp3".to_owned()),
                artwork_url: None,
                surah: None,
                ayah: None,
                reciter_id: None,
                rewayah_id: None,
                source: AudioSourceKind::Adhkar,
                duration_ms: Some(15_000),
            },
            repeat_count: 1,
        }],
        0,
        true,
    )?;
    let _ = engine.audio_on_track_ready(AudioSourceKind::Adhkar, 15_000)?;

    let fri = friday_time();
    let snap = engine.build_widget_snapshot_with_options(
        fri.clone(),
        FfiWidgetSnapshotOptions {
            cached_surah_artwork_ids: vec![1, 18, 36],
            cached_reciter_artwork_ids: vec!["rec-mishary".to_owned()],
            configured_play_surah_control_id: Some(18),
            adhkar_feature_enabled: Some(true),
            bedtime_feature_enabled: Some(false),
            last_read_opening_text_override: Some("ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ".to_owned()),
        },
    )?;

    let bundle = snap.bundle.as_ref().ok_or("missing widget bundle")?;
    assert_eq!(bundle.snapshot.theme, FfiWidgetThemeMode::Dark);
    assert!(
        bundle
            .snapshot
            .adhkar
            .as_ref()
            .is_some_and(|a| a.is_playing),
        "adhkar playback must be reported as playing"
    );
    let np = bundle
        .snapshot
        .now_playing
        .as_ref()
        .ok_or("expected paused Quran track in now_playing")?;
    assert!(
        !np.is_playing,
        "Quran now_playing.is_playing must NEVER be true while Adhkar audio is playing"
    );
    assert_eq!(
        np.track.artwork_file.as_deref(),
        Some("surah-18.jpg"),
        "cached_surah_artwork_ids must populate track.artwork_file in snapshot.json"
    );
    let last_read = bundle
        .snapshot
        .last_read
        .as_ref()
        .ok_or("expected last_read")?;
    assert_eq!(last_read.page, 293);
    assert_eq!(last_read.surah_id, 18);
    assert_eq!(last_read.opening_text, "ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ");
    assert_eq!(
        bundle.controls.play_surah_control.surah_id, 18,
        "configured_play_surah_control_id must flow into PlaySurahControl"
    );
    let bed = bedtime_time();
    let bed_snap = engine.build_widget_snapshot_with_options(
        bed,
        FfiWidgetSnapshotOptions {
            cached_surah_artwork_ids: vec![1, 18, 36],
            cached_reciter_artwork_ids: vec!["rec-mishary".to_owned()],
            configured_play_surah_control_id: Some(18),
            adhkar_feature_enabled: Some(true),
            bedtime_feature_enabled: Some(false),
            last_read_opening_text_override: Some("ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ".to_owned()),
        },
    )?;
    let bed_bundle = bed_snap.bundle.as_ref().ok_or("missing bedtime bundle")?;
    assert_ne!(
        bed_bundle.situational.bayaan_now.mode,
        FfiWidgetBayaanNowMode::Bedtime,
        "bedtime_feature_enabled = false must prevent BayaanNow from entering Bedtime mode"
    );

    // Switching appearance_mode back to "light" updates snapshot.theme cleanly.
    let _ = engine.update_app_settings(FfiAppSettingsPatch {
        appearance_mode: Some("light".to_owned()),
        ..FfiAppSettingsPatch::default()
    })?;
    let light_snap = engine.build_widget_snapshot(fri)?;
    assert_eq!(
        light_snap
            .bundle
            .as_ref()
            .ok_or("missing bundle")?
            .snapshot
            .theme,
        FfiWidgetThemeMode::Light
    );

    // Widget IPC parsers (`widgets.artworkRequests` + `widgets.pendingEvents` + filenames).
    let reqs = engine.widget_parse_artwork_requests(
        r#"{"surahIds":[18,36],"reciterIds":["mishary"]}"#.to_owned(),
    );
    assert_eq!(reqs.surah_ids, vec![18, 36]);
    assert_eq!(reqs.reciter_ids, vec!["mishary"]);
    assert_eq!(
        engine.widget_default_artwork_surah_ids(),
        vec![1, 18, 36, 56, 67]
    );
    assert_eq!(engine.widget_surah_artwork_filename(18), "surah-18.jpg");
    assert_eq!(
        engine.widget_reciter_artwork_filename("rec/mishary".to_owned()),
        "reciter-rec_mishary.jpg"
    );
    let events = engine.widget_parse_pending_events(
        r#"[{"name":"adhkar_session_completed","props":{"period":"morning"},"completedAtMs":1797426000000}]"#
            .to_owned(),
    );
    assert_eq!(events.len(), 1);
    assert_eq!(events[0].name, "adhkar_session_completed");
    assert_eq!(events[0].completed_at_ms, Some(1_797_426_000_000));

    let _ = std::fs::remove_dir_all(&root);
    Ok(())
}
