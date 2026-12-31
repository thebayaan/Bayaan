import BayaanCoreModels
import Foundation
import Observation

enum DownloadSessionLane: Hashable, Sendable {
    case background
    case foreground
}

struct SessionTaskKey: Hashable, Sendable {
    let lane: DownloadSessionLane
    let sessionTaskId: Int
}

/// Thread-safe holder for primary/foreground `URLSession`s and in-flight retry/commit tasks so
/// `BayaanDownloadExecutor.deinit` cancels and invalidates cleanly under Swift 6
/// strict concurrency without retaining `self`.
final class DownloadLifecycleBox: @unchecked Sendable {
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
final class BackgroundSessionCompletionRegistry: @unchecked Sendable {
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
final class DownloadSessionDelegateProxy: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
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
        let lane: DownloadSessionLane = (session.configuration.identifier != nil) ? .background : .foreground
        let sessionTaskId = task.taskIdentifier
        let httpStatus = (task.response as? HTTPURLResponse).map { UInt16(clamping: $0.statusCode) }
        let code = "\(nsError.domain):\(nsError.code)"
        let message = error.localizedDescription
        // Pause, cancel and invalidation unmap a task before this arrives, so a cancellation of a task
        // that is still mapped came from the system and is a failure. Without its description, a
        // cancelled task of an earlier process is not adopted and started again.
        let isCancellation = nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
        let taskDescription = isCancellation ? nil : task.taskDescription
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

    func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        let lane: DownloadSessionLane = (session.configuration.identifier != nil) ? .background : .foreground
        let sessionTaskId = task.taskIdentifier
        let ownerRef = currentOwner()
        Task { @MainActor [weak ownerRef] in
            ownerRef?.handleSessionWaitingForConnectivity(lane: lane, sessionTaskId: sessionTaskId)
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
