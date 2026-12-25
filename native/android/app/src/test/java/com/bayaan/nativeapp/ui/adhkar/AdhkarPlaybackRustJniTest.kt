// @ai-generated
package com.bayaan.nativeapp.ui.adhkar

import com.bayaan.core.ffi.FfiAdhkarPlaybackMode
import com.bayaan.core.ffi.FfiAdhkarPlaybackStatus
import com.bayaan.core.ffi.FfiPlayAllButtonState
import com.bayaan.core.models.AudioSourceKind as FfiAudioSourceKind
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.media.AmbientAudioBackend
import com.bayaan.nativeapp.media.AmbientAudioMixer
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.media.NoOpLockScreenSink
import com.bayaan.nativeapp.media.PrimaryPlaybackEngine
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Playing dhikr: Play All, the widget, and the other players. */
class AdhkarPlaybackRustJniTest : AdhkarRustJniTestBase() {

    private object TestNoOpAmbientBackend : AmbientAudioBackend {
        override fun loadAndLoop(uri: String, initialVolume: Float, playWhenReady: Boolean) = Unit
        override fun setVolume(volume: Float) = Unit
        override fun pause() = Unit
        override fun resume() = Unit
        override fun stop() = Unit
        override fun release() = Unit
    }

    private class FakePrimaryPlaybackEngine : PrimaryPlaybackEngine {
        private var listener: PrimaryPlaybackEngine.Listener? = null
        override var currentPositionMs: Long = 0L
        override var durationMs: Long = 30_000L
        override var isPlaying: Boolean = false
        var lastLoadedTrack: AudioTrack? = null
        var stopCount: Int = 0

        override fun loadAndPlay(track: AudioTrack, startPositionMs: Long, autoPlay: Boolean) {
            lastLoadedTrack = track
            currentPositionMs = startPositionMs
            durationMs = 30_000L
            isPlaying = autoPlay
        }

        fun emitReady() {
            listener?.onTrackReady(durationMs)
        }

        override fun pause() {
            isPlaying = false
            listener?.onPlaybackStateChanged(PlaybackStatus.PAUSED, durationMs)
        }

        override fun resume() {
            isPlaying = true
            listener?.onPlaybackStateChanged(PlaybackStatus.PLAYING, durationMs)
        }

        override fun seekTo(positionMs: Long) {
            currentPositionMs = positionMs
        }

        override fun stop() {
            stopCount += 1
            isPlaying = false
            listener?.onPlaybackStateChanged(PlaybackStatus.IDLE, 0L)
        }

        override fun setPlaybackRate(rate: Float) = Unit

        override fun setListener(listener: PrimaryPlaybackEngine.Listener?) {
            this.listener = listener
        }

        override fun release() {
            isPlaying = false
            listener = null
        }

        fun emitTrackEnded() {
            isPlaying = false
            listener?.onTrackEnded()
        }
    }

    @Test
    fun playAllSwipeEndedLoadingRecoverySeekAndPerDhikrRepeatIsolation() = runBlocking {
        val fixedNowMs = 1_760_000_200_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_playback_session"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val backend = RustAdhkarBackend(session.nativeEngine.engine)
            val bridge = RecordingPlayerBridge()
            val store = AdhkarStore(
                backend = backend,
                playerBridge = bridge,
                clockMs = { fixedNowMs },
                ioDispatcher = Dispatchers.Unconfined,
            )
            store.hydrate(LanguageCode.EN, heroSeed = 13L)

            assertEquals(FfiPlayAllButtonState.IDLE, store.playAllButtonState("evening-adhkar"))

            // 1. Start Play-All on evening-adhkar -> dispatches StartAdhkarSession with evening MP3 overrides
            store.pressPlayAll(listId = "evening-adhkar", isSaved = false, artistLabel = "Adhkar")
            val startCmd = bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull()
            assertNotNull("Expected AudioCommand.StartAdhkarSession dispatch", startCmd)
            assertEquals("evening-adhkar", startCmd!!.categoryId)
            assertTrue(startCmd.autoPlay)
            assertTrue(startCmd.items.all { it.track.source == FfiAudioSourceKind.ADHKAR })
            assertTrue(startCmd.items.any { it.track.url.startsWith("adhkar_evening_") })
            assertEquals(FfiAdhkarPlaybackMode.ALL, store.state.value.session?.mode)
            assertEquals(FfiPlayAllButtonState.PLAYING, store.playAllButtonState("evening-adhkar"))

            val firstDhikrId = store.state.value.session!!.items[0].dhikrId
            val secondDhikrId = store.state.value.session!!.items[1].dhikrId
            val thirdDhikrId = store.state.value.session!!.items[2].dhikrId

            // Emit PLAYING on Media3 -> transitions LOADING -> PLAYING
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.ADHKAR,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "adhkar:$firstDhikrId",
                        source = AudioSourceKind.ADHKAR,
                        title = "Evening Adhkar",
                        subtitle = "",
                        artist = "Adhkar",
                        url = "adhkar_evening_1.mp3",
                    ),
                    positionMs = 4_000L,
                    durationMs = 20_000L,
                ),
            )
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.state.value.session?.status)

            // 2. Manual swipe during Play-All MUST dispatch StartAdhkarSession with autoPlay = true for swiped dhikr!
            bridge.commands.clear()
            store.onSwipedTo("evening-adhkar", thirdDhikrId, artistLabel = "Adhkar")
            val swipeCmd = bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull()
            assertNotNull("Swiping during Play-All must dispatch StartAdhkarSession", swipeCmd)
            assertTrue("Swiping while playing must keep autoPlay = true", swipeCmd!!.autoPlay)
            assertEquals(thirdDhikrId, store.state.value.session!!.items[store.state.value.session!!.index.toInt()].dhikrId)

            // Switching directly between two PLAYING tracks keeps playerState.status == PLAYING ->
            // coordinator MUST still deliver PlayStarted without gating on status != prevStatus!
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.ADHKAR,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "adhkar:$thirdDhikrId",
                        source = AudioSourceKind.ADHKAR,
                        title = "Evening Adhkar",
                        subtitle = "",
                        artist = "Adhkar",
                        url = "adhkar_evening_3.mp3",
                    ),
                    positionMs = 500L,
                    durationMs = 20_000L,
                ),
            )
            assertEquals(
                "LOADING -> PLAYING must complete even when Media3 status stayed PLAYING across tracks",
                FfiAdhkarPlaybackStatus.PLAYING,
                store.state.value.session?.status,
            )

            // 3. Natural track completion (PlaybackStatus.ENDED) must emit TrackEnded and advance Play-All!
            bridge.commands.clear()
            bridge.setState(
                bridge.uiState.value.copy(status = PlaybackStatus.ENDED),
            )
            val advanceIndex = store.state.value.session!!.index.toInt()
            assertTrue("TrackEnded during Play-All must advance index past 2, got $advanceIndex", advanceIndex > 2)
            assertNotNull(
                "TrackEnded advancement must dispatch StartAdhkarSession for the next item",
                bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull(),
            )
            val advancedDhikrId = store.state.value.session!!.items[advanceIndex].dhikrId
            bridge.setState(
                PlayerUiState(
                    activeSource = AudioSourceKind.ADHKAR,
                    status = PlaybackStatus.PLAYING,
                    currentTrack = AudioTrack(
                        id = "adhkar:$advancedDhikrId",
                        source = AudioSourceKind.ADHKAR,
                        title = "Evening Adhkar",
                        subtitle = "",
                        artist = "Adhkar",
                        url = "adhkar_evening_4.mp3",
                    ),
                    positionMs = 1_000L,
                    durationMs = 20_000L,
                ),
            )
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.state.value.session?.status)

            // 4. Seek persists PositionSaved; pause + swipe while paused cues with autoPlay = false
            store.seekToMs(8_500L)
            assertEquals(8.5, store.state.value.session!!.positionSec, 0.05)

            bridge.commands.clear()
            store.pressPlayAll(listId = "evening-adhkar", isSaved = false, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.state.value.session?.status)
            assertTrue(bridge.commands.any { it is AudioCommand.Pause })

            bridge.commands.clear()
            store.onSwipedTo("evening-adhkar", secondDhikrId, artistLabel = "Adhkar")
            val pausedSwipeCmd = bridge.commands.filterIsInstance<AudioCommand.StartAdhkarSession>().lastOrNull()
            assertNotNull("Swiping while paused on Adhkar channel must cue target dhikr", pausedSwipeCmd)
            assertFalse("Swiping while paused must set autoPlay = false", pausedSwipeCmd!!.autoPlay)

            // 5. Stop clears session AND removes `adhkar-session-v1` from UserDb!
            store.stopSession()
            assertNull(store.state.value.session)
            assertNull(backend.getPreference(ADHKAR_SESSION_PREF_KEY))

            // 6. Per-dhikr armed repeat isolation (`R1-BLOCKER-2`): arming card B must NOT affect card A or C!
            assertFalse(store.isRepeatActive("evening-adhkar", firstDhikrId))
            assertFalse(store.isRepeatActive("evening-adhkar", secondDhikrId))
            store.toggleRepeat("evening-adhkar", secondDhikrId)
            assertTrue(store.isRepeatActive("evening-adhkar", secondDhikrId))
            assertFalse("Arming repeat on card B must NOT bleed onto card A", store.isRepeatActive("evening-adhkar", firstDhikrId))
            assertFalse("Arming repeat on card B must NOT bleed onto card C", store.isRepeatActive("evening-adhkar", thirdDhikrId))

            // Pressing Play on armed card B transfers loopSingle = true into Rust session & Media3 RepeatMode.ONE
            bridge.commands.clear()
            store.pressCard("evening-adhkar", secondDhikrId, isSaved = false, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackMode.SINGLE, store.state.value.session?.mode)
            assertTrue(store.state.value.session?.loopSingle == true)
            assertTrue(store.isRepeatActive("evening-adhkar", secondDhikrId))
            assertFalse(store.isRepeatActive("evening-adhkar", firstDhikrId))
            assertTrue(bridge.commands.any { it is AudioCommand.SetRepeatMode && it.mode == RepeatMode.ONE })

            // Toggling repeat on active card B turns loopSingle OFF without affecting other cards
            bridge.commands.clear()
            store.toggleRepeat("evening-adhkar", secondDhikrId)
            assertFalse(store.isRepeatActive("evening-adhkar", secondDhikrId))
            assertTrue(bridge.commands.any { it is AudioCommand.SetRepeatMode && it.mode == RepeatMode.OFF })

            store.disposeUiMirror()
        }
    }

    @Test
    fun liveBayaanPlaybackControllerEndToEndAdhkarLifecycleAndQuranTakeover() = runBlocking {
        val fixedNowMs = 1_760_000_400_000L
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("adhkar_live_controller"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val controllerScope = CoroutineScope(SupervisorJob() + Dispatchers.Unconfined)
            try {
                val fakeEngine = FakePrimaryPlaybackEngine()
                val controller = BayaanPlaybackController(
                    repository = session.repository,
                    primaryEngine = fakeEngine,
                    lockScreenSink = NoOpLockScreenSink,
                    ambientMixer = AmbientAudioMixer(
                        backend = TestNoOpAmbientBackend,
                        scope = controllerScope,
                        fadeDurationMs = 0L,
                    ),
                    scope = controllerScope,
                    audioFocusCoordinator = NoOpAudioFocusCoordinator(),
                    ioDispatcher = Dispatchers.Unconfined,
                    clockMs = { fixedNowMs },
                )
                val backend = RustAdhkarBackend(session.nativeEngine.engine)
                val store = AdhkarStore(
                    backend = backend,
                    playerBridge = controller,
                    clockMs = { fixedNowMs },
                    ioDispatcher = Dispatchers.Unconfined,
                )
                store.hydrate(LanguageCode.EN, heroSeed = 21L)

                // Start Play-All on Morning Adhkar via real BayaanPlaybackController
                store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar", localizedListTitle = "Morning Adhkar")
                fakeEngine.emitReady()
                assertEquals(AudioSourceKind.ADHKAR, controller.uiState.value.activeSource)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.state.value.session?.status)
                assertTrue(store.coordinator.isSessionActivelyPlaying())

                // Home summary must strip `adhkar:` prefix and localize title cleanly for Arabic RTL
                val arSummary = store.coordinator.activeSummaryForHome(isRtl = true, savedLabel = "المحفوظة")
                assertNotNull(arSummary)
                assertFalse("Home summary dhikrId must never include adhkar: prefix", arSummary!!.dhikrId.startsWith("adhkar:"))
                assertTrue("Arabic Home summary must use Arabic super-category title", arSummary.listTitle.any { it in '\u0600'..'\u06FF' })

                // Start Quran playback (MAIN) on the live controller -> Adhkar pauses cleanly via OtherAudioStarted
                val quranTrack = AudioTrack(
                    id = "main:alafasy:hafs:1",
                    source = AudioSourceKind.MAIN,
                    title = "Al-Fatihah",
                    subtitle = "Hafs",
                    artist = "Alafasy",
                    url = "https://cdn.thebayaan.com/001.mp3",
                    surah = 1,
                    reciterId = "alafasy",
                    rewayahId = "hafs",
                )
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(quranTrack), startIndex = 0, autoPlay = true),
                )
                fakeEngine.emitReady()
                assertEquals(AudioSourceKind.MAIN, controller.uiState.value.activeSource)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
                assertEquals(
                    "Starting Quran must pause Adhkar session via OtherAudioStarted",
                    FfiAdhkarPlaybackStatus.PAUSED,
                    store.state.value.session?.status,
                )
                assertFalse(
                    "Adhkar card must NEVER report isPlaying while Quran MAIN is playing",
                    store.coordinator.isSessionActivelyPlaying(),
                )

                // Stopping Adhkar while Quran plays clears `adhkar-session-v1` WITHOUT stopping Quran!
                val stopsBefore = fakeEngine.stopCount
                store.stopSession()
                assertNull(store.state.value.session)
                assertNull(backend.getPreference(ADHKAR_SESSION_PREF_KEY))
                assertEquals(
                    "Stopping dismissed Adhkar session must NEVER stop active Quran playback",
                    stopsBefore,
                    fakeEngine.stopCount,
                )
                assertEquals(AudioSourceKind.MAIN, controller.uiState.value.activeSource)
                assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)

                store.disposeUiMirror()
            } finally {
                controllerScope.cancel()
            }
        }
    }

    private fun RecordingPlayerBridge.emitQuran(status: PlaybackStatus, positionMs: Long) = setState(
        PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            status = status,
            currentTrack = AudioTrack(
                id = "main:alafasy:hafs:1",
                source = AudioSourceKind.MAIN,
                title = "Al-Fatihah",
                subtitle = "Hafs",
                artist = "Alafasy",
                url = "https://cdn.thebayaan.com/001.mp3",
            ),
            positionMs = positionMs,
            durationMs = 45_000L,
        ),
    )

    @Test
    fun widgetPlayStartsPlayAllAtTheDhikrWithEachClipOnce() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_widget_start", clock) { store, _, bridge ->
            assertTrue(store.coordinator.playFromWidget("morning-adhkar", "91"))
            val start = bridge.starts.last()
            assertEquals("adhkar:91", start.startTrackId())
            assertTrue(start.autoPlay)
            assertTrue("The clip itself holds the repeats", start.items.all { it.repeatCount.toInt() == 1 })
            val session = store.state.value.session!!
            assertEquals("morning-adhkar", session.listId)
            assertEquals(FfiAdhkarPlaybackMode.ALL, session.mode)
            assertEquals("91", store.currentDhikrId())

            // Already playing that dhikr: nothing to do.
            bridge.emitAdhkar("91", 5_000L)
            bridge.commands.clear()
            assertTrue(store.coordinator.playFromWidget("morning-adhkar", "91"))
            assertTrue(bridge.commands.isEmpty())
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.sessionStatus())

            // Another list replaces the session; without a dhikr it plays from the start.
            assertTrue(store.coordinator.playFromWidget("evening-adhkar", null))
            assertEquals("evening-adhkar", store.state.value.session!!.listId)
            assertEquals(0, store.state.value.session!!.index.toInt())
            assertEquals("evening-adhkar", bridge.starts.single().categoryId)

            assertFalse(store.coordinator.playFromWidget("no-such-list", null))
        }
    }

    @Test
    fun widgetPlayResumesAPausedSessionOfItsListAtItsPlace() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_widget_resume", clock) { store, backend, bridge ->
            store.coordinator.playFromWidget("morning-adhkar", "91")
            bridge.emitAdhkar("91", 18_000L)
            store.toggleSessionPlayback(artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())

            // The app was killed; the widget starts a new process.
            val coldBridge = RecordingPlayerBridge()
            val cold = freshCoordinator(backend, coldBridge, clock)
            assertTrue(cold.playFromWidget("morning-adhkar", "91"))
            assertEquals("adhkar:91", coldBridge.starts.single().startTrackId())
            assertTrue(coldBridge.commands.contains(AudioCommand.SeekTo(18_000L)))
            cold.close()

            // Alive and paused: the loaded clip simply goes on.
            bridge.commands.clear()
            assertTrue(store.coordinator.playFromWidget("morning-adhkar", "91"))
            assertEquals(listOf<AudioCommand>(AudioCommand.Play), bridge.commands)
        }
    }

    @Test
    fun widgetPlaySkipsADhikrWithoutAudioAndNeverWraps() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_widget_silent", clock) { _, backend, _ ->
            val silent = object : AdhkarBackend by backend {
                override fun buildPlayAllQueueForSuperCategory(superId: String) =
                    backend.buildPlayAllQueueForSuperCategory(superId).let { queue ->
                        queue.copy(
                            items = queue.items.mapIndexed { i, item ->
                                if (i == 2 || i == queue.items.lastIndex) item.copy(playable = false) else item
                            },
                        )
                    }
            }
            val items = silent.buildPlayAllQueueForSuperCategory("morning-adhkar").items
            val bridge = RecordingPlayerBridge()
            val coordinator = freshCoordinator(silent, bridge, clock)
            assertFalse(coordinator.playFromWidget("morning-adhkar", items.last().dhikrId))
            assertTrue(bridge.commands.isEmpty())
            assertTrue(coordinator.playFromWidget("morning-adhkar", items[2].dhikrId))
            assertEquals("adhkar:${items[3].dhikrId}", bridge.starts.single().startTrackId())
            coordinator.close()
        }
    }

    @Test
    fun dhikrUnsavedInTheSavedReaderCanStillBePausedAndPlayed() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_unsaved_card", clock) { store, backend, bridge ->
            store.toggleFavorite("75")
            store.toggleFavorite("76")
            store.pressCard(SAVED_ADHKAR_LIST_ID, "75", isSaved = true, artistLabel = "Adhkar")
            bridge.emitAdhkar("75", 9_000L)
            store.toggleFavorite("75")

            store.pressCard(SAVED_ADHKAR_LIST_ID, "75", isSaved = true, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            assertEquals(9.0, store.state.value.session!!.positionSec, 0.01)
            assertEquals(AudioCommand.Pause, bridge.commands.last())

            // No session at all: the card's own dhikr is played.
            store.stopSession()
            bridge.setState(PlayerUiState())
            bridge.commands.clear()
            store.pressCard(SAVED_ADHKAR_LIST_ID, "75", isSaved = true, artistLabel = "Adhkar")
            assertTrue("Unknown without the card's dhikr", bridge.commands.isEmpty())
            val dhikr = backend.getAdhkarByIds(listOf("75")).single()
            store.pressCard(
                SAVED_ADHKAR_LIST_ID,
                "75",
                isSaved = true,
                artistLabel = "Adhkar",
                fallbackDhikr = dhikr,
            )
            assertEquals("adhkar:75", bridge.starts.single().startTrackId())
            assertEquals(SAVED_ADHKAR_LIST_ID, store.state.value.session!!.listId)
        }
    }

    @Test
    fun dhikrUnsavedDuringSavedPlayAllIsStillReachableFromItsCard() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_unsaved_play_all", clock) { store, _, bridge ->
            listOf("75", "76", "77").forEach { store.toggleFavorite(it) }
            store.pressPlayAll(SAVED_ADHKAR_LIST_ID, isSaved = true, artistLabel = "Adhkar")
            val current = store.currentDhikrId()!!
            val other = store.state.value.session!!.items.last().dhikrId
            assertNotEquals(current, other)
            bridge.emitAdhkar(current, 1_000L)
            store.toggleFavorite(other)
            store.pressCard(SAVED_ADHKAR_LIST_ID, other, isSaved = true, artistLabel = "Adhkar")
            assertEquals(other, store.currentDhikrId())
            assertEquals(FfiAdhkarPlaybackMode.ALL, store.state.value.session!!.mode)
            assertEquals(3, store.state.value.session!!.items.size)
        }
    }

    @Test
    fun stoppingThePlayerFromOutsidePausesTheSessionAtItsPlace() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_outside_stop", clock) { store, _, bridge ->
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            bridge.emitAdhkar(store.currentDhikrId()!!, 18_000L)
            bridge.setState(PlayerUiState())
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            assertEquals(18.0, store.state.value.session!!.positionSec, 0.01)

            bridge.commands.clear()
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            assertEquals("The first tap plays again", 1, bridge.starts.size)
            assertTrue(bridge.commands.contains(AudioCommand.SeekTo(18_000L)))
        }
    }

    @Test
    fun idlePlayerDoesNotPauseASessionThatIsStillStarting() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_idle_start", clock) { store, _, bridge ->
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            store.syncFromPlayerState(PlayerUiState())
            assertEquals(FfiAdhkarPlaybackStatus.LOADING, store.sessionStatus())

            // The idle state after our own stop belongs to the old session.
            bridge.emitAdhkar(store.currentDhikrId()!!, 1_000L)
            store.stopSession()
            store.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            bridge.setState(PlayerUiState())
            assertEquals(FfiAdhkarPlaybackStatus.LOADING, store.sessionStatus())
        }
    }

    @Test
    fun quranTicksDoNotPauseADhikrThatIsStillStarting() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_quran_ticks", clock) { store, _, bridge ->
            bridge.emitQuran(PlaybackStatus.PLAYING, 1_000L)
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            bridge.emitQuran(PlaybackStatus.PLAYING, 1_050L)
            assertEquals(FfiAdhkarPlaybackStatus.LOADING, store.sessionStatus())
            bridge.emitAdhkar("91", 100L)
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.sessionStatus())

            // A real takeover still pauses, and the first adhkar state after it resumes.
            bridge.emitQuran(PlaybackStatus.LOADING, 0L)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            bridge.emitQuran(PlaybackStatus.PLAYING, 0L)
            bridge.emitAdhkar("91", 200L)
            assertEquals(FfiAdhkarPlaybackStatus.PLAYING, store.sessionStatus())
        }
    }

    @Test
    fun quranResumedWhileADhikrIsStartingPausesTheDhikr() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_quran_resumed", clock) { store, _, bridge ->
            bridge.emitQuran(PlaybackStatus.PAUSED, 1_000L)
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            bridge.emitQuran(PlaybackStatus.PLAYING, 1_000L)
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
        }
    }

    @Test
    fun quickPlayThenPauseSendsThePauseAfterTheStart() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_quick_pause", clock) { store, _, bridge ->
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            store.pressCard("morning-adhkar", "91", isSaved = false, artistLabel = "Adhkar")
            assertEquals(FfiAdhkarPlaybackStatus.PAUSED, store.sessionStatus())
            assertTrue(bridge.commands.first() is AudioCommand.StartAdhkarSession)
            assertEquals(1, bridge.starts.size)
            assertEquals(AudioCommand.Pause, bridge.commands.last())
        }
    }

    @Test
    fun repeatEndsWithItsSessionAndWithTheReader() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_repeat_scope", clock) { store, _, _ ->
            val list = "morning-adhkar"
            store.pressCard(list, "91", isSaved = false, artistLabel = "Adhkar")
            store.toggleRepeat(list, "91")
            assertTrue(store.isRepeatActive(list, "91"))
            store.pressCard(list, "93", isSaved = false, artistLabel = "Adhkar")
            assertFalse(store.isRepeatActive(list, "91"))
            assertFalse(store.isRepeatActive(list, "93"))

            store.toggleRepeat(list, "96")
            assertTrue(store.isRepeatActive(list, "96"))
            store.clearArmedRepeat()
            assertFalse(store.isRepeatActive(list, "96"))
            assertTrue(store.state.value.armedRepeatDhikrIds.isEmpty())
        }
    }

    @Test
    fun lockScreenPlaceCountsTheWholeListAlsoForOneDhikr() {
        val clock = longArrayOf(localMs(0, 8))
        withClockedStore("adhkar_list_position", clock) { store, backend, bridge ->
            val ids = backend.buildPlayAllQueueForSuperCategory("morning-adhkar").items.map { it.dhikrId }
            assertNull(store.coordinator.listPosition("morning-adhkar", "adhkar:${ids[3]}"))

            store.pressCard("morning-adhkar", ids[3], isSaved = false, artistLabel = "Adhkar")
            val start = bridge.starts.single()
            assertEquals("The player holds one clip", 1, start.items.size)
            assertEquals(
                4 to ids.size,
                store.coordinator.listPosition(start.categoryId, start.items[0].track.id),
            )
            assertNull(store.coordinator.listPosition("evening-adhkar", start.items[0].track.id))
            assertNull(store.coordinator.listPosition("morning-adhkar", "adhkar:no-such-dhikr"))
            assertNull(store.coordinator.listPosition("morning-adhkar", null))

            // Play All leaves out a row without audio; the place still counts it.
            val silent = object : AdhkarBackend by backend {
                override fun buildPlayAllQueueForSuperCategory(superId: String) =
                    backend.buildPlayAllQueueForSuperCategory(superId).let { queue ->
                        queue.copy(
                            items = queue.items.mapIndexed { i, item ->
                                if (i == 1) item.copy(playable = false) else item
                            },
                        )
                    }
            }
            val silentBridge = RecordingPlayerBridge()
            val coordinator = freshCoordinator(silent, silentBridge, clock)
            coordinator.pressPlayAll("morning-adhkar", isSaved = false, artistLabel = "Adhkar")
            val all = silentBridge.starts.single()
            assertEquals(ids.size - 1, all.items.size)
            assertEquals(3 to ids.size, coordinator.listPosition("morning-adhkar", all.items[1].track.id))
            coordinator.close()
        }
    }
}
