package com.bayaan.nativeapp.ui.mushaf

import android.content.Context
import android.graphics.Canvas as AndroidCanvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.Rect
import android.graphics.Typeface as AndroidTypeface
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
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
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.LineHeightStyle
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextGeometricTransform
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiReadingThemePreviewContent
import com.bayaan.core.ffi.studioQcfSurahNameChar
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.settings.resolveUnicodePreviewScript
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

private const val DIVIDER_FRAME = "\uE000"

/** A line of the frame font at the size that spans a width: 1024 units high for 8240 wide. */
private const val DIVIDER_HEIGHT_PER_WIDTH = 1024f / 8240f

/** Ascender, descender and line gap of the DigitalKhatt fonts, the line React Native gives them. */
private const val QURAN_LINE_EM = 2.4f

internal class PreviewFonts(
    val surahName: String,
    val ornament: AndroidTypeface?,
    val calligraphy: AndroidTypeface?,
)

internal fun loadPreviewFonts(context: Context): PreviewFonts = PreviewFonts(
    surahName = runCatching { studioQcfSurahNameChar(114u) }.getOrNull().orEmpty(),
    ornament = runCatching { MushafFontLoader.loadSurahOrnamentTypeface(context) }.getOrNull(),
    calligraphy = runCatching { MushafFontLoader.loadSurahCalligraphyTypeface(context) }.getOrNull(),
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
    val fonts by produceState<PreviewFonts?>(initialValue = null, context) {
        value = withContext(Dispatchers.IO) { loadPreviewFonts(context) }
    }
    val quranFont = rememberMushafFontFamily(
        script = resolveUnicodePreviewScript(script),
        rewayah = rewayah,
        pageNumber = 604,
    )

    Surface(
        shape = RoundedCornerShape(14.dp),
        color = themeSpec.background,
        border = BorderStroke(1.dp, themeSpec.text.copy(alpha = 0.12f)),
        modifier = modifier
            .fillMaxWidth()
            .testTag("reading_theme_preview"),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = if (isTablet) 240.dp else 200.dp)
                .padding(horizontal = 12.dp, vertical = 10.dp),
            contentAlignment = Alignment.Center,
        ) {
            SurahNasMiniature(content, fonts, themeSpec, quranFont)
        }
    }
}

/** A miniature of the page: sized from the width alone, not the system font size. */
@Composable
internal fun SurahNasMiniature(
    content: FfiReadingThemePreviewContent?,
    fonts: PreviewFonts?,
    themeSpec: ReadingThemeSpec,
    quranFont: FontFamily,
) {
    val density = LocalDensity.current.density
    CompositionLocalProvider(
        LocalLayoutDirection provides LayoutDirection.Rtl,
        LocalDensity provides Density(density, fontScale = 1f),
    ) {
        BoxWithConstraints(modifier = Modifier.fillMaxWidth()) {
            val innerWidth = maxWidth.value.coerceAtLeast(240f)
            val scale = (innerWidth / 960f).coerceIn(0.24f, 0.70f)
            val verseSp = 48f * scale
            val basmalaSp = verseSp * 0.85f
            Column(
                modifier = Modifier.fillMaxWidth(),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                SurahNasBanner(
                    fonts = fonts,
                    themeSpec = themeSpec,
                    modifier = Modifier.fillMaxWidth().height((innerWidth * DIVIDER_HEIGHT_PER_WIDTH).dp),
                )
                content?.basmala?.takeIf { it.isNotBlank() }?.let { basmala ->
                    Spacer(Modifier.height((30f * scale).dp))
                    Text(
                        text = basmala,
                        style = quranStyle(quranFont, basmalaSp, themeSpec).copy(fontFeatureSettings = "'basm' 1"),
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
                content?.joinedVersesText?.takeIf { it.isNotBlank() }?.let { verses ->
                    Spacer(Modifier.height((10f * scale).dp))
                    Text(
                        text = ayahSpaced(verses),
                        style = quranStyle(quranFont, verseSp, themeSpec),
                        modifier = Modifier
                            .fillMaxWidth()
                            .testTag("reading_theme_surah_verses"),
                    )
                }
            }
        }
    }
}

private fun quranStyle(font: FontFamily, sizeSp: Float, themeSpec: ReadingThemeSpec): TextStyle = TextStyle(
    fontFamily = font,
    fontSize = sizeSp.sp,
    lineHeight = (sizeSp * QURAN_LINE_EM).sp,
    lineHeightStyle = LineHeightStyle(LineHeightStyle.Alignment.Center, LineHeightStyle.Trim.None),
    color = themeSpec.text,
    textAlign = TextAlign.Center,
)

/**
 * Twice the space on both sides of each verse number, as React Native's preview sets them. Only the
 * drawing is widened, the text is unchanged.
 */
private fun ayahSpaced(text: String): AnnotatedString = buildAnnotatedString {
    append(text)
    val digits = '\u0660'..'\u0669'
    val wide = SpanStyle(textGeometricTransform = TextGeometricTransform(scaleX = 2f))
    text.forEachIndexed { index, char ->
        if (char != ' ') return@forEachIndexed
        val before = text.getOrElse(index - 1) { ' ' }
        val after = text.getOrElse(index + 1) { ' ' }
        if (before in digits || after in digits || after == '\u06DD') addStyle(wide, index, index + 1)
    }
}

@Composable
private fun SurahNasBanner(
    fonts: PreviewFonts?,
    themeSpec: ReadingThemeSpec,
    modifier: Modifier = Modifier,
) {
    val ornamentPaint = remember { bannerPaint() }
    val namePaint = remember { bannerPaint() }
    val bounds = remember { Rect() }
    val frameArgb = themeSpec.textSecondary.toArgb()
    val nameArgb = themeSpec.text.toArgb()
    val nameFilter = remember(nameArgb) { PorterDuffColorFilter(nameArgb, PorterDuff.Mode.SRC_IN) }

    // The frame keeps its own proportions here; a mushaf page squashes it to 0.85.
    Canvas(modifier = modifier.testTag("reading_theme_surah_banner")) {
        drawIntoCanvas { canvas ->
            val loaded = fonts ?: return@drawIntoCanvas
            ornamentPaint.typeface = loaded.ornament ?: return@drawIntoCanvas
            ornamentPaint.textSize = 100f
            val referenceWidth = ornamentPaint.measureText(DIVIDER_FRAME)
            if (referenceWidth <= 0f) return@drawIntoCanvas
            val frameSize = 100f * size.width / referenceWidth
            ornamentPaint.textSize = frameSize
            ornamentPaint.color = frameArgb
            canvas.nativeCanvas.drawInkCentred(DIVIDER_FRAME, size.width / 2f, size.height / 2f, ornamentPaint, bounds)

            namePaint.typeface = loaded.calligraphy ?: return@drawIntoCanvas
            namePaint.textSize = frameSize * 0.4f
            namePaint.color = nameArgb
            namePaint.colorFilter = nameFilter
            canvas.nativeCanvas.drawInkCentred(loaded.surahName, size.width / 2f, size.height / 2f, namePaint, bounds)
        }
    }
}

private fun AndroidCanvas.drawInkCentred(text: String, x: Float, y: Float, paint: Paint, bounds: Rect) {
    paint.getTextBounds(text, 0, text.length, bounds)
    drawText(text, x - bounds.exactCenterX(), y - bounds.exactCenterY(), paint)
}

private fun bannerPaint(): Paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
    style = Paint.Style.FILL
    textAlign = Paint.Align.LEFT
}
