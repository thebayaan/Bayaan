//! CarPlay and Android Auto lists, actions and voice search.

use std::collections::HashMap;

use bayaan_content::widget_car_planner::{
    CarArtwork, CarBrowseTarget, CarCompletionStatus, CarCoverageReport, CarIconName, CarItem,
    CarItemAction, CarJuzGroup, CarList, CarPlayRequest, CarPlayTabBarPlan, CarReciter, CarRewayah,
    CarSection, CarSectionStyle, CarSurah, CarVoiceMatch, CarVoiceMatchKind,
    CarVoiceSearchMetadata,
};

use super::{FfiCarTabKind, clamp_u32};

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
