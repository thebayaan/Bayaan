// @ai-generated
import BayaanCoreModels
@testable import BayaanUI
import Foundation
import Observation
import XCTest

final class LovedRecitationRedrawTests: XCTestCase {
    private final class Flag: @unchecked Sendable {
        var isRaised = false
    }

    /// The engine answers whether a recitation is loved, so a row asking it has to be told of a change.
    @MainActor
    func testAViewAskingForLovedFollowsAChange() {
        let store = UserCollectionStore(engine: PreviewBayaanEngine())
        let redraw = Flag()
        withObservationTracking {
            _ = store.isLovedRecitation(surahNumber: 1, reciterId: "r", rewayatId: "hafs")
        } onChange: {
            redraw.isRaised = true
        }
        store.toggleLovedRecitation(surahNumber: 1, reciterId: "r", rewayatId: "hafs")
        XCTAssertTrue(redraw.isRaised)
    }
}
