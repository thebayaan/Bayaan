package com.bayaan.nativeapp.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import com.bayaan.core.models.ReadingThemeDef

/**
 * Android port of production `theme.colors` + the helper functions that hang off the RN theme
 * (`groupedCardColor`, `groupedSeparatorColor`, `useFloatingPillStyle`, `readableAccent`).
 *
 * Reading themes hydrated from Rust (`BayaanEngine.getReadingThemes()`) override
 * `background / backgroundSecondary / text / textSecondary / card`; every other token comes
 * from the base light/dark scheme (RN `{...lightColors, ...readingColors}`).
 */
@Immutable
data class BayaanColors(
    val readingTheme: ReadingThemeSpec,
    val accentChoice: PrimaryAccent,
    val isDark: Boolean,
    val background: Color,
    val backgroundSecondary: Color,
    val text: Color,
    val textSecondary: Color,
    val textTertiary: Color,
    /** The raw user-chosen primary accent (`theme.colors.primary`). */
    val primary: Color,
    /** Secondary brand accent (`theme.colors.accent`). */
    val accent: Color,
    val tertiary: Color,
    val secondary: Color,
    val light: Color,
    val card: Color,
    val border: Color,
    val error: Color,
    val shadow: Color,
) {
    /** `text @ alpha`, the ubiquitous production ink tint (`Color(theme.colors.text).alpha(x)`). */
    fun text(alpha: Float): Color = text.copy(alpha = alpha)

    /** `textSecondary @ alpha`. */
    fun textSecondary(alpha: Float): Color = textSecondary.copy(alpha = alpha)

    /** Accent for **text** (WCAG >= 4.5 against [background]); see [readableAccent]. */
    val readablePrimary: Color
        get() = readableAccent(primary, text, listOf(background), TEXT_CONTRAST)

    /** Accent for **icons** (WCAG >= 3.0 against [background]). */
    val readablePrimaryIcon: Color
        get() = readableAccent(primary, text, listOf(background), ICON_CONTRAST)

    /** [readableAccent] against arbitrary opaque surfaces (e.g. a grouped card over the page). */
    fun readablePrimaryOn(backgrounds: List<Color>, contrast: Double = TEXT_CONTRAST): Color =
        readableAccent(primary, text, backgrounds, contrast)

    /** [readableAccent] against a single opaque surface. */
    fun readablePrimaryOn(background: Color, contrast: Double = TEXT_CONTRAST): Color =
        readableAccent(primary, text, listOf(background), contrast)

    /** Foreground colour (black/white) that reads on a fill of [primary]. */
    val onPrimary: Color
        get() = if (ColorMath.contrast(primary, Color.White) >= ColorMath.contrast(primary, Color.Black)) {
            Color.White
        } else {
            Color.Black
        }

    /** `groupedCardColor`: white in light mode, a soft white wash (7%) in dark. */
    val groupedCard: Color
        get() = if (isDark) Color.White.copy(alpha = 0.07f) else Color.White

    /** `groupedSeparatorColor`: hairline between a card's rows (text @ 14%). */
    val groupedSeparator: Color
        get() = text(0.14f)

    /** Section header ink above a grouped card (text @ 55%). */
    val groupedHeader: Color
        get() = text(0.55f)

    /** Verse-Actions-sheet card fill: light `text @ 5%`, dark `#ffffff @ 7%`. */
    val sheetCard: Color
        get() = if (isDark) Color.White.copy(alpha = 0.07f) else text(0.05f)

    /**
     * `useFloatingPillStyle` Android fill: solid white in light; the active reading-theme
     * background mixed 8% toward white in dark (`#050b10` -> `#191f23`).
     */
    val pillSurface: Color
        get() = if (isDark) ColorMath.mix(background, Color.White, 0.08f) else Color.White

    /** Frosted translucent backdrop of the Full Player header/controls overlay cards. */
    val frostedSurface: Color
        get() = if (isDark) {
            ColorMath.mix(background, Color.White, 0.08f).copy(alpha = 0.92f)
        } else {
            Color.White.copy(alpha = 0.88f)
        }

    /** Hairline border of the Full Player overlay cards (text @ 10%). */
    val hairline: Color
        get() = text(0.10f)

    companion object {
        /** Base light scheme (`lightColors`). */
        private val BaseLight = BaseScheme(
            textTertiary = rgb(0x48646b),
            accent = rgb(0x5645a1),
            tertiary = rgb(0x5645a1),
            secondary = rgb(0xf0f0f0),
            light = rgb(0xf4f4f4),
            border = rgb(0xa4a4a4),
            error = rgb(0xDC2626),
        )

        /** Base dark scheme (`darkColors`). */
        private val BaseDark = BaseScheme(
            textTertiary = rgb(0x888888),
            accent = rgb(0x00623a),
            tertiary = rgb(0xba5b37),
            secondary = rgb(0x1c1a1e),
            light = rgb(0x242326),
            border = rgb(0x332f38),
            error = rgb(0xEF4444),
        )

        /** Builds production `theme.colors` for a Rust-hydrated [ReadingThemeSpec] + primary accent. */
        fun of(
            readingTheme: ReadingThemeSpec = ReadingThemeSpec.PreHydrationLight,
            accent: PrimaryAccent = PrimaryAccent.Default,
        ): BayaanColors {
            val base = if (readingTheme.isDark) BaseDark else BaseLight
            return BayaanColors(
                readingTheme = readingTheme,
                accentChoice = accent,
                isDark = readingTheme.isDark,
                background = readingTheme.background,
                backgroundSecondary = readingTheme.backgroundSecondary,
                text = readingTheme.text,
                textSecondary = readingTheme.textSecondary,
                textTertiary = base.textTertiary,
                primary = accent.color,
                accent = base.accent,
                tertiary = base.tertiary,
                secondary = base.secondary,
                light = base.light,
                card = readingTheme.card,
                border = base.border,
                error = base.error,
                shadow = Color.Black,
            )
        }

        /** Convenience builder directly from Rust UniFFI [ReadingThemeDef]. */
        fun of(
            readingThemeDef: ReadingThemeDef,
            accent: PrimaryAccent = PrimaryAccent.Default,
        ): BayaanColors = of(ReadingThemeSpec.fromFfi(readingThemeDef), accent)
    }

    private class BaseScheme(
        val textTertiary: Color,
        val accent: Color,
        val tertiary: Color,
        val secondary: Color,
        val light: Color,
        val border: Color,
        val error: Color,
    )
}

/** Window background before theme hydration (`constants/rootColors.ts`). */
object RootColors {
    val LightBackground = rgb(0xf4f3ec)
    val LightText = rgb(0x1c1c1e)
    val LightSecondary = rgb(0x5a5a5f)
    val DarkBackground = rgb(0x07121a)
    val DarkText = rgb(0xf2f2f7)
    val DarkSecondary = rgb(0xa1a1a6)
}

val LocalBayaanColors = staticCompositionLocalOf { BayaanColors.of() }
