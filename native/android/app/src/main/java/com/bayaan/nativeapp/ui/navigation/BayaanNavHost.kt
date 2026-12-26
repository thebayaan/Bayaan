package com.bayaan.nativeapp.ui.navigation

import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.components.BayaanBottomTabBar
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.LocalPageCovered
import com.bayaan.nativeapp.ui.components.TabBarItem
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.components.recordsLastTouch
import com.bayaan.nativeapp.ui.components.skipLayoutWithoutRoom
import com.bayaan.nativeapp.ui.mushaf.LocalOpenContentSettings
import com.bayaan.nativeapp.ui.mushaf.MushafSearchFlash
import com.bayaan.nativeapp.ui.player.FullPlayerSheet
import com.bayaan.nativeapp.ui.player.LocalPlayerShell
import com.bayaan.nativeapp.ui.player.MiniPlayerBar
import com.bayaan.nativeapp.ui.player.PlaybackFailureNotice
import com.bayaan.nativeapp.ui.player.TabletDockedPlayer
import com.bayaan.nativeapp.ui.player.collectMiniPlayerWithoutPosition
import com.bayaan.nativeapp.ui.player.collectStateWithoutPlace
import com.bayaan.nativeapp.ui.player.collectStateWithoutPosition
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.SettingsRoutes
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.ui.theme.RealDensity
import com.bayaan.nativeapp.widget.WidgetCommandDispatcherRegistry
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Single-stack Navigation Compose root host for Bayaan (`origin/develop` strict 5-tab shell):
 *
 * - Owns ONE floating capsule tab bar (at least `55.dp`, `100.dp` radius, `10.dp` side margins)
 *   overlaid at the bottom on phones (`min(widthDp, heightDp) < 600dp`): on the 5 tabs and the
 *   pages pushed from them, not on the reader, its pages or the share card.
 * - The floating capsule mini-player sits `8.dp` above the tab bar and is hidden on `mushaf`,
 *   `share`, and on tablets/unfolded foldables (which dock the player in [BayaanTabletSidebar]).
 * - Full-screen stack routes (`mushaf`, `adhkar`, `reciters`, `browse-reciters`, `browse-surahs`,
 *   `system-playlist/{id}`, `reciters/{id}`, `uploads`, `share/{surah}/{ayah}`) use typed args
 *   ([BayaanRoutes]) and enforce single Mushaf instance reuse on warm deep links.
 * - Restores Mushaf on cold launch when Rust `FfiAppSettingsSnapshot.lastScreenWasMushaf == true`
 *   unless preempted by an incoming deep link or Share-In intent.
 * - Mirrors Mushaf stack slide animation in Arabic RTL (`slide_from_left` in RTL vs
 *   `slide_from_right` in LTR).
 */
@Composable
fun BayaanNavHost(
    repository: BayaanRepository,
    playerBridge: PlayerBridge,
    onLanguageChanged: (LanguageCode) -> Unit,
    modifier: Modifier = Modifier,
    navController: NavHostController = rememberNavController(),
    pendingDeepLink: DeepLinkTarget? = null,
    onDeepLinkConsumed: () -> Unit = {},
    sidebarCollapsed: Boolean = false,
    onToggleSidebarCollapsed: (() -> Unit)? = null,
    screens: BayaanScreenSlots = BayaanScreenSlots(),
    miniPlayerSlot: @Composable (MiniPlayerState, PlayerActions, Modifier) -> Unit = { state, actions, slotModifier ->
        MiniPlayerBar(state = state, actions = actions, modifier = slotModifier)
    },
    fullPlayerSlot: (@Composable (PlayerUiState, PlayerActions, onDismiss: () -> Unit) -> Unit)? = null,
    /** Retained for source compatibility: the queue now lives inside the Full Player (toggle in place). */
    @Suppress("UNUSED_PARAMETER")
    queueSlot: (@Composable (PlayerUiState, PlayerActions, onDismiss: () -> Unit) -> Unit)? = null,
    enableColdMushafRestore: Boolean = true,
    hasIncomingLaunchIntent: Boolean = false,
    onRouteChanged: ((String?) -> Unit)? = null,
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val strings = LocalBayaanStrings.current
    val prefs by repository.observePreferences().collectAsStateWithLifecycle()
    val appSettings by repository.observeAppSettings().collectAsStateWithLifecycle()
    val playerUiState by playerBridge.collectStateWithoutPlace()
    val miniPlayerState by playerBridge.collectMiniPlayerWithoutPosition()

    var showFullPlayer by rememberSaveable { mutableStateOf(false) }
    var openFullPlayerOnQueue by rememberSaveable { mutableStateOf(false) }
    var collectionDestination by remember { mutableStateOf<CollectionDestination>(CollectionDestination.Hub) }
    var collectionNavNonce by rememberSaveable { mutableLongStateOf(0L) }
    var coldRestoreEvaluated by rememberSaveable { mutableStateOf(false) }
    var settingsNavNonce by rememberSaveable { mutableLongStateOf(0L) }
    var persistLastScreenReady by remember { mutableStateOf(false) }
    // Set by a player link that found no track: the previous session may still be loading.
    var awaitingRestoredPlayer by remember { mutableStateOf(false) }
    // Section on show inside Collection, once the screen reports it.
    var visibleCollectionDestination by remember { mutableStateOf<CollectionDestination?>(null) }
    // Collection shows a playlist that was opened from Home, not by the user in Collection.
    var collectionShowsHomePlaylist by rememberSaveable { mutableStateOf(false) }
    val tabStacks = rememberTabStackNavigator(navController)

    // Adhkar replacing the Quran also closes the full player.
    val hasCurrentTrack = playerUiState.hasQuranTrack
    val fullPlayerVisible = showFullPlayer && hasCurrentTrack
    LaunchedEffect(hasCurrentTrack, showFullPlayer) {
        // Otherwise the next track would open the player by itself.
        if (!hasCurrentTrack) showFullPlayer = false
    }

    // Adhkar and reciter links live in the Home tab (`app/(tabs)/(a.home)`), whichever tab is open.
    val openHomeTabForLink: () -> Unit = remember(tabStacks) {
        { if (tabStacks.ownerTab() != BayaanRoutes.HOME) tabStacks.showHomeRootKeepingTabs() }
    }

    val navigateToMushafRoute: (String) -> Unit = remember(navController) {
        { route ->
            showFullPlayer = false
            val hasMushafOnBackStack =
                BayaanRoutes.routeBase(navController.currentDestination?.route) == "mushaf" ||
                    runCatching { navController.getBackStackEntry(BayaanRoutes.MUSHAF_PATTERN) }.isSuccess
            navController.navigate(route) {
                if (hasMushafOnBackStack) {
                    popUpTo(BayaanRoutes.MUSHAF_PATTERN) { inclusive = true }
                }
                launchSingleTop = true
            }
        }
    }

    val navigateToMushafPageWithWord: (Int, VerseKey?, Int?, RewayahId?) -> Unit = remember(navigateToMushafRoute) {
        { page, verse, wordPosition, rewayah ->
            navigateToMushafRoute(BayaanRoutes.mushaf(page, verse, wordPosition, rewayah))
        }
    }

    val navigateToMushafPage: (Int, VerseKey?) -> Unit = remember(navigateToMushafPageWithWord) {
        { page, verse -> navigateToMushafPageWithWord(page, verse, null, null) }
    }

    val navigateToVerse: (VerseKey) -> Unit = remember(repository, prefs.mushafScript, navigateToMushafPage) {
        { verseKey ->
            scope.launch {
                val page = repository.getPageForVerse(verseKey, prefs.mushafScript)
                withContext(Dispatchers.Main.immediate) {
                    navigateToMushafPage(page.coerceIn(1, BayaanRoutes.MUSHAF_TOTAL_PAGES), verseKey)
                }
            }
        }
    }

    val openQuranHit: (VerseKey, List<Int>) -> Unit =
        remember(repository, prefs.mushafScript, navigateToMushafPage) {
            { verseKey, words ->
                scope.launch {
                    val page = repository.getPageForVerse(verseKey, prefs.mushafScript)
                    withContext(Dispatchers.Main.immediate) {
                        MushafSearchFlash.offer(verseKey, words)
                        navigateToMushafPage(page, verseKey)
                    }
                }
            }
        }

    val showCollectionAt: (CollectionDestination) -> Unit = remember {
        { destination ->
            collectionDestination = destination
            collectionShowsHomePlaylist = destination is CollectionDestination.PlaylistDetail
            visibleCollectionDestination = null
            collectionNavNonce += 1L
        }
    }

    val selectTab: (String) -> Unit = remember(tabStacks, showCollectionAt) {
        { route ->
            if (BayaanRoutes.isTopLevel(route)) {
                if (route == BayaanRoutes.COLLECTION &&
                    collectionShowsHomePlaylist &&
                    tabStacks.ownerTab() != BayaanRoutes.COLLECTION
                ) {
                    tabStacks.forgetTab(BayaanRoutes.COLLECTION)
                    showCollectionAt(CollectionDestination.Hub)
                }
                // Collection saves its own stack. A past link must not decide where it starts anew.
                if (route == BayaanRoutes.COLLECTION) collectionDestination = CollectionDestination.Hub
                tabStacks.selectTab(route)
            }
        }
    }

    // A press on the tab on show returns to its first screen, also from the sub-screens that
    // Collection and Settings keep inside their single route.
    val onTabPress: (String) -> Unit = remember(tabStacks, selectTab, showCollectionAt) {
        { route ->
            val alreadyOnTab = tabStacks.ownerTab() == route
            selectTab(route)
            if (alreadyOnTab) {
                when (route) {
                    BayaanRoutes.COLLECTION -> if (visibleCollectionDestination != CollectionDestination.Hub) {
                        showCollectionAt(CollectionDestination.Hub)
                    }
                    BayaanRoutes.SETTINGS -> settingsNavNonce += 1L
                }
            }
        }
    }

    val collectionDestinationObserver: (CollectionDestination) -> Unit = remember {
        { destination ->
            visibleCollectionDestination = destination
            if (destination !is CollectionDestination.PlaylistDetail) collectionShowsHomePlaylist = false
        }
    }

    val openReciterDetail: (String, String?, Int?, Int?) -> Unit = remember(navController) {
        { reciterId, rewayatId, surahId, startSeconds ->
            showFullPlayer = false
            val alreadyOnDetail = BayaanRoutes.routeBase(navController.currentDestination?.route) == BayaanRoutes.RECITERS &&
                navController.currentDestination?.route == BayaanRoutes.RECITER_DETAIL_PATTERN
            navController.navigate(
                BayaanRoutes.reciterDetail(
                    reciterId = reciterId,
                    rewayatId = rewayatId,
                    surahId = surahId,
                    startSeconds = startSeconds,
                ),
            ) {
                if (alreadyOnDetail) {
                    popUpTo(BayaanRoutes.RECITER_DETAIL_PATTERN) { inclusive = true }
                }
                launchSingleTop = true
            }
        }
    }

    val navigateToAdhkar: (String?, String?, Boolean, Boolean) -> Unit = remember(navController) {
        { categoryId, dhikrId, openSaved, focusInList ->
            showFullPlayer = false
            val alreadyOnAdhkar = BayaanRoutes.routeBase(navController.currentDestination?.route) == BayaanRoutes.ADHKAR
            navController.navigate(
                BayaanRoutes.adhkar(
                    categoryId = categoryId,
                    dhikrId = dhikrId,
                    openSaved = openSaved,
                    focusInList = focusInList,
                ),
            ) {
                if (alreadyOnAdhkar) {
                    popUpTo(BayaanRoutes.ADHKAR_PATTERN) { inclusive = true }
                }
                launchSingleTop = true
            }
        }
    }

    val openAdhkarTarget: (String?, String?, Boolean) -> Unit = remember(navigateToAdhkar) {
        { categoryId, dhikrId, openSaved -> navigateToAdhkar(categoryId, dhikrId, openSaved, false) }
    }

    val openUploadsWithOrganize: (String?) -> Unit = remember(navController) {
        { organizeUploadId ->
            showFullPlayer = false
            val alreadyOnUploads = BayaanRoutes.routeBase(navController.currentDestination?.route) == BayaanRoutes.UPLOADS
            navController.navigate(BayaanRoutes.uploads(organizeUploadId)) {
                if (alreadyOnUploads) {
                    popUpTo(BayaanRoutes.UPLOADS_PATTERN) { inclusive = true }
                }
                launchSingleTop = true
            }
        }
    }

    val openBrowseReciters: (BayaanRoutes.BrowseRecitersArgs) -> Unit = remember(navController) {
        { args ->
            showFullPlayer = false
            navController.navigate(BayaanRoutes.browseReciters(args)) { launchSingleTop = true }
        }
    }

    val openCollectionDestination: (CollectionDestination) -> Unit = remember(tabStacks, showCollectionAt) {
        { destination ->
            showFullPlayer = false
            showCollectionAt(destination)
            tabStacks.openTabAtRoot(BayaanRoutes.COLLECTION)
        }
    }

    val openSettingsPage: (String) -> Unit = remember(navController, selectTab) {
        { route ->
            showFullPlayer = false
            if (route == SettingsRoutes.TRANSLATIONS) {
                navController.navigate(BayaanRoutes.settingsPage(route)) { launchSingleTop = true }
            } else {
                selectTab(BayaanRoutes.SETTINGS)
            }
        }
    }

    val navActions = remember(
        navController,
        navigateToMushafPage,
        navigateToVerse,
        selectTab,
        openReciterDetail,
        openAdhkarTarget,
        openUploadsWithOrganize,
        openBrowseReciters,
        openCollectionDestination,
        openSettingsPage,
    ) {
        BayaanNavActions(
            back = tabStacks::leavePage,
            selectTab = selectTab,
            openMushafPage = navigateToMushafPage,
            openMushafSurah = { page, surah ->
                navigateToMushafRoute(BayaanRoutes.mushaf(page, openedSurah = surah))
            },
            openVerse = navigateToVerse,
            openQuranHit = openQuranHit,
            openReciters = {
                showFullPlayer = false
                navController.navigate(BayaanRoutes.RECITERS) { launchSingleTop = true }
            },
            openReciter = { id -> openReciterDetail(id, null, null, null) },
            openReciterDetail = openReciterDetail,
            openBrowseReciters = openBrowseReciters,
            openBrowseSurahs = {
                showFullPlayer = false
                navController.navigate(BayaanRoutes.BROWSE_SURAHS) { launchSingleTop = true }
            },
            openSystemPlaylist = { playlistId ->
                showFullPlayer = false
                navController.navigate(BayaanRoutes.systemPlaylist(playlistId)) { launchSingleTop = true }
            },
            openPlaylist = { playlistId ->
                showFullPlayer = false
                navController.navigate(BayaanRoutes.playlist(playlistId)) { launchSingleTop = true }
            },
            openAdhkar = { category -> openAdhkarTarget(category, null, false) },
            openAdhkarTarget = openAdhkarTarget,
            openUploads = { openUploadsWithOrganize(null) },
            openUploadsWithOrganize = openUploadsWithOrganize,
            openCollectionDestination = openCollectionDestination,
            openShareCard = { verse, end ->
                navController.navigate(BayaanRoutes.shareCard(verse, end)) { launchSingleTop = true }
            },
            openSettingsPage = openSettingsPage,
        )
    }

    val playerActions = remember(playerBridge, navigateToVerse) {
        playerBridge.createActions(
            // The player comes back as it was left.
            onOpenFullPlayer = { showFullPlayer = true },
            onOpenQueue = {
                openFullPlayerOnQueue = true
                showFullPlayer = true
            },
            onJumpToMushaf = { surah, ayah ->
                showFullPlayer = false
                navigateToVerse(VerseKey(surah, ayah))
            },
        )
    }

    val backStackEntry by navController.currentBackStackEntryAsState()
    val currentRoute = backStackEntry?.destination?.route

    // Cold-launch ReaderRestore parity (`ANDROID_SPEC.md` §3.1):
    // Restores Mushaf at `mushaf-session.lastReadPage` when `lastScreenWasMushaf == true`
    // unless preempted by an incoming deep link or Share-In intent. Wait until `NavHost`
    // has attached its `LifecycleOwner` and emitted its initial destination (`currentRoute != null`)
    // so the restored `NavBackStackEntry` never gets pushed while the graph is still INITIALIZED.
    val hostLifecycleOwner = androidx.lifecycle.compose.LocalLifecycleOwner.current
    LaunchedEffect(enableColdMushafRestore, hasIncomingLaunchIntent, currentRoute != null) {
        if (currentRoute == null) return@LaunchedEffect
        withContext(Dispatchers.Main.immediate) {
            if (!coldRestoreEvaluated) {
                coldRestoreEvaluated = true
                if (enableColdMushafRestore &&
                    !hasIncomingLaunchIntent &&
                    pendingDeepLink == null &&
                    appSettings.lastScreenWasMushaf
                ) {
                    val restoredPage = runCatching { repository.getLastReadPage() }.getOrDefault(1)
                    if (hostLifecycleOwner.lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.CREATED)) {
                        navigateToMushafPage(restoredPage.coerceIn(1, BayaanRoutes.MUSHAF_TOTAL_PAGES), null)
                    }
                }
            }
            persistLastScreenReady = true
        }
    }

    // Deep-link, App Link, Share-In, and Widget command routing.
    LaunchedEffect(pendingDeepLink, prefs.mushafScript) {
        withContext(Dispatchers.Main.immediate) {
            // A link's `rewayah` never changes the saved one. The React Native app saves it; not doing so is
            // the native apps' own decision (RC-12, D4-27; `BayaanRootView+DeepLinks.swift`).
            when (val target = pendingDeepLink) {
                is DeepLinkTarget.MushafPage -> {
                    val page = target.page ?: runCatching { repository.getLastReadPage() }.getOrDefault(1)
                    navigateToMushafRoute(
                        BayaanRoutes.mushaf(page, rewayah = target.rewayah, openedSurah = target.surah),
                    )
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.QuranVerse -> {
                    val page = repository.getPageForVerse(target.verseKey, prefs.mushafScript)
                    navigateToMushafPageWithWord(
                        page.coerceIn(1, BayaanRoutes.MUSHAF_TOTAL_PAGES),
                        target.verseKey,
                        // With a non-Hafs rewayah the word is part of the verse's address,
                        // not a request to study it (`utils/shareUtils.ts`).
                        target.wordPosition.takeIf {
                            target.rewayah == null || target.rewayah == RewayahId.HAFS
                        },
                        target.rewayah,
                    )
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.Reciter -> {
                    openHomeTabForLink()
                    navActions.openReciterDetail(
                        target.reciterId,
                        target.rewayah,
                        target.surah,
                        target.startSeconds,
                    )
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.Adhkar -> {
                    openHomeTabForLink()
                    navigateToAdhkar(
                        target.categoryId,
                        target.dhikrId,
                        target.openSaved,
                        target.focusInList,
                    )
                    onDeepLinkConsumed()
                }
                DeepLinkTarget.AdhkarPlaying -> {
                    openHomeTabForLink()
                    // The session outlives its audio: a stopped or finished one is not playing.
                    val activeSession = playerUiState.adhkarSession.takeIf {
                        playerUiState.activeSource == AudioSourceKind.ADHKAR &&
                            playerUiState.status != PlaybackStatus.ENDED &&
                            playerUiState.status != PlaybackStatus.IDLE
                    }
                    if (activeSession != null) {
                        val dhikrId = activeSession.currentTrack?.id
                            ?.trim()
                            ?.removePrefix("adhkar:")
                            ?.takeIf { it.isNotEmpty() }
                        navActions.openAdhkarTarget(
                            activeSession.categoryId,
                            dhikrId,
                            activeSession.categoryId.equals("saved", ignoreCase = true),
                        )
                    } else {
                        val restored = resolvePersistedAdhkarPlayingTarget(
                            context = context,
                            repository = repository,
                        )
                        if (restored != null) {
                            navActions.openAdhkarTarget(
                                restored.first,
                                restored.second,
                                restored.first.equals("saved", ignoreCase = true),
                            )
                        } else {
                            navActions.openAdhkarTarget(null, null, false)
                        }
                    }
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.CollectionSection -> {
                    if (target.section.equals("uploads", ignoreCase = true)) {
                        navActions.openUploadsWithOrganize(null)
                    } else {
                        navActions.openCollectionDestination(
                            CollectionDestination.fromDeepLinkSection(target.section),
                        )
                    }
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.Uploads -> {
                    navActions.openUploadsWithOrganize(target.organizeUploadId)
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.WidgetCommand -> {
                    withContext(Dispatchers.IO) {
                        runCatching {
                            WidgetCommandDispatcherRegistry.current()
                                .dispatch(context.applicationContext, target.command, "")
                        }
                    }
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.Tab -> {
                    showFullPlayer = false
                    // A link to a tab means the tab itself, not a page that was left open in it.
                    when (target.route) {
                        BayaanRoutes.HOME -> tabStacks.showHomeRootKeepingTabs()
                        BayaanRoutes.COLLECTION -> openCollectionDestination(CollectionDestination.Hub)
                        else -> {
                            if (target.route == BayaanRoutes.SETTINGS) settingsNavNonce += 1L
                            tabStacks.openTabAtRoot(target.route)
                        }
                    }
                    onDeepLinkConsumed()
                }
                DeepLinkTarget.OpenPlayer -> {
                    if (playerUiState.hasQuranTrack) {
                        openFullPlayerOnQueue = false
                        showFullPlayer = true
                    } else {
                        showFullPlayer = false
                        tabStacks.goToHomeRoot()
                        awaitingRestoredPlayer = true
                    }
                    onDeepLinkConsumed()
                }
                null -> Unit
            }
        }
    }

    LaunchedEffect(awaitingRestoredPlayer) {
        if (!awaitingRestoredPlayer) return@LaunchedEffect
        val restored = withTimeoutOrNull(RESTORED_PLAYER_WAIT_MS) {
            snapshotFlow { playerUiState }.first { it.hasQuranTrack && !it.isLoadingTrack }
        }
        // A restored session is paused. A playing track was just started by the user.
        if (restored != null &&
            !restored.isActivelyPlaying &&
            navController.currentDestination?.route == BayaanRoutes.HOME
        ) {
            openFullPlayerOnQueue = false
            showFullPlayer = true
        }
        awaitingRestoredPlayer = false
    }

    // Notify host immediately on destination changes (synchronously as NavHost attaches/navigates).
    DisposableEffect(navController, tabStacks, onRouteChanged) {
        val listener = androidx.navigation.NavController.OnDestinationChangedListener { _, destination, _ ->
            tabStacks.onDestinationChanged(destination)
            if (destination.route != BayaanRoutes.HOME) awaitingRestoredPlayer = false
            onRouteChanged?.invoke(destination.route)
        }
        navController.addOnDestinationChangedListener(listener)
        navController.currentDestination?.route?.let { route ->
            onRouteChanged?.invoke(route)
        }
        onDispose {
            navController.removeOnDestinationChangedListener(listener)
        }
    }

    // Persist `lastScreenWasMushaf` strictly in Rust UserDb + notify host (orientation).
    LaunchedEffect(currentRoute, persistLastScreenReady) {
        if (currentRoute != null) {
            onRouteChanged?.invoke(currentRoute)
        }
        if (persistLastScreenReady && currentRoute != null &&
            BayaanRoutes.routeBase(currentRoute) != BayaanRoutes.SETTINGS_PAGE
        ) {
            val isMushaf = BayaanRoutes.routeBase(currentRoute) == "mushaf"
            if (appSettings.lastScreenWasMushaf != isMushaf) {
                runCatching {
                    repository.updateAppSettings(
                        appSettingsPatch().copy(lastScreenWasMushaf = isMushaf),
                    )
                }
            }
        }
    }

    val configuration = LocalConfiguration.current
    val widthDp = configuration.screenWidthDp
    val heightDp = configuration.screenHeightDp
    val isTablet = TabletLayout.usesSidebar(widthDp, heightDp)
    val canExpandRail = TabletLayout.usesLabelledRail(widthDp, collapsed = false)
    val labelledRail = TabletLayout.usesLabelledRail(widthDp, collapsed = sidebarCollapsed)
    val chrome = BayaanRoutes.chromeFor(currentRoute, isTablet)
    val showMini = chrome.showMiniPlayer && miniPlayerState.showsQuranPlayer
    val isMushafRoute = BayaanRoutes.routeBase(currentRoute) == "mushaf"
    val coversShell = BayaanRoutes.coversShell(currentRoute)
    val activeTab = activeTabKey(currentRoute, tabStacks.ownerTab())
    val tabs = TopLevelTab.all
    val tabItems = remember(strings) {
        tabs.map { tab ->
            TabBarItem(
                key = tab.route,
                label = strings.get(tab.i18nKey, fallback = tab.fallbackLabel),
                icon = tab.icon,
            )
        }
    }

    val density = LocalDensity.current
    val navInset: Dp = with(density) { WindowInsets.navigationBars.getBottom(density).toDp() }
    // Taller than the minimum at large font sizes.
    var tabBarHeight by remember { mutableStateOf(BayaanDimens.TabBarHeight) }
    var miniPlayerHeight by remember { mutableStateOf(BayaanDimens.MiniPlayerHeight) }
    val contentBottom: Dp = if (isTablet) {
        if (isMushafRoute) 0.dp else navInset
    } else {
        when {
            chrome.showTabBar && showMini -> navInset + tabBarHeight +
                BayaanDimens.MiniPlayerGapAboveTabBar + miniPlayerHeight + 8.dp
            chrome.showTabBar -> navInset + tabBarHeight + 8.dp
            showMini -> navInset + miniPlayerHeight + 16.dp
            isMushafRoute -> 0.dp
            else -> navInset
        }
    }

    val destinationScope = remember(
        repository,
        playerBridge,
        navActions,
        onLanguageChanged,
        collectionDestination,
        collectionNavNonce,
    ) {
        BayaanDestinationScope(
            repository = repository,
            playerBridge = playerBridge,
            actions = navActions,
            onLanguageChanged = onLanguageChanged,
            collectionDestination = collectionDestination,
            collectionNavNonce = collectionNavNonce,
        )
    }

    val openContentManager: () -> Unit = remember(openSettingsPage) {
        { openSettingsPage(SettingsRoutes.TRANSLATIONS) }
    }
    val outerPlayerShell = LocalPlayerShell.current
    val playerShell = remember(outerPlayerShell, navController, navActions, openContentManager, context, repository) {
        val app = context.applicationContext as? BayaanApplication
        outerPlayerShell.copy(
            openReciter = { reciterId ->
                val current = navController.currentBackStackEntry
                val isOnProfile = current?.destination?.route == BayaanRoutes.RECITER_DETAIL_PATTERN &&
                    current.arguments?.getString(BayaanRoutes.ARG_RECITER_ID) == reciterId
                if (isOnProfile) showFullPlayer = false else navActions.openReciter(reciterId)
            },
            openSurahInMushaf = { surah ->
                showFullPlayer = false
                scope.launch { openSurahInReader(repository, navActions, surah) }
            },
            openContentSettings = openContentManager,
            onSelectAppearanceMode = outerPlayerShell.onSelectAppearanceMode
                ?: app?.let { bayaan ->
                    { mode: AppearanceMode ->
                        bayaan.settingsBridge.update { it.copy(appearanceMode = mode) }
                    }
                },
            onSetTransliterationFontScale = outerPlayerShell.onSetTransliterationFontScale
                ?: app?.let { bayaan ->
                    { scale: Float ->
                        bayaan.settingsBridge.update { it.copy(transliterationFontScale = scale) }
                    }
                },
        )
    }

    CompositionLocalProvider(
        LocalBayaanRepository provides repository,
        LocalPlayerShell provides playerShell,
        LocalOpenContentSettings provides openContentManager,
        LocalFloatingChromeBottomPadding provides contentBottom,
        LocalBayaanNavActions provides navActions,
        LocalCollectionDestinationObserver provides collectionDestinationObserver,
    ) {
        Box(
            modifier = modifier
                .fillMaxSize()
                .background(Bayaan.colors.background)
                .recordsLastTouch()
                .skipLayoutWithoutRoom(),
        ) {
            Row(modifier = Modifier.fillMaxSize()) {
                if (isTablet && !coversShell) {
                    RealDensity {
                        BayaanShellSidebar(
                            items = tabItems,
                            currentRoute = currentRoute,
                            ownerTab = activeTab,
                            visibleSection = visibleCollectionDestination,
                            requestedSection = collectionDestination,
                            actions = navActions,
                            onTabPress = onTabPress,
                            showHomeRoot = tabStacks::showHomeRootKeepingTabs,
                            labelled = labelledRail,
                            widthDp = widthDp,
                            canToggleCollapse = canExpandRail && onToggleSidebarCollapsed != null,
                            onToggleCollapsed = onToggleSidebarCollapsed,
                            modifier = Modifier.testTag("bayaan_tablet_sidebar"),
                            dockedPlayer = if (miniPlayerState.showsQuranPlayer) {
                                {
                                    TabletDockedPlayer(
                                        state = miniPlayerState,
                                        actions = playerActions,
                                        labelled = labelledRail,
                                    )
                                }
                            } else {
                                null
                            },
                        )
                    }
                }
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxSize(),
                ) {
                    CompositionLocalProvider(LocalPageCovered provides fullPlayerVisible) {
                        BayaanNavGraph(
                            navController = navController,
                            destinationScope = destinationScope,
                            settingsNavNonce = settingsNavNonce,
                            screens = screens,
                            // Level 5 Back priority: a tab's first page returns to Home. The full player closes first.
                            onTabRootBack = if (fullPlayerVisible) null else ({ selectTab(BayaanRoutes.HOME) }),
                            onPageBack = if (fullPlayerVisible) null else tabStacks::leavePage,
                        )
                    }
                }
            }

            if (!isTablet && (chrome.showTabBar || showMini)) {
                Column(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .padding(horizontal = BayaanDimens.FloatingHorizontalMargin)
                        .navigationBarsPadding(),
                ) {
                    if (showMini) {
                        // Its sizes are plain numbers in RN too.
                        RealDensity {
                            miniPlayerSlot(
                                miniPlayerState,
                                playerActions,
                                Modifier
                                    .fillMaxWidth()
                                    .onSizeChanged { miniPlayerHeight = with(density) { it.height.toDp() } },
                            )
                        }
                        Spacer(
                            modifier = Modifier.height(
                                if (chrome.showTabBar) BayaanDimens.MiniPlayerGapAboveTabBar else 8.dp,
                            ),
                        )
                    }
                    if (chrome.showTabBar) {
                        BayaanBottomTabBar(
                            items = tabItems,
                            selectedKey = activeTab,
                            onSelect = { item -> onTabPress(item.key) },
                            modifier = Modifier
                                .testTag("bayaan_bottom_tab_bar")
                                .onSizeChanged { tabBarHeight = with(density) { it.height.toDp() } },
                        )
                    }
                }
            }

            // One notice for every screen without its own: the reader and the full player show theirs, which
            // are not repeated here.
            val failure = playerUiState.playbackFailureNotice
            val notice = playerUiState.activeNotice
            var failureSeenElsewhere by remember { mutableStateOf(failure) }
            var noticeSeenElsewhere by remember { mutableStateOf(notice) }
            LaunchedEffect(failure, notice, isMushafRoute, fullPlayerVisible) {
                if (isMushafRoute || fullPlayerVisible) {
                    failureSeenElsewhere = failure
                    noticeSeenElsewhere = notice
                }
            }
            if (!isMushafRoute && !fullPlayerVisible) {
                PlaybackFailureNotice(
                    state = playerUiState.copy(
                        playbackFailureNotice = failure.takeIf { it != failureSeenElsewhere },
                        errorMessage = null,
                        activeNotice = notice.takeIf { it != noticeSeenElsewhere },
                    ),
                    onRetry = playerActions.onTogglePlayPause,
                    onDismissFailure = playerActions.onDismissPlaybackFailure,
                    onDismissNotice = playerActions.onDismissActiveNotice,
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .statusBarsPadding()
                        .padding(horizontal = 16.dp, vertical = 8.dp),
                    // The banner is on screen: a system toast would say the same a second time.
                    emitNativeToastOnFailure = false,
                )
            }

            // Level 3 Back priority fallback for custom player slots; real `FullPlayerSheet`
            // registers its own inner `BackHandler` (LIFO priority) stepping through
            // verseSheet -> sheet -> queue -> immersive -> onDismiss.
            BackHandler(enabled = fullPlayerVisible) {
                showFullPlayer = false
            }

            val fullPlayerPaneTitle = strings.get(
                "player:queue.nowPlaying",
                fallback = "Now Playing",
            )
            AnimatedVisibility(
                visible = fullPlayerVisible,
                enter = slideInVertically(initialOffsetY = { it }) + fadeIn(),
                exit = slideOutVertically(targetOffsetY = { it }) + fadeOut(),
                modifier = Modifier
                    .testTag("bayaan_full_player_overlay")
                    .semantics { paneTitle = fullPlayerPaneTitle }
                    // Taps on empty parts of the player must not reach the pages and bars behind it.
                    .pointerInput(Unit) {},
            ) {
                val dismiss: () -> Unit = { showFullPlayer = false }
                // Keeps the last track on screen while the player slides out after the queue is dismissed.
                val livePlayerState by playerBridge.collectStateWithoutPosition()
                val lastPlayerState = remember { arrayOf(livePlayerState) }
                if (livePlayerState.hasQuranTrack) lastPlayerState[0] = livePlayerState
                val shownPlayerState = lastPlayerState[0]
                if (fullPlayerSlot != null) {
                    fullPlayerSlot(shownPlayerState, playerActions, dismiss)
                } else {
                    FullPlayerSheet(
                        state = shownPlayerState,
                        actions = playerActions,
                        onDismiss = dismiss,
                        startWithQueue = openFullPlayerOnQueue,
                        onQueueShownChange = { openFullPlayerOnQueue = it },
                        positionMs = rememberShownPosition(playerBridge),
                    )
                }
            }
        }
    }
}

/** The position of the Quran track. Holds the last one while the player slides out after the track is gone. */
@Composable
private fun rememberShownPosition(playerBridge: PlayerBridge): () -> Long {
    val live = playerBridge.uiState.collectAsStateWithLifecycle()
    return remember(live) {
        var last = 0L
        {
            val state = live.value
            if (state.hasQuranTrack) last = state.positionMs
            last
        }
    }
}

/** How long a player link that found no track waits for the previous session to load. */
private const val RESTORED_PLAYER_WAIT_MS: Long = 5_000L
