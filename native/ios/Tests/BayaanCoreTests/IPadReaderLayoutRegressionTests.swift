// @ai-generated
@testable import BayaanUI
import Foundation
import XCTest

/// The iPad reader sits where the React Native one does; a phone keeps the places it had.
/// The iPad Pro 13" numbers are for a safe area of 32pt above and 20pt below.
final class IPadReaderLayoutRegressionTests: XCTestCase {
    private typealias Layout = MushafReaderLayout

    private func gutters(
        tablet: Bool,
        compact: Bool = false,
        safeTop: CGFloat,
        safeBottom: CGFloat,
        glass: Bool
    ) -> Layout.Gutters {
        Layout.pageGutters(
            isTablet: tablet, compact: compact, safeTop: safeTop, safeBottom: safeBottom, liquidGlass: glass
        )
    }

    func testAnIPadPageClearsTheSafeAreaAndWhereNotGlassTheBars() {
        XCTAssertEqual(
            gutters(tablet: true, safeTop: 32, safeBottom: 20, glass: true),
            Layout.Gutters(top: 60, bottom: 44)
        )
        XCTAssertEqual(
            gutters(tablet: true, safeTop: 32, safeBottom: 20, glass: false),
            Layout.Gutters(top: 120, bottom: 104)
        )
        // Without safe areas 8pt stands in, and the number keeps 43pt below the text.
        XCTAssertEqual(
            gutters(tablet: true, safeTop: 0, safeBottom: 0, glass: true),
            Layout.Gutters(top: 36, bottom: 43)
        )
    }

    func testAPhonePageKeepsItsFixedGutters() {
        for glass in [true, false] {
            XCTAssertEqual(
                gutters(tablet: false, safeTop: 62, safeBottom: 34, glass: glass),
                Layout.Gutters(top: 130, bottom: 100)
            )
            XCTAssertEqual(
                gutters(tablet: false, compact: true, safeTop: 20, safeBottom: 0, glass: glass),
                Layout.Gutters(top: 95, bottom: 70)
            )
        }
    }

    func testThePagedListUsesThePhoneGuttersOnEveryDevice() {
        XCTAssertEqual(Layout.fixedGutters(compact: false), Layout.Gutters(top: 130, bottom: 100))
        XCTAssertEqual(Layout.fixedGutters(compact: true), Layout.Gutters(top: 95, bottom: 70))
    }

    func testSurahAndJuzLabelsSit30PointsAboveTheText() {
        func top(tablet: Bool, landscape: Bool = false, padding: CGFloat, inset: CGFloat) -> CGFloat {
            Layout.labelTop(
                isTablet: tablet, isPhoneLandscape: landscape, paddingTop: padding, bookTopInset: inset
            )
        }
        // Above the book card's edge on an iPad, as in React Native.
        XCTAssertEqual(top(tablet: true, padding: 60, inset: 32), 30)
        XCTAssertEqual(top(tablet: false, padding: 130, inset: 59), 100)
        XCTAssertEqual(top(tablet: false, padding: 95, inset: 20), 65)
        XCTAssertEqual(top(tablet: false, padding: 56, inset: 59), 63)
        XCTAssertEqual(top(tablet: false, landscape: true, padding: 56, inset: 8), 26)
        XCTAssertEqual(top(tablet: false, landscape: true, padding: 56, inset: 24), 30)
    }

    func testAnIPadKeepsTheLabelsUnderTheControls() {
        XCTAssertFalse(Layout.hidesLabels(isTablet: true, isZoomed: false, isChromeShown: true))
        XCTAssertTrue(Layout.hidesLabels(isTablet: true, isZoomed: true, isChromeShown: false))
        XCTAssertTrue(Layout.hidesLabels(isTablet: false, isZoomed: false, isChromeShown: true))
        XCTAssertTrue(Layout.hidesLabels(isTablet: false, isZoomed: true, isChromeShown: false))
        XCTAssertFalse(Layout.hidesLabels(isTablet: false, isZoomed: false, isChromeShown: false))
    }

    func testThePageNumber() {
        func bottom(
            tablet: Bool = false,
            landscape: Bool = false,
            compact: Bool = false,
            book: Bool = true,
            padding: CGFloat,
            anchor: CGFloat,
            inset: CGFloat,
            safeBottom: CGFloat
        ) -> CGFloat {
            Layout.pageNumberBottom(
                isTablet: tablet, isPhoneLandscape: landscape, compact: compact, isBook: book,
                paddingBottom: padding, bookAnchor: anchor, bookBottomInset: inset, safeBottom: safeBottom
            )
        }
        XCTAssertEqual(bottom(tablet: true, padding: 44, anchor: 32, inset: 32, safeBottom: 20), 30)
        XCTAssertEqual(bottom(tablet: true, book: false, padding: 44, anchor: 32, inset: 32, safeBottom: 20), 9)
        // Phones: above the toolbar, or in the gutter of a short screen.
        XCTAssertEqual(bottom(padding: 100, anchor: 62, inset: 62, safeBottom: 34), 78)
        XCTAssertEqual(bottom(book: false, padding: 100, anchor: 20, inset: 20, safeBottom: 0), 68)
        XCTAssertEqual(bottom(compact: true, padding: 70, anchor: 20, inset: 20, safeBottom: 0), 37)
        XCTAssertEqual(bottom(landscape: true, padding: 77, anchor: 0, inset: 8, safeBottom: 21), 42)
    }

    func testTheFadesBehindTheControls() {
        XCTAssertEqual(Layout.veilHeights(isPad: true, isTabletWindow: true), Layout.Gutters(top: 58, bottom: 58))
        XCTAssertEqual(Layout.veilHeights(isPad: false, isTabletWindow: true), Layout.Gutters(top: 98, bottom: 44))
        XCTAssertEqual(Layout.veilHeights(isPad: false, isTabletWindow: false), Layout.Gutters(top: 72, bottom: 36))
    }

    func testTheBottomButtons() {
        for safeBottom: CGFloat in [0, 20] {
            XCTAssertEqual(
                Layout.toolbar(isPad: true, safeBottom: safeBottom),
                Layout.Toolbar(button: 44, side: 10, bottom: 20)
            )
        }
        XCTAssertEqual(Layout.toolbar(isPad: false, safeBottom: 34), Layout.Toolbar(button: 48, side: 28, bottom: 28))
        XCTAssertEqual(Layout.toolbar(isPad: false, safeBottom: 21), Layout.Toolbar(button: 48, side: 28, bottom: 22))
        XCTAssertEqual(Layout.toolbar(isPad: false, safeBottom: 0), Layout.Toolbar(button: 48, side: 28, bottom: 12))
    }

    func testTheFloatingHeader() {
        XCTAssertEqual(Layout.header(isPad: true, isTabletWindow: true, safeTop: 24), Layout.Header(top: -6, side: 10))
        XCTAssertEqual(Layout.header(isPad: false, isTabletWindow: true, safeTop: 0), Layout.Header(top: 5, side: 16))
        XCTAssertEqual(Layout.header(isPad: false, isTabletWindow: false, safeTop: 62), Layout.Header(top: -5, side: 16))
        XCTAssertEqual(Layout.header(isPad: false, isTabletWindow: false, safeTop: 0), Layout.Header(top: 0, side: 16))
    }

    func testTheLinesOfAVerseStandApartByTheFontsGap() {
        typealias Spacing = ReadingListLineSpacing
        XCTAssertEqual(Spacing.textHeight(lines: 1, height: 55, gap: 5), 55)
        XCTAssertEqual(Spacing.textHeight(lines: 2, height: 55, gap: 5), 116)
        XCTAssertEqual(Spacing.textHeight(lines: 3, height: 55, gap: 5), 176)
        XCTAssertEqual(Spacing.lineTop(0, height: 55, gap: 5), 0)
        XCTAssertEqual(Spacing.lineTop(1, height: 55, gap: 5), 60.5)
        XCTAssertEqual(Spacing.lineTop(2, height: 55, gap: 5), 120.5)
    }

    func testAnIPadPageAsWideAsItsWindowKeepsTheOneSidedBookEdge() {
        func symmetric(page: CGFloat, view: CGFloat) -> Bool {
            MushafPageFrameView.usesSymmetricEdges(
                isBook: true, requested: false, isPhoneLandscape: false, isTablet: true,
                pageWidth: page, viewWidth: view
            )
        }
        XCTAssertFalse(symmetric(page: 678, view: 678))
        XCTAssertTrue(symmetric(page: 720, view: 1032))
    }
}
