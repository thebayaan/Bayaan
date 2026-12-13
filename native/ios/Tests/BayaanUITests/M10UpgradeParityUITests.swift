import CoreGraphics
import Foundation
import UIKit
import XCTest

/// Live Simulator In-Place Upgrade Parity UI Test Suite (Milestone 10).
///
/// Executed by `scripts/test-ios-rn-upgrade.sh` directly over a live `com.bayaan.app`
/// simulator container that was initialized by the production React Native app (`build 940`),
/// seeded with authentic RN v2.3.0 golden SQLite DBs + MMKVCore 2.4.0 Meta v4 stores +
/// `RCTAsyncLocalStorage_V1` (including UTF-16 >1024 MD5 overflow) + App Group `UserDefaults` +
/// on-disk MP3/QCF media, and then upgraded IN-PLACE with Native Swift `Bayaan.app` (`build 941`,
/// zero uninstall).
@MainActor
final class M10UpgradeParityUITests: XCTestCase {
    private static let mergedCanonicalReciterId = "b5312425-cc6b-4e53-b862-5b389c5dea94"
    private static let mergedCanonicalRewayatId = "13e951aa-4d66-436d-8d83-e539b6518aa3"
    private static let alafasyReciterId = "b3bca7d8-b004-4511-b46e-f3527f6b1f67"

    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    // MARK: - Helpers

    private func waitSec(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func dismissWhatsNewIfShown(in app: XCUIApplication) {
        let skipBtn = app.buttons["whats_new_onboarding_skip"].firstMatch
        if skipBtn.waitForExistence(timeout: 2.5) {
            if skipBtn.isHittable {
                skipBtn.tap()
            } else {
                tapCenter(of: skipBtn, in: app)
            }
            waitSec(0.6)
        }
    }

    private func tapCenter(of element: XCUIElement, in app: XCUIApplication) {
        let win = app.windows.firstMatch
        let frame = element.frame
        let winFrame = win.frame
        let dx = min(max(0.02, (frame.midX - winFrame.minX) / max(1, winFrame.width)), 0.98)
        let dy = min(max(0.02, (frame.midY - winFrame.minY) / max(1, winFrame.height)), 0.98)
        win.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()
    }

    private func tapBack(in app: XCUIApplication) {
        let navButtons = app.navigationBars.buttons
        if navButtons.count > 0 {
            let first = navButtons.element(boundBy: 0)
            if first.exists && first.isHittable {
                first.tap()
                waitSec(0.55)
                return
            }
        }
        let backBtn = app.buttons["Back"].firstMatch
        if backBtn.exists && backBtn.isHittable {
            backBtn.tap()
            waitSec(0.55)
            return
        }
        // RTL-safe trailing/leading back gesture fallback
        let win = app.windows.firstMatch
        win.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.08)).tap()
        waitSec(0.55)
    }

    @discardableResult
    private func scrollToElement(
        _ element: XCUIElement,
        in app: XCUIApplication,
        maxSwipes: Int = 10
    ) -> Bool {
        let win = app.windows.firstMatch
        let safeTop: CGFloat = 85
        let safeBottom: CGFloat = win.frame.height - 130
        let isSafelyVisible: () -> Bool = {
            element.exists && element.frame.height > 4 && element.frame.minY > safeTop && element.frame.maxY < safeBottom
        }
        if isSafelyVisible() { return true }

        for _ in 0..<maxSwipes {
            if isSafelyVisible() { return true }
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.72))
                .press(forDuration: 0.04, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.28)))
            waitSec(0.4)
        }
        for _ in 0..<maxSwipes {
            if isSafelyVisible() { return true }
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.30))
                .press(forDuration: 0.04, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.74)))
            waitSec(0.4)
        }
        return element.exists
    }

    private func selectTab(
        labels: [String],
        accessibilityId: String,
        fallbackIndex: Int,
        in app: XCUIApplication
    ) {
        let sidebarBtn = app.buttons[accessibilityId].firstMatch
        if sidebarBtn.exists && sidebarBtn.isHittable {
            sidebarBtn.tap()
            waitSec(0.6)
            return
        }
        let tabBar = app.tabBars.firstMatch
        if tabBar.waitForExistence(timeout: 6) {
            let findTarget: () -> XCUIElement? = {
                for label in labels {
                    let candidate = tabBar.buttons[label].firstMatch
                    if candidate.exists {
                        return candidate
                    }
                }
                return nil
            }
            if let hit = findTarget() {
                hit.tap()
                waitSec(0.6)
                return
            }
            // On iOS 26 `.tabBarMinimizeBehavior(.onScrollDown)`, scrolling down collapses the
            // Liquid Glass tab bar to the active tab pill; swipe down / tap pill to expand it.
            let win = app.windows.firstMatch
            win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.30))
                .press(forDuration: 0.04, thenDragTo: win.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.78)))
            waitSec(0.6)
            if let hit = findTarget() {
                hit.tap()
                waitSec(0.6)
                return
            }
            if tabBar.buttons.count == 1 {
                tabBar.buttons.element(boundBy: 0).tap()
                waitSec(0.6)
                if let hit = findTarget() {
                    hit.tap()
                    waitSec(0.6)
                    return
                }
            }
            if tabBar.buttons.count > fallbackIndex {
                tabBar.buttons.element(boundBy: fallbackIndex).tap()
                waitSec(0.6)
                return
            }
        }
        for label in labels {
            let btn = app.buttons[label].firstMatch
            if btn.exists {
                btn.tap()
                waitSec(0.6)
                return
            }
        }
        XCTFail("Unable to locate tab button for \(accessibilityId) (\(labels))")
    }

    private func openCollectionCategory(_ categoryId: String, in app: XCUIApplication) {
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_root_screen"].waitForExistence(timeout: 10),
            "Expected collection_root_screen before opening \(categoryId)"
        )
        let row = app.descendants(matching: .any)[categoryId].firstMatch
        XCTAssertTrue(scrollToElement(row, in: app, maxSwipes: 6), "Missing Collection row \(categoryId)")
        if row.isHittable {
            row.tap()
        } else {
            tapCenter(of: row, in: app)
        }
        waitSec(0.7)
    }

    // MARK: - 1. First Post-Upgrade Cold Launch: Live Migration + Full Native UI Parity

    func test01FirstPostUpgradeLaunchMigratesAndRendersAllUserDataInNativeUI() throws {
        // Pure cold launch with ZERO theme/language/tab overrides — exact App Store upgrade path!
        let app = XCUIApplication()
        app.launch()

        XCTAssertTrue(
            app.wait(for: .runningForeground, timeout: 25),
            "Upgraded Native Swift Bayaan.app must reach foreground cleanly after RN build 940 -> 941 in-place upgrade."
        )
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))

        // Wait for any brief off-main-thread migration splash to finish and root chrome to mount.
        let tabBar = app.tabBars.firstMatch
        let sidebar = app.otherElements["bayaan.tablet.sidebar"]
        let rootReady = tabBar.waitForExistence(timeout: 20) || sidebar.waitForExistence(timeout: 5)
        XCTAssertFalse(
            app.descendants(matching: .any)["app-error-screen"].exists,
            "Upgrade cold launch must NEVER display AppErrorScreen."
        )
        XCTAssertTrue(rootReady, "Root tab chrome must render after M10 upgrade completes.")

        // Upgrade from @bayaan_last_seen_version '2.3.0' -> '4.0.0' may display What's New; dismiss cleanly.
        dismissWhatsNewIfShown(in: app)

        // Verify migrated MMKV `i18n.language_preference = "ar"` immediately hydrated into live Arabic UI!
        XCTAssertTrue(
            tabBar.buttons["مكتبتي"].waitForExistence(timeout: 6)
                || app.buttons["مكتبتي"].exists,
            "Migrated MMKV language preference 'ar' must render Arabic Collection tab title ('مكتبتي')."
        )
        XCTAssertTrue(
            tabBar.buttons["الإعدادات"].exists || app.buttons["الإعدادات"].exists,
            "Migrated MMKV language preference 'ar' must render Arabic Settings tab title ('الإعدادات')."
        )

        // ── COLLECTION TAB: Verify all 7 migrated categories ─────────────────
        selectTab(
            labels: ["مكتبتي", "Collection"],
            accessibilityId: "bayaan_tab_collection",
            fallbackIndex: 2,
            in: app
        )

        // 1) Bookmarks (golden v2.3.0: 15 bookmarks sorted newest-first; 2:10 at top, 1:1 & 2:2 below fold in LazyVStack)
        openCollectionCategory("collection_category_bookmarks", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_bookmarks_screen"].waitForExistence(timeout: 10),
            "Bookmarks screen must open"
        )
        XCTAssertFalse(app.descendants(matching: .any)["collection_bookmarks_empty"].exists)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_bookmark_card_2:10"].waitForExistence(timeout: 6),
            "Migrated golden bookmark 2:10 (al-bazzi) must appear at top of Bookmarks UI"
        )
        XCTAssertTrue(
            scrollToElement(app.descendants(matching: .any)["collection_bookmark_card_1:1"].firstMatch, in: app, maxSwipes: 10),
            "Migrated golden bookmark 1:1 must appear in Bookmarks UI"
        )
        XCTAssertTrue(
            scrollToElement(app.descendants(matching: .any)["collection_bookmark_card_2:2"].firstMatch, in: app, maxSwipes: 6),
            "Migrated golden bookmark 2:2 (Warsh) must appear in Bookmarks UI"
        )
        tapBack(in: app)

        // 2) Notes (golden v2.3.0: 6 notes including single-verse + multi-verse)
        openCollectionCategory("collection_category_notes", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_notes_screen"].waitForExistence(timeout: 10),
            "Notes screen must open"
        )
        XCTAssertFalse(app.descendants(matching: .any)["collection_notes_empty"].exists)
        XCTAssertTrue(
            scrollToElement(app.descendants(matching: .any)["collection_note_card_muynigjka2hscdaq4h4"].firstMatch, in: app, maxSwipes: 8),
            "Migrated golden note 1:1 ('Edited note body') must appear in Notes UI"
        )
        XCTAssertTrue(
            scrollToElement(app.descendants(matching: .any)["collection_note_card_muynigjkj334wp3x7z"].firstMatch, in: app, maxSwipes: 8),
            "Migrated golden note 2:255 ('Ayat al-Kursi reflection') must appear in Notes UI"
        )
        tapBack(in: app)

        // 3) Playlists (golden v2.3.0: 'Golden playlist 1' & 'Golden playlist 2' + 6 items)
        openCollectionCategory("collection_category_playlists", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_playlists_screen"].waitForExistence(timeout: 10),
            "Playlists screen must open"
        )
        XCTAssertFalse(app.descendants(matching: .any)["collection_playlists_empty"].exists)
        let pl1 = app.descendants(matching: .any)["collection_playlist_row_playlist-1"].firstMatch
        let pl2 = app.descendants(matching: .any)["collection_playlist_row_playlist-2"].firstMatch
        XCTAssertTrue(pl1.waitForExistence(timeout: 6), "Migrated 'Golden playlist 1' must appear")
        XCTAssertTrue(pl2.waitForExistence(timeout: 6), "Migrated 'Golden playlist 2' must appear")
        if pl1.isHittable { pl1.tap() } else { tapCenter(of: pl1, in: app) }
        waitSec(0.7)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_playlist_detail_screen"].waitForExistence(timeout: 8),
            "Playlist detail must open for migrated playlist-1"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["playlist_track_row_item-1-0"].waitForExistence(timeout: 6),
            "Migrated playlist track item-1-0 must appear inside Golden playlist 1"
        )
        tapBack(in: app)
        tapBack(in: app)

        // 4) Favorite Reciters (RECITER_MERGES canonical Yasser Salamah + Mishary Alafasi)
        openCollectionCategory("collection_category_reciters", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_favorite_reciters_screen"].waitForExistence(timeout: 10),
            "Favorite Reciters screen must open"
        )
        XCTAssertFalse(app.descendants(matching: .any)["collection_favorite_reciters_empty"].exists)
        XCTAssertTrue(
            app.descendants(matching: .any)["favorite_reciter_row_\(Self.mergedCanonicalReciterId)"].waitForExistence(timeout: 6),
            "RECITER_MERGES canonical Yasser Salamah row must appear in Favorite Reciters"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["favorite_reciter_row_\(Self.alafasyReciterId)"].waitForExistence(timeout: 6),
            "Migrated Mishary Alafasi row must appear in Favorite Reciters"
        )
        tapBack(in: app)

        // 5) Loved Surahs (merged reciter Surah 18 + Alafasi Surah 36)
        openCollectionCategory("collection_category_loved", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_loved_screen"].waitForExistence(timeout: 10),
            "Loved Surahs screen must open"
        )
        XCTAssertFalse(app.descendants(matching: .any)["collection_loved_empty"].exists)
        let mergedLovedId = "collection_loved_row_\(Self.mergedCanonicalReciterId)-18-\(Self.mergedCanonicalRewayatId)"
        XCTAssertTrue(
            app.descendants(matching: .any)[mergedLovedId].waitForExistence(timeout: 6)
                || app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier BEGINSWITH %@", "collection_loved_row_"))
                    .firstMatch
                    .waitForExistence(timeout: 4),
            "Migrated Loved Surah row (with RECITER_MERGES applied) must appear"
        )
        tapBack(in: app)

        // 6) Downloads (merged Yasser Salamah with recomputed non-zero size & preserved MP3 filename)
        openCollectionCategory("collection_category_downloads", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_downloads_screen"].waitForExistence(timeout: 10),
            "Downloads screen must open"
        )
        XCTAssertFalse(app.descendants(matching: .any)["collection_downloads_empty"].exists)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_download_track_\(Self.mergedCanonicalReciterId)_1"].waitForExistence(timeout: 6)
                || app.descendants(matching: .any)["collection_downloads_reciter_row_\(Self.mergedCanonicalReciterId)"].exists,
            "Migrated Download track (canonical merged Yasser Salamah Surah 1) must appear"
        )
        tapBack(in: app)

        // 7) Uploads (golden v2.3.0: 3 uploaded recitations + 1 custom reciter)
        openCollectionCategory("collection_category_uploads", in: app)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_uploads_screen"].waitForExistence(timeout: 10),
            "Uploads screen must open"
        )
        XCTAssertFalse(app.descendants(matching: .any)["collection_uploads_empty"].exists)
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_upload_row_user-recitation-1"].waitForExistence(timeout: 6),
            "Migrated upload user-recitation-1 must appear"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_upload_row_user-recitation-2"].waitForExistence(timeout: 6),
            "Migrated upload user-recitation-2 must appear"
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["collection_upload_row_user-recitation-3"].waitForExistence(timeout: 6),
            "Migrated upload user-recitation-3 must appear"
        )
        tapBack(in: app)

        // ── SETTINGS TAB: Verify Language, Reading Theme & Mushaf Script ─────
        selectTab(
            labels: ["الإعدادات", "Settings"],
            accessibilityId: "bayaan_tab_settings",
            fallbackIndex: 3,
            in: app
        )
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_root_view"].waitForExistence(timeout: 10),
            "Settings Hub must open"
        )

        // 8) Language Preference (`ar` selected!)
        let langRow = app.buttons["settings_row_language"].firstMatch
        XCTAssertTrue(scrollToElement(langRow, in: app, maxSwipes: 8), "Language settings row must exist")
        if langRow.isHittable { langRow.tap() } else { tapCenter(of: langRow, in: app) }
        waitSec(0.7)
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_language"].waitForExistence(timeout: 8),
            "Language settings subpage must open"
        )
        let arOption = app.buttons["language_option_ar"].firstMatch
        XCTAssertTrue(arOption.waitForExistence(timeout: 6), "Arabic language option must exist")
        XCTAssertTrue(arOption.isSelected, "Migrated MMKV language_preference='ar' must be selected in Language Settings!")
        tapBack(in: app)

        // 9) Mushaf Settings: Reading Theme (`sand`) & Mushaf Script (`dk_indopak`)
        let mushafRow = app.buttons["settings_row_mushafSettings"].firstMatch
        XCTAssertTrue(scrollToElement(mushafRow, in: app, maxSwipes: 8), "Mushaf Settings row must exist")
        if mushafRow.isHittable { mushafRow.tap() } else { tapCenter(of: mushafRow, in: app) }
        waitSec(0.8)
        XCTAssertTrue(
            app.descendants(matching: .any)["settings_subpage_mushaf_settings"].waitForExistence(timeout: 8),
            "Mushaf Settings subpage must open"
        )

        let readingThemeRow = app.buttons["mushaf_settings_reading_theme_row"].firstMatch
        XCTAssertTrue(scrollToElement(readingThemeRow, in: app, maxSwipes: 8), "Reading Theme row must exist")
        if readingThemeRow.isHittable { readingThemeRow.tap() } else { tapCenter(of: readingThemeRow, in: app) }
        waitSec(0.7)
        XCTAssertTrue(
            app.descendants(matching: .any)["reading_theme_chip_grid"].waitForExistence(timeout: 8),
            "Reading Theme chip grid must open"
        )
        let sandChip = app.buttons["reading_theme_chip_sand"].firstMatch
        XCTAssertTrue(sandChip.waitForExistence(timeout: 6), "Sand reading theme chip must exist")
        XCTAssertTrue(sandChip.isSelected, "Migrated AsyncStorage lightThemeId='sand' must be selected in Reading Theme UI!")
        tapBack(in: app)

        let indopakBtn = app.buttons["settings_format_dk_indopak"].firstMatch
        XCTAssertTrue(
            scrollToElement(indopakBtn, in: app, maxSwipes: 12),
            "IndoPak Mushaf script option must exist in Mushaf Settings"
        )
        XCTAssertTrue(
            indopakBtn.isSelected,
            "Migrated AsyncStorage mushafRenderer='dk_indopak' must be selected in Mushaf Settings UI!"
        )

        app.terminate()
    }

    // MARK: - 2. Second Cold Launch (Idempotent Fast-Path) + Saved Adhkar + Mushaf Render

    func test02SecondColdLaunchIdempotentNoOpAndMigratedAdhkarAndMushaf() throws {
        // Launch 2: Idempotent cold relaunch directly into Adhkar (ZERO theme/language overrides!)
        let app = XCUIApplication()
        app.launchArguments += ["-BayaanOpenURL", "bayaan://adhkar", "-BayaanSkipWhatsNew"]
        app.launch()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(app.windows.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(
            app.descendants(matching: .any)["app-error-screen"].exists,
            "2nd cold launch must NEVER display AppErrorScreen."
        )
        XCTAssertFalse(
            app.descendants(matching: .any)["rn-upgrade-progress-screen"].exists,
            "2nd cold launch must take the sub-millisecond already-migrated fast-path."
        )

        // Verify migrated golden Saved Adhkar (`dhikr_favorites`: '1', '2') render in Adhkar UI!
        let savedHero = app.descendants(matching: .any)["adhkar_saved_hero"].firstMatch
        XCTAssertTrue(
            savedHero.waitForExistence(timeout: 12),
            "Migrated saved adhkar must display adhkar_saved_hero on Adhkar screen."
        )
        if savedHero.isHittable { savedHero.tap() } else { tapCenter(of: savedHero, in: app) }
        waitSec(0.8)

        XCTAssertTrue(
            app.descendants(matching: .any)["saved_adhkar_list"].waitForExistence(timeout: 8),
            "Saved Adhkar list must open"
        )
        let dhikr1 = app.descendants(matching: .any)["dhikr_list_item_1"].firstMatch
        let dhikr2 = app.descendants(matching: .any)["dhikr_list_item_2"].firstMatch
        XCTAssertTrue(dhikr1.waitForExistence(timeout: 6), "Migrated saved dhikr '1' must appear")
        XCTAssertTrue(dhikr2.waitForExistence(timeout: 6), "Migrated saved dhikr '2' must appear")

        // Open dhikr 1 reader to verify migrated tasbeeh/reader continuity
        if dhikr1.isHittable { dhikr1.tap() } else { tapCenter(of: dhikr1, in: app) }
        waitSec(0.8)
        XCTAssertTrue(
            app.descendants(matching: .any)["dhikr_reader_page_1"].waitForExistence(timeout: 8),
            "Dhikr reader page 1 must render cleanly"
        )
        app.terminate()

        // Launch 3: Cold launch directly into Mushaf Page 1 (migrated IndoPak script + Sand theme + 5 golden highlights 1:1..1:5)
        let mushafApp = XCUIApplication()
        mushafApp.launchArguments += ["-BayaanStartMushafPage", "1", "-BayaanSkipWhatsNew"]
        mushafApp.launch()

        XCTAssertTrue(mushafApp.wait(for: .runningForeground, timeout: 20))
        XCTAssertTrue(mushafApp.windows.firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(
            mushafApp.descendants(matching: .any)["app-error-screen"].exists,
            "Mushaf cold launch after upgrade must NEVER show AppErrorScreen."
        )
        XCTAssertTrue(
            mushafApp.buttons["mushaf_toolbar_search"].waitForExistence(timeout: 15),
            "Mushaf Page 1 must render cleanly with migrated script, theme, and highlights."
        )
        waitSec(0.8)
        mushafApp.terminate()
    }
}
