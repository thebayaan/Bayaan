package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel

/**
 * Brings the verse being recited back into view in the vertical scroll of pages (`useMushafAutoPageTurn` with
 * `navigateToVerse`). Only within the page being read: the view model turns to another page itself.
 */
@Composable
internal fun FollowRecitedVerse(listState: LazyListState, uiState: MushafUiState) {
    val verse = uiState.activePlayingVerse.takeIf { uiState.isAudioPlaying && uiState.autoPageTurnEnabled }
    LaunchedEffect(verse) {
        if (verse == null || listState.isScrollInProgress) return@LaunchedEffect
        val page = uiState.currentPage
        val lines = uiState.pageDataMap[page]?.linesOf(verse) ?: return@LaunchedEffect
        val layout = listState.layoutInfo
        val item = layout.visibleItemsInfo.firstOrNull { it.index == page - 1 } ?: return@LaunchedEffect
        val distance = scrollToRecitedLines(
            pageTop = item.offset,
            pageHeight = item.size,
            viewHeight = layout.viewportEndOffset - layout.afterContentPadding,
            lines = lines,
            lineCount = mushafLineCount(page),
        )
        if (distance != 0) listState.animateScrollBy(distance.toFloat())
    }
}

/** The lines of [verse] from 0; the whole page where only its verses are known; null when it is not there. */
private fun MushafPageRenderData.linesOf(verse: VerseKey): IntRange? {
    val shaped = shapedPage
        ?: return (0 until mushafLineCount(pageNumber)).takeIf {
            decorations?.ayahMedallions.orEmpty().any { it.verseKey.toAppModel() == verse }
        }
    val indices = shaped.lines.indices.filter { index ->
        shaped.lines[index].words.any { it.verseKey.toAppModel() == verse }
    }
    return if (indices.isEmpty()) null else indices.first()..indices.last()
}

/**
 * How far to scroll until [lines] are in view: 0 when they are, to the top of a page that fits the view, or
 * to the verse's first line in a page that does not (a phone held sideways).
 */
internal fun scrollToRecitedLines(pageTop: Int, pageHeight: Int, viewHeight: Int, lines: IntRange, lineCount: Int): Int {
    val lineHeight = pageHeight.toFloat() / lineCount
    val fits = pageHeight <= viewHeight
    val top = pageTop + lines.first * lineHeight
    val bottom = pageTop + (if (fits) lines.last + 1 else lines.first + 1) * lineHeight
    return when {
        top >= 0f && bottom <= viewHeight -> 0
        fits -> pageTop
        else -> top.toInt()
    }
}
