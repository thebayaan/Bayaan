// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.onNodeWithText
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** The filter of the reciters on a tablet: a card of RN's size with the buttons at its bottom. */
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
}
