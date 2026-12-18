package com.bayaan.nativeapp.shell

import android.app.Application
import android.os.Build
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.LayoutDirection
import androidx.navigation.NavHostController
import androidx.navigation.compose.rememberNavController
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.ffi.FfiReciterCollectionKind
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.navigation.BayaanBackStackLevel
import com.bayaan.nativeapp.ui.navigation.BayaanBackStackPolicy
import com.bayaan.nativeapp.ui.navigation.BayaanBackStackSnapshot
import com.bayaan.nativeapp.ui.navigation.BayaanNavHost
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.BayaanScreenSlots
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import com.bayaan.nativeapp.ui.navigation.DeepLinkWordStudyOverlay
import com.bayaan.nativeapp.ui.navigation.RootBackAction
import com.bayaan.nativeapp.ui.navigation.TopLevelTab
import com.bayaan.nativeapp.ui.study.VerseSheetScreen
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.verse.VerseActionsSheet
import com.bayaan.nativeapp.widget.WidgetEngineLocator
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.json.JSONArray
import org.json.JSONObject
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

/**
 * Comprehensive Robolectric + Compose + live-JNI test suite verifying the Android 5-tab native
 * shell, all A5–A10 navigation routes, Arabic RTL tab localization & direction mirroring,
 * tablet sidebar shell, warm single-Mushaf deep-link reuse, cold Mushaf restore preemption,
 * TalkBack role/selected/pane semantics, and the exact 6-level Android hardware-Back stack.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class BayaanShellNavigationAndBackStackRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private fun openFastEngine(name: String): UniFfiBayaanNativeEngine {
        val dir = tempFolder.newFolder(name)
        val db = File(dir, "user.db")
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = db.absolutePath,
            initialLanguage = FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        return UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir)
    }

    private fun testScreenSlots(
        capturedReciterArgs: MutableList<BayaanRoutes.ReciterDetailArgs> = mutableListOf(),
        capturedAdhkarArgs: MutableList<BayaanRoutes.AdhkarArgs> = mutableListOf(),
        capturedBrowseRecitersArgs: MutableList<BayaanRoutes.BrowseRecitersArgs> = mutableListOf(),
        capturedPlaylistIds: MutableList<String> = mutableListOf(),
        capturedUploadOrganizeIds: MutableList<String?> = mutableListOf(),
        capturedCollectionDestinations: MutableList<CollectionDestination> = mutableListOf(),
        capturedMushafArgs: MutableList<BayaanRoutes.MushafArgs> = mutableListOf(),
    ): BayaanScreenSlots = BayaanScreenSlots(
        home = { Text("screen_home", modifier = Modifier.testTag("screen_home")) },
        surahs = { Text("screen_surahs", modifier = Modifier.testTag("screen_surahs")) },
        search = { Text("screen_search", modifier = Modifier.testTag("screen_search")) },
        collection = { scope ->
            capturedCollectionDestinations.add(scope.collectionDestination)
            Text(
                text = "screen_collection:${scope.collectionDestination}",
                modifier = Modifier.testTag("screen_collection"),
            )
        },
        settings = { Text("screen_settings", modifier = Modifier.testTag("screen_settings")) },
        mushaf = { _, args ->
            capturedMushafArgs.add(args)
            Text("screen_mushaf:${args.page}", modifier = Modifier.testTag("screen_mushaf"))
        },
        adhkar = { _, args ->
            capturedAdhkarArgs.add(args)
            Text(
                "screen_adhkar:${args.categoryId}:${args.dhikrId}:${args.openSaved}",
                modifier = Modifier.testTag("screen_adhkar"),
            )
        },
        reciters = { Text("screen_reciters", modifier = Modifier.testTag("screen_reciters")) },
        browseReciters = { _, args ->
            capturedBrowseRecitersArgs.add(args)
            Text("screen_browse_reciters", modifier = Modifier.testTag("screen_browse_reciters"))
        },
        browseSurahs = { Text("screen_browse_surahs", modifier = Modifier.testTag("screen_browse_surahs")) },
        systemPlaylist = { _, playlistId ->
            capturedPlaylistIds.add(playlistId)
            Text("screen_system_playlist:$playlistId", modifier = Modifier.testTag("screen_system_playlist"))
        },
        reciterDetail = { _, args ->
            capturedReciterArgs.add(args)
            Text("screen_reciter_detail:${args.reciterId}", modifier = Modifier.testTag("screen_reciter_detail"))
        },
        uploads = { _, organizeId ->
            capturedUploadOrganizeIds.add(organizeId)
            Text("screen_uploads:${organizeId.orEmpty()}", modifier = Modifier.testTag("screen_uploads"))
        },
        shareCard = { _, args ->
            Text("screen_share:${args.verseKey.asKeyString()}", modifier = Modifier.testTag("screen_share"))
        },
    )

    @Test
    fun phoneShellRendersStrictlyFiveOriginDevelopTabsWithTalkBackAndArabicRtlSwitch() {
        assertEquals(
            listOf("home", "surahs", "search", "collection", "settings"),
            TopLevelTab.all.map { it.route },
        )
        assertFalse(TopLevelTab.all.any { it.route.contains("hifz", ignoreCase = true) })
        assertFalse(TopLevelTab.all.any { it.route.contains("khatmah", ignoreCase = true) })

        openFastEngine("shell_five_tabs").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val player = InMemoryPlayerBridge()
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var observedLayoutDirection: LayoutDirection? = null

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    observedLayoutDirection = LocalLayoutDirection.current
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanNavHost(
                            repository = repo,
                            playerBridge = player,
                            onLanguageChanged = {},
                            screens = testScreenSlots(),
                            enableColdMushafRestore = false,
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            assertEquals(LayoutDirection.Ltr, observedLayoutDirection)
            composeRule.onNodeWithTag("bayaan_bottom_tab_bar").assertIsDisplayed()
            composeRule.onNodeWithTag("bayaan_tablet_sidebar").assertDoesNotExist()
            composeRule.onNodeWithTag("screen_home").assertIsDisplayed()

            // Verify TalkBack Role.Tab + selected semantics on Home tab
            val tabRoleMatcher = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab)
            composeRule.onNodeWithText("Home").assert(tabRoleMatcher).assertIsSelected()
            composeRule.onNodeWithText("Surahs").assert(tabRoleMatcher).assertIsDisplayed()
            composeRule.onNodeWithText("Search").assert(tabRoleMatcher).assertIsDisplayed()
            composeRule.onNodeWithText("Collection").assert(tabRoleMatcher).assertIsDisplayed()
            composeRule.onNodeWithText("Settings").assert(tabRoleMatcher).assertIsDisplayed()
            composeRule.onNodeWithText("Hifz").assertDoesNotExist()
            composeRule.onNodeWithText("Khatmah").assertDoesNotExist()

            // Switch to Surahs & Settings via bottom tab bar
            composeRule.onNodeWithText("Surahs").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_surahs").assertIsDisplayed()
            composeRule.onNodeWithText("Surahs").assertIsSelected()

            composeRule.onNodeWithText("Settings").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_settings").assertIsDisplayed()
            composeRule.onNodeWithText("Settings").assertIsSelected()

            // Switch dynamically to Arabic via Rust bayaan-i18n -> RTL direction + localized 5 tab labels
            composeRule.runOnUiThread {
                i18n.setLanguage(LanguageCode.AR, syncSystemLocale = false)
            }
            composeRule.waitForIdle()
            assertEquals(LayoutDirection.Rtl, observedLayoutDirection)
            composeRule.onNodeWithText("الرئيسية").assertIsDisplayed()
            composeRule.onNodeWithText("السور").assertIsDisplayed()
            composeRule.onNodeWithText("بحث").assertIsDisplayed()
            composeRule.onNodeWithText("مكتبتي").assertIsDisplayed()
            composeRule.onNodeWithText("الإعدادات").assertIsDisplayed()

            repo.close()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun tabletShellRendersSidebarWithDockedPlayerAndHidesPhoneBottomBar() {
        openFastEngine("shell_tablet_sidebar").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val player = InMemoryPlayerBridge()
            player.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(
                        AudioTrack(
                            id = "t1",
                            source = AudioSourceKind.MAIN,
                            title = "Al-Fatihah",
                            subtitle = "Hafs",
                            artist = "Mishary Alafasy",
                            url = "https://example.com/001.mp3",
                            durationMs = 60_000L,
                            surah = 1,
                            ayah = 1,
                        ),
                    ),
                    startIndex = 0,
                    autoPlay = false,
                ),
            )
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var collapsed by mutableStateOf(false)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanNavHost(
                            repository = repo,
                            playerBridge = player,
                            onLanguageChanged = {},
                            sidebarCollapsed = collapsed,
                            onToggleSidebarCollapsed = { collapsed = !collapsed },
                            screens = testScreenSlots(),
                            enableColdMushafRestore = false,
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("bayaan_tablet_sidebar").assertIsDisplayed()
            composeRule.onNodeWithTag("bayaan_bottom_tab_bar").assertDoesNotExist()
            composeRule.onNodeWithText("Al-Fatihah").assertIsDisplayed()

            // Switch tab on tablet sidebar
            composeRule.onNodeWithText("Collection").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_collection").assertIsDisplayed()

            repo.close()
        }
    }

    @Test
    fun deepLinksWireReciterSeekAdhkarSavedCollectionSectionUploadsAndSingleMushafInstance() {
        openFastEngine("shell_deep_links").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val player = InMemoryPlayerBridge()
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())

            val reciterArgs = mutableListOf<BayaanRoutes.ReciterDetailArgs>()
            val adhkarArgs = mutableListOf<BayaanRoutes.AdhkarArgs>()
            val browseRecitersArgs = mutableListOf<BayaanRoutes.BrowseRecitersArgs>()
            val playlistIds = mutableListOf<String>()
            val uploadOrganizeIds = mutableListOf<String?>()
            val collectionDests = mutableListOf<CollectionDestination>()
            val mushafArgs = mutableListOf<BayaanRoutes.MushafArgs>()

            var pendingLink by mutableStateOf<DeepLinkTarget?>(null)
            lateinit var navRef: NavHostController

            composeRule.setContent {
                val controller = rememberNavController()
                navRef = controller
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanNavHost(
                            repository = repo,
                            playerBridge = player,
                            onLanguageChanged = {},
                            navController = controller,
                            pendingDeepLink = pendingLink,
                            onDeepLinkConsumed = { pendingLink = null },
                            screens = testScreenSlots(
                                capturedReciterArgs = reciterArgs,
                                capturedAdhkarArgs = adhkarArgs,
                                capturedBrowseRecitersArgs = browseRecitersArgs,
                                capturedPlaylistIds = playlistIds,
                                capturedUploadOrganizeIds = uploadOrganizeIds,
                                capturedCollectionDestinations = collectionDests,
                                capturedMushafArgs = mushafArgs,
                            ),
                            enableColdMushafRestore = false,
                        )
                    }
                }
            }

            composeRule.waitForIdle()

            // 1. Reciter deep link with ?rewayah=warsh&t=90
            composeRule.runOnUiThread {
                pendingLink = DeepLinkTarget.Reciter(
                    reciterId = "mishary-alafasy",
                    surah = 18,
                    rewayah = "warsh",
                    startSeconds = 90,
                )
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_reciter_detail").assertIsDisplayed()
            assertEquals(
                BayaanRoutes.ReciterDetailArgs(
                    reciterId = "mishary-alafasy",
                    initialRewayatId = "warsh",
                    initialSurahId = 18,
                    initialStartSeconds = 90,
                ),
                reciterArgs.last(),
            )
            assertNull(pendingLink)

            // 2. Adhkar deep link with initialDhikrId & openSavedInitially
            composeRule.runOnUiThread {
                pendingLink = DeepLinkTarget.Adhkar(
                    categoryId = "saved",
                    dhikrId = "83",
                    openSaved = true,
                )
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_adhkar").assertIsDisplayed()
            assertEquals(
                BayaanRoutes.AdhkarArgs(categoryId = "saved", dhikrId = "83", openSaved = true),
                adhkarArgs.last(),
            )

            // 3. Collection section deep link forwards CollectionDestination.Downloads
            composeRule.runOnUiThread {
                pendingLink = DeepLinkTarget.CollectionSection("downloads")
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_collection").assertIsDisplayed()
            assertEquals(CollectionDestination.Downloads, collectionDests.last())

            // 4. Share-In single-file Uploads handoff forwards initialOrganizeUploadId
            composeRule.runOnUiThread {
                pendingLink = DeepLinkTarget.Uploads(organizeUploadId = "upload-42")
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_uploads").assertIsDisplayed()
            assertEquals("upload-42", uploadOrganizeIds.last())

            // 5. BrowseAllScreen, BrowseAllSurahsScreen, SystemPlaylistDetailScreen routes
            composeRule.runOnUiThread {
                navRef.navigate(
                    BayaanRoutes.browseReciters(
                        surahId = 36,
                        teacher = "nafi",
                        student = "warsh",
                        collectionKind = FfiReciterCollectionKind.FEATURED,
                        title = "Featured",
                    ),
                )
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_browse_reciters").assertIsDisplayed()
            assertEquals(
                BayaanRoutes.BrowseRecitersArgs(
                    surahId = 36,
                    initialTeacher = "nafi",
                    initialStudent = "warsh",
                    collectionKind = FfiReciterCollectionKind.FEATURED,
                    title = "Featured",
                ),
                browseRecitersArgs.last(),
            )

            composeRule.runOnUiThread { navRef.navigate(BayaanRoutes.BROWSE_SURAHS) }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_browse_surahs").assertIsDisplayed()

            composeRule.runOnUiThread { navRef.navigate(BayaanRoutes.systemPlaylist("friday-sunnah")) }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_system_playlist").assertIsDisplayed()
            assertEquals("friday-sunnah", playlistIds.last())

            // 6. Warm Mushaf deep link reuses single Mushaf instance (no duplicate Mushaf stack)
            composeRule.runOnUiThread {
                navRef.popBackStack(BayaanRoutes.HOME, inclusive = false)
                pendingLink = DeepLinkTarget.MushafPage(page = 42)
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
            assertEquals(42, mushafArgs.last().page)

            composeRule.runOnUiThread {
                pendingLink = DeepLinkTarget.MushafPage(page = 293)
            }
            composeRule.waitForIdle()
            assertEquals(293, mushafArgs.last().page)

            // Pressing Back ONCE pops straight off the single Mushaf entry back to Home (not page 42!)
            composeRule.runOnUiThread {
                composeRule.activity.onBackPressedDispatcher.onBackPressed()
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_home").assertIsDisplayed()

            repo.close()
        }
    }

    @Test
    fun coldMushafRestoreOpensLastReadPageUnlessPreemptedByDeepLink() {
        openFastEngine("shell_cold_restore").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            runBlocking {
                repo.setLastReadPage(187)
                repo.updateAppSettings(appSettingsPatch().copy(lastScreenWasMushaf = true))
            }
            val player = InMemoryPlayerBridge()
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val restoredMushafArgs = mutableListOf<BayaanRoutes.MushafArgs>()

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanNavHost(
                            repository = repo,
                            playerBridge = player,
                            onLanguageChanged = {},
                            screens = testScreenSlots(capturedMushafArgs = restoredMushafArgs),
                            enableColdMushafRestore = true,
                            hasIncomingLaunchIntent = false,
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
            assertEquals(187, restoredMushafArgs.last().page)

            repo.close()
        }
    }

    @Test
    fun buriedMushafReuseWordStudyParamIdleOpenPlayerGuardAndColdAdhkarSessionRestore() {
        openFastEngine("shell_deep_link_edge_cases").use { nativeEngine ->
            val repo = RustBayaanRepository(nativeEngine = nativeEngine, ioDispatcher = Dispatchers.Unconfined)
            val player = InMemoryPlayerBridge() // Idle — no track loaded
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { nativeEngine.engine }, LanguageCode.EN)
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            WidgetEngineLocator.setEngineProviderForTesting { nativeEngine.engine }

            val mushafArgs = mutableListOf<BayaanRoutes.MushafArgs>()
            val adhkarArgs = mutableListOf<BayaanRoutes.AdhkarArgs>()
            var pendingLink by mutableStateOf<DeepLinkTarget?>(null)
            lateinit var navRef: NavHostController

            try {
                composeRule.setContent {
                    val controller = rememberNavController()
                    navRef = controller
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            BayaanNavHost(
                                repository = repo,
                                playerBridge = player,
                                onLanguageChanged = {},
                                navController = controller,
                                pendingDeepLink = pendingLink,
                                onDeepLinkConsumed = { pendingLink = null },
                                screens = testScreenSlots(
                                    capturedMushafArgs = mushafArgs,
                                    capturedAdhkarArgs = adhkarArgs,
                                ),
                                enableColdMushafRestore = false,
                            )
                        }
                    }
                }
                composeRule.waitForIdle()

                // 1. Buried Mushaf reuse: Home -> Mushaf(1) -> ShareCard -> DeepLink Mushaf(50)
                // Pressing Back ONCE must pop straight to Home (no duplicate Mushaf(1) left on stack!).
                composeRule.runOnUiThread { pendingLink = DeepLinkTarget.MushafPage(1) }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
                assertEquals(1, mushafArgs.last().page)

                composeRule.runOnUiThread {
                    navRef.navigate(BayaanRoutes.shareCard(VerseKey(2, 255)))
                }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("screen_share").assertIsDisplayed()

                composeRule.runOnUiThread { pendingLink = DeepLinkTarget.MushafPage(50) }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
                assertEquals(50, mushafArgs.last().page)

                composeRule.runOnUiThread {
                    composeRule.activity.onBackPressedDispatcher.onBackPressed()
                }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("screen_home").assertIsDisplayed()

                // 2. QuranVerse deep link forwards ?word=4 through BayaanRoutes to MushafArgs.wordPosition.
                composeRule.runOnUiThread {
                    pendingLink = DeepLinkTarget.QuranVerse(
                        verseKey = VerseKey(2, 255),
                        wordPosition = 4,
                    )
                }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
                assertEquals(VerseKey(2, 255), mushafArgs.last().highlightedVerse)
                assertEquals(4, mushafArgs.last().wordPosition)

                // 3. Idle OpenPlayer guard: must NOT open an empty Full Player overlay; falls back to Home.
                composeRule.runOnUiThread { navRef.navigate(BayaanRoutes.SETTINGS) }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("screen_settings").assertIsDisplayed()

                composeRule.runOnUiThread { pendingLink = DeepLinkTarget.OpenPlayer }
                composeRule.waitForIdle()
                composeRule.onNodeWithTag("bayaan_full_player_overlay").assertDoesNotExist()
                assertEquals(BayaanRoutes.HOME, navRef.currentDestination?.route)
                composeRule.onNodeWithTag("screen_home").assertIsDisplayed()

                // 4. Cold AdhkarPlaying restores active persisted "adhkar-session-v1" from Rust UserDb.
                val nowMs = System.currentTimeMillis()
                val persistedSession = JSONObject()
                    .put("listId", "morning-adhkar")
                    .put("lastActiveAtMs", nowMs)
                    .put("index", 1)
                    .put(
                        "items",
                        JSONArray()
                            .put(JSONObject().put("dhikrId", "adhkar:1"))
                            .put(JSONObject().put("dhikrId", "adhkar:27")),
                    )
                    .toString()
                runBlocking { repo.setPreference("adhkar-session-v1", persistedSession) }
                assertNotNull(
                    "Expected persisted adhkar-session-v1 in Rust UserDb",
                    runBlocking { repo.getPreference("adhkar-session-v1") },
                )

                composeRule.runOnUiThread { pendingLink = DeepLinkTarget.AdhkarPlaying }
                composeRule.waitForIdle()
                assertTrue(
                    "Expected AdhkarPlaying to navigate to Adhkar (pendingLink=$pendingLink, " +
                        "route=${navRef.currentDestination?.route}, adhkarArgs=$adhkarArgs, " +
                        "resolved=${runBlocking { com.bayaan.nativeapp.ui.navigation.resolvePersistedAdhkarPlayingTarget(composeRule.activity, repo, nowMs) }})",
                    adhkarArgs.isNotEmpty(),
                )
                composeRule.onNodeWithTag("screen_adhkar").assertIsDisplayed()
                assertEquals("morning-adhkar", adhkarArgs.last().categoryId)
                assertEquals("27", adhkarArgs.last().dhikrId)
            } finally {
                WidgetEngineLocator.setEngineProviderForTesting(null)
                repo.close()
            }
        }
    }

    @Test
    fun sixLevelAndroidBackStackPolicyAndLiveComposeSteppingOrder() {
        // 1. Exhaustive pure-policy verification of all 6 Android Back levels
        assertEquals(
            BayaanBackStackLevel.SUB_SHEET,
            BayaanBackStackPolicy.resolve(
                BayaanBackStackSnapshot(
                    hasVerseActionsSubScreen = true,
                    hasHubOrModalSheetOpen = true,
                    isFullPlayerOpen = true,
                    hasReaderSearchOrDetailOnStack = true,
                    currentRoute = BayaanRoutes.SURAHS,
                ),
            ),
        )
        assertEquals(
            BayaanBackStackLevel.HUB_OR_MODAL,
            BayaanBackStackPolicy.resolve(
                BayaanBackStackSnapshot(
                    hasHubOrModalSheetOpen = true,
                    isFullPlayerOpen = true,
                    currentRoute = BayaanRoutes.SURAHS,
                ),
            ),
        )
        assertEquals(
            BayaanBackStackLevel.FULL_PLAYER,
            BayaanBackStackPolicy.resolve(
                BayaanBackStackSnapshot(
                    isFullPlayerOpen = true,
                    hasReaderSearchOrDetailOnStack = true,
                    currentRoute = BayaanRoutes.MUSHAF_PATTERN,
                ),
            ),
        )
        assertEquals(
            BayaanBackStackLevel.READER_OR_DETAIL,
            BayaanBackStackPolicy.resolve(
                BayaanBackStackSnapshot(
                    currentRoute = BayaanRoutes.MUSHAF_PATTERN,
                ),
            ),
        )
        assertEquals(
            BayaanBackStackLevel.TAB_ROOT_TO_HOME,
            BayaanBackStackPolicy.resolve(
                BayaanBackStackSnapshot(
                    currentRoute = BayaanRoutes.SETTINGS,
                ),
            ),
        )
        assertEquals(
            BayaanBackStackLevel.HOME_ROOT_BACKGROUND,
            BayaanBackStackPolicy.resolve(
                BayaanBackStackSnapshot(
                    currentRoute = BayaanRoutes.HOME,
                ),
            ),
        )
        assertEquals(RootBackAction.MOVE_TASK_TO_BACK, BayaanBackStackPolicy.rootBackActionForSdk(Build.VERSION_CODES.R))
        assertEquals(RootBackAction.MOVE_TASK_TO_BACK, BayaanBackStackPolicy.rootBackActionForSdk(Build.VERSION_CODES.N))
        assertEquals(RootBackAction.SYSTEM_DEFAULT, BayaanBackStackPolicy.rootBackActionForSdk(Build.VERSION_CODES.S))
        assertEquals(RootBackAction.SYSTEM_DEFAULT, BayaanBackStackPolicy.rootBackActionForSdk(36))

        // 2. Live Compose BackHandler stepping with real VerseActionsSheet (Levels 1 & 2) + real FullPlayerSheet (Level 3):
        //    Level 1 (VerseActionsSheet WORD_STUDY -> MENU Hub) -> Level 2 (VerseActionsSheet MENU -> dismiss)
        //    -> Level 3 (real FullPlayerSheet) -> Level 4 (Mushaf detail) -> Level 5 (Surahs tab root) -> Home
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("shell_back_stack_live"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            val player = InMemoryPlayerBridge()
            player.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(
                        AudioTrack(
                            id = "surah:alafasy:hafs:18",
                            source = AudioSourceKind.MAIN,
                            title = "Al-Kahf",
                            subtitle = "Hafs",
                            artist = "Mishary Alafasy",
                            url = "https://example.com/018.mp3",
                            durationMs = 180_000L,
                            surah = 18,
                            ayah = 1,
                        ),
                    ),
                    startIndex = 0,
                    autoPlay = false,
                ),
            )
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { session.nativeEngine.engine }, LanguageCode.EN)
            val catalog = repo.getReadingThemeCatalog()

            var pendingLink by mutableStateOf<DeepLinkTarget?>(null)
            var verseSheetOpen by mutableStateOf(false)
            var observedRoute: String? = null

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        Box(modifier = Modifier.fillMaxSize()) {
                            BayaanNavHost(
                                repository = repo,
                                playerBridge = player,
                                onLanguageChanged = {},
                                pendingDeepLink = pendingLink,
                                onDeepLinkConsumed = { pendingLink = null },
                                screens = testScreenSlots(),
                                enableColdMushafRestore = false,
                                onRouteChanged = { observedRoute = it },
                            )

                            // Levels 1 & 2: Real production VerseActionsSheet starting on WORD_STUDY sub-screen
                            if (verseSheetOpen) {
                                VerseActionsSheet(
                                    verseKey = VerseKey(1, 1),
                                    pageNumber = 1,
                                    isBookmarked = false,
                                    activeHighlight = null,
                                    repository = repo,
                                    onPlayVerse = {},
                                    onJumpToVerse = {},
                                    onDismiss = { verseSheetOpen = false },
                                    initialWordPosition = 1,
                                    initialScreen = VerseSheetScreen.WORD_STUDY,
                                    readingTheme = catalog.defaultLight,
                                )
                            }
                        }
                    }
                }
            }

            // Build stack: Home -> Surahs tab -> Mushaf detail -> Real FullPlayerSheet -> Real VerseActionsSheet(WORD_STUDY)
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Surahs").performClick()
            composeRule.waitForIdle()
            assertEquals(BayaanRoutes.SURAHS, observedRoute)

            composeRule.runOnUiThread { pendingLink = DeepLinkTarget.MushafPage(12) }
            composeRule.waitForIdle()
            assertEquals("mushaf", BayaanRoutes.routeBase(observedRoute))

            composeRule.runOnUiThread { pendingLink = DeepLinkTarget.OpenPlayer }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("bayaan_full_player_overlay").assertIsDisplayed()

            // Mount real VerseActionsSheet (ModalBottomSheet Dialog window) on WORD_STUDY sub-screen
            composeRule.runOnUiThread { verseSheetOpen = true }
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Play from Here").assertDoesNotExist()

            val sheetDialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull("Expected real VerseActionsSheet ComponentDialog", sheetDialog)

            // Back #1 (Level 1): steps back from real WORD_STUDY sub-screen to real Actions Hub (MENU), keeping sheet open
            composeRule.runOnUiThread { sheetDialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertTrue("VerseActionsSheet must remain open at Actions Hub after Level 1 back", verseSheetOpen)
            composeRule.onNodeWithText("Play from Here").assertIsDisplayed()

            // Back #2 (Level 2): dismisses real VerseActionsSheet Hub, leaving real FullPlayerSheet open
            composeRule.runOnUiThread { sheetDialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertFalse("Level 2 back must close VerseActionsSheet", verseSheetOpen)
            composeRule.onNodeWithTag("bayaan_full_player_overlay").assertIsDisplayed()

            // Back #3 (Level 3): collapses real FullPlayerSheet back to Mushaf
            composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("bayaan_full_player_overlay").assertDoesNotExist()
            composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()

            // Back #4 (Level 4): pops Mushaf reader back to Surahs tab root
            composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_surahs").assertIsDisplayed()
            assertEquals(BayaanRoutes.SURAHS, observedRoute)

            // Back #5 (Level 5): non-Home tab root (Surahs) returns to Home tab root!
            composeRule.runOnUiThread { composeRule.activity.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_home").assertIsDisplayed()
            assertEquals(BayaanRoutes.HOME, observedRoute)
        }
    }

    @Test
    fun wordStudyDeepLinkWiresPlayVerseRepeatVerseAndReadingPreferences() {
        // R2-MAJOR-5: bayaan://quran/2/255?word=4 -> Back to Actions Hub -> Play Verse & Repeat Verse
        // must dispatch real Mushaf playback and repeat commands instead of no-op dismissals.
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("shell_word_study_deeplink"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val repo = session.repository
            val player = InMemoryPlayerBridge()
            val i18n = BayaanLocalizationController(UniFfiRustI18nBridge { session.nativeEngine.engine }, LanguageCode.EN)
            val catalog = repo.getReadingThemeCatalog()

            runBlocking {
                repo.updateAppSettings(
                    appSettingsPatch(
                        activeTranslationIds = listOf("saheeh"),
                        tajweedEnabled = true,
                    ),
                )
            }

            var pendingLink by mutableStateOf<DeepLinkTarget?>(null)
            val slots = BayaanScreenSlots(
                home = { Text("screen_home", modifier = Modifier.testTag("screen_home")) },
                surahs = { Text("screen_surahs", modifier = Modifier.testTag("screen_surahs")) },
                search = { Text("screen_search", modifier = Modifier.testTag("screen_search")) },
                collection = { Text("screen_collection", modifier = Modifier.testTag("screen_collection")) },
                settings = { Text("screen_settings", modifier = Modifier.testTag("screen_settings")) },
                mushaf = { scope, args ->
                    Box(modifier = Modifier.fillMaxSize()) {
                        Text("screen_mushaf:${args.page}", modifier = Modifier.testTag("screen_mushaf"))
                        DeepLinkWordStudyOverlay(
                            args = args,
                            scope = scope,
                            readingTheme = catalog.defaultLight,
                        )
                    }
                },
            )

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        BayaanNavHost(
                            repository = repo,
                            playerBridge = player,
                            onLanguageChanged = {},
                            pendingDeepLink = pendingLink,
                            onDeepLinkConsumed = { pendingLink = null },
                            screens = slots,
                            enableColdMushafRestore = false,
                        )
                    }
                }
            }
            composeRule.waitForIdle()

            // 1. Dispatch bayaan://quran/2/255?word=4 -> opens Word Study sub-screen
            composeRule.runOnUiThread {
                pendingLink = DeepLinkTarget.QuranVerse(
                    verseKey = VerseKey(2, 255),
                    wordPosition = 4,
                )
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("screen_mushaf").assertIsDisplayed()
            composeRule.onNodeWithText("Play from Here").assertDoesNotExist()

            // Back once from WORD_STUDY -> Actions Hub (MENU)
            val firstDialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull("Expected VerseActionsSheet ComponentDialog for ?word=4", firstDialog)
            composeRule.runOnUiThread { firstDialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()

            // Tap "Play from Here" -> dispatches live Mushaf LoadQueue for Surah 2 Ayah 255
            composeRule.onNodeWithText("Play from Here").assertIsDisplayed().performClick()
            composeRule.waitForIdle()

            val playedState = player.uiState.value
            assertNotNull("Play from Here must load a real AudioTrack", playedState.currentTrack)
            assertEquals(AudioSourceKind.MUSHAF, playedState.activeSource)
            assertEquals(2, playedState.currentTrack?.surah)
            assertEquals(255, playedState.currentTrack?.ayah)
            assertTrue("Play from Here must start active playback", playedState.isActivelyPlaying)

            // 2. Re-open with ?word=4 -> Back to Actions Hub -> tap "Repeat"
            player.dispatch(AudioCommand.Stop)
            composeRule.runOnUiThread {
                pendingLink = DeepLinkTarget.QuranVerse(
                    verseKey = VerseKey(2, 255),
                    wordPosition = 4,
                )
            }
            composeRule.waitForIdle()

            val secondDialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull("Expected second VerseActionsSheet ComponentDialog", secondDialog)
            composeRule.runOnUiThread { secondDialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Repeat").assertIsDisplayed().performClick()
            composeRule.waitForIdle()

            val repeatedState = player.uiState.value
            assertEquals(RepeatMode.AYAH_RANGE, repeatedState.repeatMode)
            assertEquals(AudioSourceKind.MUSHAF, repeatedState.activeSource)
            assertEquals(2, repeatedState.currentTrack?.surah)
            assertEquals(255, repeatedState.currentTrack?.ayah)
            assertTrue("Repeat must start active playback", repeatedState.isActivelyPlaying)
        }
    }
}
