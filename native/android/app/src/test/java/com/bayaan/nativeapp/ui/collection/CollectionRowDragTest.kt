// @ai-generated
package com.bayaan.nativeapp.ui.collection

import org.junit.Assert.assertEquals
import org.junit.Test

class CollectionRowDragTest {
    private val rows = listOf("a", "b", "c", "d")

    private fun drag(index: Int, offset: Float, heights: Map<String, Float> = emptyMap()) =
        dragReorder(rows, index, offset) { heights[it] ?: 100f }

    @Test
    fun aRowPassesANeighbourOnceItCoversMoreThanHalfOfIt() {
        assertEquals(DragReorder(rows, 1, 55f), drag(1, 55f))
        assertEquals(DragReorder(listOf("a", "c", "b", "d"), 2, -44f), drag(1, 56f))
        assertEquals(DragReorder(listOf("b", "a", "c", "d"), 0, 44f), drag(1, -56f))
    }

    @Test
    fun oneLongMovePassesSeveralRowsAndStopsAtTheEnds() {
        assertEquals(DragReorder(listOf("d", "a", "b", "c"), 0, -200f), drag(3, -500f))
        assertEquals(DragReorder(listOf("b", "c", "d", "a"), 3, 700f), drag(0, 1_000f))
    }

    @Test
    fun theNeighboursMeasuredHeightDecides() {
        val heights = mapOf("c" to 200f)
        assertEquals(1, drag(1, 100f, heights).index)
        assertEquals(DragReorder(listOf("a", "c", "b", "d"), 2, -80f), drag(1, 120f, heights))
    }

    @Test
    fun theListScrollsOnlyTowardsTheEdgeTheFingerMovedTo() {
        fun step(rowTop: Float, travel: Float) = edgeScrollStep(
            rowTop = rowTop,
            rowBottom = rowTop + 100f,
            visibleTop = 100f,
            visibleBottom = 900f,
            travel = travel,
            zone = 50f,
            maxStep = 10f,
        )
        assertEquals(-5f, step(125f, -1f))
        assertEquals(-10f, step(0f, -1f))
        assertEquals(10f, step(850f, 1f))
        assertEquals(0f, step(400f, -1f))
        // A row taken at an edge does not scroll until the finger heads for it.
        assertEquals(0f, step(125f, 0f))
        assertEquals(0f, step(125f, 1f))
    }
}
