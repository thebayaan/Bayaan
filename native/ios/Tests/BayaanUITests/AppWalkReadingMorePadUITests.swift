// @ai-generated
import UIKit
import XCTest

/// Keys of a keyboard while a verse sheet lies over the reader or the player of an iPad.
@MainActor
final class AppWalkReadingMorePadUITests: AppWalkReadingCase {
    private func begin(_ name: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "For an iPad")
        flow = name
        XCUIDevice.shared.orientation = .portrait
    }

    private func pressKeys() {
        app.typeKey(.leftArrow, modifierFlags: [])
        app.typeKey(.space, modifierFlags: [])
        app.typeKey(.leftArrow, modifierFlags: [])
        waitForStillScreen()
    }

    func testA_KeysOverTheReader() throws {
        try begin("mpa")
        start(page: 50)
        turn(.portrait)
        resetReader()
        // Without a sheet the same key turns the page, so the keys do arrive.
        app.typeKey(.leftArrow, modifierFlags: [])
        notePage(51, "after the left arrow")
        _ = longPressVerse(atHeight: 0.5)
        let page = readerTitleText
        pressKeys()
        note(readerTitleText == page, "keys over the verse sheet turned the reader from '\(page)' to '\(readerTitleText)'")
        note(element("verse_action_bookmark").exists, "the keys closed the verse sheet")
        shot("sheet-after-keys")
        report()
    }

    func testB_KeysOverThePlayer() throws {
        try begin("mpb")
        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi/67", "-BayaanLanguage", "en"])
        turn(.portrait)
        let docked = element("tablet_docked_expand_button")
        require(waitUntil(30) { docked.exists && docked.label.hasPrefix("Al-Mulk") }, "Al-Mulk in the sidebar's player")
        tap(docked, "the sidebar's player")
        let toggle = element("player_play_pause_button")
        see(toggle, "the full player", timeout: 30)
        note(waitUntil(60) { toggle.label.hasPrefix("Pause") }, "the surah does not play: '\(toggle.label)'")
        let verse = element("player_verse_row_67_1")
        see(verse, "67:1 in the player's text", timeout: 30)
        verse.press(forDuration: 0.9)
        see(element("verse_action_bookmark"), "the verse sheet over the player")
        app.typeKey(.space, modifierFlags: [])
        waitForStillScreen()
        note(element("verse_action_bookmark").exists, "Space closed the verse sheet")
        // Play and pause belong to the whole app, so a sheet never takes Space from them (`keyCommands.ts`).
        note(waitUntil(10) { toggle.label.hasPrefix("Play") }, "Space over the verse sheet does not pause the player: '\(toggle.label)'")
        shot("sheet-after-space")
        report()
    }

    func testC_ScrollingListKeepsItsPlace() throws {
        try begin("mpc")
        start(page: 50)
        turn(.portrait)
        resetReader()
        openSettings()
        choose("settings_view_list")
        choose("settings_scroll_vertical")
        closeSettings()
        restart()
        waitForStillScreen()
        noteTopOfPage50("on the iPad after a restart")
        shot("restarted")
        resetReader()
        report()
    }
}
