import BayaanCoreModels
import Foundation

/// Fail-closed post-hydration Sentry envelope transport (`_layout.tsx:121-154` + `ErrorBoundary.tsx`):
/// - Configures `release` via Rust `settingsSentryReleaseTag`, `dist`, `tracesSampleRate: 0.2`,
///   and `enableAutoSessionTracking: true`
/// - Enforces fail-closed `beforeSend` check (`isEnabledProvider()`) BEFORE enqueueing or sending
///   any crash/error event (drops 100% of events before hydration or when user opts out)
/// - Supports explicit `flush()` for `ErrorBoundary` capture parity.
@MainActor
public final class BayaanSentryClient {
    public struct CapturedEnvelope: Equatable, Codable, Sendable {
        public let eventId: String
        public let message: String
        public let releaseTag: String
        public let dist: String
        public let context: [String: String]
        /// An error can be sent in a later session than it happened in.
        public let capturedAt: Date
        public var crash: CrashReport?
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
    private let queueFile: TelemetryQueueFile<CapturedEnvelope>?
    /// Errors of a request on its way. They stay stored until the answer is there.
    private var envelopesBeingSent: [CapturedEnvelope] = []
    /// Nothing may replace the stored errors before they are read.
    private var hasReadQueueFile = false

    /// Default of the Sentry SDK (`maxCacheItems`). The oldest errors go first.
    static let maxPendingEnvelopes = 30
    private static let retryDelay: Duration = .seconds(30)

    public init(
        config: TelemetryConfigModel,
        releaseTag: String,
        dist: String = SettingsAppVersion.buildNumber,
        dsn: String? = nil,
        queueDirectory: URL? = nil,
        isEnabledProvider: @escaping () -> Bool = { false },
        transport: TelemetryHTTPTransport? = nil
    ) {
        self.dsn = dsn
            ?? telemetrySetting("BAYAAN_SENTRY_DSN")
            ?? ""
        // A build without a DSN can never send, so it stores nothing either.
        self.queueFile = self.dsn.isEmpty
            ? nil
            : queueDirectory.map { TelemetryQueueFile(directory: $0, name: "errors") }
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
        add(CapturedEnvelope(
            eventId: Self.newEventId(),
            message: message,
            releaseTag: releaseTag,
            dist: dist,
            context: context,
            capturedAt: Date()
        ))
        return true
    }

    /// `releaseTag` is the one of the version that crashed.
    @discardableResult
    public func captureCrash(_ crash: CrashReport, releaseTag: String) -> Bool {
        guard isEnabledProvider() else {
            droppedBeforeSendCount += 1
            return false
        }
        add(CapturedEnvelope(
            eventId: Self.newEventId(),
            message: crash.type,
            releaseTag: releaseTag,
            dist: crash.buildNumber,
            context: [:],
            capturedAt: crash.crashedAt,
            crash: crash
        ))
        return true
    }

    private static func newEventId() -> String {
        UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    private func add(_ envelope: CapturedEnvelope) {
        pendingEnvelopes.append(envelope)
        trimPending()
        savePending()
    }

    /// Drops the errors that wait to be sent, when the user opts out.
    public func discardPending() {
        discardCount += 1
        droppedBeforeSendCount += pendingEnvelopes.count
        pendingEnvelopes.removeAll()
        envelopesBeingSent.removeAll()
        retryTask?.cancel()
        retryTask = nil
        hasReadQueueFile = true
        savePending()
    }

    /// Takes up the errors that an earlier session could not send, once the user's consent is known.
    public func restorePending() {
        guard !hasReadQueueFile else { return }
        hasReadQueueFile = true
        let stored = queueFile?.load() ?? []
        guard !stored.isEmpty else { return }
        pendingEnvelopes.insert(contentsOf: stored, at: 0)
        trimPending()
        scheduleRetry()
    }

    private func savePending() {
        guard hasReadQueueFile else { return }
        queueFile?.save(envelopesBeingSent + pendingEnvelopes)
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
        envelopesBeingSent.append(contentsOf: toSend)
        defer {
            let sentIds = Set(toSend.map(\.eventId))
            envelopesBeingSent.removeAll { sentIds.contains($0.eventId) }
            savePending()
        }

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
        scheduleRetry()
    }

    private func scheduleRetry() {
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
        var eventPayloadObj: [String: Any] = [
            "event_id": item.eventId,
            "timestamp": item.capturedAt.timeIntervalSince1970,
            "level": "error",
            "platform": "cocoa",
            "release": item.releaseTag,
            "dist": item.dist,
            "message": item.message,
            "extra": item.context,
        ]
        if let crash = item.crash {
            // The exception stands in for the message.
            eventPayloadObj["message"] = nil
            eventPayloadObj.merge(crash.sentryFields) { _, new in new }
        }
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
