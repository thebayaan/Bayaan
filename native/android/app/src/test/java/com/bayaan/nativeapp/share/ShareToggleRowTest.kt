// @ai-generated
package com.bayaan.nativeapp.share

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.isToggleable
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.share.ShareToggleRow
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class ShareToggleRowTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    @Test
    fun aToggleIsOneStopThatSaysItsNameAndState() {
        var checked by mutableStateOf(true)
        composeRule.setContent {
            ShareToggleRow(label = "Show Watermark", checked = checked, onCheckedChange = { checked = it })
        }
        composeRule.onAllNodes(isToggleable()).assertCountEquals(1)
        composeRule.onNodeWithText("Show Watermark").assertIsOn().performClick()
        composeRule.onNodeWithText("Show Watermark").assertIsOff()
    }
}
