//! Structured Mushaf page-chrome, calligraphic decoration descriptors, and
//! dual-page tablet spread pairing for native Canvas / CoreText rendering.
//!
//! Mirrors production Bayaan's `constants/surahNameGlyphs.ts`,
//! `components/mushaf/skia/SkiaSurahHeader.tsx`,
//! `components/mushaf/PageEdgeDecoration.tsx`, and `components/mushaf/main.tsx`
//! spread logic so Android Canvas and iOS CoreText render print-grade Mushaf
//! chrome identically.

use bayaan_models::{
    BayaanError, BayaanResult, MushafLineType, MushafScript, MushafWord, NumberingSystem,
    PageLayout, RevelationPlace, VerseKey,
};
use bayaan_quran::{
    HIZB_ANCHORS, JUZ_ANCHORS, RUB_ANCHORS, hizb_for_verse, juz_for_verse, rub_for_verse,
    surah_entry,
};
use serde::{Deserialize, Serialize};

use crate::justify::{PageGeometry, Rect};
use crate::metadata::{hizb_for_page, juz_for_page, rub_for_page, surah_for_page};
use crate::rewayah_overlays::RewayahBasmalaOverlay;
use crate::shaper::BASMALLAH_TEXT;

/// Ornamental Surah divider frame glyph (`U+E000`) inside `quran-common.ttf`.
pub const SURAH_DIVIDER_CHAR: char = '\u{E000}';

/// Decorative `"سورة"` icon ligature inside `surah-name-v4.ttf`.
pub const SURAH_ICON_LIGATURE: &str = "surah-icon";

/// Arabic End-of-Ayah medallion ornament (`U+06DD`).
pub const ARABIC_END_OF_AYAH_CHAR: char = '\u{06DD}';

/// True when `word` carries a verse-end marker: a bare marker token (`is_ayah_end`), or a non-Hafs
/// content word with the marker of a split verse after it (`"عَلَي۟هِم۟ ۝٦"`).
pub fn has_ayah_marker(word: &MushafWord) -> bool {
    word.is_ayah_end || word.text.contains(ARABIC_END_OF_AYAH_CHAR)
}

/// Arabic Rub' al-Hizb quarter star ornament (`U+06DE`).
pub const RUB_EL_HIZB_CHAR: char = '\u{06DE}';

/// Arabic Place of Sajdah prostration ornament (`U+06E9`).
pub const SAJDAH_SYMBOL_CHAR: char = '\u{06E9}';

/// Default horizontal gap (dp/pt) between facing pages in a tablet spread (`constants.ts`).
pub const DEFAULT_FACING_GAP: f32 = 12.0;

/// Exact `QCF_FullSurah_HD_COLOR` codepoints for Surahs 1–114 inside `surah-name-qcf.ttf`
/// (verified byte-for-byte against `Bayaan/constants/surahNameGlyphs.ts`).
pub const QCF_SURAH_CODEPOINTS: [u32; 114] = [
    // Surahs 1–21: FC45–FC64
    0xFC45, 0xFC46, 0xFC47, 0xFC4A, 0xFC4B, 0xFC4E, 0xFC4F, 0xFC51, 0xFC52, 0xFC53, 0xFC55, 0xFC56,
    0xFC58, 0xFC5A, 0xFC5B, 0xFC5C, 0xFC5D, 0xFC5E, 0xFC61, 0xFC62, 0xFC64,
    // Surahs 22–114: FB51–FBEB
    0xFB51, 0xFB52, 0xFB54, 0xFB55, 0xFB57, 0xFB58, 0xFB5A, 0xFB5B, 0xFB5D, 0xFB5E, 0xFB60, 0xFB61,
    0xFB63, 0xFB64, 0xFB66, 0xFB67, 0xFB69, 0xFB6A, 0xFB6C, 0xFB6D, 0xFB6F, 0xFB70, 0xFB72, 0xFB73,
    0xFB75, 0xFB76, 0xFB78, 0xFB79, 0xFB7B, 0xFB7C, 0xFB7E, 0xFB7F, 0xFB81, 0xFB82, 0xFB84, 0xFB85,
    0xFB87, 0xFB88, 0xFB8A, 0xFB8B, 0xFB8D, 0xFB8E, 0xFB90, 0xFB91, 0xFB93, 0xFB94, 0xFB96, 0xFB97,
    0xFB99, 0xFB9A, 0xFB9C, 0xFB9D, 0xFB9F, 0xFBA0, 0xFBA2, 0xFBA3, 0xFBA5, 0xFBA6, 0xFBA8, 0xFBA9,
    0xFBAB, 0xFBAC, 0xFBAE, 0xFBAF, 0xFBB1, 0xFBB2, 0xFBB4, 0xFBB5, 0xFBB7, 0xFBB8, 0xFBBA, 0xFBBB,
    0xFBBD, 0xFBBE, 0xFBC0, 0xFBC1, 0xFBD3, 0xFBD4, 0xFBD6, 0xFBD7, 0xFBD9, 0xFBDA, 0xFBDC, 0xFBDD,
    0xFBDF, 0xFBE0, 0xFBE2, 0xFBE3, 0xFBE5, 0xFBE6, 0xFBE8, 0xFBE9, 0xFBEB,
];

/// Returns the Unicode codepoint in `surah-name-qcf.ttf` for a surah (`1..=114`).
pub fn qcf_surah_name_char(surah_number: u16) -> Option<char> {
    let idx = usize::from(surah_number.checked_sub(1)?);
    let cp = *QCF_SURAH_CODEPOINTS.get(idx)?;
    char::from_u32(cp)
}

/// Returns the ligature string (`"surah001"`..`"surah114"`) for `surah-name-v4.ttf`.
pub fn v4_surah_name_ligature(surah_number: u16) -> Option<String> {
    if !(1..=114).contains(&surah_number) {
        return None;
    }
    Some(format!("surah{surah_number:03}"))
}

/// Formats an integer into digits for any supported CLDR [`NumberingSystem`].
pub fn format_localized_number(value: u16, numbering: NumberingSystem) -> String {
    let zero_cp = u32::from(numbering.digit_zero());
    value
        .to_string()
        .chars()
        .map(|ch| {
            if let Some(d) = ch.to_digit(10) {
                char::from_u32(zero_cp + d).unwrap_or(ch)
            } else {
                ch
            }
        })
        .collect()
}

// ---------------------------------------------------------------------------
// Canonical 15-Sajdah Table (Verified against `digital-khatt-v2.db` U+06E9)
// ---------------------------------------------------------------------------

/// Classical juristic classification of a Sajdah al-Tilawah verse.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum SajdahObligation {
    /// Sunnah / recommended prostration.
    Recommended,
    /// Strongly emphasized / obligatory in standard Mushaf annotations (`32:15`, `41:38`, `53:62`, `96:19`).
    Obligatory,
}

/// Canonical metadata for one Sajdah al-Tilawah verse in the Quran.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct SajdahInfo {
    /// 1-based ordinal (`1..=15`) in Mushaf order.
    pub sajdah_number: u8,
    pub verse_key: VerseKey,
    /// Madani 604-page Mushaf page number containing this sajdah verse.
    pub madani_page: u16,
    pub obligation: SajdahObligation,
}

/// Complete table of all 15 Sajdah al-Tilawah verses marked with `۩` (`U+06E9`)
/// in King Fahd Complex Madani & Digital Khatt Mushafs.
pub const SAJDAH_VERSES: [SajdahInfo; 15] = [
    SajdahInfo {
        sajdah_number: 1,
        verse_key: VerseKey {
            surah: 7,
            ayah: 206,
        },
        madani_page: 176,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 2,
        verse_key: VerseKey {
            surah: 13,
            ayah: 15,
        },
        madani_page: 251,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 3,
        verse_key: VerseKey {
            surah: 16,
            ayah: 50,
        },
        madani_page: 272,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 4,
        verse_key: VerseKey {
            surah: 17,
            ayah: 109,
        },
        madani_page: 293,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 5,
        verse_key: VerseKey {
            surah: 19,
            ayah: 58,
        },
        madani_page: 309,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 6,
        verse_key: VerseKey {
            surah: 22,
            ayah: 18,
        },
        madani_page: 334,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 7,
        verse_key: VerseKey {
            surah: 22,
            ayah: 77,
        },
        madani_page: 341,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 8,
        verse_key: VerseKey {
            surah: 25,
            ayah: 60,
        },
        madani_page: 365,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 9,
        verse_key: VerseKey {
            surah: 27,
            ayah: 26,
        },
        madani_page: 379,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 10,
        verse_key: VerseKey {
            surah: 32,
            ayah: 15,
        },
        madani_page: 416,
        obligation: SajdahObligation::Obligatory,
    },
    SajdahInfo {
        sajdah_number: 11,
        verse_key: VerseKey {
            surah: 38,
            ayah: 24,
        },
        madani_page: 454,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 12,
        verse_key: VerseKey {
            surah: 41,
            ayah: 38,
        },
        madani_page: 480,
        obligation: SajdahObligation::Obligatory,
    },
    SajdahInfo {
        sajdah_number: 13,
        verse_key: VerseKey {
            surah: 53,
            ayah: 62,
        },
        madani_page: 528,
        obligation: SajdahObligation::Obligatory,
    },
    SajdahInfo {
        sajdah_number: 14,
        verse_key: VerseKey {
            surah: 84,
            ayah: 21,
        },
        madani_page: 589,
        obligation: SajdahObligation::Recommended,
    },
    SajdahInfo {
        sajdah_number: 15,
        verse_key: VerseKey {
            surah: 96,
            ayah: 19,
        },
        madani_page: 598,
        obligation: SajdahObligation::Obligatory,
    },
];

/// Returns canonical [`SajdahInfo`] if `verse_key` is one of the 15 Sajdah verses.
pub fn sajdah_for_verse(verse_key: VerseKey) -> Option<SajdahInfo> {
    SAJDAH_VERSES
        .iter()
        .copied()
        .find(|s| s.verse_key == verse_key)
}

/// Returns true if `verse_key` is a Sajdah al-Tilawah verse.
pub fn is_sajdah_verse(verse_key: VerseKey) -> bool {
    sajdah_for_verse(verse_key).is_some()
}

/// Returns all canonical Sajdah verses located on a Madani 604-page Mushaf page.
pub fn sajdahs_on_madani_page(page_number: u16) -> Vec<SajdahInfo> {
    SAJDAH_VERSES
        .iter()
        .copied()
        .filter(|s| s.madani_page == page_number)
        .collect()
}

// ---------------------------------------------------------------------------
// Decoration Descriptors
// ---------------------------------------------------------------------------

/// Ornamental Surah header banner descriptor for native Canvas / CoreText rendering.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SurahBannerDescriptor {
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
    /// Ornamental frame glyph (`U+E000` in `quran-common.ttf`).
    pub divider_frame_char: char,
    /// Single-glyph calligraphy codepoint in `surah-name-qcf.ttf` (includes `"سورة"` icon).
    pub qcf_calligraphy_char: char,
    /// Icon ligature (`"surah-icon"`) in `surah-name-v4.ttf`.
    pub v4_icon_ligature: String,
    /// Name ligature (`"surah001"`..`"surah114"`) in `surah-name-v4.ttf`.
    pub v4_name_ligature: String,
    /// Optional positioned banner slot rect from [`PageGeometry`].
    pub rect: Option<Rect>,
}

/// Constructs a complete [`SurahBannerDescriptor`] for `surah_number` (`1..=114`).
pub fn surah_banner_for_surah(
    surah_number: u16,
    line_number: u8,
    numbering: NumberingSystem,
    rect: Option<Rect>,
) -> BayaanResult<SurahBannerDescriptor> {
    let entry = surah_entry(surah_number)?;
    let (rev_ar, rev_en) = match entry.revelation_place {
        RevelationPlace::Makkah => ("مكية", "Meccan"),
        RevelationPlace::Madinah => ("مدنية", "Medinan"),
    };
    let qcf_char = qcf_surah_name_char(surah_number).ok_or(BayaanError::InvalidSurah {
        surah: surah_number,
    })?;
    let v4_name = v4_surah_name_ligature(surah_number).ok_or(BayaanError::InvalidSurah {
        surah: surah_number,
    })?;

    Ok(SurahBannerDescriptor {
        surah_number,
        line_number,
        name_arabic: entry.name_arabic.to_owned(),
        name_arabic_prefixed: format!("سورة {}", entry.name_arabic),
        name_english: entry.name.to_owned(),
        translated_name_english: entry.translated_name_english.to_owned(),
        revelation_place: entry.revelation_place,
        revelation_label_ar: rev_ar.to_owned(),
        revelation_label_en: rev_en.to_owned(),
        ayah_count: entry.verses_count,
        ayah_count_localized: format_localized_number(entry.verses_count, numbering),
        bismillah_pre: entry.bismillah_pre,
        divider_frame_char: SURAH_DIVIDER_CHAR,
        qcf_calligraphy_char: qcf_char,
        v4_icon_ligature: SURAH_ICON_LIGATURE.to_owned(),
        v4_name_ligature: v4_name,
        rect,
    })
}

/// Basmala calligraphy line marker descriptor.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct BasmalaMarker {
    pub line_number: u8,
    pub surah_number: Option<u16>,
    pub text: String,
    /// True on pages > 2 (enables Digital Khatt OpenType `basm` calligraphic feature).
    pub use_basm_opentype_feature: bool,
    pub is_centered: bool,
    pub rect: Option<Rect>,
}

/// Ayah-end ornamental medallion token with localized numeral.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct AyahMedallionToken {
    pub word_id: u32,
    pub verse_key: VerseKey,
    pub line_number: u8,
    pub ayah_number: u16,
    pub raw_text: String,
    pub ornament_char: char,
    pub localized_numeral: String,
    pub display_token: String,
    pub is_sajdah_verse: bool,
    pub rect: Option<Rect>,
}

/// Quarter position within a Hizb (`4` quarters per Hizb, `240` total Rub' al-Hizb).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum RubQuarter {
    /// Start of a Hizb (`rub % 4 == 1`).
    FullHizb,
    /// First quarter (`rub % 4 == 2`, `ربع الحزب`).
    Quarter,
    /// Halfway mark (`rub % 4 == 3`, `نصف الحزب`).
    Half,
    /// Three-quarters mark (`rub % 4 == 0`, `ثلاثة أرباع الحزب`).
    ThreeQuarters,
}

impl RubQuarter {
    /// Derives quarter position within a Hizb from a 1-based `rub_number` (`1..=240`).
    pub const fn from_rub_number(rub_number: u8) -> Self {
        match (rub_number.saturating_sub(1)) % 4 {
            0 => Self::FullHizb,
            1 => Self::Quarter,
            2 => Self::Half,
            _ => Self::ThreeQuarters,
        }
    }

    /// Canonical Arabic Mushaf margin label.
    pub const fn label_ar(self) -> &'static str {
        match self {
            Self::FullHizb => "الحزب",
            Self::Quarter => "ربع الحزب",
            Self::Half => "نصف الحزب",
            Self::ThreeQuarters => "ثلاثة أرباع الحزب",
        }
    }

    /// Concise English label.
    pub const fn label_en(self) -> &'static str {
        match self {
            Self::FullHizb => "Hizb",
            Self::Quarter => "1/4 Hizb",
            Self::Half => "1/2 Hizb",
            Self::ThreeQuarters => "3/4 Hizb",
        }
    }
}

/// Granularity of a Quran structural division boundary starting on a page.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub enum DivisionMarkerKind {
    Juz,
    Hizb,
    RubQuarter,
}

/// Juz / Hizb / Rub' al-Hizb structural margin marker occurring on a Mushaf page.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct DivisionMarker {
    pub kind: DivisionMarkerKind,
    pub juz_number: u8,
    pub hizb_number: u8,
    pub rub_number: u8,
    pub quarter_in_hizb: RubQuarter,
    pub verse_key: VerseKey,
    pub line_number: Option<u8>,
    pub word_id: Option<u32>,
    /// True when the page's word token contains the inline `۞` (`U+06DE`) ornament.
    pub has_inline_ornament: bool,
    pub label_ar: String,
    pub label_en: String,
    pub rect: Option<Rect>,
}

/// Positioned Sajdah prostration marker detected on a Mushaf page.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SajdahMarker {
    pub info: SajdahInfo,
    pub symbol: char,
    pub line_number: u8,
    pub word_id: Option<u32>,
    pub has_inline_symbol: bool,
    pub rect: Option<Rect>,
}

/// Book page-edge border decoration geometry (exact port of `PageEdgeDecoration.tsx` & `constants.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PageEdgeChrome {
    /// `true` for odd pages (right-hand leaf in an RTL Mushaf), `false` for even pages (left-hand leaf).
    pub is_right_page: bool,
    pub outer_margin: f32,
    pub inner_margin: f32,
    pub content_margin_left: f32,
    pub border_radius: f32,
    pub edge_line_spacing: f32,
}

impl PageEdgeChrome {
    /// Computes physical-book page edge geometry for `page_number`.
    pub const fn for_page(page_number: u16) -> Self {
        let is_right_page = page_number % 2 == 1;
        let outer_margin = 14.0;
        let inner_margin = 2.0;
        Self {
            is_right_page,
            outer_margin,
            inner_margin,
            content_margin_left: if is_right_page {
                inner_margin
            } else {
                outer_margin
            },
            border_radius: 40.0,
            edge_line_spacing: 4.0,
        }
    }
}

/// Complete structured page-chrome & decoration descriptor bundle for a single Mushaf page.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PageDecorations {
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
    pub surah_banners: Vec<SurahBannerDescriptor>,
    pub basmala_markers: Vec<BasmalaMarker>,
    pub ayah_medallions: Vec<AyahMedallionToken>,
    pub division_markers: Vec<DivisionMarker>,
    pub sajdah_markers: Vec<SajdahMarker>,
    pub edge_chrome: PageEdgeChrome,
}

/// Extracts all structured page-chrome and decoration descriptors for a [`PageLayout`],
/// optionally enriched with exact pixel [`Rect`] coordinates from [`PageGeometry`].
pub fn extract_page_decorations(
    layout: &PageLayout,
    geometry: Option<&PageGeometry>,
    numbering: NumberingSystem,
) -> PageDecorations {
    extract_page_decorations_with_basmala(layout, geometry, numbering, None)
}

/// Extracts all structured page-chrome and decoration descriptors for a [`PageLayout`],
/// substituting rewayah-authentic surah-opening Basmala spellings when `basmala_overlay` is supplied.
pub fn extract_page_decorations_with_basmala(
    layout: &PageLayout,
    geometry: Option<&PageGeometry>,
    numbering: NumberingSystem,
    basmala_overlay: Option<&RewayahBasmalaOverlay>,
) -> PageDecorations {
    let mut surah_banners = Vec::new();
    let mut basmala_markers = Vec::new();
    let mut ayah_medallions = Vec::new();
    let mut division_markers = Vec::new();
    let mut sajdah_markers = Vec::new();
    let mut seen_division_verses: Vec<VerseKey> = Vec::new();
    let mut seen_sajdah_verses: Vec<VerseKey> = Vec::new();

    let mut last_banner_surah: Option<u16> = None;

    for (line_idx, line) in layout.lines.iter().enumerate() {
        let line_rect = geometry.and_then(|g| {
            g.lines
                .iter()
                .find(|gl| gl.line_number == line.line_number)
                .map(|gl| gl.content_rect)
        });

        match line.line_type {
            MushafLineType::SurahName => {
                if let Some(surah_num) = line.surah_number {
                    last_banner_surah = Some(surah_num);
                    if let Ok(banner) =
                        surah_banner_for_surah(surah_num, line.line_number, numbering, line_rect)
                    {
                        surah_banners.push(banner);
                    }
                }
            }
            MushafLineType::Basmallah => {
                let surah_for_basmala = line.surah_number.or(last_banner_surah).or_else(|| {
                    layout.lines[line_idx + 1..]
                        .iter()
                        .find_map(|l| l.words.first().map(|w| w.verse_key.surah))
                });
                let basmala_text = basmala_overlay
                    .map(|ov| ov.text_for_surah(surah_for_basmala))
                    .unwrap_or(BASMALLAH_TEXT)
                    .to_owned();
                basmala_markers.push(BasmalaMarker {
                    line_number: line.line_number,
                    surah_number: surah_for_basmala,
                    text: basmala_text,
                    use_basm_opentype_feature: layout.page_number > 2,
                    is_centered: line.is_centered,
                    rect: line_rect,
                });
            }
            MushafLineType::Ayah => {
                last_banner_surah = None;
                for word in &line.words {
                    let word_rect = geometry.and_then(|g| g.word_box(word.id)).map(|wb| wb.rect);

                    // 1. Ayah-end medallions
                    if has_ayah_marker(word) {
                        let localized = format_localized_number(word.verse_key.ayah, numbering);
                        let display_token = format!("{ARABIC_END_OF_AYAH_CHAR}{localized}");
                        ayah_medallions.push(AyahMedallionToken {
                            word_id: word.id,
                            verse_key: word.verse_key,
                            line_number: line.line_number,
                            ayah_number: word.verse_key.ayah,
                            raw_text: word.text.clone(),
                            ornament_char: ARABIC_END_OF_AYAH_CHAR,
                            localized_numeral: localized,
                            display_token,
                            is_sajdah_verse: is_sajdah_verse(word.verse_key),
                            rect: word_rect,
                        });
                    }

                    // 2. Juz / Hizb / Rub' al-Hizb division markers (at first word of an anchor verse or inline ۞)
                    let has_inline_rub = word.text.contains(RUB_EL_HIZB_CHAR);
                    if (word.position == 1 || has_inline_rub)
                        && !seen_division_verses.contains(&word.verse_key)
                        && let Some(marker) = build_division_marker(
                            word.verse_key,
                            line.line_number,
                            word.id,
                            has_inline_rub,
                            numbering,
                            word_rect,
                        )
                    {
                        seen_division_verses.push(word.verse_key);
                        division_markers.push(marker);
                    }

                    // 3. Sajdah prostration markers (on the word carrying ۩ or the verse-end medallion)
                    let has_inline_sajdah = word.text.contains(SAJDAH_SYMBOL_CHAR);
                    if let Some(sajdah_info) = sajdah_for_verse(word.verse_key)
                        && (has_inline_sajdah || has_ayah_marker(word))
                        && !seen_sajdah_verses.contains(&word.verse_key)
                    {
                        seen_sajdah_verses.push(word.verse_key);
                        sajdah_markers.push(SajdahMarker {
                            info: sajdah_info,
                            symbol: SAJDAH_SYMBOL_CHAR,
                            line_number: line.line_number,
                            word_id: Some(word.id),
                            has_inline_symbol: has_inline_sajdah,
                            rect: word_rect,
                        });
                    }
                }
            }
        }
    }

    let juz_number = layout
        .juz_number
        .or_else(|| juz_for_page(layout.page_number));
    let hizb_number = layout
        .hizb_number
        .or_else(|| hizb_for_page(layout.page_number));
    let rub_number = rub_for_page(layout.page_number);
    let primary_surah_number = surah_for_page(layout.page_number);

    let juz_label_ar = juz_number.map(|j| {
        format!(
            "الجزء {}",
            format_localized_number(u16::from(j), NumberingSystem::Arab)
        )
    });
    let juz_label_en = juz_number.map(|j| format!("Juz {j}"));
    let hizb_label_ar = hizb_number.map(|h| {
        format!(
            "الحزب {}",
            format_localized_number(u16::from(h), NumberingSystem::Arab)
        )
    });
    let hizb_label_en = hizb_number.map(|h| format!("Hizb {h}"));

    let (primary_surah_name_ar, primary_surah_name_en) = primary_surah_number
        .and_then(|s| surah_entry(s).ok())
        .map(|e| (Some(e.name_arabic.to_owned()), Some(e.name.to_owned())))
        .unwrap_or((None, None));

    PageDecorations {
        page_number: layout.page_number,
        script: layout.script,
        page_number_localized: format_localized_number(layout.page_number, numbering),
        juz_number,
        hizb_number,
        rub_number,
        juz_label_ar,
        juz_label_en,
        hizb_label_ar,
        hizb_label_en,
        primary_surah_number,
        primary_surah_name_ar,
        primary_surah_name_en,
        surah_banners,
        basmala_markers,
        ayah_medallions,
        division_markers,
        sajdah_markers,
        edge_chrome: PageEdgeChrome::for_page(layout.page_number),
    }
}

fn build_division_marker(
    verse_key: VerseKey,
    line_number: u8,
    word_id: u32,
    has_inline_ornament: bool,
    numbering: NumberingSystem,
    rect: Option<Rect>,
) -> Option<DivisionMarker> {
    let rub_anchor = RUB_ANCHORS.iter().find(|a| a.verse == verse_key);
    let hizb_anchor = HIZB_ANCHORS.iter().find(|a| a.verse == verse_key);
    let juz_anchor = JUZ_ANCHORS.iter().find(|a| a.verse == verse_key);

    if rub_anchor.is_none() && hizb_anchor.is_none() && juz_anchor.is_none() && !has_inline_ornament
    {
        return None;
    }

    let juz_number = juz_anchor
        .map(|a| a.index)
        .unwrap_or_else(|| juz_for_verse(verse_key).unwrap_or(1));
    let hizb_number = hizb_anchor
        .map(|a| a.index)
        .unwrap_or_else(|| hizb_for_verse(verse_key).unwrap_or(1));
    let rub_number = rub_anchor
        .map(|a| a.index)
        .unwrap_or_else(|| rub_for_verse(verse_key).unwrap_or(1));
    let quarter = RubQuarter::from_rub_number(rub_number);

    let (kind, label_ar, label_en) = if let Some(j) = juz_anchor {
        let j_ar = format_localized_number(u16::from(j.index), NumberingSystem::Arab);
        let j_loc = format_localized_number(u16::from(j.index), numbering);
        (
            DivisionMarkerKind::Juz,
            format!("الجزء {j_ar}"),
            format!("Juz {j_loc}"),
        )
    } else if let Some(h) = hizb_anchor {
        let h_ar = format_localized_number(u16::from(h.index), NumberingSystem::Arab);
        let h_loc = format_localized_number(u16::from(h.index), numbering);
        (
            DivisionMarkerKind::Hizb,
            format!("الحزب {h_ar}"),
            format!("Hizb {h_loc}"),
        )
    } else {
        let h_ar = format_localized_number(u16::from(hizb_number), NumberingSystem::Arab);
        let h_loc = format_localized_number(u16::from(hizb_number), numbering);
        (
            DivisionMarkerKind::RubQuarter,
            format!("{} {h_ar}", quarter.label_ar()),
            format!("{} {h_loc}", quarter.label_en()),
        )
    };

    Some(DivisionMarker {
        kind,
        juz_number,
        hizb_number,
        rub_number,
        quarter_in_hizb: quarter,
        verse_key,
        line_number: Some(line_number),
        word_id: Some(word_id),
        has_inline_ornament,
        label_ar,
        label_en,
        rect,
    })
}

// ---------------------------------------------------------------------------
// Dual-Page Tablet Spread Pairing (`[ left (even) | gap | right (odd) ]`)
// ---------------------------------------------------------------------------

/// Facing-page spread pair for tablet / landscape Mushaf rendering.
///
/// Follows physical RTL Mushaf binding (`Bayaan/components/mushaf/main.tsx`):
/// - `right_page` is ALWAYS odd (`1, 3, 5, ...`) and read first (on the right side).
/// - `left_page` is ALWAYS even (`2, 4, 6, ...`) and read second (on the left side),
///   or `None` only if a script has an odd total page count on its final leaf.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct PageSpread {
    pub script: MushafScript,
    /// 0-based spread index (`0..total_spreads`).
    pub spread_index: u16,
    /// Total number of spreads for `script` (`302` across all 604p scripts).
    pub total_spreads: u16,
    /// Right-hand facing page (odd, read first in RTL).
    pub right_page: u16,
    /// Left-hand facing page (even, read second in RTL).
    pub left_page: Option<u16>,
    /// The requested page that resolved to this spread.
    pub active_page: u16,
    /// `true` when `active_page == right_page`, `false` when `active_page == left_page`.
    pub active_is_right: bool,
    /// Horizontal gap between facing pages in logical dp/pt.
    pub facing_gap: f32,
    pub right_edge: PageEdgeChrome,
    pub left_edge: Option<PageEdgeChrome>,
}

/// Returns the 0-based dual-page spread index containing `page_number`.
pub fn spread_index_for_page(script: MushafScript, page_number: u16) -> BayaanResult<u16> {
    script.validate_page(page_number)?;
    Ok((page_number - 1) / 2)
}

/// Returns the total number of dual-page spreads for `script`.
pub const fn total_spreads_for_script(script: MushafScript) -> u16 {
    script.total_pages().div_ceil(2)
}

/// Resolves the dual-page tablet spread (`[left (even) | gap | right (odd)]`) containing `page_number`.
pub fn get_spread_for_page(script: MushafScript, page_number: u16) -> BayaanResult<PageSpread> {
    script.validate_page(page_number)?;
    let total_pages = script.total_pages();
    let total_spreads = total_spreads_for_script(script);
    let spread_index = (page_number - 1) / 2;
    let right_page = spread_index * 2 + 1;
    let left_page = if right_page < total_pages {
        Some(right_page + 1)
    } else {
        None
    };

    Ok(PageSpread {
        script,
        spread_index,
        total_spreads,
        right_page,
        left_page,
        active_page: page_number,
        active_is_right: page_number == right_page,
        facing_gap: DEFAULT_FACING_GAP,
        right_edge: PageEdgeChrome::for_page(right_page),
        left_edge: left_page.map(PageEdgeChrome::for_page),
    })
}

/// Resolves a dual-page spread by its 0-based `spread_index` (`0..total_spreads`).
pub fn get_spread_by_index(script: MushafScript, spread_index: u16) -> BayaanResult<PageSpread> {
    let total_spreads = total_spreads_for_script(script);
    if spread_index >= total_spreads {
        return Err(BayaanError::InvalidArgument {
            message: format!(
                "spread index {spread_index} out of bounds for {script:?} (expected 0..{total_spreads})"
            ),
        });
    }
    let right_page = spread_index * 2 + 1;
    get_spread_for_page(script, right_page)
}

/// Generates all dual-page spreads in RTL reading order for `script`.
pub fn all_spreads_for_script(script: MushafScript) -> Vec<PageSpread> {
    let total_spreads = total_spreads_for_script(script);
    (0..total_spreads)
        .filter_map(|idx| get_spread_by_index(script, idx).ok())
        .collect()
}

#[cfg(test)]
mod tests {
    use std::path::PathBuf;

    use bayaan_models::RewayahId;

    use super::*;
    use crate::justify::{PageMetrics, layout_page_geometry};
    use crate::reader::MushafReader;

    fn assets_mushaf_dir() -> PathBuf {
        PathBuf::from(env!("CARGO_MANIFEST_DIR"))
            .join("..")
            .join("..")
            .join("assets-linked")
            .join("mushaf")
    }

    #[test]
    fn localized_numerals_support_all_numbering_systems() {
        assert_eq!(format_localized_number(255, NumberingSystem::Latn), "255");
        assert_eq!(format_localized_number(255, NumberingSystem::Arab), "٢٥٥");
        assert_eq!(
            format_localized_number(255, NumberingSystem::ArabExt),
            "۲۵۵"
        );
        assert_eq!(format_localized_number(255, NumberingSystem::Beng), "২৫৫");
        assert_eq!(format_localized_number(255, NumberingSystem::Deva), "२५५");
    }

    #[test]
    fn qcf_and_v4_surah_glyph_mappings_cover_all_114_surahs() {
        assert_eq!(qcf_surah_name_char(0), None);
        assert_eq!(qcf_surah_name_char(115), None);
        assert_eq!(qcf_surah_name_char(1), Some('\u{FC45}'));
        assert_eq!(qcf_surah_name_char(22), Some('\u{FB51}'));
        assert_eq!(qcf_surah_name_char(114), Some('\u{FBEB}'));
        assert_eq!(v4_surah_name_ligature(1).as_deref(), Some("surah001"));
        assert_eq!(v4_surah_name_ligature(114).as_deref(), Some("surah114"));

        for surah_id in 1..=114 {
            let banner = surah_banner_for_surah(surah_id, 1, NumberingSystem::Arab, None)
                .expect("valid surah banner");
            assert_eq!(banner.surah_number, surah_id);
            assert_eq!(banner.divider_frame_char, '\u{E000}');
            assert_eq!(banner.bismillah_pre, surah_id != 1 && surah_id != 9);
            assert!(banner.ayah_count > 0);
        }
    }

    #[test]
    fn sajdah_table_contains_all_15_canonical_madani_verses() {
        assert_eq!(SAJDAH_VERSES.len(), 15);
        assert!(is_sajdah_verse(VerseKey {
            surah: 7,
            ayah: 206
        }));
        assert!(is_sajdah_verse(VerseKey {
            surah: 22,
            ayah: 77
        }));
        assert!(is_sajdah_verse(VerseKey {
            surah: 96,
            ayah: 19
        }));
        assert!(!is_sajdah_verse(VerseKey { surah: 1, ayah: 1 }));
        assert_eq!(
            sajdah_for_verse(VerseKey {
                surah: 32,
                ayah: 15
            })
            .expect("As-Sajdah 32:15")
            .obligation,
            SajdahObligation::Obligatory
        );
        assert_eq!(sajdahs_on_madani_page(416).len(), 1);
        // @ai-start
        assert!(sajdahs_on_madani_page(597).is_empty());
        assert_eq!(sajdahs_on_madani_page(598).len(), 1);
        // @ai-end
    }

    #[test]
    fn dual_page_spread_pairing_matches_rtl_physical_mushaf() {
        // Madani 604 pages -> 302 spreads
        assert_eq!(total_spreads_for_script(MushafScript::Madani1421), 302);
        let sp1 = get_spread_for_page(MushafScript::Madani1421, 1).expect("p.1 spread");
        assert_eq!(sp1.spread_index, 0);
        assert_eq!(sp1.right_page, 1);
        assert_eq!(sp1.left_page, Some(2));
        assert!(sp1.active_is_right);
        assert!(sp1.right_edge.is_right_page);
        assert!(!sp1.left_edge.expect("left edge").is_right_page);

        let sp2 = get_spread_for_page(MushafScript::Madani1421, 2).expect("p.2 spread");
        assert_eq!(sp2.spread_index, 0);
        assert_eq!(sp2.right_page, 1);
        assert_eq!(sp2.left_page, Some(2));
        assert!(!sp2.active_is_right);

        let sp604 = get_spread_for_page(MushafScript::Madani1421, 604).expect("p.604 spread");
        assert_eq!(sp604.spread_index, 301);
        assert_eq!(sp604.right_page, 603);
        assert_eq!(sp604.left_page, Some(604));
        assert!(!sp604.active_is_right);

        assert!(get_spread_for_page(MushafScript::Madani1421, 0).is_err());
        assert!(get_spread_for_page(MushafScript::Madani1421, 605).is_err());

        // IndoPak strictly 604 pages -> 302 spreads
        let indopak_spreads = all_spreads_for_script(MushafScript::IndoPak);
        assert_eq!(indopak_spreads.len(), 302);
        assert_eq!(indopak_spreads.last().expect("last").right_page, 603);
        assert_eq!(indopak_spreads.last().expect("last").left_page, Some(604));
    }

    #[test]
    fn real_mushaf_pages_extract_surah_banners_basmala_medallions_rub_and_sajdah() {
        let dir = assets_mushaf_dir();
        if !dir.is_dir() {
            return;
        }
        let reader = MushafReader::open_assets_dir(&dir).expect("open reader");
        let metrics = PageMetrics::for_viewport(390.0, 844.0);

        // Page 1: Al-Fatihah banner, 7 medallions, Juz 1 start marker
        let p1 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 1)
            .expect("load p.1");
        let g1 = layout_page_geometry(&p1, 390.0, 844.0, &metrics).expect("geom p.1");
        let dec1 = extract_page_decorations(&p1, Some(&g1), NumberingSystem::Arab);
        assert_eq!(dec1.surah_banners.len(), 1);
        assert_eq!(dec1.surah_banners[0].surah_number, 1);
        assert_eq!(
            dec1.surah_banners[0].revelation_place,
            RevelationPlace::Makkah
        );
        assert_eq!(dec1.surah_banners[0].ayah_count, 7);
        assert_eq!(dec1.surah_banners[0].ayah_count_localized, "٧");
        assert!(dec1.surah_banners[0].rect.is_some());
        assert_eq!(dec1.ayah_medallions.len(), 7);
        assert_eq!(dec1.ayah_medallions[0].localized_numeral, "١");
        assert!(
            dec1.division_markers
                .iter()
                .any(|m| m.kind == DivisionMarkerKind::Juz && m.juz_number == 1)
        );
        assert!(dec1.edge_chrome.is_right_page);

        // Page 5 (Al-Baqarah 2:26): Rub' al-Hizb quarter 2 with inline ۞ ornament
        let p5 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 5)
            .expect("load p.5");
        let dec5 = extract_page_decorations(&p5, None, NumberingSystem::Arab);
        assert!(dec5.division_markers.iter().any(|m| {
            m.verse_key == VerseKey { surah: 2, ayah: 26 }
                && m.quarter_in_hizb == RubQuarter::Quarter
                && m.has_inline_ornament
        }));

        // Page 187 (At-Tawbah): Surah 9 banner with bismillah_pre == false and 0 Basmala markers
        let p187 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 187)
            .expect("load p.187");
        let dec187 = extract_page_decorations(&p187, None, NumberingSystem::Latn);
        assert!(
            dec187
                .surah_banners
                .iter()
                .any(|b| b.surah_number == 9 && !b.bismillah_pre)
        );
        assert!(dec187.basmala_markers.is_empty());

        // Page 416 (As-Sajdah 32:15): Sajdah marker with inline ۩ symbol
        let p416 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 416)
            .expect("load p.416");
        let dec416 = extract_page_decorations(&p416, None, NumberingSystem::Arab);
        assert_eq!(dec416.sajdah_markers.len(), 1);
        assert_eq!(
            dec416.sajdah_markers[0].info.verse_key,
            VerseKey {
                surah: 32,
                ayah: 15
            }
        );
        assert!(dec416.sajdah_markers[0].has_inline_symbol);

        // Page 604: 3 Surah banners (112, 113, 114), 3 Basmala lines with `use_basm_opentype_feature == true`, 15 medallions
        let p604 = reader
            .load_page(MushafScript::Madani1421, RewayahId::Hafs, 604)
            .expect("load p.604");
        let dec604 = extract_page_decorations(&p604, None, NumberingSystem::Arab);
        assert_eq!(dec604.surah_banners.len(), 3);
        assert_eq!(dec604.basmala_markers.len(), 3);
        assert!(
            dec604
                .basmala_markers
                .iter()
                .all(|b| b.use_basm_opentype_feature)
        );
        assert_eq!(dec604.ayah_medallions.len(), 15);
        assert!(!dec604.edge_chrome.is_right_page);

        // @ai-start
        // The page is named after the last surah and divisions that start on it. An-Nisa's title
        // closes page 76, but its first ayah is on page 77.
        for (page, juz, surah, name_ar) in [
            (62, 4, 3, "آل عمران"),
            (76, 4, 3, "آل عمران"),
            (106, 6, 5, "المائدة"),
            (121, 7, 5, "المائدة"),
            (440, 22, 36, "يس"),
            (604, 30, 114, "الناس"),
        ] {
            let layout = reader
                .load_page(MushafScript::Madani1421, RewayahId::Hafs, page)
                .expect("load page");
            let dec = extract_page_decorations(&layout, None, NumberingSystem::Latn);
            assert_eq!(dec.juz_label_en, Some(format!("Juz {juz}")), "page {page}");
            assert_eq!(dec.primary_surah_number, Some(surah), "page {page}");
            assert_eq!(dec.primary_surah_name_ar.as_deref(), Some(name_ar));
        }
        for sajdah in SAJDAH_VERSES {
            let layout = reader
                .load_page(
                    MushafScript::Madani1421,
                    RewayahId::Hafs,
                    sajdah.madani_page,
                )
                .expect("load page");
            let dec = extract_page_decorations(&layout, None, NumberingSystem::Latn);
            assert!(dec.sajdah_markers.iter().any(|m| m.info == sajdah));
        }
        // @ai-end
    }
}
