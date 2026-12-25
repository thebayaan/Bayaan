package com.bayaan.nativeapp.ui.reciters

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
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiPlaylistTrack
import com.bayaan.core.ffi.FfiUserPlaylist
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanPlural
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.collection.CollectionTextField
import com.bayaan.nativeapp.ui.components.BayaanModalSheet
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.surahs.parseHexColor
import com.bayaan.nativeapp.ui.surahs.resolveBayaanEngine
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.surahs.surahMeaningOrNull
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.util.UUID
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val LovedColor = Color(0xFFFF6B6B)

/** `PLAYLIST_MAX_NAME_LENGTH` in Rust, counted in code points. */
private const val PLAYLIST_NAME_MAX_CODE_POINTS = 50

/** Where the picker reads and writes playlists. Tests run it in place. */
internal val LocalPlaylistPickerDispatcher = staticCompositionLocalOf<CoroutineDispatcher> { Dispatchers.IO }

/** Cuts [raw] to the longest name Rust accepts, never inside a surrogate pair. */
internal fun limitPlaylistName(raw: String): String =
    if (raw.codePointCount(0, raw.length) <= PLAYLIST_NAME_MAX_CODE_POINTS) {
        raw
    } else {
        raw.substring(0, raw.offsetByCodePoints(0, PLAYLIST_NAME_MAX_CODE_POINTS))
    }

/** The recitation being added: a catalogue recording, or an upload when [userRecitationId] is set. */
private data class PickedRecitation(
    val surahId: Int,
    val reciterId: String,
    val rewayatId: String?,
    val userRecitationId: String?,
)

/** Adds the recitation once. Already being in the playlist counts as success, a throw as failure. */
private fun addToPlaylist(engine: BayaanEngine, picked: PickedRecitation, playlistId: String, orderIndex: UInt) {
    val now = System.currentTimeMillis()
    engine.addPlaylistTrackDedup(
        track = FfiPlaylistTrack(
            id = UUID.randomUUID().toString(),
            playlistId = playlistId,
            surahNumber = picked.surahId.toUShort(),
            reciterId = picked.reciterId,
            rewayatId = picked.rewayatId,
            userRecitationId = picked.userRecitationId,
            orderIndex = orderIndex,
            addedAtMs = now,
        ),
        nowMs = now,
    )
}

/** Creates a playlist holding the recitation. A playlist that could not be filled is removed again. */
private fun createPlaylistWith(
    engine: BayaanEngine,
    picked: PickedRecitation,
    rawName: String,
    existingColors: List<String>,
): String {
    val name = engine.validatePlaylistName(rawName)
    val color = runCatching { engine.pickNextPlaylistColor(existingColors) }.getOrDefault("#4F46E5")
    val now = System.currentTimeMillis()
    val playlist = FfiUserPlaylist(
        id = UUID.randomUUID().toString(),
        name = name,
        description = null,
        color = color,
        createdAtMs = now,
        updatedAtMs = now,
        itemCount = 0u,
    )
    engine.createPlaylist(playlist)
    try {
        addToPlaylist(engine, picked, playlist.id, orderIndex = 0u)
    } catch (err: Throwable) {
        runCatching { engine.deletePlaylist(playlist.id) }
        throw err
    }
    return name
}

/** Loved state as in RN `useLoved`: without a rewayah, loved in any rewayah of the reciter counts. */
private fun isPickedLoved(engine: BayaanEngine, picked: PickedRecitation): Boolean =
    if (picked.userRecitationId == null && picked.rewayatId.isNullOrBlank()) {
        engine.listFavoriteSurahs().any {
            it.surahNumber.toInt() == picked.surahId && it.reciterId == picked.reciterId
        }
    } else {
        engine.isLovedRecitation(
            picked.surahId.toUShort(),
            picked.reciterId,
            picked.rewayatId,
            picked.userRecitationId,
        )
    }

/**
 * Add-to-Collection bottom sheet (`components/sheets/SelectPlaylistSheet.tsx`) backed strictly by
 * Rust `UserDb` (`toggleLovedRecitation`, `listPlaylists`, `validatePlaylistName`,
 * `pickNextPlaylistColor`, `createPlaylist`, `addPlaylistTrackDedup`). It closes only once the
 * surah is saved; a failure keeps it open with an error.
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
    userRecitationId: String? = null,
) {
    val context = LocalContext.current
    val analyticsEvents = currentAnalyticsEvents()
    val resolvedEngine = remember(context, engine) { resolveBayaanEngine(context, engine) }
    val colors = Bayaan.colors
    val type = Bayaan.type
    val isRtl = LocalBayaanStrings.current.isRtl
    val scope = rememberCoroutineScope()
    val ioDispatcher = LocalPlaylistPickerDispatcher.current
    val picked = remember(surahId, reciterId, rewayatId, userRecitationId) {
        PickedRecitation(surahId, reciterId, rewayatId, userRecitationId?.takeIf { it.isNotBlank() })
    }
    val addFailed = bayaanString("sheets:selectPlaylist.addFailed")
    val createFailed = bayaanString("sheets:selectPlaylist.createFailed")

    var surah by remember { mutableStateOf<SurahMeta?>(null) }
    var loved by remember { mutableStateOf(false) }
    var playlists by remember { mutableStateOf<List<FfiUserPlaylist>>(emptyList()) }
    var newName by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var creating by remember { mutableStateOf(false) }
    var togglingLoved by remember { mutableStateOf(false) }
    var errorText by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(resolvedEngine, picked) {
        val eng = resolvedEngine ?: return@LaunchedEffect
        val (loadedSurah, loadedLoved, loadedPlaylists) = withContext(ioDispatcher) {
            Triple(
                runCatching { eng.surah(picked.surahId.toUShort()).toAppSurahMeta() }.getOrNull(),
                runCatching { isPickedLoved(eng, picked) }.getOrDefault(false),
                runCatching { eng.listPlaylists() }.getOrDefault(emptyList()),
            )
        }
        surah = loadedSurah
        loved = loadedLoved
        playlists = loadedPlaylists
    }

    /** Runs [save] in IO; closes the sheet with the playlist name it returns, or shows [failure]. */
    fun saveAndClose(failure: String, save: (BayaanEngine) -> String) {
        if (busy) return
        errorText = null
        val eng = resolvedEngine
        if (eng == null) {
            errorText = failure
            return
        }
        busy = true
        scope.launch {
            try {
                val savedName = withContext(ioDispatcher) { save(eng) }
                onAdded(savedName)
                onDismiss()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Throwable) {
                errorText = failure
            } finally {
                busy = false
                creating = false
            }
        }
    }

    fun addTrackToPlaylist(playlist: FfiUserPlaylist) = saveAndClose(addFailed) { eng ->
        addToPlaylist(eng, picked, playlist.id, playlist.itemCount)
        playlist.name
    }

    fun createAndAdd() {
        if (busy) return
        val name = newName
        val existingColors = playlists.map { it.color }
        creating = resolvedEngine != null
        saveAndClose(createFailed) { eng -> createPlaylistWith(eng, picked, name, existingColors) }
    }

    fun toggleLoved() {
        val eng = resolvedEngine ?: return
        if (togglingLoved) return
        togglingLoved = true
        scope.launch {
            try {
                loved = withContext(ioDispatcher) {
                    eng.toggleLovedRecitation(
                        picked.surahId.toUShort(),
                        picked.reciterId,
                        picked.rewayatId,
                        picked.userRecitationId,
                        System.currentTimeMillis(),
                    ).also { analyticsEvents?.favoriteToggled(picked.surahId, picked.reciterId.orEmpty(), isAdded = it) }
                    isPickedLoved(eng, picked)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Throwable) {
                // Nothing was saved: keep showing the old state.
            } finally {
                togglingLoved = false
            }
        }
    }

    BayaanModalSheet(
        onDismiss = onDismiss,
        title = bayaanString("sheets:addToCollection.title"),
    ) {
        surah?.let { meta ->
            Text(
                text = surahDisplayName(meta, isRtl),
                style = type.style(18f, FontWeight.Bold),
                color = colors.text,
                textAlign = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(),
            )
            surahMeaningOrNull(meta, isRtl)?.let { meaning ->
                Text(
                    text = meaning,
                    style = type.style(13f, FontWeight.Medium),
                    color = colors.textTertiary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 2.dp),
                )
            }
            Spacer(modifier = Modifier.height(16.dp))
        }

        Column(
            modifier = Modifier
                .weight(1f, fill = false)
                .verticalScroll(rememberScrollState()),
        ) {
            if (reciterId.isNotBlank()) {
                LovedRow(loved = loved, onToggle = ::toggleLoved)
                Spacer(modifier = Modifier.height(16.dp))
            }

            // Inline create new playlist input row
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                CollectionTextField(
                    value = newName,
                    onValueChange = {
                        newName = limitPlaylistName(it)
                        errorText = null
                    },
                    placeholder = bayaanString("sheets:createPlaylist.namePlaceholder"),
                    placeholderStyle = type.style(14f),
                    placeholderColor = colors.textSecondary,
                    shape = OutlinedTextFieldDefaults.shape,
                    modifier = Modifier.weight(1f),
                    fieldModifier = Modifier.testTag("playlist_picker_name"),
                )
                Surface(
                    onClick = ::createAndAdd,
                    enabled = newName.isNotBlank() && !busy,
                    shape = RoundedCornerShape(12.dp),
                    color = if (newName.isNotBlank()) colors.text else colors.text(0.18f),
                    modifier = Modifier.testTag("playlist_picker_create"),
                ) {
                    Text(
                        text = if (creating) {
                            bayaanString("sheets:selectPlaylist.creating")
                        } else {
                            bayaanString("common:actions.create")
                        },
                        style = type.style(13.5f, FontWeight.SemiBold),
                        color = colors.background,
                        modifier = Modifier.padding(horizontal = 14.dp, vertical = 14.dp),
                    )
                }
            }
            errorText?.let { message ->
                // The playlist that was tapped can be far below the error.
                val errorInView = remember { BringIntoViewRequester() }
                LaunchedEffect(message) {
                    withFrameNanos {} // Let the new text get its place in the list first.
                    errorInView.bringIntoView()
                }
                Text(
                    text = message,
                    style = type.style(13f, FontWeight.Medium),
                    color = colors.error,
                    modifier = Modifier
                        .fillMaxWidth()
                        .bringIntoViewRequester(errorInView)
                        .padding(top = 8.dp)
                        .semantics { liveRegion = LiveRegionMode.Polite }
                        .testTag("playlist_picker_error"),
                )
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
                Text(
                    text = bayaanString("sheets:selectPlaylist.yourPlaylists"),
                    style = type.style(13f, FontWeight.SemiBold),
                    color = colors.textSecondary,
                    modifier = Modifier
                        .padding(vertical = 8.dp)
                        .semantics { heading() },
                )
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    playlists.forEach { playlist ->
                        PlaylistRow(playlist = playlist, onClick = { addTrackToPlaylist(playlist) })
                    }
                }
            }
        }
    }
}

@Composable
private fun LovedRow(loved: Boolean, onToggle: () -> Unit) {
    val colors = Bayaan.colors
    val shape = RoundedCornerShape(12.dp)
    val tint = if (loved) LovedColor else colors.text
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(if (loved) LovedColor.copy(alpha = 0.08f) else colors.text(0.04f))
            .border(1.dp, if (loved) LovedColor.copy(alpha = 0.20f) else colors.text(0.06f), shape)
            .toggleable(value = loved, role = Role.Checkbox, onValueChange = { onToggle() })
            .testTag("playlist_picker_loved")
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
            text = bayaanString("sheets:selectPlaylist.loved"),
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = tint,
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
private fun PlaylistRow(playlist: FfiUserPlaylist, onClick: () -> Unit) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(role = Role.Button, onClick = onClick)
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
