// @ai-generated
//! Credits, the changelog, What's New, links and reading themes.

use super::*;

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
