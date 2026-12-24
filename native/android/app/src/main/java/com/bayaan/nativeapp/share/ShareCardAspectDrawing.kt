package com.bayaan.nativeapp.share

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import com.bayaan.nativeapp.share.ShareCardRenderer.Companion.BASMALLAH_FEATURE_SETTINGS
import com.bayaan.nativeapp.share.ShareCardRenderer.Companion.aspectCitation
import kotlin.math.roundToInt

// ── Fixed-Aspect Drawing (`planShareCard`) ────────────────────────────────

internal fun ShareCardRenderer.drawAspectCard(
    canvas: Canvas,
    plan: ShareCardPlan,
    verseWords: List<String>,
    basmallahText: String,
    translationWords: List<List<String>>,
    watermarkText: String,
    rewayahLabel: String?,
    arabicFace: Typeface,
    basmallahFace: Typeface,
    latinFace: Typeface,
    latinBoldFace: Typeface,
) {
    val w = plan.width.toFloat()
    val h = plan.height.toFloat()
    val palette = plan.palette
    val centerX = plan.contentRect.x + plan.contentRect.width / 2f

    drawBackground(canvas, plan.background, w, h)

    val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    val starburst = starburstPath()

    if (starburst != null && plan.backdrop.scale > 0f) {
        fill.color = palette.secondary
        fill.alpha = (plan.backdropAlpha.coerceIn(0f, 1f) * 255f).roundToInt()
        drawStarburst(canvas, starburst, plan.backdrop, fill)
    }

    // Header: citation + rule.
    val citationPaint = newPaint(latinBoldFace).apply {
        color = palette.secondary
        textSize = plan.header.citationFontSize
        textAlign = Paint.Align.CENTER
    }
    val citation = aspectCitation(plan.citation, rewayahLabel)
    val citationWidth = citationPaint.measureText(citation)
    if (citationWidth > plan.contentRect.width) {
        citationPaint.textSize *= plan.contentRect.width / citationWidth
    }
    drawLine(canvas, citation, plan.header.citationRect, citationPaint, centerX)

    fill.color = palette.divider
    fill.alpha = 255
    val rule = plan.header.ruleRect
    canvas.drawRect(rule.x, rule.y, rule.right, rule.bottom, fill)

    plan.basmallah?.let { b ->
        if (basmallahText.isNotEmpty()) {
            val basmPaint = newTextPaint(basmallahFace, b.fontSize).apply {
                color = palette.text
                fontFeatureSettings = BASMALLAH_FEATURE_SETTINGS
            }
            drawRtlCenteredLine(
                canvas = canvas,
                text = basmallahText,
                paint = basmPaint,
                centerX = centerX,
                topY = b.rect.y,
                targetLineHeightPx = b.rect.height,
                layoutWidthPx = plan.width,
            )
        }
    }

    val arabicTextPaint = newTextPaint(arabicFace, plan.verse.fontSize).apply {
        color = palette.text
    }
    drawRtlArabicBlock(
        canvas = canvas,
        block = plan.verse,
        words = verseWords,
        paint = arabicTextPaint,
        centerX = centerX,
        layoutWidthPx = plan.width,
    )

    val translationPaint = newPaint(latinFace).apply {
        color = palette.text
        alpha = 217 // ~85% secondary body ink
        textAlign = Paint.Align.CENTER
    }
    plan.translations.forEachIndexed { i, block ->
        val words = translationWords.getOrNull(i) ?: return@forEachIndexed
        translationPaint.textSize = block.fontSize
        drawBlock(canvas, block, words, translationPaint, centerX)
    }

    plan.watermark?.let { wm ->
        if (starburst != null) {
            fill.color = palette.secondary
            fill.alpha = 255
            drawStarburst(canvas, starburst, wm.icon, fill)
        }
        val wmPaint = newPaint(latinBoldFace).apply {
            color = palette.secondary
            textSize = wm.textFontSize
            textAlign = Paint.Align.LEFT
        }
        canvas.drawText(watermarkText, wm.textRect.x, baselineIn(wm.textRect, wmPaint), wmPaint)
    }
}
