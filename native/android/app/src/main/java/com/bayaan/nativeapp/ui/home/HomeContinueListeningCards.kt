package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiIpadShelfLayout
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiSurahMeshPalette
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * `RecentReciterCard` (`components/cards/RecentReciterCard.tsx` + `recentCardStyles.ts`):
 * - `120dp` phone width (scaled via Rust `computeIpadShelfLayout` on tablet), `14dp` radius,
 *   `text @ 0.04` fill + `1dp text @ 0.06` border, `6dp` padding.
 * - `1:1` square art (`8dp` radius): bundled/remote portrait, also for an upload tagged with a
 *   catalogue reciter; Rust `SurahGradientMesh` for other uploads.
 * - Separate artwork tap -> reciter profile; `playbackZone` tap -> play/pause/resume; long-press -> options sheet.
 * - Playback progress row strictly LTR even in Arabic RTL!
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun HomeRecentReciterCard(
    entry: FfiListeningHistoryEntry,
    reciter: FfiCatalogReciter?,
    uploadMeshPalette: FfiSurahMeshPalette?,
    surahName: String,
    remainingLabel: String,
    progressFraction: Float,
    isCurrentTrack: Boolean,
    isPlaying: Boolean,
    isScreenActive: Boolean,
    animate: Boolean,
    tabletLayout: FfiIpadShelfLayout?,
    onPress: () -> Unit,
    onArtworkPress: (() -> Unit)?,
    onLongPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp

    val cardWidth = if (tabletLayout != null) {
        tabletLayout.cardWidth.toFloat().coerceAtLeast(120f).dp
    } else {
        homeModerateScale(120f, screenWidthDp)
    }

    val displayArtist = remember(entry, reciter, strings) {
        when {
            entry.isUserUpload -> entry.artistOverride?.takeIf { it.isNotBlank() }
                ?: strings.get("home:home.myRecitations", fallback = "My Recitations")
            reciter != null -> localizedReciterName(reciter, strings.isRtl)
            else -> entry.artistOverride?.takeIf { it.isNotBlank() } ?: entry.reciterId
        }
    }
    val displayTitle = remember(entry, surahName, strings) {
        if (entry.isUserUpload) {
            entry.titleOverride?.takeIf { it.isNotBlank() }
                ?: strings.get("home:home.upload", fallback = "Upload")
        } else {
            surahName
        }
    }

    val cardShape = RoundedCornerShape(14.dp)
    val artShape = RoundedCornerShape(8.dp)
    val zoneShape = RoundedCornerShape(8.dp)

    Column(
        modifier = modifier
            .width(cardWidth)
            .clip(cardShape)
            .background(colors.text(0.04f), cardShape)
            .border(1.dp, colors.text(0.06f), cardShape)
            .combinedClickable(
                onClick = onArtworkPress ?: onPress,
                onLongClick = onLongPress,
            )
            .padding(6.dp)
            .testTag("home_recent_card_${entry.id}"),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(1f)
                .clip(artShape),
            contentAlignment = Alignment.Center,
        ) {
            if (entry.isUserUpload && reciter == null && uploadMeshPalette != null) {
                SurahGradientMesh(
                    palette = uploadMeshPalette,
                    isDark = colors.isDark,
                    modifier = Modifier
                        .fillMaxSize()
                        .testTag("home_recent_art_mesh"),
                )
                BayaanIconImage(
                    icon = BayaanIcon.Microphone,
                    contentDescription = null,
                    tint = if (colors.isDark) Color.White.copy(alpha = 0.85f) else Color(0xFF1A1A2E),
                    modifier = Modifier.size(28.dp),
                )
            } else {
                HomeReciterPortrait(
                    reciterName = reciter?.name ?: entry.artistOverride,
                    reciterSlug = reciter?.slug,
                    imageUrl = reciter?.imageUrl,
                    modifier = Modifier
                        .fillMaxSize()
                        .testTag("home_recent_art_portrait"),
                )
            }
        }

        Text(
            text = displayArtist,
            style = Bayaan.type.style(11.5f, FontWeight.SemiBold),
            color = colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 6.dp, bottom = 5.dp, start = 2.dp, end = 2.dp),
        )

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(zoneShape)
                .background(colors.text(0.06f), zoneShape)
                .combinedClickable(
                    onClick = onPress,
                    onLongClick = onLongPress,
                )
                .padding(horizontal = 6.dp, vertical = 5.dp)
                .testTag("home_recent_playback_zone_${entry.id}"),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = displayTitle,
                    style = Bayaan.type.style(9.5f, FontWeight.Medium),
                    color = colors.text(0.70f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (isPlaying) {
                    HomeNowPlayingBars(
                        isPlaying = true,
                        isScreenActive = isScreenActive,
                        animate = animate,
                        tint = colors.text,
                    )
                }
            }

            // Playback controls & progress always run visually LTR even in Arabic RTL (`ProgressTrack.tsx` / `recentCardStyles.ts`).
            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Box(
                        modifier = Modifier.size(12.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                            contentDescription = if (isPlaying) strings.actionPause else strings.actionPlay,
                            tint = colors.text,
                            modifier = Modifier.size(10.dp),
                        )
                    }

                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(3.dp)
                            .clip(RoundedCornerShape(1.5.dp))
                            .background(colors.text(0.08f)),
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxHeight()
                                .fillMaxWidth(progressFraction.coerceIn(0f, 1f))
                                .clip(RoundedCornerShape(1.5.dp))
                                .background(colors.text(0.35f)),
                        )
                    }

                    Text(
                        text = remainingLabel,
                        style = Bayaan.type.style(7.5f, FontWeight.Bold),
                        color = colors.textSecondary,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}

/**
 * Leading `AdhkarSessionCard` tile rendered inside the `continue-listening` shelf when an Adhkar
 * playback session is active (`components/adhkar/AdhkarSessionCard.tsx` + `recentCardStyles.ts`).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun HomeAdhkarSessionCard(
    listId: String,
    displayTitle: String,
    currentIndex: Int,
    totalItems: Int,
    illustration: FfiAdhkarIllustrationSet?,
    isPlaying: Boolean,
    isScreenActive: Boolean,
    animate: Boolean,
    tabletLayout: FfiIpadShelfLayout?,
    onOpenSession: () -> Unit,
    onTogglePlayPause: () -> Unit,
    onLongPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp

    val cardWidth = if (tabletLayout != null) {
        tabletLayout.cardWidth.toFloat().coerceAtLeast(120f).dp
    } else {
        homeModerateScale(120f, screenWidthDp)
    }

    val total = totalItems.coerceAtLeast(1)
    val current = (currentIndex + 1).coerceIn(1, total)
    val remaining = (total - current).coerceAtLeast(0)
    val progress = (current.toFloat() / total.toFloat()).coerceIn(0f, 1f)

    val positionLabel = strings.format(
        key = "home:adhkar.dhikrPosition",
        params = mapOf(
            "current" to strings.formatNumber(current),
            "total" to strings.formatNumber(total),
        ),
        fallback = "Dhikr $current of $total",
    )
    val remainingLabel = strings.plural(
        key = "home:adhkar.remaining",
        count = remaining.toLong(),
        params = mapOf("count" to strings.formatNumber(remaining)),
        fallback = "$remaining left",
    )

    val illustrationKey = remember(illustration, listId, colors.isDark) {
        if (listId == "saved") {
            null
        } else if (colors.isDark) {
            illustration?.darkKey ?: "$listId-dark"
        } else {
            illustration?.lightKey ?: "$listId-light"
        }
    }
    val illustrationBitmap = rememberHomeAdhkarBitmap(illustrationKey)

    val cardShape = RoundedCornerShape(14.dp)
    val artShape = RoundedCornerShape(8.dp)
    val zoneShape = RoundedCornerShape(8.dp)

    Column(
        modifier = modifier
            .width(cardWidth)
            .clip(cardShape)
            .background(colors.text(0.04f), cardShape)
            .border(1.dp, colors.text(0.06f), cardShape)
            .combinedClickable(
                onClick = onOpenSession,
                onLongClick = onLongPress,
            )
            .padding(6.dp)
            .testTag("home_adhkar_session_card"),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(1f)
                .clip(artShape)
                .background(colors.text(0.06f)),
            contentAlignment = Alignment.Center,
        ) {
            if (illustrationBitmap != null) {
                Image(
                    bitmap = illustrationBitmap,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize(),
                )
            } else {
                BayaanIconImage(
                    icon = BayaanIcon.Tasbih,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(32.dp),
                )
            }
        }

        Text(
            text = displayTitle,
            style = Bayaan.type.style(11.5f, FontWeight.SemiBold),
            color = colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 6.dp, bottom = 5.dp, start = 2.dp, end = 2.dp),
        )

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(zoneShape)
                .background(colors.text(0.06f), zoneShape)
                .combinedClickable(
                    onClick = onTogglePlayPause,
                    onLongClick = onLongPress,
                )
                .padding(horizontal = 6.dp, vertical = 5.dp)
                .testTag("home_adhkar_session_toggle"),
            verticalArrangement = Arrangement.spacedBy(4.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(
                    text = positionLabel,
                    style = Bayaan.type.style(9.5f, FontWeight.Medium),
                    color = colors.text(0.70f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                if (isPlaying) {
                    HomeNowPlayingBars(
                        isPlaying = true,
                        isScreenActive = isScreenActive,
                        animate = animate,
                        tint = colors.text,
                    )
                }
            }

            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    Box(
                        modifier = Modifier.size(12.dp),
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = if (isPlaying) BayaanIcon.Pause else BayaanIcon.Play,
                            contentDescription = strings.get(
                                if (isPlaying) "home:adhkar.pause" else "home:adhkar.play",
                                fallback = if (isPlaying) "Pause adhkar" else "Play adhkar",
                            ),
                            tint = colors.text,
                            modifier = Modifier.size(10.dp),
                        )
                    }

                    Box(
                        modifier = Modifier
                            .weight(1f)
                            .height(3.dp)
                            .clip(RoundedCornerShape(1.5.dp))
                            .background(colors.text(0.08f)),
                    ) {
                        Box(
                            modifier = Modifier
                                .fillMaxHeight()
                                .fillMaxWidth(progress)
                                .clip(RoundedCornerShape(1.5.dp))
                                .background(colors.text(0.35f)),
                        )
                    }

                    Text(
                        text = remainingLabel,
                        style = Bayaan.type.style(7.5f, FontWeight.Bold),
                        color = colors.textSecondary,
                        maxLines = 1,
                    )
                }
            }
        }
    }
}
