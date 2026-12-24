//! Data for the fuzzy catalog search: score tiers, filler words, featured reciters, surah aliases
//! and rewayah display labels.

// ═══════════════════════════════════════════════════════════════════════════
// Fuzzy Catalog Search Engine (`createSearchIndex.ts` & `catalog.ts` parity)
// ═══════════════════════════════════════════════════════════════════════════

/// Score tier constants matching `utils/search/createSearchIndex.ts` `TIER`.
pub const CATALOG_TIER_EXACT: f64 = 100.0;
pub const CATALOG_TIER_PREFIX: f64 = 90.0;
pub const CATALOG_TIER_WORD_PREFIX: f64 = 80.0;
pub const CATALOG_TIER_SUBSTRING: f64 = 60.0;
pub const CATALOG_TIER_COMPACT: f64 = 55.0;
pub const CATALOG_TIER_SKELETON: f64 = 45.0;
pub const CATALOG_TIER_FUZZY: f64 = 30.0;

/// Maximum input characters considered by catalog search (`MAX_QUERY_LENGTH`).
pub const CATALOG_MAX_QUERY_LENGTH: usize = 100;

pub(super) const ARTICLE_SPELLING_COST: f64 = 2.0;

/// Surah words ignored anywhere in a Surah search query (`utils/search/catalog.ts` `SURAH_WORDS`).
pub const CATALOG_SURAH_WORDS: &[&str] = &[
    "surah", "surat", "sura", "soorah", "chapter", "سوره", "سورت",
];

/// Link words dropped directly after a surah word when another word follows (`SURAH_LINK_WORDS`).
pub const CATALOG_SURAH_LINK_WORDS: &[&str] = &["e", "no", "number", "رقم"];

/// Reciter title / patronymic filler words (`utils/search/catalog.ts` `RECITER_FILLER_WORDS`).
pub const CATALOG_RECITER_FILLER_WORDS: &[&str] = &[
    "sheikh",
    "shaikh",
    "shaykh",
    "sheik",
    "shaik",
    "shiekh",
    "qari",
    "qaari",
    "imam",
    "bin",
    "ibn",
    "الشيخ",
    "شيخ",
    "القاري",
    "قاري",
    "الامام",
    "امام",
    "بن",
];

/// Featured reciters receiving `+1.0` search boost (`data/featuredReciters.ts` `FEATURED_RECITER_NAMES`).
pub const CATALOG_FEATURED_RECITER_NAMES: &[&str] = &[
    "Albaraa Basfar",
    "Mishary Alafasi",
    "Abdulbasit Abdulsamad",
    "Mahmoud Khalil Al-Hussary",
    "Mohammed Siddiq Al-Minshawi",
    "Abdulrahman Alsudaes",
    "Saud Al-Shuraim",
    "Mohammed Ayyub",
    "Mohammed Jibreel",
    "Maher Al Meaqly",
    "Hazem Hassan",
    "Ahmad Deban",
    "Mohammed Hamed",
    "Ahmad Talib bin Humaid",
    "Idrees Abkr",
    "Abdullah Al-Johany",
    "Ahmad Al-Ajmy",
    "Saad Al-Ghamdi",
    "Mahmoud Ali Albanna",
    "Yasser Al-Dosari",
    "Ayyub Asif",
    "Haitham Aldukhain",
];

/// Alternate Surah names indexed at weight `0.9` (`data/searchAliases.ts` `SURAH_ALIASES`).
pub fn surah_aliases(surah_id: u16) -> &'static [&'static str] {
    match surah_id {
        1 => &[
            "Al-Hamd",
            "Umm al-Kitab",
            "The Opening",
            "الحمد",
            "أم الكتاب",
        ],
        9 => &["Bara'ah", "براءة"],
        17 => &["Bani Isra'il", "بني إسرائيل"],
        21 => &["Al-Ambiya"],
        36 => &["Yaseen", "Yasin", "Ya Seen"],
        40 => &["Al-Mu'min", "المؤمن"],
        41 => &["Ha-Mim Sajdah", "حم السجدة"],
        45 => &["Al-Jasiya"],
        47 => &["Al-Qital", "القتال"],
        51 => &["Az-Zariyat"],
        56 => &["Al-Waqiya"],
        67 => &["Tabarak", "تبارك"],
        74 => &["Al-Mudassir", "Al-Muddassir"],
        76 => &["Ad-Dahr", "الدهر"],
        78 => &["Amma", "عم"],
        93 => &["Ad-Dhuha", "Az-Zuha"],
        94 => &["Alam Nashrah", "Al-Inshirah", "الانشراح"],
        96 => &["Iqra", "اقرأ"],
        102 => &["At-Takasur"],
        108 => &["Al-Kausar", "Al-Kawsar"],
        111 => &["Al-Lahab", "Tabbat", "اللهب", "تبت"],
        112 => &["At-Tawhid", "التوحيد"],
        _ => &[],
    }
}

/// Alternate Surah spellings indexed at full weight `1.0` (`data/searchAliases.ts` `SURAH_NAME_SPELLINGS`).
pub fn surah_name_spellings(surah_id: u16) -> &'static [&'static str] {
    match surah_id {
        36 => &["ياسين"],
        _ => &[],
    }
}

/// Maps a raw API rewayah name (or alias) to its short display label matching
/// `services/rewayah/RewayahIdentity.ts` `getDisplayLabelFromName` (English short labels).
pub fn rewayah_display_label(raw_name: &str) -> &str {
    match raw_name {
        "Warsh A'n Nafi'"
        | "Warsh A'n Nafi' Men Tariq Alazraq"
        | "Warsh A'n Nafi' Men Tariq Abi Baker Alasbahani" => "Warsh",
        "Qalon A'n Nafi'" | "Qalon A'n Nafi' Men Tariq Abi Nasheet" => "Qalun",
        "Albizi A'n Ibn Katheer" | "Albizi and Qunbol A'n Ibn Katheer" => "Al-Bazzi",
        "Qunbol A'n Ibn Katheer" => "Qunbul",
        "Aldori A'n Abi Amr" => "Al-Duri (Abu Amr)",
        "Assosi A'n Abi Amr" => "Al-Susi",
        "Ibn Thakwan A'n Ibn Amer" => "Ibn Dhakwan",
        "Hesham A'n Ibn Amer" => "Hisham",
        "Hafs A'n Assem" => "Hafs",
        "Shu'bah A'n Assem" => "Shu'bah",
        "Khalaf A'n Hamzah" => "Khalaf (Hamzah)",
        "Khallad A'n Hamzah" => "Khallad",
        "AlDorai A'n Al-Kisa'ai" => "Al-Duri (al-Kisa'i)",
        "Abu Al-Harith A'n Al-Kisa'i" => "Abu al-Harith",
        "Ibn Jammaz A'n Abi Ja'far" => "Ibn Jammaz",
        "Ibn Wardan A'n Abi Ja'far" => "Ibn Wardan",
        "Rawh A'n Ya'qub" => "Rawh",
        "Ruwais A'n Ya'qub" => "Ruwais",
        "Idris A'n Khalaf Al-Bazzar" => "Idris",
        "Ishaq A'n Khalaf Al-Bazzar" => "Ishaq",
        // Combined field recording ("Rowis and Rawh A'n Yakoob Al Hadrami") or unknown: pass through.
        other => other,
    }
}

/// Arabic counterpart of [`rewayah_display_label`] (`content:rewayah.short` in the `ar` locale),
/// or `None` for combined and unknown rewayat, whose raw name is their only label.
pub(super) fn rewayah_display_label_ar(raw_name: &str) -> Option<&'static str> {
    Some(match rewayah_display_label(raw_name) {
        "Hafs" => "حفص",
        "Shu'bah" => "شعبة",
        "Al-Bazzi" => "البزي",
        "Qunbul" => "قنبل",
        "Warsh" => "ورش",
        "Qalun" => "قالون",
        "Al-Duri (Abu Amr)" => "الدوري (أبو عمرو)",
        "Al-Susi" => "السوسي",
        "Hisham" => "هشام",
        "Ibn Dhakwan" => "ابن ذكوان",
        "Khalaf (Hamzah)" => "خلف (حمزة)",
        "Khallad" => "خلاد",
        "Al-Duri (al-Kisa'i)" => "الدوري (الكسائي)",
        "Abu al-Harith" => "أبو الحارث",
        "Ibn Jammaz" => "ابن جماز",
        "Ibn Wardan" => "ابن وردان",
        "Rawh" => "روح",
        "Ruwais" => "رويس",
        "Idris" => "إدريس",
        "Ishaq" => "إسحاق",
        _ => return None,
    })
}
