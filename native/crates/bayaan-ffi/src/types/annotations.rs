//! Bookmarks, notes, highlights and collection counts.

use bayaan_db::{
    AnnotatedHighlight, AnnotationBatchBookmark, AnnotationBatchChanges, AnnotationBatchHighlight,
    CollectionCounts, FlatBookmark, MultiVerseNote, ReciterRemapReport, SurahAnnotationsBundle,
    UnitAnnotationMarks,
};
use bayaan_models::RewayahId;

use crate::user_v2_types::FfiHighlightColor;

use super::clamp_u32;

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiFlatBookmark {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<FlatBookmark> for FfiFlatBookmark {
    fn from(b: FlatBookmark) -> Self {
        Self {
            id: b.id,
            verse_key: b.verse_key,
            surah_number: b.surah_number,
            ayah_number: b.ayah_number,
            page_number: b.page_number,
            label: b.label,
            rewayah_id: b.rewayah_id,
            created_at_ms: b.created_at_ms,
            updated_at_ms: b.updated_at_ms,
        }
    }
}

impl From<FfiFlatBookmark> for FlatBookmark {
    fn from(b: FfiFlatBookmark) -> Self {
        Self {
            id: b.id,
            verse_key: b.verse_key,
            surah_number: b.surah_number,
            ayah_number: b.ayah_number,
            page_number: b.page_number,
            label: b.label,
            rewayah_id: b.rewayah_id,
            created_at_ms: b.created_at_ms,
            updated_at_ms: b.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiMultiVerseNote {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub content: String,
    pub verse_keys: Vec<String>,
    pub tags: Vec<String>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<MultiVerseNote> for FfiMultiVerseNote {
    fn from(n: MultiVerseNote) -> Self {
        Self {
            id: n.id,
            verse_key: n.verse_key,
            surah_number: n.surah_number,
            ayah_number: n.ayah_number,
            content: n.content,
            verse_keys: n.verse_keys,
            tags: n.tags,
            rewayah_id: n.rewayah_id,
            created_at_ms: n.created_at_ms,
            updated_at_ms: n.updated_at_ms,
        }
    }
}

impl From<FfiMultiVerseNote> for MultiVerseNote {
    fn from(n: FfiMultiVerseNote) -> Self {
        Self {
            id: n.id,
            verse_key: n.verse_key,
            surah_number: n.surah_number,
            ayah_number: n.ayah_number,
            content: n.content,
            verse_keys: n.verse_keys,
            tags: n.tags,
            rewayah_id: n.rewayah_id,
            created_at_ms: n.created_at_ms,
            updated_at_ms: n.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotatedHighlight {
    pub id: String,
    pub verse_key: String,
    pub surah_number: u16,
    pub ayah_number: u16,
    pub color: FfiHighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

impl From<AnnotatedHighlight> for FfiAnnotatedHighlight {
    fn from(h: AnnotatedHighlight) -> Self {
        Self {
            id: h.id,
            verse_key: h.verse_key,
            surah_number: h.surah_number,
            ayah_number: h.ayah_number,
            color: h.color.into(),
            page_number: h.page_number,
            rewayah_id: h.rewayah_id,
            created_at_ms: h.created_at_ms,
            updated_at_ms: h.updated_at_ms,
        }
    }
}

impl From<FfiAnnotatedHighlight> for AnnotatedHighlight {
    fn from(h: FfiAnnotatedHighlight) -> Self {
        Self {
            id: h.id,
            verse_key: h.verse_key,
            surah_number: h.surah_number,
            ayah_number: h.ayah_number,
            color: h.color.into(),
            page_number: h.page_number,
            rewayah_id: h.rewayah_id,
            created_at_ms: h.created_at_ms,
            updated_at_ms: h.updated_at_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotationBatchBookmark {
    pub verse_key: String,
    pub page_number: Option<u16>,
    pub label: Option<String>,
    pub rewayah_id: RewayahId,
}

impl From<FfiAnnotationBatchBookmark> for AnnotationBatchBookmark {
    fn from(b: FfiAnnotationBatchBookmark) -> Self {
        Self {
            verse_key: b.verse_key,
            page_number: b.page_number,
            label: b.label,
            rewayah_id: b.rewayah_id,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotationBatchHighlight {
    pub verse_key: String,
    pub color: FfiHighlightColor,
    pub page_number: Option<u16>,
    pub rewayah_id: RewayahId,
    pub created_at_of: Option<String>,
}

impl From<FfiAnnotationBatchHighlight> for AnnotationBatchHighlight {
    fn from(h: FfiAnnotationBatchHighlight) -> Self {
        Self {
            verse_key: h.verse_key,
            color: h.color.into(),
            page_number: h.page_number,
            rewayah_id: h.rewayah_id,
            created_at_of: h.created_at_of,
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiAnnotationBatchChanges {
    pub remove_bookmarks: Vec<String>,
    pub add_bookmarks: Vec<FfiAnnotationBatchBookmark>,
    pub remove_highlights: Vec<String>,
    pub upsert_highlights: Vec<FfiAnnotationBatchHighlight>,
}

impl From<FfiAnnotationBatchChanges> for AnnotationBatchChanges {
    fn from(c: FfiAnnotationBatchChanges) -> Self {
        Self {
            remove_bookmarks: c.remove_bookmarks,
            add_bookmarks: c.add_bookmarks.into_iter().map(Into::into).collect(),
            remove_highlights: c.remove_highlights,
            upsert_highlights: c.upsert_highlights.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiSurahAnnotationsBundle {
    pub bookmarks: Vec<FfiFlatBookmark>,
    pub notes: Vec<FfiMultiVerseNote>,
    pub highlights: Vec<FfiAnnotatedHighlight>,
}

impl From<SurahAnnotationsBundle> for FfiSurahAnnotationsBundle {
    fn from(b: SurahAnnotationsBundle) -> Self {
        Self {
            bookmarks: b.bookmarks.into_iter().map(Into::into).collect(),
            notes: b.notes.into_iter().map(Into::into).collect(),
            highlights: b.highlights.into_iter().map(Into::into).collect(),
        }
    }
}

/// Annotations marking one verse of the shown rewayah. Removing a mark from the verse takes every
/// key of its list in [`FfiAnnotationBatchChanges`].
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiUnitAnnotationMarks {
    /// `"S:A"` in the shown rewayah's own numbering.
    pub unit_key: String,
    /// `verse_key` of every bookmark row marking the verse.
    pub bookmark_row_keys: Vec<String>,
    /// `verse_key` of every highlight row marking the verse.
    pub highlight_row_keys: Vec<String>,
    /// The colour to show.
    pub highlight_color: Option<FfiHighlightColor>,
    pub note_ids: Vec<String>,
}

impl From<UnitAnnotationMarks> for FfiUnitAnnotationMarks {
    fn from(m: UnitAnnotationMarks) -> Self {
        Self {
            unit_key: m.unit_key,
            bookmark_row_keys: m.bookmark_row_keys,
            highlight_row_keys: m.highlight_row_keys,
            highlight_color: m.highlight_color.map(Into::into),
            note_ids: m.note_ids,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiCollectionCounts {
    pub playlists: u32,
    pub favorite_reciters: u32,
    pub downloads: u32,
    pub loved_surahs: u32,
    pub bookmarks: u32,
    pub notes: u32,
    pub uploads: u32,
}

impl From<CollectionCounts> for FfiCollectionCounts {
    fn from(c: CollectionCounts) -> Self {
        Self {
            playlists: c.playlists,
            favorite_reciters: c.favorite_reciters,
            downloads: c.downloads,
            loved_surahs: c.loved_surahs,
            bookmarks: c.bookmarks,
            notes: c.notes,
            uploads: c.uploads,
        }
    }
}

#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, uniffi::Record)]
pub struct FfiReciterRemapReport {
    pub favorite_reciters_updated: u32,
    pub favorite_surahs_updated: u32,
    pub playlist_items_updated: u32,
    pub user_uploads_updated: u32,
    pub downloaded_surahs_updated: u32,
}

impl From<ReciterRemapReport> for FfiReciterRemapReport {
    fn from(r: ReciterRemapReport) -> Self {
        Self {
            favorite_reciters_updated: clamp_u32(r.favorite_reciters_updated),
            favorite_surahs_updated: clamp_u32(r.favorite_surahs_updated),
            playlist_items_updated: clamp_u32(r.playlist_items_updated),
            user_uploads_updated: clamp_u32(r.user_uploads_updated),
            downloaded_surahs_updated: clamp_u32(r.downloaded_surahs_updated),
        }
    }
}
