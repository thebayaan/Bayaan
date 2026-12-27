package com.bayaan.nativeapp.ui.study

import com.bayaan.nativeapp.core.model.DEFAULT_TRANSLATION_ID
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.share.HafsVersePart
import com.bayaan.nativeapp.share.RewayahVerseText
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_TAFSEER
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_THEMES
import com.bayaan.nativeapp.ui.study.VerseStudyStateController.Companion.SLOT_TRANSLATION
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.update

/** Sub-screen 1: Multi-edition Translations (lazily & cancellably loaded). */
internal suspend fun VerseStudyStateController.ensureTranslationsLoaded(force: Boolean = false) {
    val snapshot = resolveSelection()
    if (!force && (snapshot.translationsLoaded || isLoading(SLOT_TRANSLATION))) return
    val handle = acquireToken(SLOT_TRANSLATION)
    _state.update { it.copy(isLoadingTranslations = true) }
    try {
        val keys = snapshot.studyVerseKeys
        val divided = RewayahVerseText.hafsParts(snapshot.rewayahVerses).associateBy(HafsVersePart::hafsKey)
        val noteFor = { vk: VerseKey ->
            divided[vk.asKeyString()]?.let {
                RewayahVerseText.dividedVerseNote(it, gateway.rewayahShortLabel(snapshot.rewayah, false))
            }
        }
        val editionIds = snapshot.selectedTranslationIds
        val catalog = snapshot.availableTranslations
            .takeIf { it.isNotEmpty() && SLOT_TRANSLATION !in staleEditionLists }
            ?: gateway.getAvailableTranslations(handle.ffiToken)
        val allIds = editionIds + catalog.map { it.identifier }.filter { it !in editionIds }
        val loaded = VerseTranslationAggregator.aggregate(keys, allIds, noteFor) { vk, ids ->
            gateway.getParallelTranslations(vk, ids, handle.ffiToken)
        }
        if (handle.isCancelled) return
        staleEditionLists -= SLOT_TRANSLATION
        var (selected, others) = loaded.partition { it.editionId in editionIds }
        // None of the chosen editions is on the phone: the default one stands in (`getEffectiveTranslationId`).
        if (selected.none { it.text.isNotBlank() }) {
            val (standIn, rest) = others.partition { it.editionId == DEFAULT_TRANSLATION_ID }
            selected = standIn
            others = rest
        }
        _state.update { current ->
            current.copy(
                availableTranslations = catalog,
                translations = selected,
                otherTranslations = others.filter { it.text.isNotBlank() },
                translationsLoaded = true,
                isLoadingTranslations = false,
            )
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_TRANSLATION, error)
    } finally {
        if (releaseToken(SLOT_TRANSLATION, handle)) _state.update { it.copy(isLoadingTranslations = false) }
    }
}

/** Sub-screen 2: Tafseer (114-chapter / verse editions with AST sections). */
internal suspend fun VerseStudyStateController.ensureTafseerLoaded(force: Boolean = false) {
    val snapshot = resolveSelection()
    if (!force && (snapshot.tafseerLoaded || isLoading(SLOT_TAFSEER))) return
    val handle = acquireToken(SLOT_TAFSEER)
    _state.update { it.copy(isLoadingTafseer = true) }
    try {
        val keys = if (snapshot.isRange) listOf(snapshot.verseKey) else snapshot.studyVerseKeys
        val tafseerId = snapshot.selectedTafseerId
        coroutineScope {
            val catalogDef = async {
                snapshot.availableTafaseer
                    .takeIf { it.isNotEmpty() && SLOT_TAFSEER !in staleEditionLists }
                    ?: gateway.getAvailableTafaseer(handle.ffiToken)
            }
            val tafDef = keys.map { key ->
                async { gateway.getVerseTafseer(key, tafseerId, handle.ffiToken) }
            }
            val catalog = catalogDef.await()
            val loaded = tafDef.awaitAll().filterNotNull()
                .distinctBy { Triple(it.surahNumber, it.fromAyah, it.toAyah) }
            if (handle.isCancelled) return@coroutineScope
            staleEditionLists -= SLOT_TAFSEER
            _state.update { current ->
                current.copy(
                    availableTafaseer = catalog,
                    tafseer = loaded.firstOrNull(),
                    tafseerPassages = loaded,
                    tafseerLoaded = true,
                    isLoadingTafseer = false,
                )
            }
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_TAFSEER, error)
    } finally {
        if (releaseToken(SLOT_TAFSEER, handle)) _state.update { it.copy(isLoadingTafseer = false) }
    }
}

/** Sub-screen 8: Ayah Themes (strictly from Rust `themesForVerse` — ZERO hardcoded catalog). */
internal suspend fun VerseStudyStateController.ensureAyahThemesLoaded(force: Boolean = false) {
    val snapshot = resolveSelection()
    if (!force && (snapshot.ayahThemesLoaded || isLoading(SLOT_THEMES))) return
    val handle = acquireToken(SLOT_THEMES)
    _state.update { it.copy(isLoadingAyahThemes = true) }
    try {
        val themeVerse = if (snapshot.rewayah == RewayahId.HAFS) {
            snapshot.verseKey
        } else {
            snapshot.studyVerseKeys.first()
        }
        val themes = gateway.getThemesForVerse(themeVerse, snapshot.rewayah, handle.ffiToken)
            .filter { it.themeTitle.isNotBlank() }
        if (handle.isCancelled) return
        _state.update { current ->
            current.copy(
                ayahThemes = themes,
                ayahThemesLoaded = true,
                isLoadingAyahThemes = false,
            )
        }
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        logLoadFailure(SLOT_THEMES, error)
    } finally {
        if (releaseToken(SLOT_THEMES, handle)) _state.update { it.copy(isLoadingAyahThemes = false) }
    }
}
