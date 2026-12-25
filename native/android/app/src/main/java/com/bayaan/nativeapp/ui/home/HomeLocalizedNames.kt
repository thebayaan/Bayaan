package com.bayaan.nativeapp.ui.home

import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.nativeapp.i18n.BayaanStrings
import java.util.Locale

/** Exact mapping from Rust `FfiHomeRewayahCard.slug` / `FfiCatalogRewayahStream.slug` to `content:rewayat.entries.<id>`. */
private val REWAYAH_SLUG_TO_ENTRY_ID: Map<String, String> = mapOf(
    "warsh" to "warsh-an-nafi",
    "warsh-an-nafi" to "warsh-an-nafi",
    "warsh-azraq" to "warsh-an-nafi",
    "warsh-asbahani" to "warsh-an-nafi",
    "qalon" to "qalon-an-nafi",
    "qalun" to "qalon-an-nafi",
    "qalon-an-nafi" to "qalon-an-nafi",
    "qalon-nasheet" to "qalon-an-nafi",
    "al-bazzi" to "albizi-an-ibn-katheer",
    "albizi-an-ibn-katheer" to "albizi-an-ibn-katheer",
    "al-bazzi-qunbul" to "albizi-an-ibn-katheer",
    "qunbul" to "qunbol-an-ibn-katheer",
    "qunbol-an-ibn-katheer" to "qunbol-an-ibn-katheer",
    "al-duri-amr" to "aldori-an-abi-amr",
    "al-duri-abi-amr" to "aldori-an-abi-amr",
    "aldori-an-abi-amr" to "aldori-an-abi-amr",
    "al-susi" to "assosi-an-abi-amr",
    "assosi-an-abi-amr" to "assosi-an-abi-amr",
    "ibn-dhakwan" to "ibn-thakwan-an-ibn-amer",
    "ibn-thakwan-an-ibn-amer" to "ibn-thakwan-an-ibn-amer",
    "hisham" to "hesham-an-ibn-amer",
    "hesham-an-ibn-amer" to "hesham-an-ibn-amer",
    "hafs" to "hafs-an-assem",
    "hafs-an-assem" to "hafs-an-assem",
    "shubah" to "shubah-an-assem",
    "shubah-an-assem" to "shubah-an-assem",
    "khalaf" to "khalaf-an-hamzah",
    "khalaf-an-hamzah" to "khalaf-an-hamzah",
    "khallad" to "khallad-an-hamzah",
    "khallad-an-hamzah" to "khallad-an-hamzah",
    "al-duri-kisai" to "aldorai-an-alkisaai",
    "al-duri-al-kisai" to "aldorai-an-alkisaai",
    "aldorai-an-alkisaai" to "aldorai-an-alkisaai",
    "abu-al-harith" to "abu-al-harith-an-alkisai",
    "abu-al-harith-an-alkisai" to "abu-al-harith-an-alkisai",
    "ibn-jammaz" to "ibn-jammaz-an-abi-jafar",
    "ibn-jammaz-an-abi-jafar" to "ibn-jammaz-an-abi-jafar",
    "ibn-wardan" to "ibn-wardan-an-abi-jafar",
    "ibn-wardan-an-abi-jafar" to "ibn-wardan-an-abi-jafar",
    "ruwais-rawh" to "rowis-rawh-an-yakoob",
    "rowis-rawh-an-yakoob" to "rowis-rawh-an-yakoob",
    "rawh" to "rawh-an-yaqub",
    "rawh-an-yaqub" to "rawh-an-yaqub",
    "ruwais" to "ruwais-an-yaqub",
    "ruwais-an-yaqub" to "ruwais-an-yaqub",
    "idris" to "idris-an-khalaf",
    "idris-an-khalaf" to "idris-an-khalaf",
    "ishaq" to "ishaq-an-khalaf",
    "ishaq-an-khalaf" to "ishaq-an-khalaf",
)

/** Exact mapping from Rust `FfiHomeRewayahCard.teacher` English names to `content:rewayat.people.<key>`. */
private val REWAYAH_TEACHER_TO_KEY: Map<String, String> = mapOf(
    "nafi'" to "nafi",
    "nafi" to "nafi",
    "ibn kathir" to "ibnKathir",
    "ibn katheer" to "ibnKathir",
    "abu amr" to "abuAmr",
    "abi amr" to "abuAmr",
    "ibn amir" to "ibnAmir",
    "ibn amer" to "ibnAmir",
    "asim" to "asim",
    "assem" to "asim",
    "hamzah" to "hamzah",
    "al-kisa'i" to "kisai",
    "al-kisai" to "kisai",
    "alkisaai" to "kisai",
    "abu ja'far" to "abuJafar",
    "abu jafar" to "abuJafar",
    "ya'qub" to "yaqub",
    "yaqub" to "yaqub",
    "yakoob" to "yaqub",
    "khalaf al-bazzar" to "khalafAlBazzar",
    "khalaf" to "khalafAlBazzar",
)

/** Localizes a rewayah display name via Rust `bayaan-i18n` (`content:rewayat.entries.<id>.displayName`). */
internal fun localizedRewayahDisplayName(
    slug: String?,
    fallback: String,
    strings: BayaanStrings,
): String {
    val cleanSlug = slug?.trim()?.lowercase(Locale.ROOT).orEmpty()
    val entryId = REWAYAH_SLUG_TO_ENTRY_ID[cleanSlug]
    if (entryId != null) {
        val localized = strings.get("content:rewayat.entries.$entryId.displayName", fallback = "")
        if (localized.isNotBlank()) return localized
    }
    if (cleanSlug.isNotBlank()) {
        val shortLocalized = strings.get("content:rewayah.short.$cleanSlug", fallback = "")
        if (shortLocalized.isNotBlank()) return shortLocalized
    }
    return fallback
}

/** Localizes a Qira'at teacher name via Rust `bayaan-i18n` (`content:rewayat.people.<key>`). */
internal fun localizedRewayahTeacher(
    teacher: String,
    strings: BayaanStrings,
): String {
    val normalized = teacher.trim().lowercase(Locale.ROOT)
    val key = REWAYAH_TEACHER_TO_KEY[normalized] ?: return teacher
    return strings.get("content:rewayat.people.$key", fallback = teacher)
}

/** Returns Arabic reciter name when the active UI language is RTL and Arabic metadata exists. */
internal fun localizedReciterName(reciter: FfiCatalogReciter, isRtl: Boolean): String =
    if (isRtl && !reciter.nameArabic.isNullOrBlank()) reciter.nameArabic!! else reciter.name
