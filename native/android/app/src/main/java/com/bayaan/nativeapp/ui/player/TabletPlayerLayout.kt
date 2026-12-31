package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.BoxWithConstraintsScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.FormatSize
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.coerceAtLeast
import androidx.compose.ui.unit.coerceIn
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.min
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.sheets.SleepTimerOptions
import com.bayaan.nativeapp.ui.theme.Bayaan

/** From this window width the tablet player has two columns (`playerMetrics.ts`). */
internal val TwoColumnMinWidth = 900.dp
private val LargeMinWidth = 1280.dp
private val BarHeight = 52.dp
private val ArtMax = 420.dp

/** Height the Now Playing column keeps for everything under the artwork. */
private val ColumnChromeHeight = 420.dp

/** Below this inner width of the card its tools move under the transport. */
private val WrapToolsBelow = 500.dp
private val ButtonSize = 44.dp

internal fun tabletPageMargin(windowWidth: Dp): Dp = when {
    windowWidth >= LargeMinWidth -> 40.dp
    windowWidth >= TwoColumnMinWidth -> 32.dp
    else -> 24.dp
}

internal fun nowPlayingColumnWidth(windowWidth: Dp): Dp = (windowWidth * 0.4f).coerceIn(380.dp, 520.dp)

/** As wide as the column allows, and short enough to keep the buttons on screen in a low window. */
internal fun nowPlayingArtSize(columnWidth: Dp, margin: Dp, windowHeight: Dp): Dp =
    min(min(columnWidth - margin * 2, ArtMax), windowHeight - ColumnChromeHeight).coerceAtLeast(0.dp)

/** What the tablet player shows of the track, and its buttons. */
internal class TabletPlayerControls(
    val state: PlayerUiState,
    val positionMs: () -> Long,
    val actions: PlayerActions,
    val track: AudioTrack,
    val title: String,
    val artist: String,
    val rewayah: String,
    val numbering: NumberingSystem,
    val language: LanguageCode,
    val isLoved: Boolean,
    /** Null when the track cannot be loved. */
    val onToggleLove: (() -> Unit)?,
    val onOpenReciter: (() -> Unit)?,
    val isRepeatStudioActive: Boolean,
    val isAmbientActive: Boolean,
    val onSpeedPress: () -> Unit,
    val onRepeatStudioPress: () -> Unit,
    val onSleepTimerPress: () -> Unit,
    val onAmbientPress: () -> Unit,
    val isFollowAlongAvailable: Boolean,
    val isFollowAlongActive: Boolean,
    val onFollowAlongPress: () -> Unit,
    val onDisplayOptionsPress: () -> Unit,
    val onClose: () -> Unit,
    /** The "..." of the track; null without options. */
    val moreButton: (@Composable () -> Unit)?,
)

/**
 * The tablet player (`TabletPlayerLayout.tsx`), by the window's width: from 900dp a Now Playing column beside
 * the pane, below that one reading column with the transport on a card over its end. The bar above the pane
 * picks what it shows. The controls never cover the text, so there is no immersive mode.
 */
@Composable
internal fun BoxWithConstraintsScope.TabletPlayerLayout(
    controls: TabletPlayerControls,
    pane: PlayerPane,
    dismissDrag: PlayerDismissDrag,
    paneSwitcher: @Composable (Modifier) -> Unit,
    noticePill: @Composable (Modifier) -> Unit,
    movablePane: @Composable (PaddingValues, Boolean) -> Unit,
    topInset: Dp,
    bottomInset: Dp,
) {
    val isTwoColumn = maxWidth >= TwoColumnMinWidth
    val margin = tabletPageMargin(maxWidth)
    val columnWidth = if (isTwoColumn) nowPlayingColumnWidth(maxWidth) else 0.dp
    val paneMargin = ((maxWidth - columnWidth - ReadingColumnMaxWidth) / 2).coerceAtLeast(0.dp)
    var cardHeight by remember { mutableStateOf(0.dp) }
    val cardBottom = bottomInset + margin
    val density = LocalDensity.current

    Row(modifier = Modifier.fillMaxSize()) {
        if (isTwoColumn) {
            NowPlayingColumn(
                controls = controls,
                margin = margin,
                artSize = nowPlayingArtSize(columnWidth, margin, this@TabletPlayerLayout.maxHeight - topInset - bottomInset),
                dismissDrag = dismissDrag,
                modifier = Modifier.width(columnWidth).fillMaxHeight(),
            )
            VerticalDivider(thickness = 0.5.dp, color = Bayaan.colors.text(0.08f))
        }
        Column(modifier = Modifier.weight(1f).fillMaxHeight()) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .playerDismissHandle(dismissDrag)
                    .statusBarsPadding()
                    .height(BarHeight)
                    .padding(horizontal = margin)
                    .testTag("player_tablet_bar"),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(modifier = Modifier.weight(1f)) {
                    if (!isTwoColumn) CloseButton(controls.onClose)
                }
                paneSwitcher(Modifier)
                Row(
                    modifier = Modifier.weight(1f),
                    horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End),
                ) {
                    if (pane == PlayerPane.TEXT) ReadingTools(controls)
                }
            }
            Box(modifier = Modifier.weight(1f).fillMaxWidth()) {
                movablePane(
                    PaddingValues(
                        start = 12.dp + paneMargin,
                        end = 12.dp + paneMargin,
                        top = 12.dp,
                        bottom = 12.dp + if (isTwoColumn) bottomInset else cardBottom + cardHeight,
                    ),
                    false,
                )
                noticePill(Modifier.align(Alignment.TopCenter).padding(horizontal = 16.dp, vertical = 10.dp))
            }
        }
    }
    if (!isTwoColumn) {
        TransportCard(
            controls = controls,
            modifier = Modifier
                .align(Alignment.BottomCenter)
                .padding(bottom = cardBottom)
                .width(min(maxWidth - margin * 2, ReadingColumnMaxWidth))
                .playerDismissHandle(dismissDrag)
                .onSizeChanged { cardHeight = with(density) { it.height.toDp() } },
        )
    }
}

/** Artwork, names, progress, transport and listening tools, in the middle of the leading column. */
@Composable
private fun NowPlayingColumn(
    controls: TabletPlayerControls,
    margin: Dp,
    artSize: Dp,
    dismissDrag: PlayerDismissDrag,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Column(
        modifier = modifier
            .statusBarsPadding()
            .navigationBarsPadding()
            .testTag("player_now_playing_column"),
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .playerDismissHandle(dismissDrag)
                .height(BarHeight)
                .padding(horizontal = margin),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            CloseButton(controls.onClose)
        }
        BoxWithConstraints(modifier = Modifier.weight(1f).fillMaxWidth()) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState())
                    .heightIn(min = maxHeight)
                    .padding(start = margin, end = margin, bottom = 24.dp),
                verticalArrangement = Arrangement.Center,
            ) {
                NowPlayingArtwork(
                    track = controls.track,
                    size = artSize,
                    modifier = Modifier
                        .align(Alignment.CenterHorizontally)
                        .openReciterOnTap(controls.onOpenReciter)
                        .semantics { contentDescription = controls.artist }
                        .testTag("player_artwork"),
                )
                Spacer(Modifier.height(24.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                    Column(
                        modifier = Modifier.weight(1f).padding(end = 4.dp),
                        verticalArrangement = Arrangement.spacedBy(2.dp),
                    ) {
                        Text(
                            text = controls.title,
                            style = type.style(22f, FontWeight.Bold).copy(lineHeight = 28.sp),
                            color = colors.text,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                        if (controls.artist.isNotBlank()) {
                            Text(
                                text = controls.artist,
                                style = type.style(15f, FontWeight.Medium).copy(lineHeight = 20.sp),
                                color = colors.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.openReciterOnTap(controls.onOpenReciter),
                            )
                        }
                    }
                    controls.onToggleLove?.let { LoveButton(controls.isLoved, it) }
                    controls.moreButton?.invoke()
                }
                if (controls.rewayah.isNotBlank()) {
                    Text(
                        text = controls.rewayah,
                        style = type.style(12f, FontWeight.SemiBold),
                        color = colors.textSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier
                            .padding(top = 8.dp)
                            .background(colors.text(0.06f), RoundedCornerShape(6.dp))
                            .padding(horizontal = 8.dp, vertical = 3.dp),
                    )
                }
                Spacer(Modifier.height(16.dp))
                Progress(controls)
                Spacer(Modifier.height(4.dp))
                Transport(controls, TabletTransport.SPREAD)
                Row(
                    modifier = Modifier.fillMaxWidth().padding(top = 16.dp),
                    horizontalArrangement = Arrangement.SpaceBetween,
                ) {
                    LeadingTools(controls)
                    TrailingTools(controls)
                }
            }
        }
    }
}

/** The controls over the end of the reading column, in a window too narrow for two. */
@Composable
private fun TransportCard(controls: TabletPlayerControls, modifier: Modifier = Modifier) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Surface(
        modifier = modifier.testTag("player_transport_card"),
        shape = RoundedCornerShape(20.dp),
        color = colors.card,
        contentColor = colors.text,
        shadowElevation = 12.dp,
    ) {
        BoxWithConstraints(modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 16.dp, bottom = 12.dp)) {
            val wrapsTools = maxWidth < WrapToolsBelow
            Column {
                Row(
                    modifier = Modifier.padding(bottom = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Row(
                        modifier = Modifier.weight(1f).openReciterOnTap(controls.onOpenReciter),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        NowPlayingArtwork(track = controls.track, size = 64.dp)
                        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Text(
                                text = controls.title,
                                style = type.style(17f, FontWeight.Bold).copy(lineHeight = 22.sp),
                                color = colors.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = listOf(controls.artist, controls.rewayah).filter { it.isNotBlank() }.joinToString(" · "),
                                style = type.style(13f, FontWeight.Medium).copy(lineHeight = 18.sp),
                                color = colors.textSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                    controls.onToggleLove?.let { LoveButton(controls.isLoved, it) }
                    controls.moreButton?.invoke()
                }
                Progress(controls)
                if (wrapsTools) {
                    Transport(controls, TabletTransport.PACKED, Modifier.align(Alignment.CenterHorizontally))
                    Row(
                        modifier = Modifier.fillMaxWidth().padding(top = 8.dp),
                        horizontalArrangement = Arrangement.SpaceBetween,
                    ) {
                        LeadingTools(controls)
                        TrailingTools(controls)
                    }
                } else {
                    Row(
                        modifier = Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.SpaceBetween,
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { LeadingTools(controls) }
                        Transport(controls, TabletTransport.PACKED)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { TrailingTools(controls) }
                    }
                }
            }
        }
    }
}

/** The track's picture; the corners are 6% of its edge, from 8 to 20dp. */
@Composable
private fun NowPlayingArtwork(track: AudioTrack, size: Dp, modifier: Modifier = Modifier) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape((size * 0.06f).coerceIn(8.dp, 20.dp))
    Box(modifier = modifier.size(size).shadow(if (size > 64.dp) 12.dp else 2.dp, shape)) {
        if (track.isUploadWithoutArtwork()) {
            Box(
                modifier = Modifier.fillMaxSize().background(colors.card, shape),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Microphone,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(size * 0.35f),
                )
            }
        } else {
            PlayerReciterArtwork(
                url = track.artworkUrl,
                size = size,
                shape = shape,
                iconSize = size * 0.3f,
                // The tile of a reciter without a picture is see-through, and would show the shadow.
                modifier = Modifier.background(colors.background, shape),
                reciterId = track.reciterId,
                artist = track.artist,
            )
        }
    }
}

@Composable
private fun Modifier.openReciterOnTap(onOpenReciter: (() -> Unit)?): Modifier {
    if (onOpenReciter == null) return this
    val label = LocalBayaanStrings.current.get("player:a11y.openReciter", fallback = "Opens the reciter's profile")
    return clickable(onClickLabel = label, role = Role.Button, onClick = onOpenReciter)
}

@Composable
private fun CloseButton(onClose: () -> Unit) = HeaderCircleAction(
    icon = BayaanIcon.ChevronDown,
    contentDescription = LocalBayaanStrings.current.get("player:a11y.closePlayer", fallback = "Close player"),
    onClick = onClose,
)

@Composable
private fun LoveButton(isLoved: Boolean, onToggle: () -> Unit) {
    val colors = Bayaan.colors
    val label = LocalBayaanStrings.current.get("player:a11y.love", fallback = "Love")
    Box(
        modifier = Modifier
            .size(ButtonSize)
            .clip(CircleShape)
            .background(colors.text(0.06f))
            .semantics {
                contentDescription = label
                selected = isLoved
            }
            .clickable(role = Role.Button, onClick = onToggle),
        contentAlignment = Alignment.Center,
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Heart,
            contentDescription = null,
            tint = if (isLoved) colors.error else colors.text,
            filled = isLoved,
            modifier = Modifier.size(20.dp),
        )
    }
}

@Composable
private fun Progress(controls: TabletPlayerControls) = PlayerScrubber(
    positionMs = controls.positionMs,
    durationMs = controls.state.durationMs,
    onSeekTo = controls.actions.onSeekTo,
    numbering = controls.numbering,
    isTablet = true,
)

@Composable
private fun Transport(controls: TabletPlayerControls, kind: TabletTransport, modifier: Modifier = Modifier) =
    PlayerTransportControls(
        state = controls.state,
        actions = controls.actions,
        modifier = modifier,
        numbering = controls.numbering,
        tablet = kind,
    )

@Composable
private fun LeadingTools(controls: TabletPlayerControls) {
    val state = controls.state
    val tint = Bayaan.colors.tabletActiveTint() // @ai
    SpeedButton(
        playbackRate = state.playbackRate,
        language = controls.language,
        buttonSize = ButtonSize,
        onSpeedPress = controls.onSpeedPress,
        onSelectPlaybackRate = controls.actions.onSetPlaybackRate,
        tint = tint, // @ai
    )
    RepeatButton(
        repeatMode = state.repeatMode,
        repeatStudioActive = controls.isRepeatStudioActive,
        buttonSize = ButtonSize,
        iconSize = 20.dp,
        onRepeatTap = controls.actions.onCycleRepeatMode,
        onRepeatStudioPress = controls.onRepeatStudioPress,
        tint = tint, // @ai
    )
}

@Composable
private fun TrailingTools(controls: TabletPlayerControls) {
    val tint = Bayaan.colors.tabletActiveTint() // @ai
    SleepTimerButton(
        sleepTimerState = controls.state.sleepTimer,
        language = controls.language,
        buttonSize = ButtonSize,
        iconSize = 20.dp,
        onSleepTimerPress = controls.onSleepTimerPress,
        onSleepTimerChoice = { SleepTimerOptions.dispatch(controls.actions, it) },
        tint = tint, // @ai
    )
    AmbientButton(controls.isAmbientActive, ButtonSize, 20.dp, controls.onAmbientPress, tint) // @ai
}

/** Follow along and the text's settings, for the Text pane only. */
@Composable
private fun ReadingTools(controls: TabletPlayerControls) {
    val colors = Bayaan.colors
    FollowAlongButton(
        followAlongAvailable = controls.isFollowAlongAvailable,
        followAlongActive = controls.isFollowAlongActive,
        buttonSize = ButtonSize,
        iconSize = 20.dp,
        onFollowAlongPress = controls.onFollowAlongPress,
        tint = colors.tabletActiveTint(), // @ai
    )
    PlayerControlPill(
        size = ButtonSize,
        shape = RoundedCornerShape(12.dp),
        active = false,
        fillWhenInactive = Color.Transparent,
        activeFill = Color.Transparent,
        contentDescription = LocalBayaanStrings.current.get("player:a11y.displayOptions", fallback = "Display options"),
        onClick = controls.onDisplayOptionsPress,
    ) {
        Icon(
            imageVector = Icons.Rounded.FormatSize,
            contentDescription = null,
            tint = colors.text,
            modifier = Modifier.size(22.dp),
        )
    }
}
