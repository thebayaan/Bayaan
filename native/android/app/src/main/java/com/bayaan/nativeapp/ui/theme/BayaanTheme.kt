package com.bayaan.nativeapp.ui.theme

import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.LayoutDirection
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafThemeMode
import com.bayaan.nativeapp.i18n.LocalBayaanFontFamily
import com.bayaan.nativeapp.i18n.LocalLanguageDescriptor

/**
 * Color tokens for the hardware-accelerated Mushaf canvas, derived from the active
 * Rust-hydrated [ReadingThemeSpec] (all 14 canonical themes) rather than a hardcoded Kotlin table.
 */
@Immutable
data class MushafPalette(
    val pageBackground: Color,
    val pageBorder: Color,
    val inkPrimary: Color,
    val inkSecondary: Color,
    val surahBannerFill: Color,
    val surahBannerBorder: Color,
    val ayahOrnament: Color,
    val activeVerseHighlight: Color,
    val selectedVerseHighlight: Color,
    val userHighlightDefault: Color,
    val basmalaColor: Color,
    val bookmarkHighlight: Color = BayaanSemantic.BookmarkHighlight,
    val isDark: Boolean = false,
)

/** Builds the Mushaf palette for production colours. */
fun mushafPaletteFor(colors: BayaanColors): MushafPalette = MushafPalette(
    pageBackground = colors.background,
    pageBorder = ColorMath.over(colors.text(0.12f), colors.background),
    inkPrimary = colors.text,
    inkSecondary = colors.textSecondary,
    surahBannerFill = colors.backgroundSecondary,
    surahBannerBorder = colors.textSecondary,
    ayahOrnament = colors.textSecondary,
    activeVerseHighlight = colors.primary.copy(alpha = 0.22f),
    selectedVerseHighlight = colors.primary.copy(alpha = 0.28f),
    userHighlightDefault = BayaanSemantic.HighlightYellow,
    basmalaColor = colors.text,
    bookmarkHighlight = colors.readingTheme.bookmarkTint,
    isDark = colors.isDark,
)

fun mushafPaletteFor(readingTheme: ReadingThemeSpec): MushafPalette =
    mushafPaletteFor(BayaanColors.of(readingTheme))

/** Maps legacy 4-mode preference into a Rust-hydrated [ReadingThemeCatalog] entry. */
fun MushafThemeMode.resolveIn(catalog: ReadingThemeCatalog): ReadingThemeSpec = when (this) {
    MushafThemeMode.LIGHT -> catalog.byId("default") ?: catalog.defaultLight
    MushafThemeMode.DARK -> catalog.byId("dark-default") ?: catalog.defaultDark
    MushafThemeMode.SEPIA -> catalog.byId("parchment") ?: catalog.defaultLight
    MushafThemeMode.PARCHMENT -> catalog.byId("default") ?: catalog.defaultLight
}

val LocalMushafPalette = staticCompositionLocalOf { mushafPaletteFor(BayaanColors.of()) }

/** Composable accessors for the production theme. */
object BayaanThemeTokens {
    val mushafPalette: MushafPalette
        @Composable
        @ReadOnlyComposable
        get() = LocalMushafPalette.current

    val colors: BayaanColors
        @Composable
        @ReadOnlyComposable
        get() = LocalBayaanColors.current

    val type: BayaanType
        @Composable
        @ReadOnlyComposable
        get() = LocalBayaanType.current

    val readingThemes: ReadingThemeCatalog
        @Composable
        @ReadOnlyComposable
        get() = LocalReadingThemeCatalog.current
}

/** Short alias used by screens: `Bayaan.colors.text`, `Bayaan.type.body`. */
object Bayaan {
    val colors: BayaanColors
        @Composable
        @ReadOnlyComposable
        get() = LocalBayaanColors.current

    val type: BayaanType
        @Composable
        @ReadOnlyComposable
        get() = LocalBayaanType.current

    val readingThemes: ReadingThemeCatalog
        @Composable
        @ReadOnlyComposable
        get() = LocalReadingThemeCatalog.current
}

/** Maps production tokens onto a Material 3 scheme so stock M3 widgets inherit the exact palette. */
fun materialColorSchemeFor(c: BayaanColors): ColorScheme {
    val primaryContainer = ColorMath.mix(c.background, c.primary, 0.18f)
    val container = c.backgroundSecondary
    return if (c.isDark) {
        darkColorScheme(
            primary = c.primary,
            onPrimary = c.onPrimary,
            primaryContainer = primaryContainer,
            onPrimaryContainer = c.text,
            secondary = c.accent,
            onSecondary = Color.White,
            tertiary = c.tertiary,
            onTertiary = Color.White,
            background = c.background,
            onBackground = c.text,
            surface = c.background,
            onSurface = c.text,
            surfaceVariant = c.backgroundSecondary,
            onSurfaceVariant = c.textSecondary,
            surfaceTint = c.primary,
            outline = c.text(0.30f),
            outlineVariant = c.groupedSeparator,
            error = c.error,
            surfaceContainerLowest = c.background,
            surfaceContainerLow = c.background,
            surfaceContainer = container,
            surfaceContainerHigh = container,
            surfaceContainerHighest = container,
        )
    } else {
        lightColorScheme(
            primary = c.primary,
            onPrimary = c.onPrimary,
            primaryContainer = primaryContainer,
            onPrimaryContainer = c.text,
            secondary = c.accent,
            onSecondary = Color.White,
            tertiary = c.tertiary,
            onTertiary = Color.White,
            background = c.background,
            onBackground = c.text,
            surface = c.background,
            onSurface = c.text,
            surfaceVariant = c.backgroundSecondary,
            onSurfaceVariant = c.textSecondary,
            surfaceTint = c.primary,
            outline = c.text(0.30f),
            outlineVariant = c.groupedSeparator,
            error = c.error,
            surfaceContainerLowest = Color.White,
            surfaceContainerLow = c.background,
            surfaceContainer = container,
            surfaceContainerHigh = container,
            surfaceContainerHighest = container,
        )
    }
}

/**
 * Exact production Bayaan theme hydrated from Rust `getReadingThemes()` (14 themes),
 * primary accent, per-language typography from [LocalBayaanFontFamily] / [fontFamily],
 * and Rust-driven `allowsLetterSpacing` / RTL rules.
 */
@Composable
fun BayaanTheme(
    readingTheme: ReadingThemeSpec,
    accent: PrimaryAccent = PrimaryAccent.Default,
    language: LanguageCode = LanguageCode.EN,
    themeCatalog: ReadingThemeCatalog = LocalReadingThemeCatalog.current,
    fontFamily: FontFamily? = null,
    content: @Composable () -> Unit,
) {
    val resolvedFontFamily = fontFamily ?: LocalBayaanFontFamily.current
    val descriptor = LocalLanguageDescriptor.current
    val allowsLetterSpacing = if (descriptor?.code == language) {
        descriptor.allowsLetterSpacing
    } else {
        language.allowsLetterSpacing
    }
    val fontStrategy = if (descriptor?.code == language) {
        descriptor.uiFontStrategy
    } else {
        TypographyRules.uiFontStrategy(language)
    }

    val colors = remember(readingTheme, accent) { BayaanColors.of(readingTheme, accent) }
    val widthDp = LocalConfiguration.current.screenWidthDp.toFloat()
    val uiScale = currentUiScale
    val type = remember(language, widthDp, uiScale, resolvedFontFamily, allowsLetterSpacing, fontStrategy) {
        BayaanType(
            language = language,
            // `styles/theme.ts` has a rule of its own for these sizes, which replaces the general one.
            scale = TypographyRules.scaleFactor(widthDp) / uiScale,
            fontFamily = resolvedFontFamily,
            allowsLetterSpacing = allowsLetterSpacing,
            strategy = fontStrategy,
        )
    }
    val materialScheme = remember(colors) { materialColorSchemeFor(colors) }
    val materialTypography = remember(type) { type.toMaterialTypography() }
    val mushafPalette = remember(colors) { mushafPaletteFor(colors) }
    val layoutDirection = if (language.isRtl) LayoutDirection.Rtl else LayoutDirection.Ltr

    CompositionLocalProvider(
        LocalBayaanColors provides colors,
        LocalBayaanType provides type,
        LocalMushafPalette provides mushafPalette,
        LocalReadingThemeCatalog provides themeCatalog,
        LocalLayoutDirection provides layoutDirection,
        LocalContentColor provides colors.text,
    ) {
        MaterialTheme(
            colorScheme = materialScheme,
            typography = materialTypography,
        ) {
            ProvideTextStyle(
                value = materialTypography.bodyLarge,
                content = content,
            )
        }
    }
}

/** Convenience entry point accepting a Rust UniFFI [ReadingThemeDef] directly. */
@Composable
fun BayaanTheme(
    readingThemeDef: ReadingThemeDef,
    accent: PrimaryAccent = PrimaryAccent.Default,
    language: LanguageCode = LanguageCode.EN,
    themeCatalog: ReadingThemeCatalog = LocalReadingThemeCatalog.current,
    fontFamily: FontFamily? = null,
    content: @Composable () -> Unit,
) {
    val spec = remember(readingThemeDef) { ReadingThemeSpec.fromFfi(readingThemeDef) }
    BayaanTheme(
        readingTheme = spec,
        accent = accent,
        language = language,
        themeCatalog = themeCatalog,
        fontFamily = fontFamily,
        content = content,
    )
}

/** Compatibility entry point for the legacy 4-mode [MushafThemeMode] preference. */
@Composable
fun BayaanTheme(
    themeMode: MushafThemeMode = MushafThemeMode.PARCHMENT,
    language: LanguageCode = LanguageCode.EN,
    themeCatalog: ReadingThemeCatalog = LocalReadingThemeCatalog.current,
    fontFamily: FontFamily? = null,
    content: @Composable () -> Unit,
) {
    BayaanTheme(
        readingTheme = themeMode.resolveIn(themeCatalog),
        accent = PrimaryAccent.Default,
        language = language,
        themeCatalog = themeCatalog,
        fontFamily = fontFamily,
        content = content,
    )
}
