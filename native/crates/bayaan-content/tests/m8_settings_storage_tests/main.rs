#![deny(clippy::unwrap_used)]
#![deny(clippy::expect_used)]

#[path = "../../src/settings_metadata.rs"]
mod settings_metadata;

mod app_info;
mod editions;
mod storage;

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
