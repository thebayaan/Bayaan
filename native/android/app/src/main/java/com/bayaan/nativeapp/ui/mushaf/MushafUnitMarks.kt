package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiUnitAnnotationMarks
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.core.toFfiHighlightColorOrNull
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

/**
 * Bookmarks, highlights and notes by the verses of a rewayah other than Hafs. A Hafs verse that the
 * rewayah divides has a mark on one part only when only that part was marked.
 */
@Immutable
data class MushafUnitMarks(
    val rewayah: RewayahId,
    val bookmarkedUnitKeys: Set<String> = emptySet(),
    val notedUnitKeys: Set<String> = emptySet(),
    val highlightByUnitKey: Map<String, VerseHighlight> = emptyMap(),
    val bookmarkedWordIds: Set<Long> = emptySet(),
    val highlightByWordId: Map<Long, VerseHighlight> = emptyMap(),
) {
    operator fun plus(other: MushafUnitMarks) = MushafUnitMarks(
        rewayah = rewayah,
        bookmarkedUnitKeys = bookmarkedUnitKeys + other.bookmarkedUnitKeys,
        notedUnitKeys = notedUnitKeys + other.notedUnitKeys,
        highlightByUnitKey = highlightByUnitKey + other.highlightByUnitKey,
        bookmarkedWordIds = bookmarkedWordIds + other.bookmarkedWordIds,
        highlightByWordId = highlightByWordId + other.highlightByWordId,
    )
}

/** The highlight that colours a verse: of the colour the engine ranks first, and rather one saved in [rewayah]. */
internal fun highlightOf(
    mark: FfiUnitAnnotationMarks,
    highlights: List<VerseHighlight>,
    rewayah: RewayahId,
): VerseHighlight? {
    val rows = highlights.filter { it.anchor in mark.highlightRowKeys && it.colorHex.isNotBlank() }
    val ranked = rows.filter { it.colorHex.toFfiHighlightColorOrNull() == mark.highlightColor }.ifEmpty { rows }
    return ranked.firstOrNull { it.rewayah == rewayah } ?: ranked.firstOrNull()
}

/** The engine's [marks] of one surah on its verses and words. */
internal fun mushafUnitMarks(
    marks: List<FfiUnitAnnotationMarks>,
    units: List<FfiVerseUnit>,
    highlights: List<VerseHighlight>,
    rewayah: RewayahId,
): MushafUnitMarks {
    val unitsByKey = units.associateBy { it.key }
    val bookmarked = HashSet<String>()
    val noted = HashSet<String>()
    val highlighted = HashMap<String, VerseHighlight>()
    val bookmarkedWords = HashSet<Long>()
    val highlightedWords = HashMap<Long, VerseHighlight>()
    for (mark in marks) {
        val unit = unitsByKey[mark.unitKey] ?: continue
        val words = unit.firstWordId.toLong()..unit.lastWordId.toLong()
        if (mark.bookmarkRowKeys.isNotEmpty()) {
            bookmarked += unit.key
            bookmarkedWords += words
        }
        if (mark.noteIds.isNotEmpty()) noted += unit.key
        val highlight = highlightOf(mark, highlights, rewayah) ?: continue
        highlighted[unit.key] = highlight
        for (word in words) highlightedWords[word] = highlight
    }
    return MushafUnitMarks(rewayah, bookmarked, noted, highlighted, bookmarkedWords, highlightedWords)
}

/**
 * Whether a mark stored at [anchor] shows in the Hafs mushaf: one on a part of a verse, `S:A:W`, was made on
 * another rewayah's verse, and Hafs has no verse that is that part (`selectionAnnotations.ts`).
 */
internal fun isShownInHafs(anchor: String): Boolean = anchor.count { it == ':' } == 1

/** Reads the marks of a surah by the verses of a rewayah; null when they cannot be read. */
fun interface MushafUnitMarksSource {
    suspend fun marksOf(rewayah: RewayahId, surah: Int): List<FfiUnitAnnotationMarks>?
}

internal class EngineUnitMarksSource(
    private val ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
    private val engine: () -> BayaanEngine?,
) : MushafUnitMarksSource {
    override suspend fun marksOf(rewayah: RewayahId, surah: Int): List<FfiUnitAnnotationMarks>? =
        withContext(ioDispatcher) {
            runCatching { engine()?.unitAnnotationsForSurah(rewayah.toFfi(), surah.toUShort()) }.getOrNull()
        }
}

/** The rows the mushaf in [rewayah] may show. */
internal fun <T> List<T>.shownIn(rewayah: RewayahId, anchorOf: (T) -> String): List<T> =
    if (rewayah == RewayahId.HAFS) filter { isShownInHafs(anchorOf(it)) } else this
