// @ai-generated
package com.bayaan.nativeapp.ui.components

import android.app.Application
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.onNodeWithTag
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** A text field or button that TalkBack can name. */
internal fun SemanticsNodeInteraction.assertIsNamed(): SemanticsNodeInteraction = apply {
    val names = fetchSemanticsNode().config.getOrNull(SemanticsProperties.ContentDescription)
    assertFalse("No name", names.isNullOrEmpty() || names.any { it.isBlank() })
}

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class)
class TextFieldLabelTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    @Test
    fun androidIsGivenTheNameAndWhatWasTyped() {
        var text by mutableStateOf("")
        composeRule.setContent {
            Box {
                if (text.isEmpty()) Text("Search", Modifier.fieldPlaceholder())
                BasicTextField(text, { text = it }, Modifier.textFieldLabel("Search", text).testTag("field"))
            }
        }
        fun name(): String {
            val node = composeRule.onNodeWithTag("field").fetchSemanticsNode()
            val view = (node.root as ViewRootForTest).view
            return view.accessibilityNodeProvider.createAccessibilityNodeInfo(node.id)!!.contentDescription.toString()
        }
        assertEquals("Search", name())
        text = "mulk"
        composeRule.waitForIdle()
        assertEquals("mulk, Search", name())
    }
}
