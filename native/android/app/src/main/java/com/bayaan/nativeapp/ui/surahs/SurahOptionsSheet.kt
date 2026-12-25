package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanNumber
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.BayaanDropdownMenu
import com.bayaan.nativeapp.ui.components.BayaanMenuEntry
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.math.roundToInt

/** Download row label: a finished download can be removed, a running one shows its percentage. */
internal fun surahDownloadOptionLabel(
    strings: BayaanStrings,
    isDownloaded: Boolean,
    isDownloading: Boolean,
    downloadProgress: Float?,
): String = when {
    isDownloaded -> strings.get("sheets:downloadOptions.removeTitle")
    isDownloading && downloadProgress != null -> strings.format(
        "sheets:options.downloading",
        mapOf("percent" to strings.formatNumber((downloadProgress.coerceIn(0f, 1f) * 100).roundToInt())),
    )
    isDownloading -> strings.get("common:status.downloading")
    else -> strings.get("common:actions.download")
}

/**
 * Builds canonical Material 3 [BayaanMenuEntry] list for Surah options (used by anchored tablet
 * [BayaanDropdownMenu] on `•••` tap, matching `m-03` & `OptionsMenu.tsx`).
 */
fun buildSurahDropdownEntries(
    strings: BayaanStrings,
    hasOpenInMushaf: Boolean,
    hasPlayNext: Boolean,
    hasAddToQueue: Boolean,
    hasToggleLove: Boolean,
    isLoved: Boolean,
    hasAddToPlaylist: Boolean,
    hasDownloadOrRemove: Boolean,
    isDownloaded: Boolean,
    isDownloading: Boolean,
    hasShare: Boolean,
    hasSwitchReciter: Boolean = false,
    hasLearnAbout: Boolean = false,
    downloadProgress: Float? = null,
): List<BayaanMenuEntry> {
    val primary = mutableListOf<BayaanMenuItem>()
    primary += BayaanMenuItem(id = "play", title = strings.get("sheets:options.playNow"))
    if (hasOpenInMushaf) {
        primary += BayaanMenuItem(id = "mushaf", title = strings.get("sheets:whichAyah.openMushaf"))
    }
    if (hasPlayNext) {
        primary += BayaanMenuItem(id = "play_next", title = strings.get("player:queue.playNext"))
    }
    if (hasAddToQueue) {
        primary += BayaanMenuItem(id = "add_queue", title = strings.get("sheets:options.addToQueue"))
    }

    val library = mutableListOf<BayaanMenuItem>()
    if (hasToggleLove) {
        library += BayaanMenuItem(
            id = "love",
            title = strings.get(
                if (isLoved) "sheets:options.removeFromLoved" else "sheets:options.addToLoved",
            ),
            checked = isLoved,
        )
    }
    if (hasAddToPlaylist) {
        library += BayaanMenuItem(id = "playlist", title = strings.get("sheets:options.addToCollection"))
    }
    if (hasDownloadOrRemove) {
        library += BayaanMenuItem(
            id = "download",
            title = surahDownloadOptionLabel(strings, isDownloaded, isDownloading, downloadProgress),
            destructive = isDownloaded,
            enabled = isDownloaded || !isDownloading,
        )
    }
    if (hasSwitchReciter) {
        library += BayaanMenuItem(id = "switch_reciter", title = strings.get("home:reciterBrowse.title"))
    }
    if (hasShare) {
        library += BayaanMenuItem(id = "share", title = strings.get("common:actions.share"))
    }
    if (hasLearnAbout) {
        library += BayaanMenuItem(id = "info", title = strings.get("sheets:options.learnAboutSurah"))
    }

    return buildList {
        if (primary.isNotEmpty()) add(BayaanMenuGroup(id = "primary", items = primary))
        if (library.isNotEmpty()) add(BayaanMenuGroup(id = "library", items = library))
    }
}

/**
 * Anchored Material 3 [BayaanDropdownMenu] for tablet `•••` tap on Surah rows (`m-03`).
 */
@Composable
fun SurahOptionsDropdownMenu(
    expanded: Boolean,
    onDismiss: () -> Unit,
    onPlayNow: () -> Unit,
    onOpenInMushaf: (() -> Unit)? = null,
    onPlayNext: (() -> Unit)? = null,
    onAddToQueue: (() -> Unit)? = null,
    isLoved: Boolean = false,
    onToggleLove: (() -> Unit)? = null,
    onAddToPlaylist: (() -> Unit)? = null,
    isDownloaded: Boolean = false,
    isDownloading: Boolean = false,
    onDownloadOrRemove: (() -> Unit)? = null,
    onShare: (() -> Unit)? = null,
    onSwitchReciter: (() -> Unit)? = null,
    downloadProgress: Float? = null,
    onLearnAboutSurah: (() -> Unit)? = null,
) {
    val strings = LocalBayaanStrings.current
    val entries = remember(
        strings,
        onOpenInMushaf != null,
        onPlayNext != null,
        onAddToQueue != null,
        onToggleLove != null,
        isLoved,
        onAddToPlaylist != null,
        onDownloadOrRemove != null,
        isDownloaded,
        isDownloading,
        onShare != null,
        onSwitchReciter != null,
        downloadProgress,
        onLearnAboutSurah != null,
    ) {
        buildSurahDropdownEntries(
            strings = strings,
            hasOpenInMushaf = onOpenInMushaf != null,
            hasPlayNext = onPlayNext != null,
            hasAddToQueue = onAddToQueue != null,
            hasToggleLove = onToggleLove != null,
            isLoved = isLoved,
            hasAddToPlaylist = onAddToPlaylist != null,
            hasDownloadOrRemove = onDownloadOrRemove != null,
            isDownloaded = isDownloaded,
            isDownloading = isDownloading,
            hasShare = onShare != null,
            hasSwitchReciter = onSwitchReciter != null,
            hasLearnAbout = onLearnAboutSurah != null,
            downloadProgress = downloadProgress,
        )
    }

    BayaanDropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss,
        entries = entries,
        onSelect = { id ->
            onDismiss()
            when (id) {
                "play" -> onPlayNow()
                "mushaf" -> onOpenInMushaf?.invoke()
                "play_next" -> onPlayNext?.invoke()
                "add_queue" -> onAddToQueue?.invoke()
                "love" -> onToggleLove?.invoke()
                "playlist" -> onAddToPlaylist?.invoke()
                "download" -> onDownloadOrRemove?.invoke()
                "switch_reciter" -> onSwitchReciter?.invoke()
                "share" -> onShare?.invoke()
                "info" -> onLearnAboutSurah?.invoke()
            }
        },
    )
}

/**
 * Reusable adaptive Surah actions sheet (`AdaptiveActionSheet(MENU)` — Material 3 ModalBottomSheet
 * on phones, compact `340dp` centered menu card on tablets, `m-03`) shared across Surahs tab,
 * Browse All Surahs, Reciter Profile, System Playlist Detail, and Search.
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SurahOptionsModalSheet(
    surah: SurahMeta,
    onDismiss: () -> Unit,
    onPlayNow: () -> Unit,
    onOpenInMushaf: (() -> Unit)? = null,
    onPlayNext: (() -> Unit)? = null,
    onAddToQueue: (() -> Unit)? = null,
    isLoved: Boolean = false,
    onToggleLove: (() -> Unit)? = null,
    onAddToPlaylist: (() -> Unit)? = null,
    isDownloaded: Boolean = false,
    isDownloading: Boolean = false,
    onDownloadOrRemove: (() -> Unit)? = null,
    onShare: (() -> Unit)? = null,
    onSwitchReciter: (() -> Unit)? = null,
    downloadProgress: Float? = null,
    onGoToReciter: (() -> Unit)? = null,
) {
    var showInfo by rememberSaveable(surah.id) { mutableStateOf(false) }
    if (showInfo) {
        SurahInfoSheet(surah = surah, onDismiss = onDismiss)
        return
    }

    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val glyphFont = rememberSurahNamesGlyphFontFamily()
    val displayName = surahDisplayName(surah, strings.isRtl)

    AdaptiveActionSheet(
        onDismiss = onDismiss,
        tabletPresentation = TabletSheetPresentation.MENU,
        paneLabel = displayName,
    ) {
        Row(
            modifier = Modifier
                .fillMaxWidth()
                .padding(bottom = 14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(
                modifier = Modifier
                    .size(width = 56.dp, height = 42.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.sheetCard),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = SurahGlyphMap.glyphFor(surah.id),
                    fontFamily = glyphFont,
                    fontSize = with(LocalDensity.current) { 20.dp.toSp() },
                    color = colors.text,
                )
            }
            Column(modifier = Modifier.weight(1f)) {
                Text(
                    text = "${bayaanNumber(surah.id)}. $displayName",
                    style = type.style(16f, FontWeight.Bold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    text = bayaanPlural("home:surahItem.verses", surah.versesCount.toLong()),
                    style = type.style(12.5f, FontWeight.Normal),
                    color = colors.textSecondary,
                )
            }
        }

        HorizontalDivider(color = colors.hairline)
        Spacer(modifier = Modifier.height(6.dp))

        // Scrolls so the last options stay reachable in landscape and at large font sizes.
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
        ) {
            SurahOptionRow(
                icon = BayaanIcon.Play,
                label = bayaanString("sheets:options.playNow"),
                onClick = {
                    onDismiss()
                    onPlayNow()
                },
            )
            if (onOpenInMushaf != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Quran,
                    label = bayaanString("sheets:whichAyah.openMushaf"),
                    onClick = {
                        onDismiss()
                        onOpenInMushaf()
                    },
                )
            }
            if (onPlayNext != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Next,
                    label = bayaanString("player:queue.playNext"),
                    onClick = {
                        onDismiss()
                        onPlayNext()
                    },
                )
            }
            if (onAddToQueue != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Queue,
                    label = bayaanString("sheets:options.addToQueue"),
                    onClick = {
                        onDismiss()
                        onAddToQueue()
                    },
                )
            }
            if (onToggleLove != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Heart,
                    filled = isLoved,
                    label = bayaanString(
                        if (isLoved) "sheets:options.removeFromLoved" else "sheets:options.addToLoved",
                    ),
                    onClick = {
                        onDismiss()
                        onToggleLove()
                    },
                )
            }
            if (onAddToPlaylist != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Playlist,
                    label = bayaanString("sheets:options.addToCollection"),
                    onClick = {
                        onDismiss()
                        onAddToPlaylist()
                    },
                )
            }
            if (onDownloadOrRemove != null) {
                SurahOptionRow(
                    icon = if (isDownloaded) BayaanIcon.Trash else BayaanIcon.Download,
                    label = surahDownloadOptionLabel(strings, isDownloaded, isDownloading, downloadProgress),
                    enabled = isDownloaded || !isDownloading,
                    onClick = {
                        onDismiss()
                        onDownloadOrRemove()
                    },
                    modifier = Modifier.testTag("surah_option_download_or_remove"),
                )
            }
            if (onSwitchReciter != null) {
                SurahOptionRow(
                    imageVector = A5FeatherIcons.ProfileOutline,
                    label = bayaanString("home:reciterBrowse.title"),
                    onClick = {
                        onDismiss()
                        onSwitchReciter()
                    },
                )
            }
            if (onShare != null) {
                SurahOptionRow(
                    icon = BayaanIcon.Share,
                    label = bayaanString("common:actions.share"),
                    onClick = {
                        onDismiss()
                        onShare()
                    },
                )
            }
            if (onGoToReciter != null) {
                SurahOptionRow(
                    imageVector = A5FeatherIcons.ProfileOutline,
                    label = bayaanString("sheets:options.goToReciter"),
                    onClick = {
                        onDismiss()
                        onGoToReciter()
                    },
                )
            }
            SurahOptionRow(
                imageVector = A5FeatherIcons.LearnAbout,
                label = bayaanString("sheets:options.learnAboutSurah"),
                onClick = { showInfo = true },
                modifier = Modifier.testTag("surah_option_learn_about"),
            )
        }
    }
}

@Composable
private fun SurahOptionRow(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: BayaanIcon? = null,
    imageVector: ImageVector? = null,
    filled: Boolean = false,
    enabled: Boolean = true,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(enabled = enabled, onClick = onClick)
            .alpha(if (enabled) 1f else 0.4f)
            .padding(horizontal = 8.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        if (icon != null) {
            BayaanIconImage(
                icon = icon,
                contentDescription = null,
                filled = filled,
                tint = colors.text,
                modifier = Modifier.size(20.dp),
            )
        } else if (imageVector != null) {
            Icon(
                imageVector = imageVector,
                contentDescription = null,
                tint = colors.text,
                modifier = Modifier.size(20.dp),
            )
        }
        Text(
            text = label,
            style = type.style(15f, FontWeight.Medium),
            color = colors.text,
        )
    }
}
