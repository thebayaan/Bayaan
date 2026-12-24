import BayaanCoreModels
import Network
import Observation
import SwiftUI

// MARK: - Native PostHog HTTP Batch Client & Fail-Closed Sentry Client (`M8-B2`)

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

/// Whether a failed request can succeed later. Other statuses, such as a wrong key, never will.
private func isRetryableTelemetryStatus(_ statusCode: Int) -> Bool {
    statusCode == 408 || statusCode == 429 || statusCode >= 500
}

/// Native Swift PostHog HTTP `/batch/` client obeying Rust `TelemetryConfigModel`
/// (`host: https://us.i.posthog.com`, `flushAt: 20`, `flushIntervalMs: 30_000`, `platform: "mobile"`,
/// fail-closed `optOut` default, anonymous device ID persisted in Rust `UserDb` — zero `UserDefaults`).
@MainActor
public final class BayaanPostHogClient {
    public struct QueuedEvent: Equatable, Sendable {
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

    /// Limit of the React Native SDK (`maxQueueSize`). The oldest events go first.
    static let maxQueueSize = 1_000

    private static let deviceIdPrefKey = "analytics.device_id"

    public init(
        config: TelemetryConfigModel,
        engine: any BayaanEngineProtocol,
        apiKey: String? = nil,
        transport: TelemetryHTTPTransport? = nil
    ) {
        self.host = config.posthogHost.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        self.apiKey = apiKey
            ?? (Bundle.main.object(forInfoDictionaryKey: "BAYAAN_POSTHOG_API_KEY") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ProcessInfo.processInfo.environment["BAYAAN_POSTHOG_API_KEY"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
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
    }

    public func optIn() {
        isOptedIn = true
    }

    public func optOut() {
        isOptedIn = false
        optOutCount += 1
        isWaitingToRetry = false
        queuedEvents.removeAll()
        flushTimerTask?.cancel()
        flushTimerTask = nil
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

/// Fail-closed post-hydration Sentry envelope transport (`_layout.tsx:121-154` + `ErrorBoundary.tsx`):
/// - Configures `release` via Rust `settingsSentryReleaseTag`, `dist`, `tracesSampleRate: 0.2`,
///   and `enableAutoSessionTracking: true`
/// - Enforces fail-closed `beforeSend` check (`isEnabledProvider()`) BEFORE enqueueing or sending
///   any crash/error event (drops 100% of events before hydration or when user opts out)
/// - Supports explicit `flush()` for `ErrorBoundary` capture parity.
@MainActor
public final class BayaanSentryClient {
    public struct CapturedEnvelope: Equatable, Sendable {
        public let eventId: String
        public let message: String
        public let releaseTag: String
        public let dist: String
        public let context: [String: String]
    }

    public let dsn: String
    public let releaseTag: String
    public let dist: String
    public let tracesSampleRate: Double
    public let enableAutoSessionTracking: Bool

    public var isEnabledProvider: () -> Bool

    public private(set) var pendingEnvelopes: [CapturedEnvelope] = []
    public private(set) var sentEnvelopeCount: Int = 0
    public private(set) var droppedBeforeSendCount: Int = 0

    private let transport: TelemetryHTTPTransport
    private var retryTask: Task<Void, Never>?
    /// Goes up at each opt-out, so a request that fails afterwards does not bring its errors back.
    private var discardCount = 0

    /// Default of the Sentry SDK (`maxCacheItems`). The oldest errors go first.
    static let maxPendingEnvelopes = 30
    private static let retryDelay: Duration = .seconds(30)

    public init(
        config: TelemetryConfigModel,
        releaseTag: String,
        dist: String = SettingsAppVersion.buildNumber,
        dsn: String? = nil,
        isEnabledProvider: @escaping () -> Bool = { false },
        transport: TelemetryHTTPTransport? = nil
    ) {
        self.dsn = dsn
            ?? (Bundle.main.object(forInfoDictionaryKey: "BAYAAN_SENTRY_DSN") as? String)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ProcessInfo.processInfo.environment["BAYAAN_SENTRY_DSN"]?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            ?? ""
        self.releaseTag = releaseTag
        self.dist = dist
        self.tracesSampleRate = config.sentryTracesSampleRate
        self.enableAutoSessionTracking = config.sentryAutoSessionTracking
        self.isEnabledProvider = isEnabledProvider
        self.transport = transport ?? { request in
            try await URLSession.shared.data(for: request)
        }
    }

    @discardableResult
    public func captureError(_ message: String, context: [String: String] = [:]) -> Bool {
        // Fail-closed post-hydration beforeSend gate (`AnalyticsService.ts:58-61`).
        guard isEnabledProvider() else {
            droppedBeforeSendCount += 1
            return false
        }
        let envelope = CapturedEnvelope(
            eventId: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
            message: message,
            releaseTag: releaseTag,
            dist: dist,
            context: context
        )
        pendingEnvelopes.append(envelope)
        trimPending()
        return true
    }

    /// Drops the errors that wait to be sent, when the user opts out.
    public func discardPending() {
        discardCount += 1
        droppedBeforeSendCount += pendingEnvelopes.count
        pendingEnvelopes.removeAll()
        retryTask?.cancel()
        retryTask = nil
    }

    @discardableResult
    public func flush() async -> Bool {
        retryTask?.cancel()
        retryTask = nil
        guard isEnabledProvider() else {
            discardPending()
            return false
        }
        guard !pendingEnvelopes.isEmpty,
              let parsed = Self.parseDSN(dsn)
        else {
            return false
        }
        let toSend = pendingEnvelopes
        let discardCountAtStart = discardCount
        pendingEnvelopes.removeAll()

        var allSucceeded = true
        for (index, item) in toSend.enumerated() {
            guard let body = Self.encodeEnvelopeBody(item, dsn: dsn) else {
                allSucceeded = false
                continue
            }
            var request = URLRequest(url: parsed.envelopeURL)
            request.httpMethod = "POST"
            request.setValue("application/x-sentry-envelope", forHTTPHeaderField: "Content-Type")
            request.setValue(
                "Sentry sentry_version=7, sentry_client=bayaan-ios-native/1.0, sentry_key=\(parsed.publicKey)",
                forHTTPHeaderField: "X-Sentry-Auth"
            )
            request.timeoutInterval = 10
            request.httpBody = body
            do {
                let (_, response) = try await transport(request)
                if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                    if isRetryableTelemetryStatus(http.statusCode) {
                        requeue(toSend[index...], unlessDiscardedSince: discardCountAtStart)
                        return false
                    }
                    allSucceeded = false
                } else {
                    sentEnvelopeCount += 1
                }
            } catch {
                requeue(toSend[index...], unlessDiscardedSince: discardCountAtStart)
                return false
            }
            guard discardCount == discardCountAtStart else { return false }
        }
        return allSucceeded
    }

    private func requeue(_ envelopes: ArraySlice<CapturedEnvelope>, unlessDiscardedSince start: Int) {
        guard discardCount == start, isEnabledProvider() else { return }
        pendingEnvelopes.insert(contentsOf: envelopes, at: 0)
        trimPending()
        guard retryTask == nil else { return }
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: Self.retryDelay)
            guard !Task.isCancelled, let self else { return }
            self.retryTask = nil
            await self.flush()
        }
    }

    private func trimPending() {
        if pendingEnvelopes.count > Self.maxPendingEnvelopes {
            pendingEnvelopes.removeFirst(pendingEnvelopes.count - Self.maxPendingEnvelopes)
        }
    }

    private struct ParsedDSN {
        let envelopeURL: URL
        let publicKey: String
    }

    private static func parseDSN(_ raw: String) -> ParsedDSN? {
        guard !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme,
              let host = url.host,
              let publicKey = url.user, !publicKey.isEmpty
        else {
            return nil
        }
        let projectId = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !projectId.isEmpty else { return nil }
        let portSegment = url.port.map { ":\($0)" } ?? ""
        guard let envelopeURL = URL(string: "\(scheme)://\(host)\(portSegment)/api/\(projectId)/envelope/") else {
            return nil
        }
        return ParsedDSN(envelopeURL: envelopeURL, publicKey: publicKey)
    }

    private static func encodeEnvelopeBody(_ item: CapturedEnvelope, dsn: String) -> Data? {
        let headerObj: [String: Any] = [
            "event_id": item.eventId,
            "dsn": dsn,
        ]
        let itemHeaderObj: [String: Any] = ["type": "event"]
        let eventPayloadObj: [String: Any] = [
            "event_id": item.eventId,
            "level": "error",
            "platform": "cocoa",
            "release": item.releaseTag,
            "dist": item.dist,
            "message": item.message,
            "extra": item.context,
        ]
        guard let h1 = try? JSONSerialization.data(withJSONObject: headerObj),
              let h2 = try? JSONSerialization.data(withJSONObject: itemHeaderObj),
              let p = try? JSONSerialization.data(withJSONObject: eventPayloadObj)
        else {
            return nil
        }
        var out = Data()
        out.append(h1)
        out.append(0x0A)
        out.append(h2)
        out.append(0x0A)
        out.append(p)
        out.append(0x0A)
        return out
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

    /// The app creates this in `App.init`, before UIKit knows the application state, so a launch
    /// counts as a background one until `handleLifecycleState(.active)`.
    public init(
        settingsStore: AppSettingsStore,
        buildAnalyticsEnabled: Bool? = nil,
        initialLifecycleState: AppLifecycleStateKind = .background,
        postHogApiKey: String? = nil,
        sentryDsn: String? = nil,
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
            transport: postHogTransport
        )
        self.sentryClient = BayaanSentryClient(
            config: config,
            releaseTag: releaseTag,
            dist: SettingsAppVersion.buildNumber,
            dsn: sentryDsn,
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
        if !isGranted {
            sentryClient.discardPending()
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
