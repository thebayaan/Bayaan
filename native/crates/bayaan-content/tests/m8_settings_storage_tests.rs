#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

#[path = "../src/settings_metadata.rs"]
mod settings_metadata;

use std::collections::BTreeSet;
use std::path::{Path, PathBuf};

use bayaan_content::downloads::{
    ANDROID_BUNDLED_ASSETS_SUBDIR, CACHES_DOWNLOADS_SUBDIR, CLEAR_PLAYER_CACHE_STORAGE_KEYS,
    DownloadCoordinator, IOS_URLSESSION_DOWNLOADS_SUBDIR, LEGACY_TILAWA_MODELS_SUBDIR,
    PROTECTED_CACHE_ENTRIES, STORAGE_CATEGORIES, STORAGE_COLOR_CACHE, STORAGE_COLOR_DOWNLOADS,
    STORAGE_COLOR_FREE, STORAGE_COLOR_OTHER_APPS, STORAGE_COLOR_UPLOADS, StorageBreakdownPaths,
    StorageByteUnit, StorageCategoryId, StorageUsageBreakdown, TILAWA_MODELS_SUBDIR,
    build_storage_usage_breakdown, clear_cache_directory_resilient, clear_cache_directory_safe,
    compute_cache_storage_bytes, compute_storage_bar_segments, compute_storage_breakdown,
    format_storage_bytes, is_protected_cache_entry, plan_clear_cache_directory,
    plan_clear_cache_directory_with_exclusions, plan_qcf_font_download, sha256_hex_bytes,
};
use bayaan_content::tafseer::{
    BUNDLED_IBN_KATHIR_AUTHOR, BUNDLED_IBN_KATHIR_COMPACT_BYTES,
    BUNDLED_IBN_KATHIR_COMPACT_GROUP_COUNT, BUNDLED_IBN_KATHIR_COMPACT_SHA256,
    BUNDLED_IBN_KATHIR_ID, BUNDLED_IBN_KATHIR_LANGUAGE, BUNDLED_IBN_KATHIR_NAME,
    RTL_TAFSEER_LANGUAGES, STATIC_TAFASEER_COUNT, STATIC_TAFASEER_LANGUAGES, TafseerEngine,
    bundled_ibn_kathir_meta, default_translations_tab_is_tafseer,
    resolve_tafseer_fallback_after_delete,
};
use bayaan_content::translations::{
    BUNDLED_TRANSLATIONS_COUNT, DELETE_ACTIVE_TRANSLATION_FALLBACK_ID, EditionInstallState,
    RTL_TRANSLATION_LANGUAGES, STATIC_REMOTE_TRANSLATION_LANGUAGES_COUNT,
    STATIC_REMOTE_TRANSLATIONS_COUNT, direction_for_language,
    english_translation_language_display_name, is_translation_deletable,
    resolve_translation_fallback_after_delete, sort_translation_language_codes_by_display_name,
    sort_translation_language_codes_for_picker, static_translation_language_codes,
};
use bayaan_content::{AVAILABLE_TAFASEER, AVAILABLE_TRANSLATIONS, BUNDLED_TRANSLATIONS};
use bayaan_models::themes::{
    DARK_CHIP_BORDER_RGB_SUM_THRESHOLD, DARK_READING_THEMES, LIGHT_READING_THEMES,
    READING_THEME_CHIP_PREVIEW_LETTER, READING_THEME_PREVIEW_SURAH,
    READING_THEME_PREVIEW_VERSE_COUNT, ReadingThemeMode, all_reading_themes,
    needs_dark_chip_subtle_border, paired_reading_theme_id, reading_theme_english_label,
    switch_reading_theme_mode,
};
use bayaan_models::{LanguageCode, TextDirection, VerseKey};

use settings_metadata::{
    ABOUT_COMING_SOON_KEYS, ABOUT_FEATURE_KEYS, ANALYTICS_CONSENT_STORAGE_KEY,
    ANALYTICS_OPT_OUT_DEFAULT, AnalyticsConsentPolicy, AnalyticsLifecycleEvent,
    AnalyticsLifecycleTracker, AppLifecycleState, BAYAAN_ANDROID_BUNDLE_ID,
    BAYAAN_ANDROID_REVIEW_URL, BAYAAN_ANDROID_STORE_FALLBACK_URL, BAYAAN_APP_NAME, BAYAAN_APP_SLUG,
    BAYAAN_APP_STORE_ID, BAYAAN_GITHUB_URL, BAYAAN_IOS_BUNDLE_ID, BAYAAN_IOS_REVIEW_URL,
    BAYAAN_IOS_STORE_FALLBACK_URL, BAYAAN_PRIVACY_URL, BAYAAN_SHARE_BASE_URL, BAYAAN_SUPPORT_URL,
    BAYAAN_TERMS_URL, BAYAAN_URL_SCHEME, CHANGELOG_DISPLAY_SECTIONS, CHANGELOG_JSON_SHA256,
    CHANGELOG_RELEASE_COUNT, CHANGELOG_RELEASE_SUMMARIES, CHANGELOG_RELEASES_JSON,
    CHANGELOG_RENDERS_TECHNICAL_SECTION, CREDITS_ITEM_COUNT, CREDITS_SECTION_COUNT,
    CREDITS_SECTIONS, CreditTitle, ERROR_BOUNDARY_MAX_SESSION_RETRIES, ExternalLinkKind,
    HAS_RATED_STORAGE_KEY, LAST_SEEN_VERSION_STORAGE_KEY, POSTHOG_FLUSH_AT,
    POSTHOG_FLUSH_INTERVAL_MS, POSTHOG_HOST, POSTHOG_SUPER_PROPERTY_PLATFORM,
    SENTRY_AUTO_SESSION_TRACKING, SENTRY_TRACES_SAMPLE_RATE, SETTINGS_DEFAULT_ROUTE,
    SETTINGS_EXTERNAL_LINKS, SETTINGS_EXTERNAL_LINKS_COUNT, SETTINGS_LIST_WIDTH,
    SETTINGS_PAGE_MAX_WIDTH, SETTINGS_SPLIT_MIN_WIDTH, SETTINGS_SUBPAGE_ROUTES,
    SettingsSplitNavAction, TargetPlatform, WHATS_NEW_FIRST_LAUNCH_PAGES, WHATS_NEW_PAGES,
    WHATS_NEW_PRESENTATION_DELAY_MS, WHATS_NEW_TOTAL_PAGES, WHATS_NEW_UPDATE_ONLY_PAGES,
    WhatsNewLaunchDecision, can_open_app_store_for_review, changelog_releases, compare_semver,
    credits_sections, evaluate_whats_new_launch, external_link_by_id, filter_whats_new_pages,
    is_external_settings_item, is_minor_or_major_update, is_settings_split_view_active,
    latest_changelog_release, missed_changelog_releases, parse_normalized_semver,
    plan_settings_split_nav, resolve_external_link_urls, selected_settings_route,
    sentry_release_tag, total_credits_items,
};

fn make_temp_dir(tag: &str) -> PathBuf {
    let nanos = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map_or(0, |d| d.as_nanos());
    let dir = std::env::temp_dir().join(format!("bayaan_m8_{tag}_{}_{nanos}", std::process::id()));
    if let Err(err) = std::fs::create_dir_all(&dir) {
        panic!("failed to create temp dir '{}': {err}", dir.display());
    }
    dir
}

fn write_bytes(path: &Path, bytes: &[u8]) {
    if let Some(parent) = path.parent()
        && let Err(err) = std::fs::create_dir_all(parent)
    {
        panic!("failed to create parent '{}': {err}", parent.display());
    }
    if let Err(err) = std::fs::write(path, bytes) {
        panic!("failed to write '{}': {err}", path.display());
    }
}

fn load_m8_contract_json() -> Option<serde_json::Value> {
    let path = std::env::var("BAYAAN_MIGRATION_DIR")
        .ok()
        .filter(|v| !v.is_empty() && v != "__MISSING__")
        .map(std::path::PathBuf::from)
        .or_else(|| {
            std::path::PathBuf::from(env!("CARGO_MANIFEST_DIR"))
                .parent()
                .and_then(|p| p.parent())
                .and_then(|p| p.parent())
                .map(|p| p.join(".bayaan-migration"))
        })
        .map(|r| r.join("m0_baseline/m8_fixtures/settings_i18n_contract_reference.json"))?;
    if !path.is_file() {
        return None;
    }
    let raw = match std::fs::read_to_string(&path) {
        Ok(s) => s,
        Err(err) => panic!("failed reading m8 contract fixture: {err}"),
    };
    match serde_json::from_str(&raw) {
        Ok(v) => Some(v),
        Err(err) => panic!("failed parsing m8 contract fixture: {err}"),
    }
}

// ── 1. IR-AND-002: Android `bayaan_data/` Exclusion, Protected Caches & `.part` Orphan Sweep ──

#[test]
fn ir_and_002_bayaan_data_and_bundled_assets_dir_contribute_zero_bytes_to_other_bytes() {
    let root = make_temp_dir("ir_and_002_breakdown");
    let docs = root.join("files");
    let caches = root.join("cache");

    // Simulated Android extracted APK read-only assets under <filesDir>/bayaan_data/
    write_bytes(
        &docs.join(ANDROID_BUNDLED_ASSETS_SUBDIR).join("quran.db"),
        &[7u8; 65_536],
    );
    write_bytes(
        &docs
            .join(ANDROID_BUNDLED_ASSETS_SUBDIR)
            .join("mushaf/hafs.db"),
        &[8u8; 32_768],
    );
    // Custom bundled_assets_dir (both top-level and nested)
    let custom_assets = docs.join("custom_apk_assets");
    write_bytes(&custom_assets.join("pack.bin"), &[9u8; 16_384]);

    // Real user data that MUST be counted accurately
    write_bytes(&docs.join("qcf-fonts/p1-v4.ttf"), &[1u8; 2_000]);
    write_bytes(&docs.join("recitation/v1/model.onnx"), &[2u8; 3_000]);
    write_bytes(&docs.join("user-recitations/rec1.m4a"), &[3u8; 1_500]);
    write_bytes(&docs.join("001_mishary_hafs.mp3"), &[4u8; 4_000]);
    write_bytes(&docs.join("user.db"), &[5u8; 1_200]);
    write_bytes(&docs.join("notes_export.txt"), &[6u8; 250]);

    // Protected iOS + Android cache dirs MUST NOT be counted as clearable cache bytes
    for protected in PROTECTED_CACHE_ENTRIES {
        write_bytes(&caches.join(protected).join("keep.dat"), &[0xAAu8; 5_000]);
    }
    // Clearable cache entry MUST be counted
    write_bytes(&caches.join("image-cache/thumb.png"), &[0xBBu8; 777]);

    // Case A: bundled_assets_dir = None -> `<filesDir>/bayaan_data/` STILL contributes 0 bytes!
    let breakdown_default = compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: &docs,
        caches_dir: Some(&caches),
        sqlite_dir: None,
        bundled_assets_dir: None,
    });
    assert_eq!(breakdown_default.qcf_fonts_bytes, 2_000);
    assert_eq!(breakdown_default.qcf_fonts_count, 1);
    assert_eq!(breakdown_default.tilawa_models_bytes, 3_000);
    assert_eq!(breakdown_default.uploads_bytes, 1_500);
    assert_eq!(breakdown_default.uploads_count, 1);
    assert_eq!(breakdown_default.surah_audio_bytes, 4_000);
    assert_eq!(breakdown_default.surah_audio_count, 1);
    assert_eq!(breakdown_default.databases_bytes, 1_200);
    assert_eq!(breakdown_default.caches_bytes, 777);
    // `custom_apk_assets` IS counted when not passed as bundled_assets_dir, while `bayaan_data/` is NOT!
    assert_eq!(breakdown_default.other_bytes, 250 + 16_384);

    // Case B: explicit bundled_assets_dir = Some(&custom_assets) -> BOTH `bayaan_data/` AND `custom_apk_assets/` = 0 bytes!
    let breakdown_explicit = compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: &docs,
        caches_dir: Some(&caches),
        sqlite_dir: None,
        bundled_assets_dir: Some(&custom_assets),
    });
    assert_eq!(
        breakdown_explicit.other_bytes, 250,
        "neither bayaan_data/ nor explicit bundled_assets_dir may leak into other_bytes"
    );
    assert_eq!(
        breakdown_explicit.total_bytes,
        2_000 + 3_000 + 1_500 + 4_000 + 1_200 + 777 + 250
    );

    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn ir_and_002_protected_cache_entries_include_all_ios_and_android_directories() {
    assert_eq!(PROTECTED_CACHE_ENTRIES.len(), 6);
    for required in [
        "com.apple.nsurlsessiond",
        "io.sentry",
        "sentry",
        "bayaan-car",
        "code_cache",
        "androidx.work",
    ] {
        assert!(
            PROTECTED_CACHE_ENTRIES.contains(&required),
            "PROTECTED_CACHE_ENTRIES missing required entry '{required}'"
        );
        assert!(
            is_protected_cache_entry(required),
            "is_protected_cache_entry('{required}') must be true"
        );
    }
    assert!(!is_protected_cache_entry("image-cache"));
    assert!(!is_protected_cache_entry("downloads"));

    let root = make_temp_dir("ir_and_002_cache");
    let caches = root.join("cache");
    for protected in PROTECTED_CACHE_ENTRIES {
        write_bytes(&caches.join(protected).join("live.bin"), &[1u8; 1_024]);
    }
    write_bytes(&caches.join("bayaan_data/extracted.bin"), &[2u8; 2_048]);
    write_bytes(&caches.join("http-cache/a.dat"), &[3u8; 600]);
    write_bytes(&caches.join("temp.tmp"), &[4u8; 400]);

    // All 6 protected dirs + bayaan_data excluded from cache measurement and clear plan
    assert_eq!(compute_cache_storage_bytes(&caches), 1_000);
    let plan = plan_clear_cache_directory(&caches);
    assert_eq!(plan.len(), 2);
    for entry in &plan {
        for protected in PROTECTED_CACHE_ENTRIES {
            assert!(
                !entry.contains(protected),
                "protected dir '{protected}' leaked into clear plan: {entry}"
            );
        }
        assert!(!entry.contains("bayaan_data"));
    }

    let custom_bundled = caches.join("apk-bundled");
    write_bytes(&custom_bundled.join("asset.db"), &[5u8; 512]);
    let plan_with_excl = plan_clear_cache_directory_with_exclusions(&caches, Some(&custom_bundled));
    assert!(!plan_with_excl.iter().any(|p| p.contains("apk-bundled")));

    let report = clear_cache_directory_resilient(&caches, Some(&custom_bundled));
    assert!(report.errors.is_empty());
    assert_eq!(report.deleted_entries, 2);
    assert_eq!(report.reclaimed_bytes, 1_000);
    // Explicit bundled_assets_dir survived resilient clear; clearing again with exclusion reclaims 0.
    assert!(custom_bundled.join("asset.db").is_file());
    assert_eq!(
        clear_cache_directory_resilient(&caches, Some(&custom_bundled)).reclaimed_bytes,
        0
    );

    // Without explicit bundled_assets_dir, `apk-bundled` (512 bytes) is reclaimed while `bayaan_data`
    // and all 6 PROTECTED_CACHE_ENTRIES survive untouched.
    assert_eq!(clear_cache_directory_safe(&caches).unwrap_or(0), 512);
    assert_eq!(clear_cache_directory_safe(&caches).unwrap_or(99), 0);

    for protected in PROTECTED_CACHE_ENTRIES {
        assert!(
            caches.join(protected).join("live.bin").is_file(),
            "protected cache entry '{protected}' must survive Clear Cache"
        );
    }
    assert!(caches.join("bayaan_data/extracted.bin").is_file());

    let _ = std::fs::remove_dir_all(&root);
}

#[test]
fn ir_and_002_orphan_sweep_cleans_android_part_staging_without_touching_bayaan_data_or_protected_dirs()
 {
    let root = make_temp_dir("ir_and_002_sweep");
    let docs = root.join("files");
    let caches = root.join("cache");
    let custom_bundled = docs.join("extracted_apk_assets");

    let coord = DownloadCoordinator::new();

    // Register an active QCF download whose `.part` file MUST NOT be swept
    let qcf_plan = match plan_qcf_font_download(&docs, 7) {
        Ok(p) => p,
        Err(err) => panic!("plan_qcf_font_download failed: {err}"),
    };
    let active_part_path = qcf_plan.specs[0].part_path.clone();
    if let Err(err) = coord.enqueue(qcf_plan.specs[0].clone(), 1_000) {
        panic!("enqueue failed: {err}");
    }
    write_bytes(Path::new(&active_part_path), b"in-flight-font");

    // Stale `.part` files that MUST be swept:
    let stale_docs_part = docs.join("018_mishary_hafs.mp3.part");
    let stale_docs_dl_part = docs.join("downloads/translations/en.asad.json.part");
    let stale_cache_dl_part = caches
        .join(CACHES_DOWNLOADS_SUBDIR)
        .join("036_husary.mp3.part");
    let stale_cache_nested_part = caches
        .join(CACHES_DOWNLOADS_SUBDIR)
        .join("tafaseer/16/001.json.download");
    let cfnet_orphan = caches
        .join(IOS_URLSESSION_DOWNLOADS_SUBDIR)
        .join("com.bayaan.app/CFNetworkDownload_999.tmp");
    let legacy_qcf = docs.join("qcf-fonts/QCF2005.ttf");

    write_bytes(&stale_docs_part, b"stale-mp3");
    write_bytes(&stale_docs_dl_part, b"stale-tr");
    write_bytes(&stale_cache_dl_part, b"stale-android-cache-part");
    write_bytes(&stale_cache_nested_part, b"stale-android-nested-dl");
    write_bytes(&cfnet_orphan, b"stale-cfnet");
    write_bytes(&legacy_qcf, b"legacy-qcf2");

    // Files inside `<filesDir>/bayaan_data/`, explicit `bundled_assets_dir`, and protected cache dirs
    // that MUST NEVER be touched even if they end in `.part` or `.download`!
    let bayaan_data_part = docs.join(ANDROID_BUNDLED_ASSETS_SUBDIR).join("keep.part");
    let custom_bundled_part = custom_bundled.join("keep_custom.part");
    let sentry_part = caches.join("sentry/envelope.part");
    let code_cache_part = caches.join("code_cache/dex.part");
    let work_part = caches.join("androidx.work/job.part");
    let car_part = caches.join("bayaan-car/artwork/cover.part");
    let ios_sentry_part = caches.join("io.sentry/report.part");

    for protected_file in [
        &bayaan_data_part,
        &custom_bundled_part,
        &sentry_part,
        &code_cache_part,
        &work_part,
        &car_part,
        &ios_sentry_part,
    ] {
        write_bytes(protected_file, b"must-never-be-swept");
    }

    let sweep = match coord.plan_orphan_sweep_with_bundled_assets(
        &docs,
        Some(&caches),
        Some(&custom_bundled),
    ) {
        Ok(plan) => plan,
        Err(err) => panic!("plan_orphan_sweep_with_bundled_assets failed: {err}"),
    };

    // Every expected stale path is scheduled for deletion
    for expected_stale in [
        &stale_docs_part,
        &stale_docs_dl_part,
        &stale_cache_dl_part,
        &stale_cache_nested_part,
        &cfnet_orphan,
        &legacy_qcf,
    ] {
        let s = expected_stale.to_string_lossy().into_owned();
        assert!(
            sweep.paths_to_delete.contains(&s),
            "expected stale path '{s}' to be swept; got {:?}",
            sweep.paths_to_delete
        );
    }

    // Active `.part` and ALL protected/bundled files are strictly absent from paths_to_delete
    assert!(!sweep.paths_to_delete.contains(&active_part_path));
    for untouchable in [
        &bayaan_data_part,
        &custom_bundled_part,
        &sentry_part,
        &code_cache_part,
        &work_part,
        &car_part,
        &ios_sentry_part,
    ] {
        let s = untouchable.to_string_lossy().into_owned();
        assert!(
            !sweep.paths_to_delete.contains(&s),
            "protected/bundled path '{s}' MUST NEVER appear in orphan sweep!"
        );
    }

    // Protected cache list includes all 6 iOS + Android directories
    assert_eq!(sweep.protected_cache_entries.len(), 6);
    for req in [
        "com.apple.nsurlsessiond",
        "io.sentry",
        "sentry",
        "bayaan-car",
        "code_cache",
        "androidx.work",
    ] {
        assert!(sweep.protected_cache_entries.iter().any(|e| e == req));
    }

    let _ = std::fs::remove_dir_all(&root);
}

// ── 2. Storage 5 Categories, 5-Segment Bar Math & Byte Formatting (`storage.tsx`) ──

#[test]
fn storage_5_categories_bar_math_and_byte_formatting_match_contract() {
    assert_eq!(STORAGE_CATEGORIES.len(), 5);
    assert_eq!(STORAGE_CATEGORIES[0].id, StorageCategoryId::OtherApps);
    assert_eq!(STORAGE_CATEGORIES[0].color_hex, STORAGE_COLOR_OTHER_APPS);
    assert_eq!(STORAGE_CATEGORIES[1].id, StorageCategoryId::Downloads);
    assert_eq!(STORAGE_CATEGORIES[1].color_hex, STORAGE_COLOR_DOWNLOADS);
    assert_eq!(STORAGE_CATEGORIES[2].id, StorageCategoryId::Uploads);
    assert_eq!(STORAGE_CATEGORIES[2].color_hex, STORAGE_COLOR_UPLOADS);
    assert_eq!(STORAGE_CATEGORIES[3].id, StorageCategoryId::Cache);
    assert_eq!(STORAGE_CATEGORIES[3].color_hex, STORAGE_COLOR_CACHE);
    assert_eq!(STORAGE_CATEGORIES[4].id, StorageCategoryId::Free);
    assert_eq!(STORAGE_CATEGORIES[4].color_hex, STORAGE_COLOR_FREE);

    assert_eq!(
        CLEAR_PLAYER_CACHE_STORAGE_KEYS,
        [
            "player-store",
            "player-recently-played-storage",
            "@bayaan/last_track",
            "@bayaan/last_position",
            "bayaan.mainPlayerSession.v1",
        ]
    );

    // Exact other_apps calculation: max(0, (total - free) - downloads - uploads - cache)
    let breakdown = StorageUsageBreakdown::from_device_and_app_totals(
        100_000_000_000,
        30_000_000_000,
        500_000,
        250_000,
        100_000,
    );
    assert_eq!(
        breakdown.other_apps_bytes,
        70_000_000_000 - 500_000 - 250_000 - 100_000
    );

    // All 3 small app segments widen to 2% each, borrowing from other_apps (70% -> 64%)
    let bar = compute_storage_bar_segments(&breakdown);
    assert!((bar.downloads_pct - 2.0).abs() < 1e-6);
    assert!((bar.uploads_pct - 2.0).abs() < 1e-6);
    assert!((bar.cache_pct - 2.0).abs() < 1e-6);
    assert!((bar.free_pct - 30.0).abs() < 1e-6);
    assert!((bar.other_apps_pct - 64.0).abs() < 1e-6);

    // Overflow (>100%) proportional scaling when device is nearly empty + 3 tiny app slivers
    let nearly_empty = StorageUsageBreakdown::from_device_and_app_totals(
        100_000_000_000,
        99_000_000_000,
        10_000,
        10_000,
        10_000,
    );
    let scaled = compute_storage_bar_segments(&nearly_empty);
    let total_pct = scaled.other_apps_pct
        + scaled.downloads_pct
        + scaled.uploads_pct
        + scaled.cache_pct
        + scaled.free_pct;
    assert!((total_pct - 100.0).abs() < 1e-6);
    assert_eq!(scaled.other_apps_pct, 0.0);

    // Base-1024 formatting with decimal separator parity (`storageService.ts:147-157`)
    let zero = format_storage_bytes(0, ".");
    assert_eq!(zero.value, "0");
    assert_eq!(zero.unit, StorageByteUnit::Bytes);
    assert_eq!(zero.unit_i18n_key, "content:units.bytes");

    let mb_en = format_storage_bytes(1_572_864, "."); // 1.5 MB
    assert_eq!(mb_en.value, "1.5");
    assert_eq!(mb_en.unit, StorageByteUnit::Mb);
    assert_eq!(mb_en.unit_i18n_key, "content:units.mb");

    let mb_ar = format_storage_bytes(1_572_864, "\u{066B}");
    assert_eq!(mb_ar.value, "1\u{066B}5");
    assert_eq!(mb_ar.unit, StorageByteUnit::Mb);

    if let Some(contract) = load_m8_contract_json() {
        let cats = contract["storage_management"]["categories_ordered"].as_array();
        assert_eq!(cats.map(Vec::len), Some(5));
        if let Some(cats) = cats {
            for (spec, json_cat) in STORAGE_CATEGORIES.iter().zip(cats.iter()) {
                assert_eq!(json_cat["id"].as_str(), Some(spec.key));
                assert_eq!(json_cat["color"].as_str(), Some(spec.color_hex));
                assert_eq!(json_cat["i18n_key"].as_str(), Some(spec.i18n_key));
            }
        }
    }
}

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

// ── 4. Portable Settings Metadata: Credits (6/26), Changelog (5), WhatsNew (21), External Links (6), Privacy & Split-View ──

#[test]
fn settings_metadata_credits_26_items_changelog_5_releases_and_sha256_parity() {
    // Credits: 6 sections / 26 items
    assert_eq!(CREDITS_SECTIONS.len(), CREDITS_SECTION_COUNT);
    assert_eq!(credits_sections().len(), 6);
    assert_eq!(total_credits_items(), CREDITS_ITEM_COUNT);
    assert_eq!(total_credits_items(), 26);

    let counts_per_section: Vec<usize> = CREDITS_SECTIONS.iter().map(|s| s.items.len()).collect();
    assert_eq!(counts_per_section, vec![8, 4, 4, 4, 3, 3]);

    // Exactly 3 items disable Arabic digit post-processing (`CC BY 4.0`, Tanzil, `CC BY-SA 4.0`)
    let preserved_latin: Vec<&str> = CREDITS_SECTIONS
        .iter()
        .flat_map(|s| s.items.iter())
        .filter(|i| i.preserve_latin_digits)
        .map(|i| match i.title {
            CreditTitle::Literal(s) | CreditTitle::I18nKey(s) => s,
        })
        .collect();
    assert_eq!(
        preserved_latin,
        vec!["MASAQ", "Tanzil Quran Text", "Wikipedia contributors"]
    );

    // Changelog: verbatim SHA-256 parity + 5 releases v2.3..v1.3
    assert_eq!(
        sha256_hex_bytes(CHANGELOG_RELEASES_JSON.as_bytes()),
        CHANGELOG_JSON_SHA256
    );
    const {
        assert!(!CHANGELOG_RENDERS_TECHNICAL_SECTION);
    }
    assert_eq!(CHANGELOG_DISPLAY_SECTIONS.len(), 3);
    assert_eq!(CHANGELOG_RELEASE_SUMMARIES.len(), CHANGELOG_RELEASE_COUNT);

    let releases = match changelog_releases() {
        Ok(r) => r,
        Err(err) => panic!("changelog_releases failed: {err}"),
    };
    assert_eq!(releases.len(), 5);
    let versions: Vec<&str> = releases.iter().map(|r| r.version.as_str()).collect();
    assert_eq!(versions, vec!["2.3", "2.2", "2.1", "2.0", "1.3"]);

    for (rel, summary) in releases.iter().zip(CHANGELOG_RELEASE_SUMMARIES.iter()) {
        assert_eq!(rel.version, summary.version);
        assert_eq!(rel.release_date, summary.release_date);
        assert_eq!(rel.title, summary.title);
        assert_eq!(rel.highlights.len(), summary.highlight_count);
        assert_eq!(rel.full_changelog.is_some(), summary.has_full_changelog);
    }

    let latest = match latest_changelog_release() {
        Ok(l) => l,
        Err(err) => panic!("latest_changelog_release failed: {err}"),
    };
    assert_eq!(latest.version, "2.3");
    assert_eq!(latest.release_date, "2026-10-18");
    assert_eq!(latest.title, "Wherever You Are");

    let missed = match missed_changelog_releases(Some("2.0"), "2.3") {
        Ok(m) => m,
        Err(err) => panic!("missed_changelog_releases failed: {err}"),
    };
    let missed_vers: Vec<&str> = missed.iter().map(|m| m.version.as_str()).collect();
    assert_eq!(missed_vers, vec!["2.3", "2.2", "2.1"]);

    // Verify all 6 Credits sections / 26 items match settings_i18n_contract_reference.json 1:1
    if let Some(contract) = load_m8_contract_json() {
        let credits_json = &contract["settings_architecture_and_screens"]["subpages"]["credits"];
        assert_eq!(credits_json["section_count"].as_u64(), Some(6));
        assert_eq!(credits_json["item_count"].as_u64(), Some(26));
        if let Some(sections_arr) = credits_json["sections_ordered"].as_array() {
            assert_eq!(sections_arr.len(), CREDITS_SECTIONS.len());
            for (exp_sec, act_sec) in sections_arr.iter().zip(CREDITS_SECTIONS.iter()) {
                assert_eq!(
                    exp_sec["section_i18n_key"].as_str(),
                    Some(act_sec.section_i18n_key)
                );
                if let Some(items_arr) = exp_sec["items"].as_array() {
                    assert_eq!(items_arr.len(), act_sec.items.len());
                    for (exp_item, act_item) in items_arr.iter().zip(act_sec.items.iter()) {
                        match act_item.title {
                            CreditTitle::Literal(lit) => {
                                assert_eq!(exp_item["title"].as_str(), Some(lit));
                            }
                            CreditTitle::I18nKey(key) => {
                                assert_eq!(exp_item["title_i18n_key"].as_str(), Some(key));
                            }
                        }
                        if exp_item["link"].is_null() {
                            assert_eq!(act_item.link, None);
                        } else if let Some(link_str) = exp_item["link"].as_str() {
                            if link_str.starts_with("branding.supportUrl") {
                                assert_eq!(act_item.link, Some(BAYAAN_SUPPORT_URL));
                            } else {
                                assert_eq!(act_item.link, Some(link_str));
                            }
                        }
                    }
                }
            }
        }
    }
}

#[test]
fn settings_metadata_whats_new_21_pages_external_links_privacy_and_split_view() {
    // 21 WhatsNewOnboarding pages (14 first-launch + 7 update-only)
    assert_eq!(WHATS_NEW_PAGES.len(), WHATS_NEW_TOTAL_PAGES);
    assert_eq!(WHATS_NEW_PAGES.len(), 21);
    assert_eq!(LAST_SEEN_VERSION_STORAGE_KEY, "@bayaan_last_seen_version");
    assert_eq!(WHATS_NEW_PRESENTATION_DELAY_MS, 800);

    let first_launch = filter_whats_new_pages(None);
    assert_eq!(first_launch.len(), WHATS_NEW_FIRST_LAUNCH_PAGES);
    assert_eq!(first_launch.len(), 14);
    assert!(first_launch.iter().all(|p| !p.update_only));

    let update_only_count = WHATS_NEW_PAGES.iter().filter(|p| p.update_only).count();
    assert_eq!(update_only_count, WHATS_NEW_UPDATE_ONLY_PAGES);
    assert_eq!(update_only_count, 7);

    // Upgrade 2.2.0 -> 2.3.0 surfaces all 7 v2.3 update-only pages
    match evaluate_whats_new_launch(Some("2.2.0"), "2.3.0") {
        WhatsNewLaunchDecision::ShowModal { pages } => {
            let ids: Vec<&str> = pages.iter().map(|p| p.id).collect();
            assert_eq!(
                ids,
                vec![
                    "widgets",
                    "carplay",
                    "arabic",
                    "adhkar-playback",
                    "mushaf-1440",
                    "search",
                    "ipad"
                ]
            );
        }
        other => panic!("expected ShowModal with 7 pages, got {other:?}"),
    }

    // Fresh install -> 14 first-launch pages
    assert!(matches!(
        evaluate_whats_new_launch(None, "2.3.0"),
        WhatsNewLaunchDecision::ShowModal { pages } if pages.len() == 14
    ));
    // Patch bump -> SilentMarkSeen
    assert_eq!(
        evaluate_whats_new_launch(Some("2.2.0"), "2.2.1"),
        WhatsNewLaunchDecision::SilentMarkSeen
    );
    assert!(!is_minor_or_major_update("2.2.0", "2.2.1"));
    assert!(is_minor_or_major_update("2.2.0", "2.3.0"));
    assert!(is_minor_or_major_update("1.9.0", "2.0.0"));
    // Same version or downgrade -> DoNotShow
    assert_eq!(
        evaluate_whats_new_launch(Some("2.3.0"), "2.3.0"),
        WhatsNewLaunchDecision::DoNotShow
    );
    assert_eq!(
        evaluate_whats_new_launch(Some("2.3.0"), "2.2.0"),
        WhatsNewLaunchDecision::DoNotShow
    );
    assert_eq!(
        compare_semver("2.3", "2.3.0"),
        Some(std::cmp::Ordering::Equal)
    );
    assert!(parse_normalized_semver("invalid").is_none());

    // 6 External Links & Brand Identity Constants
    assert_eq!(BAYAAN_APP_NAME, "Bayaan");
    assert_eq!(BAYAAN_APP_SLUG, "Bayaan");
    assert_eq!(BAYAAN_URL_SCHEME, "bayaan");
    assert_eq!(BAYAAN_IOS_BUNDLE_ID, "com.bayaan.app");
    assert_eq!(BAYAAN_ANDROID_BUNDLE_ID, "com.bayaan.app");
    assert_eq!(BAYAAN_APP_STORE_ID, "6648769980");
    assert_eq!(BAYAAN_SHARE_BASE_URL, "https://app.thebayaan.com");
    assert_eq!(SETTINGS_EXTERNAL_LINKS.len(), SETTINGS_EXTERNAL_LINKS_COUNT);
    assert_eq!(SETTINGS_EXTERNAL_LINKS.len(), 6);
    assert_eq!(HAS_RATED_STORAGE_KEY, "@Bayaan:hasRated");
    for id in [
        "rateApp",
        "featureRequest",
        "support",
        "github",
        "terms",
        "privacy",
    ] {
        assert!(is_external_settings_item(id));
        assert!(external_link_by_id(id).is_some());
    }
    assert!(!is_external_settings_item("storage"));
    assert_eq!(
        resolve_external_link_urls(ExternalLinkKind::RateApp, TargetPlatform::Ios),
        (BAYAAN_IOS_REVIEW_URL, Some(BAYAAN_IOS_STORE_FALLBACK_URL))
    );
    assert_eq!(
        resolve_external_link_urls(ExternalLinkKind::RateApp, TargetPlatform::Android),
        (
            BAYAAN_ANDROID_REVIEW_URL,
            Some(BAYAAN_ANDROID_STORE_FALLBACK_URL)
        )
    );
    assert_eq!(
        resolve_external_link_urls(ExternalLinkKind::Support, TargetPlatform::Ios),
        (BAYAAN_SUPPORT_URL, None)
    );
    assert_eq!(
        resolve_external_link_urls(ExternalLinkKind::Github, TargetPlatform::Android),
        (BAYAAN_GITHUB_URL, None)
    );
    assert_eq!(
        resolve_external_link_urls(ExternalLinkKind::Terms, TargetPlatform::Ios),
        (BAYAAN_TERMS_URL, None)
    );
    assert_eq!(
        resolve_external_link_urls(ExternalLinkKind::Privacy, TargetPlatform::Ios),
        (BAYAAN_PRIVACY_URL, None)
    );
    assert!(can_open_app_store_for_review(
        TargetPlatform::Ios,
        Some("6648769980")
    ));
    assert!(!can_open_app_store_for_review(TargetPlatform::Ios, None));
    assert!(can_open_app_store_for_review(TargetPlatform::Android, None));

    // Privacy / Analytics: PostHog opt-out default, pre-hydration fail-closed, Sentry post-hydration fail-closed
    assert_eq!(ANALYTICS_CONSENT_STORAGE_KEY, "analytics-consent-store");
    const {
        assert!(ANALYTICS_OPT_OUT_DEFAULT);
    }
    assert_eq!(POSTHOG_HOST, "https://us.i.posthog.com");
    assert_eq!(POSTHOG_FLUSH_AT, 20);
    assert_eq!(POSTHOG_FLUSH_INTERVAL_MS, 30_000);
    assert_eq!(POSTHOG_SUPER_PROPERTY_PLATFORM, "mobile");
    assert!((SENTRY_TRACES_SAMPLE_RATE - 0.2).abs() < 1e-9);
    const {
        assert!(SENTRY_AUTO_SESSION_TRACKING);
    }
    assert_eq!(ERROR_BOUNDARY_MAX_SESSION_RETRIES, 2);
    assert_eq!(
        sentry_release_tag("com.bayaan.app", "2.3.0", "700"),
        "com.bayaan.app@2.3.0+700"
    );

    let mut policy = AnalyticsConsentPolicy::new_cold_launch(true);
    // Pre-hydration: strictly fail-closed!
    assert!(!policy.is_consent_granted());
    assert!(!policy.can_capture_posthog());
    assert!(!policy.is_ready_to_capture());
    assert!(!policy.is_sentry_enabled());

    // Hydrate with no saved choice -> opt-out default is true
    policy.hydrate(None);
    assert!(policy.is_consent_granted());
    assert!(policy.is_sentry_enabled());
    assert!(!policy.is_ready_to_capture()); // waiting for PostHog attach
    policy.set_posthog_attached(true);
    assert!(policy.can_capture_posthog());
    assert!(policy.is_ready_to_capture());

    // User opts out -> both PostHog capture and Sentry fail closed, but queue is ready to drain (drops events)
    policy.set_user_analytics_enabled(false);
    assert!(!policy.is_consent_granted());
    assert!(!policy.can_capture_posthog());
    assert!(!policy.is_sentry_enabled());
    assert!(policy.is_ready_to_capture());

    // Lifecycle tracker: CarPlay background launch suppresses initial app_opened until first active
    let mut carplay_tracker = AnalyticsLifecycleTracker::new(AppLifecycleState::Background);
    assert_eq!(
        carplay_tracker.on_mount(AppLifecycleState::Background),
        None
    );
    assert_eq!(
        carplay_tracker.on_state_change(AppLifecycleState::Inactive),
        None
    );
    assert_eq!(
        carplay_tracker.on_state_change(AppLifecycleState::Active),
        Some(AnalyticsLifecycleEvent::AppOpened)
    );
    assert_eq!(
        carplay_tracker.on_state_change(AppLifecycleState::Inactive),
        None
    );
    assert_eq!(
        carplay_tracker.on_state_change(AppLifecycleState::Background),
        Some(AnalyticsLifecycleEvent::AppBackgrounded)
    );
    assert_eq!(
        carplay_tracker.on_state_change(AppLifecycleState::Background),
        None
    );

    // iPad Split-View navigation state machine (all 7 verified contract vectors)
    assert_eq!(SETTINGS_SPLIT_MIN_WIDTH, 900);
    assert_eq!(SETTINGS_LIST_WIDTH, 340);
    assert_eq!(SETTINGS_PAGE_MAX_WIDTH, 640);
    assert_eq!(SETTINGS_DEFAULT_ROUTE, "mushaf-settings");
    assert_eq!(SETTINGS_SUBPAGE_ROUTES.len(), 10);
    assert_eq!(ABOUT_FEATURE_KEYS.len(), 7);
    assert_eq!(ABOUT_COMING_SOON_KEYS.len(), 5);
    assert!(!is_settings_split_view_active(false, 1024));
    assert!(!is_settings_split_view_active(true, 899));
    assert!(is_settings_split_view_active(true, 900));

    assert_eq!(selected_settings_route("index"), "mushaf-settings");
    assert_eq!(selected_settings_route("reading-theme"), "mushaf-settings");
    assert_eq!(selected_settings_route("storage"), "storage");

    assert_eq!(
        plan_settings_split_nav("storage", "index"),
        SettingsSplitNavAction::Push {
            route_name: "storage".to_owned()
        }
    );
    assert_eq!(
        plan_settings_split_nav("about", "storage"),
        SettingsSplitNavAction::Replace {
            route_name: "about".to_owned()
        }
    );
    assert_eq!(
        plan_settings_split_nav("storage", "storage"),
        SettingsSplitNavAction::None
    );
    assert_eq!(
        plan_settings_split_nav("mushaf-settings", "index"),
        SettingsSplitNavAction::None
    );
    assert_eq!(
        plan_settings_split_nav("mushaf-settings", "storage"),
        SettingsSplitNavAction::Home
    );
    assert_eq!(
        plan_settings_split_nav("mushaf-settings", "reading-theme"),
        SettingsSplitNavAction::Home
    );
    assert_eq!(
        plan_settings_split_nav("language", "reading-theme"),
        SettingsSplitNavAction::Reset {
            route_name: "language".to_owned()
        }
    );

    // Cross-check all 21 WhatsNewOnboarding pages 1:1 against settings_i18n_contract_reference.json
    if let Some(contract) = load_m8_contract_json() {
        let catalog = &contract["external_links_whats_new_and_review_flow"]["whats_new_modal"]["onboarding_pages_catalog"];
        assert_eq!(catalog["total_pages"].as_u64(), Some(21));
        assert_eq!(catalog["first_launch_pages_count"].as_u64(), Some(14));
        assert_eq!(catalog["update_only_pages_count"].as_u64(), Some(7));
        if let Some(pages_arr) = catalog["pages_ordered"].as_array() {
            assert_eq!(pages_arr.len(), WHATS_NEW_PAGES.len());
            for (exp, act) in pages_arr.iter().zip(WHATS_NEW_PAGES.iter()) {
                assert_eq!(exp["id"].as_str(), Some(act.id));
                assert_eq!(exp["minVersion"].as_str(), Some(act.min_version));
                assert_eq!(exp["updateOnly"].as_bool(), Some(act.update_only));
                assert_eq!(exp["icon"].as_str(), Some(act.icon));
                assert_eq!(exp["isCustomIcon"].as_bool(), Some(act.is_custom_icon));
                assert_eq!(exp["custom_icon"].as_str(), act.custom_icon_name);
                match act.gradient_colors {
                    Some((c0, c1)) => {
                        let grad = exp["gradient"].as_array();
                        assert_eq!(
                            grad.and_then(|g| g.first()).and_then(|v| v.as_str()),
                            Some(c0)
                        );
                        assert_eq!(
                            grad.and_then(|g| g.get(1)).and_then(|v| v.as_str()),
                            Some(c1)
                        );
                    }
                    None => assert!(exp["gradient"].is_null()),
                }
            }
        }
    }
}

// ── 5. 14 Reading Themes Audit (7 Light + 7 Dark, Every Hex Token vs Contract JSON) ──

#[test]
fn reading_themes_14_hex_tokens_pairing_and_dark_border_match_contract_1_to_1() {
    assert_eq!(LIGHT_READING_THEMES.len(), 7);
    assert_eq!(DARK_READING_THEMES.len(), 7);
    assert_eq!(all_reading_themes().len(), 14);
    assert_eq!(READING_THEME_PREVIEW_SURAH, 114);
    assert_eq!(READING_THEME_PREVIEW_VERSE_COUNT, 6);
    assert_eq!(READING_THEME_CHIP_PREVIEW_LETTER, "\u{0628}");
    assert_eq!(DARK_CHIP_BORDER_RGB_SUM_THRESHOLD, 120);

    // Every dark theme needs subtle dark-chip outline (R+G+B < 120); no light theme does.
    for light in &LIGHT_READING_THEMES {
        assert!(
            !needs_dark_chip_subtle_border(light.background_argb),
            "light theme '{}' should not need dark chip subtle border",
            light.id
        );
        assert_eq!(
            paired_reading_theme_id(light.id),
            Some(light.paired_theme_id)
        );
        let switched = switch_reading_theme_mode(light.id, ReadingThemeMode::Dark);
        assert_eq!(switched.id, light.paired_theme_id);
        let kept = switch_reading_theme_mode(light.id, ReadingThemeMode::Light);
        assert_eq!(kept.id, light.id);
    }
    for dark in &DARK_READING_THEMES {
        assert!(
            needs_dark_chip_subtle_border(dark.background_argb),
            "dark theme '{}' should need dark chip subtle border (R+G+B < 120)",
            dark.id
        );
        let switched = switch_reading_theme_mode(dark.id, ReadingThemeMode::Light);
        assert_eq!(switched.id, dark.paired_theme_id);
    }

    // Full 1:1 verification against settings_i18n_contract_reference.json when present
    if let Some(contract) = load_m8_contract_json() {
        let rt = &contract["settings_architecture_and_screens"]["subpages"]["reading-theme"];
        assert_eq!(rt["themes_total_count"].as_u64(), Some(14));

        for (list_key, rust_slice, paired_field) in [
            (
                "light_themes_ordered",
                &LIGHT_READING_THEMES[..],
                "paired_dark_id",
            ),
            (
                "dark_themes_ordered",
                &DARK_READING_THEMES[..],
                "paired_light_id",
            ),
        ] {
            let Some(arr) = rt[list_key].as_array() else {
                panic!("missing {list_key} array in contract");
            };
            assert_eq!(arr.len(), rust_slice.len());
            for (expected, actual) in arr.iter().zip(rust_slice.iter()) {
                assert_eq!(expected["id"].as_str(), Some(actual.id));
                assert_eq!(expected["i18n_key"].as_str(), Some(actual.name_key));
                assert_eq!(
                    expected["name_en"].as_str(),
                    reading_theme_english_label(actual.id)
                );
                assert_eq!(
                    expected[paired_field].as_str(),
                    Some(actual.paired_theme_id)
                );

                let colors = &expected["colors"];
                assert_eq!(colors["background"].as_str(), Some(actual.background_hex));
                assert_eq!(
                    colors["backgroundSecondary"].as_str(),
                    Some(actual.background_secondary_hex)
                );
                assert_eq!(colors["text"].as_str(), Some(actual.text_hex));
                assert_eq!(
                    colors["textSecondary"].as_str(),
                    Some(actual.text_secondary_hex)
                );
                assert_eq!(colors["card"].as_str(), Some(actual.card_hex));
            }
        }
    }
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

#[test]
fn m8_m1_storage_usage_excludes_qcf_from_downloads_and_accounts_tilawa_dirs() {
    let root = make_temp_dir("m8_m1_storage");
    let docs = root.join("Documents");
    let caches = root.join("Caches");
    write_bytes(&docs.join("001_mishary_hafs.mp3"), &vec![1u8; 5_000]);
    write_bytes(&docs.join("qcf-fonts/p1-v4.ttf"), &vec![2u8; 9_000]);
    write_bytes(
        &docs.join(TILAWA_MODELS_SUBDIR).join("v1.onnx"),
        &vec![3u8; 2_000],
    );
    write_bytes(
        &docs.join(LEGACY_TILAWA_MODELS_SUBDIR).join("old.onnx"),
        &vec![4u8; 1_000],
    );
    write_bytes(&docs.join("user-recitations/u1.m4a"), &vec![5u8; 3_000]);
    write_bytes(&caches.join("temp.bin"), &vec![6u8; 4_000]);

    let disk = compute_storage_breakdown(&StorageBreakdownPaths {
        documents_dir: &docs,
        sqlite_dir: None,
        caches_dir: Some(&caches),
        bundled_assets_dir: None,
    });
    assert_eq!(disk.surah_audio_bytes, 5_000);
    assert_eq!(disk.qcf_fonts_bytes, 9_000);
    assert_eq!(disk.tilawa_models_bytes, 3_000);
    assert_eq!(
        disk.other_bytes, 0,
        "legacy tilawa-models must not leak to other_bytes"
    );

    let usage = build_storage_usage_breakdown(&disk, 100_000, 40_000);
    assert_eq!(
        usage.downloads_bytes, 5_000,
        "downloads_bytes must strictly equal surah_audio_bytes (never add qcf_fonts_bytes)"
    );
    assert_eq!(usage.uploads_bytes, 3_000);
    assert_eq!(usage.cache_bytes, 4_000);
    assert_eq!(usage.other_apps_bytes, 48_000);

    let _ = std::fs::remove_dir_all(&root);
}
