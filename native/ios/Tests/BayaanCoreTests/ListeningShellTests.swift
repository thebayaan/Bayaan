// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import XCTest

@MainActor
private final class ListeningShellSilentBackend: AudioExecutionBackend {
    func execute(effect: BayaanCoreModels.AudioEffect) {}
    func configureRemoteCommands(handler: @escaping @MainActor (BayaanCoreModels.PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

final class ListeningShellTests: XCTestCase {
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

    @MainActor
    private func resolved(_ entries: [BayaanKeyLayerEntry]) -> [BayaanKeyId: String] {
        BayaanKeyCommandRegistry.resolveEffectiveBindings(from: entries).mapValues(\.title)
    }

    @MainActor
    private func layer(
        _ kind: BayaanKeyboardLayerKind,
        _ titles: [BayaanKeyId: String] = [:],
        covers: Set<BayaanKeyId> = []
    ) -> BayaanKeyLayerEntry {
        BayaanKeyLayerEntry(
            kind: kind,
            bindings: titles.map { BayaanKeyBinding(key: $0.key, title: $0.value, menu: .playback) {} },
            covers: covers
        )
    }

    // `keyCommands.test.ts`: "takes a covered key from the screen under the cover, never from the app-wide table"
    @MainActor
    func testSheetOverTheReaderLeavesSpaceWithNothingToDo() {
        let app = layer(.appBase, [.space: "Play", .escape: "Close"])
        let reader = layer(.reader, [.space: "Next Page", .left: "Next Page", .escape: "Leave"])
        let sheet = layer(.verseActionsSuppression, covers: [.space, .shiftSpace, .left, .right])

        XCTAssertEqual(resolved([app, reader, sheet]), [.escape: "Leave"])
        XCTAssertEqual(resolved([app, reader])[.space], "Next Page")
        XCTAssertEqual(resolved([app, sheet])[.space], "Play", "no screen under the sheet binds Space")
    }

    @MainActor
    func testReaderHasNoKeysUnderTheFullPlayer() {
        let app = layer(.appBase, [.space: "Play", .escape: "Close"])
        let reader = layer(.reader, [.space: "Next Page", .shiftSpace: "Previous Page", .escape: "Leave"])
        let player = layer(.player, [.left: "Back 15 Seconds"], covers: [.space, .shiftSpace, .escape])
        let sheet = layer(.verseActionsSuppression, covers: [.space, .shiftSpace, .left, .right])

        XCTAssertEqual(
            resolved([app, reader, player]),
            [.space: "Play", .escape: "Close", .left: "Back 15 Seconds"]
        )
        XCTAssertEqual(resolved([app, reader, player, sheet]), [.space: "Play", .escape: "Close"])
    }

    // MARK: - Reciter choice sheet

    @MainActor
    func testReciterChoiceSheetAndSettingsShareTheirValues() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine)
        let sheet = BayaanReciterChoicePreferences(settingsStore: store, engine: engine)

        sheet.recordChoice(.useDefault)
        XCTAssertNil(store.defaultReciterSelection, "the sheet will ask again, so the pick is for once")

        sheet.setAskEveryTime(false)
        sheet.recordChoice(.randomReciter)
        XCTAssertFalse(store.askEveryTime)
        XCTAssertEqual(store.defaultReciterSelection, .randomReciter)
        XCTAssertEqual(try engine.getPreference(key: "settings.askEveryTime"), "0")
        XCTAssertEqual(try engine.getPreference(key: "settings.defaultReciterSelection"), "randomReciter")

        store.askEveryTime = true
        XCTAssertTrue(sheet.askEveryTime)
    }

    @MainActor
    func testNoticeNamesTheDefaultReciterWhoLacksTheSurah() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        engine.setLanguage(.en)
        _ = try engine.loadRecitersJson(Self.recitersJson)
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(setDefaultReciter: true, defaultReciterId: "rec-partial")
        )
        let player = BayaanAudioPlayer(
            engine: engine,
            backend: ListeningShellSilentBackend(),
            ambientMixer: AmbientSoundsMixer(enableAudioHardware: false),
            audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false),
            isReadOnlyPreview: true
        )

        XCTAssertFalse(player.postNoticeIfDefaultReciterLacks(try engine.surah(number: 112)))
        XCTAssertNil(player.activeNotice)

        let yaSin = try engine.surah(number: 36)
        XCTAssertTrue(player.postNoticeIfDefaultReciterLacks(yaSin))
        XCTAssertEqual(player.activeNotice?.title, "Partial Reciter has not recorded \(yaSin.name)")
        XCTAssertEqual(player.activeNotice?.message, "Choose another reciter for it.")
        XCTAssertEqual(player.activeNotice?.preset, .error)

        let firstId = try XCTUnwrap(player.activeNotice?.id)
        XCTAssertTrue(player.postNoticeIfDefaultReciterLacks(yaSin))
        XCTAssertNotEqual(player.activeNotice?.id, firstId, "the banner's timer follows the id")
    }

    @MainActor
    func testFollowAlongSheetListsOnlyRecitersWithVerseTimings() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson(Self.recitersJson)
        let listed = BayaanFollowAlongSheetView.supportedReciters(engine: engine, language: .en)
        XCTAssertEqual(listed.map(\.id), ["rec-timed"])
    }

    /// The picker used to look only at the best 80 of the whole catalogue, all of which tie here.
    @MainActor
    func testReciterPickerSearchFindsEveryMatchOfALongCatalogue() throws {
        let rows = (1...120).map { number in
            """
            {"id": "rec-\(number)", "name": "Reciter \(number)", "slug": "reciter-\(number)", "rewayat": [
              {"id": "rw-\(number)", "name": "Hafs A'n Assem", "style": "Murattal",
               "server": "https://cdn.thebayaan.com/audio/\(number)/", "surah_total": 114}
            ]}
            """
        }
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("[" + rows.joined(separator: ",") + "]")
        let all = try engine.listRecitersSortedByName(arabic: false)

        let found = BayaanCustomReciterPickerSheetView.reciters(in: all, matching: " hafs ", engine: engine)
        XCTAssertEqual(Set(found.map(\.id)), Set((1...120).map { "rec-\($0)" }))

        let last = all.filter { $0.id == "rec-120" }
        XCTAssertEqual(
            BayaanCustomReciterPickerSheetView.reciters(in: last, matching: "hafs", engine: engine).map(\.id),
            ["rec-120"]
        )
    }

    @MainActor
    func testMushafReciterPickerOffersOneRowPerTimedRewayah() throws {
        func rewayah(_ id: String, _ name: String, timed: Bool) -> String {
            """
            {"id": "\(id)", "name": "\(name)", "style": "Murattal",
             "server": "https://cdn.thebayaan.com/audio/\(id)/", "surah_total": 114, "has_timestamps": \(timed)}
            """
        }
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("""
        [
          {"id": "rec-two", "name": "Alpha Reciter", "slug": "alpha-reciter", "rewayat": [
            \(rewayah("rw-hafs", "Hafs A'n Assem", timed: true)),
            \(rewayah("rw-warsh", "Warsh A'n Nafi'", timed: true)),
            \(rewayah("rw-untimed", "Qalon A'n Nafi'", timed: false))
          ]},
          {"id": "rec-other", "name": "Zulu Reciter", "slug": "zulu-reciter", "rewayat": [
            \(rewayah("rw-other", "Hafs A'n Assem", timed: true))
          ]},
          {"id": "rec-none", "name": "Untimed Reciter", "slug": "untimed-reciter", "rewayat": [
            \(rewayah("rw-none", "Hafs A'n Assem", timed: false))
          ]}
        ]
        """)
        let all = try engine.listRecitersSortedByName(arabic: false)
        func offered(_ source: [CatalogReciter], _ query: String) -> [String] {
            BayaanMushafReciterPickerSheetView.offeredStreams(in: source, matching: query, engine: engine)
                .map(\.stream.id)
        }

        XCTAssertEqual(Set(offered(all, "")), ["rw-hafs", "rw-warsh", "rw-other"])
        XCTAssertEqual(offered(all, "").count, 3)
        XCTAssertEqual(Set(offered(all, " zulu ")), ["rw-other"])
        XCTAssertEqual(
            offered(all.filter { $0.id == "rec-none" }, ""),
            [],
            "a recitation without verse timings cannot be followed, so it is not offered"
        )
    }

    private static let recitersJson = """
    [
      {"id": "rec-partial", "name": "Partial Reciter", "slug": "partial-reciter", "rewayat": [
        {"id": "rw-partial", "name": "Hafs A'n Assem", "style": "Murattal",
         "server": "https://cdn.thebayaan.com/audio/partial/", "surah_total": 2, "surah_list": [1, 112]}
      ]},
      {"id": "rec-timed", "name": "Timed Reciter", "slug": "timed-reciter", "rewayat": [
        {"id": "rw-timed", "name": "Hafs A'n Assem", "style": "Murattal",
         "server": "https://cdn.thebayaan.com/audio/timed/", "surah_total": 2, "surah_list": [1, 2],
         "has_timestamps": true, "timestamps_surah_list": [1, 2]}
      ]}
    ]
    """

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
