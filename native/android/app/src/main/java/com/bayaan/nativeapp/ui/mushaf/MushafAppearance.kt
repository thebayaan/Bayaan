package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/**
 * Synchronizes Mushaf reading theme polarity with the app's active [AppearanceMode] and
 * Android `isSystemInDarkTheme()` (exact `useReadingThemeColors.ts` parity).
 */
fun MushafViewModel.syncAppearancePolarity(appearanceMode: AppearanceMode, systemIsDark: Boolean) {
    currentSystemIsDark = systemIsDark
    val wantDark = effectiveDarkFor(appearanceMode, systemIsDark)
    val state = _uiState.value
    val changedMode = state.appearanceMode != appearanceMode
    val polarityMatchesCurrentTheme = state.themeSpec.isDark == wantDark

    // Guard against reverting an optimistic theme pair set by setAppearanceMode/setReadingTheme
    // before async IO persistence completes in RustBayaanRepository.
    val nextThemeId = if (polarityMatchesCurrentTheme) {
        state.activeReadingThemeId
    } else {
        val settings = repository.observeAppSettings().value
        val catalog = state.themeCatalog
        if (!catalog.isEmpty) {
            catalog.resolve(
                readingThemeId = settings.readingThemeId,
                darkReadingThemeId = settings.darkReadingThemeId,
                wantDark = wantDark,
            ).id
        } else if (wantDark) {
            settings.darkReadingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_DARK_ID }
        } else {
            settings.readingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_LIGHT_ID }
        }
    }

    val changedTheme = state.activeReadingThemeId != nextThemeId
    if (!changedMode && !changedTheme) return

    _uiState.update {
        it.copy(
            appearanceMode = appearanceMode,
            activeReadingThemeId = nextThemeId,
            pageDataMap = if (changedTheme) emptyMap() else it.pageDataMap,
        )
    }
    if (changedTheme) {
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }
}

/**
 * Exact `develop-ref` `ReadingThemeContent.tsx:131-161`: switches & persists app appearance
 * mode (`SYSTEM | LIGHT | DARK`) and auto-pairs the light/dark theme at the same picker index
 * whenever the effective polarity flips.
 */
fun MushafViewModel.setAppearanceMode(mode: AppearanceMode, systemIsDark: Boolean = currentSystemIsDark) {
    currentSystemIsDark = systemIsDark
    val state = _uiState.value
    val catalog = state.themeCatalog
    val oldDark = state.themeSpec.isDark
    val newDark = effectiveDarkFor(mode, systemIsDark)
    val settings = repository.observeAppSettings().value

    var pairedTheme: ReadingThemeSpec? = null
    val nextThemeId = if (newDark != oldDark) {
        if (mode == AppearanceMode.SYSTEM && !catalog.isEmpty) {
            // System goes back to the theme saved for that side; it does not replace it.
            catalog.resolve(
                readingThemeId = settings.readingThemeId,
                darkReadingThemeId = settings.darkReadingThemeId,
                wantDark = newDark,
            ).id
        } else if (!catalog.isEmpty) {
            val oldList = if (oldDark) catalog.darkThemes else catalog.lightThemes
            val newList = if (newDark) catalog.darkThemes else catalog.lightThemes
            val currentIdx = oldList.indexOfFirst { it.id == state.activeReadingThemeId }
            val target = if (currentIdx >= 0 && newList.isNotEmpty()) {
                newList[currentIdx.coerceIn(0, newList.lastIndex)]
            } else {
                catalog.counterpartOf(state.themeSpec)
            }
            pairedTheme = target
            target.id
        } else if (newDark) {
            settings.darkReadingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_DARK_ID }
        } else {
            settings.readingThemeId.ifBlank { ReadingThemeSpec.DEFAULT_LIGHT_ID }
        }
    } else {
        state.activeReadingThemeId
    }

    val polarityChanged = oldDark != newDark || state.activeReadingThemeId != nextThemeId
    _uiState.update {
        it.copy(
            appearanceMode = mode,
            activeReadingThemeId = nextThemeId,
            pageDataMap = if (polarityChanged) emptyMap() else it.pageDataMap,
        )
    }

    viewModelScope.launch {
        repository.setPreference(RustSettingsBridge.KEY_APPEARANCE_MODE, mode.name)
        val paired = pairedTheme
        if (paired != null) {
            val patch = if (paired.isDark) {
                buildSettingsPatch(darkReadingThemeId = paired.id)
            } else {
                buildSettingsPatch(readingThemeId = paired.id)
            }
            saveSettings(patch)
        }
    }

    if (polarityChanged) {
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
        if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }
}

fun MushafViewModel.setReadingTheme(theme: ReadingThemeSpec) {
    val currentState = _uiState.value
    val currentEffectiveDark = effectiveDarkFor(currentState.appearanceMode, currentSystemIsDark)
    val nextAppearanceMode = if (theme.isDark != currentEffectiveDark) {
        if (theme.isDark) AppearanceMode.DARK else AppearanceMode.LIGHT
    } else {
        currentState.appearanceMode
    }
    val modeChanged = nextAppearanceMode != currentState.appearanceMode

    _uiState.update { state ->
        state.copy(
            appearanceMode = nextAppearanceMode,
            activeReadingThemeId = theme.id,
        )
    }
    viewModelScope.launch {
        if (modeChanged) {
            repository.setPreference(RustSettingsBridge.KEY_APPEARANCE_MODE, nextAppearanceMode.name)
        }
        val patch = if (theme.isDark) {
            buildSettingsPatch(darkReadingThemeId = theme.id)
        } else {
            buildSettingsPatch(readingThemeId = theme.id)
        }
        saveSettings(patch)
    }
    // Re-shape visible pages because Tajweed dark/light colors and Allah colors depend on isDark
    loadWindowAround(_uiState.value.currentPage, forceReload = true)
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(_uiState.value.currentPage)
    }
}
