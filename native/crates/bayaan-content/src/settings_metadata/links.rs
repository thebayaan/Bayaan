//! Brand constants and the 6 external Settings links, including store review URLs.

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
