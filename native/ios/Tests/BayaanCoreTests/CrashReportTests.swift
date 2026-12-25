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
        try lock.withLock { bodies }.map { body in
            let lines = body.split(separator: 0x0A)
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
            type: CrashReport.typeName(exceptionType: 6, signal: 5),
            details: "signal 5",
            appVersion: "2.9.0",
            buildNumber: "812",
            osVersion: "iPhone OS 18.5 (22F76)",
            deviceModel: "iPhone17,1",
            frames: CrashReport.frames(callStackTree: tree),
            crashedAt: Date(timeIntervalSince1970: 1_000)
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

        let exceptions = (event["exception"] as? [String: Any])?["values"] as? [[String: Any]]
        XCTAssertEqual(exceptions?.first?["type"] as? String, "EXC_BREAKPOINT")
        let frames = (exceptions?.first?["stacktrace"] as? [String: Any])?["frames"] as? [[String: String]]
        XCTAssertEqual(frames?.map { $0["instruction_addr"] }, ["0x2020", "0x1010"])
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

    func testAKeyFromTheEnvironmentCountsWhereTheBuildHasNone() {
        let build = ["KEY": "", "OTHER": " built in "]
        XCTAssertEqual(telemetrySetting("KEY", environment: ["KEY": "given"], info: build), "given")
        XCTAssertEqual(telemetrySetting("OTHER", environment: [:], info: build), "built in")
        XCTAssertNil(telemetrySetting("KEY", environment: [:], info: build))
    }
}
