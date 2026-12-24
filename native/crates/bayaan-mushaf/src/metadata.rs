//! Canonical Quran structural metadata for Mushaf page headers.
//!
//! Provides verified 30-Juz boundaries, 60-Hizb boundaries, and 114-Surah
//! Arabic/English names derived from Bayaan's production catalogs so page
//! headers work identically across 604-page Madani (`1405`/`1421`/`1441`),
//! Digital Khatt IndoPak, and QCF layouts.

use bayaan_models::{MushafLineType, PageLayout, VerseKey};
use bayaan_quran::{
    HIZB_ANCHORS, JUZ_ANCHORS, MADANI_TOTAL_PAGES, QuranAnchor, RUB_ANCHORS, SURAH_ENTRIES,
};
use serde::{Deserialize, Serialize};

/// Canonical start `(surah, ayah)` for each of the 30 Juz (1-based index `i + 1`).
pub const JUZ_STARTS: [(u16, u16); 30] = [
    (1, 1),   // Juz 1
    (2, 142), // Juz 2
    (2, 253), // Juz 3
    (3, 93),  // Juz 4
    (4, 24),  // Juz 5
    (4, 148), // Juz 6
    (5, 82),  // Juz 7
    (6, 111), // Juz 8
    (7, 88),  // Juz 9
    (8, 41),  // Juz 10
    (9, 93),  // Juz 11
    (11, 6),  // Juz 12
    (12, 53), // Juz 13
    (15, 1),  // Juz 14
    (17, 1),  // Juz 15
    (18, 75), // Juz 16
    (21, 1),  // Juz 17
    (23, 1),  // Juz 18
    (25, 21), // Juz 19
    (27, 56), // Juz 20
    (29, 46), // Juz 21
    (33, 31), // Juz 22
    (36, 28), // Juz 23
    (39, 32), // Juz 24
    (41, 47), // Juz 25
    (46, 1),  // Juz 26
    (51, 31), // Juz 27
    (58, 1),  // Juz 28
    (67, 1),  // Juz 29
    (78, 1),  // Juz 30
];

/// Canonical start `(surah, ayah)` for each of the 60 Hizb (1-based index `i + 1`).
pub const HIZB_STARTS: [(u16, u16); 60] = [
    (1, 1),
    (2, 75),
    (2, 142),
    (2, 203),
    (2, 253),
    (3, 15),
    (3, 93),
    (3, 171),
    (4, 24),
    (4, 88),
    (4, 148),
    (5, 27),
    (5, 82),
    (6, 36),
    (6, 111),
    (7, 1),
    (7, 88),
    (7, 171),
    (8, 41),
    (9, 34),
    (9, 93),
    (10, 26),
    (11, 6),
    (11, 84),
    (12, 53),
    (13, 19),
    (15, 1),
    (16, 51),
    (17, 1),
    (17, 99),
    (18, 75),
    (20, 1),
    (21, 1),
    (22, 1),
    (23, 1),
    (24, 21),
    (25, 21),
    (26, 111),
    (27, 56),
    (28, 51),
    (29, 46),
    (31, 22),
    (33, 31),
    (34, 24),
    (36, 28),
    (37, 145),
    (39, 32),
    (40, 41),
    (41, 47),
    (43, 24),
    (46, 1),
    (48, 18),
    (51, 31),
    (55, 1),
    (58, 1),
    (62, 1),
    (67, 1),
    (72, 1),
    (78, 1),
    (87, 1),
];

/// Canonical `(english_transliteration, arabic_name)` for all 114 surahs.
/// Mirrors `data/surahData.json` byte-for-byte.
pub const SURAH_NAMES: [(&str, &str); 114] = [
    ("Al-Fatihah", "الفاتحة"),
    ("Al-Baqarah", "البقرة"),
    ("Ali 'Imran", "آل عمران"),
    ("An-Nisa", "النساء"),
    ("Al-Ma'idah", "المائدة"),
    ("Al-An'am", "الأنعام"),
    ("Al-A'raf", "الأعراف"),
    ("Al-Anfal", "الأنفال"),
    ("At-Tawbah", "التوبة"),
    ("Yunus", "يونس"),
    ("Hud", "هود"),
    ("Yusuf", "يوسف"),
    ("Ar-Ra'd", "الرعد"),
    ("Ibrahim", "ابراهيم"),
    ("Al-Hijr", "الحجر"),
    ("An-Nahl", "النحل"),
    ("Al-Isra", "الإسراء"),
    ("Al-Kahf", "الكهف"),
    ("Maryam", "مريم"),
    ("Taha", "طه"),
    ("Al-Anbya", "الأنبياء"),
    ("Al-Hajj", "الحج"),
    ("Al-Mu'minun", "المؤمنون"),
    ("An-Nur", "النور"),
    ("Al-Furqan", "الفرقان"),
    ("Ash-Shu'ara", "الشعراء"),
    ("An-Naml", "النمل"),
    ("Al-Qasas", "القصص"),
    ("Al-'Ankabut", "العنكبوت"),
    ("Ar-Rum", "الروم"),
    ("Luqman", "لقمان"),
    ("As-Sajdah", "السجدة"),
    ("Al-Ahzab", "الأحزاب"),
    ("Saba", "سبإ"),
    ("Fatir", "فاطر"),
    ("Ya-Sin", "يس"),
    ("As-Saffat", "الصافات"),
    ("Sad", "ص"),
    ("Az-Zumar", "الزمر"),
    ("Ghafir", "غافر"),
    ("Fussilat", "فصلت"),
    ("Ash-Shuraa", "الشورى"),
    ("Az-Zukhruf", "الزخرف"),
    ("Ad-Dukhan", "الدخان"),
    ("Al-Jathiyah", "الجاثية"),
    ("Al-Ahqaf", "الأحقاف"),
    ("Muhammad", "محمد"),
    ("Al-Fath", "الفتح"),
    ("Al-Hujurat", "الحجرات"),
    ("Qaf", "ق"),
    ("Adh-Dhariyat", "الذاريات"),
    ("At-Tur", "الطور"),
    ("An-Najm", "النجم"),
    ("Al-Qamar", "القمر"),
    ("Ar-Rahman", "الرحمن"),
    ("Al-Waqi'ah", "الواقعة"),
    ("Al-Hadid", "الحديد"),
    ("Al-Mujadila", "المجادلة"),
    ("Al-Hashr", "الحشر"),
    ("Al-Mumtahanah", "الممتحنة"),
    ("As-Saf", "الصف"),
    ("Al-Jumu'ah", "الجمعة"),
    ("Al-Munafiqun", "المنافقون"),
    ("At-Taghabun", "التغابن"),
    ("At-Talaq", "الطلاق"),
    ("At-Tahrim", "التحريم"),
    ("Al-Mulk", "الملك"),
    ("Al-Qalam", "القلم"),
    ("Al-Haqqah", "الحاقة"),
    ("Al-Ma'arij", "المعارج"),
    ("Nuh", "نوح"),
    ("Al-Jinn", "الجن"),
    ("Al-Muzzammil", "المزمل"),
    ("Al-Muddaththir", "المدثر"),
    ("Al-Qiyamah", "القيامة"),
    ("Al-Insan", "الانسان"),
    ("Al-Mursalat", "المرسلات"),
    ("An-Naba", "النبإ"),
    ("An-Nazi'at", "النازعات"),
    ("'Abasa", "عبس"),
    ("At-Takwir", "التكوير"),
    ("Al-Infitar", "الإنفطار"),
    ("Al-Mutaffifin", "المطففين"),
    ("Al-Inshiqaq", "الإنشقاق"),
    ("Al-Buruj", "البروج"),
    ("At-Tariq", "الطارق"),
    ("Al-A'la", "الأعلى"),
    ("Al-Ghashiyah", "الغاشية"),
    ("Al-Fajr", "الفجر"),
    ("Al-Balad", "البلد"),
    ("Ash-Shams", "الشمس"),
    ("Al-Layl", "الليل"),
    ("Ad-Duhaa", "الضحى"),
    ("Ash-Sharh", "الشرح"),
    ("At-Tin", "التين"),
    ("Al-'Alaq", "العلق"),
    ("Al-Qadr", "القدر"),
    ("Al-Bayyinah", "البينة"),
    ("Az-Zalzalah", "الزلزلة"),
    ("Al-'Adiyat", "العاديات"),
    ("Al-Qari'ah", "القارعة"),
    ("At-Takathur", "التكاثر"),
    ("Al-'Asr", "العصر"),
    ("Al-Humazah", "الهمزة"),
    ("Al-Fil", "الفيل"),
    ("Quraysh", "قريش"),
    ("Al-Ma'un", "الماعون"),
    ("Al-Kawthar", "الكوثر"),
    ("Al-Kafirun", "الكافرون"),
    ("An-Nasr", "النصر"),
    ("Al-Masad", "المسد"),
    ("Al-Ikhlas", "الإخلاص"),
    ("Al-Falaq", "الفلق"),
    ("An-Nas", "الناس"),
];

/// Returns the Juz number (`1..=30`) containing `verse`.
pub fn juz_for_verse(verse: VerseKey) -> u8 {
    let target = (verse.surah, verse.ayah);
    let idx = JUZ_STARTS.partition_point(|&start| start <= target);
    idx.clamp(1, 30) as u8
}

/// Returns the Hizb number (`1..=60`) containing `verse`.
pub fn hizb_for_verse(verse: VerseKey) -> u8 {
    let target = (verse.surah, verse.ayah);
    let idx = HIZB_STARTS.partition_point(|&start| start <= target);
    idx.clamp(1, 60) as u8
}

/// Returns the last division starting on or before `page`, so a page on which a division starts
/// partway down belongs to that division. Every script shares the 604-page Madani pagination.
fn division_for_page(anchors: &[QuranAnchor], page: u16) -> Option<u8> {
    if !(1..=MADANI_TOTAL_PAGES).contains(&page) {
        return None;
    }
    let started = anchors.partition_point(|anchor| anchor.madani_page <= page);
    anchors
        .get(started.checked_sub(1)?)
        .map(|anchor| anchor.index)
}

/// Returns the Juz (`1..=30`) that `page` (`1..=604`) is labelled with.
pub fn juz_for_page(page: u16) -> Option<u8> {
    division_for_page(&JUZ_ANCHORS, page)
}

/// Returns the Hizb (`1..=60`) that `page` (`1..=604`) is labelled with.
pub fn hizb_for_page(page: u16) -> Option<u8> {
    division_for_page(&HIZB_ANCHORS, page)
}

/// Returns the Rub' al-Hizb (`1..=240`) that `page` (`1..=604`) is labelled with.
pub fn rub_for_page(page: u16) -> Option<u8> {
    division_for_page(&RUB_ANCHORS, page)
}

/// Returns the surah that names `page` (`1..=604`): the last one whose first ayah is on or before
/// it. A title at the foot of a page does not count when its first ayah is on the next page.
pub fn surah_for_page(page: u16) -> Option<u16> {
    if !(1..=MADANI_TOTAL_PAGES).contains(&page) {
        return None;
    }
    let started = SURAH_ENTRIES.partition_point(|entry| entry.start_page <= page);
    u16::try_from(started).ok().filter(|&surah| surah > 0)
}

/// Returns `(english_name, arabic_name)` for a 1-based surah number (`1..=114`).
pub fn surah_names(surah: u16) -> Option<(&'static str, &'static str)> {
    let idx = usize::from(surah.checked_sub(1)?);
    SURAH_NAMES.get(idx).copied()
}

/// Returns the Arabic name (without `"سورة "` prefix) for a surah (`1..=114`).
pub fn surah_name_ar(surah: u16) -> Option<&'static str> {
    surah_names(surah).map(|(_, ar)| ar)
}

/// Returns the transliterated English name for a surah (`1..=114`).
pub fn surah_name_en(surah: u16) -> Option<&'static str> {
    surah_names(surah).map(|(en, _)| en)
}

/// Formats an integer into Eastern Arabic-Indic digits (e.g. `30` -> `"٣٠"`).
pub fn to_arabic_indic_digits(value: u16) -> String {
    value
        .to_string()
        .chars()
        .map(|c| match c {
            '0' => '٠',
            '1' => '١',
            '2' => '٢',
            '3' => '٣',
            '4' => '٤',
            '5' => '٥',
            '6' => '٦',
            '7' => '٧',
            '8' => '٨',
            '9' => '٩',
            other => other,
        })
        .collect()
}

/// Header display metadata derived from a [`PageLayout`].
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct PageHeaderLabels {
    pub page_number: u16,
    pub juz_number: Option<u8>,
    pub hizb_number: Option<u8>,
    pub juz_label_en: Option<String>,
    pub juz_label_ar: Option<String>,
    pub surah_numbers: Vec<u16>,
    pub primary_surah_number: Option<u16>,
    pub primary_surah_name_en: Option<String>,
    pub primary_surah_name_ar: Option<String>,
    /// Surah numbers that have an explicit `SurahName` ornament banner on this page.
    pub surah_header_banners: Vec<u16>,
}

/// Extracts Juz, Hizb, and Surah header labels for native Mushaf page chrome.
pub fn page_header_labels(layout: &PageLayout) -> PageHeaderLabels {
    let mut surah_numbers = Vec::new();
    let mut surah_header_banners = Vec::new();

    for line in &layout.lines {
        if line.line_type == MushafLineType::SurahName
            && let Some(surah) = line.surah_number
        {
            surah_header_banners.push(surah);
            if !surah_numbers.contains(&surah) {
                surah_numbers.push(surah);
            }
        }
        for word in &line.words {
            let surah = word.verse_key.surah;
            if !surah_numbers.contains(&surah) {
                surah_numbers.push(surah);
            }
        }
    }

    let primary_surah_number = surah_for_page(layout.page_number);
    let primary_surah_name_en =
        primary_surah_number.and_then(|s| surah_name_en(s).map(str::to_owned));
    let primary_surah_name_ar =
        primary_surah_number.and_then(|s| surah_name_ar(s).map(str::to_owned));

    let juz_label_en = layout.juz_number.map(|j| format!("Juz {j}"));
    let juz_label_ar = layout
        .juz_number
        .map(|j| format!("الجزء {}", to_arabic_indic_digits(u16::from(j))));

    PageHeaderLabels {
        page_number: layout.page_number,
        juz_number: layout.juz_number,
        hizb_number: layout.hizb_number,
        juz_label_en,
        juz_label_ar,
        surah_numbers,
        primary_surah_number,
        primary_surah_name_en,
        primary_surah_name_ar,
        surah_header_banners,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn juz_and_hizb_boundaries_are_monotonic_and_accurate() {
        for i in 1..JUZ_STARTS.len() {
            assert!(JUZ_STARTS[i] > JUZ_STARTS[i - 1]);
        }
        for i in 1..HIZB_STARTS.len() {
            assert!(HIZB_STARTS[i] > HIZB_STARTS[i - 1]);
        }
        for juz_idx in 0..30 {
            assert_eq!(HIZB_STARTS[juz_idx * 2], JUZ_STARTS[juz_idx]);
        }

        assert_eq!(juz_for_verse(VerseKey { surah: 1, ayah: 1 }), 1);
        assert_eq!(
            juz_for_verse(VerseKey {
                surah: 2,
                ayah: 141
            }),
            1
        );
        assert_eq!(
            juz_for_verse(VerseKey {
                surah: 2,
                ayah: 142
            }),
            2
        );
        assert_eq!(
            juz_for_verse(VerseKey {
                surah: 2,
                ayah: 255
            }),
            3
        );
        assert_eq!(juz_for_verse(VerseKey { surah: 78, ayah: 1 }), 30);
        assert_eq!(
            juz_for_verse(VerseKey {
                surah: 114,
                ayah: 6
            }),
            30
        );

        assert_eq!(hizb_for_verse(VerseKey { surah: 1, ayah: 1 }), 1);
        assert_eq!(hizb_for_verse(VerseKey { surah: 2, ayah: 75 }), 2);
        assert_eq!(
            hizb_for_verse(VerseKey {
                surah: 2,
                ayah: 142
            }),
            3
        );
        assert_eq!(hizb_for_verse(VerseKey { surah: 87, ayah: 1 }), 60);
        assert_eq!(
            hizb_for_verse(VerseKey {
                surah: 114,
                ayah: 6
            }),
            60
        );
    }

    // @ai-start
    #[test]
    fn division_starts_match_the_quran_crate_anchors() {
        let verse = |a: &QuranAnchor| (a.verse.surah, a.verse.ayah);
        assert_eq!(JUZ_STARTS, JUZ_ANCHORS.each_ref().map(verse));
        assert_eq!(HIZB_STARTS, HIZB_ANCHORS.each_ref().map(verse));
        let v = |ayah| VerseKey { surah: 17, ayah };
        assert_eq!(hizb_for_verse(v(98)), 29);
        assert_eq!(hizb_for_verse(v(99)), 30);
    }

    #[test]
    fn a_page_belongs_to_the_last_division_and_surah_that_start_on_it() {
        for (page, juz) in [(61, 3), (62, 4), (121, 7), (201, 11), (502, 26), (604, 30)] {
            assert_eq!(juz_for_page(page), Some(juz), "page {page}");
        }
        for (page, hizb) in [(10, 1), (11, 2), (292, 30), (293, 30), (590, 59), (591, 60)] {
            assert_eq!(hizb_for_page(page), Some(hizb), "page {page}");
        }
        for (page, surah) in [(76, 3), (77, 4), (106, 5), (293, 18), (440, 36), (604, 114)] {
            assert_eq!(surah_for_page(page), Some(surah), "page {page}");
        }
        assert_eq!(rub_for_page(5), Some(2));
        for page in [0, 605] {
            assert_eq!(juz_for_page(page), None);
            assert_eq!(surah_for_page(page), None);
        }
    }
    // @ai-end

    #[test]
    fn surah_names_cover_all_114_surahs() {
        assert_eq!(surah_names(0), None);
        assert_eq!(surah_names(115), None);
        assert_eq!(surah_names(1), Some(("Al-Fatihah", "الفاتحة")));
        assert_eq!(surah_names(2), Some(("Al-Baqarah", "البقرة")));
        assert_eq!(surah_names(114), Some(("An-Nas", "الناس")));
        assert_eq!(to_arabic_indic_digits(30), "٣٠");
        assert_eq!(to_arabic_indic_digits(604), "٦٠٤");
    }
}
