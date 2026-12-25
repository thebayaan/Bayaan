package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan

/**
 * Downloads screen matching `develop-ref/app/(tabs)/(c.collection)/downloads.tsx`:
 * - Strictly NO storage bar (matches `origin/develop` — storage lives in Settings).
 * - Grouped strictly by Rust `groupDownloadsForView()` (`SingleTrack` vs `ReciterGroup`).
 * - Active Surah audio downloads expose Pause / Resume / Retry / Cancel backed by Rust `DownloadCoordinator`
 *   through `BayaanDownloadsBridge` / `BayaanDownloadExecutor`.
 */
@Composable
fun DownloadsScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onPlayAll: () -> Unit,
    onShuffleAll: () -> Unit,
    onPlayReciterAll: (reciterId: String) -> Unit,
    onPlaySingleDownload: (ResolvedDownloadedSurah) -> Unit,
    onQueueDownload: (ResolvedDownloadedSurah) -> Unit,
    onOpenReciterDownloads: (reciterId: String) -> Unit,
    onOpenReciter: (reciterId: String) -> Unit,
    onPauseTask: (taskId: String) -> Unit,
    onResumeTask: (taskId: String) -> Unit,
    onCancelTask: (taskId: String) -> Unit,
    onDeleteSingleDownload: (ResolvedDownloadedSurah) -> Unit,
    onDeleteReciterDownloads: (reciterId: String) -> Unit,
    onDeleteAllDownloads: () -> Unit,
    modifier: Modifier = Modifier,
    nowPlaying: CollectionNowPlaying = CollectionNowPlaying(),
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    lovedTracks: List<ResolvedLovedTrack> = state.lovedTracks,
    isOffline: Boolean = false,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()

    var showRemoveAllDialog by remember { mutableStateOf(false) }
    var deletingSingle by remember { mutableStateOf<ResolvedDownloadedSurah?>(null) }
    var deletingReciter by remember { mutableStateOf<ResolvedDownloadsRow.ReciterGroup?>(null) }

    val totalCount = state.downloadedSurahs.size
    val isCompletelyEmpty = state.groupedDownloads.isEmpty() && state.activeDownloads.isEmpty()

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(isCompletelyEmpty) {
        derivedStateOf {
            if (isCompletelyEmpty) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val title = strings.get("common:terms.downloads", "Downloads")
    val subtitle = strings.plural(
        key = "collection:downloadsScreen.surahsDownloaded",
        count = totalCount.toLong(),
        params = mapOf("count" to strings.formatNumber(totalCount)),
    )

    val headerActions = listOf(
        CollectionOptionAction(
            label = strings.get("collection:downloadsScreen.removeAll", "Remove All Downloads"),
            icon = BayaanIcon.Trash,
            destructive = true,
            enabled = totalCount > 0,
            onClick = { showRemoveAllDialog = true },
        ),
    )

    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background),
    ) {
        CollectionMaxWidthWrapper(modifier = Modifier.fillMaxSize()) {
            LazyColumn(
                state = listState,
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(bottom = bottomChrome + 32.dp),
            ) {
                item(key = "downloads_hero") {
                    CollectionHeroHeader(
                        title = title,
                        subtitle = subtitle,
                        icon = {
                            BayaanIconImage(
                                icon = BayaanIcon.Download,
                                contentDescription = null,
                                tint = colors.text,
                                filled = true,
                                modifier = Modifier.size(30.dp),
                            )
                        },
                        showPlaybackActions = totalCount > 0,
                        playbackEnabled = totalCount > 0,
                        onPlayAll = onPlayAll,
                        onShuffle = onShuffleAll,
                        optionsTitle = title,
                        optionsSubtitle = subtitle,
                        optionsActions = headerActions,
                    )
                }

                // Active Surah transfers with Pause / Resume / Retry / Cancel
                if (state.activeDownloads.isNotEmpty()) {
                    items(state.activeDownloads, key = { "active:${it.taskId}" }) { task ->
                        ActiveDownloadTaskCard(
                            task = task,
                            onPause = { onPauseTask(task.taskId) },
                            onResume = { onResumeTask(task.taskId) },
                            onCancel = { onCancelTask(task.taskId) },
                            isOffline = isOffline,
                        )
                    }
                    item(key = "active_downloads_spacer") {
                        Spacer(Modifier.height(6.dp))
                    }
                }

                if (isCompletelyEmpty) {
                    item(key = "downloads_empty") {
                        CollectionEmptyState(
                            title = strings.get("collection:collectionScreen.empty.downloads", "No downloads yet"),
                            subtitle = strings.get(
                                "collection:downloadsScreen.emptySubtitle",
                                "Download surahs to see them here",
                            ),
                            icon = {
                                BayaanIconImage(
                                    icon = BayaanIcon.Download,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                } else {
                    items(
                        items = state.groupedDownloads,
                        key = { row ->
                            when (row) {
                                is ResolvedDownloadsRow.ReciterGroup -> "group:${row.reciterId}"
                                is ResolvedDownloadsRow.SingleTrack -> "single:${row.track.uniqueKey}"
                            }
                        },
                    ) { row ->
                        when (row) {
                            is ResolvedDownloadsRow.ReciterGroup -> {
                                ReciterDownloadsGroupRow(
                                    group = row,
                                    onClick = { onOpenReciterDownloads(row.reciterId) },
                                    onPlayAll = { onPlayReciterAll(row.reciterId) },
                                    onGoToReciter = { onOpenReciter(row.reciterId) },
                                    onDeleteGroup = { deletingReciter = row },
                                )
                            }

                            is ResolvedDownloadsRow.SingleTrack -> {
                                val track = row.track
                                val rewayahAndStyle =
                                    rewayahStyleLabel(strings, track.rewayahDisplayName, track.styleKey)
                                val ref = track.toTrackRef()
                                val isCurrent = nowPlaying.isCurrent(
                                    null, track.reciterId, track.surahNumber, track.rewayatId,
                                )
                                val actions = buildList {
                                    add(
                                        CollectionOptionAction(
                                            label = strings.get("sheets:options.playNow", "Play Now"),
                                            icon = BayaanIcon.Play,
                                            onClick = { onPlaySingleDownload(track) },
                                        ),
                                    )
                                    addAll(
                                        collectionTrackActions(
                                            strings = strings,
                                            ref = ref,
                                            menu = menu,
                                            isLoved = isLovedCollectionTrack(lovedTracks, ref),
                                            onQueue = { onQueueDownload(track) },
                                            onGoToReciter = { onOpenReciter(track.reciterId) },
                                        ),
                                    )
                                    add(
                                        CollectionOptionAction(
                                            label = strings.get("sheets:downloadOptions.removeTitle", "Remove Download"),
                                            icon = BayaanIcon.Trash,
                                            destructive = true,
                                            onClick = { deletingSingle = track },
                                        ),
                                    )
                                }
                                CollectionTrackRow(
                                    surahNumber = track.surahNumber,
                                    title = track.surahName,
                                    reciterName = track.reciterDisplayName,
                                    artworkUrl = track.reciterImageUrl,
                                    rewayahLabel = rewayahAndStyle,
                                    isDownloaded = true,
                                    optionsTitle = track.surahName,
                                    optionsSubtitle = track.reciterDisplayName,
                                    optionsActions = actions,
                                    onClick = { onPlaySingleDownload(track) },
                                    surahGlyphFont = surahGlyphFont,
                                    reciterLookupName = track.reciterLookupName,
                                    isCurrent = isCurrent,
                                    isPlaying = isCurrent && nowPlaying.isPlaying,
                                    nowPlayingPalette = nowPlaying.palette,
                                )
                            }
                        }
                    }
                }
            }
        }

        CollectionTopBar(
            title = title,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = !isCompletelyEmpty,
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    if (showRemoveAllDialog) {
        CollectionDestructiveDialog(
            title = strings.get("collection:downloadsScreen.removeAllTitle", "Remove All Downloads?"),
            message = strings.get(
                "collection:downloadsScreen.removeAllConfirm",
                "This deletes every downloaded surah from this device. You can download them again later.",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { showRemoveAllDialog = false },
            onConfirm = onDeleteAllDownloads,
        )
    }

    val singleToDelete = deletingSingle
    if (singleToDelete != null) {
        CollectionDestructiveDialog(
            title = strings.get("sheets:downloadOptions.removeTitle", "Remove Download"),
            message = strings.get(
                "sheets:downloadOptions.removeMessage",
                "Are you sure you want to remove this download?",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { deletingSingle = null },
            onConfirm = { onDeleteSingleDownload(singleToDelete) },
        )
    }

    val reciterToDelete = deletingReciter
    if (reciterToDelete != null) {
        CollectionDestructiveDialog(
            title = strings.get("collection:downloadsScreen.removeAll", "Remove All Downloads"),
            message = strings.format(
                key = "collection:downloadsScreen.removeReciterConfirm",
                params = mapOf("reciter" to reciterToDelete.reciterDisplayName),
                fallback = "This deletes every downloaded surah by ${reciterToDelete.reciterDisplayName} from this device.",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { deletingReciter = null },
            onConfirm = { onDeleteReciterDownloads(reciterToDelete.reciterId) },
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ReciterDownloadsGroupRow(
    group: ResolvedDownloadsRow.ReciterGroup,
    onClick: () -> Unit,
    onPlayAll: () -> Unit,
    onGoToReciter: () -> Unit,
    onDeleteGroup: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    var showLongPressSheet by remember { mutableStateOf(false) }

    val surahsCount = strings.plural(
        key = "common:counts.surahs",
        count = group.downloadCount.toLong(),
        params = mapOf("count" to strings.formatNumber(group.downloadCount)),
    )
    val subtitle = strings.format(
        key = "collection:reciterDownloadsItem.subtitle",
        params = mapOf("surahs" to surahsCount),
        fallback = surahsCount,
    )

    val actions = listOf(
        CollectionOptionAction(
            label = strings.get("collection:downloadsScreen.playAll", "Play All"),
            icon = BayaanIcon.Play,
            onClick = onPlayAll,
        ),
        CollectionOptionAction(
            label = strings.get("sheets:options.goToReciter", "Go to Reciter"),
            vectorIcon = CollectionProfileIconFilled,
            onClick = onGoToReciter,
        ),
        CollectionOptionAction(
            label = strings.get("collection:downloadsScreen.removeAll", "Remove All Downloads"),
            icon = BayaanIcon.Trash,
            destructive = true,
            onClick = onDeleteGroup,
        ),
    )

    Row(
        modifier = Modifier
            .fillMaxWidth()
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
        CollectionReciterImage(
            imageUrl = group.reciterImageUrl,
            contentDescription = group.reciterDisplayName,
            size = 50.dp,
            cornerRadius = 4.dp,
            iconSize = 20.dp,
            reciterLookupName = group.reciterLookupName,
        )

        Spacer(Modifier.width(12.dp))

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = group.reciterDisplayName,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = subtitle,
                style = Bayaan.type.style(12f, FontWeight.Normal),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }

        Spacer(Modifier.width(8.dp))

        CollectionOptionsTrigger(
            title = group.reciterDisplayName,
            subtitle = surahsCount,
            actions = actions,
            iconTint = colors.text,
            iconSize = 18.dp,
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = group.reciterDisplayName,
            subtitle = surahsCount,
            actions = actions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}
