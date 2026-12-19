package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.runtime.Immutable
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.ui.player.formatDigits

/** One user decision in the Sleep Timer sheet. */
@Immutable
sealed interface SleepTimerChoice {
    /** Stop after [minutes] (clamped by [SleepTimerOptions.clampCustom] when dispatched). */
    @Immutable
    data class Minutes(val minutes: Int) : SleepTimerChoice

    /** Stop when the current surah finishes. */
    @Immutable
    data object EndOfSurah : SleepTimerChoice

    /** Cancel the timer. */
    @Immutable
    data object Off : SleepTimerChoice
}

/** Pure sleep-timer rules: presets, custom bounds, time formatting and the actions mapping. */
object SleepTimerOptions {
    /** Preset lengths in minutes (exact parity with production `SLEEP_TIMER_OPTIONS` & Rust). */
    val presetMinutes: List<Int> = listOf(5, 15, 30, 45, 60)

    const val MIN_CUSTOM_MINUTES: Int = 1
    const val MAX_CUSTOM_MINUTES: Int = 720
    const val DEFAULT_CUSTOM_MINUTES: Int = 20

    /** Production tolerance when matching the running timer to a preset chip (minutes). */
    const val SELECTION_TOLERANCE_MINUTES: Int = 2

    private const val MS_PER_MINUTE = 60_000L

    fun clampCustom(minutes: Int): Int = minutes.coerceIn(MIN_CUSTOM_MINUTES, MAX_CUSTOM_MINUTES)

    fun stepCustom(current: Int, delta: Int): Int = clampCustom(current + delta)

    fun canStepCustom(current: Int, delta: Int): Boolean = when {
        delta > 0 -> current < MAX_CUSTOM_MINUTES
        delta < 0 -> current > MIN_CUSTOM_MINUTES
        else -> false
    }

    fun toDurationMs(minutes: Int): Long = clampCustom(minutes) * MS_PER_MINUTE

    /**
     * Remaining-time label: `mm:ss` below one hour (`04:05`), `h:mm:ss` from one hour (`1:00:00`).
     * Negative input is treated as zero; digits follow the language's numbering system.
     */
    fun formatRemaining(remainingMs: Long, language: LanguageCode = LanguageCode.EN): String {
        val totalSeconds = (remainingMs.coerceAtLeast(0L) + 999L) / 1000L
        val hours = totalSeconds / 3600L
        val minutes = (totalSeconds % 3600L) / 60L
        val seconds = totalSeconds % 60L
        val raw = if (hours > 0L) {
            "$hours:${two(minutes)}:${two(seconds)}"
        } else {
            "${two(minutes)}:${two(seconds)}"
        }
        val numbering = language.numberingSystem
        return buildString(raw.length) { for (ch in raw) append(numbering.digit(ch)) }
    }

    /** Label for a minutes option, e.g. `15 min`. */
    fun formatMinutes(minutes: Int, language: LanguageCode = LanguageCode.EN, unit: String = "min"): String =
        "${language.numberingSystem.formatDigits(minutes)} $unit"

    /**
     * Preset chip matching the running timer via authoritative Rust [SleepTimerState.selectedOptionKey]
     * (falling back to [SleepTimerState.durationMinutes] when a pure Kotlin state snapshot is built in tests).
     */
    fun selectedPreset(state: SleepTimerState): Int? {
        if (!state.isActive || state.stopAtEndOfSurah) return null
        val fromRustKey = state.selectedOptionKey?.toIntOrNull()?.takeIf { it in presetMinutes }
        if (fromRustKey != null) return fromRustKey
        return state.durationMinutes?.takeIf { it in presetMinutes }
    }

    /** True when the running timer is the "End of Surah" mode. */
    fun isEndOfSurahSelected(state: SleepTimerState): Boolean = state.isActive && state.stopAtEndOfSurah

    /** `(durationMs, stopAtEndOfSurah)` pair sent to `PlayerActions.onSetSleepTimer`. */
    fun toTimerArguments(choice: SleepTimerChoice): Pair<Long?, Boolean> = when (choice) {
        is SleepTimerChoice.Minutes -> toDurationMs(choice.minutes) to false
        SleepTimerChoice.EndOfSurah -> null to true
        SleepTimerChoice.Off -> null to false
    }

    /** Dispatches [choice] to `actions.onSetSleepTimer(durationMs, stopAtEndOfSurah)`. */
    fun dispatch(actions: PlayerActions, choice: SleepTimerChoice) {
        val (durationMs, endOfSurah) = toTimerArguments(choice)
        actions.onSetSleepTimer(durationMs, endOfSurah)
    }

    private fun two(value: Long): String = if (value < 10L) "0$value" else value.toString()
}
