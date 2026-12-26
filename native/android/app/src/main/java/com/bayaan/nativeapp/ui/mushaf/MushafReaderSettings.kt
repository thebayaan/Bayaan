package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiAppSettingsPatch
import com.bayaan.core.ffi.FfiReadingAidsPatch
import com.bayaan.core.models.AllahNameHighlightColor
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.ui.mushaf.MushafViewModel.Companion.KEY_LAST_ALLAH_NAME_COLOR
import com.bayaan.nativeapp.ui.mushaf.MushafViewModel.Companion.KEY_ORIENTATION_LOCK
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

fun MushafViewModel.setReadingMode(mode: MushafReadingMode) {
    _uiState.update { it.copy(readingMode = mode) }
    viewModelScope.launch {
        // The two-page view follows the window, so it is saved as the page view.
        saveSettings(
            appSettingsPatch().copy(viewMode = if (mode == MushafReadingMode.VERSE_BY_VERSE) mode.id else "mushaf"),
        )
    }
    val page = _uiState.value.currentPage
    loadWindowAround(page, forceReload = false)
    if (mode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(page)
    }
}

fun MushafViewModel.setScrollMode(mode: MushafScrollMode) {
    _uiState.update { it.copy(scrollMode = mode) }
    viewModelScope.launch {
        saveSettings(appSettingsPatch().copy(scrollDirection = mode.id))
    }
}

fun MushafViewModel.setPageDesign(design: MushafPageDesign) {
    _uiState.update { it.copy(pageDesign = design) }
    viewModelScope.launch {
        saveSettings(appSettingsPatch().copy(pageDesign = design.id))
    }
}

internal suspend fun MushafViewModel.saveSettings(patch: FfiAppSettingsPatch) {
    settingsWrites.withLock { repository.updateAppSettings(patch) }
}

internal fun MushafViewModel.buildSettingsPatch(
    readingThemeId: String? = null,
    darkReadingThemeId: String? = null,
    tajweedEnabled: Boolean? = null,
    rewayahHighlightsEnabled: Boolean? = null,
    setAllahNameHighlight: Boolean = false,
    allahNameHighlightColor: AllahNameHighlightColor? = null,
    keepScreenAwake: Boolean? = null,
    arabicFontScale: Float? = null,
    translationFontScale: Float? = null,
    activeTranslationIds: List<String>? = null,
): FfiAppSettingsPatch = appSettingsPatch(
    readingThemeId = readingThemeId,
    darkReadingThemeId = darkReadingThemeId,
    tajweedEnabled = tajweedEnabled,
    rewayahHighlightsEnabled = rewayahHighlightsEnabled,
    setAllahNameHighlight = setAllahNameHighlight,
    allahNameHighlightColor = allahNameHighlightColor,
    keepScreenAwake = keepScreenAwake,
    arabicFontScale = arabicFontScale,
    translationFontScale = translationFontScale,
    activeTranslationIds = activeTranslationIds,
)

fun MushafViewModel.setTajweedEnabled(enabled: Boolean) {
    _uiState.update { it.copy(tajweedEnabled = enabled, pageDataMap = emptyMap()) }
    viewModelScope.launch {
        saveSettings(buildSettingsPatch(tajweedEnabled = enabled))
    }
    loadWindowAround(_uiState.value.currentPage, forceReload = true)
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(_uiState.value.currentPage)
    }
}

fun MushafViewModel.setShowRewayahDiffs(enabled: Boolean) {
    _uiState.update { it.copy(showRewayahDiffs = enabled, pageDataMap = emptyMap()) }
    viewModelScope.launch {
        saveSettings(buildSettingsPatch(rewayahHighlightsEnabled = enabled))
    }
    reloadPages()
}

fun MushafViewModel.setShowThemes(enabled: Boolean) {
    _uiState.update { it.copy(showThemes = enabled, pageDataMap = emptyMap()) }
    viewModelScope.launch {
        saveSettings(appSettingsPatch().copy(showThemes = enabled))
    }
    reloadPages()
}

/** Sets Allah/Rabb divine-name highlight swatch (`"gold"`/`"emerald"`/`"blue"`/`"rose"` or `null` for Off). */
fun MushafViewModel.setAllahNameHighlightColor(colorKey: String?) {
    _uiState.update {
        it.copy(
            allahNameHighlightColorKey = colorKey,
            lastAllahNameColorKey = colorKey ?: it.lastAllahNameColorKey,
            pageDataMap = emptyMap(),
        )
    }
    viewModelScope.launch {
        // The setting first: a second tap must not be saved before this one.
        saveSettings(
            buildSettingsPatch(
                setAllahNameHighlight = true,
                allahNameHighlightColor = colorKey?.toFfiAllahHighlightColorOrNull(),
            ),
        )
        if (colorKey != null) repository.setPreference(KEY_LAST_ALLAH_NAME_COLOR, colorKey)
    }
    loadWindowAround(_uiState.value.currentPage, forceReload = true)
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(_uiState.value.currentPage)
    }
}

fun MushafViewModel.setWbwInlineEnabled(enabled: Boolean) {
    _uiState.update { it.copy(wbwInlineEnabled = enabled) }
    viewModelScope.launch {
        saveSettings(appSettingsPatch().copy(showWbw = enabled))
    }
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(_uiState.value.currentPage)
    }
}

fun MushafViewModel.setWbwShowTranslation(show: Boolean) {
    _uiState.update { it.copy(wbwShowTranslation = show) }
    saveReadingAids(FfiReadingAidsPatch(wbwShowTranslation = show))
}

fun MushafViewModel.setWbwShowTransliteration(show: Boolean) {
    _uiState.update { it.copy(wbwShowTransliteration = show) }
    saveReadingAids(FfiReadingAidsPatch(wbwShowTransliteration = show))
}

fun MushafViewModel.setShowTranslationsInVerseMode(show: Boolean) {
    _uiState.update { it.copy(showTranslationsInVerseMode = show) }
    saveReadingAids(FfiReadingAidsPatch(showTranslation = show))
}

fun MushafViewModel.setShowTransliteration(show: Boolean) {
    _uiState.update { it.copy(showTransliteration = show) }
    saveReadingAids(FfiReadingAidsPatch(showTransliteration = show))
}

private fun MushafViewModel.saveReadingAids(patch: FfiReadingAidsPatch) {
    val store = readingAidsStore ?: return
    val language = _uiState.value.language
    viewModelScope.launch {
        settingsWrites.withLock { store.update(language, patch) }
    }
}

fun MushafViewModel.setFontScale(scale: Float) {
    val clamped = scale.coerceIn(0.75f, 1.80f)
    unsavedFontScale = clamped
    _uiState.update { it.copy(fontScale = clamped) }
    saveFontScales()
}

fun MushafViewModel.setTranslationFontScale(scale: Float) {
    val clamped = scale.coerceIn(TRANSLATION_SCALE_RANGE)
    unsavedTranslationFontScale = clamped
    _uiState.update { it.copy(translationFontScale = clamped) }
    saveFontScales()
}

/** A dragged slider reports many sizes: while one is being saved only the newest waits. */
private fun MushafViewModel.saveFontScales() {
    if (fontScaleJob?.isActive == true) return
    fontScaleJob = viewModelScope.launch {
        while (unsavedFontScale != null || unsavedTranslationFontScale != null) {
            val arabic = unsavedFontScale
            val translation = unsavedTranslationFontScale
            saveSettings(buildSettingsPatch(arabicFontScale = arabic, translationFontScale = translation))
            if (unsavedFontScale == arabic) unsavedFontScale = null
            if (unsavedTranslationFontScale == translation) unsavedTranslationFontScale = null
        }
    }
}

fun MushafViewModel.setTransliterationFontScale(scale: Float) {
    val clamped = scale.coerceIn(TRANSLATION_SCALE_RANGE)
    _uiState.update { it.copy(transliterationFontScale = clamped) }
    viewModelScope.launch {
        settingsWrites.withLock {
            repository.setPreference(RustSettingsBridge.KEY_TRANSLITERATION_FONT_SCALE, clamped.toString())
        }
    }
}

fun MushafViewModel.setArabicTextWeight(weight: MushafTextWeight) {
    _uiState.update { it.copy(arabicTextWeight = weight) }
    viewModelScope.launch {
        saveSettings(appSettingsPatch().copy(arabicTextWeight = weight.id))
    }
}

fun MushafViewModel.setRecitationCheckMistakes(enabled: Boolean) {
    _uiState.update { it.copy(recitationCheckMistakes = enabled) }
    viewModelScope.launch {
        saveSettings(appSettingsPatch(recitationCheckMistakes = enabled))
    }
}

fun MushafViewModel.setRecitationMistakeHaptics(enabled: Boolean) {
    _uiState.update { it.copy(recitationMistakeHaptics = enabled) }
    viewModelScope.launch {
        saveSettings(appSettingsPatch(recitationMistakeHaptics = enabled))
    }
}

fun MushafViewModel.setKeepScreenOn(enabled: Boolean) {
    _uiState.update { it.copy(keepScreenOn = enabled) }
    viewModelScope.launch {
        saveSettings(buildSettingsPatch(keepScreenAwake = enabled))
    }
}

fun MushafViewModel.setOrientationLock(lock: MushafOrientationLock) {
    _uiState.update { it.copy(orientationLock = lock) }
    viewModelScope.launch {
        repository.setPreference(KEY_ORIENTATION_LOCK, lock.id)
    }
}

fun MushafViewModel.toggleTranslationEdition(editionId: String) {
    val current = _uiState.value.selectedTranslationIds.toMutableList()
    if (editionId in current) {
        if (current.size > 1) current.remove(editionId)
    } else {
        current.add(editionId)
    }
    _uiState.update { it.copy(selectedTranslationIds = current) }
    viewModelScope.launch {
        saveSettings(buildSettingsPatch(activeTranslationIds = current))
    }
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(_uiState.value.currentPage)
    }
}

fun MushafViewModel.reorderTranslationEdition(fromIndex: Int, toIndex: Int) {
    val list = _uiState.value.selectedTranslationIds.toMutableList()
    if (fromIndex !in list.indices || toIndex !in list.indices || fromIndex == toIndex) return
    val moved = list.removeAt(fromIndex)
    list.add(toIndex, moved)
    _uiState.update { it.copy(selectedTranslationIds = list) }
    viewModelScope.launch {
        saveSettings(buildSettingsPatch(activeTranslationIds = list))
    }
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(_uiState.value.currentPage)
    }
}
