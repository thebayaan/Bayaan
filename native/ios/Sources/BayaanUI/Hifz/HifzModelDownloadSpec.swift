import BayaanCoreModels
import Foundation

extension DownloadSpecModel {
    /// This download, allowed on mobile data.
    ///
    /// The reader confirms the recitation download with its size in view, and
    /// `services/recitation/v1/assets.ts` sets no network limit on it. A Wi-Fi-only request on mobile
    /// data waits without reporting an error, so the download would never end.
    func allowingCellular() -> DownloadSpecModel {
        DownloadSpecModel(
            taskId: taskId,
            kind: kind,
            url: url,
            partPath: partPath,
            finalPath: finalPath,
            relativePath: relativePath,
            expectedBytes: expectedBytes,
            expectedSha256: expectedSha256,
            allowCellular: true,
            metadataJson: metadataJson
        )
    }
}

extension TilawaDownloadError {
    /// Whether `error` ends a download because the reader, or a deletion, cancelled it.
    static func isCancellation(_ error: any Error) -> Bool {
        if case .cancelled? = error as? TilawaDownloadError { return true }
        return error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}
