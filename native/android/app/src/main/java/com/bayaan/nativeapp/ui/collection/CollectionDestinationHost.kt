package com.bayaan.nativeapp.ui.collection

import android.content.Context
import android.util.Log
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.player.rememberUserDataRevision
import com.bayaan.nativeapp.ui.reciters.PlaylistPickerDialog
import com.bayaan.nativeapp.ui.resilience.NetworkStatusMonitor
import com.bayaan.nativeapp.ui.surahs.SurahInfoSheet
import com.bayaan.nativeapp.ui.surahs.activeSurahBarColors
import com.bayaan.nativeapp.ui.surahs.launchSystemShareText
import com.bayaan.nativeapp.ui.surahs.toAppSurahMeta
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private fun PlayerBridge.loadQueue(queue: PlayableQueue<AudioTrack>) {
    if (queue.tracks.isEmpty()) return
    dispatch(
        AudioCommand.LoadQueue(
            source = AudioSourceKind.MAIN,
            tracks = queue.tracks,
            startIndex = queue.startIndex,
            autoPlay = true,
        ),
    )
}

/** Result of a note write. A failed one is reported by the editor, which stays open. */
private inline fun noteSaved(write: () -> Boolean): Boolean =
    try {
        write()
    } catch (cancel: CancellationException) {
        throw cancel
    } catch (error: Exception) {
        Log.w("CollectionScreen", "Saving a note failed", error)
        false
    }

private const val LOVED_DOWNLOAD_BATCH = "loved"

/** [scope] belongs to the Collection screen: a write must go on after its destination has closed. */
@Composable
internal fun CollectionDestinationHost(
    destination: CollectionDestination,
    state: CollectionUiState,
    scope: CoroutineScope,
    controller: RustCollectionController?,
    playerBridge: PlayerBridge?,
    showBack: Boolean,
    onBack: () -> Unit,
    onNavigate: (CollectionDestination) -> Unit,
    onOpenVerse: (VerseKey) -> Unit,
    onOpenPage: (Int) -> Unit,
    onOpenSavedVerse: (VerseKey, FfiRewayahId?, Int?) -> Unit,
    onOpenReciter: (String) -> Unit,
) {
    val context = LocalContext.current
    val appContext = context.applicationContext
    val strings = LocalBayaanStrings.current
    val engine = remember(controller) { controller?.engineOrNull() }

    val networkMonitor = remember(appContext) { NetworkStatusMonitor(appContext) }
    DisposableEffect(networkMonitor) {
        networkMonitor.start()
        onDispose { networkMonitor.close() }
    }
    val isOffline = !networkMonitor.status.collectAsStateWithLifecycle().value.hasNetwork

    val batches = controller?.downloadBatches
    val runningDownloads = batches?.running?.collectAsStateWithLifecycle()?.value.orEmpty()

    /** Queues in a process scope, so leaving the screen drops nothing and the result is still told. */
    fun download(
        key: String,
        kind: CollectionDownloadKind,
        name: String,
        select: suspend () -> CollectionDownloadSelection,
    ) {
        val downloader = controller ?: return
        downloader.downloadBatches.start(
            key,
            CollectionDownloadRequest(
                kind = kind,
                name = name,
                appContext = appContext,
                strings = strings,
                isOffline = { isDeviceOffline(appContext) },
                select = select,
                enqueue = downloader::enqueueBulkSurahDownloads,
            ),
        )
    }

    fun downloadOne(reciterId: String, rewayatId: String?, surahNumber: Int, surahName: String) {
        download("single:$reciterId:$surahNumber:${rewayatId.orEmpty()}", CollectionDownloadKind.SINGLE, surahName) {
            CollectionDownloadSelection(listOf(Triple(reciterId, rewayatId, surahNumber)))
        }
    }

    fun downloadPlaylist(playlistId: String, items: List<ResolvedPlaylistTrack>?) {
        val name = state.playlists.firstOrNull { it.id == playlistId }?.name.orEmpty()
        download(playlistId, CollectionDownloadKind.PLAYLIST, name) {
            val tracks = items ?: controller?.loadPlaylistTracks(playlistId).orEmpty()
            CollectionDownloadSelection(
                items = tracks
                    .filter { it.isCatalogRecitation && !it.isDownloaded }
                    .map { Triple(it.reciterId, it.rewayatId, it.surahNumber) },
                listIsEmpty = tracks.isEmpty(),
            )
        }
    }

    // Only the track and whether it plays: position updates would redraw every list.
    val played by remember(playerBridge) {
        playerBridge?.uiState
            ?.map { it.currentTrack to it.isActivelyPlaying }
            ?.distinctUntilChanged()
            ?: flowOf<Pair<AudioTrack?, Boolean>>(null to false)
    }.collectAsStateWithLifecycle(initialValue = playedNow(playerBridge))
    val playedSurah = played.first?.surah
    val palette = remember(playedSurah) { activeSurahBarColors(playedSurah ?: 0) }
    val nowPlaying = CollectionNowPlaying(played.first, played.second, palette)

    var pickerTarget by remember { mutableStateOf<CollectionTrackRef?>(null) }
    var infoSurahNumber by rememberSaveable { mutableStateOf<Int?>(null) }
    val trackMenu = CollectionTrackMenuCallbacks(
        onToggleLove = controller?.let { loved ->
            { ref ->
                scope.launch {
                    loved.toggleLovedRecitation(ref.surahNumber, ref.reciterId, ref.rewayatId, ref.uploadId)
                }
            }
        },
        onAddToCollection = engine?.let { { ref -> pickerTarget = ref } },
        onShare = { ref ->
            val surah = state.surahs.firstOrNull { it.id.toInt() == ref.surahNumber }
            val surahName = if (strings.isRtl) surah?.nameArabic else surah?.name
            recitationShareText(strings, state.catalogReciters, ref, surahName.orEmpty())
                ?.let { launchSystemShareText(context, it) }
        },
        onLearnAboutSurah = { number -> infoSurahNumber = number },
    )

    when (destination) {
        CollectionDestination.Hub -> Unit

        CollectionDestination.Bookmarks -> {
            BookmarksScreen(
                state = state,
                showBack = showBack,
                onBack = onBack,
                onOpenVerse = onOpenVerse,
                onOpenPage = onOpenPage,
                onOpenSavedVerse = onOpenSavedVerse,
                onRemoveBookmark = { anchor ->
                    scope.launch { controller?.removeFlatBookmark(anchor) }
                },
                onChangeHighlightColor = { hl, newColor ->
                    scope.launch {
                        controller?.upsertHighlight(
                            surahNumber = hl.surahNumber,
                            ayahNumber = hl.ayahNumber,
                            color = newColor,
                            pageNumber = hl.pageNumber,
                            rewayahId = hl.rewayahId,
                            anchorOverride = hl.verseKey,
                        )
                    }
                },
                onRemoveHighlight = { anchor ->
                    scope.launch { controller?.removeHighlight(anchor) }
                },
                initialTab = BookmarksSectionTab.BOOKMARKS,
            )
        }

        CollectionDestination.Highlights -> {
            BookmarksScreen(
                state = state,
                showBack = showBack,
                onBack = onBack,
                onOpenVerse = onOpenVerse,
                onOpenPage = onOpenPage,
                onOpenSavedVerse = onOpenSavedVerse,
                onRemoveBookmark = { anchor ->
                    scope.launch { controller?.removeFlatBookmark(anchor) }
                },
                onChangeHighlightColor = { hl, newColor ->
                    scope.launch {
                        controller?.upsertHighlight(
                            surahNumber = hl.surahNumber,
                            ayahNumber = hl.ayahNumber,
                            color = newColor,
                            pageNumber = hl.pageNumber,
                            rewayahId = hl.rewayahId,
                            anchorOverride = hl.verseKey,
                        )
                    }
                },
                onRemoveHighlight = { anchor ->
                    scope.launch { controller?.removeHighlight(anchor) }
                },
                initialTab = BookmarksSectionTab.HIGHLIGHTS,
            )
        }

        CollectionDestination.Notes -> {
            NotesScreen(
                state = state,
                showBack = showBack,
                onBack = onBack,
                onOpenVerse = onOpenVerse,
                onOpenSavedVerse = onOpenSavedVerse,
                onCreateNote = { surah, fromAyah, toAyah, text ->
                    noteSaved { controller?.addNoteInActiveRewayah(surah, fromAyah, toAyah, text) != null }
                },
                onUpdateNote = { noteId, text ->
                    noteSaved { controller?.updateNote(noteId, text) == true }
                },
                onDeleteNote = { noteId ->
                    scope.launch { controller?.deleteNote(noteId) }
                },
                ayahCountForSurah = { surah -> controller?.verseUnits(surah)?.maxOfOrNull { it.ayah.toInt() } },
                newNoteVerseText = { surah, fromAyah, toAyah ->
                    controller?.newNotePreview(surah, fromAyah, toAyah).orEmpty()
                },
            )
        }

        CollectionDestination.Playlists -> {
            PlaylistsScreen(
                state = state,
                showBack = showBack,
                onBack = onBack,
                onOpenPlaylist = { id -> onNavigate(CollectionDestination.PlaylistDetail(id)) },
                onCreatePlaylist = { name, colorHex ->
                    scope.launch { controller?.createPlaylist(name, colorHex) }
                },
                onUpdatePlaylist = { id, name, colorHex ->
                    scope.launch { controller?.updatePlaylist(id, name, colorHex) }
                },
                onDeletePlaylist = { id ->
                    scope.launch { controller?.deletePlaylist(id) }
                },
                onDownloadPlaylist = { playlistId -> downloadPlaylist(playlistId, null) },
                pickNextColor = { controller?.pickNextPlaylistColor() ?: CANONICAL_PLAYLIST_COLORS.first() },
                runningDownloads = runningDownloads,
            )
        }

        is CollectionDestination.PlaylistDetail -> {
            var tracks by remember(destination.playlistId) {
                mutableStateOf<List<ResolvedPlaylistTrack>?>(null)
            }
            var reloadNonce by remember(destination.playlistId) { mutableStateOf(0) }

            // The details of a recording in it can change in the full player, which opens above this page.
            val uploadsRevision = rememberUserDataRevision(LocalBayaanRepository.current, FfiUserDataDomain.UPLOADS)

            LaunchedEffect(
                controller, destination.playlistId, state.playlists, state.downloadedSurahs, reloadNonce, uploadsRevision,
            ) {
                tracks = try {
                    controller?.loadPlaylistTracks(destination.playlistId).orEmpty()
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (_: Exception) {
                    tracks.orEmpty()
                }
            }

            PlaylistDetailScreen(
                playlistId = destination.playlistId,
                state = state,
                tracks = tracks.orEmpty(),
                isLoadingTracks = tracks == null,
                showBack = showBack,
                onBack = onBack,
                onPlayTracks = { items, startIndex ->
                    val bridge = playerBridge ?: return@PlaylistDetailScreen
                    scope.launch {
                        val rows = items.map { controller?.buildAudioTrackForPlaylistItem(it) }
                        // Starting the next row would play something the user did not tap.
                        if (rows.getOrNull(startIndex) == null) return@launch
                        bridge.loadQueue(queueFromIndex(rows, startIndex))
                    }
                },
                onPlayAllTracks = { items ->
                    val bridge = playerBridge ?: return@PlaylistDetailScreen
                    scope.launch {
                        val rows = items.map { controller?.buildAudioTrackForPlaylistItem(it) }
                        bridge.loadQueue(queueFromIndex(rows, 0))
                    }
                },
                onShuffleTracks = { items ->
                    val bridge = playerBridge ?: return@PlaylistDetailScreen
                    scope.launch {
                        val audioTracks = items.shuffled()
                            .mapNotNull { controller?.buildAudioTrackForPlaylistItem(it) }
                        if (audioTracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = audioTracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onQueueTrack = { item ->
                    val bridge = playerBridge ?: return@PlaylistDetailScreen
                    scope.launch {
                        val track = controller?.buildAudioTrackForPlaylistItem(item)
                        if (track != null) {
                            bridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                        }
                    }
                },
                onAddTrack = { surahNum, reciterId, rewayatId ->
                    scope.launch {
                        controller?.addTrackToPlaylist(
                            playlistId = destination.playlistId,
                            surahNumber = surahNum,
                            reciterId = reciterId,
                            rewayatId = rewayatId,
                        )
                        reloadNonce++
                    }
                },
                onRemoveTrack = { itemId ->
                    scope.launch {
                        controller?.removePlaylistTrack(itemId)
                        reloadNonce++
                    }
                },
                onReorderTracks = { orderedIds ->
                    scope.launch {
                        controller?.reorderPlaylistTracks(destination.playlistId, orderedIds)
                        reloadNonce++
                    }
                },
                onDownloadTrack = { item ->
                    downloadOne(item.reciterId, item.rewayatId, item.surahNumber, item.surahName)
                },
                onDownloadPlaylist = { items -> downloadPlaylist(destination.playlistId, items) },
                onUpdatePlaylist = { name, colorHex ->
                    scope.launch { controller?.updatePlaylist(destination.playlistId, name, colorHex) }
                },
                onDeletePlaylist = {
                    // Started before leaving, and not to be cut short by it.
                    scope.launch(start = CoroutineStart.UNDISPATCHED) {
                        withContext(NonCancellable) { controller?.deletePlaylist(destination.playlistId) }
                    }
                    onBack()
                },
                nowPlaying = nowPlaying,
                menu = trackMenu,
                runningDownload = runningDownloads[destination.playlistId],
                onOpenReciter = onOpenReciter,
                onRankReciters = { query, candidates ->
                    controller?.rankReciters(query, candidates) ?: candidates
                },
                onRankSurahs = controller?.let { it::rankSurahs },
            )
        }

        CollectionDestination.FavoriteReciters -> {
            FavoriteRecitersScreen(
                state = state,
                showBack = showBack,
                onBack = onBack,
                onOpenReciter = onOpenReciter,
                onRemoveFavoriteReciter = { reciterId ->
                    scope.launch { controller?.removeFavoriteReciter(reciterId) }
                },
                onToggleFavoriteReciter = { reciterId ->
                    scope.launch { controller?.toggleFavoriteReciter(reciterId) }
                },
                onRankReciters = { query, candidates ->
                    controller?.rankReciters(query, candidates) ?: candidates
                },
            )
        }

        CollectionDestination.Loved -> {
            LovedSurahsScreen(
                state = state,
                showBack = showBack,
                onBack = onBack,
                onPlayLovedAt = { items, startIndex ->
                    val bridge = playerBridge ?: return@LovedSurahsScreen
                    scope.launch {
                        val rows = items.map { controller?.buildAudioTrackForLoved(it) }
                        if (rows.getOrNull(startIndex) == null) return@launch
                        bridge.loadQueue(queueFromIndex(rows, startIndex))
                    }
                },
                onPlayAllLoved = { items ->
                    val bridge = playerBridge ?: return@LovedSurahsScreen
                    scope.launch {
                        val rows = items.map { controller?.buildAudioTrackForLoved(it) }
                        bridge.loadQueue(queueFromIndex(rows, 0))
                    }
                },
                onShuffleLoved = { items ->
                    val bridge = playerBridge ?: return@LovedSurahsScreen
                    scope.launch {
                        val tracks = items.shuffled().mapNotNull { controller?.buildAudioTrackForLoved(it) }
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onQueueTrack = { item ->
                    val bridge = playerBridge ?: return@LovedSurahsScreen
                    scope.launch {
                        val track = controller?.buildAudioTrackForLoved(item)
                        if (track != null) {
                            bridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                        }
                    }
                },
                onDownloadTrack = { item ->
                    val rid = item.reciterId ?: return@LovedSurahsScreen
                    downloadOne(rid, item.rewayatId, item.surahNumber, item.surahName)
                },
                onDownloadAllLoved = { items ->
                    download(LOVED_DOWNLOAD_BATCH, CollectionDownloadKind.LOVED, "") {
                        CollectionDownloadSelection(
                            items.mapNotNull { item ->
                                val rid = item.reciterId ?: return@mapNotNull null
                                Triple(rid, item.rewayatId, item.surahNumber)
                            },
                        )
                    }
                },
                onRemoveFromLoved = { item ->
                    scope.launch {
                        controller?.toggleLovedRecitation(
                            surahNumber = item.surahNumber,
                            reciterId = item.reciterId,
                            rewayatId = item.rewayatId,
                            userRecitationId = item.userRecitationId,
                        )
                    }
                },
                onUnloveAll = {
                    scope.launch { controller?.clearAllLovedSurahs() }
                },
                onOpenReciter = onOpenReciter,
                nowPlaying = nowPlaying,
                menu = trackMenu,
                runningDownload = runningDownloads[LOVED_DOWNLOAD_BATCH],
            )
        }

        CollectionDestination.Downloads -> {
            DownloadsScreen(
                state = state,
                showBack = showBack,
                onBack = onBack,
                onPlayAll = {
                    val bridge = playerBridge ?: return@DownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildDownloadsPlayAllTracks().orEmpty()
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onShuffleAll = {
                    val bridge = playerBridge ?: return@DownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildDownloadsShuffleTracks(reciterId = null).orEmpty()
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onPlayReciterAll = { reciterId ->
                    val bridge = playerBridge ?: return@DownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildReciterDownloadsPlayAllTracks(reciterId).orEmpty()
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onPlaySingleDownload = { dl ->
                    val bridge = playerBridge ?: return@DownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildReciterDownloadsTracksFrom(
                            reciterId = dl.reciterId,
                            surahNumber = dl.surahNumber,
                            rewayatId = dl.rewayatId,
                        ).orEmpty()
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onQueueDownload = { dl ->
                    val bridge = playerBridge ?: return@DownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildReciterDownloadsTracksFrom(
                            reciterId = dl.reciterId,
                            surahNumber = dl.surahNumber,
                            rewayatId = dl.rewayatId,
                        ).orEmpty()
                        tracks.firstOrNull()?.let { track ->
                            bridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                        }
                    }
                },
                onOpenReciterDownloads = { reciterId ->
                    onNavigate(CollectionDestination.ReciterDownloads(reciterId))
                },
                onOpenReciter = onOpenReciter,
                onPauseTask = { taskId -> scope.launch { controller?.pauseDownload(taskId) } },
                onResumeTask = { taskId -> scope.launch { controller?.resumeDownload(taskId) } },
                onCancelTask = { taskId -> scope.launch { controller?.cancelDownload(taskId) } },
                onDeleteSingleDownload = { dl ->
                    scope.launch {
                        controller?.deleteDownloadedSurah(dl.reciterId, dl.rewayatId, dl.surahNumber)
                    }
                },
                onDeleteReciterDownloads = { reciterId ->
                    scope.launch { controller?.deleteReciterDownloads(reciterId) }
                },
                onDeleteAllDownloads = {
                    scope.launch { controller?.deleteAllDownloads() }
                },
                nowPlaying = nowPlaying,
                menu = trackMenu,
                lovedTracks = state.lovedTracks,
                isOffline = isOffline,
            )
        }

        is CollectionDestination.ReciterDownloads -> {
            var reciterDownloads by remember(destination.reciterId) {
                mutableStateOf(
                    state.downloadedSurahs
                        .filter { it.reciterId == destination.reciterId }
                        .sortedBy { it.surahNumber },
                )
            }
            LaunchedEffect(controller, destination.reciterId, state.downloadedSurahs) {
                reciterDownloads = try {
                    controller?.loadDownloadsForReciter(destination.reciterId).orEmpty()
                } catch (cancel: CancellationException) {
                    throw cancel
                } catch (_: Exception) {
                    reciterDownloads
                }
            }

            val reciterGroup = state.groupedDownloads
                .filterIsInstance<ResolvedDownloadsRow.ReciterGroup>()
                .firstOrNull { it.reciterId == destination.reciterId }
            val fallbackDownload = reciterDownloads.firstOrNull()
                ?: state.downloadedSurahs.firstOrNull { it.reciterId == destination.reciterId }
            val catalogReciter = state.catalogReciters.firstOrNull { it.id == destination.reciterId }

            // Names the page after its last download has gone, also when the reciter left the catalogue.
            val savedName = remember(engine, destination.reciterId, strings) {
                val isArabic = strings.language == LanguageCode.AR
                runCatching { engine?.reciterDisplayName(destination.reciterId, isArabic) }.getOrNull()
            }
            val reciterName = reciterGroup?.reciterDisplayName
                ?: fallbackDownload?.reciterDisplayName
                ?: savedName?.takeIf { it.isNotBlank() }
                ?: catalogReciter?.name
                ?: strings.get("common:terms.reciter", "Reciter")
            val reciterImageUrl = reciterGroup?.reciterImageUrl
                ?: fallbackDownload?.reciterImageUrl
                ?: catalogReciter?.imageUrl
            val reciterLookupName = reciterGroup?.reciterLookupName
                ?: fallbackDownload?.reciterLookupName
                ?: catalogReciter?.name
            val activeForReciter = remember(state.activeDownloads, destination.reciterId) {
                state.activeDownloads.filter { it.reciterId == destination.reciterId }
            }

            ReciterDownloadsScreen(
                reciterId = destination.reciterId,
                reciterName = reciterName,
                reciterImageUrl = reciterImageUrl,
                reciterLookupName = reciterLookupName,
                downloads = reciterDownloads,
                activeTasksForReciter = activeForReciter,
                showBack = showBack,
                onBack = onBack,
                onPlayAll = {
                    val bridge = playerBridge ?: return@ReciterDownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildReciterDownloadsPlayAllTracks(destination.reciterId).orEmpty()
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onShuffle = {
                    val bridge = playerBridge ?: return@ReciterDownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildDownloadsShuffleTracks(destination.reciterId).orEmpty()
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onPlayFromDownload = { dl ->
                    val bridge = playerBridge ?: return@ReciterDownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildReciterDownloadsTracksFrom(
                            reciterId = dl.reciterId,
                            surahNumber = dl.surahNumber,
                            rewayatId = dl.rewayatId,
                        ).orEmpty()
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = 0,
                                    autoPlay = true,
                                ),
                            )
                        }
                    }
                },
                onQueueDownload = { dl ->
                    val bridge = playerBridge ?: return@ReciterDownloadsScreen
                    scope.launch {
                        val tracks = controller?.buildReciterDownloadsTracksFrom(
                            reciterId = dl.reciterId,
                            surahNumber = dl.surahNumber,
                            rewayatId = dl.rewayatId,
                        ).orEmpty()
                        tracks.firstOrNull()?.let { track ->
                            bridge.dispatch(AudioCommand.AddToQueue(tracks = listOf(track)))
                        }
                    }
                },
                onOpenReciter = { onOpenReciter(destination.reciterId) },
                onPauseTask = { taskId -> scope.launch { controller?.pauseDownload(taskId) } },
                onResumeTask = { taskId -> scope.launch { controller?.resumeDownload(taskId) } },
                onCancelTask = { taskId -> scope.launch { controller?.cancelDownload(taskId) } },
                onDeleteDownload = { dl ->
                    scope.launch {
                        controller?.deleteDownloadedSurah(dl.reciterId, dl.rewayatId, dl.surahNumber)
                    }
                },
                onDeleteAllForReciter = {
                    scope.launch(start = CoroutineStart.UNDISPATCHED) {
                        withContext(NonCancellable) { controller?.deleteReciterDownloads(destination.reciterId) }
                    }
                    onBack()
                },
                nowPlaying = nowPlaying,
                menu = trackMenu,
                lovedTracks = state.lovedTracks,
                isOffline = isOffline,
                surahs = state.surahs,
            )
        }
    }

    pickerTarget?.let { ref ->
        PlaylistPickerDialog(
            surahId = ref.surahNumber,
            reciterId = ref.reciterId.orEmpty(),
            // As in React Native, an upload is stored without a rewayah: its own id names it.
            rewayatId = ref.rewayatId.takeIf { ref.uploadId == null },
            onDismiss = {
                pickerTarget = null
                // Loved can have changed in the sheet.
                controller?.requestRefresh()
            },
            engine = engine,
            userRecitationId = ref.uploadId,
        )
    }

    infoSurahNumber?.let { number ->
        state.surahs.firstOrNull { it.id.toInt() == number }?.let { surah ->
            SurahInfoSheet(surah = surah.toAppSurahMeta(), onDismiss = { infoSurahNumber = null })
        }
    }
}

/** A function of its own: composition must not read a flow's value itself. */
private fun playedNow(bridge: PlayerBridge?): Pair<AudioTrack?, Boolean> =
    bridge?.uiState?.value?.let { it.currentTrack to it.isActivelyPlaying } ?: (null to false)

private fun isDeviceOffline(context: Context): Boolean =
    NetworkStatusMonitor(context).use { monitor ->
        monitor.start()
        !monitor.status.value.hasNetwork
    }
