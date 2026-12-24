// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.core.ffi.FfiAudioChannel
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiMappedAyahTiming
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.VerseKey
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MediaServiceProjectionsTest {

    private val tracked = PlayerUiState(
        activeChannel = FfiAudioChannel.MAIN,
        activeVerseKey = VerseKey(2, 5),
        isFollowAlongAvailable = true,
        activeMappedAyah = FfiMappedAyahTiming(
            surah = 2.toUShort(),
            entryAyah = 5.toUShort(),
            timestampFromMs = 0uL,
            timestampToMs = 1_000uL,
            durationMs = 1_000uL,
            reciterVerseKey = "2:5",
            primaryHafsAyah = 5.toUShort(),
            primaryHafsKey = "2:5",
            hafsKeys = listOf("2:5"),
            unitKeys = listOf("2:5"),
            displayLabel = null,
        ),
    )

    @Test
    fun carLabelNamesOnlyAnAyahThatTheTimestampsConfirm() {
        assertEquals(5, carLabelAyah(tracked))

        assertNull(
            "a whole-surah track carries ayah 1, which is not the ayah being recited",
            carLabelAyah(
                tracked.copy(
                    activeVerseKey = VerseKey(2, 1),
                    isFollowAlongAvailable = false,
                    activeMappedAyah = null,
                ),
            ),
        )
        assertNull(carLabelAyah(tracked.copy(activeMappedAyah = null)))
        assertNull(carLabelAyah(tracked.copy(isInBasmalaIntro = true)))
        assertNull(carLabelAyah(tracked.copy(activeChannel = FfiAudioChannel.MUSHAF)))
    }

    @Test
    fun onlyLovedTrackChangesTouchTheHeartButton() {
        assertTrue(
            changesLovedTracks(
                FfiEngineEvent.UserDataChanged(
                    listOf(FfiUserDataDomain.PLAYLISTS, FfiUserDataDomain.LOVED_TRACKS),
                ),
            ),
        )
        assertFalse(changesLovedTracks(FfiEngineEvent.UserDataChanged(listOf(FfiUserDataDomain.RECENTLY_PLAYED))))
        assertFalse(changesLovedTracks(FfiEngineEvent.CatalogUpdated("1")))
    }

    @Test
    fun onlyTheMainChannelHasAQueueToShow() {
        val queue = listOf(track("a"), track("b"))
        val state = PlayerUiState(activeChannel = FfiAudioChannel.MAIN, queue = queue, queueIndex = 1)

        assertEquals(SessionQueue(queue, 1), sessionQueue(state))
        assertEquals(
            SessionQueue(emptyList(), 0),
            sessionQueue(state.copy(activeChannel = FfiAudioChannel.ADHKAR)),
        )
    }

    private fun track(id: String) = AudioTrack(
        id = id,
        source = AudioSourceKind.MAIN,
        title = id,
        subtitle = "",
        artist = "",
        url = "",
    )
}
