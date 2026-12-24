import Foundation

// MARK: - App Group Constants & Notifications

public enum BayaanWidgetAppGroup {
    public static let suiteName: String = {
        if let configured = Bundle.main.object(forInfoDictionaryKey: "BayaanAppGroup") as? String,
           !configured.isEmpty, !configured.contains("$(") {
            return configured
        }
        if let configured = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String,
           !configured.isEmpty, !configured.contains("$(") {
            return configured
        }
        return "group.com.bayaan.app"
    }()
    public static let widgetsSubdirectory = "widgets"
    public static let artworkSubdirectory = "artwork"

    public static let snapshotFilename = "snapshot.json"
    public static let contentFilename = "content.json"
    public static let catalogFilename = "catalog.json"
    public static let lockFilename = "queue.lock"

    public static let commandQueueKey = "widgets.commandQueue"
    public static let commandsHandledThroughKey = "widgets.commandsHandledThrough"
    public static let pendingTasbeehKey = "widgets.pendingTasbeeh"
    public static let pendingEventsKey = "widgets.pendingEvents"
    public static let artworkRequestsKey = "widgets.artworkRequests"

    public static let commandMaxAgeMs: Int64 = 60_000
    public static let defaultArtworkSurahIds: [UInt16] = [1, 18, 36, 56, 67]

    /// Notification posted by in-process or Darwin AppIntent command writers.
    public static let commandQueuedNotification = Notification.Name("BayaanWidgetCommandQueued")
    public static let darwinCommandQueuedName = "com.bayaan.app.widgetCommandQueued"
}
