package com.bayaan.nativeapp.ui.mushaf

import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Typeface as AndroidTypeface
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiReadingThemePreviewContent
import com.bayaan.core.ffi.FfiSurahBannerDescriptor
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.core.models.RevelationPlace
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.settings.resolveUnicodePreviewScript
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private const val DIVIDER_FRAME = "\uE000"

private class PreviewFonts(
    val surahName: String,
    val ornament: AndroidTypeface?,
    val calligraphy: AndroidTypeface?,
    val basmala: AndroidTypeface?,
)

/**
 * Surah An-Nas in [themeSpec]'s colours, with the rewayah's own words and basmala in the reader's
 * mushaf font (`ReadingThemeContent.tsx`), at the proportions of the Settings page's preview.
 */
@Composable
internal fun ReadingThemePreview(
    content: FfiReadingThemePreviewContent?,
    rewayah: RewayahId,
    script: MushafScript,
    themeSpec: ReadingThemeSpec,
    isTablet: Boolean,
    modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val density = LocalDensity.current.density
    val fonts by produceState<PreviewFonts?>(initialValue = null, context) {
        value = withContext(Dispatchers.IO) {
            PreviewFonts(
                surahName = runCatching { studioQcfSurahNameChar(114u) }.getOrNull().orEmpty(),
                ornament = runCatching { MushafFontLoader.loadSurahOrnamentTypeface(context) }.getOrNull(),
                calligraphy = runCatching { MushafFontLoader.loadSurahCalligraphyTypeface(context) }.getOrNull(),
                basmala = runCatching { MushafFontLoader.loadBasmalaTypeface(context) }.getOrNull(),
            )
        }
    }
    val quranFont = rememberMushafFontFamily(
        script = resolveUnicodePreviewScript(script),
        rewayah = rewayah,
        pageNumber = 604,
    )
    val scheherazadeFont = rememberScheherazadeFontFamily()
    val basmalaFont = remember(fonts, scheherazadeFont) { fonts?.basmala?.let { FontFamily(it) } ?: scheherazadeFont }

    Surface(
        shape = RoundedCornerShape(14.dp),
        color = themeSpec.background,
        border = BorderStroke(1.dp, themeSpec.text.copy(alpha = 0.12f)),
        modifier = modifier
            .fillMaxWidth()
            .testTag("reading_theme_preview"),
    ) {
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
            BoxWithConstraints(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(min = if (isTablet) 240.dp else 200.dp)
                    .padding(horizontal = 12.dp, vertical = 14.dp),
                contentAlignment = Alignment.Center,
            ) {
                val innerWidth = maxWidth.value.coerceAtLeast(240f)
                val scale = (innerWidth / 960f).coerceIn(0.24f, 0.70f)
                val verseSp = 48f * scale
                val basmalaSp = verseSp * 0.85f
                val bannerHeight = remember(fonts, innerWidth, density) {
                    bannerHeightDp(fonts?.ornament, innerWidth, density).dp
                }
                Column(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    SurahNasBanner(
                        fonts = fonts,
                        themeSpec = themeSpec,
                        density = density,
                        modifier = Modifier.fillMaxWidth().height(bannerHeight),
                    )
                    content?.basmala?.takeIf { it.isNotBlank() }?.let { basmala ->
                        Text(
                            text = basmala,
                            style = TextStyle(
                                fontFamily = basmalaFont,
                                fontSize = basmalaSp.sp,
                                lineHeight = (basmalaSp * 1.65f).sp,
                                color = themeSpec.text,
                                textAlign = TextAlign.Center,
                                fontFeatureSettings = if (fonts?.basmala != null) "'basm' 1" else null,
                            ),
                            modifier = Modifier.fillMaxWidth().padding(top = (30f * scale).dp),
                        )
                    }
                    content?.joinedVersesText?.takeIf { it.isNotBlank() }?.let { verses ->
                        Text(
                            text = verses,
                            style = TextStyle(
                                fontFamily = quranFont,
                                fontSize = verseSp.sp,
                                lineHeight = (verseSp * 1.8f).sp,
                                color = themeSpec.text,
                                textAlign = TextAlign.Center,
                            ),
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(top = (10f * scale).dp)
                                .testTag("reading_theme_surah_verses"),
                        )
                    }
                }
            }
        }
    }
}

private fun bannerHeightDp(ornament: AndroidTypeface?, widthDp: Float, density: Float): Float {
    if (ornament == null) return 44f
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = ornament
        textSize = 100f
    }
    val referenceWidth = paint.measureText(DIVIDER_FRAME)
    if (referenceWidth <= 0f) return 44f
    paint.textSize = 100f * (widthDp * density / referenceWidth)
    val bounds = Rect()
    paint.getTextBounds(DIVIDER_FRAME, 0, DIVIDER_FRAME.length, bounds)
    return (bounds.height() * 0.85f / density).coerceAtLeast(36f) + 4f
}

@Composable
private fun SurahNasBanner(
    fonts: PreviewFonts?,
    themeSpec: ReadingThemeSpec,
    density: Float,
    modifier: Modifier = Modifier,
) {
    val banner = remember(fonts) {
        FfiSurahBannerDescriptor(
            surahNumber = 114u,
            lineNumber = 1u,
            nameArabic = "الناس",
            nameArabicPrefixed = "سورة الناس",
            nameEnglish = "An-Nas",
            translatedNameEnglish = "Mankind",
            revelationPlace = RevelationPlace.MAKKAH,
            revelationLabelAr = "مكية",
            revelationLabelEn = "Makki",
            ayahCount = 6u,
            ayahCountLocalized = "6",
            bismillahPre = true,
            dividerFrameChar = DIVIDER_FRAME,
            qcfCalligraphyChar = fonts?.surahName.orEmpty(),
            v4IconLigature = "surah114",
            v4NameLigature = "surah114",
            rect = null,
        )
    }
    val ornamentPaint = remember { bannerPaint() }
    val calligraphyPaint = remember { bannerPaint() }
    val scratchRectF = remember { RectF() }
    val scratchRect = remember { Rect() }
    val scratchFontMetrics = remember { Paint.FontMetrics() }
    val nameArgb = themeSpec.text.toArgb()
    val nameFilter = remember(nameArgb) { PorterDuffColorFilter(nameArgb, PorterDuff.Mode.SRC_IN) }

    Canvas(modifier = modifier.testTag("reading_theme_surah_banner")) {
        drawIntoCanvas { canvas ->
            // The banner leaves a 4% margin of its page: widen the page so that it fills the card.
            val pageWidth = size.width / 0.96f
            drawSurahHeaderBanner(
                canvas = canvas.nativeCanvas,
                banner = banner,
                yTopPx = 0f,
                lineHeightPx = size.height,
                xOriginPx = (size.width - pageWidth) * 0.5f,
                pageWidthPx = pageWidth,
                hasLineAbove = false,
                dividerArgb = themeSpec.textSecondary.toArgb(),
                nameArgb = nameArgb,
                calligraphyColorFilter = nameFilter,
                density = density,
                ornamentTypeface = fonts?.ornament,
                calligraphyTypeface = fonts?.calligraphy,
                fallbackArabicTypeface = fonts?.basmala,
                ornamentPaint = ornamentPaint,
                calligraphyPaint = calligraphyPaint,
                scratchRectF = scratchRectF,
                scratchRect = scratchRect,
                scratchFontMetrics = scratchFontMetrics,
                unclampedWidthFit = true,
            )
        }
    }
}

private fun bannerPaint(): Paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
    style = Paint.Style.FILL
    textAlign = Paint.Align.LEFT
}
