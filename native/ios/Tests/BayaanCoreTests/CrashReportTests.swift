// @ai-generated
@testable import BayaanCoreModels
@testable import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

private final class RecordingSentry: @unchecked Sendable {
    private let lock = NSLock()
    private var bodies: [Data] = []

    func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        lock.withLock { bodies.append(request.httpBody ?? Data()) }
        let url = try XCTUnwrap(request.url)
        return (Data(), try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)))
    }

    /// The events of the envelopes so far.
    func events() throws -> [[String: Any]] {
        try items("event")
    }

    func sessions() throws -> [[String: Any]] {
        try items("session")
    }

    private func items(_ type: String) throws -> [[String: Any]] {
        try lock.withLock { bodies }.compactMap { body in
            let lines = body.split(separator: 0x0A)
            let head = try JSONSerialization.jsonObject(with: Data(lines[1])) as? [String: Any]
            guard head?["type"] as? String == type else { return nil }
            return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(lines[2])) as? [String: Any])
        }
    }
}

@MainActor
final class CrashReportTests: XCTestCase {
    /// The shape of `MXCallStackTree.jsonRepresentation()`: the second thread crashed in `UIKitCore`,
    /// called by the app.
    private let tree = Data("""
    {"callStackPerThread": true, "callStacks": [
      {"threadAttributed": false, "callStackRootFrames": [
        {"binaryUUID": "00000000-0000-0000-0000-000000000009", "offsetIntoBinaryTextSegment": 1, "sampleCount": 1,
         "binaryName": "libsystem_kernel.dylib", "address": 9}]},
      {"threadAttributed": true, "callStackRootFrames": [
        {"binaryUUID": "AAAAAAAA-0000-0000-0000-000000000001", "offsetIntoBinaryTextSegment": 16, "sampleCount": 1,
         "binaryName": "UIKitCore", "address": 4112, "subFrames": [
          {"binaryUUID": "BBBBBBBB-0000-0000-0000-000000000002", "offsetIntoBinaryTextSegment": 32, "sampleCount": 1,
           "binaryName": "Bayaan", "address": 8224}]}]}
    ]}
    """.utf8)

    private var crash: CrashReport {
        CrashReport(
            kind: .crash,
            type: CrashReport.typeName(exceptionType: 6, signal: 5),
            details: "signal 5",
            appVersion: "2.9.0",
            buildNumber: "812",
            osVersion: "iPhone OS 18.5 (22F76)",
            deviceModel: "iPhone17,1",
            frames: CrashReport.frames(callStackTree: tree),
            happenedAt: Date(timeIntervalSince1970: 1_000)
        )
    }

    private func analytics(consent: Bool, _ sentry: RecordingSentry) throws -> BayaanAnalyticsPolicyCoordinator {
        let store = AppSettingsStore(engine: try UniFfiBayaanEngine.inMemory(), initialSystemIsDark: false)
        store.analyticsConsent = consent
        return BayaanAnalyticsPolicyCoordinator(
            settingsStore: store,
            buildAnalyticsEnabled: true,
            postHogApiKey: "",
            sentryDsn: "https://publickey@example.invalid/1",
            sentryTransport: { try sentry.answer($0) }
        )
    }

    func testTheThreadThatCrashedIsReadFromItsFirstCaller() {
        let frames = CrashReport.frames(callStackTree: tree)
        XCTAssertEqual(frames.map(\.imageName), ["Bayaan", "UIKitCore"])
        XCTAssertEqual(frames.map(\.address), [8_224, 4_112])
        XCTAssertEqual(frames.map(\.imageAddress), [8_192, 4_096])
        XCTAssertEqual(CrashReport.frames(callStackTree: Data("{}".utf8)), [])
    }

    func testACrashArrivesOnceWithTheVersionThatCrashed() async throws {
        let sentry = RecordingSentry()
        let analytics = try analytics(consent: true, sentry)
        let sent = await analytics.report(crash)
        XCTAssertTrue(sent)
        _ = await analytics.sentryClient.flush()

        let events = try sentry.events()
        XCTAssertEqual(events.count, 1)
        let event = try XCTUnwrap(events.first)
        XCTAssertEqual(event["level"] as? String, "fatal")
        XCTAssertEqual(event["release"] as? String, "com.bayaan.app@2.9.0+812")
        XCTAssertEqual(event["dist"] as? String, "812")
        XCTAssertEqual(event["timestamp"] as? Double, 1_000)
        XCTAssertNil(event["message"])
        XCTAssertEqual(event["environment"] as? String, "development")
        XCTAssertEqual((event["user"] as? [String: Any])?["id"] as? String, analytics.postHogClient.distinctId)
        let system = (event["contexts"] as? [String: Any])?["os"] as? [String: String]
        XCTAssertEqual(system, ["name": "iOS", "version": "18.5", "build": "22F76"])

        let exceptions = (event["exception"] as? [String: Any])?["values"] as? [[String: Any]]
        XCTAssertEqual(exceptions?.first?["type"] as? String, "EXC_BREAKPOINT")
        let frames = (exceptions?.first?["stacktrace"] as? [String: Any])?["frames"] as? [[String: Any]]
        XCTAssertEqual(frames?.map { $0["instruction_addr"] as? String }, ["0x2020", "0x1010"])
        let images = (event["debug_meta"] as? [String: Any])?["images"] as? [[String: String]]
        XCTAssertEqual(images?.map { $0["debug_id"] }, [
            "aaaaaaaa-0000-0000-0000-000000000001", "bbbbbbbb-0000-0000-0000-000000000002",
        ])
        XCTAssertEqual(images?.map { $0["image_addr"] }, ["0x1000", "0x2000"])
    }

    func testWithoutConsentACrashIsForgotten() async throws {
        let sentry = RecordingSentry()
        let analytics = try analytics(consent: false, sentry)
        let sent = await analytics.report(crash)
        XCTAssertFalse(sent)
        XCTAssertTrue(analytics.sentryClient.pendingEnvelopes.isEmpty)
        XCTAssertEqual(try sentry.events().count, 0)
    }

    func testACrashBeforeConsentIsKnownWaitsForIt() async throws {
        let sentry = RecordingSentry()
        let analytics = try analytics(consent: true, sentry)
        analytics.settingsStore.hasHydratedAnalyticsConsent = false
        let sent = await analytics.report(crash)
        XCTAssertFalse(sent)
        XCTAssertEqual(try sentry.events().count, 0)

        analytics.settingsStore.hasHydratedAnalyticsConsent = true
        analytics.syncConsentToSDK()
        for _ in 0..<200 where try sentry.events().isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(try sentry.events().count, 1)
    }

    func testAHangIsAnErrorOfItsOwnKind() {
        // Samples of one thread, from its first caller. The most frequent stack counts.
        let samples = Data("""
        {"callStackPerThread": false, "callStacks": [{"callStackRootFrames": [
          {"binaryUUID": "CCCCCCCC-0000-0000-0000-000000000003", "offsetIntoBinaryTextSegment": 0, "sampleCount": 9,
           "binaryName": "dyld", "address": 1, "subFrames": [
            {"binaryUUID": "AAAAAAAA-0000-0000-0000-000000000001", "offsetIntoBinaryTextSegment": 0, "sampleCount": 2,
             "binaryName": "UIKitCore", "address": 2},
            {"binaryUUID": "BBBBBBBB-0000-0000-0000-000000000002", "offsetIntoBinaryTextSegment": 0, "sampleCount": 7,
             "binaryName": "Bayaan", "address": 3}]}]}]}
        """.utf8)
        let hang = CrashReport(
            kind: .hang,
            type: CrashReport.hangType,
            details: CrashReport.hangDetails(seconds: 3.42),
            appVersion: "2.9.0",
            buildNumber: "812",
            osVersion: "iPhone OS 18.5 (22F76)",
            deviceModel: "iPhone17,1",
            frames: CrashReport.frames(callStackTree: samples),
            happenedAt: Date(timeIntervalSince1970: 1_000)
        )
        XCTAssertEqual(hang.frames.map(\.imageName), ["dyld", "Bayaan"])
        let fields = hang.sentryFields(appBinary: "Bayaan")
        XCTAssertEqual(fields["level"] as? String, "error")
        let exception = ((fields["exception"] as? [String: Any])?["values"] as? [[String: Any]])?.first
        XCTAssertEqual(exception?["type"] as? String, "App Hang Fully Blocked")
        XCTAssertEqual(exception?["value"] as? String, "App hanging for 3.4 seconds.")
        XCTAssertEqual((exception?["mechanism"] as? [String: Any])?["type"] as? String, "AppHang")
        let frames = (exception?["stacktrace"] as? [String: Any])?["frames"] as? [[String: Any]]
        XCTAssertEqual(frames?.map { $0["in_app"] as? Bool }, [false, true])
    }

    // MARK: - Sessions

    private func client(_ sentry: RecordingSentry, _ directory: URL?) throws -> BayaanSentryClient {
        BayaanSentryClient(
            config: try UniFfiBayaanEngine.inMemory().settingsTelemetryConfig(),
            releaseTag: "app@1",
            dsn: "https://publickey@example.invalid/1",
            userId: "someone",
            queueDirectory: directory,
            isEnabledProvider: { true },
            transport: { try sentry.answer($0) }
        )
    }

    func testAShortBreakDoesNotEndTheSession() async throws {
        let sentry = RecordingSentry()
        let client = try client(sentry, nil)
        let start = Date(timeIntervalSince1970: 1_000)
        client.resumeSession(at: start)
        client.captureError("handled")
        client.pauseSession(at: start + 60)
        client.resumeSession(at: start + 80)
        client.pauseSession(at: start + 100)
        client.resumeSession(at: start + 200)
        _ = await client.flush()
        for _ in 0..<200 where try sentry.sessions().count < 3 { try await Task.sleep(for: .milliseconds(10)) }

        let sessions = try sentry.sessions()
        XCTAssertEqual(sessions.map { $0["status"] as? String }, ["ok", "exited", "ok"])
        XCTAssertEqual(sessions.map { $0["init"] as? Bool }, [true, false, true])
        XCTAssertEqual(sessions[0]["sid"] as? String, sessions[1]["sid"] as? String)
        XCTAssertNotEqual(sessions[0]["sid"] as? String, sessions[2]["sid"] as? String)
        XCTAssertEqual(sessions[1]["duration"] as? Double, 100)
        XCTAssertEqual(sessions[1]["errors"] as? Int, 1)
        XCTAssertEqual(sessions[0]["did"] as? String, "someone")
        XCTAssertEqual((sessions[0]["attrs"] as? [String: String]), ["release": "app@1", "environment": "development"])
    }

    func testTheSessionThatCrashedIsClosedByTheNextLaunch() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let before = RecordingSentry()
        let first = try client(before, directory)
        first.resumeSession(at: Date(timeIntervalSince1970: 900))
        _ = await first.flush()

        let after = RecordingSentry()
        let second = try client(after, directory)
        second.resumeSession(at: Date(timeIntervalSince1970: 2_000))
        second.captureCrash(crash, releaseTag: "app@1")
        _ = await second.flush()
        for _ in 0..<200 where try after.sessions().count < 2 { try await Task.sleep(for: .milliseconds(10)) }

        let old = try XCTUnwrap(try after.sessions().first { $0["status"] as? String == "crashed" })
        XCTAssertEqual(old["sid"] as? String, try before.sessions().first?["sid"] as? String)
        XCTAssertEqual(old["errors"] as? Int, 1)
        XCTAssertEqual(old["duration"] as? Double, 100)
    }

    /// A start for CarPlay or a widget has no window, so the report can come before the app is in front.
    func testACrashInTheBackgroundCountsBeforeTheAppIsInFront() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let before = RecordingSentry()
        let first = try client(before, directory)
        first.resumeSession(at: Date(timeIntervalSince1970: 900))
        first.pauseSession(at: Date(timeIntervalSince1970: 950))
        _ = await first.flush()

        let after = RecordingSentry()
        let second = try client(after, directory)
        second.captureCrash(crash, releaseTag: "app@1")
        second.resumeSession(at: Date(timeIntervalSince1970: 2_000))
        _ = await second.flush()

        let sessions = try after.sessions()
        XCTAssertEqual(sessions.map { $0["status"] as? String }, ["crashed", "ok"])
        XCTAssertEqual(sessions.first?["sid"] as? String, try before.sessions().first?["sid"] as? String)
        XCTAssertEqual(sessions.first?["duration"] as? Double, 100)
    }

    func testAKeyFromTheEnvironmentCountsWhereTheBuildHasNone() {
        let build = ["KEY": "", "OTHER": " built in "]
        XCTAssertEqual(telemetrySetting("KEY", environment: ["KEY": "given"], info: build), "given")
        XCTAssertEqual(telemetrySetting("OTHER", environment: [:], info: build), "built in")
        XCTAssertNil(telemetrySetting("KEY", environment: [:], info: build))
    }
}
