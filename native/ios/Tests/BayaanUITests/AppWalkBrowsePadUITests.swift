// @ai-generated
import UIKit
import XCTest

/// Walks through what only an iPad has: the sidebar with all its entries, turning in the middle of a page
/// and of a sheet, the keyboard, and the sidebar on the right in Arabic. XCUITest cannot put two apps
/// side by side, so Split View is not walked through.
@MainActor
final class AppWalkBrowsePadUITests: AppWalkCase {
    private func begin(_ name: String) throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "For an iPad")
        flow = name
        XCUIDevice.shared.orientation = .portrait
    }

    override func endFlow() {
        super.endFlow()
        XCUIDevice.shared.orientation = .portrait
    }

    private func start(_ tab: String) {
        launch(["-BayaanStartTab", tab, "-BayaanLanguage", "en"])
        see(element("bayaan_tab_home"), "the sidebar", timeout: 45)
        waitForStillScreen()
    }

    private func turn(_ orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        let turned = waitUntil(20) {
            let frame = app.windows.firstMatch.frame
            return (frame.width > frame.height) == orientation.isLandscape
        }
        require(turned, "the window to turn")
        waitForStillScreen()
    }

    func testA_SidebarFolded() throws {
        try begin("pad-fold")
        start("home")
        let loved = element("bayaan_sidebar_section_loved")
        let toggle = element("bayaan_sidebar_toggle")
        if !loved.exists { tap(toggle, "the button that unfolds the sidebar") }
        see(loved, "the sections of Collection in the wide sidebar")
        shot("wide")
        tap(toggle, "the button that folds the sidebar")
        gone(loved, "the sections of Collection to leave the folded sidebar")
        shot("folded")
        start("home")
        require(!loved.exists, "the sidebar to stay folded after a restart")
        tap(toggle, "the button that unfolds the sidebar")
        see(loved, "the wide sidebar again")
        start("home")
        see(loved, "the wide sidebar after a restart")
    }

    func testB_EveryEntry() throws {
        try begin("pad-entries")
        start("home")
        if !element("bayaan_sidebar_section_loved").exists { tap(element("bayaan_sidebar_toggle"), "the wide sidebar") }
        let entries = [
            ("bayaan_tab_surahs", "surahs_screen"),
            ("bayaan_tab_search", "search_screen"),
            ("bayaan_tab_adhkar", "adhkar_hub_scroll"),
            ("bayaan_sidebar_section_loved", "collection_loved_screen"),
            ("bayaan_sidebar_section_downloads", "collection_downloads_screen"),
            ("bayaan_sidebar_section_bookmarks", "collection_bookmarks_screen"),
            ("bayaan_sidebar_section_notes", "collection_notes_screen"),
            ("bayaan_sidebar_section_playlists", "collection_playlists_screen"),
            ("bayaan_sidebar_section_reciters", "collection_favorite_reciters_screen"),
            ("bayaan_tab_settings", "settings_ipad_split_view"),
            ("bayaan_tab_home", "home_hero_section"),
        ]
        var missing: [String] = []
        for (entry, screen) in entries {
            tap(element(entry), "\(entry) in the sidebar")
            // Settings shows a list alone when the window is narrow.
            let shows = waitUntil(15) {
                element(screen).exists || (entry == "bayaan_tab_settings" && element("settings_root_view").exists)
            }
            if !shows { missing.append("\(entry) did not open \(screen)") }
            if !waitUntil(5, { element(entry).isSelected }) { missing.append("\(entry) is not marked") }
            shot(entry)
        }
        require(missing.isEmpty, "none of these: \(missing.joined(separator: "; "))")
    }

    func testC_TurnedPageAndSheet() throws {
        try begin("pad-turn")
        start("home")
        openFirstReciter()
        turn(.landscapeLeft)
        see(element("reciter_detail_screen"), "the reciter's page after turning")
        shot("page-landscape")
        turn(.portrait)
        see(element("reciter_detail_screen"), "the reciter's page after turning back")

        launch(["-BayaanStartTab", "collection", "-BayaanLanguage", "en"])
        tap(element("collection_category_playlists"), "Playlists in Collection", timeout: 45)
        tap(button(containing: "Create New Playlist"), "Create New Playlist")
        let field = element("create_playlist_name_field")
        enter("Turned", into: field, "the playlist's name")
        turn(.landscapeLeft)
        require(field.exists && field.value as? String == "Turned", "the sheet to keep 'Turned' after turning")
        let save = element("create_playlist_save_button")
        require(waitUntil(5) { save.isHittable }, "Save in reach after turning; it is at \(save.frame)")
        shot("sheet-landscape")
        turn(.portrait)
        require(field.exists && field.value as? String == "Turned", "the sheet to keep 'Turned' after turning back")
        shot("sheet-portrait")
    }

    func testD_Keyboard() throws {
        try begin("pad-keys")
        start("home")
        var missing: [String] = []
        let keys = [
            ("2", "surahs_screen"),
            ("3", "search_screen"),
            ("4", "adhkar_hub_scroll"),
            ("5", "tablet_collection_home"),
            ("1", "home_hero_section"),
        ]
        for (key, screen) in keys {
            app.typeKey(key, modifierFlags: .command)
            let shows = waitUntil(10) {
                element(screen).exists || (key == "5" && element("collection_root_screen").exists)
            }
            if !shows { missing.append("Cmd+\(key) did not open \(screen)") }
            shot("cmd-\(key)")
        }
        app.typeKey("f", modifierFlags: .command)
        if !waitUntil(10, { element("search_screen").exists }) { missing.append("Cmd+F did not open Search") }
        waitForStillScreen()
        app.typeText("Kahf")
        if !element("search_surah_row_18").waitForExistence(timeout: 15), !element("tablet_search_results").exists {
            missing.append("typing after Cmd+F found nothing")
        }
        shot("cmd-f")
        require(missing.isEmpty, "none of these: \(missing.joined(separator: "; "))")
    }

    func testE_ArabicSidebar() throws {
        try begin("pad-arabic")
        launch(["-AppleLanguages", "(ar)", "-BayaanLanguage", "system", "-BayaanOpenURL", "bayaan://reciter/mishary-alafasi"])
        see(element("reciter_detail_screen"), "the reciter's page in Arabic", timeout: 45)
        let window = app.windows.firstMatch.frame
        let home = element("bayaan_tab_home")
        require(home.frame.midX > window.width * 0.7, "the sidebar on the right; Home is at \(home.frame)")
        let back = app.navigationBars.buttons["BackButton"].firstMatch
        see(back, "the button back")
        require(
            back.frame.midX > window.width * 0.5 && back.frame.maxX < home.frame.minX + 40,
            "the button back beside the sidebar; it is at \(back.frame)"
        )
        shot("reciter")
        back.tap()
        see(element("home_hero_section"), "Home after the button back", timeout: 30)
        shot("home")
    }
}
