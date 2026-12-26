package com.bayaan.nativeapp.share

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Typeface
import android.text.Layout
import android.text.SpannableStringBuilder
import android.text.Spanned
import android.text.StaticLayout
import android.text.TextDirectionHeuristics
import android.text.TextPaint
import android.text.style.MetricAffectingSpan
import com.bayaan.nativeapp.share.ShareCardRenderer.Companion.BASMALLAH_FEATURE_SETTINGS
import com.bayaan.nativeapp.share.ShareCardRenderer.Companion.glueAyahMedallions
import com.bayaan.nativeapp.share.ShareCardRenderer.Companion.normalizeDigitalKhattStopMarks
import kotlin.math.ceil
import kotlin.math.max

// ── Inline Studio Drawing (`planStudioShareCard`) ─────────────────────────

internal fun ShareCardRenderer.drawStudioCard(
    canvas: Canvas,
    plan: StudioShareCardPlan,
    arabicFace: Typeface,
    basmallahFace: Typeface,
    quranCommonFace: Typeface?,
    surahNameQcfFace: Typeface?,
    uiSemiBoldFace: Typeface,
) {
    val colors = plan.colors
    val centerX = plan.padding + plan.contentWidth / 2f
    val contentWidthInt = max(1, ceil(plan.contentWidth.toDouble()).toInt())

    // Exact `#f4f3ec` light / `#050b10` dark solid fill — NO backdrop starburst.
    canvas.drawColor(colors.background)

    val fill = Paint(Paint.ANTI_ALIAS_FLAG).apply { style = Paint.Style.FILL }
    val starburst = starburstPath()

    for (section in plan.sections) {
        // 1. Ornamental Surah Divider (`U+E000` in `quran-common.ttf`) or clean hairline fallback.
        if (quranCommonFace != null && section.dividerChar.isNotEmpty()) {
            val dividerPaint = newPaint(quranCommonFace).apply {
                color = colors.divider
                textSize = section.dividerFontSize
                textAlign = Paint.Align.CENTER
            }
            drawLine(canvas, section.dividerChar, section.dividerRect, dividerPaint, centerX)
        } else {
            val rulePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                color = colors.divider
                alpha = 90
                strokeWidth = max(1.5f, 2f * plan.scale)
                style = Paint.Style.STROKE
            }
            val topY = section.dividerRect.y + 4f * plan.scale
            val botY = section.dividerRect.bottom - 4f * plan.scale
            canvas.drawLine(section.dividerRect.x, topY, section.dividerRect.right, topY, rulePaint)
            canvas.drawLine(section.dividerRect.x, botY, section.dividerRect.right, botY, rulePaint)
        }

        // 2. Calligraphic Surah Name (`SurahNameQCF`, recolored via SRC_IN for dark/light ink).
        if (surahNameQcfFace != null && section.qcfSurahChar.isNotEmpty()) {
            val namePaint = newPaint(surahNameQcfFace).apply {
                color = colors.text
                textSize = section.nameFontSize
                textAlign = Paint.Align.CENTER
                if (section.nameRecolorSrcIn) {
                    colorFilter = PorterDuffColorFilter(colors.text, PorterDuff.Mode.SRC_IN)
                }
            }
            drawLine(canvas, section.qcfSurahChar, section.nameRect, namePaint, centerX)
        } else {
            val fallbackSurah = com.bayaan.nativeapp.core.RustQuranMetadata.surahById(section.surahNumber)
            val label = fallbackSurah?.nameArabic ?: fallbackSurah?.name ?: "Surah ${section.surahNumber}"
            val namePaint = newPaint(arabicFace).apply {
                color = colors.text
                textSize = section.nameFontSize * 0.72f
                textAlign = Paint.Align.CENTER
            }
            drawLine(canvas, label, section.nameRect, namePaint, centerX)
        }

        // 3. Rewayah-aware Basmallah (OpenType `basm = 1`, skipped on Surahs 1 & 9 by Rust).
        section.basmallah?.let { basm ->
            val basmPaint = newTextPaint(basmallahFace, basm.fontSize).apply {
                color = colors.text
                if (basm.opentypeBasmFeature) {
                    fontFeatureSettings = BASMALLAH_FEATURE_SETTINGS
                }
            }
            val basmLayout = buildRtlStaticLayout(
                text = basm.text,
                paint = basmPaint,
                widthPx = contentWidthInt,
                targetLineHeightPx = basm.fontSize * 1.45f,
            )
            canvas.save()
            canvas.translate(basm.rect.x, basm.rect.y)
            basmLayout.draw(canvas)
            canvas.restore()
        }

        // 4. RTL DigitalKhatt Verse Runs (with ayah-adjacent widened space runs).
        if (section.verseText.isNotEmpty()) {
            val verseLayout = buildStudioVerseLayout(
                section = section,
                arabicFace = arabicFace,
                color = colors.text,
                widthPx = contentWidthInt,
            )
            canvas.save()
            canvas.translate(section.verseRect.x, section.verseRect.y)
            verseLayout.draw(canvas)
            canvas.restore()
        }
    }

    // 5. Non-Hafs Rewayah Disclosure Label directly above the watermark.
    plan.rewayahLabel?.let { label ->
        val labelPaint = newPaint(uiSemiBoldFace).apply {
            color = colors.secondary
            textSize = label.fontSize
            textAlign = Paint.Align.CENTER
        }
        drawLine(canvas, label.text, label.rect, labelPaint, centerX)
    }

    // 6. Centered Starburst + Localized Watermark.
    plan.watermark?.let { wm ->
        if (starburst != null) {
            fill.color = colors.secondary
            fill.alpha = 255
            drawStarburst(canvas, starburst, wm.icon, fill)
        }
        val wmPaint = newPaint(uiSemiBoldFace).apply {
            color = colors.secondary
            textSize = wm.textFontSize
            textAlign = Paint.Align.LEFT
        }
        canvas.drawText(wm.text, wm.textRect.x, baselineIn(wm.textRect, wmPaint), wmPaint)
    }
}

internal fun ShareCardRenderer.buildStudioVerseLayout(
    section: StudioSurahSectionPlan,
    arabicFace: Typeface,
    color: Int,
    widthPx: Int,
): StaticLayout {
    val paint = newTextPaint(arabicFace, section.verseFontSize).apply {
        this.color = color
    }
    val spannable = SpannableStringBuilder()
    val fontSize = section.verseFontSize.coerceAtLeast(1f)
    if (section.verseRuns.isNotEmpty()) {
        for (i in section.verseRuns.indices) {
            val run = section.verseRuns[i]
            val nextRun = section.verseRuns.getOrNull(i + 1)
            val precedesMedallion = run.isAyahSpace && nextRun?.text?.startsWith('\u06DD') == true
            val runText = if (precedesMedallion) {
                "\u00A0"
            } else {
                normalizeDigitalKhattStopMarks(run.text)
            }
            val start = spannable.length
            spannable.append(runText)
            if (run.isAyahSpace && run.letterSpacing > 0f && !precedesMedallion) {
                val emSpacing = run.letterSpacing / fontSize
                spannable.setSpan(
                    AyahSpaceLetterSpacingSpan(emSpacing),
                    start,
                    spannable.length,
                    Spanned.SPAN_EXCLUSIVE_EXCLUSIVE,
                )
            }
        }
    } else {
        spannable.append(glueAyahMedallions(normalizeDigitalKhattStopMarks(section.verseText)))
    }
    return buildRtlStaticLayout(
        text = spannable,
        paint = paint,
        widthPx = widthPx,
        targetLineHeightPx = section.verseLineHeight,
    )
}

internal fun ShareCardRenderer.buildRtlStaticLayout(
    text: CharSequence,
    paint: TextPaint,
    widthPx: Int,
    targetLineHeightPx: Float,
): StaticLayout {
    val fm = paint.fontMetrics
    val naturalHeight = (fm.descent - fm.ascent).coerceAtLeast(1f)
    val extraSpacing = (targetLineHeightPx - naturalHeight).coerceAtLeast(0f)
    return StaticLayout.Builder
        .obtain(text, 0, text.length, paint, max(1, widthPx))
        .setAlignment(Layout.Alignment.ALIGN_CENTER)
        .setTextDirection(TextDirectionHeuristics.RTL)
        .setIncludePad(false)
        .setLineSpacing(extraSpacing, 1f)
        .build()
}

private class AyahSpaceLetterSpacingSpan(private val letterSpacingEm: Float) : MetricAffectingSpan() {
    override fun updateDrawState(tp: TextPaint) {
        tp.letterSpacing = letterSpacingEm
    }

    override fun updateMeasureState(tp: TextPaint) {
        tp.letterSpacing = letterSpacingEm
    }
}
