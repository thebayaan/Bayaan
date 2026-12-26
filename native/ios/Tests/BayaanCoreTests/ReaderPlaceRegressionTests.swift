// @ai-generated
import BayaanCoreModels
import BayaanFFI
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

/// The place the reader is at: jumps, recent reads, searches and page digits.
final class ReaderPlaceRegressionTests: ReaderStoreTestCase {
    // MARK: - C083: the surah asked for names its page

    @MainActor
    func testTheAskedSurahNamesItsPage() throws {
        let reader = try makeReader()
        let store = reader.store
        store.jumpToSurah(112)
        XCTAssertEqual(store.currentPage, 604)
        XCTAssertEqual(store.headerSurahId, 112)
        store.onPageSettled(603)
        XCTAssertEqual(store.headerSurahId, 111)
        store.onPageSettled(604)
        XCTAssertEqual(store.headerSurahId, 114)
        store.jumpToSurah(86)
        XCTAssertEqual(store.currentPage, 591)
        XCTAssertEqual(store.headerSurahId, 86)

        // The surah lists, search and links open a surah at its first verse.
        store.jumpToVerse(Key(surah: 112, ayah: 1))
        XCTAssertEqual(store.headerSurahId, 112)
        XCTAssertEqual(try reader.engine.getPreference(key: "lastReadSurahId"), "112")
        XCTAssertEqual(try reader.engine.getPreference(key: "lastReadSurahPage"), "604")

        func reopen() -> MushafReaderStore {
            MushafReaderStore(engine: reader.engine, player: reader.player, initialPage: 604, deferInitialLoad: true)
        }
        XCTAssertEqual(reopen().headerSurahId, 112)
        let linked = reopen()
        linked.highlightSearchResult(verseKey: Key(surah: 114, ayah: 3))
        XCTAssertEqual(linked.headerSurahId, 114, "A verse asked for is not the place that was left")
        linked.highlightSearchResult(verseKey: Key(surah: 112, ayah: 3))
        XCTAssertEqual(linked.headerSurahId, 112, "A saved or found verse names its surah, not the page's last one")
    }

    // MARK: - Jumps the lists follow

    @MainActor
    func testJumpsAreCounted() throws {
        let store = try makeReader().store
        store.jumpToSurah(114)
        XCTAssertEqual(store.listSurahJump?.surah, 114)
        XCTAssertEqual(store.listSurahJump?.page, 604)
        let first = try XCTUnwrap(store.listSurahJump?.nonce)
        let jumps = store.jumpNonce
        store.jumpToSurah(114)
        XCTAssertEqual(store.listSurahJump?.nonce, first + 1)
        XCTAssertEqual(store.jumpNonce, jumps + 1, "A jump to the page shown scrolls to its top again")
        store.onPageSettled(603)
        XCTAssertNil(store.listSurahJump)
        XCTAssertEqual(store.jumpNonce, jumps + 1, "A scroll is no jump")
    }

    // MARK: - C084: Recent reads

    @MainActor
    func testTurnsMoveThePlaceAndJumpsKeepTheOldOne() throws {
        let reader = try makeReader()
        let store = reader.store
        var pages: [UInt16] { store.recentReads.map(\.page) }
        store.onPageSettled(1)
        store.onPageSettled(30)
        XCTAssertEqual(pages, [30])
        store.jumpToSurah(36)
        XCTAssertEqual(pages, [440, 30])
        store.onPageSettled(441)
        XCTAssertEqual(pages, [441, 30])
        XCTAssertEqual(store.recentReads.map(\.surahId), [36, 2])
        store.resumeRecentRead(at: 1)
        XCTAssertEqual(store.currentPage, 30)
        XCTAssertEqual(pages, [30, 441])
        store.jumpToPage(441)
        XCTAssertEqual(pages, [441, 30])
        for page: UInt16 in 100...110 {
            store.jumpToPage(page)
        }
        XCTAssertEqual(pages.count, 10)
        XCTAssertEqual(pages.first, 110)
        XCTAssertEqual(store.recentReads, try reader.engine.listRecentReads(), "Rust keeps the one list")

        // Opening the reader elsewhere is a jump too.
        let reopened = MushafReaderStore(
            engine: reader.engine,
            player: reader.player,
            initialPage: 440,
            deferInitialLoad: true
        )
        XCTAssertEqual(reopened.recentReads, store.recentReads)
        reopened.onPageSettled(440)
        XCTAssertEqual(Array(reopened.recentReads.map(\.page).prefix(2)), [440, 110])
        reopened.clearRecentReads()
        XCTAssertEqual(reopened.recentReads, [])
    }

    @MainActor
    func testTheRecentReadsOfTheOldAppAreKept() throws {
        let reader = try makeReader()
        let imported = #"[{"surahId":18,"page":293,"timestamp":3},{"page":42,"timestamp":2},"junk"]"#
        try reader.engine.setPreference(key: "mushaf.recentPages", value: imported, updatedAtMs: 1)
        let store = MushafReaderStore(engine: reader.engine, player: reader.player, deferInitialLoad: true)
        XCTAssertEqual(store.recentReads.map(\.page), [293, 42])
        XCTAssertEqual(store.recentReads.map(\.surahId), [18, nil])
    }

    // MARK: - C091: a search hit flashes its matched words

    @MainActor
    func testASearchHitKeepsEveryMatchedWordForThreeSeconds() async throws {
        let store = try makeReader().store
        let verse = Key(surah: 2, ayah: 282)
        store.highlightSearchResult(verseKey: verse, flashWords: [3, 7])
        XCTAssertEqual(store.searchHighlightedVerse, verse)
        XCTAssertEqual(store.searchHighlightedWords, [3, 7])
        XCTAssertNil(store.searchHighlightedWordPosition)
        XCTAssertNil(store.selectedHit)

        store.highlightSearchResult(verseKey: verse, wordPosition: 5)
        XCTAssertEqual(store.searchHighlightedWords, [5])
        try await waitUntil { store.searchHighlightedVerse == nil }
        XCTAssertNil(store.searchHighlightedVerse)
        XCTAssertNil(store.searchHighlightedWordPosition)
        XCTAssertEqual(store.searchHighlightedWords, [])
    }

    // MARK: - C092: hizb and quarter pages

    @MainActor
    func testHizbAndQuarterJumpsOpenThePageTheyStartOn() throws {
        let quarters = MushafMetadata.madaniRubStartPages
        XCTAssertEqual(quarters.count, 240)
        XCTAssertEqual(quarters, quarters.sorted())
        XCTAssertEqual(stride(from: 0, to: 240, by: 8).map { quarters[$0] }, MushafMetadata.madaniJuzStartPages)

        // The eleven hizbs the old table had a page off.
        let hizbs: [UInt8] = [2, 6, 16, 24, 38, 42, 44, 46, 50, 52, 54]
        XCTAssertEqual(
            hizbs.map { MushafMetadata.startPageForHizb($0) },
            [11, 51, 151, 231, 371, 413, 431, 451, 491, 513, 531]
        )
        XCTAssertEqual([2, 3, 239, 240].map { MushafMetadata.startPageForRub($0) }, [5, 7, 596, 600])

        let labels: [UInt16: String] = [
            1: "Hizb 1", 4: "Hizb 1", 5: "¼ Hizb 1", 11: "Hizb 2", 151: "Hizb 16",
            412: "¾ Hizb 41", 413: "Hizb 42", 601: "¾ Hizb 60",
        ]
        for (page, label) in labels {
            XCTAssertEqual(MushafMetadata.rubMarkerLabel(page), label, "page \(page)")
        }

        let store = try makeReader().store
        store.jumpToHizb(16)
        XCTAssertEqual(store.currentPage, 151)
    }

    // MARK: - C093: surah names in the reader search

    /// A juz known by the name of its first surah: the juz first, then that surah.
    @MainActor
    func testTheNicknameOfAJuzAlsoFindsItsSurah() throws {
        let engine = try makeReader().engine
        for (query, juz, surah): (String, UInt8, UInt16) in [
            ("tabarak", 29, 67), ("تبارك", 29, 67), ("amma", 30, 78), ("عم", 30, 78),
        ] {
            let results = QuickJumpParser.parse(rawQuery: query, engine: engine)
            guard results.count > 1, case let .juz(firstJuz, _, _, _) = results[0],
                  case let .surah(next, _, _, _) = results[1]
            else {
                XCTFail("\(query): \(results)")
                continue
            }
            XCTAssertEqual(firstJuz, juz, query)
            XCTAssertEqual(next.id, surah, query)
        }
        for query in ["juz 30", "جزء ٣٠"] {
            XCTAssertEqual(QuickJumpParser.parse(rawQuery: query, engine: engine).count, 1, query)
        }
    }

    @MainActor
    func testTheReaderSearchFindsSurahsAsTheRankedSearchDoes() throws {
        let engine = try makeReader().engine
        func surahIds(_ query: String) -> [UInt16] {
            QuickJumpParser.parse(rawQuery: query, engine: engine).compactMap { result -> UInt16? in
                guard case let .surah(surah, _, _, _) = result else { return nil }
                return surah.id
            }
        }
        let expected: [String: UInt16] = [
            "bakarah": 2, "al baqar": 2, "yusif": 12, "ibrahem": 14, "الانعا": 6, "الاسر": 17, "iqra": 96,
        ]
        for (query, surah) in expected {
            XCTAssertEqual(surahIds(query).first, surah, query)
        }
        XCTAssertEqual(Array(surahIds("nas").prefix(2)), [114, 110])
        XCTAssertEqual(surahIds("surah 18"), [18])
        XCTAssertEqual(surahIds("xyzxyz"), [])
    }

    // MARK: - Digits and the divine-name colour

    func testPageDigitsFollowTheLanguagesNumberingSystem() {
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .bn), "২৫৫")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .hi), "२५५")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .fa), "۲۵۵")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .ar), "٢٥٥")
        XCTAssertEqual(MushafMetadata.localizedDigits(255, language: .ur), "255")
    }

    @MainActor
    func testTheDivineNameColourOutlivesTheHighlight() throws {
        let reader = try makeReader()
        reader.store.setAllahNameHighlight(enabled: true, palette: .emerald)
        reader.store.setAllahNameHighlight(enabled: false)
        let second = reopen(reader)
        XCTAssertFalse(second.allahNameHighlightEnabled)
        XCTAssertEqual(second.allahNamePalette, .emerald)
    }
}
