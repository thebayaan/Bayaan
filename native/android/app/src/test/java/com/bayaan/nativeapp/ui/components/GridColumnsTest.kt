// @ai-generated
package com.bayaan.nativeapp.ui.components

import com.bayaan.nativeapp.ui.surahs.surahGridColumns
import com.bayaan.nativeapp.ui.theme.UiScale
import org.junit.Assert.assertEquals
import org.junit.Test

/** Columns on a tablet at the widths of real panes, as `utils/gridLayout.ts` and its callers count them. */
class GridColumnsTest {
    private val scale = UiScale.factorFor(800f)

    private fun surahCards(pane: Float) = surahGridColumns(isTablet = true, isListView = false, pane, scale)

    @Test
    fun cardsWhoseSizesReactNativeScalesNeedMoreRoom() {
        assertEquals(listOf(3, 5), listOf(712f, 1000f).map(::surahCards))
        assertEquals(listOf(3, 4), listOf(712f, 1000f).map { exploreColumns(it, padding = 16f * 1.23f, scale = scale) })
        assertEquals(listOf(4, 6), listOf(660f, 900f).map { foundReciterColumns(it, scale) })
        assertEquals(3, surahCardColumns(712f, padding = 24f, scale = scale))
    }

    @Test
    fun cardsInPlainNumbersCountTheRealPane() {
        assertEquals(listOf(3, 5), listOf(712f, 1000f).map { adhkarColumns(it, margin = 32f, gap = 20f) })
        assertEquals(listOf(3, 5), listOf(712f, 1000f).map { reciterCardColumns(it, margin = 32f) })
        // The list of surahs: 300 wide and 24 apart, only its padding is scaled.
        assertEquals(listOf(2, 3), listOf(712f, 1000f).map { surahGridColumns(isTablet = true, isListView = true, it, scale) })
    }

    @Test
    fun theMarginFollowsTheWindow() {
        assertEquals(24f, tabletPageMarginDp(899), 0f)
        assertEquals(32f, tabletPageMarginDp(900), 0f)
    }

    @Test
    fun aShelfShowsWholeCardsAndPartOfTheNext() {
        for ((pane, columns) in listOf(712f to 3, 1000f to 5)) {
            val card = shelfCardWidth(pane, 150f, scale)
            assertEquals(pane, 16f * scale + columns * (card + 12f * scale) + 0.3f * card, 0.1f)
        }
        // At the plain numbers it is what Rust gives (`compute_ipad_shelf_layout`).
        assertEquals((696f - 48f) / 4.3f, shelfCardWidth(712f, 150f, 1f), 0.01f)
    }
}
