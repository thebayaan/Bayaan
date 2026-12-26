package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseHighlight
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

/** The bundled files are still being copied on the first launch: load again once they are there. */
internal fun MushafViewModel.observeHydration() {
    viewModelScope.launch {
        if (!repository.isHydrated.value) {
            repository.isHydrated.first { it }
            reloadEverything()
        }
    }
    viewModelScope.launch {
        repository.engineEvents.collect { event ->
            // A downloaded catalogue has reciters and recordings the one before it lacks.
            if (event is FfiEngineEvent.CatalogUpdated) hydrateRustCatalogs()
            if (event !is FfiEngineEvent.AssetsHydrated) return@collect
            val state = _uiState.value
            val isPageMissing = state.pageDataMap[state.currentPage]?.decorations == null
            if (isPageMissing || fallbackFrom != null ||
                state.failedVersePages.isNotEmpty() || state.mushafReciters.isEmpty()
            ) {
                reloadEverything()
            } else {
                // On the first start the translations come after the text.
                hydrateRustCatalogs()
                if (state.readingMode == MushafReadingMode.VERSE_BY_VERSE) refreshVerseByVerseEntries(state.currentPage)
            }
        }
    }
}

internal fun MushafViewModel.reloadEverything() {
    unitsBySurah.clear()
    hydrateRustCatalogs()
    // The files are new: the saved rewayah shown as Hafs until now may be there.
    fallbackFrom?.let { saved ->
        fallbackFrom = null
        _uiState.update {
            it.copy(
                rewayah = saved,
                pageDataMap = emptyMap(),
                verseEntriesByPage = emptyMap(),
                joinedHafsVerses = emptyMap(),
            )
        }
    }
    reloadPages()
    rememberPlace(_uiState.value.currentPage, isNewPlace = true)
}

/** Loads the page on screen again, after its text could not be read. */
fun MushafViewModel.reloadPages() {
    val page = _uiState.value.currentPage
    loadWindowAround(page, forceReload = true)
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(page)
    }
}

/** The player's display options and Settings change them too, also while the reader stays on screen. */
internal fun MushafViewModel.observeReadingAids() {
    viewModelScope.launch {
        repository.observeReadingAids().drop(1).collect { refreshReadingAids() }
    }
}

/** Reads the translations and tafsirs on the phone again, as some may have been downloaded or removed. */
fun MushafViewModel.refreshDownloadedEditions() {
    viewModelScope.launch {
        val translations = repository.getAvailableTranslations()
        val tafaseer = repository.getAvailableTafaseer()
        val previous = _uiState.value
        if (translations == previous.availableTranslations && tafaseer == previous.availableTafaseer) {
            return@launch
        }
        _uiState.update { it.copy(availableTranslations = translations, availableTafaseer = tafaseer) }
        // The list's text changes with the editions; before the first list of them it is already right.
        val editionsChanged = previous.availableTranslations.isNotEmpty() &&
            translations != previous.availableTranslations
        if (editionsChanged && previous.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
            refreshVerseByVerseEntries(_uiState.value.currentPage)
        }
    }
}

/** Reads the options of the current language again, as Settings may have changed them. */
fun MushafViewModel.refreshReadingAids() {
    val language = _uiState.value.language
    readingAidsJob?.cancel()
    readingAidsJob = viewModelScope.launch {
        // After the reader's own changes that are still being saved.
        val saved = settingsWrites.withLock { readingAidsStore?.load(language) }
        val showsEnglish = language != LanguageCode.AR
        _uiState.update {
            it.copy(
                showTranslationsInVerseMode = saved?.showTranslation ?: showsEnglish,
                showTransliteration = saved?.showTransliteration ?: false,
                wbwShowTranslation = saved?.wbwShowTranslation ?: showsEnglish,
                wbwShowTransliteration = saved?.wbwShowTransliteration ?: false,
            )
        }
    }
}

internal fun MushafViewModel.hydrateRustCatalogs() {
    viewModelScope.launch {
        val catalog = repository.getReadingThemeCatalog()
        val allahOptions = repository.getAllahNameHighlightOptions()
        val rewayahMeta = repository.getAllRewayahMeta()
        val tajweedRules = repository.getTajweedRuleDefinitions()
        val translations = repository.getAvailableTranslations()
        val tafaseer = repository.getAvailableTafaseer()
        val reciters = repository.getReciters()

        _uiState.update { state ->
            val settings = repository.observeAppSettings().value
            val wantDark = effectiveDarkFor(state.appearanceMode, currentSystemIsDark) ||
                isDarkReadingThemeId(state.activeReadingThemeId)
            val resolvedThemeId = catalog.byId(state.activeReadingThemeId)?.id
                ?: catalog.resolve(
                    readingThemeId = settings.readingThemeId,
                    darkReadingThemeId = settings.darkReadingThemeId,
                    wantDark = wantDark,
                ).id
            state.copy(
                themeCatalog = catalog,
                activeReadingThemeId = resolvedThemeId,
                allahNameHighlightOptions = allahOptions,
                rewayahMetaList = rewayahMeta,
                tajweedRuleDefinitions = tajweedRules,
                availableTranslations = translations,
                availableTafaseer = tafaseer,
                availableReciters = reciters,
                mushafReciters = mushafReciterOptions(reciters),
                mushafRewayatId = selectedRewayatId(reciters),
            )
        }
    }
}

/** The marks of the pages at hand, by the verses of the rewayah on screen. */
internal fun MushafViewModel.observeUnitMarks() {
    val source = unitMarksSource ?: return
    val places = _uiState
        .map { Triple(it.rewayah, it.script, activeWindowFor(it.currentPage, it.readingMode) + verseWindowFor(it.currentPage)) }
        .distinctUntilChanged()
    viewModelScope.launch {
        combine(
            places,
            repository.observeBookmarks().distinctUntilChanged(),
            repository.observeHighlights().distinctUntilChanged(),
            repository.observeNotes().distinctUntilChanged(),
        ) { place, _, highlights, _ -> place to highlights }.collectLatest { (place, highlights) ->
            val (rewayah, script, pages) = place
            val marks = if (rewayah == RewayahId.HAFS) null else readUnitMarks(source, rewayah, script, pages, highlights)
            _uiState.update { if (it.rewayah == rewayah) it.copy(unitMarks = marks) else it }
        }
    }
}

private suspend fun MushafViewModel.readUnitMarks(
    source: MushafUnitMarksSource,
    rewayah: RewayahId,
    script: MushafScript,
    pages: Set<Int>,
    highlights: List<VerseHighlight>,
): MushafUnitMarks? {
    val surahs = pages.mapNotNull { page -> orNull { repository.getPageBounds(script, page) } }
        .flatMapTo(sortedSetOf()) { it.firstVerse.surah.toInt()..it.lastVerse.surah.toInt() }
    var all = MushafUnitMarks(rewayah)
    for (surah in surahs) {
        val units = unitsFor(rewayah, surah)
        val marks = source.marksOf(rewayah, surah)
        if (units.isEmpty() || marks == null) return null
        all += mushafUnitMarks(marks, units, highlights, rewayah)
    }
    return all
}

/** The value, or null when it cannot be read (a missing or damaged database). */
internal inline fun <T> orNull(block: () -> T): T? = try {
    block()
} catch (cancelled: CancellationException) {
    throw cancelled
} catch (_: Exception) {
    null
}
