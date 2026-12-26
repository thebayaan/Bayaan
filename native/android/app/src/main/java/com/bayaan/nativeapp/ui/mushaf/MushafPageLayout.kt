package com.bayaan.nativeapp.ui.mushaf

import androidx.compose.runtime.Immutable
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.max
import androidx.compose.ui.unit.min
import com.bayaan.core.ffi.FfiPageDecorations
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanStrings

internal const val LINES_PER_PAGE = 15

/** Lines of a page: the opening spread has 8, every other page 15. */
internal fun mushafLineCount(pageNumber: Int): Int = if (pageNumber <= 2) 8 else LINES_PER_PAGE

/** Widest page of a facing spread, and of one page on a landscape tablet. */
internal val MaxSpreadPageWidth = 640.dp

/** Widest single page on a portrait tablet. */
private val MaxSinglePageWidth = 720.dp

/** Gap between the two pages of a spread. */
internal val SpreadGap = 12.dp

/** Height of the reader's top and bottom bars, without the system insets. */
private val ChromeBarHeight = 60.dp

/** Height of the toolbar over the page, without the status bar. */
internal val TopBarHeight = 67.dp

/** Height of the bottom bar with its hairline, without the system inset. */
internal val ToolbarHeight = 1.dp + BottomBarRowHeight + BottomBarFootHeight

/** Height of Android's own navigation bar with gestures; with three buttons it has 48. */
private val GestureBarHeight = 24.dp

/** Height of the line that names a page's surah and juz, and of the page number. */
private val LabelHeight = 16.dp

/** The three lines of a book page's outer edge lie this far in (`PageEdgeDecoration.tsx`); the paper starts at the last. */
internal val BookEdgeOffsets = listOf(4.dp, 8.dp, 12.dp)
internal val BookEdgeRadius = 40.dp

/** Size and gutters of one mushaf page (`components/mushaf/constants.ts:getMushafLayout`). */
@Immutable
internal data class MushafPageMetrics(
    val pageWidth: Dp,
    /** Null: the page fills the height it is given. Otherwise it is taller than the screen. */
    val pageHeight: Dp?,
    val padTop: Dp,
    val padBottom: Dp,
    /** What the text leaves free of the page's width, both sides together. */
    val sideGutters: Dp,
    /** Room above and below the card of a book page, which stays clear of the status bar. */
    val bookInset: Dp = 0.dp,
    /** Upper edge of the bottom bar, from the bottom of the page. */
    val bottomBarTop: Dp = 0.dp,
    /** Lower edge of the toolbar, where the status bar's height lets it reach the page's labels. */
    val toolbarBottom: Dp = 0.dp,
    /** The page number stands above the bottom bar wherever there is room, not only where the bar cuts it. */
    val showsNumberAboveBar: Boolean = false,
) {
    /** The toolbar covers the surah and juz, as in RN; where it would cut them in half they move below it. */
    val labelTop: Dp
        get() {
            val own = padTop - 30.dp
            val isCut = toolbarBottom > own && toolbarBottom < own + LabelHeight
            return if (isCut) min(toolbarBottom, padTop - LabelHeight) else own
        }

    /**
     * `getPageLabelOffsets`: centred below the text of a book page. RN's bar covers the number whole or in
     * part; here it moves up beside the bar's edge where that would cut it and there is room.
     */
    fun pageNumberBottom(isBook: Boolean): Dp {
        val own = if (isBook) bookInset + (padBottom - bookInset) / 2 - 8.dp else padBottom - 35.dp
        val isCut = own < bottomBarTop && (showsNumberAboveBar || own + LabelHeight > bottomBarTop)
        val above = bottomBarTop + 1.dp
        return if (isCut && above + LabelHeight <= padBottom) above else own
    }

    /** Padding on each side of the text, inside the paper of a page with [edges] decorated sides. */
    fun textPadding(edges: Int): Dp =
        ((sideGutters - BookEdgeOffsets.last() * edges) / 2).coerceAtLeast(2.dp)
}

/** A phone held sideways: the page is wider than it can show, so it scrolls. */
internal fun isPhoneLandscapeWindow(windowWidthDp: Int, windowHeightDp: Int, isTablet: Boolean): Boolean =
    !isTablet && windowWidthDp >= windowHeightDp

/**
 * @param width room for the page; for a spread, one half of it
 * @param height height of the window's reader, not of a scrolled page
 * @param isLandscape the window is wider than tall
 * @param barScale how much larger than the page's the dp of the bars over it are
 * @param continuousLines lines of a page of the vertical scroll, which has no gutters; else null
 */
internal fun mushafPageMetrics(
    width: Dp,
    height: Dp,
    isTablet: Boolean,
    isLandscape: Boolean,
    isSpreadPane: Boolean,
    insetTop: Dp,
    insetBottom: Dp,
    continuousLines: Int? = null,
    barScale: Float = 1f,
): MushafPageMetrics {
    if (continuousLines != null) {
        val page = mushafPageMetrics(width, height, isTablet, isLandscape, isSpreadPane, insetTop, insetBottom)
        val contentWidth = page.pageWidth - page.sideGutters
        // `continuousRenderConstants.ts`: a tenth of the width, or the paged line when that is less.
        val pagedLine = ((page.pageHeight ?: height) - page.padTop - page.padBottom) / LINES_PER_PAGE
        val line = min(pagedLine, contentWidth * 0.1f).coerceAtLeast(1.dp)
        return page.copy(pageHeight = line * continuousLines, padTop = 0.dp, padBottom = 0.dp)
    }
    if (isTablet || isSpreadPane) {
        return MushafPageMetrics(
            pageWidth = when {
                isSpreadPane -> min(width, MaxSpreadPageWidth)
                isLandscape -> min((width - SpreadGap) / 2, MaxSpreadPageWidth)
                else -> min(width, MaxSinglePageWidth)
            },
            pageHeight = null,
            // Both bars show when the reader opens, and must leave every line clear.
            padTop = ChromeBarHeight + max(insetTop, 8.dp) + 28.dp,
            padBottom = ChromeBarHeight + max(insetBottom, 8.dp) + 24.dp,
            sideGutters = 48.dp,
            bookInset = insetTop,
            bottomBarTop = insetBottom + ToolbarHeight * barScale,
        )
    }
    if (isLandscape) {
        val padTop = ChromeBarHeight + insetTop + 12.dp
        val padBottom = ChromeBarHeight + insetBottom + 8.dp
        // The glyphs follow the page's width, so the lines must too: 2.1 times the font size.
        val lineHeight = (width - 8.dp).coerceAtLeast(1.dp) * 0.053f * 2.1f
        return MushafPageMetrics(
            pageWidth = width,
            pageHeight = lineHeight * LINES_PER_PAGE + padTop + padBottom,
            padTop = padTop,
            padBottom = padBottom,
            sideGutters = 8.dp,
            bookInset = insetTop,
            bottomBarTop = insetBottom + ToolbarHeight * barScale,
        )
    }
    val isCompact = height < 700.dp
    return MushafPageMetrics(
        pageWidth = width,
        pageHeight = null,
        padTop = if (isCompact) 95.dp else 130.dp,
        // RN's gutter is for gestures. Three buttons are taller, and so is the bar over them.
        padBottom = (if (isCompact) 70.dp else 100.dp) + (insetBottom - GestureBarHeight).coerceAtLeast(0.dp),
        sideGutters = if (isCompact) 8.dp else 16.dp,
        bookInset = insetTop,
        bottomBarTop = insetBottom + ToolbarHeight * barScale,
        toolbarBottom = insetTop + TopBarHeight * barScale,
        showsNumberAboveBar = true,
    )
}

/**
 * The surahs named in a page's header: every surah whose title is on the page, or, without one,
 * the surah the page belongs to (`main.tsx:getSurahNamesForPage`).
 */
internal fun pageSurahLabel(decorations: FfiPageDecorations?, isRtl: Boolean): String {
    if (decorations == null) return ""
    val titles = decorations.surahBanners
        .map { if (isRtl) it.nameArabic else it.nameEnglish }
        .filter { it.isNotBlank() }
        .distinct()
    if (titles.isNotEmpty()) return titles.joinToString(" \u00B7 ")
    val arabic = decorations.primarySurahNameAr?.removePrefix("سورة ")
    return (if (isRtl) arabic ?: decorations.primarySurahNameEn else decorations.primarySurahNameEn ?: arabic)
        .orEmpty()
}

/** What TalkBack says for a page: "Mushaf, Page 5, Al-Baqarah" in the app's language. */
internal fun pageContentDescription(
    pageNumber: Int,
    decorations: FfiPageDecorations?,
    strings: BayaanStrings,
): String = listOf(
    strings.termMushaf,
    strings.pageLabel(pageNumber),
    pageSurahLabel(decorations, strings.isRtl),
).filter { it.isNotBlank() }.joinToString(", ")

/**
 * Whether a word is lit after a jump to a search hit.
 * @param positions words of [verse] to light; empty: all of it
 * @param wordIds when not empty, the words to light in place of [verse], for a verse that Hafs
 *   numbers in another way
 */
internal fun isSearchFlashed(
    wordId: Long,
    wordVerse: VerseKey,
    wordPosition: Int,
    verse: VerseKey?,
    positions: Set<Int>,
    wordIds: Set<Long>,
): Boolean = if (wordIds.isNotEmpty()) {
    wordId in wordIds
} else {
    wordVerse == verse && (positions.isEmpty() || wordPosition in positions)
}

/** Whether page data came, or came again, since a load that began with [previous] failed. */
internal fun hasNewPageData(previous: FfiPageDecorations?, current: FfiPageDecorations?): Boolean =
    current != null && current !== previous
