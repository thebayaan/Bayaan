package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.player.formatDigits
import com.bayaan.nativeapp.ui.player.rememberRustSleepTimerPresets
import com.bayaan.nativeapp.ui.theme.Bayaan

/** Copy for [SleepTimerSheet]; defaults are the English production strings. */
@Immutable
data class SleepTimerStrings(
    val title: String = "Sleep Timer",
    val remaining: String = "remaining",
    val endOfSurah: String = "End of Surah",
    val endOfSurahActive: String = "Stopping at the end of this surah",
    val minutesUnit: String = "min",
    val turnOff: String = "Turn Off Timer",
)

/**
 * Sleep Timer sheet matching `develop-ref/components/sheets/SleepTimerSheet.tsx` &
 * `VISUAL_SPEC_M8_M9_ANDROID.json`:
 *
 * - Clean `32.dp` top corners ([PlayerModalSheet]).
 * - Minute presets sourced from Rust `audioSleepTimerPresets()` (`5, 15, 30, 45, 60` min) in a
 *   centered wrap `FlowRow` (`gap = 12.dp`, `radius = 25.dp`, matching `SleepTimerSheet.tsx`).
 * - Active countdown status above the chips + destructive `"Turn Off Timer"` action while running.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun SleepTimerSheet(
    timer: SleepTimerState,
    onChoice: (SleepTimerChoice) -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    language: LanguageCode = LanguageCode.EN,
    strings: SleepTimerStrings = SleepTimerStrings(),
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val i18n = LocalBayaanStrings.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val dismiss = rememberAnimatedSheetDismiss(sheetState, onDismiss)
    val (presetMinutes, _) = rememberRustSleepTimerPresets()

    fun choose(choice: SleepTimerChoice) {
        onChoice(choice)
        dismiss()
    }

    val endOfSurahSelected = SleepTimerOptions.isEndOfSurahSelected(timer)
    val selectedPreset = remember(timer.isActive, timer.stopAtEndOfSurah, timer.selectedOptionKey, timer.durationMinutes, presetMinutes) {
        if (!timer.isActive || timer.stopAtEndOfSurah) {
            null
        } else {
            timer.selectedOptionKey?.toIntOrNull()?.takeIf { it in presetMinutes }
                ?: timer.durationMinutes?.takeIf { it in presetMinutes }
        }
    }
    val numbering = language.numberingSystem
    val turnOffLabel = i18n.get("sheets:sleepTimer.turnOff", fallback = strings.turnOff)

    PlayerModalSheet(
        onDismiss = onDismiss,
        modifier = modifier,
        sheetState = sheetState,
        title = i18n.get("sheets:sleepTimer.title", fallback = strings.title),
        bottomPadding = 32.dp,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(top = 18.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            if (timer.isActive && !endOfSurahSelected && timer.remainingMs > 0L) {
                val statusLabel = if (timer.remainingMs < 60_000L) {
                    val secs = ((timer.remainingMs + 999L) / 1000L).coerceAtLeast(1L)
                    i18n.plural(
                        "sheets:sleepTimer.secondsRemaining",
                        count = secs,
                        params = mapOf("count" to numbering.formatDigits(secs.toInt())),
                        fallback = "$secs seconds remaining",
                    )
                } else {
                    val mins = ((timer.remainingMs + 59_999L) / 60_000L).coerceAtLeast(1L)
                    i18n.plural(
                        "sheets:sleepTimer.minutesRemaining",
                        count = mins,
                        params = mapOf("count" to numbering.formatDigits(mins.toInt())),
                        fallback = "$mins minutes remaining",
                    )
                }
                Text(
                    text = statusLabel,
                    style = type.style(14f, FontWeight.Medium),
                    color = colors.text,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(bottom = 16.dp),
                )
            }

            FlowRow(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                presetMinutes.forEach { minutes ->
                    SleepTimerChip(
                        label = i18n.plural(
                            "sheets:sleepTimer.minutesOption",
                            count = minutes.toLong(),
                            params = mapOf("count" to numbering.formatDigits(minutes)),
                            fallback = "$minutes min",
                        ),
                        selected = selectedPreset == minutes,
                        onClick = { choose(SleepTimerChoice.Minutes(minutes)) },
                    )
                }
            }

            if (timer.isActive) {
                SheetTextAction(
                    label = turnOffLabel,
                    onClick = { choose(SleepTimerChoice.Off) },
                    destructive = true,
                )
            }
        }
    }
}

@Composable
private fun SleepTimerChip(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(25.dp)
    val rippleIndication = remember(selected) {
        ripple(
            bounded = true,
            color = if (selected) Color.White.copy(alpha = 0.16f) else Color.Black.copy(alpha = 0.08f),
        )
    }
    Box(
        modifier = Modifier
            .clip(shape)
            .background(if (selected) colors.text else colors.text(0.08f), shape)
            .semantics { this.selected = selected }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rippleIndication,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 22.dp, vertical = 14.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = type.style(16f, if (selected) FontWeight.Bold else FontWeight.SemiBold),
            color = if (selected) colors.background else colors.text,
            maxLines = 1,
        )
    }
}
