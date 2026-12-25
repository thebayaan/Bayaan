package com.bayaan.nativeapp

import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.graphics.Color
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import android.widget.Toast
import androidx.activity.OnBackPressedCallback
import androidx.activity.SystemBarStyle
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.bayaan.core.ffi.BayaanEngine
import com.bayaan.core.ffi.FfiAppLifecycleState
import com.bayaan.core.ffi.FfiCatalogReciter
import com.bayaan.core.ffi.FfiCatalogRewayahStream
import com.bayaan.core.ffi.FfiShareExtensionPostImportAction
import com.bayaan.nativeapp.core.AudioCommand
import com.bayaan.nativeapp.core.BayaanApplication
import com.bayaan.nativeapp.core.RustQuranMetadata
import com.bayaan.nativeapp.core.model.AudioSourceKind
import com.bayaan.nativeapp.core.model.AudioTrack
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.core.model.RewayahId
import com.bayaan.nativeapp.core.model.VerseKey
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.DownloadTaskProjection
import com.bayaan.nativeapp.deeplink.BayaanDeepLinkRouter
import com.bayaan.nativeapp.deeplink.DeepLinkDestination
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.BayaanLocalizationProvider
import com.bayaan.nativeapp.i18n.LocalBayaanStrings
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.migration.AndroidUpgradeProgressOverlay
import com.bayaan.nativeapp.migration.AndroidUpgradeState
import com.bayaan.nativeapp.share.ShareCardContent
import com.bayaan.nativeapp.share.ShareCardTheme
import com.bayaan.nativeapp.share.ShareTranslation
import com.bayaan.nativeapp.share.StudioShareCardPresenter
import com.bayaan.nativeapp.ui.adhkar.AdhkarScreen
import com.bayaan.nativeapp.ui.adhkar.AdhkarSessionRuntime
import com.bayaan.nativeapp.ui.browse.BrowseAllScreen
import com.bayaan.nativeapp.ui.browse.BrowseAllSurahsScreen
import com.bayaan.nativeapp.ui.browse.SystemPlaylistDetailScreen
import com.bayaan.nativeapp.ui.collection.CollectionScreen
import com.bayaan.nativeapp.ui.components.TabletLayout
import com.bayaan.nativeapp.ui.hifz.WhichAyahSheet
import com.bayaan.nativeapp.ui.home.HomeScreen
import com.bayaan.nativeapp.ui.mushaf.MushafScreen
import com.bayaan.nativeapp.ui.navigation.BayaanBackStackPolicy
import com.bayaan.nativeapp.ui.navigation.BayaanDestinationScope
import com.bayaan.nativeapp.ui.navigation.BayaanNavHost
import com.bayaan.nativeapp.ui.navigation.BayaanRoutes
import com.bayaan.nativeapp.ui.navigation.BayaanScreenSlots
import com.bayaan.nativeapp.ui.navigation.DeepLinkTarget
import com.bayaan.nativeapp.ui.navigation.DeepLinkWordStudyOverlay
import com.bayaan.nativeapp.ui.navigation.RootBackAction
import com.bayaan.nativeapp.ui.player.FullPlayerSheet
import com.bayaan.nativeapp.ui.player.MiniPlayerBar
import com.bayaan.nativeapp.ui.reciters.ReciterDetailScreen
import com.bayaan.nativeapp.ui.reciters.localizedRewayahShortName
import com.bayaan.nativeapp.ui.reciters.reciterLocalizedName
import com.bayaan.nativeapp.ui.resilience.AppErrorBoundaryScreen
import com.bayaan.nativeapp.ui.resilience.AppErrorBoundaryState
import com.bayaan.nativeapp.ui.resilience.AppErrorScreen
import com.bayaan.nativeapp.ui.resilience.NetworkStatusObserver
import com.bayaan.nativeapp.ui.search.SearchScreen
import com.bayaan.nativeapp.ui.settings.AppearanceMode
import com.bayaan.nativeapp.ui.settings.SettingsScreen
import com.bayaan.nativeapp.ui.settings.WhatsNewLaunchHost
import com.bayaan.nativeapp.ui.share.ShareCardSheet
import com.bayaan.nativeapp.ui.share.ShareCardStudioHost
import com.bayaan.nativeapp.ui.surahs.SurahsScreen
import com.bayaan.nativeapp.ui.surahs.surahDisplayName
import com.bayaan.nativeapp.ui.theme.BayaanTheme
import com.bayaan.nativeapp.ui.theme.PrimaryAccent
import com.bayaan.nativeapp.ui.theme.ReadingThemeSpec
import com.bayaan.nativeapp.ui.theme.RootColors
import com.bayaan.nativeapp.ui.uploads.ImportResult
import com.bayaan.nativeapp.ui.uploads.RustUploadsRepository
import com.bayaan.nativeapp.ui.uploads.UploadImporter
import com.bayaan.nativeapp.ui.uploads.UploadsScreen
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager
import com.bayaan.nativeapp.widget.WidgetStorage
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Single-Activity Jetpack Compose entry point for Bayaan (`origin/develop` strict 5-tab shell).
 *
 * - Enables edge-to-edge system bars cleanly across Android 7–16 (API 24–36) and synchronizes
 *   status/navigation bar icon appearance & root window background with the active theme polarity.
 * - Enforces `origin/develop`'s orientation contract (`usePhoneOrientation`): phones lock portrait
 *   globally except inside `/mushaf`; tablets & unfolded foldables (`sw >= 600dp`) unlock rotation
 *   everywhere reactively across fold/unfold configuration changes.
 * - Routes canonical `bayaan://...` custom schemes and HTTPS App Links strictly via Rust
 *   `BayaanEngine.parseDeepLink` / `parseDeepLinkWithContext` ([BayaanDeepLinkRouter]), including
 *   warm `onNewIntent` single-Mushaf reuse and `?t=<seconds>` reciter seeks.
 * - Handles incoming `ACTION_SEND` / `ACTION_SEND_MULTIPLE` (audio MIME) Share-In intents off the
 *   main thread via [UploadImporter] + Rust `shareExtensionPostImportAction`, opening
 *   `OrganizeRecitationSheet` for single-file imports or the Uploads list for multi-file batches.
 * - Renders [AndroidUpgradeProgressOverlay] over the tab shell while `app.upgradeMigrator.state`
 *   is `Migrating` or `Failed` so RN v2 upgrades never flash unhydrated state.
 * - Wraps the root tree in [ShareCardStudioHost] so A2 `VerseActionsSheet`'s Share action launches
 *   the interactive A7B Share Card Studio.
 * - Implements Level-6 root hardware Back handling (`moveTaskToBack(false)` on API <= 30, system
 *   default Predictive Back on API >= 31) underneath all Compose `BackHandler` layers (Levels 1–5).
 */
class MainActivity : AppCompatActivity() {

    private data class ShareInRequest(
        val nonce: Long,
        val uris: List<Uri>,
    )

    private val shareRequestCounter = AtomicLong(0L)
    private val pendingDeepLink = MutableStateFlow<DeepLinkTarget?>(null)
    private val pendingShareIn = MutableStateFlow<ShareInRequest?>(null)

    @Volatile
    private var hasIncomingLaunchIntent: Boolean = false

    @Volatile
    internal var isMushafRouteActive: Boolean = false

    @Volatile
    internal var lastObservedRoute: String? = null

    @Volatile
    internal var lastShareInPostImportTarget: DeepLinkTarget? = null

    @Volatile
    internal var lastObservedLayoutDirection: LayoutDirection? = null

    @Volatile
    internal var lastObservedAllowsLetterSpacing: Boolean? = null

    @Volatile
    internal var lastObservedUiLanguage: LanguageCode? = null

    private var hasStartedOnce: Boolean = false

    /** The launch intent has not been handled because the shell could not start. */
    private var launchIntentPending: Boolean = false

    /** Looks up the page of the last surah link; a newer link replaces it. */
    private var surahLinkJob: Job? = null

    /** The dhikr a `?dhikr=` link asks to see in its list; the adhkar route cannot say so. */
    private var listFocusDhikrId: String? = null

    /**
     * Level-6 root Back callback registered BEFORE `setContent` so all Compose `BackHandler`s
     * (Levels 1–5: VerseActions sub-sheet -> Hub/Modal -> Full Player -> MushafSearch/Detail ->
     * non-Home tab root -> Home) run ahead of it in LIFO order.
     *
     * Enabled strictly on API <= 30 (`Build.VERSION_CODES.R`) to move the root task to background
     * without finishing the Activity, matching Android 12+ (API >= 31) default back behavior.
     */
    private val rootBackCallback = object : OnBackPressedCallback(
        BayaanBackStackPolicy.rootBackActionForSdk() == RootBackAction.MOVE_TASK_TO_BACK,
    ) {
        override fun handleOnBackPressed() {
            if (BayaanBackStackPolicy.rootBackActionForSdk() == RootBackAction.MOVE_TASK_TO_BACK) {
                if (!moveTaskToBack(false)) {
                    isEnabled = false
                    onBackPressedDispatcher.onBackPressed()
                    isEnabled = true
                }
            } else {
                isEnabled = false
                onBackPressedDispatcher.onBackPressed()
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        // Saved UI state is only for a recreation of this screen (`lastNonConfigurationInstance` is
        // null after process death). A new process has an empty player and would reopen the reader
        // at the page it was first opened on, so it starts at Home and the cold restore opens the
        // last-read page, as RN does with `super.onCreate(null)`.
        super.onCreate(savedInstanceState?.takeIf { lastNonConfigurationInstance != null })

        // Unlock rotation immediately before the first frame on tablets & unfolded foldables.
        applyOrientationPolicy(
            isTablet = isTabletConfiguration(resources.configuration),
            isMushafActive = false,
        )

        // Register Level-6 root Back handler BEFORE Compose setContent so LIFO order preserves
        // Levels 1..5 inside Compose.
        onBackPressedDispatcher.addCallback(this, rootBackCallback)

        val app = application as? BayaanApplication
        if (app == null) {
            val boundary = AppErrorBoundaryState().apply {
                recordError(IllegalStateException("BayaanApplication is not attached"))
            }
            setContent {
                AppErrorBoundaryScreen(
                    boundaryState = boundary,
                    onRetryInvoked = { recreate() },
                )
            }
            return
        }

        val isLaunchIntentUnhandled = savedInstanceState == null ||
            savedInstanceState.getBoolean(KEY_LAUNCH_INTENT_PENDING)

        if (!app.retryStartup()) {
            launchIntentPending = isLaunchIntentUnhandled
            setContent {
                AppErrorScreen(
                    title = getString(R.string.library_open_failed_title),
                    message = getString(R.string.library_open_failed_message),
                    retryLabel = getString(R.string.library_open_failed_retry),
                    onRetry = { recreate() },
                )
            }
            return
        }

        // Bind live Rust engine into the deep-link router before parsing launch intents.
        BayaanDeepLinkRouter.attachEngineProvider { app.nativeEngine.engine }

        if (isLaunchIntentUnhandled) {
            handleIncomingIntent(intent = intent, app = app, isInitial = true)
        }

        val initResult = runCatching {
            ShellDependencies(
                repository = app.repository,
                settingsBridge = app.settingsBridge,
                playerBridge = app.playerBridge,
                localizationController = app.localizationController,
                fontProvider = app.localeFontProvider,
                downloadsController = app.downloadsController,
                downloadExecutor = app.downloadExecutor,
                migrationRunner = app.legacyMigrationRunner,
                upgradeMigrator = app.upgradeMigrator,
                analyticsCoordinator = app.analyticsCoordinator,
            )
        }

        val deps = initResult.getOrNull()
        if (deps == null) {
            val err = initResult.exceptionOrNull() ?: IllegalStateException("Failed to initialize Bayaan shell")
            Log.e(TAG, "Shell initialization failed", err)
            val boundary = AppErrorBoundaryState.fromEngine(
                engine = runCatching { app.nativeEngine.engine }.getOrNull(),
                onCrashCaptured = { throwable ->
                    runCatching { app.analyticsCoordinator.captureException(throwable, sendImmediately = true) }
                },
            ).apply {
                recordError(err)
            }
            setContent {
                AppErrorBoundaryScreen(
                    boundaryState = boundary,
                    onRetryInvoked = { recreate() },
                )
            }
            return
        }

        runCatching {
            deps.analyticsCoordinator.onAppMounted(FfiAppLifecycleState.ACTIVE)
        }

        (deps.playerBridge as? BayaanPlaybackController)?.bindToMediaService(this)

        // Process incoming `ACTION_SEND` / `ACTION_SEND_MULTIPLE` (`audio/*`) Share-In URIs
        // directly on `lifecycleScope` (independent of Compose frame ticks and NEVER self-cancelled
        // when `pendingShareIn` is cleared) once any cold-boot RN v2 migration has finished.
        lifecycleScope.launch {
            combine(pendingShareIn, deps.upgradeMigrator.state) { req, state ->
                req to state
            }.collect { (req, state) ->
                if (req == null) return@collect
                val blocking = state is AndroidUpgradeState.Migrating ||
                    state is AndroidUpgradeState.Failed
                if (blocking) return@collect
                if (!pendingShareIn.compareAndSet(req, null)) return@collect
                lifecycleScope.launch {
                    processShareInRequest(req = req, app = app, deps = deps)
                }
            }
        }

        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                var lastShownAtMs: Long? = null
                deps.downloadExecutor.failures.collect { task ->
                    // Without a connection a whole batch fails at once; one message says enough.
                    val nowMs = SystemClock.elapsedRealtime()
                    val isTooSoon = lastShownAtMs?.let { nowMs - it < DOWNLOAD_FAILURE_TOAST_GAP_MS } ?: false
                    if (isTooSoon) return@collect
                    lastShownAtMs = nowMs
                    showDownloadFailure(task, deps)
                }
            }
        }

        setContent {
            val settingsState by deps.settingsBridge.state.collectAsStateWithLifecycle()
            val themeCatalog by app.readingThemeCatalog.collectAsStateWithLifecycle()
            val upgradeState by deps.upgradeMigrator.state.collectAsStateWithLifecycle()
            val deepLink by pendingDeepLink.asStateFlow().collectAsStateWithLifecycle()
            val mushafDataUnavailable by app.mushafDataUnavailable.collectAsStateWithLifecycle()
            val systemDark = isSystemInDarkTheme()
            val configuration = LocalConfiguration.current
            val isTablet = TabletLayout.usesSidebar(
                widthDp = configuration.screenWidthDp,
                heightDp = configuration.screenHeightDp,
            )
            var isMushafActive by remember { mutableStateOf(false) }

            val wantDark = when (settingsState.appearanceMode) {
                AppearanceMode.SYSTEM -> systemDark
                AppearanceMode.LIGHT -> false
                AppearanceMode.DARK -> true
            }
            val activeReadingTheme: ReadingThemeSpec = remember(
                themeCatalog,
                settingsState.readingThemeId,
                settingsState.darkReadingThemeId,
                wantDark,
            ) {
                themeCatalog.resolve(
                    readingThemeId = settingsState.readingThemeId,
                    darkReadingThemeId = settingsState.darkReadingThemeId,
                    wantDark = wantDark,
                )
            }
            val activeAccent = remember(settingsState.accent) {
                PrimaryAccent.fromId(settingsState.accent) ?: PrimaryAccent.Default
            }

            // Mark 8-second cold-boot watchdog complete once the first Compose frame commits.
            LaunchedEffect(Unit) {
                runCatching { deps.analyticsCoordinator.coldBootWatchdog.markBootCompleted() }
            }

            // Sync edge-to-edge system bar icon polarity and root window background with active theme.
            LaunchedEffect(wantDark) {
                // Icon polarity and, before API 29, the opaque navigation bar scrim must change
                // together, or the in-app theme puts white icons on a white bar.
                enableEdgeToEdge(
                    statusBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT) { wantDark },
                    navigationBarStyle = SystemBarStyle.auto(NAV_BAR_LIGHT_SCRIM, NAV_BAR_DARK_SCRIM) { wantDark },
                )
                val rootBg = if (wantDark) RootColors.DarkBackground else RootColors.LightBackground
                window.decorView.setBackgroundColor(rootBg.toArgb())
            }

            // Reactive orientation policy matching `develop-ref/hooks/usePhoneOrientation.ts`.
            LaunchedEffect(isTablet, isMushafActive) {
                isMushafRouteActive = isMushafActive
                applyOrientationPolicy(isTablet = isTablet, isMushafActive = isMushafActive)
            }

            val isBlockingUpgrade = upgradeState is AndroidUpgradeState.Migrating ||
                upgradeState is AndroidUpgradeState.Failed

            // Connect the production A7B Share Card Studio presenter to A2 `VerseActionsSheet`.
            val studioShareCardPresenter = remember(app) {
                (app.shareCardPresenter as? StudioShareCardPresenter)
                    ?: StudioShareCardPresenter(
                        context = app,
                        engineProvider = { app.nativeEngine.engine },
                    )
            }

            val screenSlots = remember(
                app,
                deps,
                activeReadingTheme,
            ) {
                val engine = app.nativeEngine.engine
                BayaanScreenSlots(
                    home = { scope ->
                        val strings = LocalBayaanStrings.current
                        HomeScreen(
                            repository = scope.repository,
                            playerBridge = scope.playerBridge,
                            onOpenMushafPage = { page -> scope.actions.openMushafPage(page, null) },
                            onOpenVerse = scope.actions.openVerse,
                            onOpenAdhkar = { scope.actions.openAdhkarTarget(null, null, false) },
                            onOpenSurahs = { scope.actions.selectTab(BayaanRoutes.SURAHS) },
                            onOpenReciters = scope.actions.openReciters,
                            onOpenCollection = { scope.actions.selectTab(BayaanRoutes.COLLECTION) },
                            onOpenSettings = { scope.actions.selectTab(BayaanRoutes.SETTINGS) },
                            onOpenReciter = scope.actions.openReciter,
                            onOpenAdhkarCategory = { catId ->
                                scope.actions.openAdhkarTarget(catId, null, false)
                            },
                            onOpenAdhkarSession = { listId, dhikrId ->
                                scope.actions.openAdhkarTarget(
                                    listId,
                                    dhikrId,
                                    listId.equals("saved", ignoreCase = true),
                                )
                            },
                            onOpenPlaylist = scope.actions.openPlaylist,
                            onOpenRewayah = { canonicalName ->
                                scope.actions.openBrowseReciters(
                                    BayaanRoutes.BrowseRecitersArgs(
                                        initialStudent = canonicalName,
                                        title = localizedRewayahShortName(
                                            rawName = canonicalName,
                                            slug = null,
                                            fallbackDisplayName = canonicalName,
                                            engine = engine,
                                            strings = strings,
                                        ),
                                    ),
                                )
                            },
                            onOpenBrowseAll = {
                                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs())
                            },
                        )
                    },
                    surahs = { scope ->
                        SurahsScreen(
                            repository = scope.repository,
                            playerBridge = scope.playerBridge,
                            onOpenSurah = { surah -> openSurahInMushaf(scope, surah.id) },
                            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
                            engine = engine,
                            onBrowseRecitersForSurah = { surah ->
                                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs(surahId = surah.id))
                            },
                        )
                    },
                    search = { scope ->
                        var isWhichAyahOpen by rememberSaveable { mutableStateOf(false) }
                        SearchScreen(
                            repository = scope.repository,
                            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
                            onOpenVerse = scope.actions.openVerse,
                            onOpenSurah = { surah -> openSurahInMushaf(scope, surah.id) },
                            onOpenReciter = scope.actions.openReciter,
                            onOpenAdhkar = { catId -> scope.actions.openAdhkarTarget(catId, null, false) },
                            onOpenBrowseReciters = {
                                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs())
                            },
                            onOpenBrowseSurahs = scope.actions.openBrowseSurahs,
                            onOpenSystemPlaylist = scope.actions.openSystemPlaylist,
                            onReciteToSearch = { isWhichAyahOpen = true },
                            onBrowseRecitersForSurah = { surah ->
                                scope.actions.openBrowseReciters(BayaanRoutes.BrowseRecitersArgs(surahId = surah.id))
                            },
                            playerBridge = scope.playerBridge,
                        )
                        if (isWhichAyahOpen) {
                            WhichAyahSheet(
                                repository = scope.repository,
                                onOpenVerse = scope.actions.openVerse,
                                onDismiss = { isWhichAyahOpen = false },
                            )
                        }
                    },
                    collection = { scope ->
                        key(scope.collectionNavNonce) {
                            CollectionScreen(
                                repository = scope.repository,
                                onOpenVerse = scope.actions.openVerse,
                                onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
                                playerBridge = scope.playerBridge,
                                onOpenReciter = scope.actions.openReciter,
                                onOpenAdhkar = { catId ->
                                    scope.actions.openAdhkarTarget(catId, null, false)
                                },
                                onOpenUploads = { scope.actions.openUploadsWithOrganize(null) },
                                downloadExecutor = deps.downloadExecutor,
                                downloadsController = deps.downloadsController,
                                initialDestination = scope.collectionDestination,
                            )
                        }
                    },
                    settings = { scope ->
                        SettingsScreen(
                            repository = scope.repository,
                            onLanguageChanged = scope.onLanguageChanged,
                            settingsBridge = deps.settingsBridge,
                            downloads = deps.downloadsController,
                            migrationRunner = deps.migrationRunner,
                            engine = engine,
                            localizationController = deps.localizationController,
                            analyticsCoordinator = deps.analyticsCoordinator,
                        )
                    },
                    adhkar = { scope, args ->
                        // Kept with this destination, so a later visit to the dhikr opens its reader.
                        val focusInList = rememberSaveable {
                            args.dhikrId != null && args.dhikrId == listFocusDhikrId
                        }
                        LaunchedEffect(Unit) { if (focusInList) listFocusDhikrId = null }
                        AdhkarScreen(
                            repository = scope.repository,
                            playerBridge = scope.playerBridge,
                            onNavigateBack = scope.actions.back,
                            initialCategoryId = args.categoryId,
                            initialDhikrId = args.dhikrId,
                            openSavedInitially = args.openSaved,
                            focusDhikrInList = focusInList,
                        )
                    },
                    mushaf = { scope, args ->
                        val currentSettings by deps.settingsBridge.state.collectAsStateWithLifecycle()
                        val dataUnavailable by app.mushafDataUnavailable.collectAsStateWithLifecycle()
                        if (dataUnavailable) {
                            val strings = LocalBayaanStrings.current
                            AppErrorScreen(
                                title = strings.get(KEY_MUSHAF_LOAD_FAILED_TITLE),
                                message = strings.get(KEY_MUSHAF_LOAD_FAILED_BODY),
                                retryLabel = strings.get("common:actions.tryAgain"),
                                onRetry = app::retryAssetBootstrap,
                                darkTheme = activeReadingTheme.isDark,
                            )
                        } else {
                            Box(modifier = Modifier.fillMaxSize()) {
                                MushafScreen(
                                    initialPage = args.page,
                                    initialHighlightedVerse = args.highlightedVerse,
                                    initialRewayah = args.rewayah,
                                    initialSurah = args.openedSurah ?: args.highlightedVerse?.surah,
                                    repository = scope.repository,
                                    playerBridge = scope.playerBridge,
                                    onNavigateBack = scope.actions.back,
                                    onShareVerseCard = { verseKey ->
                                        scope.actions.openShareCard(verseKey, null)
                                    },
                                    appearanceMode = currentSettings.appearanceMode,
                                    onSelectAppearanceMode = { mode ->
                                        deps.settingsBridge.update { it.copy(appearanceMode = mode) }
                                    },
                                )
                                DeepLinkWordStudyOverlay(
                                    args = args,
                                    scope = scope,
                                    readingTheme = activeReadingTheme,
                                )
                            }
                        }
                    },
                    reciters = { scope ->
                        BrowseAllScreen(
                            repository = scope.repository,
                            onBack = scope.actions.back,
                            onOpenReciter = scope.actions.openReciter,
                            engine = engine,
                        )
                    },
                    browseReciters = { scope, args ->
                        val hasPicked = remember { AtomicBoolean(false) }
                        BrowseAllScreen(
                            repository = scope.repository,
                            onBack = scope.actions.back,
                            onOpenReciter = scope.actions.openReciter,
                            surahId = args.surahId,
                            initialTeacher = args.initialTeacher,
                            initialStudent = args.initialStudent,
                            collectionKind = args.collectionKind,
                            title = args.title,
                            onPickReciterForSurah = if (args.surahId != null) {
                                { reciter, rewayah ->
                                    // A second tap during the exit animation would pop one more screen.
                                    if (hasPicked.compareAndSet(false, true)) {
                                        scope.actions.back()
                                        playSingleSurah(scope, deps, engine, args.surahId, reciter, rewayah)
                                    }
                                }
                            } else {
                                null
                            },
                            engine = engine,
                        )
                    },
                    browseSurahs = { scope ->
                        BrowseAllSurahsScreen(
                            repository = scope.repository,
                            playerBridge = scope.playerBridge,
                            onBack = scope.actions.back,
                            onOpenSurahInMushaf = { surah ->
                                openSurahInMushaf(scope, surah.id)
                            },
                            onPickReciterForSurah = { surah ->
                                scope.actions.openBrowseReciters(
                                    BayaanRoutes.BrowseRecitersArgs(surahId = surah.id),
                                )
                            },
                            onOpenPage = { page -> scope.actions.openMushafPage(page, null) },
                            engine = engine,
                        )
                    },
                    systemPlaylist = { scope, playlistId ->
                        SystemPlaylistDetailScreen(
                            repository = scope.repository,
                            playerBridge = scope.playerBridge,
                            playlistId = playlistId,
                            onBack = scope.actions.back,
                            onOpenSurahInMushaf = { surah ->
                                openSurahInMushaf(scope, surah.id)
                            },
                            onOpenReciter = scope.actions.openReciter,
                            engine = engine,
                            downloadExecutor = deps.downloadExecutor,
                        )
                    },
                    reciterDetail = { scope, args ->
                        val importForReciter = rememberReciterUploadPicker(
                            app = app,
                            deps = deps,
                            onImported = { uploadId -> scope.actions.openUploadsWithOrganize(uploadId) },
                        )
                        ReciterDetailScreen(
                            repository = scope.repository,
                            playerBridge = scope.playerBridge,
                            reciterId = args.reciterId,
                            onBack = scope.actions.back,
                            initialRewayatId = args.initialRewayatId,
                            initialSurahId = args.initialSurahId,
                            initialStartSeconds = args.initialStartSeconds,
                            onOpenSurah = { surah -> openSurahInMushaf(scope, surah.id) },
                            onRequestImportUploadForReciter = importForReciter,
                            engine = engine,
                            downloadExecutor = deps.downloadExecutor,
                        )
                    },
                    uploads = { scope, organizeUploadId ->
                        UploadsScreen(
                            playerBridge = scope.playerBridge,
                            onBack = scope.actions.back,
                            initialOrganizeUploadId = organizeUploadId,
                            onNavigateToReciter = scope.actions.openReciter,
                        )
                    },
                    shareCard = { scope, args ->
                        val currentSettings by deps.settingsBridge.state.collectAsStateWithLifecycle()
                        val currentPreferences by scope.repository.observePreferences().collectAsStateWithLifecycle()
                        var surahMeta by remember(args.verseKey.surah) {
                            mutableStateOf(RustQuranMetadata.surahById(args.verseKey.surah))
                        }
                        var translations by remember(args) { mutableStateOf<List<ShareTranslation>>(emptyList()) }
                        val activeEditionId = currentSettings.activeTranslations.firstOrNull()
                            ?.takeIf { it.isNotBlank() }
                            ?: currentPreferences.translationEditionId.takeIf { it.isNotBlank() }
                            ?: "saheeh"

                        LaunchedEffect(args, scope.repository, activeEditionId) {
                            val surah = runCatching {
                                scope.repository.getSurah(args.verseKey.surah)
                            }.getOrNull() ?: RustQuranMetadata.surahById(args.verseKey.surah)
                            surahMeta = surah
                            val tr = runCatching {
                                scope.repository.getVerseTranslation(args.verseKey, activeEditionId)
                            }.getOrNull()
                            translations = if (tr != null && tr.text.isNotBlank()) {
                                listOf(ShareTranslation(text = tr.text, label = tr.editionId))
                            } else {
                                emptyList()
                            }
                        }

                        val isArabicUi = LocalBayaanStrings.current.language == LanguageCode.AR
                        val resolvedSurahName = if (isArabicUi) {
                            surahMeta?.nameArabic?.takeIf { it.isNotBlank() } ?: "سورة ${args.verseKey.surah}"
                        } else {
                            surahMeta?.name?.takeIf { it.isNotBlank() } ?: "Surah ${args.verseKey.surah}"
                        }

                        // Arabic verse text is hydrated off-main via Rust `getVerseShareText` in
                        // `StudioShareCardInput.hydrateOffMain` for all rewayat and verse ranges.
                        ShareCardSheet(
                            content = ShareCardContent(
                                surahNumber = args.verseKey.surah,
                                surahName = resolvedSurahName,
                                ayahStart = args.verseKey.ayah,
                                ayahEnd = args.endAyah,
                                arabicText = "",
                                translations = translations,
                            ),
                            onDismiss = scope.actions.back,
                            initialTheme = ShareCardTheme.Reading(activeReadingTheme.id),
                            rewayah = currentPreferences.rewayah,
                            script = currentPreferences.mushafScript,
                            engine = engine,
                        )
                    },
                )
            }

            BayaanLocalizationProvider(
                controller = deps.localizationController,
                fontProvider = deps.fontProvider,
            ) {
                val activeStrings = LocalBayaanStrings.current
                BayaanTheme(
                    readingTheme = activeReadingTheme,
                    accent = activeAccent,
                    language = activeStrings.language,
                    themeCatalog = themeCatalog,
                ) {
                    // Every screen that reads the bundled data is empty until it is unpacked, so say
                    // why here too, not only in the reader.
                    LaunchedEffect(mushafDataUnavailable) {
                        if (mushafDataUnavailable) {
                            val title = activeStrings.get(KEY_MUSHAF_LOAD_FAILED_TITLE)
                            val body = activeStrings.get(KEY_MUSHAF_LOAD_FAILED_BODY)
                            runCatching {
                                Toast.makeText(this@MainActivity, "$title: $body", Toast.LENGTH_LONG).show()
                            }
                        }
                    }
                    val observedDirection = LocalLayoutDirection.current
                    SideEffect {
                        lastObservedLayoutDirection = observedDirection
                        lastObservedAllowsLetterSpacing = activeStrings.allowsLetterSpacing
                        lastObservedUiLanguage = activeStrings.language
                    }
                    if (isBlockingUpgrade) {
                        AndroidUpgradeProgressOverlay(
                            state = upgradeState,
                            onRetry = { app.launchRetryUpgradeMigration() },
                            onContinue = { app.launchContinueWithoutUpgrade() },
                        )
                    } else {
                        ShareCardStudioHost(presenter = studioShareCardPresenter) {
                            BayaanNavHost(
                                repository = deps.repository,
                                playerBridge = deps.playerBridge,
                                // BayaanApplication + BayaanLocalizationProvider + LanguageSettingsPage
                                // are the single authoritative owners of localizationController and
                                // AppCompatDelegate.setApplicationLocales.
                                onLanguageChanged = {},
                                pendingDeepLink = deepLink,
                                onDeepLinkConsumed = { pendingDeepLink.value = null },
                                sidebarCollapsed = settingsState.tabletSidebarCollapsed,
                                onToggleSidebarCollapsed = {
                                    deps.settingsBridge.update {
                                        it.copy(tabletSidebarCollapsed = !it.tabletSidebarCollapsed)
                                    }
                                },
                                screens = screenSlots,
                                miniPlayerSlot = { state, actions, slotModifier ->
                                    MiniPlayerBar(
                                        state = state,
                                        actions = actions,
                                        modifier = slotModifier,
                                    )
                                },
                                fullPlayerWithQueueSlot = { state, actions, startWithQueue, onDismiss ->
                                    FullPlayerSheet(
                                        state = state,
                                        actions = actions,
                                        onDismiss = onDismiss,
                                        startWithQueue = startWithQueue,
                                    )
                                },
                                enableColdMushafRestore = true,
                                hasIncomingLaunchIntent = hasIncomingLaunchIntent,
                                onRouteChanged = { route ->
                                    lastObservedRoute = route
                                    isMushafActive = BayaanRoutes.routeBase(route) == "mushaf"
                                },
                            )
                            val apiDisrupted by app.catalogSyncService.apiDisrupted
                                .collectAsStateWithLifecycle()
                            NetworkStatusObserver(
                                isBackendDisrupted = apiDisrupted,
                                onReconnect = {
                                    retryFailedTimestamps(app)
                                    if (app.nativeEngine.isHydrated.value) {
                                        app.catalogSyncService.scheduleReconnectSync()
                                    }
                                },
                            )
                            WhatsNewLaunchHost(engine = app.nativeEngine.engine)
                        }
                    }
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        val app = application as? BayaanApplication ?: return
        // Set before the early return: a start during the migration is still the first one.
        val isWarmStart = hasStartedOnce
        hasStartedOnce = true
        if (app.isBlockingUpgradeStartup()) {
            // Defer widget observer registration, Glance pushes, Tasbeeh queue drains, and
            // warm-resume analytics while cold-boot RN v2 migration is running or failed.
            return
        }
        // The restore at launch checks this too, but a process that stays alive never restores again.
        runCatching { AdhkarSessionRuntime.existingForBridge(app.playerBridge)?.dropStaleSession() }
        // Offline, another attempt would only fail again.
        val connectivity = getSystemService(ConnectivityManager::class.java)
        if (connectivity?.activeNetwork != null) retryFailedTimestamps(app)
        runCatching { BayaanWidgetSyncManager.ensureRuntimeObserverRegistered(app) }
        if (isWarmStart) {
            runCatching {
                app.analyticsCoordinator.onAppLifecycleChanged(FfiAppLifecycleState.ACTIVE)
            }
            // Warm foreground resume: drain Home Screen Tasbeeh taps & queued widget commands
            // off the main thread and refresh Glance widgets + requested artwork.
            runCatching { BayaanWidgetSyncManager.syncAsync(app) }
        } else {
            // Also drain any Tasbeeh taps made before cold launch if present.
            val pendingTasbeeh = runCatching { WidgetStorage.readPendingTasbeehJson(app) }.getOrNull()
            if (!pendingTasbeeh.isNullOrBlank() && pendingTasbeeh.trim() != "[]") {
                runCatching { BayaanWidgetSyncManager.syncAsync(app) }
            }
        }
    }

    private fun retryFailedTimestamps(app: BayaanApplication) {
        (app.playerBridge as? BayaanPlaybackController)?.retryFailedTimestamps()
    }

    /** Opens the reader where [surahId] starts; only a verse the user asked for is flashed. */
    private fun openSurahInMushaf(scope: BayaanDestinationScope, surahId: Int) {
        lifecycleScope.launch {
            val script = scope.repository.observePreferences().value.mushafScript
            val page = scope.repository.getPageForVerse(VerseKey(surahId, 1), script)
            scope.actions.openMushafSurah(page, surahId)
        }
    }

    /** Plays one surah of [stream]; runs in the Activity scope because its screen is closing. */
    private fun playSingleSurah(
        scope: BayaanDestinationScope,
        deps: ShellDependencies,
        engine: BayaanEngine,
        surahId: Int,
        reciter: FfiCatalogReciter,
        stream: FfiCatalogRewayahStream,
    ) {
        val strings = deps.localizationController.strings.value
        lifecycleScope.launch {
            val track = withContext(Dispatchers.IO) {
                val surah = RustQuranMetadata.surahById(surahId) ?: return@withContext null
                val localPath = scope.repository.resolveLocalSurahPath(reciter.id, stream.id, surahId)
                val url = localPath ?: runCatching {
                    engine.buildSurahAudioUrl(reciter.id, stream.id, surahId.toUShort())
                }.getOrDefault("")
                if (url.isBlank()) return@withContext null
                AudioTrack(
                    id = "${reciter.id}:${stream.id}:$surahId",
                    source = AudioSourceKind.MAIN,
                    title = surahDisplayName(surah, strings.isRtl),
                    subtitle = localizedRewayahShortName(stream, engine, strings),
                    artist = reciterLocalizedName(reciter, strings.isRtl),
                    url = url,
                    localPath = localPath,
                    artworkUrl = reciter.imageUrl,
                    surah = surahId,
                    reciterId = reciter.id,
                    rewayahId = stream.id,
                )
            } ?: return@launch
            scope.playerBridge.dispatch(
                AudioCommand.LoadQueue(
                    source = AudioSourceKind.MAIN,
                    tracks = listOf(track),
                    startIndex = 0,
                    autoPlay = true,
                ),
            )
        }
    }

    /**
     * Returns an action that picks one audio file and imports it already tagged with the given
     * reciter, so it stays on that reciter's page even if the organize sheet is closed unsaved.
     */
    @Composable
    private fun rememberReciterUploadPicker(
        app: BayaanApplication,
        deps: ShellDependencies,
        onImported: (uploadId: String) -> Unit,
    ): (reciterId: String) -> Unit {
        val coroutineScope = rememberCoroutineScope()
        val currentOnImported by rememberUpdatedState(onImported)
        var targetReciterId by rememberSaveable { mutableStateOf<String?>(null) }
        val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
            val reciterId = targetReciterId
            targetReciterId = null
            if (uri == null || reciterId == null) return@rememberLauncherForActivityResult
            coroutineScope.launch {
                val result = withContext(Dispatchers.IO) {
                    val uploads = RustUploadsRepository(app.nativeEngine.engine, filesDir)
                    UploadImporter(this@MainActivity, uploads).importUri(uri, reciterId = reciterId)
                }
                when (result) {
                    is ImportResult.Success -> currentOnImported(result.upload.id)
                    is ImportResult.Failure -> showImportFailure(result, deps)
                }
            }
        }
        return { reciterId ->
            targetReciterId = reciterId
            picker.launch(arrayOf("audio/*"))
        }
    }

    private fun showImportFailure(failure: ImportResult.Failure, deps: ShellDependencies) {
        val message = deps.localizationController.strings.value
            .get(failure.reasonKey, fallback = failure.reason)
            .takeIf { it.isNotBlank() }
            ?: return
        runCatching { Toast.makeText(this, message, Toast.LENGTH_SHORT).show() }
    }

    /** Tells the user a surah did not download (`downloadFailedToast.ts`). */
    private fun showDownloadFailure(task: DownloadTaskProjection, deps: ShellDependencies) {
        val strings = deps.localizationController.strings.value
        val surahName = BayaanDownloadExecutor.parseMetadataInt(task.metadataJson, "surah")
            ?.let { RustQuranMetadata.surahById(it) }
            ?.let { surahDisplayName(it, strings.isRtl) }
            ?: task.title
        val connectivity = getSystemService(ConnectivityManager::class.java)
        val isOffline = task.errorCode == "offline" ||
            (connectivity != null && connectivity.activeNetwork == null)
        val title = strings.format("sheets:options.downloadFailedTitle", mapOf("surah" to surahName))
        val hint = strings.get(
            if (isOffline) "sheets:options.downloadOfflineHint" else "sheets:options.downloadFailedHint",
        )
        runCatching { Toast.makeText(this, "$title: $hint", Toast.LENGTH_LONG).show() }
    }

    private suspend fun processShareInRequest(
        req: ShareInRequest,
        app: BayaanApplication,
        deps: ShellDependencies,
    ) {
        val (batch, postAction) = try {
            withContext(Dispatchers.IO) {
                val uploadsRepo = RustUploadsRepository(app.nativeEngine.engine, filesDir)
                val importer = UploadImporter(this@MainActivity, uploadsRepo)
                val importedBatch = importer.importUris(req.uris)
                val importedIds = importedBatch.imported.map { it.upload.id }
                val action = uploadsRepo.postImportAction(importedIds)
                importedBatch to action
            }
        } catch (cancel: CancellationException) {
            throw cancel
        } catch (err: Throwable) {
            Log.w(TAG, "Audio Share-In import failed", err)
            return
        }

        val strings = deps.localizationController.strings.value
        when (postAction) {
            is FfiShareExtensionPostImportAction.OpenOrganizeSheet -> {
                val msg = strings.get("common:app.fileImported", fallback = "File imported")
                runCatching { Toast.makeText(this@MainActivity, msg, Toast.LENGTH_SHORT).show() }
                val target = DeepLinkTarget.Uploads(organizeUploadId = postAction.uploadId)
                lastShareInPostImportTarget = target
                pendingDeepLink.value = target
                runCatching { BayaanWidgetSyncManager.syncAsync(app) }
            }
            is FfiShareExtensionPostImportAction.NavigateToUploadsList -> {
                val count = postAction.importedCount.toLong()
                val msg = strings.plural(
                    key = "common:app.filesImported",
                    count = count,
                    params = mapOf("count" to strings.formatNumber(count)),
                    fallback = "$count files imported",
                )
                runCatching { Toast.makeText(this@MainActivity, msg, Toast.LENGTH_SHORT).show() }
                val target = DeepLinkTarget.Uploads(organizeUploadId = null)
                lastShareInPostImportTarget = target
                pendingDeepLink.value = target
                runCatching { BayaanWidgetSyncManager.syncAsync(app) }
            }
            FfiShareExtensionPostImportAction.None -> {
                batch.failures.firstOrNull()?.let { failure -> showImportFailure(failure, deps) }
            }
        }
    }

    override fun onStop() {
        super.onStop()
        if (!isChangingConfigurations) {
            val app = application as? BayaanApplication ?: return
            runCatching {
                app.analyticsCoordinator.onAppLifecycleChanged(FfiAppLifecycleState.BACKGROUND)
            }
        }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        outState.putBoolean(KEY_LAUNCH_INTENT_PENDING, launchIntentPending)
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        applyOrientationPolicy(
            isTablet = isTabletConfiguration(newConfig),
            isMushafActive = isMushafRouteActive,
        )
        val app = application as? BayaanApplication ?: return
        if (app.isBlockingUpgradeStartup()) return
        val configLocaleTags = extractConfigLocaleTags(newConfig)
        val changed = app.localizationController.reconcileWithSystemAndAppLocales(
            systemLocaleTags = configLocaleTags,
            preferOsSystemLocales = false,
        )
        if (changed != null) {
            val (choice, resolved) = changed
            val bridgeState = app.settingsBridge.state.value
            if (bridgeState.hasHydrated &&
                (bridgeState.languageChoice != choice || bridgeState.language != resolved)
            ) {
                val synced = choice != AppLanguageChoice.SYSTEM &&
                    BayaanLocalizationController.readAppCompatLanguageChoice() == choice
                app.settingsBridge.setLanguageChoice(
                    choice = choice,
                    resolvedLanguage = resolved,
                    appCompatLocaleSynced = synced,
                )
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val app = application as? BayaanApplication ?: return
        if (app.startupError != null) {
            launchIntentPending = true
            return
        }
        handleIncomingIntent(intent = intent, app = app, isInitial = false)
    }

    internal fun peekPendingDeepLink(): DeepLinkTarget? = pendingDeepLink.value

    internal fun peekPendingShareUris(): List<Uri> = pendingShareIn.value?.uris.orEmpty()

    private fun applyOrientationPolicy(isTablet: Boolean, isMushafActive: Boolean) {
        when {
            isTablet -> requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            !isMushafActive -> requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
    }

    private fun isTabletConfiguration(config: Configuration): Boolean =
        if (config.screenWidthDp > 0 && config.screenHeightDp > 0) {
            TabletLayout.usesSidebar(
                widthDp = config.screenWidthDp,
                heightDp = config.screenHeightDp,
            )
        } else {
            config.smallestScreenWidthDp >= TabletLayout.TabletMinShortestSide.value.toInt()
        }

    private fun extractConfigLocaleTags(config: Configuration): List<String> {
        val locales = config.locales
        if (locales.isEmpty) return emptyList()
        return List(locales.size()) { idx -> locales[idx].toLanguageTag() }
            .filter { it.isNotBlank() }
    }

    private fun handleIncomingIntent(
        intent: Intent?,
        app: BayaanApplication,
        isInitial: Boolean,
    ) {
        if (intent == null) return

        // 1. Incoming Android Share-In (`ACTION_SEND` / `ACTION_SEND_MULTIPLE`, `audio/*`)
        val audioUris = extractAudioShareUris(intent)
        if (audioUris.isNotEmpty()) {
            hasIncomingLaunchIntent = true
            pendingShareIn.value = ShareInRequest(
                nonce = shareRequestCounter.incrementAndGet(),
                uris = audioUris,
            )
            // Clear action so configuration changes never re-import the same shared audio.
            intent.action = null
            return
        }

        // 2. Custom-scheme (`bayaan://`) or verified HTTPS App Link routed strictly via Rust.
        val raw = intent.dataString ?: return
        val resolution = BayaanDeepLinkRouter.resolveWithEngine(
            raw = raw,
            engine = app.nativeEngine.engine,
            isInitial = isInitial,
        )
        val destination = resolution.destination
        val target = mapDestinationToTarget(destination)
        if (target != null) {
            if (resolution.cancelsColdMushafRestore) {
                hasIncomingLaunchIntent = true
            }
            surahLinkJob?.cancel()
            listFocusDhikrId = (destination as? DeepLinkDestination.Adhkar)?.takeIf { it.focusOnly }?.dhikrId
            if (destination is DeepLinkDestination.Quran && destination.ayah == null) {
                openSurahLink(VerseKey(destination.surah, 1), destination.rewayah, app)
            } else {
                pendingDeepLink.value = target
            }
        }
    }

    /**
     * A link to a surah without an ayah opens the surah's first page with no verse flashed. The
     * page depends on the script, which an upgrade may still be importing, and the lookup can load
     * the Mushaf databases, so it runs off the main thread once the shell is unblocked.
     */
    private fun openSurahLink(firstVerse: VerseKey, rewayah: RewayahId?, app: BayaanApplication) {
        surahLinkJob = lifecycleScope.launch {
            app.upgradeMigrator.state.first {
                it !is AndroidUpgradeState.Migrating && it !is AndroidUpgradeState.Failed
            }
            val script = app.repository.observePreferences().value.mushafScript
            val page = app.repository.getPageForVerse(firstVerse, script)
            pendingDeepLink.value = DeepLinkTarget.MushafPage(page = page, rewayah = rewayah, surah = firstVerse.surah)
        }
    }

    private class ShellDependencies(
        val repository: com.bayaan.nativeapp.core.BayaanRepository,
        val settingsBridge: com.bayaan.nativeapp.ui.settings.RustSettingsBridge,
        val playerBridge: com.bayaan.nativeapp.core.PlayerBridge,
        val localizationController: com.bayaan.nativeapp.i18n.BayaanLocalizationController,
        val fontProvider: com.bayaan.nativeapp.i18n.LocaleFontProvider,
        val downloadsController: com.bayaan.nativeapp.ui.settings.DownloadsController,
        val downloadExecutor: com.bayaan.nativeapp.data.download.BayaanDownloadExecutor,
        val migrationRunner: com.bayaan.nativeapp.ui.settings.LegacyMigrationRunner,
        val upgradeMigrator: com.bayaan.nativeapp.migration.AndroidUpgradeMigrator,
        val analyticsCoordinator: com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator,
    )

    companion object {
        private const val TAG = "MainActivity"
        private const val KEY_LAUNCH_INTENT_PENDING = "bayaan.launch_intent_pending"
        private const val DOWNLOAD_FAILURE_TOAST_GAP_MS = 3_000L
        private const val KEY_MUSHAF_LOAD_FAILED_TITLE = "reader:mushaf.loadFailedTitle"
        private const val KEY_MUSHAF_LOAD_FAILED_BODY = "reader:mushaf.loadFailedBody"

        /** The scrims `enableEdgeToEdge()` uses by default (not public in androidx.activity). */
        private const val NAV_BAR_LIGHT_SCRIM: Int = 0xE6FFFFFF.toInt()
        private const val NAV_BAR_DARK_SCRIM: Int = 0x801B1B1B.toInt()

        /**
         * Extracts incoming audio [Uri]s from `Intent.ACTION_SEND` / `Intent.ACTION_SEND_MULTIPLE`
         * strictly validating audio MIME types (`audio/` prefix, `application/ogg`, or wildcard).
         */
        fun extractAudioShareUris(intent: Intent?): List<Uri> {
            if (intent == null) return emptyList()
            val action = intent.action
            if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) {
                return emptyList()
            }
            val mime = intent.type?.trim()?.lowercase()
            if (!mime.isNullOrEmpty() &&
                !mime.startsWith("audio/") &&
                mime != "*/*" &&
                mime != "application/ogg"
            ) {
                return emptyList()
            }
            return UploadImporter.extractAudioUrisFromIntent(intent)
        }

        /** Maps Rust's [FfiShareExtensionPostImportAction] into a typed navigation [DeepLinkTarget]. */
        fun routeShareInPostImportAction(
            action: FfiShareExtensionPostImportAction,
        ): DeepLinkTarget? = when (action) {
            is FfiShareExtensionPostImportAction.OpenOrganizeSheet ->
                DeepLinkTarget.Uploads(organizeUploadId = action.uploadId)
            is FfiShareExtensionPostImportAction.NavigateToUploadsList ->
                DeepLinkTarget.Uploads(organizeUploadId = null)
            FfiShareExtensionPostImportAction.None -> null
        }

        /** Maps a parsed [DeepLinkDestination] exhaustively into [DeepLinkTarget]. */
        fun mapDestinationToTarget(dest: DeepLinkDestination): DeepLinkTarget? = when (dest) {
            DeepLinkDestination.Home -> DeepLinkTarget.Tab(BayaanRoutes.HOME)
            DeepLinkDestination.Surahs -> DeepLinkTarget.Tab(BayaanRoutes.SURAHS)
            DeepLinkDestination.Search -> DeepLinkTarget.Tab(BayaanRoutes.SEARCH)
            DeepLinkDestination.Collection -> DeepLinkTarget.Tab(BayaanRoutes.COLLECTION)
            is DeepLinkDestination.CollectionSection -> DeepLinkTarget.CollectionSection(dest.section)
            DeepLinkDestination.Settings -> DeepLinkTarget.Tab(BayaanRoutes.SETTINGS)
            DeepLinkDestination.Player -> DeepLinkTarget.OpenPlayer
            is DeepLinkDestination.Reciter -> DeepLinkTarget.Reciter(
                reciterId = dest.slug,
                surah = dest.surah,
                rewayah = dest.rewayah,
                startSeconds = dest.startSeconds,
            )
            is DeepLinkDestination.Adhkar -> DeepLinkTarget.Adhkar(
                categoryId = dest.category,
                dhikrId = dest.dhikrId,
                openSaved = dest.openSaved,
            )
            DeepLinkDestination.AdhkarPlaying -> DeepLinkTarget.AdhkarPlaying
            is DeepLinkDestination.Mushaf -> DeepLinkTarget.MushafPage(
                page = dest.page,
                rewayah = dest.rewayah,
                themeHint = dest.themeHint,
            )
            is DeepLinkDestination.Quran -> {
                VerseKey.ofOrNull(dest.surah, dest.ayah ?: 1)?.let { vk ->
                    DeepLinkTarget.QuranVerse(
                        verseKey = vk,
                        rewayah = dest.rewayah,
                        wordPosition = dest.wordPosition,
                        themeHint = dest.themeHint,
                    )
                }
            }
            is DeepLinkDestination.ShareExtensionHandoff -> DeepLinkTarget.Uploads(organizeUploadId = null)
            is DeepLinkDestination.WidgetAction -> DeepLinkTarget.WidgetCommand(dest.command)
            is DeepLinkDestination.Unknown -> null
        }

        /**
         * Parses all canonical `origin/develop` custom-scheme (`bayaan://...`) and App Link
         * (`https://app.thebayaan.com/...`) URIs strictly via Rust [BayaanDeepLinkRouter].
         */
        fun parseDeepLinkString(raw: String?, isInitial: Boolean = true): DeepLinkTarget? =
            mapDestinationToTarget(BayaanDeepLinkRouter.parse(raw = raw, isInitial = isInitial))

        fun parseDeepLinkUri(uri: Uri, isInitial: Boolean = true): DeepLinkTarget? =
            parseDeepLinkString(uri.toString(), isInitial = isInitial)

        fun parseDeepLink(
            scheme: String?,
            host: String?,
            pathSegments: List<String>,
        ): DeepLinkTarget? {
            if (!scheme.equals(BayaanDeepLinkRouter.SCHEME, ignoreCase = true)) return null
            val cleanHost = host?.trim()?.takeIf { it.isNotEmpty() } ?: return null
            if (pathSegments.isEmpty()) return null
            val raw = "$scheme://$cleanHost/${pathSegments.joinToString("/")}"
            return parseDeepLinkString(raw, isInitial = true)
        }
    }
}
