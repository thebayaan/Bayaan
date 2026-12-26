package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.nativeapp.core.model.SearchJumpTarget
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import java.text.Normalizer

/** A place the typed query names, listed above the results of the text search. */
internal sealed interface MushafSearchCommand {
    data class OpenSurah(val surah: SurahMeta) : MushafSearchCommand
    data class OpenJuz(val juz: Int, val page: Int) : MushafSearchCommand
    data class OpenPage(val page: Int) : MushafSearchCommand
    data class OpenVerse(val target: MushafVerseTarget) : MushafSearchCommand
}

private val ARABIC_MARKS =
    Regex("[\\u034f\\u0610-\\u061a\\u064b-\\u065f\\u0670\\u06d6-\\u06ed\\u08d3-\\u08ff\\u0640]")
private val BIDI_MARKS = Regex("[\\u200e\\u200f\\u202a-\\u202e\\u2066-\\u2069]")
private val ALEF_FORMS = Regex("[أإآٱ]")
private val YEH_FORMS = Regex("[ىیےې]")
private val HEH_FORMS = Regex("[ةہھەۀۂۃ]")
private val SPACES = Regex("\\s+")

/** RN `normalizeSearchText`: ASCII digits, no marks, one form of each Arabic letter. */
internal fun normalizeMushafQuery(text: String): String {
    val digits = Normalizer.normalize(text, Normalizer.Form.NFKC).map { char ->
        when (char) {
            in '٠'..'٩' -> '0' + (char - '٠')
            in '۰'..'۹' -> '0' + (char - '۰')
            else -> char
        }
    }.joinToString("")
    return digits.replace(ARABIC_MARKS, "")
        .replace(BIDI_MARKS, "")
        .replace(ALEF_FORMS, "ا")
        .replace(YEH_FORMS, "ي")
        .replace('ک', 'ك')
        .replace(HEH_FORMS, "ه")
        .lowercase()
        .trim()
        .replace(SPACES, " ")
}

private val PAGE_QUERY = Regex("^(?:page|pg|صفحه|ص)\\s*(\\d{1,4})$")
private val JUZ_QUERY = Regex("^(?:juz|jz|j|الجزء|جزء|ج)\\s*(\\d{1,3})$")
private val VERSE_QUERY = Regex("^(\\d{1,3})\\s*[:/]\\s*(\\d{1,3})$")
private val NUMBER_QUERY = Regex("^\\d{1,4}$")
private val ALL_JUZ_QUERIES = setOf("juz", "jz", "جزء", "الاجزاء")
private val NAMED_JUZ = mapOf(
    "amma" to 30, "juz amma" to 30, "عم" to 30, "جزء عم" to 30,
    "tabarak" to 29, "juz tabarak" to 29, "تبارك" to 29, "جزء تبارك" to 29,
)

/**
 * The places [query] names (RN `parseSearchQuery`): a page, a juz, all of them, a verse, every reading of
 * a bare number, or the surahs whose name it is, best match first.
 *
 * [typedVerse] resolves a verse in the numbering on screen and [hafsVerse] a verse known by its Hafs
 * number. [parseJump] is Rust's parser, for the forms RN does not know ("baqarah 255", "hizb 5").
 */
internal suspend fun mushafSearchCommands(
    query: String,
    surahs: List<SurahMeta>,
    juzStartPages: Map<Int, Int>,
    rankSurahs: suspend (String) -> List<SurahMeta>,
    parseJump: suspend (String) -> SearchJumpTarget?,
    typedVerse: suspend (surah: SurahMeta, ayah: Int) -> MushafVerseTarget?,
    hafsVerse: suspend (surah: SurahMeta, ayah: Int) -> MushafVerseTarget?,
): List<MushafSearchCommand> {
    val normalized = normalizeMushafQuery(query)
    if (normalized.isEmpty()) return emptyList()

    fun page(number: Int) = listOfNotNull(
        MushafSearchCommand.OpenPage(number).takeIf { number in 1..TOTAL_MUSHAF_PAGES },
    )
    fun juz(number: Int) = listOfNotNull(
        juzStartPages[number]?.let { MushafSearchCommand.OpenJuz(number, it) },
    )

    PAGE_QUERY.find(normalized)?.let { return page(it.groupValues[1].toInt()) }
    if (normalized in ALL_JUZ_QUERIES) return (1..30).flatMap(::juz)
    JUZ_QUERY.find(normalized)?.let { return juz(it.groupValues[1].toInt()) }
    VERSE_QUERY.find(normalized)?.let { match ->
        val surah = surahs.firstOrNull { it.id == match.groupValues[1].toInt() } ?: return emptyList()
        return listOfNotNull(
            typedVerse(surah, match.groupValues[2].toInt())?.let { MushafSearchCommand.OpenVerse(it) },
        )
    }
    if (NUMBER_QUERY.matches(normalized)) {
        val number = normalized.toInt()
        return buildList {
            surahs.firstOrNull { it.id == number }?.let { add(MushafSearchCommand.OpenSurah(it)) }
            addAll(juz(number))
            addAll(page(number))
        }
    }

    val commands = LinkedHashSet<MushafSearchCommand>()
    NAMED_JUZ[normalized]?.let { commands += juz(it) }
    when (val jump = parseJump(normalized)) {
        is SearchJumpTarget.Page -> commands += page(jump.pageNumber)
        is SearchJumpTarget.Juz -> commands += juz(jump.juzNumber)
        is SearchJumpTarget.Surah ->
            surahs.firstOrNull { it.id == jump.surah.id }?.let { commands += MushafSearchCommand.OpenSurah(it) }
        is SearchJumpTarget.Verse -> {
            // "baqarah 255" is a typed number; "ayat al-kursi" is one verse, whatever its number here.
            val isTyped = normalized.any(Char::isDigit)
            surahs.firstOrNull { it.id == jump.verseKey.surah }
                ?.let { if (isTyped) typedVerse(it, jump.rewayahVerse.ayah) else hafsVerse(it, jump.verseKey.ayah) }
                ?.let { commands += MushafSearchCommand.OpenVerse(it) }
        }
        null -> Unit
    }
    rankSurahs(normalized).forEach { commands += MushafSearchCommand.OpenSurah(it) }
    return commands.toList()
}

/** The surah a page belongs to, for its label. */
internal fun surahOfPage(page: Int, surahs: List<SurahMeta>): SurahMeta? =
    surahs.filter { it.startPage <= page }.maxByOrNull { it.id }
