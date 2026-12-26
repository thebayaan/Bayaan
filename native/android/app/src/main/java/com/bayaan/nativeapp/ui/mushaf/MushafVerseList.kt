package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.ui.graphics.Color
import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiReadingEntry
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toAppModel
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** The translation that ships with the app. */
internal const val FALLBACK_TRANSLATION_ID = "saheeh"

/**
 * Loads the rows of [centerPage] and its neighbours, so the next page is there while it slides in.
 * Rows already shown stay until their replacements are ready.
 */
internal fun MushafViewModel.refreshVerseByVerseEntries(centerPage: Int, forceReload: Boolean = true) {
    val window = verseWindowFor(centerPage)
    for (stale in versePageJobs.keys.filter { forceReload || it !in window }) {
        versePageJobs.remove(stale)?.cancel()
    }
    _uiState.update { state ->
        state.copy(
            verseEntriesByPage = state.verseEntriesByPage.filterKeys { it in window },
            failedVersePages = if (forceReload) {
                emptySet()
            } else {
                state.failedVersePages.filterTo(HashSet()) { it in window && it != centerPage }
            },
        )
    }
    // The page on screen first.
    for (page in window.sortedBy { it != centerPage }) {
        if (!forceReload &&
            (page in _uiState.value.verseEntriesByPage || versePageJobs[page]?.isActive == true)
        ) {
            continue
        }
        versePageJobs[page] = viewModelScope.launch { loadVerseEntries(page) }
    }
}

/** The pages whose verses are loaded: one more ahead in the continuous list, where several short pages can show. */
internal fun MushafViewModel.verseWindowFor(centerPage: Int): Set<Int> {
    val ahead = if (_uiState.value.scrollMode == MushafScrollMode.VERTICAL) 2 else 1
    return ((centerPage - 1).coerceAtLeast(1)..(centerPage + ahead).coerceAtMost(TOTAL_MUSHAF_PAGES)).toSet()
}

private suspend fun MushafViewModel.loadVerseEntries(pageNumber: Int) {
    val state = _uiState.value
    val entries = orNull {
        coroutineScope {
            repository.getVerseByVersePage(
                script = state.script,
                rewayah = state.rewayah,
                pageNumber = pageNumber,
                darkMode = state.themeSpec.isDark,
                tajweedEnabled = state.tajweedEnabled && state.rewayah == RewayahId.HAFS,
                numbering = state.language.numberingSystem,
            )?.entries?.let { verseEntries(state, pageNumber, it) }
        }
    }
    _uiState.update { current ->
        when {
            current.rewayah != state.rewayah || current.script != state.script -> current
            entries != null -> current.copy(
                verseEntriesByPage = current.verseEntriesByPage + (pageNumber to entries),
                failedVersePages = current.failedVersePages - pageNumber,
            )
            repository.isHydrated.value -> current.copy(failedVersePages = current.failedVersePages + pageNumber)
            else -> current
        }
    }
    if (entries == null && repository.isHydrated.value && pageNumber == _uiState.value.currentPage) {
        showHafsInstead(state.rewayah)
    }
}

private suspend fun MushafViewModel.verseEntries(
    state: MushafUiState,
    pageNumber: Int,
    entries: List<FfiReadingEntry>,
): List<VerseByVerseDisplayEntry> = coroutineScope {
    val isHafs = state.rewayah == RewayahId.HAFS
    // A verse that crosses a page is whole on both, so its marks come from both.
    val diffsByPage = if (state.showRewayahDiffs && !isHafs) {
        entries.asSequence()
            .filterIsInstance<FfiReadingEntry.Verse>()
            .flatMap { it.verse.words }
            .mapTo(sortedSetOf(pageNumber)) { it.pageNumber.toInt() }
            .mapNotNull { page ->
                orNull { repository.getPageRewayahDiffs(state.script, state.rewayah, page) }?.let { page to it }
            }
    } else {
        emptyList()
    }
    val diffs = diffsByPage.firstOrNull()?.second
    val diffWordIds = diffsByPage.flatMapTo(HashSet()) { (_, page) -> page.wordDiffs.map { it.wordId.toLong() } }
    val silahSpans = buildMap {
        for ((page, pageDiffs) in diffsByPage) {
            if (pageDiffs.silahSpans.isEmpty()) continue
            orNull { repository.getMushafPage(page, state.script, state.rewayah) }
                ?.let { putAll(silahRangesByWord(it.lines, pageDiffs.silahSpans)) }
        }
    }
    val evenThemes = if (state.showThemes) {
        evenThemeVerses(state.script, state.rewayah, pageNumber)
    } else {
        emptySet()
    }
    val editionIds = state.selectedTranslationIds.ifEmpty {
        listOf(repository.observePreferences().value.translationEditionId)
    }
    suspend fun translationOf(verseKey: VerseKey, editionId: String) =
        orNull { repository.getVerseTranslation(verseKey, editionId) }?.takeIf { it.text.isNotBlank() }

    entries.map { entry ->
        async {
            when (entry) {
                is FfiReadingEntry.SurahHeader -> VerseByVerseDisplayEntry.SurahHeader(
                    banner = entry.banner,
                    basmala = entry.basmala,
                )
                is FfiReadingEntry.Verse -> {
                    val verse = entry.verse
                    val verseKey = verse.verseKey.toAppModel()
                    val parts = when {
                        // Its words are Hafs 1:1, which no verse of these rewayat counts.
                        verse.isUnnumberedBasmala -> listOf(HafsRowPart(VerseKey(1, 1), true, null))
                        isHafs -> listOf(HafsRowPart(verseKey, true, null))
                        else -> hafsRowParts(
                            unitKey = verse.unitKey,
                            hafsKeys = verse.hafsKeys,
                            surahUnits = unitsFor(state.rewayah, verseKey.surah),
                            rewayahLabel = shortLabel(state.rewayah),
                        ).ifEmpty { listOf(HafsRowPart(verseKey, true, null)) }
                    }
                    val wordIds = verse.words.mapTo(HashSet()) { it.wordId.toLong() }
                    VerseByVerseDisplayEntry.VerseRow(
                        readingVerse = verse,
                        verseKey = verseKey,
                        translations = parts.filter { it.showsTranslation }.flatMap { part ->
                            // None of the chosen editions is on the phone: Saheeh, which always is.
                            editionIds.mapNotNull { translationOf(part.hafsKey, it) }
                                .ifEmpty { listOfNotNull(translationOf(part.hafsKey, FALLBACK_TRANSLATION_ID)) }
                        },
                        wbwWords = if (state.wbwInlineEnabled && isHafs) {
                            orNull { repository.getWbwWords(verseKey, state.language) }.orEmpty()
                        } else {
                            emptyList()
                        },
                        translationNotes = parts.mapNotNull { it.note },
                        diffWordIds = diffWordIds.filterTo(HashSet()) { it in wordIds },
                        diffBackground = diffs?.let { Color(it.diffBackgroundArgb.toInt()) },
                        silahSpans = silahSpans.filterKeys { it in wordIds },
                        silahColor = diffs?.let { Color(it.silahColorArgb.toInt()) },
                        isEvenTheme = parts.first().hafsKey in evenThemes,
                    )
                }
            }
        }
    }.awaitAll()
}

internal suspend fun MushafViewModel.evenThemeVerses(script: MushafScript, rewayah: RewayahId, pageNumber: Int): Set<VerseKey> =
    orNull { repository.getPageThemeZebraEntries(script, rewayah, pageNumber) }.orEmpty()
        .filter { it.isEvenTheme }
        .mapTo(HashSet()) { it.verseKey.toAppModel() }

internal suspend fun MushafViewModel.joinedHafsVersesOn(
    script: MushafScript,
    rewayah: RewayahId,
    pageNumber: Int,
): Map<VerseKey, Set<VerseKey>> {
    val bounds = orNull { repository.getPageBounds(script, pageNumber) } ?: return emptyMap()
    val joined = HashMap<VerseKey, Set<VerseKey>>()
    for (surah in bounds.firstVerse.surah.toInt()..bounds.lastVerse.surah.toInt()) {
        joined += joinedHafsVerses(unitsFor(rewayah, surah))
    }
    return joined
}
