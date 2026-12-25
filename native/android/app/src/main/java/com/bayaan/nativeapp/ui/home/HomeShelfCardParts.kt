package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.layout.layout
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.PlayingBar
import com.bayaan.nativeapp.ui.components.PlayingBars
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.roundToInt

/** The badge label when the reciter has ayah timestamps in any rewayah, else null (`useReciterFollowAlong`). */
@Composable
internal fun followAlongLabel(reciter: FfiCatalogReciter): String? =
    if (reciter.rewayat.any { it.hasTimestamps }) {
        LocalBayaanStrings.current.get("collection:followAlongBadge", fallback = "Follow Along")
    } else {
        null
    }

/** Monochrome "Follow Along" badge matching `develop-ref/components/badges/FollowAlongBadge.tsx`. */
@Composable
internal fun HomeFollowAlongBadge(modifier: Modifier = Modifier) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val label = strings.get("collection:followAlongBadge", fallback = "Follow Along")
    val bgColor = colors.text(0.06f)
    val tint = colors.textSecondary

    Row(
        modifier = modifier
            .clip(RoundedCornerShape(6.dp))
            .background(bgColor)
            .padding(horizontal = 6.dp, vertical = 2.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(3.dp),
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Locate,
            contentDescription = null,
            tint = tint,
            modifier = Modifier.size(9.dp),
        )
        Text(
            text = label,
            style = Bayaan.type.style(
                size = 8f,
                weight = FontWeight.Medium,
                lineHeight = 12f,
            ),
            color = tint,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** Draws the content smaller when it is wider than the space, so a long label is never cut. */
internal fun Modifier.shrinkToFitWidth(): Modifier = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints.copy(minWidth = 0, maxWidth = Constraints.Infinity))
    val scale = if (placeable.width > constraints.maxWidth) {
        constraints.maxWidth / placeable.width.toFloat()
    } else {
        1f
    }
    val width = (placeable.width * scale).roundToInt()
    val height = (placeable.height * scale).roundToInt()
    layout(width, height) {
        placeable.placeWithLayer((width - placeable.width) / 2, (height - placeable.height) / 2) {
            scaleX = scale
            scaleY = scale
        }
    }
}

/** Animated 3-bar playback indicator gated on `isPlaying && isScreenActive && animate`. */
@Composable
internal fun HomeNowPlayingBars(
    isPlaying: Boolean,
    isScreenActive: Boolean,
    animate: Boolean,
    tint: Color,
    modifier: Modifier = Modifier,
) {
    PlayingBars(
        bars = HomeBarsShape,
        isMoving = isPlaying && isScreenActive && animate,
        brush = SolidColor(tint),
        barWidth = 2.dp,
        height = 12.dp,
        gap = 2.dp,
        modifier = modifier,
        lowest = 0.25f,
    )
}

private val HomeBarsShape = listOf(
    PlayingBar(from = 0.35f, to = 1.0f, millis = 420, rest = 0.45f),
    PlayingBar(from = 0.95f, to = 0.30f, millis = 360, rest = 0.90f),
    PlayingBar(from = 0.45f, to = 0.90f, millis = 480, rest = 0.65f),
)
