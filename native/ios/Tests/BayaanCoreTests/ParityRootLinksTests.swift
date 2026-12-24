// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import XCTest

final class ParityRootLinksTests: XCTestCase {
    func testOpeningASurahFlashesNoVerseOnThePage() {
        let falaq = VerseKey(surah: 113, ayah: 1)
        for mode in [MushafReadingMode.classicPage, .dualSpread] {
            XCTAssertNil(RootLinks.readerVerse(falaq, asSurahStart: true, page: 604, readingMode: mode))
            XCTAssertEqual(RootLinks.readerVerse(falaq, asSurahStart: false, page: 604, readingMode: mode), falaq)
            XCTAssertEqual(RootLinks.readerVerse(falaq, asSurahStart: true, page: nil, readingMode: mode), falaq)
        }
        XCTAssertEqual(
            RootLinks.readerVerse(falaq, asSurahStart: true, page: 604, readingMode: .verseByVerse),
            falaq
        )
    }

    func testOnlyAConsumedShareLinkIsSkipped() {
        let share = BayaanDeepLinkDestination.shareExtensionHandoff(rawUrl: "bayaan://dataUrl=bayaanShareKey")
        XCTAssertTrue(RootLinks.isConsumedShare(share, hasPending: { false }))
        XCTAssertFalse(RootLinks.isConsumedShare(share, hasPending: { true }))
        XCTAssertFalse(RootLinks.isConsumedShare(.home, hasPending: { false }))
        XCTAssertFalse(RootLinks.isConsumedShare(.home, hasPending: { true }))
    }

    func testThemeModeKeepsAReadingThemeThatFitsIt() throws {
        for theme in BayaanReadingTheme.allCases {
            XCTAssertNil(RootLinks.readingTheme(for: theme.themeMode, current: theme), theme.rawValue)
            let reported = try XCTUnwrap(ReadingThemeId.fromId(theme.rawValue)).mappedThemeMode
            XCTAssertNil(RootLinks.readingTheme(for: reported, current: theme), theme.rawValue)
        }
        XCTAssertEqual(RootLinks.readingTheme(for: .dark, current: .sand), .navy)
        XCTAssertEqual(RootLinks.readingTheme(for: .light, current: .oled), .cream)
    }
}
