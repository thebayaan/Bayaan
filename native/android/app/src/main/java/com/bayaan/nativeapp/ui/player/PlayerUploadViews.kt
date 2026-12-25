package com.bayaan.nativeapp.ui.player

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.BayaanGroupedCard
import com.bayaan.nativeapp.ui.components.BayaanGroupedRow
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.sheets.PlayerModalSheet
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.uploads.OrganizeRecitationSheet
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UploadPlaylistSummary
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/** Shown in place of the verses for an upload that has no surah (`UploadPlaceholder.tsx`). */
@Composable
internal fun PlayerUploadPlaceholder(
    onEditDetails: (() -> Unit)?,
    contentPadding: PaddingValues,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val strings = LocalBayaanStrings.current
    Box(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .padding(contentPadding),
        contentAlignment = Alignment.Center,
    ) {
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            BayaanIconImage(
                icon = BayaanIcon.Microphone,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(48.dp),
            )
            Text(
                text = strings.get(
                    "player:uploadPlaceholder.hint",
                    fallback = "Tag this recitation to see surah text and details",
                ),
                style = type.style(15f, FontWeight.Medium),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 280.dp),
            )
            if (onEditDetails != null) {
                Text(
                    text = strings.get("player:uploadPlaceholder.editDetails", fallback = "Edit Details"),
                    style = type.style(14f, FontWeight.SemiBold),
                    color = colors.text,
                    modifier = Modifier
                        .clip(RoundedCornerShape(20.dp))
                        .background(colors.text(0.08f))
                        .clickable(role = Role.Button, onClick = onEditDetails)
                        .padding(horizontal = 20.dp, vertical = 12.dp),
                )
            }
        }
    }
}

/** Edits the surah, reciter and other details of the playing [upload]. */
@Composable
internal fun PlayerOrganizeUpload(
    engine: BayaanEngine,
    upload: UserUpload,
    onSaved: () -> Unit,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val strings = LocalBayaanStrings.current
    val uploads = remember(engine, context) { RustUploadsRepository(engine, context.filesDir) }
    var hasFailed by remember { mutableStateOf(false) }
    var isSaving by remember { mutableStateOf(false) }
    OrganizeRecitationSheet(
        upload = upload,
        repository = uploads,
        onDismiss = onDismiss,
        onSave = { draft ->
            if (!isSaving) {
                isSaving = true
                hasFailed = false
                scope.launch {
                    val isSaved = withContext(Dispatchers.IO) {
                        runCatching { uploads.organizeUpload(upload.id, draft) }.isSuccess
                    }
                    isSaving = false
                    // Left open when it was not saved, so that nothing typed is lost.
                    if (isSaved) onSaved() else hasFailed = true
                }
            }
        },
        errorMessage = if (hasFailed) strings.get("content:errors.unexpected") else null,
    )
}

/** Adds [upload] itself to a playlist, not the catalogue recording of its surah. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun PlayerUploadPlaylistSheet(
    engine: BayaanEngine,
    upload: UserUpload,
    onDismiss: () -> Unit,
) {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    var hasFailed by remember { mutableStateOf(false) }
    val uploads = remember(engine, context) { RustUploadsRepository(engine, context.filesDir) }
    val playlists by produceState<List<UploadPlaylistSummary>?>(null, uploads) {
        value = withContext(Dispatchers.IO) { runCatching { uploads.listPlaylists() }.getOrDefault(emptyList()) }
    }
    PlayerModalSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:selectPlaylist.yourPlaylists", fallback = "Your Playlists"),
    ) {
        if (hasFailed) {
            Text(
                text = strings.get("sheets:selectPlaylist.addFailed"),
                style = Bayaan.type.style(13f),
                color = Bayaan.colors.error,
                modifier = Modifier
                    .padding(top = 8.dp)
                    .semantics { liveRegion = LiveRegionMode.Polite },
            )
        }
        val shown = playlists.orEmpty()
        if (playlists != null && shown.isEmpty()) {
            Text(
                text = strings.get("common:status.empty", fallback = "Nothing here yet"),
                style = Bayaan.type.style(14f),
                color = Bayaan.colors.textSecondary,
                modifier = Modifier.padding(vertical = 20.dp),
            )
        }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState())
                .padding(top = 12.dp),
        ) {
            BayaanGroupedCard(horizontalMargin = 0.dp) {
                shown.forEach { playlist ->
                    BayaanGroupedRow(
                        title = playlist.name,
                        leadingIcon = BayaanIcon.Playlist,
                        showChevron = false,
                        onClick = {
                            scope.launch {
                                val isAdded = withContext(Dispatchers.IO) {
                                    uploads.addUploadToPlaylist(playlist.id, upload)
                                }
                                // Left open when it was not saved, so that it can be tried again.
                                hasFailed = !isAdded
                                if (isAdded) onDismiss()
                            }
                        },
                    )
                }
            }
        }
    }
}
