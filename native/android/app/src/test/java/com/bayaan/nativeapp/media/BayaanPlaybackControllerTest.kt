package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiUnifiedAudioTransition
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.AudioEffect
import com.bayaan.nativeapp.core.AudioFocusEvent
import com.bayaan.nativeapp.core.AudioSessionMode
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.RemoteCapabilities
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LockScreenMetadata
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.toAppModel
import com.bayaan.nativeapp.core.toFfi
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Comprehensive live host-JNI test suite executing [BayaanPlaybackController],
 * [AmbientAudioMixer], [RemoteCapabilitiesMapper], and [BayaanMediaTree] directly
 * against M4 `libbayaan_ffi.so` (`UnifiedAudioState`, `MushafPlaybackController`,
 * `RepeatStudioController`, `TimingNumberingService`, `TimestampsDb`, `SleepTimer`,
 * and single-sound Ambient mixer).
 *
 * Strictly zero duplicated Kotlin audio arbiter — every transition originates in Rust.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerTest : BayaanPlaybackControllerTestBase() {

    // ── 1. Rust AudioEffect Dispatch ──────────────────────────────────────────

    @Test
    fun executeEffectsDispatchesEveryEffectAccurately() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            val caps = RemoteCapabilities(
                canPlay = true,
                canPause = true,
                canSeek = true,
                canSkipNext = true,
                canSkipPrevious = false,
                canStop = true,
            )
            val metadata = LockScreenMetadata(
                source = AudioSourceKind.MAIN,
                title = track.title,
                artist = track.artist,
                album = track.subtitle,
                artworkUrl = track.artworkUrl,
                durationMs = 45_000L,
                positionMs = 1_500L,
                isPlaying = true,
                playbackRate = 1.25f,
                canSkipNext = true,
                canSkipPrevious = false,
            )

            harness.controller.executeEffects(
                listOf(
                    AudioEffect.LoadAndPlay(
                        track = track,
                        startPositionMs = 1_500L,
                        autoPlay = true,
                        playbackRate = 1.25f,
                    ),
                    AudioEffect.SetPlaybackRate(1.5f),
                    AudioEffect.UpdateLockScreen(metadata = metadata, capabilities = caps),
                    AudioEffect.SetAmbientVolume(sound = AmbientSound.RAIN, volume = 0.50f, enabled = true),
                    AudioEffect.SeekToMs(8_000L),
                    AudioEffect.Pause,
                    AudioEffect.Resume,
                    AudioEffect.Stop,
                    AudioEffect.ClearLockScreen,
                ),
            )

            assertEquals(listOf(track.id), harness.engine.loadedTrackIds)
            assertEquals(listOf(1_500L), harness.engine.loadedStartPositions)
            assertEquals(1.5f, harness.engine.playbackRate, 0.001f)
            assertEquals(listOf(8_000L), harness.engine.seeks)
            assertEquals(1, harness.engine.pauseCount)
            assertEquals(1, harness.engine.resumeCount)
            assertEquals(1, harness.engine.stopCount)
            assertEquals(1, harness.lockScreen.updates.size)
            assertEquals(metadata, harness.lockScreen.updates.first().metadata)
            assertEquals(caps, harness.lockScreen.updates.first().capabilities)
            assertEquals(1, harness.lockScreen.clearCount)
            assertEquals(AmbientSound.RAIN.assetUri, harness.ambientBackend.lastLoadedUri)
            assertFalse(harness.ambientMixer.hasMediaSession)
            assertFalse(harness.ambientMixer.requestsAudioFocus)
        }
    }

    // ── 2. Live UnifiedAudioState Transport, Queue & SeekBy Accumulation ──────

    @Test
    fun unifiedAudioStateExecutesQueueTransportRateRepeatAndSeekByAccumulation() = runTest {
        TestBayaanRepository().use { repo ->
            var fakeNowMs = 10_000L
            val harness = createControllerHarness(repo = repo, clockMs = { fakeNowMs })
            val tracks = listOf(
                sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN, durationMs = 60_000L),
                sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 120_000L),
                sampleSurahTrack(surah = 3, source = AudioSourceKind.MAIN, durationMs = 90_000L),
            )

            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks, startIndex = 0, autoPlay = true),
            )
            runCurrent()

            assertEquals(AudioSourceKind.MAIN, harness.controller.uiState.value.activeSource)
            assertEquals(FfiAudioChannel.MAIN, harness.controller.uiState.value.activeChannel)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertEquals(AudioSessionMode.PLAYBACK, harness.focusCoordinator.currentMode.value)
            assertEquals(3, harness.controller.uiState.value.queue.size)
            assertEquals(0, harness.controller.uiState.value.queueIndex)
            assertTrue(harness.controller.uiState.value.capabilities.canSkipNext)
            assertTrue("Previous restarts the first surah", harness.controller.uiState.value.capabilities.canSkipPrevious)
            assertTrue(harness.controller.uiState.value.transitionSeq > 0L)

            // Rapid +15s SeekBy taps add up (10s -> 25s -> 40s)
            harness.engine.simulatedPositionMs = 10_000L
            harness.controller.dispatchSuspending(AudioCommand.SeekBy(+15_000L))
            fakeNowMs += 400L
            harness.controller.dispatchSuspending(AudioCommand.SeekBy(+15_000L))
            assertEquals(listOf(25_000L, 40_000L), harness.engine.seeks)
            assertEquals(40_000L, harness.controller.uiState.value.positionMs)

            // Pause / SetRate / CycleRepeatMode preserve playback position
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertEquals(40_000L, harness.controller.uiState.value.positionMs)

            harness.controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
            assertEquals(1.5f, harness.controller.uiState.value.playbackRate, 0.001f)
            assertEquals(1.5f, harness.engine.playbackRate, 0.001f)

            harness.controller.dispatchSuspending(AudioCommand.CycleRepeatMode)
            assertEquals(RepeatMode.ALL, harness.controller.uiState.value.repeatMode)
            harness.controller.dispatchSuspending(AudioCommand.CycleRepeatMode)
            assertEquals(RepeatMode.ONE, harness.controller.uiState.value.repeatMode)
            harness.controller.dispatchSuspending(AudioCommand.CycleRepeatMode)
            assertEquals(RepeatMode.OFF, harness.controller.uiState.value.repeatMode)

            // Queue reorder keeps current track pinned, ClearUpNext trims upcoming items
            harness.controller.dispatchSuspending(AudioCommand.MoveQueueItem(fromIndex = 0, toIndex = 1))
            assertEquals(1, harness.controller.uiState.value.queueIndex)
            assertEquals(tracks[0].id, harness.controller.uiState.value.queue[1].id)

            harness.controller.dispatchSuspending(AudioCommand.ClearUpNext(AudioSourceKind.MAIN))
            assertEquals(2, harness.controller.uiState.value.queue.size)
            assertEquals(1, harness.controller.uiState.value.queueIndex)

            // Resume restores PLAYING at preserved position
            harness.controller.dispatchSuspending(AudioCommand.Play)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
        }
    }

    // @ai-start
    @Test
    fun aLaterJumpStartsWhereThePlayerStandsNotAtTheLastTarget() = runTest {
        TestBayaanRepository().use { repo ->
            var fakeNowMs = 10_000L
            val harness = createControllerHarness(repo = repo, clockMs = { fakeNowMs })
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 120_000L)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track), autoPlay = true),
            )
            runCurrent()

            harness.engine.simulatedPositionMs = 60_000L
            harness.controller.dispatchSuspending(AudioCommand.SeekBy(-15_000L))
            // 2.5 s of listening after the seek landed.
            harness.engine.simulatedPositionMs = 47_500L
            fakeNowMs += 2_500L
            harness.controller.dispatchSuspending(AudioCommand.SeekBy(-15_000L))

            assertEquals(listOf(45_000L, 32_500L), harness.engine.seeks)
        }
    }

    // @ai-end

    // ── 2b. Command Order, Saved Session & Focus on Plain Mushaf Queues ───────

    // @ai-start
    @Test
    fun aSeekSentRightAfterANewQueueAppliesToThatQueue() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = SlowAudioRepository(repo))
            val first = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            val second = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(first)))
            runCurrent()
            harness.engine.simulatedPositionMs = 12_000L

            harness.controller.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(second)))
            harness.controller.dispatch(AudioCommand.SeekTo(30_000L))
            advanceTimeBy(1_000L)
            runCurrent()

            val log = harness.engine.operationLog
            assertEquals(listOf(30_000L), harness.engine.seeks)
            assertTrue(log.toString(), log.indexOf("load:${second.id}:autoPlay=true") in 0 until log.indexOf("seek:30000"))
            assertEquals(second.id, harness.controller.uiState.value.currentTrack?.id)
            assertEquals(30_000L, harness.controller.uiState.value.positionMs)
        }
    }

    @Test
    fun shuffleSentRightAfterANewQueueShufflesThatQueue() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = SlowAudioRepository(repo))
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    listOf(sampleSurahTrack(surah = 114, source = AudioSourceKind.MAIN)),
                ),
            )
            val tracks = (1..10).map { sampleSurahTrack(surah = it, source = AudioSourceKind.MAIN) }

            harness.controller.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks))
            harness.controller.dispatch(AudioCommand.ShuffleQueue(seed = 1L))
            advanceTimeBy(1_000L)
            runCurrent()

            val state = harness.controller.uiState.value
            assertTrue(state.isShuffled)
            assertEquals(tracks.map { it.id }.toSet(), state.queue.map { it.id }.toSet())
        }
    }

    @Test
    fun resumingAnAdhkarSeeksTheAdhkarAndNotTheSurahThatWasPlaying() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = SlowAudioRepository(repo))
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    listOf(sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)),
                ),
            )
            runCurrent()
            harness.engine.simulatedPositionMs = 40_000L

            harness.controller.dispatch(
                AudioCommand.StartAdhkarSession(
                    categoryId = "morning",
                    categoryTitle = "Morning Adhkar",
                    items = listOf(
                        FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-1", "Ayat al-Kursi").toFfi(), repeatCount = 1u),
                    ),
                ),
            )
            harness.controller.dispatch(AudioCommand.SeekTo(12_000L))
            harness.controller.dispatch(AudioCommand.SetRepeatMode(RepeatMode.ONE))
            advanceTimeBy(1_000L)
            runCurrent()

            val log = harness.engine.operationLog
            assertTrue(log.toString(), log.indexOfFirst { it.startsWith("load:dhikr-1") } in 0 until log.indexOf("seek:12000"))
            assertEquals(FfiAudioChannel.ADHKAR, harness.controller.uiState.value.activeChannel)
            assertEquals(12_000L, harness.controller.uiState.value.positionMs)
            assertEquals(RepeatMode.OFF, repo.audioQueueSnapshot(AudioSourceKind.MAIN).repeatMode.toAppModel())
        }
    }

    @Test
    fun theObserverEchoOfAnOwnTransitionDoesNotLoadTheTrackTwice() = runTest {
        TestBayaanRepository().use { repo ->
            val slow = SlowAudioRepository(repo)
            val harness = createControllerHarness(repo = slow, autoReadyOnLoad = false)
            slow.onQueueLoaded = { harness.focusCoordinator.applyTransition(it) }
            runCurrent()

            val track = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            harness.controller.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            advanceTimeBy(1_000L)
            runCurrent()

            assertEquals(listOf(track.id), harness.engine.loadedTrackIds)
            assertEquals(listOf(track.id), harness.controller.uiState.value.queue.map { it.id })
        }
    }

    @Test
    fun aBufferingReportDuringALoadIsNotOverwrittenByThatLoad() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = SlowAudioRepository(repo), autoReadyOnLoad = false)
            harness.engine.buffersOnLoad = true
            val first = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            val second = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)

            harness.controller.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(first)))
            advanceTimeBy(1_000L)
            harness.controller.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(second)))
            advanceTimeBy(1_000L)
            runCurrent()

            val state = harness.controller.uiState.value
            assertEquals(listOf(second.id), state.queue.map { it.id })
            assertEquals(second.id, state.currentTrack?.id)
            assertEquals(PlaybackStatus.BUFFERING, state.status)
        }
    }

    @Test
    fun losingAudioFocusPausesAPlainMushafQueue() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MUSHAF,
                    listOf(sampleSurahTrack(surah = 18, source = AudioSourceKind.MUSHAF)),
                ),
            )
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertNull(harness.controller.uiState.value.mushafState)

            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLostTransient)
            runCurrent()
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertFalse(harness.engine.isPlaying)

            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusGained)
            runCurrent()
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue(harness.engine.isPlaying)

            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusLost)
            runCurrent()
            harness.focusCoordinator.emitTestEvent(AudioFocusEvent.FocusGained)
            runCurrent()
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertFalse(harness.engine.isPlaying)
        }
    }

    // @ai-end

    // ── 2c. Repeats, Channels, Shown Texts, Sleep Timer & Ambient Sound ───────

    // @ai-start
    @Test
    fun aRepeatPlaysARecitationThatIsPausedOrOver() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 20, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            harness.controller.dispatchSuspending(AudioCommand.Pause)

            val command = AudioCommand.StartRepeatStudio(repeatRequest(AudioSourceKind.MAIN, surah = 20, from = 3, to = 4))
            harness.controller.dispatchSuspending(command)
            runCurrent()
            assertEquals(3_000L, harness.engine.seeks.last())
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue(harness.engine.isPlaying)

            harness.controller.dispatchSuspending(AudioCommand.StopRepeatStudio)
            harness.engine.emitTrackEnded()
            runCurrent()
            assertEquals(PlaybackStatus.ENDED, harness.controller.uiState.value.status)
            harness.controller.dispatchSuspending(command)
            runCurrent()
            assertEquals(3_000L, harness.engine.currentPositionMs)
            assertEquals(PlaybackStatus.PLAYING, harness.controller.uiState.value.status)
            assertTrue(harness.controller.uiState.value.repeatStudio.isActive)
            assertTrue(harness.engine.isPlaying)
        }
    }

    // @ai-start
    /** The "Now Playing" row of the queue: after the last surah it plays that surah again. */
    @Test
    fun theLastSurahPlaysAgainWhenItsRowIsTappedAfterTheEnd() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val tracks = listOf(19, 20).map { sampleSurahTrack(surah = it, source = AudioSourceKind.MAIN) }
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks, startIndex = 1))
            runCurrent()
            harness.engine.emitTrackEnded()
            runCurrent()
            assertEquals(PlaybackStatus.ENDED, harness.controller.uiState.value.status)

            harness.controller.dispatchSuspending(AudioCommand.SelectQueueIndex(1))
            runCurrent()

            val state = harness.controller.uiState.value
            assertEquals(20, state.currentTrack?.surah)
            assertEquals(PlaybackStatus.PLAYING, state.status)
            assertEquals(0L, harness.engine.currentPositionMs)
            assertTrue(harness.engine.isPlaying)
        }
    }
    // @ai-end

    @Test
    fun aRepeatOfTheSurahThatEndedTheQueueStaysOnThatSurah() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val tracks = listOf(19, 20).map { sampleSurahTrack(surah = it, source = AudioSourceKind.MAIN) }
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks, startIndex = 1))
            runCurrent()
            harness.engine.emitTrackEnded()
            runCurrent()
            assertEquals(PlaybackStatus.ENDED, harness.controller.uiState.value.status)

            harness.controller.dispatchSuspending(
                AudioCommand.StartRepeatStudio(repeatRequest(AudioSourceKind.MAIN, surah = 20, from = 3, to = 4)),
            )
            runCurrent()
            val state = harness.controller.uiState.value
            assertEquals(20, state.currentTrack?.surah)
            assertEquals(PlaybackStatus.PLAYING, state.status)
            assertEquals(3_000L, harness.engine.currentPositionMs)
            assertTrue(state.repeatStudio.isActive)
        }
    }

    @Test
    fun verseAudioShowsNoQueueAndLeavesTheMainQueueAlone() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("mushaf_queue", "queue-rewayat", surah = 2, verses = 286, startMs = 0L)
            val harness = createControllerHarness(repo = repo)
            val tracks = (1..3).map { sampleSurahTrack(surah = it, source = AudioSourceKind.MAIN) }
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks))
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("queue-rewayat", surah = 2, startAyah = 1)),
            )
            runCurrent()
            assertTrue(harness.controller.uiState.value.queue.isEmpty())

            harness.controller.createActions().onClearUpNext()
            harness.controller.dispatch(AudioCommand.SelectQueueIndex(1))
            runCurrent()
            assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
            assertEquals(3, repo.audioQueueSnapshot(AudioSourceKind.MAIN).tracks.size)

            harness.controller.dispatchSuspending(AudioCommand.MushafStop)
            runCurrent()
            assertEquals(tracks.map { it.id }, harness.controller.uiState.value.queue.map { it.id })
        }
    }

    @Test
    fun verseSeeksInTheMainPlayerIgnoreAnOpenMushafSession() = runTest {
        TestBayaanRepository().use { repo ->
            repo.cacheTimings("two_players", "mushaf-rewayat", surah = 2, verses = 286, startMs = 0L)
            repo.timestampsCacheSurahJson("main-rewayat", 18, buildSurahTimestampsJson(110, 5_000L, 1_000L), "r2")
            val harness = createControllerHarness(repo = repo)
            harness.controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(mushafRequest("mushaf-rewayat", surah = 2, startAyah = 1)),
            )
            runCurrent()
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    listOf(
                        sampleSurahTrack(
                            surah = 18,
                            source = AudioSourceKind.MAIN,
                            rewayahId = "main-rewayat",
                            durationMs = 200_000L,
                        ),
                    ),
                ),
            )
            runCurrent()
            harness.controller.loadLiveTimestamps("main-rewayat", 18, "Hafs A'n Assem", RewayahId.HAFS)
            assertTrue(harness.controller.uiState.value.isFollowAlongAvailable)

            harness.controller.dispatchSuspending(AudioCommand.SeekToAyah(10))
            assertEquals(14_000L, harness.engine.seeks.last())

            harness.controller.dispatchSuspending(AudioCommand.Pause)
            harness.controller.dispatchSuspending(AudioCommand.SeekToAyah(11))
            assertFalse(harness.engine.isPlaying)
            harness.controller.dispatchSuspending(AudioCommand.SeekToAyah(12, play = true))
            assertEquals(16_000L, harness.engine.seeks.last())
            assertTrue(harness.engine.isPlaying)
        }
    }

    // @ai-end

    // ── 9. MediaLibraryTree & Artwork Sanitization ───────────────────────────

    @Test
    fun mediaLibraryTreeParsesIdsSanitizesArtworkAndPaginatesCleanly() {
        val mediaId = BayaanMediaTree.reciterSurahMediaId("mishary:hafs", 18)
        val parsed = BayaanMediaTree.parseReciterSurahMediaId(mediaId)
        assertNotNull(parsed)
        assertEquals("mishary:hafs", parsed?.first)
        assertEquals(18, parsed?.second)
        assertNull(BayaanMediaTree.parseReciterSurahMediaId("surah:18"))

        assertEquals(
            "https://cdn.bayaan.app/img/alafasy.jpg",
            RemoteCapabilitiesMapper.sanitizeArtworkUriString(" https://cdn.bayaan.app/img/alafasy.jpg "),
        )
        assertEquals(
            "file:///data/user/0/com.bayaan.app/files/art.png",
            RemoteCapabilitiesMapper.sanitizeArtworkUriString("file:///data/user/0/com.bayaan.app/files/art.png"),
        )
        assertEquals(
            "content://com.bayaan.app.provider/art/1",
            RemoteCapabilitiesMapper.sanitizeArtworkUriString("content://com.bayaan.app.provider/art/1"),
        )
        assertNull(RemoteCapabilitiesMapper.sanitizeArtworkUriString("data:image/png;base64,abc"))
        assertNull(RemoteCapabilitiesMapper.sanitizeArtworkUriString("ic_reciter_alafasy"))
        assertNull(RemoteCapabilitiesMapper.sanitizeArtworkUriString("   "))

        val items = (1..10).toList()
        assertEquals(listOf(1, 2, 3), BayaanMediaTree.paginate(items, page = 0, pageSize = 3))
        assertEquals(listOf(10), BayaanMediaTree.paginate(items, page = 3, pageSize = 3))
        assertEquals(emptyList<Int>(), BayaanMediaTree.paginate(items, page = 4, pageSize = 3))
        assertEquals(emptyList<Int>(), BayaanMediaTree.paginate(items, page = -1, pageSize = 3))
    }

    // @ai-start
    /** Rust calls that take time, as they do on the IO dispatcher. */
    private class SlowAudioRepository(
        private val delegate: BayaanRepository,
        var onQueueLoaded: (FfiUnifiedAudioTransition) -> Unit = {},
    ) : BayaanRepository by delegate {
        override suspend fun audioUnifiedSyncPositionMs(
            source: AudioSourceKind,
            positionMs: Long,
        ) = delegate.audioUnifiedSyncPositionMs(source, positionMs).also { delay(50L) }

        override suspend fun audioUnifiedLoadQueue(
            source: AudioSourceKind,
            tracks: List<AudioTrack>,
            startIndex: Int,
            autoPlay: Boolean,
        ): FfiUnifiedAudioTransition {
            delay(50L)
            val transition = delegate.audioUnifiedLoadQueue(source, tracks, startIndex, autoPlay)
            onQueueLoaded(transition)
            delay(50L)
            return transition
        }

        override suspend fun audioQueueSnapshot(source: AudioSourceKind) =
            delegate.audioQueueSnapshot(source).also { delay(50L) }
    }
    // @ai-end
}
