package com.bayaan.nativeapp.core

import android.app.Activity
import android.app.Application
import android.content.ComponentCallbacks2
import android.content.SharedPreferences
import android.database.sqlite.SQLiteException
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import androidx.work.Configuration
import androidx.work.WorkManager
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
import com.bayaan.nativeapp.analytics.readProcessExits
import com.bayaan.nativeapp.core.model.LanguageCode
import com.bayaan.nativeapp.data.bootstrap.AssetBootstrapManager
import com.bayaan.nativeapp.data.bootstrap.BootstrapPhase
import com.bayaan.nativeapp.data.bootstrap.bundledFilesOf
import com.bayaan.nativeapp.data.download.AssetDownloadWorker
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
import com.bayaan.nativeapp.media.SurahListeningRecorder
import com.bayaan.nativeapp.migration.AndroidLegacyMigrationDiscovery
import com.bayaan.nativeapp.migration.AndroidMigrationRequirement
import com.bayaan.nativeapp.migration.AndroidUpgradeMigrator
import com.bayaan.nativeapp.migration.AndroidUpgradeResult
import com.bayaan.nativeapp.reminders.Reminders
import com.bayaan.nativeapp.share.StudioShareCardPresenter
import com.bayaan.nativeapp.ui.adhkar.AdhkarAssets
import com.bayaan.nativeapp.ui.home.localTimeContextOf
import com.bayaan.nativeapp.ui.mushaf.FontCopies
import com.bayaan.nativeapp.ui.mushaf.MushafFontLoader
import com.bayaan.nativeapp.ui.settings.DownloadsController
import com.bayaan.nativeapp.ui.settings.EngineLegacyMigrationRunner
import com.bayaan.nativeapp.ui.settings.LegacyMigrationRunner
import com.bayaan.nativeapp.ui.settings.RustSettingsBridge
import com.bayaan.nativeapp.ui.theme.ReadingThemeCatalog
import com.bayaan.nativeapp.widget.BayaanWidgetSyncManager
import com.bayaan.nativeapp.widget.WidgetUpdater
import com.bayaan.nativeapp.widget.ui.WidgetFontSize
import java.io.File
import java.time.LocalDateTime
import java.util.concurrent.Executor
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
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
open class BayaanApplication : Application(), Configuration.Provider {

    private val applicationScope = CoroutineScope(
        SupervisorJob() + Dispatchers.IO + CoroutineExceptionHandler { _, throwable ->
            Log.w(TAG, "Unhandled background error in BayaanApplication", throwable)
        },
    )

    /**
     * On a full disk WorkManager cannot open its own database. Without a handler it ends the process
     * seconds after every start, before the user can read why the app does not work or free storage.
     */
    override val workManagerConfiguration: Configuration
        get() = Configuration.Builder()
            .setInitializationExceptionHandler { err -> Log.w(TAG, "WorkManager could not start", err) }
            .setTaskExecutor(workTaskExecutor)
            .build()

    /** As many threads as WorkManager's own. The disk can also fill up later, while it writes its queue. */
    private val workTaskExecutor: Executor by lazy {
        val threads = Executors.newFixedThreadPool((Runtime.getRuntime().availableProcessors() - 1).coerceIn(2, 4))
        Executor { task ->
            threads.execute {
                try {
                    task.run()
                } catch (err: SQLiteException) {
                    Log.w(TAG, "WorkManager could not use its database", err)
                }
            }
        }
    }

    val okHttpClient: OkHttpClient by lazy {
        BayaanOkHttpFactory.createClient(cacheDir = cacheDir)
    }

    internal open fun createAssetBootstrapManager(): AssetBootstrapManager =
        AssetBootstrapManager.create(context = this)

    val assetBootstrapManager: AssetBootstrapManager by lazy {
        createAssetBootstrapManager()
    }

    val nativeEngine: UniFfiBayaanNativeEngine by lazy {
        UniFfiBayaanNativeEngine.openFast(context = this)
    }

    private val _readingThemeCatalog = MutableStateFlow(ReadingThemeCatalog.Empty)
    val readingThemeCatalog: StateFlow<ReadingThemeCatalog> = _readingThemeCatalog.asStateFlow()

    val localeFontProvider: LocaleFontProvider by lazy {
        FontCopies.provider(this, assetBootstrapManager.paths.fontsDir)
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
            storageDir = File(noBackupFilesDir, "analytics"),
            proguardUuid = BuildConfig.PROGUARD_UUID,
            processExitReader = { readProcessExits(this) },
        )

    val analyticsCoordinator: BayaanAnalyticsCoordinator by lazy {
        createAnalyticsCoordinator()
    }

    internal open fun createCatalogSyncService(): CatalogSyncService =
        CatalogSyncService.create(
            engineProvider = { nativeEngine.engine },
            okHttpClient = okHttpClient,
            scope = applicationScope,
            cacheFile = CatalogSyncService.cacheFile(this),
            onCatalogChanged = { nativeEngine.dispatchEngineEvent(FfiEngineEvent.CatalogUpdated("api")) },
        )

    val catalogSyncService: CatalogSyncService by lazy {
        createCatalogSyncService()
    }

    private val phase2BootstrapStarted = AtomicBoolean(false)
    private val assetBootstrapFailed = AtomicBoolean(false)
    private val bundledDataChecked = AtomicBoolean(false)
    private val deferredAnalyticsHydrationPending = AtomicBoolean(false)
    private val foregroundActivityMounted = AtomicBoolean(false)
    private val mainActivityStartedOnce = AtomicBoolean(false)
    private val startedMainActivities = AtomicInteger(0)
    private val liveMainActivities = AtomicInteger(0)
    private val upgradeMigratorInitialized = AtomicBoolean(false)

    /** Why [startShell] failed (e.g. `UserDb` cannot be opened on a full disk), or `null` once it ran. */
    @Volatile
    var startupError: Throwable? = null
        private set

    private var widgetFontSize: WidgetFontSize? = null
    private var engineEventsJob: Job? = null
    private var listenTrackerJob: Job? = null
    private var surahListeningJob: Job? = null

    private val _mushafDataUnavailable = MutableStateFlow(false)

    /** `true` while the bundled data could not be unpacked and there is no earlier copy to read. */
    val mushafDataUnavailable: StateFlow<Boolean> = _mushafDataUnavailable.asStateFlow()

    /** The reading reminders: the choices, their alarms and what counts as read today. */
    val reminders: Reminders by lazy { Reminders.of(this, applicationScope) }

    /** Whether the app is on screen; a reminder is not shown then. */
    val isInForeground: Boolean get() = startedMainActivities.get() > 0

    /** AppCompat stores an app language only through its own activity, [MainActivity], not a widget's. */
    internal val canPersistAppLocale: Boolean get() = liveMainActivities.get() > 0

    private val foregroundLifecycleCallbacks = object : ActivityLifecycleCallbacks {
        override fun onActivityCreated(activity: Activity, savedInstanceState: Bundle?) {
            if (activity is MainActivity) {
                foregroundActivityMounted.set(true)
                liveMainActivities.incrementAndGet()
            }
        }
        override fun onActivityStarted(activity: Activity) {
            if (activity is MainActivity) {
                startedMainActivities.incrementAndGet()
                // The permission or the time zone may have changed while the app was away.
                reminders.requestSync()
                // On warm foreground resume after initial launch, run Rust-debounced catalog sync
                // (strict no-op when unconfigured or while RN v2 upgrade migration blocks startup).
                if (!mainActivityStartedOnce.compareAndSet(false, true) &&
                    !isBlockingUpgradeStartup()
                ) {
                    // The user may have freed storage while the app was in the background.
                    retryAssetBootstrap()
                    if (nativeEngine.isHydrated.value) {
                        catalogSyncService.scheduleForegroundSync()
                    }
                }
            }
        }
        override fun onActivityResumed(activity: Activity) = Unit
        override fun onActivityPaused(activity: Activity) = Unit
        override fun onActivityStopped(activity: Activity) {
            if (activity is MainActivity) {
                val isLeaving = startedMainActivities.decrementAndGet() == 0 && !activity.isChangingConfigurations
                if (isLeaving) reminders.requestSync()
            }
        }
        override fun onActivitySaveInstanceState(activity: Activity, outState: Bundle) = Unit
        override fun onActivityDestroyed(activity: Activity) {
            if (activity is MainActivity) liveMainActivities.decrementAndGet()
        }
    }

    /**
     * Returns `true` while cold-boot RN v2 upgrade migration is running or blocked on failure, or
     * while [startupError] is set, so nothing outside the shell touches an engine that did not open.
     */
    fun isBlockingUpgradeStartup(): Boolean =
        startupError != null ||
            (upgradeMigratorInitialized.get() && upgradeMigrator.isBlockingAppStartup())

    /** Direct SharedPreferences access for [AndroidLegacyMigrationDiscovery] and tests. */
    internal fun getLegacySharedPreferences(name: String, mode: Int): SharedPreferences =
        getSharedPreferences(name, mode)

    val upgradeMigrator: AndroidUpgradeMigrator by lazy {
        val migrator = AndroidUpgradeMigrator.create(
            context = this,
            engineProvider = { nativeEngine.engine },
            engineEvents = nativeEngine.engineEvents,
            canPersistLocale = { canPersistAppLocale },
            onLocaleSynced = { sync ->
                localizationController.setLanguageChoice(
                    choice = sync.choice,
                    syncSystemLocale = false,
                )
            },
            onMigrationCompleted = { hydrateStoresAfterUpgrade(isAnalyticsChoiceKnown = true) },
            onStartupUnblocked = {
                // First, so the stores below already read the choice it may write.
                val isAnalyticsChoiceKnown = settleAnalyticsChoiceWithoutImport()
                hydrateStoresAfterUpgrade(isAnalyticsChoiceKnown = isAnalyticsChoiceKnown)
            },
            onWidgetsRefreshRequested = {
                startPhase2BootstrapIfNeeded()
                // The imported reminder choices can be scheduled now.
                reminders.noteImportEnded()
                runCatching { BayaanWidgetSyncManager.syncAsync(this) }
            },
        )
        upgradeMigratorInitialized.set(true)
        migrator
    }

    /**
     * Synchronously hydrates Repository (_appSettings + _preferences), SettingsBridge, and
     * AnalyticsCoordinator BEFORE the blocking overlay dismisses so Frame 0 of BayaanNavHost
     * deterministically sees migrated theme, language, and `lastScreenWasMushaf`, and analytics
     * respects migrated opt-out + device_id.
     * Strictly read-only refresh (`R3-MINOR-3`): NEVER write-mutate `app:settings:v1`.
     */
    private suspend fun hydrateStoresAfterUpgrade(isAnalyticsChoiceKnown: Boolean) {
        runCatching {
            val expected = nativeEngine.getAppSettings()
            // Also when the app settings are equal: imported choices such as `follow-along-store`
            // are saved outside them.
            nativeEngine.dispatchEngineEvent(
                FfiEngineEvent.UserDataChanged(listOf(FfiUserDataDomain.SETTINGS)),
            )
            val deadlineMs = System.currentTimeMillis() + 2_000L
            while (repository.observeAppSettings().value != expected &&
                System.currentTimeMillis() < deadlineMs
            ) {
                delay(5L)
            }
        }.onFailure { err -> Log.w(TAG, "Post-migration repository refresh failed", err) }
        runCatching { settingsBridge.refreshFromRust() }
            .onFailure { err -> Log.w(TAG, "Post-migration settingsBridge refresh failed", err) }
        if (isAnalyticsChoiceKnown) {
            runCatching { analyticsCoordinator.hydrateConsentFromRust() }
                .onFailure { err -> Log.w(TAG, "Post-migration analytics consent hydration failed", err) }
        }
        // Emit deferred `app_opened` strictly if MainActivity actually mounted in foreground;
        // background boots (WorkManager / BootReceiver / Glance) must NEVER emit `app_opened`.
        if (deferredAnalyticsHydrationPending.compareAndSet(true, false) &&
            foregroundActivityMounted.get()
        ) {
            // If the user left during the migration, the next onStart() sends `app_opened`.
            val lifecycleState = if (startedMainActivities.get() > 0) {
                FfiAppLifecycleState.ACTIVE
            } else {
                FfiAppLifecycleState.BACKGROUND
            }
            runCatching { analyticsCoordinator.onAppMounted(lifecycleState) }
                .onFailure { err -> Log.w(TAG, "Post-migration analytics onAppMounted failed", err) }
        }
    }

    /**
     * The app opens without a completed import. Rust reads a missing choice as consent, so while
     * the opt-out of the React Native app was not imported, analytics is turned off for this and
     * later launches; the user can turn it on in Settings. This happens once: the app can be
     * unblocked again on a later launch, and the choice is the user's own by then. Returns whether
     * the saved choice may be used.
     */
    private fun settleAnalyticsChoiceWithoutImport(): Boolean = runCatching {
        val engine = nativeEngine.engine
        val isRnChoiceImported = engine.listMigrationJournal().any {
            it.stage == MIGRATION_STAGE_PREFERENCES &&
                it.status == AndroidUpgradeMigrator.JOURNAL_STATUS_COMPLETED
        }
        if (!isRnChoiceImported && engine.getPreference(KEY_ANALYTICS_CHOICE_SETTLED) == null) {
            engine.analyticsSetConsent(false)
            engine.setPreference(KEY_ANALYTICS_CHOICE_SETTLED, "true", System.currentTimeMillis())
        }
    }.onFailure { err -> Log.w(TAG, "Could not settle the analytics choice", err) }.isSuccess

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
            onFileCommitted = { spec, finalPath ->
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
                    DownloadKind.SURAH_AUDIO -> {
                        val surahId = BayaanDownloadExecutor.parseMetadataInt(spec.metadataJson, "surah")
                        val reciterId = BayaanDownloadExecutor.parseMetadataString(spec.metadataJson, "reciter_id")
                        if (surahId != null && reciterId != null) {
                            analyticsCoordinator.events.downloadCompleted(
                                surahId = surahId,
                                reciterId = reciterId,
                                fileSizeBytes = File(finalPath).length(),
                            )
                        }
                    }
                    else -> Unit
                }
            },
            onSurahDownloadStarted = { surahId, reciterId ->
                analyticsCoordinator.events.downloadStarted(surahId, reciterId)
            },
        )
    }

    val downloadsController: DownloadsController by lazy {
        BayaanDownloadsBridge(
            downloadExecutor = downloadExecutor,
            nativeEngine = nativeEngine,
            // `wifiOnlyDownloads` defaults to true and no screen shows it, so it must not hold back
            // a download the user asked for. RN has no Wi-Fi-only rule either.
            wifiOnlyProvider = { false },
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
            onMushafPageUnreadable = ::repairBundledData,
        )
    }

    /**
     * Unpacks again the bundled files whose contents differ, once per process. A file can be damaged
     * on the device without a change of length, which the check at startup does not see.
     */
    private fun repairBundledData() {
        if (!assetBootstrapManager.state.value.isReady || !nativeEngine.isHydrated.value) return
        if (!bundledDataChecked.compareAndSet(false, true)) return
        applicationScope.launch {
            if (assetBootstrapManager.bootstrap(verifyContents = true).didExtractNewFiles) {
                nativeEngine.reloadAssetsDir(null)
            }
        }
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

    /** Opens the app without the missing React Native data after an upgrade that keeps failing. */
    fun launchContinueWithoutUpgrade() {
        applicationScope.launch {
            try {
                upgradeMigrator.continueWithoutImport()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (err: Throwable) {
                Log.w(TAG, "Opening the app without the RN v2 import encountered an error", err)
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
        widgetFontSize = WidgetFontSize(resources.configuration.fontScale)

        // Arm the fail-closed 8-second cold-boot watchdog & chained crash handler before Phase 1.
        runCatching {
            analyticsCoordinator.coldBootWatchdog.start(ColdBootWatchdog.PHASE_OPEN_FAST)
            analyticsCoordinator.installCrashHandler()
        }

        startShellOrRecordError()
    }

    /**
     * Runs [startShell] again after it failed (e.g. once the user freed storage) and returns
     * whether the shell is usable. A `lazy` whose initializer threw is computed again.
     */
    fun retryStartup(): Boolean {
        if (startupError != null) startShellOrRecordError()
        return startupError == null
    }

    /**
     * An exception that leaves [onCreate] ends the process before any screen can explain it, so
     * it is kept in [startupError] for `MainActivity` to show with a retry.
     */
    private fun startShellOrRecordError() {
        startupError = null
        runCatching { startShell() }.onFailure { err ->
            Log.e(TAG, "Shell startup failed", err)
            startupError = err
        }
    }

    private fun startShell() {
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
        engineEventsJob?.cancel()
        engineEventsJob = applicationScope.launch(start = CoroutineStart.UNDISPATCHED) {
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

        playbackController.listenTracker = analyticsCoordinator.listenTracker
        playbackController.analyticsEvents = analyticsCoordinator.events
        analyticsCoordinator.meaningfulListenObserver = { reminders.recordActivity() }
        listenTrackerJob?.cancel()
        listenTrackerJob = applicationScope.launch {
            playbackController.uiState.collect { analyticsCoordinator.listenTracker.onState(it) }
        }
        surahListeningJob?.cancel()
        surahListeningJob = applicationScope.launch {
            val recorder = SurahListeningRecorder(nowMs = SystemClock::elapsedRealtime) { surah, listenedMs ->
                runCatching {
                    nativeEngine.engine.analyticsRecordSurahListening(
                        surah = surah.toUShort(),
                        listenedMs = listenedMs.toULong(),
                        time = localTimeContextOf(LocalDateTime.now()),
                    )
                }.onFailure { err -> Log.w(TAG, "Could not record the listening time of surah $surah", err) }
            }
            playbackController.uiState.collect(recorder::onState)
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
        applicationScope.launch { downloadExecutor.forgetDownloadsWithoutFile() }
        applicationScope.launch {
            runPhase2Bootstrap(isRetry = false)
            sweepOrphanedDownloads()
        }
        applicationScope.launch {
            runCatching { WidgetUpdater.scheduleClocksIfNeeded(this@BayaanApplication) }
        }
    }

    /** Unpacks the bundled data again after a failed attempt (e.g. a full disk); otherwise a no-op. */
    fun retryAssetBootstrap() {
        if (!assetBootstrapFailed.compareAndSet(true, false)) return
        _mushafDataUnavailable.value = false
        applicationScope.launch { runPhase2Bootstrap(isRetry = true) }
    }

    private suspend fun runPhase2Bootstrap(isRetry: Boolean) {
        val engine = nativeEngine
        val cancelToken = FfiCancellationToken()
        hydrationCancelToken = cancelToken
        analyticsCoordinator.coldBootWatchdog.updatePhase(ColdBootWatchdog.PHASE_ASSET_BOOTSTRAP)
        val startedAt = SystemClock.elapsedRealtime()
        fun logStep(step: String) =
            Log.i(TAG, "Bundled data: $step after ${SystemClock.elapsedRealtime() - startedAt} ms")
        val preferences = repository.observePreferences().value
        val state = assetBootstrapManager.bootstrap(
            firstFiles = bundledFilesOf(preferences.rewayah, preferences.mushafScript),
            onCoreReady = {
                logStep("core files ready")
                // Rust resolved its paths before these files existed. The page comes before the other files.
                runCatching { engine.reloadAssetsDir(cancelToken) }
                    .onFailure { err -> Log.w(TAG, "Loading the core files failed", err) }
                logStep("core files loaded")
            },
        )
        logStep("all files ready")
        applicationScope.launch { FontCopies.prepare(this@BayaanApplication, assetBootstrapManager.paths.fontsDir) }
        analyticsCoordinator.coldBootWatchdog.updatePhase(ColdBootWatchdog.PHASE_RUST_HYDRATE)
        runCatching {
            when {
                // Rust resolved its asset paths before these files existed. A run that ends in ERROR
                // may still have unpacked the core files.
                state.didExtractNewFiles || (state.isReady && isRetry) -> engine.reloadAssetsDir(cancelToken)
                !isRetry -> engine.hydrateBackground(cancelToken)
                else -> Unit
            }
        }.onFailure { err ->
            Log.w(TAG, "Phase 2 Rust background hydration encountered an error", err)
        }
        logStep("all files loaded")
        if (state.phase == BootstrapPhase.ERROR) {
            Log.w(TAG, "Unpacking the bundled data failed: ${state.errorMessage}")
            _mushafDataUnavailable.value =
                runCatching { !engine.assetStatus().mushafLoaded }.getOrDefault(true)
            assetBootstrapFailed.set(true)
        }
        // Last: the first time it takes longest, and only the translations and the tafseer wait for it.
        runCatching { engine.engine.importBundledEditions(cancelToken) }
            .onFailure { err -> Log.w(TAG, "Copying the bundled translations and tafseer failed", err) }
        logStep("bundled editions copied")
    }

    /**
     * Deletes partial downloads nobody will resume. WorkManager may hold work from an earlier
     * process that Rust does not know, so the sweep waits for a launch with none: a queued worker
     * resumes from its `.part` file.
     */
    internal fun sweepOrphanedDownloads() {
        val hasUnfinishedWork = runCatching {
            WorkManager.getInstance(this)
                .getWorkInfosByTag(AssetDownloadWorker.WORK_TAG_ALL)
                .get()
                .any { !it.state.isFinished }
        }.getOrElse { err ->
            Log.w(TAG, "Could not read pending downloads; skipping the orphan sweep", err)
            true
        }
        if (hasUnfinishedWork) return
        runCatching { downloadExecutor.sweepOrphans() }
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

    override fun onConfigurationChanged(newConfig: android.content.res.Configuration) {
        super.onConfigurationChanged(newConfig)
        if (widgetFontSize?.hasChanged(newConfig) == true) WidgetUpdater.updateAll(this)
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) AdhkarAssets.trimMemory()
        if (startupError == null && level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) {
            repository.onMemoryPressure(level)
        }
    }

    @Suppress("DEPRECATION")
    override fun onLowMemory() {
        super.onLowMemory()
        AdhkarAssets.trimMemory()
        if (startupError != null) return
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

        /** The Rust import stage that also imports the analytics choice. */
        const val MIGRATION_STAGE_PREFERENCES = "key_value_and_mmkv"
        const val KEY_ANALYTICS_CHOICE_SETTLED = "migration.analytics_choice_settled"
    }
}
