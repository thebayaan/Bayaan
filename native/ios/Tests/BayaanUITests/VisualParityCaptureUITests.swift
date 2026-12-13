import CoreGraphics
import Foundation
import UIKit
import XCTest

/// Deterministic visual & interaction capture suite for Gate 2V Round 4 (M2 / M3 / M4).
/// Drives Native Swift (`Bayaan iPhone 17 Pro` & `Bayaan iPad Pro`) to every required
/// screen/sheet/state and coordinates with the host-side `xcrun simctl io` capture server
/// for exact `screenshot` PNGs and synchronized `recordVideo` MP4s.
@MainActor
final class VisualParityCaptureUITests: XCTestCase {
    private var nativeDir: String {
        ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_OUT_DIR"]
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("bayaan_visual_parity_captures", isDirectory: true)
                .path
    }

    private nonisolated var serverBase: String {
        ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_SERVER_URL"] ?? ""
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(
            serverBase.isEmpty,
            "Set BAYAAN_CAPTURE_SERVER_URL (and optionally BAYAAN_CAPTURE_OUT_DIR) to run VisualParityCaptureUITests."
        )
    }

    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    // MARK: - Host Capture Server Bridge

    @discardableResult
    private nonisolated static func callServerSync(_ base: String, _ endpoint: String, query: [String: String] = [:]) -> Bool {
        var comps = URLComponents(string: "\(base)\(endpoint)")!
        if !query.isEmpty {
            comps.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        guard let url = comps.url else { return false }
        let sem = DispatchSemaphore(value: 0)
        final class Box: @unchecked Sendable { var ok = false }
        let box = Box()
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        URLSession.shared.dataTask(with: req) { _, resp, err in
            if err == nil, let http = resp as? HTTPURLResponse, http.statusCode == 200 {
                box.ok = true
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 30)
        return box.ok
    }

    @discardableResult
    private func callServer(_ endpoint: String, query: [String: String] = [:]) -> Bool {
        Self.callServerSync(serverBase, endpoint, query: query)
    }

    private func snap(_ filename: String) {
        let path = "\(nativeDir)/\(filename)"
        XCTAssertTrue(callServer("/screenshot", query: ["path": path]), "Screenshot failed for \(filename)")
    }

    /// Captures a screenshot mid-gesture while the main thread holds a long-press (e.g. Verse 2:2 selection band).
    private func scheduleMidGestureSnap(_ filename: String, after delay: TimeInterval) -> DispatchSemaphore {
        let sem = DispatchSemaphore(value: 0)
        let base = serverBase
        let path = "\(nativeDir)/\(filename)"
        DispatchQueue.global(qos: .userInteractive).asyncAfter(deadline: .now() + delay) {
            _ = Self.callServerSync(base, "/screenshot", query: ["path": path])
            sem.signal()
        }
        return sem
    }

    private func setAppearance(_ mode: String) {
        XCTAssertTrue(callServer("/appearance", query: ["mode": mode]), "Appearance switch failed: \(mode)")
    }

    private func startVideo(_ filename: String) {
        let path = "\(nativeDir)/\(filename)"
        XCTAssertTrue(callServer("/video/start", query: ["path": path]), "Video start failed for \(filename)")
    }

    private func stopVideo() {
        XCTAssertTrue(callServer("/video/stop"), "Video stop failed")
    }

    private func waitSec(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    // MARK: - Navigation Helpers

    private func launchMushaf(page: Int = 1, theme: String = "default", extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartMushafPage", "\(page)", "-BayaanTheme", theme] + extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        _ = app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 12)
        waitForCanvasReady(in: app)
        return app
    }

    private func launchTab(_ tab: String, theme: String = "default", extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartTab", tab, "-BayaanTheme", theme] + extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        waitSec(1.0)
        return app
    }

    private func waitForCanvasReady(in app: XCUIApplication, timeout: TimeInterval = 5.0) {
        let spinner = app.activityIndicators.firstMatch
        if spinner.exists {
            let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: spinner, handler: nil)
            _ = XCTWaiter.wait(for: [gone], timeout: timeout)
        }
        waitSec(0.8)
    }

    private func openSettings(in app: XCUIApplication) {
        let settingsBtn = app.buttons["Reading Settings"]
        if !settingsBtn.exists {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            waitSec(0.4)
        }
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 10), "Top header Reading Settings button must be visible.")
        settingsBtn.tap()
        _ = app.buttons["settings_view_classic"].waitForExistence(timeout: 8)
            || app.buttons["mushaf_theme_dark-default"].waitForExistence(timeout: 4)
        waitSec(0.7)
    }

    private func dismissSettings(in app: XCUIApplication) {
        let doneBtn = app.buttons["mushaf_settings_done"]
        if doneBtn.exists && doneBtn.isHittable {
            doneBtn.tap()
        } else if isPad {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.12, dy: 0.50)).tap()
        } else {
            // MushafSettingsSheetView uses BayaanActionSheetContainer(fixedHeightFraction: 0.82);
            // top 18% of screen is the backdrop scrim.
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.08)).tap()
        }
        if !app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 4) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.22))
                .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.90)))
            _ = app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 6)
                || app.buttons["Reading Settings"].waitForExistence(timeout: 3)
        }
        waitSec(0.6)
    }

    private func dismissActionSheet(in app: XCUIApplication) {
        if app.buttons["Done"].firstMatch.exists && app.buttons["Done"].firstMatch.isHittable {
            app.buttons["Done"].firstMatch.tap()
        } else {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.06)).tap()
        }
        if !app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 4) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.22))
                .press(forDuration: 0.05, thenDragTo: app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.90)))
            _ = app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 5)
        }
        waitSec(0.5)
    }

    @discardableResult
    private func scrollToElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        scrollIdentifier: String? = nil,
        maxSwipes: Int = 8
    ) -> Bool {
        if element.exists && element.isHittable { return true }
        let explicitScroll: XCUIElement? = scrollIdentifier.flatMap { id in
            let s = app.scrollViews[id]
            return s.exists ? s : nil
        }
        let win = app.windows.firstMatch
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            if let s = explicitScroll, s.exists {
                s.swipeUp()
            } else if scrollIdentifier != nil {
                // Sheet scroll view (e.g. mushaf_settings_scroll / ambient_mixer_scroll):
                // drag inside the lower sheet body rather than picking a background full-screen ScrollView.
                win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.78))
                    .press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.28)))
            } else {
                app.swipeUp()
            }
            waitSec(0.35)
        }
        return element.exists && element.isHittable
    }

    private func ensureBaselineClassicHafs(in app: XCUIApplication) {
        openSettings(in: app)
        if app.buttons["settings_view_classic"].exists {
            app.buttons["settings_view_classic"].tap()
        }
        let dkV1 = app.buttons["settings_format_dk_v1"]
        if scrollToElement(dkV1, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 3) {
            dkV1.tap()
        }
        let accordion = app.buttons["settings_rewayah_accordion"]
        if scrollToElement(accordion, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 5) {
            let hafsRow = app.buttons["settings_rewayah_hafs"]
            if !hafsRow.exists {
                accordion.tap()
                waitSec(0.3)
            }
            if scrollToElement(hafsRow, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 3) {
                hafsRow.tap()
            }
        }
        dismissSettings(in: app)
        waitForCanvasReady(in: app)
    }

    private func selectRewayah(_ slug: String, in app: XCUIApplication) {
        openSettings(in: app)
        let accordion = app.buttons["settings_rewayah_accordion"]
        XCTAssertTrue(scrollToElement(accordion, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 10))
        let targetRow = app.buttons["settings_rewayah_\(slug)"]
        if !targetRow.exists || !targetRow.isHittable {
            accordion.tap()
            waitSec(0.4)
        }
        XCTAssertTrue(
            scrollToElement(targetRow, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 6)
                || targetRow.waitForExistence(timeout: 4)
        )
        targetRow.tap()
        dismissSettings(in: app)
        waitForCanvasReady(in: app)
    }

    func test01b_captureM2WarshAndDarkThemes() throws {
        setAppearance("light")
        var app = launchMushaf(page: 1, theme: "default")

        // m2_07_warsh_page_001_light (then restore Hafs!)
        selectRewayah("warsh", in: app)
        snap("m2_07_warsh_page_001_light.png")
        selectRewayah("hafs", in: app)

        // m2_09_mushaf_settings_light (pushed Settings -> Mushaf Settings)
        app.terminate()
        app = launchTab("settings", theme: "default")
        let mushafRowLight = app.buttons["settings_mushaf_settings_row"]
        XCTAssertTrue(mushafRowLight.waitForExistence(timeout: 10), "Settings tab must expose Mushaf Settings row")
        mushafRowLight.tap()
        XCTAssertTrue(app.buttons["settings_view_classic"].waitForExistence(timeout: 8))
        waitSec(0.8)
        snap("m2_09_mushaf_settings_light.png")

        // m2_11_reading_theme_light (pushed Settings -> Reading Theme)
        app.terminate()
        app = launchTab("settings", theme: "default")
        let themeRowLight = app.buttons["settings_reading_theme_row"]
        XCTAssertTrue(themeRowLight.waitForExistence(timeout: 10), "Settings tab must expose Reading Theme row")
        themeRowLight.tap()
        XCTAssertTrue(app.descendants(matching: .any)["reading_theme_appearance_segment"].waitForExistence(timeout: 8))
        waitSec(0.9)
        snap("m2_11_reading_theme_light.png")

        // Dark mode captures
        app.terminate()
        setAppearance("dark")

        // m2_05_page_001_dark
        app = launchMushaf(page: 1, theme: "dark-default")
        snap("m2_05_page_001_dark.png")

        // m2_06_page_604_dark
        app.terminate()
        app = launchMushaf(page: 604, theme: "dark-default")
        snap("m2_06_page_604_dark.png")

        // m2_10_mushaf_settings_dark (pushed Settings -> Mushaf Settings Dark)
        app.terminate()
        app = launchTab("settings", theme: "dark-default")
        let mushafRowDark = app.buttons["settings_mushaf_settings_row"]
        XCTAssertTrue(mushafRowDark.waitForExistence(timeout: 10), "Dark Settings tab must expose Mushaf Settings row")
        mushafRowDark.tap()
        XCTAssertTrue(app.buttons["settings_view_classic"].waitForExistence(timeout: 8))
        waitSec(0.8)
        snap("m2_10_mushaf_settings_dark.png")

        // m2_12_reading_theme_dark (pushed Settings -> Reading Theme Dark)
        app.terminate()
        app = launchTab("settings", theme: "dark-default")
        let themeRowDark = app.buttons["settings_reading_theme_row"]
        XCTAssertTrue(themeRowDark.waitForExistence(timeout: 10), "Dark Settings tab must expose Reading Theme row")
        themeRowDark.tap()
        XCTAssertTrue(app.descendants(matching: .any)["reading_theme_appearance_segment"].waitForExistence(timeout: 8))
        waitSec(0.9)
        snap("m2_12_reading_theme_dark.png")

        // Restore Light appearance
        setAppearance("light")
    }

    // MARK: - 1. M2 Mushaf Pages, Themes, Settings, Player Options & Page Turn / Chrome Fade Videos

    func test01_captureM2PagesAndThemes() throws {
        // Light mode baseline
        setAppearance("light")
        var app = launchMushaf(page: 1, theme: "default")
        ensureBaselineClassicHafs(in: app)

        // m2_01_page_001_light
        snap("m2_01_page_001_light.png")

        // int_01_mushaf_page_turn (RTL horizontal swipe p1 -> p2)
        let win = app.windows.firstMatch
        startVideo("int_01_mushaf_page_turn.mp4")
        waitSec(0.4)
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.50))
            .press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.50)))
        waitSec(1.1)
        stopVideo()

        // m2_02_page_002_light (now on Page 2, relaunch cleanly to guarantee exact initial state)
        app.terminate()
        app = launchMushaf(page: 2, theme: "default")
        snap("m2_02_page_002_light.png")

        // m2_03_page_005_light
        app.terminate()
        app = launchMushaf(page: 5, theme: "default")
        snap("m2_03_page_005_light.png")

        // m2_04_page_604_light
        app.terminate()
        app = launchMushaf(page: 604, theme: "default")
        snap("m2_04_page_604_light.png")

        // int_02_mushaf_immersive_chrome_fade on Page 1 Light
        app.terminate()
        app = launchMushaf(page: 1, theme: "default")
        let win1 = app.windows.firstMatch
        startVideo("int_02_mushaf_immersive_chrome_fade.mp4")
        waitSec(0.4)
        win1.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.50)).tap()
        waitSec(0.9)
        win1.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.50)).tap()
        waitSec(0.9)
        stopVideo()

        // m2_08_verse_2_2_selected_light (actual 400ms long-press hold on Verse 2:2 -> exact selectedVerseFill band!)
        // XCTest `press(forDuration:)` on MushafPagedCollectionHost waits ~3.5s for app idle before touch-down,
        // so 400ms long-press fires at ~t=4.0s and stays held until ~t=7.1s -> snap at t=5.20s hits dead center!
        app.terminate()
        app = launchMushaf(page: 2, theme: "default")
        let win22 = app.windows.firstMatch
        let coord22 = win22.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.446))
        let snapSem = scheduleMidGestureSnap("m2_08_verse_2_2_selected_light.png", after: 5.20)
        coord22.press(forDuration: 3.50)
        _ = snapSem.wait(timeout: .now() + 12)
        waitSec(0.5)

        // Return to Page 1 Light for Player Options + Warsh
        app.terminate()
        app = launchMushaf(page: 1, theme: "default")

        // m2_13_mushaf_player_options_light
        let playBtn = app.buttons["mushaf_toolbar_play"]
        XCTAssertTrue(playBtn.waitForExistence(timeout: 8))
        playBtn.tap()
        XCTAssertTrue(app.buttons["mushaf_audio_options_play_page"].waitForExistence(timeout: 8))
        waitSec(0.6)
        snap("m2_13_mushaf_player_options_light.png")
        dismissActionSheet(in: app)

        // m2_07_warsh_page_001_light (then restore Hafs!)
        selectRewayah("warsh", in: app)
        snap("m2_07_warsh_page_001_light.png")
        selectRewayah("hafs", in: app)

        // m2_09_mushaf_settings_light (pushed Settings -> Mushaf Settings matching 13_mushaf_settings_light.png)
        app.terminate()
        app = launchTab("settings", theme: "default")
        let mushafRowLight = app.buttons["settings_mushaf_settings_row"]
        XCTAssertTrue(mushafRowLight.waitForExistence(timeout: 10), "Settings tab must expose Mushaf Settings row")
        mushafRowLight.tap()
        XCTAssertTrue(app.buttons["settings_view_classic"].waitForExistence(timeout: 8))
        waitSec(0.8)
        snap("m2_09_mushaf_settings_light.png")

        // m2_11_reading_theme_light (pushed Settings -> Reading Theme matching 14_reading_theme_light.png)
        app.terminate()
        app = launchTab("settings", theme: "default")
        let themeRowLight = app.buttons["settings_reading_theme_row"]
        XCTAssertTrue(themeRowLight.waitForExistence(timeout: 10), "Settings tab must expose Reading Theme row")
        themeRowLight.tap()
        XCTAssertTrue(app.descendants(matching: .any)["reading_theme_appearance_segment"].waitForExistence(timeout: 8))
        waitSec(0.9)
        snap("m2_11_reading_theme_light.png")

        // Dark mode captures
        app.terminate()
        setAppearance("dark")

        // m2_05_page_001_dark
        app = launchMushaf(page: 1, theme: "dark-default")
        snap("m2_05_page_001_dark.png")

        // m2_06_page_604_dark
        app.terminate()
        app = launchMushaf(page: 604, theme: "dark-default")
        snap("m2_06_page_604_dark.png")

        // m2_10_mushaf_settings_dark (pushed Settings -> Mushaf Settings Dark matching 12_mushaf_settings_dark.png)
        app.terminate()
        app = launchTab("settings", theme: "dark-default")
        let mushafRowDark = app.buttons["settings_mushaf_settings_row"]
        XCTAssertTrue(mushafRowDark.waitForExistence(timeout: 10), "Dark Settings tab must expose Mushaf Settings row")
        mushafRowDark.tap()
        XCTAssertTrue(app.buttons["settings_view_classic"].waitForExistence(timeout: 8))
        waitSec(0.8)
        snap("m2_10_mushaf_settings_dark.png")

        // m2_12_reading_theme_dark (pushed Settings -> Reading Theme Dark matching 15_reading_theme_dark.png)
        app.terminate()
        app = launchTab("settings", theme: "dark-default")
        let themeRowDark = app.buttons["settings_reading_theme_row"]
        XCTAssertTrue(themeRowDark.waitForExistence(timeout: 10), "Dark Settings tab must expose Reading Theme row")
        themeRowDark.tap()
        XCTAssertTrue(app.descendants(matching: .any)["reading_theme_appearance_segment"].waitForExistence(timeout: 8))
        waitSec(0.9)
        snap("m2_12_reading_theme_dark.png")

        // Restore Light appearance
        setAppearance("light")
    }

    // MARK: - 2. M2 VerseActionsSheet, Reading List & Videos 03-04

    func test02b_captureM2Verse22SelectionOnly() throws {
        setAppearance("light")
        let app = launchMushaf(page: 2, theme: "default")
        let win = app.windows.firstMatch
        let coord = win.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.446))
        // XCTest `press(forDuration:)` on MushafPagedCollectionHost waits ~1.5–3.5s before touch-down;
        // holding 5.50s ensures finger stays down well past t=4.50s so `m2_08` captures cleanly mid-hold
        // BEFORE `VerseActionsSheetView` slides up (`[R4-05]`).
        let t0 = Date()
        let snapSem = scheduleMidGestureSnap("m2_08_verse_2_2_selected_light.png", after: 4.50)
        coord.press(forDuration: 5.50)
        print("=== M2_08 PRESS_ELAPSED=\(String(format: "%.2f", Date().timeIntervalSince(t0)))s ===")
        XCTAssertEqual(snapSem.wait(timeout: .now() + 14), .success)
    }

    func test02_captureM2VerseActionsAndReadingList() throws {
        setAppearance("light")
        var app = launchMushaf(page: 2, theme: "default")
        let win = app.windows.firstMatch

        // int_03: Long-press Verse 2:3 on Page 2 -> VerseActionsSheet spring presentation
        startVideo("int_03_verse_long_press_sheet_spring.mp4")
        waitSec(0.4)
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.495)).press(forDuration: 0.65)
        waitSec(1.1)
        stopVideo()

        // Ensure VerseActionsSheet Hub is open (secondary probe if needed)
        let hubOpen = app.descendants(matching: .any)["verse_actions_hub"].waitForExistence(timeout: 4)
            || app.buttons["Play from Here"].exists
            || app.buttons["Bookmark"].exists
        if !hubOpen {
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.56, dy: 0.44))
                .press(forDuration: 0.60, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.54)))
            _ = app.descendants(matching: .any)["verse_actions_hub"].waitForExistence(timeout: 6)
                || app.buttons["Play from Here"].waitForExistence(timeout: 3)
            waitSec(0.6)
        }
        snap("m2_14_verse_actions_sheet_light.png")

        // Relaunch cleanly on Page 1 before switching to Reading List mode
        app.terminate()
        app = launchMushaf(page: 1, theme: "default")

        // Switch to Reading List IN-SESSION (without terminating, so Reading List mode stays active!)
        openSettings(in: app)
        app.buttons["settings_view_list"].tap()
        dismissSettings(in: app)
        waitSec(1.2)
        snap("m2_15_reading_list_light.png")

        // Jump to Page 2 in-session via QuickJump -> record int_04_reading_list_scroll
        let qjField = app.textFields["quick_jump_search_field"]
        app.buttons["mushaf_toolbar_search"].tap()
        if qjField.waitForExistence(timeout: 6) {
            qjField.tap()
            qjField.typeText("2:1")
            let res21 = app.buttons["quick_jump_result_verse-2:1"]
            if res21.waitForExistence(timeout: 5) {
                res21.tap()
            }
        }
        waitSec(1.0)
        let win2 = app.windows.firstMatch
        startVideo("int_04_reading_list_scroll.mp4")
        waitSec(0.4)
        win2.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.74))
            .press(forDuration: 0.05, thenDragTo: win2.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.24)))
        waitSec(1.0)
        stopVideo()

        // Restore Classic Mushaf mode cleanly
        openSettings(in: app)
        app.buttons["settings_view_classic"].tap()
        dismissSettings(in: app)
    }

    // MARK: - 3b. Settled Live Tilawa Controls & Hide Text Mode (when models already downloaded)

    func test03b_captureSettledTilawaHideText() throws {
        setAppearance("light")
        let app = launchMushaf(page: 1, theme: "default")
        let micBtn = app.buttons["mushaf_toolbar_mic"]
        XCTAssertTrue(micBtn.waitForExistence(timeout: 10))
        micBtn.tap()
        let startBtn = app.buttons["recitation_intro_start_button"]
        if startBtn.waitForExistence(timeout: 2) {
            startBtn.tap()
        }
        let stopBtn = app.buttons["mushaf_toolbar_recite_stop"]
        XCTAssertTrue(stopBtn.waitForExistence(timeout: 120), "Tilawa active toolbar must appear")

        // Wait up to 20s for "Getting ready..." to transition to live listening ("Following recitation")
        let gettingReady = app.staticTexts["Getting ready…"]
        let gettingReadyAscii = app.staticTexts["Getting ready..."]
        let deadline = Date().addingTimeInterval(20)
        while Date() < deadline && (gettingReady.exists || gettingReadyAscii.exists) {
            waitSec(0.5)
        }
        waitSec(1.5)
        snap("m3_01_tilawa_mushaf_controls.png")

        let hideEye = app.buttons["mushaf_toolbar_hide_eye"]
        XCTAssertTrue(hideEye.waitForExistence(timeout: 6))
        if hideEye.label.localizedCaseInsensitiveContains("Hide") {
            hideEye.tap()
            waitSec(1.5)
        }
        snap("m3_02_tilawa_hide_text_mode.png")

        if hideEye.exists {
            hideEye.tap()
            waitSec(0.4)
        }
        stopBtn.tap()
        waitSec(0.8)
    }

    // MARK: - 3. M3 Tilawa & Hifz UI (Intro/Model Sheet, Active Controls, Hide Text, Which Ayah)

    func test03_captureM3Tilawa() throws {
        setAppearance("light")
        var app = launchMushaf(page: 1, theme: "default", extraArgs: ["-BayaanResetRecitationModels"])

        let micBtn = app.buttons["mushaf_toolbar_mic"]
        XCTAssertTrue(micBtn.waitForExistence(timeout: 10), "Hafs Page 1 must expose Tilawa mic button")

        // 1. m3_03_tilawa_recitation_settings_sheet (RecitationIntroSheetView before model download)
        micBtn.tap()
        let startBtn = app.buttons["recitation_intro_start_button"]
        XCTAssertTrue(startBtn.waitForExistence(timeout: 8), "RecitationIntroSheetView must present")
        waitSec(0.7)
        snap("m3_03_tilawa_recitation_settings_sheet.png")

        // 2. Download Tilawa model bundle & enter active listening state for m3_01 & m3_02
        startBtn.tap()
        let stopBtn = app.buttons["mushaf_toolbar_recite_stop"]
        let becameActive = stopBtn.waitForExistence(timeout: 150)
        print("=== NATIVE TILAWA ACTIVE=\(becameActive) ===")
        if becameActive {
            // Wait up to 20s for "Getting ready..." to transition to live listening ("Following recitation")
            let gettingReady = app.staticTexts["Getting ready…"]
            let gettingReadyAscii = app.staticTexts["Getting ready..."]
            let deadline = Date().addingTimeInterval(20)
            while Date() < deadline && (gettingReady.exists || gettingReadyAscii.exists) {
                waitSec(0.5)
            }
            waitSec(1.5)
        } else {
            waitSec(1.0)
        }

        // Capture m3_01 (settled live active Tilawa toolbar)
        snap("m3_01_tilawa_mushaf_controls.png")

        if becameActive {
            let hideEye = app.buttons["mushaf_toolbar_hide_eye"]
            XCTAssertTrue(hideEye.waitForExistence(timeout: 6))
            if hideEye.label.localizedCaseInsensitiveContains("Hide") {
                hideEye.tap()
                waitSec(1.5)
            }
            snap("m3_02_tilawa_hide_text_mode.png")

            // Turn hideText back OFF and stop recitation cleanly
            if hideEye.exists {
                hideEye.tap()
                waitSec(0.4)
            }
            stopBtn.tap()
            waitSec(0.8)
        } else {
            // Capture m3_02 honestly even if download/mic could not activate
            snap("m3_02_tilawa_hide_text_mode.png")
        }

        // 3. m3_04_tilawa_which_ayah_or_history_sheet (WhichAyahSheetView via 'Recite to search' on SearchView!)
        app.terminate()
        app = launchTab("search", theme: "default")
        let reciteToSearchRow = app.buttons["search_recite_to_search_row"]
        XCTAssertTrue(
            reciteToSearchRow.waitForExistence(timeout: 10),
            "SearchView must expose 'Recite to search' row (`search_recite_to_search_row`)"
        )
        reciteToSearchRow.tap()
        XCTAssertTrue(
            app.staticTexts["Which ayah?"].waitForExistence(timeout: 10)
                || app.buttons["which_ayah_done_button"].waitForExistence(timeout: 2),
            "WhichAyahSheetView must present over SearchView"
        )
        let whichAyahStart = app.buttons["which_ayah_start_button"]
        if whichAyahStart.waitForExistence(timeout: 1.5) {
            whichAyahStart.tap()
            _ = app.staticTexts["Listening…"].waitForExistence(timeout: 90)
                || app.staticTexts["Listening..."].waitForExistence(timeout: 2)
        } else {
            _ = app.staticTexts["Listening…"].waitForExistence(timeout: 10)
                || app.staticTexts["Listening..."].waitForExistence(timeout: 2)
        }
        waitSec(1.0)
        snap("m3_04_tilawa_which_ayah_or_history_sheet.png")
    }

    // MARK: - 4. M4 Audio Player, MiniPlayer, Follow-Along, Ambient Mixer, Listening Menu & Video 05

    private func startPlaybackViaReciterSwitcher(in app: XCUIApplication, query: String = "Mustafa") {
        let switcherBtn = app.buttons["player_reciter_switcher_button"]
        XCTAssertTrue(switcherBtn.waitForExistence(timeout: 12))
        switcherBtn.tap()

        let searchField = app.textFields["reciter_switcher_search"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 8))
        searchField.tap()
        searchField.typeText(query)
        waitSec(0.6)

        let streamPredicate = NSPredicate(format: "identifier BEGINSWITH 'reciter_switcher_stream_'")
        var streamBtn = app.buttons.matching(streamPredicate).firstMatch
        if !streamBtn.waitForExistence(timeout: 5) {
            // Fallback to 'Zaki' if query had no stream chip
            let clearBtn = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Clear'")).firstMatch
            if clearBtn.exists { clearBtn.tap() }
            searchField.tap()
            searchField.typeText("Zaki")
            streamBtn = app.buttons.matching(streamPredicate).firstMatch
            XCTAssertTrue(streamBtn.waitForExistence(timeout: 8))
        }
        streamBtn.tap()
        waitSec(1.2)
    }

    private func ensurePausedIfPlaying(in app: XCUIApplication) {
        let playPause = app.buttons["player_play_pause_button"]
        guard playPause.waitForExistence(timeout: 6) else { return }
        let deadline = Date().addingTimeInterval(3.5)
        while Date() < deadline && !playPause.isEnabled {
            waitSec(0.25)
        }
        if playPause.isEnabled && playPause.label.localizedCaseInsensitiveContains("Pause") {
            playPause.tap()
            waitSec(0.5)
        }
    }

    func test04_captureM4AudioPlayerAndSheets() throws {
        setAppearance("light")
        var app = launchTab("player", theme: "default")
        startPlaybackViaReciterSwitcher(in: app, query: "Mustafa Ismail")
        ensurePausedIfPlaying(in: app)

        // Collapse Full Player back to Home tab so MiniPlayer renders over 5-tab bar
        let closeBtn = app.buttons["player_close_button"]
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 8))
        print("=== M4 CLOSE1 FRAME=\(closeBtn.frame) hittable=\(closeBtn.isHittable) ===")
        closeBtn.tap()
        let miniExpand = app.buttons["mini_player_expand_button"]
        XCTAssertTrue(miniExpand.waitForExistence(timeout: 10), "MiniPlayer must appear over bottom tab bar")
        waitSec(0.8)
        print("=== M4 MINI FRAME=\(miniExpand.frame) hittable=\(miniExpand.isHittable) ===")

        // Calm paused state matching RN Reference m4_01 & m4_02
        snap("m4_01_mini_player_on_tabs.png")

        // int_05_mini_to_full_player_transition (tap MiniPlayer -> expand -> dismiss)
        startVideo("int_05_mini_to_full_player_transition.mp4")
        waitSec(0.4)
        miniExpand.tap()
        waitSec(1.1)
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 6))
        print("=== M4 CLOSE2 FRAME=\(closeBtn.frame) hittable=\(closeBtn.isHittable) ===")
        closeBtn.tap()
        waitSec(1.0)
        stopVideo()

        // Re-expand Full Player Light ONLY if closeBtn actually dismissed it (do NOT tap verse list into immersive mode!)
        let dismissedAfterInt05 = !closeBtn.exists || !closeBtn.isHittable
        print("=== M4 DISMISSED_AFTER_INT05=\(dismissedAfterInt05) miniExists=\(miniExpand.exists) ===")
        if dismissedAfterInt05 {
            if miniExpand.waitForExistence(timeout: 4) {
                miniExpand.tap()
            }
            XCTAssertTrue(closeBtn.waitForExistence(timeout: 8))
            waitSec(0.8)
        }
        ensurePausedIfPlaying(in: app)
        waitSec(0.5)
        snap("m4_02_full_player_light.png")

        // m4_06_listening_menus_or_repeat_sheet (capture BEFORE Ambient sheet so FullPlayer UIKit views are intact!)
        let speedMenu = app.buttons["player_speed_menu"]
        XCTAssertTrue(speedMenu.waitForExistence(timeout: 8))
        speedMenu.tap()
        XCTAssertTrue(
            app.buttons["1.25x"].waitForExistence(timeout: 5)
                || app.descendants(matching: .any)["1.25x"].waitForExistence(timeout: 3)
                || app.descendants(matching: .any)["speed_menu_option_1.25"].waitForExistence(timeout: 3)
        )
        waitSec(0.6)
        snap("m4_06_listening_menus_or_repeat_sheet.png")
        // Dismiss menu cleanly
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.25)).tap()
        waitSec(0.5)

        // m4_04_full_player_follow_along (active playing state with whole-verse highlight)
        let verse1 = app.buttons["player_verse_seek_1_1"]
        if verse1.waitForExistence(timeout: 6) && verse1.isHittable {
            verse1.tap()
            waitSec(0.8)
        }
        let playPause = app.buttons["player_play_pause_button"]
        print("=== M4 PLAYPAUSE label=\(playPause.label) enabled=\(playPause.isEnabled) hittable=\(playPause.isHittable) frame=\(playPause.frame) ===")
        if playPause.exists && playPause.isEnabled && playPause.label.localizedCaseInsensitiveContains("Play") {
            playPause.tap()
            waitSec(1.8)
        } else {
            waitSec(1.0)
        }
        snap("m4_04_full_player_follow_along.png")
        ensurePausedIfPlaying(in: app)

        // m4_05_ambient_mixer_sheet (with Rain selected so Ambient slider is visible!)
        let ambientBtn = app.buttons["player_ambient_button"]
        XCTAssertTrue(ambientBtn.waitForExistence(timeout: 8))
        ambientBtn.tap()
        let rainTile = app.buttons["ambient_tile_rain"]
        XCTAssertTrue(rainTile.waitForExistence(timeout: 8))
        print("=== M4 RAIN FRAME=\(rainTile.frame) selected=\(rainTile.isSelected) hittable=\(rainTile.isHittable) ===")
        rainTile.tap()
        waitSec(0.9)
        let masterSlider = app.sliders["ambient_master_volume_slider"]
        _ = masterSlider.waitForExistence(timeout: 4)
        print("=== M4 AFTER_TAP RAIN selected=\(rainTile.isSelected) sliderExists=\(masterSlider.exists) ===")
        if !masterSlider.exists {
            // Try direct coordinate tap on rain tile center in case button style absorbed tap
            rainTile.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            _ = masterSlider.waitForExistence(timeout: 4)
            print("=== M4 AFTER_COORD_TAP RAIN selected=\(rainTile.isSelected) sliderExists=\(masterSlider.exists) ===")
        }
        XCTAssertTrue(masterSlider.exists, "Tapping Rain in AmbientMixerSheet must reveal single Volume slider")
        waitSec(0.5)
        snap("m4_05_ambient_mixer_sheet.png")

        // Reset Ambient back to None & dismiss
        if app.buttons["ambient_tile_none"].waitForExistence(timeout: 4) && app.buttons["ambient_tile_none"].isHittable {
            app.buttons["ambient_tile_none"].tap()
        }
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.08)).tap()
        waitSec(0.6)

        // m4_03_full_player_dark (close & re-open after ReciterSwitcher matching Light m4_02 flow!)
        app.terminate()
        setAppearance("dark")
        app = launchTab("player", theme: "dark-default")
        startPlaybackViaReciterSwitcher(in: app, query: "Mustafa Ismail")
        ensurePausedIfPlaying(in: app)
        let closeDark = app.buttons["player_close_button"]
        if closeDark.waitForExistence(timeout: 6) {
            closeDark.tap()
            waitSec(0.8)
            let miniDark = app.buttons["mini_player_expand_button"]
            if miniDark.waitForExistence(timeout: 6) {
                miniDark.tap()
                _ = closeDark.waitForExistence(timeout: 6)
                waitSec(0.8)
            }
        }
        ensurePausedIfPlaying(in: app)
        waitSec(0.6)
        snap("m4_03_full_player_dark.png")

        // Restore Light appearance
        setAppearance("light")
    }

    // MARK: - 5. iPad Pro Captures (m2_16_ipad_mushaf_spread_light + m4_07_ipad_docked_player)

    func test05_captureIPadViews() throws {
        XCTAssertTrue(isPad, "test05_captureIPadViews must run on Bayaan iPad Pro")
        setAppearance("light")

        // 1. m2_16_ipad_mushaf_spread_light (auto-enabled RTL 2-page facing spread in iPad landscape)
        XCUIDevice.shared.orientation = .landscapeLeft
        waitSec(0.8)
        var app = launchMushaf(page: 1, theme: "default")
        if !app.otherElements["mushaf_dual_spread"].waitForExistence(timeout: 4) {
            openSettings(in: app)
            let spreadBtn = app.buttons["settings_view_spread"]
            if spreadBtn.waitForExistence(timeout: 2) && spreadBtn.isHittable {
                spreadBtn.tap()
            } else {
                print("=== IPAD DUAL SPREAD BUTTON ABSENT IN MUSHAF SETTINGS (capturing actual landscape Mushaf) ===")
            }
            dismissSettings(in: app)
        }
        let spreadActive = app.otherElements["mushaf_dual_spread"].waitForExistence(timeout: 6)
        print("=== IPAD DUAL SPREAD ACTIVE=\(spreadActive) ===")
        waitForCanvasReady(in: app)
        snap("m2_16_ipad_mushaf_spread_light.png")

        if spreadActive {
            // Restore classic mode cleanly
            openSettings(in: app)
            if app.buttons["settings_view_classic"].exists {
                app.buttons["settings_view_classic"].tap()
            }
            dismissSettings(in: app)
        }

        // 2. m4_07_ipad_docked_player (TabletDockedPlayer in leading sidebar rail + bonus TabletPlayerLayout)
        app.terminate()
        app = launchTab("player", theme: "default")
        startPlaybackViaReciterSwitcher(in: app, query: "Mustafa Ismail")
        // Bonus capture of expanded TabletPlayerLayout
        waitSec(1.0)
        snap("m4_07b_ipad_tablet_player_layout.png")

        // Collapse to root shell -> TabletDockedPlayer in leading sidebar rail!
        let closeBtn = app.buttons["player_close_button"]
        XCTAssertTrue(closeBtn.waitForExistence(timeout: 8))
        closeBtn.tap()
        waitSec(1.2)
        snap("m4_07_ipad_docked_player.png")

        XCUIDevice.shared.orientation = .portrait
    }
}
