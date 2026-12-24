//! Rewayah metadata, Mushaf script page geometry, and Juz / Hizb / Rub' tables.
//!
//! Covers all 8 Digital Khatt Rewayat shipped natively in Bayaan 4.0:
//! `Hafs`, `Warsh`, `Qalun`, `Duri`, `Susi`, `Shubah`, `Qunbul`, and `Bazzi`.
//!
//! Structural anchor tables (240 Rub' al-Hizb quarters, 60 Hizb, 30 Juz) match
//! the King Fahd Complex 604-page Madani Mushaf and the `۞` (`U+06DE`) markers
//! in `digital-khatt-v2.db`.

use bayaan_models::{BayaanError, BayaanResult, MushafScript, RewayahId, VerseKey};
use serde::{Deserialize, Serialize};

/// Total number of Juz (parts) in the Quran.
pub const TOTAL_JUZ: u8 = 30;

/// Total number of Hizb divisions in the Quran (2 per Juz).
pub const TOTAL_HIZB: u8 = 60;

/// Total number of Rub' al-Hizb quarters in the Quran (4 per Hizb, 8 per Juz).
pub const TOTAL_RUB: u8 = 240;

/// Total page count for standard 15-line Madani, IndoPak, and QCF Mushaf editions (strictly 604).
pub const MADANI_TOTAL_PAGES: u16 = 604;

/// Total page count for the Digital Khatt IndoPak Mushaf edition (strictly 604).
pub const INDOPAK_TOTAL_PAGES: u16 = 604;

/// Structural Quran division anchor (Juz, Hizb, or Rub' al-Hizb).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct QuranAnchor {
    /// 1-based ordinal (`1..=30` for Juz, `1..=60` for Hizb, `1..=240` for Rub').
    pub index: u8,
    /// First Hafs verse of this division.
    pub verse: VerseKey,
    /// Starting page in the standard 604-page Madani layout.
    pub madani_page: u16,
}

/// Static metadata describing one of the 8 natively supported Mushaf Rewayat.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RewayahMeta {
    pub id: RewayahId,
    /// Canonical slug used in `dk_readings.db` and persisted settings.
    pub slug: &'static str,
    /// Full English name (`"Student 'an Teacher"`).
    pub name_en: &'static str,
    /// Short English display name.
    pub short_name_en: &'static str,
    /// Full Arabic name.
    pub name_arabic: &'static str,
    /// Short Arabic display name.
    pub short_name_arabic: &'static str,
    /// Imām (Qāri') whose reading this narrator transmits (English).
    pub qari_en: &'static str,
    /// Imām (Qāri') whose reading this narrator transmits (Arabic).
    pub qari_arabic: &'static str,
    /// Default Mushaf layout script for rendering this Rewayah.
    pub default_script: MushafScript,
    /// All Mushaf layout scripts that can render this Rewayah natively.
    pub supported_scripts: &'static [MushafScript],
    /// Whether this Rewayah ships a diff/versemap/basmala overlay against Hafs.
    pub has_diff_overlay: bool,
    /// Whether this Rewayah counts al-Fatihah's Basmala (`1:1`) as a numbered verse.
    ///
    /// True for Kufic/Makki transmissions (`Hafs`, `Shubah`, `Bazzi`, `Qunbul`);
    /// false for Madani/Basri transmissions (`Warsh`, `Qalun`, `Duri`, `Susi`).
    pub counts_fatihah_basmala: bool,
    /// Member index (`0..8`) inside `dk_readings.db` (`info.rewayat` order).
    pub readings_member_index: u8,
    /// Bundled Digital Khatt SQLite word database filename.
    pub words_db_filename: &'static str,
    /// Filename prefix for non-Hafs JSON overlays (`None` for Hafs baseline).
    pub overlay_prefix: Option<&'static str>,
}

const HAFS_SCRIPTS: &[MushafScript] = &[
    MushafScript::Madani1421,
    MushafScript::Madani1405,
    MushafScript::Madani1441,
    MushafScript::IndoPak,
    MushafScript::QcfV1,
    MushafScript::QcfV2,
];

const DIGITAL_KHATT_MADANI_SCRIPTS: &[MushafScript] = &[
    MushafScript::Madani1421,
    MushafScript::Madani1405,
    MushafScript::Madani1441,
];

/// Complete catalog of all 8 natively supported Mushaf Rewayat, matching
/// [`RewayahId::ALL`] display order.
pub const REWAYAH_CATALOG: [RewayahMeta; 8] = [
    RewayahMeta {
        id: RewayahId::Hafs,
        slug: RewayahId::Hafs.canonical_slug(),
        name_en: "Hafs 'an 'Asim",
        short_name_en: "Hafs",
        name_arabic: "حفص عن عاصم",
        short_name_arabic: "حفص",
        qari_en: "'Asim",
        qari_arabic: "عاصم",
        default_script: MushafScript::Madani1421,
        supported_scripts: HAFS_SCRIPTS,
        has_diff_overlay: false,
        counts_fatihah_basmala: true,
        readings_member_index: RewayahId::Hafs.readings_member_index(),
        words_db_filename: RewayahId::Hafs.words_db_filename(),
        overlay_prefix: RewayahId::Hafs.overlay_prefix(),
    },
    RewayahMeta {
        id: RewayahId::Warsh,
        slug: RewayahId::Warsh.canonical_slug(),
        name_en: "Warsh 'an Nafi'",
        short_name_en: "Warsh",
        name_arabic: "ورش عن نافع",
        short_name_arabic: "ورش",
        qari_en: "Nafi'",
        qari_arabic: "نافع",
        default_script: MushafScript::Madani1421,
        supported_scripts: DIGITAL_KHATT_MADANI_SCRIPTS,
        has_diff_overlay: true,
        counts_fatihah_basmala: false,
        readings_member_index: RewayahId::Warsh.readings_member_index(),
        words_db_filename: RewayahId::Warsh.words_db_filename(),
        overlay_prefix: RewayahId::Warsh.overlay_prefix(),
    },
    RewayahMeta {
        id: RewayahId::Qalun,
        slug: RewayahId::Qalun.canonical_slug(),
        name_en: "Qalun 'an Nafi'",
        short_name_en: "Qalun",
        name_arabic: "قالون عن نافع",
        short_name_arabic: "قالون",
        qari_en: "Nafi'",
        qari_arabic: "نافع",
        default_script: MushafScript::Madani1421,
        supported_scripts: DIGITAL_KHATT_MADANI_SCRIPTS,
        has_diff_overlay: true,
        counts_fatihah_basmala: false,
        readings_member_index: RewayahId::Qalun.readings_member_index(),
        words_db_filename: RewayahId::Qalun.words_db_filename(),
        overlay_prefix: RewayahId::Qalun.overlay_prefix(),
    },
    RewayahMeta {
        id: RewayahId::Duri,
        slug: RewayahId::Duri.canonical_slug(),
        name_en: "Al-Duri 'an Abi 'Amr",
        short_name_en: "Al-Duri (Abu Amr)",
        name_arabic: "الدوري عن أبي عمرو",
        short_name_arabic: "الدوري (أبو عمرو)",
        qari_en: "Abu 'Amr",
        qari_arabic: "أبو عمرو",
        default_script: MushafScript::Madani1421,
        supported_scripts: DIGITAL_KHATT_MADANI_SCRIPTS,
        has_diff_overlay: true,
        counts_fatihah_basmala: false,
        readings_member_index: RewayahId::Duri.readings_member_index(),
        words_db_filename: RewayahId::Duri.words_db_filename(),
        overlay_prefix: RewayahId::Duri.overlay_prefix(),
    },
    RewayahMeta {
        id: RewayahId::Susi,
        slug: RewayahId::Susi.canonical_slug(),
        name_en: "Al-Susi 'an Abi 'Amr",
        short_name_en: "Al-Susi",
        name_arabic: "السوسي عن أبي عمرو",
        short_name_arabic: "السوسي",
        qari_en: "Abu 'Amr",
        qari_arabic: "أبو عمرو",
        default_script: MushafScript::Madani1421,
        supported_scripts: DIGITAL_KHATT_MADANI_SCRIPTS,
        has_diff_overlay: true,
        counts_fatihah_basmala: false,
        readings_member_index: RewayahId::Susi.readings_member_index(),
        words_db_filename: RewayahId::Susi.words_db_filename(),
        overlay_prefix: RewayahId::Susi.overlay_prefix(),
    },
    RewayahMeta {
        id: RewayahId::Shubah,
        slug: RewayahId::Shubah.canonical_slug(),
        name_en: "Shu'bah 'an 'Asim",
        short_name_en: "Shu'bah",
        name_arabic: "شعبة عن عاصم",
        short_name_arabic: "شعبة",
        qari_en: "'Asim",
        qari_arabic: "عاصم",
        default_script: MushafScript::Madani1421,
        supported_scripts: DIGITAL_KHATT_MADANI_SCRIPTS,
        has_diff_overlay: true,
        counts_fatihah_basmala: true,
        readings_member_index: RewayahId::Shubah.readings_member_index(),
        words_db_filename: RewayahId::Shubah.words_db_filename(),
        overlay_prefix: RewayahId::Shubah.overlay_prefix(),
    },
    RewayahMeta {
        id: RewayahId::Qunbul,
        slug: RewayahId::Qunbul.canonical_slug(),
        name_en: "Qunbul 'an Ibn Kathir",
        short_name_en: "Qunbul",
        name_arabic: "قنبل عن ابن كثير",
        short_name_arabic: "قنبل",
        qari_en: "Ibn Kathir",
        qari_arabic: "ابن كثير",
        default_script: MushafScript::Madani1421,
        supported_scripts: DIGITAL_KHATT_MADANI_SCRIPTS,
        has_diff_overlay: true,
        counts_fatihah_basmala: true,
        readings_member_index: RewayahId::Qunbul.readings_member_index(),
        words_db_filename: RewayahId::Qunbul.words_db_filename(),
        overlay_prefix: RewayahId::Qunbul.overlay_prefix(),
    },
    RewayahMeta {
        id: RewayahId::Bazzi,
        slug: RewayahId::Bazzi.canonical_slug(),
        name_en: "Al-Bazzi 'an Ibn Kathir",
        short_name_en: "Al-Bazzi",
        name_arabic: "البزي عن ابن كثير",
        short_name_arabic: "البزي",
        qari_en: "Ibn Kathir",
        qari_arabic: "ابن كثير",
        default_script: MushafScript::Madani1421,
        supported_scripts: DIGITAL_KHATT_MADANI_SCRIPTS,
        has_diff_overlay: true,
        counts_fatihah_basmala: true,
        readings_member_index: RewayahId::Bazzi.readings_member_index(),
        words_db_filename: RewayahId::Bazzi.words_db_filename(),
        overlay_prefix: RewayahId::Bazzi.overlay_prefix(),
    },
];

/// Returns static metadata for a supported Rewayah in O(1) time.
pub const fn rewayah_meta(id: RewayahId) -> &'static RewayahMeta {
    match id {
        RewayahId::Hafs => &REWAYAH_CATALOG[0],
        RewayahId::Warsh => &REWAYAH_CATALOG[1],
        RewayahId::Qalun => &REWAYAH_CATALOG[2],
        RewayahId::Duri => &REWAYAH_CATALOG[3],
        RewayahId::Susi => &REWAYAH_CATALOG[4],
        RewayahId::Shubah => &REWAYAH_CATALOG[5],
        RewayahId::Qunbul => &REWAYAH_CATALOG[6],
        RewayahId::Bazzi => &REWAYAH_CATALOG[7],
    }
}

/// Returns all 8 supported Rewayah metadata records in display order.
pub const fn all_rewayat() -> &'static [RewayahMeta] {
    &REWAYAH_CATALOG
}

/// Returns the default [`MushafScript`] for rendering `id`.
pub const fn default_script_for_rewayah(id: RewayahId) -> MushafScript {
    rewayah_meta(id).default_script
}

/// Returns the total page count for `script` (`604` across all Mushaf editions).
pub const fn page_count_for_script(script: MushafScript) -> u16 {
    script.total_pages()
}

/// Returns whether `script` can natively render `id`.
pub fn supports_script(id: RewayahId, script: MushafScript) -> bool {
    rewayah_meta(id).supported_scripts.contains(&script)
}

/// Clamps an arbitrary page number into the valid `1..=total_pages` range for `script`.
pub const fn clamp_page(script: MushafScript, page: u16) -> u16 {
    let max_page = script.total_pages();
    if page == 0 {
        1
    } else if page > max_page {
        max_page
    } else {
        page
    }
}

/// Returns the next valid page after `page`, or `None` at or beyond the final page.
pub const fn next_page(script: MushafScript, page: u16) -> Option<u16> {
    if page == 0 || page >= script.total_pages() {
        None
    } else {
        Some(page + 1)
    }
}

/// Returns the previous valid page before `page`, or `None` at page 1 or invalid pages.
pub const fn prev_page(script: MushafScript, page: u16) -> Option<u16> {
    if page <= 1 || page > script.total_pages() {
        None
    } else {
        Some(page - 1)
    }
}

/// Parses a Rewayah from canonical slugs, legacy persisted IDs, backend
/// `rewayat-slugs.json` display names, or Arabic names.
pub fn parse_rewayah(input: &str) -> BayaanResult<RewayahId> {
    if let Ok(id) = RewayahId::parse(input) {
        return Ok(id);
    }

    let trimmed = input.trim();
    match trimmed {
        "حفص" | "حفص عن عاصم" => return Ok(RewayahId::Hafs),
        "ورش" | "ورش عن نافع" => return Ok(RewayahId::Warsh),
        "قالون" | "قالون عن نافع" => return Ok(RewayahId::Qalun),
        "الدوري" | "الدوري (أبو عمرو)" | "الدوري عن أبي عمرو" | "الدوري عن ابي عمرو" =>
        {
            return Ok(RewayahId::Duri);
        }
        "السوسي" | "السوسي عن أبي عمرو" | "السوسي عن ابي عمرو" =>
        {
            return Ok(RewayahId::Susi);
        }
        "شعبة" | "شعبة عن عاصم" => return Ok(RewayahId::Shubah),
        "قنبل" | "قنبل عن ابن كثير" => return Ok(RewayahId::Qunbul),
        "البزي" | "البزي عن ابن كثير" => return Ok(RewayahId::Bazzi),
        _ => {}
    }

    let normalized = trimmed
        .to_ascii_lowercase()
        .replace(['\'', '\u{2019}', '`'], "");
    match normalized.as_str() {
        "hafs an assem" | "hafs an asim" => Ok(RewayahId::Hafs),
        "warsh an nafi"
        | "warsh an nafi men tariq alazraq"
        | "warsh an nafi men tariq abi baker alasbahani" => Ok(RewayahId::Warsh),
        "qalon an nafi" | "qalun an nafi" | "qalon an nafi men tariq abi nasheet" => {
            Ok(RewayahId::Qalun)
        }
        "aldori an abi amr" | "al-duri-amr" | "al-duri an abi amr" | "al-duri (abu amr)" => {
            Ok(RewayahId::Duri)
        }
        "assosi an abi amr" | "al-susi an abi amr" => Ok(RewayahId::Susi),
        "shubah an assem" | "shobah an asim" | "shubah an asim" => Ok(RewayahId::Shubah),
        "qunbol an ibn katheer" | "qunbul an ibn kathir" => Ok(RewayahId::Qunbul),
        "albizi an ibn katheer" | "al-bazzi an ibn kathir" => Ok(RewayahId::Bazzi),
        _ => Err(BayaanError::UnsupportedRewayah {
            input: input.to_owned(),
        }),
    }
}

/// First page of each of the 30 Juz in the standard 604-page Madani layout.
pub const JUZ_START_PAGES: [u16; 30] = [
    1, 22, 42, 62, 82, 102, 121, 142, 162, 182, 201, 222, 242, 262, 282, 302, 322, 342, 362, 382,
    402, 422, 442, 462, 482, 502, 522, 542, 562, 582,
];

/// Compact `(surah, ayah, madani_page)` table for all 240 Rub' al-Hizb quarters.
const RUB_RAW: [(u16, u16, u16); 240] = [
    // Juz 1 (Hizb 1-2)
    (1, 1, 1),
    (2, 26, 5),
    (2, 44, 7),
    (2, 60, 9),
    (2, 75, 11),
    (2, 92, 14),
    (2, 106, 17),
    (2, 124, 19),
    // Juz 2 (Hizb 3-4)
    (2, 142, 22),
    (2, 158, 24),
    (2, 177, 27),
    (2, 189, 29),
    (2, 203, 32),
    (2, 219, 34),
    (2, 233, 37),
    (2, 243, 39),
    // Juz 3 (Hizb 5-6)
    (2, 253, 42),
    (2, 263, 44),
    (2, 272, 46),
    (2, 283, 49),
    (3, 15, 51),
    (3, 33, 54),
    (3, 52, 56),
    (3, 75, 59),
    // Juz 4 (Hizb 7-8)
    (3, 93, 62),
    (3, 113, 64),
    (3, 133, 67),
    (3, 153, 69),
    (3, 171, 72),
    (3, 186, 74),
    (4, 1, 77),
    (4, 12, 79),
    // Juz 5 (Hizb 9-10)
    (4, 24, 82),
    (4, 36, 84),
    (4, 58, 87),
    (4, 74, 89),
    (4, 88, 92),
    (4, 100, 94),
    (4, 114, 97),
    (4, 135, 100),
    // Juz 6 (Hizb 11-12)
    (4, 148, 102),
    (4, 163, 104),
    (5, 1, 106),
    (5, 12, 109),
    (5, 27, 112),
    (5, 41, 114),
    (5, 51, 117),
    (5, 67, 119),
    // Juz 7 (Hizb 13-14)
    (5, 82, 121),
    (5, 97, 124),
    (5, 109, 126),
    (6, 13, 129),
    (6, 36, 132),
    (6, 59, 134),
    (6, 74, 137),
    (6, 95, 140),
    // Juz 8 (Hizb 15-16)
    (6, 111, 142),
    (6, 127, 144),
    (6, 141, 146),
    (6, 151, 148),
    (7, 1, 151),
    (7, 31, 154),
    (7, 47, 156),
    (7, 65, 158),
    // Juz 9 (Hizb 17-18)
    (7, 88, 162),
    (7, 117, 164),
    (7, 142, 167),
    (7, 156, 170),
    (7, 171, 173),
    (7, 189, 175),
    (8, 1, 177),
    (8, 22, 179),
    // Juz 10 (Hizb 19-20)
    (8, 41, 182),
    (8, 61, 184),
    (9, 1, 187),
    (9, 19, 189),
    (9, 34, 192),
    (9, 46, 194),
    (9, 60, 196),
    (9, 75, 199),
    // Juz 11 (Hizb 21-22)
    (9, 93, 201),
    (9, 111, 204),
    (9, 122, 206),
    (10, 11, 209),
    (10, 26, 212),
    (10, 53, 214),
    (10, 71, 217),
    (10, 90, 219),
    // Juz 12 (Hizb 23-24)
    (11, 6, 222),
    (11, 24, 224),
    (11, 41, 226),
    (11, 61, 228),
    (11, 84, 231),
    (11, 108, 233),
    (12, 7, 236),
    (12, 30, 238),
    // Juz 13 (Hizb 25-26)
    (12, 53, 242),
    (12, 77, 244),
    (12, 101, 247),
    (13, 5, 249),
    (13, 19, 252),
    (13, 35, 254),
    (14, 10, 256),
    (14, 28, 259),
    // Juz 14 (Hizb 27-28)
    (15, 1, 262),
    (15, 49, 264),
    (16, 1, 267),
    (16, 30, 270),
    (16, 51, 272),
    (16, 75, 275),
    (16, 90, 277),
    (16, 111, 280),
    // Juz 15 (Hizb 29-30)
    (17, 1, 282),
    (17, 23, 284),
    (17, 50, 287),
    (17, 70, 289),
    (17, 99, 292),
    (18, 17, 295),
    (18, 32, 297),
    (18, 51, 299),
    // Juz 16 (Hizb 31-32)
    (18, 75, 302),
    (18, 99, 304),
    (19, 22, 306),
    (19, 59, 309),
    (20, 1, 312),
    (20, 55, 315),
    (20, 83, 317),
    (20, 111, 319),
    // Juz 17 (Hizb 33-34)
    (21, 1, 322),
    (21, 29, 324),
    (21, 51, 326),
    (21, 83, 329),
    (22, 1, 332),
    (22, 19, 334),
    (22, 38, 336),
    (22, 60, 339),
    // Juz 18 (Hizb 35-36)
    (23, 1, 342),
    (23, 36, 344),
    (23, 75, 347),
    (24, 1, 350),
    (24, 21, 352),
    (24, 35, 354),
    (24, 53, 356),
    (25, 1, 359),
    // Juz 19 (Hizb 37-38)
    (25, 21, 362),
    (25, 53, 364),
    (26, 1, 367),
    (26, 52, 369),
    (26, 111, 371),
    (26, 181, 374),
    (27, 1, 377),
    (27, 27, 379),
    // Juz 20 (Hizb 39-40)
    (27, 56, 382),
    (27, 82, 384),
    (28, 12, 386),
    (28, 29, 389),
    (28, 51, 392),
    (28, 76, 394),
    (29, 1, 396),
    (29, 26, 399),
    // Juz 21 (Hizb 41-42)
    (29, 46, 402),
    (30, 1, 404),
    (30, 31, 407),
    (30, 54, 410),
    (31, 22, 413),
    (32, 11, 415),
    (33, 1, 418),
    (33, 18, 420),
    // Juz 22 (Hizb 43-44)
    (33, 31, 422),
    (33, 51, 425),
    (33, 60, 426),
    (34, 10, 429),
    (34, 24, 431),
    (34, 46, 433),
    (35, 15, 436),
    (35, 41, 439),
    // Juz 23 (Hizb 45-46)
    (36, 28, 442),
    (36, 60, 444),
    (37, 22, 446),
    (37, 83, 449),
    (37, 145, 451),
    (38, 21, 454),
    (38, 52, 456),
    (39, 8, 459),
    // Juz 24 (Hizb 47-48)
    (39, 32, 462),
    (39, 53, 464),
    (40, 1, 467),
    (40, 21, 469),
    (40, 41, 472),
    (40, 66, 474),
    (41, 9, 477),
    (41, 25, 479),
    // Juz 25 (Hizb 49-50)
    (41, 47, 482),
    (42, 13, 484),
    (42, 27, 486),
    (42, 51, 488),
    (43, 24, 491),
    (43, 57, 493),
    (44, 17, 496),
    (45, 12, 499),
    // Juz 26 (Hizb 51-52)
    (46, 1, 502),
    (46, 21, 505),
    (47, 10, 507),
    (47, 33, 510),
    (48, 18, 513),
    (49, 1, 515),
    (49, 14, 517),
    (50, 27, 519),
    // Juz 27 (Hizb 53-54)
    (51, 31, 522),
    (52, 24, 524),
    (53, 26, 526),
    (54, 9, 529),
    (55, 1, 531),
    (56, 1, 534),
    (56, 75, 536),
    (57, 16, 539),
    // Juz 28 (Hizb 55-56)
    (58, 1, 542),
    (58, 14, 544),
    (59, 11, 547),
    (60, 7, 550),
    (62, 1, 553),
    (63, 4, 554),
    (65, 1, 558),
    (66, 1, 560),
    // Juz 29 (Hizb 57-58)
    (67, 1, 562),
    (68, 1, 564),
    (69, 1, 566),
    (70, 19, 569),
    (72, 1, 572),
    (73, 20, 575),
    (75, 1, 577),
    (76, 19, 579),
    // Juz 30 (Hizb 59-60)
    (78, 1, 582),
    (80, 1, 585),
    (82, 1, 587),
    (84, 1, 589),
    (87, 1, 591),
    (90, 1, 594),
    (94, 1, 596),
    (100, 9, 600),
];

const fn build_rub_anchors() -> [QuranAnchor; 240] {
    let mut out = [QuranAnchor {
        index: 1,
        verse: VerseKey { surah: 1, ayah: 1 },
        madani_page: 1,
    }; 240];
    let mut i = 0;
    while i < 240 {
        let (surah, ayah, madani_page) = RUB_RAW[i];
        out[i] = QuranAnchor {
            index: (i as u8) + 1,
            verse: VerseKey { surah, ayah },
            madani_page,
        };
        i += 1;
    }
    out
}

const fn build_hizb_anchors() -> [QuranAnchor; 60] {
    let mut out = [QuranAnchor {
        index: 1,
        verse: VerseKey { surah: 1, ayah: 1 },
        madani_page: 1,
    }; 60];
    let mut i = 0;
    while i < 60 {
        let (surah, ayah, madani_page) = RUB_RAW[i * 4];
        out[i] = QuranAnchor {
            index: (i as u8) + 1,
            verse: VerseKey { surah, ayah },
            madani_page,
        };
        i += 1;
    }
    out
}

const fn build_juz_anchors() -> [QuranAnchor; 30] {
    let mut out = [QuranAnchor {
        index: 1,
        verse: VerseKey { surah: 1, ayah: 1 },
        madani_page: 1,
    }; 30];
    let mut i = 0;
    while i < 30 {
        let (surah, ayah, madani_page) = RUB_RAW[i * 8];
        out[i] = QuranAnchor {
            index: (i as u8) + 1,
            verse: VerseKey { surah, ayah },
            madani_page,
        };
        i += 1;
    }
    out
}

/// All 240 Rub' al-Hizb quarter anchors in ascending Quran order.
pub const RUB_ANCHORS: [QuranAnchor; 240] = build_rub_anchors();

/// All 60 Hizb anchors (every 4th Rub') in ascending Quran order.
pub const HIZB_ANCHORS: [QuranAnchor; 60] = build_hizb_anchors();

/// All 30 Juz anchors (every 8th Rub') in ascending Quran order.
pub const JUZ_ANCHORS: [QuranAnchor; 30] = build_juz_anchors();

/// Returns the starting anchor for `juz` (`1..=30`).
pub fn juz_anchor(juz: u8) -> BayaanResult<QuranAnchor> {
    if !(1..=TOTAL_JUZ).contains(&juz) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid juz {juz}: expected 1..={TOTAL_JUZ}"),
        });
    }
    JUZ_ANCHORS
        .get(usize::from(juz - 1))
        .copied()
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("invalid juz {juz}: expected 1..={TOTAL_JUZ}"),
        })
}

/// Returns the starting anchor for `hizb` (`1..=60`).
pub fn hizb_anchor(hizb: u8) -> BayaanResult<QuranAnchor> {
    if !(1..=TOTAL_HIZB).contains(&hizb) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid hizb {hizb}: expected 1..={TOTAL_HIZB}"),
        });
    }
    HIZB_ANCHORS
        .get(usize::from(hizb - 1))
        .copied()
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("invalid hizb {hizb}: expected 1..={TOTAL_HIZB}"),
        })
}

/// Returns the starting anchor for `rub` (`1..=240`).
pub fn rub_anchor(rub: u8) -> BayaanResult<QuranAnchor> {
    if !(1..=TOTAL_RUB).contains(&rub) {
        return Err(BayaanError::InvalidArgument {
            message: format!("invalid rub {rub}: expected 1..={TOTAL_RUB}"),
        });
    }
    RUB_ANCHORS
        .get(usize::from(rub - 1))
        .copied()
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("invalid rub {rub}: expected 1..={TOTAL_RUB}"),
        })
}

/// Resolves the 1-based Juz (`1..=30`) containing a 604-page Madani page.
pub fn juz_for_madani_page(page: u16) -> BayaanResult<u8> {
    if page == 0 || page > MADANI_TOTAL_PAGES {
        return Err(BayaanError::InvalidPage {
            page,
            max_page: MADANI_TOTAL_PAGES,
        });
    }
    let idx = JUZ_START_PAGES.partition_point(|&start_page| start_page <= page);
    Ok((idx as u8).max(1))
}

/// Binary-searches a sorted anchor slice to locate the division containing `key`.
pub(crate) fn anchor_index_for_verse(anchors: &[QuranAnchor], key: VerseKey) -> u8 {
    let pos = anchors.partition_point(|anchor| anchor.verse <= key);
    if pos == 0 {
        1
    } else {
        anchors.get(pos - 1).map_or(1, |anchor| anchor.index)
    }
}
