package com.bayaan.nativeapp.ui.components.icons

import androidx.compose.ui.graphics.vector.VectorGroup
import androidx.compose.ui.graphics.vector.VectorNode
import androidx.compose.ui.graphics.vector.VectorPath
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class BayaanIconsTest {
    private fun countPaths(node: VectorNode): Int =
        when (node) {
            is VectorPath -> 1
            is VectorGroup -> node.sumOf { countPaths(it) }
            else -> 0
        }

    @Test
    fun everyIconBuilds24dpVectorWithPaths() {
        for (icon in BayaanIcon.entries) {
            for (filled in listOf(false, true)) {
                val vector = bayaanImageVector(icon, filled)
                assertEquals("$icon width", 24f, vector.defaultWidth.value, 0f)
                assertEquals("$icon height", 24f, vector.defaultHeight.value, 0f)
                assertEquals("$icon viewport w", 24f, vector.viewportWidth, 0f)
                assertEquals("$icon viewport h", 24f, vector.viewportHeight, 0f)
                assertTrue("$icon (filled=$filled) has paths", countPaths(vector.root) >= 1)
            }
        }
    }

    @Test
    fun vectorsAreCached() {
        for (icon in BayaanIcon.entries) {
            assertSame(bayaanImageVector(icon), bayaanImageVector(icon))
        }
    }

    @Test
    fun filledFallsBackToOutlineWhenNoFilledVariant() {
        for (icon in BayaanIcon.entries) {
            if (icon !in BayaanIconsWithFilledVariant) {
                assertSame("$icon", bayaanImageVector(icon, false), bayaanImageVector(icon, true))
            }
        }
    }

    @Test
    fun requiredIconsPresent() {
        assertEquals(48, BayaanIcon.entries.size)
        assertTrue(BayaanIcon.Home in BayaanIconsWithFilledVariant)
        assertTrue(BayaanIcon.Heart in BayaanIconsWithFilledVariant)
    }
}
