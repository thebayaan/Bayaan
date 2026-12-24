import BayaanCoreModels
import Foundation

// MARK: - Live Activity Codable Payloads & Wave 4A Driver Hook

/// Codable payload mirroring Rust `NowPlayingActivityStateModel` and `NowPlayingActivityBridge.swift`
/// so Wave 4A binds concrete `ActivityKit` `NowPlayingAttributes` cleanly with zero compile coupling
/// between `BayaanUI` and `ios/BayaanWidgets/`.
public struct BayaanNowPlayingLiveActivityPayload: Hashable, Codable, Sendable {
    public let surahId: UInt16
    public let surahName: String
    public let reciterName: String
    public let artworkFile: String?
    public let isPlaying: Bool
    public let positionSec: Double
    public let durationSec: Double
    public let rate: Double
    public let anchorAtMs: Int64
    public let ayahNumber: UInt16?
    public let ayahCount: UInt16?
    public let ayahText: String?
    public let deepLink: String

    public init(from model: NowPlayingActivityStateModel) {
        self.surahId = model.surahId
        self.surahName = model.surahName
        self.reciterName = model.reciterName
        self.artworkFile = model.artworkFile
        self.isPlaying = model.isPlaying
        self.positionSec = model.positionSec
        self.durationSec = model.durationSec
        self.rate = model.rate
        self.anchorAtMs = model.anchorAt
        self.ayahNumber = model.ayah?.number
        self.ayahCount = model.ayah?.count
        self.ayahText = model.ayah?.text
        self.deepLink = model.deepLink
    }

    public init(
        surahId: UInt16,
        surahName: String,
        reciterName: String,
        artworkFile: String?,
        isPlaying: Bool,
        positionSec: Double,
        durationSec: Double,
        rate: Double,
        anchorAtMs: Int64,
        ayahNumber: UInt16?,
        ayahCount: UInt16?,
        ayahText: String?,
        deepLink: String
    ) {
        self.surahId = surahId
        self.surahName = surahName
        self.reciterName = reciterName
        self.artworkFile = artworkFile
        self.isPlaying = isPlaying
        self.positionSec = positionSec
        self.durationSec = durationSec
        self.rate = rate
        self.anchorAtMs = anchorAtMs
        self.ayahNumber = ayahNumber
        self.ayahCount = ayahCount
        self.ayahText = ayahText
        self.deepLink = deepLink
    }
}

/// Codable payload mirroring Rust `AdhkarSessionActivityStateModel` and `AdhkarSessionActivityBridge.swift`.
public struct BayaanAdhkarSessionLiveActivityPayload: Hashable, Codable, Sendable {
    public let listTitle: String
    public let preview: String
    public let position: UInt32
    public let total: UInt32
    public let isPlaying: Bool
    public let deepLink: String

    public init(
        listTitle: String,
        preview: String,
        position: UInt32,
        total: UInt32,
        isPlaying: Bool,
        deepLink: String
    ) {
        self.listTitle = listTitle
        self.preview = preview
        self.position = position
        self.total = total
        self.isPlaying = isPlaying
        self.deepLink = deepLink
    }
}

public enum BayaanLiveActivityStartResult: Hashable, Sendable {
    case started
    /// One was already on screen and now shows the new state.
    case updated
    /// ActivityKit refuses requests while the app is not active; the bridge retries on foreground.
    case deferred
    case failed
}

/// Pluggable Live Activity driver bound by `BayaanApp` (Wave 4A connects concrete `ActivityKit`
/// `Activity<NowPlayingAttributes>` and `Activity<AdhkarSessionAttributes>`). The bridge decides
/// when an adhkar activity starts, updates and ends; the driver only carries it out.
@MainActor
public protocol BayaanLiveActivityDriver: AnyObject {
    func updateNowPlaying(_ payload: BayaanNowPlayingLiveActivityPayload?)
    func startAdhkarSession(
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        staleDate: Date
    ) async -> BayaanLiveActivityStartResult
    /// `false` when no activity is on screen: the user dismissed it or the system ended it.
    func updateAdhkarSession(
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        staleDate: Date
    ) async -> Bool
    /// Ends the adhkar activity now; with `dismissAt` it stays on screen until then.
    func endAdhkarSession(dismissAt: Date?) async
}

/// Default driver persisting the latest Live Activity payloads into the shared App Group container
/// so diagnostics, extensions, and Wave 4A ActivityKit controllers stay synchronized.
@MainActor
public final class BayaanAppGroupLiveActivityPayloadDriver: BayaanLiveActivityDriver {
    public let directoryURL: URL?
    public private(set) var lastNowPlaying: BayaanNowPlayingLiveActivityPayload?
    public private(set) var lastAdhkarSession: BayaanAdhkarSessionLiveActivityPayload?

    public init(directoryURL: URL?) {
        self.directoryURL = directoryURL
    }

    public func updateNowPlaying(_ payload: BayaanNowPlayingLiveActivityPayload?) {
        guard payload != lastNowPlaying else { return }
        lastNowPlaying = payload
        persist(payload, filename: "live-activity-now-playing.json")
    }

    public func startAdhkarSession(
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        staleDate _: Date
    ) async -> BayaanLiveActivityStartResult {
        persistAdhkarSession(payload)
        return .started
    }

    public func updateAdhkarSession(
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        staleDate _: Date
    ) async -> Bool {
        persistAdhkarSession(payload)
        return true
    }

    public func endAdhkarSession(dismissAt _: Date?) async {
        persistAdhkarSession(nil)
    }

    private func persistAdhkarSession(_ payload: BayaanAdhkarSessionLiveActivityPayload?) {
        lastAdhkarSession = payload
        persist(payload, filename: "live-activity-adhkar.json")
    }

    private let persistQueue = DispatchQueue(label: "com.bayaan.liveactivity.persist", qos: .utility)

    private func persist<T: Encodable>(_ value: T?, filename: String) {
        guard let dir = directoryURL else { return }
        let fileURL = dir.appendingPathComponent(filename)
        if let value {
            guard let data = try? JSONEncoder().encode(value) else { return }
            persistQueue.async {
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                try? data.write(to: fileURL, options: .atomic)
            }
        } else {
            persistQueue.async {
                try? FileManager.default.removeItem(at: fileURL)
            }
        }
    }
}
