import BayaanCoreModels
import Foundation
import Observation
#if os(iOS) && canImport(UIKit)
import UIKit
#endif
#if os(iOS) && canImport(WidgetKit)
import WidgetKit
#endif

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

// MARK: - Adhkar Live Activity Policy

/// Adhkar activity policy of `planAdhkarActivity.ts`: what to ask ActivityKit for given what was
/// last sent, and how each result changes that memory.
struct AdhkarActivityPlanner {
    /// A paused session's activity ends this long after the pause (`ADHKAR_PAUSED_END_MS`).
    static let pausedEndMs: Int64 = 15 * 60 * 1_000
    /// A playing activity goes stale this long after its last update (`ADHKAR_PLAYING_STALE_MS`).
    static let playingStaleMs: Int64 = 10 * 60 * 1_000
    /// A single dhikr on repeat never changes what is shown, so its activity is sent again this
    /// long before it would go stale and read as paused (`ADHKAR_STALE_REFRESH_MARGIN_MS`).
    static let staleRefreshMarginMs: Int64 = 2 * 60 * 1_000

    /// A single session also keys on its dhikr: another card in the list starts a new session.
    struct SessionKey: Hashable {
        let listId: String
        let mode: AdhkarPlaybackModeModel
        let dhikrId: String?

        init(_ session: AdhkarPlaybackSessionModel) {
            listId = session.listId
            mode = session.mode
            let index = Int(session.index)
            dhikrId = session.mode == .single && session.items.indices.contains(index)
                ? session.items[index].dhikrId
                : nil
        }
    }

    enum Plan: Equatable {
        case start(SessionKey, BayaanAdhkarSessionLiveActivityPayload)
        case update(SessionKey, BayaanAdhkarSessionLiveActivityPayload)
        case end
        case nothing
    }

    private struct Shown {
        let key: SessionKey
        let payload: BayaanAdhkarSessionLiveActivityPayload
        let sentAtMs: Int64
    }

    private var shown: Shown?
    /// The session whose activity was dismissed or refused; not started again until the session
    /// changes or ends.
    private var suppressedSession: SessionKey?

    var isLive: Bool { shown != nil }

    mutating func plan(
        session: AdhkarPlaybackSessionModel?,
        otherSourceActive: Bool,
        nowMs: Int64
    ) -> Plan {
        guard let session, let payload = Self.payload(for: session) else {
            suppressedSession = nil
            return isLive ? .end : .nothing
        }
        let key = SessionKey(session)
        let isPaused = session.status == .paused
        guard let shown else {
            guard session.status == .playing, key != suppressedSession else { return .nothing }
            return .start(key, payload)
        }
        if isPaused, otherSourceActive || nowMs - session.lastActiveAtMs >= Self.pausedEndMs {
            return .end
        }
        let isUnchanged = shown.key == key && shown.payload == payload
        if isUnchanged, isPaused || nowMs < Self.refreshDueAtMs(shown) { return .nothing }
        return .update(key, payload)
    }

    mutating func didStart(
        _ key: SessionKey,
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        result: BayaanLiveActivityStartResult,
        nowMs: Int64
    ) {
        switch result {
        case .started, .updated:
            shown = Shown(key: key, payload: payload, sentAtMs: nowMs)
            suppressedSession = nil
        case .deferred:
            shown = nil
        case .failed:
            shown = nil
            suppressedSession = key
        }
    }

    mutating func didUpdate(
        _ key: SessionKey,
        _ payload: BayaanAdhkarSessionLiveActivityPayload,
        succeeded: Bool,
        nowMs: Int64
    ) {
        shown = succeeded ? Shown(key: key, payload: payload, sentAtMs: nowMs) : nil
        suppressedSession = succeeded ? nil : key
    }

    mutating func didEnd() {
        shown = nil
        suppressedSession = nil
    }

    /// When the plan changes without the session changing: the end of a long pause or the refresh.
    func nextCheckAtMs(session: AdhkarPlaybackSessionModel?) -> Int64? {
        guard let shown, let session else { return nil }
        return session.status == .paused
            ? session.lastActiveAtMs + Self.pausedEndMs
            : Self.refreshDueAtMs(shown)
    }

    static func staleAtMs(session: AdhkarPlaybackSessionModel, nowMs: Int64) -> Int64 {
        session.status == .paused ? session.lastActiveAtMs + pausedEndMs : nowMs + playingStaleMs
    }

    private static func refreshDueAtMs(_ shown: Shown) -> Int64 {
        shown.sentAtMs + playingStaleMs - staleRefreshMarginMs
    }

    private static func payload(
        for session: AdhkarPlaybackSessionModel
    ) -> BayaanAdhkarSessionLiveActivityPayload? {
        let index = Int(session.index)
        guard session.items.indices.contains(index) else { return nil }
        return BayaanAdhkarSessionLiveActivityPayload(
            listTitle: session.listTitle,
            preview: session.items[index].preview,
            position: session.index + 1,
            total: UInt32(session.items.count),
            // Loading between tracks reads as playing, so the activity does not flash.
            isPlaying: session.status != .paused,
            deepLink: "bayaan://adhkar-playing"
        )
    }
}

// MARK: - Widget Change Detection

/// Which widgets show something new, as `widgetKinds.ts` and `contentKinds.ts` decide it. The
/// widgets animate the playing position themselves, so neither it nor `generatedAt` counts as a
/// change. A missing previous document changes every widget.
enum WidgetChangeDetector {
    /// Seconds a playing track's start may drift before it counts as a seek (`SEEK_TOLERANCE_SEC`).
    static let seekToleranceSec: Double = 2
    /// Rust rebuilds the end of the sleep timer from the time that is left, so it moves slightly.
    static let sleepTimerToleranceMs: Int64 = 5_000

    private static let everyKind = Set(WidgetKindModel.allCases)

    private struct PlayingKey: Equatable {
        let surahId: UInt16
        let reciterId: String
        let isPlaying: Bool

        init(_ nowPlaying: WidgetNowPlayingModel) {
            surahId = nowPlaying.track.surahId
            reciterId = nowPlaying.track.reciterId
            isPlaying = nowPlaying.isPlaying
        }
    }

    static func changedKinds(
        from previous: WidgetSnapshotDocumentModel?,
        to next: WidgetSnapshotDocumentModel
    ) -> Set<WidgetKindModel> {
        guard let previous, previous.theme == next.theme else { return everyKind }
        let playingChanged = previous.nowPlaying.map(PlayingKey.init) != next.nowPlaying.map(PlayingKey.init)
        let reciterChanged = previous.defaultReciter != next.defaultReciter
        let recentChanged = previous.recent != next.recent
        let adhkarChanged = previous.adhkar != next.adhkar
        let listeningChanged = recentChanged || reciterChanged
            || previous.upNext != next.upNext
            || nowPlayingChanged(from: previous, to: next)

        var kinds: Set<WidgetKindModel> = []
        if listeningChanged { kinds.formUnion([.continueListening, .bayaanNow]) }
        if adhkarChanged { kinds.formUnion([.adhkar, .bayaanNow]) }
        if playingChanged { kinds.formUnion([.ayahOfTheDay, .libraryShelf, .reciterSpotlight]) }
        if playingChanged || reciterChanged { kinds.formUnion([.quickSurah, .pinnedReciter, .bedtime]) }
        if playingChanged || reciterChanged || recentChanged { kinds.insert(.recentlyPlayed) }
        if previous.reciterRecents != next.reciterRecents { kinds.insert(.pinnedReciter) }
        if previous.lastRead != next.lastRead { kinds.insert(.continueReading) }
        if previous.tasbeeh != next.tasbeeh { kinds.insert(.tasbeeh) }
        return kinds
    }

    static func changedKinds(
        from previous: WidgetContentDocumentModel?,
        to next: WidgetContentDocumentModel
    ) -> Set<WidgetKindModel> {
        guard let previous else { return everyKind }
        var kinds: Set<WidgetKindModel> = []
        if previous.downloads != next.downloads
            || previous.downloadCount != next.downloadCount
            || previous.playlists != next.playlists
        {
            kinds.insert(.libraryShelf)
        }
        if previous.spotlight != next.spotlight { kinds.insert(.reciterSpotlight) }
        if sleepTimerChanged(from: previous.sleepTimerEndsAt, to: next.sleepTimerEndsAt) {
            kinds.formUnion([.bedtime, .bayaanNow])
        }
        return kinds
    }

    static func changedKinds(
        from previous: WidgetCatalogDocumentModel?,
        to next: WidgetCatalogDocumentModel
    ) -> Set<WidgetKindModel> {
        guard let previous else { return everyKind }
        return previous == next ? [] : [.quickSurah, .pinnedReciter, .tasbeeh]
    }

    /// The previous document is the last written one, so small drifts add up.
    private static func nowPlayingChanged(
        from previous: WidgetSnapshotDocumentModel,
        to next: WidgetSnapshotDocumentModel
    ) -> Bool {
        guard let old = previous.nowPlaying, let new = next.nowPlaying else {
            return previous.nowPlaying != next.nowPlaying
        }
        guard old.track == new.track,
              old.isPlaying == new.isPlaying,
              old.rate == new.rate,
              old.durationSec.rounded() == new.durationSec.rounded()
        else { return true }
        guard new.isPlaying else {
            return old.positionSec.rounded() != new.positionSec.rounded()
        }
        let drift = trackStartSec(old, at: previous.generatedAt) - trackStartSec(new, at: next.generatedAt)
        return abs(drift) > seekToleranceSec
    }

    private static func trackStartSec(_ nowPlaying: WidgetNowPlayingModel, at generatedAt: Int64) -> Double {
        let rate = nowPlaying.rate > 0 && nowPlaying.rate.isFinite ? nowPlaying.rate : 1
        return Double(generatedAt) / 1000.0 - nowPlaying.positionSec / rate
    }

    private static func sleepTimerChanged(from previous: Int64?, to next: Int64?) -> Bool {
        guard let previous, let next else { return previous != next }
        return abs(previous - next) > sleepTimerToleranceMs
    }
}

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

// MARK: - UAF-Proof Darwin & NotificationCenter Observer Box (`D6-01`)

/// Lock-protected weak bridge registry keyed by opaque pointer bit-pattern so Darwin
/// C callbacks NEVER dereference a raw `Unmanaged` pointer to a potentially deallocated
/// `BayaanWidgetSyncBridge`.
private final class WidgetDarwinObserverRegistry: @unchecked Sendable {
    static let shared = WidgetDarwinObserverRegistry()

    private struct WeakBridgeRef {
        weak var bridge: BayaanWidgetSyncBridge?
    }

    private let lock = NSLock()
    private var entries: [UInt: WeakBridgeRef] = [:]

    func register(token: UInt, bridge: BayaanWidgetSyncBridge) {
        lock.lock()
        entries[token] = WeakBridgeRef(bridge: bridge)
        lock.unlock()
    }

    func unregister(token: UInt) {
        lock.lock()
        entries.removeValue(forKey: token)
        lock.unlock()
    }

    func bridge(for token: UInt) -> BayaanWidgetSyncBridge? {
        lock.lock()
        let resolved = entries[token]?.bridge
        lock.unlock()
        return resolved
    }
}

/// Sendable registration token owned by `BayaanWidgetSyncBridge` (`@ObservationIgnored`) that
/// unconditionally removes BOTH `CFNotificationCenterGetDarwinNotifyCenter()` and
/// `NotificationCenter.default` observers in `stopObserving()` AND `deinit`.
private final class WidgetNotificationObserverBox: @unchecked Sendable {
    private let lock = NSLock()
    private var notificationObserver: NSObjectProtocol?
    private var darwinObserverRegistered: Bool = false

    func startObserving(bridge: BayaanWidgetSyncBridge) {
        lock.lock()
        let needsNotification = (notificationObserver == nil)
        let needsDarwin = !darwinObserverRegistered
        if needsDarwin {
            darwinObserverRegistered = true
        }
        lock.unlock()

        if needsNotification {
            let observer = NotificationCenter.default.addObserver(
                forName: BayaanWidgetAppGroup.commandQueuedNotification,
                object: nil,
                queue: .main
            ) { [weak bridge] _ in
                Task { @MainActor [weak bridge] in
                    await bridge?.drainQueuedCommandsAsync()
                }
            }
            lock.lock()
            if notificationObserver == nil {
                notificationObserver = observer
                lock.unlock()
            } else {
                lock.unlock()
                NotificationCenter.default.removeObserver(observer)
            }
        }

        #if os(iOS)
        if needsDarwin {
            let observerPtr = Unmanaged.passUnretained(self).toOpaque()
            let token = UInt(bitPattern: observerPtr)
            WidgetDarwinObserverRegistry.shared.register(token: token, bridge: bridge)
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterAddObserver(
                center,
                observerPtr,
                { _, observerPtr, _, _, _ in
                    guard let observerPtr else { return }
                    let token = UInt(bitPattern: observerPtr)
                    guard let bridge = WidgetDarwinObserverRegistry.shared.bridge(for: token) else {
                        return
                    }
                    Task { @MainActor in
                        await bridge.drainQueuedCommandsAsync()
                    }
                },
                BayaanWidgetAppGroup.darwinCommandQueuedName as CFString,
                nil,
                .deliverImmediately
            )
        }
        #endif
    }

    func stopObserving() {
        lock.lock()
        let observer = notificationObserver
        notificationObserver = nil
        let hadDarwin = darwinObserverRegistered
        darwinObserverRegistered = false
        lock.unlock()

        if let observer {
            NotificationCenter.default.removeObserver(observer)
        }

        #if os(iOS)
        if hadDarwin {
            let observerPtr = Unmanaged.passUnretained(self).toOpaque()
            let token = UInt(bitPattern: observerPtr)
            WidgetDarwinObserverRegistry.shared.unregister(token: token)
            let center = CFNotificationCenterGetDarwinNotifyCenter()
            CFNotificationCenterRemoveObserver(
                center,
                observerPtr,
                CFNotificationName(BayaanWidgetAppGroup.darwinCommandQueuedName as CFString),
                nil
            )
        }
        #endif
    }

    deinit {
        stopObserving()
    }
}

#if os(iOS) && canImport(UIKit)
/// Ensures `UIApplication.endBackgroundTask(_:)` is called at most once across completion and expiration.
private final class WidgetBackgroundTaskGuard: @unchecked Sendable {
    private let lock = NSLock()
    private var taskId: UIBackgroundTaskIdentifier = .invalid
    private var workTask: Task<Void, Never>?
    private var ended: Bool = false

    func setTaskId(_ id: UIBackgroundTaskIdentifier) {
        lock.lock()
        if ended {
            lock.unlock()
            if id != .invalid {
                Task { @MainActor in
                    UIApplication.shared.endBackgroundTask(id)
                }
            }
            return
        }
        taskId = id
        lock.unlock()
    }

    func bind(workTask: Task<Void, Never>) {
        lock.lock()
        let alreadyEnded = ended
        if !alreadyEnded {
            self.workTask = workTask
        }
        lock.unlock()
        if alreadyEnded {
            workTask.cancel()
        }
    }

    func end(cancelWork: Bool) {
        lock.lock()
        guard !ended else {
            lock.unlock()
            return
        }
        ended = true
        let id = taskId
        taskId = .invalid
        let toCancel = cancelWork ? workTask : nil
        workTask = nil
        lock.unlock()

        toCancel?.cancel()
        if id != .invalid {
            Task { @MainActor in
                UIApplication.shared.endBackgroundTask(id)
            }
        }
    }
}
#endif

// MARK: - WidgetKit & Live Activity Sync Bridge

/// Thin Swift bridge connecting Wave 2 Rust `buildWidgetSnapshot`, `drainPendingWidgetTasbeehDetailed`,
/// `planWidgetCommandDrain`, and `widgetExpandReloadCascades` to Apple's App Group, WidgetKit,
/// ControlCenter (iOS 18+), and Live Activities.
///
/// Zero snapshot/command business logic lives in Swift — every document, staleness threshold,
/// Tasbeeh reconciliation delta, and reload cascade is computed in Rust.
@MainActor
@Observable
public final class BayaanWidgetSyncBridge {
    public let engine: any BayaanEngineProtocol
    public weak var player: BayaanAudioPlayer?
    public weak var collectionStore: UserCollectionStore?
    public var liveActivityDriver: any BayaanLiveActivityDriver

    /// Optional callback invoked when a widget command requests opening a specific route in the app.
    public var onDeepLinkRoute: ((BayaanDeepLinkDestination) -> Void)?
    /// Analytics readiness gate (`syncConfiguredWidgets.ts:168`): `widgets.pendingEvents` stay queued
    /// until consent hydration completes so events are never lost or sent pre-hydration.
    public var isAnalyticsReadyToCapture: (() -> Bool)?
    /// Callback receiving drained widget analytics events (`adhkar_session_completed`, etc.).
    public var onWidgetPendingEvent: ((WidgetPendingEventModel) -> Void)?

    public var adhkarFeatureEnabled: Bool = true
    public var bedtimeFeatureEnabled: Bool = true
    public var configuredPlaySurahControlId: UInt16?

    public private(set) var lastSnapshotGeneratedAtMs: Int64 = 0
    public private(set) var lastTasbeehReconciliation: TasbeehReconciliationReportModel?
    public private(set) var lastCommandsExecutedCount: Int = 0
    public private(set) var lastPendingEventsDrainedCount: Int = 0

    private let appGroupSuiteName: String
    private let overrideContainerURL: URL?
    private let defaults: UserDefaults?

    private static let artworkRetryBackoffSeconds: TimeInterval = 600 // 10 minutes (`ARTWORK_RETRY_MS`)
    private nonisolated static let queueLockQueue = DispatchQueue(label: "com.bayaan.widgets.queueLock", qos: .utility)

    /// The documents that the files of this process hold.
    @ObservationIgnored private var writtenDocuments = WrittenDocuments()
    /// What the next build must reload, changed or not. Kept until a build has done it.
    @ObservationIgnored private var pendingReload = ReloadRequest()
    /// One chain for every off-main build, so an older build cannot write its files last.
    @ObservationIgnored private var snapshotBuildChain: Task<WidgetSnapshotModel?, Never>?
    private var lastBuiltSnapshot: WidgetSnapshotModel?
    private var artworkFailures: [String: Date] = [:]
    private var artworkInFlight: Set<String> = []
    private var hasDownloadedArtwork = false
    private var debounceTask: Task<Void, Never>?
    private var lifecycleTask: Task<Void, Never>?
    private var artworkPrefetchTask: Task<Void, Never>?
    private var isDrainingCommands: Bool = false

    private struct WrittenDocuments: Sendable {
        var snapshot: WidgetSnapshotDocumentModel?
        var content: WidgetContentDocumentModel?
        var catalog: WidgetCatalogDocumentModel?
    }

    private struct ReloadRequest: Sendable {
        var kinds: Set<WidgetKindModel> = []
        var all = false

        var isEmpty: Bool { kinds.isEmpty && !all }
    }

    private struct OffMainSnapshotSyncResult: Sendable {
        let snapshot: WidgetSnapshotModel
        let written: WrittenDocuments
        let didWrite: Bool
    }

    private struct ArtworkPrefetchJob: Sendable {
        let filename: String
        let url: URL
    }

    private struct ArtworkPrefetchPlan: Sendable {
        let artworkDir: URL
        let wroteLocalArtwork: Bool
        let remoteJobs: [ArtworkPrefetchJob]
    }

    private var needsAnotherCommandDrain: Bool = false
    @ObservationIgnored private var adhkarActivityPlanner = AdhkarActivityPlanner()
    /// One chain for every adhkar activity call, so a start cannot race an update or end.
    @ObservationIgnored private var adhkarActivityChain: Task<Void, Never>?
    @ObservationIgnored private var adhkarActivityTimer: Task<Void, Never>?
    @ObservationIgnored private let observerBox = WidgetNotificationObserverBox()

    public init(
        engine: any BayaanEngineProtocol,
        player: BayaanAudioPlayer? = nil,
        collectionStore: UserCollectionStore? = nil,
        appGroupSuiteName: String = BayaanWidgetAppGroup.suiteName,
        overrideContainerURL: URL? = nil,
        liveActivityDriver: (any BayaanLiveActivityDriver)? = nil
    ) {
        self.engine = engine
        self.player = player
        self.collectionStore = collectionStore
        self.appGroupSuiteName = appGroupSuiteName
        self.overrideContainerURL = overrideContainerURL
        self.defaults = UserDefaults(suiteName: appGroupSuiteName)

        let dir = Self.resolveWidgetsDirectory(
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL
        )
        self.liveActivityDriver = liveActivityDriver
            ?? BayaanAppGroupLiveActivityPayloadDriver(directoryURL: dir)
    }

    deinit {
        observerBox.stopObserving()
    }

    /// Also handles commands queued before the observers existed: iOS can launch the app in the
    /// background for a widget or Siri intent, and that intent posts its notification only once.
    public func startObserving() {
        observerBox.startObserving(bridge: self)
        Task { @MainActor [weak self] in
            await self?.drainQueuedCommandsAsync()
        }
    }

    public func stopObserving() {
        debounceTask?.cancel()
        debounceTask = nil
        lifecycleTask?.cancel()
        lifecycleTask = nil
        artworkPrefetchTask?.cancel()
        artworkPrefetchTask = nil
        observerBox.stopObserving()
    }

    // MARK: - App Lifecycle Entrypoints

    /// Full foreground/boot synchronization (runs App Group queue lock I/O, Tasbeeh reconciliation,
    /// snapshot builds, and artwork JPEG caching off `@MainActor` so MainActor never blocks):
    /// 1. Drain pending Tasbeeh taps from WidgetKit AppIntents into Rust `UserDb`.
    /// 2. Drain queued playback/bedtime/adhkar widget commands (60s staleness window in Rust).
    /// 3. Drain pending widget analytics events (gated on analytics consent).
    /// 4. Write updated Rust widget snapshots atomically & reload timelines.
    /// 5. Prefetch reciter artwork requested by widgets off-main.
    public func handleAppBecameActive() {
        // An activity that could not start in the background starts now.
        syncAdhkarLiveActivity()
        lifecycleTask?.cancel()
        lifecycleTask = Task { @MainActor [weak self] in
            guard let self else { return }
            _ = await self.drainPendingTasbeehAsync()
            guard !Task.isCancelled else { return }
            await self.drainQueuedCommandsAsync()
            guard !Task.isCancelled else { return }
            _ = await self.drainPendingEventsAsync()
            guard !Task.isCancelled else { return }
            self.scheduleAsyncSync(changedKinds: nil, delayMilliseconds: 0, reloadAll: true)
        }
    }

    /// Background/resign flush off `@MainActor` wrapped in `UIApplication.beginBackgroundTask`
    /// so Lock Screen / StandBy / Home Screen widgets stay current without risking main-thread
    /// watchdog kills or `0xdead10cc`.
    public func handleAppDidEnterBackground() {
        debounceTask?.cancel()
        debounceTask = nil
        lifecycleTask?.cancel()
        lifecycleTask = nil
        let adhkarActivityWork = enqueueAdhkarActivityWork { bridge in
            await bridge.endPausedAdhkarActivity(session: AdhkarPlaybackCoordinator.shared.session)
        }

        #if os(iOS) && canImport(UIKit)
        let guardRef = WidgetBackgroundTaskGuard()
        let bgTaskId = UIApplication.shared.beginBackgroundTask(
            withName: "com.bayaan.widgets.backgroundSync"
        ) {
            guardRef.end(cancelWork: true)
        }
        guardRef.setTaskId(bgTaskId)

        let work = Task { @MainActor [weak self] in
            defer { guardRef.end(cancelWork: false) }
            await adhkarActivityWork.value
            guard let self else { return }
            _ = await self.enqueueSnapshotBuild().value
        }
        guardRef.bind(workTask: work)
        #else
        Task { @MainActor [weak self] in
            await adhkarActivityWork.value
            guard let self else { return }
            _ = await self.enqueueSnapshotBuild().value
        }
        #endif
    }

    /// Debounced snapshot write triggered by playback, reading progress, collection, or settings changes.
    /// Runs artwork directory scan, Rust SQLite snapshot construction, atomic file writes, and
    /// WidgetKit/ControlCenter XPC reloads off the main thread (`Task.detached(priority: .utility)`),
    /// hopping back to `@MainActor` ONLY to update cached state and sync Live Activities.
    ///
    /// Widgets whose data changed always reload; `changedKinds` reload even if nothing changed.
    public func scheduleSync(
        changedKinds: [WidgetKindModel]? = nil,
        delayMilliseconds: UInt64 = 250
    ) {
        scheduleAsyncSync(
            changedKinds: changedKinds,
            delayMilliseconds: delayMilliseconds,
            reloadAll: false
        )
    }

    private func scheduleAsyncSync(
        changedKinds: [WidgetKindModel]?,
        delayMilliseconds: UInt64,
        reloadAll: Bool
    ) {
        requestReload(changedKinds, all: reloadAll)
        debounceTask?.cancel()
        debounceTask = Task { @MainActor [weak self] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(Int64(delayMilliseconds)))
            }
            guard !Task.isCancelled else { return }
            self?.enqueueSnapshotBuild()
        }
    }

    private func requestReload(_ kinds: [WidgetKindModel]?, all: Bool) {
        pendingReload.kinds.formUnion(kinds ?? [])
        pendingReload.all = pendingReload.all || all
    }

    private func takePendingReload() -> ReloadRequest {
        defer { pendingReload = ReloadRequest() }
        return pendingReload
    }

    @discardableResult
    private func enqueueSnapshotBuild(time: LocalTimeContext? = nil) -> Task<WidgetSnapshotModel?, Never> {
        let previous = snapshotBuildChain
        let task = Task { @MainActor [weak self] () -> WidgetSnapshotModel? in
            _ = await previous?.value
            return await self?.buildSnapshotOffMain(time: time ?? .now())
        }
        snapshotBuildChain = task
        return task
    }

    private func buildSnapshotOffMain(time: LocalTimeContext) async -> WidgetSnapshotModel? {
        let engineRef = self.engine
        let suiteName = self.appGroupSuiteName
        let overrideContainer = self.overrideContainerURL
        let configuredControlId = self.configuredPlaySurahControlId
        let adhkarEnabled = self.adhkarFeatureEnabled
        let bedtimeEnabled = self.bedtimeFeatureEnabled
        let written = self.writtenDocuments
        let reload = takePendingReload()

        let result = await Task.detached(priority: .utility) {
            Self.buildPersistAndReloadOffMain(
                engine: engineRef,
                suiteName: suiteName,
                overrideContainerURL: overrideContainer,
                configuredPlaySurahControlId: configuredControlId,
                adhkarFeatureEnabled: adhkarEnabled,
                bedtimeFeatureEnabled: bedtimeEnabled,
                written: written,
                reload: reload,
                time: time
            )
        }.value
        return finishSnapshotBuild(result, reload: reload)
    }

    private func finishSnapshotBuild(
        _ result: OffMainSnapshotSyncResult?,
        reload: ReloadRequest
    ) -> WidgetSnapshotModel? {
        guard let result else {
            requestReload(Array(reload.kinds), all: reload.all)
            return nil
        }
        lastBuiltSnapshot = result.snapshot
        lastSnapshotGeneratedAtMs = result.snapshot.generatedAtMs
        writtenDocuments = result.written
        syncLiveActivities(from: result.snapshot)
        if result.didWrite {
            prefetchPendingArtwork()
        }
        return result.snapshot
    }

    // MARK: - Rust Snapshot Sync (`buildWidgetSnapshot` + `widgetExpandReloadCascades`)

    /// Async off-main snapshot build, atomic App Group write, and WidgetKit/ControlCenter reload
    /// (recommended for `BGAppRefreshTask` and non-blocking callers).
    @discardableResult
    public func syncSnapshotsAsync(
        changedKinds: [WidgetKindModel]? = nil,
        reloadAll: Bool = false,
        time: LocalTimeContext = .now()
    ) async -> WidgetSnapshotModel? {
        requestReload(changedKinds, all: reloadAll)
        debounceTask?.cancel()
        debounceTask = nil
        return await enqueueSnapshotBuild(time: time).value
    }

    @discardableResult
    public func syncSnapshots(
        changedKinds: [WidgetKindModel]? = nil,
        reloadAll: Bool = false,
        time: LocalTimeContext = .now()
    ) -> WidgetSnapshotModel? {
        requestReload(changedKinds, all: reloadAll)
        debounceTask?.cancel()
        debounceTask = nil
        let reload = takePendingReload()
        let result = Self.buildPersistAndReloadOffMain(
            engine: engine,
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL,
            configuredPlaySurahControlId: configuredPlaySurahControlId,
            adhkarFeatureEnabled: adhkarFeatureEnabled,
            bedtimeFeatureEnabled: bedtimeFeatureEnabled,
            written: writtenDocuments,
            reload: reload,
            time: time
        )
        return finishSnapshotBuild(result, reload: reload)
    }

    private nonisolated static func buildPersistAndReloadOffMain(
        engine: any BayaanEngineProtocol,
        suiteName: String,
        overrideContainerURL: URL?,
        configuredPlaySurahControlId: UInt16?,
        adhkarFeatureEnabled: Bool,
        bedtimeFeatureEnabled: Bool,
        written: WrittenDocuments,
        reload: ReloadRequest,
        time: LocalTimeContext
    ) -> OffMainSnapshotSyncResult? {
        let dir = resolveWidgetsDirectory(
            suiteName: suiteName,
            overrideContainerURL: overrideContainerURL
        )
        let cachedArtwork = scanCachedArtworkOffMain(in: dir)
        let options = WidgetSnapshotOptionsModel(
            cachedSurahArtworkIds: cachedArtwork.surahIds,
            cachedReciterArtworkIds: cachedArtwork.reciterIds,
            configuredPlaySurahControlId: configuredPlaySurahControlId,
            adhkarFeatureEnabled: adhkarFeatureEnabled,
            bedtimeFeatureEnabled: bedtimeFeatureEnabled,
            lastReadOpeningTextOverride: nil
        )
        guard let snapshot = try? engine.buildWidgetSnapshotWithOptions(time: time, options: options) else {
            return nil
        }

        // An engine without the typed documents gives nothing to compare.
        let bundle = snapshot.bundle
        let everyKind = Set(snapshot.coveredIosWidgets)
        let snapshotKinds = bundle.map {
            WidgetChangeDetector.changedKinds(from: written.snapshot, to: $0.snapshot)
        } ?? everyKind
        let contentKinds = bundle.map {
            WidgetChangeDetector.changedKinds(from: written.content, to: $0.content)
        } ?? everyKind
        let catalogKinds = bundle.map {
            WidgetChangeDetector.changedKinds(from: written.catalog, to: $0.catalog)
        } ?? everyKind

        var nowWritten = written
        var kinds = reload.kinds
        var didWrite = false

        if let dir {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            // A requested reload also needs a fresh `generatedAt`: it replaces the play or pause that
            // a tapped widget shows until the command is handled.
            if !snapshotKinds.isEmpty || !reload.isEmpty,
               writeDocument(snapshot.snapshotJson, to: BayaanWidgetAppGroup.snapshotFilename, in: dir)
            {
                nowWritten.snapshot = bundle?.snapshot
                kinds.formUnion(snapshotKinds)
                didWrite = true
            }
            if !contentKinds.isEmpty,
               writeDocument(snapshot.contentJson, to: BayaanWidgetAppGroup.contentFilename, in: dir)
            {
                nowWritten.content = bundle?.content
                kinds.formUnion(contentKinds)
                didWrite = true
            }
            if !catalogKinds.isEmpty,
               writeDocument(snapshot.catalogJson, to: BayaanWidgetAppGroup.catalogFilename, in: dir)
            {
                nowWritten.catalog = bundle?.catalog
                kinds.formUnion(catalogKinds)
                didWrite = true
            }
        }

        // Trigger WidgetKit & ControlCenter reloads via Rust's exact cascade table.
        if reload.all {
            reloadAllWidgetTimelinesOffMain()
        } else if !kinds.isEmpty {
            let plan = engine.widgetExpandReloadCascades(kinds: Array(kinds))
            reloadWidgetCascadeOffMain(plan)
        }

        return OffMainSnapshotSyncResult(snapshot: snapshot, written: nowWritten, didWrite: didWrite)
    }

    private nonisolated static func writeDocument(_ json: String, to filename: String, in dir: URL) -> Bool {
        !json.isEmpty && writeAtomicallyOffMain(json, to: dir.appendingPathComponent(filename))
    }

    // MARK: - Live Activities Bridge

    public func syncLiveActivities(from snapshot: WidgetSnapshotModel) {
        guard let liveActivities = snapshot.bundle?.liveActivities else {
            // Fall back to active player / adhkar session state if bundle wasn't attached.
            syncLiveActivitiesFromLiveStores()
            return
        }

        if let np = liveActivities.nowPlaying {
            liveActivityDriver.updateNowPlaying(BayaanNowPlayingLiveActivityPayload(from: np))
        } else {
            liveActivityDriver.updateNowPlaying(nil)
        }

        syncAdhkarLiveActivity()
    }

    public func syncLiveActivitiesFromLiveStores() {
        if let player,
           let track = player.playbackState.currentTrack,
           player.activeChannel != .adhkar,
           track.source != .adhkar,
           let surahId = track.surah
        {
            let nowMs = Int64(Date().timeIntervalSince1970 * 1000.0)
            let activeAyah = player.activeVerseKey?.ayah
            let ayahCount = (try? engine.surah(number: surahId))?.versesCount
            let payload = BayaanNowPlayingLiveActivityPayload(
                surahId: surahId,
                surahName: track.title,
                reciterName: track.artist,
                artworkFile: track.reciterId.map { engine.widgetReciterArtworkFilename(reciterId: $0) },
                isPlaying: player.playbackState.status == .playing,
                positionSec: Double(player.timeClock.positionMs) / 1000.0,
                durationSec: Double(player.timeClock.durationMs) / 1000.0,
                rate: Double(player.playbackState.playbackRate),
                anchorAtMs: nowMs,
                ayahNumber: activeAyah,
                ayahCount: ayahCount,
                ayahText: nil,
                deepLink: "bayaan://player"
            )
            liveActivityDriver.updateNowPlaying(payload)
        } else {
            liveActivityDriver.updateNowPlaying(nil)
        }

        syncAdhkarLiveActivity()
    }

    /// Reads the session when it runs, so queued calls collapse. The session comes from
    /// `AdhkarPlaybackCoordinator`, which clears it on stop and at the end of the list; the audio
    /// engine keeps its last adhkar queue after both.
    @discardableResult
    func syncAdhkarLiveActivity() -> Task<Void, Never> {
        enqueueAdhkarActivityWork { bridge in
            await bridge.reconcileAdhkarActivity(
                session: AdhkarPlaybackCoordinator.shared.session,
                nowMs: Self.currentEpochMs()
            )
        }
    }

    private func enqueueAdhkarActivityWork(
        _ work: @escaping @MainActor (BayaanWidgetSyncBridge) async -> Void
    ) -> Task<Void, Never> {
        let previous = adhkarActivityChain
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            await work(self)
        }
        adhkarActivityChain = task
        return task
    }

    func reconcileAdhkarActivity(session: AdhkarPlaybackSessionModel?, nowMs: Int64) async {
        let channel = player?.activeChannel
        let plan = adhkarActivityPlanner.plan(
            session: session,
            otherSourceActive: channel == .main || channel == .mushaf,
            nowMs: nowMs
        )
        let staleAtMs = session.map { AdhkarActivityPlanner.staleAtMs(session: $0, nowMs: nowMs) } ?? nowMs
        let staleDate = Self.date(epochMs: staleAtMs)
        switch plan {
        case let .start(key, payload):
            let result = await liveActivityDriver.startAdhkarSession(payload, staleDate: staleDate)
            adhkarActivityPlanner.didStart(key, payload, result: result, nowMs: nowMs)
        case let .update(key, payload):
            let succeeded = await liveActivityDriver.updateAdhkarSession(payload, staleDate: staleDate)
            adhkarActivityPlanner.didUpdate(key, payload, succeeded: succeeded, nowMs: nowMs)
        case .end:
            await liveActivityDriver.endAdhkarSession(dismissAt: nil)
            adhkarActivityPlanner.didEnd()
        case .nothing:
            break
        }
        scheduleAdhkarActivityTimer(session: session)
    }

    private func scheduleAdhkarActivityTimer(session: AdhkarPlaybackSessionModel?) {
        adhkarActivityTimer?.cancel()
        adhkarActivityTimer = nil
        guard let dueAtMs = adhkarActivityPlanner.nextCheckAtMs(session: session) else { return }
        let delayMs = max(0, dueAtMs - Self.currentEpochMs())
        adhkarActivityTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(delayMs))
            guard !Task.isCancelled else { return }
            self?.syncAdhkarLiveActivity()
        }
    }

    /// The timer does not run in a suspended app, so a paused activity is ended on the way to the
    /// background and ActivityKit removes it when the 15 minutes are over. Play starts a new one.
    func endPausedAdhkarActivity(session: AdhkarPlaybackSessionModel?) async {
        guard adhkarActivityPlanner.isLive, let session, session.status == .paused else { return }
        let dismissAtMs = session.lastActiveAtMs + AdhkarActivityPlanner.pausedEndMs
        await liveActivityDriver.endAdhkarSession(dismissAt: Self.date(epochMs: dismissAtMs))
        adhkarActivityPlanner.didEnd()
        scheduleAdhkarActivityTimer(session: session)
    }

    private static func currentEpochMs() -> Int64 {
        Int64(Date().timeIntervalSince1970 * 1000.0)
    }

    private static func date(epochMs: Int64) -> Date {
        Date(timeIntervalSince1970: Double(epochMs) / 1000.0)
    }

    // MARK: - Drain Pending Widget Tasbeeh (`drainPendingWidgetTasbeehDetailed`)

    /// Off-main Tasbeeh reconciliation: acquires bounded non-blocking `flock(LOCK_EX | LOCK_NB)` on
    /// `queueLockQueue`, runs Rust reconciliation off `@MainActor`, and hops back only to publish state.
    @discardableResult
    public func drainPendingTasbeehAsync(
        time: LocalTimeContext = .now()
    ) async -> TasbeehReconciliationReportModel? {
        let suiteName = appGroupSuiteName
        let overrideContainer = overrideContainerURL
        let engineRef = engine

        let pendingJson: String? = await Self.withQueueLockAsync(
            suiteName: suiteName,
            overrideContainerURL: overrideContainer
        ) {
            guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil

        guard let pendingJson else { return nil }
        let report = await Task.detached(priority: .utility) {
            try? engineRef.drainPendingWidgetTasbeehDetailed(pendingJson: pendingJson, time: time)
        }.value

        guard let report else {
            _ = await Self.withQueueLockAsync(
                suiteName: suiteName,
                overrideContainerURL: overrideContainer
            ) {
                guard let defaults = UserDefaults(suiteName: suiteName) else { return }
                let existing = defaults.string(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
                if existing?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                    defaults.set(pendingJson, forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
                }
            }
            return nil
        }

        lastTasbeehReconciliation = report
        if report.appliedIncrements > 0 || report.resetsApplied > 0 {
            scheduleSync(changedKinds: [.tasbeeh, .bayaanNow], delayMilliseconds: 0)
        }
        return report
    }

    @discardableResult
    public func drainPendingTasbeeh(time: LocalTimeContext = .now()) -> TasbeehReconciliationReportModel? {
        // Atomically read-and-clear inside a bounded non-blocking `flock` (`LOCK_EX | LOCK_NB`)
        // to eliminate both the TOCTOU lost-update race and main-thread watchdog deadlocks.
        let pendingJson: String? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil

        guard let pendingJson else { return nil }
        guard let report = try? engine.drainPendingWidgetTasbeehDetailed(pendingJson: pendingJson, time: time) else {
            // Restore unapplied entries safely without clobbering any newer taps written concurrently.
            _ = withQueueLock {
                guard let defaults else { return }
                let existing = defaults.string(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
                if existing?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                    defaults.set(pendingJson, forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
                }
            }
            return nil
        }

        lastTasbeehReconciliation = report

        if report.appliedIncrements > 0 || report.resetsApplied > 0 {
            scheduleSync(changedKinds: [.tasbeeh, .bayaanNow], delayMilliseconds: 0)
        }
        return report
    }

    // MARK: - Drain Pending Widget Analytics Events (`widgets.pendingEvents`, `M9-M2`)

    @discardableResult
    public func drainPendingEventsAsync() async -> [WidgetPendingEventModel] {
        guard isAnalyticsReadyToCapture?() ?? false else {
            return []
        }
        let suiteName = appGroupSuiteName
        let overrideContainer = overrideContainerURL
        let engineRef = engine

        let rawJson: String? = await Self.withQueueLockAsync(
            suiteName: suiteName,
            overrideContainerURL: overrideContainer
        ) {
            guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil

        guard let rawJson else { return [] }
        let events = await Task.detached(priority: .utility) {
            engineRef.widgetParsePendingEvents(rawJson: rawJson)
        }.value
        guard !events.isEmpty else { return [] }
        lastPendingEventsDrainedCount += events.count
        for event in events {
            onWidgetPendingEvent?(event)
        }
        return events
    }

    /// Drains queued widget completion analytics events (e.g. `adhkar_session_completed`) once
    /// analytics consent hydration is complete (`syncConfiguredWidgets.ts:167-181`).
    @discardableResult
    public func drainPendingEvents() -> [WidgetPendingEventModel] {
        guard isAnalyticsReadyToCapture?() ?? false else {
            return []
        }
        let rawJson: String? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingEventsKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        } ?? nil
        guard let rawJson else { return [] }
        let events = engine.widgetParsePendingEvents(rawJson: rawJson)
        guard !events.isEmpty else { return [] }
        lastPendingEventsDrainedCount += events.count
        for event in events {
            onWidgetPendingEvent?(event)
        }
        return events
    }

    // MARK: - Drain Queued Widget Commands (`planWidgetCommandDrain`)

    private struct ExtractedWidgetCommands: Sendable {
        let rawJson: String
        let handledThrough: Int64
    }

    /// Off-main re-entrant drain of `widgets.commandQueue`: acquires non-blocking `flock` on
    /// `queueLockQueue`, plans drain in Rust off-main, executes playback commands on `@MainActor`,
    /// then advances `commandsHandledThrough` watermark off-main strictly after execution.
    public func drainQueuedCommandsAsync(nowMs: Int64? = nil) async {
        if isDrainingCommands {
            needsAnotherCommandDrain = true
            return
        }
        isDrainingCommands = true
        var takenThroughMs: Int64 = 0
        var didExecute = false
        var forceContinueListeningReload = false

        repeat {
            needsAnotherCommandDrain = false
            let suiteName = appGroupSuiteName
            let overrideContainer = overrideContainerURL
            let engineRef = engine

            let extracted: ExtractedWidgetCommands? = await Self.withQueueLockAsync(
                suiteName: suiteName,
                overrideContainerURL: overrideContainer
            ) {
                guard let defaults = UserDefaults(suiteName: suiteName) else { return nil }
                let raw = defaults.string(forKey: BayaanWidgetAppGroup.commandQueueKey) ?? ""
                guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                let handled = Int64(defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey))
                defaults.removeObject(forKey: BayaanWidgetAppGroup.commandQueueKey)
                return ExtractedWidgetCommands(rawJson: raw, handledThrough: handled)
            } ?? nil

            if let extracted {
                let currentMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1000.0)
                let plan = await Task.detached(priority: .utility) {
                    engineRef.planWidgetCommandDrain(
                        commandsJson: extracted.rawJson,
                        nowMs: currentMs,
                        maxAgeMs: BayaanWidgetAppGroup.commandMaxAgeMs
                    )
                }.value

                for command in plan.commands {
                    execute(command: command)
                }
                lastCommandsExecutedCount += plan.commands.count
                takenThroughMs = max(takenThroughMs, plan.handledThroughMs)
                didExecute = didExecute || !plan.commands.isEmpty
                forceContinueListeningReload = forceContinueListeningReload || plan.forceContinueListeningReload
            }

            if didExecute {
                await waitForBackgroundPlaybackStart()
            }
            // Another drain request ends the wait early, so go round again before any intent may
            // return: the request can be for a command that was already taken.
            if needsAnotherCommandDrain { continue }

            if takenThroughMs > 0 {
                let watermark = Double(takenThroughMs)
                _ = await Self.withQueueLockAsync(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainer
                ) {
                    guard let defaults = UserDefaults(suiteName: suiteName) else { return }
                    let current = defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    if watermark > current {
                        defaults.set(watermark, forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    }
                }
            }
        } while needsAnotherCommandDrain

        isDrainingCommands = false
        if forceContinueListeningReload {
            let cascade = engine.widgetExpandReloadCascades(kinds: [.continueListening])
            scheduleSync(changedKinds: cascade.widgets, delayMilliseconds: 0)
        } else if didExecute {
            scheduleSync(delayMilliseconds: 150)
        }
    }

    /// The watermark lets the waiting intent return, and iOS may then suspend an app that it
    /// launched in the background, so hold the watermark until the audio has started.
    private func waitForBackgroundPlaybackStart() async {
        #if os(iOS) && canImport(UIKit)
        let deadline = Date().addingTimeInterval(8)
        let startPositionMs = player?.timeClock.positionMs
        while Date() < deadline, !Task.isCancelled, !needsAnotherCommandDrain {
            guard UIApplication.shared.applicationState != .active, let player else { return }
            switch player.currentPlaybackStatus {
            case .loading, .buffering:
                break
            case .playing where player.timeClock.positionMs == startPositionMs:
                // A resume reads as playing at once, before the restored track has loaded.
                break
            default:
                return
            }
            try? await Task.sleep(for: .milliseconds(100))
        }
        #endif
    }

    /// Re-entrant drain of `widgets.commandQueue` using bounded non-blocking POSIX `flock` and Rust's
    /// `planWidgetCommandDrain` (60s staleness drop + monotonic `commandsHandledThrough` watermark).
    public func drainQueuedCommands(nowMs: Int64? = nil) {
        if isDrainingCommands {
            needsAnotherCommandDrain = true
            return
        }
        isDrainingCommands = true
        defer {
            isDrainingCommands = false
            if needsAnotherCommandDrain {
                needsAnotherCommandDrain = false
                drainQueuedCommands(nowMs: nowMs)
            }
        }

        let extracted: ExtractedWidgetCommands? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.commandQueueKey) ?? ""
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let handled = Int64(defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey))
            defaults.removeObject(forKey: BayaanWidgetAppGroup.commandQueueKey)
            return ExtractedWidgetCommands(rawJson: raw, handledThrough: handled)
        } ?? nil

        guard let extracted else { return }
        let currentMs = nowMs ?? Int64(Date().timeIntervalSince1970 * 1000.0)
        let plan = engine.planWidgetCommandDrain(
            commandsJson: extracted.rawJson,
            nowMs: currentMs,
            maxAgeMs: BayaanWidgetAppGroup.commandMaxAgeMs
        )

        // Advance handled watermark strictly AFTER executing commands (`syncWidgets.ts:230-235`
        // `finally` block) so `WidgetCommandQueue.waitUntilHandled` never releases iOS to suspend
        // the backgrounded process before playback starts — while still advancing for stale drops.
        let nextWatermark = max(extracted.handledThrough, plan.handledThroughMs)
        defer {
            if nextWatermark > extracted.handledThrough {
                _ = withQueueLock {
                    guard let defaults else { return }
                    let current = defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    if Double(nextWatermark) > current {
                        defaults.set(Double(nextWatermark), forKey: BayaanWidgetAppGroup.commandsHandledThroughKey)
                    }
                }
            }
        }

        for command in plan.commands {
            execute(command: command)
        }
        lastCommandsExecutedCount += plan.commands.count

        if plan.forceContinueListeningReload {
            let cascade = engine.widgetExpandReloadCascades(kinds: [.continueListening])
            scheduleSync(changedKinds: cascade.widgets, delayMilliseconds: 0)
        } else if !plan.commands.isEmpty {
            scheduleSync(delayMilliseconds: 150)
        }
    }

    /// Executes a single Rust-parsed `WidgetCommandModel` (shared by AppIntent command queue
    /// and `bayaan://widget-action?...` deep links).
    public func execute(command: WidgetCommandModel) {
        guard let player else { return }

        switch command {
        case let .setPlayback(playing):
            // Widgets, Control Center and Siri act on the Main player, as RN's do, never on the
            // adhkar or Mushaf one.
            if playing {
                restoreSavedSessionIfIdle(player)
                // Rust pauses the Mushaf player and stops the microphone even when it then finds
                // nothing to activate in Main, and Play would start the other player.
                guard (try? engine.audioQueueSnapshot(source: .main))?.tracks.isEmpty == false else { return }
                if player.activeChannel != .main {
                    player.dispatch(.activateSource(source: .main))
                }
                player.dispatch(.play)
            } else if player.activeChannel == .main {
                player.dispatch(.pause)
            }

        case let .playTrack(surahId, reciterId, rewayatId, ayah):
            let reciter: CatalogReciter?
            if let reciterId, !reciterId.isEmpty {
                guard let named = try? engine.reciter(id: reciterId) else { return }
                reciter = named
            } else {
                reciter = defaultCommandReciter()
            }
            // A row tap goes on instead of starting over: in the queue, else from its recent card.
            if ayah == nil, let reciter,
               continueRow(surahId: surahId, reciter: reciter, rewayatId: rewayatId, player: player)
            {
                return
            }
            playSurahTrack(surahId: surahId, reciter: reciter, rewayatId: rewayatId, ayah: ayah, player: player)

        case let .playReciter(reciterId):
            playReciterDefaultSurah(reciterId: reciterId, player: player)

        case let .playPlaylist(playlistId, itemId):
            playWidgetPlaylist(playlistId: playlistId, itemId: itemId, player: player)

        case let .startBedtime(surahId, reciterId, sleepMinutes, ambient):
            let chosen = reciterId.flatMap { try? engine.reciter(id: $0) }
            playSurahTrack(
                surahId: surahId,
                reciter: chosen ?? defaultCommandReciter(),
                rewayatId: nil,
                ayah: nil,
                player: player
            )
            if sleepMinutes > 0 {
                player.setSleepTimer(minutes: Int(sleepMinutes))
            }
            if let ambient, let track = AmbientSoundTrack(rawValue: ambient.rawValue) {
                // As the in-app picker does: enabling the track alone keeps its lower mix level.
                player.ambientMixer.selectSingleTrack(track)
            }

        case let .playAdhkar(superId, dhikrId):
            let store = AdhkarPlaybackCoordinator.shared
            restoreSavedSessionIfIdle(player)
            store.bindGlobalPlayer(player, engine: engine)
            store.playFromWidget(listId: superId, dhikrId: dhikrId, engine: engine, player: player)

        case let .setAdhkarPlayback(playing):
            let store = AdhkarPlaybackCoordinator.shared
            restoreSavedSessionIfIdle(player)
            store.bindGlobalPlayer(player, engine: engine)
            if let session = store.session {
                let isCurrentlyPlaying = session.status != .paused
                if isCurrentlyPlaying != playing {
                    store.toggle(engine: engine, player: player)
                }
            } else if playing {
                let period = (try? engine.buildWidgetSnapshot(time: .now()))?.situationalAdhkarSuperId ?? "morning-adhkar"
                store.pressPlayAll(listId: period, engine: engine, player: player)
            }
        }
    }

    // MARK: - Playback Execution Helpers (Thin Delegation to Rust + BayaanAudioPlayer)

    /// Without a window nothing else restores the saved Quran session, and the root view cannot do
    /// it later once adhkar audio is loaded.
    private func restoreSavedSessionIfIdle(_ player: BayaanAudioPlayer) {
        guard player.playbackState.currentTrack == nil, player.playbackState.activeSource == nil else { return }
        player.restorePersistedSessionIfNeeded()
    }

    /// A surah that is still to come in the Main queue is played there, which keeps the queue; one
    /// on a Continue Listening card goes on with the rest of its rewayah (`upNextIndexOf`,
    /// `findRecent` and `resumeRecent` in RN). Only a card gives a position. `false` when neither.
    private func continueRow(
        surahId: UInt16,
        reciter: CatalogReciter,
        rewayatId: String?,
        player: BayaanAudioPlayer
    ) -> Bool {
        restoreSavedSessionIfIdle(player)
        // Older surahs of a reciter have no card.
        let card = HomeRecents.collapse(allListeningHistory()).first {
            !$0.isUserUpload && $0.reciterId == reciter.id && $0.surahNumber == surahId
                && ($0.rewayatId ?? "") == (rewayatId ?? "")
        }
        let positionMs = card.map { cardPositionMs($0, player: player) } ?? 0

        if let queue = try? engine.audioQueueSnapshot(source: .main),
           let index = queue.tracks.indices.dropFirst(Int(queue.currentIndex) + 1).first(where: {
               let track = queue.tracks[$0]
               return !track.id.hasPrefix("upload-") && track.surah == surahId
                   && track.reciterId == reciter.id && (track.rewayahId ?? "") == (rewayatId ?? "")
           })
        {
            player.loadQueue(
                source: .main,
                tracks: queue.tracks,
                startIndex: UInt32(index),
                autoPlay: true,
                startPositionMs: positionMs,
                allowAutoResume: false
            )
            return true
        }

        guard let card else { return false }
        // A card whose rewayah is gone plays nothing rather than another recitation, as in RN.
        HomeRecents.resume(
            surahId: surahId,
            reciter: reciter,
            rewayatId: card.rewayatId,
            startPositionMs: positionMs,
            engine: engine,
            player: player,
            language: engine.currentLanguage()
        )
        return true
    }

    /// The live position when the card's recitation is the current track, else the saved one.
    private func cardPositionMs(_ card: ListeningHistoryRecord, player: BayaanAudioPlayer) -> UInt64 {
        if let current = player.playbackState.currentTrack,
           current.source == .main,
           !current.id.hasPrefix("upload-"),
           current.surah == card.surahNumber,
           current.reciterId == card.reciterId,
           (current.rewayahId ?? "") == (card.rewayatId ?? ""),
           player.playbackState.status != .ended
        {
            return player.timeClock.positionMs
        }
        return HomeRecents.resumePositionMs(positionMs: card.positionMs, durationMs: card.durationMs)
    }

    /// The widgets list a card however many later rows other reciters have, so no newest-rows limit.
    private func allListeningHistory() -> [ListeningHistoryRecord] {
        (try? engine.listListeningHistory(limit: .max)) ?? []
    }

    /// The catalog surahs heard from a reciter, newest first.
    private func listeningHistory(reciterId: String?) -> [ListeningHistoryRecord] {
        guard let reciterId else { return [] }
        return allListeningHistory().filter { $0.reciterId == reciterId && !$0.isUserUpload && $0.surahNumber != nil }
    }

    /// The reciter of a command that names none: the user's default, else the built-in one.
    private func defaultCommandReciter() -> CatalogReciter? {
        let savedId = (try? engine.getAppSettings())?.defaultReciterId?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if let savedId, !savedId.isEmpty, let saved = try? engine.reciter(id: savedId) {
            return saved
        }
        return try? engine.reciter(id: BayaanAudioPlayer.defaultReciterId)
    }

    /// `rewayatForSurah` in `handleWidgetCommand.ts`: the fullest rewayah that has the surah, as a
    /// reciter's first one can hold a few surahs in another reading (Mishary's has 6). A command
    /// with an ayah carries a Hafs verse number, so it prefers a Hafs one.
    static func rewayahForCommand(
        _ reciter: CatalogReciter,
        surah: UInt16,
        rewayatId: String?,
        hasAyah: Bool
    ) -> CatalogRewayatStream? {
        if let rewayatId, let exact = reciter.rewayat.first(where: { $0.id == rewayatId }) {
            return exact
        }
        let withSurah = reciter.rewayat.filter { $0.surahList.contains(surah) }
        let hafs = hasAyah ? withSurah.filter { $0.slug == "hafs" } : []
        return fullestRewayah(hafs.isEmpty ? withSurah : hafs) ?? reciter.rewayat.first
    }

    /// The first of the largest; `max(by:)` would return the last.
    private static func fullestRewayah(_ rewayat: [CatalogRewayatStream]) -> CatalogRewayatStream? {
        guard var best = rewayat.first else { return nil }
        for candidate in rewayat.dropFirst() where candidate.surahTotal > best.surahTotal {
            best = candidate
        }
        return best
    }

    /// Plays one surah from `ayah`, else from its start. A `nil` reciter means the catalog is not
    /// available.
    private func playSurahTrack(
        surahId: UInt16,
        reciter: CatalogReciter?,
        rewayatId: String?,
        ayah: UInt16?,
        player: BayaanAudioPlayer
    ) {
        let clampedSurah = max(UInt16(1), min(UInt16(114), surahId))
        guard let surah = try? engine.surah(number: clampedSurah) else { return }

        let rewayah = reciter.flatMap {
            Self.rewayahForCommand($0, surah: clampedSurah, rewayatId: rewayatId, hasAyah: ayah != nil)
        }
        player.playSurah(
            surah,
            reciterId: reciter?.id ?? BayaanAudioPlayer.defaultReciterId,
            reciterName: reciter?.name ?? BayaanAudioPlayer.defaultReciterName,
            rewayahId: rewayah?.id ?? BayaanAudioPlayer.defaultRewayahId,
            audioBaseUrl: rewayah?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer,
            rewayahSubtitle: rewayah?.displayName,
            // Ayah 1 keeps the player from resuming a saved position.
            seekToAyah: ayah ?? 1
        )
    }

    /// Plays the reciter's last surah, else Al-Fatihah, from the start.
    private func playReciterDefaultSurah(reciterId: String, player: BayaanAudioPlayer) {
        guard let reciter = try? engine.reciter(id: reciterId) else { return }
        var surahId = listeningHistory(reciterId: reciter.id).first?.surahNumber ?? 1
        // Some reciters have no recording of Al-Fatihah.
        if !reciter.rewayat.contains(where: { $0.surahList.contains(surahId) }) {
            surahId = Self.fullestRewayah(reciter.rewayat)?.surahList.first ?? surahId
        }
        playSurahTrack(surahId: surahId, reciter: reciter, rewayatId: nil, ayah: nil, player: player)
    }

    private func playWidgetPlaylist(playlistId: String, itemId: String?, player: BayaanAudioPlayer) {
        let playlists = (try? engine.listPlaylists()) ?? []
        guard let playlist = playlists.first(where: { $0.id == playlistId }) else { return }
        // The database lists newest first; the widget shows ascending, with ties in database order.
        let items = ((try? engine.listPlaylistTracks(playlistId: playlist.id)) ?? [])
            .enumerated()
            .sorted { ($0.element.orderIndex, $0.offset) < ($1.element.orderIndex, $1.offset) }
            .map(\.element)
        guard !items.isEmpty else { return }
        let hasUploads = items.contains { $0.userRecitationId?.isEmpty == false }
        let uploads = hasUploads ? ((try? engine.listUserUploads()) ?? []) : []

        var tracks: [AudioTrack] = []
        tracks.reserveCapacity(items.count)

        var startIndex = 0
        for item in items {
            guard let track = makePlaylistTrack(item, uploads: uploads) else { continue }
            if let itemId, item.id == itemId {
                startIndex = tracks.count
            }
            tracks.append(track)
        }
        guard !tracks.isEmpty else { return }

        // Rotate queue so tapped `itemId` plays immediately while preserving playlist wrap-around.
        if startIndex > 0, startIndex < tracks.count {
            let head = Array(tracks[startIndex...])
            let tail = Array(tracks[..<startIndex])
            tracks = head + tail
        }
        // RN plays the first track from its start, not from a saved position.
        player.loadQueue(source: .main, tracks: tracks, startIndex: 0, autoPlay: true, allowAutoResume: false)
    }

    /// `trackForItem` in `contentCommands.ts`: `nil` when the item's upload or reciter is gone, so
    /// the item is skipped and never played by someone else.
    private func makePlaylistTrack(_ item: PlaylistTrackRecord, uploads: [UserUploadRecord]) -> AudioTrack? {
        if let uploadId = item.userRecitationId, !uploadId.isEmpty {
            guard let upload = uploads.first(where: { $0.id == uploadId }) else { return nil }
            return makeUploadTrack(upload)
        }
        return makeCatalogTrack(surahId: item.surahNumber, reciterId: item.reciterId, rewayatId: item.rewayatId)
    }

    private func makeUploadTrack(_ upload: UserUploadRecord) -> AudioTrack? {
        guard let fileURL = BayaanAudioURLResolver.resolveUploadedRecitationURL(localPath: upload.localPath) else {
            return nil
        }
        let surahName = upload.surahNumber.flatMap { try? engine.surah(number: $0) }?.name
        let artist = uploadArtist(upload)
        return AudioTrack(
            id: "upload-\(upload.id)",
            source: .main,
            title: upload.title ?? surahName ?? upload.originalFilename,
            subtitle: artist,
            artist: artist,
            url: fileURL.absoluteString,
            durationMs: upload.durationMs,
            surah: upload.surahNumber,
            ayah: upload.startVerse,
            localPath: fileURL.path,
            reciterId: upload.reciterId ?? upload.customReciterId,
            rewayahId: upload.rewayah
        )
    }

    private func uploadArtist(_ upload: UserUploadRecord) -> String {
        let language = engine.currentLanguage()
        if let reciterId = upload.reciterId, let reciter = try? engine.reciter(id: reciterId) {
            return M5Formatting.reciterDisplayName(reciter, engine: engine, language: language)
        }
        if let customId = upload.customReciterId,
           let custom = ((try? engine.listCustomReciters()) ?? []).first(where: { $0.id == customId })
        {
            return custom.name
        }
        return UserAudioUpload.localizedPersonalRecordingLabel(engine: engine, language: language)
    }

    private func makeCatalogTrack(surahId: UInt16, reciterId: String, rewayatId: String?) -> AudioTrack? {
        guard let surah = try? engine.surah(number: surahId),
              let reciter = try? engine.reciter(id: reciterId),
              let rewayah = reciter.rewayat.first(where: { $0.id == rewayatId })
              ?? reciter.rewayat.first(where: { $0.surahList.contains(surahId) })
              ?? reciter.rewayat.first
        else { return nil }
        let serverUrl = rewayah.serverUrl
        let urlString = (try? engine.buildSurahAudioUrlFromServer(
            serverUrl: serverUrl,
            rewayatId: rewayah.id,
            surah: surah.id
        )) ?? "\(serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(String(format: "%03d", surah.id)).mp3"

        return AudioTrack(
            id: "\(reciter.id)-\(rewayah.id)-\(surah.id)",
            source: .main,
            title: surah.name,
            subtitle: rewayah.displayName,
            artist: reciter.name,
            url: urlString,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: nil,
            reciterId: reciter.id,
            rewayahId: rewayah.id
        )
    }

    // MARK: - WidgetKit & ControlCenter Timeline Reloads

    private func reloadWidgetCascade(_ plan: WidgetReloadCascadePlanModel) {
        Self.reloadWidgetCascadeOffMain(plan)
    }

    private nonisolated static func reloadWidgetCascadeOffMain(_ plan: WidgetReloadCascadePlanModel) {
        #if os(iOS) && canImport(WidgetKit)
        for kind in plan.widgets {
            WidgetCenter.shared.reloadTimelines(ofKind: kind.wireKind)
        }
        if #available(iOS 18.0, *) {
            for controlKind in plan.controlWidgets {
                ControlCenter.shared.reloadControls(ofKind: controlKind)
            }
        }
        #else
        _ = plan
        #endif
    }

    public func reloadAllWidgetTimelines() {
        Self.reloadAllWidgetTimelinesOffMain()
    }

    private nonisolated static func reloadAllWidgetTimelinesOffMain() {
        #if os(iOS) && canImport(WidgetKit)
        WidgetCenter.shared.reloadAllTimelines()
        if #available(iOS 18.0, *) {
            ControlCenter.shared.reloadAllControls()
        }
        #endif
    }

    // MARK: - Widget Artwork Cache (300x300 JPEG 0.85 Aspect-Fill Center Crop)

    /// Scans `<AppGroup>/widgets/artwork/` for cached `surah-<id>.jpg` and `reciter-<id>.jpg`
    /// files so Rust `buildWidgetSnapshotWithOptions` emits live `artworkFile` references (`M9-M2`).
    public func scanCachedArtwork(in widgetsDir: URL?) -> (surahIds: [UInt16], reciterIds: [String]) {
        Self.scanCachedArtworkOffMain(in: widgetsDir)
    }

    private nonisolated static func scanCachedArtworkOffMain(in widgetsDir: URL?) -> (surahIds: [UInt16], reciterIds: [String]) {
        guard let widgetsDir else { return ([], []) }
        let artworkDir = widgetsDir.appendingPathComponent(BayaanWidgetAppGroup.artworkSubdirectory, isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: artworkDir.path) else {
            return ([], [])
        }
        var surahIds: Set<UInt16> = []
        var reciterIds: Set<String> = []
        for file in files where file.hasSuffix(".jpg") {
            let stem = String(file.dropLast(4))
            if stem.hasPrefix("surah-"), let id = UInt16(stem.dropFirst(6)), (1...114).contains(id) {
                surahIds.insert(id)
            } else if stem.hasPrefix("reciter-") {
                let reciterId = String(stem.dropFirst(8))
                if !reciterId.isEmpty {
                    reciterIds.insert(reciterId)
                }
            }
        }
        return (surahIds.sorted(), reciterIds.sorted())
    }

    /// Widgets that show artwork which the snapshot does not reference (`ARTWORK_KINDS` in
    /// `syncWidgets.ts` and `syncContentWidgets.ts`). The others reload when their `artworkFile` appears.
    private static let artworkKinds: [WidgetKindModel] = [
        .quickSurah, .pinnedReciter, .continueReading, .libraryShelf, .reciterSpotlight, .bayaanNow,
    ]

    /// Cards and photos of everything the widgets list: `artworkJobs` in `syncWidgets.ts` and
    /// `contentArtworkJobs` in `syncContentWidgets.ts`.
    nonisolated static func artworkTargets(
        in bundle: CompleteWidgetBundleModel
    ) -> (surahIds: Set<UInt16>, reciterIds: Set<String>) {
        let snapshot = bundle.snapshot
        let nowPlaying = snapshot.nowPlaying.map { [$0.track] } ?? []
        let tracks = (nowPlaying + snapshot.upNext + snapshot.recent).filter { !$0.isUserUpload }
        let shelfItems = bundle.content.downloads + bundle.content.playlists.flatMap(\.items)

        var surahIds = Set(tracks.map(\.surahId))
        surahIds.formUnion(shelfItems.map(\.surahId))
        var reciterIds = Set(tracks.map(\.reciterId))
        reciterIds.formUnion(bundle.content.spotlight.map(\.id))
        if let defaultReciter = snapshot.defaultReciter {
            reciterIds.insert(defaultReciter.id)
        }
        return (
            surahIds.filter { (1...114).contains($0) },
            reciterIds.filter { !$0.isEmpty }
        )
    }

    /// Reads `widgets.artworkRequests` JSON string via Rust `widgetParseArtworkRequests`, combines
    /// with default surahs (`[1, 18, 36, 56, 67]`) and active snapshot tracks, and caches missing
    /// 300×300 JPEG (0.85) artwork files into `<AppGroup>/widgets/artwork/` strictly off `@MainActor`.
    public func prefetchPendingArtwork() {
        #if os(iOS) && canImport(UIKit)
        let engineRef = self.engine
        let suiteName = self.appGroupSuiteName
        let overrideContainer = self.overrideContainerURL
        let lastListenedSurah = self.lastBuiltSnapshot?.lastListened?.surahNumber
        let currentTrackSurah = self.player?.playbackState.currentTrack?.surah
        let lastListenedReciter = self.lastBuiltSnapshot?.lastListened?.reciterId
        let activeTrackReciter = self.player?.playbackState.currentTrack?.reciterId
        let listed = self.lastBuiltSnapshot?.bundle.map { Self.artworkTargets(in: $0) }

        artworkPrefetchTask?.cancel()
        artworkPrefetchTask = Task { @MainActor [weak self] in
            let plan: ArtworkPrefetchPlan? = await Task.detached(priority: .utility) {
                let rawJson: String = Self.runWithQueueLockOffMainSync(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainer,
                    maxWaitMs: 200
                ) {
                    guard let defaults = UserDefaults(suiteName: suiteName) else { return "{}" }
                    return defaults.string(forKey: BayaanWidgetAppGroup.artworkRequestsKey) ?? "{}"
                } ?? "{}"

                let parsedRequests = engineRef.widgetParseArtworkRequests(rawJson: rawJson)
                guard let dir = Self.resolveWidgetsDirectory(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainer
                ) else { return nil }
                let artworkDir = dir.appendingPathComponent(
                    BayaanWidgetAppGroup.artworkSubdirectory,
                    isDirectory: true
                )
                try? FileManager.default.createDirectory(at: artworkDir, withIntermediateDirectories: true)

                var targetSurahs = Set(engineRef.widgetDefaultArtworkSurahIds())
                targetSurahs.formUnion(parsedRequests.surahIds)
                targetSurahs.formUnion(listed?.surahIds ?? [])
                if let lastSurah = lastListenedSurah, (1...114).contains(lastSurah) {
                    targetSurahs.insert(lastSurah)
                }
                if let currentSurah = currentTrackSurah, (1...114).contains(currentSurah) {
                    targetSurahs.insert(currentSurah)
                }

                var targetReciters = Set(parsedRequests.reciterIds)
                targetReciters.formUnion(listed?.reciterIds ?? [])
                if let lastReciter = lastListenedReciter, !lastReciter.isEmpty {
                    targetReciters.insert(lastReciter)
                }
                if let activeReciter = activeTrackReciter, !activeReciter.isEmpty {
                    targetReciters.insert(activeReciter)
                }
                if let defaultReciter = (try? engineRef.getAppSettings())?.defaultReciterId,
                   !defaultReciter.isEmpty
                {
                    targetReciters.insert(defaultReciter)
                }

                var jobs: [ArtworkPrefetchJob] = []
                var wroteLocalArtwork = false
                let fm = FileManager.default

                for surahId in targetSurahs.sorted() {
                    let filename = engineRef.widgetSurahArtworkFilename(surahId: surahId)
                    let targetFile = artworkDir.appendingPathComponent(filename)
                    guard !fm.fileExists(atPath: targetFile.path) else { continue }
                    if let urlStr = engineRef.carBuildSurahArtworkUrl(baseOverride: nil, surahId: surahId),
                       let url = URL(string: urlStr)
                    {
                        jobs.append(ArtworkPrefetchJob(filename: filename, url: url))
                    }
                }

                for reciterId in targetReciters.sorted() {
                    let filename = engineRef.widgetReciterArtworkFilename(reciterId: reciterId)
                    let targetFile = artworkDir.appendingPathComponent(filename)
                    guard !fm.fileExists(atPath: targetFile.path) else { continue }
                    guard let reciter = try? engineRef.reciter(id: reciterId) else { continue }

                    // Fast offline path: decode, crop, JPEG-encode, and atomically write off-main.
                    if let bundled = BayaanAssetResolver.shared.reciterPortraitImage(
                        slug: reciter.slug,
                        id: reciter.id,
                        name: reciter.name,
                        maxPixelSize: 300
                    ),
                       let jpeg = Self.aspectFillJPEG300(bundled)
                    {
                        if (try? jpeg.write(to: targetFile, options: .atomic)) != nil {
                            wroteLocalArtwork = true
                            continue
                        }
                    }

                    if let rawUrl = reciter.imageUrl,
                       !rawUrl.hasPrefix("data:"),
                       let url = URL(string: rawUrl)
                    {
                        jobs.append(ArtworkPrefetchJob(filename: filename, url: url))
                    }
                }

                return ArtworkPrefetchPlan(
                    artworkDir: artworkDir,
                    wroteLocalArtwork: wroteLocalArtwork,
                    remoteJobs: jobs
                )
            }.value

            guard let self, let plan else { return }

            // Even when cancelled: the newer prefetch finds these files and reloads nothing for them.
            if plan.wroteLocalArtwork {
                self.scheduleSync(
                    changedKinds: Self.artworkKinds,
                    delayMilliseconds: 100
                )
            }
            guard !Task.isCancelled else { return }

            let now = Date()
            for job in plan.remoteJobs {
                let urlKey = job.url.absoluteString
                if let failedAt = self.artworkFailures[urlKey],
                   now.timeIntervalSince(failedAt) < Self.artworkRetryBackoffSeconds
                {
                    continue
                }
                guard !self.artworkInFlight.contains(urlKey) else { continue }
                self.artworkInFlight.insert(urlKey)
                let targetFile = plan.artworkDir.appendingPathComponent(job.filename)
                let requestURL = job.url

                Task { @MainActor [weak self] in
                    let succeeded: Bool = await Task.detached(priority: .utility) {
                        guard let (data, response) = try? await URLSession.shared.data(from: requestURL),
                              let http = response as? HTTPURLResponse,
                              (200 ... 299).contains(http.statusCode),
                              let image = UIImage(data: data),
                              let cropped = Self.aspectFillJPEG300(image)
                        else { return false }
                        return (try? cropped.write(to: targetFile, options: .atomic)) != nil
                    }.value

                    guard let self else { return }
                    self.artworkInFlight.remove(urlKey)
                    if succeeded {
                        self.artworkFailures.removeValue(forKey: urlKey)
                        self.hasDownloadedArtwork = true
                    } else {
                        self.artworkFailures[urlKey] = Date()
                    }
                    // One rebuild and reload for the whole batch, not one for each file.
                    if self.artworkInFlight.isEmpty, self.hasDownloadedArtwork {
                        self.hasDownloadedArtwork = false
                        self.scheduleSync(
                            changedKinds: Self.artworkKinds,
                            delayMilliseconds: 150
                        )
                    }
                }
            }
        }
        #endif
    }

    #if os(iOS) && canImport(UIKit)
    private nonisolated static func aspectFillJPEG300(_ image: UIImage) -> Data? {
        let targetSize = CGSize(width: 300, height: 300)
        let scale = max(targetSize.width / max(1, image.size.width), targetSize.height / max(1, image.size.height))
        let scaledSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let origin = CGPoint(
            x: (targetSize.width - scaledSize.width) / 2.0,
            y: (targetSize.height - scaledSize.height) / 2.0
        )
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
        let rendered = renderer.image { _ in
            image.draw(in: CGRect(origin: origin, size: scaledSize))
        }
        return rendered.jpegData(compressionQuality: 0.85)
    }
    #endif

    // MARK: - POSIX `flock(queue.lock)` & Atomic I/O

    public nonisolated static func resolveWidgetsDirectory(
        suiteName: String = BayaanWidgetAppGroup.suiteName,
        overrideContainerURL: URL? = nil
    ) -> URL? {
        if let overrideContainerURL {
            return overrideContainerURL.appendingPathComponent(
                BayaanWidgetAppGroup.widgetsSubdirectory,
                isDirectory: true
            )
        }
        return FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: suiteName)?
            .appendingPathComponent(BayaanWidgetAppGroup.widgetsSubdirectory, isDirectory: true)
    }

    /// Bounded non-blocking `flock(LOCK_EX | LOCK_NB)` helper executed on `queueLockQueue`
    /// so suspended widget extensions can NEVER deadlock `@MainActor` or trigger `0xdead10cc`.
    private nonisolated static func withQueueLockAsync<T: Sendable>(
        suiteName: String,
        overrideContainerURL: URL?,
        maxWaitMs: Int = 200,
        _ body: @escaping @Sendable () -> T
    ) async -> T? {
        await withCheckedContinuation { continuation in
            queueLockQueue.async {
                let result = runWithQueueLockOffMainSync(
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainerURL,
                    maxWaitMs: maxWaitMs,
                    body
                )
                continuation.resume(returning: result)
            }
        }
    }

    private nonisolated static func runWithQueueLockOffMainSync<T>(
        suiteName: String,
        overrideContainerURL: URL?,
        maxWaitMs: Int,
        _ body: () -> T
    ) -> T? {
        guard let dir = resolveWidgetsDirectory(
            suiteName: suiteName,
            overrideContainerURL: overrideContainerURL
        ) else {
            return body()
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lockPath = dir.appendingPathComponent(BayaanWidgetAppGroup.lockFilename).path
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return body() }
        defer { close(fd) }

        let stepMs = 5
        let maxAttempts = max(1, maxWaitMs / stepMs)
        var acquired = false
        for attempt in 0 ..< maxAttempts {
            if flock(fd, LOCK_EX | LOCK_NB) == 0 {
                acquired = true
                break
            }
            let err = errno
            if err != EWOULDBLOCK && err != EAGAIN && err != EINTR {
                break
            }
            if attempt + 1 < maxAttempts {
                usleep(useconds_t(stepMs * 1_000))
            }
        }
        guard acquired else { return nil }
        defer { flock(fd, LOCK_UN) }
        return body()
    }

    private func withQueueLock<T>(_ body: () -> T) -> T? {
        Self.runWithQueueLockOffMainSync(
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL,
            maxWaitMs: 20,
            body
        )
    }

    @discardableResult
    private func writeAtomically(_ text: String, to fileURL: URL) -> Bool {
        Self.writeAtomicallyOffMain(text, to: fileURL)
    }

    @discardableResult
    private nonisolated static func writeAtomicallyOffMain(_ text: String, to fileURL: URL) -> Bool {
        guard let data = text.data(using: .utf8) else { return false }
        do {
            try data.write(to: fileURL, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}
