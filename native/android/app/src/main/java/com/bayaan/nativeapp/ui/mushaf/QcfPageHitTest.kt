package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.ui.geometry.Offset
import com.bayaan.core.ffi.FfiQcfLineType
import kotlin.math.max

internal fun hitTestPreparedQcfPage(
    page: PreparedQcfPage,
    tapPx: Offset,
): QcfLongPressHit? {
    val targetLine = page.lines.firstOrNull { line ->
        tapPx.y >= line.yTopPx && tapPx.y <= line.yTopPx + line.heightPx
    } ?: return null
    if (targetLine.lineType != FfiQcfLineType.AYAH || targetLine.words.isEmpty()) return null

    fun distance(word: PreparedQcfWord) = max(0f, max(word.xPx - tapPx.x, tapPx.x - word.xPx - word.widthPx))
    // Blank space beside a short line is not a word, as in Rust's hit test.
    val word = targetLine.words.minByOrNull(::distance)?.takeIf { distance(it) <= targetLine.hitSlackPx }
        ?: return null
    return QcfLongPressHit(
        wordId = word.wordId,
        verseKey = word.verseKey,
        wordPosition = word.position,
        lineNumber = targetLine.lineNumber,
    )
}
