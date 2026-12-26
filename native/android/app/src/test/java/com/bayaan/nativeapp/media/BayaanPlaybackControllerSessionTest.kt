// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiMushafPlaybackRequest
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.NoOpAudioFocusCoordinator
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.toFfi
import java.io.File
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** What the player finds again after the process or the service was gone. */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerSessionTest : BayaanPlaybackControllerTestBase() {

    // ── 2b. Command Order, Saved Session & Focus on Plain Mushaf Queues ───────

    @Test
    fun theLastSessionComesBackPausedWithItsPlaceSpeedAndRepeatMode() = runTest {
        val saved = mutableMapOf<String, String>()
        val tracks = (1..3).map { sampleSurahTrack(surah = it, source = AudioSourceKind.MAIN) }
        TestBayaanRepository().use { firstProcess ->
            TestBayaanRepository().use { secondProcess ->
                val before = createControllerHarness(
                    repo = SavedPreferencesRepository(firstProcess, saved),
                    ioDispatcher = StandardTestDispatcher(testScheduler),
                )
                before.controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks, startIndex = 1),
                )
                runCurrent()
                before.controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
                before.controller.dispatchSuspending(AudioCommand.SetRepeatMode(RepeatMode.ALL))
                before.engine.simulatedPositionMs = 42_000L
                before.controller.dispatchSuspending(AudioCommand.Pause)
                runCurrent()
                val savedSpeed = firstProcess.observeAppSettings().value.playbackSpeed
                assertEquals(1.5f, savedSpeed, 0.001f)

                secondProcess.updatePreferences { it.copy(playbackSpeed = savedSpeed) }
                val after = createControllerHarness(
                    repo = SavedPreferencesRepository(secondProcess, saved),
                    ioDispatcher = StandardTestDispatcher(testScheduler),
                )
                after.controller.restoreSession()
                runCurrent()

                val state = after.controller.uiState.value
                assertEquals(PlaybackStatus.PAUSED, state.status)
                assertEquals(tracks.map { it.id }, state.queue.map { it.id })
                assertEquals(1, state.queueIndex)
                assertEquals(42_000L, state.positionMs)
                assertEquals(1.5f, state.playbackRate, 0.001f)
                assertEquals(RepeatMode.ALL, state.repeatMode)
                assertTrue(state.miniPlayer.isVisible)

                val liveEngine = FakePrimaryPlaybackEngine()
                after.controller.attachServiceBackends(liveEngine, RecordingLockScreenSink())
                assertTrue(after.engine.loadedTrackIds.isEmpty())
                assertTrue("A restored track loads when it is played", liveEngine.loadedTrackIds.isEmpty())

                after.controller.dispatchSuspending(AudioCommand.Play)
                runCurrent()
                assertEquals(listOf(tracks[1].id), liveEngine.loadedTrackIds)
                assertEquals(listOf(42_000L), liveEngine.loadedStartPositions)
                assertEquals(1.5f, liveEngine.playbackRate, 0.001f)
                assertTrue(liveEngine.isPlaying)
            }
        }
    }

    @Test
    fun aRestoredTrackKnowsItsVersesBeforeItPlays() = runTest {
        val saved = mutableMapOf<String, String>()
        val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)
        TestBayaanRepository().use { firstProcess ->
            TestBayaanRepository().use { secondProcess ->
                val before = createControllerHarness(
                    repo = SavedPreferencesRepository(firstProcess, saved),
                    ioDispatcher = StandardTestDispatcher(testScheduler),
                )
                before.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
                before.controller.dispatchSuspending(AudioCommand.Pause)
                runCurrent()

                secondProcess.cacheTimings("restored", requireNotNull(track.rewayahId), surah = 2, verses = 286, startMs = 0L)
                val after = createControllerHarness(
                    repo = SavedPreferencesRepository(secondProcess, saved),
                    ioDispatcher = StandardTestDispatcher(testScheduler),
                )
                after.controller.restoreSession()
                runCurrent()

                val state = after.controller.uiState.value
                assertEquals(PlaybackStatus.PAUSED, state.status)
                assertTrue(state.isFollowAlongAvailable)
            }
        }
    }

    @Test
    fun aQueueStartedBeforeTheRestoreIsKept() = runTest {
        val saved = mutableMapOf<String, String>()
        TestBayaanRepository().use { firstProcess ->
            TestBayaanRepository().use { secondProcess ->
                val before = createControllerHarness(
                    repo = SavedPreferencesRepository(firstProcess, saved),
                    ioDispatcher = StandardTestDispatcher(testScheduler),
                )
                before.controller.dispatchSuspending(
                    AudioCommand.LoadQueue(
                        AudioSourceKind.MAIN,
                        listOf(sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)),
                    ),
                )
                runCurrent()

                val after = createControllerHarness(
                    repo = SavedPreferencesRepository(secondProcess, saved),
                    ioDispatcher = StandardTestDispatcher(testScheduler),
                )
                val chosen = sampleSurahTrack(surah = 55, source = AudioSourceKind.MAIN)
                after.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(chosen)))
                after.controller.restoreSession()
                runCurrent()
                assertEquals(chosen.id, after.controller.uiState.value.currentTrack?.id)
                assertTrue(after.engine.isPlaying)
            }
        }
    }

    @Test
    fun aDismissedPlayerStaysEmptyAndADeletedUploadIsDropped() = runTest {
        val saved = mutableMapOf<String, String>()
        TestBayaanRepository().use { repo ->
            val prefs = SavedPreferencesRepository(repo, saved)
            val io = StandardTestDispatcher(testScheduler)
            val harness = createControllerHarness(repo = prefs, ioDispatcher = io)
            val surah = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            val upload = surah.copy(id = "upload-gone", url = "gone.mp3")
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(upload, surah), startIndex = 1),
            )
            runCurrent()

            val noUploads = object : PlaybackHistorySource {
                override suspend fun lastListened(): FfiListeningHistoryEntry? = null
                override suspend fun userUploads(): List<FfiUserUpload>? = emptyList()
            }
            val session = PlaybackSessionStore(prefs, io, noUploads).loadSession()
            assertEquals(listOf(surah.id), session?.tracks?.map { it.id })
            assertEquals(0, session?.index)
            assertEquals(2, PlaybackSessionStore(prefs, io).loadSession()?.tracks?.size)

            harness.controller.dispatchSuspending(AudioCommand.Dismiss)
            runCurrent()
            saved["player-store"] = """{"state":{"queue":{"tracks":[{"url":"https://a.b/1.mp3","title":"Al-Fatihah","artist":"A","reciterId":"alafasy","surahId":"1"}],"currentIndex":0}}}"""
            assertNull(PlaybackSessionStore(prefs, io, noUploads).loadSession())
        }
    }

    @Test
    fun closingTheMushafPlayerKeepsTheSavedMainQueue() = runTest {
        val saved = mutableMapOf<String, String>()
        TestBayaanRepository().use { repo ->
            val prefs = SavedPreferencesRepository(repo, saved)
            val io = StandardTestDispatcher(testScheduler)
            val harness = createControllerHarness(repo = prefs, ioDispatcher = io)
            val surah = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah)))
            val verse = sampleSurahTrack(surah = 18, source = AudioSourceKind.MUSHAF)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MUSHAF, listOf(verse)))
            harness.controller.dispatchSuspending(AudioCommand.Dismiss)
            runCurrent()

            // The surah that was suspended gets the player back, paused.
            assertEquals(AudioSourceKind.MAIN, harness.controller.uiState.value.activeSource)
            assertFalse(harness.engine.isPlaying)
            assertEquals(listOf(surah.id), PlaybackSessionStore(prefs, io).loadSession()?.tracks?.map { it.id })
        }
    }

    @Test
    fun aQueueChangedBehindVerseAudioOrAnAdhkarIsSaved() = runTest {
        for (front in listOf(AudioSourceKind.MUSHAF, AudioSourceKind.ADHKAR)) {
            val saved = mutableMapOf<String, String>()
            TestBayaanRepository().use { repo ->
                val prefs = SavedPreferencesRepository(repo, saved)
                val io = StandardTestDispatcher(testScheduler)
                val controller = createControllerHarness(repo = prefs, ioDispatcher = io).controller
                fun surah(number: Int) = sampleSurahTrack(surah = number, source = AudioSourceKind.MAIN)
                suspend fun assertSaved(vararg surahs: Int) {
                    runCurrent()
                    val session = PlaybackSessionStore(prefs, io).loadSession()
                    assertEquals("behind $front", surahs.toList(), session?.tracks?.map { it.surah })
                    assertEquals(2, session?.tracks?.get(session.index)?.surah)
                    assertEquals(12_000L, session?.positionMs)
                }

                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah(1), surah(2), surah(3)), startIndex = 1),
                )
                controller.dispatchSuspending(AudioCommand.SeekTo(12_000L))
                controller.dispatchSuspending(AudioCommand.Pause)
                controller.dispatchSuspending(
                    AudioCommand.LoadQueue(front, listOf(sampleSurahTrack(surah = 18, source = front))),
                )
                assertEquals(front, controller.uiState.value.activeSource)

                controller.dispatchSuspending(AudioCommand.AddToQueue(AudioSourceKind.MAIN, listOf(surah(4))))
                assertSaved(1, 2, 3, 4)
                controller.dispatchSuspending(AudioCommand.PlayNext(AudioSourceKind.MAIN, surah(5)))
                assertSaved(1, 2, 5, 3, 4)
                controller.dispatchSuspending(AudioCommand.ClearUpNext(AudioSourceKind.MAIN))
                assertSaved(1, 2)

                // The queue in front is not the one to save.
                controller.dispatchSuspending(
                    AudioCommand.AddToQueue(front, listOf(sampleSurahTrack(surah = 19, source = front))),
                )
                assertSaved(1, 2)
            }
        }
    }

    @Test
    fun theQueueOfTheReactNativeAppIsRestoredAfterTheUpgrade() = runTest {
        fun track(surah: Int) = """{"url":"https://cdn.bayaan.app/audio/alafasy/$surah.mp3","title":"Surah $surah",""" +
            """"artist":"Mishary Alafasy","reciterId":"alafasy","surahId":"$surah","rewayatId":"alafasy-hafs"}"""
        val saved = mutableMapOf(
            "player-store" to """{"state":{"queue":{"tracks":[${track(1)},${track(2)},${track(3)}],"currentIndex":1},""" +
                """"playback":{"position":93.5,"duration":300,"rate":1},"settings":{"repeatMode":"queue"}},"version":0}""",
        )
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(
                repo = SavedPreferencesRepository(repo, saved),
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            harness.controller.restoreSession()
            runCurrent()

            val state = harness.controller.uiState.value
            assertEquals(PlaybackStatus.PAUSED, state.status)
            assertEquals(listOf(1, 2, 3), state.queue.map { it.surah })
            assertEquals(1, state.queueIndex)
            assertEquals(93_500L, state.positionMs)
            assertEquals(300_000L, state.durationMs)
            assertEquals(RepeatMode.ALL, state.repeatMode)
            assertFalse(harness.engine.isPlaying)
            assertTrue(saved.getValue(PlaybackSessionStore.KEY_QUEUE).isNotBlank())
        }
    }

    @Test
    fun aRunningSleepTimerGoesOnAfterARelaunch() = runTest {
        val saved = mutableMapOf<String, String>()
        var nowMs = 1_000_000L
        val io = StandardTestDispatcher(testScheduler)
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(
                repo = SavedPreferencesRepository(repo, saved),
                ioDispatcher = io,
                clockMs = { nowMs },
            )
            harness.controller.dispatchSuspending(AudioCommand.SetSleepTimer(durationMs = 60 * 60_000L))
            runCurrent()
        }

        nowMs += 10 * 60_000L + 30_000L
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(
                repo = SavedPreferencesRepository(repo, saved),
                ioDispatcher = io,
                clockMs = { nowMs },
            )
            harness.controller.restoreSession()
            assertTrue(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals(49 * 60_000L + 30_000L, harness.controller.uiState.value.sleepTimer.remainingMs)
            runCurrent()
        }

        nowMs += 60 * 60_000L
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(
                repo = SavedPreferencesRepository(repo, saved),
                ioDispatcher = io,
                clockMs = { nowMs },
            )
            harness.controller.restoreSession()
            runCurrent()
            assertFalse(harness.controller.uiState.value.sleepTimer.isActive)
            assertEquals("", saved[PlaybackSessionStore.KEY_SLEEP_TIMER_END])
        }
    }

    @Test
    fun theAmbientSoundAndVolumeAreKeptButNeverStartByThemselves() = runTest {
        val saved = mutableMapOf<String, String>()
        TestBayaanRepository().use { repo ->
            val prefs = SavedPreferencesRepository(repo, saved)
            val harness = createControllerHarness(repo = prefs)
            harness.controller.dispatchSuspending(
                AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.1f),
            )
            advanceTimeBy(1_000L)
            runCurrent()

            val relaunched = createControllerHarness(repo = prefs)
            runCurrent()
            val ambient = relaunched.controller.uiState.value.ambient
            assertEquals(0.1f, ambient.volume, 0.001f)
            assertEquals(AmbientSound.RAIN, ambient.sound)
            assertFalse(ambient.isEnabled)
            assertNull(relaunched.ambientBackend.lastLoadedUri)
        }
    }

    // ── 2c. Listening History, Files of Queue Tracks & Uploads ───────────────

    @Test
    fun theRestoredTrackLoadsPausedOnceACarIsConnected() = runTest {
        val track = """{"url":"https://cdn.bayaan.app/audio/alafasy/2.mp3","title":"Surah 2",""" +
            """"artist":"Mishary Alafasy","reciterId":"alafasy","surahId":"2","rewayatId":"alafasy-hafs"}"""
        val saved = mutableMapOf(
            "player-store" to """{"state":{"queue":{"tracks":[$track],"currentIndex":0},""" +
                """"playback":{"position":93.5,"duration":300}},"version":0}""",
        )
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(
                repo = SavedPreferencesRepository(repo, saved),
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            assertFalse(harness.controller.awaitRestoredSession())
            harness.controller.restoreSession()
            assertTrue(harness.controller.awaitRestoredSession())
            runCurrent()
            assertTrue(harness.engine.loadedTrackIds.isEmpty())

            harness.controller.dispatchSuspending(AudioCommand.SetCarMode(true))
            runCurrent()
            assertEquals(listOf(93_500L), harness.engine.loadedStartPositions)
            assertFalse(harness.engine.isPlaying)
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)

            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertEquals(1, harness.engine.loadedTrackIds.size)
            assertTrue(harness.engine.isPlaying)
        }
    }

    @Test
    fun aServiceThatAttachesLaterPlaysTheDownloadedFile() = runTest {
        val remoteUrl = "https://cdn.bayaan.app/audio/alafasy/002.mp3"
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(
                repo = DownloadsRepository(repo, remoteUrl, downloadedFile = "/files/002.mp3"),
            )
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()

            harness.controller.detachServiceBackends()
            val liveEngine = FakePrimaryPlaybackEngine()
            harness.controller.attachServiceBackends(liveEngine, RecordingLockScreenSink())
            runCurrent()
            assertEquals(listOf<String?>("/files/002.mp3"), liveEngine.loadedTracks.map { it.localPath })
            assertFalse(liveEngine.isPlaying)
        }

        val savedTrack = """{"url":"$remoteUrl","title":"Surah 2","artist":"Mishary Alafasy",""" +
            """"reciterId":"alafasy","surahId":"2","rewayatId":"alafasy-hafs"}"""
        val saved = mutableMapOf(
            "player-store" to """{"state":{"queue":{"tracks":[$savedTrack],"currentIndex":0},""" +
                """"playback":{"position":93.5,"duration":300}},"version":0}""",
        )
        TestBayaanRepository().use { repo ->
            val downloads = DownloadsRepository(repo, remoteUrl)
            val harness = createControllerHarness(
                repo = SavedPreferencesRepository(downloads, saved),
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            harness.controller.restoreSession()
            harness.controller.detachServiceBackends()
            harness.controller.dispatchSuspending(AudioCommand.SetCarMode(true))
            downloads.downloadedFile = "/files/002.mp3"

            val liveEngine = FakePrimaryPlaybackEngine()
            harness.controller.attachServiceBackends(liveEngine, RecordingLockScreenSink())
            runCurrent()
            assertEquals(listOf<String?>("/files/002.mp3"), liveEngine.loadedTracks.map { it.localPath })
            assertEquals(listOf(93_500L), liveEngine.loadedStartPositions)
            assertFalse(liveEngine.isPlaying)
        }
    }

    @Test
    fun aServiceThatAttachesLaterFindsADownloadMadeSinceTheLastLoad() = runTest {
        val remoteUrl = "https://cdn.bayaan.app/audio/alafasy/002.mp3"
        TestBayaanRepository().use { repo ->
            val downloads = DownloadsRepository(repo, remoteUrl)
            val harness = createControllerHarness(repo = downloads)
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            assertEquals(listOf<String?>(null), harness.engine.loadedTracks.map { it.localPath })

            downloads.downloadedFile = "/files/002.mp3"
            harness.controller.detachServiceBackends()
            val liveEngine = FakePrimaryPlaybackEngine()
            harness.controller.attachServiceBackends(liveEngine, RecordingLockScreenSink())
            runCurrent()
            assertEquals(listOf<String?>("/files/002.mp3"), liveEngine.loadedTracks.map { it.localPath })
            assertFalse(liveEngine.isPlaying)
        }
    }

    @Test
    fun theOldPlayerStoreDoesNotReplaceTheSpeedSetSinceTheUpgrade() = runTest {
        // The upgrade copied 1.5x into the settings once; the user has chosen 1x there since.
        val saved = mutableMapOf(
            "player-store" to """{"state":{"queue":{"tracks":[],"currentIndex":0},""" +
                """"playback":{"rate":1.5}},"version":0}""",
        )
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(
                repo = SavedPreferencesRepository(repo, saved),
                ioDispatcher = StandardTestDispatcher(testScheduler),
            )
            harness.controller.restoreSession()
            runCurrent()

            assertEquals(1.0f, repo.observeAppSettings().value.playbackSpeed, 0.001f)
        }
    }

    // ── 8f. R2-MINOR-2: Cold-Start Pre-Bind Replay (Main, Cached Mushaf, Paused & Idle) ─

    @Test
    fun attachServiceBackendsReplaysInFlightPreBindMainAndMushafTracksWithoutReplayingStoppedIdle() = runTest {
        TestBayaanRepository().use { repo ->
            val tsDb = File(tempFolder.newFolder("prebind_replay_ts"), "timestamps_v5.db")
            repo.configureTimestampsCacheDb(tsDb.absolutePath)
            assertEquals(
                286,
                repo.timestampsCacheSurahJson(
                    "alafasy-hafs",
                    2,
                    buildSurahTimestampsJson(verseCount = 286, firstAyahStartMs = 2_000L, ayahStepMs = 1_000L),
                    "r2",
                ),
            )

            val ambientBackend = FakeAmbientAudioBackend()
            val ambientMixer = AmbientAudioMixer(
                backend = ambientBackend,
                scope = backgroundScope,
                fadeDurationMs = 0L,
            )
            // Controller starts cold with NoOpPrimaryPlaybackEngine / NoOpLockScreenSink before service binds.
            val controller = BayaanPlaybackController(
                repository = repo,
                primaryEngine = NoOpPrimaryPlaybackEngine,
                lockScreenSink = NoOpLockScreenSink,
                ambientMixer = ambientMixer,
                scope = backgroundScope,
                audioFocusCoordinator = NoOpAudioFocusCoordinator(),
                pollIntervalMs = 50L,
            )

            // 1. Cold-start Main LoadQueue + SeekTo + SetRate BEFORE service attaches
            val mainTrack = sampleSurahTrack(surah = 18, source = AudioSourceKind.MAIN, durationMs = 120_000L)
            controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(mainTrack), startIndex = 0, autoPlay = true),
            )
            controller.dispatchSuspending(AudioCommand.SeekTo(18_400L))
            controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
            runCurrent()

            val liveEngine1 = FakePrimaryPlaybackEngine(autoReadyOnLoad = true)
            val liveLockScreen1 = RecordingLockScreenSink()
            controller.attachServiceBackends(liveEngine1, liveLockScreen1)
            runCurrent()

            assertEquals(listOf(mainTrack.id), liveEngine1.loadedTrackIds)
            assertEquals(listOf(18_400L), liveEngine1.loadedStartPositions)
            assertEquals(1.5f, liveEngine1.playbackRate, 0.001f)
            assertTrue("In-flight pre-bind Main track must autoPlay on attachServiceBackends", liveEngine1.isPlaying)
            assertEquals(PlaybackStatus.PLAYING, controller.uiState.value.status)
            assertTrue("Lock screen metadata must also replay on attachServiceBackends", liveLockScreen1.updates.isNotEmpty())

            // 2. Detach -> dispatch cached Mushaf StartMushafPlayback at Ayah 255 BEFORE re-attach
            controller.detachServiceBackends()
            val expectedAyah255Ms = 2_000L + 254L * 1_000L
            controller.dispatchSuspending(
                AudioCommand.StartMushafPlayback(
                    FfiMushafPlaybackRequest(
                        rewayatId = "alafasy-hafs",
                        reciterName = "Mishary Alafasy",
                        serverUrl = "https://cdn.bayaan.app/audio/alafasy/",
                        surah = 2u,
                        startAyah = 255u,
                        rangeStartSurah = null,
                        rangeStartAyah = null,
                        rangeEndSurah = null,
                        rangeEndAyah = null,
                        verseRepeat = 1u,
                        rangeRepeat = 1u,
                        rate = 1.25f,
                        reciterRewayahName = "Hafs A'n Assem",
                        mushafRewayah = RewayahId.HAFS.toFfi(),
                        reciterId = "alafasy",
                    ),
                ),
            )
            runCurrent()

            val liveEngine2 = FakePrimaryPlaybackEngine(autoReadyOnLoad = true)
            val liveLockScreen2 = RecordingLockScreenSink()
            controller.attachServiceBackends(liveEngine2, liveLockScreen2)
            runCurrent()

            assertEquals(listOf("mushaf:alafasy-hafs:2"), liveEngine2.loadedTrackIds)
            assertEquals(listOf(expectedAyah255Ms), liveEngine2.loadedStartPositions)
            assertEquals(1.25f, liveEngine2.playbackRate, 0.001f)
            assertTrue("In-flight pre-bind cached Mushaf track must autoPlay at exact Ayah 255 offset", liveEngine2.isPlaying)
            assertEquals(FfiAudioChannel.MUSHAF, controller.uiState.value.activeChannel)
            assertTrue(liveLockScreen2.updates.any { it.metadata.source == AudioSourceKind.MUSHAF })

            // 3. Detach -> Stop back to IDLE -> re-attach MUST NOT replay any stopped track!
            controller.detachServiceBackends()
            controller.dispatchSuspending(AudioCommand.MushafStop)
            controller.dispatchSuspending(AudioCommand.Stop)
            runCurrent()
            assertEquals(FfiAudioChannel.IDLE, controller.uiState.value.activeChannel)

            val liveEngine3 = FakePrimaryPlaybackEngine(autoReadyOnLoad = true)
            controller.attachServiceBackends(liveEngine3, RecordingLockScreenSink())
            runCurrent()
            assertTrue("Idle/stopped controller must NOT replay any track on attachServiceBackends", liveEngine3.loadedTrackIds.isEmpty())
            assertFalse(liveEngine3.isPlaying)
        }
    }

    /** Preferences that outlive one in-memory engine, as the user database outlives the process. */
    private class SavedPreferencesRepository(
        private val delegate: BayaanRepository,
        private val saved: MutableMap<String, String>,
    ) : BayaanRepository by delegate {
        override fun getPreferenceSync(key: String): String? = saved[key]
        override suspend fun getPreference(key: String): String? = saved[key]
        override suspend fun setPreference(key: String, value: String) {
            saved[key] = value
        }
    }
}
