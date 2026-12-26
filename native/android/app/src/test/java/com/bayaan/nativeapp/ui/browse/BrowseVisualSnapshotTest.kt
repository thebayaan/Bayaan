package com.bayaan.nativeapp.ui.browse

import android.app.Application
import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.models.DownloadSpec
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadEnqueuePolicy
import com.bayaan.nativeapp.data.download.DownloadWorkScheduler
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.reciters.LocalReciterSyncImageLoad
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual snapshot suite for
 * Android Explore Bento (12 Curated System Playlists + 2 Browse All tiles), Browse All Surahs,
 * and System Playlist Detail across Light, Dark, Arabic RTL, and Tablet layouts using real staged
 * `Manrope`, `IBMPlexSansArabic`, and `surah_names.ttf` fonts.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BrowseVisualSnapshotTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun snapshotPath(name: String): String = "build/outputs/roborazzi/$name"

    private fun stageReciterImagesIntoContext(context: Context, assetsDir: File) {
        ReciterPortraitAssets.clearCache()
        val src = File(assetsDir, "reciter-images")
        if (!src.isDirectory) return
        val dst = File(context.filesDir, "bayaan_data/reciter-images").apply { mkdirs() }
        src.listFiles()?.forEach { file ->
            if (file.isFile && file.length() > 0L) {
                val target = File(dst, file.name)
                if (!target.isFile || target.length() != file.length()) {
                    file.copyTo(target, overwrite = true)
                }
            }
        }
    }

    private class RecordingPlayerBridge : PlayerBridge {
        private val delegate = InMemoryPlayerBridge()
        val recordedCommands = mutableListOf<AudioCommand>()

        override val uiState: StateFlow<PlayerUiState> get() = delegate.uiState
        override val miniPlayerState: StateFlow<MiniPlayerState> get() = delegate.miniPlayerState
        override val activeVerseKey: StateFlow<VerseKey?> get() = delegate.activeVerseKey

        override fun dispatch(command: AudioCommand) {
            recordedCommands += command
            delegate.dispatch(command)
        }
    }

    private fun withHydratedHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (StagedRustSession, BayaanLocalizationController, LocaleFontProvider) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        MushafFontLoader.clearCache()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            stageReciterImagesIntoContext(context, session.assetsDir)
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
            block(session, i18n, fontProvider)
        }
    }

    @Composable
    private fun SnapshotShell(
        session: StagedRustSession,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        themeSpec: ReadingThemeSpec,
        language: LanguageCode = LanguageCode.EN,
        content: @Composable () -> Unit,
    ) {
        val catalog = session.repository.getReadingThemeCatalog()
        CompositionLocalProvider(
            LocalBayaanRepository provides session.repository,
            LocalReciterSyncImageLoad provides true,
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

    @Test
    fun exploreBentoLightPhone() {
        withHydratedHarness("explore_bento_light") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstTitle = engine.listSystemPlaylistsLocalized().first().titleEn
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ExploreBentoSection(
                        onOpenBrowseAllReciters = {},
                        onOpenBrowseAllSurahs = {},
                        onOpenSystemPlaylist = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstTitle, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("explore_bento_light.png"))
        }
    }

    @Test
    fun exploreBentoDarkPhone() {
        withHydratedHarness("explore_bento_dark") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstTitle = engine.listSystemPlaylistsLocalized().first().titleEn
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("dark-default") ?: catalog.defaultDark

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    ExploreBentoSection(
                        onOpenBrowseAllReciters = {},
                        onOpenBrowseAllSurahs = {},
                        onOpenSystemPlaylist = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstTitle, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("explore_bento_dark.png"))
        }
    }

    @Test
    fun exploreBentoArabicRtlPhone() {
        withHydratedHarness("explore_bento_rtl_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstTitleAr = engine.listSystemPlaylistsLocalized().first().titleAr
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec, language = LanguageCode.AR) {
                    ExploreBentoSection(
                        onOpenBrowseAllReciters = {},
                        onOpenBrowseAllSurahs = {},
                        onOpenSystemPlaylist = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstTitleAr, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("explore_bento_rtl_ar.png"))
        }
    }

    @Test
    fun browseAllSurahsLightPhone() {
        withHydratedHarness("browse_all_surahs_light") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    BrowseAllSurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("browse_all_surahs_light.png"))
        }
    }

    @Test
    fun systemPlaylistDetailLightPhone() {
        withHydratedHarness("system_playlist_light") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstPlaylist = engine.listSystemPlaylistsLocalized().first()
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SystemPlaylistDetailScreen(
                        newReciterSeed = { 0L },
                        // Loads in place: Compose tests resume background work on its own thread.
                        ioDispatcher = Dispatchers.Unconfined,
                        repository = session.repository,
                        playerBridge = playerBridge,
                        playlistId = firstPlaylist.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstPlaylist.titleEn, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("system_playlist_detail_light.png"))
        }
    }

    @Test
    fun systemPlaylistDetailDarkPhone() {
        withHydratedHarness("system_playlist_dark") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstPlaylist = engine.listSystemPlaylistsLocalized().first()
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("dark-default") ?: catalog.defaultDark
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SystemPlaylistDetailScreen(
                        newReciterSeed = { 0L },
                        // Loads in place: Compose tests resume background work on its own thread.
                        ioDispatcher = Dispatchers.Unconfined,
                        repository = session.repository,
                        playerBridge = playerBridge,
                        playlistId = firstPlaylist.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstPlaylist.titleEn, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("system_playlist_detail_dark.png"))
        }
    }

    @Test
    fun systemPlaylistDetailArabicRtlPhone() {
        withHydratedHarness("system_playlist_rtl_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstPlaylist = engine.listSystemPlaylistsLocalized().first()
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec, language = LanguageCode.AR) {
                    SystemPlaylistDetailScreen(
                        newReciterSeed = { 0L },
                        // Loads in place: Compose tests resume background work on its own thread.
                        ioDispatcher = Dispatchers.Unconfined,
                        repository = session.repository,
                        playerBridge = playerBridge,
                        playlistId = firstPlaylist.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstPlaylist.titleAr, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()
            composeRule.onRoot().captureRoboImage(snapshotPath("system_playlist_detail_rtl_ar.png"))
        }
    }

    // ── Behavioral Parity Tests (R2 Remediation) ──────────────────────────────

    @Test
    fun browseAllSurahsSearchFiltersAndPersistsSortAndViewModeToRustUserDb() {
        withHydratedHarness("browse_behav_surahs_persist") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseViewMode", "list", 1_000L)
            engine.setPreference("browseSortOption", "asc", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    BrowseAllSurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }

            // Live search via Rust searchSurahs
            composeRule.onNodeWithTag("browse_surahs_search_input").performTextReplacement("kahf")
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText("Al-Kahf", substring = true)
                    .fetchSemanticsNodes().isNotEmpty() &&
                    composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                        .fetchSemanticsNodes().isEmpty()
            }

            // Clear search -> toggle sort & view mode -> verify Rust UserDb persistence (M-05)
            composeRule.onNodeWithTag("browse_surahs_search_input").performTextReplacement("")
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                composeRule.onAllNodesWithText("Al-Fatihah", substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithTag("surah_sort_desc").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                engine.getPreference("browseSortOption") == "desc"
            }
            assertEquals("desc", engine.getPreference("browseSortOption"))

            composeRule.onNodeWithTag("surah_controls_view_toggle").performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                engine.getPreference("browseViewMode") == "card"
            }
            assertEquals("card", engine.getPreference("browseViewMode"))
        }
    }

    @Test
    fun browseAllSurahsHydratesPersistedSortAndViewModeFromRustUserDb() {
        withHydratedHarness("browse_behav_surahs_hydrate") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            engine.setPreference("browseSortOption", "revelation", 1_000L)
            engine.setPreference("browseViewMode", "card", 1_000L)
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    BrowseAllSurahsScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            val firstRevSurahName = engine.surah(96u).name
            // Revelation sort starts with Surah 96 (Al-'Alaq), proving hydration from UserDb (M-05)
            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstRevSurahName, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
        }
    }

    @Test
    fun systemPlaylistDetailPlayDispatchesLocalizedQueueInArabicRtl() {
        withHydratedHarness("browse_behav_playlist_play_ar", language = LanguageCode.AR) { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val firstPlaylist = engine.listSystemPlaylistsLocalized().first()
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val recordingBridge = RecordingPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec, language = LanguageCode.AR) {
                    SystemPlaylistDetailScreen(
                        newReciterSeed = { 0L },
                        // Loads in place: Compose tests resume background work on its own thread.
                        ioDispatcher = Dispatchers.Unconfined,
                        repository = session.repository,
                        playerBridge = recordingBridge,
                        playlistId = firstPlaylist.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(firstPlaylist.titleAr, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()

            // Click Arabic Play button ("تشغيل") -> verify LoadQueue with Arabic Rewayah subtitle (B-01)
            val playLabel = i18n.strings.value.get("common:actions.play")
            composeRule.onNodeWithContentDescription(playLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                recordingBridge.recordedCommands.any { it is AudioCommand.LoadQueue }
            }
            val loadCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.LoadQueue>().first()
            assertEquals(firstPlaylist.surahIds.size, loadCmd.tracks.size)
            loadCmd.tracks.forEach { track ->
                assertFalse(
                    "Arabic playlist track subtitle must not leak English 'Hafs': ${track.subtitle}",
                    track.subtitle.contains("Hafs", ignoreCase = true),
                )
            }
        }
    }

    @Test
    fun systemPlaylistDetailShuffleLoadsCanonicalOrderAndRustUnshuffleRestoresIt() {
        withHydratedHarness("browse_behav_playlist_shuffle_unshuffle") { session, i18n, fontProvider ->
            val engine = session.nativeEngine.engine
            val targetPlaylist = engine.listSystemPlaylistsLocalized().first { it.surahIds.size >= 4 }
            val canonicalSurahIds = targetPlaylist.surahIds.map { it.toInt() }
            val catalog = session.repository.getReadingThemeCatalog()
            val themeSpec = catalog.byId("default") ?: catalog.defaultLight
            val recordingBridge = RecordingPlayerBridge()

            composeRule.setContent {
                SnapshotShell(session, i18n, fontProvider, themeSpec) {
                    SystemPlaylistDetailScreen(
                        newReciterSeed = { 0L },
                        // Loads in place: Compose tests resume background work on its own thread.
                        ioDispatcher = Dispatchers.Unconfined,
                        repository = session.repository,
                        playerBridge = recordingBridge,
                        playlistId = targetPlaylist.id,
                        onBack = {},
                        engine = engine,
                    )
                }
            }

            composeRule.waitUntil(timeoutMillis = 10_000L) {
                composeRule.onAllNodesWithText(targetPlaylist.titleEn, substring = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.waitForIdle()

            val shuffleLabel = i18n.strings.value.get("common:actions.shuffle")
            composeRule.onNodeWithContentDescription(shuffleLabel).performClick()
            composeRule.waitUntil(timeoutMillis = 20_000L) {
                recordingBridge.recordedCommands.any { it is AudioCommand.ShuffleQueue }
            }

            val loadCmd = recordingBridge.recordedCommands.filterIsInstance<AudioCommand.LoadQueue>().first()
            // R2-M3: LoadQueue must receive canonical unshuffled playlist order (NEVER Kotlin .shuffled())
            assertEquals(
                "SystemPlaylistDetail shuffle must load canonical tracks so Rust original_order stays intact (R2-M3)",
                canonicalSurahIds,
                loadCmd.tracks.map { it.surah },
            )
            assertTrue(loadCmd.startIndex in loadCmd.tracks.indices)

            // Execute LoadQueue -> ShuffleQueue -> UnshuffleQueue on live Rust PlaybackQueue
            session.nativeEngine.audioUnifiedDispatch(loadCmd)
            session.nativeEngine.audioUnifiedDispatch(
                AudioCommand.ShuffleQueue(source = AudioSourceKind.MAIN, seed = 77L),
            )
            val shuffledSnap = session.nativeEngine.audioQueueSnapshot(AudioSourceKind.MAIN)
            assertTrue("Rust queue must report shuffled=true", shuffledSnap.shuffled)
            assertEquals(canonicalSurahIds.size, shuffledSnap.tracks.size)

            session.nativeEngine.audioUnifiedDispatch(
                AudioCommand.UnshuffleQueue(source = AudioSourceKind.MAIN),
            )
            val unshuffledSnap = session.nativeEngine.audioQueueSnapshot(AudioSourceKind.MAIN)
            assertFalse("Rust queue must report shuffled=false after UnshuffleQueue", unshuffledSnap.shuffled)
            assertEquals(
                "Rust UnshuffleQueue must losslessly restore canonical playlist order (R2-M3)",
                canonicalSurahIds,
                unshuffledSnap.tracks.map { it.surah?.toInt() },
            )
        }
    }

    @Test
    fun systemPlaylistDetailRefreshesDownloadedStateOnLiveRustDownloadEvent() {
        withHydratedHarness("browse_behav_playlist_live_dl_event") { session, i18n, fontProvider ->
            val context = ApplicationProvider.getApplicationContext<Context>()
            val engine = session.nativeEngine.engine
            val targetPlaylist = engine.listSystemPlaylistsLocalized().first { it.surahIds.isNotEmpty() }
            val resolvedDefault = engine.resolveReciterForSystemPlaylistSeeded(targetPlaylist.id, 0L)!!
            val firstSurahId = targetPlaylist.surahIds.first().toInt()
            val firstSurahName = engine.surah(firstSurahId.toUShort()).name
            val firstRowLabel = "$firstSurahId. $firstSurahName"

            val enqueuedSpecs = CopyOnWriteArrayList<DownloadSpec>()
            val scheduler = object : DownloadWorkScheduler {
                override fun enqueue(
                    spec: DownloadSpec,
                    title: String,
                    requireUnmetered: Boolean,
                    initialDelayMs: Long,
                    policy: DownloadEnqueuePolicy,
                    subtitle: String,
                ) {
                    enqueuedSpecs += spec
                }

                override fun cancel(taskId: String) = Unit
            }

            BayaanDownloadExecutor(
                engineProvider = { engine },
                documentsDir = context.filesDir,
                cachesDir = context.cacheDir,
                scheduler = scheduler,
                okHttpClient = OkHttpClient(),
                engineEvents = session.nativeEngine.engineEvents,
                ioDispatcher = Dispatchers.Unconfined,
            ).use { executor ->
                val catalog = session.repository.getReadingThemeCatalog()
                val themeSpec = catalog.byId("default") ?: catalog.defaultLight
                val playerBridge = InMemoryPlayerBridge()

                composeRule.setContent {
                    SnapshotShell(session, i18n, fontProvider, themeSpec) {
                        SystemPlaylistDetailScreen(
                            newReciterSeed = { 0L },
                            // Loads in place: Compose tests resume background work on its own thread.
                            ioDispatcher = Dispatchers.Unconfined,
                            repository = session.repository,
                            playerBridge = playerBridge,
                            playlistId = targetPlaylist.id,
                            onBack = {},
                            engine = engine,
                            downloadExecutor = executor,
                        )
                    }
                }

                composeRule.waitUntil(timeoutMillis = 10_000L) {
                    composeRule.onAllNodesWithText(firstRowLabel).fetchSemanticsNodes().isNotEmpty()
                }

                val removeLabel = i18n.strings.value.get("sheets:downloadOptions.removeTitle")
                val downloadLabel = i18n.strings.value.get("common:actions.download")

                // Before download: options sheet displays "Download" -> tap to enqueue via executor
                composeRule.onNodeWithText(firstRowLabel).performTouchInput { longClick() }
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    composeRule.onAllNodesWithText(downloadLabel).fetchSemanticsNodes().isNotEmpty()
                }
                composeRule.onNodeWithText(downloadLabel).performClick()

                // Wait for enqueueSurah to finish on Dispatchers.IO before committing the staged file
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    enqueuedSpecs.isNotEmpty()
                }
                val spec = enqueuedSpecs.first()
                val payload = "BAYAAN-PLAYLIST-DL-BYTES".toByteArray(Charsets.UTF_8)
                val partFile = File(spec.partPath).apply {
                    parentFile?.mkdirs()
                    writeBytes(payload)
                }
                engine.downloadOnCompleted(spec.taskId, payload.size.toULong())
                val finalFile = File(spec.finalPath).apply { parentFile?.mkdirs() }
                if (partFile.exists()) partFile.renameTo(finalFile)
                executor.refreshFromRust()

                // Wait for Rust UserDb to reflect completed download and UI to react to engineEvents
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    engine.downloadsForReciterSorted(resolvedDefault.reciter.id).any {
                        it.surahNumber.toInt() == firstSurahId && it.rewayatId == resolvedDefault.rewayah.id
                    }
                }
                composeRule.waitForIdle()

                // Long-press again without leaving the screen -> must now show "Remove Download" (R2-m3)
                composeRule.onNodeWithText(firstRowLabel).performTouchInput { longClick() }
                composeRule.waitUntil(timeoutMillis = 20_000L) {
                    composeRule.onAllNodesWithText(removeLabel).fetchSemanticsNodes().isNotEmpty()
                }
                assertTrue(
                    "SystemPlaylistDetail must observe live download completion and flip to Remove Download (R2-m3)",
                    composeRule.onAllNodesWithText(removeLabel).fetchSemanticsNodes().isNotEmpty(),
                )
            }
        }
    }
}
