package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Edit
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan

// ── 2. Playlist Detail + Drag-to-Reorder + Add Track Sheet ───────────────────

/**
 * Playlist detail screen with smooth drag-to-reorder persisted in Rust `reorderPlaylistItems()`,
 * Play All / Shuffle / Download Playlist / Add Track / Remove Track.
 */
@Composable
fun PlaylistDetailScreen(
    playlistId: String,
    state: CollectionUiState,
    tracks: List<ResolvedPlaylistTrack>,
    showBack: Boolean,
    onBack: () -> Unit,
    onPlayTracks: (tracks: List<ResolvedPlaylistTrack>, startIndex: Int) -> Unit,
    onShuffleTracks: (tracks: List<ResolvedPlaylistTrack>) -> Unit,
    onQueueTrack: (ResolvedPlaylistTrack) -> Unit,
    onAddTrack: (surahNumber: Int, reciterId: String, rewayatId: String?) -> Unit,
    onRemoveTrack: (itemId: String) -> Unit,
    onReorderTracks: (orderedItemIds: List<String>) -> Unit,
    onDownloadTrack: (ResolvedPlaylistTrack) -> Unit,
    onDownloadPlaylist: (List<ResolvedPlaylistTrack>) -> Unit,
    onUpdatePlaylist: (name: String, colorHex: String) -> Unit,
    onDeletePlaylist: () -> Unit,
    onOpenReciter: (String) -> Unit,
    modifier: Modifier = Modifier,
    onRankReciters: (suspend (query: String, candidates: List<FfiCatalogReciter>) -> List<FfiCatalogReciter>)? = null,
    isLoadingTracks: Boolean = false,
    /** Play All skips rows that cannot be played; a tap on such a row does nothing. */
    onPlayAllTracks: (tracks: List<ResolvedPlaylistTrack>) -> Unit = { onPlayTracks(it, 0) },
    nowPlaying: CollectionNowPlaying = CollectionNowPlaying(),
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    runningDownload: DownloadBatchOutcome.Pending? = null,
    onRankSurahs: (suspend (query: String, candidates: List<FfiSurahMeta>) -> List<FfiSurahMeta>)? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val rowTabletInset = collectionRowTabletInset()
    val rowShape = if (isCollectionTablet()) CollectionTabletRowShape else RectangleShape
    val haptics = LocalHapticFeedback.current
    val density = LocalDensity.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()

    val playlist = state.playlists.firstOrNull { it.id == playlistId }
    var isDeleting by remember(playlistId) { mutableStateOf(false) }
    // Keyed by isLoadingTracks: the first list frame needs the tracks, or its scroll position is lost.
    val workingState = remember(playlistId, isLoadingTracks) { mutableStateOf(tracks) }
    var workingTracks by workingState
    var pendingReorderIds by remember(playlistId) { mutableStateOf<List<String>?>(null) }
    val listState = rememberLazyListState()
    val drag = remember(listState) { RowDragState<ResolvedPlaylistTrack>(listState) { it.id } }
    var topBarHeightPx by remember { mutableIntStateOf(0) }

    LaunchedEffect(tracks) {
        if (drag.draggingKey != null) return@LaunchedEffect
        val pending = pendingReorderIds
        if (pending != null) {
            val incomingIds = tracks.map { it.id }
            if (incomingIds == pending || incomingIds.toSet() != pending.toSet()) {
                workingTracks = tracks
                pendingReorderIds = null
            }
        } else {
            workingTracks = tracks
        }
    }

    val latestTracks by rememberUpdatedState(tracks)
    // The state itself: several drag events can arrive before the next recomposition.
    val latestWorking by rememberUpdatedState(workingState)
    val latestOnReorderTracks by rememberUpdatedState(onReorderTracks)

    /** Keeps the order on screen and saves it, if the drag changed it. */
    fun dropDraggedRow() {
        drag.stop()
        val finalIds = latestWorking.value.map { it.id }
        if (finalIds == (pendingReorderIds ?: latestTracks.map { it.id })) {
            if (pendingReorderIds == null) latestWorking.value = latestTracks
        } else {
            pendingReorderIds = finalIds
            latestOnReorderTracks(finalIds)
        }
    }

    fun onRowsMoved(moved: List<ResolvedPlaylistTrack>) {
        latestWorking.value = moved
        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
    }

    var showEditSheet by remember { mutableStateOf(false) }
    var showAddTrackSheet by remember { mutableStateOf(false) }
    var showDeleteDialog by remember { mutableStateOf(false) }

    RowDragAutoScroll(
        drag = drag,
        items = { latestWorking.value },
        topInsetPx = topBarHeightPx.toFloat(),
        bottomInsetPx = with(density) { bottomChrome.toPx() },
        onReorder = ::onRowsMoved,
    )

    val headerTitleAlpha by rememberCollectionTitleAlpha(
        listState,
        alwaysShown = playlist == null || workingTracks.isEmpty(),
    )

    if (playlist == null) {
        if (isDeleting) {
            Box(
                modifier = modifier
                    .fillMaxSize()
                    .background(colors.background),
            )
            return
        }
        Column(
            modifier = modifier
                .fillMaxSize()
                .background(colors.background),
        ) {
            CollectionTopBar(
                title = strings.get("common:terms.playlist", "Playlist"),
                showBack = showBack,
                onBack = onBack,
            )
            CollectionEmptyState(
                title = strings.get("collection:playlistDetail.notFound", "This playlist no longer exists"),
                subtitle = "",
                icon = {
                    BayaanIconImage(
                        icon = BayaanIcon.Playlist,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(48.dp),
                    )
                },
            )
        }
        return
    }

    if (isLoadingTracks) {
        CollectionLoadingScaffold(
            title = playlist.name,
            showBack = showBack,
            onBack = onBack,
            modifier = modifier,
        )
        return
    }

    val accent = parseHexColor(playlist.colorHex, CollectionCategoryId.PLAYLISTS.tintColor)
    val countLabel = strings.plural(
        key = "common:counts.surahs",
        count = workingTracks.size.toLong(),
        params = mapOf("count" to strings.formatNumber(workingTracks.size)),
    )

    val catalogRows = workingTracks.filter { it.isCatalogRecitation }
    val allDownloaded = catalogRows.isNotEmpty() && catalogRows.all { it.isDownloaded }
    val headerOptions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:playlistContext.edit", "Edit Playlist"),
            vectorIcon = Icons.Filled.Edit,
            onClick = { showEditSheet = true },
        ),
        CollectionOptionAction(
            label = when {
                runningDownload != null -> batchMenuLabel(strings, runningDownload)
                allDownloaded -> strings.get("sheets:options.downloaded", "Downloaded")
                else -> strings.get("sheets:playlistContext.download", "Download Playlist")
            },
            icon = BayaanIcon.Download,
            enabled = runningDownload == null && catalogRows.any { !it.isDownloaded },
            onClick = { onDownloadPlaylist(workingTracks) },
        ),
        CollectionOptionAction(
            label = strings.get("sheets:playlistContext.delete", "Delete Playlist"),
            icon = BayaanIcon.Trash,
            destructive = true,
            onClick = { showDeleteDialog = true },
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
                item(key = "playlist_detail_hero") {
                    CollectionHeroHeader(
                        title = playlist.name,
                        subtitle = countLabel,
                        // Neutral also for a coloured playlist (`PlaylistHeader.tsx`).
                        icon = {
                            BayaanIconImage(
                                icon = BayaanIcon.Playlist,
                                contentDescription = null,
                                tint = colors.text,
                                modifier = Modifier.size(30.dp),
                            )
                        },
                        showPlaybackActions = true,
                        playbackEnabled = workingTracks.isNotEmpty(),
                        onPlayAll = { onPlayAllTracks(workingTracks) },
                        onShuffle = { onShuffleTracks(workingTracks) },
                        optionsTitle = playlist.name,
                        optionsSubtitle = countLabel,
                        optionsActions = headerOptions,
                    )
                }

                item(key = "playlist_detail_add_track") {
                    CollectionActionBar(
                        label = "${strings.get("common:actions.add", "Add")} ${strings.get("common:terms.surah", "Surah")}",
                        onClick = { showAddTrackSheet = true },
                        modifier = Modifier.padding(vertical = 8.dp),
                    )
                }

                if (workingTracks.isEmpty()) {
                    item(key = "playlist_detail_empty") {
                        CollectionEmptyState(
                            title = strings.get("collection:playlistDetail.empty", "No surahs in this playlist"),
                            subtitle = "",
                            icon = {
                                BayaanIconImage(
                                    icon = BayaanIcon.Playlist,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                } else {
                    itemsIndexed(workingTracks, key = { _, item -> item.id }) { index, track ->
                        val isDragging = drag.draggingKey == track.id
                        PinLazyItemWhile(isDragging)
                        val playable = !track.isMissingReciter
                        val reciterName = playlistRowReciterName(
                            track,
                            nameless = strings.get("common:terms.reciter", "Reciter"),
                            unknown = strings.get("collection:searchModal.unknownReciter", "Unknown Reciter"),
                        )
                        val ref = track.toTrackRef()
                        val downloadProgress = if (track.isCatalogRecitation) {
                            downloadProgressFor(state.activeDownloads, track.reciterId, track.surahNumber, track.rewayatId)
                        } else {
                            null
                        }
                        val trackActions = buildList {
                            add(
                                CollectionOptionAction(
                                    label = strings.get("sheets:options.playNow", "Play Now"),
                                    icon = BayaanIcon.Play,
                                    enabled = playable,
                                    onClick = { onPlayTracks(workingTracks, index) },
                                ),
                            )
                            addAll(
                                collectionTrackActions(
                                    strings = strings,
                                    ref = ref,
                                    menu = menu,
                                    isLoved = isLovedCollectionTrack(state.lovedTracks, ref),
                                    download = when {
                                        !track.isCatalogRecitation -> CollectionDownloadEntry.None
                                        downloadProgress != null -> CollectionDownloadEntry.Running(downloadProgress)
                                        track.isDownloaded -> CollectionDownloadEntry.Done
                                        else -> CollectionDownloadEntry.Available { onDownloadTrack(track) }
                                    },
                                    onQueue = { onQueueTrack(track) },
                                    onGoToReciter = if (track.isCatalogRecitation) {
                                        { onOpenReciter(track.reciterId) }
                                    } else {
                                        null
                                    },
                                    playable = playable,
                                    canShare = canShareRecitation(state.catalogReciters, ref),
                                ),
                            )
                            if (index > 0) {
                                add(
                                    CollectionOptionAction(
                                        label = strings.get("player:queue.moveUp", "Move up"),
                                        vectorIcon = Icons.Filled.ArrowUpward,
                                        onClick = {
                                            val updated = workingTracks.toMutableList()
                                            val moved = updated.removeAt(index)
                                            updated.add(index - 1, moved)
                                            val orderedIds = updated.map { it.id }
                                            workingTracks = updated
                                            pendingReorderIds = orderedIds
                                            onReorderTracks(orderedIds)
                                        },
                                    ),
                                )
                            }
                            if (index < workingTracks.lastIndex) {
                                add(
                                    CollectionOptionAction(
                                        label = strings.get("player:queue.moveDown", "Move down"),
                                        vectorIcon = Icons.Filled.ArrowDownward,
                                        onClick = {
                                            val updated = workingTracks.toMutableList()
                                            val moved = updated.removeAt(index)
                                            updated.add(index + 1, moved)
                                            val orderedIds = updated.map { it.id }
                                            workingTracks = updated
                                            pendingReorderIds = orderedIds
                                            onReorderTracks(orderedIds)
                                        },
                                    ),
                                )
                            }
                            add(
                                CollectionOptionAction(
                                    label = strings.get("sheets:options.removeFromPlaylist", "Remove from Playlist"),
                                    icon = BayaanIcon.Trash,
                                    destructive = true,
                                    onClick = { onRemoveTrack(track.id) },
                                ),
                            )
                        }

                        Box(
                            modifier = Modifier
                                .fillMaxWidth()
                                .onSizeChanged { drag.measured(track.id, it.height) }
                                .zIndex(if (isDragging) 2f else 0f)
                                .padding(horizontal = rowTabletInset)
                                .graphicsLayer {
                                    shape = rowShape
                                    translationY = if (isDragging) drag.offsetY else 0f
                                    shadowElevation = if (isDragging) 10f else 0f
                                }
                                .background(if (isDragging) colors.card else Color.Transparent, rowShape),
                        ) {
                            val isCurrent = nowPlaying.isCurrent(
                                ref.uploadId, track.reciterId, track.surahNumber, track.rewayatId,
                            )
                            CollectionTrackRow(
                                // 0 draws no glyph: an upload without a surah must not show another one.
                                surahNumber = if (track.isUpload) track.uploadSurahNumber ?: 0 else track.surahNumber,
                                title = if (track.isUpload) track.uploadTitle ?: track.surahName else track.surahName,
                                reciterName = reciterName,
                                artworkUrl = track.reciterImageUrl,
                                rewayahLabel = rewayahStyleLabel(strings, track.rewayahDisplayName, track.styleKey),
                                isDownloaded = track.isDownloaded,
                                optionsTitle = if (track.isUpload) track.uploadTitle ?: track.surahName else track.surahName,
                                optionsSubtitle = reciterName,
                                optionsActions = trackActions,
                                onClick = { if (playable) onPlayTracks(workingTracks, index) },
                                surahGlyphFont = surahGlyphFont,
                                showSurahNumberPrefix = !track.isUpload || track.uploadIsSurah,
                                reciterLookupName = track.reciterLookupName,
                                tabletInset = 0.dp,
                                isCurrent = isCurrent,
                                isPlaying = isCurrent && nowPlaying.isPlaying,
                                nowPlayingPalette = nowPlaying.palette,
                                downloadProgress = downloadProgress,
                                leadingSlot = {
                                    Box(
                                        modifier = Modifier
                                            .size(32.dp)
                                            .clip(RoundedCornerShape(8.dp))
                                            .testTag("playlist_drag_handle_${track.id}")
                                            .pointerInput(track.id) {
                                                try {
                                                    detectVerticalDragGestures(
                                                        onDragStart = {
                                                            drag.start(track.id)
                                                            haptics.performHapticFeedback(HapticFeedbackType.LongPress)
                                                        },
                                                        onVerticalDrag = { change, dragAmount ->
                                                            change.consume()
                                                            drag.drag(latestWorking.value, dragAmount)?.let(::onRowsMoved)
                                                        },
                                                        onDragEnd = { dropDraggedRow() },
                                                        onDragCancel = {
                                                            drag.stop()
                                                            pendingReorderIds = null
                                                            latestWorking.value = latestTracks
                                                        },
                                                    )
                                                } finally {
                                                    // Cancelled mid-drag: neither callback ran.
                                                    if (drag.draggingKey == track.id) dropDraggedRow()
                                                }
                                            },
                                        contentAlignment = Alignment.Center,
                                    ) {
                                        BayaanIconImage(
                                            icon = BayaanIcon.Menu,
                                            contentDescription = null,
                                            tint = if (isDragging) accent else colors.textTertiary,
                                            modifier = Modifier.size(18.dp),
                                        )
                                    }
                                },
                            )
                        }
                    }
                }
            }
        }

        CollectionTopBar(
            title = playlist.name,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = workingTracks.isNotEmpty(),
            modifier = Modifier
                .align(Alignment.TopCenter)
                .onSizeChanged { topBarHeightPx = it.height },
        )
    }

    if (showEditSheet) {
        CreateEditPlaylistSheet(
            editingPlaylist = playlist,
            initialColorHex = playlist.colorHex,
            onDismiss = { showEditSheet = false },
            onSave = { name, colorHex ->
                onUpdatePlaylist(name, colorHex)
                showEditSheet = false
            },
        )
    }

    if (showAddTrackSheet) {
        AddTrackToPlaylistSheet(
            surahs = state.surahs,
            reciters = state.catalogReciters,
            onRankReciters = onRankReciters,
            onRankSurahs = onRankSurahs,
            onDismiss = { showAddTrackSheet = false },
            onSelect = { surahNum, reciterId, rewayatId ->
                onAddTrack(surahNum, reciterId, rewayatId)
                showAddTrackSheet = false
            },
        )
    }

    if (showDeleteDialog) {
        CollectionDestructiveDialog(
            title = strings.get("sheets:playlistContext.deleteTitle", "Delete Playlist"),
            message = strings.format(
                key = "sheets:playlistContext.deleteMessage",
                params = mapOf("name" to playlist.name),
                fallback = "Are you sure you want to delete \"${playlist.name}\"?",
            ),
            confirmLabel = strings.get("common:actions.delete", "Delete"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { showDeleteDialog = false },
            onConfirm = {
                isDeleting = true
                onDeletePlaylist()
            },
        )
    }
}

/** A reciter who left the catalogue keeps the name while the app knows it; [nameless] is what stands for one it does not. */
internal fun playlistRowReciterName(track: ResolvedPlaylistTrack, nameless: String, unknown: String): String =
    if (track.isMissingReciter && track.reciterDisplayName == nameless) unknown else track.reciterDisplayName
