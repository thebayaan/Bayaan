package com.bayaan.nativeapp.ui.collection

import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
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
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.models.RewayahId as FfiRewayahId
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.navigation.LocalCollectionDestinationObserver
import com.bayaan.nativeapp.ui.navigation.LocalCollectionSinglePane
import com.bayaan.nativeapp.ui.settings.DownloadsController
import com.bayaan.nativeapp.ui.theme.RealDensity
import java.io.File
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
                    analytics = { app?.analyticsCoordinator?.events },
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
    // A page pushed outside Collection shows its destination alone.
    val useTwoPane = isTablet && LocalConfiguration.current.screenWidthDp >= 960 && !LocalCollectionSinglePane.current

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
                val message = when (controller.applySavedRewayah(rewayahId)) {
                    SavedRewayahResult.UNCHANGED -> null
                    SavedRewayahResult.CHANGED -> strings.format(
                        key = "reader:savedRewayah.opening",
                        params = mapOf("rewayah" to controller.rewayahShortLabel(rewayahId)),
                    )
                    SavedRewayahResult.FAILED -> strings.format(
                        key = "reader:savedRewayah.switchFailed",
                        params = mapOf("rewayah" to controller.rewayahShortLabel(rewayahId)),
                    ) + " " + strings.format(
                        key = "reader:savedRewayah.showingInstead",
                        params = mapOf("rewayah" to controller.rewayahShortLabel(controller.uiState.value.activeRewayah)),
                    )
                }
                if (message != null) Toast.makeText(context.applicationContext, message, Toast.LENGTH_SHORT).show()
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
            RealDensity {
                TabletCollectionHome(
                    categories = categories,
                    playlists = state.playlists,
                    onAddClick = { showAddSheet = true },
                    onSelectCategory = { openCategory(it, replaceRoot = false) },
                    onSeeAllPlaylists = { pushDestination(CollectionDestination.Playlists) },
                    onSelectPlaylist = { id -> pushDestination(CollectionDestination.PlaylistDetail(id)) },
                )
            }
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
            selectedIds = state.favoriteReciterIds,
            onRankReciters = { q, list -> controller.rankReciters(q, list) },
            onDismiss = { showQuickFavoriteReciters = false },
            onToggle = { id -> scope.launch { controller.toggleFavoriteReciter(id) } },
        )
    }
}
