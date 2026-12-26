package com.bayaan.nativeapp.ui.search

import android.widget.Toast
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiDeepLinkRoute
import com.bayaan.core.models.DownloadState
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.collection.CollectionDestructiveDialog
import com.bayaan.nativeapp.ui.collection.downloadForPlayback
import com.bayaan.nativeapp.ui.reciters.PlaylistPickerDialog
import com.bayaan.nativeapp.ui.reciters.SurahPlaybackTarget
import com.bayaan.nativeapp.ui.reciters.buildSurahPlaybackTrack
import com.bayaan.nativeapp.ui.reciters.canonicalSurahTaskId
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.reciters.resolveDefaultReciterPlayback
import com.bayaan.nativeapp.ui.surahs.SurahOptionsModalSheet
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.resolveDownloadExecutor
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * The link Share sends (`surahOptions.tsx:166-184`): the recitation Play would use. Null, for no
 * Share row, when the default reciter has not recorded the surah or cannot be linked to. Without
 * any reciter the surah itself is shared.
 */
internal fun surahShareUrl(engine: BayaanEngine, target: SurahPlaybackTarget, surahId: Int): String? {
    val route = when (target) {
        is SurahPlaybackTarget.Play -> {
            val slug = target.reciter.slug.takeIf { it.isNotBlank() } ?: return null
            FfiDeepLinkRoute.ReciterRecitation(
                slug = slug,
                surah = surahId.toUShort(),
                rewayahId = target.stream.id,
                startSeconds = null,
            )
        }
        is SurahPlaybackTarget.Unavailable -> return null
        SurahPlaybackTarget.None -> FfiDeepLinkRoute.QuranSurah(surahId.toUShort(), null, null, null)
    }
    return runCatching { engine.buildUniversalLinkUrl(route) }.getOrNull()?.takeIf { it.isNotBlank() }
}

/** What the options of one surah act on. */
private data class SurahOptionsData(
    val surahId: Int,
    val target: SurahPlaybackTarget,
    val isLoved: Boolean,
    /** The rewayah id of the download that playback would use, empty for one of an old app version. */
    val downloadedRewayatId: String?,
    val shareUrl: String?,
)

private fun loadSurahOptions(
    engine: BayaanEngine?,
    pickedReciterId: String,
    surahId: Int,
    recording: SurahPlaybackTarget.Play?,
): SurahOptionsData {
    val target = recording ?: engine?.let {
        runCatching { resolveDefaultReciterPlayback(it, pickedReciterId, surahId) }.getOrNull()
    } ?: SurahPlaybackTarget.None
    val play = target as? SurahPlaybackTarget.Play
    val isLoved = engine != null && play != null && runCatching {
        engine.listFavoriteSurahs().any { favorite ->
            favorite.userRecitationId.isNullOrBlank() &&
                favorite.surahNumber.toInt() == surahId &&
                favorite.reciterId == play.reciter.id &&
                (favorite.rewayatId == play.stream.id || favorite.rewayatId.isNullOrBlank())
        }
    }.getOrDefault(false)
    val downloadedRewayatId = if (engine == null || play == null) null else runCatching {
        downloadForPlayback(
            records = engine.downloadsForReciterSorted(play.reciter.id),
            reciter = play.reciter,
            surah = surahId,
            rewayatId = play.stream.id,
        )?.rewayatId
    }.getOrNull()
    val shareUrl = engine?.let { surahShareUrl(it, target, surahId) }
    return SurahOptionsData(surahId, target, isLoved, downloadedRewayatId, shareUrl)
}

/**
 * The options of a surah in a list on a tablet, acting on the default reciter or on [recording]. It stays
 * composed while [surah] is null, so the collection picker and the remove confirmation outlive the
 * sheet.
 */
@Composable
internal fun SearchSurahOptionsHost(
    surah: SurahMeta?,
    engine: BayaanEngine?,
    repository: BayaanRepository,
    dispatch: ((AudioCommand) -> Unit)?,
    onDismiss: () -> Unit,
    onPlay: (SurahMeta) -> Unit,
    onOpenInMushaf: (SurahMeta) -> Unit,
    onBrowseRecitersForSurah: (SurahMeta) -> Unit,
    downloadExecutor: BayaanDownloadExecutor? = null,
    /** The recording to act on instead of the default reciter's. */
    recording: SurahPlaybackTarget.Play? = null,
) {
    val context = LocalContext.current
    val analyticsEvents = currentAnalyticsEvents()
    val strings = LocalBayaanStrings.current
    val scope = rememberCoroutineScope()
    val downloads = remember(context, downloadExecutor) { resolveDownloadExecutor(context, downloadExecutor) }
    val noTasks = remember { MutableStateFlow<Map<String, DownloadTaskProjection>>(emptyMap()) }
    val tasks by (downloads?.tasks ?: noTasks).collectAsStateWithLifecycle()
    val completedDownloads = tasks.values.count { it.state == DownloadState.COMPLETED }
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()

    var loaded by remember { mutableStateOf<SurahOptionsData?>(null) }
    var pickerTarget by remember { mutableStateOf<Triple<Int, String, String>?>(null) }
    var removeTarget by remember { mutableStateOf<Triple<Int, String, String>?>(null) }

    LaunchedEffect(surah?.id, engine, prefs.reciterId, completedDownloads, recording) {
        loaded = surah?.let {
            withContext(Dispatchers.IO) { loadSurahOptions(engine, prefs.reciterId, it.id, recording) }
        }
    }

    fun queue(surah: SurahMeta, target: SurahPlaybackTarget, command: (AudioTrack) -> AudioCommand) {
        val eng = engine ?: return
        val send = dispatch ?: return
        when (target) {
            is SurahPlaybackTarget.Play -> scope.launch {
                val track = buildSurahPlaybackTrack(
                    surah = surah,
                    reciter = target.reciter,
                    stream = target.stream,
                    engine = eng,
                    repository = repository,
                    strings = strings,
                ) ?: return@launch
                send(command(track))
            }
            is SurahPlaybackTarget.Unavailable -> {
                val message = strings.format(
                    "sheets:selectReciter.surahUnavailable",
                    mapOf(
                        "reciter" to reciterLocalizedName(target.reciter, strings.isRtl),
                        "surah" to surahDisplayName(surah, strings.isRtl),
                    ),
                )
                val hint = strings.get("sheets:selectReciter.surahUnavailableHint")
                Toast.makeText(context, "$message\n$hint", Toast.LENGTH_LONG).show()
                onBrowseRecitersForSurah(surah)
            }
            SurahPlaybackTarget.None -> Unit
        }
    }

    // The sheet waits for the reciter, so its rows never appear or move under the finger.
    val data = loaded?.takeIf { it.surahId == surah?.id }
    if (surah != null && data != null) {
        val play = data.target as? SurahPlaybackTarget.Play
        val task = play
            ?.let { tasks[canonicalSurahTaskId(it.reciter.id, it.stream.id, surah.id)] }
            ?.takeIf { it.isActive && !it.waitsInBatch }
        val shareText = bayaanString(
            "sheets:options.shareListenSurah",
            mapOf("surah" to surahDisplayName(surah, strings.isRtl), "appName" to "Bayaan"),
        )
        SurahOptionsModalSheet(
            surah = surah,
            reciterName = play?.let { reciterLocalizedName(it.reciter, LocalBayaanStrings.current.isRtl) },
            onDismiss = onDismiss,
            onPlayNow = { onPlay(surah) },
            onOpenInMushaf = { onOpenInMushaf(surah) },
            onPlayNext = dispatch?.let {
                { queue(surah, data.target) { track -> AudioCommand.PlayNext(track = track) } }
            },
            onAddToQueue = dispatch?.let {
                { queue(surah, data.target) { track -> AudioCommand.AddToQueue(tracks = listOf(track)) } }
            },
            isLoved = data.isLoved,
            onToggleLove = if (engine != null && play != null) {
                {
                    scope.launch(Dispatchers.IO) {
                        runCatching {
                            engine.toggleLovedRecitation(
                                surahNumber = surah.id.toUShort(),
                                reciterId = play.reciter.id,
                                rewayatId = play.stream.id,
                                userRecitationId = null,
                                nowMs = System.currentTimeMillis(),
                            ).also { analyticsEvents?.favoriteToggled(surah.id, play.reciter.id, isAdded = it) }
                        }
                    }
                }
            } else {
                null
            },
            onAddToPlaylist = play?.let {
                { pickerTarget = Triple(surah.id, it.reciter.id, it.stream.id) }
            },
            isDownloaded = data.downloadedRewayatId != null,
            isDownloading = task != null,
            downloadProgress = task?.progress,
            onDownloadOrRemove = if (play != null && (downloads != null || data.downloadedRewayatId != null)) {
                {
                    if (data.downloadedRewayatId != null) {
                        removeTarget = Triple(surah.id, play.reciter.id, data.downloadedRewayatId)
                    } else {
                        val title = surahDisplayName(surah, strings.isRtl)
                        val subtitle = reciterLocalizedName(play.reciter, strings.isRtl)
                        scope.launch(Dispatchers.IO) {
                            runCatching {
                                downloads?.enqueueSurah(
                                    reciterId = play.reciter.id,
                                    rewayatId = play.stream.id,
                                    surah = surah.id,
                                    title = title,
                                    subtitle = subtitle,
                                )
                            }
                        }
                    }
                }
            } else {
                null
            },
            onShare = data.shareUrl?.let { url -> { launchSystemShareText(context, "$shareText\n$url") } },
        )
    }

    pickerTarget?.let { (surahId, reciterId, rewayatId) ->
        PlaylistPickerDialog(
            surahId = surahId,
            reciterId = reciterId,
            rewayatId = rewayatId,
            onDismiss = { pickerTarget = null },
            engine = engine,
        )
    }

    removeTarget?.let { (surahId, reciterId, rewayatId) ->
        CollectionDestructiveDialog(
            title = bayaanString("sheets:downloadOptions.removeTitle"),
            message = bayaanString("sheets:downloadOptions.removeMessage"),
            confirmLabel = bayaanString("common:actions.remove"),
            cancelLabel = bayaanString("common:actions.cancel"),
            onDismiss = { removeTarget = null },
            onConfirm = {
                removeTarget = null
                scope.launch(Dispatchers.IO) {
                    runCatching {
                        engine?.deleteDownloadedSurahAndFiles(
                            reciterId = reciterId,
                            rewayatId = rewayatId,
                            surahNumber = surahId.toUShort(),
                            documentsDir = context.filesDir.absolutePath,
                        )
                    }
                }
            },
        )
    }
}
