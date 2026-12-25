// @ai-generated
import UIKit
import XCTest

/// Listening on an iPad: the player in the sidebar, and the full player's panes while it turns.
@MainActor
final class AppWalkListeningPadUITests: AppWalkCase {
    private func begin(_ name: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "For an iPad")
        flow = name
        XCUIDevice.shared.orientation = .portrait
    }

    override func endFlow() {
        super.endFlow()
        XCUIDevice.shared.orientation = .portrait
    }

    func testA_DockedPlayer() throws {
        try begin("lpa")
        openMishary()
        let name = play(surah: 2)
        shot("docked")
        tap(smallPlayerButton, "Pause in the sidebar")
        require(waitUntil(15) { smallPlayerButton.label == "Play" }, "the sidebar's player to be paused")
        for tab in ["surahs", "collection", "settings", "home"] {
            tap(element("bayaan_tab_\(tab)"), "\(tab) in the sidebar")
            note(waitUntil(10) { smallPlayer.exists && smallPlayer.label.hasPrefix(name) }, "no player in the sidebar on \(tab)")
        }
        turn(.landscapeLeft)
        note(smallPlayer.exists && smallPlayer.isHittable, "the sidebar's player cannot be reached in landscape")
        shot("docked-landscape")
        tap(smallPlayerButton, "Play in the sidebar")
        require(waitUntil(45) { smallPlayerButton.label == "Pause" }, "the sidebar's player to go on")
        report()
    }

    func testB_PlayerTurnsWhilePlaying() throws {
        try begin("lpb")
        openMishary()
        play(surah: 2)
        openPlayer()
        requirePlaying("in portrait")
        for pane in ["queue", "reciters", "text"] {
            let button = element("tablet_pane_\(pane)")
            tap(button, "the pane \(pane)")
            note(waitUntil(5) { button.isSelected }, "the pane \(pane) is not selected in portrait")
            shot("\(pane)-portrait")
        }
        let before = elapsedSeconds() ?? 0
        turn(.landscapeLeft)
        note((elapsedSeconds() ?? 0) >= before, "the time went back from \(before) to \(elapsedSeconds() ?? -1) in the turn")
        requirePlaying("in landscape")
        note(element("tablet_pane_text").isSelected, "the turn changed the pane")
        for pane in ["queue", "reciters", "text"] {
            tap(element("tablet_pane_\(pane)"), "the pane \(pane) in landscape")
            shot("\(pane)-landscape")
        }
        turn(.portrait)
        requirePlaying("back in portrait")
        tap(element("player_close_button"), "the button that closes the player")
        note(waitUntil(10) { smallPlayer.isHittable }, "the sidebar's player cannot be reached after closing")
        report()
    }

    func testC_QueueAndRepeat() throws {
        try begin("lpc")
        openMishary()
        showShortSurahs()
        play(surah: 112)
        openPlayer()
        tap(element("tablet_pane_queue"), "the Queue pane")
        require(waitUntil(15) { upNext().count > 2 }, "surahs up next, not \(upNext())")
        let names = upNext()
        chooseInQueue("Play Next", row: 2)
        require(waitUntil(15) { upNext().first == names[2] }, "\(names[2]) next, not \(upNext())")
        tap(element("queue_clear_up_next"), "Clear Up Next")
        see(element("queue_nothing_next"), "an empty Up Next")
        shot("cleared")
        let mode = element("player_repeat_button")
        note(mode.isHittable, "the repeat button cannot be hit")
        shot("end")
        report()
    }

    func testD_LinksThatPlay() throws {
        try begin("lpd")
        walkColdLinks()
    }
}
