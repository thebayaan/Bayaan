// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The pinned name of a reciter on a phone: RN's 40 high bar, and higher when the name needs it. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class ReciterTopBarHeightTest {
    @get:Rule
    val compose = createComposeRule()

    private fun show() = compose.setContent {
        ReciterProfileTopBar(
            onBack = {}, onShare = {}, onToggleSearch = {}, title = "مشاري العفاسي", titleAlpha = { 1f }, isPhone = true,
        )
    }

    private fun checkTitleInside(): Float {
        val bar = compose.onRoot().getUnclippedBoundsInRoot()
        val title = compose.onNodeWithTag("reciter_profile_top_title").getUnclippedBoundsInRoot()
        assertTrue("$title in $bar", title.top >= 0.dp && title.bottom <= bar.bottom)
        return (bar.bottom - bar.top).value
    }

    @Test
    fun theUsualHeight() {
        show()
        assertEquals(40f, checkTitleInside(), 1f)
    }

    @Test
    @Config(fontScale = 2f)
    fun aLargeNameIsNotCut() {
        show()
        assertTrue(checkTitleInside() > 50f)
    }
}
