// @ai-generated
package com.bayaan.nativeapp.ui.player

import android.app.Application
import android.view.accessibility.AccessibilityNodeInfo
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Surface
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.ViewRootForTest
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xhdpi")
class PlayerStackedLayoutTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    @Test
    fun aVerseUnderTheControlsIsNotATalkBackStop() {
        composeRule.setContent {
            BoxWithConstraints(Modifier.fillMaxSize()) {
                PlayerStackedLayout(
                    movablePane = { _, _ ->
                        Column(Modifier.fillMaxSize()) {
                            Box(Modifier.fillMaxWidth().height(100.dp).clickable {}.testTag("under_header"))
                            Box(Modifier.fillMaxWidth().weight(1f).clickable {}.testTag("shown"))
                            Box(Modifier.fillMaxWidth().height(200.dp).clickable {}.testTag("under_controls"))
                        }
                    },
                    topScrimTotalHeight = 130.dp,
                    bottomSolidHeight = 280.dp,
                    allowImmersive = true,
                    effectiveImmersive = false,
                    bottomFadeHeight = 24.dp,
                    bottomScrimTotalHeight = 304.dp,
                    headerCard = { Surface(it.fillMaxWidth().height(56.dp)) {} },
                    dismissDrag = rememberPlayerDismissDrag {},
                    noticePill = {},
                    density = LocalDensity.current,
                    controlsCardHeightState = remember { mutableStateOf(260.dp) },
                    controlsCardContent = { Surface(Modifier.fillMaxWidth().height(260.dp)) {} },
                )
            }
        }
        composeRule.waitForIdle()
        assertNotNull(shownToTalkBack("shown"))
        assertNull(shownToTalkBack("under_controls"))
        assertNull(shownToTalkBack("under_header"))
    }

    private fun shownToTalkBack(tag: String): AccessibilityNodeInfo? {
        val node = composeRule.onNodeWithTag(tag).fetchSemanticsNode()
        val view = (node.root as ViewRootForTest).view
        return view.accessibilityNodeProvider.createAccessibilityNodeInfo(node.id)
    }
}
