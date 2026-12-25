// @ai-generated
package com.bayaan.nativeapp.ui.collection

import android.app.Application
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.ui.reciters.LocalPlaylistPickerDispatcher
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasSetTextAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.models.DownloadSpec
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.Rule
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Shows the collection over a live Rust engine. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
abstract class CollectionRobolectricTestBase {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    protected class NoopWorkScheduler : DownloadWorkScheduler {
        override fun enqueue(
            spec: DownloadSpec,
            title: String,
            requireUnmetered: Boolean,
            initialDelayMs: Long,
            policy: DownloadEnqueuePolicy,
            subtitle: String,
        ) = Unit

        override fun cancel(taskId: String) = Unit
    }

    protected fun withHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (StagedRustSession, RustCollectionController, BayaanLocalizationController, LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        val root = tempFolder.newFolder(testName)
        val cachesDir = File(root, "cache").apply { mkdirs() }
        StagedRustTestHarness.openHydratedSession(
            tempRoot = root,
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
            val executor = BayaanDownloadExecutor(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                cachesDir = cachesDir,
                scheduler = NoopWorkScheduler(),
                okHttpClient = OkHttpClient(),
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            )
            var now = 1_700_000_000_000L
            val controller = RustCollectionController(
                engineProvider = { session.nativeEngine.engine },
                documentsDir = session.documentsDir,
                downloadExecutor = executor,
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
                clockMs = { now += 1_000L; now },
            )
            try {
                runBlocking {
                    controller.setArabicLocale(language == LanguageCode.AR)
                    controller.refreshAll()
                }
                block(session, controller, i18n, fontProvider)
            } finally {
                controller.close()
                executor.close()
            }
        }
    }

    @Composable
    protected fun TestShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        theme: ReadingThemeSpec = session.repository.getReadingThemeCatalog().defaultLight,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            // Compose tests resume background work on its own thread.
            LocalPlaylistPickerDispatcher provides Dispatchers.Unconfined,
        ) {
            BayaanLocalizationProvider(controller = i18n, fontProvider = fontProvider) {
                BayaanTheme(readingTheme = theme, language = language, themeCatalog = catalog) {
                    content()
                }
            }
        }
    }

    @Composable
    protected fun Screen(
        session: StagedRustSession,
        controller: RustCollectionController,
        initialDestination: CollectionDestination = CollectionDestination.Hub,
        onOpenUploads: () -> Unit = {},
    ) {
        CollectionScreen(
            repository = session.repository,
            onOpenVerse = {},
            onOpenPage = {},
            onOpenUploads = onOpenUploads,
            collectionController = controller,
            engineProvider = { session.nativeEngine.engine },
            documentsDir = session.documentsDir,
            initialDestination = initialDestination,
        )
    }

    protected fun countOf(text: String): Int =
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().size

    protected fun settle(dispatcher: kotlinx.coroutines.test.TestDispatcher) {
        repeat(5) {
            dispatcher.scheduler.advanceUntilIdle()
            composeRule.waitForIdle()
        }
    }

    protected fun createPlaylistFromHub(name: String) {
        composeRule.onNodeWithText("Add to Collection").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Create New Playlist").performClick()
        composeRule.waitForIdle()
        composeRule.onNode(hasSetTextAction()).performTextInput(name)
        composeRule.waitForIdle()
        composeRule.onNode(hasClickAction() and hasText("Create", substring = true) and !hasText("Playlist", substring = true))
            .performClick()
        composeRule.waitForIdle()
    }

    protected class RecordingPlayerBridge(
        private val delegate: InMemoryPlayerBridge = InMemoryPlayerBridge(),
    ) : PlayerBridge by delegate {
        val commands = mutableListOf<AudioCommand>()

        override fun dispatch(command: AudioCommand) {
            commands += command
        }

        val queues: List<Pair<List<Int?>, Int>>
            get() = commands.filterIsInstance<AudioCommand.LoadQueue>()
                .map { load -> load.tracks.map { it.surah } to load.startIndex }
    }

    @Composable
    protected fun PlayerScreen(
        session: StagedRustSession,
        controller: RustCollectionController,
        bridge: PlayerBridge,
        destination: CollectionDestination,
    ) {
        CollectionScreen(
            repository = session.repository,
            onOpenVerse = {},
            onOpenPage = {},
            playerBridge = bridge,
            collectionController = controller,
            engineProvider = { session.nativeEngine.engine },
            documentsDir = session.documentsDir,
            initialDestination = destination,
        )
    }

    protected fun RustCollectionController.playlistOf(name: String, surahs: IntRange): Pair<String, String> =
        runBlocking {
            val reciter = uiState.value.catalogReciters.first { r ->
                r.rewayat.any { stream -> surahs.all { it.toUShort() in stream.surahList } }
            }
            val rewayat = reciter.rewayat.first { stream -> surahs.all { it.toUShort() in stream.surahList } }
            val playlist = createPlaylist(name, "#6366F1")!!
            surahs.forEach { addTrackToPlaylist(playlist.id, it, reciter.id, rewayat.id) }
            playlist.id to reciter.id
        }

    protected fun upload(id: String, surah: Int?, fileName: String) = FfiUserUpload(
        id = id,
        localPath = "$id.mp3",
        originalFilename = fileName,
        title = null,
        reciterId = null,
        customReciterId = null,
        surahNumber = surah?.toUShort(),
        startVerse = null,
        endVerse = null,
        durationMs = 1_000uL,
        uploadType = surah?.let { FfiUserUploadType.SURAH },
        category = null,
        rewayah = null,
        style = null,
        recordingType = null,
        isPersonal = true,
        createdAtMs = 1L,
        updatedAtMs = 1L,
    )
}
