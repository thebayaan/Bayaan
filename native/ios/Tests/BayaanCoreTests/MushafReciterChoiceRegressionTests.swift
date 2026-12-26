// @ai-generated
@testable import BayaanUI
import XCTest

final class MushafReciterChoiceRegressionTests: XCTestCase {
    /// Play from Here of Which Ayah asks for a reciter only while none was ever chosen for the reader.
    func testAReciterChosenHereOrInTheOldAppCounts() {
        func chosen(_ saved: [String: String]) -> Bool {
            MushafReaderPlaybackRules.hasChosenReciter { saved[$0] }
        }
        XCTAssertFalse(chosen([:]))
        XCTAssertFalse(chosen(["ui.mushafPlayerReciterId": " "]))
        XCTAssertTrue(chosen(["ui.mushafPlayerReciterId": "mishary"]))
        XCTAssertTrue(chosen(["mushaf-player-store": #"{"state":{"rewayatId":"r1"},"version":1}"#]))
        XCTAssertFalse(chosen(["mushaf-player-store": #"{"state":{"rewayatId":null,"rate":1.5},"version":1}"#]))
        // The app's default reciter is no choice for the reader.
        XCTAssertFalse(chosen(["app_settings.default_reciter_id": "mishary"]))
    }
}
