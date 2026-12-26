package com.bayaan.nativeapp.ui.theme

import androidx.compose.runtime.Immutable
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Color
import com.bayaan.core.models.ReadingThemeDef

/**
 * Immutable Compose-stable reading theme specification hydrated directly from Rust
 * (`BayaanEngine.getReadingThemes()` / `ReadingThemeDef` — 7 light + 7 dark themes).
 *
 * Zero hardcoded 14-theme palette tables exist in Kotlin; Rust owns every canonical ID,
 * localization key (`nameKey`), light/dark pairing (`pairedThemeId`), and ARGB color token.
 */
@Immutable
data class ReadingThemeSpec(
    val id: String,
    val name: String,
    val nameKey: String,
    val isDark: Boolean,
    val pairedThemeId: String,
    val background: Color,
    val backgroundSecondary: Color,
    val text: Color,
    val textSecondary: Color,
    val card: Color,
    val accent: Color,
    val highlightTint: Color,
    val bookmarkTint: Color,
    val backgroundHex: String,
    val backgroundSecondaryHex: String,
    val textHex: String,
    val textSecondaryHex: String,
    val cardHex: String,
    val accentHex: String,
    val highlightTintHex: String,
    val bookmarkTintHex: String,
) {
    /** Display alias matching existing Compose UI consumers. */
    val displayName: String get() = name

    companion object {
        const val DEFAULT_LIGHT_ID: String = "default"
        const val DEFAULT_DARK_ID: String = "dark-default"

        /**
         * Minimal window-chrome placeholder used ONLY as the unmounted default value of
         * [LocalBayaanColors] before `BayaanTheme` receives the 14 Rust-hydrated themes.
         */
        val PreHydrationLight: ReadingThemeSpec = ReadingThemeSpec(
            id = DEFAULT_LIGHT_ID,
            name = "Cream",
            nameKey = "content:readingThemes.default",
            isDark = false,
            pairedThemeId = DEFAULT_DARK_ID,
            background = RootColors.LightBackground,
            backgroundSecondary = RootColors.LightBackground,
            text = RootColors.LightText,
            textSecondary = RootColors.LightSecondary,
            card = RootColors.LightBackground,
            accent = PrimaryAccent.Default.color,
            highlightTint = PrimaryAccent.Default.color.copy(alpha = 0.22f),
            bookmarkTint = BayaanSemantic.BookmarkHighlight,
            backgroundHex = "#f4f3ec",
            backgroundSecondaryHex = "#f4f3ec",
            textHex = "#1c1c1e",
            textSecondaryHex = "#5a5a5f",
            cardHex = "#f4f3ec",
            accentHex = "#2196f3",
            highlightTintHex = "#2196f3",
            bookmarkTintHex = "#40bebe",
        )

        /** Minimal dark window-chrome placeholder before Rust theme hydration. */
        val PreHydrationDark: ReadingThemeSpec = ReadingThemeSpec(
            id = DEFAULT_DARK_ID,
            name = "Navy",
            nameKey = "content:readingThemes.darkDefault",
            isDark = true,
            pairedThemeId = DEFAULT_LIGHT_ID,
            background = RootColors.DarkBackground,
            backgroundSecondary = RootColors.DarkBackground,
            text = RootColors.DarkText,
            textSecondary = RootColors.DarkSecondary,
            card = RootColors.DarkBackground,
            accent = PrimaryAccent.Default.color,
            highlightTint = PrimaryAccent.Default.color.copy(alpha = 0.22f),
            bookmarkTint = BayaanSemantic.BookmarkHighlight,
            backgroundHex = "#07121a",
            backgroundSecondaryHex = "#07121a",
            textHex = "#f2f2f7",
            textSecondaryHex = "#a1a1a6",
            cardHex = "#07121a",
            accentHex = "#2196f3",
            highlightTintHex = "#2196f3",
            bookmarkTintHex = "#40bebe",
        )

        /** Projects one canonical Rust [ReadingThemeDef] directly into Compose colors. */
        fun fromFfi(def: ReadingThemeDef): ReadingThemeSpec = ReadingThemeSpec(
            id = def.id,
            name = def.name,
            nameKey = def.nameKey,
            isDark = def.isDark,
            pairedThemeId = def.pairedThemeId,
            background = Color(def.backgroundArgb.toInt()),
            backgroundSecondary = Color(def.backgroundSecondaryArgb.toInt()),
            text = Color(def.textArgb.toInt()),
            textSecondary = Color(def.textSecondaryArgb.toInt()),
            card = Color(def.cardArgb.toInt()),
            accent = Color(def.accentArgb.toInt()),
            highlightTint = Color(def.highlightTintArgb.toInt()),
            bookmarkTint = parseHexColorOrDefault(def.bookmarkTintHex, BayaanSemantic.BookmarkHighlight),
            backgroundHex = def.backgroundHex,
            backgroundSecondaryHex = def.backgroundSecondaryHex,
            textHex = def.textHex,
            textSecondaryHex = def.textSecondaryHex,
            cardHex = def.cardHex,
            accentHex = def.accentHex,
            highlightTintHex = def.highlightTintHex,
            bookmarkTintHex = def.bookmarkTintHex,
        )

        private fun parseHexColorOrDefault(hex: String, fallback: Color): Color {
            val cleaned = hex.trim().removePrefix("#")
            val parsed = cleaned.toLongOrNull(16) ?: return fallback
            return when (cleaned.length) {
                6 -> rgb(parsed)
                8 -> Color(parsed.toInt())
                else -> fallback
            }
        }
    }
}

/**
 * Immutable registry of all 14 canonical Reading Themes (7 light + 7 dark) hydrated from
 * Rust `BayaanEngine.getReadingThemes()`.
 */
@Immutable
data class ReadingThemeCatalog(
    val all: List<ReadingThemeSpec>,
) {
    private val byIdMap: Map<String, ReadingThemeSpec> = all.associateBy { it.id }

    /** The 7 light reading themes in Rust canonical picker order. */
    val lightThemes: List<ReadingThemeSpec> = all.filter { !it.isDark }

    /** The 7 dark reading themes in Rust canonical picker order. */
    val darkThemes: List<ReadingThemeSpec> = all.filter { it.isDark }

    val isEmpty: Boolean get() = all.isEmpty()

    val defaultLight: ReadingThemeSpec
        get() = byIdMap[ReadingThemeSpec.DEFAULT_LIGHT_ID]
            ?: lightThemes.firstOrNull()
            ?: ReadingThemeSpec.PreHydrationLight

    val defaultDark: ReadingThemeSpec
        get() = byIdMap[ReadingThemeSpec.DEFAULT_DARK_ID]
            ?: darkThemes.firstOrNull()
            ?: ReadingThemeSpec.PreHydrationDark

    fun byId(id: String?): ReadingThemeSpec? =
        if (id.isNullOrBlank()) null else byIdMap[id]

    /** Returns the opposite-mode paired theme using Rust's authoritative `pairedThemeId`. */
    fun counterpartOf(theme: ReadingThemeSpec): ReadingThemeSpec =
        byIdMap[theme.pairedThemeId]
            ?: if (theme.isDark) defaultLight else defaultDark

    /**
     * Resolves the active [ReadingThemeSpec] from Rust `FfiAppSettingsSnapshot`
     * (`readingThemeId` for light mode, `darkReadingThemeId` for dark mode).
     */
    fun resolve(
        readingThemeId: String?,
        darkReadingThemeId: String?,
        wantDark: Boolean,
    ): ReadingThemeSpec {
        val candidate = if (wantDark) {
            byId(darkReadingThemeId) ?: byId(readingThemeId)?.let {
                if (it.isDark) it else counterpartOf(it)
            }
        } else {
            byId(readingThemeId) ?: byId(darkReadingThemeId)?.let {
                if (!it.isDark) it else counterpartOf(it)
            }
        }
        val resolved = candidate ?: if (wantDark) defaultDark else defaultLight
        return if (resolved.isDark == wantDark) resolved else counterpartOf(resolved)
    }

    /** Resolves a single theme ID coerced to [wantDark] via its Rust `pairedThemeId` counterpart. */
    fun resolveForMode(themeId: String?, wantDark: Boolean): ReadingThemeSpec {
        val base = byId(themeId) ?: if (wantDark) defaultDark else defaultLight
        return if (base.isDark == wantDark) base else counterpartOf(base)
    }

    companion object {
        val Empty: ReadingThemeCatalog = ReadingThemeCatalog(emptyList())

        fun fromFfi(definitions: List<ReadingThemeDef>): ReadingThemeCatalog =
            ReadingThemeCatalog(definitions.map(ReadingThemeSpec::fromFfi))
    }
}

val LocalReadingThemeCatalog = staticCompositionLocalOf { ReadingThemeCatalog.Empty }
