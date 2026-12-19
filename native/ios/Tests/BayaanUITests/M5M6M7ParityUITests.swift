import CoreGraphics
import Foundation
import UIKit
import XCTest

/// Automated end-to-end UI parity suite for Milestones 5 (Surahs / Search / Reciters / Profiles),
/// 6 (Home 12 Shelves / Adhkar Bento / Reader / Tasbeeh), and 7 (Collection / Downloads / Uploads /
/// Inline Share Card Studio) on both `Bayaan iPhone 17 Pro` and `Bayaan iPad Pro`.
///
/// Also hosts the deterministic visual-capture entrypoint (`testCaptureM5M6M7VisualScreenshots`)
/// which runs when `BAYAAN_CAPTURE_SERVER_URL` is configured by the host visual diff driver.
@MainActor
final class M5M6M7ParityUITests: XCTestCase {
    private var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    private var captureOutDir: String {
        ProcessInfo.processInfo.environment["BAYAAN_CAPTURE_OUT_DIR"]
            ?? FileManager.default.temporaryDirectory
                .appendingPathComponent("bayaan_m5m6m7_captures", isDirectory: true)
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

    private func launchTab(_ tab: String, theme: String = "default", extraArgs: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartTab", tab, "-BayaanTheme", theme] + extraArgs
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        waitSec(1.2)
        return app
    }

    private func launchMushaf(page: Int = 2, theme: String = "default") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanStartMushafPage", "\(page)", "-BayaanTheme", theme]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        _ = app.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 12)
        let spinner = app.activityIndicators.firstMatch
        if spinner.exists {
            let gone = expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: spinner, handler: nil)
            _ = XCTWaiter.wait(for: [gone], timeout: 6)
        }
        waitSec(0.8)
        return app
    }

    @discardableResult
    private func scrollToElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 10
    ) -> Bool {
        let win = app.windows.firstMatch
        let safeBottom = win.frame.height - 130
        let isSafelyHittable: () -> Bool = {
            element.exists && element.isHittable && element.frame.minY > 80 && element.frame.maxY < safeBottom
        }
        if isSafelyHittable() { return true }
        for _ in 0..<maxSwipes {
            if isSafelyHittable() { return true }
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.72))
                .press(forDuration: 0.05, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.28)))
            waitSec(0.5)
        }
        return element.exists && element.isHittable
    }

    private func tapBackButton(in app: XCUIApplication) {
        let navBack = app.navigationBars.buttons.element(boundBy: 0)
        if navBack.exists && navBack.isHittable {
            navBack.tap()
            waitSec(0.5)
            return
        }
        let backLabel = app.buttons["Back"].firstMatch
        if backLabel.exists && backLabel.isHittable {
            backLabel.tap()
            waitSec(0.5)
        }
    }

    private func findSearchField(in app: XCUIApplication) -> XCUIElement {
        let sf = app.searchFields.firstMatch
        if sf.waitForExistence(timeout: 6) {
            return sf
        }
        return app.textFields.firstMatch
    }

    private func openVerse22ShareCard(in app: XCUIApplication) {
        let win = app.windows.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.495)).press(forDuration: 0.65)
        waitSec(0.9)

        let hubOpen = app.descendants(matching: .any)["verse_actions_hub"].waitForExistence(timeout: 4)
            || app.buttons["Share"].firstMatch.exists
        if !hubOpen {
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.446)).press(forDuration: 0.65)
            _ = app.buttons["Share"].firstMatch.waitForExistence(timeout: 6)
            waitSec(0.6)
        }

        let shareBtn = app.buttons["Share"].firstMatch
        if !shareBtn.isHittable {
            _ = scrollToElement(shareBtn, in: app, maxSwipes: 3)
        }
        XCTAssertTrue(shareBtn.waitForExistence(timeout: 8), "VerseActionsSheet must expose Share action")
        shareBtn.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["inline_share_card_studio"].waitForExistence(timeout: 10),
            "Tapping Share in VerseActionsSheet must open InlineShareCardStudioView"
        )
        _ = app.images["share_card_preview_image"].waitForExistence(timeout: 8)
            || app.descendants(matching: .any)["share_card_preview"].waitForExistence(timeout: 4)
        waitSec(0.8)
    }

    // MARK: - Host Capture Server Bridge (Used Only When BAYAAN_CAPTURE_SERVER_URL Is Set)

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

    // MARK: - 1. M5: Surahs 3-Way Sort + Universal Search + Browse Reciters + Reciter Profile

    func testM5SurahsSortSearchRecitersBrowseAndProfile() throws {
        // 1A. Surahs Tab: 3-way sort (Asc / Desc / Revelation), Card/List toggle, NO extraneous Juz pill (M5-01).
        var app = launchTab("surahs", theme: "default")
        XCTAssertTrue(
            app.descendants(matching: .any)["surahs_screen"].waitForExistence(timeout: 12),
            "Surahs tab must render surahs_screen"
        )
        let ascBtn = app.buttons["surahs_sort_asc"]
        let descBtn = app.buttons["surahs_sort_desc"]
        let revBtn = app.buttons["surahs_sort_revelation"]
        XCTAssertTrue(ascBtn.waitForExistence(timeout: 8), "Asc sort pill must exist")
        XCTAssertTrue(descBtn.exists, "Desc sort pill must exist")
        XCTAssertTrue(revBtn.exists, "Revelation sort pill must exist")
        XCTAssertFalse(
            app.buttons["surahs_juz_picker_button"].exists,
            "Surahs optionsBar must NOT render an extraneous Juz pill (M5-01)"
        )

        // Verify Asc -> Desc (114 An-Nas first) -> Revelation (96 Al-Alaq first) -> Asc (1 Al-Fatihah first).
        XCTAssertTrue(
            app.descendants(matching: .any)["surah_card_1"].waitForExistence(timeout: 6),
            "Asc order must show Surah 1 (Al-Fatihah) at top"
        )
        descBtn.tap()
        waitSec(0.6)
        XCTAssertTrue(
            app.descendants(matching: .any)["surah_card_114"].waitForExistence(timeout: 6),
            "Desc order must show Surah 114 (An-Nas) at top"
        )
        revBtn.tap()
        waitSec(0.6)
        XCTAssertTrue(
            app.descendants(matching: .any)["surah_card_96"].waitForExistence(timeout: 6),
            "Revelation order must show Surah 96 (Al-Alaq) at top"
        )
        ascBtn.tap()
        waitSec(0.5)

        let toggleBtn = app.buttons["surahs_view_mode_toggle"]
        if toggleBtn.waitForExistence(timeout: 5) && toggleBtn.isHittable {
            toggleBtn.tap()
            waitSec(0.4)
            toggleBtn.tap()
            waitSec(0.4)
        }

        // 1B. Search Tab: Idle state + live query results (NO forbidden blue quick-jump banner M5-08).
        app.terminate()
        app = launchTab("search", theme: "default")
        XCTAssertTrue(
            app.descendants(matching: .any)["search_screen"].waitForExistence(timeout: 12),
            "Search tab must render search_screen"
        )
        let searchField = findSearchField(in: app)
        XCTAssertTrue(searchField.waitForExistence(timeout: 8), "Search field must exist")
        searchField.tap()
        waitSec(0.5)
        searchField.typeText("fatiha")
        waitSec(1.2)
        XCTAssertTrue(
            app.descendants(matching: .any)["search_results_list"].waitForExistence(timeout: 8)
                || app.descendants(matching: .any)["tablet_search_results"].waitForExistence(timeout: 4),
            "Typing 'fatiha' must populate Search results"
        )

        // 1C. Browse All Reciters (224+): Inline search bar, canonical Qira'at chips, Reciter Profile 3-way sort.
        app.terminate()
        app = launchTab("home", theme: "default")
        let browseHero = app.buttons["home_browse_all_hero"]
        XCTAssertTrue(browseHero.waitForExistence(timeout: 12), "Home must render Browse All Reciters hero")
        browseHero.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["browse_reciters_screen"].waitForExistence(timeout: 12),
            "Tapping Browse All Reciters hero must push BrowseAllRecitersView"
        )
        XCTAssertTrue(
            app.textFields["browse_reciters_search_field"].waitForExistence(timeout: 6)
                || app.descendants(matching: .any)["browse_reciters_search_field"].waitForExistence(timeout: 4),
            "Browse All Reciters must display inline 'Search reciters...' field (M5-11)"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["browse_reciters_qiraat_bar"].waitForExistence(timeout: 8)
                || app.buttons["browse_reciters_filter_button"].waitForExistence(timeout: 4),
            "Browse All Reciters must expose Qira'at filter bar or Filter button"
        )

        // Exercise canonical Qira'at teacher -> student filtering (Nafi' -> Warsh -> All) unconditionally (M5 m2).
        let nafiChip = app.buttons["browse_reciters_chip_teacher_nafi"]
        XCTAssertTrue(
            nafiChip.waitForExistence(timeout: 8),
            "Browse All Reciters Qira'at bar must expose Nafi' teacher chip (browse_reciters_chip_teacher_nafi)"
        )
        nafiChip.tap()
        waitSec(0.5)
        let warshChip = app.buttons["browse_reciters_chip_student_warsh"]
        XCTAssertTrue(
            warshChip.waitForExistence(timeout: 6),
            "Selecting Nafi' must reveal Warsh student chip (browse_reciters_chip_student_warsh)"
        )
        warshChip.tap()
        waitSec(0.5)
        let allChip = app.buttons["browse_reciters_chip_all"]
        XCTAssertTrue(
            allChip.waitForExistence(timeout: 6),
            "Qira'at bar must expose All reset chip (browse_reciters_chip_all)"
        )
        allChip.tap()
        waitSec(0.5)

        let firstReciterCard = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'browse_reciter_card_'")).firstMatch
        XCTAssertTrue(firstReciterCard.waitForExistence(timeout: 10), "Browse All Reciters must list reciters")
        firstReciterCard.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["reciter_detail_screen"].waitForExistence(timeout: 12),
            "Tapping a reciter must push ReciterDetailView"
        )
        XCTAssertTrue(app.buttons["reciter_play_all_button"].waitForExistence(timeout: 8))
        XCTAssertTrue(app.buttons["reciter_shuffle_button"].exists)
        XCTAssertTrue(app.buttons["reciter_favorite_button"].exists)
        XCTAssertTrue(app.buttons["reciter_search_button"].exists, "ReciterDetailView top-right nav bar must expose Search button (M5-15)")

        // Verify ReciterDetailView 3-way sort (Asc / Desc / Rev) with explicit row-order assertions (M5 B1 & m2).
        let recDesc = app.buttons["reciter_sort_desc"]
        let recRev = app.buttons["reciter_sort_revelation"]
        let recAsc = app.buttons["reciter_sort_asc"]
        XCTAssertTrue(recDesc.waitForExistence(timeout: 8), "ReciterDetailView must expose Desc sort pill")
        XCTAssertTrue(recRev.exists, "ReciterDetailView must expose Revelation sort pill")
        XCTAssertTrue(recAsc.exists, "ReciterDetailView must expose Asc sort pill")

        XCTAssertTrue(
            app.descendants(matching: .any)["reciter_surah_row_1"].waitForExistence(timeout: 6),
            "Asc order on Abdelaziz sheim must show Surah 1 (Al-Fatihah) at top"
        )
        recDesc.tap()
        waitSec(0.6)
        XCTAssertTrue(
            app.descendants(matching: .any)["reciter_surah_row_112"].waitForExistence(timeout: 6),
            "Desc order on Abdelaziz sheim must bring Surah 112 (Al-Ikhlas) to top"
        )
        recRev.tap()
        waitSec(0.6)
        XCTAssertTrue(
            app.descendants(matching: .any)["reciter_surah_row_87"].waitForExistence(timeout: 6),
            "Revelation order on Abdelaziz sheim must bring Surah 87 (Al-A'la, 2nd revealed after 1) into top view"
        )
        recAsc.tap()
        waitSec(0.5)
        XCTAssertTrue(
            app.descendants(matching: .any)["reciter_surah_row_1"].waitForExistence(timeout: 6),
            "Returning to Asc order must restore Surah 1 (Al-Fatihah) at top"
        )

        // 1D. Legacy merge slug (`yaser-salamah` -> `yasser-salamah`) + `?t=45` deep link (M5 B2) + 114-surah sort check.
        app.terminate()
        let deepLinkApp = XCUIApplication()
        deepLinkApp.launchArguments += ["-BayaanOpenURL", "bayaan://reciter/yaser-salamah/1?t=45", "-BayaanTheme", "default"]
        deepLinkApp.launch()
        XCTAssertTrue(deepLinkApp.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(
            deepLinkApp.descendants(matching: .any)["reciter_detail_screen"].waitForExistence(timeout: 14),
            "Legacy merged slug yaser-salamah deep link must open ReciterDetailView"
        )
        XCTAssertFalse(
            deepLinkApp.descendants(matching: .any)["reciter_not_found_view"].exists,
            "Legacy merged slug yaser-salamah must resolve to canonical Yasser Salamah, not not-found"
        )
        XCTAssertTrue(
            deepLinkApp.buttons["reciter_play_all_button"].waitForExistence(timeout: 8),
            "Resolved Yasser Salamah profile must expose Play All"
        )
        let dlDesc = deepLinkApp.buttons["reciter_sort_desc"]
        let dlRev = deepLinkApp.buttons["reciter_sort_revelation"]
        let dlAsc = deepLinkApp.buttons["reciter_sort_asc"]
        XCTAssertTrue(dlDesc.waitForExistence(timeout: 8))
        dlDesc.tap()
        waitSec(0.6)
        XCTAssertTrue(
            deepLinkApp.descendants(matching: .any)["reciter_surah_row_114"].waitForExistence(timeout: 6),
            "Desc order on 114-surah reciter Yasser Salamah must put Surah 114 (An-Nas) at top"
        )
        dlRev.tap()
        waitSec(0.6)
        XCTAssertTrue(
            deepLinkApp.descendants(matching: .any)["reciter_surah_row_96"].waitForExistence(timeout: 6),
            "Revelation order on 114-surah reciter Yasser Salamah must put Surah 96 (Al-Alaq) at top"
        )
        dlAsc.tap()
        waitSec(0.5)
    }

    // MARK: - 2. M6: Home 12 Shelves + Adhkar Bento + Category Detail + Reader + Tasbeeh

    func testM6HomeTwelveShelvesAdhkarBentoReaderAndTasbeeh() throws {
        let app = launchTab("home", theme: "default")
        XCTAssertTrue(
            app.descendants(matching: .any)["home_scroll_view"].waitForExistence(timeout: 12),
            "Home tab must render home_scroll_view"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["home_hero_section"].waitForExistence(timeout: 10),
            "Home must render Hero section"
        )
        XCTAssertTrue(
            app.buttons["home_random_recitation_hero"].waitForExistence(timeout: 8),
            "Home must render Random Recitation hero"
        )

        // Verify authentic branding.js shelves (zero Khatmah / Reminders / Onboarding banners).
        waitSec(1.0)
        XCTAssertFalse(app.descendants(matching: .any)["home_shelf_khatmah"].exists)
        let adhkarSeeMore = app.buttons["home_shelf_adhkar_see_more"]
        XCTAssertTrue(
            scrollToElement(adhkarSeeMore, in: app, maxSwipes: 8),
            "Home must expose Adhkar shelf with 'See More' navigation"
        )
        waitSec(0.4)
        adhkarSeeMore.tap()

        // Adhkar Bento Hub (29 super-categories: 13 Main + 16 Other).
        XCTAssertTrue(
            app.descendants(matching: .any)["adhkar_hub_scroll"].waitForExistence(timeout: 10),
            "Tapping Adhkar 'See More' must push Adhkar Bento Hub"
        )
        let morningCard = app.buttons["adhkar_bento_card_morning-adhkar"]
        XCTAssertTrue(morningCard.waitForExistence(timeout: 8), "Adhkar Hub must render Morning Adhkar card")
        morningCard.tap()

        // Category Detail -> Dhikr Reader Pager -> Tasbeeh Counter.
        XCTAssertTrue(
            app.descendants(matching: .any)["adhkar_category_detail_morning-adhkar"].waitForExistence(timeout: 10),
            "Tapping Morning Adhkar must push category detail"
        )
        XCTAssertTrue(app.buttons["adhkar_play_all_button"].waitForExistence(timeout: 8))

        let dhikr76 = app.buttons["dhikr_list_item_76"]
        if !dhikr76.waitForExistence(timeout: 6) {
            _ = scrollToElement(dhikr76, in: app, maxSwipes: 3)
        }
        let targetDhikr = dhikr76.exists
            ? dhikr76
            : app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'dhikr_list_item_'")).firstMatch
        XCTAssertTrue(targetDhikr.waitForExistence(timeout: 8), "Morning Adhkar must display dhikr cards")
        targetDhikr.tap()

        XCTAssertTrue(
            app.descendants(matching: .any)["dhikr_reader_pager"].waitForExistence(timeout: 10),
            "Tapping a dhikr card must push DhikrReaderPagerScreen"
        )
        XCTAssertTrue(app.descendants(matching: .any)["dhikr_audio_controls"].waitForExistence(timeout: 8))

        // Open concentric TasbeehCounterView, increment, and reset cleanly.
        let repeatBadge = app.buttons["dhikr_reader_repeat_badge"]
        if !repeatBadge.isHittable {
            _ = scrollToElement(repeatBadge, in: app, maxSwipes: 3)
        }
        XCTAssertTrue(repeatBadge.waitForExistence(timeout: 8), "Reader must expose repeat/tasbeeh toggle badge")
        repeatBadge.tap()
        waitSec(0.5)

        let tapArea = app.buttons["tasbeeh_counter_tap_area"]
        if !tapArea.isHittable {
            _ = scrollToElement(tapArea, in: app, maxSwipes: 3)
        }
        XCTAssertTrue(tapArea.waitForExistence(timeout: 8), "TasbeehCounterView must present tap circle")
        tapArea.tap()
        waitSec(0.25)
        tapArea.tap()
        waitSec(0.25)

        let resetBtn = app.buttons["tasbeeh_counter_reset_button"]
        if resetBtn.waitForExistence(timeout: 4) && resetBtn.isHittable {
            resetBtn.tap()
            waitSec(0.3)
        }
    }

    // MARK: - 3. M7: Collection Hub + Downloads (Zero Storage Bar) + Uploads + Share Card Studio

    func testM7CollectionDownloadsUploadsAndShareCardStudio() throws {
        var app = launchTab("collection", theme: "default")

        // Verify iPad TabletCollectionHome vs iPhone Collection Hub + all 7 ordered categories (zero Highlights).
        if isPad {
            XCTAssertTrue(
                app.buttons["collection_tablet_add_button"].waitForExistence(timeout: 12),
                "iPad Collection tab must render TabletCollectionHomeView with tablet '+' button"
            )
            XCTAssertTrue(app.buttons["bayaan_sidebar_toggle"].waitForExistence(timeout: 6), "iPad sidebar must expose collapse toggle (M7-11)")
            XCTAssertTrue(app.buttons["bayaan_tab_adhkar"].exists, "iPad sidebar must expose Adhkar top item")
            for section in ["loved", "downloads", "bookmarks", "notes", "playlists", "reciters", "uploads"] {
                XCTAssertTrue(
                    app.buttons["bayaan_sidebar_section_\(section)"].exists,
                    "iPad labelled sidebar must expose direct COLLECTION section '\(section)' (M7 M6/M7-11)"
                )
            }
        } else {
            XCTAssertTrue(
                app.descendants(matching: .any)["collection_root_screen"].waitForExistence(timeout: 12),
                "iPhone Collection tab must render CollectionView"
            )
            XCTAssertTrue(app.buttons["collection_add_button"].waitForExistence(timeout: 6))
        }

        for cat in ["playlists", "reciters", "downloads", "loved", "bookmarks", "notes", "uploads"] {
            XCTAssertTrue(
                app.buttons["collection_category_\(cat)"].waitForExistence(timeout: 6),
                "Collection Hub must expose category '\(cat)'"
            )
        }
        XCTAssertFalse(
            app.buttons["collection_category_highlights"].exists,
            "Collection Hub must strictly have ZERO Highlights category"
        )

        // Downloads screen (strictly zero storage bar).
        app.buttons["collection_category_downloads"].tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_downloads_screen"].waitForExistence(timeout: 10),
            "Tapping Downloads must push CollectionDownloadsView"
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["downloads_storage_bar"].exists,
            "Downloads view must strictly have ZERO storage bar"
        )
        tapBackButton(in: app)

        // Uploads screen.
        let uploadsBtn = app.buttons["collection_category_uploads"]
        XCTAssertTrue(uploadsBtn.waitForExistence(timeout: 8))
        uploadsBtn.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_uploads_screen"].waitForExistence(timeout: 10),
            "Tapping Uploads must push UploadsView"
        )
        tapBackButton(in: app)

        // Flat Bookmarks screen (zero folders).
        let bookmarksBtn = app.buttons["collection_category_bookmarks"]
        XCTAssertTrue(bookmarksBtn.waitForExistence(timeout: 8))
        bookmarksBtn.tap()
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_bookmarks_screen"].waitForExistence(timeout: 10),
            "Tapping Bookmarks must push CollectionBookmarksView"
        )

        // Inline 2-Theme Dynamic-Height Share Card Studio from Mushaf Verse 2:2.
        app.terminate()
        app = launchMushaf(page: 2, theme: "default")
        openVerse22ShareCard(in: app)
        XCTAssertTrue(app.buttons["share_as_image_button"].waitForExistence(timeout: 6))
        XCTAssertTrue(app.buttons["share_as_text_button"].exists)
        XCTAssertTrue(app.buttons["share_link_button"].exists)
    }

    // MARK: - 4. Deterministic Visual Capture Harness (Skipped Unless BAYAAN_CAPTURE_SERVER_URL Is Set)

    func testCaptureM5M6M7VisualScreenshots() throws {
        try XCTSkipIf(
            captureServerBase.isEmpty,
            "Set BAYAAN_CAPTURE_SERVER_URL (and BAYAAN_CAPTURE_OUT_DIR) to run M5/M6/M7 visual captures."
        )

        if isPad {
            // iPad Capture: m7_06_ipad_collection
            setAppearance("light")
            let app = launchTab("collection", theme: "default")
            XCTAssertTrue(app.buttons["collection_tablet_add_button"].waitForExistence(timeout: 12))
            waitSec(1.0)
            snap("m7_06_ipad_collection.png")
            return
        }

        // --- M5 Captures (Phone) ---
        var app: XCUIApplication?

        if shouldCapture("m5_01_surahs_light") {
            setAppearance("light")
            let launched = launchTab("surahs", theme: "default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["surahs_screen"].waitForExistence(timeout: 12))
            if launched.buttons["surahs_sort_asc"].waitForExistence(timeout: 5) {
                launched.buttons["surahs_sort_asc"].tap()
                waitSec(0.5)
            }
            waitSec(0.8)
            snap("m5_01_surahs_light.png")
        }

        if shouldCapture("m5_02_surahs_dark") {
            app?.terminate()
            setAppearance("dark")
            let launched = launchTab("surahs", theme: "dark-default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["surahs_screen"].waitForExistence(timeout: 12))
            waitSec(0.9)
            snap("m5_02_surahs_dark.png")
        }

        if shouldCaptureAny(["m5_03_search_idle", "m5_04_search_results"]) {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("search", theme: "default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["search_screen"].waitForExistence(timeout: 12))
            let searchField = findSearchField(in: launched)
            XCTAssertTrue(searchField.waitForExistence(timeout: 8))
            searchField.tap()
            waitSec(0.9)
            if shouldCapture("m5_03_search_idle") {
                snap("m5_03_search_idle.png")
            }

            if shouldCapture("m5_04_search_results") {
                searchField.typeText("fatiha")
                _ = launched.descendants(matching: .any)["search_results_list"].waitForExistence(timeout: 8)
                waitSec(1.0)
                snap("m5_04_search_results.png")
            }
        }

        if shouldCaptureAny(["m5_05_reciters_browse", "m5_06_reciter_profile"]) {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("home", theme: "default")
            app = launched
            let browseHero = launched.buttons["home_browse_all_hero"]
            XCTAssertTrue(browseHero.waitForExistence(timeout: 12))
            browseHero.tap()
            XCTAssertTrue(launched.descendants(matching: .any)["browse_reciters_screen"].waitForExistence(timeout: 12))
            waitSec(1.2)
            if shouldCapture("m5_05_reciters_browse") {
                snap("m5_05_reciters_browse.png")
            }

            if shouldCapture("m5_06_reciter_profile") {
                // Tap first alphabetical reciter (`Abdelaziz sheim`) matching `ref_captures/m5_06_reciter_profile.png`
                let profileTarget = launched.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'browse_reciter_card_'")).firstMatch
                XCTAssertTrue(profileTarget.waitForExistence(timeout: 8))
                profileTarget.tap()
                XCTAssertTrue(launched.descendants(matching: .any)["reciter_detail_screen"].waitForExistence(timeout: 12))
                waitSec(1.0)
                snap("m5_06_reciter_profile.png")
            }
        }

        // --- M6 Captures (Phone) ---
        if shouldCapture("m6_01_home_light") {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("home", theme: "default", extraArgs: ["-BayaanHomeSeed", "4"])
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["home_scroll_view"].waitForExistence(timeout: 12))
            waitSec(1.4)
            snap("m6_01_home_light.png")
        }

        if shouldCapture("m6_02_home_dark") {
            app?.terminate()
            setAppearance("dark")
            let launched = launchTab("home", theme: "dark-default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["home_scroll_view"].waitForExistence(timeout: 12))
            waitSec(1.4)
            snap("m6_02_home_dark.png")
        }

        if shouldCaptureAny(["m6_03_adhkar_hub_light", "m6_05_adhkar_reader", "m6_06_tasbeeh_counter"]) {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("adhkar", theme: "default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["adhkar_hub_scroll"].waitForExistence(timeout: 12))
            waitSec(1.0)
            if shouldCapture("m6_03_adhkar_hub_light") {
                snap("m6_03_adhkar_hub_light.png")
            }

            if shouldCaptureAny(["m6_05_adhkar_reader", "m6_06_tasbeeh_counter"]) {
                // Open Morning Adhkar -> Dhikr Reader & Tasbeeh Counter
                let morningCard = launched.buttons["adhkar_bento_card_morning-adhkar"]
                XCTAssertTrue(morningCard.waitForExistence(timeout: 8))
                morningCard.tap()
                XCTAssertTrue(launched.descendants(matching: .any)["adhkar_category_detail_morning-adhkar"].waitForExistence(timeout: 10))
                let dhikr76 = launched.buttons["dhikr_list_item_76"]
                if !dhikr76.waitForExistence(timeout: 6) {
                    _ = scrollToElement(dhikr76, in: launched, maxSwipes: 3)
                }
                let chosenDhikr = dhikr76.exists
                    ? dhikr76
                    : launched.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'dhikr_list_item_'")).firstMatch
                XCTAssertTrue(chosenDhikr.waitForExistence(timeout: 8))
                chosenDhikr.tap()
                XCTAssertTrue(launched.descendants(matching: .any)["dhikr_reader_pager"].waitForExistence(timeout: 10))
                waitSec(0.9)
                if shouldCapture("m6_05_adhkar_reader") {
                    snap("m6_05_adhkar_reader.png")
                }

                if shouldCapture("m6_06_tasbeeh_counter") {
                    let repeatBadge = launched.buttons["dhikr_reader_repeat_badge"]
                    if !repeatBadge.isHittable {
                        _ = scrollToElement(repeatBadge, in: launched, maxSwipes: 3)
                    }
                    if repeatBadge.waitForExistence(timeout: 6) {
                        repeatBadge.tap()
                        waitSec(0.6)
                    }
                    let tapArea = launched.buttons["tasbeeh_counter_tap_area"]
                    if tapArea.waitForExistence(timeout: 6) {
                        if !tapArea.isHittable {
                            _ = scrollToElement(tapArea, in: launched, maxSwipes: 3)
                        }
                        tapArea.tap()
                        waitSec(0.5)
                    }
                    snap("m6_06_tasbeeh_counter.png")
                }
            }
        }

        if shouldCapture("m6_04_adhkar_hub_dark") {
            app?.terminate()
            setAppearance("dark")
            let launched = launchTab("adhkar", theme: "dark-default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["adhkar_hub_scroll"].waitForExistence(timeout: 12))
            waitSec(1.0)
            snap("m6_04_adhkar_hub_dark.png")
        }

        // --- M7 Captures (Phone) ---
        if shouldCaptureAny(["m7_01_collection_light", "m7_03_downloads_view", "m7_04_uploads_view"]) {
            app?.terminate()
            setAppearance("light")
            let launched = launchTab("collection", theme: "default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["collection_root_screen"].waitForExistence(timeout: 12))
            waitSec(0.9)
            if shouldCapture("m7_01_collection_light") {
                snap("m7_01_collection_light.png")
            }

            if shouldCapture("m7_03_downloads_view") {
                launched.buttons["collection_category_downloads"].tap()
                XCTAssertTrue(launched.descendants(matching: .any)["collection_downloads_screen"].waitForExistence(timeout: 10))
                waitSec(0.8)
                snap("m7_03_downloads_view.png")
                tapBackButton(in: launched)
            }

            if shouldCapture("m7_04_uploads_view") {
                XCTAssertTrue(launched.buttons["collection_category_uploads"].waitForExistence(timeout: 8))
                launched.buttons["collection_category_uploads"].tap()
                XCTAssertTrue(launched.descendants(matching: .any)["collection_uploads_screen"].waitForExistence(timeout: 10))
                waitSec(0.8)
                snap("m7_04_uploads_view.png")
            }
        }

        if shouldCapture("m7_02_collection_dark") {
            app?.terminate()
            setAppearance("dark")
            let launched = launchTab("collection", theme: "dark-default")
            app = launched
            XCTAssertTrue(launched.descendants(matching: .any)["collection_root_screen"].waitForExistence(timeout: 12))
            waitSec(0.9)
            snap("m7_02_collection_dark.png")
        }

        if shouldCapture("m7_05_share_card_light") {
            app?.terminate()
            setAppearance("light")
            let launched = launchMushaf(page: 2, theme: "default")
            app = launched
            openVerse22ShareCard(in: launched)
            snap("m7_05_share_card_light.png")
        }
    }
}
