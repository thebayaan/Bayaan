// @ai-generated
import UIKit
import XCTest

/// Faults the older app once had in its reader, looked for here on an iPhone. One test is one flow.
@MainActor
final class AppWalkReadingMoreUITests: AppWalkReadingCase {
    /// Starts the app with a link; `openWhileRunning` keeps the app that runs.
    private func visit(_ link: String) {
        guard let url = URL(string: link) else { return require(false, "a link from \(link)") }
        app.open(url)
        _ = app.wait(for: .runningForeground, timeout: 30)
    }

    // MARK: - First start

    /// First by name: `walk-ios.sh` removes the app, so this is the first start after an installation, while
    /// the bundled translations and tafseer are still being installed.
    func testA0_FirstStart() throws {
        flow = "m0"
        launch(["-BayaanStartMushafPage", "50", "-BayaanLanguage", "en", "-BayaanSkipWhatsNew"])
        see(readerTitle, "the reader on the first start", timeout: 90)
        let verse = longPressVerse(atHeight: 0.5)
        shot("menu")
        tap(element("verse_action_translation"), "Translation on the first start")
        let words = try XCTUnwrap(try QuranFiles.translations(of: verse).first)
        shot("translation-at-once")
        note(waitUntil(90) { sheetShows(words) }, "the translation of \(verse) does not appear by itself")
        shot("translation")
        tap(element("verse_actions_back"), "Back to the verse sheet")
        tap(element("verse_action_tafseer"), "Tafseer on the first start")
        // Without Arabic: the verse itself stands above the tafseer and can be as long.
        note(waitUntil(90) { hasText("(?s)[^\\u0600-\\u06FF]{150,}") }, "the tafseer of \(verse) stays empty")
        shot("tafseer")
        tap(element("verse_actions_back"), "Back to the verse sheet")
        dismissVerseSheet()
        choosing("settings_view_list")
        note(waitUntil(60) { sheetShows(words) }, "the list has no translation of \(verse)")
        shot("list")
        resetReader()
        report()
    }

    /// The start of the text: a footnote number can lie further in.
    private func sheetShows(_ words: String) -> Bool {
        let wanted = String(QuranFiles.latin(words).prefix(20))
        return app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "(?s).{20,}"))
            .allElementsBoundByIndex.contains { QuranFiles.latin($0.label).contains(wanted) }
    }

    // MARK: - a) A link while a sheet covers the reader

    func testA_LinksOverSheets() {
        flow = "ma"
        // It has taken most of the usual six minutes on a busy Mac.
        executionTimeAllowance = 600
        start(page: 50)
        resetReader()
        openSettings()
        followLink(to: 76, over: element("settings_view_classic"), "the Mushaf settings")
        _ = longPressVerse(atHeight: 0.5)
        followLink(to: 255, over: element("verse_action_bookmark"), "the verse sheet")
        tap(element("mushaf_toolbar_search"), "Search in the reader")
        see(element("quick_jump_tab_surah"), "Quick Jump")
        // The keyboard comes a moment after the sheet, and drags before it have nothing to close.
        note(app.keyboards.firstMatch.waitForExistence(timeout: 20), "Quick Jump from the toolbar's search has no keyboard")
        // The heading of the juz stays above the rows that pass under it, and a drag closes the keyboard.
        let window = app.windows.firstMatch
        for _ in 0..<2 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.58))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
        }
        waitForStillScreen()
        note(!app.keyboards.firstMatch.exists, "the keyboard stays over the list of Quick Jump that is scrolled")
        shot("pinned-heading")
        followLink(to: 604, over: element("quick_jump_tab_surah"), "Quick Jump")
        report()
    }

    private func followLink(to page: Int, over sheet: XCUIElement, _ name: String) {
        openWhileRunning("bayaan://mushaf?page=\(page)")
        notePage(page, "after a link over \(name)")
        note(waitUntil(10) { !sheet.exists }, "\(name) still covers the page a link opened")
        shot("link-\(page)")
        if sheet.exists { start(page: page) }
    }

    // MARK: - b) The short first pages on the side

    func testB_FirstPagesInLandscape() {
        flow = "mb"
        start(page: 1)
        resetReader()
        for direction in ["horizontal", "vertical"] {
            for page in [1, 2] {
                start(page: page)
                if page == 1 { choosing("settings_scroll_\(direction)") }
                turn(.landscapeLeft)
                // The page is empty while its lines are shaped for the new width, as in RN.
                let turnedAt = Date()
                var looks = 0
                let hasText = waitUntil(20) {
                    looks += 1
                    return pageInk().share > 0.01
                }
                // A look alone can take a busy Mac ten seconds, so a page that had its text at once is in time.
                let seconds = looks == 1 ? 0 : Date().timeIntervalSince(turnedAt)
                waitForStillScreen()
                shot("\(direction)-page-\(page)")
                note(hasText, "page \(page) is empty or starts below the screen, \(direction)")
                note(seconds < 10, "page \(page) stayed empty for \(Int(seconds)) s after the turn, \(direction)")
                turn(.portrait)
            }
        }
        resetReader()
        report()
    }

    // MARK: - c) The last line of a page

    /// Marks below these last lines were once cut off. The pictures are the point.
    private let lastLines = [50, 248, 378, 525]

    func testC1_LastLinesMadani() { walkLastLines("mc1", ["dk_v1", "dk_v2"]) }

    func testC2_LastLinesIndoPakAndPrinted() { walkLastLines("mc2", ["dk_indopak", "qcf_v2"]) }

    private func walkLastLines(_ name: String, _ formats: [String]) {
        flow = name
        executionTimeAllowance = 600
        start(page: 50)
        resetReader()
        for format in formats {
            choosing("settings_format_\(format)")
            for page in lastLines {
                start(page: page)
                pageShot("\(format)-page-\(page)")
            }
        }
        resetReader()
        report()
    }

    func testC3_LastLinesInLandscape() {
        flow = "mc3"
        executionTimeAllowance = 600
        start(page: 50)
        resetReader()
        for format in ["dk_v1", "qcf_v2"] {
            choosing("settings_format_\(format)")
            for page in lastLines {
                start(page: page)
                turn(.landscapeLeft)
                for _ in 0..<3 { app.swipeUp() }
                waitForStillScreen()
                shot("\(format)-page-\(page)-end")
                notePage(page, "at the end of \(page) on its side")
                turn(.portrait)
            }
        }
        resetReader()
        report()
    }

    // MARK: - d) Lines that once ended beside the margin

    func testD_LinesReachTheMargins() {
        flow = "md"
        start(page: 100)
        resetReader()
        pageShot("hafs-page-100")
        start(page: 6)
        openSettings()
        pickRewayah("shubah")
        closeSettings()
        note(waitUntil(20) { readerTitleText.contains("Shu") }, "the header does not say Shu'bah: '\(readerTitleText)'")
        pageShot("shubah-page-6")
        resetReader()
        report()
    }

    // MARK: - e) A word over a recitation

    func testE_WordPausesTheRecitation() {
        flow = "me"
        start(page: 42)
        resetReader()
        tap(element("mushaf_toolbar_play"), "Play in the reader's toolbar")
        confirmPlayback()
        require(waitUntil(60) { !recitedVerse().isEmpty }, "a verse to be recited")
        let recitation = element("mushaf_toolbar_play_pause")
        note(waitUntil(20) { recitation.label.hasPrefix("Pause") }, "the button of a running recitation says '\(recitation.label)'")
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).press(forDuration: 1.2)
        tap(element("verse_action_word_study"), "Word Study over a recitation")
        let word = element("word_study_play_word")
        scrollTo(word, "Play of the first word", bottomMargin: 120)
        word.tap()
        shot("word")
        tap(element("verse_actions_back"), "Back to the verse sheet")
        dismissVerseSheet()
        if !recitation.exists { app.windows.firstMatch.tap() }
        see(recitation, "the paused recitation in the toolbar")
        let verse = recitedVerse()
        // Long after the word has ended.
        let resumed = waitUntil(12) { recitation.label.hasPrefix("Pause") || recitedVerse() != verse }
        note(!resumed, "the recitation went on after the word: '\(recitation.label)', \(recitedVerse())")
        shot("paused")
        report()
    }

    // MARK: - f) A link to elsewhere starts the app that was left in the reader

    func testF_LinkStartsTheAppElsewhere() {
        flow = "mf"
        start(page: 77)
        XCUIDevice.shared.press(.home)
        require(waitUntil(60) { app.state != .runningForeground }, "the app to leave the screen")
        app.terminate()
        require(waitUntil(20) { app.state == .notRunning }, "the app to end")
        // As the system does it for a widget.
        visit("bayaan://adhkar/morning-adhkar")
        let target = element(identifierStartsWith: "dhikr_")
        note(target.waitForExistence(timeout: 60), "the link does not lead to the morning adhkar")
        note(!readerTitle.exists, "the reader covers what the link opened")
        shot("adhkar")
        report()
    }

    // MARK: - g) The scrolling list opens where the reader was

    func testG_ScrollingListKeepsItsPlace() {
        flow = "mg"
        start(page: 50)
        resetReader()
        openSettings()
        choose("settings_view_list")
        choose("settings_scroll_vertical")
        closeSettings()
        waitForStillScreen()
        noteTopOfPage50("after changing to the list")
        shot("changed")
        restart()
        waitForStillScreen()
        noteTopOfPage50("after a restart")
        shot("restarted")
        openWhileRunning("bayaan://mushaf?page=300")
        notePage(300, "after a link in the list")
        openWhileRunning("bayaan://mushaf?page=50")
        notePage(50, "after a link back")
        waitForStillScreen()
        noteTopOfPage50("after a link back")
        shot("link-back")
        // The list does not hold on to its verse against the reader.
        app.swipeUp()
        waitForStillScreen()
        let first = element("reading_list_badge_3:1")
        note(!first.exists || first.frame.maxY < 60, "the list went back to 3:1 after a swipe")
        shot("swiped")
        resetReader()
        report()
    }

    // MARK: - h) Following the recitation

    func testH_RecitationTurnsThePage() {
        flow = "mh"
        start(page: 50)
        resetReader()
        // Once a reciter is chosen, Play from Here goes on to the end of the surah.
        tap(element("mushaf_toolbar_play"), "Play in the reader's toolbar")
        confirmPlayback()
        note(waitUntil(60) { !recitedVerse().isEmpty }, "the page is not recited")
        stopReciting()
        // Near the end of the page, in a surah that goes on.
        let verse = longPressVerse(atHeight: 0.84)
        tap(element("verse_action_play"), "Play from Here at \(verse)")
        // A busy Mac can look first when the chosen verse is over, so the one after it will do.
        let parts = verse.split(separator: ":").compactMap { Int($0) }
        let following = parts.count == 2 ? "\(parts[0]):\(parts[1] + 1)" : verse
        note(waitUntil(60) { [verse, following].contains(recitedVerse()) }, "the recitation is at '\(recitedVerse())', not at \(verse)")
        pageShot("playing")
        let turned = waitUntil(150) { pageTitle(51).exists }
        note(turned, "the reader stays on '\(readerTitleText)' while \(recitedVerse()) is recited")
        pageShot("turned")
        stopReciting()
        report()
    }

    // MARK: - i) Under a verse of the list

    func testI_ListExtras() throws {
        flow = "mi"
        openList(page: 42)
        openSettings()
        set("settings_show_transliteration_toggle", on: true)
        set("settings_show_translation_toggle", on: true)
        closeSettings()
        scrollTo(element("reading_list_options_2:255"), "2:255", from: 0.6, to: 0.4)
        note(shows(latin: try QuranFiles.transliteration(of: "2:255")), "2:255 does not have its transliteration")
        let editions = try QuranFiles.translations(of: "2:255")
        note(editions.contains { shows(latin: $0) }, "2:255 does not have its translation")
        shot("kursi")
        restart()
        note(waitUntil(20) { screen().contains { QuranFiles.latin($0.label).count > 60 } }, "the texts are gone after a restart")

        // The first translation of the Quran has two notes in Saheeh International; The Clear Quran, which a new
        // install reads, has none to open.
        chooseInSettings(translation: "saheeh")
        start(page: 1)
        note(shows(latin: try QuranFiles.transliteration(of: "1:1")), "1:1 does not have its transliteration")
        let first = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH[c] %@ AND label CONTAINS %@", "In the name of All", "[1]")).firstMatch
        if first.waitForExistence(timeout: 10) {
            let open = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Footnote ")).firstMatch
            for step in 4..<19 where !open.exists {
                first.coordinate(withNormalizedOffset: CGVector(dx: Double(step) * 0.05, dy: 0.25)).tap()
                _ = open.waitForExistence(timeout: 1)
            }
            note(open.exists, "no footnote opens")
            let notes = try QuranFiles.footnotes(of: "1:1")
            note(notes.contains { shows(latin: $0) }, "the footnote has another text")
            shot("footnote")
        } else {
            note(false, "1:1 has no footnote numbers when the app opens on the list")
            shot("no-footnote")
        }

        openSettings()
        set("settings_show_transliteration_toggle", on: false)
        choose("settings_view_classic")
        closeSettings()
        chooseInSettings(translation: "clear-quran")
        report()
    }

    /// Takes an edition on the Translations page as the only one the verses show.
    private func chooseInSettings(translation edition: String) {
        openSettingsTab()
        openSettingsPage("translations")
        tap(element("translation_row_\(edition)"), "\(edition) on the Translations page")
    }

    // MARK: - j) Recitation, as far as it goes without a microphone

    func testJ_RecitationSheets() {
        flow = "mj"
        for sheet in ["summary", "history", "practice"] {
            launch(["-BayaanStartMushafPage", "1", "-BayaanLanguage", "en", "-BayaanOpenRecitationSheet", sheet])
            waitForStillScreen()
            shot(sheet)
        }
        tap(button("Show the ayah"), "Show the ayah in Practice")
        shot("practice-ayah")
        let verse = (try? QuranFiles.verses(ofSurah: 1, in: "hafs")[1]?.text) ?? ""
        let shown = element("recitation_practice_ayah_text")
        see(shown, "the words in Practice")
        note(!verse.isEmpty, "the file has no 1:1")
        note(QuranFiles.letters(shown.label) == QuranFiles.letters(verse), "Practice shows '\(shown.label)', the file has '\(verse)'")
        report()
    }

    // MARK: - k) The study pages at the size of the phone

    func testK_StudyPages() {
        flow = "mk"
        openList(page: 42)
        // 2:255 has no similar verses.
        openVerseInList("2:254")
        versePage("similar", "similar-verses") {}
        dismissVerseSheet()
        openVerseInList("2:255")
        versePage("translation", "translation") {
            // The verse itself stands above the translations and is longer than 100 letters.
            let editions = (try? QuranFiles.translations(of: "2:255")) ?? []
            note(editions.contains { shows(latin: $0) }, "2:255 has no translation")
            tapEmptyPartOfEdition()
        }
        versePage("wbw", "word-by-word") {}
        versePage("word_study", "word-study") {
            scrollTo(element("word_study_play_word"), "the card of the first word", bottomMargin: 120)
            shot("word-card")
            for part in ["end", "end-2"] {
                for _ in 0..<2 { app.windows.firstMatch.swipeUp() }
                shot("word-\(part)")
            }
            note(element("word_study_next_word").isHittable, "Next word cannot be reached")
        }
        dismissVerseSheet()
        choosing("settings_view_classic")
        report()
    }

    /// A row answers over its whole width, not only on its words.
    private func tapEmptyPartOfEdition() {
        func start(_ label: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label)).firstMatch
        }
        tap(start("Edit ("), "Edit above the translations")
        let row = start("Saheeh International")
        see(row, "Saheeh International among the editions")
        shot("editions")
        let gap = row.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.5))
        gap.tap()
        tap(start("Done"), "Done above the translations")
        note(start("Edit (2)").waitForExistence(timeout: 5), "a tap beside the words of Saheeh International does not choose it")
        if start("Edit (2)").exists {
            tap(start("Edit (2)"), "Edit again")
            // The second active edition pushed the row down.
            scrollTo(row, "Saheeh International again", bottomMargin: 180, from: 0.75, to: 0.6)
            gap.tap()
            tap(start("Done"), "Done again")
        }
    }
}
