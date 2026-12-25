// @ai-generated
package com.bayaan.nativeapp.ui.surahs

import android.app.Application
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.width
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ApplicationProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTouchInput
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.createMainThreadComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.resolveDefaultReciterPlayback
import com.bayaan.nativeapp.core.BUILT_IN_DEFAULT_RECITER_ID
import com.bayaan.nativeapp.ui.reciters.ReciterUiTestShell
import com.bayaan.nativeapp.ui.reciters.RecordingPlayerBridge
import com.bayaan.nativeapp.ui.reciters.reciterHasSurah
import com.bayaan.nativeapp.ui.reciters.streamHasSurah
import com.bayaan.nativeapp.ui.settings.BayaanSettingsState
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import java.io.File
import java.util.concurrent.CopyOnWriteArrayList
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
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowToast

/** What the Surahs tab plays, against the live Rust catalogue. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class SurahsScreenBehaviorTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadComposeRule()

    private class Fixture(
        val shell: ReciterUiTestShell,
        val player: RecordingPlayerBridge,
        val browsed: List<Int>,
    )

    private fun withShell(block: (ReciterUiTestShell) -> Unit) =
        ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
            shell.engine.setPreference("browseViewMode", "list", 1_000L)
            block(shell)
        }

    private fun ReciterUiTestShell.reciterChoice(askEveryTime: Boolean, selection: String? = null) {
        RustSettingsBridge(session.repository, { engine }, Dispatchers.Unconfined).use { bridge ->
            bridge.update { state ->
                val asked = state.copy(askEveryTime = askEveryTime)
                if (selection == null) asked else asked.copy(defaultReciterSelection = selection)
            }
        }
    }

    private fun ReciterUiTestShell.pickDefaultReciter(id: String) = runBlocking {
        session.repository.updatePreferences { it.copy(reciterId = id) }
    }

    private fun ReciterUiTestShell.showScreen(expected: String = ROW): Fixture {
        val player = RecordingPlayerBridge()
        val browsed = CopyOnWriteArrayList<Int>()
        composeRule.setContent {
            Content {
                SurahsScreen(
                    repository = session.repository,
                    playerBridge = player,
                    onOpenSurah = {},
                    engine = engine,
                    onBrowseRecitersForSurah = { browsed += it.id },
                )
            }
        }
        waitForText(expected)
        return Fixture(this, player, browsed)
    }

    /** Runs the main looper between checks: results arrive there, outside composition. */
    private fun waitFor(condition: () -> Boolean) = composeRule.waitUntil(10_000L) {
        composeRule.waitForIdle()
        condition()
    }

    private fun hasNodeWithText(text: String) =
        composeRule.onAllNodesWithText(text).fetchSemanticsNodes().isNotEmpty()

    private fun waitForText(text: String) = waitFor { hasNodeWithText(text) }

    private fun Fixture.openOptions() {
        composeRule.onNodeWithText(ROW).performTouchInput { longClick() }
        waitForText(shell.strings.get("sheets:options.playNow"))
    }

    private fun Fixture.tapOption(key: String) {
        composeRule.onNodeWithText(shell.strings.get(key)).performScrollTo().performClick()
    }

    private fun Fixture.loadedTrack() =
        (player.commands.first { it is AudioCommand.LoadQueue } as AudioCommand.LoadQueue).tracks.single()

    @Test
    fun playNowAsksForAReciterWhileAskEveryTimeIsOn() = withShell { shell ->
        shell.reciterChoice(askEveryTime = true)
        with(shell.showScreen()) {
            openOptions()
            tapOption("sheets:options.playNow")

            waitForText(shell.strings.get("sheets:selectReciter.title"))
            assertTrue(player.commands.isEmpty())
            assertTrue(browsed.isEmpty())
        }
    }

    @Test
    fun playNowUsesTheDefaultReciter() = withShell { shell ->
        shell.reciterChoice(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT)
        with(shell.showScreen()) {
            openOptions()
            tapOption("sheets:options.playNow")
            waitFor { player.commands.isNotEmpty() }

            assertEquals(1, player.commands.size)
            assertEquals(BUILT_IN_DEFAULT_RECITER_ID, loadedTrack().reciterId)
            assertEquals(2, loadedTrack().surah)
        }
    }

    @Test
    fun playNowPicksARandomReciterWhoHasTheSurah() = withShell { shell ->
        shell.reciterChoice(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_RANDOM)
        with(shell.showScreen()) {
            openOptions()
            tapOption("sheets:options.playNow")
            waitFor { player.commands.isNotEmpty() }

            val track = loadedTrack()
            val stream = shell.engine.getReciter(track.reciterId!!)!!.rewayat.first { it.id == track.rewayahId }
            assertTrue(streamHasSurah(stream, 2))
        }
    }

    @Test
    fun playNowOpensTheReciterBrowserWhenBrowseAllIsChosen() = withShell { shell ->
        shell.reciterChoice(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_BROWSE_ALL)
        with(shell.showScreen()) {
            openOptions()
            tapOption("sheets:options.playNow")
            waitFor { browsed.isNotEmpty() }

            assertEquals(listOf(2), browsed)
            assertTrue(player.commands.isEmpty())
        }
    }

    @Test
    fun theSavedRewayahIsPlayedQueuedAndKeptForTheSheet() = withShell { shell ->
        val reciter = shell.engine.listRecitersSortedByName(false)
            .first { r -> r.rewayat.count { streamHasSurah(it, 2) } >= 2 }
        val saved = reciter.rewayat.filter { streamHasSurah(it, 2) }.last()
        shell.engine.setPreference("reciter_pref:${reciter.id}", saved.id, 1_000L)
        shell.pickDefaultReciter(reciter.id)
        shell.reciterChoice(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT)
        with(shell.showScreen()) {
            openOptions()
            tapOption("sheets:options.playNow")
            waitFor { player.commands.size == 1 }
            openOptions()
            tapOption("player:queue.playNext")
            waitFor { player.commands.size == 2 }
            openOptions()
            tapOption("sheets:options.addToQueue")
            waitFor { player.commands.size == 3 }
            openOptions()
            waitForText(shell.strings.get("sheets:options.addToLoved"))
            tapOption("sheets:options.addToLoved")
            waitFor { shell.engine.listFavoriteSurahs().isNotEmpty() }

            assertEquals(saved.id, loadedTrack().rewayahId)
            assertEquals(saved.id, (player.commands[1] as AudioCommand.PlayNext).track.rewayahId)
            assertEquals(saved.id, (player.commands[2] as AudioCommand.AddToQueue).tracks.single().rewayahId)
            assertEquals(saved.id, shell.engine.listFavoriteSurahs().single().rewayatId)
        }
    }

    @Test
    fun aDefaultReciterWithoutTheSurahIsNeverReplaced() = withShell { shell ->
        val partial = shell.engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, 2) }
        shell.pickDefaultReciter(partial.id)
        shell.reciterChoice(askEveryTime = false, selection = BayaanSettingsState.RECITER_SELECTION_USE_DEFAULT)
        with(shell.showScreen()) {
            openOptions()
            tapOption("sheets:options.addToQueue")
            waitFor { browsed.size == 1 }
            val toast = ShadowToast.getTextOfLatestToast()
            assertTrue("toast names the reciter: $toast", toast.contains(partial.name))
            assertTrue(toast.contains(shell.strings.get("sheets:selectReciter.surahUnavailableHint")))

            openOptions()
            tapOption("player:queue.playNext")
            waitFor { browsed.size == 2 }
            openOptions()
            tapOption("sheets:options.playNow")
            waitFor { browsed.size == 3 }

            openOptions()
            listOf("sheets:options.addToLoved", "sheets:options.addToCollection").forEach {
                assertTrue("$it must not be offered", !hasNodeWithText(shell.strings.get(it)))
            }
            assertEquals(listOf(2, 2, 2), browsed)
            assertTrue(player.commands.isEmpty())
        }
    }

    // @ai-start
    @Test
    fun shareSendsTheRecitationPlayWouldUse() = withShell { shell ->
        val play = resolveDefaultReciterPlayback(shell.engine, "", 2) as SurahPlaybackTarget.Play
        with(shell.showScreen()) {
            openOptions()
            waitForText(shell.strings.get("common:actions.share"))
            tapOption("common:actions.share")
            composeRule.waitForIdle()

            val chooser = shadowOf(ApplicationProvider.getApplicationContext<Application>()).nextStartedActivity
            @Suppress("DEPRECATION")
            val sent = chooser.getParcelableExtra<Intent>(Intent.EXTRA_INTENT)!!.getStringExtra(Intent.EXTRA_TEXT)!!
            val link = "https://app.thebayaan.com/reciter/${play.reciter.slug}/2?rewayah=${play.stream.id}"
            assertTrue("Shared: $sent", sent.endsWith("\n$link"))
        }
    }

    @Test
    fun aSurahTheDefaultReciterHasNotRecordedCannotBeShared() = withShell { shell ->
        val partial = shell.engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, 2) }
        shell.pickDefaultReciter(partial.id)
        with(shell.showScreen()) {
            openOptions()
            // The rows that depend on the reciter arrive off the main thread.
            Thread.sleep(500)
            composeRule.waitForIdle()

            assertFalse(hasNodeWithText(shell.strings.get("common:actions.share")))
        }
    }
    // @ai-end

    @Test
    fun continueListeningKeepsItsReciterAndRewayah() = withShell { shell ->
        val engine = shell.engine
        val reciter = engine.listRecitersSortedByName(false)
            .first { r -> r.rewayat.count { streamHasSurah(it, 2) } >= 2 }
        val heard = reciter.rewayat.filter { streamHasSurah(it, 2) }.last()
        val surah = engine.surah(2u).toAppSurahMeta()
        fun build(reciterId: String, rewayatId: String?) = runBlocking {
            buildReciterSurahTrack(surah, reciterId, rewayatId, engine, shell.session.repository, shell.strings)
        }

        assertEquals(heard.id, build(reciter.id, heard.id)?.rewayahId)
        assertEquals(reciter.id, build(reciter.id, "gone")?.reciterId)
        val partial = engine.listRecitersSortedByName(false).first { !reciterHasSurah(it, 2) }
        assertNull(build(partial.id, null))
    }

    @Test
    fun theListKeepsItsPlaceWhenTheTabComesBack() = withShell { shell ->
        val far = "80. ${shell.engine.surah(80u).name}"
        var shown by mutableStateOf(true)
        composeRule.setContent {
            shell.Content {
                // Navigation disposes the tab under the mushaf and restores its saved state.
                val holder = rememberSaveableStateHolder()
                if (shown) {
                    holder.SaveableStateProvider("surahs") {
                        SurahsScreen(
                            repository = shell.session.repository,
                            playerBridge = RecordingPlayerBridge(),
                            onOpenSurah = {},
                            engine = shell.engine,
                        )
                    }
                }
            }
        }
        waitForText(ROW)
        composeRule.onNode(hasScrollToIndexAction()).performScrollToNode(hasText(far))
        composeRule.onNodeWithText(far).assertIsDisplayed()

        composeRule.runOnIdle { shown = false }
        composeRule.waitForIdle()
        composeRule.runOnIdle { shown = true }
        waitFor { hasNodeWithText(far) || hasNodeWithText(ROW) }

        composeRule.onNodeWithText(far).assertIsDisplayed()
        assertTrue(composeRule.onAllNodesWithTag("surah_controls_view_toggle").fetchSemanticsNodes().isEmpty())
        composeRule.onNodeWithText(ROW).assertDoesNotExist()
    }

    // @ai-start
    private fun track(source: AudioSourceKind, reciterId: String, rewayahId: String?, surah: Int) = AudioTrack(
        id = "$reciterId:$rewayahId:$surah",
        source = source,
        title = "t",
        subtitle = "s",
        artist = "a",
        url = "https://example.invalid/$surah.mp3",
        surah = surah,
        reciterId = reciterId,
        rewayahId = rewayahId,
    )

    private fun entry(reciterId: String, rewayatId: String?, surah: Int = 18) = FfiListeningHistoryEntry(
        id = "hist-$surah",
        reciterId = reciterId,
        rewayatId = rewayatId,
        surahNumber = surah.toUShort(),
        positionMs = 45_000uL,
        durationMs = 300_000uL,
        isUserUpload = false,
        userRecitationId = null,
        titleOverride = null,
        artistOverride = null,
        playCount = 1u,
        updatedAtMs = 2_000L,
    )

    /** A reciter and rewayah with surah 18 and more surahs on both sides of it. */
    private fun ReciterUiTestShell.heardRecitation(): Pair<FfiCatalogReciter, FfiCatalogRewayahStream> =
        engine.listRecitersSortedByName(false).firstNotNullOf { reciter ->
            reciter.rewayat.firstOrNull { stream ->
                listOf(2, 18, 19).all { it.toUShort() in stream.surahList }
            }?.let { reciter to it }
        }

    private fun ReciterUiTestShell.showContinueListening(
        player: RecordingPlayerBridge,
        paneWidthDp: Int? = null,
    ) {
        composeRule.setContent {
            Content {
                Box(modifier = if (paneWidthDp == null) Modifier else Modifier.width(paneWidthDp.dp)) {
                    SurahsScreen(
                        repository = session.repository,
                        playerBridge = player,
                        onOpenSurah = {},
                        engine = engine,
                    )
                }
            }
        }
        waitForText(strings.get("home:hero.continueListening"))
    }

    private fun tapContinueListening(shell: ReciterUiTestShell) =
        composeRule.onNodeWithText(shell.strings.get("home:hero.continueListening")).performClick()

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun continueListeningQueuesTheWholeRewayahFromTheSurah() = withShell { shell ->
        val (reciter, stream) = shell.heardRecitation()
        shell.engine.recordListeningHistory(entry(reciter.id, stream.id), incrementPlays = false)
        val player = RecordingPlayerBridge()
        shell.showContinueListening(player)

        tapContinueListening(shell)
        waitFor { player.commands.any { it is AudioCommand.SeekTo } }

        val load = player.commands[0] as AudioCommand.LoadQueue
        val surahs = stream.surahList.map { it.toInt() }.sorted()
        assertEquals(AudioSourceKind.MAIN, load.source)
        assertEquals(surahs.size, load.tracks.size)
        assertEquals(resumeSurahOrder(surahs, 18), load.tracks.map { it.surah })
        assertTrue(load.tracks.all { it.reciterId == reciter.id && it.rewayahId == stream.id })
        assertEquals(AudioCommand.SeekTo(45_000L), player.commands[1])

        // The main player holds it now: the card only pauses and plays.
        composeRule.waitForIdle()
        tapContinueListening(shell)
        waitFor { player.commands.size == 3 }
        assertEquals(AudioCommand.Pause, player.commands[2])
        composeRule.waitForIdle()
        tapContinueListening(shell)
        waitFor { player.commands.size == 4 }
        assertEquals(AudioCommand.Play, player.commands[3])
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun continueListeningDoesNotResumeTheMushafsAudio() = withShell { shell ->
        val (reciter, stream) = shell.heardRecitation()
        shell.engine.recordListeningHistory(entry(reciter.id, stream.id), incrementPlays = false)
        val ayah = track(AudioSourceKind.MUSHAF, reciter.id, stream.id, 18)
        val delegate = InMemoryPlayerBridge()
        delegate.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(ayah), 0, autoPlay = false))
        val player = RecordingPlayerBridge(delegate)
        shell.showContinueListening(player)

        tapContinueListening(shell)
        waitFor { player.commands.any { it is AudioCommand.SeekTo } }

        assertEquals(AudioSourceKind.MAIN, (player.commands[0] as AudioCommand.LoadQueue).source)
        assertFalse(player.commands.any { it == AudioCommand.Play })
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun continueListeningKeepsAMainQueueThatTheMushafPaused() = withShell { shell ->
        val (reciter, stream) = shell.heardRecitation()
        shell.engine.recordListeningHistory(entry(reciter.id, stream.id), incrementPlays = false)
        val queued = listOf(18, 2).map { track(AudioSourceKind.MAIN, reciter.id, stream.id, it) }
        shell.session.nativeEngine.audioUnifiedDispatch(
            AudioCommand.LoadQueue(AudioSourceKind.MAIN, queued, 0, autoPlay = false),
        )
        val delegate = InMemoryPlayerBridge(PlayerUiState(activeSource = AudioSourceKind.MUSHAF))
        val player = RecordingPlayerBridge(delegate)
        shell.showContinueListening(player)

        tapContinueListening(shell)
        waitFor { player.commands.size >= 3 }

        assertEquals(
            listOf(
                AudioCommand.ActivateSource(AudioSourceKind.MAIN),
                AudioCommand.Play,
                AudioCommand.SeekTo(45_000L),
            ),
            player.commands.toList(),
        )
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w1280dp-h800dp-xhdpi")
    fun continueListeningFollowsWhatIsPlayedWhileTheTabIsOpen() = withShell { shell ->
        val (reciter, stream) = shell.heardRecitation()
        shell.engine.recordListeningHistory(entry(reciter.id, stream.id), incrementPlays = false)
        val delegate = InMemoryPlayerBridge()
        val player = RecordingPlayerBridge(delegate)
        shell.showContinueListening(player)

        // The queue moves on: the player records the next surah.
        delegate.dispatch(
            AudioCommand.LoadQueue(
                AudioSourceKind.MAIN,
                listOf(track(AudioSourceKind.MAIN, reciter.id, stream.id, 19)),
                0,
                autoPlay = true,
            ),
        )
        shell.engine.recordListeningHistory(
            entry(reciter.id, stream.id, surah = 19).copy(updatedAtMs = 3_000L),
            incrementPlays = true,
        )
        val card = hasText(shell.strings.get("home:hero.continueListening"))
        val next = surahDisplayName(shell.engine.surah(19u).toAppSurahMeta(), isRtl = false)
        waitFor { composeRule.onAllNodes(card and hasText(next)).fetchSemanticsNodes().isNotEmpty() }

        tapContinueListening(shell)
        waitFor { player.commands.isNotEmpty() }
        assertEquals(listOf<AudioCommand>(AudioCommand.Pause), player.commands.toList())
    }

    @Test
    fun theCardsBarFollowsThePlayerOnlyWhileItHoldsTheRecitation() {
        val heard = entry("r", "w")
        val playing = PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            currentTrack = track(AudioSourceKind.MAIN, "r", "w", 18),
            positionMs = 90_000L,
            durationMs = 200_000L,
        )

        assertEquals(heard.copy(positionMs = 90_000uL, durationMs = 200_000uL), liveListeningEntry(heard, playing))
        assertEquals(heard, liveListeningEntry(heard, playing.copy(durationMs = 0L)))
        assertEquals(heard, liveListeningEntry(heard, playing.copy(activeSource = AudioSourceKind.MUSHAF)))
    }

    @Test
    @Config(sdk = [34], application = Application::class, qualifiers = "w640dp-h960dp-xhdpi")
    fun aSmallTabletKeepsContinueListeningBesideTheSidebar() = withShell { shell ->
        val (reciter, stream) = shell.heardRecitation()
        shell.engine.recordListeningHistory(entry(reciter.id, stream.id), incrementPlays = false)

        shell.showContinueListening(RecordingPlayerBridge(), paneWidthDp = 552)

        composeRule.onNodeWithText(shell.strings.get("home:hero.continueListening")).assertIsDisplayed()
    }

    @Test
    fun columnsFollowThePaneWidthOnATablet() {
        assertEquals(1, surahGridColumns(isTablet = false, isListView = true, paneWidthDp = 915f))
        assertEquals(2, surahGridColumns(isTablet = false, isListView = false, paneWidthDp = 915f))
        assertEquals(1, surahGridColumns(isTablet = true, isListView = true, paneWidthDp = 585f))
        assertEquals(3, surahGridColumns(isTablet = true, isListView = false, paneWidthDp = 585f))
        assertEquals(3, surahGridColumns(isTablet = true, isListView = true, paneWidthDp = 1192f))
        assertEquals(2, surahGridColumns(isTablet = true, isListView = false, paneWidthDp = 200f))
    }

    @Test
    fun aResumedQueueWrapsRoundFromItsSurah() {
        assertEquals(listOf(18, 19, 1, 2), resumeSurahOrder(listOf(19, 1, 18, 2), 18))
        assertEquals(listOf(18), resumeSurahOrder(listOf(1, 2), 18))
    }

    @Test
    fun onlyTheMainPlayersRecitationCountsAsLoaded() {
        val heard = entry("r", "w")
        fun state(source: AudioSourceKind, rewayahId: String?) = PlayerUiState(
            activeSource = source,
            currentTrack = track(source, "r", rewayahId, 18),
        )

        assertTrue(isListeningEntryLoaded(heard, state(AudioSourceKind.MAIN, "w")))
        assertTrue(isListeningEntryLoaded(heard, state(AudioSourceKind.MAIN, null)))
        assertFalse(isListeningEntryLoaded(heard, state(AudioSourceKind.MAIN, "other")))
        assertFalse(isListeningEntryLoaded(heard, state(AudioSourceKind.MUSHAF, "w")))
        assertFalse(isListeningEntryLoaded(heard, PlayerUiState()))
    }

    /** Records a finished download of surah 2 by the default reciter and returns its file. */
    private fun ReciterUiTestShell.downloadDefaultSurah(): Pair<String, File> {
        val target = resolveDefaultReciterPlayback(engine, "", 2) as SurahPlaybackTarget.Play
        val documents = ApplicationProvider.getApplicationContext<Context>().filesDir
        val spec = engine.downloadPlanSurah(
            reciterId = target.reciter.id,
            rewayatId = target.stream.id,
            surah = 2u,
            docsDir = documents.absolutePath,
        ).specs.first()
        engine.downloadEnqueue(spec)
        val part = File(spec.partPath).apply {
            parentFile?.mkdirs()
            writeText("audio")
        }
        engine.downloadOnCompleted(spec.taskId, part.length().toULong())
        val file = File(spec.finalPath).apply { parentFile?.mkdirs() }
        if (part.exists()) part.renameTo(file)
        assertTrue(file.isFile)
        return target.reciter.id to file
    }

    @Test
    fun cancellingRemoveDownloadKeepsTheFile() = withShell { shell ->
        val (reciterId, file) = shell.downloadDefaultSurah()
        with(shell.showScreen()) {
            openOptions()
            waitForText(shell.strings.get("sheets:downloadOptions.removeTitle"))
            tapOption("sheets:downloadOptions.removeTitle")

            waitForText(shell.strings.get("sheets:downloadOptions.removeMessage"))
            assertTrue(file.isFile)
            composeRule.onNodeWithText(shell.strings.get("common:actions.cancel")).performClick()
            composeRule.waitForIdle()

            assertFalse(hasNodeWithText(shell.strings.get("sheets:downloadOptions.removeMessage")))
            assertEquals(1, shell.engine.downloadsForReciterSorted(reciterId).size)
            assertTrue(file.isFile)
        }
    }
    // @ai-end

    private companion object {
        const val ROW = "2. Al-Baqarah"
    }

    @Test
    fun aNewUserSeesCards() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        shell.showScreen(expected = shell.engine.surah(1u).toAppSurahMeta().name)
        assertFalse("a list row carries the number", hasNodeWithText(ROW))
    }
}
