package com.bayaan.nativeapp.core

import android.app.Activity
import android.app.Application
import android.content.ComponentCallbacks2
import android.content.SharedPreferences
import android.os.Bundle
import android.util.Log
import com.bayaan.core.ffi.FfiAppLifecycleState
import com.bayaan.core.ffi.FfiCancellationToken
import com.bayaan.core.ffi.FfiEngineEvent
import com.bayaan.core.ffi.FfiUserDataDomain
import com.bayaan.core.ffi.FfiWidgetKind
import com.bayaan.core.models.DownloadKind
import com.bayaan.nativeapp.BuildConfig
import com.bayaan.nativeapp.MainActivity
import com.bayaan.nativeapp.analytics.BayaanAnalyticsCoordinator
import com.bayaan.nativeapp.analytics.ColdBootWatchdog
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.data.bootstrap.AssetBootstrapManager
import com.bayaan.nativeapp.data.download.BayaanDownloadExecutor
import com.bayaan.nativeapp.data.download.BayaanOkHttpFactory
import com.bayaan.nativeapp.data.download.DownloadWorkerBridge
import com.bayaan.nativeapp.data.sync.CatalogSyncService
import com.bayaan.nativeapp.i18n.AppLanguageChoice
import com.bayaan.nativeapp.i18n.BayaanLocalizationController
import com.bayaan.nativeapp.i18n.LocaleFontProvider
import com.bayaan.nativeapp.i18n.UniFfiRustI18nBridge
import com.bayaan.nativeapp.media.BayaanAudioRuntime
import com.bayaan.nativeapp.media.BayaanPlaybackController
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import com.bayaan.nativeapp.migration.AndroidMigrationRequirement
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import com.bayaan.nativeapp.migration.AndroidUpgradeResult
import com.bayaan.nativeapp.share.StudioShareCardPresenter
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.settings.DownloadsController
import com.bayaan.nativeapp.ui.settings.EngineLegacyMigrationRunner
import com.bayaan.nativeapp.ui.settings.LegacyMigrationRunner
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager
import com.bayaan.nativeapp.widget.WidgetUpdater
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient

/**
 * Application entry point owning the single process-wide Rust [UniFfiBayaanNativeEngine],
 * [BayaanRepository], [BayaanDownloadExecutor], [BayaanLocalizationController],
 * [LocaleFontProvider], [AudioFocusCoordinator], [ShareCardPresenter], and
 * [BayaanPlaybackController].
 *
 * Cold-boot lifecycle:
 * 1. **Phase 1 (`BayaanEngine.openFast`):** Opens ONLY WAL `UserDb` + embedded `en`/`ar`
 *    locales and attaches [com.bayaan.core.ffi.BayaanEngineObserver] in `< 15 ms`.
 *    Hydrates all 14 canonical Reading Themes (`getReadingThemes()`) and persisted app settings
 *    (`getAppSettings()`) immediately before the first Compose frame.
 * 2. **Phase 2 (Background `Dispatchers.IO`):** Runs [AssetBootstrapManager.bootstrap], then
 *    either `reloadAssetsDir` (on first install / asset upgrade) or `hydrateBackground` (on
 *    warm launch) with a cooperative [FfiCancellationToken], followed by Rust's safe orphan sweep.
 * 3. **Memory Pressure:** Forwards `onTrimMemory` / `onLowMemory` directly into Rust's bounded
 *    Mushaf LRU cache (`onMemoryPressure`).
 */
open class BayaanApplication : Application() {

    private val applicationScope = CoroutineScope(
        SupervisorJob() + Dispatchers.IO + CoroutineExceptionHandler { _, throwable ->
            Log.w(TAG, "Unhandled background error in BayaanApplication", throwable)
        },
    )

    val okHttpClient: OkHttpClient by lazy {
        BayaanOkHttpFactory.createClient(cacheDir = cacheDir)
    }

    val assetBootstrapManager: AssetBootstrapManager by lazy {
        AssetBootstrapManager.create(context = this)
    }

    val nativeEngine: UniFfiBayaanNativeEngine by lazy {
        UniFfiBayaanNativeEngine.openFast(context = this)
    }

    private val _readingThemeCatalog = MutableStateFlow(ReadingThemeCatalog.Empty)
    val readingThemeCatalog: StateFlow<ReadingThemeCatalog> = _readingThemeCatalog.asStateFlow()

    val localeFontProvider: LocaleFontProvider by lazy {
        LocaleFontProvider(
            paths = assetBootstrapManager.paths,
            assetManager = assets,
        )
    }

    val audioFocusCoordinator: AudioFocusCoordinator by lazy {
        AndroidAudioFocusCoordinator(context = this)
    }

    val shareCardPresenter: ShareCardPresenter by lazy {
        StudioShareCardPresenter(
            context = this,
            engineProvider = { nativeEngine.engine },
        )
    }

    internal open fun createAnalyticsCoordinator(): BayaanAnalyticsCoordinator =
        BayaanAnalyticsCoordinator.create(
            engineProvider = { nativeEngine.engine },
            okHttpClient = okHttpClient,
            postHogApiKey = BuildConfig.POSTHOG_API_KEY,
            sentryDsn = BuildConfig.SENTRY_DSN,
        )

    val analyticsCoordinator: BayaanAnalyticsCoordinator by lazy {
        createAnalyticsCoordinator()
    }

    internal open fun createCatalogSyncService(): CatalogSyncService =
        CatalogSyncService.create(
            engineProvider = { nativeEngine.engine },
            okHttpClient = okHttpClient,
            scope = applicationScope,
        )

    val catalogSyncService: CatalogSyncService by lazy {
        createCatalogSyncService()
    }

    private val phase2BootstrapStarted = AtomicBoolean(false)
    private val deferredAnalyticsHydrationPending = AtomicBoolean(false)
    private val foregroundActivityMounted = AtomicBoolean(false)
    private val mainActivityStartedOnce = AtomicBoolean(false)
    private val upgradeMigratorInitialized = AtomicBoolean(false)

    private val foregroundLifecycleCallbacks = object : ActivityLifecycleCallbacks {
        override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {
            if (activity is MainActivity) {
                foregroundActivityMounted.set(true)
            }
        }
        override fun onActivityStarted(activity: Activity) {
            if (activity is MainActivity) {
                // On warm foreground resume after initial launch, run Rust-debounced catalog sync
                // (strict no-op when unconfigured or while RN v2 upgrade migration blocks startup).
                if (!mainActivityStartedOnce.compareAndSet(false, true) &&
                    !isBlockingUpgradeStartup() &&
                    nativeEngine.isHydrated.value
                ) {
                    catalogSyncService.scheduleForegroundSync()
                }
            }
        }
        override fun onActivityResumed(activity: Activity) = Unit
        override fun onActivityPaused(activity: Activity) = Unit
        override fun onActivityStopped(activity: Activity) = Unit
        override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
        override fun onActivityDestroyed(activity: Activity) = Unit
    }

    /** Returns `true` while cold-boot RN v2 upgrade migration is running or blocked on failure. */
    fun isBlockingUpgradeStartup(): Boolean =
        upgradeMigratorInitialized.get() && upgradeMigrator.isBlockingAppStartup()

    /** Direct SharedPreferences access for [AndroidLegacyMigrationDiscovery] and tests. */
    internal fun getLegacySharedPreferences(name: String, mode: Int): SharedPreferences =
        getSharedPreferences(name, mode)

    val upgradeMigrator: AndroidUpgradeMigrator by lazy {
        val migrator = AndroidUpgradeMigrator.create(
            context = this,
            engineProvider = { nativeEngine.engine },
            engineEvents = nativeEngine.engineEvents,
            onLocaleSynced = { sync ->
                localizationController.setLanguageChoice(
                    choice = sync.choice,
                    syncSystemLocale = false,
                )
            },
            onMigrationCompleted = {
                // Synchronously hydrate Repository (_appSettings + _preferences), SettingsBridge,
                // and AnalyticsCoordinator BEFORE the blocking overlay dismisses so Frame 0 of
                // BayaanNavHost deterministically sees migrated theme, language, and
                // `lastScreenWasMushaf`, and analytics respects migrated opt-out + device_id.
                // Strictly read-only refresh (`R3-MINOR-3`): NEVER write-mutate `app:settings:v1`.
                runCatching {
                    val expected = nativeEngine.getAppSettings()
                    if (repository.observeAppSettings().value != expected) {
                        nativeEngine.dispatchEngineEvent(
                            FfiEngineEvent.UserDataChanged(listOf(FfiUserDataDomain.SETTINGS)),
                        )
                        val deadlineMs = System.currentTimeMillis() + 2_000L
                        while (repository.observeAppSettings().value != expected &&
                            System.currentTimeMillis() < deadlineMs
                        ) {
                            delay(5L)
                        }
                    }
                }.onFailure { err -> Log.w(TAG, "Post-migration repository refresh failed", err) }
                runCatching { settingsBridge.refreshFromRust() }
                    .onFailure { err -> Log.w(TAG, "Post-migration settingsBridge refresh failed", err) }
                runCatching { analyticsCoordinator.hydrateConsentFromRust() }
                    .onFailure { err -> Log.w(TAG, "Post-migration analytics consent hydration failed", err) }
                // Emit deferred `app_opened` strictly if MainActivity actually mounted in foreground;
                // background boots (WorkManager / BootReceiver / Glance) must NEVER emit `app_opened`.
                if (deferredAnalyticsHydrationPending.compareAndSet(true, false) &&
                    foregroundActivityMounted.get()
                ) {
                    runCatching { analyticsCoordinator.onAppMounted(FfiAppLifecycleState.ACTIVE) }
                        .onFailure { err -> Log.w(TAG, "Post-migration analytics onAppMounted failed", err) }
                }
            },
            onWidgetsRefreshRequested = {
                startPhase2BootstrapIfNeeded()
                runCatching { BayaanWidgetSyncManager.syncAsync(this) }
            },
        )
        upgradeMigratorInitialized.set(true)
        migrator
    }

    val localizationController: BayaanLocalizationController by lazy {
        val rawPref = runCatching {
            nativeEngine.engine.getPreference(RustSettingsBridge.KEY_LANGUAGE_PREFERENCE)
        }.getOrNull()
        val persistedChoice = AppLanguageChoice.fromStorage(rawPref)
        val persistedAppCompatSynced = runCatching {
            nativeEngine.engine.getPreference(RustSettingsBridge.KEY_APPCOMPAT_LOCALE_SYNCED)
                ?.trim()
                ?.trim('"')
                ?.equals("true", ignoreCase = true) == true
        }.getOrDefault(false)
        val osLocaleTags = BayaanLocalizationController.readOsSystemLocaleTags()
            .ifEmpty { AndroidLegacyMigrationDiscovery.resolveSystemLocales(this) }
        val resolvedLanguage = when (persistedChoice) {
            AppLanguageChoice.AR -> LanguageCode.AR
            AppLanguageChoice.EN -> LanguageCode.EN
            AppLanguageChoice.SYSTEM -> BayaanLocalizationController.resolveSystemShippedLanguage(
                systemLocaleTags = osLocaleTags,
            )
        }
        BayaanLocalizationController(
            rustBridge = UniFfiRustI18nBridge { nativeEngine.engine },
            initialLanguage = resolvedLanguage,
            initialChoice = persistedChoice,
            systemLocaleTags = osLocaleTags,
            expectAppCompatLocaleSync = !isBlockingUpgradeStartup() && persistedAppCompatSynced,
        )
    }

    val downloadExecutor: BayaanDownloadExecutor by lazy {
        BayaanDownloadExecutor.create(
            context = this,
            engineProvider = { nativeEngine.engine },
            okHttpClient = okHttpClient,
            engineEvents = nativeEngine.engineEvents,
            scope = applicationScope,
            onFileCommitted = { spec, _ ->
                when (spec.kind) {
                    DownloadKind.MUSHAF_DB,
                    DownloadKind.WBW_OVERLAY,
                    DownloadKind.TIMESTAMPS,
                    -> applicationScope.launch {
                        runCatching { nativeEngine.reloadAssetsDir(null) }
                    }
                    DownloadKind.QCF_FONT -> {
                        localeFontProvider.invalidateCaches()
                        MushafFontLoader.clearCache()
                    }
                    DownloadKind.TRANSLATION,
                    DownloadKind.TAFSEER_CHAPTER,
                    -> (downloadsController as? BayaanDownloadsBridge)?.refreshInstalledFromRust()
                    else -> Unit
                }
            },
        )
    }

    val downloadsController: DownloadsController by lazy {
        BayaanDownloadsBridge(
            downloadExecutor = downloadExecutor,
            nativeEngine = nativeEngine,
            wifiOnlyProvider = { settingsBridge.state.value.wifiOnlyDownloads },
            scope = applicationScope,
        )
    }

    val legacyMigrationRunner: LegacyMigrationRunner by lazy {
        EngineLegacyMigrationRunner(nativeEngine.engine)
    }

    val repository: BayaanRepository by lazy {
        RustBayaanRepository(
            nativeEngine = nativeEngine,
            documentsDir = filesDir,
            scope = applicationScope,
            onLastReadPageChanged = { _, _, _ ->
                runCatching {
                    WidgetUpdater.updateKinds(this, listOf(FfiWidgetKind.CONTINUE_READING))
                }
            },
        )
    }

    /** Single process-wide settings bridge backed by Rust `UserDb`, lifecycle-tied to [applicationScope]. */
    val settingsBridge: RustSettingsBridge by lazy {
        RustSettingsBridge(
            repository = repository,
            engineProvider = { nativeEngine.engine },
            parentScope = applicationScope,
        )
    }

    val playbackController: BayaanPlaybackController by lazy {
        BayaanPlaybackController(
            context = this,
            repository = repository,
        )
    }

    @Volatile
    private var hydrationCancelToken: FfiCancellationToken? = null

    @Volatile
    private var overridePlayerBridge: PlayerBridge? = null

    val playerBridge: PlayerBridge
        get() = overridePlayerBridge ?: playbackController

    fun attachPlayerBridge(bridge: PlayerBridge) {
        overridePlayerBridge = bridge
        if (bridge is BayaanPlaybackController) {
            BayaanAudioRuntime.configure(repository = repository, controller = bridge)
        }
    }

    /** Retries a failed RN v2 upgrade migration and runs deferred post-migration bootstrap on success. */
    suspend fun retryUpgradeMigration(): AndroidUpgradeResult =
        upgradeMigrator.retryMigration()

    /**
     * Launches a retry of a failed RN v2 upgrade migration on process-wide [applicationScope]
     * so configuration/locale-driven Activity recreation cannot cancel in-flight recovery.
     */
    fun launchRetryUpgradeMigration() {
        applicationScope.launch {
            try {
                upgradeMigrator.retryMigration()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                Log.w(TAG, "RN v2 upgrade retry encountered an error", err)
            }
        }
    }

    /** Seam allowing cold-boot integration tests to inject deterministic probe errors. */
    internal open fun probeColdBootUpgradeRequirement(): AndroidMigrationRequirement =
        upgradeMigrator.probeAndPrepareOnColdLaunch()

    /** Seam allowing cold-boot integration tests to synchronize Frame 0 before background stages run. */
    internal open fun awaitColdBootUpgradeStartGate() = Unit

    override fun onCreate() {
        super.onCreate()
        registerActivityLifecycleCallbacks(foregroundLifecycleCallbacks)

        // Arm the fail-closed 8-second cold-boot watchdog & chained crash handler before Phase 1.
        runCatching {
            analyticsCoordinator.coldBootWatchdog.start(ColdBootWatchdog.PHASE_OPEN_FAST)
            analyticsCoordinator.installCrashHandler()
        }

        // Phase 1: Non-blocking cold open (< 15 ms) — UserDb + embedded en/ar locales + observer.
        val engine = nativeEngine
        RustQuranMetadata.hydrate(engine)
        _readingThemeCatalog.value = ReadingThemeCatalog.fromFfi(engine.getReadingThemes())

        // Bind WorkManager download executor & Media3 audio runtime.
        DownloadWorkerBridge.configureClient(okHttpClient)
        DownloadWorkerBridge.bridge = downloadExecutor
        BayaanAudioRuntime.configure(
            repository = repository,
            controller = playbackController,
        )

        // Synchronously subscribe to Rust BayaanEngineObserver events (CoroutineStart.UNDISPATCHED)
        // BEFORE launching Phase 2 hydration & migration so SharedFlow(replay = 0) never drops events.
        // (`FfiEngineEvent.MigrationProgress` is collected strictly once by `upgradeMigrator`.)
        applicationScope.launch(start = CoroutineStart.UNDISPATCHED) {
            engine.engineEvents.collect { event ->
                when (event) {
                    is FfiEngineEvent.AssetsHydrated -> handleAssetsHydrated()
                    is FfiEngineEvent.CatalogUpdated -> {
                        if (!upgradeMigrator.isBlockingAppStartup()) {
                            runCatching { BayaanWidgetSyncManager.syncAsync(this@BayaanApplication) }
                        }
                    }
                    is FfiEngineEvent.AudioTransition -> {
                        audioFocusCoordinator.applyTransition(event.transition)
                    }
                    else -> Unit
                }
            }
        }

        // M10 RN v2.1.2-v2.4.0 Upgrade Gate (mirroring iOS `BayaanAppMain.swift`):
        // Synchronously run the sub-millisecond read-only probe BEFORE returning from onCreate()
        // so Frame 0 of MainActivity never flashes unhydrated Home, never prematurely hydrates
        // analytics (which would leak opt-out telemetry or clobber MMKV `analytics.device_id`),
        // and never runs Phase 2 widget sync / orphan sweep if migration fails.
        val probeOutcome = runCatching { probeColdBootUpgradeRequirement() }
        val requirement = probeOutcome.getOrNull()
        when {
            probeOutcome.isFailure -> {
                val err = probeOutcome.exceptionOrNull()
                    ?: IllegalStateException("RN v2 upgrade probe failed")
                Log.w(TAG, "RN v2 upgrade cold-launch probe encountered an error", err)
                deferredAnalyticsHydrationPending.set(true)
                upgradeMigrator.markColdLaunchProbeFailed(err)
            }
            requirement is AndroidMigrationRequirement.Required -> {
                deferredAnalyticsHydrationPending.set(true)
                applicationScope.launch {
                    awaitColdBootUpgradeStartGate()
                    try {
                        upgradeMigrator.runMigration(requirement.inventory)
                    } catch (cancelled: CancellationException) {
                        throw cancelled
                    } catch (err: Throwable) {
                        Log.w(TAG, "RN v2 upgrade migration encountered an error", err)
                    }
                }
            }
            else -> {
                // Fast-path (< 1 ms): fresh install or already verified migration.
                settingsBridge
                runCatching { analyticsCoordinator.hydrateConsentFromRust() }
                if (engine.isHydrated.value) {
                    applicationScope.launch { handleAssetsHydrated() }
                }
                startPhase2BootstrapIfNeeded()
            }
        }
    }

    private fun startPhase2BootstrapIfNeeded() {
        if (!phase2BootstrapStarted.compareAndSet(false, true)) return
        val engine = nativeEngine
        val cancelToken = FfiCancellationToken()
        hydrationCancelToken = cancelToken
        applicationScope.launch {
            analyticsCoordinator.coldBootWatchdog.updatePhase(ColdBootWatchdog.PHASE_ASSET_BOOTSTRAP)
            val state = assetBootstrapManager.bootstrap()
            analyticsCoordinator.coldBootWatchdog.updatePhase(ColdBootWatchdog.PHASE_RUST_HYDRATE)
            runCatching {
                if (state.isReady && state.didExtractNewFiles) {
                    engine.reloadAssetsDir(cancelToken)
                } else {
                    engine.hydrateBackground(cancelToken)
                }
            }.onFailure { err ->
                Log.w(TAG, "Phase 2 Rust background hydration encountered an error", err)
            }
            runCatching { downloadExecutor.sweepOrphans() }
        }
        applicationScope.launch {
            runCatching { WidgetUpdater.scheduleClocksIfNeeded(this@BayaanApplication) }
        }
    }

    private fun handleAssetsHydrated() {
        // Never sync/drain live widgets while RN v2 upgrade migration is running or failed.
        if (upgradeMigrator.isBlockingAppStartup()) return
        runCatching { nativeEngine.engine.applyReciterMerges() }
            .onFailure { err -> Log.w(TAG, "applyReciterMerges failed", err) }
        localizationController.reloadCurrentLanguage()
        localeFontProvider.invalidateCaches()
        MushafFontLoader.clearCache()
        downloadExecutor.refreshFromRust()
        (downloadsController as? BayaanDownloadsBridge)?.refreshInstalledFromRust()
        runCatching { BayaanWidgetSyncManager.syncAsync(this) }
        catalogSyncService.scheduleLaunchSync()
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) {
            repository.onMemoryPressure(level)
        }
    }

    @Suppress("DEPRECATION")
    override fun onLowMemory() {
        super.onLowMemory()
        repository.onMemoryPressure(ComponentCallbacks2.TRIM_MEMORY_COMPLETE)
    }

    override fun onTerminate() {
        shutdown()
        super.onTerminate()
    }

    /** Lifecycle-safe teardown detaching the Rust observer before closing the engine handle. */
    fun shutdown() {
        runCatching { unregisterActivityLifecycleCallbacks(foregroundLifecycleCallbacks) }
        hydrationCancelToken?.cancel()
        hydrationCancelToken = null
        runCatching { upgradeMigrator.cancel() }
        DownloadWorkerBridge.bridge = null
        audioFocusCoordinator.abandonFocus()
        runCatching { playbackController.release() }
        runCatching { analyticsCoordinator.close() }
        applicationScope.cancel()
        runCatching { nativeEngine.close() }
    }

    private companion object {
        const val TAG = "BayaanApplication"
    }
}
