// @ai-generated
import BayaanCoreModels
import BayaanRustBridge
@testable import BayaanUI
import Foundation
import XCTest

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
}
