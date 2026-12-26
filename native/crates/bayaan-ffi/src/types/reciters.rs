//! Rewayat registry, reciter filters and system playlists.

use bayaan_content::{
    AvailableRewayatChip, BrowseRecitersFilter, CanonicalRewayahInfo, QiraatTeacherInfo,
    ReciterBrowseSortMode, ResolvedRewayatTeacherStudent, SystemPlaylistSpec,
    estimate_playlist_duration_secs, system_playlist_arabic_meta,
};
use bayaan_models::RewayahId;

use crate::content_types::{FfiBentoColumn, FfiCatalogReciter, FfiCatalogRewayahStream};

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiSystemPlaylistLocalizedMeta {
    pub id: String,
    pub title_en: String,
    pub subtitle_en: Option<String>,
    pub description_en: String,
    pub title_ar: String,
    pub subtitle_ar: Option<String>,
    pub description_ar: String,
    pub background_color: String,
    pub surah_ids: Vec<u16>,
    pub height_multiplier: u8,
    pub column: FfiBentoColumn,
    pub order: u8,
    pub estimated_duration_secs: u32,
}

impl From<&SystemPlaylistSpec> for FfiSystemPlaylistLocalizedMeta {
    fn from(s: &SystemPlaylistSpec) -> Self {
        let ar = system_playlist_arabic_meta(s.id);
        Self {
            id: s.id.to_owned(),
            title_en: s.title.to_owned(),
            subtitle_en: s.subtitle.map(str::to_owned),
            description_en: s.description.to_owned(),
            title_ar: ar.map_or_else(|| s.title.to_owned(), |m| m.title_ar.to_owned()),
            subtitle_ar: ar.and_then(|m| m.subtitle_ar.map(str::to_owned)),
            description_ar: ar
                .map_or_else(|| s.description.to_owned(), |m| m.description_ar.to_owned()),
            background_color: s.background_color.to_owned(),
            surah_ids: s.surah_ids.to_vec(),
            height_multiplier: s.height_multiplier,
            column: s.column.into(),
            order: s.order,
            estimated_duration_secs: estimate_playlist_duration_secs(s),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedPlaylistReciter {
    pub reciter: FfiCatalogReciter,
    pub rewayah: FfiCatalogRewayahStream,
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiQiraatTeacherInfo {
    pub key: String,
    pub i18n_person_key: String,
    pub name_en: String,
    pub name_ar: String,
}

impl From<QiraatTeacherInfo> for FfiQiraatTeacherInfo {
    fn from(t: QiraatTeacherInfo) -> Self {
        Self {
            key: t.key,
            i18n_person_key: t.i18n_person_key,
            name_en: t.name_en,
            name_ar: t.name_ar,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiCanonicalRewayahEntry {
    pub slug: String,
    pub rewayat_id: String,
    pub canonical_rewayah_id: Option<String>,
    pub canonical_api_name: String,
    pub display_name: String,
    pub display_name_ar: String,
    pub description: String,
    pub teacher: String,
    pub student: String,
    pub aliases: Vec<String>,
    pub mushaf_rewayah: Option<RewayahId>,
}

impl From<&CanonicalRewayahInfo> for FfiCanonicalRewayahEntry {
    fn from(info: &CanonicalRewayahInfo) -> Self {
        Self {
            slug: info.slug.to_owned(),
            rewayat_id: info.rewayat_id.to_owned(),
            canonical_rewayah_id: info.canonical_rewayah_id.map(str::to_owned),
            canonical_api_name: info.canonical_api_name.to_owned(),
            display_name: info.display_name.to_owned(),
            display_name_ar: info.display_name_ar.to_owned(),
            description: info.description.to_owned(),
            teacher: info.teacher.to_owned(),
            student: info.student.to_owned(),
            aliases: info.aliases.iter().map(|s| (*s).to_owned()).collect(),
            mushaf_rewayah: info.mushaf_rewayah,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiResolvedRewayatTeacherStudent {
    pub teacher: String,
    pub student: String,
    pub canonical_slug: Option<String>,
    pub canonical_rewayah_id: Option<String>,
    pub display_name: String,
}

impl From<ResolvedRewayatTeacherStudent> for FfiResolvedRewayatTeacherStudent {
    fn from(r: ResolvedRewayatTeacherStudent) -> Self {
        Self {
            teacher: r.teacher,
            student: r.student,
            canonical_slug: r.canonical_slug,
            canonical_rewayah_id: r.canonical_rewayah_id,
            display_name: r.display_name,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAvailableRewayatChip {
    pub key: String,
    pub label_en: String,
    pub label_ar: String,
    pub reciter_count: u32,
}

impl From<AvailableRewayatChip> for FfiAvailableRewayatChip {
    fn from(c: AvailableRewayatChip) -> Self {
        Self {
            key: c.key,
            label_en: c.label_en,
            label_ar: c.label_ar,
            reciter_count: c.reciter_count,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, uniffi::Enum)]
pub enum FfiReciterBrowseSortMode {
    #[default]
    Featured,
    Alphabetical,
    Favorites,
}

impl From<FfiReciterBrowseSortMode> for ReciterBrowseSortMode {
    fn from(m: FfiReciterBrowseSortMode) -> Self {
        match m {
            FfiReciterBrowseSortMode::Featured => Self::Featured,
            FfiReciterBrowseSortMode::Alphabetical => Self::Alphabetical,
            FfiReciterBrowseSortMode::Favorites => Self::Favorites,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, Default, uniffi::Record)]
pub struct FfiBrowseRecitersFilter {
    pub surah_id: Option<u16>,
    pub query: Option<String>,
    pub teacher: Option<String>,
    pub student: Option<String>,
    pub styles: Vec<String>,
    pub rewayat_chip_keys: Vec<String>,
    pub sort_by: FfiReciterBrowseSortMode,
}

impl From<FfiBrowseRecitersFilter> for BrowseRecitersFilter {
    fn from(f: FfiBrowseRecitersFilter) -> Self {
        Self {
            surah_id: f.surah_id,
            query: f.query,
            teacher: f.teacher,
            student: f.student,
            styles: f.styles,
            rewayat_chip_keys: f.rewayat_chip_keys,
            sort_by: f.sort_by.into(),
        }
    }
}
