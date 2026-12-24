package com.bayaan.nativeapp.ui.player

import android.app.Application
import android.content.Context
import android.os.Looper
import androidx.activity.ComponentActivity
import androidx.activity.ComponentDialog
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.click
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.core.view.ViewCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.test.core.app.ApplicationProvider
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AmbientState
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.BayaanTabletSidebar
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.TabBarItem
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.player.sheets.AmbientMixerSheet
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerSheet
import com.bayaan.nativeapp.ui.player.sheets.SpeedPickerSheet
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import java.io.File
import kotlin.math.abs
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowDialog

/**
 * Robolectric + live-JNI verification suite closing Round 3 A9 Gate 2 findings:
 * - **`R3-MAJOR-1`:** Real `FullPlayerSheet` immersive toggle hides Android status bars via
 *   `WindowInsetsControllerCompat`, restores them on hardware Back exit without dismissing the
 *   player, and restores them cleanly on `DisposableEffect.onDispose`.
 * - **`R3-MAJOR-2`:** Tablet (`w1280dp-h800dp`) centered `AdaptiveActionSheet` dialog geometry
 *   (`<= 560dp × 760dp`, horizontally centered, non-bottom-docked) across `AmbientMixerSheet`,
 *   `RepeatStudioSheet`, `SpeedPickerSheet`, `SleepTimerSheet`, and `BayaanModalSheet`, plus
 *   anchored `BayaanDropdownMenu` on tablet `FullPlayerSheet` `•••` tap (with 100% phone
 *   `ModalBottomSheet` parity preserved at `w411dp-h915dp`).
 * - **`R3-MAJOR-3`:** `BayaanTabletSidebar` Arabic RTL localized TalkBack labels
 *   (`common:actions.hideSidebar` -> `"إخفاء الشريط الجانبي"`, `common:actions.showSidebar` ->
 *   `"إظهار الشريط الجانبي"`) and RTL-mirrored collapse/expand chevrons.
 */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class FullPlayerImmersiveAndTabletAdaptiveRobolectricTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createAndroidComposeRule<ComponentActivity>()

    private fun openFastEngine(
        name: String,
        language: FfiLanguageCode = FfiLanguageCode.EN,
    ): UniFfiBayaanNativeEngine {
        val dir = tempFolder.newFolder(name)
        val db = File(dir, "user.db")
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = db.absolutePath,
            initialLanguage = language,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        return UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir)
    }

    private fun sampleTrack(surah: Int = 2): AudioTrack = AudioTrack(
        id = "main-alafasy-${surah.toString().padStart(3, '0')}",
        source = AudioSourceKind.MAIN,
        title = if (surah == 1) "Al-Fatihah" else "Al-Baqarah",
        subtitle = "Hafs 'an 'Asim",
        artist = "Mishary Rashid Alafasy",
        url = "https://cdn.bayaan.app/audio/alafasy/${surah.toString().padStart(3, '0')}.mp3",
        artworkUrl = null,
        durationMs = 120_000L,
        surah = surah,
        ayah = 1,
        reciterId = "alafasy",
        rewayahId = "hafs",
    )

    private fun samplePlayerState(
        surah: Int = 2,
        activeVerse: VerseKey? = null,
        ambientEnabled: Boolean = true,
        sleepTimerActive: Boolean = true,
    ): PlayerUiState {
        val track = sampleTrack(surah)
        val caps = RemoteCapabilities(
            canPlay = true,
            canPause = true,
            canSeek = true,
            canSkipNext = true,
            canSkipPrevious = true,
            canStop = true,
        )
        val mini = MiniPlayerState(
            isVisible = true,
            source = AudioSourceKind.MAIN,
            title = track.title,
            subtitle = track.subtitle,
            artist = track.artist,
            artworkUrl = null,
            isPlaying = true,
            isBuffering = false,
            isLoading = false,
            positionMs = 15_000L,
            durationMs = 120_000L,
            activeVerseKey = activeVerse,
            capabilities = caps,
            canDismiss = true,
        )
        return PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            activeChannel = FfiAudioChannel.MAIN,
            status = PlaybackStatus.PLAYING,
            currentTrack = track,
            queue = listOf(track, sampleTrack(3)),
            queueIndex = 0,
            positionMs = 15_000L,
            durationMs = 120_000L,
            playbackRate = 1.0f,
            repeatMode = RepeatMode.ALL,
            capabilities = caps,
            activeVerseKey = activeVerse,
            isFollowAlongAvailable = true,
            ambient = AmbientState(
                sound = if (ambientEnabled) AmbientSound.RAIN else null,
                isEnabled = ambientEnabled,
                volume = 0.4f,
            ),
            sleepTimer = SleepTimerState(
                isActive = sleepTimerActive,
                remainingMs = if (sleepTimerActive) 15 * 60_000L else 0L,
                durationMinutes = if (sleepTimerActive) 15 else null,
            ),
            miniPlayer = mini,
        )
    }

    private fun assertCenteredTabletCardGeometry() {
        val scrimBounds = composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim")
            .assertIsDisplayed()
            .getUnclippedBoundsInRoot()
        val cardBounds = composeRule.onNodeWithTag("adaptive_sheet_tablet_card")
            .assertIsDisplayed()
            .getUnclippedBoundsInRoot()

        val scrimWidth = (scrimBounds.right - scrimBounds.left).value
        val scrimHeight = (scrimBounds.bottom - scrimBounds.top).value
        val cardWidth = (cardBounds.right - cardBounds.left).value
        val cardHeight = (cardBounds.bottom - cardBounds.top).value
        val leftMargin = (cardBounds.left - scrimBounds.left).value
        val rightMargin = (scrimBounds.right - cardBounds.right).value
        val bottomMargin = (scrimBounds.bottom - cardBounds.bottom).value

        assertTrue("Expected tablet viewport width >= 1000dp, got $scrimWidth", scrimWidth >= 1000f)
        assertTrue("Expected tablet card width <= 560dp, got $cardWidth", cardWidth <= 560.5f)
        assertTrue("Expected tablet card width >= 360dp, got $cardWidth", cardWidth >= 360f)
        assertTrue("Expected tablet card height <= 760dp, got $cardHeight", cardHeight <= 760.5f)
        assertTrue(
            "Expected tablet card horizontally centered (left=$leftMargin, right=$rightMargin)",
            abs(leftMargin - rightMargin) <= 3f && leftMargin >= 200f,
        )
        assertTrue(
            "Expected tablet card centered above bottom edge (bottomMargin=$bottomMargin, scrimH=$scrimHeight)",
            bottomMargin >= 20f,
        )
    }

    private fun statusBarVisible(): Boolean {
        shadowOf(Looper.getMainLooper()).idle()
        val insets = ViewCompat.getRootWindowInsets(composeRule.activity.window.decorView)
        assertNotNull("Expected non-null root WindowInsets on Robolectric SDK 34", insets)
        return insets!!.isVisible(WindowInsetsCompat.Type.statusBars())
    }

    // ── R3-MAJOR-1: FullPlayerSheet immersive status bar hide & restore ──────

    @Test
    fun fullPlayerImmersiveHidesStatusBarsAndRestoresOnBackAndDispose() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("player_immersive_status_bar"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = session.repository.getReadingThemeCatalog()
            val state = samplePlayerState(surah = 2, activeVerse = null)
            var showFullPlayer by mutableStateOf(true)
            var dismissedCount = 0

            composeRule.runOnUiThread {
                WindowCompat.setDecorFitsSystemWindows(composeRule.activity.window, false)
            }

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            if (showFullPlayer) {
                                FullPlayerSheet(
                                    state = state,
                                    actions = PlayerActions(),
                                    onDismiss = {
                                        dismissedCount += 1
                                        showFullPlayer = false
                                    },
                                )
                            }
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(400L)
            composeRule.waitForIdle()

            // 1. Initial non-immersive state: status bar visible + transient swipe behavior set.
            assertTrue("Status bar must start visible in non-immersive FullPlayerSheet", statusBarVisible())
            val controller = WindowCompat.getInsetsController(
                composeRule.activity.window,
                composeRule.activity.window.decorView,
            )
            assertEquals(
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE,
                controller.systemBarsBehavior,
            )

            // 2. Tap Surah header in Follow-Along QuranView -> enters immersive & hides status bar.
            composeRule.onNodeWithTag("player_quran_surah_header").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(400L)
            composeRule.waitForIdle()
            assertFalse("Entering immersive FullPlayerSheet must hide status bars", statusBarVisible())

            // 3. Hardware Back exits immersive first (does NOT dismiss player) and restores status bar.
            composeRule.runOnUiThread {
                composeRule.activity.onBackPressedDispatcher.onBackPressed()
            }
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(400L)
            composeRule.waitForIdle()
            assertEquals("Back from immersive must exit immersive without dismissing player", 0, dismissedCount)
            assertTrue("Exiting immersive via Back must restore status bars", statusBarVisible())

            // 4. Re-enter immersive -> status bar hides again, then external dispose restores it via onDispose.
            composeRule.onNodeWithTag("player_quran_surah_header").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(400L)
            composeRule.waitForIdle()
            assertFalse("Re-entering immersive must hide status bars again", statusBarVisible())

            showFullPlayer = false
            composeRule.waitForIdle()
            assertTrue("Disposing FullPlayerSheet while immersive must restore status bars", statusBarVisible())
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun twoColumnTabletFullPlayerIgnoresImmersiveTapAndKeepsStatusBarsVisible() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("player_tablet_no_immersive"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            StagedRustTestHarness.stageFontsIntoContext(context, session.assetsDir)
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { session.nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = session.repository.getReadingThemeCatalog()
            val state = samplePlayerState(surah = 2, activeVerse = null)
            var showFullPlayer by mutableStateOf(true)
            var dismissedCount = 0

            composeRule.runOnUiThread {
                WindowCompat.setDecorFitsSystemWindows(composeRule.activity.window, false)
            }

            composeRule.setContent {
                CompositionLocalProvider(LocalBayaanRepository provides session.repository) {
                    BayaanLocalizationProvider(controller = i18n) {
                        BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                            if (showFullPlayer) {
                                FullPlayerSheet(
                                    state = state,
                                    actions = PlayerActions(),
                                    onDismiss = {
                                        dismissedCount += 1
                                        showFullPlayer = false
                                    },
                                )
                            }
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(400L)
            composeRule.waitForIdle()

            assertTrue("Status bar must start visible in 2-column tablet FullPlayerSheet", statusBarVisible())

            // Tapping Surah header in 2-column tablet layout must NOT hide status bars or enter immersive
            composeRule.onNodeWithTag("player_quran_surah_header").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(400L)
            composeRule.waitForIdle()
            assertTrue("Two-column tablet FullPlayerSheet must keep status bars visible on header tap", statusBarVisible())
            composeRule.onNodeWithContentDescription("Close player").assertIsDisplayed()

            // First hardware Back dismisses player directly without consuming a hidden immersive toggle
            composeRule.runOnUiThread {
                composeRule.activity.onBackPressedDispatcher.onBackPressed()
            }
            composeRule.waitForIdle()
            assertEquals("First Back on 2-column tablet must dismiss FullPlayerSheet directly", 1, dismissedCount)
            assertTrue("Status bar must remain visible after dismissing 2-column tablet player", statusBarVisible())
        }
    }

    // ── R3-MAJOR-2: Tablet Player ••• DropdownMenu + Ambient/Repeat/Speed/Sleep/BayaanModalSheet ──

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun tabletFullPlayerOptionsOpensAnchoredDropdownAndRoutesRepeatToCenteredDialog() {
        openFastEngine("tablet_player_dropdown").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            val state = samplePlayerState(surah = 2, activeVerse = VerseKey(2, 255))

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        FullPlayerSheet(
                            state = state,
                            actions = PlayerActions(),
                            onDismiss = {},
                        )
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("More options").assertIsDisplayed().performClick()
            composeRule.waitForIdle()

            // Tablet ••• opens anchored BayaanDropdownMenu (never bottom-docked PlayerOptionsSheet)
            composeRule.onNodeWithTag("bayaan_dropdown_menu").assertIsDisplayed()
            composeRule.onNodeWithTag("bayaan_dropdown_item_open_mushaf").assertIsDisplayed()
            // @ai-start
            listOf("download", "collection", "love", "share", "info", "repeat_studio").forEach { id ->
                composeRule.onNodeWithTag("bayaan_dropdown_item_$id").assertExists()
            }
            composeRule.onNodeWithTag("bayaan_dropdown_item_close_player").assertDoesNotExist()
            // @ai-end
            assertTrue(composeRule.onAllNodesWithTag("adaptive_sheet_tablet_card").fetchSemanticsNodes().isEmpty())
            assertTrue(composeRule.onAllNodesWithTag("adaptive_sheet_phone_modal").fetchSemanticsNodes().isEmpty())

            // @ai-start
            // Selecting Repeat Settings from dropdown transitions cleanly into centered tablet AdaptiveActionSheet
            composeRule.onNodeWithTag("bayaan_dropdown_item_repeat_studio").performScrollTo().performClick()
            // @ai-end
            composeRule.waitForIdle()
            assertTrue(composeRule.onAllNodesWithTag("bayaan_dropdown_menu").fetchSemanticsNodes().isEmpty())
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithText("Repeat Settings").assertIsDisplayed()
        }
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun tabletPlayerSheetsAndBayaanModalSheetRenderCenteredDialogGeometry() {
        openFastEngine("tablet_player_sheets").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var activeSurface by mutableStateOf("ambient")
            var samplingStoppedCount = 0
            var selectedSpeed = 1.0f
            var speedDismissed = false

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        when (activeSurface) {
                            "ambient" -> AmbientMixerSheet(
                                ambient = AmbientState(sound = AmbientSound.RAIN, isEnabled = true, volume = 0.4f),
                                isPrimaryActive = false,
                                actions = PlayerActions(
                                    onAmbientSheetDismissed = { samplingStoppedCount += 1 },
                                ),
                                onDismiss = { activeSurface = "none" },
                            )
                            "repeat" -> RepeatStudioSheet(
                                surahId = 2,
                                currentAyah = 255,
                                currentRate = 1.0f,
                                repeatStudio = RepeatStudioUiState(),
                                activeSource = AudioSourceKind.MAIN,
                                rewayatId = "hafs",
                                mushafRewayah = RewayahId.HAFS,
                                onStart = { _, _ -> },
                                onStop = {},
                                onDismiss = { activeSurface = "none" },
                            )
                            "speed" -> SpeedPickerSheet(
                                currentSpeed = selectedSpeed,
                                onSpeedChange = { selectedSpeed = it },
                                onDismiss = {
                                    speedDismissed = true
                                    activeSurface = "none"
                                },
                            )
                            "sleep" -> SleepTimerSheet(
                                timer = SleepTimerState(isActive = true, remainingMs = 300_000L, durationMinutes = 5),
                                onChoice = {},
                                onDismiss = { activeSurface = "none" },
                            )
                            "modal" -> BayaanModalSheet(
                                onDismiss = { activeSurface = "none" },
                                title = "Select Playlist",
                            ) {
                                Text("Playlist Row", modifier = Modifier.testTag("modal_body_row"))
                            }
                        }
                    }
                }
            }

            // 1. AmbientMixerSheet: centered tablet card + preview stops cleanly on exposed scrim dismiss
            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            // Click exposed dimmed scrim outside the centered card (center of scrim is covered by card)
            composeRule.onNodeWithTag("adaptive_sheet_tablet_scrim").performTouchInput {
                click(Offset(16f, 16f))
            }
            composeRule.waitForIdle()
            assertEquals("none", activeSurface)
            assertEquals("Ambient preview must stop on tablet dismiss when primary is idle", 1, samplingStoppedCount)

            // 2. RepeatStudioSheet: centered tablet card
            activeSurface = "repeat"
            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithText("Repeat Settings").assertIsDisplayed()

            // 3. SpeedPickerSheet: centered tablet card + selecting chip dismisses immediately without hanging
            activeSurface = "speed"
            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithText("1.5x").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            assertEquals(1.5f, selectedSpeed, 0.001f)
            assertTrue("Selecting speed preset on tablet dialog must dismiss cleanly", speedDismissed)

            // 4. SleepTimerSheet: centered tablet card
            activeSurface = "sleep"
            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithText("Sleep Timer").assertIsDisplayed()

            // 5. BayaanModalSheet: centered tablet card + hardware Back dismissal
            activeSurface = "modal"
            composeRule.waitForIdle()
            assertCenteredTabletCardGeometry()
            composeRule.onNodeWithTag("modal_body_row").assertIsDisplayed()
            val dialog = ShadowDialog.getLatestDialog() as? ComponentDialog
            assertNotNull("Expected tablet BayaanModalSheet ComponentDialog", dialog)
            composeRule.runOnUiThread { dialog!!.onBackPressedDispatcher.onBackPressed() }
            composeRule.waitForIdle()
            assertEquals("none", activeSurface)
        }
    }

    @Test
    fun phoneBayaanModalSheetAndAmbientSheetPreservePhoneModalPresentation() {
        openFastEngine("phone_sheets_parity").use { nativeEngine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
                initialLanguage = LanguageCode.EN,
            )
            val catalog = ReadingThemeCatalog.fromFfi(nativeEngine.getReadingThemes())
            var mode by mutableStateOf("modal")

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog) {
                        if (mode == "modal") {
                            BayaanModalSheet(onDismiss = {}, title = "Phone Sheet") {
                                Text("Phone Body", modifier = Modifier.testTag("phone_modal_body"))
                            }
                        } else {
                            AmbientMixerSheet(
                                ambient = AmbientState(sound = AmbientSound.RAIN, isEnabled = true, volume = 0.35f),
                                isPrimaryActive = true,
                                actions = PlayerActions(),
                                onDismiss = {},
                            )
                        }
                    }
                }
            }

            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adaptive_sheet_phone_modal").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithTag("adaptive_sheet_tablet_card").fetchSemanticsNodes().isEmpty())

            mode = "ambient"
            composeRule.waitForIdle()
            composeRule.mainClock.advanceTimeBy(500L)
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Ambient Sounds").assertIsDisplayed()
            assertTrue(composeRule.onAllNodesWithTag("adaptive_sheet_tablet_card").fetchSemanticsNodes().isEmpty())
        }
    }

    // ── R3-MAJOR-3: BayaanTabletSidebar Arabic RTL TalkBack & Chevron Mirroring ──

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun tabletSidebarLocalizesTalkBackAndMirrorsChevronInArabicRtlAndEnglishLtr() {
        val tabs = listOf(
            TabBarItem("home", "الرئيسية", BayaanIcon.Home),
            TabBarItem("surahs", "السور", BayaanIcon.Quran),
            TabBarItem("search", "بحث", BayaanIcon.Search),
            TabBarItem("collection", "مكتبتي", BayaanIcon.Collection),
            TabBarItem("settings", "الإعدادات", BayaanIcon.Settings),
        )

        // 1. Arabic RTL: TalkBack uses Rust `common:actions.hideSidebar` / `showSidebar`, chevron mirrors!
        openFastEngine("tablet_sidebar_ar_rtl", language = FfiLanguageCode.AR).use { engine ->
            val i18n = BayaanLocalizationController(
                rustBridge = UniFfiRustI18nBridge { engine.engine },
                initialLanguage = LanguageCode.AR,
            )
            val catalog = ReadingThemeCatalog.fromFfi(engine.getReadingThemes())
            var labelled by mutableStateOf(true)
            var currentLanguage by mutableStateOf(LanguageCode.AR)

            composeRule.setContent {
                BayaanLocalizationProvider(controller = i18n) {
                    BayaanTheme(
                        readingTheme = catalog.defaultLight,
                        language = currentLanguage,
                        themeCatalog = catalog,
                    ) {
                        BayaanTabletSidebar(
                            items = tabs,
                            selectedKey = "home",
                            onSelect = {},
                            labelled = labelled,
                            widthDp = 1280,
                            canToggleCollapse = true,
                            onToggleCollapsed = { labelled = !labelled },
                        )
                    }
                }
            }

            // Arabic RTL expanded: "إخفاء الشريط الجانبي" + mirrored ChevronRight (points right toward edge)
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("إخفاء الشريط الجانبي").assertIsDisplayed()
            assertTrue(
                "Must never leak hardcoded English 'Collapse sidebar' in Arabic RTL",
                composeRule.onAllNodesWithContentDescription("Collapse sidebar").fetchSemanticsNodes().isEmpty(),
            )
            composeRule.onNodeWithTag("tablet_sidebar_toggle_chevronright", useUnmergedTree = true)
                .assertIsDisplayed()
            assertTrue(
                "Expanded Arabic RTL sidebar chevron must point right, not left",
                composeRule.onAllNodesWithTag("tablet_sidebar_toggle_chevronleft", useUnmergedTree = true)
                    .fetchSemanticsNodes().isEmpty(),
            )

            // Click toggle -> Arabic RTL collapsed: "إظهار الشريط الجانبي" + mirrored ChevronLeft
            composeRule.onNodeWithContentDescription("إخفاء الشريط الجانبي").performClick()
            composeRule.waitForIdle()
            assertFalse(labelled)
            composeRule.onNodeWithContentDescription("إظهار الشريط الجانبي").assertIsDisplayed()
            assertTrue(
                "Must never leak hardcoded English 'Expand sidebar' in Arabic RTL",
                composeRule.onAllNodesWithContentDescription("Expand sidebar").fetchSemanticsNodes().isEmpty(),
            )
            composeRule.onNodeWithTag("tablet_sidebar_toggle_chevronleft", useUnmergedTree = true)
                .assertIsDisplayed()

            // Switch live Rust localization to English LTR: expanded -> "Hide sidebar" + ChevronLeft;
            // collapsed -> "Show sidebar" + ChevronRight
            composeRule.runOnUiThread {
                i18n.setLanguage(LanguageCode.EN)
                currentLanguage = LanguageCode.EN
                labelled = true
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Hide sidebar").assertIsDisplayed()
            composeRule.onNodeWithTag("tablet_sidebar_toggle_chevronleft", useUnmergedTree = true)
                .assertIsDisplayed()

            labelled = false
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Show sidebar").assertIsDisplayed()
            composeRule.onNodeWithTag("tablet_sidebar_toggle_chevronright", useUnmergedTree = true)
                .assertIsDisplayed()
        }
    }
}
