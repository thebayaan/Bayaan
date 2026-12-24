package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import android.graphics.RectF
import kotlin.math.max

/** Highlight bands, as shares of the slot and of the font size (`qcfDrawing.ts`). */
internal const val QCF_BAND_INSET = 0.04f
internal const val QCF_BAND_SIDE_PAD_EM = 0.06f

internal inline fun drawMergedQcfBands(
    canvas: AndroidCanvas,
    words: List<PreparedQcfWord>,
    bandTop: Float,
    bandBottom: Float,
    padXPx: Float,
    minWidthPx: Float,
    radiusPx: Float,
    fillPaint: Paint,
    scratchRectF: RectF,
    colorForWord: (PreparedQcfWord) -> Int,
) {
    var hasRun = false
    var runColor = 0
    var runLeft = 0f
    var runRight = 0f
    for (i in words.indices) {
        val w = words[i]
        val c = colorForWord(w)
        if (c == 0) {
            if (hasRun) {
                fillPaint.color = runColor
                scratchRectF.set(runLeft, bandTop, runRight, bandBottom)
                canvas.drawRoundRect(scratchRectF, radiusPx, radiusPx, fillPaint)
                hasRun = false
            }
            continue
        }
        val wLeft = w.xPx - padXPx
        val wRight = max(wLeft + minWidthPx, w.xPx + w.widthPx + padXPx)
        if (hasRun && c == runColor) {
            runRight = max(runRight, wRight)
        } else {
            if (hasRun) {
                fillPaint.color = runColor
                scratchRectF.set(runLeft, bandTop, runRight, bandBottom)
                canvas.drawRoundRect(scratchRectF, radiusPx, radiusPx, fillPaint)
            }
            hasRun = true
            runColor = c
            runLeft = wLeft
            runRight = wRight
        }
    }
    if (hasRun) {
        fillPaint.color = runColor
        scratchRectF.set(runLeft, bandTop, runRight, bandBottom)
        canvas.drawRoundRect(scratchRectF, radiusPx, radiusPx, fillPaint)
    }
}
