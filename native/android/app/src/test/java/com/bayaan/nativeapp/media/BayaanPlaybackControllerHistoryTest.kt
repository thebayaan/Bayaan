// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAdhkarItemSpec
import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.nativeapp.analytics.BayaanAnalyticsEvents
import com.bayaan.nativeapp.analytics.ListenSessionEvents
import com.bayaan.nativeapp.analytics.ListenTrack
import com.bayaan.nativeapp.analytics.PlaybackListenTracker
import com.bayaan.nativeapp.analytics.SkipDirection
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.TestBayaanRepository
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.core.uploadId
import java.io.File
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Listening history, the files of queue tracks and uploads, and what is reported. */
@OptIn(ExperimentalCoroutinesApi::class)
class BayaanPlaybackControllerHistoryTest : BayaanPlaybackControllerTestBase() {

    // ── 2c. Listening History, Files of Queue Tracks & Uploads ───────────────

    @Test
    fun anUploadKeepsItsPlaceInItsOwnEntryAndMakesNoCatalogueEntry() = runTest {
        for (surah in listOf(36, null)) {
            for (trackId in listOf("upload-u1", "upload:u1")) {
                TestBayaanRepository().use { repo ->
                    val harness = createControllerHarness(repo = repo)
                    val upload = sampleSurahTrack(surah = 36, source = AudioSourceKind.MAIN, durationMs = 3_600_000L)
                        .copy(id = trackId, surah = surah, reciterId = if (surah == null) null else "alafasy")

                    harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(upload)))
                    runCurrent()
                    harness.engine.simulatedPositionMs = 2_400_000L
                    harness.controller.dispatchSuspending(AudioCommand.Pause)
                    runCurrent()

                    val entry = repo.history().single()
                    assertEquals("upload-u1", entry.id)
                    assertTrue(entry.isUserUpload)
                    assertEquals(2_400_000uL, entry.positionMs)
                    assertEquals(1u, entry.playCount)
                }
            }
        }
    }

    @Test
    fun anUploadReachedWithNextGetsItsOwnHistoryEntry() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val surah = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
            val upload = sampleSurahTrack(surah = 36, source = AudioSourceKind.MAIN)
                .copy(id = "upload-u1", surah = null, reciterId = null, title = "My recitation", artist = "")
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(surah, upload)))
            runCurrent()
            assertEquals(1, repo.history().size)

            harness.controller.dispatchSuspending(AudioCommand.SkipNext)
            runCurrent()

            val entry = repo.history().single { it.isUserUpload }
            assertEquals("upload-u1", entry.id)
            assertEquals("u1", entry.userRecitationId)
            assertEquals("My recitation", entry.titleOverride)
            assertEquals(1u, entry.playCount)
        }
    }

    @Test
    fun aRecitationWithoutARewayahHasOneHistoryEntry() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN).copy(rewayahId = null)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            harness.engine.simulatedPositionMs = 12_000L
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()
            assertEquals(12_000uL, repo.history().single().positionMs)
        }
    }

    @Test
    fun mushafPlaybackLeavesTheListeningHistoryAlone() = runTest {
        TestBayaanRepository().use { repo ->
            repo.configureTimestampsCacheDb(File(tempFolder.newFolder("mushaf_history"), "timestamps_v5.db").absolutePath)
            repo.timestampsCacheSurahJson("alafasy-hafs", 2, buildSurahTimestampsJson(286, 0L, 1_000L), "r2")
            val harness = createControllerHarness(repo = repo)
            val main = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 7_200_000L)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(main)))
            runCurrent()
            harness.engine.simulatedPositionMs = 2_400_000L
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            runCurrent()

            suspend fun listenInMushaf(command: AudioCommand) {
                harness.controller.dispatchSuspending(command)
                runCurrent()
                assertEquals(FfiAudioChannel.MUSHAF, harness.controller.uiState.value.activeChannel)
                harness.engine.simulatedPositionMs = 5_000L
                harness.controller.syncPositionNow()
                harness.controller.dispatchSuspending(AudioCommand.Pause)
                runCurrent()
                val entry = repo.history().single()
                assertEquals(2_400_000uL, entry.positionMs)
                assertEquals(1u, entry.playCount)
            }
            listenInMushaf(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MUSHAF,
                    listOf(sampleSurahTrack(surah = 2, source = AudioSourceKind.MUSHAF)),
                ),
            )
            listenInMushaf(AudioCommand.StartMushafPlayback(mushafRequest("alafasy-hafs", surah = 2, startAyah = 5)))
        }
    }

    @Test
    fun goingBackToARecitationAfterAdhkarKeepsItsPlaceAndPlayCount() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val main = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 7_200_000L)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(main)))
            runCurrent()
            harness.engine.simulatedPositionMs = 2_400_000L
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            harness.controller.dispatchSuspending(
                AudioCommand.StartAdhkarSession(
                    categoryId = "morning",
                    categoryTitle = "Morning Adhkar",
                    items = listOf(
                        FfiAdhkarItemSpec(sampleAdhkarTrack("dhikr-1", "Ayat al-Kursi").toFfi(), repeatCount = 1u),
                    ),
                ),
            )
            runCurrent()
            harness.engine.simulatedPositionMs = 12_000L

            harness.controller.dispatchSuspending(AudioCommand.ActivateSource(AudioSourceKind.MAIN))
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()

            assertEquals(main.id, harness.engine.loadedTrackIds.last())
            assertEquals(2_400_000L, harness.engine.loadedStartPositions.last())
            val entry = repo.history().single()
            assertEquals(2_400_000uL, entry.positionMs)
            assertEquals(1u, entry.playCount)
        }
    }

    @Test
    fun closingThePlayerAfterTheQueueEndedKeepsTheSurahFinished() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN, durationMs = 45_000L)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            harness.engine.simulatedPositionMs = 45_000L
            harness.engine.emitTrackEnded()
            runCurrent()
            assertEquals(PlaybackStatus.ENDED, harness.controller.uiState.value.status)

            harness.controller.dispatchSuspending(AudioCommand.Dismiss)
            runCurrent()
            assertEquals(45_000uL, repo.history().single().positionMs)
        }
    }

    @Test
    fun aSeekWhilePausedAndAPauseFromOutsideAreSaved() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 7_200_000L)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            harness.engine.simulatedPositionMs = 600_000L
            harness.controller.dispatchSuspending(AudioCommand.Pause)
            harness.controller.dispatchSuspending(AudioCommand.SeekBy(+60_000L))
            runCurrent()
            assertEquals(660_000uL, repo.history().single().positionMs)

            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            harness.engine.simulatedPositionMs = 665_000L
            harness.engine.emitExternalPause()
            runCurrent()
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertEquals(665_000uL, repo.history().single().positionMs)
        }
    }

    @Test
    fun theFileOfAQueueTrackIsChosenWhenItLoads() = runTest {
        TestBayaanRepository().use { repo ->
            val remoteUrl = "https://cdn.bayaan.app/audio/alafasy/002.mp3"
            val downloads = DownloadsRepository(repo, remoteUrl)
            val harness = createControllerHarness(repo = downloads)
            suspend fun load(track: AudioTrack): AudioTrack {
                val unique = track.copy(id = "${track.id}-${harness.engine.loadedTracks.size}")
                harness.controller.dispatchSuspending(AudioCommand.LoadQueue(track.source, listOf(unique)))
                runCurrent()
                return harness.engine.loadedTracks.last()
            }
            val surah = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)

            val removed = load(surah.copy(url = "file:/gone/002.mp3", localPath = "/gone/002.mp3"))
            assertEquals(remoteUrl, removed.url)
            assertNull(removed.localPath)

            val otherRecording = load(surah.copy(url = "https://other.host/002.mp3", localPath = "/gone/002.mp3"))
            assertEquals("https://other.host/002.mp3", otherRecording.url)
            assertNull(otherRecording.localPath)

            val upload = surah.copy(id = "upload-u1", url = "u1.mp3", localPath = "u1.mp3")
            assertEquals("u1.mp3" to "u1.mp3", load(upload).let { it.url to it.localPath })

            downloads.downloadedFile = "/files/002_alafasy.mp3"
            assertEquals("/files/002_alafasy.mp3", load(surah.copy(url = "$remoteUrl?v=2")).localPath)
            // Verse timings fit only the replaced recording, which an old download may not hold.
            val verse = surah.copy(id = "verse", source = AudioSourceKind.MUSHAF, url = "$remoteUrl?v=2")
            assertNull(load(verse).localPath)
        }
    }

    @Test
    fun deletedUploadsLeaveTheQueueAndPlaybackGoesOn() = runTest {
        val surah = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
        val tracks = listOf("upload-a", "upload-b", "upload:c").map { surah.copy(id = it) }
        val command = AudioCommand.RemoveUploadsFromQueue(setOf("a", "c"))
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks))
            runCurrent()

            harness.controller.dispatchSuspending(command)
            runCurrent()
            val state = harness.controller.uiState.value
            assertEquals(listOf("upload-b"), state.queue.map { it.id })
            assertEquals("upload-b", state.currentTrack?.id)
            assertEquals(PlaybackStatus.PLAYING, state.status)
            assertEquals(listOf("upload-a", "upload-b"), harness.engine.loadedTrackIds)

            harness.controller.dispatchSuspending(AudioCommand.RemoveUploadsFromQueue(setOf("b")))
            runCurrent()
            assertNull(harness.controller.uiState.value.currentTrack)
            assertFalse(harness.engine.isPlaying)
        }

        val preview = InMemoryPlayerBridge()
        preview.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, tracks))
        preview.dispatch(command)
        assertEquals("upload-b", preview.uiState.value.currentTrack?.id)
        assertEquals(1, preview.uiState.value.queue.size)
    }

    @Test
    fun uploadTracksAreKnownByBothIdPrefixes() {
        val track = sampleSurahTrack(surah = 1, source = AudioSourceKind.MAIN)
        assertEquals("a", track.copy(id = "upload-a").uploadId)
        assertEquals("a", track.copy(id = "upload:a").uploadId)
        assertNull(track.copy(id = "upload-").uploadId)
        assertNull(track.uploadId)
    }

    @Test
    fun resumingARecitationAtItsPlaceIsNotReportedAsASeek() = runTest {
        val reported = mutableListOf<String>()
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo, autoReadyOnLoad = false)
            harness.controller.analyticsEvents = BayaanAnalyticsEvents { event, _ -> reported += event }
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN)
            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            harness.controller.dispatchSuspending(AudioCommand.SeekTo(12_000L))
            assertTrue(reported.isEmpty())

            harness.engine.emitTrackReady(45_000L)
            runCurrent()
            harness.controller.dispatchSuspending(AudioCommand.SeekTo(20_000L))
            assertEquals(listOf("playback_seeked"), reported)
        }
    }

    @Test
    fun endsSkipsSeeksAndSwitchesAreReported() = runTest {
        val reported = mutableListOf<String>()
        val tracker = PlaybackListenTracker(
            events = object : ListenSessionEvents {
                override fun started(track: ListenTrack, isAutoplay: Boolean, positionMs: Long) = Unit
                override fun paused(track: ListenTrack, positionMs: Long, listenedMs: Long) = Unit
                override fun resumed(track: ListenTrack, positionMs: Long) = Unit
                override fun completed(track: ListenTrack, durationMs: Long, listenedMs: Long, completionPct: Int) {
                    reported += "completed:${track.surahId}"
                }
                override fun skipped(track: ListenTrack, positionMs: Long, listenedMs: Long, direction: SkipDirection) {
                    reported += "skipped:${track.surahId}:${direction.wireName}:$positionMs"
                }
                override fun listened(ms: Long, track: ListenTrack) = Unit
            },
            onMeaningfulListen = {},
        )
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            harness.controller.listenTracker = tracker
            harness.controller.analyticsEvents = BayaanAnalyticsEvents { event, _ -> reported += event }
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(
                    AudioSourceKind.MAIN,
                    (1..3).map { sampleSurahTrack(surah = it, source = AudioSourceKind.MAIN) },
                ),
            )
            runCurrent()
            tracker.onState(harness.controller.uiState.value)
            harness.engine.emitTrackEnded()
            runCurrent()
            tracker.onState(harness.controller.uiState.value)
            harness.engine.simulatedPositionMs = 9_000L
            harness.controller.dispatchSuspending(AudioCommand.SkipNext)
            runCurrent()
            assertEquals(listOf("completed:1", "skipped:2:next:9000"), reported)

            reported.clear()
            tracker.onState(harness.controller.uiState.value)
            harness.controller.dispatchSuspending(AudioCommand.SeekTo(20_000L))
            harness.controller.dispatchSuspending(AudioCommand.SetRate(1.5f))
            harness.controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.2f))
            harness.controller.dispatchSuspending(AudioCommand.SetAmbient(AmbientSound.RAIN, enabled = true, volume = 0.3f))
            harness.controller.dispatchSuspending(AudioCommand.StopAllAmbient)
            // There is no next track to skip to.
            harness.controller.dispatchSuspending(AudioCommand.SkipNext)
            assertEquals(
                listOf("playback_seeked", "rate_changed", "ambient_toggled", "ambient_toggled"),
                reported,
            )
        }
    }

    private fun TestBayaanRepository.history(): List<FfiListeningHistoryEntry> =
        nativeEngine.engine.listListeningHistory(10u)

    @Test
    fun aTrackThatOnlyWaitsKeepsThePlaceItWasLeftAt() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 7_200_000L)
            val entry = { repo.history().single { it.surahNumber?.toInt() == 2 } }
            suspend fun send(command: AudioCommand) {
                harness.controller.dispatchSuspending(command)
                runCurrent()
            }
            send(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            harness.engine.simulatedPositionMs = 600_000L
            send(AudioCommand.Pause)
            send(AudioCommand.Stop)
            assertEquals(600_000uL, entry().positionMs)

            // From a list of surahs it waits at its start, as a tap there would play it.
            send(AudioCommand.ClearQueue(AudioSourceKind.MAIN))
            send(AudioCommand.AddToQueue(tracks = listOf(track)))
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertEquals(0L, harness.controller.uiState.value.positionMs)
            assertEquals(600_000uL, entry().positionMs)
            send(AudioCommand.Stop)
            assertEquals(600_000uL, entry().positionMs)

            // From Continue Listening it waits where it was left.
            send(AudioCommand.ClearQueue(AudioSourceKind.MAIN))
            send(AudioCommand.AddToQueue(tracks = listOf(track), resumeAtMs = 600_000L))
            assertEquals(PlaybackStatus.PAUSED, harness.controller.uiState.value.status)
            assertEquals(600_000L, harness.controller.uiState.value.positionMs)
            assertEquals(600_000L, harness.engine.simulatedPositionMs)
            assertEquals(1u, entry().playCount)
            send(AudioCommand.Play)
            assertEquals(600_000uL, entry().positionMs)
            assertEquals(2u, entry().playCount)

            // Behind another track its place does not matter.
            val next = sampleSurahTrack(surah = 3, source = AudioSourceKind.MAIN)
            send(AudioCommand.AddToQueue(tracks = listOf(next), resumeAtMs = 5_000L))
            assertEquals(600_000L, harness.controller.uiState.value.positionMs)
        }
    }

    @Test
    fun theFirstTrackOfAnEmptyQueueBehindAdhkarWaitsWhereItWasLeft() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 7_200_000L)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.ADHKAR, listOf(sampleAdhkarTrack("dhikr-1", "Ayat al-Kursi"))),
            )
            harness.controller.dispatchSuspending(AudioCommand.AddToQueue(tracks = listOf(track), resumeAtMs = 600_000L))
            assertEquals(AudioSourceKind.ADHKAR, harness.controller.uiState.value.activeSource)
            assertTrue(harness.engine.isPlaying)

            harness.controller.dispatchSuspending(AudioCommand.ActivateSource(AudioSourceKind.MAIN))
            harness.controller.dispatchSuspending(AudioCommand.Play)
            runCurrent()
            assertEquals(track.id, harness.engine.loadedTrackIds.last())
            assertEquals(600_000L, harness.engine.loadedStartPositions.last())
            assertEquals(1u, repo.history().single().playCount)
        }
    }

    @Test
    fun aTrackPickedAfterItWaitedStartsAtItsBeginning() = runTest {
        TestBayaanRepository().use { repo ->
            val harness = createControllerHarness(repo = repo)
            val track = sampleSurahTrack(surah = 2, source = AudioSourceKind.MAIN, durationMs = 7_200_000L)
            harness.controller.dispatchSuspending(
                AudioCommand.LoadQueue(AudioSourceKind.ADHKAR, listOf(sampleAdhkarTrack("dhikr-1", "Ayat al-Kursi"))),
            )
            harness.controller.dispatchSuspending(AudioCommand.AddToQueue(tracks = listOf(track), resumeAtMs = 600_000L))

            harness.controller.dispatchSuspending(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(track)))
            runCurrent()
            assertEquals(AudioSourceKind.MAIN, harness.controller.uiState.value.activeSource)
            assertEquals(0L, harness.controller.uiState.value.positionMs)
            assertEquals(0L, harness.engine.simulatedPositionMs)
        }
    }
}
