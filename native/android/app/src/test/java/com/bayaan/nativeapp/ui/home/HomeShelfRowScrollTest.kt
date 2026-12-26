// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeShelfRowScrollTest {
    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val state = LazyListState()
    private var keys by mutableStateOf(listOf("a", "b", "c", "d", "e", "f"))

    private fun showRow() {
        composeRule.setContent {
            // A plain value, as HomeShelfRow gets its shelf: the row sees new items by recomposition only.
            val shown = keys
            KeepScrollOffsetOnReorder(state, shown)
            LazyRow(state = state, modifier = Modifier.width(250.dp)) {
                items(shown, key = { it }) { Box(Modifier.size(100.dp).testTag(it)) }
            }
        }
        composeRule.waitForIdle()
    }

    private fun setKeys(vararg next: String) {
        keys = next.toList()
        composeRule.waitForIdle()
    }

    private fun assertOffset(index: Int, offset: Int) {
        assertEquals(index to offset, state.firstVisibleItemIndex to state.firstVisibleItemScrollOffset)
    }

    @Test
    fun aNewFrontItemIsShownAtTheStart() {
        showRow()
        setKeys("c", "a", "b", "d", "e", "f")
        assertOffset(0, 0)
        composeRule.onNodeWithTag("c").assertIsDisplayed()
        setKeys("x", "c", "a", "b", "d", "e", "f")
        assertOffset(0, 0)
        composeRule.onNodeWithTag("x").assertIsDisplayed()
    }

    @Test
    fun aScrolledRowKeepsItsOffset() {
        showRow()
        composeRule.runOnIdle { runBlocking { state.scrollToItem(2, 30) } }
        composeRule.waitForIdle()
        assertOffset(2, 30)
        setKeys("c", "a", "b", "d", "e", "f")
        assertOffset(2, 30)
        composeRule.onNodeWithTag("b").assertIsDisplayed()
    }

    @Test
    fun anEmptiedRowDoesNotCrash() {
        showRow()
        composeRule.runOnIdle { runBlocking { state.scrollToItem(3) } }
        composeRule.waitForIdle()
        setKeys()
        composeRule.onNodeWithTag("a").assertDoesNotExist()
        setKeys("a")
        composeRule.onNodeWithTag("a").assertIsDisplayed()
    }
}
