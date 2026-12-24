import Foundation

/// What the Recognition model row of the Mushaf settings shows (`RecitationModelControl`,
/// `MushafSettingsContent.tsx`).
enum RecitationModelRowState: Equatable {
    case downloading(percent: Int)
    case downloaded
    case notDownloaded

    init(isDownloading: Bool, fraction: Double, isReady: Bool) {
        if isDownloading {
            self = .downloading(percent: Int((min(max(fraction, 0), 1) * 100).rounded()))
        } else {
            self = isReady ? .downloaded : .notDownloaded
        }
    }
}
