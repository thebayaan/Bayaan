package com.bayaan.nativeapp.ui.study

import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_ROOT
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.update

/** Direct Root Explorer entry by Rust root ID (`searchRootById`). */
internal suspend fun VerseStudyStateController.openRootSearchById(
    rootId: Long,
    lemmaId: Long? = null,
    rootLabel: String = "",
) {
    _state.update { current ->
        current.copy(
            rootTarget = RootSearchTarget(
                rootText = rootLabel,
                rootId = rootId,
                initialLemma = null,
                returnVerseKey = current.verseKey,
                returnWordPosition = current.selectedWordPosition,
                returnScreen = current.rootOrigin,
            ),
            rootSearchResult = null,
            selectedRootLemmaId = lemmaId,
            rootArabicPreviews = emptyMap(),
            activeScreen = VerseSheetScreen.ROOT_SEARCH,
        )
    }
    loadRootSearchById(rootId, lemmaId)
}

internal val VerseStudyUiState.rootOrigin: VerseSheetScreen
    get() = if (activeScreen == VerseSheetScreen.WORD_BY_WORD) activeScreen else VerseSheetScreen.WORD_STUDY

internal suspend fun VerseStudyStateController.loadRootSearch(rootText: String, initialLemma: String?) {
    val handle = acquireToken(SLOT_ROOT)
    _state.update { it.copy(isLoadingRootSearch = true) }
    try {
        var resolved = gateway.searchRoot(rootText, handle.ffiToken)
        if (resolved == null) {
            val compact = rootText.replace(" ", "")
            val allRoots = gateway.searchAllRoots(handle.ffiToken)
            val matched = allRoots.firstOrNull {
                it.root == rootText || it.root.replace(" ", "") == compact
            }
            if (matched != null) {
                resolved = gateway.searchRootById(matched.id, null, handle.ffiToken)
            }
        }
        if (handle.isCancelled) return

        if (resolved == null) {
            _state.update { it.copy(rootSearchResult = null, isLoadingRootSearch = false) }
            return
        }

        val lemmas = resolved.lemmas.ifEmpty {
            gateway.searchRootLemmas(resolved.root.id, handle.ffiToken)
        }
        val matchedLemma = initialLemma?.trim()?.takeIf { it.isNotEmpty() }?.let { wanted ->
            lemmas.firstOrNull { it.lemma?.trim() == wanted }
        }
        val finalResult = if (matchedLemma != null) {
            gateway.searchRootById(resolved.root.id, matchedLemma.id, handle.ffiToken) ?: resolved
        } else {
            resolved
        }
        if (handle.isCancelled) return

        val previews = loadArabicPreviewsCancellably(
            keys = finalResult.hits.take(30).map { it.verseKey },
            existing = _state.value.rootArabicPreviews,
            rewayah = RewayahId.HAFS,
            handle = handle,
        )
        if (handle.isCancelled) return

        _state.update { current ->
            current.copy(
                rootSearchResult = finalResult.copy(lemmas = lemmas),
                selectedRootLemmaId = matchedLemma?.id,
                rootArabicPreviews = current.rootArabicPreviews + previews,
                isLoadingRootSearch = false,
            )
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_ROOT, error)
    } finally {
        if (releaseToken(SLOT_ROOT, handle)) _state.update { it.copy(isLoadingRootSearch = false) }
    }
}

internal suspend fun VerseStudyStateController.loadRootSearchById(rootId: Long, lemmaId: Long?) {
    val handle = acquireToken(SLOT_ROOT)
    _state.update { it.copy(isLoadingRootSearch = true, selectedRootLemmaId = lemmaId) }
    try {
        val result = gateway.searchRootById(rootId, lemmaId, handle.ffiToken)
        if (handle.isCancelled) return
        if (result == null) {
            _state.update { it.copy(isLoadingRootSearch = false) }
            return
        }
        val lemmas = result.lemmas.ifEmpty {
            _state.value.rootSearchResult?.lemmas.orEmpty()
                .ifEmpty { gateway.searchRootLemmas(rootId, handle.ffiToken) }
        }
        val previews = loadArabicPreviewsCancellably(
            keys = result.hits.take(30).map { it.verseKey },
            existing = _state.value.rootArabicPreviews,
            rewayah = RewayahId.HAFS,
            handle = handle,
        )
        if (handle.isCancelled) return

        _state.update { current ->
            current.copy(
                rootTarget = current.rootTarget?.copy(
                    rootText = result.root.root,
                    rootId = result.root.id,
                ),
                rootSearchResult = result.copy(lemmas = lemmas),
                selectedRootLemmaId = lemmaId,
                rootArabicPreviews = current.rootArabicPreviews + previews,
                isLoadingRootSearch = false,
            )
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_ROOT, error)
    } finally {
        if (releaseToken(SLOT_ROOT, handle)) _state.update { it.copy(isLoadingRootSearch = false) }
    }
}
