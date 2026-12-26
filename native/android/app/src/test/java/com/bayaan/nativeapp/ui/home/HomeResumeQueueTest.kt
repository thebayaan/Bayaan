// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.core.ffi.FfiUserUploadType
import androidx.compose.ui.test.performClick
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeResumeQueueTest : HomeScreenTestBase() {

    @Test
    fun seeksUnlessTheTrackHadEnded() {
        assertEquals(11_000L, resumeSeekPositionMs(11_000L, 15_000L))
        assertNull(resumeSeekPositionMs(14_500L, 15_000L))
        assertNull(resumeSeekPositionMs(15_000L, 15_000L))
        assertNull(resumeSeekPositionMs(0L, 15_000L))
        assertEquals(8_000L, resumeSeekPositionMs(8_000L, 0L))
    }

    @Test
    fun matchesTheSameCatalogueRecitationOnly() {
        val row = historyRow("row", "a", "hafs", 18)
        fun matches(id: String = "a:hafs:18", reciter: String = "a", rewayah: String = "hafs", surah: Int = 18) =
            historyEntryMatchesTrack(row, mainTrack(id, reciter, rewayah, surah))
        assertTrue(matches())
        assertFalse(matches(surah = 19))
        assertFalse(matches(reciter = "b"))
        assertFalse(matches(rewayah = "warsh"))
        assertFalse("An upload tagged with the reciter is another recitation", matches(id = "upload-u1"))
        assertFalse(
            historyEntryMatchesTrack(row, mainTrack("m", "a", "hafs", 18).copy(source = AudioSourceKind.MUSHAF)),
        )
    }

    @Test
    fun matchesUploadsByEitherTrackId() {
        val row = historyRow("row", "upload", null, 18, uploadId = "u1")
        assertTrue(historyEntryMatchesTrack(row, mainTrack(UserUpload.trackIdFor("u1"), null, null, 18)))
        assertTrue(historyEntryMatchesTrack(row, mainTrack("upload:u1", null, null, 18)))
        assertFalse(historyEntryMatchesTrack(row, mainTrack("upload-u2", null, null, 18)))
    }

    @Test
    fun continuesThePausedMainQueueAfterAdhkar() = withSession { session, engine ->
        val (first, second) = twoReciters(session, engine)
        val rewayah = first.rewayat.first().id
        val now = System.currentTimeMillis()
        engine.recordListeningHistory(
            historyRow("loaded", first.id, rewayah, 36, 60_000L, 600_000L, updatedAtMs = now),
            incrementPlays = true,
        )
        engine.recordListeningHistory(
            historyRow("other", second.id, second.rewayat.first().id, 1, updatedAtMs = now - 1_000L),
            incrementPlays = true,
        )
        runBlocking {
            session.repository.audioUnifiedLoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = listOf(18, 36, 67).map { mainTrack("q:$it", first.id, rewayah, it) },
                startIndex = 1,
                autoPlay = true,
            )
        }
        val adhkarPlaying = PlayerUiState(activeSource = AudioSourceKind.ADHKAR, status = PlaybackStatus.PLAYING)
        val bridge = RecordingPlayerBridge(adhkarPlaying)
        showHome(session, engine, bridge)
        val resume = listOf<AudioCommand>(AudioCommand.ActivateSource(AudioSourceKind.MAIN), AudioCommand.Play)
        val mainPlaying = PlayerUiState(
            activeSource = AudioSourceKind.MAIN,
            status = PlaybackStatus.PLAYING,
            currentTrack = mainTrack("q:36", first.id, rewayah, 36),
        )

        // Paused by adhkar: the channel still has its position.
        composeRule.onNodeWithTag("home_recent_playback_zone_loaded").performClick()
        composeRule.waitForIdle()
        bridge.setState(mainPlaying.copy(positionMs = 75_000L))
        composeRule.waitForIdle()
        assertEquals(resume, bridge.commands)

        // Stopped before adhkar: the channel is back at the start, so the saved position is used.
        bridge.commands.clear()
        bridge.setState(adhkarPlaying)
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("home_recent_playback_zone_loaded").performClick()
        composeRule.runOnIdle { bridge.setState(mainPlaying) }
        composeRule.waitForIdle()
        assertEquals(resume + AudioCommand.SeekTo(60_000L), bridge.commands)

        // Another card replaces the queue.
        bridge.commands.clear()
        bridge.setState(adhkarPlaying)
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("home_recent_playback_zone_other").performClick()
        composeRule.waitForIdle()
        assertTrue(bridge.commands.single() is AudioCommand.LoadQueue)
    }

    @Test
    fun resumedQueuePlaysDownloadedSurahsFromTheDevice() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        engine.recordListeningHistory(
            historyRow(
                "row", reciter.id, reciter.rewayat.first().id, 18,
                updatedAtMs = System.currentTimeMillis(),
            ),
            incrementPlays = true,
        )
        val repository = object : BayaanRepository by session.repository {
            override suspend fun resolveLocalSurahPath(reciterId: String, rewayatId: String?, surahId: Int) =
                "/downloads/18.mp3".takeIf { surahId == 18 }
        }
        val bridge = RecordingPlayerBridge()
        showHome(session, engine, bridge, repository = repository)
        composeRule.onNodeWithTag("home_recent_playback_zone_row").performClick()
        composeRule.waitForIdle()

        val tracks = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().single().tracks
        assertEquals(114, tracks.size)
        assertEquals("/downloads/18.mp3", tracks.first().localPath)
        assertEquals("/downloads/18.mp3", tracks.first().url)
        assertTrue(tracks.drop(1).all { it.localPath == null && it.url.startsWith("http") })
    }

    @Test
    fun aQueuedCardCarriesThePlaceItWasLeftAt() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        engine.recordListeningHistory(
            historyRow(
                "row", reciter.id, reciter.rewayat.first().id, 18, 60_000L, 600_000L,
                updatedAtMs = System.currentTimeMillis(),
            ),
            incrementPlays = true,
        )
        val bridge = RecordingPlayerBridge()
        showHome(session, engine, bridge)
        composeRule.onNodeWithTag("home_recent_card_row").performTouchInput { longClick() }
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("home_card_action_queue").performClick()
        composeRule.waitForIdle()

        val command = bridge.commands.single() as AudioCommand.AddToQueue
        assertEquals(18, command.tracks.single().surah)
        assertEquals(60_000L, command.resumeAtMs)
    }

    /** The history keeps the names of the last time it was played. */
    @Test
    fun anOwnRecordingIsNamedByItsTagsAsTheyAreNow() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        fun save(surah: Int, reciterId: String?) = session.nativeEngine.engine.upsertUserUpload(
            FfiUserUpload(
                id = "u1",
                localPath = "u1.mp3",
                originalFilename = "u1.mp3",
                title = null,
                reciterId = reciterId,
                customReciterId = null,
                surahNumber = surah.toUShort(),
                startVerse = null,
                endVerse = null,
                durationMs = 600_000uL,
                uploadType = FfiUserUploadType.SURAH,
                category = null,
                rewayah = null,
                style = null,
                recordingType = null,
                isPersonal = true,
                createdAtMs = 1L,
                updatedAtMs = 1L,
            ),
        )
        save(surah = 2, reciterId = null)
        engine.recordListeningHistory(
            historyRow("row", "", null, 2, 60_000L, 600_000L, uploadId = "u1", updatedAtMs = System.currentTimeMillis())
                .copy(titleOverride = "Al-Baqarah", artistOverride = "My Recitations"),
            incrementPlays = true,
        )
        save(surah = 18, reciterId = reciter.id)

        val bridge = RecordingPlayerBridge()
        showHome(session, engine, bridge)
        composeRule.onNodeWithTag("home_recent_card_row").performClick()
        composeRule.waitForIdle()

        val track = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().single().tracks.single()
        assertEquals(18, track.surah)
        assertEquals("Al-Kahf", track.title)
        assertEquals(reciter.name, track.artist)
    }
}
