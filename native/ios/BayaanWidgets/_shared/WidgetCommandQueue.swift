// _shared/WidgetCommandQueue.swift
import Darwin
import Foundation

enum BayaanAppGroup {
  /// Widget extension bundle identifier suffix appended to the main app bundle identifier.
  static let extensionSuffix = ".widget"

  static var id: String {
    if let v = Bundle.main.object(forInfoDictionaryKey: "BayaanAppGroup") as? String { return v }
    var bundle = Bundle.main.bundleIdentifier ?? "com.bayaan.app"
    if bundle.hasSuffix(extensionSuffix) { bundle = String(bundle.dropLast(extensionSuffix.count)) }
    return "group.\(bundle)"
  }

  static var defaults: UserDefaults? { UserDefaults(suiteName: id) }

  static var widgetsDir: URL? {
    FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)?
      .appendingPathComponent("widgets", isDirectory: true)
  }
}

/// Serializes App Group queue read-modify-write operations across threads and processes
/// using POSIX `flock` on a shared lock file inside the App Group container.
enum WidgetQueueLock {
  static let fileName = "queue.lock"

  static func withLock<T>(_ body: () -> T) -> T {
    guard let dir = BayaanAppGroup.widgetsDir else { return body() }
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let fd = open(dir.appendingPathComponent(fileName).path, O_CREAT | O_RDWR, 0o644)
    guard fd >= 0 else { return body() }
    defer { close(fd) }
    flock(fd, LOCK_EX)
    defer { flock(fd, LOCK_UN) }
    return body()
  }
}

enum WidgetCommandQueue {
  static let key = "widgets.commandQueue"
  static let notification = Notification.Name("BayaanWidgetCommandQueued")

  /// Written by the host app when it finishes draining queued commands:
  /// the newest `enqueuedAt` (epoch ms) handled so far.
  static let handledKey = "widgets.commandsHandledThrough"

  /// Time budget (seconds) for a cold background launch to boot the app,
  /// restore playback state, and start audio before the intent gives up.
  static let handleTimeout: TimeInterval = 10

  /// Enqueues a widget/intent command and returns its `enqueuedAt` (epoch ms)
  /// for `waitUntilHandled(enqueuedAt:)`.
  @discardableResult
  static func enqueue(_ command: [String: Any]) -> Double {
    // Whole milliseconds: the host app stores `handledKey` as an integer, so a
    // fraction here would never be reached and the wait would run to its timeout.
    let enqueuedAt = (Date().timeIntervalSince1970 * 1000).rounded(.down)
    guard let defaults = BayaanAppGroup.defaults else { return enqueuedAt }
    WidgetQueueLock.withLock {
      var queue: [[String: Any]] = []
      if let raw = defaults.string(forKey: key)?.data(using: .utf8),
         let parsed = try? JSONSerialization.jsonObject(with: raw) as? [[String: Any]] {
        queue = parsed
      }
      queue.append(["command": command, "enqueuedAt": enqueuedAt])
      if let data = try? JSONSerialization.data(withJSONObject: queue),
         let json = String(data: data, encoding: .utf8) {
        defaults.set(json, forKey: key)
      }
    }
    NotificationCenter.default.post(name: notification, object: nil)
    return enqueuedAt
  }

  /// Keeps an `AudioPlaybackIntent.perform()` alive until the host app has handled
  /// the command. iOS can suspend an app launched in the background as soon as
  /// `perform()` returns; once audio plays, the audio background mode keeps it alive.
  static func waitUntilHandled(enqueuedAt: Double, timeout: TimeInterval = handleTimeout) async {
    // Only the host app process drains playback commands; the widget extension has nothing to wait for.
    guard !(Bundle.main.bundleIdentifier ?? "").hasSuffix(BayaanAppGroup.extensionSuffix),
          let defaults = BayaanAppGroup.defaults else { return }
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
      if defaults.double(forKey: handledKey) >= enqueuedAt { return }
      try? await Task.sleep(nanoseconds: 100_000_000)
    }
  }
}

/// Written on a widget tap so widgets render the expected state before the
/// host app confirms it. `at` is epoch milliseconds.
struct PlaybackOverride: Codable, Hashable, Sendable {
  let isPlaying: Bool
  let at: Double
}

enum PlaybackOverrideStore {
  static let key = "widgets.playbackOverride"
  /// Matches the 60 s max age of queued commands.
  static let ttlMs: Double = 60_000

  static func write(isPlaying: Bool) {
    let value = PlaybackOverride(isPlaying: isPlaying, at: Date().timeIntervalSince1970 * 1000)
    guard let defaults = BayaanAppGroup.defaults,
          let data = try? JSONEncoder().encode(value),
          let json = String(data: data, encoding: .utf8) else { return }
    defaults.set(json, forKey: key)
  }

  static func read() -> PlaybackOverride? {
    guard let data = BayaanAppGroup.defaults?.string(forKey: key)?.data(using: .utf8) else { return nil }
    return try? JSONDecoder().decode(PlaybackOverride.self, from: data)
  }
}
