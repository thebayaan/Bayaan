// @ai-generated
import UIKit
import XCTest

/// Ways into the player and the uploads from outside, and a queue that has ended.
extension AppWalkListeningMoreUITests {
    private func closeFullPlayer() {
        tap(element("player_close_button"), "the button that closes the player")
        require(waitUntil(15) { !playPause.exists || !playPause.isHittable }, "the full player to close")
        waitForStillScreen()
    }

    // MARK: - Two files from the Files app

    func testU_TwoFilesSharedIntoTheApp() throws {
        flow = "mu"
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        see(element("home_scroll_view"), "Home", timeout: 30)
        // So that the share starts the app, whose Collection tab nobody has opened then.
        app.terminate()

        let files = XCUIApplication(bundleIdentifier: "com.apple.DocumentsApp")
        files.launch()
        func named(_ name: String) -> XCUIElement {
            files.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
        }
        func press(_ names: String...) -> Bool {
            let match = files.buttons.matching(NSPredicate(format: "label IN %@ OR identifier IN %@", names, names)).firstMatch
            guard match.waitForExistence(timeout: 8), match.isHittable else { return false }
            match.tap()
            return true
        }
        if !named("walk-short").waitForExistence(timeout: 8) {
            _ = press("Browse")
            if !named("walk-short").waitForExistence(timeout: 5), named("On My iPhone").exists { named("On My iPhone").tap() }
        }
        guard named("walk-short").waitForExistence(timeout: 10) else { return try leaveFilesAlone(files, "the recordings") }
        if !press("Select") {
            guard press("More", "More options", "ellipsis"), press("Select") else {
                return try leaveFilesAlone(files, "Select")
            }
        }
        named("walk-short").tap()
        named("walk-long").tap()
        shot("two-selected")
        guard press("Share") else { return try leaveFilesAlone(files, "Share") }
        let bayaan = files.descendants(matching: .any).matching(
            NSPredicate(format: "label == 'Bayaan' AND elementType IN %@", [
                XCUIElement.ElementType.cell.rawValue, XCUIElement.ElementType.button.rawValue,
                XCUIElement.ElementType.icon.rawValue,
            ])
        ).firstMatch
        guard bayaan.waitForExistence(timeout: 15) else { return try leaveFilesAlone(files, "Bayaan in the share sheet") }
        shot("share-sheet")
        bayaan.tap()

        require(app.wait(for: .runningForeground, timeout: 30), "Bayaan to open after the share")
        for name in ["walk-short", "walk-long"] {
            see(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch, "\(name) in Uploads", timeout: 30)
        }
        waitForStillScreen()
        shot("uploads")
        tap(button("Back"), "Back on Uploads")
        see(element("collection_root_screen"), "Collection's first page after Back")
        shot("collection")
    }

    /// What the simulator's Files app does not offer is for a person to try.
    private func leaveFilesAlone(_ files: XCUIApplication, _ missing: String) throws {
        shot("files-without-\(missing.replacingOccurrences(of: " ", with: "-"))")
        files.terminate()
        print("by hand: the Files app of the simulator did not show \(missing); share two recordings into Bayaan while "
            + "it is closed, see both in Uploads, and go Back to Collection")
        throw XCTSkip("The Files app did not show \(missing)")
    }

    // MARK: - The queue has ended

    func testV_ReplayAfterTheQueueEnded() {
        flow = "mv"
        // Six surahs, the last of them short.
        openMishary(rewayah: "Kisa")
        let name = play(surah: 99)
        openPlayer()
        for _ in 0..<3 {
            scrub(to: 0.95)
            if waitUntil(25, { playPause.label == "Play" }) { break }
        }
        require(playPause.label == "Play", "\(name) to end")
        shot("ended")
        tap(element("player_queue_button"), "Queue in the player")
        let row = element("queue_now_playing_row")
        see(row, "the row of what is playing")
        require(row.label.contains(name), "\(name) still in the row, not '\(row.label)'")
        waitForStillScreen()
        row.tap()
        requirePlaying("again after a tap on its row in the queue")
        let position = elapsedSeconds() ?? -1
        note((0...25).contains(position), "\(name) went on at \(position) s instead of starting again")
        shot("plays-again")
        report()
    }

    // MARK: - bayaan://player

    func testW_LinkToThePlayer() {
        flow = "mw"
        openMishary()
        let name = play(surah: 2)

        launch(["-BayaanOpenURL", "bayaan://player", "-BayaanLanguage", "en"])
        require(waitUntil(30) { playPause.exists && playPause.isHittable }, "the full player after a start by the link")
        note(element("player_surah_name").label.contains(name), "the player shows \(element("player_surah_name").label), not \(name)")
        shot("cold")
        closeFullPlayer()

        openTab("Settings")
        see(element("settings_root_view"), "Settings")
        // Twice: once the second link found the player still marked as open.
        for time in ["first", "second"] {
            openInRunningApp("bayaan://player")
            require(waitUntil(15) { playPause.exists && playPause.isHittable }, "the full player after the \(time) link")
            shot("over-settings-\(time)")
            closeFullPlayer()
            note(element("settings_root_view").isHittable, "Settings is not back after the \(time) link")
        }

        openReader(page: 3)
        openInRunningApp("bayaan://player")
        require(waitUntil(15) { playPause.exists && playPause.isHittable }, "the full player over the reader")
        shot("over-the-reader")
        closeFullPlayer()
        seeReader(page: 3)
        shot("reader-again")
        report()
    }
}
