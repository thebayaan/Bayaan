package com.bayaan.nativeapp.ui.player

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.mushaf.drawPreparedSurahHeaderBanner
import com.bayaan.nativeapp.ui.mushaf.prepareSurahHeaderBanner
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Ornamental `SurahDivider` matching `develop-ref/components/player/v2/PlayerContent/QuranView/SurahDivider.tsx`
 * & A2 `VerseByVerseScreen.ReadingListSurahDivider`: `quran-common.ttf` cartouche (`U+E000`) +
 * calligraphic `surah-name-qcf.ttf` Surah title directly on `colors.background` (A4-V08).
 */
@Composable
internal fun SurahHeaderBlock(
    surah: SurahMeta,
    banner: FfiSurahBannerDescriptor?,
    onTap: () -> Unit,
    interaction: MutableInteractionSource,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val density = LocalDensity.current.density
    val ornamentTypeface = remember(context) { MushafFontLoader.loadSurahOrnamentTypeface(context) }
    val calligraphyTypeface = remember(context) { MushafFontLoader.loadSurahCalligraphyTypeface(context) }
    val basmalaTypeface = remember(context) { MushafFontLoader.loadBasmalaTypeface(context) }

    val ornamentPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            style = Paint.Style.FILL
            textAlign = Paint.Align.LEFT
        }
    }
    val calligraphyPaint = remember {
        Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            style = Paint.Style.FILL
            textAlign = Paint.Align.LEFT
        }
    }
    val scratchRectF = remember { RectF() }
    val scratchRect = remember { Rect() }
    val scratchFontMetrics = remember { Paint.FontMetrics() }

    val defaultTextArgb = colors.text.toArgb()
    val dividerArgb = colors.text(0.68f).toArgb()
    val calligraphyColorFilter = remember(defaultTextArgb) {
        PorterDuffColorFilter(defaultTextArgb, PorterDuff.Mode.SRC_IN)
    }

    val dividerChar = banner?.dividerFrameChar?.takeIf { it.isNotEmpty() } ?: "\uE000"
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxWidth()
            .testTag("player_quran_surah_header")
            .clickable(interactionSource = interaction, indication = null, onClick = onTap)
            .padding(horizontal = 4.dp, vertical = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (banner != null) {
            val canvasHeightDp = remember(ornamentTypeface, maxWidth, dividerChar, density) {
                if (ornamentTypeface == null) {
                    62.dp
                } else {
                    val measurePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                        typeface = ornamentTypeface
                        textSize = 100f
                    }
                    val refWidth = measurePaint.measureText(dividerChar)
                    val targetWidth = (maxWidth.value * density) * 0.96f
                    if (refWidth > 0f && targetWidth > 0f) {
                        val fitSize = 100f * (targetWidth / refWidth)
                        measurePaint.textSize = fitSize
                        val bounds = Rect()
                        measurePaint.getTextBounds(dividerChar, 0, dividerChar.length, bounds)
                        val visualH = (bounds.height().toFloat() * 0.85f)
                            .coerceIn(50f * density, 88f * density)
                        ((visualH + 6f * density) / density).dp
                    } else {
                        62.dp
                    }
                }
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(canvasHeightDp)
                    .semantics { contentDescription = surah.name }
                    .drawWithCache {
                        val preparedBanner = prepareSurahHeaderBanner(
                            banner = banner,
                            yTopPx = 0f,
                            lineHeightPx = size.height,
                            xOriginPx = 0f,
                            pageWidthPx = size.width,
                            hasLineAbove = false,
                            density = density,
                            ornamentTypeface = ornamentTypeface,
                            calligraphyTypeface = calligraphyTypeface,
                            fallbackArabicTypeface = basmalaTypeface,
                            ornamentPaint = ornamentPaint,
                            calligraphyPaint = calligraphyPaint,
                            scratchRect = scratchRect,
                            scratchFontMetrics = scratchFontMetrics,
                            unclampedWidthFit = true,
                        )
                        onDrawBehind {
                            drawIntoCanvas { composeCanvas ->
                                drawPreparedSurahHeaderBanner(
                                    canvas = composeCanvas.nativeCanvas,
                                    prepared = preparedBanner,
                                    dividerArgb = dividerArgb,
                                    nameArgb = defaultTextArgb,
                                    calligraphyColorFilter = calligraphyColorFilter,
                                    ornamentPaint = ornamentPaint,
                                    calligraphyPaint = calligraphyPaint,
                                    scratchRectF = scratchRectF,
                                )
                            }
                        }
                    },
            )
        } else {
            SurahCalligraphyLabel(
                surah = surah,
                textColor = colors.text,
                height = 46.dp,
                maxWidth = 240.dp,
                fallbackFontSizeSp = 30f,
            )
        }
    }
}
