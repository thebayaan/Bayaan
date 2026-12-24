//! Milestone 9 (Native Shell, Widgets, CarPlay/Android Auto, Canonical Deep-Link Router
//! & Android IR-AND-003) authoritative contract & verification test suite.
//!
//! Zero `unwrap()`, zero `expect()`, zero `unsafe`, zero Apple/Android OS dependencies.

#[path = "../src/widget_car_planner.rs"]
mod widget_car_planner;

// @ai-start
// The planner source included above reads `crate::adhkar`.
use bayaan_content::adhkar;
// @ai-end

use std::collections::{BTreeMap, BTreeSet};
use std::error::Error;
use std::path::PathBuf;

use bayaan_db::UserDb;
use bayaan_models::{LocalTimeContext, RewayahId};
use serde_json::Value;

use widget_car_planner::{
    ANDROID_GLANCE_WIDGET_COUNT, ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT, APP_GROUP_IDENTIFIER,
    APP_URL_SCHEME, CANONICAL_DEEP_LINK_PATTERNS, CAR_MAX_RECITERS, CAR_PLAYBACK_RATES,
    CAR_ROOT_TAB_COUNT, CAR_ROOT_TABS, CAR_SEARCH_RECENTS_LIMIT, CAR_SURAH_ARTWORK_BASE,
    CONTROL_WIDGET_FALLBACK_SURAH_ID, CarArtwork, CarCompletionStatus, CarIconName, CarItem,
    CarItemAction, CarPlayRequest, CarSearchRecentsBuffer, CarSnapshotInput, CarTabKind,
    CarVoiceMatchKind, CarVoiceSurface, ControlWidgetKind, DEEP_LINK_PATTERN_COUNT,
    DEFAULT_TASBEEH_DHIKR_ID, DEV_URL_SCHEME, DeepLinkPatternKind, DeepLinkRoute, DeepLinkSource,
    DeepLinkThemeHint, HIFZ_TAB_ENABLED, IOS_CONTROL_WIDGET_COUNT, IOS_LIVE_ACTIVITY_COUNT,
    IOS_WIDGET_COUNT, LibraryShelfWidgetState, LiveActivityKind, NowPlayingActivityAyah,
    PRIMARY_TAB_COUNT, PRIMARY_TABS, PendingTasbeehEntry, PinnedReciterWidgetState,
    PlannerDhikrCatalogInput, PlannerDownloadInput, PlannerLovedTrackInput,
    PlannerPlaylistItemInput, PlannerReciterInput, PlannerRewayahInput, PlannerSystemPlaylistInput,
    PlannerTrackInput, PlannerUploadInput, PlannerUserPlaylistInput, PrimaryTabId,
    QueuedWidgetCommand, REGISTERED_SHEET_COUNT, REGISTERED_SHEETS, SHARE_BASE_URL,
    SHARE_EXTENSION_DEFAULTS_KEY, SheetClassification, StaticAyahEntry,
    TRUSTED_UNIVERSAL_LINK_HOSTS, UNIVERSAL_LINK_PATH_PREFIXES, WIDGET_ALWAYS_CACHED_SURAHS,
    WIDGET_BEDTIME_DEFAULT_SLEEP_MINUTES, WIDGET_BEDTIME_DEFAULT_SURAH_ID,
    WIDGET_COMMAND_MAX_AGE_MS, WIDGET_MAX_REQUESTED_RECITERS, WIDGET_QUICK_SURAH_DEFAULTS,
    WidgetAdhkarPeriodKind, WidgetAdhkarPlayback, WidgetAdhkarSessionAction, WidgetAmbientSound,
    WidgetArtworkRequests, WidgetBayaanNowMode, WidgetBundleInput, WidgetCommand, WidgetKind,
    WidgetTasbeehEntry, WidgetThemeMode, activity_wall_end_ms, activity_wall_start_ms,
    adhkar_session_day, append_pending_tasbeeh, ayah_of_the_day_index,
    build_adhkar_session_activity_state, build_car_all_30_juz_groups, build_car_juz_groups,
    build_car_snapshot, build_car_surah_artwork_url, build_car_surah_artwork_url_for_style,
    build_complete_widget_bundle, build_deep_link_url, build_universal_link_url,
    car_completion_for_progress, car_download_key, car_next_playback_rate, car_search_recents,
    car_slice_page, car_voice_distance, car_voice_is_near, car_voice_list_aliases,
    car_voice_normalize, car_voice_phonetic, car_voice_search, car_voice_split_reciter,
    car_voice_tokens, classify_sheet_id, expand_widget_reload_cascades,
    fresh_widget_adhkar_session, is_forbidden_shell_route, next_widget_context_boundary_minutes,
    normalize_surah_artwork_base, parse_deep_link, parse_deep_link_with_context,
    parse_pending_tasbeeh, parse_queued_widget_commands, parse_widget_artwork_requests,
    parse_widget_command, parse_widget_pending_events, plan_tasbeeh_ops, plan_widget_command_drain,
    primary_tab_by_route, reconcile_pending_widget_tasbeeh_into_db, reduce_widget_adhkar_session,
    resolve_carplay_tab_bar, resolve_library_shelf, resolve_pinned_reciter,
    resolve_recently_played_shelf, resolve_widget_adhkar_session, rewrite_warm_native_intent,
    rotate_playlist_items, select_fresh_widget_commands, select_widget_bayaan_now_mode,
    tasbeeh_display_count, validate_car_snapshot_coverage, validate_sheet_id,
    validate_widget_snapshot_coverage, widget_adhkar_period_for_hour, widget_adhkar_relevance,
    widget_adhkar_session_deep_link, widget_bayaan_now_relevance, widget_bedtime_relevance,
    widget_reciter_artwork_filename, widget_surah_artwork_filename, widget_surah_of_the_day,
};

type TestResult = Result<(), Box<dyn Error>>;

fn migration_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_MIGRATION_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(root) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
    {
        let rel = root.join(".bayaan-migration");
        if rel.is_dir() {
            return Some(rel);
        }
    }
    None
}

fn develop_ref_root() -> Option<PathBuf> {
    if let Ok(override_dir) = std::env::var("BAYAAN_DEVELOP_REF_DIR") {
        if override_dir.is_empty() || override_dir == "__MISSING__" {
            return None;
        }
        let path = PathBuf::from(override_dir);
        return path.is_dir().then_some(path);
    }
    let manifest = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    if let Some(parent) = manifest
        .parent()
        .and_then(|p| p.parent())
        .and_then(|p| p.parent())
    {
        if parent.join("package.json").is_file() {
            return Some(parent.to_path_buf());
        }
        let sibling = parent.join("Bayaan");
        if sibling.is_dir() {
            return Some(sibling);
        }
    }
    None
}

fn m9_fixtures_dir() -> Option<PathBuf> {
    migration_root()
        .map(|r| r.join("m0_baseline/m9_fixtures"))
        .filter(|p| p.is_dir())
}

fn load_m9_fixture(file: &str) -> Result<Option<Value>, Box<dyn Error>> {
    let Some(path) = m9_fixtures_dir()
        .map(|d| d.join(file))
        .filter(|p| p.is_file())
    else {
        return Ok(None);
    };
    let raw = std::fs::read_to_string(&path)?;
    Ok(Some(serde_json::from_str(&raw)?))
}

fn make_time(year: i32, month: u8, day: u8, weekday: u8, hour: u8, minute: u8) -> LocalTimeContext {
    LocalTimeContext {
        year,
        month,
        day,
        weekday,
        hour,
        minute,
        tz_offset_seconds: 0,
    }
}

fn sample_reciter(id: &str, name: &str, favorite: bool, spotlight: bool) -> PlannerReciterInput {
    PlannerReciterInput {
        id: id.to_owned(),
        name: name.to_owned(),
        image_url: Some(format!("http://cdn.thebayaan.com/reciters/{id}.jpg")),
        is_favorite: favorite,
        is_spotlight_candidate: spotlight,
        rewayat: vec![PlannerRewayahInput {
            id: format!("rw-{id}-hafs"),
            name: "Hafs A'n Assem".to_owned(),
            style: "Murattal".to_owned(),
            surah_ids: Vec::new(), // empty = all 114 surahs
        }],
    }
}

fn sample_widget_bundle_input(now_ms: i64, today_ymd: &str) -> WidgetBundleInput {
    let reciters = vec![
        sample_reciter("rec-mishary", "Mishary Alafasi", true, true),
        sample_reciter("rec-hussary", "Mahmoud Khalil Al-Hussary", true, true),
        sample_reciter("rec-sudais", "Abdulrahman Alsudaes", false, true),
    ];

    let mut tasbeeh_counts = BTreeMap::new();
    tasbeeh_counts.insert("91".to_owned(), 27);
    tasbeeh_counts.insert("96".to_owned(), 12);

    let mut cached_surahs = BTreeSet::new();
    for s in WIDGET_ALWAYS_CACHED_SURAHS {
        cached_surahs.insert(s);
    }
    let mut cached_reciters = BTreeSet::new();
    cached_reciters.insert("rec-mishary".to_owned());

    WidgetBundleInput {
        now_unix_ms: now_ms,
        theme: WidgetThemeMode::Dark,
        queue_tracks: vec![
            PlannerTrackInput {
                surah_id: 18,
                surah_name: Some("Al-Kahf".to_owned()),
                reciter_id: "rec-mishary".to_owned(),
                reciter_name: "Mishary Alafasi".to_owned(),
                rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
                is_user_upload: false,
                user_recitation_id: None,
                progress: 0.4,
                duration_sec: 1800.0,
                timestamp_ms: now_ms,
            },
            PlannerTrackInput {
                surah_id: 36,
                surah_name: Some("Ya-Sin".to_owned()),
                reciter_id: "rec-mishary".to_owned(),
                reciter_name: "Mishary Alafasi".to_owned(),
                rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
                is_user_upload: false,
                user_recitation_id: None,
                progress: 0.0,
                duration_sec: 900.0,
                timestamp_ms: now_ms - 1_000,
            },
        ],
        current_index: 0,
        is_playing: true,
        position_sec: 120.0,
        duration_sec: 1800.0,
        rate: 1.0,
        active_ayah: Some(NowPlayingActivityAyah {
            number: 10,
            count: 110,
            text: "إِذْ أَوَى ٱلْفِتْيَةُ إِلَى ٱلْكَهْفِ".to_owned(),
        }),
        recent_tracks: vec![
            PlannerTrackInput {
                surah_id: 67,
                surah_name: Some("Al-Mulk".to_owned()),
                reciter_id: "rec-mishary".to_owned(),
                reciter_name: "Mishary Alafasi".to_owned(),
                rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
                is_user_upload: false,
                user_recitation_id: None,
                progress: 0.65,
                duration_sec: 600.0,
                timestamp_ms: now_ms - 5_000,
            },
            PlannerTrackInput {
                surah_id: 55,
                surah_name: Some("Ar-Rahman".to_owned()),
                reciter_id: "rec-hussary".to_owned(),
                reciter_name: "Mahmoud Khalil Al-Hussary".to_owned(),
                rewayat_id: Some("rw-rec-hussary-hafs".to_owned()),
                is_user_upload: false,
                user_recitation_id: None,
                progress: 0.98,
                duration_sec: 720.0,
                timestamp_ms: now_ms - 10_000,
            },
        ],
        default_reciter_id: Some("rec-mishary".to_owned()),
        reciters,
        last_read_page: Some(293),
        last_read_surah_id: Some(18),
        last_read_opening_text: "ٱلْحَمْدُ لِلَّهِ ٱلَّذِىٓ أَنزَلَ عَلَىٰ عَبْدِهِ ٱلْكِتَـٰبَ".to_owned(),
        tasbeeh_counts,
        tasbeeh_counts_day: Some(today_ymd.to_owned()),
        catalog_adhkar: vec![
            PlannerDhikrCatalogInput {
                id: DEFAULT_TASBEEH_DHIKR_ID.to_owned(),
                arabic: "سُبْحَانَ اللَّهِ وَبِحَمْدِهِ".to_owned(),
                translation: Some("How perfect Allah is and I praise Him.".to_owned()),
                repeat_count: 100,
            },
            PlannerDhikrCatalogInput {
                id: "96".to_owned(),
                arabic: "أَسْتَغْفِرُ اللَّهَ وَأَتُوبُ إِلَيْهِ".to_owned(),
                translation: Some("I seek Allah's forgiveness.".to_owned()),
                repeat_count: 100,
            },
            // Must be filtered out: instruction-only ID 114 & repeat_count == 1
            PlannerDhikrCatalogInput {
                id: "114".to_owned(),
                arabic: "ينفث عن يساره ثلاثاً".to_owned(),
                translation: None,
                repeat_count: 3,
            },
            PlannerDhikrCatalogInput {
                id: "75".to_owned(),
                arabic: "آية الكرسي".to_owned(),
                translation: None,
                repeat_count: 1,
            },
        ],
        adhkar_playback: Some(WidgetAdhkarPlayback {
            super_id: "morning-adhkar".to_owned(),
            dhikr_id: "75".to_owned(),
            is_playing: false,
        }),
        adhkar_live_activity: Some(build_adhkar_session_activity_state(
            "Morning Adhkar",
            "أَصْبَحْنَا وَأَصْبَحَ الْمُلْكُ لِلَّهِ، وَالْحَمْدُ لِلَّهِ",
            3,
            23,
            true,
        )),
        downloads: vec![PlannerDownloadInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 18,
            completed: true,
            download_date_ms: now_ms - 50_000,
        }],
        playlists: vec![PlannerUserPlaylistInput {
            id: "pl-friday".to_owned(),
            name: "Friday Essentials".to_owned(),
            color: "#1D4ED8".to_owned(),
            updated_at_ms: now_ms - 20_000,
            items: vec![PlannerPlaylistItemInput {
                id: "item-1".to_owned(),
                surah_id: 18,
                reciter_id: "rec-mishary".to_owned(),
                rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
                order_index: 0,
                user_recitation_id: None,
            }],
        }],
        sleep_timer_ends_at_ms: Some(now_ms + 30 * 60 * 1_000),
        ayat_of_the_day_pool: Vec::new(),
        cached_surah_artwork_ids: cached_surahs,
        cached_reciter_artwork_ids: cached_reciters,
        configured_play_surah_control_id: None,
        adhkar_feature_enabled: true,
        bedtime_feature_enabled: true,
    }
}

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
        "bayaan://reciter/mishary/18?t=-5",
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

#[test]
fn widget_commands_parse_from_json_and_uris_and_deduplicate_queue() -> TestResult {
    // All 7 widget command variants via JSON & URI round-trip.
    let commands = vec![
        (
            r#"{"type":"setPlayback","playing":true}"#,
            WidgetCommand::SetPlayback { playing: true },
        ),
        (
            r#"{"type":"playTrack","surahId":18,"reciterId":"rec-mishary","rewayatId":"rw-1","ayah":10}"#,
            WidgetCommand::PlayTrack {
                surah_id: 18,
                reciter_id: Some("rec-mishary".to_owned()),
                rewayat_id: Some("rw-1".to_owned()),
                ayah: Some(10),
            },
        ),
        (
            r#"{"type":"playReciter","reciterId":"rec-mishary"}"#,
            WidgetCommand::PlayReciter {
                reciter_id: "rec-mishary".to_owned(),
            },
        ),
        (
            r#"{"type":"playPlaylist","playlistId":"pl-1","itemId":"item-2"}"#,
            WidgetCommand::PlayPlaylist {
                playlist_id: "pl-1".to_owned(),
                item_id: Some("item-2".to_owned()),
            },
        ),
        (
            r#"{"type":"startBedtime","surahId":67,"reciterId":null,"sleepMinutes":30,"ambient":"rain"}"#,
            WidgetCommand::StartBedtime {
                surah_id: 67,
                reciter_id: None,
                sleep_minutes: 30,
                ambient: Some(WidgetAmbientSound::Rain),
            },
        ),
        (
            r#"{"type":"playAdhkar","superId":"morning-adhkar","dhikrId":"75"}"#,
            WidgetCommand::PlayAdhkar {
                super_id: "morning-adhkar".to_owned(),
                dhikr_id: Some("75".to_owned()),
            },
        ),
        (
            r#"{"type":"setAdhkarPlayback","playing":false}"#,
            WidgetCommand::SetAdhkarPlayback { playing: false },
        ),
    ];

    for (raw_json, expected) in &commands {
        let parsed = parse_widget_command(raw_json)?;
        assert_eq!(&parsed, expected);
        assert_eq!(
            parsed.is_play_command(),
            !matches!(
                parsed,
                WidgetCommand::SetPlayback { .. } | WidgetCommand::SetAdhkarPlayback { .. }
            )
        );

        let uri = build_deep_link_url(&DeepLinkRoute::WidgetAction {
            command: parsed.clone(),
        });
        let from_uri = parse_widget_command(&uri)?;
        assert_eq!(&from_uri, expected);

        let via_deep_link = parse_deep_link(&uri)?;
        assert_eq!(via_deep_link.pattern, DeepLinkPatternKind::WidgetAction);
        assert_eq!(
            via_deep_link.route,
            DeepLinkRoute::WidgetAction {
                command: expected.clone()
            }
        );
    }

    // Invalid widget commands rejected.
    assert!(parse_widget_command(r#"{"type":"playTrack","surahId":115}"#).is_err());
    assert!(
        parse_widget_command(r#"{"type":"startBedtime","surahId":67,"sleepMinutes":241}"#).is_err()
    );
    assert!(
        parse_widget_command(
            r#"{"type":"startBedtime","surahId":67,"sleepMinutes":30,"ambient":"disco"}"#
        )
        .is_err()
    );
    assert!(parse_widget_command(r#"{"type":"playReciter","reciterId":""}"#).is_err());

    // Queue drain: stale entries dropped, watermark advances across stale entries,
    // last play wins, and setPlayback / setAdhkarPlayback kept only if newer than last play.
    let now = 1_000_000i64;
    let queue_json = format!(
        r#"[
            {{"enqueuedAt": {}, "command": {{"type":"playTrack","surahId":1,"reciterId":null,"rewayatId":null,"ayah":null}}}},
            {{"enqueuedAt": {}, "command": {{"type":"setPlayback","playing":false}}}},
            {{"enqueuedAt": {}, "command": {{"type":"playTrack","surahId":18,"reciterId":"rec-mishary","rewayatId":null,"ayah":null}}}},
            {{"enqueuedAt": {}, "command": {{"type":"setAdhkarPlayback","playing":true}}}},
            {{"enqueuedAt": {}, "command": {{"type":"setPlayback","playing":false}}}},
            {{"enqueuedAt": {}, "command": {{"type":"unknownJunk"}}}}
        ]"#,
        now - 120_000, // stale (>60s)
        now - 20_000,  // superseded by later playTrack
        now - 10_000,  // last play
        now - 5_000,   // newer adhkar set -> kept
        now - 1_000,   // newer main set -> kept
        now - 500      // malformed -> skipped lossily
    );

    let parsed_queue = parse_queued_widget_commands(&queue_json);
    assert_eq!(parsed_queue.len(), 5);
    let fresh = select_fresh_widget_commands(&parsed_queue, now, WIDGET_COMMAND_MAX_AGE_MS);
    assert_eq!(fresh.len(), 3);
    assert!(matches!(
        fresh[0],
        WidgetCommand::PlayTrack { surah_id: 18, .. }
    ));
    assert_eq!(fresh[1], WidgetCommand::SetAdhkarPlayback { playing: true });
    assert_eq!(fresh[2], WidgetCommand::SetPlayback { playing: false });

    let drain = plan_widget_command_drain(&queue_json, now, WIDGET_COMMAND_MAX_AGE_MS);
    assert_eq!(drain.commands, fresh);
    assert_eq!(drain.handled_through_ms, now - 1_000);
    assert_eq!(drain.stale_dropped, 1);
    assert!(drain.force_continue_listening_reload);

    // Even when ONLY stale commands exist, handled_through_ms advances so waiting intents release.
    let stale_only = vec![QueuedWidgetCommand {
        command: WidgetCommand::SetPlayback { playing: true },
        enqueued_at: now - 90_000,
    }];
    let stale_json = serde_json::to_string(&stale_only)?;
    let stale_drain = plan_widget_command_drain(&stale_json, now, WIDGET_COMMAND_MAX_AGE_MS);
    assert!(stale_drain.commands.is_empty());
    assert_eq!(stale_drain.handled_through_ms, now - 90_000);
    assert_eq!(stale_drain.stale_dropped, 1);
    assert!(!stale_drain.force_continue_listening_reload);

    // Playlist item rotation helper matches contentCommands.ts.
    let entries = vec![
        ("a".to_owned(), 1u16),
        ("b".to_owned(), 18),
        ("c".to_owned(), 36),
    ];
    assert_eq!(rotate_playlist_items(&entries, Some("b")), vec![18, 36, 1]);
    assert_eq!(rotate_playlist_items(&entries, None), vec![1, 18, 36]);
    assert_eq!(
        rotate_playlist_items(&entries, Some("missing")),
        vec![1, 18, 36]
    );

    Ok(())
}

// ═════════════════════════════════════════════════════════════════════════════
// 3. Complete 14 iOS / 12 Android Glance Widgets, 2 Controls, 2 Live Activities
//    & drain_pending_widget_tasbeeh Reconciliation (IR-AND-003)
// ═════════════════════════════════════════════════════════════════════════════

#[test]
fn widget_kinds_and_complete_bundle_satisfy_m9_and_android_ir_and_003() -> TestResult {
    assert_eq!(WidgetKind::ALL_IOS.len(), IOS_WIDGET_COUNT);
    assert_eq!(
        WidgetKind::ALL_ANDROID_GLANCE.len(),
        ANDROID_GLANCE_WIDGET_COUNT
    );
    assert_eq!(
        WidgetKind::CONFIGURABLE.len(),
        ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT
    );

    if let Some(contract) = load_m9_fixture("shell_integrations_contract_reference.json")? {
        let fx_widgets = contract["widgets_controls_live_activities_and_intents"]["widgets"]
            .as_array()
            .ok_or("missing widgets array")?;
        assert_eq!(fx_widgets.len(), IOS_WIDGET_COUNT);
        for (kind, fx) in WidgetKind::ALL_IOS.iter().zip(fx_widgets.iter()) {
            assert_eq!(fx["kind"].as_str(), Some(kind.wire_kind()));
        }
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): m9_fixtures/shell_integrations_contract_reference.json"
        );
    }
    assert_eq!(
        WidgetKind::ALL_IOS
            .iter()
            .filter(|k| k.is_android_glance())
            .count(),
        ANDROID_GLANCE_WIDGET_COUNT
    );
    assert_eq!(
        WidgetKind::ALL_IOS
            .iter()
            .filter(|k| k.is_configurable())
            .count(),
        ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT
    );
    assert!(!WidgetKind::ListeningAccessory.is_android_glance());
    assert!(!WidgetKind::VerseOfTheDayAccessory.is_android_glance());

    let now_ms = 1_796_994_000_000i64; // 2026-12-11
    let morning_time = make_time(2026, 12, 11, 6, 8, 30);
    let input = sample_widget_bundle_input(now_ms, &morning_time.date_ymd());
    let bundle = build_complete_widget_bundle(&input, &morning_time)?;

    let report = validate_widget_snapshot_coverage(&bundle);
    assert!(
        report.is_complete(),
        "widget coverage report failed: {:?}",
        report.errors
    );
    assert_eq!(report.ios_widget_kinds_covered.len(), 14);
    assert_eq!(report.android_glance_kinds_covered.len(), 12);
    assert_eq!(report.android_configure_activities_covered.len(), 5);
    assert_eq!(report.control_widgets_covered.len(), 2);
    assert_eq!(report.live_activities_covered.len(), 2);

    // Snapshot & catalog content checks.
    assert_eq!(bundle.snapshot.version, 1);
    assert_eq!(bundle.content.version, 1);
    assert_eq!(bundle.catalog.version, 1);
    assert_eq!(
        bundle
            .catalog
            .adhkar
            .iter()
            .map(|d| d.id.as_str())
            .collect::<Vec<_>>(),
        vec!["91", "96"]
    );
    assert_eq!(bundle.snapshot.tasbeeh.get("91").map(|e| e.count), Some(27));
    assert_eq!(
        bundle.snapshot.last_read.as_ref().map(|lr| lr.page),
        Some(293)
    );
    assert_eq!(
        bundle.snapshot.last_read.as_ref().map(|lr| lr.surah_id),
        Some(18)
    );
    assert_eq!(bundle.content.download_count, 1);
    assert_eq!(bundle.content.playlists.len(), 1);
    assert_eq!(bundle.content.spotlight.len(), 3);
    assert_eq!(
        bundle.controls.play_surah_control.surah_id,
        CONTROL_WIDGET_FALLBACK_SURAH_ID
    );
    assert!(bundle.controls.playback_control.is_playing);
    assert!(bundle.controls.playback_control.has_track);

    // Live Activities wall-clock progress math & 60-char preview invariant.
    let np_la = bundle
        .live_activities
        .now_playing
        .as_ref()
        .ok_or("missing now_playing live activity")?;
    assert_eq!(np_la.deep_link, "bayaan://player");
    assert_eq!(activity_wall_start_ms(np_la), (now_ms as f64) - 120_000.0);
    assert_eq!(activity_wall_end_ms(np_la), (now_ms as f64) + 1_680_000.0);
    let adhkar_la = bundle
        .live_activities
        .adhkar_session
        .as_ref()
        .ok_or("missing adhkar live activity")?;
    assert_eq!(adhkar_la.deep_link, "bayaan://adhkar-playing");
    assert!(adhkar_la.preview.chars().count() <= 60);

    // Reload cascades match contract.
    let (cascaded_widgets, cascaded_controls) =
        expand_widget_reload_cascades(&[WidgetKind::ContinueListening, WidgetKind::AyahOfTheDay]);
    assert!(cascaded_widgets.contains(&WidgetKind::ListeningAccessory));
    assert!(cascaded_widgets.contains(&WidgetKind::VerseOfTheDayAccessory));
    assert_eq!(cascaded_controls, vec![ControlWidgetKind::PlaybackControl]);

    // Artwork filenames & metadata checks.
    assert_eq!(
        widget_reciter_artwork_filename("rec/1:2"),
        "reciter-rec_1_2.jpg"
    );
    assert_eq!(widget_surah_artwork_filename(18), "surah-18.jpg");
    assert_eq!(WIDGET_MAX_REQUESTED_RECITERS, 50);
    assert_eq!(
        ControlWidgetKind::PlaybackControl.wire_kind(),
        "PlaybackControl"
    );
    assert_eq!(
        ControlWidgetKind::PlaySurahControl.wire_kind(),
        "PlaySurahControl"
    );
    assert_eq!(
        LiveActivityKind::NowPlaying.wire_kind(),
        "NowPlayingLiveActivity"
    );
    assert_eq!(
        LiveActivityKind::AdhkarSession.wire_kind(),
        "AdhkarSessionLiveActivity"
    );
    Ok(())
}

#[test]
fn situational_widget_selection_is_deterministic_across_all_time_windows() -> TestResult {
    // Ayah of the Day rotates deterministically across days.
    let day1 = make_time(2026, 12, 11, 6, 9, 0);
    let day2 = make_time(2026, 12, 12, 7, 9, 0);
    let pool = [
        StaticAyahEntry {
            key: "1:2".to_owned(),
            surah_id: 1,
            ayah: 2,
            surah_name: "Al-Fatihah".to_owned(),
            arabic: "a".to_owned(),
            translation: "t".to_owned(),
        },
        StaticAyahEntry {
            key: "2:152".to_owned(),
            surah_id: 2,
            ayah: 152,
            surah_name: "Al-Baqarah".to_owned(),
            arabic: "b".to_owned(),
            translation: "t".to_owned(),
        },
        StaticAyahEntry {
            key: "94:6".to_owned(),
            surah_id: 94,
            ayah: 6,
            surah_name: "Ash-Sharh".to_owned(),
            arabic: "c".to_owned(),
            translation: "t".to_owned(),
        },
    ];
    let i1 = ayah_of_the_day_index(&day1, pool.len()).ok_or("missing idx1")?;
    let i2 = ayah_of_the_day_index(&day2, pool.len()).ok_or("missing idx2")?;
    assert_eq!((i1 + 1) % pool.len(), i2);
    assert!(ayah_of_the_day_index(&day1, 0).is_none());

    // Surah of the Day deterministic in 1..=114.
    let sotd1 = widget_surah_of_the_day(&day1);
    let sotd2 = widget_surah_of_the_day(&day2);
    assert!((1..=114).contains(&sotd1));
    assert_eq!((sotd1 % 114) + 1, sotd2);

    // BayaanNow modes & relevance across every window.
    let t_morning = make_time(2026, 12, 11, 6, 7, 0);
    let t_midday = make_time(2026, 12, 11, 6, 13, 0);
    let t_evening = make_time(2026, 12, 11, 6, 17, 0);
    let t_night = make_time(2026, 12, 11, 6, 22, 30);
    let t_after_midnight = make_time(2026, 12, 12, 7, 2, 15);

    assert_eq!(
        select_widget_bayaan_now_mode(&t_morning, true, true, true),
        WidgetBayaanNowMode::Listening
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::Listening, true),
        1.0
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_morning, false, true, true),
        WidgetBayaanNowMode::MorningAdhkar
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::MorningAdhkar, false),
        0.7
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_midday, false, true, true),
        WidgetBayaanNowMode::Listening
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::Listening, false),
        0.2
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_evening, false, true, true),
        WidgetBayaanNowMode::EveningAdhkar
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_night, false, true, true),
        WidgetBayaanNowMode::Bedtime
    );
    assert_eq!(
        widget_bayaan_now_relevance(WidgetBayaanNowMode::Bedtime, false),
        0.6
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_after_midnight, false, true, true),
        WidgetBayaanNowMode::Bedtime
    );
    // Disabled feature flags fall back to Listening.
    assert_eq!(
        select_widget_bayaan_now_mode(&t_morning, false, false, true),
        WidgetBayaanNowMode::Listening
    );
    assert_eq!(
        select_widget_bayaan_now_mode(&t_night, false, true, false),
        WidgetBayaanNowMode::Listening
    );

    // Bedtime & Adhkar widget relevance + period + -4h shifted session day across midnight.
    assert_eq!(widget_bedtime_relevance(22), 0.6);
    assert_eq!(widget_bedtime_relevance(3), 0.6);
    assert_eq!(widget_bedtime_relevance(14), 0.1);
    assert_eq!(widget_adhkar_relevance(6), 0.7);
    assert_eq!(widget_adhkar_relevance(17), 0.7);
    assert_eq!(widget_adhkar_relevance(13), 0.2);
    assert_eq!(
        widget_adhkar_period_for_hour(4),
        WidgetAdhkarPeriodKind::Morning
    );
    assert_eq!(
        widget_adhkar_period_for_hour(11),
        WidgetAdhkarPeriodKind::Morning
    );
    assert_eq!(
        widget_adhkar_period_for_hour(12),
        WidgetAdhkarPeriodKind::Evening
    );
    assert_eq!(
        widget_adhkar_period_for_hour(2),
        WidgetAdhkarPeriodKind::Evening
    );
    assert_eq!(WidgetAdhkarPeriodKind::Morning.title_en(), "Morning Adhkar");
    assert_eq!(WidgetAdhkarPeriodKind::Evening.title_en(), "Evening Adhkar");
    assert_eq!(adhkar_session_day(&t_after_midnight), "2026-12-11");
    assert_eq!(adhkar_session_day(&t_morning), "2026-12-11");
    assert_eq!(next_widget_context_boundary_minutes(0.0), 240);
    assert_eq!(next_widget_context_boundary_minutes(1260.0), 1440);

    // Adhkar widget session reducer & completion event (emitted once).
    let repeats = vec![2u32, 1];
    let ids = vec!["75".to_owned(), "76".to_owned()];
    let s0 = fresh_widget_adhkar_session(WidgetAdhkarPeriodKind::Morning, "2026-12-11", &repeats);
    assert_eq!(
        widget_adhkar_session_deep_link("morning-adhkar", &s0, &ids),
        "bayaan://adhkar/morning-adhkar"
    );
    let (s1, c1) = reduce_widget_adhkar_session(
        &s0,
        WidgetAdhkarSessionAction::Count,
        &repeats,
        "morning-adhkar",
        1_000,
    );
    assert!(c1.is_none());
    assert_eq!(s1.index, 0);
    assert_eq!(s1.remaining, 1);

    let (s2, c2) = reduce_widget_adhkar_session(
        &s1,
        WidgetAdhkarSessionAction::Count,
        &repeats,
        "morning-adhkar",
        2_000,
    );
    assert!(c2.is_none());
    assert_eq!(s2.index, 1);
    assert_eq!(
        widget_adhkar_session_deep_link("morning-adhkar", &s2, &ids),
        "bayaan://adhkar/morning-adhkar?dhikr=76"
    );

    let (s3, c3) = reduce_widget_adhkar_session(
        &s2,
        WidgetAdhkarSessionAction::Next,
        &repeats,
        "morning-adhkar",
        5_000,
    );
    assert!(s3.completed);
    let completion = c3.ok_or("expected completion event")?;
    assert_eq!(completion.category, "morning-adhkar");
    assert_eq!(completion.duration_ms, 4_000);
    assert_eq!(completion.dhikr_count, 2);

    // Further actions after completion do not re-emit; Restart resets cleanly.
    let (_, c4) = reduce_widget_adhkar_session(
        &s3,
        WidgetAdhkarSessionAction::Count,
        &repeats,
        "morning-adhkar",
        6_000,
    );
    assert!(c4.is_none());
    let (s_restart, _) = reduce_widget_adhkar_session(
        &s3,
        WidgetAdhkarSessionAction::Restart,
        &repeats,
        "morning-adhkar",
        7_000,
    );
    assert!(!s_restart.completed);
    assert_eq!(s_restart.index, 0);
    assert_eq!(
        resolve_widget_adhkar_session(
            Some(&s2),
            WidgetAdhkarPeriodKind::Morning,
            "2026-12-12",
            &repeats
        )
        .index,
        0
    );

    // Resolvers: PinnedReciter, RecentlyPlayed, LibraryShelf.
    let now_ms = 1_796_994_000_000i64;
    let mut empty_input = sample_widget_bundle_input(now_ms, "2026-12-11");
    empty_input.recent_tracks.clear();
    empty_input.queue_tracks.clear();
    let empty_bundle = build_complete_widget_bundle(&empty_input, &day1)?;
    let rec_shelf = resolve_recently_played_shelf(Some(&empty_bundle.snapshot), 4);
    assert!(rec_shelf.is_suggestion);
    assert_eq!(
        rec_shelf
            .tracks
            .iter()
            .map(|t| t.surah_id)
            .collect::<Vec<_>>(),
        vec![1, 18, 36, 67]
    );
    assert_eq!(empty_bundle.snapshot.up_next.len(), 1); // Surah of the Day fallback!

    assert_eq!(
        resolve_pinned_reciter(
            Some("unknown-id"),
            Some(&empty_bundle.catalog),
            Some(&empty_bundle.snapshot)
        ),
        PinnedReciterWidgetState::Unavailable
    );
    assert_eq!(
        resolve_pinned_reciter(None, None, None),
        PinnedReciterWidgetState::Unset
    );
    assert!(matches!(
        resolve_pinned_reciter(
            Some("rec-mishary"),
            Some(&empty_bundle.catalog),
            Some(&empty_bundle.snapshot)
        ),
        PinnedReciterWidgetState::Ready { ref rows, .. } if rows.len() == 3
    ));

    assert!(matches!(
        resolve_library_shelf(None, Some(&empty_bundle.content)),
        LibraryShelfWidgetState::Downloads { count: 1, .. }
    ));
    assert!(matches!(
        resolve_library_shelf(Some("playlist:pl-friday"), Some(&empty_bundle.content)),
        LibraryShelfWidgetState::Playlist { .. }
    ));
    assert!(matches!(
        resolve_library_shelf(Some("playlist:deleted"), Some(&empty_bundle.content)),
        LibraryShelfWidgetState::PlaylistUnavailable { .. }
    ));
    assert!(matches!(
        resolve_library_shelf(None, None),
        LibraryShelfWidgetState::NoContent { .. }
    ));

    assert_eq!(WIDGET_BEDTIME_DEFAULT_SURAH_ID, 67);
    assert_eq!(WIDGET_BEDTIME_DEFAULT_SLEEP_MINUTES, 30);
    assert_eq!(WIDGET_QUICK_SURAH_DEFAULTS, [18, 36, 67, 56]);
    Ok(())
}

#[test]
fn drain_pending_widget_tasbeeh_reconciles_resets_stale_days_and_legacy_payloads() -> TestResult {
    let user_db = UserDb::open_in_memory()?;
    let today = make_time(2026, 12, 11, 6, 10, 0);
    let today_ymd = today.date_ymd();
    let now_ms = 1_796_994_000_000i64;

    // Seed an existing count of 15 for dhikr "91" today.
    let _ = user_db.set_tasbih_count("91", &today_ymd, 15, 100, now_ms - 10_000)?;

    // Build pending queue with:
    // - stale entry from yesterday (must be dropped)
    // - 2 taps on "91", then reset=true on "91", then 4 taps on "91" -> final count must be 4!
    // - 3 taps on "96" -> final count must be 3!
    let mut pending = vec![PendingTasbeehEntry {
        dhikr_id: "91".to_owned(),
        count: 9,
        day: Some("2026-12-10".to_owned()),
        reset: false,
        target_count: None,
    }];
    pending = append_pending_tasbeeh(&pending, "91", &today_ymd, false);
    pending = append_pending_tasbeeh(&pending, "91", &today_ymd, false);
    assert_eq!(pending.len(), 1); // yesterday dropped, two taps coalesced into count=2
    assert_eq!(pending[0].count, 2);
    pending = append_pending_tasbeeh(&pending, "91", &today_ymd, true);
    for _ in 0..4 {
        pending = append_pending_tasbeeh(&pending, "91", &today_ymd, false);
    }
    for _ in 0..3 {
        pending = append_pending_tasbeeh(&pending, "96", &today_ymd, false);
    }

    // Optimistic display count before drain must already show 4 for "91".
    let snap_entry = WidgetTasbeehEntry {
        count: 15,
        target: 100,
        day: today_ymd.clone(),
    };
    assert_eq!(
        tasbeeh_display_count(Some(&snap_entry), &pending, "91", &today_ymd),
        4
    );

    // Inject a stale entry into the wire JSON to verify reconcile drops it too.
    let mut wire = pending;
    wire.push(PendingTasbeehEntry {
        dhikr_id: "91".to_owned(),
        count: 50,
        day: Some("2026-12-09".to_owned()),
        reset: false,
        target_count: None,
    });
    let json = serde_json::to_string(&wire)?;

    let mut targets = BTreeMap::new();
    targets.insert("91".to_owned(), 100);
    targets.insert("96".to_owned(), 100);

    let report =
        reconcile_pending_widget_tasbeeh_into_db(&user_db, &json, &today, now_ms, &targets)?;
    assert_eq!(report.local_ymd, "2026-12-11");
    assert_eq!(report.resets_applied, 1);
    assert_eq!(report.applied_increments, 7); // 4 on "91" + 3 on "96"
    assert_eq!(report.stale_entries_dropped, 1);

    assert_eq!(
        user_db
            .get_tasbih_progress("91", &today_ymd)?
            .map(|p| p.count),
        Some(4)
    );
    assert_eq!(
        user_db
            .get_tasbih_progress("96", &today_ymd)?
            .map(|p| p.count),
        Some(3)
    );

    // Legacy FFI object map payload also reconciles cleanly.
    let legacy_map = r#"{"96": 5, "92": {"delta": 10, "targetCount": 10}}"#;
    let legacy_entries = parse_pending_tasbeeh(legacy_map)?;
    let (legacy_ops, stale) = plan_tasbeeh_ops(&legacy_entries, &today_ymd);
    assert_eq!(stale, 0);
    assert_eq!(legacy_ops.get("96").map(|o| o.increments), Some(5));
    assert_eq!(legacy_ops.get("92").map(|o| o.increments), Some(10));

    let report2 = reconcile_pending_widget_tasbeeh_into_db(
        &user_db,
        legacy_map,
        &today,
        now_ms + 1,
        &targets,
    )?;
    assert_eq!(report2.applied_increments, 15);
    assert_eq!(
        user_db
            .get_tasbih_progress("96", &today_ymd)?
            .map(|p| p.count),
        Some(8)
    );
    assert_eq!(
        user_db
            .get_tasbih_progress("92", &today_ymd)?
            .map(|p| p.count),
        Some(10)
    );
    assert!(parse_pending_tasbeeh("{bad json").is_err());
    Ok(())
}

// ═════════════════════════════════════════════════════════════════════════════
// 4. CarPlay & Android Auto Snapshot, 250-Reciter Cap, 30 Juz, Artwork Base,
//    6 Search Recents Ring Buffer & Voice Search (IR-AND-003)
// ═════════════════════════════════════════════════════════════════════════════

#[test]
fn car_snapshot_enforces_4_tabs_250_reciter_cap_30_juz_artwork_base_and_6_recents() -> TestResult {
    // Build 320 reciters (15 favorites + 305 non-favorites) to verify the 250-reciter cap.
    let mut reciters = Vec::with_capacity(320);
    for i in 0..15 {
        reciters.push(sample_reciter(
            &format!("fav-{i:02}"),
            &format!("Z-Favorite Reciter {i:02}"),
            true,
            false,
        ));
    }
    reciters.push(sample_reciter("rec-mishary", "Mishary Alafasi", true, true));
    for i in 0..304 {
        reciters.push(sample_reciter(
            &format!("rec-{i:03}"),
            &format!("Reciter {i:03}"),
            false,
            false,
        ));
    }

    // @ai-start
    // One recent per reciter: a second surah by the same reciter would replace its card.
    let recent_reciter = |i: u16| match i {
        2 => "rec-mishary".to_owned(),
        _ => format!("rec-{i:03}"),
    };
    // @ai-end
    // Build 10 recent tracks to verify Jump Back In keeps 10 and Search Recents caps at 6.
    let now_ms = 1_796_994_000_000i64;
    let recent_tracks: Vec<PlannerTrackInput> = (1u16..=10)
        .map(|i| PlannerTrackInput {
            surah_id: i,
            surah_name: None,
            reciter_id: recent_reciter(i), // @ai
            reciter_name: "Mishary Alafasi".to_owned(),
            rewayat_id: Some(format!("rw-{}-hafs", recent_reciter(i))), // @ai
            is_user_upload: false,
            user_recitation_id: None,
            progress: if i == 1 {
                0.97 // FullyPlayed
            } else if i == 2 {
                0.45 // PartiallyPlayed
            } else {
                0.0 // NotPlayed
            },
            duration_sec: 600.0,
            timestamp_ms: now_ms - i64::from(i) * 1_000,
        })
        .collect();

    // Friday daytime -> Friday Al-Kahf card must appear in For right now.
    let friday = make_time(2026, 12, 11, 6, 14, 0);
    let input = CarSnapshotInput {
        now_unix_ms: now_ms,
        reciters,
        default_reciter_id: Some("rec-mishary".to_owned()),
        recent_tracks,
        loved_tracks: vec![PlannerLovedTrackInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 18,
            timestamp_ms: now_ms - 500,
            is_user_upload: false,
        }],
        downloads: vec![PlannerDownloadInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 2,
            completed: true,
            download_date_ms: now_ms - 2_000,
        }],
        user_playlists: vec![PlannerUserPlaylistInput {
            id: "pl-commute".to_owned(),
            name: "Commute".to_owned(),
            color: "#0F766E".to_owned(),
            updated_at_ms: now_ms - 3_000,
            items: vec![PlannerPlaylistItemInput {
                id: "item-1".to_owned(),
                surah_id: 36,
                reciter_id: "rec-mishary".to_owned(),
                rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
                order_index: 0,
                user_recitation_id: None,
            }],
        }],
        system_playlists: vec![PlannerSystemPlaylistInput {
            id: "evening-serenity".to_owned(),
            title: "Evening Serenity".to_owned(),
            subtitle: "Calm surahs".to_owned(),
            background_color: "#1D4ED8".to_owned(),
            order: 1,
            items: vec![(67, None), (36, None)],
        }],
        // @ai-start
        uploads: vec![PlannerUploadInput {
            id: "up-1".to_owned(),
            original_filename: "taraweeh-clip.m4a".to_owned(),
            surah_id: Some(18),
            playable: true,
            ..PlannerUploadInput::default()
        }],
        play_counts: Vec::new(),
        // @ai-end
        uploads_enabled: true,
        surah_artwork_base: None,
    };

    let snap = build_car_snapshot(&input, &friday)?;
    let cov = validate_car_snapshot_coverage(&snap);
    assert!(cov.is_valid(), "car coverage failed: {:?}", cov.errors);

    // 1. Exact 4 root tabs + CarPlay tab overflow rule.
    assert_eq!(
        snap.tabs,
        [
            CarTabKind::Home,
            CarTabKind::Library,
            CarTabKind::Reciters,
            CarTabKind::Surahs
        ]
    );
    assert_eq!(CAR_ROOT_TABS.len(), 4);
    assert_eq!(CAR_ROOT_TABS[0].media_id, "tab:home");
    assert_eq!(CAR_ROOT_TABS[3].media_id, "tab:surahs");
    let overflow = resolve_carplay_tab_bar(true, 4);
    assert_eq!(
        overflow.titled_tabs,
        vec![CarTabKind::Home, CarTabKind::Library, CarTabKind::Surahs]
    );
    assert!(overflow.detached_search_tab_enabled);
    let no_siri = resolve_carplay_tab_bar(false, 4);
    assert_eq!(no_siri.titled_tabs.len(), 4);
    assert!(!no_siri.detached_search_tab_enabled);

    // 2. Exact surahArtworkBase & normalization hardening.
    assert_eq!(snap.surah_artwork_base, CAR_SURAH_ARTWORK_BASE);
    assert_eq!(
        snap.surah_artwork_base,
        "https://cdn.thebayaan.com/assets/car/surah/"
    );
    assert_eq!(
        normalize_surah_artwork_base(Some("https://cdn.example.com/cards")),
        "https://cdn.example.com/cards/"
    );
    assert_eq!(
        normalize_surah_artwork_base(Some("http://insecure.example.com/cards/")),
        CAR_SURAH_ARTWORK_BASE
    );
    assert_eq!(
        normalize_surah_artwork_base(Some("https://cdn.example.com/../evil/")),
        CAR_SURAH_ARTWORK_BASE
    );
    assert_eq!(
        build_car_surah_artwork_url(None, 18).as_deref(),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png")
    );
    assert_eq!(
        build_car_surah_artwork_url_for_style(None, 18, false).as_deref(),
        Some("https://cdn.thebayaan.com/assets/car/surah/18.png")
    );
    assert_eq!(
        build_car_surah_artwork_url_for_style(None, 18, true).as_deref(),
        Some("https://cdn.thebayaan.com/assets/car/surah/18-light.png")
    );
    assert!(build_car_surah_artwork_url(None, 115).is_none());
    assert!(build_car_surah_artwork_url_for_style(None, 0, true).is_none());

    // 3. Reciters hard-capped at 250 with favorites first.
    assert_eq!(snap.total_reciters_before_cap, 320);
    assert_eq!(snap.reciters.len(), CAR_MAX_RECITERS);
    assert!(snap.reciters[..16].iter().all(|r| r.is_favorite));
    assert!(snap.reciters[16..].iter().all(|r| !r.is_favorite));

    // 4. All 114 surahs grouped across Juz 1..=30.
    assert_eq!(snap.surahs.len(), 114);
    let juz_groups = build_car_juz_groups();
    assert_eq!(juz_groups[0].title, "Juz 1\u{2013}2"); // Juz 2 is all Al-Baqarah
    assert_eq!(juz_groups.last().map(|g| g.end_number), Some(30));
    assert_eq!(build_car_all_30_juz_groups().len(), 30);

    // 5. Download status & completion percentage propagated to items.
    let expected_dl_key = car_download_key("rec-mishary", "rw-rec-mishary-hafs", 2);
    assert_eq!(snap.downloaded_keys, vec![expected_dl_key]);
    let jump_sec = snap
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .ok_or("missing jump-back-in")?;
    assert_eq!(jump_sec.items.len(), 10);
    assert_eq!(
        jump_sec.items[0].completion_status,
        CarCompletionStatus::FullyPlayed
    );
    assert_eq!(jump_sec.items[0].progress, Some(0.97));
    assert_eq!(
        jump_sec.items[1].completion_status,
        CarCompletionStatus::PartiallyPlayed
    );
    assert!(jump_sec.items[1].is_downloaded); // Surah 2 is downloaded!
    assert_eq!(
        jump_sec.items[2].completion_status,
        CarCompletionStatus::NotPlayed
    );
    assert_eq!(
        car_completion_for_progress(Some(1.5)),
        (CarCompletionStatus::FullyPlayed, Some(1.0))
    );

    // Friday Al-Kahf appears in For right now; night snapshot includes Bedtime Al-Mulk.
    let for_now = snap
        .home
        .sections
        .iter()
        .find(|s| s.id == "for-now")
        .ok_or("missing for-now")?;
    assert!(for_now.items.iter().any(|i| i.id == "now:kahf"));

    let night = make_time(2026, 12, 10, 5, 22, 0); // Thursday 22:00 (both Friday window + Bedtime!)
    let night_snap = build_car_snapshot(&input, &night)?;
    let night_for_now = night_snap
        .home
        .sections
        .iter()
        .find(|s| s.id == "for-now")
        .ok_or("missing night for-now")?;
    assert!(night_for_now.items.iter().any(|i| i.id == "now:kahf"));
    assert!(night_for_now.items.iter().any(|i| i.id == "now:mulk"));

    // 6. Search recents cap (6) + CarSearchRecentsBuffer ring-buffer semantics.
    assert_eq!(snap.search_recents.len(), CAR_SEARCH_RECENTS_LIMIT);
    assert_eq!(car_search_recents(&snap).len(), CAR_SEARCH_RECENTS_LIMIT);

    let mut ring = CarSearchRecentsBuffer::new();
    assert_eq!(ring.capacity(), 6);
    assert!(ring.is_empty());
    for i in 1..=8u16 {
        ring.push(CarItem {
            id: format!("item-{i}"),
            title: format!("Surah {i}"),
            subtitle: None,
            artwork: CarArtwork::Surah { surah_id: i },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Random,
            },
        });
    }
    assert_eq!(ring.len(), 6);
    assert_eq!(
        ring.to_vec()
            .iter()
            .map(|i| i.id.as_str())
            .collect::<Vec<_>>(),
        vec!["item-8", "item-7", "item-6", "item-5", "item-4", "item-3"]
    );
    // Pushing existing item-5 moves it to front without eviction.
    ring.push(CarItem {
        id: "item-5".to_owned(),
        title: "Surah 5".to_owned(),
        subtitle: None,
        artwork: CarArtwork::Icon {
            name: CarIconName::Loved,
            hex: None,
        },
        progress: None,
        duration: None,
        completion_status: CarCompletionStatus::NotPlayed,
        is_downloaded: false,
        action: CarItemAction::Play {
            request: CarPlayRequest::Random,
        },
    });
    assert_eq!(ring.len(), 6);
    assert_eq!(ring.to_vec()[0].id, "item-5");
    assert!(ring.remove("item-5"));
    assert_eq!(ring.len(), 5);
    let seeded = CarSearchRecentsBuffer::from_items(&jump_sec.items);
    assert_eq!(seeded.len(), 6);
    ring.clear();
    assert!(ring.is_empty());

    // Rate cycling & page slicing helpers.
    assert_eq!(CAR_PLAYBACK_RATES, [0.75, 1.0, 1.25, 1.5]);
    assert_eq!(car_next_playback_rate(0.75), 1.0);
    assert_eq!(car_next_playback_rate(1.5), 0.75);
    assert_eq!(car_slice_page(&[1, 2, 3, 4, 5], 1, 2), vec![3, 4]);
    assert!(car_slice_page(&[1, 2, 3], 5, 2).is_empty());

    Ok(())
}

#[test]
fn car_voice_search_and_aliases_match_siri_and_android_auto_contract() -> TestResult {
    let now_ms = 1_796_994_000_000i64;
    let time = make_time(2026, 12, 11, 6, 12, 0);
    let input = CarSnapshotInput {
        now_unix_ms: now_ms,
        reciters: vec![
            sample_reciter("rec-mishary", "Mishary Alafasi", true, true),
            sample_reciter("rec-sudais", "Abdulrahman Alsudaes", false, false),
        ],
        default_reciter_id: Some("rec-mishary".to_owned()),
        recent_tracks: vec![PlannerTrackInput {
            surah_id: 18,
            surah_name: Some("Al-Kahf".to_owned()),
            reciter_id: "rec-mishary".to_owned(),
            reciter_name: "Mishary Alafasi".to_owned(),
            rewayat_id: Some("rw-rec-mishary-hafs".to_owned()),
            is_user_upload: false,
            user_recitation_id: None,
            progress: 0.25,
            duration_sec: 1200.0,
            timestamp_ms: now_ms - 1_000,
        }],
        loved_tracks: vec![PlannerLovedTrackInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 36,
            timestamp_ms: now_ms - 2_000,
            is_user_upload: false,
        }],
        downloads: vec![PlannerDownloadInput {
            reciter_id: "rec-mishary".to_owned(),
            rewayat_id: "rw-rec-mishary-hafs".to_owned(),
            surah_id: 67,
            completed: true,
            download_date_ms: now_ms - 3_000,
        }],
        user_playlists: Vec::new(),
        system_playlists: Vec::new(),
        // @ai-start
        uploads: vec![PlannerUploadInput {
            id: "up-1".to_owned(),
            original_filename: "my-recitation.m4a".to_owned(),
            playable: true,
            ..PlannerUploadInput::default()
        }],
        play_counts: Vec::new(),
        // @ai-end
        uploads_enabled: true,
        surah_artwork_base: None,
    };

    let snap = build_car_snapshot(&input, &time)?;

    // Text folding / phonetic / fuzzy primitives.
    assert_eq!(car_voice_normalize("Surat Al-Kahf"), "kahf");
    assert_eq!(car_voice_normalize("الكهف"), "كهف");
    assert_eq!(
        car_voice_tokens("Sheikh Mishary Al-Afasy"),
        vec!["mishary", "afasy"]
    );
    assert_eq!(car_voice_phonetic("yaseen"), car_voice_phonetic("yasin"));
    assert_eq!(car_voice_phonetic("baqarah"), car_voice_phonetic("baqara"));
    assert_eq!(car_voice_distance("kahf", "kaf"), 1);
    assert!(car_voice_is_near("mishary", "mishari"));
    assert_eq!(
        car_voice_split_reciter("Al-Kahf by Mishary"),
        ("Al-Kahf".to_owned(), Some("Mishary".to_owned()))
    );

    // 1. "Al-Kahf by Sudais" resolves Surah 18 with Sudais.
    let kahf_sudais = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("Surah Al-Kahf by Sudais"),
        None,
        false,
        false,
        5,
    );
    assert!(!kahf_sudais.is_empty());
    assert_eq!(kahf_sudais[0].kind, CarVoiceMatchKind::Item);
    assert_eq!(
        kahf_sudais[0].artist.as_deref(),
        Some("Abdulrahman Alsudaes")
    );
    assert!(matches!(
        kahf_sudais[0].request,
        CarPlayRequest::Surah {
            surah_id: 18,
            ref reciter_id,
            ..
        } if reciter_id == "rec-sudais"
    ));

    // 2. Phonetic spelling "Yaseen" resolves Surah 36.
    let yaseen = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("Yaseen"),
        None,
        false,
        false,
        5,
    );
    assert!(!yaseen.is_empty());
    assert!(matches!(
        yaseen[0].request,
        CarPlayRequest::Surah { surah_id: 36, .. }
    ));

    // 3. List aliases: "my liked" (with shuffle) -> Loved, "offline" -> Downloads, "recordings" -> Uploads.
    let aliases = car_voice_list_aliases();
    assert!(aliases["loved"].contains(&"liked".to_owned()));
    assert!(aliases["downloads"].contains(&"offline".to_owned()));
    assert!(aliases["uploads"].contains(&"recordings".to_owned()));

    let liked = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("my liked"),
        None,
        false,
        true,
        5,
    );
    assert!(!liked.is_empty());
    assert_eq!(liked[0].kind, CarVoiceMatchKind::Playlist);
    assert_eq!(
        liked[0].request,
        CarPlayRequest::Loved {
            shuffle: Some(true),
            start_index: Some(0)
        }
    );

    let offline = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("offline"),
        None,
        false,
        false,
        5,
    );
    assert!(!offline.is_empty());
    assert_eq!(
        offline[0].request,
        CarPlayRequest::Downloads {
            start_index: Some(0)
        }
    );

    let recordings = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("recordings"),
        None,
        true,
        false,
        5,
    );
    assert!(!recordings.is_empty());
    assert_eq!(
        recordings[0].request,
        CarPlayRequest::Uploads {
            start_index: Some(0)
        }
    );

    // 4. Reciter-only spoken query "Play Mishary" resumes their latest Jump Back In track.
    let mishary = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some("Mishary"),
        None,
        false,
        false,
        5,
    );
    assert!(!mishary.is_empty());
    assert_eq!(mishary[0].artist.as_deref(), Some("Mishary Alafasi"));

    // 5. Empty query resumes top Jump Back In entry.
    let resume = car_voice_search(
        &snap,
        CarVoiceSurface::Siri,
        Some(""),
        None,
        false,
        false,
        5,
    );
    assert_eq!(resume.len(), 1);
    assert_eq!(
        resume[0].request,
        CarPlayRequest::Resume {
            recitation_id: None
        }
    );

    // Vocabulary metadata donated for Siri & Android Auto.
    assert!(
        snap.voice_search
            .reciter_vocabulary
            .contains(&"Mishary Alafasi".to_owned())
    );
    assert_eq!(snap.voice_search.library_surah_count, 114);
    Ok(())
}

#[test]
fn real_widget_ayat_json_and_full_snapshot_json_roundtrip() -> TestResult {
    // Validate against real production targets/widgets/ayat.json if available in develop-ref.
    if let Some(ayat_path) = develop_ref_root()
        .map(|r| r.join("targets/widgets/ayat.json"))
        .filter(|p| p.is_file())
    {
        let raw = std::fs::read_to_string(&ayat_path)?;
        let ayat: Vec<StaticAyahEntry> = serde_json::from_str(&raw)?;
        assert!(ayat.len() >= 100);
        let t = make_time(2026, 12, 11, 6, 9, 0);
        let idx = ayah_of_the_day_index(&t, ayat.len()).ok_or("missing real ayat index")?;
        let chosen = &ayat[idx];
        assert!((1..=114).contains(&chosen.surah_id));
        assert!(chosen.ayah >= 1);
        let link = format!("bayaan://quran/{}?ayah={}", chosen.surah_id, chosen.ayah);
        let parsed = parse_deep_link(&link)?;
        assert_eq!(
            parsed.route,
            DeepLinkRoute::QuranSurah {
                surah: chosen.surah_id,
                ayah: Some(chosen.ayah),
                rewayah: None,
                theme: None,
            }
        );
    } else {
        eprintln!(
            "skipping external fixture check (path not present in CI): develop-ref/targets/widgets/ayat.json"
        );
    }

    // Full JSON round-trip of CompleteWidgetBundleSnapshot & CarSnapshotDocument.
    let now_ms = 1_796_994_000_000i64;
    let time = make_time(2026, 12, 11, 6, 9, 0);
    let w_input = sample_widget_bundle_input(now_ms, &time.date_ymd());
    let w_bundle = build_complete_widget_bundle(&w_input, &time)?;
    let w_json = serde_json::to_string(&w_bundle)?;
    let w_decoded: widget_car_planner::CompleteWidgetBundleSnapshot =
        serde_json::from_str(&w_json)?;
    assert_eq!(w_decoded.snapshot.version, 1);
    assert_eq!(w_decoded.content.version, 1);
    assert_eq!(w_decoded.catalog.version, 1);

    let car_input = CarSnapshotInput {
        now_unix_ms: now_ms,
        reciters: vec![sample_reciter("rec-mishary", "Mishary Alafasi", true, true)],
        default_reciter_id: Some("rec-mishary".to_owned()),
        uploads_enabled: true,
        ..CarSnapshotInput::default()
    };
    let car_snap = build_car_snapshot(&car_input, &time)?;
    let car_json = serde_json::to_string(&car_snap)?;
    let car_decoded: widget_car_planner::CarSnapshotDocument = serde_json::from_str(&car_json)?;
    assert_eq!(car_decoded.surah_artwork_base, CAR_SURAH_ARTWORK_BASE);
    assert_eq!(car_decoded.tabs.len(), 4);
    Ok(())
}

#[test]
fn m9_m2_widget_artwork_requests_and_pending_events_parsers() -> TestResult {
    // 1. Canonical JSON object written by WidgetStores.swift:24-33.
    let parsed = parse_widget_artwork_requests(
        r#"{"surahIds":[18,36,18,0,115],"reciterIds":["mishary","sudais","mishary","  "]}"#,
    );
    assert_eq!(parsed.surah_ids, vec![18, 36]);
    assert_eq!(
        parsed.reciter_ids,
        vec!["mishary".to_owned(), "sudais".to_owned()]
    );

    // 2. Legacy string-array fallback.
    let legacy =
        parse_widget_artwork_requests(r#"["surah-1","surah-18.jpg","reciter:husary","67"]"#);
    assert_eq!(legacy.surah_ids, vec![1, 18, 67]);
    assert_eq!(legacy.reciter_ids, vec!["husary".to_owned()]);

    // 3. Reciter cap enforced at 50.
    let many: Vec<String> = (1..=65).map(|i| format!(r#""rec-{i}""#)).collect();
    let capped = parse_widget_artwork_requests(&format!(
        r#"{{"surahIds":[],"reciterIds":[{}]}}"#,
        many.join(",")
    ));
    assert_eq!(capped.reciter_ids.len(), WIDGET_MAX_REQUESTED_RECITERS);
    assert_eq!(WIDGET_ALWAYS_CACHED_SURAHS, [1, 18, 36, 56, 67]);

    // 4. Malformed / empty input returns empty safely.
    assert_eq!(
        parse_widget_artwork_requests(""),
        WidgetArtworkRequests::default()
    );
    assert_eq!(
        parse_widget_artwork_requests("{bad"),
        WidgetArtworkRequests::default()
    );

    // 5. Pending widget events written by WidgetStores.swift:82-97.
    let events = parse_widget_pending_events(
        r#"[
            {"name":"adhkar_session_completed","props":{"period":"morning","totalCount":23},"completedAtMs":1796994000123.0},
            {"name":"  ","props":{},"completedAtMs":123},
            {"name":"tasbeeh_goal_reached","props":{"dhikrId":"subhanallah"}}
        ]"#,
    );
    assert_eq!(events.len(), 2);
    assert_eq!(events[0].name, "adhkar_session_completed");
    assert_eq!(events[0].completed_at_ms, Some(1_796_994_000_123));
    assert!(events[0].props_json.contains("\"morning\""));
    assert_eq!(events[1].name, "tasbeeh_goal_reached");
    assert_eq!(events[1].completed_at_ms, None);
    assert!(parse_widget_pending_events("not-json").is_empty());
    Ok(())
}
