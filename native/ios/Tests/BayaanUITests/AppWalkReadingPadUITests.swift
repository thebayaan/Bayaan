// @ai-generated
import UIKit
import XCTest

/// Uses the reader on an iPad on its side: two pages in every font, and turning the iPad while a sheet
/// is open and while verses play.
@MainActor
final class AppWalkReadingPadUITests: AppWalkReadingCase {
    private func begin(_ name: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "For an iPad")
        flow = name
        XCUIDevice.shared.orientation = .portrait
    }

    override func endFlow() {
        super.endFlow()
        XCUIDevice.shared.orientation = .portrait
    }

    // MARK: - a) Two pages

    func testA_TwoPagesInEveryFont() throws {
        try begin("rpa")
        executionTimeAllowance = 600
        start(page: 50)
        turn(.portrait)
        resetReader()
        turn(.landscapeLeft)
        for format in ["dk_v1", "dk_v2", "dk_indopak", "qcf_v2"] {
            choosing("settings_format_\(format)")
            note(element("mushaf_dual_spread").waitForExistence(timeout: 20), "\(format) does not show two pages")
            pageShot("\(format)-spread")
            let before = readerTitleText
            app.swipeRight()
            note(waitUntil(15) { readerTitleText != before }, "\(format): a swipe does not turn the two pages from '\(before)'")
            pageShot("\(format)-spread-turned")
            app.swipeLeft()
        }
        choosing("settings_format_dk_v1")
        turn(.portrait)
        pageShot("portrait-again")
        report()
    }

    // MARK: - b) Turning with a sheet open

    func testB_TurnsWithASheetOpen() throws {
        try begin("rpb")
        start(page: 50)
        turn(.portrait)
        resetReader()
        longPressVerse(atHeight: 0.4)
        shot("sheet-portrait")
        turn(.landscapeLeft)
        note(element("verse_action_bookmark").exists, "the verse sheet closes when the iPad turns")
        shot("sheet-landscape")
        dismissVerseSheet()
        pageShot("page-after-sheet")

        openSettings()
        shot("settings-landscape")
        turn(.portrait)
        shot("settings-turned")
        closeSettings()
        pageShot("page-after-settings")
        report()
    }

    // MARK: - c) Turning while verses play

    func testC_TurnsWhilePlaying() throws {
        try begin("rpc")
        start(page: 50)
        turn(.portrait)
        resetReader()
        tap(element("mushaf_toolbar_play"), "Play in the reader's toolbar")
        tap(element("mushaf_audio_options_play_page"), "Play of the Playback Settings")
        note(waitUntil(60) { !recitedVerse().isEmpty }, "no verse is recited")
        pageShot("playing-portrait")
        turn(.landscapeLeft)
        note(waitUntil(20) { !recitedVerse().isEmpty }, "the recitation ends when the iPad turns")
        pageShot("playing-landscape")
        let verse = recitedVerse()
        note(waitUntil(90) { !recitedVerse().isEmpty && recitedVerse() != verse }, "the recitation stays at \(verse) after the turn")
        pageShot("moved-on-landscape")
        turn(.portrait)
        pageShot("playing-portrait-again")
        stopReciting()
        report()
    }

    // MARK: - d) List

    func testD_ListInLandscape() throws {
        try begin("rpd")
        start(page: 50)
        turn(.portrait)
        resetReader()
        choosing("settings_view_list")
        waitForStillScreen()
        shot("list-portrait")
        turn(.landscapeLeft)
        note(app.staticTexts.matching(arabicText).firstMatch.exists, "the list has no Arabic text in landscape")
        shot("list-landscape")
        choosing("settings_scroll_vertical")
        restart()
        turn(.landscapeLeft)
        waitForStillScreen()
        // The verses keep to a column in the middle, also after the jump to the kept page.
        let edge = element(identifierStartsWith: "reading_list_badge_").frame.minX
        note(edge > 100, "the scrolling list starts at \(edge), at the side of the iPad")
        noteTopOfPage50("on the iPad after a restart")
        shot("scrolling-list-after-restart")
        choosing("settings_scroll_horizontal")
        choosing("settings_view_classic")
        pageShot("page-landscape")
        report()
    }
}
