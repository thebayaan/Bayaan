// @ai-generated
package com.bayaan.nativeapp.ui.reciters

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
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

/** Live Rust session plus the theme and i18n providers, for Compose behaviour tests. */
internal class ReciterUiTestShell(
    val session: StagedRustSession,
    val i18n: BayaanLocalizationController,
    private val fontProvider: LocaleFontProvider,
) {
    val engine get() = session.nativeEngine.engine
    val strings get() = i18n.strings.value

    @Composable
    fun Content(content: @Composable () -> Unit) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            LocalReciterSyncImageLoad provides true,
        ) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, content = content)
            }
        }
    }

    companion object {
        fun use(tempRoot: File, block: (ReciterUiTestShell) -> Unit) {
            val context = ApplicationProvider.getApplicationContext<Context>()
            StagedRustTestHarness.openHydratedSession(
                tempRoot = tempRoot,
                ioDispatcher = Dispatchers.Unconfined,
                seedSampleTranslationsAndTafseer = false,
            ).use { session ->
                StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
                val i18n = BayaanLocalizationController(
                    rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                    initialLanguage = LanguageCode.EN,
                )
                val fonts = LocaleFontProvider(
                    fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                    assetManager = context.assets,
                )
                block(ReciterUiTestShell(session, i18n, fonts))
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
