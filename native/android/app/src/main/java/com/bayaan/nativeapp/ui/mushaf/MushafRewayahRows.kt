package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.core.ffi.FfiRewayahSilahSpan
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.model.MushafLine
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.share.HafsVersePart
import com.bayaan.nativeapp.share.RewayahVerseText

/** One Hafs verse a list row holds words of (`verseUnitRows.ts` `VerseRowPart`). */
internal data class HafsRowPart(
    val hafsKey: VerseKey,
    /** The first row holding the verse shows its translation; the others only [note]. */
    val showsTranslation: Boolean,
    val note: String?,
)

/** The Hafs verses of the row [unitKey], whose translations it shows or shares with other rows. */
internal fun hafsRowParts(
    unitKey: String?,
    hafsKeys: List<String>,
    surahUnits: List<FfiVerseUnit>,
    rewayahLabel: String,
): List<HafsRowPart> = hafsKeys.mapNotNull { key ->
    val hafsKey = hafsKeyOrNull(key) ?: return@mapNotNull null
    val holders = surahUnits.filter { key in it.hafsKeys }.map { it.key }
    HafsRowPart(
        hafsKey = hafsKey,
        showsTranslation = unitKey == null || holders.isEmpty() || holders.first() == unitKey,
        note = if (holders.size > 1) {
            RewayahVerseText.dividedVerseNote(HafsVersePart(key, holders), rewayahLabel)
        } else {
            null
        },
    )
}

/**
 * Hafs verses that a rewayah joins into one verse, by each of them: a mark on one of them covers the
 * whole verse. Verses that stand alone are left out.
 */
internal fun joinedHafsVerses(units: List<FfiVerseUnit>): Map<VerseKey, Set<VerseKey>> {
    val joined = HashMap<VerseKey, Set<VerseKey>>()
    for (unit in units) {
        val keys = unit.hafsKeys.mapNotNullTo(LinkedHashSet()) { hafsKeyOrNull(it) }
        if (keys.size < 2) continue
        for (key in keys) joined[key] = joined[key].orEmpty() + keys
    }
    return joined
}

/** `VerseKey.parse` without its call into Rust, for the engine's own keys. */
private fun hafsKeyOrNull(key: String): VerseKey? {
    val parts = key.split(':')
    return VerseKey.ofOrNull(parts.getOrNull(0)?.toIntOrNull() ?: 0, parts.getOrNull(1)?.toIntOrNull() ?: 0)
}

internal fun Set<VerseKey>.expandedBy(joined: Map<VerseKey, Set<VerseKey>>): Set<VerseKey> =
    if (joined.isEmpty() || isEmpty()) this else flatMapTo(LinkedHashSet()) { joined[it] ?: setOf(it) }

internal fun <T> Map<VerseKey, T>.expandedBy(joined: Map<VerseKey, Set<VerseKey>>): Map<VerseKey, T> {
    if (joined.isEmpty() || isEmpty()) return this
    val expanded = HashMap<VerseKey, T>()
    for ((key, value) in this) {
        for (other in joined[key].orEmpty()) if (other !in this) expanded.putIfAbsent(other, value)
    }
    return if (expanded.isEmpty()) this else this + expanded
}

/**
 * Silah marks as character ranges inside each word: the engine counts them along the page line, where
 * one space separates the words.
 */
internal fun silahRangesByWord(lines: List<MushafLine>, spans: List<FfiRewayahSilahSpan>): Map<Long, List<IntRange>> {
    if (spans.isEmpty()) return emptyMap()
    val wordStarts = HashMap<Long, Pair<Int, String>>()
    for (line in lines) {
        var cursor = 0
        for (word in line.words) {
            wordStarts[word.id] = cursor to word.text
            cursor += word.text.codePointCount(0, word.text.length) + 1
        }
    }
    return spans.groupBy { it.wordId.toLong() }.mapNotNull { (wordId, wordSpans) ->
        val (start, text) = wordStarts[wordId] ?: return@mapNotNull null
        val length = text.codePointCount(0, text.length)
        val ranges = wordSpans.mapNotNull { span ->
            val from = (span.startChar.toInt() - start).coerceIn(0, length)
            val to = (span.endChar.toInt() - start).coerceIn(from, length)
            if (to == from) null else text.offsetByCodePoints(0, from) until text.offsetByCodePoints(0, to)
        }
        if (ranges.isEmpty()) null else wordId to ranges
    }.toMap()
}
