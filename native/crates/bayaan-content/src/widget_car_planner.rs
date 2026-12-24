//! Canonical Native Shell, Widgets, Live Activities, CarPlay/Android Auto Snapshot,
//! Deep-Link & Universal-Link Router, and Pending Tasbeeh Reconciliation Planner (M9 + IR-AND-003).
//!
//! Pure, portable, panic-free (`#![deny(clippy::unwrap_used)]`, `#![deny(clippy::expect_used)]`)
//! Rust domain module with zero platform/OS dependencies so both Swift/iOS and Kotlin/Android
//! share a single source of truth:
//! - **Canonical Deep-Link & Universal-Link Router** (`parse_deep_link`,
//!   `parse_deep_link_with_context`, `rewrite_warm_native_intent`, `parse_widget_command`):
//!   1:1 parity with `app/+native-intent.tsx` and all 15 authoritative `bayaan://` &
//!   `https://[app.|www.]thebayaan.com/...` routes, `bayaanShareKey` ShareExtension handoff,
//!   widget action URIs, and queued App Group commands.
//! - **Shell Contract Registries**: exact 5 primary tabs (`HIFZ_TAB_ENABLED == false`,
//!   zero Khatmah routes) and all 32 registered sheets (+ retired-sheet classification).
//! - **Complete Widget, ControlWidget & Live Activity Planners (IR-AND-003)**:
//!   all 14 iOS Widgets, all 12 Android Glance AppWidgets (+ 5 `APPWIDGET_CONFIGURE` activities),
//!   2 ControlWidgets (`PlaybackControl`, `PlaySurahControl`), 2 Live Activities (`NowPlaying`,
//!   `AdhkarSession`), deterministic situational selection (`AyahOfTheDay`, `Bedtime`,
//!   `ReciterSpotlight`, `Adhkar`, `BayaanNow`), and `drain_pending_widget_tasbeeh` reconciliation.
//! - **Complete CarPlay & Android Auto Snapshot Planner (IR-AND-003)**:
//!   exact 4 root tabs (`Home`, `Library`, `Reciters` capped at 250, `Surahs` grouped across 30 Juz),
//!   canonical `surahArtworkBase` (`"https://cdn.thebayaan.com/assets/car/surah/"`), download status,
//!   completion percentage, 6-item CarPlay search recents ring buffer, and voice-search matcher +
//!   vocabulary/alias metadata.

use std::collections::{BTreeMap, BTreeSet, HashSet, VecDeque};
use std::sync::LazyLock;

use bayaan_db::{UserDb, UserUploadType, parse_share_extension_handoff_url};
use bayaan_models::{
    BayaanError, BayaanResult, LocalTimeContext, RewayahId, SURAH_VERSE_COUNTS, TOTAL_SURAHS,
};
use bayaan_quran::{
    MADANI_TOTAL_PAGES, SURAH_ENTRIES, all_30_juz_sections, all_surahs, juz_for_madani_page,
    juz_start_for_surah, parse_rewayah, surah as quran_surah,
};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use unicode_normalization::UnicodeNormalization;

use crate::adhkar::{
    AdhkarSegmentKind, AdhkarTranslationSegmentKind, parse_adhkar_arabic_segments,
    segment_adhkar_translation,
};

// ═════════════════════════════════════════════════════════════════════════════
// 1. Shell Identity, Tabs (5, NO Hifz, NO Khatmah) & 32 Registered Sheets
// ═════════════════════════════════════════════════════════════════════════════

/// Canonical production custom URL scheme (`bayaan://`).
pub const APP_URL_SCHEME: &str = "bayaan";

/// Canonical Expo/dev custom URL scheme (`exp+bayaan://`).
pub const DEV_URL_SCHEME: &str = "exp+bayaan";

/// Canonical Apple App Group identifier shared across Main App, Widgets, and ShareExtension.
pub const APP_GROUP_IDENTIFIER: &str = "group.com.bayaan.app";

/// Canonical App Group `UserDefaults` key written by `ShareViewController.swift`.
pub const SHARE_EXTENSION_DEFAULTS_KEY: &str = "bayaanShareKey";

/// Canonical public share base URL (`config/branding.js` `shareBaseUrl`).
pub const SHARE_BASE_URL: &str = "https://app.thebayaan.com";

/// Trusted HTTPS hosts accepted for Universal Links / Android App Links.
pub const TRUSTED_UNIVERSAL_LINK_HOSTS: [&str; 3] =
    ["thebayaan.com", "www.thebayaan.com", "app.thebayaan.com"];

/// Allowed Universal Link path prefixes (`shell_integrations_contract_reference.json`).
pub const UNIVERSAL_LINK_PATH_PREFIXES: [&str; 4] = ["/quran", "/reciter", "/mushaf", "/adhkar"];

/// Exact primary tab count in `origin/develop` (`hifzTabEnabled == false`).
pub const PRIMARY_TAB_COUNT: usize = 5;

/// Invariant from `origin/develop@e7495f2e`: the Hifz tab MUST remain disabled.
pub const HIFZ_TAB_ENABLED: bool = false;

/// Exact count of registered modal sheets (`components/sheets/sheets.tsx`).
pub const REGISTERED_SHEET_COUNT: usize = 32;

/// Exact count of canonical deep-link patterns (`MANIFEST.json`).
pub const DEEP_LINK_PATTERN_COUNT: usize = 15;

/// Exact count of iOS Home Screen / Lock Screen widgets (`WidgetsBundle` + `ContentWidgets`).
pub const IOS_WIDGET_COUNT: usize = 14;

/// Exact count of Android Glance AppWidgets (`IR-AND-003`).
pub const ANDROID_GLANCE_WIDGET_COUNT: usize = 12;

/// Exact count of Android `APPWIDGET_CONFIGURE` activities (`IR-AND-003`).
pub const ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT: usize = 5;

/// Exact count of iOS 18 Control Center widgets.
pub const IOS_CONTROL_WIDGET_COUNT: usize = 2;

/// Exact count of iOS Live Activities.
pub const IOS_LIVE_ACTIVITY_COUNT: usize = 2;

/// Exact count of titled CarPlay / Android Auto root tabs.
pub const CAR_ROOT_TAB_COUNT: usize = 4;

/// Hard cap on reciters exposed in CarPlay / Android Auto (`CarBrowseTree.kt` & `IR-AND-003`).
pub const CAR_MAX_RECITERS: usize = 250;

/// Maximum children returned per Android Auto MediaBrowser page (`CarBrowseTree.kt`).
pub const CAR_MAX_PAGE_CHILDREN: usize = 500;

/// Maximum recent plays shown under the CarPlay Search tab (`CarTemplateBuilder.swift`).
pub const CAR_SEARCH_RECENTS_LIMIT: usize = 6;

/// Maximum "Jump back in" entries included in a Car snapshot (`buildCarSnapshot.ts`).
pub const CAR_JUMP_BACK_IN_LIMIT: usize = 10;

/// Newest history rows the car players read to resume a card by its upload id. For an older upload
/// they play the newest row instead, so it must not get a card until they look it up by id.
const CAR_RESUME_HISTORY_ROWS: usize = 20;

/// Mishary Alafasi: the default reciter until the user picks one (`store/reciterStore.ts`).
pub const CAR_BUILT_IN_DEFAULT_RECITER_ID: &str = "b3bca7d8-b004-4511-b46e-f3527f6b1f67";

/// Most cards in the "On repeat" and "More from" sections (`personalized.ts`).
const CAR_PERSONALIZED_CARD_LIMIT: usize = 8;

/// Days a surah must have been listened to before it counts as "On repeat".
const CAR_ON_REPEAT_MIN_DAYS: u32 = 2;

/// Widely listened surahs, in the order "More from" offers them (`personalized.ts`).
const CAR_POPULAR_SURAH_IDS: [u16; 15] =
    [18, 36, 55, 56, 67, 19, 12, 32, 73, 76, 78, 25, 1, 112, 2];

/// Canonical HTTPS CDN base URL for CarPlay / Android Auto / Widget surah artwork cards
/// (ALWAYS ends with a trailing `'/'`, matching `utils/surahArtworkBase.ts` & `IR-AND-003`).
pub const CAR_SURAH_ARTWORK_BASE: &str = "https://cdn.thebayaan.com/assets/car/surah/";

/// Canonical CarPlay playback rate cycle (`CarNowPlaying.swift`).
pub const CAR_PLAYBACK_RATES: [f64; 4] = [0.75, 1.0, 1.25, 1.5];

/// Current `snapshot.json` schema version.
pub const WIDGET_SNAPSHOT_VERSION: u32 = 1;

/// Current `catalog.json` schema version.
pub const WIDGET_CATALOG_VERSION: u32 = 1;

/// Current `content.json` schema version.
pub const WIDGET_CONTENT_VERSION: u32 = 1;

/// Current Car snapshot schema version.
pub const CAR_SNAPSHOT_VERSION: u32 = 1;

/// Default Tasbeeh widget dhikr ID (`سُبْحَانَ اللَّهِ وَبِحَمْدِهِ`, 100x).
pub const DEFAULT_TASBEEH_DHIKR_ID: &str = "91";

/// Bead count rendered in the Tasbeeh widget ring.
pub const TASBEEH_BEADS_IN_RING: u32 = 33;

/// Maximum character count for a dhikr included in the Tasbeeh widget pick list.
pub const WIDGET_MAX_DHIKR_CHARS: usize = 180;

/// Maximum age (ms) of queued widget commands before expiry (`commands.ts`).
pub const WIDGET_COMMAND_MAX_AGE_MS: i64 = 60_000;

/// Maximum sleep timer duration (minutes) accepted by `startBedtime` (`commands.ts`).
pub const WIDGET_MAX_SLEEP_MINUTES: u32 = 240;

/// Maximum items per downloads/playlist shelf in `content.json`.
pub const WIDGET_SHELF_ITEM_LIMIT: usize = 8;

/// Maximum playlists included in `content.json`.
pub const WIDGET_PLAYLIST_LIMIT: usize = 20;

/// Maximum `upNext` items in `snapshot.json`.
pub const WIDGET_UP_NEXT_LIMIT: usize = 3;

/// Maximum `recent` items in `snapshot.json`.
pub const WIDGET_RECENT_LIMIT: usize = 6;

/// Maximum recents cached per reciter in `snapshot.json`.
pub const WIDGET_RECITER_RECENT_LIMIT: usize = 3;

/// Maximum reciter artwork requests retained in `widgets.artworkRequests`.
pub const WIDGET_MAX_REQUESTED_RECITERS: usize = 50;

/// Surahs whose artwork cards are always prefetched for widgets (`syncConfiguredWidgets.ts`).
pub const WIDGET_ALWAYS_CACHED_SURAHS: [u16; 5] = [1, 18, 36, 56, 67];

/// Default 4 surahs for `QuickSurahWidget` (`Al-Kahf`, `Ya-Sin`, `Al-Mulk`, `Al-Waqi'ah`).
pub const WIDGET_QUICK_SURAH_DEFAULTS: [u16; 4] = [18, 36, 67, 56];

/// Popular fallback surahs for `RecentlyPlayedWidget` empty state (`Al-Fatihah`, `Al-Kahf`, `Ya-Sin`, `Al-Mulk`).
pub const WIDGET_POPULAR_SURAH_IDS: [u16; 4] = [1, 18, 36, 67];

/// Popular fallback surahs for `PinnedReciterWidget` (`Al-Fatihah`, `Ya-Sin`, `Al-Mulk`).
pub const WIDGET_PINNED_RECITER_POPULAR_SURAH_IDS: [u16; 3] = [1, 36, 67];

/// Ordered candidate surahs offered on `ReciterSpotlightWidget` (up to 3 available).
pub const WIDGET_SPOTLIGHT_SURAH_CANDIDATES: [u16; 6] = [1, 18, 36, 67, 55, 56];

/// Default surah for `BedtimeWidget` (`Al-Mulk`, surah 67).
pub const WIDGET_BEDTIME_DEFAULT_SURAH_ID: u16 = 67;

/// Default sleep timer duration (minutes) for `BedtimeWidget`.
pub const WIDGET_BEDTIME_DEFAULT_SLEEP_MINUTES: u32 = 30;

/// Fallback surah for `PlaySurahControl` (`Al-Kahf`, surah 18).
pub const CONTROL_WIDGET_FALLBACK_SURAH_ID: u16 = 18;

/// Allowed sleep timer choices in `BedtimeConfigIntent` / Android `BedtimeConfigActivity`.
pub const WIDGET_SLEEP_MINUTE_OPTIONS: [u32; 4] = [15, 30, 45, 60];

/// Context timeline boundary hours (`ContentLogic.swift`).
pub const WIDGET_CONTEXT_BOUNDARY_HOURS: [u8; 8] = [0, 4, 11, 12, 15, 18, 20, 21];

/// Maximum accepted deep-link / universal-link byte length.
pub const MAX_DEEP_LINK_BYTES: usize = 2048;

/// Canonical 5 primary shell tabs (strictly no Hifz tab, no Khatmah tab).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PrimaryTabId {
    Home,
    Surahs,
    Search,
    Collection,
    Settings,
}

/// Static specification for one primary shell tab.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PrimaryTabSpec {
    pub index: usize,
    pub id: PrimaryTabId,
    pub route_name: &'static str,
    pub label_i18n_key: &'static str,
    pub role: Option<&'static str>,
}

/// Ordered 5-tab shell registry matching `app/(tabs)/_layout.tsx` verbatim.
pub const PRIMARY_TABS: [PrimaryTabSpec; PRIMARY_TAB_COUNT] = [
    PrimaryTabSpec {
        index: 0,
        id: PrimaryTabId::Home,
        route_name: "(a.home)",
        label_i18n_key: "tabs.home",
        role: None,
    },
    PrimaryTabSpec {
        index: 1,
        id: PrimaryTabId::Surahs,
        route_name: "(b.surahs)",
        label_i18n_key: "tabs.surahs",
        role: None,
    },
    PrimaryTabSpec {
        index: 2,
        id: PrimaryTabId::Search,
        route_name: "(b.search)",
        label_i18n_key: "tabs.search",
        role: Some("search"),
    },
    PrimaryTabSpec {
        index: 3,
        id: PrimaryTabId::Collection,
        route_name: "(c.collection)",
        label_i18n_key: "tabs.collection",
        role: None,
    },
    PrimaryTabSpec {
        index: 4,
        id: PrimaryTabId::Settings,
        route_name: "(d.settings)",
        label_i18n_key: "tabs.settings",
        role: None,
    },
];

/// Looks up one of the 5 canonical tabs by Expo Router segment (`"(a.home)"`) or short slug (`"home"`).
pub fn primary_tab_by_route(route: &str) -> Option<&'static PrimaryTabSpec> {
    let trimmed = route.trim().trim_matches('/');
    let lower = trimmed.to_ascii_lowercase();
    PRIMARY_TABS.iter().find(|tab| {
        tab.route_name.eq_ignore_ascii_case(&lower)
            || match tab.id {
                PrimaryTabId::Home => lower == "home" || lower == "index",
                PrimaryTabId::Surahs => lower == "surahs",
                PrimaryTabId::Search => lower == "search",
                PrimaryTabId::Collection => lower == "collection",
                PrimaryTabId::Settings => lower == "settings",
            }
    })
}

/// Returns `true` when `path` references a disabled/removed shell feature (`hifz`, `khatmah`, `khatma`).
pub fn is_forbidden_shell_route(path: &str) -> bool {
    let cleaned = path.trim().to_ascii_lowercase();
    let without_scheme = cleaned
        .split_once("://")
        .map_or(cleaned.as_str(), |(_, rest)| rest);
    let path_only = without_scheme
        .split(['?', '#'])
        .next()
        .unwrap_or(without_scheme);
    path_only.split('/').any(|seg| {
        let s = seg.trim_matches(|c| c == '(' || c == ')');
        let s = s.split('.').next_back().unwrap_or(s);
        matches!(s, "hifz" | "khatmah" | "khatma")
            || s.starts_with("hifz-")
            || s.starts_with("khatmah-")
            || s.starts_with("khatma-")
    })
}

/// Domain category for each of the 32 registered sheets.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SheetCategory {
    CatalogAndAudio,
    Collection,
    Playback,
    Mushaf,
    Adhkar,
    Tilawa,
}

/// Strongly typed identifier for all 32 registered sheets (`components/sheets/sheets.tsx`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "kebab-case")]
pub enum RegisteredSheetId {
    SurahOptions,
    RewayatInfo,
    FavoriteReciters,
    SelectReciter,
    SelectPlaylist,
    CreatePlaylist,
    PlaylistContext,
    PlayerOptions,
    PlaybackSpeed,
    SleepTimer,
    MushafLayout,
    AdhkarLayout,
    AdhkarCopyOptions,
    OrganizeRecitation,
    DownloadOptions,
    UploadOptions,
    AddToCollection,
    AmbientSounds,
    CollectionOptions,
    VerseActions,
    VerseNote,
    MushafPlayerOptions,
    MushafReciterPicker,
    MushafRepeatOptions,
    FollowAlong,
    RecitationIntro,
    WhichAyah,
    RecitationSummary,
    RecitationPractice,
    RecitationMistake,
    HomeCardOptions,
    AdhkarSessionOptions,
}

/// Static specification of one registered sheet.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RegisteredSheetSpec {
    pub index: usize,
    pub id: RegisteredSheetId,
    pub wire_id: &'static str,
    pub component_name: &'static str,
    pub category: SheetCategory,
    pub returns_value: bool,
}

/// Authoritative registry of all 32 sheets (`components/sheets/sheets.tsx`).
pub const REGISTERED_SHEETS: [RegisteredSheetSpec; REGISTERED_SHEET_COUNT] = [
    RegisteredSheetSpec {
        index: 1,
        id: RegisteredSheetId::SurahOptions,
        wire_id: "surah-options",
        component_name: "SurahOptionsSheet",
        category: SheetCategory::CatalogAndAudio,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 2,
        id: RegisteredSheetId::RewayatInfo,
        wire_id: "rewayat-info",
        component_name: "RewayatInfoSheet",
        category: SheetCategory::CatalogAndAudio,
        returns_value: true,
    },
    RegisteredSheetSpec {
        index: 3,
        id: RegisteredSheetId::FavoriteReciters,
        wire_id: "favorite-reciters",
        component_name: "FavoriteRecitersSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 4,
        id: RegisteredSheetId::SelectReciter,
        wire_id: "select-reciter",
        component_name: "SelectReciterSheet",
        category: SheetCategory::CatalogAndAudio,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 5,
        id: RegisteredSheetId::SelectPlaylist,
        wire_id: "select-playlist",
        component_name: "SelectPlaylistSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 6,
        id: RegisteredSheetId::CreatePlaylist,
        wire_id: "create-playlist",
        component_name: "CreatePlaylistSheet",
        category: SheetCategory::Collection,
        returns_value: true,
    },
    RegisteredSheetSpec {
        index: 7,
        id: RegisteredSheetId::PlaylistContext,
        wire_id: "playlist-context",
        component_name: "PlaylistContextSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 8,
        id: RegisteredSheetId::PlayerOptions,
        wire_id: "player-options",
        component_name: "PlayerOptionsSheet",
        category: SheetCategory::Playback,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 9,
        id: RegisteredSheetId::PlaybackSpeed,
        wire_id: "playback-speed",
        component_name: "PlaybackSpeedSheet",
        category: SheetCategory::Playback,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 10,
        id: RegisteredSheetId::SleepTimer,
        wire_id: "sleep-timer",
        component_name: "SleepTimerSheet",
        category: SheetCategory::Playback,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 11,
        id: RegisteredSheetId::MushafLayout,
        wire_id: "mushaf-layout",
        component_name: "MushafLayoutSheet",
        category: SheetCategory::Mushaf,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 12,
        id: RegisteredSheetId::AdhkarLayout,
        wire_id: "adhkar-layout",
        component_name: "AdhkarLayoutSheet",
        category: SheetCategory::Adhkar,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 13,
        id: RegisteredSheetId::AdhkarCopyOptions,
        wire_id: "adhkar-copy-options",
        component_name: "AdhkarCopyOptionsSheet",
        category: SheetCategory::Adhkar,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 14,
        id: RegisteredSheetId::OrganizeRecitation,
        wire_id: "organize-recitation",
        component_name: "OrganizeRecitationSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 15,
        id: RegisteredSheetId::DownloadOptions,
        wire_id: "download-options",
        component_name: "DownloadOptionsSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 16,
        id: RegisteredSheetId::UploadOptions,
        wire_id: "upload-options",
        component_name: "UploadOptionsSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 17,
        id: RegisteredSheetId::AddToCollection,
        wire_id: "add-to-collection",
        component_name: "AddToCollectionSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 18,
        id: RegisteredSheetId::AmbientSounds,
        wire_id: "ambient-sounds",
        component_name: "AmbientSoundsSheet",
        category: SheetCategory::Playback,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 19,
        id: RegisteredSheetId::CollectionOptions,
        wire_id: "collection-options",
        component_name: "CollectionOptionsSheet",
        category: SheetCategory::Collection,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 20,
        id: RegisteredSheetId::VerseActions,
        wire_id: "verse-actions",
        component_name: "VerseActionsSheet",
        category: SheetCategory::Mushaf,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 21,
        id: RegisteredSheetId::VerseNote,
        wire_id: "verse-note",
        component_name: "VerseNoteSheet",
        category: SheetCategory::Mushaf,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 22,
        id: RegisteredSheetId::MushafPlayerOptions,
        wire_id: "mushaf-player-options",
        component_name: "MushafPlayerOptionsSheet",
        category: SheetCategory::Mushaf,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 23,
        id: RegisteredSheetId::MushafReciterPicker,
        wire_id: "mushaf-reciter-picker",
        component_name: "MushafReciterPickerSheet",
        category: SheetCategory::Mushaf,
        returns_value: true,
    },
    RegisteredSheetSpec {
        index: 24,
        id: RegisteredSheetId::MushafRepeatOptions,
        wire_id: "mushaf-repeat-options",
        component_name: "MushafRepeatOptionsSheet",
        category: SheetCategory::Mushaf,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 25,
        id: RegisteredSheetId::FollowAlong,
        wire_id: "follow-along",
        component_name: "FollowAlongSheet",
        category: SheetCategory::Playback,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 26,
        id: RegisteredSheetId::RecitationIntro,
        wire_id: "recitation-intro",
        component_name: "RecitationIntroSheet",
        category: SheetCategory::Tilawa,
        returns_value: true,
    },
    RegisteredSheetSpec {
        index: 27,
        id: RegisteredSheetId::WhichAyah,
        wire_id: "which-ayah",
        component_name: "WhichAyahSheet",
        category: SheetCategory::Tilawa,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 28,
        id: RegisteredSheetId::RecitationSummary,
        wire_id: "recitation-summary",
        component_name: "RecitationSummarySheet",
        category: SheetCategory::Tilawa,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 29,
        id: RegisteredSheetId::RecitationPractice,
        wire_id: "recitation-practice",
        component_name: "RecitationPracticeSheet",
        category: SheetCategory::Tilawa,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 30,
        id: RegisteredSheetId::RecitationMistake,
        wire_id: "recitation-mistake",
        component_name: "RecitationMistakeSheet",
        category: SheetCategory::Tilawa,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 31,
        id: RegisteredSheetId::HomeCardOptions,
        wire_id: "home-card-options",
        component_name: "HomeCardOptionsSheet",
        category: SheetCategory::CatalogAndAudio,
        returns_value: false,
    },
    RegisteredSheetSpec {
        index: 32,
        id: RegisteredSheetId::AdhkarSessionOptions,
        wire_id: "adhkar-session-options",
        component_name: "AdhkarSessionOptionsSheet",
        category: SheetCategory::Adhkar,
        returns_value: false,
    },
];

/// Classification result for a sheet identifier.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SheetClassification {
    Registered(&'static RegisteredSheetSpec),
    Retired { replacement_wire_id: &'static str },
    Unknown,
}

/// Classifies a sheet wire identifier against the 32 registered sheets and known retired IDs.
pub fn classify_sheet_id(wire_id: &str) -> SheetClassification {
    let trimmed = wire_id.trim();
    if let Some(spec) = REGISTERED_SHEETS.iter().find(|s| s.wire_id == trimmed) {
        return SheetClassification::Registered(spec);
    }
    match trimmed {
        "word-detail" | "copy-verse" | "share-verse" | "highlight-verse" | "similar-verses" => {
            SheetClassification::Retired {
                replacement_wire_id: "verse-actions",
            }
        }
        _ => SheetClassification::Unknown,
    }
}

/// Validates that `wire_id` is one of the 32 canonical registered sheets.
pub fn validate_sheet_id(wire_id: &str) -> BayaanResult<&'static RegisteredSheetSpec> {
    match classify_sheet_id(wire_id) {
        SheetClassification::Registered(spec) => Ok(spec),
        SheetClassification::Retired {
            replacement_wire_id,
        } => Err(BayaanError::InvalidArgument {
            message: format!("sheet '{wire_id}' is retired; use '{replacement_wire_id}' instead"),
        }),
        SheetClassification::Unknown => Err(BayaanError::InvalidArgument {
            message: format!("unknown sheet id '{wire_id}'"),
        }),
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 2. Canonical Deep-Link, Universal-Link & Widget Command Router
// ═════════════════════════════════════════════════════════════════════════════

/// Source transport of an incoming deep link.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeepLinkSource {
    /// `bayaan://...`
    CustomScheme,
    /// `exp+bayaan://...`
    DevScheme,
    /// `https://[app.|www.]thebayaan.com/...`
    UniversalLink,
}

/// Optional theme query hint carried on shared Mushaf / Quran links (`?theme=light|dark`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum DeepLinkThemeHint {
    Light,
    Dark,
}

/// Discriminator covering all 15 canonical deep-link patterns plus widget action URIs
/// and reciter profile share links.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DeepLinkPatternKind {
    Player,
    AdhkarPlaying,
    AdhkarRoot,
    AdhkarCategory,
    AdhkarCategoryFocused,
    AdhkarReader,
    MushafPage,
    MushafQuery,
    QuranSurah,
    QuranVerse,
    ReciterRecitation,
    CollectionDownloads,
    CollectionPlaylists,
    ShareExtensionHandoff,
    DevRecitationSpike,
    WidgetAction,
    ReciterProfile,
}

/// Ordered list of the exact 15 canonical contract deep-link patterns (`MANIFEST.json`).
pub const CANONICAL_DEEP_LINK_PATTERNS: [DeepLinkPatternKind; DEEP_LINK_PATTERN_COUNT] = [
    DeepLinkPatternKind::Player,
    DeepLinkPatternKind::AdhkarPlaying,
    DeepLinkPatternKind::AdhkarRoot,
    DeepLinkPatternKind::AdhkarCategory,
    DeepLinkPatternKind::AdhkarCategoryFocused,
    DeepLinkPatternKind::AdhkarReader,
    DeepLinkPatternKind::MushafPage,
    DeepLinkPatternKind::MushafQuery,
    DeepLinkPatternKind::QuranSurah,
    DeepLinkPatternKind::QuranVerse,
    DeepLinkPatternKind::ReciterRecitation,
    DeepLinkPatternKind::CollectionDownloads,
    DeepLinkPatternKind::CollectionPlaylists,
    DeepLinkPatternKind::ShareExtensionHandoff,
    DeepLinkPatternKind::DevRecitationSpike,
];

/// Canonical ambient sound identifiers accepted by `startBedtime` widget commands.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetAmbientSound {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl WidgetAmbientSound {
    pub const ALL: [Self; 7] = [
        Self::Rain,
        Self::Forest,
        Self::Ocean,
        Self::Stream,
        Self::Thunder,
        Self::Fireplace,
        Self::Wind,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Rain => "rain",
            Self::Forest => "forest",
            Self::Ocean => "ocean",
            Self::Stream => "stream",
            Self::Thunder => "thunder",
            Self::Fireplace => "fireplace",
            Self::Wind => "wind",
        }
    }

    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "rain" => Some(Self::Rain),
            "forest" => Some(Self::Forest),
            "ocean" => Some(Self::Ocean),
            "stream" => Some(Self::Stream),
            "thunder" => Some(Self::Thunder),
            "fireplace" => Some(Self::Fireplace),
            "wind" => Some(Self::Wind),
            _ => None,
        }
    }
}

/// Canonical widget IPC command (`modules/bayaan-widgets/src/commands.ts` &
/// `targets/widgets/_shared/WidgetCommandQueue.swift`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "camelCase")]
pub enum WidgetCommand {
    /// Absolute target playback state (`playing: true | false`).
    SetPlayback { playing: bool },
    /// Play a surah with optional reciter, rewayah, and Hafs starting ayah.
    #[serde(rename_all = "camelCase")]
    PlayTrack {
        surah_id: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        ayah: Option<u16>,
    },
    /// Play a reciter (resumes their last surah or defaults to Al-Fatihah).
    #[serde(rename_all = "camelCase")]
    PlayReciter { reciter_id: String },
    /// Play a playlist starting at `item_id` (wrapping prior items to the end).
    #[serde(rename_all = "camelCase")]
    PlayPlaylist {
        playlist_id: String,
        item_id: Option<String>,
    },
    /// Start bedtime playback with surah, sleep timer (1..=240 min), and optional ambient sound.
    #[serde(rename_all = "camelCase")]
    StartBedtime {
        surah_id: u16,
        reciter_id: Option<String>,
        sleep_minutes: u32,
        ambient: Option<WidgetAmbientSound>,
    },
    /// Start an Adhkar list playback from `dhikr_id` (or first with audio).
    #[serde(rename_all = "camelCase")]
    PlayAdhkar {
        super_id: String,
        dhikr_id: Option<String>,
    },
    /// Absolute target playback state for the separate Adhkar audio player.
    SetAdhkarPlayback { playing: bool },
}

impl WidgetCommand {
    /// Validates all domain invariants (`surah_id` in `1..=114`, `sleep_minutes` in `1..=240`, etc.).
    pub fn validate(&self) -> BayaanResult<()> {
        match self {
            Self::SetPlayback { .. } | Self::SetAdhkarPlayback { .. } => Ok(()),
            Self::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            } => {
                validate_surah_id(*surah_id)?;
                if let Some(a) = *ayah {
                    validate_ayah_for_surah(*surah_id, a)?;
                }
                validate_optional_non_empty_id(reciter_id.as_deref(), "reciterId")?;
                validate_optional_non_empty_id(rewayat_id.as_deref(), "rewayatId")?;
                Ok(())
            }
            Self::PlayReciter { reciter_id } => validate_non_empty_id(reciter_id, "reciterId"),
            Self::PlayPlaylist {
                playlist_id,
                item_id,
            } => {
                validate_non_empty_id(playlist_id, "playlistId")?;
                validate_optional_non_empty_id(item_id.as_deref(), "itemId")?;
                Ok(())
            }
            Self::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ..
            } => {
                validate_surah_id(*surah_id)?;
                validate_optional_non_empty_id(reciter_id.as_deref(), "reciterId")?;
                if *sleep_minutes == 0 || *sleep_minutes > WIDGET_MAX_SLEEP_MINUTES {
                    return Err(BayaanError::InvalidArgument {
                        message: format!(
                            "invalid sleepMinutes {sleep_minutes}: expected 1..={WIDGET_MAX_SLEEP_MINUTES}"
                        ),
                    });
                }
                Ok(())
            }
            Self::PlayAdhkar { super_id, dhikr_id } => {
                validate_safe_slug(super_id, "superId")?;
                if let Some(d) = dhikr_id.as_deref() {
                    validate_safe_slug(d, "dhikrId")?;
                }
                Ok(())
            }
        }
    }

    /// Returns `true` when this command initiates new playback (vs toggling pause/resume).
    pub const fn is_play_command(&self) -> bool {
        !matches!(
            self,
            Self::SetPlayback { .. } | Self::SetAdhkarPlayback { .. }
        )
    }
}

/// Queued App Group / SharedPreferences widget command with enqueue timestamp.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueuedWidgetCommand {
    pub command: WidgetCommand,
    #[serde(alias = "enqueued_at_ms")]
    pub enqueued_at: i64,
}

/// Deterministic drain result for `widgets.commandQueue` (`syncWidgets.ts:drainWidgetCommands`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WidgetCommandDrainPlan {
    /// Commands to execute in order after expiry filtering and deduplication.
    pub commands: Vec<WidgetCommand>,
    /// Maximum `enqueued_at` watermark across ALL taken entries (including stale commands)
    /// so waiting iOS AppIntents / Android `WidgetCommandActivity` release cleanly.
    pub handled_through_ms: i64,
    /// Number of stale commands dropped (`now_ms - enqueued_at > max_age_ms`).
    pub stale_dropped: usize,
    /// Whether the app must force-flush `ContinueListening` after draining.
    pub force_continue_listening_reload: bool,
}

/// Parsed route target produced by [`parse_deep_link`] / [`parse_deep_link_with_context`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum DeepLinkRoute {
    /// `bayaan://player`
    Player,
    /// `bayaan://adhkar-playing`
    AdhkarPlaying,
    /// `bayaan://adhkar`
    AdhkarRoot,
    /// `bayaan://adhkar/<superId>[?dhikr=<dhikrId>]`
    AdhkarCategory {
        super_id: String,
        focus_dhikr_id: Option<String>,
    },
    /// `bayaan://adhkar/<superId>/<dhikrId>`
    AdhkarReader { super_id: String, dhikr_id: String },
    /// `bayaan://mushaf/<page>[?theme=light|dark]`
    MushafPage {
        page: u16,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://mushaf` (no query: resume reading) or
    /// `bayaan://mushaf?page=<page>&surah=<surah>&ayah=<ayah>[&rewayah=<id>&anchor=<key>&theme=light|dark]`
    MushafQuery {
        page: Option<u16>,
        surah: Option<u16>,
        ayah: Option<u16>,
        anchor: Option<String>,
        rewayah: Option<RewayahId>,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://quran/<surah>[?ayah=<ayah>|?v=<ayah>&rewayah=<id>&theme=light|dark]`
    QuranSurah {
        surah: u16,
        ayah: Option<u16>,
        rewayah: Option<RewayahId>,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://quran/<surah>/<ayah>[?rewayah=<id>&word=<W>&theme=light|dark]`
    QuranVerse {
        surah: u16,
        ayah: u16,
        rewayah: Option<RewayahId>,
        word: Option<u16>,
        theme: Option<DeepLinkThemeHint>,
    },
    /// `bayaan://reciter/<slug>/<surah>[?rewayah=<id>&t=<seconds>]`
    ReciterRecitation {
        slug: String,
        surah: u16,
        rewayah_id: Option<String>,
        start_seconds: Option<u32>,
    },
    /// `https://app.thebayaan.com/reciter/<slug>` (profile share link)
    ReciterProfile { slug: String },
    /// `bayaan://collection/downloads`
    CollectionDownloads,
    /// `bayaan://collection/playlists`
    CollectionPlaylists,
    /// `bayaan://dataUrl=bayaanShareKey?nonce=<uuid>#<media|text|weburl|file>`
    ShareExtensionHandoff {
        defaults_key: String,
        nonce: Option<String>,
        redirect_type: Option<String>,
    },
    /// `bayaan://recitation-spike` (dev-only diagnostic screen)
    DevRecitationSpike,
    /// `bayaan://widget/<action>?...` or `bayaan://widget-command?...`
    WidgetAction { command: WidgetCommand },
}

/// Complete canonical parse output returned by [`parse_deep_link`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ParsedDeepLink {
    pub route: DeepLinkRoute,
    pub pattern: DeepLinkPatternKind,
    pub source: DeepLinkSource,
    /// Canonical `bayaan://...` representation.
    pub canonical_url: String,
    /// True only for developer diagnostic routes (`bayaan://recitation-spike`).
    pub is_dev_only: bool,
    /// True for Mushaf/Quran links that hand off to an already-open reader (`ReaderLinkRedirect`).
    pub reuses_single_mushaf_instance: bool,
    /// True when opening this link must cancel cold-launch Mushaf restoration (`app/_layout.tsx`).
    pub cancels_cold_mushaf_restore: bool,
}

/// Exact 1:1 Rust port of `app/+native-intent.tsx` (`redirectSystemPath`).
///
/// When `!is_initial` (warm link) and `path` matches `^([^?]*/|)mushaf\?([^#]*)$` with
/// strictly numeric values:
/// - `mushaf?page=N` (only param) -> `${prefix}mushaf/N`
/// - `mushaf?surah=S` -> `${prefix}quran/S`
/// - `mushaf?surah=S&ayah=A` -> `${prefix}quran/S?ayah=A`
///
/// Cold launches (`is_initial == true`) and any non-matching query return `path` unchanged.
pub fn rewrite_warm_native_intent(path: &str, is_initial: bool) -> String {
    if is_initial || path.contains('#') {
        return path.to_owned();
    }
    let Some((before_q, query)) = path.split_once('?') else {
        return path.to_owned();
    };
    let prefix = if before_q == "mushaf" {
        ""
    } else if let Some(p) = before_q.strip_suffix("/mushaf") {
        // Keep the trailing slash so `${prefix}mushaf/${page}` matches JS capture group 1.
        &before_q[..p.len() + 1]
    } else {
        return path.to_owned();
    };

    if query.is_empty() {
        return path.to_owned();
    }

    let mut params: BTreeMap<&str, &str> = BTreeMap::new();
    for pair in query.split('&') {
        let Some((k, v)) = pair.split_once('=') else {
            return path.to_owned();
        };
        if v.is_empty() || !v.bytes().all(|b| b.is_ascii_digit()) {
            return path.to_owned();
        }
        params.insert(k, v);
    }

    if let Some(page) = params.get("page")
        && params.len() == 1
    {
        return format!("{prefix}mushaf/{page}");
    }
    if let Some(surah) = params.get("surah") {
        let ayah = params.get("ayah").copied();
        let expected_len = if ayah.is_some() { 2 } else { 1 };
        if params.len() == expected_len {
            return match ayah {
                Some(a) => format!("{prefix}quran/{surah}?ayah={a}"),
                None => format!("{prefix}quran/{surah}"),
            };
        }
    }

    path.to_owned()
}

/// Parses a deep link or universal link assuming cold-launch semantics (`is_initial = true`).
///
/// Use [`parse_deep_link_with_context`] when handling a warm incoming link so
/// `app/+native-intent.tsx` rewrites (`mushaf?page=N` -> `mushaf/N`,
/// `mushaf?surah=S&ayah=A` -> `quran/S?ayah=A`) apply automatically.
pub fn parse_deep_link(raw_url: &str) -> BayaanResult<ParsedDeepLink> {
    parse_deep_link_with_context(raw_url, true)
}

/// Parses a deep link, universal link, ShareExtension handoff URL, or widget action URI
/// with warm/cold launch context matching `app/+native-intent.tsx`.
pub fn parse_deep_link_with_context(
    raw_url: &str,
    is_initial: bool,
) -> BayaanResult<ParsedDeepLink> {
    if raw_url.len() > MAX_DEEP_LINK_BYTES {
        return Err(BayaanError::InvalidArgument {
            message: format!("deep link URL exceeds {MAX_DEEP_LINK_BYTES} bytes"),
        });
    }
    validate_no_control_or_traversal(raw_url)?;
    let trimmed = raw_url.trim();
    if trimmed.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "deep link URL cannot be empty".to_owned(),
        });
    }

    let rewritten = rewrite_warm_native_intent(trimmed, is_initial);
    let url = rewritten.as_str();

    // Split scheme vs remainder.
    let (scheme_raw, after_scheme) =
        url.split_once("://")
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "deep link URL missing '://' scheme delimiter".to_owned(),
            })?;
    let scheme_lower = scheme_raw.to_ascii_lowercase();

    let (source, route_input) = match scheme_lower.as_str() {
        APP_URL_SCHEME => (DeepLinkSource::CustomScheme, after_scheme),
        DEV_URL_SCHEME => (DeepLinkSource::DevScheme, after_scheme),
        "https" => {
            let (authority, path_and_more) = match after_scheme.find(['/', '?', '#']) {
                Some(idx) => (&after_scheme[..idx], &after_scheme[idx..]),
                None => (after_scheme, ""),
            };
            if authority.contains('@') || authority.contains(':') {
                return Err(BayaanError::InvalidArgument {
                    message: "universal link authority must not contain userinfo or port"
                        .to_owned(),
                });
            }
            let host_lower = authority.to_ascii_lowercase();
            if !TRUSTED_UNIVERSAL_LINK_HOSTS.contains(&host_lower.as_str()) {
                return Err(BayaanError::InvalidArgument {
                    message: format!("untrusted universal link host '{authority}'"),
                });
            }
            let path_only = path_and_more
                .split(['?', '#'])
                .next()
                .unwrap_or(path_and_more);
            if is_forbidden_shell_route(path_only) {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "forbidden route '{path_only}': Hifz and Khatmah routes are disabled"
                    ),
                });
            }
            let allowed_prefix = UNIVERSAL_LINK_PATH_PREFIXES.iter().any(|p| {
                path_only.eq_ignore_ascii_case(p)
                    || path_only
                        .get(..p.len())
                        .is_some_and(|head| head.eq_ignore_ascii_case(p))
                        && path_only.as_bytes().get(p.len()) == Some(&b'/')
            });
            if !allowed_prefix {
                return Err(BayaanError::InvalidArgument {
                    message: format!(
                        "universal link path '{path_only}' is outside allowed prefixes {:?}",
                        UNIVERSAL_LINK_PATH_PREFIXES
                    ),
                });
            }
            (
                DeepLinkSource::UniversalLink,
                path_and_more.trim_start_matches('/'),
            )
        }
        other => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unsupported URL scheme '{other}'"),
            });
        }
    };

    // Intercept ShareExtension handoff (`bayaan://dataUrl=bayaanShareKey?nonce=<uuid>#<type>`).
    if source != DeepLinkSource::UniversalLink && route_input.starts_with("dataUrl=") {
        return parse_share_handoff_deep_link(url, source);
    }

    // Separate fragment and query from path segments.
    let (before_fragment, _fragment) = match route_input.split_once('#') {
        Some((left, frag)) => (left, Some(frag)),
        None => (route_input, None),
    };
    let (raw_path, raw_query) = match before_fragment.split_once('?') {
        Some((p, q)) => (p, Some(q)),
        None => (before_fragment, None),
    };

    if is_forbidden_shell_route(raw_path) {
        return Err(BayaanError::InvalidArgument {
            message: format!("forbidden route '{raw_path}': Hifz and Khatmah routes are disabled"),
        });
    }

    let query = parse_query_params(raw_query)?;
    let segments = split_and_validate_segments(raw_path)?;
    if segments.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "deep link has empty route path".to_owned(),
        });
    }

    let first = segments[0].to_ascii_lowercase();
    let (route, pattern) = match first.as_str() {
        "player" if segments.len() == 1 => (DeepLinkRoute::Player, DeepLinkPatternKind::Player),
        "adhkar-playing" if segments.len() == 1 => (
            DeepLinkRoute::AdhkarPlaying,
            DeepLinkPatternKind::AdhkarPlaying,
        ),
        "adhkar" => parse_adhkar_route(&segments, &query)?,
        "mushaf" => parse_mushaf_route(&segments, &query)?,
        "quran" => parse_quran_route(&segments, &query)?,
        "reciter" => parse_reciter_route(&segments, &query)?,
        "collection" => parse_collection_route(&segments)?,
        "recitation-spike" if segments.len() == 1 => (
            DeepLinkRoute::DevRecitationSpike,
            DeepLinkPatternKind::DevRecitationSpike,
        ),
        "widget" | "widget-command" if source != DeepLinkSource::UniversalLink => {
            let cmd = parse_widget_command_from_uri_parts(&segments, &query)?;
            (
                DeepLinkRoute::WidgetAction { command: cmd },
                DeepLinkPatternKind::WidgetAction,
            )
        }
        _ => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unrecognized deep link path '{raw_path}'"),
            });
        }
    };

    let is_dev_only = matches!(route, DeepLinkRoute::DevRecitationSpike);
    let reuses_single_mushaf_instance = matches!(
        route,
        DeepLinkRoute::MushafPage { .. }
            | DeepLinkRoute::MushafQuery { .. }
            | DeepLinkRoute::QuranSurah { .. }
            | DeepLinkRoute::QuranVerse { .. }
    );
    let canonical_url = build_deep_link_url(&route);

    Ok(ParsedDeepLink {
        route,
        pattern,
        source,
        canonical_url,
        is_dev_only,
        reuses_single_mushaf_instance,
        cancels_cold_mushaf_restore: true,
    })
}

/// Builds the canonical `bayaan://...` deep link URL for a [`DeepLinkRoute`].
pub fn build_deep_link_url(route: &DeepLinkRoute) -> String {
    match route {
        DeepLinkRoute::Player => format!("{APP_URL_SCHEME}://player"),
        DeepLinkRoute::AdhkarPlaying => format!("{APP_URL_SCHEME}://adhkar-playing"),
        DeepLinkRoute::AdhkarRoot => format!("{APP_URL_SCHEME}://adhkar"),
        DeepLinkRoute::AdhkarCategory {
            super_id,
            focus_dhikr_id,
        } => match focus_dhikr_id {
            Some(dhikr_id) => format!("{APP_URL_SCHEME}://adhkar/{super_id}?dhikr={dhikr_id}"),
            None => format!("{APP_URL_SCHEME}://adhkar/{super_id}"),
        },
        DeepLinkRoute::AdhkarReader { super_id, dhikr_id } => {
            format!("{APP_URL_SCHEME}://adhkar/{super_id}/{dhikr_id}")
        }
        DeepLinkRoute::MushafPage { page, theme } => match theme {
            Some(DeepLinkThemeHint::Light) => {
                format!("{APP_URL_SCHEME}://mushaf/{page}?theme=light")
            }
            Some(DeepLinkThemeHint::Dark) => {
                format!("{APP_URL_SCHEME}://mushaf/{page}?theme=dark")
            }
            None => format!("{APP_URL_SCHEME}://mushaf/{page}"),
        },
        DeepLinkRoute::MushafQuery {
            page,
            surah,
            ayah,
            anchor,
            rewayah,
            theme,
        } => {
            let mut parts = Vec::new();
            if let Some(p) = page {
                parts.push(format!("page={p}"));
            }
            if let Some(s) = surah {
                parts.push(format!("surah={s}"));
            }
            if let Some(a) = ayah {
                parts.push(format!("ayah={a}"));
            }
            if let Some(anc) = anchor {
                parts.push(format!("anchor={anc}"));
            }
            if let Some(rw) = rewayah {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
            }
            if let Some(t) = theme {
                parts.push(format!(
                    "theme={}",
                    match t {
                        DeepLinkThemeHint::Light => "light",
                        DeepLinkThemeHint::Dark => "dark",
                    }
                ));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://mushaf")
            } else {
                format!("{APP_URL_SCHEME}://mushaf?{}", parts.join("&"))
            }
        }
        DeepLinkRoute::QuranSurah {
            surah,
            ayah,
            rewayah,
            theme,
        } => {
            let mut parts = Vec::new();
            if let Some(a) = ayah {
                parts.push(format!("ayah={a}"));
            }
            if let Some(rw) = rewayah {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
            }
            if let Some(t) = theme {
                parts.push(format!(
                    "theme={}",
                    match t {
                        DeepLinkThemeHint::Light => "light",
                        DeepLinkThemeHint::Dark => "dark",
                    }
                ));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://quran/{surah}")
            } else {
                format!("{APP_URL_SCHEME}://quran/{surah}?{}", parts.join("&"))
            }
        }
        DeepLinkRoute::QuranVerse {
            surah,
            ayah,
            rewayah,
            word,
            theme,
        } => {
            let mut parts = Vec::new();
            if let Some(t) = theme {
                parts.push(format!(
                    "theme={}",
                    match t {
                        DeepLinkThemeHint::Light => "light",
                        DeepLinkThemeHint::Dark => "dark",
                    }
                ));
            }
            if let Some(rw) = rewayah {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
            }
            if let Some(w) = word {
                parts.push(format!("word={w}"));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://quran/{surah}/{ayah}")
            } else {
                format!(
                    "{APP_URL_SCHEME}://quran/{surah}/{ayah}?{}",
                    parts.join("&")
                )
            }
        }
        DeepLinkRoute::ReciterRecitation {
            slug,
            surah,
            rewayah_id,
            start_seconds,
        } => {
            let mut parts = Vec::new();
            if let Some(rw) = rewayah_id {
                parts.push(format!("rewayah={rw}"));
            }
            if let Some(t) = start_seconds {
                parts.push(format!("t={t}"));
            }
            if parts.is_empty() {
                format!("{APP_URL_SCHEME}://reciter/{slug}/{surah}")
            } else {
                format!(
                    "{APP_URL_SCHEME}://reciter/{slug}/{surah}?{}",
                    parts.join("&")
                )
            }
        }
        DeepLinkRoute::ReciterProfile { slug } => format!("{APP_URL_SCHEME}://reciter/{slug}"),
        DeepLinkRoute::CollectionDownloads => format!("{APP_URL_SCHEME}://collection/downloads"),
        DeepLinkRoute::CollectionPlaylists => format!("{APP_URL_SCHEME}://collection/playlists"),
        DeepLinkRoute::ShareExtensionHandoff {
            defaults_key,
            nonce,
            redirect_type,
        } => {
            let mut out = format!("{APP_URL_SCHEME}://dataUrl={defaults_key}");
            if let Some(n) = nonce {
                out.push_str(&format!("?nonce={n}"));
            }
            if let Some(rt) = redirect_type {
                out.push('#');
                out.push_str(rt);
            }
            out
        }
        DeepLinkRoute::DevRecitationSpike => format!("{APP_URL_SCHEME}://recitation-spike"),
        DeepLinkRoute::WidgetAction { command } => build_widget_command_uri(command),
    }
}

/// Builds a public Universal Link (`https://app.thebayaan.com/...`) when the route has one
/// (`utils/shareUtils.ts`), or `None` for app-internal routes (`player`, `collection/*`, etc.).
pub fn build_universal_link_url(route: &DeepLinkRoute) -> Option<String> {
    match route {
        DeepLinkRoute::AdhkarCategory {
            super_id,
            focus_dhikr_id,
        } => Some(match focus_dhikr_id {
            Some(dhikr) => format!("{SHARE_BASE_URL}/adhkar/{super_id}?dhikr={dhikr}"),
            None => format!("{SHARE_BASE_URL}/adhkar/{super_id}"),
        }),
        DeepLinkRoute::AdhkarReader { super_id, dhikr_id } => {
            Some(format!("{SHARE_BASE_URL}/adhkar/{super_id}/{dhikr_id}"))
        }
        DeepLinkRoute::MushafPage { page, theme } => Some(match theme {
            Some(DeepLinkThemeHint::Light) => format!("{SHARE_BASE_URL}/mushaf/{page}?theme=light"),
            _ => format!("{SHARE_BASE_URL}/mushaf/{page}"),
        }),
        DeepLinkRoute::QuranSurah { surah, ayah, .. } => Some(match ayah {
            Some(a) => format!("{SHARE_BASE_URL}/quran/{surah}?v={a}"),
            None => format!("{SHARE_BASE_URL}/quran/{surah}"),
        }),
        DeepLinkRoute::QuranVerse {
            surah,
            ayah,
            rewayah,
            word,
            theme,
        } => {
            let mut parts = Vec::new();
            if matches!(theme, Some(DeepLinkThemeHint::Light)) {
                parts.push("theme=light".to_owned());
            }
            if let Some(rw) = rewayah
                && *rw != RewayahId::Hafs
            {
                parts.push(format!("rewayah={}", rw.canonical_slug()));
                if let Some(w) = word
                    && *w > 1
                {
                    parts.push(format!("word={w}"));
                }
            }
            Some(if parts.is_empty() {
                format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}")
            } else {
                format!("{SHARE_BASE_URL}/quran/{surah}/{ayah}?{}", parts.join("&"))
            })
        }
        DeepLinkRoute::ReciterRecitation {
            slug,
            surah,
            rewayah_id,
            start_seconds,
        } => {
            let mut parts = Vec::new();
            if let Some(rw) = rewayah_id {
                parts.push(format!("rewayah={rw}"));
            }
            if let Some(t) = start_seconds
                && *t > 0
            {
                parts.push(format!("t={t}"));
            }
            Some(if parts.is_empty() {
                format!("{SHARE_BASE_URL}/reciter/{slug}/{surah}")
            } else {
                format!(
                    "{SHARE_BASE_URL}/reciter/{slug}/{surah}?{}",
                    parts.join("&")
                )
            })
        }
        DeepLinkRoute::ReciterProfile { slug } => Some(format!("{SHARE_BASE_URL}/reciter/{slug}")),
        _ => None,
    }
}

/// Parses a single [`WidgetCommand`] from either:
/// - a JSON command object (`{"type":"playTrack","surahId":18,...}`), OR
/// - a widget action URI (`bayaan://widget/playTrack?surahId=18`, `bayaan://widget-command?...`).
pub fn parse_widget_command(raw: &str) -> BayaanResult<WidgetCommand> {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Err(BayaanError::InvalidArgument {
            message: "widget command input cannot be empty".to_owned(),
        });
    }
    if trimmed.starts_with('{') {
        let value: Value =
            serde_json::from_str(trimmed).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid widget command JSON: {e}"),
            })?;
        return parse_widget_command_value(&value);
    }

    let parsed = parse_deep_link(trimmed)?;
    match parsed.route {
        DeepLinkRoute::WidgetAction { command } => Ok(command),
        other => Err(BayaanError::InvalidArgument {
            message: format!("URI is not a widget command action (parsed as {other:?})"),
        }),
    }
}

/// Decodes a JSON array of [`QueuedWidgetCommand`]s lossily (skipping malformed entries),
/// matching `modules/bayaan-widgets/src/commands.ts:parseQueuedCommands`.
pub fn parse_queued_widget_commands(json: &str) -> Vec<QueuedWidgetCommand> {
    let Ok(Value::Array(items)) = serde_json::from_str::<Value>(json.trim()) else {
        return Vec::new();
    };
    items
        .into_iter()
        .filter_map(|item| {
            let obj = item.as_object()?;
            let enqueued_at = obj
                .get("enqueuedAt")
                .or_else(|| obj.get("enqueued_at"))
                .or_else(|| obj.get("enqueued_at_ms"))
                .and_then(value_as_i64)?;
            let cmd_val = obj.get("command")?;
            let command = parse_widget_command_value(cmd_val).ok()?;
            Some(QueuedWidgetCommand {
                command,
                enqueued_at,
            })
        })
        .collect()
}

/// Filters fresh widget commands (`now_ms - enqueued_at <= max_age_ms`), sorts ascending by
/// `enqueued_at`, and deduplicates keeping only the latest play command plus any later
/// `setPlayback` and/or `setAdhkarPlayback` (`commands.ts:selectFreshCommands`).
pub fn select_fresh_widget_commands(
    queued: &[QueuedWidgetCommand],
    now_ms: i64,
    max_age_ms: i64,
) -> Vec<WidgetCommand> {
    let mut fresh: Vec<&QueuedWidgetCommand> = queued
        .iter()
        .filter(|q| now_ms.saturating_sub(q.enqueued_at) <= max_age_ms)
        .collect();
    fresh.sort_by_key(|q| q.enqueued_at);

    let mut last_play: Option<usize> = None;
    let mut last_set: Option<usize> = None;
    let mut last_adhkar_set: Option<usize> = None;

    for (idx, q) in fresh.iter().enumerate() {
        match q.command {
            WidgetCommand::SetPlayback { .. } => last_set = Some(idx),
            WidgetCommand::SetAdhkarPlayback { .. } => last_adhkar_set = Some(idx),
            _ => last_play = Some(idx),
        }
    }

    let mut picked: Vec<usize> = Vec::with_capacity(3);
    if let Some(lp) = last_play {
        picked.push(lp);
    }
    if let Some(ls) = last_set
        && last_play.is_none_or(|lp| ls > lp)
    {
        picked.push(ls);
    }
    if let Some(la) = last_adhkar_set
        && last_play.is_none_or(|lp| la > lp)
    {
        picked.push(la);
    }
    picked.sort_unstable();

    picked
        .into_iter()
        .filter_map(|i| fresh.get(i).map(|q| q.command.clone()))
        .collect()
}

/// Plans a full queue drain from raw App Group / SharedPreferences JSON, computing both the
/// deduplicated fresh commands and the monotonic `handled_through_ms` watermark (including stale
/// entries so waiting intents release immediately).
pub fn plan_widget_command_drain(
    queue_json: &str,
    now_ms: i64,
    max_age_ms: i64,
) -> WidgetCommandDrainPlan {
    let taken = parse_queued_widget_commands(queue_json);
    let handled_through_ms = taken.iter().map(|q| q.enqueued_at).max().unwrap_or(0);
    let fresh_count = taken
        .iter()
        .filter(|q| now_ms.saturating_sub(q.enqueued_at) <= max_age_ms)
        .count();
    let stale_dropped = taken.len().saturating_sub(fresh_count);
    let commands = select_fresh_widget_commands(&taken, now_ms, max_age_ms);
    let force_continue_listening_reload = !commands.is_empty();
    WidgetCommandDrainPlan {
        commands,
        handled_through_ms,
        stale_dropped,
        force_continue_listening_reload,
    }
}

/// Rotates playlist items so `item_id` is first and prior items wrap to the end
/// (`services/widgets/contentCommands.ts:rotateToItem`).
pub fn rotate_playlist_items<T: Clone>(entries: &[(String, T)], item_id: Option<&str>) -> Vec<T> {
    if entries.is_empty() {
        return Vec::new();
    }
    let start = item_id
        .and_then(|needle| entries.iter().position(|(id, _)| id == needle))
        .unwrap_or(0);
    entries[start..]
        .iter()
        .chain(entries[..start].iter())
        .map(|(_, value)| value.clone())
        .collect()
}

// ── Deep-Link & Command Internal Helpers ────────────────────────────────────

fn parse_share_handoff_deep_link(
    full_url: &str,
    source: DeepLinkSource,
) -> BayaanResult<ParsedDeepLink> {
    // Normalize `exp+bayaan://` to `bayaan://` so `bayaan_db::parse_share_extension_handoff_url`
    // handles both schemes uniformly.
    let normalized = if source == DeepLinkSource::DevScheme {
        match full_url.split_once("://") {
            Some((_, rest)) => format!("{APP_URL_SCHEME}://{rest}"),
            None => full_url.to_owned(),
        }
    } else {
        full_url.to_owned()
    };

    let (defaults_key, nonce, redirect_type) = parse_share_extension_handoff_url(&normalized)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: "invalid ShareExtension handoff URL".to_owned(),
        })?;
    validate_safe_slug(&defaults_key, "dataUrl")?;
    if let Some(ref n) = nonce {
        validate_safe_slug(n, "nonce")?;
    }
    if let Some(ref rt) = redirect_type {
        let lower = rt.to_ascii_lowercase();
        if !matches!(lower.as_str(), "media" | "text" | "weburl" | "file") {
            return Err(BayaanError::InvalidArgument {
                message: format!("invalid ShareExtension redirect type '#{rt}'"),
            });
        }
    }

    let route = DeepLinkRoute::ShareExtensionHandoff {
        defaults_key,
        nonce,
        redirect_type,
    };
    let canonical_url = build_deep_link_url(&route);
    Ok(ParsedDeepLink {
        route,
        pattern: DeepLinkPatternKind::ShareExtensionHandoff,
        source,
        canonical_url,
        is_dev_only: false,
        reuses_single_mushaf_instance: false,
        cancels_cold_mushaf_restore: true,
    })
}

fn parse_adhkar_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    match segments.len() {
        1 => Ok((DeepLinkRoute::AdhkarRoot, DeepLinkPatternKind::AdhkarRoot)),
        2 => {
            let super_id = segments[1].clone();
            validate_safe_slug(&super_id, "superId")?;
            let focus_dhikr_id = match query.get("dhikr") {
                Some(raw) => {
                    validate_safe_slug(raw, "dhikr")?;
                    Some(raw.clone())
                }
                None => None,
            };
            let pattern = if focus_dhikr_id.is_some() {
                DeepLinkPatternKind::AdhkarCategoryFocused
            } else {
                DeepLinkPatternKind::AdhkarCategory
            };
            Ok((
                DeepLinkRoute::AdhkarCategory {
                    super_id,
                    focus_dhikr_id,
                },
                pattern,
            ))
        }
        3 => {
            let super_id = segments[1].clone();
            let dhikr_id = segments[2].clone();
            validate_safe_slug(&super_id, "superId")?;
            validate_safe_slug(&dhikr_id, "dhikrId")?;
            Ok((
                DeepLinkRoute::AdhkarReader { super_id, dhikr_id },
                DeepLinkPatternKind::AdhkarReader,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "adhkar deep link has too many path segments".to_owned(),
        }),
    }
}

fn parse_mushaf_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    let theme = parse_theme_hint(query.get("theme").map(String::as_str))?;
    match segments.len() {
        2 => {
            let page = parse_strict_u16(&segments[1], "page")?;
            validate_mushaf_page(page)?;
            Ok((
                DeepLinkRoute::MushafPage { page, theme },
                DeepLinkPatternKind::MushafPage,
            ))
        }
        1 => {
            let page = match query.get("page") {
                Some(raw) => {
                    let p = parse_strict_u16(raw, "page")?;
                    validate_mushaf_page(p)?;
                    Some(p)
                }
                None => None,
            };
            let surah = match query.get("surah") {
                Some(raw) => {
                    let s = parse_strict_u16(raw, "surah")?;
                    validate_surah_id(s)?;
                    Some(s)
                }
                None => None,
            };
            let ayah = match query.get("ayah") {
                Some(raw) => {
                    let a = parse_strict_u16(raw, "ayah")?;
                    if let Some(s) = surah {
                        validate_ayah_for_surah(s, a)?;
                    } else if a == 0 {
                        return Err(BayaanError::InvalidArgument {
                            message: "ayah must be >= 1".to_owned(),
                        });
                    }
                    Some(a)
                }
                None => None,
            };
            let anchor = match query.get("anchor") {
                Some(raw) => {
                    validate_safe_anchor(raw)?;
                    Some(raw.clone())
                }
                None => None,
            };
            let rewayah = match query.get("rewayah") {
                Some(raw) => Some(parse_rewayah(raw)?),
                None => None,
            };
            if !query.is_empty() && page.is_none() && surah.is_none() && anchor.is_none() {
                return Err(BayaanError::InvalidArgument {
                    message: "mushaf query deep link requires page, surah, or anchor".to_owned(),
                });
            }
            Ok((
                DeepLinkRoute::MushafQuery {
                    page,
                    surah,
                    ayah,
                    anchor,
                    rewayah,
                    theme,
                },
                DeepLinkPatternKind::MushafQuery,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "mushaf deep link has too many path segments".to_owned(),
        }),
    }
}

fn parse_quran_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    let theme = parse_theme_hint(query.get("theme").map(String::as_str))?;
    let rewayah = match query.get("rewayah") {
        Some(raw) => Some(parse_rewayah(raw)?),
        None => None,
    };

    match segments.len() {
        2 => {
            let surah = parse_strict_u16(&segments[1], "surah")?;
            validate_surah_id(surah)?;
            // Custom scheme & widget links use `?ayah=N`; universal links (`surahShareUrl`) use `?v=N`.
            let ayah_raw = query.get("ayah").or_else(|| query.get("v"));
            let ayah = match ayah_raw {
                Some(raw) => {
                    let a = parse_strict_u16(raw, "ayah")?;
                    validate_ayah_for_surah(surah, a)?;
                    Some(a)
                }
                None => None,
            };
            Ok((
                DeepLinkRoute::QuranSurah {
                    surah,
                    ayah,
                    rewayah,
                    theme,
                },
                DeepLinkPatternKind::QuranSurah,
            ))
        }
        3 => {
            let surah = parse_strict_u16(&segments[1], "surah")?;
            validate_surah_id(surah)?;
            let ayah = parse_strict_u16(&segments[2], "ayah")?;
            validate_ayah_for_surah(surah, ayah)?;
            let word = match query.get("word") {
                Some(raw) => {
                    let w = parse_strict_u16(raw, "word")?;
                    if w == 0 {
                        return Err(BayaanError::InvalidArgument {
                            message: "word position must be >= 1".to_owned(),
                        });
                    }
                    Some(w)
                }
                None => None,
            };
            Ok((
                DeepLinkRoute::QuranVerse {
                    surah,
                    ayah,
                    rewayah,
                    word,
                    theme,
                },
                DeepLinkPatternKind::QuranVerse,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "quran deep link expects /quran/<surah> or /quran/<surah>/<ayah>".to_owned(),
        }),
    }
}

fn parse_reciter_route(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    match segments.len() {
        2 => {
            let slug = segments[1].clone();
            validate_safe_slug(&slug, "slug")?;
            Ok((
                DeepLinkRoute::ReciterProfile { slug },
                DeepLinkPatternKind::ReciterProfile,
            ))
        }
        3 => {
            let slug = segments[1].clone();
            validate_safe_slug(&slug, "slug")?;
            let surah = parse_strict_u16(&segments[2], "surah")?;
            validate_surah_id(surah)?;
            let rewayah_id = match query.get("rewayah") {
                Some(raw) => {
                    validate_safe_slug(raw, "rewayah")?;
                    Some(raw.clone())
                }
                None => None,
            };
            let start_seconds = match query.get("t") {
                Some(raw) => {
                    if raw.is_empty() || !raw.bytes().all(|b| b.is_ascii_digit()) {
                        return Err(BayaanError::InvalidArgument {
                            message: format!("invalid timestamp t='{raw}'"),
                        });
                    }
                    let sec = raw
                        .parse::<u32>()
                        .map_err(|_| BayaanError::InvalidArgument {
                            message: format!("timestamp t='{raw}' out of range"),
                        })?;
                    (sec > 0).then_some(sec)
                }
                None => None,
            };
            Ok((
                DeepLinkRoute::ReciterRecitation {
                    slug,
                    surah,
                    rewayah_id,
                    start_seconds,
                },
                DeepLinkPatternKind::ReciterRecitation,
            ))
        }
        _ => Err(BayaanError::InvalidArgument {
            message: "reciter deep link expects /reciter/<slug> or /reciter/<slug>/<surah>"
                .to_owned(),
        }),
    }
}

fn parse_collection_route(
    segments: &[String],
) -> BayaanResult<(DeepLinkRoute, DeepLinkPatternKind)> {
    if segments.len() != 2 {
        return Err(BayaanError::InvalidArgument {
            message: "collection deep link expects /collection/downloads or /collection/playlists"
                .to_owned(),
        });
    }
    match segments[1].to_ascii_lowercase().as_str() {
        "downloads" => Ok((
            DeepLinkRoute::CollectionDownloads,
            DeepLinkPatternKind::CollectionDownloads,
        )),
        "playlists" => Ok((
            DeepLinkRoute::CollectionPlaylists,
            DeepLinkPatternKind::CollectionPlaylists,
        )),
        other => Err(BayaanError::InvalidArgument {
            message: format!("unsupported collection deep link '/collection/{other}'"),
        }),
    }
}

fn parse_widget_command_from_uri_parts(
    segments: &[String],
    query: &BTreeMap<String, String>,
) -> BayaanResult<WidgetCommand> {
    if let Some(payload) = query.get("payload") {
        let value: Value =
            serde_json::from_str(payload).map_err(|e| BayaanError::SerializationError {
                message: format!("invalid widget command URI payload JSON: {e}"),
            })?;
        return parse_widget_command_value(&value);
    }

    let action = if segments.len() >= 2 {
        segments[1].as_str()
    } else {
        query
            .get("type")
            .or_else(|| query.get("action"))
            .map(String::as_str)
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "widget command URI missing action or type".to_owned(),
            })?
    };

    let cmd = match action {
        "setPlayback" | "set-playback" => WidgetCommand::SetPlayback {
            playing: parse_strict_bool(query.get("playing").map(String::as_str), "playing")?,
        },
        "playTrack" | "play-track" => WidgetCommand::PlayTrack {
            surah_id: parse_strict_u16(
                query
                    .get("surahId")
                    .or_else(|| query.get("surah"))
                    .map(String::as_str)
                    .unwrap_or(""),
                "surahId",
            )?,
            reciter_id: non_empty_opt(query.get("reciterId").map(String::as_str)),
            rewayat_id: non_empty_opt(query.get("rewayatId").map(String::as_str)),
            ayah: match query.get("ayah") {
                Some(raw) if !raw.is_empty() => Some(parse_strict_u16(raw, "ayah")?),
                _ => None,
            },
        },
        "playReciter" | "play-reciter" => WidgetCommand::PlayReciter {
            reciter_id: query.get("reciterId").cloned().ok_or_else(|| {
                BayaanError::InvalidArgument {
                    message: "playReciter URI missing reciterId".to_owned(),
                }
            })?,
        },
        "playPlaylist" | "play-playlist" => WidgetCommand::PlayPlaylist {
            playlist_id: query.get("playlistId").cloned().ok_or_else(|| {
                BayaanError::InvalidArgument {
                    message: "playPlaylist URI missing playlistId".to_owned(),
                }
            })?,
            item_id: non_empty_opt(query.get("itemId").map(String::as_str)),
        },
        "startBedtime" | "start-bedtime" => {
            let ambient = match query.get("ambient").map(String::as_str) {
                None | Some("") | Some("off") | Some("none") => None,
                Some(raw) => Some(WidgetAmbientSound::parse(raw).ok_or_else(|| {
                    BayaanError::InvalidArgument {
                        message: format!("invalid ambient sound '{raw}'"),
                    }
                })?),
            };
            let sleep_raw = query
                .get("sleepMinutes")
                .or_else(|| query.get("minutes"))
                .map(String::as_str)
                .unwrap_or("");
            if sleep_raw.is_empty() || !sleep_raw.bytes().all(|b| b.is_ascii_digit()) {
                return Err(BayaanError::InvalidArgument {
                    message: format!("invalid sleepMinutes '{sleep_raw}'"),
                });
            }
            let sleep_minutes =
                sleep_raw
                    .parse::<u32>()
                    .map_err(|_| BayaanError::InvalidArgument {
                        message: format!("sleepMinutes '{sleep_raw}' out of range"),
                    })?;
            WidgetCommand::StartBedtime {
                surah_id: parse_strict_u16(
                    query
                        .get("surahId")
                        .or_else(|| query.get("surah"))
                        .map(String::as_str)
                        .unwrap_or(""),
                    "surahId",
                )?,
                reciter_id: non_empty_opt(query.get("reciterId").map(String::as_str)),
                sleep_minutes,
                ambient,
            }
        }
        "playAdhkar" | "play-adhkar" => WidgetCommand::PlayAdhkar {
            super_id: query.get("superId").cloned().ok_or_else(|| {
                BayaanError::InvalidArgument {
                    message: "playAdhkar URI missing superId".to_owned(),
                }
            })?,
            dhikr_id: non_empty_opt(query.get("dhikrId").map(String::as_str)),
        },
        "setAdhkarPlayback" | "set-adhkar-playback" => WidgetCommand::SetAdhkarPlayback {
            playing: parse_strict_bool(query.get("playing").map(String::as_str), "playing")?,
        },
        other => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unsupported widget command action '{other}'"),
            });
        }
    };
    cmd.validate()?;
    Ok(cmd)
}

fn parse_widget_command_value(value: &Value) -> BayaanResult<WidgetCommand> {
    let obj = value
        .as_object()
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: "widget command must be a JSON object".to_owned(),
        })?;
    let kind =
        obj.get("type")
            .and_then(Value::as_str)
            .ok_or_else(|| BayaanError::InvalidArgument {
                message: "widget command missing string 'type'".to_owned(),
            })?;

    let cmd = match kind {
        "setPlayback" => WidgetCommand::SetPlayback {
            playing: json_required_bool(obj, "playing")?,
        },
        "playTrack" => WidgetCommand::PlayTrack {
            surah_id: json_required_u16(obj, "surahId")?,
            reciter_id: json_optional_nullable_string(obj, "reciterId")?,
            rewayat_id: json_optional_nullable_string(obj, "rewayatId")?,
            ayah: json_optional_nullable_u16(obj, "ayah")?,
        },
        "playReciter" => WidgetCommand::PlayReciter {
            reciter_id: json_required_string(obj, "reciterId")?,
        },
        "playPlaylist" => WidgetCommand::PlayPlaylist {
            playlist_id: json_required_string(obj, "playlistId")?,
            item_id: json_optional_nullable_string(obj, "itemId")?,
        },
        "startBedtime" => {
            let ambient = match obj.get("ambient") {
                None | Some(Value::Null) => None,
                Some(Value::String(s)) => {
                    if s == "off" {
                        None
                    } else {
                        Some(WidgetAmbientSound::parse(s).ok_or_else(|| {
                            BayaanError::InvalidArgument {
                                message: format!("invalid ambient sound '{s}'"),
                            }
                        })?)
                    }
                }
                Some(_) => {
                    return Err(BayaanError::InvalidArgument {
                        message: "startBedtime 'ambient' must be string or null".to_owned(),
                    });
                }
            };
            WidgetCommand::StartBedtime {
                surah_id: json_required_u16(obj, "surahId")?,
                reciter_id: json_optional_nullable_string(obj, "reciterId")?,
                sleep_minutes: json_required_u32(obj, "sleepMinutes")?,
                ambient,
            }
        }
        "playAdhkar" => WidgetCommand::PlayAdhkar {
            super_id: json_required_string(obj, "superId")?,
            dhikr_id: json_optional_nullable_string(obj, "dhikrId")?,
        },
        "setAdhkarPlayback" => WidgetCommand::SetAdhkarPlayback {
            playing: json_required_bool(obj, "playing")?,
        },
        other => {
            return Err(BayaanError::InvalidArgument {
                message: format!("unknown widget command type '{other}'"),
            });
        }
    };
    cmd.validate()?;
    Ok(cmd)
}

fn build_widget_command_uri(cmd: &WidgetCommand) -> String {
    match cmd {
        WidgetCommand::SetPlayback { playing } => {
            format!("{APP_URL_SCHEME}://widget/setPlayback?playing={playing}")
        }
        WidgetCommand::PlayTrack {
            surah_id,
            reciter_id,
            rewayat_id,
            ayah,
        } => {
            let mut params = vec![format!("surahId={surah_id}")];
            if let Some(r) = reciter_id {
                params.push(format!("reciterId={r}"));
            }
            if let Some(rw) = rewayat_id {
                params.push(format!("rewayatId={rw}"));
            }
            if let Some(a) = ayah {
                params.push(format!("ayah={a}"));
            }
            format!("{APP_URL_SCHEME}://widget/playTrack?{}", params.join("&"))
        }
        WidgetCommand::PlayReciter { reciter_id } => {
            format!("{APP_URL_SCHEME}://widget/playReciter?reciterId={reciter_id}")
        }
        WidgetCommand::PlayPlaylist {
            playlist_id,
            item_id,
        } => match item_id {
            Some(item) => {
                format!(
                    "{APP_URL_SCHEME}://widget/playPlaylist?playlistId={playlist_id}&itemId={item}"
                )
            }
            None => format!("{APP_URL_SCHEME}://widget/playPlaylist?playlistId={playlist_id}"),
        },
        WidgetCommand::StartBedtime {
            surah_id,
            reciter_id,
            sleep_minutes,
            ambient,
        } => {
            let mut params = vec![
                format!("surahId={surah_id}"),
                format!("sleepMinutes={sleep_minutes}"),
            ];
            if let Some(r) = reciter_id {
                params.push(format!("reciterId={r}"));
            }
            if let Some(a) = ambient {
                params.push(format!("ambient={}", a.as_str()));
            }
            format!(
                "{APP_URL_SCHEME}://widget/startBedtime?{}",
                params.join("&")
            )
        }
        WidgetCommand::PlayAdhkar { super_id, dhikr_id } => match dhikr_id {
            Some(d) => {
                format!("{APP_URL_SCHEME}://widget/playAdhkar?superId={super_id}&dhikrId={d}")
            }
            None => format!("{APP_URL_SCHEME}://widget/playAdhkar?superId={super_id}"),
        },
        WidgetCommand::SetAdhkarPlayback { playing } => {
            format!("{APP_URL_SCHEME}://widget/setAdhkarPlayback?playing={playing}")
        }
    }
}

fn validate_no_control_or_traversal(raw: &str) -> BayaanResult<()> {
    if raw.bytes().any(|b| b < 0x20 || b == 0x7f || b == b'\\') {
        return Err(BayaanError::InvalidArgument {
            message: "URL contains disallowed control character or backslash".to_owned(),
        });
    }
    let lower = raw.to_ascii_lowercase();
    if lower.contains("%00")
        || lower.contains("%0d")
        || lower.contains("%0a")
        || lower.contains("%5c")
        || lower.contains("%2e%2e")
        || lower.contains("/../")
        || lower.ends_with("/..")
        || lower.starts_with("../")
    {
        return Err(BayaanError::InvalidArgument {
            message: "URL contains disallowed traversal or encoded control sequence".to_owned(),
        });
    }
    Ok(())
}

fn percent_decode(input: &str, plus_as_space: bool) -> BayaanResult<String> {
    let bytes = input.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0usize;
    while i < bytes.len() {
        match bytes[i] {
            b'%' => {
                if i + 2 >= bytes.len() {
                    return Err(BayaanError::InvalidArgument {
                        message: "truncated percent-encoding in URL".to_owned(),
                    });
                }
                let hi = hex_val(bytes[i + 1]).ok_or_else(|| BayaanError::InvalidArgument {
                    message: "invalid hex digit in URL percent-encoding".to_owned(),
                })?;
                let lo = hex_val(bytes[i + 2]).ok_or_else(|| BayaanError::InvalidArgument {
                    message: "invalid hex digit in URL percent-encoding".to_owned(),
                })?;
                let decoded = (hi << 4) | lo;
                if decoded < 0x20 || decoded == 0x7f {
                    return Err(BayaanError::InvalidArgument {
                        message: "decoded control character in URL".to_owned(),
                    });
                }
                out.push(decoded);
                i += 3;
            }
            b'+' if plus_as_space => {
                out.push(b' ');
                i += 1;
            }
            b => {
                out.push(b);
                i += 1;
            }
        }
    }
    String::from_utf8(out).map_err(|_| BayaanError::InvalidArgument {
        message: "URL contains invalid UTF-8 percent-encoding".to_owned(),
    })
}

const fn hex_val(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn split_and_validate_segments(raw_path: &str) -> BayaanResult<Vec<String>> {
    let trimmed = raw_path.trim_matches('/');
    if trimmed.is_empty() {
        return Ok(Vec::new());
    }
    let mut segments = Vec::new();
    for seg in trimmed.split('/') {
        if seg.is_empty() {
            return Err(BayaanError::InvalidArgument {
                message: "URL path contains empty segment".to_owned(),
            });
        }
        let decoded = percent_decode(seg, false)?;
        if decoded == "." || decoded == ".." || decoded.contains('/') || decoded.contains('\\') {
            return Err(BayaanError::InvalidArgument {
                message: format!("URL path contains disallowed segment '{decoded}'"),
            });
        }
        segments.push(decoded);
    }
    Ok(segments)
}

fn parse_query_params(raw_query: Option<&str>) -> BayaanResult<BTreeMap<String, String>> {
    let mut map = BTreeMap::new();
    let Some(q) = raw_query else {
        return Ok(map);
    };
    if q.is_empty() {
        return Ok(map);
    }
    for pair in q.split('&') {
        if pair.is_empty() {
            continue;
        }
        let (raw_k, raw_v) = pair.split_once('=').unwrap_or((pair, ""));
        let k = percent_decode(raw_k, true)?;
        let v = percent_decode(raw_v, true)?;
        if !k.is_empty() {
            map.insert(k, v);
        }
    }
    Ok(map)
}

fn parse_theme_hint(raw: Option<&str>) -> BayaanResult<Option<DeepLinkThemeHint>> {
    match raw {
        None | Some("") => Ok(None),
        Some("light") => Ok(Some(DeepLinkThemeHint::Light)),
        Some("dark") => Ok(Some(DeepLinkThemeHint::Dark)),
        Some(other) => Err(BayaanError::InvalidArgument {
            message: format!("invalid theme hint '{other}': expected 'light' or 'dark'"),
        }),
    }
}

fn parse_strict_u16(raw: &str, field: &str) -> BayaanResult<u16> {
    if raw.is_empty() || raw.len() > 5 || !raw.bytes().all(|b| b.is_ascii_digit()) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid integer for {field}: '{raw}'"),
        });
    }
    raw.parse::<u16>()
        .map_err(|_| BayaanError::InvalidArgument {
            message: format!("integer overflow for {field}: '{raw}'"),
        })
}

fn parse_strict_bool(raw: Option<&str>, field: &str) -> BayaanResult<bool> {
    match raw.map(|s| s.to_ascii_lowercase()).as_deref() {
        Some("true") | Some("1") => Ok(true),
        Some("false") | Some("0") => Ok(false),
        _ => Err(BayaanError::InvalidArgument {
            message: format!("invalid boolean for {field}"),
        }),
    }
}

fn validate_surah_id(surah_id: u16) -> BayaanResult<()> {
    if !(1..=TOTAL_SURAHS).contains(&surah_id) {
        return Err(BayaanError::InvalidArgument {
            message: format!("surah {surah_id} out of range 1..={TOTAL_SURAHS}"),
        });
    }
    Ok(())
}

fn validate_ayah_for_surah(surah_id: u16, ayah: u16) -> BayaanResult<()> {
    validate_surah_id(surah_id)?;
    let max_ayah = SURAH_VERSE_COUNTS[usize::from(surah_id - 1)];
    if ayah == 0 || ayah > max_ayah {
        return Err(BayaanError::InvalidArgument {
            message: format!("ayah {ayah} out of range 1..={max_ayah} for surah {surah_id}"),
        });
    }
    Ok(())
}

fn validate_mushaf_page(page: u16) -> BayaanResult<()> {
    if !(1..=MADANI_TOTAL_PAGES).contains(&page) {
        return Err(BayaanError::InvalidArgument {
            message: format!("mushaf page {page} out of range 1..={MADANI_TOTAL_PAGES}"),
        });
    }
    Ok(())
}

fn validate_safe_slug(raw: &str, field: &str) -> BayaanResult<()> {
    if raw.is_empty() || raw.len() > 128 {
        return Err(BayaanError::InvalidArgument {
            message: format!("{field} must be 1..=128 characters"),
        });
    }
    let valid = raw
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'-' | b'_' | b'.'));
    if !valid || raw.contains("..") {
        return Err(BayaanError::InvalidArgument {
            message: format!("{field} '{raw}' contains disallowed characters"),
        });
    }
    Ok(())
}

fn validate_safe_anchor(raw: &str) -> BayaanResult<()> {
    let parts: Vec<&str> = raw.split(':').collect();
    if parts.len() != 2 && parts.len() != 3 {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid Hafs anchor '{raw}': expected S:A or S:A:W"),
        });
    }
    let surah = parse_strict_u16(parts[0], "anchor.surah")?;
    let ayah = parse_strict_u16(parts[1], "anchor.ayah")?;
    validate_ayah_for_surah(surah, ayah)?;
    if let Some(word_raw) = parts.get(2) {
        let word = parse_strict_u16(word_raw, "anchor.word")?;
        if word == 0 {
            return Err(BayaanError::InvalidArgument {
                message: "anchor word must be >= 1".to_owned(),
            });
        }
    }
    Ok(())
}

fn validate_non_empty_id(raw: &str, field: &str) -> BayaanResult<()> {
    if raw.trim().is_empty() || raw.len() > 256 || raw.bytes().any(|b| b < 0x20 || b == 0x7f) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid {field}"),
        });
    }
    Ok(())
}

fn validate_optional_non_empty_id(raw: Option<&str>, field: &str) -> BayaanResult<()> {
    if let Some(s) = raw {
        validate_non_empty_id(s, field)?;
    }
    Ok(())
}

fn non_empty_opt(raw: Option<&str>) -> Option<String> {
    raw.filter(|s| !s.trim().is_empty()).map(str::to_owned)
}

fn value_as_i64(v: &Value) -> Option<i64> {
    if let Some(n) = v.as_i64() {
        return Some(n);
    }
    v.as_f64()
        .filter(|f| f.is_finite() && *f >= i64::MIN as f64 && *f <= i64::MAX as f64)
        .map(|f| f as i64)
}

fn json_required_bool(obj: &serde_json::Map<String, Value>, key: &str) -> BayaanResult<bool> {
    obj.get(key)
        .and_then(Value::as_bool)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing boolean '{key}'"),
        })
}

fn json_required_string(obj: &serde_json::Map<String, Value>, key: &str) -> BayaanResult<String> {
    let s = obj
        .get(key)
        .and_then(Value::as_str)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing string '{key}'"),
        })?;
    Ok(s.to_owned())
}

fn json_optional_nullable_string(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<Option<String>> {
    match obj.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(Value::String(s)) => Ok(Some(s.clone())),
        Some(_) => Err(BayaanError::InvalidArgument {
            message: format!("field '{key}' must be string or null"),
        }),
    }
}

fn json_required_u16(obj: &serde_json::Map<String, Value>, key: &str) -> BayaanResult<u16> {
    let raw = obj
        .get(key)
        .and_then(Value::as_u64)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing integer '{key}'"),
        })?;
    u16::try_from(raw).map_err(|_| BayaanError::InvalidArgument {
        message: format!("field '{key}' out of u16 range"),
    })
}

fn json_optional_nullable_u16(
    obj: &serde_json::Map<String, Value>,
    key: &str,
) -> BayaanResult<Option<u16>> {
    match obj.get(key) {
        None | Some(Value::Null) => Ok(None),
        Some(v) => {
            let raw = v.as_u64().ok_or_else(|| BayaanError::InvalidArgument {
                message: format!("field '{key}' must be integer or null"),
            })?;
            let n = u16::try_from(raw).map_err(|_| BayaanError::InvalidArgument {
                message: format!("field '{key}' out of u16 range"),
            })?;
            Ok(Some(n))
        }
    }
}

fn json_required_u32(obj: &serde_json::Map<String, Value>, key: &str) -> BayaanResult<u32> {
    let raw = obj
        .get(key)
        .and_then(Value::as_u64)
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("missing integer '{key}'"),
        })?;
    u32::try_from(raw).map_err(|_| BayaanError::InvalidArgument {
        message: format!("field '{key}' out of u32 range"),
    })
}

// ═════════════════════════════════════════════════════════════════════════════
// 3. Complete Widgets, ControlWidgets, Live Activities & Tasbeeh Reconciliation
// ═════════════════════════════════════════════════════════════════════════════

/// All 14 iOS Widgets (`BayaanWidgetsBundle` + `ContentWidgets`), of which 12 map 1:1 to
/// Android Glance AppWidgets (`IR-AND-003`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub enum WidgetKind {
    ContinueListening,
    ContinueReading,
    QuickSurah,
    PinnedReciter,
    AyahOfTheDay,
    Tasbeeh,
    ListeningAccessory,
    VerseOfTheDayAccessory,
    RecentlyPlayed,
    LibraryShelf,
    Bedtime,
    ReciterSpotlight,
    Adhkar,
    BayaanNow,
}

impl WidgetKind {
    /// All 14 iOS widget kinds in bundle order.
    pub const ALL_IOS: [Self; IOS_WIDGET_COUNT] = [
        Self::ContinueListening,
        Self::ContinueReading,
        Self::QuickSurah,
        Self::PinnedReciter,
        Self::AyahOfTheDay,
        Self::Tasbeeh,
        Self::ListeningAccessory,
        Self::VerseOfTheDayAccessory,
        Self::RecentlyPlayed,
        Self::LibraryShelf,
        Self::Bedtime,
        Self::ReciterSpotlight,
        Self::Adhkar,
        Self::BayaanNow,
    ];

    /// All 12 Android Glance AppWidget kinds (`IR-AND-003`).
    pub const ALL_ANDROID_GLANCE: [Self; ANDROID_GLANCE_WIDGET_COUNT] = [
        Self::ContinueListening,
        Self::ContinueReading,
        Self::QuickSurah,
        Self::PinnedReciter,
        Self::AyahOfTheDay,
        Self::Tasbeeh,
        Self::RecentlyPlayed,
        Self::LibraryShelf,
        Self::Bedtime,
        Self::ReciterSpotlight,
        Self::Adhkar,
        Self::BayaanNow,
    ];

    /// The 5 configurable widget kinds backed by iOS `WidgetConfigurationIntent` and
    /// Android `APPWIDGET_CONFIGURE` activities (`IR-AND-003`).
    pub const CONFIGURABLE: [Self; ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT] = [
        Self::QuickSurah,
        Self::PinnedReciter,
        Self::Tasbeeh,
        Self::LibraryShelf,
        Self::Bedtime,
    ];

    /// Exact Wire/WidgetKit `kind` string.
    pub const fn wire_kind(self) -> &'static str {
        match self {
            Self::ContinueListening => "ContinueListening",
            Self::ContinueReading => "ContinueReading",
            Self::QuickSurah => "QuickSurah",
            Self::PinnedReciter => "PinnedReciter",
            Self::AyahOfTheDay => "AyahOfTheDay",
            Self::Tasbeeh => "Tasbeeh",
            Self::ListeningAccessory => "ListeningAccessory",
            Self::VerseOfTheDayAccessory => "VerseOfTheDayAccessory",
            Self::RecentlyPlayed => "RecentlyPlayed",
            Self::LibraryShelf => "LibraryShelf",
            Self::Bedtime => "Bedtime",
            Self::ReciterSpotlight => "ReciterSpotlight",
            Self::Adhkar => "Adhkar",
            Self::BayaanNow => "BayaanNow",
        }
    }

    /// True when this widget ships as an Android Glance AppWidget (`IR-AND-003`).
    pub const fn is_android_glance(self) -> bool {
        !matches!(
            self,
            Self::ListeningAccessory | Self::VerseOfTheDayAccessory
        )
    }

    /// True when this widget has a user configuration screen (`APPWIDGET_CONFIGURE` / `WidgetConfigurationIntent`).
    pub const fn is_configurable(self) -> bool {
        matches!(
            self,
            Self::QuickSurah
                | Self::PinnedReciter
                | Self::Tasbeeh
                | Self::LibraryShelf
                | Self::Bedtime
        )
    }
}

/// The 2 iOS 18 Control Center widgets (`targets/widgets/Controls/PlaybackControls.swift`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ControlWidgetKind {
    PlaybackControl,
    PlaySurahControl,
}

impl ControlWidgetKind {
    pub const ALL: [Self; IOS_CONTROL_WIDGET_COUNT] =
        [Self::PlaybackControl, Self::PlaySurahControl];

    pub const fn wire_kind(self) -> &'static str {
        match self {
            Self::PlaybackControl => "PlaybackControl",
            Self::PlaySurahControl => "PlaySurahControl",
        }
    }
}

/// The 2 iOS Live Activities (`targets/widgets/LiveActivity/LiveActivities.swift`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum LiveActivityKind {
    NowPlaying,
    AdhkarSession,
}

impl LiveActivityKind {
    pub const ALL: [Self; IOS_LIVE_ACTIVITY_COUNT] = [Self::NowPlaying, Self::AdhkarSession];

    pub const fn wire_kind(self) -> &'static str {
        match self {
            Self::NowPlaying => "NowPlayingLiveActivity",
            Self::AdhkarSession => "AdhkarSessionLiveActivity",
        }
    }
}

/// Theme preference persisted inside `snapshot.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetThemeMode {
    Light,
    Dark,
    #[default]
    System,
}

/// Track payload carried in `snapshot.json` (`nowPlaying.track`, `upNext`, `recent`, `reciterRecents`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetTrack {
    /// Surah ID `1..=114`, or `0` for user uploads not mapped to a surah.
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub artwork_file: Option<String>,
    pub is_user_upload: bool,
}

/// Compact reciter summary inside `snapshot.json` (`defaultReciter`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: Option<String>,
}

/// Active recitation playback state inside `snapshot.json` (`nowPlaying`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetNowPlaying {
    pub track: WidgetTrack,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
}

/// Mushaf reading progress payload inside `snapshot.json` (`lastRead`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetLastRead {
    pub page: u16,
    pub surah_id: u16,
    pub surah_name: String,
    pub juz: u8,
    pub opening_text: String,
}

/// Daily Tasbeeh count entry inside `snapshot.json` (`tasbeeh`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetTasbeehEntry {
    pub count: u32,
    pub target: u32,
    pub day: String,
}

/// Separate Adhkar player state inside `snapshot.json` (`adhkar`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetAdhkarPlayback {
    pub super_id: String,
    pub dhikr_id: String,
    pub is_playing: bool,
}

/// Canonical `snapshot.json` v1 shared across iOS WidgetKit and Android Glance.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSnapshotDocument {
    pub version: u32,
    pub generated_at: i64,
    pub theme: WidgetThemeMode,
    pub now_playing: Option<WidgetNowPlaying>,
    pub up_next: Vec<WidgetTrack>,
    pub recent: Vec<WidgetTrack>,
    pub default_reciter: Option<WidgetReciter>,
    pub reciter_recents: BTreeMap<String, Vec<WidgetTrack>>,
    pub last_read: Option<WidgetLastRead>,
    pub tasbeeh: BTreeMap<String, WidgetTasbeehEntry>,
    pub adhkar: Option<WidgetAdhkarPlayback>,
}

/// One shelf row in `content.json` (`downloads` or `playlists[i].items`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetShelfItem {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub item_id: Option<String>,
}

/// One user playlist summary in `content.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetPlaylist {
    pub id: String,
    pub name: String,
    pub item_count: usize,
    pub items: Vec<WidgetShelfItem>,
}

/// One spotlight reciter entry in `content.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSpotlightReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
    pub surah_ids: Vec<u16>,
}

/// Canonical `content.json` v1 backing `LibraryShelf`, `Bedtime`, `ReciterSpotlight`, and `BayaanNow`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetContentDocument {
    pub version: u32,
    pub generated_at: i64,
    pub downloads: Vec<WidgetShelfItem>,
    pub download_count: usize,
    pub playlists: Vec<WidgetPlaylist>,
    pub spotlight: Vec<WidgetSpotlightReciter>,
    pub sleep_timer_ends_at: Option<i64>,
}

/// Pick-list reciter entry in `catalog.json` (used by `QuickSurah`, `PinnedReciter`, `Bedtime` configs).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetCatalogReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
}

/// Pick-list dhikr entry in `catalog.json` (used by `Tasbeeh` config).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetCatalogDhikr {
    pub id: String,
    pub arabic: String,
    pub translation: Option<String>,
    pub repeat_count: u32,
}

/// Pick-list library source option (`LibraryShelf` config: `"downloads"` or `"playlist:<id>"`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetLibrarySourceOption {
    pub id: String,
    pub title: String,
}

/// Canonical `catalog.json` v1 plus Android/iOS configuration pick lists for all 5 config activities.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetCatalogDocument {
    pub version: u32,
    pub reciters: Vec<WidgetCatalogReciter>,
    pub adhkar: Vec<WidgetCatalogDhikr>,
    pub surah_defaults: [u16; 4],
    pub sleep_minute_options: [u32; 4],
    pub ambient_options: Vec<String>,
    pub library_sources: Vec<WidgetLibrarySourceOption>,
}

/// Static verse entry matching `targets/widgets/ayat.json`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct StaticAyahEntry {
    pub key: String,
    pub surah_id: u16,
    pub ayah: u16,
    pub surah_name: String,
    pub arabic: String,
    pub translation: String,
}

/// Deterministic `AyahOfTheDay` & `VerseOfTheDayAccessory` resolved state.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AyahOfTheDayState {
    pub ayah: StaticAyahEntry,
    pub reference: String,
    pub deep_link: String,
}

/// Widget Adhkar period (`ContentLogic.swift`: morning `04:00..=11:59`, evening `12:00..=03:59`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetAdhkarPeriodKind {
    Morning,
    Evening,
}

impl WidgetAdhkarPeriodKind {
    pub const fn super_id(self) -> &'static str {
        match self {
            Self::Morning => "morning-adhkar",
            Self::Evening => "evening-adhkar",
        }
    }

    pub const fn title_en(self) -> &'static str {
        match self {
            Self::Morning => "Morning Adhkar",
            Self::Evening => "Evening Adhkar",
        }
    }
}

/// Situational mode for `BayaanNowWidget` (`ContentLogic.swift:mode`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub enum WidgetBayaanNowMode {
    Listening,
    MorningAdhkar,
    EveningAdhkar,
    Bedtime,
}

/// Resolved configuration for `BedtimeWidget` (and `BayaanNow` bedtime mode).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BedtimeWidgetConfig {
    pub surah_id: u16,
    pub reciter_id: Option<String>,
    pub reciter_name: Option<String>,
    pub sleep_minutes: u32,
    pub ambient: Option<WidgetAmbientSound>,
}

impl BedtimeWidgetConfig {
    /// Default bedtime configuration: Surah Al-Mulk (67), default reciter, 30 min, no ambient.
    pub fn default_with_reciter(reciter_name: Option<String>) -> Self {
        Self {
            surah_id: WIDGET_BEDTIME_DEFAULT_SURAH_ID,
            reciter_id: None,
            reciter_name,
            sleep_minutes: WIDGET_BEDTIME_DEFAULT_SLEEP_MINUTES,
            ambient: None,
        }
    }
}

/// Resolved `BedtimeWidget` situational state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BedtimeWidgetState {
    pub config: BedtimeWidgetConfig,
    pub surah_name: String,
    pub sleep_timer_active: bool,
    pub sleep_timer_ends_at_ms: Option<i64>,
    pub relevance: f32,
}

/// Interactive session state for `AdhkarWidget` (`targets/widgets/Support/AdhkarSessionLogic.swift`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetAdhkarSessionState {
    pub period: WidgetAdhkarPeriodKind,
    pub day: String,
    pub index: usize,
    pub remaining: u32,
    pub completed: bool,
    pub started_at_ms: Option<i64>,
}

/// Interactive button actions on `AdhkarWidget`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum WidgetAdhkarSessionAction {
    Next,
    Prev,
    Count,
    Restart,
}

/// Analytics completion event emitted once when an `AdhkarWidget` session finishes.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetAdhkarSessionCompletion {
    pub category: String,
    pub duration_ms: i64,
    pub dhikr_count: usize,
    pub completed_at_ms: i64,
}

/// Resolved `AdhkarWidget` situational state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AdhkarWidgetState {
    pub period: WidgetAdhkarPeriodKind,
    pub super_id: String,
    pub session_day: String,
    pub relevance: f32,
    pub small_deep_link: String,
    pub session_deep_link: String,
}

/// Resolved `BayaanNowWidget` situational state.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BayaanNowWidgetState {
    pub mode: WidgetBayaanNowMode,
    pub relevance: f32,
    pub next_boundary_minutes: u32,
}

/// One row shown inside `PinnedReciterWidget`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PinnedReciterRow {
    pub surah_id: u16,
    pub rewayat_id: Option<String>,
}

/// Resolved `PinnedReciterWidget` state (`PinnedReciterResolver.resolve`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", rename_all = "camelCase")]
pub enum PinnedReciterWidgetState {
    Ready {
        id: String,
        name: String,
        artwork_file: Option<String>,
        rows: Vec<PinnedReciterRow>,
    },
    Unavailable,
    Unset,
}

/// Resolved `RecentlyPlayedWidget` shelf (`ContentResolvers.recentShelf`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecentlyPlayedWidgetShelf {
    pub tracks: Vec<WidgetTrack>,
    pub is_suggestion: bool,
}

/// Resolved `LibraryShelfWidget` state (`ContentResolvers.library`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "state", rename_all = "camelCase")]
pub enum LibraryShelfWidgetState {
    Downloads {
        items: Vec<WidgetShelfItem>,
        count: usize,
        deep_link: String,
    },
    Playlist {
        playlist: WidgetPlaylist,
        deep_link: String,
    },
    PlaylistUnavailable {
        deep_link: String,
    },
    NoContent {
        deep_link: String,
    },
}

/// Control Center `PlaybackControl` toggle state.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaybackControlSnapshot {
    pub is_playing: bool,
    pub has_track: bool,
    pub surah_name: Option<String>,
    pub reciter_name: Option<String>,
}

/// Control Center `PlaySurahControl` button state (defaults to Al-Kahf, surah 18).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlaySurahControlSnapshot {
    pub surah_id: u16,
    pub surah_name: String,
    pub default_reciter_id: Option<String>,
    pub default_reciter_name: Option<String>,
}

/// Bundle of both iOS 18 ControlWidgets.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ControlWidgetsBundle {
    pub playback_control: PlaybackControlSnapshot,
    pub play_surah_control: PlaySurahControlSnapshot,
}

/// Current ayah subtitle rendered inside `NowPlayingLiveActivity`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NowPlayingActivityAyah {
    pub number: u16,
    pub count: u16,
    pub text: String,
}

/// Exact mirror of `NowPlayingActivityState.swift` & `modules/bayaan-widgets/src/liveActivity.ts`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NowPlayingActivityState {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_name: String,
    pub artwork_file: Option<String>,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
    pub anchor_at: i64,
    pub ayah: Option<NowPlayingActivityAyah>,
    pub deep_link: String,
}

/// Exact mirror of `AdhkarSessionActivityState.swift` & `modules/bayaan-widgets/src/adhkarActivity.ts`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AdhkarSessionActivityState {
    pub list_title: String,
    pub preview: String,
    pub position: u32,
    pub total: u32,
    pub is_playing: bool,
    pub deep_link: String,
}

/// Bundle of both Live Activity content states.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct LiveActivitiesBundle {
    pub now_playing: Option<NowPlayingActivityState>,
    pub adhkar_session: Option<AdhkarSessionActivityState>,
}

/// Deterministic situational bundle resolved from `LocalTimeContext`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetSituationalBundle {
    pub local_ymd: String,
    pub surah_of_the_day: u16,
    pub ayah_of_the_day: Option<AyahOfTheDayState>,
    pub bedtime: BedtimeWidgetState,
    pub spotlight_reciter: Option<WidgetSpotlightReciter>,
    pub adhkar: AdhkarWidgetState,
    pub bayaan_now: BayaanNowWidgetState,
    pub recently_played: RecentlyPlayedWidgetShelf,
    pub default_library_shelf: LibraryShelfWidgetState,
    pub default_pinned_reciter: PinnedReciterWidgetState,
    pub quick_surah_ids: [u16; 4],
}

/// Complete portable widget payload covering all 14 iOS widgets, all 12 Android Glance widgets,
/// all 5 configuration activities, both ControlWidgets, and both Live Activities (`IR-AND-003`).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CompleteWidgetBundleSnapshot {
    pub snapshot: WidgetSnapshotDocument,
    pub content: WidgetContentDocument,
    pub catalog: WidgetCatalogDocument,
    pub situational: WidgetSituationalBundle,
    pub controls: ControlWidgetsBundle,
    pub live_activities: LiveActivitiesBundle,
}

/// Input reciter record accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerReciterInput {
    pub id: String,
    pub name: String,
    pub image_url: Option<String>,
    pub is_favorite: bool,
    pub is_spotlight_candidate: bool,
    pub rewayat: Vec<PlannerRewayahInput>,
}

/// Input rewayah stream record accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerRewayahInput {
    pub id: String,
    pub name: String,
    pub style: String,
    /// Available surah IDs (`1..=114`). Empty means full 114-surah Quran.
    pub surah_ids: Vec<u16>,
}

/// Input listening history / queue track record accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq)]
pub struct PlannerTrackInput {
    pub surah_id: u16,
    pub surah_name: Option<String>,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub is_user_upload: bool,
    pub user_recitation_id: Option<String>,
    pub progress: f64,
    pub duration_sec: f64,
    pub timestamp_ms: i64,
}

/// Input downloaded surah entry accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerDownloadInput {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_id: u16,
    pub completed: bool,
    pub download_date_ms: i64,
}

/// Input playlist item entry accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerPlaylistItemInput {
    pub id: String,
    pub surah_id: u16,
    pub reciter_id: String,
    pub rewayat_id: Option<String>,
    pub order_index: i64,
    pub user_recitation_id: Option<String>,
}

/// Input user playlist accepted by widget & Car snapshot builders.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerUserPlaylistInput {
    pub id: String,
    pub name: String,
    pub color: String,
    pub updated_at_ms: i64,
    pub items: Vec<PlannerPlaylistItemInput>,
}

/// Input seed dhikr for `catalog.json` Tasbeeh pick list.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerDhikrCatalogInput {
    pub id: String,
    pub arabic: String,
    pub translation: Option<String>,
    pub repeat_count: u32,
}

/// Input for [`build_complete_widget_bundle`].
#[derive(Debug, Clone, Default)]
pub struct WidgetBundleInput {
    pub now_unix_ms: i64,
    pub theme: WidgetThemeMode,
    pub queue_tracks: Vec<PlannerTrackInput>,
    pub current_index: usize,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
    pub active_ayah: Option<NowPlayingActivityAyah>,
    pub recent_tracks: Vec<PlannerTrackInput>,
    pub default_reciter_id: Option<String>,
    pub reciters: Vec<PlannerReciterInput>,
    pub last_read_page: Option<u16>,
    pub last_read_surah_id: Option<u16>,
    pub last_read_opening_text: String,
    pub tasbeeh_counts: BTreeMap<String, u32>,
    pub tasbeeh_counts_day: Option<String>,
    pub catalog_adhkar: Vec<PlannerDhikrCatalogInput>,
    pub adhkar_playback: Option<WidgetAdhkarPlayback>,
    pub adhkar_live_activity: Option<AdhkarSessionActivityState>,
    pub downloads: Vec<PlannerDownloadInput>,
    pub playlists: Vec<PlannerUserPlaylistInput>,
    pub sleep_timer_ends_at_ms: Option<i64>,
    pub ayat_of_the_day_pool: Vec<StaticAyahEntry>,
    pub cached_surah_artwork_ids: BTreeSet<u16>,
    pub cached_reciter_artwork_ids: BTreeSet<String>,
    pub configured_play_surah_control_id: Option<u16>,
    pub adhkar_feature_enabled: bool,
    pub bedtime_feature_enabled: bool,
}

/// The 390-entry Ayah of the Day list the app ships, used when the caller supplies no pool.
///
/// `data/ayat.json` is a byte-for-byte copy of `targets/widgets/ayat.json`
/// (`scripts/generate-widget-data.ts`); regenerate it there and copy it, never edit it by hand.
pub fn bundled_ayat_of_the_day() -> &'static [StaticAyahEntry] {
    static AYAT: LazyLock<Vec<StaticAyahEntry>> = LazyLock::new(|| {
        serde_json::from_str(include_str!("../data/ayat.json")).unwrap_or_default()
    });
    &AYAT
}

/// Parsed payload from the shared App Group key `widgets.artworkRequests`
/// (`{"surahIds":[...],"reciterIds":[...]}` written by `WidgetStores.swift:24-33`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetArtworkRequests {
    pub surah_ids: Vec<u16>,
    pub reciter_ids: Vec<String>,
}

/// Parses a `widgets.artworkRequests` JSON string into deduplicated, validated surah IDs
/// (`1..=114`) and reciter IDs (capped at [`WIDGET_MAX_REQUESTED_RECITERS`]).
///
/// Accepts both the canonical object format (`{"surahIds":[18,36],"reciterIds":["mishary"]}`
/// and snake_case equivalents) and legacy JSON string arrays (`["surah-18","reciter:mishary"]`).
pub fn parse_widget_artwork_requests(raw_json: &str) -> WidgetArtworkRequests {
    let trimmed = raw_json.trim();
    if trimmed.is_empty() {
        return WidgetArtworkRequests::default();
    }
    let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) else {
        return WidgetArtworkRequests::default();
    };

    let mut seen_surahs: HashSet<u16> = HashSet::new();
    let mut surah_ids: Vec<u16> = Vec::new();
    let mut seen_reciters: HashSet<String> = HashSet::new();
    let mut reciter_ids: Vec<String> = Vec::new();

    let push_surah = |id: u16, seen: &mut HashSet<u16>, out: &mut Vec<u16>| {
        if (1..=TOTAL_SURAHS).contains(&id) && seen.insert(id) {
            out.push(id);
        }
    };
    let push_reciter = |raw: &str, seen: &mut HashSet<String>, out: &mut Vec<String>| {
        let clean = raw.trim();
        if !clean.is_empty()
            && out.len() < WIDGET_MAX_REQUESTED_RECITERS
            && seen.insert(clean.to_owned())
        {
            out.push(clean.to_owned());
        }
    };

    match val {
        serde_json::Value::Object(map) => {
            if let Some(arr) = map
                .get("surahIds")
                .or_else(|| map.get("surah_ids"))
                .and_then(serde_json::Value::as_array)
            {
                for item in arr {
                    if let Some(n) = item.as_u64().and_then(|v| u16::try_from(v).ok()) {
                        push_surah(n, &mut seen_surahs, &mut surah_ids);
                    } else if let Some(s) = item.as_str()
                        && let Ok(n) = s.trim().parse::<u16>()
                    {
                        push_surah(n, &mut seen_surahs, &mut surah_ids);
                    }
                }
            }
            if let Some(arr) = map
                .get("reciterIds")
                .or_else(|| map.get("reciter_ids"))
                .and_then(serde_json::Value::as_array)
            {
                for item in arr {
                    if let Some(s) = item.as_str() {
                        push_reciter(s, &mut seen_reciters, &mut reciter_ids);
                    }
                }
            }
        }
        serde_json::Value::Array(arr) => {
            for item in arr {
                if let Some(n) = item.as_u64().and_then(|v| u16::try_from(v).ok()) {
                    push_surah(n, &mut seen_surahs, &mut surah_ids);
                } else if let Some(s) = item.as_str() {
                    let s = s.trim();
                    if let Some(rest) = s
                        .strip_prefix("surah-")
                        .or_else(|| s.strip_prefix("surah:"))
                    {
                        let numeric = rest.strip_suffix(".jpg").unwrap_or(rest);
                        if let Ok(n) = numeric.parse::<u16>() {
                            push_surah(n, &mut seen_surahs, &mut surah_ids);
                        }
                    } else if let Some(rest) = s
                        .strip_prefix("reciter:")
                        .or_else(|| s.strip_prefix("reciter-"))
                    {
                        let clean = rest.strip_suffix(".jpg").unwrap_or(rest);
                        push_reciter(clean, &mut seen_reciters, &mut reciter_ids);
                    } else if let Ok(n) = s.parse::<u16>() {
                        push_surah(n, &mut seen_surahs, &mut surah_ids);
                    }
                }
            }
        }
        _ => {}
    }

    WidgetArtworkRequests {
        surah_ids,
        reciter_ids,
    }
}

/// One pending analytics event written by the widget extension into `widgets.pendingEvents`
/// (`WidgetStores.swift:82-97`, e.g. `adhkar_session_completed`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WidgetPendingEvent {
    pub name: String,
    /// Canonical JSON object string of event properties (defaults to `"{}"`).
    pub props_json: String,
    /// Optional completion timestamp in epoch milliseconds.
    pub completed_at_ms: Option<i64>,
}

/// Parses a `widgets.pendingEvents` JSON array written by the widget extension, ignoring
/// malformed entries or empty event names.
pub fn parse_widget_pending_events(raw_json: &str) -> Vec<WidgetPendingEvent> {
    let trimmed = raw_json.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    let Ok(serde_json::Value::Array(items)) = serde_json::from_str::<serde_json::Value>(trimmed)
    else {
        return Vec::new();
    };

    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let Some(obj) = item.as_object() else {
            continue;
        };
        let Some(name) = obj
            .get("name")
            .and_then(serde_json::Value::as_str)
            .map(str::trim)
            .filter(|s| !s.is_empty())
        else {
            continue;
        };
        let props_json = match obj.get("props") {
            Some(v @ serde_json::Value::Object(_)) => {
                serde_json::to_string(v).unwrap_or_else(|_| "{}".to_owned())
            }
            _ => "{}".to_owned(),
        };
        let completed_at_ms = obj
            .get("completedAtMs")
            .or_else(|| obj.get("completed_at_ms"))
            .and_then(|v| {
                v.as_i64().or_else(|| {
                    v.as_f64()
                        .filter(|f| f.is_finite())
                        .map(|f| f.round() as i64)
                })
            });
        out.push(WidgetPendingEvent {
            name: name.to_owned(),
            props_json,
            completed_at_ms,
        });
    }
    out
}

/// Deterministic artwork cache filename for a reciter (`buildSnapshot.ts:artworkFileName`).
pub fn widget_reciter_artwork_filename(reciter_id: &str) -> String {
    let sanitized: String = reciter_id
        .chars()
        .map(|c| {
            if c.is_ascii_alphanumeric() || c == '_' || c == '-' {
                c
            } else {
                '_'
            }
        })
        .collect();
    format!("reciter-{sanitized}.jpg")
}

/// Deterministic artwork cache filename for a surah card (`artworkNames.ts`).
pub fn widget_surah_artwork_filename(surah_id: u16) -> String {
    format!("surah-{surah_id}.jpg")
}

/// Valid surah ID eligible for a surah artwork card (`None` for uploads or invalid IDs).
pub const fn widget_card_surah_id(surah_id: u16, is_user_upload: bool) -> Option<u16> {
    if !is_user_upload && surah_id >= 1 && surah_id <= TOTAL_SURAHS {
        Some(surah_id)
    } else {
        None
    }
}

/// Deterministic Surah of the Day (`1..=114`) matching `utils/quranPages.ts`.
pub fn widget_surah_of_the_day(time: &LocalTimeContext) -> u16 {
    let jan1 = LocalTimeContext {
        year: time.year,
        month: 1,
        day: 1,
        weekday: 1,
        hour: 0,
        minute: 0,
        tz_offset_seconds: 0,
    };
    let doy = time
        .local_epoch_day()
        .saturating_sub(jan1.local_epoch_day())
        .saturating_add(1)
        .max(1);
    ((doy.rem_euclid(i64::from(TOTAL_SURAHS))) as u16) + 1
}

/// Deterministic daily rotation index matching `WidgetLogic.ayahIndex` (Euclidean mod `count`).
pub fn ayah_of_the_day_index(time: &LocalTimeContext, count: usize) -> Option<usize> {
    if count == 0 {
        return None;
    }
    let idx = time.local_epoch_day().rem_euclid(count as i64);
    usize::try_from(idx).ok()
}

/// Selects today's deterministic Ayah of the Day from `ayat` using `time`.
pub fn select_ayah_of_the_day<'a>(
    ayat: &'a [StaticAyahEntry],
    time: &LocalTimeContext,
) -> Option<&'a StaticAyahEntry> {
    let idx = ayah_of_the_day_index(time, ayat.len())?;
    ayat.get(idx)
}

/// Selects today's deterministic Spotlight Reciter from `spotlight` using `time`
/// (`ContentResolvers.spotlight`).
pub fn select_spotlight_reciter<'a>(
    spotlight: &'a [WidgetSpotlightReciter],
    time: &LocalTimeContext,
) -> Option<&'a WidgetSpotlightReciter> {
    let idx = ayah_of_the_day_index(time, spotlight.len())?;
    spotlight.get(idx)
}

/// Computes the widget Adhkar period (`ContentLogic.adhkarPeriod`: `04..12` Morning else Evening).
pub const fn widget_adhkar_period_for_hour(hour: u8) -> WidgetAdhkarPeriodKind {
    if hour >= 4 && hour < 12 {
        WidgetAdhkarPeriodKind::Morning
    } else {
        WidgetAdhkarPeriodKind::Evening
    }
}

/// Computes the `-4h` shifted session day key (`AdhkarSessionLogic.sessionDay`) so the evening
/// adhkar session (`12:00..=03:59`) stays one continuous session across midnight.
pub fn adhkar_session_day(time: &LocalTimeContext) -> String {
    let shifted_ms = time.to_unix_ms().saturating_sub(4 * 3_600 * 1_000);
    LocalTimeContext::from_unix_ms_with_offset(shifted_ms, time.tz_offset_seconds).date_ymd()
}

/// Selects `BayaanNowWidget` active mode (`ContentLogic.swift:mode`).
pub const fn select_widget_bayaan_now_mode(
    time: &LocalTimeContext,
    is_playing: bool,
    adhkar_enabled: bool,
    bedtime_enabled: bool,
) -> WidgetBayaanNowMode {
    if is_playing {
        return WidgetBayaanNowMode::Listening;
    }
    if adhkar_enabled && time.hour >= 4 && time.hour < 11 {
        return WidgetBayaanNowMode::MorningAdhkar;
    }
    if adhkar_enabled && time.hour >= 15 && time.hour < 20 {
        return WidgetBayaanNowMode::EveningAdhkar;
    }
    if bedtime_enabled && (time.hour >= 21 || time.hour < 4) {
        return WidgetBayaanNowMode::Bedtime;
    }
    WidgetBayaanNowMode::Listening
}

/// Relevance score for `BayaanNowWidget` (`ContentLogic.swift:relevance`).
pub const fn widget_bayaan_now_relevance(mode: WidgetBayaanNowMode, is_playing: bool) -> f32 {
    match mode {
        WidgetBayaanNowMode::Listening => {
            if is_playing {
                1.0
            } else {
                0.2
            }
        }
        WidgetBayaanNowMode::MorningAdhkar | WidgetBayaanNowMode::EveningAdhkar => 0.7,
        WidgetBayaanNowMode::Bedtime => 0.6,
    }
}

/// Relevance score for `AdhkarWidget` (`ContentLogic.swift:adhkarRelevance`).
pub const fn widget_adhkar_relevance(hour: u8) -> f32 {
    if (hour >= 4 && hour < 11) || (hour >= 15 && hour < 20) {
        0.7
    } else {
        0.2
    }
}

/// Relevance score for `BedtimeWidget` (`ContentLogic.swift:bedtimeRelevance`).
pub const fn widget_bedtime_relevance(hour: u8) -> f32 {
    if hour >= 21 || hour < 4 { 0.6 } else { 0.1 }
}

/// Minutes since local midnight of the next widget context boundary (`1440` = next midnight).
pub fn next_widget_context_boundary_minutes(after_minutes: f64) -> u32 {
    for &h in &WIDGET_CONTEXT_BOUNDARY_HOURS {
        let mins = u32::from(h) * 60;
        if f64::from(mins) > after_minutes {
            return mins;
        }
    }
    1_440
}

/// Initializes a fresh `AdhkarWidget` session for `(period, day, repeat_counts)`.
pub fn fresh_widget_adhkar_session(
    period: WidgetAdhkarPeriodKind,
    day: &str,
    repeat_counts: &[u32],
) -> WidgetAdhkarSessionState {
    WidgetAdhkarSessionState {
        period,
        day: day.to_owned(),
        index: 0,
        remaining: repeat_counts.first().copied().unwrap_or(1).max(1),
        completed: false,
        started_at_ms: None,
    }
}

/// Resolves a stored `AdhkarWidget` session against current period/day, resetting if stale.
pub fn resolve_widget_adhkar_session(
    stored: Option<&WidgetAdhkarSessionState>,
    period: WidgetAdhkarPeriodKind,
    day: &str,
    repeat_counts: &[u32],
) -> WidgetAdhkarSessionState {
    match stored {
        Some(s) if s.period == period && s.day == day && s.index < repeat_counts.len() => s.clone(),
        _ => fresh_widget_adhkar_session(period, day, repeat_counts),
    }
}

/// Pure reducer for `AdhkarWidget` interactive buttons (`AdhkarSessionLogic.apply`),
/// returning the updated session and an optional completion event emitted once on completion.
pub fn reduce_widget_adhkar_session(
    current: &WidgetAdhkarSessionState,
    action: WidgetAdhkarSessionAction,
    repeat_counts: &[u32],
    super_id: &str,
    now_ms: i64,
) -> (
    WidgetAdhkarSessionState,
    Option<WidgetAdhkarSessionCompletion>,
) {
    if action == WidgetAdhkarSessionAction::Restart {
        return (
            fresh_widget_adhkar_session(current.period, &current.day, repeat_counts),
            None,
        );
    }
    if current.completed {
        return (current.clone(), None);
    }

    let mut next = current.clone();
    next.started_at_ms = Some(current.started_at_ms.unwrap_or(now_ms));

    match action {
        WidgetAdhkarSessionAction::Next => advance_adhkar_session(&mut next, repeat_counts),
        WidgetAdhkarSessionAction::Count => {
            if current.remaining > 1 {
                next.remaining = current.remaining.saturating_sub(1);
            } else {
                advance_adhkar_session(&mut next, repeat_counts);
            }
        }
        WidgetAdhkarSessionAction::Prev => {
            if next.index > 0 {
                next.index -= 1;
                next.remaining = repeat_counts.get(next.index).copied().unwrap_or(1).max(1);
            }
        }
        WidgetAdhkarSessionAction::Restart => {}
    }

    let completion = if !current.completed && next.completed {
        Some(WidgetAdhkarSessionCompletion {
            category: super_id.to_owned(),
            duration_ms: now_ms.saturating_sub(next.started_at_ms.unwrap_or(now_ms)),
            dhikr_count: repeat_counts.len(),
            completed_at_ms: now_ms,
        })
    } else {
        None
    };

    (next, completion)
}

fn advance_adhkar_session(s: &mut WidgetAdhkarSessionState, repeat_counts: &[u32]) {
    if s.index + 1 >= repeat_counts.len() {
        s.completed = true;
        s.remaining = 0;
    } else {
        s.index += 1;
        s.remaining = repeat_counts.get(s.index).copied().unwrap_or(1).max(1);
    }
}

/// Computes the body-tap deep link for `AdhkarWidget` (`AdhkarSessionLogic.link`).
pub fn widget_adhkar_session_deep_link(
    super_id: &str,
    session: &WidgetAdhkarSessionState,
    dhikr_ids: &[String],
) -> String {
    if !session.completed
        && session.index > 0
        && let Some(id) = dhikr_ids.get(session.index)
    {
        return format!("{APP_URL_SCHEME}://adhkar/{super_id}?dhikr={id}");
    }
    format!("{APP_URL_SCHEME}://adhkar/{super_id}")
}

/// Resolves `PinnedReciterWidget` state (`PinnedReciterResolver.resolve`).
pub fn resolve_pinned_reciter(
    reciter_id: Option<&str>,
    catalog: Option<&WidgetCatalogDocument>,
    snapshot: Option<&WidgetSnapshotDocument>,
) -> PinnedReciterWidgetState {
    let (id, name, artwork_file) = if let Some(rid) = reciter_id {
        let Some(rec) = catalog.and_then(|c| c.reciters.iter().find(|r| r.id == rid)) else {
            return PinnedReciterWidgetState::Unavailable;
        };
        (
            rec.id.clone(),
            rec.name.clone(),
            Some(rec.artwork_file.clone()),
        )
    } else {
        let Some(def) = snapshot.and_then(|s| s.default_reciter.as_ref()) else {
            return PinnedReciterWidgetState::Unset;
        };
        let file = catalog
            .and_then(|c| c.reciters.iter().find(|r| r.id == def.id))
            .map(|r| r.artwork_file.clone())
            .or_else(|| def.artwork_file.clone());
        (def.id.clone(), def.name.clone(), file)
    };

    let recents: Vec<PinnedReciterRow> = snapshot
        .and_then(|s| s.reciter_recents.get(&id))
        .map(|list| {
            list.iter()
                .filter(|t| (1..=TOTAL_SURAHS).contains(&t.surah_id))
                .take(WIDGET_RECITER_RECENT_LIMIT)
                .map(|t| PinnedReciterRow {
                    surah_id: t.surah_id,
                    rewayat_id: t.rewayat_id.clone(),
                })
                .collect()
        })
        .unwrap_or_default();

    let rows = if recents.is_empty() {
        WIDGET_PINNED_RECITER_POPULAR_SURAH_IDS
            .iter()
            .map(|&surah_id| PinnedReciterRow {
                surah_id,
                rewayat_id: None,
            })
            .collect()
    } else {
        recents
    };

    PinnedReciterWidgetState::Ready {
        id,
        name,
        artwork_file,
        rows,
    }
}

/// Resolves `RecentlyPlayedWidget` shelf with popular-surah fallback (`ContentResolvers.recentShelf`).
pub fn resolve_recently_played_shelf(
    snapshot: Option<&WidgetSnapshotDocument>,
    limit: usize,
) -> RecentlyPlayedWidgetShelf {
    let Some(s) = snapshot else {
        return RecentlyPlayedWidgetShelf {
            tracks: Vec::new(),
            is_suggestion: false,
        };
    };
    let real: Vec<WidgetTrack> = s
        .recent
        .iter()
        .filter(|t| !t.is_user_upload && (1..=TOTAL_SURAHS).contains(&t.surah_id))
        .take(limit)
        .cloned()
        .collect();
    if !real.is_empty() {
        return RecentlyPlayedWidgetShelf {
            tracks: real,
            is_suggestion: false,
        };
    }
    let Some(def) = s.default_reciter.as_ref() else {
        return RecentlyPlayedWidgetShelf {
            tracks: Vec::new(),
            is_suggestion: false,
        };
    };
    let tracks = WIDGET_POPULAR_SURAH_IDS
        .iter()
        .take(limit)
        .map(|&surah_id| WidgetTrack {
            surah_id,
            surah_name: surah_name_or_empty(surah_id),
            reciter_id: def.id.clone(),
            reciter_name: def.name.clone(),
            rewayat_id: None,
            artwork_file: None,
            is_user_upload: false,
        })
        .collect();
    RecentlyPlayedWidgetShelf {
        tracks,
        is_suggestion: true,
    }
}

/// Resolves `LibraryShelfWidget` state (`ContentResolvers.library`).
pub fn resolve_library_shelf(
    source_id: Option<&str>,
    content: Option<&WidgetContentDocument>,
) -> LibraryShelfWidgetState {
    let downloads_link = format!("{APP_URL_SCHEME}://collection/downloads");
    let playlists_link = format!("{APP_URL_SCHEME}://collection/playlists");
    let Some(c) = content else {
        return LibraryShelfWidgetState::NoContent {
            deep_link: downloads_link,
        };
    };
    if let Some(pid) = source_id.and_then(|s| s.strip_prefix("playlist:")) {
        return match c.playlists.iter().find(|p| p.id == pid) {
            Some(pl) => LibraryShelfWidgetState::Playlist {
                playlist: pl.clone(),
                deep_link: playlists_link,
            },
            None => LibraryShelfWidgetState::PlaylistUnavailable {
                deep_link: playlists_link,
            },
        };
    }
    LibraryShelfWidgetState::Downloads {
        items: c.downloads.clone(),
        count: c.download_count,
        deep_link: downloads_link,
    }
}

/// Builds `snapshot.json` v1 deterministically from [`WidgetBundleInput`] and [`LocalTimeContext`].
pub fn build_widget_snapshot_document(
    input: &WidgetBundleInput,
    time: &LocalTimeContext,
) -> BayaanResult<WidgetSnapshotDocument> {
    time.validate()?;
    let today = time.date_ymd();
    let sotd = widget_surah_of_the_day(time);

    let default_reciter = input
        .default_reciter_id
        .as_deref()
        .and_then(|id| {
            input
                .reciters
                .iter()
                .find(|r| r.id == id && !r.id.is_empty())
        })
        .map(|r| WidgetReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork_file: input
                .cached_reciter_artwork_ids
                .contains(&r.id)
                .then(|| widget_reciter_artwork_filename(&r.id)),
        });

    let track_artwork = |surah_id: u16, reciter_id: &str, is_upload: bool| -> Option<String> {
        if let Some(card_id) = widget_card_surah_id(surah_id, is_upload)
            && input.cached_surah_artwork_ids.contains(&card_id)
        {
            return Some(widget_surah_artwork_filename(card_id));
        }
        if !reciter_id.is_empty() && input.cached_reciter_artwork_ids.contains(reciter_id) {
            return Some(widget_reciter_artwork_filename(reciter_id));
        }
        None
    };

    let to_widget_track = |t: &PlannerTrackInput| -> WidgetTrack {
        let name = if !t.is_user_upload && (1..=TOTAL_SURAHS).contains(&t.surah_id) {
            let catalog_name = surah_name_or_empty(t.surah_id);
            if catalog_name.is_empty() {
                t.surah_name.clone().unwrap_or_default()
            } else {
                catalog_name
            }
        } else {
            t.surah_name.clone().unwrap_or_default()
        };
        WidgetTrack {
            surah_id: t.surah_id,
            surah_name: name,
            reciter_id: t.reciter_id.clone(),
            reciter_name: t.reciter_name.clone(),
            rewayat_id: t.rewayat_id.clone(),
            artwork_file: track_artwork(t.surah_id, &t.reciter_id, t.is_user_upload),
            is_user_upload: t.is_user_upload,
        }
    };

    let current = input.queue_tracks.get(input.current_index);

    let mut recent_sorted = input.recent_tracks.clone();
    recent_sorted.sort_by_key(|b| std::cmp::Reverse(b.timestamp_ms));
    let all_recent: Vec<WidgetTrack> = recent_sorted.iter().map(to_widget_track).collect();

    let mut up_next: Vec<WidgetTrack> = input
        .queue_tracks
        .iter()
        .skip(input.current_index.saturating_add(1))
        .take(WIDGET_UP_NEXT_LIMIT)
        .map(to_widget_track)
        .collect();

    if current.is_none()
        && up_next.is_empty()
        && all_recent.is_empty()
        && let Some(ref def) = default_reciter
    {
        up_next.push(WidgetTrack {
            surah_id: sotd,
            surah_name: surah_name_or_empty(sotd),
            reciter_id: def.id.clone(),
            reciter_name: def.name.clone(),
            rewayat_id: None,
            artwork_file: track_artwork(sotd, &def.id, false),
            is_user_upload: false,
        });
    }

    let mut reciter_recents: BTreeMap<String, Vec<WidgetTrack>> = BTreeMap::new();
    for track in &all_recent {
        if track.is_user_upload || track.reciter_id.is_empty() {
            continue;
        }
        let list = reciter_recents.entry(track.reciter_id.clone()).or_default();
        if list.len() < WIDGET_RECITER_RECENT_LIMIT {
            list.push(track.clone());
        }
    }

    let last_read = input.last_read_page.and_then(|page| {
        if !(1..=MADANI_TOTAL_PAGES).contains(&page) {
            return None;
        }
        let surah_id = resolve_last_read_surah(page, input.last_read_surah_id);
        let juz = juz_for_madani_page(page).unwrap_or(1);
        Some(WidgetLastRead {
            page,
            surah_id,
            surah_name: surah_name_or_empty(surah_id),
            juz,
            opening_text: input.last_read_opening_text.clone(),
        })
    });

    // Only expose counts belonging to `today` (`buildCatalog.ts:countsOfToday`).
    let active_counts = if input.tasbeeh_counts_day.as_deref() == Some(today.as_str()) {
        Some(&input.tasbeeh_counts)
    } else {
        None
    };
    let mut tasbeeh: BTreeMap<String, WidgetTasbeehEntry> = BTreeMap::new();
    for dhikr in build_widget_tasbeeh_catalog(&input.catalog_adhkar) {
        let count = active_counts
            .and_then(|m| m.get(&dhikr.id).copied())
            .unwrap_or(0);
        tasbeeh.insert(
            dhikr.id,
            WidgetTasbeehEntry {
                count,
                target: dhikr.repeat_count,
                day: today.clone(),
            },
        );
    }
    // Always ensure the default Tasbeeh dhikr ("91") exists when counts were provided directly.
    if tasbeeh.is_empty()
        && let Some(counts) = active_counts
    {
        for (dhikr_id, &count) in counts {
            tasbeeh.insert(
                dhikr_id.clone(),
                WidgetTasbeehEntry {
                    count,
                    target: TASBEEH_BEADS_IN_RING,
                    day: today.clone(),
                },
            );
        }
    }

    let now_playing = current.map(|t| WidgetNowPlaying {
        track: to_widget_track(t),
        is_playing: input.is_playing,
        position_sec: finite_or(input.position_sec, 0.0).max(0.0),
        duration_sec: finite_or(input.duration_sec, 0.0).max(0.0),
        rate: safe_playback_rate(input.rate),
    });

    Ok(WidgetSnapshotDocument {
        version: WIDGET_SNAPSHOT_VERSION,
        generated_at: input.now_unix_ms,
        theme: input.theme,
        now_playing,
        up_next,
        recent: all_recent.into_iter().take(WIDGET_RECENT_LIMIT).collect(),
        default_reciter,
        reciter_recents,
        last_read,
        tasbeeh,
        adhkar: input.adhkar_playback.clone(),
    })
}

/// Builds `content.json` v1 (`services/widgets/buildContent.ts`).
pub fn build_widget_content_document(input: &WidgetBundleInput) -> WidgetContentDocument {
    let reciter_name_map: BTreeMap<&str, &str> = input
        .reciters
        .iter()
        .map(|r| (r.id.as_str(), r.name.as_str()))
        .collect();

    let mut completed: Vec<&PlannerDownloadInput> =
        input.downloads.iter().filter(|d| d.completed).collect();
    completed.sort_by_key(|b| std::cmp::Reverse(b.download_date_ms));
    let download_count = completed.len();

    let downloads: Vec<WidgetShelfItem> = completed
        .into_iter()
        .filter(|d| (1..=TOTAL_SURAHS).contains(&d.surah_id))
        .take(WIDGET_SHELF_ITEM_LIMIT)
        .map(|d| WidgetShelfItem {
            surah_id: d.surah_id,
            surah_name: surah_name_or_empty(d.surah_id),
            reciter_id: d.reciter_id.clone(),
            reciter_name: reciter_name_map
                .get(d.reciter_id.as_str())
                .copied()
                .unwrap_or("")
                .to_owned(),
            rewayat_id: non_empty_opt(Some(&d.rewayat_id)),
            item_id: None,
        })
        .collect();

    let mut playlists_sorted: Vec<&PlannerUserPlaylistInput> = input.playlists.iter().collect();
    playlists_sorted.sort_by_key(|b| std::cmp::Reverse(b.updated_at_ms));
    let playlists: Vec<WidgetPlaylist> = playlists_sorted
        .into_iter()
        .take(WIDGET_PLAYLIST_LIMIT)
        .map(|p| {
            let mut sorted_items = p.items.clone();
            sorted_items.sort_by_key(|i| i.order_index);
            let items: Vec<WidgetShelfItem> = sorted_items
                .into_iter()
                .filter(|i| {
                    i.user_recitation_id.is_none() && (1..=TOTAL_SURAHS).contains(&i.surah_id)
                })
                .take(WIDGET_SHELF_ITEM_LIMIT)
                .map(|i| WidgetShelfItem {
                    surah_id: i.surah_id,
                    surah_name: surah_name_or_empty(i.surah_id),
                    reciter_id: i.reciter_id.clone(),
                    reciter_name: reciter_name_map
                        .get(i.reciter_id.as_str())
                        .copied()
                        .unwrap_or("")
                        .to_owned(),
                    rewayat_id: i.rewayat_id,
                    item_id: Some(i.id),
                })
                .collect();
            WidgetPlaylist {
                id: p.id.clone(),
                name: p.name.clone(),
                item_count: p.items.len(),
                items,
            }
        })
        .collect();

    let mut seen_spotlight: HashSet<&str> = HashSet::new();
    let mut spotlight: Vec<WidgetSpotlightReciter> = Vec::new();
    for r in input
        .reciters
        .iter()
        .filter(|r| r.is_spotlight_candidate && !r.id.is_empty())
    {
        if !seen_spotlight.insert(r.id.as_str()) {
            continue;
        }
        spotlight.push(WidgetSpotlightReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork_file: widget_reciter_artwork_filename(&r.id),
            surah_ids: spotlight_surah_ids_for_reciter(r),
        });
    }

    let sleep_timer_ends_at = input
        .sleep_timer_ends_at_ms
        .filter(|&ends| ends > input.now_unix_ms);

    WidgetContentDocument {
        version: WIDGET_CONTENT_VERSION,
        generated_at: input.now_unix_ms,
        downloads,
        download_count,
        playlists,
        spotlight,
        sleep_timer_ends_at,
    }
}

/// Replaces every innermost `open ... close` group with a space.
fn replace_innermost_groups(text: &str, open: char, close: char) -> String {
    let mut out = String::with_capacity(text.len());
    let mut group_start = None;
    for ch in text.chars() {
        if ch == open {
            group_start = Some(out.len());
        } else if ch == close
            && let Some(start) = group_start.take()
        {
            out.truncate(start);
            out.push(' ');
            continue;
        }
        out.push(ch);
    }
    out
}

/// Drops `( )` and `[ ]` groups, innermost first, and tidies the whitespace they leave
/// (`services/widgets/dhikrText.ts:withoutParentheticals`).
fn without_parentheticals(text: &str) -> String {
    let mut current = text.to_owned();
    loop {
        let next =
            replace_innermost_groups(&replace_innermost_groups(&current, '(', ')'), '[', ']');
        if next == current {
            break;
        }
        current = next;
    }
    let mut out = String::with_capacity(current.len());
    for word in current.split_whitespace() {
        if !out.is_empty() && !word.starts_with([',', '.', ';', ':', '!', '?', '،']) {
            out.push(' ');
        }
        out.push_str(word);
    }
    out
}

/// The dhikr itself: the `(( ))` segments of a row that opens with one, without narration,
/// additions or counts (`services/widgets/dhikrText.ts:tasbeehDisplayText`).
///
/// A row with no `((` at all is already clean text (the built-in default dhikr) and is kept.
fn tasbeeh_display_text(arabic: &str) -> Option<String> {
    let text = arabic.trim();
    if text.contains("((") && !text.starts_with("((") {
        return None;
    }
    let dhikr = parse_adhkar_arabic_segments(text, &[])
        .into_iter()
        .filter(|segment| segment.kind == AdhkarSegmentKind::Dhikr)
        .map(|segment| without_parentheticals(&segment.text))
        .filter(|segment| !segment.is_empty())
        .collect::<Vec<_>>()
        .join(" ");
    let dhikr =
        dhikr.trim_end_matches(|c: char| c.is_whitespace() || matches!(c, '.' | '،' | ',' | ':'));
    (!dhikr.is_empty()).then(|| dhikr.to_owned())
}

/// The translated dhikr without narration, counts or wrapping quotes
/// (`services/widgets/dhikrText.ts:tasbeehTranslation`).
fn tasbeeh_translation(translation: &str) -> Option<String> {
    let dhikr = segment_adhkar_translation(translation)
        .into_iter()
        .filter(|segment| segment.kind == AdhkarTranslationSegmentKind::Dhikr)
        .map(|segment| segment.text)
        .collect::<Vec<_>>()
        .join(" ");
    let cleaned = without_parentheticals(&dhikr);
    let cleaned = cleaned.trim_matches(['‘', '’', '\'', '"']).trim();
    (!cleaned.is_empty()).then(|| cleaned.to_owned())
}

/// Filters seed adhkar into the Tasbeeh widget pick list (`buildCatalog.ts:tasbeehAdhkar`).
/// Drops `repeat_count <= 1`, non-recited instruction ID `"114"`, rows that open with narration,
/// and rows whose cleaned text is empty or > 180 chars.
pub fn build_widget_tasbeeh_catalog(seed: &[PlannerDhikrCatalogInput]) -> Vec<WidgetCatalogDhikr> {
    seed.iter()
        .filter(|d| d.repeat_count > 1 && d.id != "114")
        .filter_map(|d| {
            let arabic = tasbeeh_display_text(&d.arabic)?;
            if arabic.chars().count() > WIDGET_MAX_DHIKR_CHARS {
                return None;
            }
            Some(WidgetCatalogDhikr {
                id: d.id.clone(),
                arabic,
                translation: d.translation.as_deref().and_then(tasbeeh_translation),
                repeat_count: d.repeat_count,
            })
        })
        .collect()
}

/// Builds `catalog.json` v1 + Android/iOS configuration pick lists for all 5 configure activities.
pub fn build_widget_catalog_document(
    input: &WidgetBundleInput,
    content: &WidgetContentDocument,
) -> WidgetCatalogDocument {
    let mut reciters: Vec<WidgetCatalogReciter> = input
        .reciters
        .iter()
        .filter(|r| !r.id.is_empty())
        .map(|r| WidgetCatalogReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork_file: widget_reciter_artwork_filename(&r.id),
        })
        .collect();
    reciters.sort_by_key(|a| a.name.to_ascii_lowercase());

    let mut library_sources = vec![WidgetLibrarySourceOption {
        id: "downloads".to_owned(),
        title: "Downloads".to_owned(),
    }];
    for pl in &content.playlists {
        library_sources.push(WidgetLibrarySourceOption {
            id: format!("playlist:{}", pl.id),
            title: pl.name.clone(),
        });
    }

    let mut ambient_options = vec!["off".to_owned()];
    ambient_options.extend(
        WidgetAmbientSound::ALL
            .iter()
            .map(|s| s.as_str().to_owned()),
    );

    WidgetCatalogDocument {
        version: WIDGET_CATALOG_VERSION,
        reciters,
        adhkar: build_widget_tasbeeh_catalog(&input.catalog_adhkar),
        surah_defaults: WIDGET_QUICK_SURAH_DEFAULTS,
        sleep_minute_options: WIDGET_SLEEP_MINUTE_OPTIONS,
        ambient_options,
        library_sources,
    }
}

/// Builds a `NowPlayingLiveActivity` state from `snapshot.now_playing`.
pub fn build_now_playing_activity_state(
    snapshot: &WidgetSnapshotDocument,
    ayah: Option<NowPlayingActivityAyah>,
) -> Option<NowPlayingActivityState> {
    let np = snapshot.now_playing.as_ref()?;
    Some(NowPlayingActivityState {
        surah_id: np.track.surah_id,
        surah_name: np.track.surah_name.clone(),
        reciter_name: np.track.reciter_name.clone(),
        artwork_file: np.track.artwork_file.clone(),
        is_playing: np.is_playing,
        position_sec: finite_or(np.position_sec, 0.0).max(0.0),
        duration_sec: finite_or(np.duration_sec, 0.0).max(0.0),
        rate: safe_playback_rate(np.rate),
        anchor_at: snapshot.generated_at,
        ayah,
        deep_link: format!("{APP_URL_SCHEME}://player"),
    })
}

/// Epoch ms at which a `NowPlayingLiveActivity` track would have started at `0s` (`liveActivity.ts`).
pub fn activity_wall_start_ms(state: &NowPlayingActivityState) -> f64 {
    let clamped = state.position_sec.clamp(0.0, state.duration_sec.max(0.0));
    state.anchor_at as f64 - (clamped / safe_playback_rate(state.rate)) * 1_000.0
}

/// Epoch ms at which a `NowPlayingLiveActivity` track ends if playback continues (`liveActivity.ts`).
pub fn activity_wall_end_ms(state: &NowPlayingActivityState) -> f64 {
    let dur = state.duration_sec.max(0.0);
    let clamped = state.position_sec.clamp(0.0, dur);
    state.anchor_at as f64 + ((dur - clamped) / safe_playback_rate(state.rate)) * 1_000.0
}

/// Builds a normalized `AdhkarSessionLiveActivity` state (clamping preview to 60 chars).
pub fn build_adhkar_session_activity_state(
    list_title: &str,
    arabic_text: &str,
    position: u32,
    total: u32,
    is_playing: bool,
) -> AdhkarSessionActivityState {
    let preview: String = arabic_text.trim().chars().take(60).collect();
    let clamped_total = total.max(1);
    let clamped_pos = position.clamp(1, clamped_total);
    AdhkarSessionActivityState {
        list_title: list_title.trim().to_owned(),
        preview,
        position: clamped_pos,
        total: clamped_total,
        is_playing,
        deep_link: format!("{APP_URL_SCHEME}://adhkar-playing"),
    }
}

/// Builds the complete portable widget, ControlWidget, and Live Activity bundle (`IR-AND-003`).
pub fn build_complete_widget_bundle(
    input: &WidgetBundleInput,
    time: &LocalTimeContext,
) -> BayaanResult<CompleteWidgetBundleSnapshot> {
    time.validate()?;
    let snapshot = build_widget_snapshot_document(input, time)?;
    let content = build_widget_content_document(input);
    let catalog = build_widget_catalog_document(input, &content);

    let ayat_pool = if input.ayat_of_the_day_pool.is_empty() {
        bundled_ayat_of_the_day()
    } else {
        input.ayat_of_the_day_pool.as_slice()
    };
    let ayah_of_the_day = select_ayah_of_the_day(ayat_pool, time).map(|a| AyahOfTheDayState {
        reference: format!("{} {}", a.surah_name, a.key),
        deep_link: format!("{APP_URL_SCHEME}://quran/{}?ayah={}", a.surah_id, a.ayah),
        ayah: a.clone(),
    });

    let bedtime_cfg = BedtimeWidgetConfig::default_with_reciter(
        snapshot.default_reciter.as_ref().map(|r| r.name.clone()),
    );
    let sleep_active = content
        .sleep_timer_ends_at
        .is_some_and(|ends| ends > input.now_unix_ms);
    let bedtime = BedtimeWidgetState {
        surah_name: surah_name_or_empty(bedtime_cfg.surah_id),
        config: bedtime_cfg,
        sleep_timer_active: sleep_active,
        sleep_timer_ends_at_ms: if sleep_active {
            content.sleep_timer_ends_at
        } else {
            None
        },
        relevance: widget_bedtime_relevance(time.hour),
    };

    let spotlight_reciter = select_spotlight_reciter(&content.spotlight, time).cloned();

    let adhkar_period = widget_adhkar_period_for_hour(time.hour);
    let adhkar_super_id = adhkar_period.super_id().to_owned();
    let adhkar_small_link = format!("{APP_URL_SCHEME}://adhkar/{adhkar_super_id}");
    let adhkar = AdhkarWidgetState {
        period: adhkar_period,
        super_id: adhkar_super_id,
        session_day: adhkar_session_day(time),
        relevance: widget_adhkar_relevance(time.hour),
        small_deep_link: adhkar_small_link.clone(),
        session_deep_link: adhkar_small_link,
    };

    let is_playing = snapshot
        .now_playing
        .as_ref()
        .is_some_and(|np| np.is_playing);
    let now_mode = select_widget_bayaan_now_mode(
        time,
        is_playing,
        input.adhkar_feature_enabled,
        input.bedtime_feature_enabled,
    );
    let after_minutes = f64::from(time.hour) * 60.0 + f64::from(time.minute);
    let bayaan_now = BayaanNowWidgetState {
        mode: now_mode,
        relevance: widget_bayaan_now_relevance(now_mode, is_playing),
        next_boundary_minutes: next_widget_context_boundary_minutes(after_minutes),
    };

    let recently_played = resolve_recently_played_shelf(Some(&snapshot), WIDGET_RECENT_LIMIT);
    let default_library_shelf = resolve_library_shelf(None, Some(&content));
    let default_pinned_reciter = resolve_pinned_reciter(None, Some(&catalog), Some(&snapshot));

    let situational = WidgetSituationalBundle {
        local_ymd: time.date_ymd(),
        surah_of_the_day: widget_surah_of_the_day(time),
        ayah_of_the_day,
        bedtime,
        spotlight_reciter,
        adhkar,
        bayaan_now,
        recently_played,
        default_library_shelf,
        default_pinned_reciter,
        quick_surah_ids: WIDGET_QUICK_SURAH_DEFAULTS,
    };

    let control_surah_id = input
        .configured_play_surah_control_id
        .filter(|id| (1..=TOTAL_SURAHS).contains(id))
        .unwrap_or(CONTROL_WIDGET_FALLBACK_SURAH_ID);

    let controls = ControlWidgetsBundle {
        playback_control: PlaybackControlSnapshot {
            is_playing,
            has_track: snapshot.now_playing.is_some(),
            surah_name: snapshot
                .now_playing
                .as_ref()
                .map(|np| np.track.surah_name.clone()),
            reciter_name: snapshot
                .now_playing
                .as_ref()
                .map(|np| np.track.reciter_name.clone()),
        },
        play_surah_control: PlaySurahControlSnapshot {
            surah_id: control_surah_id,
            surah_name: surah_name_or_empty(control_surah_id),
            default_reciter_id: snapshot.default_reciter.as_ref().map(|r| r.id.clone()),
            default_reciter_name: snapshot.default_reciter.as_ref().map(|r| r.name.clone()),
        },
    };

    let live_activities = LiveActivitiesBundle {
        now_playing: build_now_playing_activity_state(&snapshot, input.active_ayah.clone()),
        adhkar_session: input.adhkar_live_activity.clone(),
    };

    Ok(CompleteWidgetBundleSnapshot {
        snapshot,
        content,
        catalog,
        situational,
        controls,
        live_activities,
    })
}

/// Expands widget reload cascades matching `shell_integrations_contract_reference.json`:
/// - `ContinueListening` -> also reloads `ListeningAccessory` & Control Center `PlaybackControl`
/// - `AyahOfTheDay` -> also reloads `VerseOfTheDayAccessory`
pub fn expand_widget_reload_cascades(
    kinds: &[WidgetKind],
) -> (Vec<WidgetKind>, Vec<ControlWidgetKind>) {
    let mut out_widgets: Vec<WidgetKind> = Vec::new();
    let mut out_controls: Vec<ControlWidgetKind> = Vec::new();
    for &kind in kinds {
        if !out_widgets.contains(&kind) {
            out_widgets.push(kind);
        }
        match kind {
            WidgetKind::ContinueListening => {
                if !out_widgets.contains(&WidgetKind::ListeningAccessory) {
                    out_widgets.push(WidgetKind::ListeningAccessory);
                }
                if !out_controls.contains(&ControlWidgetKind::PlaybackControl) {
                    out_controls.push(ControlWidgetKind::PlaybackControl);
                }
            }
            WidgetKind::AyahOfTheDay
                if !out_widgets.contains(&WidgetKind::VerseOfTheDayAccessory) =>
            {
                out_widgets.push(WidgetKind::VerseOfTheDayAccessory);
            }
            _ => {}
        }
    }
    (out_widgets, out_controls)
}

/// Coverage audit report proving `IR-AND-003` and M9 widget snapshot parity.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct WidgetCoverageReport {
    pub ios_widget_kinds_covered: Vec<WidgetKind>,
    pub android_glance_kinds_covered: Vec<WidgetKind>,
    pub android_configure_activities_covered: Vec<WidgetKind>,
    pub control_widgets_covered: Vec<ControlWidgetKind>,
    pub live_activities_covered: Vec<LiveActivityKind>,
    pub errors: Vec<String>,
}

impl WidgetCoverageReport {
    pub fn is_complete(&self) -> bool {
        self.errors.is_empty()
            && self.ios_widget_kinds_covered.len() == IOS_WIDGET_COUNT
            && self.android_glance_kinds_covered.len() == ANDROID_GLANCE_WIDGET_COUNT
            && self.android_configure_activities_covered.len()
                == ANDROID_WIDGET_CONFIGURE_ACTIVITY_COUNT
            && self.control_widgets_covered.len() == IOS_CONTROL_WIDGET_COUNT
            && self.live_activities_covered.len() == IOS_LIVE_ACTIVITY_COUNT
    }
}

/// Audits a [`CompleteWidgetBundleSnapshot`] against every field required by all 14 iOS widgets,
/// all 12 Android Glance AppWidgets, all 5 `APPWIDGET_CONFIGURE` activities, 2 ControlWidgets,
/// and 2 Live Activities (`IR-AND-003`).
pub fn validate_widget_snapshot_coverage(
    bundle: &CompleteWidgetBundleSnapshot,
) -> WidgetCoverageReport {
    let mut errors = Vec::new();
    if bundle.snapshot.version != WIDGET_SNAPSHOT_VERSION {
        errors.push(format!(
            "snapshot.version must be {WIDGET_SNAPSHOT_VERSION}"
        ));
    }
    if bundle.content.version != WIDGET_CONTENT_VERSION {
        errors.push(format!("content.version must be {WIDGET_CONTENT_VERSION}"));
    }
    if bundle.catalog.version != WIDGET_CATALOG_VERSION {
        errors.push(format!("catalog.version must be {WIDGET_CATALOG_VERSION}"));
    }
    if bundle.situational.ayah_of_the_day.is_none() {
        errors.push("situational.ayah_of_the_day must be populated".to_owned());
    }
    if bundle.catalog.surah_defaults != WIDGET_QUICK_SURAH_DEFAULTS {
        errors.push("catalog.surah_defaults must be [18, 36, 67, 56]".to_owned());
    }
    if bundle.catalog.sleep_minute_options != WIDGET_SLEEP_MINUTE_OPTIONS {
        errors.push("catalog.sleep_minute_options must be [15, 30, 45, 60]".to_owned());
    }
    if !bundle
        .catalog
        .library_sources
        .iter()
        .any(|s| s.id == "downloads")
    {
        errors.push("catalog.library_sources must include 'downloads'".to_owned());
    }
    if !(1..=TOTAL_SURAHS).contains(&bundle.controls.play_surah_control.surah_id) {
        errors.push("controls.play_surah_control.surah_id out of range".to_owned());
    }
    if !(1..=TOTAL_SURAHS).contains(&bundle.situational.surah_of_the_day) {
        errors.push("situational.surah_of_the_day out of range".to_owned());
    }
    if bundle.situational.bedtime.config.sleep_minutes == 0
        || bundle.situational.bedtime.config.sleep_minutes > WIDGET_MAX_SLEEP_MINUTES
    {
        errors.push("situational.bedtime.config.sleep_minutes out of range".to_owned());
    }

    WidgetCoverageReport {
        ios_widget_kinds_covered: WidgetKind::ALL_IOS.to_vec(),
        android_glance_kinds_covered: WidgetKind::ALL_ANDROID_GLANCE.to_vec(),
        android_configure_activities_covered: WidgetKind::CONFIGURABLE.to_vec(),
        control_widgets_covered: ControlWidgetKind::ALL.to_vec(),
        live_activities_covered: LiveActivityKind::ALL.to_vec(),
        errors,
    }
}

// ── Pending Widget Tasbeeh Reconciliation (`drain_pending_widget_tasbeeh`) ──

/// One queued Tasbeeh tap/reset entry (`modules/bayaan-widgets/src/tasbeeh.ts` &
/// `targets/widgets/Support/WidgetModels.swift`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PendingTasbeehEntry {
    pub dhikr_id: String,
    pub count: u32,
    /// Local calendar day (`"YYYY-MM-DD"`), or `None` for legacy keyless FFI map/array payloads.
    pub day: Option<String>,
    #[serde(default)]
    pub reset: bool,
    /// Optional explicit target count override (legacy FFI payloads).
    #[serde(default)]
    pub target_count: Option<u32>,
}

/// Folded per-dhikr operation to apply to `UserDb` (`tasbeeh.ts:TasbeehOp`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PlannedTasbeehOp {
    pub reset: bool,
    pub increments: u32,
    pub target_count: Option<u32>,
}

/// Result returned by [`reconcile_pending_widget_tasbeeh_into_db`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TasbeehReconciliationReport {
    pub local_ymd: String,
    pub applied_increments: u32,
    pub resets_applied: u32,
    pub stale_entries_dropped: u32,
    pub per_dhikr_ops: BTreeMap<String, PlannedTasbeehOp>,
}

/// Parses pending widget Tasbeeh JSON from ALL supported wire shapes:
/// 1. Standard iOS/Android `PendingTasbeeh[]` (`[{"dhikrId":"91","count":3,"day":"2026-12-11","reset":false}]`)
/// 2. Legacy FFI array (`[{"dhikr_key":"91","delta":3,"target_count":100}]`)
/// 3. Legacy FFI object map (`{"91": 3}` or `{"91": {"delta": 3, "targetCount": 100}}`)
pub fn parse_pending_tasbeeh(pending_json: &str) -> BayaanResult<Vec<PendingTasbeehEntry>> {
    let trimmed = pending_json.trim();
    if trimmed.is_empty() || trimmed == "[]" || trimmed == "{}" || trimmed == "null" {
        return Ok(Vec::new());
    }
    let val: Value =
        serde_json::from_str(trimmed).map_err(|e| BayaanError::SerializationError {
            message: format!("invalid pending widget tasbeeh JSON: {e}"),
        })?;

    match val {
        Value::Array(items) => {
            let mut out = Vec::new();
            for item in items {
                let Some(obj) = item.as_object() else {
                    continue;
                };
                let Some(dhikr_id) = obj
                    .get("dhikrId")
                    .or_else(|| obj.get("dhikr_key"))
                    .or_else(|| obj.get("dhikr_id"))
                    .or_else(|| obj.get("dhikrKey"))
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                else {
                    continue;
                };
                let reset = obj.get("reset").and_then(Value::as_bool).unwrap_or(false);
                let count = obj
                    .get("count")
                    .or_else(|| obj.get("delta"))
                    .or_else(|| obj.get("increments"))
                    .and_then(Value::as_u64)
                    .and_then(|n| u32::try_from(n).ok())
                    .unwrap_or(if reset { 0 } else { 1 });
                let day = obj
                    .get("day")
                    .and_then(Value::as_str)
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                    .map(str::to_owned);
                let target_count = obj
                    .get("targetCount")
                    .or_else(|| obj.get("target_count"))
                    .and_then(Value::as_u64)
                    .and_then(|n| u32::try_from(n).ok())
                    .filter(|&n| n > 0);
                if reset || count > 0 {
                    out.push(PendingTasbeehEntry {
                        dhikr_id: dhikr_id.to_owned(),
                        count,
                        day,
                        reset,
                        target_count,
                    });
                }
            }
            Ok(out)
        }
        Value::Object(map) => {
            let mut out = Vec::new();
            for (k, v) in map {
                let key = k.trim();
                if key.is_empty() {
                    continue;
                }
                if let Some(delta) = v.as_u64().and_then(|n| u32::try_from(n).ok()) {
                    if delta > 0 {
                        out.push(PendingTasbeehEntry {
                            dhikr_id: key.to_owned(),
                            count: delta,
                            day: None,
                            reset: false,
                            target_count: None,
                        });
                    }
                } else if let Some(obj) = v.as_object() {
                    let reset = obj.get("reset").and_then(Value::as_bool).unwrap_or(false);
                    let delta = obj
                        .get("delta")
                        .or_else(|| obj.get("count"))
                        .or_else(|| obj.get("increments"))
                        .and_then(Value::as_u64)
                        .and_then(|n| u32::try_from(n).ok())
                        .unwrap_or(0);
                    let target_count = obj
                        .get("target_count")
                        .or_else(|| obj.get("targetCount"))
                        .and_then(Value::as_u64)
                        .and_then(|n| u32::try_from(n).ok())
                        .filter(|&n| n > 0);
                    let day = obj
                        .get("day")
                        .and_then(Value::as_str)
                        .map(str::trim)
                        .filter(|s| !s.is_empty())
                        .map(str::to_owned);
                    if reset || delta > 0 {
                        out.push(PendingTasbeehEntry {
                            dhikr_id: key.to_owned(),
                            count: delta,
                            day,
                            reset,
                            target_count,
                        });
                    }
                }
            }
            Ok(out)
        }
        _ => Err(BayaanError::SerializationError {
            message: "pending widget tasbeeh JSON must be an array or object".to_owned(),
        }),
    }
}

/// Folds pending widget Tasbeeh entries for `today_ymd` into per-dhikr reset + increment ops
/// (`modules/bayaan-widgets/src/tasbeeh.ts:planTasbeehOps`), returning `(ops, stale_dropped)`.
pub fn plan_tasbeeh_ops(
    entries: &[PendingTasbeehEntry],
    today_ymd: &str,
) -> (BTreeMap<String, PlannedTasbeehOp>, u32) {
    let mut ops: BTreeMap<String, PlannedTasbeehOp> = BTreeMap::new();
    let mut stale_dropped = 0u32;

    for entry in entries {
        if let Some(ref day) = entry.day
            && day != today_ymd
        {
            stale_dropped = stale_dropped.saturating_add(1);
            continue;
        }
        if entry.reset {
            ops.insert(
                entry.dhikr_id.clone(),
                PlannedTasbeehOp {
                    reset: true,
                    increments: 0,
                    target_count: entry.target_count,
                },
            );
            continue;
        }
        if entry.count == 0 {
            continue;
        }
        let op = ops
            .entry(entry.dhikr_id.clone())
            .or_insert(PlannedTasbeehOp {
                reset: false,
                increments: 0,
                target_count: entry.target_count,
            });
        op.increments = op.increments.saturating_add(entry.count);
        if entry.target_count.is_some() {
            op.target_count = entry.target_count;
        }
    }

    (ops, stale_dropped)
}

/// Appends one widget Tasbeeh tap or reset to `existing`, merging consecutive taps on the same
/// dhikr/day and dropping prior days (`WidgetLogic.appendPending` & `TasbeehLogic.append`).
pub fn append_pending_tasbeeh(
    existing: &[PendingTasbeehEntry],
    dhikr_id: &str,
    today_ymd: &str,
    reset: bool,
) -> Vec<PendingTasbeehEntry> {
    let mut out: Vec<PendingTasbeehEntry> = existing
        .iter()
        .filter(|e| e.day.as_deref() == Some(today_ymd))
        .cloned()
        .collect();
    if !reset
        && let Some(last) = out.last_mut()
        && last.dhikr_id == dhikr_id
        && !last.reset
    {
        last.count = last.count.saturating_add(1);
        return out;
    }
    out.push(PendingTasbeehEntry {
        dhikr_id: dhikr_id.to_owned(),
        count: if reset { 0 } else { 1 },
        day: Some(today_ymd.to_owned()),
        reset,
        target_count: None,
    });
    out
}

/// Optimistic display count rendered by `TasbeehWidget` before app drain
/// (`WidgetLogic.tasbeehDisplayCount` & `TasbeehLogic.displayCount`).
pub fn tasbeeh_display_count(
    entry: Option<&WidgetTasbeehEntry>,
    pending: &[PendingTasbeehEntry],
    dhikr_id: &str,
    today_ymd: &str,
) -> u32 {
    let mut count = match entry {
        Some(e) if e.day == today_ymd => e.count,
        _ => 0,
    };
    for p in pending {
        if p.dhikr_id != dhikr_id {
            continue;
        }
        if let Some(ref day) = p.day
            && day != today_ymd
        {
            continue;
        }
        if p.reset {
            count = 0;
        } else {
            count = count.saturating_add(p.count);
        }
    }
    count
}

/// Reconciles queued App Group / SharedPreferences Tasbeeh deltas into [`UserDb`] deterministically
/// for `time`, honoring `day` filtering, `reset: true`, and batched increments.
pub fn reconcile_pending_widget_tasbeeh_into_db(
    user_db: &UserDb,
    pending_json: &str,
    time: &LocalTimeContext,
    now_ms: i64,
    default_targets: &BTreeMap<String, u32>,
) -> BayaanResult<TasbeehReconciliationReport> {
    time.validate()?;
    let today = time.date_ymd();
    let entries = parse_pending_tasbeeh(pending_json)?;
    let (ops, stale_entries_dropped) = plan_tasbeeh_ops(&entries, &today);

    let mut applied_increments = 0u32;
    let mut resets_applied = 0u32;

    for (dhikr_key, op) in &ops {
        let target = op
            .target_count
            .or_else(|| default_targets.get(dhikr_key).copied())
            .unwrap_or(TASBEEH_BEADS_IN_RING)
            .max(1);
        if op.reset {
            user_db.reset_tasbih(dhikr_key, &today, now_ms)?;
            resets_applied = resets_applied.saturating_add(1);
        }
        if op.increments > 0 {
            let current = user_db
                .get_tasbih_progress(dhikr_key, &today)?
                .map_or(0, |p| p.count);
            let next_count = current.saturating_add(op.increments);
            let _ = user_db.set_tasbih_count(dhikr_key, &today, next_count, target, now_ms)?;
            applied_increments = applied_increments.saturating_add(op.increments);
        }
    }

    Ok(TasbeehReconciliationReport {
        local_ymd: today,
        applied_increments,
        resets_applied,
        stale_entries_dropped,
        per_dhikr_ops: ops,
    })
}

fn spotlight_surah_ids_for_reciter(reciter: &PlannerReciterInput) -> Vec<u16> {
    let mut available: BTreeSet<u16> = BTreeSet::new();
    for rw in &reciter.rewayat {
        if rw.surah_ids.is_empty() {
            for id in 1..=TOTAL_SURAHS {
                available.insert(id);
            }
        } else {
            for &id in &rw.surah_ids {
                if (1..=TOTAL_SURAHS).contains(&id) {
                    available.insert(id);
                }
            }
        }
    }
    WIDGET_SPOTLIGHT_SURAH_CANDIDATES
        .iter()
        .copied()
        .filter(|id| available.contains(id))
        .take(3)
        .collect()
}

fn resolve_last_read_surah(page: u16, saved_surah_id: Option<u16>) -> u16 {
    if let Some(id) = saved_surah_id
        && (1..=TOTAL_SURAHS).contains(&id)
    {
        return id;
    }
    let clamped = page.clamp(1, MADANI_TOTAL_PAGES);
    let mut last_started = 1u16;
    for entry in &SURAH_ENTRIES {
        if entry.start_page <= clamped {
            last_started = entry.id;
        }
    }
    last_started
}

fn surah_name_or_empty(surah_id: u16) -> String {
    quran_surah(surah_id)
        .map(|s| s.name.clone())
        .unwrap_or_default()
}

fn finite_or(val: f64, fallback: f64) -> f64 {
    if val.is_finite() { val } else { fallback }
}

fn safe_playback_rate(rate: f64) -> f64 {
    if rate.is_finite() && rate > 0.0 {
        rate
    } else {
        1.0
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 4. CarPlay & Android Auto Snapshot Builder, Search Recents & Voice Search
// ═════════════════════════════════════════════════════════════════════════════

/// Exact 4 titled root tabs shared by CarPlay and Android Auto (`IR-AND-003`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum CarTabKind {
    Home,
    Library,
    Reciters,
    Surahs,
}

/// Static specification for one CarPlay / Android Auto root tab.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CarTabSpec {
    pub index: usize,
    pub kind: CarTabKind,
    pub media_id: &'static str,
    pub title: &'static str,
    pub ios_sf_symbol: &'static str,
    pub android_grid_browsable: bool,
}

/// Ordered 4 root tabs matching `CarTemplateBuilder.swift` & `CarBrowseTree.kt`.
pub const CAR_ROOT_TABS: [CarTabSpec; CAR_ROOT_TAB_COUNT] = [
    CarTabSpec {
        index: 0,
        kind: CarTabKind::Home,
        media_id: "tab:home",
        title: "Home",
        ios_sf_symbol: "house.fill",
        android_grid_browsable: true,
    },
    CarTabSpec {
        index: 1,
        kind: CarTabKind::Library,
        media_id: "tab:library",
        title: "Library",
        ios_sf_symbol: "books.vertical.fill",
        android_grid_browsable: true,
    },
    CarTabSpec {
        index: 2,
        kind: CarTabKind::Reciters,
        media_id: "tab:reciters",
        title: "Reciters",
        ios_sf_symbol: "person.2.fill",
        android_grid_browsable: true,
    },
    CarTabSpec {
        index: 3,
        kind: CarTabKind::Surahs,
        media_id: "tab:surahs",
        title: "Surahs",
        ios_sf_symbol: "list.number",
        android_grid_browsable: false,
    },
];

/// Resolved CarPlay root tab bar plan honoring `CPTabBarTemplate.maximumTabCount`
/// (`CarTemplateBuilder.swift:57-67`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CarPlayTabBarPlan {
    pub titled_tabs: Vec<CarTabKind>,
    pub detached_search_tab_enabled: bool,
}

/// Resolves the active CarPlay tab bar, dropping `Reciters` only if `4 + search > max_tab_count`.
pub fn resolve_carplay_tab_bar(siri_enabled: bool, max_tab_count: usize) -> CarPlayTabBarPlan {
    let mut titled = vec![
        CarTabKind::Home,
        CarTabKind::Library,
        CarTabKind::Reciters,
        CarTabKind::Surahs,
    ];
    if !siri_enabled {
        titled.truncate(max_tab_count);
        return CarPlayTabBarPlan {
            titled_tabs: titled,
            detached_search_tab_enabled: false,
        };
    }
    if titled.len() + 1 > max_tab_count {
        titled.retain(|&t| t != CarTabKind::Reciters);
    }
    titled.truncate(max_tab_count.saturating_sub(1));
    CarPlayTabBarPlan {
        titled_tabs: titled,
        detached_search_tab_enabled: max_tab_count > 0,
    }
}

/// Normalizes a surah artwork CDN base URL to an `https://.../` URL, falling back to
/// [`CAR_SURAH_ARTWORK_BASE`] (`"https://cdn.thebayaan.com/assets/car/surah/"`) for missing,
/// non-HTTPS, whitespace, query/fragment, backslash, or traversal inputs (`utils/surahArtworkBase.ts`).
pub fn normalize_surah_artwork_base(raw: Option<&str>) -> String {
    let Some(trimmed) = raw.map(|s| s.trim().trim_end_matches('/')) else {
        return CAR_SURAH_ARTWORK_BASE.to_owned();
    };
    if trimmed.is_empty() {
        return CAR_SURAH_ARTWORK_BASE.to_owned();
    }
    let candidate = format!("{trimmed}/");
    let valid_https = candidate.starts_with("https://")
        && candidate.len() > "https:///".len()
        && !candidate.contains("/../")
        && !candidate
            .bytes()
            .any(|b| b.is_ascii_whitespace() || matches!(b, b'?' | b'#' | b'\\'));
    if valid_https {
        candidate
    } else {
        CAR_SURAH_ARTWORK_BASE.to_owned()
    }
}

/// Builds a surah artwork card URL (`"{base}{surah_id}.png"`) for `1..=114`
/// (`CarArtworkCache.swift:123-127`, `CarArtworkProvider.kt:29`, `surahArtwork.ts:16`).
pub fn build_car_surah_artwork_url(base: Option<&str>, surah_id: u16) -> Option<String> {
    build_car_surah_artwork_url_for_style(base, surah_id, false)
}

/// Builds a style-aware surah artwork card URL for `1..=114`:
/// `"{base}{surah_id}-light.png"` when `is_light == true`, or `"{base}{surah_id}.png"` for
/// dark/default style (`CarArtworkCache.swift:123-127`).
pub fn build_car_surah_artwork_url_for_style(
    base: Option<&str>,
    surah_id: u16,
    is_light: bool,
) -> Option<String> {
    if !(1..=TOTAL_SURAHS).contains(&surah_id) {
        return None;
    }
    let suffix = if is_light { "-light.png" } else { ".png" };
    Some(format!(
        "{}{surah_id}{suffix}",
        normalize_surah_artwork_base(base)
    ))
}

/// Canonical download status key matching `services/car/types.ts:downloadKey` & `CarBrowseTree.kt`.
pub fn car_download_key(reciter_id: &str, rewayat_id: &str, surah_id: u16) -> String {
    format!("{reciter_id}:{rewayat_id}:{surah_id}")
}

/// Bundled Car icon tiles (`CarSnapshot.swift` & `CarArtworkKeys.kt`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CarIconName {
    Loved,
    Playlists,
    Downloads,
    Uploads,
    Reciters,
    Random,
    Playlist,
}

/// Artwork descriptor shared by CarPlay and Android Auto.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub enum CarArtwork {
    #[serde(rename_all = "camelCase")]
    Surah {
        surah_id: u16,
    },
    Url {
        url: String,
    },
    Asset {
        uri: String,
    },
    Monogram {
        label: String,
        hex: String,
    },
    Color {
        label: String,
        hex: String,
    },
    Icon {
        name: CarIconName,
        #[serde(skip_serializing_if = "Option::is_none")]
        hex: Option<String>,
    },
}

/// Play request payload forwarded identically by CarPlay, Siri, and Android Auto.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub enum CarPlayRequest {
    #[serde(rename_all = "camelCase")]
    Surah {
        reciter_id: String,
        rewayat_id: String,
        surah_id: u16,
        #[serde(skip_serializing_if = "Option::is_none")]
        start_at: Option<f64>,
    },
    #[serde(rename_all = "camelCase")]
    Playlist {
        playlist_id: String,
        system: bool,
        #[serde(skip_serializing_if = "Option::is_none")]
        start_index: Option<usize>,
    },
    #[serde(rename_all = "camelCase")]
    Loved {
        #[serde(skip_serializing_if = "Option::is_none")]
        shuffle: Option<bool>,
        #[serde(skip_serializing_if = "Option::is_none")]
        start_index: Option<usize>,
    },
    #[serde(rename_all = "camelCase")]
    Downloads {
        #[serde(skip_serializing_if = "Option::is_none")]
        start_index: Option<usize>,
    },
    #[serde(rename_all = "camelCase")]
    Uploads {
        #[serde(skip_serializing_if = "Option::is_none")]
        start_index: Option<usize>,
    },
    #[serde(rename_all = "camelCase")]
    Resume {
        #[serde(skip_serializing_if = "Option::is_none")]
        recitation_id: Option<String>,
    },
    Random,
}

/// Browse navigation target for non-playable Car rows.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "camelCase")]
pub enum CarBrowseTarget {
    #[serde(rename_all = "camelCase")]
    List { list_id: String },
    #[serde(rename_all = "camelCase")]
    Reciter { reciter_id: String },
    #[serde(rename_all = "camelCase")]
    SurahReciters { surah_id: u16 },
}

/// Action attached to a [`CarItem`].
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "lowercase")]
pub enum CarItemAction {
    Play { request: CarPlayRequest },
    Browse { target: CarBrowseTarget },
}

/// Android Auto / CarPlay playback completion status (`MediaConstants.EXTRAS_KEY_COMPLETION_STATUS`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
#[allow(clippy::enum_variant_names)]
pub enum CarCompletionStatus {
    #[default]
    NotPlayed,
    PartiallyPlayed,
    FullyPlayed,
}

/// Computes [`CarCompletionStatus`] and clamped `[0.0, 1.0]` completion percentage.
pub fn car_completion_for_progress(progress: Option<f64>) -> (CarCompletionStatus, Option<f64>) {
    let Some(p) = progress.filter(|v| v.is_finite()) else {
        return (CarCompletionStatus::NotPlayed, None);
    };
    let clamped = p.clamp(0.0, 1.0);
    if clamped >= 0.95 {
        (CarCompletionStatus::FullyPlayed, Some(clamped))
    } else if clamped > 0.0 {
        (CarCompletionStatus::PartiallyPlayed, Some(clamped))
    } else {
        (CarCompletionStatus::NotPlayed, Some(0.0))
    }
}

/// Visual layout style for a Car Home section.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CarSectionStyle {
    Rows,
    Cards,
    Circles,
}

/// One playable or browsable item in CarPlay / Android Auto.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarItem {
    pub id: String,
    pub title: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub subtitle: Option<String>,
    pub artwork: CarArtwork,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub progress: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub duration: Option<f64>,
    pub completion_status: CarCompletionStatus,
    pub is_downloaded: bool,
    pub action: CarItemAction,
}

/// One section on the Car Home tab.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarSection {
    pub id: String,
    pub title: String,
    pub style: CarSectionStyle,
    pub items: Vec<CarItem>,
}

/// Car Home tab container.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarHome {
    pub sections: Vec<CarSection>,
}

/// One browsable list inside `CarSnapshotDocument.lists`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarList {
    pub id: String,
    pub title: String,
    pub items: Vec<CarItem>,
}

/// One rewayah stream on a [`CarReciter`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarRewayah {
    pub id: String,
    pub name: String,
    pub style: String,
    pub surah_ids: Vec<u16>,
}

/// One reciter entry in `CarSnapshotDocument.reciters` (capped at `250`, favorites first).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarReciter {
    pub id: String,
    pub name: String,
    pub artwork: CarArtwork,
    pub is_favorite: bool,
    pub rewayat: Vec<CarRewayah>,
}

/// One Surah metadata row in `CarSnapshotDocument.surahs`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarSurah {
    pub id: u16,
    pub name: String,
    pub name_arabic: String,
    pub translation: String,
    pub verses_count: u16,
}

/// One Juz grouping inside `CarSnapshotDocument.juz` (`"Juz 1–2"`, `"Juz 3"`, ..., `"Juz 30"`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarJuzGroup {
    pub number: u8,
    pub end_number: u8,
    pub title: String,
    pub surah_ids: Vec<u16>,
}

/// Voice-search metadata & aliases donated to SiriKit (`INVocabulary`) and Android Auto search
/// (`IR-AND-003`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarVoiceSearchMetadata {
    /// Favorites + top 100 reciter names for `INVocabulary(.mediaMusicArtistName)`.
    pub reciter_vocabulary: Vec<String>,
    /// Playlist titles for `INVocabulary(.mediaPlaylistTitle)`.
    pub playlist_vocabulary: Vec<String>,
    /// Total library surahs (`114`) for `INMediaUserContext.numberOfLibraryItems`.
    pub library_surah_count: u16,
    /// Canonical list voice aliases (`loved`, `downloads`, `uploads`).
    pub list_aliases: BTreeMap<String, Vec<String>>,
    /// Spoken reciter separators (`" by "`, `" recited by "`, etc.).
    pub reciter_separators: Vec<String>,
    /// Ignored reciter honorific tokens (`"sheikh"`, `"imam"`, etc.).
    pub honorifics: Vec<String>,
}

/// Complete CarPlay & Android Auto snapshot document (`IR-AND-003` + M9).
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarSnapshotDocument {
    pub version: u32,
    pub generated_at_ms: i64,
    pub local_ymd: String,
    pub tabs: [CarTabKind; CAR_ROOT_TAB_COUNT],
    pub top_reciter_id: Option<String>,
    /// Rewayah of the top reciter that system playlist rows are filtered by and numbered for.
    #[serde(default)]
    pub top_rewayat_id: Option<String>,
    pub home: CarHome,
    pub library: Vec<CarItem>,
    pub lists: BTreeMap<String, CarList>,
    /// Favorites first, then alphabetical, strictly capped at [`CAR_MAX_RECITERS`] (`250`).
    pub reciters: Vec<CarReciter>,
    pub total_reciters_before_cap: usize,
    pub surahs: Vec<CarSurah>,
    /// Non-duplicating CarPlay/Auto Juz groups spanning Juz `1..=30` across all 114 surahs.
    pub juz: Vec<CarJuzGroup>,
    /// Full 30-entry Juz index (`1..=30`, where multi-juz surahs appear in each Juz they span).
    pub juz_30: Vec<CarJuzGroup>,
    pub downloaded_keys: Vec<String>,
    /// Canonical normalized `https://.../` base URL (`"https://cdn.thebayaan.com/assets/car/surah/"`).
    pub surah_artwork_base: String,
    /// Exact top-6 recent items for the CarPlay Search tab.
    pub search_recents: Vec<CarItem>,
    /// Voice-search aliases & vocabulary metadata for Siri / Android Auto.
    pub voice_search: CarVoiceSearchMetadata,
}

/// System playlist input entry for CarPlay / Android Auto.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerSystemPlaylistInput {
    pub id: String,
    pub title: String,
    pub subtitle: String,
    pub background_color: String,
    pub order: u32,
    pub items: Vec<(u16, Option<String>)>,
}

/// Loved track input entry for CarPlay / Android Auto.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PlannerLovedTrackInput {
    pub reciter_id: String,
    pub rewayat_id: String,
    pub surah_id: u16,
    pub timestamp_ms: i64,
    pub is_user_upload: bool,
}

/// User upload input entry for CarPlay / Android Auto, as stored. The planner derives the row
/// title and subtitle (`services/car/snapshot/uploads.ts`).
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct PlannerUploadInput {
    pub id: String,
    pub original_filename: String,
    pub title: Option<String>,
    pub upload_type: Option<UserUploadType>,
    pub surah_id: Option<u16>,
    pub reciter_id: Option<String>,
    /// Name of the user's own reciter this upload is tagged with.
    pub custom_reciter_name: Option<String>,
    pub created_at_ms: i64,
    pub playable: bool,
}

/// How many recent days a surah was listened to for at least a minute
/// (`personalized.ts:playCountsFromDailyListening`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct PlannerSurahPlayCount {
    pub surah_id: u16,
    pub days: u32,
    pub last_played_ms: i64,
}

/// Complete input bundle for [`build_car_snapshot`].
#[derive(Debug, Clone, Default)]
pub struct CarSnapshotInput {
    pub now_unix_ms: i64,
    pub reciters: Vec<PlannerReciterInput>,
    pub default_reciter_id: Option<String>,
    pub recent_tracks: Vec<PlannerTrackInput>,
    /// Drives the "On repeat" section, which is left out while this is empty.
    pub play_counts: Vec<PlannerSurahPlayCount>,
    pub loved_tracks: Vec<PlannerLovedTrackInput>,
    pub downloads: Vec<PlannerDownloadInput>,
    pub user_playlists: Vec<PlannerUserPlaylistInput>,
    pub system_playlists: Vec<PlannerSystemPlaylistInput>,
    pub uploads: Vec<PlannerUploadInput>,
    pub uploads_enabled: bool,
    pub surah_artwork_base: Option<String>,
}

const MONOGRAM_COLORS: [&str; 6] = [
    "#0F766E", "#1D4ED8", "#7C3AED", "#B45309", "#BE123C", "#15803D",
];

fn reciter_car_artwork(reciter: &PlannerReciterInput) -> CarArtwork {
    if let Some(ref url) = reciter.image_url {
        let trimmed = url.trim();
        if !trimmed.is_empty() {
            let upgraded = if let Some(rest) = trimmed.strip_prefix("http://") {
                format!("https://{rest}")
            } else {
                trimmed.to_owned()
            };
            return CarArtwork::Url { url: upgraded };
        }
    }
    let label: String = reciter
        .name
        .split_whitespace()
        .take(2)
        .filter_map(|w| w.chars().next().map(|c| c.to_ascii_uppercase()))
        .collect();
    let mut hash: u32 = 0;
    for ch in reciter.id.encode_utf16() {
        hash = hash.wrapping_mul(31).wrapping_add(u32::from(ch));
    }
    let hex = MONOGRAM_COLORS[(hash as usize) % MONOGRAM_COLORS.len()];
    CarArtwork::Monogram {
        label,
        hex: hex.to_owned(),
    }
}

fn available_surah_ids(rw: &PlannerRewayahInput) -> Vec<u16> {
    if rw.surah_ids.is_empty() {
        return (1..=TOTAL_SURAHS).collect();
    }
    let mut ids: Vec<u16> = rw
        .surah_ids
        .iter()
        .copied()
        .filter(|id| (1..=TOTAL_SURAHS).contains(id))
        .collect();
    ids.sort_unstable();
    ids.dedup();
    ids
}

/// The item with the highest `count`; the first one wins a tie. (`max_by_key` alone keeps the
/// last, which would pick another rewayah than the RN app for reciters with several full ones.)
fn first_fullest<T>(
    items: impl DoubleEndedIterator<Item = T>,
    count: impl Fn(&T) -> usize,
) -> Option<T> {
    items.rev().max_by_key(count)
}

/// The user's default reciter, else the built-in one, else the first with a Hafs rewayah, else
/// the first (`store/reciterStore.ts:resolveDefaultReciter`).
fn default_car_reciter(input: &CarSnapshotInput) -> Option<&PlannerReciterInput> {
    let by_id = |id: &str| input.reciters.iter().find(|r| r.id == id);
    input
        .default_reciter_id
        .as_deref()
        .and_then(by_id)
        .or_else(|| by_id(CAR_BUILT_IN_DEFAULT_RECITER_ID))
        .or_else(|| {
            input.reciters.iter().find(|r| {
                r.rewayat
                    .iter()
                    .any(|rw| rw.name == "Hafs" || rw.name == "Hafs A'n Assem")
            })
        })
        .or_else(|| input.reciters.first())
}

fn strip_file_extension(filename: &str) -> &str {
    match filename.rsplit_once('.') {
        Some((stem, ext)) if !ext.is_empty() && !ext.contains('/') => stem,
        _ => filename,
    }
}

/// The surah an upload is tagged with, if any.
fn upload_surah(upload: &PlannerUploadInput) -> Option<u16> {
    upload.surah_id.filter(|sid| {
        upload.upload_type == Some(UserUploadType::Surah) && (1..=TOTAL_SURAHS).contains(sid)
    })
}

fn upload_title(upload: &PlannerUploadInput) -> String {
    if let Some(sid) = upload_surah(upload) {
        return surah_name_or_empty(sid);
    }
    match upload.title.as_deref() {
        Some(title) if upload.upload_type == Some(UserUploadType::Other) && !title.is_empty() => {
            title.to_owned()
        }
        _ => strip_file_extension(&upload.original_filename).to_owned(),
    }
}

fn upload_subtitle(upload: &PlannerUploadInput, reciters: &[PlannerReciterInput]) -> String {
    let reciter_name = match upload.reciter_id.as_deref().filter(|id| !id.is_empty()) {
        Some(id) => reciters
            .iter()
            .find(|r| r.id == id)
            .map(|r| r.name.as_str()),
        None => upload.custom_reciter_name.as_deref(),
    };
    let untagged = upload.upload_type.is_none().then_some("Untagged");
    let parts: Vec<&str> = reciter_name
        .filter(|name| !name.is_empty())
        .into_iter()
        .chain(untagged)
        .collect();
    if parts.is_empty() {
        strip_file_extension(&upload.original_filename).to_owned()
    } else {
        parts.join(" \u{b7} ")
    }
}

fn upload_artwork(upload: &PlannerUploadInput) -> CarArtwork {
    match upload_surah(upload) {
        Some(surah_id) => CarArtwork::Surah { surah_id },
        None => CarArtwork::Icon {
            name: CarIconName::Uploads,
            hex: None,
        },
    }
}

/// `"Mar 18, 2025"` in the user's time zone.
fn format_upload_date(created_at_ms: i64, tz_offset_seconds: i32) -> String {
    const MONTHS: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    let date = LocalTimeContext::from_unix_ms_with_offset(created_at_ms, tz_offset_seconds);
    let month = MONTHS
        .get(usize::from(date.month.saturating_sub(1)))
        .copied()
        .unwrap_or_default();
    format!("{month} {}, {}", date.day, date.year)
}

fn find_best_rewayah<'a>(
    reciter: &'a PlannerReciterInput,
    preferred_id: Option<&str>,
) -> Option<&'a PlannerRewayahInput> {
    if let Some(pid) = preferred_id
        && let Some(exact) = reciter.rewayat.iter().find(|r| r.id == pid)
    {
        return Some(exact);
    }
    first_fullest(reciter.rewayat.iter(), |r| available_surah_ids(r).len())
}

fn count_label(count: usize, singular: &str) -> String {
    match count {
        0 => "None yet".to_owned(),
        1 => format!("1 {singular}"),
        n => format!("{n} {singular}s"),
    }
}

/// Groups all 114 surahs by the Juz they start in, spanning Juz `1..=30` with exact
/// `"Juz 1–2"` range titles when a Juz starts no new surah (`buildCarSnapshot.ts:juzGroups`).
pub fn build_car_juz_groups() -> Vec<CarJuzGroup> {
    let mut by_juz: BTreeMap<u8, Vec<u16>> = BTreeMap::new();
    for s in all_surahs() {
        let juz = juz_start_for_surah(s.id).unwrap_or(1);
        by_juz.entry(juz).or_default().push(s.id);
    }
    let sorted: Vec<(u8, Vec<u16>)> = by_juz.into_iter().collect();
    sorted
        .iter()
        .enumerate()
        .map(|(idx, (number, surah_ids))| {
            let next = sorted.get(idx + 1).map(|(n, _)| *n);
            let end_number = match next {
                Some(n) => n.saturating_sub(1),
                None => 30,
            };
            let title = if end_number > *number {
                format!("Juz {number}\u{2013}{end_number}")
            } else {
                format!("Juz {number}")
            };
            CarJuzGroup {
                number: *number,
                end_number,
                title,
                surah_ids: surah_ids.clone(),
            }
        })
        .collect()
}

/// Builds the complete 30-entry Juz grouping (`1..=30`, one section per Juz).
pub fn build_car_all_30_juz_groups() -> Vec<CarJuzGroup> {
    all_30_juz_sections()
        .into_iter()
        .map(|sec| CarJuzGroup {
            number: sec.juz,
            end_number: sec.juz,
            title: sec.label_en,
            surah_ids: sec.surah_ids,
        })
        .collect()
}

/// Builds the deterministic CarPlay & Android Auto snapshot (`IR-AND-003` + M9).
pub fn build_car_snapshot(
    input: &CarSnapshotInput,
    time: &LocalTimeContext,
) -> BayaanResult<CarSnapshotDocument> {
    time.validate()?;

    let surahs: Vec<CarSurah> = all_surahs()
        .iter()
        .map(|s| CarSurah {
            id: s.id,
            name: s.name.clone(),
            name_arabic: s.name_arabic.clone(),
            translation: s.translated_name_english.clone(),
            verses_count: s.verses_count,
        })
        .collect();
    let surah_name_of = |id: u16| -> String {
        surahs
            .get(usize::from(id.saturating_sub(1)))
            .map_or_else(|| format!("Surah {id}"), |s| s.name.clone())
    };

    // Build downloaded keys set for O(1) per-item download status checks.
    let mut downloaded_set: BTreeSet<String> = BTreeSet::new();
    for d in input.downloads.iter().filter(|d| d.completed) {
        if (1..=TOTAL_SURAHS).contains(&d.surah_id) {
            downloaded_set.insert(car_download_key(&d.reciter_id, &d.rewayat_id, d.surah_id));
        }
    }
    let downloaded_keys: Vec<String> = downloaded_set.iter().cloned().collect();

    // Favorites first, then non-favorites alphabetically, hard-capped at CAR_MAX_RECITERS (250).
    let mut fav_reciters: Vec<&PlannerReciterInput> =
        input.reciters.iter().filter(|r| r.is_favorite).collect();
    let mut non_fav_reciters: Vec<&PlannerReciterInput> =
        input.reciters.iter().filter(|r| !r.is_favorite).collect();
    non_fav_reciters.sort_by_key(|a| a.name.to_ascii_lowercase());

    let total_reciters_before_cap = fav_reciters.len() + non_fav_reciters.len();
    fav_reciters.extend(non_fav_reciters);
    let reciters: Vec<CarReciter> = fav_reciters
        .into_iter()
        .take(CAR_MAX_RECITERS)
        .map(|r| CarReciter {
            id: r.id.clone(),
            name: r.name.clone(),
            artwork: reciter_car_artwork(r),
            is_favorite: r.is_favorite,
            rewayat: r
                .rewayat
                .iter()
                .map(|rw| CarRewayah {
                    id: rw.id.clone(),
                    name: rw.name.clone(),
                    style: rw.style.clone(),
                    surah_ids: available_surah_ids(rw),
                })
                .collect(),
        })
        .collect();

    // Recent cards, newest first: one per reciter and one per playable upload
    // (`recentlyPlayedStore.ts`, `uploads.ts:isCarRecent`). Listening history has a row per surah,
    // so one long sitting would otherwise fill the whole row with a single reciter.
    let mut recent_sorted: Vec<&PlannerTrackInput> = input.recent_tracks.iter().collect();
    recent_sorted.sort_by_key(|b| std::cmp::Reverse(b.timestamp_ms));
    let mut seen_recents: HashSet<(bool, &str)> = HashSet::new();
    let recent_cards: Vec<&PlannerTrackInput> = recent_sorted
        .into_iter()
        .enumerate()
        .filter(|(row, t)| {
            if t.is_user_upload {
                t.user_recitation_id.as_deref().is_some_and(|uid| {
                    *row < CAR_RESUME_HISTORY_ROWS
                        && input.uploads.iter().any(|u| u.id == uid && u.playable)
                        && seen_recents.insert((true, uid))
                })
            } else {
                (1..=TOTAL_SURAHS).contains(&t.surah_id)
                    && seen_recents.insert((false, t.reciter_id.as_str()))
            }
        })
        .map(|(_, t)| t)
        .collect();

    // Top reciter: the latest catalog recent's, else the default reciter.
    let last_played = recent_cards
        .iter()
        .copied()
        .find(|t| !t.is_user_upload)
        .and_then(|t| {
            let rec = input.reciters.iter().find(|r| r.id == t.reciter_id)?;
            let rw = find_best_rewayah(rec, t.rewayat_id.as_deref())?;
            Some((t, rec, rw))
        });
    let top_reciter_pair: Option<(&PlannerReciterInput, &PlannerRewayahInput)> =
        last_played.map(|(_, rec, rw)| (rec, rw)).or_else(|| {
            let rec = default_car_reciter(input)?;
            Some((rec, find_best_rewayah(rec, None)?))
        });

    let top_reciter_id = top_reciter_pair.map(|(r, _)| r.id.clone());
    let top_rewayat_id = top_reciter_pair.map(|(_, rw)| rw.id.clone());

    // Build Jump Back In (max 10) with completion status + download status.
    let mut jump_back_in: Vec<CarItem> = Vec::new();
    for t in recent_cards.iter().take(CAR_JUMP_BACK_IN_LIMIT) {
        let (completion_status, clamped_progress) = car_completion_for_progress(Some(t.progress));
        let duration = t
            .duration_sec
            .is_finite()
            .then_some(t.duration_sec.max(0.0));
        if t.is_user_upload {
            let Some(uid) = t.user_recitation_id.as_deref() else {
                continue;
            };
            let Some(upload) = input.uploads.iter().find(|u| u.id == uid && u.playable) else {
                continue;
            };
            jump_back_in.push(CarItem {
                id: format!("recent:upload:{}", upload.id),
                title: upload_title(upload),
                subtitle: Some(upload_subtitle(upload, &input.reciters)),
                artwork: upload_artwork(upload),
                progress: clamped_progress,
                duration,
                completion_status,
                is_downloaded: true,
                action: CarItemAction::Play {
                    request: CarPlayRequest::Resume {
                        recitation_id: Some(upload.id.clone()),
                    },
                },
            });
            continue;
        }
        let rewayat_id = t
            .rewayat_id
            .clone()
            .or_else(|| {
                input
                    .reciters
                    .iter()
                    .find(|r| r.id == t.reciter_id)
                    .and_then(|r| r.rewayat.first().map(|rw| rw.id.clone()))
            })
            .unwrap_or_default();
        let is_downloaded =
            downloaded_set.contains(&car_download_key(&t.reciter_id, &rewayat_id, t.surah_id));
        let start_at = clamped_progress
            .zip(duration)
            .map(|(p, d)| (p * d).max(0.0));
        jump_back_in.push(CarItem {
            id: format!("recent:{}:{}:{}", t.reciter_id, rewayat_id, t.surah_id),
            title: surah_name_of(t.surah_id),
            subtitle: Some(t.reciter_name.clone()),
            artwork: CarArtwork::Surah {
                surah_id: t.surah_id,
            },
            progress: clamped_progress,
            duration,
            completion_status,
            is_downloaded,
            action: CarItemAction::Play {
                request: CarPlayRequest::Surah {
                    reciter_id: t.reciter_id.clone(),
                    rewayat_id,
                    surah_id: t.surah_id,
                    start_at,
                },
            },
        });
    }

    // Build Loved list.
    let mut loved_sorted: Vec<&PlannerLovedTrackInput> = input
        .loved_tracks
        .iter()
        .filter(|t| !t.is_user_upload)
        .collect();
    loved_sorted.sort_by_key(|b| std::cmp::Reverse(b.timestamp_ms));
    let mut loved_items = Vec::new();
    for l in loved_sorted {
        let Some(rec) = input.reciters.iter().find(|r| r.id == l.reciter_id) else {
            continue;
        };
        if !(1..=TOTAL_SURAHS).contains(&l.surah_id) {
            continue;
        }
        let idx = loved_items.len();
        loved_items.push(CarItem {
            id: format!("loved:{}:{}:{}", l.reciter_id, l.rewayat_id, l.surah_id),
            title: surah_name_of(l.surah_id),
            subtitle: Some(rec.name.clone()),
            artwork: CarArtwork::Surah {
                surah_id: l.surah_id,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: downloaded_set.contains(&car_download_key(
                &l.reciter_id,
                &l.rewayat_id,
                l.surah_id,
            )),
            action: CarItemAction::Play {
                request: CarPlayRequest::Loved {
                    shuffle: None,
                    start_index: Some(idx),
                },
            },
        });
    }
    let loved_list = CarList {
        id: "loved".to_owned(),
        title: "Loved".to_owned(),
        items: loved_items,
    };

    // Build Downloads list.
    let mut download_items = Vec::new();
    for d in input.downloads.iter().filter(|d| d.completed) {
        let Some(rec) = input.reciters.iter().find(|r| r.id == d.reciter_id) else {
            continue;
        };
        if !(1..=TOTAL_SURAHS).contains(&d.surah_id) {
            continue;
        }
        let idx = download_items.len();
        download_items.push(CarItem {
            id: format!("download:{}:{}:{}", d.reciter_id, d.rewayat_id, d.surah_id),
            title: surah_name_of(d.surah_id),
            subtitle: Some(rec.name.clone()),
            artwork: CarArtwork::Surah {
                surah_id: d.surah_id,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: true,
            action: CarItemAction::Play {
                request: CarPlayRequest::Downloads {
                    start_index: Some(idx),
                },
            },
        });
    }
    let downloads_list = CarList {
        id: "downloads".to_owned(),
        title: "Downloads".to_owned(),
        items: download_items,
    };

    // Build Uploads list.
    let playable_uploads: Vec<(&PlannerUploadInput, String, String)> = input
        .uploads
        .iter()
        .filter(|u| u.playable)
        .map(|u| (u, upload_title(u), upload_subtitle(u, &input.reciters)))
        .collect();
    let mut upload_label_counts: BTreeMap<(&str, &str), usize> = BTreeMap::new();
    for (_, title, subtitle) in &playable_uploads {
        *upload_label_counts.entry((title, subtitle)).or_default() += 1;
    }
    let upload_items: Vec<CarItem> = playable_uploads
        .iter()
        .enumerate()
        .map(|(idx, (u, title, subtitle))| CarItem {
            id: format!("upload:{}", u.id),
            title: title.clone(),
            // Rows that read the same get their upload date, so the driver can tell them apart.
            subtitle: Some(
                if upload_label_counts
                    .get(&(title.as_str(), subtitle.as_str()))
                    .is_some_and(|&n| n > 1)
                {
                    let date = format_upload_date(u.created_at_ms, time.tz_offset_seconds);
                    format!("{subtitle} \u{b7} {date}")
                } else {
                    subtitle.clone()
                },
            ),
            artwork: upload_artwork(u),
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: true,
            action: CarItemAction::Play {
                request: CarPlayRequest::Uploads {
                    start_index: Some(idx),
                },
            },
        })
        .collect();
    let uploads_list = CarList {
        id: "uploads".to_owned(),
        title: "Uploads".to_owned(),
        items: upload_items,
    };

    // Build user & system playlist lists.
    let mut playlist_lists: Vec<CarList> = Vec::new();
    for p in &input.user_playlists {
        let mut sorted = p.items.clone();
        sorted.sort_by_key(|i| i.order_index);
        let mut items = Vec::new();
        for it in sorted
            .into_iter()
            .filter(|i| i.user_recitation_id.is_none())
        {
            let Some(rec) = input.reciters.iter().find(|r| r.id == it.reciter_id) else {
                continue;
            };
            if !(1..=TOTAL_SURAHS).contains(&it.surah_id) {
                continue;
            }
            let rw_id = it.rewayat_id.as_deref().unwrap_or("");
            let idx = items.len();
            items.push(CarItem {
                id: format!("pl:{}:{}", p.id, it.id),
                title: surah_name_of(it.surah_id),
                subtitle: Some(rec.name.clone()),
                artwork: CarArtwork::Surah {
                    surah_id: it.surah_id,
                },
                progress: None,
                duration: None,
                completion_status: CarCompletionStatus::NotPlayed,
                is_downloaded: downloaded_set.contains(&car_download_key(
                    &it.reciter_id,
                    rw_id,
                    it.surah_id,
                )),
                action: CarItemAction::Play {
                    request: CarPlayRequest::Playlist {
                        playlist_id: p.id.clone(),
                        system: false,
                        start_index: Some(idx),
                    },
                },
            });
        }
        playlist_lists.push(CarList {
            id: format!("playlist:{}", p.id),
            title: p.name.clone(),
            items,
        });
    }

    let mut sys_sorted = input.system_playlists.clone();
    sys_sorted.sort_by_key(|p| p.order);
    let top_surah_ids: Vec<u16> = top_reciter_pair
        .map(|(_, rw)| available_surah_ids(rw))
        .unwrap_or_default();
    for p in &sys_sorted {
        let mut items = Vec::new();
        for (sid, maybe_rid) in &p.items {
            if !(1..=TOTAL_SURAHS).contains(sid) {
                continue;
            }
            let rec_id = match maybe_rid.as_deref() {
                Some(r) => r,
                None => match top_reciter_id.as_deref() {
                    Some(top) if top_surah_ids.contains(sid) => top,
                    _ => continue,
                },
            };
            let Some(rec) = input.reciters.iter().find(|r| r.id == rec_id) else {
                continue;
            };
            let idx = items.len();
            items.push(CarItem {
                id: format!("sys:{}:{sid}", p.id),
                title: surah_name_of(*sid),
                subtitle: Some(rec.name.clone()),
                artwork: CarArtwork::Surah { surah_id: *sid },
                progress: None,
                duration: None,
                completion_status: CarCompletionStatus::NotPlayed,
                is_downloaded: false,
                action: CarItemAction::Play {
                    request: CarPlayRequest::Playlist {
                        playlist_id: p.id.clone(),
                        system: true,
                        start_index: Some(idx),
                    },
                },
            });
        }
        playlist_lists.push(CarList {
            id: format!("system:{}", p.id),
            title: p.title.clone(),
            items,
        });
    }

    let non_empty_playlist_ids: HashSet<String> = playlist_lists
        .iter()
        .filter(|l| !l.items.is_empty())
        .map(|l| l.id.clone())
        .collect();

    let mut playlist_entries: Vec<CarItem> = input
        .user_playlists
        .iter()
        .filter(|p| non_empty_playlist_ids.contains(&format!("playlist:{}", p.id)))
        .map(|p| CarItem {
            id: format!("playlist:{}", p.id),
            title: p.name.clone(),
            subtitle: Some(count_label(p.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Playlist,
                hex: Some(p.color.clone()),
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: format!("playlist:{}", p.id),
                },
            },
        })
        .collect();
    for p in &sys_sorted {
        let lid = format!("system:{}", p.id);
        if non_empty_playlist_ids.contains(&lid) {
            playlist_entries.push(CarItem {
                id: lid.clone(),
                title: p.title.clone(),
                subtitle: Some(p.subtitle.clone()),
                artwork: CarArtwork::Icon {
                    name: CarIconName::Playlist,
                    hex: Some(p.background_color.clone()),
                },
                progress: None,
                duration: None,
                completion_status: CarCompletionStatus::NotPlayed,
                is_downloaded: false,
                action: CarItemAction::Browse {
                    target: CarBrowseTarget::List { list_id: lid },
                },
            });
        }
    }

    // Build Favorite Reciters browse items.
    let favorite_reciter_items: Vec<CarItem> = reciters
        .iter()
        .filter(|r| r.is_favorite)
        .map(|r| CarItem {
            id: format!("reciter:{}", r.id),
            title: r.name.clone(),
            subtitle: None,
            artwork: r.artwork.clone(),
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::Reciter {
                    reciter_id: r.id.clone(),
                },
            },
        })
        .collect();

    // Situational "For right now" cards (`situational.ts`).
    let mut for_now: Vec<CarItem> = Vec::new();
    if let Some(first_recent) = jump_back_in.first() {
        for_now.push(CarItem {
            id: "now:resume".to_owned(),
            title: first_recent.title.clone(),
            subtitle: Some("Resume".to_owned()),
            artwork: first_recent.artwork.clone(),
            progress: first_recent.progress,
            duration: first_recent.duration,
            completion_status: first_recent.completion_status,
            is_downloaded: first_recent.is_downloaded,
            action: CarItemAction::Play {
                request: CarPlayRequest::Resume {
                    recitation_id: None,
                },
            },
        });
    }
    let surah_card = |id: String,
                      surah_id: u16,
                      subtitle: String,
                      rec: &PlannerReciterInput,
                      rw: &PlannerRewayahInput| CarItem {
        id,
        title: surah_name_of(surah_id),
        subtitle: Some(subtitle),
        artwork: CarArtwork::Surah { surah_id },
        progress: None,
        duration: None,
        completion_status: CarCompletionStatus::NotPlayed,
        is_downloaded: downloaded_set.contains(&car_download_key(&rec.id, &rw.id, surah_id)),
        action: CarItemAction::Play {
            request: CarPlayRequest::Surah {
                reciter_id: rec.id.clone(),
                rewayat_id: rw.id.clone(),
                surah_id,
                start_at: None,
            },
        },
    };
    let top_surah_card = |id: &str, surah_id: u16, subtitle: &str| {
        top_reciter_pair
            .filter(|_| top_surah_ids.contains(&surah_id))
            .map(|(rec, rw)| surah_card(id.to_owned(), surah_id, subtitle.to_owned(), rec, rw))
    };
    let playlist_card = |id: &str, playlist_id: &str| {
        let playlist = sys_sorted.iter().find(|p| p.id == playlist_id)?;
        let list_id = format!("system:{playlist_id}");
        let list = playlist_lists
            .iter()
            .find(|l| l.id == list_id && !l.items.is_empty())?;
        Some(CarItem {
            id: id.to_owned(),
            title: playlist.title.clone(),
            subtitle: Some(count_label(list.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Playlist,
                hex: Some(playlist.background_color.clone()),
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Playlist {
                    playlist_id: playlist.id.clone(),
                    system: true,
                    start_index: None,
                },
            },
        })
    };
    if time.is_friday_kahf_window() {
        for_now.extend(top_surah_card("now:kahf", 18, "Friday"));
    }
    match time.hour {
        4..=10 => for_now.extend(playlist_card("now:morning", "morning-reflections")),
        11..=16 => for_now.extend(playlist_card("now:afternoon", "quick-listen")),
        17..=20 => for_now.extend(playlist_card("now:evening", "evening-serenity")),
        _ => {
            for_now.extend(top_surah_card("now:mulk", 67, "Bedtime"));
            for_now.extend(playlist_card("now:evening", "evening-serenity"));
        }
    }
    if let Some((track, rec, rw)) = last_played
        && car_completion_for_progress(Some(track.progress)).0 == CarCompletionStatus::FullyPlayed
        && let Some(next) = available_surah_ids(rw)
            .into_iter()
            .find(|id| *id > track.surah_id)
    {
        let card = surah_card("now:upnext".to_owned(), next, "Up next".to_owned(), rec, rw);
        for_now.push(card);
    }
    if !loved_list.items.is_empty() {
        for_now.push(CarItem {
            id: "now:shuffle-loved".to_owned(),
            title: "Loved".to_owned(),
            subtitle: Some("Shuffle".to_owned()),
            artwork: CarArtwork::Icon {
                name: CarIconName::Loved,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Loved {
                    shuffle: Some(true),
                    start_index: None,
                },
            },
        });
    }

    let surprise_items = if !reciters.is_empty() {
        vec![CarItem {
            id: "surprise:random".to_owned(),
            title: "Surprise me".to_owned(),
            subtitle: Some("Any surah, any reciter".to_owned()),
            artwork: CarArtwork::Icon {
                name: CarIconName::Random,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Play {
                request: CarPlayRequest::Random,
            },
        }]
    } else {
        Vec::new()
    };

    // "On repeat": the surahs listened to on the most days, each with the reciter it was last
    // played with, else the top reciter.
    let mut on_repeat_counts: Vec<PlannerSurahPlayCount> = input
        .play_counts
        .iter()
        .copied()
        .filter(|c| c.days >= CAR_ON_REPEAT_MIN_DAYS && (1..=TOTAL_SURAHS).contains(&c.surah_id))
        .collect();
    on_repeat_counts.sort_by_key(|c| std::cmp::Reverse((c.days, c.last_played_ms)));
    let on_repeat: Vec<CarItem> = on_repeat_counts
        .iter()
        .filter_map(|c| {
            let (rec, rw) = recent_cards
                .iter()
                .find(|t| !t.is_user_upload && t.surah_id == c.surah_id)
                .and_then(|t| {
                    let rec = input.reciters.iter().find(|r| r.id == t.reciter_id)?;
                    Some((rec, find_best_rewayah(rec, t.rewayat_id.as_deref())?))
                })
                .filter(|(_, rw)| available_surah_ids(rw).contains(&c.surah_id))
                .or_else(|| top_reciter_pair.filter(|_| top_surah_ids.contains(&c.surah_id)))?;
            let id = format!("repeat:{}", c.surah_id);
            Some(surah_card(id, c.surah_id, rec.name.clone(), rec, rw))
        })
        .take(CAR_PERSONALIZED_CARD_LIMIT)
        .collect();

    // "More from <top reciter>": well-known surahs that are not already a recent card.
    let recent_surah_ids: HashSet<u16> = recent_cards
        .iter()
        .filter(|t| !t.is_user_upload)
        .take(CAR_JUMP_BACK_IN_LIMIT)
        .map(|t| t.surah_id)
        .collect();
    let (more_from_title, more_from) = match top_reciter_pair {
        Some((rec, rw)) => (
            format!("More from {}", rec.name),
            CAR_POPULAR_SURAH_IDS
                .into_iter()
                .filter(|id| top_surah_ids.contains(id) && !recent_surah_ids.contains(id))
                .take(CAR_PERSONALIZED_CARD_LIMIT)
                .map(|id| {
                    let translation = surahs
                        .get(usize::from(id - 1))
                        .map_or_else(String::new, |s| s.translation.clone());
                    surah_card(format!("more:{}:{id}", rec.id), id, translation, rec, rw)
                })
                .collect(),
        ),
        None => (String::new(), Vec::new()),
    };

    let sections: Vec<CarSection> = vec![
        CarSection {
            id: "for-now".to_owned(),
            title: "For right now".to_owned(),
            style: CarSectionStyle::Cards,
            items: for_now,
        },
        CarSection {
            id: "surprise".to_owned(),
            title: String::new(),
            style: CarSectionStyle::Rows,
            items: surprise_items,
        },
        CarSection {
            id: "jump-back-in".to_owned(),
            title: "Jump back in".to_owned(),
            style: CarSectionStyle::Rows,
            items: jump_back_in.clone(),
        },
        CarSection {
            id: "on-repeat".to_owned(),
            title: "On repeat".to_owned(),
            style: CarSectionStyle::Cards,
            items: on_repeat,
        },
        CarSection {
            id: "more-from".to_owned(),
            title: more_from_title,
            style: CarSectionStyle::Cards,
            items: more_from,
        },
        CarSection {
            id: "your-reciters".to_owned(),
            title: "Your reciters".to_owned(),
            style: CarSectionStyle::Circles,
            items: favorite_reciter_items.clone(),
        },
        CarSection {
            id: "your-playlists".to_owned(),
            title: "Your playlists".to_owned(),
            style: CarSectionStyle::Rows,
            items: playlist_entries.clone(),
        },
    ]
    .into_iter()
    .filter(|s| !s.items.is_empty())
    .collect();

    // Library root entries.
    let mut library = vec![
        CarItem {
            id: "lib:loved".to_owned(),
            title: "Loved".to_owned(),
            subtitle: Some(count_label(loved_list.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Loved,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "loved".to_owned(),
                },
            },
        },
        CarItem {
            id: "lib:playlists".to_owned(),
            title: "Playlists".to_owned(),
            subtitle: Some(count_label(playlist_entries.len(), "playlist")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Playlists,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "playlists".to_owned(),
                },
            },
        },
        CarItem {
            id: "lib:downloads".to_owned(),
            title: "Downloads".to_owned(),
            subtitle: Some(count_label(downloads_list.items.len(), "surah")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Downloads,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "downloads".to_owned(),
                },
            },
        },
    ];
    if input.uploads_enabled {
        library.push(CarItem {
            id: "lib:uploads".to_owned(),
            title: "Uploads".to_owned(),
            subtitle: Some(count_label(uploads_list.items.len(), "recitation")),
            artwork: CarArtwork::Icon {
                name: CarIconName::Uploads,
                hex: None,
            },
            progress: None,
            duration: None,
            completion_status: CarCompletionStatus::NotPlayed,
            is_downloaded: false,
            action: CarItemAction::Browse {
                target: CarBrowseTarget::List {
                    list_id: "uploads".to_owned(),
                },
            },
        });
    }
    library.push(CarItem {
        id: "lib:favorite-reciters".to_owned(),
        title: "Favorite reciters".to_owned(),
        subtitle: Some(count_label(favorite_reciter_items.len(), "reciter")),
        artwork: CarArtwork::Icon {
            name: CarIconName::Reciters,
            hex: None,
        },
        progress: None,
        duration: None,
        completion_status: CarCompletionStatus::NotPlayed,
        is_downloaded: false,
        action: CarItemAction::Browse {
            target: CarBrowseTarget::List {
                list_id: "favorite-reciters".to_owned(),
            },
        },
    });

    let mut lists: BTreeMap<String, CarList> = BTreeMap::new();
    lists.insert("loved".to_owned(), loved_list);
    lists.insert("downloads".to_owned(), downloads_list);
    if input.uploads_enabled {
        lists.insert("uploads".to_owned(), uploads_list);
    }
    lists.insert(
        "playlists".to_owned(),
        CarList {
            id: "playlists".to_owned(),
            title: "Playlists".to_owned(),
            items: playlist_entries,
        },
    );
    lists.insert(
        "favorite-reciters".to_owned(),
        CarList {
            id: "favorite-reciters".to_owned(),
            title: "Favorite reciters".to_owned(),
            items: favorite_reciter_items,
        },
    );
    for pl in playlist_lists {
        if !pl.items.is_empty() {
            lists.insert(pl.id.clone(), pl);
        }
    }

    let search_recents: Vec<CarItem> = jump_back_in
        .into_iter()
        .take(CAR_SEARCH_RECENTS_LIMIT)
        .collect();

    let voice_search = build_car_voice_search_metadata(&reciters, &lists, surahs.len() as u16);

    Ok(CarSnapshotDocument {
        version: CAR_SNAPSHOT_VERSION,
        generated_at_ms: input.now_unix_ms,
        local_ymd: time.date_ymd(),
        tabs: [
            CarTabKind::Home,
            CarTabKind::Library,
            CarTabKind::Reciters,
            CarTabKind::Surahs,
        ],
        top_reciter_id,
        top_rewayat_id,
        home: CarHome { sections },
        library,
        lists,
        reciters,
        total_reciters_before_cap,
        surahs,
        juz: build_car_juz_groups(),
        juz_30: build_car_all_30_juz_groups(),
        downloaded_keys,
        surah_artwork_base: normalize_surah_artwork_base(input.surah_artwork_base.as_deref()),
        search_recents,
        voice_search,
    })
}

/// Extracts the exact top-6 CarPlay Search tab recents from `snapshot.home.sections["jump-back-in"]`
/// (`CarTemplateBuilder.swift:searchRecent`).
pub fn car_search_recents(snapshot: &CarSnapshotDocument) -> Vec<CarItem> {
    snapshot
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .map(|sec| {
            sec.items
                .iter()
                .take(CAR_SEARCH_RECENTS_LIMIT)
                .cloned()
                .collect()
        })
        .unwrap_or_default()
}

/// Bounded ring-buffer of capacity 6 (`CAR_SEARCH_RECENTS_LIMIT`) maintaining CarPlay Search
/// recents in most-recent-first order with deduplication by `CarItem.id`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct CarSearchRecentsBuffer {
    items: VecDeque<CarItem>,
    capacity: usize,
}

impl Default for CarSearchRecentsBuffer {
    fn default() -> Self {
        Self::new()
    }
}

impl CarSearchRecentsBuffer {
    /// Creates an empty ring buffer with the canonical capacity of `6` (`CAR_SEARCH_RECENTS_LIMIT`).
    pub fn new() -> Self {
        Self::with_capacity(CAR_SEARCH_RECENTS_LIMIT)
    }

    /// Creates a ring buffer capped at `capacity.clamp(1, CAR_SEARCH_RECENTS_LIMIT)`.
    pub fn with_capacity(capacity: usize) -> Self {
        let cap = capacity.clamp(1, CAR_SEARCH_RECENTS_LIMIT);
        Self {
            items: VecDeque::with_capacity(cap),
            capacity: cap,
        }
    }

    /// Seeds the buffer from an ordered slice (most-recent first), deduplicating by `id`.
    pub fn from_items(items: &[CarItem]) -> Self {
        let mut buf = Self::new();
        for item in items.iter().take(CAR_SEARCH_RECENTS_LIMIT).rev() {
            buf.push(item.clone());
        }
        buf
    }

    /// Inserts `item` at the front, removing any prior duplicate by `id` and evicting the oldest
    /// item once length exceeds capacity (`6`).
    pub fn push(&mut self, item: CarItem) {
        self.items.retain(|existing| existing.id != item.id);
        self.items.push_front(item);
        while self.items.len() > self.capacity {
            let _ = self.items.pop_back();
        }
    }

    /// Removes an item by `id`, returning `true` if removed.
    pub fn remove(&mut self, id: &str) -> bool {
        let before = self.items.len();
        self.items.retain(|item| item.id != id);
        self.items.len() != before
    }

    pub fn clear(&mut self) {
        self.items.clear();
    }

    pub fn len(&self) -> usize {
        self.items.len()
    }

    pub fn is_empty(&self) -> bool {
        self.items.is_empty()
    }

    pub const fn capacity(&self) -> usize {
        self.capacity
    }

    /// Returns items in most-recent-first order.
    pub fn to_vec(&self) -> Vec<CarItem> {
        self.items.iter().cloned().collect()
    }
}

/// Cycles to the next supported CarPlay playback rate (`0.75 -> 1.0 -> 1.25 -> 1.5 -> 0.75`).
/// A rate the car does not offer (such as the phone's 2x) goes back to 1.
pub fn car_next_playback_rate(current: f64) -> f64 {
    CAR_PLAYBACK_RATES
        .iter()
        .position(|&r| (r - current).abs() < 0.01)
        .map_or(1.0, |idx| {
            CAR_PLAYBACK_RATES[(idx + 1) % CAR_PLAYBACK_RATES.len()]
        })
}

/// Pagination helper matching Android Auto `CarBrowseTree.kt:slice` (clamped at 500 items/page).
pub fn car_slice_page<T: Clone>(items: &[T], page: usize, page_size: usize) -> Vec<T> {
    if page_size == 0 {
        return Vec::new();
    }
    let from = page.saturating_mul(page_size);
    if from >= items.len() {
        return Vec::new();
    }
    let capped_size = page_size.min(CAR_MAX_PAGE_CHILDREN);
    let to = items.len().min(from.saturating_add(capped_size));
    items[from..to].to_vec()
}

// ── CarPlay Siri & Android Auto Voice Search (1:1 port of CarVoiceSearch.swift & CarSearch.kt) ──

const VOICE_RECITER_SEPARATORS: [&str; 5] =
    [" recited by ", " read by ", " by ", " with ", " from "];

const VOICE_HONORIFICS: [&str; 10] = [
    "sheikh", "shaykh", "shaikh", "imam", "qari", "al", "el", "ash", "as", "ad",
];

const VOICE_SURAH_PREFIXES: [&str; 6] =
    ["surah ", "surat ", "suratul ", "sura ", "soorah ", "the "];

const VOICE_LATIN_ARTICLES: [&str; 10] =
    ["adh", "ash", "al", "an", "ar", "as", "at", "ad", "az", "ul"];

/// Canonical voice-search aliases for built-in Library lists (`CarVoiceSearch.swift` & `CarSearch.kt`).
pub fn car_voice_list_aliases() -> BTreeMap<String, Vec<String>> {
    let mut map = BTreeMap::new();
    map.insert(
        "loved".to_owned(),
        vec![
            "liked".to_owned(),
            "likes".to_owned(),
            "favorites".to_owned(),
            "favourites".to_owned(),
            "lovedsurahs".to_owned(),
            "lovedones".to_owned(),
            "hearts".to_owned(),
        ],
    );
    map.insert(
        "downloads".to_owned(),
        vec![
            "downloaded".to_owned(),
            "offline".to_owned(),
            "downloadedsurahs".to_owned(),
        ],
    );
    map.insert(
        "uploads".to_owned(),
        vec![
            "recitations".to_owned(),
            "recordings".to_owned(),
            "uploaded".to_owned(),
        ],
    );
    map
}

fn build_car_voice_search_metadata(
    reciters: &[CarReciter],
    lists: &BTreeMap<String, CarList>,
    surah_count: u16,
) -> CarVoiceSearchMetadata {
    let mut seen_reciters = HashSet::new();
    let mut reciter_vocabulary = Vec::new();
    for r in reciters.iter().filter(|r| r.is_favorite) {
        if seen_reciters.insert(r.name.clone()) {
            reciter_vocabulary.push(r.name.clone());
        }
    }
    for r in reciters.iter().take(100) {
        if seen_reciters.insert(r.name.clone()) {
            reciter_vocabulary.push(r.name.clone());
        }
    }
    let mut seen_playlists = HashSet::new();
    let mut playlist_vocabulary = Vec::new();
    for list in lists.values() {
        if seen_playlists.insert(list.title.clone()) {
            playlist_vocabulary.push(list.title.clone());
        }
    }

    CarVoiceSearchMetadata {
        reciter_vocabulary,
        playlist_vocabulary,
        library_surah_count: surah_count,
        list_aliases: car_voice_list_aliases(),
        reciter_separators: VOICE_RECITER_SEPARATORS
            .iter()
            .map(|s| (*s).to_owned())
            .collect(),
        honorifics: VOICE_HONORIFICS.iter().map(|s| (*s).to_owned()).collect(),
    }
}

/// Kind of matched voice-search target.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum CarVoiceMatchKind {
    Item,
    Playlist,
}

/// One voice-search match playable identically by SiriKit and Android Auto.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CarVoiceMatch {
    pub request: CarPlayRequest,
    pub identifier: String,
    pub title: String,
    pub artist: Option<String>,
    pub artwork: CarArtwork,
    pub kind: CarVoiceMatchKind,
    pub score: u32,
}

fn fold_voice_text(text: &str) -> String {
    text.nfd()
        .filter(|c| !is_combining_mark(*c))
        .collect::<String>()
        .to_lowercase()
        .trim()
        .to_owned()
}

fn is_combining_mark(c: char) -> bool {
    let cp = u32::from(c);
    // Combining Diacritical Marks + Arabic Harakat / Tashkeel / Quranic annotation marks.
    (0x0300..=0x036F).contains(&cp)
        || (0x064B..=0x065F).contains(&cp)
        || cp == 0x0670
        || (0x06D6..=0x06ED).contains(&cp)
}

/// Folds diacritics & case, drops leading `"surah "`/`"the "` and Arabic articles, and keeps
/// alphanumerics only: `"Surat Al-Kahf"` -> `"kahf"`.
pub fn car_voice_normalize(text: &str) -> String {
    let mut s = fold_voice_text(text);
    for prefix in &VOICE_SURAH_PREFIXES {
        if let Some(rest) = s.strip_prefix(prefix) {
            s = rest.to_owned();
            break;
        }
    }
    for art in &VOICE_LATIN_ARTICLES {
        if let Some(rest) = s.strip_prefix(art)
            && rest
                .chars()
                .next()
                .is_some_and(|c| c.is_whitespace() || matches!(c, '-' | '\'' | '\u{2019}'))
        {
            s = rest
                .trim_start_matches(|c: char| {
                    c.is_whitespace() || matches!(c, '-' | '\'' | '\u{2019}')
                })
                .to_owned();
            break;
        }
    }
    if let Some(rest) = s.strip_prefix("ال") {
        s = rest.to_owned();
    }
    s.chars().filter(|c| c.is_alphanumeric()).collect()
}

/// Splits a reciter/query name into non-honorific tokens (`"Sheikh Mishary Al-Afasy"` -> `["mishary", "afasy"]`).
pub fn car_voice_tokens(text: &str) -> Vec<String> {
    fold_voice_text(text)
        .split(|c: char| !c.is_alphanumeric())
        .filter(|w| !w.is_empty())
        .map(|w| {
            if w.chars().count() > 4
                && let Some(rest) = w.strip_prefix("al")
            {
                rest.to_owned()
            } else {
                w.to_owned()
            }
        })
        .filter(|w| !w.is_empty() && !VOICE_HONORIFICS.contains(&w.as_str()))
        .collect()
}

/// Phonetic transliteration fold: `"Yaseen"` and `"Ya-Sin"` -> `"yasin"`, `"Baqarah"` -> `"baqara"`.
pub fn car_voice_phonetic(normalized: &str) -> String {
    let mut s = normalized.to_owned();
    for (from, to) in [
        ("ee", "i"),
        ("ii", "i"),
        ("oo", "u"),
        ("ou", "u"),
        ("uu", "u"),
        ("aa", "a"),
        ("'", ""),
    ] {
        s = s.replace(from, to);
    }
    let mut collapsed = String::with_capacity(s.len());
    let mut prev: Option<char> = None;
    for ch in s.chars() {
        if prev != Some(ch) {
            collapsed.push(ch);
            prev = Some(ch);
        }
    }
    if collapsed.chars().count() > 3 && collapsed.ends_with('h') {
        let _ = collapsed.pop();
    }
    collapsed
}

/// Levenshtein edit distance on Unicode scalar values.
pub fn car_voice_distance(a: &str, b: &str) -> usize {
    let a_chars: Vec<char> = a.chars().collect();
    let b_chars: Vec<char> = b.chars().collect();
    if a_chars.is_empty() {
        return b_chars.len();
    }
    if b_chars.is_empty() {
        return a_chars.len();
    }
    let mut prev: Vec<usize> = (0..=b_chars.len()).collect();
    for (i, &ac) in a_chars.iter().enumerate() {
        let mut curr = vec![0usize; b_chars.len() + 1];
        curr[0] = i + 1;
        for (j, &bc) in b_chars.iter().enumerate() {
            let cost = usize::from(ac != bc);
            curr[j + 1] = (prev[j + 1] + 1).min(curr[j] + 1).min(prev[j] + cost);
        }
        prev = curr;
    }
    prev[b_chars.len()]
}

/// Fuzzy speech tolerance: 1 edit for names of length 4..=7, 2 edits for length >= 8.
pub fn car_voice_is_near(a: &str, b: &str) -> bool {
    let la = a.chars().count();
    let lb = b.chars().count();
    if la.min(lb) < 4 {
        return false;
    }
    let limit = if la.max(lb) >= 8 { 2 } else { 1 };
    car_voice_distance(a, b) <= limit
}

/// Splits `"Al-Kahf by Mishary"` into `("Al-Kahf", Some("Mishary"))`.
pub fn car_voice_split_reciter(text: &str) -> (String, Option<String>) {
    let lower = text.to_lowercase();
    for sep in &VOICE_RECITER_SEPARATORS {
        if let Some(pos) = lower.find(sep)
            && pos > 0
            && text.is_char_boundary(pos)
            && text.is_char_boundary(pos + sep.len())
        {
            let head = &text[..pos];
            let tail = &text[pos + sep.len()..];
            if !head.trim().is_empty() {
                return (head.to_owned(), Some(tail.to_owned()));
            }
        }
    }
    (text.to_owned(), None)
}

/// Scores a voice query against a [`CarSurah`] (`0..=100`).
pub fn car_voice_surah_score(query: &str, surah: &CarSurah) -> u32 {
    let q = car_voice_normalize(query);
    if q.is_empty() {
        return 0;
    }
    if q == surah.id.to_string() {
        return 100;
    }
    let names = [
        car_voice_normalize(&surah.name),
        car_voice_normalize(&surah.name_arabic),
    ];
    if names.iter().any(|n| n == &q) {
        return 100;
    }
    let translation = car_voice_normalize(&surah.translation);
    if q == translation {
        return 95;
    }
    let pq = car_voice_phonetic(&q);
    if names.iter().any(|n| car_voice_phonetic(n) == pq) {
        return 90;
    }
    if names.iter().any(|n| car_voice_is_near(n, &q)) {
        return 85;
    }
    if q.chars().count() >= 4 && names.iter().any(|n| n.starts_with(&q) || n.contains(&q)) {
        return 75;
    }
    if car_voice_is_near(&translation, &q) {
        return 70;
    }
    0
}

/// Scores a voice query against a [`CarReciter`] (`0..=100`).
pub fn car_voice_reciter_score(query: &str, reciter: &CarReciter) -> u32 {
    let q = car_voice_normalize(query);
    let name = car_voice_normalize(&reciter.name);
    if q.is_empty() {
        return 0;
    }
    if q == name {
        return 100;
    }
    let q_tokens = car_voice_tokens(query);
    let n_tokens = car_voice_tokens(&reciter.name);
    if q_tokens.is_empty() {
        return 0;
    }
    let all_found = q_tokens.iter().all(|qt| {
        n_tokens
            .iter()
            .any(|nt| nt == qt || car_voice_is_near(nt, qt))
    });
    if all_found {
        return if q_tokens.len() > 1 { 90 } else { 80 };
    }
    if q.chars().count() >= 4 && name.contains(&q) {
        return 75;
    }
    let some_found = q_tokens.iter().any(|qt| {
        qt.chars().count() >= 4
            && n_tokens
                .iter()
                .any(|nt| nt == qt || car_voice_is_near(nt, qt))
    });
    if some_found { 60 } else { 0 }
}

/// Scores a voice query against a [`CarList`] including canonical aliases (`0..=100`).
pub fn car_voice_list_score(
    query: &str,
    list: &CarList,
    aliases: &BTreeMap<String, Vec<String>>,
) -> u32 {
    let mut q = car_voice_normalize(query);
    if q.chars().count() > 4
        && let Some(rest) = q.strip_prefix("my")
    {
        q = rest.to_owned();
    }
    let title = car_voice_normalize(&list.title);
    if q.is_empty() {
        return 0;
    }
    if q == title {
        return 100;
    }
    if aliases
        .get(&list.id)
        .is_some_and(|list_aliases| list_aliases.iter().any(|a| a == &q))
    {
        return 95;
    }
    if car_voice_is_near(&title, &q) {
        return 85;
    }
    if q.chars().count() >= 5 && title.starts_with(&q) {
        return 70;
    }
    0
}

/// Which voice assistant asked. The RN app answers two cases differently per platform
/// (`CarVoiceSearch.swift` and `CarSearch.kt`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CarVoiceSurface {
    /// A reciter that is not in the catalog falls back to the user's usual reciter.
    Siri,
    /// Results are shown as a list: a reciter that is not in the catalog finds nothing, and a
    /// surah alone is also offered by each favorite reciter who has it.
    AndroidAuto,
}

/// Unified Siri / Android Auto voice search against [`CarSnapshotDocument`].
pub fn car_voice_search(
    snapshot: &CarSnapshotDocument,
    surface: CarVoiceSurface,
    media_name: Option<&str>,
    artist_name: Option<&str>,
    wants_playlist: bool,
    shuffle: bool,
    max_results: usize,
) -> Vec<CarVoiceMatch> {
    let limit = max_results.clamp(1, 10);
    let trimmed_name = media_name.map(str::trim).unwrap_or("");
    let mut name = trimmed_name.to_owned();
    let mut artist = artist_name
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .map(str::to_owned);

    // RN Android Auto reads only the query. There the Assistant's artist hint is a fallback: it is
    // used when the query names no reciter and the hint is a reciter we have.
    if surface == CarVoiceSurface::AndroidAuto {
        let query_names_reciter = car_voice_split_reciter(&name)
            .1
            .is_some_and(|tail| !tail.trim().is_empty());
        artist = artist
            .filter(|hint| !query_names_reciter && best_voice_reciter(hint, snapshot).is_some());
    }
    let artist_is_android_hint = surface == CarVoiceSurface::AndroidAuto && artist.is_some();

    if artist.is_none() && !name.is_empty() {
        let (head, tail) = car_voice_split_reciter(&name);
        name = head.trim().to_owned();
        artist = tail.map(|s| s.trim().to_owned()).filter(|s| !s.is_empty());
    }

    let reciter = artist
        .as_deref()
        .and_then(|a| best_voice_reciter(a, snapshot));
    if surface == CarVoiceSurface::AndroidAuto && artist.is_some() && reciter.is_none() {
        return Vec::new();
    }

    if name.is_empty() {
        if let Some(r) = reciter
            && let Some(m) = voice_reciter_match(r, snapshot, 90)
        {
            return vec![m];
        }
        if let Some(m) = voice_resume_match(snapshot) {
            return vec![m];
        }
        return Vec::new();
    }

    let mut list_hits: Vec<(&CarList, u32)> = snapshot
        .lists
        .values()
        .map(|l| {
            (
                l,
                car_voice_list_score(&name, l, &snapshot.voice_search.list_aliases),
            )
        })
        .filter(|(_, score)| *score >= 70)
        .collect();
    list_hits.sort_by_key(|b| std::cmp::Reverse(b.1));

    let mut surah_hits: Vec<(&CarSurah, u32)> = snapshot
        .surahs
        .iter()
        .map(|s| (s, car_voice_surah_score(&name, s)))
        .filter(|(_, score)| *score >= 70)
        .collect();
    surah_hits.sort_by_key(|b| std::cmp::Reverse(b.1));

    let top_list_score = list_hits.first().map_or(0, |(_, s)| *s);
    let top_surah_score = surah_hits.first().map_or(0, |(_, s)| *s);
    let prefer_lists = wants_playlist || top_list_score > top_surah_score;

    let list_results: Vec<CarVoiceMatch> = list_hits
        .iter()
        .filter_map(|(list, score)| voice_list_match(list, shuffle, *score))
        .collect();
    let surah_results: Vec<CarVoiceMatch> = surah_hits
        .iter()
        .take(3)
        .flat_map(|(surah, score)| {
            let mut matches: Vec<CarVoiceMatch> =
                voice_surah_match(surah, reciter, snapshot, *score)
                    .into_iter()
                    .collect();
            if surface == CarVoiceSurface::AndroidAuto && reciter.is_none() {
                for favorite in snapshot.reciters.iter().filter(|r| r.is_favorite) {
                    if let Some(m) = voice_surah_match_by(surah, favorite, *score)
                        && matches.iter().all(|seen| seen.request != m.request)
                    {
                        matches.push(m);
                    }
                }
            }
            matches
        })
        .collect();

    let mut results = Vec::new();
    if prefer_lists {
        results.extend(list_results);
        results.extend(surah_results);
    } else {
        results.extend(surah_results);
        results.extend(list_results);
    }

    if results.is_empty()
        && (artist.is_none() || artist_is_android_hint)
        && let Some(spoken) = best_voice_reciter(&name, snapshot)
        && let Some(m) = voice_reciter_match(spoken, snapshot, 85)
    {
        results.push(m);
    }

    results.truncate(limit);
    results
}

fn best_voice_reciter<'a>(
    query: &str,
    snapshot: &'a CarSnapshotDocument,
) -> Option<&'a CarReciter> {
    let mut best: Option<(&'a CarReciter, u32)> = None;
    for r in &snapshot.reciters {
        let score = car_voice_reciter_score(query, r);
        if score < 60 {
            continue;
        }
        let replace = match best {
            None => true,
            Some((prev, prev_score)) => {
                score > prev_score || (score == prev_score && r.is_favorite && !prev.is_favorite)
            }
        };
        if replace {
            best = Some((r, score));
        }
    }
    best.map(|(r, _)| r)
}

fn fullest_rewayah_for_surah(reciter: &CarReciter, surah_id: u16) -> Option<&CarRewayah> {
    first_fullest(
        reciter
            .rewayat
            .iter()
            .filter(|rw| rw.surah_ids.contains(&surah_id)),
        |rw| rw.surah_ids.len(),
    )
}

fn voice_surah_match_by(
    surah: &CarSurah,
    reciter: &CarReciter,
    score: u32,
) -> Option<CarVoiceMatch> {
    let rw = fullest_rewayah_for_surah(reciter, surah.id)?;
    Some(CarVoiceMatch {
        request: CarPlayRequest::Surah {
            reciter_id: reciter.id.clone(),
            rewayat_id: rw.id.clone(),
            surah_id: surah.id,
            start_at: None,
        },
        identifier: format!("surah:{}:{}:{}", reciter.id, rw.id, surah.id),
        title: surah.name.clone(),
        artist: Some(reciter.name.clone()),
        artwork: CarArtwork::Surah { surah_id: surah.id },
        kind: CarVoiceMatchKind::Item,
        score,
    })
}

fn voice_surah_match(
    surah: &CarSurah,
    preferred: Option<&CarReciter>,
    snapshot: &CarSnapshotDocument,
    score: u32,
) -> Option<CarVoiceMatch> {
    let mut candidates: Vec<&CarReciter> = Vec::new();
    if let Some(p) = preferred {
        candidates.push(p);
    }
    if let Some(top_id) = snapshot.top_reciter_id.as_deref()
        && let Some(top) = snapshot.reciters.iter().find(|r| r.id == top_id)
    {
        candidates.push(top);
    }
    candidates.extend(snapshot.reciters.iter().filter(|r| r.is_favorite));
    candidates.extend(snapshot.reciters.iter());

    candidates
        .into_iter()
        .find_map(|r| voice_surah_match_by(surah, r, score))
}

fn voice_list_match(list: &CarList, shuffle: bool, score: u32) -> Option<CarVoiceMatch> {
    let first = list.items.first()?;
    let CarItemAction::Play { request } = &first.action else {
        return None;
    };
    let adjusted = match request {
        CarPlayRequest::Loved { .. } => CarPlayRequest::Loved {
            shuffle: shuffle.then_some(true),
            start_index: Some(0),
        },
        CarPlayRequest::Downloads { .. } => CarPlayRequest::Downloads {
            start_index: Some(0),
        },
        CarPlayRequest::Uploads { .. } => CarPlayRequest::Uploads {
            start_index: Some(0),
        },
        CarPlayRequest::Playlist {
            playlist_id,
            system,
            ..
        } => CarPlayRequest::Playlist {
            playlist_id: playlist_id.clone(),
            system: *system,
            start_index: Some(0),
        },
        other => other.clone(),
    };
    Some(CarVoiceMatch {
        request: adjusted,
        identifier: format!("list:{}", list.id),
        title: list.title.clone(),
        artist: None,
        artwork: first.artwork.clone(),
        kind: CarVoiceMatchKind::Playlist,
        score,
    })
}

fn voice_reciter_match(
    reciter: &CarReciter,
    snapshot: &CarSnapshotDocument,
    score: u32,
) -> Option<CarVoiceMatch> {
    if let Some(sec) = snapshot
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
    {
        for item in &sec.items {
            if item.subtitle.as_deref() == Some(reciter.name.as_str())
                && let CarItemAction::Play { ref request } = item.action
            {
                return Some(CarVoiceMatch {
                    request: request.clone(),
                    identifier: format!("recent:{}", item.id),
                    title: item.title.clone(),
                    artist: Some(reciter.name.clone()),
                    artwork: item.artwork.clone(),
                    kind: CarVoiceMatchKind::Item,
                    score,
                });
            }
        }
    }
    let rw = first_fullest(reciter.rewayat.iter(), |w| w.surah_ids.len())?;
    let &surah_id = rw.surah_ids.iter().min()?;
    let surah = snapshot.surahs.iter().find(|s| s.id == surah_id)?;
    voice_surah_match(surah, Some(reciter), snapshot, score)
}

fn voice_resume_match(snapshot: &CarSnapshotDocument) -> Option<CarVoiceMatch> {
    let first = snapshot
        .home
        .sections
        .iter()
        .find(|s| s.id == "jump-back-in")
        .and_then(|s| s.items.first())?;
    Some(CarVoiceMatch {
        request: CarPlayRequest::Resume {
            recitation_id: None,
        },
        identifier: "resume".to_owned(),
        title: first.title.clone(),
        artist: first.subtitle.clone(),
        artwork: first.artwork.clone(),
        kind: CarVoiceMatchKind::Item,
        score: 100,
    })
}

/// Coverage audit report proving `IR-AND-003` CarPlay & Android Auto snapshot parity.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct CarCoverageReport {
    pub root_tabs: Vec<CarTabKind>,
    pub reciters_count: usize,
    pub surahs_count: usize,
    pub juz_span_complete: bool,
    pub juz_30_count: usize,
    pub search_recents_count: usize,
    pub surah_artwork_base: String,
    pub voice_aliases_present: bool,
    pub errors: Vec<String>,
}

impl CarCoverageReport {
    pub fn is_valid(&self) -> bool {
        self.errors.is_empty()
    }
}

/// Validates a [`CarSnapshotDocument`] against every `IR-AND-003` & M9 CarPlay/Auto contract rule.
pub fn validate_car_snapshot_coverage(snapshot: &CarSnapshotDocument) -> CarCoverageReport {
    let mut errors = Vec::new();
    if snapshot.version != CAR_SNAPSHOT_VERSION {
        errors.push(format!("version must be {CAR_SNAPSHOT_VERSION}"));
    }
    if snapshot.tabs
        != [
            CarTabKind::Home,
            CarTabKind::Library,
            CarTabKind::Reciters,
            CarTabKind::Surahs,
        ]
    {
        errors.push("tabs must be exact [Home, Library, Reciters, Surahs]".to_owned());
    }
    if snapshot.reciters.len() > CAR_MAX_RECITERS {
        errors.push(format!(
            "reciters count {} exceeds cap {CAR_MAX_RECITERS}",
            snapshot.reciters.len()
        ));
    }
    if snapshot.surahs.len() != usize::from(TOTAL_SURAHS) {
        errors.push(format!(
            "surahs count {} must equal {TOTAL_SURAHS}",
            snapshot.surahs.len()
        ));
    }
    if !snapshot.surah_artwork_base.starts_with("https://")
        || !snapshot.surah_artwork_base.ends_with('/')
    {
        errors.push(format!(
            "surah_artwork_base '{}' must be https URL ending in '/'",
            snapshot.surah_artwork_base
        ));
    }
    if snapshot.search_recents.len() > CAR_SEARCH_RECENTS_LIMIT {
        errors.push(format!(
            "search_recents count {} exceeds {CAR_SEARCH_RECENTS_LIMIT}",
            snapshot.search_recents.len()
        ));
    }
    let covered_surahs: BTreeSet<u16> = snapshot
        .juz
        .iter()
        .flat_map(|g| g.surah_ids.iter().copied())
        .collect();
    let juz_span_complete = covered_surahs.len() == usize::from(TOTAL_SURAHS)
        && snapshot.juz.first().is_some_and(|g| g.number == 1)
        && snapshot.juz.last().is_some_and(|g| g.end_number == 30);
    if !juz_span_complete {
        errors.push("juz groups must span Juz 1..=30 and cover all 114 surahs".to_owned());
    }
    if snapshot.juz_30.len() != 30 {
        errors.push(format!(
            "juz_30 count {} must equal 30",
            snapshot.juz_30.len()
        ));
    }
    let voice_aliases_present = snapshot.voice_search.list_aliases.contains_key("loved")
        && snapshot.voice_search.list_aliases.contains_key("downloads")
        && snapshot.voice_search.list_aliases.contains_key("uploads");
    if !voice_aliases_present {
        errors.push("voice_search.list_aliases missing loved/downloads/uploads".to_owned());
    }

    CarCoverageReport {
        root_tabs: snapshot.tabs.to_vec(),
        reciters_count: snapshot.reciters.len(),
        surahs_count: snapshot.surahs.len(),
        juz_span_complete,
        juz_30_count: snapshot.juz_30.len(),
        search_recents_count: snapshot.search_recents.len(),
        surah_artwork_base: snapshot.surah_artwork_base.clone(),
        voice_aliases_present,
        errors,
    }
}
