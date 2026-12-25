// @ai-generated
package com.bayaan.nativeapp.media.car

import android.app.Application
import android.os.Bundle
import androidx.media3.common.util.UnstableApi
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaLibraryService.MediaLibrarySession
import androidx.media3.session.MediaSession
import com.bayaan.core.ffi.FfiCarPlayRequest
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.InMemoryPlayerBridge
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.StagedRustTestHarness
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Resume and Jump back in: which recitation the car goes on with, and from where. */
@OptIn(ExperimentalCoroutinesApi::class)
@androidx.annotation.OptIn(UnstableApi::class)
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class CarLiveJniResumeTest : CarLiveJniTestBase() {

    @Test
    fun jumpBackInRowsContinueFromWhereTheListenerIsNow() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_live_position"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = port.carBuildSnapshot(fridayAfternoon).reciters
                .first { r -> r.rewayat.count { it.surahIds.size == 114 } >= 2 }
            val (rw, otherRw) = reciter.rewayat.filter { it.surahIds.size == 114 }
            fun startOf(rewayatId: String, startAt: Double?): Long {
                assertTrue(executor.execute(FfiCarPlayRequest.Surah(reciter.id, rewayatId, 18u, startAt)))
                assertEquals(rewayatId, bridge.uiState.value.currentTrack?.rewayahId)
                return bridge.uiState.value.positionMs
            }

            assertEquals("Nothing newer is known", 30_000L, startOf(rw.id, 30.0))
            bridge.dispatch(AudioCommand.SeekTo(900_000L))
            assertEquals("The player holds this surah", 900_000L, startOf(rw.id, 30.0))
            assertEquals("Another rewayah is another recitation", 30_000L, startOf(otherRw.id, 30.0))

            rawEngine.recordListeningHistory(
                heard(reciter.id, rw.id, 18u, 1_000L).copy(positionMs = 600_000uL, durationMs = 1_800_000uL),
                incrementPlays = true,
            )
            assertEquals("The saved place is newer than the row", 600_000L, startOf(rw.id, 30.0))
            assertEquals("A plain surah starts at the beginning", 0L, startOf(rw.id, null))
            store.close()
        }
    }

    @Test
    fun resumePlaysTheRecitationItsCardShows() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_resume_card"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = port.carBuildSnapshot(fridayAfternoon).reciters
                .first { it.rewayat.first().surahIds.size == 114 }
            val rw = reciter.rewayat.first().id
            rawEngine.recordListeningHistory(heard(reciter.id, rw, 18u, 1_000L), incrementPlays = true)
            // The newest entry belongs to an upload that has been deleted.
            rawEngine.recordListeningHistory(
                heard("upload", "", 36u, 2_000L).copy(id = "upload-gone", isUserUpload = true, userRecitationId = "gone"),
                incrementPlays = true,
            )

            bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.ADHKAR, tracks = listOf(dhikr)))
            assertTrue(executor.execute(FfiCarPlayRequest.Resume(null)))
            val resumed = bridge.uiState.value
            assertEquals(AudioSourceKind.MAIN, resumed.activeSource)
            assertEquals(18, resumed.currentTrack?.surah)
            assertEquals(45_000L, resumed.positionMs)

            // Already loaded: carry on with the user's own queue.
            bridge.dispatch(
                AudioCommand.LoadQueue(source = AudioSourceKind.MAIN, tracks = listOf(resumed.currentTrack!!)),
            )
            bridge.dispatch(AudioCommand.SeekTo(70_000L))
            bridge.dispatch(AudioCommand.Pause)
            assertTrue(executor.execute(FfiCarPlayRequest.Resume(null)))
            assertTrue(bridge.uiState.value.isActivelyPlaying)
            assertEquals(1, bridge.uiState.value.queue.size)
            assertEquals(70_000L, bridge.uiState.value.positionMs)

            assertFalse("A deleted upload has nothing to resume", executor.execute(FfiCarPlayRequest.Resume("gone")))
            store.close()
        }
    }

    @Test
    fun resumeKeepsTheLoadedTrackWhenNoHistoryIsLeft() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_resume_no_history"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val port = UniFfiCarEnginePort(session.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val loaded = dhikr.copy(id = "loaded", source = AudioSourceKind.MAIN)
            bridge.dispatch(AudioCommand.LoadQueue(source = AudioSourceKind.MAIN, tracks = listOf(loaded)))
            bridge.dispatch(AudioCommand.SeekTo(30_000L))
            bridge.dispatch(AudioCommand.Pause)

            assertTrue(executor.execute(FfiCarPlayRequest.Resume(null)))
            assertEquals(listOf("loaded"), bridge.uiState.value.queue.map { it.id })
            assertTrue(bridge.uiState.value.isActivelyPlaying)
            assertEquals(30_000L, bridge.uiState.value.positionMs)
            store.close()
        }
    }

    @Test
    fun resumeFindsAnUploadAsFarBackAsTheSnapshotReads() {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_resume_old_upload"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { session ->
            val rawEngine = session.nativeEngine.engine
            val port = UniFfiCarEnginePort(rawEngine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val bridge = InMemoryPlayerBridge()
            val executor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge })
            val reciter = port.carBuildSnapshot(fridayAfternoon).reciters
                .first { it.rewayat.first().surahIds.size == 114 }
            rawEngine.upsertUserUpload(upload("old", createdAtMs = 1L))
            rawEngine.recordListeningHistory(
                heard("upload", "", 36u, 1_000L).copy(id = "upload-old", isUserUpload = true, userRecitationId = "old"),
                incrementPlays = true,
            )
            for (surah in 1..60) {
                rawEngine.recordListeningHistory(
                    heard(reciter.id, reciter.rewayat.first().id, surah.toUShort(), 2_000L + surah),
                    incrementPlays = true,
                )
            }

            assertTrue(executor.execute(FfiCarPlayRequest.Resume("old")))
            assertEquals(listOf(UserUpload.trackIdFor("old")), bridge.uiState.value.queue.map { it.id })
            assertEquals(45_000L, bridge.uiState.value.positionMs)

            // An upload without a history row plays from the start.
            rawEngine.upsertUserUpload(upload("unheard", createdAtMs = 2L))
            assertTrue(executor.execute(FfiCarPlayRequest.Resume("unheard")))
            assertEquals(listOf(UserUpload.trackIdFor("unheard")), bridge.uiState.value.queue.map { it.id })
            assertEquals(0L, bridge.uiState.value.positionMs)
            assertFalse(executor.execute(FfiCarPlayRequest.Resume("deleted")))
            store.close()
        }
    }

    @Test
    fun aResumeThatStartsTheAppWaitsForTheSavedQueue() = runTest {
        StagedRustTestHarness.openHydratedSession(
            tempRoot = tempFolder.newFolder("car_cold_resume"),
            ioDispatcher = Dispatchers.Unconfined,
            seedSampleTranslationsAndTafseer = false,
        ).use { harness ->
            val port = UniFfiCarEnginePort(harness.nativeEngine.engine)
            val store = CarSnapshotStore(engine = port, timeProvider = { fridayAfternoon })
            val saved = dhikr.copy(id = "saved", source = AudioSourceKind.MAIN)
            val player = InMemoryPlayerBridge()
            val bridge = object : PlayerBridge by player {
                override suspend fun awaitRestoredSession(): Boolean {
                    delay(1_000L)
                    player.dispatch(AudioCommand.LoadQueue(AudioSourceKind.MAIN, listOf(saved), autoPlay = false))
                    return true
                }
            }
            val callback = CarMediaLibraryCallback(
                ownPackage = context.packageName,
                snapshotStore = store,
                carSearch = CarSearch(engine = port, timeProvider = { fridayAfternoon }),
                playbackExecutor = CarPlaybackExecutor(port, store, playerBridgeProvider = { bridge }),
                playerBridgeProvider = { bridge },
                scope = backgroundScope,
                ioDispatcher = StandardTestDispatcher(testScheduler),
                engineEventsProvider = { null },
            )
            val exo = ExoPlayer.Builder(context).build()
            val session = MediaLibrarySession.Builder(context, exo, callback).setId("car-resume").build()
            try {
                callback.onPlaybackResumption(session, testController())
                advanceTimeBy(2_000L)
                runCurrent()
                assertEquals(listOf("saved"), player.uiState.value.queue.map { it.id })
                assertTrue(player.uiState.value.isActivelyPlaying)
            } finally {
                session.release()
                exo.release()
            }
        }
    }

    private fun testController(): MediaSession.ControllerInfo = MediaSession.ControllerInfo.createTestOnlyControllerInfo(
        "test.car",
        0,
        0,
        0,
        0,
        true,
        android.os.Bundle.EMPTY,
    )
}
