//! UniFFI `#[uniffi::export] impl BayaanEngine` methods for Milestones 8 & 9 and Android IRs
//! (`IR-AND-002`, `IR-AND-003`):
//! - **M8 Localization (i18n)**: RTL check, shipped iOS language list, digit-preserving translation
//!   lookups (`t_localized`, `t_with_localized`), system/explicit language preference resolution,
//!   restart policy, Latin letter-spacing, digit/decimal/duration formatting, and EN/AR parity audit.
//! - **M8 Storage Manager (`IR-AND-002`)**: bundled-assets-aware orphan sweep, resilient cache
//!   clearing with exclusions, 5 storage category specs, player cache keys, and localized byte formatting.
//! - **M8 Translations (117 + 2) & Tafaseer (20 + Ibn Kathir compact) & Reading Themes (14)**:
//!   deletability/fallback rules, picker language ordering, bundled Ibn Kathir compact metadata,
//!   default tab selection, and reading-theme pairing/mode switching/dark-chip border predicate.
//! - **M8 Settings Metadata**: 6 External Links, 6 Credits sections / 26 items, 5 Changelog releases
//!   (`v2.3`..`v1.3`), 21 WhatsNewOnboarding pages (14 first-launch + 7 update-only) + semver gating,
//!   Privacy/Analytics policy & lifecycle tracker, About metadata & iPad Split-View nav planner.
//! - **M9 Shell, Deep Links, Widgets, Live Activities, CarPlay & Android Auto (`IR-AND-003`)**:
//!   5 primary tabs (`HIFZ_TAB_ENABLED == false`, zero Khatmah), 32 registered sheets, 15-pattern
//!   canonical Deep-Link / Universal-Link / Widget Command router, widget coverage validation,
//!   reload cascades, interactive Adhkar widget reducer, optimistic Tasbeeh display/append/drain,
//!   CarPlay tab bar planning, Car voice search, artwork URL & download key builders, and coverage check.

use std::collections::{BTreeSet, HashSet};
use std::path::Path;

use bayaan_audio::UnifiedAudioState;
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
    resolve_translation_fallback_after_delete, sort_translation_language_codes_by_display_name,
    static_translation_language_codes,
};
use bayaan_content::widget_car_planner::{
    CarVoiceSurface, HIFZ_TAB_ENABLED, PRIMARY_TABS, REGISTERED_SHEETS,
    WIDGET_ALWAYS_CACHED_SURAHS, WIDGET_COMMAND_MAX_AGE_MS, WidgetThemeMode,
    append_pending_tasbeeh, build_car_surah_artwork_url, build_car_surah_artwork_url_for_style,
    build_deep_link_url, build_universal_link_url, car_download_key, car_next_playback_rate,
    car_voice_search, classify_sheet_id, expand_widget_reload_cascades, is_forbidden_shell_route,
    parse_deep_link, parse_deep_link_with_context, parse_pending_tasbeeh,
    parse_widget_artwork_requests, parse_widget_command, parse_widget_pending_events,
    plan_widget_command_drain, reconcile_pending_widget_tasbeeh_into_db,
    reduce_widget_adhkar_session, resolve_carplay_tab_bar, resolve_widget_adhkar_session,
    rewrite_warm_native_intent, tasbeeh_display_count, validate_car_snapshot_coverage,
    validate_widget_snapshot_coverage, widget_reciter_artwork_filename,
    widget_surah_artwork_filename,
};
use bayaan_db::WHATS_NEW_LAST_SEEN_VERSION_KEY;
use bayaan_i18n::{
    IOS_SHIPPED_LANGUAGES, LanguagePreference, LocaleStore, audit_en_ar_parity,
    default_show_english_reading_aids, default_show_transliteration, format_decimal,
    format_duration, is_rtl_language, language_change_requires_restart, language_config,
    latin_letter_spacing, localize_digits, resolve_language_preference, resolve_shipped_language,
};
use bayaan_models::{
    AudioSourceKind, BayaanError, LanguageCode, MushafLineType, MushafScript, OrphanSweepPlan,
    PlaybackState, READING_THEME_PREVIEW_SURAH, READING_THEME_PREVIEW_VERSE_COUNT, ReadingThemeDef,
    ReadingThemeMode, RewayahId, TextDirection, VerseKey, needs_dark_chip_subtle_border,
    paired_reading_theme_id, reading_theme_english_label, switch_reading_theme_mode,
};

use crate::engine::{BayaanEngine, lock_state, read_lock, read_verse_words_with_script_fallback};
use crate::engine_helpers::{
    FEATURE_WIDGET_ADHKAR_PREF_KEY, FEATURE_WIDGET_BEDTIME_PREF_KEY,
    LEGACY_APPEARANCE_MODE_PREF_KEY, WIDGET_LAST_READ_OPENING_TEXT_META_KEY,
    WidgetSnapshotResolvedContext, adhkar_default_tasbeeh_targets, build_car_snapshot_document,
    build_widget_bundle_snapshot, extract_catalog_adhkar, extract_planner_reciters,
    resolve_default_reciter_id,
};
use crate::m8_m9_types::{
    FfiAboutSettingsMetadata, FfiAnalyticsLifecycleStep, FfiAnalyticsPolicyStatus,
    FfiAppLifecycleState, FfiBundledIbnKathirMeta, FfiCarCoverageReport, FfiCarPlayTabBarPlan,
    FfiCarVoiceMatch, FfiChangelogRelease, FfiChangelogSectionDisplaySpec, FfiClearCacheReport,
    FfiCreditSectionSpec, FfiDeepLinkRoute, FfiExternalLinkKind, FfiExternalLinkSpec,
    FfiFormattedStorageBytes, FfiLanguagePreferenceKind, FfiLocaleParityReport, FfiParsedDeepLink,
    FfiPrimaryTabSpec, FfiReadingThemePreviewContent, FfiRegisteredSheetSpec,
    FfiResolvedExternalLinkUrls, FfiResolvedLanguagePreference, FfiSettingsSplitNavAction,
    FfiSheetClassification, FfiStorageCategorySpec, FfiStorageUsageSummary, FfiTargetPlatform,
    FfiTasbeehReconciliationReport, FfiTelemetryConfig, FfiWhatsNewLaunchDecision,
    FfiWhatsNewPageSpec, FfiWidgetAdhkarPeriodKind, FfiWidgetAdhkarSessionAction,
    FfiWidgetAdhkarSessionState, FfiWidgetAdhkarSessionStep, FfiWidgetArtworkRequests,
    FfiWidgetCommand, FfiWidgetCommandDrainPlan, FfiWidgetCoverageReport, FfiWidgetKind,
    FfiWidgetPendingEvent, FfiWidgetReloadCascadePlan, FfiWidgetSnapshotOptions,
    FfiWidgetTasbeehEntry,
};
use crate::types::{FfiLocalTimeContext, FfiStoragePaths, FfiTranslationParam, FfiUserDataDomain};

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

fn parse_bool_pref(raw: Option<String>, default: bool) -> bool {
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

fn widget_theme_from_appearance_mode(mode: &str) -> WidgetThemeMode {
    match mode.trim().to_ascii_lowercase().as_str() {
        "light" => WidgetThemeMode::Light,
        "dark" => WidgetThemeMode::Dark,
        _ => WidgetThemeMode::System,
    }
}

/// The first six tokens of the page's first verse, its end marker included (RN
/// `openingTextForPage`). No word is left out: where a rewayah ends a verse inside a Hafs verse, one
/// slot holds both the word and the marker.
fn extract_page_opening_text(layout: &bayaan_models::PageLayout) -> String {
    let mut words = layout
        .lines
        .iter()
        .filter(|line| line.line_type == MushafLineType::Ayah)
        .flat_map(|line| &line.words)
        .peekable();
    let Some(first_verse) = words.peek().map(|w| w.verse_key) else {
        return String::new();
    };
    words
        .take_while(|w| w.verse_key == first_verse)
        .flat_map(|w| w.text.split_whitespace())
        .take(6)
        .collect::<Vec<_>>()
        .join(" ")
}

/// The Main player's own state, whichever channel is active.
///
/// [`UnifiedAudioState::playback_state`] describes the active channel. The others pause Main when
/// they start, so handing a copy of the coordinator back to Main reads its paused state.
fn main_playback_state(audio: &UnifiedAudioState) -> PlaybackState {
    let coordinator = audio.coordinator();
    if coordinator.active_source() == Some(AudioSourceKind::Main) {
        return coordinator.playback_state();
    }
    let mut paused_main = coordinator.clone();
    let _ = paused_main.restore_main_paused_lock_screen();
    paused_main.playback_state()
}

impl BayaanEngine {
    /// Builds [`bayaan_content::widget_car_planner::CompleteWidgetBundleSnapshot`] by acquiring
    /// `mushaf`, `reciters`, `adhkar`, and `audio` locks strictly sequentially (never nested) to
    /// guarantee deadlock freedom.
    pub(crate) fn build_complete_widget_bundle_sequential(
        &self,
        time: &FfiLocalTimeContext,
        model: &bayaan_models::LocalTimeContext,
        options: &FfiWidgetSnapshotOptions,
    ) -> Result<bayaan_content::widget_car_planner::CompleteWidgetBundleSnapshot, BayaanError> {
        let _ = self.ensure_reciters();
        let _ = self.ensure_adhkar();
        let _ = self.ensure_mushaf();

        let app_settings = self.get_app_settings().ok();

        // Resolve persisted theme mode (`app:settings:v1.appearance_mode`, falling back to
        // legacy `ui.themeAppearanceMode` preference written by older Swift clients) (`M9-M2`).
        let effective_appearance = app_settings
            .as_ref()
            .map(|s| s.appearance_mode.as_str())
            .filter(|m| !m.eq_ignore_ascii_case("system"))
            .map(str::to_owned)
            .or_else(|| {
                self.user_db
                    .get_preference(LEGACY_APPEARANCE_MODE_PREF_KEY)
                    .ok()
                    .flatten()
            })
            .unwrap_or_else(|| "system".to_owned());
        let theme = widget_theme_from_appearance_mode(&effective_appearance);

        // Resolve last-read page, surah, and opening Arabic text (`M9-M2`). Both readers save the
        // session on every page turn. iOS leaves `reading_progress` at the page the RN migration
        // wrote, so it only stands in until there is a session. Without a saved verse the planner
        // names the surah from the page.
        let mushaf_session = self.get_mushaf_session_state().ok().flatten();
        let last_read = match &mushaf_session {
            Some(session) => Some((session.page, session.last_verse_key)),
            None => self
                .user_db
                .get_reading_progress("default")?
                .map(|p| (p.last_page, p.last_verse_key)),
        };
        let last_read_page = last_read.map(|(page, _)| page);
        let last_read_surah_id = last_read.and_then(|(_, verse)| verse).map(|vk| vk.surah);

        let mut last_read_opening_text = options
            .last_read_opening_text_override
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_owned)
            .unwrap_or_default();

        if last_read_opening_text.is_empty()
            && let Some(page) = last_read_page
        {
            let script = app_settings
                .as_ref()
                .map(|s| s.mushaf_script)
                .or_else(|| mushaf_session.as_ref().map(|s| s.script))
                .unwrap_or(MushafScript::Madani1421);
            let rewayah = app_settings
                .as_ref()
                .map(|s| s.rewayah)
                .or_else(|| mushaf_session.as_ref().map(|s| s.rewayah))
                .unwrap_or(RewayahId::Hafs);

            // Acquire `mushaf` read lock sequentially and drop BEFORE acquiring any other lock.
            let mushaf_extract = {
                let mushaf_guard = read_lock(&self.mushaf, "mushaf")?;
                mushaf_guard.as_ref().and_then(|engine| {
                    engine
                        .get_page(script, rewayah, page)
                        .or_else(|_| {
                            engine.get_page(MushafScript::Madani1421, RewayahId::Hafs, page)
                        })
                        .ok()
                        .map(|layout| extract_page_opening_text(&layout))
                })
            };

            if let Some(opening) = mushaf_extract
                && !opening.is_empty()
            {
                let _ = self
                    .user_db
                    .set_user_meta(WIDGET_LAST_READ_OPENING_TEXT_META_KEY, &opening);
                last_read_opening_text = opening;
            }
            if last_read_opening_text.is_empty()
                && let Ok(Some(cached)) = self
                    .user_db
                    .get_user_meta(WIDGET_LAST_READ_OPENING_TEXT_META_KEY)
            {
                last_read_opening_text = cached;
            }
        }

        // Resolve configurable widget feature flags (`M9-m3`).
        let adhkar_feature_enabled = options.adhkar_feature_enabled.unwrap_or_else(|| {
            parse_bool_pref(
                self.user_db
                    .get_preference(FEATURE_WIDGET_ADHKAR_PREF_KEY)
                    .ok()
                    .flatten(),
                true,
            )
        });
        let bedtime_feature_enabled = options.bedtime_feature_enabled.unwrap_or_else(|| {
            parse_bool_pref(
                self.user_db
                    .get_preference(FEATURE_WIDGET_BEDTIME_PREF_KEY)
                    .ok()
                    .flatten(),
                true,
            )
        });

        let cached_surah_artwork_ids: BTreeSet<u16> = options
            .cached_surah_artwork_ids
            .iter()
            .copied()
            .filter(|&id| (1..=114).contains(&id))
            .collect();
        let cached_reciter_artwork_ids: BTreeSet<String> = options
            .cached_reciter_artwork_ids
            .iter()
            .map(|s| s.trim().to_owned())
            .filter(|s| !s.is_empty())
            .collect();

        let fav_reciter_ids: HashSet<String> = self
            .user_db
            .list_favorite_reciters()?
            .into_iter()
            .map(|f| f.reciter_id)
            .collect();

        let (planner_reciters, default_reciter_id) = {
            let reciters_guard = read_lock(&self.reciters, "reciters")?;
            let picked_id = app_settings
                .as_ref()
                .and_then(|s| s.default_reciter_id.as_deref());
            (
                extract_planner_reciters(reciters_guard.as_ref(), &fav_reciter_ids),
                resolve_default_reciter_id(reciters_guard.as_ref(), picked_id),
            )
        };
        let catalog_adhkar = {
            let adhkar_guard = read_lock(&self.adhkar, "adhkar")?;
            extract_catalog_adhkar(adhkar_guard.as_ref())
        };
        let (audio_snapshot, main_queue, main_playback) = {
            let audio_guard = lock_state(&self.audio, "audio")?;
            (
                audio_guard.snapshot(),
                audio_guard.coordinator().main_queue().tracks().to_vec(),
                main_playback_state(&audio_guard),
            )
        };

        let resolved = WidgetSnapshotResolvedContext {
            theme,
            last_read_page,
            last_read_surah_id,
            last_read_opening_text,
            cached_surah_artwork_ids,
            cached_reciter_artwork_ids,
            configured_play_surah_control_id: options.configured_play_surah_control_id,
            adhkar_feature_enabled,
            bedtime_feature_enabled,
        };

        build_widget_bundle_snapshot(
            time,
            model,
            &self.user_db,
            planner_reciters,
            catalog_adhkar,
            &audio_snapshot,
            &main_queue,
            &main_playback,
            default_reciter_id,
            resolved,
        )
    }

    fn sort_translation_codes_for_language(
        &self,
        codes: Option<Vec<String>>,
        language: LanguageCode,
    ) -> Vec<String> {
        let active_lang = self.current_language();
        let resolve_with_store = |store: &LocaleStore, code: &str| -> String {
            let key = format!("home:languages.{code}");
            let translated = store.t(&key);
            if translated != key && !translated.trim().is_empty() {
                translated
            } else {
                capitalize_language_code_fallback(code)
            }
        };

        let owned_refs: Vec<String>;
        let static_codes: Vec<&'static str>;
        let slice: Vec<&str> = match codes {
            Some(list) => {
                owned_refs = list;
                owned_refs.iter().map(String::as_str).collect()
            }
            None => {
                static_codes = static_translation_language_codes();
                static_codes.to_vec()
            }
        };

        if language == active_lang
            && let Ok(guard) = read_lock(&self.locales, "locales")
        {
            return sort_translation_language_codes_by_display_name(&slice, |code| {
                resolve_with_store(&guard, code)
            });
        }
        let store = LocaleStore::bundled_en_ar(language);
        sort_translation_language_codes_by_display_name(&slice, |code| {
            resolve_with_store(&store, code)
        })
    }
}

#[uniffi::export]
impl BayaanEngine {
    // ════════════════════════════════════════════════════════════════════════
    // M8: Global Localization (i18n) Helpers & Parity Audit
    // ════════════════════════════════════════════════════════════════════════

    /// Returns `true` when the currently active UI language is right-to-left (e.g. Arabic, Urdu).
    pub fn is_current_language_rtl(&self) -> bool {
        read_lock(&self.locales, "locales")
            .map(|g| g.is_rtl())
            .unwrap_or(false)
    }

    /// Returns `true` when `language` is right-to-left (`ar`, `ur`, `fa`, `ps`).
    pub fn is_language_rtl(&self, language: LanguageCode) -> bool {
        is_rtl_language(language)
    }

    /// Returns the languages shipped on iOS (`[En, Ar]`).
    pub fn shipped_ios_languages(&self) -> Vec<LanguageCode> {
        IOS_SHIPPED_LANGUAGES.to_vec()
    }

    /// Translates `"ns:key.path"` with explicit control over Arabic-Indic digit post-processing
    /// (pass `localize_digits = false` for license versions like `CC BY 4.0`).
    pub fn translate_localized(&self, key: String, localize_digits: bool) -> String {
        read_lock(&self.locales, "locales")
            .map(|g| {
                if localize_digits {
                    g.t_localized(&key)
                } else {
                    g.t(&key)
                }
            })
            .unwrap_or(key)
    }

    /// Translates `"ns:key.path"` with parameter interpolation and explicit digit-localization flag.
    pub fn translate_with_localized(
        &self,
        key: String,
        params: Vec<FfiTranslationParam>,
        localize_digits: bool,
    ) -> String {
        let pairs: Vec<(&str, &str)> = params
            .iter()
            .map(|p| (p.key.as_str(), p.value.as_str()))
            .collect();
        read_lock(&self.locales, "locales")
            .map(|g| {
                if localize_digits {
                    g.t_with_localized(&key, &pairs)
                } else {
                    g.t_with(&key, &pairs)
                }
            })
            .unwrap_or(key)
    }

    /// Resolves a persisted language preference (`"system"` or BCP-47 tag) + device locale tags
    /// into an active [`LanguageCode`] and reading-aid defaults.
    pub fn resolve_language_preference(
        &self,
        stored_preference: Option<String>,
        device_locale_tags: Vec<String>,
        shipped_only: bool,
    ) -> FfiResolvedLanguagePreference {
        let tags: Vec<&str> = device_locale_tags.iter().map(String::as_str).collect();
        let all_supported = bayaan_i18n::supported_languages();
        let available: &[LanguageCode] = if shipped_only {
            &IOS_SHIPPED_LANGUAGES
        } else {
            &all_supported
        };
        let pref = match stored_preference.as_deref() {
            Some(raw) if shipped_only => {
                LanguagePreference::parse_for_available(raw, &IOS_SHIPPED_LANGUAGES)
            }
            Some(raw) => LanguagePreference::parse(raw),
            None => LanguagePreference::System,
        };
        let resolved = if shipped_only {
            resolve_shipped_language(pref, &tags)
        } else {
            resolve_language_preference(pref, &tags, available)
        };
        let (preference_kind, explicit_language) = match pref {
            LanguagePreference::System => (FfiLanguagePreferenceKind::System, None),
            LanguagePreference::Explicit(code) => (FfiLanguagePreferenceKind::Explicit, Some(code)),
        };
        FfiResolvedLanguagePreference {
            preference_kind,
            explicit_language,
            resolved_language: resolved,
            is_rtl: is_rtl_language(resolved),
            default_show_english_reading_aids: default_show_english_reading_aids(resolved),
            default_show_transliteration: default_show_transliteration(resolved),
        }
    }

    /// Returns `true` when selecting `next_preference` requires a process restart to apply
    /// (`i18n/language.ts::languageChangeRequiresRestart`).
    pub fn language_change_requires_restart(
        &self,
        current_language: LanguageCode,
        session_is_rtl: bool,
        next_preference: String,
        device_locale_tags: Vec<String>,
        shipped_only: bool,
    ) -> bool {
        let tags: Vec<&str> = device_locale_tags.iter().map(String::as_str).collect();
        let all_supported = bayaan_i18n::supported_languages();
        let available: &[LanguageCode] = if shipped_only {
            &IOS_SHIPPED_LANGUAGES
        } else {
            &all_supported
        };
        let pref = LanguagePreference::parse_for_available(&next_preference, available);
        language_change_requires_restart(current_language, session_is_rtl, pref, &tags, available)
    }

    /// Returns `value` for Latin-script languages that permit tracking, or `0.0` for Arabic/Indic.
    pub fn latin_letter_spacing(&self, language: LanguageCode, value: f32) -> f32 {
        latin_letter_spacing(language, value)
    }

    /// Converts ASCII digits in `text` into the localized digit script for `language`.
    pub fn localize_digits(&self, language: LanguageCode, text: String) -> String {
        localize_digits(language, &text)
    }

    /// Formats a floating-point value with `decimals` places using `language`'s separators & digits.
    pub fn format_decimal(&self, language: LanguageCode, value: f64, decimals: u32) -> String {
        format_decimal(language, value, decimals as usize)
    }

    /// Formats a playback duration in seconds using `language`'s localized digits.
    pub fn format_duration_localized(&self, language: LanguageCode, seconds: u64) -> String {
        format_duration(language, seconds)
    }

    /// Audits exact EN/AR key and placeholder parity across all 8 bundled namespaces.
    pub fn audit_bundled_en_ar_parity(&self) -> Result<Vec<FfiLocaleParityReport>, BayaanError> {
        Ok(audit_en_ar_parity()?.into_iter().map(Into::into).collect())
    }

    // ════════════════════════════════════════════════════════════════════════
    // M8: Storage Manager & Android `IR-AND-002` Helpers
    // ════════════════════════════════════════════════════════════════════════

    /// Plans a safe orphan sweep across `docs_dir`, optional `caches_dir`, and optional explicit
    /// `bundled_assets_dir` (`IR-AND-002`), never touching `<docs_dir>/bayaan_data/`,
    /// `bundled_assets_dir`, or any of the 6 `PROTECTED_CACHE_ENTRIES`.
    pub fn download_plan_orphan_sweep_with_bundled_assets(
        &self,
        docs_dir: String,
        caches_dir: Option<String>,
        bundled_assets_dir: Option<String>,
    ) -> Result<OrphanSweepPlan, BayaanError> {
        self.downloads.plan_orphan_sweep_with_bundled_assets(
            Path::new(&docs_dir),
            caches_dir.as_deref().map(Path::new),
            bundled_assets_dir.as_deref().map(Path::new),
        )
    }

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

    /// Resolves the active translation fallback after deleting `deleted_id` (falls back to `"saheeh"`).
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

    // ════════════════════════════════════════════════════════════════════════
    // M9: Shell Contract (5 Tabs, 32 Sheets) & Canonical Deep-Link Router
    // ════════════════════════════════════════════════════════════════════════

    /// Returns all 5 canonical primary shell tabs (NO Hifz tab, NO Khatmah tab).
    pub fn shell_primary_tabs(&self) -> Vec<FfiPrimaryTabSpec> {
        PRIMARY_TABS.iter().map(Into::into).collect()
    }

    /// Authoritative invariant from `origin/develop`: the Hifz tab is disabled (`false`).
    pub fn shell_hifz_tab_enabled(&self) -> bool {
        HIFZ_TAB_ENABLED
    }

    /// Returns `true` when `path` references a disabled/removed route (`hifz`, `khatmah`, `khatma`).
    pub fn shell_is_forbidden_route(&self, path: String) -> bool {
        is_forbidden_shell_route(&path)
    }

    /// Returns all 32 registered modal sheets (`components/sheets/sheets.tsx`).
    pub fn shell_registered_sheets(&self) -> Vec<FfiRegisteredSheetSpec> {
        REGISTERED_SHEETS.iter().map(Into::into).collect()
    }

    /// Classifies `wire_id` as Registered, Retired (with replacement), or Unknown.
    pub fn shell_classify_sheet_id(&self, wire_id: String) -> FfiSheetClassification {
        classify_sheet_id(&wire_id).into()
    }

    /// Parses a deep link, universal link, ShareExtension handoff, or widget action URI
    /// using cold-launch semantics (`is_initial = true`).
    pub fn parse_deep_link(&self, raw_url: String) -> Result<FfiParsedDeepLink, BayaanError> {
        Ok(parse_deep_link(&raw_url)?.into())
    }

    /// Parses a deep link or universal link with explicit cold/warm launch context
    /// (`app/+native-intent.tsx` rewrites apply when `is_initial == false`).
    pub fn parse_deep_link_with_context(
        &self,
        raw_url: String,
        is_initial: bool,
    ) -> Result<FfiParsedDeepLink, BayaanError> {
        Ok(parse_deep_link_with_context(&raw_url, is_initial)?.into())
    }

    /// Applies the exact `app/+native-intent.tsx` warm-link rewrite (`mushaf?page=N` -> `mushaf/N`).
    pub fn rewrite_warm_native_intent(&self, path: String, is_initial: bool) -> String {
        rewrite_warm_native_intent(&path, is_initial)
    }

    /// Builds the canonical `bayaan://...` deep-link URL for `route`.
    pub fn build_deep_link_url(&self, route: FfiDeepLinkRoute) -> String {
        build_deep_link_url(&route.into())
    }

    /// Builds the canonical `https://app.thebayaan.com/...` Universal Link for shareable routes.
    pub fn build_universal_link_url(&self, route: FfiDeepLinkRoute) -> Option<String> {
        build_universal_link_url(&route.into())
    }

    /// Parses a widget command from either JSON or a `bayaan://widget/...` URI.
    pub fn parse_widget_command(&self, raw: String) -> Result<FfiWidgetCommand, BayaanError> {
        Ok(parse_widget_command(&raw)?.into())
    }

    /// Plans deterministic draining of queued App Group / SharedPreferences widget commands,
    /// filtering expired commands (`> max_age_ms`, default 60s) and deduplicating playback toggles.
    pub fn plan_widget_command_drain(
        &self,
        commands_json: String,
        now_ms: i64,
        max_age_ms: Option<i64>,
    ) -> FfiWidgetCommandDrainPlan {
        plan_widget_command_drain(
            &commands_json,
            now_ms,
            max_age_ms.unwrap_or(WIDGET_COMMAND_MAX_AGE_MS),
        )
        .into()
    }

    // ════════════════════════════════════════════════════════════════════════
    // M9: Widgets, ControlWidgets, Live Activities & Pending Tasbeeh (`IR-AND-003`)
    // ════════════════════════════════════════════════════════════════════════

    /// Reconciles queued App Group / SharedPreferences Tasbeeh deltas into `UserDb` and returns
    /// the full structured reconciliation report (`applied_increments`, `resets_applied`, `stale_entries_dropped`).
    pub fn drain_pending_widget_tasbeeh_detailed(
        &self,
        pending_json: String,
        time: FfiLocalTimeContext,
    ) -> Result<FfiTasbeehReconciliationReport, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_adhkar();
        let default_targets = {
            let guard = read_lock(&self.adhkar, "adhkar")?;
            adhkar_default_tasbeeh_targets(guard.as_ref())
        };
        let report = reconcile_pending_widget_tasbeeh_into_db(
            &self.user_db,
            &pending_json,
            &model,
            time.now_unix_ms,
            &default_targets,
        )?;
        if report.applied_increments > 0 || report.resets_applied > 0 {
            self.emit_user_data_changed(vec![FfiUserDataDomain::Adhkar]);
        }
        Ok(report.into())
    }

    /// Validates that the live widget snapshot covers all 14 iOS widgets, all 12 Android Glance
    /// AppWidgets, all 5 configurable widgets, both ControlWidgets, and both Live Activities (`IR-AND-003`).
    pub fn widget_validate_snapshot_coverage(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiWidgetCoverageReport, BayaanError> {
        let model = time.to_model()?;
        let bundle = self.build_complete_widget_bundle_sequential(
            &time,
            &model,
            &FfiWidgetSnapshotOptions::default(),
        )?;
        Ok(validate_widget_snapshot_coverage(&bundle).into())
    }

    /// Expands widget timeline reload cascades (e.g. `ContinueListening` -> `ListeningAccessory`,
    /// `BayaanNow`, and `PlaybackControl`).
    pub fn widget_expand_reload_cascades(
        &self,
        kinds: Vec<FfiWidgetKind>,
    ) -> FfiWidgetReloadCascadePlan {
        let domain_kinds: Vec<_> = kinds.into_iter().map(Into::into).collect();
        let (widgets, controls) = expand_widget_reload_cascades(&domain_kinds);
        FfiWidgetReloadCascadePlan {
            widgets: widgets.into_iter().map(Into::into).collect(),
            control_widgets: controls
                .into_iter()
                .map(|c| c.wire_kind().to_owned())
                .collect(),
        }
    }

    /// Applies one interactive button action (`Next`, `Prev`, `Count`, `Restart`) to `AdhkarWidget`.
    pub fn widget_adhkar_session_reduce(
        &self,
        current: Option<FfiWidgetAdhkarSessionState>,
        action: FfiWidgetAdhkarSessionAction,
        period: FfiWidgetAdhkarPeriodKind,
        session_day: String,
        item_targets: Vec<u32>,
        now_ms: i64,
    ) -> FfiWidgetAdhkarSessionStep {
        let domain_period: bayaan_content::widget_car_planner::WidgetAdhkarPeriodKind =
            period.into();
        let domain_current = current.map(Into::into);
        let resolved = resolve_widget_adhkar_session(
            domain_current.as_ref(),
            domain_period,
            &session_day,
            &item_targets,
        );
        let (next_state, completion) = reduce_widget_adhkar_session(
            &resolved,
            action.into(),
            &item_targets,
            domain_period.super_id(),
            now_ms,
        );
        FfiWidgetAdhkarSessionStep {
            state: next_state.into(),
            completion: completion.map(Into::into),
        }
    }

    /// Computes optimistic display count rendered by `TasbeehWidget` before App Group drain.
    pub fn widget_tasbeeh_display_count(
        &self,
        snapshot_entry: Option<FfiWidgetTasbeehEntry>,
        pending_json: String,
        dhikr_id: String,
        today_ymd: String,
    ) -> Result<u32, BayaanError> {
        let pending = parse_pending_tasbeeh(&pending_json)?;
        let domain_entry = snapshot_entry.map(Into::into);
        Ok(tasbeeh_display_count(
            domain_entry.as_ref(),
            &pending,
            &dhikr_id,
            &today_ymd,
        ))
    }

    /// Appends one Tasbeeh tap or reset to `existing_json`, returning updated canonical JSON.
    pub fn widget_append_pending_tasbeeh(
        &self,
        existing_json: String,
        dhikr_id: String,
        today_ymd: String,
        reset: bool,
    ) -> Result<String, BayaanError> {
        let existing = parse_pending_tasbeeh(&existing_json)?;
        let updated = append_pending_tasbeeh(&existing, &dhikr_id, &today_ymd, reset);
        serde_json::to_string(&updated).map_err(|e| BayaanError::SerializationError {
            message: format!("failed to serialize pending tasbeeh JSON: {e}"),
        })
    }

    // ════════════════════════════════════════════════════════════════════════
    // M9: CarPlay & Android Auto Voice Search & Helpers (`IR-AND-003`)
    // ════════════════════════════════════════════════════════════════════════

    /// Runs CarPlay / Siri / Android Auto fuzzy voice search against the live Car snapshot.
    pub fn car_voice_search(
        &self,
        query: Option<String>,
        artist_hint: Option<String>,
        wants_playlist: bool,
        shuffle: bool,
        max_results: u32,
        time: FfiLocalTimeContext,
    ) -> Result<Vec<FfiCarVoiceMatch>, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let default_reciter_id = self
            .get_app_settings()
            .ok()
            .and_then(|s| s.default_reciter_id);
        let doc = {
            let reciters_guard = read_lock(&self.reciters, "reciters")?;
            build_car_snapshot_document(
                &time,
                &model,
                &self.user_db,
                reciters_guard.as_ref(),
                default_reciter_id,
            )?
        };
        let surface = if cfg!(target_os = "android") {
            CarVoiceSurface::AndroidAuto
        } else {
            CarVoiceSurface::Siri
        };
        Ok(car_voice_search(
            &doc,
            surface,
            query.as_deref(),
            artist_hint.as_deref(),
            wants_playlist,
            shuffle,
            max_results as usize,
        )
        .into_iter()
        .map(Into::into)
        .collect())
    }

    /// Resolves the CarPlay root tab bar plan honoring `CPTabBarTemplate.maximumTabCount`.
    pub fn car_resolve_tab_bar(
        &self,
        siri_enabled: bool,
        max_tab_count: u32,
    ) -> FfiCarPlayTabBarPlan {
        resolve_carplay_tab_bar(siri_enabled, max_tab_count as usize).into()
    }

    /// Returns the next playback rate in the CarPlay cycle (`0.75 -> 1.0 -> 1.25 -> 1.5 -> 0.75`).
    pub fn car_next_playback_rate(&self, current: f64) -> f64 {
        car_next_playback_rate(current)
    }

    /// Builds the canonical Car Surah artwork CDN URL (`https://cdn.thebayaan.com/assets/car/surah/{id}.png`) (`M9-B2`).
    pub fn car_build_surah_artwork_url(
        &self,
        base_override: Option<String>,
        surah_id: u16,
    ) -> Option<String> {
        build_car_surah_artwork_url(base_override.as_deref(), surah_id)
    }

    /// Builds a style-aware CarPlay / Android Auto Surah artwork CDN URL:
    /// `{base}{surah_id}-light.png` when `is_light == true`, or `{base}{surah_id}.png` for
    /// dark/default style (`M9-B2`).
    pub fn car_build_surah_artwork_url_for_style(
        &self,
        base_override: Option<String>,
        surah_id: u16,
        is_light: bool,
    ) -> Option<String> {
        build_car_surah_artwork_url_for_style(base_override.as_deref(), surah_id, is_light)
    }

    /// Parses the shared App Group `widgets.artworkRequests` JSON payload (`{"surahIds":[...],"reciterIds":[...]}`)
    /// written by `WidgetStores.swift` into validated, deduplicated surah & reciter IDs (`M9-M2`).
    pub fn widget_parse_artwork_requests(&self, raw_json: String) -> FfiWidgetArtworkRequests {
        parse_widget_artwork_requests(&raw_json).into()
    }

    /// Returns the 5 default surah IDs always prefetched for widget artwork cards (`[1, 18, 36, 56, 67]`) (`M9-M2`).
    pub fn widget_default_artwork_surah_ids(&self) -> Vec<u16> {
        WIDGET_ALWAYS_CACHED_SURAHS.to_vec()
    }

    /// Returns the deterministic widget local cache filename for a surah card (`"surah-{id}.jpg"`).
    pub fn widget_surah_artwork_filename(&self, surah_id: u16) -> String {
        widget_surah_artwork_filename(surah_id)
    }

    /// Returns the deterministic widget local cache filename for a reciter photo (`"reciter-{sanitized}.jpg"`).
    pub fn widget_reciter_artwork_filename(&self, reciter_id: String) -> String {
        widget_reciter_artwork_filename(&reciter_id)
    }

    /// Parses the shared App Group `widgets.pendingEvents` JSON array written by `WidgetStores.swift`
    /// (`M9-M2`).
    pub fn widget_parse_pending_events(&self, raw_json: String) -> Vec<FfiWidgetPendingEvent> {
        parse_widget_pending_events(&raw_json)
            .into_iter()
            .map(Into::into)
            .collect()
    }

    /// Builds the canonical Car download lookup key (`"{reciter_id}:{rewayat_id}:{surah_id}"`).
    pub fn car_download_key(
        &self,
        reciter_id: String,
        rewayat_id: String,
        surah_id: u16,
    ) -> String {
        car_download_key(&reciter_id, &rewayat_id, surah_id)
    }

    /// Validates that the live Car snapshot covers all 4 root tabs, reciter cap <= 250,
    /// 30 Juz groupings, valid CDN `surahArtworkBase`, and voice-search aliases (`IR-AND-003`).
    pub fn car_validate_snapshot_coverage(
        &self,
        time: FfiLocalTimeContext,
    ) -> Result<FfiCarCoverageReport, BayaanError> {
        let model = time.to_model()?;
        let _ = self.ensure_reciters();
        let default_reciter_id = self
            .get_app_settings()
            .ok()
            .and_then(|s| s.default_reciter_id);
        let doc = {
            let reciters_guard = read_lock(&self.reciters, "reciters")?;
            build_car_snapshot_document(
                &time,
                &model,
                &self.user_db,
                reciters_guard.as_ref(),
                default_reciter_id,
            )?
        };
        Ok(validate_car_snapshot_coverage(&doc).into())
    }
}
