// @ai-generated
package com.bayaan.nativeapp.ui.player

import android.app.Application
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshots.Snapshot
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.ProgressBarRangeInfo
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertHasNoClickAction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.getUnclippedBoundsInRoot
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasProgressBarRangeInfo
import androidx.compose.ui.test.hasStateDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeDown
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAudioNoticeKind
import com.bayaan.core.ffi.FfiAudioNoticePreset
import com.bayaan.core.ffi.FfiCustomReciter
import com.bayaan.core.ffi.FfiMemoryTier
import com.bayaan.core.models.LanguageCode as FfiLanguageCode
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioNotice
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.RepeatStudioUiState
import com.bayaan.nativeapp.core.RustBayaanRepository
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.UniFfiBayaanNativeEngine
import com.bayaan.nativeapp.core.createMainThreadComposeRule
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
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.assertIsNamed
import com.bayaan.nativeapp.ui.player.sheets.PlaybackSpeed
import com.bayaan.nativeapp.ui.player.sheets.RepeatSeed
import com.bayaan.nativeapp.ui.player.sheets.RepeatStudioSheet
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerSheet
import com.bayaan.nativeapp.ui.reciters.resolveUploadRewayahId
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.ui.uploads.UploadType
import com.bayaan.nativeapp.ui.uploads.UserUpload
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** What the full player, mini player, dock and queue do that the React Native player does. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class FullPlayerParityTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private fun withEngine(
        language: LanguageCode = LanguageCode.EN,
        block: (UniFfiBayaanNativeEngine, BayaanLocalizationController) -> Unit,
    ) {
        val dir = tempFolder.newFolder()
        val raw = BayaanEngine.openFast(
            assetsDir = dir.absolutePath,
            userDbPath = File(dir, "user.db").absolutePath,
            initialLanguage = if (language == LanguageCode.AR) FfiLanguageCode.AR else FfiLanguageCode.EN,
            memoryTier = FfiMemoryTier.STANDARD4_GB,
        )
        UniFfiBayaanNativeEngine(initialEngine = raw, assetsRootDir = dir).use { engine ->
            block(engine, BayaanLocalizationController(UniFfiRustI18nBridge { engine.engine }, language))
        }
    }

    @Composable
    private fun Shell(
        engine: UniFfiBayaanNativeEngine,
        i18n: BayaanLocalizationController,
        repository: RustBayaanRepository? = null,
        shell: PlayerShell = PlayerShell(),
        content: @Composable () -> Unit,
    ) {
        val catalog = ReadingThemeCatalog.fromFfi(engine.getReadingThemes())
        CompositionLocalProvider(
            LocalBayaanRepository provides repository,
            LocalPlayerEngine provides engine.engine,
            LocalPlayerShell provides shell,
        ) {
            BayaanLocalizationProvider(controller = i18n) {
                BayaanTheme(readingTheme = catalog.defaultLight, themeCatalog = catalog, content = content)
            }
        }
    }

    private fun track(surah: Int?, id: String = "r:w:$surah", reciterId: String? = "r") = AudioTrack(
        id = id,
        source = AudioSourceKind.MAIN,
        title = "Track $surah",
        subtitle = "",
        artist = "Reciter",
        url = "https://example.com/$surah.mp3",
        durationMs = 600_000L,
        surah = surah,
        reciterId = reciterId,
        rewayahId = "hafs",
    )

    private fun playing(vararg tracks: AudioTrack, index: Int = 0) = PlayerUiState(
        activeSource = AudioSourceKind.MAIN,
        status = PlaybackStatus.PLAYING,
        currentTrack = tracks[index],
        queue = tracks.toList(),
        queueIndex = index,
        positionMs = 120_000L,
        durationMs = 600_000L,
    )

    // ── Transport and control buttons ────────────────────────────────────────

    @Test
    fun previousRestartsTheFirstTrackWhileItPlays() = withEngine { engine, i18n ->
        var presses = 0
        composeRule.setContent {
            Shell(engine, i18n) {
                PlayerTransportControls(playing(track(2)), PlayerActions(onSkipPrevious = { presses += 1 }))
            }
        }
        composeRule.onNodeWithContentDescription("Previous").assertIsEnabled().performClick()
        assertEquals(1, presses)
    }

    @Test
    fun repeatAndTogglesTellTheirState() = withEngine { engine, i18n ->
        var state by mutableStateOf(playing(track(2)).copy(repeatMode = RepeatMode.ONE))
        composeRule.setContent {
            Shell(engine, i18n) { FullPlayerSheet(state, PlayerActions(), onDismiss = {}) }
        }
        composeRule.onNodeWithContentDescription("Repeat").assert(hasStateDescription("One"))
        composeRule.onNodeWithContentDescription("Ambient Sounds").assertIsNotSelected()
        state = state.copy(
            repeatMode = RepeatMode.OFF,
            ambient = state.ambient.copy(
                sound = AmbientSound.RAIN,
                isEnabled = true,
            ),
        )
        composeRule.waitForIdle()
        composeRule.onNodeWithContentDescription("Repeat").assert(hasStateDescription("Off"))
        composeRule.onNodeWithContentDescription("Ambient Sounds").assertIsSelected()
    }

    @Test
    fun followAlongWithoutTimingsExplainsItself() = withEngine { engine, i18n ->
        composeRule.setContent {
            Shell(engine, i18n) { FullPlayerSheet(playing(track(2)), PlayerActions(), onDismiss = {}) }
        }
        composeRule.onNodeWithContentDescription("Follow along").assertIsNotSelected().performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Verse-by-verse playback is not supported", substring = true).assertIsDisplayed()
    }

    @Test
    fun theSleepSheetMarksNothingBetweenTwoLengths() = withEngine { engine, i18n ->
        var timer by mutableStateOf(SleepTimerState(true, 52 * 60_000L, durationMinutes = 60))
        composeRule.setContent {
            Shell(engine, i18n) { SleepTimerSheet(timer, onChoice = {}, onDismiss = {}) }
        }
        composeRule.onNodeWithText("60 min").assertIsNotSelected()
        timer = timer.copy(remainingMs = 46 * 60_000L, selectedOptionKey = "45")
        composeRule.waitForIdle()
        composeRule.onNodeWithText("45 min").assertIsSelected()
        composeRule.onNodeWithText("60 min").assertIsNotSelected()
    }

    @Test
    fun theSleepMenuTicksNothingBetweenTwoLengths() = withEngine { engine, i18n ->
        val timer = SleepTimerState(true, 52 * 60_000L, durationMinutes = 60)
        composeRule.setContent {
            Shell(engine, i18n) {
                SleepTimerMenu(timer, LanguageCode.EN, onChoice = {}) { open ->
                    Text("Open timer", modifier = Modifier.clickable(onClick = open))
                }
            }
        }
        composeRule.onNodeWithText("Open timer").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("60 min").assertExists()
        assertEquals(0, composeRule.onAllNodesWithText("\u2713", useUnmergedTree = true).fetchSemanticsNodes().size)
    }

    @Test
    fun speedLabelsUseTheTranslatedSign() = withEngine(LanguageCode.AR) { _, i18n ->
        val strings = i18n.strings.value
        assertEquals("\u0661\u066B\u0662\u0665\u00D7", PlaybackSpeed.label(1.25f, LanguageCode.AR, strings))
    }

    @Test
    fun repeatOpensOnTheChosenVerseNotTheRunningRange() = withEngine { engine, i18n ->
        composeRule.setContent {
            Shell(engine, i18n) {
                RepeatStudioSheet(
                    surahId = 2,
                    currentAyah = 10,
                    currentRate = 1f,
                    repeatStudio = RepeatStudioUiState(isActive = true, surah = 2, fromAyah = 10, toAyah = 12),
                    activeSource = AudioSourceKind.MAIN,
                    rewayatId = "hafs",
                    mushafRewayah = RewayahId.HAFS,
                    onStart = { _, _ -> },
                    onStop = {},
                    onDismiss = {},
                    seed = RepeatSeed(50, 51),
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("2:50-51", substring = true).assertExists()
    }

    @Test
    fun aQuarterSpeedIsOfferedForTheReadersVersesOnly() = withEngine { engine, i18n ->
        var forReader by mutableStateOf(false)
        composeRule.setContent {
            Shell(engine, i18n) {
                RepeatStudioSheet(
                    surahId = 2,
                    currentAyah = 10,
                    currentRate = 1f,
                    repeatStudio = RepeatStudioUiState(),
                    activeSource = AudioSourceKind.MAIN,
                    rewayatId = "hafs",
                    mushafRewayah = RewayahId.HAFS,
                    onStart = { _, _ -> },
                    onStop = {},
                    onDismiss = {},
                    offersQuarterSpeed = forReader,
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("0.5x").assertExists()
        composeRule.onNodeWithText("0.25x").assertDoesNotExist()

        forReader = true
        composeRule.waitForIdle()
        composeRule.onNodeWithText("0.25x").assertExists()
    }

    @Test
    fun repeatSettingsStayWithTheSurahTheyWereOpenedFor() = withEngine { engine, i18n ->
        val calls = mutableListOf<String>()
        var state by mutableStateOf(playing(track(111), track(110), index = 0).copy(isFollowAlongAvailable = true))
        composeRule.setContent {
            Shell(engine, i18n) {
                FullPlayerSheet(
                    state = state,
                    actions = PlayerActions(
                        onSelectQueueItem = { calls += "select $it" },
                        onStartRepeatStudio = { request, _ -> calls += "repeat ${request.surah}" },
                    ),
                    onDismiss = {},
                )
            }
        }
        composeRule.waitForIdle()
        composeRule.onNodeWithContentDescription("Repeat").performTouchInput { longClick() }
        composeRule.waitForIdle()
        composeRule.onNodeWithText("111:1", substring = true).assertExists()

        // The next surah begins while the sheet is open.
        state = playing(track(111), track(110), index = 1).copy(isFollowAlongAvailable = true)
        composeRule.waitForIdle()
        composeRule.onNodeWithText("111:1", substring = true).assertExists()
        composeRule.onNodeWithText("Start").performClick()
        composeRule.waitForIdle()
        assertEquals(listOf("select 0", "repeat 111"), calls)
    }

    private fun assertRepeatExplainsItself(openRepeat: () -> Unit) = withEngine { engine, i18n ->
        composeRule.setContent {
            Shell(engine, i18n) { FullPlayerSheet(playing(track(2)), PlayerActions(), onDismiss = {}) }
        }
        composeRule.waitForIdle()
        openRepeat()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Start").assertDoesNotExist()
        composeRule.onNodeWithText("Verse-by-verse playback is not supported", substring = true).assertIsDisplayed()
    }

    @Test
    fun repeatWithoutVerseTimingsExplainsItself() = assertRepeatExplainsItself {
        composeRule.onNodeWithContentDescription("Repeat").performTouchInput { longClick() }
    }

    @Test
    fun repeatWithoutVerseTimingsExplainsItselfFromTheOptions() = assertRepeatExplainsItself {
        chooseOption("Repeat Settings")
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w800dp-h1280dp-xhdpi")
    fun repeatWithoutVerseTimingsExplainsItselfOnATablet() = assertRepeatExplainsItself {
        composeRule.onNodeWithContentDescription("Repeat").performTouchInput { longClick() }
    }

    @Test
    fun theTextAboutASurahStaysWhenTheNextOneBegins() = withEngine { engine, i18n ->
        var state by mutableStateOf(playing(track(111), track(110), index = 0))
        composeRule.setContent {
            Shell(engine, i18n) { FullPlayerSheet(state, PlayerActions(), onDismiss = {}) }
        }
        composeRule.waitForIdle()
        chooseOption("Learn About Surah")
        composeRule.onNodeWithText("About Al-Masad").assertExists()

        state = playing(track(111), track(110), index = 1)
        composeRule.waitForIdle()
        composeRule.onNodeWithText("About Al-Masad").assertExists()
        composeRule.onNodeWithText("About An-Nasr").assertDoesNotExist()
    }

    // ── Mini player and dock ─────────────────────────────────────────────────

    @Test
    @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun largeTextIsNotCutInTheMiniPlayer() = assertMiniPlayerShowsBothLines(LanguageCode.EN)

    @Test
    @Config(qualifiers = "w360dp-h640dp-xhdpi")
    fun largeArabicTextIsNotCutInTheMiniPlayer() = assertMiniPlayerShowsBothLines(LanguageCode.AR)

    private fun assertMiniPlayerShowsBothLines(shown: LanguageCode) = withEngine(shown) { engine, i18n ->
        var fontScale by mutableStateOf(1f)
        val (title, artist) = if (shown == LanguageCode.AR) "\u0627\u0644\u0643\u0647\u0641" to "\u0645\u0634\u0627\u0631\u064A" else "Al-Kahf" to "Mishary Alafasi"
        composeRule.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, fontScale)) {
                Shell(engine, i18n) {
                    MiniPlayerBar(state = MiniPlayerState(isVisible = true, title = title, artist = artist), actions = PlayerActions())
                }
            }
        }
        for (scale in listOf(1f, 1.3f, 1.5f, 2f)) {
            fontScale = scale
            composeRule.waitForIdle()
            for (line in listOf(title, artist)) {
                val text = composeRule.onNodeWithText(line, useUnmergedTree = true)
                val layouts = mutableListOf<TextLayoutResult>()
                text.performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
                val needed = layouts.single().getLineBottom(0)
                val shownHeight = text.fetchSemanticsNode().boundsInRoot.height
                assertTrue("$line at $scale: $shownHeight of $needed", shownHeight >= needed - 1f)
            }
        }
    }

    @Test
    fun aStalledStreamShowsProgressAndStillPauses() = withEngine { engine, i18n ->
        val stalled = MiniPlayerState(isVisible = true, title = "Al-Baqarah", artist = "Reciter", isBuffering = true)
        var docked by mutableStateOf(false)
        var presses = 0
        val actions = PlayerActions(onTogglePlayPause = { presses += 1 })
        composeRule.setContent {
            Shell(engine, i18n) {
                if (docked) {
                    TabletDockedPlayer(state = stalled, actions = actions, labelled = false)
                } else {
                    MiniPlayerBar(state = stalled, actions = actions)
                }
            }
        }
        listOf(false, true).forEachIndexed { index, isDocked ->
            docked = isDocked
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Pause")
                .assert(hasProgressBarRangeInfo(ProgressBarRangeInfo.Indeterminate))
                .performClick()
            assertEquals(index + 1, presses)
            composeRule.onNodeWithContentDescription("Al-Baqarah, Reciter").assert(
                SemanticsMatcher("opens the full player") {
                    it.config.getOrNull(SemanticsActions.OnClick)?.label == "Opens the full player"
                },
            )
        }
    }

    // ── Queue ────────────────────────────────────────────────────────────────

    @Test
    fun theCurrentRowRestartsOnlyAfterTheQueueEnded() = withEngine { engine, i18n ->
        val selected = mutableListOf<Int>()
        var state by mutableStateOf(playing(track(1), track(2), track(3), index = 1))
        composeRule.setContent {
            Shell(engine, i18n) {
                PlayerQueueList(state, PlayerActions(onSelectQueueItem = { selected += it }), PaddingValues())
            }
        }
        composeRule.onNodeWithTag("player_queue_row_1").assertHasNoClickAction()
        composeRule.onNodeWithTag("player_queue_row_2").performClick()
        state = state.copy(status = PlaybackStatus.ENDED)
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("player_queue_row_1").assertHasClickAction().performClick()
        assertEquals(listOf(2, 1), selected)
    }

    // @ai-start
    /** The tags stood behind the name on one line, and a long name pushed them out. */
    @Test
    @Config(qualifiers = "w320dp-h640dp-xhdpi")
    fun aLongReciterNameDoesNotCutOffThePlayingRowsTags() = withEngine { engine, i18n ->
        val long = track(1).copy(
            artist = "Mahmoud Khalil Al-Hussary and His Students",
            subtitle = "Warsh",
            rewayahId = "warsh",
        )
        composeRule.setContent {
            Shell(engine, i18n) { PlayerQueueList(playing(long, track(2)), PlayerActions(), PaddingValues()) }
        }
        composeRule.waitForIdle()
        val row = composeRule.onNodeWithTag("player_queue_row_0").getUnclippedBoundsInRoot()
        val lines = composeRule.onAllNodes(hasAnyAncestor(hasTestTag("player_queue_row_0")), useUnmergedTree = true)
        val texts = lines.fetchSemanticsNodes().mapNotNull { it.config.getOrNull(SemanticsProperties.Text)?.firstOrNull()?.text }
        assertTrue("$texts", texts.any { it == long.artist })
        val tags = texts.single { it.contains("Warsh") }
        val tagBounds = composeRule.onNodeWithText(tags, useUnmergedTree = true).getUnclippedBoundsInRoot()
        assertTrue("$tagBounds in $row", tagBounds.bottom <= row.bottom && tagBounds.right <= row.right)
    }
    // @ai-end

    @Test
    fun onlyUpNextRowsMoveAndTalkBackCanMoveThem() = withEngine { engine, i18n ->
        val moves = mutableListOf<Pair<Int, Int>>()
        val state = playing(track(1), track(2), track(3), track(4), index = 1)
        composeRule.setContent {
            Shell(engine, i18n) {
                PlayerQueueList(state, PlayerActions(onMoveQueueItem = { a, b -> moves += a to b }), PaddingValues())
            }
        }
        composeRule.onNodeWithTag("player_queue_handle_0", useUnmergedTree = true).assertDoesNotExist()
        composeRule.onNodeWithTag("player_queue_handle_1", useUnmergedTree = true).assertDoesNotExist()
        composeRule.onNodeWithTag("player_queue_handle_2", useUnmergedTree = true).assertExists()
        fun actionsOf(row: Int) = composeRule.onNodeWithTag("player_queue_row_$row").fetchSemanticsNode()
            .config.getOrNull(SemanticsActions.CustomActions).orEmpty()
        assertEquals(listOf("Move down"), actionsOf(2).map { it.label })
        val up = actionsOf(3).single()
        assertEquals("Move up", up.label)
        composeRule.runOnUiThread { up.action() }
        assertEquals(listOf(3 to 2), moves)
    }

    @Test
    fun touchingTheHandleNeitherPlaysTheRowNorOpensItsMenu() = withEngine { engine, i18n ->
        val selected = mutableListOf<Int>()
        val moves = mutableListOf<Pair<Int, Int>>()
        val actions = PlayerActions(onSelectQueueItem = { selected += it }, onMoveQueueItem = { a, b -> moves += a to b })
        composeRule.setContent {
            Shell(engine, i18n) {
                PlayerQueueList(playing(track(1), track(2), track(3)), actions, PaddingValues(), isTablet = true)
            }
        }
        composeRule.waitForIdle()
        // A lifted row keeps asking for frames.
        composeRule.mainClock.autoAdvance = false
        val handle = composeRule.onNodeWithTag("player_queue_handle_1", useUnmergedTree = true)
        handle.performTouchInput { down(center); up() }
        composeRule.mainClock.advanceTimeBy(500L)
        assertEquals(emptyList<Int>(), selected)

        handle.performTouchInput { down(center) }
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.onNodeWithTag("bayaan_dropdown_item_play_next").assertDoesNotExist()
        composeRule.onNodeWithTag("bayaan_dropdown_item_play_now").assertDoesNotExist()
        handle.performTouchInput { up() }
        composeRule.mainClock.advanceTimeBy(500L)
        assertEquals(emptyList<Int>(), selected)
        assertEquals(emptyList<Pair<Int, Int>>(), moves)
    }

    @Test
    fun theCallerLearnsWhetherTheQueueIsShown() = withEngine { engine, i18n ->
        var isQueueShown by mutableStateOf(false)
        composeRule.setContent {
            Shell(engine, i18n) {
                FullPlayerSheet(
                    playing(track(2)),
                    PlayerActions(),
                    onDismiss = {},
                    startWithQueue = isQueueShown,
                    onQueueShownChange = { isQueueShown = it },
                )
            }
        }
        composeRule.waitForIdle()
        assertFalse(isQueueShown)
        composeRule.onNodeWithContentDescription("Queue").performClick()
        composeRule.waitForIdle()
        assertTrue(isQueueShown)
        composeRule.onNodeWithTag("player_queue_row_0").assertExists()
        composeRule.onNodeWithContentDescription("Queue").performClick()
        composeRule.waitForIdle()
        assertFalse(isQueueShown)
        composeRule.onNodeWithTag("player_queue_row_0").assertDoesNotExist()
    }

    @Test
    fun rowsNumberTheSurahAndUseTheAppLanguage() = withEngine(LanguageCode.AR) { engine, i18n ->
        composeRule.setContent {
            Shell(engine, i18n) { PlayerQueueList(playing(track(18)), PlayerActions(), PaddingValues()) }
        }
        composeRule.onNodeWithText("١٨. الكهف", substring = true).assertExists()
    }

    @Test
    fun theTabletQueueShufflesFoldsPlayedAndHasARowMenu() = withEngine { engine, i18n ->
        var shuffles = 0
        val moves = mutableListOf<Pair<Int, Int>>()
        val actions = PlayerActions(onShuffleUpNext = { shuffles += 1 }, onMoveQueueItem = { a, b -> moves += a to b })
        var state by mutableStateOf(playing(track(1), track(2), track(3), track(4), track(5), index = 1))
        composeRule.setContent {
            Shell(engine, i18n) { PlayerQueueList(state, actions, PaddingValues(), isTablet = true) }
        }
        composeRule.onNodeWithTag("player_queue_row_0").assertDoesNotExist()
        composeRule.onNodeWithText("Played (1)").performClick()
        composeRule.onNodeWithTag("player_queue_row_0").assertExists()
        composeRule.onNodeWithText("Shuffle").performClick()
        assertEquals(1, shuffles)
        composeRule.onNodeWithTag("player_queue_row_3").performTouchInput { longClick() }
        composeRule.onNodeWithTag("bayaan_dropdown_item_play_next").performClick()
        assertEquals(listOf(3 to 2), moves)
        state = playing(track(1))
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Nothing up next").assertExists()
        composeRule.onNodeWithText("Shuffle").assertIsNotEnabled()
    }

    // ── Notices ──────────────────────────────────────────────────────────────

    private fun notice(kind: FfiAudioNoticeKind, rewayah: RewayahId? = null, emittedAtMs: Long = 0L) = AudioNotice(
        kind = kind,
        preset = FfiAudioNoticePreset.ERROR,
        title = "Couldn't play this recitation",
        message = "Check your internet connection and try again.",
        rewayah = rewayah,
        dedupeKey = "k",
        emittedAtMs = emittedAtMs,
    )

    @Test
    fun noticesAreInTheAppLanguage() = withEngine(LanguageCode.AR) { _, i18n ->
        val strings = i18n.strings.value
        val failure = playbackNoticeText(notice(FfiAudioNoticeKind.PLAYBACK_FAILURE), false, strings)
        assertEquals("تعذّر تشغيل هذه التلاوة", failure.first)
        FfiAudioNoticeKind.entries.forEach { kind ->
            val (title, message) = playbackNoticeText(notice(kind, RewayahId.WARSH), true, strings)
            assertFalse("$kind: $title", title.any { it in 'a'..'z' })
            assertFalse("$kind: $message", message.orEmpty().any { it in 'a'..'z' })
        }
    }

    @Test
    fun aFailureOfEarlierPlaybackIsDroppedAndNotShown() = withEngine { engine, i18n ->
        var dismissed = 0
        val old = notice(FfiAudioNoticeKind.PLAYBACK_FAILURE, emittedAtMs = System.currentTimeMillis() - 60_000L)
        composeRule.setContent {
            Shell(engine, i18n) {
                PlaybackFailureNotice(
                    state = playing(track(2)).copy(playbackFailureNotice = old, playbackFailureCount = 1),
                    onRetry = {},
                    onDismissFailure = { dismissed += 1 },
                    onDismissNotice = {},
                )
            }
        }
        composeRule.waitForIdle()
        assertEquals(1, dismissed)
        composeRule.onNodeWithText("Couldn't play this recitation").assertDoesNotExist()
    }

    @Test
    fun retryIsOfferedOnlyWhilePlaybackIsInError() = withEngine { engine, i18n ->
        composeRule.mainClock.autoAdvance = false
        var state by mutableStateOf(
            playing(track(2)).copy(
                status = PlaybackStatus.ERROR,
                playbackFailureNotice = notice(FfiAudioNoticeKind.PLAYBACK_FAILURE),
                playbackFailureCount = 1,
            ),
        )
        composeRule.setContent {
            Shell(engine, i18n) {
                PlaybackFailureNotice(state, onRetry = {}, onDismissFailure = {}, onDismissNotice = {})
            }
        }
        composeRule.mainClock.advanceTimeBy(500L)
        composeRule.onNodeWithText("Retry").assertExists()
        composeRule.runOnUiThread {
            state = state.copy(status = PlaybackStatus.PLAYING)
            Snapshot.sendApplyNotifications()
        }
        composeRule.mainClock.advanceTimeBy(500L)
        composeRule.onNodeWithText("Retry").assertDoesNotExist()
    }

    @Test
    fun aNoticeWhoseWordingChangesStillGoesAway() = withEngine { engine, i18n ->
        composeRule.mainClock.autoAdvance = false
        var dismissed = 0
        val state = playing(track(2)).copy(activeNotice = notice(FfiAudioNoticeKind.MUSHAF_UNTRACKED_SURAH))
        composeRule.setContent {
            Shell(engine, i18n) {
                PlaybackFailureNotice(
                    state,
                    onRetry = {},
                    onDismissFailure = {},
                    onDismissNotice = { dismissed += 1 },
                )
            }
        }
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.onNodeWithText("Verse tracking unavailable").assertExists()
        composeRule.runOnUiThread { i18n.setLanguage(LanguageCode.AR) }
        composeRule.waitForIdle()
        composeRule.mainClock.advanceTimeBy(1_000L)
        composeRule.onNodeWithText("تتبّع الآيات غير متاح").assertExists()
        composeRule.mainClock.advanceTimeBy(4_000L)
        composeRule.onNodeWithText("تتبّع الآيات غير متاح").assertDoesNotExist()
        assertEquals(1, dismissed)
    }

    // ── Uploads, love and the reciter ────────────────────────────────────────

    @Test
    fun anUntaggedUploadOffersToEditItsDetails() = withEngine { engine, i18n ->
        engine.engine.upsertUserUpload(
            UserUpload(
                id = "u1",
                localPath = "u1.mp3",
                originalFilename = "lesson.mp3",
                createdAtMs = 1L,
                updatedAtMs = 1L,
            ).toFfi(),
        )
        val shown = mutableStateOf(playing(track(null, id = "upload-u1", reciterId = null)))
        composeRule.setContent {
            Shell(engine, i18n) {
                FullPlayerSheet(
                    shown.value,
                    PlayerActions(),
                    onDismiss = {},
                )
            }
        }
        composeRule.onNodeWithText("Tag this recitation to see surah text and details").assertIsDisplayed()
        composeRule.waitUntil(5_000L) {
            runCatching { composeRule.onNodeWithText("Edit Details").assertExists() }.isSuccess
        }
        composeRule.onNodeWithContentDescription("Love").assertDoesNotExist()

        // The form outlives the recording: the queue may move on while it is filled in.
        composeRule.onNodeWithText("Edit Details").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Save").assertExists()
        shown.value = playing(track(2))
        composeRule.waitForIdle()
        composeRule.onNodeWithText("Save").assertExists()
    }

    /** The track is a snapshot from when it was queued; it stays in the saved queue over a restart too. */
    @Test
    fun anUploadIsShownWithItsTagsAsTheyAreNow() = withEngine { engine, i18n ->
        engine.engine.upsertCustomReciter(FfiCustomReciter("own", "Uncle Yusuf", null, 1L))
        val queued = track(2, id = "upload-u1", reciterId = null).copy(title = "Al-Baqarah", rewayahId = null)
        fun shown(surah: Int?, reciterId: String?): Pair<AudioTrack, PlayerTrackText> {
            engine.engine.upsertUserUpload(
                UserUpload(
                    id = "u1",
                    localPath = "u1.mp3",
                    originalFilename = "u1.mp3",
                    uploadType = if (surah != null) UploadType.SURAH else null,
                    surahNumber = surah,
                    customReciterId = reciterId,
                    createdAtMs = 1L,
                    updatedAtMs = 1L,
                ).toFfi(),
            )
            val details = loadTrackDetails(engine.engine, queued)
            return shownTrack(queued, details) to
                playerTrackText(queued, details, i18n.strings.value, engine.engine)
        }
        val (tagged, text) = shown(18, "own")
        assertEquals(18, tagged.surah)
        assertEquals("own", tagged.reciterId)
        assertEquals("18. Al-Kahf", text.numberedTitle)
        assertEquals("Uncle Yusuf", text.artist)

        val (untagged, plainText) = shown(null, null)
        assertNull("the surah was taken off", untagged.surah)
        assertEquals("u1", plainText.numberedTitle)
        assertEquals("My Recitations", plainText.artist)
        assertEquals("not read yet", queued, shownTrack(queued, details = null))
    }

    @Test
    fun anUploadThatWasNotEditedIsShownAsItWasQueued() = withEngine { engine, _ ->
        engine.engine.upsertCustomReciter(FfiCustomReciter("own", "Uncle Yusuf", null, 1L))
        val base = UserUpload(id = "u1", localPath = "u1.mp3", originalFilename = "u1.mp3", createdAtMs = 1L, updatedAtMs = 1L)
        val tagged = base.copy(uploadType = UploadType.SURAH, surahNumber = 18)
        val uploads = listOf(
            base,
            base.copy(uploadType = UploadType.OTHER, title = "Lesson"),
            tagged,
            tagged.copy(rewayah = "Warsh A'n Nafi'"),
            tagged.copy(rewayah = "Warsh A'n Nafi'", customReciterId = "own"),
            tagged.copy(rewayah = "Something else", reciterId = "left-the-catalogue"),
        )
        for (upload in uploads) {
            engine.engine.upsertUserUpload(upload.toFfi())
            val queued = upload.toAudioTrack(
                filesDir = File("/files"),
                resolvedTitle = upload.displayTitle("Al-Kahf"),
                resolvedSubtitle = "",
                resolvedArtist = "Uncle Yusuf",
                rewayahId = resolveUploadRewayahId(upload.toFfi(), emptyList()),
                artworkUrl = "file:///portrait.png",
            )
            assertEquals("$upload", queued, shownTrack(queued, loadTrackDetails(engine.engine, queued)))
        }
    }

    /** Header, text, menu and repeat all follow the new tag; the verse times are those of the old surah. */
    @Test
    fun anUploadTaggedWhileItPlaysChangesInTheWholePlayer() = withEngine { engine, i18n ->
        fun save(surah: Int?) = engine.engine.upsertUserUpload(
            UserUpload(
                id = "u1",
                localPath = "u1.mp3",
                originalFilename = "lesson.mp3",
                uploadType = if (surah != null) UploadType.SURAH else null,
                surahNumber = surah,
                createdAtMs = 1L,
                updatedAtMs = 1L,
            ).toFfi(),
        )
        save(null)
        val opened = mutableListOf<Int>()
        RustBayaanRepository(nativeEngine = engine, ioDispatcher = Dispatchers.Unconfined).use { repository ->
            composeRule.setContent {
                Shell(engine, i18n, shell = PlayerShell(openSurahInMushaf = { opened += it })) {
                    CompositionLocalProvider(LocalBayaanRepository provides repository) {
                        FullPlayerSheet(playing(track(null, id = "upload-u1", reciterId = null)), PlayerActions(), onDismiss = {})
                    }
                }
            }
            composeRule.onNodeWithText("Tag this recitation to see surah text and details").assertIsDisplayed()
            save(112)
            composeRule.waitUntil(5_000L) {
                composeRule.onAllNodesWithText("Al-Ikhlas").fetchSemanticsNodes().isNotEmpty()
            }
            composeRule.onNodeWithText("Tag this recitation to see surah text and details").assertDoesNotExist()
            chooseOption("Open in mushaf")
            assertEquals(listOf(112), opened)
        }
    }

    @Test
    fun theHeartOnAnUploadLovesTheUpload() = withEngine { engine, i18n ->
        RustBayaanRepository(nativeEngine = engine, ioDispatcher = Dispatchers.Unconfined).use { repository ->
            composeRule.setContent {
                Shell(engine, i18n) {
                    CompositionLocalProvider(LocalBayaanRepository provides repository) {
                        FullPlayerSheet(playing(track(36, id = "upload-u1")), PlayerActions(), onDismiss = {})
                    }
                }
            }
            composeRule.onNodeWithContentDescription("Love").assertIsNotSelected().performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("Love").assertIsSelected()
            val saved = runBlocking { repository.listFavoriteSurahs() }.single()
            assertEquals("u1", saved.userRecitationId)
            assertTrue(saved.rewayatId.isNullOrEmpty())
        }
    }

    private fun chooseOption(label: String) {
        composeRule.onNodeWithContentDescription("More options").performClick()
        composeRule.waitForIdle()
        composeRule.onNodeWithText(label).performScrollTo().performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun anUploadGoesIntoANewPlaylistAsItself() = withEngine { engine, i18n ->
        engine.engine.upsertUserUpload(
            UserUpload(
                id = "u1",
                localPath = "u1.mp3",
                originalFilename = "lesson.mp3",
                uploadType = UploadType.SURAH,
                surahNumber = 36,
                reciterId = "r",
                createdAtMs = 1L,
                updatedAtMs = 1L,
            ).toFfi(),
        )
        composeRule.setContent {
            Shell(engine, i18n) {
                FullPlayerSheet(playing(track(36, id = "upload-u1")), PlayerActions(), onDismiss = {})
            }
        }
        composeRule.waitForIdle()
        chooseOption("Add to Collection")
        composeRule.onNodeWithTag("playlist_picker_name").performTextReplacement("Lessons")
        composeRule.onNodeWithTag("playlist_picker_create").performClick()
        composeRule.waitUntil(10_000L) {
            composeRule.waitForIdle()
            engine.engine.listPlaylists().singleOrNull()?.itemCount == 1u
        }
        val saved = engine.engine.listPlaylistTracks(engine.engine.listPlaylists().single().id).single()
        assertEquals("u1", saved.userRecitationId)
        assertTrue(saved.rewayatId.isNullOrEmpty())
    }

    @Test
    fun theOpenOptionsStayWithTheirRecordingWhenTheNextOneBegins() = withEngine { engine, i18n ->
        RustBayaanRepository(nativeEngine = engine, ioDispatcher = Dispatchers.Unconfined).use { repository ->
            var state by mutableStateOf(playing(track(111), track(110), index = 0).copy(activeVerseKey = VerseKey(111, 3)))
            val opened = mutableListOf<Pair<Int, Int>>()
            composeRule.setContent {
                Shell(engine, i18n, repository = repository) {
                    FullPlayerSheet(
                        state,
                        PlayerActions(onJumpToMushaf = { surah, ayah -> opened += surah to ayah }),
                        onDismiss = {},
                    )
                }
            }
            composeRule.waitForIdle()
            composeRule.onNodeWithContentDescription("More options").performClick()
            composeRule.waitForIdle()
            state = playing(track(111), track(110), index = 1).copy(activeVerseKey = VerseKey(110, 2))
            composeRule.waitForIdle()

            composeRule.onNodeWithText("Add to Loved").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf(111), runBlocking { repository.listFavoriteSurahs() }.map { it.surahNumber.toInt() })
            composeRule.onNodeWithText("Remove from Loved").assertExists()

            // The verse is one of the surah that plays now.
            composeRule.onNodeWithText("Open in mushaf").performClick()
            composeRule.waitForIdle()
            assertEquals(listOf(111 to 1), opened)

            chooseOption("Learn About Surah")
            composeRule.onNodeWithText("About An-Nasr").assertExists()
        }
    }

    @Test
    fun openInMushafLightsNoVerseWhenNoneIsRecited() = withEngine { engine, i18n ->
        val surahs = mutableListOf<Int>()
        val verses = mutableListOf<Pair<Int, Int>>()
        val state = mutableStateOf(playing(track(2)).copy(activeVerseKey = null))
        composeRule.setContent {
            Shell(engine, i18n, shell = PlayerShell(openSurahInMushaf = { surahs += it })) {
                FullPlayerSheet(
                    state.value,
                    PlayerActions(onJumpToMushaf = { surah, ayah -> verses += surah to ayah }),
                    onDismiss = {},
                )
            }
        }
        fun openInMushaf() {
            composeRule.onNodeWithContentDescription("More options").performClick()
            composeRule.waitForIdle()
            composeRule.onNodeWithText("Open in mushaf").performClick()
            composeRule.waitForIdle()
        }
        openInMushaf()
        assertEquals(listOf(2), surahs)
        assertTrue(verses.isEmpty())

        state.value = state.value.copy(activeVerseKey = VerseKey(2, 5))
        composeRule.waitForIdle()
        openInMushaf()
        assertEquals(listOf(2), surahs)
        assertEquals(listOf(2 to 5), verses)
    }

    @Test
    fun theTrackRowOpensTheReciterAndClosesThePlayer() = withEngine { engine, i18n ->
        val opened = mutableListOf<String>()
        var dismissals = 0
        composeRule.setContent {
            Shell(engine, i18n, shell = PlayerShell(openReciter = { opened += it })) {
                FullPlayerSheet(playing(track(2)), PlayerActions(), onDismiss = { dismissals += 1 })
            }
        }
        composeRule.onNodeWithTag("player_track_reciter").performClick()
        assertEquals(listOf("r"), opened)
        assertEquals(1, dismissals)
    }

    // ── The surface itself ───────────────────────────────────────────────────

    @Test
    fun touchesDoNotReachTheScreenBehind() = withEngine { engine, i18n ->
        var behind = 0
        composeRule.setContent {
            Shell(engine, i18n) {
                Box(Modifier.fillMaxSize()) {
                    Box(Modifier.fillMaxSize().clickable { behind += 1 })
                    FullPlayerSheet(
                        playing(track(null, id = "adhkar-1", reciterId = null)),
                        PlayerActions(),
                        onDismiss = {},
                    )
                }
            }
        }
        composeRule.onNodeWithTag("player_surface").performTouchInput { down(center); up() }
        assertEquals(0, behind)
    }

    @Test
    fun draggingTheHeaderDownClosesThePlayer() = withEngine { engine, i18n ->
        var dismissals = 0
        composeRule.setContent {
            Shell(engine, i18n) {
                FullPlayerSheet(playing(track(2)), PlayerActions(), onDismiss = { dismissals += 1 })
            }
        }
        composeRule.onNodeWithTag("player_header").performTouchInput {
            swipeDown(startY = centerY, endY = centerY + 1_600f, durationMillis = 200L)
        }
        composeRule.waitForIdle()
        assertEquals(1, dismissals)
    }

    @Test
    fun thePlayerClosesWhenNothingIsLoaded() = withEngine { engine, i18n ->
        var dismissals = 0
        composeRule.setContent {
            Shell(engine, i18n) { FullPlayerSheet(PlayerUiState(), PlayerActions(), onDismiss = { dismissals += 1 }) }
        }
        composeRule.waitForIdle()
        assertEquals(1, dismissals)
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w800dp-h1280dp-xhdpi")
    fun aPortraitTabletKeepsItsControlsAndHasPanes() = withEngine { engine, i18n ->
        composeRule.setContent {
            Shell(engine, i18n) { FullPlayerSheet(playing(track(2)), PlayerActions(), onDismiss = {}) }
        }
        composeRule.onNodeWithTag("player_pane_reciters").assertExists()
        composeRule.onNodeWithTag("player_pane_queue").performClick().assertIsSelected()
        composeRule.onNodeWithTag("player_queue_row_0").assertExists()
        composeRule.onNodeWithTag("player_pane_text").performClick().assertIsSelected()
        assertTrue(
            composeRule.onNodeWithTag("player_transport_card").fetchSemanticsNode().boundsInRoot.width <=
                with(composeRule.density) { ReadingColumnMaxWidth.toPx() } + 1f,
        )
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun aWideTabletHasANowPlayingColumnBesideThePane() = withEngine { engine, i18n ->
        var dismissals = 0
        composeRule.setContent {
            Shell(engine, i18n) { FullPlayerSheet(playing(track(2)), PlayerActions(), onDismiss = { dismissals += 1 }) }
        }
        composeRule.onNodeWithTag("player_header").assertDoesNotExist()
        composeRule.onNodeWithTag("player_transport_card").assertDoesNotExist()
        val column = composeRule.onNodeWithTag("player_now_playing_column").fetchSemanticsNode().boundsInRoot
        fun dp(value: Int) = with(composeRule.density) { value.dp.toPx() }
        assertEquals("40% of the window", dp(512), column.width, 1f)
        val art = composeRule.onNodeWithTag("player_artwork").assertIsNamed().fetchSemanticsNode().boundsInRoot
        assertTrue("large artwork in the column", art.width > dp(300) && art.right <= column.right)
        for (label in listOf("Close player", "Previous", "Next", "Repeat", "Sleep Timer", "Ambient Sounds")) {
            val button = composeRule.onNodeWithContentDescription(label).assertIsDisplayed().fetchSemanticsNode().boundsInRoot
            assertTrue("$label is in the column", button.right <= column.right)
        }

        // The reading tools belong to the text.
        composeRule.onNodeWithContentDescription("Follow along").assertIsDisplayed()
        composeRule.onNodeWithTag("player_pane_queue").performClick()
        composeRule.onNodeWithContentDescription("Follow along").assertDoesNotExist()
        composeRule.onNodeWithContentDescription("Display options").assertDoesNotExist()
        composeRule.onNodeWithContentDescription("Close player").performClick()
        assertEquals(1, dismissals)
    }

    @Test
    fun tabletSizesAreThoseOfTheOriginal() {
        assertEquals(listOf(24.dp, 32.dp, 40.dp), listOf(899.dp, 900.dp, 1280.dp).map(::tabletPageMargin))
        assertEquals(listOf(380.dp, 512.dp, 520.dp), listOf(900.dp, 1280.dp, 1600.dp).map(::nowPlayingColumnWidth))
        assertEquals(380.dp, nowPlayingArtSize(512.dp, 40.dp, 800.dp))
        assertEquals("never over 420", 420.dp, nowPlayingArtSize(520.dp, 40.dp, 1200.dp))
        assertEquals("nor below nothing", 0.dp, nowPlayingArtSize(380.dp, 32.dp, 400.dp))
    }
}
