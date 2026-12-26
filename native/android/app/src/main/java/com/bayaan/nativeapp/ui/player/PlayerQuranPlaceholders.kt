package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.theme.Bayaan

/** Follow-along is on but this surah's verses cannot be followed (`selectVerseTrackingUnavailable`). */
@Composable
internal fun TrackingUnavailableNote() {
    Text(
        text = LocalBayaanStrings.current.get(
            "reader:playback.trackingUnavailable",
            fallback = "Verse tracking unavailable",
        ),
        style = Bayaan.type.style(11f, FontWeight.Medium),
        color = Bayaan.colors.textSecondary,
        textAlign = TextAlign.Center,
        modifier = Modifier.fillMaxWidth().padding(bottom = 8.dp),
    )
}

/** In place of the verses while they load, or when they could not be read (`VerseUnitsPendingView`). */
@Composable
internal fun PendingRows(rewayah: RewayahId?, hasFailed: Boolean, onRetry: () -> Unit) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val name = rewayah?.let { strings.get("content:rewayah.short.${it.canonicalSlug}", fallback = it.shortLabel) }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 24.dp, vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (!hasFailed || name == null) {
            val label = if (name == null) {
                strings.get("common:status.loading", fallback = "Loading")
            } else {
                strings.format("reader:verseUnits.loading", mapOf("rewayah" to name), "Loading the $name verses")
            }
            CircularProgressIndicator(
                color = colors.textSecondary,
                strokeWidth = 2.dp,
                modifier = Modifier.size(24.dp).semantics { contentDescription = label },
            )
        } else {
            val retryLabel = strings.format(
                "reader:verseUnits.retryLabel",
                mapOf("rewayah" to name),
                "Try loading the $name verses again",
            )
            Text(
                text = strings.format(
                    "reader:verseUnits.loadFailed",
                    mapOf("rewayah" to name),
                    "Couldn't load the $name verses.",
                ),
                style = type.style(13f, FontWeight.Medium),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
            )
            Text(
                text = strings.get("common:actions.tryAgain", fallback = "Try again"),
                style = type.style(13f, FontWeight.SemiBold),
                color = colors.text,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .background(colors.text(0.08f))
                    .clickable(role = Role.Button, onClick = onRetry)
                    .semantics { contentDescription = retryLabel }
                    .testTag("player_verses_retry")
                    .padding(horizontal = 14.dp, vertical = 12.dp),
            )
        }
    }
}

/** Placeholder shown instead of the QuranView for tracks that are not Quran surahs (uploads, adhkar). */
@Composable
fun PlayerArtworkPlaceholder(
    title: String,
    artist: String,
    artworkUrl: String?,
    contentPadding: PaddingValues,
    modifier: Modifier = Modifier,
    artworkSize: Dp = 220.dp,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .padding(contentPadding),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            PlayerReciterArtwork(
                url = artworkUrl,
                size = artworkSize,
                shape = CircleShape,
                iconSize = artworkSize * 0.36f,
            )
            Text(
                text = title,
                style = type.style(20f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
            )
            if (artist.isNotBlank()) {
                Text(
                    text = artist,
                    style = type.style(14f, FontWeight.SemiBold),
                    color = colors.text(0.60f),
                    textAlign = TextAlign.Center,
                )
            }
        }
    }
}
