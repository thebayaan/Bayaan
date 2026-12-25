package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Canvas as AndroidCanvas
import android.graphics.ColorFilter
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface as AndroidTypeface
import androidx.compose.runtime.Immutable
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.nativeapp.core.RustQuranMetadata
import kotlin.math.min

// ── Shared Ornamental Surah Header Renderer (Used by both DK, QCF & Reading List) ─

/**
 * Precomputed Surah header ornament & calligraphy metrics built once off-draw (inside `remember`
 * or `Modifier.drawWithCache`) so `Canvas.onDraw` performs zero native JNI `hasGlyph` /
 * `measureText` / `getTextBounds` / `getFontMetrics` calls at 120 Hz.
 */
@Immutable
internal class PreparedSurahBanner(
    val centerX: Float,
    val centerY: Float,
    val canDrawOrnament: Boolean,
    val dividerChar: String,
    val ornamentTypeface: AndroidTypeface?,
    val ornamentFitSize: Float,
    val ornamentDrawX: Float,
    val ornamentDrawY: Float,
    val fallbackOuterHalfW: Float,
    val fallbackOuterHalfH: Float,
    val fallbackStrokeOuterPx: Float,
    val fallbackStrokeInnerPx: Float,
    val fallbackRadiusOuterPx: Float,
    val fallbackRadiusInnerPx: Float,
    val fallbackInsetPx: Float,
    val canDrawCalligraphy: Boolean,
    val qcfChar: String?,
    val calligraphyTypeface: AndroidTypeface?,
    val calligraphySizePx: Float,
    val calligraphyDrawX: Float,
    val calligraphyDrawY: Float,
    val fallbackLabel: String?,
    val fallbackArabicTypeface: AndroidTypeface?,
    val fallbackTextSizePx: Float,
    val fallbackBaselineY: Float,
)

internal fun prepareSurahHeaderBanner(
    banner: FfiSurahBannerDescriptor?,
    yTopPx: Float,
    lineHeightPx: Float,
    xOriginPx: Float,
    pageWidthPx: Float,
    hasLineAbove: Boolean,
    density: Float,
    ornamentTypeface: AndroidTypeface?,
    calligraphyTypeface: AndroidTypeface?,
    fallbackArabicTypeface: AndroidTypeface? = null,
    ornamentPaint: Paint,
    calligraphyPaint: Paint,
    scratchRect: Rect,
    scratchFontMetrics: Paint.FontMetrics,
    unclampedWidthFit: Boolean = false,
    /** Names the surah when [banner] is missing. */
    surahNumber: Int? = null,
): PreparedSurahBanner {
    val topInset = if (hasLineAbove) lineHeightPx * 0.08f else 0f
    val contentH = (lineHeightPx - topInset).coerceAtLeast(1f)
    val centerX = xOriginPx + pageWidthPx * 0.5f
    val centerY = yTopPx + topInset + contentH * 0.5f

    // 1. Ornamental divider frame (`quran-common.ttf`, glyph U+E000, scaleY = 0.85)
    val dividerChar = banner?.dividerFrameChar?.takeIf { it.isNotEmpty() } ?: "\uE000"
    val canDrawOrnament = ornamentTypeface != null && run {
        ornamentPaint.typeface = ornamentTypeface
        ornamentPaint.hasGlyph(dividerChar)
    }
    var drawnOrnamentVisualH = contentH
    var ornamentFitSize = lineHeightPx * 0.95f
    var ornamentDrawX = 0f
    var ornamentDrawY = 0f
    if (canDrawOrnament) {
        ornamentPaint.style = Paint.Style.FILL
        ornamentPaint.textSize = 100f
        val refWidth = ornamentPaint.measureText(dividerChar)
        // On a page the frame is as wide as the lines (`SkiaPage.tsx`).
        val targetWidth = if (unclampedWidthFit) pageWidthPx * 0.96f else pageWidthPx
        val fitSize = if (refWidth > 0f) {
            100f * (targetWidth / refWidth)
        } else {
            lineHeightPx * 0.95f
        }
        ornamentFitSize = fitSize
        ornamentPaint.textSize = fitSize
        ornamentPaint.getTextBounds(dividerChar, 0, dividerChar.length, scratchRect)
        drawnOrnamentVisualH = (scratchRect.height().toFloat() * 0.85f).coerceAtLeast(contentH * 0.6f)
        ornamentDrawX = -(scratchRect.left + scratchRect.width() * 0.5f)
        ornamentDrawY = -(scratchRect.top + scratchRect.height() * 0.5f)
    }

    // 2. Calligraphic Surah Name (`surah-name-qcf.ttf` via Rust `banner.qcfCalligraphyChar`)
    val qcfChar = banner?.qcfCalligraphyChar?.takeIf { it.isNotEmpty() }
        ?: surahNumber?.let { number -> runCatching { studioQcfSurahNameChar(number.toUShort()) }.getOrNull() }
    val canDrawCalligraphy = qcfChar != null && calligraphyTypeface != null && run {
        calligraphyPaint.typeface = calligraphyTypeface
        calligraphyPaint.hasGlyph(qcfChar)
    }
    var calligraphySizePx = 0f
    var calligraphyDrawX = 0f
    var calligraphyDrawY = 0f
    var fallbackLabel: String? = null
    var resolvedFallbackTypeface: AndroidTypeface? = null
    var fallbackTextSizePx = 0f
    var fallbackBaselineY = 0f

    if (canDrawCalligraphy) {
        var nameSizePx = if (canDrawOrnament) {
            ornamentFitSize * (if (unclampedWidthFit) 0.32f else 0.40f)
        } else {
            (drawnOrnamentVisualH * 0.50f).coerceIn(14f * density, 24f * density)
        }
        calligraphyPaint.textSize = nameSizePx
        calligraphyPaint.textAlign = Paint.Align.LEFT
        calligraphyPaint.getTextBounds(qcfChar, 0, qcfChar.length, scratchRect)
        val maxNameW = pageWidthPx * 0.60f
        if (scratchRect.width() > maxNameW && scratchRect.width() > 0) {
            nameSizePx *= (maxNameW / scratchRect.width().toFloat())
            calligraphyPaint.textSize = nameSizePx
            calligraphyPaint.getTextBounds(qcfChar, 0, qcfChar.length, scratchRect)
        }
        calligraphySizePx = nameSizePx
        calligraphyDrawX = centerX - (scratchRect.left + scratchRect.width() * 0.5f)
        calligraphyDrawY = centerY - (scratchRect.top + scratchRect.height() * 0.5f)
    } else {
        fallbackLabel = banner?.nameArabicPrefixed?.takeIf { it.isNotBlank() }
            ?: banner?.nameArabic?.takeIf { it.isNotBlank() }
            ?: surahNumber?.let { RustQuranMetadata.surahById(it)?.nameArabic }
        if (fallbackLabel != null) {
            resolvedFallbackTypeface = fallbackArabicTypeface ?: AndroidTypeface.SERIF
            fallbackTextSizePx = (contentH * 0.46f).coerceIn(15f * density, 23f * density)
            calligraphyPaint.typeface = resolvedFallbackTypeface
            calligraphyPaint.textSize = fallbackTextSizePx
            calligraphyPaint.textAlign = Paint.Align.CENTER
            calligraphyPaint.getFontMetrics(scratchFontMetrics)
            fallbackBaselineY = centerY - (scratchFontMetrics.ascent + scratchFontMetrics.descent) * 0.5f
            calligraphyPaint.textAlign = Paint.Align.LEFT
        }
    }

    return PreparedSurahBanner(
        centerX = centerX,
        centerY = centerY,
        canDrawOrnament = canDrawOrnament,
        dividerChar = dividerChar,
        ornamentTypeface = ornamentTypeface,
        ornamentFitSize = ornamentFitSize,
        ornamentDrawX = ornamentDrawX,
        ornamentDrawY = ornamentDrawY,
        fallbackOuterHalfW = pageWidthPx * 0.46f,
        fallbackOuterHalfH = contentH * 0.38f,
        fallbackStrokeOuterPx = 1.1f * density,
        fallbackStrokeInnerPx = 0.65f * density,
        fallbackRadiusOuterPx = 8f * density,
        fallbackRadiusInnerPx = 6f * density,
        fallbackInsetPx = 3f * density,
        canDrawCalligraphy = canDrawCalligraphy,
        qcfChar = qcfChar,
        calligraphyTypeface = calligraphyTypeface,
        calligraphySizePx = calligraphySizePx,
        calligraphyDrawX = calligraphyDrawX,
        calligraphyDrawY = calligraphyDrawY,
        fallbackLabel = fallbackLabel,
        fallbackArabicTypeface = resolvedFallbackTypeface,
        fallbackTextSizePx = fallbackTextSizePx,
        fallbackBaselineY = fallbackBaselineY,
    )
}

internal fun drawPreparedSurahHeaderBanner(
    canvas: AndroidCanvas,
    prepared: PreparedSurahBanner,
    dividerArgb: Int,
    nameArgb: Int,
    calligraphyColorFilter: ColorFilter?,
    ornamentPaint: Paint,
    calligraphyPaint: Paint,
    scratchRectF: RectF,
) {
    if (prepared.canDrawOrnament && prepared.ornamentTypeface != null) {
        ornamentPaint.typeface = prepared.ornamentTypeface
        ornamentPaint.color = dividerArgb
        ornamentPaint.style = Paint.Style.FILL
        ornamentPaint.textSize = prepared.ornamentFitSize

        canvas.save()
        canvas.translate(prepared.centerX, prepared.centerY)
        canvas.scale(1f, 0.85f)
        canvas.drawText(prepared.dividerChar, prepared.ornamentDrawX, prepared.ornamentDrawY, ornamentPaint)
        canvas.restore()
    } else {
        // Fallback geometric double-line cartouche when ornament font is unavailable
        val halfW = prepared.fallbackOuterHalfW
        val halfH = prepared.fallbackOuterHalfH
        ornamentPaint.style = Paint.Style.STROKE
        ornamentPaint.strokeWidth = prepared.fallbackStrokeOuterPx
        ornamentPaint.color = dividerArgb
        scratchRectF.set(
            prepared.centerX - halfW,
            prepared.centerY - halfH,
            prepared.centerX + halfW,
            prepared.centerY + halfH,
        )
        canvas.drawRoundRect(
            scratchRectF,
            prepared.fallbackRadiusOuterPx,
            prepared.fallbackRadiusOuterPx,
            ornamentPaint,
        )
        val inset = prepared.fallbackInsetPx
        ornamentPaint.strokeWidth = prepared.fallbackStrokeInnerPx
        scratchRectF.set(
            prepared.centerX - halfW + inset,
            prepared.centerY - halfH + inset,
            prepared.centerX + halfW - inset,
            prepared.centerY + halfH - inset,
        )
        canvas.drawRoundRect(
            scratchRectF,
            prepared.fallbackRadiusInnerPx,
            prepared.fallbackRadiusInnerPx,
            ornamentPaint,
        )
        ornamentPaint.style = Paint.Style.FILL
    }

    if (prepared.canDrawCalligraphy && prepared.qcfChar != null && prepared.calligraphyTypeface != null) {
        // Apply SRC_IN colorFilter so hardcoded black SVG/COLR glyphs tint cleanly in dark & themed modes.
        calligraphyPaint.typeface = prepared.calligraphyTypeface
        calligraphyPaint.color = nameArgb
        calligraphyPaint.colorFilter = calligraphyColorFilter
        calligraphyPaint.textSize = prepared.calligraphySizePx
        calligraphyPaint.textAlign = Paint.Align.LEFT
        canvas.drawText(
            prepared.qcfChar,
            prepared.calligraphyDrawX,
            prepared.calligraphyDrawY,
            calligraphyPaint,
        )
        calligraphyPaint.colorFilter = null
        return
    }

    val fallbackLabel = prepared.fallbackLabel ?: return
    calligraphyPaint.typeface = prepared.fallbackArabicTypeface ?: AndroidTypeface.SERIF
    calligraphyPaint.color = nameArgb
    calligraphyPaint.colorFilter = null
    calligraphyPaint.textSize = prepared.fallbackTextSizePx
    calligraphyPaint.textAlign = Paint.Align.CENTER
    canvas.drawText(fallbackLabel, prepared.centerX, prepared.fallbackBaselineY, calligraphyPaint)
    calligraphyPaint.textAlign = Paint.Align.LEFT
}

internal fun drawSurahHeaderBanner(
    canvas: AndroidCanvas,
    banner: FfiSurahBannerDescriptor?,
    yTopPx: Float,
    lineHeightPx: Float,
    xOriginPx: Float,
    pageWidthPx: Float,
    hasLineAbove: Boolean,
    dividerArgb: Int,
    nameArgb: Int,
    calligraphyColorFilter: ColorFilter?,
    density: Float,
    ornamentTypeface: AndroidTypeface?,
    calligraphyTypeface: AndroidTypeface?,
    fallbackArabicTypeface: AndroidTypeface? = null,
    ornamentPaint: Paint,
    calligraphyPaint: Paint,
    scratchRectF: RectF,
    scratchRect: Rect,
    scratchFontMetrics: Paint.FontMetrics,
    unclampedWidthFit: Boolean = false,
) {
    val prepared = prepareSurahHeaderBanner(
        banner = banner,
        yTopPx = yTopPx,
        lineHeightPx = lineHeightPx,
        xOriginPx = xOriginPx,
        pageWidthPx = pageWidthPx,
        hasLineAbove = hasLineAbove,
        density = density,
        ornamentTypeface = ornamentTypeface,
        calligraphyTypeface = calligraphyTypeface,
        fallbackArabicTypeface = fallbackArabicTypeface,
        ornamentPaint = ornamentPaint,
        calligraphyPaint = calligraphyPaint,
        scratchRect = scratchRect,
        scratchFontMetrics = scratchFontMetrics,
        unclampedWidthFit = unclampedWidthFit,
    )
    drawPreparedSurahHeaderBanner(
        canvas = canvas,
        prepared = prepared,
        dividerArgb = dividerArgb,
        nameArgb = nameArgb,
        calligraphyColorFilter = calligraphyColorFilter,
        ornamentPaint = ornamentPaint,
        calligraphyPaint = calligraphyPaint,
        scratchRectF = scratchRectF,
    )
}
