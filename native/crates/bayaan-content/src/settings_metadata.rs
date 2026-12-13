//! Portable M8 Settings, Credits, Changelog, WhatsNewOnboarding, External Links,
//! iPad Split-View Navigation, and Privacy/Analytics Metadata (single source of truth for iOS & Android).
//!
//! Mirrors `origin/develop@e7495f2e` verbatim:
//! - 6 Credits sections / 26 items (`app/(tabs)/(d.settings)/credits.tsx`)
//! - 5 Changelog releases `v2.3`..`v1.3` (`data/changelog.json`, pinned by SHA-256)
//! - 21 `WhatsNewOnboarding` pages (`14` first-launch + `7` update-only, `data/onboardingPages.ts`)
//!   with exact semver gating (`utils/versionUtils.ts`)
//! - 6 External Links (`components/settings/settingsItems.ts`, `config/branding.js`, `utils/reviewUtils.ts`)
//! - Privacy & Analytics consent state machine (PostHog opt-out default post-hydration,
//!   pre-hydration fail-closed, Sentry post-hydration fail-closed)
//! - iPad Split-View navigation state machine (`SETTINGS_SPLIT_MIN_WIDTH = 900`, `340pt` list, `640pt` cap)
//! - About screen feature & coming-soon section keys (`app/(tabs)/(d.settings)/about.tsx`)

use std::cmp::Ordering;

use bayaan_models::{BayaanError, BayaanResult};
use serde::{Deserialize, Serialize};

// ── Brand & External Link Constants (`config/branding.js`, `settingsItems.ts`, `reviewUtils.ts`) ──

pub const BAYAAN_APP_NAME: &str = "Bayaan";
pub const BAYAAN_APP_SLUG: &str = "Bayaan";
pub const BAYAAN_URL_SCHEME: &str = "bayaan";
pub const BAYAAN_IOS_BUNDLE_ID: &str = "com.bayaan.app";
pub const BAYAAN_ANDROID_BUNDLE_ID: &str = "com.bayaan.app";
pub const BAYAAN_APP_STORE_ID: &str = "6648769980";
pub const BAYAAN_SUPPORT_URL: &str = "https://thebayaan.com/support";
pub const BAYAAN_TERMS_URL: &str = "https://thebayaan.com/terms";
pub const BAYAAN_PRIVACY_URL: &str = "https://thebayaan.com/privacy";
pub const BAYAAN_GITHUB_URL: &str = "https://github.com/thebayaan/Bayaan";
pub const BAYAAN_SHARE_BASE_URL: &str = "https://app.thebayaan.com";

pub const BAYAAN_IOS_REVIEW_URL: &str =
    "https://apps.apple.com/app/id6648769980?action=write-review";
pub const BAYAAN_IOS_STORE_FALLBACK_URL: &str = "https://apps.apple.com/app/id6648769980";
pub const BAYAAN_ANDROID_REVIEW_URL: &str =
    "market://details?id=com.bayaan.app&showAllReviews=true";
pub const BAYAAN_ANDROID_STORE_FALLBACK_URL: &str =
    "https://play.google.com/store/apps/details?id=com.bayaan.app";

/// Persistence key storing `'true'` once the user taps Write a Review (`utils/reviewUtils.ts`).
pub const HAS_RATED_STORAGE_KEY: &str = "@Bayaan:hasRated";

/// Exact number of external link rows in Settings (`settingsItems.ts:29-38`).
pub const SETTINGS_EXTERNAL_LINKS_COUNT: usize = 6;

/// Target platform used when resolving store review URLs and platform-specific gates.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum TargetPlatform {
    Ios,
    Android,
}

/// Canonical 6 external link action types in Settings (`components/settings/settingsItems.ts:29-38`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum ExternalLinkKind {
    RateApp,
    FeatureRequest,
    Support,
    Github,
    Terms,
    Privacy,
}

/// Static specification for one of the 6 external Settings links.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ExternalLinkSpec {
    pub id: &'static str,
    pub kind: ExternalLinkKind,
    pub title_i18n_key: &'static str,
    pub description_i18n_key: &'static str,
    pub ios_primary_url: &'static str,
    pub ios_fallback_url: Option<&'static str>,
    pub android_primary_url: &'static str,
    pub android_fallback_url: Option<&'static str>,
    /// True only for `rateApp`, which persists `@Bayaan:hasRated = "true"` BEFORE opening the store URL.
    pub marks_as_rated_before_open: bool,
    /// Optional fork branding gate under which the row is omitted when absent.
    pub conditional_gate: Option<&'static str>,
}

/// All 6 external Settings links in canonical Settings display order.
pub const SETTINGS_EXTERNAL_LINKS: [ExternalLinkSpec; SETTINGS_EXTERNAL_LINKS_COUNT] = [
    ExternalLinkSpec {
        id: "rateApp",
        kind: ExternalLinkKind::RateApp,
        title_i18n_key: "settings:index.items.rateApp.title",
        description_i18n_key: "settings:index.items.rateApp.description",
        ios_primary_url: BAYAAN_IOS_REVIEW_URL,
        ios_fallback_url: Some(BAYAAN_IOS_STORE_FALLBACK_URL),
        android_primary_url: BAYAAN_ANDROID_REVIEW_URL,
        android_fallback_url: Some(BAYAAN_ANDROID_STORE_FALLBACK_URL),
        marks_as_rated_before_open: true,
        conditional_gate: Some("branding.appStoreId (iOS only)"),
    },
    ExternalLinkSpec {
        id: "featureRequest",
        kind: ExternalLinkKind::FeatureRequest,
        title_i18n_key: "settings:index.items.featureRequest.title",
        description_i18n_key: "settings:index.items.featureRequest.description",
        ios_primary_url: BAYAAN_SUPPORT_URL,
        ios_fallback_url: None,
        android_primary_url: BAYAAN_SUPPORT_URL,
        android_fallback_url: None,
        marks_as_rated_before_open: false,
        conditional_gate: None,
    },
    ExternalLinkSpec {
        id: "support",
        kind: ExternalLinkKind::Support,
        title_i18n_key: "settings:index.items.support.title",
        description_i18n_key: "settings:index.items.support.description",
        ios_primary_url: BAYAAN_SUPPORT_URL,
        ios_fallback_url: None,
        android_primary_url: BAYAAN_SUPPORT_URL,
        android_fallback_url: None,
        marks_as_rated_before_open: false,
        conditional_gate: None,
    },
    ExternalLinkSpec {
        id: "github",
        kind: ExternalLinkKind::Github,
        title_i18n_key: "settings:index.items.github.title",
        description_i18n_key: "settings:index.items.github.description",
        ios_primary_url: BAYAAN_GITHUB_URL,
        ios_fallback_url: None,
        android_primary_url: BAYAAN_GITHUB_URL,
        android_fallback_url: None,
        marks_as_rated_before_open: false,
        conditional_gate: Some("branding.githubUrl"),
    },
    ExternalLinkSpec {
        id: "terms",
        kind: ExternalLinkKind::Terms,
        title_i18n_key: "settings:index.items.terms.title",
        description_i18n_key: "settings:index.items.terms.description",
        ios_primary_url: BAYAAN_TERMS_URL,
        ios_fallback_url: None,
        android_primary_url: BAYAAN_TERMS_URL,
        android_fallback_url: None,
        marks_as_rated_before_open: false,
        conditional_gate: None,
    },
    ExternalLinkSpec {
        id: "privacy",
        kind: ExternalLinkKind::Privacy,
        title_i18n_key: "settings:index.items.privacy.title",
        description_i18n_key: "settings:index.items.privacy.description",
        ios_primary_url: BAYAAN_PRIVACY_URL,
        ios_fallback_url: None,
        android_primary_url: BAYAAN_PRIVACY_URL,
        android_fallback_url: None,
        marks_as_rated_before_open: false,
        conditional_gate: None,
    },
];

/// Looks up one of the 6 external Settings links by its canonical item type ID.
pub fn external_link_by_id(id: &str) -> Option<&'static ExternalLinkSpec> {
    SETTINGS_EXTERNAL_LINKS.iter().find(|link| link.id == id)
}

/// Returns `true` when `item_type` is one of the 6 external Settings links (`settingsItems.ts:29-38`).
pub fn is_external_settings_item(item_type: &str) -> bool {
    external_link_by_id(item_type).is_some()
}

/// Resolves `(primary_url, fallback_url)` for `kind` on `platform`.
pub fn resolve_external_link_urls(
    kind: ExternalLinkKind,
    platform: TargetPlatform,
) -> (&'static str, Option<&'static str>) {
    let spec = match kind {
        ExternalLinkKind::RateApp => &SETTINGS_EXTERNAL_LINKS[0],
        ExternalLinkKind::FeatureRequest => &SETTINGS_EXTERNAL_LINKS[1],
        ExternalLinkKind::Support => &SETTINGS_EXTERNAL_LINKS[2],
        ExternalLinkKind::Github => &SETTINGS_EXTERNAL_LINKS[3],
        ExternalLinkKind::Terms => &SETTINGS_EXTERNAL_LINKS[4],
        ExternalLinkKind::Privacy => &SETTINGS_EXTERNAL_LINKS[5],
    };
    match platform {
        TargetPlatform::Ios => (spec.ios_primary_url, spec.ios_fallback_url),
        TargetPlatform::Android => (spec.android_primary_url, spec.android_fallback_url),
    }
}

/// Matches `utils/reviewUtils.ts::canOpenAppStoreForReview`: true on Android, or on iOS when
/// `app_store_id` is present and non-empty.
pub fn can_open_app_store_for_review(platform: TargetPlatform, app_store_id: Option<&str>) -> bool {
    match platform {
        TargetPlatform::Android => true,
        TargetPlatform::Ios => app_store_id.is_some_and(|id| !id.trim().is_empty()),
    }
}

// ── Credits: 6 Sections / 26 Items (`app/(tabs)/(d.settings)/credits.tsx`) ──

pub const CREDITS_SECTION_COUNT: usize = 6;
pub const CREDITS_ITEM_COUNT: usize = 26;

/// Title representation for a Credit row: either a fixed brand/organization literal or an i18n key.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum CreditTitle {
    Literal(&'static str),
    I18nKey(&'static str),
}

/// Static specification for one Credits acknowledgment item (`credits.tsx:34-198`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CreditItemSpec {
    pub title: CreditTitle,
    pub description_i18n_key: &'static str,
    pub link: Option<&'static str>,
    /// True when Arabic digit post-processing MUST be disabled (`postProcess: []`) so license
    /// versions (`CC BY 4.0`, `CC BY-SA 4.0`, Tanzil URI) retain Latin digits.
    pub preserve_latin_digits: bool,
    /// True when the description template interpolates `{{appName}}`.
    pub interpolates_app_name: bool,
    /// True when the description template interpolates `{{supportUrl}}`.
    pub interpolates_support_url: bool,
}

/// Static specification for one Credits section.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CreditSectionSpec {
    pub id: &'static str,
    pub section_i18n_key: &'static str,
    pub items: &'static [CreditItemSpec],
}

const QURAN_DATA_CREDITS: [CreditItemSpec; 8] = [
    CreditItemSpec {
        title: CreditTitle::Literal("Quranic Universal Library"),
        description_i18n_key: "settings:credits.items.qul",
        link: Some("https://qul.tarteel.ai"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Quran Foundation API"),
        description_i18n_key: "settings:credits.items.quranFoundation",
        link: Some("https://api-docs.quran.foundation"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.kfgqpcTitle"),
        description_i18n_key: "settings:credits.items.kfgqpc",
        link: Some("https://qurancomplex.gov.sa"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("The Quranic Treebank"),
        description_i18n_key: "settings:credits.items.quranicTreebank",
        link: Some("https://github.com/NoorBayan/Quranic"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Quranic Arabic Corpus"),
        description_i18n_key: "settings:credits.items.quranicCorpus",
        link: Some("https://corpus.quran.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("MASAQ"),
        description_i18n_key: "settings:credits.items.masaq",
        link: Some("https://data.mendeley.com/datasets/9yvrzxktmr/5"),
        preserve_latin_digits: true,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Quranpedia"),
        description_i18n_key: "settings:credits.items.quranpedia",
        link: Some("https://quranpedia.net"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Tanzil Quran Text"),
        description_i18n_key: "settings:credits.items.tanzilText",
        link: Some("https://tanzil.net"),
        preserve_latin_digits: true,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const AUDIO_SOURCE_CREDITS: [CreditItemSpec; 4] = [
    CreditItemSpec {
        title: CreditTitle::Literal("MP3Quran"),
        description_i18n_key: "settings:credits.items.mp3quran",
        link: Some("https://mp3quran.net"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.alafasyTitle"),
        description_i18n_key: "settings:credits.items.alafasy",
        link: Some("http://www.alafasy.tv"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.duraihimTitle"),
        description_i18n_key: "settings:credits.items.duraihim",
        link: Some("https://islamhouse.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.removalTitle"),
        description_i18n_key: "settings:credits.items.removal",
        link: Some(BAYAAN_SUPPORT_URL),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: true,
    },
];

const ADHKAR_SOURCE_CREDITS: [CreditItemSpec; 4] = [
    CreditItemSpec {
        title: CreditTitle::Literal("hisnmuslim.com"),
        description_i18n_key: "settings:credits.items.hisnmuslim",
        link: Some("https://www.hisnmuslim.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Tanzil"),
        description_i18n_key: "settings:credits.items.tanzil",
        link: Some("https://tanzil.net/trans/"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Wikipedia contributors"),
        description_i18n_key: "settings:credits.items.wikipediaNames",
        link: Some("https://creativecommons.org/licenses/by-sa/4.0/"),
        preserve_latin_digits: true,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("fitrahive/dua-dhikr"),
        description_i18n_key: "settings:credits.items.fitrahive",
        link: Some("https://github.com/fitrahive/dua-dhikr"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const DESIGN_RESOURCE_CREDITS: [CreditItemSpec; 4] = [
    CreditItemSpec {
        title: CreditTitle::Literal("SVGRepo"),
        description_i18n_key: "settings:credits.items.svgrepo",
        link: Some("https://www.svgrepo.com"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.manropeTitle"),
        description_i18n_key: "settings:credits.items.manrope",
        link: Some("https://fonts.google.com/specimen/Manrope"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.uthmaniTitle"),
        description_i18n_key: "settings:credits.items.uthmani",
        link: Some("https://qurancomplex.gov.sa"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.quranComTitle"),
        description_i18n_key: "settings:credits.items.quranCom",
        link: Some("https://api-docs.quran.foundation"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const OPEN_SOURCE_CREDITS: [CreditItemSpec; 3] = [
    CreditItemSpec {
        title: CreditTitle::Literal("React Native"),
        description_i18n_key: "settings:credits.items.reactNative",
        link: Some("https://reactnative.dev"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("Expo"),
        description_i18n_key: "settings:credits.items.expo",
        link: Some("https://expo.dev"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::Literal("React Native Reanimated"),
        description_i18n_key: "settings:credits.items.reanimated",
        link: Some("https://docs.swmansion.com/react-native-reanimated/"),
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

const SPECIAL_THANKS_CREDITS: [CreditItemSpec; 3] = [
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.contributorsTitle"),
        description_i18n_key: "settings:credits.items.contributors",
        link: None,
        preserve_latin_digits: false,
        interpolates_app_name: true,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.betaTestersTitle"),
        description_i18n_key: "settings:credits.items.betaTesters",
        link: None,
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
    CreditItemSpec {
        title: CreditTitle::I18nKey("settings:credits.items.communityTitle"),
        description_i18n_key: "settings:credits.items.community",
        link: None,
        preserve_latin_digits: false,
        interpolates_app_name: false,
        interpolates_support_url: false,
    },
];

/// All 6 Credits sections (26 total items) in exact `app/(tabs)/(d.settings)/credits.tsx` order.
pub const CREDITS_SECTIONS: [CreditSectionSpec; CREDITS_SECTION_COUNT] = [
    CreditSectionSpec {
        id: "quranData",
        section_i18n_key: "settings:credits.sections.quranData",
        items: &QURAN_DATA_CREDITS,
    },
    CreditSectionSpec {
        id: "audioSources",
        section_i18n_key: "settings:credits.sections.audioSources",
        items: &AUDIO_SOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "adhkarSources",
        section_i18n_key: "settings:credits.sections.adhkarSources",
        items: &ADHKAR_SOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "designResources",
        section_i18n_key: "settings:credits.sections.designResources",
        items: &DESIGN_RESOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "openSource",
        section_i18n_key: "settings:credits.sections.openSource",
        items: &OPEN_SOURCE_CREDITS,
    },
    CreditSectionSpec {
        id: "specialThanks",
        section_i18n_key: "settings:credits.sections.specialThanks",
        items: &SPECIAL_THANKS_CREDITS,
    },
];

/// Returns all 6 canonical Credits sections.
pub const fn credits_sections() -> &'static [CreditSectionSpec; CREDITS_SECTION_COUNT] {
    &CREDITS_SECTIONS
}

/// Returns the total item count across all 6 Credits sections (`26`).
pub fn total_credits_items() -> usize {
    CREDITS_SECTIONS.iter().map(|s| s.items.len()).sum()
}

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

// ── Changelog: 5 Releases (`v2.3`..`v1.3`) from `data/changelog.json` ──

pub const CHANGELOG_RELEASE_COUNT: usize = 5;

/// Pinned SHA-256 digest of authoritative `origin/develop/data/changelog.json`.
pub const CHANGELOG_JSON_SHA256: &str =
    "806f36b2d55a29ebb604a60459915cbbedd314aa6bff0bbae49b19e7c129ed26";

/// Whether `fullChangelog.technical` is rendered in Settings -> What's New (`ChangelogContent.tsx`).
pub const CHANGELOG_RENDERS_TECHNICAL_SECTION: bool = false;

/// Display section descriptors rendered in Settings -> What's New (`features`, `improvements`, `fixes`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ChangelogSectionDisplaySpec {
    pub key: &'static str,
    pub icon: &'static str,
    pub i18n_key: &'static str,
}

pub const CHANGELOG_DISPLAY_SECTIONS: [ChangelogSectionDisplaySpec; 3] = [
    ChangelogSectionDisplaySpec {
        key: "features",
        icon: "✨",
        i18n_key: "settings:changelog.features",
    },
    ChangelogSectionDisplaySpec {
        key: "improvements",
        icon: "⚡",
        i18n_key: "settings:changelog.improvements",
    },
    ChangelogSectionDisplaySpec {
        key: "fixes",
        icon: "🔧",
        i18n_key: "settings:changelog.fixes",
    },
];

/// Static O(1) summary metadata for each of the 5 releases in `data/changelog.json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ChangelogReleaseSummary {
    pub version: &'static str,
    pub release_date: &'static str,
    pub title: &'static str,
    pub highlight_count: usize,
    pub has_full_changelog: bool,
}

pub const CHANGELOG_RELEASE_SUMMARIES: [ChangelogReleaseSummary; CHANGELOG_RELEASE_COUNT] = [
    ChangelogReleaseSummary {
        version: "2.3",
        release_date: "2026-10-18",
        title: "Wherever You Are",
        highlight_count: 7,
        has_full_changelog: true,
    },
    ChangelogReleaseSummary {
        version: "2.2",
        release_date: "2026-04-22",
        title: "A More Personal Mushaf",
        highlight_count: 5,
        has_full_changelog: true,
    },
    ChangelogReleaseSummary {
        version: "2.1",
        release_date: "2026-03-11",
        title: "Deeper Understanding",
        highlight_count: 4,
        has_full_changelog: false,
    },
    ChangelogReleaseSummary {
        version: "2.0",
        release_date: "2026-02-18",
        title: "A New Chapter",
        highlight_count: 6,
        has_full_changelog: true,
    },
    ChangelogReleaseSummary {
        version: "1.3",
        release_date: "2026-01-13",
        title: "Offline Mode, Playlists & More!",
        highlight_count: 3,
        has_full_changelog: true,
    },
];

/// One highlight card inside a changelog release entry.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChangelogHighlight {
    pub title: String,
    pub description: String,
    pub icon: String,
}

/// Detailed section lists inside `fullChangelog` (`data/changelog.json`).
#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct FullChangelogDetails {
    #[serde(default)]
    pub features: Vec<String>,
    #[serde(default)]
    pub improvements: Vec<String>,
    #[serde(default)]
    pub fixes: Vec<String>,
    #[serde(default)]
    pub technical: Vec<String>,
}

/// One full changelog release entry parsed from [`CHANGELOG_RELEASES_JSON`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChangelogRelease {
    pub version: String,
    #[serde(rename = "releaseDate")]
    pub release_date: String,
    pub title: String,
    #[serde(default)]
    pub highlights: Vec<ChangelogHighlight>,
    #[serde(rename = "fullChangelog", default)]
    pub full_changelog: Option<FullChangelogDetails>,
}

/// Parses and returns all 5 canonical changelog releases (`v2.3`..`v1.3`) from [`CHANGELOG_RELEASES_JSON`].
pub fn changelog_releases() -> BayaanResult<Vec<ChangelogRelease>> {
    serde_json::from_str(CHANGELOG_RELEASES_JSON).map_err(|err| BayaanError::SerializationError {
        message: format!("failed to parse embedded changelog.json: {err}"),
    })
}

/// Returns the latest changelog release rendered by `Settings -> What's New` (`v2.3` "Wherever You Are").
pub fn latest_changelog_release() -> BayaanResult<ChangelogRelease> {
    let mut releases = changelog_releases()?;
    releases
        .drain(..)
        .next()
        .ok_or_else(|| BayaanError::NotFound {
            entity: "changelog_release".to_owned(),
            key: "latest".to_owned(),
        })
}

/// Returns all changelog entries with `last_seen < entry.version <= current_version`, sorted newest first
/// (`utils/versionUtils.ts::getMissedChangelogs`).
pub fn missed_changelog_releases(
    last_seen_version: Option<&str>,
    current_version: &str,
) -> BayaanResult<Vec<ChangelogRelease>> {
    let releases = changelog_releases()?;
    let Some(curr_ver) = parse_normalized_semver(current_version) else {
        return Ok(Vec::new());
    };
    let last_ver = last_seen_version
        .map(str::trim)
        .filter(|s| !s.is_empty())
        .and_then(parse_normalized_semver);

    let mut filtered: Vec<ChangelogRelease> = releases
        .into_iter()
        .filter(|entry| {
            let Some(entry_ver) = parse_normalized_semver(&entry.version) else {
                return false;
            };
            match last_ver {
                Some(last) => entry_ver > last && entry_ver <= curr_ver,
                None => entry_ver <= curr_ver,
            }
        })
        .collect();

    filtered.sort_by(|a, b| {
        let va = parse_normalized_semver(&a.version);
        let vb = parse_normalized_semver(&b.version);
        vb.cmp(&va)
    });
    Ok(filtered)
}

// ── Privacy, Analytics & Telemetry Rules (`analyticsConsentStore.ts`, `AnalyticsService.ts`, `_layout.tsx`) ──

pub const ANALYTICS_CONSENT_STORAGE_KEY: &str = "analytics-consent-store";

/// PostHog opt-out model default once persisted preferences have hydrated (`analyticsConsentStore.ts:20`).
pub const ANALYTICS_OPT_OUT_DEFAULT: bool = true;

pub const POSTHOG_HOST: &str = "https://us.i.posthog.com";
pub const POSTHOG_FLUSH_AT: u32 = 20;
pub const POSTHOG_FLUSH_INTERVAL_MS: u64 = 30_000;
pub const POSTHOG_SUPER_PROPERTY_PLATFORM: &str = "mobile";

pub const SENTRY_TRACES_SAMPLE_RATE: f64 = 0.2;
pub const SENTRY_AUTO_SESSION_TRACKING: bool = true;

/// Maximum per-session ErrorBoundary retries before instructing the user to relaunch (`ErrorBoundary.tsx`).
pub const ERROR_BOUNDARY_MAX_SESSION_RETRIES: u32 = 2;

/// Pure-Rust privacy/analytics consent policy state machine implementing:
/// - PostHog opt-out default (`analyticsEnabled = true` after hydration unless user opted out)
/// - Pre-hydration fail-closed gate (zero events or `identify()` emitted before persisted consent loads)
/// - Sentry post-hydration fail-closed gate (respects build flag + hydrated user consent)
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct AnalyticsConsentPolicy {
    /// Compile/build-time killswitch (`EXPO_PUBLIC_ANALYTICS_ENABLED !== 'false'`).
    pub build_analytics_enabled: bool,
    /// Whether persisted user consent has finished hydrating from local storage.
    pub has_hydrated: bool,
    /// User toggle (`Settings -> Privacy -> Share anonymous usage data`), opt-out default `true`.
    pub user_analytics_enabled: bool,
    /// Whether the native PostHog client instance has been attached.
    pub posthog_attached: bool,
}

impl AnalyticsConsentPolicy {
    /// Cold-launch state before persisted consent loads (fail-closed until [`Self::hydrate`]).
    pub const fn new_cold_launch(build_analytics_enabled: bool) -> Self {
        Self {
            build_analytics_enabled,
            has_hydrated: false,
            user_analytics_enabled: ANALYTICS_OPT_OUT_DEFAULT,
            posthog_attached: false,
        }
    }

    /// Completes hydration with the persisted user preference (`None` -> opt-out default `true`).
    pub fn hydrate(&mut self, persisted_analytics_enabled: Option<bool>) {
        self.user_analytics_enabled =
            persisted_analytics_enabled.unwrap_or(ANALYTICS_OPT_OUT_DEFAULT);
        self.has_hydrated = true;
    }

    /// Updates user consent from `Settings -> Privacy -> Share anonymous usage data`.
    pub fn set_user_analytics_enabled(&mut self, enabled: bool) {
        self.user_analytics_enabled = enabled;
    }

    /// Marks the native PostHog client as attached/detached.
    pub fn set_posthog_attached(&mut self, attached: bool) {
        self.posthog_attached = attached;
    }

    /// Mirrors `AnalyticsService.ts::isConsentGranted`: returns `false` strictly while
    /// `!has_hydrated`, then returns `user_analytics_enabled` (default `true` unless opted out).
    pub const fn is_consent_granted(&self) -> bool {
        self.has_hydrated && self.user_analytics_enabled
    }

    /// Whether PostHog `capture()` and `identify()` calls are permitted to transmit now.
    pub const fn can_capture_posthog(&self) -> bool {
        self.build_analytics_enabled && self.is_consent_granted() && self.posthog_attached
    }

    /// Mirrors `AnalyticsService.ts::isReadyToCapture`:
    /// - `false` while un-hydrated (holds queued widget completions)
    /// - `true` immediately once hydrated when build analytics are disabled or user opted out
    ///   (events are dropped by design so the queue can drain)
    /// - otherwise requires `posthog_attached`.
    pub const fn is_ready_to_capture(&self) -> bool {
        if !self.has_hydrated {
            return false;
        }
        if !self.build_analytics_enabled || !self.user_analytics_enabled {
            return true;
        }
        self.posthog_attached
    }

    /// Post-hydration fail-closed gate for Sentry telemetry/crash reporting.
    pub const fn is_sentry_enabled(&self) -> bool {
        self.build_analytics_enabled && self.is_consent_granted()
    }
}

/// Formats canonical Sentry release tag `${appId}@${semanticVersion}+${buildNumber}` (`app/_layout.tsx`).
pub fn sentry_release_tag(app_id: &str, semantic_version: &str, build_number: &str) -> String {
    format!("{app_id}@{semantic_version}+{build_number}")
}

/// Native app lifecycle state for `app_opened` / `app_backgrounded` analytics gating
/// (`services/analytics/AnalyticsService.ts:77,341-383`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AppLifecycleState {
    Active,
    Inactive,
    Background,
}

/// Emitted analytics lifecycle event.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum AnalyticsLifecycleEvent {
    AppOpened,
    AppBackgrounded,
}

/// Pure state machine matching `AnalyticsService.ts` lifecycle tracking:
/// - Headless background launch (e.g. CarPlay) does NOT emit `app_opened` on mount.
/// - Transient iOS `inactive` states emit nothing.
/// - Only transitions into `background` emit `app_backgrounded` (once per background cycle).
/// - Returning to `active` after a real `background` emits `app_opened`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct AnalyticsLifecycleTracker {
    backgrounded: bool,
}

impl AnalyticsLifecycleTracker {
    pub const fn new(initial_state: AppLifecycleState) -> Self {
        Self {
            backgrounded: matches!(initial_state, AppLifecycleState::Background),
        }
    }

    /// Evaluates mount-time `app_opened` (`trackAppOpenedOnMount`).
    pub fn on_mount(
        &mut self,
        current_state: AppLifecycleState,
    ) -> Option<AnalyticsLifecycleEvent> {
        if matches!(current_state, AppLifecycleState::Background) {
            self.backgrounded = true;
            return None;
        }
        self.backgrounded = false;
        Some(AnalyticsLifecycleEvent::AppOpened)
    }

    /// Evaluates an OS lifecycle transition (`handleAppStateChange`).
    pub fn on_state_change(
        &mut self,
        next_state: AppLifecycleState,
    ) -> Option<AnalyticsLifecycleEvent> {
        match next_state {
            AppLifecycleState::Background => {
                if self.backgrounded {
                    None
                } else {
                    self.backgrounded = true;
                    Some(AnalyticsLifecycleEvent::AppBackgrounded)
                }
            }
            AppLifecycleState::Active if self.backgrounded => {
                self.backgrounded = false;
                Some(AnalyticsLifecycleEvent::AppOpened)
            }
            AppLifecycleState::Active | AppLifecycleState::Inactive => None,
        }
    }
}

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

/// Compares two semantic version strings by normalized `(major, minor, patch)`.
pub fn compare_semver(a: &str, b: &str) -> Option<Ordering> {
    Some(parse_normalized_semver(a)?.cmp(&parse_normalized_semver(b)?))
}

/// Verbatim authoritative `origin/develop/data/changelog.json` (5 releases: `v2.3`, `v2.2`, `v2.1`,
/// `v2.0`, `v1.3`; SHA-256 `806f36b2d55a29ebb604a60459915cbbedd314aa6bff0bbae49b19e7c129ed26`).
pub const CHANGELOG_RELEASES_JSON: &str = r##"[
  {
    "version": "2.3",
    "releaseDate": "2026-10-18",
    "title": "Wherever You Are",
    "highlights": [
      {
        "title": "Widgets & Siri",
        "description": "Twelve Home Screen widgets on iPhone and Android, from Continue Listening and Ayah of the Day to Tasbeeh and an interactive adhkar session. iPhone adds Lock Screen widgets, Control Center controls and Siri",
        "icon": "grid-outline"
      },
      {
        "title": "CarPlay & Android Auto",
        "description": "Browse and play your reciters, surahs, playlists and downloads from your car’s screen, or just ask with your voice",
        "icon": "car-outline"
      },
      {
        "title": "Now in Arabic",
        "description": "The app is available in Arabic with a right-to-left layout. It follows your device language, or pick one in Settings › Language",
        "icon": "language-outline"
      },
      {
        "title": "Adhkar, Anywhere",
        "description": "Play All keeps going across the app and on your Lock Screen, with a Live Activity on iPhone. Morning, Evening and Quranic duas are now recited by Mishary Rashid Alafasy",
        "icon": "flower-outline"
      },
      {
        "title": "Mushaf 1440",
        "description": "A new beta mushaf with the look of the printed Madinah mushaf and a preview of tajweed coloring, plus text thickness, Allah’s name highlighting and two new reading themes",
        "icon": "book-outline"
      },
      {
        "title": "Redesigned for iPad",
        "description": "A sidebar replaces the tab bar, the player opens as a split view, and landscape shows two facing mushaf pages like a printed mushaf",
        "icon": "tablet-landscape-outline"
      },
      {
        "title": "Smarter Search",
        "description": "Every search bar puts the best match first, forgives typos, ignores diacritics, and understands surah numbers and nicknames like “tabarak”",
        "icon": "search-outline"
      }
    ],
    "fullChangelog": {
      "features": [
        "Twelve Home Screen widgets on iPhone and Android: Continue Listening, Continue Reading, Quick Surah, Pinned Reciter, Ayah of the Day, Tasbeeh, Recently Played, Library, Bedtime, Reciter of the Day, Morning & Evening Adhkar and Bayaan Now",
        "The Morning & Evening Adhkar widget walks you through a session and counts each dhikr without opening the app",
        "iPhone Lock Screen widgets for Now Listening, Verse of the Day, Tasbeeh and Continue Reading",
        "Play or Pause and Play Surah controls for Control Center, the Lock Screen and the Action Button (iOS 18)",
        "Ask Siri to play a surah, pause or resume",
        "CarPlay and Android Auto: browse Home, Library, Reciters and Surahs, see the current ayah and Up Next on Now Playing, and make voice requests",
        "Arabic interface with a right-to-left layout, Arabic-Indic digits and Arabic surah, reciter and adhkar names. Choose System default, English or العربية in Settings › Language",
        "Adhkar Play All now plays app-wide, across tabs and with the screen locked, with a mini player on the Adhkar screen and a Continue Listening card on Home",
        "Adhkar on the Lock Screen and in Control Center with next and previous, plus a Live Activity on iPhone that shows where you are in the list",
        "Morning, Evening and all 40 Quranic duas are now recited by Mishary Rashid Alafasy, along with 23 more Hisn al-Muslim screens",
        "Mushaf 1440 (beta) in Mushaf Settings › Font, with a preview of tajweed coloring and two-page spreads on iPad",
        "Text Thickness: Normal, Medium or Bold Arabic text in the mushaf, player, word-by-word and share images",
        "Divine Names: highlight Allah and Rabb in gold, emerald, blue or rose",
        "Two new reading themes: Sand and Dark Amber",
        "iPad redesign: sidebar navigation, a split-view player, readable page widths, and two facing mushaf pages in landscape",
        "The mushaf now rotates to landscape on iPhone, filling the width and keeping your place",
        "One ranked search behind every search bar: best match first, typo-tolerant, diacritic-insensitive, and aware of surah numbers and nicknames",
        "Redesigned reciter profile header with Play all, Shuffle, Favorite and Download buttons",
        "Download all of a reciter’s surahs in one tap, with progress and cancel",
        "New reciter picker for mushaf playback and Favorite Reciters, with one row per rewayah",
        "A Share anonymous usage data switch in Settings › Privacy to turn off analytics"
      ],
      "improvements": [
        "Non-Hafs rewayat use their own verse numbers and opening basmala in titles, bookmarks, notes, search and the player",
        "Show Differences tints whole words that read differently from Hafs, plus silah marks, with a matching color legend",
        "Clear messages instead of silent fallbacks, like “Showing in Hafs” and “Verse tracking unavailable”, and a Try again option when a rewayah or the mushaf can’t load",
        "Bookmarked verses stay tinted on Madani and IndoPak pages, with your own highlights on top",
        "The Follow Along badge now shows on Home and Browse reciter cards",
        "Evening adhkar has its own evening wording and recordings",
        "Cleaner adhkar text: no more (( )) markers, Quran passages in Digital Khatt, transliterations from published sources, and 99 Names meanings with Quran references",
        "Copying or sharing a dhikr gives clean text with only the reading aids you have turned on",
        "Adhkar audio volume is more even",
        "The mini player’s play/pause is its own button for VoiceOver and TalkBack",
        "Translations & Tafaseer tells you when a download is already in progress",
        "Lower memory use in the mushaf during long reading sessions"
      ],
      "fixes": [
        "Rewayat text rebuilt from the official King Fahd Complex sources, fixing missing or repeated words, verse numbers, highlights and Hafs text showing under another rewayah",
        "Mushaf lines reach both margins, marks under the last line are no longer cut off, and highlights draw as one clean band",
        "Surahs that start partway down a page, like Al-Ikhlas, show their own name in the header",
        "The page-by-page mushaf shows whether a verse is bookmarked and no longer saves the same bookmark twice",
        "Mushaf playback settings: start and end verses can’t end up reversed, your speed no longer resets to 1x, and the lists scroll without closing the sheet",
        "Tapping several surahs quickly no longer plays the wrong one or plays twice",
        "Slower Android phones no longer freeze when playback starts",
        "Screens with a sheet no longer stop responding to taps on slower Android phones",
        "Reciter profiles no longer get stuck on loading placeholders on some Android screens",
        "Continue Listening shows seconds for short surahs instead of “0m”",
        "Reciter photos from the catalog show instead of a generic icon",
        "The last row in Browse All is no longer hidden behind the mini player",
        "Collection options that open another sheet, like Edit Note, no longer flash open and close",
        "Using verse actions in the player no longer closes the player",
        "Switching away from the Dark theme no longer leaves the app stuck in dark mode",
        "Adhkar Play All no longer stalls on very short clips, and it follows your swipes",
        "Adhkar text fixes: repeat counts, translations, missing text and a typo in eight translations",
        "Favorite Reciters search keeps the keyboard up, and its search button works on Android",
        "Links from shares and widgets open with a working Back button and no duplicate tab bar",
        "The Reading Theme and Adhkar screens no longer start underneath the header",
        "What’s New shows the right release date in every time zone"
      ],
      "technical": [
        "Minimum iOS is now 16.4. Widgets, Lock Screen widgets, the Live Activity and Siri phrases need iOS 17 or later",
        "Expo SDK 57, React Native 0.86 and the React Compiler",
        "Follow-along ayah timings served from Bayaan’s own CDN",
        "Rewayah databases ship as checksummed copies that repair themselves and switch atomically",
        "Mushaf memory: Skia paragraphs are disposed and the page-layout cache is bounded",
        "The notes table is no longer rebuilt on every launch",
        "Language registry with CI checks for every shipped language; Android restarts the process to apply a new language",
        "Scene-based iOS app lifecycle and a headless start for car launches",
        "Android no longer declares unused photo and video permissions",
        "Sentry release tags and start-up breadcrumbs; reciter name on playback analytics events",
        "What’s New release pages can be marked update-only so they stay out of the first-launch tour"
      ]
    }
  },
  {
    "version": "2.2",
    "releaseDate": "2026-04-22",
    "title": "A More Personal Mushaf",
    "highlights": [
      {
        "title": "Bayaan is now Open Source",
        "description": "Bayaan is now AGPL-3.0 and on GitHub. Star the repo, report issues, or open a pull request. Link in Settings › About Bayaan",
        "icon": "logo-github"
      },
      {
        "title": "7 More Rewayat",
        "description": "Read the mushaf in Warsh, Qalun, Al-Bazzi, Qunbul, Shu'bah, Al-Duri, and Al-Susi alongside Hafs, with per-letter and whole-word diff highlighting",
        "icon": "layers-outline"
      },
      {
        "title": "Rewayah Everywhere",
        "description": "The player renders verse text in the currently-playing rewayah, saved bookmarks remember which rewayah they were made in, and a toast tells you when it switches",
        "icon": "refresh-outline"
      },
      {
        "title": "Share Anything",
        "description": "New share buttons on verses, surahs, mushaf pages, reciters, recitations, adhkar, and dhikr. Deep links open straight back into the app",
        "icon": "share-outline"
      },
      {
        "title": "Surahs Tab",
        "description": "A dedicated tab for the whole mushaf, with juz groupings and a continue-reading hero that remembers where you left off",
        "icon": "book-outline"
      }
    ],
    "fullChangelog": {
      "features": [
        "Bayaan is now open source at github.com/thebayaan/Bayaan under AGPL-3.0; a new Contribute on GitHub link in Settings › About Bayaan opens the repo",
        "7 new rewayat with full mushaf text and diff highlighting: Shu'bah, Al-Bazzi, Qunbul, Warsh, Qalun, Al-Duri (Abu Amr), Al-Susi. 8 rewayat with text in total, Hafs included",
        "Canonical rewayah identity module with support for all 20 qira'at narrations; the 12 text-less rewayat appear in the picker as audio-only entries",
        "Rewayah-aware player: verse text renders in the currently-playing rewayah; bookmarks, notes, highlights, and share URLs carry the rewayah stamp",
        "Char-level tajweed highlights for Warsh/Qalun (madd al-badal, tashil, ibdal, taghliz al-lam, silah) plus whole-word mukhtalif tinting for Al-Duri/Al-Susi",
        "\"Now reading\" toast when the currently-playing track's rewayah transitions",
        "Consistent foreground diff highlighting across paginated mushaf, vertical mushaf, and list modes. Previously only the paginated view painted them",
        "Collapsible accordion for the rewayat picker in mushaf settings with the diff toggle promoted above it; color legend disclosure per rewayah",
        "Shareable deep links for verses, surahs, mushaf pages, reciters, recitations, adhkar super-categories, and individual dhikr. All open back into the app",
        "Share buttons in player options, surah options, verse actions, mushaf header, adhkar index, dhikr screen, and the recent-reciter long-press sheet",
        "Theme-aware Open Graph images (light/dark) generated server-side with custom fonts for surah and verse share links",
        "New Surahs tab with juz groupings, continue-reading hero that resumes at your last-read page, and shared gradient-mesh styling with the hero",
        "Listening insights: anonymous PostHog analytics (30s/10% meaningful-listen threshold) with opt-out, Sentry crash reporting, local MMKV aggregation for offline events",
        "Bayaan backend API integration for reciter catalog. App now pulls from api.thebayaan.com with a local bundled fallback and cache",
        "Community-fork friendly: app runs without an API key using the bundled fallback catalog",
        "iOS 26 Liquid Glass treatment for the search-tab browse tiles",
        "Cross-platform network-status toasts on connection loss, recovery, and backend-fallback transitions. Replaces the persistent pill banner",
        "Share recent-played recitation from the reciter long-press sheet with reciter + surah + rewayah context"
      ],
      "improvements": [
        "iOS 26 polish pass: inset handling across scroll views, search-keyboard edge cases, surah-card cleanup",
        "Mini-player auto-collapses on scroll in the mushaf-settings and search tabs (iOS 26)",
        "Adhkar cards now show titles below the artwork with sharper corners, preserving the home-screen vertical rhythm",
        "Clearer 'Add reciter to favorites' vs 'Add to loved' labels in the recent-reciter sheet; heart icon for loved is bigger",
        "Review and Learn About icons render at full text color (were previously dimmed by hardcoded opacity)",
        "Adhkar See More button, rewayah-aware navigation context, and canonical category ordering",
        "Rewayah displayed in mushaf header meta",
        "Quran tab icon resized for visual balance",
        "Cached reciter data is used immediately on startup (no blank state while the API responds)"
      ],
      "fixes": [
        "Recovered users stuck on a stale pre-canonical rewayah slug (\"qaloon\", \"shouba\", etc.) where the mushaf would fail to load",
        "Android toasts now show the full text instead of dropping the subtitle line",
        "Explore-tab bento tiles no longer double-pad under the iOS 26 search bar",
        "Share sheet from the recent-reciter options no longer conflicts with the dismissing action sheet",
        "Fixed 4 codepoints that weren't in the DigitalKhatt font (substituted cleanly)",
        "Android crash on setColorScheme(null); settings top-inset fix",
        "Adhkar header styling and settings-screen scroll behavior",
        "What's New onboarding now filters by version",
        "TrackInfo navigation cleanup and hydration timeout fallback",
        "Floating player, player-sheet header, and upload UI refinements"
      ],
      "technical": [
        "License switched from Apache 2.0 + Commons Clause to AGPL-3.0-or-later; added TRADEMARKS.md separating code license from brand protection",
        "Open-source governance files added; bundled reciters.json removed (streams from API instead); unused fonts removed",
        "Cloudflare R2 audio CDN migration with slug-based URL resolution and cache-busting backwards compatibility",
        "Analytics infrastructure: PostHog SDK + device-ID generation + event schema + local aggregation + meaningful-listen tracking",
        "Analytics killswitch + privacy manifest + build hardening",
        "Shared RewayahDiffService.getRewayahRuleMapForLine / getRewayahRuleMapForWords consumed by all three mushaf renderers",
        "Defensive migratePersistedId guards in DigitalKhattDataService and MushafPreloadService init paths so corrupted persisted slugs self-heal",
        "Normalized alef/yeh variants in the mukhtalif classifier; multi-category tajweed classifier for far rewayat",
        "ApiDisruptionBanner replaced by NetworkStatusMonitor: headless, transition-only toast emitter",
        "burnt toast wrapper accepts a preset argument; Android merges title+message into a single line since Toast.makeText only renders one string",
        "Build 697 (iOS); ShareExtension bumped to 2.1.2"
      ]
    }
  },
  {
    "version": "2.1",
    "releaseDate": "2026-03-11",
    "title": "Deeper Understanding",
    "highlights": [
      {
        "title": "Word by Word",
        "description": "Tap any word to see its meaning, transliteration, and grammar right in the mushaf or player",
        "icon": "text-outline"
      },
      {
        "title": "Translations & Tafseer",
        "description": "Browse dozens of translations and scholarly commentaries in multiple languages, all downloadable for offline use",
        "icon": "language-outline"
      },
      {
        "title": "Thematic Highlighting",
        "description": "Verses are color-coded by theme so you can see the structure and topics of each surah at a glance",
        "icon": "color-palette-outline"
      },
      {
        "title": "IndoPak Script",
        "description": "Switch to the IndoPak Nastaliq script in the mushaf for the style used across South Asia",
        "icon": "globe-outline"
      }
    ]
  },
  {
    "version": "2.0",
    "releaseDate": "2026-02-18",
    "title": "A New Chapter",
    "highlights": [
      {
        "title": "The Mushaf",
        "description": "A dedicated reading screen with full Uthmani script, tajweed coloring, and immersive mode",
        "icon": "book-outline"
      },
      {
        "title": "Follow Along",
        "description": "Each ayah highlights in sync with the recitation, available for most reciters",
        "icon": "locate-outline"
      },
      {
        "title": "Ambient Sounds",
        "description": "Layer nature soundscapes over your recitation for a focused experience",
        "icon": "leaf-outline"
      },
      {
        "title": "Verse Interactions",
        "description": "Bookmark, highlight, take notes, copy, and share any verse",
        "icon": "bookmark-outline"
      },
      {
        "title": "Personal Recitations",
        "description": "Import, tag, and organize your own audio recordings",
        "icon": "cloud-upload-outline"
      },
      {
        "title": "Adhkar (Remembrance)",
        "description": "Complete Hisnul Muslim collection with audio playback and saved favorites",
        "icon": "flower-outline"
      }
    ],
    "fullChangelog": {
      "features": [
        "Digital Uthmani Mushaf with Skia rendering and tajweed coloring",
        "Ayah-by-ayah timestamp tracking and auto-scroll for 43 reciters",
        "Complete Hisnul Muslim adhkar collection with audio and Play All",
        "8 ambient nature soundscapes with gapless dual-player crossfade",
        "Verse annotations: bookmark, highlight, notes, copy, share",
        "Personal recitations upload with metadata tagging",
        "Immersive reading mode with tap-to-hide chrome",
        "Mushaf audio player with ayah-by-ayah playback",
        "Verse share cards with Skia rendering",
        "Similar verses and shared phrases discovery",
        "Mushaf session restore on app relaunch",
        "Skia surah headers and mushaf-style basmala in player"
      ],
      "improvements": [
        "New expo-audio engine replacing react-native-track-player",
        "Redesigned search with dual-mode browse/search crossfade",
        "Redesigned reciter profiles with centered layout",
        "Adhkar category card illustrations (dark/light variants)",
        "Mushaf deep-linking by surah, page, or ayah",
        "Lock screen controls with reliable metadata and artwork"
      ],
      "fixes": [
        "Queue auto-advance and previous button reliability",
        "Lock screen controls showing empty metadata",
        "Player sheet panning and gesture coordination",
        "Android mushaf gesture conflicts",
        "Verse annotations database race condition"
      ],
      "technical": [
        "Expo SDK 54 upgrade with full dependency migration",
        "Replaced RNEUI Icon with @expo/vector-icons across 70 files",
        "Migrated TouchableOpacity to Pressable throughout player",
        "Android performance: largeHeap, inline requires, lazy-loading",
        "QuranView scroll optimization with FlashList and memoization",
        "MMKV-based on-demand mushaf layout caching",
        "Timestamps DB shrunk from 117MB to 40MB"
      ]
    }
  },
  {
    "version": "1.3",
    "releaseDate": "2026-01-13",
    "title": "Offline Mode, Playlists & More!",
    "highlights": [
      {
        "title": "Offline Mode",
        "description": "Download surahs for offline listening",
        "icon": "download-outline"
      },
      {
        "title": "Custom Playlists",
        "description": "Create and manage your own playlists",
        "icon": "list-outline"
      },
      {
        "title": "Redesigned Search",
        "description": "Beautiful bento layout with curated system playlists",
        "icon": "grid-outline"
      }
    ],
    "fullChangelog": {
      "features": [
        "Complete offline download system with progress tracking",
        "Bulk download for playlists and collections",
        "Create, edit, and manage custom playlists",
        "Reorder and delete playlist items",
        "Juz-based surah grouping in browse and reciter screens",
        "Enhanced collection screen with rewayat-aware downloads",
        "Download state indicators throughout the app",
        "Storage management with usage breakdown",
        "Gradient text highlighting for currently playing track",
        "Juz section separators in browse all surahs screen"
      ],
      "improvements": [
        "Eliminated navigation lag in explore view",
        "Fixed play icon flickering",
        "Optimized button interactions across the app",
        "Significant performance boost for main UI",
        "Improved FloatingPlayer visibility logic",
        "Better audio player state management",
        "Enhanced download performance to prevent freezing",
        "Improved collection and playlist organization",
        "Better touch zones for surah list items"
      ],
      "fixes": [
        "Resolved TestFlight file corruption issues",
        "Fixed audio playback race conditions",
        "Fixed double-tap bugs",
        "Corrected playback behavior inconsistencies",
        "Fixed download UI freezing during operations",
        "Resolved bottom sheet positioning issues",
        "Fixed various TypeScript type issues"
      ],
      "technical": [
        "Removed authentication and Supabase dependencies",
        "Refactored download system architecture",
        "Improved code organization and documentation",
        "Updated dependencies for Android compatibility",
        "Enhanced TypeScript type safety"
      ]
    }
  }
]
"##;
