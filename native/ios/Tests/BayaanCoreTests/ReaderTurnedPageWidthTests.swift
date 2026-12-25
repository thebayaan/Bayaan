// @ai-generated
@testable import BayaanUI
import XCTest

/// An iPad turned to landscape shows two narrower pages: the lines must be shaped for the pages on screen,
/// or their first words are cut off at the page's edge.
final class ReaderTurnedPageWidthTests: ReaderStoreTestCase {
    private let single: (width: Float, font: Float) = (642, 35.7)
    private let facing: (width: Float, font: Float) = (565, 31.4)

    @MainActor
    private func measure(_ page: (width: Float, font: Float), inSpread: Bool, _ store: MushafReaderStore) {
        store.updateViewportMetrics(widthPx: page.width, fontSizePx: page.font, inSpread: inSpread)
    }

    @MainActor
    func testLateReportOfTheSinglePageDoesNotWidenTheTwoPages() throws {
        let store = try makeReader().store
        measure(single, inSpread: false, store)
        XCTAssertEqual(store.lastMeasuredWidth, single.width)

        store.setEffectiveDualSpread(true)
        measure(facing, inSpread: true, store)
        measure(single, inSpread: false, store)

        XCTAssertEqual(store.lastMeasuredWidth, facing.width)
        XCTAssertEqual(store.lastMeasuredFontSize, facing.font)
    }

    @MainActor
    func testPagesMeasuredBeforeTheSwitchCountFromTheSwitch() throws {
        let store = try makeReader().store
        measure(single, inSpread: false, store)
        measure(facing, inSpread: true, store)
        XCTAssertEqual(store.lastMeasuredWidth, single.width)

        store.setEffectiveDualSpread(true)
        XCTAssertEqual(store.lastMeasuredWidth, facing.width)

        store.setEffectiveDualSpread(false)
        XCTAssertEqual(store.lastMeasuredWidth, single.width)
        XCTAssertEqual(store.lastMeasuredFontSize, single.font)
    }
}
