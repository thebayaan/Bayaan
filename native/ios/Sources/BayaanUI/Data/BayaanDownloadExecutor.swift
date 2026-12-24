import BayaanCoreModels
import Foundation
import Observation

fileprivate enum DownloadSessionLane: Hashable, Sendable {
    case background
    case foreground
}

fileprivate struct SessionTaskKey: Hashable, Sendable {
    let lane: DownloadSessionLane
    let sessionTaskId: Int
}

/// Thread-safe holder for primary/foreground `URLSession`s and in-flight retry/commit tasks so
/// `BayaanDownloadExecutor.deinit` cancels and invalidates cleanly under Swift 6
/// strict concurrency without retaining `self`.
private final class DownloadLifecycleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var primarySession: URLSession?
    private var foregroundSession: URLSession?
    private var delegateProxy: DownloadSessionDelegateProxy?
    private var delegateQueue: OperationQueue?
    private var maxConcurrentTransfers: Int = 3
    private var isInvalidated: Bool = false
    private var retryTasks: [String: Task<Void, Never>] = [:]
    private var commitTasks: [String: Task<Void, Never>] = [:]

    func configure(
        primarySession: URLSession,
        usesBackgroundSession: Bool,
        delegateProxy: DownloadSessionDelegateProxy,
        delegateQueue: OperationQueue,
        maxConcurrentTransfers: Int
    ) {
        lock.lock()
        self.primarySession = primarySession
        self.foregroundSession = usesBackgroundSession ? nil : primarySession
        self.delegateProxy = delegateProxy
        self.delegateQueue = delegateQueue
        self.maxConcurrentTransfers = maxConcurrentTransfers
        self.isInvalidated = false
        lock.unlock()
    }

    func getPrimarySession() -> URLSession? {
        lock.lock()
        defer { lock.unlock() }
        return isInvalidated ? nil : primarySession
    }

    func clearPrimarySession() {
        lock.lock()
        let prev = primarySession
        primarySession = nil
        if foregroundSession === prev {
            foregroundSession = nil
        }
        lock.unlock()
    }

    func getOrCreateForegroundSession() -> URLSession? {
        lock.lock()
        defer { lock.unlock() }
        guard !isInvalidated else { return nil }
        if let existing = foregroundSession {
            return existing
        }
        guard let delegateProxy, let delegateQueue else { return nil }
        let fgConfig = URLSessionConfiguration.default
        fgConfig.waitsForConnectivity = true
        fgConfig.httpMaximumConnectionsPerHost = max(maxConcurrentTransfers, 4)
        let session = URLSession(configuration: fgConfig, delegate: delegateProxy, delegateQueue: delegateQueue)
        foregroundSession = session
        return session
    }

    func setRetryTask(_ task: Task<Void, Never>?, for taskId: String) {
        lock.lock()
        let prev = retryTasks.removeValue(forKey: taskId)
        if let task {
            retryTasks[taskId] = task
        }
        lock.unlock()
        prev?.cancel()
    }

    func setCommitTask(_ task: Task<Void, Never>?, for taskId: String) {
        lock.lock()
        let prev = commitTasks.removeValue(forKey: taskId)
        if let task {
            commitTasks[taskId] = task
        }
        lock.unlock()
        prev?.cancel()
    }

    func removeCommitTask(for taskId: String) {
        lock.lock()
        commitTasks.removeValue(forKey: taskId)
        lock.unlock()
    }

    func commitTasksInFlight() -> [Task<Void, Never>] {
        lock.lock()
        defer { lock.unlock() }
        return Array(commitTasks.values)
    }

    func invalidateAll() {
        lock.lock()
        isInvalidated = true
        let curPrimary = primarySession
        primarySession = nil
        let curForeground = foregroundSession
        foregroundSession = nil
        delegateProxy = nil
        delegateQueue = nil
        let curRetries = Array(retryTasks.values)
        retryTasks.removeAll()
        let curCommits = Array(commitTasks.values)
        commitTasks.removeAll()
        lock.unlock()

        for task in curRetries {
            task.cancel()
        }
        for task in curCommits {
            task.cancel()
        }
        curPrimary?.invalidateAndCancel()
        if let curForeground, curForeground !== curPrimary {
            curForeground.invalidateAndCancel()
        }
    }
}

/// Thread-safe registry for iOS background `URLSession` completion handlers supplied by
/// `UIApplicationDelegate.application(_:handleEventsForBackgroundURLSession:completionHandler:)`.
private final class BackgroundSessionCompletionRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var handlers: [String: [@Sendable () -> Void]] = [:]

    func register(_ handler: @escaping @Sendable () -> Void, forIdentifier identifier: String) {
        lock.lock()
        handlers[identifier, default: []].append(handler)
        lock.unlock()
    }

    func drain(forIdentifier identifier: String) -> [@Sendable () -> Void] {
        lock.lock()
        defer { lock.unlock() }
        return handlers.removeValue(forKey: identifier) ?? []
    }
}

/// Weak-forwarding `URLSessionDownloadDelegate` proxy breaking the strong
/// `BayaanDownloadExecutor -> URLSession -> delegate` retain cycle.
private final class DownloadSessionDelegateProxy: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private weak var owner: BayaanDownloadExecutor?

    func bind(owner: BayaanDownloadExecutor) {
        lock.lock()
        self.owner = owner
        lock.unlock()
    }

    private func currentOwner() -> BayaanDownloadExecutor? {
        lock.lock()
        defer { lock.unlock() }
        return owner
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let lane: DownloadSessionLane = (session.configuration.identifier != nil) ? .background : .foreground
        let sessionTaskId = downloadTask.taskIdentifier
        let done = UInt64(max(0, totalBytesWritten))
        let total: UInt64? = totalBytesExpectedToWrite > 0 ? UInt64(totalBytesExpectedToWrite) : nil
        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            ownerRef?.handleSessionProgress(lane: lane, sessionTaskId: sessionTaskId, bytesDone: done, bytesTotal: total)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let lane: DownloadSessionLane = (session.configuration.identifier != nil) ? .background : .foreground
        let sessionTaskId = downloadTask.taskIdentifier
        let httpStatus = (downloadTask.response as? HTTPURLResponse)?.statusCode
        let expectedBytes = BayaanDownloadExecutor.expectedFileBytes(of: downloadTask.response)
        let taskDescription = downloadTask.taskDescription

        // `location` is deleted by URLSession as soon as this callback returns.
        // Stage via O(1) move (falling back to copy only across volumes) on the background
        // delegate queue and propagate any I/O error explicitly.
        let fm = FileManager.default
        let tempStaged = fm.temporaryDirectory.appendingPathComponent("bayaan_dl_\(UUID().uuidString)")
        let stageErrorMessage: String?
        do {
            if fm.fileExists(atPath: tempStaged.path) {
                try fm.removeItem(at: tempStaged)
            }
            do {
                try fm.moveItem(at: location, to: tempStaged)
            } catch {
                try fm.copyItem(at: location, to: tempStaged)
            }
            stageErrorMessage = nil
        } catch {
            try? fm.removeItem(at: tempStaged)
            stageErrorMessage = error.localizedDescription
        }

        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            guard let ownerRef else {
                try? FileManager.default.removeItem(at: tempStaged)
                return
            }
            ownerRef.handleSessionFinishedDownload(
                lane: lane,
                sessionTaskId: sessionTaskId,
                stagedTempURL: stageErrorMessage == nil ? tempStaged : nil,
                stageErrorMessage: stageErrorMessage,
                httpStatus: httpStatus,
                expectedHeaderBytes: expectedBytes,
                taskDescription: taskDescription
            )
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return
        }
        let lane: DownloadSessionLane = (session.configuration.identifier != nil) ? .background : .foreground
        let sessionTaskId = task.taskIdentifier
        let httpStatus = (task.response as? HTTPURLResponse).map { UInt16(clamping: $0.statusCode) }
        let code = "\(nsError.domain):\(nsError.code)"
        let message = error.localizedDescription
        let taskDescription = task.taskDescription
        let isBackgroundDaemonFailure = (lane == .background)
            && BayaanDownloadExecutor.isBackgroundSessionTransportError(nsError)
        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            ownerRef?.handleSessionTransportError(
                lane: lane,
                sessionTaskId: sessionTaskId,
                errorCode: code,
                message: message,
                httpStatus: httpStatus,
                isBackgroundDaemonFailure: isBackgroundDaemonFailure,
                taskDescription: taskDescription
            )
        }
    }

    func urlSession(_ session: URLSession, didBecomeInvalidWithError error: Error?) {
        guard let error, session.configuration.identifier != nil else { return }
        let nsError = error as NSError
        let domain = nsError.domain
        let code = nsError.code
        let message = error.localizedDescription
        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            ownerRef?.handleBackgroundSessionInvalidated(domain: domain, code: code, message: message)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        let identifier = session.configuration.identifier ?? BayaanDownloadExecutor.backgroundSessionIdentifier
        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            // iOS may suspend the app as soon as the handler runs, so finished files are stored first.
            await ownerRef?.waitForCommitsInFlight()
            BayaanDownloadExecutor.invokeBackgroundCompletionHandlers(forIdentifier: identifier)
        }
    }
}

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

    fileprivate nonisolated static func invokeBackgroundCompletionHandlers(forIdentifier identifier: String) {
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

    fileprivate nonisolated static func isBackgroundSessionTransportError(_ error: NSError) -> Bool {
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
    public private(set) var backgroundSessionUnavailable: Bool = false

    /// Live snapshot of all Rust-coordinated download tasks keyed by `taskId`.
    public private(set) var tasks: [String: DownloadStatusModel] = [:]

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

    private var specsByTaskId: [String: DownloadSpecModel] = [:]
    private var activeURLTasks: [String: (task: URLSessionDownloadTask, lane: DownloadSessionLane)] = [:]
    private var pendingTransferQueue: [String] = []
    /// Surahs enqueued by a "Download all" action; a surah the user picks goes ahead of them.
    private var batchTaskIds: Set<String> = []
    private var pausingTaskIds: Set<String> = []
    private var pendingResumeAfterPause: Set<String> = []
    private var resumeDataByTaskId: [String: (data: Data, lane: DownloadSessionLane)] = [:]
    private var taskIdBySessionTaskId: [SessionTaskKey: String] = [:]
    /// Every session task this process started or re-attached. Any other background task comes from
    /// an earlier run of the app.
    private var knownSessionTasks: Set<SessionTaskKey> = []
    private var isReattachingBackgroundTasks: Bool = false
    private let lifecycle = DownloadLifecycleBox()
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

    private func removeSessionTaskMappings(forTaskId taskId: String, key: SessionTaskKey?) {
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

    /// Fetches Follow-Along timestamps JSON using Rust's `buildTimestampsCdnUrl`.
    public func fetchTimestampsJSON(rewayahId: String, surah: UInt16) async throws -> String {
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

    private func resolveSession(for spec: DownloadSpecModel) -> (session: URLSession, lane: DownloadSessionLane)? {
        if shouldUseBackgroundSession(for: spec.kind), let bgSession = lifecycle.getPrimarySession() {
            return (bgSession, .background)
        }
        if let fgSession = lifecycle.getOrCreateForegroundSession() {
            return (fgSession, .foreground)
        }
        return nil
    }

    // MARK: - Internal Delegate Forwarding Hooks (@MainActor)

    fileprivate func handleSessionProgress(
        lane: DownloadSessionLane,
        sessionTaskId: Int,
        bytesDone: UInt64,
        bytesTotal: UInt64?
    ) {
        let key = SessionTaskKey(lane: lane, sessionTaskId: sessionTaskId)
        guard let taskId = taskIdBySessionTaskId[key] else { return }
        if let updated = try? engine.downloadOnProgress(taskId: taskId, bytesDone: bytesDone, bytesTotal: bytesTotal) {
            tasks[taskId] = updated
        }
    }

    fileprivate func handleSessionFinishedDownload(
        lane: DownloadSessionLane,
        sessionTaskId: Int,
        stagedTempURL: URL?,
        stageErrorMessage: String?,
        httpStatus: Int?,
        expectedHeaderBytes: UInt64?,
        taskDescription: String?
    ) {
        let key = SessionTaskKey(lane: lane, sessionTaskId: sessionTaskId)
        guard let taskId = taskIdBySessionTaskId.removeValue(forKey: key)
            ?? adoptBackgroundTransfer(key: key, taskDescription: taskDescription)
        else {
            if let stagedTempURL {
                try? FileManager.default.removeItem(at: stagedTempURL)
            }
            return
        }
        activeURLTasks.removeValue(forKey: taskId)
        drainTransferQueue()

        if let status = httpStatus, !(200..<300).contains(status) {
            if let stagedTempURL {
                try? FileManager.default.removeItem(at: stagedTempURL)
            }
            handleFailure(
                taskId: taskId,
                errorCode: "http_\(status)",
                message: "HTTP status \(status)",
                httpStatus: UInt16(clamping: status)
            )
            return
        }

        if let stageErrorMessage {
            if let stagedTempURL {
                try? FileManager.default.removeItem(at: stagedTempURL)
            }
            handleFailure(
                taskId: taskId,
                errorCode: "io_stage",
                message: stageErrorMessage,
                httpStatus: httpStatus.map { UInt16(clamping: $0) }
            )
            return
        }

        guard let stagedTempURL else {
            handleFailure(
                taskId: taskId,
                errorCode: "io_stage",
                message: "Missing staged download file",
                httpStatus: nil
            )
            return
        }

        handleDownloadedFile(
            taskId: taskId,
            tempFileURL: stagedTempURL,
            expectedHeaderBytes: expectedHeaderBytes
        )
    }

    fileprivate func handleSessionTransportError(
        lane: DownloadSessionLane,
        sessionTaskId: Int,
        errorCode: String,
        message: String,
        httpStatus: UInt16?,
        isBackgroundDaemonFailure: Bool,
        taskDescription: String? = nil
    ) {
        let key = SessionTaskKey(lane: lane, sessionTaskId: sessionTaskId)
        guard let taskId = taskIdBySessionTaskId.removeValue(forKey: key)
            ?? adoptBackgroundTransfer(key: key, taskDescription: taskDescription)
        else {
            return
        }
        activeURLTasks.removeValue(forKey: taskId)

        if lane == .background, Self.failureStatus(httpStatus) == nil, (isBackgroundDaemonFailure || backgroundSessionUnavailable) {
            backgroundSessionUnavailable = true
            if resumeDataByTaskId[taskId]?.lane == .background {
                resumeDataByTaskId.removeValue(forKey: taskId)
            }
            if specsByTaskId[taskId] != nil {
                if !pendingTransferQueue.contains(taskId) {
                    pendingTransferQueue.insert(taskId, at: 0)
                }
                drainTransferQueue()
                return
            }
        }

        handleFailure(taskId: taskId, errorCode: errorCode, message: message, httpStatus: httpStatus)
        drainTransferQueue()
    }

    fileprivate func handleBackgroundSessionInvalidated(domain: String, code: Int, message: String) {
        backgroundSessionUnavailable = true
        lifecycle.clearPrimarySession()
        let backgroundTaskIds = activeURLTasks.compactMap { (taskId, active) -> String? in
            active.lane == .background ? taskId : nil
        }
        for taskId in backgroundTaskIds {
            if let active = activeURLTasks.removeValue(forKey: taskId) {
                removeSessionTaskMappings(
                    forTaskId: taskId,
                    key: SessionTaskKey(lane: active.lane, sessionTaskId: active.task.taskIdentifier)
                )
            }
            if specsByTaskId[taskId] != nil, !pendingTransferQueue.contains(taskId) {
                pendingTransferQueue.insert(taskId, at: 0)
            }
        }
        resumeDataByTaskId = resumeDataByTaskId.filter { $0.value.lane != .background }
        drainTransferQueue()
    }

    // MARK: - Background Transfers of an Earlier App Process

    /// Takes over the background transfers that were still running when the app was last closed.
    /// Files that had already finished come through the delegate instead.
    private func reattachBackgroundTasks(_ sessionTasks: [URLSessionTask]) {
        isReattachingBackgroundTasks = false
        for sessionTask in sessionTasks {
            let key = SessionTaskKey(lane: .background, sessionTaskId: sessionTask.taskIdentifier)
            guard !knownSessionTasks.contains(key),
                  sessionTask.state == .running || sessionTask.state == .suspended
            else {
                continue
            }
            guard let downloadTask = sessionTask as? URLSessionDownloadTask,
                  let taskId = adoptBackgroundTransfer(key: key, taskDescription: sessionTask.taskDescription)
            else {
                // Nothing could show, stop or store it.
                sessionTask.cancel()
                continue
            }
            activeURLTasks[taskId] = (task: downloadTask, lane: .background)
            taskIdBySessionTaskId[key] = taskId
            if downloadTask.state == .suspended {
                downloadTask.resume()
            }
        }
        drainTransferQueue()
    }

    /// Registers a background transfer of an earlier app process from its `taskDescription`.
    /// Returns `nil` when this process already handles the task or the same download.
    private func adoptBackgroundTransfer(key: SessionTaskKey, taskDescription: String?) -> String? {
        guard key.lane == .background,
              !knownSessionTasks.contains(key),
              let spec = Self.spec(fromTaskDescription: taskDescription, documentsPath: documentsDirectory.path),
              activeURLTasks[spec.taskId] == nil,
              tasks[spec.taskId].map({ $0.state == .pending }) ?? true,
              let queued = try? engine.downloadEnqueue(spec: spec),
              queued.taskId == spec.taskId
        else {
            return nil
        }
        knownSessionTasks.insert(key)
        pendingTransferQueue.removeAll { $0 == spec.taskId }
        lifecycle.setRetryTask(nil, for: spec.taskId)
        specsByTaskId[spec.taskId] = spec
        tasks[spec.taskId] = (try? engine.downloadMarkStarted(taskId: spec.taskId)) ?? queued
        return spec.taskId
    }

    fileprivate func waitForCommitsInFlight() async {
        for commit in lifecycle.commitTasksInFlight() {
            await commit.value
        }
    }

    // MARK: - Private Bounded Concurrency Transport Execution

    private func enqueueTransfer(taskId: String) {
        guard specsByTaskId[taskId] != nil,
              activeURLTasks[taskId] == nil,
              !pausingTaskIds.contains(taskId)
        else {
            return
        }
        if !pendingTransferQueue.contains(taskId) {
            if !batchTaskIds.contains(taskId),
               let firstBatchIndex = pendingTransferQueue.firstIndex(where: { batchTaskIds.contains($0) })
            {
                pendingTransferQueue.insert(taskId, at: firstBatchIndex)
            } else {
                pendingTransferQueue.append(taskId)
            }
        }
        drainTransferQueue()
    }

    private enum TransferSlotGroup {
        case surahAudio
        case pageFont
        case otherAsset
    }

    private static func slotGroup(for kind: DownloadAssetKind) -> TransferSlotGroup {
        switch kind {
        case .surahAudio: return .surahAudio
        case .qcfFont: return .pageFont
        default: return .otherAsset
        }
    }

    /// Separate slots keep a page font or the recognition model from waiting behind queued surahs.
    private func hasFreeSlot(for kind: DownloadAssetKind) -> Bool {
        let group = Self.slotGroup(for: kind)
        let limit = group == .surahAudio ? maxConcurrentTransfers : 4
        let used = activeURLTasks.keys.filter { taskId in
            specsByTaskId[taskId].map { Self.slotGroup(for: $0.kind) == group } ?? false
        }.count
        return used < limit
    }

    private func drainTransferQueue() {
        var index = 0
        while index < pendingTransferQueue.count {
            let nextTaskId = pendingTransferQueue[index]
            guard activeURLTasks[nextTaskId] == nil,
                  !pausingTaskIds.contains(nextTaskId),
                  let spec = specsByTaskId[nextTaskId]
            else {
                pendingTransferQueue.remove(at: index)
                continue
            }
            guard hasFreeSlot(for: spec.kind) else {
                index += 1
                continue
            }
            pendingTransferQueue.remove(at: index)
            if let savedResume = resumeDataByTaskId.removeValue(forKey: nextTaskId),
               let resolved = resolveSession(for: spec),
               savedResume.lane == resolved.lane
            {
                if tasks[nextTaskId]?.state != .downloading,
                   let started = try? engine.downloadMarkStarted(taskId: nextTaskId)
                {
                    tasks[nextTaskId] = started
                }
                launch(resolved.session.downloadTask(withResumeData: savedResume.data), for: spec, lane: resolved.lane)
            } else {
                startTransfer(for: spec)
            }
        }
    }

    private func launch(_ task: URLSessionDownloadTask, for spec: DownloadSpecModel, lane: DownloadSessionLane) {
        if lane == .background {
            task.taskDescription = Self.taskDescription(for: spec, documentsPath: documentsDirectory.path)
        }
        let key = SessionTaskKey(lane: lane, sessionTaskId: task.taskIdentifier)
        activeURLTasks[spec.taskId] = (task: task, lane: lane)
        taskIdBySessionTaskId[key] = spec.taskId
        knownSessionTasks.insert(key)
        task.resume()
    }

    private func startTransfer(for spec: DownloadSpecModel) {
        guard let url = URL(string: spec.url) else {
            _ = try? engine.downloadOnFailed(
                taskId: spec.taskId,
                errorCode: "invalid_url",
                errorMessage: "Invalid URL: \(spec.url)",
                httpStatus: nil
            )
            refreshTasksFromEngine()
            return
        }
        guard let resolved = resolveSession(for: spec) else { return }
        if tasks[spec.taskId]?.state != .downloading,
           let started = try? engine.downloadMarkStarted(taskId: spec.taskId)
        {
            tasks[spec.taskId] = started
        }
        var request = URLRequest(url: url)
        request.allowsCellularAccess = spec.allowCellular
        launch(resolved.session.downloadTask(with: request), for: spec, lane: resolved.lane)
    }

    /// Moves the staged temp download into `spec.partPath` and runs pure-Rust SHA-256 +
    /// byte-size verification (`downloadOnCompleted`) off `@MainActor` so large downloads
    /// (e.g., 67.8 MB Tilawa ONNX models) never stall the UI thread.
    private func handleDownloadedFile(taskId: String, tempFileURL: URL, expectedHeaderBytes: UInt64?) {
        guard let spec = specsByTaskId[taskId] else {
            try? FileManager.default.removeItem(at: tempFileURL)
            return
        }

        let engineRef = self.engine
        let partURL = URL(fileURLWithPath: spec.partPath)

        let commitTask = Task.detached(priority: .utility) { [weak self] in
            let fm = FileManager.default
            defer { try? fm.removeItem(at: tempFileURL) }

            let outcome: Result<DownloadCommitActionModel, Error>
            do {
                try fm.createDirectory(at: partURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: partURL.path) {
                    try fm.removeItem(at: partURL)
                }
                do {
                    try fm.moveItem(at: tempFileURL, to: partURL)
                } catch {
                    try fm.copyItem(at: tempFileURL, to: partURL)
                }

                // Rust executes pure-Rust streaming SHA-256 + expected-bytes verification and
                // atomic rename (`commit_staged_file_atomic`) off the main thread.
                let commitAction = try engineRef.downloadOnCompleted(
                    taskId: taskId,
                    headerExpectedBytes: expectedHeaderBytes
                )

                switch commitAction {
                case let .commitAtomicRename(partPath, finalPath, _, _):
                    let src = URL(fileURLWithPath: partPath)
                    let dst = URL(fileURLWithPath: finalPath)
                    // Rust `commit_staged_file_atomic` already renamed `partPath` -> `finalPath`;
                    // only perform a fallback move if a mock engine left `partPath` staged.
                    if !fm.fileExists(atPath: dst.path), fm.fileExists(atPath: src.path) {
                        try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                        try fm.moveItem(at: src, to: dst)
                    }
                case .alreadyComplete:
                    try? fm.removeItem(at: partURL)
                case let .deleteCorruptAndFail(partPath, _):
                    if fm.fileExists(atPath: partPath) {
                        try? fm.removeItem(atPath: partPath)
                    }
                }
                outcome = .success(commitAction)
            } catch {
                try? fm.removeItem(at: partURL)
                outcome = .failure(error)
            }

            await MainActor.run { [weak self] in
                guard let self else { return }
                self.lifecycle.removeCommitTask(for: taskId)
                guard !Task.isCancelled else { return }
                switch outcome {
                case let .success(commitAction):
                    switch commitAction {
                    case let .commitAtomicRename(_, finalPath, _, _):
                        self.specsByTaskId.removeValue(forKey: taskId)
                        self.downloadRecordsBySurah = nil
                        self.refreshTasksFromEngine()
                        self.onFileCommitted?(spec, URL(fileURLWithPath: finalPath))

                    case let .alreadyComplete(finalPath, _):
                        self.specsByTaskId.removeValue(forKey: taskId)
                        self.downloadRecordsBySurah = nil
                        self.refreshTasksFromEngine()
                        self.onFileCommitted?(spec, URL(fileURLWithPath: finalPath))

                    case .deleteCorruptAndFail:
                        // The spec stays so `resume(taskId:)` can start the failed download again.
                        self.refreshTasksFromEngine()
                    }
                case let .failure(error):
                    self.handleFailure(
                        taskId: taskId,
                        errorCode: "io_commit",
                        message: error.localizedDescription,
                        httpStatus: nil
                    )
                }
            }
        }

        lifecycle.setCommitTask(commitTask, for: taskId)
    }

    private func handleFailure(taskId: String, errorCode: String, message: String, httpStatus: UInt16?) {
        guard let decision = try? engine.downloadOnFailed(
            taskId: taskId,
            errorCode: errorCode,
            errorMessage: message,
            httpStatus: Self.failureStatus(httpStatus)
        ) else {
            refreshTasksFromEngine()
            return
        }
        refreshTasksFromEngine()
        switch decision {
        case let .retry(delayMs, _):
            guard specsByTaskId[taskId] != nil else { return }
            let retryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                guard !Task.isCancelled, let self else { return }
                self.lifecycle.setRetryTask(nil, for: taskId)
                self.enqueueTransfer(taskId: taskId)
            }
            lifecycle.setRetryTask(retryTask, for: taskId)
        case .giveUp:
            break
        }
    }
}
