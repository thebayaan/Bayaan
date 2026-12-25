// @ai-generated
import UIKit
import XCTest

/// Turns an iPad with the Mushaf and with the full player on screen. The pictures are compared by hand
/// with `docs/design/listening/screenshots/ipad13-*-reader-bug1.png` and `ipad-pro-13-*-player.png`.
/// Also opens pages from the sidebar and from a link that starts the app.
///
/// A wrong page or a missing control is noted and reported at the end, so that every picture is taken.
@MainActor
final class AppWalkPadUITests: AppWalkCase {
    private var findings: [String] = []

    private func begin(_ name: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "For an iPad")
        flow = name
        XCUIDevice.shared.orientation = .portrait
    }

    override func endFlow() {
        super.endFlow()
        XCUIDevice.shared.orientation = .portrait
    }

    private func turn(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let wide = orientation.isLandscape
        let turned = waitUntil(20) {
            let frame = app.windows.firstMatch.frame
            return (frame.width > frame.height) == wide
        }
        require(turned, "the window to turn to \(wide ? "landscape" : "portrait")")
        waitForStillScreen()
    }

    private func note(_ condition: Bool, _ finding: @autoclosure () -> String) {
        if !condition { findings.append(finding()) }
    }

    private func report() {
        require(findings.isEmpty, "none of these: \(findings.joined(separator: "; "))")
    }

    // MARK: - i) Reader

    func testI1_ReaderTurns() throws {
        try begin("i-reader")
        // Page 2 is what the pictures of the old app show.
        for page in [42, 2] {
            openReader(page: page)
            turn(.portrait)
            shot("page-\(page)-portrait")
            turn(.landscapeLeft)
            notePage(page, "in landscape")
            shot("page-\(page)-landscape")
            turn(.portrait)
            notePage(page, "back in portrait")
            shot("page-\(page)-portrait-again")
        }
        report()
    }

    private func notePage(_ page: Int, _ when: String) {
        let title = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Page \(page) · Juz ")).firstMatch
        note(title.waitForExistence(timeout: 15), "page \(page) \(when) says '\(readerTitleText)'")
    }

    // MARK: - i) Player

    func testI2_PlayerTurns() throws {
        try begin("i-player")
        // The old app's pictures: Mishary Alafasi, Al-Baqarah, loved, paused at the start, with a long queue.
        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi", "-BayaanLanguage", "en"])
        turn(.portrait)
        see(element("reciter_detail_screen"), "the page of Mishary Alafasi", timeout: 45)
        let row = element("reciter_surah_row_2")
        scrollTo(row, "Al-Baqarah on the reciter's page")
        let docked = element("tablet_docked_expand_button")
        let dockedButton = element("tablet_docked_play_pause_button")
        for _ in 0..<2 {
            if row.exists, row.isHittable { row.tap() }
            let plays = waitUntil(30) {
                docked.exists && docked.label.hasPrefix("Al-Baqarah") && dockedButton.exists && dockedButton.label == "Pause"
            }
            if plays { break }
        }
        require(docked.exists && docked.label.hasPrefix("Al-Baqarah"), "Al-Baqarah in the sidebar's player")
        tap(docked, "the sidebar's player")

        let playPause = element("player_play_pause_button")
        see(playPause, "the full player", timeout: 30)
        tap(element("tablet_pane_text"), "the Text pane")
        require(waitUntil(60) { playPause.label == "Pause" }, "the player to be playing")
        tap(playPause, "Pause in the full player")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        element("player_scrubber").coordinate(withNormalizedOffset: CGVector(dx: 0.001, dy: 0.5)).tap()
        let love = element("player_love_button")
        if love.waitForExistence(timeout: 10), love.label == "Add to Loved" { love.tap() }
        waitForStillScreen()

        notePlayerControls("in portrait")
        shot("player-portrait")
        turn(.landscapeLeft)
        notePlayerControls("in landscape")
        shot("player-landscape")
        report()
    }

    private func notePlayerControls(_ when: String) {
        let controls = [
            "player_close_button",
            "tablet_pane_text",
            "tablet_pane_queue",
            "tablet_pane_reciters",
            "player_follow_along_button",
            "player_display_options_button",
            "player_love_button",
            "player_options_button",
            "player_reciter_switcher_button",
            "player_scrubber",
            "player_seek_back_15",
            "player_prev_button",
            "player_play_pause_button",
            "player_next_button",
            "player_seek_forward_15",
            "player_speed_menu",
            "player_repeat_button",
            "player_sleep_timer_menu",
            "player_ambient_button",
        ]
        let window = app.windows.firstMatch.frame
        for identifier in controls {
            let control = element(identifier)
            guard control.waitForExistence(timeout: 5) else {
                findings.append("\(identifier) is missing \(when)")
                continue
            }
            note(window.insetBy(dx: -1, dy: -1).contains(control.frame), "\(identifier) leaves the window \(when): \(control.frame)")
            note(control.isHittable, "\(identifier) cannot be hit \(when)")
        }
        note(app.staticTexts["Al-Baqarah"].firstMatch.exists, "the surah's name is missing \(when)")
    }

    // MARK: - i) Pages

    func testI3_SidebarOpensAdhkar() throws {
        try begin("i-adhkar")
        // From another tab, the press also builds Home, whose stack must then still push the page.
        for tab in ["home", "collection"] {
            launch(["-BayaanStartTab", tab, "-BayaanLanguage", "en"])
            turn(.portrait)
            let adhkar = element("bayaan_tab_adhkar")
            see(adhkar, "Adhkar in the sidebar", timeout: 45)
            waitForStillScreen()
            adhkar.tap()
            note(element("adhkar_hub_scroll").waitForExistence(timeout: 20), "the sidebar did not open Adhkar from \(tab)")
            shot("from-\(tab)")
        }
        report()
    }

    func testI4_LinkOpensReciter() throws {
        try begin("i-link")
        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi/18", "-BayaanLanguage", "en"])
        turn(.portrait)
        see(element("reciter_detail_screen"), "the reciter's page after a link that starts the app", timeout: 45)
        shot("reciter")
    }

    /// Pages pushed by a tap inside a tab: each stack of the iPad has to open its own.
    func testI5_TabsOpenTheirPages() throws {
        try begin("i-pages")
        launch(["-BayaanStartTab", "adhkar", "-BayaanLanguage", "en"])
        note(element("adhkar_hub_scroll").waitForExistence(timeout: 45), "a start on Adhkar did not show its hub")
        shot("adhkar")

        launch(["-BayaanStartTab", "search", "-BayaanLanguage", "en"])
        let tile = element("explore_tile_all_surahs")
        see(tile, "Browse All Surahs in Search", timeout: 45)
        waitForStillScreen()
        tile.tap()
        note(element("browse_surahs_screen").waitForExistence(timeout: 20), "Search did not open Browse All Surahs")
        shot("search")

        launch(["-BayaanStartTab", "collection", "-BayaanLanguage", "en"])
        let bookmarks = element("collection_category_bookmarks")
        see(bookmarks, "Bookmarks in Collection", timeout: 45)
        waitForStillScreen()
        bookmarks.tap()
        note(
            element("collection_bookmarks_screen").waitForExistence(timeout: 20),
            "Collection did not open Bookmarks"
        )
        shot("collection")

        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        openFirstReciter()
        shot("home")
        report()
    }
}
