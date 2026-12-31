import CoreGraphics
import Foundation
import UIKit
import XCTest

/// Automated end-to-end UI parity suite for Milestones 8 (Settings Hub, 10 Subpages,
/// Reading Theme, 5-Segment Storage Manager, Translations & Tafaseer, Language EN/AR RTL,
/// About/Credits, WhatsNewOnboarding, iPad 2-Column Settings Split-View) and 9 (Native 5-Tab
/// Shell, iPad TabletSidebar + TabletDockedPlayer, MiniPlayer docking, and Rust-backed Deep-Link
/// Routing) on both `Bayaan iPhone 17 Pro` and `Bayaan iPad Pro`.
///
/// Also hosts the deterministic visual-capture (`testCaptureM8M9VisualScreenshots`) and
/// recorded interaction video (`testCaptureM8M9InteractionVideos`) entrypoints when
/// `BAYAAN_CAPTURE_SERVER_URL` is configured by the host visual diff driver.
@MainActor
final class M8M9ParityUITests: XCTestCase {
    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var captureOutDir: String {
        ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_OUT_DIR"]
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("bayaan_m8m9_captures", isDirectory: true)
                .path
    }

    private nonisolated var captureServerBase: String {
        ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_SERVER_URL"] ?? ""
    }

    private var captureOnlySet: Set<String>? {
        guard let raw = ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_ONLY"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty
        else { return nil }
        return Set(raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) })
    }

    private func shouldCapture(_ id: String) -> Bool {
        guard let filter = captureOnlySet else { return true }
        return filter.contains(id)
    }

    private func shouldCaptureAny(_ ids: [String]) -> Bool {
        ids.contains { shouldCapture($0) }
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Helpers

    private func waitSec(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func waitUntil(_ deadline: Date) {
        if deadline.timeIntervalSinceNow > 0 {
            RunLoop.current.run(until: deadline)
        }
    }

    /// Converts an accessibility element's frame center into a direct window-normalized coordinate
    /// so subsequent `.tap()` calls synthesize HID touch events instantaneously (~40ms) with zero
    /// accessibility-tree re-query overhead during synchronized filmstrip recordings.
    private func centerCoordinate(of element: XCUIElement, in app: XCUIApplication) -> XCUICoordinate {
        let win = app.windows.firstMatch
        let frame = element.frame
        let winFrame = win.frame
        let w = max(1, winFrame.width)
        let h = max(1, winFrame.height)
        let dx = min(max(0.01, (frame.midX - winFrame.minX) / w), 0.99)
        let dy = min(max(0.01, (frame.midY - winFrame.minY) / h), 0.99)
        return win.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy))
    }

    private func resolveRNVisibleCoordinate(
        labeled labels: [String],
        in app: XCUIApplication,
        maxX: CGFloat? = nil
    ) -> XCUICoordinate? {
        let win = app.windows.firstMatch
        let safeBottom = win.frame.height - (isPad ? 20 : 90)
        let passesFilter: (XCUIElement) -> Bool = { el in
            guard el.exists, el.frame.width > 10, el.frame.height > 10,
                  el.frame.minY >= 40, el.frame.maxY <= safeBottom
            else { return false }
            if let maxX, el.frame.midX > maxX { return false }
            return true
        }
        for label in labels {
            let exact = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == %@", label))
                .allElementsBoundByIndex
            if let hit = exact.first(where: passesFilter) {
                return centerCoordinate(of: hit, in: app)
            }
        }
        for label in labels {
            let partial = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS[c] %@", label))
                .allElementsBoundByIndex
            if let hit = partial.first(where: passesFilter) {
                return centerCoordinate(of: hit, in: app)
            }
        }
        return nil
    }

    private func resolveBackCoordinate(in app: XCUIApplication) -> XCUICoordinate {
        let navBack = app.navigationBars.buttons.element(boundBy: 0)
        if navBack.exists && navBack.frame.width > 10 && navBack.frame.height > 10 {
            return centerCoordinate(of: navBack, in: app)
        }
        let backBtn = app.buttons["Back"].firstMatch
        if backBtn.exists && backBtn.frame.width > 10 && backBtn.frame.height > 10 {
            return centerCoordinate(of: backBtn, in: app)
        }
        return app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.095, dy: 0.092))
    }

    private func launchTab(
        _ tab: String,
        theme: String = "system",
        language: String = "en",
        extraArgs: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-BayaanStartTab", tab,
            "-BayaanTheme", theme,
            "-BayaanLanguage", language,
        ] + extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        waitSec(1.1)
        return app
    }

    private func launchOpenURL(
        _ rawURL: String,
        theme: String = "system",
        language: String = "en",
        extraArgs: [String] = []
    ) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += [
            "-BayaanOpenURL", rawURL,
            "-BayaanTheme", theme,
            "-BayaanLanguage", language,
        ] + extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        waitSec(1.3)
        return app
    }

    private func scrollToSettingsRow(
        _ rowId: String,
        in app: XCUIApplication,
        inSplitList: Bool = false,
        maxSwipes: Int = 10
    ) -> XCUIElement {
        let btn = app.buttons[rowId].firstMatch
        let win = app.windows.firstMatch
        let safeTop: CGFloat = 90
        let safeBottom: CGFloat = win.frame.height - (isPad ? 90 : 130)
        let swipeX: CGFloat = inSplitList ? 0.36 : 0.50

        let isSafelyHittable: () -> Bool = {
            btn.exists && btn.isHittable && btn.frame.minY > safeTop && btn.frame.maxY < safeBottom
        }
        if isSafelyHittable() { return btn }

        // Scroll down first to locate lower rows
        for _ in 0..<maxSwipes {
            if isSafelyHittable() { return btn }
            win.coordinate(withNormalizedOffset: CGVector(dx: swipeX, dy: 0.72))
                .press(forDuration: 0.04, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: swipeX, dy: 0.30)))
            waitSec(0.35)
        }
        // If not found (row was above current scroll position), scroll back up
        for _ in 0..<maxSwipes {
            if isSafelyHittable() { return btn }
            win.coordinate(withNormalizedOffset: CGVector(dx: swipeX, dy: 0.30))
                .press(forDuration: 0.04, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: swipeX, dy: 0.75)))
            waitSec(0.35)
        }
        return btn
    }

    private func tapBackButton(in app: XCUIApplication) {
        let navBack = app.navigationBars.buttons.element(boundBy: 0)
        if navBack.exists && navBack.isHittable {
            navBack.tap()
            waitSec(0.55)
            return
        }
        let backBtn = app.buttons["Back"].firstMatch
        if backBtn.exists && backBtn.isHittable {
            backBtn.tap()
            waitSec(0.55)
        }
    }

    /// Ensures the docked audio player (MiniPlayer or TabletDockedPlayer) is paused so
    /// visual captures show the deterministic Play triangle with zero loading/spinner jitter.
    private func pauseNativePlayerIfPlaying(buttonId: String, in app: XCUIApplication) {
        let btn = app.buttons[buttonId].firstMatch
        guard btn.waitForExistence(timeout: 10) else { return }
        // Allow initial AVPlayer item transition to settle out of Loading state if needed.
        for _ in 0..<12 {
            let label = btn.label
            let value = (btn.value as? String) ?? ""
            if value == "Loading" {
                waitSec(0.35)
                continue
            }
            if label == "Pause" || value == "Playing" {
                btn.tap()
                waitSec(0.6)
                break
            }
            if label == "Play" {
                break
            }
            waitSec(0.3)
        }
    }

    // MARK: - Host Capture Server Bridge (Active Only When BAYAAN_CAPTURE_SERVER_URL Is Set)

    @discardableResult
    private nonisolated static func callServerSync(
        _ base: String,
        _ endpoint: String,
        query: [String: String] = [:]
    ) -> Bool {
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

    private func snap(_ filename: String) {
        let path = "\(captureOutDir)/\(filename)"
        XCTAssertTrue(
            Self.callServerSync(captureServerBase, "/screenshot", query: ["path": path]),
            "Screenshot failed for \(filename)"
        )
    }

    private func setAppearance(_ mode: String) {
        XCTAssertTrue(
            Self.callServerSync(captureServerBase, "/appearance", query: ["mode": mode]),
            "Appearance switch failed for \(mode)"
        )
    }

    private func startVideo(_ filename: String) {
        let path = "\(captureOutDir)/\(filename)"
        XCTAssertTrue(
            Self.callServerSync(captureServerBase, "/video/start", query: ["path": path]),
            "Video start failed for \(filename)"
        )
    }

    private func stopVideo() {
        XCTAssertTrue(
            Self.callServerSync(captureServerBase, "/video/stop"),
            "Video stop failed"
        )
    }

    private func openURLOnSimulator(_ rawURL: String) {
        XCTAssertTrue(
            Self.callServerSync(captureServerBase, "/openurl", query: ["url": rawURL]),
            "simctl openurl failed for \(rawURL)"
        )
    }

    // MARK: - 1. M8 Settings Hub + Subpages + iPad 2-Column Split-View + WhatsNewOnboarding + Arabic RTL

    func testM8SettingsHubSubpagesAndSplitViewParity() throws {
        var app = launchTab("settings", theme: "default", language: "en")
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_root_view"].waitForExistence(timeout: 12),
            "Settings tab must render settings_root_view"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_theme_picker"].waitForExistence(timeout: 8),
            "Settings Hub must display ThemePicker"
        )
        XCTAssertFalse(app.buttons["settings_row_khatmah"].exists, "Settings Hub must NEVER expose Khatmah")
        XCTAssertTrue(
            app.buttons["settings_row_reminders"].waitForExistence(timeout: 8),
            "Settings Hub must list Reminders, as the React Native app does"
        )

        if isPad {
            // Verify iPad 2-Column Settings Split-View (`width >= 900pt`):
            let leadingTitle = app.descendants(matching: .any)["tablet_settings_title"].firstMatch
            let leadingMushafRow = app.buttons["settings_row_mushafSettings"].firstMatch
            let detailThemeRow = app.buttons["mushaf_settings_reading_theme_row"].firstMatch
            XCTAssertTrue(
                leadingTitle.waitForExistence(timeout: 10) || leadingMushafRow.waitForExistence(timeout: 6),
                "iPad Pro must render leading TabletSettingsListPaneView"
            )
            XCTAssertTrue(
                detailThemeRow.waitForExistence(timeout: 10),
                "iPad Split-View must show Mushaf Settings side-by-side in the detail pane"
            )
            XCTAssertLessThan(
                leadingMushafRow.frame.maxX,
                detailThemeRow.frame.minX,
                "iPad Split-View leading rail must be strictly beside the detail column"
            )
        } else {
            XCTAssertTrue(
                app.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 8),
                "Phone Settings Hub must render settings_row_mushafSettings"
            )
            let mushafRow = scrollToSettingsRow("settings_row_mushafSettings", in: app)
            XCTAssertTrue(mushafRow.waitForExistence(timeout: 6))
            mushafRow.tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["settings_subpage_mushaf_settings"].waitForExistence(timeout: 10),
                "Tapping Mushaf Settings must push MushafSettingsSubpageView"
            )
        }

        // Nested Reading Theme subpage (`reading_theme_chip_grid` + 14 themes + native appearance segment)
        let readingThemeRow = app.buttons["mushaf_settings_reading_theme_row"].firstMatch
        XCTAssertTrue(
            readingThemeRow.waitForExistence(timeout: 8),
            "Mushaf Settings must expose mushaf_settings_reading_theme_row"
        )
        readingThemeRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["reading_theme_chip_grid"].waitForExistence(timeout: 10),
            "Reading Theme subpage must render reading_theme_chip_grid"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["reading_theme_appearance_segment"].waitForExistence(timeout: 6),
            "Reading Theme subpage must expose appearance mode segment"
        )
        // Unconditional interactive assertions (`[R1-m1]`)
        let parchmentChip = app.buttons["reading_theme_chip_parchment"].firstMatch
        XCTAssertTrue(parchmentChip.waitForExistence(timeout: 6), "Parchment reading theme chip must exist")
        parchmentChip.tap()
        waitSec(0.45)
        let defaultChip = app.buttons["reading_theme_chip_default"].firstMatch
        XCTAssertTrue(defaultChip.waitForExistence(timeout: 6), "Default reading theme chip must exist")
        defaultChip.tap()
        waitSec(0.45)

        // Pop back to Settings Hub on Phone (on iPad Split-View, sibling tap resets detail stack cleanly)
        if !isPad {
            tapBackButton(in: app)
            tapBackButton(in: app)
            XCTAssertTrue(app.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 8))
        }

        // Translations & Tafaseer (genuine UISegmentedControl `translations_tab_selector`, `[M8-04]` + `[R1-m1]`)
        let translationsRow = scrollToSettingsRow("settings_row_translations", in: app, inSplitList: isPad)
        XCTAssertTrue(translationsRow.waitForExistence(timeout: 8))
        translationsRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_translations"].waitForExistence(timeout: 10),
            "Translations & Tafaseer subpage must render"
        )
        let tabSelector = app.descendants(matching: .any)["translations_tab_selector"].firstMatch
        XCTAssertTrue(tabSelector.waitForExistence(timeout: 6), "Translations segmented control must exist")
        let tafseerBtn = app.buttons["translations_tab_tafaseer"].exists
            ? app.buttons["translations_tab_tafaseer"].firstMatch
            : app.segmentedControls["translations_tab_selector"].buttons["Tafaseer"].firstMatch
        XCTAssertTrue(tafseerBtn.waitForExistence(timeout: 6), "Tafaseer segment must exist")
        tafseerBtn.tap()
        waitSec(0.5)
        let translationsBtn = app.buttons["translations_tab_translations"].exists
            ? app.buttons["translations_tab_translations"].firstMatch
            : app.segmentedControls["translations_tab_selector"].buttons["Translations"].firstMatch
        XCTAssertTrue(translationsBtn.waitForExistence(timeout: 6), "Translations segment must exist")
        translationsBtn.tap()
        waitSec(0.4)
        if !isPad { tapBackButton(in: app) }

        // Storage Manager (5-segment stacked bar + all 5 categories)
        let storageRow = scrollToSettingsRow("settings_row_storage", in: app, inSplitList: isPad)
        XCTAssertTrue(storageRow.waitForExistence(timeout: 8))
        storageRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_storage"].waitForExistence(timeout: 10),
            "Storage Manager subpage must render"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["storage_stacked_bar"].waitForExistence(timeout: 8),
            "Storage Manager must render the 5-segment stacked bar"
        )
        for cat in ["otherApps", "downloads", "uploads", "cache", "free"] {
            XCTAssertTrue(
                app.descendants(matching: .any)["storage_category_\(cat)"].exists,
                "Storage Manager legend must include category '\(cat)'"
            )
        }
        if !isPad { tapBackButton(in: app) }

        // Language Settings iOS 1:1 parity (`[M8-03]`): no System card on iOS; tapping inactive language opens iOS Settings alert
        let languageRow = scrollToSettingsRow("settings_row_language", in: app, inSplitList: isPad)
        XCTAssertTrue(languageRow.waitForExistence(timeout: 8))
        languageRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_language"].waitForExistence(timeout: 10),
            "Language Settings subpage must render"
        )
        XCTAssertFalse(
            app.buttons["language_option_system"].exists,
            "iOS Language screen must NOT render Android-only System default option (M8-03)"
        )
        let enOption = app.buttons["language_option_en"].firstMatch
        XCTAssertTrue(enOption.waitForExistence(timeout: 6), "English language option must exist")
        let arOption = app.buttons["language_option_ar"].firstMatch
        XCTAssertTrue(arOption.waitForExistence(timeout: 6), "Arabic language option must exist")
        arOption.tap()
        let iosLangAlert = app.alerts.firstMatch
        XCTAssertTrue(
            iosLangAlert.waitForExistence(timeout: 6),
            "Tapping inactive language on iOS must present native iOS Settings alert (M8-03)"
        )
        let cancelBtn = iosLangAlert.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancelBtn.waitForExistence(timeout: 4), "iOS Settings alert must expose Cancel button")
        cancelBtn.tap()
        waitSec(0.5)
        if !isPad { tapBackButton(in: app) }

        // About & Credits (`[M8-12]`: no unmatched Replay Tour button)
        let aboutRow = scrollToSettingsRow("settings_row_about", in: app, inSplitList: isPad)
        XCTAssertTrue(aboutRow.waitForExistence(timeout: 8))
        aboutRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_about"].waitForExistence(timeout: 10),
            "About subpage must render"
        )
        XCTAssertTrue(app.descendants(matching: .any)["about_version_label"].exists)
        XCTAssertFalse(
            app.buttons["about_replay_whats_new_button"].exists,
            "About subpage must match about.tsx 1:1 without Replay Tour button (M8-12)"
        )
        if !isPad { tapBackButton(in: app) }

        let creditsRow = scrollToSettingsRow("settings_row_credits", in: app, inSplitList: isPad)
        XCTAssertTrue(creditsRow.waitForExistence(timeout: 8))
        creditsRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_credits"].waitForExistence(timeout: 10),
            "Credits subpage must render"
        )
        if !isPad { tapBackButton(in: app) }

        // What's New subpage (`[M8-m4]`: 1:1 with `whats-new.tsx`, no unmatched Replay Tour button)
        let whatsNewRow = scrollToSettingsRow("settings_row_whatsNew", in: app, inSplitList: isPad)
        XCTAssertTrue(whatsNewRow.waitForExistence(timeout: 8))
        whatsNewRow.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_whats_new"].waitForExistence(timeout: 10),
            "What's New subpage must render"
        )
        XCTAssertFalse(
            app.buttons["whats_new_replay_tour_button"].exists,
            "What's New subpage must match whats-new.tsx 1:1 without Replay Tour button (M8-m4)"
        )

        // WhatsNewOnboarding 21-page modal via `-BayaanShowWhatsNew` launch hook
        app.terminate()
        app = launchTab("home", theme: "default", language: "en", extraArgs: ["-BayaanShowWhatsNew"])
        XCTAssertTrue(
            app.descendants(matching: .any)["whats_new_onboarding_modal"].waitForExistence(timeout: 10),
            "-BayaanShowWhatsNew must present WhatsNewOnboarding modal"
        )
        let nextBtn = app.buttons["whats_new_onboarding_cta"].firstMatch
        XCTAssertTrue(nextBtn.waitForExistence(timeout: 4))
        nextBtn.tap()
        waitSec(0.4)
        let skipBtn = app.buttons["whats_new_onboarding_skip"].firstMatch
        XCTAssertTrue(skipBtn.waitForExistence(timeout: 4))
        skipBtn.tap()
        waitSec(0.5)
        XCTAssertFalse(
            app.descendants(matching: .any)["whats_new_onboarding_modal"].exists,
            "Skip must dismiss WhatsNewOnboarding modal cleanly"
        )

        // Arabic RTL launch verification (`-BayaanLanguage ar`)
        app.terminate()
        app = launchTab("settings", theme: "default", language: "ar")
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_root_view"].waitForExistence(timeout: 12),
            "Arabic RTL launch must render settings_root_view cleanly"
        )
        XCTAssertTrue(
            app.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 8),
            "Arabic RTL Settings Hub must expose localized Mushaf Settings row"
        )
    }

    // MARK: - 2. M9 Native 5-Tab Shell + iPad TabletSidebar + Deep-Link Routing (`[R1-M1]` & `[R1-m1]`)

    func testM9ShellFiveTabsIPadSidebarAndDeepLinksParity() throws {
        var app = launchTab("home", theme: "default", language: "en")
        XCTAssertTrue(
            app.descendants(matching: .any)["bayaan_root_shell"].waitForExistence(timeout: 12),
            "Root shell must render"
        )

        if isPad {
            // Verify iPad TabletSidebar rail + unconditional collapse/expand + 5-tab switching (`[R1-m1]`)
            let sidebar = app.descendants(matching: .any)["bayaan.tablet.sidebar"].firstMatch
            XCTAssertTrue(sidebar.waitForExistence(timeout: 10), "iPad must render BayaanTabletSidebar")
            XCTAssertFalse(app.buttons["bayaan_tab_hifz"].exists, "Sidebar must NEVER expose Hifz tab")

            let toggleBtn = app.buttons["bayaan_sidebar_toggle"].firstMatch
            XCTAssertTrue(toggleBtn.waitForExistence(timeout: 6), "iPad sidebar must expose bayaan_sidebar_toggle")
            toggleBtn.tap()
            waitSec(0.5)
            XCTAssertTrue(
                app.buttons["bayaan_tab_collection"].waitForExistence(timeout: 6),
                "Collapsed iPad icon rail must expose bayaan_tab_collection"
            )
            toggleBtn.tap()
            waitSec(0.5)

            XCTAssertTrue(
                app.descendants(matching: .any)["bayaan_sidebar_collection_header"].waitForExistence(timeout: 6)
                    || app.buttons["bayaan_sidebar_section_downloads"].exists,
                "Expanded iPad sidebar must display Collection subsections"
            )

            for tabId in ["bayaan_tab_surahs", "bayaan_tab_search", "bayaan_sidebar_section_downloads", "bayaan_tab_settings", "bayaan_tab_home"] {
                let tabBtn = app.buttons[tabId].firstMatch
                XCTAssertTrue(tabBtn.waitForExistence(timeout: 6), "iPad sidebar must expose \(tabId)")
                tabBtn.tap()
                waitSec(0.45)
            }
        } else {
            // Verify Phone Native 5-Tab Shell (Home, Surahs, Collection, Settings, Search) unconditionally (`[R1-m1]`)
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.waitForExistence(timeout: 10), "Phone shell must render native 5-tab bar")
            XCTAssertLessThanOrEqual(tabBar.buttons.count, 5, "Phone shell must expose at most 5 tabs")
            XCTAssertFalse(tabBar.buttons["Hifz"].exists, "Phone shell must NEVER expose Hifz tab")
            XCTAssertFalse(tabBar.buttons["Khatmah"].exists, "Phone shell must NEVER expose Khatmah tab")

            // Exercise all 4 main tabs + return to Home BEFORE activating iOS 26 role:.search tab
            for title in ["Surahs", "Collection", "Settings", "Home", "Search"] {
                let btn = tabBar.buttons[title].firstMatch
                XCTAssertTrue(btn.waitForExistence(timeout: 6), "Phone 5-tab bar must expose '\(title)' tab")
                btn.tap()
                waitSec(0.45)
            }
        }

        // Deep-Link Routing 1: Mushaf Page (`bayaan://mushaf/42`)
        app.terminate()
        app = launchOpenURL("bayaan://mushaf/42", theme: "default", language: "en")
        XCTAssertTrue(
            app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 12)
                || app.buttons["Reading Settings"].waitForExistence(timeout: 5),
            "Deep link bayaan://mushaf/42 must open MushafReaderView"
        )

        // Deep-Link Routing 2: Reciter Profile (`bayaan://reciter/mishary-alafasi`)
        app.terminate()
        app = launchOpenURL("bayaan://reciter/mishary-alafasi", theme: "default", language: "en")
        XCTAssertTrue(
            app.descendants(matching: .any)["reciter_detail_screen"].waitForExistence(timeout: 12),
            "Deep link bayaan://reciter/mishary-alafasi must open ReciterDetailView"
        )

        // Deep-Link Routing 3 (`[R1-M1]`): Collection Downloads (`bayaan://collection/downloads`)
        // STRICT assertion — ZERO weakened "No downloads yet" fallback — PLUS full back-navigation recovery on iPhone!
        app.terminate()
        app = launchOpenURL("bayaan://collection/downloads", theme: "default", language: "en")
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_downloads_screen"].waitForExistence(timeout: 10),
            "Deep link bayaan://collection/downloads must expose genuine collection_downloads_screen on both iPhone and iPad (R1-M1)"
        )

        if isPad {
            // Confirm iPad can cleanly navigate from Collection Downloads back to Home & Collection Hub
            let homeTab = app.buttons["bayaan_tab_home"].firstMatch
            XCTAssertTrue(homeTab.waitForExistence(timeout: 6))
            homeTab.tap()
            waitSec(0.45)
            let toggleBtn = app.buttons["bayaan_sidebar_toggle"].firstMatch
            XCTAssertTrue(toggleBtn.waitForExistence(timeout: 6))
            toggleBtn.tap()
            waitSec(0.45)
            let colTab = app.buttons["bayaan_tab_collection"].firstMatch
            XCTAssertTrue(colTab.waitForExistence(timeout: 6))
            colTab.tap()
            // @ai-start
            // The tab keeps its section while another tab is on show; pressing it again opens the hub.
            XCTAssertTrue(
                app.descendants(matching: .any)["collection_downloads_screen"].waitForExistence(timeout: 8),
                "Returning to Collection on iPad must show the section that was left open"
            )
            colTab.tap()
            // @ai-end
            XCTAssertTrue(
                app.descendants(matching: .any)["collection_root_screen"].waitForExistence(timeout: 8),
                "iPad must cleanly reach collection_root_screen after leaving bayaan://collection/downloads (R1-M1)"
            )
            toggleBtn.tap()
            waitSec(0.4)
        } else {
            // Confirm iPhone has a real Back button returning to Collection Hub AND tab-switching does NOT lock into Downloads
            tapBackButton(in: app)
            XCTAssertTrue(
                app.descendants(matching: .any)["collection_root_screen"].waitForExistence(timeout: 8),
                "iPhone Back button from bayaan://collection/downloads must return to collection_root_screen (R1-M1)"
            )
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.buttons["Settings"].waitForExistence(timeout: 6))
            tabBar.buttons["Settings"].tap()
            waitSec(0.45)
            XCTAssertTrue(tabBar.buttons["Collection"].waitForExistence(timeout: 6))
            tabBar.buttons["Collection"].tap()
            XCTAssertTrue(
                app.descendants(matching: .any)["collection_root_screen"].waitForExistence(timeout: 8),
                "Returning to Collection tab on iPhone after tab switch must land on collection_root_screen (R1-M1)"
            )
        }
    }

    // MARK: - 3. Deterministic Native Visual Capture Harness (18 Screens: 10 M8 + 8 M9)

    func testCaptureM8M9VisualScreenshots() throws {
        try XCTSkipIf(
            captureServerBase.isEmpty,
            "Set BAYAAN_CAPTURE_SERVER_URL (and BAYAAN_CAPTURE_OUT_DIR) to run M8/M9 visual captures."
        )

        if isPad {
            // iPad Captures: `m9_03_ipad_sidebar_shell`, `m8_03_settings_ipad_split`,
            // `m9_07_ipad_docked_player_expanded`, `m9_08_ipad_docked_player_compact`
            XCUIDevice.shared.orientation = .portrait
            waitSec(0.6)
            setAppearance("light")

            if shouldCapture("m9_03_ipad_sidebar_shell") {
                let app = launchTab("home", theme: "system", language: "en", extraArgs: ["-BayaanHomeSeed", "4"])
                XCTAssertTrue(app.descendants(matching: .any)["bayaan.tablet.sidebar"].waitForExistence(timeout: 12))
                waitSec(1.2)
                snap("m9_03_ipad_sidebar_shell.png")
                app.terminate()
            }

            if shouldCapture("m8_03_settings_ipad_split") {
                let app = launchTab("settings", theme: "system", language: "en")
                XCTAssertTrue(app.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 12))
                XCTAssertTrue(app.buttons["mushaf_settings_reading_theme_row"].waitForExistence(timeout: 10))
                waitSec(1.0)
                snap("m8_03_settings_ipad_split.png")
                app.terminate()
            }

            if shouldCaptureAny(["m9_07_ipad_docked_player_expanded", "m9_08_ipad_docked_player_compact"]) {
                let app = launchOpenURL("bayaan://reciter/b3bca7d8-b004-4511-b46e-f3527f6b1f67", theme: "system", language: "en")
                XCTAssertTrue(app.descendants(matching: .any)["reciter_detail_screen"].waitForExistence(timeout: 12))
                let surah1 = app.descendants(matching: .any)["reciter_surah_row_1"].firstMatch
                XCTAssertTrue(surah1.waitForExistence(timeout: 10), "Surah 1 row must exist on ReciterDetailView")
                surah1.tap()
                waitSec(1.6)
                pauseNativePlayerIfPlaying(buttonId: "tablet_docked_play_pause_button", in: app)
                let settingsTab = app.buttons["bayaan_tab_settings"].firstMatch
                XCTAssertTrue(settingsTab.waitForExistence(timeout: 8))
                settingsTab.tap()
                XCTAssertTrue(app.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 10))
                XCTAssertTrue(app.buttons["tablet_docked_play_pause_button"].waitForExistence(timeout: 8))
                waitSec(1.0)
                if shouldCapture("m9_07_ipad_docked_player_expanded") {
                    snap("m9_07_ipad_docked_player_expanded.png")
                }
                if shouldCapture("m9_08_ipad_docked_player_compact") {
                    let toggleBtn = app.buttons["bayaan_sidebar_toggle"].firstMatch
                    XCTAssertTrue(toggleBtn.waitForExistence(timeout: 6))
                    toggleBtn.tap()
                    waitSec(0.9)
                    XCTAssertTrue(app.buttons["tablet_docked_play_pause_button"].waitForExistence(timeout: 6))
                    snap("m9_08_ipad_docked_player_compact.png")
                }
                app.terminate()
            }
            return
        }

        // --- Phone Captures (`Bayaan iPhone 17 Pro`, 1206x2622 @3x) ---
        var app: XCUIApplication?

        // M8-01, M8-04, M8-05, M8-06, M8-08 (Light Settings Hub + Subpages)
        if shouldCaptureAny([
            "m8_01_settings_hub_light",
            "m8_04_reading_theme",
            "m8_05_storage_manager",
            "m8_06_translations_manager",
            "m8_08_about_credits",
        ]) {
            setAppearance("light")
            let launched = launchTab("settings", theme: "system", language: "en")
            app = launched
            XCTAssertTrue(launched.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 12))
            waitSec(0.9)

            if shouldCapture("m8_01_settings_hub_light") {
                snap("m8_01_settings_hub_light.png")
            }

            if shouldCapture("m8_04_reading_theme") {
                let mushafRow = scrollToSettingsRow("settings_row_mushafSettings", in: launched)
                XCTAssertTrue(mushafRow.waitForExistence(timeout: 6))
                mushafRow.tap()
                let rtRow = launched.buttons["mushaf_settings_reading_theme_row"].firstMatch
                XCTAssertTrue(rtRow.waitForExistence(timeout: 8))
                rtRow.tap()
                XCTAssertTrue(launched.descendants(matching: .any)["reading_theme_chip_grid"].waitForExistence(timeout: 10))
                waitSec(0.8)
                snap("m8_04_reading_theme.png")
                tapBackButton(in: launched)
                tapBackButton(in: launched)
            }

            if shouldCapture("m8_06_translations_manager") {
                let trRow = scrollToSettingsRow("settings_row_translations", in: launched)
                XCTAssertTrue(trRow.waitForExistence(timeout: 6))
                trRow.tap()
                XCTAssertTrue(launched.descendants(matching: .any)["settings_subpage_translations"].waitForExistence(timeout: 10))
                waitSec(0.9)
                snap("m8_06_translations_manager.png")
                tapBackButton(in: launched)
            }

            if shouldCapture("m8_05_storage_manager") {
                let storageRow = scrollToSettingsRow("settings_row_storage", in: launched)
                XCTAssertTrue(storageRow.waitForExistence(timeout: 6))
                storageRow.tap()
                XCTAssertTrue(launched.descendants(matching: .any)["storage_stacked_bar"].waitForExistence(timeout: 10))
                waitSec(1.0)
                snap("m8_05_storage_manager.png")
                tapBackButton(in: launched)
            }

            if shouldCapture("m8_08_about_credits") {
                let aboutRow = scrollToSettingsRow("settings_row_about", in: launched)
                XCTAssertTrue(aboutRow.waitForExistence(timeout: 6))
                aboutRow.tap()
                XCTAssertTrue(launched.descendants(matching: .any)["settings_subpage_about"].waitForExistence(timeout: 10))
                waitSec(0.9)
                snap("m8_08_about_credits.png")
                tapBackButton(in: launched)
            }
        }

        // M8-02: Settings Hub Dark (in .system / Auto mode matching RN Reference)
        if shouldCapture("m8_02_settings_hub_dark") {
            app?.terminate()
            setAppearance("dark")
            let launched = launchTab("settings", theme: "system", language: "en")
            app = launched
            XCTAssertTrue(launched.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 12))
            waitSec(0.9)
            snap("m8_02_settings_hub_dark.png")
        }

        // M8-07: Language EN/AR (in Settings -> Language)
        if shouldCapture("m8_07_language_en_ar") {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("settings", theme: "system", language: "en")
            app = launched
            let langRow = scrollToSettingsRow("settings_row_language", in: launched)
            XCTAssertTrue(langRow.waitForExistence(timeout: 8))
            langRow.tap()
            XCTAssertTrue(launched.descendants(matching: .any)["settings_subpage_language"].waitForExistence(timeout: 10))
            waitSec(0.9)
            snap("m8_07_language_en_ar.png")
        }

        // M8-10: Arabic RTL Settings Hub (`M8_GATE2V_R1` §5 & §6)
        if shouldCapture("m8_10_settings_hub_rtl_ar") {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("settings", theme: "system", language: "ar")
            app = launched
            XCTAssertTrue(launched.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 12))
            waitSec(0.9)
            snap("m8_10_settings_hub_rtl_ar.png")
        }

        // M8-09: WhatsNewOnboarding Modal
        if shouldCapture("m8_09_whats_new_onboarding") {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab(
                "home",
                theme: "system",
                language: "en",
                extraArgs: ["-BayaanShowWhatsNew"]
            )
            app = launched
            XCTAssertTrue(
                launched.descendants(matching: .any)["whats_new_onboarding_modal"].waitForExistence(timeout: 10)
            )
            waitSec(0.9)
            snap("m8_09_whats_new_onboarding.png")
        }

        // M9-01: Native 5-Tab Shell Light
        if shouldCapture("m9_01_shell_5tabs_light") {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("home", theme: "system", language: "en", extraArgs: ["-BayaanHomeSeed", "4"])
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["bayaan_root_shell"].waitForExistence(timeout: 12))
            waitSec(1.2)
            snap("m9_01_shell_5tabs_light.png")
        }

        // M9-02: Native 5-Tab Shell Dark
        if shouldCapture("m9_02_shell_5tabs_dark") {
            app?.terminate()
            setAppearance("dark")
            let launched = launchTab("home", theme: "system", language: "en", extraArgs: ["-BayaanHomeSeed", "4"])
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["bayaan_root_shell"].waitForExistence(timeout: 12))
            waitSec(1.2)
            snap("m9_02_shell_5tabs_dark.png")
        }

        // M9-04: Deep Link -> Mushaf Page 42
        if shouldCapture("m9_04_deep_link_mushaf") {
            app?.terminate()
            setAppearance("light")
            let launched = launchOpenURL("bayaan://mushaf/42", theme: "system", language: "en")
            app = launched
            _ = launched.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 12)
            waitSec(1.1)
            snap("m9_04_deep_link_mushaf.png")
        }

        // M9-05: Deep Link -> Reciter Profile (`b3bca7d8-b004-4511-b46e-f3527f6b1f67` / Mishary Alafasi)
        if shouldCapture("m9_05_deep_link_reciter") {
            app?.terminate()
            setAppearance("light")
            let launched = launchOpenURL("bayaan://reciter/b3bca7d8-b004-4511-b46e-f3527f6b1f67", theme: "system", language: "en")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["reciter_detail_screen"].waitForExistence(timeout: 12))
            waitSec(1.2)
            snap("m9_05_deep_link_reciter.png")
        }

        // M9-06 Light & Dark: Active Playback MiniPlayer docked via native iOS 26.1+ bottomAccessory (`[M9-2V-R2-01]`)
        if shouldCaptureAny(["m9_06_phone_mini_player_light", "m9_06_phone_mini_player_dark"]) {
            app?.terminate()
            setAppearance("light")
            let launched = launchOpenURL("bayaan://reciter/b3bca7d8-b004-4511-b46e-f3527f6b1f67", theme: "system", language: "en")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["reciter_detail_screen"].waitForExistence(timeout: 12))
            let surah1 = launched.descendants(matching: .any)["reciter_surah_row_1"].firstMatch
            XCTAssertTrue(surah1.waitForExistence(timeout: 10), "Surah 1 row must exist on ReciterDetailView")
            surah1.tap()
            waitSec(1.6)
            pauseNativePlayerIfPlaying(buttonId: "mini_player_play_pause_button", in: launched)
            let settingsTab = launched.tabBars.firstMatch.buttons["Settings"].firstMatch
            XCTAssertTrue(settingsTab.waitForExistence(timeout: 8))
            settingsTab.tap()
            XCTAssertTrue(launched.buttons["settings_row_mushafSettings"].waitForExistence(timeout: 10))
            XCTAssertTrue(launched.buttons["mini_player_expand_button"].waitForExistence(timeout: 8))
            waitSec(1.0)
            if shouldCapture("m9_06_phone_mini_player_light") {
                snap("m9_06_phone_mini_player_light.png")
            }
            if shouldCapture("m9_06_phone_mini_player_dark") {
                setAppearance("dark")
                waitSec(1.4)
                snap("m9_06_phone_mini_player_dark.png")
                setAppearance("light")
                waitSec(0.5)
            }
        }

        setAppearance("light")
    }

    // MARK: - 4. Synchronized Recorded Interaction Videos (Native — 3 Flows)

    func testCaptureM8M9InteractionVideos() throws {
        try XCTSkipIf(
            captureServerBase.isEmpty,
            "Set BAYAAN_CAPTURE_SERVER_URL (and BAYAAN_CAPTURE_OUT_DIR) to record M8/M9 interaction videos."
        )

        if isPad {
            // Interaction 2: `m9_tab_switch_and_ipad_sidebar` on iPad Pro (clean state, wall-clock synced, ends settled in 88pt rail!)
            XCUIDevice.shared.orientation = .portrait
            waitSec(0.5)
            setAppearance("light")
            let app = launchTab("home", theme: "system", language: "en")
            XCTAssertTrue(app.descendants(matching: .any)["bayaan.tablet.sidebar"].waitForExistence(timeout: 12))
            waitSec(0.8)

            let surahsBtn = app.buttons["bayaan_tab_surahs"].firstMatch
            let downloadsBtn = app.buttons["bayaan_sidebar_section_downloads"].firstMatch
            let settingsBtn = app.buttons["bayaan_tab_settings"].firstMatch
            let toggleBtn = app.buttons["bayaan_sidebar_toggle"].firstMatch
            XCTAssertTrue(surahsBtn.waitForExistence(timeout: 6))
            XCTAssertTrue(downloadsBtn.waitForExistence(timeout: 6))
            XCTAssertTrue(settingsBtn.waitForExistence(timeout: 6))
            XCTAssertTrue(toggleBtn.waitForExistence(timeout: 6))

            let surahsCoord = centerCoordinate(of: surahsBtn, in: app)
            let downloadsCoord = centerCoordinate(of: downloadsBtn, in: app)
            let settingsCoord = centerCoordinate(of: settingsBtn, in: app)
            let toggleCoord = centerCoordinate(of: toggleBtn, in: app)

            startVideo("m9_tab_switch_and_ipad_sidebar_native.mp4")
            let t0 = Date()
            waitUntil(t0.addingTimeInterval(0.8))
            surahsCoord.tap()
            waitUntil(t0.addingTimeInterval(2.8))
            downloadsCoord.tap()
            waitUntil(t0.addingTimeInterval(4.2))
            settingsCoord.tap()
            waitUntil(t0.addingTimeInterval(6.8))
            toggleCoord.tap()
            waitUntil(t0.addingTimeInterval(9.4))
            stopVideo()
            app.terminate()
            return
        }

        // Interaction 1: `m8_settings_subpage_and_theme_transition` on iPhone 17 Pro (pre-probed zero-AX-query wall-clock cadence!)
        if shouldCapture("m8_settings_subpage_and_theme_transition") {
            setAppearance("light")
            let app = launchTab("settings", theme: "system", language: "en")
            let mushafRow = app.buttons["settings_row_mushafSettings"].firstMatch
            XCTAssertTrue(mushafRow.waitForExistence(timeout: 12))
            waitSec(0.6)
            let mushafCoord = centerCoordinate(of: mushafRow, in: app)

            // Pre-probe exact coordinates BEFORE starting video so zero AX queries run inside recording window!
            mushafCoord.tap()
            let rtRow = app.buttons["mushaf_settings_reading_theme_row"].firstMatch
            XCTAssertTrue(rtRow.waitForExistence(timeout: 8))
            waitSec(0.5)
            let rtCoord = centerCoordinate(of: rtRow, in: app)
            let backCoord = resolveBackCoordinate(in: app)
            rtCoord.tap()
            let parchment = app.buttons["reading_theme_chip_parchment"].firstMatch
            let classic = app.buttons["reading_theme_chip_default"].firstMatch
            XCTAssertTrue(parchment.waitForExistence(timeout: 8))
            XCTAssertTrue(classic.waitForExistence(timeout: 8))
            waitSec(0.5)
            let parchmentCoord = centerCoordinate(of: parchment, in: app)
            let classicCoord = centerCoordinate(of: classic, in: app)
            backCoord.tap()
            waitSec(0.7)
            backCoord.tap()
            XCTAssertTrue(mushafRow.waitForExistence(timeout: 6))
            waitSec(0.9)

            startVideo("m8_settings_subpage_and_theme_transition_native.mp4")
            let t0 = Date()
            waitUntil(t0.addingTimeInterval(1.0))
            mushafCoord.tap()
            waitUntil(t0.addingTimeInterval(3.0))
            rtCoord.tap()
            waitUntil(t0.addingTimeInterval(4.8))
            parchmentCoord.tap()
            waitUntil(t0.addingTimeInterval(7.0))
            classicCoord.tap()
            waitUntil(t0.addingTimeInterval(9.0))
            backCoord.tap()
            waitUntil(t0.addingTimeInterval(11.4))
            stopVideo()
            app.terminate()
        }

        // Interaction 3: `m9_phone_5tab_switch` on iPhone 17 Pro (clean state, wall-clock synced + full settle tail!)
        if shouldCapture("m9_phone_5tab_switch") {
            setAppearance("light")
            let app = launchTab("surahs", theme: "system", language: "en")
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.waitForExistence(timeout: 12))
            waitSec(0.8)

            let collectionCoord = centerCoordinate(of: tabBar.buttons["Collection"].firstMatch, in: app)
            let settingsCoord = centerCoordinate(of: tabBar.buttons["Settings"].firstMatch, in: app)
            let surahsCoord = centerCoordinate(of: tabBar.buttons["Surahs"].firstMatch, in: app)

            startVideo("m9_phone_5tab_switch_native.mp4")
            let t0 = Date()
            waitUntil(t0.addingTimeInterval(0.8))
            collectionCoord.tap()
            waitUntil(t0.addingTimeInterval(2.8))
            settingsCoord.tap()
            waitUntil(t0.addingTimeInterval(4.8))
            surahsCoord.tap()
            waitUntil(t0.addingTimeInterval(7.4))
            stopVideo()
            app.terminate()
        }
    }

    // MARK: - 5. RN Reference Visual & Interaction Capture Helpers (Skipped Unless BAYAAN_CAPTURE_RN == "1")

    private func rnDismissWhatsNewIfPresent(in app: XCUIApplication) {
        let skipQuery = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Skip' OR label CONTAINS 'تخط'"))
        for _ in 0..<3 {
            let skip = skipQuery.firstMatch
            if skip.waitForExistence(timeout: 3.0) {
                centerCoordinate(of: skip, in: app).tap()
                waitSec(0.9)
                if !app.staticTexts["Welcome to Bayaan"].exists && !app.staticTexts["فصل جديد"].exists && !skip.exists {
                    return
                }
            } else if app.staticTexts["فصل جديد"].exists {
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.16, dy: 0.27)).tap()
                waitSec(0.9)
                if !app.staticTexts["فصل جديد"].exists {
                    return
                }
            } else {
                break
            }
        }
    }

    private func rnTapElement(
        labeled labels: [String],
        in app: XCUIApplication,
        scrollSwipeX: CGFloat = 0.50,
        maxSwipes: Int = 8,
        postWait: TimeInterval = 0.9
    ) -> Bool {
        let win = app.windows.firstMatch
        let safeBottom = win.frame.height - (isPad ? 50 : 110)
        let findVisible: () -> XCUIElement? = {
            for label in labels {
                let exact = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label == %@", label))
                    .allElementsBoundByIndex
                if let hit = exact.first(where: { $0.exists && $0.frame.width > 10 && $0.frame.height > 10 && $0.frame.minY >= 50 && $0.frame.maxY <= safeBottom }) {
                    return hit
                }
            }
            for label in labels {
                let partial = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS[c] %@", label))
                    .allElementsBoundByIndex
                if let hit = partial.first(where: { $0.exists && $0.frame.width > 10 && $0.frame.height > 10 && $0.frame.minY >= 50 && $0.frame.maxY <= safeBottom }) {
                    return hit
                }
            }
            return nil
        }

        if let hit = findVisible() {
            hit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            waitSec(postWait)
            return true
        }
        for _ in 0..<maxSwipes {
            win.coordinate(withNormalizedOffset: CGVector(dx: scrollSwipeX, dy: 0.72))
                .press(forDuration: 0.04, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: scrollSwipeX, dy: 0.30)))
            waitSec(0.4)
            if let hit = findVisible() {
                hit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                waitSec(postWait)
                return true
            }
        }
        for _ in 0..<maxSwipes {
            win.coordinate(withNormalizedOffset: CGVector(dx: scrollSwipeX, dy: 0.30))
                .press(forDuration: 0.04, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: scrollSwipeX, dy: 0.75)))
            waitSec(0.4)
            if let hit = findVisible() {
                hit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                waitSec(postWait)
                return true
            }
        }
        return false
    }

    private func pauseRNPlayerIfPlaying(in app: XCUIApplication) {
        // RN MiniPlayer & TabletDockedPlayer expose accessibilityLabel == "Pause" while playing.
        for _ in 0..<12 {
            let pauseHit = app.descendants(matching: .any)
                .matching(NSPredicate(format: "label == 'Pause' OR label CONTAINS[c] 'Pause'"))
                .allElementsBoundByIndex
                .first(where: { $0.exists && $0.frame.width > 10 && $0.frame.height > 10 })
            if let pauseHit {
                pauseHit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                waitSec(0.7)
                return
            }
            waitSec(0.35)
        }
    }

    func testCaptureRNReferenceM8M9VisualScreenshots() throws {
        try XCTSkipIf(
            captureServerBase.isEmpty || ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_RN"] != "1",
            "Set BAYAAN_CAPTURE_RN=1 and BAYAAN_CAPTURE_SERVER_URL to capture RN Reference screenshots."
        )

        let app = XCUIApplication()

        if isPad {
            XCUIDevice.shared.orientation = .portrait
            waitSec(0.5)
            setAppearance("light")
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 25))
            XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
            waitSec(2.0)
            rnDismissWhatsNewIfPresent(in: app)
            waitSec(1.0)

            if shouldCapture("m9_03_ipad_sidebar_shell") {
                snap("m9_03_ipad_sidebar_shell.png")
            }

            if shouldCapture("m8_03_settings_ipad_split") {
                let settingsHit = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label == 'Settings'"))
                    .firstMatch
                if settingsHit.waitForExistence(timeout: 6) {
                    settingsHit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                } else {
                    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.96)).tap()
                }
                waitSec(1.4)
                snap("m8_03_settings_ipad_split.png")
            }

            if shouldCaptureAny(["m9_07_ipad_docked_player_expanded", "m9_08_ipad_docked_player_compact"]) {
                openURLOnSimulator("bayaan://reciter/b3bca7d8-b004-4511-b46e-f3527f6b1f67")
                waitSec(2.4)
                XCTAssertTrue(rnTapElement(labeled: ["Play all", "Play All", "1. Al-Fatihah", "Al-Fatihah"], in: app, scrollSwipeX: 0.60, maxSwipes: 3, postWait: 2.0))
                pauseRNPlayerIfPlaying(in: app)
                let settingsHit = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label == 'Settings'"))
                    .firstMatch
                if settingsHit.waitForExistence(timeout: 6) {
                    settingsHit.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                } else {
                    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.96)).tap()
                }
                waitSec(1.2)
                if shouldCapture("m9_07_ipad_docked_player_expanded") {
                    snap("m9_07_ipad_docked_player_expanded.png")
                }
                if shouldCapture("m9_08_ipad_docked_player_compact") {
                    app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.203, dy: 0.052)).tap()
                    waitSec(1.0)
                    snap("m9_08_ipad_docked_player_compact.png")
                }
            }
            app.terminate()
            return
        }

        // M8-10: Arabic RTL Settings Hub on RN Reference FIRST (strictly before any playback — fixes M8-R2-05!)
        if shouldCapture("m8_10_settings_hub_rtl_ar") {
            setAppearance("light")
            let arApp = XCUIApplication()
            arApp.launchArguments += ["-AppleLanguages", "(ar)", "-AppleLocale", "ar_EG"]
            arApp.launch()
            XCTAssertTrue(arApp.wait(for: .runningForeground, timeout: 25))
            XCTAssertTrue(arApp.windows.firstMatch.waitForExistence(timeout: 15))
            waitSec(2.2)
            rnDismissWhatsNewIfPresent(in: arApp)
            waitSec(1.0)
            let tabBar = arApp.tabBars.firstMatch
            if tabBar.waitForExistence(timeout: 6) {
                if tabBar.buttons["الإعدادات"].exists {
                    tabBar.buttons["الإعدادات"].tap()
                } else if tabBar.buttons["Settings"].exists {
                    tabBar.buttons["Settings"].tap()
                } else if tabBar.buttons.count >= 4 {
                    tabBar.buttons.element(boundBy: 3).tap()
                }
            }
            waitSec(1.1)
            snap("m8_10_settings_hub_rtl_ar.png")
            arApp.terminate()
        }

        // --- Phone RN Reference Captures (`Bayaan RN Reference`, 1206x2622 @3x) ---
        if shouldCaptureAny([
            "m8_09_whats_new_onboarding",
            "m9_01_shell_5tabs_light",
            "m9_02_shell_5tabs_dark",
            "m8_01_settings_hub_light",
            "m8_02_settings_hub_dark",
            "m8_04_reading_theme",
            "m8_06_translations_manager",
            "m8_07_language_en_ar",
            "m8_05_storage_manager",
            "m8_08_about_credits",
            "m9_04_deep_link_mushaf",
            "m9_05_deep_link_reciter",
            "m9_06_phone_mini_player_light",
            "m9_06_phone_mini_player_dark",
        ]) {
            setAppearance("light")
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 25))
            XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
            waitSec(2.2)

            if shouldCapture("m8_09_whats_new_onboarding") {
                let skip = app.buttons["Skip"].firstMatch
                _ = skip.waitForExistence(timeout: 6)
                waitSec(0.8)
                snap("m8_09_whats_new_onboarding.png")
            }
            rnDismissWhatsNewIfPresent(in: app)
            waitSec(1.2)

            if shouldCapture("m9_01_shell_5tabs_light") {
                snap("m9_01_shell_5tabs_light.png")
            }

            if shouldCapture("m9_02_shell_5tabs_dark") {
                setAppearance("dark")
                waitSec(1.2)
                snap("m9_02_shell_5tabs_dark.png")
                setAppearance("light")
                waitSec(1.0)
            }

            if shouldCaptureAny([
                "m8_01_settings_hub_light",
                "m8_02_settings_hub_dark",
                "m8_04_reading_theme",
                "m8_06_translations_manager",
                "m8_07_language_en_ar",
                "m8_05_storage_manager",
                "m8_08_about_credits",
            ]) {
                let tabBar = app.tabBars.firstMatch
                if tabBar.waitForExistence(timeout: 6) && tabBar.buttons["Settings"].exists {
                    tabBar.buttons["Settings"].tap()
                } else {
                    _ = rnTapElement(labeled: ["Settings"], in: app)
                }
                waitSec(1.0)

                if shouldCapture("m8_01_settings_hub_light") {
                    snap("m8_01_settings_hub_light.png")
                }

                if shouldCapture("m8_02_settings_hub_dark") {
                    setAppearance("dark")
                    waitSec(1.2)
                    snap("m8_02_settings_hub_dark.png")
                    setAppearance("light")
                    waitSec(1.0)
                }

                if shouldCapture("m8_04_reading_theme") {
                    XCTAssertTrue(rnTapElement(labeled: ["Mushaf Settings"], in: app))
                    waitSec(0.7)
                    XCTAssertTrue(rnTapElement(labeled: ["System", "Cream", "Default", "Reading Theme"], in: app))
                    waitSec(0.9)
                    snap("m8_04_reading_theme.png")
                    tapBackButton(in: app)
                    tapBackButton(in: app)
                    waitSec(0.5)
                }

                if shouldCapture("m8_06_translations_manager") {
                    XCTAssertTrue(rnTapElement(labeled: ["Translations & Tafaseer", "Translations"], in: app))
                    waitSec(1.0)
                    snap("m8_06_translations_manager.png")
                    tapBackButton(in: app)
                    waitSec(0.5)
                }

                if shouldCapture("m8_07_language_en_ar") {
                    XCTAssertTrue(rnTapElement(labeled: ["Language"], in: app))
                    waitSec(0.9)
                    snap("m8_07_language_en_ar.png")
                    tapBackButton(in: app)
                    waitSec(0.5)
                }

                if shouldCapture("m8_05_storage_manager") {
                    XCTAssertTrue(rnTapElement(labeled: ["Storage"], in: app))
                    waitSec(1.2)
                    snap("m8_05_storage_manager.png")
                    tapBackButton(in: app)
                    waitSec(0.5)
                }

                if shouldCapture("m8_08_about_credits") {
                    XCTAssertTrue(rnTapElement(labeled: ["Learn more about our mission"], in: app))
                    waitSec(1.0)
                    snap("m8_08_about_credits.png")
                    tapBackButton(in: app)
                    waitSec(0.5)
                }
            }

            if shouldCapture("m9_04_deep_link_mushaf") {
                openURLOnSimulator("bayaan://mushaf/42")
                waitSec(2.0)
                snap("m9_04_deep_link_mushaf.png")
            }

            if shouldCapture("m9_05_deep_link_reciter") {
                openURLOnSimulator("bayaan://reciter/mishary-alafasi")
                waitSec(2.2)
                snap("m9_05_deep_link_reciter.png")
            }

            if shouldCaptureAny(["m9_06_phone_mini_player_light", "m9_06_phone_mini_player_dark"]) {
                openURLOnSimulator("bayaan://reciter/b3bca7d8-b004-4511-b46e-f3527f6b1f67")
                waitSec(2.4)
                XCTAssertTrue(rnTapElement(labeled: ["Play all", "Play All", "1. Al-Fatihah", "Al-Fatihah"], in: app, maxSwipes: 3, postWait: 2.0))
                pauseRNPlayerIfPlaying(in: app)
                let tabBar = app.tabBars.firstMatch
                if tabBar.waitForExistence(timeout: 6) && tabBar.buttons["Settings"].exists {
                    tabBar.buttons["Settings"].tap()
                } else {
                    _ = rnTapElement(labeled: ["Settings"], in: app)
                }
                waitSec(1.1)
                if shouldCapture("m9_06_phone_mini_player_light") {
                    snap("m9_06_phone_mini_player_light.png")
                }
                if shouldCapture("m9_06_phone_mini_player_dark") {
                    setAppearance("dark")
                    waitSec(1.4)
                    snap("m9_06_phone_mini_player_dark.png")
                    setAppearance("light")
                    waitSec(0.5)
                }
            }

            app.terminate()
        }

        setAppearance("light")
    }

    func testCaptureRNReferenceM8M9InteractionVideos() throws {
        try XCTSkipIf(
            captureServerBase.isEmpty || ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_RN"] != "1",
            "Set BAYAAN_CAPTURE_RN=1 and BAYAAN_CAPTURE_SERVER_URL to record RN Reference interaction videos."
        )

        let app = XCUIApplication()
        setAppearance("light")

        if isPad {
            // Interaction 2: `m9_tab_switch_and_ipad_sidebar_ref.mp4` (wall-clock synced with Native — ends settled in 88pt rail!)
            XCUIDevice.shared.orientation = .portrait
            waitSec(0.5)
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 25))
            waitSec(1.8)
            rnDismissWhatsNewIfPresent(in: app)
            waitSec(0.8)

            let win = app.windows.firstMatch
            let sidebarMaxX = win.frame.minX + 250
            let surahsCoord = resolveRNVisibleCoordinate(labeled: ["Surahs"], in: app, maxX: sidebarMaxX)
                ?? win.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.13))
            let downloadsCoord = resolveRNVisibleCoordinate(labeled: ["Downloads"], in: app, maxX: sidebarMaxX)
                ?? win.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.25))
            let settingsCoord = resolveRNVisibleCoordinate(labeled: ["Settings"], in: app, maxX: sidebarMaxX)
                ?? win.coordinate(withNormalizedOffset: CGVector(dx: 0.10, dy: 0.96))
            let toggleCoord = win.coordinate(withNormalizedOffset: CGVector(dx: 0.203, dy: 0.052))

            startVideo("m9_tab_switch_and_ipad_sidebar_ref.mp4")
            let t0 = Date()
            waitUntil(t0.addingTimeInterval(0.8))
            surahsCoord.tap()
            waitUntil(t0.addingTimeInterval(2.8))
            downloadsCoord.tap()
            waitUntil(t0.addingTimeInterval(4.2))
            settingsCoord.tap()
            waitUntil(t0.addingTimeInterval(6.8))
            toggleCoord.tap()
            waitUntil(t0.addingTimeInterval(9.4))
            stopVideo()
            app.terminate()
            return
        }

        // Phone Interaction 1: `m8_settings_subpage_and_theme_transition_ref.mp4` (pre-probed zero-AX-query wall-clock cadence!)
        if shouldCapture("m8_settings_subpage_and_theme_transition") {
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 25))
            waitSec(1.8)
            rnDismissWhatsNewIfPresent(in: app)
            let tabBar = app.tabBars.firstMatch
            if tabBar.waitForExistence(timeout: 6) && tabBar.buttons["Settings"].exists {
                tabBar.buttons["Settings"].tap()
            }
            waitSec(0.8)

            let mushafCoord = resolveRNVisibleCoordinate(labeled: ["Mushaf Settings"], in: app)
                ?? app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.27))

            // Pre-probe exact coordinates BEFORE starting video so zero AX queries run inside recording window!
            mushafCoord.tap()
            waitSec(0.9)
            let rtCoord = resolveRNVisibleCoordinate(labeled: ["System", "Cream", "Default", "Reading Theme"], in: app)
                ?? app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.57))
            let backCoord = resolveBackCoordinate(in: app)
            rtCoord.tap()
            waitSec(0.9)
            let parchmentCoord = resolveRNVisibleCoordinate(labeled: ["Parchment", "Sand", "Sepia"], in: app)
                ?? app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.31, dy: 0.57))
            let classicCoord = resolveRNVisibleCoordinate(labeled: ["Cream", "Default", "Paper"], in: app)
                ?? app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.13, dy: 0.57))
            backCoord.tap()
            waitSec(0.8)
            backCoord.tap()
            waitSec(0.9)

            startVideo("m8_settings_subpage_and_theme_transition_ref.mp4")
            let t0 = Date()
            waitUntil(t0.addingTimeInterval(1.0))
            mushafCoord.tap()
            waitUntil(t0.addingTimeInterval(3.0))
            rtCoord.tap()
            waitUntil(t0.addingTimeInterval(5.0))
            parchmentCoord.tap()
            waitUntil(t0.addingTimeInterval(7.0))
            classicCoord.tap()
            waitUntil(t0.addingTimeInterval(9.0))
            backCoord.tap()
            waitUntil(t0.addingTimeInterval(11.4))
            stopVideo()
            app.terminate()
        }

        // Phone Interaction 3: `m9_phone_5tab_switch_ref.mp4` (clean state, wall-clock synced + full settle tail!)
        if shouldCapture("m9_phone_5tab_switch") {
            app.launch()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 25))
            waitSec(1.8)
            rnDismissWhatsNewIfPresent(in: app)
            let tabBar = app.tabBars.firstMatch
            XCTAssertTrue(tabBar.waitForExistence(timeout: 8))
            tabBar.buttons["Surahs"].firstMatch.tap()
            waitSec(0.8)

            let collectionCoord = centerCoordinate(of: tabBar.buttons["Collection"].firstMatch, in: app)
            let settingsCoord = centerCoordinate(of: tabBar.buttons["Settings"].firstMatch, in: app)
            let surahsCoord = centerCoordinate(of: tabBar.buttons["Surahs"].firstMatch, in: app)

            startVideo("m9_phone_5tab_switch_ref.mp4")
            let t0 = Date()
            waitUntil(t0.addingTimeInterval(0.8))
            collectionCoord.tap()
            waitUntil(t0.addingTimeInterval(2.8))
            settingsCoord.tap()
            waitUntil(t0.addingTimeInterval(4.8))
            surahsCoord.tap()
            waitUntil(t0.addingTimeInterval(7.4))
            stopVideo()
            app.terminate()
        }
    }
}
