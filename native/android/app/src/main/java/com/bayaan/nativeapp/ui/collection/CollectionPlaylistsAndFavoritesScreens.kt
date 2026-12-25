package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectVerticalDragGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDownward
import androidx.compose.material.icons.filled.ArrowUpward
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.models.SurahMeta as FfiSurahMeta
import com.bayaan.nativeapp.core.streamForSurah
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.mushaf.rememberSurahNamesGlyphFontFamily
import com.bayaan.nativeapp.ui.theme.Bayaan

// ── 1. Playlists List & Create/Edit Sheet ────────────────────────────────────

/**
 * User Playlists list screen matching `develop-ref/app/(tabs)/(c.collection)/playlists.tsx`.
 */
@Composable
fun PlaylistsScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onOpenPlaylist: (String) -> Unit,
    onCreatePlaylist: (name: String, colorHex: String) -> Unit,
    onUpdatePlaylist: (playlistId: String, name: String, colorHex: String) -> Unit,
    onDeletePlaylist: (playlistId: String) -> Unit,
    onDownloadPlaylist: (playlistId: String) -> Unit,
    pickNextColor: () -> String,
    modifier: Modifier = Modifier,
    /** Bulk downloads under way, by playlist id. */
    runningDownloads: Map<String, DownloadBatchOutcome.Pending> = emptyMap(),
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current

    var showCreateSheet by remember { mutableStateOf(false) }
    var editingPlaylist by remember { mutableStateOf<ResolvedPlaylist?>(null) }
    var deletingPlaylist by remember { mutableStateOf<ResolvedPlaylist?>(null) }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(state.playlists.isEmpty()) {
        derivedStateOf {
            if (state.playlists.isEmpty()) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val title = strings.get("common:terms.playlists", "Playlists")
    val subtitle = strings.plural(
        key = "collection:playlistsScreen.count",
        count = state.playlists.size.toLong(),
        params = mapOf("count" to strings.formatNumber(state.playlists.size)),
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
                item(key = "playlists_hero") {
                    CollectionHeroHeader(
                        title = title,
                        subtitle = subtitle,
                        bottomPadding = 38.dp,
                        icon = {
                            BayaanIconImage(
                                icon = BayaanIcon.Playlist,
                                contentDescription = null,
                                tint = colors.text,
                                modifier = Modifier.size(30.dp),
                            )
                        },
                    )
                }

                item(key = "playlists_create_bar") {
                    CollectionActionBar(
                        label = strings.get("collection:playlistsScreen.createNew", "Create New Playlist"),
                        onClick = { showCreateSheet = true },
                        modifier = Modifier.padding(vertical = 8.dp),
                    )
                }

                if (state.playlists.isEmpty()) {
                    item(key = "playlists_empty") {
                        CollectionEmptyState(
                            title = strings.get("collection:playlistsScreen.emptyTitle", "No playlists yet"),
                            subtitle = strings.get(
                                "collection:playlistsScreen.emptySubtitle",
                                "Create playlists to see them here",
                            ),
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
                    items(state.playlists, key = { it.id }) { playlist ->
                        PlaylistListRow(
                            playlist = playlist,
                            onClick = { onOpenPlaylist(playlist.id) },
                            onEdit = { editingPlaylist = playlist },
                            onDownload = { onDownloadPlaylist(playlist.id) },
                            onDelete = { deletingPlaylist = playlist },
                            runningDownload = runningDownloads[playlist.id],
                        )
                    }
                }
            }
        }

        CollectionTopBar(
            title = title,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = state.playlists.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    if (showCreateSheet) {
        val initialColor = remember(state.playlists.size) { pickNextColor() }
        CreateEditPlaylistSheet(
            editingPlaylist = null,
            initialColorHex = initialColor,
            onDismiss = { showCreateSheet = false },
            onSave = { name, colorHex ->
                onCreatePlaylist(name, colorHex)
                showCreateSheet = false
            },
        )
    }

    val editing = editingPlaylist
    if (editing != null) {
        CreateEditPlaylistSheet(
            editingPlaylist = editing,
            initialColorHex = editing.colorHex,
            onDismiss = { editingPlaylist = null },
            onSave = { name, colorHex ->
                onUpdatePlaylist(editing.id, name, colorHex)
                editingPlaylist = null
            },
        )
    }

    val deleting = deletingPlaylist
    if (deleting != null) {
        CollectionDestructiveDialog(
            title = strings.get("sheets:playlistContext.deleteTitle", "Delete Playlist"),
            message = strings.format(
                key = "sheets:playlistContext.deleteMessage",
                params = mapOf("name" to deleting.name),
                fallback = "Are you sure you want to delete \"${deleting.name}\"?",
            ),
            confirmLabel = strings.get("common:actions.delete", "Delete"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { deletingPlaylist = null },
            onConfirm = { onDeletePlaylist(deleting.id) },
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PlaylistListRow(
    playlist: ResolvedPlaylist,
    onClick: () -> Unit,
    onEdit: () -> Unit,
    onDownload: () -> Unit,
    onDelete: () -> Unit,
    runningDownload: DownloadBatchOutcome.Pending?,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    val accent = parseHexColor(playlist.colorHex, CollectionCategoryId.PLAYLISTS.tintColor)
    var showLongPressSheet by remember { mutableStateOf(false) }

    val surahsCount = strings.plural(
        key = "common:counts.surahs",
        count = playlist.itemCount.toLong(),
        params = mapOf("count" to strings.formatNumber(playlist.itemCount)),
    )
    val subtitle = strings.format(
        key = "collection:playlistItem.subtitle",
        params = mapOf("surahs" to surahsCount),
        fallback = surahsCount,
    )

    val actions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:playlistContext.edit", "Edit Playlist"),
            vectorIcon = Icons.Filled.Edit,
            onClick = onEdit,
        ),
        CollectionOptionAction(
            label = runningDownload?.let { batchMenuLabel(strings, it) }
                ?: strings.get("sheets:playlistContext.download", "Download Playlist"),
            icon = BayaanIcon.Download,
            enabled = runningDownload == null && playlist.itemCount > 0,
            onClick = onDownload,
        ),
        CollectionOptionAction(
            label = strings.get("sheets:playlistContext.delete", "Delete Playlist"),
            icon = BayaanIcon.Trash,
            destructive = true,
            onClick = onDelete,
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
        val iconShape = RoundedCornerShape(10.dp)
        Box(
            modifier = Modifier
                .size(50.dp)
                .clip(iconShape)
                .background(accent.copy(alpha = 0.15f), iconShape)
                .border(1.dp, accent.copy(alpha = 0.30f), iconShape),
            contentAlignment = Alignment.Center,
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Playlist,
                contentDescription = null,
                tint = accent,
                modifier = Modifier.size(24.dp),
            )
        }

        Spacer(Modifier.width(12.dp))

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = playlist.name,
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
            title = playlist.name,
            subtitle = surahsCount,
            actions = actions,
            iconTint = colors.text,
            iconSize = 18.dp,
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = playlist.name,
            subtitle = surahsCount,
            actions = actions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}

/**
 * Exact `CreatePlaylistSheet.tsx` parity: gradient preview box, 50-char validated name field,
 * and all 12 canonical color chips (`CANONICAL_PLAYLIST_COLORS`).
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun CreateEditPlaylistSheet(
    editingPlaylist: ResolvedPlaylist?,
    initialColorHex: String,
    onDismiss: () -> Unit,
    onSave: (name: String, colorHex: String) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    var name by rememberSaveable(editingPlaylist?.id) { mutableStateOf(editingPlaylist?.name.orEmpty()) }
    var selectedColorHex by rememberSaveable(editingPlaylist?.id) { mutableStateOf(initialColorHex) }
    val selectedColor = parseHexColor(selectedColorHex, CollectionCategoryId.PLAYLISTS.tintColor)

    val title = if (editingPlaylist != null) {
        strings.get("sheets:createPlaylist.editTitle", "Edit Playlist")
    } else {
        strings.get("sheets:createPlaylist.title", "New Playlist")
    }

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = title,
    ) {
        // Live gradient preview card
        Column(
            modifier = Modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Box(
                modifier = Modifier
                    .size(80.dp)
                    .clip(RoundedCornerShape(18.dp))
                    .background(
                        Brush.linearGradient(
                            colors = listOf(
                                selectedColor.copy(alpha = 0.28f),
                                selectedColor.copy(alpha = 0.12f),
                            ),
                        ),
                    )
                    .border(1.dp, selectedColor.copy(alpha = 0.25f), RoundedCornerShape(18.dp)),
                contentAlignment = Alignment.Center,
            ) {
                BayaanIconImage(
                    icon = BayaanIcon.Playlist,
                    contentDescription = null,
                    tint = selectedColor,
                    modifier = Modifier.size(34.dp),
                )
            }
            Spacer(Modifier.height(10.dp))
            Text(
                text = name.trim().ifBlank {
                    strings.get("sheets:createPlaylist.previewName", "Your Playlist")
                },
                style = Bayaan.type.style(15f, FontWeight.SemiBold),
                color = if (name.isBlank()) colors.textSecondary else colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                textAlign = TextAlign.Center,
            )
        }

        Spacer(Modifier.height(16.dp))

        OutlinedTextField(
            value = name,
            onValueChange = { if (it.length <= 50) name = it },
            singleLine = true,
            label = {
                Text(strings.get("sheets:createPlaylist.nameLabel", "Playlist Name"))
            },
            placeholder = {
                Text(strings.get("sheets:createPlaylist.namePlaceholder", "e.g., Morning Recitations"))
            },
            supportingText = {
                Text(
                    text = "${strings.formatNumber(name.length)}/${strings.formatNumber(50)}",
                    style = Bayaan.type.style(11f, FontWeight.Normal),
                    color = colors.textTertiary,
                )
            },
            shape = RoundedCornerShape(12.dp),
            colors = OutlinedTextFieldDefaults.colors(
                focusedBorderColor = selectedColor,
                unfocusedBorderColor = colors.text(0.14f),
                cursorColor = selectedColor,
            ),
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(Modifier.height(12.dp))

        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.CenterHorizontally),
            verticalArrangement = Arrangement.spacedBy(10.dp),
            maxItemsInEachRow = 6,
        ) {
            CANONICAL_PLAYLIST_COLORS.forEach { hex ->
                val isSelected = selectedColorHex.equals(hex, ignoreCase = true)
                val chipColor = parseHexColor(hex)
                Box(
                    modifier = Modifier
                        .size(36.dp)
                        .clip(CircleShape)
                        .background(chipColor, CircleShape)
                        .border(
                            width = if (isSelected) 2.5.dp else 0.dp,
                            color = if (isSelected) colors.text else Color.Transparent,
                            shape = CircleShape,
                        )
                        .clickable(role = Role.Button) { selectedColorHex = hex },
                    contentAlignment = Alignment.Center,
                ) {
                    if (isSelected) {
                        BayaanIconImage(
                            icon = BayaanIcon.Check,
                            contentDescription = null,
                            tint = Color.White,
                            modifier = Modifier.size(16.dp),
                        )
                    }
                }
            }
        }

        Spacer(Modifier.height(20.dp))

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            TextButton(onClick = onDismiss) {
                Text(
                    text = strings.get("common:actions.cancel", "Cancel"),
                    style = Bayaan.type.style(14f, FontWeight.Medium),
                    color = colors.textSecondary,
                )
            }
            Button(
                enabled = name.trim().isNotEmpty(),
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = selectedColor,
                    contentColor = Color.White,
                    disabledContainerColor = colors.text(0.16f),
                    disabledContentColor = colors.textSecondary,
                ),
                onClick = { onSave(name.trim(), selectedColorHex) },
            ) {
                Text(
                    text = if (editingPlaylist != null) {
                        strings.get("common:actions.save", "Save")
                    } else {
                        strings.get("common:actions.create", "Create")
                    },
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                )
            }
        }
    }
}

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

    val headerTitleAlpha by remember(workingTracks.isEmpty(), playlist == null) {
        derivedStateOf {
            if (playlist == null || workingTracks.isEmpty()) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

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
                        accentColor = accent,
                        icon = {
                            BayaanIconImage(
                                icon = BayaanIcon.Playlist,
                                contentDescription = null,
                                tint = accent,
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
                        val reciterName = if (playable) {
                            track.reciterDisplayName
                        } else {
                            strings.get("collection:searchModal.unknownReciter", "Unknown Reciter")
                        }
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

/** The surahs some recitation of [reciter] has: any other could be saved but never played. */
internal fun surahsRecordedBy(surahs: List<FfiSurahMeta>, reciter: FfiCatalogReciter?): List<FfiSurahMeta> =
    if (reciter == null) surahs else surahs.filter { reciter.streamForSurah(it.id.toInt()) != null }

@Composable
private fun AddTrackToPlaylistSheet(
    surahs: List<FfiSurahMeta>,
    reciters: List<FfiCatalogReciter>,
    onRankReciters: (suspend (query: String, candidates: List<FfiCatalogReciter>) -> List<FfiCatalogReciter>)?,
    onRankSurahs: (suspend (query: String, candidates: List<FfiSurahMeta>) -> List<FfiSurahMeta>)?,
    onDismiss: () -> Unit,
    onSelect: (surahNumber: Int, reciterId: String, rewayatId: String?) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isArabic = strings.isRtl
    var selectedReciter by remember(reciters) { mutableStateOf(reciters.firstOrNull()) }
    var reciterQuery by remember { mutableStateOf("") }
    var filteredReciters by remember(reciters) { mutableStateOf(reciters) }
    var searchQuery by remember { mutableStateOf("") }

    LaunchedEffect(reciterQuery, reciters) {
        filteredReciters = if (reciterQuery.isBlank()) {
            reciters
        } else if (onRankReciters != null) {
            onRankReciters(reciterQuery, reciters)
        } else {
            val q = reciterQuery.trim().lowercase()
            reciters.filter { r ->
                r.name.lowercase().contains(q) || (r.nameArabic?.contains(q) == true)
            }
        }
    }

    val recordedSurahs = remember(surahs, selectedReciter) { surahsRecordedBy(surahs, selectedReciter) }
    var filteredSurahs by remember(recordedSurahs) { mutableStateOf(recordedSurahs) }
    val surahListState = rememberLazyListState()
    LaunchedEffect(searchQuery, recordedSurahs) {
        filteredSurahs = when {
            searchQuery.isBlank() -> recordedSurahs
            onRankSurahs != null -> onRankSurahs(searchQuery, recordedSurahs)
            else -> filterNoteSurahs(recordedSurahs, searchQuery)
        }
        // Ranked results start at the best match, not at the surah that was on top before.
        if (searchQuery.isNotBlank()) surahListState.requestScrollToItem(0)
    }

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = "${strings.get("common:actions.add", "Add")} ${strings.get("common:terms.surah", "Surah")}",
        subtitle = selectedReciter?.let { r ->
            if (isArabic) r.nameArabic?.ifBlank { r.name } ?: r.name else r.name
        },
    ) {
        if (reciters.isNotEmpty()) {
            OutlinedTextField(
                value = reciterQuery,
                onValueChange = { reciterQuery = it },
                singleLine = true,
                placeholder = {
                    Text(strings.get("sheets:reciterPicker.searchPlaceholder", "Search reciters..."))
                },
                shape = RoundedCornerShape(12.dp),
                modifier = Modifier.fillMaxWidth(),
            )
            Spacer(Modifier.height(8.dp))
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 132.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                items(filteredReciters, key = { it.id }) { reciter ->
                    val isPicked = selectedReciter?.id == reciter.id
                    val displayName = if (isArabic) {
                        reciter.nameArabic?.ifBlank { reciter.name } ?: reciter.name
                    } else {
                        reciter.name
                    }
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .background(if (isPicked) colors.text(0.08f) else Color.Transparent)
                            .clickable(role = Role.Button) { selectedReciter = reciter }
                            .padding(horizontal = 10.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                    ) {
                        CollectionReciterImage(
                            imageUrl = reciter.imageUrl,
                            contentDescription = displayName,
                            size = 32.dp,
                            cornerRadius = 16.dp,
                            iconSize = 14.dp,
                            reciterLookupName = reciter.name,
                        )
                        Text(
                            text = displayName,
                            style = Bayaan.type.style(13f, FontWeight.SemiBold),
                            color = colors.text,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.weight(1f),
                        )
                        if (isPicked) {
                            BayaanIconImage(
                                icon = BayaanIcon.Check,
                                contentDescription = null,
                                tint = colors.text,
                                modifier = Modifier.size(16.dp),
                            )
                        }
                    }
                }
            }
            Spacer(Modifier.height(10.dp))
        }

        OutlinedTextField(
            value = searchQuery,
            onValueChange = { searchQuery = it },
            singleLine = true,
            placeholder = {
                Text(strings.get("sheets:organize.searchSurahs", "Search surahs..."))
            },
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(Modifier.height(10.dp))

        if (filteredSurahs.isEmpty() && searchQuery.isNotBlank()) {
            Text(
                text = strings.get("common:status.noResults", "No results found"),
                style = Bayaan.type.style(13.5f, FontWeight.Normal),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 28.dp),
            )
        }

        LazyColumn(
            state = surahListState,
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(max = 260.dp),
        ) {
            items(filteredSurahs, key = { it.id.toInt() }) { surah ->
                val surahNum = surah.id.toInt()
                val title = if (isArabic) surah.nameArabic.ifBlank { surah.name } else surah.name
                val reciter = selectedReciter
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(10.dp))
                        .clickable(enabled = reciter != null, role = Role.Button) {
                            if (reciter != null) {
                                onSelect(surahNum, reciter.id, reciter.streamForSurah(surahNum)?.id)
                            }
                        }
                        .padding(horizontal = 10.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(
                        text = strings.formatNumber(surahNum),
                        style = Bayaan.type.style(12.5f, FontWeight.SemiBold),
                        color = colors.textSecondary,
                        modifier = Modifier.width(28.dp),
                    )
                    Text(
                        text = title,
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = colors.text,
                        modifier = Modifier.weight(1f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    BayaanIconImage(
                        icon = BayaanIcon.Plus,
                        contentDescription = null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(16.dp),
                    )
                }
            }
        }
    }
}

// ── 3. Favorite Reciters Screen & Batch Picker Sheet ─────────────────────────

/**
 * Favorite Reciters screen matching `develop-ref/app/(tabs)/(c.collection)/favorite-reciters.tsx`.
 */
@Composable
fun FavoriteRecitersScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onOpenReciter: (String) -> Unit,
    onRemoveFavoriteReciter: (String) -> Unit,
    onToggleFavoriteReciter: (String) -> Unit,
    onRankReciters: suspend (query: String, candidates: List<FfiCatalogReciter>) -> List<FfiCatalogReciter>,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current

    var showSearch by rememberSaveable { mutableStateOf(false) }
    var searchQuery by rememberSaveable { mutableStateOf("") }
    var showPickerSheet by remember { mutableStateOf(false) }
    // Set by the toggle only: a restored search field keeps the list where it was.
    var focusSearch by remember { mutableStateOf(false) }

    val favoriteCatalogReciters = remember(state.favoriteReciters, state.catalogReciters) {
        val byId = state.catalogReciters.associateBy { it.id }
        state.favoriteReciters.mapNotNull { byId[it.reciterId] }
    }
    var rankedFavoriteIds by remember(state.favoriteReciters) {
        mutableStateOf(state.favoriteReciters.map { it.reciterId })
    }

    LaunchedEffect(searchQuery, state.favoriteReciters, favoriteCatalogReciters) {
        rankedFavoriteIds = if (searchQuery.isBlank()) {
            state.favoriteReciters.map { it.reciterId }
        } else {
            val ranked = onRankReciters(searchQuery, favoriteCatalogReciters)
            val rankedIds = ranked.map { it.id }
            if (rankedIds.isNotEmpty()) {
                rankedIds
            } else {
                state.favoriteReciters
                    .filter { it.displayName.contains(searchQuery.trim(), ignoreCase = true) }
                    .map { it.reciterId }
            }
        }
    }

    val displayedReciters = remember(state.favoriteReciters, rankedFavoriteIds) {
        val byId = state.favoriteReciters.associateBy { it.reciterId }
        rankedFavoriteIds.mapNotNull { byId[it] }
    }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(state.favoriteReciters.isEmpty(), showSearch) {
        derivedStateOf {
            if (state.favoriteReciters.isEmpty() || showSearch) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val title = strings.get("collection:favoriteRecitersScreen.title", "Favorite Reciters")
    val subtitle = strings.plural(
        key = "common:counts.reciters",
        count = state.favoriteReciters.size.toLong(),
        params = mapOf("count" to strings.formatNumber(state.favoriteReciters.size)),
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
                if (showSearch) {
                    item(key = "fav_reciters_search") {
                        val focusRequester = remember { FocusRequester() }
                        LaunchedEffect(focusSearch) {
                            if (focusSearch) {
                                focusRequester.requestFocus()
                                focusSearch = false
                            }
                        }
                        OutlinedTextField(
                            value = searchQuery,
                            onValueChange = { searchQuery = it },
                            singleLine = true,
                            placeholder = {
                                Text(
                                    strings.get(
                                        "collection:favoriteRecitersScreen.searchPlaceholder",
                                        "Search favorite reciters",
                                    ),
                                )
                            },
                            shape = RoundedCornerShape(12.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .statusBarsPadding()
                                .padding(top = 56.dp, start = 16.dp, end = 16.dp, bottom = 8.dp)
                                .focusRequester(focusRequester),
                        )
                    }
                } else {
                    item(key = "fav_reciters_hero") {
                        CollectionHeroHeader(
                            title = title,
                            subtitle = subtitle,
                            icon = {
                                Icon(
                                    imageVector = CollectionProfileIconFilled,
                                    contentDescription = null,
                                    tint = colors.text,
                                    modifier = Modifier.size(30.dp),
                                )
                            },
                        )
                    }
                }

                item(key = "fav_reciters_add_bar") {
                    CollectionActionBar(
                        label = strings.get("collection:favoriteRecitersScreen.addReciters", "Add Reciters"),
                        onClick = { showPickerSheet = true },
                        modifier = Modifier.padding(vertical = 8.dp),
                    )
                }

                if (state.favoriteReciters.isEmpty()) {
                    item(key = "fav_reciters_empty") {
                        CollectionEmptyState(
                            title = strings.get(
                                "collection:favoriteRecitersScreen.emptyTitle",
                                "No favorite reciters yet",
                            ),
                            subtitle = strings.get(
                                "collection:favoriteRecitersScreen.emptySubtitle",
                                "Add reciters to see them here",
                            ),
                            icon = {
                                Icon(
                                    imageVector = CollectionProfileIconFilled,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                } else if (displayedReciters.isEmpty()) {
                    item(key = "fav_reciters_no_results") {
                        CollectionEmptyState(
                            title = strings.get("common:status.noResults", "No results found"),
                            subtitle = "",
                            icon = {
                                BayaanIconImage(
                                    icon = BayaanIcon.Search,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(40.dp),
                                )
                            },
                        )
                    }
                } else {
                    items(displayedReciters, key = { it.reciterId }) { reciter ->
                        FavoriteReciterRow(
                            reciter = reciter,
                            onClick = { onOpenReciter(reciter.reciterId) },
                            onRemove = { onRemoveFavoriteReciter(reciter.reciterId) },
                        )
                    }
                }
            }
        }

        CollectionTopBar(
            title = title,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = state.favoriteReciters.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
            trailing = if (state.favoriteReciters.isNotEmpty()) {
                {
                    Box(
                        modifier = Modifier
                            .size(36.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .clickable(role = Role.Button) {
                                showSearch = !showSearch
                                if (showSearch) {
                                    // The field is the first item: show it, wherever the list was.
                                    listState.requestScrollToItem(0)
                                    focusSearch = true
                                } else {
                                    searchQuery = ""
                                }
                            },
                        contentAlignment = Alignment.Center,
                    ) {
                        BayaanIconImage(
                            icon = if (showSearch) BayaanIcon.Close else BayaanIcon.Search,
                            contentDescription = strings.get("common:actions.search", "Search"),
                            tint = colors.text,
                            modifier = Modifier.size(18.dp),
                        )
                    }
                }
            } else {
                null
            },
        )
    }

    if (showPickerSheet) {
        FavoriteRecitersPickerSheet(
            catalogReciters = state.catalogReciters,
            selectedIds = state.favoriteReciterIds,
            onRankReciters = onRankReciters,
            onDismiss = { showPickerSheet = false },
            onToggle = onToggleFavoriteReciter,
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun FavoriteReciterRow(
    reciter: ResolvedFavoriteReciter,
    onClick: () -> Unit,
    onRemove: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val haptics = LocalHapticFeedback.current
    var showLongPressSheet by remember { mutableStateOf(false) }

    val rewayatSubtitle = reciter.primaryRewayahLabel.ifBlank {
        if (reciter.rewayatCount > 0) {
            strings.plural(
                key = "sheets:favoriteReciters.rewayatCount",
                count = reciter.rewayatCount.toLong(),
                params = mapOf("count" to strings.formatNumber(reciter.rewayatCount)),
            )
        } else {
            ""
        }
    }

    val actions = listOf(
        CollectionOptionAction(
            label = strings.get("sheets:options.goToReciter", "Go to Reciter"),
            vectorIcon = CollectionProfileIconFilled,
            onClick = onClick,
        ),
        CollectionOptionAction(
            label = strings.get(
                "collection:favoriteRecitersScreen.removeFromFavorites",
                "Remove from Favorites",
            ),
            icon = BayaanIcon.Trash,
            destructive = true,
            onClick = onRemove,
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
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        CollectionReciterImage(
            imageUrl = reciter.imageUrl,
            contentDescription = reciter.displayName,
            size = 50.dp,
            cornerRadius = 25.dp,
            iconSize = 20.dp,
            reciterLookupName = reciter.reciterLookupName,
        )

        Spacer(Modifier.width(12.dp))

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Text(
                text = reciter.displayName,
                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                color = colors.text,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (rewayatSubtitle.isNotBlank()) {
                Text(
                    text = rewayatSubtitle,
                    style = Bayaan.type.style(12f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        Spacer(Modifier.width(8.dp))

        CollectionOptionsTrigger(
            title = reciter.displayName,
            subtitle = rewayatSubtitle.takeIf { it.isNotBlank() },
            actions = actions,
            iconTint = colors.textSecondary,
            iconSize = 18.dp,
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = reciter.displayName,
            subtitle = rewayatSubtitle.takeIf { it.isNotBlank() },
            actions = actions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}

/**
 * Multi-select Favorite Reciters picker (`FavoriteRecitersSheet.tsx`): every tap is saved at once, so
 * closing the sheet in any way keeps the choice.
 */
@Composable
fun FavoriteRecitersPickerSheet(
    catalogReciters: List<FfiCatalogReciter>,
    selectedIds: Set<String>,
    onRankReciters: suspend (query: String, candidates: List<FfiCatalogReciter>) -> List<FfiCatalogReciter>,
    onDismiss: () -> Unit,
    onToggle: (String) -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val isArabic = strings.isRtl

    var query by remember { mutableStateOf("") }
    // What the taps asked for, shown until [selectedIds] says the same.
    val tapped = remember { mutableStateMapOf<String, Boolean>() }
    LaunchedEffect(selectedIds) {
        tapped.entries.filter { (id, checked) -> (id in selectedIds) == checked }
            .map { it.key }
            .forEach(tapped::remove)
    }
    fun isChecked(id: String) = tapped[id] ?: (id in selectedIds)
    val selectedCount = selectedIds.count { isChecked(it) } +
        tapped.count { (id, checked) -> checked && id !in selectedIds }
    var filtered by remember(catalogReciters) { mutableStateOf(catalogReciters) }

    LaunchedEffect(query, catalogReciters) {
        filtered = if (query.isBlank()) {
            catalogReciters
        } else {
            onRankReciters(query, catalogReciters)
        }
    }

    val selectedSubtitle = strings.plural(
        key = "sheets:favoriteReciters.selected",
        count = selectedCount.toLong(),
        params = mapOf("count" to strings.formatNumber(selectedCount)),
    )

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:favoriteReciters.title", "Favorite Reciters"),
        subtitle = selectedSubtitle,
    ) {
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            placeholder = {
                Text(strings.get("sheets:reciterPicker.searchPlaceholder", "Search reciters..."))
            },
            shape = RoundedCornerShape(12.dp),
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(Modifier.height(10.dp))

        if (filtered.isEmpty()) {
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 28.dp),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = strings.get("sheets:reciterPicker.empty", "No reciters found"),
                    style = Bayaan.type.style(13.5f, FontWeight.Normal),
                    color = colors.textSecondary,
                )
            }
        } else {
            // The list takes what is left, so Done stays on screen above the keyboard.
            LazyColumn(
                modifier = Modifier
                    .weight(1f, fill = false)
                    .fillMaxWidth()
                    .heightIn(max = 360.dp),
            ) {
                items(filtered, key = { it.id }) { reciter ->
                    val isSelected = isChecked(reciter.id)
                    val name = if (isArabic) {
                        reciter.nameArabic?.ifBlank { reciter.name } ?: reciter.name
                    } else {
                        reciter.name
                    }
                    val rewayatLabel = strings.plural(
                        key = "sheets:favoriteReciters.rewayatCount",
                        count = reciter.rewayat.size.toLong(),
                        params = mapOf("count" to strings.formatNumber(reciter.rewayat.size)),
                    )
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(10.dp))
                            .toggleable(value = isSelected, role = Role.Checkbox) { checked ->
                                tapped[reciter.id] = checked
                                onToggle(reciter.id)
                            }
                            .padding(horizontal = 8.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        CollectionReciterImage(
                            imageUrl = reciter.imageUrl,
                            contentDescription = name,
                            size = 42.dp,
                            cornerRadius = 21.dp,
                            iconSize = 18.dp,
                            reciterLookupName = reciter.name,
                        )
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = name,
                                style = Bayaan.type.style(14f, FontWeight.SemiBold),
                                color = colors.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = rewayatLabel,
                                style = Bayaan.type.style(11.5f, FontWeight.Normal),
                                color = colors.textSecondary,
                                maxLines = 1,
                            )
                        }
                        Box(
                            modifier = Modifier
                                .size(24.dp)
                                .clip(CircleShape)
                                .background(if (isSelected) colors.text else Color.Transparent)
                                .border(
                                    width = 1.5.dp,
                                    color = if (isSelected) colors.text else colors.textTertiary,
                                    shape = CircleShape,
                                ),
                            contentAlignment = Alignment.Center,
                        ) {
                            if (isSelected) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Check,
                                    contentDescription = null,
                                    tint = colors.background,
                                    modifier = Modifier.size(14.dp),
                                )
                            }
                        }
                    }
                }
            }
        }

        Spacer(Modifier.height(14.dp))

        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.End,
        ) {
            Button(
                shape = RoundedCornerShape(12.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.text,
                    contentColor = colors.background,
                ),
                onClick = onDismiss,
            ) {
                Text(
                    text = strings.get("common:actions.done", "Done"),
                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                )
            }
        }
    }
}

// ── 4. Loved Surahs Screen ───────────────────────────────────────────────────

/**
 * Loved Surahs screen matching `develop-ref/app/(tabs)/(c.collection)/loved.tsx`,
 * preserving strict catalog vs upload isolation via Rust `listFavoriteSurahs()` & `toggleLovedRecitation()`.
 */
@Composable
fun LovedSurahsScreen(
    state: CollectionUiState,
    showBack: Boolean,
    onBack: () -> Unit,
    onPlayLovedAt: (tracks: List<ResolvedLovedTrack>, startIndex: Int) -> Unit,
    onShuffleLoved: (tracks: List<ResolvedLovedTrack>) -> Unit,
    onQueueTrack: (ResolvedLovedTrack) -> Unit,
    onDownloadTrack: (ResolvedLovedTrack) -> Unit,
    onDownloadAllLoved: (List<ResolvedLovedTrack>) -> Unit,
    onRemoveFromLoved: (ResolvedLovedTrack) -> Unit,
    onUnloveAll: () -> Unit,
    onOpenReciter: (String) -> Unit,
    modifier: Modifier = Modifier,
    /** Play All skips rows that cannot be played; a tap on such a row does nothing. */
    onPlayAllLoved: (tracks: List<ResolvedLovedTrack>) -> Unit = { onPlayLovedAt(it, 0) },
    nowPlaying: CollectionNowPlaying = CollectionNowPlaying(),
    menu: CollectionTrackMenuCallbacks = CollectionTrackMenuCallbacks(),
    runningDownload: DownloadBatchOutcome.Pending? = null,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val surahGlyphFont = rememberSurahNamesGlyphFontFamily()
    // A surah of a reciter who left the catalogue cannot be shown or played (`loved.tsx`).
    val tracks = remember(state.lovedTracks) {
        state.lovedTracks.filter { it.isUpload || it.reciterLookupName != null }
    }

    var showUnloveAllDialog by remember { mutableStateOf(false) }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(tracks.isEmpty()) {
        derivedStateOf {
            if (tracks.isEmpty()) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val title = strings.get("collection:collectionScreen.loved", "Loved")
    val subtitle = strings.plural(
        key = "common:counts.surahs",
        count = tracks.size.toLong(),
        params = mapOf("count" to strings.formatNumber(tracks.size)),
    )

    val downloadableLoved = remember(tracks) {
        tracks.filter { it.isCatalogRecitation && !it.isDownloaded }
    }
    val allDownloaded = tracks.isNotEmpty() && downloadableLoved.isEmpty()

    val headerActions = listOf(
        CollectionOptionAction(
            label = when {
                runningDownload != null -> batchMenuLabel(strings, runningDownload)
                allDownloaded -> strings.get("collection:lovedScreen.allDownloaded", "All Downloaded")
                else -> strings.get("collection:lovedScreen.downloadAll", "Download All")
            },
            icon = if (allDownloaded) BayaanIcon.Check else BayaanIcon.Download,
            enabled = runningDownload == null && !allDownloaded && downloadableLoved.isNotEmpty(),
            onClick = { onDownloadAllLoved(downloadableLoved) },
        ),
        CollectionOptionAction(
            label = strings.get("collection:lovedScreen.unloveAll", "Unlove All Surahs"),
            icon = BayaanIcon.Trash,
            destructive = true,
            enabled = state.lovedTracks.isNotEmpty(),
            onClick = { showUnloveAllDialog = true },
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
                item(key = "loved_hero") {
                    CollectionHeroHeader(
                        title = title,
                        subtitle = subtitle,
                        icon = {
                            BayaanIconImage(
                                icon = BayaanIcon.Heart,
                                contentDescription = null,
                                tint = colors.text,
                                filled = true,
                                modifier = Modifier.size(30.dp),
                            )
                        },
                        showPlaybackActions = tracks.isNotEmpty(),
                        playbackEnabled = tracks.isNotEmpty(),
                        onPlayAll = { onPlayAllLoved(tracks) },
                        onShuffle = { onShuffleLoved(tracks) },
                        optionsTitle = title,
                        optionsSubtitle = subtitle,
                        optionsActions = headerActions,
                    )
                }

                if (tracks.isEmpty()) {
                    item(key = "loved_empty") {
                        CollectionEmptyState(
                            title = strings.get("collection:collectionScreen.empty.loved", "No loved surahs yet"),
                            subtitle = strings.get(
                                "collection:lovedScreen.emptySubtitle",
                                "Love surahs to see them here",
                            ),
                            icon = {
                                BayaanIconImage(
                                    icon = BayaanIcon.Heart,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(48.dp),
                                )
                            },
                        )
                    }
                } else {
                    itemsIndexed(tracks, key = { _, t -> t.id }) { index, track ->
                        val rowTitle = if (track.isUpload) track.uploadTitle ?: track.surahName else track.surahName
                        val ref = track.toTrackRef()
                        val downloadProgress = if (track.isCatalogRecitation) {
                            downloadProgressFor(state.activeDownloads, track.reciterId, track.surahNumber, track.rewayatId)
                        } else {
                            null
                        }
                        val actions = buildList {
                            add(
                                CollectionOptionAction(
                                    label = strings.get("sheets:options.playNow", "Play Now"),
                                    icon = BayaanIcon.Play,
                                    onClick = { onPlayLovedAt(tracks, index) },
                                ),
                            )
                            addAll(
                                collectionTrackActions(
                                    strings = strings,
                                    ref = ref,
                                    // Every row here is loved: its love row removes it.
                                    menu = menu.copy(onToggleLove = { onRemoveFromLoved(track) }),
                                    isLoved = true,
                                    download = when {
                                        !track.isCatalogRecitation -> CollectionDownloadEntry.None
                                        downloadProgress != null -> CollectionDownloadEntry.Running(downloadProgress)
                                        track.isDownloaded -> CollectionDownloadEntry.Done
                                        else -> CollectionDownloadEntry.Available { onDownloadTrack(track) }
                                    },
                                    onQueue = { onQueueTrack(track) },
                                    onGoToReciter = if (track.isCatalogRecitation) {
                                        { onOpenReciter(track.reciterId.orEmpty()) }
                                    } else {
                                        null
                                    },
                                    canShare = canShareRecitation(state.catalogReciters, ref),
                                ),
                            )
                        }
                        val isCurrent = nowPlaying.isCurrent(
                            ref.uploadId, track.reciterId, track.surahNumber, track.rewayatId,
                        )

                        CollectionTrackRow(
                            surahNumber = if (track.isUpload) track.uploadSurahNumber ?: 0 else track.surahNumber,
                            title = rowTitle,
                            reciterName = track.reciterDisplayName,
                            artworkUrl = track.reciterImageUrl,
                            rewayahLabel = rewayahStyleLabel(strings, track.rewayahDisplayName, track.styleKey),
                            isDownloaded = track.isDownloaded,
                            optionsTitle = rowTitle,
                            optionsSubtitle = track.reciterDisplayName,
                            optionsActions = actions,
                            onClick = { onPlayLovedAt(tracks, index) },
                            surahGlyphFont = surahGlyphFont,
                            showSurahNumberPrefix = !track.isUpload || track.uploadIsSurah,
                            reciterLookupName = track.reciterLookupName,
                            isCurrent = isCurrent,
                            isPlaying = isCurrent && nowPlaying.isPlaying,
                            nowPlayingPalette = nowPlaying.palette,
                            downloadProgress = downloadProgress,
                        )
                    }
                }
            }
        }

        CollectionTopBar(
            title = title,
            showBack = showBack,
            onBack = onBack,
            titleAlpha = headerTitleAlpha,
            showDivider = tracks.isNotEmpty(),
            modifier = Modifier.align(Alignment.TopCenter),
        )
    }

    if (showUnloveAllDialog) {
        CollectionDestructiveDialog(
            title = strings.get("collection:lovedScreen.unloveAllTitle", "Unlove All Surahs?"),
            message = strings.get(
                "collection:lovedScreen.unloveAllConfirm",
                "This removes every surah from your Loved list. This can't be undone.",
            ),
            confirmLabel = strings.get("common:actions.remove", "Remove"),
            cancelLabel = strings.get("common:actions.cancel", "Cancel"),
            onDismiss = { showUnloveAllDialog = false },
            onConfirm = onUnloveAll,
        )
    }
}
