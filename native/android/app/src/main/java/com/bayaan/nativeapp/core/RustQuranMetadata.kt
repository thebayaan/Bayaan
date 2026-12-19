package com.bayaan.nativeapp.core

import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import java.util.EnumMap

/**
 * Strictly thin, read-only session cache hydrated directly from the live Rust `BayaanEngine`
 * (`bayaan-quran` + `bayaan-i18n`).
 *
 * Contains ZERO hardcoded Surah lists, verse counts, Juz page boundaries, or digit tables in Kotlin:
 * - In production, [BayaanApplication.onCreate] calls [hydrate] during Phase 1 (`< 1 ms` pure static Rust read).
 * - If accessed before [hydrate] (e.g. inside host-JNI JVM unit tests), lazily opens a short-lived
 *   [UniFfiBayaanNativeEngine.inMemory] instance, hydrates from Rust, and closes it cleanly.
 */
object RustQuranMetadata {

    private data class Snapshot(
        val surahs: List<SurahMeta>,
        val surahMap: Map<Int, SurahMeta>,
        val juzStartPagesByScript: Map<MushafScript, List<Int>>,
        val digitZeros: Map<NumberingSystem, Char>,
    )

    @Volatile
    private var cached: Snapshot? = null

    private val lock = Any()

    /**
     * Eagerly hydrates Surah, Juz, and localized digit-zero metadata from the process-wide Rust
     * [engine] during Phase 1 boot so zero throwaway engines are ever opened on the UI thread.
     */
    fun hydrate(engine: BayaanNativeEngine) {
        if (cached != null) return
        synchronized(lock) {
            if (cached != null) return
            cached = buildSnapshot(engine)
        }
    }

    private fun snapshot(): Snapshot {
        cached?.let { return it }
        return synchronized(lock) {
            cached ?: UniFfiBayaanNativeEngine.inMemory().use { tmp ->
                buildSnapshot(tmp).also { cached = it }
            }
        }
    }

    private fun buildSnapshot(engine: BayaanNativeEngine): Snapshot {
        val surahList = engine.getSurahs()
        val madaniPages = (1..30).map { juz -> engine.getPageForJuz(juz, MushafScript.MADANI_1421) }
        val indoPakPages = (1..30).map { juz -> engine.getPageForJuz(juz, MushafScript.INDO_PAK) }
        val byScript = EnumMap<MushafScript, List<Int>>(MushafScript::class.java).apply {
            put(MushafScript.MADANI_1405, madaniPages)
            put(MushafScript.MADANI_1421, madaniPages)
            put(MushafScript.MADANI_1441, madaniPages)
            put(MushafScript.QCF_V1, madaniPages)
            put(MushafScript.QCF_V2, madaniPages)
            put(MushafScript.INDO_PAK, indoPakPages)
        }
        val digitZeros = EnumMap<NumberingSystem, Char>(NumberingSystem::class.java)
        val previousLanguage = engine.currentLanguage()
        try {
            val probes = listOf(
                NumberingSystem.LATN to LanguageCode.EN,
                NumberingSystem.ARAB to LanguageCode.AR,
                NumberingSystem.ARAB_EXT to LanguageCode.FA,
                NumberingSystem.DEVA to LanguageCode.HI,
                NumberingSystem.BENG to LanguageCode.BN,
            )
            for ((system, lang) in probes) {
                engine.setLanguage(lang)
                digitZeros[system] = engine.formatNumber(0L).firstOrNull() ?: '0'
            }
        } finally {
            engine.setLanguage(previousLanguage)
        }
        return Snapshot(
            surahs = surahList,
            surahMap = surahList.associateBy { it.id },
            juzStartPagesByScript = byScript,
            digitZeros = digitZeros,
        )
    }

    val surahs: List<SurahMeta>
        get() = snapshot().surahs

    fun surahById(surahId: Int): SurahMeta? = snapshot().surahMap[surahId]

    fun maxAyahForSurah(surahId: Int): Int? = surahById(surahId)?.versesCount

    val madaniJuzStartPages: List<Int>
        get() = snapshot().juzStartPagesByScript[MushafScript.MADANI_1421].orEmpty()

    fun startPageForJuz(
        juzNumber: Int,
        script: MushafScript = MushafScript.MADANI_1421,
    ): Int {
        val clamped = juzNumber.coerceIn(1, 30)
        val table = snapshot().juzStartPagesByScript[script] ?: madaniJuzStartPages
        return table.getOrNull(clamped - 1) ?: 1
    }

    fun juzForPage(
        pageNumber: Int,
        script: MushafScript = MushafScript.MADANI_1421,
    ): Int {
        val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
        val table = snapshot().juzStartPagesByScript[script] ?: madaniJuzStartPages
        var juz = 1
        for (index in table.indices) {
            if (table[index] <= clamped) {
                juz = index + 1
            } else {
                break
            }
        }
        return juz
    }

    fun digitZero(numbering: NumberingSystem): Char = snapshot().digitZeros[numbering] ?: '0'

    fun formatDigitChar(numbering: NumberingSystem, ch: Char): Char {
        if (numbering == NumberingSystem.LATN || ch !in '0'..'9') return ch
        val offset = digitZero(numbering).code - '0'.code
        return (ch.code + offset).toChar()
    }

    fun formatDigits(numbering: NumberingSystem, value: Int): String =
        formatText(numbering, value.toString())

    fun formatText(numbering: NumberingSystem, raw: String): String {
        if (numbering == NumberingSystem.LATN) return raw
        val offset = digitZero(numbering).code - '0'.code
        return buildString(raw.length) {
            for (ch in raw) {
                append(if (ch in '0'..'9') (ch.code + offset).toChar() else ch)
            }
        }
    }
}
