package com.bayaan.nativeapp.ui.player

import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.PlatformTextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.NumberingSystem
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RepeatMode
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.reciters.ReciterPortraitAssets
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.abs
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

private const val SEEK_INTERVAL_SECONDS = 15

/** A released scrubber waits this long at most for the player to report the position it asked for. */
private const val SEEK_PENDING_TIMEOUT_MS = 2_000L
private const val SEEK_ARRIVED_MS = 1_500L
private val SeekArrowStroke = Stroke(width = 1.6f, cap = StrokeCap.Butt)

/**
 * Exact `SeekForwardIcon` SVG path from `develop-ref/components/Icons.tsx:249-263` (`viewBox="0 0 100 100"`).
 * Horizontally mirrored around `x = 50` for `SeekBackwardIcon` (exact mathematical equivalence to
 * `translate(135, -45) scale(-1, 1)` on the +35/+45 shifted backward path in `Icons.tsx:265-284`).
 */
private const val SEEK_ARROW_SVG_PATH =
    "M79.21 28.00A0.22 0.22 0 0079.36 27.63C56.25 3.52 16.53 19.99 17.18 53.25" +
        "Q17.42 65.39 26.02 75.77C28.28 78.49 31.48 80.40 33.81 82.75" +
        "Q36.06 85.00 34.15 88.00Q34.12 88.05 34.06 88.10Q31.27 90.48 28.66 88.62" +
        "Q13.17 77.58 9.96 60.37C5.82 38.21 18.48 17.17 39.58 10.27" +
        "C55.63 5.01 72.65 9.49 84.38 21.42A0.30 0.30 0 0084.90 21.22" +
        "L85.13 14.83Q85.26 11.17 89.11 11.22Q89.18 11.23 89.26 11.23" +
        "Q92.95 11.53 92.96 15.06L93.04 35.52Q93.04 36.08 92.48 36.08" +
        "L72.22 36.02Q68.54 36.01 68.21 32.41Q68.19 32.22 68.19 32.13" +
        "Q68.20 28.25 71.72 28.17L79.21 28.00Z"

/**
 * Exact `ProfileIcon` SVG vector from `develop-ref/components/Icons.tsx:147-161` (`viewBox="0 0 24 24"`),
 * rendered as the neutral portrait fallback across `MiniPlayerBar`, `TabletDockedPlayer`, `PlayerTrackInfo`,
 * and `PlayerQueueList` (`ReciterImage.tsx:99-105`, `A4-V06` & `A4-V09`).
 */
internal val ProfileIconVector: ImageVector by lazy {
    ImageVector.Builder(
        name = "BayaanProfileIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2.5f,
            strokeLineJoin = StrokeJoin.Round,
            strokeLineCap = StrokeCap.Round,
        ) {
            // Body arc: M4 18C4 15.7908 5.79086 14 8 14H16C18.2091 14 20 15.7908 20 18V18C20 19.1045 19.1046 20 18 20H6C4.89543 20 4 19.1045 4 18V18Z
            moveTo(4f, 18f)
            curveTo(4f, 15.7908f, 5.79086f, 14f, 8f, 14f)
            horizontalLineTo(16f)
            curveTo(18.2091f, 14f, 20f, 15.7908f, 20f, 18f)
            curveTo(20f, 19.1045f, 19.1046f, 20f, 18f, 20f)
            horizontalLineTo(6f)
            curveTo(4.89543f, 20f, 4f, 19.1045f, 4f, 18f)
            close()
        }
        path(
            fill = null,
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2.5f,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            // Head circle: cx=12, cy=7, r=3
            moveTo(15f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = false, isPositiveArc = true, 9f, 7f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = false, isPositiveArc = true, 15f, 7f)
            close()
        }
    }.build()
}

/**
 * Unified `ReciterImage` artwork component matching `develop-ref/components/ReciterImage.tsx`:
 * the portrait at [url], else the bundled one of the reciter, else a neutral tinted tile with
 * [ProfileIconVector] (consistent across phone MiniPlayer, Tablet dock, Full Player TrackInfo, and
 * Queue rows).
 */
@Composable
internal fun PlayerReciterArtwork(
    url: String?,
    size: Dp,
    shape: Shape,
    iconSize: Dp,
    modifier: Modifier = Modifier,
    reciterId: String? = null,
    artist: String? = null,
) {
    val colors = Bayaan.colors
    val context = LocalContext.current
    val portraitName = rememberPortraitName(reciterId, artist)
    val portrait by produceState(ReciterPortraitAssets.cachedLocalBitmap(portraitName), context, portraitName) {
        value = portraitName?.let {
            withContext(Dispatchers.IO) { ReciterPortraitAssets.loadLocalBitmap(context, it) }
        }
    }
    Box(
        modifier = modifier
            .size(size)
            .clip(shape)
            .background(colors.text(0.08f), shape),
        contentAlignment = Alignment.Center,
    ) {
        val bundled = portrait
        if (bundled != null) {
            Image(
                bitmap = bundled,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        } else {
            Icon(
                imageVector = ProfileIconVector,
                contentDescription = null,
                tint = colors.text(0.55f),
                modifier = Modifier.size(iconSize),
            )
        }
        if (!url.isNullOrBlank()) {
            AsyncImage(
                model = url,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

/** Rewayah and style of [track], as "Hafs · Murattal"; empty when not known. */
@Composable
internal fun rememberTrackRewayahLabel(track: AudioTrack?, details: PlayerTrackDetails?): String {
    val strings = LocalBayaanStrings.current
    val repository = LocalBayaanRepository.current
    val engine = currentPlayerEngine()
    val recording = details?.recording
    return remember(track?.rewayahId, repository, strings, recording, engine) {
        if (recording != null) return@remember recordingLabel(recording, engine, strings)
        val rawId = track?.rewayahId?.takeIf { it.isNotBlank() } ?: return@remember ""
        val resolved = repository?.audioResolveTrackRewayah(
            rewayahName = null,
            rawRewayahId = rawId,
            hadExplicitRewayah = true,
        )
        val slug = resolved?.canonicalSlug?.takeIf { it.isNotBlank() }
        when {
            resolved == null -> ""
            slug != null -> strings.get("content:rewayah.short.$slug", fallback = resolved.shortLabel)
            // An unknown name is shown as the upload has it, not as Hafs.
            uploadIdOf(track.id) != null -> rawId
            else -> ""
        }
    }
}

/** An upload of the user's own that has no picture shows a microphone. */
internal fun AudioTrack.isUploadWithoutArtwork(): Boolean =
    artworkUrl.isNullOrBlank() &&
        source != AudioSourceKind.ADHKAR &&
        (uploadIdOf(id) != null || (surah == null && reciterId.isNullOrBlank()))

/**
 * Track info row of the controls card (`develop-ref/components/player/v2/PlayerContent/TrackInfo.tsx`):
 * `50.dp` circular reciter portrait (or neutral `ProfileIcon` fallback; `Microphone` strictly for
 * untagged user uploads without artwork), surah title `14.sp` Bold, reciter `12.sp` SemiBold @ 70%,
 * localized rewayah and recitation style `10.sp` Medium @ 70%, and spring-animated `50.dp` circular
 * pill Love button. The portrait and names open the reciter ([onReciterPress]).
 */
@Composable
fun PlayerTrackInfo(
    state: PlayerUiState,
    modifier: Modifier = Modifier,
    isLoved: Boolean = false,
    onToggleLove: (() -> Unit)? = null,
    onReciterPress: (() -> Unit)? = null,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val details = rememberTrackDetails(state.currentTrack)
    val track = state.currentTrack?.let { shownTrack(it, details) }
    val text = track?.let { rememberPlayerTrackText(it, details, strings) }
    val title = text?.title.orEmpty()
    val artist = text?.artist.orEmpty()
    val rewayah = rememberTrackRewayahLabel(track, details)
    val isUploadWithoutArtwork = track != null && track.isUploadWithoutArtwork()

    val loveScale by animateFloatAsState(
        targetValue = if (isLoved) 1.08f else 1.0f,
        animationSpec = spring(
            dampingRatio = Spring.DampingRatioMediumBouncy,
            stiffness = Spring.StiffnessMedium,
        ),
        label = "playerLoveScale",
    )

    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(
            modifier = Modifier
                .weight(1f)
                .clip(RoundedCornerShape(12.dp))
                .then(
                    if (onReciterPress != null) {
                        Modifier
                            .clickable(
                                onClickLabel = strings.get(
                                    "player:a11y.openReciter",
                                    fallback = "Opens the reciter's profile",
                                ),
                                role = Role.Button,
                                onClick = onReciterPress,
                            )
                            .testTag("player_track_reciter")
                    } else {
                        Modifier
                    },
                ),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (isUploadWithoutArtwork) {
                Box(
                    modifier = Modifier
                        .size(50.dp)
                        .clip(CircleShape)
                        .background(colors.text(0.08f), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    BayaanIconImage(
                        icon = BayaanIcon.Microphone,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(20.dp),
                    )
                }
            } else {
                PlayerReciterArtwork(
                    url = track?.artworkUrl,
                    size = 50.dp,
                    shape = CircleShape,
                    iconSize = 20.dp,
                    reciterId = track?.reciterId,
                    artist = track?.artist,
                )
            }

            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = title,
                    style = type.style(14f, FontWeight.Bold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                if (artist.isNotBlank()) {
                    Text(
                        text = artist,
                        style = type.style(12f, FontWeight.SemiBold),
                        color = colors.text(0.70f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                if (rewayah.isNotBlank()) {
                    Text(
                        text = rewayah,
                        style = type.style(10f, FontWeight.Medium),
                        color = colors.text(0.70f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }

        if (onToggleLove != null) {
            val rippleIndication = remember { ripple(bounded = true, radius = 25.dp) }
            val loveDesc = strings.get("player:a11y.love", fallback = "Love")
            Box(
                modifier = Modifier
                    .size(50.dp)
                    .clip(CircleShape)
                    .semantics {
                        contentDescription = loveDesc
                        selected = isLoved
                    }
                    .clickable(
                        interactionSource = remember { MutableInteractionSource() },
                        indication = rippleIndication,
                        role = Role.Button,
                        onClick = onToggleLove,
                    ),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Heart,
                    contentDescription = null,
                    tint = if (isLoved) colors.error else colors.text,
                    filled = isLoved,
                    modifier = Modifier
                        .size(22.dp)
                        .scale(loveScale),
                )
            }
        }
    }
}

/**
 * Forced-LTR seek scrubber (`develop-ref/components/player/v2/PlayerContent/PlaybackControls/ProgressBar.tsx`):
 *
 * - **Visual LTR even in Arabic RTL** (`CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr)`).
 * - Elapsed (`colors.text`) on left, remaining (`"-m:ss"`, `colors.textSecondary`) on right.
 * - `40.dp` height Material 3 `Slider`, active track `colors.text`, inactive track `colors.text(0.30f)`,
 *   subtle thumb revealed cleanly while scrubbing. Commits [onSeekTo] on release and shows the chosen
 *   position until [positionMs] reaches it.
 * - Only the times and the line follow [positionMs], and only when they would look different.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlayerScrubber(
    positionMs: () -> Long,
    durationMs: Long,
    onSeekTo: (Long) -> Unit,
    numbering: NumberingSystem,
    modifier: Modifier = Modifier,
    /** The tablet player has the times under the line, and the line as wide as its column. */
    isTablet: Boolean = false,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    var seeking by remember { mutableStateOf(false) }
    var seekFraction by remember { mutableFloatStateOf(0f) }
    val livePositionMs by rememberUpdatedState(positionMs)
    var pendingSeekMs by remember(durationMs) { mutableStateOf<Long?>(null) }
    LaunchedEffect(pendingSeekMs) {
        val target = pendingSeekMs ?: return@LaunchedEffect
        withTimeoutOrNull(SEEK_PENDING_TIMEOUT_MS) {
            snapshotFlow { livePositionMs() }.first { abs(it - target) <= SEEK_ARRIVED_MS }
        }
        pendingSeekMs = null
    }
    val shownPosition = remember(durationMs) {
        {
            if (seeking) {
                PlayerFormat.positionForFraction(seekFraction, durationMs)
            } else {
                pendingSeekMs ?: livePositionMs()
            }
        }
    }
    val shownFraction = remember(durationMs) {
        derivedStateOf { if (seeking) seekFraction else steppedProgress(shownPosition(), durationMs) }
    }
    val seekDescription = strings.get("common:keyboard.menus.playback", fallback = "Playback")
    val enabled = durationMs > 0L
    val activeTrackColor = if (enabled) colors.text else colors.text(0.30f)
    val inactiveTrackColor = colors.text(0.12f)

    val elapsed = remember(durationMs, numbering) {
        derivedStateOf { PlayerFormat.clock(shownPosition(), numbering) }
    }
    val remaining = remember(durationMs, numbering) {
        derivedStateOf { PlayerFormat.remaining(shownPosition(), durationMs, numbering) }
    }
    val times: @Composable () -> Unit = {
        val timeStyle = type.style(if (isTablet) 13f else 12f, FontWeight.Medium)
        Row(
            modifier = Modifier
                .fillMaxWidth(),
            horizontalArrangement = Arrangement.SpaceBetween,
        ) {
            Text(
                text = elapsed.value,
                style = timeStyle,
                color = colors.text,
            )
            Text(
                text = remaining.value,
                style = timeStyle,
                color = colors.textSecondary,
            )
        }
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Column(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = if (isTablet) 0.dp else 24.dp),
        ) {
            if (!isTablet) times()
            Slider(
                value = shownFraction.value,
                onValueChange = { value ->
                    seeking = true
                    seekFraction = value
                },
                onValueChangeFinished = {
                    val target = PlayerFormat.positionForFraction(seekFraction, durationMs)
                    pendingSeekMs = target
                    onSeekTo(target)
                    seeking = false
                },
                enabled = enabled,
                thumb = {
                    if (seeking && enabled) {
                        Box(
                            modifier = Modifier
                                .size(14.dp)
                                .background(colors.text, CircleShape),
                        )
                    } else {
                        Spacer(modifier = Modifier.size(1.dp))
                    }
                },
                track = { sliderState ->
                    val range = sliderState.valueRange.endInclusive - sliderState.valueRange.start
                    val fraction = if (range > 0f) {
                        ((sliderState.value - sliderState.valueRange.start) / range).coerceIn(0f, 1f)
                    } else {
                        0f
                    }
                    Canvas(
                        modifier = Modifier
                            .fillMaxWidth()
                            .height(1.8.dp),
                    ) {
                        val stroke = size.height
                        val centerY = size.height / 2f
                        val startX = stroke / 2f
                        val endX = (size.width - stroke / 2f).coerceAtLeast(startX)
                        drawLine(
                            color = inactiveTrackColor,
                            start = Offset(startX, centerY),
                            end = Offset(endX, centerY),
                            strokeWidth = stroke,
                            cap = StrokeCap.Round,
                        )
                        if (fraction > 0f) {
                            val activeEndX = startX + (endX - startX) * fraction
                            drawLine(
                                color = activeTrackColor,
                                start = Offset(startX, centerY),
                                end = Offset(activeEndX, centerY),
                                strokeWidth = stroke,
                                cap = StrokeCap.Round,
                            )
                        }
                    }
                },
                modifier = Modifier
                    .fillMaxWidth()
                    // The padding and the thin line of Android's own SeekBar, which React Native shows.
                    .padding(horizontal = 15.dp)
                    .height(40.dp)
                    .semantics { contentDescription = seekDescription },
            )
            if (isTablet) times()
        }
    }
}

/** The tablet player's buttons: across the width of the Now Playing column, or side by side on its card. */
internal enum class TabletTransport { SPREAD, PACKED }

/**
 * Forced-LTR 5-button Transport Row matching `develop-ref/components/player/v2/PlayerContent/PlaybackControls/Controls.tsx`:
 *
 * - **Visual LTR even in Arabic RTL** (`CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr)`).
 * - Exact order: `[-15s] [Prev (16.dp)] [Play/Pause (32.dp)] [Next (16.dp)] [+15s]`.
 * - `±15s` buttons render the exact `SeekBackwardIcon` / `SeekForwardIcon` circular arrow paths
 *   with crisp aligned localized `"15"` badge glyphs, and dispatch
 *   `actions.onSeekBy(±15_000L)`.
 */
@Composable
internal fun PlayerTransportControls(
    state: PlayerUiState,
    actions: PlayerActions,
    modifier: Modifier = Modifier,
    numbering: NumberingSystem = NumberingSystem.LATN,
    tablet: TabletTransport? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val playing = PlayerFormat.isActivelyPlaying(state.status)
    val loading = state.status == PlaybackStatus.LOADING
    val canSkipNext = !loading && (state.capabilities.canSkipNext || state.repeatMode == RepeatMode.ALL)
    // Previous restarts the first track. The capability says so only after the next transition.
    val canSkipPrevious = !loading && (
        state.capabilities.canSkipPrevious ||
            (state.activeSource == AudioSourceKind.MAIN && state.currentTrack != null)
        )
    val canSeek = !loading && state.capabilities.canSeek

    val digits15 = remember(numbering) { numbering.formatDigits(SEEK_INTERVAL_SECONDS) }

    val skipSize = if (tablet != null) 22.dp else 16.dp
    val seekBack: @Composable () -> Unit = {
        Seek15TransportButton(
            forward = false,
            badgeDigits = digits15,
            description = strings.format(
                "player:a11y.skipBack",
                mapOf("seconds" to digits15),
                fallback = "Back $digits15 seconds",
            ),
            enabled = canSeek,
            onClick = { actions.onSeekBy(-SeekMath.SKIP_MS) },
        )
    }
    val previous: @Composable () -> Unit = {
        TransportIconButton(
            icon = BayaanIcon.Previous,
            description = strings.get("player:a11y.previous", fallback = "Previous"),
            iconSize = skipSize,
            enabled = canSkipPrevious,
            onClick = actions.onSkipPrevious,
        )
    }
    val playPause: @Composable () -> Unit = {
        val playRipple = remember { ripple(bounded = false, radius = 30.dp) }
        Box(
            modifier = Modifier
                .size(if (tablet != null) 64.dp else 56.dp)
                .clip(CircleShape)
                .semantics {
                    contentDescription = if (playing) {
                        strings.get("common:actions.pause", fallback = "Pause")
                    } else {
                        strings.get("common:actions.play", fallback = "Play")
                    }
                }
                .clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = playRipple,
                    enabled = !loading,
                    role = Role.Button,
                    onClick = actions.onTogglePlayPause,
                ),
            contentAlignment = Alignment.Center,
        ) {
            if (loading) {
                CircularProgressIndicator(
                    modifier = Modifier.size(28.dp),
                    strokeWidth = 2.8.dp,
                    color = colors.text,
                )
            } else {
                BayaanIconImage(
                    icon = if (playing) BayaanIcon.Pause else BayaanIcon.Play,
                    contentDescription = null,
                    tint = colors.text,
                    modifier = Modifier.size(if (tablet != null) 30.dp else 32.dp),
                )
            }
        }
    }
    val next: @Composable () -> Unit = {
        TransportIconButton(
            icon = BayaanIcon.Next,
            description = strings.get("player:a11y.next", fallback = "Next"),
            iconSize = skipSize,
            enabled = canSkipNext,
            onClick = actions.onSkipNext,
        )
    }
    val seekForward: @Composable () -> Unit = {
        Seek15TransportButton(
            forward = true,
            badgeDigits = digits15,
            description = strings.format(
                "player:a11y.skipForward",
                mapOf("seconds" to digits15),
                fallback = "Forward $digits15 seconds",
            ),
            enabled = canSeek,
            onClick = { actions.onSeekBy(SeekMath.SKIP_MS) },
        )
    }

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        if (tablet != null) {
            Row(
                modifier = if (tablet == TabletTransport.SPREAD) modifier.fillMaxWidth() else modifier,
                horizontalArrangement = if (tablet == TabletTransport.SPREAD) {
                    Arrangement.SpaceBetween
                } else {
                    Arrangement.spacedBy(8.dp)
                },
                verticalAlignment = Alignment.CenterVertically,
            ) {
                seekBack()
                previous()
                playPause()
                next()
                seekForward()
            }
        } else {
            Row(
                modifier = modifier
                    .fillMaxWidth()
                    .padding(horizontal = 16.dp),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                seekBack()
                Row(
                    modifier = Modifier.weight(1f),
                    horizontalArrangement = Arrangement.Center,
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    previous()
                    Spacer(Modifier.width(10.dp))
                    playPause()
                    next()
                }
                seekForward()
            }
        }
    }
}

@Composable
private fun TransportIconButton(
    icon: BayaanIcon,
    description: String,
    iconSize: Dp,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val rippleIndication = remember { ripple(bounded = false, radius = 22.dp) }
    Box(
        modifier = Modifier
            .size(44.dp)
            .clip(CircleShape)
            .alpha(if (enabled) 1f else 0.50f)
            .semantics { contentDescription = description }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rippleIndication,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        BayaanIconImage(
            icon = icon,
            contentDescription = null,
            tint = if (enabled) colors.text else colors.textSecondary,
            modifier = Modifier.size(iconSize),
        )
    }
}

/**
 * Circular 15s seek icon + aligned `"15"` badge glyph matching `develop-ref/components/Icons.tsx:249-284`
 * & `Controls.tsx:106-188`. Uses the exact 100×100 SVG path (mirrored horizontally for backward)
 * with optical badge placement inside the open lower arc quadrant so digits never collide with
 * the circular stroke.
 */
@Composable
private fun Seek15TransportButton(
    forward: Boolean,
    badgeDigits: String,
    description: String,
    enabled: Boolean,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val tint = if (enabled) colors.text else colors.textSecondary
    val rippleIndication = remember { ripple(bounded = false, radius = 22.dp) }
    val badgeSize = with(LocalDensity.current) { 13.dp.toSp() }
    val arrowPath: Path = remember {
        PathParser().parsePathString(SEEK_ARROW_SVG_PATH).toPath()
    }

    Box(
        modifier = Modifier
            .size(44.dp)
            .clip(CircleShape)
            .alpha(if (enabled) 1f else 0.50f)
            .semantics { contentDescription = description }
            .clickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = rippleIndication,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Box(
            modifier = Modifier.size(28.dp),
            contentAlignment = Alignment.Center,
        ) {
            Canvas(modifier = Modifier.fillMaxSize()) {
                val sx = size.width / 100f
                val sy = size.height / 100f
                withTransform({
                    if (!forward) {
                        scale(scaleX = -1f, scaleY = 1f, pivot = Offset(size.width / 2f, size.height / 2f))
                    }
                    scale(scaleX = sx, scaleY = sy, pivot = Offset.Zero)
                }) {
                    drawPath(path = arrowPath, color = tint)
                    drawPath(
                        path = arrowPath,
                        color = tint,
                        style = SeekArrowStroke,
                    )
                }
            }

            // Align localized "15" snugly inside the open lower arc quadrant (`Controls.tsx:234-255`)
            Text(
                text = badgeDigits,
                // It stands in the gap of the arrow, so large text must not make it wider.
                style = type.style(13f, FontWeight.Bold).copy(
                    fontSize = badgeSize,
                    lineHeight = badgeSize,
                    platformStyle = PlatformTextStyle(includeFontPadding = false),
                ),
                color = tint,
                maxLines = 1,
                modifier = Modifier
                    .align(if (forward) Alignment.BottomEnd else Alignment.BottomStart)
                    .offset(x = 0.dp, y = 1.dp),
            )
        }
    }
}
