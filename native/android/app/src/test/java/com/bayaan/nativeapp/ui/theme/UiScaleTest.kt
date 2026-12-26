// @ai-generated
package com.bayaan.nativeapp.ui.theme

import android.content.ComponentName
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** An activity whose context is scaled like the one of `MainActivity`. */
class ScaledActivity : ComponentActivity() {
    override fun attachBaseContext(newBase: Context) = super.attachBaseContext(UiScale.wrap(newBase))
}

/** Sizes are those of `utils/scale.ts` in every window; breakpoints and pages of the mushaf keep the real ones. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = android.app.Application::class, qualifiers = "w411dp-h891dp-420dpi")
class UiScaleTest {
    @get:Rule
    val compose = createEmptyComposeRule()

    private val factor = 1f + (411f / 350f - 1f) / 2f

    @Before
    fun registerActivity() {
        UiScale.forgetStart()
        val app = ApplicationProvider.getApplicationContext<Context>()
        val info = ActivityInfo().apply {
            name = ScaledActivity::class.java.name
            packageName = app.packageName
            configChanges = ActivityInfo.CONFIG_ORIENTATION or ActivityInfo.CONFIG_SCREEN_SIZE
        }
        shadowOf(app.packageManager).addOrUpdateActivity(info)
        check(app.packageManager.getActivityInfo(ComponentName(app, ScaledActivity::class.java), 0) != null)
    }

    @After
    fun forget() = UiScale.forgetStart()

    private fun show(content: @Composable () -> Unit) {
        ActivityScenario.launch(ScaledActivity::class.java).onActivity {
            it.setContent { ProvideRealDensity(content) }
        }
        compose.waitForIdle()
    }

    private fun widthOf(tag: String): Int = compose.onNodeWithTag(tag).fetchSemanticsNode().size.width

    @Test
    fun theFactorIsThatOfTheReactNativeApp() {
        assertEquals(1.0871f, UiScale.factorFor(411f), 0.0001f)
        assertEquals(1.0143f, UiScale.factorFor(360f), 0.0001f)
        assertEquals(0.9571f, UiScale.factorFor(320f), 0.0001f)
        // Every tablet counts as a phone of 430.
        assertEquals(1.1143f, UiScale.factorFor(600f), 0.0001f)
        assertEquals(1.1143f, UiScale.factorFor(800f), 0.0001f)
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Test
    fun aDialogAndASheetAreScaledLikeTheScreen() {
        show {
            Box(Modifier.size(100.dp).testTag("screen"))
            Dialog(onDismissRequest = {}) { Box(Modifier.size(100.dp).testTag("dialog")) }
            ModalBottomSheet(onDismissRequest = {}) { Box(Modifier.size(100.dp).testTag("sheet")) }
        }
        val expected = 100 * 2.625f * factor
        listOf("screen", "dialog", "sheet").forEach { assertEquals(it, expected, widthOf(it).toFloat(), 1f) }
    }

    @Test
    fun breakpointsSeeTheRealWindow() {
        var configured = 0
        var measured = 0f
        var scaled = 0f
        show {
            configured = LocalConfiguration.current.screenWidthDp
            BoxWithConstraints(Modifier.fillMaxSize()) {
                measured = maxWidth.inWindowDp.value
                scaled = maxWidth.value
            }
        }
        assertEquals(411, configured)
        assertEquals(411f, measured, 1f)
        assertEquals(411f / factor, scaled, 1f)
    }

    /** The pinned hero of a reciter on a tablet: 448 of the window, which the list beside it counts on. */
    @Test
    fun aWidthOfTheWindowIsNotScaled() {
        show { Box(Modifier.size(windowDp(140f)).testTag("column")) }
        assertEquals(140 * 2.625f, widthOf("column").toFloat(), 1f)
    }

    @Test
    fun aPartInRealDensityKeepsTheNumbersAndADialogOpenedFromItIsScaled() {
        var textScaleInside = 0f
        show {
            RealDensity {
                Box(Modifier.size(100.dp).testTag("page"))
                textScaleInside = with(LocalDensity.current) { 10.sp.toPx() } / 10f
                Dialog(onDismissRequest = {}) {
                    assertEquals(factor, currentUiScale, 0.01f)
                    Box(Modifier.size(100.dp).testTag("dialog"))
                }
            }
        }
        assertEquals(262.5f, widthOf("page").toFloat(), 1f)
        assertEquals(2.625f, textScaleInside, 0.01f)
        assertEquals(262.5f * factor, widthOf("dialog").toFloat(), 1f)
    }

    @Test
    fun theFactorStaysWhenTheWindowChangesAndIsReadAgainForAnotherDisplaySize() {
        fun window(width: Int, height: Int, density: Int) = Configuration().apply {
            screenWidthDp = width
            screenHeightDp = height
            densityDpi = density
        }
        val upright = UiScale.factorFor(window(411, 891, 420))
        assertEquals(factor, upright, 0.0001f)
        assertEquals(upright, UiScale.factorFor(window(891, 371, 420)), 0f)
        assertEquals(1f + (360f / 350f - 1f) / 2f, UiScale.factorFor(window(360, 780, 480)), 0.0001f)
    }

    /** Before Android 15 the height of the window leaves out the system bars. */
    @Test
    fun aSmallTabletStartedSidewaysHasTheSizesOfOneStartedUpright() {
        fun window(width: Int, height: Int, density: Int) = Configuration().apply {
            screenWidthDp = width
            screenHeightDp = height
            smallestScreenWidthDp = 600
            densityDpi = density
        }
        val upright = UiScale.factorFor(window(600, 888, 213))
        UiScale.forgetStart()
        assertEquals(upright, UiScale.factorFor(window(960, 528, 213)), 0f)
        assertEquals(UiScale.factorFor(600f), upright, 0f)
    }

    @Test
    @Config(fontScale = 2f)
    fun theSystemsFontSizeWorksOnTop() {
        var px = 0f
        show { px = with(LocalDensity.current) { 10.sp.toPx() } }
        assertEquals(20f * 2.625f * factor, px, 0.5f)
    }

    @Test
    fun aWindowWithoutTheProviderIsLeftAlone() {
        ActivityScenario.launch(ScaledActivity::class.java).onActivity {
            it.setContent { assertEquals(1f, currentUiScale, 0f) }
        }
        compose.waitForIdle()
    }
}
