import BayaanCoreModels
import Network
import Observation
import SwiftUI

// MARK: - Native PostHog HTTP Batch Client (`M8-B2`)

public typealias TelemetryHTTPTransport = @Sendable (URLRequest) async throws -> (Data, URLResponse)

/// One value of an event's properties (`Record<string, string | number | boolean | null>`).
public enum AnalyticsPropertyValue: Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case null

    fileprivate var jsonObject: Any {
        switch self {
        case let .string(value): return value
        case let .int(value): return value
        // JSONSerialization raises an exception for NaN and infinity.
        case let .double(value): return value.isFinite ? value as Any : NSNull()
        case let .bool(value): return value
        case .null: return NSNull()
        }
    }
}

extension AnalyticsPropertyValue: ExpressibleByStringLiteral {
    public init(stringLiteral value: String) {
        self = .string(value)
    }
}

extension AnalyticsPropertyValue: Decodable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }
}

extension AnalyticsPropertyValue: Encodable {
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value): try container.encode(value)
        case let .int(value): try container.encode(value)
        // JSONEncoder refuses NaN and infinity.
        case let .double(value) where value.isFinite: try container.encode(value)
        case let .bool(value): try container.encode(value)
        case .double, .null: try container.encodeNil()
        }
    }
}

/// Whether a failed request can succeed later. Other statuses, such as a wrong key, never will.
func isRetryableTelemetryStatus(_ statusCode: Int) -> Bool {
    statusCode == 408 || statusCode == 429 || statusCode >= 500
}

/// A key or address from the environment, as `CatalogSyncConfiguration` reads its own, or from Info.plist,
/// where a build without keys has empty text.
func telemetrySetting(
    _ name: String,
    environment: [String: String] = ProcessInfo.processInfo.environment,
    info: [String: Any] = Bundle.main.infoDictionary ?? [:]
) -> String? {
    [environment[name], info[name] as? String]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first { !$0.isEmpty }
}

/// Native Swift PostHog HTTP `/batch/` client obeying Rust `TelemetryConfigModel`
/// (`host: https://us.i.posthog.com`, `flushAt: 20`, `flushIntervalMs: 30_000`, `platform: "mobile"`,
/// fail-closed `optOut` default, anonymous device ID persisted in Rust `UserDb` — zero `UserDefaults`).
@MainActor
public final class BayaanPostHogClient {
    public struct QueuedEvent: Equatable, Codable, Sendable {
        /// Lets PostHog drop an event that is sent again after an answer got lost.
        public let uuid: String
        public let event: String
        public let distinctId: String
        public let properties: [String: AnalyticsPropertyValue]
        public let timestampISO8601: String
    }

    public let host: String
    public let apiKey: String
    public let flushAt: Int
    public let flushIntervalMs: UInt64
    public let platform: String
    public let distinctId: String

    public private(set) var isOptedIn: Bool
    public private(set) var queuedEvents: [QueuedEvent] = []
    public private(set) var sentBatchCount: Int = 0

    private let transport: TelemetryHTTPTransport
    private var flushTimerTask: Task<Void, Never>?
    /// After a failed flush only the timer sends again, not every new event.
    private var isWaitingToRetry = false
    /// Goes up at each opt-out, so a request that fails afterwards does not bring its events back.
    private var optOutCount = 0
    private let queueFile: TelemetryQueueFile<QueuedEvent>?
    /// Events of requests on their way. They stay stored until the answer is there.
    private var eventsBeingSent: [QueuedEvent] = []
    /// The stored events are read at the first opt-in. Nothing may replace them before.
    private var hasReadQueueFile = false
    private var saveTask: Task<Void, Never>?

    /// Limit of the React Native SDK (`maxQueueSize`). The oldest events go first.
    static let maxQueueSize = 1_000

    private static let deviceIdPrefKey = "analytics.device_id"

    public init(
        config: TelemetryConfigModel,
        engine: any BayaanEngineProtocol,
        apiKey: String? = nil,
        queueDirectory: URL? = nil,
        transport: TelemetryHTTPTransport? = nil
    ) {
        // Only the walks with a server of their own set another address.
        self.host = (telemetrySetting("BAYAAN_POSTHOG_HOST", info: [:]) ?? config.posthogHost)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.apiKey = apiKey
            ?? telemetrySetting("BAYAAN_POSTHOG_API_KEY")
            ?? ""
        // A build without a key can never send, so it stores nothing either.
        self.queueFile = self.apiKey.isEmpty
            ? nil
            : queueDirectory.map { TelemetryQueueFile(directory: $0, name: "events") }
        self.flushAt = max(1, Int(config.posthogFlushAt))
        self.flushIntervalMs = max(1_000, config.posthogFlushIntervalMs)
        self.platform = config.posthogPlatform
        self.isOptedIn = !config.analyticsOptOutDefault
        self.distinctId = Self.loadOrCreateDeviceId(engine: engine)
        self.transport = transport ?? { request in
            try await URLSession.shared.data(for: request)
        }
    }

    deinit {
        flushTimerTask?.cancel()
        saveTask?.cancel()
    }

    public func optIn() {
        isOptedIn = true
        guard !hasReadQueueFile else { return }
        hasReadQueueFile = true
        let stored = queueFile?.load() ?? []
        guard !stored.isEmpty else { return }
        queuedEvents.insert(contentsOf: stored, at: 0)
        trimQueue()
        scheduleIntervalFlushIfNeeded()
    }

    public func optOut() {
        isOptedIn = false
        optOutCount += 1
        isWaitingToRetry = false
        queuedEvents.removeAll()
        eventsBeingSent.removeAll()
        flushTimerTask?.cancel()
        flushTimerTask = nil
        hasReadQueueFile = true
        saveQueue()
    }

    private func saveQueue() {
        saveTask?.cancel()
        saveTask = nil
        guard hasReadQueueFile else { return }
        queueFile?.save(eventsBeingSent + queuedEvents)
    }

    /// Several events in a row are stored once.
    private func scheduleSave() {
        guard queueFile != nil, saveTask == nil else { return }
        saveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.saveQueue()
        }
    }

    public func applyOptIn(_ enabled: Bool) {
        if enabled {
            optIn()
        } else {
            optOut()
        }
    }

    @discardableResult
    public func capture(event: String, properties: [String: String] = [:]) -> Bool {
        capture(event: event, properties: properties.mapValues { AnalyticsPropertyValue.string($0) }, timestamp: nil)
    }

    /// `timestamp` dates an event that happened earlier, such as one queued by a widget.
    @discardableResult
    public func capture(
        event: String,
        properties: [String: AnalyticsPropertyValue],
        timestamp: Date? = nil
    ) -> Bool {
        guard isOptedIn else { return false }
        var merged = properties
        merged["platform"] = .string(platform)
        merged["$lib"] = .string("bayaan-ios-native")
        merged["app_version"] = .string(SettingsAppVersion.semanticVersion)
        let item = QueuedEvent(
            uuid: UUID().uuidString.lowercased(),
            event: event,
            distinctId: distinctId,
            properties: merged,
            timestampISO8601: Self.iso8601String(timestamp ?? Date())
        )
        queuedEvents.append(item)
        trimQueue()
        // A build without a key can never send.
        guard !apiKey.isEmpty else { return true }
        scheduleSave()
        if queuedEvents.count >= flushAt, !isWaitingToRetry {
            Task { @MainActor [weak self] in
                await self?.flush()
            }
        } else {
            scheduleIntervalFlushIfNeeded()
        }
        return true
    }

    public func captureLifecycleEvent(
        _ event: AnalyticsLifecycleEventKind,
        properties: [String: AnalyticsPropertyValue] = [:]
    ) {
        let name: String
        switch event {
        case .appOpened: name = "app_opened"
        case .appBackgrounded: name = "app_backgrounded"
        }
        let enqueued = capture(event: name, properties: properties, timestamp: nil)
        if enqueued && event == .appBackgrounded {
            // iOS may end the app from here on without another word.
            saveQueue()
            Task { @MainActor [weak self] in
                await self?.flush()
            }
        }
    }

    @discardableResult
    public func flush() async -> Bool {
        flushTimerTask?.cancel()
        flushTimerTask = nil
        guard isOptedIn, !queuedEvents.isEmpty else {
            if !isOptedIn { queuedEvents.removeAll() }
            return false
        }
        guard !apiKey.isEmpty, let url = URL(string: "\(host)/batch/") else {
            return false
        }
        let batch = queuedEvents
        let optOutCountAtStart = optOutCount
        queuedEvents.removeAll()

        let serializedBatch: [[String: Any]] = batch.map { item in
            [
                "uuid": item.uuid,
                "event": item.event,
                "distinct_id": item.distinctId,
                "properties": item.properties.mapValues { $0.jsonObject },
                "timestamp": item.timestampISO8601,
            ]
        }
        let payload: [String: Any] = [
            "api_key": apiKey,
            "batch": serializedBatch,
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            return false
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.timeoutInterval = 15
        request.httpBody = body

        eventsBeingSent.append(contentsOf: batch)
        defer {
            let sentIds = Set(batch.map(\.uuid))
            eventsBeingSent.removeAll { sentIds.contains($0.uuid) }
            saveQueue()
        }
        do {
            let (_, response) = try await transport(request)
            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                if isRetryableTelemetryStatus(http.statusCode), optOutCount == optOutCountAtStart {
                    requeue(batch)
                }
                return false
            }
            isWaitingToRetry = false
            sentBatchCount += 1
            return true
        } catch {
            if optOutCount == optOutCountAtStart {
                requeue(batch)
            }
            return false
        }
    }

    private func requeue(_ batch: [QueuedEvent]) {
        queuedEvents.insert(contentsOf: batch, at: 0)
        trimQueue()
        isWaitingToRetry = true
        scheduleIntervalFlushIfNeeded()
    }

    private func trimQueue() {
        if queuedEvents.count > Self.maxQueueSize {
            queuedEvents.removeFirst(queuedEvents.count - Self.maxQueueSize)
        }
    }

    private func scheduleIntervalFlushIfNeeded() {
        guard flushTimerTask == nil else { return }
        let delayNs = flushIntervalMs * 1_000_000
        flushTimerTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delayNs)
            guard !Task.isCancelled, let self else { return }
            self.flushTimerTask = nil
            await self.flush()
        }
    }

    private static func loadOrCreateDeviceId(engine: any BayaanEngineProtocol) -> String {
        if let raw = try? engine.getPreference(key: deviceIdPrefKey) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let unwrapped: String
            if trimmed.hasPrefix("\""), trimmed.hasSuffix("\""),
               let data = trimmed.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(String.self, from: data)
            {
                unwrapped = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                unwrapped = trimmed
            }
            if !unwrapped.isEmpty {
                return unwrapped
            }
        }
        let generated = UUID().uuidString.lowercased()
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: deviceIdPrefKey, value: generated, updatedAtMs: nowMs)
        return generated
    }

    private static func iso8601String(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

// MARK: - Fail-Closed Analytics & Telemetry Coordinator (PostHog + Sentry via Rust)

/// Production Swift telemetry coordinator over Rust's `settingsTelemetryConfig`,
/// `settingsEvaluateAnalyticsPolicy`, `settingsAnalyticsLifecycleOnMount`,
/// `settingsAnalyticsLifecycleTransition`, and `settingsSentryReleaseTag` (`M8-B2`).
///
/// Guarantees fail-closed behavior before `AppSettingsStore.hasHydratedAnalyticsConsent` flips `true`,
/// automatically wires native `BayaanPostHogClient` + fail-closed `BayaanSentryClient`, and sends
/// `app_opened` only once a window is active, not at a CarPlay or other background launch.
@MainActor
@Observable
public final class BayaanAnalyticsPolicyCoordinator {
    public let settingsStore: AppSettingsStore
    public let buildAnalyticsEnabled: Bool
    public let telemetryConfig: TelemetryConfigModel
    public let postHogClient: BayaanPostHogClient
    public let sentryClient: BayaanSentryClient

    public private(set) var posthogAttached: Bool = false
    public private(set) var wasBackgrounded: Bool = false

    public var onApplyPostHogOptIn: ((Bool) -> Void)?
    public var onCaptureLifecycleEvent: ((AnalyticsLifecycleEventKind) -> Void)?

    /// Milliseconds listened since the process started. `total_listen_ms` is left out until the
    /// player supplies it.
    public var listenedMsSinceLaunch: (() -> Int)?

    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var sessionStartedAt: Date
    @ObservationIgnored private var listenedMsAtSessionStart = 0
    @ObservationIgnored private var reportsBeforeConsent: [CrashReport] = []
    #if canImport(MetricKit)
    @ObservationIgnored private var crashReceiver: CrashReportReceiver?
    #endif

    /// Where the app keeps what could not be sent yet. Without a directory nothing is stored.
    public static var defaultQueueDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("telemetry", isDirectory: true)
    }

    /// The app creates this in `App.init`, before UIKit knows the application state, so a launch
    /// counts as a background one until `handleLifecycleState(.active)`.
    public init(
        settingsStore: AppSettingsStore,
        buildAnalyticsEnabled: Bool? = nil,
        initialLifecycleState: AppLifecycleStateKind = .background,
        postHogApiKey: String? = nil,
        sentryDsn: String? = nil,
        queueDirectory: URL? = nil,
        postHogTransport: TelemetryHTTPTransport? = nil,
        sentryTransport: TelemetryHTTPTransport? = nil,
        autoAttachDefaultClients: Bool = true,
        now: @escaping () -> Date = { Date() }
    ) {
        let infoEnabled = (Bundle.main.object(forInfoDictionaryKey: "BAYAAN_ANALYTICS_ENABLED") as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        let envEnabled = (ProcessInfo.processInfo.environment["BAYAAN_ANALYTICS_ENABLED"] ?? infoEnabled) != "false"
        let resolvedBuildEnabled = buildAnalyticsEnabled ?? envEnabled
        let config = settingsStore.engine.settingsTelemetryConfig()
        let meta = settingsStore.engine.settingsAboutMetadata()
        let releaseTag = settingsStore.engine.settingsSentryReleaseTag(
            appId: meta.iosBundleId,
            semanticVersion: SettingsAppVersion.semanticVersion,
            buildNumber: SettingsAppVersion.buildNumber
        )

        self.now = now
        self.sessionStartedAt = now()
        self.settingsStore = settingsStore
        self.buildAnalyticsEnabled = resolvedBuildEnabled
        self.telemetryConfig = config
        self.postHogClient = BayaanPostHogClient(
            config: config,
            engine: settingsStore.engine,
            apiKey: postHogApiKey,
            queueDirectory: queueDirectory,
            transport: postHogTransport
        )
        self.sentryClient = BayaanSentryClient(
            config: config,
            releaseTag: releaseTag,
            dist: SettingsAppVersion.buildNumber,
            dsn: sentryDsn,
            userId: postHogClient.distinctId,
            queueDirectory: queueDirectory,
            transport: sentryTransport
        )

        let mountStep = settingsStore.engine.settingsAnalyticsLifecycleOnMount(initialState: initialLifecycleState)
        self.wasBackgrounded = mountStep.nowBackgrounded

        self.sentryClient.isEnabledProvider = { [weak self] in
            self?.policyStatus.isSentryEnabled ?? false
        }

        if autoAttachDefaultClients {
            self.onApplyPostHogOptIn = { [weak postHogClient] granted in
                postHogClient?.applyOptIn(granted)
            }
            self.onCaptureLifecycleEvent = { [weak self] event in
                guard let self else { return }
                self.postHogClient.captureLifecycleEvent(event, properties: self.sessionProperties(for: event))
            }
            attachPostHog()
            if let mountEvent = mountStep.emittedEvent, policyStatus.canCapturePosthog {
                onCaptureLifecycleEvent?(mountEvent)
            }
        }
    }

    public var policyStatus: AnalyticsPolicyStatusModel {
        settingsStore.analyticsPolicyStatus(
            buildAnalyticsEnabled: buildAnalyticsEnabled,
            posthogAttached: posthogAttached
        )
    }

    public var sentryReleaseTag: String {
        sentryClient.releaseTag
    }

    public func attachPostHog() {
        posthogAttached = true
        syncConsentToSDK()
    }

    /// Pushes current consent straight to PostHog ONLY once `hasHydratedAnalyticsConsent` is true.
    public func syncConsentToSDK() {
        guard settingsStore.hasHydratedAnalyticsConsent else { return }
        let isGranted = policyStatus.isConsentGranted
        onApplyPostHogOptIn?(isGranted)
        if isGranted {
            sentryClient.restorePending()
        } else {
            sentryClient.discardPending()
        }
        let waiting = reportsBeforeConsent
        reportsBeforeConsent.removeAll()
        guard isGranted, !waiting.isEmpty else { return }
        Task {
            for crash in waiting { await report(crash) }
        }
    }

    public func captureEvent(_ event: String, properties: [String: String] = [:]) {
        guard policyStatus.canCapturePosthog else { return }
        _ = postHogClient.capture(event: event, properties: properties)
    }

    /// `timestamp` dates an event that happened earlier, such as one queued by a widget.
    public func captureEvent(
        _ event: String,
        properties: [String: AnalyticsPropertyValue],
        timestamp: Date? = nil
    ) {
        guard policyStatus.canCapturePosthog else { return }
        _ = postHogClient.capture(event: event, properties: properties, timestamp: timestamp)
    }

    /// Captures and flushes an ErrorBoundary or startup error through Sentry strictly if post-hydration consent allows.
    @discardableResult
    public func captureErrorBoundaryFailure(
        _ errorDescription: String,
        context: [String: String] = [:]
    ) async -> Bool {
        guard policyStatus.isSentryEnabled else { return false }
        let accepted = sentryClient.captureError(errorDescription, context: context)
        guard accepted else { return false }
        return await sentryClient.flush()
    }

    /// Reports the crashes of earlier launches, and hangs, from now on. A build without a DSN has nowhere to send them.
    public func startCrashReports() {
        #if canImport(MetricKit)
        guard crashReceiver == nil, !sentryClient.dsn.isEmpty else { return }
        crashReceiver = CrashReportReceiver { [weak self] crash in
            Task { @MainActor [weak self] in
                _ = await self?.report(crash)
            }
        }
        #endif
    }

    @discardableResult
    func report(_ crash: CrashReport) async -> Bool {
        guard settingsStore.hasHydratedAnalyticsConsent else {
            // `syncConsentToSDK` decides about it.
            reportsBeforeConsent.append(crash)
            return false
        }
        let engine = settingsStore.engine
        let releaseTag = engine.settingsSentryReleaseTag(
            appId: engine.settingsAboutMetadata().iosBundleId,
            semanticVersion: crash.appVersion,
            buildNumber: crash.buildNumber
        )
        guard sentryClient.captureCrash(crash, releaseTag: releaseTag) else { return false }
        return await sentryClient.flush()
    }

    public func handleLifecycleState(_ nextState: AppLifecycleStateKind) {
        let step = settingsStore.analyticsLifecycleStep(
            wasBackgrounded: wasBackgrounded,
            nextState: nextState
        )
        wasBackgrounded = step.nowBackgrounded
        if step.emittedEvent == .appOpened {
            sessionStartedAt = now()
            listenedMsAtSessionStart = listenedMsSinceLaunch?() ?? 0
        }
        if let event = step.emittedEvent, policyStatus.canCapturePosthog {
            onCaptureLifecycleEvent?(event)
        }
        switch step.emittedEvent {
        case .appOpened: sentryClient.resumeSession(at: now())
        case .appBackgrounded: sentryClient.pauseSession(at: now())
        case nil: break
        }
    }

    public func handleScenePhase(_ phase: ScenePhase) {
        let nextState: AppLifecycleStateKind
        switch phase {
        case .active: nextState = .active
        case .inactive: nextState = .inactive
        case .background: nextState = .background
        @unknown default: nextState = .inactive
        }
        handleLifecycleState(nextState)
    }

    private func sessionProperties(for event: AnalyticsLifecycleEventKind) -> [String: AnalyticsPropertyValue] {
        guard event == .appBackgrounded else { return [:] }
        let durationMs = now().timeIntervalSince(sessionStartedAt) * 1_000
        var properties: [String: AnalyticsPropertyValue] = [
            "session_duration_ms": .int(max(0, Int(durationMs))),
        ]
        if let listenedMsSinceLaunch {
            properties["total_listen_ms"] = .int(max(0, listenedMsSinceLaunch() - listenedMsAtSessionStart))
        }
        return properties
    }
}
