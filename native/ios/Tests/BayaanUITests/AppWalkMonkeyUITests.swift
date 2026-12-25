// @ai-generated
import XCTest

/// Random presses on an iPhone, each round from another page.
@MainActor
final class AppWalkMonkeyUITests: AppWalkMonkeyCase {
    func testA_Home() { press("home", ["-BayaanStartTab", "home"]) }
    func testB_Reader() { press("reader", ["-BayaanStartMushafPage", "3"], turning: true) }
    func testC_Player() {
        press("player", ["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi/18"], online: true)
    }

    func testD_Collection() { press("collection", ["-BayaanStartTab", "collection"]) }
    func testE_Settings() { press("settings", ["-BayaanStartTab", "settings"]) }
    func testF_Adhkar() { press("adhkar", ["-BayaanOpenURL", "bayaan://adhkar/morning-adhkar"]) }
    func testG_Search() { press("search", ["-BayaanStartTab", "search"]) }
    func testH_ArabicReader() { press("arabic", ["-BayaanStartMushafPage", "42", "-BayaanLanguage", "ar"], turning: true) }
}
