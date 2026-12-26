package com.bayaan.nativeapp.share

import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Shader
import android.graphics.Typeface
import android.text.Layout
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

// ── Shared Primitives ─────────────────────────────────────────────────────

internal fun ShareCardRenderer.drawBackground(canvas: Canvas, background: ShareCardBackground, w: Float, h: Float) {
    when (background) {
        is ShareCardBackground.Solid -> canvas.drawColor(background.color)
        is ShareCardBackground.Linear -> {
            val rad = Math.toRadians(background.angleDeg.toDouble())
            val dx = cos(rad).toFloat()
            val dy = sin(rad).toFloat()
            val half = (abs(w * dx) + abs(h * dy)) / 2f
            val cx = w / 2f
            val cy = h / 2f
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            paint.shader = LinearGradient(
                cx - dx * half,
                cy - dy * half,
                cx + dx * half,
                cy + dy * half,
                background.from,
                background.to,
                Shader.TileMode.CLAMP,
            )
            canvas.drawRect(0f, 0f, w, h, paint)
        }
    }
}

internal fun ShareCardRenderer.drawStarburst(
    canvas: Canvas,
    path: Path,
    placement: ShareStarburstPlacement,
    paint: Paint,
) {
    canvas.save()
    canvas.translate(placement.x, placement.y)
    canvas.scale(placement.scale, placement.scale)
    canvas.drawPath(path, paint)
    canvas.restore()
}

internal fun ShareCardRenderer.drawRtlArabicBlock(
    canvas: Canvas,
    block: ShareTextBlockPlan,
    words: List<String>,
    paint: TextPaint,
    centerX: Float,
    layoutWidthPx: Int,
) {
    for ((i, line) in block.lines.withIndex()) {
        val from = min(line.start, words.size)
        val to = min(line.end, words.size)
        if (to <= from) continue
        val text = words.subList(from, to).joinToString(" ")
        val top = block.rect.y + i * block.lineHeight
        drawRtlCenteredLine(
            canvas = canvas,
            text = text,
            paint = paint,
            centerX = centerX,
            topY = top,
            targetLineHeightPx = block.lineHeight,
            layoutWidthPx = layoutWidthPx,
        )
    }
}

internal fun ShareCardRenderer.drawRtlCenteredLine(
    canvas: Canvas,
    text: String,
    paint: TextPaint,
    centerX: Float,
    topY: Float,
    targetLineHeightPx: Float,
    layoutWidthPx: Int,
) {
    val width = max(1, layoutWidthPx)
    val layout = StaticLayout.Builder
        .obtain(text, 0, text.length, paint, width)
        .setAlignment(Layout.Alignment.ALIGN_CENTER)
        .setTextDirection(TextDirectionHeuristics.RTL)
        .setIncludePad(false)
        .build()
    val verticalOffset = ((targetLineHeightPx - layout.height) / 2f).coerceAtLeast(0f)
    canvas.save()
    canvas.translate(centerX - width / 2f, topY + verticalOffset)
    layout.draw(canvas)
    canvas.restore()
}

internal fun ShareCardRenderer.drawBlock(
    canvas: Canvas,
    block: ShareTextBlockPlan,
    words: List<String>,
    paint: Paint,
    centerX: Float,
) {
    val fm = paint.fontMetrics
    for ((i, line) in block.lines.withIndex()) {
        val from = min(line.start, words.size)
        val to = min(line.end, words.size)
        if (to <= from) continue
        val text = words.subList(from, to).joinToString(" ")
        val top = block.rect.y + i * block.lineHeight
        val baseline = top + (block.lineHeight - (fm.descent - fm.ascent)) / 2f - fm.ascent
        canvas.drawText(text, centerX, baseline, paint)
    }
}

internal fun ShareCardRenderer.drawLine(
    canvas: Canvas,
    text: String,
    rect: ShareRect,
    paint: Paint,
    centerX: Float,
) {
    canvas.drawText(text, centerX, baselineIn(rect, paint), paint)
}

internal fun ShareCardRenderer.baselineIn(rect: ShareRect, paint: Paint): Float {
    val fm = paint.fontMetrics
    return rect.y + (rect.height - (fm.descent - fm.ascent)) / 2f - fm.ascent
}

internal fun ShareCardRenderer.measureFontHeight(paint: Paint): Float {
    val fm = paint.fontMetrics
    return (fm.descent - fm.ascent).coerceAtLeast(paint.textSize)
}

internal fun ShareCardRenderer.newPaint(face: Typeface): Paint =
    Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        typeface = face
        style = Paint.Style.FILL
    }

internal fun ShareCardRenderer.newTextPaint(face: Typeface, textSizePx: Float): TextPaint =
    TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        typeface = face
        style = Paint.Style.FILL
        textSize = textSizePx
    }
