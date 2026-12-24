//! The canonical registry of the Qira'at rewayat and teachers, and resolution of raw rewayah
//! names to registry entries and (teacher, student) pairs.

use super::*;

/// Canonical metadata for one of the 21 Qira'at rewayat (mirrors `Bayaan/data/rewayat.ts`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CanonicalRewayahInfo {
    pub slug: &'static str,
    /// Kebab-case registry ID from `data/rewayat.ts` (e.g. `"hafs-an-assem"`).
    pub rewayat_id: &'static str,
    /// Canonical `RewayahId` slug from `services/rewayah/RewayahIdentity.ts` (20 canonical slugs;
    /// `None` for the combined `"rowis-rawh-an-yakoob"` field recording).
    pub canonical_rewayah_id: Option<&'static str>,
    pub canonical_api_name: &'static str,
    pub display_name: &'static str,
    pub display_name_ar: &'static str,
    pub description: &'static str,
    pub teacher: &'static str,
    pub student: &'static str,
    pub aliases: &'static [&'static str],
    pub mushaf_rewayah: Option<RewayahId>,
}

/// Canonical order of the 10 Qira'at teachers (`develop-ref/data/rewayat.ts:354-365`).
pub const QIRAAT_TEACHERS: [&str; 10] = [
    "Nafi'",
    "Ibn Kathir",
    "Abu Amr",
    "Ibn Amir",
    "Asim",
    "Hamzah",
    "al-Kisa'i",
    "Abu Ja'far",
    "Ya'qub",
    "Khalaf al-Bazzar",
];

/// Canonical order of the 20 `RewayahId` slugs (`develop-ref/services/rewayah/RewayahIdentity.ts:44-65`).
pub const ALL_CANONICAL_REWAYAH_SLUGS: [&str; 20] = [
    "hafs",
    "shubah",
    "al-bazzi",
    "qunbul",
    "warsh",
    "qalun",
    "al-duri-abi-amr",
    "al-susi",
    "hisham",
    "ibn-dhakwan",
    "khalaf-an-hamzah",
    "khallad",
    "al-duri-al-kisai",
    "abu-al-harith",
    "ibn-jammaz",
    "ibn-wardan",
    "rawh",
    "ruwais",
    "idris",
    "ishaq",
];

/// Complete registry of all 21 Qira'at rewayat ordered by Qira'at teacher (`data/rewayat.ts:37-348`).
pub const CANONICAL_REWAYAT_REGISTRY: [CanonicalRewayahInfo; 21] = [
    CanonicalRewayahInfo {
        slug: "warsh",
        rewayat_id: "warsh-an-nafi",
        canonical_rewayah_id: Some("warsh"),
        canonical_api_name: "Warsh A'n Nafi'",
        display_name: "Warsh",
        display_name_ar: "ورش",
        description: "Narration of Warsh from Imam Nafi'",
        teacher: "Nafi'",
        student: "Warsh",
        aliases: &[
            "Warsh A'n Nafi' Men Tariq Alazraq",
            "Warsh A'n Nafi' Men Tariq Abi Baker Alasbahani",
        ],
        mushaf_rewayah: Some(RewayahId::Warsh),
    },
    CanonicalRewayahInfo {
        slug: "qalon",
        rewayat_id: "qalon-an-nafi",
        canonical_rewayah_id: Some("qalun"),
        canonical_api_name: "Qalon A'n Nafi'",
        display_name: "Qalun",
        display_name_ar: "قالون",
        description: "Narration of Qalun from Imam Nafi'",
        teacher: "Nafi'",
        student: "Qalun",
        aliases: &["Qalon A'n Nafi' Men Tariq Abi Nasheet"],
        mushaf_rewayah: Some(RewayahId::Qalun),
    },
    CanonicalRewayahInfo {
        slug: "al-bazzi",
        rewayat_id: "albizi-an-ibn-katheer",
        canonical_rewayah_id: Some("al-bazzi"),
        canonical_api_name: "Albizi A'n Ibn Katheer",
        display_name: "Al-Bazzi",
        display_name_ar: "البزي",
        description: "Narration of Al-Bazzi from Ibn Kathir",
        teacher: "Ibn Kathir",
        student: "Al-Bazzi",
        aliases: &["Albizi and Qunbol A'n Ibn Katheer"],
        mushaf_rewayah: Some(RewayahId::Bazzi),
    },
    CanonicalRewayahInfo {
        slug: "qunbul",
        rewayat_id: "qunbol-an-ibn-katheer",
        canonical_rewayah_id: Some("qunbul"),
        canonical_api_name: "Qunbol A'n Ibn Katheer",
        display_name: "Qunbul",
        display_name_ar: "قنبل",
        description: "Narration of Qunbul from Ibn Kathir",
        teacher: "Ibn Kathir",
        student: "Qunbul",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Qunbul),
    },
    CanonicalRewayahInfo {
        slug: "al-duri-amr",
        rewayat_id: "aldori-an-abi-amr",
        canonical_rewayah_id: Some("al-duri-abi-amr"),
        canonical_api_name: "Aldori A'n Abi Amr",
        display_name: "Al-Duri (Abu Amr)",
        display_name_ar: "الدوري (أبو عمرو)",
        description: "Narration of Al-Duri from Abu Amr",
        teacher: "Abu Amr",
        student: "Al-Duri",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Duri),
    },
    CanonicalRewayahInfo {
        slug: "al-susi",
        rewayat_id: "assosi-an-abi-amr",
        canonical_rewayah_id: Some("al-susi"),
        canonical_api_name: "Assosi A'n Abi Amr",
        display_name: "Al-Susi",
        display_name_ar: "السوسي",
        description: "Narration of Al-Susi from Abu Amr",
        teacher: "Abu Amr",
        student: "Al-Susi",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Susi),
    },
    CanonicalRewayahInfo {
        slug: "ibn-dhakwan",
        rewayat_id: "ibn-thakwan-an-ibn-amer",
        canonical_rewayah_id: Some("ibn-dhakwan"),
        canonical_api_name: "Ibn Thakwan A'n Ibn Amer",
        display_name: "Ibn Dhakwan",
        display_name_ar: "ابن ذكوان",
        description: "Narration of Ibn Dhakwan from Ibn Amir",
        teacher: "Ibn Amir",
        student: "Ibn Dhakwan",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "hisham",
        rewayat_id: "hesham-an-ibn-amer",
        canonical_rewayah_id: Some("hisham"),
        canonical_api_name: "Hesham A'n Ibn Amer",
        display_name: "Hisham",
        display_name_ar: "هشام",
        description: "Narration of Hisham from Ibn Amir",
        teacher: "Ibn Amir",
        student: "Hisham",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "hafs",
        rewayat_id: "hafs-an-assem",
        canonical_rewayah_id: Some("hafs"),
        canonical_api_name: "Hafs A'n Assem",
        display_name: "Hafs",
        display_name_ar: "حفص",
        description: "Narration of Hafs from Imam Asim",
        teacher: "Asim",
        student: "Hafs",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Hafs),
    },
    CanonicalRewayahInfo {
        slug: "shubah",
        rewayat_id: "shubah-an-assem",
        canonical_rewayah_id: Some("shubah"),
        canonical_api_name: "Shu'bah A'n Assem",
        display_name: "Shu'bah",
        display_name_ar: "شعبة",
        description: "Narration of Shu'bah from Imam Asim",
        teacher: "Asim",
        student: "Shu'bah",
        aliases: &[],
        mushaf_rewayah: Some(RewayahId::Shubah),
    },
    CanonicalRewayahInfo {
        slug: "khalaf",
        rewayat_id: "khalaf-an-hamzah",
        canonical_rewayah_id: Some("khalaf-an-hamzah"),
        canonical_api_name: "Khalaf A'n Hamzah",
        display_name: "Khalaf (Hamzah)",
        display_name_ar: "خلف (حمزة)",
        description: "Narration of Khalaf from Hamzah",
        teacher: "Hamzah",
        student: "Khalaf",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "khallad",
        rewayat_id: "khallad-an-hamzah",
        canonical_rewayah_id: Some("khallad"),
        canonical_api_name: "Khallad A'n Hamzah",
        display_name: "Khallad",
        display_name_ar: "خلاد",
        description: "Narration of Khallad from Hamzah",
        teacher: "Hamzah",
        student: "Khallad",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "al-duri-kisai",
        rewayat_id: "aldorai-an-alkisaai",
        canonical_rewayah_id: Some("al-duri-al-kisai"),
        canonical_api_name: "AlDorai A'n Al-Kisa'ai",
        display_name: "Al-Duri (al-Kisa'i)",
        display_name_ar: "الدوري (الكسائي)",
        description: "Narration of Al-Duri from al-Kisa'i",
        teacher: "al-Kisa'i",
        student: "Al-Duri",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "abu-al-harith",
        rewayat_id: "abu-al-harith-an-alkisai",
        canonical_rewayah_id: Some("abu-al-harith"),
        canonical_api_name: "Abu Al-Harith A'n Al-Kisa'i",
        display_name: "Abu al-Harith",
        display_name_ar: "أبو الحارث",
        description: "Narration of Abu al-Harith from al-Kisa'i",
        teacher: "al-Kisa'i",
        student: "Abu al-Harith",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ibn-jammaz",
        rewayat_id: "ibn-jammaz-an-abi-jafar",
        canonical_rewayah_id: Some("ibn-jammaz"),
        canonical_api_name: "Ibn Jammaz A'n Abi Ja'far",
        display_name: "Ibn Jammaz",
        display_name_ar: "ابن جماز",
        description: "Narration of Ibn Jammaz from Abu Ja'far",
        teacher: "Abu Ja'far",
        student: "Ibn Jammaz",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ibn-wardan",
        rewayat_id: "ibn-wardan-an-abi-jafar",
        canonical_rewayah_id: Some("ibn-wardan"),
        canonical_api_name: "Ibn Wardan A'n Abi Ja'far",
        display_name: "Ibn Wardan",
        display_name_ar: "ابن وردان",
        description: "Narration of Ibn Wardan from Abu Ja'far",
        teacher: "Abu Ja'far",
        student: "Ibn Wardan",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ruwais-rawh",
        rewayat_id: "rowis-rawh-an-yakoob",
        canonical_rewayah_id: None,
        canonical_api_name: "Rowis and Rawh A'n Yakoob Al Hadrami",
        display_name: "Ruwais & Rawh",
        display_name_ar: "رويس وروح",
        description: "Narration of Ruwais and Rawh from Ya'qub al-Hadrami",
        teacher: "Ya'qub",
        student: "Ruwais and Rawh",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "rawh",
        rewayat_id: "rawh-an-yaqub",
        canonical_rewayah_id: Some("rawh"),
        canonical_api_name: "Rawh A'n Ya'qub",
        display_name: "Rawh",
        display_name_ar: "روح",
        description: "Narration of Rawh from Ya'qub al-Hadrami",
        teacher: "Ya'qub",
        student: "Rawh",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ruwais",
        rewayat_id: "ruwais-an-yaqub",
        canonical_rewayah_id: Some("ruwais"),
        canonical_api_name: "Ruwais A'n Ya'qub",
        display_name: "Ruwais",
        display_name_ar: "رويس",
        description: "Narration of Ruwais from Ya'qub al-Hadrami",
        teacher: "Ya'qub",
        student: "Ruwais",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "idris",
        rewayat_id: "idris-an-khalaf",
        canonical_rewayah_id: Some("idris"),
        canonical_api_name: "Idris A'n Khalaf Al-Bazzar",
        display_name: "Idris",
        display_name_ar: "إدريس",
        description: "Narration of Idris from Khalaf al-Bazzar",
        teacher: "Khalaf al-Bazzar",
        student: "Idris",
        aliases: &[],
        mushaf_rewayah: None,
    },
    CanonicalRewayahInfo {
        slug: "ishaq",
        rewayat_id: "ishaq-an-khalaf",
        canonical_rewayah_id: Some("ishaq"),
        canonical_api_name: "Ishaq A'n Khalaf Al-Bazzar",
        display_name: "Ishaq",
        display_name_ar: "إسحاق",
        description: "Narration of Ishaq from Khalaf al-Bazzar",
        teacher: "Khalaf al-Bazzar",
        student: "Ishaq",
        aliases: &[],
        mushaf_rewayah: None,
    },
];

/// Localized metadata for one of the 10 canonical Qira'at teachers (`data/rewayat.ts`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct QiraatTeacherInfo {
    pub key: String,
    pub i18n_person_key: String,
    pub name_en: String,
    pub name_ar: String,
}

/// Resolved `(teacher, student)` Qira'at classification for a DB rewayah name (`BrowseReciters.tsx`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct ResolvedRewayatTeacherStudent {
    pub teacher: String,
    pub student: String,
    pub canonical_slug: Option<String>,
    pub canonical_rewayah_id: Option<String>,
    pub display_name: String,
}

/// Deduplicated rewayah filter chip derived from present catalog reciters (`FilterModal.tsx:69-100`).
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct AvailableRewayatChip {
    pub key: String,
    pub label_en: String,
    pub label_ar: String,
    pub reciter_count: u32,
}

const QIRAAT_PEOPLE_LABELS: [(&str, &str, &str); 30] = [
    ("Nafi'", "nafi", "نافع"),
    ("Ibn Kathir", "ibnKathir", "ابن كثير"),
    ("Abu Amr", "abuAmr", "أبو عمرو"),
    ("Ibn Amir", "ibnAmir", "ابن عامر"),
    ("Asim", "asim", "عاصم"),
    ("Hamzah", "hamzah", "حمزة"),
    ("al-Kisa'i", "kisai", "الكسائي"),
    ("Abu Ja'far", "abuJafar", "أبو جعفر"),
    ("Ya'qub", "yaqub", "يعقوب"),
    ("Khalaf al-Bazzar", "khalafAlBazzar", "خلف البزار"),
    ("Warsh", "warsh", "ورش"),
    ("Qalun", "qalun", "قالون"),
    ("Al-Bazzi", "bazzi", "البزي"),
    ("Qunbul", "qunbul", "قنبل"),
    ("Al-Duri", "duri", "الدوري"),
    ("Al-Susi", "susi", "السوسي"),
    ("Ibn Dhakwan", "ibnDhakwan", "ابن ذكوان"),
    ("Hisham", "hisham", "هشام"),
    ("Hafs", "hafs", "حفص"),
    ("Shu'bah", "shubah", "شعبة"),
    ("Khalaf", "khalaf", "خلف"),
    ("Khallad", "khallad", "خلاد"),
    ("Abu al-Harith", "abuAlHarith", "أبو الحارث"),
    ("Ibn Jammaz", "ibnJammaz", "ابن جماز"),
    ("Ibn Wardan", "ibnWardan", "ابن وردان"),
    ("Ruwais and Rawh", "ruwaisAndRawh", "رويس وروح"),
    ("Rawh", "rawh", "روح"),
    ("Ruwais", "ruwais", "رويس"),
    ("Idris", "idris", "إدريس"),
    ("Ishaq", "ishaq", "إسحاق"),
];

/// Returns all 10 Qira'at teachers in exact canonical order (`QIRAAT_TEACHERS`).
pub fn qiraat_teachers() -> Vec<QiraatTeacherInfo> {
    QIRAAT_TEACHERS
        .iter()
        .map(|&teacher| {
            let (i18n_key, name_ar) = QIRAAT_PEOPLE_LABELS
                .iter()
                .find(|&&(en, _, _)| en == teacher)
                .map_or(("", teacher), |&(_, k, ar)| (k, ar));
            QiraatTeacherInfo {
                key: teacher.to_owned(),
                i18n_person_key: i18n_key.to_owned(),
                name_en: teacher.to_owned(),
                name_ar: name_ar.to_owned(),
            }
        })
        .collect()
}

/// Returns the localized display label for a registry `teacher` or `student` name
/// (`data/rewayat.ts::getRewayatPersonLabel`). Unknown names are returned unchanged.
pub fn qiraat_person_label(name: &str, arabic: bool) -> String {
    if !arabic {
        return name.to_owned();
    }
    QIRAAT_PEOPLE_LABELS
        .iter()
        .find(|&&(en, _, _)| en == name)
        .map_or_else(|| name.to_owned(), |&(_, _, ar)| ar.to_owned())
}

/// Exact DB rewayah name & alias lookup matching `data/rewayat.ts::resolveRewayatName`.
pub fn resolve_rewayat_entry(db_name: &str) -> Option<&'static CanonicalRewayahInfo> {
    let trimmed = db_name.trim();
    if trimmed.is_empty() {
        return None;
    }
    CANONICAL_REWAYAT_REGISTRY.iter().find(|entry| {
        entry.canonical_api_name == trimmed
            || entry.aliases.contains(&trimmed)
            || entry.canonical_api_name.eq_ignore_ascii_case(trimmed)
            || entry
                .aliases
                .iter()
                .any(|alias| alias.eq_ignore_ascii_case(trimmed))
    })
}

/// Resolves a navigation parameter (DB name, alias, slug, `rewayat_id`, `RewayahIdentity` slug,
/// display name, or student name) to its canonical registry entry (used by Home "Explore by Rewayah").
pub fn resolve_rewayat_input(raw_or_slug: &str) -> Option<&'static CanonicalRewayahInfo> {
    let trimmed = raw_or_slug.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(exact) = resolve_rewayat_entry(trimmed) {
        return Some(exact);
    }
    let lower = trimmed.to_ascii_lowercase();
    let legacy_mapped = match lower.as_str() {
        "shouba" => "shubah",
        "bazzi" => "al-bazzi",
        "qumbul" => "qunbul",
        "qaloon" => "qalun",
        "doori" => "al-duri-abi-amr",
        "soosi" => "al-susi",
        "ruways" => "ruwais",
        "ruways-rawh" | "rowis-rawh-an-yakoob" => "ruwais-rawh",
        other => other,
    };
    CANONICAL_REWAYAT_REGISTRY.iter().find(|entry| {
        entry.slug.eq_ignore_ascii_case(legacy_mapped)
            || entry.rewayat_id.eq_ignore_ascii_case(legacy_mapped)
            || entry
                .canonical_rewayah_id
                .is_some_and(|cid| cid.eq_ignore_ascii_case(legacy_mapped))
            || entry.display_name.eq_ignore_ascii_case(trimmed)
            || entry.student.eq_ignore_ascii_case(trimmed)
    })
}

/// Resolves a DB rewayah name to one of the 20 canonical `RewayahId` slugs
/// (`services/rewayah/RewayahIdentity.ts::resolveRewayahFromName`).
/// Returns `None` for combined field recordings (`"Rowis and Rawh A'n Yakoob Al Hadrami"`) or unknowns.
pub fn resolve_rewayah_id_from_name(db_name: &str) -> Option<&'static str> {
    resolve_rewayat_entry(db_name).and_then(|entry| entry.canonical_rewayah_id)
}

/// Resolves `(teacher, student)` for a DB rewayah name matching `BrowseReciters.tsx:78-98`
/// (registry first, falling back to splitting on `"A'n"`).
pub fn resolve_rewayat_teacher_student(db_name: &str) -> Option<ResolvedRewayatTeacherStudent> {
    let trimmed = db_name.trim();
    if trimmed.is_empty() {
        return None;
    }
    if let Some(entry) = resolve_rewayat_entry(trimmed) {
        return Some(ResolvedRewayatTeacherStudent {
            teacher: entry.teacher.to_owned(),
            student: entry.student.to_owned(),
            canonical_slug: Some(entry.slug.to_owned()),
            canonical_rewayah_id: entry.canonical_rewayah_id.map(str::to_owned),
            display_name: entry.display_name.to_owned(),
        });
    }
    let (student_part, teacher_part) = trimmed.split_once("A'n")?;
    let student = student_part.trim();
    let teacher = teacher_part.trim();
    if student.is_empty() || teacher.is_empty() {
        return None;
    }
    Some(ResolvedRewayatTeacherStudent {
        teacher: teacher.to_owned(),
        student: student.to_owned(),
        canonical_slug: None,
        canonical_rewayah_id: None,
        display_name: trimmed.to_owned(),
    })
}
