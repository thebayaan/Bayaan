//! Verified 114-surah metadata catalog, Juz lookups, and Mushaf page bounds.
//!
//! Every field of [`SURAH_ENTRIES`] and [`SURAH_CATALOG`] matches Bayaan's
//! `assets-linked/catalogs/surahData.json` verbatim (114 surahs, 6,236 verses).

use std::sync::LazyLock;

use bayaan_models::{
    BayaanError, BayaanResult, MushafScript, RevelationPlace, SurahMeta, TOTAL_SURAHS, VerseKey,
};
use serde::{Deserialize, Serialize};

use crate::page_bounds::MADANI_PAGE_BOUNDS;
use crate::rewayah::{
    HIZB_ANCHORS, JUZ_ANCHORS, JUZ_START_PAGES, RUB_ANCHORS, TOTAL_JUZ, anchor_index_for_verse,
    juz_anchor,
};

/// Zero-allocation static record for one of the 114 surahs, including its
/// starting Juz (`1..=30`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct SurahEntry {
    pub id: u16,
    pub name: &'static str,
    pub name_arabic: &'static str,
    pub translated_name_english: &'static str,
    pub revelation_place: RevelationPlace,
    pub revelation_order: u16,
    pub bismillah_pre: bool,
    pub verses_count: u16,
    pub start_page: u16,
    pub end_page: u16,
    /// Juz (`1..=30`) in which ayah 1 of this surah begins.
    pub juz_start: u8,
}

impl SurahEntry {
    /// Converts this static entry into the UniFFI-exportable [`SurahMeta`] record.
    pub fn to_surah_meta(&self) -> SurahMeta {
        SurahMeta {
            id: self.id,
            name: self.name.to_owned(),
            name_arabic: self.name_arabic.to_owned(),
            translated_name_english: self.translated_name_english.to_owned(),
            revelation_place: self.revelation_place,
            revelation_order: self.revelation_order,
            bismillah_pre: self.bismillah_pre,
            verses_count: self.verses_count,
            start_page: self.start_page,
            end_page: self.end_page,
        }
    }
}

/// Verified verse boundaries for a single Mushaf page under a given [`MushafScript`].
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
pub struct PageBounds {
    pub script: MushafScript,
    pub page: u16,
    pub total_pages: u16,
    pub first_verse: VerseKey,
    pub last_verse: VerseKey,
    /// Juz (`1..=30`) at the start of this page.
    pub juz: u8,
}

/// Compile-time static table of all 114 surahs matching `surahData.json`.
pub const SURAH_ENTRIES: [SurahEntry; 114] = [
    SurahEntry {
        id: 1,
        name: "Al-Fatihah",
        name_arabic: "الفاتحة",
        translated_name_english: "The Opener",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 5,
        bismillah_pre: false,
        verses_count: 7,
        start_page: 1,
        end_page: 1,
        juz_start: 1,
    },
    SurahEntry {
        id: 2,
        name: "Al-Baqarah",
        name_arabic: "البقرة",
        translated_name_english: "The Cow",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 87,
        bismillah_pre: true,
        verses_count: 286,
        start_page: 2,
        end_page: 49,
        juz_start: 1,
    },
    SurahEntry {
        id: 3,
        name: "Ali 'Imran",
        name_arabic: "آل عمران",
        translated_name_english: "Family of Imran",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 89,
        bismillah_pre: true,
        verses_count: 200,
        start_page: 50,
        end_page: 76,
        juz_start: 3,
    },
    SurahEntry {
        id: 4,
        name: "An-Nisa",
        name_arabic: "النساء",
        translated_name_english: "The Women",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 92,
        bismillah_pre: true,
        verses_count: 176,
        start_page: 77,
        end_page: 106,
        juz_start: 4,
    },
    SurahEntry {
        id: 5,
        name: "Al-Ma'idah",
        name_arabic: "المائدة",
        translated_name_english: "The Table Spread",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 112,
        bismillah_pre: true,
        verses_count: 120,
        start_page: 106,
        end_page: 127,
        juz_start: 6,
    },
    SurahEntry {
        id: 6,
        name: "Al-An'am",
        name_arabic: "الأنعام",
        translated_name_english: "The Cattle",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 55,
        bismillah_pre: true,
        verses_count: 165,
        start_page: 128,
        end_page: 150,
        juz_start: 7,
    },
    SurahEntry {
        id: 7,
        name: "Al-A'raf",
        name_arabic: "الأعراف",
        translated_name_english: "The Heights",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 39,
        bismillah_pre: true,
        verses_count: 206,
        start_page: 151,
        end_page: 176,
        juz_start: 8,
    },
    SurahEntry {
        id: 8,
        name: "Al-Anfal",
        name_arabic: "الأنفال",
        translated_name_english: "The Spoils of War",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 88,
        bismillah_pre: true,
        verses_count: 75,
        start_page: 177,
        end_page: 186,
        juz_start: 9,
    },
    SurahEntry {
        id: 9,
        name: "At-Tawbah",
        name_arabic: "التوبة",
        translated_name_english: "The Repentance",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 113,
        bismillah_pre: false,
        verses_count: 129,
        start_page: 187,
        end_page: 207,
        juz_start: 10,
    },
    SurahEntry {
        id: 10,
        name: "Yunus",
        name_arabic: "يونس",
        translated_name_english: "Jonah",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 51,
        bismillah_pre: true,
        verses_count: 109,
        start_page: 208,
        end_page: 221,
        juz_start: 11,
    },
    SurahEntry {
        id: 11,
        name: "Hud",
        name_arabic: "هود",
        translated_name_english: "Hud",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 52,
        bismillah_pre: true,
        verses_count: 123,
        start_page: 221,
        end_page: 235,
        juz_start: 11,
    },
    SurahEntry {
        id: 12,
        name: "Yusuf",
        name_arabic: "يوسف",
        translated_name_english: "Joseph",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 53,
        bismillah_pre: true,
        verses_count: 111,
        start_page: 235,
        end_page: 248,
        juz_start: 12,
    },
    SurahEntry {
        id: 13,
        name: "Ar-Ra'd",
        name_arabic: "الرعد",
        translated_name_english: "The Thunder",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 96,
        bismillah_pre: true,
        verses_count: 43,
        start_page: 249,
        end_page: 255,
        juz_start: 13,
    },
    SurahEntry {
        id: 14,
        name: "Ibrahim",
        name_arabic: "ابراهيم",
        translated_name_english: "Abraham",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 72,
        bismillah_pre: true,
        verses_count: 52,
        start_page: 255,
        end_page: 261,
        juz_start: 13,
    },
    SurahEntry {
        id: 15,
        name: "Al-Hijr",
        name_arabic: "الحجر",
        translated_name_english: "The Rocky Tract",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 54,
        bismillah_pre: true,
        verses_count: 99,
        start_page: 262,
        end_page: 267,
        juz_start: 14,
    },
    SurahEntry {
        id: 16,
        name: "An-Nahl",
        name_arabic: "النحل",
        translated_name_english: "The Bee",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 70,
        bismillah_pre: true,
        verses_count: 128,
        start_page: 267,
        end_page: 281,
        juz_start: 14,
    },
    SurahEntry {
        id: 17,
        name: "Al-Isra",
        name_arabic: "الإسراء",
        translated_name_english: "The Night Journey",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 50,
        bismillah_pre: true,
        verses_count: 111,
        start_page: 282,
        end_page: 293,
        juz_start: 15,
    },
    SurahEntry {
        id: 18,
        name: "Al-Kahf",
        name_arabic: "الكهف",
        translated_name_english: "The Cave",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 69,
        bismillah_pre: true,
        verses_count: 110,
        start_page: 293,
        end_page: 304,
        juz_start: 15,
    },
    SurahEntry {
        id: 19,
        name: "Maryam",
        name_arabic: "مريم",
        translated_name_english: "Mary",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 44,
        bismillah_pre: true,
        verses_count: 98,
        start_page: 305,
        end_page: 312,
        juz_start: 16,
    },
    SurahEntry {
        id: 20,
        name: "Taha",
        name_arabic: "طه",
        translated_name_english: "Ta-Ha",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 45,
        bismillah_pre: true,
        verses_count: 135,
        start_page: 312,
        end_page: 321,
        juz_start: 16,
    },
    SurahEntry {
        id: 21,
        name: "Al-Anbya",
        name_arabic: "الأنبياء",
        translated_name_english: "The Prophets",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 73,
        bismillah_pre: true,
        verses_count: 112,
        start_page: 322,
        end_page: 331,
        juz_start: 17,
    },
    SurahEntry {
        id: 22,
        name: "Al-Hajj",
        name_arabic: "الحج",
        translated_name_english: "The Pilgrimage",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 103,
        bismillah_pre: true,
        verses_count: 78,
        start_page: 332,
        end_page: 341,
        juz_start: 17,
    },
    SurahEntry {
        id: 23,
        name: "Al-Mu'minun",
        name_arabic: "المؤمنون",
        translated_name_english: "The Believers",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 74,
        bismillah_pre: true,
        verses_count: 118,
        start_page: 342,
        end_page: 349,
        juz_start: 18,
    },
    SurahEntry {
        id: 24,
        name: "An-Nur",
        name_arabic: "النور",
        translated_name_english: "The Light",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 102,
        bismillah_pre: true,
        verses_count: 64,
        start_page: 350,
        end_page: 359,
        juz_start: 18,
    },
    SurahEntry {
        id: 25,
        name: "Al-Furqan",
        name_arabic: "الفرقان",
        translated_name_english: "The Criterion",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 42,
        bismillah_pre: true,
        verses_count: 77,
        start_page: 359,
        end_page: 366,
        juz_start: 18,
    },
    SurahEntry {
        id: 26,
        name: "Ash-Shu'ara",
        name_arabic: "الشعراء",
        translated_name_english: "The Poets",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 47,
        bismillah_pre: true,
        verses_count: 227,
        start_page: 367,
        end_page: 376,
        juz_start: 19,
    },
    SurahEntry {
        id: 27,
        name: "An-Naml",
        name_arabic: "النمل",
        translated_name_english: "The Ant",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 48,
        bismillah_pre: true,
        verses_count: 93,
        start_page: 377,
        end_page: 385,
        juz_start: 19,
    },
    SurahEntry {
        id: 28,
        name: "Al-Qasas",
        name_arabic: "القصص",
        translated_name_english: "The Stories",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 49,
        bismillah_pre: true,
        verses_count: 88,
        start_page: 385,
        end_page: 396,
        juz_start: 20,
    },
    SurahEntry {
        id: 29,
        name: "Al-'Ankabut",
        name_arabic: "العنكبوت",
        translated_name_english: "The Spider",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 85,
        bismillah_pre: true,
        verses_count: 69,
        start_page: 396,
        end_page: 404,
        juz_start: 20,
    },
    SurahEntry {
        id: 30,
        name: "Ar-Rum",
        name_arabic: "الروم",
        translated_name_english: "The Romans",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 84,
        bismillah_pre: true,
        verses_count: 60,
        start_page: 404,
        end_page: 410,
        juz_start: 21,
    },
    SurahEntry {
        id: 31,
        name: "Luqman",
        name_arabic: "لقمان",
        translated_name_english: "Luqman",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 57,
        bismillah_pre: true,
        verses_count: 34,
        start_page: 411,
        end_page: 414,
        juz_start: 21,
    },
    SurahEntry {
        id: 32,
        name: "As-Sajdah",
        name_arabic: "السجدة",
        translated_name_english: "The Prostration",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 75,
        bismillah_pre: true,
        verses_count: 30,
        start_page: 415,
        end_page: 417,
        juz_start: 21,
    },
    SurahEntry {
        id: 33,
        name: "Al-Ahzab",
        name_arabic: "الأحزاب",
        translated_name_english: "The Combined Forces",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 90,
        bismillah_pre: true,
        verses_count: 73,
        start_page: 418,
        end_page: 427,
        juz_start: 21,
    },
    SurahEntry {
        id: 34,
        name: "Saba",
        name_arabic: "سبإ",
        translated_name_english: "Sheba",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 58,
        bismillah_pre: true,
        verses_count: 54,
        start_page: 428,
        end_page: 434,
        juz_start: 22,
    },
    SurahEntry {
        id: 35,
        name: "Fatir",
        name_arabic: "فاطر",
        translated_name_english: "Originator",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 43,
        bismillah_pre: true,
        verses_count: 45,
        start_page: 434,
        end_page: 440,
        juz_start: 22,
    },
    SurahEntry {
        id: 36,
        name: "Ya-Sin",
        name_arabic: "يس",
        translated_name_english: "Ya Sin",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 41,
        bismillah_pre: true,
        verses_count: 83,
        start_page: 440,
        end_page: 445,
        juz_start: 22,
    },
    SurahEntry {
        id: 37,
        name: "As-Saffat",
        name_arabic: "الصافات",
        translated_name_english: "Those who set the Ranks",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 56,
        bismillah_pre: true,
        verses_count: 182,
        start_page: 446,
        end_page: 452,
        juz_start: 23,
    },
    SurahEntry {
        id: 38,
        name: "Sad",
        name_arabic: "ص",
        translated_name_english: "The Letter \"Saad\"",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 38,
        bismillah_pre: true,
        verses_count: 88,
        start_page: 453,
        end_page: 458,
        juz_start: 23,
    },
    SurahEntry {
        id: 39,
        name: "Az-Zumar",
        name_arabic: "الزمر",
        translated_name_english: "The Troops",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 59,
        bismillah_pre: true,
        verses_count: 75,
        start_page: 458,
        end_page: 467,
        juz_start: 23,
    },
    SurahEntry {
        id: 40,
        name: "Ghafir",
        name_arabic: "غافر",
        translated_name_english: "The Forgiver",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 60,
        bismillah_pre: true,
        verses_count: 85,
        start_page: 467,
        end_page: 476,
        juz_start: 24,
    },
    SurahEntry {
        id: 41,
        name: "Fussilat",
        name_arabic: "فصلت",
        translated_name_english: "Explained in Detail",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 61,
        bismillah_pre: true,
        verses_count: 54,
        start_page: 477,
        end_page: 482,
        juz_start: 24,
    },
    SurahEntry {
        id: 42,
        name: "Ash-Shuraa",
        name_arabic: "الشورى",
        translated_name_english: "The Consultation",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 62,
        bismillah_pre: true,
        verses_count: 53,
        start_page: 483,
        end_page: 489,
        juz_start: 25,
    },
    SurahEntry {
        id: 43,
        name: "Az-Zukhruf",
        name_arabic: "الزخرف",
        translated_name_english: "The Ornaments of Gold",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 63,
        bismillah_pre: true,
        verses_count: 89,
        start_page: 489,
        end_page: 495,
        juz_start: 25,
    },
    SurahEntry {
        id: 44,
        name: "Ad-Dukhan",
        name_arabic: "الدخان",
        translated_name_english: "The Smoke",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 64,
        bismillah_pre: true,
        verses_count: 59,
        start_page: 496,
        end_page: 498,
        juz_start: 25,
    },
    SurahEntry {
        id: 45,
        name: "Al-Jathiyah",
        name_arabic: "الجاثية",
        translated_name_english: "The Crouching",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 65,
        bismillah_pre: true,
        verses_count: 37,
        start_page: 499,
        end_page: 502,
        juz_start: 25,
    },
    SurahEntry {
        id: 46,
        name: "Al-Ahqaf",
        name_arabic: "الأحقاف",
        translated_name_english: "The Wind-Curved Sandhills",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 66,
        bismillah_pre: true,
        verses_count: 35,
        start_page: 502,
        end_page: 506,
        juz_start: 26,
    },
    SurahEntry {
        id: 47,
        name: "Muhammad",
        name_arabic: "محمد",
        translated_name_english: "Muhammad",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 95,
        bismillah_pre: true,
        verses_count: 38,
        start_page: 507,
        end_page: 510,
        juz_start: 26,
    },
    SurahEntry {
        id: 48,
        name: "Al-Fath",
        name_arabic: "الفتح",
        translated_name_english: "The Victory",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 111,
        bismillah_pre: true,
        verses_count: 29,
        start_page: 511,
        end_page: 515,
        juz_start: 26,
    },
    SurahEntry {
        id: 49,
        name: "Al-Hujurat",
        name_arabic: "الحجرات",
        translated_name_english: "The Rooms",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 106,
        bismillah_pre: true,
        verses_count: 18,
        start_page: 515,
        end_page: 517,
        juz_start: 26,
    },
    SurahEntry {
        id: 50,
        name: "Qaf",
        name_arabic: "ق",
        translated_name_english: "The Letter \"Qaf\"",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 34,
        bismillah_pre: true,
        verses_count: 45,
        start_page: 518,
        end_page: 520,
        juz_start: 26,
    },
    SurahEntry {
        id: 51,
        name: "Adh-Dhariyat",
        name_arabic: "الذاريات",
        translated_name_english: "The Winnowing Winds",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 67,
        bismillah_pre: true,
        verses_count: 60,
        start_page: 520,
        end_page: 523,
        juz_start: 26,
    },
    SurahEntry {
        id: 52,
        name: "At-Tur",
        name_arabic: "الطور",
        translated_name_english: "The Mount",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 76,
        bismillah_pre: true,
        verses_count: 49,
        start_page: 523,
        end_page: 525,
        juz_start: 27,
    },
    SurahEntry {
        id: 53,
        name: "An-Najm",
        name_arabic: "النجم",
        translated_name_english: "The Star",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 23,
        bismillah_pre: true,
        verses_count: 62,
        start_page: 526,
        end_page: 528,
        juz_start: 27,
    },
    SurahEntry {
        id: 54,
        name: "Al-Qamar",
        name_arabic: "القمر",
        translated_name_english: "The Moon",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 37,
        bismillah_pre: true,
        verses_count: 55,
        start_page: 528,
        end_page: 531,
        juz_start: 27,
    },
    SurahEntry {
        id: 55,
        name: "Ar-Rahman",
        name_arabic: "الرحمن",
        translated_name_english: "The Beneficent",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 97,
        bismillah_pre: true,
        verses_count: 78,
        start_page: 531,
        end_page: 534,
        juz_start: 27,
    },
    SurahEntry {
        id: 56,
        name: "Al-Waqi'ah",
        name_arabic: "الواقعة",
        translated_name_english: "The Inevitable",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 46,
        bismillah_pre: true,
        verses_count: 96,
        start_page: 534,
        end_page: 537,
        juz_start: 27,
    },
    SurahEntry {
        id: 57,
        name: "Al-Hadid",
        name_arabic: "الحديد",
        translated_name_english: "The Iron",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 94,
        bismillah_pre: true,
        verses_count: 29,
        start_page: 537,
        end_page: 541,
        juz_start: 27,
    },
    SurahEntry {
        id: 58,
        name: "Al-Mujadila",
        name_arabic: "المجادلة",
        translated_name_english: "The Pleading Woman",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 105,
        bismillah_pre: true,
        verses_count: 22,
        start_page: 542,
        end_page: 545,
        juz_start: 28,
    },
    SurahEntry {
        id: 59,
        name: "Al-Hashr",
        name_arabic: "الحشر",
        translated_name_english: "The Exile",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 101,
        bismillah_pre: true,
        verses_count: 24,
        start_page: 545,
        end_page: 548,
        juz_start: 28,
    },
    SurahEntry {
        id: 60,
        name: "Al-Mumtahanah",
        name_arabic: "الممتحنة",
        translated_name_english: "She that is to be examined",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 91,
        bismillah_pre: true,
        verses_count: 13,
        start_page: 549,
        end_page: 551,
        juz_start: 28,
    },
    SurahEntry {
        id: 61,
        name: "As-Saf",
        name_arabic: "الصف",
        translated_name_english: "The Ranks",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 109,
        bismillah_pre: true,
        verses_count: 14,
        start_page: 551,
        end_page: 552,
        juz_start: 28,
    },
    SurahEntry {
        id: 62,
        name: "Al-Jumu'ah",
        name_arabic: "الجمعة",
        translated_name_english: "The Congregation, Friday",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 110,
        bismillah_pre: true,
        verses_count: 11,
        start_page: 553,
        end_page: 554,
        juz_start: 28,
    },
    SurahEntry {
        id: 63,
        name: "Al-Munafiqun",
        name_arabic: "المنافقون",
        translated_name_english: "The Hypocrites",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 104,
        bismillah_pre: true,
        verses_count: 11,
        start_page: 554,
        end_page: 555,
        juz_start: 28,
    },
    SurahEntry {
        id: 64,
        name: "At-Taghabun",
        name_arabic: "التغابن",
        translated_name_english: "The Mutual Disillusion",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 108,
        bismillah_pre: true,
        verses_count: 18,
        start_page: 556,
        end_page: 557,
        juz_start: 28,
    },
    SurahEntry {
        id: 65,
        name: "At-Talaq",
        name_arabic: "الطلاق",
        translated_name_english: "The Divorce",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 99,
        bismillah_pre: true,
        verses_count: 12,
        start_page: 558,
        end_page: 559,
        juz_start: 28,
    },
    SurahEntry {
        id: 66,
        name: "At-Tahrim",
        name_arabic: "التحريم",
        translated_name_english: "The Prohibition",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 107,
        bismillah_pre: true,
        verses_count: 12,
        start_page: 560,
        end_page: 561,
        juz_start: 28,
    },
    SurahEntry {
        id: 67,
        name: "Al-Mulk",
        name_arabic: "الملك",
        translated_name_english: "The Sovereignty",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 77,
        bismillah_pre: true,
        verses_count: 30,
        start_page: 562,
        end_page: 564,
        juz_start: 29,
    },
    SurahEntry {
        id: 68,
        name: "Al-Qalam",
        name_arabic: "القلم",
        translated_name_english: "The Pen",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 2,
        bismillah_pre: true,
        verses_count: 52,
        start_page: 564,
        end_page: 566,
        juz_start: 29,
    },
    SurahEntry {
        id: 69,
        name: "Al-Haqqah",
        name_arabic: "الحاقة",
        translated_name_english: "The Reality",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 78,
        bismillah_pre: true,
        verses_count: 52,
        start_page: 566,
        end_page: 568,
        juz_start: 29,
    },
    SurahEntry {
        id: 70,
        name: "Al-Ma'arij",
        name_arabic: "المعارج",
        translated_name_english: "The Ascending Stairways",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 79,
        bismillah_pre: true,
        verses_count: 44,
        start_page: 568,
        end_page: 570,
        juz_start: 29,
    },
    SurahEntry {
        id: 71,
        name: "Nuh",
        name_arabic: "نوح",
        translated_name_english: "Noah",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 71,
        bismillah_pre: true,
        verses_count: 28,
        start_page: 570,
        end_page: 571,
        juz_start: 29,
    },
    SurahEntry {
        id: 72,
        name: "Al-Jinn",
        name_arabic: "الجن",
        translated_name_english: "The Jinn",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 40,
        bismillah_pre: true,
        verses_count: 28,
        start_page: 572,
        end_page: 573,
        juz_start: 29,
    },
    SurahEntry {
        id: 73,
        name: "Al-Muzzammil",
        name_arabic: "المزمل",
        translated_name_english: "The Enshrouded One",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 3,
        bismillah_pre: true,
        verses_count: 20,
        start_page: 574,
        end_page: 575,
        juz_start: 29,
    },
    SurahEntry {
        id: 74,
        name: "Al-Muddaththir",
        name_arabic: "المدثر",
        translated_name_english: "The Cloaked One",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 4,
        bismillah_pre: true,
        verses_count: 56,
        start_page: 575,
        end_page: 577,
        juz_start: 29,
    },
    SurahEntry {
        id: 75,
        name: "Al-Qiyamah",
        name_arabic: "القيامة",
        translated_name_english: "The Resurrection",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 31,
        bismillah_pre: true,
        verses_count: 40,
        start_page: 577,
        end_page: 578,
        juz_start: 29,
    },
    SurahEntry {
        id: 76,
        name: "Al-Insan",
        name_arabic: "الانسان",
        translated_name_english: "The Man",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 98,
        bismillah_pre: true,
        verses_count: 31,
        start_page: 578,
        end_page: 580,
        juz_start: 29,
    },
    SurahEntry {
        id: 77,
        name: "Al-Mursalat",
        name_arabic: "المرسلات",
        translated_name_english: "The Emissaries",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 33,
        bismillah_pre: true,
        verses_count: 50,
        start_page: 580,
        end_page: 581,
        juz_start: 29,
    },
    SurahEntry {
        id: 78,
        name: "An-Naba",
        name_arabic: "النبإ",
        translated_name_english: "The Tidings",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 80,
        bismillah_pre: true,
        verses_count: 40,
        start_page: 582,
        end_page: 583,
        juz_start: 30,
    },
    SurahEntry {
        id: 79,
        name: "An-Nazi'at",
        name_arabic: "النازعات",
        translated_name_english: "Those who drag forth",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 81,
        bismillah_pre: true,
        verses_count: 46,
        start_page: 583,
        end_page: 584,
        juz_start: 30,
    },
    SurahEntry {
        id: 80,
        name: "'Abasa",
        name_arabic: "عبس",
        translated_name_english: "He Frowned",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 24,
        bismillah_pre: true,
        verses_count: 42,
        start_page: 585,
        end_page: 585,
        juz_start: 30,
    },
    SurahEntry {
        id: 81,
        name: "At-Takwir",
        name_arabic: "التكوير",
        translated_name_english: "The Overthrowing",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 7,
        bismillah_pre: true,
        verses_count: 29,
        start_page: 586,
        end_page: 586,
        juz_start: 30,
    },
    SurahEntry {
        id: 82,
        name: "Al-Infitar",
        name_arabic: "الإنفطار",
        translated_name_english: "The Cleaving",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 82,
        bismillah_pre: true,
        verses_count: 19,
        start_page: 587,
        end_page: 587,
        juz_start: 30,
    },
    SurahEntry {
        id: 83,
        name: "Al-Mutaffifin",
        name_arabic: "المطففين",
        translated_name_english: "The Defrauding",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 86,
        bismillah_pre: true,
        verses_count: 36,
        start_page: 587,
        end_page: 589,
        juz_start: 30,
    },
    SurahEntry {
        id: 84,
        name: "Al-Inshiqaq",
        name_arabic: "الإنشقاق",
        translated_name_english: "The Sundering",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 83,
        bismillah_pre: true,
        verses_count: 25,
        start_page: 589,
        end_page: 589,
        juz_start: 30,
    },
    SurahEntry {
        id: 85,
        name: "Al-Buruj",
        name_arabic: "البروج",
        translated_name_english: "The Mansions of the Stars",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 27,
        bismillah_pre: true,
        verses_count: 22,
        start_page: 590,
        end_page: 590,
        juz_start: 30,
    },
    SurahEntry {
        id: 86,
        name: "At-Tariq",
        name_arabic: "الطارق",
        translated_name_english: "The Nightcommer",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 36,
        bismillah_pre: true,
        verses_count: 17,
        start_page: 591,
        end_page: 591,
        juz_start: 30,
    },
    SurahEntry {
        id: 87,
        name: "Al-A'la",
        name_arabic: "الأعلى",
        translated_name_english: "The Most High",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 8,
        bismillah_pre: true,
        verses_count: 19,
        start_page: 591,
        end_page: 592,
        juz_start: 30,
    },
    SurahEntry {
        id: 88,
        name: "Al-Ghashiyah",
        name_arabic: "الغاشية",
        translated_name_english: "The Overwhelming",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 68,
        bismillah_pre: true,
        verses_count: 26,
        start_page: 592,
        end_page: 592,
        juz_start: 30,
    },
    SurahEntry {
        id: 89,
        name: "Al-Fajr",
        name_arabic: "الفجر",
        translated_name_english: "The Dawn",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 10,
        bismillah_pre: true,
        verses_count: 30,
        start_page: 593,
        end_page: 594,
        juz_start: 30,
    },
    SurahEntry {
        id: 90,
        name: "Al-Balad",
        name_arabic: "البلد",
        translated_name_english: "The City",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 35,
        bismillah_pre: true,
        verses_count: 20,
        start_page: 594,
        end_page: 594,
        juz_start: 30,
    },
    SurahEntry {
        id: 91,
        name: "Ash-Shams",
        name_arabic: "الشمس",
        translated_name_english: "The Sun",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 26,
        bismillah_pre: true,
        verses_count: 15,
        start_page: 595,
        end_page: 595,
        juz_start: 30,
    },
    SurahEntry {
        id: 92,
        name: "Al-Layl",
        name_arabic: "الليل",
        translated_name_english: "The Night",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 9,
        bismillah_pre: true,
        verses_count: 21,
        start_page: 595,
        end_page: 596,
        juz_start: 30,
    },
    SurahEntry {
        id: 93,
        name: "Ad-Duhaa",
        name_arabic: "الضحى",
        translated_name_english: "The Morning Hours",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 11,
        bismillah_pre: true,
        verses_count: 11,
        start_page: 596,
        end_page: 596,
        juz_start: 30,
    },
    SurahEntry {
        id: 94,
        name: "Ash-Sharh",
        name_arabic: "الشرح",
        translated_name_english: "The Relief",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 12,
        bismillah_pre: true,
        verses_count: 8,
        start_page: 596,
        end_page: 596,
        juz_start: 30,
    },
    SurahEntry {
        id: 95,
        name: "At-Tin",
        name_arabic: "التين",
        translated_name_english: "The Fig",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 28,
        bismillah_pre: true,
        verses_count: 8,
        start_page: 597,
        end_page: 597,
        juz_start: 30,
    },
    SurahEntry {
        id: 96,
        name: "Al-'Alaq",
        name_arabic: "العلق",
        translated_name_english: "The Clot",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 1,
        bismillah_pre: true,
        verses_count: 19,
        start_page: 597,
        end_page: 597,
        juz_start: 30,
    },
    SurahEntry {
        id: 97,
        name: "Al-Qadr",
        name_arabic: "القدر",
        translated_name_english: "The Power",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 25,
        bismillah_pre: true,
        verses_count: 5,
        start_page: 598,
        end_page: 598,
        juz_start: 30,
    },
    SurahEntry {
        id: 98,
        name: "Al-Bayyinah",
        name_arabic: "البينة",
        translated_name_english: "The Clear Proof",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 100,
        bismillah_pre: true,
        verses_count: 8,
        start_page: 598,
        end_page: 599,
        juz_start: 30,
    },
    SurahEntry {
        id: 99,
        name: "Az-Zalzalah",
        name_arabic: "الزلزلة",
        translated_name_english: "The Earthquake",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 93,
        bismillah_pre: true,
        verses_count: 8,
        start_page: 599,
        end_page: 599,
        juz_start: 30,
    },
    SurahEntry {
        id: 100,
        name: "Al-'Adiyat",
        name_arabic: "العاديات",
        translated_name_english: "The Courser",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 14,
        bismillah_pre: true,
        verses_count: 11,
        start_page: 599,
        end_page: 600,
        juz_start: 30,
    },
    SurahEntry {
        id: 101,
        name: "Al-Qari'ah",
        name_arabic: "القارعة",
        translated_name_english: "The Calamity",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 30,
        bismillah_pre: true,
        verses_count: 11,
        start_page: 600,
        end_page: 600,
        juz_start: 30,
    },
    SurahEntry {
        id: 102,
        name: "At-Takathur",
        name_arabic: "التكاثر",
        translated_name_english: "The Rivalry in world increase",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 16,
        bismillah_pre: true,
        verses_count: 8,
        start_page: 600,
        end_page: 600,
        juz_start: 30,
    },
    SurahEntry {
        id: 103,
        name: "Al-'Asr",
        name_arabic: "العصر",
        translated_name_english: "The Declining Day",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 13,
        bismillah_pre: true,
        verses_count: 3,
        start_page: 601,
        end_page: 601,
        juz_start: 30,
    },
    SurahEntry {
        id: 104,
        name: "Al-Humazah",
        name_arabic: "الهمزة",
        translated_name_english: "The Traducer",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 32,
        bismillah_pre: true,
        verses_count: 9,
        start_page: 601,
        end_page: 601,
        juz_start: 30,
    },
    SurahEntry {
        id: 105,
        name: "Al-Fil",
        name_arabic: "الفيل",
        translated_name_english: "The Elephant",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 19,
        bismillah_pre: true,
        verses_count: 5,
        start_page: 601,
        end_page: 601,
        juz_start: 30,
    },
    SurahEntry {
        id: 106,
        name: "Quraysh",
        name_arabic: "قريش",
        translated_name_english: "Quraysh",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 29,
        bismillah_pre: true,
        verses_count: 4,
        start_page: 602,
        end_page: 602,
        juz_start: 30,
    },
    SurahEntry {
        id: 107,
        name: "Al-Ma'un",
        name_arabic: "الماعون",
        translated_name_english: "The Small kindnesses",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 17,
        bismillah_pre: true,
        verses_count: 7,
        start_page: 602,
        end_page: 602,
        juz_start: 30,
    },
    SurahEntry {
        id: 108,
        name: "Al-Kawthar",
        name_arabic: "الكوثر",
        translated_name_english: "The Abundance",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 15,
        bismillah_pre: true,
        verses_count: 3,
        start_page: 602,
        end_page: 602,
        juz_start: 30,
    },
    SurahEntry {
        id: 109,
        name: "Al-Kafirun",
        name_arabic: "الكافرون",
        translated_name_english: "The Disbelievers",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 18,
        bismillah_pre: true,
        verses_count: 6,
        start_page: 603,
        end_page: 603,
        juz_start: 30,
    },
    SurahEntry {
        id: 110,
        name: "An-Nasr",
        name_arabic: "النصر",
        translated_name_english: "The Divine Support",
        revelation_place: RevelationPlace::Madinah,
        revelation_order: 114,
        bismillah_pre: true,
        verses_count: 3,
        start_page: 603,
        end_page: 603,
        juz_start: 30,
    },
    SurahEntry {
        id: 111,
        name: "Al-Masad",
        name_arabic: "المسد",
        translated_name_english: "The Palm Fiber",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 6,
        bismillah_pre: true,
        verses_count: 5,
        start_page: 603,
        end_page: 603,
        juz_start: 30,
    },
    SurahEntry {
        id: 112,
        name: "Al-Ikhlas",
        name_arabic: "الإخلاص",
        translated_name_english: "The Sincerity",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 22,
        bismillah_pre: true,
        verses_count: 4,
        start_page: 604,
        end_page: 604,
        juz_start: 30,
    },
    SurahEntry {
        id: 113,
        name: "Al-Falaq",
        name_arabic: "الفلق",
        translated_name_english: "The Daybreak",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 20,
        bismillah_pre: true,
        verses_count: 5,
        start_page: 604,
        end_page: 604,
        juz_start: 30,
    },
    SurahEntry {
        id: 114,
        name: "An-Nas",
        name_arabic: "الناس",
        translated_name_english: "Mankind",
        revelation_place: RevelationPlace::Makkah,
        revelation_order: 21,
        bismillah_pre: true,
        verses_count: 6,
        start_page: 604,
        end_page: 604,
        juz_start: 30,
    },
];

/// Lazily materialized 114-surah [`SurahMeta`] catalog (derefs to `[SurahMeta; 114]` / `&[SurahMeta]`).
pub static SURAH_CATALOG: LazyLock<[SurahMeta; 114]> =
    LazyLock::new(|| std::array::from_fn(|i| SURAH_ENTRIES[i].to_surah_meta()));

/// Returns a slice of all 114 [`SurahMeta`] records in canonical order (`1..=114`).
pub fn all_surahs() -> &'static [SurahMeta] {
    &*SURAH_CATALOG
}

/// Returns the [`SurahMeta`] for 1-based surah `number` (`1..=114`) in O(1) time.
pub fn surah(number: u16) -> BayaanResult<&'static SurahMeta> {
    if !(1..=TOTAL_SURAHS).contains(&number) {
        return Err(BayaanError::InvalidSurah { surah: number });
    }
    SURAH_CATALOG
        .get(usize::from(number - 1))
        .ok_or(BayaanError::InvalidSurah { surah: number })
}

/// Returns the zero-allocation [`SurahEntry`] for 1-based surah `number` (`1..=114`) in O(1) time.
pub fn surah_entry(number: u16) -> BayaanResult<&'static SurahEntry> {
    if !(1..=TOTAL_SURAHS).contains(&number) {
        return Err(BayaanError::InvalidSurah { surah: number });
    }
    SURAH_ENTRIES
        .get(usize::from(number - 1))
        .ok_or(BayaanError::InvalidSurah { surah: number })
}

/// Returns the Juz (`1..=30`) in which ayah 1 of `surah_number` begins.
pub fn juz_start_for_surah(surah_number: u16) -> BayaanResult<u8> {
    Ok(surah_entry(surah_number)?.juz_start)
}

/// Returns all surahs that have at least one verse inside `juz` (`1..=30`), in
/// ascending surah order.
///
/// For Juz that fall entirely inside a long surah (e.g. Juz 2 inside Al-Baqarah,
/// Juz 5 inside An-Nisa), that surah is returned so every Juz `1..=30` is non-empty.
pub fn surahs_in_juz(juz: u8) -> BayaanResult<Vec<&'static SurahMeta>> {
    let start_verse = juz_anchor(juz)?.verse;
    let end_surah = if juz < TOTAL_JUZ {
        let next_start = juz_anchor(juz + 1)?.verse;
        if next_start.ayah == 1 {
            next_start.surah.saturating_sub(1)
        } else {
            next_start.surah
        }
    } else {
        TOTAL_SURAHS
    };

    let mut result = Vec::new();
    for id in start_verse.surah..=end_surah {
        result.push(surah(id)?);
    }
    Ok(result)
}

/// Validates `key` and returns the Juz (`1..=30`) containing it.
pub fn juz_for_verse(key: VerseKey) -> BayaanResult<u8> {
    key.validate()?;
    Ok(anchor_index_for_verse(&JUZ_ANCHORS, key))
}

/// Validates `key` and returns the Hizb (`1..=60`) containing it.
pub fn hizb_for_verse(key: VerseKey) -> BayaanResult<u8> {
    key.validate()?;
    Ok(anchor_index_for_verse(&HIZB_ANCHORS, key))
}

/// Validates `key` and returns the Rub' al-Hizb (`1..=240`) containing it.
pub fn rub_for_verse(key: VerseKey) -> BayaanResult<u8> {
    key.validate()?;
    Ok(anchor_index_for_verse(&RUB_ANCHORS, key))
}

/// Returns the verified verse boundaries for `page` under `script` (strictly `1..=604`).
pub fn page_bounds(script: MushafScript, page: u16) -> BayaanResult<PageBounds> {
    script.validate_page(page)?;
    let table: &[(u16, u16, u16, u16)] = &MADANI_PAGE_BOUNDS;
    let max_page = script.total_pages();
    let &(first_surah, first_ayah, last_surah, last_ayah) = table
        .get(usize::from(page - 1))
        .ok_or(BayaanError::InvalidPage { page, max_page })?;

    let first_verse = VerseKey {
        surah: first_surah,
        ayah: first_ayah,
    };
    let last_verse = VerseKey {
        surah: last_surah,
        ayah: last_ayah,
    };
    let juz = anchor_index_for_verse(&JUZ_ANCHORS, first_verse);

    Ok(PageBounds {
        script,
        page,
        total_pages: max_page,
        first_verse,
        last_verse,
        juz,
    })
}

/// Returns the 1-based page number on which `key` first appears in `script`.
pub fn page_for_verse(_script: MushafScript, key: VerseKey) -> BayaanResult<u16> {
    key.validate()?;
    let table: &[(u16, u16, u16, u16)] = &MADANI_PAGE_BOUNDS;

    let idx = table.partition_point(|&(_, _, last_s, last_a)| {
        VerseKey {
            surah: last_s,
            ayah: last_a,
        } < key
    });
    let clamped = idx.min(table.len().saturating_sub(1));
    Ok((clamped as u16) + 1)
}

// ── 3-Way Surah Sorting, 30-Juz Headers & List Builder (`SurahsView`) ───────

/// 3-way Surah sort order matching `origin/develop` `components/SurahsView.tsx`
/// (`'asc' | 'desc' | 'revelation'`).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Default, Serialize, Deserialize)]
pub enum SurahSortMode {
    /// Mushaf order ascending (`1..=114`) with Juz headers in list view.
    #[default]
    Asc,
    /// Mushaf order descending (`114..=1`) with Juz headers in list view.
    Desc,
    /// Chronological revelation order (`revelation_order` ascending; no Juz headers).
    Revelation,
}

impl SurahSortMode {
    /// Returns `true` when list view renders Juz section headers for this sort mode
    /// (`asc` and `desc`, never `revelation`).
    pub const fn shows_juz_headers(self) -> bool {
        matches!(self, Self::Asc | Self::Desc)
    }
}

/// Juz section header grouping surahs along a sort order or for all 30 Juz.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct JuzHeaderSection {
    /// 1-based Juz number (`1..=30`).
    pub juz: u8,
    /// First Madani Mushaf page (`1..=604`) of this Juz (`JUZ_START_PAGES`).
    pub start_page: u16,
    /// English display label (`"Juz 'Amma"` for Juz 30, `"Juz {n}"` for 1..=29).
    pub label_en: String,
    /// Arabic display label (`"جزء عمّ"` for Juz 30, `"الجزء {n}"` for 1..=29).
    pub label_ar: String,
    /// Ordered 1-based surah IDs belonging to this section.
    pub surah_ids: Vec<u16>,
}

/// Row emitted by [`build_surah_list_items`], mirroring `utils/surahListItems.ts`.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum SurahListRow {
    /// Sticky 1-column Juz section header.
    JuzHeader {
        juz: u8,
        start_page: u16,
        label_en: String,
        label_ar: String,
        key: String,
    },
    /// One row of `1..=num_columns` surahs (card or list mode).
    ///
    /// In multi-column list mode (`num_columns > 1` with `juz_headers = true`),
    /// `juz_starts` carries `Some(juz)` for each surah that opens a new Juz and
    /// `None` for sibling surahs in the same Juz; otherwise `juz_starts` is `None`.
    SurahRow {
        surah_ids: Vec<u16>,
        juz_starts: Option<Vec<Option<u8>>>,
        key: String,
    },
}

/// Complete flattened list + sticky header indices returned by [`build_surah_list_items`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct BuiltSurahList {
    pub items: Vec<SurahListRow>,
    pub sticky_indices: Vec<usize>,
}

/// Returns all 30 Juz start pages (`1..=30`) in the 604-page Madani Mushaf.
pub const fn all_juz_start_pages() -> &'static [u16; 30] {
    &JUZ_START_PAGES
}

/// Returns the 1-based starting Madani Mushaf page for `juz` (`1..=30`).
pub fn juz_start_page(juz: u8) -> BayaanResult<u16> {
    if !(1..=TOTAL_JUZ).contains(&juz) {
        return Err(BayaanError::InvalidArgument {
            message: format!("juz out of range: {juz} (expected 1..={TOTAL_JUZ})"),
        });
    }
    JUZ_START_PAGES
        .get(usize::from(juz - 1))
        .copied()
        .ok_or_else(|| BayaanError::InvalidArgument {
            message: format!("juz out of range: {juz}"),
        })
}

/// Returns the canonical display label for `juz` (`1..=30`), matching `data/juzData.ts`:
/// Juz 30 uses `"Juz 'Amma"` (EN) / `"جزء عمّ"` (AR), and Arabic numbers use Arabic-Indic digits.
pub fn juz_display_name(juz: u8, arabic: bool) -> String {
    if juz == 30 {
        if arabic {
            "جزء عمّ".to_owned()
        } else {
            "Juz 'Amma".to_owned()
        }
    } else if arabic {
        let digits: String = juz
            .to_string()
            .bytes()
            .filter_map(|b| char::from_u32(0x0660 + u32::from(b - b'0')))
            .collect();
        format!("الجزء {digits}")
    } else {
        format!("Juz {juz}")
    }
}

/// Returns all 114 static [`SurahEntry`] records ordered by `mode` (`Asc`, `Desc`, `Revelation`).
pub fn sorted_surah_entries(mode: SurahSortMode) -> Vec<&'static SurahEntry> {
    let mut entries: Vec<&'static SurahEntry> = SURAH_ENTRIES.iter().collect();
    match mode {
        SurahSortMode::Asc => {}
        SurahSortMode::Desc => entries.reverse(),
        SurahSortMode::Revelation => {
            entries.sort_by_key(|e| (e.revelation_order, e.id));
        }
    }
    entries
}

/// Returns all 114 surah IDs ordered by `mode` (`Asc`, `Desc`, `Revelation`).
pub fn sorted_surah_ids(mode: SurahSortMode) -> Vec<u16> {
    sorted_surah_entries(mode)
        .into_iter()
        .map(|e| e.id)
        .collect()
}

/// Sorts an arbitrary subset of surah IDs (`1..=114`) according to `mode`:
/// - [`SurahSortMode::Asc`]: ascending by surah number
/// - [`SurahSortMode::Desc`]: descending by surah number
/// - [`SurahSortMode::Revelation`]: ascending by chronological `revelation_order` (tie-broken by `id`)
pub fn sort_surah_ids(surah_ids: &[u16], mode: SurahSortMode) -> Vec<u16> {
    let mut ids = surah_ids.to_vec();
    match mode {
        SurahSortMode::Asc => ids.sort_unstable(),
        SurahSortMode::Desc => ids.sort_unstable_by(|a, b| b.cmp(a)),
        SurahSortMode::Revelation => ids.sort_unstable_by_key(|&id| {
            let rev = id
                .checked_sub(1)
                .and_then(|idx| SURAH_ENTRIES.get(usize::from(idx)))
                .map_or(u16::MAX, |e| e.revelation_order);
            (rev, id)
        }),
    }
    ids
}

/// Groups the 114 surahs into contiguous Juz header sections for `mode`:
/// - `Asc` / `Desc`: 28 distinct Juz header sections matching `SURAH_TO_JUZ` transitions
///   (Juz 2 and Juz 5 begin mid-surah inside Al-Baqarah and An-Nisa respectively).
/// - `Revelation`: returns empty (revelation order does not group by Juz).
pub fn surah_juz_sections(mode: SurahSortMode) -> Vec<JuzHeaderSection> {
    if !mode.shows_juz_headers() {
        return Vec::new();
    }
    let ordered = sorted_surah_entries(mode);
    let mut sections: Vec<JuzHeaderSection> = Vec::with_capacity(28);
    for entry in ordered {
        let juz = entry.juz_start;
        let same_as_prev = sections.last().is_some_and(|s| s.juz == juz);
        if same_as_prev {
            if let Some(last) = sections.last_mut() {
                last.surah_ids.push(entry.id);
            }
        } else {
            let start_page = JUZ_START_PAGES
                .get(usize::from(juz.saturating_sub(1)))
                .copied()
                .unwrap_or(1);
            sections.push(JuzHeaderSection {
                juz,
                start_page,
                label_en: juz_display_name(juz, false),
                label_ar: juz_display_name(juz, true),
                surah_ids: vec![entry.id],
            });
        }
    }
    sections
}

/// Returns all 30 Juz sections (`1..=30`) with exact start pages (`JUZ_START_PAGES`),
/// display labels, and all surahs containing at least one verse in each Juz.
pub fn all_30_juz_sections() -> Vec<JuzHeaderSection> {
    let mut out = Vec::with_capacity(usize::from(TOTAL_JUZ));
    for juz in 1..=TOTAL_JUZ {
        let start_page = JUZ_START_PAGES
            .get(usize::from(juz - 1))
            .copied()
            .unwrap_or(1);
        let surah_ids = surahs_in_juz(juz)
            .map(|list| list.into_iter().map(|s| s.id).collect())
            .unwrap_or_default();
        out.push(JuzHeaderSection {
            juz,
            start_page,
            label_en: juz_display_name(juz, false),
            label_ar: juz_display_name(juz, true),
            surah_ids,
        });
    }
    out
}

/// Builds rows and sticky Juz header indices mirroring `utils/surahListItems.ts`
/// (`buildSurahListItems`) verbatim for both 1-column phone lists and multi-column iPad layouts.
pub fn build_surah_list_items(
    surah_ids: &[u16],
    is_list_view: bool,
    num_columns: usize,
    juz_headers: bool,
) -> BuiltSurahList {
    let cols = num_columns.max(1);
    let key_prefix = if is_list_view { "surah" } else { "card" };
    let mut items = Vec::new();
    let mut sticky_indices = Vec::new();

    let push_rows = |section: &[u16], out: &mut Vec<SurahListRow>| {
        for chunk in section.chunks(cols) {
            let joined = chunk
                .iter()
                .map(u16::to_string)
                .collect::<Vec<_>>()
                .join("-");
            out.push(SurahListRow::SurahRow {
                surah_ids: chunk.to_vec(),
                juz_starts: None,
                key: format!("{key_prefix}-{joined}"),
            });
        }
    };

    if !is_list_view || !juz_headers {
        push_rows(surah_ids, &mut items);
        return BuiltSurahList {
            items,
            sticky_indices,
        };
    }

    if cols > 1 {
        let mut prev_juz: Option<u8> = None;
        let starts: Vec<Option<u8>> = surah_ids
            .iter()
            .map(|&id| {
                let juz = juz_start_for_surah(id).unwrap_or(1);
                let is_start = prev_juz != Some(juz);
                prev_juz = Some(juz);
                if is_start { Some(juz) } else { None }
            })
            .collect();

        for (chunk, start_chunk) in surah_ids.chunks(cols).zip(starts.chunks(cols)) {
            let joined = chunk
                .iter()
                .map(u16::to_string)
                .collect::<Vec<_>>()
                .join("-");
            let juz_starts = if start_chunk.iter().any(Option::is_some) {
                Some(start_chunk.to_vec())
            } else {
                None
            };
            items.push(SurahListRow::SurahRow {
                surah_ids: chunk.to_vec(),
                juz_starts,
                key: format!("{key_prefix}-{joined}"),
            });
        }
        return BuiltSurahList {
            items,
            sticky_indices,
        };
    }

    let mut section: Vec<u16> = Vec::new();
    let mut current_juz: Option<u8> = None;
    for &id in surah_ids {
        let juz = juz_start_for_surah(id).unwrap_or(1);
        if current_juz != Some(juz) {
            push_rows(&section, &mut items);
            section.clear();
            current_juz = Some(juz);
            sticky_indices.push(items.len());
            let start_page = JUZ_START_PAGES
                .get(usize::from(juz.saturating_sub(1)))
                .copied()
                .unwrap_or(1);
            items.push(SurahListRow::JuzHeader {
                juz,
                start_page,
                label_en: juz_display_name(juz, false),
                label_ar: juz_display_name(juz, true),
                key: format!("juz-{juz}"),
            });
        }
        section.push(id);
    }
    push_rows(&section, &mut items);

    BuiltSurahList {
        items,
        sticky_indices,
    }
}
