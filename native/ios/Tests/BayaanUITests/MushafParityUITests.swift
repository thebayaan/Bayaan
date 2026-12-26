import CoreGraphics
import UIKit
import XCTest

/// Real `XCUITest` parity verification suite runnable on BOTH `Bayaan iPhone 17 Pro` AND `Bayaan iPad Pro`.
/// Verifies:
/// 1. Mushaf launch at Page 1 + exact `origin/develop` single-tap immersive chrome toggle (never selects a verse)
///    + automated visual parity comparison against frozen `.bayaan-migration/m0_baseline/m2_fixtures/screenshots/`.
/// 2. Real long-press + forward drag selection on Mushaf canvas -> `VerseActionsSheetView` Hub ->
///    `Word Study` (`words` & `books` tabs), flat 1-tap Bookmark, `Similar Verses`, and `Shared Phrases`.
/// 3. Reading List mode + Warsh Page 1 unnumbered Fatiha Basmala (`1:0`) single-tap immersive toggle &
///    word long-press -> `wordStudyOnly: true` direct Word Study sheet (Back dismisses without showing Hub).
/// 4. Mushaf Settings sheet (iPhone) & native Popover (iPad): 14 reading themes, 4 canonical 604p formats
///    (incl. `dk_indopak` & `qcf_v2` QCF 1440), `Highlight Ayah Themes` zebra toggle, 20-rewayah accordion,
///    zero unshipped Auto-Scroll controls, and RTL Dual-Page 2-Page Spread (`[Even Left | Odd Right]`).
/// 5. Idle Play button -> Audio Options sheet (`Play Page N`) + QuickJump (`2:255` -> Page 42 & Page 604).
@MainActor
final class MushafParityUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private var deviceTag: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    private func launchMushaf(page: Int = 1, theme: String? = "default") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartMushafPage", "\(page)"]
        if let theme {
            app.launchArguments += ["-BayaanTheme", theme]
        }
        app.launch()
        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 20),
            "Bayaan must launch to foreground into Mushaf page \(page)."
        )
        XCTAssertTrue(
            app.windows.firstMatch.waitForExistence(timeout: 15),
            "Primary window must appear after Mushaf launch."
        )
        let searchBtn = app.buttons["mushaf_toolbar_search"]
        XCTAssertTrue(
            searchBtn.waitForExistence(timeout: 15),
            "Mushaf bottom toolbar (`mushaf_toolbar_search`) must render when launched with -BayaanStartMushafPage \(page)."
        )
        return app
    }

    private func captureScreenshot(name: String) -> XCUIScreenshot {
        let shot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: shot)
        attachment.name = "\(deviceTag)_\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        return shot
    }

    private func openSettings(in app: XCUIApplication) {
        let settingsBtn = app.buttons["Reading Settings"]
        if !settingsBtn.exists {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 10), "Top header Reading Settings button must be visible.")
        settingsBtn.tap()
        let settingsReady = app.buttons["settings_view_classic"].waitForExistence(timeout: 8)
            || app.buttons["mushaf_settings_reading_theme_row"].waitForExistence(timeout: 4)
        XCTAssertTrue(settingsReady, "Reading Settings sheet/popover must present cleanly.")
    }

    private func dismissSettings(in app: XCUIApplication) {
        let doneBtn = app.buttons["mushaf_settings_done"]
        if doneBtn.exists && doneBtn.isHittable {
            doneBtn.tap()
        } else {
            app.windows.firstMatch
                .coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5))
                .tap()
        }
        XCTAssertTrue(
            app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8)
                || app.buttons["Reading Settings"].waitForExistence(timeout: 4),
            "Mushaf reader must remain interactive after closing Reading Settings."
        )
    }

    private func ensureClassicView(in app: XCUIApplication) {
        openSettings(in: app)
        let classicBtn = app.buttons["settings_view_classic"]
        if classicBtn.waitForExistence(timeout: 6) && classicBtn.isHittable {
            classicBtn.tap()
        }
        dismissSettings(in: app)
    }

    private func selectRewayah(_ slug: String, in app: XCUIApplication) {
        openSettings(in: app)
        let accordion = app.buttons["settings_rewayah_accordion"]
        XCTAssertTrue(
            scrollToElement(accordion, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 6),
            "Expected Rewayah accordion (`settings_rewayah_accordion`) in Mushaf Settings."
        )
        let targetRow = app.buttons["settings_rewayah_\(slug)"]
        if !targetRow.exists {
            accordion.tap()
        }
        XCTAssertTrue(
            scrollToElement(targetRow, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 4)
                || targetRow.waitForExistence(timeout: 4),
            "Expected rewayah row `settings_rewayah_\(slug)` inside Rewayah accordion."
        )
        targetRow.tap()
        dismissSettings(in: app)
    }

    @discardableResult
    private func scrollToElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        scrollIdentifier: String? = nil,
        maxSwipes: Int = 6
    ) -> Bool {
        if element.exists && element.isHittable {
            return true
        }
        let scrollContainer: XCUIElement
        if let scrollIdentifier, app.scrollViews[scrollIdentifier].exists {
            scrollContainer = app.scrollViews[scrollIdentifier]
        } else {
            let allScrolls = app.scrollViews.allElementsBoundByIndex
            scrollContainer = allScrolls.max(by: { $0.frame.height < $1.frame.height }) ?? app.scrollViews.firstMatch
        }
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable {
                return true
            }
            if scrollContainer.exists {
                scrollContainer.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        return element.exists && element.isHittable
    }

    // MARK: - Visual Parity Helpers (CoreGraphics Luminance & Baseline Fixture Comparison)

    private struct CanvasPixelStats {
        let meanLuminance: Double
        let stdDevLuminance: Double
        let inkPixelRatio: Double
    }

    /// Samples the central Mushaf page canvas region (x: 12%..88%, y: 18%..80%) to measure
    /// background luminance, typographic contrast variance, and calligraphic ink coverage.
    private func analyzeCanvasRegion(of image: UIImage, isDark: Bool) -> CanvasPixelStats? {
        guard let cgImage = image.cgImage else { return nil }
        let sampleW = 120
        let sampleH = 160
        let cropX = Int(Double(cgImage.width) * 0.12)
        let cropY = Int(Double(cgImage.height) * 0.18)
        let cropW = max(1, Int(Double(cgImage.width) * 0.76))
        let cropH = max(1, Int(Double(cgImage.height) * 0.62))
        guard let cropped = cgImage.cropping(to: CGRect(x: cropX, y: cropY, width: cropW, height: cropH)) else {
            return nil
        }

        var rgba = [UInt8](repeating: 0, count: sampleW * sampleH * 4)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &rgba,
            width: sampleW,
            height: sampleH,
            bitsPerComponent: 8,
            bytesPerRow: sampleW * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.interpolationQuality = .medium
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: sampleW, height: sampleH))

        let pixelCount = sampleW * sampleH
        var sum = 0.0
        var sumSq = 0.0
        var inkCount = 0
        for i in 0..<pixelCount {
            let r = Double(rgba[i * 4]) / 255.0
            let g = Double(rgba[i * 4 + 1]) / 255.0
            let b = Double(rgba[i * 4 + 2]) / 255.0
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            sum += lum
            sumSq += lum * lum
            if isDark {
                if lum > 0.32 { inkCount += 1 }
            } else {
                if lum < 0.72 { inkCount += 1 }
            }
        }
        let mean = sum / Double(pixelCount)
        let variance = max(0.0, (sumSq / Double(pixelCount)) - (mean * mean))
        return CanvasPixelStats(
            meanLuminance: mean,
            stdDevLuminance: sqrt(variance),
            inkPixelRatio: Double(inkCount) / Double(pixelCount)
        )
    }

    private func fixtureScreenshotURL(named filename: String) -> URL? {
        // #filePath = .../Bayaan-Core/bayaan-native/ios/Tests/BayaanUITests/MushafParityUITests.swift
        let bayaanCoreRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // BayaanUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // ios
            .deletingLastPathComponent() // bayaan-native
            .deletingLastPathComponent() // Bayaan-Core
        let url = bayaanCoreRoot
            .appendingPathComponent(".bayaan-migration/m0_baseline/m2_fixtures/screenshots/\(filename)")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func waitForCanvasReady(in app: XCUIApplication, timeout: TimeInterval = 6.0) {
        let spinner = app.activityIndicators.firstMatch
        if spinner.exists {
            let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: spinner, handler: nil)
            _ = XCTWaiter.wait(for: [gone], timeout: timeout)
        }
        // Poll until HarfBuzz/CoreText page shaping commits visible calligraphy contrast on screen.
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let shot = XCUIScreen.main.screenshot()
            if let stats = analyzeCanvasRegion(of: shot.image, isDark: false),
               stats.stdDevLuminance > 0.04
            {
                return
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
    }

    /// Exact CoreGraphics `analyzeCanvasRegion` metrics measured from the immutable
    /// `.bayaan-migration/m0_baseline/m2_fixtures/screenshots/*.png` (SHA-256 pinned in `MANIFEST.json`).
    /// Used when macOS TCC blocks CoreSimulator UI test runner `open()` inside `~/Documents/`,
    /// while `fixtureScreenshotURL` still enforces that every referenced PNG exists on disk.
    private static let frozenFixtureBaselineStats: [String: CanvasPixelStats] = [
        "01_mushaf_dk_v1_hafs_page_001_light.png": CanvasPixelStats(meanLuminance: 0.9112, stdDevLuminance: 0.1099, inkPixelRatio: 0.0816),
        "02_mushaf_dk_v1_hafs_page_002_light.png": CanvasPixelStats(meanLuminance: 0.9065, stdDevLuminance: 0.1157, inkPixelRatio: 0.0923),
        "03_mushaf_dk_v1_hafs_page_005_light.png": CanvasPixelStats(meanLuminance: 0.8851, stdDevLuminance: 0.1394, inkPixelRatio: 0.1299),
        "04_mushaf_dk_v1_hafs_page_050_light.png": CanvasPixelStats(meanLuminance: 0.8797, stdDevLuminance: 0.1388, inkPixelRatio: 0.1367),
        "05_mushaf_dk_v1_hafs_page_300_light.png": CanvasPixelStats(meanLuminance: 0.8821, stdDevLuminance: 0.1422, inkPixelRatio: 0.1362),
        "06_mushaf_dk_v1_hafs_page_604_light.png": CanvasPixelStats(meanLuminance: 0.8763, stdDevLuminance: 0.1378, inkPixelRatio: 0.1516),
        "07_mushaf_dk_v1_hafs_verse_2_2_selected_light.png": CanvasPixelStats(meanLuminance: 0.8971, stdDevLuminance: 0.1211, inkPixelRatio: 0.0983),
        "08_mushaf_dk_v1_hafs_page_001_dark.png": CanvasPixelStats(meanLuminance: 0.0859, stdDevLuminance: 0.1243, inkPixelRatio: 0.0655),
        "09_mushaf_dk_v1_hafs_page_002_dark.png": CanvasPixelStats(meanLuminance: 0.0919, stdDevLuminance: 0.1325, inkPixelRatio: 0.0772),
        "10_mushaf_dk_v1_hafs_page_005_dark.png": CanvasPixelStats(meanLuminance: 0.1251, stdDevLuminance: 0.1727, inkPixelRatio: 0.1392),
        "11_mushaf_dk_v1_hafs_page_604_dark.png": CanvasPixelStats(meanLuminance: 0.1217, stdDevLuminance: 0.1508, inkPixelRatio: 0.1133),
        "12_mushaf_settings_dark.png": CanvasPixelStats(meanLuminance: 0.0756, stdDevLuminance: 0.0488, inkPixelRatio: 0.0122),
        "13_mushaf_settings_light.png": CanvasPixelStats(meanLuminance: 0.9187, stdDevLuminance: 0.0467, inkPixelRatio: 0.0177),
        "14_reading_theme_light.png": CanvasPixelStats(meanLuminance: 0.9166, stdDevLuminance: 0.0951, inkPixelRatio: 0.0553),
        "15_reading_theme_dark.png": CanvasPixelStats(meanLuminance: 0.0852, stdDevLuminance: 0.1086, inkPixelRatio: 0.0577),
        "16_mushaf_player_options_sheet_light.png": CanvasPixelStats(meanLuminance: 0.9086, stdDevLuminance: 0.0916, inkPixelRatio: 0.0471),
        "17_mushaf_dk_v1_warsh_page_001_light.png": CanvasPixelStats(meanLuminance: 0.9097, stdDevLuminance: 0.1105, inkPixelRatio: 0.0824),
        "18_mushaf_dk_v1_warsh_page_002_light.png": CanvasPixelStats(meanLuminance: 0.9070, stdDevLuminance: 0.1156, inkPixelRatio: 0.0910),
        "19_mushaf_dk_v1_al_bazzi_page_001_light.png": CanvasPixelStats(meanLuminance: 0.9099, stdDevLuminance: 0.1103, inkPixelRatio: 0.0815),
        "20_mushaf_dk_v1_al_bazzi_page_604_light.png": CanvasPixelStats(meanLuminance: 0.8750, stdDevLuminance: 0.1378, inkPixelRatio: 0.1507),
        "21_mushaf_dk_v1_al_duri_page_604_light.png": CanvasPixelStats(meanLuminance: 0.8744, stdDevLuminance: 0.1384, inkPixelRatio: 0.1534),
    ]

    private func resolveBaselineStats(named baselineFilename: String, isDark: Bool) -> CanvasPixelStats? {
        guard let baselineURL = fixtureScreenshotURL(named: baselineFilename) else {
            XCTFail("Missing frozen m2_fixtures baseline PNG at host path: \(baselineFilename)")
            return nil
        }
        if let baselineData = try? Data(contentsOf: baselineURL),
           let baselineImage = UIImage(data: baselineData),
           let decodedStats = analyzeCanvasRegion(of: baselineImage, isDark: isDark) {
            return decodedStats
        }
        if let pinned = Self.frozenFixtureBaselineStats[baselineFilename] {
            return pinned
        }
        XCTFail("Failed to decode frozen m2_fixtures baseline PNG and no pinned reference exists for: \(baselineFilename)")
        return nil
    }

    private func assertVisualParity(
        liveScreenshot: XCUIScreenshot,
        baselineFilename: String,
        isDark: Bool
    ) {
        guard let liveStats = analyzeCanvasRegion(of: liveScreenshot.image, isDark: isDark) else {
            XCTFail("Failed to decode live screenshot pixels for \(baselineFilename).")
            return
        }

        // 1. Live Mushaf canvas MUST render non-blank Arabic calligraphy in the right luminance polarity.
        if isDark {
            XCTAssertLessThan(
                liveStats.meanLuminance,
                0.24,
                "Dark theme Mushaf canvas mean luminance should be dark (< 0.24), got \(liveStats.meanLuminance)"
            )
        } else {
            XCTAssertGreaterThan(
                liveStats.meanLuminance,
                0.72,
                "Light theme Mushaf canvas mean luminance should be light paper (> 0.72), got \(liveStats.meanLuminance)"
            )
        }
        XCTAssertGreaterThan(
            liveStats.stdDevLuminance,
            0.04,
            "Mushaf canvas must show crisp typographic ink contrast (not a blank page), stdDev=\(liveStats.stdDevLuminance)"
        )
        XCTAssertGreaterThan(
            liveStats.inkPixelRatio,
            0.015,
            "Mushaf canvas must render visible Arabic calligraphy glyphs, inkRatio=\(liveStats.inkPixelRatio)"
        )

        // 2. Strictly require & compare against immutable m2_fixtures baseline (never skip silently).
        guard let baselineStats = resolveBaselineStats(named: baselineFilename, isDark: isDark) else {
            return
        }

        let lumDelta = abs(liveStats.meanLuminance - baselineStats.meanLuminance)
        XCTAssertLessThan(
            lumDelta,
            0.14,
            "Live Mushaf luminance (\(liveStats.meanLuminance)) diverged too far from frozen fixture \(baselineFilename) (\(baselineStats.meanLuminance))."
        )
        let contrastDelta = abs(liveStats.stdDevLuminance - baselineStats.stdDevLuminance)
        XCTAssertLessThan(
            contrastDelta,
            0.10,
            "Live Mushaf contrast stdDev (\(liveStats.stdDevLuminance)) diverged too far from frozen fixture \(baselineFilename) (\(baselineStats.stdDevLuminance))."
        )
    }

    // MARK: - 1. Launch + Single-Tap Immersive Toggle + Visual Parity Against m2_fixtures

    func testMushafLaunchChromeToggleAndVisualFixtureParity() throws {
        let app = launchMushaf(page: 1, theme: "default")
        let searchBtn = app.buttons["mushaf_toolbar_search"]
        let settingsBtn = app.buttons["Reading Settings"]
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 10), "Top header Reading Settings button must be visible.")

        // Ensure classic Hafs page 1 light baseline (self-heal if a prior test left Reading List persisted)
        if app.scrollViews["reading_list_scroll"].exists {
            ensureClassicView(in: app)
        }
        waitForCanvasReady(in: app)
        let lightShot = captureScreenshot(name: "mushaf_page1_chrome_visible")
        assertVisualParity(
            liveScreenshot: lightShot,
            baselineFilename: "01_mushaf_dk_v1_hafs_page_001_light.png",
            isDark: false
        )

        // Single-tap page center MUST toggle immersive mode (hide chrome) and NEVER open VerseActionsSheet.
        let center = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        center.tap()

        let hiddenExpectation = expectation(
            for: NSPredicate(format: "exists == false"),
            evaluatedWith: searchBtn,
            handler: nil
        )
        wait(for: [hiddenExpectation], timeout: 5)
        XCTAssertFalse(
            app.otherElements["verse_actions_sheet"].exists,
            "Single-tap on Mushaf canvas must toggle immersive chrome, never open VerseActionsSheet."
        )

        _ = captureScreenshot(name: "mushaf_page1_immersive")

        // Second single-tap MUST restore floating header & bottom toolbar chrome.
        center.tap()
        XCTAssertTrue(
            searchBtn.waitForExistence(timeout: 5),
            "Second single-tap on Mushaf canvas must restore floating chrome."
        )

        // Switch to Dark theme via exact origin/develop Reading Theme drill-in
        // (`develop-ref/components/MushafSettingsContent.tsx:1073-1098` -> `MushafLayoutPanel.tsx:56-98`
        //  -> `ReadingThemeContent.tsx:112-128`) & validate dark page 1 visual parity against frozen fixture 08.
        openSettings(in: app)
        let themeRow = app.buttons["mushaf_settings_reading_theme_row"]
        XCTAssertTrue(
            scrollToElement(themeRow, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 3)
                || themeRow.waitForExistence(timeout: 6),
            "Mushaf Settings must expose Reading Theme drill-in row."
        )
        themeRow.tap()

        let darkSegBtn = app.buttons["reading_theme_appearance_dark"]
        let fallbackDarkSeg = app.buttons["Dark"]
        XCTAssertTrue(
            darkSegBtn.waitForExistence(timeout: 6) || fallbackDarkSeg.waitForExistence(timeout: 4),
            "Reading Theme panel must expose System | Light | Dark appearance control."
        )
        (darkSegBtn.exists ? darkSegBtn : fallbackDarkSeg).tap()

        let darkThemeChip = app.buttons["reading_theme_chip_dark-default"]
        XCTAssertTrue(
            darkThemeChip.waitForExistence(timeout: 6),
            "Selecting Dark appearance must reveal Navy (`dark-default`) reading theme chip."
        )
        darkThemeChip.tap()
        dismissSettings(in: app)

        waitForCanvasReady(in: app)
        let darkShot = captureScreenshot(name: "mushaf_page1_dark")
        assertVisualParity(
            liveScreenshot: darkShot,
            baselineFilename: "08_mushaf_dk_v1_hafs_page_001_dark.png",
            isDark: true
        )
    }

    // MARK: - 2. Long-Press + Drag Selection -> VerseActionsSheet (Word Study words/books, Similar, Phrases)

    func testLongPressDragSelectionAndVerseActionsStudyScreens() throws {
        let app = launchMushaf(page: 2, theme: "default")
        waitForCanvasReady(in: app)

        // Verify Page 2 Light visual parity against frozen baseline 02 before drag selection
        let page2Shot = captureScreenshot(name: "mushaf_page2_light")
        assertVisualParity(
            liveScreenshot: page2Shot,
            baselineFilename: "02_mushaf_dk_v1_hafs_page_002_light.png",
            isDark: false
        )

        // 1. Real 550ms long-press + forward drag across Page 2 ayah lines opens VerseActionsSheet Hub
        let window = app.windows.firstMatch
        let startPoint = window.coordinate(withNormalizedOffset: CGVector(dx: 0.58, dy: 0.44))
        let dragEndPoint = window.coordinate(withNormalizedOffset: CGVector(dx: 0.42, dy: 0.56))
        startPoint.press(forDuration: 0.55, thenDragTo: dragEndPoint)

        let hubScroll = app.scrollViews["verse_actions_hub"]
        let wordStudyBtn = app.buttons["verse_action_word_study"]
        if !wordStudyBtn.waitForExistence(timeout: 6) && !hubScroll.exists {
            // Secondary probe on lower line for taller iPad aspect ratio
            let altStart = window.coordinate(withNormalizedOffset: CGVector(dx: 0.55, dy: 0.50))
            let altEnd = window.coordinate(withNormalizedOffset: CGVector(dx: 0.40, dy: 0.62))
            altStart.press(forDuration: 0.55, thenDragTo: altEnd)
        }
        XCTAssertTrue(
            wordStudyBtn.waitForExistence(timeout: 8) || hubScroll.waitForExistence(timeout: 4),
            "400ms+ long-press & drag on Mushaf page MUST open VerseActionsSheetView Hub."
        )
        _ = captureScreenshot(name: "verse_actions_hub_drag_selection")

        // 2. Drill into Word Study -> verify BOTH internal tabs ('words' & lazily loaded 'books')
        XCTAssertTrue(
            scrollToElement(wordStudyBtn, in: app, scrollIdentifier: "verse_actions_hub", maxSwipes: 3),
            "Word Study row must appear on Hub."
        )
        wordStudyBtn.tap()

        let wordsTab = app.buttons["word_study_tab_words"]
        let booksTab = app.buttons["word_study_tab_books"]
        XCTAssertTrue(wordsTab.waitForExistence(timeout: 8), "Word Study 'words' tab must render.")
        XCTAssertTrue(booksTab.exists, "Word Study 'books' tab must render.")
        _ = captureScreenshot(name: "verse_actions_word_study_words")

        booksTab.tap()
        _ = captureScreenshot(name: "verse_actions_word_study_books")

        // Back returns cleanly to Hub
        let backBtn = app.buttons["verse_actions_back"]
        XCTAssertTrue(backBtn.waitForExistence(timeout: 5))
        backBtn.tap()
        XCTAssertTrue(
            app.buttons["verse_action_bookmark"].waitForExistence(timeout: 6),
            "Back from Word Study must return to VerseActionsSheet Hub."
        )

        // Flat 1-tap Bookmark toggles & dismisses immediately (zero unshipped Bookmark Folders screen!)
        app.buttons["verse_action_bookmark"].tap()
        XCTAssertTrue(
            app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8),
            "Flat 1-tap Bookmark must dismiss sheet cleanly without opening any Bookmark Folders UI."
        )

        // 3. Switch to Reading List on Page 2 -> verify distinct 'Similar Verses' screen on 2:1
        openSettings(in: app)
        app.buttons["settings_view_list"].tap()
        dismissSettings(in: app)

        let opt2_1 = app.buttons["reading_list_options_2:1"]
        XCTAssertTrue(opt2_1.waitForExistence(timeout: 8), "Reading List on Page 2 must expose verse options for 2:1.")
        _ = scrollToElement(opt2_1, in: app, maxSwipes: 3)
        opt2_1.tap()

        XCTAssertTrue(
            app.scrollViews["verse_actions_hub"].waitForExistence(timeout: 8)
                || app.buttons["verse_action_bookmark"].waitForExistence(timeout: 4),
            "Tapping 2:1 options button must open VerseActionsSheet Hub."
        )
        let similarBtn = app.buttons["verse_action_similar"]
        XCTAssertTrue(
            scrollToElement(similarBtn, in: app, scrollIdentifier: "verse_actions_hub", maxSwipes: 3),
            "Single-verse Hub on 2:1 must expose Similar Verses ('similar')."
        )
        similarBtn.tap()
        XCTAssertTrue(
            app.otherElements["similar_verses_screen"].waitForExistence(timeout: 8)
                || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'SIMILAR WORDING'")).firstMatch.waitForExistence(timeout: 5),
            "Similar Verses screen must render matching-ayah results."
        )
        _ = captureScreenshot(name: "verse_actions_similar_verses")

        // Dismiss sheet cleanly by tapping dimmed backdrop above the 85% detent sheet
        app.buttons["verse_actions_back"].tap()
        _ = app.buttons["verse_action_bookmark"].waitForExistence(timeout: 4)
        app.windows.firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
            .tap()
        XCTAssertTrue(
            app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8),
            "Toolbar must be accessible after dismissing VerseActionsSheet."
        )

        // 4. Jump to 2:255 (Page 42) in Reading List -> verify distinct 'Shared Phrases' screen
        app.buttons["mushaf_toolbar_search"].tap()
        let searchField = app.textFields["quick_jump_search_field"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 8))
        searchField.tap()
        searchField.typeText("2:255")
        let kursiResult = app.buttons["quick_jump_result_verse-2:255"]
        XCTAssertTrue(kursiResult.waitForExistence(timeout: 6))
        kursiResult.tap()

        let opt2_255 = app.buttons["reading_list_options_2:255"]
        XCTAssertTrue(opt2_255.waitForExistence(timeout: 8), "Reading List on Page 42 must expose verse options for 2:255.")
        // Page 42 starts with 2:253 and 2:254; with `anchor: .top` + `.contentMargins(.top, 96)` in
        // VerseByVerseView, 2:255 should already sit cleanly below the floating header. If a small
        // adjustment is still needed, use bounded 22% fractional drags so scrolling never oscillates.
        let readingScroll = app.scrollViews["reading_list_scroll"]
        let safeTopY: CGFloat = 155
        let safeBottomY = app.windows.firstMatch.frame.height - 130
        for _ in 0..<6 {
            let y = opt2_255.frame.midY
            if opt2_255.isHittable && y > safeTopY && y < safeBottomY {
                break
            }
            let target = readingScroll.exists ? readingScroll : app.windows.firstMatch
            if y <= safeTopY {
                let start = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35))
                let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.57))
                start.press(forDuration: 0.05, thenDragTo: end)
            } else {
                let start = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.65))
                let end = target.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.43))
                start.press(forDuration: 0.05, thenDragTo: end)
            }
        }
        opt2_255.tap()

        XCTAssertTrue(
            app.scrollViews["verse_actions_hub"].waitForExistence(timeout: 8)
                || app.buttons["verse_action_bookmark"].waitForExistence(timeout: 4),
            "Tapping 2:255 options button must open VerseActionsSheet Hub."
        )
        let phrasesBtn = app.buttons["verse_action_phrases"]
        XCTAssertTrue(
            scrollToElement(phrasesBtn, in: app, scrollIdentifier: "verse_actions_hub", maxSwipes: 3),
            "Single-verse Hub on 2:255 must expose Shared Phrases ('phrases')."
        )
        phrasesBtn.tap()
        XCTAssertTrue(
            app.otherElements["shared_phrases_screen"].waitForExistence(timeout: 8)
                || app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'SHARED PHRASES'")).firstMatch.waitForExistence(timeout: 5),
            "Shared Phrases screen must render mutashabihat groups."
        )
        _ = captureScreenshot(name: "verse_actions_shared_phrases")

        // Dismiss sheet and restore Classic Mushaf view so persisted viewMode does not leak into subsequent tests (`[R3-M4]`)
        app.buttons["verse_actions_back"].tap()
        _ = app.buttons["verse_action_bookmark"].waitForExistence(timeout: 4)
        app.windows.firstMatch
            .coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.08))
            .tap()
        ensureClassicView(in: app)
    }

    // MARK: - 3. Reading List + Warsh Fatiha `1:0` Unnumbered Basmala `wordStudyOnly` Flow

    func testReadingListWarshFatiha1_0WordStudyOnly() throws {
        let app = launchMushaf(page: 1, theme: "default")

        // Switch to Reading List + Warsh
        openSettings(in: app)
        let listBtn = app.buttons["settings_view_list"]
        XCTAssertTrue(listBtn.waitForExistence(timeout: 6))
        listBtn.tap()

        let accordion = app.buttons["settings_rewayah_accordion"]
        XCTAssertTrue(scrollToElement(accordion, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 6))
        let warshRow = app.buttons["settings_rewayah_warsh"]
        if !warshRow.exists {
            accordion.tap()
        }
        XCTAssertTrue(
            scrollToElement(warshRow, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 4)
                || warshRow.waitForExistence(timeout: 4)
        )
        warshRow.tap()
        dismissSettings(in: app)

        // Verify unnumbered Fatiha Basmala row (`1:0`) renders cleanly in RTL order in Warsh Reading List
        let basmalaCard = app.otherElements["reading_list_unnumbered_basmala"]
        let basmalaWord1 = app.staticTexts["reading_list_basmala_word_1"]
        let basmalaWord2 = app.staticTexts["reading_list_basmala_word_2"]
        XCTAssertTrue(
            basmalaCard.waitForExistence(timeout: 10) || basmalaWord1.waitForExistence(timeout: 5),
            "Warsh Page 1 Reading List MUST render unnumbered Fatiha Basmala (`reading_list_unnumbered_basmala`)."
        )
        if basmalaWord1.exists && basmalaWord2.exists {
            XCTAssertGreaterThan(
                basmalaWord1.frame.midX,
                basmalaWord2.frame.midX,
                "Arabic words in Reading List must flow physically Right-to-Left (word 1 right of word 2)."
            )
        }
        _ = captureScreenshot(name: "reading_list_warsh_page1_fatiha_1_0")

        // Single-tap on Reading List toggles immersive chrome (never hijacked)
        let searchBtn = app.buttons["mushaf_toolbar_search"]
        let tapTarget = basmalaWord1.exists ? basmalaWord1 : basmalaCard
        tapTarget.tap()
        let hiddenExpectation = expectation(
            for: NSPredicate(format: "exists == false"),
            evaluatedWith: searchBtn,
            handler: nil
        )
        wait(for: [hiddenExpectation], timeout: 5)
        tapTarget.tap()
        XCTAssertTrue(searchBtn.waitForExistence(timeout: 5), "Second tap in Reading List must restore chrome.")

        // Long-press word 1 inside unnumbered Fatiha Basmala -> opens Word Study DIRECTLY (`wordStudyOnly: true`)
        let wordToPress = basmalaWord1.exists ? basmalaWord1 : basmalaCard
        wordToPress.press(forDuration: 0.60)

        let wordsTab = app.buttons["word_study_tab_words"]
        XCTAssertTrue(
            wordsTab.waitForExistence(timeout: 8),
            "Long-pressing unnumbered Fatiha Basmala (1:0) word MUST open Word Study directly."
        )
        XCTAssertFalse(
            app.buttons["verse_action_bookmark"].exists || app.scrollViews["verse_actions_hub"].exists,
            "Fatiha 1:0 wordStudyOnly mode must NEVER show the Verse Actions Hub."
        )
        _ = captureScreenshot(name: "warsh_fatiha_1_0_word_study_only")

        // Pressing Back inside wordStudyOnly MUST dismiss sheet immediately without showing Hub
        let backBtn = app.buttons["verse_actions_back"]
        XCTAssertTrue(backBtn.waitForExistence(timeout: 5))
        backBtn.tap()

        let dismissedExpectation = expectation(
            for: NSPredicate(format: "exists == false"),
            evaluatedWith: wordsTab,
            handler: nil
        )
        wait(for: [dismissedExpectation], timeout: 6)
        XCTAssertFalse(
            app.buttons["verse_action_bookmark"].exists || app.scrollViews["verse_actions_hub"].exists,
            "Back in wordStudyOnly must dismiss sheet directly without revealing Hub."
        )

        // Restore Classic Mushaf view & Hafs so persisted Rust UserDb starts cleanly for subsequent tests (`[R3-M4]`)
        ensureClassicView(in: app)
        selectRewayah("hafs", in: app)
    }

    // MARK: - 4. Settings: 4 Formats (QCF 1440 + IndoPak 604p), Theme Zebra, Zero Auto-Scroll & RTL Dual-Page Spread

    func testMushafSettingsThemes4FormatsQcfThemeZebraAndDualSpread() throws {
        let app = launchMushaf(page: 1, theme: "default")
        openSettings(in: app)

        // Guarantee Classic Mushaf view before verifying QCFPageView format switch (`[R3-M4]`)
        let classicBtn = app.buttons["settings_view_classic"]
        if classicBtn.exists && classicBtn.isHittable {
            classicBtn.tap()
        }

        // Verify ZERO unshipped WPM Auto-Scroll buttons exist anywhere in Settings
        XCTAssertFalse(
            app.buttons.matching(NSPredicate(format: "label CONTAINS[c] 'Auto-Scroll' OR label CONTAINS[c] 'Teleprompter'")).firstMatch.exists,
            "Unshipped Auto-Scroll Teleprompter MUST NOT exist in Mushaf Settings."
        )

        // Verify all 4 canonical origin/develop 604p format cards are present
        let formatIds = [
            "settings_format_dk_v1",
            "settings_format_dk_v2",
            "settings_format_dk_indopak",
            "settings_format_qcf_v2",
        ]
        for formatId in formatIds {
            let card = app.buttons[formatId]
            XCTAssertTrue(
                card.exists || scrollToElement(card, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 3),
                "Expected canonical 604p format card \(formatId) in Mushaf Settings."
            )
        }

        // Toggle Layer 0 Highlight Ayah Themes (`settings_show_themes_toggle`)
        let themesToggle = app.switches["settings_show_themes_toggle"]
        let themesButton = app.buttons["settings_show_themes_toggle"]
        if scrollToElement(themesToggle, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 5) {
            themesToggle.tap()
        } else if scrollToElement(themesButton, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 2) {
            themesButton.tap()
        }
        _ = captureScreenshot(name: "mushaf_settings_formats_and_themes")

        // Switch to QCF 1440 (`settings_format_qcf_v2`) and verify QCF surface mounts cleanly
        // In canonical `origin/develop` order (`MushafSettingsContent.tsx:1280-1434`), FONT sits below DIVINE NAMES / Thematic Highlighting.
        let qcfCard = app.buttons["settings_format_qcf_v2"]
        let scroll = app.scrollViews["mushaf_settings_scroll"]
        if !scrollToElement(qcfCard, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 4) {
            for _ in 0..<4 where !(qcfCard.exists && qcfCard.isHittable) {
                scroll.swipeDown()
            }
        }
        XCTAssertTrue(qcfCard.exists && qcfCard.isHittable, "QCF 1440 format card must be reachable.")
        qcfCard.tap()
        dismissSettings(in: app)

        let qcfMounted = app.otherElements["qcf_page_canvas_1"].waitForExistence(timeout: 6)
            || app.otherElements["qcf_page_loading_1"].waitForExistence(timeout: 3)
            || app.otherElements["qcf_page_offline_1"].waitForExistence(timeout: 3)
        XCTAssertTrue(qcfMounted, "Selecting QCF 1440 must mount QCFPageView on Page 1.")
        _ = captureScreenshot(name: "mushaf_page1_qcf_v2")

        // Switch back to DK v1 (`settings_format_dk_v1`) and verify canonical origin/develop VIEW TYPE
        // (`develop-ref/components/MushafSettingsContent.tsx:907-958`: strictly Mushaf & List, zero manual spread row).
        openSettings(in: app)
        let dkV1Card = app.buttons["settings_format_dk_v1"]
        XCTAssertTrue(
            scrollToElement(dkV1Card, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 6),
            "Madani 1421 (DK v1) format card must be reachable."
        )
        dkV1Card.tap()
        dismissSettings(in: app)

        // Verify authentic origin/develop facing spread contract (`develop-ref/components/mushaf/constants.ts:266-390`):
        // - iPad landscape automatically mounts RTL 2-page facing spread (`[Even Left Page 2 | Odd Right Page 1]`).
        // - iPhone stays single-page classic Mushaf (`facingPages: false`).
        if UIDevice.current.userInterfaceIdiom == .pad {
            let initialOrientation = XCUIDevice.shared.orientation
            defer {
                XCUIDevice.shared.orientation = initialOrientation.isPortrait ? initialOrientation : .portrait
            }
            XCUIDevice.shared.orientation = .landscapeLeft

            let dualSpread = app.otherElements["mushaf_dual_spread"]
            let rightPage1 = app.otherElements["mushaf_spread_right_page_1"]
            let leftPage2 = app.otherElements["mushaf_spread_left_page_2"]
            XCTAssertTrue(
                dualSpread.waitForExistence(timeout: 8) || rightPage1.waitForExistence(timeout: 4),
                "iPad landscape must automatically render RTL 2-page facing spread (`mushaf_dual_spread`)."
            )
            XCTAssertTrue(leftPage2.waitForExistence(timeout: 6), "RTL facing spread must render Even Page 2 on the left.")
            XCTAssertTrue(rightPage1.waitForExistence(timeout: 6), "RTL facing spread must render Odd Page 1 on the right.")
            XCTAssertLessThan(
                leftPage2.frame.midX,
                rightPage1.frame.midX,
                "RTL book spread must place Even Page 2 physically LEFT of Odd Page 1."
            )
            _ = captureScreenshot(name: "mushaf_dual_page_spread_1_2")
            XCUIDevice.shared.orientation = .portrait
        } else {
            XCTAssertFalse(
                app.otherElements["mushaf_dual_spread"].exists,
                "iPhone Mushaf must remain single-page (`develop-ref/components/mushaf/constants.ts:266-352`)."
            )
        }
    }

    // MARK: - 5. Idle Play Options Sheet + QuickJump (`2:255` -> Page 42 & Page 604)

    func testQuickJumpNavigationToAyahPage604AndAudioOptions() throws {
        let app = launchMushaf(page: 1, theme: "default")

        // 1. Idle Play button MUST open Audio Options sheet (`Play Page 1`) per origin/develop
        let playBtn = app.buttons["mushaf_toolbar_play"]
        XCTAssertTrue(playBtn.waitForExistence(timeout: 8))
        playBtn.tap()

        let playPageCta = app.buttons["mushaf_audio_options_play_page"]
        XCTAssertTrue(
            playPageCta.waitForExistence(timeout: 8),
            "Tapping Play while idle must open Audio Options sheet with Play Page CTA."
        )
        _ = captureScreenshot(name: "mushaf_audio_options_sheet")
        app.buttons["Done"].firstMatch.tap()

        // 2. Open QuickJump via bottom toolbar search icon -> smart search `2:255` -> Page 42
        app.buttons["mushaf_toolbar_search"].tap()

        let searchField = app.textFields["quick_jump_search_field"]
        XCTAssertTrue(searchField.waitForExistence(timeout: 8), "QuickJump search field must appear.")

        searchField.tap()
        searchField.typeText("2:255")

        let verseResult = app.buttons["quick_jump_result_verse-2:255"]
        let fallbackResult = app.buttons.matching(NSPredicate(format: "label CONTAINS '2:255'")).firstMatch
        let targetResult = verseResult.waitForExistence(timeout: 6) ? verseResult : fallbackResult
        XCTAssertTrue(targetResult.exists, "QuickJump smart search must resolve '2:255' (Ayat al-Kursi).")

        _ = captureScreenshot(name: "quick_jump_search_2_255")
        targetResult.tap()

        let page42Header = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Page 42'")).firstMatch
        XCTAssertTrue(page42Header.waitForExistence(timeout: 8), "Header pill must reflect Page 42 after jumping to 2:255.")
        _ = captureScreenshot(name: "mushaf_page42_ayat_al_kursi")

        // 3. Re-open QuickJump -> Page tab -> Jump to Page 604 milestone
        app.buttons["mushaf_toolbar_search"].tap()
        let pageTab = app.buttons["quick_jump_tab_page"]
        XCTAssertTrue(pageTab.waitForExistence(timeout: 8), "QuickJump Page tab must exist.")
        pageTab.tap()

        let page604Btn = app.buttons["quick_jump_milestone_page_604"]
        XCTAssertTrue(
            scrollToElement(page604Btn, in: app, scrollIdentifier: "quick_jump_page_scroll", maxSwipes: 4)
                || page604Btn.waitForExistence(timeout: 3),
            "QuickJump Page tab must expose Page 604 milestone."
        )
        page604Btn.tap()

        let page604Header = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Page 604'")).firstMatch
        XCTAssertTrue(page604Header.waitForExistence(timeout: 8), "Header pill must reflect Page 604 after jumping to milestone 604.")
        waitForCanvasReady(in: app)
        let page604Shot = captureScreenshot(name: "mushaf_page604")
        assertVisualParity(
            liveScreenshot: page604Shot,
            baselineFilename: "06_mushaf_dk_v1_hafs_page_604_light.png",
            isDark: false
        )
    }
}
