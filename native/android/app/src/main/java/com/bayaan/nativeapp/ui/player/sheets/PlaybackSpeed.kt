package com.bayaan.nativeapp.ui.player.sheets

import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.player.formatDigits
import kotlin.math.roundToInt

/**
 * Pure playback-speed rules for the Speed sheet.
 *
 * Production (`PLAYBACK_SPEEDS`) offers 0.5x - 2x presets; the native sheet adds a fine
 * `0.05` slider between the same bounds. Verse playback also offers 0.25x ([PlaybackRates]), so a
 * player can be slower than the presets go, and the labels say so. All maths runs on integer hundredths so
 * `1.25f` / `0.85f` round-trip exactly (no `0.8500001f` drift).
 */
object PlaybackSpeed {
    const val MIN: Float = 0.5f
    const val MAX: Float = 2.0f
    const val DEFAULT: Float = 1.0f
    const val STEP: Float = 0.05f

    private const val MIN_HUNDREDTHS = 50
    private const val MAX_HUNDREDTHS = 200
    private const val STEP_HUNDREDTHS = 5

    /** Production presets, in display order. */
    val presets: List<Float> = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f)

    /** Number of discrete slider stops strictly between [MIN] and [MAX] (Compose `steps`). */
    const val SLIDER_STEPS: Int = (MAX_HUNDREDTHS - MIN_HUNDREDTHS) / STEP_HUNDREDTHS - 1

    /** Clamps into `0.5..2.0`; NaN falls back to [DEFAULT]. */
    fun clamp(value: Float): Float {
        if (value.isNaN()) return DEFAULT
        return value.coerceIn(MIN, MAX)
    }

    /** Clamps, then snaps onto the `0.05` grid (ties round up). */
    fun snap(value: Float): Float = toFloat(snapHundredths(value))

    /** One fine-tune step (`+/-0.05`) from [value]; always lands on the grid, within bounds. */
    fun nudge(value: Float, direction: Int): Float {
        val current = snapHundredths(value)
        val next = when {
            direction > 0 -> current + STEP_HUNDREDTHS
            direction < 0 -> current - STEP_HUNDREDTHS
            else -> current
        }
        return toFloat(next.coerceIn(MIN_HUNDREDTHS, MAX_HUNDREDTHS))
    }

    fun canNudge(value: Float, direction: Int): Boolean {
        val current = snapHundredths(value)
        return when {
            direction > 0 -> current < MAX_HUNDREDTHS
            direction < 0 -> current > MIN_HUNDREDTHS
            else -> false
        }
    }

    /** True when [value] (after snapping) is exactly one of the production presets. */
    fun isPreset(value: Float): Boolean {
        if (value.isNaN()) return false
        val h = (value * 100f).roundToInt()
        return presets.any { (it * 100f).roundToInt() == h }
    }

    /** Whether two speeds are the same at the displayed `0.01` resolution. */
    fun sameSpeed(a: Float, b: Float): Boolean {
        if (a.isNaN() || b.isNaN()) return false
        return (a * 100f).roundToInt() == (b * 100f).roundToInt()
    }

    /** Decimal separator for [language]: Arabic-script `٫`, comma languages `,`, else `.`. */
    fun decimalSeparator(language: LanguageCode): Char = when (language) {
        LanguageCode.AR, LanguageCode.FA -> '\u066B'
        LanguageCode.TR, LanguageCode.FR, LanguageCode.ES, LanguageCode.DE,
        LanguageCode.RU, LanguageCode.ID, LanguageCode.NL, LanguageCode.BS,
        LanguageCode.UZ,
        -> ','
        else -> '.'
    }

    /**
     * Label such as `1x`, `1.25x`, `0.25x`; digits use the language's [NumberingSystem] and the
     * separator follows [decimalSeparator] (Arabic: `١٫٢٥x`). A rate no player takes is clamped.
     */
    fun format(
        speed: Float,
        language: LanguageCode = LanguageCode.EN,
        suffix: String = "x",
    ): String {
        val playable = if (speed.isNaN()) DEFAULT else PlaybackRates.clamp(speed)
        val hundredths = (playable * 100f).roundToInt()
        val whole = hundredths / 100
        val fraction = hundredths % 100
        val numbering = language.numberingSystem
        return buildString {
            append(numbering.formatDigits(whole))
            if (fraction != 0) {
                append(decimalSeparator(language))
                val digits = if (fraction % 10 == 0) (fraction / 10).toString() else (if (fraction < 10) "0$fraction" else fraction.toString())
                for (ch in digits) append(numbering.digit(ch))
            }
            append(suffix)
        }
    }

    /** [format]'s number in the app language's own label (Arabic `١٫٢٥×`). */
    fun label(speed: Float, language: LanguageCode, strings: BayaanStrings): String {
        val number = format(speed, language, suffix = "")
        return strings.format("sheets:playbackSpeed.speed", mapOf("speed" to number), fallback = "${number}x")
    }

    private fun snapHundredths(value: Float): Int {
        val h = (clamp(value) * 100f).roundToInt()
        val snapped = ((h - MIN_HUNDREDTHS + STEP_HUNDREDTHS / 2) / STEP_HUNDREDTHS) * STEP_HUNDREDTHS + MIN_HUNDREDTHS
        return snapped.coerceIn(MIN_HUNDREDTHS, MAX_HUNDREDTHS)
    }

    private fun toFloat(hundredths: Int): Float = hundredths / 100f
}

/** Maps one ASCII digit into this numbering system via Rust `bayaan-i18n`. */
internal fun NumberingSystem.digit(ch: Char): Char =
    RustQuranMetadata.formatDigitChar(this, ch)
