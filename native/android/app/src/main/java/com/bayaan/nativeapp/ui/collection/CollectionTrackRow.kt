package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.NowPlayingBars
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleStyle
import com.bayaan.nativeapp.ui.theme.Bayaan

internal val CollectionTabletRowShape = RoundedCornerShape(12.dp)

/** Page margin around track rows on tablets (`ipad-standards.md` section 5.2); 0 on phones. */
@Composable
internal fun collectionRowTabletInset(): Dp = when {
    !isCollectionTablet() -> 0.dp
    LocalConfiguration.current.screenWidthDp >= 900 -> 32.dp
    else -> 24.dp
}

/**
 * Exact `TrackItem.tsx` row layout for Loved Surahs, Playlist Detail, and Single Downloads:
 * `colors.card` background, `50.dp` `10.dp`-radius neutral reciter portrait, `14sp` SemiBold
 * numbered surah title + inline `16sp` `SurahNames` glyph (LTR only), `12sp` reciter name,
 * `10sp` rewayah label, monochrome downloaded badge, and `•••` options trigger.
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun CollectionTrackRow(
    surahNumber: Int,
    title: String,
    reciterName: String,
    artworkUrl: String?,
    rewayahLabel: String?,
    isDownloaded: Boolean,
    optionsTitle: String,
    optionsSubtitle: String,
    optionsActions: List<CollectionOptionAction>,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    leadingSlot: (@Composable () -> Unit)? = null,
    surahGlyphFont: FontFamily = rememberSurahNamesGlyphFontFamily(),
    showSurahNumberPrefix: Boolean = true,
    reciterLookupName: String? = null,
    tabletInset: Dp = collectionRowTabletInset(),
    /** The player is on this row's recitation. */
    isCurrent: Boolean = false,
    isPlaying: Boolean = false,
    nowPlayingPalette: List<String> = emptyList(),
    /** How far its running download is, 0..1; null when none is. */
    downloadProgress: Float? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val surahGlyph = remember(surahNumber) { collectionSurahGlyph(surahNumber) }
    var showLongPressSheet by remember { mutableStateOf(false) }
    val displayTitle = remember(surahNumber, title, showSurahNumberPrefix, strings.language) {
        if (showSurahNumberPrefix && surahNumber in 1..114) {
            val prefix = "${strings.formatNumber(surahNumber)}. "
            if (title.startsWith(prefix)) title else "$prefix$title"
        } else {
            title
        }
    }

    val nowPlayingState = strings.get("player:queue.nowPlaying", "Now Playing")
    Row(
        modifier = modifier
            .fillMaxWidth()
            .then(
                if (isCollectionTablet()) {
                    Modifier.padding(horizontal = tabletInset).clip(CollectionTabletRowShape)
                } else {
                    Modifier
                },
            )
            .background(colors.card)
            .then(
                if (isCurrent) Modifier.semantics { stateDescription = nowPlayingState } else Modifier,
            )
            .combinedClickable(
                role = Role.Button,
                onClick = onClick,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            )
            .padding(horizontal = 18.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (leadingSlot != null) {
            leadingSlot()
            Spacer(Modifier.width(8.dp))
        }

        CollectionReciterImage(
            imageUrl = artworkUrl,
            contentDescription = reciterName.ifBlank { title },
            size = 50.dp,
            cornerRadius = 10.dp,
            iconSize = 20.dp,
            reciterLookupName = reciterLookupName,
        )

        Spacer(Modifier.width(12.dp))

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                val titleStyle = Bayaan.type.style(14f, FontWeight.SemiBold)
                Text(
                    text = displayTitle,
                    // The playing row's title takes the surah's own gradient (`GradientText`).
                    style = if (isCurrent) {
                        activeSurahTitleStyle(titleStyle, surahNumber.coerceIn(1, 114))
                    } else {
                        titleStyle
                    },
                    color = if (isCurrent) Color.Unspecified else colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (!strings.isRtl && surahGlyph.isNotEmpty()) {
                    Text(
                        text = surahGlyph,
                        fontFamily = surahGlyphFont,
                        fontSize = 16.sp,
                        color = colors.text,
                        maxLines = 1,
                    )
                }
            }

            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                if (downloadProgress != null) {
                    val ring = Modifier
                        .size(13.dp)
                        .testTag("track_download_progress")
                    if (downloadProgress > 0f) {
                        CircularProgressIndicator(
                            progress = { downloadProgress },
                            modifier = ring,
                            color = colors.textSecondary,
                            trackColor = colors.text(0.08f),
                            strokeWidth = 1.5.dp,
                        )
                    } else {
                        CircularProgressIndicator(
                            modifier = ring,
                            color = colors.textSecondary,
                            strokeWidth = 1.5.dp,
                        )
                    }
                } else if (isDownloaded) {
                    Icon(
                        imageVector = A5FeatherIcons.ArrowDownCircle,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(13.dp),
                    )
                }
                Text(
                    text = reciterName,
                    style = Bayaan.type.style(12f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            if (!rewayahLabel.isNullOrBlank()) {
                Text(
                    text = rewayahLabel,
                    style = Bayaan.type.style(10f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        Spacer(Modifier.width(8.dp))

        CollectionOptionsTrigger(
            title = optionsTitle,
            subtitle = optionsSubtitle,
            actions = optionsActions,
            iconTint = colors.text,
            iconSize = 18.dp,
            indicator = if (isCurrent) {
                { CollectionNowPlayingBars(isPlaying, nowPlayingPalette) }
            } else {
                null
            },
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = optionsTitle,
            subtitle = optionsSubtitle,
            actions = optionsActions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}

/** The equalizer in the options button of the playing row. */
@Composable
internal fun CollectionNowPlayingBars(isPlaying: Boolean, paletteHexColors: List<String>) {
    NowPlayingBars(
        isPlaying = isPlaying,
        paletteHexColors = paletteHexColors,
        modifier = Modifier.testTag("collection_now_playing"),
        barWidth = 2.dp,
        maxHeight = 14.dp,
        gap = 1.2.dp,
    )
}
