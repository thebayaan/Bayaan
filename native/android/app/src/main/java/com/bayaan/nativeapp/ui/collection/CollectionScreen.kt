package com.bayaan.nativeapp.ui.collection

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.movableContentOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.components.icons.BayaanIconImage
import com.bayaan.nativeapp.ui.navigation.LocalCollectionDestinationObserver
import com.bayaan.nativeapp.ui.settings.DownloadsController
import com.bayaan.nativeapp.ui.theme.Bayaan
import java.io.File
import kotlin.coroutines.cancellation.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch

/**
 * Production Android Collection tab achieving 100% behavioral & visual parity with
 * `origin/develop/app/(tabs)/(c.collection)/`:
 * - Backed 100% by shared Rust `BayaanEngine` (`UserDb` + `DownloadCoordinator`) via [RustCollectionController].
 * - ZERO `SharedPreferences` domain stores (legacy `LibraryStore` / `bayaan_library` deleted).
 * - Exact 7 Collection Hub categories, adaptive [TabletCollectionHome] & [TabletCollectionTwoPane],
 *   Flat Bookmarks (ZERO folders), 5-Color Highlights, Multi-Verse Notes, Favorite Reciters,
 *   Loved Surahs (with upload isolation), User Playlists CRUD + Drag-to-Reorder, and
 *   Downloads + ReciterDownloads (NO storage bar) with Pause/Resume/Cancel/Delete.
 */
@Composable
fun CollectionScreen(
    repository: BayaanRepository,
    onOpenVerse: (VerseKey) -> Unit,
    onOpenPage: (Int) -> Unit,
    modifier: Modifier = Modifier,
    playerBridge: PlayerBridge? = null,
    onOpenReciter: (String) -> Unit = {},
    onOpenSurah: (Int) -> Unit = { onOpenVerse(VerseKey(it, 1)) },
    onOpenAdhkar: (String) -> Unit = {},
    onOpenUploads: () -> Unit = {},
    collectionController: RustCollectionController? = null,
    engineProvider: (() -> BayaanEngine)? = null,
    downloadExecutor: BayaanDownloadExecutor? = null,
    downloadsController: DownloadsController? = null,
    documentsDir: File? = null,
    initialDestination: CollectionDestination = CollectionDestination.Hub,
    onOpenSavedVerse: ((VerseKey, FfiRewayahId?, Int?) -> Unit)? = null,
) {
    // Keep repository / onOpenSurah / onOpenAdhkar cleanly accepted for nav-host compatibility.
    @Suppress("UNUSED_VARIABLE")
    val unusedCompat = Triple(repository, onOpenSurah, onOpenAdhkar)

    val context = LocalContext.current
    val app = context.applicationContext as? BayaanApplication
    val strings = LocalBayaanStrings.current
    val scope = rememberCollectionScope()

    val resolvedEngineProvider: (() -> BayaanEngine)? = remember(engineProvider, app) {
        engineProvider ?: app?.let { application -> { application.nativeEngine.engine } }
    }
    val resolvedDocumentsDir = documentsDir ?: app?.filesDir ?: context.filesDir

    val ownedController = remember(
        collectionController,
        resolvedEngineProvider,
        resolvedDocumentsDir,
        downloadExecutor,
        downloadsController,
    ) {
        if (collectionController != null) {
            null
        } else {
            resolvedEngineProvider?.let { p ->
                RustCollectionController(
                    engineProvider = p,
                    documentsDir = resolvedDocumentsDir,
                    downloadExecutor = downloadExecutor ?: app?.downloadExecutor,
                    downloadsController = downloadsController ?: app?.downloadsController,
                    engineEvents = app?.nativeEngine?.engineEvents,
                )
            }
        }
    }
    DisposableEffect(ownedController) {
        onDispose { ownedController?.close() }
    }

    val controller = collectionController ?: ownedController
    val state = controller?.uiState?.collectAsStateWithLifecycle()?.value ?: CollectionUiState(isLoading = false)

    LaunchedEffect(controller, strings.isRtl) {
        controller?.setArabicLocale(strings.isRtl)
        controller?.refreshAllOrStopLoading()
    }

    // Not keyed by initialDestination: the hosts wrap the screen in key(collectionNavNonce) for a new deep link.
    var navStack by rememberSaveable(stateSaver = collectionNavStackSaver) {
        mutableStateOf(
            if (initialDestination == CollectionDestination.Hub) {
                listOf<CollectionDestination>(CollectionDestination.Hub)
            } else {
                listOf(CollectionDestination.Hub, initialDestination)
            },
        )
    }
    val currentDestination = navStack.lastOrNull() ?: CollectionDestination.Hub

    // Without it the nav host takes a playlist opened from Home as still open, and drops the saved stack.
    val destinationObserver = LocalCollectionDestinationObserver.current
    LaunchedEffect(currentDestination, destinationObserver) { destinationObserver?.invoke(currentDestination) }

    // Keeps scroll and other saved state of the destinations on the stack, and of the hub.
    val stateHolder = rememberSaveableStateHolder()

    /** Destinations that leave the stack lose their saved state, so they start at the top next time. */
    fun updateNavStack(next: List<CollectionDestination>) {
        val removed = navStack.toSet() - next.toSet() - CollectionDestination.Hub
        navStack = next
        removed.forEach { stateHolder.removeState(it.encode()) }
    }

    fun pushDestination(dest: CollectionDestination) {
        if (navStack.lastOrNull() != dest) {
            updateNavStack(navStack + dest)
        }
    }

    fun replaceTopDestination(dest: CollectionDestination) {
        updateNavStack(
            if (dest == CollectionDestination.Hub) {
                listOf(CollectionDestination.Hub)
            } else {
                listOf(CollectionDestination.Hub, dest)
            },
        )
    }

    fun popDestination() {
        if (navStack.size > 1) {
            updateNavStack(navStack.dropLast(1))
        }
    }

    BackHandler(enabled = navStack.size > 1) {
        popDestination()
    }

    var showAddSheet by remember { mutableStateOf(false) }
    var showQuickCreatePlaylist by remember { mutableStateOf(false) }
    var showQuickFavoriteReciters by remember { mutableStateOf(false) }

    val launchUploadPicker = rememberCollectionUploadPicker(
        engineProvider = resolvedEngineProvider,
        documentsDir = resolvedDocumentsDir,
        onUnavailable = onOpenUploads,
        onImported = { controller?.requestRefresh() },
    )

    val categories = remember(state.counts, state.isLoading, strings) {
        buildCollectionCategories(state, strings)
    }

    val isTablet = isCollectionTablet()
    val useTwoPane = isTablet && LocalConfiguration.current.screenWidthDp >= 960

    fun openCategory(category: CollectionCategoryId, replaceRoot: Boolean = false) {
        when (category) {
            CollectionCategoryId.UPLOADS -> onOpenUploads()
            CollectionCategoryId.PLAYLISTS -> {
                if (replaceRoot) replaceTopDestination(CollectionDestination.Playlists)
                else pushDestination(CollectionDestination.Playlists)
            }
            CollectionCategoryId.RECITERS -> {
                if (replaceRoot) replaceTopDestination(CollectionDestination.FavoriteReciters)
                else pushDestination(CollectionDestination.FavoriteReciters)
            }
            CollectionCategoryId.DOWNLOADS -> {
                if (replaceRoot) replaceTopDestination(CollectionDestination.Downloads)
                else pushDestination(CollectionDestination.Downloads)
            }
            CollectionCategoryId.LOVED -> {
                if (replaceRoot) replaceTopDestination(CollectionDestination.Loved)
                else pushDestination(CollectionDestination.Loved)
            }
            CollectionCategoryId.BOOKMARKS -> {
                if (replaceRoot) replaceTopDestination(CollectionDestination.Bookmarks)
                else pushDestination(CollectionDestination.Bookmarks)
            }
            CollectionCategoryId.NOTES -> {
                if (replaceRoot) replaceTopDestination(CollectionDestination.Notes)
                else pushDestination(CollectionDestination.Notes)
            }
        }
    }

    val handleOpenSavedVerse: (VerseKey, FfiRewayahId?, Int?) -> Unit = { verseKey, rewayahId, pageNumber ->
        if (onOpenSavedVerse != null) {
            onOpenSavedVerse(verseKey, rewayahId, pageNumber)
        } else if (rewayahId != null && controller != null) {
            scope.launch {
                controller.applySavedRewayah(rewayahId)
                onOpenVerse(verseKey)
            }
        } else {
            onOpenVerse(verseKey)
        }
    }

    val renderDetail: @Composable (CollectionDestination, Boolean) -> Unit = { destination, showBack ->
        if (state.isLoading) {
            // Outside the state provider: an empty list must not overwrite the saved scroll position.
            CollectionLoadingScaffold(
                title = destinationTitle(strings, destination),
                showBack = showBack,
                onBack = ::popDestination,
            )
        } else {
            stateHolder.SaveableStateProvider(destination.encode()) {
                CollectionDestinationHost(
                    destination = destination,
                    state = state,
                    scope = scope,
                    controller = controller,
                    playerBridge = playerBridge,
                    showBack = showBack,
                    onBack = ::popDestination,
                    onNavigate = ::pushDestination,
                    onOpenVerse = onOpenVerse,
                    onOpenPage = onOpenPage,
                    onOpenSavedVerse = handleOpenSavedVerse,
                    onOpenReciter = onOpenReciter,
                )
            }
        }
    }
    // One movable instance, so open sheets and drafts survive a rotation between one and two panes.
    val latestDetail by rememberUpdatedState(renderDetail)
    val movableDetail = remember {
        movableContentOf { destination: CollectionDestination, showBack: Boolean ->
            latestDetail(destination, showBack)
        }
    }

    val hub: @Composable () -> Unit = {
        if (isTablet) {
            TabletCollectionHome(
                categories = categories,
                playlists = state.playlists,
                onAddClick = { showAddSheet = true },
                onSelectCategory = { openCategory(it, replaceRoot = false) },
                onSeeAllPlaylists = { pushDestination(CollectionDestination.Playlists) },
                onSelectPlaylist = { id -> pushDestination(CollectionDestination.PlaylistDetail(id)) },
            )
        } else {
            PhoneCollectionHub(
                categories = categories,
                onAddClick = { showAddSheet = true },
                onSelectCategory = { openCategory(it, replaceRoot = false) },
            )
        }
    }

    Box(modifier = modifier.fillMaxSize()) {
        when {
            // The hub is shorter while it loads, which would clamp the saved scroll position.
            currentDestination == CollectionDestination.Hub && state.isLoading -> hub()

            currentDestination == CollectionDestination.Hub -> {
                stateHolder.SaveableStateProvider(CollectionDestination.Hub.encode()) { hub() }
            }

            useTwoPane -> {
                val showBackInTwoPane = currentDestination is CollectionDestination.PlaylistDetail ||
                    currentDestination is CollectionDestination.ReciterDownloads
                TabletCollectionTwoPane(
                    categories = categories,
                    activeDestination = currentDestination,
                    onAddClick = { showAddSheet = true },
                    onSelectCategory = { openCategory(it, replaceRoot = true) },
                    onReturnToHub = { replaceTopDestination(CollectionDestination.Hub) },
                    detailContent = { movableDetail(currentDestination, showBackInTwoPane) },
                )
            }

            else -> {
                movableDetail(currentDestination, true)
            }
        }
    }

    if (showAddSheet) {
        AddToCollectionSheet(
            onDismiss = { showAddSheet = false },
            onUploadRecitation = launchUploadPicker,
            onCreatePlaylist = { showQuickCreatePlaylist = true },
            onAddFavoriteReciter = { showQuickFavoriteReciters = true },
        )
    }

    if (showQuickCreatePlaylist && controller != null) {
        val initialColor = remember(state.playlists.size) { controller.pickNextPlaylistColor() }
        CreateEditPlaylistSheet(
            editingPlaylist = null,
            initialColorHex = initialColor,
            onDismiss = { showQuickCreatePlaylist = false },
            onSave = { name, colorHex ->
                showQuickCreatePlaylist = false
                scope.launch { controller.createPlaylist(name, colorHex) }
            },
        )
    }

    if (showQuickFavoriteReciters && controller != null) {
        FavoriteRecitersPickerSheet(
            catalogReciters = state.catalogReciters,
            initialSelectedIds = state.favoriteReciterIds,
            onRankReciters = { q, list -> controller.rankReciters(q, list) },
            onDismiss = { showQuickFavoriteReciters = false },
            onSave = { selectedIds ->
                showQuickFavoriteReciters = false
                scope.launch { controller.setFavoriteRecitersBatch(selectedIds) }
            },
        )
    }
}

/**
 * Exact Phone Collection Hub matching `develop-ref/app/(tabs)/(c.collection)/index.tsx`:
 * - Starts directly at the full-width `+ Add to Collection` bar (NO standalone "Collection" heading)
 * - Exact 7 ordered categories backed strictly by Rust `collectionCounts()`
 */
@Composable
internal fun PhoneCollectionHub(
    categories: List<CollectionCategoryItem>,
    onAddClick: () -> Unit,
    onSelectCategory: (CollectionCategoryId) -> Unit,
    modifier: Modifier = Modifier,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl

    LazyColumn(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding(),
        contentPadding = PaddingValues(top = 16.dp, bottom = bottomChrome + 32.dp),
    ) {
        item(key = "hub_add_bar") {
            CollectionActionBar(
                label = strings.get("collection:collectionScreen.addToCollection", "Add to Collection"),
                onClick = onAddClick,
                modifier = Modifier.padding(bottom = 16.dp),
            )
        }

        items(categories, key = { it.id.name }) { category ->
            val tint = category.id.tintColor
            val subtitle = category.subtitle(strings)
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button) { onSelectCategory(category.id) }
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Box(
                    modifier = Modifier
                        .size(46.dp)
                        .clip(RoundedCornerShape(12.dp))
                        .background(tint.copy(alpha = 0.15f)),
                    contentAlignment = Alignment.Center,
                ) {
                    CollectionCategoryIcon(category = category.id, tint = tint, size = 22.dp)
                }

                Spacer(Modifier.width(14.dp))

                Column(
                    modifier = Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                ) {
                    Text(
                        text = category.label,
                        style = Bayaan.type.style(15f, FontWeight.SemiBold),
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

                BayaanIconImage(
                    icon = BayaanIcon.ChevronRight,
                    contentDescription = null,
                    tint = colors.textSecondary,
                    modifier = Modifier
                        .size(18.dp)
                        .scale(scaleX = if (isRtl) -1f else 1f, scaleY = 1f),
                )
            }
        }
    }
}

/** [scope] belongs to the Collection screen: a write must go on after its destination has closed. */
@Composable
private fun CollectionDestinationHost(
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
                    scope.launch {
                        controller?.addMultiVerseNote(
                            surahNumber = surah,
                            startAyah = fromAyah,
                            endAyah = toAyah,
                            content = text,
                        )
                    }
                },
                onUpdateNote = { noteId, text ->
                    scope.launch { controller?.updateNote(noteId, text) }
                },
                onDeleteNote = { noteId ->
                    scope.launch { controller?.deleteNote(noteId) }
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
                onDownloadPlaylist = { playlistId ->
                    scope.launch {
                        val tracks = controller?.loadPlaylistTracks(playlistId).orEmpty()
                        val pending = tracks
                            .filter { !it.isUpload && !it.isDownloaded && it.reciterId.isNotBlank() }
                            .map { Triple(it.reciterId, it.rewayatId, it.surahNumber) }
                        if (pending.isNotEmpty()) {
                            controller?.enqueueBulkSurahDownloads(pending)
                        }
                    }
                },
                pickNextColor = { controller?.pickNextPlaylistColor() ?: CANONICAL_PLAYLIST_COLORS.first() },
            )
        }

        is CollectionDestination.PlaylistDetail -> {
            var tracks by remember(destination.playlistId) {
                mutableStateOf<List<ResolvedPlaylistTrack>?>(null)
            }
            var reloadNonce by remember(destination.playlistId) { mutableStateOf(0) }

            LaunchedEffect(controller, destination.playlistId, state.playlists, state.downloadedSurahs, reloadNonce) {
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
                        val audioTracks = items.mapNotNull { controller?.buildAudioTrackForPlaylistItem(it) }
                        if (audioTracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = audioTracks,
                                    startIndex = startIndex.coerceIn(0, audioTracks.lastIndex),
                                    autoPlay = true,
                                ),
                            )
                        }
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
                    scope.launch {
                        controller?.enqueueSurahDownload(
                            reciterId = item.reciterId,
                            rewayatId = item.rewayatId,
                            surahNumber = item.surahNumber,
                            title = item.surahName,
                            subtitle = item.reciterDisplayName,
                        )
                    }
                },
                onDownloadPlaylist = { items ->
                    scope.launch {
                        val pending = items
                            .filter { !it.isUpload && !it.isDownloaded && it.reciterId.isNotBlank() }
                            .map { Triple(it.reciterId, it.rewayatId, it.surahNumber) }
                        if (pending.isNotEmpty()) {
                            controller?.enqueueBulkSurahDownloads(pending)
                        }
                    }
                },
                onUpdatePlaylist = { name, colorHex ->
                    scope.launch { controller?.updatePlaylist(destination.playlistId, name, colorHex) }
                },
                onDeletePlaylist = {
                    onBack()
                    scope.launch {
                        controller?.deletePlaylist(destination.playlistId)
                    }
                },
                onOpenReciter = onOpenReciter,
                onRankReciters = { query, candidates ->
                    controller?.rankReciters(query, candidates) ?: candidates
                },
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
                onSaveFavoriteRecitersBatch = { reciterIds ->
                    scope.launch { controller?.setFavoriteRecitersBatch(reciterIds) }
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
                        val tracks = items.mapNotNull { controller?.buildAudioTrackForLoved(it) }
                        if (tracks.isNotEmpty()) {
                            bridge.dispatch(
                                AudioCommand.LoadQueue(
                                    source = AudioSourceKind.MAIN,
                                    tracks = tracks,
                                    startIndex = startIndex.coerceIn(0, tracks.lastIndex),
                                    autoPlay = true,
                                ),
                            )
                        }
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
                    scope.launch {
                        controller?.enqueueSurahDownload(
                            reciterId = rid,
                            rewayatId = item.rewayatId,
                            surahNumber = item.surahNumber,
                            title = item.surahName,
                            subtitle = item.reciterDisplayName,
                        )
                    }
                },
                onDownloadAllLoved = { items ->
                    scope.launch {
                        val pending = items.mapNotNull { item ->
                            val rid = item.reciterId ?: return@mapNotNull null
                            Triple(rid, item.rewayatId, item.surahNumber)
                        }
                        if (pending.isNotEmpty()) {
                            controller?.enqueueBulkSurahDownloads(pending)
                        }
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

            val reciterName = reciterGroup?.reciterDisplayName
                ?: fallbackDownload?.reciterDisplayName
                ?: catalogReciter?.name
                ?: destination.reciterId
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
                    onBack()
                    scope.launch {
                        controller?.deleteReciterDownloads(destination.reciterId)
                    }
                },
            )
        }
    }
}
