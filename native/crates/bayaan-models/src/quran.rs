use std::fmt;
use std::str::FromStr;

use serde::{Deserialize, Serialize};

use crate::error::{BayaanError, BayaanResult};

/// Total number of surahs in the Quran.
pub const TOTAL_SURAHS: u16 = 114;

/// Total number of verses in the Hafs 'an 'Asim Kufic numbering.
pub const TOTAL_VERSES: u16 = 6236;

/// Exact verse count for each surah (1-indexed via `SURAH_VERSE_COUNTS[surah - 1]`).
/// Verified against Bayaan's `data/surahData.json` (sum == 6,236).
pub const SURAH_VERSE_COUNTS: [u16; 114] = [
    7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
    112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85, 54, 53, 89,
    59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30,
    52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15,
    21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6,
];

/// Canonical verse coordinate `(surah, ayah)` in 1-based Hafs numbering.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, uniffi::Record,
)]
pub struct VerseKey {
    pub surah: u16,
    pub ayah: u16,
}

impl VerseKey {
    /// Creates and validates a `VerseKey`.
    ///
    /// Returns `BayaanError::InvalidSurah` if `surah` is outside `1..=114`,
    /// or `BayaanError::InvalidAyah` if `ayah` is outside `1..=max_ayah`.
    pub fn new(surah: u16, ayah: u16) -> BayaanResult<Self> {
        let max_ayah = Self::max_ayah_for_surah(surah)?;
        if ayah == 0 || ayah > max_ayah {
            return Err(BayaanError::InvalidAyah {
                surah,
                ayah,
                max_ayah,
            });
        }
        Ok(Self { surah, ayah })
    }

    /// Returns the number of verses in `surah` (1..=114).
    pub fn max_ayah_for_surah(surah: u16) -> BayaanResult<u16> {
        if !(1..=TOTAL_SURAHS).contains(&surah) {
            return Err(BayaanError::InvalidSurah { surah });
        }
        Ok(SURAH_VERSE_COUNTS[usize::from(surah - 1)])
    }

    /// Validates an existing `VerseKey` instance (useful when received across FFI).
    pub fn validate(&self) -> BayaanResult<()> {
        let _ = Self::new(self.surah, self.ayah)?;
        Ok(())
    }

    /// Parses `"<surah>:<ayah>"` (strict digits, trimmed) and validates bounds.
    pub fn parse(input: &str) -> BayaanResult<Self> {
        let trimmed = input.trim();
        let Some((s_str, a_str)) = trimmed.split_once(':') else {
            return Err(BayaanError::InvalidVerseKey {
                input: input.to_owned(),
            });
        };
        if s_str.is_empty()
            || a_str.is_empty()
            || !s_str.bytes().all(|b| b.is_ascii_digit())
            || !a_str.bytes().all(|b| b.is_ascii_digit())
        {
            return Err(BayaanError::InvalidVerseKey {
                input: input.to_owned(),
            });
        }
        let surah = s_str
            .parse::<u16>()
            .map_err(|_| BayaanError::InvalidVerseKey {
                input: input.to_owned(),
            })?;
        let ayah = a_str
            .parse::<u16>()
            .map_err(|_| BayaanError::InvalidVerseKey {
                input: input.to_owned(),
            })?;
        Self::new(surah, ayah)
    }

    /// Formats the key in Bayaan's canonical SQLite representation (`"2:255"`).
    pub fn as_key_string(&self) -> String {
        format!("{}:{}", self.surah, self.ayah)
    }

    /// Converts to 0-based mushaf verse index (`0..6236`), matching `quran-search-v1.db` postings.
    pub fn to_verse_index(&self) -> BayaanResult<u16> {
        self.validate()?;
        let prior: u16 = SURAH_VERSE_COUNTS[..usize::from(self.surah - 1)]
            .iter()
            .copied()
            .sum();
        Ok(prior + (self.ayah - 1))
    }

    /// Converts a 0-based mushaf verse index (`0..6236`) back into a `VerseKey`.
    pub fn from_verse_index(index: u16) -> BayaanResult<Self> {
        if index >= TOTAL_VERSES {
            return Err(BayaanError::InvalidVerseIndex { index });
        }
        let mut remaining = index;
        for (i, &count) in SURAH_VERSE_COUNTS.iter().enumerate() {
            if remaining < count {
                return Ok(Self {
                    surah: (i as u16) + 1,
                    ayah: remaining + 1,
                });
            }
            remaining -= count;
        }
        Err(BayaanError::InvalidVerseIndex { index })
    }
}

impl fmt::Display for VerseKey {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "{}:{}", self.surah, self.ayah)
    }
}

impl FromStr for VerseKey {
    type Err = BayaanError;

    fn from_str(s: &str) -> Result<Self, Self::Err> {
        Self::parse(s)
    }
}

/// Place of revelation for a surah.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum RevelationPlace {
    Makkah,
    Madinah,
}

/// Static metadata for one of the 114 surahs (mirrors `data/surahData.json`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct SurahMeta {
    pub id: u16,
    pub name: String,
    pub name_arabic: String,
    pub translated_name_english: String,
    pub revelation_place: RevelationPlace,
    pub revelation_order: u16,
    pub bismillah_pre: bool,
    pub verses_count: u16,
    pub start_page: u16,
    pub end_page: u16,
}

/// The 8 Mushaf Rewayat supported natively by Bayaan's Digital Khatt word DBs
/// and `dk_readings.db`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum RewayahId {
    Hafs,
    Warsh,
    Qalun,
    Duri,
    Susi,
    Shubah,
    Qunbul,
    Bazzi,
}

impl RewayahId {
    /// All 8 supported Mushaf rewayat in display order.
    pub const ALL: [Self; 8] = [
        Self::Hafs,
        Self::Warsh,
        Self::Qalun,
        Self::Duri,
        Self::Susi,
        Self::Shubah,
        Self::Qunbul,
        Self::Bazzi,
    ];

    /// Canonical slug used in `dk_readings.db` (`info.rewayat`) and `RewayahIdentity`.
    pub const fn canonical_slug(self) -> &'static str {
        match self {
            Self::Hafs => "hafs",
            Self::Warsh => "warsh",
            Self::Qalun => "qalun",
            Self::Duri => "al-duri-abi-amr",
            Self::Susi => "al-susi",
            Self::Shubah => "shubah",
            Self::Qunbul => "qunbul",
            Self::Bazzi => "al-bazzi",
        }
    }

    /// Member index (0..8) inside `dk_readings.db` slot JSON (`READINGS_REWAYAT` order).
    pub const fn readings_member_index(self) -> u8 {
        match self {
            Self::Hafs => 0,
            Self::Shubah => 1,
            Self::Bazzi => 2,
            Self::Qunbul => 3,
            Self::Warsh => 4,
            Self::Qalun => 5,
            Self::Duri => 6,
            Self::Susi => 7,
        }
    }

    /// Resolves a `dk_readings.db` member index (`0..8`) back to a `RewayahId`.
    pub const fn from_readings_member_index(index: u8) -> Option<Self> {
        match index {
            0 => Some(Self::Hafs),
            1 => Some(Self::Shubah),
            2 => Some(Self::Bazzi),
            3 => Some(Self::Qunbul),
            4 => Some(Self::Warsh),
            5 => Some(Self::Qalun),
            6 => Some(Self::Duri),
            7 => Some(Self::Susi),
            _ => None,
        }
    }

    /// File name of the corresponding Digital Khatt SQLite words database.
    pub const fn words_db_filename(self) -> &'static str {
        match self {
            Self::Hafs => "digital-khatt-v2.db",
            Self::Warsh => "dk_words_warsh.db",
            Self::Qalun => "dk_words_qaloon.db",
            Self::Duri => "dk_words_doori.db",
            Self::Susi => "dk_words_soosi.db",
            Self::Shubah => "dk_words_shouba.db",
            Self::Qunbul => "dk_words_qumbul.db",
            Self::Bazzi => "dk_words_bazzi.db",
        }
    }

    /// File prefix for the non-Hafs JSON overlays (`<prefix>-diff.json`, `-versemap.json`, `-basmala.json`).
    pub const fn overlay_prefix(self) -> Option<&'static str> {
        match self {
            Self::Hafs => None,
            Self::Warsh => Some("warsh"),
            Self::Qalun => Some("qaloon"),
            Self::Duri => Some("doori"),
            Self::Susi => Some("soosi"),
            Self::Shubah => Some("shouba"),
            Self::Qunbul => Some("qumbul"),
            Self::Bazzi => Some("bazzi"),
        }
    }

    /// Parses canonical slugs and legacy Bayaan/mp3quran aliases.
    pub fn parse(input: &str) -> BayaanResult<Self> {
        match input.trim().to_ascii_lowercase().as_str() {
            "hafs" | "hafs-an-assem" => Ok(Self::Hafs),
            "warsh" | "warsh-an-nafi" | "warsh-azraq" | "warsh-asbahani" => Ok(Self::Warsh),
            "qalun" | "qalon" | "qaloon" | "qalon-an-nafi" | "qalon-nasheet" => Ok(Self::Qalun),
            "duri" | "doori" | "al-duri" | "al-duri-abi-amr" | "aldori-an-abi-amr" => {
                Ok(Self::Duri)
            }
            "susi" | "soosi" | "al-susi" | "assosi-an-abi-amr" => Ok(Self::Susi),
            "shubah" | "shouba" | "shubah-an-assem" => Ok(Self::Shubah),
            "qunbul" | "qumbul" | "qunbol" | "qunbol-an-ibn-katheer" => Ok(Self::Qunbul),
            "bazzi" | "al-bazzi" | "albizi-an-ibn-katheer" => Ok(Self::Bazzi),
            _ => Err(BayaanError::UnsupportedRewayah {
                input: input.to_owned(),
            }),
        }
    }
}

/// Mushaf script and print-edition layout variant.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum MushafScript {
    /// 1405H Madani Mushaf (DigitalKhatt V1 / 604 pages, 15 lines).
    Madani1405,
    /// 1421H Madani Mushaf (DigitalKhatt V2 / 604 pages, 15 lines).
    Madani1421,
    /// 1441H Madani Mushaf (DigitalKhatt V2 typeface on 1441H print line breaks / 604 pages).
    Madani1441,
    /// Indo-Pak Digital Khatt Nastaleeq print (strictly 604 pages, 15 lines, Hafs-only).
    IndoPak,
    /// QCF V1 glyph-per-page font edition (604 pages, 15 lines).
    QcfV1,
    /// QCF V2 glyph-per-page font edition (604 pages, 15 lines).
    QcfV2,
}

impl MushafScript {
    /// Total number of pages for this mushaf script (strictly 604 across all editions).
    pub const fn total_pages(self) -> u16 {
        match self {
            Self::IndoPak
            | Self::Madani1405
            | Self::Madani1421
            | Self::Madani1441
            | Self::QcfV1
            | Self::QcfV2 => 604,
        }
    }

    /// Standard lines per page for this mushaf script.
    pub const fn lines_per_page(self) -> u8 {
        15
    }

    /// Validates a 1-based page number against this script's page count.
    pub fn validate_page(self, page: u16) -> BayaanResult<()> {
        let max_page = self.total_pages();
        if page == 0 || page > max_page {
            return Err(BayaanError::InvalidPage { page, max_page });
        }
        Ok(())
    }
}

/// Authoritative `origin/develop` Mushaf renderer identifier (`store/mushafSettingsStore.ts:40`).
///
/// All 4 renderers operate strictly on **604 pages**:
/// - `DkV1` (`"dk_v1"`): Madani 1405H (DigitalKhatt V1), all 8 bundled rewayat
/// - `DkV2` (`"dk_v2"`): Madani 1421/1441H (DigitalKhatt V2), all 8 bundled rewayat
/// - `DkIndopak` (`"dk_indopak"`): IndoPak 604p DigitalKhatt, **strictly Hafs-only** gated
/// - `QcfV2` (`"qcf_v2"`): QCF 1440 (`COLR`/`CPAL`) 604p, Hafs uses QCF glyphs & non-Hafs auto-falls back to DK Madani 1421
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum MushafRenderer {
    DkV1,
    DkV2,
    DkIndopak,
    QcfV2,
}

impl MushafRenderer {
    /// Standard 604-page Mushaf page count shared across ALL 4 `origin/develop` renderers.
    pub const TOTAL_PAGES: u16 = 604;

    /// All 4 canonical `origin/develop` renderers in settings picker order.
    pub const ALL: [Self; 4] = [Self::DkV1, Self::DkV2, Self::DkIndopak, Self::QcfV2];

    /// Fallback renderer when an incompatible `(renderer, rewayah)` pair is requested
    /// (`REWAYAH_FALLBACK_RENDERER = 'dk_v2'` in `store/mushafSettingsStore.ts`).
    pub const REWAYAH_FALLBACK: Self = Self::DkV2;

    /// Canonical persisted string slug matching `origin/develop`.
    pub const fn slug(self) -> &'static str {
        match self {
            Self::DkV1 => "dk_v1",
            Self::DkV2 => "dk_v2",
            Self::DkIndopak => "dk_indopak",
            Self::QcfV2 => "qcf_v2",
        }
    }

    /// Parses a persisted renderer slug (`"dk_v1"`, `"dk_v2"`, `"dk_indopak"`, `"qcf_v2"`).
    pub fn parse(raw: &str) -> Option<Self> {
        match raw.trim().to_ascii_lowercase().as_str() {
            "dk_v1" | "madani_1405" | "madani1405" => Some(Self::DkV1),
            "dk_v2" | "madani_1421" | "madani1421" | "madani_1441" | "madani1441" => {
                Some(Self::DkV2)
            }
            "dk_indopak" | "indopak" => Some(Self::DkIndopak),
            "qcf_v2" | "qcfv2" | "qcf_1440" | "qcf" => Some(Self::QcfV2),
            _ => None,
        }
    }

    /// Total pages for this renderer (`604` across all 4 `origin/develop` renderers).
    pub const fn total_pages(self) -> u16 {
        Self::TOTAL_PAGES
    }

    /// Validates a 1-based page number against the 604-page renderer bound.
    pub fn validate_page(self, page: u16) -> BayaanResult<()> {
        if page == 0 || page > Self::TOTAL_PAGES {
            return Err(BayaanError::InvalidPage {
                page,
                max_page: Self::TOTAL_PAGES,
            });
        }
        Ok(())
    }

    /// Whether `self` can render `rewayah` without Hafs-only refusal (`isRendererCompatibleWithRewayah`).
    ///
    /// Strictly mirrors `store/mushafSettingsStore.ts:61-66`:
    /// `dk_indopak` is strictly Hafs-only; `dk_v1`, `dk_v2`, and `qcf_v2` support all 8 rewayat.
    pub const fn is_compatible_with_rewayah(self, rewayah: RewayahId) -> bool {
        matches!(rewayah, RewayahId::Hafs) || !matches!(self, Self::DkIndopak)
    }

    /// Effective renderer after applying Hafs-only gating (`dk_indopak` + non-Hafs -> `dk_v2`).
    ///
    /// Note: `qcf_v2` stays `QcfV2` for non-Hafs (using DK Madani fallback glyphs on its pages)
    /// so switching back to Hafs restores QCF 1440 automatically.
    pub const fn effective_for_rewayah(self, rewayah: RewayahId) -> Self {
        if matches!(self, Self::DkIndopak) && !matches!(rewayah, RewayahId::Hafs) {
            Self::REWAYAH_FALLBACK
        } else {
            self
        }
    }

    /// True iff QCF 1440 per-page `COLR`/`CPAL` glyphs are drawn for `(self, rewayah)`.
    pub const fn uses_qcf_glyphs(self, rewayah: RewayahId) -> bool {
        matches!(self, Self::QcfV2) && matches!(rewayah, RewayahId::Hafs)
    }

    /// True iff `qcf_v2` automatically renders via Digital Khatt Madani fallback for non-Hafs.
    pub const fn uses_dk_fallback(self, rewayah: RewayahId) -> bool {
        matches!(self, Self::QcfV2) && !matches!(rewayah, RewayahId::Hafs)
    }

    /// Digital Khatt font family name (`getDkFontFamily` in `store/mushafSettingsStore.ts:81-90`).
    pub const fn dk_font_family(self, rewayah: RewayahId) -> &'static str {
        match self {
            Self::DkV1 => "DigitalKhattV1",
            Self::DkIndopak if matches!(rewayah, RewayahId::Hafs) => "DigitalKhattIndoPak",
            Self::DkV2 | Self::DkIndopak | Self::QcfV2 => "DigitalKhattV2",
        }
    }

    /// Corresponding 604-page [`MushafScript`] for layout/words loading.
    ///
    /// `DkIndopak` uses the 604-page Digital Khatt Madani layout with `DigitalKhattIndoPak.otf`
    /// for Hafs (matching `origin/develop` `mushafLayout.ts:11`), and `DkV2` fallback for non-Hafs.
    pub const fn layout_script(self, rewayah: RewayahId) -> MushafScript {
        match self {
            Self::DkV1 => MushafScript::Madani1405,
            Self::DkV2 | Self::DkIndopak => MushafScript::Madani1421,
            Self::QcfV2 => {
                if matches!(rewayah, RewayahId::Hafs) {
                    MushafScript::QcfV2
                } else {
                    MushafScript::Madani1421
                }
            }
        }
    }
}

/// Kind of line inside a Mushaf `pages` layout table (`pages.line_type`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Enum)]
pub enum MushafLineType {
    Ayah,
    Basmallah,
    SurahName,
}

impl MushafLineType {
    /// Parses the SQLite `pages.line_type` string (`"ayah"`, `"basmallah"`, `"surah_name"`).
    pub fn from_db_str(value: &str) -> BayaanResult<Self> {
        match value {
            "ayah" => Ok(Self::Ayah),
            "basmallah" => Ok(Self::Basmallah),
            "surah_name" => Ok(Self::SurahName),
            other => Err(BayaanError::DatabaseError {
                message: format!("unknown mushaf line_type '{other}'"),
            }),
        }
    }
}

/// Identifies a specific word inside a verse, optionally carrying its Digital Khatt `word_id`.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize, uniffi::Record)]
pub struct WordPosition {
    pub verse_key: VerseKey,
    /// 1-based word index within the verse.
    pub position: u16,
    /// Optional global row id from `words.id` (1..=83,668 in Digital Khatt DBs).
    pub word_id: Option<u32>,
}

/// One rendered word token on a Mushaf line.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct MushafWord {
    /// Global word id (`words.id`).
    pub id: u32,
    /// Canonical location string (`"<surah>:<ayah>:<word>"`).
    pub location: String,
    pub verse_key: VerseKey,
    /// 1-based word position within the verse (`words.word`).
    pub position: u16,
    /// Rendered Arabic/glyph text for the active script & rewayah.
    pub text: String,
    /// True when this token is the verse-end marker ornament (ayah number token).
    pub is_ayah_end: bool,
    /// 0 in the words of a single verse (`mushaf_verse_words`): only a page read knows it.
    /// `page_for_verse` has the page of a verse.
    pub page_number: u16,
    /// 0 in the words of a single verse, like `page_number`.
    pub line_number: u8,
}

/// One horizontal line of a Mushaf page (up to 15 lines per page).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct MushafLine {
    pub page_number: u16,
    pub line_number: u8,
    pub line_type: MushafLineType,
    pub is_centered: bool,
    pub surah_number: Option<u16>,
    pub first_word_id: Option<u32>,
    pub last_word_id: Option<u32>,
    pub words: Vec<MushafWord>,
}

/// Complete layout for a single Mushaf page ready for native Canvas / CoreText rendering.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize, uniffi::Record)]
pub struct PageLayout {
    pub page_number: u16,
    pub script: MushafScript,
    pub rewayah: RewayahId,
    pub juz_number: Option<u8>,
    pub hizb_number: Option<u8>,
    pub lines: Vec<MushafLine>,
}
