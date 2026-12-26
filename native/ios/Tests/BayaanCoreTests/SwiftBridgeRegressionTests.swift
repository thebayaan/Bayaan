// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
import Foundation
import XCTest

/// Regression tests for the Rust bridge and its core models. They use no UI module, so they also run
/// on Linux against the compiled Rust library.
final class SwiftBridgeRegressionTests: XCTestCase {
    // MARK: - Fixtures

    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_bridge_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// Opens the real Quran databases (`scripts/sync-assets.sh`), or skips the test without them.
    private func openBundledAssets() throws -> UniFfiBayaanEngine {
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

    // MARK: - Time left on Continue Listening cards (`RecentReciterCard.tsx`)

    func testRemainingTimeIsSaidInTheAppLanguage() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        func label(_ remaining: Double, of duration: Double = 10_000) -> String {
            engine.formatRemainingTime(remainingSeconds: remaining, effectiveDurationSeconds: duration)
        }

        XCTAssertEqual(label(45), "45s")
        XCTAssertEqual(label(720), "12m")
        XCTAssertEqual(label(7_200), "2h")

        engine.setLanguage(.ar)
        XCTAssertEqual(label(0), "٠ ث")
        XCTAssertEqual(label(45), "٤٥ ث")
        XCTAssertEqual(label(720), "١٢ د")
        XCTAssertEqual(label(7_200), "٢ س")
        XCTAssertEqual(label(10, of: 0), "—", "An unknown duration has no unit to translate")
    }

    // MARK: - Search snippets (`utils/search/verseSnippet.ts`)

    private func hit(words count: Int, matching positions: [UInt16]) -> SearchHit {
        SearchHit(
            verseKey: VerseKey(surah: 2, ayah: 282),
            arabicSnippet: (1...count).map { "w\($0)" }.joined(separator: " "),
            translationSnippet: "",
            pageNumber: 48,
            score: 100,
            matches: positions.map { SearchMatchSpanModel(position: $0, length: 1) }
        )
    }

    func testShortAyahIsShownWhole() {
        let snippet = hit(words: 20, matching: [3, 20]).verseSnippet
        XCTAssertEqual(snippet.text, (1...20).map { "w\($0)" }.joined(separator: " "))
        XCTAssertFalse(snippet.cutStart)
        XCTAssertFalse(snippet.cutEnd)
        XCTAssertEqual(snippet.matchedPositions, [3, 20])
    }

    func testLongAyahIsCutToTwentyWordsFromFiveBeforeTheFirstMatch() {
        let searchHit = hit(words: 128, matching: [60, 61, 100])
        let snippet = searchHit.verseSnippet
        XCTAssertEqual(snippet.text, (55...74).map { "w\($0)" }.joined(separator: " "))
        XCTAssertTrue(snippet.cutStart)
        XCTAssertTrue(snippet.cutEnd)
        XCTAssertEqual(snippet.matchedPositions, [6, 7], "Positions follow the words shown")
        XCTAssertEqual(searchHit.matchedPositions, [60, 61, 100], "Recents keep the ayah's own positions")
    }

    func testSnippetKeepsTwentyWordsNearEitherEnd() {
        let start = hit(words: 128, matching: [2]).verseSnippet
        XCTAssertEqual(start.text, (1...20).map { "w\($0)" }.joined(separator: " "))
        XCTAssertFalse(start.cutStart)
        XCTAssertTrue(start.cutEnd)
        XCTAssertEqual(start.matchedPositions, [2])

        let end = hit(words: 128, matching: [127]).verseSnippet
        XCTAssertEqual(end.text, (109...128).map { "w\($0)" }.joined(separator: " "))
        XCTAssertTrue(end.cutStart)
        XCTAssertFalse(end.cutEnd)
        XCTAssertEqual(end.matchedPositions, [19])
    }

    func testSnippetOpensAtTheAyahStartWithoutAMatch() {
        let snippet = hit(words: 128, matching: []).verseSnippet
        XCTAssertEqual(snippet.text, (1...20).map { "w\($0)" }.joined(separator: " "))
        XCTAssertFalse(snippet.cutStart)
        XCTAssertTrue(snippet.cutEnd)
        XCTAssertEqual(snippet.matchedPositions, [])
    }

    func testLiveSearchHitInALongAyahShowsItsMatchedWords() throws {
        let engine = try openBundledAssets()
        let longAyah = VerseKey(surah: 2, ayah: 282)
        let found = engine.searchQuran(query: "تجارة حاضرة", limit: 50, offset: 0)
        let searchHit = try XCTUnwrap(found.first { $0.verseKey == longAyah })
        let first = try XCTUnwrap(searchHit.matchedPositions.first)
        XCTAssertGreaterThan(first, 20, "The match must be out of the opening of the ayah")

        let ayahWords = searchHit.arabicSnippet.split(separator: " ")
        let snippet = searchHit.verseSnippet
        let shownWords = snippet.text.split(separator: " ")
        XCTAssertEqual(ayahWords.count, 128)
        XCTAssertEqual(shownWords.count, 20)
        XCTAssertEqual(
            snippet.matchedPositions.map { shownWords[Int($0) - 1] },
            searchHit.matchedPositions.map { ayahWords[Int($0) - 1] }
        )
    }

    // MARK: - Bookmarks and highlights on part of a Hafs verse (`unitAnnotations.ts`)

    func testBookmarksAndHighlightsKeepTheirAnchorAndRewayah() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        let hafsVerse = VerseKey(surah: 1, ayah: 7)
        for (index, anchor) in ["1:7:1", "1:7:5"].enumerated() {
            try engine.addFlatBookmark(
                FlatBookmarkModel(
                    id: "bm-\(anchor)", verseKey: anchor, surahNumber: 1, ayahNumber: 7,
                    rewayahId: .warsh, createdAtMs: Int64(2 - index), updatedAtMs: 2
                )
            )
            try engine.upsertAnnotatedHighlight(
                AnnotatedHighlightModel(
                    id: "hl-\(anchor)", verseKey: anchor, surahNumber: 1, ayahNumber: 7,
                    color: index == 0 ? .yellow : .blue, rewayahId: .warsh, createdAtMs: 1, updatedAtMs: 1
                )
            )
        }
        engine.addBookmark(
            Bookmark(id: "bm-1:2", verseKey: VerseKey(surah: 1, ayah: 2), pageNumber: 1, label: nil, createdAtMs: 0)
        )

        let bookmarks = engine.listBookmarks()
        XCTAssertEqual(bookmarks.map(\.anchor), ["1:7:1", "1:7:5", "1:2"])
        XCTAssertEqual(bookmarks.map(\.rewayahId), [.warsh, .warsh, .hafs])
        XCTAssertEqual(bookmarks.prefix(2).map(\.verseKey), [hafsVerse, hafsVerse])

        let highlights = engine.highlights(forSurah: 1)
        XCTAssertEqual(highlights.map(\.anchor), ["1:7:1", "1:7:5"])
        XCTAssertEqual(highlights.map(\.rewayahId), [.warsh, .warsh])
        XCTAssertEqual(highlights.map(\.verseKey), [hafsVerse, hafsVerse])
        XCTAssertEqual(Set(highlights.map(\.colorHex)).count, 2, "Each part keeps its own colour")
    }

    func testStoredAnchorMarksOnlyTheVerseItWasSavedOn() throws {
        let engine: any BayaanEngineProtocol = try openBundledAssets()
        let warsh = try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: 1)
        let hafs = try engine.rewayahVerseUnitsForSurah(rewayah: .hafs, surah: 1)
        let shubah = try engine.rewayahVerseUnitsForSurah(rewayah: .shubah, surah: 1)

        // Warsh reads Hafs 1:7 as two verses, 1:6 and 1:7.
        XCTAssertEqual(warsh.marked(byAnchor: "1:7:1", savedIn: .warsh).map(\.key), ["1:6"])
        XCTAssertEqual(warsh.marked(byAnchor: "1:7:5", savedIn: .warsh).map(\.key), ["1:7"])
        // A Hafs mark, or one from before verse parts had anchors, is on all of Hafs 1:7.
        XCTAssertEqual(warsh.marked(byAnchor: "1:7", savedIn: .hafs).map(\.key), ["1:6", "1:7"])
        XCTAssertEqual(warsh.marked(byAnchor: "1:7", savedIn: .warsh).map(\.key), ["1:6", "1:7"])
        // Hafs has no verse for a part, so its page paints none of it.
        XCTAssertEqual(hafs.marked(byAnchor: "1:7:1", savedIn: .warsh).map(\.key), [])
        XCTAssertEqual(hafs.marked(byAnchor: "1:7", savedIn: .hafs).map(\.key), ["1:7"])
        // Another rewayah shows the verses that hold the text from the anchored word on.
        XCTAssertEqual(shubah.marked(byAnchor: "1:7:5", savedIn: .warsh).map(\.key), ["1:7"])

        // Warsh reads Hafs 2:1 and 2:2 as one verse.
        let baqarah = try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: 2)
        XCTAssertEqual(baqarah.marked(byAnchor: "2:2", savedIn: .hafs).map(\.key), ["2:1"])
    }

    // MARK: - Writes the user database refuses (`VerseNoteSheet.tsx` `saveNote`)

    func testRefusedBookmarkAndNoteWritesAreReported() throws {
        let engine: any BayaanEngineProtocol = try UniFfiBayaanEngine.inMemory()
        func bookmark(_ key: VerseKey) -> Bookmark {
            Bookmark(id: "bm-\(key.keyString)", verseKey: key, pageNumber: 1, label: nil, createdAtMs: 1)
        }
        func note(_ key: VerseKey) -> VerseNote {
            VerseNote(id: "note-\(key.keyString)", verseKey: key, body: "Reflection", tags: [], updatedAtMs: 1)
        }
        let saved = VerseKey(surah: 1, ayah: 7)
        let refused = VerseKey(surah: 1, ayah: 99)

        XCTAssertTrue(engine.addBookmark(bookmark(saved)))
        XCTAssertTrue(engine.upsertNote(note(saved)))
        XCTAssertFalse(engine.addBookmark(bookmark(refused)))
        XCTAssertFalse(engine.upsertNote(note(refused)))
        XCTAssertEqual(engine.listBookmarks().map(\.verseKey), [saved])
        XCTAssertNil(engine.getNote(for: refused))
    }

    // MARK: - Allah-name highlight colour (`mushafSettingsStore.ts` `toggleAllahNameHighlight`)

    func testSwitchingTheAllahNameHighlightOffKeepsItsColour() throws {
        let userDb = try makeTempDir().appendingPathComponent("user.db").path
        do {
            let engine = try UniFfiBayaanEngine(userDbPath: userDb)
            XCTAssertEqual(try engine.getAppSettings().chosenAllahNameHighlightColor, .gold)

            var settings = try engine.updateAppSettings(
                AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: .rose)
            )
            XCTAssertEqual(settings.chosenAllahNameHighlightColor, .rose)

            settings = try engine.updateAppSettings(
                AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: AllahHighlightStyle.none)
            )
            XCTAssertEqual(settings.allahNameHighlightColor, .none)
            XCTAssertEqual(settings.chosenAllahNameHighlightColor, .rose)

            // The settings screen saves "off" a second time through its own store.
            settings = try engine.updateAppSettings(
                AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: AllahHighlightStyle.none)
            )
            XCTAssertEqual(settings.chosenAllahNameHighlightColor, .rose)
        }
        let relaunched = try UniFfiBayaanEngine(userDbPath: userDb).getAppSettings()
        XCTAssertEqual(relaunched.allahNameHighlightColor, .none)
        XCTAssertEqual(relaunched.chosenAllahNameHighlightColor, .rose)
    }

    func testRnUpgradeKeepsTheColourOfAHighlightThatIsOff() throws {
        let legacy = try makeTempDir()
        let asyncStorage = legacy.appendingPathComponent("RCTAsyncLocalStorage_V1", isDirectory: true)
        try FileManager.default.createDirectory(at: asyncStorage, withIntermediateDirectories: true)
        let rnSettings = #"{"state":{"showAllahNameHighlight":false,"allahNameHighlightColor":"emerald"},"version":22}"#
        try JSONSerialization.data(withJSONObject: ["mushaf-settings": rnSettings])
            .write(to: asyncStorage.appendingPathComponent("manifest.json"))

        let engine = try UniFfiBayaanEngine(userDbPath: legacy.appendingPathComponent("user_data_v3.db").path)
        try engine.migrateIosRnV2(
            paths: IosMigrationPathsModel(
                documentsDir: legacy.appendingPathComponent("Documents").path,
                sqliteDir: legacy.appendingPathComponent("SQLite").path,
                asyncStorageDir: asyncStorage.path,
                appGroupDir: legacy.appendingPathComponent("AppGroup").path
            )
        )

        let settings = try engine.getAppSettings()
        XCTAssertEqual(settings.allahNameHighlightColor, .none)
        XCTAssertEqual(settings.chosenAllahNameHighlightColor, .emerald)
    }
}
