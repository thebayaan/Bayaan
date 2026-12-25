// @ai-generated
//! Tabs, sheets and links into the app.

use super::*;

// ═════════════════════════════════════════════════════════════════════════════
// 1. Shell Contract: 5 Tabs (hifz_tab_enabled == false, ZERO Khatmah) & 32 Sheets
// ═════════════════════════════════════════════════════════════════════════════

#[test]
fn shell_tabs_and_32_sheets_match_authoritative_m9_fixtures() -> TestResult {
    const {
        assert!(!HIFZ_TAB_ENABLED);
    }
    assert_eq!(
        primary_tab_by_route("home").map(|t| t.id),
        Some(PrimaryTabId::Home)
    );
    assert_eq!(
        primary_tab_by_route("surahs").map(|t| t.id),
        Some(PrimaryTabId::Surahs)
    );
    assert_eq!(
        primary_tab_by_route("search").map(|t| t.id),
        Some(PrimaryTabId::Search)
    );
    assert_eq!(
        primary_tab_by_route("collection").map(|t| t.id),
        Some(PrimaryTabId::Collection)
    );
    assert_eq!(
        primary_tab_by_route("settings").map(|t| t.id),
        Some(PrimaryTabId::Settings)
    );
    assert!(primary_tab_by_route("hifz").is_none());
    assert!(primary_tab_by_route("khatmah").is_none());

    // Verify forbidden route detection.
    assert!(is_forbidden_shell_route("bayaan://khatmah"));
    assert!(is_forbidden_shell_route("bayaan://khatma/plan"));
    assert!(is_forbidden_shell_route("https://thebayaan.com/khatmah/1"));
    assert!(is_forbidden_shell_route("bayaan://hifz"));
    assert!(is_forbidden_shell_route("/(tabs)/(e.hifz)"));
    assert!(!is_forbidden_shell_route("bayaan://quran/18"));
    assert!(!is_forbidden_shell_route("bayaan://adhkar/morning-adhkar"));

    // Retired sheets redirect cleanly to `verse-actions`; unknown sheets fail.
    assert_eq!(
        classify_sheet_id("word-detail"),
        SheetClassification::Retired {
            replacement_wire_id: "verse-actions"
        }
    );
    assert!(validate_sheet_id("word-detail").is_err());
    assert_eq!(
        classify_sheet_id("khatmah-plan"),
        SheetClassification::Unknown
    );
    assert!(validate_sheet_id("khatmah-plan").is_err());
    assert_eq!(TRUSTED_UNIVERSAL_LINK_HOSTS.len(), 3);
    assert_eq!(UNIVERSAL_LINK_PATH_PREFIXES.len(), 4);

    let Some(manifest) = load_m9_fixture("MANIFEST.json")? else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m9_fixtures/MANIFEST.json"
        );
        return Ok(());
    };
    let Some(contract) = load_m9_fixture("shell_integrations_contract_reference.json")? else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m9_fixtures/shell_integrations_contract_reference.json"
        );
        return Ok(());
    };

    let counts = &manifest["summary"]["key_extracted_counts"];
    assert_eq!(counts["tabs"].as_u64(), Some(PRIMARY_TAB_COUNT as u64));
    assert_eq!(counts["hifz_tab_enabled"].as_bool(), Some(HIFZ_TAB_ENABLED));
    assert_eq!(
        counts["registered_sheets"].as_u64(),
        Some(REGISTERED_SHEET_COUNT as u64)
    );
    assert_eq!(
        counts["deep_link_patterns"].as_u64(),
        Some(DEEP_LINK_PATTERN_COUNT as u64)
    );
    assert_eq!(counts["widgets"].as_u64(), Some(IOS_WIDGET_COUNT as u64));
    assert_eq!(
        counts["control_widgets"].as_u64(),
        Some(IOS_CONTROL_WIDGET_COUNT as u64)
    );
    assert_eq!(
        counts["live_activities"].as_u64(),
        Some(IOS_LIVE_ACTIVITY_COUNT as u64)
    );
    assert_eq!(
        counts["carplay_titled_tabs"].as_u64(),
        Some(CAR_ROOT_TAB_COUNT as u64)
    );
    assert_eq!(
        counts["carplay_search_recents_limit"].as_u64(),
        Some(CAR_SEARCH_RECENTS_LIMIT as u64)
    );

    // Verify all 5 primary tabs in exact order.
    let fixture_tabs = contract["tab_shell"]["tabs_ordered"]
        .as_array()
        .ok_or("missing tabs_ordered")?;
    assert_eq!(fixture_tabs.len(), PRIMARY_TABS.len());
    for (spec, fx) in PRIMARY_TABS.iter().zip(fixture_tabs.iter()) {
        assert_eq!(fx["index"].as_u64(), Some(spec.index as u64));
        assert_eq!(fx["route_name"].as_str(), Some(spec.route_name));
        assert_eq!(fx["label_i18n_key"].as_str(), Some(spec.label_i18n_key));
        assert_eq!(fx["role"].as_str(), spec.role);
        assert_eq!(primary_tab_by_route(spec.route_name), Some(spec));
    }

    // Verify all 32 registered sheets match fixture 1:1.
    let fixture_sheets = contract["registered_sheets"]["sheets"]
        .as_array()
        .ok_or("missing registered_sheets.sheets")?;
    assert_eq!(fixture_sheets.len(), REGISTERED_SHEETS.len());
    for (spec, fx) in REGISTERED_SHEETS.iter().zip(fixture_sheets.iter()) {
        assert_eq!(fx["index"].as_u64(), Some(spec.index as u64));
        assert_eq!(fx["id"].as_str(), Some(spec.wire_id));
        assert_eq!(fx["component"].as_str(), Some(spec.component_name));
        let validated = validate_sheet_id(spec.wire_id)?;
        assert_eq!(validated.id, spec.id);
    }

    // Identity constants match contract reference.
    assert_eq!(
        contract["bundle_and_identity"]["url_scheme"].as_str(),
        Some(APP_URL_SCHEME)
    );
    assert_eq!(
        contract["bundle_and_identity"]["dev_url_scheme"].as_str(),
        Some(DEV_URL_SCHEME)
    );
    assert_eq!(
        contract["bundle_and_identity"]["app_group_identifier"].as_str(),
        Some(APP_GROUP_IDENTIFIER)
    );
    assert_eq!(
        contract["bundle_and_identity"]["share_base_url"].as_str(),
        Some(SHARE_BASE_URL)
    );
    assert_eq!(
        contract["share_extension"]["user_defaults_key"].as_str(),
        Some(SHARE_EXTENSION_DEFAULTS_KEY)
    );
    Ok(())
}

// ═════════════════════════════════════════════════════════════════════════════
// 2. All 15 Deep-Link & Universal-Link Patterns, +native-intent & Widget Commands
// ═════════════════════════════════════════════════════════════════════════════

#[test]
fn all_15_canonical_deep_link_and_universal_link_patterns_parse_and_roundtrip() -> TestResult {
    let mut seen_patterns = BTreeSet::new();

    // 1. bayaan://player
    let p1 = parse_deep_link("bayaan://player")?;
    assert_eq!(p1.route, DeepLinkRoute::Player);
    assert_eq!(p1.pattern, DeepLinkPatternKind::Player);
    assert_eq!(p1.source, DeepLinkSource::CustomScheme);
    assert_eq!(p1.canonical_url, "bayaan://player");
    assert!(p1.cancels_cold_mushaf_restore);
    assert!(!p1.is_dev_only);
    seen_patterns.insert(p1.pattern as u8);

    // 2. bayaan://adhkar-playing
    let p2 = parse_deep_link("bayaan://adhkar-playing")?;
    assert_eq!(p2.route, DeepLinkRoute::AdhkarPlaying);
    assert_eq!(p2.pattern, DeepLinkPatternKind::AdhkarPlaying);
    assert_eq!(p2.canonical_url, "bayaan://adhkar-playing");
    seen_patterns.insert(p2.pattern as u8);

    // 3. bayaan://adhkar
    let p3 = parse_deep_link("bayaan://adhkar")?;
    assert_eq!(p3.route, DeepLinkRoute::AdhkarRoot);
    assert_eq!(p3.pattern, DeepLinkPatternKind::AdhkarRoot);
    seen_patterns.insert(p3.pattern as u8);

    // 4. bayaan://adhkar/<superId> & https://[app.]thebayaan.com/adhkar/<superId>
    let p4 = parse_deep_link("bayaan://adhkar/morning-adhkar")?;
    assert_eq!(
        p4.route,
        DeepLinkRoute::AdhkarCategory {
            super_id: "morning-adhkar".to_owned(),
            focus_dhikr_id: None
        }
    );
    assert_eq!(p4.pattern, DeepLinkPatternKind::AdhkarCategory);
    let p4_ul = parse_deep_link("https://thebayaan.com/adhkar/morning-adhkar")?;
    assert_eq!(p4_ul.route, p4.route);
    assert_eq!(p4_ul.source, DeepLinkSource::UniversalLink);
    assert_eq!(
        build_universal_link_url(&p4.route).as_deref(),
        Some("https://app.thebayaan.com/adhkar/morning-adhkar")
    );
    seen_patterns.insert(p4.pattern as u8);

    // 5. bayaan://adhkar/<superId>?dhikr=<dhikrId>
    let p5 = parse_deep_link("bayaan://adhkar/evening-adhkar?dhikr=evening-77")?;
    assert_eq!(
        p5.route,
        DeepLinkRoute::AdhkarCategory {
            super_id: "evening-adhkar".to_owned(),
            focus_dhikr_id: Some("evening-77".to_owned())
        }
    );
    assert_eq!(p5.pattern, DeepLinkPatternKind::AdhkarCategoryFocused);
    seen_patterns.insert(p5.pattern as u8);

    // 6. bayaan://adhkar/<superId>/<dhikrId> & universal link
    let p6 = parse_deep_link("https://app.thebayaan.com/adhkar/morning-adhkar/75")?;
    assert_eq!(
        p6.route,
        DeepLinkRoute::AdhkarReader {
            super_id: "morning-adhkar".to_owned(),
            dhikr_id: "75".to_owned()
        }
    );
    assert_eq!(p6.pattern, DeepLinkPatternKind::AdhkarReader);
    assert_eq!(p6.source, DeepLinkSource::UniversalLink);
    assert_eq!(p6.canonical_url, "bayaan://adhkar/morning-adhkar/75");
    seen_patterns.insert(p6.pattern as u8);

    // 7. bayaan://mushaf/<page> & universal link with theme
    let p7 = parse_deep_link("https://app.thebayaan.com/mushaf/293?theme=light")?;
    assert_eq!(
        p7.route,
        DeepLinkRoute::MushafPage {
            page: 293,
            theme: Some(DeepLinkThemeHint::Light)
        }
    );
    assert_eq!(p7.pattern, DeepLinkPatternKind::MushafPage);
    assert!(p7.reuses_single_mushaf_instance);
    assert_eq!(
        build_universal_link_url(&p7.route).as_deref(),
        Some("https://app.thebayaan.com/mushaf/293?theme=light")
    );
    seen_patterns.insert(p7.pattern as u8);

    // 8. bayaan://mushaf?page=<page>&surah=<surah>&ayah=<ayah> (cold launch)
    let p8 = parse_deep_link("bayaan://mushaf?page=42&surah=2&ayah=255&rewayah=hafs")?;
    assert_eq!(
        p8.route,
        DeepLinkRoute::MushafQuery {
            page: Some(42),
            surah: Some(2),
            ayah: Some(255),
            anchor: None,
            rewayah: Some(RewayahId::Hafs),
            theme: None,
        }
    );
    assert_eq!(p8.pattern, DeepLinkPatternKind::MushafQuery);
    assert!(p8.reuses_single_mushaf_instance);
    seen_patterns.insert(p8.pattern as u8);

    // 9. bayaan://quran/<surah>[?ayah=<ayah>] & https://thebayaan.com/quran/<surah>?v=<ayah>
    let p9 = parse_deep_link("bayaan://quran/18?ayah=10")?;
    assert_eq!(
        p9.route,
        DeepLinkRoute::QuranSurah {
            surah: 18,
            ayah: Some(10),
            rewayah: None,
            theme: None
        }
    );
    assert_eq!(p9.pattern, DeepLinkPatternKind::QuranSurah);
    let p9_ul = parse_deep_link("https://thebayaan.com/quran/18?v=10")?;
    assert_eq!(p9_ul.route, p9.route);
    assert_eq!(
        build_universal_link_url(&p9.route).as_deref(),
        Some("https://app.thebayaan.com/quran/18?v=10")
    );
    seen_patterns.insert(p9.pattern as u8);

    // 10. bayaan://quran/<surah>/<ayah>[?rewayah=<id>&word=<W>&theme=light]
    let p10 =
        parse_deep_link("https://www.thebayaan.com/quran/1/7?rewayah=warsh&word=5&theme=light")?;
    assert_eq!(
        p10.route,
        DeepLinkRoute::QuranVerse {
            surah: 1,
            ayah: 7,
            rewayah: Some(RewayahId::Warsh),
            word: Some(5),
            theme: Some(DeepLinkThemeHint::Light),
        }
    );
    assert_eq!(p10.pattern, DeepLinkPatternKind::QuranVerse);
    assert_eq!(
        build_universal_link_url(&p10.route).as_deref(),
        Some("https://app.thebayaan.com/quran/1/7?theme=light&rewayah=warsh&word=5")
    );
    seen_patterns.insert(p10.pattern as u8);

    // 11. bayaan://reciter/<slug>/<surah>[?rewayah=<id>&t=<seconds>]
    let p11 = parse_deep_link(
        "https://app.thebayaan.com/reciter/mishary-alafasi/18?rewayah=rw-hafs&t=125",
    )?;
    assert_eq!(
        p11.route,
        DeepLinkRoute::ReciterRecitation {
            slug: "mishary-alafasi".to_owned(),
            surah: 18,
            rewayah_id: Some("rw-hafs".to_owned()),
            start_seconds: Some(125),
        }
    );
    assert_eq!(p11.pattern, DeepLinkPatternKind::ReciterRecitation);
    // t=0 yields start_seconds == None matching app/reciter/[slug]/[surah].tsx
    let p11_zero = parse_deep_link("bayaan://reciter/mishary-alafasi/18?t=0")?;
    assert_eq!(
        p11_zero.route,
        DeepLinkRoute::ReciterRecitation {
            slug: "mishary-alafasi".to_owned(),
            surah: 18,
            rewayah_id: None,
            start_seconds: None,
        }
    );
    // Reciter profile share URL also resolves cleanly.
    let p11_prof = parse_deep_link("https://app.thebayaan.com/reciter/mishary-alafasi")?;
    assert_eq!(
        p11_prof.route,
        DeepLinkRoute::ReciterProfile {
            slug: "mishary-alafasi".to_owned()
        }
    );
    seen_patterns.insert(p11.pattern as u8);

    // 12. bayaan://collection/downloads
    let p12 = parse_deep_link("bayaan://collection/downloads")?;
    assert_eq!(p12.route, DeepLinkRoute::CollectionDownloads);
    assert_eq!(p12.pattern, DeepLinkPatternKind::CollectionDownloads);
    seen_patterns.insert(p12.pattern as u8);

    // 13. bayaan://collection/playlists
    let p13 = parse_deep_link("bayaan://collection/playlists")?;
    assert_eq!(p13.route, DeepLinkRoute::CollectionPlaylists);
    assert_eq!(p13.pattern, DeepLinkPatternKind::CollectionPlaylists);
    seen_patterns.insert(p13.pattern as u8);

    // 14. bayaan://dataUrl=bayaanShareKey?nonce=<uuid>#<media|text|weburl|file>
    let p14 = parse_deep_link(
        "bayaan://dataUrl=bayaanShareKey?nonce=550e8400-e29b-41d4-a716-446655440000#media",
    )?;
    assert_eq!(
        p14.route,
        DeepLinkRoute::ShareExtensionHandoff {
            defaults_key: SHARE_EXTENSION_DEFAULTS_KEY.to_owned(),
            nonce: Some("550e8400-e29b-41d4-a716-446655440000".to_owned()),
            redirect_type: Some("media".to_owned()),
        }
    );
    assert_eq!(p14.pattern, DeepLinkPatternKind::ShareExtensionHandoff);
    let p14_dev = parse_deep_link("exp+bayaan://dataUrl=bayaanShareKey?nonce=abc-123#file")?;
    assert_eq!(p14_dev.source, DeepLinkSource::DevScheme);
    assert_eq!(p14_dev.pattern, DeepLinkPatternKind::ShareExtensionHandoff);
    seen_patterns.insert(p14.pattern as u8);

    // 15. bayaan://recitation-spike (dev only)
    let p15 = parse_deep_link("bayaan://recitation-spike")?;
    assert_eq!(p15.route, DeepLinkRoute::DevRecitationSpike);
    assert_eq!(p15.pattern, DeepLinkPatternKind::DevRecitationSpike);
    assert!(p15.is_dev_only);
    seen_patterns.insert(p15.pattern as u8);

    // Confirm all 15 canonical patterns were exercised and round-trip cleanly.
    assert_eq!(seen_patterns.len(), CANONICAL_DEEP_LINK_PATTERNS.len());
    for parsed in [
        &p1, &p2, &p3, &p4, &p5, &p6, &p7, &p8, &p9, &p10, &p11, &p12, &p13, &p14, &p15,
    ] {
        let reparsed = parse_deep_link(&parsed.canonical_url)?;
        assert_eq!(reparsed.route, parsed.route);
        assert_eq!(build_deep_link_url(&reparsed.route), parsed.canonical_url);
    }

    Ok(())
}

#[test]
fn warm_native_intent_rewrite_matches_expo_native_intent_tsx_verbatim() -> TestResult {
    // Cold launches stay untouched.
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?page=42", true),
        "bayaan://mushaf?page=42"
    );
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?surah=18&ayah=10", true),
        "bayaan://mushaf?surah=18&ayah=10"
    );

    // Warm numeric page-only -> mushaf/N.
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?page=42", false),
        "bayaan://mushaf/42"
    );
    assert_eq!(
        rewrite_warm_native_intent("mushaf?page=604", false),
        "mushaf/604"
    );

    // Warm numeric surah[&ayah] -> quran/S[?ayah=A].
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?surah=18", false),
        "bayaan://quran/18"
    );
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?surah=18&ayah=10", false),
        "bayaan://quran/18?ayah=10"
    );

    // Non-numeric values, extra params, or fragments stay untouched.
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?page=42&surah=2", false),
        "bayaan://mushaf?page=42&surah=2"
    );
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?page=abc", false),
        "bayaan://mushaf?page=abc"
    );
    assert_eq!(
        rewrite_warm_native_intent("bayaan://mushaf?page=42#top", false),
        "bayaan://mushaf?page=42#top"
    );

    // End-to-end warm parse switches MushafQuery into single-instance MushafPage / QuranSurah.
    let warm_page = parse_deep_link_with_context("bayaan://mushaf?page=42", false)?;
    assert_eq!(
        warm_page.route,
        DeepLinkRoute::MushafPage {
            page: 42,
            theme: None
        }
    );
    let warm_verse = parse_deep_link_with_context("bayaan://mushaf?surah=18&ayah=10", false)?;
    assert_eq!(
        warm_verse.route,
        DeepLinkRoute::QuranSurah {
            surah: 18,
            ayah: Some(10),
            rewayah: None,
            theme: None,
        }
    );
    Ok(())
}

#[test]
fn invalid_malicious_and_forbidden_urls_are_rejected() {
    let oversized = format!("bayaan://adhkar/{}", "a".repeat(2100));
    let invalid_cases = [
        "",
        "   ",
        "javascript:alert(1)",
        "file:///etc/passwd",
        "data:text/html,<script>alert(1)</script>",
        "http://thebayaan.com/quran/1",
        "https://evil.com/quran/1",
        "https://thebayaan.com.evil.com/quran/1",
        "https://app.thebayaan.com@evil.com/quran/1",
        "https://app.thebayaan.com:443/quran/1",
        "https://thebayaan.com/player", // not in UNIVERSAL_LINK_PATH_PREFIXES
        "https://thebayaan.com/recitation-spike",
        "https://thebayaan.com/collection/downloads",
        "bayaan://quran/../../etc/passwd",
        "bayaan://quran/%2e%2e/1",
        "bayaan://quran/1%00",
        "bayaan://quran/1\r\n",
        "bayaan://quran/1\\2",
        "bayaan://quran/0",
        "bayaan://quran/115",
        "bayaan://quran/1/0",
        "bayaan://quran/1/8", // Al-Fatihah only has 7 ayahs
        "bayaan://mushaf/0",
        "bayaan://mushaf/605",
        "bayaan://mushaf?foo=bar",
        "bayaan://reciter/mishary/115",
        "bayaan://reciter/bad<script>/18",
        "bayaan://adhkar/<script>",
        "bayaan://collection/uploads",
        "bayaan://khatmah",
        "bayaan://khatmah/1",
        "https://thebayaan.com/khatmah",
        "bayaan://hifz",
        "https://thebayaan.com/hifz/session",
        "bayaan://dataUrl=bayaanShareKey#exec",
        oversized.as_str(),
    ];

    for bad in invalid_cases {
        assert!(
            parse_deep_link(bad).is_err(),
            "expected invalid/malicious URL to be rejected: {bad:?}"
        );
    }
}
