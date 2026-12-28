// @ai-generated
import UIKit
import XCTest

/// Ways into the player from outside, and a queue that has ended.
extension AppWalkListeningMoreUITests {
    private func closeFullPlayer() {
        tap(element("player_close_button"), "the button that closes the player")
        require(waitUntil(15) { !isFullPlayerOnShow }, "the full player to close")
        waitForStillScreen()
    }

    // MARK: - The queue has ended

    func testV_ReplayAfterTheQueueEnded() {
        flow = "mv"
        // Six surahs, the last of them short.
        openMishary(rewayah: "Kisa")
        let name = play(surah: 99)
        openPlayer()
        // Paused meanwhile, or a busy Mac finds the short surah over before the queue is cleared.
        tap(playPause, "Pause")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        // The other surahs of the page come next, as in RN.
        tap(element("player_queue_button"), "Queue in the player")
        tap(element("queue_clear_up_next"), "Clear Up Next")
        see(element("queue_nothing_next"), "an empty Up Next")
        tap(playPause, "Play")
        require(waitUntil(30) { playPause.label == "Pause" }, "\(name) to go on")
        for _ in 0..<3 {
            scrub(to: 0.95)
            if waitUntil(25, { playPause.label == "Play" }) { break }
        }
        require(playPause.label == "Play", "\(name) to end")
        shot("ended")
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

    // MARK: - Short swipes on the mini player

    /// iOS also calls a quick swipe of a few points a tap. It must not press what lies under it.
    func testX_ShortSwipesAreNoTaps() {
        flow = "mx"
        openMishary()
        play(surah: 2)
        waitForStillScreen()
        func flick(_ element: XCUIElement, by height: CGFloat) {
            let start = element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            start.press(
                forDuration: 0.02,
                thenDragTo: start.withOffset(CGVector(dx: 0, dy: height)),
                withVelocity: .fast,
                thenHoldForDuration: 0
            )
        }
        for round in 1...3 {
            flick(smallPlayerButton, by: -30)
            // It may open the player, as a swipe up does.
            let isOpen = waitUntil(3) { isFullPlayerOnShow }
            let label = isOpen ? playPause.label : smallPlayerButton.label
            note(label == "Pause", "flick \(round) up from Pause stopped the recitation; the button says \(label)")
            if isOpen {
                closeFullPlayer()
            }
            if smallPlayerButton.label == "Play" {
                smallPlayerButton.tap()
                waitUntil(10) { smallPlayerButton.label == "Pause" }
            }

            flick(smallPlayer, by: 30)
            let opened = waitUntil(3) { isFullPlayerOnShow }
            note(!opened, "pull \(round) down on the title opened the player")
            if opened { closeFullPlayer() }
            note(smallPlayerButton.label == "Pause", "pull \(round) down on the title stopped the recitation")
        }
        shot("after-the-swipes")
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
            openWhileRunning("bayaan://player")
            require(waitUntil(15) { playPause.exists && playPause.isHittable }, "the full player after the \(time) link")
            shot("over-settings-\(time)")
            closeFullPlayer()
            note(element("settings_root_view").isHittable, "Settings is not back after the \(time) link")
        }

        openReader(page: 3)
        openWhileRunning("bayaan://player")
        require(waitUntil(15) { playPause.exists && playPause.isHittable }, "the full player over the reader")
        shot("over-the-reader")
        closeFullPlayer()
        seeReader(page: 3)
        shot("reader-again")
        report()
    }
}
