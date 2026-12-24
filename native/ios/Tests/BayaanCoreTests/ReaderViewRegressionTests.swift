// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ReaderViewRegressionTests: XCTestCase {
    private static func unit(
        _ key: String,
        index: UInt32,
        hafs: [String],
        anchor: String,
        words: ClosedRange<UInt32> = 1...1
    ) -> VerseUnitModel {
        let parts = key.split(separator: ":")
        return VerseUnitModel(
            rewayah: .warsh,
            surah: UInt16(parts[0]) ?? 0,
            ayah: UInt16(parts[1]) ?? 0,
            key: key,
            index: index,
            firstWordId: words.lowerBound,
            lastWordId: words.upperBound,
            hafsKeys: hafs,
            anchorKey: anchor
        )
    }

    /// Warsh al-Baqarah where it divides and joins Hafs verses.
    private static let warshBaqarah = [
        unit("2:1", index: 0, hafs: ["2:1", "2:2"], anchor: "2:1"),
        unit("2:2", index: 1, hafs: ["2:3"], anchor: "2:3"),
        unit("2:253", index: 252, hafs: ["2:255"], anchor: "2:255:1", words: 100...106),
        unit("2:254", index: 253, hafs: ["2:255"], anchor: "2:255:8", words: 107...150),
        unit("2:285", index: 284, hafs: ["2:286"], anchor: "2:286"),
    ]

    // MARK: - Typed verse numbers

    /// Checks numbers against the Hafs counts, like the engine's parser.
    private func hafsParser(_ input: String) -> NavigationCommand? {
        let folded = input.replacingOccurrences(of: "٢", with: "2")
        for prefix in ["al-baqarah ", "surah 2 ", "2:", "2 : ", "2/"] where folded.hasPrefix(prefix) {
            guard let ayah = UInt16(folded.dropFirst(prefix.count)), (1...286).contains(ayah) else { return nil }
            return .verse(VerseKey(surah: 2, ayah: ayah))
        }
        if folded.hasPrefix("page ") { return UInt16(folded.dropFirst(5)).map { .page($0) } }
        return nil
    }

    func testTypedVerseIsReadWithoutTheHafsCounts() {
        for query in ["2:299", " 2 : 299", "2/299", "2-299", "2 - 299", "al-baqarah 299", "surah 2 299", "٢:٢٩٩"] {
            let typed = MushafSearchVerses.typedVerse(in: query, parse: hafsParser)
            XCTAssertEqual(typed?.surah, 2, query)
            XCTAssertEqual(typed?.ayah, 299, query)
        }
        for query in ["", "255", "page 42", "kursi", "al-baqarah", "99:1", "2:", "2:1234567"] {
            XCTAssertNil(MushafSearchVerses.typedVerse(in: query, parse: hafsParser), query)
        }
    }

    func testTypedNumberNamesTheVerseOfTheShownRewayah() throws {
        let units = Self.warshBaqarah
        func target(_ ayah: Int, _ rewayah: RewayahId = .warsh) -> MushafVerseTarget? {
            MushafSearchVerses.queryTarget(surah: 2, ayah: ayah, rewayah: rewayah, units: rewayah == .hafs ? [] : units)
        }
        let divided = try XCTUnwrap(target(254))
        XCTAssertEqual(divided.displayKey, "2:254")
        XCTAssertEqual(divided.anchor, "2:255:8")
        XCTAssertEqual(divided.pageVerseKey, VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(divided.wordIds, 107...150)
        XCTAssertEqual(target(2)?.pageVerseKey, VerseKey(surah: 2, ayah: 3))
        XCTAssertEqual(target(285)?.pageVerseKey, VerseKey(surah: 2, ayah: 286))
        XCTAssertNil(target(286))
        XCTAssertNil(target(0))
        XCTAssertNil(target(70_000))

        XCTAssertEqual(target(286, .hafs)?.displayKey, "2:286")
        XCTAssertNil(target(287, .hafs))
        // While the verses load, no Hafs verse stands in for them.
        XCTAssertNil(MushafSearchVerses.queryTarget(surah: 2, ayah: 2, rewayah: .warsh, units: []))
    }

    func testLastAyahIsTheRewayahsOwn() {
        XCTAssertEqual(MushafSearchVerses.lastAyah(ofSurah: 2, rewayah: .warsh, units: Self.warshBaqarah), 285)
        XCTAssertEqual(MushafSearchVerses.lastAyah(ofSurah: 2, rewayah: .hafs, units: []), 286)
        XCTAssertNil(MushafSearchVerses.lastAyah(ofSurah: 2, rewayah: .warsh, units: []))
    }

    func testLoadedVersesBelongToOneRewayah() {
        var units = SearchVerseUnits()
        let request = SearchVerseUnits.Request(rewayah: .warsh, surahs: [2, 0, 2, 1, 115])
        XCTAssertEqual(request.surahs, [1, 2])
        XCTAssertEqual(units.missing(from: request), [1, 2])
        units.add([2: Self.warshBaqarah], rewayah: .warsh)
        XCTAssertEqual(units.missing(from: request), [1])
        XCTAssertEqual(units.units(forSurah: 2, rewayah: .warsh).count, 5)
        XCTAssertTrue(units.units(forSurah: 2, rewayah: .qalun).isEmpty)
        XCTAssertEqual(units.missing(from: .init(rewayah: .qalun, surahs: [2])), [2])
        units.add([1: []], rewayah: .qalun)
        XCTAssertTrue(units.units(forSurah: 2, rewayah: .warsh).isEmpty)
        XCTAssertTrue(SearchVerseUnits.Request(rewayah: .hafs, surahs: [2]).surahs.isEmpty)
    }

    // MARK: - Labels of text hits

    func testHitIsLabelledWithTheVerseThatHoldsTheMatch() {
        func reference(_ ayah: UInt16, _ position: UInt32, _ rewayah: RewayahId = .warsh) -> String {
            let found = MushafSearchVerses.hitReference(
                verseKey: VerseKey(surah: 2, ayah: ayah),
                position: position,
                rewayah: rewayah,
                units: rewayah == .hafs ? [] : Self.warshBaqarah
            )
            return found.key + (found.rewayah.map { " " + $0.rawValue } ?? "")
        }
        XCTAssertEqual(reference(255, 1), "2:253 warsh")
        XCTAssertEqual(reference(255, 7), "2:253 warsh")
        XCTAssertEqual(reference(255, 8), "2:254 warsh")
        XCTAssertEqual(reference(2, 3), "2:1 warsh")
        XCTAssertEqual(reference(286, 1), "2:285 warsh")
        XCTAssertEqual(reference(255, 8, .hafs), "2:255")
        // No verse to name: the Hafs number says that it is one.
        XCTAssertEqual(reference(100, 1), "2:100 hafs")
    }

    // MARK: - Paging and notes of the Quran results

    private func outcome(_ count: Int, kind: QuranTextMatchKindModel = .phrase) -> QuranSearchOutcomeModel {
        let hits = (0..<count).map { index in
            SearchHit(
                verseKey: VerseKey(surah: 2, ayah: UInt16(index + 1)),
                arabicSnippet: "",
                translationSnippet: "",
                pageNumber: 2,
                score: 1
            )
        }
        let result = QuranTextSearchResultModel(
            kind: kind,
            hits: hits,
            ayahCount: UInt32(count),
            occurrenceCount: UInt32(count + 5)
        )
        return .text(result: result, rootSuggestions: [])
    }

    private func results(
        _ outcome: QuranSearchOutcomeModel,
        shown: Int = 30,
        rewayah: RewayahId = .hafs
    ) -> MushafQuranResults? {
        MushafQuranResults(outcome: outcome, shown: shown, pageSize: 30, rewayah: rewayah)
    }

    func testQuranResultsShowEveryAyahInPagesOfThirty() {
        let seventy = outcome(70)
        let first = results(seventy)
        XCTAssertEqual(first?.visibleHits.count, 30)
        XCTAssertEqual(first?.nextPageCount, 30)
        XCTAssertEqual(first?.ayahCount, 70)
        XCTAssertEqual(first?.matchCount, 75)
        XCTAssertEqual(results(seventy, shown: 60)?.nextPageCount, 10)
        XCTAssertEqual(results(seventy, shown: 90)?.visibleHits.count, 70)
        XCTAssertEqual(results(seventy, shown: 90)?.nextPageCount, 0)
        XCTAssertNil(results(outcome(0)))
        XCTAssertNil(results(.none))
        XCTAssertNil(results(.root(letters: "رحم", candidates: [], result: nil)))
    }

    func testChosenFormFiltersARootSearch() {
        func hit(_ ayah: UInt16) -> SearchHit {
            SearchHit(
                verseKey: VerseKey(surah: 2, ayah: ayah),
                arabicSnippet: "",
                translationSnippet: "",
                pageNumber: 2,
                score: 1
            )
        }
        let root = QuranRootModel(id: 7, root: "ر ح م", words: 339, ayahs: 2)
        let found = QuranRootSearchHitsModel(root: root, lemmas: [], hits: [hit(1), hit(2)])
        let outcome = QuranSearchOutcomeModel.root(letters: "رحم", candidates: [root], result: found)
        func ayahs(_ chosen: [SearchHit]?) -> [UInt16]? {
            MushafQuranResults(outcome: outcome, lemmaHits: chosen, shown: 30, pageSize: 30, rewayah: .hafs)?
                .visibleHits.map(\.verseKey.ayah)
        }
        XCTAssertEqual(ayahs(nil), [1, 2])
        XCTAssertEqual(ayahs([hit(2)]), [2])
    }

    func testQuranResultsSayHowTheyMatched() {
        XCTAssertEqual(results(outcome(1))?.note, MushafQuranResults.Note.none)
        XCTAssertEqual(results(outcome(1), rewayah: .warsh)?.note, .hafsText)
        XCTAssertEqual(results(outcome(1, kind: .allWords))?.note, .allWords)
        XCTAssertEqual(results(outcome(1, kind: .allWords), rewayah: .warsh)?.note, .allWords)
    }
}

/// The same decisions on the bundled mushaf data.
final class ReaderViewLiveDataTests: XCTestCase {
    private func openEngine() throws -> UniFfiBayaanEngine {
        let dataDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("BayaanApp/Resources/bayaan_data", isDirectory: true)
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bayaan_reader_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: tempDir) }
        let engine = try UniFfiBayaanEngine.openFast(
            dataDir.path,
            userDbPath: tempDir.appendingPathComponent("user.db").path,
            initialLanguage: .en,
            memoryTier: .standard4Gb
        )
        _ = try engine.hydrateBackground(cancel: nil)
        return engine
    }

    private func anchor(_ query: String, _ rewayah: RewayahId, _ engine: UniFfiBayaanEngine) throws -> String? {
        let typed = try XCTUnwrap(
            MushafSearchVerses.typedVerse(in: query) { engine.parseNavigationCommand(input: $0, script: .madani1421) },
            query
        )
        return MushafSearchVerses.queryTarget(
            surah: typed.surah,
            ayah: typed.ayah,
            rewayah: rewayah,
            units: rewayah == .hafs ? [] : try engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: typed.surah)
        )?.anchor
    }

    func testTypedVerseNumbersInEveryNumbering() throws {
        let engine = try openEngine()
        XCTAssertEqual(try anchor("2:100", .warsh, engine), "2:101")
        XCTAssertEqual(try anchor("2-100", .warsh, engine), "2:101")
        XCTAssertEqual(try anchor("al-baqarah 100", .warsh, engine), "2:101")
        XCTAssertEqual(try anchor("البقرة ١٠٠", .warsh, engine), "2:101")
        XCTAssertEqual(try anchor("2:254", .warsh, engine), "2:255:8")
        XCTAssertEqual(try anchor("2:285", .warsh, engine), "2:286")
        XCTAssertNil(try anchor("2:286", .warsh, engine))
        XCTAssertEqual(try anchor("106:5", .warsh, engine), "106:4:5")
        XCTAssertEqual(try anchor("5:122", .duri, engine), "5:120")
        XCTAssertNil(try anchor("2:286", .duri, engine))
        XCTAssertEqual(try anchor("112:5", .bazzi, engine), "112:4")
        XCTAssertEqual(try anchor("2:255", .shubah, engine), "2:255")
        XCTAssertEqual(try anchor("2:286", .hafs, engine), "2:286")
        XCTAssertNil(try anchor("106:5", .hafs, engine))
    }

    func testHitLabelsInWarsh() throws {
        let engine = try openEngine()
        func reference(_ key: VerseKey, _ position: UInt32) throws -> String {
            let found = MushafSearchVerses.hitReference(
                verseKey: key,
                position: position,
                rewayah: .warsh,
                units: try engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: key.surah)
            )
            return "\(found.key) \(found.rewayah?.rawValue ?? "")"
        }
        XCTAssertEqual(try reference(VerseKey(surah: 2, ayah: 255), 1), "2:253 warsh")
        XCTAssertEqual(try reference(VerseKey(surah: 2, ayah: 255), 8), "2:254 warsh")
        XCTAssertEqual(try reference(VerseKey(surah: 106, ayah: 4), 5), "106:5 warsh")
        // The Fatiha basmala is no numbered verse in Warsh.
        XCTAssertEqual(try reference(VerseKey(surah: 1, ayah: 1), 1), "1:1 hafs")
    }

    func testQuranSearchTakesOneLetterAndReturnsEveryAyah() throws {
        let engine = try openEngine()
        XCTAssertTrue(engine.isQuranQuery("ن"))
        XCTAssertTrue(engine.isQuranQuery("الله"))
        for query in ["2:255", "42", "kursi"] {
            XCTAssertFalse(engine.isQuranQuery(query), query)
        }
        let found = MushafQuranResults(
            outcome: try engine.searchQuranOutcome(query: "الله", cancel: nil),
            shown: 30,
            pageSize: 30,
            rewayah: .hafs
        )
        XCTAssertEqual(found?.visibleHits.count, 30)
        XCTAssertEqual(found?.nextPageCount, 30)
        XCTAssertGreaterThan(found?.ayahCount ?? 0, 1000)
    }
}

final class ReaderViewStateTests: XCTestCase {
    func testBookmarkChipNamesItsOwnRewayahOnly() {
        func text(_ verse: String?, _ rewayah: String?) -> String {
            QuickJumpBookmarkChips.text(surahName: "Al-Baqarah", verse: verse, otherRewayah: rewayah)
        }
        XCTAssertEqual(text("2:255", nil), "Al-Baqarah 2:255")
        XCTAssertEqual(text("2:253", "Warsh"), "Al-Baqarah 2:253 · Warsh")
        XCTAssertEqual(text(nil, "Warsh"), "Al-Baqarah · Warsh")
    }

    /// Hide text blanks the page only once the app hears the reciter, not while the model loads.
    func testTextStaysReadableWhileTheRecitationModelLoads() {
        func hidesText(_ phase: HifzRecitationPhase) -> Bool {
            MushafReaderView.resolveCanvasRecitationMask(
                hideTextSetting: true,
                phase: phase,
                isRecitationAvailable: true,
                revealedWords: [],
                revealedThrough: nil
            ).hideText
        }
        XCTAssertFalse(hidesText(.loadingEngine))
        XCTAssertTrue(hidesText(.listening))
        XCTAssertTrue(hidesText(.paused))
        XCTAssertTrue(HifzRecitationPhase.loadingEngine.isTakeActive)
    }

    func testPlayingRewayahComesFromTheCatalogueStream() {
        func stream(_ rewayah: RewayahId?) -> CatalogRewayatStream {
            CatalogRewayatStream(
                id: "087ec556-62b2-459b-ba78-772ccbd2a2b7",
                reciterId: "r",
                rawName: "",
                slug: "",
                displayName: "",
                mushafRewayah: rewayah,
                serverUrl: ""
            )
        }
        let warsh = MushafReaderView.shownRewayah(of: stream(.warsh))
        XCTAssertEqual(warsh.rewayah, .warsh)
        XCTAssertFalse(warsh.isFallback)
        let withoutText = MushafReaderView.shownRewayah(of: stream(nil))
        XCTAssertEqual(withoutText.rewayah, .hafs)
        XCTAssertTrue(withoutText.isFallback)
    }
}
