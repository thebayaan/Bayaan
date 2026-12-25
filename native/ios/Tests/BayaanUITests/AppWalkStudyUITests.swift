// @ai-generated
import UIKit
import XCTest

/// Compares the Quran text, verse numbers and saved verses that the reader shows on an iPhone with the
/// bundled files. One test is one flow.
@MainActor
final class AppWalkStudyUITests: AppWalkReadingCase {
    // MARK: - What the screen says

    /// Every identifier and label on the screen, read at once.
    private func screen() -> [(id: String, label: String)] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [(String, String)] = []
        var open: [XCUIElementSnapshot] = [root]
        while let next = open.popLast() {
            found.append((next.identifier, next.label))
            open.append(contentsOf: next.children)
        }
        return found
    }

    private func shows(arabic text: String) -> Bool {
        let wanted = QuranFiles.letters(text)
        return waitUntil(10) { screen().contains { QuranFiles.letters($0.label).contains(wanted) } }
    }

    private func shows(latin text: String) -> Bool {
        let wanted = QuranFiles.latin(text)
        return waitUntil(10) { screen().contains { QuranFiles.latin($0.label).contains(wanted) } }
    }

    /// Compares every numbered verse of the list on the screen; returns how many there were.
    @discardableResult
    private func compareList(_ rewayah: String, _ when: String) throws -> Int {
        waitForStillScreen()
        let rows = screen()
        let texts = Set(rows.map { QuranFiles.letters($0.label) })
        let badges = Set(rows.map(\.id).filter { $0.hasPrefix("reading_list_badge_") })
        var surahs: [Int: [Int: QuranFiles.Verse]] = [:]
        for badge in badges {
            let numbers = badge.dropFirst("reading_list_badge_".count).split(separator: ":").compactMap { Int($0) }
            guard numbers.count == 2 else {
                note(false, "\(when): the number '\(badge)' cannot be read")
                continue
            }
            if surahs[numbers[0]] == nil { surahs[numbers[0]] = try QuranFiles.verses(ofSurah: numbers[0], in: rewayah) }
            guard let verse = surahs[numbers[0]]?[numbers[1]] else {
                note(false, "\(when): \(rewayah) has no verse \(numbers[0]):\(numbers[1])")
                continue
            }
            note(texts.contains(QuranFiles.letters(verse.text)), "\(when): \(rewayah) \(numbers[0]):\(numbers[1]) has other words than the file")
        }
        note(!badges.isEmpty, "\(when): the list of \(rewayah) shows no verse numbers")
        return badges.count
    }

    private func openList(page: Int, rewayah: String = "hafs") {
        start(page: page)
        resetReader()
        openSettings()
        choose("settings_view_list")
        if rewayah != "hafs" { pickRewayah(rewayah) }
        closeSettings()
        see(element(identifierStartsWith: "reading_list_badge_"), "numbered verses in the list", timeout: 30)
    }

    // MARK: - a) Words of every rewayah

    func testA1_WordsOfNafiAndAsim() throws { try walkWords("sa1", ["qalun", "hafs", "shubah", "warsh"]) }

    func testA2_WordsOfIbnKathirAndAbuAmr() throws { try walkWords("sa2", ["duri", "susi", "bazzi", "qunbul"]) }

    private func walkWords(_ name: String, _ rewayat: [String]) throws {
        flow = name
        executionTimeAllowance = 600
        openList(page: 50)
        for rewayah in rewayat {
            openSettings()
            pickRewayah(rewayah)
            closeSettings()
            try compareList(rewayah, "page 50")
            shot("\(rewayah)-page-50")
            app.swipeUp()
            try compareList(rewayah, "further down")
        }
        restart()
        try compareList(rewayat[rewayat.count - 1], "after a restart")
        resetReader()
        report()
    }

    // MARK: - b) A verse that Warsh numbers and divides in another way

    func testB1_WarshVerseStudied() throws {
        flow = "sb1"
        let own = try warshKursi()
        openList(page: 42, rewayah: "warsh")
        try compareList("warsh", "page 42")
        openVerseInList("2:\(own.number)")
        note(app.staticTexts["2:\(own.number)"].exists, "the sheet does not say 2:\(own.number)")
        shot("menu")
        versePage("translation", "translation") {
            note(shows(arabic: own.verse.text), "the translation page shows other words than Warsh 2:\(own.number)")
            let hafs = (try? QuranFiles.translations(of: "2:255")) ?? []
            note(hafs.contains { shows(latin: $0) }, "the translation is not that of Hafs 2:255")
        }
        versePage("tafseer", "tafseer") {
            note(hasText("(?s).*(Kursi|throne|الكرسي).*"), "the tafseer does not speak of the Kursi")
        }
        tap(element("verse_action_copy"), "Copy")
        let copied = pasteIntoNote(on: "2:\(own.number)")
        note(QuranFiles.letters(copied) == QuranFiles.letters(own.verse.text), "Copy gave other words: '\(copied)'")
        note(copied.contains("Quran 2:\(own.number) · Warsh"), "Copy names another verse: '\(copied)'")
        report()
    }

    func testB2_WarshVerseSaved() throws {
        flow = "sb2"
        executionTimeAllowance = 600
        let own = try warshKursi()
        let token = unique("Warsh")
        openList(page: 42, rewayah: "warsh")
        setBookmark("2:\(own.number)", on: true)
        setHighlight("2:\(own.number)", color: "blue")
        writeNote(token, on: "2:\(own.number)")
        shot("saved-in-warsh")

        // These words are only a part of Hafs 2:255. As in the older app, that verse stays without marks.
        openSettings()
        pickRewayah("hafs")
        closeSettings()
        openVerseInList("2:255")
        note(!element("verse_action_bookmark").label.contains("Remove"), "all of Hafs 2:255 has the bookmark of Warsh 2:\(own.number)")
        note(!element("verse_action_highlight").label.contains("Remove"), "all of Hafs 2:255 has the highlight of Warsh 2:\(own.number)")
        tap(element("verse_action_note"), "Add Note")
        note(!savedNote(token).waitForExistence(timeout: 5), "all of Hafs 2:255 has the note of Warsh 2:\(own.number)")
        shot("seen-in-hafs")

        openCollection("bookmarks")
        note(shows(arabic: own.verse.text), "the bookmark in Collection shows other words")
        note(app.staticTexts["2:\(own.number)"].waitForExistence(timeout: 5), "the bookmark in Collection does not say 2:\(own.number)")
        shot("in-collection")

        openList(page: 42, rewayah: "warsh")
        setBookmark("2:\(own.number)", on: false)
        setHighlight("2:\(own.number)", color: nil)
        resetReader()
        report()
    }

    /// The first Warsh verse out of Hafs 2:255, which Warsh divides in two.
    private func warshKursi() throws -> (number: Int, verse: QuranFiles.Verse) {
        let verses = try QuranFiles.verses(ofSurah: 2, in: "warsh")
        let number = try XCTUnwrap(verses.filter { $0.value.hafsAyahs.contains(255) }.keys.min())
        return (number, try XCTUnwrap(verses[number]))
    }

    // MARK: - c) Saved items changed and removed

    func testC_SavedItemsChangedAndRemoved() throws {
        flow = "sc"
        executionTimeAllowance = 600
        openList(page: 3)
        let first = unique("First")
        let second = unique("Second")
        setBookmark("2:6", on: true)
        setBookmark("2:7", on: true)
        setHighlight("2:6", color: "green")
        setHighlight("2:7", color: "blue")
        writeNote(first, on: "2:6")
        writeNote(second, on: "2:7")
        shot("all-made")

        // From the sheet: one bookmark and one highlight go, a highlight and a note change.
        setBookmark("2:6", on: false)
        setHighlight("2:7", color: nil)
        setHighlight("2:6", color: "purple")
        openVerseInList("2:6")
        tap(element("verse_action_note"), "Add Note")
        scrollTo(savedNote(first), "the note \(first)", bottomMargin: 30, from: 0.4, to: 0.2)
        savedNote(first).tap()
        let editor = app.textViews["verse_note_draft_editor"]
        require(waitUntil(10) { editor.value as? String == first }, "the editor to hold \(first)")
        editor.typeText(" changed")
        let update = element("verse_note_save_cta")
        scrollTo(update, "Update Note", bottomMargin: 30, from: 0.32, to: 0.18)
        update.tap()
        gone(editor, "the sheet to close after Update Note")

        // From Collection: the other note goes.
        openCollection("notes")
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", second)).firstMatch
        scrollTo(card, "the note \(second)")
        card.tap()
        let delete = element("verse_note_delete_button")
        see(delete, "Delete Note in Collection")
        scrollTo(delete, "Delete Note", bottomMargin: 30, from: 0.4, to: 0.25)
        delete.tap()
        gone(card, "the note \(second) to go")

        // As after closing the app: exactly what should be left.
        openCollection("notes")
        note(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "\(first) changed")).firstMatch.waitForExistence(timeout: 15), "the changed note is lost")
        note(!card.exists, "the deleted note is back")
        shot("notes-left")
        openCollection("bookmarks")
        note(element("collection_bookmark_card_2:7").waitForExistence(timeout: 15), "the bookmark of 2:7 is lost")
        note(!element("collection_bookmark_card_2:6").exists, "the removed bookmark of 2:6 is back")
        shot("bookmarks-left")

        start(page: 3)
        openVerseInList("2:6")
        note(!element("verse_action_bookmark").label.contains("Remove"), "2:6 still has a bookmark")
        note(element("verse_action_highlight").label.contains("Remove"), "2:6 lost its highlight")
        dismissVerseSheet()
        openVerseInList("2:7")
        note(element("verse_action_bookmark").label.contains("Remove"), "2:7 lost its bookmark")
        note(!element("verse_action_highlight").label.contains("Remove"), "2:7 still has a highlight")
        dismissVerseSheet()
        waitForStillScreen()
        shot("list-after")

        // Bookmark 2:7 goes from Collection's own menu.
        openCollection("bookmarks")
        tap(element("bookmark_options_2:7"), "the options of the bookmark of 2:7")
        tap(button(containing: "Remove Bookmark"), "Remove Bookmark")
        gone(element("collection_bookmark_card_2:7"), "the bookmark of 2:7 to go")
        report()
    }

    private func savedNote(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@ AND label CONTAINS %@", "verse_existing_note_", text)).firstMatch
    }

    private func setBookmark(_ verse: String, on: Bool) {
        openVerseInList(verse)
        let row = element("verse_action_bookmark")
        if row.label.contains("Remove") == on { return dismissVerseSheet() }
        row.tap()
        gone(row, "the sheet of \(verse) to close after the bookmark")
    }

    /// `nil` takes the highlight away. A highlight is changed as in the old app: removed, then made anew.
    private func setHighlight(_ verse: String, color: String?) {
        openVerseInList(verse)
        let row = element("verse_action_highlight")
        if row.label.contains("Remove") {
            row.tap()
            gone(row, "the sheet of \(verse) to close after Remove Highlight")
            guard color != nil else { return }
            openVerseInList(verse)
        }
        guard let color else { return dismissVerseSheet() }
        tap(row, "Highlight")
        let swatch = element("verse_highlight_swatch_\(color)")
        tap(swatch, "the colour \(color)")
        gone(swatch, "the sheet of \(verse) to close after a colour")
    }

    private func writeNote(_ text: String, on verse: String) {
        openVerseInList(verse)
        tap(element("verse_action_note"), "Add Note")
        let editor = app.textViews["verse_note_draft_editor"]
        enter(text, into: editor, "the note")
        let save = element("verse_note_save_cta")
        scrollTo(save, "Save Note", bottomMargin: 30, from: 0.32, to: 0.18)
        save.tap()
        gone(editor, "the sheet to close after Save Note")
    }

    // MARK: - d) Copy and share

    func testD1_Copy() throws {
        flow = "sd1"
        openList(page: 42)
        let verses = try QuranFiles.verses(ofSurah: 2, in: "hafs")
        openVerseInList("2:255")
        tap(element("verse_action_copy"), "Copy")
        let copied = pasteIntoNote(on: "2:255")
        shot("pasted")
        checkMessage(copied, verses: [try XCTUnwrap(verses[255])], keys: ["2:255"], reference: "Quran 2:255")

        choosing("settings_view_classic")
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.36)).press(
            forDuration: 0.9,
            thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.74)),
            withVelocity: .slow,
            thenHoldForDuration: 0.4
        )
        let title = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", "[0-9]+:[0-9]+ ?[-–] ?[0-9:]+")).firstMatch
        see(title, "a range in the title of the sheet")
        let range = title.label
        let ends = range.split { !$0.isNumber }.compactMap { Int($0) }.dropFirst()
        tap(element("verse_action_copy"), "Copy of \(range)")
        choosing("settings_view_list")
        let many = pasteIntoNote(on: "2:255")
        let keys = Array((ends.first ?? 0)...(ends.last ?? 0))
        checkMessage(many, verses: keys.compactMap { verses[$0] }, keys: keys.map { "2:\($0)" }, reference: "Quran \(range)")
        shot("range-pasted")
        report()
    }

    func testD2_Share() throws {
        flow = "sd2"
        openList(page: 42)
        let kursi = try XCTUnwrap(try QuranFiles.verses(ofSurah: 2, in: "hafs")[255])
        openShare("2:255")
        let card = element("share_card_preview_image")
        note(card.label.contains("2:255"), "the card is '\(card.label)'")
        waitForStillScreen()
        shot("card")
        let before = card.screenshot().pngRepresentation
        let mark = element("share_toggle_watermark")
        scrollTo(mark, "the watermark's switch", bottomMargin: 40, from: 0.7, to: 0.4)
        mark.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.5)).tap()
        note(waitUntil(15) { card.exists && card.screenshot().pngRepresentation != before }, "the watermark's switch does not change the card")
        waitForStillScreen()
        shot("card-other-watermark")
        shareAndCopy("share_as_text_button")
        let text = pasteIntoNote(on: "2:255")
        checkMessage(text, verses: [kursi], keys: ["2:255"], reference: "2:255")

        openShare("2:255")
        shareAndCopy("share_link_button")
        let link = pasteIntoNote(on: "2:255")
        note(link.contains("/quran/2/255") || link.contains("/quran/2?v=255"), "the link leads elsewhere: '\(link)'")
        shot("link")

        openShare("2:255")
        let entry = element("share_as_image_button")
        scrollTo(entry, "Share as Image", bottomMargin: 40, from: 0.7, to: 0.4)
        entry.tap()
        note(app.otherElements["ActivityListView"].waitForExistence(timeout: 30), "the system's share sheet does not open for the image")
        waitForStillScreen()
        shot("image")
        report()
    }

    private func openShare(_ verse: String) {
        openVerseInList(verse)
        let share = element("verse_action_share")
        for _ in 0..<4 where !share.isHittable { app.scrollViews["verse_actions_hub"].firstMatch.swipeUp() }
        tap(share, "Share")
        see(element("share_card_preview_image"), "the preview of the card", timeout: 40)
    }

    private func shareAndCopy(_ control: String) {
        let entry = element(control)
        scrollTo(entry, control, bottomMargin: 40, from: 0.7, to: 0.4)
        entry.tap()
        let sheet = app.otherElements["ActivityListView"]
        see(sheet, "the system's share sheet", timeout: 30)
        waitForStillScreen()
        shot("system-sheet")
        tap(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Copy")).firstMatch, "Copy of the system's sheet")
        gone(sheet, "the system's sheet to close")
        gone(entry, "the verse sheet to close after sharing")
    }

    private func checkMessage(_ text: String, verses: [QuranFiles.Verse], keys: [String], reference: String) {
        note(QuranFiles.letters(text) == QuranFiles.letters(verses.map(\.text).joined()), "\(reference): the pasted words differ from the file: '\(text)'")
        for key in keys {
            let editions = ((try? QuranFiles.translations(of: key)) ?? []).map(QuranFiles.latin)
            note(editions.contains { QuranFiles.latin(text).contains($0) }, "\(reference): the translation of \(key) is missing")
        }
        note(text.contains(reference), "\(reference) is not named in the pasted text")
    }

    /// Pastes what was copied into a new note as a person does, and leaves the note unsaved.
    private func pasteIntoNote(on verse: String) -> String {
        openVerseInList(verse)
        tap(element("verse_action_note"), "Add Note")
        let editor = app.textViews["verse_note_draft_editor"]
        tap(editor, "the note")
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 8)
        let item = app.menuItems["Paste"].firstMatch
        for _ in 0..<3 where !item.exists {
            editor.press(forDuration: 1.2)
            _ = item.waitForExistence(timeout: 5)
        }
        tap(item, "Paste in the note")
        _ = waitUntil(10) { !(editor.value as? String ?? "").isEmpty }
        let text = editor.value as? String ?? ""
        element("verse_actions_back").tap()
        see(element("verse_action_bookmark"), "the verse sheet after the note")
        dismissVerseSheet()
        return text
    }

    // MARK: - e) Readings, roots and related verses

    func testE_ReadingsRootAndRelatedVerse() throws {
        flow = "se"
        openList(page: 1)
        openVerseInList("1:4")
        let hafs = try XCTUnwrap(try QuranFiles.verses(ofSurah: 1, in: "hafs")[4]).text.split(separator: " ").map(String.init)
        // Warsh does not count the basmala, so its verse 3 is Hafs 1:4.
        let warsh = try XCTUnwrap(try QuranFiles.verses(ofSurah: 1, in: "warsh").values.first { $0.hafsAyahs == [4] }).text
        let warshWord = try XCTUnwrap(warsh.split(separator: " ").first.map(String.init))
        versePage("word_study", "word-study") {
            note(shows(arabic: hafs[0]), "Word Study does not show the first word of 1:4")
            for _ in 0..<5 where !reading(by: "Hafs", hafs[0]).exists { app.swipeUp(velocity: .slow) }
            note(reading(by: "Hafs", hafs[0]).exists, "the readings do not give Hafs \(hafs[0])")
            note(reading(by: "Warsh", warshWord).exists, "the readings do not give Warsh \(warshWord)")
            note(!reading(by: "Warsh", hafs[0]).exists, "the readings give Warsh the word of Hafs")
            shot("readings")
            let root = element("word_study_root_chip")
            // Under the readings. A swipe down would pull the sheet away.
            for _ in 0..<8 where !(root.exists && root.isHittable) { app.swipeUp(velocity: .slow) }
            tap(root, "the root")
            see(element("root_search_screen"), "the verses with that root", timeout: 30)
            note(hasText("(?i).*[0-9]+ .*ayahs.*"), "the root search has no count")
            note(waitUntil(20) { screen().contains { $0.label.contains("1:4") } }, "1:4 is not among the verses with its root")
            shot("root")
            element("verse_actions_back").tap()
            see(element("word_study_root_chip"), "Word Study again")
        }
        dismissVerseSheet()

        start(page: 2)
        openVerseInList("2:1")
        tap(element("verse_action_similar"), "Similar Verses")
        let other = app.buttons.matching(NSPredicate(format: "label MATCHES %@", "(?s)[0-9]+:[0-9]+ · .*")).firstMatch
        see(other, "a similar verse")
        let key = other.label.components(separatedBy: " · ")[0]
        let parts = key.split(separator: ":").compactMap { Int($0) }
        let text = try XCTUnwrap(try QuranFiles.verses(ofSurah: parts[0], in: "hafs")[parts[1]]).text
        note(QuranFiles.letters(other.label).contains(QuranFiles.letters(text)), "the text beside \(key) is that of another verse")
        other.tap()
        note(element("reading_list_badge_\(key)").waitForExistence(timeout: 20), "the reader does not open at \(key): '\(readerTitleText)'")
        try compareList("hafs", "after opening \(key)")
        shot("related-verse")
        choosing("settings_view_classic")
        report()
    }

    private func reading(by narrator: String, _ word: String) -> XCUIElement {
        let match = screen().first { row in
            row.label.contains(narrator) && row.label.contains("read by") && QuranFiles.letters(row.label).contains(QuranFiles.letters(word))
        }
        return app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", match?.label ?? "no such reading")).firstMatch
    }

    // MARK: - f) Sound of a word

    /// Which word sounds is for a person to hear; here each must load and play.
    func testF_WordSound() {
        flow = "sf"
        openList(page: 42)
        openVerseInList("2:255")
        versePage("word_study", "word-study") {
            let play = element("word_study_play_word")
            for word in 1...3 {
                scrollTo(play, "Play the word", bottomMargin: 120)
                play.tap()
                var states: Set<String> = []
                _ = waitUntil(15) {
                    states.insert(play.value as? String ?? "")
                    return states.contains("Pause") || states.contains("Couldn't play")
                }
                note(states.contains("Pause"), "word \(word) does not sound: \(states.sorted())")
                note(waitUntil(15) { play.value as? String == "Play" }, "word \(word) does not end")
                tap(element("word_study_next_word"), "Next word")
            }
        }
        dismissVerseSheet()
        choosing("settings_view_classic")
        report()
    }

    // MARK: - g) Under a verse of the list

    func testG_ListExtras() throws {
        flow = "sg"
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

        // The first translation of the Quran has two notes in Saheeh International.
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
        report()
    }

    // MARK: - h) Places to return to

    func testH_BookmarkChipAndRecents() {
        flow = "sh"
        openList(page: 42)
        setBookmark("2:255", on: true)
        choosing("settings_view_classic")
        jump(to: "18:10")
        notePage(294, "after a search for 18:10")
        tap(element("mushaf_toolbar_search"), "Search in the reader")
        let chip = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@ AND NOT identifier BEGINSWITH %@", "2:255", "quick_jump")).firstMatch
        note(chip.waitForExistence(timeout: 10), "the search does not offer the bookmark of 2:255")
        note(element("quick_jump_history_0").label.contains("18:10"), "the last search is not offered first")
        shot("places")
        if chip.exists {
            chip.tap()
            notePage(42, "after the bookmark of 2:255")
        }
        restart()
        tap(element("mushaf_toolbar_search"), "Search in the reader")
        let recent = element("quick_jump_history_0")
        note(recent.waitForExistence(timeout: 10), "the recent searches are gone after a restart")
        if recent.exists {
            recent.tap()
            notePage(294, "after the recent search for 18:10")
        }
        tap(element("mushaf_toolbar_search"), "Search in the reader")
        tap(element("quick_jump_clear_history"), "Clear of the recent searches")
        gone(recent, "the recent searches to go")
        shot("cleared")
        report()
    }

    private func jump(to verse: String) {
        tap(element("mushaf_toolbar_search"), "Search in the reader")
        enter(verse, into: app.textFields["quick_jump_search_field"], "the search in the Mushaf")
        tap(element("quick_jump_result_verse-\(verse)"), "\(verse) in the results")
    }

    // MARK: - i) From the player's text

    func testI_VerseOfThePlayer() throws {
        flow = "si"
        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi", "-BayaanLanguage", "en"])
        see(element("reciter_detail_screen"), "the page of Mishary Alafasi", timeout: 45)
        let row = element("reciter_surah_row_67")
        scrollTo(row, "Al-Mulk", from: 0.8, to: 0.2, swipes: 40)
        row.tap()
        seeMiniPlayer("Al-Mulk")
        tap(miniPlayer, "the mini player")
        see(element("player_play_pause_button"), "the full player", timeout: 30)
        let verse = element("player_verse_row_67_3")
        for _ in 0..<8 where !(verse.exists && verse.isHittable) { element("player_quran_scroll").swipeUp(velocity: .slow) }
        see(verse, "67:3 in the player's text")
        note(shows(arabic: try XCTUnwrap(try QuranFiles.verses(ofSurah: 67, in: "hafs")[3]).text), "67:3 has other words in the player")
        shot("player-text")
        verse.press(forDuration: 0.9)
        see(element("verse_action_bookmark"), "the verse sheet over the player")
        note(app.staticTexts["67:3"].exists, "the sheet over the player is not that of 67:3")
        shot("sheet")
        if !element("verse_action_bookmark").label.contains("Remove") {
            element("verse_action_bookmark").tap()
        }
        openCollection("bookmarks")
        note(element("collection_bookmark_card_67:3").waitForExistence(timeout: 15), "67:3 is not among the bookmarks")
        shot("bookmark")
        report()
    }

    // MARK: - j) Colours on the page

    func testJ_NamesThemesAndPaper() {
        flow = "sj"
        start(page: 2)
        resetReader()
        openSettings()
        set("settings_allah_highlight_toggle", on: true)
        closeSettings()
        // The colours of `ALLAH_NAME_HIGHLIGHT_COLORS` on light paper.
        for (name, color) in [("gold", 0xA86A00), ("emerald", 0x1F7A52), ("blue", 0x2B6CB0), ("rose", 0xC05669)] {
            choosing("settings_allah_color_\(name)")
            pageShot("names-\(name)")
            note(pixels(near: color) > 40, "no word of the page is \(name)")
        }
        openSettings()
        set("settings_allah_highlight_toggle", on: false)
        closeSettings()
        waitForStillScreen()
        note(pixels(near: 0xC05669) < 40, "the names keep their colour after it was turned off")

        let plain = XCUIScreen.main.screenshot().pngRepresentation
        openSettings()
        set("settings_show_themes_toggle", on: true)
        closeSettings()
        pageShot("thematic")
        note(XCUIScreen.main.screenshot().pngRepresentation != plain, "thematic highlighting changes nothing")
        openSettings()
        set("settings_show_themes_toggle", on: false)
        for theme in ["parchment", "oled", "default"] {
            let row = element("mushaf_settings_reading_theme_row")
            if theme != "parchment" { openSettings() }
            bring(row, "Reading Theme")
            row.tap()
            // The dark papers are on offer in the dark appearance only.
            if theme != "parchment" {
                tap(element("reading_theme_appearance_\(theme == "oled" ? "dark" : "light")"), "the appearance for \(theme)")
            }
            tap(element("reading_theme_chip_\(theme)"), "the theme \(theme)")
            tap(element("mushaf_settings_theme_back"), "Back to the settings")
            closeSettings()
            pageShot("theme-\(theme)")
        }
        report()
    }

    /// How many points of the screen have almost this colour.
    private func pixels(near color: Int) -> Int {
        guard let image = XCUIScreen.main.screenshot().image.cgImage else { return 0 }
        let width = 800
        let height = width * image.height / max(image.width, 1)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        let wanted = [color >> 16 & 0xFF, color >> 8 & 0xFF, color & 0xFF]
        return stride(from: 0, to: bytes.count, by: 4).filter { start in
            (0..<3).allSatisfy { abs(Int(bytes[start + $0]) - wanted[$0]) < 22 }
        }.count
    }

    // MARK: - k) A phone on its side

    func testK_PhoneTurned() {
        flow = "sk"
        start(page: 42)
        resetReader()
        turn(.landscapeLeft)
        notePage(42, "on its side")
        pageShot("landscape")
        turn(.portrait)
        notePage(42, "upright again")
        pageShot("portrait-again")
        tap(element("mushaf_toolbar_play"), "Play in the reader's toolbar")
        tap(element("mushaf_audio_options_play_page"), "Play of the Playback Settings")
        note(waitUntil(60) { !recitedVerse().isEmpty }, "no verse is recited")
        let verse = recitedVerse()
        turn(.landscapeLeft)
        note(waitUntil(90) { !recitedVerse().isEmpty && recitedVerse() != verse }, "the recitation stays at \(verse) after the phone was turned")
        pageShot("playing-landscape")
        leaveReader()
        let upright = waitUntil(20) { app.windows.firstMatch.frame.height > app.windows.firstMatch.frame.width }
        note(upright, "the app stays on its side after leaving the reader")
        shot("left")
        XCUIDevice.shared.orientation = .portrait
        report()
    }

    // MARK: - l) Recitation, as far as it goes without a microphone

    func testL_RecitationSheets() {
        flow = "sl"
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

    /// Apart from the sheets above, which do not need the model: the file lies on another project's server.
    func testM_RecitationModel() {
        flow = "sm"
        launch(["-BayaanStartMushafPage", "1", "-BayaanLanguage", "en", "-BayaanResetRecitationModels"])
        tap(element("mushaf_toolbar_mic"), "the microphone in the reader's toolbar", timeout: 60)
        let start = element("recitation_intro_start_button")
        see(start, "the introduction to reciting")
        shot("intro")
        start.tap()
        let ready = waitUntil(200) { element("recitation_model_delete_button").exists || element("mushaf_toolbar_recite_stop").exists || app.alerts.firstMatch.exists }
        note(ready, "the download of the model neither ends nor fails")
        shot("after-download")
        let failure = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "didn't download")).firstMatch
        require(!failure.exists, "the recognition model to download; it may be gone from its address")

        launch(["-BayaanStartMushafPage", "1", "-BayaanLanguage", "en"])
        openSettings()
        let remove = element("settings_recitation_model_remove")
        note(remove.waitForExistence(timeout: 10), "the settings do not offer to remove the model")
        if remove.exists {
            bring(remove, "Remove of the model")
            remove.tap()
            tap(app.alerts.firstMatch.buttons.element(boundBy: 1), "Remove of the alert")
            note(waitUntil(20) { !remove.exists }, "the model is still there after Remove")
        }
        shot("model-removed")
        report()
    }
}
