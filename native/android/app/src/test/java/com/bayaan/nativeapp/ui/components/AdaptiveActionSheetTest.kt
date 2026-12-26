// @ai-generated
package com.bayaan.nativeapp.ui.components

import android.app.Application
import android.content.res.Configuration
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertHeightIsEqualTo
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.click
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.graphics.Insets
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

/** Size and placement of the centered tablet card of [AdaptiveActionSheet]. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-mdpi")
class AdaptiveActionSheetTest {

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private var dismissed = 0

    private fun showCard() {
        composeRule.setContent {
            AdaptiveActionSheet(onDismiss = { dismissed += 1 }) {
                Box(Modifier.fillMaxWidth().height(700.dp))
            }
        }
        composeRule.waitForIdle()
    }

    private fun card() = composeRule.onNodeWithTag("adaptive_sheet_tablet_card").getUnclippedBoundsInRoot()

    @Test
    fun theCardIsFiveHundredSixtyWide() {
        showCard()
        val card = card()
        assertEquals(560f, (card.right - card.left).value, 0.5f)
    }

    // @ai-start
    @Test
    fun theBarIconsStayAsTheScreenHasThem() {
        val screen = composeRule.activity.window
        composeRule.runOnUiThread {
            WindowCompat.getInsetsController(screen, screen.decorView).isAppearanceLightStatusBars = true
        }
        showCard()
        val dialog = ShadowDialog.getLatestDialog().window!!
        assertTrue(WindowCompat.getInsetsController(dialog, dialog.decorView).isAppearanceLightStatusBars)
    }
    // @ai-end

    @Test
    fun theCardStaysAboveTheKeyboard() {
        showCard()
        val window = composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim").getUnclippedBoundsInRoot()
        val keyboardTop = window.bottom - 400.dp
        assertTrue(card().bottom > keyboardTop)

        composeRule.runOnUiThread {
            // mdpi: one pixel per dp.
            val insets = WindowInsetsCompat.Builder()
                .setInsets(WindowInsetsCompat.Type.ime(), Insets.of(0, 0, 0, 400))
                .setVisible(WindowInsetsCompat.Type.ime(), true)
                .build()
            ViewCompat.dispatchApplyWindowInsets(ShadowDialog.getLatestDialog().window!!.decorView, insets)
        }
        composeRule.waitForIdle()

        val card = card()
        assertTrue("card ends at ${card.bottom}, keyboard at $keyboardTop", card.bottom <= keyboardTop)
        assertTrue(card.top >= 0.dp)
    }

    @Test
    fun aTapBesideTheCardStillDismisses() {
        showCard()
        composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim").performTouchInput { click(Offset(10f, 10f)) }
        composeRule.waitForIdle()
        assertEquals(1, dismissed)
    }

    /** Unfolding a foldable or resizing the window crossed the width at which the sheet had another form. */
    @Test
    fun whatIsTypedIntoASheetStaysWhenTheWindowBecomesATablet() {
        fun window(width: Int, height: Int) = Configuration().apply {
            screenWidthDp = width
            screenHeightDp = height
        }
        for ((opened, resized) in listOf(window(380, 800) to window(720, 800), window(720, 800) to window(380, 800))) {
            var configuration by mutableStateOf(opened)
            composeRule.activity.runOnUiThread {
                composeRule.activity.setContent {
                    key(opened) {
                        CompositionLocalProvider(LocalConfiguration provides configuration) {
                            AdaptiveActionSheet(onDismiss = {}) {
                                var text by remember { mutableStateOf("") }
                                BasicTextField(text, { text = it }, Modifier.testTag("field"))
                            }
                        }
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("field").performTextInput("Al-Mulk, slowly")
            configuration = resized
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("field").assertTextEquals("Al-Mulk, slowly")
        }
    }

    private fun assertMenuOpensAtTheFinger(direction: LayoutDirection) {
        var contentDirection: LayoutDirection? = null
        composeRule.setContent {
            CompositionLocalProvider(LocalLayoutDirection provides direction) {
                AdaptiveActionSheet(
                    onDismiss = {},
                    tabletPresentation = TabletSheetPresentation.MENU,
                    menuAnchor = MenuAnchorPoint(xDp = 1000f, yDp = 200f),
                ) {
                    contentDirection = LocalLayoutDirection.current
                    Box(Modifier.fillMaxWidth().height(200.dp))
                }
            }
        }
        composeRule.waitForIdle()

        val menu = composeRule.onNodeWithTag("adaptive_sheet_tablet_menu").getUnclippedBoundsInRoot()
        assertEquals(660f, menu.left.value, 0.5f)
        assertEquals(1000f, menu.right.value, 0.5f)
        assertEquals(224f, menu.top.value, 0.5f)
        assertEquals(direction, contentDirection)
    }

    @Test
    fun aMenuOpensAtTheFinger() = assertMenuOpensAtTheFinger(LayoutDirection.Ltr)

    @Test
    fun aMenuOpensAtTheFingerInArabicToo() = assertMenuOpensAtTheFinger(LayoutDirection.Rtl)

    @Test
    fun aTallSheetEndsBelowTheStatusBarAndAShortOneKeepsItsHeight() {
        composeRule.setContent {
            Column(Modifier.height(300.dp)) {
                Box(Modifier.testTag("tall").clearOfStatusBar(WindowInsets(top = 24.dp)).height(1000.dp).fillMaxWidth())
            }
            Column(Modifier.height(300.dp)) {
                Box(Modifier.testTag("short").clearOfStatusBar(WindowInsets(top = 24.dp)).height(100.dp).fillMaxWidth())
            }
            Column(Modifier.height(300.dp)) {
                Box(
                    Modifier.testTag("dimmed above").clearOfStatusBar(WindowInsets(top = 24.dp), dimmed = 48.dp)
                        .height(1000.dp).fillMaxWidth(),
                )
            }
        }
        composeRule.onNodeWithTag("tall").assertHeightIsEqualTo(276.dp)
        composeRule.onNodeWithTag("short").assertHeightIsEqualTo(100.dp)
        composeRule.onNodeWithTag("dimmed above").assertHeightIsEqualTo(228.dp)
    }
}
