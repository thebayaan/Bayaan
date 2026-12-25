package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.text.TextStyle
import java.util.Locale

/** Parses `#RRGGBB` or `#AARRGGBB` returned by Rust theme/mesh/playlist APIs into Compose [Color]. */
fun parseHexColor(hex: String, fallback: Color = Color(0xFF4F46E5)): Color {
    val clean = hex.trim().removePrefix("#")
    return runCatching {
        when (clean.length) {
            6 -> Color(0xFF000000L or clean.toLong(16))
            8 -> Color(clean.toLong(16))
            else -> fallback
        }
    }.getOrDefault(fallback)
}

/**
 * Four-blob radial mesh background ported 1:1 from `develop-ref/components/hero/SurahGradientMesh.tsx`,
 * fed strictly by Rust `BayaanEngine.meshPaletteForSurah(...)` / `meshPaletteForKey(...)`.
 */
@Composable
fun SurahGradientMesh(
    paletteHexColors: List<String>,
    isDark: Boolean,
    modifier: Modifier = Modifier,
) {
    val parsedColors = remember(paletteHexColors) {
        if (paletteHexColors.size >= 4) {
            paletteHexColors.take(4).map { parseHexColor(it) }
        } else {
            listOf(
                Color(0xFFE879F9),
                Color(0xFFA78BFA),
                Color(0xFF38BDF8),
                Color(0xFF34D399),
            )
        }
    }
    val mainAlpha = if (isDark) 0.12f else 0.15f
    val tertiaryAlpha = if (isDark) 0.08f else 0.10f
    val quaternaryAlpha = if (isDark) 0.06f else 0.08f

    Canvas(modifier = modifier) {
        val maxDim = maxOf(size.width, size.height)
        if (maxDim <= 0f) return@Canvas

        fun drawBlob(color: Color, cx: Float, cy: Float, radiusFraction: Float, alpha: Float) {
            val radius = (maxDim * radiusFraction).coerceAtLeast(1f)
            val center = Offset(size.width * cx, size.height * cy)
            drawRect(
                brush = Brush.radialGradient(
                    colorStops = arrayOf(
                        0f to color.copy(alpha = alpha),
                        1f to color.copy(alpha = 0f),
                    ),
                    center = center,
                    radius = radius,
                ),
            )
        }

        drawBlob(parsedColors[0], cx = 0.20f, cy = 0.30f, radiusFraction = 0.35f, alpha = mainAlpha)
        drawBlob(parsedColors[1], cx = 0.75f, cy = 0.70f, radiusFraction = 0.30f, alpha = mainAlpha)
        drawBlob(parsedColors[2], cx = 0.55f, cy = 0.20f, radiusFraction = 0.25f, alpha = tertiaryAlpha)
        drawBlob(parsedColors[3], cx = 0.35f, cy = 0.80f, radiusFraction = 0.20f, alpha = quaternaryAlpha)
    }
}

/** Exact `develop-ref/utils/gradientColors.ts:4-15` pool used by `SurahCard` divider (`A5A-R2-V02`). */
internal val SURAH_GRADIENT_COLORS: List<Color> = listOf(
    Color(0xFF7C3AED),
    Color(0xFF2563EB),
    Color(0xFF059669),
    Color(0xFFDC2626),
    Color(0xFFEA580C),
    Color(0xFF0891B2),
    Color(0xFFBE185D),
    Color(0xFF4F46E5),
    Color(0xFFB45309),
    Color(0xFF047857),
)

/** The two title gradient colors of [surahId] (`GradientText.tsx`), fixed per surah instead of random per launch. */
internal fun activeSurahTitleColors(surahId: Int): List<Color> = listOf(
    SURAH_GRADIENT_COLORS[surahId.mod(SURAH_GRADIENT_COLORS.size)],
    SURAH_GRADIENT_COLORS[(surahId + 4).mod(SURAH_GRADIENT_COLORS.size)],
)

/** The same two colors for the equalizer bars beside that title. */
internal fun activeSurahBarColors(surahId: Int): List<String> =
    activeSurahTitleColors(surahId).map { "#%06X".format(Locale.ROOT, it.toArgb() and 0xFFFFFF) }

/** [base] painted with the surah's own gradient. Pass `Color.Unspecified` as the text color with it. */
fun activeSurahTitleStyle(base: TextStyle, surahId: Int): TextStyle =
    base.copy(brush = Brush.horizontalGradient(activeSurahTitleColors(surahId)))
