// @ai-generated
import UIKit
import XCTest

/// Uses the reader on an iPhone: every font, the list, the verse sheet's pages, ranges, search,
/// rewayat, recitation and coming back to a place. One test is one flow.
@MainActor
final class AppWalkReadingUITests: AppWalkReadingCase {
    // MARK: - a) Fonts

    func testA1_Madani() {
        flow = "ra1"
        executionTimeAllowance = 600
        walkFonts(["dk_v1", "dk_v2"])
    }

    func testA2_IndoPakAndPrinted() {
        flow = "ra2"
        walkFonts(["dk_indopak", "qcf_v2"])
    }

    private func walkFonts(_ formats: [String]) {
        start(page: 50)
        resetReader()
        for (index, format) in formats.enumerated() {
            if index > 0 { start(page: 50) }
            choosing("settings_format_\(format)")
            notePrinted(format, page: 50)
            pageShot("\(format)-page-50")
            turn(to: 51)
            notePrinted(format, page: 51)
            pageShot("\(format)-page-51")
            restart()
            notePage(51, "after a restart with \(format)")
            pageShot("\(format)-after-restart")
            openSettings()
            let row = element("settings_format_\(format)")
            bring(row, "the font \(format)")
            note(row.isSelected, "\(format) is not kept after a restart")
            choose("settings_format_dk_v1")
            closeSettings()
        }
        report()
    }

    /// The printed pages load a font for each page.
    private func notePrinted(_ format: String, page: Int) {
        guard format == "qcf_v2" else { return }
        note(element("qcf_page_canvas_\(page)").waitForExistence(timeout: 45), "the printed page \(page) did not appear")
    }

    // MARK: - b) List

    func testB_ListWithTajweed() {
        flow = "rb"
        executionTimeAllowance = 600
        start(page: 49)
        resetReader()
        openSettings()
        choose("settings_view_list")
        choose("settings_scroll_vertical")
        set("settings_tajweed_toggle", on: true)
        closeSettings()
        see(element("reading_list_scroll"), "the list of verses")
        note(app.staticTexts.matching(arabicText).firstMatch.waitForExistence(timeout: 15), "the list has no Arabic text")
        waitForStillScreen()
        shot("list-page-49")

        // Al-Baqarah ends on page 49 and Al Imran starts on page 50.
        scrollTo(element("reading_list_options_3:1"), "the first verse of Al Imran", swipes: 25)
        waitForStillScreen()
        shot("surah-border")
        let edge = element(identifierStartsWith: "reading_list_badge_").frame.minX

        restart()
        note(element("reading_list_scroll").waitForExistence(timeout: 20), "the list is not kept after a restart")
        waitForStillScreen()
        shot("after-restart")
        // The list opens by a jump to a row, which must not move it sideways.
        let edgeAfter = element(identifierStartsWith: "reading_list_badge_").frame.minX
        note(abs(edgeAfter - edge) < 1, "after a restart the list starts at \(edgeAfter), not at \(edge)")

        choosing("settings_scroll_horizontal")
        note(element("reading_list_pager").waitForExistence(timeout: 15), "the list does not turn sideways")
        shot("sideways")
        let before = readerTitleText
        app.swipeRight()
        note(waitUntil(15) { readerTitleText != before }, "a swipe does not turn the list from \(before)")
        waitForStillScreen()
        shot("sideways-turned")
        resetReader()
        report()
    }

    // MARK: - c) Vertical scrolling

    func testC_VerticalScrolling() {
        flow = "rc"
        start(page: 50)
        resetReader()
        choosing("settings_scroll_vertical")
        pageShot("page-50")
        let window = app.windows.firstMatch
        for _ in 0..<2 {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.75))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)))
        }
        // Between two pages, where the spacing of the lines shows.
        pageShot("between-pages")
        for _ in 0..<8 where pageTitle(50).exists {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.7)).press(
                forDuration: 0.05,
                thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.45)),
                withVelocity: .slow,
                thenHoldForDuration: 0.3
            )
        }
        note(pageTitle(51).exists || pageTitle(52).exists, "after scrolling down the header says '\(readerTitleText)'")
        pageShot("next-page")
        let kept = readerTitleText
        restart()
        note(waitUntil(15) { readerTitleText == kept }, "after a restart the header says '\(readerTitleText)', not '\(kept)'")
        pageShot("after-restart")
        resetReader()
        report()
    }

    // MARK: - d) Pages of the verse sheet

    func testD1_TranslationTafseerTheme() {
        flow = "rd1"
        executionTimeAllowance = 660
        openKursi()
        versePage("translation", "translation") {
            note(hasText("(?s).*Allah.*Living.*"), "the translation of 2:255 has other words: '\(longestText().prefix(80))'")
        }
        versePage("tafseer", "tafseer") {
            downloadTafseer()
        }
        versePage("theme", "theme") {
            note(hasText("Passage"), "the theme names no passage")
            note(hasText("2:[0-9]+.*"), "the theme has no verses")
        }
        dismissVerseSheet()
        choosing("settings_view_classic")
        report()
    }

    private func openKursi() {
        start(page: 42)
        resetReader()
        choosing("settings_view_list")
        openVerseInList("2:255")
        shot("menu")
    }

    /// Downloads the first tafseer that is not there yet and reads it.
    private func downloadTafseer() {
        tap(element("verse_content_settings"), "the settings of translations and tafaseer")
        tap(app.buttons["Tafaseer"].firstMatch, "the tab Tafaseer")
        let download = element(identifierStartsWith: "tafseer_download_")
        scrollTo(download, "a tafseer to download", bottomMargin: 60)
        let identifier = download.identifier
        shot("tafaseer")
        download.tap()
        note(waitUntil(300) { !element(identifier).exists && element(identifierStartsWith: "tafseer_delete_").exists }, "\(identifier) did not finish")
        shot("tafseer-downloaded")
        // The row was the download; now it makes the tafseer the active one.
        let row = element(identifier.replacingOccurrences(of: "tafseer_download_", with: "tafseer_row_"))
        if row.exists { row.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap() }
        tap(button("Close"), "Close of the settings")
        see(element("verse_actions_back"), "the tafseer again")
        waitForStillScreen()
        note(longestText().count > 150, "the tafseer of 2:255 is short: '\(longestText().prefix(80))'")
        note(button("Select Tafseer").exists || hasText("(?s).{150,}"), "the downloaded tafseer is not on offer")
        shot("tafseer-read")
    }

    func testD2_WordsAndPhrases() {
        flow = "rd2"
        openKursi()
        versePage("wbw", "word-by-word") {
            note(hasText("Word 1 of [0-9]+"), "word by word names no word")
            note(hasText("(?s).*Allah.*"), "word by word has no meaning for the first word")
        }
        versePage("word_study", "word-study") {
            let next = element("word_study_next_word")
            tap(next, "Next word in Word Study")
            note(hasText("(?s).*Word 2 of [0-9]+.*") || hasText("(?s).*word 2.*"), "Next does not lead to word 2")
            waitForStillScreen()
            shot("word-study-word-2")
            tap(element("word_study_tab_books"), "the books of Word Study")
            waitForStillScreen()
            note(app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "(?s).*[\\u0621-\\u064A].{80,}")).firstMatch.exists, "the books say nothing on 2:255")
            shot("word-study-books")
        }
        versePage("phrases", "shared-phrases") { noteRelatedVerses("shared phrases") }
        dismissVerseSheet()

        start(page: 2)
        openVerseInList("2:1")
        versePage("similar", "similar-verses") { noteRelatedVerses("similar verses") }
        dismissVerseSheet()
        choosing("settings_view_classic")
        report()
    }

    private func noteRelatedVerses(_ what: String) {
        // The verse of the sheet itself is named once.
        let references = app.descendants(matching: .any).matching(NSPredicate(format: "label MATCHES %@", "(?s)[0-9]+:[0-9]+.*"))
        note(waitUntil(10) { references.count > 1 }, "\(what): no other verse is named")
        note(app.descendants(matching: .any).matching(arabicText).count > 1, "\(what): the other verses have no text")
    }

    // MARK: - e) A second translation

    func testE_SecondTranslation() {
        flow = "re"
        executionTimeAllowance = 600
        start(page: 604)
        resetReader()
        openSettings()
        choose("settings_view_list")
        set("settings_show_translation_toggle", on: true)
        closeSettings()
        openVerseInList("112:1")
        tap(element("verse_action_translation"), "Translation in the verse sheet")
        tap(element("verse_content_settings"), "the settings of translations")
        let download = element("translation_download_en.pickthall")
        if download.waitForExistence(timeout: 10) {
            scrollTo(download, "Pickthall in the list of translations", bottomMargin: 60, swipes: 25)
            download.tap()
            note(waitUntil(90) { element("translation_delete_en.pickthall").exists }, "the translation did not finish downloading")
        }
        shot("translation-downloaded")
        tap(button("Close"), "Close of the settings")

        tap(button(containing: "Edit ("), "Edit of the translations")
        if !second.waitForExistence(timeout: 5) {
            let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@ AND NOT label BEGINSWITH %@", "Pickthall", "Switch")).firstMatch
            scrollTo(entry, "Pickthall among the available translations", bottomMargin: 60, from: 0.6, to: 0.4)
            entry.tap()
        }
        see(second, "a second translation in the list")
        shot("two-translations")
        let name = String(second.label.dropFirst("2. ".count))
        scrollTo(button("Move up · \(name)"), "Move up of \(name)", bottomMargin: 60, from: 0.4, to: 0.6)
        button("Move up · \(name)").tap()
        note(app.staticTexts["1. \(name)"].firstMatch.waitForExistence(timeout: 10), "\(name) did not move to the top")
        shot("moved-up")
        tap(element("verse_actions_back"), "Back to the verse sheet")
        dismissVerseSheet()

        waitForStillScreen()
        // Both lie under the verse, each with the name of its edition.
        note(hasText("(?s).*Pickthall.*"), "the list does not show Pickthall under the verse")
        shot("both-in-list")

        restart()
        openVerseInList("112:1")
        tap(element("verse_action_translation"), "Translation after the restart")
        tap(button(containing: "Edit ("), "Edit of the translations after the restart")
        note(app.staticTexts["1. \(name)"].firstMatch.waitForExistence(timeout: 10), "\(name) is not first any more after a restart")
        shot("order-after-restart")
        // The active translation, which is the first, has no Delete.
        scrollTo(button("Move down · \(name)"), "Move down of \(name)", bottomMargin: 60, from: 0.4, to: 0.6)
        button("Move down · \(name)").tap()
        note(app.staticTexts["2. \(name)"].firstMatch.waitForExistence(timeout: 10), "\(name) did not move down")
        tap(element("verse_actions_back"), "Back to the verse sheet")
        deletePickthall()
        dismissVerseSheet()
        waitForStillScreen()
        note(!app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Pickthall")).firstMatch.exists, "the list still shows the deleted Pickthall")
        note(app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", "He is All")).firstMatch.exists, "the other translation left the list too")
        shot("list-after-delete")
        choosing("settings_view_classic")
        report()
    }

    /// From the verse sheet, and back to it.
    private func deletePickthall() {
        tap(element("verse_action_translation"), "Translation in the verse sheet")
        tap(element("verse_content_settings"), "the settings of translations")
        let delete = element("translation_delete_en.pickthall")
        scrollTo(delete, "Delete of Pickthall", bottomMargin: 60, swipes: 25)
        delete.tap()
        let confirm = app.alerts.firstMatch
        see(confirm, "the question before deleting")
        shot("delete-question")
        tap(confirm.buttons["Delete"], "Delete of the question")
        note(element("translation_download_en.pickthall").waitForExistence(timeout: 15), "Pickthall is not on offer again after Delete")
        shot("translation-deleted")
        tap(button("Close"), "Close of the settings")
        tap(element("verse_actions_back"), "Back to the verse sheet")
    }

    private var second: XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "2. ")).firstMatch
    }

    // MARK: - f) Size and thickness

    func testF_SizeAndThickness() {
        flow = "rf"
        start(page: 50)
        resetReader()
        choosing("settings_text_weight_Normal")
        pageShot("normal")
        let thin = pageInk().share
        choosing("settings_text_weight_Bold")
        pageShot("bold")
        let thick = pageInk().share
        note(thick > thin * 1.05, "Bold draws no thicker: \(thick) against \(thin)")

        openSettings()
        choose("settings_text_weight_Normal")
        choose("settings_view_list")
        closeSettings()
        waitForStillScreen()
        shot("list-size-before")
        openSettings()
        let size = app.descendants(matching: .any).matching(
            NSPredicate(format: "label == %@ AND value MATCHES %@", "Arabic Font Size", "[0-9]+")
        ).firstMatch
        bring(size, "Arabic Font Size")
        let old = Int(size.value as? String ?? "") ?? 0
        for _ in 0..<2 { size.coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap() }
        note(waitUntil(5) { Int(size.value as? String ?? "") == min(old + 2, 10) }, "the size went from \(old) to \(size.value ?? "nothing")")
        shot("size-setting")
        closeSettings()
        waitForStillScreen()
        shot("list-size-after")
        openSettings()
        bring(size, "Arabic Font Size")
        for _ in 0..<2 { size.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.5)).tap() }
        choose("settings_view_classic")
        closeSettings()
        report()
    }

    // MARK: - g) A range

    func testG1_RangeMarkedAndPlayed() {
        flow = "rg1"
        start(page: 3)
        resetReader()
        let range = selectRange()
        shot("range-menu")

        if element("verse_action_highlight").label.contains("Remove") {
            element("verse_action_highlight").tap()
            gone(element("verse_action_highlight"), "the sheet to close after Remove Highlight")
            selectRange()
        }
        tap(element("verse_action_highlight"), "Highlight for \(range)")
        tap(element("verse_highlight_swatch_green"), "green")
        gone(element("verse_highlight_swatch_green"), "the sheet to close after a colour")
        pageShot("range-highlighted")

        note(selectRange() == range, "the same drag chose another range than \(range)")
        tap(element("verse_action_note"), "Add Note for the range")
        let editor = app.textViews["verse_note_draft_editor"]
        enter(unique("Range"), into: editor, "the note")
        let save = element("verse_note_save_cta")
        scrollTo(save, "Save Note", bottomMargin: 30, from: 0.32, to: 0.18)
        tap(save, "Save Note")
        gone(editor, "the sheet to close after Save Note")
        pageShot("range-noted")

        selectRange()
        tap(element("verse_action_play"), "Play Selection")
        confirmPlayback()
        note(waitUntil(60) { !recitedVerse().isEmpty }, "the selection does not play")
        let first = range.components(separatedBy: CharacterSet(charactersIn: "-–")).first ?? range
        note(recitedVerse() == first, "the recitation starts at \(recitedVerse()), not at \(first)")
        pageShot("range-playing")
        stopReciting()

        selectRange()
        tap(element("verse_action_highlight"), "Remove Highlight")
        report()
    }

    func testG2_RangeShared() {
        flow = "rg2"
        start(page: 3)
        resetReader()
        for (control, name) in [("share_as_image_button", "image"), ("share_as_text_button", "text")] {
            selectRange()
            let share = element("verse_action_share")
            for _ in 0..<4 where !share.isHittable { app.scrollViews["verse_actions_hub"].firstMatch.swipeUp() }
            tap(share, "Share for the range")
            see(element("share_card_preview_image"), "the preview of the card", timeout: 40)
            waitForStillScreen()
            shot("card-\(name)")
            let entry = element(control)
            scrollTo(entry, "Share as \(name)", bottomMargin: 40, from: 0.7, to: 0.4)
            entry.tap()
            let sheet = app.otherElements["ActivityListView"]
            note(sheet.waitForExistence(timeout: 30), "the system's share sheet does not open for the \(name)")
            waitForStillScreen()
            shot("shared-\(name)")
            // Started again, because the system's sheet has another close button on each iOS.
            start(page: 3)
        }
        report()
    }

    /// Long presses a verse and drags to a later one; returns the range that the sheet names.
    @discardableResult
    private func selectRange() -> String {
        see(element("mushaf_toolbar_play"), "the reader's toolbar", timeout: 30)
        let window = app.windows.firstMatch
        let row = element("verse_action_play")
        for _ in 0..<2 where !row.exists {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.32)).press(
                forDuration: 0.9,
                thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.56)),
                withVelocity: .slow,
                thenHoldForDuration: 0.4
            )
            _ = row.waitForExistence(timeout: 8)
        }
        see(row, "the verse sheet after a long press and a drag")
        let label = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]+ ?[-–] ?[0-9:]+")).firstMatch
        see(label, "a range in the title of the sheet")
        note(row.label.contains("Play Selection"), "the sheet of a range offers '\(row.label)'")
        return label.label
    }

    // MARK: - h) Search and jumps

    func testH_SearchAndJumps() {
        flow = "rh"
        start(page: 1)
        resetReader()
        search("2:255")
        shot("search-reference")
        tap(element("quick_jump_result_verse-2:255"), "2:255 in the results")
        notePage(42, "after a search for 2:255")
        pageShot("page-42")

        search("كهيعص")
        let hit = element("search_verse_hit_19:1")
        note(hit.waitForExistence(timeout: 30), "the word of 19:1 is not found")
        shot("search-word")
        if hit.exists {
            hit.tap()
            notePage(305, "after a search for a word of 19:1")
            pageShot("page-305")
        } else {
            tap(element("quick_jump_close"), "Close of the search")
        }

        jump(tab: "surah") { row in
            // The keyboard leaves room for two rows.
            scrollTo(row, "surah 18 in the list", bottomMargin: 30, from: 0.6, to: 0.5, swipes: 40)
        }
        notePage(293, "after a jump to surah 18")
        pageShot("surah-18")

        openJumps("juz")
        let juz = element("quick_jump_juz_3")
        tap(juz, "juz 3")
        notePage(42, "after a jump to juz 3")

        openJumps("page")
        enter("604", into: app.textFields["quick_jump_page_input"], "the page")
        tap(element("quick_jump_page_go"), "Go")
        notePage(604, "after a jump to page 604")
        pageShot("page-604")
        report()
    }

    private func openJumps(_ tab: String) {
        tap(element("mushaf_toolbar_search"), "Search in the reader")
        tap(element("quick_jump_tab_\(tab)"), "the tab \(tab)")
        shot("tab-\(tab)")
    }

    private func jump(tab: String, scroll: (XCUIElement) -> Void) {
        openJumps(tab)
        let row = element("quick_jump_surah_18")
        scroll(row)
        tap(row, "surah 18")
    }

    private func search(_ text: String) {
        tap(element("mushaf_toolbar_search"), "Search in the reader")
        enter(text, into: app.textFields["quick_jump_search_field"], "the search in the Mushaf")
    }

    // MARK: - i) Rewayat

    func testI1_Differences() {
        flow = "ri1"
        start(page: 3)
        resetReader()
        openSettings()
        pickRewayah("warsh")
        waitForStillScreen()
        shot("notice-in-settings")
        set("settings_show_rewayah_diffs", on: false)
        closeSettings()
        note(waitUntil(20) { readerTitleText.hasSuffix("Warsh") }, "the header does not say Warsh: '\(readerTitleText)'")
        pageShot("warsh")
        openSettings()
        set("settings_show_rewayah_diffs", on: true)
        shot("differences-on")
        closeSettings()
        pageShot("warsh-differences")
        turn(to: 4)
        pageShot("warsh-differences-page-4")
        restart()
        note(waitUntil(20) { readerTitleText.hasSuffix("Warsh") }, "Warsh is not kept after a restart: '\(readerTitleText)'")
        pageShot("after-restart")
        resetReader()
        report()
    }

    /// The pictures are the point: each rewayah has a font of its own, or marks that others lack.
    func testI2_EveryRewayah() {
        flow = "ri2"
        executionTimeAllowance = 600
        start(page: 50)
        resetReader()
        for rewayah in ["qalun", "shubah", "duri", "susi", "bazzi", "qunbul"] {
            let before = readerTitleText
            openSettings()
            pickRewayah(rewayah)
            closeSettings()
            note(waitUntil(20) { readerTitleText != before }, "the header still says '\(before)' after choosing \(rewayah)")
            pageShot(rewayah)
        }
        resetReader()
        note(waitUntil(20) { readerTitleText.hasSuffix("Hafs") }, "the header does not say Hafs again")
        report()
    }

    // MARK: - j) Following the recitation

    func testJ_RecitationTurnsThePage() {
        flow = "rj"
        start(page: 603)
        resetReader()
        // Near the end of a page of short surahs.
        let verse = longPressVerse(atHeight: 0.74)
        tap(element("verse_action_play"), "Play from Here at \(verse)")
        confirmPlayback()
        note(waitUntil(60) { recitedVerse() == verse }, "the recitation is at '\(recitedVerse())', not at \(verse)")
        pageShot("playing")
        let turned = waitUntil(150) { pageTitle(604).exists }
        note(turned, "the reader stays on '\(readerTitleText)' while \(recitedVerse()) is recited")
        pageShot("turned")
        stopReciting()
        report()
    }

    // MARK: - k) Coming back

    func testK_SamePlaceAndLinks() {
        flow = "rk"
        start(page: 76)
        resetReader()
        turn(to: 77)
        XCUIDevice.shared.press(.home)
        require(waitUntil(20) { app.state != .runningForeground }, "the app to leave the screen")
        app.activate()
        notePage(77, "after coming back to the app")
        restart()
        notePage(77, "after a restart")
        pageShot("page-77")

        launch(["-BayaanOpenURL", "bayaan://quran/18/10", "-BayaanLanguage", "en"])
        see(readerTitle, "the reader from a link that starts the app", timeout: 60)
        notePage(294, "after a link to 18:10")
        pageShot("link-18-10")
        if let link = URL(string: "bayaan://mushaf/255") {
            app.open(link)
            _ = app.wait(for: .runningForeground, timeout: 30)
            notePage(255, "after a link to page 255 while the reader is open")
            pageShot("link-page-255")
        }
        report()
    }
}
