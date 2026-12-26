package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import androidx.compose.ui.geometry.Offset
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark

/** Letter colours the recitation gives to words of the page, by word id. */
internal fun recitationInkByWord(page: PreparedQcfPage, recitation: PageRecitation): Map<Long, Int> =
    buildMap {
        for (line in page.lines) {
            for (word in line.words) {
                recitation.inkOf(word.verseKey, word.position, word.isAyahEnd)?.let { put(word.wordId, it) }
            }
        }
    }

internal fun recitationMarkAt(
    page: PreparedQcfPage,
    tapPx: Offset,
    recitation: PageRecitation,
): MushafRecitationWordMark? {
    val line = page.lines.firstOrNull { tapPx.y >= it.yTopPx && tapPx.y <= it.yTopPx + it.heightPx } ?: return null
    return recitation.markAt(
        x = tapPx.x,
        boxes = line.words.map {
            RecitationWordBox(RecitationWord(it.verseKey, it.position), it.xPx, it.xPx + it.widthPx)
        },
        slackPx = line.hitSlackPx,
    )
}

internal fun drawRecitationMarks(
    canvas: AndroidCanvas,
    line: PreparedQcfLine,
    maxRightPx: Float,
    recitation: PageRecitation,
    density: Float,
    paint: Paint,
) {
    val bottom = highlightBand(line.yTopPx, line.heightPx, QCF_BAND_INSET).endInclusive
    for (i in line.words.indices) {
        val word = line.words[i]
        val right = word.xPx + word.widthPx
        if (recitation.isUnderlined(word.verseKey, word.position)) {
            drawMistakeUnderline(
                canvas, word.xPx, right, bottom, line.fontSizePx, density, recitation.mistakeArgb, paint,
            )
        }
        if (recitation.hasCaret(word.verseKey, word.position)) {
            drawAddedCaret(
                canvas = canvas,
                wordRight = right,
                previousWordLeft = line.words.getOrNull(i + 1)?.xPx,
                maxRight = maxRightPx,
                bottom = bottom,
                fontSizePx = line.fontSizePx,
                density = density,
                argb = recitation.mistakeArgb,
                paint = paint,
            )
        }
    }
}
