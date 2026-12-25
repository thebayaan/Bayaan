// @ai-generated
package com.bayaan.nativeapp.ui.navigation

import android.app.Application
import androidx.activity.ComponentActivity
import androidx.compose.runtime.Composer
import androidx.compose.runtime.CompositionTracer
import androidx.compose.runtime.InternalComposeTracingApi
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.navigation.NavHostController
import androidx.navigation.compose.rememberNavController
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.createMainThreadAndroidComposeRule
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.ui.adhkar.AdhkarScreen
import com.bayaan.nativeapp.ui.browse.BrowseAllSurahsScreen
import com.bayaan.nativeapp.ui.collection.CollectionScreen
import com.bayaan.nativeapp.ui.home.HomeScreen
import com.bayaan.nativeapp.ui.home.UniFfiHomeFeedEngine
import com.bayaan.nativeapp.ui.mushaf.MushafScreen
import com.bayaan.nativeapp.ui.reciters.ReciterDetailScreen
import com.bayaan.nativeapp.ui.reciters.ReciterUiTestShell
import com.bayaan.nativeapp.ui.surahs.SurahsScreen
import com.bayaan.nativeapp.ui.uploads.UploadsScreen
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/**
 * What is composed again while a surah plays and nobody touches anything. The player tells its position
 * twenty times a second, so only what shows the position may follow it.
 */
@OptIn(InternalComposeTracingApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class PlaybackTickRecompositionTest {

    @Rule
    @JvmField
    val tempFolder: TemporaryFolder = TemporaryFolder()

    @Rule
    @JvmField
    val composeRule = createMainThreadAndroidComposeRule<ComponentActivity>()

    /** Counts every composable function that runs, by the name the compiler gives it. */
    private class CountingTracer : CompositionTracer {
        val runs = LinkedHashMap<String, Int>()

        @Volatile
        var isCounting = false

        override fun isTraceInProgress() = isCounting
        override fun traceEventStart(key: Int, dirty1: Int, dirty2: Int, info: String) {
            if (isCounting) runs.merge(info.substringBefore(" ("), 1, Int::plus)
        }
        override fun traceEventEnd() = Unit
    }

    private class PlayingBridge(state: PlayerUiState) : PlayerBridge {
        override val uiState = MutableStateFlow(state)
        override val miniPlayerState = MutableStateFlow(state.miniPlayer)
        override val activeVerseKey: StateFlow<VerseKey?> = MutableStateFlow(null)
        override fun dispatch(command: AudioCommand) = Unit

        fun moveOn() {
            val next = uiState.value.positionMs + TICK_MS
            val state = uiState.value
            uiState.value = state.copy(positionMs = next, miniPlayer = state.miniPlayer.copy(positionMs = next))
            miniPlayerState.value = uiState.value.miniPlayer
        }

        /** The reciter comes to the next word of a verse the player follows. */
        fun nextWord() {
            val state = uiState.value
            uiState.value = state.copy(
                activeWordPosition = (state.activeWordPosition ?: 0) % 8 + 1,
            )
        }
    }

    private val tracer = CountingTracer()
    private lateinit var nav: NavHostController
    private var link by mutableStateOf<DeepLinkTarget?>(null)

    private val track = AudioTrack(
        id = "surah:alafasy:hafs:2",
        source = AudioSourceKind.MAIN,
        title = "Al-Baqarah",
        subtitle = "Hafs",
        artist = "Mishary Alafasi",
        url = "https://example.com/002.mp3",
        durationMs = 7_000_000L,
        surah = 2,
    )

    private val playing = PlayerUiState(
        activeSource = AudioSourceKind.MAIN,
        activeChannel = FfiAudioChannel.MAIN,
        status = PlaybackStatus.PLAYING,
        currentTrack = track,
        queue = listOf(track),
        queueIndex = 0,
        positionMs = 60_000L,
        durationMs = 7_000_000L,
        isFollowAlongAvailable = true,
        activeVerseKey = VerseKey(2, 3),
        miniPlayer = MiniPlayerState(
            isVisible = true,
            source = AudioSourceKind.MAIN,
            title = track.title,
            artist = track.artist,
            isPlaying = true,
            positionMs = 60_000L,
            durationMs = 7_000_000L,
        ),
    )

    @After
    fun stopCounting() {
        tracer.isCounting = false
    }

    private fun ReciterUiTestShell.slots(reciterId: String) = BayaanScreenSlots(
        home = { scope ->
            HomeScreen(
                repository = scope.repository,
                playerBridge = scope.playerBridge,
                onOpenMushafPage = {},
                onOpenVerse = {},
                onOpenAdhkar = {},
                onOpenSurahs = {},
                homeEngine = UniFfiHomeFeedEngine(engine),
                animateHeroMosaic = false,
            )
        },
        surahs = { scope ->
            SurahsScreen(scope.repository, scope.playerBridge, onOpenSurah = {}, engine = engine)
        },
        browseSurahs = { scope ->
            BrowseAllSurahsScreen(scope.repository, scope.playerBridge, onBack = {}, engine = engine)
        },
        collection = { scope ->
            CollectionScreen(
                repository = scope.repository,
                onOpenVerse = {},
                onOpenPage = {},
                playerBridge = scope.playerBridge,
            )
        },
        reciterDetail = { scope, _ ->
            ReciterDetailScreen(scope.repository, scope.playerBridge, reciterId, onBack = {}, engine = engine)
        },
        mushaf = { scope, args ->
            MushafScreen(
                initialPage = args.page,
                initialHighlightedVerse = null,
                repository = scope.repository,
                playerBridge = scope.playerBridge,
                onNavigateBack = {},
            )
        },
        adhkar = { scope, args ->
            AdhkarScreen(
                repository = scope.repository,
                playerBridge = scope.playerBridge,
                onNavigateBack = {},
                initialCategoryId = args.categoryId,
                initialDhikrId = args.dhikrId,
            )
        },
        uploads = { scope, _ -> UploadsScreen(scope.playerBridge, onBack = {}) },
    )

    /** How often each function runs in [TICKS] ticks, once [route] has come to rest. */
    private fun count(route: String?, step: () -> Unit): Map<String, Int> {
        if (route != null) composeRule.runOnUiThread { nav.navigate(route) }
        repeat(20) {
            composeRule.waitForIdle()
            Thread.sleep(50)
        }
        tracer.runs.clear()
        tracer.isCounting = true
        repeat(TICKS) {
            composeRule.runOnUiThread(step)
            composeRule.waitForIdle()
        }
        tracer.isCounting = false
        return tracer.runs.toMap()
    }

    private fun show(shell: ReciterUiTestShell, reciterId: String, bridge: PlayingBridge) {
        Composer.setTracer(tracer)
        composeRule.setContent {
            nav = rememberNavController()
            shell.Content {
                BayaanNavHost(
                    repository = shell.session.repository,
                    playerBridge = bridge,
                    onLanguageChanged = {},
                    navController = nav,
                    screens = shell.slots(reciterId),
                    pendingDeepLink = link,
                    onDeepLinkConsumed = { link = null },
                    enableColdMushafRestore = false,
                )
            }
        }
    }

    @Test
    fun theCardOnHomeFollowsThePositionOnlyWhileItIsSeen() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        val reciter = shell.engine.listRecitersSortedByName(false).first { it.rewayat.isNotEmpty() }
        val rewayat = reciter.rewayat.first().id
        shell.engine.recordListeningHistory(
            FfiListeningHistoryEntry(
                id = "${reciter.id}:$rewayat:2",
                reciterId = reciter.id,
                rewayatId = rewayat,
                surahNumber = 2u,
                positionMs = 60_000uL,
                durationMs = 60_000uL,
                isUserUpload = false,
                userRecitationId = null,
                titleOverride = null,
                artistOverride = null,
                playCount = 1u,
                updatedAtMs = 1_000L,
            ),
            true,
        )
        val heard = track.copy(id = "${reciter.id}:$rewayat:2", reciterId = reciter.id, rewayahId = rewayat)
        val bridge = PlayingBridge(playing.copy(currentTrack = heard, queue = listOf(heard)))
        show(shell, reciter.id, bridge)
        val card = "com.bayaan.nativeapp.ui.home."
        assertTrue("the card stands still", count(null, bridge::moveOn).keys.any { it.startsWith(card) })

        composeRule.runOnUiThread { link = DeepLinkTarget.OpenPlayer }
        composeRule.waitUntil(10_000L) { composeRule.onAllNodesWithTag("player_surface").fetchSemanticsNodes().isNotEmpty() }
        val covered = count(null, bridge::moveOn).keys.filter { it.startsWith(card) }
        assertTrue("Home goes on behind the player: $covered", covered.isEmpty())
    }

    @Test
    fun aTickReachesOnlyWhatShowsThePosition() = ReciterUiTestShell.use(tempFolder.newFolder()) { shell ->
        shell.engine.setPreference("browseViewMode", "list", 1_000L)
        val reciterId = shell.engine.listRecitersSortedByName(false).first { it.rewayat.isNotEmpty() }.id
        val bridge = PlayingBridge(playing)
        show(shell, reciterId, bridge)
        composeRule.waitUntil(10_000L) { composeRule.onAllNodesWithText("Al-Baqarah").fetchSemanticsNodes().isNotEmpty() }

        val screens = listOf(
            "Home" to BayaanRoutes.HOME,
            "Surahs" to BayaanRoutes.SURAHS,
            "Browse surahs" to BayaanRoutes.BROWSE_SURAHS,
            "Reciter" to BayaanRoutes.reciterDetail(reciterId),
            "Collection" to BayaanRoutes.COLLECTION,
            "Mushaf" to BayaanRoutes.mushaf(3),
            "Adhkar" to BayaanRoutes.adhkar("morning-adhkar"),
            "Uploads" to BayaanRoutes.UPLOADS,
        )
        for ((name, route) in screens) {
            assertEquals("$name follows the position", emptyMap<String, Int>(), count(route, bridge::moveOn))
            assertEquals("$name follows the words", emptyMap<String, Int>(), count(null, bridge::nextWord))
        }

        composeRule.runOnUiThread { link = DeepLinkTarget.OpenPlayer }
        composeRule.waitUntil(10_000L) { composeRule.onAllNodesWithTag("player_surface").fetchSemanticsNodes().isNotEmpty() }
        // One second passes: the two times change once, and nothing around them.
        val player = count(null, bridge::moveOn)
        val ofTheApp = player.filterKeys { it.startsWith("com.bayaan.nativeapp") }
        assertEquals("$player", setOf("com.bayaan.nativeapp.ui.player.PlayerScrubber.<anonymous>"), ofTheApp.keys)
        assertTrue("$player", ofTheApp.values.sum() <= 4)
        assertEquals("the full player follows the words", emptyMap<String, Int>(), count(null, bridge::nextWord))
    }

    private companion object {
        const val TICK_MS = 50L
        const val TICKS = 20
    }
}
