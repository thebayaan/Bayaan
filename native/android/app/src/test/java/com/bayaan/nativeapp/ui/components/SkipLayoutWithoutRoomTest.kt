// @ai-generated
package com.bayaan.nativeapp.ui.components

import android.app.Application
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertHeightIsEqualTo
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertWidthIsEqualTo
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import org.junit.Assert.assertThrows
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class SkipLayoutWithoutRoomTest {
    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private val focus = FocusRequester()
    private var room by mutableIntStateOf(0)

    /** A field in a scrolling page, as in a dialog, in a window of [room] by [room] dp. */
    private fun showField(guard: Modifier) {
        composeRule.setContent {
            Box(Modifier.fillMaxSize()) {
                Box(Modifier.size(room.dp).then(guard)) {
                    Column(Modifier.verticalScroll(rememberScrollState())) {
                        BasicTextField("mulk", {}, Modifier.focusRequester(focus).testTag("field"))
                    }
                }
            }
        }
    }

    private fun focusTheField() {
        composeRule.runOnIdle { focus.requestFocus() }
        composeRule.waitForIdle()
    }

    /** Fails once Compose copes with this by itself; the guard can go then. */
    @Test
    fun withoutTheGuardComposeCrashes() {
        showField(Modifier)
        assertThrows(IllegalStateException::class.java) { focusTheField() }
    }

    @Test
    fun aFieldTakesTheFocusBeforeThereIsRoom() {
        showField(Modifier.skipLayoutWithoutRoom())
        focusTheField()
        room = 300
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("field").assertIsFocused()
    }

    @Test
    fun aFieldTakesTheFocusWhileTheRoomIsGone() {
        room = 300
        showField(Modifier.skipLayoutWithoutRoom())
        composeRule.waitForIdle()
        room = 0
        focusTheField()
        room = 300
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("field").assertIsFocused()
    }

    @Test
    fun withRoomNothingChanges() {
        composeRule.setContent {
            Box(Modifier.size(120.dp, 80.dp).skipLayoutWithoutRoom()) { Box(Modifier.fillMaxSize().testTag("content")) }
        }
        composeRule.onNodeWithTag("content").assertWidthIsEqualTo(120.dp).assertHeightIsEqualTo(80.dp)
    }
}
