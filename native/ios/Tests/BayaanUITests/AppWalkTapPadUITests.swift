// @ai-generated
import UIKit
import XCTest

/// Whether a row of the queue can still be dragged after another was removed.
@MainActor
final class AppWalkTapPadUITests: AppWalkCase {
    func testA_DragBeforeAndAfterARemoval() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "For an iPad")
        flow = "tapp"
        executionTimeAllowance = 660
        openMishary()
        showShortSurahs()
        play(surah: 114)
        openPlayer()
        tap(playPause, "Pause")
        tap(element("tablet_pane_queue"), "the Queue pane")
        require(waitUntil(15) { upNext().count > 6 }, "surahs up next, not \(upNext())")
        func drag(_ when: String) {
            let names = Array(upNext().prefix(4))
            dragToTopOfQueue(row: 2)
            let moved = waitUntil(10) { upNext().first == names[2] }
            print("by hand: drag \(when) \(moved ? "moved the row" : "did NOT move the row")")
            shot(when.replacingOccurrences(of: " ", with: "-"))
        }
        for round in 1...2 { drag("before a removal \(round)") }
        chooseInQueue("Remove", row: 1)
        waitForStillScreen()
        for round in 1...3 { drag("after a removal \(round)") }
        tap(element("player_close_button"), "the button that closes the player")
        openPlayer()
        tap(element("tablet_pane_queue"), "the Queue pane")
        drag("after opening again")
    }
}
