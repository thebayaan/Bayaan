//! Shell contract registries: the five primary tabs and the 32 registered sheets,
//! with retired-sheet classification.

use super::*;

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
