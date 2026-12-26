// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import android.app.Application
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.MutableIntState
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.StateRestorationTester
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import com.bayaan.core.ffi.FfiAdhkarPlayAllItem
import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackSession
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiHeroColorTheme
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustSession
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.ui.home.HomeSession
import kotlinx.coroutines.Dispatchers
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode

/** Moving through the adhkar screens and what is saved. */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class AdhkarScreenBehaviorTest : AdhkarUiTestBase() {

    // ── 9. Compose Interaction: Hub -> Category -> Reader -> Tasbeeh (`R1-MAJOR-5`) ─

    @Test
    fun adhkarScreenNavigationAndTasbeehCounterInteractionsPersistInUserDb() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_nav_tasbeeh", LanguageCode.EN, playerBridge = bridge) { session, store, i18n, fontProvider ->
            val morningItems = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }
            val multiDhikr = morningItems.first { it.repeatCount == 3u.toUShort() }
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onNavigateBack = {},
                        backend = store.backend,
                        assetsRootDir = session.assetsDir,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()

            // 1. Hub -> click Morning Adhkar Bento card -> Category Detail opens
            composeRule.onNodeWithTag("adhkar_bento_card_morning-adhkar").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()

            // 2. Category Detail -> scroll to multi-repeat dhikr card -> click -> Reader opens
            composeRule.onNodeWithTag("adhkar_detail_list")
                .performScrollToNode(hasTestTag("dhikr_list_card_${multiDhikr.id}"))
            composeRule.onNodeWithTag("dhikr_list_card_${multiDhikr.id}").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()

            // 3. Open TasbeehCounter via repeat badge, assert zero `-1` button, tap to 3/3 Complete, then Reset
            composeRule.onNodeWithTag("dhikr_reader_repeat_badge").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("tasbeeh_counter").assertIsDisplayed()
            composeRule.onAllNodesWithTag("tasbeeh_decrement_button").assertCountEquals(0)

            repeat(3) {
                composeRule.onNodeWithTag("tasbeeh_tap_circle").performClick()
                composeRule.waitForIdle()
            }
            composeRule.onNodeWithText("Complete").assertIsDisplayed()
            val morningKey = store.countKeyFor(multiDhikr.id, "morning-adhkar")
            val completedSummary = store.backend.getAdhkarDailySummary(AdhkarLocalTime.now(System.currentTimeMillis()))
            assertEquals(3u, completedSummary.entries.firstOrNull { it.dhikrKey == morningKey }?.count)

            composeRule.onNodeWithTag("tasbeeh_reset_button").performClick()
            composeRule.waitForIdle()
            val resetSummary = store.backend.getAdhkarDailySummary(AdhkarLocalTime.now(System.currentTimeMillis()))
            assertEquals(0u, resetSummary.entries.firstOrNull { it.dhikrKey == morningKey }?.count ?: 0u)
        }
    }

    // ── 10. Compose Interaction: Layout Sheet Persistence (`R1-MAJOR-5`) ─────

    @Test
    fun adhkarLayoutSheetSteppersAndTogglesPersistCanonicalSchemaInUserDb() {
        withHydratedAdhkarHarness("ui_layout_sheet", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    AdhkarLayoutSheetContent(
                        settings = uiState.layoutSettings,
                        assetsRootDir = session.assetsDir,
                        onSettingsChange = { transform -> store.updateLayoutSettings(transform) },
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("arabic_font_plus").performScrollTo().performClick()
            composeRule.onNodeWithTag("toggle_show_transliteration").performScrollTo().performClick()
            composeRule.waitForIdle()

            val persistedLayout = AdhkarLayoutSettingsPersistence.load(store.backend, LanguageCode.EN)
            assertEquals(6, persistedLayout.arabicFontStep)
            assertFalse(persistedLayout.showTransliteration)
            assertTrue(persistedLayout.showTranslation)
        }
    }

    // ── 11. Compose Interaction: Copy Options Sheet (`R1-MAJOR-5`) ───────────

    @Test
    fun adhkarCopyOptionsSheetBuildsExactRustCleanedPayload() {
        withHydratedAdhkarHarness("ui_copy_sheet", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val dhikr = store.loadSuperCategory("morning-adhkar")!!.categoryGroups.flatMap { it.adhkar }.first()
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            var copiedPayload = ""

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarCopyOptionsSheetContent(
                        dhikr = dhikr,
                        backend = store.backend,
                        onCopyCommitted = { copiedPayload = it },
                    )
                }
            }
            composeRule.waitForIdle()
            // @ai-start
            composeRule.onNodeWithTag("copy_option_arabic").assertIsOn()
            composeRule.onNodeWithTag("copy_option_translation").assertIsOff()
            // @ai-end
            composeRule.onNodeWithTag("copy_option_translation").performClick()
            // @ai-start
            composeRule.onNodeWithTag("copy_option_translation").assertIsOn()
            // @ai-end
            composeRule.onNodeWithTag("copy_to_clipboard_button").performClick()
            composeRule.waitForIdle()

            val expectedArabic = store.backend.copyText(dhikr.arabic)
            val expectedTrans = store.backend.translationCopyText(dhikr.translation)
            assertEquals("$expectedArabic\n\n$expectedTrans", copiedPayload)
        }
    }

    // ── 12. Compose Interaction: Audio Controls & Per-Dhikr Repeat (`R1-MAJOR-5`) ─

    @Test
    fun adhkarAudioControlsReserveProgressRowAndIsolatePerDhikrRepeat() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_audio_controls", LanguageCode.EN, playerBridge = bridge) { session, store, i18n, fontProvider ->
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val dhikr = items.first()
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    val uiState by store.state.collectAsState()
                    DhikrReaderScreen(
                        items = items,
                        initialDhikrId = dhikr.id,
                        superCategory = bundle.superCategory,
                        listId = bundle.superCategory.id,
                        isSavedList = false,
                        uiState = uiState,
                        playerState = PlayerUiState(),
                        store = store,
                        assetsRootDir = session.assetsDir,
                        onBack = {},
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_progress_row_${dhikr.id}").performScrollTo().assertIsDisplayed()
            composeRule.onNodeWithTag("adhkar_repeat_button").performScrollTo().performClick()
            composeRule.onNodeWithTag("adhkar_bookmark_button").performScrollTo().performClick()
            composeRule.onNodeWithTag("adhkar_card_play_button").performScrollTo().performClick()
            composeRule.waitForIdle()

            assertTrue("Bookmark tap must persist in Rust UserDb", store.backend.isFavoriteDhikr(dhikr.id))
            assertTrue("Play tap must dispatch StartAdhkarSession", bridge.commands.any { it is AudioCommand.StartAdhkarSession })
            assertTrue("Armed repeat must carry onto active card", store.isRepeatActive(bundle.superCategory.id, dhikr.id))
            assertFalse("Repeat must not bleed onto adjacent card", store.isRepeatActive(bundle.superCategory.id, items[1].id))
        }
    }

    // ── 16. Restored Paused Card Progress Bar (`R2-MAJOR-3`) ─────────────────

    @Test
    fun adhkarAudioControlsDisplaysSavedProgressWhenRestoredPausedOrBackgrounded() {
        withHydratedAdhkarHarness("ui_restored_progress", LanguageCode.EN) { session, store, i18n, fontProvider ->
            val morningBundle = store.loadSuperCategory("morning-adhkar")!!
            val dhikr = morningBundle.categoryGroups.flatMap { it.adhkar }.first()
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            val restoredSession = FfiAdhkarPlaybackSession(
                listId = "morning-adhkar",
                listTitle = "Morning",
                items = listOf(
                    FfiAdhkarPlayAllItem(
                        index = 0u,
                        dhikrId = dhikr.id,
                        categoryId = dhikr.categoryId,
                        audioFile = dhikr.audioFile,
                        remoteUrl = dhikr.audioUrl,
                        playable = true,
                        repeatCount = dhikr.repeatCount,
                        preview = "Ayat al-Kursi",
                    ),
                ),
                index = 0u,
                mode = FfiAdhkarPlaybackMode.ALL,
                loopSingle = false,
                status = FfiAdhkarPlaybackStatus.PAUSED,
                error = false,
                trackToken = 7uL,
                positionSec = 18.0,
                durationSec = 45.0,
                lastActiveAtMs = 1_760_000_000_000L,
            )

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    // Simulate cold-start idle player (`activeSource == null`) AND Quran takeover (`MAIN`)
                    AdhkarAudioControls(
                        dhikr = dhikr,
                        listId = "morning-adhkar",
                        session = restoredSession,
                        playerState = PlayerUiState(activeSource = AudioSourceKind.MAIN, positionMs = 0L, durationMs = 0L),
                        repeatSingle = false,
                        isBookmarked = false,
                        onPlayPause = {},
                        onToggleRepeat = {},
                        onSeekMs = {},
                        onCopy = {},
                        onToggleBookmark = {},
                        onShare = {},
                        onOpenLayout = {},
                    )
                }
            }
            composeRule.waitForIdle()

            val sliderNode = composeRule.onNodeWithTag("adhkar_progress_slider_${dhikr.id}").fetchSemanticsNode()
            val rangeInfo: ProgressBarRangeInfo = sliderNode.config[SemanticsProperties.ProgressBarRangeInfo]
            assertEquals(
                "Restored paused card progress bar must reflect saved 18s / 45s = 40% instead of 0%",
                0.40f,
                rangeInfo.current,
                0.02f,
            )
        }
    }

    // ── 21. Category Detail Play All Opens Reader When Idle, Toggles In-Place When Active (`R3-MINOR-2`) ─

    @Test
    fun categoryDetailPlayAllFromIdlePushesDhikrReaderAndActiveToggleStaysInPlace() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_play_all_nav", LanguageCode.EN, playerBridge = bridge) { session, store, i18n, fontProvider ->
            val theme = session.repository.getReadingThemeCatalog().defaultLight

            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme, LanguageCode.EN) {
                    AdhkarScreen(
                        repository = session.repository,
                        playerBridge = bridge,
                        onNavigateBack = {},
                        initialCategoryId = "morning-adhkar",
                        backend = store.backend,
                        assetsRootDir = session.assetsDir,
                        ioDispatcher = Dispatchers.Unconfined,
                        modifier = Modifier.fillMaxSize(),
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()

            // 1. Tapping Play All from idle starts session AND pushes DhikrReader at first playable dhikr
            composeRule.onNodeWithTag("adhkar_play_all_button").assertIsDisplayed().performClick()
            composeRule.waitForIdle()
            assertTrue(
                "Idle Play All must dispatch AudioCommand.StartAdhkarSession",
                bridge.commands.any { it is AudioCommand.StartAdhkarSession },
            )
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()

            // 2. Navigate back to Category Detail while session is active -> tapping Play All toggles in-place
            composeRule.onNodeWithTag("adhkar_back_button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()

            composeRule.onNodeWithTag("adhkar_play_all_button").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()
            composeRule.onAllNodesWithTag("dhikr_reader_screen").assertCountEquals(0)
        }
    }

    @Test
    fun backFromReaderKeepsListScrollAndReopenedCategoryStartsAtTop() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_scroll_kept", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val ids = morningIds(store)
            composeRule.setContent { ScreenUnderTest(session, store, bridge, i18n, fontProvider) }
            composeRule.waitForIdle()
            clickTag("adhkar_bento_card_morning-adhkar")

            val late = "dhikr_list_card_${ids[ids.size - 3]}"
            composeRule.onNodeWithTag("adhkar_detail_list").performScrollToNode(hasTestTag(late))
            clickTag(late)
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag(late).assertIsDisplayed()

            clickTag("adhkar_back_button")
            clickTag("adhkar_bento_card_morning-adhkar")
            composeRule.onNodeWithTag("dhikr_list_card_${ids[0]}").assertIsDisplayed()
        }
    }

    @Test
    fun dhikrUnsavedInTheReaderIsGoneFromTheSavedListOnBack() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_saved_back", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val ids = morningIds(store).take(2)
            ids.forEach { session.nativeEngine.engine.toggleFavoriteDhikr(it, 1_760_000_000_000L) }
            var savedLoads = 0
            val counting = object : AdhkarBackend by store.backend {
                override fun getAdhkarByIds(ids: List<String>): List<FfiDhikrEntry> {
                    savedLoads += 1
                    return store.backend.getAdhkarByIds(ids)
                }
            }
            val restoration = StateRestorationTester(composeRule)
            restoration.setContent {
                ScreenUnderTest(
                    session, store, bridge, i18n, fontProvider,
                    backend = counting,
                    initialCategoryId = "saved",
                )
            }
            composeRule.waitForIdle()
            clickTag("dhikr_list_card_${ids[0]}")
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
            composeRule.onNodeWithTag("adhkar_audio_controls_${ids[0]}").assertExists()
            session.nativeEngine.engine.toggleFavoriteDhikr(ids[0], 1_760_000_001_000L)
            composeRule.waitForIdle()

            // The restored reader still shows the dhikr that is no longer saved.
            restoration.emulateSavedInstanceStateRestore()
            composeRule.waitForIdle()
            composeRule.onNodeWithTag("adhkar_audio_controls_${ids[0]}").assertExists()

            val loadsBeforeBack = savedLoads
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag("saved_adhkar_screen").assertIsDisplayed()
            assertEquals("Back must not load the list again", loadsBeforeBack, savedLoads)
            composeRule.onAllNodesWithTag("dhikr_list_card_${ids[0]}").assertCountEquals(0)
            composeRule.onNodeWithTag("dhikr_list_card_${ids[1]}").assertIsDisplayed()
        }
    }

    @Test
    fun hubSessionPillOpensTheReaderAboveItsList() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_pill_back", playerBridge = bridge) { session, store, i18n, fontProvider ->
            store.pressPlayAll(listId = "morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            composeRule.setContent { ScreenUnderTest(session, store, bridge, i18n, fontProvider) }
            composeRule.waitForIdle()
            clickTag("adhkar_session_player")
            composeRule.onNodeWithTag("dhikr_reader_screen").assertIsDisplayed()
            clickTag("adhkar_back_button")
            composeRule.onNodeWithTag("adhkar_category_detail_morning-adhkar").assertIsDisplayed()
        }
    }

    @Test
    fun savedHeroUsesOneSeedPerProcess() {
        val bridge = CapturingPlayerBridge()
        withHydratedAdhkarHarness("ui_hero_seed", playerBridge = bridge) { session, store, i18n, fontProvider ->
            val seeds = mutableListOf<Long>()
            val recording = object : AdhkarBackend by store.backend {
                override fun pickHeroTheme(sessionSeed: Long): FfiHeroColorTheme {
                    seeds += sessionSeed
                    return store.backend.pickHeroTheme(sessionSeed)
                }
            }
            val visit = mutableIntStateOf(0)
            composeRule.setContent {
                key(visit.intValue) {
                    ScreenUnderTest(session, store, bridge, i18n, fontProvider, backend = recording)
                }
            }
            composeRule.waitForIdle()
            val firstVisit = seeds.size
            visit.intValue = 1
            composeRule.waitForIdle()
            assertTrue(firstVisit > 0 && seeds.size > firstVisit)
            assertEquals(setOf(HomeSession.seed), seeds.toSet())
        }
    }

    @Test
    fun readerShowsNoPositionLineForASingleDhikr() {
        withHydratedAdhkarHarness("ui_single_position") { session, store, i18n, fontProvider ->
            val bundle = store.loadSuperCategory("morning-adhkar")!!
            val items = bundle.categoryGroups.flatMap { it.adhkar }
            val theme = session.repository.getReadingThemeCatalog().defaultLight
            val count = mutableIntStateOf(1)
            composeRule.setContent {
                AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                    val uiState by store.state.collectAsState()
                    key(count.intValue) {
                        DhikrReaderScreen(
                            items = items.take(count.intValue),
                            initialDhikrId = items.first().id,
                            superCategory = bundle.superCategory,
                            listId = "morning-adhkar",
                            isSavedList = false,
                            uiState = uiState,
                            playerState = PlayerUiState(),
                            store = store,
                            assetsRootDir = session.assetsDir,
                            onBack = {},
                        )
                    }
                }
            }
            composeRule.waitForIdle()
            composeRule.onAllNodesWithTag("adhkar_top_bar_subtitle").assertCountEquals(0)
            count.intValue = 2
            composeRule.waitForIdle()
            composeRule.onAllNodesWithTag("adhkar_top_bar_subtitle").assertCountEquals(1)
        }
    }

    @Test
    fun readerCatchesUpAfterASwipeThatReturnsToItsPage() {
        withHydratedAdhkarHarness("ui_mid_swipe") { session, store, i18n, fontProvider ->
            val sessionIndex = mutableIntStateOf(0)
            showReaderInPlayAll(session, store, i18n, fontProvider, sessionIndex)
            composeRule.waitForIdle()
            val screen = composeRule.onNodeWithTag("dhikr_reader_screen")
            // At the page's edge, clear of the progress slider, which takes horizontal drags of its own.
            screen.performTouchInput {
                down(Offset(width - 4f, centerY))
                moveBy(Offset(-200f, 0f), 200)
                moveBy(Offset(40f, 0f), 500)
            }
            composeRule.waitForIdle()
            sessionIndex.intValue = 1
            composeRule.waitForIdle()
            screen.performTouchInput { up() }
            composeRule.waitForIdle()

            assertReaderPosition(i18n, current = 2, total = 3)
        }
    }

    @Test
    fun readerFollowsAgainAfterAFingerCatchesThePlayAllScroll() {
        withHydratedAdhkarHarness("ui_caught_scroll") { session, store, i18n, fontProvider ->
            val sessionIndex = mutableIntStateOf(0)
            showReaderInPlayAll(session, store, i18n, fontProvider, sessionIndex)
            composeRule.waitForIdle()
            composeRule.mainClock.autoAdvance = false
            sessionIndex.intValue = 1
            // Only a few frames, so the finger lands while the scroll is still on its way.
            repeat(4) { composeRule.mainClock.advanceTimeByFrame() }
            val screen = composeRule.onNodeWithTag("dhikr_reader_screen")
            screen.performTouchInput {
                down(Offset(4f, centerY))
                moveBy(Offset(width.toFloat(), 0f))
            }
            repeat(3) { composeRule.mainClock.advanceTimeByFrame() }
            screen.performTouchInput { up() }
            composeRule.mainClock.autoAdvance = true
            composeRule.waitForIdle()

            assertReaderPosition(i18n, current = 2, total = 3)
        }
    }

    /** The reader opened on the first of three dhikr, with a Play All session on [sessionIndex]. */
    private fun showReaderInPlayAll(
        session: StagedRustSession,
        store: AdhkarStore,
        i18n: BayaanLocalizationController,
        fontProvider: LocaleFontProvider,
        sessionIndex: MutableIntState,
    ) {
        val bundle = store.loadSuperCategory("morning-adhkar")!!
        val items = bundle.categoryGroups.flatMap { it.adhkar }.take(3)
        val theme = session.repository.getReadingThemeCatalog().defaultLight
        val playAll = FfiAdhkarPlaybackSession(
            listId = "morning-adhkar",
            listTitle = "Morning",
            items = items.mapIndexed { index, dhikr ->
                FfiAdhkarPlayAllItem(
                    index = index.toUInt(),
                    dhikrId = dhikr.id,
                    categoryId = dhikr.categoryId,
                    audioFile = dhikr.audioFile,
                    remoteUrl = dhikr.audioUrl,
                    playable = true,
                    repeatCount = dhikr.repeatCount,
                    preview = "",
                )
            },
            index = 0u,
            mode = FfiAdhkarPlaybackMode.ALL,
            loopSingle = false,
            status = FfiAdhkarPlaybackStatus.PLAYING,
            error = false,
            trackToken = 1uL,
            positionSec = 0.0,
            durationSec = 0.0,
            lastActiveAtMs = 1_760_000_000_000L,
        )
        composeRule.setContent {
            AdhkarSnapshotShell(session, i18n, fontProvider, theme) {
                val uiState by store.state.collectAsState()
                DhikrReaderScreen(
                    items = items,
                    initialDhikrId = items.first().id,
                    superCategory = bundle.superCategory,
                    listId = "morning-adhkar",
                    isSavedList = false,
                    uiState = uiState.copy(session = playAll.copy(index = sessionIndex.intValue.toUInt())),
                    playerState = PlayerUiState(),
                    store = store,
                    assetsRootDir = session.assetsDir,
                    onBack = {},
                )
            }
        }
    }

    private fun assertReaderPosition(i18n: BayaanLocalizationController, current: Int, total: Int) {
        val strings = i18n.strings.value
        composeRule.onNodeWithTag("adhkar_top_bar_subtitle").assertTextEquals(
            strings.format(
                "home:adhkar.position",
                mapOf("current" to strings.formatNumber(current), "total" to strings.formatNumber(total)),
            ),
        )
    }
}
