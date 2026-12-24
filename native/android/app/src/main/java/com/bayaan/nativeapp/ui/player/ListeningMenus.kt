package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.PopupProperties
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.player.formatDigits
import com.bayaan.nativeapp.ui.player.sheets.PlaybackSpeed
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerChoice
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.abs

private val DefaultSpeedPresets: List<Float> = listOf(0.5f, 0.75f, 1.0f, 1.25f, 1.5f, 1.75f, 2.0f)
private val DefaultSleepTimerPresets: List<Int> = listOf(5, 15, 30, 45, 60)

/**
 * Queries Rust `BayaanEngine.audioPlaybackSpeedPresets()` with safe unmounted fallback.
 */
@Composable
internal fun rememberRustSpeedPresets(): List<Float> {
    val context = LocalContext.current
    return remember(context) {
        val engine = resolveBayaanEngine(context)
        val presets = runCatching { engine?.audioPlaybackSpeedPresets()?.options }.getOrNull()
        presets?.takeIf { it.isNotEmpty() } ?: DefaultSpeedPresets
    }
}

/**
 * Queries Rust `BayaanEngine.audioSleepTimerPresets()` with safe unmounted fallback.
 */
@Composable
internal fun rememberRustSleepTimerPresets(): Pair<List<Int>, Boolean> {
    val context = LocalContext.current
    return remember(context) {
        val engine = resolveBayaanEngine(context)
        val presets = runCatching { engine?.audioSleepTimerPresets() }.getOrNull()
        val minutes = presets?.presetMinutes?.map { it.toInt() }?.takeIf { it.isNotEmpty() }
            ?: DefaultSleepTimerPresets
        val supportsEndOfSurah = presets?.supportsEndOfSurah ?: true
        minutes to supportsEndOfSurah
    }
}

/**
 * Native Android Material 3 `DropdownMenu` for Playback Speed
 * (`develop-ref/components/player/v2/ListeningMenus.tsx` + `NativeMenu.android.tsx:22-160`):
 *
 * - Anchored directly to the Speed button trigger (`PopupProperties(clippingEnabled = false)` so
 *   edge-to-edge bottom popups never clip).
 * - Populates speed options from Rust `audioPlaybackSpeedPresets()`.
 * - Displays trailing `'✓'` checkmark on the active choice in default Blue (`#2196F3`) accent.
 */
@Composable
fun PlaybackSpeedMenu(
    currentRate: Float,
    language: LanguageCode,
    onSelectRate: (Float) -> Unit,
    modifier: Modifier = Modifier,
    trigger: @Composable (openMenu: () -> Unit) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val activeAccent = colors.playerActiveAccent()
    val speeds = rememberRustSpeedPresets()
    var expanded by remember { mutableStateOf(false) }

    Box(modifier = modifier) {
        trigger { expanded = true }

        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            properties = PopupProperties(clippingEnabled = false),
            shape = RoundedCornerShape(16.dp),
            containerColor = colors.card,
            tonalElevation = 0.dp,
            shadowElevation = 8.dp,
            border = BorderStroke(1.dp, colors.text(0.10f)),
        ) {
            speeds.forEach { speed ->
                val isSelected = abs(currentRate - speed) < 0.01f
                val label = PlaybackSpeed.label(speed, language, strings)
                DropdownMenuItem(
                    text = {
                        Text(
                            text = label,
                            style = type.style(14f, if (isSelected) FontWeight.Bold else FontWeight.Medium),
                            color = if (isSelected) activeAccent else colors.text,
                        )
                    },
                    trailingIcon = if (isSelected) {
                        {
                            Text(
                                text = "\u2713",
                                style = type.style(15f, FontWeight.Bold),
                                color = activeAccent,
                            )
                        }
                    } else {
                        null
                    },
                    colors = MenuDefaults.itemColors(textColor = colors.text),
                    onClick = {
                        expanded = false
                        onSelectRate(speed)
                    },
                )
            }
        }
    }
}

/**
 * Native Android Material 3 `DropdownMenu` for Sleep Timer
 * (`develop-ref/components/player/v2/ListeningMenus.tsx` + `NativeMenu.android.tsx:22-160`):
 *
 * - Anchored directly to the Sleep Timer trigger (`PopupProperties(clippingEnabled = false)`).
 * - Populates minute presets (`5, 15, 30, 45, 60`) from Rust `audioSleepTimerPresets()`
 *   (matching `develop-ref/components/player/v2/ListeningMenus.tsx`).
 * - Displays remaining time header + trailing `'✓'` checkmark + `HorizontalDivider` + destructive
 *   `colors.error` `"Turn Off Timer"` item when active.
 */
@Composable
fun SleepTimerMenu(
    timer: SleepTimerState,
    language: LanguageCode,
    onChoice: (SleepTimerChoice) -> Unit,
    modifier: Modifier = Modifier,
    trigger: @Composable (openMenu: () -> Unit) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val activeAccent = colors.playerActiveAccent()
    val (presetMinutes, _) = rememberRustSleepTimerPresets()
    var expanded by remember { mutableStateOf(false) }

    val selectedMinutes: Int? = remember(timer.isActive, timer.stopAtEndOfSurah, timer.selectedOptionKey, timer.durationMinutes, presetMinutes) {
        if (!timer.isActive || timer.stopAtEndOfSurah) {
            null
        } else {
            timer.selectedOptionKey?.toIntOrNull()?.takeIf { it in presetMinutes }
                ?: timer.durationMinutes?.takeIf { it in presetMinutes }
        }
    }
    val endOfSurahSelected = timer.isActive && timer.stopAtEndOfSurah
    val numbering = language.numberingSystem

    Box(modifier = modifier) {
        trigger { expanded = true }

        DropdownMenu(
            expanded = expanded,
            onDismissRequest = { expanded = false },
            properties = PopupProperties(clippingEnabled = false),
            shape = RoundedCornerShape(16.dp),
            containerColor = colors.card,
            tonalElevation = 0.dp,
            shadowElevation = 8.dp,
            border = BorderStroke(1.dp, colors.text(0.10f)),
        ) {
            if (timer.isActive) {
                val statusLabel = when {
                    endOfSurahSelected -> strings.get("sheets:sleepTimer.title", fallback = "Sleep Timer")
                    timer.remainingMs < 60_000L -> {
                        val secs = ((timer.remainingMs.coerceAtLeast(0L) + 999L) / 1000L).coerceAtLeast(1L)
                        strings.plural(
                            "sheets:sleepTimer.secondsRemaining",
                            count = secs,
                            params = mapOf("count" to numbering.formatDigits(secs.toInt())),
                            fallback = "$secs seconds remaining",
                        )
                    }
                    else -> {
                        val mins = ((timer.remainingMs + 59_999L) / 60_000L).coerceAtLeast(1L)
                        strings.plural(
                            "sheets:sleepTimer.minutesRemaining",
                            count = mins,
                            params = mapOf("count" to numbering.formatDigits(mins.toInt())),
                            fallback = "$mins minutes remaining",
                        )
                    }
                }
                DropdownMenuItem(
                    text = {
                        Text(
                            text = statusLabel,
                            style = type.style(12.5f, FontWeight.SemiBold),
                            color = activeAccent,
                        )
                    },
                    enabled = false,
                    onClick = {},
                )
                HorizontalDivider(thickness = 1.dp, color = colors.text(0.08f))
            }

            presetMinutes.forEach { minutes ->
                val isSelected = selectedMinutes == minutes
                val label = strings.plural(
                    "sheets:sleepTimer.minutesOption",
                    count = minutes.toLong(),
                    params = mapOf("count" to numbering.formatDigits(minutes)),
                    fallback = "$minutes min",
                )
                DropdownMenuItem(
                    text = {
                        Text(
                            text = label,
                            style = type.style(14f, if (isSelected) FontWeight.Bold else FontWeight.Medium),
                            color = if (isSelected) activeAccent else colors.text,
                        )
                    },
                    trailingIcon = if (isSelected) {
                        {
                            Text(
                                text = "\u2713",
                                style = type.style(15f, FontWeight.Bold),
                                color = activeAccent,
                            )
                        }
                    } else {
                        null
                    },
                    colors = MenuDefaults.itemColors(textColor = colors.text),
                    onClick = {
                        expanded = false
                        onChoice(SleepTimerChoice.Minutes(minutes))
                    },
                )
            }

            if (timer.isActive) {
                HorizontalDivider(thickness = 1.dp, color = colors.text(0.08f))
                DropdownMenuItem(
                    text = {
                        Text(
                            text = strings.get("sheets:sleepTimer.turnOff", fallback = "Turn Off Timer"),
                            style = type.style(14f, FontWeight.SemiBold),
                            color = colors.error,
                        )
                    },
                    colors = MenuDefaults.itemColors(textColor = colors.error),
                    onClick = {
                        expanded = false
                        onChoice(SleepTimerChoice.Off)
                    },
                )
            }
        }
    }
}
