// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
final class ParityTranslationsCatalogSyncTests: XCTestCase {
    private struct Request {
        let url: String
        let timeout: TimeInterval
    }

    /// Answers requests with `respond` and records them. The clock only moves when a test moves it.
    @MainActor
    private final class Server {
        var requests: [Request] = []
        var respond: (String) async throws -> CatalogSyncHTTPResponse = { _ in
            CatalogSyncHTTPResponse(statusCode: 500, body: "")
        }

        func answer(_ url: String, timeout: TimeInterval) async throws -> CatalogSyncHTTPResponse {
            requests.append(Request(url: url, timeout: timeout))
            return try await respond(url)
        }
    }

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var ms: Int64 = 1_700_000_000_000

        func now() -> Int64 { lock.withLock { ms } }
        func advance(_ by: Int64) { lock.withLock { ms += by } }
    }

    private let killswitchUrl = "https://cdn.example.com/killswitch.json"
    private let versionUrl = "https://cdn.example.com/version.json"

    private func page(_ id: String, totalPages: Int = 1) -> CatalogSyncHTTPResponse {
        CatalogSyncHTTPResponse(statusCode: 200, body: """
        {"data":[{"id":"\(id)","name":"\(id)","slug":"\(id)","rewayat":[{"id":"rw-\(id)","name":"Hafs",\
        "style":"Murattal","server":"https://cdn.example.com/\(id)","surah_list":[1]}]}],\
        "meta":{"total_pages":\(totalPages)}}
        """)
    }

    private func makeService(
        engine: any BayaanEngineProtocol,
        server: Server,
        clock: Clock = Clock(),
        apiKey: String? = "test-key",
        killswitchUrl: String? = nil,
        versionEndpoint: String? = nil
    ) -> CatalogSyncService {
        CatalogSyncService(
            engine: engine,
            configuration: CatalogSyncConfiguration(
                apiBaseUrl: "https://api.example.com",
                apiKey: apiKey,
                killswitchUrl: killswitchUrl,
                catalogVersionEndpoint: versionEndpoint
            ),
            transport: { url, _, timeout in
                try await server.answer(url.absoluteString, timeout: timeout)
            },
            nowMsProvider: { clock.now() }
        )
    }

    // MARK: - Complete downloads only

    func testAFailedOrUnreadableSecondPageLeavesTheCatalogueUnchanged() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(page("bundled").body)
        for badPage in [
            CatalogSyncHTTPResponse(statusCode: 500, body: ""),
            CatalogSyncHTTPResponse(statusCode: 200, body: "<html>"),
        ] {
            let server = Server()
            let first = page("first", totalPages: 2)
            server.respond = { $0.contains("page=1&") ? first : badPage }
            let outcome = await makeService(engine: engine, server: server).syncNow()
            XCTAssertEqual(server.requests.count, 2)
            XCTAssertEqual(outcome.apiPagesFetched, 0)
            XCTAssertFalse(outcome.refreshed)
            XCTAssertNil(try engine.reciter(id: "first"))
            XCTAssertNotNil(try engine.reciter(id: "bundled"))
        }
    }

    func testAllPagesOfACompleteDownloadAreLoaded() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let server = Server()
        let first = page("first", totalPages: 2)
        let second = page("second", totalPages: 2)
        server.respond = { $0.contains("page=1&") ? first : second }
        let outcome = await makeService(engine: engine, server: server).syncNow()
        XCTAssertEqual(outcome.apiPagesFetched, 2)
        XCTAssertEqual(outcome.activeReciterCount, 2)
        XCTAssertTrue(outcome.refreshed)
        XCTAssertNotNil(try engine.reciter(id: "first"))
        XCTAssertNotNil(try engine.reciter(id: "second"))
    }

    func testPagesShareOneLongDeadlineFromTheFirstSync() async throws {
        let server = Server()
        let first = page("first", totalPages: 2)
        let second = page("second", totalPages: 2)
        server.respond = { url in
            guard url.contains("page=1&") else { return second }
            try await Task.sleep(for: .milliseconds(50))
            return first
        }
        _ = await makeService(engine: try UniFfiBayaanEngine.inMemory(), server: server).syncNow()
        let timeouts = server.requests.map(\.timeout)
        XCTAssertEqual(timeouts.count, 2)
        XCTAssertGreaterThan(timeouts[0], 100)
        XCTAssertLessThanOrEqual(timeouts[0], 120)
        XCTAssertLessThanOrEqual(timeouts[1], timeouts[0] - 0.04)
    }

    // MARK: - Reconnect

    func testReconnectDownloadsAgainWithoutWaitingForTheRetryInterval() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let server = Server()
        let clock = Clock()
        let service = makeService(engine: engine, server: server, clock: clock)
        server.respond = { _ in throw URLError(.notConnectedToInternet) }
        _ = await service.syncNow()
        clock.advance(1_000)
        _ = await service.syncNow()
        XCTAssertEqual(server.requests.count, 1)

        let live = page("live")
        server.respond = { _ in live }
        await service.syncAfterReconnect()
        XCTAssertEqual(server.requests.count, 2)
        XCTAssertNotNil(try engine.reciter(id: "live"))
    }

    func testReconnectSyncsWhenNoSyncRanYet() async throws {
        let server = Server()
        let live = page("live")
        server.respond = { _ in live }
        await makeService(engine: try UniFfiBayaanEngine.inMemory(), server: server).syncAfterReconnect()
        XCTAssertEqual(server.requests.count, 1)
    }

    func testReconnectWaitsForARunningSyncAndRepeatsItOnlyIfItFailed() async throws {
        for runningSyncFails in [false, true] {
            let server = Server()
            let live = page("live")
            let service = makeService(engine: try UniFfiBayaanEngine.inMemory(), server: server)
            var release: CheckedContinuation<Void, Never>?
            server.respond = { _ in
                await withCheckedContinuation { release = $0 }
                if runningSyncFails { throw URLError(.networkConnectionLost) }
                return live
            }
            let running = Task { await service.syncNow() }
            while release == nil { await Task.yield() }
            let reconnect = Task { await service.syncAfterReconnect() }
            for _ in 0..<20 { await Task.yield() }
            XCTAssertEqual(server.requests.count, 1)
            server.respond = { _ in live }
            release?.resume()
            _ = await running.value
            await reconnect.value
            XCTAssertEqual(server.requests.count, runningSyncFails ? 2 : 1)
        }
    }

    // MARK: - Backend health

    func testBackendHealthIsReportedOnlyWhenItChanges() async throws {
        let server = Server()
        let clock = Clock()
        let service = makeService(engine: try UniFfiBayaanEngine.inMemory(), server: server, clock: clock)
        var reports: [String] = []
        service.onApiHealthChange = { isDisrupted, usingCache in
            reports.append("\(isDisrupted) \(usingCache)")
        }
        _ = await service.syncNow()
        clock.advance(60_000)
        _ = await service.syncNow()
        XCTAssertEqual(server.requests.count, 2)
        XCTAssertEqual(reports, ["true false"])

        let live = page("live")
        server.respond = { _ in live }
        clock.advance(60_000)
        _ = await service.syncNow()
        XCTAssertEqual(reports, ["true false", "false true"])

        server.respond = { _ in CatalogSyncHTTPResponse(statusCode: 500, body: "") }
        clock.advance(5 * 60_000)
        _ = await service.syncNow()
        XCTAssertEqual(reports, ["true false", "false true", "true true"])
    }

    // MARK: - Killswitch

    func testKillswitchIsAskedOnlyWhenASyncIsDueOrOnReconnect() async throws {
        let server = Server()
        let clock = Clock()
        let service = makeService(
            engine: try UniFfiBayaanEngine.inMemory(), server: server, clock: clock, killswitchUrl: killswitchUrl
        )
        server.respond = { _ in CatalogSyncHTTPResponse(statusCode: 200, body: #"{"useBackendApi": false}"#) }
        let first = await service.syncNow()
        XCTAssertFalse(first.backendEnabled)
        clock.advance(4 * 60_000)
        _ = await service.syncNow()
        XCTAssertEqual(server.requests.map(\.url), [killswitchUrl])

        await service.syncAfterReconnect()
        XCTAssertEqual(server.requests.count, 2)
        clock.advance(5 * 60_000)
        _ = await service.syncNow()
        XCTAssertEqual(server.requests.map(\.url), [killswitchUrl, killswitchUrl, killswitchUrl])
    }

    func testVersionPollWithoutAnApiKeyAsksNoKillswitch() async throws {
        let server = Server()
        let clock = Clock()
        let service = makeService(
            engine: try UniFfiBayaanEngine.inMemory(), server: server, clock: clock,
            apiKey: nil, killswitchUrl: killswitchUrl, versionEndpoint: versionUrl
        )
        server.respond = { _ in CatalogSyncHTTPResponse(statusCode: 200, body: #"{"useBackendApi": false}"#) }
        let outcome = await service.syncNow()
        XCTAssertTrue(outcome.backendEnabled, "Without a key there is no API to switch off")
        clock.advance(60_000)
        _ = await service.syncNow()
        XCTAssertEqual(server.requests.map(\.url), [versionUrl])
    }

    func testBlankAndUnexpandedSettingsCountAsOff() async throws {
        for unset in ["", "  ", "$(BAYAAN_UNSET)"] {
            let server = Server()
            let live = page("live")
            server.respond = { _ in live }
            let engine = try UniFfiBayaanEngine.inMemory()
            _ = await makeService(engine: engine, server: server, apiKey: unset).syncNow()
            XCTAssertEqual(server.requests.count, 0)
            _ = await makeService(
                engine: engine, server: server, killswitchUrl: unset, versionEndpoint: unset
            ).syncNow()
            XCTAssertEqual(server.requests.map(\.url), ["https://api.example.com/v1/reciters?page=1&limit=200"])
        }
    }
}
