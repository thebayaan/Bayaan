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

    // MARK: - Search history

    private func historyPage(_ page: Int) -> MushafSearchHistoryItem {
        MushafSearchHistoryItem(type: .page, label: "Page \(page)", page: page, timestamp: Int64(page))
    }

    private func historyVerse(_ ayah: UInt16, time: Int64 = 1) throws -> MushafSearchHistoryItem {
        let target = try XCTUnwrap(
            MushafSearchVerses.queryTarget(surah: 2, ayah: Int(ayah), rewayah: .hafs, units: [])
        )
        return MushafSearchHistoryItem(target: target, label: "Al-Baqarah 2:\(ayah)", timestamp: time)
    }

    func testSearchHistoryKeepsTenResultsNewestFirst() throws {
        var items: [MushafSearchHistoryItem] = []
        for page in 1...11 { items = MushafSearchHistoryItem.adding(historyPage(page), to: items) }
        XCTAssertEqual(items.map(\.page), (2...11).reversed().map { $0 })
        items = MushafSearchHistoryItem.adding(historyPage(9), to: items)
        XCTAssertEqual(items.map(\.page), [9, 11, 10, 8, 7, 6, 5, 4, 3, 2])

        var verses = MushafSearchHistoryItem.adding(try historyVerse(255), to: [])
        verses = MushafSearchHistoryItem.adding(try historyVerse(256), to: verses)
        verses = MushafSearchHistoryItem.adding(try historyVerse(255, time: 9), to: verses)
        XCTAssertEqual(verses.map(\.verse), [255, 256])
        XCTAssertEqual(verses.first?.timestamp, 9)
    }

    func testSearchHistoryReadsTheListOfTheReactNativeApp() throws {
        let json = """
        [{"type":"verse","label":"Al-Baqarah 2:255","timestamp":1766500000000,"surahId":2,"verse":255,
          "flash":{"verseKey":"2:255","positions":[1,3]}},
         {"type":"verse","label":"Al-Baqarah 2:254 · Warsh","timestamp":4,"surahId":2,"anchor":"2:255:8","rewayah":"warsh"},
         "broken",
         {"type":"juz","label":"Juz 'Amma","timestamp":3,"juz":30,"page":582},
         {"type":"page","label":"Page 42","timestamp":2,"page":42},
         {"type":"surah","label":"Al-Baqarah","timestamp":1,"surahId":2}]
        """
        let items = MushafSearchHistoryItem.decode(json)
        XCTAssertEqual(items.map(\.type), [.verse, .verse, .juz, .page, .surah])
        XCTAssertEqual(items.first?.timestamp, 1_766_500_000_000)
        XCTAssertEqual(items.first?.flash?.positions, [1, 3])
        XCTAssertEqual(MushafSearchHistoryItem.decode(MushafSearchHistoryItem.encode(items)), items)

        func opened(_ rewayah: RewayahId, _ units: [VerseUnitModel]) -> [MushafSearchHistoryItem.Destination?] {
            items.map { $0.destination(rewayah: rewayah, units: units) }
        }
        let kursi = VerseKey(surah: 2, ayah: 255)
        // Warsh 2:254 is the second part of Hafs 2:255, and it alone is opened again.
        let second = try XCTUnwrap(
            MushafSearchVerses.queryTarget(surah: 2, ayah: 254, rewayah: .warsh, units: Self.warshBaqarah)
        )
        XCTAssertEqual(second.displayKey, "2:254")
        XCTAssertEqual(
            opened(.warsh, Self.warshBaqarah),
            [.verse(kursi), .target(second), .page(582), .page(42), .surah(2)]
        )
        XCTAssertEqual(
            opened(.hafs, [])[1],
            MushafSearchVerses.queryTarget(surah: 2, ayah: 255, rewayah: .hafs, units: []).map { .target($0) }
        )
        // While the verses load, the page opens and no verse is named.
        XCTAssertEqual(opened(.warsh, [])[1], .pageOfVerse(kursi))
        XCTAssertEqual(items.map { $0.needsHafsLabel(shown: .warsh) }, [true, false, false, false, false])
        XCTAssertFalse(items[0].needsHafsLabel(shown: .hafs))

        for broken in ["[broken", "{}", "", "[]"] {
            XCTAssertTrue(MushafSearchHistoryItem.decode(broken).isEmpty, broken)
        }
        XCTAssertTrue(MushafSearchHistoryItem.decode(nil).isEmpty)
        let outside = MushafSearchHistoryItem(type: .surah, label: "", surahId: 115, timestamp: 1)
        XCTAssertNil(outside.destination(rewayah: .hafs, units: []))
    }

    func testReopenedHitFlashesTheWordsOfItsOwnVerseOnly() {
        let json = """
        [{"type":"verse","label":"x","timestamp":1,"surahId":2,"verse":255,
          "flash":{"verseKey":"2:255","positions":[1,3,70000]}}]
        """
        let item = MushafSearchHistoryItem.decode(json).first
        XCTAssertEqual(item?.flashWords(of: VerseKey(surah: 2, ayah: 255)), [1, 3])
        XCTAssertEqual(item?.flashWords(of: VerseKey(surah: 2, ayah: 256)), [])
        XCTAssertEqual(historyPage(3).flashWords(of: VerseKey(surah: 2, ayah: 255)), [])
    }

    // MARK: - A Quran search without rows

    func testSearchSaysSearchingThenFailedOnlyForAQuranQuery() {
        func status(rows: Bool = false, quran: Bool = true, answered: Bool, failed: Bool = false) -> MushafQuranStatus {
            MushafQuranStatus(hasRows: rows, isQuranQuery: quran, answered: answered, failed: failed)
        }
        XCTAssertEqual(status(answered: false), .searching)
        // A failure of the query before does not show while the next one runs.
        XCTAssertEqual(status(answered: false, failed: true), .searching)
        XCTAssertEqual(status(answered: true, failed: true), .failed)
        XCTAssertEqual(status(answered: true), .idle)
        // The last rows stay on screen while the next search runs.
        XCTAssertEqual(status(rows: true, answered: false), .idle)
        XCTAssertEqual(status(quran: false, answered: false), .idle)
        XCTAssertEqual(status(quran: false, answered: true, failed: true), .idle)
    }

    func testRecentReadChipsKeepThePlaceOfEachEntry() {
        let surah = SurahMeta(
            id: 18,
            name: "Al-Kahf",
            nameArabic: "الكهف",
            translatedNameEnglish: "The Cave",
            revelationPlace: .makkah,
            versesCount: 110,
            startPage: 293,
            endPage: 304,
            juzStart: 15
        )
        let places = [
            MushafRecentRead(surahId: nil, page: 42, timestamp: 3),
            MushafRecentRead(surahId: 18, page: 293, timestamp: 2),
        ]
        let chips = QuickJumpRecentReadChips.chips(of: places, surahs: [surah])
        XCTAssertEqual(chips.map(\.index), [1])
        XCTAssertEqual(chips.map(\.page), [293])
    }

    func testVerseOfAnotherRewayahIsSavedByItsHafsLocation() throws {
        let target = try XCTUnwrap(
            MushafSearchVerses.queryTarget(surah: 2, ayah: 254, rewayah: .warsh, units: Self.warshBaqarah)
        )
        let item = MushafSearchHistoryItem(target: target, label: "x", timestamp: 1)
        XCTAssertEqual(item.surahId, 2)
        XCTAssertNil(item.verse)
        XCTAssertEqual(item.anchor, "2:255:8")
        XCTAssertEqual(item.rewayah, "warsh")
        XCTAssertEqual(item.anchorSurah, 2)
    }
}

/// The same decisions on the bundled mushaf data.
final class ReaderViewLiveDataTests: XCTestCase {
    fileprivate func openEngine() throws -> UniFfiBayaanEngine {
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
        guard let typed = MushafSearchVerses.typedVerse(
            in: query,
            script: .madani1421,
            rewayah: rewayah,
            engine: engine
        ) else { return nil }
        return MushafSearchVerses.queryTarget(
            surah: typed.surah,
            ayah: typed.ayah,
            rewayah: rewayah,
            units: try engine.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: typed.surah)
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
        // Hafs numbers are the navigation parser's own.
        XCTAssertNil(try anchor("2:286", .hafs, engine))
        // The quick jump's rows carry the Hafs key and the number of the shown rewayah.
        let rows = QuickJumpParser.parse(rawQuery: "2:285", rewayah: .warsh, engine: engine)
        guard case let .verse(key, _, label, _)? = rows.first else { return XCTFail("no verse row") }
        XCTAssertEqual(key, VerseKey(surah: 2, ayah: 286))
        XCTAssertTrue(label.hasSuffix(" 2:285"), label)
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

    /// "ن و ر" also reads as Surah An-Nur; a root answer has no surah row, before or after it arrives.
    func testRootQueryHidesTheSurahRow() throws {
        let engine = try openEngine()
        func rows(_ query: String) throws -> (pending: Bool, answered: Bool, outcome: QuranSearchOutcomeModel) {
            let outcome = try engine.searchQuranOutcome(query: query, cancel: nil)
            return (
                QuickJumpSheetView.allowsNavigationResults(outcome: nil, mayBeRoot: engine.mayBeRootQuery(query)),
                QuickJumpSheetView.allowsNavigationResults(outcome: outcome, mayBeRoot: false),
                outcome
            )
        }
        let root = try rows("ن و ر")
        XCTAssertFalse(root.pending)
        XCTAssertFalse(root.answered)
        guard case let .root(_, _, result?) = root.outcome else { return XCTFail("no root answer") }
        XCTAssertFalse(result.lemmas.isEmpty)

        let word = try rows("نور")
        XCTAssertTrue(word.pending)
        XCTAssertTrue(word.answered)
        guard case .text = word.outcome else { return XCTFail("no text answer") }

        // The query a root suggestion writes finds that root.
        let typed = engine.rootQueryString(root: result.root.root, keyword: "root")
        guard case let .root(_, _, again?) = try rows(typed).outcome else { return XCTFail(typed) }
        XCTAssertEqual(again.root.id, result.root.id)
    }

    func testSearchHistoryIsKeptUnderTheReactNativeKey() throws {
        let engine = try openEngine()
        XCTAssertTrue(MushafSearchHistoryItem.load(from: engine).isEmpty)
        let json = #"[{"type":"page","label":"Page 42","timestamp":2,"page":42}]"#
        try engine.setPreference(key: "mushaf-search-history", value: json, updatedAtMs: 2)
        let saved = MushafSearchHistoryItem.load(from: engine)
        XCTAssertEqual(saved.map(\.page), [42])
        let surah = MushafSearchHistoryItem(type: .surah, label: "An-Nur", surahId: 24, timestamp: 3)
        MushafSearchHistoryItem.save(MushafSearchHistoryItem.adding(surah, to: saved), to: engine, now: 3)
        XCTAssertEqual(MushafSearchHistoryItem.load(from: engine).map(\.type), [.surah, .page])
        MushafSearchHistoryItem.save([], to: engine, now: 4)
        XCTAssertTrue(MushafSearchHistoryItem.load(from: engine).isEmpty)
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

// MARK: - Vertical scroll

final class ReaderViewContinuousScrollTests: XCTestCase {
    private func geometry(
        _ width: CGFloat,
        _ height: CGFloat,
        top: CGFloat = 47,
        bottom: CGFloat = 34,
        sides: CGFloat = 0,
        isTablet: Bool = false
    ) -> ContinuousMushafGeometry {
        ContinuousMushafGeometry(
            viewport: CGSize(width: width, height: height),
            safeTop: top,
            safeBottom: bottom,
            safeLeft: sides,
            safeRight: sides,
            isTablet: isTablet,
            topGap: 75,
            bottomGap: 100
        )
    }

    /// `continuousRenderConstants.ts`: the paged line height, but at most a tenth of the content width.
    func testLineHeightFollowsTheContentWidth() {
        let phone = geometry(393, 852)
        XCTAssertEqual(phone.contentWidth, 377, accuracy: 0.001)
        XCTAssertEqual(phone.lineHeight, 37.7, accuracy: 0.001)
        XCTAssertEqual(phone.pageLeft, 0)
        XCTAssertEqual(phone.topInset, 122)
        XCTAssertEqual(phone.bottomInset, 134)

        // A short screen keeps the paged page's lines.
        XCTAssertEqual(geometry(375, 667).lineHeight, (667 - 165) / 15, accuracy: 0.001)

        let landscape = geometry(852, 393, sides: 59)
        XCTAssertEqual(landscape.pageLeft, 59)
        XCTAssertEqual(landscape.pageWidth, 734)
        XCTAssertEqual(landscape.lineHeight, 72.6, accuracy: 0.001)

        let tablet = geometry(834, 1194, top: 24, bottom: 20, isTablet: true)
        XCTAssertEqual(tablet.pageWidth, 720)
        XCTAssertEqual(tablet.pageLeft, 57)
        XCTAssertEqual(tablet.lineHeight, 67.2, accuracy: 0.001)

        let wideTablet = geometry(1194, 834, top: 24, bottom: 20, isTablet: true)
        XCTAssertEqual(wideTablet.pageWidth, 591)
        XCTAssertEqual(wideTablet.pageLeft, 301.5)
        XCTAssertEqual(wideTablet.lineHeight, 49.2, accuracy: 0.001)
    }

    /// A page is as tall as its lines; the 15 line canvas is moved and runs on below them.
    func testPageIsAsTallAsItsLines() {
        let phone = geometry(393, 852)
        XCTAssertEqual([1, 2, 3, 604].map { ContinuousMushafGeometry.lineCount(ofPage: $0) }, [8, 8, 15, 15])
        XCTAssertEqual(phone.height(ofPage: 2), 8 * phone.lineHeight, accuracy: 0.001)
        XCTAssertEqual(phone.height(ofPage: 3), 15 * phone.lineHeight, accuracy: 0.001)
        XCTAssertEqual(phone.canvasOffset(forPage: 1), -3.5 * phone.lineHeight, accuracy: 0.001)
        XCTAssertEqual(phone.canvasOffset(forPage: 3), 0)
        XCTAssertEqual(phone.bottomOverflow, 20)
        XCTAssertEqual(phone.canvasHeight, 15 * phone.lineHeight + 20, accuracy: 0.001)
    }

    func testCurrentPageIsTheFirstWhollyShownOrHalfTheScreen() {
        // Pages of 8, 8 and 15 lines of 40 points below 100 points of room.
        let pages: [(page: UInt16, top: CGFloat, bottom: CGFloat)] = [(3, 740, 1340), (1, 100, 420), (2, 420, 740)]
        func current(_ top: CGFloat, _ height: CGFloat) -> UInt16? {
            ContinuousMushafGeometry.currentPage(among: pages, viewportTop: top, viewportHeight: height)
        }
        XCTAssertEqual(current(400, 800), 2)
        XCTAssertEqual(current(760, 540), 3)
        XCTAssertEqual(current(0, 800), 1)
        XCTAssertNil(current(2000, 800))

        // Phone on its side: no page fits the screen.
        let tall: [(page: UInt16, top: CGFloat, bottom: CGFloat)] = [(2, 0, 1200), (3, 1200, 2400)]
        func landscape(_ top: CGFloat) -> UInt16? {
            ContinuousMushafGeometry.currentPage(among: tall, viewportTop: top, viewportHeight: 390)
        }
        XCTAssertEqual(landscape(1200 - 215), 2)
        XCTAssertEqual(landscape(1200 - 175), 3)
    }

    func testJumpShowsThePageFromItsFirstLine() {
        func offset(_ page: UInt16, _ top: CGFloat) -> CGFloat {
            ContinuousMushafGeometry.scrollOffset(toPage: page, pageTop: top, contentHeight: 5000, viewportHeight: 800)
        }
        XCTAssertEqual(offset(1, 122), 0)
        XCTAssertEqual(offset(5, 900), 900)
        XCTAssertEqual(offset(604, 4600), 4200)
    }

    func testVerticalScrollShowsOnePageWideInLandscapeToo() {
        func spread(_ mode: MushafReadingMode, landscape: Bool, vertical: Bool) -> Bool {
            MushafReaderView.showsSpread(readingMode: mode, isTabletLandscape: landscape, isVerticalScroll: vertical)
        }
        XCTAssertTrue(spread(.classicPage, landscape: true, vertical: false))
        XCTAssertFalse(spread(.classicPage, landscape: true, vertical: true))
        XCTAssertFalse(spread(.classicPage, landscape: false, vertical: false))
        XCTAssertTrue(spread(.dualSpread, landscape: false, vertical: true))
        XCTAssertFalse(spread(.verseByVerse, landscape: true, vertical: false))
    }
}

// MARK: - Result snippets

final class ReaderViewSearchSnippetTests: XCTestCase {
    private func hit(words: Int, matches: [(UInt16, UInt16)]) -> SearchHit {
        SearchHit(
            verseKey: VerseKey(surah: 2, ayah: 282),
            arabicSnippet: (1...words).map { "w\($0)" }.joined(separator: " "),
            translationSnippet: "",
            pageNumber: 48,
            score: 1,
            matches: matches.map { SearchMatchSpanModel(position: $0.0, length: $0.1) }
        )
    }

    private func markedWords(_ hit: SearchHit) -> [String] {
        let words = hit.arabicSnippet.split(separator: " ").map(String.init)
        return hit.matchedPositions.filter { Int($0) <= words.count }.map { words[Int($0) - 1] }
    }

    func testLongAyahIsCutAroundItsFirstMatch() {
        let late = hit(words: 30, matches: [(18, 1)]).cutToSnippet(ellipsis: "…")
        XCTAssertEqual(late.arabicSnippet, "… " + (11...30).map { "w\($0)" }.joined(separator: " "))
        XCTAssertEqual(markedWords(late), ["w18"])

        let early = hit(words: 30, matches: [(2, 1)]).cutToSnippet(ellipsis: "…")
        XCTAssertEqual(early.arabicSnippet, (1...20).map { "w\($0)" }.joined(separator: " ") + " …")
        XCTAssertEqual(markedWords(early), ["w2"])

        let middle = hit(words: 40, matches: [(15, 2)]).cutToSnippet(ellipsis: "…")
        XCTAssertEqual(middle.arabicSnippet, "… " + (10...29).map { "w\($0)" }.joined(separator: " ") + " …")
        XCTAssertEqual(markedWords(middle), ["w15", "w16"])
    }

    func testMatchesOutsideTheSnippetStayCounted() {
        let cut = hit(words: 30, matches: [(2, 1), (20, 3), (28, 2)]).cutToSnippet(ellipsis: "…")
        XCTAssertEqual(cut.matches.count, 3)
        XCTAssertEqual(markedWords(cut), ["w2", "w20"])
    }

    func testShortAyahIsShownWhole() {
        let whole = hit(words: 20, matches: [(19, 1)])
        XCTAssertEqual(whole.cutToSnippet(ellipsis: "…"), whole)
    }
}

// MARK: - Bookmark chips

final class ReaderViewBookmarkChipTests: XCTestCase {
    func testChipReadsTheVerseOfTheRewayahItWasSavedIn() throws {
        let bookmark = Bookmark(
            id: "b",
            verseKey: VerseKey(surah: 2, ayah: 255),
            pageNumber: nil,
            label: nil,
            createdAtMs: 0,
            anchor: "2:255:8",
            rewayahId: .warsh
        )
        let ref = QuickJumpBookmarkChips.savedRef(bookmark)
        XCTAssertEqual(ref.rewayahId, .warsh)
        XCTAssertEqual(ref.verseKey, "2:255:8")
        func unit(_ ayah: UInt16, _ anchor: String) throws -> SavedVerseUnit {
            let hafsAnchor = try XCTUnwrap(SavedVerseAnchor(key: anchor))
            return SavedVerseUnit(surah: 2, ayah: ayah, hafsKeys: ["2:255"], hafsAnchor: hafsAnchor, text: "")
        }
        let units = [try unit(253, "2:255:1"), try unit(254, "2:255:8")]
        guard case let .units(label, _, _) = SavedVerseRowDescription.describe(ref, units: { _ in units }) else {
            return XCTFail("no verse named")
        }
        XCTAssertEqual(label, "2:254")
    }

    func testChipOpensTheVerseHoldingItsAnchoredWord() {
        func unit(_ ayah: UInt16, index: UInt32, hafs: [String], anchor: String, words: ClosedRange<UInt32>)
            -> VerseUnitModel {
            VerseUnitModel(
                rewayah: .warsh,
                surah: 2,
                ayah: ayah,
                key: "2:\(ayah)",
                index: index,
                firstWordId: words.lowerBound,
                lastWordId: words.upperBound,
                hafsKeys: hafs,
                anchorKey: anchor
            )
        }
        let units = [
            unit(1, index: 0, hafs: ["2:1", "2:2"], anchor: "2:1", words: 1...8),
            unit(253, index: 252, hafs: ["2:255"], anchor: "2:255:1", words: 100...106),
            unit(254, index: 253, hafs: ["2:255"], anchor: "2:255:8", words: 107...150),
        ]
        func target(_ ayah: UInt16, _ anchor: String, _ rewayah: RewayahId = .warsh) -> MushafVerseTarget? {
            let bookmark = Bookmark(
                id: "b",
                verseKey: VerseKey(surah: 2, ayah: ayah),
                pageNumber: nil,
                label: nil,
                createdAtMs: 0,
                anchor: anchor,
                rewayahId: rewayah
            )
            return QuickJumpBookmarkChips.verseTarget(of: bookmark, units: units)
        }
        XCTAssertEqual(target(255, "2:255:8")?.displayKey, "2:254")
        XCTAssertEqual(target(255, "2:255:8")?.wordIds, 107...150)
        XCTAssertEqual(target(255, "2:255")?.displayKey, "2:253")
        // A verse that joins Hafs verses holds the second one too.
        XCTAssertEqual(target(2, "2:2")?.displayKey, "2:1")
        XCTAssertNil(target(255, "2:255", .hafs))
        XCTAssertNil(target(9, "2:9"))
    }
}

// MARK: - Following a recitation

final class ReaderViewRecitationFollowTests: XCTestCase {
    private func words(_ surah: UInt16, _ ayah: UInt16, _ statuses: [HifzWordStatus], from index: Int = 0)
        -> [HifzWordState] {
        statuses.enumerated().map { offset, status in
            HifzWordState(
                index: index + offset,
                surah: surah,
                ayah: ayah,
                wordInAyah: UInt16(offset),
                arabicText: "w",
                status: status
            )
        }
    }

    private func statuses(
        _ words: [HifzWordState],
        verse: VerseKey?,
        isLocked: Bool = true,
        isTakeActive: Bool = true,
        checksMistakes: Bool = true,
        summaryAyahs: [HifzAyahSummary] = [],
        hidesText: Bool = false,
        through: HifzRevealedThrough? = nil
    ) -> [String: HifzWordStatus] {
        RecitationFollow.wordStatuses(
            words: words,
            recitedVerse: verse,
            isLocked: isLocked,
            isTakeActive: isTakeActive,
            checksMistakes: checksMistakes,
            summaryAyahs: summaryAyahs,
            hidesText: hidesText,
            revealedThrough: through
        )
    }

    private func recited(
        _ words: [HifzWordState],
        through: HifzRevealedThrough? = nil,
        attempted: Int = 1,
        isLocked: Bool = true,
        isTakeActive: Bool = true
    ) -> VerseKey? {
        RecitationFollow.recitedVerse(
            words: words,
            revealedThrough: through,
            attempted: attempted,
            isLocked: isLocked,
            isTakeActive: isTakeActive
        )
    }

    // @ai-start
    func testAMarkOutlivesASecondWordAtTheSamePosition() {
        let shared = words(37, 130, [.mistake]) + words(37, 130, [.revealed], from: 1)
        let later = words(37, 131, [.revealed, .current], from: 2)
        XCTAssertEqual(statuses(shared + later, verse: nil)["37:130:1"], .mistake)
    }
    // @ai-end

    /// The aligner's `.current` is the word expected next, not the one just said.
    func testTheWordHeardLastIsTheOneBeforeTheExpectedWord() {
        func heard(_ statuses: [HifzWordStatus]) -> Int? {
            RecitationFollow.lastHeardWord(in: words(2, 5, statuses))?.index
        }
        XCTAssertEqual(heard([.revealed, .revealed, .current, .pending]), 1)
        XCTAssertNil(heard([.current, .pending]))
        XCTAssertEqual(heard([.revealed, .skipped, .revealed, .current]), 2)
        XCTAssertEqual(heard([.revealed, .mistake, .current]), 1)
        XCTAssertEqual(heard([.revealed, .revealed]), 1)
        // After going back, the words already recited further on are not where the reader is.
        XCTAssertEqual(heard([.revealed, .current, .revealed, .revealed, .current, .pending]), 3)
        XCTAssertEqual(heard([.revealed, .current, .pending, .revealed]), 0)
    }

    func testTheBoxAndTheBandStayOnTheVerseJustFinished() {
        let passage = words(2, 5, Array(repeating: .revealed, count: 8)) + words(2, 6, [.current, .pending], from: 8)
        let verse = recited(passage)
        XCTAssertEqual(verse, VerseKey(surah: 2, ayah: 5))
        // The band marks the verse, so only the box is left on its words; nothing marks 2:6.
        XCTAssertEqual(statuses(passage, verse: verse), ["2:5:8": .current])
    }

    func testEarlierVersesKeepTheirTintAndMistakesTheirState() {
        let passage = words(2, 5, [.revealed, .revealed]) + words(2, 6, [.mistake, .revealed, .revealed, .current], from: 2)
        let verse = recited(passage)
        XCTAssertEqual(verse, VerseKey(surah: 2, ayah: 6))
        XCTAssertEqual(
            statuses(passage, verse: verse),
            ["2:5:1": .revealed, "2:5:2": .revealed, "2:6:1": .mistake, "2:6:3": .current]
        )
        XCTAssertNil(statuses(passage, verse: verse, checksMistakes: false)["2:6:1"])
    }

    func testVersesOfAnEarlierPassageKeepTheirTint() {
        func summary(_ surah: UInt16, _ ayah: UInt16, correct: Int) -> HifzAyahSummary {
            HifzAyahSummary(surah: surah, ayah: ayah, words: 2, correct: correct, mistakes: 2 - correct, peeked: 0)
        }
        let passage = words(113, 1, [.revealed, .current])
        // 112:2 was skipped whole, so it was not recited; 113:1 is the verse being recited.
        let take = [summary(112, 1, correct: 2), summary(112, 2, correct: 0), summary(113, 1, correct: 1)]
        let verse = VerseKey(surah: 113, ayah: 1)
        XCTAssertEqual(
            statuses(passage, verse: verse, summaryAyahs: take),
            ["112:1:1": .revealed, "112:1:2": .revealed, "113:1:1": .current]
        )
        // While the next passage looks for its place, the earlier verses stay.
        XCTAssertEqual(
            statuses([], verse: nil, isLocked: false, summaryAyahs: [summary(112, 1, correct: 2)]),
            ["112:1:1": .revealed, "112:1:2": .revealed]
        )
        XCTAssertTrue(statuses(passage, verse: nil, isTakeActive: false, summaryAyahs: take).isEmpty)
    }

    // @ai-start
    func testARecitedVerseKeepsItsTintWhenTheReaderGoesBackBeforeIt() {
        // The passage starts again at 112:1, so 112:2 is waiting in it, recited earlier in the take.
        let passage = words(112, 1, [.revealed, .current]) + words(112, 2, [.pending], from: 2)
        let take = [HifzAyahSummary(surah: 112, ayah: 2, words: 2, correct: 2, mistakes: 0, peeked: 0)]
        XCTAssertEqual(
            statuses(passage, verse: VerseKey(surah: 112, ayah: 1), summaryAyahs: take),
            ["112:2:1": .revealed, "112:2:2": .revealed, "112:1:1": .current]
        )
    }

    func testTheEarlierTintShowsNoHiddenWord() {
        // Half of 112:2 was recited before the reader left it; a tinted word would be drawn.
        let take = [HifzAyahSummary(surah: 112, ayah: 2, words: 2, correct: 1, mistakes: 0, peeked: 0)]
        let through = HifzRevealedThrough(surah: 112, ayah: 2, position: 1)
        XCTAssertEqual(
            statuses([], verse: nil, summaryAyahs: take, hidesText: true, through: through),
            ["112:2:1": .revealed]
        )
        XCTAssertTrue(statuses([], verse: nil, summaryAyahs: take, hidesText: true).isEmpty)
    }
    // @ai-end

    func testNothingStaysOnThePageAfterTheTake() {
        let passage = words(2, 5, [.revealed, .current])
        XCTAssertTrue(statuses(passage, verse: nil, isTakeActive: false).isEmpty)
        XCTAssertTrue(statuses(passage, verse: nil, isLocked: false).isEmpty)
        XCTAssertNil(recited(passage, attempted: 12, isTakeActive: false))
    }

    func testNoVerseIsRecitedBeforeTheTakeFindsItsPlace() {
        let passage = words(2, 5, [.current, .pending])
        XCTAssertNil(recited(passage, attempted: 0))
        XCTAssertNil(recited(words(2, 5, [.revealed, .current]), isLocked: false))
        // The passage has just moved on: the verse revealed last is still the one recited.
        let through = HifzRevealedThrough(surah: 2, ayah: 4, position: 9)
        XCTAssertEqual(recited(passage, through: through, attempted: 0), VerseKey(surah: 2, ayah: 4))
    }

    func testTheRecitedVerseTakesThePlayersBand() {
        let selected = MushafVerseBand(verseKeys: [VerseKey(surah: 2, ayah: 1)])
        let bands = MushafVerseBands(
            selected: selected,
            playing: MushafVerseBand(verseKeys: [VerseKey(surah: 2, ayah: 2)])
        )
        XCTAssertEqual(bands.reciting(nil), bands)
        let reciting = bands.reciting(VerseKey(surah: 2, ayah: 5))
        XCTAssertEqual(reciting.playing.verseKeys, [VerseKey(surah: 2, ayah: 5)])
        XCTAssertEqual(reciting.selected, selected)
    }
}

// MARK: - Keys and vertical scroll of the reader

final class ReaderViewKeyAndScrollTests: XCTestCase {
    func testOptionSpaceActsOnTheMushafsOwnPlaybackOnly() {
        func action(active: Bool, loading: Bool = false, ended: Bool = false) -> MushafReaderView.PlaybackKeyAction {
            MushafReaderView.playbackKeyAction(isMushafActive: active, isLoading: loading, hasEnded: ended)
        }
        // A surah of the main player is not the Mushaf's: the options of the page open.
        XCTAssertEqual(action(active: false), .openOptions)
        XCTAssertEqual(action(active: true), .toggle)
        XCTAssertEqual(action(active: true, loading: true), .ignore)
        XCTAssertEqual(action(active: true, ended: true), .openOptions)
    }

    func testThemeBandsInTheVerticalScrollAreForMushaf1440Only() {
        XCTAssertTrue(MushafContinuousPageView.showsThemeZebra(showThemes: true, drawsQcf: true))
        XCTAssertFalse(MushafContinuousPageView.showsThemeZebra(showThemes: true, drawsQcf: false))
        XCTAssertFalse(MushafContinuousPageView.showsThemeZebra(showThemes: false, drawsQcf: true))
    }
}

// MARK: - A reader opened in place of another

final class ReaderViewOwnershipTests: XCTestCase {
    @MainActor
    func testTheReplacedReaderClearsNothing() {
        let old = UUID()
        let new = UUID()
        MushafReaderOwnership.take(old)
        MushafReaderOwnership.take(new)
        XCTAssertFalse(MushafReaderOwnership.release(old))
        XCTAssertTrue(MushafReaderOwnership.release(new))
        XCTAssertFalse(MushafReaderOwnership.release(new))
    }
}

// MARK: - Links and the quick jump on the bundled data

@MainActor
private final class ReaderViewSilentBackend: AudioExecutionBackend {
    func execute(effect: BayaanCoreModels.AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

extension ReaderViewLiveDataTests {
    @MainActor
    private func makeStore() throws -> MushafReaderStore {
        let engine = try openEngine()
        let player = BayaanAudioPlayer(engine: engine, backend: ReaderViewSilentBackend())
        return MushafReaderStore(engine: engine, player: player, initialPage: 50, deferInitialLoad: true)
    }

    /// `word` in a link only says which part of a divided verse is meant.
    @MainActor
    func testALinkFlashesItsVerseAndOpensNoSheet() throws {
        let fatiha7 = VerseKey(surah: 1, ayah: 7)
        func opened(_ target: MushafDeepLinkTarget) throws -> MushafReaderStore {
            let store = try makeStore()
            store.openLink(target)
            XCTAssertNil(store.selectedHit)
            XCTAssertEqual(store.searchHighlightedVerse, fatiha7)
            XCTAssertNil(store.searchHighlightedWordPosition)
            XCTAssertEqual(store.currentPage, 1)
            return store
        }
        _ = try opened(MushafDeepLinkTarget(page: 1, verseKey: fatiha7, focusWord: 5))

        let later = try opened(MushafDeepLinkTarget(page: 1, verseKey: fatiha7, focusWord: 5, rewayahHint: .warsh))
        XCTAssertEqual(later.rewayah, .warsh)
        let anchored = try opened(MushafDeepLinkTarget(anchor: "1:7:5", rewayahHint: .warsh))
        let first = try opened(MushafDeepLinkTarget(page: 1, verseKey: fatiha7, rewayahHint: .warsh))
        // Warsh 1:7 and Warsh 1:6 share the Hafs verse and differ in their words.
        XCTAssertNotNil(later.searchHighlightedWordIds)
        XCTAssertEqual(anchored.searchHighlightedWordIds, later.searchHighlightedWordIds)
        XCTAssertNotEqual(first.searchHighlightedWordIds, later.searchHighlightedWordIds)
        XCTAssertEqual(later.searchHighlightedUnitKey, "1:7")
        XCTAssertEqual(first.searchHighlightedUnitKey, "1:6")

        // A plain Hafs verse opened on a Warsh mushaf names no part of it: both Warsh verses stay lit.
        first.openLink(MushafDeepLinkTarget(page: 1, verseKey: fatiha7))
        XCTAssertEqual(first.searchHighlightedVerse, fatiha7)
        XCTAssertNil(first.searchHighlightedWordIds)
        XCTAssertNil(first.searchHighlightedUnitKey)
    }

    @MainActor
    func testASearchLinkFlashesItsMatchedWords() throws {
        let kursi = VerseKey(surah: 2, ayah: 255)
        let store = try makeStore()
        store.openLink(MushafDeepLinkTarget(verseKey: kursi, flashWords: [3, 4]))
        XCTAssertNil(store.selectedHit)
        XCTAssertEqual(store.searchHighlightedVerse, kursi)
        XCTAssertEqual(store.searchHighlightedWords, [3, 4])
        XCTAssertNil(store.searchHighlightedWordPosition)

        // Word 8 is in the second Warsh verse of Ayat al-Kursi.
        let warsh = try makeStore()
        warsh.openLink(MushafDeepLinkTarget(verseKey: kursi, rewayahHint: .warsh, flashWords: [8]))
        XCTAssertEqual(warsh.searchHighlightedVerse, kursi)
        XCTAssertEqual(warsh.searchHighlightedWords, [8])
        let units = try warsh.engine.rewayahVerseUnitsForSurah(rewayah: .warsh, surah: 2)
        let second = try XCTUnwrap(units.first { $0.ayah == 254 })
        XCTAssertEqual(warsh.searchHighlightedWordIds, second.firstWordId...second.lastWordId)

        // Warsh 2:1 starts at Hafs 2:1, so the words of Hafs 2:2 stay with their own verse.
        let joined = VerseKey(surah: 2, ayah: 2)
        warsh.flashVerse(joined, word: 1, flashWords: [1], units: units)
        XCTAssertEqual(warsh.searchHighlightedVerse, joined)
        XCTAssertEqual(warsh.searchHighlightedWords, [1])
        XCTAssertNil(warsh.searchHighlightedWordIds)
    }

    @MainActor
    func testALinkToAPageKeepsThePlaceBeingRead() throws {
        let store = try makeStore()
        store.onPageSettled(10)
        store.openLink(MushafDeepLinkTarget(page: 100))
        XCTAssertEqual(store.currentPage, 100)
        XCTAssertEqual(store.recentReads.map(\.page), [100, 10])
    }

    @MainActor
    func testASurahOpenedByNameNamesTheHeaderOfASharedPage() throws {
        let store = try makeStore()
        store.onPageSettled(604)
        XCTAssertEqual(store.headerSurahId, 114)
        store.openLink(MushafDeepLinkTarget(page: 604, surahId: 113))
        XCTAssertEqual(store.headerSurahId, 113)
        XCTAssertNil(store.searchHighlightedVerse)
    }

    func testQuickJumpSurahListHasJuzHeadingsExceptInRevelationOrder() throws {
        let engine = try openEngine()
        func sections(_ option: SurahBrowseSortOption) -> [QuickJumpSurahSection] {
            let mode = option.sortModeKind
            return QuickJumpSurahSection.sections(of: engine.buildSurahListItems(
                mode: mode,
                surahIdsOverride: nil,
                isListView: true,
                numColumns: 1,
                juzHeaders: mode.showsJuzHeaders
            ).items)
        }
        let ascending = sections(.asc)
        XCTAssertEqual(ascending.first, QuickJumpSurahSection(juz: 1, surahIds: [1, 2]))
        XCTAssertEqual(ascending.flatMap(\.surahIds), Array(1...114))
        let descending = sections(.desc)
        XCTAssertEqual(descending.first?.juz, 30)
        XCTAssertEqual(descending.first?.surahIds.first, 114)
        let revelation = sections(.revelation)
        XCTAssertEqual(revelation.count, 1)
        XCTAssertNil(revelation.first?.juz)
        XCTAssertEqual(revelation.first?.surahIds.first, 96)

        XCTAssertNil(SurahBrowsePreferences.sortOption(engine: engine))
        SurahBrowsePreferences.save(.revelation, engine: engine)
        XCTAssertEqual(try engine.getPreference(key: "browseSortOption"), "revelation")
        XCTAssertEqual(SurahBrowsePreferences.sortOption(engine: engine), .revelation)
    }
}
