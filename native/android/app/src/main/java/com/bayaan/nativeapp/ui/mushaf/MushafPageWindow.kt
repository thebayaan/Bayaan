package com.bayaan.nativeapp.ui.mushaf

import androidx.lifecycle.viewModelScope
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseKey
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch

/** Digital Khatt type size for a line one unit wide (`SkiaPage.tsx` 1000 * 0.9 / 16200). */
private const val DK_FONT_SIZE_PER_LINE_WIDTH = 900f / 16200f

fun MushafViewModel.onViewportMeasured(widthDp: Float, heightDp: Float) {
    val safeW = widthDp.coerceAtLeast(120f)
    val safeH = heightDp.coerceAtLeast(200f)
    val changed = kotlin.math.abs(safeW - viewportWidthDp) >= 2f ||
        kotlin.math.abs(safeH - viewportHeightDp) >= 2f
    if (!changed) return
    viewportWidthDp = safeW
    viewportHeightDp = safeH
    if (!_uiState.value.renderer.usesQcfGlyphs(_uiState.value.rewayah)) {
        loadWindowAround(_uiState.value.currentPage, forceReload = true)
    }
}

internal fun MushafViewModel.activeWindowFor(centerPage: Int, mode: MushafReadingMode): Set<Int> {
    val showsSpread = mode == MushafReadingMode.DUAL_SPREAD ||
        (isSpreadVisible && mode == MushafReadingMode.CLASSIC_PAGE)
    return if (showsSpread) {
        val spreads = buildMushafSpreads(TOTAL_MUSHAF_PAGES)
        val spreadIdx = spreadIndexForMushafPage(centerPage, TOTAL_MUSHAF_PAGES)
        val pages = mutableSetOf<Int>()
        for (idx in (spreadIdx - 1)..(spreadIdx + 1)) {
            val pair = spreads.getOrNull(idx) ?: continue
            pages += pair.rightPage
            if (pair.leftPage != null) pages += pair.leftPage
        }
        pages
    } else {
        val minPage = (centerPage - 1).coerceAtLeast(1)
        val maxPage = (centerPage + 1).coerceAtMost(TOTAL_MUSHAF_PAGES)
        (minPage..maxPage).toSet()
    }
}

internal fun MushafViewModel.loadWindowAround(centerPage: Int, forceReload: Boolean) {
    val state = _uiState.value
    val renderer = state.renderer
    val rewayah = state.rewayah
    val effectiveScript = state.script
    val darkMode = state.themeSpec.isDark
    val tajweedEnabled = state.tajweedEnabled
    val showDiffs = state.showRewayahDiffs && rewayah != RewayahId.HAFS
    val showThemes = state.showThemes
    val allahColorKey = state.allahNameHighlightColorKey
    val numbering = state.language.numberingSystem
    val useQcf = renderer.usesQcfGlyphs(rewayah)
    val windowPages = activeWindowFor(centerPage, state.readingMode)

    if (forceReload) {
        layoutGeneration += 1L
    }
    val expectedGen = layoutGeneration

    // Cancel jobs outside the active window (triggers FfiCancellationToken.cancel() in Rust!)
    val stalePages = activePageJobs.keys.filter { it !in windowPages || forceReload }
    for (stale in stalePages) {
        activePageJobs.remove(stale)?.cancel()
    }

    _uiState.update { current ->
        val trimmed = if (forceReload) {
            emptyMap()
        } else {
            current.pageDataMap.filterKeys { it in windowPages }
        }
        // A page that failed is tried again whenever the reader comes back to it.
        val failed: Set<Int> = if (forceReload) {
            emptySet()
        } else {
            current.failedPages.filterTo(HashSet()) { it in windowPages && it != centerPage }
        }
        current.copy(
            pageDataMap = trimmed,
            failedPages = failed,
            isLoading = centerPage !in trimmed,
        )
    }

    // Prefetch Rust Mushaf SQLite pages around currentPage off-main
    viewModelScope.launch {
        try {
            repository.prefetchMushafNeighbors(effectiveScript, rewayah, centerPage)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Throwable) {
            // Best-effort neighbor prefetch
        }
    }

    val widthDp = viewportWidthDp
    val heightDp = viewportHeightDp

    windowPages.forEach { targetPage ->
        // Do not restart already-loaded OR already-active neighbor jobs when !forceReload (MAJOR-5)
        if (!forceReload && (targetPage in _uiState.value.pageDataMap || activePageJobs[targetPage]?.isActive == true)) {
            return@forEach
        }
        activePageJobs.remove(targetPage)?.cancel()
        var launchedJob: Job? = null
        val job = viewModelScope.launch {
            try {
                // In a scope of its own, a call that fails ends only this page.
                val data = coroutineScope {
                    val shapedResultDeferred = async {
                        if (useQcf) {
                            null
                        } else {
                            repository.shapeMushafPageForRenderer(
                                renderer = renderer,
                                rewayah = rewayah,
                                pageNumber = targetPage,
                                viewportWidth = widthDp,
                                viewportHeight = heightDp,
                                darkMode = darkMode,
                                tajweedEnabled = tajweedEnabled,
                                fontSizePx = widthDp * DK_FONT_SIZE_PER_LINE_WIDTH,
                            )
                        }
                    }
                    val decorationsDeferred = async {
                        repository.getPageDecorations(
                            script = effectiveScript,
                            rewayah = rewayah,
                            pageNumber = targetPage,
                            numbering = numbering,
                        )
                    }
                    val diffsDeferred = async {
                        if (showDiffs && !useQcf) {
                            orNull { repository.getPageRewayahDiffs(effectiveScript, rewayah, targetPage) }
                        } else {
                            null
                        }
                    }
                    val allahSpansDeferred = async {
                        if (allahColorKey != null && !useQcf) {
                            orNull {
                                repository.getPageAllahNameSpansColored(
                                    script = effectiveScript,
                                    rewayah = rewayah,
                                    pageNumber = targetPage,
                                    colorKey = allahColorKey,
                                    darkMode = darkMode,
                                )
                            }.orEmpty()
                        } else {
                            emptyList()
                        }
                    }
                    val allahWordKeysDeferred = async {
                        if (allahColorKey != null && useQcf) {
                            orNull { repository.getPageAllahNameWordKeys(effectiveScript, rewayah, targetPage) }
                                .orEmpty()
                        } else {
                            emptySet()
                        }
                    }
                    val themeZebraDeferred = async {
                        if (showThemes) evenThemeVerses(effectiveScript, rewayah, targetPage) else emptySet()
                    }
                    val basmalaDeferred = async {
                        repository.getRewayahBasmalaText(rewayah, null)
                    }

                    val shapedResult = shapedResultDeferred.await()
                    val fallbackReason = shapedResult?.resolution?.fallbackReason?.takeIf { it.isNotBlank() }
                    if (fallbackReason != null && shapedResult.resolution.hafsOnlyGated) {
                        val noticeKey = renderer to rewayah
                        if (lastFallbackNoticeKey != noticeKey) {
                            lastFallbackNoticeKey = noticeKey
                            emitToast(
                                mapRendererFallbackToast(
                                    fallbackReason = fallbackReason,
                                    hafsOnlyGated = true,
                                    rewayah = rewayah,
                                    fontName = fontLabel(),
                                ),
                            )
                        }
                    }

                    MushafPageRenderData(
                        pageNumber = targetPage,
                        shapedPage = shapedResult?.page,
                        decorations = decorationsDeferred.await(),
                        rewayahDiffs = diffsDeferred.await(),
                        allahNameSpans = allahSpansDeferred.await(),
                        allahNameWordKeys = allahWordKeysDeferred.await(),
                        themeZebraVerses = themeZebraDeferred.await(),
                        basmalaText = basmalaDeferred.await(),
                    )
                }
                val joined: Map<VerseKey, Set<VerseKey>> = if (rewayah == RewayahId.HAFS) {
                    emptyMap()
                } else {
                    joinedHafsVersesOn(effectiveScript, rewayah, targetPage)
                }

                if (!useQcf && data.shapedPage == null) {
                    // Without its database a page has no text. Before the first launch's files are
                    // copied that is no failure: observeHydration loads the page again.
                    if (repository.isHydrated.value) onPageFailed(targetPage, rewayah, expectedGen)
                    return@launch
                }
                if (rewayah != RewayahId.HAFS) readableRewayat += rewayah

                _uiState.update { current ->
                    val stillMatchesConfig = layoutGeneration == expectedGen &&
                        current.renderer == renderer &&
                        current.rewayah == rewayah &&
                        current.themeSpec.isDark == darkMode &&
                        current.tajweedEnabled == tajweedEnabled &&
                        (current.showRewayahDiffs && current.rewayah != RewayahId.HAFS) == showDiffs &&
                        current.showThemes == showThemes &&
                        current.allahNameHighlightColorKey == allahColorKey &&
                        viewportWidthDp == widthDp &&
                        viewportHeightDp == heightDp
                    val active = activeWindowFor(current.currentPage, current.readingMode)
                    if (stillMatchesConfig && targetPage in active) {
                        current.copy(
                            pageDataMap = current.pageDataMap + (targetPage to data),
                            joinedHafsVerses = current.joinedHafsVerses + joined,
                            isLoading = false,
                        )
                    } else {
                        current
                    }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // A half-copied file fails too, and is no failure either.
                if (repository.isHydrated.value) onPageFailed(targetPage, rewayah, expectedGen)
            } finally {
                // Identity-checked cleanup so a cancelled old job never clobbers a replacement job
                val self = launchedJob
                if (self != null && activePageJobs[targetPage] === self) {
                    activePageJobs.remove(targetPage)
                }
            }
        }
        launchedJob = job
        activePageJobs[targetPage] = job
    }
}

private fun MushafViewModel.onPageFailed(pageNumber: Int, rewayah: RewayahId, generation: Long) {
    if (generation != layoutGeneration) return
    _uiState.update {
        it.copy(
            failedPages = it.failedPages + pageNumber,
            isLoading = if (it.currentPage == pageNumber) false else it.isLoading,
        )
    }
    if (pageNumber == _uiState.value.currentPage) showHafsInstead(rewayah)
}
