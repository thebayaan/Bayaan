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

use bayaan_db::{TasbihOp, UserDb, UserUploadType, parse_share_extension_handoff_url};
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
use crate::catalog_data::system_playlist_by_id;

#[path = "widget_car_planner/adhkar_session.rs"]
mod adhkar_session;
#[path = "widget_car_planner/car_inputs.rs"]
mod car_inputs;
#[path = "widget_car_planner/car_recents.rs"]
mod car_recents;
#[path = "widget_car_planner/car_snapshot.rs"]
mod car_snapshot;
#[path = "widget_car_planner/car_types.rs"]
mod car_types;
#[path = "widget_car_planner/car_voice_search.rs"]
mod car_voice_search;
#[path = "widget_car_planner/car_voice_text.rs"]
mod car_voice_text;
#[path = "widget_car_planner/deep_link.rs"]
mod deep_link;
#[path = "widget_car_planner/deep_link_parse.rs"]
mod deep_link_parse;
#[path = "widget_car_planner/shell_tabs.rs"]
mod shell_tabs;
#[path = "widget_car_planner/tasbeeh.rs"]
mod tasbeeh;
#[path = "widget_car_planner/widget_builders.rs"]
mod widget_builders;
#[path = "widget_car_planner/widget_bundle.rs"]
mod widget_bundle;
#[path = "widget_car_planner/widget_commands.rs"]
mod widget_commands;
#[path = "widget_car_planner/widget_documents.rs"]
mod widget_documents;
#[path = "widget_car_planner/widget_inputs.rs"]
mod widget_inputs;
#[path = "widget_car_planner/widget_selection.rs"]
mod widget_selection;
#[path = "widget_car_planner/widget_states.rs"]
mod widget_states;

pub use adhkar_session::*;
pub use car_inputs::*;
pub use car_recents::*;
pub use car_snapshot::*;
pub use car_types::*;
pub use car_voice_search::*;
pub use car_voice_text::*;
pub use deep_link::*;
use deep_link_parse::*;
pub use shell_tabs::*;
pub use tasbeeh::*;
pub use widget_builders::*;
pub use widget_bundle::*;
pub use widget_commands::*;
pub use widget_documents::*;
pub use widget_inputs::*;
pub use widget_selection::*;
pub use widget_states::*;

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
