package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.core.ffi.FfiVerseUnit
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.withLock

/** The reader scrolled to [pageNumber]. */
fun MushafViewModel.onPageSettled(pageNumber: Int) = moveToPage(pageNumber, PageMove.SCROLL)

/** A spread shows two pages: the one being read stays current while its spread is on screen. */
fun MushafViewModel.onSpreadSettled(rightPage: Int) {
    val current = _uiState.value.currentPage
    if (current != rightPage && current != rightPage + 1) onPageSettled(rightPage)
}

/** Goes on to a page near by: the place being read moves along. */
fun MushafViewModel.turnToPage(pageNumber: Int) = moveToPage(pageNumber, PageMove.TURN)

fun MushafViewModel.jumpToPage(
    pageNumber: Int,
    highlightVerse: VerseKey? = null,
    highlightWordPositions: Set<Int> = emptySet(),
    highlightUnit: FfiVerseUnit? = null,
) {
    _uiState.update {
        it.copy(
            searchHighlightedVerse = highlightVerse,
            searchHighlightedWordPositions = highlightWordPositions,
            searchHighlightedUnitKey = highlightUnit?.key,
            // The words found, when they are known; else the whole verse, which can be part of a
            // Hafs verse or several of them.
            searchHighlightedWordIds = if (highlightUnit != null && highlightWordPositions.isEmpty()) {
                (highlightUnit.firstWordId.toLong()..highlightUnit.lastWordId.toLong()).toSet()
            } else {
                emptySet()
            },
        )
    }
    moveToPage(pageNumber, PageMove.JUMP, askedSurah = highlightVerse?.surah)
    if (highlightVerse != null) {
        scheduleSearchFlashClear()
    }
}

private enum class PageMove { SCROLL, TURN, JUMP, RESUME }

private fun MushafViewModel.moveToPage(pageNumber: Int, move: PageMove, askedSurah: Int? = null) {
    val clamped = pageNumber.coerceIn(1, TOTAL_MUSHAF_PAGES)
    val previousPage = _uiState.value.currentPage
    _uiState.update {
        it.copy(
            currentPage = clamped,
            askedSurah = askedSurah?.let { surah -> MushafPagePlace(clamped, surah) }
                ?: it.askedSurah?.takeIf { asked -> asked.page == clamped },
            jumpCount = if (move == PageMove.SCROLL) it.jumpCount else it.jumpCount + 1,
            isJumpAnimated = move == PageMove.TURN,
            jumpPage = if (move == PageMove.SCROLL) it.jumpPage else clamped,
        )
    }
    loadWindowAround(clamped, forceReload = false)
    if (_uiState.value.readingMode == MushafReadingMode.VERSE_BY_VERSE) {
        refreshVerseByVerseEntries(clamped, forceReload = false)
    }
    if (move != PageMove.SCROLL || previousPage != clamped) {
        rememberPlace(clamped, isNewPlace = move == PageMove.JUMP)
    }
}

/**
 * Saves [page] as last read, on opening the reader too, and keeps the recent reads: a new place
 * leaves the old one in the list, a page turn moves the place being read.
 */
internal fun MushafViewModel.rememberPlace(page: Int, isNewPlace: Boolean) {
    viewModelScope.launch {
        placeWrites.withLock {
            val openedSurah = _uiState.value.askedSurah?.takeIf { it.page == page }?.surah
            orNull { repository.setLastReadPage(page, openedSurah) }
            val bounds = orNull { repository.getPageBounds(_uiState.value.script, page) } ?: return@withLock
            val place = MushafPagePlace(
                page = page,
                surah = bounds.lastVerse.surah.toInt(),
                juz = bounds.juz.toInt().takeIf { it > 0 },
            )
            val read = MushafRecentRead(place.surah, page, System.currentTimeMillis())
            val reads = _uiState.value.recentReads
            val nextReads = if (isNewPlace) reads.withNewPlace(read) else reads.withPlaceMovedTo(read)
            _uiState.update {
                it.copy(
                    pagePlace = if (it.currentPage == page) place else it.pagePlace,
                    recentReads = nextReads,
                )
            }
            if (nextReads != reads) saveRecentReads(nextReads)
        }
    }
}

private suspend fun MushafViewModel.saveRecentReads(reads: List<MushafRecentRead>) {
    orNull { repository.setPreference(KEY_RECENT_READS, reads.toRecentReadsJson()) }
}

/** Returns to the place at [index] of the recent reads and goes on from there. */
fun MushafViewModel.resumeRead(index: Int) {
    viewModelScope.launch {
        val page = placeWrites.withLock {
            val reads = _uiState.value.recentReads
            val read = reads.getOrNull(index) ?: return@launch
            val nextReads = reads.withResumed(index, System.currentTimeMillis())
            _uiState.update { it.copy(recentReads = nextReads) }
            saveRecentReads(nextReads)
            read.page
        }
        moveToPage(page, PageMove.RESUME)
    }
}

fun MushafViewModel.clearRecentReads() {
    viewModelScope.launch {
        placeWrites.withLock {
            _uiState.update { it.copy(recentReads = emptyList()) }
            saveRecentReads(emptyList())
        }
    }
}

fun MushafViewModel.jumpToSurah(surahId: Int) {
    viewModelScope.launch {
        val page = orNull { repository.getPageForVerse(VerseKey(surahId, 1), _uiState.value.script) }
            ?: return@launch
        _uiState.update { it.withoutSearchHighlight() }
        moveToPage(page, PageMove.JUMP, askedSurah = surahId)
    }
}

fun MushafViewModel.jumpToVerse(verseKey: VerseKey) {
    viewModelScope.launch {
        val page = orNull { repository.getPageForVerse(verseKey, _uiState.value.script) } ?: return@launch
        jumpToPage(page, highlightVerse = verseKey)
    }
}

/**
 * Opens a verse found in the search, a saved search or a bookmark: in the rewayah it belongs to, and
 * on the page that holds its words, which can be the one after its Hafs verse starts.
 */
fun MushafViewModel.openSearchTarget(target: MushafVerseTarget) {
    rewayahJob?.cancel()
    rewayahJob = viewModelScope.launch {
        if (target.rewayah != _uiState.value.rewayah) switchRewayah(target.rewayah, isForVerse = true)
        // When its rewayah could not be read, the verse opens in the one on screen.
        val unit = target.unit.takeIf { target.rewayah == _uiState.value.rewayah }
        val page = pageOf(target, unit) ?: return@launch
        jumpToPage(
            page,
            highlightVerse = target.verseKey,
            highlightWordPositions = target.flashPositions,
            highlightUnit = unit,
        )
    }
}

private suspend fun MushafViewModel.pageOf(target: MushafVerseTarget, unit: FfiVerseUnit?): Int? {
    val state = _uiState.value
    val firstPage = orNull { repository.getPageForVerse(target.verseKey, state.script) } ?: return null
    val position = target.flashPositions.minOrNull()
    val wordId = unit?.firstWordId?.toLong()
    if (position == null && wordId == null) return firstPage
    for (page in firstPage..(firstPage + 1).coerceAtMost(TOTAL_MUSHAF_PAGES)) {
        val lines = orNull { repository.getMushafPage(page, state.script, state.rewayah) }?.lines.orEmpty()
        val isHere = lines.any { line ->
            line.words.any { word ->
                if (position != null) {
                    word.verseKey == target.verseKey && word.position == position
                } else {
                    word.id == wordId
                }
            }
        }
        if (isHere) return page
    }
    return firstPage
}

fun MushafViewModel.jumpToJuz(juzNumber: Int) {
    viewModelScope.launch {
        val page = orNull { repository.getPageForJuz(juzNumber.coerceIn(1, 30), _uiState.value.script) }
            ?: return@launch
        jumpToPage(page)
    }
}

/** The screen shows two facing pages: the window then holds the neighbouring spreads. */
fun MushafViewModel.setSpreadVisible(visible: Boolean) {
    if (isSpreadVisible == visible) return
    isSpreadVisible = visible
    loadWindowAround(_uiState.value.currentPage, forceReload = false)
}

internal fun MushafViewModel.scheduleSearchFlashClear() {
    searchFlashJob?.cancel()
    searchFlashJob = viewModelScope.launch {
        delay(3_200L)
        _uiState.update { it.withoutSearchHighlight() }
    }
}

internal fun MushafUiState.withoutSearchHighlight(): MushafUiState = copy(
    searchHighlightedVerse = null,
    searchHighlightedWordPositions = emptySet(),
    searchHighlightedUnitKey = null,
    searchHighlightedWordIds = emptySet(),
)
