// @ai-generated
import UIKit
import XCTest

/// Walks through the adhkar: every text of the morning list against the data, saved adhkar, the counter,
/// the layout, copying, links and Play All. Run by `scripts/walk-ios.sh`.
@MainActor
final class AppWalkAdhkarUITests: AppWalkCase {
    private struct Dhikr: Decodable {
        let id: String
        let arabic: String
        let translation: String?
        let transliteration: String?
        let instruction: String?
        let repeat_count: Int
    }

    private struct Book: Decodable {
        let adhkar: [Dhikr]
        let super_category_dhikr_ids: [String: [String]]
    }

    /// `data/adhkar.json` of the repository: a simulator's tests can read the Mac's files.
    private func morningAdhkar() -> [Dhikr] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let file = root.appendingPathComponent("data/adhkar.json")
        guard let data = try? Data(contentsOf: file), let book = try? JSONDecoder().decode(Book.self, from: data) else {
            require(false, "the data of the adhkar at \(file.path)")
            return []
        }
        return (book.super_category_dhikr_ids["morning-adhkar"] ?? []).compactMap { id in book.adhkar.first { $0.id == id } }
    }

    private func openAdhkar(_ path: String = "") {
        launch(["-BayaanOpenURL", "bayaan://adhkar\(path)", "-BayaanLanguage", "en"])
    }

    private func page(_ id: String) -> XCUIElement { element("dhikr_reader_page_\(id)") }

    private func openMorning(_ id: String) {
        openAdhkar("/morning-adhkar/\(id)")
        see(page(id), "the dhikr \(id)", timeout: 45)
        waitForStillScreen()
    }

    /// The Arabic letters only: marks, spaces and brackets differ between the data and the screen.
    private func letters(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { (0x0621...0x064A).contains($0.value) && $0.value != 0x0640 }))
    }

    private func latin(_ text: String) -> String {
        String(text.lowercased().filter { $0.isASCII && $0.isLetter })
    }

    private func texts(on page: XCUIElement) -> String {
        page.descendants(matching: .any).matching(NSPredicate(format: "label != ''"))
            .allElementsBoundByIndex.map(\.label).joined(separator: " ")
    }

    // MARK: - Texts

    func testA_EveryMorningText() {
        flow = "adhkar-text"
        // The first start after an installation unpacks a lot, and a busy Mac then answers nothing for a while.
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        waitUntil(45) { false }
        // Twenty-three pages, read one by one, take longer than the usual limit.
        executionTimeAllowance = 660
        let adhkar = morningAdhkar()
        require(adhkar.count >= 20, "the morning adhkar in the data, not \(adhkar.count)")
        openMorning(adhkar[0].id)
        for (index, dhikr) in adhkar.enumerated() {
            let shown = page(dhikr.id)
            guard shown.waitForExistence(timeout: 10) else {
                require(false, "the dhikr \(dhikr.id) as number \(index + 1) of the list")
                return
            }
            let text = texts(on: shown)
            // A passage of the Quran is shown in the mushaf's spelling, which has other letters.
            if dhikr.arabic.contains("﴿") {
                note(letters(text).count > 80, "\(dhikr.id): the Quran passage is missing")
            } else {
                note(letters(text).contains(letters(dhikr.arabic)), "\(dhikr.id): the Arabic differs")
            }
            if let translation = dhikr.translation {
                note(latin(text).contains(String(latin(translation).prefix(40))), "\(dhikr.id): the translation differs")
            }
            if index < 4 || dhikr.arabic.contains("﴿") { shot("dhikr-\(dhikr.id)") }
            if index + 1 < adhkar.count { nextDhikr(after: dhikr.id) }
        }
        report()
    }

    /// In English the pages run from left to right.
    private func nextDhikr(after id: String) {
        let old = page(id)
        // High on the page, because further down the finger could land on the bar that seeks in the audio.
        let window = app.windows.firstMatch
        let right = window.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.2))
        let left = window.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.2))
        for _ in 0..<3 {
            right.press(forDuration: 0.05, thenDragTo: left)
            if waitUntil(4, { !old.exists || !old.isHittable }) { return }
        }
    }

    // MARK: - Saved

    func testB_SavedList() {
        flow = "adhkar-saved"
        // Asked anew each time, because every launch has its own elements.
        var save: XCUIElement { element("dhikr_reader_bookmark_button") }
        for id in ["78", "81"] {
            openMorning(id)
            see(save, "the bookmark of the dhikr")
            if save.label != "Remove bookmark" { save.tap() }
            require(waitUntil(10) { save.label == "Remove bookmark" }, "\(id) to be saved, not '\(save.label)'")
        }
        openAdhkar()
        tap(element("adhkar_saved_hero"), "Saved on the Adhkar page", timeout: 45)
        see(element("saved_adhkar_list"), "the saved adhkar")
        for id in ["78", "81"] { see(element("dhikr_list_item_\(id)"), "\(id) among the saved after a restart") }
        shot("two")

        openMorning("78")
        tap(save, "the bookmark that is on")
        require(waitUntil(10) { save.label != "Remove bookmark" }, "78 to be removed")
        openAdhkar()
        tap(element("adhkar_saved_hero"), "Saved on the Adhkar page", timeout: 45)
        see(element("dhikr_list_item_81"), "81 still saved")
        require(!element("dhikr_list_item_78").exists, "78 to stay removed")
        shot("one")
        // The last one, removed in the reader of the saved adhkar itself.
        openAdhkar("/saved/81")
        see(page("81"), "81 in the reader of the saved adhkar", timeout: 45)
        waitForStillScreen()
        tap(save, "the bookmark that is on")
        gone(page("81"), "81 to leave the reader")
        see(anything(containing: "No saved adhkar"), "the reader without saved adhkar")
        shot("none")
    }

    // MARK: - Counter

    func testC_CounterKept() {
        flow = "adhkar-count"
        // 86 is said three times.
        var counter: XCUIElement { element("tasbeeh_counter_tap_area") }
        func open() {
            openMorning("86")
            if !counter.waitForExistence(timeout: 3) { tap(element("dhikr_reader_repeat_badge"), "the badge that opens the counter") }
            see(counter, "the counter")
        }
        open()
        var reset: XCUIElement { element("tasbeeh_counter_reset_button") }
        if !counter.label.contains("0 of 3"), reset.exists { reset.tap() }
        require(waitUntil(10) { counter.label.contains("0 of 3") }, "the counter at 0 of 3, not '\(counter.label)'")
        for count in 1...2 {
            counter.tap()
            require(waitUntil(5) { counter.label.contains("\(count) of 3") }, "\(count) of 3, not '\(counter.label)'")
        }
        // The app saves a count a moment after the tap, and the next start ends it at once.
        waitUntil(3) { false }
        open()
        require(waitUntil(10) { counter.label.contains("2 of 3") }, "2 of 3 after a restart, not '\(counter.label)'")
        shot("two-after-restart")
        counter.tap()
        require(waitUntil(5) { counter.label.contains("3 of 3") }, "3 of 3, not '\(counter.label)'")
        shot("complete")
        tap(reset, "Reset of the counter")
        require(waitUntil(5) { counter.label.contains("0 of 3") }, "the counter at 0 again, not '\(counter.label)'")
    }

    // MARK: - Layout and copying

    func testD_LayoutKept() {
        flow = "adhkar-layout"
        let adhkar = morningAdhkar()
        guard let dhikr = adhkar.first(where: { $0.id == "78" }) else { return require(false, "dhikr 78 in the data") }
        let translation = String(latin(dhikr.translation ?? "").prefix(40))
        openMorning("78")
        require(latin(texts(on: page("78"))).contains(translation), "the translation at first")
        openLayout()
        flip("adhkar_layout_toggle_translation")
        closeLayout()
        require(waitUntil(10) { !latin(texts(on: page("78"))).contains(translation) }, "the translation to go")
        shot("without-translation")
        openMorning("78")
        require(!latin(texts(on: page("78"))).contains(translation), "the translation to stay away after a restart")
        openLayout()
        flip("adhkar_layout_toggle_translation")
        closeLayout()
        require(waitUntil(10) { latin(texts(on: page("78"))).contains(translation) }, "the translation back")
        shot("with-translation")
    }

    private func openLayout() {
        tap(element("dhikr_reader_layout_button"), "the layout button of the dhikr")
        see(element("adhkar_layout_toggle_translation"), "the layout settings")
        waitForStillScreen()
    }

    private func flip(_ identifier: String) {
        turnSwitch(element(identifier), at: 0.9, "\(identifier) to turn")
    }

    private func closeLayout() {
        let toggle = element("adhkar_layout_toggle_translation")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.13)).tap()
        gone(toggle, "the layout settings to close")
    }

    func testE_CopyAndShare() {
        flow = "adhkar-copy"
        openMorning("78")
        tap(element("dhikr_reader_copy_button"), "Copy of the dhikr")
        let confirm = element("adhkar_copy_confirm_button")
        see(confirm, "the choice of what to copy")
        shot("choices")
        confirm.tap()
        gone(confirm, "the choice to close")

        // Pasted into the search, as a person would.
        launch(["-BayaanStartTab", "search", "-BayaanLanguage", "en"])
        tap(searchField, "the search field", timeout: 30)
        let paste = app.menuItems["Paste"].firstMatch
        // A busy Mac can miss the press.
        for _ in 0..<3 where !paste.exists {
            searchField.press(forDuration: 1.2)
            _ = paste.waitForExistence(timeout: 8)
        }
        if paste.exists { paste.tap() }
        let expected = letters(morningAdhkar().first { $0.id == "78" }?.arabic ?? "").prefix(40)
        require(waitUntil(8) { letters(searchField.value as? String ?? "").contains(expected) }, "the Arabic in the clipboard, not '\(searchField.value ?? "")'")
        shot("pasted")

        openAdhkar("/morning-adhkar")
        tap(element("adhkar_category_share_button"), "Share of the list", timeout: 45)
        let sheet = app.otherElements["ActivityListView"].firstMatch
        see(sheet, "the system's share sheet", timeout: 30)
        shot("share")
    }

    // MARK: - Lists and links

    func testF_ListsAndLinks() {
        flow = "adhkar-lists"
        openAdhkar("/evening-adhkar?dhikr=evening-81")
        let linked = element("dhikr_list_item_evening-81")
        see(linked, "the list with the linked dhikr", timeout: 45)
        waitForStillScreen()
        require(linked.isHittable, "the linked dhikr on the screen; it is at \(linked.frame)")
        shot("linked")
        for category in ["salah", "before-sleep", "travel", "quranic-duas", "names-of-allah", "food-drink"] {
            openAdhkar("/\(category)")
            let first = element(identifierStartsWith: "dhikr_list_item_")
            note(element("adhkar_category_detail_\(category)").waitForExistence(timeout: 45), "\(category) did not open")
            note(first.waitForExistence(timeout: 15) && letters(first.label).count > 3, "\(category) has no text")
            shot(category)
        }
        report()
    }

    // MARK: - Playing

    func testG_PlayAndSession() {
        flow = "adhkar-play"
        openAdhkar("/morning-adhkar")
        tap(element("adhkar_play_all_button"), "Play All of the morning adhkar", timeout: 45)
        launchedPlayerPlays()
        shot("playing")
        // One dhikr by itself, paused and gone on with after a restart. The session of Play All ends first: Play
        // would otherwise move it to this dhikr, and the end of the clip would take it on to the next one.
        openAdhkar()
        tap(element("adhkar_session_player_close"), "the button that ends the session of Play All", timeout: 45)
        gone(element("adhkar_session_player"), "the session of Play All to end")
        openMorning("78")
        var play: XCUIElement { element("dhikr_reader_play_button") }
        see(play, "Play of the dhikr")
        // The clip takes seconds only and its end would end the session: Repeat, set before Play, keeps it going.
        tap(element("dhikr_reader_repeat_toggle"), "Repeat")
        if play.label != "Pause audio" { play.tap() }
        require(waitUntil(30) { play.label == "Pause audio" }, "the dhikr to play, not '\(play.label)'")
        shot("one")
        tap(play, "Pause of the dhikr")
        require(waitUntil(10) { play.label != "Pause audio" }, "the dhikr to be paused")

        // The card on Home goes on with the same dhikr, not with the first of its list.
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        let card = element("home_adhkar_session_card")
        scrollTo(card, "the session's card on Home")
        card.tap()
        see(page("78"), "the dhikr of the session's card", timeout: 30)
        shot("from-the-card")

        openAdhkar()
        var session: XCUIElement { element("adhkar_session_player") }
        see(session, "the session on the Adhkar page after a restart", timeout: 45)
        shot("session")
        tap(element("adhkar_session_player_close"), "the button that ends the session")
        gone(session, "the session to end")
        openAdhkar()
        see(element("adhkar_hub_scroll"), "Adhkar", timeout: 45)
        require(!session.waitForExistence(timeout: 4), "the session to stay ended after a restart")
    }

    // MARK: - Reader from a link

    /// The pages turn sideways too, but a swipe that starts at the edge of the screen goes back.
    func testH_SwipeBackFromALink() {
        flow = "adhkar-back"
        openMorning("81")
        var window: XCUIElement { app.windows.firstMatch }
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.004, dy: 0.25))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.25)))
        waitForStillScreen()
        shot("after-the-swipe")
        gone(element("dhikr_reader_pager"), "the reader to close", timeout: 10)
        see(element("adhkar_category_detail_morning-adhkar"), "the list beneath the reader")
        // In the middle of the page the same swipe turns it.
        openMorning("81")
        // The page before 81 can be there unseen beside it, so its place on the screen counts.
        func isBeforeOnShow() -> Bool {
            let before = page("80")
            return before.exists && window.frame.contains(CGPoint(x: before.frame.midX, y: window.frame.midY))
        }
        for _ in 0..<3 where !isBeforeOnShow() {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.25))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.25)))
            _ = waitUntil(8) { isBeforeOnShow() }
        }
        require(isBeforeOnShow(), "the page before after a swipe in the middle")
    }

    /// The Live Activity opens `bayaan://adhkar-playing`, also while the reader is open already.
    func testI_PlayingDhikrFromTheLockScreen() {
        flow = "adhkar-activity"
        openMorning("78")
        let play = element("dhikr_reader_play_button")
        see(play, "Play of the dhikr")
        if play.label != "Pause audio" { play.tap() }
        require(waitUntil(30) { play.label == "Pause audio" }, "the dhikr to play, not '\(play.label)'")
        // It takes seconds only, and its end ends the session.
        tap(element("dhikr_reader_repeat_toggle"), "Repeat")
        // Should the clip be over already, Repeat waits for the next Play.
        if !waitUntil(3, { play.label == "Pause audio" }) { play.tap() }
        require(waitUntil(30) { play.label == "Pause audio" }, "the dhikr to go on playing, not '\(play.label)'")
        for place in ["the reader", "Settings"] {
            if place == "Settings" {
                openTab("Settings")
                see(element("settings_theme_picker_light"), "Settings")
            }
            openWhileRunning("bayaan://adhkar-playing")
            see(page("78"), "the playing dhikr after the link in \(place)", timeout: 30)
            waitForStillScreen()
            shot("from-\(place.replacingOccurrences(of: " ", with: "-"))")
            require(app.tabBars.allElementsBoundByIndex.count <= 1, "one set of tabs, not \(app.tabBars.count)")
            goBack()
            see(element("adhkar_category_detail_morning-adhkar"), "the list after Back, opened from \(place)")
            goBack()
            see(element("adhkar_hub_scroll"), "Adhkar after another Back")
        }
        tap(element("adhkar_session_player_close"), "the button that ends the session")
        openTab("Settings")
        openWhileRunning("bayaan://adhkar-playing")
        see(element("adhkar_hub_scroll"), "Adhkar after the link when nothing plays", timeout: 30)
        require(!page("78").exists, "no dhikr after the link when nothing plays")
        openTab("Home")
        see(element("home_hero_section"), "Home itself")

        // Another dhikr on show gives way to the one of the link.
        openMorning("81")
        openWhileRunning("bayaan://adhkar/morning-adhkar/78")
        see(page("78"), "the dhikr of a second link", timeout: 30)
        waitForStillScreen()
        shot("second-link")
        goBack()
        see(element("adhkar_category_detail_morning-adhkar"), "the list after Back from the second link")
    }

    private func goBack() {
        let buttons = app.navigationBars.buttons.matching(identifier: "BackButton").allElementsBoundByIndex
        guard let back = buttons.last(where: { $0.exists && $0.isHittable }) else { return require(false, "a button back") }
        back.tap()
        waitForStillScreen()
    }

    private func launchedPlayerPlays() {
        let toggle = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Pause audio")).firstMatch
        let isPlaying = waitUntil(45) { toggle.exists || element("adhkar_jump_pill").exists || button(containing: "Pause").exists }
        require(isPlaying, "the adhkar to play")
    }
}
