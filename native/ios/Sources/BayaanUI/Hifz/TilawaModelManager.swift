import BayaanCoreModels
import CryptoKit
import Foundation
import Observation

public enum ArtifactStatus: String, Codable, Sendable {
    case notDownloaded
    case downloading
    case verifying
    case ready
    case error
}

public struct ArtifactProgress: Hashable, Sendable, Identifiable {
    public var id: String { artifact.id }
    public let artifact: HifzModelArtifact
    public var status: ArtifactStatus
    public var bytesDownloaded: Int64
    public var totalBytes: Int64
    public var errorMessage: String?

    public var fraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(max(Double(bytesDownloaded) / Double(totalBytes), 0), 1)
    }

    public init(
        artifact: HifzModelArtifact,
        status: ArtifactStatus,
        bytesDownloaded: Int64 = 0,
        totalBytes: Int64? = nil,
        errorMessage: String? = nil
    ) {
        self.artifact = artifact
        self.status = status
        self.bytesDownloaded = bytesDownloaded
        self.totalBytes = totalBytes ?? artifact.expectedBytes
        self.errorMessage = errorMessage
    }
}

public struct ModelManagerState: Equatable, Sendable {
    public var artifacts: [HifzModelArtifact: ArtifactProgress]
    public var isDownloading: Bool
    public var activeArtifact: HifzModelArtifact?
    public var lastError: String?

    public var isCoreReady: Bool {
        HifzModelArtifact.coreArtifacts.allSatisfy { artifacts[$0]?.status == .ready }
    }

    public var isJudgeReady: Bool {
        artifacts[.secondLookJudge]?.status == .ready
    }

    /// True when the full Tilawa `v1` + `secondLook` offline bundle (112 MB) is verified on disk.
    public var isV1BundleReady: Bool {
        isCoreReady && isJudgeReady
    }

    /// True when the device-tiered Tilawa v5 bundle (`ref-v3` 2.5.1 + `v3-{full|lite}` + V5 verifier)
    /// is verified on disk (79 MB full / 36 MB lite; no legacy `secondLook` required).
    public func isV5BundleReady(for tier: TilawaV5Tier = TilawaV5Tier.resolve()) -> Bool {
        HifzModelArtifact.v5BundleArtifacts(for: tier).allSatisfy { artifacts[$0]?.status == .ready }
    }

    public var isV5Ready: Bool {
        isV5BundleReady(for: TilawaV5Tier.resolve())
    }

    /// Overall download fraction across the Tilawa v5 bundle for `tier`.
    public func v5OverallFraction(for tier: TilawaV5Tier = TilawaV5Tier.resolve()) -> Double {
        let targets = HifzModelArtifact.v5BundleArtifacts(for: tier)
        let total = targets.reduce(Int64(0)) { $0 + $1.expectedBytes }
        guard total > 0 else { return 0 }
        let done = targets.reduce(Int64(0)) { acc, art in
            guard let item = artifacts[art] else { return acc }
            return acc + (item.status == .ready ? item.totalBytes : item.bytesDownloaded)
        }
        return min(max(Double(done) / Double(total), 0), 1)
    }

    public var installedBytes: Int64 {
        artifacts.values
            .filter { $0.status == .ready }
            .reduce(0) { $0 + $1.totalBytes }
    }

    public var overallFraction: Double {
        let total = artifacts.values.reduce(Int64(0)) { $0 + $1.totalBytes }
        guard total > 0 else { return 0 }
        let done = artifacts.values.reduce(Int64(0)) { acc, item in
            acc + (item.status == .ready ? item.totalBytes : item.bytesDownloaded)
        }
        return min(max(Double(done) / Double(total), 0), 1)
    }

    public init(
        artifacts: [HifzModelArtifact: ArtifactProgress] = [:],
        isDownloading: Bool = false,
        activeArtifact: HifzModelArtifact? = nil,
        lastError: String? = nil
    ) {
        self.artifacts = artifacts
        self.isDownloading = isDownloading
        self.activeArtifact = activeArtifact
        self.lastError = lastError
    }
}

public enum ModelIntegrityResult: Equatable, Sendable {
    case valid
    case missing
    case sizeMismatch(actualBytes: Int64, expectedBytes: Int64)
    case hashMismatch(actualSha256: String, expectedSha256: String)
}

/// Streaming 64 KB-chunk SHA-256 & byte-length verifier safe on 2 GB RAM devices.
public enum ModelVerifier {
    private static let chunkBytes = 64 * 1024

    public static func sha256Hex(fileURL: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: fileURL)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: chunkBytes) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256Hex(data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    public static func verify(fileURL: URL, artifact: HifzModelArtifact) -> ModelIntegrityResult {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir), !isDir.boolValue else {
            return .missing
        }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
              let sizeNum = attrs[.size] as? NSNumber
        else {
            return .missing
        }
        let actualSize = sizeNum.int64Value
        if actualSize != artifact.expectedBytes {
            return .sizeMismatch(actualBytes: actualSize, expectedBytes: artifact.expectedBytes)
        }
        guard let expectedHash = artifact.sha256Hex else {
            return .valid
        }
        guard let actualHash = try? sha256Hex(fileURL: fileURL) else {
            return .missing
        }
        if actualHash.caseInsensitiveCompare(expectedHash) == .orderedSame {
            return .valid
        }
        return .hashMismatch(actualSha256: actualHash, expectedSha256: expectedHash)
    }
}

public protocol ArtifactDownloading: Sendable {
    func download(
        from remoteURL: URL,
        to destinationPartURL: URL,
        expectedBytes: Int64,
        onProgress: @escaping @Sendable (_ downloaded: Int64, _ total: Int64) -> Void
    ) async throws
}

public enum TilawaDownloadError: Error, LocalizedError, Sendable {
    case missingURL
    case httpStatus(Int)
    case sizeExceeded(actual: Int64, expected: Int64)
    case verificationFailed(ModelIntegrityResult)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .missingURL:
            return "Download URL missing for model artifact."
        case let .httpStatus(code):
            return "Download failed with HTTP \(code)."
        case let .sizeExceeded(actual, expected):
            return "Download size (\(actual)) exceeded expected \(expected) bytes."
        case let .verificationFailed(result):
            switch result {
            case .valid: return nil
            case .missing: return "Downloaded model file missing on disk."
            case let .sizeMismatch(actual, expected):
                return "Size mismatch: got \(actual) bytes, expected \(expected)."
            case let .hashMismatch(actual, expected):
                return "SHA-256 mismatch: got \(actual.prefix(12))..., expected \(expected.prefix(12))..."
            }
        case .cancelled:
            return "Download cancelled."
        }
    }
}

/// Thin Swift orchestrator over M1's Rust `downloads.rs` + `BayaanDownloadExecutor` managing:
/// - `Documents/recitation/v1/ref-v3.json` (8.5 MB, SHA-256 verified)
/// - `Documents/recitation/v1/tilawa-v2-full-c16-l128-int8-1.onnx` (67.8 MB, SHA-256 verified)
/// - `Documents/recitation/quran-asr-small.int8.onnx` (36.1 MB, SHA-256 + exact byte size verified)
///
/// Marks the recitation model directory with `isExcludedFromBackup = true` so 112 MB of
/// reproducible offline ONNX weights never bloat iCloud backups.
@MainActor
@Observable
public final class TilawaModelManager {
    public let documentsDirectory: URL
    public let modelsDirectory: URL
    public let v5Tier: TilawaV5Tier
    private let downloadExecutor: BayaanDownloadExecutor?
    private let engine: (any BayaanEngineProtocol)?
    private let customDownloader: (any ArtifactDownloading)?
    private let bundledAssetsRoot: URL?

    public private(set) var state: ModelManagerState
    private var activeTaskIds: [String] = []
    private var activeDownloadTask: Task<Result<Void, Error>, Never>?
    private var activeDownloadIncludesJudge: Bool = false
    private var activeDownloadGeneration: UInt64 = 0

    /// Production initializer wired to M1's Rust `BayaanEngineProtocol` + `BayaanDownloadExecutor`.
    public init(
        engine: (any BayaanEngineProtocol)? = nil,
        downloadExecutor: BayaanDownloadExecutor? = nil,
        documentsDirectory: URL? = nil,
        modelsDirectory: URL? = nil,
        downloader: (any ArtifactDownloading)? = nil,
        bundledAssetsRoot: URL? = nil,
        v5Tier: TilawaV5Tier = TilawaV5Tier.resolve()
    ) {
        self.v5Tier = v5Tier
        let fm = FileManager.default
        if let modelsDirectory {
            self.modelsDirectory = modelsDirectory
            self.documentsDirectory = documentsDirectory ?? modelsDirectory.deletingLastPathComponent()
        } else {
            let docs = documentsDirectory
                ?? downloadExecutor?.documentsDirectory
                ?? fm.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? fm.temporaryDirectory
            self.documentsDirectory = docs
            self.modelsDirectory = docs.appendingPathComponent("recitation", isDirectory: true)
        }
        self.engine = engine ?? downloadExecutor?.engine
        self.downloadExecutor = downloadExecutor
        self.customDownloader = downloader
        self.bundledAssetsRoot = bundledAssetsRoot
        self.state = ModelManagerState()
        self.state = scanDiskState()
    }

    public static func defaultDocumentsDirectory() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }

    public static func defaultModelsDirectory() -> URL {
        defaultDocumentsDirectory().appendingPathComponent("recitation", isDirectory: true)
    }

    /// Resolves the canonical local file URL for `artifact` using Rust's `downloadPlanTilawaV1Bundle`
    /// when an engine is wired, or matching `Documents/recitation/...` relative paths directly.
    public func fileURL(for artifact: HifzModelArtifact) -> URL {
        if let spec = rustSpec(for: artifact) {
            return URL(fileURLWithPath: spec.finalPath)
        }
        return modelsDirectory.appendingPathComponent(artifact.pathInsideRecitationDir, isDirectory: false)
    }

    private func partFileURL(for artifact: HifzModelArtifact) -> URL {
        if let spec = rustSpec(for: artifact) {
            return URL(fileURLWithPath: spec.partPath)
        }
        let final = fileURL(for: artifact)
        return URL(fileURLWithPath: "\(final.path).part")
    }

    private func rustSpec(for artifact: HifzModelArtifact) -> DownloadSpecModel? {
        guard let engine else { return nil }
        switch artifact {
        case .tilawaV5Reference, .tilawaV3Full, .tilawaV3Lite, .tilawaV5Verifier:
            let fullTier = artifact == .tilawaV3Lite ? false : v5Tier.isFullTier
            let plan = engine.downloadPlanTilawaV5Bundle(docsDir: documentsDirectory.path, fullTier: fullTier)
            return plan.specs.first(where: { $0.taskId == artifact.rawValue })
        case .tilawaV2Reference, .tilawaV2Full, .secondLookJudge:
            let plan = engine.downloadPlanTilawaV1Bundle(docsDir: documentsDirectory.path, includeSecondLook: true)
            return plan.specs.first(where: { $0.taskId == artifact.rawValue })
        }
    }

    /// Returns `true` when any required Tilawa v5 artifact for this device's RAM tier is missing or corrupt.
    public func needsV5Download() -> Bool {
        !refresh().isV5BundleReady(for: v5Tier)
    }

    /// Returns `true` when any required offline artifact is missing or corrupt on disk.
    public func needsDownload(includeSecondLook: Bool = true) -> Bool {
        let current = refresh()
        return includeSecondLook ? !current.isV1BundleReady : !current.isCoreReady
    }

    @discardableResult
    public func refresh() -> ModelManagerState {
        let next = scanDiskState()
        state = next
        return next
    }

    /// Sets `isExcludedFromBackup = true` on `Documents/recitation/` and `Documents/recitation/v1/`
    /// so downloaded ONNX models never consume user iCloud Backup storage.
    @discardableResult
    public func ensureBackupExcludedDirectories() throws -> URL {
        let fm = FileManager.default
        let v1Dir = modelsDirectory.appendingPathComponent("v1", isDirectory: true)
        try fm.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        try fm.createDirectory(at: v1Dir, withIntermediateDirectories: true)

        var recDir = modelsDirectory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? recDir.setResourceValues(values)

        var v1Mutable = v1Dir
        try? v1Mutable.setResourceValues(values)
        return modelsDirectory
    }

    /// Cancels any active Tilawa model downloads cleanly via `BayaanDownloadExecutor` and Swift Task cancellation.
    public func cancelDownload() {
        activeDownloadGeneration &+= 1
        activeDownloadTask?.cancel()
        activeDownloadTask = nil
        activeDownloadIncludesJudge = false
        if let executor = downloadExecutor {
            for taskId in activeTaskIds {
                executor.cancel(taskId: taskId)
            }
        }
        activeTaskIds.removeAll()
        state.isDownloading = false
        state.activeArtifact = nil
        _ = refresh()
    }

    /// Downloads, verifies SHA-256 + byte length, and atomically installs the device-tiered
    /// Tilawa v5 offline bundle (`ref-v3.json` 2.5.1 + `tilawa-v3-{full|lite}` + V5 word verifier;
    /// 79 MB full / 36 MB lite; zero `secondLook` download). Cleans up legacy v2 model automatically.
    public func ensureV5Models() async -> Result<Void, Error> {
        if let existingTask = activeDownloadTask {
            return await existingTask.value
        }

        let targets = HifzModelArtifact.v5BundleArtifacts(for: v5Tier)

        do {
            _ = try ensureBackupExcludedDirectories()
        } catch {
            state.lastError = error.localizedDescription
            return .failure(error)
        }

        let disk = refresh()
        if disk.isV5BundleReady(for: v5Tier) {
            return .success(())
        }

        state.isDownloading = true
        state.lastError = nil
        activeDownloadGeneration &+= 1
        let myGen = activeDownloadGeneration
        activeDownloadIncludesJudge = false

        let task = Task<Result<Void, Error>, Never> { @MainActor [weak self] in
            guard let self else { return .failure(CancellationError()) }
            let result: Result<Void, Error>
            if let executor = self.downloadExecutor, self.customDownloader == nil {
                let plan = executor.engine.downloadPlanTilawaV5Bundle(
                    docsDir: self.documentsDirectory.path,
                    fullTier: self.v5Tier.isFullTier
                )
                result = await self.downloadViaRustExecutorPlan(executor: executor, targets: targets, plan: plan)
            } else {
                result = await self.downloadSequentially(targets: targets)
            }
            if case .success = result {
                // Best-effort cleanup of superseded legacy v2 model file.
                try? FileManager.default.removeItem(at: self.fileURL(for: .tilawaV2Full))
                _ = self.refresh()
            }
            return result
        }
        activeDownloadTask = task
        let result = await task.value
        if activeDownloadGeneration == myGen {
            activeDownloadTask = nil
            activeDownloadIncludesJudge = false
            state.isDownloading = false
            state.activeArtifact = nil
        }
        return result
    }

    /// Downloads, verifies SHA-256 + byte length, and atomically installs required Tilawa `v1`
    /// (+ `secondLook` judge) models. Routes through M1's Rust `downloads.rs` + `BayaanDownloadExecutor`
    /// whenever available. Concurrent callers deduplicate onto any in-flight download task (`D3-18`).
    public func ensureModels(includeJudge: Bool = true) async -> Result<Void, Error> {
        if let existingTask = activeDownloadTask {
            let existingIncludedJudge = activeDownloadIncludesJudge
            let existingResult = await existingTask.value
            if !includeJudge || existingIncludedJudge {
                return existingResult
            }
            if case .failure = existingResult {
                return existingResult
            }
            // Existing download was core-only while caller also needs the judge model;
            // fall through to verify/download any remaining judge artifact.
        }

        let targets: [HifzModelArtifact] = includeJudge
            ? HifzModelArtifact.v1BundleArtifacts
            : HifzModelArtifact.coreArtifacts

        do {
            _ = try ensureBackupExcludedDirectories()
        } catch {
            state.lastError = error.localizedDescription
            return .failure(error)
        }

        // Fast-path: check if everything is already verified offline on disk.
        let disk = refresh()
        if includeJudge ? disk.isV1BundleReady : disk.isCoreReady {
            return .success(())
        }

        if let existingTask = activeDownloadTask {
            return await existingTask.value
        }

        state.isDownloading = true
        state.lastError = nil
        activeDownloadGeneration &+= 1
        let myGen = activeDownloadGeneration
        activeDownloadIncludesJudge = includeJudge

        let task = Task<Result<Void, Error>, Never> { @MainActor [weak self] in
            guard let self else { return .failure(CancellationError()) }
            if let executor = self.downloadExecutor, self.customDownloader == nil {
                return await self.downloadViaRustExecutor(executor: executor, targets: targets, includeJudge: includeJudge)
            } else {
                return await self.downloadSequentially(targets: targets)
            }
        }
        activeDownloadTask = task
        let result = await task.value
        if activeDownloadGeneration == myGen {
            activeDownloadTask = nil
            activeDownloadIncludesJudge = false
            state.isDownloading = false
            state.activeArtifact = nil
        }
        return result
    }

    /// Removes all downloaded Tilawa `v1` and `secondLook` files + `.part` files from disk.
    public func deleteDownloadedModels() {
        cancelDownload()
        let fm = FileManager.default
        for artifact in HifzModelArtifact.allCases {
            try? fm.removeItem(at: fileURL(for: artifact))
            try? fm.removeItem(at: partFileURL(for: artifact))
        }
        _ = refresh()
    }

    // MARK: - Bundled `secondLook` & Follower JSON Assets (`bayaan_data/data/`)

    public func loadBundledSecondLookAlternatives() -> String? {
        loadBundledText(relativePath: "data/secondLook/alternatives.json")
    }

    public func loadBundledV1Constants() -> String? {
        loadBundledText(relativePath: "data/v1/constants.json")
    }

    public func loadBundledFollowerConstantsNpl() -> String? {
        loadBundledText(relativePath: "data/followerConstants.npl.json")
    }

    private func loadBundledText(relativePath: String) -> String? {
        var candidates: [URL] = []
        if let root = bundledAssetsRoot {
            candidates.append(root.appendingPathComponent(relativePath))
        }
        if let bundleRoot = Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true) {
            candidates.append(bundleRoot.appendingPathComponent(relativePath))
        }
        for url in candidates {
            if let text = try? String(contentsOf: url, encoding: .utf8), !text.isEmpty {
                return text
            }
        }
        return nil
    }

    // MARK: - Rust Download Coordinator + `BayaanDownloadExecutor` Path

    private func downloadViaRustExecutor(
        executor: BayaanDownloadExecutor,
        targets: [HifzModelArtifact],
        includeJudge: Bool
    ) async -> Result<Void, Error> {
        let plan = executor.engine.downloadPlanTilawaV1Bundle(
            docsDir: documentsDirectory.path,
            includeSecondLook: includeJudge
        )
        return await downloadViaRustExecutorPlan(executor: executor, targets: targets, plan: plan)
    }

    private func downloadViaRustExecutorPlan(
        executor: BayaanDownloadExecutor,
        targets: [HifzModelArtifact],
        plan: DownloadPlanModel
    ) async -> Result<Void, Error> {

        // Filter to specs not yet valid on disk.
        var pendingSpecs: [(HifzModelArtifact, DownloadSpecModel)] = []
        for artifact in targets {
            if Task.isCancelled { return .failure(TilawaDownloadError.cancelled) }
            let targetURL = fileURL(for: artifact)
            let check = await Task.detached(priority: .utility) {
                ModelVerifier.verify(fileURL: targetURL, artifact: artifact)
            }.value
            if check == .valid {
                state.artifacts[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .ready,
                    bytesDownloaded: artifact.expectedBytes,
                    totalBytes: artifact.expectedBytes
                )
                continue
            }
            try? FileManager.default.removeItem(at: targetURL)
            if let spec = plan.specs.first(where: { $0.taskId == artifact.rawValue }) {
                pendingSpecs.append((artifact, spec))
            }
        }

        if pendingSpecs.isEmpty {
            return .success(())
        }

        activeTaskIds = pendingSpecs.map { $0.1.taskId }

        for (artifact, spec) in pendingSpecs {
            if Task.isCancelled {
                executor.cancel(taskId: spec.taskId)
                return .failure(TilawaDownloadError.cancelled)
            }
            state.activeArtifact = artifact
            state.artifacts[artifact] = ArtifactProgress(
                artifact: artifact,
                status: .downloading,
                bytesDownloaded: 0,
                totalBytes: artifact.expectedBytes
            )

            do {
                try executor.execute(spec: spec)
            } catch {
                state.artifacts[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .error,
                    bytesDownloaded: 0,
                    totalBytes: artifact.expectedBytes,
                    errorMessage: error.localizedDescription
                )
                state.lastError = error.localizedDescription
                return .failure(error)
            }

            // Observe Rust coordinator task status until terminal state.
            while true {
                if Task.isCancelled {
                    executor.cancel(taskId: spec.taskId)
                    return .failure(TilawaDownloadError.cancelled)
                }
                executor.refreshTasksFromEngine()
                if let status = executor.tasks[spec.taskId] {
                    switch status.state {
                    case .pending, .downloading:
                        state.artifacts[artifact] = ArtifactProgress(
                            artifact: artifact,
                            status: .downloading,
                            bytesDownloaded: Int64(status.bytesDone),
                            totalBytes: Int64(status.bytesTotal ?? UInt64(artifact.expectedBytes))
                        )
                    case .verifying:
                        state.artifacts[artifact] = ArtifactProgress(
                            artifact: artifact,
                            status: .verifying,
                            bytesDownloaded: artifact.expectedBytes,
                            totalBytes: artifact.expectedBytes
                        )
                    case .completed:
                        let verified = await Task.detached(priority: .userInitiated) {
                            ModelVerifier.verify(fileURL: URL(fileURLWithPath: spec.finalPath), artifact: artifact)
                        }.value
                        guard verified == .valid else {
                            try? FileManager.default.removeItem(atPath: spec.finalPath)
                            let err = TilawaDownloadError.verificationFailed(verified)
                            state.artifacts[artifact] = ArtifactProgress(
                                artifact: artifact,
                                status: .error,
                                bytesDownloaded: 0,
                                totalBytes: artifact.expectedBytes,
                                errorMessage: err.localizedDescription
                            )
                            state.lastError = err.localizedDescription
                            return .failure(err)
                        }
                        state.artifacts[artifact] = ArtifactProgress(
                            artifact: artifact,
                            status: .ready,
                            bytesDownloaded: artifact.expectedBytes,
                            totalBytes: artifact.expectedBytes
                        )
                        _ = try? ensureBackupExcludedDirectories()
                        break
                    case .failed:
                        let msg = status.errorMessage ?? "Download failed."
                        let err = TilawaDownloadError.verificationFailed(.missing)
                        state.artifacts[artifact] = ArtifactProgress(
                            artifact: artifact,
                            status: .error,
                            bytesDownloaded: 0,
                            totalBytes: artifact.expectedBytes,
                            errorMessage: msg
                        )
                        state.lastError = msg
                        return .failure(err)
                    case .cancelled:
                        return .failure(TilawaDownloadError.cancelled)
                    case .paused:
                        break
                    }
                    if status.state == .completed {
                        break
                    }
                }
                try? await Task.sleep(nanoseconds: 100_000_000)
            }
        }

        activeTaskIds.removeAll()
        return .success(())
    }

    // MARK: - Direct / Test-Injected Sequential Download Path

    private func downloadSequentially(targets: [HifzModelArtifact]) async -> Result<Void, Error> {
        let downloader: any ArtifactDownloading = customDownloader ?? DirectURLSessionArtifactDownloader()

        for artifact in targets {
            if Task.isCancelled {
                return .failure(TilawaDownloadError.cancelled)
            }
            let targetURL = fileURL(for: artifact)
            let partURL = partFileURL(for: artifact)

            let existingCheck = await Task.detached(priority: .utility) {
                ModelVerifier.verify(fileURL: targetURL, artifact: artifact)
            }.value
            if existingCheck == .valid {
                state.artifacts[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .ready,
                    bytesDownloaded: artifact.expectedBytes,
                    totalBytes: artifact.expectedBytes
                )
                continue
            }

            try? FileManager.default.removeItem(at: targetURL)
            guard let remoteURL = artifact.downloadURL else {
                return .failure(TilawaDownloadError.missingURL)
            }

            state.activeArtifact = artifact
            state.artifacts[artifact] = ArtifactProgress(
                artifact: artifact,
                status: .downloading,
                bytesDownloaded: 0,
                totalBytes: artifact.expectedBytes
            )

            do {
                try FileManager.default.createDirectory(
                    at: partURL.deletingLastPathComponent(),
                    withIntermediateDirectories: true
                )
                try await downloader.download(
                    from: remoteURL,
                    to: partURL,
                    expectedBytes: artifact.expectedBytes
                ) { [weak self] downloaded, total in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        self.state.artifacts[artifact] = ArtifactProgress(
                            artifact: artifact,
                            status: .downloading,
                            bytesDownloaded: downloaded,
                            totalBytes: total > 0 ? total : artifact.expectedBytes
                        )
                    }
                }

                state.artifacts[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .verifying,
                    bytesDownloaded: artifact.expectedBytes,
                    totalBytes: artifact.expectedBytes
                )

                let verified = await Task.detached(priority: .userInitiated) {
                    ModelVerifier.verify(fileURL: partURL, artifact: artifact)
                }.value

                guard verified == .valid else {
                    try? FileManager.default.removeItem(at: partURL)
                    let err = TilawaDownloadError.verificationFailed(verified)
                    state.artifacts[artifact] = ArtifactProgress(
                        artifact: artifact,
                        status: .error,
                        bytesDownloaded: 0,
                        totalBytes: artifact.expectedBytes,
                        errorMessage: err.localizedDescription
                    )
                    state.lastError = err.localizedDescription
                    return .failure(err)
                }

                let fm = FileManager.default
                try fm.createDirectory(at: targetURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: targetURL.path) {
                    try fm.removeItem(at: targetURL)
                }
                try fm.moveItem(at: partURL, to: targetURL)
                _ = try? ensureBackupExcludedDirectories()

                state.artifacts[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .ready,
                    bytesDownloaded: artifact.expectedBytes,
                    totalBytes: artifact.expectedBytes
                )
            } catch {
                state.artifacts[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .error,
                    bytesDownloaded: 0,
                    totalBytes: artifact.expectedBytes,
                    errorMessage: error.localizedDescription
                )
                state.lastError = error.localizedDescription
                return .failure(error)
            }
        }
        return .success(())
    }

    private func scanDiskState() -> ModelManagerState {
        var map: [HifzModelArtifact: ArtifactProgress] = [:]
        let fm = FileManager.default
        for artifact in HifzModelArtifact.allCases {
            let target = fileURL(for: artifact)
            let part = partFileURL(for: artifact)

            let targetSize = (try? fm.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value
            let partSize = (try? fm.attributesOfItem(atPath: part.path)[.size] as? NSNumber)?.int64Value

            if let targetSize, targetSize == artifact.expectedBytes {
                map[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .ready,
                    bytesDownloaded: artifact.expectedBytes,
                    totalBytes: artifact.expectedBytes
                )
            } else if let partSize, partSize > 0, partSize <= artifact.expectedBytes {
                map[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .notDownloaded,
                    bytesDownloaded: partSize,
                    totalBytes: artifact.expectedBytes
                )
            } else {
                map[artifact] = ArtifactProgress(
                    artifact: artifact,
                    status: .notDownloaded,
                    bytesDownloaded: 0,
                    totalBytes: artifact.expectedBytes
                )
            }
        }
        return ModelManagerState(
            artifacts: map,
            isDownloading: state.isDownloading,
            activeArtifact: state.activeArtifact,
            lastError: state.lastError
        )
    }
}

/// Fallback direct streaming `URLSession` downloader used only when `TilawaModelManager`
/// is constructed standalone without a `BayaanDownloadExecutor`.
private final class DirectURLSessionArtifactDownloader: ArtifactDownloading, @unchecked Sendable {
    func download(
        from remoteURL: URL,
        to destinationPartURL: URL,
        expectedBytes: Int64,
        onProgress: @escaping @Sendable (_ downloaded: Int64, _ total: Int64) -> Void
    ) async throws {
        let fm = FileManager.default
        try fm.createDirectory(at: destinationPartURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        var request = URLRequest(url: remoteURL)
        request.setValue("Bayaan-iOS/4.0", forHTTPHeaderField: "User-Agent")
        request.timeoutInterval = 120
        let (tempURL, response) = try await URLSession.shared.download(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            try? fm.removeItem(at: tempURL)
            throw TilawaDownloadError.httpStatus(http.statusCode)
        }
        if fm.fileExists(atPath: destinationPartURL.path) {
            try fm.removeItem(at: destinationPartURL)
        }
        try fm.moveItem(at: tempURL, to: destinationPartURL)
        onProgress(expectedBytes, expectedBytes)
    }
}
