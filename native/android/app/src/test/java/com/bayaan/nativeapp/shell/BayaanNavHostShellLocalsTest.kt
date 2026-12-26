// @ai-generated
package com.bayaan.nativeapp.shell

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.foundation.clickable
import androidx.compose.material3.Text
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.navigation.NavHostController
import androidx.navigation.compose.rememberNavController
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.mushaf.LocalOpenContentSettings
import com.bayaan.nativeapp.ui.navigation.BayaanNavHost
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.BayaanScreenSlots
import com.bayaan.nativeapp.ui.player.LocalPlayerShell
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** What the navigation host gives the reader and the player around their own parameters. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanNavHostShellLocalsTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private class FakePlayer : PlayerBridge {
        override val uiState = MutableStateFlow(PlayerUiState())
        override val miniPlayerState = MutableStateFlow(MiniPlayerState())
        override val activeVerseKey = MutableStateFlow<VerseKey?>(null)
        override fun dispatch(command: AudioCommand) = Unit
    }

    private fun withHost(screens: BayaanScreenSlots, block: (FakePlayer, NavHostController) -> Unit) {
        val dir = tempFolder.newFolder()
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir).use { nativeEngine ->
            val repository = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val player = FakePlayer()
            lateinit var navController: NavHostController
            composeRule.setContent {
                navController = rememberNavController()
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanNavHost(
                            repository = repository,
                            playerBridge = player,
                            onLanguageChanged = {},
                            navController = navController,
                            screens = screens,
                            enableColdMushafRestore = false,
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            block(player, navController)
            repository.close()
        }
    }

    @Test
    fun theContentPageOpensFromTheReaderAndBackReturnsToIt() = withHost(
        BayaanScreenSlots(
            home = { Text("home") },
            mushaf = { _, _ ->
                val open = LocalOpenContentSettings.current
                Text("reader", modifier = Modifier.clickable { open?.invoke() })
            },
        ),
    ) { _, navController ->
        composeRule.runOnUiThread { navController.navigate(BayaanRoutes.mushaf(5, null, null)) }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("reader").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("settings_content_manager_page").assertIsDisplayed()

        composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("reader").assertIsDisplayed()
    }

    @Test
    fun thePlayerOpensAReciterOnce() = withHost(
        BayaanScreenSlots(
            home = {
                val shell = LocalPlayerShell.current
                Text("home", modifier = Modifier.clickable { shell.openReciter?.invoke("reciter-1") })
            },
            reciterDetail = { _, args ->
                val shell = LocalPlayerShell.current
                Text("profile ${args.reciterId}", modifier = Modifier.clickable { shell.openReciter?.invoke("reciter-1") })
            },
        ),
    ) { _, navController ->
        composeRule.onNodeWithText("home").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("profile reciter-1").assertIsDisplayed()
        val entryId = navController.currentBackStackEntry?.id

        composeRule.onNodeWithText("profile reciter-1").performClick()
        composeRule.waitForIdle()
        assertEquals("The open profile stays as it is", entryId, navController.currentBackStackEntry?.id)
    }

    @Test
    fun aChangeOfRewayahIsSaidOnScreensWithoutTheirOwnNotice() = withHost(
        BayaanScreenSlots(home = { Text("home") }),
    ) { player, _ ->
        composeRule.runOnUiThread {
            player.uiState.value = PlayerUiState(
                activeNotice = AudioNotice(
                    kind = FfiAudioNoticeKind.PLAYING_REWAYAH_SWITCH,
                    preset = FfiAudioNoticePreset.DONE,
                    title = "Now reading",
                    rewayah = RewayahId.WARSH,
                    dedupeKey = "warsh",
                ),
            )
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Now reading").assertIsDisplayed()
    }
}
