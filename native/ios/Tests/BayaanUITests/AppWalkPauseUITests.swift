// @ai-generated
import XCTest

/// Presses of an earlier round again, in which the reader gave no answer for almost two minutes.
/// `scripts/walk-ios.sh` records for this class what the app and the Mac do as soon as that happens.
@MainActor
final class AppWalkPauseUITests: AppWalkMonkeyCase {
    /// XCTest has the app write its log to a terminal that xcodebuild reads. While that has no time, the app
    /// stands still. Without that copy the log still reaches `log stream`.
    private func pressAgain(withoutLogCopy: Bool = false) {
        environment["OS_ACTIVITY_DT_MODE"] = withoutLogCopy ? "NO" : nil
        print("by hand: round \(name), \(withoutLogCopy ? "without" : "with") the copy of the log")
        press("reader", ["-BayaanStartMushafPage", "3"], turning: true, repeating: 135)
    }

    // In turns, because the first round is always the slowest.
    func testA_WithTheCopy() { pressAgain() }
    func testB_WithoutTheCopy() { pressAgain(withoutLogCopy: true) }
    func testC_WithTheCopyAgain() { pressAgain() }
    func testD_WithoutTheCopyAgain() { pressAgain(withoutLogCopy: true) }
}
