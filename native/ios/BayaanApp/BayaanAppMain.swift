import AVFoundation
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
import BayaanUI
import SwiftUI

#if os(iOS)
import CoreSpotlight
import UIKit
#endif

/// Weak-capturing Rust `EngineObserver` forwarding events asynchronously to `@MainActor`
/// (`FFI_SPEC.md` §1.4: zero Rust locks held on callback; zero ARC retain cycles).
private final class CoordinatorEngineObserver: BayaanCoreModels.EngineObserver, @unchecked Sendable {
    private weak var coordinator: BayaanAppCoordinator?

    init(coordinator: BayaanAppCoordinator) {
        self.coordinator = coordinator
    }

    func onEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
        Task { @MainActor [weak coordinator] in
            coordinator?.handleEngineEvent(event)
        }
    }
}

/// Thread-safe box holding the background hydration cancellation token, task, and active engine
/// reference so `BayaanAppCoordinator.deinit` cancels and detaches cleanly under Swift 6 strict concurrency.
private final class HydrationLifecycleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var token: BayaanFFI.FfiCancellationToken?
    private var task: Task<Void, Never>?
    private var engineForObserverCleanup: UniFfiBayaanEngine?

    func bindEngine(_ engine: UniFfiBayaanEngine?) {
        lock.lock()
        let prev = engineForObserverCleanup
        engineForObserverCleanup = engine
        lock.unlock()
        if let prev, prev !== engine {
            try? prev.clearObserver()
        }
    }

    func start(token: BayaanFFI.FfiCancellationToken, task: Task<Void, Never>) {
        lock.lock()
        let prevToken = self.token
        let prevTask = self.task
        self.token = token
        self.task = task
        lock.unlock()
        prevToken?.cancel()
        prevTask?.cancel()
    }

    func cancelAll() {
        lock.lock()
        let curToken = self.token
        let curTask = self.task
        let curEngine = self.engineForObserverCleanup
        self.token = nil
        self.task = nil
        self.engineForObserverCleanup = nil
        lock.unlock()
        curToken?.cancel()
        curTask?.cancel()
        try? curEngine?.clearObserver()
    }
}

@MainActor
@Observable
final class BayaanAppCoordinator {
    static let shared = BayaanAppCoordinator()

    struct LiveRuntime {
        let rustEngine: UniFfiBayaanEngine
        var engine: any BayaanCoreModels.BayaanEngineProtocol { rustEngine }
        let mushafStudyDataSource: any MushafStudyDataSource
        let settingsStore: AppSettingsStore
        let collectionStore: UserCollectionStore
        let downloadExecutor: BayaanDownloadExecutor
        let audioSessionCoordinator: BayaanAudioSessionCoordinator
        let audioBackend: AVFoundationAudioBackend
        let player: BayaanAudioPlayer
        let networkMonitor: NetworkStatusMonitor
        let bootstrapManager: AssetBootstrapManager
        let hifzController: IosRecitationController
        let shareRenderer: ShareCardRenderer
        let sharePresenter: any ShareCardPresenter
        let widgetSyncBridge: BayaanWidgetSyncBridge
        let carController: BayaanCarSnapshotController
        let analyticsCoordinator: BayaanAnalyticsPolicyCoordinator
        let catalogSyncService: CatalogSyncService
        let bundledAssetsDirPath: String?
    }

    var runtime: LiveRuntime?
    var startupErrorBoundary = AppErrorBoundaryState()
    var upgradeCoordinator = RnUpgradeCoordinator()
    var bootstrapGeneration: Int = 0
    var isHydrated: Bool = false
    var hydrationRevision: Int = 0
    var pendingResolvedDeepLink: BayaanResolvedDeepLink?
    var showOnboardingOnLaunch: Bool = true
    var forceShowWhatsNew: Bool = false

    var isMigratingLegacyData: Bool {
        upgradeCoordinator.state.isMigrating || pendingMigrationEngine != nil
    }

    var errorDisplayEngine: (any BayaanCoreModels.BayaanEngineProtocol)? {
        runtime?.engine ?? pendingMigrationEngine
    }

    var isErrorScreenArabic: Bool {
        if let eng = errorDisplayEngine {
            return eng.currentLanguage() == .ar
        }
        if Locale.preferredLanguages.first?.lowercased().hasPrefix("ar") == true {
            return true
        }
        return Self.resolveColdLaunchPreferredLanguage() == .ar
    }

    var startupFallbackErrorMessage: String {
        let isArabic = isErrorScreenArabic
        let reason = isArabic
            ? "تعذّر تهيئة محرك بيان."
            : "unable to initialize Bayaan engine."
        let fallback = isArabic
            ? "فشل الإعداد: \(reason)"
            : "Setup failed: \(reason)"
        return AppErrorScreen.safeText({
            errorDisplayEngine?.translateWithLocalized(
                key: "common:app.initError",
                params: [TranslationParam(key: "message", value: reason)],
                localizeDigits: true
            ) ?? fallback
        }, key: "common:app.initError", fallback: fallback)
    }

    /// The widgets that show a play or pause button.
    private static let playbackWidgetKinds = WidgetKindModel.allCases.filter {
        $0 == .adhkar || PlaybackCommand.playButtonKinds.contains($0.wireKind)
    }

    @ObservationIgnored private let hydrationLifecycle = HydrationLifecycleBox()
    @ObservationIgnored private var engineObserver: CoordinatorEngineObserver?
    private var pendingMigrationEngine: UniFfiBayaanEngine?
    @ObservationIgnored private var activeMigrationTask: Task<Void, Never>?
    @ObservationIgnored private var hasScheduledInitialActiveSync: Bool = false
    @ObservationIgnored private var deferredPostLaunchTask: Task<Void, Never>?
    @ObservationIgnored private var pendingPreRuntimeURLs: [(url: URL, isInitial: Bool)] = []
    @ObservationIgnored private var pendingPreRuntimeActivities: [(activity: NSUserActivity, isInitial: Bool)] = []

    init() {
        startRuntime(processDebugLaunchArgs: true)
    }

    deinit {
        hydrationLifecycle.cancelAll()
    }

    func retryBootstrap() {
        activeMigrationTask?.cancel()
        activeMigrationTask = nil
        upgradeCoordinator.cancel()
        startupErrorBoundary.consumeRetry {
            bootstrapGeneration &+= 1
            startRuntime(processDebugLaunchArgs: false)
        }
    }

    /// Offered only when the import failed, never when the engine or its database did not open.
    var canContinueWithoutImport: Bool {
        guard pendingMigrationEngine != nil, case .failed = upgradeCoordinator.state else { return false }
        return true
    }

    var leavesImportForLater: Bool {
        pendingMigrationEngine.map { RnUpgradeCoordinator.leavesImportForLater(engine: $0) } ?? true
    }

    func continueWithoutImport() {
        guard canContinueWithoutImport,
              let engine = pendingMigrationEngine,
              upgradeCoordinator.continueWithoutImport(engine: engine)
        else { return }
        activeMigrationTask = nil
        pendingMigrationEngine = nil
        startupErrorBoundary.clearFailure()
        bootstrapGeneration &+= 1
        completeRuntimeSetup(
            resolvedRustEngine: engine,
            bootstrap: AssetBootstrapManager(),
            bundledRoot: Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true),
            processDebugLaunchArgs: false
        )
    }

    private func startRuntime(processDebugLaunchArgs: Bool) {
        activeMigrationTask?.cancel()
        activeMigrationTask = nil
        deferredPostLaunchTask?.cancel()
        deferredPostLaunchTask = nil
        hasScheduledInitialActiveSync = false
        upgradeCoordinator.cancel()
        runtime?.widgetSyncBridge.stopObserving()
        runtime?.networkMonitor.stop()

        let bootstrap = AssetBootstrapManager()

        // 1. Register bundled fonts & index assets from Bundle.main/bayaan_data immediately (0ms).
        let bundledRoot = Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true)
        BayaanAssetResolver.shared.registerAllAssets(additionalRoot: bundledRoot ?? bootstrap.destinationDirectory)

        // 2. Phase 1 Non-Blocking Cold Launch (`FFI_SPEC.md` §1.1, `M8-B2`):
        //    Calls Rust `openFast` (WAL UserDb + embedded en/ar locales only, <15ms) and NEVER calls `fatalError`.
        let resolvedRustEngine: UniFfiBayaanEngine
        do {
            resolvedRustEngine = try Self.bootstrapEngineFast(
                bundledAssetsURL: bundledRoot,
                extractedAssetsURL: bootstrap.destinationDirectory
            )
        } catch {
            self.runtime = nil
            self.pendingMigrationEngine = nil
            self.isHydrated = false
            self.startupErrorBoundary.captureBootstrapFailure(
                message: error.localizedDescription,
                engine: nil,
                // The user's consent has not been read yet, so nothing may be sent.
                telemetry: nil
            )
            return
        }

        self.hydrationLifecycle.bindEngine(resolvedRustEngine)

        // 3. Register weak-capturing observer before M10 migration probe & Phase 2 background hydration
        //    so `MigrationProgress` and `UserDataChanged` events flow cleanly.
        let observer = CoordinatorEngineObserver(coordinator: self)
        self.engineObserver = observer
        try? resolvedRustEngine.setObserver(observer)

        // 4. M10 In-Place RN v2.x Upgrade Gate:
        //    Sub-millisecond fast-path on fresh installs & already-migrated launches; when legacy RN
        //    v2.x data is detected, invokes Rust `migrateIosRnV2` & `verifyIosRnV2Migration` off the
        //    main thread BEFORE hydrating UI stores (zero legacy file deletion, zero `fatalError`).
        let requirement: RnUpgradeRequirement
        do {
            requirement = try upgradeCoordinator.evaluateRequirement(engine: resolvedRustEngine)
        } catch {
            self.runtime = nil
            self.pendingMigrationEngine = resolvedRustEngine
            self.isHydrated = false
            self.startupErrorBoundary.captureBootstrapFailure(
                message: error.localizedDescription,
                engine: resolvedRustEngine,
                // The user's consent has not been read yet, so nothing may be sent.
                telemetry: nil
            )
            return
        }

        switch requirement {
        case .notNeeded:
            self.pendingMigrationEngine = nil
            completeRuntimeSetup(
                resolvedRustEngine: resolvedRustEngine,
                bootstrap: bootstrap,
                bundledRoot: bundledRoot,
                processDebugLaunchArgs: processDebugLaunchArgs
            )

        case let .required(migrationPaths):
            self.runtime = nil
            self.pendingMigrationEngine = resolvedRustEngine
            self.isHydrated = false
            self.upgradeCoordinator.prepareForMigration()
            let generation = self.bootstrapGeneration
            self.activeMigrationTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let outcome = await self.upgradeCoordinator.runMigration(
                    engine: resolvedRustEngine,
                    paths: migrationPaths
                )
                guard !Task.isCancelled, self.bootstrapGeneration == generation else { return }
                self.activeMigrationTask = nil
                switch outcome {
                case .success:
                    self.pendingMigrationEngine = nil
                    self.completeRuntimeSetup(
                        resolvedRustEngine: resolvedRustEngine,
                        bootstrap: bootstrap,
                        bundledRoot: bundledRoot,
                        processDebugLaunchArgs: processDebugLaunchArgs
                    )
                case let .failure(error):
                    self.runtime = nil
                    self.startupErrorBoundary.captureUpgradeFailure(
                        message: error.userMessage(engine: resolvedRustEngine)
                    )
                }
            }
        }
    }

    private func completeRuntimeSetup(
        resolvedRustEngine: UniFfiBayaanEngine,
        bootstrap: AssetBootstrapManager,
        bundledRoot: URL?,
        processDebugLaunchArgs: Bool
    ) {
        self.isHydrated = resolvedRustEngine.isHydrated()
        let mushafStudyDataSource = LiveRustMushafStudyDataSource(rustEngine: resolvedRustEngine)

        // 5. Thin SwiftUI projections backed 100% by Rust UserDb & Download Coordinator.
        let store = AppSettingsStore(engine: resolvedRustEngine)
        let collectionStore = UserCollectionStore(engine: resolvedRustEngine)
        let downloadExecutor = BayaanDownloadExecutor(
            engine: resolvedRustEngine,
            useBackgroundSession: true
        )
        let audioSessionCoordinator = BayaanAudioSessionCoordinator.shared
        let audioBackend = AVFoundationAudioBackend(audioSessionCoordinator: BayaanAudioSessionCoordinator.shared)
        let player = BayaanAudioPlayer(
            engine: resolvedRustEngine,
            backend: audioBackend,
            downloadExecutor: downloadExecutor
        )

        let modelManager = TilawaModelManager(
            engine: resolvedRustEngine,
            downloadExecutor: downloadExecutor,
            bundledAssetsRoot: bundledRoot ?? bootstrap.destinationDirectory
        )
        let hifzBackend = LiveRustHifzEngineBackend()
        let recitationLogBackend = LiveRustRecitationLogBackend(rustEngine: resolvedRustEngine)
        let inferenceBackend = OnnxIosInferenceBackend()
        let hifzController = IosRecitationController(
            modelManager: modelManager,
            audioCapture: HifzAudioCapture(),
            engine: hifzBackend,
            inference: inferenceBackend,
            appEngine: resolvedRustEngine,
            audioSessionCoordinator: audioSessionCoordinator,
            recitationLog: recitationLogBackend
        )
        inferenceBackend.setInUseCheck { [weak hifzController] in
            hifzController.map { Self.isTakeUsingModel($0) } ?? false
        }
        let shareRenderer = ShareCardRenderer(planner: LiveRustShareCardPlanner())
        let sharePresenter: any ShareCardPresenter = SystemTextShareCardPresenter()
        let bundledAssetsDirPath = bundledRoot?.path

        #if os(iOS)
        let liveActivityDriver: any BayaanLiveActivityDriver = LiveActivityManager()
        #else
        let liveActivityDriver: (any BayaanLiveActivityDriver)? = nil
        #endif
        let widgetSyncBridge = BayaanWidgetSyncBridge(
            engine: resolvedRustEngine,
            player: player,
            collectionStore: collectionStore,
            liveActivityDriver: liveActivityDriver
        )
        let carController = BayaanCarSnapshotController(engine: resolvedRustEngine, player: player)
        BayaanCarSnapshotController.shared = carController
        let catalogSyncService = CatalogSyncService(engine: resolvedRustEngine)
        let networkMonitor = NetworkStatusMonitor(
            engine: resolvedRustEngine,
            autoStart: false,
            onReconnectRetry: { [weak widgetSyncBridge, weak carController, weak catalogSyncService, weak player] in
                player?.retryFailedTimestampsIfNeeded()
                widgetSyncBridge?.scheduleSync(delayMilliseconds: 300)
                carController?.scheduleRefresh(delayMilliseconds: 600)
                catalogSyncService?.scheduleReconnectSync()
            }
        )
        downloadExecutor.isConnected = { [weak networkMonitor] in networkMonitor?.isConnected ?? true }
        catalogSyncService.onApiHealthChange = { [weak networkMonitor] isDisrupted, usingCache in
            guard let networkMonitor else { return }
            if !isDisrupted {
                networkMonitor.markApiHealthy()
            } else if networkMonitor.isOnline {
                // Offline has its own message, which the backend one must not replace.
                networkMonitor.markApiDisrupted(usingStaleCache: usingCache)
            }
        }

        // Process-level Rust-governed PostHog + Sentry coordinator (`M8-B2`). It sends `app_opened`
        // at the first `handleLifecycleState(.active)`, so a CarPlay launch does not count.
        let analyticsCoordinator = BayaanAnalyticsPolicyCoordinator(
            settingsStore: store,
            queueDirectory: BayaanAnalyticsPolicyCoordinator.defaultQueueDirectory
        )
        analyticsCoordinator.startCrashReports()
        BayaanAnalytics.coordinator = analyticsCoordinator
        analyticsCoordinator.listenedMsSinceLaunch = { [weak player] in player?.listenedMsSinceLaunch ?? 0 }
        self.startupErrorBoundary = AppErrorBoundaryState(engine: resolvedRustEngine)

        let liveRuntime = LiveRuntime(
            rustEngine: resolvedRustEngine,
            mushafStudyDataSource: mushafStudyDataSource,
            settingsStore: store,
            collectionStore: collectionStore,
            downloadExecutor: downloadExecutor,
            audioSessionCoordinator: audioSessionCoordinator,
            audioBackend: audioBackend,
            player: player,
            networkMonitor: networkMonitor,
            bootstrapManager: bootstrap,
            hifzController: hifzController,
            shareRenderer: shareRenderer,
            sharePresenter: sharePresenter,
            widgetSyncBridge: widgetSyncBridge,
            carController: carController,
            analyticsCoordinator: analyticsCoordinator,
            catalogSyncService: catalogSyncService,
            bundledAssetsDirPath: bundledAssetsDirPath
        )
        self.runtime = liveRuntime
        startReminders(engine: resolvedRustEngine)

        // A widget, Siri or Control Center intent can launch the app in the background with no scene,
        // where `BayaanRootView.onAppear` never runs. The session comes first: a Play command needs a
        // queue, and a snapshot written without it would lose the paused track. `startObserving` also
        // drains commands queued before now, such as during the legacy RN migration.
        AdhkarPlaybackCoordinator.shared.bindGlobalPlayer(player, engine: resolvedRustEngine)
        player.restorePersistedSessionIfNeeded()
        widgetSyncBridge.startObserving()

        #if os(iOS)
        // The car can connect before this, during the legacy RN migration.
        if BayaanCarPlaySceneDelegate.isConnectedToCarPlay {
            carController.setCarConnected(true)
        }

        BayaanAppDelegate.onWidgetBackgroundRefresh = { [weak self] in
            guard let activeRuntime = self?.runtime else { return }
            activeRuntime.widgetSyncBridge.drainPendingTasbeeh()
            _ = activeRuntime.widgetSyncBridge.syncSnapshots(changedKinds: nil, reloadAll: true)
            _ = activeRuntime.carController.refreshSnapshot(forceNotify: false)
        }
        BayaanAppDelegate.onWidgetBackgroundRefreshAsync = { [weak self] in
            guard let activeRuntime = self?.runtime else { return }
            _ = await activeRuntime.widgetSyncBridge.drainPendingTasbeehAsync()
            _ = await activeRuntime.widgetSyncBridge.syncSnapshotsAsync(changedKinds: nil, reloadAll: true)
            _ = await activeRuntime.carController.refreshSnapshotAsync(forceNotify: false)
        }
        #endif

        // 6. Phase 2 Async Background Hydration (never blocks first frame!).
        startBackgroundHydration(for: resolvedRustEngine)

        // 7. Schedule 7-day upload orphan sweep & Rust IR-AND-002 download orphan sweep 3000ms post-boot off MainActor.
        Task.detached(priority: .utility) { [weak collectionStore, weak downloadExecutor] in
            try? await Task.sleep(for: .seconds(3))
            if let collectionStore {
                await MainActor.run {
                    collectionStore.runUploadOrphanCheckIfDue()
                }
            }
            _ = try? await downloadExecutor?.runOrphanSweepAsync(bundledAssetsDir: bundledAssetsDirPath)
        }

        // 8. Pick up any pending iOS ShareExtension handoffs staged while app was closed (M7 B4).
        checkPendingShareExtensionHandoffs()

        // 8b. Replay any cold-launch URLs / Universal Links / Spotlight items that arrived during
        //     legacy RN v2 migration or bootstrap retry while `runtime` was nil (`D5-07` / `D4-01`).
        let queuedURLs = pendingPreRuntimeURLs
        let queuedActivities = pendingPreRuntimeActivities
        pendingPreRuntimeURLs.removeAll()
        pendingPreRuntimeActivities.removeAll()
        for entry in queuedURLs {
            handleIncomingURL(entry.url, isInitial: entry.isInitial)
        }
        for entry in queuedActivities {
            handleUserActivity(entry.activity, isInitial: entry.isInitial)
        }

        #if DEBUG
        if processDebugLaunchArgs {
            applyDebugLaunchArguments(engine: resolvedRustEngine, store: store)
        }
        #endif
    }

    #if DEBUG
    private func applyDebugLaunchArguments(engine resolvedRustEngine: UniFfiBayaanEngine, store: AppSettingsStore) {
        let args = ProcessInfo.processInfo.arguments
        var suppressLaunchOnboarding = false
        if let idx = args.firstIndex(of: "-BayaanOpenURL"),
           idx + 1 < args.count {
            suppressLaunchOnboarding = true
            let resolved = BayaanDeepLinkRouter.parseDetailed(
                args[idx + 1],
                engine: resolvedRustEngine,
                isInitial: true
            )
            if case .unknown = resolved.destination {
                self.pendingResolvedDeepLink = nil
            } else {
                self.pendingResolvedDeepLink = resolved
            }
        } else if let idx = args.firstIndex(of: "-BayaanStartMushafPage"),
           idx + 1 < args.count,
           let page = Int(args[idx + 1]),
           page >= 1, page <= 604 {
            suppressLaunchOnboarding = true
            self.pendingResolvedDeepLink = BayaanResolvedDeepLink(
                destination: .mushaf(page: page, edition: nil),
                reusesSingleMushafInstance: true,
                cancelsColdMushafRestore: true
            )
        } else if let idx = args.firstIndex(of: "-BayaanStartTab"),
                  idx + 1 < args.count {
            suppressLaunchOnboarding = true
            let tabDestination: BayaanDeepLinkDestination?
            switch args[idx + 1].lowercased() {
            case "home": tabDestination = .home
            case "surahs": tabDestination = .surahs
            case "search": tabDestination = .search
            case "collection": tabDestination = .collection
            case "settings": tabDestination = .settings
            case "adhkar": tabDestination = .adhkar(category: nil, dhikrId: nil)
            case "reciters": tabDestination = .reciter(slug: "browse", surah: nil, rewayah: nil)
            case "player": tabDestination = .player
            default: tabDestination = nil
            }
            if let tabDestination {
                self.pendingResolvedDeepLink = BayaanResolvedDeepLink(
                    destination: tabDestination,
                    cancelsColdMushafRestore: true
                )
            }
        }
        if let idx = args.firstIndex(of: "-BayaanTheme"),
           idx + 1 < args.count {
            let rawTheme = args[idx + 1]
            if rawTheme.lowercased() == "system" {
                let osIsDark = BayaanAppearanceController.shared.currentSystemIsDark()
                store.appearanceMode = .system
                store.readingTheme = osIsDark ? .navy : .cream
            } else if let theme = BayaanReadingTheme(rawValue: rawTheme) {
                store.appearanceMode = theme.isDark ? .dark : .light
                store.readingTheme = theme
            }
        }
        if let idx = args.firstIndex(of: "-BayaanLanguage"),
           idx + 1 < args.count {
            let langArg = args[idx + 1].lowercased()
            if langArg == "ar" || langArg == "en" || langArg == "system" {
                store.applyLanguagePreference(langArg)
            }
        }
        if args.contains("-BayaanShowWhatsNew") {
            self.forceShowWhatsNew = true
            self.showOnboardingOnLaunch = false
        } else if args.contains("-BayaanSkipWhatsNew") || suppressLaunchOnboarding {
            self.showOnboardingOnLaunch = false
        }
    }
    #endif

    private func startBackgroundHydration(for rustEngine: UniFfiBayaanEngine) {
        guard !rustEngine.isHydrated() else {
            isHydrated = true
            _ = try? rustEngine.applyReciterMerges()
            runtime?.catalogSyncService.scheduleLaunchSync()
            runtime?.carController.scheduleVocabularyDonation()
            return
        }
        let token = UniFfiBayaanEngine.makeCancellationToken()
        let analytics = runtime?.analyticsCoordinator
        let task = Task.detached(priority: .userInitiated) {
            do {
                _ = try rustEngine.hydrateBackground(cancel: token)
            } catch {
                guard !token.isCancelled() else { return }
                let description = error.localizedDescription
                _ = await analytics?.captureErrorBoundaryFailure(description, context: ["source": "hydration"])
            }
        }
        hydrationLifecycle.start(token: token, task: task)
    }

    func handleEngineEvent(_ event: BayaanCoreModels.EngineEvent) {
        if case let .migrationProgress(stage, completedStages, totalStages) = event {
            upgradeCoordinator.handleMigrationProgress(
                stage: stage,
                completedStages: completedStages,
                totalStages: totalStages
            )
            return
        }
        guard let runtime else { return }
        switch event {
        case .assetsHydrated:
            isHydrated = true
            // Run idempotent legacy reciter slug/id merge once upon catalog hydration (M5 m2).
            _ = try? runtime.rustEngine.applyReciterMerges()
            hydrationRevision &+= 1
            runtime.settingsStore.refreshFromEngine()
            runtime.collectionStore.refreshFromEngine()
            runtime.analyticsCoordinator.syncConsentToSDK()
            runtime.widgetSyncBridge.scheduleSync(delayMilliseconds: 450)
            runtime.carController.scheduleRefresh(delayMilliseconds: 600)
            runtime.carController.scheduleVocabularyDonation()
            runtime.catalogSyncService.scheduleLaunchSync()

        case let .audioTransition(transition):
            // Ignore stale async observer echoes if a newer channel/session transition already
            // superseded this event synchronously inside Rust's unified audio state machine.
            if let current = try? runtime.rustEngine.audioUnifiedSnapshot(),
               current.micActive == transition.micActive,
               current.activeChannel == transition.activeChannel,
               current.sessionMode == transition.sessionMode {
                runtime.audioSessionCoordinator.applyEffects(from: transition)
            }
            runtime.widgetSyncBridge.scheduleSync(changedKinds: Self.playbackWidgetKinds)
            runtime.carController.notifyPlaybackChanged()

        case let .userDataChanged(domains):
            let domainSet = Set(domains)
            if domainSet.contains(.settings) || domainSet.contains(.analytics) {
                runtime.settingsStore.refreshIfNeeded(domains: domainSet)
                AdhkarLayoutSettingsStore.shared.refreshQuranStyle(engine: runtime.rustEngine)
                runtime.analyticsCoordinator.syncConsentToSDK()
            }
            let collectionDomains: Set<UserDataDomain> = [
                .bookmarks, .highlights, .notes, .playlists,
                .lovedTracks, .favoriteReciters, .recentlyPlayed,
                .adhkar, .uploads, .downloads, .searchHistory,
            ]
            if !collectionDomains.isDisjoint(with: domainSet) {
                runtime.collectionStore.refreshFromEngine(domains: domainSet)
            }
            if domainSet.contains(.lovedTracks) {
                runtime.player.refreshLovedTracksFromEngine()
                // Redraws the heart on the CarPlay Now Playing screen.
                runtime.carController.notifyPlaybackChanged()
            }
            if domainSet.contains(.recitationLog) {
                runtime.hifzController.refreshRecitationHistory()
            }
            if domainSet.contains(.favoriteReciters) || domainSet.contains(.playlists) {
                runtime.carController.scheduleVocabularyDonation()
            }
            runtime.widgetSyncBridge.scheduleSync(delayMilliseconds: 300)
            // Playback saves its position every few seconds.
            if domainSet == [.recentlyPlayed] {
                runtime.carController.recentlyPlayedDidChange()
            } else {
                runtime.carController.scheduleRefresh(delayMilliseconds: 2_000)
            }

        case .catalogUpdated:
            hydrationRevision &+= 1
            runtime.widgetSyncBridge.scheduleSync(delayMilliseconds: 500)
            runtime.carController.scheduleRefresh(delayMilliseconds: 2_000)
            runtime.carController.scheduleVocabularyDonation()

        // The download executor stores the status that each of its progress calls returns.
        case .downloadProgress, .migrationProgress, .memoryPressureHandled:
            break
        }
    }

    func runStartupBootstrap() async {
        guard let runtime else { return }
        // On iOS, `Bundle.main/bayaan_data` is already uncompressed on disk and opened via
        // `openFast` + `hydrateBackground` — no need to copy 135 MB to App Support.
        if let bundled = Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true),
           FileManager.default.fileExists(atPath: bundled.appendingPathComponent("databases", isDirectory: true).path) {
            return
        }
        let engineRef = runtime.rustEngine
        let cancelToken = UniFfiBayaanEngine.makeCancellationToken()
        await runtime.bootstrapManager.bootstrap { dirPath in
            BayaanAssetResolver.shared.registerAllAssets(additionalRoot: URL(fileURLWithPath: dirPath))
            _ = try engineRef.reloadAssetsDir(dirPath, cancel: cancelToken)
        }
        if case let .failed(reason) = runtime.bootstrapManager.state {
            startupErrorBoundary.captureBootstrapFailure(
                message: reason,
                engine: runtime.rustEngine,
                telemetry: runtime.analyticsCoordinator
            )
        }
    }

    func checkPendingShareExtensionHandoffs() {
        guard let runtime, runtime.collectionStore.hasPendingShareExtensionHandoff() else { return }
        if pendingResolvedDeepLink == nil {
            pendingResolvedDeepLink = BayaanResolvedDeepLink(
                destination: .shareExtensionHandoff(rawUrl: "bayaan://dataUrl=\(UserCollectionStore.shareExtensionDefaultsKey)"),
                cancelsColdMushafRestore: true
            )
        }
    }

    func handleIncomingURL(_ url: URL, isInitial: Bool = false) {
        guard let runtime else {
            pendingPreRuntimeURLs.append((url: url, isInitial: isInitial))
            return
        }
        let resolved = BayaanDeepLinkRouter.parseDetailed(
            url.absoluteString,
            engine: runtime.rustEngine,
            isInitial: isInitial
        )
        guard case .unknown = resolved.destination else {
            pendingResolvedDeepLink = resolved
            return
        }
    }

    func handleUserActivity(_ activity: NSUserActivity, isInitial: Bool = false) {
        if activity.activityType == NSUserActivityTypeBrowsingWeb,
           let url = activity.webpageURL
        {
            handleIncomingURL(url, isInitial: isInitial)
            return
        }
        guard let runtime else {
            pendingPreRuntimeActivities.append((activity: activity, isInitial: isInitial))
            return
        }
        #if os(iOS)
        if activity.activityType == CSSearchableItemActionType,
           let identifier = activity.userInfo?[CSSearchableItemActivityIdentifier] as? String
        {
            let resolved = BayaanDeepLinkRouter.parseDetailed(
                identifier,
                engine: runtime.rustEngine,
                isInitial: isInitial
            )
            if case .unknown = resolved.destination {
                return
            }
            pendingResolvedDeepLink = resolved
            return
        }
        #endif
        if let rawUrl = activity.userInfo?["url"] as? String {
            let resolved = BayaanDeepLinkRouter.parseDetailed(
                rawUrl,
                engine: runtime.rustEngine,
                isInitial: isInitial
            )
            if case .unknown = resolved.destination {
                return
            }
            pendingResolvedDeepLink = resolved
        }
    }

    func handleDidBecomeActive() {
        guard let runtime else { return }
        runtime.analyticsCoordinator.handleLifecycleState(.active)
        // The permission or the time zone may have changed while away.
        BayaanReminders.current?.sync()

        // On cold launch, coalesce duplicate `.task` + `.onChange(of: scenePhase)` active hooks
        // and defer non-Frame-1 XPC/HAL work (CoreAudio HAL prewarm, WidgetKit timeline reloads,
        // Tilawa history refresh, CarPlay snapshot) until after Frame 1 commits cleanly.
        if !hasScheduledInitialActiveSync {
            hasScheduledInitialActiveSync = true
            deferredPostLaunchTask?.cancel()
            deferredPostLaunchTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled, let self, let activeRuntime = self.runtime else { return }
                // Do NOT eagerly activate `AVAudioSession(.playback)` on cold launch (`D2-11` / `MINOR-5`);
                // audio session activates on-demand when playback or mic capture actually begins.
                activeRuntime.hifzController.refreshRecitationHistory()
                activeRuntime.widgetSyncBridge.handleAppBecameActive()
                activeRuntime.carController.scheduleRefresh(delayMilliseconds: 500)
                activeRuntime.catalogSyncService.scheduleForegroundSync()
            }
            return
        }

        // Subsequent warm foreground resumes sync immediately.
        runtime.widgetSyncBridge.handleAppBecameActive()
        runtime.carController.scheduleRefresh(delayMilliseconds: 500)
        runtime.catalogSyncService.scheduleForegroundSync()
    }

    func handleMemoryPressure() {
        guard let runtime else { return }
        _ = runtime.rustEngine.onMemoryPressureReport()
        runtime.hifzController.handleMemoryPressure()
        BayaanAssetResolver.shared.clearMemoryCaches()
        MushafFontLoader.shared.clearCache()
        QCFV4FontCache.shared.clearMemoryCache()
        QCFPreparedLayoutCache.shared.clear()
        #if os(iOS)
        BayaanCarArtworkCache.shared.clearMemoryCaches()
        #endif
    }

    func handleDidEnterBackground() {
        guard let runtime else { return }
        runtime.analyticsCoordinator.handleLifecycleState(.background)
        runtime.widgetSyncBridge.handleAppDidEnterBackground()
        #if os(iOS)
        BayaanAppDelegate.scheduleWidgetBackgroundRefresh()
        #endif
        runtime.hifzController.handleAppDidEnterBackground()
        syncRemindersLeavingTheApp()
        handleMemoryPressure()
    }

    /// From the loading of the model until a stopped take has decoded its last audio.
    private static func isTakeUsingModel(_ controller: IosRecitationController) -> Bool {
        if controller.activeMode != .none || controller.uiState.phase.isTakeActive { return true }
        let identify = controller.identifyState.status
        let practice = controller.practiceState.status
        return identify == .loading || identify == .listening || identify == .paused
            || practice == .loading || practice == .listening || practice == .paused
    }

    func configureAudioSession() {
        runtime?.audioSessionCoordinator.apply(mode: .playback)
    }

    func makeScreenSlots(for runtime: LiveRuntime) -> BayaanScreenSlots {
        let controller = runtime.hifzController
        let currentEngine = runtime.rustEngine
        return BayaanScreenSlots(
            hifzView: {
                AnyView(HifzRecitationView(controller: controller, engine: currentEngine))
            }
        )
    }

    private static func resolveColdLaunchPreferredLanguage() -> BayaanCoreModels.LanguageCode {
        for tag in Locale.preferredLanguages {
            let normalized = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if normalized == "ar" || normalized.hasPrefix("ar-") || normalized.hasPrefix("ar_") {
                return .ar
            }
            if normalized == "en" || normalized.hasPrefix("en-") || normalized.hasPrefix("en_") {
                return .en
            }
        }
        return .en
    }

    private static func bootstrapEngineFast(
        bundledAssetsURL: URL?,
        extractedAssetsURL: URL
    ) throws -> UniFfiBayaanEngine {
        let fm = FileManager.default
        let appSupport = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        let bayaanDir = appSupport.appendingPathComponent("Bayaan", isDirectory: true)
        try? fm.createDirectory(at: bayaanDir, withIntermediateDirectories: true)
        let userDbPath = bayaanDir.appendingPathComponent("user.db").path

        let memoryTier: UniFfiBayaanEngine.MemoryTier =
            ProcessInfo.processInfo.physicalMemory < 3_000_000_000 ? .lowRam2Gb : .standard4Gb

        let preferredLang = resolveColdLaunchPreferredLanguage()

        // Phase 1 Non-Blocking Cold Launch: openFast opens ONLY UserDb + embedded en/ar locales.
        // It fails only when user.db cannot be opened. That error must reach the caller: an in-memory
        // engine would show an empty library, lose what the user adds, and make every uploaded
        // recitation look like an orphan to the launch sweep.
        let assetsPath = [bundledAssetsURL?.path, extractedAssetsURL.path]
            .compactMap { $0 }
            .first { fm.fileExists(atPath: $0) }
        if let assetsPath {
            return try UniFfiBayaanEngine.openFast(
                assetsPath,
                userDbPath: userDbPath,
                initialLanguage: preferredLang,
                memoryTier: memoryTier
            )
        }
        return try UniFfiBayaanEngine(
            userDbPath: userDbPath,
            initialLanguage: preferredLang,
            memoryTier: memoryTier
        )
    }
}

/// App process entry point running pre-`UIApplicationMain` legacy RN scene migration (`ADR-008`)
/// before handing off to SwiftUI's `BayaanApp.main()`.
@main
@MainActor
enum BayaanAppEntry {
    static func main() {
        #if os(iOS)
        LegacyReactNativeSceneMigration.purgeStalePhoneSceneSessionsIfNeeded()
        TempTapWatch.start()
        #endif
        BayaanApp.main()
    }
}

struct BayaanApp: App {
    #if os(iOS)
    @UIApplicationDelegateAdaptor(BayaanAppDelegate.self) private var appDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase
    @State private var coordinator = BayaanAppCoordinator.shared

    var body: some Scene {
        WindowGroup {
            BayaanWindowView(coordinator: coordinator)
        }
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .background {
                coordinator.handleDidEnterBackground()
            } else if newPhase == .active {
                coordinator.handleDidBecomeActive()
            }
        }
    }
}

/// The app has one window, as in React Native.
private struct BayaanWindowView: View {
    @Bindable var coordinator: BayaanAppCoordinator
    @Environment(\.scenePhase) private var scenePhase
    #if os(iOS)
    /// Set only in a second window, which `ExtraWindowSceneDelegate` is closing.
    @Environment(ExtraWindowSceneDelegate.self) private var extraWindow: ExtraWindowSceneDelegate?
    #endif

    var body: some View {
        #if os(iOS)
        // A root view there could take a link from the window that stays.
        if extraWindow != nil {
            Color.clear
        } else {
            content
        }
        #else
        content
        #endif
    }

    private var content: some View {
        Group {
            if let errorMessage = coordinator.startupErrorBoundary.activeErrorMessage {
                AppErrorScreen(
                    message: errorMessage,
                    engine: coordinator.errorDisplayEngine,
                    onRetry: coordinator.startupErrorBoundary.canRetry ? {
                        coordinator.retryBootstrap()
                    } : nil,
                    onContinue: coordinator.canContinueWithoutImport ? {
                        coordinator.continueWithoutImport()
                    } : nil,
                    canImportLater: coordinator.leavesImportForLater
                )
                .environment(\.layoutDirection, coordinator.isErrorScreenArabic ? .rightToLeft : .leftToRight)
            } else if let runtime = coordinator.runtime {
                BayaanRootView(
                    engine: runtime.engine,
                    audioBackend: runtime.audioBackend,
                    player: runtime.player,
                    networkMonitor: runtime.networkMonitor,
                    slots: coordinator.makeScreenSlots(for: runtime),
                    settingsStore: runtime.settingsStore,
                    collectionStore: runtime.collectionStore,
                    downloadExecutor: runtime.downloadExecutor,
                    studyService: runtime.mushafStudyDataSource,
                    hifzController: runtime.hifzController,
                    widgetSyncBridge: runtime.widgetSyncBridge,
                    carController: runtime.carController,
                    analyticsCoordinator: runtime.analyticsCoordinator,
                    hifzTabEnabled: runtime.engine.shellHifzTabEnabled(),
                    showOnboarding: coordinator.showOnboardingOnLaunch,
                    forceShowWhatsNew: coordinator.forceShowWhatsNew,
                    hydrationRevision: coordinator.hydrationRevision,
                    pendingResolvedDeepLink: $coordinator.pendingResolvedDeepLink,
                    onRetryFatalError: {
                        coordinator.retryBootstrap()
                    }
                )
                .environment(coordinator.upgradeCoordinator)
                .id(coordinator.bootstrapGeneration)
                .task(id: coordinator.bootstrapGeneration) {
                    if scenePhase == .active {
                        coordinator.handleDidBecomeActive()
                        coordinator.checkPendingShareExtensionHandoffs()
                    }
                    await coordinator.runStartupBootstrap()
                }
                #if os(iOS)
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
                    coordinator.handleMemoryPressure()
                }
                #endif
            } else if case let .migrating(_, completedStages, totalStages) = coordinator.upgradeCoordinator.state {
                RnUpgradeProgressView(
                    progressFraction: coordinator.upgradeCoordinator.state.progressFraction,
                    completedStages: completedStages,
                    totalStages: totalStages
                )
            } else if coordinator.isMigratingLegacyData {
                RnUpgradeProgressView(
                    progressFraction: coordinator.upgradeCoordinator.state.progressFraction,
                    completedStages: 0,
                    totalStages: 10
                )
            } else {
                AppErrorScreen(
                    message: coordinator.startupFallbackErrorMessage,
                    engine: coordinator.errorDisplayEngine,
                    onRetry: coordinator.startupErrorBoundary.canRetry ? {
                        coordinator.retryBootstrap()
                    } : nil,
                    onContinue: coordinator.canContinueWithoutImport ? {
                        coordinator.continueWithoutImport()
                    } : nil,
                    canImportLater: coordinator.leavesImportForLater
                )
                .environment(\.layoutDirection, coordinator.isErrorScreenArabic ? .rightToLeft : .leftToRight)
            }
        }
        .onOpenURL { url in
            let isInitial = BayaanLaunchLinkTracker.consumeColdLaunchLink()
            coordinator.handleIncomingURL(url, isInitial: isInitial)
        }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
            let isInitial = BayaanLaunchLinkTracker.consumeColdLaunchLink()
            coordinator.handleUserActivity(activity, isInitial: isInitial)
        }
        #if os(iOS)
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            let isInitial = BayaanLaunchLinkTracker.consumeColdLaunchLink()
            coordinator.handleUserActivity(activity, isInitial: isInitial)
        }
        #endif
        .onChange(of: scenePhase) { _, newPhase in
            if newPhase == .active {
                coordinator.checkPendingShareExtensionHandoffs()
            }
        }
    }
}
