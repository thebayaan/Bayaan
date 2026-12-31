// @ai-generated
import UIKit
import XCTest

/// Uses the app on an iPhone the way a person does, and checks what the screen shows afterwards.
/// One test is one flow; XCTest runs them by name.
@MainActor
final class AppWalkUITests: AppWalkCase {
    // MARK: - a) First start

    func testA_FirstStartAndPlay() {
        flow = "a"
        launch(["-BayaanLanguage", "en"])
        passWelcome()
        // An earlier run may have been left in the reader, which a start without arguments restores.
        if readerTitle.waitForExistence(timeout: 3) { leaveReader() }
        openTab("Home")
        see(element("home_scroll_view"), "Home", timeout: 30)
        shot("home")

        openFirstReciter()
        shot("reciter")
        let surah = playFromReciter(surah: 2)
        shot("mini-player")

        tap(miniPlayer, "the mini player")
        let playPause = element("player_play_pause_button")
        see(playPause, "the full player", timeout: 30)
        let title = element("player_surah_name")
        require(title.waitForExistence(timeout: 15) && title.label == surah, "the full player to name \(surah)")
        require(waitUntil(30) { playPause.label == "Pause" }, "the player to be playing")
        require(waitUntil(30) { !elapsedText().isEmpty }, "an elapsed time")
        let start = elapsedText()
        require(waitUntil(60) { elapsedText() != start }, "the elapsed time to move from \(start)")
        shot("player-playing")

        tap(playPause, "Pause in the full player")
        require(waitUntil(15) { playPause.label == "Play" }, "the player to be paused")
        waitForStillScreen()
        let paused = elapsedText()
        require(!waitUntil(3) { elapsedText() != paused }, "the elapsed time to stay at \(paused) while paused")
        shot("player-paused")

        tap(element("player_close_button"), "the button that minimises the player")
        let close = element("player_close_button")
        require(
            waitUntil(20) { !(playPause.exists && playPause.isHittable) && !(close.exists && close.isHittable) },
            "the full player to close"
        )
        // What follows uses the page behind. Whether VoiceOver finds a leftover control, only a person can tell.
        if playPause.exists { print("by hand: the closed player's controls are still in the accessibility tree") }
        seeMiniPlayer(surah)

        let screens = [
            ("Surahs", "surahs_screen"),
            ("Collection", "collection_root_screen"),
            ("Settings", "settings_root_view"),
            ("Search", "search_screen"),
        ]
        for (tab, screen) in screens {
            openTab(tab)
            see(element(screen), "the screen of the \(tab) tab")
            seeMiniPlayer(surah)
            shot("tab-\(tab)")
        }
        openTab("Home")
        seeMiniPlayer(surah)
        require(miniPlayerButton.label == "Play", "the mini player still paused")
        shot("tab-Home")
    }

    /// The script removes the app before the walk, so there the welcome has to appear.
    private func passWelcome() {
        let isCleanInstall = ProcessInfo.processInfo.environment["BAYAAN_WALK_CLEAN_INSTALL"] == "1"
        let skip = element("whats_new_onboarding_skip")
        guard skip.waitForExistence(timeout: isCleanInstall ? 60 : 10) else {
            require(!isCleanInstall, "the welcome on the first start")
            return
        }
        shot("welcome")
        tap(skip, "Skip on the welcome")
        gone(skip, "the welcome to close")
    }

    private func playFromReciter(surah number: Int) -> String {
        let row = element("reciter_surah_row_\(number)")
        scrollTo(row, "surah \(number) of the reciter")
        let name = surahName(ofRow: row.label)
        for _ in 0..<2 {
            if row.exists, row.isHittable { row.tap() }
            // The list swallows a tap that comes while it still moves.
            let plays = waitUntil(30) {
                miniPlayer.exists && miniPlayer.label.hasPrefix(name)
                    && miniPlayerButton.exists && miniPlayerButton.label == "Pause"
            }
            if plays { return name }
        }
        require(false, "\(name) to play after a tap on its row")
        return name
    }

    private func elapsedText() -> String {
        element("player_scrubber").value as? String ?? ""
    }

    // MARK: - b) Bookmark

    func testB_Bookmark() {
        flow = "b"
        openReader(page: 3)
        ensureHafs()
        shot("page-3")
        let verse = bookmarkVerse(atHeight: 0.45)
        // Away from the page, so that the bookmark has to bring it back.
        turnPage(to: 4)
        leaveReader()

        openTab("Collection")
        tap(element("collection_category_bookmarks"), "Bookmarks in Collection")
        see(element("collection_bookmarks_screen"), "the list of bookmarks")
        let card = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", " \(verse)")).firstMatch
        scrollTo(card, "the bookmark of \(verse)")
        shot("bookmarks")
        card.tap()
        seeReader(page: 3)
        shot("opened-from-bookmark")
    }

    private func ensureHafs() {
        if !readerTitle.label.hasSuffix("Hafs") { chooseRewayah("hafs") }
    }

    // MARK: - c) Note and highlight

    func testC_NoteAndHighlight() {
        flow = "c"
        openReader(page: 3)
        ensureHafs()
        let token = unique("Note")
        let noted = addNote(token, atHeight: 0.35)

        require(longPressVerse(atHeight: 0.35) == noted, "the same verse, \(noted), from the same point")
        tap(element("verse_action_note"), "Add Note in the verse sheet")
        let saved = app.buttons.matching(
            NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "verse_existing_note_", token)
        ).firstMatch
        scrollTo(saved, "the saved note under the verse", bottomMargin: 30, from: 0.32, to: 0.18)
        shot("note-reopened")
        saved.tap()
        let editor = app.textViews["verse_note_draft_editor"]
        require(waitUntil(15) { editor.value as? String == token }, "the editor to hold '\(token)' again")
        let update = element("verse_note_save_cta")
        scrollTo(update, "Update Note", bottomMargin: 30, from: 0.32, to: 0.18)
        tap(update, "Update Note")
        gone(editor, "the verse sheet to close after Update Note")

        highlight(atHeight: 0.6)

        leaveReader()
        openTab("Collection")
        tap(element("collection_category_notes"), "Notes in Collection")
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", token)).firstMatch
        scrollTo(card, "the note \(token) in Collection")
        shot("notes")
        card.tap()
        let field = app.textViews["verse_note_editor_field"]
        see(field, "the note's editor")
        require(waitUntil(15) { field.value as? String == token }, "the note's text '\(token)'")
        shot("note-in-collection")
        tap(button("Cancel"), "Cancel of the note's editor")
        gone(field, "the note's editor to close")
    }

    private func highlight(atHeight height: CGFloat) {
        var verse = longPressVerse(atHeight: height)
        let row = element("verse_action_highlight")
        if row.label.contains("Remove") {
            tap(row, "Remove Highlight, left by an earlier run")
            gone(row, "the verse sheet to close after Remove Highlight")
            verse = longPressVerse(atHeight: height)
        }
        tap(row, "Highlight in the verse sheet")
        let color = element("verse_highlight_swatch_green")
        see(color, "the highlight colours")
        shot("highlight-colors")
        tap(color, "the green highlight")
        gone(color, "the verse sheet to close after a colour")
        waitForStillScreen()
        shot("highlighted-page")

        require(longPressVerse(atHeight: height) == verse, "the same verse, \(verse), from the same point")
        require(waitUntil(15) { row.label.contains("Remove Highlight") }, "the sheet to offer Remove Highlight")
        shot("highlight-kept")
        closeVerseSheet(number: verse)
    }

    // MARK: - d) Search

    func testD_Search() {
        flow = "d"
        // Ayahs are found by their Arabic text only, as in the old app.
        searchAndOpenAyah("رحمة", name: "one-word")
        searchAndOpenAyah("رب العالمين", name: "two-words")
    }

    private func searchAndOpenAyah(_ query: String, name: String) {
        launch(["-BayaanStartTab", "search", "-BayaanLanguage", "en"])
        let field = searchField
        see(field, "the search field", timeout: 30)
        enter(query, into: field, "the search field")
        let hit = element(identifierStartsWith: "search_verse_hit_")
        see(hit, "ayahs for '\(query)'", timeout: 30)
        shot("results-\(name)")
        scrollTo(hit, "the first ayah for '\(query)'", from: 0.45, to: 0.2)
        hit.tap()
        require(readerTitle.waitForExistence(timeout: 30), "the Mushaf to open from the ayah")
        shot("opened-\(name)")
    }

    // MARK: - e) Theme and language

    func testE_ThemeAndLanguage() {
        flow = "e"
        launch(["-BayaanStartTab", "settings", "-BayaanLanguage", "en"])
        let light = element("settings_theme_picker_light")
        let dark = element("settings_theme_picker_dark")
        tap(light, "Light in Settings", timeout: 30)
        require(waitUntil(10) { light.isSelected }, "Light to be selected")
        waitForStillScreen()
        let lightness = screenBrightness()
        shot("light")
        tap(dark, "Dark in Settings")
        require(waitUntil(10) { dark.isSelected }, "Dark to be selected")
        require(waitUntil(10) { screenBrightness() < lightness - 0.3 }, "the screen to turn dark")
        shot("dark")

        // iOS owns the app's language: the choice leads to the Settings app, which reopens the app.
        let language = element("settings_row_language")
        scrollTo(language, "Language in Settings")
        language.tap()
        see(element("language_option_en"), "the Language page")
        require(element("language_option_en").isSelected, "English to be selected")
        tap(element("language_option_ar"), "Arabic on the Language page")
        let alert = app.alerts["Change language in Settings"]
        see(alert, "the alert that sends to the Settings app")
        shot("language-alert")
        tap(alert.buttons["Cancel"], "Cancel of the alert")
        gone(alert, "the alert to close")

        // As iOS reopens the app once Arabic is picked in Settings.
        launch(["-AppleLanguages", "(ar)", "-BayaanStartTab", "settings", "-BayaanLanguage", "system"])
        see(tabButton("الإعدادات"), "the Settings tab in Arabic", timeout: 30)
        see(app.staticTexts["المظهر"].firstMatch, "the Appearance header in Arabic")
        require(dark.waitForExistence(timeout: 15) && dark.label.contains("داكن") && dark.isSelected, "Dark, in Arabic, still selected")
        shot("arabic-settings")
        openTab("الرئيسية")
        see(element("home_scroll_view"), "Home in Arabic")
        shot("arabic-home")

        launch(["-BayaanStartTab", "settings", "-BayaanLanguage", "en"])
        see(tabButton("Settings"), "the Settings tab in English again", timeout: 30)
        require(dark.waitForExistence(timeout: 15) && dark.isSelected, "Dark to be kept")
        // Back to the theme of a new install, so that the later flows look as usual.
        let auto = element("settings_theme_picker_system")
        tap(auto, "Auto in Settings")
        require(waitUntil(10) { auto.isSelected }, "Auto to be selected")
        shot("english-again")
    }

    /// The mean of the screen's colours, from 0 for black to 1 for white.
    private func screenBrightness() -> Double {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        pixels.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress,
                width: side,
                height: side,
                bitsPerComponent: 8,
                bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        }
        var sum = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            sum += Int(pixels[index]) + Int(pixels[index + 1]) + Int(pixels[index + 2])
        }
        return Double(sum) / Double(side * side * 3 * 255)
    }

    // MARK: - k) Pages of a tab that was not the first on screen

    func testK1_CollectionOpenedLater() {
        flow = "k1"
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        see(element("home_scroll_view"), "Home", timeout: 30)
        openTab("Collection")
        tap(element("collection_category_playlists"), "Playlists in Collection")
        see(element("collection_playlists_screen"), "the list of playlists")
        shot("playlists")
    }

    func testK2_SettingsOpenedLater() {
        flow = "k2"
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        see(element("home_scroll_view"), "Home", timeout: 30)
        openTab("Settings")
        let language = element("settings_row_language")
        scrollTo(language, "Language in Settings")
        language.tap()
        see(element("language_option_en"), "the Language page")
        shot("language")
    }

    // MARK: - f) Playlist

    /// "Auto" while iOS changes between light and dark, as every evening. Apple's Settings app tells
    /// whether the simulator changed at all.
    func testE2_AutoFollowsTheSystem() {
        flow = "e2"
        defer { XCUIDevice.shared.appearance = .light }
        launch(["-BayaanStartTab", "settings", "-BayaanLanguage", "en"])
        let auto = element("settings_theme_picker_system")
        tap(auto, "Auto in Settings", timeout: 30)
        require(waitUntil(10) { auto.isSelected }, "Auto to be selected")
        let system = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        for (appearance, name) in [(XCUIDevice.Appearance.dark, "dark"), (.light, "light")] {
            func isRight() -> Bool { (screenBrightness() < 0.4) == (appearance == .dark) }
            XCUIDevice.shared.appearance = appearance
            let whileOpen = waitUntil(12, isRight)
            shot("\(name)-while-open")
            system.activate()
            let systemChanged = system.wait(for: .runningForeground, timeout: 20) && waitUntil(10, isRight)
            shot("\(name)-in-ios")
            require(systemChanged, "the Settings app of iOS to turn \(name), without which this says nothing about Bayaan")
            note(whileOpen, "Bayaan did not turn \(name) while it was open, though iOS did")
            app.activate()
            require(app.wait(for: .runningForeground, timeout: 20), "Bayaan in front again")
            // The switch from Settings, which already has the new appearance, can still be on the screen.
            see(auto, "Auto in Bayaan's Settings again")
            waitForStillScreen()
            note(waitUntil(10, isRight), "Bayaan is not \(name) after its return to the front either")
            shot("\(name)-back-in-front")
        }
        report()
    }

    func testF_PlaylistPlay() {
        flow = "f"
        let name = unique("Walk")
        createPlaylist(name)
        shot("playlist-made")

        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        openFirstReciter()
        let row = element("reciter_surah_row_3")
        scrollTo(row, "surah 3 of the reciter")
        let surah = surahName(ofRow: row.label)
        tap(element("reciter_surah_row_options_3"), "the options of \(surah)")
        tap(button(containing: "Add to Collection"), "Add to Collection in the menu")
        // The sheet host's identifier covers the one of the view inside it.
        let sheet = element("bayaan_sheet_select-playlist")
        see(sheet, "the sheet of playlists")
        let entry = sheet.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
        scrollTo(entry, "the playlist \(name) in the sheet", bottomMargin: 30)
        shot("add-to-playlist")
        entry.tap()
        gone(sheet, "the sheet of playlists to close")

        openPlaylists()
        let playlist = button(containing: name)
        scrollTo(playlist, "the playlist \(name)")
        playlist.tap()
        see(element("collection_playlist_detail_screen"), "the playlist's page")
        see(
            app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", surah)).firstMatch,
            "\(surah) in the playlist"
        )
        shot("playlist")
        tap(element("collection_header_play_button"), "Play All of the playlist")
        seeMiniPlayer(surah)
        require(waitUntil(60) { miniPlayerButton.exists && miniPlayerButton.label == "Pause" }, "\(surah) to be playing")
        shot("playlist-playing")
    }

    // MARK: - g) Range and rewayah

    func testG_RangeAndRewayah() {
        flow = "g"
        openReader(page: 3)
        ensureHafs()
        tap(element("mushaf_toolbar_play"), "Play in the reader's toolbar")
        let reciter = element("mushaf_audio_options_reciter")
        see(reciter, "the Playback Settings")
        let startingVerse = app.buttons.matching(
            NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Starting Verse", "2:")
        ).firstMatch
        see(startingVerse, "a range that starts on the page")

        tap(reciter, "the reciter row")
        enter("Mishary", into: app.textFields.firstMatch, "the reciter search")
        let choice = element("mushaf_reciter_picker_row")
        see(choice, "a reciter named Mishary", timeout: 30)
        shot("choose-reciter")
        choice.tap()
        require(waitUntil(20) { reciter.exists && reciter.label.contains("Mishary") }, "Mishary as the reciter")
        shot("range-and-reciter")
        tap(element("mushaf_audio_options_play_page"), "Play of the Playback Settings")
        gone(reciter, "the Playback Settings to close")

        // The glass toolbar has no text; its Pause button tells VoiceOver the verse being recited.
        let pause = element("mushaf_toolbar_play_pause")
        see(pause, "the reader's player bar", timeout: 60)
        func recited() -> String {
            guard pause.exists, let value = pause.value as? String,
                  let verse = value.range(of: "2:[0-9]+", options: .regularExpression)
            else { return "" }
            return String(value[verse])
        }
        require(waitUntil(60) { !recited().isEmpty }, "the recited verse; the button says '\(pause.value ?? "nothing")'")
        let first = recited()
        shot("playing")
        require(waitUntil(90) { !recited().isEmpty && recited() != first }, "the recitation to move on from \(first)")
        require(pause.label == "Pause", "the reader to be playing")
        shot("moved-on")
        tap(element("mushaf_toolbar_stop"), "Stop in the reader's toolbar")
        see(element("mushaf_toolbar_play"), "the idle toolbar")

        chooseRewayah("warsh")
        require(waitUntil(30) { readerTitleText.hasSuffix("Warsh") }, "the header to say Warsh, not '\(readerTitleText)'")
        waitForStillScreen()
        shot("warsh")
        // Back, so that the reader is as the other flows expect it.
        chooseRewayah("hafs")
        require(waitUntil(30) { readerTitleText.hasSuffix("Hafs") }, "the header to say Hafs again")
    }

    // MARK: - h) Restart

    func testH_Persistence() {
        flow = "h"
        let playlist = unique("Keep")
        createPlaylist(playlist)

        openReader(page: 3)
        ensureHafs()
        let verse = bookmarkVerse(atHeight: 0.45)
        let token = unique("Kept")
        addNote(token, atHeight: 0.45)
        turnPage(to: 4)
        shot("before-restart")
        XCUIDevice.shared.press(.home)
        require(waitUntil(60) { app.state != .runningForeground }, "the app to leave the screen")
        app.terminate()

        // Nothing here names a screen or a page, so the app has to remember both itself.
        launch(["-BayaanSkipWhatsNew", "-BayaanLanguage", "en"])
        seeReader(page: 4)
        shot("restored-page")
        leaveReader()

        openCollection("bookmarks")
        let bookmark = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", " \(verse)")).firstMatch
        scrollTo(bookmark, "the bookmark of \(verse) after a restart")
        shot("bookmark-kept")

        openCollection("notes")
        let note = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", token)).firstMatch
        scrollTo(note, "the note \(token) after a restart")
        shot("note-kept")

        openPlaylists()
        scrollTo(button(containing: playlist), "the playlist \(playlist) after a restart")
        shot("playlist-kept")
    }

    // MARK: - j) Accessibility

    /// Lists what the system's accessibility audit finds on the main screens. The list is to be read by
    /// a person: nothing in it, and no screen that could not be reached, fails the walk.
    func testJ1_AccessibilityOfTabs() {
        flow = "j1"
        let end = Date().addingTimeInterval(170)
        var lines: [String] = []
        for tab in ["home", "surahs", "search", "collection", "settings", "adhkar", "reciters"] {
            // A flow that runs out of time fails and loses its list.
            guard Date() < end else {
                lines.append("\(tab): no time left")
                continue
            }
            launch(["-BayaanStartTab", tab, "-BayaanLanguage", "en"])
            waitForStillScreen()
            lines += audit(tab)
        }
        keep(lines)
    }

    func testJ2_AccessibilityOfPages() {
        flow = "j2"
        var lines: [String] = []
        launch(["-BayaanStartTab", "player", "-BayaanLanguage", "en"])
        lines += audit("player", once: element("player_play_pause_button"))

        for section in ["bookmarks", "playlists"] {
            launch(["-BayaanStartTab", "collection", "-BayaanLanguage", "en"])
            let row = element("collection_category_\(section)")
            if row.waitForExistence(timeout: 30), row.isHittable { row.tap() }
            lines += audit(section, once: element("collection_\(section)_screen"))
        }

        launch(["-BayaanStartMushafPage", "3", "-BayaanLanguage", "en"])
        lines += audit("reader", once: element("mushaf_toolbar_play"))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)).press(forDuration: 1.2)
        lines += audit("verse sheet", once: element("verse_action_bookmark"))
        keep(lines)
    }

    private func keep(_ lines: [String]) {
        let list = XCTAttachment(string: lines.joined(separator: "\n"))
        list.name = "\(flow)-accessibility"
        list.lifetime = .keepAlways
        add(list)
    }

    private func audit(_ screen: String, once landmark: XCUIElement) -> [String] {
        guard landmark.waitForExistence(timeout: 30) else { return ["\(screen): not reached"] }
        waitForStillScreen()
        return audit(screen)
    }

    private func audit(_ screen: String) -> [String] {
        shot(screen.replacingOccurrences(of: " ", with: "-"))
        var lines: [String] = []
        do {
            try app.performAccessibilityAudit(for: [.sufficientElementDescription, .hitRegion, .elementDetection]) { issue in
                var place = "no element"
                // Reading an element that is gone would fail the test.
                if let element = issue.element, element.exists {
                    let frame = element.frame.integral
                    place = "type \(element.elementType.rawValue) id '\(element.identifier)' label '\(element.label)' "
                        + "at \(Int(frame.minX)),\(Int(frame.minY)) size \(Int(frame.width))x\(Int(frame.height))"
                }
                lines.append("\(screen): \(issue.compactDescription) | \(place)")
                return true
            }
        } catch {
            lines.append("\(screen): the audit stopped: \(error.localizedDescription)")
        }
        return lines.isEmpty ? ["\(screen): nothing found"] : lines
    }
}
