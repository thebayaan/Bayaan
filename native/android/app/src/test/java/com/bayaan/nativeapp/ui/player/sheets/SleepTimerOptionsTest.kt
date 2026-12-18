package com.bayaan.nativeapp.ui.player.sheets

import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.model.LanguageCode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SleepTimerOptionsTest {
    @Test
    fun presetsAreFiveToSixtyMinutes() {
        assertEquals(listOf(5, 15, 30, 45, 60), SleepTimerOptions.presetMinutes)
    }

    @Test
    fun customMinutesClampToOneThroughSevenTwenty() {
        assertEquals(1, SleepTimerOptions.clampCustom(0))
        assertEquals(1, SleepTimerOptions.clampCustom(-30))
        assertEquals(720, SleepTimerOptions.clampCustom(5000))
        assertEquals(37, SleepTimerOptions.clampCustom(37))
        assertEquals(1, SleepTimerOptions.stepCustom(1, -1))
        assertEquals(720, SleepTimerOptions.stepCustom(720, 1))
        assertEquals(21, SleepTimerOptions.stepCustom(20, 1))
        assertFalse(SleepTimerOptions.canStepCustom(1, -1))
        assertFalse(SleepTimerOptions.canStepCustom(720, 1))
        assertTrue(SleepTimerOptions.canStepCustom(1, 1))
        assertTrue(SleepTimerOptions.canStepCustom(720, -1))
        assertFalse(SleepTimerOptions.canStepCustom(10, 0))
    }

    @Test
    fun durationMsIsMinutesTimesSixtyThousand() {
        assertEquals(300_000L, SleepTimerOptions.toDurationMs(5))
        assertEquals(43_200_000L, SleepTimerOptions.toDurationMs(720))
        assertEquals(60_000L, SleepTimerOptions.toDurationMs(0))
        assertEquals(43_200_000L, SleepTimerOptions.toDurationMs(10_000))
    }

    @Test
    fun formatRemainingMinutesAndSeconds() {
        assertEquals("00:00", SleepTimerOptions.formatRemaining(0))
        assertEquals("00:00", SleepTimerOptions.formatRemaining(-5_000))
        assertEquals("00:01", SleepTimerOptions.formatRemaining(1_000))
        assertEquals("04:05", SleepTimerOptions.formatRemaining(245_000))
        assertEquals("59:59", SleepTimerOptions.formatRemaining(3_599_000))
        assertEquals("30:00", SleepTimerOptions.formatRemaining(1_800_000))
    }

    @Test
    fun formatRemainingRoundsPartialSecondsUp() {
        assertEquals("00:01", SleepTimerOptions.formatRemaining(1))
        assertEquals("00:02", SleepTimerOptions.formatRemaining(1_001))
    }

    @Test
    fun formatRemainingHours() {
        assertEquals("1:00:00", SleepTimerOptions.formatRemaining(3_600_000))
        assertEquals("1:01:01", SleepTimerOptions.formatRemaining(3_661_000))
        assertEquals("12:00:00", SleepTimerOptions.formatRemaining(43_200_000))
    }

    @Test
    fun formatRemainingLocalisesDigits() {
        assertEquals("\u0660\u0664:\u0660\u0665", SleepTimerOptions.formatRemaining(245_000, LanguageCode.AR))
        assertEquals("\u0661:\u0660\u0660:\u0660\u0660", SleepTimerOptions.formatRemaining(3_600_000, LanguageCode.AR))
    }

    @Test
    fun formatMinutesOption() {
        assertEquals("15 min", SleepTimerOptions.formatMinutes(15))
        assertEquals("\u0661\u0665 \u062F", SleepTimerOptions.formatMinutes(15, LanguageCode.AR, "\u062F"))
    }

    @Test
    fun selectedPresetReadsAuthoritativeRustSelectionKeyOrDuration() {
        assertEquals(
            15,
            SleepTimerOptions.selectedPreset(
                SleepTimerState(isActive = true, remainingMs = 14 * 60_000L, selectedOptionKey = "15"),
            ),
        )
        assertEquals(
            30,
            SleepTimerOptions.selectedPreset(
                SleepTimerState(isActive = true, remainingMs = 29 * 60_000L, durationMinutes = 30),
            ),
        )
        assertNull(
            SleepTimerOptions.selectedPreset(
                SleepTimerState(isActive = true, remainingMs = 22 * 60_000L, durationMinutes = 22),
            ),
        )
        assertNull(SleepTimerOptions.selectedPreset(SleepTimerState(false, 0L)))
        assertNull(
            SleepTimerOptions.selectedPreset(
                SleepTimerState(true, 30 * 60_000L, stopAtEndOfSurah = true, selectedOptionKey = "endOfSurah"),
            ),
        )
    }

    @Test
    fun endOfSurahSelection() {
        assertTrue(SleepTimerOptions.isEndOfSurahSelected(SleepTimerState(true, 0L, true)))
        assertFalse(SleepTimerOptions.isEndOfSurahSelected(SleepTimerState(false, 0L, true)))
        assertFalse(SleepTimerOptions.isEndOfSurahSelected(SleepTimerState(true, 1000L, false)))
    }

    @Test
    fun timerArgumentsMapChoices() {
        assertEquals(900_000L to false, SleepTimerOptions.toTimerArguments(SleepTimerChoice.Minutes(15)))
        assertEquals(null to true, SleepTimerOptions.toTimerArguments(SleepTimerChoice.EndOfSurah))
        assertEquals(null to false, SleepTimerOptions.toTimerArguments(SleepTimerChoice.Off))
        assertEquals(43_200_000L to false, SleepTimerOptions.toTimerArguments(SleepTimerChoice.Minutes(9999)))
    }

    @Test
    fun dispatchCallsOnSetSleepTimer() {
        val calls = mutableListOf<Pair<Long?, Boolean>>()
        val actions = PlayerActions(onSetSleepTimer = { ms, end -> calls += ms to end })
        SleepTimerOptions.dispatch(actions, SleepTimerChoice.Minutes(45))
        SleepTimerOptions.dispatch(actions, SleepTimerChoice.EndOfSurah)
        SleepTimerOptions.dispatch(actions, SleepTimerChoice.Off)
        assertEquals(listOf<Pair<Long?, Boolean>>(2_700_000L to false, null to true, null to false), calls)
    }
}
