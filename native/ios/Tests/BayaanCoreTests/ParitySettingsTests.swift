// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

@MainActor
private final class SilentAudioBackend: AudioExecutionBackend {
    func execute(effect _: AudioEffect) {}
    func configureRemoteCommands(handler _: @escaping @MainActor (PlayerCommand) -> Void) {}
    func currentPositionMs() -> UInt64 { 0 }
}

private final class ReachabilityAnswer: @unchecked Sendable {
    private let lock = NSLock()
    private var isReachable: Bool

    init(_ isReachable: Bool) { self.isReachable = isReachable }

    var value: Bool {
        get { lock.withLock { isReachable } }
        set { lock.withLock { isReachable = newValue } }
    }
}

/// Answers with the statuses in order, then with 200. A status of 0 is a transport error.
private final class TelemetryServer: @unchecked Sendable {
    private let lock = NSLock()
    private var statuses: [Int]
    private var bodies: [Data] = []

    init(_ statuses: [Int]) { self.statuses = statuses }

    var requests: [Data] { lock.withLock { bodies } }

    func answer(_ request: URLRequest) throws -> (Data, URLResponse) {
        let status = lock.withLock { () -> Int in
            bodies.append(request.httpBody ?? Data())
            return statuses.isEmpty ? 200 : statuses.removeFirst()
        }
        guard status != 0,
              let url = request.url,
              let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)
        else {
            throw URLError(.notConnectedToInternet)
        }
        return (Data(), response)
    }
}

@MainActor
final class ParitySettingsTests: XCTestCase {
    private func setPreference(_ key: String, _ value: String, in engine: UniFfiBayaanEngine) throws {
        try engine.setPreference(key: key, value: value, updatedAtMs: 1_796_886_000_000)
    }

    // MARK: - Reading themes

    func testLightAndDarkReadingThemesAreRememberedSeparatelyInSystemMode() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine, deviceLocaleTags: ["en-US"], initialSystemIsDark: false)
        XCTAssertEqual(store.appearanceMode, .system)
        store.readingTheme = .parchment
        XCTAssertEqual(store.syncReadingThemeForSystemAppearance(systemIsDark: true), .navy)
        store.readingTheme = .oled

        for _ in 0 ..< 2 {
            XCTAssertEqual(store.syncReadingThemeForSystemAppearance(systemIsDark: false), .parchment)
            XCTAssertEqual(store.syncReadingThemeForSystemAppearance(systemIsDark: true), .oled)
        }
        XCTAssertEqual(store.appearanceMode, .system)

        let reopenedLight = AppSettingsStore(engine: engine, deviceLocaleTags: ["en-US"], initialSystemIsDark: false)
        XCTAssertEqual(reopenedLight.readingTheme, .parchment)
        reopenedLight.refreshFromEngine(deviceLocaleTags: ["en-US"])
        XCTAssertEqual(reopenedLight.readingTheme, .parchment)

        let saved = try engine.getAppSettings()
        XCTAssertEqual(saved.readingThemeId, BayaanReadingTheme.parchment.rawValue)
        XCTAssertEqual(saved.darkReadingThemeId, BayaanReadingTheme.oled.rawValue)
    }

    func testSettingsAppearanceButtonsKeepBothSavedReadingThemes() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.updateAppSettings(
            AppSettingsPatchModel(
                readingThemeId: BayaanReadingTheme.sage.rawValue,
                darkReadingThemeId: BayaanReadingTheme.oled.rawValue
            )
        )
        let store = AppSettingsStore(engine: engine, deviceLocaleTags: ["en-US"], initialSystemIsDark: false)
        XCTAssertEqual(store.readingTheme, .sage)
        XCTAssertEqual(store.setAppearanceMode(.dark, systemIsDark: false), .oled)
        XCTAssertEqual(store.setAppearanceMode(.light, systemIsDark: false), .sage)
        XCTAssertEqual(store.setAppearanceMode(.system, systemIsDark: true), .oled)
        XCTAssertEqual(try engine.getAppSettings().readingThemeId, BayaanReadingTheme.sage.rawValue)
    }

    // MARK: - Reciter choice

    func testReciterChoiceRefreshShowsWhatTheSelectReciterSheetSaved() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine)
        XCTAssertTrue(store.askEveryTime)
        XCTAssertNil(store.defaultReciterSelection)

        try setPreference("settings.askEveryTime", "0", in: engine)
        try setPreference("settings.defaultReciterSelection", "randomReciter", in: engine)
        store.refreshReciterChoiceFromEngine()

        XCTAssertFalse(store.askEveryTime)
        XCTAssertEqual(store.defaultReciterSelection, .randomReciter)
    }

    // MARK: - Language

    func testLanguagePickedInAnOlderVersionMovesToSystemSettingsOnce() throws {
        let suiteName = "bayaan.test.language.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let engine = try UniFfiBayaanEngine.inMemory()
        try setPreference("i18n.language_preference", "ar", in: engine)

        let first = AppSettingsStore(
            engine: engine,
            deviceLocaleTags: ["en-US"],
            initialSystemIsDark: false,
            languageDefaults: defaults
        )
        XCTAssertEqual(first.language, .ar)
        XCTAssertEqual(first.languagePreference, "system")
        XCTAssertEqual(try engine.getPreference(key: "i18n.language_preference"), "system")
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["ar"])
        // The running session keeps its language although the device list is still the old one.
        first.refreshFromEngine(deviceLocaleTags: ["en-US"])
        XCTAssertEqual(first.language, .ar)
        first.applyLanguagePreference("system", deviceLocaleTags: ["en-US"])
        first.refreshFromEngine(deviceLocaleTags: ["en-US"])
        XCTAssertEqual(first.language, .en)

        // The next launch follows iOS and does not write the setting again.
        defaults.set(["en"], forKey: "AppleLanguages")
        let second = AppSettingsStore(
            engine: engine,
            deviceLocaleTags: ["en-US"],
            initialSystemIsDark: false,
            languageDefaults: defaults
        )
        XCTAssertEqual(second.language, .en)
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["en"])
    }

    func testStoredLanguageStaysWithTheAppWithoutSystemLanguageDefaults() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        try setPreference("i18n.language_preference", "ar", in: engine)
        let store = AppSettingsStore(engine: engine, deviceLocaleTags: ["en-US"], languageDefaults: nil)
        XCTAssertEqual(store.language, .ar)
        XCTAssertEqual(store.languagePreference, "ar")
    }

    // MARK: - Continue Reading

    func testLastReadSurahIsSavedWithItsPageOnly() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine)
        XCTAssertNil(store.lastReadSurahId)

        store.setLastRead(page: 604, surahId: 112)
        XCTAssertTrue(store.hasSavedReadingSession)
        XCTAssertEqual(store.lastReadPage, 604)
        XCTAssertEqual(store.lastReadSurahId, 112)
        XCTAssertEqual(try engine.getPreference(key: "lastReadSurahId"), "112")
        XCTAssertEqual(try engine.getPreference(key: "lastReadSurahPage"), "604")
        XCTAssertEqual(AppSettingsStore(engine: engine).lastReadSurahId, 112)

        // A page saved alone never keeps another page's surah.
        store.lastReadPage = 440
        XCTAssertNil(store.lastReadSurahId)
        store.refreshFromEngine()
        XCTAssertNil(store.lastReadSurahId)
        XCTAssertEqual(engine.lastReadSurahForPage(440, savedSurahId: store.lastReadSurahId), 36)
    }

    func testLastReadSurahFromReactNativeIsUsedOnItsOwnPage() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        try setPreference("lastReadSurahId", "112", in: engine)
        try setPreference("mushaf_session.lastReadSurahPage", "604.0", in: engine)
        let store = AppSettingsStore(engine: engine)
        XCTAssertNil(store.lastReadSurahId)
        store.lastReadPage = 604
        XCTAssertEqual(store.lastReadSurahId, 112)

        // Once the app saves its own pair, the imported page no longer counts.
        store.setLastRead(page: 440, surahId: 36)
        XCTAssertEqual(AppSettingsStore(engine: engine).lastReadSurahId, 36)
        store.lastReadPage = 604
        XCTAssertNil(store.lastReadSurahId)
    }

    func testSavedMushafSessionNamesTheSurahForTheWidget() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine)

        store.setLastRead(page: 604, surahId: 112)
        XCTAssertEqual(try engine.getMushafSessionState()?.lastVerseKey, VerseKey(surah: 112, ayah: 1))

        // A later save of the same page keeps it, another page saved alone does not.
        store.mushafScript = .madani1421
        XCTAssertEqual(try engine.getMushafSessionState()?.lastVerseKey?.surah, 112)
        store.lastReadPage = 603
        XCTAssertNil(try engine.getMushafSessionState()?.lastVerseKey)
    }

    // MARK: - Default reciter

    func testDefaultReciterSearchKeepsEveryMatchWithACompleteQuran() throws {
        // 120 complete reciters and 10 partial ones, all of which match the query.
        let rows = (1...130).map { number in
            """
            {"id": "rec-\(number)", "name": "Reciter \(number)", "slug": "reciter-\(number)", "rewayat": [
              {"id": "rw-\(number)", "name": "Hafs A'n Assem", "style": "Murattal",
               "server": "https://cdn.thebayaan.com/audio/\(number)/", "surah_total": \(number <= 120 ? 114 : 1)}
            ]}
            """
        }
        let engine = try UniFfiBayaanEngine.inMemory()
        _ = try engine.loadRecitersJson("[" + rows.joined(separator: ",") + "]")
        let complete = try engine.listRecitersSortedByName(arabic: false).filter { reciter in
            reciter.rewayat.contains { $0.surahTotal >= 114 || $0.surahList.count >= 114 }
        }
        let byId = Dictionary(uniqueKeysWithValues: complete.map { ($0.id, $0) })

        let found = DefaultReciterSettingsView.rankedReciters(engine: engine, query: "hafs", within: byId)

        XCTAssertEqual(found.count, 120)
        XCTAssertEqual(Set(found.map(\.id)), Set((1...120).map { "rec-\($0)" }))
    }

    // MARK: - Settings navigation

    func testOpenSettingsPageStaysWhenTheIPadLayoutChanges() {
        // Stacked, then split.
        var navigation = SettingsNavigationState()
        navigation.pushedRoute = .storage
        XCTAssertEqual(navigation.splitRootRoute, .storage)
        XCTAssertEqual(navigation.splitDetailPath, [])
        XCTAssertEqual(navigation.currentRouteName, "storage")

        // Split, then stacked.
        navigation.apply(.replace(routeName: "credits"))
        XCTAssertEqual(navigation.pushedRoute, .credits)

        navigation.apply(.home)
        XCTAssertNil(navigation.pushedRoute)
        XCTAssertEqual(navigation.splitRootRoute, .mushafSettings)
        XCTAssertEqual(navigation.currentRouteName, "index")
    }

    func testReadingThemeOpensOverMushafSettingsInTheSplit() {
        var navigation = SettingsNavigationState()
        navigation.splitDetailPath.append(.readingTheme)
        XCTAssertEqual(navigation.splitRootRoute, .mushafSettings)
        XCTAssertEqual(navigation.currentRouteName, "reading-theme")
        XCTAssertEqual(navigation.pushedRoute, .readingTheme)

        navigation.splitDetailPath = []
        XCTAssertNil(navigation.pushedRoute)

        // Opened from the page pushed in the stacked layout: back returns to that page.
        navigation.pushedRoute = .mushafSettings
        navigation.splitDetailPath = [.readingTheme]
        XCTAssertEqual(navigation.pushedRoute, .mushafSettings)
        XCTAssertEqual(navigation.nestedRoute, .readingTheme)
        navigation.splitDetailPath = []
        XCTAssertEqual(navigation.pushedRoute, .mushafSettings)
        XCTAssertNil(navigation.nestedRoute)

        // Opened in the stacked layout: the split shows it, and closing it keeps the page below.
        navigation.nestedRoute = .readingTheme
        XCTAssertEqual(navigation.splitRootRoute, .mushafSettings)
        XCTAssertEqual(navigation.splitDetailPath, [.readingTheme])
        navigation.nestedRoute = nil
        XCTAssertEqual(navigation.pushedRoute, .mushafSettings)

        // The list has no nested page.
        navigation.pushedRoute = nil
        navigation.nestedRoute = .readingTheme
        XCTAssertNil(navigation.pushedRoute)
    }

    func testPopToRootReturnsSettingsToItsFirstScreen() {
        var navigation = SettingsNavigationState()
        let firstID = navigation.splitStackResetID
        navigation.popToRoot()
        XCTAssertEqual(navigation.splitStackResetID, firstID)

        navigation.pushedRoute = .credits
        navigation.popToRoot()
        XCTAssertNil(navigation.pushedRoute)
        XCTAssertEqual(navigation.splitRootRoute, .mushafSettings)
        XCTAssertNotEqual(navigation.splitStackResetID, firstID)
    }

    // MARK: - Mushaf Settings page

    func testMushafSettingsPageFollowsRewayahAndFontChosenElsewhere() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let settings = AppSettingsStore(engine: engine)
        settings.mushafScript = .indoPak
        settings.rewayah = .hafs
        let reader = MushafReaderStore(
            engine: engine,
            player: BayaanAudioPlayer(
                engine: engine,
                backend: SilentAudioBackend(),
                audioSessionCoordinator: BayaanAudioSessionCoordinator(enableHardwareSession: false)
            ),
            initialScript: .indoPak,
            initialRewayah: .hafs,
            deferInitialLoad: true,
            loadReciterCatalog: false,
            deferCatalogAndSettingsHydration: true
        )

        settings.mushafScript = .madani1421
        settings.rewayah = .warsh
        MushafSettingsSubpageView.applySavedMushafText(from: settings, to: reader)
        XCTAssertEqual(reader.rewayah, .warsh)
        XCTAssertEqual(reader.renderer, .dkV2)
        XCTAssertEqual(reader.rendererResolution.rewayah, .warsh)
        XCTAssertNil(reader.activeToast)

        settings.rewayah = .hafs
        settings.mushafScript = .indoPak
        MushafSettingsSubpageView.applySavedMushafText(from: settings, to: reader)
        XCTAssertEqual(reader.rewayah, .hafs)
        XCTAssertEqual(reader.renderer, .dkIndopak)
        XCTAssertNil(reader.activeToast)

        let saved = try engine.getAppSettings()
        XCTAssertEqual(saved.rewayah, .hafs)
        XCTAssertEqual(saved.mushafScript, .indoPak)
    }

    func testAllahNameColourIsRememberedWhileTheHighlightIsOff() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine)
        store.allahHighlight = .emerald
        store.allahHighlight = .none
        XCTAssertEqual(AppSettingsStore(engine: engine).lastAllahNamePalette, .emerald)

        // Chosen and turned off in the Mushaf reader, which writes to the engine itself.
        for style in [AllahHighlightStyle.rose, .none] {
            _ = try engine.updateAppSettings(
                AppSettingsPatchModel(setAllahNameHighlight: true, allahNameHighlightColor: style)
            )
            store.refreshFromEngine()
        }
        XCTAssertEqual(store.lastAllahNamePalette, .rose)
    }

    // MARK: - Network messages

    private func waitUntil(_ condition: () -> Bool) async throws {
        for _ in 0 ..< 200 where !condition() {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertTrue(condition())
    }

    func testWifiWithoutInternetIsAnnouncedAndRetriedWhenTheInternetReturns() async throws {
        let answer = ReachabilityAnswer(false)
        var reconnects = 0
        let monitor = NetworkStatusMonitor(
            autoStart: false,
            reachabilityProbe: { answer.value },
            onReconnectRetry: { reconnects += 1 }
        )
        monitor.unreachableCheckInterval = .milliseconds(10)

        monitor.pathDidChange(isSatisfied: true, isConnected: true)
        XCTAssertTrue(monitor.isOnline)
        XCTAssertNil(monitor.activeToast)

        try await waitUntil { !monitor.isOnline }
        XCTAssertTrue(monitor.isConnected)
        XCTAssertEqual(monitor.activeToast?.preset, .error)

        // Another update of the same dead connection is not a restored connection.
        monitor.pathDidChange(isSatisfied: true, isConnected: true)
        XCTAssertFalse(monitor.isOnline)
        XCTAssertEqual(reconnects, 0)

        answer.value = true
        try await waitUntil { monitor.isOnline }
        XCTAssertEqual(monitor.activeToast?.preset, .done)
        XCTAssertEqual(reconnects, 1)

        monitor.stop()
        XCTAssertNil(monitor.activeToast)
    }

    func testLosingTheNetworkStopsTheInternetCheck() async throws {
        let answer = ReachabilityAnswer(true)
        let monitor = NetworkStatusMonitor(autoStart: false, reachabilityProbe: { answer.value })
        monitor.reachableCheckInterval = .milliseconds(10)
        monitor.pathDidChange(isSatisfied: true, isConnected: true)
        monitor.pathDidChange(isSatisfied: false, isConnected: false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertFalse(monitor.isOnline)
        XCTAssertFalse(monitor.isConnected)
        XCTAssertEqual(monitor.activeToast?.preset, .error)
    }

    // MARK: - Analytics

    private func makePostHogClient(_ server: TelemetryServer, apiKey: String = "test_key") throws -> BayaanPostHogClient {
        let engine = try UniFfiBayaanEngine.inMemory()
        let client = BayaanPostHogClient(
            config: engine.settingsTelemetryConfig(),
            engine: engine,
            apiKey: apiKey,
            transport: { try server.answer($0) }
        )
        client.optIn()
        return client
    }

    func testPostHogKeepsEventsAfterAFailedFlush() async throws {
        let server = TelemetryServer([0, 503])
        let client = try makePostHogClient(server)
        client.capture(event: "first")
        client.capture(event: "second")
        let queued = client.queuedEvents

        for _ in 0 ..< 2 {
            let sent = await client.flush()
            XCTAssertFalse(sent)
            XCTAssertEqual(client.queuedEvents, queued)
        }
        let sent = await client.flush()
        XCTAssertTrue(sent)
        XCTAssertTrue(client.queuedEvents.isEmpty)
        XCTAssertEqual(server.requests.count, 3)
    }

    func testPostHogDropsEventsThatAreRefusedOrOptedOut() async throws {
        let refused = try makePostHogClient(TelemetryServer([401]))
        refused.capture(event: "refused")
        _ = await refused.flush()
        XCTAssertTrue(refused.queuedEvents.isEmpty)

        let (started, startedContinuation) = AsyncStream.makeStream(of: Void.self)
        let (release, releaseContinuation) = AsyncStream.makeStream(of: Void.self)
        let engine = try UniFfiBayaanEngine.inMemory()
        let client = BayaanPostHogClient(
            config: engine.settingsTelemetryConfig(),
            engine: engine,
            apiKey: "test_key",
            transport: { _ in
                startedContinuation.finish()
                for await _ in release {}
                throw URLError(.networkConnectionLost)
            }
        )
        client.optIn()
        client.capture(event: "before_opt_out")
        let flush = Task { await client.flush() }
        for await _ in started {}
        client.optOut()
        client.optIn()
        releaseContinuation.finish()
        _ = await flush.value
        XCTAssertTrue(client.queuedEvents.isEmpty)
    }

    func testPostHogQueueIsBoundedWithoutAKey() async throws {
        let server = TelemetryServer([])
        let client = try makePostHogClient(server, apiKey: "")
        for index in 0 ..< BayaanPostHogClient.maxQueueSize + 5 {
            client.capture(event: "event_\(index)")
        }
        XCTAssertEqual(client.queuedEvents.count, BayaanPostHogClient.maxQueueSize)
        XCTAssertEqual(client.queuedEvents.first?.event, "event_5")
        let sent = await client.flush()
        XCTAssertFalse(sent)
        XCTAssertTrue(server.requests.isEmpty)
    }

    func testAnalyticsKeepsNumbersAndTheOriginalTime() async throws {
        let server = TelemetryServer([])
        let client = try makePostHogClient(server)
        let json = Data(#"{"count":33,"ratio":0.5,"done":true,"period":"morning","none":null}"#.utf8)
        let properties = try JSONDecoder().decode([String: AnalyticsPropertyValue].self, from: json)
        XCTAssertEqual(properties, [
            "count": .int(33), "ratio": .double(0.5), "done": .bool(true), "period": "morning", "none": .null,
        ])
        client.capture(event: "typed", properties: properties, timestamp: Date(timeIntervalSince1970: 0))
        client.capture(event: "invalid", properties: ["value": .double(.nan)])
        let sent = await client.flush()
        XCTAssertTrue(sent)

        let body = try XCTUnwrap(server.requests.first)
        let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let batch = try XCTUnwrap(payload["batch"] as? [[String: Any]])
        let first = try XCTUnwrap(batch.first)
        XCTAssertEqual(first["timestamp"] as? String, "1970-01-01T00:00:00.000Z")
        XCTAssertNotNil(first["uuid"] as? String)
        let sentProperties = try XCTUnwrap(first["properties"] as? [String: Any])
        XCTAssertEqual(sentProperties["count"] as? Int, 33)
        XCTAssertEqual(sentProperties["period"] as? String, "morning")
        XCTAssertEqual(sentProperties["done"] as? Bool, true)
        XCTAssertNil(sentProperties["count"] as? String)
    }

    private func makeQueueDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("telemetry-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    func testEventsOfAnOfflineSessionAreSentByTheNextOne() async throws {
        let directory = makeQueueDirectory()
        let engine = try UniFfiBayaanEngine.inMemory()
        func session(_ server: TelemetryServer) -> BayaanPostHogClient {
            BayaanPostHogClient(
                config: engine.settingsTelemetryConfig(),
                engine: engine,
                apiKey: "test_key",
                queueDirectory: directory,
                transport: { try server.answer($0) }
            )
        }
        let offline = session(TelemetryServer([0]))
        offline.optIn()
        offline.capture(event: "typed", properties: ["count": .int(3), "none": .null, "done": .bool(true)])
        let whileOffline = await offline.flush()
        XCTAssertFalse(whileOffline)

        let online = session(TelemetryServer([]))
        XCTAssertTrue(online.queuedEvents.isEmpty, "Consent comes first")
        online.optIn()
        XCTAssertEqual(online.queuedEvents, offline.queuedEvents)
        let sent = await online.flush()
        XCTAssertTrue(sent)

        let later = session(TelemetryServer([]))
        later.optIn()
        XCTAssertTrue(later.queuedEvents.isEmpty, "Nothing is sent twice")
    }

    func testOptingOutDeletesStoredEventsAndErrors() async throws {
        let directory = makeQueueDirectory()
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine, initialSystemIsDark: false)
        store.analyticsConsent = true
        let server = TelemetryServer([0, 0])
        func session() -> BayaanAnalyticsPolicyCoordinator {
            BayaanAnalyticsPolicyCoordinator(
                settingsStore: store,
                buildAnalyticsEnabled: true,
                postHogApiKey: "test_key",
                sentryDsn: "https://publickey@example.invalid/1",
                queueDirectory: directory,
                postHogTransport: { try server.answer($0) },
                sentryTransport: { try server.answer($0) }
            )
        }
        let offline = session()
        offline.captureEvent("offline")
        _ = await offline.postHogClient.flush()
        _ = await offline.captureErrorBoundaryFailure("offline error")

        let next = session()
        XCTAssertEqual(next.postHogClient.queuedEvents.map(\.event), ["offline"])
        XCTAssertEqual(next.sentryClient.pendingEnvelopes.map(\.message), ["offline error"])

        store.analyticsConsent = false
        next.syncConsentToSDK()
        store.analyticsConsent = true
        let afterOptOut = session()
        XCTAssertTrue(afterOptOut.postHogClient.queuedEvents.isEmpty)
        XCTAssertTrue(afterOptOut.sentryClient.pendingEnvelopes.isEmpty)
        let files = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        XCTAssertEqual(files, [])
    }

    func testAppOpenedWaitsForAnActiveAppAndBackgroundedCarriesTheSession() throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let store = AppSettingsStore(engine: engine, initialSystemIsDark: false)
        store.analyticsConsent = true
        var time = Date(timeIntervalSince1970: 1_000)
        let analytics = BayaanAnalyticsPolicyCoordinator(
            settingsStore: store,
            buildAnalyticsEnabled: true,
            postHogApiKey: "",
            now: { time }
        )
        func events(_ name: String) -> [BayaanPostHogClient.QueuedEvent] {
            analytics.postHogClient.queuedEvents.filter { $0.event == name }
        }
        XCTAssertTrue(events("app_opened").isEmpty)

        var listenedMs = 4_000
        time += 60
        analytics.handleLifecycleState(.active)
        analytics.handleLifecycleState(.active)
        XCTAssertEqual(events("app_opened").count, 1)

        time += 5
        analytics.handleLifecycleState(.background)
        XCTAssertEqual(events("app_backgrounded").last?.properties["session_duration_ms"], .int(5_000))
        XCTAssertNil(events("app_backgrounded").last?.properties["total_listen_ms"])

        analytics.listenedMsSinceLaunch = { listenedMs }
        analytics.handleLifecycleState(.active)
        listenedMs += 1_500
        time += 2
        analytics.handleLifecycleState(.background)
        XCTAssertEqual(events("app_backgrounded").last?.properties["session_duration_ms"], .int(2_000))
        XCTAssertEqual(events("app_backgrounded").last?.properties["total_listen_ms"], .int(1_500))
    }

    func testSentryKeepsErrorsWhileOfflineAndDropsThemAtOptOut() async throws {
        let engine = try UniFfiBayaanEngine.inMemory()
        let server = TelemetryServer([0, 0])
        let client = BayaanSentryClient(
            config: engine.settingsTelemetryConfig(),
            releaseTag: "test",
            dsn: "https://publickey@example.invalid/1",
            isEnabledProvider: { true },
            transport: { try server.answer($0) }
        )
        client.captureError("first")
        client.captureError("second")
        let whileOffline = await client.flush()
        XCTAssertFalse(whileOffline)
        XCTAssertEqual(client.pendingEnvelopes.map(\.message), ["first", "second"])
        XCTAssertEqual(server.requests.count, 1)

        client.discardPending()
        XCTAssertTrue(client.pendingEnvelopes.isEmpty)

        client.captureError("third")
        let stillOffline = await client.flush()
        XCTAssertFalse(stillOffline)
        let online = await client.flush()
        XCTAssertTrue(online)
        XCTAssertEqual(client.sentEnvelopeCount, 1)
        XCTAssertTrue(client.pendingEnvelopes.isEmpty)
    }
}
