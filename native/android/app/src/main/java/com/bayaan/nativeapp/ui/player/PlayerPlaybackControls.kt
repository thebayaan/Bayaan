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
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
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
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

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
    val repository = LocalBayaanRepository.current
    val track = state.currentTrack
    val engine = currentPlayerEngine()
    val details = rememberTrackDetails(track)
    val text = track?.let { rememberPlayerTrackText(it, details, strings) }
    val title = text?.title.orEmpty()
    val artist = text?.artist.orEmpty()
    val recording = details?.recording
    val rewayah = remember(track?.rewayahId, repository, strings, recording, engine) {
        if (recording != null) return@remember recordingLabel(recording, engine, strings)
        val rawId = track?.rewayahId?.takeIf { it.isNotBlank() } ?: return@remember ""
        val resolved = repository?.audioResolveTrackRewayah(
            rewayahName = null,
            rawRewayahId = rawId,
            hadExplicitRewayah = true,
        )
        if (resolved != null) {
            val slug = resolved.canonicalSlug?.takeIf { it.isNotBlank() }
                ?: ffiRewayahCanonicalSlug(resolved.rewayah)
            strings.get("content:rewayah.short.$slug", fallback = resolved.shortLabel)
        } else {
            ""
        }
    }
    val isUploadWithoutArtwork = track != null &&
        track.artworkUrl.isNullOrBlank() &&
        track.source != AudioSourceKind.ADHKAR &&
        (uploadIdOf(track.id) != null || (track.surah == null && track.reciterId.isNullOrBlank()))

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
                    .background(colors.text(0.06f), CircleShape)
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
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlayerScrubber(
    positionMs: Long,
    durationMs: Long,
    onSeekTo: (Long) -> Unit,
    numbering: NumberingSystem,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    var seeking by remember { mutableStateOf(false) }
    var seekFraction by remember { mutableFloatStateOf(0f) }
    val liveFraction = PlayerFormat.progress(positionMs, durationMs)
    var pendingSeekMs by remember(durationMs) { mutableStateOf<Long?>(null) }
    LaunchedEffect(pendingSeekMs, positionMs) {
        val target = pendingSeekMs ?: return@LaunchedEffect
        if (abs(positionMs - target) > SEEK_ARRIVED_MS) return@LaunchedEffect
        pendingSeekMs = null
    }
    LaunchedEffect(pendingSeekMs) {
        if (pendingSeekMs == null) return@LaunchedEffect
        delay(SEEK_PENDING_TIMEOUT_MS)
        pendingSeekMs = null
    }
    val heldPositionMs = pendingSeekMs
    val shownPosition = when {
        seeking -> PlayerFormat.positionForFraction(seekFraction, durationMs)
        else -> heldPositionMs ?: positionMs
    }
    val shownFraction = when {
        seeking -> seekFraction
        heldPositionMs != null -> PlayerFormat.progress(heldPositionMs, durationMs)
        else -> liveFraction
    }
    val seekDescription = strings.get("common:keyboard.menus.playback", fallback = "Playback")
    val enabled = durationMs > 0L
    val activeTrackColor = if (enabled) colors.text else colors.text(0.30f)
    val inactiveTrackColor = if (enabled) colors.text(0.30f) else colors.text(0.12f)

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Column(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = 10.dp),
        ) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(horizontal = 6.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    text = PlayerFormat.clock(shownPosition, numbering),
                    style = type.style(12f, FontWeight.Medium),
                    color = colors.text,
                )
                Text(
                    text = PlayerFormat.remaining(shownPosition, durationMs, numbering),
                    style = type.style(12f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
            Slider(
                value = shownFraction,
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
                            .height(4.dp),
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
                    .height(40.dp)
                    .semantics { contentDescription = seekDescription },
            )
        }
    }
}

/**
 * Forced-LTR 5-button Transport Row matching `develop-ref/components/player/v2/PlayerContent/PlaybackControls/Controls.tsx`:
 *
 * - **Visual LTR even in Arabic RTL** (`CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr)`).
 * - Exact order: `[-15s] [Prev (16.dp)] [Play/Pause (32.dp)] [Next (16.dp)] [+15s]`.
 * - `±15s` buttons render the exact `SeekBackwardIcon` / `SeekForwardIcon` circular arrow paths
 *   with crisp aligned localized `"15"` badge glyphs, and dispatch `actions.onSeekBy(±15_000L)`
 *   to Rust's `PENDING_SEEK_MS` accumulator.
 */
@Composable
fun PlayerTransportControls(
    state: PlayerUiState,
    actions: PlayerActions,
    modifier: Modifier = Modifier,
    numbering: NumberingSystem = NumberingSystem.LATN,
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

    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Row(
            modifier = modifier
                .fillMaxWidth()
                .padding(horizontal = 16.dp),
            horizontalArrangement = Arrangement.SpaceEvenly,
            verticalAlignment = Alignment.CenterVertically,
        ) {
            // 1. Seek Backward 15s (leftmost, exact develop-ref Controls.tsx:101-125)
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

            // 2. Center Transport Group: Previous (16dp) · Play/Pause (32dp) · Next (16dp)
            Row(
                modifier = Modifier.weight(1f),
                horizontalArrangement = Arrangement.spacedBy(18.dp, Alignment.CenterHorizontally),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TransportIconButton(
                    icon = BayaanIcon.Previous,
                    description = strings.get("player:a11y.previous", fallback = "Previous"),
                    iconSize = 18.dp,
                    enabled = canSkipPrevious,
                    onClick = actions.onSkipPrevious,
                )

                val playRipple = remember { ripple(bounded = false, radius = 30.dp) }
                Box(
                    modifier = Modifier
                        .size(56.dp)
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
                            modifier = Modifier.size(32.dp),
                        )
                    }
                }

                TransportIconButton(
                    icon = BayaanIcon.Next,
                    description = strings.get("player:a11y.next", fallback = "Next"),
                    iconSize = 18.dp,
                    enabled = canSkipNext,
                    onClick = actions.onSkipNext,
                )
            }

            // 3. Seek Forward 15s (rightmost, exact develop-ref Controls.tsx:165-189)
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
                style = type.style(13f, FontWeight.Bold).copy(
                    lineHeight = 13.sp,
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

internal fun ffiRewayahCanonicalSlug(rewayah: com.bayaan.core.models.RewayahId): String = when (rewayah) {
    com.bayaan.core.models.RewayahId.HAFS -> "hafs"
    com.bayaan.core.models.RewayahId.WARSH -> "warsh"
    com.bayaan.core.models.RewayahId.QALUN -> "qalun"
    com.bayaan.core.models.RewayahId.DURI -> "al-duri-abi-amr"
    com.bayaan.core.models.RewayahId.SUSI -> "al-susi"
    com.bayaan.core.models.RewayahId.SHUBAH -> "shubah"
    com.bayaan.core.models.RewayahId.QUNBUL -> "qunbul"
    com.bayaan.core.models.RewayahId.BAZZI -> "al-bazzi"
}
