// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
import BayaanUI
import XCTest

final class ListeningShellTests: XCTestCase {
    private func press(
        _ pressed: BayaanTab,
        from current: BayaanTab,
        homeShowsAdhkar: Bool = false,
        isTabletShell: Bool = true
    ) -> BayaanTabPressPlan {
        BayaanTabPressPlan.make(
            current: current,
            pressed: pressed,
            homeShowsAdhkar: homeShowsAdhkar,
            isTabletShell: isTabletShell
        )
    }

    func testPressingAnotherTabLeavesEveryTabAsItWas() {
        let ordinary: [BayaanTab] = [.home, .surahs, .search, .collection, .settings]
        for current in ordinary {
            for pressed in ordinary where pressed != current {
                let plan = press(pressed, from: current)
                XCTAssertEqual(plan.destination, pressed)
                XCTAssertFalse(plan.clearsHomeRoute, "\(current) -> \(pressed)")
                XCTAssertFalse(plan.resetsCollectionToHome, "\(current) -> \(pressed)")
                XCTAssertFalse(plan.popsToRoot, "\(current) -> \(pressed)")
            }
        }
    }

    func testPressingTheTabOnShowReturnsItToItsFirstScreen() {
        for tab in [BayaanTab.home, .surahs, .search, .adhkar, .collection, .settings] {
            XCTAssertTrue(press(tab, from: tab).popsToRoot, "\(tab)")
        }
        XCTAssertTrue(press(.home, from: .home).clearsHomeRoute)
        XCTAssertTrue(press(.collection, from: .collection).resetsCollectionToHome)
        XCTAssertFalse(press(.surahs, from: .surahs).clearsHomeRoute)
    }

    func testHomeLeavesAdhkarFromAnyTab() {
        for current in [BayaanTab.home, .surahs, .settings] {
            let plan = press(.home, from: current, homeShowsAdhkar: true)
            XCTAssertEqual(plan.destination, .home)
            XCTAssertTrue(plan.clearsHomeRoute, "\(current)")
            XCTAssertTrue(plan.resetsAdhkarHub, "\(current)")
        }
        XCTAssertTrue(press(.home, from: .adhkar).clearsHomeRoute)
        XCTAssertTrue(press(.home, from: .adhkar).resetsAdhkarHub)
    }

    func testAdhkarOpenedInsideHomeIsWhereItWasFromAnotherTab() {
        let back = press(.adhkar, from: .surahs, homeShowsAdhkar: true)
        XCTAssertEqual(back.destination, .home)
        XCTAssertFalse(back.clearsHomeRoute)
        XCTAssertFalse(back.resetsAdhkarHub)

        let again = press(.adhkar, from: .home, homeShowsAdhkar: true)
        XCTAssertEqual(again.destination, .adhkar)
        XCTAssertTrue(again.clearsHomeRoute)
        XCTAssertTrue(again.resetsAdhkarHub)
    }

    func testAdhkarTabKeepsItsPlaceAndTakesThePlaceOfAHomePage() {
        let plan = press(.adhkar, from: .surahs)
        XCTAssertEqual(plan.destination, .adhkar)
        XCTAssertFalse(plan.resetsAdhkarHub)
        XCTAssertTrue(plan.clearsHomeRoute)
    }

    func testAdhkarFromAnyHomePageOpensItsFirstScreen() {
        // A reciter opened from the player goes above Adhkar and leaves the Adhkar tab on a category.
        let plan = press(.adhkar, from: .home)
        XCTAssertEqual(plan.destination, .adhkar)
        XCTAssertTrue(plan.clearsHomeRoute)
        XCTAssertTrue(plan.resetsAdhkarHub)
    }

    func testPhoneShellOnlyResetsTheTabOnShow() {
        let fromAnother = press(.home, from: .surahs, homeShowsAdhkar: true, isTabletShell: false)
        XCTAssertFalse(fromAnother.clearsHomeRoute)
        XCTAssertFalse(fromAnother.resetsAdhkarHub)

        let onShow = press(.home, from: .home, isTabletShell: false)
        XCTAssertTrue(onShow.clearsHomeRoute)
        XCTAssertTrue(onShow.popsToRoot)
        XCTAssertFalse(press(.collection, from: .collection, isTabletShell: false).resetsCollectionToHome)
    }

    // MARK: - Tablet rule, sidebar selection and overflow

    func testTabletRuleMatchesReactNative() {
        func isTablet(_ width: CGFloat, _ height: CGFloat, isPad: Bool = false) -> Bool {
            BayaanTabletSidebarMetrics.isTablet(isPad: isPad, windowSize: CGSize(width: width, height: height))
        }
        XCTAssertTrue(isTablet(669, 951), "unfolded iPhone Duo")
        XCTAssertTrue(isTablet(951, 669), "unfolded iPhone Duo, turned")
        XCTAssertTrue(isTablet(626, 890))
        XCTAssertFalse(isTablet(466, 678), "folded iPhone Duo")
        XCTAssertFalse(isTablet(678, 466), "folded iPhone Duo, turned")
        XCTAssertFalse(isTablet(440, 956))
        XCTAssertTrue(isTablet(375, 812, isPad: true), "iPad in Slide Over")
    }

    func testAdhkarIsSelectedOnlyWhileItIsOnShow() {
        for tab in [BayaanTab.surahs, .search, .collection, .settings] {
            XCTAssertFalse(
                BayaanTabletSidebarMetrics.isAdhkarSelected(selectedTab: tab, isShowingAdhkarRoute: true),
                "\(tab)"
            )
        }
        XCTAssertTrue(BayaanTabletSidebarMetrics.isAdhkarSelected(selectedTab: .home, isShowingAdhkarRoute: true))
        XCTAssertTrue(BayaanTabletSidebarMetrics.isAdhkarSelected(selectedTab: .adhkar, isShowingAdhkarRoute: false))
        XCTAssertFalse(BayaanTabletSidebarMetrics.isAdhkarSelected(selectedTab: .home, isShowingAdhkarRoute: false))
    }

    func testSidebarListOverflowRule() {
        XCTAssertFalse(BayaanTabletSidebarMetrics.listOverflows(viewport: 500, content: 480))
        XCTAssertTrue(BayaanTabletSidebarMetrics.listOverflows(viewport: 420, content: 480))
        XCTAssertFalse(BayaanTabletSidebarMetrics.listOverflows(viewport: 0, content: 480), "not laid out yet")
        XCTAssertFalse(BayaanTabletSidebarMetrics.listOverflows(viewport: 480, content: 481))
    }

    // MARK: - Keyboard layer owners

    @MainActor
    func testOutgoingViewDoesNotRemoveTheLayerOfItsReplacement() {
        let registry = BayaanKeyCommandRegistry()
        registry.isSupportedOverride = true
        let outgoing = UUID()
        let replacement = UUID()
        var turnedBy: [String] = []
        registry.setLayer(
            .reader,
            bindings: [BayaanKeyBinding(key: .space, title: "Next", menu: .reader) { turnedBy.append("outgoing") }],
            owner: outgoing
        )
        registry.setLayer(
            .reader,
            bindings: [BayaanKeyBinding(key: .space, title: "Next", menu: .reader) { turnedBy.append("replacement") }],
            owner: replacement
        )

        registry.removeLayer(.reader, owner: outgoing)
        XCTAssertTrue(registry.handleKeyPress(.space))
        XCTAssertEqual(turnedBy, ["replacement"])

        registry.removeLayer(.reader, owner: replacement)
        XCTAssertFalse(registry.handleKeyPress(.space))
    }

    @MainActor
    func testLayerIsRemovedWhateverItsOwnerWhenNoneIsGiven() {
        let registry = BayaanKeyCommandRegistry()
        registry.isSupportedOverride = true
        registry.setLayer(
            .reader,
            bindings: [BayaanKeyBinding(key: .space, title: "Next", menu: .reader) {}],
            owner: UUID()
        )
        registry.removeLayer(.reader)
        XCTAssertNil(registry.binding(for: .space))
        XCTAssertTrue(registry.activeLayers.isEmpty)
    }

    // MARK: - Adhkar links

    func testAdhkarLinkSaysWhetherItOpensTheListOrTheDhikr() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        func link(_ raw: String) -> BayaanResolvedDeepLink {
            BayaanDeepLinkRouter.parseDetailed(raw, engine: engine)
        }

        let inList = link("bayaan://adhkar/morning-adhkar?dhikr=76")
        XCTAssertEqual(inList.destination, .adhkar(category: "morning-adhkar", dhikrId: "76"))
        XCTAssertTrue(inList.focusesDhikrInList)

        let reader = link("bayaan://adhkar/morning-adhkar/76")
        XCTAssertEqual(reader.destination, .adhkar(category: "morning-adhkar", dhikrId: "76"))
        XCTAssertFalse(reader.focusesDhikrInList)

        XCTAssertFalse(link("bayaan://adhkar/morning-adhkar").focusesDhikrInList)
        XCTAssertFalse(link("bayaan://quran/2/255").focusesDhikrInList)
    }
}
