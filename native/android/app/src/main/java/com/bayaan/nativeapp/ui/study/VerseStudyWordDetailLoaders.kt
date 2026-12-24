package com.bayaan.nativeapp.ui.study

import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.model.WordStudyBundle
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_GHARIB
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_RASM
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_READINGS
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_WBW
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_WORDS_TAB
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.update

/** Sub-screen 5: Gharib al-Quran (rare vocabulary via Rust `gharibForVerse`). */
internal suspend fun VerseStudyStateController.ensureGharibLoaded(force: Boolean = false) {
    val snapshot = resolveSelection()
    if (!force && (snapshot.gharibLoaded || isLoading(SLOT_GHARIB))) return
    val handle = acquireToken(SLOT_GHARIB)
    _state.update { it.copy(isLoadingGharib = true) }
    try {
        val key = snapshot.activeWordVerse
        coroutineScope {
            val entriesDef = async { gateway.getGharibForVerse(key, handle.ffiToken) }
            val sourcesDef = async {
                if (snapshot.gharibSources.isNotEmpty() && !force) {
                    snapshot.gharibSources
                } else {
                    gateway.getGharibSources(handle.ffiToken)
                }
            }
            val entries = entriesDef.await()
            val sources = sourcesDef.await()
            if (handle.isCancelled) return@coroutineScope
            _state.update { current ->
                val existing = current.wordStudy
                val updatedBundle = existing?.copy(
                    gharibEntries = entries,
                    sources = (sources + current.rasmSources).distinctBy { it.id },
                ) ?: WordStudyBundle(
                    verseKey = key,
                    irabWords = emptyList(),
                    irabPassages = emptyList(),
                    gharibEntries = entries,
                    rasmNotes = emptyList(),
                    sources = sources,
                )
                current.copy(
                    wordStudy = updatedBundle,
                    gharibSources = sources,
                    gharibLoaded = true,
                    isLoadingGharib = false,
                )
            }
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_GHARIB, error)
    } finally {
        if (releaseToken(SLOT_GHARIB, handle)) _state.update { it.copy(isLoadingGharib = false) }
    }
}

/** Sub-screen 6: Rasm al-Uthmani (orthography via Rust `rasmForVerse` with UTF-16 marks). */
internal suspend fun VerseStudyStateController.ensureRasmLoaded(force: Boolean = false) {
    val snapshot = resolveSelection()
    if (!force && (snapshot.rasmLoaded || isLoading(SLOT_RASM))) return
    val handle = acquireToken(SLOT_RASM)
    _state.update { it.copy(isLoadingRasm = true) }
    try {
        val key = snapshot.activeWordVerse
        coroutineScope {
            val notesDef = async { gateway.getRasmForVerse(key, handle.ffiToken) }
            val sourcesDef = async {
                if (snapshot.rasmSources.isNotEmpty() && !force) {
                    snapshot.rasmSources
                } else {
                    gateway.getRasmSources(handle.ffiToken)
                }
            }
            val notes = notesDef.await()
            val sources = sourcesDef.await()
            if (handle.isCancelled) return@coroutineScope
            _state.update { current ->
                val existing = current.wordStudy
                val updatedBundle = existing?.copy(
                    rasmNotes = notes,
                    sources = (current.gharibSources + sources).distinctBy { it.id },
                ) ?: WordStudyBundle(
                    verseKey = key,
                    irabWords = emptyList(),
                    irabPassages = emptyList(),
                    gharibEntries = emptyList(),
                    rasmNotes = notes,
                    sources = sources,
                )
                current.copy(
                    wordStudy = updatedBundle,
                    rasmSources = sources,
                    rasmLoaded = true,
                    isLoadingRasm = false,
                )
            }
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_RASM, error)
    } finally {
        if (releaseToken(SLOT_RASM, handle)) _state.update { it.copy(isLoadingRasm = false) }
    }
}

/** Sub-screen 9: Qira'at / 8 Rewayat Differences (strictly from Rust `mushafVerseReadings`). */
internal suspend fun VerseStudyStateController.ensureReadingsLoaded(force: Boolean = false) {
    val snapshot = resolveSelection()
    if (!force && (snapshot.readingsLoaded || isLoading(SLOT_READINGS))) return
    val handle = acquireToken(SLOT_READINGS)
    _state.update { it.copy(isLoadingReadings = true) }
    try {
        val readings = gateway.getVerseReadings(snapshot.activeWordVerse, handle.ffiToken)
        if (handle.isCancelled) return
        _state.update { current ->
            current.copy(
                rewayahReadings = readings,
                readingsLoaded = true,
                isLoadingReadings = false,
            )
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_READINGS, error)
    } finally {
        if (releaseToken(SLOT_READINGS, handle)) _state.update { it.copy(isLoadingReadings = false) }
    }
}

internal fun VerseStudyStateController.showWordVerse(verseKey: VerseKey, position: Int? = null) {
    for (slot in listOf(SLOT_WBW, SLOT_WORDS_TAB, SLOT_GHARIB, SLOT_RASM, SLOT_READINGS)) {
        activeTokens.remove(slot)?.close()
    }
    _state.update {
        it.copy(
            wordVerseKey = verseKey,
            selectedWordPosition = position,
            wordStudyShowAll = it.wordStudyShowAll && position == null,
            wordsLoadFailed = false,
            wbwWords = emptyList(),
            wordTajweed = emptyMap(),
            wordStudy = null,
            wordStudyWordsTab = null,
            rewayahReadings = emptyList(),
            wbwLoaded = false,
            wordStudyWordsLoaded = false,
            gharibLoaded = false,
            rasmLoaded = false,
            readingsLoaded = false,
            isLoadingWbw = false,
            isLoadingWordStudyWords = false,
            isLoadingGharib = false,
            isLoadingRasm = false,
            isLoadingReadings = false,
        )
    }
}
