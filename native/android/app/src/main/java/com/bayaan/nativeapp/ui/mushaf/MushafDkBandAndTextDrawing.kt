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

// ── Glyphs, and text where a font's glyphs cannot be drawn ───────────────────

/** Draws the glyphs Rust shaped with [font], whose [DkNativeFontHandle.drawsGlyphs] says that it can. */
internal fun drawGlyphBatches(
    canvas: AndroidCanvas,
    batches: List<PreparedGlyphBatch>,
    fontSizePx: Float,
    strokeWidthPx: Float,
    font: DkNativeFontHandle,
    paint: Paint,
) {
    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        val platformFont = font.platformFont as? PlatformFont ?: return
        drawGlyphBatchesApi31(canvas, batches, fontSizePx, strokeWidthPx, platformFont, paint)
    } else {
        drawGlyphBatchesAsCharacters(canvas, batches, fontSizePx, strokeWidthPx, font.glyphTypeface ?: return, paint)
    }
}

private fun Paint.setUpGlyphs(fontSizePx: Float, strokeWidthPx: Float) {
    textSize = fontSizePx
    if (strokeWidthPx > 0f) {
        style = Paint.Style.FILL_AND_STROKE
        strokeWidth = strokeWidthPx
        strokeJoin = Paint.Join.ROUND
    } else {
        style = Paint.Style.FILL
    }
}

/** Each glyph by its character in a [GlyphFont]. */
internal fun drawGlyphBatchesAsCharacters(
    canvas: AndroidCanvas,
    batches: List<PreparedGlyphBatch>,
    fontSizePx: Float,
    strokeWidthPx: Float,
    glyphTypeface: AndroidTypeface,
    paint: Paint,
) {
    paint.setUpGlyphs(fontSizePx, strokeWidthPx)
    paint.typeface = glyphTypeface
    for (i in batches.indices) {
        val batch = batches[i]
        paint.color = batch.colorArgb
        for (k in 0 until batch.glyphCount) {
            canvas.drawText(batch.characters, k, 1, batch.positions[k * 2], batch.positions[k * 2 + 1], paint)
        }
    }
}

@RequiresApi(Build.VERSION_CODES.S)
internal fun drawGlyphBatchesApi31(
    canvas: AndroidCanvas,
    batches: List<PreparedGlyphBatch>,
    fontSizePx: Float,
    strokeWidthPx: Float,
    platformFont: PlatformFont,
    paint: Paint,
) {
    paint.setUpGlyphs(fontSizePx, strokeWidthPx)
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

/**
 * Draws the line's words by shaping their text again. A word of several colours is drawn whole for each of
 * them, showing only the letters that have it: drawn in pieces, its letters would come apart.
 */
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
            val halfWidth = paint.getRunAdvance(text, 0, text.length, 0, text.length, true, text.length) * 0.5f
            drawColouredWord(
                canvas = canvas,
                text = text,
                word = prepareFallbackWord(text, slot.lineRuns, center - halfWidth, halfWidth * 2f, paint, stretches = false),
                baselineYPx = slot.baselineYPx,
                paint = paint,
            )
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
        drawColouredWord(canvas, word.text, fallback, slot.baselineYPx, paint)
    }
    paint.textScaleX = 1f
}

private fun drawColouredWord(
    canvas: AndroidCanvas,
    text: String,
    word: PreparedFallbackWord,
    baselineYPx: Float,
    paint: Paint,
) {
    val runs = word.runs
    val wordLeft = word.runLeftsPx.last()
    for (r in runs.indices) {
        val run = runs[r]
        // The next run is the same letter in its own colour: marks cannot be coloured apart from it here.
        if (runs.getOrNull(r + 1)?.start == run.start) continue
        paint.color = run.colorArgb
        canvas.save()
        canvas.clipRect(
            if (r == runs.lastIndex) -FAR_PX else word.runLeftsPx[r],
            -FAR_PX,
            if (run.start == 0) FAR_PX else word.runRightsPx[r],
            FAR_PX,
        )
        canvas.drawTextRun(text, 0, text.length, 0, text.length, wordLeft, baselineYPx, true, paint)
        canvas.restore()
    }
}

/** Beyond any page: that side is not cut. */
private const val FAR_PX = 1_000_000f
