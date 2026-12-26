package com.bayaan.nativeapp.ui.surahs

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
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
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.BayaanDropdownMenu
import com.bayaan.nativeapp.ui.components.BayaanMenuEntry
import com.bayaan.nativeapp.ui.components.BayaanMenuGroup
import com.bayaan.nativeapp.ui.components.BayaanMenuItem
import com.bayaan.nativeapp.ui.components.BayaanMushafIcons
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.home.FeatherPlusCircleVector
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
    // RN's rows in RN's order (`options/surahOptions.tsx`), then what only this app offers.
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
    if (hasDownloadOrRemove) {
        library += BayaanMenuItem(
            id = "download",
            title = surahDownloadOptionLabel(strings, isDownloaded, isDownloading, downloadProgress),
            destructive = isDownloaded,
            enabled = isDownloaded || !isDownloading,
        )
    }
    if (hasAddToQueue) {
        library += BayaanMenuItem(id = "add_queue", title = strings.get("sheets:options.addToQueue"))
    }
    if (hasAddToPlaylist) {
        library += BayaanMenuItem(id = "playlist", title = strings.get("sheets:options.addToCollection"))
    }
    if (hasShare) {
        library += BayaanMenuItem(id = "share", title = strings.get("common:actions.share"))
    }
    if (hasLearnAbout) {
        library += BayaanMenuItem(id = "info", title = strings.get("sheets:options.learnAboutSurah"))
    }

    val playback = mutableListOf(BayaanMenuItem(id = "play", title = strings.get("sheets:options.playNow")))
    if (hasOpenInMushaf) {
        playback += BayaanMenuItem(id = "mushaf", title = strings.get("sheets:whichAyah.openMushaf"))
    }
    if (hasPlayNext) {
        playback += BayaanMenuItem(id = "play_next", title = strings.get("player:queue.playNext"))
    }
    if (hasSwitchReciter) {
        playback += BayaanMenuItem(id = "switch_reciter", title = strings.get("home:reciterBrowse.title"))
    }

    return buildList {
        if (library.isNotEmpty()) add(BayaanMenuGroup(id = "library", items = library))
        add(BayaanMenuGroup(id = "playback", items = playback))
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
    /** The line below the name; without a reciter it is the surah's meaning. */
    reciterName: String? = null,
) {
    var showInfo by rememberSaveable(surah.id) { mutableStateOf(false) }
    if (showInfo) {
        SurahInfoSheet(surah = surah, onDismiss = onDismiss)
        return
    }

    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    val displayName = surahDisplayName(surah, strings.isRtl)
    val subtitle = reciterName?.takeIf { it.isNotBlank() } ?: surahMeaningOrNull(surah, strings.isRtl)
    fun closing(action: () -> Unit): () -> Unit = {
        onDismiss()
        action()
    }

    AdaptiveActionSheet(
        onDismiss = onDismiss,
        tabletPresentation = TabletSheetPresentation.MENU,
        paneLabel = displayName,
    ) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = 4.dp, bottom = 14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = displayName,
                style = type.style(18f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
            )
            if (subtitle != null) {
                Text(
                    text = subtitle,
                    style = type.style(13f, FontWeight.Medium),
                    color = colors.textTertiary,
                    textAlign = TextAlign.Center,
                )
            }
        }

        // Scrolls so the last options stay reachable in landscape and at large font sizes.
        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            // RN's card, then what only this app offers.
            SurahOptionsCard(
                buildList {
                    if (onToggleLove != null) {
                        val label = if (isLoved) "sheets:options.removeFromLoved" else "sheets:options.addToLoved"
                        add(SurahOption(strings.get(label), BayaanIcon.Heart, isFilled = isLoved, onClick = closing(onToggleLove)))
                    }
                    if (onDownloadOrRemove != null) {
                        add(
                            SurahOption(
                                label = surahDownloadOptionLabel(strings, isDownloaded, isDownloading, downloadProgress),
                                icon = if (isDownloaded) BayaanIcon.Trash else null,
                                vector = BayaanMushafIcons.ArrowDown,
                                isEnabled = isDownloaded || !isDownloading,
                                tag = "surah_option_download_or_remove",
                                onClick = closing(onDownloadOrRemove),
                            ),
                        )
                    }
                    if (onAddToQueue != null) {
                        add(
                            SurahOption(
                                label = strings.get("sheets:options.addToQueue"),
                                icon = BayaanIcon.Queue,
                                isFilled = true,
                                rotation = 180f,
                                onClick = closing(onAddToQueue),
                            ),
                        )
                    }
                    if (onAddToPlaylist != null) {
                        add(
                            SurahOption(
                                label = strings.get("sheets:options.addToCollection"),
                                vector = FeatherPlusCircleVector,
                                onClick = closing(onAddToPlaylist),
                            ),
                        )
                    }
                    if (onShare != null) {
                        add(SurahOption(strings.get("common:actions.share"), BayaanIcon.Share, onClick = closing(onShare)))
                    }
                    if (onGoToReciter != null) {
                        add(
                            SurahOption(
                                label = strings.get("sheets:options.goToReciter"),
                                vector = A5FeatherIcons.ProfileOutline,
                                onClick = closing(onGoToReciter),
                            ),
                        )
                    }
                    add(
                        SurahOption(
                            label = strings.get("sheets:options.learnAboutSurah"),
                            vector = A5FeatherIcons.LearnAbout,
                            tag = "surah_option_learn_about",
                            onClick = { showInfo = true },
                        ),
                    )
                },
            )
            SurahOptionsCard(
                buildList {
                    add(SurahOption(strings.get("sheets:options.playNow"), BayaanIcon.Play, onClick = closing(onPlayNow)))
                    if (onOpenInMushaf != null) {
                        add(
                            SurahOption(
                                label = strings.get("sheets:whichAyah.openMushaf"),
                                icon = BayaanIcon.Quran,
                                onClick = closing(onOpenInMushaf),
                            ),
                        )
                    }
                    if (onPlayNext != null) {
                        add(SurahOption(strings.get("player:queue.playNext"), BayaanIcon.Next, onClick = closing(onPlayNext)))
                    }
                    if (onSwitchReciter != null) {
                        add(
                            SurahOption(
                                label = strings.get("home:reciterBrowse.title"),
                                vector = A5FeatherIcons.ProfileOutline,
                                onClick = closing(onSwitchReciter),
                            ),
                        )
                    }
                },
            )
        }
    }
}

private class SurahOption(
    val label: String,
    val icon: BayaanIcon? = null,
    val vector: ImageVector? = null,
    val isFilled: Boolean = false,
    val isEnabled: Boolean = true,
    val rotation: Float = 0f,
    val tag: String? = null,
    val onClick: () -> Unit,
)

/** `card`, `option` and `divider` of `SurahOptionsSheet.tsx`. */
@Composable
private fun SurahOptionsCard(options: List<SurahOption>) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(12.dp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(colors.text(0.04f), shape)
            .border(1.dp, colors.text(0.06f), shape),
    ) {
        options.forEachIndexed { index, option ->
            if (index > 0) {
                HorizontalDivider(
                    modifier = Modifier.padding(horizontal = 14.dp),
                    thickness = 1.dp,
                    color = colors.text(0.06f),
                )
            }
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .then(option.tag?.let { Modifier.testTag(it) } ?: Modifier)
                    .clickable(enabled = option.isEnabled, role = Role.Button, onClick = option.onClick)
                    .alpha(if (option.isEnabled) 1f else 0.5f)
                    .heightIn(min = 44.dp)
                    .padding(horizontal = 14.dp, vertical = 11.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                val iconModifier = Modifier.size(18.dp).rotate(option.rotation)
                if (option.icon != null) {
                    BayaanIconImage(
                        icon = option.icon,
                        contentDescription = null,
                        filled = option.isFilled,
                        tint = colors.text,
                        modifier = iconModifier,
                    )
                } else if (option.vector != null) {
                    Icon(option.vector, contentDescription = null, tint = colors.text, modifier = iconModifier)
                }
                Text(
                    text = option.label,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    modifier = Modifier.weight(1f),
                )
            }
        }
    }
}
