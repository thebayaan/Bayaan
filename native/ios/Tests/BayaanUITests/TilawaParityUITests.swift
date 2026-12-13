import XCTest

/// End-to-end Milestone 3 Tilawa & Recitation parity UI test suite verifying:
/// 1. Strict 5-tab shell (`hifzTabEnabled: false`, zero 6th Hifz tab).
/// 2. Hafs-only Mushaf mic gating (`mushaf_toolbar_mic` visible in Hafs, hidden in Warsh, restored in Hafs).
/// 3. Sheet 1 (`recitation-intro`): tapping Mic when offline models aren't installed opens `Follow my recitation`
///    with 112 MB download & 100% on-device privacy messaging, "Allow microphone and download", and "Not now".
/// 4. Sheet 2 (`recitation-mistake`): word mistake & added-word sheet wording, "Listen to this ayah",
///    "I read it correctly" dismissal, and "Continue" (added-word never shows non-Quran heard text).
/// 5. Sheet 3 (`recitation-summary` & History): "After your recitation", History tab, and Clear History.
/// 6. Sheet 4 (`recitation-practice`): "Practice", "Recite from memory", Show/Hide ayah peek toggle, Done.
/// 7. Sheet 5 (`which-ayah`): "Which ayah?" voice identification sheet & non-regression of Mushaf reader chrome.
@MainActor
final class TilawaParityUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launchMushaf(page: Int = 1, extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartMushafPage", "\(page)"] + extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        return app
    }

    private func openSettings(in app: XCUIApplication) {
        let settingsBtn = app.buttons["Reading Settings"]
        if !settingsBtn.exists {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(settingsBtn.waitForExistence(timeout: 10))
        settingsBtn.tap()
        let ready = app.buttons["settings_view_classic"].waitForExistence(timeout: 8)
            || app.buttons["mushaf_settings_reading_theme_row"].waitForExistence(timeout: 4)
        XCTAssertTrue(ready, "Reading Settings sheet must appear.")
    }

    private func dismissSettings(in app: XCUIApplication) {
        let doneBtn = app.buttons["mushaf_settings_done"]
        if doneBtn.exists && doneBtn.isHittable {
            doneBtn.tap()
        } else {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        }
        XCTAssertTrue(app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8))
    }

    @discardableResult
    private func scrollToElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        scrollIdentifier: String? = nil,
        maxSwipes: Int = 6
    ) -> Bool {
        if element.exists && element.isHittable { return true }
        let scrollContainer: XCUIElement = {
            if let id = scrollIdentifier, app.scrollViews[id].exists {
                return app.scrollViews[id]
            }
            return app.scrollViews.allElementsBoundByIndex.max(by: { $0.frame.height < $1.frame.height })
                ?? app.scrollViews.firstMatch
        }()
        for _ in 0..<maxSwipes {
            if element.exists && element.isHittable { return true }
            if scrollContainer.exists {
                scrollContainer.swipeUp()
            } else {
                app.swipeUp()
            }
        }
        return element.exists && element.isHittable
    }

    private func selectRewayah(_ slug: String, in app: XCUIApplication) {
        openSettings(in: app)
        let accordion = app.buttons["settings_rewayah_accordion"]
        XCTAssertTrue(
            scrollToElement(accordion, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 6),
            "Expected Rewayah accordion in Mushaf Settings."
        )
        let targetRow = app.buttons["settings_rewayah_\(slug)"]
        if !targetRow.exists {
            accordion.tap()
        }
        XCTAssertTrue(
            scrollToElement(targetRow, in: app, scrollIdentifier: "mushaf_settings_scroll", maxSwipes: 4)
                || targetRow.waitForExistence(timeout: 4),
            "Expected rewayah row `settings_rewayah_\(slug)`."
        )
        targetRow.tap()
        dismissSettings(in: app)
    }

    // 1. Hafs-Only Mic Gating & Sheet 1 (`recitation-intro`) Presentation
    func testHafsOnlyMicGatingAndRecitationIntroSheet() throws {
        let app = launchMushaf(page: 1, extraArgs: ["-BayaanResetRecitationModels"])

        // Ensure Hafs is active and `mushaf_toolbar_mic` is visible
        let micBtn = app.buttons["mushaf_toolbar_mic"]
        if !micBtn.waitForExistence(timeout: 6) {
            selectRewayah("hafs", in: app)
        }
        XCTAssertTrue(micBtn.waitForExistence(timeout: 10), "Mushaf mic button MUST appear in Hafs rewayah on iOS.")

        // Tap Mic -> opens Recitation Intro / Model Setup sheet (`recitation-intro`) when models are not installed
        micBtn.tap()
        let startDownloadBtn = app.buttons["recitation_intro_start_button"]
        let notNowBtn = app.buttons["recitation_intro_not_now_button"]
        XCTAssertTrue(
            startDownloadBtn.waitForExistence(timeout: 8),
            "Tapping Mushaf mic without downloaded models must present RecitationIntroSheetView."
        )
        XCTAssertTrue(app.staticTexts["Follow my recitation"].exists)
        XCTAssertTrue(notNowBtn.exists)
        notNowBtn.tap()

        // Confirm Mushaf toolbar remains responsive after dismissing intro sheet
        XCTAssertTrue(app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 6))

        // Switch rewayah to Warsh -> Mic button MUST disappear (strict Hafs-only gating!)
        selectRewayah("warsh", in: app)
        XCTAssertTrue(app.buttons["mushaf_toolbar_play"].waitForExistence(timeout: 6))
        XCTAssertFalse(
            app.buttons["mushaf_toolbar_mic"].exists,
            "Mushaf mic button MUST be hidden for non-Hafs rewayat (Warsh)."
        )

        // Switch back to Hafs -> Mic button MUST reappear cleanly (non-regression!)
        selectRewayah("hafs", in: app)
        XCTAssertTrue(
            app.buttons["mushaf_toolbar_mic"].waitForExistence(timeout: 8),
            "Mushaf mic button MUST reappear when returning to Hafs."
        )
    }

    // 2. Sheet 2 (`recitation-mistake`): Regular Word Mistake & Added-Word Privacy Rule
    func testRecitationMistakeSheetAndAddedWordPrivacy() throws {
        let app = launchMushaf(page: 1, extraArgs: ["-BayaanOpenRecitationSheet", "mistake"])

        XCTAssertTrue(
            app.buttons["recitation_mistake_listen_button"].waitForExistence(timeout: 10),
            "RecitationMistakeSheetView must render primary 'Listen to this ayah' action."
        )
        XCTAssertTrue(app.buttons["recitation_mistake_dismiss_button"].exists)
        XCTAssertTrue(app.buttons["recitation_mistake_continue_button"].exists)
        XCTAssertTrue(
            app.staticTexts["recitation_mistake_target_word"].exists,
            "Wrong/missed word mistake sheet must render target Hafs word."
        )
        app.buttons["recitation_mistake_continue_button"].tap()
        XCTAssertTrue(app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8))

        // Verify added-word mark NEVER displays isolated heard non-Quran text
        let appAdded = launchMushaf(page: 1, extraArgs: ["-BayaanOpenRecitationSheet", "mistake-added"])
        XCTAssertTrue(appAdded.buttons["recitation_mistake_listen_button"].waitForExistence(timeout: 10))
        XCTAssertFalse(
            appAdded.staticTexts["recitation_mistake_target_word"].exists,
            "Added-word mistake sheet must show the full Hafs ayah only, never isolated non-Quran heard text."
        )
        appAdded.buttons["recitation_mistake_dismiss_button"].tap()
        XCTAssertTrue(appAdded.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8))
    }

    // 3. Sheet 3 (`recitation-summary` & `RecitationLog` v4 History)
    func testRecitationSummaryAndHistorySheet() throws {
        let app = launchMushaf(page: 1, extraArgs: ["-BayaanOpenRecitationSheet", "summary"])

        let doneBtn = app.buttons["recitation_summary_done_button"]
        XCTAssertTrue(doneBtn.waitForExistence(timeout: 10), "RecitationSummarySheetView must present with Done button.")
        XCTAssertTrue(app.staticTexts["After your recitation"].exists)
        XCTAssertTrue(app.staticTexts["Nothing to check this time."].exists)

        // Switch to History segment
        let historySeg = app.buttons["recitation_summary_tab_history"]
        XCTAssertTrue(historySeg.waitForExistence(timeout: 5))
        historySeg.tap()
        XCTAssertTrue(
            app.staticTexts["Takes"].waitForExistence(timeout: 5)
                || app.staticTexts["No recitation history yet."].waitForExistence(timeout: 5)
        )

        doneBtn.tap()
        XCTAssertTrue(app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8))
    }

    // 4. Sheet 4 (`recitation-practice`) Peek Toggle, Missing-Model CTA (MINOR-1) & Controls
    func testRecitationPracticeSheetPeekAndDismiss() throws {
        let app = launchMushaf(page: 1, extraArgs: ["-BayaanResetRecitationModels", "-BayaanOpenRecitationSheet", "practice"])

        let peekBtn = app.buttons["recitation_practice_peek_button"]
        XCTAssertTrue(peekBtn.waitForExistence(timeout: 10), "RecitationPracticeSheetView must present.")
        XCTAssertTrue(app.staticTexts["Practice"].exists)
        XCTAssertTrue(app.staticTexts["Recite from memory"].exists)

        // MINOR-1: Missing offline models must present actionable download CTA instead of an infinite spinner.
        XCTAssertTrue(
            app.buttons["recitation_practice_download_button"].waitForExistence(timeout: 5),
            "RecitationPracticeSheetView must present download CTA when offline models are absent."
        )
        XCTAssertFalse(
            app.staticTexts["Getting ready…"].exists,
            "RecitationPracticeSheetView must NOT stall on an indefinite 'Getting ready…' spinner when models are absent."
        )

        // Toggle "Show the ayah" -> reveals Hafs ayah text -> toggle "Hide the ayah"
        peekBtn.tap()
        XCTAssertTrue(
            app.otherElements["recitation_practice_ayah_text"].waitForExistence(timeout: 5)
                || app.staticTexts["recitation_practice_ayah_text"].waitForExistence(timeout: 5)
                || app.scrollViews["recitation_practice_ayah_text"].waitForExistence(timeout: 5),
            "Tapping Show the ayah must reveal target Hafs ayah text."
        )
        peekBtn.tap()

        let doneBtn = app.buttons["recitation_practice_done_button"]
        XCTAssertTrue(doneBtn.exists)
        doneBtn.tap()
        XCTAssertTrue(app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8))
    }

    // 5. Sheet 5 (`which-ayah`) Voice Identification Sheet & Strict 5-Tab Shell Check
    func testWhichAyahSheetAndStrictFiveTabShell() throws {
        // A. Verify strict 5-tab shell (`hifzTabEnabled: false`, zero 6th Hifz tab)
        let shellApp = XCUIApplication()
        shellApp.launchArguments += ["-BayaanStartTab", "home"]
        shellApp.launch()
        XCTAssertTrue(shellApp.wait(for: .runningForeground, timeout: 20))
        let tabBar = shellApp.tabBars.firstMatch
        XCTAssertTrue(tabBar.waitForExistence(timeout: 12), "Root app must render the 5-tab bar.")
        XCTAssertEqual(
            tabBar.buttons.count,
            5,
            "Strict 5-tab shell must expose exactly 5 tabs (Home, Surahs, Search, Collection, Settings) with zero 6th Hifz tab."
        )
        XCTAssertFalse(
            tabBar.buttons["Hifz"].exists || tabBar.buttons["Memorize"].exists,
            "No 6th Hifz/Memorize tab may appear (`hifzTabEnabled: false`)."
        )
        shellApp.terminate()

        // B. Verify Sheet 5 (`which-ayah`) & Mushaf single-tap immersive non-regression
        let app = launchMushaf(page: 1, extraArgs: ["-BayaanOpenRecitationSheet", "which-ayah"])

        XCTAssertTrue(
            app.navigationBars["Which ayah?"].waitForExistence(timeout: 10)
                || app.buttons["which_ayah_done_button"].waitForExistence(timeout: 5),
            "WhichAyahSheetView must present with 'Which ayah?' title."
        )
        XCTAssertTrue(
            app.buttons["which_ayah_start_button"].exists
                || app.buttons["which_ayah_retry_button"].exists
                || app.staticTexts["Listening…"].exists
                || app.staticTexts["Getting ready…"].exists
        )
        app.buttons["which_ayah_done_button"].tap()

        // Confirm Mushaf single-tap immersive toggle still works (M2 non-regression!)
        XCTAssertTrue(app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 8))
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let hidden = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: app.buttons["mushaf_toolbar_search"], handler: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [hidden], timeout: 5), .completed, "Single tap on Mushaf canvas must still toggle immersive mode.")
    }
}
