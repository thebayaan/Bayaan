package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.surahs.activeSurahTitleStyle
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

/**
 * Active Surah audio transfer card backed by Rust `DownloadCoordinator` & `BayaanDownloadExecutor`
 * with interactive Pause / Resume / Retry / Cancel buttons.
 */
@Composable
fun ActiveDownloadTaskCard(
    task: ActiveSurahDownloadTask,
    onPause: () -> Unit,
    onResume: () -> Unit,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
    isOffline: Boolean = false,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val shape = RoundedCornerShape(14.dp)
    val accent = CollectionCategoryId.DOWNLOADS.tintColor

    val statusText = when (task.state) {
        DownloadState.PENDING -> if (isOffline) {
            strings.get("common:status.offline", "You're offline")
        } else {
            strings.get("common:status.loading", "Loading…")
        }
        DownloadState.DOWNLOADING, DownloadState.VERIFYING -> strings.format(
            key = "sheets:options.downloading",
            params = mapOf("percent" to strings.formatNumber(task.percent)),
            fallback = "${strings.formatNumber(task.percent)}%",
        )
        DownloadState.PAUSED -> strings.get("player:reciterProfile.downloadAll.stoppedTitle", "Download Stopped")
        DownloadState.FAILED -> strings.get(
            if (isOffline) "sheets:options.downloadOfflineHint" else "sheets:options.downloadFailedHint",
        )
        DownloadState.COMPLETED -> strings.get("common:status.downloaded", "Downloaded")
        DownloadState.CANCELLED -> strings.get("sheets:playlistContext.partialTitle", "Download Incomplete")
    }

    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 5.dp)
            .clip(shape)
            .background(colors.text(0.04f), shape)
            .border(1.dp, colors.text(0.08f), shape)
            .padding(horizontal = 14.dp, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Column(
                modifier = Modifier.weight(1f),
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Text(
                    text = task.title,
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                val secondLine = listOf(task.subtitle, statusText)
                    .filter { it.isNotBlank() }
                    .joinToString(" • ")
                Text(
                    text = secondLine,
                    style = Bayaan.type.style(12f, FontWeight.Normal),
                    color = if (task.state == DownloadState.FAILED) colors.error else colors.textSecondary,
                    // The failure hint is a sentence.
                    maxLines = if (task.state == DownloadState.FAILED) 3 else 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }

            // Pause / Resume / Retry action button
            when (task.state) {
                DownloadState.PENDING, DownloadState.DOWNLOADING, DownloadState.VERIFYING -> {
                    DownloadActionIconButton(
                        contentDescription = strings.get("common:actions.pause", "Pause"),
                        onClick = onPause,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.Pause,
                            contentDescription = null,
                            tint = colors.text,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }

                DownloadState.PAUSED -> {
                    DownloadActionIconButton(
                        contentDescription = strings.get("player:adhkar.resume", "Resume"),
                        onClick = onResume,
                    ) {
                        BayaanIconImage(
                            icon = BayaanIcon.Play,
                            contentDescription = null,
                            tint = accent,
                            modifier = Modifier.size(15.dp),
                        )
                    }
                }

                DownloadState.FAILED -> {
                    DownloadActionIconButton(
                        contentDescription = strings.get("common:actions.retry", "Retry"),
                        onClick = onResume,
                    ) {
                        Icon(
                            imageVector = Icons.Filled.Refresh,
                            contentDescription = null,
                            tint = accent,
                            modifier = Modifier.size(17.dp),
                        )
                    }
                }

                else -> Unit
            }

            // Cancel button
            DownloadActionIconButton(
                contentDescription = strings.get("common:actions.cancel", "Cancel"),
                onClick = onCancel,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Close,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            }
        }

        if (task.state == DownloadState.PENDING && task.bytesTotal == null) {
            LinearProgressIndicator(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp)),
                color = accent,
                trackColor = colors.text(0.08f),
                strokeCap = StrokeCap.Round,
            )
        } else {
            val fillColor = if (task.state == DownloadState.FAILED) colors.error else accent
            val clampedProgress = task.progress.coerceIn(0f, 1f)
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(4.dp)
                    .clip(RoundedCornerShape(2.dp))
                    .background(colors.text(0.08f)),
            ) {
                if (clampedProgress > 0f) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(clampedProgress)
                            .clip(RoundedCornerShape(2.dp))
                            .background(fillColor),
                    )
                }
            }
        }
    }
}

@Composable
private fun DownloadActionIconButton(
    contentDescription: String,
    onClick: () -> Unit,
    icon: @Composable () -> Unit,
) {
    val colors = Bayaan.colors
    Box(
        modifier = Modifier
            .size(34.dp)
            .clip(RoundedCornerShape(9.dp))
            .background(colors.text(0.06f))
            .semantics { this.contentDescription = contentDescription }
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        icon()
    }
}

/**
 * Reciter Downloads Detail screen matching `develop-ref/components/collection/ReciterDownloadsList.tsx`:
 * - `80.dp` `6.dp`-radius reciter artwork hero + Play All / Shuffle / Remove All actions
 * - Active downloads for this reciter (Pause/Resume/Retry/Cancel)
 * - Surah list sorted by Rust `downloadsForReciterSorted(reciterId)` with `SurahNames` calligraphy glyph
 */
@Composable
fun ReciterDownloadsScreen(
    reciterId: String,
    reciterName: String,
    reciterImageUrl: String?,
    downloads: List<ResolvedDownloadedSurah>,
    activeTasksForReciter: List<ActiveSurahDownloadTask>,
    showBack: Boolean,
    onBack: () -> Unit,
    onPlayAll: () -> Unit,
    onShuffle: () -> Unit,
    onPlayFromDownload: (ResolvedDownloadedSurah) -> Unit,
    onQueueDownload: (ResolvedDownloadedSurah) -> Unit,
    onOpenReciter: () -> Unit,
    onPauseTask: (taskId: String) -> Unit,
    onResumeTask: (taskId: String) -> Unit,
    onCancelTask: (taskId: String) -> Unit,
    onDeleteDownload: (ResolvedDownloadedSurah) -> Unit,
    onDeleteAllForReciter: () -> Unit,
    modifier: Modifier = Modifier,
    reciterLookupName: String? = null,
    nowPlaying: CollectionNowPlaying = CollectionNowPlaying(),
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    lovedTracks: List<ResolvedLovedTrack> = emptyList(),
    isOffline: Boolean = false,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()

    var showRemoveAllDialog by remember { mutableStateOf(false) }
    var deletingSingle by remember { mutableStateOf<ResolvedDownloadedSurah?>(null) }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(downloads.isEmpty()) {
        derivedStateOf {
            if (downloads.isEmpty()) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val subtitle = strings.plural(
        key = "collection:downloadsScreen.surahsDownloaded",
        count = downloads.size.toLong(),
        params = mapOf("count" to strings.formatNumber(downloads.size)),
    )

    val headerActions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:options.goToReciter", "Go to Reciter"),
            vectorIcon = CollectionProfileIconFilled,
            onClick = onOpenReciter,
        ),
        CollectionOptionAction(
            label = strings.get("collection:downloadsScreen.removeAll", "Remove All Downloads"),
            icon = BayaanIcon.Trash,
            destructive = true,
            enabled = downloads.isNotEmpty(),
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
                // Reciter artwork hero (`80.dp`, `6.dp` radius) + LTR transport actions
                item(key = "reciter_downloads_hero_$reciterId") {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .statusBarsPadding()
                            .padding(start = 20.dp, end = 20.dp, top = 40.dp, bottom = 14.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        CollectionReciterImage(
                            imageUrl = reciterImageUrl,
                            contentDescription = reciterName,
                            size = 80.dp,
                            cornerRadius = 6.dp,
                            iconSize = 32.dp,
                            reciterLookupName = reciterLookupName,
                        )
                        Spacer(Modifier.height(12.dp))
                        Text(
                            text = reciterName,
                            style = Bayaan.type.style(
                                17f,
                                FontWeight.Bold,
                                letterSpacing = if (strings.allowsLetterSpacing) (-0.3).sp else 0.sp,
                            ),
                            color = colors.text,
                            textAlign = TextAlign.Center,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                        )
                        Spacer(Modifier.height(8.dp))
                        Text(
                            text = subtitle,
                            style = Bayaan.type.style(12f, FontWeight.Normal),
                            color = colors.text,
                            textAlign = TextAlign.Center,
                        )
                        if (downloads.isNotEmpty()) {
                            Spacer(Modifier.height(14.dp))
                            // The row keeps its order in Arabic; the menu opened from it does not.
                            val pageDirection = LocalLayoutDirection.current
                            CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                                Row(
                                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                                    verticalAlignment = Alignment.CenterVertically,
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .size(42.dp)
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.textSecondary(0.08f)),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        CompositionLocalProvider(LocalLayoutDirection provides pageDirection) {
                                            CollectionOptionsTrigger(
                                                title = reciterName,
                                                subtitle = subtitle,
                                                actions = headerActions,
                                                iconTint = colors.text,
                                                iconSize = 20.dp,
                                            )
                                        }
                                    }
                                    Box(
                                        modifier = Modifier
                                            .size(42.dp)
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.text)
                                            .clickable(role = Role.Button, onClick = onPlayAll),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        BayaanIconImage(
                                            icon = BayaanIcon.Play,
                                            contentDescription = strings.get("common:actions.play", "Play"),
                                            tint = colors.background,
                                            modifier = Modifier
                                                .padding(start = 4.dp)
                                                .size(16.dp),
                                        )
                                    }
                                    Box(
                                        modifier = Modifier
                                            .size(42.dp)
                                            .clip(RoundedCornerShape(12.dp))
                                            .background(colors.textSecondary(0.08f))
                                            .clickable(role = Role.Button, onClick = onShuffle),
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        BayaanIconImage(
                                            icon = BayaanIcon.Shuffle,
                                            contentDescription = strings.get("common:actions.shuffle", "Shuffle"),
                                            tint = colors.text,
                                            modifier = Modifier.size(20.dp),
                                        )
                                    }
                                }
                            }
                        }
                    }
                }

                if (activeTasksForReciter.isNotEmpty()) {
                    items(activeTasksForReciter, key = { "reciter_active:${it.taskId}" }) { task ->
                        ActiveDownloadTaskCard(
                            task = task,
                            onPause = { onPauseTask(task.taskId) },
                            onResume = { onResumeTask(task.taskId) },
                            onCancel = { onCancelTask(task.taskId) },
                            isOffline = isOffline,
                        )
                    }
                }

                if (downloads.isEmpty() && activeTasksForReciter.isEmpty()) {
                    item(key = "reciter_downloads_empty") {
                        CollectionEmptyState(
                            title = strings.get("collection:reciterDownloads.empty", "No downloads for this reciter"),
                            subtitle = "",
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
                    items(downloads, key = { it.uniqueKey }) { dl ->
                        val isCurrent = nowPlaying.isCurrent(null, dl.reciterId, dl.surahNumber, dl.rewayatId)
                        ReciterDownloadedSurahRow(
                            download = dl,
                            surahGlyphFont = surahGlyphFont,
                            onPlay = { onPlayFromDownload(dl) },
                            onQueue = { onQueueDownload(dl) },
                            onRemove = { deletingSingle = dl },
                            menu = menu,
                            isLoved = isLovedCollectionTrack(lovedTracks, dl.toTrackRef()),
                            isCurrent = isCurrent,
                            isPlaying = isCurrent && nowPlaying.isPlaying,
                            nowPlayingPalette = nowPlaying.palette,
                        )
                    }
                }
            }
        }

        CollectionTopBar(
            title = reciterName,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = downloads.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    if (showRemoveAllDialog) {
        CollectionDestructiveDialog(
            title = strings.get("collection:downloadsScreen.removeAll", "Remove All Downloads"),
            message = strings.format(
                key = "collection:downloadsScreen.removeReciterConfirm",
                params = mapOf("reciter" to reciterName),
                fallback = "This deletes every downloaded surah by $reciterName from this device.",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { showRemoveAllDialog = false },
            onConfirm = onDeleteAllForReciter,
        )
    }

    val single = deletingSingle
    if (single != null) {
        CollectionDestructiveDialog(
            title = strings.get("sheets:downloadOptions.removeTitle", "Remove Download"),
            message = strings.get(
                "sheets:downloadOptions.removeMessage",
                "Are you sure you want to remove this download?",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { deletingSingle = null },
            onConfirm = { onDeleteDownload(single) },
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ReciterDownloadedSurahRow(
    download: ResolvedDownloadedSurah,
    surahGlyphFont: androidx.compose.ui.text.font.FontFamily,
    onPlay: () -> Unit,
    onQueue: () -> Unit,
    onRemove: () -> Unit,
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    isLoved: Boolean = false,
    isCurrent: Boolean = false,
    isPlaying: Boolean = false,
    nowPlayingPalette: List<String> = emptyList(),
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val glyph = remember(download.surahNumber) { collectionSurahGlyph(download.surahNumber) }
    var showLongPressSheet by remember { mutableStateOf(false) }

    val detailSubtitle = rewayahStyleLabel(strings, download.rewayahDisplayName, download.styleKey).orEmpty()

    val actions = buildList {
        add(
            CollectionOptionAction(
                label = strings.get("sheets:options.playNow", "Play Now"),
                icon = BayaanIcon.Play,
                onClick = onPlay,
            ),
        )
        addAll(
            collectionTrackActions(
                strings = strings,
                ref = download.toTrackRef(),
                menu = menu,
                isLoved = isLoved,
                onQueue = onQueue,
            ),
        )
        add(
            CollectionOptionAction(
                label = strings.get("sheets:downloadOptions.removeTitle", "Remove Download"),
                icon = BayaanIcon.Trash,
                destructive = true,
                onClick = onRemove,
            ),
        )
    }
    val nowPlayingState = strings.get("player:queue.nowPlaying", "Now Playing")

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .then(
                if (isCurrent) Modifier.semantics { stateDescription = nowPlayingState } else Modifier,
            )
            .combinedClickable(
                role = Role.Button,
                onClick = onPlay,
                onLongClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                    showLongPressSheet = true
                },
            )
            .padding(horizontal = 18.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            modifier = Modifier
                .size(44.dp)
                .clip(RoundedCornerShape(10.dp))
                .background(colors.text(0.05f)),
            contentAlignment = Alignment.Center,
        ) {
            Text(
                text = strings.formatNumber(download.surahNumber),
                style = Bayaan.type.style(13f, FontWeight.SemiBold),
                color = colors.textSecondary,
            )
        }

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
                    text = download.surahName,
                    style = if (isCurrent) {
                        activeSurahTitleStyle(titleStyle, download.surahNumber.coerceIn(1, 114))
                    } else {
                        titleStyle
                    },
                    color = if (isCurrent) Color.Unspecified else colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                if (!strings.isRtl && glyph.isNotEmpty()) {
                    Text(
                        text = glyph,
                        fontFamily = surahGlyphFont,
                        fontSize = 18.sp,
                        color = colors.text,
                        maxLines = 1,
                    )
                }
            }
            if (detailSubtitle.isNotBlank()) {
                Text(
                    text = detailSubtitle,
                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        Spacer(Modifier.width(8.dp))

        CollectionOptionsTrigger(
            title = download.surahName,
            subtitle = download.reciterDisplayName,
            actions = actions,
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
            title = download.surahName,
            subtitle = download.reciterDisplayName,
            actions = actions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}
