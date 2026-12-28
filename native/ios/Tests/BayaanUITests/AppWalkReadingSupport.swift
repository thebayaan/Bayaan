// @ai-generated
import UIKit
import XCTest

/// What the walks through the reader share: the Mushaf settings, the verse sheet, and checks of the
/// drawn text itself. It has no tests of its own.
///
/// What a flow finds wrong is noted and reported at its end, so that every picture is taken. The
/// pictures are to be looked at: letters that join wrongly pass every check here.
@MainActor
class AppWalkReadingCase: AppWalkCase {
    // MARK: - Reader

    func start(page: Int) {
        launch(["-BayaanStartMushafPage", "\(page)", "-BayaanLanguage", "en"])
        see(readerTitle, "the reader's header", timeout: 60)
        notePage(page, "after the start")
    }

    /// Leaves the app as a person does, ends it, and starts it without naming a page.
    func restart() {
        XCUIDevice.shared.press(.home)
        // A loaded runner can show the Home screen and go on saying for over 20 s that the app is in front.
        require(waitUntil(60) { app.state != .runningForeground }, "the app to leave the screen")
        app.terminate()
        launch(["-BayaanSkipWhatsNew", "-BayaanLanguage", "en"])
        see(readerTitle, "the reader again after a restart", timeout: 60)
    }

    func pageTitle(_ page: Int) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Page \(page) · Juz ")).firstMatch
    }

    func notePage(_ page: Int, _ when: String) {
        note(pageTitle(page).waitForExistence(timeout: 20), "\(when) the reader is not on page \(page): '\(readerTitleText)'")
    }

    func turn(to page: Int) {
        app.swipeRight()
        notePage(page, "after a turn")
    }

    /// A picture of a drawn page, with a check that it has text and that no line runs off the screen.
    func pageShot(_ name: String) {
        // A page of the printed mushaf downloads its font first, and a spinner turns meanwhile.
        _ = waitUntil(60) { pageInk().share > 0.01 }
        waitForStillScreen()
        shot(name)
        let ink = pageInk()
        note(ink.share > 0.01, "\(name): the page looks empty")
        note(ink.share < 0.6, "\(name): the page looks filled in")
        note(ink.atEdges < 3, "\(name): text touches the side of the screen on \(ink.atEdges) rows")
    }

    /// `share` is the part of the page's middle that differs from the paper; `atEdges` counts the rows
    /// with something drawn on the outermost points of the screen.
    func pageInk() -> (share: Double, atEdges: Int) {
        // Drawn upright first: the picture of a turned phone carries its rotation beside the pixels.
        let raw = XCUIScreen.main.screenshot().image
        let upright = UIGraphicsImageRenderer(size: raw.size).image { _ in raw.draw(at: .zero) }
        guard let image = upright.cgImage else { return (0, 0) }
        let turned = image.width > image.height
        let width = turned ? 1200 : 600
        let height = width * image.height / max(image.width, 1)
        var pixels = [UInt8](repeating: 0, count: width * height)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var tones = [Int](repeating: 0, count: 256)
        for value in pixels { tones[Int(value)] += 1 }
        let paper = tones.indices.max { tones[$0] < tones[$1] } ?? 255
        func isInk(_ x: Int, _ y: Int) -> Bool { abs(Int(pixels[y * width + x]) - paper) > 70 }

        var inked = 0
        var total = 0
        var rowsAtEdges = 0
        for y in (height / 5)..<(height * 4 / 5) {
            for x in (width / 10)..<(width * 9 / 10) {
                total += 1
                if isInk(x, y) { inked += 1 }
            }
            if [0, 1, width - 2, width - 1].contains(where: { isInk($0, y) }) { rowsAtEdges += 1 }
        }
        return (Double(inked) / Double(max(total, 1)), rowsAtEdges)
    }

    // MARK: - Mushaf settings

    func openSettings() {
        // A swipe that turns the page puts the toolbar away, and a tap on the page brings it back.
        if !button("Mushaf settings").waitForExistence(timeout: 5) {
            // Beside the middle: the gap between two facing pages takes no tap, as in the React Native app.
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
        }
        tap(button("Mushaf settings"), "the Mushaf settings button", timeout: 30)
        see(element("settings_view_classic"), "the Mushaf settings")
    }

    func closeSettings() {
        let list = element("settings_view_classic")
        let handle = element("mushaf_settings_done")
        for _ in 0..<3 where list.exists {
            if handle.exists {
                handle.tap()
            } else {
                // On an iPad the settings are a popover, which has no handle.
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.06, dy: 0.6)).tap()
            }
            _ = waitUntil(5) { !list.exists }
        }
        gone(list, "the Mushaf settings to close")
    }

    /// Where across the settings, from 0 to 1, the finger that scrolls them goes.
    var settingsDragAcross: CGFloat { 0.5 }

    /// Scrolls the Mushaf settings, a sheet or a popover, until the element can be pressed.
    func bring(_ element: XCUIElement, _ what: String, file: StaticString = #filePath, line: UInt = #line) {
        let scroll = app.scrollViews["mushaf_settings_scroll"]
        see(element, what, file: file, line: line)
        for _ in 0..<16 {
            let window = app.windows.firstMatch.frame
            let shown = scroll.frame.intersection(window)
            let middle = element.frame.midY
            if middle > shown.minY + 30, middle < shown.maxY - 60 { return }
            let down = middle >= shown.maxY - 60
            let start = scroll.coordinate(withNormalizedOffset: CGVector(dx: settingsDragAcross, dy: down ? 0.75 : 0.3))
            let end = scroll.coordinate(withNormalizedOffset: CGVector(dx: settingsDragAcross, dy: down ? 0.3 : 0.75))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.15)
        }
        require(false, "\(what) on the screen after scrolling", file: file, line: line)
    }

    /// Picks a row of the open Mushaf settings that shows itself as selected.
    func choose(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) {
        let row = element(identifier)
        bring(row, identifier, file: file, line: line)
        if !row.isSelected { tap(row, identifier, file: file, line: line) }
        require(waitUntil(10) { row.isSelected }, "\(identifier) to be selected", file: file, line: line)
    }

    /// Changes one setting with the settings opened and closed around it.
    func choosing(_ identifiers: String...) {
        openSettings()
        identifiers.forEach { choose($0) }
        closeSettings()
    }

    /// Turns a switch, or the Tajweed pill, of the open Mushaf settings on or off.
    func set(_ identifier: String, on: Bool, file: StaticString = #filePath, line: UInt = #line) {
        let control = element(identifier)
        bring(control, identifier, file: file, line: line)
        func isOn() -> Bool { ["1", "ON"].contains(control.value as? String ?? "") }
        for offset in [0.5, 0.85] where isOn() != on {
            control.coordinate(withNormalizedOffset: CGVector(dx: offset, dy: 0.5)).pressSwitch()
            _ = waitUntil(4) { isOn() == on }
        }
        require(isOn() == on, "\(identifier) to be \(on ? "on" : "off")", file: file, line: line)
    }

    /// The reader as a new install has it, except for its page.
    func resetReader() {
        let isHafs = readerTitleText.hasSuffix("Hafs")
        openSettings()
        choose("settings_view_classic")
        choose("settings_scroll_horizontal")
        if !isHafs { pickRewayah("hafs") }
        choose("settings_format_dk_v1")
        set("settings_tajweed_toggle", on: false)
        closeSettings()
    }

    /// With the Mushaf settings open.
    func pickRewayah(_ rewayah: String) {
        let row = element("settings_rewayah_\(rewayah)")
        if !row.exists {
            let list = element("settings_rewayah_accordion")
            bring(list, "the list of rewayat")
            list.tap()
        }
        bring(row, "the rewayah \(rewayah)")
        row.tap()
    }

    /// The scrolling list opens on the first verse of its page: Al Imran starts on page 50.
    func noteTopOfPage50(_ when: String) {
        let first = element("reading_list_badge_3:1")
        let height = app.windows.firstMatch.frame.height
        guard first.waitForExistence(timeout: 10) else { return note(false, "\(when) 3:1 is not in the list") }
        // The list puts the row in its place after it has made it, which takes a busy Mac a while.
        var top: CGFloat = 0
        _ = waitUntil(20) {
            top = (try? first.snapshot())?.frame.minY ?? -1
            return top > 0 && top < height * 0.45
        }
        note(top > 0 && top < height * 0.45, "\(when) 3:1 lies at \(Int(top)) of \(Int(height)), not at the top")
    }

    // MARK: - Verse sheet

    var arabicText: NSPredicate { NSPredicate(format: "label MATCHES %@", "(?s).*[\\u0621-\\u064A]{2}.*") }

    /// The menu of a verse, from its row in the list.
    func openVerseInList(_ verse: String) {
        let options = element("reading_list_options_\(verse)")
        scrollTo(options, "the options of \(verse) in the list", from: 0.6, to: 0.4)
        options.tap()
        see(element("verse_action_bookmark"), "the sheet of \(verse)")
    }

    /// Opens a page of the verse sheet, checks and pictures it, and goes back.
    func versePage(_ row: String, _ name: String, check: () -> Void) {
        let entry = element("verse_action_\(row)")
        guard entry.waitForExistence(timeout: 10) else {
            note(false, "the verse sheet has no \(name)")
            return
        }
        for _ in 0..<4 where !entry.isHittable { app.scrollViews["verse_actions_hub"].firstMatch.swipeUp() }
        entry.tap()
        let back = element("verse_actions_back")
        see(back, "the page \(name)")
        waitForStillScreen()
        shot(name)
        check()
        back.tap()
        see(element("verse_action_bookmark"), "the verse sheet again after \(name)")
    }

    func longestText() -> String {
        app.staticTexts.allElementsBoundByIndex.map(\.label).max { $0.count < $1.count } ?? ""
    }

    func hasText(_ pattern: String) -> Bool {
        app.staticTexts.matching(NSPredicate(format: "label MATCHES[c] %@", pattern)).firstMatch.waitForExistence(timeout: 10)
    }

    /// Closes the verse sheet from its menu.
    func dismissVerseSheet() {
        let row = element("verse_action_bookmark")
        // Below the status bar, whose taps may not reach what lies behind the sheet.
        for height in [0.08, 0.1, 0.13] where row.exists {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height)).tap()
            _ = waitUntil(5) { !row.exists }
        }
        gone(row, "the verse sheet to close")
    }

    // MARK: - Recitation

    /// The verse being recited, which the Pause button tells VoiceOver.
    func recitedVerse() -> String {
        let pause = element("mushaf_toolbar_play_pause")
        // One look: the button can go away between two questions.
        guard pause.exists, let value = (try? pause.snapshot())?.value as? String,
              let verse = value.range(of: "[0-9]+:[0-9]+", options: .regularExpression)
        else { return "" }
        return String(value[verse])
    }

    /// Playback Settings open first while no reciter was ever chosen for the mushaf.
    func confirmPlayback() {
        let play = element("mushaf_audio_options_play_page")
        if play.waitForExistence(timeout: 8) { tap(play, "Play of the Playback Settings") }
    }

    func stopReciting() {
        // The controls hide while the reader follows a recitation.
        if !element("mushaf_toolbar_stop").exists { app.windows.firstMatch.tap() }
        tap(element("mushaf_toolbar_stop"), "Stop in the reader's toolbar")
        see(element("mushaf_toolbar_play"), "the idle toolbar")
    }

    // MARK: - What the screen says

    /// Every identifier and label on the screen, read at once.
    func screen() -> [(id: String, label: String)] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [(String, String)] = []
        var open: [XCUIElementSnapshot] = [root]
        while let next = open.popLast() {
            found.append((next.identifier, next.label))
            open.append(contentsOf: next.children)
        }
        return found
    }

    func shows(arabic text: String) -> Bool {
        let wanted = QuranFiles.letters(text)
        return waitUntil(10) { screen().contains { QuranFiles.letters($0.label).contains(wanted) } }
    }

    func shows(latin text: String) -> Bool {
        let wanted = QuranFiles.latin(text)
        return waitUntil(10) { screen().contains { QuranFiles.latin($0.label).contains(wanted) } }
    }

    func openList(page: Int, rewayah: String = "hafs") {
        start(page: page)
        resetReader()
        openSettings()
        choose("settings_view_list")
        if rewayah != "hafs" { pickRewayah(rewayah) }
        closeSettings()
        see(element(identifierStartsWith: "reading_list_badge_"), "numbered verses in the list", timeout: 30)
    }
}
