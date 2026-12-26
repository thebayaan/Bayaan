package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import androidx.compose.ui.geometry.Offset
import com.bayaan.core.ffi.FfiShapedPage
import com.bayaan.core.models.MushafLineType as FfiMushafLineType
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark

/** Letter colours the recitation gives to words of the page, by word id. */
internal fun recitationInkByWord(page: FfiShapedPage, recitation: PageRecitation): Map<Long, Int> =
    buildMap {
        for (line in page.lines) {
            if (line.lineType != FfiMushafLineType.AYAH) continue
            for (word in line.words) {
                val ink = recitation.inkOf(word.verseKey.toAppModel(), word.position.toInt(), word.isAyahEnd)
                if (ink != null) put(word.wordId.toLong(), ink)
            }
        }
    }

internal fun recitationMarkAt(
    page: PreparedDkPage,
    tapPx: Offset,
    recitation: PageRecitation,
): MushafRecitationWordMark? {
    val line = page.lines.firstOrNull { tapPx.y >= it.yTopPx && tapPx.y <= it.yTopPx + it.slotHeightPx }
    if (line == null || line.lineType != FfiMushafLineType.AYAH) return null
    return recitation.markAt(
        x = tapPx.x,
        boxes = line.words.map { RecitationWordBox(RecitationWord(it.verseKey, it.position), it.leftPx, it.rightPx) },
        slackPx = line.fontSizePx * 0.5f,
    )
}

internal fun drawRecitationMarks(
    canvas: AndroidCanvas,
    slot: PreparedDkLine,
    maxRightPx: Float,
    recitation: PageRecitation,
    density: Float,
    paint: Paint,
) {
    if (slot.lineType != FfiMushafLineType.AYAH) return
    val bottom = highlightBand(slot.yTopPx, slot.slotHeightPx).endInclusive
    for (i in slot.words.indices) {
        val word = slot.words[i]
        if (recitation.isUnderlined(word.verseKey, word.position)) {
            drawMistakeUnderline(
                canvas, word.leftPx, word.rightPx, bottom, slot.fontSizePx, density, recitation.mistakeArgb, paint,
            )
        }
        if (recitation.hasCaret(word.verseKey, word.position)) {
            drawAddedCaret(
                canvas = canvas,
                wordRight = word.rightPx,
                previousWordLeft = slot.words.getOrNull(i + 1)?.leftPx,
                maxRight = maxRightPx,
                bottom = bottom,
                fontSizePx = slot.fontSizePx,
                density = density,
                argb = recitation.mistakeArgb,
                paint = paint,
            )
        }
    }
}
