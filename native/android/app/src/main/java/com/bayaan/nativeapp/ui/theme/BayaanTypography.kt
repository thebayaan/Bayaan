package com.bayaan.nativeapp.ui.theme

import androidx.compose.material3.Typography
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiUiFontStrategy
import com.bayaan.nativeapp.core.model.LanguageCode

/** Which UI font family a language renders in (`i18n/languages.ts#uiFont`, Rust `FfiUiFontStrategy`). */
enum class UiFontStrategy {
    MANROPE,
    PLEX_SANS_ARABIC,
    SYSTEM;

    companion object {
        fun fromFfi(strategy: FfiUiFontStrategy): UiFontStrategy = when (strategy) {
            FfiUiFontStrategy.MANROPE -> MANROPE
            FfiUiFontStrategy.PLEX_SANS_ARABIC -> PLEX_SANS_ARABIC
            FfiUiFontStrategy.SYSTEM -> SYSTEM
        }
    }
}

/**
 * Pure per-language typography rules shared by [BayaanType] and unit tests.
 *
 * UI font files (Manrope & IBM Plex Sans Arabic) are loaded strictly from the single
 * canonical `assets/fonts/` / `bayaan_data/fonts/` source via [com.bayaan.nativeapp.i18n.LocaleFontProvider]
 * (zero duplicate `res/font/` TTF resources in the APK).
 */
object TypographyRules {
    /** Production base width for the `scale(size)` type scale. */
    const val BASE_WIDTH_DP = 375f

    /** `PHONE_SCALE_CAP` – tablets never inflate the theme typography. */
    const val PHONE_SCALE_CAP_DP = 430f

    fun uiFontStrategy(language: LanguageCode): UiFontStrategy = when (language) {
        LanguageCode.AR, LanguageCode.UR, LanguageCode.FA -> UiFontStrategy.PLEX_SANS_ARABIC
        LanguageCode.BN, LanguageCode.HI, LanguageCode.HA, LanguageCode.UZ, LanguageCode.ML, LanguageCode.TA ->
            UiFontStrategy.SYSTEM
        else -> UiFontStrategy.MANROPE
    }

    /** `scale(size) = (min(width, 430) / 375) * size`, expressed as the multiplier. */
    fun scaleFactor(screenWidthDp: Float): Float =
        (screenWidthDp.coerceAtMost(PHONE_SCALE_CAP_DP) / BASE_WIDTH_DP).coerceAtLeast(0.5f)

    /**
     * `NO_LETTER_SPACING_SCRIPTS` guardrail: `Arab / Beng / Deva / Taml / Mlym / Thaa` must always
     * receive `0.sp`; Latin/Cyrillic may use [requested].
     */
    fun letterSpacing(language: LanguageCode, requested: TextUnit): TextUnit =
        letterSpacing(language.allowsLetterSpacing, requested)

    /** Explicit script-safety guardrail driven directly by Rust `FfiLanguageConfig.allowsLetterSpacing`. */
    fun letterSpacing(allowsLetterSpacing: Boolean, requested: TextUnit): TextUnit =
        if (allowsLetterSpacing) requested else 0.sp
}

/**
 * Production type scale (`utils/themeUtils.ts#typography`) bound to a language's UI font and
 * letter-spacing rules. Heading 30 / subheading 18 / body 16 / medium 14 / small 12 / caption 10 /
 * arabic 20, scaled from a 375dp phone width and clamped for tablets.
 */
@Immutable
class BayaanType(
    val language: LanguageCode = LanguageCode.EN,
    val scale: Float = 1f,
    fontFamily: FontFamily? = null,
    val allowsLetterSpacing: Boolean = language.allowsLetterSpacing,
    val strategy: UiFontStrategy = TypographyRules.uiFontStrategy(language),
) {
    val family: FontFamily = fontFamily ?: FontFamily.SansSerif

    val headingSize: Float = 30f * scale
    val subheadingSize: Float = 18f * scale
    val bodySize: Float = 16f * scale
    val mediumSize: Float = 14f * scale
    val smallSize: Float = 12f * scale
    val captionSize: Float = 10f * scale
    val arabicSize: Float = 20f * scale

    /** Zero for non-spacing scripts, [requested] otherwise. */
    fun spacing(requested: TextUnit): TextUnit =
        TypographyRules.letterSpacing(allowsLetterSpacing, requested)

    /** Text style in the language's UI font at an explicit size (production uses fixed moderateScale sizes). */
    fun style(
        size: Float,
        weight: FontWeight = FontWeight.Normal,
        lineHeight: Float? = null,
        letterSpacing: TextUnit = 0.sp,
    ): TextStyle = TextStyle(
        fontFamily = family,
        fontSize = size.sp,
        fontWeight = weight,
        lineHeight = lineHeight?.sp ?: TextUnit.Unspecified,
        letterSpacing = spacing(letterSpacing),
    )

    val heading: TextStyle get() = style(headingSize, FontWeight.Bold)
    val subheading: TextStyle get() = style(subheadingSize, FontWeight.Bold)
    val body: TextStyle get() = style(bodySize, FontWeight.Normal)
    val medium: TextStyle get() = style(mediumSize, FontWeight.SemiBold)
    val small: TextStyle get() = style(smallSize, FontWeight.Normal)
    val smallSemiBold: TextStyle get() = style(smallSize, FontWeight.SemiBold)
    val caption: TextStyle get() = style(captionSize, FontWeight.Medium)

    /** Tab-bar label (`10sp`, SemiBold active / Medium inactive). */
    fun tabLabel(active: Boolean): TextStyle =
        style(10f, if (active) FontWeight.SemiBold else FontWeight.Medium)

    /** Material typography derived from the production scale so M3 widgets never drift to Roboto. */
    fun toMaterialTypography(): Typography = Typography(
        displaySmall = style(headingSize, FontWeight.Bold),
        headlineMedium = style(headingSize, FontWeight.Bold),
        headlineSmall = style(subheadingSize + 2f, FontWeight.Bold),
        titleLarge = style(subheadingSize, FontWeight.Bold),
        titleMedium = style(bodySize, FontWeight.SemiBold),
        titleSmall = style(mediumSize, FontWeight.SemiBold),
        bodyLarge = style(bodySize, FontWeight.Normal),
        bodyMedium = style(mediumSize, FontWeight.Normal),
        bodySmall = style(smallSize, FontWeight.Normal),
        labelLarge = style(mediumSize, FontWeight.SemiBold),
        labelMedium = style(smallSize, FontWeight.SemiBold),
        labelSmall = style(captionSize, FontWeight.Medium),
    )
}

val LocalBayaanType = staticCompositionLocalOf { BayaanType() }
