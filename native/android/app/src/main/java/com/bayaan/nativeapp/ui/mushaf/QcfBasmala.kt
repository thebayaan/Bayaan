package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import com.bayaan.nativeapp.ui.study.isAllahNameWord

/** Size of the surah-opening basmala as a share of the page width, as on DigitalKhatt pages. */
internal const val BASMALA_SIZE_TO_WIDTH = 0.9f * 1000f / 17000f

/** The characters of the first word of [text] that names Allah. */
internal fun allahNameWord(text: String, isAllahName: (String) -> Boolean = ::isAllahNameWord): IntRange? {
    var start = 0
    for (word in text.split(' ')) {
        if (word.isNotEmpty() && isAllahName(word)) return start until start + word.length
        start += word.length + 1
    }
    return null
}

/**
 * Draws the centred basmala. The Name is drawn by clipping the whole line to it, so its letters
 * keep the shapes they have in the line.
 */
internal fun drawBasmala(
    canvas: AndroidCanvas,
    text: String,
    centerX: Float,
    baseline: Float,
    top: Float,
    bottom: Float,
    allahSpan: IntRange?,
    allahArgb: Int?,
    paint: Paint,
) {
    if (allahSpan == null || allahArgb == null) {
        canvas.drawText(text, centerX, baseline, paint)
        return
    }
    val length = text.length
    val right = centerX + paint.measureText(text) / 2f
    val nameRight = right - paint.getRunAdvance(text, 0, length, 0, length, true, allahSpan.first)
    val nameLeft = right - paint.getRunAdvance(text, 0, length, 0, length, true, allahSpan.last + 1)
    val textArgb = paint.color
    canvas.save()
    canvas.clipRect(0f, top, nameLeft, bottom)
    canvas.drawText(text, centerX, baseline, paint)
    canvas.restore()
    canvas.save()
    canvas.clipRect(nameRight, top, centerX * 2f, bottom)
    canvas.drawText(text, centerX, baseline, paint)
    canvas.restore()
    canvas.save()
    canvas.clipRect(nameLeft, top, nameRight, bottom)
    paint.color = allahArgb
    canvas.drawText(text, centerX, baseline, paint)
    canvas.restore()
    paint.color = textArgb
}
