// @ai-generated
@testable import BayaanUI
import XCTest

/// Below iOS 26, RN shows the system's chevron in Adhkar and Settings and its own arrow elsewhere.
final class LegacyNavigationBarTests: XCTestCase {
    func testOnlyAdhkarOpensFromHomeWithTheSystemChevron() {
        XCTAssertEqual(
            BayaanHomeNavigationRoute.adhkar(categoryId: nil, dhikrId: nil, openSaved: false).legacyBackIcon,
            .chevron
        )
        XCTAssertEqual(BayaanHomeNavigationRoute.browseAllReciters(nil).legacyBackIcon, .arrow)
        XCTAssertEqual(BayaanHomeNavigationRoute.browseAllSurahs().legacyBackIcon, .arrow)
        XCTAssertEqual(BayaanHomeNavigationRoute.userPlaylist("a").legacyBackIcon, .arrow)
    }
}
