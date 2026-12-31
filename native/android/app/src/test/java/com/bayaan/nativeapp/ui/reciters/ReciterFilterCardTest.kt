// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.onNodeWithTag // @ai
import androidx.compose.ui.test.onNodeWithText
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The filter of the reciters: RN's card on a tablet and its tall panel on a phone, buttons at the bottom. */ // @ai
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-mdpi")
class ReciterFilterCardTest {
    @Rule
    @JvmField
    val compose = createMainThreadAndroidComposeRule<ComponentActivity>()

    @Test
    fun theButtonsStandAtTheBottomOfTheCard() {
        compose.setContent {
            ReciterFilterModal(
                isTablet = true,
                initialFilters = ReciterAdvancedFilters(),
                availableRewayat = emptyList(),
                onApply = {},
                onDismiss = {},
            )
        }
        val close = compose.onNode(hasContentDescription("common:actions.close")).getUnclippedBoundsInRoot()
        val apply = compose.onNodeWithText("common:actions.apply").getUnclippedBoundsInRoot()
        // The card is 640 high; few filters fill far less.
        assertTrue("$close $apply", (apply.bottom - close.top).value in 560f..640f)
    }

    // @ai-start
    @Test
    @Config(qualifiers = "w411dp-h915dp-mdpi")
    fun thePhonePanelIsMostOfTheWindowWithTheButtonsAtItsBottom() {
        compose.setContent {
            ReciterFilterModal(
                isTablet = false,
                initialFilters = ReciterAdvancedFilters(),
                availableRewayat = emptyList(),
                onApply = {},
                onDismiss = {},
            )
        }
        val close = compose.onNode(hasContentDescription("common:actions.close")).getUnclippedBoundsInRoot()
        val apply = compose.onNodeWithText("common:actions.apply").getUnclippedBoundsInRoot()
        // 82% of 915 leaves 165 above the panel; the close button is just below its top.
        assertTrue("$close", close.top.value in 165f..195f)
        // 16 and 30 are under the buttons, whatever fills the panel.
        assertTrue("$apply", apply.bottom.value in 835f..875f)
    }

    @Test
    @Config(qualifiers = "w600dp-h960dp-mdpi")
    fun aSmallTabletHasTheCardThoughItsRecitersPaneIsNarrow() {
        compose.setContent {
            ReciterFilterModal(
                isTablet = false,
                initialFilters = ReciterAdvancedFilters(),
                availableRewayat = emptyList(),
                onApply = {},
                onDismiss = {},
            )
        }
        val close = compose.onNode(hasContentDescription("common:actions.close")).getUnclippedBoundsInRoot()
        val apply = compose.onNodeWithText("common:actions.apply").getUnclippedBoundsInRoot()
        assertTrue("$close $apply", (apply.bottom - close.top).value in 560f..640f)
        compose.onNodeWithTag("reciters_filter_panel").assertDoesNotExist()
    }
    // @ai-end
}
