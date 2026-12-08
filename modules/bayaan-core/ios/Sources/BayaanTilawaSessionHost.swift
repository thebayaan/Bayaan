import AVFoundation
import CryptoKit
import Foundation
import UIKit

/// On-device Tilawa v2.1 Follow-Along artifact manifest (SHA-256 verified).
private enum TilawaArtifact: String, CaseIterable {
    case tilawaV2Full = "tilawa_v2_full"
    case tilawaV2Reference = "tilawa_v2_ref"
    case secondLookJudge = "quran_asr_small"

    var displayName: String {
        switch self {
        case .tilawaV2Full: return "Tilawa v2.1 Recitation Model"
        case .tilawaV2Reference: return "Quran Phonetic Reference"
        case .secondLookJudge: return "Second-Look Accuracy Judge"
        }
    }

    var fileName: String {
        switch self {
        case .tilawaV2Full: return "tilawa-v2-full-c16-l128-int8-1.onnx"
        case .tilawaV2Reference: return "ref-v3.json"
        case .secondLookJudge: return "quran-asr-small-int8.onnx"
        }
    }

    var downloadURL: URL {
        switch self {
        case .tilawaV2Full:
            return URL(string: "https://github.com/yazinsai/tilawa/releases/download/models-v2/tilawa-v2-full-c16-l128-int8-1.onnx")!
        case .tilawaV2Reference:
            return URL(string: "https://raw.githubusercontent.com/yazinsai/tilawa/v2.1.0/packages/tilawa-core/assets/ref-v3.json")!
        case .secondLookJudge:
            return URL(string: "https://huggingface.co/Abdou/quran-asr-small/resolve/004f898639f3127a74eac1b898a2cb3ef0b5268d/model.int8.onnx")!
        }
    }

    var expectedBytes: Int64 {
        switch self {
        case .tilawaV2Full: return 67_805_289
        case .tilawaV2Reference: return 8_517_218
        case .secondLookJudge: return 36_081_762
        }
    }

    var sha256Hex: String? {
        switch self {
        case .tilawaV2Full: return "755f72bd74d7a1867823ad1a5849c04439454a0fbf571713a49168a01c157f8a"
        case .tilawaV2Reference: return "e99a307aec4fd5d5d5bf8f3ad0d9dcb7f6f92c92f3e98c56a0ece874482d1c37"
        case .secondLookJudge: return nil
        }
    }

    var isRequired: Bool {
        switch self {
        case .tilawaV2Full, .tilawaV2Reference: return true
        case .secondLookJudge: return false
        }
    }

    static let coreArtifacts: [TilawaArtifact] = [.tilawaV2Full, .tilawaV2Reference]
}

private struct ArtifactRuntimeState {
    var status: String
    var bytesDownloaded: Int64
    var totalBytes: Int64
    var errorMessage: String?
}

/// Streaming 64 KB-chunk downloader writing directly to disk with progress updates.
private final class TilawaStreamDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destinationURL: URL
    private let expectedBytes: Int64
    private let onProgress: (Int64, Int64) -> Void
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Void, Error>?
    private var activeTask: URLSessionDownloadTask?
    private var finished = false

    init(
        destinationURL: URL,
        expectedBytes: Int64,
        onProgress: @escaping (Int64, Int64) -> Void
    ) {
        self.destinationURL = destinationURL
        self.expectedBytes = expectedBytes
        self.onProgress = onProgress
    }

    func start(request: URLRequest, in session: URLSession) async throws {
        try await withCheckedThrowingContinuation { cont in
            lock.withLock {
                self.continuation = cont
                let t = session.downloadTask(with: request)
                self.activeTask = t
                t.resume()
            }
        }
    }

    func cancel() {
        let t = lock.withLock { activeTask }
        t?.cancel()
    }

    private func complete(_ result: Result<Void, Error>) {
        let cont = lock.withLock { () -> CheckedContinuation<Void, Error>? in
            guard !finished else { return nil }
            finished = true
            let c = continuation
            continuation = nil
            return c
        }
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let total = totalBytesExpectedToWrite > 0 ? totalBytesExpectedToWrite : expectedBytes
        onProgress(totalBytesWritten, total)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            complete(.failure(NSError(
                domain: "BayaanTilawa",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey: "Download failed with HTTP \(http.statusCode)."]
            )))
            return
        }
        do {
            let fm = FileManager.default
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            onProgress(expectedBytes, expectedBytes)
            complete(.success(()))
        } catch {
            complete(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            complete(.failure(error))
        } else {
            complete(.success(()))
        }
    }
}

/// Complete on-device Tilawa v2.1 Follow-Along controller:
/// `AVAudioEngine` (16 kHz mono Int16 PCM) -> Rust `FfiHifzEngine` -> `BayaanOrtSessionManager` (ONNX Runtime v1.24.3 + CoreML EP) -> live Mushaf word status events.
final class BayaanTilawaSessionHost: @unchecked Sendable {
    static let shared = BayaanTilawaSessionHost()

    var onStateEvent: (([String: Any]) -> Void)?
    var onWordUpdatesEvent: (([String: Any]) -> Void)?
    var onDownloadProgressEvent: (([String: Any]) -> Void)?

    private let stateLock = NSLock()
    private var artifactStates: [TilawaArtifact: ArtifactRuntimeState] = [:]
    private var isDownloading = false
    private var activeArtifact: TilawaArtifact?
    private var lastDownloadError: String?
    private var downloadTask: Task<Void, Never>?

    private let inferenceQueue = DispatchQueue(label: "com.bayaan.core.tilawa.inference", qos: .userInitiated)
    private let ortManager = BayaanOrtSessionManager()
    private var hifzEngine: FfiHifzEngine?

    private let audioLock = NSLock()
    private var audioEngine: AVAudioEngine?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?

    private var activePageNumber: Int = 0
    private var isSessionActive = false
    private var isSessionHeld = false
    private var mistakeHapticsEnabled = true
    private var wordStatusMap: [String: String] = [:]
    private var totalWordsInSession: Int = 0
    private var revealedWordsCount: Int = 0
    private var mistakeCount: Int = 0
    private var currentVerseKey: String?
    private var lastLevelEmitTime: TimeInterval = 0

    private init() {
        refreshInstalledArtifactStates()
    }

    // MARK: - Model Storage Directory

    private func modelsDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        var dir = base.appendingPathComponent("BayaanTilawaModels", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? dir.setResourceValues(values)
        }
        return dir
    }

    private func fileURL(for artifact: TilawaArtifact) -> URL {
        modelsDirectory().appendingPathComponent(artifact.fileName)
    }

    private func verifyFile(at url: URL, artifact: TilawaArtifact, checkHash: Bool) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let sizeNum = attrs[.size] as? NSNumber,
              sizeNum.int64Value == artifact.expectedBytes
        else {
            return false
        }
        if !checkHash { return true }
        guard let expectedHash = artifact.sha256Hex else { return true }
        guard let actualHash = Self.sha256Hex(fileURL: url) else { return false }
        return actualHash.caseInsensitiveCompare(expectedHash) == .orderedSame
    }

    private static func sha256Hex(fileURL: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: fileURL) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        let chunkSize = 64 * 1024
        while true {
            guard let data = try? handle.read(upToCount: chunkSize), !data.isEmpty else { break }
            hasher.update(data: data)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func refreshInstalledArtifactStates() {
        stateLock.withLock {
            for artifact in TilawaArtifact.allCases {
                let url = fileURL(for: artifact)
                if verifyFile(at: url, artifact: artifact, checkHash: false) {
                    artifactStates[artifact] = ArtifactRuntimeState(
                        status: "ready",
                        bytesDownloaded: artifact.expectedBytes,
                        totalBytes: artifact.expectedBytes,
                        errorMessage: nil
                    )
                } else {
                    artifactStates[artifact] = ArtifactRuntimeState(
                        status: "notDownloaded",
                        bytesDownloaded: 0,
                        totalBytes: artifact.expectedBytes,
                        errorMessage: nil
                    )
                }
            }
        }
    }

    func statusPayload() -> [String: Any] {
        stateLock.withLock {
            let coreReady = TilawaArtifact.coreArtifacts.allSatisfy { artifactStates[$0]?.status == "ready" }
            let judgeReady = artifactStates[.secondLookJudge]?.status == "ready"
            var installedBytes: Int64 = 0
            var totalTarget: Int64 = 0
            var doneTarget: Int64 = 0

            let artifactsArray: [[String: Any]] = TilawaArtifact.allCases.map { artifact in
                let st = artifactStates[artifact] ?? ArtifactRuntimeState(
                    status: "notDownloaded",
                    bytesDownloaded: 0,
                    totalBytes: artifact.expectedBytes,
                    errorMessage: nil
                )
                if st.status == "ready" {
                    installedBytes += st.totalBytes
                }
                if artifact.isRequired || st.status == "downloading" || st.status == "verifying" || st.status == "ready" {
                    totalTarget += st.totalBytes
                    doneTarget += (st.status == "ready" ? st.totalBytes : st.bytesDownloaded)
                }
                let frac = st.totalBytes > 0 ? min(1.0, max(0.0, Double(st.bytesDownloaded) / Double(st.totalBytes))) : 0.0
                var entry: [String: Any] = [
                    "id": artifact.rawValue,
                    "displayName": artifact.displayName,
                    "fileName": artifact.fileName,
                    "status": st.status,
                    "bytesDownloaded": st.bytesDownloaded,
                    "totalBytes": st.totalBytes,
                    "fraction": frac,
                    "isRequired": artifact.isRequired,
                ]
                if let err = st.errorMessage {
                    entry["errorMessage"] = err
                }
                return entry
            }

            let overallFraction = totalTarget > 0 ? min(1.0, max(0.0, Double(doneTarget) / Double(totalTarget))) : 0.0
            let coreBytes = TilawaArtifact.coreArtifacts.reduce(Int64(0)) { $0 + $1.expectedBytes }
            let fullBytes = TilawaArtifact.allCases.reduce(Int64(0)) { $0 + $1.expectedBytes }

            var payload: [String: Any] = [
                "isCoreReady": coreReady,
                "isJudgeReady": judgeReady,
                "isDownloading": isDownloading,
                "overallFraction": overallFraction,
                "installedBytes": installedBytes,
                "coreTotalBytes": coreBytes,
                "fullTotalBytes": fullBytes,
                "isOrtAvailable": BayaanOrtSessionManager.isAvailable,
                "artifacts": artifactsArray,
            ]
            if let active = activeArtifact {
                payload["activeArtifact"] = active.rawValue
            }
            if let err = lastDownloadError {
                payload["error"] = err
            }
            return payload
        }
    }

    private func emitDownloadProgress() {
        let payload = statusPayload()
        DispatchQueue.main.async { [weak self] in
            self?.onDownloadProgressEvent?(payload)
        }
    }

    // MARK: - On-Demand Download & Cleanup

    func getStatus() -> [String: Any] {
        let downloading = stateLock.withLock { isDownloading }
        if !downloading {
            refreshInstalledArtifactStates()
        }
        return statusPayload()
    }

    func downloadModels(includeJudge: Bool) async -> [String: Any] {
        let alreadyRunning = stateLock.withLock { () -> Bool in
            if isDownloading { return true }
            isDownloading = true
            lastDownloadError = nil
            return false
        }
        if alreadyRunning {
            return statusPayload()
        }

        let targets: [TilawaArtifact] = includeJudge ? TilawaArtifact.allCases : TilawaArtifact.coreArtifacts
        emitDownloadProgress()

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.stateLock.withLock {
                    self.isDownloading = false
                    self.activeArtifact = nil
                    self.downloadTask = nil
                }
                self.emitDownloadProgress()
            }

            for artifact in targets {
                if Task.isCancelled { break }
                let destURL = self.fileURL(for: artifact)
                if self.verifyFile(at: destURL, artifact: artifact, checkHash: false) {
                    self.stateLock.withLock {
                        self.artifactStates[artifact] = ArtifactRuntimeState(
                            status: "ready",
                            bytesDownloaded: artifact.expectedBytes,
                            totalBytes: artifact.expectedBytes,
                            errorMessage: nil
                        )
                    }
                    self.emitDownloadProgress()
                    continue
                }

                self.stateLock.withLock {
                    self.activeArtifact = artifact
                    self.artifactStates[artifact] = ArtifactRuntimeState(
                        status: "downloading",
                        bytesDownloaded: 0,
                        totalBytes: artifact.expectedBytes,
                        errorMessage: nil
                    )
                }
                self.emitDownloadProgress()

                let partURL = destURL.appendingPathExtension("part")
                var lastProgressEmit: TimeInterval = 0
                let delegate = TilawaStreamDelegate(
                    destinationURL: partURL,
                    expectedBytes: artifact.expectedBytes
                ) { [weak self] downloaded, total in
                    guard let self else { return }
                    self.stateLock.withLock {
                        self.artifactStates[artifact] = ArtifactRuntimeState(
                            status: "downloading",
                            bytesDownloaded: downloaded,
                            totalBytes: total,
                            errorMessage: nil
                        )
                    }
                    let now = Date().timeIntervalSinceReferenceDate
                    if now - lastProgressEmit >= 0.12 || downloaded >= total {
                        lastProgressEmit = now
                        self.emitDownloadProgress()
                    }
                }

                let config = URLSessionConfiguration.default
                config.timeoutIntervalForRequest = 60
                config.timeoutIntervalForResource = 600
                let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
                defer { session.finishTasksAndInvalidate() }

                var request = URLRequest(url: artifact.downloadURL)
                request.setValue("Bayaan-iOS/2.2", forHTTPHeaderField: "User-Agent")

                do {
                    try await withTaskCancellationHandler {
                        try await delegate.start(request: request, in: session)
                    } onCancel: {
                        delegate.cancel()
                    }

                    self.stateLock.withLock {
                        self.artifactStates[artifact]?.status = "verifying"
                    }
                    self.emitDownloadProgress()

                    guard self.verifyFile(at: partURL, artifact: artifact, checkHash: true) else {
                        try? FileManager.default.removeItem(at: partURL)
                        throw NSError(
                            domain: "BayaanTilawa",
                            code: -2,
                            userInfo: [NSLocalizedDescriptionKey: "Downloaded \(artifact.displayName) failed SHA-256 verification."]
                        )
                    }

                    let fm = FileManager.default
                    if fm.fileExists(atPath: destURL.path) {
                        try fm.removeItem(at: destURL)
                    }
                    try fm.moveItem(at: partURL, to: destURL)

                    self.stateLock.withLock {
                        self.artifactStates[artifact] = ArtifactRuntimeState(
                            status: "ready",
                            bytesDownloaded: artifact.expectedBytes,
                            totalBytes: artifact.expectedBytes,
                            errorMessage: nil
                        )
                    }
                    self.emitDownloadProgress()
                } catch {
                    try? FileManager.default.removeItem(at: partURL)
                    let msg = (error as? CancellationError) != nil ? "Download cancelled." : error.localizedDescription
                    self.stateLock.withLock {
                        self.lastDownloadError = msg
                        self.artifactStates[artifact] = ArtifactRuntimeState(
                            status: "error",
                            bytesDownloaded: 0,
                            totalBytes: artifact.expectedBytes,
                            errorMessage: msg
                        )
                    }
                    self.emitDownloadProgress()
                    break
                }
            }
        }

        stateLock.withLock { downloadTask = task }
        await task.value
        return statusPayload()
    }

    func cancelDownload() {
        let task = stateLock.withLock { downloadTask }
        task?.cancel()
    }

    func deleteModels() -> [String: Any] {
        stopSession()
        cancelDownload()
        inferenceQueue.sync {
            ortManager.close()
            hifzEngine = nil
        }
        let dir = modelsDirectory()
        for artifact in TilawaArtifact.allCases {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(artifact.fileName))
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(artifact.fileName + ".part"))
        }
        stateLock.withLock { lastDownloadError = nil }
        refreshInstalledArtifactStates()
        emitDownloadProgress()
        return statusPayload()
    }

    // MARK: - Live Follow-Along Session

    private func requestMicPermission() async -> Bool {
        if #available(iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: return true
            case .denied: return false
            case .undetermined:
                return await withCheckedContinuation { cont in
                    AVAudioApplication.requestRecordPermission { granted in
                        cont.resume(returning: granted)
                    }
                }
            @unknown default: return false
            }
        } else {
            switch AVAudioSession.sharedInstance().recordPermission {
            case .granted: return true
            case .denied: return false
            case .undetermined:
                return await withCheckedContinuation { cont in
                    AVAudioSession.sharedInstance().requestRecordPermission { granted in
                        cont.resume(returning: granted)
                    }
                }
            @unknown default: return false
            }
        }
    }

    func startPageSession(
        pageNumber: Int,
        scriptRaw: String?,
        rewayahRaw: String?
    ) async -> [String: Any] {
        stopSession()
        refreshInstalledArtifactStates()

        let coreReady = stateLock.withLock {
            TilawaArtifact.coreArtifacts.allSatisfy { artifactStates[$0]?.status == "ready" }
        }
        guard coreReady else {
            emitState(phase: "models_missing", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: "Download the on-device Tilawa v2.1 model first.")
            return [
                "started": false,
                "pageNumber": pageNumber,
                "totalWords": 0,
                "error": "models_missing",
            ]
        }

        guard BayaanOrtSessionManager.isAvailable else {
            emitState(phase: "error", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: "ONNX Runtime is unavailable on this device.")
            return [
                "started": false,
                "pageNumber": pageNumber,
                "totalWords": 0,
                "error": "ort_unavailable",
            ]
        }

        let granted = await requestMicPermission()
        guard granted else {
            emitState(phase: "permission_denied", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: "Microphone permission is required for recitation follow-along.")
            return [
                "started": false,
                "pageNumber": pageNumber,
                "totalWords": 0,
                "error": "permission_denied",
            ]
        }

        let script = BayaanCoreEngineHost.parseScript(scriptRaw)
        let rewayah = BayaanCoreEngineHost.parseRewayah(rewayahRaw)
        let page = UInt16(max(1, min(script == .indoPak ? 610 : 604, pageNumber)))

        guard let bounds = BayaanCoreEngineHost.shared.pageVerseBounds(
            pageNumber: page,
            script: script,
            rewayah: rewayah
        ) else {
            emitState(phase: "error", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: "Unable to resolve verses for page \(pageNumber).")
            return [
                "started": false,
                "pageNumber": pageNumber,
                "totalWords": 0,
                "error": "page_bounds_missing",
            ]
        }

        emitState(phase: "starting", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: nil)

        let modelURL = fileURL(for: .tilawaV2Full)
        let refURL = fileURL(for: .tilawaV2Reference)
        let judgeURL = fileURL(for: .secondLookJudge)
        let hasJudge = verifyFile(at: judgeURL, artifact: .secondLookJudge, checkHash: false)

        let initResult: Result<[FfiHifzWordState], Error> = await withCheckedContinuation { cont in
            inferenceQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: .failure(NSError(domain: "BayaanTilawa", code: -1)))
                    return
                }
                do {
                    if self.hifzEngine == nil {
                        self.hifzEngine = try FfiHifzEngine.newFromRefJson(path: refURL.path)
                    }
                    if !self.ortManager.isTilawaLoaded {
                        let loaded = self.ortManager.loadTilawa(
                            atPath: modelURL.path,
                            intraOpThreads: 2,
                            useCoreML: true
                        )
                        guard loaded else {
                            throw NSError(domain: "BayaanTilawa", code: -3, userInfo: [NSLocalizedDescriptionKey: "Failed to initialize Tilawa ONNX session."])
                        }
                    } else {
                        self.ortManager.resetTilawaStates()
                    }
                    if hasJudge && !self.ortManager.isJudgeLoaded {
                        _ = self.ortManager.loadJudge(atPath: judgeURL.path, intraOpThreads: 1, useCoreML: true)
                    }

                    guard let engine = self.hifzEngine else {
                        throw NSError(domain: "BayaanTilawa", code: -4, userInfo: [NSLocalizedDescriptionKey: "Rust Hifz engine unavailable."])
                    }
                    let cfg = FfiHifzPipelineConfig(
                        mode: .progressiveReveal,
                        enableSecondLook: self.ortManager.isJudgeLoaded,
                        hintAfterMs: 4000
                    )
                    let words = try engine.startSessionRange(
                        fromSurah: bounds.fromSurah,
                        fromAyah: bounds.fromAyah,
                        toSurah: bounds.toSurah,
                        toAyah: bounds.toAyah,
                        config: cfg
                    )
                    cont.resume(returning: .success(words))
                } catch {
                    cont.resume(returning: .failure(error))
                }
            }
        }

        switch initResult {
        case let .failure(error):
            emitState(phase: "error", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: error.localizedDescription)
            return [
                "started": false,
                "pageNumber": pageNumber,
                "totalWords": 0,
                "error": error.localizedDescription,
            ]

        case let .success(initialWords):
            var initialMap: [String: String] = [:]
            initialMap.reserveCapacity(initialWords.count)
            for w in initialWords {
                let key = Self.wordKey(surah: w.surah, ayah: w.ayah, wordInAyahZeroBased: w.wordInAyah)
                initialMap[key] = Self.statusString(w.status)
            }

            stateLock.withLock {
                activePageNumber = pageNumber
                isSessionActive = true
                isSessionHeld = false
                wordStatusMap = initialMap
                totalWordsInSession = initialWords.count
                revealedWordsCount = 0
                mistakeCount = 0
                currentVerseKey = "\(bounds.fromSurah):\(bounds.fromAyah)"
            }

            do {
                try startAudioTap()
            } catch {
                stopSession()
                emitState(phase: "error", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: error.localizedDescription)
                return [
                    "started": false,
                    "pageNumber": pageNumber,
                    "totalWords": 0,
                    "error": error.localizedDescription,
                ]
            }

            emitWordUpdates(completedPage: false)
            emitState(phase: "listening", isListening: true, micLevel: 0, isSpeech: false, completedPage: false, error: nil)

            return [
                "started": true,
                "pageNumber": pageNumber,
                "totalWords": initialWords.count,
                "fromVerse": "\(bounds.fromSurah):\(bounds.fromAyah)",
                "toVerse": "\(bounds.toSurah):\(bounds.toAyah)",
            ]
        }
    }

    func stopSession() {
        stopAudioTap()
        let wasActive = stateLock.withLock { () -> Bool in
            let prev = isSessionActive
            isSessionActive = false
            isSessionHeld = false
            wordStatusMap = [:]
            totalWordsInSession = 0
            revealedWordsCount = 0
            mistakeCount = 0
            currentVerseKey = nil
            return prev
        }
        inferenceQueue.async { [weak self] in
            guard let self else { return }
            _ = try? self.hifzEngine?.finishSession()
            self.ortManager.resetTilawaStates()
        }
        if wasActive {
            emitWordUpdates(completedPage: false)
            emitState(phase: "idle", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: nil)
        }
    }

    /// Temporarily pauses PCM feeding while a mistake/practice sheet is active without tearing down the mic stream.
    func holdSession() {
        stateLock.withLock {
            isSessionHeld = true
        }
        emitState(phase: "held", isListening: false, micLevel: 0, isSpeech: false, completedPage: false, error: nil)
    }

    /// Resumes PCM feeding after a sheet dismisses.
    func releaseSession() {
        let active = stateLock.withLock { () -> Bool in
            isSessionHeld = false
            return isSessionActive
        }
        if active {
            emitState(phase: "listening", isListening: true, micLevel: 0, isSpeech: false, completedPage: false, error: nil)
        }
    }

    func setMistakeHapticsEnabled(_ enabled: Bool) {
        stateLock.withLock {
            mistakeHapticsEnabled = enabled
        }
    }

    // MARK: - Native V1Engine Bridge (for Bayaan RecitationTrackingService)

    /// Loads Rust `FfiHifzEngine` + ObjC++ `BayaanOrtSessionManager` (CoreML EP) using the
    /// exact model/reference files already managed by `services/recitation/v1/assets.ts`.
    func loadNativeV1Engine(
        modelPath: String,
        refPath: String,
        judgePath: String?
    ) async -> [String: Any] {
        let cleanModel = modelPath.hasPrefix("file://") ? String(modelPath.dropFirst(7)) : modelPath
        let cleanRef = refPath.hasPrefix("file://") ? String(refPath.dropFirst(7)) : refPath
        let cleanJudge = judgePath.map { $0.hasPrefix("file://") ? String($0.dropFirst(7)) : $0 }

        return await withCheckedContinuation { cont in
            inferenceQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: ["loaded": false, "error": "host_deallocated"])
                    return
                }
                let t0 = CFAbsoluteTimeGetCurrent()
                do {
                    self.hifzEngine = try FfiHifzEngine.newFromRefJson(path: cleanRef)
                    let ok = self.ortManager.loadTilawa(
                        atPath: cleanModel,
                        intraOpThreads: 2,
                        useCoreML: true
                    )
                    guard ok else {
                        throw NSError(
                            domain: "BayaanTilawa",
                            code: -10,
                            userInfo: [NSLocalizedDescriptionKey: "Failed to load native Tilawa ONNX session."]
                        )
                    }
                    var judgeLoaded = false
                    if let jPath = cleanJudge, !jPath.isEmpty, FileManager.default.fileExists(atPath: jPath) {
                        judgeLoaded = self.ortManager.loadJudge(atPath: jPath, intraOpThreads: 1, useCoreML: true)
                    }

                    // Parse ayah word counts from ref-v3.json off the JS thread so Hermes never parses 8.5 MB JSON
                    var wordCounts: [String: Int] = [:]
                    if let data = try? Data(contentsOf: URL(fileURLWithPath: cleanRef)),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let ayahs = obj["ayahs"] as? [[String: Any]] {
                        wordCounts.reserveCapacity(ayahs.count)
                        for a in ayahs {
                            if let s = a["s"] as? Int,
                               let ay = a["a"] as? Int,
                               let words = a["w"] as? [Any] {
                                wordCounts["\(s):\(ay)"] = words.count
                            }
                        }
                    }

                    let elapsedMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0
                    NSLog(
                        "[BayaanCorePerf] Native Rust+ORT Tilawa v2.1 loaded in %.1fms (coreML=true, judge=%@, ayahs=%d)",
                        elapsedMs,
                        judgeLoaded ? "true" : "false",
                        wordCounts.count
                    )
                    cont.resume(returning: [
                        "loaded": true,
                        "loadMs": elapsedMs,
                        "judgeLoaded": judgeLoaded,
                        "wordCounts": wordCounts,
                    ])
                } catch {
                    cont.resume(returning: [
                        "loaded": false,
                        "error": error.localizedDescription,
                    ])
                }
            }
        }
    }

    /// Starts (or resets) a Rust `FfiHifzEngine` tracking range for Follow-Along.
    func startNativeV1Range(
        fromSurah: Int,
        fromAyah: Int,
        toSurah: Int,
        toAyah: Int
    ) async -> [String: Any] {
        await withCheckedContinuation { cont in
            inferenceQueue.async { [weak self] in
                guard let self, let engine = self.hifzEngine else {
                    cont.resume(returning: ["started": false, "totalWords": 0])
                    return
                }
                self.ortManager.resetTilawaStates()
                let cfg = FfiHifzPipelineConfig(
                    mode: .progressiveReveal,
                    enableSecondLook: self.ortManager.isJudgeLoaded,
                    hintAfterMs: 4000
                )
                do {
                    let words = try engine.startSessionRange(
                        fromSurah: UInt16(max(1, min(114, fromSurah))),
                        fromAyah: UInt16(max(1, fromAyah)),
                        toSurah: UInt16(max(1, min(114, toSurah))),
                        toAyah: UInt16(max(1, toAyah)),
                        config: cfg
                    )
                    cont.resume(returning: [
                        "started": true,
                        "totalWords": words.count,
                    ])
                } catch {
                    cont.resume(returning: [
                        "started": false,
                        "totalWords": 0,
                        "error": error.localizedDescription,
                    ])
                }
            }
        }
    }

    /// Feeds a 16 kHz mono Int16 PCM chunk (base64 encoded) through Rust fbank + ObjC++ ORT
    /// + Rust CTC aligner + optional second-look judge, returning word updates off the JS thread.
    func feedNativeV1PcmBase64(_ pcmBase64: String) async -> [String: Any] {
        guard let data = Data(base64Encoded: pcmBase64), data.count >= 2 else {
            return ["updates": [], "ortMs": 0.0]
        }
        let sampleCount = data.count / MemoryLayout<Int16>.size
        let samples: [Int16] = data.withUnsafeBytes { raw in
            Array(raw.bindMemory(to: Int16.self).prefix(sampleCount))
        }
        return await withCheckedContinuation { cont in
            inferenceQueue.async { [weak self] in
                guard let self, let engine = self.hifzEngine else {
                    cont.resume(returning: ["updates": [], "ortMs": 0.0])
                    return
                }
                var allUpdates: [FfiHifzWordState] = []
                var ortMs: Double = 0.0

                if let step = try? engine.feedPcmChunk(pcmI16: samples) {
                    if !step.wordUpdates.isEmpty {
                        allUpdates.append(contentsOf: step.wordUpdates)
                    }
                    if step.windowCount > 0, self.ortManager.isTilawaLoaded {
                        let ortT0 = CFAbsoluteTimeGetCurrent()
                        let winCount = Int(step.windowCount)
                        let ortResult: BayaanOrtTilawaResult? = step.fbankWindows.withUnsafeBufferPointer { buf in
                            guard let base = buf.baseAddress else { return nil }
                            return self.ortManager.runTilawaWindows(base, windowCount: winCount)
                        }
                        ortMs += (CFAbsoluteTimeGetCurrent() - ortT0) * 1000.0
                        if let ortResult {
                            let floatCount = ortResult.logProbsData.count / MemoryLayout<Float>.size
                            let logits: [Float] = ortResult.logProbsData.withUnsafeBytes { raw in
                                Array(raw.bindMemory(to: Float.self).prefix(floatCount))
                            }
                            let frames = UInt32(max(1, ortResult.frames))
                            if let diff = try? engine.feedCtcLogits(logits: logits, frames: frames, vocab: 38) {
                                if !diff.wordUpdates.isEmpty {
                                    allUpdates.append(contentsOf: diff.wordUpdates)
                                }
                                for req in diff.judgeRequests {
                                    allUpdates.append(contentsOf: self.runJudgeForV1(req, engine: engine))
                                }
                            }
                        }
                    }
                    for req in step.judgeRequests {
                        allUpdates.append(contentsOf: self.runJudgeForV1(req, engine: engine))
                    }
                }

                let mapped: [[String: Any]] = allUpdates.map { w in
                    [
                        "surah": Int(w.surah),
                        "ayah": Int(w.ayah),
                        "wordInAyah": Int(w.wordInAyah),
                        "status": Self.statusString(w.status),
                    ]
                }
                cont.resume(returning: [
                    "updates": mapped,
                    "ortMs": ortMs,
                ])
            }
        }
    }

    private func runJudgeForV1(_ req: FfiHifzJudgeRequest, engine: FfiHifzEngine) -> [FfiHifzWordState] {
        if ortManager.isJudgeLoaded && req.fbankFrames > 0 {
            let data: Data? = req.fbankFeatures.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return nil }
                return ortManager.runJudgeFeatures(base, frames: Int(req.fbankFrames))
            }
            if let data {
                let count = data.count / MemoryLayout<Float>.size
                let logProbs: [Float] = data.withUnsafeBytes { raw in
                    Array(raw.bindMemory(to: Float.self).prefix(count))
                }
                let outFrames = UInt32(max(1, count / 31))
                if let diff = try? engine.submitJudgeLogits(wordIndex: req.wordIndex, logProbs: logProbs, frames: outFrames) {
                    return diff.wordUpdates
                }
            }
        }
        return (try? engine.judgeFailOpen(wordIndex: req.wordIndex))?.wordUpdates ?? []
    }

    /// Flushes the tail of the current Rust `FfiHifzEngine` session.
    func finishNativeV1Range() async -> [[String: Any]] {
        await withCheckedContinuation { cont in
            inferenceQueue.async { [weak self] in
                guard let self else {
                    cont.resume(returning: [])
                    return
                }
                let finalWords = (try? self.hifzEngine?.finishSession())?.wordUpdates ?? []
                self.ortManager.resetTilawaStates()
                let mapped: [[String: Any]] = finalWords.map { w in
                    [
                        "surah": Int(w.surah),
                        "ayah": Int(w.ayah),
                        "wordInAyah": Int(w.wordInAyah),
                        "status": Self.statusString(w.status),
                    ]
                }
                cont.resume(returning: mapped)
            }
        }
    }

    /// Releases the native Rust `FfiHifzEngine` and resets ORT states on unload/memory warning.
    func unloadNativeV1Engine() async {
        await withCheckedContinuation { cont in
            inferenceQueue.async { [weak self] in
                guard let self else {
                    cont.resume()
                    return
                }
                _ = try? self.hifzEngine?.finishSession()
                self.hifzEngine = nil
                self.ortManager.resetTilawaStates()
                cont.resume()
            }
        }
    }

    // MARK: - 16 kHz Mono Int16 PCM Capture & Inference Loop

    private func startAudioTap() throws {
        stopAudioTap()

        let session = AVAudioSession.sharedInstance()
        // Use .default mode (NOT .measurement) so iOS hardware AGC stays active for quiet recitation,
        // and allow haptics during recording so mistake warning buzzes work cleanly.
        try session.setCategory(
            .playAndRecord,
            mode: .default,
            options: [.defaultToSpeaker, .allowBluetoothHFP]
        )
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setPreferredSampleRate(16_000)
        try session.setPreferredIOBufferDuration(0.04)
        try session.setActive(true)

        let engine = AVAudioEngine()
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(domain: "BayaanTilawa", code: -5, userInfo: [NSLocalizedDescriptionKey: "Microphone input unavailable."])
        }

        guard let targetFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        ), let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw NSError(domain: "BayaanTilawa", code: -6, userInfo: [NSLocalizedDescriptionKey: "Unable to create 16 kHz PCM audio converter."])
        }

        let ratio = 16_000.0 / inputFormat.sampleRate
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            guard let self, buffer.frameLength > 0 else { return }
            let outCapacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 32
            guard let outBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
                return
            }

            var provided = false
            var convError: NSError?
            let status = converter.convert(to: outBuffer, error: &convError) { _, outStatus in
                if provided {
                    outStatus.pointee = .noDataNow
                    return nil
                }
                provided = true
                outStatus.pointee = .haveData
                return buffer
            }

            guard status != .error, convError == nil,
                  outBuffer.frameLength > 0,
                  let ptr = outBuffer.int16ChannelData?[0]
            else { return }

            let chunk = Array(UnsafeBufferPointer(start: ptr, count: Int(outBuffer.frameLength)))
            if !chunk.isEmpty {
                self.enqueuePcmChunk(chunk)
            }
        }

        engine.prepare()
        try engine.start()

        audioLock.withLock {
            self.audioEngine = engine
            self.interruptionObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.interruptionNotification,
                object: session,
                queue: nil
            ) { [weak self] note in
                if let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                   AVAudioSession.InterruptionType(rawValue: raw) == .began {
                    self?.stopSession()
                }
            }
            self.routeObserver = NotificationCenter.default.addObserver(
                forName: AVAudioSession.routeChangeNotification,
                object: session,
                queue: nil
            ) { [weak self] note in
                if let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                   AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable {
                    self?.stopSession()
                }
            }
        }
    }

    private func stopAudioTap() {
        let (eng, intObs, rteObs) = audioLock.withLock { () -> (AVAudioEngine?, NSObjectProtocol?, NSObjectProtocol?) in
            defer {
                audioEngine = nil
                interruptionObserver = nil
                routeObserver = nil
            }
            return (audioEngine, interruptionObserver, routeObserver)
        }
        if let intObs { NotificationCenter.default.removeObserver(intObs) }
        if let rteObs { NotificationCenter.default.removeObserver(rteObs) }
        if let eng {
            eng.inputNode.removeTap(onBus: 0)
            eng.stop()
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default)
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func enqueuePcmChunk(_ chunk: [Int16]) {
        inferenceQueue.async { [weak self] in
            guard let self else { return }
            let (active, held) = self.stateLock.withLock { (self.isSessionActive, self.isSessionHeld) }
            guard active, !held, let engine = self.hifzEngine else { return }

            guard let step = try? engine.feedPcmChunk(pcmI16: chunk) else { return }

            var anyWordChange = false
            if !step.wordUpdates.isEmpty {
                self.applyWordUpdates(step.wordUpdates)
                anyWordChange = true
            }

            if step.windowCount > 0, self.ortManager.isTilawaLoaded {
                let winCount = Int(step.windowCount)
                let ortResult: BayaanOrtTilawaResult? = step.fbankWindows.withUnsafeBufferPointer { buf in
                    guard let base = buf.baseAddress else { return nil }
                    return self.ortManager.runTilawaWindows(base, windowCount: winCount)
                }
                if let ortResult {
                    let floatCount = ortResult.logProbsData.count / MemoryLayout<Float>.size
                    let logits: [Float] = ortResult.logProbsData.withUnsafeBytes { raw in
                        Array(raw.bindMemory(to: Float.self).prefix(floatCount))
                    }
                    let frames = UInt32(max(1, ortResult.frames))
                    if let diff = try? engine.feedCtcLogits(logits: logits, frames: frames, vocab: 38) {
                        if !diff.wordUpdates.isEmpty {
                            self.applyWordUpdates(diff.wordUpdates)
                            anyWordChange = true
                        }
                        for judgeReq in diff.judgeRequests {
                            self.handleJudgeRequest(judgeReq, engine: engine, changed: &anyWordChange)
                        }
                    }
                }
            }

            for judgeReq in step.judgeRequests {
                self.handleJudgeRequest(judgeReq, engine: engine, changed: &anyWordChange)
            }

            let (completed, revealed, total) = self.stateLock.withLock { () -> (Bool, Int, Int) in
                let done = self.totalWordsInSession > 0 && self.revealedWordsCount >= self.totalWordsInSession
                return (done, self.revealedWordsCount, self.totalWordsInSession)
            }

            if anyWordChange {
                self.emitWordUpdates(completedPage: completed)
            }

            let now = Date().timeIntervalSinceReferenceDate
            if anyWordChange || completed || (now - self.lastLevelEmitTime >= 0.08) {
                self.lastLevelEmitTime = now
                self.emitState(
                    phase: completed ? "completed" : "listening",
                    isListening: !completed,
                    micLevel: Double(step.level),
                    isSpeech: step.isSpeech,
                    completedPage: completed,
                    error: nil
                )
            }

            if completed && total > 0 && revealed >= total {
                self.stopAudioTap()
                self.stateLock.withLock { self.isSessionActive = false }
            }
        }
    }

    private func handleJudgeRequest(_ req: FfiHifzJudgeRequest, engine: FfiHifzEngine, changed: inout Bool) {
        if ortManager.isJudgeLoaded && req.fbankFrames > 0 {
            let data: Data? = req.fbankFeatures.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else { return nil }
                return ortManager.runJudgeFeatures(base, frames: Int(req.fbankFrames))
            }
            if let data {
                let count = data.count / MemoryLayout<Float>.size
                let logProbs: [Float] = data.withUnsafeBytes { raw in
                    Array(raw.bindMemory(to: Float.self).prefix(count))
                }
                let outFrames = UInt32(max(1, count / 31))
                if let diff = try? engine.submitJudgeLogits(wordIndex: req.wordIndex, logProbs: logProbs, frames: outFrames) {
                    if !diff.wordUpdates.isEmpty {
                        applyWordUpdates(diff.wordUpdates)
                        changed = true
                    }
                    return
                }
            }
        }
        if let diff = try? engine.judgeFailOpen(wordIndex: req.wordIndex), !diff.wordUpdates.isEmpty {
            applyWordUpdates(diff.wordUpdates)
            changed = true
        }
    }

    private func applyWordUpdates(_ updates: [FfiHifzWordState]) {
        var shouldBuzzMistake = false
        stateLock.withLock {
            for w in updates {
                let key = Self.wordKey(surah: w.surah, ayah: w.ayah, wordInAyahZeroBased: w.wordInAyah)
                let prevStatus = wordStatusMap[key]
                let statusStr = Self.statusString(w.status)
                if mistakeHapticsEnabled,
                   (w.status == .mistake || w.status == .skipped),
                   prevStatus != "mistake" && prevStatus != "skipped" {
                    shouldBuzzMistake = true
                }
                wordStatusMap[key] = statusStr
                if w.status == .current {
                    currentVerseKey = "\(w.surah):\(w.ayah)"
                }
            }
            var revealed = 0
            var mistakes = 0
            for val in wordStatusMap.values {
                if val == "revealed" || val == "skipped" {
                    revealed += 1
                } else if val == "mistake" {
                    mistakes += 1
                    revealed += 1
                }
            }
            revealedWordsCount = revealed
            mistakeCount = mistakes
        }
        if shouldBuzzMistake {
            DispatchQueue.main.async {
                let gen = UINotificationFeedbackGenerator()
                gen.prepare()
                gen.notificationOccurred(.warning)
            }
        }
    }

    private func emitWordUpdates(completedPage: Bool) {
        let payload: [String: Any] = stateLock.withLock {
            var dict: [String: Any] = [
                "pageNumber": activePageNumber,
                "wordStatuses": wordStatusMap,
                "revealedCount": revealedWordsCount,
                "totalWords": totalWordsInSession,
                "mistakeCount": mistakeCount,
                "completedPage": completedPage,
            ]
            if let vk = currentVerseKey {
                dict["currentVerseKey"] = vk
            }
            return dict
        }
        DispatchQueue.main.async { [weak self] in
            self?.onWordUpdatesEvent?(payload)
        }
    }

    private func emitState(
        phase: String,
        isListening: Bool,
        micLevel: Double,
        isSpeech: Bool,
        completedPage: Bool,
        error: String?
    ) {
        let payload: [String: Any] = stateLock.withLock {
            var dict: [String: Any] = [
                "phase": phase,
                "isListening": isListening,
                "micLevel": micLevel,
                "isSpeech": isSpeech,
                "pageNumber": activePageNumber,
                "revealedCount": revealedWordsCount,
                "totalWords": totalWordsInSession,
                "mistakeCount": mistakeCount,
                "completedPage": completedPage,
            ]
            if let vk = currentVerseKey {
                dict["currentVerseKey"] = vk
            }
            if let error {
                dict["error"] = error
            }
            return dict
        }
        DispatchQueue.main.async { [weak self] in
            self?.onStateEvent?(payload)
        }
    }

    /// Converts Rust `bayaan-hifz` 0-based `wordInAyah` to 1-based Mushaf `FfiShapedWordRun.position`.
    private static func wordKey(surah: UInt16, ayah: UInt16, wordInAyahZeroBased: UInt16) -> String {
        "\(surah):\(ayah):\(Int(wordInAyahZeroBased) + 1)"
    }

    private static func statusString(_ status: FfiHifzWordStatus) -> String {
        switch status {
        case .pending: return "pending"
        case .revealed: return "revealed"
        case .current: return "current"
        case .mistake: return "mistake"
        case .skipped: return "skipped"
        }
    }
}
