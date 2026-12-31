// @ai-generated
import UIKit
import XCTest

/// Flows that check what comes out: which verse, surah, reciter and rewayah, and what is left after a change.
extension AppWalkBrowseUITests {
    // MARK: - Bookmarks and notes

    func testJ_SavedVersesEdited() {
        flow = "saved"
        openReader(page: 3)
        let verses = [bookmarkVerse(atHeight: 0.35), bookmarkVerse(atHeight: 0.6)]
        require(verses[0] != verses[1], "two verses, not \(verses)")
        let notes = [unique("Keep"), unique("Drop")]
        addNote(notes[0], atHeight: 0.35)
        addNote(notes[1], atHeight: 0.6)

        openCollection("bookmarks")
        let first = savedCard(containing: verses[0], kind: "bookmark_options_")
        let second = savedCard(containing: verses[1], kind: "bookmark_options_")
        see(first, "the bookmark of \(verses[0])")
        see(second, "the bookmark of \(verses[1])")
        shot("bookmarks")
        first.tap()
        tap(button(containing: "Remove Bookmark"), "Remove Bookmark in the menu")
        gone(first, "the bookmark of \(verses[0]) to leave")
        require(second.exists, "the bookmark of \(verses[1]) to stay")

        openCollection("notes")
        let changed = "\(notes[0]) changed"
        let card = anything(containing: notes[0])
        scrollTo(card, "the note \(notes[0])")
        tapCard(card)
        let field = app.textViews["verse_note_editor_field"]
        see(field, "the note's editor")
        field.typeText(" changed")
        require(waitUntil(10) { field.value as? String == changed }, "the text '\(changed)', not '\(field.value as? String ?? "")'")
        shot("note-changed")
        tap(element("verse_note_save_button"), "Update Note")
        gone(field, "the note's editor to close")
        let drop = anything(containing: notes[1])
        scrollTo(drop, "the note \(notes[1])")
        tap(nearestAbove(drop, startingWith: "note_options_"), "the options of the note \(notes[1])")
        tap(button(containing: "Delete Note"), "Delete Note in the menu")
        gone(drop, "the note \(notes[1]) to leave")

        openCollection("notes")
        see(anything(containing: changed), "the changed note after a restart", timeout: 30)
        require(!anything(containing: notes[1]).exists, "the deleted note to stay away")
        shot("notes-after-restart")
        openCollection("bookmarks")
        see(second, "the kept bookmark after a restart", timeout: 30)
        require(!first.exists, "the removed bookmark to stay away")
        shot("bookmarks-after-restart")
    }

    /// The options button of the saved verse, whose identifier ends with the verse's number.
    private func savedCard(containing verse: String, kind: String) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND identifier ENDSWITH %@", kind, verse)
        ).firstMatch
    }

    private func tapCard(_ card: XCUIElement) {
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    /// A card's options button stands in its header, above the text.
    private func nearestAbove(_ text: XCUIElement, startingWith prefix: String) -> XCUIElement {
        let y = text.frame.midY
        let buttons = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).allElementsBoundByIndex
        return buttons.filter { $0.frame.midY < y }.max { $0.frame.midY < $1.frame.midY } ?? button("More options")
    }

    // MARK: - Reciter page

    func testK_ReciterPlayAll() {
        flow = "playall"
        openMishary()
        tap(element("reciter_play_all_button"), "Play all")
        seeMiniPlayer("Al-Fatihah")
        let next = upNextOfPlayer()
        require(Array(next.prefix(2)) == ["Al-Baqarah", "Ali 'Imran"], "Al-Baqarah and Ali 'Imran next, not \(next.prefix(3))")
        require(element("player_reciter_switcher_button").label.contains("Hafs") || anything(containing: "Hafs").exists, "Hafs in the player")
        shot("in-order")

        // Play all follows the order of the list on show.
        openMishary()
        showShortSurahs()
        tap(element("reciter_play_all_button"), "Play all in descending order")
        // The order is kept, and the flows after this one look for the first surahs.
        tap(element("reciter_sort_asc"), "Asc on the reciter's page")
        seeMiniPlayer("An-Nas")
        require(upNextOfPlayer().first == "Al-Falaq", "Al-Falaq after An-Nas")
        shot("descending")

        openMishary()
        tap(element("reciter_shuffle_button"), "Shuffle")
        require(waitUntil(60) { miniPlayerButton.exists && miniPlayerButton.label == "Pause" }, "a surah to play")
        let first = miniPlayer.label
        let shuffled = upNextOfPlayer()
        require(shuffled.count >= 4, "surahs after the first, not \(shuffled)")
        require(shuffled != next, "another order than Play all; it starts with \(first)")
        require(Set(shuffled).count == shuffled.count, "no surah twice in \(shuffled)")
        shot("shuffled")
    }

    // MARK: - Links with a surah, a rewayah and a verse

    func testL_LinksPlayWhatTheyName() {
        flow = "links-play"
        openMishary()
        let tab = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'reciter_tab_' AND label CONTAINS %@", "Kisa")
        ).firstMatch
        see(tab, "the second rewayah of Mishary Alafasi")
        let rewayah = tab.identifier.replacingOccurrences(of: "reciter_tab_", with: "")

        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi/36"] + english)
        seeMiniPlayer("Ya-Sin")
        openPlayerAfterLink()
        require(anything(containing: "Hafs").exists, "Hafs for a link without a rewayah")
        shot("hafs")

        launch(["-BayaanStartTab", "surahs"] + english)
        see(element("surahs_screen"), "the Surahs tab", timeout: 30)
        // This rewayah has six surahs. Al-Kahf is not one of them, and no other recitation takes its place.
        openWhileRunning("bayaan://reciter/mishary-alafasi/18?rewayah=\(rewayah)")
        see(element("reciter_detail_screen"), "the reciter's page after the link", timeout: 30)
        require(!waitUntil(12) { miniPlayer.exists && miniPlayer.label.hasPrefix("Al-Kahf") }, "nothing to play for a surah that the rewayah lacks")
        shot("surah-not-in-rewayah")

        launch(["-BayaanStartTab", "surahs"] + english)
        see(element("surahs_screen"), "the Surahs tab", timeout: 30)
        openWhileRunning("bayaan://reciter/mishary-alafasi/12?rewayah=\(rewayah)")
        see(element("reciter_detail_screen"), "the reciter's page after the link", timeout: 30)
        seeMiniPlayer("Yusuf")
        openPlayerAfterLink()
        // The player names the rewayah of its text, which stays Hafs. The recordings differ in length:
        // 45:45 in the rewayah of the link, 42 minutes in Hafs.
        require(waitUntil(15) { (lengthSeconds() ?? 0) > 2_700 }, "the recording of the link, not one of \(lengthSeconds() ?? 0) s")
        shot("second-rewayah")

        launch(["-BayaanOpenURL", "bayaan://quran/2/255"] + english)
        seeReader(page: 42)
        shot("verse")
        report()
    }

    // MARK: - Long press on a surah

    func testM_LongPressFollowsTheChoice() {
        flow = "choice"
        // Always the default reciter.
        setReciterChoice(asksEveryTime: false, method: "Use Default Reciter")
        openSettingsTab()
        openSettingsPage("defaultReciter")
        enter("Husary", into: element("default_reciter_search_input"), "the reciter search")
        tap(element(identifierStartsWith: "default_reciter_item_"), "a reciter named Husary", timeout: 30)
        longPressSurah(2)
        seeMiniPlayer("Al-Baqarah")
        require(miniPlayer.label.contains("Hu"), "the default reciter, not '\(miniPlayer.label)'")
        shot("default")

        setReciterChoice(asksEveryTime: false, method: "Random Reciter")
        longPressSurah(3)
        seeMiniPlayer("Ali 'Imran")
        shot("random")

        setReciterChoice(asksEveryTime: false, method: "Browse All Reciters")
        longPressSurah(4)
        see(element("browse_reciters_screen"), "all reciters to choose from")
        shot("browse")
        openAndCloseReciterFilter()

        setReciterChoice(asksEveryTime: true, method: nil)
        longPressSurah(1)
        see(element("bayaan_sheet_select-reciter"), "the question for a reciter")
        shot("ask")
        setReciterChoice(asksEveryTime: false, method: "Browse All Reciters")
    }

    /// The filter of the list of reciters: a panel over the lower part of the window with its own buttons.
    private func openAndCloseReciterFilter() {
        tap(element("browse_reciters_filter_button"), "the filter button of the reciters")
        let close = see(element("browse_reciters_filter_close"), "the close button of the filter")
        see(element("browse_reciters_filter_reset"), "Reset in the filter")
        see(element("browse_reciters_filter_apply"), "Apply in the filter")
        waitForStillScreen()
        shot("filter")
        // The panel is 82% of the window high, so its header leaves the top of the window free.
        let height = app.windows.firstMatch.frame.height
        require(close.frame.minY > height * 0.18, "the filter below the top of the window; its close is at \(close.frame)")
        tap(close, "the close button of the filter")
        gone(close, "the filter to close")
    }

    func setReciterChoice(asksEveryTime: Bool, method: String?) {
        openSettingsTab()
        openSettingsPage("reciterChoice")
        let toggle = element("reciter_choice_ask_every_time_toggle")
        see(toggle, "Ask Every Time")
        func isOn() -> Bool { ["1", "ON"].contains(toggle.value as? String ?? "") }
        let expected = "Ask Every Time to be \(asksEveryTime ? "on" : "off")"
        if isOn() != asksEveryTime {
            turnSwitch(toggle, at: 0.9, expected)
        }
        require(waitUntil(10) { isOn() == asksEveryTime }, expected)
        guard let method else { return }
        let option = button(containing: method)
        scrollTo(option, method)
        option.tap()
        require(waitUntil(10) { option.isSelected }, "\(method) to be selected")
    }

    /// In two rounds the first tap on the mini player did nothing after a link had started the app and a surah.
    /// Starts the app so again and again, as it is and with one thing changed, and says what still answered.
    func testQ_FirstTapAfterALinkThatStartsOrReachesTheApp() {
        flow = "first-tap"
        executionTimeAllowance = 660
        // Only taps soon after the surah had appeared were lost, so the taps come at once.
        for (variant, argument) in [
            ("without the rescue", "-BayaanMiniPlayerWithoutRescue"), ("as it is", nil),
        ] as [(String, String?)] {
            var lost = 0
            for (index, surah) in [36, 18, 12, 67, 55, 56, 19].enumerated() {
                // The first four links start the app; the others reach it on Settings.
                let link = "bayaan://reciter/mishary-alafasi/\(surah)"
                if index < 4 {
                    launch(["-BayaanOpenURL", link] + english + [argument].compactMap { $0 })
                } else {
                    launch(["-BayaanStartTab", "settings"] + english + [argument].compactMap { $0 })
                    see(element("settings_theme_picker_light"), "Settings", timeout: 30)
                    openWhileRunning(link)
                }
                see(element("reciter_detail_screen"), "the reciter's page after the link", timeout: 45)
                require(waitUntil(45) { miniPlayerButton.exists && miniPlayerButton.label == "Pause" }, "surah \(surah) to play")
                tap(miniPlayer, "the mini player")
                if playPause.waitForExistence(timeout: 6) { continue }
                lost += 1
                print("by hand: \(variant): the first tap was lost after a link that \(index < 4 ? "started the app" : "reached the running app")")
                if argument == nil {
                    shot("lost")
                    note(false, "surah \(surah): the first tap did nothing; \(whatStillAnswers())")
                }
            }
            print("by hand: \(variant): \(lost) of 7 first taps lost")
        }
        report()
    }

    private func whatStillAnswers() -> String {
        var answers: [String] = []
        element("reciter_sort_desc").tap()
        answers.append("list \(surahRow(114).waitForExistence(timeout: 4) ? "yes" : "no")")
        for attempt in 2...3 {
            miniPlayer.tap()
            let opened = playPause.waitForExistence(timeout: 6)
            answers.append("tap \(attempt) \(opened ? "yes" : "no")")
            if opened { return answers.joined(separator: ", ") }
        }
        miniPlayerButton.tap()
        answers.append("pause \(waitUntil(4) { miniPlayerButton.label == "Play" } ? "yes" : "no")")
        tabButton("Surahs").tap()
        answers.append("tab bar \(element("surahs_screen").waitForExistence(timeout: 6) ? "yes" : "no")")
        miniPlayer.tap()
        answers.append("tap after the tab \(playPause.waitForExistence(timeout: 6) ? "yes" : "no")")
        return answers.joined(separator: ", ")
    }

    private func openPlayerAfterLink() {
        waitForStillScreen()
        // The black screen of the start is still as well.
        waitUntil(4) { false }
        for attempt in 1...3 {
            tap(miniPlayer, "the mini player")
            if playPause.waitForExistence(timeout: 8) { return }
            note(false, "tap \(attempt) on '\(miniPlayer.exists ? miniPlayer.label : "no mini player")' did nothing")
            shot("tap-\(attempt)-lost")
        }
        require(false, "the full player after three taps")
    }

    private func longPressSurah(_ number: Int) {
        launch(["-BayaanStartTab", "surahs"] + english)
        let card = element("surah_card_\(number)")
        see(card, "surah \(number) in the Surahs tab", timeout: 30)
        waitForStillScreen()
        card.press(forDuration: 1.0)
    }

    // MARK: - Verses found

    func testN_VersesFound() {
        flow = "verses"
        openSearch()
        let hit = element("search_verse_hit_2:255")
        enter("الله لا إله إلا هو الحي القيوم", into: searchField, "the search field")
        see(hit, "2:255 for its text", timeout: 30)
        scrollTo(hit, "2:255 in the results", from: 0.45, to: 0.2)
        shot("found")
        hit.tap()
        seeReader(page: 42)
        shot("opened")

        // Kept as a recent search, which opens the same page.
        openSearch()
        let recent = element("search_recent_verse_2:255")
        see(recent, "the verse among the recent searches after a restart", timeout: 30)
        recent.tap()
        seeReader(page: 42)

        openSearch()
        enter("رحم", into: searchField, "the search field")
        let root = element(identifierStartsWith: "search_root_suggestion_")
        see(root, "the root as a suggestion", timeout: 30)
        scrollTo(root, "the root", from: 0.45, to: 0.2)
        root.tap()
        see(element(identifierStartsWith: "search_root_header_"), "the verses of the root", timeout: 30)
        shot("root")
        let verse = element(identifierStartsWith: "search_verse_hit_")
        scrollTo(verse, "a verse of the root", from: 0.45, to: 0.2)
        verse.tap()
        require(readerTitle.waitForExistence(timeout: 30), "the Mushaf to open from the root's verse")
        shot("root-verse")
    }

    // MARK: - Loved

    func testO_LovedPlayedAndEmptied() {
        flow = "loved"
        openMishary()
        choose("Add to Loved", forSurah: 1)
        choose("Add to Loved", forSurah: 2)
        openCollection("loved")
        let rows = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier BEGINSWITH 'collection_loved_row_' AND NOT (identifier ENDSWITH '_options')")
        )
        require(waitUntil(30) { rows.count >= 2 }, "two loved surahs")
        let names = ["Al-Fatihah", "Al-Baqarah"].sorted { anything(containing: $0).frame.minY < anything(containing: $1).frame.minY }
        shot("list")
        tap(element("collection_header_play_button"), "Play All of Loved")
        seeMiniPlayer(names[0])
        require(upNextOfPlayer().first == names[1], "\(names[1]) after \(names[0])")
        shot("playing")

        openCollection("loved")
        askToUnloveAll()
        // On iOS 26 the question has no Cancel; a tap beside it does the same.
        let remove = confirmation("Remove")
        see(remove, "the question")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.13)).tap()
        gone(remove, "the question to close")
        require(!waitUntil(3) { rows.count == 0 }, "the loved surahs to stay after leaving the question")
        askToUnloveAll()
        tap(confirmation("Remove"), "Remove of the question")
        see(element("collection_loved_empty"), "no loved surahs")
        openCollection("loved")
        see(element("collection_loved_empty"), "no loved surahs after a restart", timeout: 30)
        shot("empty")
    }

    // MARK: - Keyboard of the search

    /// The Search tab opens on what there is to explore, and dragging the results uncovers them.
    func testR_SearchKeyboard() {
        flow = "search-keyboard"
        launch(["-BayaanStartTab", "home"] + english)
        see(element("home_hero_section"), "the Home feed", timeout: 60)
        let keyboard = app.keyboards.firstMatch
        for round in 1...2 {
            openTab("Search")
            see(element("search_screen"), "the Search tab")
            require(!keyboard.waitForExistence(timeout: 4), "no keyboard after tapping Search, time \(round)")
            shot("tab-\(round)")
            openTab("Home")
        }
        openTab("Search")
        enter("Ab", into: searchField, "the search field")
        see(element(identifierStartsWith: "search_reciter_row_"), "reciters for 'Ab'", timeout: 30)
        require(keyboard.exists, "the keyboard while typing")
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.42))
            .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)))
        gone(keyboard, "the keyboard to go when the results are dragged", timeout: 6)
        shot("dragged")
        see(element(identifierStartsWith: "search_reciter_row_"), "the results still there")
        require(searchField.value as? String == "Ab", "the words kept, not '\(searchField.value ?? "")'")
    }

    // MARK: - Swipes in sheets

    /// A swipe through the Mushaf settings that starts on a font must not choose that font.
    func testS_SwipesInASheetChooseNothing() {
        flow = "sheet-swipe"
        launch(["-BayaanOpenURL", "bayaan://quran/2/10", "-BayaanLanguage", "en"])
        see(readerTitle, "the Mushaf", timeout: 45)
        tap(button("Mushaf settings"), "the Mushaf settings button")
        let fonts = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'settings_format_'"))
        scrollTo(fonts.element(boundBy: 1), "the list of fonts", swipes: 25)
        // At its end the list is still springing back, and a finger put on it then is not a swipe's start.
        waitForStillScreen()
        let chosen = { fonts.allElementsBoundByIndex.first(where: \.isSelected)?.identifier ?? "none" }
        let before = chosen()
        require(before != "none", "a chosen font")
        for index in 0..<fonts.count {
            let row = fonts.element(boundBy: index)
            guard row.exists, row.isHittable, !row.isSelected else { continue }
            let start = row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            // Up and back, so that the rows stay on the screen.
            start.press(forDuration: 0.1, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -110)))
            waitForStillScreen()
            require(chosen() == before, "\(before) to stay chosen after a swipe over row \(index), not \(chosen())")
            let back = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            back.press(forDuration: 0.1, thenDragTo: back.withOffset(CGVector(dx: 0, dy: 110)))
            waitForStillScreen()
            require(chosen() == before, "\(before) to stay chosen after the swipe back, not \(chosen())")
        }
        // A tap still chooses.
        let other = fonts.element(boundBy: fonts.element(boundBy: 0).identifier == before ? 1 : 0)
        // The swipes need not end where they began, and a tap aimed below the screen closes the sheet.
        scrollTo(other, "another font", bottomMargin: 60)
        tap(other, "another font")
        require(waitUntil(10) { chosen() != before }, "the tapped font to be chosen")
        shot("tapped")
    }

    /// Above a page of Collection the reciter opens in a sheet. A finger that drifts while it moves sideways
    /// still changes the rewayah there, and a scroll starts no surah.
    func testT_SwipesInTheReciterSheet() {
        flow = "reciter-sheet"
        openMishary()
        play(surah: 2)
        miniPlayerButton.tap()
        require(waitUntil(10) { miniPlayerButton.label == "Play" }, "the player to wait")
        openTab("Collection")
        tap(element("collection_category_playlists"), "Playlists in Collection")
        see(element("collection_playlists_screen"), "the list of playlists")
        waitForStillScreen()
        openPlayer()
        tap(element("player_options_button"), "the options of the player")
        tap(element("player_option_go_to_reciter"), "Go to Reciter")
        see(element("reciter_detail_screen"), "the reciter's page")
        let done = button("Done")
        see(done, "Done above the reciter's page, which is a sheet here")
        chooseReciterTab("Hafs")
        waitForStillScreen()

        let hafs = reciterTab("Hafs")
        let other = reciterTab("Kisa")
        require(waitUntil(10) { hafs.isSelected }, "Hafs to be selected")
        let toOther: CGFloat = other.frame.midX > hafs.frame.midX ? -160 : 160
        shot("sheet")
        swipeSheet(across: toOther, down: 40)
        require(waitUntil(5) { other.isSelected && !hafs.isSelected }, "the other rewayah after a sideways swipe that drifts down")
        shot("other-rewayah")
        waitForStillScreen()
        swipeSheet(across: -toOther, down: -40)
        require(waitUntil(5) { hafs.isSelected && !other.isSelected }, "Hafs after a sideways swipe back that drifts up")

        waitForStillScreen()
        for _ in 0..<3 {
            swipeSheet(across: 0, down: -110)
            waitForStillScreen()
        }
        shot("scrolled")
        swipeSheet(across: 0, down: 110)
        waitForStillScreen()
        require(hafs.isSelected, "Hafs to stay selected while the page scrolls")
        tap(done, "Done")
        gone(done, "the sheet to close")
        // A surah that starts needs a moment to show.
        waitUntil(4) { false }
        require(
            miniPlayer.label.hasPrefix("Al-Baqarah") && miniPlayerButton.label == "Play",
            "no surah to start by a swipe, not \(miniPlayer.label) with '\(miniPlayerButton.label)'"
        )
        shot("closed")
    }

    private func reciterTab(_ rewayah: String) -> XCUIElement {
        app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH 'reciter_tab_' AND label CONTAINS %@", rewayah)
        ).firstMatch
    }

    private func swipeSheet(across: CGFloat, down: CGFloat) {
        let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6))
        middle.press(forDuration: 0.1, thenDragTo: middle.withOffset(CGVector(dx: across, dy: down)))
    }

    // MARK: - Bars below iOS 26

    /// A touch beside the buttons of the floating bars must not reach the list behind them. iOS gives such a
    /// touch to the button next to it, so the player or a tab may open, but no surah may start.
    func testP_BarsKeepTheirTouches() throws {
        if #available(iOS 26.0, *) { throw XCTSkip("The system draws the bars on iOS 26") }
        flow = "bars"
        openMishary()
        play(surah: 2)
        for bar in ["bayaan_mini_player_container", "bayaan_phone_tab_bar"] {
            for (side, x) in [("left", 0.012), ("right", 0.988)] {
                // After a start the player waits, so a surah that starts shows at once.
                openMishary()
                seeMiniPlayer("Al-Baqarah")
                require(miniPlayerButton.label == "Play", "the player to wait, not '\(miniPlayerButton.label)'")
                waitForStillScreen()
                let frame = element(bar).frame
                element(bar).coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
                waitUntil(4) { false }
                shot("\(bar == "bayaan_phone_tab_bar" ? "tabs" : "player")-\(side)")
                let close = element("player_close_button")
                if close.exists, close.isHittable {
                    close.tap()
                    waitForStillScreen()
                }
                // The button at the right edge of the mini player is Play itself.
                if bar == "bayaan_mini_player_container", side == "right" {
                    require(miniPlayer.label.hasPrefix("Al-Baqarah"), "Al-Baqarah in the player, not \(miniPlayer.label)")
                } else {
                    require(
                        miniPlayer.label.hasPrefix("Al-Baqarah") && miniPlayerButton.label == "Play",
                        "nothing to start after a touch at the \(side) of \(bar) \(frame), not \(miniPlayer.label)"
                    )
                }
            }
        }
    }

    private func askToUnloveAll() {
        tap(element("collection_header_options_button"), "the options of Loved", timeout: 30)
        tap(button(containing: "Unlove All Surahs"), "Unlove All Surahs in the menu")
    }
}
