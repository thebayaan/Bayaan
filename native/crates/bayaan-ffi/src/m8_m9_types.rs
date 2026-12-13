//! UniFFI Data Transfer Objects (DTOs) for Milestones 8 & 9 and Android IRs (`IR-AND-002`, `IR-AND-003`):
//! - **M8**: i18n language preference & parity reports, Storage Manager categories/formatting/cache report,
//!   Translations & Tafaseer catalog helpers, Credits (6 sections / 26 items), Changelog (5 releases),
//!   WhatsNewOnboarding (21 pages), 6 External Links, Privacy/Analytics policy, and iPad Split-View metadata.
//! - **M9 & IR-AND-003**: Canonical 5-tab Shell & 32-sheet registry, 15-pattern Deep-Link / Universal-Link
//!   & Widget Command router, Complete 14-iOS / 12-Android-Glance Widget + ControlWidget + Live Activity bundle,
//!   Tasbeeh reconciliation report, and CarPlay / Android Auto snapshot & voice-search DTOs.

use std::collections::HashMap;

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
use bayaan_content::widget_car_planner::{
    AdhkarSessionActivityState, AdhkarWidgetState, AyahOfTheDayState, BayaanNowWidgetState,
    BedtimeWidgetConfig, BedtimeWidgetState, CarArtwork, CarBrowseTarget, CarCompletionStatus,
    CarCoverageReport, CarIconName, CarItem, CarItemAction, CarJuzGroup, CarList, CarPlayRequest,
    CarPlayTabBarPlan, CarReciter, CarRewayah, CarSection, CarSectionStyle, CarSurah, CarTabKind,
    CarVoiceMatch, CarVoiceMatchKind, CarVoiceSearchMetadata, CompleteWidgetBundleSnapshot,
    ControlWidgetsBundle, DeepLinkPatternKind, DeepLinkRoute, DeepLinkSource, DeepLinkThemeHint,
    LibraryShelfWidgetState, LiveActivitiesBundle, NowPlayingActivityAyah, NowPlayingActivityState,
    ParsedDeepLink, PinnedReciterRow, PinnedReciterWidgetState, PlaySurahControlSnapshot,
    PlaybackControlSnapshot, PrimaryTabId, PrimaryTabSpec, RecentlyPlayedWidgetShelf,
    RegisteredSheetSpec, SheetCategory, SheetClassification, StaticAyahEntry,
    TasbeehReconciliationReport, WidgetAdhkarPeriodKind, WidgetAdhkarPlayback,
    WidgetAdhkarSessionAction, WidgetAdhkarSessionCompletion, WidgetAdhkarSessionState,
    WidgetAmbientSound, WidgetArtworkRequests, WidgetBayaanNowMode, WidgetCatalogDhikr,
    WidgetCatalogDocument, WidgetCatalogReciter, WidgetCommand, WidgetCommandDrainPlan,
    WidgetContentDocument, WidgetCoverageReport, WidgetKind, WidgetLastRead,
    WidgetLibrarySourceOption, WidgetNowPlaying, WidgetPendingEvent, WidgetPlaylist, WidgetReciter,
    WidgetShelfItem, WidgetSituationalBundle, WidgetSnapshotDocument, WidgetSpotlightReciter,
    WidgetTasbeehEntry, WidgetThemeMode, WidgetTrack,
};
use bayaan_i18n::LocaleParityReport;
use bayaan_models::{LanguageCode, RewayahId};

use crate::m5_m6_m7_types::{FfiStorageBarSegments, FfiStorageUsageBreakdownInput};
use crate::types::{FfiCarTabKind, FfiStorageBreakdown};

fn clamp_u32(v: usize) -> u32 {
    v.min(u32::MAX as usize) as u32
}

// ═════════════════════════════════════════════════════════════════════════════
// 1. M8 Localization, Storage Manager & Content Catalog DTOs
// ═════════════════════════════════════════════════════════════════════════════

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
pub enum FfiLanguagePreferenceKind {
    System,
    Explicit,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedLanguagePreference {
    pub preference_kind: FfiLanguagePreferenceKind,
    pub explicit_language: Option<LanguageCode>,
    pub resolved_language: LanguageCode,
    pub is_rtl: bool,
    pub default_show_english_reading_aids: bool,
    pub default_show_transliteration: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiLocaleParityReport {
    pub namespace: String,
    pub base_key_count: u32,
    pub en_key_count: u32,
    pub ar_key_count: u32,
    pub missing_in_ar: Vec<String>,
    pub unexpected_in_ar: Vec<String>,
    pub incomplete_ar_plurals: Vec<String>,
    pub placeholder_mismatches: Vec<String>,
    pub is_clean: bool,
}

impl From<LocaleParityReport> for FfiLocaleParityReport {
    fn from(r: LocaleParityReport) -> Self {
        let is_clean = r.is_clean();
        Self {
            namespace: r.namespace,
            base_key_count: clamp_u32(r.base_key_count),
            en_key_count: clamp_u32(r.en_key_count),
            ar_key_count: clamp_u32(r.ar_key_count),
            missing_in_ar: r.missing_in_ar,
            unexpected_in_ar: r.unexpected_in_ar,
            incomplete_ar_plurals: r.incomplete_ar_plurals,
            placeholder_mismatches: r.placeholder_mismatches,
            is_clean,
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

// ═════════════════════════════════════════════════════════════════════════════
// 2. M8 Settings Metadata (External Links, Credits, Changelog, WhatsNew, Privacy)
// ═════════════════════════════════════════════════════════════════════════════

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

// ═════════════════════════════════════════════════════════════════════════════
// 3. M9 Shell Contract (5 Tabs, 32 Sheets) & Deep-Link / Widget Command Router
// ═════════════════════════════════════════════════════════════════════════════

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiPrimaryTabId {
    Home,
    Surahs,
    Search,
    Collection,
    Settings,
}

impl From<PrimaryTabId> for FfiPrimaryTabId {
    fn from(id: PrimaryTabId) -> Self {
        match id {
            PrimaryTabId::Home => Self::Home,
            PrimaryTabId::Surahs => Self::Surahs,
            PrimaryTabId::Search => Self::Search,
            PrimaryTabId::Collection => Self::Collection,
            PrimaryTabId::Settings => Self::Settings,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPrimaryTabSpec {
    pub index: u32,
    pub id: FfiPrimaryTabId,
    pub route_name: String,
    pub label_i18n_key: String,
    pub role: Option<String>,
}

impl From<&PrimaryTabSpec> for FfiPrimaryTabSpec {
    fn from(s: &PrimaryTabSpec) -> Self {
        Self {
            index: clamp_u32(s.index),
            id: s.id.into(),
            route_name: s.route_name.to_owned(),
            label_i18n_key: s.label_i18n_key.to_owned(),
            role: s.role.map(str::to_owned),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiSheetCategory {
    CatalogAndAudio,
    Collection,
    Playback,
    Mushaf,
    Adhkar,
    Tilawa,
}

impl From<SheetCategory> for FfiSheetCategory {
    fn from(c: SheetCategory) -> Self {
        match c {
            SheetCategory::CatalogAndAudio => Self::CatalogAndAudio,
            SheetCategory::Collection => Self::Collection,
            SheetCategory::Playback => Self::Playback,
            SheetCategory::Mushaf => Self::Mushaf,
            SheetCategory::Adhkar => Self::Adhkar,
            SheetCategory::Tilawa => Self::Tilawa,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRegisteredSheetSpec {
    pub index: u32,
    pub wire_id: String,
    pub component_name: String,
    pub category: FfiSheetCategory,
    pub returns_value: bool,
}

impl From<&RegisteredSheetSpec> for FfiRegisteredSheetSpec {
    fn from(s: &RegisteredSheetSpec) -> Self {
        Self {
            index: clamp_u32(s.index),
            wire_id: s.wire_id.to_owned(),
            component_name: s.component_name.to_owned(),
            category: s.category.into(),
            returns_value: s.returns_value,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiSheetClassification {
    Registered { spec: FfiRegisteredSheetSpec },
    Retired { replacement_wire_id: String },
    Unknown,
}

impl From<SheetClassification> for FfiSheetClassification {
    fn from(c: SheetClassification) -> Self {
        match c {
            SheetClassification::Registered(spec) => Self::Registered { spec: spec.into() },
            SheetClassification::Retired {
                replacement_wire_id,
            } => Self::Retired {
                replacement_wire_id: replacement_wire_id.to_owned(),
            },
            SheetClassification::Unknown => Self::Unknown,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiDeepLinkSource {
    CustomScheme,
    DevScheme,
    UniversalLink,
}

impl From<DeepLinkSource> for FfiDeepLinkSource {
    fn from(s: DeepLinkSource) -> Self {
        match s {
            DeepLinkSource::CustomScheme => Self::CustomScheme,
            DeepLinkSource::DevScheme => Self::DevScheme,
            DeepLinkSource::UniversalLink => Self::UniversalLink,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiDeepLinkThemeHint {
    Light,
    Dark,
}

impl From<DeepLinkThemeHint> for FfiDeepLinkThemeHint {
    fn from(t: DeepLinkThemeHint) -> Self {
        match t {
            DeepLinkThemeHint::Light => Self::Light,
            DeepLinkThemeHint::Dark => Self::Dark,
        }
    }
}

impl From<FfiDeepLinkThemeHint> for DeepLinkThemeHint {
    fn from(t: FfiDeepLinkThemeHint) -> Self {
        match t {
            FfiDeepLinkThemeHint::Light => Self::Light,
            FfiDeepLinkThemeHint::Dark => Self::Dark,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiDeepLinkPatternKind {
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

impl From<DeepLinkPatternKind> for FfiDeepLinkPatternKind {
    fn from(k: DeepLinkPatternKind) -> Self {
        match k {
            DeepLinkPatternKind::Player => Self::Player,
            DeepLinkPatternKind::AdhkarPlaying => Self::AdhkarPlaying,
            DeepLinkPatternKind::AdhkarRoot => Self::AdhkarRoot,
            DeepLinkPatternKind::AdhkarCategory => Self::AdhkarCategory,
            DeepLinkPatternKind::AdhkarCategoryFocused => Self::AdhkarCategoryFocused,
            DeepLinkPatternKind::AdhkarReader => Self::AdhkarReader,
            DeepLinkPatternKind::MushafPage => Self::MushafPage,
            DeepLinkPatternKind::MushafQuery => Self::MushafQuery,
            DeepLinkPatternKind::QuranSurah => Self::QuranSurah,
            DeepLinkPatternKind::QuranVerse => Self::QuranVerse,
            DeepLinkPatternKind::ReciterRecitation => Self::ReciterRecitation,
            DeepLinkPatternKind::CollectionDownloads => Self::CollectionDownloads,
            DeepLinkPatternKind::CollectionPlaylists => Self::CollectionPlaylists,
            DeepLinkPatternKind::ShareExtensionHandoff => Self::ShareExtensionHandoff,
            DeepLinkPatternKind::DevRecitationSpike => Self::DevRecitationSpike,
            DeepLinkPatternKind::WidgetAction => Self::WidgetAction,
            DeepLinkPatternKind::ReciterProfile => Self::ReciterProfile,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetAmbientSound {
    Rain,
    Forest,
    Ocean,
    Stream,
    Thunder,
    Fireplace,
    Wind,
}

impl From<WidgetAmbientSound> for FfiWidgetAmbientSound {
    fn from(s: WidgetAmbientSound) -> Self {
        match s {
            WidgetAmbientSound::Rain => Self::Rain,
            WidgetAmbientSound::Forest => Self::Forest,
            WidgetAmbientSound::Ocean => Self::Ocean,
            WidgetAmbientSound::Stream => Self::Stream,
            WidgetAmbientSound::Thunder => Self::Thunder,
            WidgetAmbientSound::Fireplace => Self::Fireplace,
            WidgetAmbientSound::Wind => Self::Wind,
        }
    }
}

impl From<FfiWidgetAmbientSound> for WidgetAmbientSound {
    fn from(s: FfiWidgetAmbientSound) -> Self {
        match s {
            FfiWidgetAmbientSound::Rain => Self::Rain,
            FfiWidgetAmbientSound::Forest => Self::Forest,
            FfiWidgetAmbientSound::Ocean => Self::Ocean,
            FfiWidgetAmbientSound::Stream => Self::Stream,
            FfiWidgetAmbientSound::Thunder => Self::Thunder,
            FfiWidgetAmbientSound::Fireplace => Self::Fireplace,
            FfiWidgetAmbientSound::Wind => Self::Wind,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiWidgetCommand {
    SetPlayback {
        playing: bool,
    },
    PlayTrack {
        surah_id: u16,
        reciter_id: Option<String>,
        rewayat_id: Option<String>,
        ayah: Option<u16>,
    },
    PlayReciter {
        reciter_id: String,
    },
    PlayPlaylist {
        playlist_id: String,
        item_id: Option<String>,
    },
    StartBedtime {
        surah_id: u16,
        reciter_id: Option<String>,
        sleep_minutes: u32,
        ambient: Option<FfiWidgetAmbientSound>,
    },
    PlayAdhkar {
        super_id: String,
        dhikr_id: Option<String>,
    },
    SetAdhkarPlayback {
        playing: bool,
    },
}

impl From<WidgetCommand> for FfiWidgetCommand {
    fn from(c: WidgetCommand) -> Self {
        match c {
            WidgetCommand::SetPlayback { playing } => Self::SetPlayback { playing },
            WidgetCommand::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            } => Self::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            },
            WidgetCommand::PlayReciter { reciter_id } => Self::PlayReciter { reciter_id },
            WidgetCommand::PlayPlaylist {
                playlist_id,
                item_id,
            } => Self::PlayPlaylist {
                playlist_id,
                item_id,
            },
            WidgetCommand::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient,
            } => Self::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient: ambient.map(Into::into),
            },
            WidgetCommand::PlayAdhkar { super_id, dhikr_id } => {
                Self::PlayAdhkar { super_id, dhikr_id }
            }
            WidgetCommand::SetAdhkarPlayback { playing } => Self::SetAdhkarPlayback { playing },
        }
    }
}

impl From<FfiWidgetCommand> for WidgetCommand {
    fn from(c: FfiWidgetCommand) -> Self {
        match c {
            FfiWidgetCommand::SetPlayback { playing } => Self::SetPlayback { playing },
            FfiWidgetCommand::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            } => Self::PlayTrack {
                surah_id,
                reciter_id,
                rewayat_id,
                ayah,
            },
            FfiWidgetCommand::PlayReciter { reciter_id } => Self::PlayReciter { reciter_id },
            FfiWidgetCommand::PlayPlaylist {
                playlist_id,
                item_id,
            } => Self::PlayPlaylist {
                playlist_id,
                item_id,
            },
            FfiWidgetCommand::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient,
            } => Self::StartBedtime {
                surah_id,
                reciter_id,
                sleep_minutes,
                ambient: ambient.map(Into::into),
            },
            FfiWidgetCommand::PlayAdhkar { super_id, dhikr_id } => {
                Self::PlayAdhkar { super_id, dhikr_id }
            }
            FfiWidgetCommand::SetAdhkarPlayback { playing } => Self::SetAdhkarPlayback { playing },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCommandDrainPlan {
    pub commands: Vec<FfiWidgetCommand>,
    pub handled_through_ms: i64,
    pub stale_dropped: u32,
    pub force_continue_listening_reload: bool,
}

impl From<WidgetCommandDrainPlan> for FfiWidgetCommandDrainPlan {
    fn from(p: WidgetCommandDrainPlan) -> Self {
        Self {
            commands: p.commands.into_iter().map(Into::into).collect(),
            handled_through_ms: p.handled_through_ms,
            stale_dropped: clamp_u32(p.stale_dropped),
            force_continue_listening_reload: p.force_continue_listening_reload,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiDeepLinkRoute {
    Player,
    AdhkarPlaying,
    AdhkarRoot,
    AdhkarCategory {
        super_id: String,
        focus_dhikr_id: Option<String>,
    },
    AdhkarReader {
        super_id: String,
        dhikr_id: String,
    },
    MushafPage {
        page: u16,
        theme: Option<FfiDeepLinkThemeHint>,
    },
    MushafQuery {
        page: Option<u16>,
        surah: Option<u16>,
        ayah: Option<u16>,
        anchor: Option<String>,
        rewayah: Option<RewayahId>,
        theme: Option<FfiDeepLinkThemeHint>,
    },
    QuranSurah {
        surah: u16,
        ayah: Option<u16>,
        rewayah: Option<RewayahId>,
        theme: Option<FfiDeepLinkThemeHint>,
    },
    QuranVerse {
        surah: u16,
        ayah: u16,
        rewayah: Option<RewayahId>,
        word: Option<u16>,
        theme: Option<FfiDeepLinkThemeHint>,
    },
    ReciterRecitation {
        slug: String,
        surah: u16,
        rewayah_id: Option<String>,
        start_seconds: Option<u32>,
    },
    ReciterProfile {
        slug: String,
    },
    CollectionDownloads,
    CollectionPlaylists,
    ShareExtensionHandoff {
        defaults_key: String,
        nonce: Option<String>,
        redirect_type: Option<String>,
    },
    DevRecitationSpike,
    WidgetAction {
        command: FfiWidgetCommand,
    },
}

impl From<DeepLinkRoute> for FfiDeepLinkRoute {
    fn from(r: DeepLinkRoute) -> Self {
        match r {
            DeepLinkRoute::Player => Self::Player,
            DeepLinkRoute::AdhkarPlaying => Self::AdhkarPlaying,
            DeepLinkRoute::AdhkarRoot => Self::AdhkarRoot,
            DeepLinkRoute::AdhkarCategory {
                super_id,
                focus_dhikr_id,
            } => Self::AdhkarCategory {
                super_id,
                focus_dhikr_id,
            },
            DeepLinkRoute::AdhkarReader { super_id, dhikr_id } => {
                Self::AdhkarReader { super_id, dhikr_id }
            }
            DeepLinkRoute::MushafPage { page, theme } => Self::MushafPage {
                page,
                theme: theme.map(Into::into),
            },
            DeepLinkRoute::MushafQuery {
                page,
                surah,
                ayah,
                anchor,
                rewayah,
                theme,
            } => Self::MushafQuery {
                page,
                surah,
                ayah,
                anchor,
                rewayah,
                theme: theme.map(Into::into),
            },
            DeepLinkRoute::QuranSurah {
                surah,
                ayah,
                rewayah,
                theme,
            } => Self::QuranSurah {
                surah,
                ayah,
                rewayah,
                theme: theme.map(Into::into),
            },
            DeepLinkRoute::QuranVerse {
                surah,
                ayah,
                rewayah,
                word,
                theme,
            } => Self::QuranVerse {
                surah,
                ayah,
                rewayah,
                word,
                theme: theme.map(Into::into),
            },
            DeepLinkRoute::ReciterRecitation {
                slug,
                surah,
                rewayah_id,
                start_seconds,
            } => Self::ReciterRecitation {
                slug,
                surah,
                rewayah_id,
                start_seconds,
            },
            DeepLinkRoute::ReciterProfile { slug } => Self::ReciterProfile { slug },
            DeepLinkRoute::CollectionDownloads => Self::CollectionDownloads,
            DeepLinkRoute::CollectionPlaylists => Self::CollectionPlaylists,
            DeepLinkRoute::ShareExtensionHandoff {
                defaults_key,
                nonce,
                redirect_type,
            } => Self::ShareExtensionHandoff {
                defaults_key,
                nonce,
                redirect_type,
            },
            DeepLinkRoute::DevRecitationSpike => Self::DevRecitationSpike,
            DeepLinkRoute::WidgetAction { command } => Self::WidgetAction {
                command: command.into(),
            },
        }
    }
}

impl From<FfiDeepLinkRoute> for DeepLinkRoute {
    fn from(r: FfiDeepLinkRoute) -> Self {
        match r {
            FfiDeepLinkRoute::Player => Self::Player,
            FfiDeepLinkRoute::AdhkarPlaying => Self::AdhkarPlaying,
            FfiDeepLinkRoute::AdhkarRoot => Self::AdhkarRoot,
            FfiDeepLinkRoute::AdhkarCategory {
                super_id,
                focus_dhikr_id,
            } => Self::AdhkarCategory {
                super_id,
                focus_dhikr_id,
            },
            FfiDeepLinkRoute::AdhkarReader { super_id, dhikr_id } => {
                Self::AdhkarReader { super_id, dhikr_id }
            }
            FfiDeepLinkRoute::MushafPage { page, theme } => Self::MushafPage {
                page,
                theme: theme.map(Into::into),
            },
            FfiDeepLinkRoute::MushafQuery {
                page,
                surah,
                ayah,
                anchor,
                rewayah,
                theme,
            } => Self::MushafQuery {
                page,
                surah,
                ayah,
                anchor,
                rewayah,
                theme: theme.map(Into::into),
            },
            FfiDeepLinkRoute::QuranSurah {
                surah,
                ayah,
                rewayah,
                theme,
            } => Self::QuranSurah {
                surah,
                ayah,
                rewayah,
                theme: theme.map(Into::into),
            },
            FfiDeepLinkRoute::QuranVerse {
                surah,
                ayah,
                rewayah,
                word,
                theme,
            } => Self::QuranVerse {
                surah,
                ayah,
                rewayah,
                word,
                theme: theme.map(Into::into),
            },
            FfiDeepLinkRoute::ReciterRecitation {
                slug,
                surah,
                rewayah_id,
                start_seconds,
            } => Self::ReciterRecitation {
                slug,
                surah,
                rewayah_id,
                start_seconds,
            },
            FfiDeepLinkRoute::ReciterProfile { slug } => Self::ReciterProfile { slug },
            FfiDeepLinkRoute::CollectionDownloads => Self::CollectionDownloads,
            FfiDeepLinkRoute::CollectionPlaylists => Self::CollectionPlaylists,
            FfiDeepLinkRoute::ShareExtensionHandoff {
                defaults_key,
                nonce,
                redirect_type,
            } => Self::ShareExtensionHandoff {
                defaults_key,
                nonce,
                redirect_type,
            },
            FfiDeepLinkRoute::DevRecitationSpike => Self::DevRecitationSpike,
            FfiDeepLinkRoute::WidgetAction { command } => Self::WidgetAction {
                command: command.into(),
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiParsedDeepLink {
    pub route: FfiDeepLinkRoute,
    pub pattern: FfiDeepLinkPatternKind,
    pub source: FfiDeepLinkSource,
    pub canonical_url: String,
    pub is_dev_only: bool,
    pub reuses_single_mushaf_instance: bool,
    pub cancels_cold_mushaf_restore: bool,
}

impl From<ParsedDeepLink> for FfiParsedDeepLink {
    fn from(p: ParsedDeepLink) -> Self {
        Self {
            route: p.route.into(),
            pattern: p.pattern.into(),
            source: p.source.into(),
            canonical_url: p.canonical_url,
            is_dev_only: p.is_dev_only,
            reuses_single_mushaf_instance: p.reuses_single_mushaf_instance,
            cancels_cold_mushaf_restore: p.cancels_cold_mushaf_restore,
        }
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 4. M9 Complete Widgets, ControlWidgets, Live Activities & Tasbeeh DTOs (IR-AND-003)
// ═════════════════════════════════════════════════════════════════════════════

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetKind {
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

impl From<WidgetKind> for FfiWidgetKind {
    fn from(k: WidgetKind) -> Self {
        match k {
            WidgetKind::ContinueListening => Self::ContinueListening,
            WidgetKind::ContinueReading => Self::ContinueReading,
            WidgetKind::QuickSurah => Self::QuickSurah,
            WidgetKind::PinnedReciter => Self::PinnedReciter,
            WidgetKind::AyahOfTheDay => Self::AyahOfTheDay,
            WidgetKind::Tasbeeh => Self::Tasbeeh,
            WidgetKind::ListeningAccessory => Self::ListeningAccessory,
            WidgetKind::VerseOfTheDayAccessory => Self::VerseOfTheDayAccessory,
            WidgetKind::RecentlyPlayed => Self::RecentlyPlayed,
            WidgetKind::LibraryShelf => Self::LibraryShelf,
            WidgetKind::Bedtime => Self::Bedtime,
            WidgetKind::ReciterSpotlight => Self::ReciterSpotlight,
            WidgetKind::Adhkar => Self::Adhkar,
            WidgetKind::BayaanNow => Self::BayaanNow,
        }
    }
}

impl From<FfiWidgetKind> for WidgetKind {
    fn from(k: FfiWidgetKind) -> Self {
        match k {
            FfiWidgetKind::ContinueListening => Self::ContinueListening,
            FfiWidgetKind::ContinueReading => Self::ContinueReading,
            FfiWidgetKind::QuickSurah => Self::QuickSurah,
            FfiWidgetKind::PinnedReciter => Self::PinnedReciter,
            FfiWidgetKind::AyahOfTheDay => Self::AyahOfTheDay,
            FfiWidgetKind::Tasbeeh => Self::Tasbeeh,
            FfiWidgetKind::ListeningAccessory => Self::ListeningAccessory,
            FfiWidgetKind::VerseOfTheDayAccessory => Self::VerseOfTheDayAccessory,
            FfiWidgetKind::RecentlyPlayed => Self::RecentlyPlayed,
            FfiWidgetKind::LibraryShelf => Self::LibraryShelf,
            FfiWidgetKind::Bedtime => Self::Bedtime,
            FfiWidgetKind::ReciterSpotlight => Self::ReciterSpotlight,
            FfiWidgetKind::Adhkar => Self::Adhkar,
            FfiWidgetKind::BayaanNow => Self::BayaanNow,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetThemeMode {
    Light,
    Dark,
    System,
}

impl From<WidgetThemeMode> for FfiWidgetThemeMode {
    fn from(t: WidgetThemeMode) -> Self {
        match t {
            WidgetThemeMode::Light => Self::Light,
            WidgetThemeMode::Dark => Self::Dark,
            WidgetThemeMode::System => Self::System,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetTrack {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub artwork_file: Option<String>,
    pub is_user_upload: bool,
}

impl From<WidgetTrack> for FfiWidgetTrack {
    fn from(t: WidgetTrack) -> Self {
        Self {
            surah_id: t.surah_id,
            surah_name: t.surah_name,
            reciter_id: t.reciter_id,
            reciter_name: t.reciter_name,
            rewayat_id: t.rewayat_id,
            artwork_file: t.artwork_file,
            is_user_upload: t.is_user_upload,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: Option<String>,
}

impl From<WidgetReciter> for FfiWidgetReciter {
    fn from(r: WidgetReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            artwork_file: r.artwork_file,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWidgetNowPlaying {
    pub track: FfiWidgetTrack,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
}

impl From<WidgetNowPlaying> for FfiWidgetNowPlaying {
    fn from(n: WidgetNowPlaying) -> Self {
        Self {
            track: n.track.into(),
            is_playing: n.is_playing,
            position_sec: n.position_sec,
            duration_sec: n.duration_sec,
            rate: n.rate,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetLastRead {
    pub page: u16,
    pub surah_id: u16,
    pub surah_name: String,
    pub juz: u8,
    pub opening_text: String,
}

impl From<WidgetLastRead> for FfiWidgetLastRead {
    fn from(l: WidgetLastRead) -> Self {
        Self {
            page: l.page,
            surah_id: l.surah_id,
            surah_name: l.surah_name,
            juz: l.juz,
            opening_text: l.opening_text,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetTasbeehEntry {
    pub count: u32,
    pub target: u32,
    pub day: String,
}

impl From<WidgetTasbeehEntry> for FfiWidgetTasbeehEntry {
    fn from(e: WidgetTasbeehEntry) -> Self {
        Self {
            count: e.count,
            target: e.target,
            day: e.day,
        }
    }
}

impl From<FfiWidgetTasbeehEntry> for WidgetTasbeehEntry {
    fn from(e: FfiWidgetTasbeehEntry) -> Self {
        Self {
            count: e.count,
            target: e.target,
            day: e.day,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarPlayback {
    pub super_id: String,
    pub dhikr_id: String,
    pub is_playing: bool,
}

impl From<WidgetAdhkarPlayback> for FfiWidgetAdhkarPlayback {
    fn from(a: WidgetAdhkarPlayback) -> Self {
        Self {
            super_id: a.super_id,
            dhikr_id: a.dhikr_id,
            is_playing: a.is_playing,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWidgetSnapshotDocument {
    pub version: u32,
    pub generated_at: i64,
    pub theme: FfiWidgetThemeMode,
    pub now_playing: Option<FfiWidgetNowPlaying>,
    pub up_next: Vec<FfiWidgetTrack>,
    pub recent: Vec<FfiWidgetTrack>,
    pub default_reciter: Option<FfiWidgetReciter>,
    pub reciter_recents: HashMap<String, Vec<FfiWidgetTrack>>,
    pub last_read: Option<FfiWidgetLastRead>,
    pub tasbeeh: HashMap<String, FfiWidgetTasbeehEntry>,
    pub adhkar: Option<FfiWidgetAdhkarPlayback>,
}

impl From<WidgetSnapshotDocument> for FfiWidgetSnapshotDocument {
    fn from(d: WidgetSnapshotDocument) -> Self {
        Self {
            version: d.version,
            generated_at: d.generated_at,
            theme: d.theme.into(),
            now_playing: d.now_playing.map(Into::into),
            up_next: d.up_next.into_iter().map(Into::into).collect(),
            recent: d.recent.into_iter().map(Into::into).collect(),
            default_reciter: d.default_reciter.map(Into::into),
            reciter_recents: d
                .reciter_recents
                .into_iter()
                .map(|(k, v)| (k, v.into_iter().map(Into::into).collect()))
                .collect(),
            last_read: d.last_read.map(Into::into),
            tasbeeh: d.tasbeeh.into_iter().map(|(k, v)| (k, v.into())).collect(),
            adhkar: d.adhkar.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetShelfItem {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_id: String,
    pub reciter_name: String,
    pub rewayat_id: Option<String>,
    pub item_id: Option<String>,
}

impl From<WidgetShelfItem> for FfiWidgetShelfItem {
    fn from(i: WidgetShelfItem) -> Self {
        Self {
            surah_id: i.surah_id,
            surah_name: i.surah_name,
            reciter_id: i.reciter_id,
            reciter_name: i.reciter_name,
            rewayat_id: i.rewayat_id,
            item_id: i.item_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetPlaylist {
    pub id: String,
    pub name: String,
    pub item_count: u32,
    pub items: Vec<FfiWidgetShelfItem>,
}

impl From<WidgetPlaylist> for FfiWidgetPlaylist {
    fn from(p: WidgetPlaylist) -> Self {
        Self {
            id: p.id,
            name: p.name,
            item_count: clamp_u32(p.item_count),
            items: p.items.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetSpotlightReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
    pub surah_ids: Vec<u16>,
}

impl From<WidgetSpotlightReciter> for FfiWidgetSpotlightReciter {
    fn from(s: WidgetSpotlightReciter) -> Self {
        Self {
            id: s.id,
            name: s.name,
            artwork_file: s.artwork_file,
            surah_ids: s.surah_ids,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetContentDocument {
    pub version: u32,
    pub generated_at: i64,
    pub downloads: Vec<FfiWidgetShelfItem>,
    pub download_count: u32,
    pub playlists: Vec<FfiWidgetPlaylist>,
    pub spotlight: Vec<FfiWidgetSpotlightReciter>,
    pub sleep_timer_ends_at: Option<i64>,
}

impl From<WidgetContentDocument> for FfiWidgetContentDocument {
    fn from(c: WidgetContentDocument) -> Self {
        Self {
            version: c.version,
            generated_at: c.generated_at,
            downloads: c.downloads.into_iter().map(Into::into).collect(),
            download_count: clamp_u32(c.download_count),
            playlists: c.playlists.into_iter().map(Into::into).collect(),
            spotlight: c.spotlight.into_iter().map(Into::into).collect(),
            sleep_timer_ends_at: c.sleep_timer_ends_at,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCatalogReciter {
    pub id: String,
    pub name: String,
    pub artwork_file: String,
}

impl From<WidgetCatalogReciter> for FfiWidgetCatalogReciter {
    fn from(r: WidgetCatalogReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            artwork_file: r.artwork_file,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCatalogDhikr {
    pub id: String,
    pub arabic: String,
    pub translation: Option<String>,
    pub repeat_count: u32,
}

impl From<WidgetCatalogDhikr> for FfiWidgetCatalogDhikr {
    fn from(d: WidgetCatalogDhikr) -> Self {
        Self {
            id: d.id,
            arabic: d.arabic,
            translation: d.translation,
            repeat_count: d.repeat_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetLibrarySourceOption {
    pub id: String,
    pub title: String,
}

impl From<WidgetLibrarySourceOption> for FfiWidgetLibrarySourceOption {
    fn from(o: WidgetLibrarySourceOption) -> Self {
        Self {
            id: o.id,
            title: o.title,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCatalogDocument {
    pub version: u32,
    pub reciters: Vec<FfiWidgetCatalogReciter>,
    pub adhkar: Vec<FfiWidgetCatalogDhikr>,
    pub surah_defaults: Vec<u16>,
    pub sleep_minute_options: Vec<u32>,
    pub ambient_options: Vec<String>,
    pub library_sources: Vec<FfiWidgetLibrarySourceOption>,
}

impl From<WidgetCatalogDocument> for FfiWidgetCatalogDocument {
    fn from(c: WidgetCatalogDocument) -> Self {
        Self {
            version: c.version,
            reciters: c.reciters.into_iter().map(Into::into).collect(),
            adhkar: c.adhkar.into_iter().map(Into::into).collect(),
            surah_defaults: c.surah_defaults.to_vec(),
            sleep_minute_options: c.sleep_minute_options.to_vec(),
            ambient_options: c.ambient_options,
            library_sources: c.library_sources.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiStaticAyahEntry {
    pub key: String,
    pub surah_id: u16,
    pub ayah: u16,
    pub surah_name: String,
    pub arabic: String,
    pub translation: String,
}

impl From<StaticAyahEntry> for FfiStaticAyahEntry {
    fn from(e: StaticAyahEntry) -> Self {
        Self {
            key: e.key,
            surah_id: e.surah_id,
            ayah: e.ayah,
            surah_name: e.surah_name,
            arabic: e.arabic,
            translation: e.translation,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAyahOfTheDayState {
    pub ayah: FfiStaticAyahEntry,
    pub reference: String,
    pub deep_link: String,
}

impl From<AyahOfTheDayState> for FfiAyahOfTheDayState {
    fn from(a: AyahOfTheDayState) -> Self {
        Self {
            ayah: a.ayah.into(),
            reference: a.reference,
            deep_link: a.deep_link,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetAdhkarPeriodKind {
    Morning,
    Evening,
}

impl From<WidgetAdhkarPeriodKind> for FfiWidgetAdhkarPeriodKind {
    fn from(p: WidgetAdhkarPeriodKind) -> Self {
        match p {
            WidgetAdhkarPeriodKind::Morning => Self::Morning,
            WidgetAdhkarPeriodKind::Evening => Self::Evening,
        }
    }
}

impl From<FfiWidgetAdhkarPeriodKind> for WidgetAdhkarPeriodKind {
    fn from(p: FfiWidgetAdhkarPeriodKind) -> Self {
        match p {
            FfiWidgetAdhkarPeriodKind::Morning => Self::Morning,
            FfiWidgetAdhkarPeriodKind::Evening => Self::Evening,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetBayaanNowMode {
    Listening,
    MorningAdhkar,
    EveningAdhkar,
    Bedtime,
}

impl From<WidgetBayaanNowMode> for FfiWidgetBayaanNowMode {
    fn from(m: WidgetBayaanNowMode) -> Self {
        match m {
            WidgetBayaanNowMode::Listening => Self::Listening,
            WidgetBayaanNowMode::MorningAdhkar => Self::MorningAdhkar,
            WidgetBayaanNowMode::EveningAdhkar => Self::EveningAdhkar,
            WidgetBayaanNowMode::Bedtime => Self::Bedtime,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiBedtimeWidgetConfig {
    pub surah_id: u16,
    pub reciter_id: Option<String>,
    pub reciter_name: Option<String>,
    pub sleep_minutes: u32,
    pub ambient: Option<FfiWidgetAmbientSound>,
}

impl From<BedtimeWidgetConfig> for FfiBedtimeWidgetConfig {
    fn from(c: BedtimeWidgetConfig) -> Self {
        Self {
            surah_id: c.surah_id,
            reciter_id: c.reciter_id,
            reciter_name: c.reciter_name,
            sleep_minutes: c.sleep_minutes,
            ambient: c.ambient.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiBedtimeWidgetState {
    pub config: FfiBedtimeWidgetConfig,
    pub surah_name: String,
    pub sleep_timer_active: bool,
    pub sleep_timer_ends_at_ms: Option<i64>,
    pub relevance: f32,
}

impl From<BedtimeWidgetState> for FfiBedtimeWidgetState {
    fn from(b: BedtimeWidgetState) -> Self {
        Self {
            config: b.config.into(),
            surah_name: b.surah_name,
            sleep_timer_active: b.sleep_timer_active,
            sleep_timer_ends_at_ms: b.sleep_timer_ends_at_ms,
            relevance: b.relevance,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarSessionState {
    pub period: FfiWidgetAdhkarPeriodKind,
    pub day: String,
    pub index: u32,
    pub remaining: u32,
    pub completed: bool,
    pub started_at_ms: Option<i64>,
}

impl From<WidgetAdhkarSessionState> for FfiWidgetAdhkarSessionState {
    fn from(s: WidgetAdhkarSessionState) -> Self {
        Self {
            period: s.period.into(),
            day: s.day,
            index: clamp_u32(s.index),
            remaining: s.remaining,
            completed: s.completed,
            started_at_ms: s.started_at_ms,
        }
    }
}

impl From<FfiWidgetAdhkarSessionState> for WidgetAdhkarSessionState {
    fn from(s: FfiWidgetAdhkarSessionState) -> Self {
        Self {
            period: s.period.into(),
            day: s.day,
            index: s.index as usize,
            remaining: s.remaining,
            completed: s.completed,
            started_at_ms: s.started_at_ms,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiWidgetAdhkarSessionAction {
    Next,
    Prev,
    Count,
    Restart,
}

impl From<FfiWidgetAdhkarSessionAction> for WidgetAdhkarSessionAction {
    fn from(a: FfiWidgetAdhkarSessionAction) -> Self {
        match a {
            FfiWidgetAdhkarSessionAction::Next => Self::Next,
            FfiWidgetAdhkarSessionAction::Prev => Self::Prev,
            FfiWidgetAdhkarSessionAction::Count => Self::Count,
            FfiWidgetAdhkarSessionAction::Restart => Self::Restart,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarSessionCompletion {
    pub category: String,
    pub duration_ms: i64,
    pub dhikr_count: u32,
    pub completed_at_ms: i64,
}

impl From<WidgetAdhkarSessionCompletion> for FfiWidgetAdhkarSessionCompletion {
    fn from(c: WidgetAdhkarSessionCompletion) -> Self {
        Self {
            category: c.category,
            duration_ms: c.duration_ms,
            dhikr_count: clamp_u32(c.dhikr_count),
            completed_at_ms: c.completed_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetAdhkarSessionStep {
    pub state: FfiWidgetAdhkarSessionState,
    pub completion: Option<FfiWidgetAdhkarSessionCompletion>,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAdhkarWidgetState {
    pub period: FfiWidgetAdhkarPeriodKind,
    pub super_id: String,
    pub session_day: String,
    pub relevance: f32,
    pub small_deep_link: String,
    pub session_deep_link: String,
}

impl From<AdhkarWidgetState> for FfiAdhkarWidgetState {
    fn from(s: AdhkarWidgetState) -> Self {
        Self {
            period: s.period.into(),
            super_id: s.super_id,
            session_day: s.session_day,
            relevance: s.relevance,
            small_deep_link: s.small_deep_link,
            session_deep_link: s.session_deep_link,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiBayaanNowWidgetState {
    pub mode: FfiWidgetBayaanNowMode,
    pub relevance: f32,
    pub next_boundary_minutes: u32,
}

impl From<BayaanNowWidgetState> for FfiBayaanNowWidgetState {
    fn from(s: BayaanNowWidgetState) -> Self {
        Self {
            mode: s.mode.into(),
            relevance: s.relevance,
            next_boundary_minutes: s.next_boundary_minutes,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPinnedReciterRow {
    pub surah_id: u16,
    pub rewayat_id: Option<String>,
}

impl From<PinnedReciterRow> for FfiPinnedReciterRow {
    fn from(r: PinnedReciterRow) -> Self {
        Self {
            surah_id: r.surah_id,
            rewayat_id: r.rewayat_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiPinnedReciterWidgetState {
    Ready {
        id: String,
        name: String,
        artwork_file: Option<String>,
        rows: Vec<FfiPinnedReciterRow>,
    },
    Unavailable,
    Unset,
}

impl From<PinnedReciterWidgetState> for FfiPinnedReciterWidgetState {
    fn from(s: PinnedReciterWidgetState) -> Self {
        match s {
            PinnedReciterWidgetState::Ready {
                id,
                name,
                artwork_file,
                rows,
            } => Self::Ready {
                id,
                name,
                artwork_file,
                rows: rows.into_iter().map(Into::into).collect(),
            },
            PinnedReciterWidgetState::Unavailable => Self::Unavailable,
            PinnedReciterWidgetState::Unset => Self::Unset,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRecentlyPlayedWidgetShelf {
    pub tracks: Vec<FfiWidgetTrack>,
    pub is_suggestion: bool,
}

impl From<RecentlyPlayedWidgetShelf> for FfiRecentlyPlayedWidgetShelf {
    fn from(s: RecentlyPlayedWidgetShelf) -> Self {
        Self {
            tracks: s.tracks.into_iter().map(Into::into).collect(),
            is_suggestion: s.is_suggestion,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLibraryShelfWidgetState {
    Downloads {
        items: Vec<FfiWidgetShelfItem>,
        count: u32,
        deep_link: String,
    },
    Playlist {
        playlist: FfiWidgetPlaylist,
        deep_link: String,
    },
    PlaylistUnavailable {
        deep_link: String,
    },
    NoContent {
        deep_link: String,
    },
}

impl From<LibraryShelfWidgetState> for FfiLibraryShelfWidgetState {
    fn from(s: LibraryShelfWidgetState) -> Self {
        match s {
            LibraryShelfWidgetState::Downloads {
                items,
                count,
                deep_link,
            } => Self::Downloads {
                items: items.into_iter().map(Into::into).collect(),
                count: clamp_u32(count),
                deep_link,
            },
            LibraryShelfWidgetState::Playlist {
                playlist,
                deep_link,
            } => Self::Playlist {
                playlist: playlist.into(),
                deep_link,
            },
            LibraryShelfWidgetState::PlaylistUnavailable { deep_link } => {
                Self::PlaylistUnavailable { deep_link }
            }
            LibraryShelfWidgetState::NoContent { deep_link } => Self::NoContent { deep_link },
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPlaybackControlSnapshot {
    pub is_playing: bool,
    pub has_track: bool,
    pub surah_name: Option<String>,
    pub reciter_name: Option<String>,
}

impl From<PlaybackControlSnapshot> for FfiPlaybackControlSnapshot {
    fn from(c: PlaybackControlSnapshot) -> Self {
        Self {
            is_playing: c.is_playing,
            has_track: c.has_track,
            surah_name: c.surah_name,
            reciter_name: c.reciter_name,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPlaySurahControlSnapshot {
    pub surah_id: u16,
    pub surah_name: String,
    pub default_reciter_id: Option<String>,
    pub default_reciter_name: Option<String>,
}

impl From<PlaySurahControlSnapshot> for FfiPlaySurahControlSnapshot {
    fn from(c: PlaySurahControlSnapshot) -> Self {
        Self {
            surah_id: c.surah_id,
            surah_name: c.surah_name,
            default_reciter_id: c.default_reciter_id,
            default_reciter_name: c.default_reciter_name,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiControlWidgetsBundle {
    pub playback_control: FfiPlaybackControlSnapshot,
    pub play_surah_control: FfiPlaySurahControlSnapshot,
}

impl From<ControlWidgetsBundle> for FfiControlWidgetsBundle {
    fn from(c: ControlWidgetsBundle) -> Self {
        Self {
            playback_control: c.playback_control.into(),
            play_surah_control: c.play_surah_control.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiNowPlayingActivityAyah {
    pub number: u16,
    pub count: u16,
    pub text: String,
}

impl From<NowPlayingActivityAyah> for FfiNowPlayingActivityAyah {
    fn from(a: NowPlayingActivityAyah) -> Self {
        Self {
            number: a.number,
            count: a.count,
            text: a.text,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiNowPlayingActivityState {
    pub surah_id: u16,
    pub surah_name: String,
    pub reciter_name: String,
    pub artwork_file: Option<String>,
    pub is_playing: bool,
    pub position_sec: f64,
    pub duration_sec: f64,
    pub rate: f64,
    pub anchor_at: i64,
    pub ayah: Option<FfiNowPlayingActivityAyah>,
    pub deep_link: String,
}

impl From<NowPlayingActivityState> for FfiNowPlayingActivityState {
    fn from(s: NowPlayingActivityState) -> Self {
        Self {
            surah_id: s.surah_id,
            surah_name: s.surah_name,
            reciter_name: s.reciter_name,
            artwork_file: s.artwork_file,
            is_playing: s.is_playing,
            position_sec: s.position_sec,
            duration_sec: s.duration_sec,
            rate: s.rate,
            anchor_at: s.anchor_at,
            ayah: s.ayah.map(Into::into),
            deep_link: s.deep_link,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAdhkarSessionActivityState {
    pub list_title: String,
    pub preview: String,
    pub position: u32,
    pub total: u32,
    pub is_playing: bool,
    pub deep_link: String,
}

impl From<AdhkarSessionActivityState> for FfiAdhkarSessionActivityState {
    fn from(s: AdhkarSessionActivityState) -> Self {
        Self {
            list_title: s.list_title,
            preview: s.preview,
            position: s.position,
            total: s.total,
            is_playing: s.is_playing,
            deep_link: s.deep_link,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiLiveActivitiesBundle {
    pub now_playing: Option<FfiNowPlayingActivityState>,
    pub adhkar_session: Option<FfiAdhkarSessionActivityState>,
}

impl From<LiveActivitiesBundle> for FfiLiveActivitiesBundle {
    fn from(b: LiveActivitiesBundle) -> Self {
        Self {
            now_playing: b.now_playing.map(Into::into),
            adhkar_session: b.adhkar_session.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWidgetSituationalBundle {
    pub local_ymd: String,
    pub surah_of_the_day: u16,
    pub ayah_of_the_day: Option<FfiAyahOfTheDayState>,
    pub bedtime: FfiBedtimeWidgetState,
    pub spotlight_reciter: Option<FfiWidgetSpotlightReciter>,
    pub adhkar: FfiAdhkarWidgetState,
    pub bayaan_now: FfiBayaanNowWidgetState,
    pub recently_played: FfiRecentlyPlayedWidgetShelf,
    pub default_library_shelf: FfiLibraryShelfWidgetState,
    pub default_pinned_reciter: FfiPinnedReciterWidgetState,
    pub quick_surah_ids: Vec<u16>,
}

impl From<WidgetSituationalBundle> for FfiWidgetSituationalBundle {
    fn from(s: WidgetSituationalBundle) -> Self {
        Self {
            local_ymd: s.local_ymd,
            surah_of_the_day: s.surah_of_the_day,
            ayah_of_the_day: s.ayah_of_the_day.map(Into::into),
            bedtime: s.bedtime.into(),
            spotlight_reciter: s.spotlight_reciter.map(Into::into),
            adhkar: s.adhkar.into(),
            bayaan_now: s.bayaan_now.into(),
            recently_played: s.recently_played.into(),
            default_library_shelf: s.default_library_shelf.into(),
            default_pinned_reciter: s.default_pinned_reciter.into(),
            quick_surah_ids: s.quick_surah_ids.to_vec(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCompleteWidgetBundle {
    pub snapshot: FfiWidgetSnapshotDocument,
    pub content: FfiWidgetContentDocument,
    pub catalog: FfiWidgetCatalogDocument,
    pub situational: FfiWidgetSituationalBundle,
    pub controls: FfiControlWidgetsBundle,
    pub live_activities: FfiLiveActivitiesBundle,
}

impl From<CompleteWidgetBundleSnapshot> for FfiCompleteWidgetBundle {
    fn from(b: CompleteWidgetBundleSnapshot) -> Self {
        Self {
            snapshot: b.snapshot.into(),
            content: b.content.into(),
            catalog: b.catalog.into(),
            situational: b.situational.into(),
            controls: b.controls.into(),
            live_activities: b.live_activities.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetReloadCascadePlan {
    pub widgets: Vec<FfiWidgetKind>,
    pub control_widgets: Vec<String>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetCoverageReport {
    pub ios_widgets_covered: Vec<FfiWidgetKind>,
    pub android_glance_widgets_covered: Vec<FfiWidgetKind>,
    pub configurable_widgets_covered: Vec<FfiWidgetKind>,
    pub ios_control_widgets_covered: Vec<String>,
    pub ios_live_activities_covered: Vec<String>,
    pub errors: Vec<String>,
    pub is_complete: bool,
}

impl From<WidgetCoverageReport> for FfiWidgetCoverageReport {
    fn from(r: WidgetCoverageReport) -> Self {
        let is_complete = r.is_complete();
        Self {
            ios_widgets_covered: r
                .ios_widget_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            android_glance_widgets_covered: r
                .android_glance_kinds_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            configurable_widgets_covered: r
                .android_configure_activities_covered
                .into_iter()
                .map(Into::into)
                .collect(),
            ios_control_widgets_covered: r
                .control_widgets_covered
                .into_iter()
                .map(|c| c.wire_kind().to_owned())
                .collect(),
            ios_live_activities_covered: r
                .live_activities_covered
                .into_iter()
                .map(|l| l.wire_kind().to_owned())
                .collect(),
            errors: r.errors,
            is_complete,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPlannedTasbeehOp {
    pub dhikr_key: String,
    pub reset: bool,
    pub increments: u32,
    pub target_count: Option<u32>,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiTasbeehReconciliationReport {
    pub local_ymd: String,
    pub applied_increments: u32,
    pub resets_applied: u32,
    pub stale_entries_dropped: u32,
    pub per_dhikr_ops: Vec<FfiPlannedTasbeehOp>,
}

impl From<TasbeehReconciliationReport> for FfiTasbeehReconciliationReport {
    fn from(r: TasbeehReconciliationReport) -> Self {
        Self {
            local_ymd: r.local_ymd,
            applied_increments: r.applied_increments,
            resets_applied: r.resets_applied,
            stale_entries_dropped: r.stale_entries_dropped,
            per_dhikr_ops: r
                .per_dhikr_ops
                .into_iter()
                .map(|(dhikr_key, op)| FfiPlannedTasbeehOp {
                    dhikr_key,
                    reset: op.reset,
                    increments: op.increments,
                    target_count: op.target_count,
                })
                .collect(),
        }
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 5. M9 CarPlay & Android Auto DTOs (`IR-AND-003`)
// ═════════════════════════════════════════════════════════════════════════════

impl From<CarTabKind> for FfiCarTabKind {
    fn from(k: CarTabKind) -> Self {
        match k {
            CarTabKind::Home => Self::Home,
            CarTabKind::Library => Self::Library,
            CarTabKind::Reciters => Self::Reciters,
            CarTabKind::Surahs => Self::Surahs,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCarPlayTabBarPlan {
    pub titled_tabs: Vec<FfiCarTabKind>,
    pub detached_search_tab_enabled: bool,
}

impl From<CarPlayTabBarPlan> for FfiCarPlayTabBarPlan {
    fn from(p: CarPlayTabBarPlan) -> Self {
        Self {
            titled_tabs: p.titled_tabs.into_iter().map(Into::into).collect(),
            detached_search_tab_enabled: p.detached_search_tab_enabled,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiCarIconName {
    Loved,
    Playlists,
    Downloads,
    Uploads,
    Reciters,
    Random,
    Playlist,
}

impl From<CarIconName> for FfiCarIconName {
    fn from(i: CarIconName) -> Self {
        match i {
            CarIconName::Loved => Self::Loved,
            CarIconName::Playlists => Self::Playlists,
            CarIconName::Downloads => Self::Downloads,
            CarIconName::Uploads => Self::Uploads,
            CarIconName::Reciters => Self::Reciters,
            CarIconName::Random => Self::Random,
            CarIconName::Playlist => Self::Playlist,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCarArtwork {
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
        name: FfiCarIconName,
        hex: Option<String>,
    },
}

impl From<CarArtwork> for FfiCarArtwork {
    fn from(a: CarArtwork) -> Self {
        match a {
            CarArtwork::Surah { surah_id } => Self::Surah { surah_id },
            CarArtwork::Url { url } => Self::Url { url },
            CarArtwork::Asset { uri } => Self::Asset { uri },
            CarArtwork::Monogram { label, hex } => Self::Monogram { label, hex },
            CarArtwork::Color { label, hex } => Self::Color { label, hex },
            CarArtwork::Icon { name, hex } => Self::Icon {
                name: name.into(),
                hex,
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiCarPlayRequest {
    Surah {
        reciter_id: String,
        rewayat_id: String,
        surah_id: u16,
        start_at: Option<f64>,
    },
    Playlist {
        playlist_id: String,
        system: bool,
        start_index: Option<u32>,
    },
    Loved {
        shuffle: Option<bool>,
        start_index: Option<u32>,
    },
    Downloads {
        start_index: Option<u32>,
    },
    Uploads {
        start_index: Option<u32>,
    },
    Resume {
        recitation_id: Option<String>,
    },
    Random,
}

impl From<CarPlayRequest> for FfiCarPlayRequest {
    fn from(r: CarPlayRequest) -> Self {
        match r {
            CarPlayRequest::Surah {
                reciter_id,
                rewayat_id,
                surah_id,
                start_at,
            } => Self::Surah {
                reciter_id,
                rewayat_id,
                surah_id,
                start_at,
            },
            CarPlayRequest::Playlist {
                playlist_id,
                system,
                start_index,
            } => Self::Playlist {
                playlist_id,
                system,
                start_index: start_index.map(clamp_u32),
            },
            CarPlayRequest::Loved {
                shuffle,
                start_index,
            } => Self::Loved {
                shuffle,
                start_index: start_index.map(clamp_u32),
            },
            CarPlayRequest::Downloads { start_index } => Self::Downloads {
                start_index: start_index.map(clamp_u32),
            },
            CarPlayRequest::Uploads { start_index } => Self::Uploads {
                start_index: start_index.map(clamp_u32),
            },
            CarPlayRequest::Resume { recitation_id } => Self::Resume { recitation_id },
            CarPlayRequest::Random => Self::Random,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Enum)]
pub enum FfiCarBrowseTarget {
    List { list_id: String },
    Reciter { reciter_id: String },
    SurahReciters { surah_id: u16 },
}

impl From<CarBrowseTarget> for FfiCarBrowseTarget {
    fn from(t: CarBrowseTarget) -> Self {
        match t {
            CarBrowseTarget::List { list_id } => Self::List { list_id },
            CarBrowseTarget::Reciter { reciter_id } => Self::Reciter { reciter_id },
            CarBrowseTarget::SurahReciters { surah_id } => Self::SurahReciters { surah_id },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiCarItemAction {
    Play { request: FfiCarPlayRequest },
    Browse { target: FfiCarBrowseTarget },
}

impl From<CarItemAction> for FfiCarItemAction {
    fn from(a: CarItemAction) -> Self {
        match a {
            CarItemAction::Play { request } => Self::Play {
                request: request.into(),
            },
            CarItemAction::Browse { target } => Self::Browse {
                target: target.into(),
            },
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
#[allow(clippy::enum_variant_names)]
pub enum FfiCarCompletionStatus {
    NotPlayed,
    PartiallyPlayed,
    FullyPlayed,
}

impl From<CarCompletionStatus> for FfiCarCompletionStatus {
    fn from(c: CarCompletionStatus) -> Self {
        match c {
            CarCompletionStatus::NotPlayed => Self::NotPlayed,
            CarCompletionStatus::PartiallyPlayed => Self::PartiallyPlayed,
            CarCompletionStatus::FullyPlayed => Self::FullyPlayed,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiCarSectionStyle {
    Rows,
    Cards,
    Circles,
}

impl From<CarSectionStyle> for FfiCarSectionStyle {
    fn from(s: CarSectionStyle) -> Self {
        match s {
            CarSectionStyle::Rows => Self::Rows,
            CarSectionStyle::Cards => Self::Cards,
            CarSectionStyle::Circles => Self::Circles,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCarItem {
    pub id: String,
    pub title: String,
    pub subtitle: Option<String>,
    pub artwork: FfiCarArtwork,
    pub progress: Option<f64>,
    pub duration: Option<f64>,
    pub completion_status: FfiCarCompletionStatus,
    pub is_downloaded: bool,
    pub action: FfiCarItemAction,
}

impl From<CarItem> for FfiCarItem {
    fn from(i: CarItem) -> Self {
        Self {
            id: i.id,
            title: i.title,
            subtitle: i.subtitle,
            artwork: i.artwork.into(),
            progress: i.progress,
            duration: i.duration,
            completion_status: i.completion_status.into(),
            is_downloaded: i.is_downloaded,
            action: i.action.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCarSection {
    pub id: String,
    pub title: String,
    pub style: FfiCarSectionStyle,
    pub items: Vec<FfiCarItem>,
}

impl From<CarSection> for FfiCarSection {
    fn from(s: CarSection) -> Self {
        Self {
            id: s.id,
            title: s.title,
            style: s.style.into(),
            items: s.items.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCarList {
    pub id: String,
    pub title: String,
    pub items: Vec<FfiCarItem>,
}

impl From<CarList> for FfiCarList {
    fn from(l: CarList) -> Self {
        Self {
            id: l.id,
            title: l.title,
            items: l.items.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCarRewayah {
    pub id: String,
    pub name: String,
    pub style: String,
    pub surah_ids: Vec<u16>,
}

impl From<CarRewayah> for FfiCarRewayah {
    fn from(r: CarRewayah) -> Self {
        Self {
            id: r.id,
            name: r.name,
            style: r.style,
            surah_ids: r.surah_ids,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCarReciter {
    pub id: String,
    pub name: String,
    pub artwork: FfiCarArtwork,
    pub is_favorite: bool,
    pub rewayat: Vec<FfiCarRewayah>,
}

impl From<CarReciter> for FfiCarReciter {
    fn from(r: CarReciter) -> Self {
        Self {
            id: r.id,
            name: r.name,
            artwork: r.artwork.into(),
            is_favorite: r.is_favorite,
            rewayat: r.rewayat.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCarSurah {
    pub id: u16,
    pub name: String,
    pub name_arabic: String,
    pub translation: String,
    pub verses_count: u16,
}

impl From<CarSurah> for FfiCarSurah {
    fn from(s: CarSurah) -> Self {
        Self {
            id: s.id,
            name: s.name,
            name_arabic: s.name_arabic,
            translation: s.translation,
            verses_count: s.verses_count,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCarJuzGroup {
    pub number: u8,
    pub end_number: u8,
    pub title: String,
    pub surah_ids: Vec<u16>,
}

impl From<CarJuzGroup> for FfiCarJuzGroup {
    fn from(j: CarJuzGroup) -> Self {
        Self {
            number: j.number,
            end_number: j.end_number,
            title: j.title,
            surah_ids: j.surah_ids,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCarVoiceSearchMetadata {
    pub reciter_vocabulary: Vec<String>,
    pub playlist_vocabulary: Vec<String>,
    pub library_surah_count: u16,
    pub list_aliases: HashMap<String, Vec<String>>,
    pub reciter_separators: Vec<String>,
    pub honorifics: Vec<String>,
}

impl From<CarVoiceSearchMetadata> for FfiCarVoiceSearchMetadata {
    fn from(m: CarVoiceSearchMetadata) -> Self {
        Self {
            reciter_vocabulary: m.reciter_vocabulary,
            playlist_vocabulary: m.playlist_vocabulary,
            library_surah_count: m.library_surah_count,
            list_aliases: m.list_aliases.into_iter().collect(),
            reciter_separators: m.reciter_separators,
            honorifics: m.honorifics,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiCarVoiceMatchKind {
    Item,
    Playlist,
}

impl From<CarVoiceMatchKind> for FfiCarVoiceMatchKind {
    fn from(k: CarVoiceMatchKind) -> Self {
        match k {
            CarVoiceMatchKind::Item => Self::Item,
            CarVoiceMatchKind::Playlist => Self::Playlist,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiCarVoiceMatch {
    pub request: FfiCarPlayRequest,
    pub identifier: String,
    pub title: String,
    pub artist: Option<String>,
    pub artwork: FfiCarArtwork,
    pub kind: FfiCarVoiceMatchKind,
    pub score: u32,
}

impl From<CarVoiceMatch> for FfiCarVoiceMatch {
    fn from(m: CarVoiceMatch) -> Self {
        Self {
            request: m.request.into(),
            identifier: m.identifier,
            title: m.title,
            artist: m.artist,
            artwork: m.artwork.into(),
            kind: m.kind.into(),
            score: m.score,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCarCoverageReport {
    pub root_tabs: Vec<FfiCarTabKind>,
    pub reciters_count: u32,
    pub surahs_count: u32,
    pub juz_span_complete: bool,
    pub juz_30_count: u32,
    pub search_recents_count: u32,
    pub surah_artwork_base: String,
    pub voice_aliases_present: bool,
    pub errors: Vec<String>,
    pub is_valid: bool,
}

impl From<CarCoverageReport> for FfiCarCoverageReport {
    fn from(r: CarCoverageReport) -> Self {
        let is_valid = r.is_valid();
        Self {
            root_tabs: r.root_tabs.into_iter().map(Into::into).collect(),
            reciters_count: clamp_u32(r.reciters_count),
            surahs_count: clamp_u32(r.surahs_count),
            juz_span_complete: r.juz_span_complete,
            juz_30_count: clamp_u32(r.juz_30_count),
            search_recents_count: clamp_u32(r.search_recents_count),
            surah_artwork_base: r.surah_artwork_base,
            voice_aliases_present: r.voice_aliases_present,
            errors: r.errors,
            is_valid,
        }
    }
}

// ═════════════════════════════════════════════════════════════════════════════
// 5. Round 2 Remediation DTOs (M8-M1, M8-M4, M8-B2, M9-M2)
// ═════════════════════════════════════════════════════════════════════════════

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

/// Optional platform-supplied context passed into `build_widget_snapshot_with_options`
/// (`M9-M2`, `M9-m3`) so widget artwork cache hits, configured ControlWidget surah, and
/// feature flags flow directly into `snapshot.json` without Swift JSON re-serialization.
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetSnapshotOptions {
    #[uniffi(default = [])]
    pub cached_surah_artwork_ids: Vec<u16>,
    #[uniffi(default = [])]
    pub cached_reciter_artwork_ids: Vec<String>,
    #[uniffi(default = None)]
    pub configured_play_surah_control_id: Option<u16>,
    #[uniffi(default = None)]
    pub adhkar_feature_enabled: Option<bool>,
    #[uniffi(default = None)]
    pub bedtime_feature_enabled: Option<bool>,
    #[uniffi(default = None)]
    pub last_read_opening_text_override: Option<String>,
}

/// Parsed `widgets.artworkRequests` payload (`M9-M2`).
#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetArtworkRequests {
    pub surah_ids: Vec<u16>,
    pub reciter_ids: Vec<String>,
}

impl From<WidgetArtworkRequests> for FfiWidgetArtworkRequests {
    fn from(r: WidgetArtworkRequests) -> Self {
        Self {
            surah_ids: r.surah_ids,
            reciter_ids: r.reciter_ids,
        }
    }
}

/// One parsed analytics event from `widgets.pendingEvents` (`M9-M2`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiWidgetPendingEvent {
    pub name: String,
    pub props_json: String,
    pub completed_at_ms: Option<i64>,
}

impl From<WidgetPendingEvent> for FfiWidgetPendingEvent {
    fn from(e: WidgetPendingEvent) -> Self {
        Self {
            name: e.name,
            props_json: e.props_json,
            completed_at_ms: e.completed_at_ms,
        }
    }
}
