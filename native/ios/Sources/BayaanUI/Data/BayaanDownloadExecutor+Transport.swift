// @ai-generated
import BayaanCoreModels
import Foundation

/// Pure transport rules of `BayaanDownloadExecutor`, kept apart from the live `URLSession` state.
extension BayaanDownloadExecutor {
    /// Full size of the file a finished transfer should have produced. A resumed transfer answers 206,
    /// whose `Content-Length` covers only the remaining bytes, so its total comes from `Content-Range`.
    nonisolated static func expectedFileBytes(of response: URLResponse?) -> UInt64? {
        guard let response else { return nil }
        if let http = response as? HTTPURLResponse, http.statusCode == 206 {
            return totalBytes(fromContentRange: http.value(forHTTPHeaderField: "Content-Range"))
        }
        let length = response.expectedContentLength
        return length > 0 ? UInt64(length) : nil
    }

    /// `bytes 400-999/1000` -> `1000`; `nil` when the total is missing or unknown (`*`).
    nonisolated static func totalBytes(fromContentRange header: String?) -> UInt64? {
        guard let header, let slash = header.lastIndex(of: "/") else { return nil }
        let total = header[header.index(after: slash)...].trimmingCharacters(in: .whitespaces)
        guard let bytes = UInt64(total), bytes > 0 else { return nil }
        return bytes
    }

    /// HTTP status that explains a failure. The 2xx of a transfer that broke off after its headers
    /// does not, and Rust would take it for a server answer that is not worth retrying.
    nonisolated static func failureStatus(_ httpStatus: UInt16?) -> UInt16? {
        guard let httpStatus, !(200..<300).contains(httpStatus) else { return nil }
        return httpStatus
    }

    /// Paths of an orphan sweep plan that are safe to delete now. `nsurlsessiond` keeps running
    /// background transfers in the `CFNetworkDownload_*.tmp` files the plan lists as orphans.
    nonisolated static func sweepablePaths(
        _ paths: [String],
        hasLiveBackgroundTransfers: Bool
    ) -> [String] {
        guard hasLiveBackgroundTransfers else { return paths }
        return paths.filter {
            !URL(fileURLWithPath: $0).lastPathComponent.hasPrefix("CFNetworkDownload_")
        }
    }

    // MARK: - `URLSessionTask.taskDescription`

    /// Encodes `spec` for `URLSessionTask.taskDescription`, which outlives the app process. Paths are
    /// stored relative to Documents because the container path can change between launches.
    nonisolated static func taskDescription(
        for spec: DownloadSpecModel,
        documentsPath: String
    ) -> String? {
        let root = documentsPath + "/"
        guard spec.partPath.hasPrefix(root), spec.finalPath.hasPrefix(root) else { return nil }
        let portable = copy(
            of: spec,
            partPath: String(spec.partPath.dropFirst(root.count)),
            finalPath: String(spec.finalPath.dropFirst(root.count))
        )
        guard let data = try? JSONEncoder().encode(portable) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// Restores a spec written by `taskDescription(for:documentsPath:)` under today's Documents path.
    nonisolated static func spec(
        fromTaskDescription description: String?,
        documentsPath: String
    ) -> DownloadSpecModel? {
        guard let description,
              let portable = try? JSONDecoder().decode(DownloadSpecModel.self, from: Data(description.utf8))
        else {
            return nil
        }
        return copy(
            of: portable,
            partPath: "\(documentsPath)/\(portable.partPath)",
            finalPath: "\(documentsPath)/\(portable.finalPath)"
        )
    }

    private nonisolated static func copy(
        of spec: DownloadSpecModel,
        partPath: String,
        finalPath: String
    ) -> DownloadSpecModel {
        DownloadSpecModel(
            taskId: spec.taskId,
            kind: spec.kind,
            url: spec.url,
            partPath: partPath,
            finalPath: finalPath,
            relativePath: spec.relativePath,
            expectedBytes: spec.expectedBytes,
            expectedSha256: spec.expectedSha256,
            allowCellular: spec.allowCellular,
            metadataJson: spec.metadataJson
        )
    }
}
