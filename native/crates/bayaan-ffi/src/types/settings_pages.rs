//! Data behind the settings screens: storage, credits, changelog and analytics.

use bayaan_content::downloads::{
    ClearCacheReport, FormattedStorageBytes, StorageByteUnit, StorageCategoryId,
    StorageCategorySpec,
};
use bayaan_content::settings_metadata::{
    AnalyticsLifecycleEvent, AppLifecycleState, ChangelogHighlight, ChangelogRelease,
    ChangelogSectionDisplaySpec, CreditItemSpec, CreditSectionSpec, CreditTitle, ExternalLinkKind,
    ExternalLinkSpec, FullChangelogDetails, SettingsSplitNavAction, TargetPlatform,
    WhatsNewLaunchDecision, WhatsNewPageSpec,
};
use bayaan_models::RewayahId;

use super::{FfiStorageBarSegments, FfiStorageBreakdown, FfiStorageUsageBreakdownInput, clamp_u32};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiTargetPlatform {
    Ios,
    Android,
}

impl From<FfiTargetPlatform> for TargetPlatform {
    fn from(value: FfiTargetPlatform) -> Self {
        match value {
            FfiTargetPlatform::Ios => Self::Ios,
            FfiTargetPlatform::Android => Self::Android,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiStorageCategoryId {
    Downloads,
    Uploads,
    Cache,
    OtherApps,
    Free,
}

impl From<StorageCategoryId> for FfiStorageCategoryId {
    fn from(id: StorageCategoryId) -> Self {
        match id {
            StorageCategoryId::Downloads => Self::Downloads,
            StorageCategoryId::Uploads => Self::Uploads,
            StorageCategoryId::Cache => Self::Cache,
            StorageCategoryId::OtherApps => Self::OtherApps,
            StorageCategoryId::Free => Self::Free,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStorageCategorySpec {
    pub id: FfiStorageCategoryId,
    pub key: String,
    pub label_i18n_key: String,
    pub color_hex: String,
    pub is_app_controlled: bool,
}

impl From<&StorageCategorySpec> for FfiStorageCategorySpec {
    fn from(s: &StorageCategorySpec) -> Self {
        let is_app_controlled = matches!(
            s.id,
            StorageCategoryId::Downloads | StorageCategoryId::Uploads | StorageCategoryId::Cache
        );
        Self {
            id: s.id.into(),
            key: s.key.to_owned(),
            label_i18n_key: s.i18n_key.to_owned(),
            color_hex: s.color_hex.to_owned(),
            is_app_controlled,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiStorageByteUnit {
    Bytes,
    Kb,
    Mb,
    Gb,
}

impl From<StorageByteUnit> for FfiStorageByteUnit {
    fn from(u: StorageByteUnit) -> Self {
        match u {
            StorageByteUnit::Bytes => Self::Bytes,
            StorageByteUnit::Kb => Self::Kb,
            StorageByteUnit::Mb => Self::Mb,
            StorageByteUnit::Gb => Self::Gb,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiFormattedStorageBytes {
    pub value: String,
    pub unit: FfiStorageByteUnit,
    pub unit_i18n_key: String,
}

impl From<FormattedStorageBytes> for FfiFormattedStorageBytes {
    fn from(f: FormattedStorageBytes) -> Self {
        Self {
            value: f.value,
            unit: f.unit.into(),
            unit_i18n_key: f.unit_i18n_key.to_owned(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiClearCacheReport {
    pub deleted_entries: u32,
    pub reclaimed_bytes: u64,
    pub errors: Vec<String>,
}

impl From<ClearCacheReport> for FfiClearCacheReport {
    fn from(r: ClearCacheReport) -> Self {
        Self {
            deleted_entries: clamp_u32(r.deleted_entries),
            reclaimed_bytes: r.reclaimed_bytes,
            errors: r.errors,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiBundledIbnKathirMeta {
    pub identifier: String,
    pub name: String,
    pub author_name: String,
    pub language: String,
    pub compact_asset_path: String,
    pub compact_group_count: u32,
    pub compact_bytes: u64,
    pub compact_sha256: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiExternalLinkKind {
    RateApp,
    FeatureRequest,
    Support,
    Github,
    Terms,
    Privacy,
}

impl From<ExternalLinkKind> for FfiExternalLinkKind {
    fn from(k: ExternalLinkKind) -> Self {
        match k {
            ExternalLinkKind::RateApp => Self::RateApp,
            ExternalLinkKind::FeatureRequest => Self::FeatureRequest,
            ExternalLinkKind::Support => Self::Support,
            ExternalLinkKind::Github => Self::Github,
            ExternalLinkKind::Terms => Self::Terms,
            ExternalLinkKind::Privacy => Self::Privacy,
        }
    }
}

impl From<FfiExternalLinkKind> for ExternalLinkKind {
    fn from(k: FfiExternalLinkKind) -> Self {
        match k {
            FfiExternalLinkKind::RateApp => Self::RateApp,
            FfiExternalLinkKind::FeatureRequest => Self::FeatureRequest,
            FfiExternalLinkKind::Support => Self::Support,
            FfiExternalLinkKind::Github => Self::Github,
            FfiExternalLinkKind::Terms => Self::Terms,
            FfiExternalLinkKind::Privacy => Self::Privacy,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiExternalLinkSpec {
    pub id: String,
    pub kind: FfiExternalLinkKind,
    pub title_i18n_key: String,
    pub description_i18n_key: String,
    pub ios_primary_url: String,
    pub ios_fallback_url: Option<String>,
    pub android_primary_url: String,
    pub android_fallback_url: Option<String>,
    pub marks_as_rated_before_open: bool,
    pub conditional_gate: Option<String>,
}

impl From<&ExternalLinkSpec> for FfiExternalLinkSpec {
    fn from(s: &ExternalLinkSpec) -> Self {
        Self {
            id: s.id.to_owned(),
            kind: s.kind.into(),
            title_i18n_key: s.title_i18n_key.to_owned(),
            description_i18n_key: s.description_i18n_key.to_owned(),
            ios_primary_url: s.ios_primary_url.to_owned(),
            ios_fallback_url: s.ios_fallback_url.map(str::to_owned),
            android_primary_url: s.android_primary_url.to_owned(),
            android_fallback_url: s.android_fallback_url.map(str::to_owned),
            marks_as_rated_before_open: s.marks_as_rated_before_open,
            conditional_gate: s.conditional_gate.map(str::to_owned),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedExternalLinkUrls {
    pub primary_url: String,
    pub fallback_url: Option<String>,
    pub marks_as_rated_before_open: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCreditItemSpec {
    pub title_literal: Option<String>,
    pub title_i18n_key: Option<String>,
    pub description_i18n_key: String,
    pub link: Option<String>,
    pub preserve_latin_digits: bool,
    pub interpolates_app_name: bool,
    pub interpolates_support_url: bool,
}

impl From<&CreditItemSpec> for FfiCreditItemSpec {
    fn from(item: &CreditItemSpec) -> Self {
        let (title_literal, title_i18n_key) = match item.title {
            CreditTitle::Literal(s) => (Some(s.to_owned()), None),
            CreditTitle::I18nKey(k) => (None, Some(k.to_owned())),
        };
        Self {
            title_literal,
            title_i18n_key,
            description_i18n_key: item.description_i18n_key.to_owned(),
            link: item.link.map(str::to_owned),
            preserve_latin_digits: item.preserve_latin_digits,
            interpolates_app_name: item.interpolates_app_name,
            interpolates_support_url: item.interpolates_support_url,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCreditSectionSpec {
    pub id: String,
    pub section_i18n_key: String,
    pub items: Vec<FfiCreditItemSpec>,
}

impl From<&CreditSectionSpec> for FfiCreditSectionSpec {
    fn from(s: &CreditSectionSpec) -> Self {
        Self {
            id: s.id.to_owned(),
            section_i18n_key: s.section_i18n_key.to_owned(),
            items: s.items.iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiChangelogHighlight {
    pub title: String,
    pub description: String,
    pub icon: String,
}

impl From<ChangelogHighlight> for FfiChangelogHighlight {
    fn from(h: ChangelogHighlight) -> Self {
        Self {
            title: h.title,
            description: h.description,
            icon: h.icon,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiFullChangelogDetails {
    pub features: Vec<String>,
    pub improvements: Vec<String>,
    pub fixes: Vec<String>,
    pub technical: Vec<String>,
}

impl From<FullChangelogDetails> for FfiFullChangelogDetails {
    fn from(d: FullChangelogDetails) -> Self {
        Self {
            features: d.features,
            improvements: d.improvements,
            fixes: d.fixes,
            technical: d.technical,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiChangelogRelease {
    pub version: String,
    pub release_date: String,
    pub title: String,
    pub highlights: Vec<FfiChangelogHighlight>,
    pub full_changelog: Option<FfiFullChangelogDetails>,
}

impl From<ChangelogRelease> for FfiChangelogRelease {
    fn from(r: ChangelogRelease) -> Self {
        Self {
            version: r.version,
            release_date: r.release_date,
            title: r.title,
            highlights: r.highlights.into_iter().map(Into::into).collect(),
            full_changelog: r.full_changelog.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiChangelogSectionDisplaySpec {
    pub key: String,
    pub icon: String,
    pub i18n_key: String,
}

impl From<&ChangelogSectionDisplaySpec> for FfiChangelogSectionDisplaySpec {
    fn from(s: &ChangelogSectionDisplaySpec) -> Self {
        Self {
            key: s.key.to_owned(),
            icon: s.icon.to_owned(),
            i18n_key: s.i18n_key.to_owned(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWhatsNewPageSpec {
    pub id: String,
    pub min_version: String,
    pub update_only: bool,
    pub icon: String,
    pub is_custom_icon: bool,
    pub custom_icon_name: Option<String>,
    pub gradient_start_hex: Option<String>,
    pub gradient_end_hex: Option<String>,
    pub title_i18n_key: String,
    pub subtitle_i18n_key: Option<String>,
    pub description_i18n_key: String,
    pub interpolates_app_name: bool,
}

impl From<&WhatsNewPageSpec> for FfiWhatsNewPageSpec {
    fn from(p: &WhatsNewPageSpec) -> Self {
        Self {
            id: p.id.to_owned(),
            min_version: p.min_version.to_owned(),
            update_only: p.update_only,
            icon: p.icon.to_owned(),
            is_custom_icon: p.is_custom_icon,
            custom_icon_name: p.custom_icon_name.map(str::to_owned),
            gradient_start_hex: p.gradient_colors.map(|(a, _)| a.to_owned()),
            gradient_end_hex: p.gradient_colors.map(|(_, b)| b.to_owned()),
            title_i18n_key: p.title_i18n_key.to_owned(),
            subtitle_i18n_key: p.subtitle_i18n_key.map(str::to_owned),
            description_i18n_key: p.description_i18n_key.to_owned(),
            interpolates_app_name: p.interpolates_app_name,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiWhatsNewLaunchDecision {
    ShowModal { pages: Vec<FfiWhatsNewPageSpec> },
    SilentMarkSeen,
    DoNotShow,
}

impl From<WhatsNewLaunchDecision> for FfiWhatsNewLaunchDecision {
    fn from(d: WhatsNewLaunchDecision) -> Self {
        match d {
            WhatsNewLaunchDecision::ShowModal { pages } => Self::ShowModal {
                pages: pages.into_iter().map(Into::into).collect(),
            },
            WhatsNewLaunchDecision::SilentMarkSeen => Self::SilentMarkSeen,
            WhatsNewLaunchDecision::DoNotShow => Self::DoNotShow,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnalyticsPolicyStatus {
    pub is_consent_granted: bool,
    pub can_capture_posthog: bool,
    pub is_ready_to_capture: bool,
    pub is_sentry_enabled: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAppLifecycleState {
    Active,
    Inactive,
    Background,
}

impl From<FfiAppLifecycleState> for AppLifecycleState {
    fn from(s: FfiAppLifecycleState) -> Self {
        match s {
            FfiAppLifecycleState::Active => Self::Active,
            FfiAppLifecycleState::Inactive => Self::Inactive,
            FfiAppLifecycleState::Background => Self::Background,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiAnalyticsLifecycleEvent {
    AppOpened,
    AppBackgrounded,
}

impl From<AnalyticsLifecycleEvent> for FfiAnalyticsLifecycleEvent {
    fn from(e: AnalyticsLifecycleEvent) -> Self {
        match e {
            AnalyticsLifecycleEvent::AppOpened => Self::AppOpened,
            AnalyticsLifecycleEvent::AppBackgrounded => Self::AppBackgrounded,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnalyticsLifecycleStep {
    pub now_backgrounded: bool,
    pub emitted_event: Option<FfiAnalyticsLifecycleEvent>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSettingsSplitNavAction {
    None,
    Home,
    Push { route_name: String },
    Replace { route_name: String },
    Reset { route_name: String },
}

impl From<SettingsSplitNavAction> for FfiSettingsSplitNavAction {
    fn from(a: SettingsSplitNavAction) -> Self {
        match a {
            SettingsSplitNavAction::None => Self::None,
            SettingsSplitNavAction::Home => Self::Home,
            SettingsSplitNavAction::Push { route_name } => Self::Push { route_name },
            SettingsSplitNavAction::Replace { route_name } => Self::Replace { route_name },
            SettingsSplitNavAction::Reset { route_name } => Self::Reset { route_name },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAboutSettingsMetadata {
    pub app_name: String,
    pub url_scheme: String,
    pub ios_bundle_id: String,
    pub android_bundle_id: String,
    pub app_store_id: String,
    pub support_url: String,
    pub terms_url: String,
    pub privacy_url: String,
    pub github_url: String,
    pub share_base_url: String,
    pub feature_keys: Vec<String>,
    pub coming_soon_keys: Vec<String>,
    pub subpage_routes: Vec<String>,
    pub split_min_width: u32,
    pub list_width: u32,
    pub page_max_width: u32,
    pub default_route: String,
}

/// Unified single-source-of-truth Storage Manager summary computed in Rust (`M8-M1`):
/// pairs on-disk breakdown, 5-category usage (`downloads_bytes == disk.surah_audio_bytes`,
/// excluding QCF fonts), 5-segment stacked bar percentages, and canonical Tilawa model dirs.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiStorageUsageSummary {
    pub disk: FfiStorageBreakdown,
    pub usage: FfiStorageUsageBreakdownInput,
    pub segments: FfiStorageBarSegments,
    pub tilawa_models_subdir: String,
    pub legacy_tilawa_models_subdir: String,
}

/// Rewayah-authentic Reading Theme preview text (Basmala + Surah 114 verses 1–6) (`M8-M4`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReadingThemePreviewContent {
    pub rewayah: RewayahId,
    pub surah_number: u16,
    pub basmala: String,
    pub verses: Vec<String>,
    pub joined_verses_text: String,
    pub is_rewayah_authentic: bool,
}

/// Canonical PostHog, Sentry, and ErrorBoundary constants exported from Rust (`M8-B2`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiTelemetryConfig {
    pub posthog_host: String,
    pub posthog_flush_at: u32,
    pub posthog_flush_interval_ms: u64,
    pub posthog_platform: String,
    pub sentry_traces_sample_rate: f64,
    pub sentry_auto_session_tracking: bool,
    pub analytics_consent_storage_key: String,
    pub analytics_opt_out_default: bool,
    pub error_boundary_max_session_retries: u32,
}
