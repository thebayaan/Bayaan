package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiBasmalaMarker
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.RealDensity
import com.bayaan.nativeapp.ui.theme.verticalDp

/** The surahs a page is named after: those that open on it, else the one it continues. */
internal fun List<VerseByVerseDisplayEntry>.pageLabelSurahs(): List<Int> =
    filterIsInstance<VerseByVerseDisplayEntry.SurahHeader>()
        .map { it.banner.surahNumber.toInt() }
        .distinct()
        .ifEmpty { listOfNotNull(firstNotNullOfOrNull { (it as? VerseByVerseDisplayEntry.VerseRow)?.verseKey?.surah }) }

/** The surah and juz line at the top of a page (`ReadingPageView.tsx`). */
@Composable
internal fun ReadingListPageLabels(
    entries: List<VerseByVerseDisplayEntry>,
    pageNumber: Int,
    themeSpec: ReadingThemeSpec,
) {
    val strings = LocalBayaanStrings.current
    // RN writes this line in true sizes; in the reader its bar covers it.
    RealDensity {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(start = 4.dp, end = 4.dp, bottom = 8.dp),
            horizontalArrangement = Arrangement.SpaceBetween,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = entries.pageLabelSurahs().joinToString(" \u00B7 ") { localizedSurahName(strings, it) },
                fontSize = 12.sp,
                color = themeSpec.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.weight(1f, fill = false),
            )
            Text(
                text = strings.juzLabel(RustQuranMetadata.juzForPage(pageNumber)),
                fontSize = 12.sp,
                color = themeSpec.textSecondary,
                maxLines = 1,
            )
        }
    }
}

/**
 * Exact `develop-ref` `SurahDivider.tsx`: ornamental `quran-common.ttf` cartouche (`U+E000`) +
 * calligraphic `surah-name-qcf.ttf` Surah title + optional centered Basmala directly on `pageBg`
 * with zero card border and zero English metadata block.
 */
@Composable
internal fun ReadingListSurahDivider(
    banner: FfiSurahBannerDescriptor,
    basmala: FfiBasmalaMarker?,
    themeSpec: ReadingThemeSpec,
    arabicFont: FontFamily,
    arabicTextWeight: MushafTextWeight,
    allahNameColor: Color?,
    isBasmalaRecited: Boolean,
) {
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

    val defaultTextArgb = themeSpec.text.toArgb()
    val dividerArgb = themeSpec.textSecondary.toArgb()
    val calligraphyColorFilter = remember(defaultTextArgb) {
        PorterDuffColorFilter(defaultTextArgb, PorterDuff.Mode.SRC_IN)
    }

    val hasBasmala = basmala != null && basmala.text.isNotBlank()
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = verticalDp(4f), bottom = if (hasBasmala) 0.dp else verticalDp(4f)),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val dividerChar = banner.dividerFrameChar.takeIf { it.isNotEmpty() } ?: "\uE000"
        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            // As high as the ornament's font at the size that fills the width (`SurahDivider.tsx`).
            val canvasHeightDp = remember(ornamentTypeface, maxWidth, dividerChar, density) {
                val measurePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    typeface = ornamentTypeface
                    textSize = 100f
                }
                val refWidth = measurePaint.measureText(dividerChar)
                if (ornamentTypeface == null || refWidth <= 0f) {
                    66.dp
                } else {
                    measurePaint.textSize = 100f * (maxWidth.value * density) / refWidth
                    val metrics = measurePaint.fontMetrics
                    ((metrics.descent - metrics.ascent) / density).dp
                }
            }

            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(canvasHeightDp)
                    .drawWithCache {
                        // This fit leaves 4% free, RN's frame fills the width.
                        val fitWidth = size.width / 0.96f
                        val preparedBanner = prepareSurahHeaderBanner(
                            banner = banner,
                            yTopPx = 0f,
                            lineHeightPx = size.height,
                            xOriginPx = (size.width - fitWidth) / 2f,
                            pageWidthPx = fitWidth,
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
        }

        if (basmala != null && basmala.text.isNotBlank()) {
            Spacer(modifier = Modifier.height(verticalDp(4f)))
            MushafBasmalaText(
                text = basmala.text,
                fontFamily = arabicFont,
                fontSizeSp = 26f,
                textColor = themeSpec.text,
                textWeight = arabicTextWeight,
                allahNameColor = allahNameColor,
                modifier = Modifier
                    .background(
                        color = if (isBasmalaRecited) themeSpec.activeVerseFill else Color.Transparent,
                        shape = RoundedCornerShape(8.dp),
                    )
                    .semantics { if (isBasmalaRecited) selected = true }
                    .testTag("reading_list_basmala_${banner.surahNumber}")
                    .padding(start = 12.dp, end = 12.dp, top = 10.dp, bottom = 8.dp),
            )
        }
    }
}
