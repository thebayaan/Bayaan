//! CarPlay and Android Auto tabs, artwork URLs, item types and the car snapshot
//! document.

use super::*;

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
