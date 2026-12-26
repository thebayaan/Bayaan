// @ai-generated
import XCTest

/// How often a tap on the mini player is lost, and what the app then knows about it (`mini-player.log`).
@MainActor
final class AppWalkTapUITests: AppWalkCase {
    private enum Start: CaseIterable { case home, reader, scrolled }

    private func countTaps(rounds: Int) {
        flow = "tap"
        executionTimeAllowance = 660
        openMishary()
        play(surah: 2)
        var lost = 0
        for round in 1...rounds {
            let start = Start.allCases[round % Start.allCases.count]
            let shared = ["-BayaanLanguage", "en", "-BayaanMiniPlayerCountsHidden"]
            launch((start == .reader ? ["-BayaanStartMushafPage", "3"] : ["-BayaanStartTab", "home"]) + shared)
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
            smallPlayerButton.tap()
            let acted = waitUntil(8) { smallPlayerButton.label == "Pause" }
            if !acted { lost += 1 }
            print("by hand: tap \(round) after \(start) \(acted ? "acted" : "was LOST")")

            // A tab must never open the player.
            if start != .scrolled {
                openTab("Collection")
                note(!waitUntil(2) { playPause.exists }, "round \(round): a tap on a tab opened the player")
                note(smallPlayerButton.label == (acted ? "Pause" : "Play"), "round \(round): a tap on a tab changed the recitation")
            }
        }
        print("by hand: \(lost) of \(rounds) taps lost")
        report()
    }

    func testA_Taps() { countTaps(rounds: 15) }
    func testB_MoreTaps() { countTaps(rounds: 15) }
}
