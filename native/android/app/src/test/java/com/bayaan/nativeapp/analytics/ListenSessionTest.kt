// @ai-generated
package com.bayaan.nativeapp.analytics

import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.PlaybackStatus
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Ports `ListenSession.test.ts`, `MeaningfulListenTracker.test.ts` and `ExpoAudioProvider.listenSession.test.tsx`. */
class ListenSessionTest {

    private class RecordedEvents : ListenSessionEvents {
        val sent = mutableListOf<String>()
        val segments = mutableListOf<Long>()

        override fun started(track: ListenTrack, isAutoplay: Boolean, positionMs: Long) {
            sent += "started ${track.surahId} ${if (isAutoplay) "autoplay" else "queue"} at $positionMs"
        }

        override fun paused(track: ListenTrack, positionMs: Long, listenedMs: Long) {
            sent += "paused ${track.surahId} at $positionMs after $listenedMs"
        }

        override fun resumed(track: ListenTrack, positionMs: Long) {
            sent += "resumed ${track.surahId} at $positionMs"
        }

        override fun completed(track: ListenTrack, durationMs: Long, listenedMs: Long, completionPct: Int) {
            sent += "completed ${track.surahId} $listenedMs of $durationMs $completionPct%"
        }

        override fun skipped(track: ListenTrack, positionMs: Long, listenedMs: Long, direction: SkipDirection) {
            sent += "skipped ${track.surahId} ${direction.wireName} at $positionMs after $listenedMs"
        }

        override fun listened(ms: Long, track: ListenTrack) {
            segments += ms
        }
    }

    private var now = 1_000_000L
    private val events = RecordedEvents()
    private val session = ListenSession(events) { now }
    private val listenTrack = ListenTrack(2, "reciter-1", "Reciter One", "hafs")

    private fun at(positionMs: Long, isBuffering: Boolean = false) =
        ListenPosition(positionMs, durationMs = 600_000L, isBuffering = isBuffering)

    @Test
    fun completionCountsListenedTimeWithoutThePause() {
        session.start(listenTrack, 0L)
        now += 50_000L
        session.playingChanged(false, at(50_000L))
        now += 600_000L
        session.playingChanged(true, at(50_000L))
        now += 49_000L
        session.end(ListenEnd.Completed(durationMs = 99_000L, autoplayNext = true))

        assertEquals(
            listOf(
                "started 2 queue at 0",
                "paused 2 at 50000 after 50000",
                "resumed 2 at 50000",
                "completed 2 99000 of 99000 100%",
            ),
            events.sent,
        )
        assertEquals(listOf(50_000L, 49_000L), events.segments)
    }

    @Test
    fun autoplayIsReportedOnceAndCanBeTakenBack() {
        session.start(listenTrack, 0L)
        session.end(ListenEnd.Completed(1_000L, autoplayNext = true))
        session.start(listenTrack, 0L)
        session.end(ListenEnd.Completed(1_000L, autoplayNext = true))
        session.cancelAutoplay()
        session.start(listenTrack, 0L)
        assertEquals(
            listOf("started 2 queue at 0", "started 2 autoplay at 0", "started 2 queue at 0"),
            events.sent.filter { it.startsWith("started") },
        )
    }

    @Test
    fun stallIsNeitherAPauseNorListenedTime() {
        session.start(listenTrack, 0L)
        now += 10_000L
        session.playingChanged(true, at(10_000L, isBuffering = true))
        now += 20_000L
        session.playingChanged(true, at(10_000L))
        now += 5_000L
        session.end(ListenEnd.Skipped(SkipDirection.NEXT, 15_000L))
        assertEquals(listOf("started 2 queue at 0", "skipped 2 next at 15000 after 15000"), events.sent)
    }

    @Test
    fun stopInTheLastTwoSecondsIsTheTrackEnd() {
        session.start(listenTrack, 0L)
        session.playingChanged(false, at(598_500L))
        assertEquals(listOf("started 2 queue at 0"), events.sent)

        session.playingChanged(true, at(598_000L))
        session.playingChanged(false, at(598_000L))
        assertEquals("paused 2 at 598000 after 0", events.sent.last())
    }

    @Test
    fun aSessionEndsOnceAndAReplacementSendsNothing() {
        session.start(listenTrack, 0L)
        now += 15_000L
        session.end(ListenEnd.Replaced)
        session.end(ListenEnd.Skipped(SkipDirection.NEXT, 15_000L))
        assertFalse(session.isOpen)
        assertEquals(listOf("started 2 queue at 0"), events.sent)
        assertEquals(listOf(15_000L), events.segments)
    }

    @Test
    fun meaningfulListenFiresOnceAtThirtySecondsOrTenPercent() {
        val fired = mutableListOf<Int>()
        val tracker = MeaningfulListenTracker { fired += it.surahId }
        tracker.updateProgress(30_000L)
        tracker.startTracking(listenTrack, 600_000L)
        tracker.updateProgress(29_999L)
        assertTrue(fired.isEmpty())
        tracker.updateProgress(30_000L)
        tracker.updateProgress(60_000L)
        assertEquals(listOf(2), fired)

        tracker.startTracking(listenTrack.copy(surahId = 112), 40_000L)
        tracker.updateProgress(3_999L)
        assertEquals(listOf(2), fired)
        tracker.updateProgress(4_000L)
        assertEquals(listOf(2, 112), fired)
    }

    // ── Player state ────────────────────────────────────────────────────────

    private val meaningful = mutableListOf<Int>()
    private val tracker = PlaybackListenTracker(events, { meaningful += it.surahId }, { now })

    private fun state(
        surah: Int?,
        status: PlaybackStatus,
        positionMs: Long,
        durationMs: Long = 120_000L,
        id: String = "track-$surah",
        source: AudioSourceKind = AudioSourceKind.MAIN,
    ) = PlayerUiState(
        activeSource = source,
        status = status,
        currentTrack = AudioTrack(
            id = id,
            source = source,
            title = "",
            subtitle = "",
            artist = "Reciter One",
            url = "",
            surah = surah,
            reciterId = "reciter-1",
            rewayahId = "hafs",
        ),
        positionMs = positionMs,
        durationMs = durationMs,
    )

    @Test
    fun finishedTrackCompletesOnceAndTheNextStartIsAutoplay() {
        tracker.onState(state(1, PlaybackStatus.LOADING, 0L, durationMs = 0L))
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        now += 119_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 119_000L))
        tracker.onTrackEnded(120_000L)
        // A position tick of the finished track that was still on its way.
        tracker.onState(state(1, PlaybackStatus.PLAYING, 119_500L))
        tracker.onState(state(2, PlaybackStatus.LOADING, 0L, durationMs = 0L))
        tracker.onState(state(2, PlaybackStatus.PLAYING, 0L))

        assertEquals(
            listOf(
                "started 1 queue at 0",
                "completed 1 119000 of 120000 99%",
                "started 2 autoplay at 0",
            ),
            events.sent,
        )
        assertEquals(listOf(1), meaningful)
    }

    @Test
    fun repeatOneStartsAgainAsAutoplay() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        now += 120_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 119_900L))
        tracker.onTrackEnded(120_000L)
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        assertEquals("started 1 autoplay at 0", events.sent.last())
    }

    @Test
    fun playAfterTheQueueEndedIsTheListenersOwn() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        tracker.onTrackEnded(120_000L)
        tracker.onState(state(1, PlaybackStatus.ENDED, 0L))
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        assertEquals("started 1 queue at 0", events.sent.last())
    }

    @Test
    fun skipReportsItsDirectionAndOnlyOneEvent() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        now += 20_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 20_000L))
        tracker.onSkipped(SkipDirection.PREVIOUS, 20_000L)
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        assertEquals(
            listOf(
                "started 1 queue at 0",
                "skipped 1 prev at 20000 after 20000",
                "started 1 queue at 0",
            ),
            events.sent,
        )
    }

    @Test
    fun anotherPlayerPausesTheMainSession() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        now += 10_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 10_000L))
        tracker.onState(state(5, PlaybackStatus.PLAYING, 3_000L, source = AudioSourceKind.MUSHAF))
        now += 60_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 10_000L))
        assertEquals(
            listOf("started 1 queue at 0", "paused 1 at 10000 after 10000", "resumed 1 at 10000"),
            events.sent,
        )
    }

    @Test
    fun trackThatPlaysOnAfterASkipGetsANewSession() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        now += 20_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 20_000L))
        tracker.onSkipped(SkipDirection.NEXT, 20_000L)
        now += 500L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 20_500L))
        assertEquals("skipped 1 next at 20000 after 20000", events.sent.last())
        now += 2_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 22_500L))
        assertEquals("started 1 queue at 22500", events.sent.last())
    }

    @Test
    fun failedSourceIsNotAPause() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        now += 10_000L
        tracker.onState(state(1, PlaybackStatus.ERROR, 10_000L))
        now += 60_000L
        tracker.onState(state(1, PlaybackStatus.PLAYING, 10_000L))
        assertEquals(listOf("started 1 queue at 0"), events.sent)
        assertEquals(listOf(10_000L), events.segments)
    }

    @Test
    fun playAfterAnotherPlayerTookOverIsNotAutoplay() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L))
        tracker.onTrackEnded(120_000L)
        tracker.onState(state(5, PlaybackStatus.PLAYING, 0L, source = AudioSourceKind.MUSHAF))
        tracker.onState(state(2, PlaybackStatus.PLAYING, 0L))
        assertEquals("started 2 queue at 0", events.sent.last())
    }

    @Test
    fun uploadsSendNothing() {
        tracker.onState(state(1, PlaybackStatus.PLAYING, 0L, id = "upload-7"))
        tracker.onState(state(1, PlaybackStatus.PLAYING, 60_000L, id = "upload-7"))
        tracker.onTrackEnded(120_000L)
        tracker.onState(state(null, PlaybackStatus.PLAYING, 0L, id = "track-without-surah"))
        assertTrue(events.sent.isEmpty())
        assertTrue(meaningful.isEmpty())
    }

    // @ai-start
    @Test
    fun reciterNameIsTheCataloguesEnglishOne() {
        val names = mutableListOf<String>()
        val named = PlaybackListenTracker(
            events = events,
            onMeaningfulListen = { names += it.reciterName },
            nowMs = { now },
            englishReciterName = { id -> "English name".takeIf { id == "reciter-1" } },
        )
        fun playToMeaningful(surah: Int, reciterId: String) {
            val playing = state(surah, PlaybackStatus.PLAYING, 0L)
            val track = playing.currentTrack!!.copy(artist = "\u0627\u0644\u0642\u0627\u0631\u0626", reciterId = reciterId)
            named.onState(playing.copy(currentTrack = track))
            named.onState(playing.copy(currentTrack = track, positionMs = 30_000L))
        }
        playToMeaningful(1, "reciter-1")
        // A reciter the catalogue does not know keeps the name the track carries.
        playToMeaningful(2, "reciter-2")

        assertEquals(listOf("English name", "\u0627\u0644\u0642\u0627\u0631\u0626"), names)
    }
    // @ai-end
}
