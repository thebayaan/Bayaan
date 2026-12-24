package com.bayaan.nativeapp.ui.home

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.ffi.FfiAdhkarIllustrationSet
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiHomeRewayahCard
import com.bayaan.core.ffi.FfiIpadShelfLayout
import com.bayaan.core.ffi.FfiListeningHistoryEntry
import com.bayaan.core.ffi.FfiSurahMeshPalette
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.Locale
import kotlin.math.roundToInt

/**
 * Shelf header row (`RecitersView.tsx:410-445,897-900`):
 * `18sp SemiBold` across phone & tablet (`moderateScale(18)`), `16.dp` bottom margin, optional
 * trailing action (`Clear` / `See More`) at `13sp Medium` `textSecondary @ 50%`.
 */
@Composable
internal fun HomeShelfHeader(
    title: String,
    @Suppress("UNUSED_PARAMETER") isTablet: Boolean,
    horizontalPadding: Dp,
    actionLabel: String? = null,
    onActionClick: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    Row(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding)
            .padding(bottom = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(
                size = 18f,
                weight = FontWeight.SemiBold,
            ),
            color = colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (!actionLabel.isNullOrBlank() && onActionClick != null) {
            Text(
                text = actionLabel,
                style = Bayaan.type.style(13f, FontWeight.Medium),
                color = colors.textSecondary(0.50f),
                maxLines = 1,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .clickable(role = Role.Button, onClick = onActionClick)
                    .padding(horizontal = 6.dp, vertical = 4.dp),
            )
        }
    }
}

/** The badge label when the reciter has ayah timestamps in any rewayah, else null (`useReciterFollowAlong`). */
@Composable
private fun followAlongLabel(reciter: FfiCatalogReciter): String? =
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
private fun Modifier.shrinkToFitWidth(): Modifier = layout { measurable, constraints ->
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
    val active = isPlaying && isScreenActive && animate
    val h1: Float
    val h2: Float
    val h3: Float
    if (active) {
        val transition = rememberInfiniteTransition(label = "nowPlayingBars")
        val a1 by transition.animateFloat(
            initialValue = 0.35f,
            targetValue = 1.0f,
            animationSpec = infiniteRepeatable(
                animation = tween(420, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar1",
        )
        val a2 by transition.animateFloat(
            initialValue = 0.95f,
            targetValue = 0.30f,
            animationSpec = infiniteRepeatable(
                animation = tween(360, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar2",
        )
        val a3 by transition.animateFloat(
            initialValue = 0.45f,
            targetValue = 0.90f,
            animationSpec = infiniteRepeatable(
                animation = tween(480, easing = FastOutSlowInEasing),
                repeatMode = RepeatMode.Reverse,
            ),
            label = "bar3",
        )
        h1 = a1
        h2 = a2
        h3 = a3
    } else {
        h1 = 0.45f
        h2 = 0.90f
        h3 = 0.65f
    }

    Row(
        modifier = modifier.size(12.dp),
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        for (fraction in floatArrayOf(h1, h2, h3)) {
            Box(
                modifier = Modifier
                    .width(2.dp)
                    .fillMaxHeight(fraction.coerceIn(0.25f, 1f))
                    .clip(RoundedCornerShape(1.dp))
                    .background(tint),
            )
        }
    }
}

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

/**
 * `BrowseReciterCard` (`components/browse/BrowseReciterCard.tsx`):
 * - Default shelves (`new-to-quran`, `featured`, `follow-along`, `tajweed`, `memorization`, `collection`):
 *   `120×140dp` phone.
 * - Featured / `exclusives` shelf: `140×160dp` phone.
 * - Scaled with `peek = 0.3` via Rust `computeIpadShelfLayout` on tablets.
 * - Full-bleed edge-to-edge portrait under outer `14dp` clip; auto-height padded caption area below
 *   (`8dp H / 6dp V`, `11sp` SemiBold name / `14sp` lineHeight, `9sp` Regular subtitle / `12sp` lineHeight
 *   — matching `RecitersView.tsx:330-336,367-373` omitting `BrowseGrid`'s `tabletText` so `120:140` shelf
 *   cards keep balanced portrait framing on tablets); single-rewayah reciters show their localized rewayah
 *   display name (`"Hafs"` / `"حفص"`), multi-rewayah reciters show `home:reciterCard.rewayatAvailable`, and
 *   `FollowAlongBadge` renders inline beside the subtitle when the reciter has ayah timestamps.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun HomeBrowseReciterCard(
    reciter: FfiCatalogReciter,
    isFeatured: Boolean,
    tabletLayout: FfiIpadShelfLayout?,
    onPress: () -> Unit,
    onLongPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp

    val phoneWidth = homeModerateScale(if (isFeatured) 140f else 120f, screenWidthDp)
    val phoneHeight = homeModerateScale(if (isFeatured) 160f else 140f, screenWidthDp)
    val size = HomeShelfSizing.cardSize(tabletLayout, phoneWidth, phoneHeight)

    val displayName = localizedReciterName(reciter, strings.isRtl)
    val followAlongLabel = followAlongLabel(reciter)
    val uniqueRewayat = remember(reciter.rewayat) {
        reciter.rewayat.distinctBy { it.rawName.ifBlank { it.slug } }
    }
    val rewayatLabel = remember(uniqueRewayat, strings) {
        if (uniqueRewayat.size > 1) {
            strings.plural(
                key = "home:reciterCard.rewayatAvailable",
                count = uniqueRewayat.size.toLong(),
                params = mapOf("count" to strings.formatNumber(uniqueRewayat.size)),
                fallback = "${uniqueRewayat.size} rewayat available",
            )
        } else {
            val single = uniqueRewayat.firstOrNull()
            if (single != null) {
                localizedRewayahDisplayName(
                    slug = single.slug,
                    fallback = single.displayName.ifBlank { single.rawName },
                    strings = strings,
                )
            } else {
                ""
            }
        }
    }

    val shape = RoundedCornerShape(14.dp)

    Column(
        modifier = modifier
            .size(width = size.width, height = size.height)
            .clip(shape)
            .background(colors.text(0.04f), shape)
            .border(1.dp, colors.text(0.06f), shape)
            .semantics(mergeDescendants = true) {
                contentDescription = listOfNotNull(
                    displayName,
                    rewayatLabel.takeIf { it.isNotBlank() },
                    followAlongLabel,
                ).joinToString(", ")
            }
            .combinedClickable(
                onClick = onPress,
                onLongClick = onLongPress,
            )
            .testTag("home_reciter_card_${reciter.id}"),
    ) {
        // Full-bleed edge-to-edge portrait matching `BrowseReciterCard.tsx:167-182`
        HomeReciterPortrait(
            reciterName = reciter.name,
            reciterSlug = reciter.slug,
            imageUrl = reciter.imageUrl,
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f),
        )

        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 8.dp, vertical = 6.dp)
                .testTag("home_reciter_card_caption_${reciter.id}"),
            verticalArrangement = Arrangement.Center,
        ) {
            Text(
                text = displayName,
                style = Bayaan.type.style(
                    size = 11f,
                    weight = FontWeight.SemiBold,
                    lineHeight = 14f,
                ),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )

            Spacer(modifier = Modifier.height(2.dp))

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (rewayatLabel.isNotBlank()) {
                    Text(
                        text = rewayatLabel,
                        style = Bayaan.type.style(
                            size = 9f,
                            weight = FontWeight.Normal,
                            lineHeight = 12f,
                        ),
                        color = colors.textSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false),
                    )
                }
                if (followAlongLabel != null) {
                    HomeFollowAlongBadge()
                }
            }
        }
    }
}

/**
 * `CircularReciterCard` (`components/cards/CircularReciterCard.tsx`) for the `favorites` shelf:
 * `64dp` circular avatar + `6dp` col padding (`70dp` total width on phone), `1.5dp` `text @ 0.06`
 * border, centered `10.5sp Medium` name, and `8.5sp` `textTertiary` subtitle, or `FollowAlongBadge`
 * when the reciter has ayah timestamps.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun HomeCircularReciterCard(
    reciter: FfiCatalogReciter,
    tabletLayout: FfiIpadShelfLayout?,
    onPress: () -> Unit,
    onLongPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp

    val avatarDiameter = HomeShelfSizing.avatarDiameter(
        tabletLayout = tabletLayout,
        phoneDiameter = homeModerateScale(64f, screenWidthDp),
    )
    val columnWidth = avatarDiameter + 6.dp
    val displayName = localizedReciterName(reciter, strings.isRtl)
    val followAlongLabel = followAlongLabel(reciter)

    Column(
        modifier = modifier
            .width(columnWidth)
            .clip(RoundedCornerShape(12.dp))
            .semantics(mergeDescendants = true) {
                contentDescription = listOfNotNull(displayName, followAlongLabel).joinToString(", ")
            }
            .combinedClickable(
                onClick = onPress,
                onLongClick = onLongPress,
            )
            .padding(vertical = 2.dp)
            .testTag("home_circular_reciter_${reciter.id}"),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        HomeReciterPortrait(
            reciterName = reciter.name,
            reciterSlug = reciter.slug,
            imageUrl = reciter.imageUrl,
            placeholderIconSize = 24.dp,
            modifier = Modifier
                .size(avatarDiameter)
                .clip(CircleShape)
                .border(1.5.dp, colors.text(0.06f), CircleShape),
        )

        Spacer(modifier = Modifier.height(6.dp))

        Text(
            text = displayName,
            style = Bayaan.type.style(10.5f, FontWeight.Medium),
            color = colors.text,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(modifier = Modifier.height(2.dp))

        if (followAlongLabel != null) {
            HomeFollowAlongBadge(modifier = Modifier.shrinkToFitWidth())
        } else {
            Text(
                text = strings.termReciter,
                style = Bayaan.type.style(8.5f, FontWeight.Normal),
                color = colors.textTertiary,
                textAlign = TextAlign.Center,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.fillMaxWidth(),
            )
        }
    }
}

/**
 * `AdhkarBentoCard` (`components/adhkar/AdhkarBentoCard.tsx`) rendered horizontally in the Home
 * `adhkar` shelf: `140×100dp` phone (scaled on tablet), `imageHeight = height - 20dp`, `5dp`
 * illustration radius, dark/light illustration PNG via Rust `adhkarIllustrationForSuperCategory`
 * loaded off-main (or 2-stop `LinearGradient(color @ 0.15 -> 0.25)` fallback), and `13sp SemiBold` 2-line title.
 */
@Composable
internal fun HomeAdhkarBentoCard(
    category: FfiAdhkarSuperCategory,
    illustration: FfiAdhkarIllustrationSet?,
    tabletLayout: FfiIpadShelfLayout?,
    onPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp

    val phoneWidth = homeModerateScale(140f, screenWidthDp)
    val phoneHeight = homeModerateScale(100f, screenWidthDp)
    val cardSize = HomeShelfSizing.cardSize(tabletLayout, phoneWidth, phoneHeight)
    val imageHeight = (cardSize.height - 20.dp).coerceAtLeast(60.dp)

    val title = if (strings.isRtl && category.arabicTitle.isNotBlank()) {
        category.arabicTitle
    } else {
        category.title
    }
    val accentColor = parseHexColor(category.color, fallback = colors.primary)
    val illustrationKey = remember(illustration, category.id, colors.isDark) {
        if (colors.isDark) {
            illustration?.darkKey ?: "${category.id}-dark"
        } else {
            illustration?.lightKey ?: "${category.id}-light"
        }
    }
    val illustrationBitmap = rememberHomeAdhkarBitmap(illustrationKey)

    val imageShape = RoundedCornerShape(5.dp)

    Column(
        modifier = modifier
            .width(cardSize.width)
            .clip(RoundedCornerShape(8.dp))
            .semantics(mergeDescendants = true) { contentDescription = title }
            .clickable(role = Role.Button, onClick = onPress)
            .testTag("home_adhkar_card_${category.id}"),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(imageHeight)
                .clip(imageShape)
                .background(
                    Brush.linearGradient(
                        listOf(
                            accentColor.copy(alpha = 0.15f),
                            accentColor.copy(alpha = 0.25f),
                        ),
                    ),
                    imageShape,
                ),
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
                    tint = accentColor,
                    modifier = Modifier.size(26.dp),
                )
            }
        }

        Spacer(modifier = Modifier.height(4.dp))

        Text(
            text = title,
            style = Bayaan.type.style(13f, FontWeight.SemiBold, lineHeight = 17f),
            color = colors.text,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 2.dp)
                .padding(bottom = 2.dp),
        )
    }
}

/**
 * `PlaylistCard` (`components/cards/PlaylistCard.tsx`) for the `playlists` shelf:
 * `110×110dp` phone (scaled on tablet), `14dp` radius, `playlistColor @ 0.06` fill, `1dp`
 * `playlistColor @ 0.10` border, `36dp` tinted icon circle, and bottom name + surah count.
 */
@Composable
internal fun HomePlaylistCard(
    playlist: FfiUserPlaylist,
    tabletLayout: FfiIpadShelfLayout?,
    onPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp

    val phoneSize = homeModerateScale(110f, screenWidthDp)
    val cardSize = HomeShelfSizing.cardSize(tabletLayout, phoneSize, phoneSize)
    val accent = parseHexColor(playlist.color, fallback = colors.primary)
    val countLabel = strings.surahCount(playlist.itemCount.toInt())
    val shape = RoundedCornerShape(14.dp)

    Box(
        modifier = modifier
            .size(width = cardSize.width, height = cardSize.height)
            .clip(shape)
            .background(accent.copy(alpha = if (colors.isDark) 0.10f else 0.06f), shape)
            .border(1.dp, accent.copy(alpha = if (colors.isDark) 0.16f else 0.10f), shape)
            .semantics(mergeDescendants = true) {
                contentDescription = "${playlist.name}, $countLabel"
            }
            .clickable(role = Role.Button, onClick = onPress)
            .testTag("home_playlist_card_${playlist.id}"),
    ) {
        Box(
            modifier = Modifier
                .align(Alignment.TopCenter)
                .padding(top = 14.dp)
                .size(36.dp)
                .clip(CircleShape)
                .background(accent.copy(alpha = 0.18f)),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Playlist,
                contentDescription = null,
                tint = accent,
                modifier = Modifier.size(18.dp),
            )
        }

        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth()
                .background(
                    Brush.verticalGradient(
                        listOf(
                            Color.Transparent,
                            accent.copy(alpha = if (colors.isDark) 0.18f else 0.10f),
                        ),
                    ),
                )
                .padding(horizontal = 10.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(1.dp),
        ) {
            Text(
                text = playlist.name,
                style = Bayaan.type.style(10f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = countLabel,
                style = Bayaan.type.style(8.5f, FontWeight.Normal),
                color = colors.textSecondary(0.75f),
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

/**
 * `RewayatCard` (`components/cards/RewayatCard.tsx`) for the `rewayat` shelf:
 * `130×110dp` phone (scaled on tablet), `14dp` radius, `text @ 0.06` fill, `1dp text @ 0.08`
 * border, `10dp` padding, uppercase `9sp SemiBold` teacher (`0.8sp` Latin tracking), `14sp
 * SemiBold` displayName, and `10sp Regular` reciter count (`common:counts.reciters`).
 */
@Composable
internal fun HomeRewayatCard(
    rewayah: FfiHomeRewayahCard,
    tabletLayout: FfiIpadShelfLayout?,
    onPress: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val screenWidthDp = LocalConfiguration.current.screenWidthDp

    val phoneWidth = homeModerateScale(130f, screenWidthDp)
    val phoneHeight = homeModerateScale(110f, screenWidthDp)
    val cardSize = HomeShelfSizing.cardSize(tabletLayout, phoneWidth, phoneHeight)

    val count = rewayah.reciterCount.toInt()
    val countLabel = strings.plural(
        key = "common:counts.reciters",
        count = count.toLong(),
        params = mapOf("count" to strings.formatNumber(count)),
        fallback = "$count reciters",
    )
    val localizedTeacher = remember(rewayah.teacher, strings) {
        localizedRewayahTeacher(rewayah.teacher, strings)
    }
    val localizedDisplay = remember(rewayah.slug, rewayah.displayName, strings) {
        localizedRewayahDisplayName(rewayah.slug, rewayah.displayName, strings)
    }
    val shape = RoundedCornerShape(14.dp)

    Column(
        modifier = modifier
            .size(width = cardSize.width, height = cardSize.height)
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .border(1.dp, colors.text(0.08f), shape)
            .semantics(mergeDescendants = true) {
                contentDescription = "$localizedDisplay, $localizedTeacher, $countLabel"
            }
            .clickable(role = Role.Button, onClick = onPress)
            .padding(10.dp)
            .testTag("home_rewayah_card_${rewayah.slug}"),
        verticalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = if (strings.isRtl) localizedTeacher else localizedTeacher.uppercase(),
            style = Bayaan.type.style(
                size = 9f,
                weight = FontWeight.SemiBold,
                letterSpacing = if (strings.isRtl) 0.sp else 0.8.sp,
            ),
            color = colors.textTertiary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )

        Text(
            text = localizedDisplay,
            style = Bayaan.type.style(14f, FontWeight.SemiBold, lineHeight = 18f),
            color = colors.text,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )

        Text(
            text = countLabel,
            style = Bayaan.type.style(10f, FontWeight.Normal),
            color = colors.textTertiary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** Exact mapping from Rust `FfiHomeRewayahCard.slug` / `FfiCatalogRewayahStream.slug` to `content:rewayat.entries.<id>`. */
private val REWAYAH_SLUG_TO_ENTRY_ID: Map<String, String> = mapOf(
    "warsh" to "warsh-an-nafi",
    "warsh-an-nafi" to "warsh-an-nafi",
    "warsh-azraq" to "warsh-an-nafi",
    "warsh-asbahani" to "warsh-an-nafi",
    "qalon" to "qalon-an-nafi",
    "qalun" to "qalon-an-nafi",
    "qalon-an-nafi" to "qalon-an-nafi",
    "qalon-nasheet" to "qalon-an-nafi",
    "al-bazzi" to "albizi-an-ibn-katheer",
    "albizi-an-ibn-katheer" to "albizi-an-ibn-katheer",
    "al-bazzi-qunbul" to "albizi-an-ibn-katheer",
    "qunbul" to "qunbol-an-ibn-katheer",
    "qunbol-an-ibn-katheer" to "qunbol-an-ibn-katheer",
    "al-duri-amr" to "aldori-an-abi-amr",
    "al-duri-abi-amr" to "aldori-an-abi-amr",
    "aldori-an-abi-amr" to "aldori-an-abi-amr",
    "al-susi" to "assosi-an-abi-amr",
    "assosi-an-abi-amr" to "assosi-an-abi-amr",
    "ibn-dhakwan" to "ibn-thakwan-an-ibn-amer",
    "ibn-thakwan-an-ibn-amer" to "ibn-thakwan-an-ibn-amer",
    "hisham" to "hesham-an-ibn-amer",
    "hesham-an-ibn-amer" to "hesham-an-ibn-amer",
    "hafs" to "hafs-an-assem",
    "hafs-an-assem" to "hafs-an-assem",
    "shubah" to "shubah-an-assem",
    "shubah-an-assem" to "shubah-an-assem",
    "khalaf" to "khalaf-an-hamzah",
    "khalaf-an-hamzah" to "khalaf-an-hamzah",
    "khallad" to "khallad-an-hamzah",
    "khallad-an-hamzah" to "khallad-an-hamzah",
    "al-duri-kisai" to "aldorai-an-alkisaai",
    "al-duri-al-kisai" to "aldorai-an-alkisaai",
    "aldorai-an-alkisaai" to "aldorai-an-alkisaai",
    "abu-al-harith" to "abu-al-harith-an-alkisai",
    "abu-al-harith-an-alkisai" to "abu-al-harith-an-alkisai",
    "ibn-jammaz" to "ibn-jammaz-an-abi-jafar",
    "ibn-jammaz-an-abi-jafar" to "ibn-jammaz-an-abi-jafar",
    "ibn-wardan" to "ibn-wardan-an-abi-jafar",
    "ibn-wardan-an-abi-jafar" to "ibn-wardan-an-abi-jafar",
    "ruwais-rawh" to "rowis-rawh-an-yakoob",
    "rowis-rawh-an-yakoob" to "rowis-rawh-an-yakoob",
    "rawh" to "rawh-an-yaqub",
    "rawh-an-yaqub" to "rawh-an-yaqub",
    "ruwais" to "ruwais-an-yaqub",
    "ruwais-an-yaqub" to "ruwais-an-yaqub",
    "idris" to "idris-an-khalaf",
    "idris-an-khalaf" to "idris-an-khalaf",
    "ishaq" to "ishaq-an-khalaf",
    "ishaq-an-khalaf" to "ishaq-an-khalaf",
)

/** Exact mapping from Rust `FfiHomeRewayahCard.teacher` English names to `content:rewayat.people.<key>`. */
private val REWAYAH_TEACHER_TO_KEY: Map<String, String> = mapOf(
    "nafi'" to "nafi",
    "nafi" to "nafi",
    "ibn kathir" to "ibnKathir",
    "ibn katheer" to "ibnKathir",
    "abu amr" to "abuAmr",
    "abi amr" to "abuAmr",
    "ibn amir" to "ibnAmir",
    "ibn amer" to "ibnAmir",
    "asim" to "asim",
    "assem" to "asim",
    "hamzah" to "hamzah",
    "al-kisa'i" to "kisai",
    "al-kisai" to "kisai",
    "alkisaai" to "kisai",
    "abu ja'far" to "abuJafar",
    "abu jafar" to "abuJafar",
    "ya'qub" to "yaqub",
    "yaqub" to "yaqub",
    "yakoob" to "yaqub",
    "khalaf al-bazzar" to "khalafAlBazzar",
    "khalaf" to "khalafAlBazzar",
)

/** Localizes a rewayah display name via Rust `bayaan-i18n` (`content:rewayat.entries.<id>.displayName`). */
internal fun localizedRewayahDisplayName(
    slug: String?,
    fallback: String,
    strings: BayaanStrings,
): String {
    val cleanSlug = slug?.trim()?.lowercase(Locale.ROOT).orEmpty()
    val entryId = REWAYAH_SLUG_TO_ENTRY_ID[cleanSlug]
    if (entryId != null) {
        val localized = strings.get("content:rewayat.entries.$entryId.displayName", fallback = "")
        if (localized.isNotBlank()) return localized
    }
    if (cleanSlug.isNotBlank()) {
        val shortLocalized = strings.get("content:rewayah.short.$cleanSlug", fallback = "")
        if (shortLocalized.isNotBlank()) return shortLocalized
    }
    return fallback
}

/** Localizes a Qira'at teacher name via Rust `bayaan-i18n` (`content:rewayat.people.<key>`). */
internal fun localizedRewayahTeacher(
    teacher: String,
    strings: BayaanStrings,
): String {
    val normalized = teacher.trim().lowercase(Locale.ROOT)
    val key = REWAYAH_TEACHER_TO_KEY[normalized] ?: return teacher
    return strings.get("content:rewayat.people.$key", fallback = teacher)
}

/** Returns Arabic reciter name when the active UI language is RTL and Arabic metadata exists. */
internal fun localizedReciterName(reciter: FfiCatalogReciter, isRtl: Boolean): String =
    if (isRtl && !reciter.nameArabic.isNullOrBlank()) reciter.nameArabic!! else reciter.name
