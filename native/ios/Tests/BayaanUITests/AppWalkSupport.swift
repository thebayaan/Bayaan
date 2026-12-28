// @ai-generated
import UIKit
import XCTest

/// What the walks through the app share: launching, waiting, screenshots and the controls that
/// several flows use. It has no tests of its own.
///
/// Every flow launches the app itself and makes its own data, so it does not matter what an earlier
/// flow left. `scripts/walk-ios.sh` runs the walks.
@MainActor
class AppWalkCase: XCTestCase {
    /// The letter of the running flow, which starts the names of its screenshots.
    var flow = ""
    private var shots = 0
    /// What a flow found wrong without stopping, for `report()`.
    var findings: [String] = []
    var app: XCUIApplication!
    private var launchedAt = Date()
    /// What the app finds in its environment, such as keys.
    ///
    /// `OS_ACTIVITY_DT_MODE`: by itself XCTest has the app copy its log to a terminal that xcodebuild reads, and the app
    /// stands still while a busy Mac has no time for that. `log stream` gets the log either way.
    var environment: [String: String] = ["OS_ACTIVITY_DT_MODE": "NO"]

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        endFlow()
    }

    /// Takes the last screenshot, also after a failure, and closes the app.
    func endFlow() {
        guard app != nil else { return }
        let failed = (testRun?.totalFailureCount ?? 0) > 0
        shot(failed ? "end-after-failure" : "end")
        app.terminate()
        app = nil
    }

    // MARK: - Launch, wait, check

    func launch(_ arguments: [String]) {
        app?.terminate()
        let application = XCUIApplication()
        application.launchArguments = arguments
        application.launchEnvironment = environment
        app = application
        launchedAt = Date()
        if ProcessInfo.processInfo.environment["BAYAAN_WALK_STORE_BUILD"] == "1" {
            launchStoreBuild(application, like: arguments)
        } else {
            application.launch()
        }
        require(application.wait(for: .runningForeground, timeout: 60), "the app to run after its launch")
        if ProcessInfo.processInfo.environment["BAYAAN_WALK_STORE_BUILD"] == "1" { passWelcomeOnce() }
    }

    private static var hasPassedWelcome = false

    /// The arguments that keep the welcome away do nothing in the store build. Flow A looks at it itself.
    private func passWelcomeOnce() {
        guard !Self.hasPassedWelcome else { return }
        Self.hasPassedWelcome = true
        let skip = element("whats_new_onboarding_skip")
        guard flow != "a", skip.waitForExistence(timeout: 30) else { return }
        tap(skip, "Skip on the welcome")
        gone(skip, "the welcome to close")
    }

    /// The store build knows none of the `-Bayaan…` arguments, so a link opens the same screen there.
    private func launchStoreBuild(_ application: XCUIApplication, like arguments: [String]) {
        func value(_ name: String) -> String? {
            guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
            return arguments[index + 1]
        }
        application.launchArguments = ["-AppleLanguages", value("-AppleLanguages") ?? "(en)"]
        let link = value("-BayaanOpenURL")
            ?? value("-BayaanStartMushafPage").map { "bayaan://mushaf?page=\($0)" }
            ?? value("-BayaanStartTab").map { $0 == "reciters" ? "bayaan://reciter/browse" : "bayaan://\($0)" }
        if let url = link.flatMap(URL.init(string:)) {
            application.open(url)
        } else {
            application.launch()
        }
    }

    func require(_ condition: Bool, _ expected: @autoclosure () -> String, file: StaticString = #filePath, line: UInt = #line) {
        guard !condition else { return }
        let message = "Expected \(expected())"
        if let app {
            let tree = XCTAttachment(string: app.state == .runningForeground ? app.debugDescription : "The app is not in front.")
            tree.name = "\(flow)-failure-elements"
            tree.lifetime = .keepAlways
            add(tree)
        }
        XCTFail(message, file: file, line: line)
    }

    /// Polls, because most of what the walks wait for is a changed label, not a new element.
    @discardableResult
    func waitUntil(_ timeout: TimeInterval, _ condition: () -> Bool) -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while true {
            if condition() { return true }
            if Date() >= end { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
    }

    /// Asks `walk-ios.sh` for something that only the Mac can do.
    func askScript(_ name: String) -> Bool { scriptAnswer(name, timeout: 75) != nil }

    /// What `walk-ios.sh` answers, or nil when it does not in time.
    func scriptAnswer(_ name: String, timeout: TimeInterval = 30) -> String? {
        guard let folder = ProcessInfo.processInfo.environment["BAYAAN_WALK_SCREENS"] else { return nil }
        let ask = URL(fileURLWithPath: folder, isDirectory: true).appendingPathComponent("ask", isDirectory: true)
        let done = ask.appendingPathComponent("\(name)-done")
        try? FileManager.default.createDirectory(at: ask, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: done)
        try? Data().write(to: ask.appendingPathComponent(name))
        guard waitUntil(timeout, { FileManager.default.fileExists(atPath: done.path) }) else { return nil }
        return (try? String(contentsOf: done, encoding: .utf8)) ?? ""
    }

    /// Keeps a finding for the end, so that the flow can go on.
    func note(_ condition: Bool, _ finding: @autoclosure () -> String) {
        if !condition { findings.append(finding()) }
    }

    func report(file: StaticString = #filePath, line: UInt = #line) {
        require(findings.isEmpty, "none of these: \(findings.joined(separator: "; "))", file: file, line: line)
    }

    func turn(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let wide = orientation.isLandscape
        let turned = waitUntil(20) {
            let frame = app.windows.firstMatch.frame
            return (frame.width > frame.height) == wide
        }
        require(turned, "the window to turn to \(wide ? "landscape" : "portrait")")
        waitForStillScreen()
    }

    private static var wasAskedAtLastLink = true

    /// Follows a link while the app runs, as from another app. `XCUIApplication.open` ends the app and starts
    /// it anew, which only checks a start by a link.
    func openWhileRunning(_ link: String, file: StaticString = #filePath, line: UInt = #line) {
        guard let url = URL(string: link) else { return require(false, "\(link) to be a link", file: file, line: line) }
        require(app.state != .notRunning, "the app to run before the link", file: file, line: line)
        XCUIDevice.shared.system.open(url)
        // iOS may ask first, and a busy Mac shows the question late. Where it did not ask at the last link it
        // is waited for only briefly, so that a flow with many links does not wait for nothing.
        let ask = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons["Open"].firstMatch
        waitUntil(Self.wasAskedAtLastLink ? 12 : 2) { ask.exists }
        Self.wasAskedAtLastLink = ask.exists
        if Self.wasAskedAtLastLink { ask.tap() }
        require(app.wait(for: .runningForeground, timeout: 30), "the app in front after \(link)", file: file, line: line)
    }

    // MARK: - Screenshots

    func shot(_ name: String) {
        shots += 1
        let fileName = "\(flow)-\(shots)-\(name)"
        let image = upright(XCUIScreen.main.screenshot().image)
        let attachment = XCTAttachment(image: image)
        attachment.name = fileName
        attachment.lifetime = .keepAlways
        add(attachment)
        // A step that runs out of time loses the result bundle, not what is already on disk.
        if let folder = ProcessInfo.processInfo.environment["BAYAAN_WALK_SCREENS"] {
            let url = URL(fileURLWithPath: folder, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? image.pngData()?.write(to: url.appendingPathComponent("\(fileName).png"))
        }
    }

    /// A screenshot of a turned device can carry its rotation beside the pixels, which not every viewer reads.
    private func upright(_ image: UIImage) -> UIImage {
        guard image.imageOrientation != .up else { return image }
        let format = UIGraphicsImageRendererFormat()
        format.scale = image.scale
        return UIGraphicsImageRenderer(size: image.size, format: format).image { _ in image.draw(at: .zero) }
    }

    /// Returns once two screenshots in a row are the same, or after a few seconds of a moving screen.
    func waitForStillScreen() {
        var last = Data()
        waitUntil(8) {
            let now = XCUIScreen.main.screenshot().pngRepresentation
            defer { last = now }
            return now == last
        }
    }

    // MARK: - Elements

    func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    func element(identifierStartsWith prefix: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// For buttons whose symbol adds its own words to the label.
    func button(containing text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    @discardableResult
    func see(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        require(element.waitForExistence(timeout: timeout), what, file: file, line: line)
        return element
    }

    func gone(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) {
        require(waitUntil(timeout) { !element.exists }, what, file: file, line: line)
    }

    func tap(_ element: XCUIElement, _ what: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) {
        see(element, what, timeout: timeout, file: file, line: line)
        // Glass and custom controls can report that they cannot be hit where a finger would reach them.
        if waitUntil(5, { element.isHittable }) {
            element.tap()
        } else {
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
    }

    // MARK: - Scrolling

    private func drag(fromHeight: CGFloat, toHeight: CGFloat) {
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: fromHeight))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: toHeight)))
    }

    /// Scrolls as a finger would until `element` is clear of the keyboard or of the bars at the edges.
    func scrollTo(
        _ element: XCUIElement,
        _ what: String,
        bottomMargin: CGFloat = 150,
        from: CGFloat = 0.62,
        to: CGFloat = 0.34,
        swipes: Int = 14,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for _ in 0..<swipes {
            var isAbove = false
            if element.waitForExistence(timeout: 2) {
                let window = app.windows.firstMatch.frame
                let keyboard = app.keyboards.firstMatch
                let limit = keyboard.exists ? keyboard.frame.minY : window.height - bottomMargin
                let middle = element.frame.midY
                if middle > 90, middle < limit, element.isHittable { return }
                isAbove = middle < window.height * 0.3
            }
            if isAbove {
                drag(fromHeight: to, toHeight: from)
            } else {
                drag(fromHeight: from, toHeight: to)
            }
        }
        require(false, "\(what) on the screen after scrolling", file: file, line: line)
    }

    // MARK: - Typing

    func enter(_ text: String, into field: XCUIElement, _ what: String) {
        tap(field, what)
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 8)
        // A new simulator explains swipe typing on top of its first keyboard.
        let tip = app.buttons["Continue"]
        if app.keyboards.firstMatch.exists, tip.exists { tip.tap() }
        field.typeText(text)
        if !waitUntil(5, { field.value as? String == text }) {
            paste(text, into: field)
        }
        require(waitUntil(10) { field.value as? String == text }, "\(what) to hold '\(text)', not '\(field.value as? String ?? "")'")
    }

    /// Typing depends on the keyboards the simulator has; Paste does not.
    private func paste(_ text: String, into field: XCUIElement) {
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        UIPasteboard.general.string = text
        field.press(forDuration: 1.2)
        let item = app.menuItems["Paste"].firstMatch
        if item.waitForExistence(timeout: 8) { item.tap() }
    }

    /// New for every call of a run and between runs, so that a flow finds what it made itself.
    func unique(_ word: String) -> String {
        "\(word)\(Int(Date().timeIntervalSince1970) % 100_000)"
    }

    // MARK: - Mushaf

    /// The title of the reader's header: "Al-Baqarah, Page 3 · Juz 1 · Hafs".
    var readerTitle: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", " · Juz ")).firstMatch
    }

    var readerTitleText: String { readerTitle.exists ? readerTitle.label : "no header" }

    func seeReader(page: Int, file: StaticString = #filePath, line: UInt = #line) {
        let title = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Page \(page) · Juz ")).firstMatch
        require(title.waitForExistence(timeout: 30), "the Mushaf on page \(page); it says '\(readerTitleText)'", file: file, line: line)
    }

    func openReader(page: Int) {
        launch(["-BayaanStartMushafPage", "\(page)", "-BayaanLanguage", "en"])
        seeReader(page: page)
    }
}

// MARK: - Controls that several iPhone flows use

extension AppWalkCase {
    /// The tab with this title. Below iOS 26 the app draws the bar itself, from plain buttons.
    func tabButton(_ name: String) -> XCUIElement {
        if #available(iOS 26.0, *) {
            return app.tabBars.buttons[name].firstMatch
        }
        let identifiers = [
            "Home": "home", "Surahs": "surahs", "Search": "search", "Collection": "collection", "Settings": "settings",
            "الرئيسية": "home", "السور": "surahs", "بحث": "search", "مكتبتي": "collection", "الإعدادات": "settings",
        ]
        let button = app.buttons.matching(identifier: "bayaan_tab_\(identifiers[name] ?? name)")
        return button.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    /// The field of the Search tab. Below iOS 26 it is the app's own.
    var searchField: XCUIElement {
        if #available(iOS 26.0, *) { return app.searchFields.firstMatch }
        return element("search_field")
    }

    /// The system's tab bar folds while a list scrolls and gives way to the search field on Search.
    func openTab(_ name: String) {
        let tab = tabButton(name)
        for _ in 0..<6 {
            if tab.waitForExistence(timeout: 4), tab.isHittable {
                tab.tap()
                return
            }
            if app.keyboards.firstMatch.exists, button("Close").exists {
                button("Close").tap()
            } else if app.keyboards.firstMatch.exists, button("Cancel").exists {
                button("Cancel").tap()
            } else if let other = foldedTabButton() {
                other.tap()
            } else {
                drag(fromHeight: 0.4, toHeight: 0.75)
            }
        }
        require(false, "the \(name) tab")
    }

    /// The button that unfolds a folded tab bar, or that leads from the search field back to a tab.
    private func foldedTabButton() -> XCUIElement? {
        guard #available(iOS 26.0, *) else { return nil }
        let names = ["Home", "Surahs", "Collection", "Settings", "الرئيسية", "السور", "مكتبتي", "الإعدادات"]
        let inBar = app.tabBars.buttons.allElementsBoundByIndex
        let elsewhere = app.buttons.matching(NSPredicate(format: "label IN %@", names)).allElementsBoundByIndex
        return (inBar + elsewhere).first { $0.exists && $0.isHittable }
    }

    /// Opens the first reciter that Home offers.
    func openFirstReciter() {
        see(element("home_hero_section"), "the Home feed", timeout: 60)
        let card = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ OR identifier BEGINSWITH %@", "home_reciter_card_", "home_circular_reciter_")
        ).firstMatch
        scrollTo(card, "a reciter on Home")
        let page = element("reciter_detail_screen")
        for _ in 0..<2 {
            if card.exists, card.isHittable { card.tap() }
            if page.waitForExistence(timeout: 15) { return }
        }
        require(false, "the page of the reciter after a tap on the card")
    }

    /// "Surah Al-Baqarah, The Cow, 286 verses" is the row of Al-Baqarah.
    func surahName(ofRow label: String) -> String {
        let first = label.components(separatedBy: ", ").first ?? label
        return first.hasPrefix("Surah ") ? String(first.dropFirst("Surah ".count)) : first
    }

    var miniPlayer: XCUIElement { element("mini_player_expand_button") }
    var miniPlayerButton: XCUIElement { element("mini_player_play_pause_button") }

    func seeMiniPlayer(_ surah: String, file: StaticString = #filePath, line: UInt = #line) {
        let shows = waitUntil(30) { miniPlayer.exists && miniPlayer.label.hasPrefix(surah) }
        require(shows, "the mini player to show \(surah); it shows '\(miniPlayer.exists ? miniPlayer.label : "nothing")'", file: file, line: line)
    }

    /// Waits for the reader's bars, and taps once if they are hidden. A busy Mac can hand a long press to the
    /// app as a tap, which hides them.
    func showReaderBars() {
        let play = element("mushaf_toolbar_play")
        if !play.waitForExistence(timeout: 10) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        see(play, "the reader's toolbar", timeout: 30)
    }

    /// Long presses a verse of the page on show and returns its number, such as "2:9".
    ///
    /// The page is drawn without elements of its own, so the press goes to a point of the screen.
    @discardableResult
    func longPressVerse(atHeight height: CGFloat) -> String {
        showReaderBars()
        let row = element("verse_action_bookmark")
        // Twice at the point asked for, which gives the same verse each time, then beside it.
        for offset: CGFloat in [0, 0, 0.06, -0.06] {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: height + offset))
                .press(forDuration: 1.2)
            if row.waitForExistence(timeout: 8) { break }
        }
        see(row, "the verse sheet after a long press on the page")
        let number = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]+")).firstMatch
        see(number, "the verse's number in the sheet")
        return number.label
    }

    /// Leaves a bookmark that this call made on the verse at `height`.
    func bookmarkVerse(atHeight height: CGFloat) -> String {
        var verse = longPressVerse(atHeight: height)
        let row = element("verse_action_bookmark")
        if row.label.contains("Remove") {
            tap(row, "Remove Bookmark, left by an earlier run")
            gone(row, "the verse sheet to close after Remove Bookmark")
            verse = longPressVerse(atHeight: height)
        }
        shot("verse-sheet")
        tap(row, "Bookmark in the verse sheet")
        gone(row, "the verse sheet to close after Bookmark")
        return verse
    }

    /// Writes a new note on the verse at `height`.
    @discardableResult
    func addNote(_ text: String, atHeight height: CGFloat) -> String {
        let verse = longPressVerse(atHeight: height)
        tap(element("verse_action_note"), "Add Note in the verse sheet")
        let editor = app.textViews["verse_note_draft_editor"]
        enter(text, into: editor, "the note")
        shot("note-typed")
        let save = element("verse_note_save_cta")
        scrollTo(save, "Save Note", bottomMargin: 30, from: 0.32, to: 0.18)
        tap(save, "Save Note")
        gone(editor, "the verse sheet to close after Save Note")
        return verse
    }

    /// Drags the verse sheet away by its title.
    func closeVerseSheet(number: String) {
        let window = app.windows.firstMatch
        let title = app.staticTexts[number].firstMatch
        see(title, "the title of the verse sheet")
        title.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.98)))
        let row = element("verse_action_bookmark")
        if !waitUntil(5, { !row.exists }) {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.07)).tap()
        }
        gone(row, "the verse sheet to close")
    }

    /// The pages run from right to left, so a drag to the right turns to the next one.
    func turnPage(to page: Int) {
        app.swipeRight()
        seeReader(page: page)
    }

    func leaveReader() {
        let backs = app.buttons.matching(NSPredicate(format: "label == %@", "Back"))
        see(backs.firstMatch, "the Back button of the Mushaf")
        func tapBack() { (backs.allElementsBoundByIndex.first { $0.isHittable } ?? backs.firstMatch).tap() }
        tapBack()
        // iOS 26 can show the finger on the glass without telling the button in it. A person taps again; the line
        // counts how often that is needed.
        if !waitUntil(6, { !readerTitle.exists }), backs.firstMatch.exists {
            print("TAP LOST: Back in the reader, \(Int(Date().timeIntervalSince(launchedAt))) s after the start")
            tapBack()
        }
        gone(readerTitle, "the Mushaf to close")
    }

    /// Picks a rewayah in the Mushaf settings and closes them.
    func chooseRewayah(_ rewayah: String) {
        tap(button("Mushaf settings"), "the Mushaf settings button")
        let list = element("settings_rewayah_accordion")
        scrollTo(list, "the list of rewayat", bottomMargin: 30, from: 0.75, to: 0.35, swipes: 25)
        list.tap()
        let row = element("settings_rewayah_\(rewayah)")
        scrollTo(row, "the rewayah \(rewayah)", bottomMargin: 30)
        row.tap()
        shot("rewayah-\(rewayah)-chosen")
        let handle = element("mushaf_settings_done")
        tap(handle, "the handle that closes the Mushaf settings")
        // For a moment the notice about the new rewayah lies over the handle and takes the tap.
        if !waitUntil(5, { !list.exists }), handle.exists { handle.tap() }
        gone(list, "the Mushaf settings to close")
    }

    /// Makes a playlist in Collection and leaves the list of playlists on show.
    func createPlaylist(_ name: String) {
        openPlaylists()
        tap(button(containing: "Create New Playlist"), "Create New Playlist")
        let field = element("create_playlist_name_field")
        enter(name, into: field, "the playlist's name")
        tap(element("create_playlist_save_button"), "Save of the new playlist")
        gone(field, "the New Playlist sheet to close")
        see(button(containing: name), "the new playlist \(name) in the list")
    }

    func openPlaylists() {
        openCollection("playlists")
        see(element("collection_playlists_screen"), "the list of playlists")
    }

    /// Launches on Collection and opens one of its sections.
    func openCollection(_ section: String) {
        launch(["-BayaanStartTab", "collection", "-BayaanLanguage", "en"])
        tap(element("collection_category_\(section)"), "the \(section) row of Collection", timeout: 30)
    }
}

extension XCUICoordinate {
    /// Holds a switch as long as a finger does. UIKit's switch on iOS 26 takes no notice of a touch whose start
    /// and end reach the app close together, which `tap()` can do on a busy Mac: the walk then saw a switch that
    /// did not turn.
    func pressSwitch() {
        press(forDuration: 0.15)
    }
}
