package com.bayaan.nativeapp.ui.reciters

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.surahs.parseHexColor
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Add-to-Playlist bottom sheet backed strictly by Rust `UserDb` (`listPlaylists`,
 * `validatePlaylistName`, `pickNextPlaylistColor`, `createPlaylist`, `addPlaylistTrackDedup`).
 */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun PlaylistPickerDialog(
    surahId: Int,
    reciterId: String,
    rewayatId: String?,
    onDismiss: () -> Unit,
    onAdded: (playlistName: String) -> Unit = {},
    engine: BayaanEngine? = null,
) {
    val context = LocalContext.current
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val scope = rememberCoroutineScope()

    var playlists by remember { mutableStateOf<List<FfiUserPlaylist>>(emptyList()) }
    var newName by remember { mutableStateOf("") }
    var creating by remember { mutableStateOf(false) }

    LaunchedEffect(resolvedEngine) {
        if (resolvedEngine != null) {
            playlists = withContext(Dispatchers.IO) {
                runCatching { resolvedEngine.listPlaylists() }.getOrDefault(emptyList())
            }
        }
    }

    fun addTrackToPlaylist(playlist: FfiUserPlaylist) {
        val eng = resolvedEngine ?: return
        scope.launch {
            withContext(Dispatchers.IO) {
                val now = System.currentTimeMillis()
                runCatching {
                    eng.addPlaylistTrackDedup(
                        track = FfiPlaylistTrack(
                            id = UUID.randomUUID().toString(),
                            playlistId = playlist.id,
                            surahNumber = surahId.toUShort(),
                            reciterId = reciterId,
                            rewayatId = rewayatId,
                            userRecitationId = null,
                            orderIndex = playlist.itemCount,
                            addedAtMs = now,
                        ),
                        nowMs = now,
                    )
                }
            }
            onAdded(playlist.name)
            onDismiss()
        }
    }

    fun createAndAdd() {
        val eng = resolvedEngine ?: return
        if (creating) return
        creating = true
        scope.launch {
            val created = withContext(Dispatchers.IO) {
                val validated = runCatching { eng.validatePlaylistName(newName) }.getOrNull()
                    ?.takeIf { it.isNotBlank() } ?: return@withContext null
                val color = runCatching {
                    eng.pickNextPlaylistColor(playlists.map { it.color })
                }.getOrDefault("#4F46E5")
                val now = System.currentTimeMillis()
                val pl = FfiUserPlaylist(
                    id = UUID.randomUUID().toString(),
                    name = validated,
                    description = null,
                    color = color,
                    createdAtMs = now,
                    updatedAtMs = now,
                    itemCount = 0u,
                )
                runCatching {
                    eng.createPlaylist(pl)
                    eng.addPlaylistTrackDedup(
                        track = FfiPlaylistTrack(
                            id = UUID.randomUUID().toString(),
                            playlistId = pl.id,
                            surahNumber = surahId.toUShort(),
                            reciterId = reciterId,
                            rewayatId = rewayatId,
                            userRecitationId = null,
                            orderIndex = 0u,
                            addedAtMs = now,
                        ),
                        nowMs = now,
                    )
                    pl
                }.getOrNull()
            }
            creating = false
            if (created != null) {
                onAdded(created.name)
                onDismiss()
            }
        }
    }

    BayaanModalSheet(
        onDismiss = onDismiss,
        title = bayaanString("sheets:selectPlaylist.yourPlaylists"),
    ) {
        // Inline create new playlist input row
        Row(
            modifier = Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            OutlinedTextField(
                value = newName,
                onValueChange = { newName = it },
                placeholder = {
                    Text(
                        text = bayaanString("sheets:createPlaylist.namePlaceholder"),
                        style = type.style(14f),
                        color = colors.textSecondary,
                    )
                },
                singleLine = true,
                modifier = Modifier.weight(1f),
            )
            Surface(
                onClick = ::createAndAdd,
                enabled = newName.isNotBlank() && !creating,
                shape = RoundedCornerShape(12.dp),
                color = if (newName.isNotBlank()) colors.text else colors.text(0.18f),
            ) {
                Text(
                    text = bayaanString("common:actions.create"),
                    style = type.style(13.5f, FontWeight.SemiBold),
                    color = colors.background,
                    modifier = Modifier.padding(horizontal = 14.dp, vertical = 14.dp),
                )
            }
        }

        Spacer(modifier = Modifier.height(14.dp))
        HorizontalDivider(color = colors.hairline)
        Spacer(modifier = Modifier.height(8.dp))

        if (playlists.isEmpty()) {
            Text(
                text = bayaanString("sheets:selectPlaylist.empty"),
                style = type.style(14f),
                color = colors.textSecondary,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 20.dp),
            )
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 320.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                items(playlists, key = { it.id }) { playlist ->
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .clickable { addTrackToPlaylist(playlist) }
                            .padding(horizontal = 8.dp, vertical = 10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(38.dp)
                                .clip(RoundedCornerShape(10.dp))
                                .background(parseHexColor(playlist.color).copy(alpha = 0.20f)),
                            contentAlignment = Alignment.Center,
                        ) {
                            BayaanIconImage(
                                icon = BayaanIcon.Playlist,
                                contentDescription = null,
                                tint = parseHexColor(playlist.color),
                                modifier = Modifier.size(18.dp),
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = playlist.name,
                                style = type.style(14.5f, FontWeight.SemiBold),
                                color = colors.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = bayaanPlural("common:counts.surahs", playlist.itemCount.toLong()),
                                style = type.style(12f),
                                color = colors.textSecondary,
                            )
                        }
                    }
                }
            }
        }
    }
}
