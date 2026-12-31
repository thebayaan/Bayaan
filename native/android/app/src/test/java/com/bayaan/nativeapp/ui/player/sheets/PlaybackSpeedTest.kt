package com.bayaan.nativeapp.ui.player.sheets

import com.bayaan.nativeapp.core.model.LanguageCode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PlaybackSpeedTest {
    @Test
    fun presetsMatchProduction() {
        assertEquals(listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f), PlaybackSpeed.presets)
    }

    @Test
    fun clampKeepsRange() {
        assertEquals(0.5f, PlaybackSpeed.clamp(0.1f), 0f)
        assertEquals(2.0f, PlaybackSpeed.clamp(3.5f), 0f)
        assertEquals(1.3f, PlaybackSpeed.clamp(1.3f), 0f)
        assertEquals(PlaybackSpeed.DEFAULT, PlaybackSpeed.clamp(Float.NaN), 0f)
        assertEquals(0.5f, PlaybackSpeed.clamp(Float.NEGATIVE_INFINITY), 0f)
        assertEquals(2.0f, PlaybackSpeed.clamp(Float.POSITIVE_INFINITY), 0f)
    }

    @Test
    fun snapLandsOnFiveHundredthsGrid() {
        assertEquals(1.25f, PlaybackSpeed.snap(1.2501f), 0f)
        assertEquals(1.25f, PlaybackSpeed.snap(1.2349f), 0f)
        assertEquals(0.85f, PlaybackSpeed.snap(0.8500001f), 0f)
        assertEquals(1.0f, PlaybackSpeed.snap(1.02f), 0f)
        assertEquals(1.05f, PlaybackSpeed.snap(1.03f), 0f)
        assertEquals(0.5f, PlaybackSpeed.snap(0.2f), 0f)
        assertEquals(2.0f, PlaybackSpeed.snap(9f), 0f)
    }

    @Test
    fun sliderStepsMatchGrid() {
        // 0.5..2.0 in 0.05 increments = 30 intervals = 29 interior stops.
        assertEquals(29, PlaybackSpeed.SLIDER_STEPS)
    }

    @Test
    fun nudgeMovesOneStepWithinBounds() {
        assertEquals(1.05f, PlaybackSpeed.nudge(1.0f, 1), 0f)
        assertEquals(0.95f, PlaybackSpeed.nudge(1.0f, -1), 0f)
        assertEquals(2.0f, PlaybackSpeed.nudge(2.0f, 1), 0f)
        assertEquals(0.5f, PlaybackSpeed.nudge(0.5f, -1), 0f)
        assertEquals(1.0f, PlaybackSpeed.nudge(1.0f, 0), 0f)
        assertEquals(1.9f, PlaybackSpeed.nudge(1.85f, 1), 0f)
    }

    @Test
    fun canNudgeStopsAtBounds() {
        assertFalse(PlaybackSpeed.canNudge(0.5f, -1))
        assertTrue(PlaybackSpeed.canNudge(0.5f, 1))
        assertFalse(PlaybackSpeed.canNudge(2.0f, 1))
        assertTrue(PlaybackSpeed.canNudge(2.0f, -1))
        assertFalse(PlaybackSpeed.canNudge(1.0f, 0))
    }

    @Test
    fun walkingEveryStepUpReachesMaxExactly() {
        var speed = PlaybackSpeed.MIN
        var steps = 0
        while (PlaybackSpeed.canNudge(speed, 1)) {
            speed = PlaybackSpeed.nudge(speed, 1)
            steps++
        }
        assertEquals(30, steps)
        assertEquals(PlaybackSpeed.MAX, speed, 0f)
    }

    @Test
    fun isPresetAndSameSpeed() {
        assertTrue(PlaybackSpeed.isPreset(1.25f))
        assertTrue(PlaybackSpeed.isPreset(0.75f))
        assertFalse(PlaybackSpeed.isPreset(1.3f))
        assertFalse(PlaybackSpeed.isPreset(Float.NaN))
        assertTrue(PlaybackSpeed.sameSpeed(1.25f, 1.2500001f))
        assertFalse(PlaybackSpeed.sameSpeed(1.25f, 1.3f))
    }

    @Test
    fun formatEnglish() {
        assertEquals("1x", PlaybackSpeed.format(1.0f))
        assertEquals("0.5x", PlaybackSpeed.format(0.5f))
        assertEquals("1.25x", PlaybackSpeed.format(1.25f))
        assertEquals("1.05x", PlaybackSpeed.format(1.05f))
        assertEquals("2x", PlaybackSpeed.format(2.0f))
        assertEquals("1.75x", PlaybackSpeed.format(1.75f))
    }

    @Test
    fun formatClampsOutOfRange() {
        assertEquals("2x", PlaybackSpeed.format(5f))
        // A quarter speed is the slowest a player takes; the presets and the slider start at 0.5x.
        assertEquals("0.25x", PlaybackSpeed.format(0f))
        assertEquals("0.25x", PlaybackSpeed.format(0.25f))
    }

    @Test
    fun formatArabicUsesArabicIndicDigitsAndDecimalSeparator() {
        assertEquals("\u0661\u066B\u0662\u0665x", PlaybackSpeed.format(1.25f, LanguageCode.AR))
        assertEquals("\u0660\u066B\u0665x", PlaybackSpeed.format(0.5f, LanguageCode.AR))
        assertEquals("\u0662x", PlaybackSpeed.format(2.0f, LanguageCode.AR))
    }

    @Test
    fun formatPersianUsesExtendedDigits() {
        assertEquals("\u06F1\u066B\u06F7\u06F5x", PlaybackSpeed.format(1.75f, LanguageCode.FA))
    }

    @Test
    fun formatCommaLanguages() {
        assertEquals("1,25x", PlaybackSpeed.format(1.25f, LanguageCode.FR))
        assertEquals("0,75x", PlaybackSpeed.format(0.75f, LanguageCode.DE))
        assertEquals("1.25x", PlaybackSpeed.format(1.25f, LanguageCode.UR))
    }

    @Test
    fun formatHindiAndBengaliDigits() {
        assertEquals("\u0967.\u0968\u096Bx", PlaybackSpeed.format(1.25f, LanguageCode.HI))
        assertEquals("\u09E7.\u09E8\u09EBx", PlaybackSpeed.format(1.25f, LanguageCode.BN))
    }

    @Test
    fun formatCustomSuffix() {
        assertEquals("1.5\u00D7", PlaybackSpeed.format(1.5f, LanguageCode.EN, suffix = "\u00D7"))
    }
}
