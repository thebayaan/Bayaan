import Foundation

private let telemetryFileQueue = DispatchQueue(label: "bayaan.telemetry.files", qos: .utility)

/// Keeps events or errors that wait to be sent, so that those of an offline session survive the end of
/// the app, as the queues of the PostHog and Sentry SDKs do in the React Native app.
///
/// All reads and writes run on one queue, in the order they were asked for.
struct TelemetryQueueFile<Item: Codable & Sendable>: Sendable {
    private let url: URL

    init(directory: URL, name: String) {
        url = directory.appendingPathComponent("\(name).json", isDirectory: false)
    }

    /// Empty when nothing was stored or the file cannot be read.
    func load() -> [Item] {
        telemetryFileQueue.sync {
            guard let data = try? Data(contentsOf: url) else { return [] }
            return (try? JSONDecoder().decode([Item].self, from: data)) ?? []
        }
    }

    /// Replaces what is stored. No items, no file.
    func save(_ items: [Item]) {
        telemetryFileQueue.async { [url] in
            guard !items.isEmpty, let data = try? JSONEncoder().encode(items) else {
                try? FileManager.default.removeItem(at: url)
                return
            }
            var directory = url.deletingLastPathComponent()
            if !FileManager.default.fileExists(atPath: directory.path) {
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try? directory.setResourceValues(values)
            }
            try? data.write(to: url, options: .atomic)
        }
    }
}
