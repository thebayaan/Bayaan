//! Page decorations, spreads, verse-by-verse projections, renderers and rewayah differences.

use bayaan_models::{
    MushafLineType, MushafRenderer, MushafScript, PageLayout, RevelationPlace, RewayahId,
    VerseHighlightPaletteEntry, VerseKey,
};
use bayaan_mushaf::reading::ReadingTranslationPart;
use bayaan_mushaf::{
    AutoScrollLineCue, AutoScrollPlan, AyahMedallionToken, BasmalaMarker, DivisionMarker,
    DivisionMarkerKind, MushafTapHit, PageDecorations, PageEdgeChrome, PageRewayahDiffs,
    PageSpread, ReadingEntry, ReadingPageProjection, ReadingSurahProjection, ReadingVerse,
    ReadingWord, RendererResolution, RewayahSilahSpan, RewayahTaxonomyEntry, RewayahWordDiffSpan,
    RubQuarter, SajdahInfo, SajdahMarker, SajdahObligation, SurahBannerDescriptor, TajweedRule,
    VerseUnitSelection, WordAudioTiming,
};

use super::{
    FfiAllahNameSpan, FfiRect, FfiShapedPage, FfiTajweedSpan, FfiVerseUnit, convert_tajweed_spans,
    usize_to_u32,
};

/// Maps a `bayaan-mushaf` [`TajweedRule`] to its canonical `0..=20` rule ID,
/// excluding removed legacy diff rules (`MinorDiff`, `MaddWarsh`, `Tashil`, `Ibdal`, `Taghliz`).
pub(crate) const fn tajweed_rule_id(rule: TajweedRule) -> Option<u8> {
    match rule {
        TajweedRule::MaddNecessary => Some(0),
        TajweedRule::MaddObligatoryMuttasil => Some(1),
        TajweedRule::MaddObligatoryMunfasil => Some(2),
        TajweedRule::MaddPermissible => Some(3),
        TajweedRule::MaddNormal => Some(4),
        TajweedRule::CustomAlefMaksora => Some(5),
        TajweedRule::Ghunnah => Some(6),
        TajweedRule::IdghamGhunnah => Some(7),
        TajweedRule::IdghamShafawi => Some(8),
        TajweedRule::Ikhfa => Some(9),
        TajweedRule::IkhfaShafawi => Some(10),
        TajweedRule::Iqlab => Some(11),
        TajweedRule::Qalqalah => Some(12),
        TajweedRule::Tafkhim => Some(13),
        TajweedRule::IdghamMutajanisayn => Some(14),
        TajweedRule::IdghamMutaqaribayn => Some(15),
        TajweedRule::IdghamWithoutGhunnah => Some(16),
        TajweedRule::Silent => Some(17),
        TajweedRule::HamzatWasl => Some(18),
        TajweedRule::LamShamsiyyah => Some(19),
        TajweedRule::Silah => Some(20),
        TajweedRule::MinorDiff
        | TajweedRule::MaddWarsh
        | TajweedRule::Tashil
        | TajweedRule::Ibdal
        | TajweedRule::Taghliz => None,
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiSajdahObligation {
    Recommended,
    Obligatory,
}

impl From<SajdahObligation> for FfiSajdahObligation {
    fn from(o: SajdahObligation) -> Self {
        match o {
            SajdahObligation::Recommended => Self::Recommended,
            SajdahObligation::Obligatory => Self::Obligatory,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Record)]
pub struct FfiSajdahInfo {
    pub sajdah_number: u8,
    pub verse_key: VerseKey,
    pub madani_page: u16,
    pub obligation: FfiSajdahObligation,
}

impl From<SajdahInfo> for FfiSajdahInfo {
    fn from(s: SajdahInfo) -> Self {
        Self {
            sajdah_number: s.sajdah_number,
            verse_key: s.verse_key,
            madani_page: s.madani_page,
            obligation: s.obligation.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiSurahBannerDescriptor {
    pub surah_number: u16,
    pub line_number: u8,
    pub name_arabic: String,
    pub name_arabic_prefixed: String,
    pub name_english: String,
    pub translated_name_english: String,
    pub revelation_place: RevelationPlace,
    pub revelation_label_ar: String,
    pub revelation_label_en: String,
    pub ayah_count: u16,
    pub ayah_count_localized: String,
    pub bismillah_pre: bool,
    pub divider_frame_char: String,
    pub qcf_calligraphy_char: String,
    pub v4_icon_ligature: String,
    pub v4_name_ligature: String,
    pub rect: Option<FfiRect>,
}

impl From<SurahBannerDescriptor> for FfiSurahBannerDescriptor {
    fn from(b: SurahBannerDescriptor) -> Self {
        Self {
            surah_number: b.surah_number,
            line_number: b.line_number,
            name_arabic: b.name_arabic,
            name_arabic_prefixed: b.name_arabic_prefixed,
            name_english: b.name_english,
            translated_name_english: b.translated_name_english,
            revelation_place: b.revelation_place,
            revelation_label_ar: b.revelation_label_ar,
            revelation_label_en: b.revelation_label_en,
            ayah_count: b.ayah_count,
            ayah_count_localized: b.ayah_count_localized,
            bismillah_pre: b.bismillah_pre,
            divider_frame_char: b.divider_frame_char.to_string(),
            qcf_calligraphy_char: b.qcf_calligraphy_char.to_string(),
            v4_icon_ligature: b.v4_icon_ligature,
            v4_name_ligature: b.v4_name_ligature,
            rect: b.rect.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiBasmalaMarker {
    pub line_number: u8,
    pub surah_number: Option<u16>,
    pub text: String,
    pub use_basm_opentype_feature: bool,
    pub is_centered: bool,
    pub rect: Option<FfiRect>,
}

impl From<BasmalaMarker> for FfiBasmalaMarker {
    fn from(m: BasmalaMarker) -> Self {
        Self {
            line_number: m.line_number,
            surah_number: m.surah_number,
            text: m.text,
            use_basm_opentype_feature: m.use_basm_opentype_feature,
            is_centered: m.is_centered,
            rect: m.rect.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAyahMedallionToken {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub line_number: u8,
    pub ayah_number: u16,
    pub raw_text: String,
    pub ornament_char: String,
    pub localized_numeral: String,
    pub display_token: String,
    pub is_sajdah_verse: bool,
    pub rect: Option<FfiRect>,
}

impl From<AyahMedallionToken> for FfiAyahMedallionToken {
    fn from(t: AyahMedallionToken) -> Self {
        Self {
            word_id: t.word_id,
            verse_key: t.verse_key,
            line_number: t.line_number,
            ayah_number: t.ayah_number,
            raw_text: t.raw_text,
            ornament_char: t.ornament_char.to_string(),
            localized_numeral: t.localized_numeral,
            display_token: t.display_token,
            is_sajdah_verse: t.is_sajdah_verse,
            rect: t.rect.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiRubQuarter {
    FullHizb,
    Quarter,
    Half,
    ThreeQuarters,
}

impl From<RubQuarter> for FfiRubQuarter {
    fn from(q: RubQuarter) -> Self {
        match q {
            RubQuarter::FullHizb => Self::FullHizb,
            RubQuarter::Quarter => Self::Quarter,
            RubQuarter::Half => Self::Half,
            RubQuarter::ThreeQuarters => Self::ThreeQuarters,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum FfiDivisionMarkerKind {
    Juz,
    Hizb,
    RubQuarter,
}

impl From<DivisionMarkerKind> for FfiDivisionMarkerKind {
    fn from(k: DivisionMarkerKind) -> Self {
        match k {
            DivisionMarkerKind::Juz => Self::Juz,
            DivisionMarkerKind::Hizb => Self::Hizb,
            DivisionMarkerKind::RubQuarter => Self::RubQuarter,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiDivisionMarker {
    pub kind: FfiDivisionMarkerKind,
    pub juz_number: u8,
    pub hizb_number: u8,
    pub rub_number: u8,
    pub quarter_in_hizb: FfiRubQuarter,
    pub verse_key: VerseKey,
    pub line_number: Option<u8>,
    pub word_id: Option<u32>,
    pub has_inline_ornament: bool,
    pub label_ar: String,
    pub label_en: String,
    pub rect: Option<FfiRect>,
}

impl From<DivisionMarker> for FfiDivisionMarker {
    fn from(m: DivisionMarker) -> Self {
        Self {
            kind: m.kind.into(),
            juz_number: m.juz_number,
            hizb_number: m.hizb_number,
            rub_number: m.rub_number,
            quarter_in_hizb: m.quarter_in_hizb.into(),
            verse_key: m.verse_key,
            line_number: m.line_number,
            word_id: m.word_id,
            has_inline_ornament: m.has_inline_ornament,
            label_ar: m.label_ar,
            label_en: m.label_en,
            rect: m.rect.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiSajdahMarker {
    pub info: FfiSajdahInfo,
    pub symbol: String,
    pub line_number: u8,
    pub word_id: Option<u32>,
    pub has_inline_symbol: bool,
    pub rect: Option<FfiRect>,
}

impl From<SajdahMarker> for FfiSajdahMarker {
    fn from(m: SajdahMarker) -> Self {
        Self {
            info: m.info.into(),
            symbol: m.symbol.to_string(),
            line_number: m.line_number,
            word_id: m.word_id,
            has_inline_symbol: m.has_inline_symbol,
            rect: m.rect.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiPageEdgeChrome {
    pub is_right_page: bool,
    pub outer_margin: f32,
    pub inner_margin: f32,
    pub content_margin_left: f32,
    pub border_radius: f32,
    pub edge_line_spacing: f32,
}

impl From<PageEdgeChrome> for FfiPageEdgeChrome {
    fn from(c: PageEdgeChrome) -> Self {
        Self {
            is_right_page: c.is_right_page,
            outer_margin: c.outer_margin,
            inner_margin: c.inner_margin,
            content_margin_left: c.content_margin_left,
            border_radius: c.border_radius,
            edge_line_spacing: c.edge_line_spacing,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiPageDecorations {
    pub page_number: u16,
    pub script: MushafScript,
    pub page_number_localized: String,
    pub juz_number: Option<u8>,
    pub hizb_number: Option<u8>,
    pub rub_number: Option<u8>,
    pub juz_label_ar: Option<String>,
    pub juz_label_en: Option<String>,
    pub hizb_label_ar: Option<String>,
    pub hizb_label_en: Option<String>,
    pub primary_surah_number: Option<u16>,
    pub primary_surah_name_ar: Option<String>,
    pub primary_surah_name_en: Option<String>,
    pub surah_banners: Vec<FfiSurahBannerDescriptor>,
    pub basmala_markers: Vec<FfiBasmalaMarker>,
    pub ayah_medallions: Vec<FfiAyahMedallionToken>,
    pub division_markers: Vec<FfiDivisionMarker>,
    pub sajdah_markers: Vec<FfiSajdahMarker>,
    pub edge_chrome: FfiPageEdgeChrome,
}

impl From<PageDecorations> for FfiPageDecorations {
    fn from(d: PageDecorations) -> Self {
        Self {
            page_number: d.page_number,
            script: d.script,
            page_number_localized: d.page_number_localized,
            juz_number: d.juz_number,
            hizb_number: d.hizb_number,
            rub_number: d.rub_number,
            juz_label_ar: d.juz_label_ar,
            juz_label_en: d.juz_label_en,
            hizb_label_ar: d.hizb_label_ar,
            hizb_label_en: d.hizb_label_en,
            primary_surah_number: d.primary_surah_number,
            primary_surah_name_ar: d.primary_surah_name_ar,
            primary_surah_name_en: d.primary_surah_name_en,
            surah_banners: d.surah_banners.into_iter().map(Into::into).collect(),
            basmala_markers: d.basmala_markers.into_iter().map(Into::into).collect(),
            ayah_medallions: d.ayah_medallions.into_iter().map(Into::into).collect(),
            division_markers: d.division_markers.into_iter().map(Into::into).collect(),
            sajdah_markers: d.sajdah_markers.into_iter().map(Into::into).collect(),
            edge_chrome: d.edge_chrome.into(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, uniffi::Record)]
pub struct FfiPageSpread {
    pub script: MushafScript,
    pub spread_index: u16,
    pub total_spreads: u16,
    pub right_page: u16,
    pub left_page: Option<u16>,
    pub active_page: u16,
    pub active_is_right: bool,
    pub facing_gap: f32,
    pub right_edge: FfiPageEdgeChrome,
    pub left_edge: Option<FfiPageEdgeChrome>,
}

impl From<PageSpread> for FfiPageSpread {
    fn from(s: PageSpread) -> Self {
        Self {
            script: s.script,
            spread_index: s.spread_index,
            total_spreads: s.total_spreads,
            right_page: s.right_page,
            left_page: s.left_page,
            active_page: s.active_page,
            active_is_right: s.active_is_right,
            facing_gap: s.facing_gap,
            right_edge: s.right_edge.into(),
            left_edge: s.left_edge.map(Into::into),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, uniffi::Record)]
pub struct FfiWordAudioTiming {
    pub start_ms: u64,
    pub end_ms: u64,
}

impl From<WordAudioTiming> for FfiWordAudioTiming {
    fn from(t: WordAudioTiming) -> Self {
        Self {
            start_ms: t.start_ms,
            end_ms: t.end_ms,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReadingWord {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub dk_position: u16,
    pub qul_position: u16,
    pub text: String,
    pub is_ayah_end: bool,
    pub page_number: u16,
    pub line_number: u8,
    pub start_byte: u32,
    pub end_byte: u32,
    pub start_char: u32,
    pub end_char: u32,
    pub tajweed_spans: Vec<FfiTajweedSpan>,
    pub audio_timing: Option<FfiWordAudioTiming>,
}

impl From<ReadingWord> for FfiReadingWord {
    fn from(w: ReadingWord) -> Self {
        Self {
            word_id: w.word_id,
            verse_key: w.verse_key,
            dk_position: w.dk_position,
            qul_position: w.qul_position,
            text: w.text,
            is_ayah_end: w.is_ayah_end,
            page_number: w.page_number,
            line_number: w.line_number,
            start_byte: usize_to_u32(w.start_byte),
            end_byte: usize_to_u32(w.end_byte),
            start_char: usize_to_u32(w.start_char),
            end_char: usize_to_u32(w.end_char),
            tajweed_spans: convert_tajweed_spans(w.tajweed_spans),
            audio_timing: w.audio_timing.map(Into::into),
        }
    }
}

/// How the translation of one Hafs verse is shown on a reading row.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiReadingTranslationPart {
    pub hafs_key: String,
    /// The first row holding this Hafs verse. A list shows its translation under this row only.
    pub owned_here: bool,
    /// The rewayah divides this Hafs verse between rows.
    pub shared: bool,
    /// Shown under every row holding a shared verse.
    pub note: Option<String>,
}

impl From<ReadingTranslationPart> for FfiReadingTranslationPart {
    fn from(p: ReadingTranslationPart) -> Self {
        Self {
            hafs_key: p.hafs_key,
            owned_here: p.owned_here,
            shared: p.shared,
            note: p.note,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiReadingVerse {
    pub verse_key: VerseKey,
    pub row_key: String,
    pub unit_key: Option<String>,
    pub display_label: Option<String>,
    pub rewayah_ayah: Option<u16>,
    pub is_unnumbered_basmala: bool,
    pub hafs_keys: Vec<String>,
    pub hafs_anchor: Option<String>,
    pub page_number: u16,
    pub end_page_number: u16,
    pub juz_number: u8,
    pub hizb_number: u8,
    pub rub_number: u8,
    pub sajdah: Option<FfiSajdahInfo>,
    pub arabic_text: String,
    pub arabic_text_with_medallion: String,
    pub ayah_medallion: Option<FfiAyahMedallionToken>,
    pub tajweed_spans: Vec<FfiTajweedSpan>,
    pub allah_name_spans: Vec<FfiAllahNameSpan>,
    pub words: Vec<FfiReadingWord>,
    pub line_numbers: Vec<u8>,
    pub audio_range_ms: Option<FfiWordAudioTiming>,
    pub is_partial_start: bool,
    pub is_partial_end: bool,
    /// The Hafs translations this row draws on, in reading order.
    #[uniffi(default = [])]
    pub translation_parts: Vec<FfiReadingTranslationPart>,
}

impl From<ReadingVerse> for FfiReadingVerse {
    fn from(v: ReadingVerse) -> Self {
        Self {
            verse_key: v.verse_key,
            row_key: v.row_key,
            unit_key: v.unit_key,
            display_label: v.display_label,
            rewayah_ayah: v.rewayah_ayah,
            is_unnumbered_basmala: v.is_unnumbered_basmala,
            hafs_keys: v.hafs_keys,
            hafs_anchor: v.hafs_anchor,
            page_number: v.page_number,
            end_page_number: v.end_page_number,
            juz_number: v.juz_number,
            hizb_number: v.hizb_number,
            rub_number: v.rub_number,
            sajdah: v.sajdah.map(Into::into),
            arabic_text: v.arabic_text,
            arabic_text_with_medallion: v.arabic_text_with_medallion,
            ayah_medallion: v.ayah_medallion.map(Into::into),
            tajweed_spans: convert_tajweed_spans(v.tajweed_spans),
            allah_name_spans: v.allah_name_spans.into_iter().map(Into::into).collect(),
            words: v.words.into_iter().map(Into::into).collect(),
            line_numbers: v.line_numbers,
            audio_range_ms: v.audio_range_ms.map(Into::into),
            is_partial_start: v.is_partial_start,
            is_partial_end: v.is_partial_end,
            translation_parts: v.translation_parts.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Enum)]
pub enum FfiReadingEntry {
    SurahHeader {
        banner: FfiSurahBannerDescriptor,
        basmala: Option<FfiBasmalaMarker>,
    },
    Verse {
        verse: FfiReadingVerse,
    },
}

impl From<ReadingEntry> for FfiReadingEntry {
    fn from(e: ReadingEntry) -> Self {
        match e {
            ReadingEntry::SurahHeader { banner, basmala } => Self::SurahHeader {
                banner: banner.into(),
                basmala: basmala.map(Into::into),
            },
            ReadingEntry::Verse(verse) => Self::Verse {
                verse: verse.into(),
            },
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiReadingPageProjection {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub juz_number: Option<u8>,
    pub hizb_number: Option<u8>,
    pub rub_number: Option<u8>,
    pub entries: Vec<FfiReadingEntry>,
}

impl From<ReadingPageProjection> for FfiReadingPageProjection {
    fn from(p: ReadingPageProjection) -> Self {
        Self {
            page_number: p.page_number,
            script: p.script,
            rewayah: p.rewayah,
            juz_number: p.juz_number,
            hizb_number: p.hizb_number,
            rub_number: p.rub_number,
            entries: p.entries.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiReadingSurahProjection {
    pub surah_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub start_page: u16,
    pub end_page: u16,
    pub banner: FfiSurahBannerDescriptor,
    pub basmala: Option<FfiBasmalaMarker>,
    pub verses: Vec<FfiReadingVerse>,
}

impl From<ReadingSurahProjection> for FfiReadingSurahProjection {
    fn from(s: ReadingSurahProjection) -> Self {
        Self {
            surah_number: s.surah_number,
            script: s.script,
            rewayah: s.rewayah,
            start_page: s.start_page,
            end_page: s.end_page,
            banner: s.banner.into(),
            basmala: s.basmala.map(Into::into),
            verses: s.verses.into_iter().map(Into::into).collect(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAutoScrollLineCue {
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub start_ms: u64,
    pub end_ms: u64,
    pub duration_ms: u64,
    pub content_word_count: u16,
    pub ayah_end_count: u16,
    pub first_verse_key: Option<VerseKey>,
    pub last_verse_key: Option<VerseKey>,
    pub first_word_id: Option<u32>,
    pub target_y: f32,
    pub normalized_y: f32,
}

impl From<AutoScrollLineCue> for FfiAutoScrollLineCue {
    fn from(c: AutoScrollLineCue) -> Self {
        Self {
            line_number: c.line_number,
            line_type: c.line_type,
            start_ms: c.start_ms,
            end_ms: c.end_ms,
            duration_ms: c.duration_ms,
            content_word_count: c.content_word_count,
            ayah_end_count: c.ayah_end_count,
            first_verse_key: c.first_verse_key,
            last_verse_key: c.last_verse_key,
            first_word_id: c.first_word_id,
            target_y: c.target_y,
            normalized_y: c.normalized_y,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiAutoScrollPlan {
    pub page_number: u16,
    pub total_duration_ms: u64,
    pub total_content_words: u16,
    pub words_per_minute: f32,
    pub cues: Vec<FfiAutoScrollLineCue>,
}

impl From<AutoScrollPlan> for FfiAutoScrollPlan {
    fn from(p: AutoScrollPlan) -> Self {
        Self {
            page_number: p.page_number,
            total_duration_ms: p.total_duration_ms,
            total_content_words: p.total_content_words,
            words_per_minute: p.words_per_minute,
            cues: p.cues.into_iter().map(Into::into).collect(),
        }
    }
}

/// Canonical taxonomy entry for one of the 20 Quranic transmissions (`RewayahIdentity.ts` 1:1):
/// 8 bundled with Digital Khatt text data + 12 taxonomy-only.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRewayahTaxonomyEntry {
    pub slug: String,
    pub bundled_id: Option<RewayahId>,
    pub qari_id: String,
    pub has_text_data: bool,
    pub has_diff_data: bool,
    pub short_name_en: String,
    pub long_name_en: String,
    pub short_name_arabic: String,
    pub long_name_arabic: String,
}

impl From<&RewayahTaxonomyEntry> for FfiRewayahTaxonomyEntry {
    fn from(e: &RewayahTaxonomyEntry) -> Self {
        Self {
            slug: e.slug.to_owned(),
            bundled_id: e.bundled_id,
            qari_id: e.qari_id.to_owned(),
            has_text_data: e.has_text_data,
            has_diff_data: e.has_diff_data,
            short_name_en: e.short_name_en.to_owned(),
            long_name_en: e.long_name_en.to_owned(),
            short_name_arabic: e.short_name_arabic.to_owned(),
            long_name_arabic: e.long_name_arabic.to_owned(),
        }
    }
}

/// Complete rendering & Hafs-only gating resolution for one of the 4 `origin/develop` renderers
/// (`dk_v1`, `dk_v2`, `dk_indopak`, `qcf_v2` — all strictly 604 pages).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRendererResolution {
    pub requested_renderer: MushafRenderer,
    pub effective_renderer: MushafRenderer,
    pub rewayah: RewayahId,
    pub total_pages: u16,
    pub is_compatible: bool,
    pub hafs_only_gated: bool,
    pub uses_qcf_glyphs: bool,
    pub uses_dk_fallback: bool,
    pub dk_font_family: String,
    pub layout_script: MushafScript,
    pub tajweed_allowed: bool,
    pub counts_fatihah_basmala: bool,
    pub fallback_reason: Option<String>,
}

impl From<RendererResolution> for FfiRendererResolution {
    fn from(r: RendererResolution) -> Self {
        Self {
            requested_renderer: r.requested_renderer,
            effective_renderer: r.effective_renderer,
            rewayah: r.rewayah,
            total_pages: r.total_pages,
            is_compatible: r.is_compatible,
            hafs_only_gated: r.hafs_only_gated,
            uses_qcf_glyphs: r.uses_qcf_glyphs,
            uses_dk_fallback: r.uses_dk_fallback,
            dk_font_family: r.dk_font_family,
            layout_script: r.layout_script,
            tajweed_allowed: r.tajweed_allowed,
            counts_fatihah_basmala: r.counts_fatihah_basmala,
            fallback_reason: r.fallback_reason,
        }
    }
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiRendererPageBundle {
    pub layout: PageLayout,
    pub resolution: FfiRendererResolution,
}

#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiRendererShapedPageBundle {
    pub page: FfiShapedPage,
    pub resolution: FfiRendererResolution,
}

/// One verse highlight palette color (5 highlight colors + bookmark teal `#40BEBE`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiVerseHighlightColorSpec {
    pub id: String,
    pub rgba_css: String,
    pub rgb_hex: String,
    pub argb: u32,
    pub is_bookmark_tint: bool,
}

impl From<VerseHighlightPaletteEntry> for FfiVerseHighlightColorSpec {
    fn from(e: VerseHighlightPaletteEntry) -> Self {
        Self {
            id: e.id.to_owned(),
            rgba_css: e.rgba_css.to_owned(),
            rgb_hex: e.rgb_hex.to_owned(),
            argb: e.argb,
            is_bookmark_tint: e.is_bookmark_tint,
        }
    }
}

/// Whole-word background diff highlight (`rgba(255, 107, 53, 0.3)` = `0x4DFF_6B35`).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRewayahWordDiffSpan {
    pub line_number: u8,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub start_char: u32,
    pub end_char: u32,
    pub color_argb: u32,
}

impl From<RewayahWordDiffSpan> for FfiRewayahWordDiffSpan {
    fn from(s: RewayahWordDiffSpan) -> Self {
        Self {
            line_number: s.line_number,
            word_id: s.word_id,
            verse_key: s.verse_key,
            position: s.position,
            start_char: s.start_char,
            end_char: s.end_char,
            color_argb: s.color_argb,
        }
    }
}

/// Foreground Silah (`#8A4FFF` = `0xFF8A_4FFF`) character highlight span.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiRewayahSilahSpan {
    pub line_number: u8,
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub start_char: u32,
    pub end_char: u32,
    pub color_argb: u32,
}

impl From<RewayahSilahSpan> for FfiRewayahSilahSpan {
    fn from(s: RewayahSilahSpan) -> Self {
        Self {
            line_number: s.line_number,
            word_id: s.word_id,
            verse_key: s.verse_key,
            position: s.position,
            start_char: s.start_char,
            end_char: s.end_char,
            color_argb: s.color_argb,
        }
    }
}

/// Complete page-level Rewayah diff & Silah overlay bundle.
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiPageRewayahDiffs {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub diff_background_argb: u32,
    pub silah_color_argb: u32,
    pub word_diffs: Vec<FfiRewayahWordDiffSpan>,
    pub silah_spans: Vec<FfiRewayahSilahSpan>,
}

impl From<PageRewayahDiffs> for FfiPageRewayahDiffs {
    fn from(d: PageRewayahDiffs) -> Self {
        Self {
            page_number: d.page_number,
            script: d.script,
            rewayah: d.rewayah,
            diff_background_argb: d.diff_background_argb,
            silah_color_argb: d.silah_color_argb,
            word_diffs: d.word_diffs.into_iter().map(Into::into).collect(),
            silah_spans: d.silah_spans.into_iter().map(Into::into).collect(),
        }
    }
}

/// Detailed O(1) Mushaf tap hit returning BOTH exact word + line character offset
/// AND rewayah verse-unit key (`None` with `is_unnumbered_fatiha_basmala = true` on `1:0`).
#[derive(Debug, Clone, PartialEq, uniffi::Record)]
pub struct FfiMushafTapHit {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub position: u16,
    pub line_index: u32,
    pub line_number: u8,
    pub word_index_in_line: u32,
    pub char_start: u32,
    pub char_end: u32,
    pub char_index: u32,
    pub is_ayah_end: bool,
    pub is_unnumbered_fatiha_basmala: bool,
    pub unit_key: Option<String>,
    pub rect: FfiRect,
}

impl From<MushafTapHit> for FfiMushafTapHit {
    fn from(h: MushafTapHit) -> Self {
        Self {
            word_id: h.word_id,
            verse_key: h.verse_key,
            position: h.position,
            line_index: h.line_index,
            line_number: h.line_number,
            word_index_in_line: h.word_index_in_line,
            char_start: h.char_start,
            char_end: h.char_end,
            char_index: h.char_index,
            is_ayah_end: h.is_ayah_end,
            is_unnumbered_fatiha_basmala: h.is_unnumbered_fatiha_basmala,
            unit_key: h.unit_key,
            rect: h.rect.into(),
        }
    }
}

/// Result of forward-only rewayah verse-unit drag selection (`verseUnitDragSelect.ts` 1:1).
///
/// Explicitly returns empty `units` with `is_unnumbered_fatiha_basmala = true` when the drag
/// begins on unnumbered Fatiha Basmala (`1:0` in Warsh/Qalun/Duri/Susi).
#[derive(Debug, Clone, PartialEq, Eq, uniffi::Record)]
pub struct FfiVerseUnitSelection {
    pub rewayah: RewayahId,
    pub page_number: u16,
    pub units: Vec<FfiVerseUnit>,
    pub hafs_keys: Vec<String>,
    pub range_label: String,
    pub is_unnumbered_fatiha_basmala: bool,
    pub ordered_page_unit_keys: Vec<String>,
}

impl From<VerseUnitSelection> for FfiVerseUnitSelection {
    fn from(sel: VerseUnitSelection) -> Self {
        Self {
            rewayah: sel.rewayah,
            page_number: sel.page_number,
            units: sel
                .units
                .into_iter()
                .map(|(u, anchor)| FfiVerseUnit::from_unit(&u, anchor))
                .collect(),
            hafs_keys: sel.hafs_keys,
            range_label: sel.range_label,
            is_unnumbered_fatiha_basmala: sel.is_unnumbered_fatiha_basmala,
            ordered_page_unit_keys: sel.ordered_page_unit_keys,
        }
    }
}
