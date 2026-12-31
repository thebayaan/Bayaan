// @ai-generated
package com.bayaan.nativeapp.ui.mushaf

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.runtime.Composable
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.PlaybackRates
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.player.sheets.PlaybackSpeed
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Verse playback goes down to a quarter speed, as in today's app; the main player's menu does not change. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w360dp-h915dp-notnight-xxhdpi")
class QuarterSpeedRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private fun withEngine(block: (UniFfiBayaanNativeEngine) -> Unit) {
        val dir = tempFolder.newFolder()
        UniFfiBayaanNativeEngine(
            initialEngine = BayaanEngine.openFast(
                assetsDir = dir.absolutePath,
                userDbPath = File(dir, "user.db").absolutePath,
                initialLanguage = FfiLanguageCode.EN,
                memoryTier = FfiMemoryTier.STANDARD4_GB,
            ),
            assetsRootDir = dir,
        ).use(block)
    }

    private fun show(engine: UniFfiBayaanNativeEngine, content: @Composable (ReadingThemeCatalog) -> Unit) {
        val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine.engine }, LanguageCode.EN)
        val catalog = ReadingThemeCatalog.fromFfi(engine.getReadingThemes())
        composeRule.setContent {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) { content(catalog) }
            }
        }
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(500L)
        composeRule.waitForIdle()
    }

    @Test
    fun theVerseSpeedsStartAtAQuarterAndTheMainMenuAtAHalf() {
        assertEquals(listOf(0.25f, 0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f), PlaybackRates.verse)
        assertEquals(0.25f, PlaybackRates.clamp(0.1f), 0f)
        assertEquals(2.0f, PlaybackRates.clamp(3f), 0f)
        assertEquals(0.5f, PlaybackSpeed.presets.first())
    }

    @Test
    fun theMushafPlayerTakesAQuarterSpeed() = withEngine { engine ->
        engine.engine.mushafPlayerSetRate(0.25f)
        assertEquals(0.25f, engine.engine.mushafPlayerRate(), 0f)
        assertEquals(listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f), engine.engine.audioPlaybackSpeedPresets().options)
    }

    @Test
    fun thePlayOptionsOfferAQuarterSpeed() = withEngine { engine ->
        val chosen = mutableListOf<Float>()
        show(engine) { catalog ->
            MushafAudioOptionsSheet(
                reciters = emptyList(),
                selectedRewayatId = "",
                playbackRate = 0.25f,
                autoPageTurnEnabled = true,
                hasActiveAbRepeat = false,
                defaultRangeStart = VerseKey(2, 1),
                defaultRangeEnd = VerseKey(2, 5),
                defaultVerseRepeatCount = 1,
                defaultRangeRepeatCount = 1,
                themeSpec = catalog.defaultLight,
                onSelectReciter = {},
                onSetPlaybackRate = { chosen.add(it) },
                onToggleAutoPageTurn = {},
                onPlayRange = { _, _, _, _, _ -> },
                onClearAbRepeat = {},
                onDismiss = {},
                isTablet = false,
            )
        }
        composeRule.onNodeWithText("0.25x").performScrollTo().assertIsSelected().performClick()
        composeRule.waitForIdle()
        assertEquals(listOf(0.25f), chosen)
    }
}
