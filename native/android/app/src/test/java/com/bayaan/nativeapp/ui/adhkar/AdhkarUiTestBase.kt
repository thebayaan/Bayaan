// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import android.app.Application
import android.content.Context
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.test.core.app.ApplicationProvider
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Shows the adhkar screens over a live Rust engine. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
abstract class AdhkarUiTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    @After
    fun tearDown() {
        AdhkarSessionRuntime.clearForTesting()
    }

    protected class CapturingPlayerBridge : PlayerBridge {
        private val _uiState = MutableStateFlow(PlayerUiState())
        override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()
        private val _miniPlayerState = MutableStateFlow(MiniPlayerState())
        override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()
        private val _activeVerseKey = MutableStateFlow<VerseKey?>(null)
        override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()
        val commands = mutableListOf<AudioCommand>()

        override fun dispatch(command: AudioCommand) {
            commands += command
        }
    }

    protected fun withHydratedAdhkarHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        playerBridge: PlayerBridge = InMemoryPlayerBridge(),
        block: (
            session: StagedRustSession,
            store: AdhkarStore,
            i18n: BayaanLocalizationController,
            fontProvider: LocaleFontProvider,
        ) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        AdhkarAssets.clearCaches()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val store = AdhkarStore(
                backend = backend,
                playerBridge = playerBridge,
                clockMs = { 1_760_000_000_000L },
                ioDispatcher = Dispatchers.Unconfined,
            )
            runBlocking {
                store.hydrate(language = language, heroSeed = 42L)
            }

            // Guardrail: verify real bundled fonts & PNGs are staged on disk (never Roboto fallback).
            assertTrue(
                "ScheherazadeNew-Regular.ttf must exist in staged fonts",
                File(context.filesDir, "bayaan_data/fonts/ScheherazadeNew-Regular.ttf").isFile,
            )
            assertTrue(
                "morning-adhkar-light.png must exist in staged adhkar-images",
                File(session.assetsDir, "adhkar-images/morning-adhkar-light.png").isFile,
            )

            try {
                block(session, store, i18n, fontProvider)
            } finally {
                store.disposeUiMirror()
            }
        }
    }

    @Composable
    protected fun AdhkarRepoShell(
        repository: BayaanRepository,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides repository,
            LocalAdhkarSyncImageLoad provides true,
        ) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(
                    readingTheme = themeSpec,
                    language = language,
                    themeCatalog = catalog,
                ) {
                    content()
                }
            }
        }
    }

    @Composable
    protected fun AdhkarSnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        AdhkarRepoShell(
            repository = session.repository,
            i18n = i18n,
            fontProvider = fontProvider,
            themeSpec = themeSpec,
            language = language,
            content = content,
        )
    }

    protected fun morningIds(store: AdhkarStore): List<String> =
        store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.map { it.id }

    @Composable
    protected fun ScreenUnderTest(
        session: StagedRustSession,
        store: AdhkarStore,
        bridge: PlayerBridge,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        backend: AdhkarBackend = store.backend,
        initialCategoryId: String? = null,
        initialDhikrId: String? = null,
        focusDhikrInList: Boolean = false,
    ) {
        val theme = session.repository.getReadingThemeCatalog().defaultLight
        AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
            AdhkarScreen(
                repository = session.repository,
                playerBridge = bridge,
                onNavigateBack = {},
                initialCategoryId = initialCategoryId,
                initialDhikrId = initialDhikrId,
                focusDhikrInList = focusDhikrInList,
                backend = backend,
                assetsRootDir = session.assetsDir,
                ioDispatcher = Dispatchers.Unconfined,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }

    protected fun clickTag(tag: String) {
        composeRule.onNodeWithTag(tag).performClick()
        composeRule.waitForIdle()
    }
}
