package com.bayaan.nativeapp.ui.adhkar

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.bayaan.core.ffi.FfiAdhkarSuperCategory
import com.bayaan.core.ffi.FfiDhikrEntry
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiSuperCategoryAdhkar
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.i18n.bayaanString
import com.bayaan.nativeapp.ui.components.LoadingIndicator
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.adhkarColumns
import com.bayaan.nativeapp.ui.components.tabletPageMarginDp
import com.bayaan.nativeapp.ui.home.HomeSession
import com.bayaan.nativeapp.ui.player.collectStateWithoutPlace
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.inWindowDp
import com.bayaan.nativeapp.ui.theme.windowDp
import com.bayaan.nativeapp.widget.WidgetUpdater
import java.io.File
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.Dispatchers

/**
 * Production Hisnul Muslim Adhkar & Tasbeeh surface hydrated 100% from Rust [BayaanEngine]:
 * - **29 super-categories / 134 subcategories / 412 adhkar items**
 * - **58 dark/light Bento PNGs** (`adhkar-images/<superId>-{dark,light}.png`)
 * - **425 bundled MP3s** (`406` regular + `19` evening / `13` active evening overrides) via
 *   [PlayerBridge] (`AudioCommand.StartAdhkarSession`) + Rust `adhkarReduceSession` + Play-All
 * - **Saved Adhkar** (`SavedAdhkarHero` + `SavedAdhkarScreen`) persisted strictly in Rust `UserDb`
 * - **Concentric circular `TasbeehCounter`** (zero SVG arc!) persisted strictly in Rust `UserDb`
 * - **`AdhkarLayoutSheet` & `AdhkarCopyOptionsSheet`**
 *
 * Signature preserves exact caller compatibility for `MainActivity` and `BayaanDestinations`.
 */
@Composable
fun AdhkarScreen(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onNavigateBack: () -> Unit,
    modifier: Modifier = Modifier,
    initialCategoryId: String? = null,
    initialDhikrId: String? = null,
    openSavedInitially: Boolean = false,
    focusDhikrInList: Boolean = false,
    initialShowTasbeeh: Boolean = false,
    backend: AdhkarBackend? = null,
    assetsRootDir: File? = null,
    onWidgetProgressChanged: ((superCategoryId: String, completed: Int, total: Int) -> Unit)? = null,
    ioDispatcher: CoroutineDispatcher = Dispatchers.IO,
) {
    val context = LocalContext.current
    val strings = LocalBayaanStrings.current
    val colors = Bayaan.colors

    val resolvedBackend = remember(backend, context, repository) {
        backend ?: (context.applicationContext as? BayaanApplication)
            ?.nativeEngine
            ?.let { native -> RustAdhkarBackend { native.engine } }
    }
    val resolvedAssetsDir = remember(assetsRootDir, context) {
        AdhkarAssets.resolveAssetsRootDir(context, assetsRootDir)
    }

    if (resolvedBackend == null) {
        Column(
            modifier = modifier
                .fillMaxSize()
                .background(colors.background),
        ) {
            AdhkarTopBar(title = bayaanString("common:terms.adhkar"), onBack = onNavigateBack)
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth(),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    text = bayaanString("common:status.loading"),
                    style = Bayaan.type.body,
                    color = colors.textSecondary,
                )
            }
        }
        return
    }

    val widgetRefreshCallback: ((String, Int, Int) -> Unit)? =
        remember(onWidgetProgressChanged, backend, context) {
            onWidgetProgressChanged ?: if (backend == null) {
                { _, _, _ ->
                    runCatching {
                        WidgetUpdater.updateKinds(
                            context = context.applicationContext,
                            kinds = listOf(
                                FfiWidgetKind.TASBEEH,
                                FfiWidgetKind.ADHKAR,
                                FfiWidgetKind.BAYAAN_NOW,
                            ),
                        )
                    }
                    Unit
                }
            } else {
                null
            }
        }

    val store = remember(resolvedBackend, playerBridge, widgetRefreshCallback, ioDispatcher) {
        AdhkarStore(
            backend = resolvedBackend,
            playerBridge = playerBridge,
            onWidgetProgressChanged = widgetRefreshCallback,
            ioDispatcher = ioDispatcher,
        )
    }

    DisposableEffect(store) {
        onDispose {
            store.disposeUiMirror()
        }
    }

    val isHydrated by repository.isHydrated.collectAsStateWithLifecycle()
    var refreshRevision by remember { mutableIntStateOf(0) }

    LaunchedEffect(repository) {
        repository.engineEvents.collect { event ->
            when (event) {
                is FfiEngineEvent.AssetsHydrated -> refreshRevision += 1
                is FfiEngineEvent.UserDataChanged -> {
                    if (event.domains.isEmpty() ||
                        FfiUserDataDomain.ADHKAR in event.domains ||
                        FfiUserDataDomain.SETTINGS in event.domains
                    ) {
                        refreshRevision += 1
                    }
                }
                else -> Unit
            }
        }
    }

    LaunchedEffect(store, isHydrated, refreshRevision) {
        store.hydrate(
            language = strings.language,
            heroSeed = HomeSession.seed,
            awaitingHydration = !isHydrated,
        )
    }
    LaunchedEffect(strings.language) {
        store.onLanguageChanged(strings.language)
    }

    LifecycleResumeEffect(store) {
        store.onResume()
        onPauseOrDispose {}
    }

    val uiState by store.state.collectAsStateWithLifecycle()
    val playerState by playerBridge.collectStateWithoutPlace()
    val livePlayerState = playerBridge.uiState.collectAsStateWithLifecycle()
    // Read by the clip's progress line alone.
    val positionMs = remember(livePlayerState) { { livePlayerState.value.positionMs } }

    var routeStack by rememberSaveable(stateSaver = AdhkarRouteStackSaver) {
        mutableStateOf<List<AdhkarRoute>>(listOf(AdhkarRoute.Hub))
    }
    // Keeps scroll and pager positions of covered levels; a level that leaves the stack is forgotten.
    val routeStateHolder = rememberSaveableStateHolder()
    var consumedInitialDeepLink by rememberSaveable(
        initialCategoryId,
        initialDhikrId,
        openSavedInitially,
        focusDhikrInList,
    ) {
        mutableStateOf(false)
    }

    val normalizedInitialDhikrId = remember(initialDhikrId) { stripAdhkarTrackPrefix(initialDhikrId) }

    // Lives above the routes so Back from the reader shows the list at once.
    var savedItems by remember(store) { mutableStateOf<List<FfiDhikrEntry>>(emptyList()) }
    var savedLoaded by remember(store) { mutableStateOf(false) }
    LaunchedEffect(store, uiState.favoriteOrder, uiState.isLoaded, uiState.hasLoadError) {
        if (!uiState.isLoaded || uiState.hasLoadError) return@LaunchedEffect
        savedItems = store.loadSavedAdhkarAsync()
        savedLoaded = true
    }
    // A dhikr unsaved in the reader is gone from the list on the first frame.
    val visibleSavedItems = remember(savedItems, uiState.favoriteIds) {
        savedItems.filter { it.id in uiState.favoriteIds }
    }

    fun setRouteStack(next: List<AdhkarRoute>) {
        val kept = adhkarStackStateKeys(next).toSet()
        adhkarStackStateKeys(routeStack).filterNot { it in kept }.forEach(routeStateHolder::removeState)
        if (opensOrClosesAdhkarReader(routeStack, next)) store.clearArmedRepeat()
        routeStack = next
    }

    fun replaceRoutes(aboveHub: List<AdhkarRoute>) = setRouteStack(listOf(AdhkarRoute.Hub) + aboveHub)

    LaunchedEffect(
        uiState.isLoaded,
        uiState.hasLoadError,
        uiState.allCategories.size,
        initialCategoryId,
        normalizedInitialDhikrId,
        openSavedInitially,
        focusDhikrInList,
    ) {
        if (!uiState.isLoaded || uiState.hasLoadError || uiState.allCategories.isEmpty() || consumedInitialDeepLink) {
            return@LaunchedEffect
        }
        if (openSavedInitially || initialCategoryId?.equals(SAVED_ADHKAR_LIST_ID, ignoreCase = true) == true) {
            consumedInitialDeepLink = true
            replaceRoutes(
                adhkarListRoutes(SAVED_ADHKAR_LIST_ID, normalizedInitialDhikrId, focusDhikrInList),
            )
        } else if (!initialCategoryId.isNullOrBlank()) {
            val matched = resolveAdhkarSuperCategory(initialCategoryId, uiState.allCategories)
            if (matched != null) {
                consumedInitialDeepLink = true
                replaceRoutes(adhkarListRoutes(matched.id, normalizedInitialDhikrId, focusDhikrInList))
            }
        }
    }

    fun popRoute() {
        if (routeStack.size > 1) {
            setRouteStack(routeStack.dropLast(1))
        } else {
            onNavigateBack()
        }
    }

    fun pushRoute(route: AdhkarRoute) {
        setRouteStack(routeStack + route)
    }

    // A failed catalog load shows the hub's error and Retry whatever level was restored.
    val activeRoute = if (uiState.hasLoadError && uiState.allCategories.isEmpty()) {
        AdhkarRoute.Hub
    } else {
        routeStack.last()
    }
    val activeDepth = if (activeRoute == AdhkarRoute.Hub) 0 else routeStack.lastIndex

    BackHandler(enabled = activeRoute != AdhkarRoute.Hub) {
        popRoute()
    }

    val savedLabel = bayaanString("home:adhkar.saved")

    routeStateHolder.SaveableStateProvider(adhkarRouteStateKey(activeDepth, activeRoute)) {
        when (activeRoute) {
            AdhkarRoute.Hub -> {
                AdhkarHubContent(
                    uiState = uiState,
                    assetsRootDir = resolvedAssetsDir,
                    onBack = onNavigateBack,
                    onOpenSaved = { pushRoute(AdhkarRoute.Saved) },
                    onOpenSuperCategory = { superId ->
                        pushRoute(AdhkarRoute.CategoryDetail(superId))
                    },
                    onOpenPlayingSession = {
                        val session = uiState.session ?: return@AdhkarHubContent
                        val activeDhikrId = stripAdhkarTrackPrefix(
                            session.items.getOrNull(session.index.toInt())?.dhikrId,
                        )
                        setRouteStack(routeStack + adhkarListRoutes(session.listId, activeDhikrId))
                    },
                    onToggleSessionPlayPause = {
                        val session = uiState.session
                        val localizedTitle = session?.let {
                            localizedAdhkarListTitle(
                                listId = it.listId,
                                fallbackTitle = it.listTitle,
                                categories = uiState.allCategories,
                                isRtl = strings.isRtl,
                                savedLabel = savedLabel,
                            )
                        }
                        store.toggleSessionPlayback(
                            artistLabel = strings.termAdhkar,
                            localizedListTitle = localizedTitle,
                        )
                    },
                    onStopSession = { store.stopSession() },
                    onRetry = { refreshRevision += 1 },
                    modifier = modifier,
                )
            }

            is AdhkarRoute.CategoryDetail -> {
                var bundle by remember(activeRoute.superId) {
                    mutableStateOf(store.cachedSuperCategory(activeRoute.superId))
                }
                var detailLoaded by remember(activeRoute.superId) {
                    mutableStateOf(bundle != null)
                }
                LaunchedEffect(activeRoute.superId, uiState.isLoaded) {
                    if (bundle == null && uiState.isLoaded) {
                        bundle = store.loadSuperCategoryAsync(activeRoute.superId)
                        detailLoaded = true
                    }
                }
                val loadedBundle = bundle
                if (!detailLoaded) {
                    Column(
                        modifier = modifier
                            .fillMaxSize()
                            .background(colors.background),
                    ) {
                        AdhkarTopBar(title = bayaanString("common:terms.adhkar"), onBack = ::popRoute, centerTitle = true)
                        Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                            LoadingIndicator(color = colors.primary)
                        }
                    }
                } else if (loadedBundle == null) {
                    Column(
                        modifier = modifier
                            .fillMaxSize()
                            .background(colors.background),
                    ) {
                        AdhkarTopBar(title = bayaanString("common:terms.adhkar"), onBack = ::popRoute, centerTitle = true)
                        Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                            Text(
                                text = bayaanString("home:adhkar.noneFound"),
                                style = Bayaan.type.body,
                                color = colors.textSecondary,
                            )
                        }
                    }
                } else {
                    AdhkarCategoryDetailScreen(
                        bundle = loadedBundle,
                        uiState = uiState,
                        store = store,
                        assetsRootDir = resolvedAssetsDir,
                        focusDhikrId = activeRoute.focusDhikrId,
                        onBack = ::popRoute,
                        onOpenDhikr = { dhikrId ->
                            pushRoute(
                                AdhkarRoute.Reader(
                                    listId = activeRoute.superId,
                                    superId = activeRoute.superId,
                                    initialDhikrId = dhikrId,
                                    isSaved = false,
                                ),
                            )
                        },
                        modifier = modifier,
                    )
                }
            }

            AdhkarRoute.Saved -> {
                if (!savedLoaded && (!uiState.isLoaded || uiState.favoriteOrder.isNotEmpty())) {
                    Column(
                        modifier = modifier
                            .fillMaxSize()
                            .background(colors.background),
                    ) {
                        AdhkarTopBar(title = savedLabel, onBack = ::popRoute, centerTitle = true)
                        Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                            LoadingIndicator(color = colors.primary)
                        }
                    }
                } else {
                    SavedAdhkarScreen(
                        savedItems = visibleSavedItems,
                        uiState = uiState,
                        store = store,
                        assetsRootDir = resolvedAssetsDir,
                        onBack = ::popRoute,
                        onOpenDhikr = { dhikrId ->
                            pushRoute(
                                AdhkarRoute.Reader(
                                    listId = SAVED_ADHKAR_LIST_ID,
                                    superId = null,
                                    initialDhikrId = dhikrId,
                                    isSaved = true,
                                ),
                            )
                        },
                        modifier = modifier,
                    )
                }
            }

            is AdhkarRoute.Reader -> {
                // Snapshot items ONCE per Reader route entry so un-bookmarking inside the Saved reader
                // never mutates the live HorizontalPager underneath the user until navigating back (`R1-MINOR-2`).
                // The Saved ids are kept with the page, so a restored reader still shows the same dhikr.
                var savedReaderIds by rememberSaveable { mutableStateOf<ArrayList<String>?>(null) }
                var superBundle by remember(activeRoute) {
                    mutableStateOf<FfiSuperCategoryAdhkar?>(
                        if (!activeRoute.isSaved && activeRoute.superId != null) {
                            store.cachedSuperCategory(activeRoute.superId)
                        } else {
                            null
                        },
                    )
                }
                var readerItems by remember(activeRoute) {
                    mutableStateOf<List<FfiDhikrEntry>>(
                        superBundle?.categoryGroups?.flatMap { it.adhkar }.orEmpty(),
                    )
                }
                var readerLoaded by remember(activeRoute) {
                    mutableStateOf(readerItems.isNotEmpty())
                }
                LaunchedEffect(activeRoute, uiState.isLoaded) {
                    if (readerLoaded || !uiState.isLoaded) return@LaunchedEffect
                    if (activeRoute.isSaved) {
                        val ids = savedReaderIds ?: ArrayList(store.state.value.favoriteOrder)
                        savedReaderIds = ids
                        readerItems = store.loadSavedAdhkarAsync(ids)
                        readerLoaded = true
                    } else if (activeRoute.superId != null) {
                        val loaded = store.loadSuperCategoryAsync(activeRoute.superId)
                        superBundle = loaded
                        readerItems = loaded?.categoryGroups?.flatMap { it.adhkar }.orEmpty()
                        readerLoaded = true
                    } else {
                        readerLoaded = true
                    }
                }
                if (!readerLoaded) {
                    Column(
                        modifier = modifier
                            .fillMaxSize()
                            .background(colors.background),
                    ) {
                        AdhkarTopBar(title = bayaanString("home:adhkar.dhikr"), onBack = ::popRoute, centerTitle = true)
                        Box(modifier = Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.Center) {
                            LoadingIndicator(color = colors.primary)
                        }
                    }
                } else {
                    DhikrReaderScreen(
                        items = readerItems,
                        initialDhikrId = activeRoute.initialDhikrId,
                        superCategory = superBundle?.superCategory,
                        listId = activeRoute.listId,
                        isSavedList = activeRoute.isSaved,
                        uiState = uiState,
                        playerState = playerState,
                        positionMs = positionMs,
                        store = store,
                        assetsRootDir = resolvedAssetsDir,
                        onBack = ::popRoute,
                        initialShowTasbeeh = initialShowTasbeeh,
                        modifier = modifier,
                    )
                }
            }
        }
    }
}

// ── 3:2 Bento Hub Surface (`components/AdhkarView.tsx`) ───────────────────────

/**
 * Exact 3:2 Adhkar Bento Hub matching `components/AdhkarView.tsx` & `VISUAL_SPEC_M5_M6_M7.json`:
 * 1. Active `AdhkarSessionPlayer` capsule (if session active)
 * 2. `SavedAdhkarHero` (`150dp`, hidden when `savedCount == 0`)
 * 3. Main **13 super-categories** uniform 3:2 Bento grid (no section header)
 * 4. `"Other"` section header + Other **16 super-categories** uniform 3:2 Bento grid
 *
 * Exposed publicly so Roborazzi visual snapshot tests can snapshot Light, Dark, and RTL Arabic
 * Bento Hubs deterministically.
 */
@Composable
fun AdhkarHubContent(
    uiState: AdhkarUiState,
    assetsRootDir: File?,
    onBack: () -> Unit,
    onOpenSaved: () -> Unit,
    onOpenSuperCategory: (superId: String) -> Unit,
    onOpenPlayingSession: () -> Unit,
    onToggleSessionPlayPause: () -> Unit,
    onStopSession: () -> Unit,
    modifier: Modifier = Modifier,
    onRetry: () -> Unit = {},
) {
    val colors = Bayaan.colors
    val bottomChrome = LocalFloatingChromeBottomPadding.current
    val title = bayaanString("common:terms.adhkar")
    val otherHeader = bayaanString("player:adhkar.otherSection")
    val errorFallback = bayaanString("common:status.error")
    val retryLabel = bayaanString("common:actions.retry")

    Column(
        modifier = modifier
            .fillMaxSize()
            .background(colors.background)
            .testTag("adhkar_bento_hub"),
    ) {
        AdhkarTopBar(title = title, onBack = onBack)

        if (!uiState.isLoaded) {
            Box(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .testTag("adhkar_hub_loading"),
                contentAlignment = Alignment.Center,
            ) {
                LoadingIndicator(color = colors.primary)
            }
            return
        }

        if (uiState.hasLoadError && uiState.allCategories.isEmpty()) {
            Column(
                modifier = Modifier
                    .weight(1f)
                    .fillMaxWidth()
                    .padding(horizontal = 24.dp)
                    .testTag("adhkar_hub_error"),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                // Strictly localized copy (NEVER raw English Rust/UniFFI `uiState.errorMessage`).
                Text(
                    text = errorFallback,
                    style = Bayaan.type.body,
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center,
                )
                Spacer(modifier = Modifier.height(16.dp))
                Button(
                    onClick = onRetry,
                    shape = RoundedCornerShape(12.dp),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = colors.primary,
                        contentColor = colors.onPrimary,
                    ),
                    modifier = Modifier.testTag("adhkar_hub_retry_button"),
                ) {
                    Text(
                        text = retryLabel,
                        style = Bayaan.type.style(size = 14f, weight = FontWeight.SemiBold),
                    )
                }
            }
            return
        }

        BoxWithConstraints(
            modifier = Modifier
                .weight(1f)
                .fillMaxWidth(),
        ) {
            val totalWidth = maxWidth
            val windowWidth = maxWidth.inWindowDp
            val isTablet = windowWidth >= 600.dp

            val horizontalPadding: Dp
            val gap: Dp
            val columns: Int
            val cardWidth: Dp
            val cardHeight: Dp

            if (isTablet) {
                // `pageSpacing` of the window, columns of the pane, all in plain numbers.
                val wholeWindow = LocalConfiguration.current.screenWidthDp
                val margin = if (wholeWindow >= 1280) 40f else tabletPageMarginDp(wholeWindow)
                val space = if (wholeWindow >= 1280) 24f else if (wholeWindow >= 900) 20f else 16f
                horizontalPadding = windowDp(margin)
                gap = windowDp(space)
                columns = adhkarColumns(windowWidth.value, margin, space)
                val available = (totalWidth - horizontalPadding * 2).coerceAtLeast(320.dp)
                cardWidth = (available - gap * (columns - 1)) / columns
                val imageHeight = cardWidth * (2f / 3f)
                cardHeight = imageHeight + 48.dp
            } else {
                horizontalPadding = if (windowWidth < 375.dp) 12.dp else 16.dp
                gap = 8.dp
                columns = 2
                val available = (totalWidth - horizontalPadding * 2).coerceAtLeast(200.dp)
                cardWidth = (available - gap) / 2
                cardHeight = cardWidth * (2f / 3f)
            }

            val mainRows = remember(uiState.mainCategories, columns) {
                uiState.mainCategories.chunked(columns)
            }
            val otherRows = remember(uiState.otherCategories, columns) {
                uiState.otherCategories.chunked(columns)
            }

            LazyColumn(
                modifier = Modifier.fillMaxSize(),
                contentPadding = PaddingValues(
                    // Above zero: the empty first slot must stay in view, or a hero that appears stays hidden.
                    top = 1.dp,
                    bottom = 36.dp + bottomChrome,
                ),
            ) {
                // Permanent top header slot so dynamically appearing session pill or SavedAdhkarHero
                // never shifts `firstVisibleItemIndex` past index 0 and scrolls itself off-screen.
                item(key = "adhkar_hub_top_header") {
                    Column(modifier = Modifier.fillMaxWidth()) {
                        // 1. Active session capsule pill
                        val session = uiState.session
                        if (session != null) {
                            AdhkarSessionPlayer(
                                session = session,
                                illustration = uiState.illustrations[session.listId],
                                assetsRootDir = assetsRootDir,
                                categories = uiState.allCategories,
                                onOpenPlaying = onOpenPlayingSession,
                                onTogglePlayPause = onToggleSessionPlayPause,
                                onStop = onStopSession,
                                modifier = Modifier
                                    .padding(horizontal = horizontalPadding)
                                    .padding(bottom = if (isTablet) 12.dp else 8.dp),
                            )
                        }

                        // 2. Saved Adhkar Hero (only shown when savedCount > 0)
                        val heroTheme = uiState.heroTheme
                        if (uiState.savedCount > 0 && heroTheme != null) {
                            SavedAdhkarHero(
                                savedCount = uiState.savedCount,
                                heroTheme = heroTheme,
                                wide = isTablet,
                                onClick = onOpenSaved,
                                modifier = Modifier
                                    .padding(horizontal = horizontalPadding)
                                    .padding(bottom = if (isTablet) 24.dp else 8.dp),
                            )
                        }
                    }
                }

                // 3. Main 13 super-categories 3:2 Bento grid (no section header)
                items(
                    items = mainRows,
                    key = { row -> "main_row_${row.first().id}" },
                ) { rowItems ->
                    BentoGridRow(
                        items = rowItems,
                        columns = columns,
                        cardWidth = cardWidth,
                        cardHeight = cardHeight,
                        gap = gap,
                        horizontalPadding = horizontalPadding,
                        isTablet = isTablet,
                        uiState = uiState,
                        assetsRootDir = assetsRootDir,
                        onOpenSuperCategory = onOpenSuperCategory,
                    )
                }

                // 4. "Other" section header
                if (otherRows.isNotEmpty()) {
                    item(key = "other_section_header") {
                        Text(
                            text = otherHeader,
                            style = Bayaan.type.style(
                                size = if (isTablet) 22f else 20f,
                                weight = FontWeight.Bold,
                            ),
                            color = colors.text,
                            modifier = Modifier
                                .fillMaxWidth()
                                .padding(horizontal = horizontalPadding)
                                .padding(top = 18.dp, bottom = 12.dp)
                                .testTag("adhkar_other_section_header"),
                        )
                    }

                    // 5. Other 16 super-categories 3:2 Bento grid
                    items(
                        items = otherRows,
                        key = { row -> "other_row_${row.first().id}" },
                    ) { rowItems ->
                        BentoGridRow(
                            items = rowItems,
                            columns = columns,
                            cardWidth = cardWidth,
                            cardHeight = cardHeight,
                            gap = gap,
                            horizontalPadding = horizontalPadding,
                            isTablet = isTablet,
                            uiState = uiState,
                            assetsRootDir = assetsRootDir,
                            onOpenSuperCategory = onOpenSuperCategory,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun BentoGridRow(
    items: List<FfiAdhkarSuperCategory>,
    columns: Int,
    cardWidth: Dp,
    cardHeight: Dp,
    gap: Dp,
    horizontalPadding: Dp,
    isTablet: Boolean,
    uiState: AdhkarUiState,
    assetsRootDir: File?,
    onOpenSuperCategory: (String) -> Unit,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = horizontalPadding)
            .padding(bottom = gap),
        horizontalArrangement = Arrangement.spacedBy(gap),
    ) {
        for (cat in items) {
            AdhkarBentoCard(
                category = cat,
                illustration = uiState.illustrations[cat.id],
                cardWidth = cardWidth,
                cardHeight = cardHeight,
                isTablet = isTablet,
                assetsRootDir = assetsRootDir,
                onClick = { onOpenSuperCategory(cat.id) },
            )
        }
        val missing = (columns - items.size).coerceAtLeast(0)
        repeat(missing) {
            Spacer(modifier = Modifier.width(cardWidth))
        }
    }
}
