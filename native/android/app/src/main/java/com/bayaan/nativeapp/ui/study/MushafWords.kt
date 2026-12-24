package com.bayaan.nativeapp.ui.study

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.core.ffi.FfiReadingWord
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WbwWord
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import kotlinx.coroutines.CancellationException

/**
 * Pairs the mushaf's own words with the word-by-word data (`services/wbw/wordAlignment.ts`).
 *
 * The word-by-word database spells the Arabic for another font (open tanween as tanween and U+06ED, a
 * space before pause marks), so a grid draws the mushaf's words and takes only the gloss from it.
 */

/**
 * The mushaf's Hafs words of [verseKeys] in slot order, the end marker included. A verse that cannot
 * be read is absent. No Hafs verse crosses a page, so one page holds each verse whole.
 */
internal suspend fun BayaanRepository.loadHafsWords(
    verseKeys: Collection<VerseKey>,
    darkMode: Boolean = false,
    tajweedEnabled: Boolean = false,
): Map<VerseKey, List<FfiReadingWord>> {
    val wanted = verseKeys.toSet()
    val words = LinkedHashMap<VerseKey, List<FfiReadingWord>>()
    for (page in wanted.map { getPageForVerse(it, MushafScript.MADANI_1421) }.distinct()) {
        val projection = getVerseByVersePage(
            script = MushafScript.MADANI_1421,
            rewayah = RewayahId.HAFS,
            pageNumber = page,
            darkMode = darkMode,
            tajweedEnabled = tajweedEnabled,
            numbering = NumberingSystem.ARAB,
        ) ?: continue
        for (entry in projection.entries) {
            val verse = (entry as? FfiReadingEntry.Verse)?.verse ?: continue
            val key = verse.verseKey.toAppModel()
            if (key in wanted) words[key] = verse.words
        }
    }
    return words
}

private fun WbwWord.slotsIn(hafsWords: Map<VerseKey, List<FfiReadingWord>>): List<FfiReadingWord> =
    hafsWords[verseKey].orEmpty().filter { !it.isAyahEnd && it.qulPosition.toInt() == position }

/** Gives each word its mushaf text: both slots of بَعْدَ مَا (2:181, 8:6, 13:37) are one word here. */
internal fun withMushafText(
    words: List<WbwWord>,
    hafsWords: Map<VerseKey, List<FfiReadingWord>>,
): List<WbwWord> = words.map { word ->
    val slots = word.slotsIn(hafsWords)
    if (slots.isEmpty()) word else word.copy(textUthmani = slots.joinToString(" ") { it.text })
}

/** Tajweed of each word by position, in the text [withMushafText] gives it. */
internal fun mushafTajweed(
    words: List<WbwWord>,
    hafsWords: Map<VerseKey, List<FfiReadingWord>>,
): Map<Int, List<TajweedColorSpan>> = words.associate { word ->
    word.position to joinTajweedSpans(
        word.slotsIn(hafsWords).map { slot ->
            slot.text to slot.tajweedSpans.map {
                TajweedColorSpan(it.ruleId.toInt(), it.colorArgb.toInt(), it.startChar.toInt(), it.endChar.toInt())
            }
        },
    )
}

/** A mushaf word and its gloss; null when the word-by-word data has none. */
internal data class GlossedWord(
    val word: FfiReadingWord,
    val gloss: WbwWord?,
)

/** Every word of [words] once, in order, with the gloss of its own Hafs verse and position. */
internal fun pairWithGlosses(words: List<FfiReadingWord>, glosses: List<WbwWord>): List<GlossedWord> {
    val byPosition = glosses.associateBy { it.verseKey to it.position }
    return words.filter { !it.isAyahEnd }.map { word ->
        GlossedWord(word, byPosition[word.verseKey.toAppModel() to word.qulPosition.toInt()])
    }
}

/** The words of one Hafs verse that a row of another rewayah covers. */
internal data class HafsPart(
    val verseKey: VerseKey,
    val words: List<FfiReadingWord>,
    val isWholeVerse: Boolean,
)

/**
 * The Hafs words a row of another rewayah covers, one part per Hafs verse. The row's own words give
 * the range: a slot that is blank in the rewayah (مَا in 15:7) has no word in the row but belongs to it.
 * Null when a Hafs verse is missing from [hafsWords].
 */
internal fun hafsPartsOf(
    rowWords: List<FfiReadingWord>,
    hafsWords: Map<VerseKey, List<FfiReadingWord>>,
): List<HafsPart>? {
    val slots = rowWords.groupBy({ it.verseKey.toAppModel() }, { it.dkPosition.toInt() }).toList()
    return slots.mapIndexed { index, (verseKey, positions) ->
        val verse = hafsWords[verseKey] ?: return null
        val first = if (index == 0) positions.min() else 1
        val last = if (index == slots.lastIndex) positions.max() else Int.MAX_VALUE
        val covered = verse.filter { it.dkPosition.toInt() in first..last }
        HafsPart(verseKey, covered, isWholeVerse = covered.size == verse.size)
    }
}

/** Word-by-word words of one verse in the mushaf's text, with that text's [tajweed]. */
@Immutable
internal data class MushafWords(
    val source: List<WbwWord>,
    val words: List<WbwWord>,
    /** Null when the mushaf could not be read: the words keep the text they came with. */
    val tajweed: Map<Int, List<TajweedColorSpan>>?,
) {
    val isLoading: Boolean get() = words.isEmpty() && source.isNotEmpty()
}

/** [words] with the mushaf's Hafs text; none until it is loaded. */
@Composable
internal fun rememberMushafWords(words: List<WbwWord>, isDark: Boolean, tajweedEnabled: Boolean): MushafWords {
    val repository = LocalBayaanRepository.current
    if (repository == null || words.isEmpty()) {
        return remember(words) { MushafWords(words, words, tajweed = null) }
    }
    val resolved by produceState<MushafWords?>(null, repository, words, isDark, tajweedEnabled) {
        val hafsWords = try {
            repository.loadHafsWords(words.map { it.verseKey }, isDark, tajweedEnabled)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            emptyMap()
        }
        value = MushafWords(
            source = words,
            words = withMushafText(words, hafsWords),
            tajweed = if (hafsWords.isEmpty()) null else mushafTajweed(words, hafsWords),
        )
    }
    return resolved?.takeIf { it.source == words } ?: MushafWords(words, emptyList(), tajweed = null)
}
