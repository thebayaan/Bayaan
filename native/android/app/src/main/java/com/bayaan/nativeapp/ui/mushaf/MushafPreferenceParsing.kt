package com.bayaan.nativeapp.ui.mushaf

import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.settings.translationLevelToScale

internal const val DEFAULT_ALLAH_NAME_COLOR = "gold"

/** Kept by the React Native settings while the highlight was off. */
private const val KEY_MIGRATED_ALLAH_NAME_COLOR = "mushaf.allahNameHighlightColor"

internal fun parseAppearanceModePref(raw: String?): AppearanceMode? =
    raw?.let { value -> AppearanceMode.entries.firstOrNull { it.name.equals(value, ignoreCase = true) } }

internal fun parseReadingModePref(raw: String?): MushafReadingMode =
    raw?.let { value ->
        MushafReadingMode.entries.firstOrNull {
            it.id.equals(value, ignoreCase = true) || it.name.equals(value, ignoreCase = true)
        }
    } ?: MushafReadingMode.CLASSIC_PAGE

internal fun parseScrollModePref(raw: String?): MushafScrollMode =
    raw?.let { value ->
        MushafScrollMode.entries.firstOrNull {
            it.id.equals(value, ignoreCase = true) || it.name.equals(value, ignoreCase = true)
        }
    } ?: MushafScrollMode.HORIZONTAL

/** Settings knows pages and list; the two-page view stays when the choice is still pages. */
internal fun readingModeFor(viewMode: String, shown: MushafReadingMode): MushafReadingMode {
    val chosen = parseReadingModePref(viewMode)
    return if (chosen == MushafReadingMode.CLASSIC_PAGE && shown == MushafReadingMode.DUAL_SPREAD) shown else chosen
}

internal fun readLastAllahNameColor(repository: BayaanRepository): String =
    sequenceOf(MushafViewModel.KEY_LAST_ALLAH_NAME_COLOR, KEY_MIGRATED_ALLAH_NAME_COLOR)
        .mapNotNull { repository.getPreferenceSync(it)?.trim('"')?.lowercase() }
        .firstOrNull { it.toFfiAllahHighlightColorOrNull() != null }
        ?: DEFAULT_ALLAH_NAME_COLOR

internal fun parseOrientationLockPref(raw: String?): MushafOrientationLock =
    raw?.let { value ->
        MushafOrientationLock.entries.firstOrNull {
            it.id.equals(value, ignoreCase = true) || it.name.equals(value, ignoreCase = true)
        }
    } ?: MushafOrientationLock.AUTO

internal fun AllahNameHighlightColor.toKeyString(): String = when (this) {
    AllahNameHighlightColor.GOLD -> "gold"
    AllahNameHighlightColor.EMERALD -> "emerald"
    AllahNameHighlightColor.BLUE -> "blue"
    AllahNameHighlightColor.ROSE -> "rose"
}

internal fun String.toFfiAllahHighlightColorOrNull(): AllahNameHighlightColor? = when (trim().lowercase()) {
    "gold" -> AllahNameHighlightColor.GOLD
    "emerald" -> AllahNameHighlightColor.EMERALD
    "blue" -> AllahNameHighlightColor.BLUE
    "rose" -> AllahNameHighlightColor.ROSE
    else -> null
}

/**
 * The saved size of the transliteration; until it is changed here, the level brought over from the React
 * Native app.
 */
internal fun readTransliterationScale(repository: BayaanRepository): Float {
    fun saved(key: String) = repository.getPreferenceSync(key)?.trim()?.trim('"')
    return (
        saved(RustSettingsBridge.KEY_TRANSLITERATION_FONT_SCALE)?.toFloatOrNull()?.takeIf { it.isFinite() }
            ?: saved(RustSettingsBridge.KEY_LEGACY_TRANSLITERATION_FONT_LEVEL)?.toIntOrNull()?.let(::translationLevelToScale)
            ?: 1f
        ).coerceIn(TRANSLATION_SCALE_RANGE)
}
