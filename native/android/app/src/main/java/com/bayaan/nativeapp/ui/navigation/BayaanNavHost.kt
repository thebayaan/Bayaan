package com.bayaan.nativeapp.ui.navigation

import android.os.Build
import android.content.Context
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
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
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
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
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.bayaan.core.ffi.FfiDeepLinkThemeHint
import com.bayaan.core.ffi.FfiWidgetCommand
import com.bayaan.nativeapp.R
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.BayaanRepository
import com.bayaan.nativeapp.core.MiniPlayerState
import com.bayaan.nativeapp.core.PlayerActions
import com.bayaan.nativeapp.core.PlayerBridge
import com.bayaan.nativeapp.core.PlayerUiState
import com.bayaan.nativeapp.core.appSettingsPatch
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.MushafScript
import com.bayaan.nativeapp.core.model.PlaybackStatus
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.core.toFfi
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.ui.collection.CollectionDestination
import com.bayaan.nativeapp.ui.components.BayaanBottomTabBar
import com.bayaan.nativeapp.ui.components.LocalBayaanRepository
import com.bayaan.nativeapp.ui.components.LocalFloatingChromeBottomPadding
import com.bayaan.nativeapp.ui.components.TabBarItem
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.components.icons.BayaanIcon
import com.bayaan.nativeapp.ui.mushaf.LocalOpenContentSettings
import com.bayaan.nativeapp.ui.mushaf.MushafSearchFlash
import com.bayaan.nativeapp.ui.player.FullPlayerSheet
import com.bayaan.nativeapp.ui.player.LocalPlayerShell
import com.bayaan.nativeapp.ui.player.MiniPlayerBar
import com.bayaan.nativeapp.ui.player.PlaybackFailureNotice
import com.bayaan.nativeapp.ui.player.TabletDockedPlayer
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.SettingsRoutes
import com.bayaan.nativeapp.ui.theme.Bayaan
import com.bayaan.nativeapp.ui.theme.BayaanDimens
import com.bayaan.nativeapp.widget.WidgetCommandDispatcherRegistry
import com.bayaan.nativeapp.widget.WidgetEngineLocator
import java.util.TimeZone
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import org.json.JSONObject

/**
 * Strictly the 5 `origin/develop` top-level tabs hosted inside the single root `NavHost`
 * (`develop-ref/app/(tabs)/_layout.tsx:170-180`).
 *
 * Mushaf is always a full-screen stack route above tabs (never a tab), and no 6th `Hifz`
 * tab or `Khatmah` route exists in `origin/develop`.
 */
enum class TopLevelTab(
    val route: String,
    val labelResId: Int,
    val fallbackLabel: String,
    val icon: BayaanIcon,
    val i18nKey: String,
) {
    HOME(BayaanRoutes.HOME, R.string.nav_home, "Home", BayaanIcon.Home, "common:tabs.home"),
    SURAHS(BayaanRoutes.SURAHS, R.string.nav_surahs, "Surahs", BayaanIcon.Quran, "common:tabs.surahs"),
    SEARCH(BayaanRoutes.SEARCH, R.string.nav_search, "Search", BayaanIcon.Search, "common:tabs.search"),
    COLLECTION(BayaanRoutes.COLLECTION, R.string.nav_collection, "Collection", BayaanIcon.Collection, "common:tabs.collection"),
    SETTINGS(BayaanRoutes.SETTINGS, R.string.nav_settings, "Settings", BayaanIcon.Settings, "common:tabs.settings");

    companion object {
        /** Strictly the 5 `origin/develop` tabs in canonical order. */
        val all: List<TopLevelTab> = entries
    }
}

/**
 * Authoritative 6-level Android hardware-Back / system-gesture priority contract matching
 * `ANDROID_SPEC.md` §3.2 and `develop-ref` (`VerseActionsSheet`, `PlayerHost`, `MushafSearchView`,
 * `MainActivity.kt:52-64`):
 *
 * 1. [SUB_SHEET]: `VerseActionsSheet` sub-screen (`tafseer`, `share`, `note`, `words`, `similar`,
 *    `phrases`, etc.) -> step back to Actions Hub.
 * 2. [HUB_OR_MODAL]: Actions Hub / `ModalBottomSheet` / `AdaptiveActionSheet` / `WhatsNewModal` /
 *    `ShareCardSheet` -> dismiss modal.
 * 3. [FULL_PLAYER]: Full Player -> exit `isImmersive` / queue / control sheet first, then collapse
 *    to MiniPlayer.
 * 4. [READER_OR_DETAIL]: Mushaf `MushafSearchView` (clear focus -> close search) or active detail /
 *    reader stack route (`mushaf`, `reciterDetail`, `browseAll`, `systemPlaylist`, `adhkar`,
 *    `uploads`, sub-screen inside `Collection` or `Settings`) -> pop to tab root.
 * 5. [TAB_ROOT_TO_HOME]: Non-Home top-level tab root (`Surahs`, `Search`, `Collection`, `Settings`)
 *    -> switch back to `Home`.
 * 6. [HOME_ROOT_BACKGROUND]: Root `Home` screen -> on API <= 30 `moveTaskToBack(false)`, on
 *    API >= 31 delegate to system default backgrounding (Predictive Back safe).
 */
enum class BayaanBackStackLevel(val priority: Int) {
    SUB_SHEET(1),
    HUB_OR_MODAL(2),
    FULL_PLAYER(3),
    READER_OR_DETAIL(4),
    TAB_ROOT_TO_HOME(5),
    HOME_ROOT_BACKGROUND(6),
}

/** Snapshot of active shell layers evaluated by [BayaanBackStackPolicy.resolve]. */
data class BayaanBackStackSnapshot(
    val hasVerseActionsSubScreen: Boolean = false,
    val hasHubOrModalSheetOpen: Boolean = false,
    val isFullPlayerOpen: Boolean = false,
    val hasReaderSearchOrDetailOnStack: Boolean = false,
    val currentRoute: String? = BayaanRoutes.HOME,
)

/** Action produced by Level-6 root back handling. */
enum class RootBackAction {
    MOVE_TASK_TO_BACK,
    SYSTEM_DEFAULT,
}

/** Pure policy resolving the exact 6-level Android Back priority for runtime & unit tests. */
object BayaanBackStackPolicy {
    fun resolve(snapshot: BayaanBackStackSnapshot): BayaanBackStackLevel = when {
        snapshot.hasVerseActionsSubScreen -> BayaanBackStackLevel.SUB_SHEET
        snapshot.hasHubOrModalSheetOpen -> BayaanBackStackLevel.HUB_OR_MODAL
        snapshot.isFullPlayerOpen -> BayaanBackStackLevel.FULL_PLAYER
        snapshot.hasReaderSearchOrDetailOnStack ||
            (snapshot.currentRoute != null && !BayaanRoutes.isTopLevel(snapshot.currentRoute)) ->
            BayaanBackStackLevel.READER_OR_DETAIL
        BayaanRoutes.isTopLevel(snapshot.currentRoute) &&
            snapshot.currentRoute != BayaanRoutes.HOME ->
            BayaanBackStackLevel.TAB_ROOT_TO_HOME
        else -> BayaanBackStackLevel.HOME_ROOT_BACKGROUND
    }

    /**
     * Matches `develop-ref/android/app/src/main/java/com/bayaan/app/MainActivity.kt:52-64`:
     * API <= 30 (`Build.VERSION_CODES.R`) explicitly moves the root task to background instead of
     * finishing the Activity, aligning with Android 12+ (API >= 31) default back behavior.
     */
    fun rootBackActionForSdk(sdkInt: Int = Build.VERSION.SDK_INT): RootBackAction =
        if (sdkInt <= Build.VERSION_CODES.R) {
            RootBackAction.MOVE_TASK_TO_BACK
        } else {
            RootBackAction.SYSTEM_DEFAULT
        }
}

sealed interface DeepLinkTarget {
    /** Opens the Mushaf at [page], or at the last-read page from Rust `UserDb` when [page] is `null`. */
    data class MushafPage(
        val page: Int? = null,
        val rewayah: RewayahId? = null,
        val themeHint: FfiDeepLinkThemeHint? = null,
    ) : DeepLinkTarget

    data class QuranVerse(
        val verseKey: VerseKey,
        val rewayah: RewayahId? = null,
        val wordPosition: Int? = null,
        val themeHint: FfiDeepLinkThemeHint? = null,
    ) : DeepLinkTarget

    data class Reciter(
        val reciterId: String,
        val surah: Int? = null,
        val rewayah: String? = null,
        val startSeconds: Int? = null,
    ) : DeepLinkTarget

    data class Adhkar(
        val categoryId: String? = null,
        val dhikrId: String? = null,
        val openSaved: Boolean = false,
        val focusInList: Boolean = false,
    ) : DeepLinkTarget

    data object AdhkarPlaying : DeepLinkTarget

    data class CollectionSection(val section: String) : DeepLinkTarget

    data class Uploads(val organizeUploadId: String? = null) : DeepLinkTarget

    data class WidgetCommand(val command: FfiWidgetCommand) : DeepLinkTarget

    data class Tab(val route: String) : DeepLinkTarget

    data object OpenPlayer : DeepLinkTarget
}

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
    fullPlayerWithQueueSlot: (@Composable (PlayerUiState, PlayerActions, startWithQueue: Boolean, onDismiss: () -> Unit) -> Unit)? = null,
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
    val playerUiState by playerBridge.uiState.collectAsStateWithLifecycle()
    val miniPlayerState by playerBridge.miniPlayerState.collectAsStateWithLifecycle()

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

    val navigateToMushafPageWithWord: (Int, VerseKey?, Int?, RewayahId?) -> Unit = remember(navController) {
        { page, verse, wordPosition, rewayah ->
            showFullPlayer = false
            val safePage = page.coerceIn(1, BayaanRoutes.MUSHAF_TOTAL_PAGES)
            val hasMushafOnBackStack =
                BayaanRoutes.routeBase(navController.currentDestination?.route) == "mushaf" ||
                    runCatching { navController.getBackStackEntry(BayaanRoutes.MUSHAF_PATTERN) }.isSuccess
            navController.navigate(BayaanRoutes.mushaf(safePage, verse, wordPosition, rewayah)) {
                if (hasMushafOnBackStack) {
                    popUpTo(BayaanRoutes.MUSHAF_PATTERN) { inclusive = true }
                }
                launchSingleTop = true
            }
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
        remember(repository, prefs.mushafScript, prefs.rewayah, navigateToMushafPage) {
            { verseKey, words ->
                scope.launch {
                    val page = pageOfMatchedWord(context, prefs.mushafScript, prefs.rewayah, verseKey, words)
                        ?: repository.getPageForVerse(verseKey, prefs.mushafScript)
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
            back = { navController.popBackStack() },
            selectTab = selectTab,
            openMushafPage = navigateToMushafPage,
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

    val isPlayerSlotUsed = fullPlayerWithQueueSlot != null
    val playerActions = remember(playerBridge, navigateToVerse, isPlayerSlotUsed) {
        playerBridge.createActions(
            onOpenFullPlayer = {
                // The player comes back as it was left, unless a slot stands in, which does not say how.
                if (isPlayerSlotUsed) openFullPlayerOnQueue = false
                showFullPlayer = true
            },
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
            // A link's `rewayah` never changes the reader's saved one, as in the React Native app.
            when (val target = pendingDeepLink) {
                is DeepLinkTarget.MushafPage -> {
                    val page = target.page ?: runCatching { repository.getLastReadPage() }.getOrDefault(1)
                    navigateToMushafPageWithWord(
                        page.coerceIn(1, BayaanRoutes.MUSHAF_TOTAL_PAGES),
                        null,
                        null,
                        target.rewayah,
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
                    navActions.openReciterDetail(
                        target.reciterId,
                        target.rewayah,
                        target.surah,
                        target.startSeconds,
                    )
                    onDeepLinkConsumed()
                }
                is DeepLinkTarget.Adhkar -> {
                    navigateToAdhkar(
                        target.categoryId,
                        target.dhikrId,
                        target.openSaved,
                        target.focusInList,
                    )
                    onDeepLinkConsumed()
                }
                DeepLinkTarget.AdhkarPlaying -> {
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
                    selectTab(target.route)
                    // A link to Home means Home itself, not a page that was left open over it.
                    if (target.route == BayaanRoutes.HOME &&
                        navController.currentDestination?.route != BayaanRoutes.HOME
                    ) {
                        selectTab(BayaanRoutes.HOME)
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

    // Level 5 Back priority: any non-Home top-level tab root returns cleanly to Home before Level 6 backgrounding.
    BackHandler(
        enabled = !fullPlayerVisible &&
            BayaanRoutes.isTopLevel(currentRoute) &&
            currentRoute != BayaanRoutes.HOME,
    ) {
        selectTab(BayaanRoutes.HOME)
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
    val contentBottom: Dp = if (isTablet) {
        if (isMushafRoute) 0.dp else navInset
    } else {
        when {
            chrome.showTabBar && showMini -> navInset + tabBarHeight +
                BayaanDimens.MiniPlayerGapAboveTabBar + BayaanDimens.MiniPlayerHeight + 8.dp
            chrome.showTabBar -> navInset + tabBarHeight + 8.dp
            showMini -> navInset + BayaanDimens.MiniPlayerHeight + 16.dp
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
    val playerShell = remember(outerPlayerShell, navController, navActions, openContentManager, context) {
        val app = context.applicationContext as? BayaanApplication
        outerPlayerShell.copy(
            openReciter = { reciterId ->
                val current = navController.currentBackStackEntry
                val isOnProfile = current?.destination?.route == BayaanRoutes.RECITER_DETAIL_PATTERN &&
                    current.arguments?.getString(BayaanRoutes.ARG_RECITER_ID) == reciterId
                if (isOnProfile) showFullPlayer = false else navActions.openReciter(reciterId)
            },
            openContentSettings = openContentManager,
            onSelectAppearanceMode = outerPlayerShell.onSelectAppearanceMode
                ?: app?.let { bayaan ->
                    { mode: AppearanceMode ->
                        bayaan.settingsBridge.update { it.copy(appearanceMode = mode) }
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
                .background(Bayaan.colors.background),
        ) {
            Row(modifier = Modifier.fillMaxSize()) {
                if (isTablet && !coversShell) {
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
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxSize(),
                ) {
                    BayaanNavGraph(
                        navController = navController,
                        destinationScope = destinationScope,
                        settingsNavNonce = settingsNavNonce,
                        screens = screens,
                    )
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
                        miniPlayerSlot(miniPlayerState, playerActions, Modifier.fillMaxWidth())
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
            // Keeps the last track on screen while the player slides out after the queue is dismissed.
            val lastPlayerState = remember { arrayOf(playerUiState) }
            if (hasCurrentTrack) lastPlayerState[0] = playerUiState
            val shownPlayerState = lastPlayerState[0]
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
                if (fullPlayerWithQueueSlot != null) {
                    fullPlayerWithQueueSlot(shownPlayerState, playerActions, openFullPlayerOnQueue, dismiss)
                } else if (fullPlayerSlot != null) {
                    fullPlayerSlot(shownPlayerState, playerActions, dismiss)
                } else {
                    FullPlayerSheet(
                        state = shownPlayerState,
                        actions = playerActions,
                        onDismiss = dismiss,
                        startWithQueue = openFullPlayerOnQueue,
                        onQueueShownChange = { openFullPlayerOnQueue = it },
                    )
                }
            }
        }
    }
}

@Composable
private fun BayaanNavGraph(
    navController: NavHostController,
    destinationScope: BayaanDestinationScope,
    settingsNavNonce: Long,
    screens: BayaanScreenSlots,
) {
    // Read as state inside each destination, so a new nonce reaches the screen on show even
    // when the route stays the same.
    val scope by rememberUpdatedState(destinationScope)
    val currentSettingsNonce by rememberUpdatedState(settingsNavNonce)
    val isRtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val strings = LocalBayaanStrings.current

    NavHost(
        navController = navController,
        startDestination = BayaanRoutes.HOME,
        modifier = Modifier.fillMaxSize(),
    ) {
        composable(BayaanRoutes.HOME) { screens.home(scope) }
        composable(BayaanRoutes.SURAHS) { screens.surahs(scope) }
        composable(BayaanRoutes.SEARCH) { screens.search(scope) }
        composable(BayaanRoutes.COLLECTION) { screens.collection(scope) }
        composable(BayaanRoutes.SETTINGS) {
            key(currentSettingsNonce) { screens.settings(scope) }
        }
        composable(BayaanRoutes.RECITERS) {
            val slot = screens.reciters
            if (slot != null) {
                slot(scope)
            } else {
                UnavailableDestination(strings.get("common:terms.reciters", fallback = "Reciters"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.BROWSE_RECITERS_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_SURAH) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_TEACHER) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_STUDENT) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_COLLECTION) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_TITLE) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
            ),
        ) { entry ->
            val args = BayaanRoutes.parseBrowseRecitersArgs(
                surahId = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH)?.takeIf { it > 0 },
                teacher = entry.arguments?.getString(BayaanRoutes.ARG_TEACHER),
                student = entry.arguments?.getString(BayaanRoutes.ARG_STUDENT),
                collectionKindName = entry.arguments?.getString(BayaanRoutes.ARG_COLLECTION),
                title = entry.arguments?.getString(BayaanRoutes.ARG_TITLE),
            )
            val slot = screens.browseReciters
            if (slot != null) {
                slot(scope, args)
            } else {
                UnavailableDestination(strings.get("common:terms.reciters", fallback = "Reciters"), scope.actions.back)
            }
        }

        composable(BayaanRoutes.BROWSE_SURAHS) {
            val slot = screens.browseSurahs
            if (slot != null) {
                slot(scope)
            } else {
                UnavailableDestination(strings.get("common:tabs.surahs", fallback = "Surahs"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.SYSTEM_PLAYLIST_PATTERN,
            arguments = listOf(navArgument(BayaanRoutes.ARG_PLAYLIST_ID) { type = NavType.StringType }),
        ) { entry ->
            val playlistId = entry.arguments?.getString(BayaanRoutes.ARG_PLAYLIST_ID).orEmpty()
            val slot = screens.systemPlaylist
            if (slot != null && playlistId.isNotBlank()) {
                slot(scope, playlistId)
            } else {
                UnavailableDestination(strings.get("common:terms.playlist", fallback = "Playlist"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.PLAYLIST_PATTERN,
            arguments = listOf(navArgument(BayaanRoutes.ARG_PLAYLIST_ID) { type = NavType.StringType }),
        ) { entry ->
            PlaylistPageDestination(
                scope = scope,
                playlistId = entry.arguments?.getString(BayaanRoutes.ARG_PLAYLIST_ID).orEmpty(),
                collection = screens.collection,
            )
        }

        composable(
            route = BayaanRoutes.RECITER_DETAIL_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_RECITER_ID) { type = NavType.StringType },
                navArgument(BayaanRoutes.ARG_REWAYAT_ID) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_SURAH_ID) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_START_SECONDS) {
                    type = NavType.IntType
                    defaultValue = 0
                },
            ),
        ) { entry ->
            val args = BayaanRoutes.parseReciterDetailArgs(
                reciterId = entry.arguments?.getString(BayaanRoutes.ARG_RECITER_ID),
                rewayatId = entry.arguments?.getString(BayaanRoutes.ARG_REWAYAT_ID),
                surahId = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH_ID)?.takeIf { it > 0 },
                startSeconds = entry.arguments?.getInt(BayaanRoutes.ARG_START_SECONDS)?.takeIf { it > 0 },
            )
            val slot = screens.reciterDetail
            if (slot != null) {
                slot(scope, args)
            } else {
                UnavailableDestination(strings.get("common:terms.reciter", fallback = "Reciter"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.ADHKAR_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_CATEGORY) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_DHIKR_ID) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
                navArgument(BayaanRoutes.ARG_SAVED) {
                    type = NavType.BoolType
                    defaultValue = false
                },
                navArgument(BayaanRoutes.ARG_FOCUS) {
                    type = NavType.BoolType
                    defaultValue = false
                },
            ),
        ) { entry ->
            val args = BayaanRoutes.parseAdhkarArgs(
                categoryId = entry.arguments?.getString(BayaanRoutes.ARG_CATEGORY),
                dhikrId = entry.arguments?.getString(BayaanRoutes.ARG_DHIKR_ID),
                openSaved = entry.arguments?.getBoolean(BayaanRoutes.ARG_SAVED) ?: false,
                focusInList = entry.arguments?.getBoolean(BayaanRoutes.ARG_FOCUS) ?: false,
            )
            screens.adhkar(scope, args)
        }

        composable(
            route = BayaanRoutes.UPLOADS_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_ORGANIZE_UPLOAD_ID) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
            ),
        ) { entry ->
            val organizeUploadId = entry.arguments?.getString(BayaanRoutes.ARG_ORGANIZE_UPLOAD_ID)
                ?.takeIf { it.isNotBlank() }
            val slot = screens.uploads
            if (slot != null) {
                slot(scope, organizeUploadId)
            } else {
                UnavailableDestination(strings.get("common:terms.uploads", fallback = "Uploads"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.SHARE_CARD_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_SURAH) { type = NavType.IntType },
                navArgument(BayaanRoutes.ARG_AYAH) { type = NavType.IntType },
                navArgument(BayaanRoutes.ARG_END) {
                    type = NavType.IntType
                    defaultValue = 0
                },
            ),
        ) { entry ->
            val args = BayaanRoutes.parseShareCardArgs(
                surah = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH),
                ayah = entry.arguments?.getInt(BayaanRoutes.ARG_AYAH),
                end = entry.arguments?.getInt(BayaanRoutes.ARG_END)?.takeIf { it > 0 },
            )
            val slot = screens.shareCard
            if (args != null && slot != null) {
                slot(scope, args)
            } else {
                UnavailableDestination(strings.get("common:actions.share", fallback = "Share"), scope.actions.back)
            }
        }

        composable(
            route = BayaanRoutes.SETTINGS_PAGE_PATTERN,
            arguments = listOf(navArgument(BayaanRoutes.ARG_SETTINGS_ROUTE) { type = NavType.StringType }),
        ) { entry ->
            screens.settingsPage(scope, entry.arguments?.getString(BayaanRoutes.ARG_SETTINGS_ROUTE).orEmpty())
        }

        composable(
            route = BayaanRoutes.MUSHAF_PATTERN,
            arguments = listOf(
                navArgument(BayaanRoutes.ARG_PAGE) {
                    type = NavType.IntType
                    defaultValue = 1
                },
                navArgument(BayaanRoutes.ARG_SURAH) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_AYAH) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_WORD) {
                    type = NavType.IntType
                    defaultValue = 0
                },
                navArgument(BayaanRoutes.ARG_REWAYAH) {
                    type = NavType.StringType
                    nullable = true
                    defaultValue = null
                },
            ),
            // Exact origin/develop RTL parity (`ANDROID_SPEC.md` §3.2):
            // Slide from left in Arabic RTL vs slide from right in LTR.
            enterTransition = {
                slideInHorizontally(initialOffsetX = { fullWidth -> if (isRtl) -fullWidth else fullWidth })
            },
            popExitTransition = {
                slideOutHorizontally(targetOffsetX = { fullWidth -> if (isRtl) -fullWidth else fullWidth })
            },
        ) { entry ->
            val args = BayaanRoutes.parseMushafArgs(
                page = entry.arguments?.getInt(BayaanRoutes.ARG_PAGE),
                surah = entry.arguments?.getInt(BayaanRoutes.ARG_SURAH),
                ayah = entry.arguments?.getInt(BayaanRoutes.ARG_AYAH),
                word = entry.arguments?.getInt(BayaanRoutes.ARG_WORD)?.takeIf { it > 0 },
                rewayah = entry.arguments?.getString(BayaanRoutes.ARG_REWAYAH),
            )
            screens.mushaf(scope, args)
        }
    }
}

/** Neutral page for a destination whose screen slot has not been supplied by the app shell. */
@Composable
private fun UnavailableDestination(
    title: String,
    onBack: () -> Unit,
) {
    val colors = Bayaan.colors
    val strings = LocalBayaanStrings.current
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .statusBarsPadding()
            .padding(24.dp),
        verticalArrangement = Arrangement.Center,
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            text = title,
            style = Bayaan.type.style(18f, FontWeight.Bold),
            color = colors.text,
        )
        Spacer(Modifier.height(8.dp))
        Text(
            text = strings.get("common:status.empty", fallback = "Nothing here yet"),
            style = Bayaan.type.style(13f, FontWeight.Normal),
            color = colors.text(0.55f),
        )
        Spacer(Modifier.height(16.dp))
        Text(
            text = strings.get("common:actions.back", fallback = "Back"),
            style = Bayaan.type.style(14f, FontWeight.SemiBold),
            color = colors.readablePrimary,
            modifier = Modifier.clickable(role = Role.Button, onClick = onBack),
        )
    }
}

/** How long a player link that found no track waits for the previous session to load. */
private const val RESTORED_PLAYER_WAIT_MS: Long = 5_000L

private const val ADHKAR_SESSION_PREF_KEY: String = "adhkar-session-v1"

/**
 * Resolves a persisted `"adhkar-session-v1"` entry from Rust `UserDb` for cold-launch
 * `bayaan://adhkar-playing` links (`develop-ref/app/adhkar-playing.tsx`), checking session
 * expiry via Rust `adhkarIsSessionExpired` when the engine is available.
 */
internal suspend fun resolvePersistedAdhkarPlayingTarget(
    context: android.content.Context,
    repository: BayaanRepository,
    nowMs: Long = System.currentTimeMillis(),
): Pair<String, String?>? {
    val raw = runCatching { repository.getPreference(ADHKAR_SESSION_PREF_KEY) }.getOrNull()
        ?.takeIf { it.isNotBlank() }
        ?: return null
    val obj = runCatching { JSONObject(raw) }.getOrNull() ?: return null
    val listId = obj.optString("listId").trim().takeIf { it.isNotEmpty() } ?: return null
    val lastActiveAtMs = obj.optLong("lastActiveAtMs", 0L)
    if (lastActiveAtMs > 0L) {
        val engine = runCatching {
            (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine
        }.getOrNull() ?: WidgetEngineLocator.engineOrNull(context)
        if (engine != null) {
            val tzOffsetSec = TimeZone.getDefault().getOffset(nowMs) / 1000
            val expired = runCatching {
                engine.adhkarIsSessionExpired(
                    listId = listId,
                    lastActiveAtMs = lastActiveAtMs,
                    tzOffsetSeconds = tzOffsetSec,
                    nowMs = nowMs,
                )
            }.getOrDefault(false)
            if (expired) return null
        }
    }
    val items = obj.optJSONArray("items")
    val idx = obj.optInt("index", 0).coerceAtLeast(0)
    val dhikrId = if (items != null && items.length() > 0) {
        items.optJSONObject(idx.coerceAtMost(items.length() - 1))
            ?.optString("dhikrId")
            ?.trim()
            ?.removePrefix("adhkar:")
            ?.takeIf { it.isNotEmpty() }
    } else {
        null
    }
    return listId to dhikrId
}

/** The page of the first word a search matched: a long ayah can run over several pages. */
private suspend fun pageOfMatchedWord(
    context: Context,
    script: MushafScript,
    rewayah: RewayahId,
    verse: VerseKey,
    words: List<Int>,
): Int? {
    val first = words.minOrNull() ?: return null
    val engine = (context.applicationContext as? BayaanApplication)?.nativeEngine?.engine ?: return null
    return withContext(Dispatchers.IO) {
        runCatching {
            engine.mushafVerseWords(script.toFfi(), rewayah.toFfi(), verse.toFfi())
                .firstOrNull { it.position.toInt() == first }?.pageNumber?.toInt()
        }.getOrNull()
    }
}
