package com.bayaan.nativeapp.ui.study

import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiUnitAnnotationMarks
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.share.RewayahVerse
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.ui.mushaf.highlightOf
import com.bayaan.nativeapp.ui.mushaf.shownIn
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_HUB
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.updateAndGet

internal suspend fun VerseStudyStateController.loadVerse(
    verseKey: VerseKey,
    script: MushafScript,
    rewayah: RewayahId,
    language: LanguageCode,
) {
    activeScript = script
    activeLanguage = language
    cancelAll()

    val handle = acquireToken(SLOT_HUB)
    val previous = _state.value
    val selectionKeys: List<VerseKey>
    val unitKeys: List<String>
    when (verseKey) {
        in previous.effectiveSelectionKeys -> {
            selectionKeys = previous.effectiveSelectionKeys
            unitKeys = previous.unitKeys
        }
        initialVerseKey -> {
            selectionKeys = initialSelection
            unitKeys = initialUnitKeys
        }
        else -> {
            selectionKeys = listOf(verseKey)
            unitKeys = emptyList()
        }
    }
    val sameVerses = previous.rewayah == rewayah &&
        previous.effectiveSelectionKeys == selectionKeys &&
        previous.unitKeys == unitKeys
    val wordStudyOnly = previous.wordStudyOnly

    _state.update { current ->
        current.withoutLoads().copy(
            verseKey = verseKey,
            selectionVerseKeys = selectionKeys,
            unitKeys = unitKeys,
            rewayah = rewayah,
            rewayahVerses = if (sameVerses) current.rewayahVerses else emptyList(),
            isLoadingHub = true,
            translationsLoaded = false,
            tafseerLoaded = false,
            wbwLoaded = false,
            wordStudyWordsLoaded = false,
            wordStudyBooksLoaded = false,
            gharibLoaded = false,
            rasmLoaded = false,
            readingsLoaded = false,
            similarLoaded = false,
            sharedPhrasesLoaded = false,
            ayahThemesLoaded = false,
            wordStudyWordsTab = null,
            wordStudyBooksTab = null,
            wordStudy = null,
            wbwWords = emptyList(),
            wordTajweed = emptyMap(),
            wordVerseKey = null,
            wordPositions = emptyMap(),
            wordsLoadFailed = false,
            booksLoadFailed = false,
            rewayahReadings = emptyList(),
            similarMatches = emptyList(),
            sharedPhraseGroups = emptyList(),
            sharedPhraseTexts = emptyMap(),
            similarArabicPreviews = emptyMap(),
            previewTajweed = emptyMap(),
            rewayahTextFailed = false,
            ayahThemes = emptyList(),
            translations = emptyList(),
            otherTranslations = emptyList(),
            tafseer = null,
            tafseerPassages = emptyList(),
            arabicText = if (sameVerses) current.arabicText else "",
            copyArabicText = if (sameVerses) current.copyArabicText else "",
            arabicTajweed = TajweedSpanSet(),
        )
    }

    try {
        val selection = resolveSelection()
        if (handle.isCancelled) return
        // Another rewayah's verses are their units' own words. Words no verse holds (the
        // unnumbered basmala, studied in Word Study only) are read as the Hafs verse's slots.
        val readsHafsKeys = rewayah == RewayahId.HAFS || wordStudyOnly
        val qulVerse = selection.qulVerseKey.takeUnless { wordStudyOnly }
        coroutineScope {
            val arabicDeferred = selectionKeys.filter { readsHafsKeys }.map { vk ->
                async { vk to gateway.getMarkedVerseText(vk, rewayah, handle.ffiToken) }
            }
            val paletteDef = async { gateway.getHighlightPalette(handle.ffiToken) }
            val bookmarksDef = async { repository.observeBookmarks().first() }
            val highlightsDef = async { repository.observeHighlights().first() }
            val similarGateDef = async {
                qulVerse != null && gateway.hasSimilarVerses(qulVerse, handle.ffiToken)
            }
            val phrasesGateDef = async {
                qulVerse != null && gateway.hasSharedPhrases(qulVerse, handle.ffiToken)
            }

            val arabicByKey = arabicDeferred.awaitAll().toMap()
            val texts = if (readsHafsKeys) {
                selectionKeys.mapNotNull { arabicByKey[it]?.takeIf { t -> t.isNotBlank() } }
            } else {
                selection.rewayahVerses.map { it.text }
            }
            val swatches = paletteDef.await()
            val allBookmarks = bookmarksDef.await()
            val allHighlights = highlightsDef.await()
            val hasSimilar = similarGateDef.await()
            val hasPhrases = phrasesGateDef.await()

            if (handle.isCancelled) return@coroutineScope

            val marks = marksOf(rewayah, selection.rewayahVerses)
            val bookmarkedKeys = allBookmarks.shownIn(rewayah) { it.anchor }.map { it.verseKey.asKeyString() }.toSet()
            // As RN: the row says Remove only when every selected verse has a mark.
            val isBookmarkedNow = if (marks != null) {
                selection.rewayahVerses.all { marks[it.key]?.bookmarkRowKeys.orEmpty().isNotEmpty() }
            } else {
                selection.rewayahVerses.map { it.hafsKeys }
                    .ifEmpty { selectionKeys.map { listOf(it.asKeyString()) } }
                    .all { keys -> keys.any(bookmarkedKeys::contains) }
            }
            val activeHl = if (marks != null) {
                marks[selection.rewayahVerses.first().key]?.let { highlightOf(it, allHighlights, rewayah) }
            } else {
                allHighlights.shownIn(rewayah) { it.anchor }
                    .firstOrNull { it.verseKey == verseKey && it.colorHex.isNotBlank() }
            }

            _state.update { current ->
                current.copy(
                    verseKey = verseKey,
                    selectionVerseKeys = selectionKeys,
                    rewayah = rewayah,
                    arabicText = texts.joinToString(" "),
                    // The basmala of Word Study only is no verse to copy.
                    copyArabicText = if (rewayah != RewayahId.HAFS && readsHafsKeys) {
                        ""
                    } else {
                        RewayahVerseText.joinVerseTexts(texts)
                    },
                    highlightSwatches = swatches,
                    isBookmarked = isBookmarkedNow,
                    activeHighlight = activeHl,
                    annotationsHydrated = true,
                    hasSimilarVerses = hasSimilar,
                    hasSharedPhrases = hasPhrases,
                    // A verse that starts inside a Hafs verse opens Word Study on its own first word.
                    selectedWordPosition = current.selectedWordPosition
                        ?: selection.rewayahVerses.firstOrNull()?.firstWordPosition?.takeIf { it > 1 },
                    isLoadingHub = false,
                )
            }

            if (rewayah == RewayahId.HAFS) {
                val tajweed = gateway.getVerseTajweed(
                    selectionKeys.map { it to arabicByKey[it].orEmpty() },
                    handle.ffiToken,
                )
                if (!handle.isCancelled) _state.update { it.copy(arabicTajweed = tajweed) }
            }
        }

        // If opened directly on a sub-screen (e.g. Word Study from Reading List/Player), load it lazily now.
        val currentScreen = _state.value.activeScreen
        if (currentScreen != VerseSheetScreen.MENU) {
            loadActiveScreenIfNeeded(currentScreen)
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_HUB, error)
    } finally {
        if (releaseToken(SLOT_HUB, handle)) _state.update { it.copy(isLoadingHub = false) }
    }
}

/**
 * Names the selected verses in a non-Hafs rewayah's own numbering, once per selection. Screens
 * call it too, so that none loads for the bare Hafs keys while the hub is still loading.
 */
internal suspend fun VerseStudyStateController.resolveSelection(): VerseStudyUiState {
    val snapshot = _state.value
    if (snapshot.rewayah == RewayahId.HAFS || snapshot.rewayahVerses.isNotEmpty() || snapshot.wordStudyOnly) {
        return snapshot
    }
    val verses = gateway.getRewayahVerses(
        rewayah = snapshot.rewayah,
        unitKeys = snapshot.unitKeys,
        hafsKeys = snapshot.effectiveSelectionKeys,
    )
    return _state.updateAndGet { current ->
        val sameSelection = current.rewayah == snapshot.rewayah &&
            current.unitKeys == snapshot.unitKeys &&
            current.effectiveSelectionKeys == snapshot.effectiveSelectionKeys
        if (sameSelection) {
            current.copy(rewayahVerses = verses.orEmpty(), rewayahVersesFailed = verses == null)
        } else {
            current
        }
    }
}

internal suspend fun VerseStudyStateController.copyTextOf(selection: VerseStudyUiState, cancel: FfiCancellationToken?): String =
    RewayahVerseText.joinVerseTexts(
        if (selection.rewayah == RewayahId.HAFS) {
            selection.effectiveSelectionKeys.map {
                gateway.getMarkedVerseText(it, selection.rewayah, cancel)
            }
        } else {
            selection.rewayahVerses.map { it.text }
        },
    )

/** Makes sure copy and share have the selected verses' text, also right after the sheet opens. */
internal suspend fun VerseStudyStateController.ensureCopyTextLoaded() {
    if (_state.value.copyArabicText.isNotBlank()) return
    val selection = resolveSelection()
    val text = copyTextOf(selection, null)
    _state.update { current ->
        if (current.effectiveSelectionKeys == selection.effectiveSelectionKeys &&
            current.unitKeys == selection.unitKeys &&
            current.rewayah == selection.rewayah
        ) {
            current.copy(copyArabicText = text)
        } else {
            current
        }
    }
}

/**
 * The rows that mark [verses] of a rewayah other than Hafs, by the verse's own number; null in Hafs and
 * when they cannot be read, where the rows of its Hafs verses count.
 */
internal suspend fun VerseStudyStateController.marksOf(
    rewayah: RewayahId,
    verses: List<RewayahVerse>,
): Map<String, FfiUnitAnnotationMarks>? {
    val source = unitMarksSource ?: return null
    if (rewayah == RewayahId.HAFS || verses.isEmpty()) return null
    return verses.map { it.surah }.distinct()
        .flatMap { source.marksOf(rewayah, it) ?: return null }
        .associateBy { it.unitKey }
}
