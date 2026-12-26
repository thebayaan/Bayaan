package com.bayaan.nativeapp.ui.components

import kotlin.math.floor

/**
 * `computeGridLayout` of `utils/gridLayout.ts`: how many cards fit beside each other. All sizes in dp of the
 * window, so a size that RN writes with `moderateScale` comes multiplied by the scale, and a plain one as it is.
 */
internal fun gridColumns(width: Float, minCardWidth: Float, padding: Float, gap: Float, minColumns: Int = 1): Int {
    val inner = (width - padding * 2f).coerceAtLeast(0f)
    return floor((inner + gap) / (minCardWidth + gap)).toInt().coerceAtLeast(maxOf(minColumns, 1))
}

/** The cards of a surah grid on a tablet: `ms(150)` wide at least, `ms(12)` apart, inside [padding]. */
internal fun surahCardColumns(width: Float, padding: Float, scale: Float): Int =
    gridColumns(width, minCardWidth = 150f * scale, padding = padding, gap = 12f * scale, minColumns = 2)

/** `pageMargin` of a tablet page, from the width of the window and not of the pane beside the sidebar. */
internal fun tabletPageMarginDp(windowWidthDp: Int): Float = if (windowWidthDp >= 900) 32f else 24f

/** The adhkar cards on a tablet (`adhkarTabletLayout`), whose sizes are plain numbers. */
internal fun adhkarColumns(paneWidthDp: Float, margin: Float, gap: Float): Int =
    gridColumns(paneWidthDp, minCardWidth = 160f, padding = margin, gap = gap, minColumns = 2)

/** The tiles of Explore on a tablet: `ms(180)` wide at least and `ms(12)` apart. */
internal fun exploreColumns(paneWidthDp: Float, padding: Float, scale: Float): Int =
    gridColumns(paneWidthDp, minCardWidth = 180f * scale, padding = padding, gap = 12f * scale, minColumns = 3)

/** Reciters found by a search on a tablet: `ms(104)` wide at least and `ms(20)` apart. */
internal fun foundReciterColumns(gridWidthDp: Float, scale: Float): Int =
    gridColumns(gridWidthDp, minCardWidth = 104f * scale, padding = 0f, gap = 20f * scale)

/** All reciters on a tablet (`BrowseGrid.tsx`): 160 wide at least and 16 apart, in plain numbers. */
internal fun reciterCardColumns(paneWidthDp: Float, margin: Float): Int =
    gridColumns(paneWidthDp, minCardWidth = 160f, padding = margin, gap = 16f, minColumns = 2)

/** `computeShelfLayout`: how wide a card is when whole ones and [SHELF_PEEK] of the next fill the pane. */
internal fun shelfCardWidth(paneWidthDp: Float, minCardWidth: Float, scale: Float): Float {
    val gap = 12f * scale
    val visible = (paneWidthDp - 16f * scale).coerceAtLeast(0f)
    val columns = floor((visible - SHELF_PEEK * minCardWidth) / (minCardWidth + gap)).coerceAtLeast(2f)
    return ((visible - gap * columns) / (columns + SHELF_PEEK)).coerceAtLeast(0f)
}

private const val SHELF_PEEK = 0.3f
