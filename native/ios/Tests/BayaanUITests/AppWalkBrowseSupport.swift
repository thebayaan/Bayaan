// @ai-generated
import UIKit
import XCTest

/// What the walks through search, the collection and settings share.
extension AppWalkCase {
    var english: [String] { ["-BayaanLanguage", "en"] }

    /// Opens the Search tab with the cursor in the field.
    func openSearch() {
        launch(["-BayaanStartTab", "search"] + english)
        tap(searchField, "the search field", timeout: 30)
    }

    /// Returns the surah's name.
    func addToPlaylist(_ playlist: String, surah number: Int) -> String {
        let row = element("reciter_surah_row_\(number)")
        scrollTo(row, "surah \(number) of the reciter")
        let surah = surahName(ofRow: row.label)
        tap(element("reciter_surah_row_options_\(number)"), "the options of \(surah)")
        tap(button(containing: "Add to Collection"), "Add to Collection in the menu")
        let sheet = element("bayaan_sheet_select-playlist")
        see(sheet, "the sheet of playlists")
        let entry = sheet.buttons.matching(NSPredicate(format: "label CONTAINS %@", playlist)).firstMatch
        scrollTo(entry, "the playlist \(playlist) in the sheet", bottomMargin: 30)
        entry.tap()
        gone(sheet, "the sheet of playlists to close")
        return surah
    }

    func openPlaylist(_ name: String) {
        openPlaylists()
        let playlist = button(containing: name)
        scrollTo(playlist, "the playlist \(name)")
        playlist.tap()
        see(element("collection_playlist_detail_screen"), "the page of \(name)")
    }

    func openSettingsTab() {
        launch(["-BayaanStartTab", "settings"] + english)
        see(element("settings_theme_picker_light"), "Settings", timeout: 30)
    }

    func openSettingsPage(_ id: String) {
        let row = element("settings_row_\(id)")
        scrollTo(row, "\(id) in Settings")
        row.tap()
    }

    /// Taps a switch at `x` of its width and waits for it to turn. A tap on a switch has changed nothing on the
    /// screen, then or later, with nothing of the app's over the switch. A person taps again, and the run page
    /// says each time that was needed.
    func turnSwitch(_ toggle: XCUIElement, at x: CGFloat, _ expected: String, file: StaticString = #filePath, line: UInt = #line) {
        let before = toggle.value as? String ?? ""
        func hasTurned() -> Bool { (toggle.value as? String ?? "") != before }
        let point = toggle.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5))
        point.tap()
        if !waitUntil(6, { hasTurned() }) {
            print("TAP LOST: the switch \(toggle.identifier)")
            point.tap()
        }
        require(waitUntil(10) { hasTurned() }, expected, file: file, line: line)
    }

    /// Starts the app by a link, also when it runs already: `XCUIApplication.open` ends it first. For a link
    /// that reaches the running app there is `openWhileRunning`.
    func startByLink(_ link: String) {
        guard let url = URL(string: link) else { return require(false, "\(link) to be a link") }
        app.open(url)
        require(app.wait(for: .runningForeground, timeout: 60), "the app in front after \(link)")
    }

    /// The titles of Up Next, read in the full player's queue.
    func upNextOfPlayer() -> [String] {
        // A link's page answers before it is on the screen, and a tap then goes nowhere.
        waitForStillScreen()
        openPlayer()
        tap(element("player_queue_button"), "Queue in the full player")
        waitUntil(15) { !upNext().isEmpty }
        shot("queue")
        return upNext()
    }

    func anything(containing text: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// The button of a question asked by the system's action sheet or alert.
    func confirmation(_ label: String) -> XCUIElement {
        let named = NSPredicate(format: "label == %@", label)
        let sheet = app.sheets.buttons.matching(named).firstMatch
        if sheet.waitForExistence(timeout: 5) { return sheet }
        let alert = app.alerts.buttons.matching(named).firstMatch
        if alert.waitForExistence(timeout: 2) { return alert }
        let popover = app.popovers.buttons.matching(named).firstMatch
        return popover.exists ? popover : button(label)
    }

    /// The options button at the height of a row's text.
    func optionsButton(beside row: XCUIElement, rows prefix: String) -> XCUIElement {
        see(row, "the row")
        let middle = row.frame.midY
        let buttons = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", prefix, "_options")
        ).allElementsBoundByIndex
        return buttons.min { abs($0.frame.midY - middle) < abs($1.frame.midY - middle) } ?? button("More options")
    }
}

// TEMPORARY: many taps on one switch, three ways. Do not commit.
extension AppWalkBrowseUITests {
    func testZ_SwitchTaps() {
        flow = "switchtaps"
        for round in 1 ... 3 {
            openSettingsTab()
            let toggle = element("settings_analytics_toggle")
            scrollTo(toggle, "the switch for usage data")
            for number in 1 ... 12 {
                let before = toggle.value as? String ?? ""
                let spot = toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5))
                let way = ["a press of 0.15 s", "a tap at a spot", "a tap on the element"][number % 3]
                switch number % 3 {
                case 1: spot.tap()
                case 2: toggle.tap()
                default: spot.press(forDuration: 0.15)
                }
                let turned = waitUntil(5) { (toggle.value as? String ?? "") != before }
                print("by hand: round \(round) tap \(number), \(way): \(turned ? "turned" : "NOT TURNED")")
            }
        }
    }
}

// TEMPORARY: many taps on the sidebar of an iPad. Do not commit.
extension AppWalkBrowsePadUITests {
    func testZ_SidebarTaps() throws {
        try begin("pad-sidebartaps")
        start("home")
        if !element("bayaan_sidebar_section_loved").exists { tap(element("bayaan_sidebar_toggle"), "the wide sidebar") }
        let entries = [
            "bayaan_sidebar_section_loved", "bayaan_sidebar_section_downloads", "bayaan_sidebar_section_bookmarks",
            "bayaan_sidebar_section_notes", "bayaan_sidebar_section_playlists", "bayaan_sidebar_section_uploads",
        ]
        for round in 1 ... 6 {
            for entry in entries {
                element(entry).tap()
                let marked = waitUntil(8) { element(entry).isSelected }
                print("by hand: round \(round) \(entry): \(marked ? "opened" : "NOT OPENED")")
            }
        }
    }
}
