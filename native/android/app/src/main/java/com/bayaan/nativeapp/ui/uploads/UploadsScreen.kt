package com.bayaan.nativeapp.ui.uploads

import android.content.ActivityNotFoundException
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiShareExtensionPostImportAction
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.i18n.BayaanStrings
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionAdaptiveSheet
import com.bayaan.nativeapp.ui.collection.CollectionHeroHeader
import com.bayaan.nativeapp.ui.collection.CollectionMaxWidthWrapper
import com.bayaan.nativeapp.ui.collection.CollectionOptionAction
import com.bayaan.nativeapp.ui.collection.CollectionOptionsSheet
import com.bayaan.nativeapp.ui.collection.CollectionOptionsTrigger
import com.bayaan.nativeapp.ui.collection.CollectionProfileIconFilled
import com.bayaan.nativeapp.ui.collection.CollectionReciterImage
import com.bayaan.nativeapp.ui.collection.CollectionTopBar
import com.bayaan.nativeapp.ui.collection.parseHexColor
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/** Longest wait for the player to confirm that a deleted upload left the queue. */
private const val QUEUE_REMOVAL_TIMEOUT_MS = 2_000L

/** Pre-hydrated immutable upload row model built strictly off the main thread (`Dispatchers.IO`). */
@Immutable
private data class ResolvedUploadRow(
    val upload: UserUpload,
    val surahName: String?,
    val reciterName: String?,
    val reciterArtworkUrl: String?,
    val isLoved: Boolean,
    val localizedRewayah: String?,
    val reciterLookupName: String? = null,
)

private data class UploadsSnapshot(
    val rows: List<ResolvedUploadRow>,
    val playlists: List<UploadPlaylistSummary>,
)

/**
 * Production Android Uploads screen (`origin/develop/app/(tabs)/(c.collection)/collection/uploads.tsx`
 * parity), backed 100% by Rust `UserDb` (`RustUploadsRepository`) with ZERO `SharedPreferences`
 * and ZERO main-thread SQLite/FFI calls.
 *
 * Preserves the exact call signature consumed by `MainActivity.kt`:
 * `UploadsScreen(playerBridge = ..., onBack = ...)`.
 */
@Composable
fun UploadsScreen(
    playerBridge: PlayerBridge,
    onBack: () -> Unit,
    modifier: Modifier = Modifier,
    repository: UploadsRepository? = null,
    importer: UploadImporter? = null,
    initialOrganizeUploadId: String? = null,
    onNavigateToReciter: ((reciterId: String) -> Unit)? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    val context = LocalContext.current
    val resolvedRepository: UploadsRepository? = remember(context, repository) {
        repository ?: runCatching {
            val engine = (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
            if (engine != null) RustUploadsRepository(engine, context.filesDir) else null
        }.getOrNull()
    }
    val resolvedImporter: UploadImporter? = remember(context, resolvedRepository, importer) {
        importer ?: resolvedRepository?.let { UploadImporter(context, it) }
    }

    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors
    val type = Bayaan.type
    val bottomChromePadding = LocalFloatingChromeBottomPadding.current
    val playerState by playerBridge.uiState.collectAsState()
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val isArabic = strings.isRtl

    var rows by remember(resolvedRepository) { mutableStateOf<List<ResolvedUploadRow>>(emptyList()) }
    var playlists by remember(resolvedRepository) { mutableStateOf<List<UploadPlaylistSummary>>(emptyList()) }
    var isImporting by remember { mutableStateOf(false) }
    var newlyImported by remember { mutableStateOf<ImportResult.Success?>(null) }
    var organizingUpload by remember { mutableStateOf<UserUpload?>(null) }
    var organizeError by remember(organizingUpload?.id) { mutableStateOf<String?>(null) }
    var isSavingDetails by remember { mutableStateOf(false) }
    var playlistTargetUpload by remember { mutableStateOf<UserUpload?>(null) }
    var deletingRow by remember { mutableStateOf<ResolvedUploadRow?>(null) }
    var showRemoveAllDialog by remember { mutableStateOf(false) }

    suspend fun loadSnapshotOffMain(repo: UploadsRepository): UploadsSnapshot = withContext(ioDispatcher) {
        val rawUploads = runCatching { repo.listUploads() }.getOrDefault(emptyList())
        val customById = runCatching { repo.listCustomReciters() }
            .getOrDefault(emptyList())
            .associateBy { it.id }
        val lovedIds = runCatching { repo.lovedUploadIds() }.getOrDefault(emptySet())
        val canonicalRewayat = runCatching { repo.canonicalRewayatOptions() }.getOrDefault(emptyList())
        val loadedPlaylists = runCatching { repo.listPlaylists() }.getOrDefault(emptyList())

        val catalogCache = mutableMapOf<String, CatalogReciterSummary?>()
        val surahCache = mutableMapOf<Int, String?>()

        val hydrated = rawUploads.map { upload ->
            val surahName = upload.surahNumber?.let { num ->
                surahCache.getOrPut(num) {
                    repo.surahById(num)?.let { meta ->
                        if (isArabic) meta.nameArabic.ifBlank { meta.name } else meta.name
                    }
                }
            }
            val (reciterName, reciterArt, reciterLookup) = when {
                !upload.customReciterId.isNullOrBlank() -> {
                    val custom = customById[upload.customReciterId]
                    Triple(custom?.name, custom?.imageUri, null)
                }
                !upload.reciterId.isNullOrBlank() -> {
                    val catalog = catalogCache.getOrPut(upload.reciterId) {
                        repo.catalogReciterById(upload.reciterId)
                    }
                    Triple(catalog?.localizedName(isArabic), catalog?.imageUrl, catalog?.name)
                }
                else -> Triple(null, null, null)
            }
            val localizedRewayah = upload.rewayah?.trim()?.takeIf { it.isNotEmpty() }?.let { raw ->
                canonicalRewayat.firstOrNull { opt ->
                    opt.canonicalApiName.equals(raw, ignoreCase = true) ||
                        opt.displayNameEn.equals(raw, ignoreCase = true) ||
                        opt.id.equals(raw, ignoreCase = true)
                }?.localizedLabel(isArabic) ?: raw
            }
            ResolvedUploadRow(
                upload = upload,
                surahName = surahName,
                reciterName = reciterName,
                reciterArtworkUrl = reciterArt,
                isLoved = upload.id in lovedIds,
                localizedRewayah = localizedRewayah,
                reciterLookupName = reciterLookup,
            )
        }
        UploadsSnapshot(rows = hydrated, playlists = loadedPlaylists)
    }

    suspend fun reloadRows() {
        val repo = resolvedRepository ?: return
        val snapshot = loadSnapshotOffMain(repo)
        withContext(Dispatchers.Main.immediate) {
            rows = snapshot.rows
            playlists = snapshot.playlists
        }
    }

    val unexpectedErrorMessage =
        strings.get("content:errors.unexpected", "An unexpected error occurred. Please try again.")

    /**
     * Launches [block]; an exception shows the generic error message instead of crashing the app.
     * [onFailure] returns true when it has already shown the error itself.
     */
    fun launchGuarded(onFailure: () -> Boolean = { false }, block: suspend () -> Unit) {
        scope.launch {
            try {
                block()
            } catch (cancel: CancellationException) {
                throw cancel
            } catch (_: Exception) {
                if (!onFailure()) snackbar.showSnackbar(unexpectedErrorMessage)
            }
        }
    }

    // Background 7-day orphan check + initial Share-In organize handoff + full snapshot hydration
    LaunchedEffect(resolvedRepository, initialOrganizeUploadId, isArabic) {
        val repo = resolvedRepository ?: return@LaunchedEffect
        val (snapshot, targetOrganize) = withContext(ioDispatcher) {
            runCatching { repo.runOrphanCheckIfDue() }
            val loaded = loadSnapshotOffMain(repo)
            val target = initialOrganizeUploadId?.takeIf { it.isNotBlank() }?.let { id ->
                loaded.rows.firstOrNull { it.upload.id == id }?.upload ?: runCatching { repo.getUpload(id) }.getOrNull()
            }
            loaded to target
        }
        withContext(Dispatchers.Main.immediate) {
            rows = snapshot.rows
            playlists = snapshot.playlists
            if (targetOrganize != null) {
                organizingUpload = targetOrganize
            }
        }
    }

    // Multi-file SAF picker (`OpenMultipleDocuments`) routed strictly through Rust `postImportAction`
    val safPicker = rememberLauncherForActivityResult(
        contract = ActivityResultContracts.OpenMultipleDocuments(),
    ) { uris: List<Uri> ->
        val imp = resolvedImporter
        val repo = resolvedRepository
        if (uris.isEmpty() || imp == null || repo == null) {
            isImporting = false
            return@rememberLauncherForActivityResult
        }
        launchGuarded(
            onFailure = {
                isImporting = false
                false
            },
        ) {
            isImporting = true
            val (batch, action, snapshot) = withContext(ioDispatcher) {
                val res = imp.importUris(uris)
                val ids = res.imported.map { it.upload.id }
                val nextAction = if (ids.isNotEmpty()) {
                    repo.postImportAction(ids)
                } else {
                    FfiShareExtensionPostImportAction.None
                }
                Triple(res, nextAction, loadSnapshotOffMain(repo))
            }
            withContext(Dispatchers.Main.immediate) {
                rows = snapshot.rows
                playlists = snapshot.playlists
                isImporting = false
                when (action) {
                    is FfiShareExtensionPostImportAction.OpenOrganizeSheet -> {
                        newlyImported = batch.imported.firstOrNull { it.upload.id == action.uploadId }
                            ?: batch.imported.firstOrNull()
                    }
                    is FfiShareExtensionPostImportAction.NavigateToUploadsList -> {
                        val count = action.importedCount.toLong()
                        val msg = strings.plural(
                            key = "common:app.filesImported",
                            count = count,
                            params = mapOf("count" to strings.formatNumber(count)),
                            fallback = strings.get("common:app.fileImported", "File imported"),
                        )
                        val suffix = if (batch.hasLargeFileWarning) {
                            val mb = strings.format(
                                key = "content:units.mb",
                                params = mapOf("value" to strings.formatNumber(100)),
                                fallback = "100 MB",
                            )
                            " (>$mb)"
                        } else {
                            ""
                        }
                        snackbar.showSnackbar("$msg$suffix")
                    }
                    FfiShareExtensionPostImportAction.None -> {
                        val failure = batch.failures.firstOrNull()
                        if (failure != null) {
                            snackbar.showSnackbar(strings.get(failure.reasonKey, unexpectedErrorMessage))
                        }
                    }
                }
            }
        }
    }

    fun openPicker() {
        if (isImporting) return
        try {
            safPicker.launch(arrayOf("audio/*"))
        } catch (_: ActivityNotFoundException) {
            scope.launch { snackbar.showSnackbar(unexpectedErrorMessage) }
        }
    }

    val unknownReciterLabel = strings.get("content:uploads.unknownReciter", "Unknown")

    fun buildTrack(row: ResolvedUploadRow): AudioTrack? {
        val repo = resolvedRepository ?: return null
        val upload = row.upload
        val title = upload.displayTitle(row.surahName)
        val artist = row.reciterName ?: unknownReciterLabel
        val subtitle = upload.category?.let { strings.get(it.uploadsChipKey, it.name) }
            ?: row.localizedRewayah
            ?: strings.get("sheets:uploads.uploadedAudio", "Uploaded Audio")
        return upload.toAudioTrack(
            filesDir = repo.filesDir,
            resolvedTitle = title,
            resolvedSubtitle = subtitle,
            resolvedArtist = artist,
            artworkUrl = row.reciterArtworkUrl,
        )
    }

    fun playUploads(ordered: List<ResolvedUploadRow>, startIndex: Int) {
        val tracks = ordered.mapNotNull(::buildTrack)
        if (tracks.isEmpty()) return
        val safeIdx = startIndex.coerceIn(0, tracks.lastIndex)
        playerBridge.dispatch(
            AudioCommand.LoadQueue(
                source = AudioSourceKind.MAIN,
                tracks = tracks,
                startIndex = safeIdx,
                autoPlay = true,
            ),
        )
        val startedRow = ordered.getOrNull(safeIdx)
        val startedTrack = tracks.getOrNull(safeIdx)
        val repo = resolvedRepository
        if (startedRow != null && startedTrack != null && repo != null) {
            scope.launch(ioDispatcher) {
                repo.recordUploadPlayback(
                    upload = startedRow.upload,
                    resolvedTitle = startedTrack.title,
                    resolvedArtist = startedTrack.artist,
                )
            }
        }
    }

    fun addUploadToQueue(row: ResolvedUploadRow) {
        val track = buildTrack(row) ?: return
        val state = playerBridge.uiState.value
        if (state.queue.isEmpty()) {
            playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(track),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
        } else {
            playerBridge.dispatch(
                AudioCommand.AddToQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(track),
                ),
            )
        }
    }

    /**
     * Takes uploads that are about to be deleted out of the play queue. The player moves on to the next
     * track, or stops when nothing is left. Commands run asynchronously and in no guaranteed order, so
     * each removal is confirmed before the next index is computed from the fresh queue.
     */
    suspend fun removeFromPlayQueue(uploadIds: Set<String>) {
        while (true) {
            val state = playerBridge.uiState.value
            // Queue commands act on the active source: never touch the queue of another one.
            if (state.activeSource != AudioSourceKind.MAIN) return
            val indices = queueIndicesToRemove(state.queue, state.queueIndex, uploadIds)
            if (indices.isEmpty()) return
            playerBridge.dispatch(
                if (indices.size == state.queue.size) {
                    AudioCommand.ClearQueue(AudioSourceKind.MAIN)
                } else {
                    AudioCommand.RemoveQueueItem(indices.first())
                },
            )
            withTimeoutOrNull(QUEUE_REMOVAL_TIMEOUT_MS) {
                playerBridge.uiState.first { it.queue.size < state.queue.size }
            } ?: return
        }
    }

    /**
     * Deletes uploads with [delete] and reloads the list, also when it fails. A confirmed deletion is
     * finished even if the user leaves the screen while the play queue is still being cleaned.
     */
    fun deleteUploads(uploadIds: Set<String>, delete: () -> Unit) {
        launchGuarded {
            try {
                withContext(NonCancellable) {
                    removeFromPlayQueue(uploadIds)
                    withContext(ioDispatcher) { delete() }
                }
            } finally {
                reloadRows()
            }
        }
    }

    val listState = rememberLazyListState()
    val headerTitleAlpha by remember(rows.isEmpty()) {
        derivedStateOf {
            if (rows.isEmpty()) {
                1f
            } else if (listState.firstVisibleItemIndex > 0) {
                1f
            } else {
                ((listState.firstVisibleItemScrollOffset - 80f) / 40f).coerceIn(0f, 1f)
            }
        }
    }

    val uploadsTitle = strings.get("common:terms.uploads", "Uploads")
    val uploadsSubtitle = strings.plural(
        key = "collection:uploadsScreen.recitationsCount",
        count = rows.size.toLong(),
        params = mapOf("count" to strings.formatNumber(rows.size)),
    )

    val headerOptions = listOf(
        CollectionOptionAction(
            label = strings.get("collection:uploadsScreen.removeAll", "Remove All Uploads"),
            icon = BayaanIcon.Trash,
            destructive = true,
            enabled = rows.isNotEmpty(),
            onClick = { showRemoveAllDialog = true },
        ),
    )

    Scaffold(
        modifier = modifier.fillMaxSize(),
        containerColor = colors.background,
        contentWindowInsets = WindowInsets(0, 0, 0, 0),
        snackbarHost = {
            SnackbarHost(
                hostState = snackbar,
                modifier = Modifier.padding(bottom = bottomChromePadding),
            )
        },
    ) { innerPadding ->
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(colors.background)
                .padding(innerPadding),
        ) {
            CollectionMaxWidthWrapper(modifier = Modifier.fillMaxSize()) {
                if (rows.isEmpty()) {
                    EmptyUploadsState(
                        isImporting = isImporting,
                        strings = strings,
                        onAddRecitation = ::openPicker,
                        modifier = Modifier
                            .fillMaxSize()
                            .padding(bottom = bottomChromePadding),
                    )
                } else {
                    LazyColumn(
                        state = listState,
                        modifier = Modifier.fillMaxSize(),
                        contentPadding = PaddingValues(bottom = bottomChromePadding + 32.dp),
                    ) {
                        // Concentric monochrome Microphone hero + forced-LTR [•••] [Play] [Shuffle]
                        item(key = "uploads_hero") {
                            CollectionHeroHeader(
                                title = uploadsTitle,
                                subtitle = uploadsSubtitle,
                                icon = {
                                    BayaanIconImage(
                                        icon = BayaanIcon.Microphone,
                                        contentDescription = null,
                                        tint = colors.text,
                                        modifier = Modifier.size(30.dp),
                                    )
                                },
                                showPlaybackActions = true,
                                playbackEnabled = rows.isNotEmpty(),
                                onPlayAll = { playUploads(rows, 0) },
                                onShuffle = { playUploads(rows.shuffled(), 0) },
                                optionsTitle = uploadsTitle,
                                optionsSubtitle = uploadsSubtitle,
                                optionsActions = headerOptions,
                            )
                        }

                        // Neutral borderless "+ Add Recitation" bar (`uploads.tsx:addBar`)
                        item(key = "uploads_add_bar") {
                            AddRecitationBar(
                                isImporting = isImporting,
                                strings = strings,
                                onClick = ::openPicker,
                            )
                        }

                        // Flat borderless Uploaded Recitations List (`uploads.tsx:renderUploadItem`)
                        itemsIndexed(rows, key = { _, item -> item.upload.id }) { index, row ->
                            val upload = row.upload
                            val isActiveTrack =
                                UserUpload.isTrackFor(playerState.currentTrack?.id, upload.id)
                            val rowTitle = formatUploadRowTitle(row, strings)
                            val rowSubtitle = row.reciterName
                                ?: strings.get("collection:uploadsScreen.untagged", "Untagged")

                            // Loved and playlist rows need a surah and a catalogue reciter
                            // (`uploadOptions.tsx`). An upload saved earlier can still be unloved.
                            val canCollect = upload.surahNumber in 1..114 && !upload.reciterId.isNullOrBlank()

                            val rowActions = buildList {
                                add(
                                    CollectionOptionAction(
                                        label = strings.get("sheets:options.playNow", "Play Now"),
                                        icon = BayaanIcon.Play,
                                        onClick = { playUploads(rows, index) },
                                    ),
                                )
                                add(
                                    CollectionOptionAction(
                                        label = strings.get("sheets:options.addToQueue", "Add to Queue"),
                                        icon = BayaanIcon.Queue,
                                        onClick = { addUploadToQueue(row) },
                                    ),
                                )
                                if (canCollect || row.isLoved) {
                                    add(
                                        CollectionOptionAction(
                                            label = if (row.isLoved) {
                                                strings.get("sheets:options.removeFromLoved", "Remove from Loved")
                                            } else {
                                                strings.get("sheets:options.addToLoved", "Add to Loved")
                                            },
                                            icon = BayaanIcon.Heart,
                                            onClick = {
                                                val repo = resolvedRepository ?: return@CollectionOptionAction
                                                launchGuarded {
                                                    withContext(ioDispatcher) { repo.toggleLovedUpload(upload) }
                                                    reloadRows()
                                                }
                                            },
                                        ),
                                    )
                                }
                                if (canCollect) {
                                    add(
                                        CollectionOptionAction(
                                            label = strings.get("sheets:options.addToCollection", "Add to Collection"),
                                            icon = BayaanIcon.Playlist,
                                            onClick = { playlistTargetUpload = upload },
                                        ),
                                    )
                                }
                                add(
                                    CollectionOptionAction(
                                        label = strings.get("sheets:options.editDetails", "Edit Details"),
                                        icon = BayaanIcon.Settings,
                                        onClick = { organizingUpload = upload },
                                    ),
                                )
                                if (upload.reciterId != null && onNavigateToReciter != null) {
                                    add(
                                        CollectionOptionAction(
                                            label = strings.get("sheets:options.goToReciter", "Go to Reciter"),
                                            vectorIcon = CollectionProfileIconFilled,
                                            onClick = { onNavigateToReciter(upload.reciterId) },
                                        ),
                                    )
                                }
                                add(
                                    CollectionOptionAction(
                                        label = strings.get("common:actions.delete", "Delete"),
                                        icon = BayaanIcon.Trash,
                                        destructive = true,
                                        onClick = { deletingRow = row },
                                    ),
                                )
                            }

                            UploadListRow(
                                row = row,
                                formattedTitle = rowTitle,
                                subtitle = rowSubtitle,
                                isActiveTrack = isActiveTrack,
                                strings = strings,
                                optionsActions = rowActions,
                                onClick = { playUploads(rows, index) },
                            )
                        }
                    }
                }
            }

            // Overlaid sticky top bar (`CollectionStickyHeader.tsx`: bare RTL-mirrored back arrow,
            // centered 17sp Bold title fading in over scroll [80..120], always visible when empty).
            CollectionTopBar(
                title = uploadsTitle,
                showBack = true,
                onBack = onBack,
                titleAlpha = headerTitleAlpha,
                showDivider = rows.isNotEmpty(),
                modifier = Modifier.align(Alignment.TopCenter),
            )
        }
    }

    // Add Upload to Playlist / Collection Sheet
    val playlistUpload = playlistTargetUpload
    if (playlistUpload != null && resolvedRepository != null) {
        AddUploadToPlaylistSheet(
            playlists = playlists,
            strings = strings,
            onDismiss = { playlistTargetUpload = null },
            onSelectPlaylist = { playlist ->
                playlistTargetUpload = null
                launchGuarded {
                    val added = withContext(ioDispatcher) {
                        resolvedRepository.addUploadToPlaylist(playlist.id, playlistUpload)
                    }
                    val updated = loadSnapshotOffMain(resolvedRepository)
                    withContext(Dispatchers.Main.immediate) {
                        rows = updated.rows
                        playlists = updated.playlists
                        if (!added) {
                            snackbar.showSnackbar(
                                strings.get("sheets:selectPlaylist.addFailed", "Failed to add surah to playlist"),
                            )
                        }
                    }
                }
            },
            onCreateAndAdd = { name ->
                playlistTargetUpload = null
                launchGuarded {
                    val ok = withContext(ioDispatcher) {
                        val created = resolvedRepository.createPlaylist(name)
                        if (created != null) {
                            resolvedRepository.addUploadToPlaylist(created.id, playlistUpload)
                        } else {
                            false
                        }
                    }
                    val updated = loadSnapshotOffMain(resolvedRepository)
                    withContext(Dispatchers.Main.immediate) {
                        rows = updated.rows
                        playlists = updated.playlists
                        if (!ok) {
                            snackbar.showSnackbar(
                                strings.get("sheets:selectPlaylist.createFailed", "Failed to create playlist"),
                            )
                        }
                    }
                }
            },
        )
    }

    // Organize / Edit Details Sheet (with wired Delete Recitation action)
    val toOrganize = organizingUpload
    if (toOrganize != null && resolvedRepository != null) {
        val matchingRow = rows.firstOrNull { it.upload.id == toOrganize.id }
        OrganizeRecitationSheet(
            upload = toOrganize,
            repository = resolvedRepository,
            onDismiss = { organizingUpload = null },
            onSave = onSave@{ draft ->
                // The sheet stays open while saving: a second tap must not save (and create a new
                // custom reciter) twice.
                if (isSavingDetails) return@onSave
                isSavingDetails = true
                organizeError = null
                launchGuarded(
                    onFailure = {
                        // The snackbar is hidden behind the sheet, so an open sheet shows the error itself.
                        val sheetIsOpen = organizingUpload?.id == toOrganize.id
                        if (sheetIsOpen) organizeError = unexpectedErrorMessage
                        sheetIsOpen
                    },
                ) {
                    try {
                        withContext(ioDispatcher) {
                            resolvedRepository.organizeUpload(toOrganize.id, draft)
                        }
                    } finally {
                        isSavingDetails = false
                    }
                    if (organizingUpload?.id == toOrganize.id) organizingUpload = null
                    reloadRows()
                }
            },
            onDelete = {
                organizingUpload = null
                deletingRow = matchingRow ?: ResolvedUploadRow(
                    upload = toOrganize,
                    surahName = null,
                    reciterName = null,
                    reciterArtworkUrl = null,
                    isLoved = false,
                    localizedRewayah = toOrganize.rewayah,
                )
            },
            ioDispatcher = ioDispatcher,
            errorMessage = organizeError,
        )
    }

    // Post-Import Prompt (`content:importAudio.fileImported` -> "Edit Details" / "Done")
    val importedSuccess = newlyImported
    if (importedSuccess != null) {
        AlertDialog(
            onDismissRequest = { newlyImported = null },
            containerColor = colors.background,
            titleContentColor = colors.text,
            textContentColor = colors.textSecondary,
            title = {
                Text(
                    text = strings.get("content:importAudio.fileImported", "File Imported"),
                    style = type.style(18f, FontWeight.Bold),
                )
            },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        text = importedSuccess.upload.originalFilename,
                        style = type.style(14f),
                    )
                    if (importedSuccess.largeFileWarning) {
                        val sizeBadge = strings.format(
                            key = "content:units.mb",
                            params = mapOf("value" to strings.formatNumber(100)),
                            fallback = "100 MB",
                        )
                        Text(
                            text = ">$sizeBadge",
                            style = type.style(12f, FontWeight.Medium),
                            color = colors.textSecondary,
                        )
                    }
                }
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        val target = importedSuccess.upload
                        newlyImported = null
                        organizingUpload = target
                    },
                ) {
                    Text(
                        text = strings.get("content:importAudio.editDetails", "Edit Details"),
                        style = type.style(14f, FontWeight.Bold),
                        color = colors.text,
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { newlyImported = null }) {
                    Text(
                        text = strings.get("common:actions.done", "Done"),
                        style = type.style(14f, FontWeight.Medium),
                        color = colors.textSecondary,
                    )
                }
            },
        )
    }

    // Delete Single Upload Confirmation
    val toDelete = deletingRow
    if (toDelete != null && resolvedImporter != null) {
        val deleteTitle = toDelete.upload.displayTitle(toDelete.surahName)
        AlertDialog(
            onDismissRequest = { deletingRow = null },
            containerColor = colors.background,
            titleContentColor = colors.text,
            textContentColor = colors.textSecondary,
            title = {
                Text(
                    text = strings.get("sheets:uploads.deleteTitle", "Delete Recitation"),
                    style = type.style(18f, FontWeight.Bold),
                )
            },
            text = {
                Text(
                    text = strings.format(
                        key = "sheets:uploads.deleteMessage",
                        params = mapOf("title" to deleteTitle),
                        fallback = "Are you sure you want to delete \"$deleteTitle\"?",
                    ),
                    style = type.style(14f),
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        deletingRow = null
                        deleteUploads(
                            uploadIds = setOf(toDelete.upload.id),
                            delete = { resolvedImporter.delete(toDelete.upload.id) },
                        )
                    },
                ) {
                    Text(
                        text = strings.get("common:actions.delete", "Delete"),
                        style = type.style(14f, FontWeight.Bold),
                        color = colors.error,
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { deletingRow = null }) {
                    Text(
                        text = strings.get("common:actions.cancel", "Cancel"),
                        style = type.style(14f, FontWeight.Medium),
                        color = colors.textSecondary,
                    )
                }
            },
        )
    }

    // Remove All Uploads Confirmation
    if (showRemoveAllDialog && resolvedImporter != null) {
        AlertDialog(
            onDismissRequest = { showRemoveAllDialog = false },
            containerColor = colors.background,
            titleContentColor = colors.text,
            textContentColor = colors.textSecondary,
            title = {
                Text(
                    text = strings.get("collection:uploadsScreen.removeAllTitle", "Remove All Uploads?"),
                    style = type.style(18f, FontWeight.Bold),
                )
            },
            text = {
                Text(
                    text = strings.get(
                        "collection:uploadsScreen.removeAllConfirm",
                        "This permanently deletes all your imported recitations from this device. This can't be undone.",
                    ),
                    style = type.style(14f),
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showRemoveAllDialog = false
                        deleteUploads(
                            uploadIds = rows.mapTo(HashSet()) { it.upload.id },
                            delete = { resolvedImporter.deleteAll() },
                        )
                    },
                ) {
                    Text(
                        text = strings.get("common:actions.delete", "Delete"),
                        style = type.style(14f, FontWeight.Bold),
                        color = colors.error,
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = { showRemoveAllDialog = false }) {
                    Text(
                        text = strings.get("common:actions.cancel", "Cancel"),
                        style = type.style(14f, FontWeight.Medium),
                        color = colors.textSecondary,
                    )
                }
            },
        )
    }
}

private fun formatUploadRowTitle(row: ResolvedUploadRow, strings: BayaanStrings): String {
    val upload = row.upload
    val surahNum = upload.surahNumber
    if (surahNum != null && !row.surahName.isNullOrBlank()) {
        return "${strings.formatNumber(surahNum)}. ${row.surahName}"
    }
    return upload.displayTitle(row.surahName)
}

@Composable
private fun EmptyUploadsState(
    isImporting: Boolean,
    strings: BayaanStrings,
    onAddRecitation: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(12.dp)

    Column(
        modifier = modifier.padding(start = 32.dp, end = 32.dp, bottom = 60.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center,
    ) {
        BayaanIconImage(
            icon = BayaanIcon.Microphone,
            contentDescription = null,
            tint = colors.textSecondary,
            modifier = Modifier.size(48.dp),
        )
        Spacer(Modifier.height(16.dp))
        Text(
            text = strings.get("collection:collectionScreen.empty.uploads", "No uploads yet"),
            style = type.style(17f, FontWeight.Bold),
            color = colors.text,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(8.dp))
        Text(
            text = strings.get(
                "collection:uploadsScreen.emptySubtitle",
                "Upload recitations to see them here",
            ),
            style = type.style(13f, FontWeight.Normal),
            color = colors.textSecondary,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(20.dp))
        Row(
            modifier = Modifier
                .clip(shape)
                .background(colors.text(0.06f), shape)
                .clickable(enabled = !isImporting, role = Role.Button, onClick = onAddRecitation)
                .padding(horizontal = 32.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            if (isImporting) {
                CircularProgressIndicator(
                    color = colors.textSecondary,
                    strokeWidth = 2.dp,
                    modifier = Modifier.size(16.dp),
                )
            } else {
                BayaanIconImage(
                    icon = BayaanIcon.Plus,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(16.dp),
                )
            }
            Text(
                text = if (isImporting) {
                    strings.get("collection:uploadsScreen.opening", "Opening...")
                } else {
                    strings.get("collection:uploadsScreen.addRecitation", "Add Recitation")
                },
                style = type.style(13f, FontWeight.SemiBold),
                color = colors.textSecondary,
            )
        }
    }
}

@Composable
private fun AddRecitationBar(
    isImporting: Boolean,
    strings: BayaanStrings,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val shape = RoundedCornerShape(12.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .clip(shape)
            .background(colors.text(0.06f), shape)
            .clickable(enabled = !isImporting, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
    ) {
        if (isImporting) {
            CircularProgressIndicator(
                color = colors.textSecondary,
                strokeWidth = 2.dp,
                modifier = Modifier.size(16.dp),
            )
        } else {
            BayaanIconImage(
                icon = BayaanIcon.Plus,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(16.dp),
            )
        }
        Text(
            text = if (isImporting) {
                strings.get("collection:uploadsScreen.opening", "Opening...")
            } else {
                strings.get("collection:uploadsScreen.addRecitation", "Add Recitation")
            },
            style = type.style(13f, FontWeight.SemiBold),
            color = colors.textSecondary,
        )
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun UploadListRow(
    row: ResolvedUploadRow,
    formattedTitle: String,
    subtitle: String,
    isActiveTrack: Boolean,
    strings: BayaanStrings,
    optionsActions: List<CollectionOptionAction>,
    onClick: () -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    val haptics = LocalHapticFeedback.current
    val upload = row.upload
    var showLongPressSheet by remember { mutableStateOf(false) }

    val inlineBadges = remember(upload, strings.language) {
        buildList {
            if (upload.startVerse != null) {
                val badge = if (upload.endVerse != null && upload.endVerse > upload.startVerse) {
                    "${strings.formatNumber(upload.startVerse)}-${strings.formatNumber(upload.endVerse)}"
                } else {
                    val vStart = strings.formatNumber(upload.startVerse)
                    strings.format(
                        key = "collection:uploadsScreen.verseShort",
                        params = mapOf("verse" to vStart),
                        fallback = "v$vStart",
                    )
                }
                add(badge)
            }
            upload.recordingType?.let { rec ->
                add(strings.get(rec.badgeKey, rec.name))
            }
            if (upload.uploadType == UploadType.OTHER) {
                upload.category?.let { cat ->
                    add(strings.get(cat.uploadsChipKey, cat.name))
                }
            }
        }
    }

    val tertiaryLine = remember(upload, row.localizedRewayah, strings.language) {
        if (upload.uploadType == UploadType.SURAH || upload.surahNumber != null) {
            buildList {
                row.localizedRewayah?.takeIf { it.isNotBlank() }?.let(::add)
                upload.style?.trim()?.takeIf { it.isNotEmpty() }?.let { rawStyle ->
                    val styleOption = UploadRecitationStyle.fromId(rawStyle)
                    add(if (styleOption != null) strings.get(styleOption.i18nKey, rawStyle) else rawStyle)
                }
            }.joinToString(" · ").takeIf { it.isNotBlank() }
        } else {
            null
        }
    }

    Row(
        modifier = Modifier
            .fillMaxWidth()
            .background(if (isActiveTrack) colors.text(0.04f) else colors.background)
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
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (upload.reciterId != null) {
            CollectionReciterImage(
                imageUrl = row.reciterArtworkUrl,
                contentDescription = subtitle,
                size = 44.dp,
                cornerRadius = 10.dp,
                iconSize = 18.dp,
                reciterLookupName = row.reciterLookupName,
            )
        } else {
            Box(
                modifier = Modifier
                    .size(44.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(colors.text(0.06f)),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = FeatherMusicIcon,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier.size(18.dp),
                )
            }
        }

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(2.dp),
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                Text(
                    text = formattedTitle,
                    style = type.style(13f, FontWeight.Bold),
                    color = colors.text,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                for (badge in inlineBadges) {
                    UploadTagBadge(text = badge)
                }
            }

            Text(
                text = subtitle,
                style = type.style(11f, FontWeight.Medium),
                color = colors.textSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )

            if (!tertiaryLine.isNullOrBlank()) {
                Text(
                    text = tertiaryLine,
                    style = type.style(10f, FontWeight.Normal),
                    color = colors.textSecondary,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }

        CollectionOptionsTrigger(
            title = formattedTitle,
            subtitle = subtitle,
            actions = optionsActions,
            iconTint = colors.text,
            iconSize = 18.dp,
            contentDescription = strings.get("player:a11y.moreOptions", "More options"),
        )
    }

    if (showLongPressSheet) {
        CollectionOptionsSheet(
            title = formattedTitle,
            subtitle = subtitle,
            actions = optionsActions,
            onDismiss = { showLongPressSheet = false },
        )
    }
}

@Composable
private fun UploadTagBadge(text: String) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    Box(
        modifier = Modifier
            .clip(RoundedCornerShape(4.dp))
            .background(colors.text(0.06f))
            .padding(horizontal = 6.dp, vertical = 1.dp),
    ) {
        Text(
            text = text,
            style = type.style(9f, FontWeight.SemiBold),
            color = colors.textSecondary,
            maxLines = 1,
        )
    }
}

@Composable
private fun AddUploadToPlaylistSheet(
    playlists: List<UploadPlaylistSummary>,
    strings: BayaanStrings,
    onDismiss: () -> Unit,
    onSelectPlaylist: (UploadPlaylistSummary) -> Unit,
    onCreateAndAdd: (String) -> Unit,
) {
    val colors = Bayaan.colors
    val type = Bayaan.type
    var newName by remember { mutableStateOf("") }

    CollectionAdaptiveSheet(
        onDismiss = onDismiss,
        title = strings.get("sheets:selectPlaylist.yourPlaylists", "Your Playlists"),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            OutlinedTextField(
                value = newName,
                onValueChange = { if (it.length <= 50) newName = it },
                singleLine = true,
                placeholder = {
                    Text(
                        text = strings.get("sheets:createPlaylist.namePlaceholder", "e.g., Morning Recitations"),
                        style = type.style(13f),
                    )
                },
                shape = RoundedCornerShape(10.dp),
                modifier = Modifier.weight(1f),
            )
            Button(
                enabled = newName.trim().isNotEmpty(),
                shape = RoundedCornerShape(10.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.text,
                    contentColor = colors.background,
                    disabledContainerColor = colors.text(0.12f),
                    disabledContentColor = colors.textSecondary,
                ),
                onClick = { onCreateAndAdd(newName.trim()) },
            ) {
                Text(
                    text = strings.get("common:actions.create", "Create"),
                    style = type.style(13f, FontWeight.SemiBold),
                )
            }
        }

        Spacer(Modifier.height(12.dp))

        if (playlists.isEmpty()) {
            Text(
                text = strings.get(
                    "sheets:selectPlaylist.empty",
                    "No playlists yet. Create your first playlist above!",
                ),
                style = type.style(13f),
                color = colors.textSecondary,
                textAlign = TextAlign.Center,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(vertical = 20.dp),
            )
        } else {
            LazyColumn(
                modifier = Modifier
                    .fillMaxWidth()
                    .heightIn(max = 300.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                items(playlists, key = { it.id }) { pl ->
                    val accent = parseHexColor(pl.colorHex)
                    val iconShape = RoundedCornerShape(10.dp)
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .clickable(role = Role.Button) { onSelectPlaylist(pl) }
                            .padding(horizontal = 8.dp, vertical = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Box(
                            modifier = Modifier
                                .size(40.dp)
                                .clip(iconShape)
                                .background(accent.copy(alpha = 0.15f), iconShape)
                                .border(1.dp, accent.copy(alpha = 0.30f), iconShape),
                            contentAlignment = Alignment.Center,
                        ) {
                            BayaanIconImage(
                                icon = BayaanIcon.Playlist,
                                contentDescription = null,
                                tint = accent,
                                modifier = Modifier.size(20.dp),
                            )
                        }
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = pl.name,
                                style = type.style(14f, FontWeight.SemiBold),
                                color = colors.text,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                            Text(
                                text = strings.plural(
                                    key = "common:counts.surahs",
                                    count = pl.itemCount.toLong(),
                                    params = mapOf("count" to strings.formatNumber(pl.itemCount)),
                                ),
                                style = type.style(12f),
                                color = colors.textSecondary,
                            )
                        }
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
}

/** Exact Feather `music` SVG icon matching `uploads.tsx` & `OrganizeRecitationSheet.tsx`. */
internal val FeatherMusicIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherMusicIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(9f, 18f)
            verticalLineTo(5f)
            lineTo(21f, 3f)
            verticalLineTo(16f)
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(9f, 18f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 3f, 18f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 9f, 18f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(21f, 16f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 15f, 16f)
            arcTo(3f, 3f, 0f, isMoreThanHalf = true, isPositiveArc = true, 21f, 16f)
            close()
        }
    }.build()
}

/** Exact Feather `minus-circle` SVG icon matching `OrganizeRecitationSheet.tsx` Delete CTA. */
internal val FeatherMinusCircleIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "FeatherMinusCircleIcon",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f,
    ).apply {
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(22f, 12f)
            arcTo(10f, 10f, 0f, isMoreThanHalf = true, isPositiveArc = true, 2f, 12f)
            arcTo(10f, 10f, 0f, isMoreThanHalf = true, isPositiveArc = true, 22f, 12f)
            close()
        }
        path(
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 2f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
        ) {
            moveTo(8f, 12f)
            horizontalLineTo(16f)
        }
    }.build()
}
