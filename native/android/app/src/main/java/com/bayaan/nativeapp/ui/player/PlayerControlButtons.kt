package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.max
import androidx.compose.ui.unit.min
import com.bayaan.nativeapp.core.SleepTimerState
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.sheets.PlaybackSpeed
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerChoice
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import kotlin.math.abs

/**
 * Exact 7-button control row (`develop-ref/components/player/v2/PlayerContent/ControlButtons/index.tsx`
 * & `VISUAL_SPEC_M8_M9_ANDROID.json`):
 *
 * - Responsive `BoxWithConstraints` sizing (`36.dp..44.dp`) + `Arrangement.SpaceEvenly` so all 7
 *   buttons fit cleanly with **zero horizontal overflow** across narrow Android phones and tablets.
 * - Active controls are the text colour on `text @ 8%`, as RN's phone player draws them ([phoneActiveTint]);
 *   the tablet player passes [tabletActiveTint] to the buttons it shares.
 * - Inline native Material 3 [PlaybackSpeedMenu] anchored on button #2 (Speed) and [SleepTimerMenu]
 *   anchored on button #4 (Sleep Timer) when [onSelectPlaybackRate] / [onSleepTimerChoice] are
 *   supplied (falling back cleanly to [onSpeedPress] / [onSleepTimerPress] sheets otherwise).
 *
 * Production order:
 * 1. `MushafLayout` (circular `BayaanMushafIcons.OptionsOutline` — 3 sliders)
 * 2. `Speed` (`PlaybackSpeedMenu` dropdown, localized decimal e.g. `١٫٢٥x`)
 * 3. `Repeat` (tap cycles `OFF -> ALL -> ONE -> OFF`; long-press opens Verse A–B Repeat Studio)
 * 4. `SleepTimer` (`SleepTimerMenu` dropdown, `Timer` filled when active)
 * 5. `Ambient` (`Ambient` filled when active -> opens `AmbientMixerSheet`)
 * 6. `FollowAlong` (`Locate`, `0.35` alpha when unavailable but still tappable, active when locked)
 * 7. `Queue` (circular `Queue`, toggles `PlayerQueueList` in place of `PlayerQuranView`)
 */
@Composable
fun PlayerControlButtonsRow(
    playbackRate: Float,
    repeatMode: RepeatMode,
    sleepTimerActive: Boolean,
    ambientActive: Boolean,
    followAlongAvailable: Boolean,
    followAlongActive: Boolean,
    showQueue: Boolean,
    onMushafLayoutPress: () -> Unit,
    onSpeedPress: () -> Unit,
    onRepeatTap: () -> Unit,
    onRepeatStudioPress: () -> Unit,
    onSleepTimerPress: () -> Unit,
    onAmbientPress: () -> Unit,
    onFollowAlongPress: () -> Unit,
    onQueuePress: () -> Unit,
    modifier: Modifier = Modifier,
    language: LanguageCode = LanguageCode.EN,
    sleepTimerState: SleepTimerState = SleepTimerState(isActive = sleepTimerActive),
    repeatStudioActive: Boolean = false,
    onSelectPlaybackRate: ((Float) -> Unit)? = null,
    onSleepTimerChoice: ((SleepTimerChoice) -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val tint = colors.phoneActiveTint() // @ai

    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .padding(vertical = 10.dp),
    ) {
        // Guarantee all 7 buttons never overflow even on 320dp-wide phones while keeping 44dp on standard screens.
        val buttonSize: Dp = min(BayaanDimens.GlassButton, max(36.dp, (maxWidth - 24.dp) / 7))
        val iconSize: Dp = if (buttonSize < 40.dp) 18.dp else 20.dp

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // 1. Mushaf Layout / Display Options (`Ionicons options-outline`, ControlButtons/index.tsx:115-119)
            PlayerControlPill(
                size = buttonSize,
                shape = CircleShape,
                active = false,
                fillWhenInactive = Color.Transparent,
                activeFill = Color.Transparent, // @ai
                contentDescription = strings.get(
                    "player:a11y.displayOptions",
                    fallback = "Display options",
                ),
                onClick = onMushafLayoutPress,
            ) {
                Icon(
                    imageVector = BayaanMushafIcons.OptionsOutline,
                    contentDescription = null,
                    tint = colors.text,
                    modifier = Modifier.size(iconSize),
                )
            }

            // 2. Speed
            SpeedButton(playbackRate, language, buttonSize, onSpeedPress, onSelectPlaybackRate, tint) // @ai

            // 3. Repeat (tap cycles none -> queue -> track; long-press opens A-B Repeat Studio)
            // @ai-start
            RepeatButton(repeatMode, repeatStudioActive, buttonSize, iconSize, onRepeatTap, onRepeatStudioPress, tint)
            // @ai-end

            // 4. Sleep Timer
            SleepTimerButton(
                sleepTimerState = sleepTimerState.copy(isActive = sleepTimerState.isActive || sleepTimerActive),
                language = language,
                buttonSize = buttonSize,
                iconSize = iconSize,
                onSleepTimerPress = onSleepTimerPress,
                onSleepTimerChoice = onSleepTimerChoice,
                tint = tint, // @ai
            )

            // 5. Ambient Sounds Sheet
            AmbientButton(ambientActive, buttonSize, iconSize, onAmbientPress, tint) // @ai

            // 6. Follow-Along (0.35 alpha when unavailable; a tap then explains why)
            // @ai-start
            FollowAlongButton(
                followAlongAvailable,
                followAlongActive,
                buttonSize,
                iconSize,
                onFollowAlongPress,
                tint,
            )
            // @ai-end

            // 7. Queue (toggles PlayerQueueList in place of PlayerQuranView)
            PlayerControlPill(
                size = buttonSize,
                shape = CircleShape,
                active = showQueue,
                fillWhenInactive = Color.Transparent,
                activeFill = Color.Transparent, // @ai
                contentDescription = strings.get("player:a11y.queue", fallback = "Queue"),
                selected = showQueue,
                onClick = onQueuePress,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Queue,
                    contentDescription = null,
                    tint = colors.text, // @ai
                    filled = showQueue,
                    modifier = Modifier.size(iconSize),
                )
            }
        }
    }
}

/** Playback speed: a menu on the button when [onSelectPlaybackRate] is given, else the sheet. */
@Composable
internal fun SpeedButton(
    playbackRate: Float,
    language: LanguageCode,
    buttonSize: Dp,
    onSpeedPress: () -> Unit,
    onSelectPlaybackRate: ((Float) -> Unit)?,
    tint: ActiveTint, // @ai
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val squareShape = RoundedCornerShape(BayaanDimens.ControlButtonRadius)
    val type = Bayaan.type
    val speedActive = abs(playbackRate - 1f) > 0.01f

    val speedLabel = PlaybackSpeed.label(playbackRate, language, strings)
    val speedDesc = "${strings.get("sheets:playbackSpeed.title", fallback = "Playback speed")} $speedLabel"
    if (onSelectPlaybackRate != null) {
        PlaybackSpeedMenu(
            currentRate = playbackRate,
            language = language,
            onSelectRate = onSelectPlaybackRate,
        ) { openMenu ->
            PlayerControlPill(
                size = buttonSize,
                shape = squareShape,
                active = speedActive,
                fillWhenInactive = Color.Transparent,
                activeFill = tint.fill, // @ai
                contentDescription = speedDesc,
                onClick = openMenu,
            ) {
                Text(
                    text = speedLabel,
                    style = type.style(if (buttonSize < 40.dp) 12f else 13f, FontWeight.SemiBold),
                    color = if (speedActive) tint.glyph else colors.text, // @ai
                    maxLines = 1,
                )
            }
        }
    } else {
        PlayerControlPill(
            size = buttonSize,
            shape = squareShape,
            active = speedActive,
            fillWhenInactive = Color.Transparent,
            activeFill = tint.fill, // @ai
            contentDescription = speedDesc,
            onClick = onSpeedPress,
        ) {
            Text(
                text = speedLabel,
                style = type.style(if (buttonSize < 40.dp) 12f else 13f, FontWeight.SemiBold),
                color = if (speedActive) tint.glyph else colors.text, // @ai
                maxLines = 1,
            )
        }
    }
}

/** Repeat: a tap steps through off, all and one; a long press opens the repeat settings. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun RepeatButton(
    repeatMode: RepeatMode,
    repeatStudioActive: Boolean,
    buttonSize: Dp,
    iconSize: Dp,
    onRepeatTap: () -> Unit,
    onRepeatStudioPress: () -> Unit,
    tint: ActiveTint, // @ai
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val squareShape = RoundedCornerShape(BayaanDimens.ControlButtonRadius)
    val repeatActive = repeatMode != RepeatMode.OFF || repeatStudioActive

    val repeatRipple = remember(buttonSize) { ripple(bounded = true, radius = buttonSize / 2) }
    Box(
        modifier = Modifier
            .size(buttonSize)
            .clip(squareShape)
            .background(
                color = if (repeatActive) tint.fill else Color.Transparent, // @ai
                shape = squareShape,
            )
            .semantics {
                contentDescription = strings.get("player:a11y.repeat", fallback = "Repeat")
                stateDescription = when {
                    repeatMode == RepeatMode.ONE ->
                        strings.get("player:a11y.repeatOne", fallback = "One")
                    repeatMode == RepeatMode.ALL ->
                        strings.get("player:a11y.repeatAll", fallback = "All")
                    repeatActive -> strings.get("sheets:repeat.title", fallback = "Repeat Settings")
                    else -> strings.get("player:a11y.repeatOff", fallback = "Off")
                }
            }
            .combinedClickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = repeatRipple,
                role = Role.Button,
                onClick = onRepeatTap,
                onLongClickLabel = strings.get("sheets:repeat.title", fallback = "Repeat Settings"),
                onLongClick = onRepeatStudioPress,
            ),
        contentAlignment = Alignment.Center,
    ) {
        BayaanIconImage(
            icon = when {
                repeatStudioActive || repeatMode == RepeatMode.AYAH_RANGE -> BayaanIcon.Repeat
                repeatMode == RepeatMode.ONE -> BayaanIcon.RepeatOne
                else -> BayaanIcon.Repeat
            },
            contentDescription = null,
            tint = if (repeatActive) tint.glyph else colors.text, // @ai
            modifier = Modifier.size(iconSize),
        )
    }
}

/** Sleep timer: a menu on the button when [onSleepTimerChoice] is given, else the sheet. */
@Composable
internal fun SleepTimerButton(
    sleepTimerState: SleepTimerState,
    language: LanguageCode,
    buttonSize: Dp,
    iconSize: Dp,
    onSleepTimerPress: () -> Unit,
    onSleepTimerChoice: ((SleepTimerChoice) -> Unit)?,
    tint: ActiveTint, // @ai
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val squareShape = RoundedCornerShape(BayaanDimens.ControlButtonRadius)
    val timerActive = sleepTimerState.isActive

    val sleepDesc = strings.get("sheets:sleepTimer.title", fallback = "Sleep timer")
    if (onSleepTimerChoice != null) {
        SleepTimerMenu(
            timer = sleepTimerState,
            language = language,
            onChoice = onSleepTimerChoice,
        ) { openMenu ->
            PlayerControlPill(
                size = buttonSize,
                shape = squareShape,
                active = timerActive,
                fillWhenInactive = Color.Transparent,
                activeFill = tint.fill, // @ai
                contentDescription = sleepDesc,
                selected = timerActive,
                onClick = openMenu,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Timer,
                    contentDescription = null,
                    tint = if (timerActive) tint.glyph else colors.text, // @ai
                    filled = timerActive,
                    modifier = Modifier.size(iconSize),
                )
            }
        }
    } else {
        PlayerControlPill(
            size = buttonSize,
            shape = squareShape,
            active = timerActive,
            fillWhenInactive = Color.Transparent,
            activeFill = tint.fill, // @ai
            contentDescription = sleepDesc,
            selected = timerActive,
            onClick = onSleepTimerPress,
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Timer,
                contentDescription = null,
                tint = if (timerActive) tint.glyph else colors.text, // @ai
                filled = timerActive,
                modifier = Modifier.size(iconSize),
            )
        }
    }
}

/** Opens the ambient sounds. */
@Composable
internal fun AmbientButton(
    ambientActive: Boolean,
    buttonSize: Dp,
    iconSize: Dp,
    onAmbientPress: () -> Unit,
    tint: ActiveTint, // @ai
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val squareShape = RoundedCornerShape(BayaanDimens.ControlButtonRadius)

    PlayerControlPill(
        size = buttonSize,
        shape = squareShape,
        active = ambientActive,
        fillWhenInactive = Color.Transparent,
        activeFill = tint.fill, // @ai
        contentDescription = strings.get("sheets:ambient.title", fallback = "Ambient sounds"),
        selected = ambientActive,
        onClick = onAmbientPress,
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Ambient,
            contentDescription = null,
            tint = if (ambientActive) tint.glyph else colors.text, // @ai
            filled = ambientActive,
            modifier = Modifier.size(iconSize),
        )
    }
}

/** Follow along: faint when the recitation has no timings, and a tap then explains why. */
@Composable
internal fun FollowAlongButton(
    followAlongAvailable: Boolean,
    followAlongActive: Boolean,
    buttonSize: Dp,
    iconSize: Dp,
    onFollowAlongPress: () -> Unit,
    tint: ActiveTint, // @ai
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val squareShape = RoundedCornerShape(BayaanDimens.ControlButtonRadius)
    val followActive = followAlongAvailable && followAlongActive

    PlayerControlPill(
        size = buttonSize,
        shape = squareShape,
        active = followActive,
        fillWhenInactive = Color.Transparent,
        activeFill = tint.fill, // @ai
        contentDescription = strings.get("player:a11y.followAlong", fallback = "Follow along"),
        selected = followActive,
        onClick = onFollowAlongPress,
        modifier = Modifier.alpha(if (followAlongAvailable) 1f else 0.35f),
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Locate,
            contentDescription = null,
            tint = if (followActive) tint.glyph else colors.text, // @ai
            modifier = Modifier.size(iconSize),
        )
    }
}

@Composable
internal fun PlayerControlPill(
    size: Dp,
    shape: Shape,
    active: Boolean,
    fillWhenInactive: Color,
    activeFill: Color,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    selected: Boolean? = null,
    content: @Composable () -> Unit,
) {
    val rippleIndication = remember(size) { ripple(bounded = true, radius = size / 2) }
    Box(
        modifier = modifier
            .size(size)
            .clip(shape)
            .background(if (active) activeFill else fillWhenInactive, shape)
            .semantics {
                this.contentDescription = contentDescription
                if (selected != null) this.selected = selected
            }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rippleIndication,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        content()
    }
}
