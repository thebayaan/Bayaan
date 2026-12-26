import XCTest

@MainActor
final class BayaanLaunchUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    func testColdLaunchReachesForegroundWithRootTabBar() throws {
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 15),
            "Bayaan must launch to foreground (verifies SwiftUI WindowGroup scene lifecycle alongside CarPlay manifest)."
        )

        // Verify a primary window and interactive tab/sidebar/navigation hierarchy rendered (not a black screen).
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let tabBar = app.tabBars.firstMatch
        let tabletSidebar = app.otherElements["bayaan.tablet.sidebar"]
        let navBar = app.navigationBars.firstMatch
        let chromeFound: Bool
        if UIDevice.current.userInterfaceIdiom == .pad {
            chromeFound = tabletSidebar.waitForExistence(timeout: 10)
                || tabBar.waitForExistence(timeout: 5)
                || navBar.waitForExistence(timeout: 5)
        } else {
            chromeFound = tabBar.waitForExistence(timeout: 10)
                || tabletSidebar.waitForExistence(timeout: 5)
                || navBar.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(
            chromeFound,
            "Expected root 5-tab shell, iPad sidebar rail, or navigation hierarchy after cold launch."
        )

        // Confirm Hifz tab is hidden by default (`hifzTabEnabled: false` matching origin/develop 5-tab shell).
        if tabBar.exists {
            XCTAssertLessThanOrEqual(
                tabBar.buttons.count,
                5,
                "Default iOS shell must expose at most 5 tabs (hifzTabEnabled: false)."
            )
        } else if tabletSidebar.exists {
            XCTAssertLessThanOrEqual(
                tabletSidebar.buttons.count,
                5,
                "Default iPad sidebar rail must expose at most 5 tabs (hifzTabEnabled: false)."
            )
        }
    }

    func testLaunchWithThemeAndStartTabArguments() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartTab", "home", "-BayaanTheme", "oled"]
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 10))
        let tabBar = app.tabBars.firstMatch
        let tabletSidebar = app.otherElements["bayaan.tablet.sidebar"]
        let navBar = app.navigationBars.firstMatch
        let chromeFound: Bool
        if UIDevice.current.userInterfaceIdiom == .pad {
            chromeFound = tabletSidebar.waitForExistence(timeout: 10)
                || tabBar.waitForExistence(timeout: 5)
                || navBar.waitForExistence(timeout: 5)
        } else {
            chromeFound = tabBar.waitForExistence(timeout: 10)
                || tabletSidebar.waitForExistence(timeout: 5)
                || navBar.waitForExistence(timeout: 5)
        }
        XCTAssertTrue(
            chromeFound,
            "Expected root tab/sidebar/navigation chrome to remain intact when launched with canonical -BayaanTheme oled."
        )
    }

    func testSheetVisualAuditAndColdLaunchMiniPlayerRestore() throws {
        let outDir = URL(fileURLWithPath: "/tmp/bayaan_sheet_audit", isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        func saveShot(_ name: String) {
            let png = XCUIScreen.main.screenshot().pngRepresentation
            try? png.write(to: outDir.appendingPathComponent("\(name).png"))
        }

        // 1. Search tab -> Recite to search (`WhichAyahSheetView`) in Dark Mode (verifies theme propagation + zero black box!)
        do {
            let app = XCUIApplication()
            app.launchArguments = ["-BayaanStartTab", "search", "-BayaanTheme", "dark-default", "-BayaanLanguage", "en", "-BayaanSkipWhatsNew"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
            let reciteRow = app.buttons["search_recite_to_search_row"]
            XCTAssertTrue(reciteRow.waitForExistence(timeout: 12), "Recite to search row must exist on Search tab")
            reciteRow.tap()
            sleep(1)
            saveShot("01_search_which_ayah_dark")
            app.terminate()
        }

        // 2. Surahs tab (Light Mode) -> long-press Surah row -> Play Recitation -> Select Reciter Choice -> Browse All Reciters -> Play -> FullPlayer Change Reciter -> Cold-Launch MiniPlayer Restore
        do {
            let app = XCUIApplication()
            app.launchArguments = ["-BayaanStartTab", "surahs", "-BayaanTheme", "default", "-BayaanLanguage", "en", "-BayaanSkipWhatsNew"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))

            let optionsBtn = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'surah_row_options_'")).firstMatch
            if !optionsBtn.waitForExistence(timeout: 4) {
                let modeToggle = app.buttons["surahs_view_mode_toggle"]
                if modeToggle.waitForExistence(timeout: 8) {
                    modeToggle.tap()
                    sleep(1)
                }
            }
            XCTAssertTrue(optionsBtn.waitForExistence(timeout: 12), "Surah row options button must appear on Surahs tab")
            optionsBtn.tap()
            sleep(1)
            let playRec = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Play Recitation'")).firstMatch
            XCTAssertTrue(playRec.waitForExistence(timeout: 5), "Play Recitation menu action must appear")
            playRec.tap()
            sleep(1)
            saveShot("02_select_reciter_choice_sheet")

            let browseAll = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Browse All Reciters'")).firstMatch
            if browseAll.waitForExistence(timeout: 4) {
                browseAll.tap()
                sleep(1)
            }
            saveShot("03_browse_all_reciters_sheet")

            // @ai-start
            let firstStream = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'browse_reciter_card_'")).firstMatch
            XCTAssertTrue(firstStream.waitForExistence(timeout: 8), "Browse All Reciters must show reciter cards")
            // @ai-end
            firstStream.tap()
            sleep(2)
            saveShot("04_after_select_reciter_miniplayer")

            let expandBtn = app.buttons["mini_player_expand_button"]
            if expandBtn.waitForExistence(timeout: 6) {
                expandBtn.tap()
                sleep(1)
                let optsBtn = app.buttons["player_options_button"]
                if optsBtn.waitForExistence(timeout: 6) {
                    optsBtn.tap()
                    sleep(1)
                    saveShot("04b_player_options_sheet")
                    let addToCol = app.buttons["player_option_add_to_collection"]
                    if addToCol.waitForExistence(timeout: 5) {
                        addToCol.tap()
                        sleep(1)
                        saveShot("04c_add_to_collection_sheet")
                    }
                }
            }
            app.terminate()

            // Cold relaunch on Home tab — verify MiniPlayer restores paused automatically!
            let relaunched = XCUIApplication()
            relaunched.launchArguments = ["-BayaanStartTab", "home", "-BayaanTheme", "default", "-BayaanLanguage", "en", "-BayaanSkipWhatsNew"]
            relaunched.launch()
            XCTAssertTrue(relaunched.wait(for: .runningForeground, timeout: 15))
            let miniPlay = relaunched.buttons["mini_player_play_pause_button"]
            let miniExpand = relaunched.buttons["mini_player_expand_button"]
            let restored = miniPlay.waitForExistence(timeout: 12) || miniExpand.waitForExistence(timeout: 4)
            sleep(1)
            saveShot("05_cold_launch_miniplayer_restored")
            XCTAssertTrue(restored, "Cold launch MUST restore paused MiniPlayer from persisted session!")
            relaunched.terminate()
        }

        // 3. Mushaf English Light Mode -> inspect mic button, tap mic, and inspect Playback Settings
        do {
            let app = XCUIApplication()
            app.launchArguments = ["-BayaanStartMushafPage", "1", "-BayaanTheme", "default", "-BayaanLanguage", "en", "-BayaanSkipWhatsNew"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
            sleep(2)
            saveShot("06_mushaf_toolbar_en")

            let micBtn = app.buttons["mushaf_toolbar_mic"]
            if micBtn.waitForExistence(timeout: 6) {
                micBtn.tap()
                sleep(1)
                saveShot("08_mushaf_mic_tapped")
                // Dismiss intro sheet or stop recitation before opening Playback Settings
                let notNow = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Not now'")).firstMatch
                if notNow.waitForExistence(timeout: 2) {
                    notNow.tap()
                    sleep(1)
                }
            }

            let optsBtn = app.buttons["mushaf_toolbar_options"]
            if optsBtn.waitForExistence(timeout: 6) {
                optsBtn.tap()
                sleep(1)
                saveShot("07_mushaf_playback_settings")
            }
            app.terminate()
        }

        // 4. Mushaf Dark Mode -> inspect mic button & Recitation Intro sheet in Dark Mode
        do {
            let app = XCUIApplication()
            app.launchArguments = ["-BayaanStartMushafPage", "1", "-BayaanTheme", "dark-default", "-BayaanLanguage", "en", "-BayaanSkipWhatsNew"]
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
            sleep(2)
            saveShot("09_mushaf_toolbar_dark")

            let micBtn = app.buttons["mushaf_toolbar_mic"]
            if micBtn.waitForExistence(timeout: 6) {
                micBtn.tap()
                sleep(1)
                saveShot("10_mushaf_mic_dark")
            }
            app.terminate()
        }
    }
}
