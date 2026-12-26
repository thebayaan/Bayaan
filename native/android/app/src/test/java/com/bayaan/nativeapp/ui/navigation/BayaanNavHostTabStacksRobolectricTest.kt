// @ai-generated
package com.bayaan.nativeapp.ui.navigation

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.navigation.NavHostController
import androidx.navigation.compose.rememberNavController
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiDeepLinkThemeHint
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.player.MiniPlayerBar
import com.bayaan.nativeapp.ui.player.LocalPlayerShell
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import kotlinx.coroutines.Dispatchers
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
import org.robolectric.shadows.ShadowDialog

/** Tab stacks, player links and state restoration of [BayaanNavHost]. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanNavHostTabStacksRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    private lateinit var nav: NavHostController
    private lateinit var navScope: BayaanDestinationScope
    private lateinit var repo: RustBayaanRepository
    private var pendingLink by mutableStateOf<DeepLinkTarget?>(null)
    private var bridge by mutableStateOf<PlayerBridge>(InMemoryPlayerBridge())
    private lateinit var miniPlayerActions: PlayerActions
    private val collectionShown = mutableListOf<CollectionDestination>()
    private var collectionMounts = 0
    private var reportCollectionDestination = false
    private val mushafShown = mutableListOf<BayaanRoutes.MushafArgs>()
    private var fullPlayerSlot: (@Composable (PlayerUiState, PlayerActions, () -> Unit) -> Unit)? = null

    private val track = AudioTrack(
        id = "surah:alafasy:hafs:18",
        source = AudioSourceKind.MAIN,
        title = "Al-Kahf",
        subtitle = "Hafs",
        artist = "Mishary Alafasy",
        url = "https://example.com/018.mp3",
        durationMs = 180_000L,
        surah = 18,
        ayah = 1,
    )

    private fun loadedBridge(autoPlay: Boolean = false) = InMemoryPlayerBridge().also { load(it, autoPlay) }

    private fun load(target: PlayerBridge, autoPlay: Boolean) = target.dispatch(
        AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track), startIndex = 0, autoPlay = autoPlay),
    )

    private val slots = BayaanScreenSlots(
        home = { scope ->
            navScope = scope
            Tagged("screen_home")
        },
        surahs = { Tagged("screen_surahs") },
        search = {
            var typed by rememberSaveable { mutableIntStateOf(0) }
            Tagged("screen_search")
            Text("search_typed:$typed", modifier = Modifier.testTag("search_state").clickable { typed += 1 })
        },
        collection = { scope ->
            key(scope.collectionNavNonce) {
                remember { ++collectionMounts }
                collectionShown.add(scope.collectionDestination)
                val observer = LocalCollectionDestinationObserver.current
                LaunchedEffect(observer) {
                    if (reportCollectionDestination) observer?.invoke(scope.collectionDestination)
                }
                Tagged("screen_collection")
            }
        },
        settingsPage = { _, route -> Text("settings_page:$route") },
        settings = {
            var depth by remember { mutableIntStateOf(0) }
            Text(
                "settings_depth:$depth",
                modifier = Modifier.testTag("screen_settings").clickable { depth += 1 },
            )
        },
        mushaf = { _, args ->
            mushafShown.add(args)
            Tagged("screen_mushaf")
        },
        adhkar = { _, _ -> Tagged("screen_adhkar") },
        reciterDetail = { _, args -> Text("reciter:${args.reciterId}") },
        uploads = { _, _ -> Tagged("screen_uploads") },
    )

    @Composable
    private fun Tagged(name: String) = Text(name, modifier = Modifier.testTag(name))

    private fun withHost(
        restoration: StateRestorationTester? = null,
        coldRestore: Boolean = false,
        block: () -> Unit,
    ) {
        val dir = tempFolder.newFolder()
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir).use { engine ->
            repo = RustBayaanRepository(nativeEngine = engine, ioDispatcher = Dispatchers.Unconfined)
            show(engine, ReadingThemeCatalog.fromFfi(engine.getReadingThemes()), restoration, coldRestore)
            block()
            repo.close()
        }
    }

    private fun show(
        engine: UniFfiBayaanNativeEngine,
        catalog: ReadingThemeCatalog,
        restoration: StateRestorationTester? = null,
        coldRestore: Boolean = false,
    ) {
        val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { engine.engine }, LanguageCode.EN)
        val content: @Composable () -> Unit = {
            val controller = rememberNavController()
            nav = controller
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                    BayaanNavHost(
                        repository = repo,
                        playerBridge = bridge,
                        onLanguageChanged = {},
                        navController = controller,
                        pendingDeepLink = pendingLink,
                        onDeepLinkConsumed = { pendingLink = null },
                        screens = slots,
                        miniPlayerSlot = { state, actions, slotModifier ->
                            miniPlayerActions = actions
                            MiniPlayerBar(state = state, actions = actions, modifier = slotModifier)
                        },
                        enableColdMushafRestore = coldRestore,
                        fullPlayerSlot = fullPlayerSlot,
                    )
                }
            }
        }
        if (restoration != null) restoration.setContent(content) else composeRule.setContent(content)
        composeRule.waitForIdle()
    }

    private fun ui(action: () -> Unit) {
        composeRule.runOnUiThread(action)
        composeRule.waitForIdle()
    }

    private fun open(link: DeepLinkTarget) = ui { pendingLink = link }

    private fun openReciter(id: String) = ui { nav.navigate(BayaanRoutes.reciterDetail(id)) }

    private fun press(tab: String) {
        composeRule.onNodeWithText(tab).performClick()
        composeRule.waitForIdle()
    }

    private fun back() = ui { composeRule.activity.onBackPressedDispatcher.onBackPressed() }

    private fun assertRoute(route: String) = assertEquals(route, nav.currentDestination?.route)

    private fun assertReciter(id: String) {
        assertRoute(BayaanRoutes.RECITER_DETAIL_PATTERN)
        composeRule.onNodeWithText("reciter:$id").assertIsDisplayed()
    }

    private fun assertPlayerOpen(open: Boolean) {
        val node = composeRule.onNodeWithTag("bayaan_full_player_overlay")
        if (open) node.assertIsDisplayed() else node.assertDoesNotExist()
    }

    // ── Back and something else in one moment, as a slow phone hands them over ──────────────

    private fun systemBack() = composeRule.activity.onBackPressedDispatcher.onBackPressed()

    @Test
    fun backTogetherWithTheArrowOfThePageDoesNotCrash() = withHost {
        openReciter("x")
        openReciter("y")
        openReciter("z")
        ui {
            systemBack()
            navScope.actions.back()
        }
        assertReciter("x")
        ui {
            systemBack()
            navScope.actions.back()
        }
        assertRoute(BayaanRoutes.HOME)
        composeRule.onNodeWithTag("screen_home").assertIsDisplayed()
    }

    @Test
    fun backTogetherWithATabShowsTheTab() = withHost {
        openReciter("x")
        ui {
            systemBack()
            navScope.actions.selectTab(BayaanRoutes.SEARCH)
        }
        assertRoute(BayaanRoutes.SEARCH)
        composeRule.onNodeWithTag("screen_search").assertIsDisplayed()
        back()
        assertRoute(BayaanRoutes.HOME)
    }

    @Test
    fun theArrowPressedTwiceLeavesHomeOnShow() = withHost {
        openReciter("x")
        ui {
            navScope.actions.back()
            navScope.actions.back()
        }
        assertRoute(BayaanRoutes.HOME)
        composeRule.onNodeWithTag("screen_home").assertIsDisplayed()
    }

    // ── Tab stacks ──────────────────────────────────────────────────────────────────────────

    @Test
    @Config(qualifiers = TABLET)
    fun pressingTheTabOnShowReturnsToItsFirstScreen() = withHost {
        press("Search")
        openReciter("x")
        press("Search")
        assertRoute(BayaanRoutes.SEARCH)
        back()
        assertRoute(BayaanRoutes.HOME)
    }

    @Test
    @Config(qualifiers = TABLET_RAIL)
    fun anotherTabKeepsThePagesThatWereOpen() = withHost {
        press("Search")
        openReciter("x")
        press("Collection")
        assertRoute(BayaanRoutes.COLLECTION)
        press("Search")
        assertReciter("x")
    }

    @Test
    @Config(qualifiers = TABLET)
    fun homeKeepsItsPagesAndNeverTakesOverAnotherTabsStack() = withHost {
        openReciter("x")
        press("Search")
        openReciter("y")
        press("Home")
        assertReciter("x")
        press("Home")
        assertRoute(BayaanRoutes.HOME)
        press("Search")
        assertReciter("y")
        press("Home")
        assertRoute(BayaanRoutes.HOME)

        // A second round must not bring back the first reciter.
        openReciter("z")
        press("Search")
        press("Home")
        assertReciter("z")
    }

    @Test
    @Config(qualifiers = TABLET)
    fun homeKeepsSeveralPagesAndBackLeavesThemOneByOne() = withHost {
        ui { nav.navigate(BayaanRoutes.uploads()) }
        openReciter("x")
        press("Search")
        press("Home")
        assertReciter("x")
        press("Search")
        press("Home")
        assertReciter("x")
        back()
        assertRoute(BayaanRoutes.UPLOADS_PATTERN)
        back()
        assertRoute(BayaanRoutes.HOME)
    }

    @Test
    @Config(qualifiers = TABLET)
    fun homeLeavesAdhkarAndStaysAtItsRootWhenNothingWasOpen() = withHost {
        ui { nav.navigate(BayaanRoutes.adhkar()) }
        press("Search")
        press("Home")
        assertRoute(BayaanRoutes.HOME)
        press("Search")
        press("Home")
        assertRoute(BayaanRoutes.HOME)

        // Also when Adhkar was opened from another page over Home.
        openReciter("x")
        ui { nav.navigate(BayaanRoutes.adhkar()) }
        press("Search")
        press("Home")
        assertRoute(BayaanRoutes.HOME)
    }

    @Test
    @Config(qualifiers = TABLET)
    fun aLinkToHomeShowsHomeItselfAndKeepsTheOtherTabsPages() = withHost {
        openReciter("x")
        press("Search")
        openReciter("y")
        open(DeepLinkTarget.Tab(BayaanRoutes.HOME))
        assertRoute(BayaanRoutes.HOME)
        press("Search")
        assertReciter("y")
    }

    @Test
    @Config(qualifiers = TABLET_RAIL)
    fun collectionLinkIsNotHiddenByAnOldPage() = withHost {
        press("Collection")
        ui { nav.navigate(BayaanRoutes.uploads()) }
        press("Home")
        open(DeepLinkTarget.CollectionSection("bookmarks"))
        assertRoute(BayaanRoutes.COLLECTION)
        assertEquals(CollectionDestination.Bookmarks, collectionShown.last())
    }

    @Test
    fun collectionLinkClosesAPageOverCollectionOnAPhone() = withHost {
        press("Collection")
        openReciter("x")
        open(DeepLinkTarget.CollectionSection("downloads"))
        assertRoute(BayaanRoutes.COLLECTION)
        assertEquals(CollectionDestination.Downloads, collectionShown.last())
    }

    @Test
    @Config(qualifiers = TABLET)
    fun playerLinkWithoutATrackForgetsThePagesOverHome() = withHost {
        openReciter("x")
        open(DeepLinkTarget.OpenPlayer)
        assertRoute(BayaanRoutes.HOME)
        press("Search")
        press("Home")
        assertRoute(BayaanRoutes.HOME)

        openReciter("x")
        press("Search")
        open(DeepLinkTarget.OpenPlayer)
        assertRoute(BayaanRoutes.HOME)
        press("Search")
        press("Home")
        assertRoute(BayaanRoutes.HOME)
    }

    @Test
    @Config(qualifiers = TABLET)
    fun theMushafIsNotKeptInATabsStack() = withHost {
        press("Search")
        open(DeepLinkTarget.MushafPage(12))
        open(DeepLinkTarget.Tab(BayaanRoutes.SETTINGS))
        assertRoute(BayaanRoutes.SETTINGS)
        press("Search")
        assertRoute(BayaanRoutes.SEARCH)
    }

    @Test
    @Config(qualifiers = TABLET)
    fun pagesOverHomeSurviveAStateRestore() {
        val restoration = StateRestorationTester(composeRule)
        withHost(restoration) {
            openReciter("x")
            press("Search")
            restoration.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()
            assertRoute(BayaanRoutes.SEARCH)
            press("Home")
            assertReciter("x")
        }
    }

    // ── Sub-screens inside Collection and Settings ──────────────────────────────────────────

    @Test
    fun pressingCollectionAgainReturnsToTheHubOnAPhone() = withHost {
        open(DeepLinkTarget.CollectionSection("downloads"))
        assertEquals(CollectionDestination.Downloads, collectionShown.last())
        press("Collection")
        assertEquals(CollectionDestination.Hub, collectionShown.last())
    }

    @Test
    fun pressingCollectionAtItsHubDoesNotReloadIt() {
        reportCollectionDestination = true
        withHost {
            press("Collection")
            val mounts = collectionMounts
            press("Collection")
            assertEquals(mounts, collectionMounts)
        }
    }

    @Test
    fun pressingSettingsAgainReturnsToItsFirstScreenOnAPhone() = withHost { checkSettingsPress() }

    @Test
    @Config(qualifiers = TABLET_RAIL)
    fun pressingSettingsAgainReturnsToItsFirstScreenInTheSidebar() = withHost {
        checkSettingsPress()
        open(DeepLinkTarget.CollectionSection("downloads"))
        press("Collection")
        assertEquals(CollectionDestination.Hub, collectionShown.last())
    }

    private fun checkSettingsPress() {
        press("Settings")
        composeRule.onNodeWithTag("screen_settings").performClick().assertTextEquals("settings_depth:1")
        press("Settings")
        composeRule.onNodeWithTag("screen_settings").assertTextEquals("settings_depth:0")
    }

    @Test
    fun aPlaylistOpenedFromHomeDoesNotStayInTheCollectionTab() = withHost {
        ui { navScope.actions.openCollectionDestination(CollectionDestination.PlaylistDetail("p1")) }
        assertEquals(CollectionDestination.PlaylistDetail("p1"), collectionShown.last())
        press("Home")
        press("Collection")
        assertRoute(BayaanRoutes.COLLECTION)
        assertEquals(CollectionDestination.Hub, collectionShown.last())
    }

    // @ai-start
    @Test
    fun aPlaylistPushedFromHomeGoesBackToHome() = withHost {
        ui { navScope.actions.openPlaylist("p1") }
        assertRoute(BayaanRoutes.PLAYLIST_PATTERN)
        assertEquals(CollectionDestination.PlaylistDetail("p1"), collectionShown.last())
        back()
        assertRoute(BayaanRoutes.HOME)
    }

    @Test
    fun aLinksRewayahGoesToTheReader() = withHost {
        open(DeepLinkTarget.QuranVerse(VerseKey(2, 255), rewayah = RewayahId.WARSH))
        assertEquals(RewayahId.WARSH, mushafShown.last().rewayah)
        open(DeepLinkTarget.MushafPage(page = 5, rewayah = RewayahId.QALUN))
        assertEquals(RewayahId.QALUN, mushafShown.last().rewayah)
    }

    @Test
    fun aSurahLinksSurahGoesToTheReader() = withHost {
        // Page 604 starts with Al-Ikhlas and ends with An-Nas.
        open(DeepLinkTarget.MushafPage(page = 604, rewayah = RewayahId.WARSH, surah = 112))
        assertEquals(112, mushafShown.last().openedSurah)
        assertEquals(RewayahId.WARSH, mushafShown.last().rewayah)
        assertNull(mushafShown.last().highlightedVerse)
    }
    // @ai-end

    // @ai-start
    @Test
    fun adhkarAndReciterLinksOpenInTheHomeTab() = withHost {
        press("Settings")
        open(DeepLinkTarget.Adhkar(categoryId = "morning-adhkar"))
        assertRoute(BayaanRoutes.ADHKAR_PATTERN)
        back()
        assertRoute(BayaanRoutes.HOME)

        press("Settings")
        open(DeepLinkTarget.Reciter("x"))
        assertReciter("x")
        press("Settings")
        assertRoute(BayaanRoutes.SETTINGS)
    }

    @Test
    fun aLinkToATabShowsItsFirstScreen() = withHost {
        press("Search")
        openReciter("x")
        press("Home")
        open(DeepLinkTarget.Tab(BayaanRoutes.SEARCH))
        assertRoute(BayaanRoutes.SEARCH)
    }
    // @ai-end

    // @ai-start
    @Test
    fun backFromATabsFirstPageGoesHomeAndKeepsWhatWasOnIt() = withHost {
        press("Search")
        composeRule.onNodeWithTag("search_state").performClick()
        back()
        assertRoute(BayaanRoutes.HOME)
        press("Search")
        composeRule.onNodeWithText("search_typed:1").assertExists()
    }
    // @ai-end

    // ── Player ──────────────────────────────────────────────────────────────────────────────

    @Test
    fun playerLinkOpensThePlayerOnceThePreviousSessionIsBack() = withHost {
        open(DeepLinkTarget.OpenPlayer)
        assertRoute(BayaanRoutes.HOME)
        assertNull(pendingLink)
        assertPlayerOpen(false)
        ui { load(bridge, autoPlay = false) }
        assertPlayerOpen(true)
    }

    @Test
    fun playerLinkDoesNotOpenThePlayerForATrackTheUserStarted() = withHost {
        open(DeepLinkTarget.OpenPlayer)
        ui { load(bridge, autoPlay = true) }
        assertPlayerOpen(false)
    }

    @Test
    fun playerLinkStopsWaitingOnceTheUserLeavesHome() = withHost {
        open(DeepLinkTarget.OpenPlayer)
        press("Search")
        press("Home")
        ui { load(bridge, autoPlay = false) }
        assertPlayerOpen(false)
    }

    @Test
    fun anEmptyPlayerDoesNotCoverTheAppAfterARestore() {
        val restoration = StateRestorationTester(composeRule)
        bridge = loadedBridge()
        withHost(restoration) {
            open(DeepLinkTarget.OpenPlayer)
            assertPlayerOpen(true)
            bridge = InMemoryPlayerBridge()
            restoration.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()
            assertPlayerOpen(false)
            composeRule.onNodeWithTag("screen_home").assertIsDisplayed()
            ui { load(bridge, autoPlay = false) }
            assertPlayerOpen(false)
        }
    }

    @Test
    fun openingThePlayerWithoutATrackDoesNotOpenItForTheNextTrack() = withHost {
        // The mini-player is on show, but there is no track for the full player.
        ui { bridge.dispatch(AudioCommand.PlayMushafFromVerse(VerseKey(2, 255))) }
        assertNull(bridge.uiState.value.currentTrack)
        ui { miniPlayerActions.onOpenFullPlayer() }
        assertPlayerOpen(false)
        ui { load(bridge, autoPlay = true) }
        assertPlayerOpen(false)
    }

    @Test
    fun displayOptionsOpensTheReadingSettingsOverThePlayer() = checkReadingSettings()

    @Test
    @Config(qualifiers = TABLET)
    fun displayOptionsOpensTheReadingSettingsOverThePlayerOnATablet() = checkReadingSettings()

    private fun checkReadingSettings() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder(),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            repo = session.repository
            bridge = loadedBridge()
            show(session.nativeEngine, repo.getReadingThemeCatalog())
            open(DeepLinkTarget.OpenPlayer)

            composeRule.onNodeWithContentDescription("Display options").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag(SHEET).assertIsDisplayed()
            composeRule.onNodeWithTag("bayaan_full_player_overlay").assertExists()
            assertRoute(BayaanRoutes.HOME)

            composeRule.onNodeWithTag("mushaf_settings_reading_theme_row").performScrollTo().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("reading_theme_subscreen").assertIsDisplayed()

            val dialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull(dialog)
            ui { dialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.onNodeWithTag(SHEET).assertIsDisplayed()
            ui { dialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.onNodeWithTag(SHEET).assertDoesNotExist()
            assertPlayerOpen(true)
        }
    }

    // @ai-start
    @Test
    fun thePlayerOpensItsSurahInTheMushafWithoutLightingAVerse() {
        fullPlayerSlot = { _, _, _ ->
            val shell = LocalPlayerShell.current
            Text("open_in_mushaf", Modifier.clickable { shell.openSurahInMushaf?.invoke(18) })
        }
        bridge = loadedBridge()
        withHost {
            ui { miniPlayerActions.onOpenFullPlayer() }
            composeRule.onNodeWithText("open_in_mushaf").performClick()
            composeRule.waitForIdle()

            composeRule.onNodeWithText("open_in_mushaf").assertDoesNotExist()
            assertRoute(BayaanRoutes.MUSHAF_PATTERN)
            assertEquals(18, mushafShown.last().openedSurah)
            assertNull(mushafShown.last().highlightedVerse)
        }
    }
    // @ai-end

    // @ai-start
    @Test
    fun aSearchHitOpensThePageOfItsVerse() {
        withHost {
            ui { navScope.actions.openQuranHit(VerseKey(2, 45), listOf(2)) }
            composeRule.waitUntil(10_000) { mushafShown.isNotEmpty() }
            assertEquals(7, mushafShown.last().page)
            assertEquals(VerseKey(2, 45), mushafShown.last().highlightedVerse)
        }
    }

    @Test
    fun theFullPlayerComesBackAsItWasLeft() {
        bridge = loadedBridge()
        fun queueShown() = composeRule.onAllNodesWithTag("player_queue_row_0").fetchSemanticsNodes().isNotEmpty()
        withHost {
            ui { miniPlayerActions.onOpenQueue() }
            assertTrue(queueShown())
            composeRule.onNodeWithContentDescription("Close player").performClick()
            composeRule.waitForIdle()
            assertPlayerOpen(false)

            ui { miniPlayerActions.onOpenFullPlayer() }
            assertTrue(queueShown())
            back()
            back()
            assertPlayerOpen(false)

            ui { miniPlayerActions.onOpenFullPlayer() }
            assertFalse(queueShown())
        }
    }
    // @ai-end

    @Test
    fun theFullPlayerCanOpenAReciterAndAnUploadAndClosesForIt() {
        fullPlayerSlot = { _, _, _ ->
            val navigation = LocalBayaanNavActions.current
            Column {
                Text("open_reciter", modifier = Modifier.clickable { navigation?.openReciter?.invoke("x") })
                Text(
                    "edit_upload",
                    modifier = Modifier.clickable { navigation?.openUploadsWithOrganize?.invoke("u1") },
                )
            }
        }
        bridge = loadedBridge()
        withHost {
            open(DeepLinkTarget.OpenPlayer)
            composeRule.onNodeWithText("open_reciter").performClick()
            composeRule.waitForIdle()
            assertPlayerOpen(false)
            assertReciter("x")

            open(DeepLinkTarget.OpenPlayer)
            composeRule.onNodeWithText("edit_upload").performClick()
            composeRule.waitForIdle()
            assertPlayerOpen(false)
            assertRoute(BayaanRoutes.UPLOADS_PATTERN)
        }
    }

    @Test
    @Config(qualifiers = TABLET)
    fun showingHomeForAdhkarKeepsTheOtherTabsPagesAndDropsHomes() = withHost {
        openReciter("x")
        press("Search")
        openReciter("y")
        val navigator = TabStackNavigator(nav, mutableStateOf(null), mutableStateOf(null))
        ui { navigator.showHomeRootKeepingTabs() }
        assertRoute(BayaanRoutes.HOME)
        press("Search")
        assertReciter("y")
        press("Home")
        assertRoute(BayaanRoutes.HOME)
    }

    // ── Chrome over pushed pages ────────────────────────────────────────────────────────────

    @Test
    fun aPushedPageKeepsTheTabBarWithItsTabMarked() = withHost {
        press("Surahs")
        openReciter("x")
        composeRule.onNodeWithTag("bayaan_bottom_tab_bar").assertIsDisplayed()
        composeRule.onNodeWithText("Surahs").assertIsSelected()
        press("Search")
        press("Surahs")
        assertReciter("x")
        press("Surahs")
        assertRoute(BayaanRoutes.SURAHS)
    }

    @Test
    fun adhkarAudioShowsNoQuranPlayer() {
        val clip = track.copy(id = "adhkar:1", source = AudioSourceKind.ADHKAR, title = "Dhikr clip")
        bridge = InMemoryPlayerBridge().also {
            it.dispatch(AudioCommand.LoadQueue(AudioSourceKind.ADHKAR, listOf(clip), startIndex = 0))
        }
        withHost {
            composeRule.onNodeWithText("Dhikr clip").assertDoesNotExist()
            ui { nav.navigate(BayaanRoutes.adhkar()) }
            composeRule.onNodeWithText("Dhikr clip").assertDoesNotExist()
            open(DeepLinkTarget.OpenPlayer)
            assertRoute(BayaanRoutes.HOME)
            assertPlayerOpen(false)
        }
    }

    @Test
    fun tapsOnTheFullPlayerDoNotReachTheBarsBehindIt() {
        fullPlayerSlot = { _, _, _ -> Box(Modifier.fillMaxSize()) }
        bridge = loadedBridge()
        withHost {
            val searchTab = composeRule.onNodeWithText("Search").fetchSemanticsNode().boundsInRoot.center
            open(DeepLinkTarget.OpenPlayer)
            composeRule.onNodeWithTag("bayaan_full_player_overlay").performTouchInput { click(searchTab) }
            composeRule.waitForIdle()
            assertRoute(BayaanRoutes.HOME)
            assertPlayerOpen(true)
        }
    }

    @Test
    fun theTranslationsPageIsPushedOverTheReaderAndBackReturnsToIt() = withHost {
        open(DeepLinkTarget.MushafPage(12))
        ui { navScope.actions.openSettingsPage("translations") }
        composeRule.onNodeWithText("settings_page:translations").assertIsDisplayed()
        composeRule.onNodeWithTag("bayaan_bottom_tab_bar").assertDoesNotExist()
        assertTrue(repo.observeAppSettings().value.lastScreenWasMushaf)
        back()
        composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
    }

    @Test
    @Config(qualifiers = TABLET)
    fun theSidebarOpensAdhkarOverHomeAndCollectionSections() = withHost {
        press("Search")
        composeRule.onNodeWithTag("sidebar_item_adhkar").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("screen_adhkar").assertIsDisplayed()
        composeRule.onNodeWithTag("sidebar_item_adhkar").assertIsSelected()
        back()
        assertRoute(BayaanRoutes.HOME)

        composeRule.onNodeWithTag("sidebar_item_downloads").performClick()
        composeRule.waitForIdle()
        assertRoute(BayaanRoutes.COLLECTION)
        assertEquals(CollectionDestination.Downloads, collectionShown.last())
    }

    // ── Links and the last screen ───────────────────────────────────────────────────────────

    @Test
    fun sharedVerseLinkKeepsTheAppearanceSetting() = withHost {
        fun themes() = repo.observeAppSettings().value.let { it.readingThemeId to it.darkReadingThemeId }
        val before = themes()
        open(DeepLinkTarget.QuranVerse(VerseKey(2, 255), themeHint = FfiDeepLinkThemeHint.LIGHT))
        composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
        open(DeepLinkTarget.MushafPage(page = 5, themeHint = FfiDeepLinkThemeHint.LIGHT))
        assertEquals(5, mushafShown.last().page)
        assertEquals(before, themes())
    }

    @Test
    fun aWordInANonHafsLinkIsPartOfTheAddress() = withHost {
        open(DeepLinkTarget.QuranVerse(VerseKey(1, 7), rewayah = RewayahId.WARSH, wordPosition = 5))
        assertEquals(VerseKey(1, 7), mushafShown.last().highlightedVerse)
        assertNull(mushafShown.last().wordPosition)
        open(DeepLinkTarget.QuranVerse(VerseKey(1, 7), rewayah = RewayahId.HAFS, wordPosition = 3))
        assertEquals(3, mushafShown.last().wordPosition)
    }

    // @ai-start
    @Test
    fun aLinkFromAnotherRewayahKeepsTheSavedOne() = withHost {
        open(DeepLinkTarget.QuranVerse(VerseKey(2, 255), rewayah = RewayahId.WARSH))
        assertEquals(VerseKey(2, 255), mushafShown.last().highlightedVerse)
        open(DeepLinkTarget.MushafPage(page = 5, rewayah = RewayahId.QALUN))
        assertEquals(5, mushafShown.last().page)
        assertEquals(RewayahId.HAFS, repo.observePreferences().value.rewayah)
    }
    // @ai-end

    @Test
    fun theLastScreenIsStillRecordedAfterARestore() {
        val restoration = StateRestorationTester(composeRule)
        withHost(restoration, coldRestore = true) {
            restoration.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()
            open(DeepLinkTarget.MushafPage(12))
            assertTrue(repo.observeAppSettings().value.lastScreenWasMushaf)
            back()
            assertFalse(repo.observeAppSettings().value.lastScreenWasMushaf)
        }
    }

    private companion object {
        const val TABLET = "w1280dp-h800dp-xhdpi"
        const val TABLET_RAIL = "w800dp-h1280dp-xhdpi"
        const val SHEET = "mushaf_settings_list"
    }
}
