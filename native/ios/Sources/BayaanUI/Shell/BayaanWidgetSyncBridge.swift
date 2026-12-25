import BayaanCoreModels
import Foundation
import Observation
#if os(iOS) && canImport(UIKit)
import UIKit
#endif

// MARK: - UAF-Proof Darwin & NotificationCenter Observer Box (`D6-01`)

/// Lock-protected weak bridge registry keyed by opaque pointer bit-pattern so Darwin
/// C callbacks NEVER dereference a raw `Unmanaged` pointer to a potentially deallocated
/// `BayaanWidgetSyncBridge`.
private final class WidgetDarwinObserverRegistry: @unchecked Sendable {
    static let shared = WidgetDarwinObserverRegistry()

    private struct WeakBridgeRef {
        weak var bridge: BayaanWidgetSyncBridge?
    }

    private let lock = NSLock()
    private var entries: [UInt: WeakBridgeRef] = [:]

    func register(token: UInt, bridge: BayaanWidgetSyncBridge) {
        lock.lock()
        entries[token] = WeakBridgeRef(bridge: bridge)
        lock.unlock()
    }

    func unregister(token: UInt) {
        lock.lock()
        entries.removeValue(forKey: token)
        lock.unlock()
    }

    func bridge(for token: UInt) -> BayaanWidgetSyncBridge? {
        lock.lock()
        let resolved = entries[token]?.bridge
        lock.unlock()
        return resolved
    }
}

/// Sendable registration token owned by `BayaanWidgetSyncBridge` (`@ObservationIgnored`) that
/// unconditionally removes BOTH `CFNotificationCenterGetDarwinNotifyCenter()` and
/// `NotificationCenter.default` observers in `stopObserving()` AND `deinit`.
private final class WidgetNotificationObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var notificationObserver: NSObjectProtocol?
    private var terminateObserver: NSObjectProtocol?
    private var darwinObserverRegistered: Bool = false

    func startObserving(bridge: BayaanWidgetSyncBridge) {
        lock.lock()
        let needsNotification = (notificationObserver == nil)
        let needsDarwin = !darwinObserverRegistered
        if needsDarwin {
            darwinObserverRegistered = true
        }
        lock.unlock()

        if needsNotification {
            let observer = NotificationCenter.default.addObserver(
                forName: BayaanWidgetAppGroup.commandQueuedNotification,
                object: nil,
                queue: .main
            ) { [weak bridge] _ in
                Task { @MainActor [weak bridge] in
                    await bridge?.drainQueuedCommandsAsync()
                }
            }
            lock.lock()
            if notificationObserver == nil {
                notificationObserver = observer
                lock.unlock()
            } else {
                lock.unlock()
                NotificationCenter.default.removeObserver(observer)
            }
        }

        #if os(iOS)
        lock.lock()
        if terminateObserver == nil {
            // Without a queue, so that it is done before the process ends. UIKit posts on the main thread.
            terminateObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willTerminateNotification,
                object: nil,
                queue: nil
            ) { [weak bridge] _ in
                MainActor.assumeIsolated {
                    bridge?.handleAppWillTerminate()
                }
            }
        }
        lock.unlock()

        if needsDarwin {
            let observerPtr = Unmanaged.passUnretained(self).toOpaque()
            let token = UInt(bitPattern: observerPtr)
            WidgetDarwinObserverRegistry.shared.register(token: token, bridge: bridge)
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterAddObserver(
                center,
                observerPtr,
                { _, observerPtr, _, _, _ in
                    guard let observerPtr else { return }
                    let token = UInt(bitPattern: observerPtr)
                    guard let bridge = WidgetDarwinObserverRegistry.shared.bridge(for: token) else {
                        return
                    }
                    Task { @MainActor in
                        await bridge.drainQueuedCommandsAsync()
                    }
                },
                BayaanWidgetAppGroup.darwinCommandQueuedName as CFString,
                nil,
                .deliverImmediately
            )
        }
        #endif
    }

    func stopObserving() {
        lock.lock()
        let observer = notificationObserver
        notificationObserver = nil
        let terminate = terminateObserver
        terminateObserver = nil
        let hadDarwin = darwinObserverRegistered
        darwinObserverRegistered = false
        lock.unlock()

        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }
        if let terminate {
            NotificationCenter.default.removeObserver(terminate)
        }

        #if os(iOS)
        if hadDarwin {
            let observerPtr = Unmanaged.passUnretained(self).toOpaque()
            let token = UInt(bitPattern: observerPtr)
            WidgetDarwinObserverRegistry.shared.unregister(token: token)
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterRemoveObserver(
                center,
                observerPtr,
                CFNotificationName(BayaanWidgetAppGroup.darwinCommandQueuedName as CFString),
                nil
            )
        }
        #endif
    }

    deinit {
        stopObserving()
    }
}

#if os(iOS) && canImport(UIKit)
/// Ensures `UIApplication.endBackgroundTask(_:)` is called at most once across completion and expiration.
private final class WidgetBackgroundTaskGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var taskId: UIBackgroundTaskIdentifier = .invalid
    private var workTask: Task<Void, Never>?
    private var ended: Bool = false

    func setTaskId(_ id: UIBackgroundTaskIdentifier) {
        lock.lock()
        if ended {
            lock.unlock()
            if id != .invalid {
                Task { @MainActor in
                    UIApplication.shared.endBackgroundTask(id)
                }
            }
            return
        }
        taskId = id
        lock.unlock()
    }

    func bind(workTask: Task<Void, Never>) {
        lock.lock()
        let alreadyEnded = ended
        if !alreadyEnded {
            self.workTask = workTask
        }
        lock.unlock()
        if alreadyEnded {
            workTask.cancel()
        }
    }

    func end(cancelWork: Bool) {
        lock.lock()
        guard !ended else {
            lock.unlock()
            return
        }
        ended = true
        let id = taskId
        taskId = .invalid
        let toCancel = cancelWork ? workTask : nil
        workTask = nil
        lock.unlock()

        toCancel?.cancel()
        if id != .invalid {
            Task { @MainActor in
                UIApplication.shared.endBackgroundTask(id)
            }
        }
    }
}
#endif

// MARK: - WidgetKit & Live Activity Sync Bridge

/// Thin Swift bridge connecting Wave 2 Rust `buildWidgetSnapshot`, `drainPendingWidgetTasbeehDetailed`,
/// `planWidgetCommandDrain`, and `widgetExpandReloadCascades` to Apple's App Group, WidgetKit,
/// ControlCenter (iOS 18+), and Live Activities.
///
/// Zero snapshot/command business logic lives in Swift — every document, staleness threshold,
/// Tasbeeh reconciliation delta, and reload cascade is computed in Rust.
@MainActor
@Observable
public final class BayaanWidgetSyncBridge {
    public let engine: any BayaanEngineProtocol
    public weak var player: BayaanAudioPlayer?
    public weak var collectionStore: UserCollectionStore?
    public var liveActivityDriver: any BayaanLiveActivityDriver

    /// Optional callback invoked when a widget command requests opening a specific route in the app.
    public var onDeepLinkRoute: ((BayaanDeepLinkDestination) -> Void)?
    /// Analytics readiness gate (`syncConfiguredWidgets.ts:168`): `widgets.pendingEvents` stay queued
    /// until consent hydration completes so events are never lost or sent pre-hydration.
    public var isAnalyticsReadyToCapture: (() -> Bool)?
    /// Callback receiving drained widget analytics events (`adhkar_session_completed`, etc.).
    public var onWidgetPendingEvent: ((WidgetPendingEventModel) -> Void)?

    public var adhkarFeatureEnabled: Bool = true
    public var bedtimeFeatureEnabled: Bool = true
    public var configuredPlaySurahControlId: UInt16?

    public private(set) var lastSnapshotGeneratedAtMs: Int64 = 0
    public internal(set) var lastTasbeehReconciliation: TasbeehReconciliationReportModel?
    public internal(set) var lastCommandsExecutedCount: Int = 0
    public internal(set) var lastPendingEventsDrainedCount: Int = 0

    let appGroupSuiteName: String
    let overrideContainerURL: URL?
    let defaults: UserDefaults?

    static let artworkRetryBackoffSeconds: TimeInterval = 600 // 10 minutes (`ARTWORK_RETRY_MS`)
    private nonisolated static let queueLockQueue = DispatchQueue(label: "com.bayaan.widgets.queueLock", qos: .utility)

    /// The documents that the files of this process hold.
    @ObservationIgnored private var writtenDocuments = WrittenDocuments()
    /// What the next build must reload, changed or not. Kept until a build has done it.
    @ObservationIgnored private var pendingReload = ReloadRequest()
    /// One chain for every off-main build, so an older build cannot write its files last.
    @ObservationIgnored private var snapshotBuildChain: Task<WidgetSnapshotModel?, Never>?
    var lastBuiltSnapshot: WidgetSnapshotModel?
    var artworkFailures: [String: Date] = [:]
    var artworkInFlight: Set<String> = []
    var hasDownloadedArtwork = false
    private var debounceTask: Task<Void, Never>?
    private var lifecycleTask: Task<Void, Never>?
    var artworkPrefetchTask: Task<Void, Never>?
    var isDrainingCommands: Bool = false

    struct WrittenDocuments: Sendable {
        var snapshot: WidgetSnapshotDocumentModel?
        var content: WidgetContentDocumentModel?
        var catalog: WidgetCatalogDocumentModel?
    }

    struct ReloadRequest: Sendable {
        var kinds: Set<WidgetKindModel> = []
        var all = false

        var isEmpty: Bool { kinds.isEmpty && !all }
    }

    struct OffMainSnapshotSyncResult: Sendable {
        let snapshot: WidgetSnapshotModel
        let written: WrittenDocuments
        let didWrite: Bool
    }

    var needsAnotherCommandDrain: Bool = false
    @ObservationIgnored var adhkarActivityPlanner = AdhkarActivityPlanner()
    /// One chain for every adhkar activity call, so a start cannot race an update or end.
    @ObservationIgnored var adhkarActivityChain: Task<Void, Never>?
    @ObservationIgnored var adhkarActivityTimer: Task<Void, Never>?
    @ObservationIgnored private let observerBox = WidgetNotificationObserverBox()

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer? = nil,
        collectionStore: UserCollectionStore? = nil,
        appGroupSuiteName: String = BayaanWidgetAppGroup.suiteName,
        overrideContainerURL: URL? = nil,
        liveActivityDriver: (any BayaanLiveActivityDriver)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.appGroupSuiteName = appGroupSuiteName
        self.overrideContainerURL = overrideContainerURL
        self.defaults = UserDefaults(suiteName: appGroupSuiteName)

        let dir = Self.resolveWidgetsDirectory(
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL
        )
        self.liveActivityDriver = liveActivityDriver
            ?? BayaanAppGroupLiveActivityPayloadDriver(directoryURL: dir)
    }

    deinit {
        observerBox.stopObserving()
    }

    /// Also handles commands queued before the observers existed: iOS can launch the app in the
    /// background for a widget or Siri intent, and that intent posts its notification only once.
    public func startObserving() {
        observerBox.startObserving(bridge: self)
        Task { @MainActor [weak self] in
            await self?.drainQueuedCommandsAsync()
        }
    }

    public func stopObserving() {
        debounceTask?.cancel()
        debounceTask = nil
        lifecycleTask?.cancel()
        lifecycleTask = nil
        artworkPrefetchTask?.cancel()
        artworkPrefetchTask = nil
        observerBox.stopObserving()
    }

    // MARK: - App Lifecycle Entrypoints

    /// Full foreground/boot synchronization (runs App Group queue lock I/O, Tasbeeh reconciliation,
    /// snapshot builds, and artwork JPEG caching off `@MainActor` so MainActor never blocks):
    /// 1. Drain pending Tasbeeh taps from WidgetKit AppIntents into Rust `UserDb`.
    /// 2. Drain queued playback/bedtime/adhkar widget commands (60s staleness window in Rust).
    /// 3. Drain pending widget analytics events (gated on analytics consent).
    /// 4. Write updated Rust widget snapshots atomically & reload timelines.
    /// 5. Prefetch reciter artwork requested by widgets off-main.
    public func handleAppBecameActive() {
        // An activity that could not start in the background starts now.
        syncAdhkarLiveActivity()
        lifecycleTask?.cancel()
        lifecycleTask = Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await self.drainPendingTasbeehAsync()
            guard !Task.isCancelled else { return }
            await self.drainQueuedCommandsAsync()
            guard !Task.isCancelled else { return }
            _ = await self.drainPendingEventsAsync()
            guard !Task.isCancelled else { return }
            self.scheduleAsyncSync(changedKinds: nil, delayMilliseconds: 0, reloadAll: true)
        }
    }

    /// Background/resign flush off `@MainActor` wrapped in `UIApplication.beginBackgroundTask`
    /// so Lock Screen / StandBy / Home Screen widgets stay current without risking main-thread
    /// watchdog kills or `0xdead10cc`.
    public func handleAppDidEnterBackground() {
        debounceTask?.cancel()
        debounceTask = nil
        lifecycleTask?.cancel()
        lifecycleTask = nil
        let adhkarActivityWork = enqueueAdhkarActivityWork { bridge in
            await bridge.endPausedAdhkarActivity(session: AdhkarPlaybackCoordinator.shared.session)
        }

        #if os(iOS) && canImport(UIKit)
        let guardRef = WidgetBackgroundTaskGuard()
        let bgTaskId = UIApplication.shared.beginBackgroundTask(
            withName: "com.bayaan.widgets.backgroundSync"
        ) {
            guardRef.end(cancelWork: true)
        }
        guardRef.setTaskId(bgTaskId)

        let work = Task { @MainActor [weak self] in
            defer { guardRef.end(cancelWork: false) }
            await adhkarActivityWork.value
            guard let self else { return }
            _ = await self.enqueueSnapshotBuild().value
        }
        guardRef.bind(workTask: work)
        #else
        Task { @MainActor [weak self] in
            await adhkarActivityWork.value
            guard let self else { return }
            _ = await self.enqueueSnapshotBuild().value
        }
        #endif
    }

    /// The app is ending, such as after a swipe in the app switcher, and its audio ends with it. The widgets
    /// would go on showing Pause and a running progress until the end of the surah, and the first tap on them
    /// would do nothing. Everything here is done when it returns, because nothing runs after it.
    func handleAppWillTerminate() {
        if let player {
            if player.activeChannel == .adhkar {
                execute(command: .setAdhkarPlayback(playing: false))
            } else if player.isActivelyPlaying || player.currentPlaybackStatus == .loading {
                player.dispatch(.pause)
            }
            // Before the snapshot, which takes the positions of the recent cards from the database.
            player.flushListeningProgress(synchronous: true)
        }
        syncSnapshots(reloadAll: true)
    }

    /// Debounced snapshot write triggered by playback, reading progress, collection, or settings changes.
    /// Runs artwork directory scan, Rust SQLite snapshot construction, atomic file writes, and
    /// WidgetKit/ControlCenter XPC reloads off the main thread (`Task.detached(priority: .utility)`),
    /// hopping back to `@MainActor` ONLY to update cached state and sync Live Activities.
    ///
    /// Widgets whose data changed always reload; `changedKinds` reload even if nothing changed.
    public func scheduleSync(
        changedKinds: [WidgetKindModel]? = nil,
        delayMilliseconds: UInt64 = 250
    ) {
        scheduleAsyncSync(
            changedKinds: changedKinds,
            delayMilliseconds: delayMilliseconds,
            reloadAll: false
        )
    }

    private func scheduleAsyncSync(
        changedKinds: [WidgetKindModel]?,
        delayMilliseconds: UInt64,
        reloadAll: Bool
    ) {
        requestReload(changedKinds, all: reloadAll)
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(Int64(delayMilliseconds)))
            }
            guard !Task.isCancelled else { return }
            self?.enqueueSnapshotBuild()
        }
    }

    private func requestReload(_ kinds: [WidgetKindModel]?, all: Bool) {
        pendingReload.kinds.formUnion(kinds ?? [])
        pendingReload.all = pendingReload.all || all
    }

    private func takePendingReload() -> ReloadRequest {
        defer { pendingReload = ReloadRequest() }
        return pendingReload
    }

    @discardableResult
    private func enqueueSnapshotBuild(time: LocalTimeContext? = nil) -> Task<WidgetSnapshotModel?, Never> {
        let previous = snapshotBuildChain
        let task = Task { @MainActor [weak self] () -> WidgetSnapshotModel? in
            _ = await previous?.value
            return await self?.buildSnapshotOffMain(time: time ?? .now())
        }
        snapshotBuildChain = task
        return task
    }

    private func buildSnapshotOffMain(time: LocalTimeContext) async -> WidgetSnapshotModel? {
        let engineRef = self.engine
        let suiteName = self.appGroupSuiteName
        let overrideContainer = self.overrideContainerURL
        let configuredControlId = self.configuredPlaySurahControlId
        let adhkarEnabled = self.adhkarFeatureEnabled
        let bedtimeEnabled = self.bedtimeFeatureEnabled
        let written = self.writtenDocuments
        let reload = takePendingReload()

        let result = await Task.detached(priority: .utility) {
            Self.buildPersistAndReloadOffMain(
                engine: engineRef,
                suiteName: suiteName,
                overrideContainerURL: overrideContainer,
                configuredPlaySurahControlId: configuredControlId,
                adhkarFeatureEnabled: adhkarEnabled,
                bedtimeFeatureEnabled: bedtimeEnabled,
                written: written,
                reload: reload,
                time: time
            )
        }.value
        return finishSnapshotBuild(result, reload: reload)
    }

    private func finishSnapshotBuild(
        _ result: OffMainSnapshotSyncResult?,
        reload: ReloadRequest
    ) -> WidgetSnapshotModel? {
        guard let result else {
            requestReload(Array(reload.kinds), all: reload.all)
            return nil
        }
        lastBuiltSnapshot = result.snapshot
        lastSnapshotGeneratedAtMs = result.snapshot.generatedAtMs
        writtenDocuments = result.written
        syncLiveActivities(from: result.snapshot)
        if result.didWrite {
            prefetchPendingArtwork()
        }
        return result.snapshot
    }

    // MARK: - Rust Snapshot Sync (`buildWidgetSnapshot` + `widgetExpandReloadCascades`)

    /// Async off-main snapshot build, atomic App Group write, and WidgetKit/ControlCenter reload
    /// (recommended for `BGAppRefreshTask` and non-blocking callers).
    @discardableResult
    public func syncSnapshotsAsync(
        changedKinds: [WidgetKindModel]? = nil,
        reloadAll: Bool = false,
        time: LocalTimeContext = .now()
    ) async -> WidgetSnapshotModel? {
        requestReload(changedKinds, all: reloadAll)
        debounceTask?.cancel()
        debounceTask = nil
        return await enqueueSnapshotBuild(time: time).value
    }

    @discardableResult
    public func syncSnapshots(
        changedKinds: [WidgetKindModel]? = nil,
        reloadAll: Bool = false,
        time: LocalTimeContext = .now()
    ) -> WidgetSnapshotModel? {
        requestReload(changedKinds, all: reloadAll)
        debounceTask?.cancel()
        debounceTask = nil
        let reload = takePendingReload()
        let result = Self.buildPersistAndReloadOffMain(
            engine: engine,
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL,
            configuredPlaySurahControlId: configuredPlaySurahControlId,
            adhkarFeatureEnabled: adhkarFeatureEnabled,
            bedtimeFeatureEnabled: bedtimeFeatureEnabled,
            written: writtenDocuments,
            reload: reload,
            time: time
        )
        return finishSnapshotBuild(result, reload: reload)
    }

    // MARK: - POSIX `flock(queue.lock)` & Atomic I/O

    public nonisolated static func resolveWidgetsDirectory(
        suiteName: String = BayaanWidgetAppGroup.suiteName,
        overrideContainerURL: URL? = nil
    ) -> URL? {
        if let overrideContainerURL {
            return overrideContainerURL.appendingPathComponent(
                BayaanWidgetAppGroup.widgetsSubdirectory,
                isDirectory: true
            )
        }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: suiteName)?
            .appendingPathComponent(BayaanWidgetAppGroup.widgetsSubdirectory, isDirectory: true)
    }

    /// Bounded non-blocking `flock(LOCK_EX | LOCK_NB)` helper executed on `queueLockQueue`
    /// so suspended widget extensions can NEVER deadlock `@MainActor` or trigger `0xdead10cc`.
    nonisolated static func withQueueLockAsync<T: Sendable>(
        suiteName: String,
        overrideContainerURL: URL?,
        maxWaitMs: Int = 200,
        _ body: @escaping @Sendable () -> T
    ) async -> T? {
        await withCheckedContinuation { continuation in
            queueLockQueue.async {
                let result = runWithQueueLockOffMainSync(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainerURL,
                    maxWaitMs: maxWaitMs,
                    body
                )
                continuation.resume(returning: result)
            }
        }
    }

    nonisolated static func runWithQueueLockOffMainSync<T>(
        suiteName: String,
        overrideContainerURL: URL?,
        maxWaitMs: Int,
        _ body: () -> T
    ) -> T? {
        guard let dir = resolveWidgetsDirectory(
            suiteName: suiteName,
            overrideContainerURL: overrideContainerURL
        ) else {
            return body()
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lockPath = dir.appendingPathComponent(BayaanWidgetAppGroup.lockFilename).path
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return body() }
        defer { close(fd) }

        let stepMs = 5
        let maxAttempts = max(1, maxWaitMs / stepMs)
        var acquired = false
        for attempt in 0 ..< maxAttempts {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 {
                acquired = true
                break
            }
            let err = errno
            if err != EWOULDBLOCK && err != EAGAIN && err != EINTR {
                break
            }
            if attempt + 1 < maxAttempts {
                usleep(useconds_t(stepMs * 1_000))
            }
        }
        guard acquired else { return nil }
        defer { flock(fd, LOCK_UN) }
        return body()
    }

    func withQueueLock<T>(_ body: () -> T) -> T? {
        Self.runWithQueueLockOffMainSync(
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL,
            maxWaitMs: 20,
            body
        )
    }

    @discardableResult
    private func writeAtomically(_ text: String, to fileURL: URL) -> Bool {
        Self.writeAtomicallyOffMain(text, to: fileURL)
    }

    @discardableResult
    nonisolated static func writeAtomicallyOffMain(_ text: String, to fileURL: URL) -> Bool {
        guard let data = text.data(using: .utf8) else { return false }
        do {
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
