// @ai-generated
import UIKit
import XCTest

/// The Queue and Reciters panes of the full player on an iPad.
@MainActor
final class AppWalkListeningMorePadUITests: AppWalkCase {
    private func begin(_ name: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "For an iPad")
        flow = name
        XCUIDevice.shared.orientation = .portrait
    }

    override func endFlow() {
        super.endFlow()
        XCUIDevice.shared.orientation = .portrait
    }

    /// Plays a surah of Mishary Alafasi, pauses it and opens the Queue pane.
    private func openQueuePane(surah number: Int) {
        openMishary()
        showShortSurahs()
        play(surah: number)
        openPlayer()
        // The short surah would end meanwhile and move the rows.
        tap(playPause, "Pause")
        tap(element("tablet_pane_queue"), "the Queue pane")
        require(waitUntil(15) { upNext().count > 4 }, "surahs up next, not \(upNext())")
    }

    /// On GitHub's runners the first drag that a booted iPad simulator is asked for has mostly lifted the row
    /// without following the finger, while later drags, and the first drag of the app started anew, moved theirs.
    /// That points to the simulator without proving it. So one drag comes ahead of the flow, which starts the app
    /// again: the drag that the flow checks is still the first that its app is given. The line says what the
    /// simulator's first one did.
    private func spendTheSimulatorsFirstDrag() {
        openQueuePane(surah: 112)
        let third = upNext()[2]
        dragToTopOfQueue(row: 2)
        let moved = waitUntil(10) { upNext().first == third }
        print("by hand: the simulator's first drag \(moved ? "moved the row" : "did NOT move the row")")
        waitForStillScreen()
    }

    func testA_QueuePane() throws {
        try begin("mpa")
        // The queue is opened twice.
        executionTimeAllowance = 660
        spendTheSimulatorsFirstDrag()
        openQueuePane(surah: 114)
        let names = Array(upNext().prefix(4))
        chooseInQueue("Remove", row: 1)
        require(waitUntil(15) { Array(upNext().prefix(3)) == [names[0], names[2], names[3]] }, "\(names[1]) to leave the queue, not \(upNext().prefix(4))")

        let rows = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'queue_row_[0-9]+'"))
        dragToTopOfQueue(row: 2)
        note(waitUntil(10) { upNext().first == names[3] }, "dragging \(names[3]) to the top gave \(upNext().prefix(3))")
        shot("moved")

        let target = upNext()[1]
        rows.element(boundBy: 1).tap()
        let current = element("queue_now_playing_row")
        require(waitUntil(30) { current.label.contains(target) }, "\(target) after a tap on it, not \(current.label)")
        requirePlaying("after the jump")
        // Played comes last, below more than a hundred rows.
        tap(element("queue_clear_up_next"), "Clear Up Next")
        tap(element("queue_played_disclosure"), "Played")
        shot("played")
        report()
    }

    func testB_RecitersPane() throws {
        try begin("mpb")
        openMishary()
        play(surah: 2)
        openPlayer()
        tap(element("tablet_pane_reciters"), "the Reciters pane")
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "An-Nisa")).firstMatch
        scrollTo(row, "An-Nisa in the Reciters pane", bottomMargin: 60)
        row.tap()
        let now = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "An-Nisa")).firstMatch
        require(now.waitForExistence(timeout: 20), "An-Nisa in the player")
        requirePlaying("after the choice")
        tap(element("player_close_button"), "the button that closes the player")
        require(waitUntil(20) { smallPlayer.exists && smallPlayer.label.contains("An-Nisa") }, "An-Nisa in the sidebar, not \(smallPlayer.label)")
        shot("an-nisa")
    }
}
