package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface as AndroidTypeface
import android.graphics.fonts.Font as PlatformFont
import android.os.Build
import androidx.annotation.RequiresApi
import kotlin.math.max

internal inline fun drawMergedDkBands(
    canvas: AndroidCanvas,
    words: List<PreparedDkWord>,
    bandTop: Float,
    bandBottom: Float,
    padXPx: Float,
    minWidthPx: Float,
    radiusPx: Float,
    fillPaint: Paint,
    scratchRectF: RectF,
    colorForWord: (PreparedDkWord) -> Int,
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
        val wLeft = w.leftPx - padXPx
        val wRight = max(wLeft + minWidthPx, w.rightPx + padXPx)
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

// ── API 31+ Batched Glyph Drawing & API 24-30 Fallback ────────────────────────

@RequiresApi(Build.VERSION_CODES.S)
internal fun drawGlyphBatchesApi31(
    canvas: AndroidCanvas,
    batches: List<PreparedGlyphBatch>,
    fontSizePx: Float,
    strokeWidthPx: Float,
    platformFont: PlatformFont,
    paint: Paint,
) {
    paint.textSize = fontSizePx
    if (strokeWidthPx > 0f) {
        paint.style = Paint.Style.FILL_AND_STROKE
        paint.strokeWidth = strokeWidthPx
        paint.strokeJoin = Paint.Join.ROUND
    } else {
        paint.style = Paint.Style.FILL
    }
    for (i in batches.indices) {
        val batch = batches[i]
        paint.color = batch.colorArgb
        canvas.drawGlyphs(
            batch.glyphIds,
            0,
            batch.positions,
            0,
            batch.glyphCount,
            platformFont,
            paint,
        )
    }
}

internal fun drawTextWords(
    canvas: AndroidCanvas,
    slot: PreparedDkLine,
    page: PreparedDkPage,
    defaultTextArgb: Int,
    strokeWidthPx: Float,
    dkTypeface: AndroidTypeface,
    paint: Paint,
) {
    paint.typeface = dkTypeface
    paint.textSize = slot.fontSizePx
    paint.fontFeatureSettings = if (slot.basmFeatureEnabled) "'basm' 1" else null
    if (strokeWidthPx > 0f) {
        paint.style = Paint.Style.FILL_AND_STROKE
        paint.strokeWidth = strokeWidthPx
        paint.strokeJoin = Paint.Join.ROUND
    } else {
        paint.style = Paint.Style.FILL
    }

    if (slot.words.isEmpty()) {
        val text = slot.lineText
        if (text.isEmpty()) return
        val center = page.contentLeftPx + page.contentWidthPx * 0.5f
        if (slot.lineRuns.size > 1) {
            paint.textAlign = Paint.Align.LEFT
            fun advanceTo(offset: Int) = paint.getRunAdvance(text, 0, text.length, 0, text.length, true, offset)
            val right = center + advanceTo(text.length) * 0.5f
            for (run in slot.lineRuns) {
                paint.color = run.colorArgb
                val left = right - advanceTo(run.clusterEnd)
                canvas.drawTextRun(text, run.start, run.end, 0, text.length, left, slot.baselineYPx, true, paint)
            }
            return
        }
        paint.color = slot.lineRuns.singleOrNull()?.colorArgb ?: defaultTextArgb
        paint.textAlign = Paint.Align.CENTER
        canvas.drawText(text, center, slot.baselineYPx, paint)
        paint.textAlign = Paint.Align.LEFT
        return
    }

    paint.textAlign = Paint.Align.LEFT
    for (i in slot.words.indices) {
        val word = slot.words[i]
        val fallback = word.fallback ?: continue
        paint.textScaleX = fallback.textScaleX
        for (r in fallback.runs.indices) {
            val run = fallback.runs[r]
            paint.color = run.colorArgb
            canvas.drawTextRun(
                word.text,
                run.start,
                run.end,
                0,
                word.text.length,
                fallback.runLeftsPx[r],
                slot.baselineYPx,
                true,
                paint,
            )
        }
    }
    paint.textScaleX = 1f
}
