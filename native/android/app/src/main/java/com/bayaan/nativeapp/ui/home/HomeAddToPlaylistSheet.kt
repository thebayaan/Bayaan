package com.bayaan.nativeapp.ui.home

import androidx.compose.foundation.background
import androidx.compose.foundation.border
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
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlinx.coroutines.launch

private val LOVED_RED = Color(0xFFFF6B6B)

/** Longest playlist name Rust `validatePlaylistName` accepts (`CreatePlaylistSheet.tsx` `maxLength`). */
private const val PLAYLIST_NAME_MAX_LENGTH = 50

/** Cuts [name] to the longest name allowed, counted in code points as Rust does, so no emoji is split. */
internal fun capPlaylistName(name: String): String =
    if (name.codePointCount(0, name.length) > PLAYLIST_NAME_MAX_LENGTH) {
        name.substring(0, name.offsetByCodePoints(0, PLAYLIST_NAME_MAX_LENGTH))
    } else {
        name
    }

/**
 * Add-to-Playlist modal sheet backed strictly by Rust `UserDb` playlists (`listPlaylists`,
 * `validatePlaylistName`, `pickNextPlaylistColor`, `createPlaylist`, `addPlaylistTrackDedup`).
 *
 * [onSelectPlaylist] adds the surah to a playlist, [onCreatePlaylist] creates one and adds it there.
 * Both return null on success, which closes the sheet, or the error text to show.
 *
 * With a reciter the sheet also offers Loved; [onToggleLoved] leaves the sheet open.
 */
@Composable
internal fun HomeAddToPlaylistSheet(
    request: HomeAddToPlaylistRequest,
    playlists: List<FfiUserPlaylist>,
    isTablet: Boolean,
    onSelectPlaylist: suspend (FfiUserPlaylist) -> String?,
    onCreatePlaylist: suspend (String) -> String?,
    onDismiss: () -> Unit,
    isLoved: Boolean = false,
    onToggleLoved: () -> Unit = {},
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    var newName by remember { mutableStateOf("") }
    var errorText by remember { mutableStateOf<String?>(null) }
    var isBusy by remember { mutableStateOf(false) }

    fun submit(action: suspend () -> String?) {
        if (isBusy) return
        isBusy = true
        errorText = null
        scope.launch {
            try {
                val error = action()
                if (error == null) onDismiss() else errorText = error
            } finally {
                isBusy = false
            }
        }
    }

    HomeAdaptiveSheetContainer(
        isTablet = isTablet,
        onDismiss = onDismiss,
    ) {
        Text(
            text = strings.get("sheets:homeCardOptions.addToCollection", fallback = "Add to collection"),
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
            modifier = Modifier.fillMaxWidth(),
        )
        Spacer(modifier = Modifier.height(4.dp))
        Text(
            text = request.displayTitle,
            style = Bayaan.type.style(13f, FontWeight.Medium),
            color = colors.textTertiary,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.fillMaxWidth(),
        )

        Spacer(modifier = Modifier.height(14.dp))

        // Loved, create and the playlists scroll together, as in RN, so a short screen can reach them all.
        val scrollState = rememberScrollState()
        // The error sits under the create field, which may be scrolled away.
        LaunchedEffect(errorText) { if (errorText != null) scrollState.animateScrollTo(0) }
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(scrollState),
        ) {
            if (request.reciterId.isNotBlank()) {
                HomeLovedRow(loved = isLoved, onToggle = onToggleLoved)
                Spacer(modifier = Modifier.height(14.dp))
            }

            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                OutlinedTextField(
                    value = newName,
                    onValueChange = {
                        newName = capPlaylistName(it)
                        errorText = null
                    },
                    placeholder = {
                        Text(
                            text = strings.get(
                                "sheets:createPlaylist.namePlaceholder",
                                fallback = "e.g., Morning Recitations",
                            ),
                            style = Bayaan.type.style(14f, FontWeight.Normal),
                            color = colors.textSecondary(0.6f),
                        )
                    },
                    singleLine = true,
                    textStyle = Bayaan.type.style(14f, FontWeight.Medium).copy(color = colors.text),
                    colors = OutlinedTextFieldDefaults.colors(
                        focusedBorderColor = colors.readablePrimary,
                        unfocusedBorderColor = colors.text(0.14f),
                        focusedTextColor = colors.text,
                        unfocusedTextColor = colors.text,
                    ),
                    shape = RoundedCornerShape(12.dp),
                    modifier = Modifier
                        .weight(1f)
                        .testTag("home_create_playlist_input"),
                )
                TextButton(
                    onClick = {
                        val pendingName = newName
                        submit { onCreatePlaylist(pendingName) }
                    },
                    enabled = newName.isNotBlank() && !isBusy,
                    modifier = Modifier.testTag("home_create_playlist_button"),
                ) {
                    Text(
                        text = strings.get("common:actions.create", fallback = "Create"),
                        style = Bayaan.type.style(14f, FontWeight.SemiBold),
                        color = if (newName.isNotBlank() && !isBusy) colors.readablePrimary else colors.text(0.35f),
                    )
                }
            }

            if (!errorText.isNullOrBlank()) {
                Spacer(modifier = Modifier.height(4.dp))
                Text(
                    text = errorText!!,
                    style = Bayaan.type.style(12f, FontWeight.Medium),
                    color = DESTRUCTIVE_RED,
                    modifier = Modifier.fillMaxWidth(),
                )
            }

            Spacer(modifier = Modifier.height(14.dp))

            Text(
                text = strings.get("sheets:selectPlaylist.yourPlaylists", fallback = "Your Playlists"),
                style = Bayaan.type.style(13f, FontWeight.SemiBold),
                color = colors.textSecondary(0.75f),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 8.dp),
            )

            if (playlists.isEmpty()) {
                Text(
                    text = strings.get(
                        "sheets:selectPlaylist.empty",
                        fallback = "No playlists yet. Create your first playlist above!",
                    ),
                    style = Bayaan.type.style(13f, FontWeight.Normal),
                    color = colors.textSecondary(0.70f),
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 16.dp),
                )
            } else {
                val cardShape = RoundedCornerShape(12.dp)
                LazyColumn(
                    modifier = Modifier
                        .fillMaxWidth()
                        .heightIn(max = 260.dp)
                        .clip(cardShape)
                        .background(colors.text(0.04f), cardShape)
                        .border(1.dp, colors.text(0.06f), cardShape)
                        .testTag("home_playlist_list"),
                ) {
                    itemsIndexed(playlists, key = { _, it -> it.id }) { index, playlist ->
                        val accent = parseHexColor(playlist.color, fallback = colors.primary)
                        Row(
                            modifier = Modifier
                                .fillMaxWidth()
                                .clickable(enabled = !isBusy, role = Role.Button) {
                                    submit { onSelectPlaylist(playlist) }
                                }
                                .testTag("home_playlist_option_${playlist.id}")
                                .padding(horizontal = 14.dp, vertical = 12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                        ) {
                            Box(
                                modifier = Modifier
                                    .size(32.dp)
                                    .clip(CircleShape)
                                    .background(accent.copy(alpha = 0.18f)),
                                contentAlignment = Alignment.Center,
                            ) {
                                BayaanIconImage(
                                    icon = BayaanIcon.Playlist,
                                    contentDescription = null,
                                    tint = accent,
                                    modifier = Modifier.size(16.dp),
                                )
                            }
                            Column(modifier = Modifier.weight(1f)) {
                                Text(
                                    text = playlist.name,
                                    style = Bayaan.type.style(14f, FontWeight.SemiBold),
                                    color = colors.text,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    text = strings.surahCount(playlist.itemCount.toInt()),
                                    style = Bayaan.type.style(11.5f, FontWeight.Normal),
                                    color = colors.textSecondary(0.72f),
                                    maxLines = 1,
                                )
                            }
                        }
                        if (index < playlists.lastIndex) {
                            HorizontalDivider(
                                thickness = 1.dp,
                                color = colors.text(0.06f),
                                modifier = Modifier.padding(horizontal = 14.dp),
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun HomeLovedRow(loved: Boolean, onToggle: () -> Unit) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(12.dp)
    val tint = if (loved) LOVED_RED else colors.text
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (loved) LOVED_RED.copy(alpha = 0.08f) else colors.text(0.04f))
            .border(1.dp, if (loved) LOVED_RED.copy(alpha = 0.20f) else colors.text(0.06f), shape)
            .toggleable(value = loved, role = Role.Checkbox, onValueChange = { onToggle() })
            .testTag("home_playlist_loved")
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Heart,
            contentDescription = null,
            tint = tint,
            filled = loved,
            modifier = Modifier.size(24.dp),
        )
        Text(
            text = LocalBayaanStrings.current.get("sheets:selectPlaylist.loved", fallback = "Loved"),
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = tint,
            modifier = Modifier.weight(1f),
        )
    }
}
