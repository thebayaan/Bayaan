package com.bayaan.nativeapp.ui.theme

import androidx.compose.ui.graphics.Color
import kotlin.math.pow
import kotlin.math.roundToInt

/** Opaque sRGB color from a 24-bit `0xRRGGBB` literal. */
internal fun rgb(hex: Long): Color = Color(0xFF000000L or (hex and 0xFFFFFFL))

/**
 * Pure-Kotlin colour math mirroring the npm `color` package used by production Bayaan
 * (`mix`, `contrast`, `alpha`) so [readableAccent] and the floating pill fills match 1:1.
 */
object ColorMath {
    /** `color.mix(other, weight)` – linear sRGB blend, channels rounded to 8-bit like `Color#hex()`. */
    fun mix(base: Color, other: Color, weight: Float): Color {
        val w = weight.coerceIn(0f, 1f)
        fun channel(a: Float, b: Float): Float {
            val a8 = (a * 255f)
            val b8 = (b * 255f)
            return (a8 * (1f - w) + b8 * w).roundToInt().coerceIn(0, 255) / 255f
        }
        return Color(
            red = channel(base.red, other.red),
            green = channel(base.green, other.green),
            blue = channel(base.blue, other.blue),
            alpha = 1f,
        )
    }

    /** Composites [foreground] (with its own alpha) over an opaque [background]. */
    fun over(foreground: Color, background: Color): Color {
        val a = foreground.alpha
        return Color(
            red = foreground.red * a + background.red * (1f - a),
            green = foreground.green * a + background.green * (1f - a),
            blue = foreground.blue * a + background.blue * (1f - a),
            alpha = 1f,
        )
    }

    private fun linear(channel: Float): Double {
        val c = channel.toDouble()
        return if (c <= 0.03928) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)
    }

    /** WCAG relative luminance of an sRGB colour. */
    fun luminance(color: Color): Double =
        0.2126 * linear(color.red) + 0.7152 * linear(color.green) + 0.0722 * linear(color.blue)

    /** WCAG contrast ratio (1..21) between two opaque colours. */
    fun contrast(a: Color, b: Color): Double {
        val la = luminance(a)
        val lb = luminance(b)
        val hi = maxOf(la, lb)
        val lo = minOf(la, lb)
        return (hi + 0.05) / (lo + 0.05)
    }

    /** `#rrggbb` upper-case hex string (alpha ignored). */
    fun toHex(color: Color): String {
        fun two(v: Float): String = (v * 255f).roundToInt().coerceIn(0, 255).toString(16).padStart(2, '0')
        return "#" + (two(color.red) + two(color.green) + two(color.blue)).uppercase()
    }
}

/** Number of steps [readableAccent] takes while mixing the accent toward the text colour. */
const val ACCENT_STEPS = 20

/** WCAG AA contrast for text below 18pt. */
const val TEXT_CONTRAST = 4.5

/** WCAG contrast for icons / large glyphs. */
const val ICON_CONTRAST = 3.0

/**
 * Port of `utils/themeUtils.ts#readableAccent`: returns [primary] unchanged when it reaches
 * [contrast] on every one of [backgrounds]; otherwise mixes it toward [text] in steps of
 * `1 / ACCENT_STEPS` until it does (falling back to [text]).
 */
fun readableAccent(
    primary: Color,
    text: Color,
    backgrounds: List<Color>,
    contrast: Double = TEXT_CONTRAST,
): Color {
    fun reads(candidate: Color): Boolean =
        backgrounds.all { ColorMath.contrast(candidate, it) >= contrast }
    if (reads(primary)) return primary
    for (step in 1 until ACCENT_STEPS) {
        val mixed = ColorMath.mix(primary, text, step.toFloat() / ACCENT_STEPS.toFloat())
        if (reads(mixed)) return mixed
    }
    return text
}
