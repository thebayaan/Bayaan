// @ai-generated
package com.bayaan.nativeapp.ui.components

import android.content.Context
import android.provider.Settings
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.test.hasProgressBarRangeInfo
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.test.core.app.ApplicationProvider
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [35], application = android.app.Application::class)
class LoadingIndicatorTest {
    @get:Rule
    val compose = createComposeRule()

    private val spinner = hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate)

    private fun show(animatorScale: Float) {
        val resolver = ApplicationProvider.getApplicationContext<Context>().contentResolver
        Settings.Global.putFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, animatorScale)
        compose.mainClock.autoAdvance = false
        compose.setContent { LoadingIndicator(color = Color.Black) }
    }

    @Test
    fun aScreenReaderHearsThatItIsLoading() {
        show(animatorScale = 1f)
        compose.onNodeWithContentDescription("Loading…").assertExists()
        compose.onNode(spinner, useUnmergedTree = true).assertExists()
    }

    @Test
    fun withoutAnimationsWordsTakeThePlaceOfTheSpinner() {
        show(animatorScale = 0f)
        compose.onNodeWithContentDescription("Loading…").assertExists()
        compose.onNode(spinner, useUnmergedTree = true).assertDoesNotExist()
    }
}
