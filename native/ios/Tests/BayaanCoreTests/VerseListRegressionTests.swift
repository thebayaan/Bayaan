// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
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
        XCTAssertEqual(ReadingListPaging.pageToReport(topRowPage: 43, currentPage: 42, isPositioning: false), 43)
        XCTAssertNil(ReadingListPaging.pageToReport(topRowPage: 43, currentPage: 43, isPositioning: false))
        XCTAssertNil(ReadingListPaging.pageToReport(topRowPage: 43, currentPage: 42, isPositioning: true))
        XCTAssertNil(ReadingListPaging.pageToReport(topRowPage: nil, currentPage: 42, isPositioning: false))
    }

    /// Warsh 4:44 begins on page 85 and ends on page 86: each of them has the whole verse as a row.
    func testAVerseOverAPageBreakIsListedOnce() {
        func row(_ ayah: UInt16) -> VerseByVerseRowItem {
            Self.warshRow("4:\(ayah)", hafs: [VerseKey(surah: 4, ayah: ayah)])
        }
        let pages: [UInt16: [VerseByVerseRowItem]] = [85: [row(43), row(44)], 86: [row(44), row(45)]]
        let both = ReadingListPaging.flowRows(on: 85...86) { pages[$0] ?? [] }
        XCTAssertEqual(both.map(\.id), ["4:43", "4:44", "4:45"])
        XCTAssertEqual(both.map(\.page), [85, 85, 86])
        // The row keeps its identity when the page before is loaded, so the list does not move.
        let second = ReadingListPaging.flowRows(on: 86...86) { pages[$0] ?? [] }
        XCTAssertEqual(second.map(\.id), ["4:44", "4:45"])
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

    /// Warsh divides Ayat al-Kursi, Hafs 2:255, into its 2:253 and 2:254.
    func testASearchForOnePartOfADividedVerseFindsOnlyThatPart() {
        let kursi = VerseKey(surah: 2, ayah: 255)
        let rows = [Self.warshRow("2:253", hafs: [kursi]), Self.warshRow("2:254", hafs: [kursi])]
        func flashed(_ unitKey: String?) -> [String] {
            rows.filter { $0.isFlashed(verse: kursi, unitKey: unitKey) }.map(\.id)
        }
        XCTAssertEqual(flashed("2:254"), ["2:254"])
        XCTAssertEqual(VerseByVerseView.targetRowId(for: kursi, unitKey: "2:254", in: rows), "2:254")
        XCTAssertEqual(
            ReadingListTargets.startRowKey(
                page: 42, rows: rows, searchVerse: kursi, searchUnitKey: "2:254", surahJump: nil, followedVerse: nil
            ),
            "2:254"
        )
        // A Hafs verse that names no part means both, from the first.
        XCTAssertEqual(flashed(nil), ["2:253", "2:254"])
        XCTAssertEqual(VerseByVerseView.targetRowId(for: kursi, in: rows), "2:253")
        XCTAssertFalse(rows[1].isFlashed(verse: nil, unitKey: "2:254"))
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

    /// The word whose Word Study is open stays marked in the grid it was opened from.
    func testTheWordBeingStudiedIsMarkedInItsGrid() {
        let verse = VerseKey(surah: 2, ayah: 255)
        let next = VerseKey(surah: 2, ayah: 256)
        func hit(_ screen: VerseActionsInitialScreen, wordStudyOnly: Bool = false) -> SelectedVerseHit {
            SelectedVerseHit(
                verseKey: verse,
                wordPosition: 3,
                initialScreen: screen,
                wordStudyOnly: wordStudyOnly
            )
        }
        func marked(_ key: VerseKey, hit: SelectedVerseHit?, timed: VerseKey? = nil) -> UInt16? {
            ReadingListTargets.markedWordPosition(
                of: key, in: Self.row(key), hit: hit, timedVerse: timed, timedPosition: 7
            )
        }
        XCTAssertEqual(marked(verse, hit: hit(.words)), 3)
        XCTAssertNil(marked(next, hit: hit(.words)))
        XCTAssertNil(marked(verse, hit: nil))
        // The studied word goes before the recited one, which is marked again once the sheet closes.
        XCTAssertEqual(marked(verse, hit: hit(.words), timed: verse), 3)
        XCTAssertEqual(marked(verse, hit: nil, timed: verse), 7)
        // Only Word Study opened at a word marks it, and that of the unnumbered basmala not in a verse.
        XCTAssertNil(marked(verse, hit: hit(.hub)))
        XCTAssertNil(marked(verse, hit: hit(.words, wordStudyOnly: true)))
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

    func testMissingTranslationFallsBackToTheClearQuran() {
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
        XCTAssertEqual(editions(chosen: ["en.arberry"], onDevice: ["clear-quran"]), ["clear-quran"])
        XCTAssertEqual(editions(chosen: ["en.arberry"], onDevice: ["clear-quran", "en.arberry"]), ["en.arberry"])
        XCTAssertEqual(editions(chosen: ["en.arberry", "x"], onDevice: ["clear-quran", "x"]), ["x"])
        // Saheeh International, chosen before the default changed, stays.
        XCTAssertEqual(editions(chosen: ["saheeh"], onDevice: ["clear-quran", "saheeh"]), ["saheeh"])
        XCTAssertEqual(editions(chosen: ["en.arberry"], onDevice: []), [])
    }

    // MARK: - A divided Hafs verse

    func testWordColoursAreReadForTheMushafText() {
        let fatiha = VerseKey(surah: 1, ayah: 1)
        var read: [String] = []
        _ = ReadingListRowBuilder.tajweedSpans(
            of: [Self.word(fatiha, 1), Self.word(fatiha, 2)],
            key: Self.key(tajweedEnabled: true),
            mushafTexts: [fatiha: [2: "mushaf"]]
        ) { _, _, text, _ in
            read.append(text)
            return []
        }
        XCTAssertEqual(read, [Self.word(fatiha, 1).textUthmani, "mushaf"])
    }

    /// A note saved on Warsh 1:7 is not on Warsh 1:6, which holds the other part of Hafs 1:7.
    func testANoteOnOnePartOfADividedVerseStaysOnThatPart() {
        let six = VerseKey(surah: 1, ayah: 6)
        let seven = VerseKey(surah: 1, ayah: 7)
        let divided = [SharedHafsVerse(hafsKey: seven, unitKeys: ["1:6", "1:7"])]
        let rows = [
            Self.warshRow("1:5", hafs: [six]),
            Self.warshRow("1:6", hafs: [seven], shared: divided),
            Self.warshRow("1:7", hafs: [seven], shared: divided),
        ]
        var read: [UInt16] = []
        func noted(_ verses: Set<VerseKey>, marks: [UnitAnnotationMarksModel]?) -> [Bool] {
            let notes = ReadingListNotes(rows: rows, notedVerses: verses) { surah in
                read.append(surah)
                guard let marks else { throw CancellationError() }
                return marks
            }
            return rows.map { notes.isNoted($0) }
        }
        let bookmarked = UnitAnnotationMarksModel(unitKey: "1:6", bookmarkRowKeys: ["1:7:1"])
        let onSeventh = UnitAnnotationMarksModel(unitKey: "1:7", noteIds: ["n"])

        XCTAssertEqual(noted([six], marks: []), [true, false, false])
        XCTAssertEqual(read, [], "Only a divided verse has to be asked about")
        XCTAssertEqual(noted([seven], marks: [bookmarked, onSeventh]), [false, false, true])
        XCTAssertEqual(read, [1])
        // A note that cannot be placed stays on every part.
        XCTAssertEqual(noted([seven], marks: []), [false, true, true])
        XCTAssertEqual(noted([seven], marks: nil), [false, true, true])
    }

    /// Warsh 11:82 ends Hafs 11:82, translated under Warsh 11:81, and holds Hafs 11:83.
    func testTheNoteOfAVerseTranslatedEarlierLeadsTheRow() {
        let first = VerseKey(surah: 11, ayah: 82)
        let second = VerseKey(surah: 11, ayah: 83)
        let earlier = SharedHafsVerse(hafsKey: first, unitKeys: ["11:81", "11:82"])
        let notes = ReadingListSurfaceView.sharedNotes([earlier], ownedKeys: [second])
        XCTAssertEqual(notes.above, [earlier])
        XCTAssertEqual(notes.below, [])

        // A divided verse the row translates has its note under the translation.
        let here = SharedHafsVerse(hafsKey: second, unitKeys: ["11:82", "11:83"])
        let both = ReadingListSurfaceView.sharedNotes([earlier, here], ownedKeys: [second])
        XCTAssertEqual(both.above, [earlier])
        XCTAssertEqual(both.below, [here])
    }

    func testADividedHafsVerseIsTranslatedUnderItsFirstRowOnly() throws {
        let rust = try Self.openStagedAssets()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        func firstPage(_ rewayah: RewayahId) throws -> ReadingListPageContent {
            let key = Self.key(rewayah: rewayah, showInlineWords: true)
            return try XCTUnwrap(ReadingListRowBuilder.content(
                page: 1,
                key: key,
                dataSource: adapter,
                canceller: MushafOperationCanceller(),
                verseUnits: { (try? rust.rewayahVerseUnitsForSurah(rewayah: rewayah, surah: $0)) ?? [] }
            ))
        }
        let one = VerseKey(surah: 1, ayah: 1)
        let seven = VerseKey(surah: 1, ayah: 7)

        let warsh = try firstPage(.warsh)
        let basmala = try XCTUnwrap(warsh.rows.first { $0.isUnnumberedBasmala })
        XCTAssertEqual(warsh.translationKeys[basmala.rowKey], [one])
        XCTAssertNotNil(warsh.wordMushafTexts[basmala.rowKey]?[one])
        let sixth = try XCTUnwrap(warsh.rows.first { $0.unitKey == "1:6" })
        let seventh = try XCTUnwrap(warsh.rows.first { $0.unitKey == "1:7" })
        XCTAssertEqual(warsh.translationKeys[sixth.rowKey], [seven])
        XCTAssertEqual(warsh.translationKeys[seventh.rowKey], [])
        XCTAssertEqual(seventh.translations, [])
        let divided = [SharedHafsVerse(hafsKey: seven, unitKeys: ["1:6", "1:7"])]
        XCTAssertEqual(sixth.sharedTranslations, divided)
        XCTAssertEqual(seventh.sharedTranslations, divided)
        XCTAssertNotNil(warsh.wordMushafTexts[seventh.rowKey]?[seven])

        let hafs = try firstPage(.hafs)
        XCTAssertEqual(hafs.rows.compactMap { hafs.translationKeys[$0.rowKey] }, hafs.rows.map(\.hafsKeys))
        XCTAssertTrue(hafs.rows.allSatisfy(\.sharedTranslations.isEmpty))
    }

    // MARK: - A paused reader beside the main player

    /// The main player's timings count another way: they must not move the reader's verse in the list.
    @MainActor
    func testTheMainPlayersTimingsDoNotLightAnotherRow() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("verse_list_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }

        // The timings cache is only open next to a user database on disk.
        let engine = try UniFfiBayaanEngine(userDbPath: dir.appendingPathComponent("user.db").path)
        let surahs = (1...114).map(String.init).joined(separator: ",")
        let reciters = ["hafs", "warsh"].map { riwayah -> String in
            let id = "list-\(riwayah)"
            let name = riwayah == "hafs" ? "Hafs A'n Assem" : "Warsh A'n Nafi'"
            let recording = """
            {"id":"rw-\(riwayah)","name":"\(name)","style":"Murattal","server":"https://example.com/\(id)",\
            "surah_list":[\(surahs)],"surah_total":114,"has_timestamps":true}
            """
            return #"{"id":"\#(id)","name":"\#(id)","slug":"\#(id)","rewayat":[\#(recording)]}"#
        }
        _ = try engine.loadRecitersJson("[\(reciters.joined(separator: ","))]")

        let hafsEntries = (1...286).map { ayah -> String in
            let from = (ayah - 1) * 4_000
            return #"{"surah_number":2,"ayah_number":\#(ayah),"timestamp_from":\#(from),"timestamp_to":\#(from + 4_000),"duration":4000}"#
        }
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("crates/bayaan-audio/tests/fixtures/timings/warsh-14/002.json")
        let hafsJson = "[\(hafsEntries.joined(separator: ","))]"
        let warshJson = try String(contentsOf: fixture, encoding: .utf8)
        for (id, json) in [("rw-hafs", hafsJson), ("rw-warsh", warshJson)] {
            _ = try engine.timestampsCacheSurahJson(rewayatId: id, surah: 2, json: json, source: "r2")
        }

        let coordinator = BayaanAudioSessionCoordinator(enableHardwareSession: false)
        let suiteName = "com.bayaan.tests.verseList.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: VerseListSilentBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false, audioSessionCoordinator: coordinator),
            audioSessionCoordinator: coordinator,
            documentsDirectory: dir,
            sessionPersistenceDefaults: defaults,
            sessionPersistenceKey: "test.verseList"
        )
        let store = MushafReaderStore(engine: engine, player: player, initialPage: 1, deferInitialLoad: true)
        store.autoPageTurnEnabled = false
        store.selectReciter("list-hafs")

        let rows = (UInt16(253)...262).map { Self.row(VerseKey(surah: 2, ayah: $0)) }
        func lit() -> [UInt16] {
            let bands = ReadingListBands(store: store, recitedVerse: nil, rows: rows)
            return rows.filter { ReadingListTargets.isLit($0, in: bands.recited) }.map(\.verseKey.ayah)
        }
        /// The rows the recitation is on, lit or not: the list follows these.
        func followed() -> [UInt16] {
            let band = ReadingListRecitation(store: store, recitedVerse: nil).band(rows: rows, store: store)
            return rows.filter { ReadingListTargets.isLit($0, in: band) }.map(\.verseKey.ayah)
        }
        store.playMushafFromVerse(VerseKey(surah: 2, ayah: 255))
        XCTAssertEqual(lit(), [255])
        // Paused playback lights no row (RN `ReadingPageView.tsx` `isPlaying`).
        store.togglePlayPause()
        XCTAssertEqual(lit(), [])
        XCTAssertEqual(followed(), [255])
        store.togglePlayPause()
        XCTAssertEqual(lit(), [255])
        // The main player takes over and the reader is left paused.
        player.playSurah(
            try engine.surah(number: 2),
            reciterId: "list-warsh",
            reciterName: "R",
            rewayahId: "rw-warsh"
        )
        XCTAssertNotNil(player.currentSurahMapping)
        XCTAssertEqual(followed(), [255])
        XCTAssertEqual(lit(), [])
    }

    // MARK: - Show differences

    /// Rust places a difference in the text of a mushaf line; the list draws it in its word.
    func testDifferencesMoveFromTheirLineToTheirWord() {
        let layout = Self.layout(page: 3, lines: [[(10, "ab"), (11, "cde")], [(12, "f"), (13, "ghij")]])
        var read: [UInt16] = []
        let marks = ReadingListRewayahMarks.marks(
            of: [11, 13],
            page: 3,
            totalPages: 604,
            layout: { page in
                read.append(page)
                return page == 3 ? layout : nil
            },
            diffs: { page in
                Self.diffs(page: page, tinted: [(11, 3, 6), (10, 0, 2)], silah: [(13, 3, 5), (13, 5, 6)])
            }
        )
        XCTAssertEqual(read, [3])
        XCTAssertEqual(Set(marks.keys), [11, 13])
        XCTAssertEqual(marks[11]?.tint, 0..<3)
        XCTAssertEqual(marks[11]?.silah, [])
        XCTAssertNil(marks[13]?.tint)
        XCTAssertEqual(marks[13]?.silah, [1..<3, 3..<4])
        XCTAssertEqual(marks[13]?.silahArgb, 0xFF8A_4FFF)
    }

    /// A verse that runs over a page break has words of two pages in one row.
    func testDifferencesOfAVerseOverAPageBreakAreRead() {
        let pages: [UInt16: PageLayout] = [
            2: Self.layout(page: 2, lines: [[(1, "ab")]]),
            3: Self.layout(page: 3, lines: [[(2, "cd")]]),
            4: Self.layout(page: 4, lines: [[(3, "ef")]]),
        ]
        let marks = ReadingListRewayahMarks.marks(
            of: [1, 2, 3],
            page: 3,
            totalPages: 604,
            layout: { pages[$0] },
            diffs: { page in Self.diffs(page: page, tinted: [(UInt32(page - 1), 0, 2)]) }
        )
        XCTAssertEqual(marks.mapValues(\.tint), [1: 0..<2, 2: 0..<2, 3: 0..<2])
    }

    /// The ranges count Unicode scalars: an Arabic letter and its mark are two of them.
    func testColouredRangesCountScalars() {
        let text = "\u{0628}\u{0650}\u{0633}"
        XCTAssertEqual(ReadingListRewayahMarks.utf16Range(1..<3, in: text), NSRange(location: 1, length: 2))
        XCTAssertEqual(ReadingListRewayahMarks.utf16Range(2..<9, in: text), NSRange(location: 2, length: 1))
        XCTAssertNil(ReadingListRewayahMarks.utf16Range(3..<5, in: text))
    }

    func testRowsOfAnotherRiwayahCarryItsDifferences() throws {
        let rust = try Self.openStagedAssets()
        let adapter = LiveRustMushafStudyAdapter(rust: rust)
        func content(_ rewayah: RewayahId, page: UInt16, shown: Bool) -> ReadingListPageContent? {
            var key = Self.key(rewayah: rewayah)
            key.showRewayahDiffs = shown
            return ReadingListRowBuilder.content(
                page: page, key: key, dataSource: adapter, canceller: MushafOperationCanceller()
            ) {
                try? rust.loadPage(script: key.script, rewayah: key.rewayah, pageNumber: $0)
            }
        }
        func mark(_ content: ReadingListPageContent?, ayah: UInt16, position: UInt16) -> ReadingListRewayahMark? {
            let words = content?.rows.flatMap(\.readingWords) ?? []
            let word = words.first { $0.verseKey == VerseKey(surah: 2, ayah: ayah) && $0.dkPosition == position }
            return word.flatMap { content?.rewayahMarks[$0.wordId] }
        }

        let third = content(.warsh, page: 3, shown: true)
        XCTAssertNotNil(mark(third, ayah: 9, position: 6)?.tint)
        XCTAssertNotNil(mark(third, ayah: 10, position: 12)?.tint)
        XCTAssertEqual(mark(content(.warsh, page: 13, shown: true), ayah: 85, position: 16)?.silah, [10..<12])
        XCTAssertEqual(content(.warsh, page: 3, shown: false)?.rewayahMarks, [:])
        XCTAssertEqual(content(.hafs, page: 3, shown: true)?.rewayahMarks, [:])
    }

    // MARK: - Basmala colours

    func testEveryBasmalaGlyphHasItsCharacter() throws {
        for font in ["DigitalKhattQuranicV1.otf", "DigitalKhattFont.otf", "DigitalKhattIndoPak.otf"] {
            let glyphs = try XCTUnwrap(DigitalKhattBasmalaGlyphs.table(for: font)).glyphs
            let characters = try XCTUnwrap(ReadingListBasmala.glyphCharacters(fontFilename: font))
            XCTAssertEqual(characters.count, glyphs.count, font)
        }
        XCTAssertNil(ReadingListBasmala.glyphCharacters(fontFilename: "UthmanicHafs.ttf"))
    }

    /// The word Allah is characters 7..<14 of the basmala; a later colour wins over an earlier one.
    func testBasmalaGlyphsTakeTheColourOfTheirCharacter() throws {
        let inks = try XCTUnwrap(
            ReadingListBasmala.glyphInks(
                fontFilename: "DigitalKhattFont.otf",
                spans: [(range: 7..<8, ink: "tajweed"), (range: 7..<14, ink: "name")]
            )
        )
        // The glyphs the mushaf page colours for the name.
        XCTAssertEqual(inks.indices.filter { inks[$0] == "name" }, Array(28..<36))
        XCTAssertEqual(inks.compactMap { $0 }.count, 8)
    }

    /// Every basmala the other rewayat draw, as bundled: the second word is the name in each, at other
    /// offsets than in Hafs (Warsh writes it in nine characters).
    func testTheDivineNameOfEveryRewayahBasmalaIsFound() throws {
        let data = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("data/mushaf/digitalkhatt")
        for file in ["warsh", "qaloon", "bazzi", "qumbul", "doori", "soosi", "shouba"] {
            let url = data.appendingPathComponent("\(file)-basmala.json")
            let json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let bySurah = json["bySurah"] as? [String: [String: String]] ?? [:]
            for text in [json["dk"] as? String].compactMap({ $0 }) + bySurah.values.compactMap({ $0["dk"] }) {
                let name = try XCTUnwrap(ReadingListBasmala.divineName(in: text), file)
                let scalars = Array(text.unicodeScalars)[name]
                // Alef (with or without wasla), lam, lam, heh.
                let letters = scalars.map(\.value).filter { [0x0627, 0x0671, 0x0644, 0x0647].contains($0) }
                XCTAssertEqual(Array(letters.dropFirst()), [0x0644, 0x0644, 0x0647], file)
                XCTAssertFalse(scalars.contains(" "), file)
            }
        }
        XCTAssertNil(ReadingListBasmala.divineName(in: "ab"))
        XCTAssertNil(ReadingListBasmala.divineName(in: "ab "))
        XCTAssertEqual(ReadingListBasmala.divineName(in: "ab cd"), 3..<5)
    }

    private static func openStagedAssets() throws -> UniFfiBayaanEngine {
        let assets = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("assets-linked")
        guard FileManager.default.fileExists(atPath: assets.appendingPathComponent("mushaf").path) else {
            throw XCTSkip("needs the staged mushaf assets")
        }
        return try UniFfiBayaanEngine.openAssetsDir(assets.path)
    }

    private static func layout(page: UInt16, lines: [[(id: UInt32, text: String)]]) -> PageLayout {
        PageLayout(
            pageNumber: page,
            script: .madani1405,
            rewayah: .warsh,
            juzNumber: 1,
            hizbNumber: 1,
            lines: lines.enumerated().map { index, words in
                MushafLine(
                    lineNumber: UInt8(index + 1),
                    lineType: .ayah,
                    isCentered: false,
                    words: words.enumerated().map { position, word in
                        MushafWord(
                            id: word.id, verseKey: VerseKey(surah: 2, ayah: 1),
                            position: UInt16(position + 1), text: word.text, isAyahEnd: false
                        )
                    }
                )
            }
        )
    }

    private static func diffs(
        page: UInt16,
        tinted: [(UInt32, UInt32, UInt32)],
        silah: [(UInt32, UInt32, UInt32)] = []
    ) -> PageRewayahDiffsModel {
        let verse = VerseKey(surah: 2, ayah: 1)
        return PageRewayahDiffsModel(
            pageNumber: page,
            script: .madani1405,
            rewayah: .warsh,
            wordDiffs: tinted.map {
                RewayahWordDiffSpanModel(
                    lineNumber: 1, wordId: $0.0, verseKey: verse, position: 1,
                    startChar: $0.1, endChar: $0.2, colorArgb: 0x4DFF_6B35
                )
            },
            silahSpans: silah.map {
                RewayahSilahSpanModel(
                    lineNumber: 1, wordId: $0.0, verseKey: verse, position: 1,
                    startChar: $0.1, endChar: $0.2, colorArgb: 0xFF8A_4FFF
                )
            }
        )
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

    private static func warshRow(
        _ unit: String,
        hafs: [VerseKey],
        shared: [SharedHafsVerse] = []
    ) -> VerseByVerseRowItem {
        VerseByVerseRowItem(
            rowKey: unit,
            verseKey: hafs[0],
            unitKey: unit,
            hafsKeys: hafs,
            arabicText: "",
            translations: [],
            wbwWords: [],
            isSurahStart: false,
            showBismillah: false,
            sharedTranslations: shared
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

    /// Verses above the row that a jump went to can push it down once they are drawn.
    func testAPinnedRowIsPutBackForAWhileAndNotForever() {
        let start = Date(timeIntervalSince1970: 1_000)
        var pin = ReadingListPin(rowID: "3:1", until: start.addingTimeInterval(5))
        XCTAssertFalse(pin.shouldCorrect(offset: 1, at: start))
        XCTAssertTrue(pin.shouldCorrect(offset: 900, at: start))
        XCTAssertTrue(pin.shouldCorrect(offset: -40, at: start))
        XCTAssertEqual(pin.corrections, 2)
        XCTAssertFalse(pin.shouldCorrect(offset: 900, at: start.addingTimeInterval(5)))

        while pin.shouldCorrect(offset: 900, at: start) {}
        XCTAssertEqual(pin.corrections, ReadingListPin.mostCorrections)
        XCTAssertFalse(pin.isActive(at: start))
    }

    /// Pages above can push the row off the screen, and go on arriving for longer than one pin lasts.
    func testAPinnedRowThatIsNotDrawnIsHeldAgainWhenRowsJoin() {
        let start = Date(timeIntervalSince1970: 1_000)
        var pin = ReadingListPin(rowID: "3:1", until: start.addingTimeInterval(5))
        XCTAssertTrue(pin.shouldCorrect(offset: nil, at: start))
        while pin.shouldCorrect(offset: nil, at: start) {}

        pin.rowsChanged(at: start.addingTimeInterval(4), holdingUntil: start.addingTimeInterval(9))
        XCTAssertTrue(pin.shouldCorrect(offset: nil, at: start.addingTimeInterval(6)))
        // A change of the rows after the time has run out does not take the list back.
        pin.rowsChanged(at: start.addingTimeInterval(9), holdingUntil: start.addingTimeInterval(14))
        XCTAssertFalse(pin.shouldCorrect(offset: nil, at: start.addingTimeInterval(10)))
    }

    /// The rows take the footnotes from the loader, so a list that opens with the app gets them too.
    @MainActor
    func testFootnotesLoadWithTheRows() async {
        let loader = ReadingListRowLoader()
        loader.configure(key: Self.key(), build: Self.build)
        loader.focus(on: 1, radius: 0, totalPages: 604)
        await loader.waitUntilIdle()
        XCTAssertTrue(loader.footnotesReady)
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
        translationIds: [String] = ["saheeh"],
        showInlineWords: Bool = false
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
            showInlineWords: showInlineWords
        )
    }
}

@MainActor
private final class VerseListSilentBackend: AudioExecutionBackend {
    func execute(effect: BayaanCoreModels.AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}
