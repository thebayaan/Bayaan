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

    public init(from model: AdhkarSessionActivityStateModel) {
        self.listTitle = model.listTitle
        self.preview = model.preview
        self.position = model.position
        self.total = model.total
        self.isPlaying = model.isPlaying
        self.deepLink = model.deepLink
    }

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

/// Pluggable Live Activity driver bound by `BayaanApp` (Wave 4A connects concrete `ActivityKit`
/// `Activity<NowPlayingAttributes>` and `Activity<AdhkarSessionAttributes>`).
@MainActor
public protocol BayaanLiveActivityDriver: AnyObject {
    func updateNowPlaying(_ payload: BayaanNowPlayingLiveActivityPayload?)
    func updateAdhkarSession(_ payload: BayaanAdhkarSessionLiveActivityPayload?)
    func endAllActivities()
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

    public func updateAdhkarSession(_ payload: BayaanAdhkarSessionLiveActivityPayload?) {
        guard payload != lastAdhkarSession else { return }
        lastAdhkarSession = payload
        persist(payload, filename: "live-activity-adhkar.json")
    }

    public func endAllActivities() {
        updateNowPlaying(nil)
        updateAdhkarSession(nil)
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
    private var lastWrittenSnapshotJson: String?
    private var lastWrittenContentJson: String?
    private var lastWrittenCatalogJson: String?
    private var lastBuiltSnapshot: WidgetSnapshotModel?
    private var artworkFailures: [String: Date] = [:]
    private var artworkInFlight: Set<String> = []
    private var debounceTask: Task<Void, Never>?
    private var syncGeneration: UInt64 = 0
    private var isDrainingCommands: Bool = false

    private struct OffMainSnapshotSyncResult: Sendable {
        let snapshot: WidgetSnapshotModel
        let writtenSnapshotJson: String?
        let writtenContentJson: String?
        let writtenCatalogJson: String?
    }
    private var needsAnotherCommandDrain: Bool = false
    private var notificationObserver: NSObjectProtocol?
    private var darwinObserverRegistered: Bool = false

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

    public func startObserving() {
        if notificationObserver == nil {
            notificationObserver = NotificationCenter.default.addObserver(
                forName: BayaanWidgetAppGroup.commandQueuedNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.drainQueuedCommands()
                }
            }
        }
        registerDarwinNotificationIfNeeded()
    }

    public func stopObserving() {
        debounceTask?.cancel()
        debounceTask = nil
        if let observer = notificationObserver {
            NotificationCenter.default.removeObserver(observer)
            notificationObserver = nil
        }
        unregisterDarwinNotificationIfNeeded()
    }

    // MARK: - App Lifecycle Entrypoints

    /// Full foreground/boot synchronization:
    /// 1. Drain pending Tasbeeh taps from WidgetKit AppIntents into Rust `UserDb`.
    /// 2. Drain queued playback/bedtime/adhkar widget commands (60s staleness window in Rust).
    /// 3. Write updated Rust widget snapshots atomically & reload timelines.
    /// 4. Prefetch reciter artwork requested by widgets.
    public func handleAppBecameActive() {
        drainPendingTasbeeh()
        drainQueuedCommands()
        _ = drainPendingEvents()
        scheduleAsyncSync(changedKinds: nil, delayMilliseconds: 0, reloadAll: true) { [weak self] in
            self?.prefetchPendingArtwork()
        }
    }

    /// Background/resign flush so Lock Screen / StandBy / Home Screen widgets stay current.
    public func handleAppDidEnterBackground() {
        debounceTask?.cancel()
        debounceTask = nil
        syncSnapshots(changedKinds: nil, reloadAll: false)
    }

    /// Debounced snapshot write triggered by playback, reading progress, collection, or settings changes.
    /// Runs artwork directory scan, Rust SQLite snapshot construction, atomic file writes, and
    /// WidgetKit/ControlCenter XPC reloads off the main thread (`Task.detached(priority: .utility)`),
    /// hopping back to `@MainActor` ONLY to update cached state and sync Live Activities.
    public func scheduleSync(
        changedKinds: [WidgetKindModel]? = nil,
        delayMilliseconds: UInt64 = 250
    ) {
        scheduleAsyncSync(
            changedKinds: changedKinds,
            delayMilliseconds: delayMilliseconds,
            reloadAll: false,
            onComplete: nil
        )
    }

    private func scheduleAsyncSync(
        changedKinds: [WidgetKindModel]?,
        delayMilliseconds: UInt64,
        reloadAll: Bool,
        onComplete: (@MainActor () -> Void)?
    ) {
        debounceTask?.cancel()
        syncGeneration &+= 1
        let targetGeneration = syncGeneration
        debounceTask = Task { @MainActor [weak self] in
            if delayMilliseconds > 0 {
                try? await Task.sleep(for: .milliseconds(Int64(delayMilliseconds)))
            }
            guard !Task.isCancelled, let self, self.syncGeneration == targetGeneration else { return }

            let engineRef = self.engine
            let suiteName = self.appGroupSuiteName
            let overrideContainer = self.overrideContainerURL
            let configuredControlId = self.configuredPlaySurahControlId
            let adhkarEnabled = self.adhkarFeatureEnabled
            let bedtimeEnabled = self.bedtimeFeatureEnabled
            let prevSnapshotJson = self.lastWrittenSnapshotJson
            let prevContentJson = self.lastWrittenContentJson
            let prevCatalogJson = self.lastWrittenCatalogJson
            let time = LocalTimeContext.now()

            let result = await Task.detached(priority: .utility) {
                Self.buildPersistAndReloadOffMain(
                    engine: engineRef,
                    suiteName: suiteName,
                    overrideContainerURL: overrideContainer,
                    configuredPlaySurahControlId: configuredControlId,
                    adhkarFeatureEnabled: adhkarEnabled,
                    bedtimeFeatureEnabled: bedtimeEnabled,
                    prevSnapshotJson: prevSnapshotJson,
                    prevContentJson: prevContentJson,
                    prevCatalogJson: prevCatalogJson,
                    changedKinds: changedKinds,
                    reloadAll: reloadAll,
                    time: time
                )
            }.value

            guard !Task.isCancelled, self.syncGeneration == targetGeneration else { return }
            if let result {
                self.lastBuiltSnapshot = result.snapshot
                self.lastSnapshotGeneratedAtMs = result.snapshot.generatedAtMs
                if let written = result.writtenSnapshotJson {
                    self.lastWrittenSnapshotJson = written
                }
                if let written = result.writtenContentJson {
                    self.lastWrittenContentJson = written
                }
                if let written = result.writtenCatalogJson {
                    self.lastWrittenCatalogJson = written
                }
                self.syncLiveActivities(from: result.snapshot)
            }
            onComplete?()
        }
    }

    // MARK: - Rust Snapshot Sync (`buildWidgetSnapshot` + `widgetExpandReloadCascades`)

    @discardableResult
    public func syncSnapshots(
        changedKinds: [WidgetKindModel]? = nil,
        reloadAll: Bool = false,
        time: LocalTimeContext = .now()
    ) -> WidgetSnapshotModel? {
        syncGeneration &+= 1
        guard let result = Self.buildPersistAndReloadOffMain(
            engine: engine,
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL,
            configuredPlaySurahControlId: configuredPlaySurahControlId,
            adhkarFeatureEnabled: adhkarFeatureEnabled,
            bedtimeFeatureEnabled: bedtimeFeatureEnabled,
            prevSnapshotJson: lastWrittenSnapshotJson,
            prevContentJson: lastWrittenContentJson,
            prevCatalogJson: lastWrittenCatalogJson,
            changedKinds: changedKinds,
            reloadAll: reloadAll,
            time: time
        ) else {
            return nil
        }

        lastBuiltSnapshot = result.snapshot
        lastSnapshotGeneratedAtMs = result.snapshot.generatedAtMs
        if let written = result.writtenSnapshotJson {
            lastWrittenSnapshotJson = written
        }
        if let written = result.writtenContentJson {
            lastWrittenContentJson = written
        }
        if let written = result.writtenCatalogJson {
            lastWrittenCatalogJson = written
        }

        // Update Live Activities (NowPlaying & AdhkarSession) directly from Rust bundle.
        syncLiveActivities(from: result.snapshot)

        return result.snapshot
    }

    private nonisolated static func buildPersistAndReloadOffMain(
        engine: any BayaanEngineProtocol,
        suiteName: String,
        overrideContainerURL: URL?,
        configuredPlaySurahControlId: UInt16?,
        adhkarFeatureEnabled: Bool,
        bedtimeFeatureEnabled: Bool,
        prevSnapshotJson: String?,
        prevContentJson: String?,
        prevCatalogJson: String?,
        changedKinds: [WidgetKindModel]?,
        reloadAll: Bool,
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

        var anyFileChanged = false
        var writtenSnapshotJson: String?
        var writtenContentJson: String?
        var writtenCatalogJson: String?

        if let dir {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

            if snapshot.snapshotJson != prevSnapshotJson, !snapshot.snapshotJson.isEmpty {
                if writeAtomicallyOffMain(snapshot.snapshotJson, to: dir.appendingPathComponent(BayaanWidgetAppGroup.snapshotFilename)) {
                    writtenSnapshotJson = snapshot.snapshotJson
                    anyFileChanged = true
                }
            }
            if snapshot.contentJson != prevContentJson, !snapshot.contentJson.isEmpty {
                if writeAtomicallyOffMain(snapshot.contentJson, to: dir.appendingPathComponent(BayaanWidgetAppGroup.contentFilename)) {
                    writtenContentJson = snapshot.contentJson
                    anyFileChanged = true
                }
            }
            if snapshot.catalogJson != prevCatalogJson, !snapshot.catalogJson.isEmpty {
                if writeAtomicallyOffMain(snapshot.catalogJson, to: dir.appendingPathComponent(BayaanWidgetAppGroup.catalogFilename)) {
                    writtenCatalogJson = snapshot.catalogJson
                    anyFileChanged = true
                }
            }
        }

        // Trigger WidgetKit & ControlCenter reloads via Rust's exact cascade table.
        if reloadAll {
            reloadAllWidgetTimelinesOffMain()
        } else if anyFileChanged || changedKinds != nil {
            let kinds = changedKinds ?? snapshot.coveredIosWidgets
            let plan = engine.widgetExpandReloadCascades(kinds: kinds)
            reloadWidgetCascadeOffMain(plan)
        }

        return OffMainSnapshotSyncResult(
            snapshot: snapshot,
            writtenSnapshotJson: writtenSnapshotJson,
            writtenContentJson: writtenContentJson,
            writtenCatalogJson: writtenCatalogJson
        )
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

        if let adhkar = liveActivities.adhkarSession {
            liveActivityDriver.updateAdhkarSession(BayaanAdhkarSessionLiveActivityPayload(from: adhkar))
        } else {
            liveActivityDriver.updateAdhkarSession(nil)
        }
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

        if let session = AdhkarPlaybackCoordinator.shared.session,
           let current = AdhkarPlaybackCoordinator.shared.currentItem
        {
            let payload = BayaanAdhkarSessionLiveActivityPayload(
                listTitle: session.listTitle,
                preview: current.preview,
                position: session.index + 1,
                total: UInt32(max(1, session.items.count)),
                isPlaying: session.status == .playing,
                deepLink: "bayaan://adhkar-playing"
            )
            liveActivityDriver.updateAdhkarSession(payload)
        } else {
            liveActivityDriver.updateAdhkarSession(nil)
        }
    }

    // MARK: - Drain Pending Widget Tasbeeh (`drainPendingWidgetTasbeehDetailed`)

    @discardableResult
    public func drainPendingTasbeeh(time: LocalTimeContext = .now()) -> TasbeehReconciliationReportModel? {
        // Atomically read-and-clear inside a single `flock` (`BayaanWidgetsModule.swift:34-41, 108`)
        // to eliminate the TOCTOU lost-update race when a widget tap arrives during reconciliation.
        let pendingJson: String? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            defaults.removeObject(forKey: BayaanWidgetAppGroup.pendingTasbeehKey)
            return raw?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? raw : nil
        }

        guard let pendingJson else { return nil }
        guard let report = try? engine.drainPendingWidgetTasbeehDetailed(pendingJson: pendingJson, time: time) else {
            // Restore unapplied entries safely without clobbering any newer taps written concurrently.
            withQueueLock {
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
            syncSnapshots(changedKinds: [.tasbeeh, .bayaanNow], reloadAll: false, time: time)
        }
        return report
    }

    // MARK: - Drain Pending Widget Analytics Events (`widgets.pendingEvents`, `M9-M2`)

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
        }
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

    /// Re-entrant drain of `widgets.commandQueue` using POSIX `flock(queue.lock)` and Rust's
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

        let extracted: (rawJson: String, handledThrough: Int64)? = withQueueLock {
            guard let defaults else { return nil }
            let raw = defaults.string(forKey: BayaanWidgetAppGroup.commandQueueKey) ?? ""
            guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            let handled = Int64(defaults.double(forKey: BayaanWidgetAppGroup.commandsHandledThroughKey))
            defaults.removeObject(forKey: BayaanWidgetAppGroup.commandQueueKey)
            return (raw, handled)
        }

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
                withQueueLock {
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
            syncSnapshots(changedKinds: cascade.widgets, reloadAll: false)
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
            if playing {
                player.dispatch(.play)
            } else {
                player.dispatch(.pause)
            }

        case let .playTrack(surahId, reciterId, rewayatId, ayah):
            playSurahTrack(
                surahId: surahId,
                reciterId: reciterId,
                rewayatId: rewayatId,
                ayah: ayah,
                player: player
            )

        case let .playReciter(reciterId):
            playReciterDefaultSurah(reciterId: reciterId, player: player)

        case let .playPlaylist(playlistId, itemId):
            playWidgetPlaylist(playlistId: playlistId, itemId: itemId, player: player)

        case let .startBedtime(surahId, reciterId, sleepMinutes, ambient):
            playSurahTrack(
                surahId: surahId,
                reciterId: reciterId,
                rewayatId: nil,
                ayah: nil,
                player: player
            )
            if sleepMinutes > 0 {
                player.setSleepTimer(minutes: Int(sleepMinutes))
            }
            if let ambient, let track = AmbientSoundTrack(rawValue: ambient.rawValue) {
                for existing in AmbientSoundTrack.allCases {
                    player.ambientMixer.setTrackEnabled(existing, enabled: existing == track)
                }
                player.ambientMixer.setMasterEnabled(true)
            }

        case let .playAdhkar(superId, dhikrId):
            if let dhikrId, !dhikrId.isEmpty {
                AdhkarPlaybackCoordinator.shared.pressCard(
                    listId: superId,
                    dhikrId: dhikrId,
                    engine: engine,
                    player: player
                )
            } else {
                AdhkarPlaybackCoordinator.shared.pressPlayAll(
                    listId: superId,
                    engine: engine,
                    player: player
                )
            }

        case let .setAdhkarPlayback(playing):
            let store = AdhkarPlaybackCoordinator.shared
            if let session = store.session {
                let isCurrentlyPlaying = session.status == .playing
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

    private func playSurahTrack(
        surahId: UInt16,
        reciterId: String?,
        rewayatId: String?,
        ayah: UInt16?,
        player: BayaanAudioPlayer
    ) {
        let clampedSurah = max(UInt16(1), min(UInt16(114), surahId))
        guard let surah = try? engine.surah(number: clampedSurah) else { return }

        let resolvedReciter: CatalogReciter? = {
            if let reciterId, !reciterId.isEmpty,
               let exact = try? engine.reciter(id: reciterId)
            {
                return exact
            }
            return try? engine.reciter(id: BayaanAudioPlayer.defaultReciterId)
        }()

        let chosenReciterId = resolvedReciter?.id ?? reciterId ?? BayaanAudioPlayer.defaultReciterId
        let chosenReciterName = resolvedReciter?.name ?? BayaanAudioPlayer.defaultReciterName
        let chosenRewayah = resolvedReciter?.rewayat.first(where: {
            if let rewayatId, !rewayatId.isEmpty { return $0.id == rewayatId }
            return $0.surahList.contains(clampedSurah)
        }) ?? resolvedReciter?.rewayat.first

        let chosenRewayahId = chosenRewayah?.id ?? rewayatId ?? BayaanAudioPlayer.defaultRewayahId
        let chosenServer = chosenRewayah?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer

        player.playSurah(
            surah,
            reciterId: chosenReciterId,
            reciterName: chosenReciterName,
            rewayahId: chosenRewayahId,
            audioBaseUrl: chosenServer,
            rewayahSubtitle: chosenRewayah?.displayName,
            seekToAyah: ayah
        )
    }

    private func playReciterDefaultSurah(reciterId: String, player: BayaanAudioPlayer) {
        let reciter = try? engine.reciter(id: reciterId)
        let firstAvailable = reciter?.rewayat.first?.surahList.first ?? 1
        playSurahTrack(
            surahId: firstAvailable,
            reciterId: reciterId,
            rewayatId: reciter?.rewayat.first?.id,
            ayah: nil,
            player: player
        )
    }

    private func playWidgetPlaylist(playlistId: String, itemId: String?, player: BayaanAudioPlayer) {
        let playlists = (try? engine.listPlaylists()) ?? []
        guard let playlist = playlists.first(where: { $0.id == playlistId }) else { return }
        let items = (try? engine.listPlaylistTracks(playlistId: playlist.id)) ?? []
        guard !items.isEmpty else { return }

        var tracks: [AudioTrack] = []
        tracks.reserveCapacity(items.count)

        var startIndex = 0
        for (idx, item) in items.enumerated() {
            if let itemId, item.id == itemId {
                startIndex = tracks.count
            }
            if let track = makeAudioTrack(
                surahId: item.surahNumber,
                reciterId: item.reciterId,
                rewayatId: item.rewayatId,
                itemIndex: idx
            ) {
                tracks.append(track)
            }
        }
        guard !tracks.isEmpty else { return }

        // Rotate queue so tapped `itemId` plays immediately while preserving playlist wrap-around.
        if startIndex > 0, startIndex < tracks.count {
            let head = Array(tracks[startIndex...])
            let tail = Array(tracks[..<startIndex])
            tracks = head + tail
        }
        player.playPlaylist(tracks: tracks, startIndex: 0, autoPlay: true)
    }

    private func makeAudioTrack(
        surahId: UInt16,
        reciterId: String?,
        rewayatId: String?,
        itemIndex _: Int
    ) -> AudioTrack? {
        guard let surah = try? engine.surah(number: surahId) else { return nil }
        let reciter = reciterId.flatMap { try? engine.reciter(id: $0) }
            ?? (try? engine.reciter(id: BayaanAudioPlayer.defaultReciterId))
        let chosenReciterId = reciter?.id ?? reciterId ?? BayaanAudioPlayer.defaultReciterId
        let chosenReciterName = reciter?.name ?? BayaanAudioPlayer.defaultReciterName
        let rewayah = reciter?.rewayat.first(where: {
            if let rewayatId, !rewayatId.isEmpty { return $0.id == rewayatId }
            return $0.surahList.contains(surahId)
        }) ?? reciter?.rewayat.first
        let chosenRewayahId = rewayah?.id ?? rewayatId ?? BayaanAudioPlayer.defaultRewayahId
        let serverUrl = rewayah?.serverUrl ?? BayaanAudioPlayer.defaultAudioServer
        let urlString = (try? engine.buildSurahAudioUrlFromServer(
            serverUrl: serverUrl,
            rewayatId: chosenRewayahId,
            surah: surah.id
        )) ?? "\(serverUrl.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(String(format: "%03d", surah.id)).mp3"

        return AudioTrack(
            id: "\(chosenReciterId)-\(chosenRewayahId)-\(surah.id)",
            source: .main,
            title: surah.name,
            subtitle: rewayah?.displayName ?? surah.nameArabic,
            artist: chosenReciterName,
            url: urlString,
            durationMs: UInt64(surah.versesCount) * 8_000,
            surah: surah.id,
            ayah: 1,
            localPath: nil,
            reciterId: chosenReciterId,
            rewayahId: chosenRewayahId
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

    /// Reads `widgets.artworkRequests` JSON string via Rust `widgetParseArtworkRequests`, combines
    /// with default surahs (`[1, 18, 36, 56, 67]`) and active snapshot tracks, and caches missing
    /// 300×300 JPEG (0.85) artwork files into `<AppGroup>/widgets/artwork/` (`M9-M2`).
    public func prefetchPendingArtwork() {
        #if os(iOS) && canImport(UIKit)
        let rawJson: String = withQueueLock {
            guard let defaults else { return "{}" }
            return defaults.string(forKey: BayaanWidgetAppGroup.artworkRequestsKey) ?? "{}"
        }
        let parsedRequests = engine.widgetParseArtworkRequests(rawJson: rawJson)
        guard let dir = Self.resolveWidgetsDirectory(
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL
        ) else { return }
        let artworkDir = dir.appendingPathComponent(BayaanWidgetAppGroup.artworkSubdirectory, isDirectory: true)
        try? FileManager.default.createDirectory(at: artworkDir, withIntermediateDirectories: true)

        var targetSurahs = Set(engine.widgetDefaultArtworkSurahIds())
        targetSurahs.formUnion(parsedRequests.surahIds)
        if let lastSurah = lastBuiltSnapshot?.lastListened?.surahNumber, (1...114).contains(lastSurah) {
            targetSurahs.insert(lastSurah)
        }
        if let currentSurah = player?.playbackState.currentTrack?.surah, (1...114).contains(currentSurah) {
            targetSurahs.insert(currentSurah)
        }

        var targetReciters = Set(parsedRequests.reciterIds)
        if let lastReciter = lastBuiltSnapshot?.lastListened?.reciterId, !lastReciter.isEmpty {
            targetReciters.insert(lastReciter)
        }
        if let activeReciter = player?.playbackState.currentTrack?.reciterId, !activeReciter.isEmpty {
            targetReciters.insert(activeReciter)
        }
        if let defaultReciter = (try? engine.getAppSettings())?.defaultReciterId, !defaultReciter.isEmpty {
            targetReciters.insert(defaultReciter)
        }

        var jobs: [(filename: String, url: URL)] = []
        var wroteLocalArtwork = false

        for surahId in targetSurahs.sorted() {
            let filename = engine.widgetSurahArtworkFilename(surahId: surahId)
            let targetFile = artworkDir.appendingPathComponent(filename)
            guard !FileManager.default.fileExists(atPath: targetFile.path) else { continue }
            if let urlStr = engine.carBuildSurahArtworkUrl(baseOverride: nil, surahId: surahId),
               let url = URL(string: urlStr)
            {
                jobs.append((filename, url))
            }
        }

        for reciterId in targetReciters.sorted() {
            let filename = engine.widgetReciterArtworkFilename(reciterId: reciterId)
            let targetFile = artworkDir.appendingPathComponent(filename)
            guard !FileManager.default.fileExists(atPath: targetFile.path) else { continue }
            guard let reciter = try? engine.reciter(id: reciterId) else { continue }

            // Fast offline path: crop bundled reciter portrait directly into App Group artwork cache.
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
                jobs.append((filename, url))
            }
        }

        if wroteLocalArtwork {
            scheduleSync(
                changedKinds: [.quickSurah, .pinnedReciter, .continueReading, .continueListening],
                delayMilliseconds: 100
            )
        }

        let now = Date()
        for job in jobs {
            let urlKey = job.url.absoluteString
            if let failedAt = artworkFailures[urlKey],
               now.timeIntervalSince(failedAt) < Self.artworkRetryBackoffSeconds
            {
                continue
            }
            guard !artworkInFlight.contains(urlKey) else { continue }
            artworkInFlight.insert(urlKey)
            let targetFile = artworkDir.appendingPathComponent(job.filename)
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
                    self.scheduleSync(
                        changedKinds: [.quickSurah, .pinnedReciter, .continueReading, .continueListening],
                        delayMilliseconds: 150
                    )
                } else {
                    self.artworkFailures[urlKey] = Date()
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

    private func withQueueLock<T>(_ body: () -> T) -> T {
        guard let dir = Self.resolveWidgetsDirectory(
            suiteName: appGroupSuiteName,
            overrideContainerURL: overrideContainerURL
        ) else {
            return body()
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let lockPath = dir.appendingPathComponent(BayaanWidgetAppGroup.lockFilename).path
        let fd = open(lockPath, O_CREAT | O_RDWR, 0o600)
        guard fd >= 0 else { return body() }
        defer {
            flock(fd, LOCK_UN)
            close(fd)
        }
        flock(fd, LOCK_EX)
        return body()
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

    // MARK: - Darwin Cross-Process Notification (AppIntent -> App)

    private func registerDarwinNotificationIfNeeded() {
        #if os(iOS)
        guard !darwinObserverRegistered else { return }
        darwinObserverRegistered = true
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        CFNotificationCenterAddObserver(
            center,
            observer,
            { _, observerPtr, _, _, _ in
                guard let observerPtr else { return }
                let bridge = Unmanaged<BayaanWidgetSyncBridge>.fromOpaque(observerPtr).takeUnretainedValue()
                Task { @MainActor in
                    bridge.drainQueuedCommands()
                }
            },
            BayaanWidgetAppGroup.darwinCommandQueuedName as CFString,
            nil,
            .deliverImmediately
        )
        #endif
    }

    private func unregisterDarwinNotificationIfNeeded() {
        #if os(iOS)
        guard darwinObserverRegistered else { return }
        darwinObserverRegistered = false
        let center = CFNotificationCenterGetDarwinNotifyCenter()
        let observer = UnsafeMutableRawPointer(Unmanaged.passUnretained(self).toOpaque())
        CFNotificationCenterRemoveObserver(
            center,
            observer,
            CFNotificationName(BayaanWidgetAppGroup.darwinCommandQueuedName as CFString),
            nil
        )
        #endif
    }
}
