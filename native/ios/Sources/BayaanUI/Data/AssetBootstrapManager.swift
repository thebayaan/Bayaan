import CryptoKit
import Foundation
import Observation

/// Integrity & progress state for extracting bundled `bayaan_data/` into Application Support.
public enum AssetBootstrapState: Equatable, Sendable {
    case idle
    case checking
    case extracting(progress: Double, currentFile: String)
    case ready(assetsDir: URL, report: AssetBootstrapReport)
    case failed(String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    public var progressFraction: Double {
        switch self {
        case .idle, .checking: return 0
        case .extracting(let progress, _): return min(1.0, max(0.0, progress))
        case .ready: return 1.0
        case .failed: return 0
        }
    }
}

public struct AssetBootstrapReport: Equatable, Codable, Sendable {
    public let bundleVersion: Int
    public let verifiedFiles: Int
    public let copiedFiles: Int
    public let totalBytes: UInt64
    public let extractedAtIso: String

    public init(
        bundleVersion: Int,
        verifiedFiles: Int,
        copiedFiles: Int,
        totalBytes: UInt64,
        extractedAtIso: String
    ) {
        self.bundleVersion = bundleVersion
        self.verifiedFiles = verifiedFiles
        self.copiedFiles = copiedFiles
        self.totalBytes = totalBytes
        self.extractedAtIso = extractedAtIso
    }
}

public struct AssetManifestEntry: Codable, Equatable, Sendable {
    public let path: String
    public let sha256: String
    public let size: UInt64?

    public init(path: String, sha256: String, size: UInt64? = nil) {
        self.path = path
        self.sha256 = sha256
        self.size = size
    }
}

public struct AssetManifest: Codable, Equatable, Sendable {
    public let bundleVersion: Int
    public let profile: String?
    public let files: [AssetManifestEntry]

    public init(bundleVersion: Int, profile: String? = nil, files: [AssetManifestEntry]) {
        self.bundleVersion = bundleVersion
        self.profile = profile
        self.files = files
    }
}

public enum AssetBootstrapError: Error, LocalizedError, Equatable {
    case missingBundledAssets(URL)
    case checksumMismatch(file: String, expected: String, actual: String)
    case manifestDecodeFailed(String)
    case atomicSwapFailed(String)

    public var errorDescription: String? {
        switch self {
        case .missingBundledAssets(let url):
            return "Bundled bayaan_data directory not found at \(url.path)"
        case .checksumMismatch(let file, let expected, let actual):
            return "SHA-256 mismatch for \(file): expected \(expected), got \(actual)"
        case .manifestDecodeFailed(let reason):
            return "Failed to decode asset-manifest.json: \(reason)"
        case .atomicSwapFailed(let reason):
            return "Atomic asset swap failed: \(reason)"
        }
    }
}

/// Extracts bundled `bayaan_data/` (`databases/`, `fonts/`, `locales/`, `data/`) into
/// Application Support using an atomic staging swap + SHA-256 verification, and triggers
/// the host's hot `reloadAssetsDir` hook once ready.
@MainActor
@Observable
public final class AssetBootstrapManager {
    public private(set) var state: AssetBootstrapState = .idle
    public private(set) var assetsDirectory: URL?

    /// Canonical Application Support extraction directory for bundled `bayaan_data/`.
    public var destinationDirectory: URL {
        assetsDirectory ?? Self.defaultDestinationDirectory()
    }

    public init() {}

    /// Default Application Support destination (`.../Application Support/bayaan_data`).
    public static func defaultDestinationDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("bayaan_data", isDirectory: true)
    }

    /// Computes lowercase hex SHA-256 of in-memory data.
    public nonisolated static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Computes lowercase hex SHA-256 of a file using streaming 64 KB chunks.
    public nonisolated static func sha256Hex(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 65_536) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// Bootstraps bundled assets from `sourceDir` (defaults to `Bundle.main.resourceURL/bayaan_data`)
    /// into `destinationDir` (defaults to Application Support `bayaan_data/`), verifying SHA-256
    /// checksums from `asset-manifest.json` when present, performing an atomic swap, and calling
    /// `reloadAssetsDir` on completion.
    @discardableResult
    public func bootstrap(
        sourceDir: URL? = nil,
        destinationDir: URL? = nil,
        reloadAssetsDir: ((String) throws -> Void)? = nil
    ) async -> AssetBootstrapState {
        state = .checking
        let fm = FileManager.default
        let resolvedSource = sourceDir
            ?? Bundle.main.resourceURL?.appendingPathComponent("bayaan_data", isDirectory: true)
        let resolvedDest = destinationDir ?? Self.defaultDestinationDirectory()

        guard let source = resolvedSource, fm.fileExists(atPath: source.path) else {
            // If destination already has extracted assets from a previous launch, reuse them.
            if fm.fileExists(atPath: resolvedDest.appendingPathComponent("asset-report.json").path),
               let existingData = try? Data(contentsOf: resolvedDest.appendingPathComponent("asset-report.json")),
               let report = try? JSONDecoder().decode(AssetBootstrapReport.self, from: existingData) {
                try? reloadAssetsDir?(resolvedDest.path)
                self.assetsDirectory = resolvedDest
                self.state = .ready(assetsDir: resolvedDest, report: report)
                return self.state
            }
            let message = "Bundled bayaan_data not found; running with built-in catalog."
            self.state = .failed(message)
            return self.state
        }

        do {
            // Run file enumeration, manifest decoding, copy, streaming SHA-256 verification,
            // and atomic swap off `@MainActor` so large bundled asset trees never block the UI.
            let report = try await Task.detached(priority: .utility) { [weak self] () throws -> AssetBootstrapReport in
                let bgFm = FileManager.default
                let manifestURL = source.appendingPathComponent("asset-manifest.json")
                var manifest: AssetManifest?
                if bgFm.fileExists(atPath: manifestURL.path) {
                    let data = try Data(contentsOf: manifestURL)
                    manifest = try JSONDecoder().decode(AssetManifest.self, from: data)
                }

                let reportFile = resolvedDest.appendingPathComponent("asset-report.json")
                if let manifest,
                   bgFm.fileExists(atPath: reportFile.path),
                   let existingData = try? Data(contentsOf: reportFile),
                   let existingReport = try? JSONDecoder().decode(AssetBootstrapReport.self, from: existingData),
                   existingReport.bundleVersion >= manifest.bundleVersion {
                    return existingReport
                }

                let parentDir = resolvedDest.deletingLastPathComponent()
                try bgFm.createDirectory(at: parentDir, withIntermediateDirectories: true)
                let stagingDir = parentDir.appendingPathComponent(".bayaan_data_staging_\(UUID().uuidString)", isDirectory: true)
                if bgFm.fileExists(atPath: stagingDir.path) {
                    try bgFm.removeItem(at: stagingDir)
                }
                try bgFm.createDirectory(at: stagingDir, withIntermediateDirectories: true)
                defer { try? bgFm.removeItem(at: stagingDir) }

                let filesToCopy = try Self.collectRelativeFiles(in: source)
                let checksumByPath = Dictionary(
                    uniqueKeysWithValues: (manifest?.files ?? []).map { ($0.path, $0.sha256.lowercased()) }
                )

                let totalCount = max(1, filesToCopy.count)
                var verifiedCount = 0
                var totalBytes: UInt64 = 0

                for (index, relPath) in filesToCopy.enumerated() {
                    let progress = Double(index) / Double(totalCount)
                    await MainActor.run { [weak self] in
                        self?.state = .extracting(progress: progress, currentFile: relPath)
                    }
                    let srcFile = source.appendingPathComponent(relPath)
                    let dstFile = stagingDir.appendingPathComponent(relPath)
                    try bgFm.createDirectory(at: dstFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try bgFm.copyItem(at: srcFile, to: dstFile)

                    if let attrs = try? bgFm.attributesOfItem(atPath: dstFile.path),
                       let fileSize = attrs[.size] as? UInt64 {
                        totalBytes += fileSize
                    }

                    if let expectedSha = checksumByPath[relPath] {
                        let actualSha = try Self.sha256Hex(of: dstFile)
                        if actualSha != expectedSha {
                            throw AssetBootstrapError.checksumMismatch(
                                file: relPath,
                                expected: expectedSha,
                                actual: actualSha
                            )
                        }
                        verifiedCount += 1
                    }
                }

                let report = AssetBootstrapReport(
                    bundleVersion: manifest?.bundleVersion ?? 1,
                    verifiedFiles: verifiedCount,
                    copiedFiles: filesToCopy.count,
                    totalBytes: totalBytes,
                    extractedAtIso: ISO8601DateFormatter().string(from: Date())
                )
                let reportBytes = try JSONEncoder().encode(report)
                try reportBytes.write(to: stagingDir.appendingPathComponent("asset-report.json"), options: .atomic)

                // Atomic swap into destinationDir
                if bgFm.fileExists(atPath: resolvedDest.path) {
                    _ = try bgFm.replaceItemAt(resolvedDest, withItemAt: stagingDir)
                } else {
                    try bgFm.moveItem(at: stagingDir, to: resolvedDest)
                }

                return report
            }.value

            try reloadAssetsDir?(resolvedDest.path)
            self.assetsDirectory = resolvedDest
            self.state = .ready(assetsDir: resolvedDest, report: report)
            return self.state
        } catch {
            let message = error.localizedDescription
            self.state = .failed(message)
            return self.state
        }
    }

    private nonisolated static func collectRelativeFiles(in root: URL) throws -> [String] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var results: [String] = []
        let rootPath = root.standardizedFileURL.path
        for case let fileURL as URL in enumerator {
            let values = try fileURL.resourceValues(forKeys: [.isRegularFileKey])
            guard values.isRegularFile == true else { continue }
            let fullPath = fileURL.standardizedFileURL.path
            if fullPath.hasPrefix(rootPath + "/") {
                let rel = String(fullPath.dropFirst(rootPath.count + 1))
                results.append(rel)
            }
        }
        return results.sorted()
    }
}
