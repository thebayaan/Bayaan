package com.bayaan.nativeapp.ui.collection

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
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
