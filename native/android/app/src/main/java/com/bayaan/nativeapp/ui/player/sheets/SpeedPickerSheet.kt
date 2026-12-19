package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.player.rememberRustSpeedPresets
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.abs

/** Copy for [SpeedPickerSheet]; defaults are the English production strings. */
@Immutable
data class SpeedPickerStrings(
    val title: String = "Playback Speed",
    val speedSuffix: String = "x",
)

/**
 * Playback Speed sheet matching `develop-ref/components/sheets/PlaybackSpeedSheet.tsx` &
 * `VISUAL_SPEC_M8_M9_ANDROID.json`:
 *
 * - Clean `32.dp` Material 3 top corners ([PlayerModalSheet]).
 * - Preset speed chips sourced directly from Rust `audioPlaybackSpeedPresets()` (`0.5x..2x`).
 * - Centered wrap layout (`gap = 12.dp`, pill radius `25.dp`, unselected `text @ 8%`, selected
 *   `text` fill / `background` ink, `17.sp` Bold). Tapping a preset applies and dismisses.
 */
@OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)
@Composable
fun SpeedPickerSheet(
    currentSpeed: Float,
    onSpeedChange: (Float) -> Unit,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    language: LanguageCode = LanguageCode.EN,
    strings: SpeedPickerStrings = SpeedPickerStrings(),
    dismissOnPresetSelect: Boolean = true,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val i18n = LocalBayaanStrings.current
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val dismiss = rememberAnimatedSheetDismiss(sheetState, onDismiss)
    val presets = rememberRustSpeedPresets()
    val pillShape = RoundedCornerShape(25.dp)

    PlayerModalSheet(
        onDismiss = onDismiss,
        modifier = modifier,
        sheetState = sheetState,
        title = i18n.get("sheets:playbackSpeed.title", fallback = strings.title),
        bottomPadding = 32.dp,
    ) {
        FlowRow(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 20.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            presets.forEach { preset ->
                val isSelected = abs(currentSpeed - preset) < 0.01f
                val label = PlaybackSpeed.format(preset, language, strings.speedSuffix)
                val rippleIndication = remember(isSelected) {
                    ripple(
                        bounded = true,
                        color = if (isSelected) Color.White.copy(alpha = 0.16f) else Color.Black.copy(alpha = 0.08f),
                    )
                }
                Box(
                    modifier = Modifier
                        .widthIn(min = 76.dp)
                        .clip(pillShape)
                        .background(if (isSelected) colors.text else colors.text(0.08f), pillShape)
                        .semantics { this.selected = isSelected }
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            indication = rippleIndication,
                            role = Role.Button,
                            onClick = {
                                onSpeedChange(preset)
                                if (dismissOnPresetSelect) dismiss()
                            },
                        )
                        .padding(horizontal = 22.dp, vertical = 14.dp),
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = label,
                        style = type.style(17f, FontWeight.Bold),
                        color = if (isSelected) colors.background else colors.text,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}
