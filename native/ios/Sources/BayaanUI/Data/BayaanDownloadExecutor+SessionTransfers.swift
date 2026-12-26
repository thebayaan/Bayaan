import BayaanCoreModels
import Foundation
import Observation

extension BayaanDownloadExecutor {
    // MARK: - Internal Delegate Forwarding Hooks (@MainActor)

    func handleSessionProgress(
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

    func handleSessionFinishedDownload(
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

    func handleSessionTransportError(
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

    /// Fails a page font at once when there is no network, so its Mushaf page offers Try again
    /// (`QCFFontLoader.ts`). Other files keep waiting for the connection.
    func handleSessionWaitingForConnectivity(lane: DownloadSessionLane, sessionTaskId: Int) {
        let key = SessionTaskKey(lane: lane, sessionTaskId: sessionTaskId)
        guard let taskId = taskIdBySessionTaskId[key],
              specsByTaskId[taskId]?.kind == .qcfFont,
              let active = activeURLTasks[taskId]
        else { return }
        active.task.cancel()
        handleSessionTransportError(
            lane: lane,
            sessionTaskId: sessionTaskId,
            errorCode: "offline",
            message: "offline",
            httpStatus: nil,
            isBackgroundDaemonFailure: false
        )
    }

    func handleBackgroundSessionInvalidated(domain: String, code: Int, message: String) {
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
    func reattachBackgroundTasks(_ sessionTasks: [URLSessionTask]) {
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

    func waitForCommitsInFlight() async {
        for commit in lifecycle.commitTasksInFlight() {
            await commit.value
        }
    }

    // MARK: - Private Bounded Concurrency Transport Execution

    func enqueueTransfer(taskId: String) {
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

    func drainTransferQueue() {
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
                // The file can be in place already when its record cannot be written. A second call then
                // repeats only the record.
                let commitAction: DownloadCommitActionModel
                do {
                    commitAction = try engineRef.downloadOnCompleted(
                        taskId: taskId,
                        headerExpectedBytes: expectedHeaderBytes
                    )
                } catch {
                    commitAction = try engineRef.downloadOnCompleted(
                        taskId: taskId,
                        headerExpectedBytes: expectedHeaderBytes
                    )
                }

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
                    self.refreshTasksFromEngine()
                    // A completed task without its record would read as finished, and nothing would list the
                    // file. Rust fails a completed task only for this code.
                    let isMissingRecord = self.tasks[taskId]?.state == .completed
                    if isMissingRecord {
                        try? FileManager.default.removeItem(atPath: spec.finalPath)
                    }
                    self.handleFailure(
                        taskId: taskId,
                        errorCode: isMissingRecord ? "import_failed" : "io_commit",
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
