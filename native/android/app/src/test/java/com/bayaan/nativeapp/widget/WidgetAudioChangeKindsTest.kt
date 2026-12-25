// @ai-generated
package com.bayaan.nativeapp.widget

import android.app.Application
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.core.models.AudioSourceKind
import com.bayaan.core.models.PlaybackStatus
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager.WidgetAudioFingerprint
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager.widgetKindsForAudioChange
import com.bayaan.nativeapp.widget.continuelistening.ContinueListeningWidget
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Which placed widgets are redrawn when playback changes, so their play buttons keep telling the truth. */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], application = Application::class)
class WidgetAudioChangeKindsTest {

    private val surahPlaying = WidgetAudioFingerprint(
        activeSource = AudioSourceKind.MAIN,
        trackId = "mishary:hafs:018",
        status = PlaybackStatus.PLAYING,
        rate = 1f,
        adhkarCategoryId = null,
        adhkarIndex = null,
        sleepActive = false,
    )
    private val adhkarPlaying = surahPlaying.copy(
        activeSource = AudioSourceKind.ADHKAR,
        trackId = "adhkar:91",
        adhkarCategoryId = "morning-adhkar",
        adhkarIndex = 3u,
    )
    private val everyPlayButton = setOf(
        FfiWidgetKind.CONTINUE_LISTENING,
        FfiWidgetKind.QUICK_SURAH,
        FfiWidgetKind.PINNED_RECITER,
        FfiWidgetKind.AYAH_OF_THE_DAY,
        FfiWidgetKind.RECENTLY_PLAYED,
        FfiWidgetKind.LIBRARY_SHELF,
        FfiWidgetKind.BEDTIME,
        FfiWidgetKind.RECITER_SPOTLIGHT,
        FfiWidgetKind.BAYAAN_NOW,
    )

    @Test
    fun pausingRedrawsEveryWidgetWithAPlayButton() {
        val kinds = widgetKindsForAudioChange(surahPlaying, surahPlaying.copy(status = PlaybackStatus.PAUSED))
        assertEquals(everyPlayButton, kinds.toSet())
    }

    @Test
    fun anotherSurahRedrawsEveryWidgetWithAPlayButton() {
        val kinds = widgetKindsForAudioChange(surahPlaying, surahPlaying.copy(trackId = "mishary:hafs:019"))
        assertEquals(everyPlayButton, kinds.toSet())
    }

    @Test
    fun rateAndLoadingStepsRedrawOnlyTheWidgetsThatShowProgress() {
        val progress = setOf(FfiWidgetKind.CONTINUE_LISTENING, FfiWidgetKind.BAYAAN_NOW)
        assertEquals(progress, widgetKindsForAudioChange(surahPlaying, surahPlaying.copy(rate = 1.5f)).toSet())
        assertEquals(
            progress,
            widgetKindsForAudioChange(
                surahPlaying.copy(status = PlaybackStatus.PAUSED),
                surahPlaying.copy(status = PlaybackStatus.LOADING),
            ).toSet(),
        )
        assertTrue(widgetKindsForAudioChange(surahPlaying, surahPlaying).isEmpty())
    }

    @Test
    fun pausingAdhkarRedrawsTheAdhkarWidget() {
        val paused = widgetKindsForAudioChange(adhkarPlaying, adhkarPlaying.copy(status = PlaybackStatus.PAUSED))
        assertTrue(FfiWidgetKind.ADHKAR in paused)
        assertTrue(FfiWidgetKind.BAYAAN_NOW in paused)

        val takenOverByASurah = adhkarPlaying.copy(activeSource = AudioSourceKind.MAIN, trackId = "mishary:hafs:018")
        assertTrue(FfiWidgetKind.ADHKAR in widgetKindsForAudioChange(adhkarPlaying, takenOverByASurah))
    }

    @Test
    fun sleepTimerRedrawsBedtimeButNotTheOtherTiles() {
        val kinds = widgetKindsForAudioChange(surahPlaying, surahPlaying.copy(sleepActive = true))
        assertTrue(FfiWidgetKind.BEDTIME in kinds)
        assertFalse(FfiWidgetKind.QUICK_SURAH in kinds)
    }

    @Test
    fun seekRedrawsTheProgressButOrdinaryPlaybackDoesNot() {
        val progress = setOf(FfiWidgetKind.CONTINUE_LISTENING, FfiWidgetKind.BAYAAN_NOW)
        val playing = surahPlaying.copy(anchorMs = 100_000L, durationSec = 600L)
        assertTrue(widgetKindsForAudioChange(playing, playing.copy(anchorMs = 101_500L)).isEmpty())
        assertEquals(progress, widgetKindsForAudioChange(playing, playing.copy(anchorMs = 20_000L)).toSet())

        val paused = playing.copy(status = PlaybackStatus.PAUSED, anchorMs = null, pausedAtSec = 10L)
        assertEquals(progress, widgetKindsForAudioChange(paused, paused.copy(pausedAtSec = 90L)).toSet())
        assertEquals(progress, widgetKindsForAudioChange(playing, playing.copy(durationSec = 700L)).toSet())
    }

    @Test
    fun changedQueueRedrawsUpNext() {
        val playing = surahPlaying.copy(queueLen = 3, upNext = listOf("a", "b"))
        val reordered = widgetKindsForAudioChange(playing, playing.copy(upNext = listOf("b", "a")))
        assertTrue(FfiWidgetKind.CONTINUE_LISTENING in reordered)
    }

    @Test
    fun longerSleepTimerRedrawsBedtimeButItsCountdownDoesNot() {
        val timed = surahPlaying.copy(sleepActive = true, sleepEndsAtMs = 1_800_000L)
        assertTrue(widgetKindsForAudioChange(timed, timed.copy(sleepEndsAtMs = 1_801_000L)).isEmpty())
        for (changed in listOf(timed.copy(sleepEndsAtMs = 3_600_000L), timed.copy(sleepEndsAtMs = null))) {
            val kinds = widgetKindsForAudioChange(timed, changed)
            assertTrue(FfiWidgetKind.BEDTIME in kinds)
            assertTrue(FfiWidgetKind.BAYAAN_NOW in kinds)
        }
    }

    @Test
    fun firstEventOfAProcessRedrawsEverythingThatShowsPlayback() {
        assertEquals(everyPlayButton + FfiWidgetKind.ADHKAR, widgetKindsForAudioChange(null, surahPlaying).toSet())
    }

    @Test
    fun aWidgetThatShowsAPlayingSurahIsDrawnAgainAtItsEndOrAfterFiveMinutes() {
        assertEquals(31_000L, ContinueListeningWidget.playingRefreshDelayMs(remainingWallSec = 30.0))
        assertEquals(300_000L, ContinueListeningWidget.playingRefreshDelayMs(remainingWallSec = 7_200.0))
    }
}
