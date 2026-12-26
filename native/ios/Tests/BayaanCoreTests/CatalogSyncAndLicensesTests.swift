import BayaanCoreModels
import BayaanRustBridge
import BayaanUI
import CryptoKit
import Foundation
import XCTest

private final class AtomicInt64Box: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Int64

    init(_ initial: Int64) {
        self.value = initial
    }

    func get() -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func set(_ newValue: Int64) {
        lock.lock()
        defer { lock.unlock() }
        value = newValue
    }
}

private final class RecordedRequestsBox: @unchecked Sendable {
    private let lock = NSLock()
    private var urls: [String] = []

    func append(_ url: String) {
        lock.lock()
        defer { lock.unlock() }
        urls.append(url)
    }

    func snapshot() -> [String] {
        lock.lock()
        defer { lock.unlock() }
        return urls
    }
}

final class CatalogSyncAndLicensesTests: XCTestCase {
    private static func repoRootURL() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // bayaan-native
    }

    private static func bundledAssetsDirPath() -> String {
        repoRootURL()
            .appendingPathComponent("ios/BayaanApp/Resources/bayaan_data", isDirectory: true)
            .path
    }

    private static func sha256Hex(of fileURL: URL) throws -> String {
        let data = try Data(contentsOf: fileURL)
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - F-CT-01: Unconfigured Default Is Strict No-Op

    @MainActor
    func testUnconfiguredCatalogSyncIsStrictNoOp() async throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let recorded = RecordedRequestsBox()
        let service = CatalogSyncService(
            engine: engine,
            configuration: CatalogSyncConfiguration(
                apiBaseUrl: "https://api.thebayaan.com",
                apiKey: "",
                killswitchUrl: nil,
                catalogVersionEndpoint: nil
            ),
            transport: { url, _, _ in
                recorded.append(url.absoluteString)
                return CatalogSyncHTTPResponse(statusCode: 200, body: "{}")
            }
        )

        let outcome = await service.syncNow()
        XCTAssertTrue(outcome.backendEnabled)
        XCTAssertFalse(outcome.fallbackApplied)
        XCTAssertNil(outcome.catalogVersionUpdatedTo)
        XCTAssertEqual(outcome.apiPagesFetched, 0)
        XCTAssertEqual(recorded.snapshot(), [], "Default unconfigured build must perform zero phone-home requests")
    }

    // MARK: - F-CT-01: Killswitch=false Restores Bundled 224-Reciter Fallback

    @MainActor
    func testKillswitchFalseServesBundled224RecitersAndSkipsBackendApi() async throws {
        let assetsDir = Self.bundledAssetsDirPath()
        let engine = try UniFfiBayaanEngine.openFast(
            assetsDir,
            userDbPath: nil,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground()

        let baseline = try engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )
        XCTAssertEqual(baseline.count, 224)

        // Inject an API-only reciter -> 225 reciters active before killswitch fires.
        let syntheticApiReciter = """
        {
          "data": [{
            "id": "swift-api-only-reciter",
            "name": "Swift API Only Reciter",
            "slug": "swift-api-only-reciter",
            "rewayat": [{
              "id": "swift-api-only-rw",
              "name": "Hafs",
              "style": "Murattal",
              "server": "https://cdn.thebayaan.com/test",
              "surah_list": [1]
            }]
          }],
          "meta": { "total_pages": 1 }
        }
        """
        let mergedCount = try engine.loadRecitersJson(syntheticApiReciter)
        XCTAssertEqual(mergedCount, 225)
        XCTAssertNotNil(try engine.reciter(id: "swift-api-only-reciter"))

        let recorded = RecordedRequestsBox()
        let service = CatalogSyncService(
            engine: engine,
            configuration: CatalogSyncConfiguration(
                apiBaseUrl: "https://api.thebayaan.com",
                apiKey: "test-api-key",
                killswitchUrl: "https://cdn.thebayaan.com/config/killswitch.json",
                catalogVersionEndpoint: nil
            ),
            transport: { url, _, _ in
                recorded.append(url.absoluteString)
                if url.absoluteString.contains("killswitch.json") {
                    return CatalogSyncHTTPResponse(statusCode: 200, body: #"{"useBackendApi": false}"#)
                }
                XCTFail("Backend API must not be requested when killswitch returns useBackendApi=false: \(url)")
                return CatalogSyncHTTPResponse(statusCode: 500, body: "")
            }
        )

        let outcome = await service.syncNow()
        XCTAssertFalse(outcome.backendEnabled)
        XCTAssertTrue(outcome.fallbackApplied)
        XCTAssertEqual(outcome.activeReciterCount, 224)
        XCTAssertEqual(outcome.apiPagesFetched, 0)
        XCTAssertEqual(recorded.snapshot(), ["https://cdn.thebayaan.com/config/killswitch.json"])
        XCTAssertNil(try engine.reciter(id: "swift-api-only-reciter"))

        let postFallback = try engine.searchReciters(
            query: nil,
            rewayahFilter: nil,
            styleFilter: nil,
            favoritesOnly: false
        )
        XCTAssertEqual(postFallback.count, 224)

        // Fail-open verification: HTTP 503 on killswitch allows API refresh to proceed.
        let failOpenRecorded = RecordedRequestsBox()
        let failOpenService = CatalogSyncService(
            engine: engine,
            configuration: CatalogSyncConfiguration(
                apiBaseUrl: "https://api.thebayaan.com",
                apiKey: "test-api-key",
                killswitchUrl: "https://cdn.thebayaan.com/config/killswitch.json",
                catalogVersionEndpoint: nil
            ),
            transport: { url, _, _ in
                failOpenRecorded.append(url.absoluteString)
                if url.absoluteString.contains("killswitch.json") {
                    return CatalogSyncHTTPResponse(statusCode: 503, body: #"{"useBackendApi": false}"#)
                }
                return CatalogSyncHTTPResponse(statusCode: 200, body: syntheticApiReciter)
            }
        )
        let failOpenOutcome = await failOpenService.syncNow()
        XCTAssertTrue(failOpenOutcome.backendEnabled)
        XCTAssertFalse(failOpenOutcome.fallbackApplied)
        XCTAssertEqual(failOpenOutcome.apiPagesFetched, 1)
        XCTAssertEqual(failOpenOutcome.activeReciterCount, 1, "a finished sync replaces the catalogue")
        XCTAssertNotNil(try engine.reciter(id: "swift-api-only-reciter"))
        XCTAssertEqual(failOpenRecorded.snapshot().count, 2)
    }

    // MARK: - F-CT-01: catalogVersionPoll Updates Watermark & Debounces Foreground

    @MainActor
    func testCatalogVersionPollUpdatesLastSeenWatermarkAndDebouncesForeground() async throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let clock = AtomicInt64Box(1_700_000_000_000)
        let recorded = RecordedRequestsBox()

        let versionedCatalogJson = """
        [{
          "id": "poll-reciter-1",
          "name": "Poll Reciter One",
          "slug": "poll-reciter-1",
          "rewayat": [{
            "id": "poll-rw-1",
            "name": "Hafs",
            "style": "Murattal",
            "server": "https://cdn.thebayaan.com/poll",
            "surah_list": [1, 2]
          }]
        }]
        """

        let service = CatalogSyncService(
            engine: engine,
            configuration: CatalogSyncConfiguration(
                apiBaseUrl: nil,
                apiKey: nil,
                killswitchUrl: nil,
                catalogVersionEndpoint: "https://cdn.thebayaan.com/catalog/version.json"
            ),
            transport: { url, _, _ in
                recorded.append(url.absoluteString)
                if url.absoluteString.contains("version.json") {
                    return CatalogSyncHTTPResponse(
                        statusCode: 200,
                        body: #"{"version": 9, "url": "https://cdn.thebayaan.com/catalog/v9.json"}"#
                    )
                }
                if url.absoluteString.contains("v9.json") {
                    return CatalogSyncHTTPResponse(statusCode: 200, body: versionedCatalogJson)
                }
                return CatalogSyncHTTPResponse(statusCode: 404, body: "")
            },
            nowMsProvider: { clock.get() }
        )

        XCTAssertNil(try engine.catalogLastSeenVersion())

        // 1. Cold-start poll upgrades watermark to "9" and loads versioned catalog.
        let first = await service.syncNow()
        XCTAssertEqual(first.catalogVersionUpdatedTo, "9")
        XCTAssertEqual(first.apiPagesFetched, 1)
        XCTAssertEqual(try engine.catalogLastSeenVersion(), "9")
        XCTAssertNotNil(try engine.reciter(id: "poll-reciter-1"))
        XCTAssertEqual(recorded.snapshot().count, 2)

        // 2. Foreground resume within 5 minutes is debounced (zero extra network calls).
        clock.set(1_700_000_000_000 + 60_000)
        let debounced = await service.syncNow()
        XCTAssertNil(debounced.catalogVersionUpdatedTo)
        XCTAssertEqual(recorded.snapshot().count, 2)

        // 3. Foreground resume after > 5 minutes polls again, sees same version 9 -> no refetch.
        clock.set(1_700_000_000_000 + 5 * 60_000 + 1)
        let sameVersion = await service.syncNow()
        XCTAssertNil(sameVersion.catalogVersionUpdatedTo)
        XCTAssertEqual(sameVersion.apiPagesFetched, 0)
        XCTAssertEqual(recorded.snapshot().count, 3)

        // 4. Direct downgrade via catalogCheckVersion("8") is rejected.
        XCTAssertFalse(try engine.catalogCheckVersion(remoteVersion: "8"))
        XCTAssertEqual(try engine.catalogLastSeenVersion(), "9")
    }

    // MARK: - F-CT-01: RECITER_MERGES Remaps yaser-salamah -> yasser-salamah

    func testReciterMergesRemapsYaserSalamahToYasserSalamah() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let duplicateJson = """
        [
          {
            "id": "37761060-bd83-4b46-8fec-e71627eb0531",
            "name": "Yaser Salamah",
            "slug": "yaser-salamah",
            "rewayat": [{
              "id": "rw-old-yaser",
              "name": "Hafs",
              "style": "Murattal",
              "server": "https://cdn.thebayaan.com/yaser-old",
              "surah_list": [1]
            }]
          },
          {
            "id": "b5312425-cc6b-4e53-b862-5b389c5dea94",
            "name": "Yasser Salamah",
            "slug": "yasser-salamah",
            "rewayat": [{
              "id": "rw-new-yasser",
              "name": "Hafs",
              "style": "Murattal",
              "server": "https://cdn.thebayaan.com/yasser-new",
              "surah_list": [1, 2]
            }]
          }
        ]
        """
        let count = try engine.loadRecitersJson(duplicateJson)
        XCTAssertEqual(count, 1)
        let resolved = try engine.reciter(id: "37761060-bd83-4b46-8fec-e71627eb0531")
        XCTAssertEqual(resolved?.id, "b5312425-cc6b-4e53-b862-5b389c5dea94")
        XCTAssertEqual(resolved?.slug, "yasser-salamah")

        _ = try engine.toggleFavoriteReciter(
            reciterId: "37761060-bd83-4b46-8fec-e71627eb0531",
            rewayatId: nil,
            nowMs: 1_700_000_000_000
        )
        let migrated = try engine.applyReciterMerges()
        XCTAssertGreaterThanOrEqual(migrated, 1)
        let favs = try engine.listFavoriteReciters()
        XCTAssertTrue(favs.contains(where: { $0.reciterId == "b5312425-cc6b-4e53-b862-5b389c5dea94" }))
        XCTAssertFalse(favs.contains(where: { $0.reciterId == "37761060-bd83-4b46-8fec-e71627eb0531" }))
    }

    // MARK: - F-TL-06: Legal Licenses Present in Repo & Bundled bayaan_data With Exact SHA-256

    func testBundledLegalLicenseFilesPresentAndSha256Matched() throws {
        let root = Self.repoRootURL()
        let expected: [(name: String, sha256: String)] = [
            ("NPL-1.2.txt", "77526bdbfac94132e5114c3a34492c33f915e4b7f310f00b9995500d3610cab5"),
            ("quran-asr-small-MIT.txt", "3a9d79091d3c680c22dfa9af3dc8dfa12e62f6f9eb94bad36361393453a5583c"),
            ("NoorBayan-Quranic-MIT.txt", "67fecc5f5049dedccb8b2a27b5d589eae359e795fbe88b70d438a90bb1e33f9c"),
            ("quranic-arabic-corpus-notice.txt", "1e9ee924029eb8b76e81b7584310b894d847f7caa9c8e27b282a41ba43675c03"),
            ("GPL-3.0.txt", "3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986"),
        ]

        let repoLicensesDir = root.appendingPathComponent("licenses", isDirectory: true)
        let stagedLicensesDir = root.appendingPathComponent("ios/BayaanApp/Resources/bayaan_data/licenses", isDirectory: true)

        for item in expected {
            let repoFile = repoLicensesDir.appendingPathComponent(item.name)
            XCTAssertTrue(FileManager.default.fileExists(atPath: repoFile.path), "Missing repo license: \(item.name)")
            XCTAssertEqual(try Self.sha256Hex(of: repoFile), item.sha256, "Repo SHA-256 mismatch: \(item.name)")

            let stagedFile = stagedLicensesDir.appendingPathComponent(item.name)
            XCTAssertTrue(FileManager.default.fileExists(atPath: stagedFile.path), "Missing staged license: \(item.name)")
            XCTAssertEqual(try Self.sha256Hex(of: stagedFile), item.sha256, "Staged SHA-256 mismatch: \(item.name)")
        }

        let manifestURL = root.appendingPathComponent("ios/BayaanApp/Resources/bayaan_data/asset-manifest.json")
        let manifestData = try Data(contentsOf: manifestURL)
        let manifestText = try XCTUnwrap(String(data: manifestData, encoding: .utf8))
        XCTAssertTrue(manifestText.contains("licenses/NPL-1.2.txt"))
        XCTAssertTrue(manifestText.contains("licenses/quran-asr-small-MIT.txt"))
    }
}
