// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

final class ParityRootTests: XCTestCase {
    @MainActor
    func testRemainingWindowTakesOverWhenAnotherRootWindowCloses() {
        let tracker = RootWindowTracker()
        let first = UUID()
        let second = UUID()
        tracker.opened(first)
        let one = tracker.openWindows
        tracker.opened(second)
        tracker.opened(second)
        let both = tracker.openWindows
        XCTAssertEqual(both, [first, second])
        XCTAssertFalse(RootWindowTracker.shouldTakeOver(second, from: one, to: both))

        tracker.closed(second)
        XCTAssertEqual(tracker.openWindows, [first])
        XCTAssertTrue(RootWindowTracker.shouldTakeOver(first, from: both, to: tracker.openWindows))
        XCTAssertFalse(RootWindowTracker.shouldTakeOver(second, from: both, to: tracker.openWindows))

        tracker.closed(first)
        XCTAssertFalse(RootWindowTracker.shouldTakeOver(first, from: [first], to: tracker.openWindows))
    }

    @MainActor
    func testWidgetEventsQueuedWhileOptedOutAreNeverSent() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine, initialSystemIsDark: false)
        store.analyticsConsent = false
        let analytics = BayaanAnalyticsPolicyCoordinator(
            settingsStore: store,
            buildAnalyticsEnabled: true,
            initialLifecycleState: .background,
            postHogTransport: { _ in throw URLError(.notConnectedToInternet) }
        )

        let suiteName = "bayaan.tests.widget-events.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let container = FileManager.default.temporaryDirectory
            .appendingPathComponent(suiteName, isDirectory: true)
        defer {
            defaults.removePersistentDomain(forName: suiteName)
            try? FileManager.default.removeItem(at: container)
        }
        let bridge = BayaanWidgetSyncBridge(
            engine: engine,
            appGroupSuiteName: suiteName,
            overrideContainerURL: container
        )
        bridge.sendPendingEvents(to: analytics)

        let name = "adhkar_session_completed"
        let queued = #"[{"name":"adhkar_session_completed","props":{"period":"morning"},"completedAtMs":1797426000000}]"#
        let key = BayaanWidgetAppGroup.pendingEventsKey

        defaults.set(queued, forKey: key)
        XCTAssertEqual(bridge.drainPendingEvents().count, 1)
        XCTAssertNil(defaults.string(forKey: key))

        store.analyticsConsent = true
        analytics.syncConsentToSDK()
        XCTAssertTrue(bridge.drainPendingEvents().isEmpty)
        XCTAssertFalse(analytics.postHogClient.queuedEvents.contains { $0.event == name })

        defaults.set(queued, forKey: key)
        XCTAssertEqual(bridge.drainPendingEvents().count, 1)
        let sent = analytics.postHogClient.queuedEvents.filter { $0.event == name }
        XCTAssertEqual(sent.count, 1)
        XCTAssertNil(sent.first?.properties["source"])
        XCTAssertEqual(sent.first?.properties["period"], "morning")
        XCTAssertNil(sent.first?.properties["completed_at_ms"], "The time is the event's timestamp")
    }

    private func press(
        _ tab: BayaanTab,
        from source: RootTabPress.Source,
        on selectedTab: BayaanTab,
        homeShowsAdhkar: Bool = false
    ) -> RootTabPress {
        RootTabPress.resolve(
            tab,
            from: source,
            selectedTab: selectedTab,
            homeShowsAdhkar: homeShowsAdhkar
        )
    }

    func testPressingATabKeepsItsScreensUnlessItIsOnShow() {
        for source in [RootTabPress.Source.phoneTabBar, .sidebar] {
            for tab in [BayaanTab.home, .surahs, .search, .collection, .settings] {
                XCTAssertEqual(press(tab, from: source, on: tab), .showFirstScreen(tab))
                let other: BayaanTab = tab == .surahs ? .search : .surahs
                XCTAssertEqual(press(tab, from: source, on: other), .show(tab))
            }
        }
    }

    func testAdhkarSidebarItemIsAHomeScreen() {
        XCTAssertEqual(press(.adhkar, from: .sidebar, on: .surahs), .showAdhkarHub)
        XCTAssertEqual(press(.adhkar, from: .sidebar, on: .home), .showAdhkarHub)
        XCTAssertEqual(press(.adhkar, from: .sidebar, on: .surahs, homeShowsAdhkar: true), .show(.home))
        XCTAssertEqual(press(.adhkar, from: .sidebar, on: .home, homeShowsAdhkar: true), .showAdhkarHub)
        XCTAssertEqual(
            press(.home, from: .sidebar, on: .surahs, homeShowsAdhkar: true),
            .showFirstScreen(.home)
        )
        XCTAssertEqual(press(.home, from: .phoneTabBar, on: .surahs, homeShowsAdhkar: true), .show(.home))
    }

    func testCollectionSectionStaysOpenBehindAnotherTab() {
        XCTAssertFalse(RootTabPress.sectionNeedsReset(.playlists, current: .playlists, selectedTab: .home))
        XCTAssertTrue(RootTabPress.sectionNeedsReset(.playlists, current: .playlists, selectedTab: .collection))
        XCTAssertTrue(RootTabPress.sectionNeedsReset(.playlists, current: .loved, selectedTab: .home))
        XCTAssertTrue(RootTabPress.sectionNeedsReset(.playlists, current: nil, selectedTab: .home))
    }

    func testShellSizeIgnoresTheKeyboardButNotARotation() {
        let window = CGSize(width: 700, height: 800)
        let aboveKeyboard = CGSize(width: 700, height: 450)
        XCTAssertEqual(RootShellSize.resolve(visible: aboveKeyboard, measured: window), window)
        XCTAssertEqual(RootShellSize.resolve(visible: window, measured: .zero), window)
        let landscapePhone = CGSize(width: 800, height: 380)
        XCTAssertEqual(
            RootShellSize.resolve(visible: landscapePhone, measured: CGSize(width: 390, height: 800)),
            landscapePhone
        )
    }
}
