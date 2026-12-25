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

    func testA_QueuePane() throws {
        try begin("mpa")
        openMishary()
        showShortSurahs()
        play(surah: 114)
        openPlayer()
        // The short surah would end meanwhile and move the rows.
        tap(playPause, "Pause")
        tap(element("tablet_pane_queue"), "the Queue pane")
        require(waitUntil(15) { upNext().count > 4 }, "surahs up next, not \(upNext())")
        let names = Array(upNext().prefix(4))
        chooseInQueue("Remove", row: 1)
        require(waitUntil(15) { Array(upNext().prefix(3)) == [names[0], names[2], names[3]] }, "\(names[1]) to leave the queue, not \(upNext().prefix(4))")

        let rows = app.buttons.matching(NSPredicate(format: "identifier MATCHES 'queue_row_[0-9]+'"))
        rows.element(boundBy: 2).press(
            forDuration: 1.2,
            thenDragTo: rows.element(boundBy: 0),
            withVelocity: .slow,
            thenHoldForDuration: 0.5
        )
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
