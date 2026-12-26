//! Milestone 9 (Native Shell, Widgets, CarPlay/Android Auto, Canonical Deep-Link Router
//! & Android IR-AND-003) authoritative contract & verification test suite.
//!
//! Zero `unwrap()`, zero `expect()`, zero `unsafe`, zero Apple/Android OS dependencies.

#[path = "../../src/widget_car_planner.rs"]
mod widget_car_planner;

mod car;
mod shell_and_links;
mod widget_bundles;
mod widget_queues;

// @ai-start
// The planner source included above reads `crate::adhkar` and `crate::catalog_data`.
use bayaan_content::{adhkar, catalog_data};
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
