package com.bayaan.nativeapp.ui.home

import android.app.Application
import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.FfiHomeCardOptionsInput
import com.bayaan.core.ffi.FfiHomeCardVariant
import com.bayaan.core.ffi.FfiHomeFeedOptions
import com.bayaan.core.ffi.FfiHomeShelfKind
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.adhkar.ADHKAR_SESSION_PREF_KEY
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import com.bayaan.nativeapp.ui.adhkar.RustAdhkarBackend
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.SheetDragHandle
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.github.takahirom.roborazzi.captureRoboImage
import java.io.File
import java.time.LocalDateTime
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/**
 * Deterministic Roborazzi 1.59.0 + Robolectric 4.16.1 Native Graphics visual & behavioral suite
 * for Android A6A Home Screen using genuine staged `Manrope`, `IBMPlexSansArabic`, bundled reciter
 * portraits, bundled Adhkar illustrations, live Rust `bayaan-i18n` en/ar locales, and live Rust
 * `BayaanEngine.buildRichHomeFeed` + `UserDb`:
 *
 * 1. Behavioral test verifying Rust hydration + `Clear` recents + ZERO `bayaan_home_recents`
 *    `SharedPreferences` creation or writes.
 * 2. `home_phone_light.png` (Phone Light, English LTR, `Manrope`)
 * 3. `home_phone_dark.png` (Phone Dark, English LTR, `Manrope`)
 * 4. `home_phone_rtl_ar.png` (Phone Light, Arabic RTL, `IBMPlexSansArabic` + LTR playback progress)
 * 5. `home_tablet_2to1_hero_light.png` (Tablet `1280x800dp` 2:1 Hero row + Rust peek shelves)
 * 6. `home_card_options_sheet_light.png` (Material 3 `HomeCardOptionsSheet` inside bottom-sheet chrome)
 * 7. Full Compose interaction tests: Hero CTAs, full rewayah queue resume & live progress / channel
 *    isolation, long-press options sheet UserDb mutations, cold-launch Adhkar session restore +
 *    Quran isolation + Arabic localization, and Arabic Rewayat card localization.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeVisualSnapshotTest {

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

    private val fixedFridayMorning: LocalDateTime = LocalDateTime.of(2026, 4, 10, 10, 0)
    private val fixedSeed: Long = 1_700_000_004L

    private fun snapshotFilePath(name: String): String = "build/outputs/roborazzi/$name"

    private class CapturingHomePlayerBridge(
        initialState: PlayerUiState = PlayerUiState(),
    ) : PlayerBridge {
        private val _uiState = MutableStateFlow(initialState)
        override val uiState: StateFlow<PlayerUiState> = _uiState.asStateFlow()
        private val _miniPlayerState = MutableStateFlow(initialState.miniPlayer)
        override val miniPlayerState: StateFlow<MiniPlayerState> = _miniPlayerState.asStateFlow()
        private val _activeVerseKey = MutableStateFlow(initialState.activeVerseKey)
        override val activeVerseKey: StateFlow<VerseKey?> = _activeVerseKey.asStateFlow()
        val commands = mutableListOf<AudioCommand>()

        override fun dispatch(command: AudioCommand) {
            commands += command
        }

        fun setState(next: PlayerUiState) {
            _uiState.value = next
            _miniPlayerState.value = next.miniPlayer
            _activeVerseKey.value = next.activeVerseKey
        }
    }

    private fun stageHomeImagesIntoContext(context: Context, assetsDir: File) {
        HomeImageAssets.clearCache()
        for (dirName in listOf("reciter-images", "adhkar-images")) {
            val src = File(assetsDir, dirName)
            if (!src.isDirectory) continue
            val dst = File(context.filesDir, "bayaan_data/$dirName").apply { mkdirs() }
            src.listFiles()?.forEach { file ->
                if (file.isFile && file.length() > 0L) {
                    val target = File(dst, file.name)
                    if (!target.isFile || target.length() != file.length()) {
                        file.copyTo(target, overwrite = true)
                    }
                }
            }
        }
    }

    private fun seedRealisticHomeUserData(engine: UniFfiHomeFeedEngine) {
        val timeCtx = localTimeContextOf(fixedFridayMorning)
        val probe = engine.buildRichHomeFeed(
            time = timeCtx,
            options = FfiHomeFeedOptions(
                sessionSeed = fixedSeed,
                recitersViewOpenCount = 0u,
                timestampsRegistryLoaded = true,
                activeAdhkarSession = null,
                isAudioPlaying = false,
                rowConfig = null,
                lastCompletedRecitation = null,
                customPinnedItems = emptyList(),
                recentLimit = 20u,
            ),
        )
        val featured = probe.shelves
            .firstOrNull { it.kind == FfiHomeShelfKind.FEATURED }
            ?.reciters
            .orEmpty()
        if (featured.isEmpty()) return

        val nowMs = timeCtx.nowUnixMs
        val reciter0 = featured[0]
        val reciter1 = featured.getOrElse(1) { reciter0 }
        val reciter2 = featured.getOrElse(2) { reciter1 }

        engine.recordListeningHistory(
            entry = FfiListeningHistoryEntry(
                id = "snap-hist-1",
                reciterId = reciter0.id,
                rewayatId = reciter0.rewayat.firstOrNull()?.id,
                surahNumber = 18u,
                positionMs = 480_000uL,
                durationMs = 1_560_000uL,
                isUserUpload = false,
                userRecitationId = null,
                titleOverride = null,
                artistOverride = null,
                playCount = 2u,
                updatedAtMs = nowMs,
            ),
            incrementPlays = true,
        )
        engine.recordListeningHistory(
            entry = FfiListeningHistoryEntry(
                id = "snap-hist-2",
                reciterId = reciter1.id,
                rewayatId = reciter1.rewayat.firstOrNull()?.id,
                surahNumber = 67u,
                positionMs = 150_000uL,
                durationMs = 420_000uL,
                isUserUpload = false,
                userRecitationId = null,
                titleOverride = null,
                artistOverride = null,
                playCount = 1u,
                updatedAtMs = nowMs - 60_000L,
            ),
            incrementPlays = true,
        )

        engine.toggleFavoriteReciter(reciter0.id, reciter0.rewayat.firstOrNull()?.id, nowMs)
        engine.toggleFavoriteReciter(reciter1.id, reciter1.rewayat.firstOrNull()?.id, nowMs - 10)
        if (reciter2.id != reciter1.id) {
            engine.toggleFavoriteReciter(reciter2.id, reciter2.rewayat.firstOrNull()?.id, nowMs - 20)
        }

        val plId = "snap-pl-friday"
        engine.createPlaylist(
            FfiUserPlaylist(
                id = plId,
                name = "Friday Essentials",
                description = null,
                color = "#6366F1",
                createdAtMs = nowMs,
                updatedAtMs = nowMs,
                itemCount = 0u,
            ),
        )
        engine.addPlaylistTrackDedup(
            track = FfiPlaylistTrack(
                id = "snap-trk-1",
                playlistId = plId,
                surahNumber = 18u,
                reciterId = reciter0.id,
                rewayatId = reciter0.rewayat.firstOrNull()?.id,
                userRecitationId = null,
                orderIndex = 0u,
                addedAtMs = nowMs,
            ),
            nowMs = nowMs,
        )
    }

    private fun withHomeSnapshotHarness(
        testName: String,
        language: LanguageCode = LanguageCode.EN,
        block: (
            context: Context,
            session: StagedRustSession,
            engine: UniFfiHomeFeedEngine,
            i18n: BayaanLocalizationController,
            fontProvider: LocaleFontProvider,
        ) -> Unit,
    ) {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(testName),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            stageHomeImagesIntoContext(context, session.assetsDir)
            if (language != LanguageCode.EN) {
                runBlocking {
                    session.repository.updatePreferences { it.copy(language = language) }
                }
            }
            val engine = UniFfiHomeFeedEngine(session.nativeEngine.engine)
            seedRealisticHomeUserData(engine)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = language,
            )
            val fontProvider = LocaleFontProvider(
                fontsDir = File(context.filesDir, "bayaan_data/fonts"),
                assetManager = context.assets,
            )
            block(context, session, engine, i18n, fontProvider)
        }
    }

    @Composable
    private fun HomeSnapshotShell(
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
            LocalHomeSyncImageLoad provides true,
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

    /** Exact `HomeAdaptiveSheetContainer` bottom-sheet chrome (`20dp` top corners, top/left/right `text@0.08` hairline with zero bottom border, `SheetDragHandle`, `40dp` bottom padding) for `A6-R2-V03`. */
    @Composable
    private fun HomeBottomSheetSnapshotFrame(
        content: @Composable ColumnScope.() -> Unit,
    ) {
        val colors = Bayaan.colors
        val sheetShape = RoundedCornerShape(topStart = 20.dp, topEnd = 20.dp)
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.45f)),
            contentAlignment = Alignment.BottomCenter,
        ) {
            Surface(
                modifier = Modifier
                    .fillMaxWidth()
                    .homeTopAndSidesSheetBorder(
                        color = colors.text(0.08f),
                        cornerRadius = 20.dp,
                    ),
                shape = sheetShape,
                color = colors.background,
                tonalElevation = 0.dp,
            ) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = 20.dp)
                        .padding(bottom = 40.dp),
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    SheetDragHandle()
                    content()
                }
            }
        }
    }

    // ── 1. Behavioral Verification: Rust Hydration + Clear + ZERO SharedPreferences ─

    @Test
    fun homeScreenHydratesFromRustAndNeverWritesBayaanHomeRecentsSharedPreferences() {
        withHomeSnapshotHarness("behavior_zero_prefs") { context, session, engine, i18n, fontProvider ->
            val prefsFile = context.applicationInfo?.dataDir
                ?.let { File(it, "shared_prefs/bayaan_home_recents.xml") }
            if (prefsFile?.exists() == true) prefsFile.delete()

            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithTag("home_browse_all_hero").assertIsDisplayed()
            composeRule.onNodeWithTag("home_random_recitation_hero").assertIsDisplayed()
            composeRule.onNodeWithTag("home_shelf_continue-listening").assertIsDisplayed()

            composeRule.onNodeWithText("Clear").performClick()
            composeRule.waitForIdle()
            assertTrue(
                "Clearing recents from HomeScreen must empty Rust listening_history",
                engine.listListeningHistory(20u).isEmpty(),
            )

            assertFalse(
                "Legacy bayaan_home_recents.xml must NEVER be created",
                prefsFile?.exists() == true,
            )
            val legacyPrefs = context.getSharedPreferences("bayaan_home_recents", Context.MODE_PRIVATE)
            assertTrue(
                "Legacy bayaan_home_recents SharedPreferences must remain empty",
                legacyPrefs.all.isEmpty(),
            )
        }
    }

    // ── 2. Phone Light Snapshot ──────────────────────────────────────────────

    @Test
    fun homePhoneLightSnapshot() {
        withHomeSnapshotHarness("snap_home_phone_light") { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_browse_all_hero").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("home_phone_light.png"))
        }
    }

    // ── 3. Phone Dark Snapshot ───────────────────────────────────────────────

    @Test
    fun homePhoneDarkSnapshot() {
        withHomeSnapshotHarness("snap_home_phone_dark") { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultDark
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_browse_all_hero").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("home_phone_dark.png"))
        }
    }

    // ── 4. Phone Arabic RTL Snapshot (`IBMPlexSansArabic`) ───────────────────

    @Test
    fun homePhoneArabicRtlSnapshot() {
        withHomeSnapshotHarness(
            testName = "snap_home_phone_rtl_ar",
            language = LanguageCode.AR,
        ) { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_browse_all_hero").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("home_phone_rtl_ar.png"))
        }
    }

    // ── 5. Tablet 2:1 Hero Row + Peek Shelves Snapshot ───────────────────────

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun homeTabletTwoToOneHeroSnapshot() {
        withHomeSnapshotHarness("snap_home_tablet_hero") { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val playerBridge = InMemoryPlayerBridge()

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = playerBridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_tablet_hero_row").assertIsDisplayed()
            // Verify A6-R3-V01: tablet HomeBrowseReciterCard keeps auto-height 11sp/9sp caption (< 46dp, NOT BrowseGrid's 52dp)
            val captionMatcher = SemanticsMatcher("home_reciter_card_caption_prefix") { node ->
                SemanticsProperties.TestTag in node.config &&
                    node.config[SemanticsProperties.TestTag].startsWith("home_reciter_card_caption_")
            }
            val firstCaptionBounds = composeRule
                .onAllNodes(captionMatcher, useUnmergedTree = true)
                .onFirst()
                .getUnclippedBoundsInRoot()
            val captionHeightDp = (firstCaptionBounds.bottom - firstCaptionBounds.top).value
            assertTrue(
                "Tablet HomeBrowseReciterCard caption must be auto-height (< 46dp, NOT BrowseGrid's 52dp); got ${captionHeightDp}dp",
                captionHeightDp in 28f..46f,
            )
            composeRule.onRoot().captureRoboImage(snapshotFilePath("home_tablet_2to1_hero_light.png"))
        }
    }

    // ── 6. HomeCardOptionsSheet Snapshot Inside Bottom-Sheet Chrome (`A6-V12`) ─

    @Test
    fun homeCardOptionsSheetLightSnapshot() {
        withHomeSnapshotHarness("snap_home_card_options") { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val input = FfiHomeCardOptionsInput(
                reciterId = "alafasy",
                reciterName = "Mishary Rashid Alafasy",
                surahId = 18u,
                surahName = "Al-Kahf",
                rewayatId = "hafs",
                userRecitationId = null,
                uploadResolved = false,
                uploadReciterId = null,
                uploadSurahId = null,
                isFavoriteReciter = true,
                isLoved = false,
                variant = FfiHomeCardVariant.RECENT,
            )
            val plan = engine.resolveHomeCardOptions(input)
            val request = HomeCardOptionsRequest(
                input = input,
                reciter = null,
                historyEntry = null,
                displayReciterName = "Mishary Rashid Alafasy",
                displaySurahName = "Al-Kahf",
            )

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeBottomSheetSnapshotFrame {
                        HomeCardOptionsSheetContent(
                            plan = plan,
                            request = request,
                            onAction = {},
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_card_options_sheet").assertIsDisplayed()
            composeRule.onRoot().captureRoboImage(snapshotFilePath("home_card_options_sheet_light.png"))
        }
    }

    // ── 7. Compose Interaction: Hero CTAs (`R1-MAJOR-5`) ─────────────────────

    @Test
    fun homeHeroBrowseAllAndRandomRecitationDispatchExpectedActions() {
        withHomeSnapshotHarness("ui_hero_ctas") { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val bridge = CapturingHomePlayerBridge()
            var browseAllOpened = false

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        onOpenBrowseAll = { browseAllOpened = true },
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            composeRule.onNodeWithTag("home_browse_all_hero").performClick()
            composeRule.waitForIdle()
            assertTrue("Clicking BrowseAllHero must invoke onOpenBrowseAll", browseAllOpened)

            composeRule.onNodeWithTag("home_random_recitation_hero").performClick()
            composeRule.waitForIdle()
            val loadQueue = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().lastOrNull()
            assertNotNull("RandomRecitationHero must dispatch AudioCommand.LoadQueue", loadQueue)
            assertEquals(AudioSourceKind.MAIN, loadQueue!!.source)
            assertEquals(15, loadQueue.tracks.size)
            assertTrue(loadQueue.autoPlay)
        }
    }

    // ── 8. Compose Interaction: Recent Full Rewayah Queue, Live Progress & Channel Guard (`R1-MAJOR-4`) ─

    @Test
    fun homeRecentCardResumesFullRewayahQueueReflectsLiveProgressAndGuardsChannel() {
        withHomeSnapshotHarness("ui_recent_resume") { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val hist = engine.listListeningHistory(20u).first { it.id == "snap-hist-1" }
            val bridge = CapturingHomePlayerBridge()

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            // 1. Tapping playbackZone resumes reciter's full rewayah surah queue rotated at Surah 18 + SeekTo(480s)
            composeRule.onNodeWithTag("home_recent_playback_zone_snap-hist-1").performClick()
            composeRule.waitForIdle()

            val loadCmd = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().lastOrNull()
            assertNotNull("Tapping recent card must dispatch LoadQueue", loadCmd)
            assertEquals(AudioSourceKind.MAIN, loadCmd!!.source)
            assertTrue("Expected full rewayah queue (> 1 track), got ${loadCmd.tracks.size}", loadCmd.tracks.size > 1)
            assertEquals("Rotated queue must start at entry surah 18", 18, loadCmd.tracks.first().surah)
            assertTrue(
                "Resume must seek to saved 480_000ms position",
                bridge.commands.any { it is AudioCommand.SeekTo && it.positionMs == 480_000L },
            )

            // 2. Live MAIN playback position updates displayed remaining time (`1m` instead of stale `18m`)
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.MAIN,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "main:${hist.reciterId}:${hist.rewayatId.orEmpty()}:18",
                        source = AudioSourceKind.MAIN,
                        title = "Al-Kahf",
                        subtitle = "Hafs",
                        artist = hist.reciterId,
                        url = "https://cdn.thebayaan.com/018.mp3",
                        surah = 18,
                        reciterId = hist.reciterId,
                        rewayahId = hist.rewayatId,
                    ),
                    positionMs = 1_500_000L,
                    durationMs = 1_560_000L,
                ),
            )
            composeRule.waitForIdle()
            composeRule.onNodeWithText("1m").assertIsDisplayed()

            // 3. MUSHAF channel with same reciter & surah must NOT hijack the MAIN Continue Listening card!
            bridge.commands.clear()
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.MUSHAF,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "mushaf:${hist.reciterId}:18",
                        source = AudioSourceKind.MUSHAF,
                        title = "Al-Kahf",
                        subtitle = "Hafs",
                        artist = hist.reciterId,
                        url = "https://cdn.thebayaan.com/018.mp3",
                        surah = 18,
                        reciterId = hist.reciterId,
                        rewayahId = hist.rewayatId,
                    ),
                    positionMs = 10_000L,
                    durationMs = 1_560_000L,
                ),
            )
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_recent_playback_zone_snap-hist-1").performClick()
            composeRule.waitForIdle()
            assertTrue(
                "Tapping recent card while MUSHAF plays must load MAIN queue, not toggle MUSHAF",
                bridge.commands.any { it is AudioCommand.LoadQueue && it.source == AudioSourceKind.MAIN },
            )
        }
    }

    // ── 9. Compose Interaction: Long-Press Options Sheet Mutates Rust UserDb (`R1-MAJOR-5`) ─

    @Test
    fun homeLongPressOptionsSheetMutatesLovePlaylistAndRemoveInUserDb() {
        withHomeSnapshotHarness("ui_card_options_mutations") { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val hist = engine.listListeningHistory(20u).first { it.id == "snap-hist-1" }
            val bridge = CapturingHomePlayerBridge()

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            // 1. Long-press recent card -> Love -> persisted in Rust UserDb
            composeRule.onNodeWithTag("home_recent_card_snap-hist-1").performTouchInput { longClick() }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_card_options_sheet").assertIsDisplayed()
            composeRule.onNodeWithTag("home_card_action_love").performClick()
            composeRule.waitForIdle()
            assertTrue(
                "Love action must persist in Rust UserDb",
                engine.isLovedRecitation(18u, hist.reciterId, hist.rewayatId, null),
            )

            // @ai-start
            // 2. Long-press -> Add to collection -> Create playlist -> track added, sheet closed
            composeRule.onNodeWithTag("home_recent_card_snap-hist-1").performTouchInput { longClick() }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_card_action_collection").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_create_playlist_input").performTextInput("Evening Reflections")
            composeRule.onNodeWithTag("home_create_playlist_button").performClick()
            composeRule.waitForIdle()

            val createdPlaylist = engine.listPlaylists().firstOrNull { it.name == "Evening Reflections" }
            assertNotNull("Creating playlist in Add-to-Collection sheet must persist in Rust UserDb", createdPlaylist)
            assertEquals(1, engine.listPlaylistTracks(createdPlaylist!!.id).size)
            composeRule.onNodeWithTag("home_create_playlist_input").assertDoesNotExist()
            // @ai-end

            // 3. Long-press -> Remove from recents -> deleted from Rust UserDb
            composeRule.onNodeWithTag("home_recent_card_snap-hist-1").performTouchInput { longClick() }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_card_action_remove").performClick()
            composeRule.waitForIdle()
            assertTrue(
                "Remove action must delete snap-hist-1 from Rust listening_history",
                engine.listListeningHistory(20u).none { it.id == "snap-hist-1" },
            )
        }
    }

    // ── 10. Compose Interaction: Cold-Start Adhkar Session, Arabic Title, Stripped ID & Quran Isolation (`R1-BLOCKER-1` + `R1-MAJOR-1`) ─

    @Test
    fun homeAdhkarSessionColdLaunchRestoresLocalizedTitleStrippedIdAndIsolatesQuran() {
        withHomeSnapshotHarness("ui_home_adhkar_session_ar", language = LanguageCode.AR) { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val adhkarBackend = RustAdhkarBackend(session.nativeEngine.engine)
            val morningQueue = adhkarBackend.buildPlayAllQueueForSuperCategory("morning-adhkar")
            val firstItem = morningQueue.items.first()
            val nowMs = System.currentTimeMillis()
            val persistedJson = """
                {
                  "listId": "morning-adhkar",
                  "listTitle": "Morning Adhkar",
                  "index": 0,
                  "mode": "all",
                  "loopSingle": false,
                  "status": "paused",
                  "positionSec": 0.0,
                  "lastActiveAtMs": $nowMs,
                  "items": [
                    {
                      "index": 0,
                      "dhikrId": "${firstItem.dhikrId}",
                      "categoryId": "${firstItem.categoryId}",
                      "audioFile": "${firstItem.audioFile ?: ""}",
                      "playable": true,
                      "repeatCount": ${firstItem.repeatCount},
                      "preview": "Ayat al-Kursi"
                    }
                  ]
                }
            """.trimIndent()
            engine.setPreference(ADHKAR_SESSION_PREF_KEY, persistedJson, nowMs)

            // Simulate active Quran MAIN playback simultaneously on cold launch
            val bridge = CapturingHomePlayerBridge(
                initialState = PlayerUiState(
                    activeSource = AudioSourceKind.MAIN,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "main:alafasy:hafs:1",
                        source = AudioSourceKind.MAIN,
                        title = "Al-Fatihah",
                        subtitle = "Hafs",
                        artist = "Alafasy",
                        url = "https://cdn.thebayaan.com/001.mp3",
                        surah = 1,
                        reciterId = "alafasy",
                        rewayahId = "hafs",
                    ),
                ),
            )
            var openedSession: Pair<String, String?>? = null

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    HomeScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onOpenMushafPage = {},
                        onOpenVerse = {},
                        onOpenAdhkar = {},
                        onOpenSurahs = {},
                        onOpenAdhkarSession = { listId, dhikrId -> openedSession = listId to dhikrId },
                        homeEngine = engine,
                        clock = { fixedFridayMorning },
                        sessionSeedOverride = fixedSeed,
                        animateHeroMosaic = false,
                        ioDispatcher = Dispatchers.Unconfined,
                    )
                }
            }
            composeRule.waitForIdle()

            // 1. Cold launch must restore `adhkar-session-v1` onto Home with localized Arabic title (NOT English "Morning Adhkar"!)
            composeRule.onNodeWithTag("home_adhkar_session_card").assertIsDisplayed()
            val expectedArabicTitle = adhkarBackend.listSuperCategories()
                .first { it.id == "morning-adhkar" }
                .arabicTitle
            composeRule.onNodeWithText(expectedArabicTitle).assertIsDisplayed()

            // 2. Tapping card opens (morning-adhkar, firstItem.dhikrId) with ZERO `adhkar:` prefix!
            composeRule.onNodeWithTag("home_adhkar_session_card").performClick()
            composeRule.waitForIdle()
            assertEquals("morning-adhkar" to firstItem.dhikrId, openedSession)
            assertFalse(openedSession?.second?.startsWith("adhkar:") == true)

            // 3. Tapping playback zone dispatches StartAdhkarSession (NEVER TogglePlayPause on active Quran!)
            bridge.commands.clear()
            composeRule.onNodeWithTag("home_adhkar_session_toggle").performClick()
            composeRule.waitForIdle()
            assertTrue(
                "Tapping Adhkar card toggle must start Adhkar session via coordinator",
                bridge.commands.any { it is AudioCommand.StartAdhkarSession },
            )
            assertFalse(
                "Tapping Adhkar card toggle must NOT send TogglePlayPause to Quran",
                bridge.commands.any { it is AudioCommand.TogglePlayPause },
            )

            // 4. Long-press -> Stop adhkar removes `adhkar-session-v1` WITHOUT stopping active Quran MAIN!
            bridge.commands.clear()
            composeRule.onNodeWithTag("home_adhkar_session_card").performTouchInput { longClick() }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("home_adhkar_stop_session").performClick()
            composeRule.waitForIdle()
            assertNull(
                "Stop adhkar must delete adhkar-session-v1 from UserDb",
                engine.getPreference(ADHKAR_SESSION_PREF_KEY),
            )
            assertFalse(
                "Stop adhkar while Quran MAIN is active must NEVER dispatch AudioCommand.Stop",
                bridge.commands.any { it is AudioCommand.Stop },
            )
        }
    }

    // ── 11. Arabic RTL Rewayat Card Localization (`R1-MAJOR-1`) ──────────────

    @Test
    fun homeRewayatCardLocalizesTeacherAndDisplayNameInArabicRtl() {
        withHomeSnapshotHarness("ui_rewayat_ar", language = LanguageCode.AR) { _, session, engine, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val feed = engine.buildRichHomeFeed(
                time = localTimeContextOf(fixedFridayMorning),
                options = FfiHomeFeedOptions(
                    sessionSeed = fixedSeed,
                    recitersViewOpenCount = 0u,
                    timestampsRegistryLoaded = true,
                    activeAdhkarSession = null,
                    isAudioPlaying = false,
                    rowConfig = null,
                    lastCompletedRecitation = null,
                    customPinnedItems = emptyList(),
                    recentLimit = 20u,
                ),
            )
            val warsh = feed.shelves
                .first { it.kind == FfiHomeShelfKind.REWAYAT }
                .rewayat
                .first { it.slug == "warsh" }

            composeRule.setContent {
                HomeSnapshotShell(session, i18n, fontProvider, theme, language = LanguageCode.AR) {
                    HomeRewayatCard(
                        rewayah = warsh,
                        tabletLayout = null,
                        onPress = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("نافع").assertIsDisplayed()
            composeRule.onNodeWithText("ورش").assertIsDisplayed()
        }
    }
}
