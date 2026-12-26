// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
import Foundation
import XCTest

/// Bridge coverage for saved verses, library lookups, the default reciter and the catalogue sync.
/// Like `SwiftBridgeRegressionTests`, it uses no UI module and runs against the Rust library.
final class BridgeSecondWaveTests: XCTestCase {
    // MARK: - Fixtures

    private let misharyId = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_bridge_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Opens the real Quran databases (`scripts/sync-assets.sh`), or skips the test without them.
    private func openBundledAssets() throws -> any BayaanEngineProtocol {
        let nativeRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // native
        let assets = nativeRoot.appendingPathComponent("assets-linked", isDirectory: true)
        guard FileManager.default.fileExists(atPath: assets.appendingPathComponent("mushaf").path) else {
            throw XCTSkip("assets-linked is not staged")
        }
        return try UniFfiBayaanEngine.openAssetsDir(assets.path)
    }

    private func stream(_ id: String, name: String = "Hafs A'n Assem", surahs: [Int]) -> String {
        #"{"id":"\#(id)","name":"\#(name)","style":"murattal","server":"https://cdn.example/\#(id)","surah_list":\#(surahs)}"#
    }

    private func reciter(_ id: String, _ streams: [String]) -> String {
        #"{"id":"\#(id)","name":"\#(id)","rewayat":[\#(streams.joined(separator: ","))]}"#
    }

    /// Another reciter with three surahs, and the default one with a partial and a complete recording.
    private func engineWithReciters() throws -> any BayaanEngineProtocol {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let other = reciter("other", [stream("other-hafs", surahs: [1, 2, 3])])
        let mishary = reciter(misharyId, [
            stream("ad-dorai", name: "AlDorai A'n Al-Kisa'ai", surahs: [12, 14, 87]),
            stream("hafs", surahs: Array(1...114)),
        ])
        try engine.loadRecitersJson("[\(other),\(mishary)]")
        return engine
    }

    private let noon = LocalTimeContext(
        nowUnixMs: 1_797_000_000_000,
        localYmd: "2026-12-11",
        localHour: 12,
        localWeekday: 6,
        tzOffsetMinutes: 0
    )

    // MARK: - Saved verses

    func testSavedVerseIsDescribedInTheRewayahItWasSavedIn() throws {
        let engine = try openBundledAssets()
        // Warsh joins Hafs 2:1 and 2:2, so its numbers run one behind.
        let saved = try engine.describeSavedVerse(rewayah: .warsh, verseKeys: ["2:6"])
        XCTAssertEqual(saved.label, "2:5")
        XCTAssertEqual(saved.unitKeys, ["2:5"])
        XCTAssertFalse(saved.text.isEmpty)
        XCTAssertEqual(try engine.verseUnitTexts(rewayah: .warsh, unitKeys: saved.unitKeys), [saved.text])

        let unnumbered = try engine.describeSavedVerse(rewayah: .warsh, verseKeys: ["1:1"])
        XCTAssertEqual(unnumbered.label, "Hafs 1:1")
        XCTAssertEqual(unnumbered.unitKeys, [])
        XCTAssertEqual(unnumbered.text, "")

        XCTAssertThrowsError(try engine.verseUnitTexts(rewayah: .warsh, unitKeys: ["1:8"]))
    }

    // MARK: - Library lookups

    func testCustomRecitersAreFoundWithoutExactSpelling() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let own = CustomReciterRecord(id: "own-1", name: "أحمد", createdAtMs: 1)
        try engine.upsertCustomReciter(own)

        XCTAssertEqual(try engine.searchCustomReciters(query: "احمد", limit: 3), [own])
        XCTAssertEqual(try engine.searchCustomReciters(query: "زيد", limit: 3), [])
    }

    func testDownloadWithoutARewayahPlaysOnlyForTheFirstOne() throws {
        let engine = try engineWithReciters()
        let download = DownloadedSurahModel(
            reciterId: misharyId,
            rewayatId: "",
            surahNumber: 12,
            localPath: "downloads/012.mp3",
            fileSizeBytes: 1,
            downloadedAtMs: 1
        )
        try engine.upsertDownloadedSurah(download)

        func found(_ rewayatId: String) throws -> DownloadedSurahModel? {
            try engine.findDownloadForPlayback(reciterId: misharyId, surahNumber: 12, rewayatId: rewayatId)
        }
        XCTAssertEqual(try found("ad-dorai"), download)
        XCTAssertNil(try found("hafs"))
    }

    // MARK: - Default reciter and widgets

    func testSurahAskedForWithoutARewayahPlaysARecordingThatHasIt() throws {
        let engine = try engineWithReciters()
        XCTAssertEqual(try engine.defaultReciter()?.id, misharyId)
        XCTAssertEqual(try engine.defaultReciterRewayatId(forSurah: 18, preferredRewayatId: nil), "hafs")
        XCTAssertEqual(try engine.defaultReciterRewayatId(forSurah: 12, preferredRewayatId: "ad-dorai"), "ad-dorai")
        XCTAssertEqual(try engine.defaultReciterRewayatId(forSurah: 18, preferredRewayatId: "ad-dorai"), "hafs")

        XCTAssertEqual(try engine.widgetRewayatId(forSurah: 12, reciterId: nil, hasAyah: false), "hafs")
        XCTAssertNil(try engine.widgetRewayatId(forSurah: 18, reciterId: "other", hasAyah: false))
    }

    // MARK: - Catalogue sync

    func testReciterPagesReplaceTheCatalogueOrChangeNothing() throws {
        let engine = try engineWithReciters()
        func ids() throws -> [String] {
            try engine.listRecitersSortedByName(arabic: false).map(\.id)
        }
        let before = try ids()

        XCTAssertThrowsError(try engine.replaceRecitersFromApiPages(["<html>502 Bad Gateway</html>"]))
        XCTAssertEqual(try ids(), before)

        let added = reciter("added", [stream("added-live", surahs: [1])])
        let count = try engine.replaceRecitersFromApiPages([#"{"data":[\#(added)],"meta":{"total_pages":1}}"#])
        XCTAssertEqual(count, 1)
        XCTAssertEqual(try ids(), ["added"])
    }

    // MARK: - CarPlay snapshot

    func testCarSnapshotCarriesTheTopRewayahAndReadsSnapshotsSavedWithoutIt() throws {
        let engine = try engineWithReciters()
        let snapshot = try engine.carBuildSnapshot(time: noon)
        XCTAssertEqual(snapshot.topReciterId, misharyId)
        XCTAssertEqual(snapshot.topRewayatId, "hafs")

        let encoded = try JSONEncoder().encode(snapshot)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        XCTAssertNotNil(object.removeValue(forKey: "topRewayatId"))
        let old = try JSONSerialization.data(withJSONObject: object)
        let decoded = try JSONDecoder().decode(CarSnapshotModel.self, from: old)
        XCTAssertNil(decoded.topRewayatId)
        XCTAssertEqual(decoded.topReciterId, misharyId)
    }

    // MARK: - Universal search

    func testQuranSearchThatCouldNotRunIsReported() throws {
        // The index is an unreadable file, as an interrupted extraction leaves it.
        let assets = try makeTempDir()
        let databases = assets.appendingPathComponent("databases", isDirectory: true)
        try FileManager.default.createDirectory(at: databases, withIntermediateDirectories: true)
        try Data(repeating: 0x42, count: 4096)
            .write(to: databases.appendingPathComponent("quran-search-v1.db"))
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.openAssetsDir(assets.path)

        XCTAssertTrue(try engine.searchUniversal(query: "الكهف", cancel: nil).quranSearchFailed)
        XCTAssertFalse(try engine.searchUniversal(query: "kahf", cancel: nil).quranSearchFailed)
    }

    // MARK: - Mushaf player

    func testCachedTimestampsAreIgnoredWhenNothingWaitsForThem() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        XCTAssertNil(try engine.mushafPlayerProvideCachedTimestamps(rewayatId: "hafs", surah: 112))
    }

    // MARK: - Numbering of the rewayah on screen

    func testTypedVerseIsReadInTheRewayahOnScreen() throws {
        let engine = try openBundledAssets()
        func parse(_ input: String) -> RewayahNavigationCommand? {
            engine.parseNavigationCommandForRewayah(input: input, script: .madani1421, rewayah: .warsh)
        }
        XCTAssertEqual(
            parse("2:5"),
            RewayahNavigationCommand(
                command: .navigate(.verse(VerseKey(surah: 2, ayah: 6))),
                rewayahVerse: RewayahVerseNumber(surah: 2, ayah: 5)
            )
        )
        XCTAssertEqual(parse("ayah 5"), RewayahNavigationCommand(command: .ayahInCurrentSurah(5)))
        XCTAssertNil(parse("1:8"))
        XCTAssertNil(engine.parseNavigationCommand(input: "ayah 5", script: .madani1421))
    }

    func testHizbStartsOnItsOwnPage() throws {
        let engine = try openBundledAssets()
        XCTAssertEqual(try engine.pageForHizb(hizb: 3, script: .madani1421), 22)
        XCTAssertGreaterThan(try engine.pageForHizb(hizb: 2, script: .madani1421), 1)
        XCTAssertThrowsError(try engine.pageForHizb(hizb: 61, script: .madani1421))
    }

    func testReadingRowCarriesTheTranslationsItDrawsOn() throws {
        let engine = try openBundledAssets()
        let rows = try engine.m4PlayerRewayahSurahVerses(rewayah: .warsh, surah: 2)
        let first = try XCTUnwrap(rows.first { $0.unitKey == "2:1" })
        XCTAssertEqual(first.translationParts.map(\.hafsKey), ["2:1", "2:2"])
        XCTAssertEqual(first.translationParts.map(\.ownedHere), [true, true])
    }

    func testMarksAreNumberedByTheRewayahOnScreen() throws {
        let engine = try openBundledAssets()
        try engine.addFlatBookmark(
            FlatBookmarkModel(id: "bm", verseKey: "2:6", surahNumber: 2, ayahNumber: 6, createdAtMs: 1, updatedAtMs: 1)
        )
        XCTAssertEqual(
            try engine.unitAnnotationsForSurah(rewayah: .warsh, surah: 2),
            [UnitAnnotationMarksModel(unitKey: "2:5", bookmarkRowKeys: ["2:6"])]
        )
    }

    // MARK: - Recent reading places

    func testRecentReadsKeepThePlaceLeftByAJump() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        try engine.startRecentRead(surahId: 2, page: 2, nowMs: 10)
        try engine.updateActiveRead(surahId: 2, page: 3, nowMs: 20)
        let jumped = try engine.startRecentRead(surahId: 36, page: 440, nowMs: 30)
        XCTAssertEqual(jumped.map(\.page), [440, 3])

        let resumed = try engine.resumeRecentRead(index: 1, nowMs: 40)
        XCTAssertEqual(resumed.first, RecentReadModel(surahId: 2, page: 3, timestampMs: 40))
        XCTAssertEqual(try engine.listRecentReads(), resumed)

        try engine.clearRecentReads()
        XCTAssertEqual(try engine.listRecentReads(), [])
    }

    // MARK: - Allah-name highlight switch

    func testHighlightSwitchBringsTheChosenColourBack() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        try engine.updateAppSettings(
            AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: .emerald)
        )
        let off = try engine.setAllahNameHighlightEnabled(false)
        XCTAssertEqual(off.allahNameHighlightColor, AllahHighlightStyle.none)
        XCTAssertEqual(off.chosenAllahNameHighlightColor, .emerald)

        let on = try engine.setAllahNameHighlightEnabled(true)
        XCTAssertEqual(on.allahNameHighlightColor, .emerald)
        XCTAssertEqual(try engine.getAppSettings(), on)
    }
}
