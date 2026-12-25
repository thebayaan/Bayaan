package com.bayaan.nativeapp.ui.uploads

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionNowPlayingBars
import com.bayaan.nativeapp.ui.collection.CollectionOptionAction
import com.bayaan.nativeapp.ui.collection.CollectionOptionsSheet
import com.bayaan.nativeapp.ui.collection.CollectionOptionsTrigger
import com.bayaan.nativeapp.ui.collection.CollectionReciterImage
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleStyle
import com.bayaan.nativeapp.ui.theme.Bayaan

@Composable
internal fun EmptyUploadsState(
    isImporting: Boolean,
    strings: BayaanStrings,
    onAddRecitation: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(12.dp)

    Column(
        modifier = modifier.padding(start = 32.dp, end = 32.dp, bottom = 60.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Microphone,
            contentDescription = null,
            tint = colors.textSecondary,
            modifier = Modifier.size(48.dp),
        )
        Spacer(Modifier.height(16.dp))
        Text(
            text = strings.get("collection:collectionScreen.empty.uploads", "No uploads yet"),
            style = type.style(17f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(8.dp))
        Text(
            text = strings.get(
                "collection:uploadsScreen.emptySubtitle",
                "Upload recitations to see them here",
            ),
            style = type.style(13f, FontWeight.Normal),
            color = colors.textSecondary,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(20.dp))
        Row(
            modifier = Modifier
                .clip(shape)
                .background(colors.text(0.06f), shape)
                .clickable(enabled = !isImporting, role = Role.Button, onClick = onAddRecitation)
                .padding(horizontal = 32.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (isImporting) {
                CircularProgressIndicator(
                    color = colors.textSecondary,
                    strokeWidth = 2.dp,
                    modifier = Modifier.size(16.dp),
                )
            } else {
                BayaanIconImage(
                    icon = BayaanIcon.Plus,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            }
            Text(
                text = if (isImporting) {
                    strings.get("collection:uploadsScreen.opening", "Opening...")
                } else {
                    strings.get("collection:uploadsScreen.addRecitation", "Add Recitation")
                },
                style = type.style(13f, FontWeight.SemiBold),
                color = colors.textSecondary,
            )
        }
    }
}

@Composable
internal fun AddRecitationBar(
    isImporting: Boolean,
    strings: BayaanStrings,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .clickable(enabled = !isImporting, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
    ) {
        if (isImporting) {
            CircularProgressIndicator(
                color = colors.textSecondary,
                strokeWidth = 2.dp,
                modifier = Modifier.size(16.dp),
            )
        } else {
            BayaanIconImage(
                icon = BayaanIcon.Plus,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(16.dp),
            )
        }
        Text(
            text = if (isImporting) {
                strings.get("collection:uploadsScreen.opening", "Opening...")
            } else {
                strings.get("collection:uploadsScreen.addRecitation", "Add Recitation")
            },
            style = type.style(13f, FontWeight.SemiBold),
            color = colors.textSecondary,
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
internal fun UploadListRow(
    row: ResolvedUploadRow,
    formattedTitle: String,
    subtitle: String,
    isActiveTrack: Boolean,
    isPlaying: Boolean,
    paletteHexColors: List<String>,
    strings: BayaanStrings,
    optionsActions: List<CollectionOptionAction>,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val haptics = LocalHapticFeedback.current
    val upload = row.upload
    var showLongPressSheet by remember { mutableStateOf(false) }
    val moreOptionsLabel = strings.get("player:a11y.moreOptions", "More options")

    val inlineBadges = remember(upload, strings.language) {
        buildList {
            if (upload.startVerse != null) {
                val badge = if (upload.endVerse != null && upload.endVerse > upload.startVerse) {
                    "${strings.formatNumber(upload.startVerse)}-${strings.formatNumber(upload.endVerse)}"
                } else {
                    val vStart = strings.formatNumber(upload.startVerse)
                    strings.format(
                        key = "collection:uploadsScreen.verseShort",
                        params = mapOf("verse" to vStart),
                        fallback = "v$vStart",
                    )
                }
                add(badge)
            }
            upload.recordingType?.let { rec ->
                add(strings.get(rec.badgeKey, rec.name))
            }
            if (upload.uploadType == UploadType.OTHER) {
                upload.category?.let { cat ->
                    add(strings.get(cat.uploadsChipKey, cat.name))
                }
            }
        }
    }

    val tertiaryLine = remember(upload, row.localizedRewayah, strings.language) {
        if (upload.uploadType == UploadType.SURAH || upload.surahNumber != null) {
            buildList {
                row.localizedRewayah?.takeIf { it.isNotBlank() }?.let(::add)
                upload.style?.trim()?.takeIf { it.isNotEmpty() }?.let { rawStyle ->
                    val styleOption = UploadRecitationStyle.fromId(rawStyle)
                    add(if (styleOption != null) strings.get(styleOption.i18nKey, rawStyle) else rawStyle)
                }
            }.joinToString(" · ").takeIf { it.isNotBlank() }
        } else {
            null
        }
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(if (isActiveTrack) colors.text(0.04f) else colors.background)
            // Only set on the playing row, or TalkBack reads every other row as "not selected".
            .then(if (isActiveTrack) Modifier.semantics { selected = true } else Modifier)
            .combinedClickable(
                role = Role.Button,
                onClick = onClick,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            )
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (upload.reciterId != null) {
            CollectionReciterImage(
                imageUrl = row.reciterArtworkUrl,
                contentDescription = row.reciterName ?: subtitle,
                size = 44.dp,
                cornerRadius = 10.dp,
                iconSize = 18.dp,
                reciterLookupName = row.reciterLookupName,
            )
        } else {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.text(0.06f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = FeatherMusicIcon,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(18.dp),
                )
            }
        }

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                val titleStyle = type.style(13f, FontWeight.Bold)
                Text(
                    text = formattedTitle,
                    style = if (isActiveTrack) {
                        activeSurahTitleStyle(titleStyle, upload.surahNumber ?: 0)
                    } else {
                        titleStyle
                    },
                    color = if (isActiveTrack) Color.Unspecified else colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                for (badge in inlineBadges) {
                    UploadTagBadge(text = badge)
                }
            }

            Text(
                text = subtitle,
                style = type.style(11f, FontWeight.Medium),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )

            if (!tertiaryLine.isNullOrBlank()) {
                Text(
                    text = tertiaryLine,
                    style = type.style(10f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        CollectionOptionsTrigger(
            title = formattedTitle,
            subtitle = subtitle,
            actions = optionsActions,
            iconTint = colors.text,
            iconSize = 18.dp,
            contentDescription = moreOptionsLabel,
            indicator = if (isActiveTrack) {
                {
                    Box(Modifier.semantics { contentDescription = moreOptionsLabel }) {
                        CollectionNowPlayingBars(isPlaying, paletteHexColors)
                    }
                }
            } else {
                null
            },
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = formattedTitle,
            subtitle = subtitle,
            actions = optionsActions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}

@Composable
private fun UploadTagBadge(text: String) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(4.dp))
            .background(colors.text(0.06f))
            .padding(horizontal = 6.dp, vertical = 1.dp),
    ) {
        Text(
            text = text,
            style = type.style(9f, FontWeight.SemiBold),
            color = colors.textSecondary,
            maxLines = 1,
        )
    }
}
