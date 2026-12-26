//! Settings subpage routes, About screen keys and the iPad Split-View state machine.

use serde::{Deserialize, Serialize};

// ── Settings Layout, About Screen Keys & iPad Split-View State Machine (`settingsItems.ts`, `about.tsx`) ──

pub const SETTINGS_SPLIT_MIN_WIDTH: u32 = 900;
pub const SETTINGS_LIST_WIDTH: u32 = 340;
pub const SETTINGS_PAGE_MAX_WIDTH: u32 = 640;
pub const SETTINGS_DEFAULT_ROUTE: &str = "mushaf-settings";

/// All 10 Settings subpage route names (`app/(tabs)/(d.settings)/_layout.tsx`).
pub const SETTINGS_SUBPAGE_ROUTES: [&str; 10] = [
    "about",
    "credits",
    "default-reciter",
    "language",
    "mushaf-settings",
    "reading-theme",
    "reciter-choice",
    "storage",
    "translations",
    "whats-new",
];

/// Ordered 7 Feature card keys rendered on `Settings -> About Bayaan` (`about.tsx:15-23`).
pub const ABOUT_FEATURE_KEYS: [&str; 7] = [
    "offlineDownloads",
    "customPlaylists",
    "browseByJuz",
    "audioControls",
    "highQualityAudio",
    "curatedCollections",
    "personalization",
];

/// Ordered 5 Coming Soon card keys rendered on `Settings -> About Bayaan` (`about.tsx:27-33`).
pub const ABOUT_COMING_SOON_KEYS: [&str; 5] = [
    "translations",
    "wordByWord",
    "bookmarking",
    "learningTools",
    "community",
];

/// Split-view navigation action returned by [`plan_settings_split_nav`] (`settingsItems.ts:290-319`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum SettingsSplitNavAction {
    None,
    Home,
    Push { route_name: String },
    Replace { route_name: String },
    Reset { route_name: String },
}

fn nested_parent_route(route: &str) -> Option<&'static str> {
    match route {
        "reading-theme" => Some("mushaf-settings"),
        _ => None,
    }
}

/// Resolves which Settings list row should appear selected while `current` is on screen
/// (`components/settings/settingsItems.ts:283-288`).
pub fn selected_settings_route(current: &str) -> &str {
    if current == "index" {
        return SETTINGS_DEFAULT_ROUTE;
    }
    nested_parent_route(current).unwrap_or(current)
}

/// Evaluates the iPad Split-View navigation state machine when picking `target` while on `current`
/// (`components/settings/settingsItems.ts:302-319`).
pub fn plan_settings_split_nav(target: &str, current: &str) -> SettingsSplitNavAction {
    let is_nested = nested_parent_route(current).is_some();
    if selected_settings_route(current) == target && !is_nested {
        return SettingsSplitNavAction::None;
    }
    if target == SETTINGS_DEFAULT_ROUTE {
        return SettingsSplitNavAction::Home;
    }
    if current == "index" {
        return SettingsSplitNavAction::Push {
            route_name: target.to_owned(),
        };
    }
    if is_nested {
        return SettingsSplitNavAction::Reset {
            route_name: target.to_owned(),
        };
    }
    SettingsSplitNavAction::Replace {
        route_name: target.to_owned(),
    }
}

/// Returns `true` when iPad Split-View Settings should activate (`is_tablet && width_pt >= 900`).
pub const fn is_settings_split_view_active(is_tablet: bool, width_pt: u32) -> bool {
    is_tablet && width_pt >= SETTINGS_SPLIT_MIN_WIDTH
}
