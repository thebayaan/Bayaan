//! Canonical 20-rewayah taxonomy (`RewayahIdentity.ts` parity).

use bayaan_models::RewayahId;

// ============================================================================
// 1. Canonical 20-Rewayah Taxonomy (`RewayahIdentity.ts` 1:1 Parity)
// ============================================================================

/// Metadata entry for one of the 20 canonical Quranic transmissions (`RewayahIdentity.ts`):
/// 8 with bundled Digital Khatt text/diff overlays + 12 taxonomy-only (audio-only today).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct RewayahTaxonomyEntry {
    /// Canonical slug (`"hafs"`, `"warsh"`, `"hisham"`, ..., `"ishaq"`).
    pub slug: &'static str,
    /// Bundled [`RewayahId`] when text data is bundled (`Some` for the first 8, `None` for the 12 taxonomy-only).
    pub bundled_id: Option<RewayahId>,
    /// Qari (Imam) identifier matching `RewayahIdentity.ts::QARI_OF`.
    pub qari_id: &'static str,
    /// True iff Digital Khatt word data is bundled (`hasTextData`).
    pub has_text_data: bool,
    /// True iff `<prefix>-diff.json` is bundled (`hasDiffData` — the 7 non-Hafs bundled rewayat).
    pub has_diff_data: bool,
    /// Short English label.
    pub short_name_en: &'static str,
    /// Full "Student 'an Teacher" English label.
    pub long_name_en: &'static str,
    /// Short Arabic label.
    pub short_name_arabic: &'static str,
    /// Full Arabic label.
    pub long_name_arabic: &'static str,
}

/// Complete 20-rewayah taxonomy table matching `develop-ref/services/rewayah/RewayahIdentity.ts` order.
pub const REWAYAH_TAXONOMY: [RewayahTaxonomyEntry; 20] = [
    // ── 8 bundled with Digital Khatt text data ───────────────────────────────
    RewayahTaxonomyEntry {
        slug: "hafs",
        bundled_id: Some(RewayahId::Hafs),
        qari_id: "asim",
        has_text_data: true,
        has_diff_data: false,
        short_name_en: "Hafs",
        long_name_en: "Hafs 'an 'Asim",
        short_name_arabic: "حفص",
        long_name_arabic: "حفص عن عاصم",
    },
    RewayahTaxonomyEntry {
        slug: "shubah",
        bundled_id: Some(RewayahId::Shubah),
        qari_id: "asim",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Shu'bah",
        long_name_en: "Shu'bah 'an 'Asim",
        short_name_arabic: "شعبة",
        long_name_arabic: "شعبة عن عاصم",
    },
    RewayahTaxonomyEntry {
        slug: "al-bazzi",
        bundled_id: Some(RewayahId::Bazzi),
        qari_id: "ibnKathir",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Al-Bazzi",
        long_name_en: "Al-Bazzi 'an Ibn Kathir",
        short_name_arabic: "البزي",
        long_name_arabic: "البزي عن ابن كثير",
    },
    RewayahTaxonomyEntry {
        slug: "qunbul",
        bundled_id: Some(RewayahId::Qunbul),
        qari_id: "ibnKathir",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Qunbul",
        long_name_en: "Qunbul 'an Ibn Kathir",
        short_name_arabic: "قنبل",
        long_name_arabic: "قنبل عن ابن كثير",
    },
    RewayahTaxonomyEntry {
        slug: "warsh",
        bundled_id: Some(RewayahId::Warsh),
        qari_id: "nafi",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Warsh",
        long_name_en: "Warsh 'an Nafi'",
        short_name_arabic: "ورش",
        long_name_arabic: "ورش عن نافع",
    },
    RewayahTaxonomyEntry {
        slug: "qalun",
        bundled_id: Some(RewayahId::Qalun),
        qari_id: "nafi",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Qalun",
        long_name_en: "Qalun 'an Nafi'",
        short_name_arabic: "قالون",
        long_name_arabic: "قالون عن نافع",
    },
    RewayahTaxonomyEntry {
        slug: "al-duri-abi-amr",
        bundled_id: Some(RewayahId::Duri),
        qari_id: "abuAmr",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Al-Duri (Abu Amr)",
        long_name_en: "Al-Duri 'an Abi 'Amr",
        short_name_arabic: "الدوري (أبو عمرو)",
        long_name_arabic: "الدوري عن أبي عمرو",
    },
    RewayahTaxonomyEntry {
        slug: "al-susi",
        bundled_id: Some(RewayahId::Susi),
        qari_id: "abuAmr",
        has_text_data: true,
        has_diff_data: true,
        short_name_en: "Al-Susi",
        long_name_en: "Al-Susi 'an Abi 'Amr",
        short_name_arabic: "السوسي",
        long_name_arabic: "السوسي عن أبي عمرو",
    },
    // ── 12 taxonomy-only rewayat (audio works, text preview unavailable) ─────
    RewayahTaxonomyEntry {
        slug: "hisham",
        bundled_id: None,
        qari_id: "ibnAmir",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Hisham",
        long_name_en: "Hisham 'an Ibn 'Amir",
        short_name_arabic: "هشام",
        long_name_arabic: "هشام عن ابن عامر",
    },
    RewayahTaxonomyEntry {
        slug: "ibn-dhakwan",
        bundled_id: None,
        qari_id: "ibnAmir",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ibn Dhakwan",
        long_name_en: "Ibn Dhakwan 'an Ibn 'Amir",
        short_name_arabic: "ابن ذكوان",
        long_name_arabic: "ابن ذكوان عن ابن عامر",
    },
    RewayahTaxonomyEntry {
        slug: "khalaf-an-hamzah",
        bundled_id: None,
        qari_id: "hamzah",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Khalaf (Hamzah)",
        long_name_en: "Khalaf 'an Hamzah",
        short_name_arabic: "خلف (حمزة)",
        long_name_arabic: "خلف عن حمزة",
    },
    RewayahTaxonomyEntry {
        slug: "khallad",
        bundled_id: None,
        qari_id: "hamzah",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Khallad",
        long_name_en: "Khallad 'an Hamzah",
        short_name_arabic: "خلاد",
        long_name_arabic: "خلاد عن حمزة",
    },
    RewayahTaxonomyEntry {
        slug: "al-duri-al-kisai",
        bundled_id: None,
        qari_id: "kisai",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Al-Duri (al-Kisa'i)",
        long_name_en: "Al-Duri 'an Al-Kisa'i",
        short_name_arabic: "الدوري (الكسائي)",
        long_name_arabic: "الدوري عن الكسائي",
    },
    RewayahTaxonomyEntry {
        slug: "abu-al-harith",
        bundled_id: None,
        qari_id: "kisai",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Abu al-Harith",
        long_name_en: "Abu Al-Harith 'an Al-Kisa'i",
        short_name_arabic: "أبو الحارث",
        long_name_arabic: "أبو الحارث عن الكسائي",
    },
    RewayahTaxonomyEntry {
        slug: "ibn-jammaz",
        bundled_id: None,
        qari_id: "abuJafar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ibn Jammaz",
        long_name_en: "Ibn Jammaz 'an Abi Ja'far",
        short_name_arabic: "ابن جماز",
        long_name_arabic: "ابن جماز عن أبي جعفر",
    },
    RewayahTaxonomyEntry {
        slug: "ibn-wardan",
        bundled_id: None,
        qari_id: "abuJafar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ibn Wardan",
        long_name_en: "Ibn Wardan 'an Abi Ja'far",
        short_name_arabic: "ابن وردان",
        long_name_arabic: "ابن وردان عن أبي جعفر",
    },
    RewayahTaxonomyEntry {
        slug: "rawh",
        bundled_id: None,
        qari_id: "yaqub",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Rawh",
        long_name_en: "Rawh 'an Ya'qub",
        short_name_arabic: "روح",
        long_name_arabic: "روح عن يعقوب",
    },
    RewayahTaxonomyEntry {
        slug: "ruwais",
        bundled_id: None,
        qari_id: "yaqub",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ruwais",
        long_name_en: "Ruwais 'an Ya'qub",
        short_name_arabic: "رويس",
        long_name_arabic: "رويس عن يعقوب",
    },
    RewayahTaxonomyEntry {
        slug: "idris",
        bundled_id: None,
        qari_id: "khalafAlBazzar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Idris",
        long_name_en: "Idris 'an Khalaf",
        short_name_arabic: "إدريس",
        long_name_arabic: "إدريس عن خلف",
    },
    RewayahTaxonomyEntry {
        slug: "ishaq",
        bundled_id: None,
        qari_id: "khalafAlBazzar",
        has_text_data: false,
        has_diff_data: false,
        short_name_en: "Ishaq",
        long_name_en: "Ishaq 'an Khalaf",
        short_name_arabic: "إسحاق",
        long_name_arabic: "إسحاق عن خلف",
    },
];

/// Returns all 20 canonical rewayah taxonomy entries (8 bundled + 12 taxonomy-only).
pub const fn all_rewayah_taxonomy() -> &'static [RewayahTaxonomyEntry; 20] {
    &REWAYAH_TAXONOMY
}

/// Resolves a canonical slug, legacy/registry alias, reciter-catalog slug, or catalog name
/// (`"Al-Duri (Abu Amr)"`, `"Shu'bah A'n Assem"`) into one of the 20 [`RewayahTaxonomyEntry`] records.
pub fn resolve_rewayah_taxonomy(input: &str) -> Option<&'static RewayahTaxonomyEntry> {
    let norm = input
        .to_ascii_lowercase()
        .replace(['\'', '(', ')'], "")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join("-");
    let canonical = match norm.as_str() {
        "hafs" | "hafs-an-assem" => "hafs",
        "shubah" | "shouba" | "shubah-an-assem" => "shubah",
        "al-bazzi"
        | "bazzi"
        | "albizi-an-ibn-katheer"
        | "al-bazzi-qunbul"
        | "albizi-and-qunbol-an-ibn-katheer" => "al-bazzi",
        "qunbul" | "qumbul" | "qunbol" | "qunbol-an-ibn-katheer" => "qunbul",
        "warsh"
        | "warsh-an-nafi"
        | "warsh-azraq"
        | "warsh-asbahani"
        | "warsh-an-nafi-men-tariq-alazraq"
        | "warsh-an-nafi-men-tariq-abi-baker-alasbahani" => "warsh",
        "qalun"
        | "qalon"
        | "qaloon"
        | "qalon-an-nafi"
        | "qalon-nasheet"
        | "qalon-an-nafi-men-tariq-abi-nasheet" => "qalun",
        "al-duri-abi-amr" | "duri" | "doori" | "al-duri" | "aldori-an-abi-amr" | "al-duri-amr"
        | "al-duri-abu-amr" => "al-duri-abi-amr",
        "al-susi" | "susi" | "soosi" | "assosi-an-abi-amr" => "al-susi",
        "hisham" | "hesham-an-ibn-amer" => "hisham",
        "ibn-dhakwan" | "ibn-thakwan-an-ibn-amer" => "ibn-dhakwan",
        "khalaf-an-hamzah" | "khalaf" | "khalaf-hamzah" => "khalaf-an-hamzah",
        "khallad" | "khallad-an-hamzah" => "khallad",
        "al-duri-al-kisai" | "aldorai-an-alkisaai" | "al-duri-kisai" | "aldorai-an-al-kisaai" => {
            "al-duri-al-kisai"
        }
        "abu-al-harith" | "abu-al-harith-an-alkisai" | "abu-al-harith-an-al-kisai" => {
            "abu-al-harith"
        }
        "ibn-jammaz" | "ibn-jammaz-an-abi-jafar" => "ibn-jammaz",
        "ibn-wardan" | "ibn-wardan-an-abi-jafar" => "ibn-wardan",
        "rawh" | "rawh-an-yaqub" => "rawh",
        "ruwais" | "ruways" | "ruwais-an-yaqub" => "ruwais",
        "idris" | "idris-an-khalaf" | "idris-an-khalaf-al-bazzar" => "idris",
        "ishaq" | "ishaq-an-khalaf" | "ishaq-an-khalaf-al-bazzar" => "ishaq",
        _ => return None,
    };
    REWAYAH_TAXONOMY.iter().find(|e| e.slug == canonical)
}
