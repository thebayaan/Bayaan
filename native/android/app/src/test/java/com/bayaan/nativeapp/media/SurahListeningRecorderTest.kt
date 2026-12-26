// @ai-generated
package com.bayaan.nativeapp.media

import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import org.junit.Assert.assertEquals
import org.junit.Test

class SurahListeningRecorderTest {
    private var now = 1_000L
    private val recorded = mutableListOf<Pair<Int, Long>>()
    private val recorder = SurahListeningRecorder(nowMs = { now }) { surah, ms -> recorded += surah to ms }

    private fun state(
        surah: Int,
        status: PlaybackStatus = PlaybackStatus.PLAYING,
        id: String = "reciter:stream:$surah",
        source: AudioSourceKind = AudioSourceKind.MAIN,
    ) = PlayerUiState(
        activeSource = source,
        status = status,
        currentTrack = AudioTrack(
            id = id,
            source = source,
            title = "",
            subtitle = "",
            artist = "",
            url = "",
            surah = surah,
        ),
    )

    @Test
    fun onlyTimeHeardCountsAndItBelongsToTheSurahThatWasPlaying() {
        recorder.onState(state(36, PlaybackStatus.LOADING))
        now += 5_000L
        recorder.onState(state(36))
        now += 7_000L
        recorder.onState(state(36, PlaybackStatus.BUFFERING))
        now += 4_000L
        recorder.onState(state(36))
        now += 3_000L
        recorder.onState(state(67))
        now += 2_000L
        recorder.onState(state(67, PlaybackStatus.PAUSED))
        now += 60_000L
        recorder.onState(state(67, PlaybackStatus.PAUSED))

        assertEquals(listOf(36 to 7_000L, 36 to 3_000L, 67 to 2_000L), recorded)
    }

    @Test
    fun aLongSurahIsSavedWhileItPlaysWithoutCountingTwice() {
        recorder.onState(state(2))
        repeat(7) {
            now += 10_000L
            recorder.onState(state(2))
        }
        recorder.onState(state(2, PlaybackStatus.PAUSED))
        assertEquals(70_000L, recorded.sumOf { it.second })
        assertEquals(listOf(30_000L, 30_000L, 10_000L), recorded.map { it.second })
    }

    @Test
    fun uploadsAndOtherPlayersDoNotCount() {
        for (other in listOf(
            state(1, id = "upload-a"),
            state(1, id = "upload:a"),
            state(1, source = AudioSourceKind.MUSHAF),
            state(1, source = AudioSourceKind.ADHKAR),
            state(0),
        )) {
            recorder.onState(other)
            now += 40_000L
            recorder.onState(other)
        }
        recorder.onState(PlayerUiState())
        assertEquals(emptyList<Pair<Int, Long>>(), recorded)
    }
}
