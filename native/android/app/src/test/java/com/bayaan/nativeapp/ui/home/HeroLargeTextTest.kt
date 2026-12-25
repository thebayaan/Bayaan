// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.height
import com.bayaan.core.ffi.FfiRandomRecitationHeroCard
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** The card for a random recitation is as high as in RN, and higher when its lines need it. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HeroLargeTextTest {
    @get:Rule
    val compose = createComposeRule()

    private fun height(): Float {
        val model = FfiRandomRecitationHeroCard(
            75u, 20u, 14u, "ribbon", "#111118", "#F0EFF5", 0u, "Discover", "Hear something new", 0u,
        )
        compose.setContent {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                RandomRecitationHeroCard(model = model, fillHeight = false, isLoading = false, onPress = {})
            }
        }
        return compose.onNodeWithTag("home_random_recitation_hero").getUnclippedBoundsInRoot().height.value
    }

    @Test
    fun theUsualHeight() = assertEquals(75f, height(), 0.5f)

    @Test
    @Config(fontScale = 2f)
    fun largeTextIsNotCut() {
        val height = height()
        assertTrue("$height", height > 76f)
    }
}
