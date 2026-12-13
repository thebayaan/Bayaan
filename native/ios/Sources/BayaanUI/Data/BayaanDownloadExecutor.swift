import BayaanCoreModels
import Foundation
import Observation

/// Thread-safe holder for `URLSession` and in-flight retry/commit tasks so
/// `BayaanDownloadExecutor.deinit` cancels and invalidates cleanly under Swift 6
/// strict concurrency without retaining `self`.
private final class DownloadLifecycleBox: @unchecked Sendable {
    private let lock = NSLock()
    private var session: URLSession?
    private var retryTasks: [String: Task<Void, Never>] = [:]
    private var commitTasks: [String: Task<Void, Never>] = [:]

    func setSession(_ session: URLSession?) {
        lock.lock()
        self.session = session
        lock.unlock()
    }

    func getSession() -> URLSession? {
        lock.lock()
        defer { lock.unlock() }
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

    func invalidateAll() {
        lock.lock()
        let curSession = session
        session = nil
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
        curSession?.invalidateAndCancel()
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
        let sessionTaskId = downloadTask.taskIdentifier
        let done = UInt64(max(0, totalBytesWritten))
        let total: UInt64? = totalBytesExpectedToWrite > 0 ? UInt64(totalBytesExpectedToWrite) : nil
        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            ownerRef?.handleSessionProgress(sessionTaskId: sessionTaskId, bytesDone: done, bytesTotal: total)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        let sessionTaskId = downloadTask.taskIdentifier
        let httpStatus = (downloadTask.response as? HTTPURLResponse)?.statusCode
        let expectedLen = downloadTask.response?.expectedContentLength ?? -1
        let expectedBytes: UInt64? = expectedLen > 0 ? UInt64(expectedLen) : nil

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
                sessionTaskId: sessionTaskId,
                stagedTempURL: stageErrorMessage == nil ? tempStaged : nil,
                stageErrorMessage: stageErrorMessage,
                httpStatus: httpStatus,
                expectedHeaderBytes: expectedBytes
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
        let sessionTaskId = task.taskIdentifier
        let httpStatus = (task.response as? HTTPURLResponse).map { UInt16(clamping: $0.statusCode) }
        let code = "\(nsError.domain):\(nsError.code)"
        let message = error.localizedDescription
        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            ownerRef?.handleSessionTransportError(
                sessionTaskId: sessionTaskId,
                errorCode: code,
                message: message,
                httpStatus: httpStatus
            )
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

        public var errorDescription: String? {
            switch self {
            case let .invalidRemoteURL(raw): return "Invalid remote URL: \(raw)"
            case let .httpStatus(code): return "HTTP request failed with status \(code)"
            }
        }
    }

    public let engine: any BayaanEngineProtocol
    public let documentsDirectory: URL
    public let cachesDirectory: URL

    /// Live snapshot of all Rust-coordinated download tasks keyed by `taskId`.
    public private(set) var tasks: [String: DownloadStatusModel] = [:]

    /// Optional callback invoked on `@MainActor` after Rust verifies and commits a file.
    public var onFileCommitted: (@MainActor (_ spec: DownloadSpecModel, _ finalURL: URL) -> Void)?

    private var specsByTaskId: [String: DownloadSpecModel] = [:]
    private var activeURLTasks: [String: URLSessionDownloadTask] = [:]
    private var resumeDataByTaskId: [String: Data] = [:]
    private var taskIdBySessionTaskId: [Int: String] = [:]
    private let lifecycle = DownloadLifecycleBox()
    private let dataSession: URLSession

    public init(
        engine: any BayaanEngineProtocol,
        documentsDirectory: URL? = nil,
        cachesDirectory: URL? = nil,
        useBackgroundSession: Bool = false,
        dataSession: URLSession = .shared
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

        let config: URLSessionConfiguration = useBackgroundSession
            ? URLSessionConfiguration.background(withIdentifier: "com.bayaan.app.downloads")
            : URLSessionConfiguration.default
        config.waitsForConnectivity = true

        let delegateQueue = OperationQueue()
        delegateQueue.name = "com.bayaan.app.downloads.delegate"
        delegateQueue.maxConcurrentOperationCount = 1
        delegateQueue.qualityOfService = .utility

        let proxy = DownloadSessionDelegateProxy()
        let session = URLSession(configuration: config, delegate: proxy, delegateQueue: delegateQueue)
        self.lifecycle.setSession(session)
        proxy.bind(owner: self)
        refreshTasksFromEngine()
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

    @discardableResult
    public func downloadSurah(reciterId: String, rewayatId: String?, surah: UInt16) throws -> DownloadPlanModel {
        let plan = try engine.downloadPlanSurah(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surah: surah,
            docsDir: documentsDirectory.path
        )
        try execute(plan: plan)
        return plan
    }

    @discardableResult
    public func downloadSurah(
        serverUrl: String,
        reciterId: String,
        rewayatId: String?,
        surah: UInt16
    ) throws -> DownloadPlanModel {
        let plan = try engine.downloadPlanSurahWithServer(
            serverUrl: serverUrl,
            reciterId: reciterId,
            rewayatId: rewayatId,
            surah: surah,
            docsDir: documentsDirectory.path
        )
        try execute(plan: plan)
        return plan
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

    /// Enqueues and starts all specs inside a Rust-produced [`DownloadPlanModel`].
    public func execute(plan: DownloadPlanModel) throws {
        let statuses = try engine.downloadEnqueuePlan(plan: plan)
        for status in statuses {
            tasks[status.taskId] = status
        }
        for spec in plan.specs {
            specsByTaskId[spec.taskId] = spec
            startTransfer(for: spec)
        }
    }

    /// Enqueues and starts a single Rust-produced [`DownloadSpecModel`].
    public func execute(spec: DownloadSpecModel) throws {
        let status = try engine.downloadEnqueue(spec: spec)
        tasks[status.taskId] = status
        specsByTaskId[spec.taskId] = spec
        startTransfer(for: spec)
    }

    // MARK: - Task Control

    public func pause(taskId: String) {
        lifecycle.setRetryTask(nil, for: taskId)
        lifecycle.setCommitTask(nil, for: taskId)
        if let urlTask = activeURLTasks.removeValue(forKey: taskId) {
            urlTask.cancel { [weak self] resumeData in
                Task { @MainActor in
                    guard let self else { return }
                    if let resumeData { self.resumeDataByTaskId[taskId] = resumeData }
                }
            }
        }
        if let status = try? engine.downloadPause(taskId: taskId) {
            tasks[taskId] = status
        }
    }

    public func resume(taskId: String) {
        if let status = try? engine.downloadResume(taskId: taskId) {
            tasks[taskId] = status
        }
        guard let spec = specsByTaskId[taskId] else { return }
        if let resumeData = resumeDataByTaskId.removeValue(forKey: taskId),
           let task = lifecycle.getSession()?.downloadTask(withResumeData: resumeData) {
            _ = try? engine.downloadMarkStarted(taskId: taskId)
            activeURLTasks[taskId] = task
            taskIdBySessionTaskId[task.taskIdentifier] = taskId
            task.resume()
            refreshTasksFromEngine()
        } else {
            startTransfer(for: spec)
        }
    }

    public func cancel(taskId: String) {
        lifecycle.setRetryTask(nil, for: taskId)
        lifecycle.setCommitTask(nil, for: taskId)
        activeURLTasks.removeValue(forKey: taskId)?.cancel()
        resumeDataByTaskId.removeValue(forKey: taskId)
        specsByTaskId.removeValue(forKey: taskId)
        if let status = try? engine.downloadCancel(taskId: taskId) {
            tasks[taskId] = status
        }
    }

    public func refreshTasksFromEngine() {
        guard let list = try? engine.downloadListTasks() else { return }
        tasks = Dictionary(uniqueKeysWithValues: list.map { ($0.taskId, $0) })
    }

    public func invalidate() {
        activeURLTasks.removeAll()
        taskIdBySessionTaskId.removeAll()
        lifecycle.invalidateAll()
    }

    // MARK: - Orphan Sweep & Storage Breakdown (Driven by Rust)

    /// Executes Rust's safe orphan sweep plan (legacy `QCF2*.ttf`, stale `.part`,
    /// `CFNetworkDownload_*.tmp`) without ever touching `protectedCacheEntries`.
    @discardableResult
    public func runOrphanSweep() throws -> OrphanSweepPlanModel {
        let plan = try engine.downloadPlanOrphanSweep(
            docsDir: documentsDirectory.path,
            cachesDir: cachesDirectory.path
        )
        let fm = FileManager.default
        for path in plan.pathsToDelete {
            try? fm.removeItem(atPath: path)
        }
        return plan
    }

    /// Runs Rust's orphan sweep plan off `@MainActor` so recursive filesystem traversal
    /// never blocks UI rendering.
    @discardableResult
    public func runOrphanSweepAsync() async throws -> OrphanSweepPlanModel {
        let engineRef = self.engine
        let docsPath = documentsDirectory.path
        let cachesPath = cachesDirectory.path
        return try await Task.detached(priority: .utility) {
            let plan = try engineRef.downloadPlanOrphanSweep(
                docsDir: docsPath,
                cachesDir: cachesPath
            )
            let fm = FileManager.default
            for path in plan.pathsToDelete {
                try? fm.removeItem(atPath: path)
            }
            return plan
        }.value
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

    /// Checks whether a Rust-planned surah MP3 already exists on disk.
    public func localSurahAudioURLIfDownloaded(reciterId: String, rewayatId: String?, surah: UInt16) -> URL? {
        guard let plan = try? engine.downloadPlanSurah(
            reciterId: reciterId,
            rewayatId: rewayatId,
            surah: surah,
            docsDir: documentsDirectory.path
        ), let spec = plan.specs.first else {
            return nil
        }
        return FileManager.default.fileExists(atPath: spec.finalPath)
            ? URL(fileURLWithPath: spec.finalPath)
            : nil
    }

    // MARK: - Internal Delegate Forwarding Hooks (@MainActor)

    fileprivate func handleSessionProgress(sessionTaskId: Int, bytesDone: UInt64, bytesTotal: UInt64?) {
        guard let taskId = taskIdBySessionTaskId[sessionTaskId] else { return }
        if let updated = try? engine.downloadOnProgress(taskId: taskId, bytesDone: bytesDone, bytesTotal: bytesTotal) {
            tasks[taskId] = updated
        }
    }

    fileprivate func handleSessionFinishedDownload(
        sessionTaskId: Int,
        stagedTempURL: URL?,
        stageErrorMessage: String?,
        httpStatus: Int?,
        expectedHeaderBytes: UInt64?
    ) {
        guard let taskId = taskIdBySessionTaskId.removeValue(forKey: sessionTaskId) else {
            if let stagedTempURL {
                try? FileManager.default.removeItem(at: stagedTempURL)
            }
            return
        }
        activeURLTasks.removeValue(forKey: taskId)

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
        sessionTaskId: Int,
        errorCode: String,
        message: String,
        httpStatus: UInt16?
    ) {
        guard let taskId = taskIdBySessionTaskId.removeValue(forKey: sessionTaskId) else { return }
        activeURLTasks.removeValue(forKey: taskId)
        handleFailure(taskId: taskId, errorCode: errorCode, message: message, httpStatus: httpStatus)
    }

    // MARK: - Private Transport Execution

    private func startTransfer(for spec: DownloadSpecModel) {
        guard let url = URL(string: spec.url), let session = lifecycle.getSession() else {
            _ = try? engine.downloadOnFailed(
                taskId: spec.taskId,
                errorCode: "invalid_url",
                errorMessage: "Invalid URL: \(spec.url)",
                httpStatus: nil
            )
            refreshTasksFromEngine()
            return
        }
        if let started = try? engine.downloadMarkStarted(taskId: spec.taskId) {
            tasks[spec.taskId] = started
        }
        var request = URLRequest(url: url)
        request.allowsCellularAccess = spec.allowCellular
        let task = session.downloadTask(with: request)
        activeURLTasks[spec.taskId] = task
        taskIdBySessionTaskId[task.taskIdentifier] = spec.taskId
        task.resume()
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
                        self.refreshTasksFromEngine()
                        self.onFileCommitted?(spec, URL(fileURLWithPath: finalPath))

                    case let .alreadyComplete(finalPath, _):
                        self.specsByTaskId.removeValue(forKey: taskId)
                        self.refreshTasksFromEngine()
                        self.onFileCommitted?(spec, URL(fileURLWithPath: finalPath))

                    case .deleteCorruptAndFail:
                        self.specsByTaskId.removeValue(forKey: taskId)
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
            httpStatus: httpStatus
        ) else {
            refreshTasksFromEngine()
            return
        }
        refreshTasksFromEngine()
        switch decision {
        case let .retry(delayMs, _):
            guard let spec = specsByTaskId[taskId] else { return }
            let retryTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
                guard !Task.isCancelled, let self else { return }
                self.lifecycle.setRetryTask(nil, for: taskId)
                self.startTransfer(for: spec)
            }
            lifecycle.setRetryTask(retryTask, for: taskId)
        case .giveUp:
            break
        }
    }
}
