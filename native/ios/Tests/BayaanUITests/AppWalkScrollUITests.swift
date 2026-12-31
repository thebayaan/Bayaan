// @ai-generated
import UIKit
import XCTest

/// Every screen whose rows react to a long press or a drag still scrolls when the finger starts on a row, on
/// whatever iOS it runs: such a gesture can keep the drag from the list. One test is one screen or two.
///
/// A row that stays is noted, and the flow reports all of them when it ends, so that one run shows them all.
/// Each screen's result is also a "by hand:" line of the log. Downloads and uploads are left out: the first
/// need the network for long, the second the Files app.
@MainActor
final class AppWalkScrollUITests: AppWalkReadingCase {
    private let upward = CGVector(dx: 0, dy: -150)
    private let downward = CGVector(dx: 0, dy: 150)
    /// For the sheets and rows that pass a phone's edges only with large text. Outside the reader a phone is not
    /// turned, so it cannot be made too low for them.
    private var largeText = false

    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// In the margin: a swipe from a row of the Mushaf settings is another walk's check, and here a row that such
    /// a swipe chose would stop the flow before its list.
    override var settingsDragAcross: CGFloat { 0.02 }

    override func setUpWithError() throws {
        try super.setUpWithError()
        // A busy runner takes twice the usual time over a flow that makes many rows.
        executionTimeAllowance = 660
    }

    override func launch(_ arguments: [String]) {
        let size = UIContentSizeCategory.accessibilityExtraExtraExtraLarge.rawValue
        super.launch(largeText ? arguments + ["-UIPreferredContentSizeCategoryName", size] : arguments)
    }

    override func endFlow() {
        super.endFlow()
        XCUIDevice.shared.orientation = .portrait
        // Here and not at a flow's end, so that a flow that a missing control stopped still names what stayed.
        if !findings.isEmpty {
            // A failure that stops a flow hangs it here, in the tear-down, until its time is up.
            continueAfterFailure = true
            XCTFail("Found: \(findings.joined(separator: "; "))")
        }
    }

    // MARK: - Reader

    func testA_ReaderList() {
        flow = "sa"
        openList(page: 42)
        noteReaderList("Reader list, a page at a time")

        // A row also lets a sideways drag through to the pages, which run from right to left.
        if let row = part(byLabel: true, where: { isTranslation($0) }), row.waitForExistence(timeout: 10),
           let point = touchPoint(on: row.frame, in: freeArea(nil)) {
            let start = finger(at: CGPoint(x: app.windows.firstMatch.frame.width * 0.2, y: point.y))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 240, dy: 0)))
        }
        let turned = pageTitle(43).waitForExistence(timeout: 15)
        print("by hand: Reader list, sideways from a row: \(turned ? "turned the page" : "did not turn the page")")
        note(turned, "Reader list: a sideways drag from a row does not turn the page")

        choosing("settings_scroll_vertical")
        start(page: 42)
        noteReaderList("Reader list, all pages in one")
        resetReader()
    }

    private func noteReaderList(_ name: String) {
        // The number first: it stands at the top, and each drag takes the list on.
        noteDrag("\(name), from a verse's number", part { $0.identifier.hasPrefix("reading_list_badge_") }, by: upward)
        closeVerseSheetLeftOpen()
        noteDrag("\(name), from the Arabic text", part(byLabel: true) { isArabic($0.label) && $0.label.count > 30 }, by: upward)
        closeVerseSheetLeftOpen()
        noteDrag("\(name), from the translation", part(byLabel: true) { isTranslation($0) }, by: upward)
        closeVerseSheetLeftOpen()
    }

    func testB_ReaderListWordByWord() {
        flow = "sb"
        openList(page: 42)
        setWordByWord(true)
        noteDrag("Reader list word by word, a page at a time", wordOfList(), by: upward)
        closeVerseSheetLeftOpen()
        choosing("settings_scroll_vertical")
        start(page: 42)
        noteDrag("Reader list word by word, all pages in one", wordOfList(), by: upward)
        closeVerseSheetLeftOpen()
        setWordByWord(false)
        resetReader()
    }

    private func wordOfList() -> XCUIElement? {
        part(byLabel: true) { isArabic($0.label) && $0.label.count < 30 }
    }

    func testC_VerseMenuAndWords() {
        flow = "sc"
        // 2:282 has its page to itself and more words than any other verse.
        start(page: 48)
        resetReader()
        let number = longPressVerse(atHeight: 0.5)
        let sheet: ClosedRange<CGFloat> = 0.25...0.9
        let menu = app.scrollViews["verse_actions_hub"].firstMatch
        let entry = element("verse_action_wbw")
        see(entry, "Word by Word in the verse menu")
        for _ in 0..<4 where !entry.isHittable && menu.exists { menu.swipeUp() }
        entry.tap()
        let back = element("verse_actions_back")
        see(back, "the words of \(number)")
        noteDrag(
            "Words of a verse",
            part(within: sheet, byLabel: true) { $0.elementType == .button && isArabic($0.label) },
            by: upward, within: sheet, still: back
        )

        // The menu fits a phone with text of the usual size.
        largeText = true
        start(page: 48)
        let verse = longPressVerse(atHeight: 0.5)
        if app.scrollViews["verse_actions_hub"].firstMatch.waitForExistence(timeout: 5) {
            // The verse's number stays put while the menu scrolls, and moves when the sheet does.
            noteDrag(
                "Verse menu", part(within: sheet) { $0.identifier.hasPrefix("verse_action_") }, by: upward,
                within: sheet, still: app.staticTexts[verse].firstMatch
            )
        } else {
            note(false, "Verse menu: all of it fits even with large text")
        }
    }

    // MARK: - Player

    func testD_PlayerTextAndQueue() {
        flow = "sd"
        playOnwards(from: 2)
        let band = playerBand
        noteDrag("Player, from a verse", part(within: band) { $0.identifier.hasPrefix("player_verse_row_") }, by: upward, within: band)
        closeVerseSheetLeftOpen()
        tap(element(isPad ? "tablet_pane_queue" : "player_queue_button"), "the Queue of the player")
        noteDrag("Player's queue, from a row", part(within: band) { isNumbered($0, "queue_row_") }, by: upward, within: band)
    }

    func testE_PlayerWordByWord() {
        flow = "se"
        // The player follows the reader's switch, which shows with the list view only.
        openList(page: 50)
        setWordByWord(true)
        playFromLink(surah: 2)
        let band = playerBand
        noteDrag("Player word by word, from a word", part(within: band) { $0.identifier.hasPrefix("player_word_") }, by: upward, within: band)
        // The reader opens with the list view still chosen.
        start(page: 50)
        setWordByWord(false)
        resetReader()
    }

    // MARK: - Home, Surahs, reciters, search

    func testF_Home() {
        flow = "sf"
        // So that Home has a card of something played, whose long press is its own.
        playFromLink(surah: 2)
        openHome()
        if !noteDrag("Home, up from a recently played card", part { $0.identifier.hasPrefix("home_recent_card_") }, by: upward) {
            openHome()
        }

        // A reciter can be on two shelves, so a card is looked for on one. Not on the one for newcomers, which is
        // gone after a few launches of the same install.
        let shelf = "home_shelf_featured"
        func card(of shelf: String) -> XCUIElement? {
            part(in: shelf) { $0.identifier.hasPrefix("home_reciter_card_") }
        }
        bringUpCards(of: shelf)
        if noteDrag("Home, up from a reciter's card", card(of: shelf), by: upward) {
            // The list can run on past that shelf, so the way back starts on a card of the shelf that is in view.
            noteDrag("Home, down from a reciter's card", card(of: shelfInView() ?? shelf), by: downward)
        } else {
            print("by hand: Home, down from a card: not tried, nothing was scrolled up")
        }
        // Home anew, as that shelf has more cards than the screen shows, which the one in view may not.
        openHome()
        bringUpCards(of: shelf)
        let middle = app.windows.firstMatch.frame.width * 0.4
        noteDrag(
            "Home, a shelf sideways from a card",
            part(in: shelf) { $0.identifier.hasPrefix("home_reciter_card_") && $0.frame.midX > middle },
            by: CGVector(dx: -150, dy: 0)
        )
    }

    private func openHome() {
        launch(["-BayaanStartTab", "home", "-BayaanHomeSeed", "1"] + english)
        see(element("home_hero_section"), "the Home feed", timeout: 60)
    }

    /// The shelf of Home with a reciter's card nearest to the middle of the free part of the screen.
    private func shelfInView() -> String? {
        guard let root = try? app.snapshot() else { return nil }
        let free = freeArea(nil)
        var nearest: (shelf: String, off: CGFloat)?
        var open: [(part: XCUIElementSnapshot, shelf: String?)] = [(root, nil)]
        while let next = open.popLast() {
            let shelf = next.part.identifier.hasPrefix("home_shelf_") ? next.part.identifier : next.shelf
            if let shelf, next.part.identifier.hasPrefix("home_reciter_card_"),
               let point = touchPoint(on: next.part.frame, in: free),
               abs(point.y - free.midY) < nearest?.off ?? .infinity
            {
                nearest = (shelf, abs(point.y - free.midY))
            }
            open.append(contentsOf: next.part.children.map { ($0, shelf) })
        }
        return nearest?.shelf
    }

    /// Scrolls Home until a reciter's card of `shelf` is in the free part, below which it can start. The finger
    /// is put in the margin, where no card can keep the drag from the page.
    private func bringUpCards(of shelf: String) {
        for _ in 0..<5 {
            let shown = nameOfPart(in: shelf, within: nil, byLabel: false) { $0.identifier.hasPrefix("home_reciter_card_") }
            guard shown == nil else { return }
            let height = app.windows.firstMatch.frame.height
            let start = finger(at: CGPoint(x: element("home_scroll_view").frame.minX + 6, y: height * 0.7))
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(upward), withVelocity: .default, thenHoldForDuration: 0.3)
            waitForStillScreen()
        }
    }

    func testG_Surahs() {
        flow = "sg"
        openSurahs()
        let toggle = element("surahs_view_mode_toggle")
        // The tab keeps the view of an earlier run.
        if element(identifierStartsWith: "surah_row_").waitForExistence(timeout: 3) { tap(toggle, "the grid of the Surahs tab") }
        // A drag that is taken for a tap opens the reader, which would hide the grid as well.
        if !noteDrag("Surahs tab, from the surah to go on with", element("surahs_continue_reading_hero"), by: upward) {
            openSurahs()
        }
        noteDrag("Surahs grid, from a card", part { isNumbered($0, "surah_card_") }, by: upward)

        openSurahs()
        tap(toggle, "the list of the Surahs tab")
        noteDrag("Surahs list, from a row", part { isNumbered($0, "surah_row_") }, by: upward)

        openSurahs()
        tap(toggle, "the grid of the Surahs tab")
    }

    private func openSurahs() {
        launch(["-BayaanStartTab", "surahs"] + english)
        see(element("surahs_screen"), "the Surahs tab", timeout: 30)
    }

    func testH_ReciterPageAndOptions() {
        flow = "sh"
        openMishary()
        let toggle = element("reciter_view_mode_toggle")
        if element(identifierStartsWith: "surah_card_").exists { tap(toggle, "the list of the reciter's page") }
        noteDrag("Reciter's page, from a row", part { isNumbered($0, "reciter_surah_row_") }, by: upward)

        openMishary()
        tap(toggle, "the grid of the reciter's page")
        noteDrag("Reciter's page as a grid, from a card", part { isNumbered($0, "surah_card_") }, by: upward)

        if isPad {
            print("by hand: Options menu: an iPad shows the system's menu")
        } else {
            noteOptionsMenu()
        }

        openMishary()
        tap(toggle, "the list of the reciter's page")
    }

    /// The options of a surah's card, with text so large that the phone does not show all of them.
    private func noteOptionsMenu() {
        largeText = true
        // Not `openMishary`, whose tabs and sorting such text moves off the screen. The page keeps the grid.
        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi"] + english)
        see(element("reciter_detail_screen"), "the page of Mishary Alafasi", timeout: 45)
        let more = element(identifierStartsWith: "surah_card_options_")
        scrollTo(more, "the options of a surah's card")
        more.tap()
        let sheet = element("bayaan_sheet_surah-options")
        see(sheet, "the options of a surah")
        if sheet.scrollViews.firstMatch.waitForExistence(timeout: 5) {
            let band: ClosedRange<CGFloat> = 0.2...0.85
            noteDrag(
                "Options menu, from an option", part(within: band) { $0.identifier.hasPrefix("options_sheet_entry_") },
                by: CGVector(dx: 0, dy: -100), within: band, still: sheet.staticTexts.firstMatch
            )
        } else {
            note(false, "Options menu: all of it fits even with large text")
        }
        largeText = false
    }

    func testI_RecitersList() {
        flow = "si"
        launch(["-BayaanStartTab", "reciters"] + english)
        see(element("browse_reciters_screen"), "the list of reciters", timeout: 60)
        noteDrag("List of reciters, from a card", part { $0.identifier.hasPrefix("browse_reciter_card_") }, by: upward)
    }

    func testJ_SearchResults() {
        flow = "sj"
        openSearch()
        // Surahs rank first for this, reciters follow, and together they pass the screen.
        enter("An", into: searchField, "the search field")
        noteDrag(
            "Search results, from a surah",
            part { isNumbered($0, "search_surah_row_") || isNumbered($0, "tablet_search_surah_") },
            by: upward
        )
    }

    // MARK: - Collection

    func testK_Bookmarks() {
        flow = "sk"
        start(page: 48)
        resetReader()
        for page in savedPages {
            if page != 48 { start(page: page) }
            _ = bookmarkVerse(atHeight: 0.5)
        }
        openCollection("bookmarks")
        turnIPad()
        noteDrag("Bookmarks, from a card", part { $0.identifier.hasPrefix("collection_bookmark_card_") }, by: upward)
    }

    func testL_Notes() {
        flow = "sl"
        start(page: 48)
        resetReader()
        for page in savedPages {
            if page != 48 { start(page: page) }
            addNote(unique("Scroll"), atHeight: 0.5)
        }
        openCollection("notes")
        turnIPad()
        noteDrag("Notes, from a card", part { $0.identifier.hasPrefix("collection_note_card_") }, by: upward)
    }

    func testM_Loved() {
        flow = "sm"
        playOnwards(from: 2)
        for index in 0..<rowsPastTheScreen {
            if index > 0 { nextSurah() }
            loveSurahInPlayer()
        }
        openCollection("loved")
        turnIPad()
        noteDrag("Loved, from a row", part { isRow($0, "collection_loved_row_") }, by: upward)
    }

    func testN_PlaylistPage() {
        flow = "sn"
        let name = unique("Scroll")
        createPlaylist(name)
        // Surahs that the flow of the Loved page leaves alone: a heart that goes off tells that the next one is on.
        playOnwards(from: 20)
        for index in 0..<rowsPastTheScreen {
            if index > 0 { nextSurah() }
            loveSurahInPlayer()
            tap(element("player_options_button"), "the options of the player")
            tap(element("player_option_add_to_collection"), "Add to Collection")
            let sheet = element("bayaan_sheet_select-playlist")
            tap(sheet.buttons.matching(NSPredicate(format: "label CONTAINS %@", name)).firstMatch, "\(name) in the sheet")
            gone(sheet, "the sheet of playlists to close")
        }
        openPlaylist(name)
        turnIPad()
        noteDrag("Playlist, from a row", part { isRow($0, "playlist_track_row_") }, by: upward)

        // While it is edited the rows can be dragged into another order. These are low, so that a phone shows all
        // of them unless its text is large.
        guard !isPad else { return print("by hand: Playlist while edited: all of it fits an iPad") }
        largeText = true
        openPlaylist(name)
        tap(element("playlist_reorder_toggle"), "Edit of the playlist")
        let band: ClosedRange<CGFloat> = 0.2...0.7
        let row = part(within: band, byLabel: true) {
            $0.elementType == .staticText && $0.label.range(of: "^[0-9]+\\. ", options: .regularExpression) != nil
        }
        noteDrag("Playlist while edited, from a row", row, by: CGVector(dx: 0, dy: -100), within: band)
    }

    func testO_Playlists() {
        flow = "so"
        let name = unique("List")
        createPlaylist("\(name)-1")
        for index in 2...rowsPastTheScreen {
            tap(button(containing: "Create New Playlist"), "Create New Playlist")
            let field = element("create_playlist_name_field")
            enter("\(name)-\(index)", into: field, "the playlist's name")
            tap(element("create_playlist_save_button"), "Save of the new playlist")
            gone(field, "the New Playlist sheet to close")
        }
        turnIPad()
        noteDrag("Playlists, from a row", part { $0.identifier.hasPrefix("collection_playlist_row_") }, by: upward)
    }

    func testP_FavoriteReciters() {
        flow = "sp"
        openCollection("reciters")
        let add = element("favorite_reciters_add_button")
        if add.waitForExistence(timeout: 5) {
            add.tap()
        } else {
            tap(button(containing: "Add Reciters"), "Add Reciters")
        }
        // The sheet's identifier takes the place of the picker's own.
        let sheet = element("bayaan_sheet_favorite-reciters")
        see(sheet, "the reciters to choose from")
        waitForStillScreen()
        // A reciter's row reads "name, rewayah".
        let choices = sheet.buttons.matching(NSPredicate(format: "label CONTAINS %@", ","))
        var chosen = 0
        for _ in 0..<6 where chosen < rowsPastTheScreen {
            for choice in choices.allElementsBoundByIndex where chosen < rowsPastTheScreen {
                guard choice.isHittable, !choice.isSelected else { continue }
                choice.tap()
                chosen += 1
            }
            if chosen < rowsPastTheScreen { sheet.swipeUp() }
        }
        require(chosen >= rowsPastTheScreen, "\(rowsPastTheScreen) reciters to choose, not \(chosen)")
        tap(element("favorite_reciters_picker_done"), "Done of the reciters")
        gone(sheet, "the sheet of reciters to close")
        turnIPad()
        noteDrag("Favorite reciters, from a row", part { $0.identifier.hasPrefix("favorite_reciter_row_") }, by: upward)
    }

    /// The pages to save a verse from. The card of 2:282, alone on page 48, is taller than a phone; more cards
    /// reach past an iPad.
    private var savedPages: [Int] { isPad ? [48, 49, 50] : [48, 49] }

    /// Enough rows of a Collection page to reach well past the screen; an iPad has to be turned as well.
    private var rowsPastTheScreen: Int { isPad ? 12 : 10 }

    private func turnIPad() {
        if isPad { turn(.landscapeLeft) }
    }

    // MARK: - The drag

    /// Puts a finger on `row`, moves it by `offset` and notes it under `name` when the row did not go along.
    /// `still` is something beside the list that does not scroll: a sheet that grows carries the row with it.
    @discardableResult
    private func noteDrag(
        _ name: String,
        _ row: XCUIElement?,
        by offset: CGVector,
        within band: ClosedRange<CGFloat>? = nil,
        still: XCUIElement? = nil
    ) -> Bool {
        func stayed(_ what: String) -> Bool {
            print("by hand: \(name): \(what)")
            note(false, "\(name): \(what)")
            shot("stayed-\(findings.count)")
            return false
        }
        func place(of row: XCUIElement) -> CGPoint {
            let origin = row.frame.origin
            guard let still, still.exists else { return origin }
            return CGPoint(x: origin.x - still.frame.minX, y: origin.y - still.frame.minY)
        }
        guard let row, row.waitForExistence(timeout: 20) else { return stayed("no row to start on") }
        waitForStillScreen()
        var went: CGFloat = 0
        // A loaded simulator can lose a drag, as it loses a tap. A list that does not scroll stays both times.
        for attempt in 1...2 {
            guard row.exists, let point = touchPoint(on: row.frame, in: freeArea(band)) else {
                return stayed("the row is not on the screen")
            }
            let before = place(of: row)
            let start = finger(at: point)
            // Held at the end, so that the list does not run on and take the row out of sight.
            start.press(forDuration: 0.05, thenDragTo: start.withOffset(offset), withVelocity: .default, thenHoldForDuration: 0.3)
            waitForStillScreen()
            guard row.exists else { return stayed("the row went away") }
            let after = place(of: row)
            let sideways = offset.dx != 0
            went = sideways ? after.x - before.x : after.y - before.y
            if (sideways ? offset.dx : offset.dy) < 0 { went = -went }
            if went > 30 {
                print("by hand: \(name): scrolled \(Int(went)) points\(attempt > 1 ? " at the second drag" : "")")
                return true
            }
        }
        return stayed("did not scroll, the row went \(Int(went)) points")
    }

    /// A row that a finger can be put on, nearest to the middle of the free part of the screen, of those that
    /// `matches` takes. One look at the whole screen finds it, as asking row by row takes minutes. It is returned
    /// by its identifier, or its label, so that the same one is found again after the drag.
    private func part(
        in container: String? = nil,
        within band: ClosedRange<CGFloat>? = nil,
        byLabel: Bool = false,
        where matches: (XCUIElementSnapshot) -> Bool
    ) -> XCUIElement? {
        var found: String?
        waitUntil(20) {
            found = nameOfPart(in: container, within: band, byLabel: byLabel, where: matches)
            return found != nil
        }
        guard let found else { return nil }
        let scope = container.map { element($0).descendants(matching: .any) } ?? app.descendants(matching: .any)
        let query = byLabel ? scope.matching(NSPredicate(format: "label == %@", found)) : scope.matching(identifier: found)
        return query.firstMatch
    }

    private func nameOfPart(
        in container: String?,
        within band: ClosedRange<CGFloat>?,
        byLabel: Bool,
        where matches: (XCUIElementSnapshot) -> Bool
    ) -> String? {
        guard let root = try? app.snapshot() else { return nil }
        var frames: [String: [CGRect]] = [:]
        var open: [(part: XCUIElementSnapshot, isInside: Bool)] = [(root, container == nil)]
        while let next = open.popLast() {
            if next.isInside, matches(next.part) {
                let name = byLabel ? next.part.label : next.part.identifier
                if !name.isEmpty { frames[name, default: []].append(next.part.frame) }
            }
            open.append(contentsOf: next.part.children.map { ($0, next.isInside || $0.identifier == container) })
        }
        let free = freeArea(band)
        // Not a name that rows in two places share: after the drag it could find the other one.
        let places = frames.compactMap { name, all -> (name: String, off: CGFloat)? in
            guard let frame = all.first, all.allSatisfy({ $0 == frame }), let point = touchPoint(on: frame, in: free) else {
                return nil
            }
            return (name, abs(point.y - free.midY))
        }
        return places.min { $0.off < $1.off }?.name
    }

    /// The part of the window that a finger can use: between the bars, given in parts of its height, and above
    /// the keyboard while that is up.
    private func freeArea(_ band: ClosedRange<CGFloat>?) -> CGRect {
        let band = band ?? 0.14...0.82
        let window = app.windows.firstMatch.frame
        let keyboard = app.keyboards.firstMatch
        var bottom = window.height * band.upperBound
        if keyboard.exists { bottom = min(bottom, keyboard.frame.minY - 20) }
        let top = window.height * band.lowerBound
        return CGRect(x: window.minX, y: top, width: window.width, height: max(0, bottom - top))
    }

    private func touchPoint(on frame: CGRect, in free: CGRect) -> CGPoint? {
        let shown = frame.intersection(free)
        guard !shown.isNull, shown.width >= 8, shown.height >= 8 else { return nil }
        return CGPoint(x: shown.midX, y: shown.midY)
    }

    private func finger(at point: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: point.x, dy: point.y))
    }

    // MARK: - What is a row

    private func isArabic(_ text: String) -> Bool {
        text.unicodeScalars.contains { (0x0621...0x064A).contains($0.value) }
    }

    /// The translations are the only long texts of the list in other letters.
    private func isTranslation(_ part: XCUIElementSnapshot) -> Bool {
        part.label.count > 80 && !isArabic(part.label)
    }

    /// "queue_row_3", and not "queue_row_more_3".
    private func isNumbered(_ part: XCUIElementSnapshot, _ prefix: String) -> Bool {
        part.identifier.hasPrefix(prefix) && Int(part.identifier.dropFirst(prefix.count)) != nil
    }

    /// A Collection row, whose options button has the row's identifier with "_options".
    private func isRow(_ part: XCUIElementSnapshot, _ prefix: String) -> Bool {
        part.identifier.hasPrefix(prefix) && !part.identifier.hasSuffix("_options")
    }

    // MARK: - Setting up

    private func closeVerseSheetLeftOpen() {
        // A long press that wins over a drag opens it, and it would cover the rows of the next check.
        if element("verse_action_bookmark").exists { dismissVerseSheet() }
    }

    /// The switch of the Mushaf settings, which shows with the list view.
    private func setWordByWord(_ on: Bool) {
        openSettings()
        let toggle = app.switches.matching(NSPredicate(format: "label == %@", "Word by Word")).firstMatch
        bring(toggle, "the Word by Word switch")
        if (toggle.value as? String == "1") != on {
            turnSwitch(toggle, at: 0.5, "Word by Word to turn \(on ? "on" : "off")")
        }
        closeSettings()
    }

    /// Plays a surah of Mishary Alafasi from its row on his page, so that the surahs after it are queued, and
    /// opens the full player on it, paused.
    private func playOnwards(from surah: Int) {
        openMishary()
        if element(identifierStartsWith: "surah_card_").exists {
            tap(element("reciter_view_mode_toggle"), "the list of the reciter's page")
        }
        play(surah: surah)
        openPlayerPaused()
    }

    /// Opens the full player on a surah of Mishary Alafasi and pauses it, so that its text stands still. A link
    /// plays the surah without its row on the reciter's page, which would have to be scrolled to, and queues
    /// nothing after it.
    private func playFromLink(surah: Int) {
        launch(["-BayaanOpenURL", "bayaan://reciter/mishary-alafasi/\(surah)"] + english)
        see(element("reciter_detail_screen"), "the reciter's page after the link", timeout: 60)
        require(waitUntil(60) { smallPlayerButton.exists && smallPlayerButton.label == "Pause" }, "surah \(surah) to play")
        openPlayerPaused()
    }

    private func openPlayerPaused() {
        waitForStillScreen()
        // A first tap soon after a link has been lost before.
        for _ in 0..<2 where !isFullPlayerOnShow {
            tap(smallPlayer, "the small player")
            waitUntil(8) { isFullPlayerOnShow }
        }
        require(isFullPlayerOnShow, "the full player")
        tap(playPause, "Pause")
        require(waitUntil(15) { playPause.label == "Play" }, "the recitation to pause")
    }

    /// Between the player's header and, on a phone, its controls, which lie over the lower rows.
    private var playerBand: ClosedRange<CGFloat> {
        let heart = element("player_love_button")
        guard !isPad, heart.exists else { return 0.18...0.8 }
        return 0.18...max(0.4, (heart.frame.minY - 24) / app.windows.firstMatch.frame.height)
    }

    private func loveSurahInPlayer() {
        let heart = element("player_love_button")
        see(heart, "the heart of the player")
        if heart.label == "Add to Loved" { tap(heart, "Add to Loved") }
        require(waitUntil(15) { heart.label == "Remove from Loved" }, "the surah in the player to be loved")
    }

    /// The heart is off again once the next surah, which nothing has loved, is on.
    private func nextSurah() {
        let heart = element("player_love_button")
        let next = element("player_next_button")
        tap(next, "Next in the player")
        if !waitUntil(10, { heart.label == "Add to Loved" }) {
            print("TAP LOST: Next in the player")
            tap(next, "Next in the player")
        }
        require(waitUntil(20) { heart.label == "Add to Loved" }, "the next surah in the player")
    }
}
