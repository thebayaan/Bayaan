// @ai-generated
import XCTest

/// Presses of an earlier round again, in which the reader gave no answer for almost two minutes.
/// `scripts/walk-ios.sh` records for this class what the app and the Mac do as soon as that happens.
@MainActor
final class AppWalkPauseUITests: AppWalkMonkeyCase {
    private func pressAgain() {
        press("reader", ["-BayaanStartMushafPage", "3"], turning: true, repeating: 135)
    }

    func testA_ReaderAgain() { pressAgain() }
    func testB_ReaderOnceMore() { pressAgain() }
    func testC_ReaderAThirdTime() { pressAgain() }
}
