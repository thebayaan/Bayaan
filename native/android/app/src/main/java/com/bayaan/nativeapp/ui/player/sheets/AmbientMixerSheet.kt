package com.bayaan.nativeapp.ui.player.sheets

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.AmbientSound
import com.bayaan.nativeapp.core.AmbientState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveSheetMetrics
import com.bayaan.nativeapp.ui.player.PlayerFormat
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.roundToInt

/**
 * Single-sound Ambient Sounds Sheet (`develop-ref/components/sheets/AmbientSoundsPanel.tsx:50-560`
 * & `VISUAL_SPEC_M2_M3_M4.json:1481-1522`):
 *
 * - **ZERO duplicated Kotlin mixer state**: delegates 100% to Rust `UnifiedAudioState` +
 *   `BayaanPlaybackController` via [PlayerActions] (`onSetAmbient`, `onStopAllAmbient`,
 *   `onAmbientSheetDismissed`).
 * - Strictly single-sound selection: `None` + all 7 bundled nature sounds (`rain`, `forest`,
 *   `ocean`, `stream`, `thunder`, `fireplace`, `wind`) in a 2-column phone grid (3 columns on
 *   tablet) with all 8 exact custom 40×40 vector icons ported from `develop-ref`.
 * - Directly below the grid when a sound is active (NO card wrapper, NO multi-track sliders,
 *   NO presets): **ONE forced-LTR `40.dp` Volume slider** (`0..1`, `0.05` steps).
 * - Clean `32.dp` top corners ([PlayerModalSheet]).
 * - **Stops preview cleanly on dismiss when primary recitation is idle**
 *   (`actions.onAmbientSheetDismissed()` -> `AudioCommand.StopAmbientSamplingIfPrimaryIdle`).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun AmbientMixerSheet(
    ambient: AmbientState,
    isPrimaryActive: Boolean,
    actions: PlayerActions,
    onDismiss: () -> Unit,
    modifier: Modifier = Modifier,
    language: LanguageCode = LanguageCode.EN,
) {
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val type = Bayaan.type
    val configuration = LocalConfiguration.current
    val isTablet = AdaptiveSheetMetrics.isTabletWindow(
        widthDp = configuration.screenWidthDp,
        heightDp = configuration.screenHeightDp,
    )
    val sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    var selectedSound by remember {
        mutableStateOf(if (ambient.isEnabled) ambient.sound else null)
    }
    var volume by remember {
        mutableFloatStateOf(
            ambient.volume.takeIf { !it.isNaN() && it in 0f..1f } ?: AmbientSound.DEFAULT_VOLUME,
        )
    }

    // Keep UI synchronized with authoritative Rust/controller AmbientState updates.
    LaunchedEffect(ambient.isEnabled, ambient.sound) {
        selectedSound = if (ambient.isEnabled) ambient.sound else null
    }
    LaunchedEffect(ambient.volume) {
        if (!ambient.volume.isNaN()) {
            volume = ambient.volume.coerceIn(0f, 1f)
        }
    }

    val latestPrimaryActive by rememberUpdatedState(isPrimaryActive)
    val latestSelectedSound by rememberUpdatedState(selectedSound)
    val latestActions by rememberUpdatedState(actions)
    val dismissHandled = remember { AtomicBoolean(false) }

    fun notifyDismissForSamplingCleanup() {
        if (dismissHandled.compareAndSet(false, true)) {
            if (!latestPrimaryActive && latestSelectedSound != null) {
                latestActions.onAmbientSheetDismissed()
            }
        }
    }

    DisposableEffect(Unit) {
        onDispose { notifyDismissForSamplingCleanup() }
    }

    fun selectSound(sound: AmbientSound?) {
        dismissHandled.set(false)
        selectedSound = sound
        if (sound == null) {
            actions.onStopAllAmbient()
        } else {
            actions.onSetAmbient(sound, true, volume.coerceIn(0f, 1f))
        }
    }

    fun updateVolume(raw: Float) {
        val stepped = ((raw.coerceIn(0f, 1f) * 20f).roundToInt() / 20f).coerceIn(0f, 1f)
        // The slider reports a step more than once, and a repeat would start a sound that waits for the recitation.
        if (stepped == volume) return
        volume = stepped
        val current = selectedSound ?: return
        actions.onSetAmbient(current, true, stepped)
    }

    val options: List<AmbientTileOption> = remember(strings) {
        buildList {
            add(
                AmbientTileOption(
                    sound = null,
                    label = strings.get("sheets:ambient.none", fallback = "None"),
                ),
            )
            AmbientSound.entries.forEach { sound ->
                add(
                    AmbientTileOption(
                        sound = sound,
                        label = sound.localizedLabel(strings),
                    ),
                )
            }
        }
    }

    val columns = if (isTablet) 3 else 2
    val gridGap = if (isTablet) 8.dp else 12.dp
    val cardRadius = if (isTablet) 14.dp else 16.dp
    val cardPadV = if (isTablet) 14.dp else 16.dp
    val cardPadH = if (isTablet) 6.dp else 12.dp
    val labelSize = if (isTablet) 13f else 14f

    PlayerModalSheet(
        onDismiss = {
            notifyDismissForSamplingCleanup()
            onDismiss()
        },
        modifier = modifier,
        sheetState = sheetState,
        title = strings.get("sheets:ambient.title", fallback = "Ambient Sounds"),
        horizontalPadding = if (isTablet) 16.dp else 20.dp,
        bottomPadding = if (isTablet) 16.dp else 32.dp,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(top = if (isTablet) 16.dp else 20.dp),
        ) {
            Column(
                modifier = Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(gridGap),
            ) {
                options.chunked(columns).forEach { rowItems ->
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(gridGap),
                    ) {
                        rowItems.forEach { option ->
                            val isSelected = selectedSound == option.sound
                            AmbientTileCard(
                                option = option,
                                selected = isSelected,
                                cornerRadius = cardRadius,
                                padVertical = cardPadV,
                                padHorizontal = cardPadH,
                                labelSize = labelSize,
                                onClick = { selectSound(option.sound) },
                                modifier = Modifier.weight(1f),
                            )
                        }
                        repeat(columns - rowItems.size) {
                            Spacer(Modifier.weight(1f))
                        }
                    }
                }
            }

            // ONE forced-LTR 40.dp Volume slider directly below the grid when active (NO card wrapper)
            if (selectedSound != null) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 24.dp),
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            text = strings.get("sheets:ambient.volume", fallback = "Volume"),
                            style = type.style(15f, FontWeight.SemiBold),
                            color = colors.text,
                        )
                        Text(
                            text = PlayerFormat.percent(volume, language),
                            style = type.style(14f, FontWeight.Medium),
                            color = colors.text(0.60f),
                        )
                    }
                    SheetSlider(
                        value = volume,
                        onValueChange = ::updateVolume,
                        description = strings.get("sheets:ambient.volume", fallback = "Volume"),
                        valueRange = 0f..1f,
                        steps = 19,
                        modifier = Modifier.fillMaxWidth(),
                    )
                }
            }
        }
    }
}

@Immutable
private data class AmbientTileOption(
    val sound: AmbientSound?,
    val label: String,
)

@Composable
private fun AmbientTileCard(
    option: AmbientTileOption,
    selected: Boolean,
    cornerRadius: Dp,
    padVertical: Dp,
    padHorizontal: Dp,
    labelSize: Float,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(cornerRadius)
    val rippleIndication = remember { ripple(bounded = true, color = Color.Black.copy(alpha = 0.08f)) }

    Surface(
        modifier = modifier
            .clip(shape)
            .semantics { this.selected = selected }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rippleIndication,
                role = Role.Button,
                onClick = onClick,
            ),
        shape = shape,
        color = if (selected) colors.text(0.12f) else colors.text(0.04f),
        contentColor = colors.text,
        tonalElevation = 0.dp,
        shadowElevation = 0.dp,
        border = BorderStroke(
            width = 1.dp,
            color = if (selected) colors.text(0.30f) else colors.text(0.06f),
        ),
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(vertical = padVertical, horizontal = padHorizontal),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterVertically),
        ) {
            AmbientSoundIcon(
                soundId = option.sound?.toFfi(),
                color = colors.text,
                size = 34.dp,
            )
            Text(
                text = option.label,
                style = type.style(labelSize, if (selected) FontWeight.Bold else FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

internal fun AmbientSound.localizedLabel(strings: BayaanStrings): String = when (this) {
    AmbientSound.RAIN -> strings.get("sheets:ambient.sounds.rain", fallback = "Rain")
    AmbientSound.FOREST -> strings.get("sheets:ambient.sounds.forest", fallback = "Forest")
    AmbientSound.OCEAN -> strings.get("sheets:ambient.sounds.ocean", fallback = "Ocean")
    AmbientSound.STREAM -> strings.get("sheets:ambient.sounds.stream", fallback = "Stream")
    AmbientSound.THUNDER -> strings.get("sheets:ambient.sounds.thunder", fallback = "Thunder")
    AmbientSound.FIREPLACE -> strings.get("sheets:ambient.sounds.fireplace", fallback = "Fireplace")
    AmbientSound.WIND -> strings.get("sheets:ambient.sounds.wind", fallback = "Wind")
}
