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
}
