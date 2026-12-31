import BayaanCoreModels
import Foundation
import Observation

/// Thin `URLSession` HTTP/download transport executor driven 100% by Rust's
/// `crates/bayaan-content/src/downloads.rs` coordinator (`ADR-009`, `FFI_SPEC.md` §3.7).
///
/// Architectural boundary:
/// - **Rust owns:** API/CDN URL builders, R2 `?v=2` cache-busting tables, local paths
///   (`Documents/qcf-fonts/p{page}-v4.ttf`, `Documents/{padded3}_{reciterId}[_{rewayatId}].mp3`,
///   Tilawa `'v1'` models, translations, tafaseer), queue state machine, exponential retry/backoff,
///   orphan sweep planning, and pure-Rust SHA-256 + byte-size verification.
/// - **Swift owns strictly:** `URLSession` byte transport, OS background transfer wakeup,
///   `.part` staging I/O off the main thread, and executing Rust's `DownloadCommitActionModel` /
///   `DownloadRetryDecisionModel`.
@MainActor
@Observable
public final class BayaanDownloadExecutor {
    public enum ExecutorError: Error, LocalizedError, Equatable {
        case invalidRemoteURL(String)
        case httpStatus(Int)
        case offline
        case rewayahNotFound(String)

        public var errorDescription: String? {
            switch self {
            case let .invalidRemoteURL(raw): return "Invalid remote URL: \(raw)"
            case let .httpStatus(code): return "HTTP request failed with status \(code)"
            case .offline: return "No internet connection"
            case let .rewayahNotFound(id): return "Rewayah not found: \(id)"
            }
        }
    }

    public nonisolated static let backgroundSessionIdentifier = "com.bayaan.app.downloads"
    private nonisolated static let backgroundCompletionRegistry = BackgroundSessionCompletionRegistry()

    /// Registers the system completion handler received in
    /// `UIApplicationDelegate.application(_:handleEventsForBackgroundURLSession:completionHandler:)`.
    public nonisolated static func registerBackgroundCompletionHandler(
        _ completionHandler: @escaping @Sendable () -> Void,
        forIdentifier identifier: String = BayaanDownloadExecutor.backgroundSessionIdentifier
    ) {
        backgroundCompletionRegistry.register(completionHandler, forIdentifier: identifier)
    }

    nonisolated static func invokeBackgroundCompletionHandlers(forIdentifier identifier: String) {
        let callbacks = backgroundCompletionRegistry.drain(forIdentifier: identifier)
        guard !callbacks.isEmpty else { return }
        DispatchQueue.main.async {
            for callback in callbacks {
                callback()
            }
        }
    }

    /// Exact matcher for surah audio download tasks honoring both `reciterId` AND `rewayatId`
    /// (`{padded3}_{reciterId}_{rewayatId}.mp3` / `surah:{reciterId}:{rewayatId}:{padded3}`),
    /// eliminating collisions across multi-rewayat reciters or prefix-overlapping reciter IDs.
    public nonisolated static func matchesSurahTask(
        _ task: DownloadStatusModel,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16? = nil
    ) -> Bool {
        guard task.kind == .surahAudio else { return false }
        let normalizedRewayat = rewayatId?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasRewayat = normalizedRewayat.map { !$0.isEmpty } ?? false

        if let surah {
            let padded = String(format: "%03d", Int(surah))
            let expectedTaskId = hasRewayat
                ? "surah:\(reciterId):\(normalizedRewayat!):\(padded)"
                : "surah:\(reciterId):\(padded)"
            if task.taskId == expectedTaskId {
                return true
            }
        } else {
            let expectedPrefix = hasRewayat
                ? "surah:\(reciterId):\(normalizedRewayat!):"
                : "surah:\(reciterId):"
            if task.taskId.hasPrefix(expectedPrefix) {
                let tail = String(task.taskId.dropFirst(expectedPrefix.count))
                if tail.count == 3, UInt16(tail) != nil {
                    return true
                }
            }
        }

        let filename = URL(fileURLWithPath: task.finalPath).lastPathComponent
        guard filename.lowercased().hasSuffix(".mp3") else { return false }
        let stem = String(filename.dropLast(4))
        guard let underscoreIdx = stem.firstIndex(of: "_") else { return false }
        let surahPrefix = String(stem[..<underscoreIdx])
        guard surahPrefix.count == 3, let parsedSurah = UInt16(surahPrefix) else { return false }
        if let surah, parsedSurah != surah {
            return false
        }
        let rest = String(stem[stem.index(after: underscoreIdx)...])
        if hasRewayat, let rw = normalizedRewayat {
            return rest == "\(reciterId)_\(rw)"
        }
        return rest == reciterId
    }

    /// Extracts the surah number (`1...114`) from a surah audio download task if well-formed.
    public nonisolated static func surahNumber(fromSurahTask task: DownloadStatusModel) -> UInt16? {
        guard task.kind == .surahAudio else { return nil }
        let filename = URL(fileURLWithPath: task.finalPath).lastPathComponent
        if filename.lowercased().hasSuffix(".mp3"),
           let underscoreIdx = filename.firstIndex(of: "_")
        {
            let prefix = String(filename[..<underscoreIdx])
            if prefix.count == 3, let num = UInt16(prefix), (1...114).contains(num) {
                return num
            }
        }
        if let lastColon = task.taskId.lastIndex(of: ":") {
            let tail = String(task.taskId[task.taskId.index(after: lastColon)...])
            if let num = UInt16(tail), (1...114).contains(num) {
                return num
            }
        }
        return nil
    }

    /// Returns `true` when `(domain, code)` indicates a background `URLSession` daemon/XPC rejection
    /// or disconnect (`nsurlsessiond` XPC drop on Simulator/unsigned builds, disconnected/shared-container
    /// background session errors) that should immediately fail over to the foreground `URLSession`.
    public nonisolated static func isBackgroundSessionTransportFailure(domain: String, code: Int) -> Bool {
        if domain == NSCocoaErrorDomain {
            return code == 4097 || code == 4099 || code == 4101
        }
        if domain == NSURLErrorDomain {
            return code == NSURLErrorUnknown
                || code == NSURLErrorBackgroundSessionWasDisconnected
                || code == NSURLErrorBackgroundSessionInUseByAnotherProcess
                || code == NSURLErrorBackgroundSessionRequiresSharedContainer
        }
        return false
    }

    nonisolated static func isBackgroundSessionTransportError(_ error: NSError) -> Bool {
        if isBackgroundSessionTransportFailure(domain: error.domain, code: error.code) {
            return true
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
           isBackgroundSessionTransportError(underlying)
        {
            return true
        }
        if let multiple = error.userInfo[NSMultipleUnderlyingErrorsKey] as? [NSError],
           multiple.contains(where: { isBackgroundSessionTransportError($0) })
        {
            return true
        }
        return false
    }

    public let engine: any BayaanEngineProtocol
    public let documentsDirectory: URL
    public let cachesDirectory: URL
    public let maxConcurrentTransfers: Int
    public let usesBackgroundSession: Bool

    /// Becomes `true` if the OS background `URLSession` daemon (`nsurlsessiond`) rejects or drops
    /// XPC connectivity, automatically routing all subsequent transfers to `foregroundSession`.
    public internal(set) var backgroundSessionUnavailable: Bool = false

    /// Live snapshot of all Rust-coordinated download tasks keyed by `taskId`.
    public internal(set) var tasks: [String: DownloadStatusModel] = [:]

    /// Current number of active in-flight `URLSessionDownloadTask` transfers (surah audio is bounded by
    /// `maxConcurrentTransfers`, page fonts and the other assets by their own small limit each).
    public var activeTransferCount: Int { activeURLTasks.count }
    /// Current number of queued transfers waiting for a concurrency slot.
    public var pendingTransferCount: Int { pendingTransferQueue.count }

    /// Optional callback invoked on `@MainActor` after Rust verifies and commits a file.
    public var onFileCommitted: (@MainActor (_ spec: DownloadSpecModel, _ finalURL: URL) -> Void)?

    /// Called when a surah download starts, on its own or as part of a batch.
    @ObservationIgnored public var onSurahDownloadStarted: (@MainActor (_ spec: DownloadSpecModel) -> Void)?

    /// Whether a surah download may start. Offline, `URLSession` would wait at 0% without an error.
    @ObservationIgnored public var isConnected: @MainActor () -> Bool = { true }

    /// Cache of `localSurahAudioURLIfDownloaded`.
    @ObservationIgnored var downloadRecordsBySurah: [UInt16: [DownloadedSurahModel]]?

    var specsByTaskId: [String: DownloadSpecModel] = [:]
    var activeURLTasks: [String: (task: URLSessionDownloadTask, lane: DownloadSessionLane)] = [:]
    var pendingTransferQueue: [String] = []
    /// Surahs enqueued by a "Download all" action; a surah the user picks goes ahead of them.
    var batchTaskIds: Set<String> = []
    var pausingTaskIds: Set<String> = []
    private var pendingResumeAfterPause: Set<String> = []
    var resumeDataByTaskId: [String: (data: Data, lane: DownloadSessionLane)] = [:]
    var taskIdBySessionTaskId: [SessionTaskKey: String] = [:]
    /// Every session task this process started or re-attached. Any other background task comes from
    /// an earlier run of the app.
    var knownSessionTasks: Set<SessionTaskKey> = []
    var isReattachingBackgroundTasks: Bool = false
    let lifecycle = DownloadLifecycleBox()
    private let dataSession: URLSession

    public init(
        engine: any BayaanEngineProtocol,
        documentsDirectory: URL? = nil,
        cachesDirectory: URL? = nil,
        useBackgroundSession: Bool = false,
        dataSession: URLSession = .shared,
        maxConcurrentTransfers: Int = 3,
        backgroundSessionIdentifier: String = BayaanDownloadExecutor.backgroundSessionIdentifier
    ) {
        self.engine = engine
        let fm = FileManager.default
        self.documentsDirectory = documentsDirectory
            ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        self.cachesDirectory = cachesDirectory
            ?? fm.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fm.temporaryDirectory
        self.dataSession = dataSession
        self.maxConcurrentTransfers = max(1, maxConcurrentTransfers)
        self.usesBackgroundSession = useBackgroundSession

        let config: URLSessionConfiguration
        if useBackgroundSession {
            let bgConfig = URLSessionConfiguration.background(withIdentifier: backgroundSessionIdentifier)
            bgConfig.sessionSendsLaunchEvents = true
            bgConfig.isDiscretionary = false
            config = bgConfig
        } else {
            config = URLSessionConfiguration.default
        }
        config.waitsForConnectivity = true
        config.httpMaximumConnectionsPerHost = max(self.maxConcurrentTransfers, 4)

        let delegateQueue = OperationQueue()
        delegateQueue.name = "com.bayaan.app.downloads.delegate"
        delegateQueue.maxConcurrentOperationCount = 1
        delegateQueue.qualityOfService = .utility

        let proxy = DownloadSessionDelegateProxy()
        let session = URLSession(configuration: config, delegate: proxy, delegateQueue: delegateQueue)
        self.lifecycle.configure(
            primarySession: session,
            usesBackgroundSession: useBackgroundSession,
            delegateProxy: proxy,
            delegateQueue: delegateQueue,
            maxConcurrentTransfers: self.maxConcurrentTransfers
        )
        proxy.bind(owner: self)
        refreshTasksFromEngine()
        if useBackgroundSession {
            isReattachingBackgroundTasks = true
            session.getAllTasks { @Sendable [weak self] sessionTasks in
                Task { @MainActor [weak self] in
                    self?.reattachBackgroundTasks(sessionTasks)
                }
            }
        }
    }

    deinit {
        lifecycle.invalidateAll()
    }

    // MARK: - Rust-Planned Downloads

    @discardableResult
    public func downloadQcfFont(page: UInt16) throws -> DownloadPlanModel {
        let plan = try engine.downloadPlanQcfFont(page: page, documentsDir: documentsDirectory.path)
        try execute(plan: plan)
        return plan
    }

    @discardableResult
    public func downloadTilawaModel(modelId: String) throws -> DownloadPlanModel {
        let plan = try engine.downloadPlanTilawaModel(modelId: modelId, docsDir: documentsDirectory.path)
        try execute(plan: plan)
        return plan
    }

    /// `isBatch` marks one of many surahs of a "Download all" action, which let single picks go first.
    @discardableResult
    public func downloadSurah(
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        isBatch: Bool = false
    ) throws -> DownloadPlanModel {
        guard isConnected() else { throw ExecutorError.offline }
        let asked = Self.trimmedRewayatId(rewayatId)
        // The engine would plan the reciter's first rewayah in place of one that left the catalogue.
        if let reciter = try? engine.reciter(id: reciterId),
           Self.stream(in: reciter, rewayatId: asked, surah: surah) == nil
        {
            throw ExecutorError.rewayahNotFound(asked)
        }
        let plan = try engine.downloadPlanSurah(
            reciterId: reciterId,
            rewayatId: asked.isEmpty ? nil : asked,
            surah: surah,
            docsDir: documentsDirectory.path
        )
        try executeSurah(plan: plan, isBatch: isBatch)
        return plan
    }

    /// `isBatch` marks one of many surahs of a "Download all" action, which let single picks go first.
    @discardableResult
    public func downloadSurah(
        serverUrl: String,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16,
        isBatch: Bool = false
    ) throws -> DownloadPlanModel {
        guard isConnected() else { throw ExecutorError.offline }
        let plan = try engine.downloadPlanSurahWithServer(
            serverUrl: serverUrl,
            reciterId: reciterId,
            rewayatId: rewayatId,
            surah: surah,
            docsDir: documentsDirectory.path
        )
        try executeSurah(plan: plan, isBatch: isBatch)
        return plan
    }

    private func executeSurah(plan: DownloadPlanModel, isBatch: Bool) throws {
        for spec in plan.specs {
            if isBatch {
                // A surah picked on its own keeps its place when a batch includes it too.
                if !pendingTransferQueue.contains(spec.taskId) {
                    batchTaskIds.insert(spec.taskId)
                }
            } else if batchTaskIds.remove(spec.taskId) != nil {
                // Queued again below, in front of the batch it was waiting in.
                pendingTransferQueue.removeAll { $0 == spec.taskId }
            }
        }
        let started = plan.specs.filter { tasks[$0.taskId]?.state.isTerminal ?? true }
        try execute(plan: plan)
        started.forEach { onSurahDownloadStarted?($0) }
    }

    @discardableResult
    public func downloadTranslation(editionId: String) throws -> DownloadPlanModel {
        let plan = try engine.downloadPlanTranslation(editionId: editionId, docsDir: documentsDirectory.path)
        try execute(plan: plan)
        return plan
    }

    @discardableResult
    public func downloadTafseerChapter(editionId: String, surah: UInt16) throws -> DownloadPlanModel {
        let plan = try engine.downloadPlanTafseerChapter(
            editionId: editionId,
            surah: surah,
            docsDir: documentsDirectory.path
        )
        try execute(plan: plan)
        return plan
    }

    /// Enqueues and starts all specs inside a Rust-produced [`DownloadPlanModel`]
    /// through the bounded concurrency queue (`drainTransferQueue`).
    public func execute(plan: DownloadPlanModel) throws {
        let statuses = try engine.downloadEnqueuePlan(plan: plan)
        for status in statuses {
            tasks[status.taskId] = status
        }
        for spec in plan.specs {
            specsByTaskId[spec.taskId] = spec
            enqueueTransfer(taskId: spec.taskId)
        }
    }

    /// Enqueues and starts a single Rust-produced [`DownloadSpecModel`]
    /// through the bounded concurrency queue (`drainTransferQueue`).
    public func execute(spec: DownloadSpecModel) throws {
        let status = try engine.downloadEnqueue(spec: spec)
        tasks[status.taskId] = status
        specsByTaskId[spec.taskId] = spec
        enqueueTransfer(taskId: spec.taskId)
    }

    // MARK: - Task Control

    /// A file that is already being verified is left to finish, as in Rust.
    public func pause(taskId: String) {
        pendingTransferQueue.removeAll { $0 == taskId }
        pendingResumeAfterPause.remove(taskId)
        lifecycle.setRetryTask(nil, for: taskId)
        if let active = activeURLTasks.removeValue(forKey: taskId) {
            removeSessionTaskMappings(
                forTaskId: taskId,
                key: SessionTaskKey(lane: active.lane, sessionTaskId: active.task.taskIdentifier)
            )
            pausingTaskIds.insert(taskId)
            let lane = active.lane
            active.task.cancel { [weak self] resumeData in
                Task { @MainActor in
                    self?.finishPause(taskId: taskId, lane: lane, resumeData: resumeData)
                }
            }
        } else {
            removeSessionTaskMappings(forTaskId: taskId, key: nil)
        }
        if let status = try? engine.downloadPause(taskId: taskId) {
            tasks[taskId] = status
        }
        drainTransferQueue()
    }

    /// Resumes a paused download, or starts a failed one again from the beginning. Offline, a failed
    /// one stays failed, as a new download is refused.
    public func resume(taskId: String) {
        if tasks[taskId]?.state == .failed {
            guard isConnected(), let spec = specsByTaskId[taskId] else { return }
            batchTaskIds.remove(taskId)
            try? execute(spec: spec)
            return
        }
        if let status = try? engine.downloadResume(taskId: taskId) {
            tasks[taskId] = status
        }
        guard specsByTaskId[taskId] != nil else { return }
        if pausingTaskIds.contains(taskId) {
            // Pause's async `cancel(byProducingResumeData:)` is still in flight — defer resume
            // until its `resumeData` arrives so we never lose partial progress or race two tasks.
            pendingResumeAfterPause.insert(taskId)
            return
        }
        enqueueTransfer(taskId: taskId)
    }

    public func cancel(taskId: String) {
        pendingTransferQueue.removeAll { $0 == taskId }
        pausingTaskIds.remove(taskId)
        pendingResumeAfterPause.remove(taskId)
        lifecycle.setRetryTask(nil, for: taskId)
        lifecycle.setCommitTask(nil, for: taskId)
        if let active = activeURLTasks.removeValue(forKey: taskId) {
            removeSessionTaskMappings(
                forTaskId: taskId,
                key: SessionTaskKey(lane: active.lane, sessionTaskId: active.task.taskIdentifier)
            )
            active.task.cancel()
        } else {
            removeSessionTaskMappings(forTaskId: taskId, key: nil)
        }
        resumeDataByTaskId.removeValue(forKey: taskId)
        specsByTaskId.removeValue(forKey: taskId)
        batchTaskIds.remove(taskId)
        if let status = try? engine.downloadCancel(taskId: taskId) {
            tasks[taskId] = status
        }
        drainTransferQueue()
    }

    public func refreshTasksFromEngine() {
        guard let list = try? engine.downloadListTasks() else { return }
        tasks = Dictionary(uniqueKeysWithValues: list.map { ($0.taskId, $0) })
    }

    public func invalidate() {
        pendingTransferQueue.removeAll()
        pausingTaskIds.removeAll()
        pendingResumeAfterPause.removeAll()
        activeURLTasks.removeAll()
        taskIdBySessionTaskId.removeAll()
        lifecycle.invalidateAll()
    }

    private func finishPause(taskId: String, lane: DownloadSessionLane, resumeData: Data?) {
        pausingTaskIds.remove(taskId)
        if let resumeData, !resumeData.isEmpty {
            resumeDataByTaskId[taskId] = (data: resumeData, lane: lane)
        }
        if pendingResumeAfterPause.remove(taskId) != nil, specsByTaskId[taskId] != nil {
            enqueueTransfer(taskId: taskId)
        }
    }

    func removeSessionTaskMappings(forTaskId taskId: String, key: SessionTaskKey?) {
        if let key {
            taskIdBySessionTaskId.removeValue(forKey: key)
        }
        taskIdBySessionTaskId = taskIdBySessionTaskId.filter { $0.value != taskId }
    }

    // MARK: - Orphan Sweep & Storage Breakdown (Driven by Rust)

    /// Whether `nsurlsessiond` may hold temp files that belong to a running or paused transfer.
    private var hasLiveBackgroundTransfers: Bool {
        isReattachingBackgroundTasks
            || !pausingTaskIds.isEmpty
            || activeURLTasks.values.contains { $0.lane == .background }
            || resumeDataByTaskId.values.contains { $0.lane == .background }
    }

    private func sweepable(_ plan: OrphanSweepPlanModel) -> OrphanSweepPlanModel {
        OrphanSweepPlanModel(
            pathsToDelete: Self.sweepablePaths(
                plan.pathsToDelete,
                hasLiveBackgroundTransfers: hasLiveBackgroundTransfers
            ),
            protectedCacheEntries: plan.protectedCacheEntries
        )
    }

    /// Executes Rust's safe orphan sweep plan (legacy `QCF2*.ttf`, stale `.part`,
    /// `CFNetworkDownload_*.tmp` while no background transfer is live) without ever touching
    /// `protectedCacheEntries`. Returns the plan that was carried out.
    @discardableResult
    public func runOrphanSweep() throws -> OrphanSweepPlanModel {
        let plan = try sweepable(engine.downloadPlanOrphanSweep(
            docsDir: documentsDirectory.path,
            cachesDir: cachesDirectory.path
        ))
        let fm = FileManager.default
        for path in plan.pathsToDelete {
            try? fm.removeItem(atPath: path)
        }
        return plan
    }

    /// Runs Rust's orphan sweep plan off `@MainActor` so recursive filesystem traversal
    /// never blocks UI rendering.
    @discardableResult
    public func runOrphanSweepAsync(bundledAssetsDir: String? = nil) async throws -> OrphanSweepPlanModel {
        let engineRef = self.engine
        let docsPath = documentsDirectory.path
        let cachesPath = cachesDirectory.path
        let fullPlan = try await Task.detached(priority: .utility) {
            try engineRef.downloadPlanOrphanSweepWithBundledAssets(
                docsDir: docsPath,
                cachesDir: cachesPath,
                bundledAssetsDir: bundledAssetsDir
            )
        }.value
        // Checked after planning, so a transfer that started meanwhile counts as live.
        let plan = sweepable(fullPlan)
        let paths = plan.pathsToDelete
        await Task.detached(priority: .utility) {
            let fm = FileManager.default
            for path in paths {
                try? fm.removeItem(atPath: path)
            }
        }.value
        return plan
    }

    public func storageBreakdown(sqliteDirectory: URL? = nil) throws -> StorageBreakdownModel {
        let paths = StoragePathsModel(
            documentsDir: documentsDirectory.path,
            cachesDir: cachesDirectory.path,
            sqliteDir: sqliteDirectory?.path
        )
        return try engine.storageUsageBreakdown(paths: paths)
    }

    /// Computes Rust's storage usage breakdown off `@MainActor` for SwiftUI views.
    public func loadStorageBreakdownAsync(sqliteDirectory: URL? = nil) async throws -> StorageBreakdownModel {
        let engineRef = self.engine
        let paths = StoragePathsModel(
            documentsDir: documentsDirectory.path,
            cachesDir: cachesDirectory.path,
            sqliteDir: sqliteDirectory?.path
        )
        return try await Task.detached(priority: .utility) {
            try engineRef.storageUsageBreakdown(paths: paths)
        }.value
    }

    // MARK: - Thin HTTP Transport for Rust-Constructed URLs (Zero URL Business Logic in Swift)

    /// Performs a thin `URLSession` GET against a Rust-constructed URL string.
    public func fetchData(from urlString: String, headers: [String: String] = [:]) async throws -> Data {
        guard let url = URL(string: urlString) else {
            throw ExecutorError.invalidRemoteURL(urlString)
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        for (key, value) in headers {
            request.setValue(value, forHTTPHeaderField: key)
        }
        let (data, response) = try await dataSession.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw ExecutorError.httpStatus(http.statusCode)
        }
        return data
    }

    /// Fetches Follow-Along timestamps JSON using Rust's `buildTimestampsCdnUrl`. As in RN (`r2HasSurah` in
    /// `TimestampFetchService.ts`), timings the catalogue does not list are not asked for: they count as a file
    /// the server does not have.
    public func fetchTimestampsJSON(rewayahId: String, surah: UInt16) async throws -> String {
        let reciters = (try? engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )) ?? []
        // A recitation the catalogue does not know is asked for, as `catalogueHasTimings` has it.
        if let stream = reciters.flatMap(\.rewayat).first(where: { $0.id == rewayahId }),
           !stream.hasTimestamps
           || !(stream.timestampsSurahList.isEmpty || stream.timestampsSurahList.contains(surah)) {
            throw ExecutorError.httpStatus(404)
        }
        let urlString = try engine.buildTimestampsCdnUrl(rewayahId: rewayahId, surah: surah)
        let data = try await fetchData(from: urlString)
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Session Lane Routing & Test Seams

    /// Small interactive assets (`.qcfFont`) always use the lazy foreground `URLSession` so page
    /// fonts download instantaneously without background daemon latency/rejection. Larger assets
    /// use the background session when enabled and healthy, falling back to foreground automatically
    /// if `nsurlsessiond` rejects or disconnects XPC.
    internal func shouldUseBackgroundSession(for kind: DownloadAssetKind) -> Bool {
        usesBackgroundSession && !backgroundSessionUnavailable && kind != .qcfFont
    }

    internal func activeSessionIsBackground(forTaskId taskId: String) -> Bool? {
        activeURLTasks[taskId].map { $0.lane == .background }
    }

    internal func simulateSessionTransportErrorForTesting(
        taskId: String,
        error: NSError,
        httpStatus: UInt16? = nil
    ) {
        guard let active = activeURLTasks[taskId] else { return }
        let lane = active.lane
        let sessionTaskId = active.task.taskIdentifier
        let isBackgroundDaemonFailure = (lane == .background)
            && Self.isBackgroundSessionTransportError(error)
        active.task.cancel()
        handleSessionTransportError(
            lane: lane,
            sessionTaskId: sessionTaskId,
            errorCode: "\(error.domain):\(error.code)",
            message: error.localizedDescription,
            httpStatus: httpStatus,
            isBackgroundDaemonFailure: isBackgroundDaemonFailure
        )
    }

    internal func simulateWaitingForConnectivityForTesting(taskId: String) {
        guard let active = activeURLTasks[taskId] else { return }
        handleSessionWaitingForConnectivity(lane: active.lane, sessionTaskId: active.task.taskIdentifier)
    }

    /// Delivers a finished background file as iOS does after relaunching the app for it.
    internal func simulateRelaunchedFinishForTesting(
        sessionTaskId: Int,
        taskDescription: String?,
        stagedTempURL: URL
    ) {
        handleSessionFinishedDownload(
            lane: .background,
            sessionTaskId: sessionTaskId,
            stagedTempURL: stagedTempURL,
            stageErrorMessage: nil,
            httpStatus: 200,
            expectedHeaderBytes: nil,
            taskDescription: taskDescription
        )
    }

    func resolveSession(for spec: DownloadSpecModel) -> (session: URLSession, lane: DownloadSessionLane)? {
        if shouldUseBackgroundSession(for: spec.kind), let bgSession = lifecycle.getPrimarySession() {
            return (bgSession, .background)
        }
        if let fgSession = lifecycle.getOrCreateForegroundSession() {
            return (fgSession, .foreground)
        }
        return nil
    }
}
