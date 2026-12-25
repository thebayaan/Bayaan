package com.bayaan.nativeapp.ui.reciters

import android.content.Context
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.NonSkippableComposable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.ffi.FfiUserUpload
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.collection.CollectionDestructiveDialog
import com.bayaan.nativeapp.ui.components.AdaptiveActionSheet
import com.bayaan.nativeapp.ui.components.TabletSheetPresentation
import com.bayaan.nativeapp.ui.surahs.SurahInfoSheet
import com.bayaan.nativeapp.ui.surahs.SurahOptionsModalSheet
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.uploads.OrganizeRecitationSheet
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UserUpload
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@NonSkippableComposable
@Composable
internal fun ReciterDetailSheets(
    currentReciter: FfiCatalogReciter,
    activeRewayah: FfiCatalogRewayahStream?,
    displayName: String,
    shownIds: List<Int>,
    surahsById: Map<Int, SurahMeta>,
    strings: BayaanStrings,
    context: Context,
    resolvedEngine: BayaanEngine?,
    scope: CoroutineScope,
    playerBridge: PlayerBridge,
    optionsTargetState: MutableState<SurahMeta?>,
    uploadOptionsTargetState: MutableState<FfiUserUpload?>,
    organizeUploadTargetState: MutableState<FfiUserUpload?>,
    playlistPickerTargetState: MutableState<SurahMeta?>,
    deleteUploadTargetState: MutableState<FfiUserUpload?>,
    uploadPlaylistTargetState: MutableState<FfiUserUpload?>,
    optionsUploadLovedState: MutableState<Pair<String, Boolean>?>,
    surahInfoIdState: MutableState<Int?>,
    uploadsState: MutableState<List<FfiUserUpload>>,
    removeDownloadTargetState: MutableState<Pair<SurahMeta, FfiCatalogRewayahStream>?>,
    batchMessageState: MutableState<Pair<String, String>?>,
    onOpenSurah: (SurahMeta) -> Unit,
    playFromSurah: (Int, FfiCatalogRewayahStream, List<Int>) -> Unit,
    buildTracksForRewayah: suspend (FfiCatalogReciter, FfiCatalogRewayahStream, List<Int>) -> List<AudioTrack>,
    isSurahLoved: (Int, String?) -> Boolean,
    downloadForPlayback: (Int, String) -> String?,
    surahDownloadProgress: (Int, String) -> Float?,
    toggleLoveSurah: (Int, FfiCatalogRewayahStream) -> Unit,
    downloadOrRemove: (SurahMeta, FfiCatalogRewayahStream) -> Unit,
    removeDownload: (SurahMeta, FfiCatalogRewayahStream) -> Unit,
    uploadDisplayTitle: (FfiUserUpload) -> String,
    buildUploadTrack: (FfiUserUpload, FfiCatalogReciter) -> AudioTrack,
    playUpload: (FfiUserUpload, List<FfiUserUpload>) -> Unit,
    toggleLoveUpload: (FfiUserUpload) -> Unit,
    deleteUpload: (FfiUserUpload) -> Unit,
) {
    var optionsTarget by optionsTargetState
    var uploadOptionsTarget by uploadOptionsTargetState
    var organizeUploadTarget by organizeUploadTargetState
    var playlistPickerTarget by playlistPickerTargetState
    var deleteUploadTarget by deleteUploadTargetState
    var uploadPlaylistTarget by uploadPlaylistTargetState
    var optionsUploadLoved by optionsUploadLovedState
    var surahInfoId by surahInfoIdState
    var uploads by uploadsState
    var removeDownloadTarget by removeDownloadTargetState
    var batchMessage by batchMessageState
    // Surah Options Modal Sheet (phone tap/long-press & tablet long-press)
    val optSurah = optionsTarget
    val optStream = activeRewayah
    if (optSurah != null && optStream != null) {
        val loved = isSurahLoved(optSurah.id, optStream.id)
        val downloaded = downloadForPlayback(optSurah.id, optStream.id) != null
        val downloading = surahDownloadProgress(optSurah.id, optStream.id) != null
        val shareText = bayaanString(
            "sheets:homeCardOptions.shareRecitation",
            mapOf(
                "reciter" to displayName,
                "surah" to surahDisplayName(optSurah, strings.isRtl),
                "appName" to "Bayaan",
            ),
        )
        val shareUrl = remember(currentReciter.slug, optSurah.id, optStream.id, resolvedEngine) {
            resolvedEngine?.let { eng ->
                runCatching {
                    eng.buildUniversalLinkUrl(
                        FfiDeepLinkRoute.ReciterRecitation(
                            slug = currentReciter.slug,
                            surah = optSurah.id.toUShort(),
                            rewayahId = optStream.id,
                            startSeconds = null,
                        ),
                    )
                }.getOrNull()
            }
        }

        SurahOptionsModalSheet(
            surah = optSurah,
            reciterName = displayName,
            onDismiss = { optionsTarget = null },
            onPlayNow = { playFromSurah(optSurah.id, optStream, shownIds) },
            onOpenInMushaf = { onOpenSurah(optSurah) },
            onPlayNext = {
                scope.launch {
                    val track = buildTracksForRewayah(currentReciter, optStream, listOf(optSurah.id)).firstOrNull()
                        ?: return@launch
                    playerBridge.dispatch(AudioCommand.PlayNext(track = track))
                }
            },
            onAddToQueue = {
                scope.launch {
                    val track = buildTracksForRewayah(currentReciter, optStream, listOf(optSurah.id)).firstOrNull()
                        ?: return@launch
                    playerBridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                }
            },
            isLoved = loved,
            onToggleLove = { toggleLoveSurah(optSurah.id, optStream) },
            onAddToPlaylist = { playlistPickerTarget = optSurah },
            isDownloaded = downloaded,
            isDownloading = downloading,
            downloadProgress = surahDownloadProgress(optSurah.id, optStream.id),
            onDownloadOrRemove = { downloadOrRemove(optSurah, optStream) },
            onShare = {
                val payload = if (!shareUrl.isNullOrBlank()) "$shareText\n$shareUrl" else shareText
                launchSystemShareText(context, payload)
            },
        )
    }

    // Upload Options Sheet (m-01)
    val optUpload = uploadOptionsTarget
    if (optUpload != null) {
        val optUploadSurah = optUpload.surahNumber?.toInt()?.let { surahsById[it] }
        // Loved and playlist entries are stored by surah and reciter (`uploadOptions.tsx`).
        val canCollect = optUploadSurah != null && !optUpload.reciterId.isNullOrBlank()
        AdaptiveActionSheet(
            onDismiss = { uploadOptionsTarget = null },
            title = uploadDisplayTitle(optUpload),
            tabletPresentation = TabletSheetPresentation.MENU,
        ) {
            Column(
                modifier = Modifier
                    .weight(1f, fill = false)
                    .verticalScroll(rememberScrollState()),
            ) {
                UploadOptionActionRow(
                    label = bayaanString("sheets:options.playNow"),
                    onClick = {
                        uploadOptionsTarget = null
                        playUpload(optUpload, uploads)
                    },
                )
                UploadOptionActionRow(
                    label = bayaanString("player:queue.playNext"),
                    onClick = {
                        uploadOptionsTarget = null
                        playerBridge.dispatch(AudioCommand.PlayNext(track = buildUploadTrack(optUpload, currentReciter)))
                    },
                )
                UploadOptionActionRow(
                    label = bayaanString("sheets:options.addToQueue"),
                    onClick = {
                        uploadOptionsTarget = null
                        playerBridge.dispatch(
                            AudioCommand.AddToQueue(tracks = listOf(buildUploadTrack(optUpload, currentReciter))),
                        )
                    },
                )
                if (canCollect && resolvedEngine != null) {
                    val isLoved = optionsUploadLoved?.takeIf { it.first == optUpload.id }?.second
                    if (isLoved != null) {
                        UploadOptionActionRow(
                            label = bayaanString(
                                if (isLoved) "sheets:options.removeFromLoved" else "sheets:options.addToLoved",
                            ),
                            onClick = {
                                uploadOptionsTarget = null
                                toggleLoveUpload(optUpload)
                            },
                        )
                    }
                    UploadOptionActionRow(
                        label = bayaanString("sheets:options.addToCollection"),
                        onClick = {
                            uploadOptionsTarget = null
                            uploadPlaylistTarget = optUpload
                        },
                    )
                }
                if (resolvedEngine != null) {
                    UploadOptionActionRow(
                        label = bayaanString("player:uploadPlaceholder.editDetails"),
                        onClick = {
                            uploadOptionsTarget = null
                            organizeUploadTarget = optUpload
                        },
                    )
                }
                if (optUploadSurah != null) {
                    UploadOptionActionRow(
                        label = bayaanString("sheets:options.learnAboutSurah"),
                        onClick = {
                            uploadOptionsTarget = null
                            surahInfoId = optUploadSurah.id
                        },
                    )
                }
                UploadOptionActionRow(
                    label = bayaanString("common:actions.delete"),
                    destructive = true,
                    onClick = {
                        uploadOptionsTarget = null
                        deleteUploadTarget = optUpload
                    },
                )
            }
        }
    }

    val playlistUpload = uploadPlaylistTarget
    val playlistUploadSurah = playlistUpload?.surahNumber?.toInt()
    val playlistUploadReciter = playlistUpload?.reciterId
    if (playlistUpload != null && playlistUploadSurah != null && playlistUploadReciter != null) {
        PlaylistPickerDialog(
            surahId = playlistUploadSurah,
            reciterId = playlistUploadReciter,
            // As in React Native, an upload is stored without a rewayah: its own id names it.
            rewayatId = null,
            onDismiss = { uploadPlaylistTarget = null },
            engine = resolvedEngine,
            userRecitationId = playlistUpload.id,
        )
    }

    surahInfoId?.let { surahsById[it] }?.let { surah ->
        SurahInfoSheet(surah = surah, onDismiss = { surahInfoId = null })
    }

    val uploadToDelete = deleteUploadTarget
    if (uploadToDelete != null) {
        CollectionDestructiveDialog(
            title = bayaanString("sheets:uploads.deleteTitle"),
            message = bayaanString(
                "sheets:uploads.deleteMessage",
                mapOf("title" to uploadDisplayTitle(uploadToDelete)),
            ),
            confirmLabel = bayaanString("common:actions.delete"),
            cancelLabel = bayaanString("common:actions.cancel"),
            onDismiss = { deleteUploadTarget = null },
            onConfirm = { deleteUpload(uploadToDelete) },
        )
    }

    removeDownloadTarget?.let { (surah, stream) ->
        CollectionDestructiveDialog(
            title = bayaanString("sheets:downloadOptions.removeTitle"),
            message = bayaanString("sheets:downloadOptions.removeMessage"),
            confirmLabel = bayaanString("common:actions.remove"),
            cancelLabel = bayaanString("common:actions.cancel"),
            onDismiss = { removeDownloadTarget = null },
            onConfirm = { removeDownload(surah, stream) },
        )
    }

    batchMessage?.let { (title, message) ->
        ReciterNoticeDialog(title = title, message = message, onDismiss = { batchMessage = null })
    }

    // Organize / Edit Recitation Sheet for Reciter Profile uploads (R2-m1)
    val editUpload = organizeUploadTarget
    if (editUpload != null && resolvedEngine != null) {
        val uploadsRepo = remember(resolvedEngine, context) {
            RustUploadsRepository(engine = resolvedEngine, filesDir = context.filesDir)
        }
        OrganizeRecitationSheet(
            upload = remember(editUpload) { UserUpload.fromFfi(editUpload) },
            repository = uploadsRepo,
            onDismiss = { organizeUploadTarget = null },
            onSave = { draft ->
                val targetId = editUpload.id
                val recId = currentReciter.id
                val fallbackUploads = uploads
                organizeUploadTarget = null
                scope.launch {
                    val refreshed = withContext(Dispatchers.IO) {
                        runCatching {
                            uploadsRepo.organizeUpload(targetId, draft)
                            resolvedEngine.listUserUploadsByReciter(recId)
                        }.getOrDefault(fallbackUploads)
                    }
                    withContext(Dispatchers.Main.immediate) {
                        uploads = refreshed
                    }
                }
            },
            onDelete = {
                organizeUploadTarget = null
                deleteUploadTarget = editUpload
            },
        )
    }

    // Rust UserDb Playlist Picker Dialog
    val plSurah = playlistPickerTarget
    if (plSurah != null) {
        PlaylistPickerDialog(
            surahId = plSurah.id,
            reciterId = currentReciter.id,
            rewayatId = activeRewayah?.id,
            onDismiss = { playlistPickerTarget = null },
            engine = resolvedEngine,
        )
    }
}

@Composable
private fun UploadOptionActionRow(
    label: String,
    onClick: () -> Unit,
    destructive: Boolean = false,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = label,
            style = type.style(15f, FontWeight.Medium),
            color = if (destructive) colors.error else colors.text,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}
