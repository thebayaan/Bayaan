// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import XCTest

final class VerseListRegressionTests: XCTestCase {
    // MARK: - Sideways pages

    func testSwipingToTheRightTurnsForward() {
        XCTAssertEqual(ReadingListPaging.pagerIndex(ofPage: 1, totalPages: 604), 603)
        XCTAssertEqual(ReadingListPaging.pagerIndex(ofPage: 604, totalPages: 604), 0)
        // A swipe to the right uncovers the item on the left.
        let index = ReadingListPaging.pagerIndex(ofPage: 5, totalPages: 604)
        XCTAssertEqual(ReadingListPaging.page(atPagerIndex: index - 1, totalPages: 604), 6)
        XCTAssertEqual(ReadingListPaging.page(atPagerIndex: index + 1, totalPages: 604), 4)
        // Pulling past either end stays on the first or last page.
        XCTAssertEqual(ReadingListPaging.page(atPagerIndex: 604, totalPages: 604), 1)
        XCTAssertEqual(ReadingListPaging.page(atPagerIndex: -1, totalPages: 604), 604)
    }

    func testPagesNearestTheReaderLoadFirst() {
        XCTAssertEqual(ReadingListPaging.wantedPages(around: 42, radius: 2, totalPages: 604), [42, 43, 41, 44, 40])
        XCTAssertEqual(ReadingListPaging.wantedPages(around: 1, radius: 1, totalPages: 604), [1, 2])
        XCTAssertEqual(ReadingListPaging.wantedPages(around: 604, radius: 1, totalPages: 604), [604, 603])
        XCTAssertEqual(ReadingListPaging.wantedPages(around: 610, radius: 0, totalPages: 604), [604])
        XCTAssertEqual(ReadingListPaging.wantedPages(around: 1, radius: 1, totalPages: 0), [])
    }

    // MARK: - Continuous list

    func testContinuousListNeverSkipsAPage() {
        XCTAssertEqual(ReadingListPaging.contiguousPages(around: 42, loaded: [40, 41, 42, 43, 45]), 40...43)
        XCTAssertEqual(ReadingListPaging.contiguousPages(around: 1, loaded: [1, 2]), 1...2)
        XCTAssertNil(ReadingListPaging.contiguousPages(around: 44, loaded: [40, 41, 42, 43, 45]))
    }

    func testScrollingReportsThePageOfTheTopRow() {
        let row = ReadingListPaging.rowID(page: 43, rowKey: "2:257")
        XCTAssertEqual(ReadingListPaging.page(ofRowID: row), 43)
        XCTAssertNotEqual(row, ReadingListPaging.rowID(page: 44, rowKey: "2:257"))

        XCTAssertEqual(ReadingListPaging.pageToReport(topRowID: row, currentPage: 42, isPositioning: false), 43)
        XCTAssertNil(ReadingListPaging.pageToReport(topRowID: row, currentPage: 43, isPositioning: false))
        XCTAssertNil(ReadingListPaging.pageToReport(topRowID: row, currentPage: 42, isPositioning: true))
        XCTAssertNil(ReadingListPaging.pageToReport(topRowID: nil, currentPage: 42, isPositioning: false))
    }

    /// Warsh numbers Hafs 2:3 as 2:2: a jump to a Hafs verse must not take a row's own number for a Hafs one.
    func testJumpToAHafsVerseFindsItsRowInAnotherRiwayah() {
        let rows = [
            Self.warshRow("2:1", hafs: [VerseKey(surah: 2, ayah: 1), VerseKey(surah: 2, ayah: 2)]),
            Self.warshRow("2:2", hafs: [VerseKey(surah: 2, ayah: 3)]),
            Self.warshRow("2:3", hafs: [VerseKey(surah: 2, ayah: 4)]),
        ]
        XCTAssertEqual(VerseByVerseView.targetRowId(for: VerseKey(surah: 2, ayah: 1), in: rows), "2:1")
        XCTAssertEqual(VerseByVerseView.targetRowId(for: VerseKey(surah: 2, ayah: 2), in: rows), "2:1")
        XCTAssertEqual(VerseByVerseView.targetRowId(for: VerseKey(surah: 2, ayah: 3), in: rows), "2:2")
        XCTAssertNil(VerseByVerseView.targetRowId(for: VerseKey(surah: 2, ayah: 5), in: rows))
    }

    // MARK: - Go to surah

    /// Al-Ikhlas, Al-Falaq and An-Nas share the last page.
    func testGoToSurahStartsAtItsHeading() {
        let verses = [UInt16(112), 113, 114].flatMap { surah in
            [UInt16(1), 2].map { VerseKey(surah: surah, ayah: $0) }
        }
        let rows = verses.map { Self.row($0, isSurahStart: $0.ayah == 1) }
        func start(
            search: VerseKey? = nil,
            jump: ReadingListSurahJump?,
            followed: VerseKey? = nil
        ) -> String? {
            ReadingListTargets.startRowKey(
                page: 604, rows: rows, searchVerse: search, surahJump: jump, followedVerse: followed
            )
        }
        let nas = ReadingListSurahJump(surah: 114, page: 604, nonce: 1)
        XCTAssertEqual(start(jump: nas), "114:1")
        // The verse being played does not hold the reader back; a search result opened later wins.
        XCTAssertEqual(start(jump: nas, followed: VerseKey(surah: 112, ayah: 2)), "114:1")
        XCTAssertEqual(start(search: VerseKey(surah: 113, ayah: 2), jump: nas), "113:2")
        // A jump to another page says nothing about this one.
        XCTAssertEqual(start(jump: ReadingListSurahJump(surah: 114, page: 603, nonce: 1)), "112:1")
        XCTAssertEqual(start(jump: nil, followed: VerseKey(surah: 113, ayah: 1)), "113:1")
        XCTAssertEqual(start(jump: nil), "112:1")
        // The same surah can be asked for twice.
        XCTAssertNotEqual(nas, ReadingListSurahJump(surah: 114, page: 604, nonce: 2))
    }

    func testAlFatihaStartsAtItsUnnumberedBasmala() {
        let basmala = VerseByVerseRowItem(
            rowKey: "1:0",
            verseKey: VerseKey(surah: 1, ayah: 1),
            arabicText: "",
            translations: [],
            wbwWords: [],
            isSurahStart: true,
            showBismillah: false,
            isUnnumberedBasmala: true
        )
        let rows = [basmala, Self.warshRow("1:1", hafs: [VerseKey(surah: 1, ayah: 2)])]
        XCTAssertEqual(ReadingListTargets.surahStartRowKey(1, in: rows), "1:0")
        XCTAssertNil(ReadingListTargets.surahStartRowKey(2, in: rows))
    }

    // MARK: - Reciting to the app

    func testRecitedVerseTakesThePlayersPlace() {
        let rows = [UInt16(4), 5].map { Self.row(VerseKey(surah: 3, ayah: $0)) }
        let reader = ReadingListRecitation(verse: VerseKey(surah: 3, ayah: 5), isReader: true)
        let band = reader.band(rows: rows, rewayah: .hafs, mapping: nil, sessionVerseKeys: [])
        XCTAssertEqual(rows.map { ReadingListTargets.isLit($0, in: band) }, [false, true])
        XCTAssertEqual(ReadingListTargets.followedRowIndex(in: rows, band: band, verse: reader.verse), 1)
        // The same verse from the player is another recitation: the list follows the change.
        XCTAssertNotEqual(reader, ReadingListRecitation(verse: VerseKey(surah: 3, ayah: 5)))

        let silent = ReadingListRecitation(verse: nil).band(rows: rows, rewayah: .hafs, mapping: nil, sessionVerseKeys: [])
        XCTAssertFalse(rows.contains { ReadingListTargets.isLit($0, in: silent) })
    }

    // MARK: - Rows of another riwayah

    /// Warsh 1:6 and 1:7 are the two parts of Hafs 1:7; a reciter who counts as Warsh recites one of them.
    func testDividedVerseIsLitAndFollowedByItsOwnRow() {
        let fatiha7 = VerseKey(surah: 1, ayah: 7)
        let rows = [Self.warshRow("1:6", hafs: [fatiha7]), Self.warshRow("1:7", hafs: [fatiha7])]

        func lit(_ recitation: ReadingListRecitation, mapping: SurahTimingMappingModel?) -> [Bool] {
            let band = recitation.band(rows: rows, rewayah: .warsh, mapping: mapping, sessionVerseKeys: [])
            return rows.map { ReadingListTargets.isLit($0, in: band) }
        }
        let second = Self.entry(surah: 1, unit: "1:7", hafs: [7])
        let recitation = ReadingListRecitation(verse: fatiha7, entry: second)
        let mapping = Self.mapping(surah: 1, slug: "warsh", entries: [second])
        XCTAssertEqual(lit(recitation, mapping: mapping), [false, true])
        let band = recitation.band(rows: rows, rewayah: .warsh, mapping: mapping, sessionVerseKeys: [])
        XCTAssertEqual(ReadingListTargets.followedRowIndex(in: rows, band: band, verse: fatiha7), 1)

        // The player moves from one part to the next inside the same Hafs verse.
        let first = Self.entry(surah: 1, unit: "1:6", hafs: [7])
        XCTAssertNotEqual(recitation, ReadingListRecitation(verse: fatiha7, entry: first))

        // A reciter who counts as Hafs recites both parts.
        XCTAssertEqual(lit(recitation, mapping: Self.mapping(surah: 1, slug: "hafs", entries: [second])), [true, true])
    }

    /// Warsh 2:1 is Hafs 2:1 and 2:2.
    func testMergedVerseIsFoundByEveryHafsVerseItHolds() {
        let first = VerseKey(surah: 2, ayah: 1)
        let second = VerseKey(surah: 2, ayah: 2)
        let merged = Self.warshRow("2:1", hafs: [first, second])
        let next = Self.warshRow("2:2", hafs: [VerseKey(surah: 2, ayah: 3)])

        let band = ReadingListRecitation(verse: second)
            .band(rows: [merged, next], rewayah: .warsh, mapping: nil, sessionVerseKeys: [])
        XCTAssertTrue(ReadingListTargets.isLit(merged, in: band))
        XCTAssertFalse(ReadingListTargets.isLit(next, in: band))

        // Search result, bookmark, note and highlight.
        XCTAssertTrue(merged.holds(second))
        XCTAssertTrue(merged.holds(anyOf: [second]))
        XCTAssertFalse(next.holds(second))
        XCTAssertFalse(next.holds(nil))

        let shown = ReadingListTargets.shownVerses([merged, next], rewayah: .warsh)
        let selected = shown.selected(unitKeys: ["2:1"], hafsKeys: [first, second])
        XCTAssertTrue(ReadingListTargets.isLit(merged, in: selected))
        XCTAssertFalse(ReadingListTargets.isLit(next, in: selected))
    }

    /// A Warsh reciter's verse 2:1 lights both of the Hafs verses it holds.
    func testHafsRowsAreLitByEveryVerseOfTheRecitersVerse() {
        let rows = [UInt16(1), 2, 3].map { Self.row(VerseKey(surah: 2, ayah: $0)) }
        let entry = Self.entry(surah: 2, unit: "2:1", hafs: [1, 2])
        let band = ReadingListRecitation(verse: VerseKey(surah: 2, ayah: 1), entry: entry)
            .band(rows: rows, rewayah: .hafs, mapping: Self.mapping(surah: 2, slug: "warsh", entries: [entry]), sessionVerseKeys: [])
        XCTAssertEqual(rows.map { ReadingListTargets.isLit($0, in: band) }, [true, true, false])
    }

    // MARK: - Word by word

    func testDividedVerseShowsOnlyItsOwnWords() {
        let verse = VerseKey(surah: 1, ayah: 7)
        let words = (UInt16(1)...9).map { Self.word(verse, $0) }
        func slot(_ position: UInt16, isAyahEnd: Bool = false) -> ReadingWordProjectionModel {
            ReadingWordProjectionModel(
                wordId: UInt32(position), verseKey: verse, dkPosition: position, qulPosition: position,
                text: "w", isAyahEnd: isAyahEnd
            )
        }
        func cut(_ slots: [ReadingWordProjectionModel]) -> [UInt16] {
            ReadingListRowBuilder.words(words, ofSlots: slots).map(\.position)
        }
        XCTAssertEqual(cut([slot(1), slot(2), slot(3), slot(4), slot(5, isAyahEnd: true)]), [1, 2, 3, 4])
        // A word between the row's first and last is its own, even without a slot of its own.
        XCTAssertEqual(cut([slot(5), slot(9)]), [5, 6, 7, 8, 9])
        // Nothing to cut by.
        XCTAssertEqual(cut([]).count, 9)
    }

    func testEachHafsVerseOfARowHasItsOwnGridAndName() {
        let first = VerseKey(surah: 2, ayah: 1)
        let second = VerseKey(surah: 2, ayah: 2)
        let merged = Self.warshRow("2:1", hafs: [first, second])
        let grids = ReadingListWordGrid.grids(of: [Self.word(first, 1), Self.word(second, 1), Self.word(second, 2)])
        XCTAssertEqual(grids.map(\.verseKey), [first, second])
        XCTAssertEqual(grids.map { $0.words.count }, [1, 2])

        XCTAssertTrue(ReadingListTargets.noticeNamesHafsVerse(first, row: merged, wordsAreCut: false))
        let same = Self.warshRow("2:3", hafs: [VerseKey(surah: 2, ayah: 3)])
        XCTAssertFalse(ReadingListTargets.noticeNamesHafsVerse(VerseKey(surah: 2, ayah: 3), row: same, wordsAreCut: false))
        // Part of a Hafs verse, or the same verse under another number.
        XCTAssertTrue(ReadingListTargets.noticeNamesHafsVerse(VerseKey(surah: 2, ayah: 3), row: same, wordsAreCut: true))
        let renumbered = Self.warshRow("2:2", hafs: [VerseKey(surah: 2, ayah: 3)])
        XCTAssertTrue(
            ReadingListTargets.noticeNamesHafsVerse(VerseKey(surah: 2, ayah: 3), row: renumbered, wordsAreCut: false)
        )
    }

    func testWordGridStandsForTheVerseLineOnlyWhenItHasWords() {
        let verse = VerseKey(surah: 1, ayah: 2)
        let withWords = VerseByVerseRowItem(
            verseKey: verse, arabicText: "", translations: [], wbwWords: [Self.word(verse, 1)],
            isSurahStart: false, showBismillah: false
        )
        XCTAssertTrue(ReadingListTargets.showsWordGrid(inlineWords: true, row: withWords))
        XCTAssertFalse(ReadingListTargets.showsWordGrid(inlineWords: false, row: withWords))
        XCTAssertFalse(ReadingListTargets.showsWordGrid(inlineWords: true, row: Self.row(verse)))
    }

    // MARK: - Row contents

    /// The verse line and the word grid spell a word differently, so the colours of one do not fit the other.
    func testWordColoursAreReadForTheDrawnWord() {
        let verse = VerseKey(surah: 2, ayah: 181)
        let words = [(UInt16(3), "ab cd"), (UInt16(4), "e")].map { position, text in
            WbwWord(
                id: UInt32(position), verseKey: verse, position: position,
                textUthmani: text, translation: "", transliteration: ""
            )
        }
        func spans(_ key: ReadingListContentKey) -> [UInt16: [LineTajweedSpanModel]] {
            ReadingListRowBuilder.tajweedSpans(of: words, key: key) { verseKey, position, text, isDark in
                XCTAssertEqual(verseKey, verse)
                XCTAssertTrue(isDark)
                guard position == 3 else { return [] }
                return [
                    LineTajweedSpanModel(
                        ruleKey: "ghunnah", colorHex: "#00FF00", colorArgb: 0xFF00_FF00,
                        startChar: 0, endChar: UInt32(text.unicodeScalars.count)
                    ),
                ]
            }
        }
        let coloured = spans(Self.key(isDark: true, tajweedEnabled: true))
        XCTAssertEqual(Array(coloured.keys), [3])
        XCTAssertEqual(coloured[3]?.first?.endChar, 5)
        XCTAssertTrue(spans(Self.key(isDark: true)).isEmpty)
        XCTAssertTrue(spans(Self.key(rewayah: .warsh, isDark: true, tajweedEnabled: true)).isEmpty)
    }

    func testMissingTranslationFallsBackToSaheeh() {
        func editions(chosen: [String], onDevice: Set<String>) -> [String] {
            ReadingListRowBuilder.translations(
                of: [VerseKey(surah: 1, ayah: 1)],
                key: Self.key(translationIds: chosen)
            ) { verse, ids in
                ids.filter(onDevice.contains).map {
                    VerseTranslationModel(
                        editionId: $0, editionName: $0, language: "en", direction: .ltr, verseKey: verse, text: "Text"
                    )
                }
            }.map(\.editionId)
        }
        XCTAssertEqual(editions(chosen: ["en.arberry"], onDevice: ["saheeh"]), ["saheeh"])
        XCTAssertEqual(editions(chosen: ["en.arberry"], onDevice: ["saheeh", "en.arberry"]), ["en.arberry"])
        XCTAssertEqual(editions(chosen: ["en.arberry", "x"], onDevice: ["saheeh", "x"]), ["x"])
        XCTAssertEqual(editions(chosen: ["en.arberry"], onDevice: []), [])
    }

    private static func word(_ verse: VerseKey, _ position: UInt16) -> WbwWord {
        WbwWord(
            id: UInt32(position), verseKey: verse, position: position,
            textUthmani: "w", translation: "", transliteration: ""
        )
    }

    private static func entry(surah: UInt16, unit: String, hafs: [UInt16]) -> MappedAyahTimingModel {
        MappedAyahTimingModel(
            surah: surah, entryAyah: 1, timestampFromMs: 0, timestampToMs: 1, durationMs: 1,
            reciterVerseKey: unit, primaryHafsAyah: hafs[0], primaryHafsKey: "\(surah):\(hafs[0])",
            hafsKeys: hafs.map { "\(surah):\($0)" }, unitKeys: [unit], displayLabel: nil
        )
    }

    private static func mapping(surah: UInt16, slug: String, entries: [MappedAyahTimingModel]) -> SurahTimingMappingModel {
        SurahTimingMappingModel(
            surah: surah, mode: .riwayah, reciterRewayahSlug: slug, reason: "",
            needsSetClass: false, hasBasmalaIntro: false, entries: entries
        )
    }

    private static func row(_ verse: VerseKey, isSurahStart: Bool = false) -> VerseByVerseRowItem {
        VerseByVerseRowItem(
            verseKey: verse,
            arabicText: "",
            translations: [],
            wbwWords: [],
            isSurahStart: isSurahStart,
            showBismillah: false
        )
    }

    private static func warshRow(_ unit: String, hafs: [VerseKey]) -> VerseByVerseRowItem {
        VerseByVerseRowItem(
            rowKey: unit,
            verseKey: hafs[0],
            unitKey: unit,
            hafsKeys: hafs,
            arabicText: "",
            translations: [],
            wbwWords: [],
            isSurahStart: false,
            showBismillah: false
        )
    }

    // MARK: - Loading neighbouring pages

    @MainActor
    func testNeighbouringPagesLoadTheirOwnRows() async {
        let loader = ReadingListRowLoader()
        loader.configure(key: Self.key(), build: Self.build)
        loader.focus(on: 42, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()

        XCTAssertEqual(loader.loadedPages, [41, 42, 43])
        for page in UInt16(41)...43 {
            XCTAssertEqual(loader.rows(on: page).map(\.verseKey), [VerseKey(surah: 2, ayah: page)])
        }

        loader.focus(on: 43, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()
        XCTAssertEqual(loader.loadedPages, [41, 42, 43, 44])
        loader.prune { $0 >= 43 }
        XCTAssertEqual(loader.loadedPages, [43, 44])
    }

    @MainActor
    func testChangedSettingsReplaceTheRowsOfEveryLoadedPage() async {
        let loader = ReadingListRowLoader()
        loader.configure(key: Self.key(), build: Self.build)
        loader.focus(on: 42, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()

        loader.configure(key: Self.key(language: .ar), build: Self.build)
        // The rows on screen stay until the new ones arrive.
        XCTAssertEqual(loader.rows(on: 42).first?.arabicText, "en")
        XCTAssertFalse(loader.isCurrent(42))
        loader.focus(on: 42, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()
        for page in UInt16(41)...43 {
            XCTAssertTrue(loader.isCurrent(page))
            XCTAssertEqual(loader.rows(on: page).first?.arabicText, "ar")
        }
    }

    @MainActor
    func testStoppedLoadingStartsAgain() async {
        let loader = ReadingListRowLoader()
        loader.configure(key: Self.key(), build: Self.build)
        loader.focus(on: 1, radius: 1, totalPages: 604)
        loader.stop()
        await loader.waitUntilIdle()
        XCTAssertEqual(loader.loadedPages, [])

        loader.focus(on: 1, radius: 1, totalPages: 604)
        await loader.waitUntilIdle()
        XCTAssertEqual(loader.loadedPages, [1, 2])
    }

    /// One verse for each page; its text names the language it was built for.
    private static let build: ReadingListRowLoader.Build = { page, key, canceller in
        guard !canceller.isCancelled else { return nil }
        let row = VerseByVerseRowItem(
            verseKey: VerseKey(surah: 2, ayah: page),
            arabicText: key.language.rawValue,
            translations: [],
            wbwWords: [],
            isSurahStart: false,
            showBismillah: false
        )
        return ReadingListPageContent(rows: [row], shadedThemeVerses: [])
    }

    private static func key(
        language: LanguageCode = .en,
        rewayah: RewayahId = .hafs,
        isDark: Bool = false,
        tajweedEnabled: Bool = false,
        translationIds: [String] = ["saheeh"]
    ) -> ReadingListContentKey {
        ReadingListContentKey(
            script: .madani1405,
            rewayah: rewayah,
            totalPages: 604,
            isDark: isDark,
            tajweedEnabled: tajweedEnabled,
            showThemes: false,
            translationIds: translationIds,
            language: language,
            showTransliteration: false,
            showInlineWords: false
        )
    }
}
