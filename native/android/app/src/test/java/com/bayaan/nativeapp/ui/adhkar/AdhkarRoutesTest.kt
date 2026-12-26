// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AdhkarRoutesTest {
    private val hubOnly = listOf<AdhkarRoute>(AdhkarRoute.Hub)

    private fun roundTrip(stack: List<AdhkarRoute>) = decodeAdhkarRouteStack(encodeAdhkarRouteStack(stack))

    @Test
    fun saverRoundTripsEveryRouteType() {
        val stacks = listOf(
            hubOnly,
            hubOnly + AdhkarRoute.CategoryDetail("morning-adhkar"),
            hubOnly + AdhkarRoute.CategoryDetail("morning-adhkar", "83"),
            hubOnly + adhkarListRoutes("morning-adhkar", "83"),
            hubOnly + adhkarListRoutes("saved", "83"),
            hubOnly + AdhkarRoute.Reader("morning-adhkar", "morning-adhkar", null, isSaved = false),
        )
        stacks.forEach { assertEquals(it, roundTrip(it)) }
    }

    @Test
    fun malformedSavedStateOpensTheHub() {
        val hub = encodeAdhkarRouteStack(hubOnly)
        val malformed = listOf(
            emptyList(),
            listOf("hub"),
            hub + "extra",
            hub + listOf("unknown", "", "", "", ""),
            hub + listOf("category", "", "", "", ""),
            hub + listOf("reader", "", "x", "1", "false"),
            hub + listOf("reader", "x", "x", "1", "maybe"),
            listOf("saved", "", "", "", ""),
        )
        malformed.forEach { assertEquals(it.toString(), hubOnly, decodeAdhkarRouteStack(it)) }
    }

    @Test
    fun listRoutesOpenTheListBelowTheReader() {
        assertEquals(
            listOf(
                AdhkarRoute.CategoryDetail("morning-adhkar"),
                AdhkarRoute.Reader("morning-adhkar", "morning-adhkar", "83", isSaved = false),
            ),
            adhkarListRoutes("morning-adhkar", "83"),
        )
        assertEquals(
            listOf(AdhkarRoute.Saved, AdhkarRoute.Reader("saved", null, "83", isSaved = true)),
            adhkarListRoutes("saved", "83"),
        )
        assertEquals(listOf(AdhkarRoute.CategoryDetail("morning-adhkar")), adhkarListRoutes("morning-adhkar", null))
        assertEquals(
            listOf(AdhkarRoute.CategoryDetail("morning-adhkar", "83")),
            adhkarListRoutes("morning-adhkar", "83", focusDhikrInList = true),
        )
        assertEquals(listOf(AdhkarRoute.Saved), adhkarListRoutes("saved", "83", focusDhikrInList = true))
    }

    @Test
    fun stateKeysDifferByDepthAndTarget() {
        val stack = hubOnly + adhkarListRoutes("morning-adhkar", "83")
        assertEquals(stack.size, adhkarStackStateKeys(stack).toSet().size)
        assertNotEquals(
            adhkarRouteStateKey(1, AdhkarRoute.CategoryDetail("morning-adhkar", "83")),
            adhkarRouteStateKey(1, AdhkarRoute.CategoryDetail("morning-adhkar", "84")),
        )
    }

    @Test
    fun readerOpenedOrClosedIsNoticedInBothDirections() {
        val list = hubOnly + AdhkarRoute.CategoryDetail("morning-adhkar")
        val reader = hubOnly + adhkarListRoutes("morning-adhkar", "83")
        assertTrue(opensOrClosesAdhkarReader(list, reader))
        assertTrue(opensOrClosesAdhkarReader(reader, list))
        assertTrue(opensOrClosesAdhkarReader(reader, hubOnly + adhkarListRoutes("saved", "83")))
        assertFalse(opensOrClosesAdhkarReader(reader, reader))
        assertFalse(opensOrClosesAdhkarReader(hubOnly, list))
    }
}
