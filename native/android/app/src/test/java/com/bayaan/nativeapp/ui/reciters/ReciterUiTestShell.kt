// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.junit4.ComposeContentTestRule
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.performScrollToIndex
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.test.StandardTestDispatcher

/** Live Rust session plus the theme and i18n providers, for Compose behaviour tests. */
internal class ReciterUiTestShell(
    val session: StagedRustSession,
    val i18n: BayaanLocalizationController,
    private val fontProvider: LocaleFontProvider,
    // @ai-start
    private val language: LanguageCode = LanguageCode.EN,
    // @ai-end
) {
    val engine get() = session.nativeEngine.engine
    val strings get() = i18n.strings.value

    @Composable
    fun Content(content: @Composable () -> Unit) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            LocalReciterSyncImageLoad provides true,
            // @ai-start
            // Compose tests resume background work on its own thread.
            LocalPlaylistPickerDispatcher provides Dispatchers.Unconfined,
            // @ai-end
        ) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                // @ai-start
                BayaanTheme(
                    readingTheme = catalog.defaultLight,
                    language = language,
                    themeCatalog = catalog,
                    content = content,
                )
                // @ai-end
            }
        }
    }

    companion object {
        // @ai-start
        fun use(tempRoot: File, language: LanguageCode = LanguageCode.EN, block: (ReciterUiTestShell) -> Unit) {
            // @ai-end
            val context = ApplicationProvider.getApplicationContext<Context>()
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempRoot,
                ioDispatcher = Dispatchers.Unconfined,
                seedSampleTranslationsAndTafseer = false,
            ).use { session ->
                StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
                val i18n = BayaanLocalizationController(
                    rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                    initialLanguage = language,
                )
                val fonts = LocaleFontProvider(
                    fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                    assetManager = context.assets,
                )
                block(ReciterUiTestShell(session, i18n, fonts, language))
            }
        }
    }
}

internal class RecordingPlayerBridge(
    private val delegate: InMemoryPlayerBridge = InMemoryPlayerBridge(),
) : PlayerBridge by delegate {
    val commands = CopyOnWriteArrayList<AudioCommand>()

    override fun dispatch(command: AudioCommand) {
        commands += command
        delegate.dispatch(command)
    }
}

// @ai-start
/**
 * A compose rule for pages that load in the background: what comes back is put in the test's queue and
 * runs on the main thread, as in the app. The default rule goes on in the background thread, where a
 * state change is now and then lost and the test waits for it in vain.
 */
@OptIn(ExperimentalTestApi::class)
internal fun createPageComposeRule(): ComposeContentTestRule = createComposeRule(StandardTestDispatcher())

/** Scrolls the page's list to [index]. Queued work, scrolling included, runs when the clock moves on. */
internal fun ComposeContentTestRule.scrollPageTo(index: Int) {
    onNode(hasScrollToIndexAction()).performScrollToIndex(index)
    repeat(3) { mainClock.advanceTimeByFrame() }
    waitForIdle()
}

/** Scrolls the page's list until [matcher] shows; `performScrollToNode` never ends with [createPageComposeRule]. */
internal fun ComposeContentTestRule.scrollPageTo(matcher: SemanticsMatcher) {
    var index = 0
    while (!onNode(matcher).isDisplayed()) {
        scrollPageTo(index)
        index += 3
    }
}
// @ai-end
