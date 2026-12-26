package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.MushafRenderer
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.TOTAL_MUSHAF_PAGES
import com.bayaan.nativeapp.core.model.VerseHighlight
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.hifz.MushafRecitationOverlayState
import com.bayaan.nativeapp.ui.hifz.MushafRecitationWordMark
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.RealDensity
import kotlin.math.abs
import kotlinx.coroutines.flow.distinctUntilChanged

/** Facing two-page RTL Mushaf spread matching Rust `FfiPageSpread` (strictly 604 pages = 302 spreads). */
@Immutable
data class MushafSpreadPair(
    val spreadIndex: Int,
    val rightPage: Int,
    val leftPage: Int?,
)

internal fun buildMushafSpreads(totalPages: Int = TOTAL_MUSHAF_PAGES): List<MushafSpreadPair> {
    val safeTotal = totalPages.coerceIn(1, TOTAL_MUSHAF_PAGES)
    val count = (safeTotal + 1) / 2
    return List(count) { idx ->
        val right = idx * 2 + 1
        val left = (right + 1).takeIf { it <= safeTotal }
        MushafSpreadPair(spreadIndex = idx, rightPage = right, leftPage = left)
    }
}

internal fun spreadIndexForMushafPage(page: Int, totalPages: Int = TOTAL_MUSHAF_PAGES): Int {
    val safeTotal = totalPages.coerceIn(1, TOTAL_MUSHAF_PAGES)
    val clamped = page.coerceIn(1, safeTotal)
    return (clamped - 1) / 2
}

/** Immutable page-data map wrapper so [MushafSpreadView] avoids an unstable raw `Map` parameter. */
@Immutable
data class MushafPageDataMap(
    val pages: Map<Int, MushafPageRenderData> = emptyMap(),
) {
    operator fun get(pageNumber: Int): MushafPageRenderData? = pages[pageNumber]
}

/**
 * Dual-Page Tablet / Landscape Mushaf Spread (`[ Even Left Page | 12dp Center Binding Spine | Odd Right Page ]`).
 *
 * Follows authentic physical-book RTL Mushaf layout:
 * - Odd page (e.g. Page 1) sits on the physical RIGHT.
 * - Even page (e.g. Page 2) sits on the physical LEFT.
 * - `HorizontalPager(reverseLayout = true, beyondViewportPageCount = 1)` under explicit
 *   `LayoutDirection.Ltr` guarantees consistent right-to-left page turning across all 20 locales.
 */
@Composable
fun MushafSpreadView(
    currentPage: Int,
    pages: MushafPageDataMap,
    repository: BayaanRepository,
    renderer: MushafRenderer,
    rewayah: RewayahId,
    pageDesign: MushafPageDesign,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    showRewayahDiffs: Boolean,
    allahNameHighlightEnabled: Boolean,
    allahNameColor: Color?,
    activePlayingVerses: Set<VerseKey>,
    userAnnotations: MushafUserAnnotations,
    searchHighlightedVerse: VerseKey?,
    arabicTextWeight: MushafTextWeight,
    onViewportMeasured: (widthDp: Float, heightDp: Float) -> Unit,
    onSpreadSettled: (primaryRightPage: Int) -> Unit,
    onToggleImmersive: () -> Unit,
    onLongPressDk: (pageNumber: Int, hit: DkLongPressHit) -> Unit,
    onLongPressQcf: (pageNumber: Int, dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) -> Unit,
    onLongPressNotReady: () -> Unit,
    modifier: Modifier = Modifier,
    playingBasmalaSurah: Int? = null,
    recitation: MushafRecitationOverlayState = MushafRecitationOverlayState.Dormant,
    onRecitationMarkTap: (MushafRecitationWordMark) -> Unit = {},
    /** The words of [searchHighlightedVerse] to flash; empty: all of it. */
    searchHighlightedWordPositions: Set<Int> = emptySet(),
) {
    val outerLayoutDirection = LocalLayoutDirection.current
    val spreads = remember { buildMushafSpreads(TOTAL_MUSHAF_PAGES) }
    val initialSpreadIdx = spreadIndexForMushafPage(currentPage)
        .coerceIn(0, (spreads.size - 1).coerceAtLeast(0))

    val pagerState = rememberPagerState(
        initialPage = initialSpreadIdx,
        pageCount = { spreads.size },
    )

    // Sync pager when user jumps via MushafSearchView, Scrubber, or Follow-Along Auto-Turn
    LaunchedEffect(currentPage) {
        val targetSpread = spreadIndexForMushafPage(currentPage)
            .coerceIn(0, (spreads.size - 1).coerceAtLeast(0))
        when (abs(pagerState.currentPage - targetSpread)) {
            // A jump back while the last one still turned the page stopped that turn halfway.
            0 -> if (pagerState.currentPageOffsetFraction != 0f) pagerState.animateScrollToPage(targetSpread)
            // Following the recitation onto the next page turns it; a jump is instant.
            1 -> pagerState.animateScrollToPage(targetSpread)
            else -> pagerState.scrollToPage(targetSpread)
        }
    }

    val latestPage by rememberUpdatedState(currentPage)
    LaunchedEffect(pagerState, spreads) {
        snapshotFlow { pagerState.currentPage }
            .distinctUntilChanged()
            .collect { spreadIdx ->
                val pair = spreads.getOrNull(spreadIdx) ?: return@collect
                // A spread that holds the current page keeps it (`spreadPage.ts:spreadPageToShow`):
                // a jump or a rotation to an even page must not move the reader back one page.
                if (latestPage != pair.rightPage && latestPage != pair.leftPage) {
                    onSpreadSettled(pair.rightPage)
                }
            }
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        HorizontalPager(
            state = pagerState,
            reverseLayout = true,
            beyondViewportPageCount = 1,
            key = { spreadIdx -> spreads.getOrNull(spreadIdx)?.rightPage ?: spreadIdx },
            modifier = modifier
                .fillMaxSize()
                .background(if (pageDesign == MushafPageDesign.BOOK) themeSpec.edgeBg else themeSpec.pageBg),
        ) { spreadIdx ->
            val pair = spreads[spreadIdx]
            MushafFacingSpreadItem(
                pair = pair,
                leftData = pair.leftPage?.let { pages[it] },
                rightData = pages[pair.rightPage],
                repository = repository,
                renderer = renderer,
                rewayah = rewayah,
                pageDesign = pageDesign,
                themeSpec = themeSpec,
                tajweedEnabled = tajweedEnabled,
                showRewayahDiffs = showRewayahDiffs,
                allahNameHighlightEnabled = allahNameHighlightEnabled,
                allahNameColor = allahNameColor,
                activePlayingVerses = activePlayingVerses,
                userAnnotations = userAnnotations,
                searchHighlightedVerse = searchHighlightedVerse,
                searchHighlightedWordPositions = searchHighlightedWordPositions,
                arabicTextWeight = arabicTextWeight,
                onViewportMeasured = onViewportMeasured,
                onToggleImmersive = onToggleImmersive,
                onLongPressDk = onLongPressDk,
                onLongPressQcf = onLongPressQcf,
                onLongPressNotReady = onLongPressNotReady,
                outerLayoutDirection = outerLayoutDirection,
                playingBasmalaSurah = playingBasmalaSurah,
                recitation = recitation,
                onRecitationMarkTap = onRecitationMarkTap,
            )
        }
    }
}

/**
 * Compatibility overload accepting raw overlay collections (preserved for Robolectric/Roborazzi
 * snapshot tests while production callers pass immutable [MushafPageDataMap] & [MushafUserAnnotations]).
 */
@Composable
fun MushafSpreadView(
    currentPage: Int,
    pageDataMap: Map<Int, MushafPageRenderData>,
    repository: BayaanRepository,
    renderer: MushafRenderer,
    rewayah: RewayahId,
    pageDesign: MushafPageDesign,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    showRewayahDiffs: Boolean,
    allahNameHighlightEnabled: Boolean,
    allahNameColor: Color?,
    activePlayingVerses: Set<VerseKey>,
    selectedVerseKeys: Set<VerseKey>,
    searchHighlightedVerse: VerseKey?,
    highlightsByVerse: Map<VerseKey, VerseHighlight>,
    bookmarkedVerses: Set<VerseKey>,
    arabicTextWeight: MushafTextWeight,
    onViewportMeasured: (widthDp: Float, heightDp: Float) -> Unit,
    onSpreadSettled: (primaryRightPage: Int) -> Unit,
    onToggleImmersive: () -> Unit,
    onLongPressDk: (pageNumber: Int, hit: DkLongPressHit) -> Unit,
    onLongPressQcf: (pageNumber: Int, dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) -> Unit,
    onLongPressNotReady: () -> Unit,
    modifier: Modifier = Modifier,
    selectedWordIds: Set<Long> = emptySet(),
) {
    val pages = remember(pageDataMap) { MushafPageDataMap(pageDataMap) }
    val userAnnotations = remember(bookmarkedVerses, highlightsByVerse, selectedVerseKeys, selectedWordIds) {
        MushafUserAnnotations(
            bookmarkedVerses = bookmarkedVerses,
            highlightsByVerse = highlightsByVerse,
            selectedVerseKeys = selectedVerseKeys,
            selectedWordIds = selectedWordIds,
        )
    }
    MushafSpreadView(
        currentPage = currentPage,
        pages = pages,
        repository = repository,
        renderer = renderer,
        rewayah = rewayah,
        pageDesign = pageDesign,
        themeSpec = themeSpec,
        tajweedEnabled = tajweedEnabled,
        showRewayahDiffs = showRewayahDiffs,
        allahNameHighlightEnabled = allahNameHighlightEnabled,
        allahNameColor = allahNameColor,
        activePlayingVerses = activePlayingVerses,
        userAnnotations = userAnnotations,
        searchHighlightedVerse = searchHighlightedVerse,
        arabicTextWeight = arabicTextWeight,
        onViewportMeasured = onViewportMeasured,
        onSpreadSettled = onSpreadSettled,
        onToggleImmersive = onToggleImmersive,
        onLongPressDk = onLongPressDk,
        onLongPressQcf = onLongPressQcf,
        onLongPressNotReady = onLongPressNotReady,
        modifier = modifier,
    )
}

@Composable
private fun MushafFacingSpreadItem(
    pair: MushafSpreadPair,
    leftData: MushafPageRenderData?,
    rightData: MushafPageRenderData?,
    repository: BayaanRepository,
    renderer: MushafRenderer,
    rewayah: RewayahId,
    pageDesign: MushafPageDesign,
    themeSpec: ReadingThemeSpec,
    tajweedEnabled: Boolean,
    showRewayahDiffs: Boolean,
    allahNameHighlightEnabled: Boolean,
    allahNameColor: Color?,
    activePlayingVerses: Set<VerseKey>,
    userAnnotations: MushafUserAnnotations,
    searchHighlightedVerse: VerseKey?,
    searchHighlightedWordPositions: Set<Int>,
    arabicTextWeight: MushafTextWeight,
    onViewportMeasured: (widthDp: Float, heightDp: Float) -> Unit,
    onToggleImmersive: () -> Unit,
    onLongPressDk: (pageNumber: Int, hit: DkLongPressHit) -> Unit,
    onLongPressQcf: (pageNumber: Int, dpX: Float, dpY: Float, fallbackHit: QcfLongPressHit?) -> Unit,
    onLongPressNotReady: () -> Unit,
    outerLayoutDirection: LayoutDirection,
    playingBasmalaSurah: Int?,
    recitation: MushafRecitationOverlayState,
    onRecitationMarkTap: (MushafRecitationWordMark) -> Unit,
) {
    // Exact develop-ref DKSpreadView (`main.tsx:544-589`): clean 12dp `edgeBg` gap (`facingGap`)
    // between the two facing pages with zero center vertical line and zero protruding spine crease.
    // Pages stop growing at 640dp and stay centred, so the glyphs never outgrow the line pitch.
    Row(modifier = Modifier.fillMaxSize(), horizontalArrangement = Arrangement.Center) {
        // Physical Left half: Even page (next page in RTL Mushaf order)
        Box(
            modifier = Modifier
                .weight(1f, fill = false)
                .widthIn(max = MaxSpreadPageWidth)
                .fillMaxWidth()
                .fillMaxHeight(),
        ) {
            val leftPage = pair.leftPage
            if (leftPage != null) {
                CompositionLocalProvider(LocalLayoutDirection provides outerLayoutDirection) {
                    RealDensity {
                        MushafPageFrame(
                            pageNumber = leftPage,
                            pageData = leftData,
                            repository = repository,
                            renderer = renderer,
                            rewayah = rewayah,
                            pageDesign = pageDesign,
                            themeSpec = themeSpec,
                            tajweedEnabled = tajweedEnabled,
                            showRewayahDiffs = showRewayahDiffs,
                            allahNameHighlightEnabled = allahNameHighlightEnabled,
                            allahNameColor = allahNameColor,
                            activePlayingVerses = activePlayingVerses,
                            userAnnotations = userAnnotations,
                            searchHighlightedVerse = searchHighlightedVerse,
                            searchHighlightedWordPositions = searchHighlightedWordPositions,
                            arabicTextWeight = arabicTextWeight,
                            onViewportMeasured = onViewportMeasured,
                            onToggleImmersive = onToggleImmersive,
                            onLongPressDk = { hit -> onLongPressDk(leftPage, hit) },
                            onLongPressQcf = { x, y, fb -> onLongPressQcf(leftPage, x, y, fb) },
                            onLongPressNotReady = onLongPressNotReady,
                            symmetricEdges = false,
                            isDualSpreadPane = true,
                            playingBasmalaSurah = playingBasmalaSurah,
                            recitation = recitation,
                            onRecitationMarkTap = onRecitationMarkTap,
                        )
                    }
                }
            }
        }

        // Exact develop-ref facingGap (12dp clean edgeBg separation, no divider or crease shadow)
        Spacer(
            modifier = Modifier
                .width(SpreadGap)
                .fillMaxHeight(),
        )

        // Physical Right half: Odd page (primary page in RTL Mushaf order)
        Box(
            modifier = Modifier
                .weight(1f, fill = false)
                .widthIn(max = MaxSpreadPageWidth)
                .fillMaxWidth()
                .fillMaxHeight(),
        ) {
            CompositionLocalProvider(LocalLayoutDirection provides outerLayoutDirection) {
                RealDensity {
                    MushafPageFrame(
                        pageNumber = pair.rightPage,
                        pageData = rightData,
                        repository = repository,
                        renderer = renderer,
                        rewayah = rewayah,
                        pageDesign = pageDesign,
                        themeSpec = themeSpec,
                        tajweedEnabled = tajweedEnabled,
                        showRewayahDiffs = showRewayahDiffs,
                        allahNameHighlightEnabled = allahNameHighlightEnabled,
                        allahNameColor = allahNameColor,
                        activePlayingVerses = activePlayingVerses,
                        userAnnotations = userAnnotations,
                        searchHighlightedVerse = searchHighlightedVerse,
                        searchHighlightedWordPositions = searchHighlightedWordPositions,
                        arabicTextWeight = arabicTextWeight,
                        onViewportMeasured = onViewportMeasured,
                        onToggleImmersive = onToggleImmersive,
                        onLongPressDk = { hit -> onLongPressDk(pair.rightPage, hit) },
                        onLongPressQcf = { x, y, fb -> onLongPressQcf(pair.rightPage, x, y, fb) },
                        onLongPressNotReady = onLongPressNotReady,
                        symmetricEdges = false,
                        isDualSpreadPane = true,
                        playingBasmalaSurah = playingBasmalaSurah,
                        recitation = recitation,
                        onRecitationMarkTap = onRecitationMarkTap,
                    )
                }
            }
        }
    }
}
