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

    private static func key(language: LanguageCode = .en) -> ReadingListContentKey {
        ReadingListContentKey(
            script: .madani1405,
            rewayah: .hafs,
            totalPages: 604,
            isDark: false,
            tajweedEnabled: false,
            showThemes: false,
            translationIds: ["saheeh"],
            language: language,
            showTransliteration: false,
            showInlineWords: false
        )
    }
}
