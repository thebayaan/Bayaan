// @ai-generated
import XCTest

/// Random presses on an iPad, turned again and again.
@MainActor
final class AppWalkMonkeyPadUITests: AppWalkMonkeyCase {
    func testA_Home() { press("pad-home", ["-BayaanStartTab", "home"], turning: true) }
    func testB_Reader() { press("pad-reader", ["-BayaanStartMushafPage", "50"], turning: true) }
    func testC_Player() {
        press("pad-player", ["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi/18"], online: true, turning: true)
    }

    func testD_Collection() { press("pad-collection", ["-BayaanStartTab", "collection"], turning: true) }
}
