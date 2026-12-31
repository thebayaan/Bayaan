//! Data behind the settings screens: storage, themes, credits, changelog and analytics.

use std::path::Path;

use bayaan_content::downloads::{
    CLEAR_PLAYER_CACHE_STORAGE_KEYS, LEGACY_TILAWA_MODELS_SUBDIR, STORAGE_CATEGORIES,
    StorageBreakdownPaths, TILAWA_MODELS_SUBDIR, build_storage_usage_breakdown,
    clear_cache_directory_resilient, compute_storage_bar_segments,
    compute_storage_breakdown as content_compute_storage_breakdown, format_storage_bytes,
    plan_clear_cache_directory_with_exclusions,
};
use bayaan_content::settings_metadata::{
    ABOUT_COMING_SOON_KEYS, ABOUT_FEATURE_KEYS, ANALYTICS_CONSENT_STORAGE_KEY,
    ANALYTICS_OPT_OUT_DEFAULT, AnalyticsConsentPolicy, AnalyticsLifecycleTracker,
    BAYAAN_ANDROID_BUNDLE_ID, BAYAAN_APP_NAME, BAYAAN_APP_STORE_ID, BAYAAN_GITHUB_URL,
    BAYAAN_IOS_BUNDLE_ID, BAYAAN_PRIVACY_URL, BAYAAN_SHARE_BASE_URL, BAYAAN_SUPPORT_URL,
    BAYAAN_TERMS_URL, BAYAAN_URL_SCHEME, CHANGELOG_DISPLAY_SECTIONS, CREDITS_SECTIONS,
    ERROR_BOUNDARY_MAX_SESSION_RETRIES, POSTHOG_FLUSH_AT, POSTHOG_FLUSH_INTERVAL_MS, POSTHOG_HOST,
    POSTHOG_SUPER_PROPERTY_PLATFORM, SENTRY_AUTO_SESSION_TRACKING, SENTRY_TRACES_SAMPLE_RATE,
    SETTINGS_DEFAULT_ROUTE, SETTINGS_EXTERNAL_LINKS, SETTINGS_LIST_WIDTH, SETTINGS_PAGE_MAX_WIDTH,
    SETTINGS_SPLIT_MIN_WIDTH, SETTINGS_SUBPAGE_ROUTES, WHATS_NEW_PAGES,
    can_open_app_store_for_review, changelog_releases, evaluate_whats_new_launch,
    filter_whats_new_pages, is_settings_split_view_active, latest_changelog_release,
    missed_changelog_releases, plan_settings_split_nav, resolve_external_link_urls,
    selected_settings_route, sentry_release_tag,
};
use bayaan_content::tafseer::{
    BUNDLED_IBN_KATHIR_AUTHOR, BUNDLED_IBN_KATHIR_COMPACT_ASSET, BUNDLED_IBN_KATHIR_COMPACT_BYTES,
    BUNDLED_IBN_KATHIR_COMPACT_GROUP_COUNT, BUNDLED_IBN_KATHIR_COMPACT_SHA256,
    BUNDLED_IBN_KATHIR_ID, BUNDLED_IBN_KATHIR_LANGUAGE, BUNDLED_IBN_KATHIR_NAME,
    STATIC_TAFASEER_LANGUAGES, default_translations_tab_is_tafseer,
    resolve_tafseer_fallback_after_delete,
};
use bayaan_content::translations::{
    capitalize_language_code_fallback, direction_for_language, is_translation_deletable,
    resolve_translation_fallback_after_delete,
};
use bayaan_db::WHATS_NEW_LAST_SEEN_VERSION_KEY;
use bayaan_i18n::{LocaleStore, language_config, localize_digits};
use bayaan_models::{
    BayaanError, LanguageCode, READING_THEME_PREVIEW_SURAH, READING_THEME_PREVIEW_VERSE_COUNT,
    ReadingThemeDef, ReadingThemeMode, RewayahId, TextDirection, VerseKey,
    needs_dark_chip_subtle_border, paired_reading_theme_id, reading_theme_english_label,
    switch_reading_theme_mode,
};

use crate::engine::{BayaanEngine, read_lock, read_verse_words_with_script_fallback};
use crate::types::{
    FfiAboutSettingsMetadata, FfiAnalyticsLifecycleStep, FfiAnalyticsPolicyStatus,
    FfiAppLifecycleState, FfiBundledIbnKathirMeta, FfiChangelogRelease,
    FfiChangelogSectionDisplaySpec, FfiClearCacheReport, FfiCreditSectionSpec, FfiExternalLinkKind,
    FfiExternalLinkSpec, FfiFormattedStorageBytes, FfiReadingThemePreviewContent,
    FfiResolvedExternalLinkUrls, FfiSettingsSplitNavAction, FfiStorageCategorySpec,
    FfiStoragePaths, FfiStorageUsageSummary, FfiTargetPlatform, FfiTelemetryConfig,
    FfiWhatsNewLaunchDecision, FfiWhatsNewPageSpec,
};

#[uniffi::export]
impl BayaanEngine {
    /// Lists top-level cache entries eligible for deletion while protecting all 6
    /// `PROTECTED_CACHE_ENTRIES`, `"bayaan_data"`, and optional `bundled_assets_dir`.
    pub fn plan_clear_cache_directory_with_exclusions(
        &self,
        caches_dir: String,
        bundled_assets_dir: Option<String>,
    ) -> Vec<String> {
        plan_clear_cache_directory_with_exclusions(
            Path::new(&caches_dir),
            bundled_assets_dir.as_deref().map(Path::new),
        )
    }

    /// Clears non-protected entries inside `caches_dir` with per-entry error resilience,
    /// preserving all 6 `PROTECTED_CACHE_ENTRIES`, `"bayaan_data"`, and `bundled_assets_dir`.
    pub fn clear_cache_directory_resilient(
        &self,
        caches_dir: String,
        bundled_assets_dir: Option<String>,
    ) -> FfiClearCacheReport {
        clear_cache_directory_resilient(
            Path::new(&caches_dir),
            bundled_assets_dir.as_deref().map(Path::new),
        )
        .into()
    }

    /// Returns the 5 ordered Storage Manager category descriptors (colors & i18n keys).
    pub fn storage_categories(&self) -> Vec<FfiStorageCategorySpec> {
        STORAGE_CATEGORIES.iter().map(Into::into).collect()
    }

    /// Returns the 4 player cache storage keys cleared alongside cache deletion.
    pub fn storage_clear_player_cache_keys(&self) -> Vec<String> {
        CLEAR_PLAYER_CACHE_STORAGE_KEYS
            .iter()
            .map(|s| (*s).to_owned())
            .collect()
    }

    /// Formats `bytes` into base-1024 value + unit i18n key using `language`'s decimal separator
    /// (defaults to the active UI language when `None`).
    pub fn format_storage_bytes(
        &self,
        bytes: u64,
        language: Option<LanguageCode>,
    ) -> FfiFormattedStorageBytes {
        let lang = language.unwrap_or_else(|| self.current_language());
        let cfg = language_config(lang);
        let formatted = format_storage_bytes(bytes, cfg.decimal_separator);
        FfiFormattedStorageBytes {
            value: localize_digits(lang, &formatted.value),
            unit: formatted.unit.into(),
            unit_i18n_key: formatted.unit_i18n_key.to_owned(),
        }
    }

    /// Computes the complete Storage Manager summary (`disk`, 5-category `usage`, and 5-segment
    /// stacked-bar `segments`) in pure Rust (`M8-M1`), ensuring `usage.downloads_bytes` strictly
    /// equals `disk.surah_audio_bytes` (never adding `disk.qcf_fonts_bytes`).
    pub fn storage_usage_summary_for_device(
        &self,
        paths: FfiStoragePaths,
        device_total_bytes: u64,
        device_free_bytes: u64,
    ) -> FfiStorageUsageSummary {
        let disk = content_compute_storage_breakdown(&StorageBreakdownPaths {
            documents_dir: Path::new(&paths.documents_dir),
            caches_dir: paths.caches_dir.as_deref().map(Path::new),
            sqlite_dir: paths.sqlite_dir.as_deref().map(Path::new),
            bundled_assets_dir: paths.bundled_assets_dir.as_deref().map(Path::new),
        });
        let usage = build_storage_usage_breakdown(&disk, device_total_bytes, device_free_bytes);
        let segments = compute_storage_bar_segments(&usage);
        FfiStorageUsageSummary {
            disk: disk.into(),
            usage: usage.into(),
            segments: segments.into(),
            tilawa_models_subdir: TILAWA_MODELS_SUBDIR.to_owned(),
            legacy_tilawa_models_subdir: LEGACY_TILAWA_MODELS_SUBDIR.to_owned(),
        }
    }

    // ════════════════════════════════════════════════════════════════════════
    // M8: Translations (117+2), Tafaseer (20+Ibn Kathir) & Reading Themes (14)
    // ════════════════════════════════════════════════════════════════════════

    /// Returns `true` when a translation edition can be deleted (`false` for bundled `saheeh`/`clear-quran`).
    pub fn is_translation_deletable(&self, edition_id: String) -> bool {
        is_translation_deletable(&edition_id)
    }

    /// Resolves the active translation fallback after deleting `deleted_id` (falls back to `"clear-quran"`).
    pub fn resolve_translation_fallback_after_delete(
        &self,
        active_id: String,
        deleted_id: String,
    ) -> String {
        resolve_translation_fallback_after_delete(&active_id, &deleted_id)
    }

    /// Returns language codes sorted for the Translations language picker (`"en"` pinned first,
    /// remaining codes sorted alphabetically by their localized display name in the active UI
    /// language (`M8-M5`)). When `codes` is `None`, returns all 48 static translation languages.
    pub fn translation_language_codes_for_picker(&self, codes: Option<Vec<String>>) -> Vec<String> {
        self.sort_translation_codes_for_language(codes, self.current_language())
    }

    /// Returns language codes sorted for the Translations language picker in an explicit
    /// `language` (`"en"` pinned first, remaining sorted by localized display name in `language`).
    pub fn translation_language_codes_for_picker_in_language(
        &self,
        codes: Option<Vec<String>>,
        language: LanguageCode,
    ) -> Vec<String> {
        self.sort_translation_codes_for_language(codes, language)
    }

    /// Resolves the localized display name (`home:languages.{code}`) for a translation language
    /// code in `language` (defaults to active UI language when `None`), falling back to a
    /// capitalized code (`TranslationsContent.tsx:170-175`).
    pub fn translation_language_display_name(
        &self,
        code: String,
        language: Option<LanguageCode>,
    ) -> String {
        let clean = code.trim().to_ascii_lowercase();
        if clean.is_empty() {
            return String::new();
        }
        let target_lang = language.unwrap_or_else(|| self.current_language());
        let key = format!("home:languages.{clean}");
        let translated = if target_lang == self.current_language() {
            read_lock(&self.locales, "locales")
                .map(|g| g.t(&key))
                .unwrap_or_else(|_| key.clone())
        } else {
            LocaleStore::bundled_en_ar(target_lang).t(&key)
        };
        if translated != key && !translated.trim().is_empty() {
            translated
        } else {
            capitalize_language_code_fallback(&clean)
        }
    }

    /// Returns rewayah-authentic Basmala and Surah 114 (An-Nas) preview verses (`114:1..=114:6`)
    /// for the Reading Theme live preview card (`M8-M4`), falling back to canonical Uthmani Hafs
    /// text when Mushaf SQLite is not mounted.
    pub fn reading_theme_preview_content(
        &self,
        rewayah: RewayahId,
    ) -> FfiReadingThemePreviewContent {
        let _ = self.ensure_mushaf();
        let loaded = read_lock(&self.mushaf, "mushaf").ok().and_then(|guard| {
            let engine = guard.as_ref()?;
            let basmala = engine.rewayah_basmala_text(rewayah, Some(READING_THEME_PREVIEW_SURAH));
            let mut verses = Vec::with_capacity(usize::from(READING_THEME_PREVIEW_VERSE_COUNT));
            for ayah in 1..=READING_THEME_PREVIEW_VERSE_COUNT {
                let vk = VerseKey::new(READING_THEME_PREVIEW_SURAH, ayah).ok()?;
                let words = read_verse_words_with_script_fallback(engine, rewayah, vk).ok()?;
                let verse_text: String = words
                    .into_iter()
                    .filter(|w| !w.text.trim().is_empty())
                    .map(|w| w.text)
                    .collect::<Vec<_>>()
                    .join(" ");
                if verse_text.trim().is_empty() {
                    return None;
                }
                verses.push(verse_text);
            }
            if basmala.trim().is_empty()
                || verses.len() != usize::from(READING_THEME_PREVIEW_VERSE_COUNT)
            {
                return None;
            }
            Some((basmala, verses))
        });

        match loaded {
            Some((basmala, verses)) => {
                let joined_verses_text = verses.join(" ");
                FfiReadingThemePreviewContent {
                    rewayah,
                    surah_number: READING_THEME_PREVIEW_SURAH,
                    basmala,
                    verses,
                    joined_verses_text,
                    is_rewayah_authentic: true,
                }
            }
            None => {
                let verses: Vec<String> = FALLBACK_PREVIEW_AN_NAS_VERSES
                    .iter()
                    .map(|s| (*s).to_owned())
                    .collect();
                let joined_verses_text = verses.join(" ");
                FfiReadingThemePreviewContent {
                    rewayah,
                    surah_number: READING_THEME_PREVIEW_SURAH,
                    basmala: FALLBACK_PREVIEW_BASMALA.to_owned(),
                    verses,
                    joined_verses_text,
                    is_rewayah_authentic: false,
                }
            }
        }
    }

    /// Returns canonical metadata & pinned SHA-256 for the bundled Ibn Kathir compact Tafseer (`169`).
    pub fn bundled_ibn_kathir_meta(&self) -> FfiBundledIbnKathirMeta {
        FfiBundledIbnKathirMeta {
            identifier: BUNDLED_IBN_KATHIR_ID.to_owned(),
            name: BUNDLED_IBN_KATHIR_NAME.to_owned(),
            author_name: BUNDLED_IBN_KATHIR_AUTHOR.to_owned(),
            language: BUNDLED_IBN_KATHIR_LANGUAGE.to_owned(),
            compact_asset_path: BUNDLED_IBN_KATHIR_COMPACT_ASSET.to_owned(),
            compact_group_count: BUNDLED_IBN_KATHIR_COMPACT_GROUP_COUNT as u32,
            compact_bytes: BUNDLED_IBN_KATHIR_COMPACT_BYTES,
            compact_sha256: BUNDLED_IBN_KATHIR_COMPACT_SHA256.to_owned(),
        }
    }

    /// Resolves the active Tafseer fallback after deleting `deleted_id`.
    pub fn resolve_tafseer_fallback_after_delete(
        &self,
        active_id: Option<String>,
        deleted_id: String,
        remaining_downloaded_ids: Vec<String>,
    ) -> Option<String> {
        let refs: Vec<&str> = remaining_downloaded_ids
            .iter()
            .map(String::as_str)
            .collect();
        resolve_tafseer_fallback_after_delete(active_id.as_deref(), &deleted_id, &refs)
    }

    /// Returns `true` when the Translations & Tafaseer screen should default to the Tafaseer tab
    /// (Arabic UI opens directly on Tafaseer).
    pub fn default_translations_tab_is_tafseer(&self, lang: LanguageCode) -> bool {
        default_translations_tab_is_tafseer(lang)
    }

    /// Returns the 6 static Tafseer language labels (`["Arabic", "English", ...]`).
    pub fn tafseer_static_languages(&self) -> Vec<String> {
        STATIC_TAFASEER_LANGUAGES
            .iter()
            .map(|s| (*s).to_owned())
            .collect()
    }

    /// Resolves text direction (`Ltr`/`Rtl`) for a translation or tafseer language code/name.
    pub fn direction_for_content_language(&self, language: String) -> TextDirection {
        direction_for_language(&language)
    }

    /// Returns the positional Light<->Dark paired reading theme ID for `id` (if valid).
    pub fn paired_reading_theme_id(&self, id: String) -> Option<String> {
        paired_reading_theme_id(&id).map(str::to_owned)
    }

    /// Switches `current_id` to its paired counterpart in `target_mode` (7 Light <-> 7 Dark).
    pub fn switch_reading_theme_mode(
        &self,
        current_id: String,
        target_mode: ReadingThemeMode,
    ) -> ReadingThemeDef {
        switch_reading_theme_mode(&current_id, target_mode)
    }

    /// Returns `true` when a dark reading-theme preview chip needs a subtle outline border
    /// (RGB channel sum `< 120`).
    pub fn needs_dark_chip_subtle_border(&self, background_argb: u32) -> bool {
        needs_dark_chip_subtle_border(background_argb)
    }

    /// Returns the canonical English label for reading theme `id`.
    pub fn reading_theme_english_label(&self, id: String) -> Option<String> {
        reading_theme_english_label(&id).map(str::to_owned)
    }

    // ════════════════════════════════════════════════════════════════════════
    // M8: Settings Metadata (Links, Credits, Changelog, WhatsNew, Privacy, About)
    // ════════════════════════════════════════════════════════════════════════

    /// Returns all 6 canonical external Settings links (`rateApp`, `featureRequest`, `support`,
    /// `github`, `terms`, `privacy`).
    pub fn settings_external_links(&self) -> Vec<FfiExternalLinkSpec> {
        SETTINGS_EXTERNAL_LINKS.iter().map(Into::into).collect()
    }

    /// Resolves `(primary_url, fallback_url, marks_as_rated_before_open)` for `kind` on `platform`.
    pub fn settings_resolve_external_link_urls(
        &self,
        kind: FfiExternalLinkKind,
        platform: FfiTargetPlatform,
    ) -> FfiResolvedExternalLinkUrls {
        let domain_kind = kind.into();
        let (primary, fallback) = resolve_external_link_urls(domain_kind, platform.into());
        FfiResolvedExternalLinkUrls {
            primary_url: primary.to_owned(),
            fallback_url: fallback.map(str::to_owned),
            marks_as_rated_before_open: matches!(kind, FfiExternalLinkKind::RateApp),
        }
    }

    /// Returns `true` when the platform can open the store review page (`reviewUtils.ts`).
    pub fn settings_can_open_app_store_for_review(
        &self,
        platform: FfiTargetPlatform,
        app_store_id: Option<String>,
    ) -> bool {
        can_open_app_store_for_review(platform.into(), app_store_id.as_deref())
    }

    /// Returns all 6 canonical Credits sections (26 total items).
    pub fn settings_credits_sections(&self) -> Vec<FfiCreditSectionSpec> {
        CREDITS_SECTIONS.iter().map(Into::into).collect()
    }

    /// Returns all 5 canonical Changelog releases (`v2.3`..`v1.3`).
    pub fn settings_changelog_releases(&self) -> Result<Vec<FfiChangelogRelease>, BayaanError> {
        Ok(changelog_releases()?.into_iter().map(Into::into).collect())
    }

    /// Returns the latest Changelog release (`v2.3` "Wherever You Are").
    pub fn settings_latest_changelog_release(&self) -> Result<FfiChangelogRelease, BayaanError> {
        Ok(latest_changelog_release()?.into())
    }

    /// Returns missed Changelog releases (`last_seen < version <= current_version`), newest first.
    pub fn settings_missed_changelog_releases(
        &self,
        last_seen_version: Option<String>,
        current_version: String,
    ) -> Result<Vec<FfiChangelogRelease>, BayaanError> {
        Ok(
            missed_changelog_releases(last_seen_version.as_deref(), &current_version)?
                .into_iter()
                .map(Into::into)
                .collect(),
        )
    }

    /// Returns the 3 user-facing Changelog section descriptors (`features`, `improvements`, `fixes`).
    pub fn settings_changelog_display_sections(&self) -> Vec<FfiChangelogSectionDisplaySpec> {
        CHANGELOG_DISPLAY_SECTIONS.iter().map(Into::into).collect()
    }

    /// Returns all 21 `WhatsNewOnboarding` pages (`14` first-launch + `7` update-only).
    pub fn settings_whats_new_all_pages(&self) -> Vec<FfiWhatsNewPageSpec> {
        WHATS_NEW_PAGES.iter().map(Into::into).collect()
    }

    /// Filters `WhatsNewOnboarding` pages for `last_seen_version` (`None` -> 14 first-launch pages).
    pub fn settings_whats_new_filter_pages(
        &self,
        last_seen_version: Option<String>,
    ) -> Vec<FfiWhatsNewPageSpec> {
        filter_whats_new_pages(last_seen_version.as_deref())
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Evaluates launch-time `WhatsNewModal` gating for explicit `(last_seen_version, current_version)`.
    pub fn settings_evaluate_whats_new_launch(
        &self,
        last_seen_version: Option<String>,
        current_version: String,
    ) -> FfiWhatsNewLaunchDecision {
        evaluate_whats_new_launch(last_seen_version.as_deref(), &current_version).into()
    }

    /// Evaluates launch-time `WhatsNewModal` gating using `UserDb`'s persisted last-seen version.
    pub fn settings_evaluate_whats_new_for_current_user(
        &self,
        current_version: String,
    ) -> Result<FfiWhatsNewLaunchDecision, BayaanError> {
        let last_seen = self
            .user_db
            .get_user_meta(WHATS_NEW_LAST_SEEN_VERSION_KEY)?;
        Ok(evaluate_whats_new_launch(last_seen.as_deref(), &current_version).into())
    }

    /// Evaluates PostHog & Sentry fail-closed consent gates (`analyticsConsentStore.ts`).
    pub fn settings_evaluate_analytics_policy(
        &self,
        build_analytics_enabled: bool,
        has_hydrated: bool,
        user_analytics_enabled: bool,
        posthog_attached: bool,
    ) -> FfiAnalyticsPolicyStatus {
        let policy = AnalyticsConsentPolicy {
            build_analytics_enabled,
            has_hydrated,
            user_analytics_enabled,
            posthog_attached,
        };
        FfiAnalyticsPolicyStatus {
            is_consent_granted: policy.is_consent_granted(),
            can_capture_posthog: policy.can_capture_posthog(),
            is_ready_to_capture: policy.is_ready_to_capture(),
            is_sentry_enabled: policy.is_sentry_enabled(),
        }
    }

    /// Formats the canonical Sentry release tag (`{app_id}@{semantic_version}+{build_number}`).
    pub fn settings_sentry_release_tag(
        &self,
        app_id: String,
        semantic_version: String,
        build_number: String,
    ) -> String {
        sentry_release_tag(&app_id, &semantic_version, &build_number)
    }

    /// Returns canonical PostHog, Sentry, and ErrorBoundary telemetry configuration (`M8-B2`).
    pub fn settings_telemetry_config(&self) -> FfiTelemetryConfig {
        FfiTelemetryConfig {
            posthog_host: POSTHOG_HOST.to_owned(),
            posthog_flush_at: POSTHOG_FLUSH_AT,
            posthog_flush_interval_ms: POSTHOG_FLUSH_INTERVAL_MS,
            posthog_platform: POSTHOG_SUPER_PROPERTY_PLATFORM.to_owned(),
            sentry_traces_sample_rate: SENTRY_TRACES_SAMPLE_RATE,
            sentry_auto_session_tracking: SENTRY_AUTO_SESSION_TRACKING,
            analytics_consent_storage_key: ANALYTICS_CONSENT_STORAGE_KEY.to_owned(),
            analytics_opt_out_default: ANALYTICS_OPT_OUT_DEFAULT,
            error_boundary_max_session_retries: ERROR_BOUNDARY_MAX_SESSION_RETRIES,
        }
    }

    /// Evaluates mount-time `app_opened` gating (suppresses `app_opened` when launched headless
    /// in `.background`, e.g. CarPlay cold launch, and emits on first `.active`) (`M8-B2`).
    pub fn settings_analytics_lifecycle_on_mount(
        &self,
        initial_state: FfiAppLifecycleState,
    ) -> FfiAnalyticsLifecycleStep {
        let model_state: bayaan_content::settings_metadata::AppLifecycleState =
            initial_state.into();
        let mut tracker = AnalyticsLifecycleTracker::new(model_state);
        let emitted = tracker.on_mount(model_state);
        FfiAnalyticsLifecycleStep {
            now_backgrounded: matches!(initial_state, FfiAppLifecycleState::Background),
            emitted_event: emitted.map(Into::into),
        }
    }

    /// Evaluates one OS lifecycle transition for `app_opened` / `app_backgrounded` gating.
    pub fn settings_analytics_lifecycle_transition(
        &self,
        was_backgrounded: bool,
        next_state: FfiAppLifecycleState,
    ) -> FfiAnalyticsLifecycleStep {
        let initial = if was_backgrounded {
            bayaan_content::settings_metadata::AppLifecycleState::Background
        } else {
            bayaan_content::settings_metadata::AppLifecycleState::Active
        };
        let mut tracker = AnalyticsLifecycleTracker::new(initial);
        let emitted = tracker.on_state_change(next_state.into());
        let now_backgrounded = match next_state {
            FfiAppLifecycleState::Background => true,
            FfiAppLifecycleState::Active => false,
            FfiAppLifecycleState::Inactive => was_backgrounded,
        };
        FfiAnalyticsLifecycleStep {
            now_backgrounded,
            emitted_event: emitted.map(Into::into),
        }
    }

    /// Returns static brand, About feature/coming-soon keys, subpage routes, and iPad split metrics.
    pub fn settings_about_metadata(&self) -> FfiAboutSettingsMetadata {
        FfiAboutSettingsMetadata {
            app_name: BAYAAN_APP_NAME.to_owned(),
            url_scheme: BAYAAN_URL_SCHEME.to_owned(),
            ios_bundle_id: BAYAAN_IOS_BUNDLE_ID.to_owned(),
            android_bundle_id: BAYAAN_ANDROID_BUNDLE_ID.to_owned(),
            app_store_id: BAYAAN_APP_STORE_ID.to_owned(),
            support_url: BAYAAN_SUPPORT_URL.to_owned(),
            terms_url: BAYAAN_TERMS_URL.to_owned(),
            privacy_url: BAYAAN_PRIVACY_URL.to_owned(),
            github_url: BAYAAN_GITHUB_URL.to_owned(),
            share_base_url: BAYAAN_SHARE_BASE_URL.to_owned(),
            feature_keys: ABOUT_FEATURE_KEYS.iter().map(|s| (*s).to_owned()).collect(),
            coming_soon_keys: ABOUT_COMING_SOON_KEYS
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
            subpage_routes: SETTINGS_SUBPAGE_ROUTES
                .iter()
                .map(|s| (*s).to_owned())
                .collect(),
            split_min_width: SETTINGS_SPLIT_MIN_WIDTH,
            list_width: SETTINGS_LIST_WIDTH,
            page_max_width: SETTINGS_PAGE_MAX_WIDTH,
            default_route: SETTINGS_DEFAULT_ROUTE.to_owned(),
        }
    }

    /// Evaluates the iPad Split-View navigation state machine when picking `target` on `current`.
    pub fn settings_plan_split_nav(
        &self,
        target: String,
        current: String,
    ) -> FfiSettingsSplitNavAction {
        plan_settings_split_nav(&target, &current).into()
    }

    /// Resolves which Settings sidebar row should highlight for `current`.
    pub fn settings_selected_route(&self, current: String) -> String {
        selected_settings_route(&current).to_owned()
    }

    /// Returns `true` when iPad Split-View Settings activates (`is_tablet && width_pt >= 900`).
    pub fn settings_is_split_view_active(&self, is_tablet: bool, width_pt: u32) -> bool {
        is_settings_split_view_active(is_tablet, width_pt)
    }
}

/// Canonical fallback Uthmani Hafs Basmala used only when Mushaf SQLite is not mounted.
const FALLBACK_PREVIEW_BASMALA: &str = "\u{0628}\u{0650}\u{0633}\u{0652}\u{0645}\u{0650} \u{0671}\u{0644}\u{0644}\u{0651}\u{064E}\u{0647}\u{0650} \u{0671}\u{0644}\u{0631}\u{0651}\u{064E}\u{062D}\u{0652}\u{0645}\u{064E}\u{0670}\u{0646}\u{0650} \u{0671}\u{0644}\u{0631}\u{0651}\u{064E}\u{062D}\u{0650}\u{064A}\u{0645}\u{0650}";

/// Canonical fallback Uthmani Hafs Surah 114 (An-Nas) verses 1..=6 used only when Mushaf SQLite
/// is not mounted.
const FALLBACK_PREVIEW_AN_NAS_VERSES: [&str; 6] = [
    "\u{0642}\u{064F}\u{0644}\u{0652} \u{0623}\u{064E}\u{0639}\u{064F}\u{0648}\u{0630}\u{064F} \u{0628}\u{0650}\u{0631}\u{064E}\u{0628}\u{0651}\u{0650} \u{0671}\u{0644}\u{0646}\u{0651}\u{064E}\u{0627}\u{0633}\u{0650} \u{0661}",
    "\u{0645}\u{064E}\u{0644}\u{0650}\u{0643}\u{0650} \u{0671}\u{0644}\u{0646}\u{0651}\u{064E}\u{0627}\u{0633}\u{0650} \u{0662}",
    "\u{0625}\u{0650}\u{0644}\u{064E}\u{0670}\u{0647}\u{0650} \u{0671}\u{0644}\u{0646}\u{0651}\u{064E}\u{0627}\u{0633}\u{0650} \u{0663}",
    "\u{0645}\u{0650}\u{0646} \u{0634}\u{064E}\u{0631}\u{0651}\u{0650} \u{0671}\u{0644}\u{0652}\u{0648}\u{064E}\u{0633}\u{0652}\u{0648}\u{064E}\u{0627}\u{0633}\u{0650} \u{0671}\u{0644}\u{0652}\u{062E}\u{064E}\u{0646}\u{0651}\u{064E}\u{0627}\u{0633}\u{0650} \u{0664}",
    "\u{0671}\u{0644}\u{0651}\u{064E}\u{0630}\u{0650}\u{064A} \u{064A}\u{064F}\u{0648}\u{064E}\u{0633}\u{0652}\u{0648}\u{0650}\u{0633}\u{064F} \u{0641}\u{0650}\u{064A} \u{0635}\u{064F}\u{062F}\u{064F}\u{0648}\u{0631}\u{0650} \u{0671}\u{0644}\u{0646}\u{0651}\u{064E}\u{0627}\u{0633}\u{0650} \u{0665}",
    "\u{0645}\u{0650}\u{0646}\u{064E} \u{0671}\u{0644}\u{0652}\u{062C}\u{0650}\u{0646}\u{0651}\u{064E}\u{0629}\u{0650} \u{0648}\u{064E}\u{0671}\u{0644}\u{0646}\u{0651}\u{064E}\u{0627}\u{0633}\u{0650} \u{0666}",
];

pub(super) fn parse_bool_pref(raw: Option<String>, default: bool) -> bool {
    match raw
        .as_deref()
        .map(str::trim)
        .map(str::to_ascii_lowercase)
        .as_deref()
    {
        Some("false" | "0" | "off" | "no") => false,
        Some("true" | "1" | "on" | "yes") => true,
        _ => default,
    }
}
