import Foundation

/// What the recitation events measure (`RecitationTrackingService.ts`, `AyahIdentifyService.ts`).
/// Audio, transcripts and recognised words never enter these types.
enum RecitationAnalytics {
    /// The stop reason RN gives when other audio takes the microphone.
    static let playbackStartedReason = "playback_started"

    /// An error's message without the file paths and URLs that system errors name.
    static func errorText(_ message: String) -> String {
        message
            .replacingOccurrences(of: #"[A-Za-z][A-Za-z0-9+.-]*://\S+"#, with: "<url>", options: .regularExpression)
            .replacingOccurrences(of: #"(/[^/\s"'“”]+){2,}/?"#, with: "<path>", options: .regularExpression)
    }
}

/// The engine's work during one take (`RecitationStats`).
struct RecitationFeedStats: Equatable, Sendable {
    /// 16 kHz mono PCM16.
    static let bytesPerSecond = 32_000.0

    private(set) var audioSeconds = 0.0
    private(set) var busyMs = 0.0
    private(set) var maxFeedMs = 0.0

    mutating func fed(byteCount: Int, elapsedMs: Double) {
        audioSeconds += Double(byteCount) / Self.bytesPerSecond
        busyMs += elapsedMs
        maxFeedMs = max(maxFeedMs, elapsedMs)
    }

    /// Engine busy time over audio time, to three places.
    var realTimeFactor: Double {
        audioSeconds > 0 ? (busyMs / 1_000 / audioSeconds * 1_000).rounded() / 1_000 : 0
    }
}

/// `RecitationFeedStats` written on the pipeline queue and read on the main actor.
final class RecitationFeedStatsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stats = RecitationFeedStats()

    func reset() {
        lock.withLock { stats = RecitationFeedStats() }
    }

    func fed(byteCount: Int, sinceNanoseconds start: UInt64) {
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds &- start) / 1_000_000
        lock.withLock { stats.fed(byteCount: byteCount, elapsedMs: elapsedMs) }
    }

    func current() -> RecitationFeedStats {
        lock.withLock { stats }
    }
}

/// A follow-along take that reached listening.
struct RecitationTakeAnalytics: Sendable {
    private let startedMs: Int64
    private let hintSurahId: Int?
    private var locked = false

    init(hintSurahId: Int?, nowMs: Int64) {
        self.hintSurahId = hintSurahId
        startedMs = nowMs
    }

    func startedEvent(modelLoaded: Bool) -> BayaanAnalyticsEvent {
        .recitationTrackingStarted(hintSurahId: hintSurahId, modelLoaded: modelLoaded)
    }

    /// Only the first lock of a take is sent.
    mutating func locked(surahId: Int, ayah: Int, nowMs: Int64) -> BayaanAnalyticsEvent? {
        guard !locked else { return nil }
        locked = true
        return .recitationTrackingLocked(
            timeToLockMs: Int(max(0, nowMs - startedMs)),
            surahId: surahId,
            ayah: ayah,
            pageHintMatched: hintSurahId == surahId
        )
    }

    func stopped(
        reason: String,
        ayatRecited: Int,
        stats: RecitationFeedStats,
        loadMs: Int,
        nowMs: Int64
    ) -> BayaanAnalyticsEvent {
        .recitationTrackingStopped(
            durationMs: Int(max(0, nowMs - startedMs)),
            locked: locked,
            ayatRecited: ayatRecited,
            stopReason: reason,
            rtf: stats.realTimeFactor,
            maxFeedMs: Int(stats.maxFeedMs.rounded()),
            loadMs: loadMs
        )
    }
}

/// A Which Ayah run that reached listening.
struct RecitationIdentifyAnalytics: Sendable {
    private let listenedMs: Int64
    private var matchedMs: Int64?

    init(nowMs: Int64) {
        listenedMs = nowMs
    }

    mutating func matched(nowMs: Int64) {
        matchedMs = matchedMs ?? nowMs
    }

    /// - Parameter surahId: of the ayah placed while listening, `nil` when none was.
    func ended(reason: HifzStopReason, surahId: Int?, nowMs: Int64) -> BayaanAnalyticsEvent {
        let outcome: String = if surahId != nil {
            "found"
        } else if reason == .notFound {
            "not_found"
        } else if reason == .micSilent || reason == .interruption {
            "error"
        } else {
            "cancelled"
        }
        return .recitationIdentifyEnded(
            outcome: outcome,
            timeToMatchMs: matchedMs.map { Int(max(0, $0 - listenedMs)) },
            surahId: surahId,
            listenedMs: Int(max(0, nowMs - listenedMs))
        )
    }
}
