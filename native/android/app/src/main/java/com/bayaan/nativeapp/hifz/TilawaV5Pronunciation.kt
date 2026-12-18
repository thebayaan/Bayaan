package com.bayaan.nativeapp.hifz

/** Device RAM-aware Tilawa v5 tier (`>= 5.5 GB` RAM -> `"full"` 79 MB, else `"lite"` 36 MB). */
enum class TilawaV5Tier(val wireValue: String, val downloadMb: Int) {
    FULL("full", 79),
    LITE("lite", 36);

    companion object {
        const val FULL_TIER_MIN_RAM_BYTES: Long = 5_500_000_000L

        fun resolve(totalMemoryBytes: Long): TilawaV5Tier =
            if (totalMemoryBytes <= 0L || totalMemoryBytes >= FULL_TIER_MIN_RAM_BYTES) FULL else LITE
    }
}

enum class TilawaV5StabilityBadge {
    BETA,
    ALPHA,
}

data class TilawaV5MarkExplanation(
    val label: String,
    val text: String,
    val badge: TilawaV5StabilityBadge,
)

/**
 * Tilawa v5 (`@tilawa/core@2.5.1`) error-class partitioning and plain-language explanations
 * matching React Native `services/recitation/v1/pronunciation.ts` and iOS `TilawaV5Pronunciation.swift`.
 *
 * Pure Kotlin with zero Android/ONNX/Tilawa runtime imports so default Release builds carry zero bloat.
 */
object TilawaV5Pronunciation {
    val memorizationClasses: List<String> = listOf(
        "wrong_word",
        "omitted_word",
        "added_word",
        "skipped_passage",
    )

    /** Tashkeel (Beta): harakat (short/long vowels, vowel length) and shadda. */
    val tashkeelClasses: List<String> = listOf(
        "short_vowel",
        "long_vowel",
        "vowel_length",
        "missing_shadda",
    )

    /** Tajweed (Alpha): madd, ghunna, qalqalah, tafkheem, and all 11 makharij consonant pairs. */
    val tajweedClasses: List<String> = listOf(
        "madd_natural",
        "ghunna",
        "qalqalah",
        "tafkheem",
        "consonant_h_ha",
        "consonant_ain_hamza",
        "consonant_sad_sin",
        "consonant_dad_dal",
        "consonant_ta_ta",
        "consonant_qaf_kaf",
        "consonant_dhal_zay",
        "consonant_tha_sin",
        "consonant_zha_dhal",
        "consonant_kha_ha",
        "consonant_shin_sin",
    )

    private val tashkeelSet: Set<String> = tashkeelClasses.toSet()
    private val tajweedSet: Set<String> = tajweedClasses.toSet()
    val allErrorClasses: Set<String> = (memorizationClasses + tashkeelClasses + tajweedClasses).toSet()

    fun isTashkeelClass(errorClass: String): Boolean = errorClass in tashkeelSet

    fun isTajweedClass(errorClass: String): Boolean = errorClass in tajweedSet

    fun isPronunciationClass(errorClass: String): Boolean =
        errorClass in tashkeelSet || errorClass in tajweedSet

    fun markKindFor(errorClass: String): HifzWordMarkKind = when (errorClass) {
        "wrong_word" -> HifzWordMarkKind.WRONG
        "omitted_word", "skipped_passage" -> HifzWordMarkKind.MISSED
        "added_word" -> HifzWordMarkKind.ADDED
        else -> if (isTashkeelClass(errorClass)) HifzWordMarkKind.TASHKEEL else HifzWordMarkKind.TAJWEED
    }

    /** Builds Tilawa v5's `SessionPolicy.Pronunciation.Only(classes)` list, or `null` when both toggles are off. */
    fun enabledClasses(tashkeel: Boolean, tajweed: Boolean): List<String>? {
        val out = buildList {
            if (tashkeel) addAll(tashkeelClasses)
            if (tajweed) addAll(tajweedClasses)
        }
        return out.ifEmpty { null }
    }

    /**
     * Resolves localized label, plain-language description (including the 2.5.1 internal short-vowel
     * omission rule when `expected.length == observed.length + 1`), and Beta/Alpha badge.
     */
    fun explain(
        errorClass: String?,
        status: HifzWordMarkStatus,
        expected: String? = null,
        observed: String? = null,
        isArabic: Boolean = false,
    ): TilawaV5MarkExplanation? {
        if (status == HifzWordMarkStatus.CORRECTED || errorClass == null || !isPronunciationClass(errorClass)) {
            return null
        }
        val badge = if (isTashkeelClass(errorClass)) TilawaV5StabilityBadge.BETA else TilawaV5StabilityBadge.ALPHA
        val omittedShortVowel = errorClass == "short_vowel" &&
            expected != null &&
            observed != null &&
            expected.length == observed.length + 1

        val (enLabel, arLabel, enText, arText) = when (errorClass) {
            "short_vowel" -> Copy(
                "Vowel (Harakah)",
                "حركة (تشكيل)",
                if (omittedShortVowel) "A short vowel inside this word sounded missing." else "A short vowel sounded different on this word.",
                if (omittedShortVowel) "بدت حركة قصيرة داخل هذه الكلمة محذوفة." else "بدت حركة قصيرة مختلفة في هذه الكلمة.",
            )
            "long_vowel" -> Copy("Long vowel", "حرف مدّ", "A long vowel sounded different on this word.", "بدا حرف المدّ مختلفًا في هذه الكلمة.")
            "vowel_length" -> Copy("Vowel length", "مقدار الحركة", "A short or long vowel length sounded off here.", "بدا مقدار الحركة أو المدّ غير دقيق هنا.")
            "missing_shadda" -> Copy("Shadda", "الشدّة", "A doubled letter (shadda) sounded shortened here.", "بدا الحرف المشدّد مخفّفًا هنا.")
            "madd_natural" -> Copy("Madd", "المدّ", "This stretch (madd) sounded shorter than required.", "بدا المدّ هنا أقصر من مقداره.")
            "tafkheem" -> Copy("Tafkheem", "التفخيم والترقيق", "Check the heaviness or lightness of ر / ل here.", "راجع تفخيم أو ترقيق الراء أو اللام هنا.")
            "ghunna" -> Copy("Ghunna", "الغُنّة", "Hold the nasal sound (ghunna) a little longer here.", "أطل الغُنّة قليلًا في هذا الموضع.")
            "qalqalah" -> Copy("Qalqalah", "القلقلة", "Give the bouncing stop (qalqalah) a clearer release.", "أظهر نبرة القلقلة بوضوح أكبر هنا.")
            "consonant_h_ha" -> Copy("Letter (ح / ه)", "مخرج (ح / ه)", "Check the pronunciation between ح and ه.", "راجع النطق بين حرفَي الحاء والهاء.")
            "consonant_ain_hamza" -> Copy("Letter (ع / ء)", "مخرج (ع / ء)", "Check the pronunciation between ع and ء.", "راجع النطق بين حرفَي العين والهمزة.")
            "consonant_sad_sin" -> Copy("Letter (ص / س)", "مخرج (ص / س)", "Check the pronunciation between ص and س.", "راجع النطق بين حرفَي الصاد والسين.")
            "consonant_dad_dal" -> Copy("Letter (ض / د)", "مخرج (ض / د)", "Check the pronunciation between ض and د.", "راجع النطق بين حرفَي الضاد والدال.")
            "consonant_ta_ta" -> Copy("Letter (ط / ت)", "مخرج (ط / ت)", "Check the pronunciation between ط and ت.", "راجع النطق بين حرفَي الطاء والتاء.")
            "consonant_qaf_kaf" -> Copy("Letter (ق / ك)", "مخرج (ق / ك)", "Check the pronunciation between ق and ك.", "راجع النطق بين حرفَي القاف والكاف.")
            "consonant_dhal_zay" -> Copy("Letter (ذ / ز / د)", "مخرج (ذ / ز / د)", "Check the pronunciation of ذ / ز / د.", "راجع نطق أحرف الذال والزاي والدال.")
            "consonant_tha_sin" -> Copy("Letter (ث / س / ت)", "مخرج (ث / س / ت)", "Check the pronunciation of ث / س / ت.", "راجع نطق أحرف الثاء والسين والتاء.")
            "consonant_zha_dhal" -> Copy("Letter (ظ / ذ / ض)", "مخرج (ظ / ذ / ض)", "Check the pronunciation of ظ / ذ / ض.", "راجع نطق أحرف الظاء والذال والضاد.")
            "consonant_kha_ha" -> Copy("Letter (خ / ح / غ)", "مخرج (خ / ح / غ)", "Check the pronunciation of خ / ح / غ.", "راجع نطق أحرف الخاء والحاء والغين.")
            "consonant_shin_sin" -> Copy("Letter (ش / س)", "مخرج (ش / س)", "Check the pronunciation between ش and س.", "راجع النطق بين حرفَي الشين والسين.")
            else -> Copy("Pronunciation", "النطق", "A pronunciation detail may need review here.", "ربما يحتاج النطق هنا إلى مراجعة.")
        }
        return TilawaV5MarkExplanation(
            label = if (isArabic) arLabel else enLabel,
            text = if (isArabic) arText else enText,
            badge = badge,
        )
    }

    private data class Copy(val enLabel: String, val arLabel: String, val enText: String, val arText: String)
}
