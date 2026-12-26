package com.bayaan.nativeapp.share

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiVerseUnit

/** One word slot of a rewayah's words database (Hafs word id and location, the rewayah's text). */
@Immutable
data class RewayahWordSlot(
    val id: Long,
    val position: Int,
    val text: String,
)

/**
 * One verse of a rewayah in the rewayah's own numbering, holding exactly its own words
 * (`components/share/rewayahVerseSelection.ts` `ReadyVerseSelection`).
 *
 * [hafsKeys] are the Hafs verses the words come from: several for a verse that joins Hafs verses.
 * [holders] names, for each of them, every verse of the rewayah holding its words: more than one
 * when the rewayah divides that Hafs verse.
 */
@Immutable
data class RewayahVerse(
    val surah: Int,
    val ayah: Int,
    /** The verse as the mushaf shows it, ending with its own marker. */
    val text: String,
    val hafsKeys: List<String>,
    /** Hafs location of the first word (`"S:A"` or `"S:A:W"`), which links and stored rows use. */
    val anchorKey: String,
    val holders: Map<String, List<String>> = emptyMap(),
    /** Number of verses of the surah in this rewayah. */
    val surahVerseCount: Int = ayah,
    /** Position of the last word in the last Hafs verse, or null when the verse reaches its end. */
    val lastWordPosition: Int? = null,
) {
    val key: String get() = "$surah:$ayah"

    /** Hafs surah and ayah of the first word. */
    val anchorSurah: Int get() = anchorKey.split(':').getOrNull(0)?.toIntOrNull() ?: surah
    val anchorAyah: Int get() = anchorKey.split(':').getOrNull(1)?.toIntOrNull() ?: ayah

    /** Position of the first word in its Hafs verse, or null when the verse starts on a blank slot. */
    val firstWordPosition: Int?
        get() = (anchorKey.split(':').getOrNull(2)?.toIntOrNull() ?: 1)
            .takeIf { hafsKeys.firstOrNull() == "$anchorSurah:$anchorAyah" }

    /** The Hafs verse this verse is exactly, or null when it joins or divides Hafs verses. */
    val wholeHafsKey: String?
        get() = hafsKeys.singleOrNull()?.takeIf { holders[it].orEmpty().size <= 1 }
}

/** A Hafs verse whose translation a selection shows, with the note RN adds when only part of it is selected. */
@Immutable
data class HafsVersePart(
    val hafsKey: String,
    /** Every verse of the rewayah sharing the Hafs verse, when not all of them are selected. */
    val dividedBetween: List<String> = emptyList(),
)

object RewayahVerseText {
    private const val END_OF_AYAH = '\u06DD'
    private val MARKER = Regex("$END_OF_AYAH\\s*([\u0660-\u0669\u06F0-\u06F9]+)")
    private val TRAILING_MARKER = Regex("\\s*$END_OF_AYAH[\u0660-\u0669\u06F0-\u06F9]+$")

    /**
     * The verses of a rewayah a selection names, in reading order:
     * - [unitKeys]: exactly those verses, in the rewayah's numbering;
     * - otherwise every verse holding words of [hafsKeys].
     *
     * Empty when a verse does not exist, the verses are not consecutive, or no verse holds the
     * Hafs words (the unnumbered Fatiha basmala of the Madani and Basri counts).
     */
    fun selectUnits(
        unitsBySurah: Map<Int, List<FfiVerseUnit>>,
        unitKeys: List<String>,
        hafsKeys: List<String>,
    ): List<FfiVerseUnit> {
        val all = unitsBySurah.toSortedMap().values.flatten()
        if (unitKeys.isNotEmpty()) {
            val byKey = all.associateBy { it.key }
            val picked = unitKeys.map { byKey[it] ?: return emptyList() }
            return if (picked.zipWithNext().all { (a, b) -> follows(a, b, unitsBySurah) }) picked else emptyList()
        }
        val wanted = hafsKeys.toSet()
        val picked = all.filter { unit -> unit.hafsKeys.any { it in wanted } }
        return if (picked.zipWithNext().all { (a, b) -> follows(a, b, unitsBySurah) }) picked else emptyList()
    }

    private fun follows(
        previous: FfiVerseUnit,
        next: FfiVerseUnit,
        unitsBySurah: Map<Int, List<FfiVerseUnit>>,
    ): Boolean = if (previous.surah == next.surah) {
        next.ayah.toInt() == previous.ayah.toInt() + 1
    } else {
        next.surah.toInt() == previous.surah.toInt() + 1 &&
            next.ayah.toInt() == 1 &&
            unitsBySurah[previous.surah.toInt()]?.lastOrNull()?.key == previous.key
    }

    /** [unit] with its text, read from [slotsOf] the Hafs verses it covers. */
    fun toVerse(
        unit: FfiVerseUnit,
        surahUnits: List<FfiVerseUnit>,
        slotsOf: (hafsKey: String) -> List<RewayahWordSlot>,
    ): RewayahVerse {
        val span = unit.firstWordId.toLong()..unit.lastWordId.toLong()
        val lastSlots = unit.hafsKeys.lastOrNull()?.let(slotsOf).orEmpty()
        return RewayahVerse(
            surah = unit.surah.toInt(),
            ayah = unit.ayah.toInt(),
            text = unit.hafsKeys
                .flatMap(slotsOf)
                .filter { it.id in span && it.text.isNotBlank() }
                .joinToString(" ") { it.text },
            hafsKeys = unit.hafsKeys,
            anchorKey = unit.anchorKey,
            holders = unit.hafsKeys.associateWith { key ->
                surahUnits.filter { key in it.hafsKeys }.map { it.key }
            },
            surahVerseCount = surahUnits.size,
            lastWordPosition = lastSlots.filter { it.id in span }.maxOfOrNull { it.position }
                ?.takeIf { last -> lastSlots.any { it.position > last } },
        )
    }

    /** Verse numbers written in [text] as verse end markers. */
    fun markedAyahs(text: String): Set<Int> = MARKER.findAll(text)
        .mapNotNull { match ->
            match.groupValues[1].map { Character.digit(it, 10) }.joinToString("").toIntOrNull()
        }
        .toSet()

    /**
     * Joins verse texts for copy and share (`rewayahVerseText.ts` `joinVerseTexts`): a new line
     * after a verse that ends with its number, otherwise a space.
     */
    fun joinVerseTexts(texts: List<String>): String = buildString {
        for (raw in texts) {
            val text = raw.trim()
            if (text.isEmpty()) continue
            if (isNotEmpty()) append(if (last() in '\u0660'..'\u0669') '\n' else ' ')
            append(text)
        }
    }

    /**
     * Words [from]..[to] (Hafs positions) of a verse. Hafs keeps the slots as they are; another
     * rewayah skips blank slots and drops its own verse markers, which would mix two numberings
     * (`components/sheets/similarVersePhrase.ts`).
     */
    fun phraseText(slots: List<RewayahWordSlot>, from: Int, to: Int, isHafs: Boolean): String = slots
        .filter { it.position in from..to }
        .sortedBy { it.position }
        .map { if (isHafs) it.text else it.text.replace(TRAILING_MARKER, "") }
        .filter { it.isNotBlank() }
        .joinToString(" ")

    /** `"2:253"`, `"2:253–254"` or `"2:285 – 3:1"`. */
    fun rangeLabel(verses: List<RewayahVerse>): String {
        val first = verses.firstOrNull() ?: return ""
        val last = verses.last()
        return when {
            first.key == last.key -> first.key
            first.surah == last.surah -> "${first.key}\u2013${last.ayah}"
            else -> "${first.key} \u2013 ${last.key}"
        }
    }

    /**
     * The Hafs verses whose translations [verses] show, each once: whole, even when the selection
     * holds only part of it (`selectionTranslationParts`).
     */
    fun hafsParts(verses: List<RewayahVerse>): List<HafsVersePart> {
        val selected = verses.map { it.key }.toSet()
        return verses
            .flatMap { verse -> verse.hafsKeys.map { it to verse.holders[it].orEmpty() } }
            .distinctBy { it.first }
            .map { (hafsKey, holders) ->
                HafsVersePart(
                    hafsKey = hafsKey,
                    dividedBetween = if (holders.any { it !in selected }) holders else emptyList(),
                )
            }
    }

    /** RN's note under a Hafs translation or tafsir that the rewayah divides, or null. */
    fun dividedVerseNote(part: HafsVersePart, rewayahLabel: String, subject: String = "Translation"): String? {
        val keys = part.dividedBetween
        if (keys.isEmpty()) return null
        val list = if (keys.size <= 2) {
            keys.joinToString(" and ")
        } else {
            "${keys.dropLast(1).joinToString(", ")} and ${keys.last()}"
        }
        return "$subject of all of Hafs ${part.hafsKey}, which $rewayahLabel divides between verses $list."
    }
}
