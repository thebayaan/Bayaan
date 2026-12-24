//! Tabs, sheets and deep links.

use bayaan_content::widget_car_planner::{
    DeepLinkPatternKind, DeepLinkRoute, DeepLinkSource, DeepLinkThemeHint, ParsedDeepLink,
    PrimaryTabId, PrimaryTabSpec, RegisteredSheetSpec, SheetCategory, SheetClassification,
};
use bayaan_models::RewayahId;

use super::{FfiWidgetCommand, clamp_u32};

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
