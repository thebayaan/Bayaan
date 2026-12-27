//! Production content, catalog, and study-text engines for Bayaan 4.0.
//!
//! Panic-free (`#![deny(clippy::unwrap_used)]`), thread-safe (`Send + Sync`), and
//! schema-compatible with Bayaan's real production assets:
//! - [`adhkar::AdhkarEngine`]: All 29 Hisnul Muslim / Quranic Duas / 99 Names super-categories,
//!   134 subcategories, 406–412 dhikr items, audio overrides, Arabic-aware search, and
//!   [`bayaan_db::UserDb`] daily Tasbih & streak integration.
//! - [`reciters::ReciterCatalog`]: All 224+ reciters, 21 Qira'at rewayat, R2 cache-busted
//!   streaming URL builders, verse-by-verse & WBW audio URL builders, timestamps CDN URLs,
//!   Car Surah artwork URLs, curated collections, and composable search/filter.
//! - [`translations::TranslationEngine`]: Multi-translation WAL SQLite + FTS5 full-text
//!   search engine, 119-edition catalog manifest, Saheeh footnote-tag & Clear Quran &
//!   AlQuran.cloud JSON ingestors, and parallel verse/surah queries.
//! - [`tafseer::TafseerEngine`]: Multi-tafseer WAL SQLite + FTS5 engine, 20-edition catalog,
//!   compact Ibn Kathir & Quran.com v4 grouped chapter ingestors, and safe HTML/section sanitizer.
//! - [`recommended`]: PR #589 20-language smart content defaults (`ar` -> no translation needed)
//!   and pending download planner.
//! - [`reminders`]: the daily reading and Friday Al-Kahf reminder planner.
//! - [`catalog_data::SYSTEM_PLAYLISTS`]: All 12 curated Bayaan system playlists.

#![deny(clippy::unwrap_used)]

pub mod adhkar;
pub mod catalog_data;
pub mod catalog_sync;
pub mod downloads;
pub mod qcf_fonts;
pub mod reciters;
pub mod recommended;
pub mod reminders;
pub mod settings_metadata;
pub mod tafseer;
pub mod translations;
pub mod widget_car_planner;

pub use adhkar::{
    ADHKAR_DATA_FINGERPRINTS, ADHKAR_DATA_SHA256_V9, ADHKAR_DATA_VERSION,
    ADHKAR_QURAN_MAPPED_ROW_COUNT, ADHKAR_SESSION_MAX_AGE_MS, AdhkarArabicSegment,
    AdhkarAudioAudit, AdhkarAudioRef, AdhkarBroadTag, AdhkarCatalogMeta, AdhkarCategoryGroup,
    AdhkarEngine, AdhkarIllustrationSet, AdhkarIllustrationTheme, AdhkarPeriodSpec,
    AdhkarPlayAllItem, AdhkarPlayAllQueue, AdhkarPlaybackMode, AdhkarPlaybackStatus,
    AdhkarQuranPassages, AdhkarQuranSpan, AdhkarSearchResults, AdhkarSegmentKind,
    AdhkarSessionEvent, AdhkarSessionState, AdhkarSuperCategory, AdhkarTextRange,
    AdhkarTranslationSegment, AdhkarTranslationSegmentKind, BUNDLED_ADHKAR_AUDIO_COUNT,
    BUNDLED_ADHKAR_EVENING_AUDIO_COUNT, BUNDLED_ADHKAR_ILLUSTRATION_COUNT,
    BUNDLED_ADHKAR_REGULAR_AUDIO_COUNT, BUNDLED_EVENING_AUDIO_FILES, BentoColumn, DhikrEntry,
    EVENING_AUDIO_OVERRIDE_COUNT, EVENING_AUDIO_OVERRIDES, EVENING_PERIOD_FEATURED_IDS,
    EVENING_VARIANT_ROW_AUDIO_COUNT, EVENING_VARIANT_ROW_AUDIO_FILES, MORNING_PERIOD_FEATURED_IDS,
    PlayAllButtonState, ResolvedAdhkarAudio, SuperCategoryAdhkar, SuperCategoryDailyProgress,
    SuperCategorySection, adhkar_card_label, adhkar_copy_text, adhkar_data_sha256,
    adhkar_data_version_for_sha256, adhkar_period_spec, adhkar_preview_text, adhkar_quran_spans,
    adhkar_translation_copy_text, all_adhkar_illustration_keys, all_adhkar_illustration_sets,
    all_bundled_adhkar_audio_files, all_quran_mapped_dhikr_ids, clean_adhkar_translation,
    dhikr_count_key, find_quran_passage_ranges, has_bundled_adhkar_audio,
    illustration_key_for_super_category, illustration_set_for_super_category,
    is_adhkar_session_expired, join_quran_span_text, next_adhkar_window_boundary_after_ms,
    next_adhkar_window_boundary_ms, parse_adhkar_arabic_segments, play_all_button_state,
    reduce_adhkar_session, resolve_adhkar_quran_passages, segment_adhkar_translation,
    shorten_category_title, verify_adhkar_v9_fingerprint, widget_adhkar_period,
};
pub use catalog_data::{
    AVAILABLE_TAFASEER, AVAILABLE_TRANSLATIONS, BUNDLED_TRANSLATIONS, RECITER_EN_KEY_TO_AR,
    RECITER_NAMES_AR, SYSTEM_PLAYLISTS, SYSTEM_PLAYLISTS_AR, StaticTafseerEdition,
    StaticTranslationEdition, SystemPlaylistLocalizedMeta, SystemPlaylistSpec,
    estimate_playlist_duration_secs, estimate_surah_duration_secs, system_playlist_arabic_meta,
    system_playlist_by_id, system_playlists_by_column,
};
pub use catalog_sync::{
    BackendKillswitchDecision, CATALOG_API_PAGE_SIZE, CATALOG_FIRST_LOAD_TIMEOUT_MS,
    CATALOG_FOREGROUND_REFRESH_MS, CATALOG_FOREGROUND_RETRY_MS, CATALOG_LAST_SEEN_VERSION_META_KEY,
    CATALOG_POLL_FOREGROUND_DEBOUNCE_MS, CATALOG_POLL_TIMEOUT_MS, CATALOG_REFRESH_TIMEOUT_MS,
    CatalogApiSyncPlan, CatalogPollPlan, CatalogVersionPayload, CatalogVersionPollDecision,
    KILLSWITCH_TIMEOUT_MS, build_reciters_api_page_url, build_reciters_cache_json,
    catalog_api_sync_plan, catalog_numeric_version_is_newer, catalog_poll_plan,
    parse_backend_killswitch_http_response, parse_backend_killswitch_json,
    parse_catalog_version_poll_decision, parse_catalog_version_response_json,
    parse_reciters_api_next_page, sanitize_configured_endpoint, should_poll_catalog_foreground,
};
pub use downloads::{
    ANDROID_BUNDLED_ASSETS_SUBDIR, BULK_DOWNLOAD_CANCEL_POLL_MS, BULK_DOWNLOAD_INTER_DELAY_MS,
    BULK_DOWNLOAD_PROGRESS_THROTTLE_MS, CACHES_DOWNLOADS_SUBDIR, CATALOG_POLL_MIN_INTERVAL_MS,
    CLEAR_PLAYER_CACHE_STORAGE_KEYS, ClearCacheReport, DOWNLOAD_STORE_PROGRESS_THROTTLE_MS,
    DiskStorageBreakdown, DownloadCoordinator, DownloadDeletePlan, DownloadDeleteReport,
    DownloadQueueItem, DownloadRetryPolicy, DownloadsListRow, FormattedStorageBytes,
    IOS_URLSESSION_DOWNLOADS_SUBDIR, LEGACY_TILAWA_MODELS_SUBDIR, PROGRESS_MIN_DELTA_BPS,
    PROGRESS_MIN_INTERVAL_MS, PROTECTED_CACHE_ENTRIES, PinnedAssetSpec, QCF_TOTAL_PAGES,
    QCF_V4_CDN_BASE, QCF_V4_LEGACY_CLEANUP_PATTERN, QCF_V4_LOCAL_SUBDIR, ReciterDownloadsGroup,
    STORAGE_CATEGORIES, STORAGE_COLOR_CACHE, STORAGE_COLOR_DOWNLOADS, STORAGE_COLOR_FREE,
    STORAGE_COLOR_OTHER_APPS, STORAGE_COLOR_UPLOADS, STORAGE_MIN_VISIBLE_SEGMENT_PCT,
    StorageBarSegments, StorageBreakdownPaths, StorageByteUnit, StorageCategoryId,
    StorageCategorySpec, StorageUsageBreakdown, TILAWA_MODELS_SUBDIR, TILAWA_SECOND_LOOK_SPEC,
    TILAWA_V0_MODEL_SPEC, TILAWA_V0_REFERENCE_SPEC, TILAWA_V1_MODEL_SPEC, TILAWA_V1_REFERENCE_SPEC,
    build_downloads_play_all_queue, build_downloads_shuffle_queue,
    build_reciter_downloads_play_all_queue, build_reciter_downloads_queue_from_track,
    build_storage_usage_breakdown, catalog_has_newer_version, clear_cache_directory_resilient,
    clear_cache_directory_safe, commit_staged_file_atomic, compute_cache_storage_bytes,
    compute_downloads_storage_bytes, compute_storage_bar_segments, compute_storage_breakdown,
    crc32_bytes, crc32_file, download_matches_for_playback, download_tracking_id,
    downloads_for_reciter_sorted, execute_download_delete_plan, find_download_for_playback,
    format_storage_bytes, group_downloads_for_view, is_cfnetwork_orphan_filename,
    is_legacy_qcf_font_filename, is_protected_cache_entry, parse_expected_content_length,
    part_staging_path, plan_bulk_surah_downloads, plan_clear_cache_directory,
    plan_clear_cache_directory_with_exclusions, plan_delete_all_downloads,
    plan_delete_download_track, plan_delete_reciter_downloads, plan_qcf_font_batch,
    plan_qcf_font_download, plan_surah_download, plan_tafseer_chapter_download,
    plan_tilawa_asset_download, plan_tilawa_v1_bundle, plan_timestamps_download,
    plan_translation_download, qcf_v4_cdn_url, qcf_v4_relative_path,
    reconcile_downloaded_surah_path, records_with_files_gone, resolve_documents_relative_path,
    sha256_hex_bytes, sha256_hex_file, should_poll_catalog, verify_staged_file,
};
pub use qcf_fonts::{
    QCF_MIN_VALID_FONT_BYTES, QCF_TYPEFACE_LRU_CAPACITY, QcfCacheStats, QcfFontCacheVariant,
    QcfFontManager, QcfLegacyCleanupPlan, QcfLegacyCleanupReport, QcfPageReadiness, QcfTypefaceKey,
    commit_staged_qcf_font, is_plausible_sfnt_font, is_qcf_page_ready_on_disk,
    is_v4_page_font_filename, plan_legacy_qcf_cleanup, plan_qcf_neighbor_download_batch,
    plan_qcf_neighbor_prefetch, plan_qcf_page_download, qcf_font_family_for_page,
    qcf_font_part_path_for_page, qcf_font_path_for_page, qcf_fonts_dir, qcf_v4_cdn_base,
    sweep_legacy_qcf_fonts, validate_qcf_page,
};
pub use reciters::{
    ALL_CANONICAL_REWAYAH_SLUGS, AvailableRewayatChip, BAYAAN_API_BASE_URL,
    BAYAAN_CAR_SURAH_ARTWORK_BASE, BAYAAN_TIMESTAMPS_CDN_BASE, BUILT_IN_DEFAULT_RECITER_ID,
    BrowseRecitersFilter, CANONICAL_REWAYAT_REGISTRY, CanonicalRewayahInfo, CatalogReciter,
    CatalogRewayahStream, QIRAAT_TEACHERS, QURANCDN_WBW_AUDIO_BASE, QiraatTeacherInfo,
    RECITER_MERGES, ReciterArtwork, ReciterBrowseSortMode, ReciterCatalog, ReciterCollectionKind,
    ReciterFilter, ReciterMerge, ReciterSortOrder, ResolvedRewayatTeacherStudent,
    RewayahCatalogSummary, SEARCH_FEATURED_RECITER_NAMES, SituationalSurahPrompt,
    TIMESTAMP_DATA_VERSION, VerseAudioSource, audio_file_cache_version, best_rewayah_for_surahs,
    build_surah_audio_url, canonical_reciter_id, canonical_reciter_slug, car_surah_artwork_url,
    fold_merged_reciters, format_reciter_asset_slug, offline_surah_filename, qiraat_person_label,
    qiraat_teachers, reciter_arabic_name_by_id, reciter_arabic_name_for, reciter_display_name,
    remap_merged_reciter_json, remap_merged_reciter_json_with, remap_merged_reciter_value,
    remap_merged_reciter_value_with, resolve_rewayah_id_from_name, resolve_rewayat_entry,
    resolve_rewayat_input, resolve_rewayat_teacher_student, situational_surah_for_time,
    sort_reciters_by_name, sort_rewayat_for_profile, surah_of_the_day, timestamps_cdn_url,
    verse_audio_url, wbw_word_audio_url,
};
pub use recommended::{
    ALL_SURAHS_GRADIENT_PALETTE, ALL_SURAHS_HERO_DEFAULT_SEED_ID, ActiveAdhkarSessionSummary,
    AllSurahsHeroCard, BROWSE_ALL_HERO_TILE_COLORS, BUNDLED_TAFSEER_ID, BayaanNowMode,
    BrowseAllHeroCard, ContinueReadingHeroCard, ContinueReadingState, DEFAULT_HOME_ROW_CONFIG,
    DEFAULT_TRANSLATION_ID, HERO_THEMES, HOME_SHELF_COUNT, HeroColorTheme, HomeCardAction,
    HomeCardActionId, HomeCardOptionsInput, HomeCardOptionsPlan, HomeCardVariant, HomeFeed,
    HomeFeedOptions, HomeHeroBundle, HomePinnedItem, HomePinnedKind, HomeRecentActivityItem,
    HomeRewayahCard, HomeRowConfigEntry, HomeShelf, HomeShelfAction, HomeShelfCardMetrics,
    HomeShelfKind, HomeShelfVariant, HomeSituationalContext, HomeSituationalSurah,
    HomeSystemPlaylist, IpadShelfLayout, LastCompletedRecitation, LocalDayPart,
    MAX_SITUATIONAL_PICKS, NEW_TO_QURAN_MAX_OPENS, PendingRecommendedDownloads,
    RANDOM_RECITATION_DEFAULT_PICKS, RECOMMENDED_CONTENT_BY_LANGUAGE, RandomRecitationHeroCard,
    RandomRecitationPick, RecommendedLanguageContent, SURAH_MESH_PALETTES, SavedAdhkarHeroCard,
    SituationalPick, SituationalPickTarget, StaticHeroColorTheme, StaticSurahMeshPalette,
    SurahMeshPalette, bayaan_now_mode_for_time, build_hero_bundle, build_home_feed,
    build_situational_picks, compute_ipad_shelf_layout, default_active_tafseer,
    default_active_translations, format_remaining_time, get_home_feed, is_bundled_translation,
    is_recommended_tafseer, is_recommended_translation, is_valid_recent_track,
    last_read_surah_for_page, mesh_palette_for_key, mesh_palette_for_surah,
    mesh_palette_for_surah_hero, pending_recommended_downloads, pick_hero_theme,
    pick_random_recitations, recommended_content_for_language, resolve_home_card_options,
    seeded_shuffle, situational_adhkar_order_for_time, situational_system_playlist_order,
    static_hero_theme, surah_of_the_day_for_time,
};
pub use reminders::{
    PlannedReminder, REMINDER_ACTIVE_DAYS_PREF_KEY, REMINDER_DAILY_DAYS_AHEAD,
    REMINDER_FRIDAYS_AHEAD, REMINDER_ID_PREFIX, REMINDER_PREFERENCES_PREF_KEY, ReminderKind,
    ReminderNotification, ReminderPreferences, ReminderSync, ScheduledReminder, is_minute_of_day,
    plan_reminders, read_or_listened_on, reminder_link, sync_reminders, with_active_day,
};
pub use settings_metadata::{
    ABOUT_COMING_SOON_KEYS, ABOUT_FEATURE_KEYS, ANALYTICS_CONSENT_STORAGE_KEY,
    ANALYTICS_OPT_OUT_DEFAULT, AnalyticsConsentPolicy, AnalyticsLifecycleEvent,
    AnalyticsLifecycleTracker, AppLifecycleState, BAYAAN_ANDROID_BUNDLE_ID,
    BAYAAN_ANDROID_REVIEW_URL, BAYAAN_ANDROID_STORE_FALLBACK_URL, BAYAAN_APP_NAME, BAYAAN_APP_SLUG,
    BAYAAN_APP_STORE_ID, BAYAAN_GITHUB_URL, BAYAAN_IOS_BUNDLE_ID, BAYAAN_IOS_REVIEW_URL,
    BAYAAN_IOS_STORE_FALLBACK_URL, BAYAAN_PRIVACY_URL, BAYAAN_SHARE_BASE_URL, BAYAAN_SUPPORT_URL,
    BAYAAN_TERMS_URL, BAYAAN_URL_SCHEME, CHANGELOG_DISPLAY_SECTIONS, CHANGELOG_JSON_SHA256,
    CHANGELOG_RELEASE_COUNT, CHANGELOG_RELEASE_SUMMARIES, CHANGELOG_RELEASES_JSON,
    CHANGELOG_RENDERS_TECHNICAL_SECTION, CREDITS_ITEM_COUNT, CREDITS_SECTION_COUNT,
    CREDITS_SECTIONS, ChangelogHighlight, ChangelogRelease, ChangelogReleaseSummary,
    ChangelogSectionDisplaySpec, CreditItemSpec, CreditSectionSpec, CreditTitle,
    ERROR_BOUNDARY_MAX_SESSION_RETRIES, ExternalLinkKind, ExternalLinkSpec, FullChangelogDetails,
    HAS_RATED_STORAGE_KEY, LAST_SEEN_VERSION_STORAGE_KEY, POSTHOG_FLUSH_AT,
    POSTHOG_FLUSH_INTERVAL_MS, POSTHOG_HOST, POSTHOG_SUPER_PROPERTY_PLATFORM,
    SENTRY_AUTO_SESSION_TRACKING, SENTRY_TRACES_SAMPLE_RATE, SETTINGS_DEFAULT_ROUTE,
    SETTINGS_EXTERNAL_LINKS, SETTINGS_EXTERNAL_LINKS_COUNT, SETTINGS_LIST_WIDTH,
    SETTINGS_PAGE_MAX_WIDTH, SETTINGS_SPLIT_MIN_WIDTH, SETTINGS_SUBPAGE_ROUTES, SemVer,
    SettingsSplitNavAction, TargetPlatform, WHATS_NEW_FIRST_LAUNCH_PAGES, WHATS_NEW_PAGES,
    WHATS_NEW_PRESENTATION_DELAY_MS, WHATS_NEW_TOTAL_PAGES, WHATS_NEW_UPDATE_ONLY_PAGES,
    WhatsNewLaunchDecision, WhatsNewPageSpec, can_open_app_store_for_review, changelog_releases,
    compare_semver, credits_sections, evaluate_whats_new_launch, external_link_by_id,
    filter_whats_new_pages, is_external_settings_item, is_minor_or_major_update,
    is_settings_split_view_active, latest_changelog_release, missed_changelog_releases,
    parse_normalized_semver, plan_settings_split_nav, resolve_external_link_urls,
    selected_settings_route, sentry_release_tag, total_credits_items,
};
pub use tafseer::{
    BUNDLED_IBN_KATHIR_AUTHOR, BUNDLED_IBN_KATHIR_COMPACT_ASSET, BUNDLED_IBN_KATHIR_COMPACT_BYTES,
    BUNDLED_IBN_KATHIR_COMPACT_GROUP_COUNT, BUNDLED_IBN_KATHIR_COMPACT_SHA256,
    BUNDLED_IBN_KATHIR_ID, BUNDLED_IBN_KATHIR_LANGUAGE, BUNDLED_IBN_KATHIR_NAME,
    QURAN_COM_API_BASE, RTL_TAFSEER_LANGUAGES, STATIC_TAFASEER_COUNT, STATIC_TAFASEER_LANGUAGES,
    SanitizedTafseer, TafseerCatalogEntry, TafseerEditionMeta, TafseerEngine, TafseerInlineSpan,
    TafseerSearchHit, TafseerSectionNode, TafseerSpanKind, TafseerVerseInput, VerseTafseer,
    bundled_ibn_kathir_meta, default_translations_tab_is_tafseer, parse_tafseer_sections,
    quran_com_chapter_tafseer_url, quran_com_tafsirs_url, resolve_tafseer_fallback_after_delete,
    sanitize_tafseer_html,
};
pub use translations::{
    ALQURAN_CLOUD_API_BASE, BUNDLED_TRANSLATIONS_COUNT, DELETE_ACTIVE_TRANSLATION_FALLBACK_ID,
    EditionInstallState, RTL_TRANSLATION_LANGUAGES, STATIC_REMOTE_TRANSLATION_LANGUAGES_COUNT,
    STATIC_REMOTE_TRANSLATIONS_COUNT, SurahVerseTranslations, TranslationCatalogEntry,
    TranslationEditionMeta, TranslationEngine, TranslationSearchHit, TranslationVerseInput,
    VerseTranslation, alquran_cloud_download_url, alquran_cloud_editions_url,
    capitalize_language_code_fallback, direction_for_language,
    english_translation_language_display_name, is_translation_deletable,
    normalize_language_sort_key, resolve_translation_fallback_after_delete,
    sort_translation_language_codes_by_display_name, sort_translation_language_codes_for_picker,
    static_translation_language_codes, strip_translation_markup,
};
pub use translations::{
    footnotes_of_verse, is_qf_translation_id, native_translation_id,
    normalize_qf_translation_markup, translation_language_code,
};
