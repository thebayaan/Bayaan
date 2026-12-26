//! `WhatsNewOnboarding` pages, semantic version parsing and launch gating.

use serde::{Deserialize, Serialize};
use std::cmp::Ordering;

// ── WhatsNewOnboarding: 21 Pages (14 First-Launch + 7 Update-Only) & Semver Gating ──

pub const WHATS_NEW_TOTAL_PAGES: usize = 21;
pub const WHATS_NEW_FIRST_LAUNCH_PAGES: usize = 14;
pub const WHATS_NEW_UPDATE_ONLY_PAGES: usize = 7;

/// Persistence key storing the last seen version string (`utils/versionUtils.ts:6`).
pub const LAST_SEEN_VERSION_STORAGE_KEY: &str = "@bayaan_last_seen_version";

/// Delay before presenting `WhatsNewModal` on launch (`WhatsNewOnboarding/index.tsx`).
pub const WHATS_NEW_PRESENTATION_DELAY_MS: u64 = 800;

/// Static specification for one `WhatsNewOnboarding` page (`data/onboardingPages.ts:31-222`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct WhatsNewPageSpec {
    pub id: &'static str,
    pub min_version: &'static str,
    pub update_only: bool,
    pub icon: &'static str,
    pub is_custom_icon: bool,
    pub custom_icon_name: Option<&'static str>,
    pub gradient_colors: Option<(&'static str, &'static str)>,
    pub title_i18n_key: &'static str,
    pub subtitle_i18n_key: Option<&'static str>,
    pub description_i18n_key: &'static str,
    pub interpolates_app_name: bool,
}

/// All 21 `WhatsNewOnboarding` pages (`14` first-launch + `7` update-only) in exact
/// `data/onboardingPages.ts` order.
pub const WHATS_NEW_PAGES: [WhatsNewPageSpec; WHATS_NEW_TOTAL_PAGES] = [
    WhatsNewPageSpec {
        id: "welcome",
        min_version: "2.0",
        update_only: false,
        icon: "app-icon",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: None,
        title_i18n_key: "content:onboarding.welcome.title",
        subtitle_i18n_key: Some("content:onboarding.welcome.subtitle"),
        description_i18n_key: "content:onboarding.welcome.description",
        interpolates_app_name: true,
    },
    WhatsNewPageSpec {
        id: "mushaf",
        min_version: "2.0",
        update_only: false,
        icon: "book-outline",
        is_custom_icon: true,
        custom_icon_name: Some("QuranIcon"),
        gradient_colors: Some(("#3B82F6", "#1D4ED8")),
        title_i18n_key: "content:onboarding.mushaf.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.mushaf.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "highlighting",
        min_version: "2.0",
        update_only: false,
        icon: "locate-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#8B5CF6", "#6D28D9")),
        title_i18n_key: "content:onboarding.highlighting.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.highlighting.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "memorize",
        min_version: "2.0",
        update_only: false,
        icon: "repeat-outline",
        is_custom_icon: true,
        custom_icon_name: Some("RepeatIcon"),
        gradient_colors: Some(("#6366F1", "#4338CA")),
        title_i18n_key: "content:onboarding.memorize.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.memorize.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "uploads",
        min_version: "2.0",
        update_only: false,
        icon: "cloud-upload-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#06B6D4", "#0891B2")),
        title_i18n_key: "content:onboarding.uploads.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.uploads.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "ambient",
        min_version: "2.0",
        update_only: false,
        icon: "leaf-outline",
        is_custom_icon: true,
        custom_icon_name: Some("AmbientIcon"),
        gradient_colors: Some(("#10B981", "#059669")),
        title_i18n_key: "content:onboarding.ambient.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.ambient.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "verse-interactions",
        min_version: "2.0",
        update_only: false,
        icon: "bookmark-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#F59E0B", "#D97706")),
        title_i18n_key: "content:onboarding.verseInteractions.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.verseInteractions.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "adhkar",
        min_version: "2.0",
        update_only: false,
        icon: "flower-outline",
        is_custom_icon: true,
        custom_icon_name: Some("TasbihIcon"),
        gradient_colors: Some(("#EC4899", "#DB2777")),
        title_i18n_key: "content:onboarding.adhkar.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.adhkar.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "wbw",
        min_version: "2.1",
        update_only: false,
        icon: "text-outline",
        is_custom_icon: true,
        custom_icon_name: Some("BreakdownIcon"),
        gradient_colors: Some(("#0EA5E9", "#0284C7")),
        title_i18n_key: "content:onboarding.wbw.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.wbw.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "translations",
        min_version: "2.1",
        update_only: false,
        icon: "language-outline",
        is_custom_icon: true,
        custom_icon_name: Some("StackedVolumesIcon"),
        gradient_colors: Some(("#A855F7", "#7C3AED")),
        title_i18n_key: "content:onboarding.translations.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.translations.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "themes",
        min_version: "2.1",
        update_only: false,
        icon: "color-palette-outline",
        is_custom_icon: true,
        custom_icon_name: Some("GroupedLinesIcon"),
        gradient_colors: Some(("#F43F5E", "#E11D48")),
        title_i18n_key: "content:onboarding.themes.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.themes.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "indopak",
        min_version: "2.1",
        update_only: false,
        icon: "globe-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#22D3EE", "#06B6D4")),
        title_i18n_key: "content:onboarding.indopak.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.indopak.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "widgets",
        min_version: "2.3",
        update_only: true,
        icon: "grid-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#3B82F6", "#4F46E5")),
        title_i18n_key: "content:onboarding.widgets.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.widgets.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "carplay",
        min_version: "2.3",
        update_only: true,
        icon: "car-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#EF4444", "#B91C1C")),
        title_i18n_key: "content:onboarding.carplay.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.carplay.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "arabic",
        min_version: "2.3",
        update_only: true,
        icon: "language-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#10B981", "#047857")),
        title_i18n_key: "content:onboarding.arabic.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.arabic.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "adhkar-playback",
        min_version: "2.3",
        update_only: true,
        icon: "headset-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#EC4899", "#BE185D")),
        title_i18n_key: "content:onboarding.adhkarPlayback.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.adhkarPlayback.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "mushaf-1440",
        min_version: "2.3",
        update_only: true,
        icon: "book-outline",
        is_custom_icon: true,
        custom_icon_name: Some("MushafiIcon"),
        gradient_colors: Some(("#CA8A04", "#854D0E")),
        title_i18n_key: "content:onboarding.mushaf1440.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.mushaf1440.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "search",
        min_version: "2.3",
        update_only: true,
        icon: "search-outline",
        is_custom_icon: false,
        custom_icon_name: None,
        gradient_colors: Some(("#8B5CF6", "#5B21B6")),
        title_i18n_key: "content:onboarding.search.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.search.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "ipad",
        min_version: "2.3",
        update_only: true,
        icon: "tablet-landscape-outline",
        is_custom_icon: true,
        custom_icon_name: Some("DualPagesIcon"),
        gradient_colors: Some(("#64748B", "#334155")),
        title_i18n_key: "content:onboarding.ipad.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.ipad.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "downloads",
        min_version: "1.3",
        update_only: false,
        icon: "download-outline",
        is_custom_icon: true,
        custom_icon_name: Some("DownloadIcon"),
        gradient_colors: Some(("#14B8A6", "#0D9488")),
        title_i18n_key: "content:onboarding.downloads.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.downloads.description",
        interpolates_app_name: false,
    },
    WhatsNewPageSpec {
        id: "playlists",
        min_version: "1.3",
        update_only: false,
        icon: "list-outline",
        is_custom_icon: true,
        custom_icon_name: Some("PlaylistIcon"),
        gradient_colors: Some(("#F97316", "#EA580C")),
        title_i18n_key: "content:onboarding.playlists.title",
        subtitle_i18n_key: None,
        description_i18n_key: "content:onboarding.playlists.description",
        interpolates_app_name: false,
    },
];

/// Parsed 3-part normalized semantic version (`major.minor.patch`, padding `"2.3"` -> `2.3.0`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize)]
pub struct SemVer {
    pub major: u64,
    pub minor: u64,
    pub patch: u64,
}

/// Normalizes and parses a version string like `"2.3"`, `"v2.3.1"`, or `"1.3"` into [`SemVer`].
pub fn parse_normalized_semver(raw: &str) -> Option<SemVer> {
    let trimmed = raw.trim().trim_start_matches(['v', 'V']);
    if trimmed.is_empty() {
        return None;
    }
    let core = trimmed.split(['-', '+']).next().unwrap_or(trimmed).trim();
    let mut parts = core.split('.');
    let major = parts.next()?.parse::<u64>().ok()?;
    let minor = match parts.next() {
        Some(p) => p.parse::<u64>().ok()?,
        None => 0,
    };
    let patch = match parts.next() {
        Some(p) => p.parse::<u64>().ok()?,
        None => 0,
    };
    if parts.next().is_some() {
        return None;
    }
    Some(SemVer {
        major,
        minor,
        patch,
    })
}

/// Returns `true` when `current_version` is a minor or major upgrade over `last_version`
/// (`utils/versionUtils.ts:51-71`: patch-only increments like `2.2.0 -> 2.2.1` return `false`).
pub fn is_minor_or_major_update(last_version: &str, current_version: &str) -> bool {
    match (
        parse_normalized_semver(last_version),
        parse_normalized_semver(current_version),
    ) {
        (Some(last), Some(curr)) => {
            curr.major > last.major || (curr.major == last.major && curr.minor > last.minor)
        }
        _ => last_version.trim() != current_version.trim(),
    }
}

/// Outcome of launch-time `WhatsNewModal` version gating (`utils/versionUtils.ts:77-113`).
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum WhatsNewLaunchDecision {
    /// Present `WhatsNewModal` with these ordered pages.
    ShowModal {
        pages: Vec<&'static WhatsNewPageSpec>,
    },
    /// Patch-only update: silently record `current_version` to `@bayaan_last_seen_version` without UI.
    SilentMarkSeen,
    /// Same version, downgrade, or zero matching pages: do nothing.
    DoNotShow,
}

/// Filters the 21 [`WHATS_NEW_PAGES`] using exact `utils/versionUtils.ts::filterPagesByVersion` rules:
/// - Fresh install (`None`): returns all 14 pages with `update_only == false`.
/// - Upgrade (`Some(last_seen)`): returns pages with `min_version > last_seen`, including `update_only: true`.
pub fn filter_whats_new_pages(last_seen_version: Option<&str>) -> Vec<&'static WhatsNewPageSpec> {
    let Some(last_seen) = last_seen_version.map(str::trim).filter(|s| !s.is_empty()) else {
        return WHATS_NEW_PAGES
            .iter()
            .filter(|page| !page.update_only)
            .collect();
    };
    let Some(last_ver) = parse_normalized_semver(last_seen) else {
        return Vec::new();
    };
    WHATS_NEW_PAGES
        .iter()
        .filter(|page| parse_normalized_semver(page.min_version).is_some_and(|v| v > last_ver))
        .collect()
}

/// Evaluates whether `WhatsNewModal` should display on launch for `(last_seen_version, current_version)`.
pub fn evaluate_whats_new_launch(
    last_seen_version: Option<&str>,
    current_version: &str,
) -> WhatsNewLaunchDecision {
    let Some(last_seen) = last_seen_version.map(str::trim).filter(|s| !s.is_empty()) else {
        let pages = filter_whats_new_pages(None);
        return if pages.is_empty() {
            WhatsNewLaunchDecision::DoNotShow
        } else {
            WhatsNewLaunchDecision::ShowModal { pages }
        };
    };

    let (Some(last_ver), Some(curr_ver)) = (
        parse_normalized_semver(last_seen),
        parse_normalized_semver(current_version),
    ) else {
        return WhatsNewLaunchDecision::DoNotShow;
    };

    if curr_ver <= last_ver {
        return WhatsNewLaunchDecision::DoNotShow;
    }

    if !is_minor_or_major_update(last_seen, current_version) {
        return WhatsNewLaunchDecision::SilentMarkSeen;
    }

    let pages = filter_whats_new_pages(Some(last_seen));
    if pages.is_empty() {
        WhatsNewLaunchDecision::DoNotShow
    } else {
        WhatsNewLaunchDecision::ShowModal { pages }
    }
}

/// Compares two semantic version strings by normalized `(major, minor, patch)`.
pub fn compare_semver(a: &str, b: &str) -> Option<Ordering> {
    Some(parse_normalized_semver(a)?.cmp(&parse_normalized_semver(b)?))
}
