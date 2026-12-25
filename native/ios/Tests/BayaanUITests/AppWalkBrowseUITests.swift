// @ai-generated
import UIKit
import XCTest

/// Walks through what the first walks left out: search and its history, playlists, favourites, downloads,
/// settings, What's New, links from outside and Arabic. Run by `scripts/walk-ios.sh`.
@MainActor
final class AppWalkBrowseUITests: AppWalkCase {
    let english = ["-BayaanLanguage", "en"]

    // MARK: - What's New

    /// First by name, because only a new install shows the welcome by itself.
    func testA_WhatsNew() {
        flow = "whatsnew"
        launch(english)
        let skip = element("whats_new_onboarding_skip")
        let isCleanInstall = ProcessInfo.processInfo.environment["BAYAAN_WALK_CLEAN_INSTALL"] == "1"
        if skip.waitForExistence(timeout: isCleanInstall ? 60 : 10) {
            shot("welcome")
            tap(skip, "Skip on the welcome")
            gone(skip, "the welcome to close")
        } else {
            require(!isCleanInstall, "the welcome on the first start")
        }

        launch(english)
        see(element("home_hero_section"), "the Home feed", timeout: 60)
        require(!skip.waitForExistence(timeout: 6), "no welcome on the second start")
        shot("second-start")

        openTab("Settings")
        let row = element("settings_row_whatsNew")
        scrollTo(row, "What's New in Settings")
        row.tap()
        see(element("settings_subpage_whats_new"), "the What's New page")
        shot("from-settings")
    }

    // MARK: - Search

    func testB_SearchAndRecents() {
        flow = "search"
        openSearch()
        let clear = element("search_clear_recents_button")
        if clear.waitForExistence(timeout: 4) { clear.tap() }

        // A reciter by name.
        enter("Mishary", into: searchField, "the search field")
        let reciter = element(identifierStartsWith: "search_reciter_row_")
        see(reciter, "a reciter for 'Mishary'", timeout: 30)
        shot("reciter")
        reciter.tap()
        see(element("reciter_detail_screen"), "the reciter's page", timeout: 30)

        // The same surah in English and in Arabic.
        for (query, name) in [("Kahf", "english"), ("الكهف", "arabic")] {
            openSearch()
            enter(query, into: searchField, "the search field")
            let surah = element("search_surah_row_18")
            see(surah, "Al-Kahf for '\(query)'", timeout: 30)
            shot("surah-\(name)")
            surah.tap()
            require(readerTitle.waitForExistence(timeout: 30), "the Mushaf to open from the surah")
            require(readerTitleText.contains("Al-Kahf"), "Al-Kahf in the Mushaf, not '\(readerTitleText)'")
        }

        // Both are remembered after a restart, and Clear forgets them for good.
        openSearch()
        see(element("search_recent_section"), "the recent searches after a restart", timeout: 30)
        see(element("search_recent_surah_18"), "Al-Kahf among the recent searches")
        see(anything(containing: "Mishary"), "the reciter among the recent searches")
        shot("recents")
        tap(clear, "Clear of the recent searches")
        see(element("search_empty_state"), "the search without a history")
        openSearch()
        see(element("search_empty_state"), "the search still without a history after a restart", timeout: 30)
        shot("cleared")
    }

    /// Opens the Search tab with the cursor in the field.
    func openSearch() {
        launch(["-BayaanStartTab", "search"] + english)
        tap(searchField, "the search field", timeout: 30)
    }

    // MARK: - Playlist

    func testC_PlaylistEdited() {
        flow = "playlist"
        let name = unique("Edit")
        createPlaylist(name)
        launch(["-BayaanStartTab", "home"] + english)
        openFirstReciter()
        let surahs = (1...3).map { addToPlaylist(name, surah: $0) }

        openPlaylist(name)
        require(waitUntil(20) { surahs.allSatisfy { anything(containing: $0).exists } }, "\(surahs) in the playlist")
        shot("three-surahs")

        // The last one added stands first. It goes below the second.
        requireOrder([surahs[2], surahs[1], surahs[0]], "after adding them")
        let edit = element("playlist_reorder_toggle")
        tap(edit, "Edit of the playlist")
        let handles = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Reorder"))
        require(waitUntil(15) { handles.count >= 3 }, "a handle on every row; there are \(handles.count)")
        shot("edit")
        let first = handles.element(boundBy: 0).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        let second = handles.element(boundBy: 1).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.9))
        first.press(forDuration: 0.8, thenDragTo: second)
        tap(edit, "Done of the playlist")
        requireOrder([surahs[1], surahs[2], surahs[0]], "after moving the first")
        shot("moved")

        removeFromPlaylist(surahs[0])
        rename(name, to: "\(name) new")

        // All of it is kept.
        openPlaylist("\(name) new")
        requireOrder([surahs[1], surahs[2]], "after a restart")
        require(!anything(containing: surahs[0]).exists, "\(surahs[0]) to stay removed")
        shot("after-restart")
        tap(element("collection_header_play_button"), "Play All of the playlist")
        seeMiniPlayer(surahs[1])
        require(upNextOfPlayer().first == surahs[2], "\(surahs[2]) as the next surah")
        shot("playing-in-order")

        openPlaylist("\(name) new")
        tap(element("collection_header_options_button"), "the playlist's options")
        tap(button(containing: "Delete Playlist"), "Delete Playlist in the menu")
        tap(confirmation("Delete"), "Delete of the question")
        shot("deleted")
        openPlaylists()
        waitForStillScreen()
        require(!button(containing: name).exists, "the playlist to stay deleted")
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

    private func removeFromPlaylist(_ surah: String) {
        tap(optionsButton(beside: anything(containing: surah), rows: "playlist_track_row_"), "the options of \(surah)")
        let remove = button(containing: "Remove from Playlist")
        scrollTo(remove, "Remove from Playlist in the menu", bottomMargin: 30)
        remove.tap()
        gone(anything(containing: surah), "\(surah) to leave the playlist")
        shot("removed")
    }

    private func rename(_ name: String, to newName: String) {
        tap(element("collection_header_options_button"), "the playlist's options")
        tap(button(containing: "Edit Playlist"), "Edit Playlist in the menu")
        let field = element("create_playlist_name_field")
        tap(field, "the playlist's name")
        let old = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count))
        enter(newName, into: field, "the playlist's name")
        tap(element("create_playlist_save_button"), "Save of the playlist")
        gone(field, "the Edit Playlist sheet to close")
        see(anything(containing: newName), "the new name on the playlist's page")
        shot("renamed")
    }

    private func requireOrder(_ surahs: [String], _ when: String) {
        func tops() -> [CGFloat] { surahs.map { anything(containing: $0) }.map { $0.exists ? $0.frame.minY : -1 } }
        let isOrdered = waitUntil(15) {
            let now = tops()
            return !now.contains(-1) && now == now.sorted() && Set(now).count == now.count
        }
        require(isOrdered, "the order \(surahs) \(when); they start at \(tops())")
    }

    // MARK: - Favourites and Loved

    func testD_FavoriteAndLoved() {
        flow = "favorite"
        launch(["-BayaanStartTab", "home"] + english)
        openFirstReciter()
        let favorite = element("reciter_favorite_button")
        see(favorite, "Favorite on the reciter's page")
        let before = favorite.value as? String ?? ""
        favorite.tap()
        require(waitUntil(10) { (favorite.value as? String ?? "") != before }, "the Favorite button to change from '\(before)'")
        let row = element("reciter_surah_row_2")
        scrollTo(row, "surah 2 of the reciter")
        let surah = surahName(ofRow: row.label)
        tap(element("reciter_surah_row_options_2"), "the options of \(surah)")
        tap(button(containing: "Add to Loved"), "Add to Loved in the menu")
        shot("reciter")

        openCollection("reciters")
        let options = element(identifierStartsWith: "favorite_reciter_options_")
        see(options, "the favourite reciter after a restart", timeout: 30)
        shot("favorites")
        options.tap()
        tap(button(containing: "Remove from Favorites"), "Remove from Favorites in the menu")
        see(element("collection_favorite_reciters_empty"), "no favourite reciters")

        openCollection("loved")
        let loved = element(identifierStartsWith: "collection_loved_row_")
        see(loved, "the loved surah after a restart", timeout: 30)
        require(anything(containing: surah).exists, "\(surah) among the loved surahs")
        shot("loved")
        tap(optionsButton(beside: loved, rows: "collection_loved_row_"), "the options of \(surah)")
        tap(button(containing: "Remove from Loved"), "Remove from Loved in the menu")
        see(element("collection_loved_empty"), "no loved surahs")

        openCollection("reciters")
        see(element("collection_favorite_reciters_empty"), "still no favourite reciters after a restart", timeout: 30)
        openCollection("loved")
        see(element("collection_loved_empty"), "still no loved surahs after a restart", timeout: 30)
        shot("both-empty")
    }

    // MARK: - System playlist

    func testE_SystemPlaylist() {
        flow = "system"
        launch(["-BayaanStartTab", "search"] + english)
        let tile = element(identifierStartsWith: "explore_playlist_")
        scrollTo(tile, "a playlist on Search")
        tile.tap()
        see(element(identifierStartsWith: "system_playlist_detail_"), "the page of the playlist", timeout: 30)
        let track = element(identifierStartsWith: "system_playlist_track_")
        see(track, "the surahs of the playlist", timeout: 30)
        let names = systemPlaylistRows().map { surahName(ofRow: $0.label) }
        require(names.count >= 3, "three surahs on the screen, not \(names)")
        shot("page")
        tap(element("system_playlist_play_all"), "Play of the playlist")
        // Without a default reciter the app asks for one first.
        let choice = element("mushaf_reciter_picker_row")
        if !waitUntil(8, { miniPlayer.exists }), choice.waitForExistence(timeout: 10) {
            shot("choose-reciter")
            choice.tap()
            if !waitUntil(15, { miniPlayer.exists }) {
                tap(element("system_playlist_play_all"), "Play of the playlist, now with a reciter")
            }
        }
        require(
            waitUntil(60) { miniPlayerButton.exists && miniPlayerButton.label == "Pause" },
            "the playlist to be playing; the mini player says '\(miniPlayer.exists ? miniPlayer.label : "nothing")'"
        )
        seeMiniPlayer(names[0])
        shot("playing")

        // A tap on a row plays that one.
        let third = systemPlaylistRows()[2]
        for _ in 0..<2 where !(miniPlayer.exists && miniPlayer.label.hasPrefix(names[2])) {
            third.tap()
            waitUntil(20) { miniPlayer.label.hasPrefix(names[2]) }
        }
        seeMiniPlayer(names[2])
        if names.count > 3 {
            require(upNextOfPlayer().contains(names[3]), "\(names[3]) after \(names[2])")
        }
        shot("third")
    }

    /// The rows on the screen, without their options buttons.
    private func systemPlaylistRows() -> [XCUIElement] {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier MATCHES %@", "system_playlist_track_[0-9]+"))
            .allElementsBoundByIndex.filter { $0.exists && $0.isHittable }
    }

    // MARK: - Downloads and storage

    func testF_DownloadsRemoved() {
        flow = "downloads"
        downloadFirstSurah()
        // A single reciter's downloads stand in the list as surahs, without a row for the reciter.
        let group = anything(containing: "1 surah downloaded")
        openCollection("downloads")
        see(group, "the downloaded surah after a restart", timeout: 90)
        shot("downloaded")
        tap(element("collection_header_options_button"), "the options of Downloads")
        tap(button(containing: "Remove All Downloads"), "Remove All Downloads in the menu")
        tap(confirmation("Remove"), "Remove of the question")
        see(element("collection_downloads_empty"), "no downloads")

        let playlist = unique("Stays")
        createPlaylist(playlist)
        downloadFirstSurah()
        openCollection("downloads")
        see(group, "the surah downloaded again", timeout: 90)

        // Clear cache leaves what the user made and downloaded.
        openSettingsTab()
        openSettingsPage("storage")
        let clear = element("storage_clear_cache_button")
        scrollTo(clear, "Clear cache in Storage")
        clear.tap()
        tap(confirmation("Clear"), "Clear of the question")
        see(app.alerts.firstMatch, "the message that the cache was cleared", timeout: 30)
        app.alerts.firstMatch.buttons.firstMatch.tap()
        openCollection("downloads")
        see(group, "the download after the cache was cleared", timeout: 30)
        openPlaylists()
        see(button(containing: playlist), "the playlist after the cache was cleared")
        shot("cache-cleared")

        openSettingsTab()
        let storage = element("settings_row_storage")
        scrollTo(storage, "Storage in Settings")
        storage.tap()
        let remove = element("storage_remove_downloads_button")
        scrollTo(remove, "Remove all downloads in Storage")
        shot("storage")
        remove.tap()
        tap(confirmation("Remove"), "Remove of the question")
        see(app.alerts.firstMatch, "the message that the downloads were removed", timeout: 30)
        shot("storage-cleared")
        app.alerts.firstMatch.buttons.firstMatch.tap()

        openCollection("downloads")
        see(element("collection_downloads_empty"), "no downloads after a restart", timeout: 30)
        shot("empty")
        openPlaylists()
        see(button(containing: playlist), "the playlist after the downloads were removed")
    }

    private func downloadFirstSurah() {
        launch(["-BayaanStartTab", "home"] + english)
        openFirstReciter()
        let row = element("reciter_surah_row_1")
        scrollTo(row, "surah 1 of the reciter")
        tap(element("reciter_surah_row_options_1"), "the options of surah 1")
        let download = app.buttons.matching(NSPredicate(format: "label == %@", "Download")).allElementsBoundByIndex
        // The page has a Download button too; the menu's lies last in the tree.
        require(!download.isEmpty, "Download in the menu")
        (download.last { $0.isHittable } ?? download[0]).tap()
        waitForStillScreen()
        shot("download-started")
    }

    // MARK: - Settings

    func testG_SettingsKept() {
        flow = "settings"
        openSettingsTab()
        tap(element("settings_theme_picker_dark"), "Dark in Settings")
        require(waitUntil(10) { element("settings_theme_picker_dark").isSelected }, "Dark to be selected")

        openSettingsPage("defaultReciter")
        enter("Husary", into: element("default_reciter_search_input"), "the reciter search")
        let reciter = element(identifierStartsWith: "default_reciter_item_")
        see(reciter, "a reciter named Husary", timeout: 30)
        let reciterId = reciter.identifier
        reciter.tap()
        shot("default-reciter")

        // The ways to choose show only while the app does not ask every time.
        setReciterChoice(asksEveryTime: false, method: "Random Reciter")
        shot("reciter-choice")

        openSettingsTab()
        let consent = element("settings_analytics_toggle")
        scrollTo(consent, "the switch for usage data")
        let before = consent.value as? String ?? ""
        flip(consent)
        require(waitUntil(10) { (consent.value as? String ?? "") != before }, "the switch for usage data to turn")
        let after = consent.value as? String ?? ""

        // Everything again after a restart.
        openSettingsTab()
        require(waitUntil(15) { element("settings_theme_picker_dark").isSelected }, "Dark to be kept")
        scrollTo(consent, "the switch for usage data")
        require(consent.value as? String == after, "the switch for usage data to stay at \(after)")
        shot("after-restart")
        flip(consent)

        openSettingsTab()
        openSettingsPage("reciterChoice")
        require(waitUntil(15) { button(containing: "Random Reciter").isSelected }, "Random Reciter to be kept")
        openSettingsTab()
        openSettingsPage("defaultReciter")
        let current = element("default_reciter_current_card")
        see(current, "the default reciter after a restart")
        require(anything(containing: "Husary").exists || element(reciterId).isSelected, "Husary to be kept")
        shot("reciter-kept")

        openSettingsTab()
        tap(element("settings_theme_picker_system"), "Auto in Settings")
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

    /// The label of the row belongs to the switch, whose middle is therefore not on the knob.
    private func flip(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.5)).tap()
    }

    // MARK: - Links

    func testH_LinksFromOutside() {
        flow = "links"
        let pages: [(link: String, page: () -> XCUIElement, name: String)] = [
            ("bayaan://reciter/mishary-alafasi", { self.element("reciter_detail_screen") }, "the reciter's page"),
            ("bayaan://adhkar", { self.element("adhkar_hub_scroll") }, "Adhkar"),
            ("bayaan://collection/playlists", { self.element("collection_playlists_screen") }, "the playlists"),
            ("bayaan://quran/18/10", { self.readerTitle }, "the Mushaf"),
        ]
        // With the app in another tab.
        for (link, page, name) in pages {
            launch(["-BayaanStartTab", "settings"] + english)
            see(element("settings_theme_picker_light"), "Settings", timeout: 30)
            open(link)
            see(page(), "\(name) after \(link) in Settings", timeout: 30)
            shot("tab-\(name.components(separatedBy: " ").last ?? name)")
        }
        require(readerTitleText.contains("Al-Kahf"), "Al-Kahf in the Mushaf, not '\(readerTitleText)'")

        // In the background, with the Mushaf open.
        XCUIDevice.shared.press(.home)
        require(waitUntil(20) { app.state != .runningForeground }, "the app to leave the screen")
        open(pages[0].link)
        see(pages[0].page(), "\(pages[0].name) after a link to the app in the background", timeout: 30)
        gone(readerTitle, "the Mushaf to make way for the reciter")
        shot("background")

        // Closed.
        app.terminate()
        open(pages[2].link)
        let skip = element("whats_new_onboarding_skip")
        if skip.waitForExistence(timeout: 5) { skip.tap() }
        see(pages[2].page(), "\(pages[2].name) after a link that starts the app", timeout: 45)
        shot("closed")
    }

    func open(_ link: String) {
        guard let url = URL(string: link) else { return require(false, "\(link) to be a link") }
        app.open(url)
        require(app.wait(for: .runningForeground, timeout: 60), "the app in front after \(link)")
    }

    // MARK: - Arabic

    func testI_ArabicPages() {
        flow = "arabic"
        launch([
            "-AppleLanguages", "(ar)", "-BayaanLanguage", "system", "-BayaanOpenURL", "bayaan://reciter/mishary-alafasi",
        ])
        see(element("reciter_detail_screen"), "the reciter's page in Arabic", timeout: 45)
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        see(back, "the button back")
        let middle = app.windows.firstMatch.frame.midX
        require(back.frame.midX > middle, "the button back on the right; it is at \(back.frame)")
        shot("reciter")
        back.tap()
        see(element("home_hero_section"), "Home after the button back", timeout: 30)
        require(anything(containing: "الأذكار").exists || anything(containing: "قرّاء").exists, "Home in Arabic")
        shot("home")
        openTab("مكتبتي")
        tap(element("collection_category_bookmarks"), "Bookmarks in Collection")
        see(element("collection_bookmarks_screen"), "the bookmarks in Arabic")
        require(back.waitForExistence(timeout: 10) && back.frame.midX > middle, "the button back on the right in Collection")
        shot("bookmarks")
    }

    // MARK: - Shared

    /// The titles of Up Next, read in the full player's queue.
    func upNextOfPlayer() -> [String] {
        // A link's page answers before it is on the screen, and a tap then goes nowhere.
        waitForStillScreen()
        openPlayer()
        tap(element("player_queue_button"), "Queue in the full player")
        waitUntil(15) { !upNext().isEmpty }
        shot("queue")
        // "2. Al-Baqarah" is the title of a row.
        return upNext().map { $0.replacingOccurrences(of: "^[0-9]+\\. ", with: "", options: .regularExpression) }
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
