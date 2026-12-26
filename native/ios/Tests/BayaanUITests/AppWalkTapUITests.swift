// @ai-generated
import XCTest

/// Taps and swipes on the mini player right after a start, each after a start of its own: the first touch can
/// bring back views that iOS had taken out of the window (`mini-player.log` says where they were).
@MainActor
final class AppWalkTapUITests: AppWalkCase {
    private enum Start: CaseIterable { case home, reader, scrolled }
    private enum Touch: String, CaseIterable { case play = "tap on Play", title = "tap on the title", swipe = "swipe up" }

    /// Every touch from every place, `times` times.
    private func touchAfterStarts(times: Int, touches: [Touch], arguments: [String] = [], mustWork: Bool) {
        flow = "tap"
        executionTimeAllowance = 660
        openMishary()
        play(surah: 2)
        var tried: [Touch: Int] = [:], worked: [Touch: Int] = [:]
        for round in 0..<(times * touches.count * Start.allCases.count) {
            let touch = touches[round % touches.count]
            let start = Start.allCases[(round / touches.count) % Start.allCases.count]
            open(start, arguments)
            let name = "\(touch.rawValue) after \(start)"
            let window = app.windows.firstMatch.frame
            for element in [smallPlayer, smallPlayerButton] {
                note(window.contains(element.frame) && element.isHittable, "\(name): \(element.label) is at \(element.frame)")
            }
            if round == 0 { shot("bar") }

            var acted: Bool
            switch touch {
            case .play:
                smallPlayerButton.tap()
                acted = waitUntil(8) { smallPlayerButton.label == "Pause" }
                // Twice would pause it again.
                note(!acted || !waitUntil(2) { smallPlayerButton.label == "Play" }, "\(name): played and paused")
            case .title:
                smallPlayer.tap()
                acted = waitUntil(8) { playPause.exists }
                note(!acted || playPause.label == "Play", "\(name): started the recitation")
            case .swipe:
                let finger = smallPlayer.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                finger.press(forDuration: 0.05, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: -420)))
                acted = waitUntil(8) { playPause.exists }
                note(!acted || playPause.label == "Play", "\(name): started the recitation")
            }
            tried[touch, default: 0] += 1
            if acted { worked[touch, default: 0] += 1 }
            print("by hand: \(name) \(acted ? "acted" : "was LOST")")

            // A tab must never open the player.
            if touch == .play, start != .scrolled {
                openTab("Collection")
                note(!waitUntil(2) { playPause.exists }, "\(name): a tap on a tab opened the player")
                note(smallPlayerButton.label == (acted ? "Pause" : "Play"), "\(name): a tap on a tab changed the recitation")
            }
        }
        for touch in touches {
            let line = "\(touch.rawValue): \(worked[touch] ?? 0) of \(tried[touch] ?? 0) acted"
            print("by hand: \(line) \(arguments)")
            if mustWork { note(worked[touch] == tried[touch], line) }
        }
        report()
    }

    private func open(_ start: Start, _ arguments: [String]) {
        launch(
            (start == .reader ? ["-BayaanStartMushafPage", "3"] : ["-BayaanStartTab", "home"])
                + ["-BayaanLanguage", "en"] + arguments
        )
        if start == .reader {
            seeReader(page: 3)
            leaveReader()
        }
        require(waitUntil(30) { smallPlayerButton.exists }, "the mini player")
        if start == .scrolled {
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            waitForStillScreen()
        }
    }

    func testA_AsShipped() { touchAfterStarts(times: 2, touches: Touch.allCases, mustWork: false) }

    // The buttons alone, with the bar a moment after the first picture.
    func testB_BarAfter100ms() { touchAfterStarts(times: 3, touches: [.play, .swipe], arguments: late(100), mustWork: false) }
    func testC_BarAfter600ms() { touchAfterStarts(times: 3, touches: [.play, .swipe], arguments: late(600), mustWork: false) }

    private func late(_ milliseconds: Int) -> [String] {
        ["-BayaanMiniPlayerWithoutRescue", "-BayaanMiniPlayerBarDelayMs", "\(milliseconds)"]
    }

    /// Films two starts, to see whether the bar flickers or moves the page (`film-….mp4`).
    func testD_FilmsOfAStart() {
        flow = "tap-start"
        openMishary()
        play(surah: 2)
        for (name, arguments) in [("shipped", []), ("late", ["-BayaanMiniPlayerBarDelayMs", "600"])] {
            app.terminate()
            note(askScript("film-\(name)"), "no film of the start \(name)")
            launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"] + arguments)
            waitUntil(12) { false }
            shot(name)
        }
        report()
    }
}
