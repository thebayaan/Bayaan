// @ai-generated
import XCTest

/// Whether the app gives back what its pages take. Each flow repeats one action and ends with what a
/// person would see, so that a repetition that did nothing does not pass as one that costs nothing.
@MainActor
final class AppWalkMemoryUITests: AppWalkMemoryCase {
    private var pageOnShow: Int {
        guard let page = readerTitleText.range(of: "(?<=Page )[0-9]+", options: .regularExpression) else { return 0 }
        return Int(readerTitleText[page]) ?? 0
    }

    private func turnPages(_ name: String, from first: Int) {
        var turns = 0
        repeatAndMeasure(name, warmUp: 20, each: 20) { _ in
            app.swipeRight()
            turns += 1
        }
        // A swipe during the turn before it can be lost.
        let page = pageOnShow
        note(page >= first + turns * 3 / 4, "\(name): page \(page) after \(turns) turns from page \(first)")
    }

    // MARK: - Reader

    func testA_Pages() {
        flow = "memory-pages"
        start(page: 20)
        resetReader()
        turnPages("pages", from: 20)
        report()
    }

    func testB_List() {
        flow = "memory-list"
        start(page: 3)
        openSettings()
        choose("settings_view_list")
        // Sideways, as a new install has it, a swipe up stays on its page.
        choose("settings_scroll_vertical")
        closeSettings()
        repeatAndMeasure("list", warmUp: 20, each: 20) { _ in app.swipeUp(velocity: .fast) }
        // Scrolling hides the header and the toolbar.
        if !button("Mushaf settings").exists { app.windows.firstMatch.tap() }
        let page = pageOnShow
        note(page > 10, "list: still on page \(page)")
        resetReader()
        report()
    }

    func testC_PagesOfWarsh() {
        flow = "memory-warsh"
        start(page: 20)
        openSettings()
        pickRewayah("warsh")
        closeSettings()
        require(waitUntil(20) { readerTitleText.contains("Warsh") }, "the reader in Warsh, not '\(readerTitleText)'")
        turnPages("warsh", from: 20)
        note(readerTitleText.contains("Warsh"), "warsh: the reader ended in '\(readerTitleText)'")
        resetReader()
        report()
    }

    func testD_VerseSheet() {
        flow = "memory-sheet"
        start(page: 50)
        repeatAndMeasure("sheet", warmUp: 6, each: 6) { _ in
            longPressVerse(atHeight: 0.45)
            dismissVerseSheet()
        }
        notePage(50, "after the verse sheets")
        report()
    }

    // MARK: - Player

    func testE_Player() {
        flow = "memory-player"
        openMishary()
        play(surah: 2)
        repeatAndMeasure("player", warmUp: 8, each: 8) { _ in
            tap(smallPlayer, "the small player")
            // The closed player stays in the window with its controls listed, and a busy Mac can miss a tap.
            if !waitUntil(15, { isFullPlayerOnShow }), smallPlayer.isHittable {
                print("TAP LOST: the small player")
                smallPlayer.tap()
            }
            require(waitUntil(30) { isFullPlayerOnShow && playPause.isHittable }, "the full player on the screen")
            tap(element("player_close_button"), "the button that closes the player")
            if !waitUntil(15, { !isFullPlayerOnShow }) {
                print("TAP LOST: the button that closes the player")
                element("player_close_button").tap()
            }
            require(waitUntil(30) { !isFullPlayerOnShow && smallPlayer.isHittable }, "the full player to close")
        }
        openPlayer()
        requirePlaying("after all that")
        report()
    }

    func testF_NextTrack() {
        flow = "memory-next"
        openMishary()
        play(surah: 2)
        openPlayer()
        let title = element("player_surah_name")
        var changes = 0
        var taps = 0
        repeatAndMeasure("next", warmUp: 8, each: 8) { _ in
            let before = title.label
            element("player_next_button").tap()
            taps += 1
            if waitUntil(10, { title.label != before }) { changes += 1 }
        }
        // A busy Mac gets through fewer rounds.
        note(changes * 4 >= taps * 3, "next: only \(changes) other surahs after \(taps) taps")
        requirePlaying("after the last Next")
        report()
    }

    // MARK: - Pages of the app

    func testG_ReciterPages() throws {
        flow = "memory-reciters"
        struct Reciter: Decodable { let id: String; let name: String }
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 { root.deleteLastPathComponent() }
        let data = try Data(contentsOf: root.appendingPathComponent("data/reciters-fallback.json"))
        let reciters = try JSONDecoder().decode([Reciter].self, from: data)
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        see(element("home_scroll_view"), "Home", timeout: 30)
        let page = element("reciter_detail_screen")
        repeatAndMeasure("reciters", warmUp: 10, each: 10) { number in
            let reciter = reciters[number % reciters.count]
            openWhileRunning("bayaan://reciter/\(reciter.id)")
            see(page, "the page of reciter \(number + 1)")
            // A page is there already after the first link, so the name tells whether this one was followed.
            see(anything(containing: reciter.name), "the page of \(reciter.name)")
        }
        report()
    }

    func testH_Tabs() {
        flow = "memory-tabs"
        launch(["-BayaanStartTab", "home", "-BayaanLanguage", "en"])
        see(element("home_scroll_view"), "Home", timeout: 30)
        let screens = [
            ("Surahs", "surahs_screen"), ("Collection", "collection_root_screen"), ("Settings", "settings_root_view"),
            ("Search", "search_screen"), ("Home", "home_scroll_view"),
        ]
        repeatAndMeasure("tabs", warmUp: 3, each: 3) { _ in
            for (tab, screen) in screens {
                openTab(tab)
                see(element(screen), "the screen of the \(tab) tab")
            }
        }
        report()
    }

    func testI_Adhkar() {
        flow = "memory-adhkar"
        launch(["-BayaanOpenURL", "bayaan://adhkar/morning-adhkar/78", "-BayaanLanguage", "en"])
        let first = element("dhikr_reader_page_78")
        see(first, "the dhikr 78", timeout: 45)
        // Ten pages forward and ten back, again and again.
        repeatAndMeasure("adhkar", warmUp: 20, each: 20) { number in
            if number % 20 < 10 { app.swipeLeft() } else { app.swipeRight() }
        }
        see(element(identifierStartsWith: "dhikr_reader_page_"), "a dhikr after all that")
        report()
    }

    func testJ_Search() {
        flow = "memory-search"
        openSearch()
        let words = ["mercy", "رحمة", "Mishary", "2:255", "light", "Baqarah", "صبر", "garden", "Husary", "mountain"]
        let field = searchField
        repeatAndMeasure("search", warmUp: 5, each: 5) { number in
            let word = words[number % words.count]
            field.typeText(word)
            waitUntil(1.5) { false }
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: word.count))
        }
        field.typeText("Mishary")
        see(element(identifierStartsWith: "search_reciter_row_"), "a reciter among the results")
        report()
    }
}
