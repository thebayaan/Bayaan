package com.bayaan.nativeapp.ui.uploads

import android.content.ActivityNotFoundException
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.bayaan.core.ffi.FfiShareExtensionPostImportAction
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.nativeapp.analytics.currentAnalyticsEvents
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.SurahMeta
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionHeroHeader
import com.bayaan.nativeapp.ui.collection.CollectionMaxWidthWrapper
import com.bayaan.nativeapp.ui.collection.CollectionOptionAction
import com.bayaan.nativeapp.ui.collection.CollectionProfileIconFilled
import com.bayaan.nativeapp.ui.collection.CollectionTopBar
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.player.collectStateWithoutPlace
import com.bayaan.nativeapp.ui.player.rememberUserDataRevision
import com.bayaan.nativeapp.ui.reciters.PlaylistPickerDialog
import com.bayaan.nativeapp.ui.surahs.A5FeatherIcons
import com.bayaan.nativeapp.ui.surahs.SurahInfoSheet
import com.bayaan.nativeapp.ui.surahs.activeSurahBarColors
import com.bayaan.nativeapp.ui.theme.Bayaan
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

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
    val analyticsEvents = currentAnalyticsEvents()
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
    val playerState by playerBridge.collectStateWithoutPlace()
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val isArabic = strings.isRtl

    var rows by remember(resolvedRepository) { mutableStateOf<List<ResolvedUploadRow>>(emptyList()) }
    // "No uploads yet" is only true once the list has been read.
    var hasLoaded by remember(resolvedRepository) { mutableStateOf(resolvedRepository == null) }
    var isImporting by remember { mutableStateOf(false) }
    var newlyImported by remember { mutableStateOf<ImportResult.Success?>(null) }
    var organizingUpload by remember { mutableStateOf<UserUpload?>(null) }
    var organizeError by remember(organizingUpload?.id) { mutableStateOf<String?>(null) }
    var isSavingDetails by remember { mutableStateOf(false) }
    var playlistTargetUpload by remember { mutableStateOf<UserUpload?>(null) }
    var deletingRow by remember { mutableStateOf<ResolvedUploadRow?>(null) }
    var showRemoveAllDialog by remember { mutableStateOf(false) }
    var surahInfoTarget by rememberSaveable { mutableStateOf<Int?>(null) }
    // The route keeps its argument, so the sheet of a shared file is remembered as shown.
    var handledOrganizeId by rememberSaveable { mutableStateOf<String?>(null) }

    suspend fun loadRowsOffMain(repo: UploadsRepository): List<ResolvedUploadRow> = withContext(ioDispatcher) {
        val rawUploads = runCatching { repo.listUploads() }.getOrDefault(emptyList())
        val customById = runCatching { repo.listCustomReciters() }
            .getOrDefault(emptyList())
            .associateBy { it.id }
        val lovedIds = runCatching { repo.lovedUploadIds() }.getOrDefault(emptySet())
        val canonicalRewayat = runCatching { repo.canonicalRewayatOptions() }.getOrDefault(emptyList())

        val catalogCache = mutableMapOf<String, CatalogReciterSummary?>()
        val surahCache = mutableMapOf<Int, SurahMeta?>()

        rawUploads.map { upload ->
            val surah = upload.surahNumber?.let { num -> surahCache.getOrPut(num) { repo.surahById(num) } }
            val surahName = surah?.let { if (isArabic) it.nameArabic.ifBlank { it.name } else it.name }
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
                surah = surah,
                playbackRewayahId = repo.playbackRewayahId(upload),
            )
        }
    }

    suspend fun reloadRows() {
        val repo = resolvedRepository ?: return
        val loaded = loadRowsOffMain(repo)
        withContext(Dispatchers.Main.immediate) {
            rows = loaded
            hasLoaded = true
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

    // Snapshot hydration + initial Share-In organize handoff, then the background 7-day orphan check
    LaunchedEffect(resolvedRepository, initialOrganizeUploadId, isArabic) {
        val repo = resolvedRepository ?: return@LaunchedEffect
        val (loadedRows, targetOrganize) = withContext(ioDispatcher) {
            val loaded = loadRowsOffMain(repo)
            val target = initialOrganizeUploadId?.takeIf { it.isNotBlank() && it != handledOrganizeId }?.let { id ->
                loaded.firstOrNull { it.upload.id == id }?.upload ?: runCatching { repo.getUpload(id) }.getOrNull()
            }
            loaded to target
        }
        withContext(Dispatchers.Main.immediate) {
            rows = loadedRows
            hasLoaded = true
            if (targetOrganize != null) {
                handledOrganizeId = targetOrganize.id
                organizingUpload = targetOrganize
            }
        }
        // It only removes files without a row, so the list above does not need it first.
        withContext(ioDispatcher) { runCatching { repo.runOrphanCheckIfDue() } }
    }

    // The full player opens above this page and can love a recording or change its details.
    val userData = LocalBayaanRepository.current
    val uploadsRevision = rememberUserDataRevision(userData, FfiUserDataDomain.UPLOADS)
    val lovedRevision = rememberUserDataRevision(userData, FfiUserDataDomain.LOVED_TRACKS)
    LaunchedEffect(uploadsRevision, lovedRevision) {
        if (uploadsRevision + lovedRevision > 0) reloadRows()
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
            val (batch, action, loadedRows) = withContext(ioDispatcher) {
                val res = imp.importUris(uris)
                val ids = res.imported.map { it.upload.id }
                val nextAction = if (ids.isNotEmpty()) {
                    repo.postImportAction(ids)
                } else {
                    FfiShareExtensionPostImportAction.None
                }
                Triple(res, nextAction, loadRowsOffMain(repo))
            }
            withContext(Dispatchers.Main.immediate) {
                rows = loadedRows
                hasLoaded = true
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

    val ownRecordings = strings.get("home:home.myRecitations", "My Recitations")

    fun buildTrack(row: ResolvedUploadRow): AudioTrack? {
        val repo = resolvedRepository ?: return null
        val upload = row.upload
        val title = upload.displayTitle(row.surahName)
        val artist = row.reciterName ?: ownRecordings
        val subtitle = upload.category?.let { strings.get(it.uploadsChipKey, it.name) }
            ?: row.localizedRewayah
            ?: strings.get("sheets:uploads.uploadedAudio", "Uploaded Audio")
        return upload.toAudioTrack(
            filesDir = repo.filesDir,
            resolvedTitle = title,
            resolvedSubtitle = subtitle,
            resolvedArtist = artist,
            rewayahId = row.playbackRewayahId,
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
    }

    fun addUploadToQueue(row: ResolvedUploadRow) {
        // With nothing queued this starts playback.
        if (playerBridge.uiState.value.queue.isEmpty()) {
            playUploads(listOf(row), 0)
            return
        }
        val track = buildTrack(row) ?: return
        playerBridge.dispatch(
            AudioCommand.AddToQueue(
                source = AudioSourceKind.MAIN,
                tracks = listOf(track),
            ),
        )
    }

    /**
     * Deletes uploads with [delete], takes them out of the play queue and reloads the list, also when
     * it fails. A confirmed deletion is finished even if the user leaves the screen meanwhile.
     */
    fun deleteUploads(uploadIds: Set<String>, delete: () -> Unit) {
        launchGuarded {
            try {
                withContext(NonCancellable) {
                    withContext(ioDispatcher) { delete() }
                    playerBridge.dispatch(AudioCommand.RemoveUploadsFromQueue(uploadIds))
                }
            } finally {
                reloadRows()
            }
        }
    }

    val listState = rememberLazyListState()
    val density = LocalDensity.current.density
    val headerTitleAlpha by remember(rows.isEmpty(), density) {
        derivedStateOf {
            if (rows.isEmpty()) {
                1f
            } else {
                uploadsHeaderAlpha(listState.firstVisibleItemIndex, listState.firstVisibleItemScrollOffset, density)
            }
        }
    }

    // The bars of the playing row take the colors of its surah. Derived, so that the player's
    // position updates do not recompose the whole screen.
    val playingSurah by remember(resolvedRepository) {
        derivedStateOf {
            rows.firstOrNull { UserUpload.isTrackFor(playerState.currentTrack?.id, it.upload.id) }
                ?.upload?.surahNumber
        }
    }
    val playingPalette = remember(playingSurah) { activeSurahBarColors(playingSurah ?: 0) }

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
                if (!hasLoaded) {
                    // Only the top bar until the list has been read.
                } else if (rows.isEmpty()) {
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
                            val rowSubtitle = formatUploadRowSubtitle(
                                reciterName = row.reciterName,
                                uploadType = upload.uploadType,
                                originalFilename = upload.originalFilename,
                                untaggedLabel = strings.get("collection:uploadsScreen.untagged", "Untagged"),
                            )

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
                                                    val isLoved = withContext(ioDispatcher) { repo.toggleLovedUpload(upload) }
                                                    analyticsEvents?.favoriteToggled(
                                                        surahId = upload.surahNumber ?: 0,
                                                        reciterId = upload.reciterId.orEmpty(),
                                                        isAdded = isLoved,
                                                    )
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
                                if (row.surah != null) {
                                    add(
                                        CollectionOptionAction(
                                            label = strings.get(
                                                "sheets:options.learnAboutSurah",
                                                "Learn About Surah",
                                            ),
                                            vectorIcon = A5FeatherIcons.LearnAbout,
                                            onClick = { surahInfoTarget = row.surah.id },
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
                                isPlaying = isActiveTrack && playerState.isActivelyPlaying,
                                paletteHexColors = playingPalette,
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

    rows.firstOrNull { it.surah != null && it.surah.id == surahInfoTarget }?.surah?.let { surah ->
        SurahInfoSheet(surah = surah, onDismiss = { surahInfoTarget = null })
    }

    // Add to Collection: the shared picker, which also offers Loved.
    val playlistUpload = playlistTargetUpload
    val playlistSurah = playlistUpload?.surahNumber
    val playlistReciter = playlistUpload?.reciterId
    if (playlistUpload != null && playlistSurah != null && playlistReciter != null) {
        PlaylistPickerDialog(
            surahId = playlistSurah,
            reciterId = playlistReciter,
            // As in React Native, an upload is stored without a rewayah: its own id names it.
            rewayatId = null,
            onDismiss = {
                playlistTargetUpload = null
                // Loved can have changed in the sheet.
                launchGuarded { reloadRows() }
            },
            engine = (resolvedRepository as? RustUploadsRepository)?.engine,
            userRecitationId = playlistUpload.id,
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

/** `CollectionStickyHeader.tsx`: the title fades in between 80 and 120 dp of scroll. */
internal fun uploadsHeaderAlpha(firstVisibleIndex: Int, offsetPx: Int, density: Float): Float =
    if (firstVisibleIndex > 0) 1f else ((offsetPx / density - 80f) / 40f).coerceIn(0f, 1f)
