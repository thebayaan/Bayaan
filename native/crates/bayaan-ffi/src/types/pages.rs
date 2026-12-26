//! Page geometry, hit testing, rewayah metadata and navigation.

use bayaan_db::AyahTheme;
use bayaan_models::{MushafLineType, MushafScript, RewayahId, VerseKey};
use bayaan_mushaf::{
    LineAlignment, LineGeometry, PageGeometry, Rect, VerseGeometry, VerseHighlightRect, WordBox,
    WordHit,
};
use bayaan_quran::{NavigationCommand, PageBounds, RewayahMeta};

/// UniFFI metadata record describing one of the 8 natively supported Mushaf Rewayat.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRewayahMeta {
    pub id: RewayahId,
    pub slug: String,
    pub name_en: String,
    pub short_name_en: String,
    pub name_arabic: String,
    pub short_name_arabic: String,
    pub qari_en: String,
    pub qari_arabic: String,
    pub default_script: MushafScript,
    pub supported_scripts: Vec<MushafScript>,
    pub has_diff_overlay: bool,
    pub counts_fatihah_basmala: bool,
    pub readings_member_index: u8,
    pub words_db_filename: String,
    pub overlay_prefix: Option<String>,
}

impl From<&RewayahMeta> for FfiRewayahMeta {
    fn from(meta: &RewayahMeta) -> Self {
        Self {
            id: meta.id,
            slug: meta.slug.to_owned(),
            name_en: meta.name_en.to_owned(),
            short_name_en: meta.short_name_en.to_owned(),
            name_arabic: meta.name_arabic.to_owned(),
            short_name_arabic: meta.short_name_arabic.to_owned(),
            qari_en: meta.qari_en.to_owned(),
            qari_arabic: meta.qari_arabic.to_owned(),
            default_script: meta.default_script,
            supported_scripts: meta.supported_scripts.to_vec(),
            has_diff_overlay: meta.has_diff_overlay,
            counts_fatihah_basmala: meta.counts_fatihah_basmala,
            readings_member_index: meta.readings_member_index,
            words_db_filename: meta.words_db_filename.to_owned(),
            overlay_prefix: meta.overlay_prefix.map(str::to_owned),
        }
    }
}

/// First and last verse appearing on a Mushaf page alongside its script & Juz metadata.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiPageBounds {
    pub script: MushafScript,
    pub page: u16,
    pub total_pages: u16,
    pub first_verse: VerseKey,
    pub last_verse: VerseKey,
    pub juz: u8,
}

impl From<PageBounds> for FfiPageBounds {
    fn from(bounds: PageBounds) -> Self {
        Self {
            script: bounds.script,
            page: bounds.page,
            total_pages: bounds.total_pages,
            first_verse: bounds.first_verse,
            last_verse: bounds.last_verse,
            juz: bounds.juz,
        }
    }
}

/// Structured Mushaf navigation command parsed from multi-language search input.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiNavigationCommand {
    Verse { verse_key: VerseKey },
    Page { page: u16 },
    Surah { surah: u16 },
    Juz { juz: u8 },
    Hizb { hizb: u8 },
    AyahInCurrentSurah { ayah: u16 },
}

impl From<NavigationCommand> for FfiNavigationCommand {
    fn from(cmd: NavigationCommand) -> Self {
        match cmd {
            NavigationCommand::Verse(verse_key) => Self::Verse { verse_key },
            NavigationCommand::Page(page) => Self::Page { page },
            NavigationCommand::Surah(surah) => Self::Surah { surah },
            NavigationCommand::Juz(juz) => Self::Juz { juz },
            NavigationCommand::Hizb(hizb) => Self::Hizb { hizb },
            NavigationCommand::AyahInCurrentSurah(ayah) => Self::AyahInCurrentSurah { ayah },
        }
    }
}

/// Axis-aligned rectangle in pixel or normalized `[0.0, 1.0]` coordinates.
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiRect {
    pub x: f32,
    pub y: f32,
    pub width: f32,
    pub height: f32,
}

impl From<Rect> for FfiRect {
    fn from(r: Rect) -> Self {
        Self {
            x: r.x,
            y: r.y,
            width: r.width,
            height: r.height,
        }
    }
}

/// Horizontal RTL alignment applied to a Mushaf line.
#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Enum)]
pub enum FfiLineAlignment {
    JustifiedRtl,
    CenteredRtl,
    RightAlignedRtl,
}

impl From<LineAlignment> for FfiLineAlignment {
    fn from(alignment: LineAlignment) -> Self {
        match alignment {
            LineAlignment::JustifiedRtl => Self::JustifiedRtl,
            LineAlignment::CenteredRtl => Self::CenteredRtl,
            LineAlignment::RightAlignedRtl => Self::RightAlignedRtl,
        }
    }
}

/// Positioned word bounding box in pixel and viewport-normalized coordinates.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiWordBox {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_number: u8,
    pub is_ayah_end: bool,
    pub rect: FfiRect,
    pub normalized: FfiRect,
}

impl From<WordBox> for FfiWordBox {
    fn from(w: WordBox) -> Self {
        Self {
            word_id: w.word_id,
            verse_key: w.verse_key,
            position: w.position,
            line_number: w.line_number,
            is_ayah_end: w.is_ayah_end,
            rect: w.rect.into(),
            normalized: w.normalized.into(),
        }
    }
}

/// Positioned Mushaf line geometry with RTL-ordered words.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiLineGeometry {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub alignment: FfiLineAlignment,
    pub surah_number: Option<u16>,
    pub rect: FfiRect,
    pub content_rect: FfiRect,
    pub normalized_rect: FfiRect,
    pub words: Vec<FfiWordBox>,
}

impl From<LineGeometry> for FfiLineGeometry {
    fn from(line: LineGeometry) -> Self {
        Self {
            line_number: line.line_number,
            line_type: line.line_type,
            alignment: line.alignment.into(),
            surah_number: line.surah_number,
            rect: line.rect.into(),
            content_rect: line.content_rect.into(),
            normalized_rect: line.normalized_rect.into(),
            words: line.words.into_iter().map(Into::into).collect(),
        }
    }
}

/// Per-line highlight rectangle segment belonging to a verse.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiVerseHighlightRect {
    pub verse_key: VerseKey,
    pub line_number: u8,
    pub rect: FfiRect,
    pub normalized: FfiRect,
}

impl From<VerseHighlightRect> for FfiVerseHighlightRect {
    fn from(seg: VerseHighlightRect) -> Self {
        Self {
            verse_key: seg.verse_key,
            line_number: seg.line_number,
            rect: seg.rect.into(),
            normalized: seg.normalized.into(),
        }
    }
}

/// Aggregated highlight geometry for one verse on a Mushaf page.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiVerseGeometry {
    pub verse_key: VerseKey,
    pub line_rects: Vec<FfiVerseHighlightRect>,
    pub bounding_rect: FfiRect,
    pub normalized_bounding_rect: FfiRect,
}

impl From<VerseGeometry> for FfiVerseGeometry {
    fn from(v: VerseGeometry) -> Self {
        Self {
            verse_key: v.verse_key,
            line_rects: v.line_rects.into_iter().map(Into::into).collect(),
            bounding_rect: v.bounding_rect.into(),
            normalized_bounding_rect: v.normalized_bounding_rect.into(),
        }
    }
}

/// Deterministic RTL geometry snapshot for one rendered Mushaf page.
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPageGeometry {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub viewport_width: f32,
    pub viewport_height: f32,
    pub content_rect: FfiRect,
    pub lines: Vec<FfiLineGeometry>,
    pub verses: Vec<FfiVerseGeometry>,
}

impl From<PageGeometry> for FfiPageGeometry {
    fn from(geom: PageGeometry) -> Self {
        Self {
            page_number: geom.page_number,
            script: geom.script,
            rewayah: geom.rewayah,
            viewport_width: geom.viewport_width,
            viewport_height: geom.viewport_height,
            content_rect: geom.content_rect.into(),
            lines: geom.lines.into_iter().map(Into::into).collect(),
            verses: geom.verses.into_iter().map(Into::into).collect(),
        }
    }
}

/// Result of hit-testing a tap coordinate on a Mushaf page.
#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiWordHit {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_number: u8,
    pub is_ayah_end: bool,
    pub rect: FfiRect,
}

impl From<WordHit> for FfiWordHit {
    fn from(hit: WordHit) -> Self {
        Self {
            word_id: hit.word_id,
            verse_key: hit.verse_key,
            position: hit.position,
            line_number: hit.line_number,
            is_ayah_end: hit.is_ayah_end,
            rect: hit.rect.into(),
        }
    }
}

/// Thematic ayah range (`quran-themes.json`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiAyahTheme {
    /// Title in the app's language: Arabic when that is Arabic and the passage has one.
    pub theme: String,
    pub surah_number: u16,
    pub ayah_from: u16,
    pub ayah_to: u16,
    pub keywords: Vec<String>,
    pub total_ayahs: u16,
}

impl From<AyahTheme> for FfiAyahTheme {
    fn from(t: AyahTheme) -> Self {
        Self {
            theme: t.theme,
            surah_number: t.surah_number,
            ayah_from: t.ayah_from,
            ayah_to: t.ayah_to,
            keywords: t.keywords,
            total_ayahs: t.total_ayahs,
        }
    }
}
