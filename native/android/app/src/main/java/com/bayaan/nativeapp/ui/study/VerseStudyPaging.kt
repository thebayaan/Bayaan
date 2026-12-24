package com.bayaan.nativeapp.ui.study

import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.flow.update

/** Remembers the selection before the first page turn; false when the reader left [screen] meanwhile. */
internal fun VerseStudyStateController.startPaging(screen: VerseSheetScreen): Boolean {
    val current = _state.value
    if (current.activeScreen != screen) return false
    if (pagerOrigin == null &&
        (screen == VerseSheetScreen.TRANSLATION || screen == VerseSheetScreen.TAFSEER)
    ) {
        pagerOrigin = current
    }
    return true
}

/** Steps by the rewayah's own verses, from the end of the selection the reader moves towards. */
internal suspend fun VerseStudyStateController.stepToAdjacentRewayahVerse(
    snapshot: VerseStudyUiState,
    delta: Int,
    screen: VerseSheetScreen,
): VerseKey? {
    val from = if (delta > 0) snapshot.rewayahVerses.last() else snapshot.rewayahVerses.first()
    val next = gateway.getAdjacentRewayahVerse(snapshot.rewayah, from, delta) ?: return null
    val hafsKeys = next.hafsKeys.map(::hafsVerseKey)
    val verseKey = hafsKeys.first()
    if (!startPaging(screen)) return null
    _state.update {
        it.copy(
            verseKey = verseKey,
            selectionVerseKeys = hafsKeys,
            unitKeys = listOf(next.key),
            rewayahVerses = listOf(next),
            arabicText = "",
            copyArabicText = "",
            selectedWordPosition = null,
        )
    }
    loadVerse(
        verseKey = verseKey,
        script = activeScript,
        rewayah = snapshot.rewayah,
        language = activeLanguage,
    )
    return verseKey
}

/** The sheet as it was before paging, with the options the reader changed while paging. */
internal fun VerseStudyUiState.backInMenu(now: VerseStudyUiState): VerseStudyUiState =
    withoutLoads().copy(
        activeScreen = VerseSheetScreen.MENU,
        // Paged before the hub was ready: it loads again.
        annotationsHydrated = annotationsHydrated && !isLoadingHub,
        fontScale = now.fontScale,
        availableTranslations = now.availableTranslations,
        selectedTranslationIds = now.selectedTranslationIds,
        translationsLoaded = translationsLoaded && selectedTranslationIds == now.selectedTranslationIds,
        availableTafaseer = now.availableTafaseer,
        selectedTafseerId = now.selectedTafseerId,
        tafseerLoaded = tafseerLoaded && selectedTafseerId == now.selectedTafseerId,
    )
