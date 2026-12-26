package com.bayaan.nativeapp.ui.settings

import androidx.compose.runtime.Immutable
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.core.models.ReadingThemeDef
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.ui.theme.PrimaryAccent
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec

enum class AppearanceMode(val label: String, val rustWireValue: String) {
    SYSTEM("System", "system"),
    LIGHT("Light", "light"),
    DARK("Dark", "dark");

    companion object {
        fun fromRaw(raw: String?): AppearanceMode? =
            when (raw?.trim()?.trim('"')?.trim()?.lowercase()) {
                "system" -> SYSTEM
                "light" -> LIGHT
                "dark" -> DARK
                else -> null
            }
    }
}

/** Canonical 4 `origin/develop` Allah-name highlight colors (`constants/mushafAllahHighlight.ts`). */
enum class AllahHighlight(
    val label: String,
    val hex: Long?,
    val ffiColor: AllahNameHighlightColor?,
) {
    OFF("Off", null, null),
    GOLD("Gold", 0xFFA86A00, AllahNameHighlightColor.GOLD),
    EMERALD("Emerald", 0xFF1E7E4E, AllahNameHighlightColor.EMERALD),
    BLUE("Blue", 0xFF2B6CB0, AllahNameHighlightColor.BLUE),
    ROSE("Rose", 0xFFC53060, AllahNameHighlightColor.ROSE);

    companion object {
        fun fromFfi(color: AllahNameHighlightColor?): AllahHighlight = when (color) {
            null -> OFF
            AllahNameHighlightColor.GOLD -> GOLD
            AllahNameHighlightColor.EMERALD -> EMERALD
            AllahNameHighlightColor.BLUE -> BLUE
            AllahNameHighlightColor.ROSE -> ROSE
        }
    }
}

enum class StreamingQuality(val label: String) {
    AUTO("Auto"),
    HIGH("High"),
    DATA_SAVER("Data saver"),
}

/**
 * Lightweight UI projection of a single Rust [ReadingThemeDef] returned by
 * `BayaanEngine.getReadingThemes()`. Never constructed from hardcoded Kotlin tables.
 */
@Immutable
data class ReadingThemeOption(
    val id: String,
    val label: String,
    val nameKey: String,
    val isDark: Boolean,
    val pairedThemeId: String,
    val background: Long,
    val backgroundSecondary: Long,
    val text: Long,
    val textSecondary: Long,
    val card: Long,
)

/**
 * Immutable Compose snapshot of persisted user settings backed strictly by Rust `UserDb`
 * (`FfiAppSettingsSnapshot` + `UserDb` preference keys).
 */
@Immutable
data class BayaanSettingsState(
    val language: LanguageCode = LanguageCode.EN,
    val languageChoice: AppLanguageChoice = AppLanguageChoice.SYSTEM,
    val appCompatLocaleSynced: Boolean = false,
    val readingThemeId: String = ReadingThemeSpec.DEFAULT_LIGHT_ID,
    val darkReadingThemeId: String = ReadingThemeSpec.DEFAULT_DARK_ID,
    val accent: String = PrimaryAccent.Default.id,
    val appearanceMode: AppearanceMode = AppearanceMode.SYSTEM,
    val fontScale: Float = 1.0f,
    val translationFontScale: Float = 1.0f,
    val transliterationFontScale: Float = 1.0f,
    val tajweed: Boolean = false,
    val rewayahHighlights: Boolean = true,
    val allahHighlight: AllahHighlight = AllahHighlight.OFF,
    /** Colour to use when the highlight is switched on again; never [AllahHighlight.OFF]. */
    val lastAllahHighlight: AllahHighlight = AllahHighlight.GOLD,
    val keepScreenOn: Boolean = false,
    val dualPage: Boolean = true,
    val mushafViewMode: String = VIEW_MODE_MUSHAF,
    val mushafScrollDirection: String = SCROLL_DIRECTION_HORIZONTAL,
    val mushafPageDesign: String = PAGE_DESIGN_BOOK,
    val mushafTextWeight: String = TEXT_WEIGHT_NORMAL,
    val showThemes: Boolean = false,
    val defaultSpeed: Float = 1.0f,
    val defaultReciterId: String? = null,
    val defaultRewayatId: String? = null,
    val askEveryTime: Boolean = true,
    /** `null` until the user picks a method, so playback asks for a reciter. */
    val defaultReciterSelection: String? = null,
    val gapless: Boolean = true,
    val autoAdvance: Boolean = true,
    val ambientEnabled: Boolean = false,
    val ambientVolume: Float = 0.35f,
    val streamingQuality: StreamingQuality = StreamingQuality.AUTO,
    val wifiOnlyDownloads: Boolean = false,
    val activeTranslations: List<String> = emptyList(),
    val activeTafaseer: List<String> = emptyList(),
    val wbwEnabled: Boolean = false,
    val hapticsEnabled: Boolean = true,
    val analyticsConsent: Boolean = true,
    val hasHydrated: Boolean = false,
    val tabletSidebarCollapsed: Boolean = false,
) {
    fun activeThemeId(isDark: Boolean): String = if (isDark) darkReadingThemeId else readingThemeId

    companion object {
        const val VIEW_MODE_MUSHAF = "mushaf"
        const val VIEW_MODE_LIST = "list"
        const val SCROLL_DIRECTION_HORIZONTAL = "horizontal"
        const val SCROLL_DIRECTION_VERTICAL = "vertical"
        const val PAGE_DESIGN_BOOK = "book"
        const val PAGE_DESIGN_FULLSCREEN = "fullscreen"
        const val TEXT_WEIGHT_NORMAL = "normal"
        const val TEXT_WEIGHT_MEDIUM = "medium"
        const val TEXT_WEIGHT_BOLD = "bold"
        const val RECITER_SELECTION_BROWSE_ALL = "browseAll"
        const val RECITER_SELECTION_USE_DEFAULT = "useDefault"
        const val RECITER_SELECTION_RANDOM = "randomReciter"
    }
}
