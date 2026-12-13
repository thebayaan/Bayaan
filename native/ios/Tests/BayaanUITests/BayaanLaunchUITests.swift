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
}
