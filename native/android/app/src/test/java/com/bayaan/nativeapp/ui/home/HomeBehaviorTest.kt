// @ai-generated
package com.bayaan.nativeapp.ui.home

import android.app.Application
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import com.bayaan.core.ffi.FfiAdhkarSessionState
import com.bayaan.core.ffi.FfiEngineEvent // @ai
import com.bayaan.core.ffi.FfiHomeFeedOptions // @ai
import com.bayaan.core.ffi.FfiLocalTimeContext // @ai
import com.bayaan.core.ffi.FfiRandomRecitationPick
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.ui.uploads.UserUpload
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.shadows.ShadowToast

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class, qualifiers = "w411dp-h915dp-xxhdpi")
class HomeBehaviorTest : HomeScreenTestBase() {

    private fun adhkarState(source: AudioSourceKind?, status: PlaybackStatus) = PlayerUiState(
        activeSource = source,
        status = status,
        adhkarSession = FfiAdhkarSessionState(
            categoryId = "morning-adhkar",
            categoryTitle = "Morning Adhkar",
            currentIndex = 0u,
            totalItems = 3u,
            repeatCount = 1u.toUShort(),
            currentRepeat = 1u.toUShort(),
            currentTrack = null,
        ),
    )

    @Test
    fun adhkarCardFollowsTheLiveSession() = withSession { session, engine ->
        val (reciter) = twoReciters(session, engine)
        engine.recordListeningHistory(
            historyRow("recent", reciter.id, reciter.rewayat.first().id, updatedAtMs = System.currentTimeMillis()),
            incrementPlays = true,
        )
        val bridge = RecordingPlayerBridge(adhkarState(null, PlaybackStatus.IDLE))
        showHome(session, engine, bridge)
        fun assertCards(expected: Int) {
            composeRule.waitForIdle()
            composeRule.onAllNodesWithTag("home_adhkar_session_card").assertCountEquals(expected)
        }
        assertCards(0)
        bridge.setState(adhkarState(AudioSourceKind.MAIN, PlaybackStatus.PLAYING))
        assertCards(0)
        bridge.setState(adhkarState(AudioSourceKind.ADHKAR, PlaybackStatus.PLAYING))
        assertCards(1)

        // The options sheet closes with the card and does not come back with the next session.
        composeRule.onNodeWithTag("home_adhkar_session_card").performTouchInput { longClick() }
        composeRule.waitForIdle()
        composeRule.onAllNodesWithTag("home_adhkar_stop_session").assertCountEquals(1)
        bridge.setState(adhkarState(AudioSourceKind.ADHKAR, PlaybackStatus.ENDED))
        assertCards(0)
        bridge.setState(adhkarState(AudioSourceKind.ADHKAR, PlaybackStatus.PLAYING))
        assertCards(1)
        composeRule.onAllNodesWithTag("home_adhkar_stop_session").assertCountEquals(0)
    }

    @Test
    fun resumedUploadUsesTheSharedTrackIdAndMovesToTheFront() = withSession { session, engine ->
        val reciters = twoReciters(session, engine)
        val now = System.currentTimeMillis()
        val upload = UserUpload(
            id = "u1",
            localPath = "u1.mp3",
            originalFilename = "u1.mp3",
            surahNumber = 36,
            createdAtMs = now,
            updatedAtMs = now,
        )
        session.nativeEngine.engine.upsertUserUpload(upload.toFfi())
        engine.recordListeningHistory(
            historyRow(
                "upload-row", "upload", null, 36,
                positionMs = 30_000L, durationMs = 90_000L, uploadId = "u1", updatedAtMs = now - 90_000L,
            ),
            incrementPlays = true,
        )
        reciters.forEachIndexed { i, r ->
            engine.recordListeningHistory(
                historyRow("cat-$i", r.id, r.rewayat.first().id, updatedAtMs = now - 60_000L + i),
                incrementPlays = true,
            )
        }
        val bridge = RecordingPlayerBridge()
        showHome(session, engine, bridge)

        composeRule.onNodeWithTag("home_recent_playback_zone_upload-row").performClick()
        composeRule.waitForIdle()

        val track = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().single().tracks.single()
        assertEquals(UserUpload.trackIdFor("u1"), track.id)
        assertNull(track.reciterId)
        assertEquals(90_000L, track.durationMs)
        assertTrue(AudioCommand.SeekTo(30_000L) in bridge.commands)
        val first = engine.listListeningHistory(20u).first()
        assertEquals("upload-row", first.id)
        assertEquals(30_000uL, first.positionMs)

        bridge.commands.clear()
        bridge.setState(
            PlayerUiState(
                activeSource = AudioSourceKind.MAIN,
                status = PlaybackStatus.PLAYING,
                currentTrack = track,
            ),
        )
        composeRule.waitForIdle()
        composeRule.onNodeWithTag("home_recent_playback_zone_upload-row").performClick()
        composeRule.waitForIdle()
        assertEquals(listOf<AudioCommand>(AudioCommand.TogglePlayPause), bridge.commands)
    }

    private fun tapRandomHero() {
        ShadowToast.reset()
        composeRule.onNodeWithTag("home_random_recitation_hero").performClick()
        composeRule.waitForIdle()
    }

    @Test
    fun randomRecitationNamesTheFirstTrackAndUsesDownloads() = withSession { session, engine ->
        val repository = object : BayaanRepository by session.repository {
            override suspend fun resolveLocalSurahPath(reciterId: String, rewayatId: String?, surahId: Int) =
                "/downloads/$surahId.mp3"
        }
        val bridge = RecordingPlayerBridge()
        showHome(session, engine, bridge, repository = repository)
        tapRandomHero()
        val tracks = bridge.commands.filterIsInstance<AudioCommand.LoadQueue>().single().tracks
        assertEquals(15, tracks.size)
        assertTrue(tracks.all { it.localPath == "/downloads/${it.surah}.mp3" && it.url == it.localPath })
        assertEquals(
            "Playing ${tracks.first().title} by ${tracks.first().artist}",
            ShadowToast.getTextOfLatestToast(),
        )
    }

    @Test
    fun randomRecitationSaysWhenNothingWasFound() = withSession { session, engine ->
        val empty = object : HomeFeedEngine by engine {
            override fun pickRandomRecitations(count: UInt, seed: Long): List<FfiRandomRecitationPick> = emptyList()
        }
        val bridge = RecordingPlayerBridge()
        showHome(session, empty, bridge)
        tapRandomHero()
        assertEquals(
            "Failed to find random recitations. Please try again.",
            ShadowToast.getTextOfLatestToast(),
        )
        assertTrue(bridge.commands.none { it is AudioCommand.LoadQueue })
    }

    @Test
    fun randomRecitationSaysWhenNothingCanPlay() = withSession { session, engine ->
        val noUrls = object : HomeFeedEngine by engine {
            override fun buildSurahAudioUrl(reciterId: String, rewayahId: String?, surah: UShort): String = ""
        }
        val bridge = RecordingPlayerBridge()
        showHome(session, noUrls, bridge)
        tapRandomHero()
        assertEquals(
            "Failed to play random recitation. Please try again.",
            ShadowToast.getTextOfLatestToast(),
        )
        assertTrue(bridge.commands.none { it is AudioCommand.LoadQueue })
    }

    // @ai-start
    @Test
    fun aDownloadedCatalogueRebuildsTheFeed() = withSession { session, engine ->
        var feedBuilds = 0
        val counting = object : HomeFeedEngine by engine {
            override fun buildRichHomeFeed(time: FfiLocalTimeContext, options: FfiHomeFeedOptions) =
                engine.buildRichHomeFeed(time, options).also { feedBuilds++ }
        }
        showHome(session, counting, RecordingPlayerBridge())
        composeRule.waitForIdle()
        val before = feedBuilds
        assertTrue(before > 0)

        session.nativeEngine.dispatchEngineEvent(FfiEngineEvent.CatalogUpdated("api"))
        composeRule.waitForIdle()
        assertEquals(before + 1, feedBuilds)
    }
    // @ai-end
}
