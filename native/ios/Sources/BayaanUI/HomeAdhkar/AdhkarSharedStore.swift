import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Thin Display Helpers (100% Delegated to Rust `BayaanEngineProtocol`)

/// Zero-duplication Adhkar display helpers backed strictly by Rust (`BayaanEngineProtocol`).
/// All ordering, audio override resolution, Play-All queues, Arabic segment parsing, Quran passage
/// ranges, short category titles, tasbeeh count keys, and session state transitions execute in Rust.
public enum AdhkarMetadataLookup {
    /// Exact `getSuperCategoryDisplayTitle` (`utils/adhkarUtils.ts:223-231`).
    public static func superCategoryDisplayTitle(
        _ category: AdhkarSuperCategoryModel,
        language: LanguageCode
    ) -> String {
        if language == .ar, !category.arabicTitle.isEmpty {
            return category.arabicTitle
        }
        return category.title
    }

    /// Title of a playable list (a super-category or `"saved"`) in the app's language. For display
    /// only: look lists up by `listId`.
    public static func listDisplayTitle(
        listId: String,
        title: String,
        arabicTitle: String?,
        engine: any BayaanEngineProtocol
    ) -> String {
        if listId == "saved" {
            return t(engine, "home:adhkar.saved", fallback: title)
        }
        if engine.currentLanguage() == .ar, let arabicTitle, !arabicTitle.isEmpty {
            return arabicTitle
        }
        return title
    }

    /// Delegates to Rust `engine.adhkarCountKey(dhikrId:superCategoryId:)`.
    public static func countKey(
        dhikrId: String,
        superCategory: AdhkarSuperCategoryModel?,
        engine: any BayaanEngineProtocol
    ) -> String {
        (try? engine.adhkarCountKey(dhikrId: dhikrId, superCategoryId: superCategory?.id))
            ?? (superCategory?.dhikrIds != nil ? "\(superCategory!.id):\(dhikrId)" : dhikrId)
    }

    /// Delegates to Rust `engine.adhkarShortenCategoryTitle(_:)`.
    public static func shortenCategoryTitle(
        _ title: String,
        engine: any BayaanEngineProtocol
    ) -> String {
        engine.adhkarShortenCategoryTitle(title)
    }

    /// Translates an i18n key via Rust `engine.translate(_:)` with clean fallback if missing.
    public static func t(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        fallback: String
    ) -> String {
        let translated = engine.translate(key)
        if isMissingTranslation(translated, key: key) {
            return fallback
        }
        return translated
    }

    /// Translates a parameterized i18n key via Rust `engine.translateWith(key:params:)`.
    public static func tWith(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        params: [TranslationParam],
        fallback: String
    ) -> String {
        let translated = engine.translateWith(key: key, params: params)
        if isMissingTranslation(translated, key: key) {
            return fallback
        }
        return translated
    }

    /// Translates a pluralized i18n key via Rust `engine.translatePlural(key:count:params:)`.
    public static func tPlural(
        _ engine: any BayaanEngineProtocol,
        _ key: String,
        count: Int64,
        params: [TranslationParam] = [],
        fallback: String
    ) -> String {
        let translated = engine.translatePlural(key: key, count: count, params: params)
        if isMissingTranslation(translated, key: key) {
            return fallback
        }
        return translated
    }

    private static func isMissingTranslation(_ translated: String, key: String) -> Bool {
        translated.isEmpty
            || translated == key
            || (translated.contains(":") && translated.contains(".") && !translated.contains(" "))
    }
}

// MARK: - Adhkar Layout Settings Store (`store/adhkarSettingsStore.ts` 1:1, Persisted in Rust UserDb)

@MainActor
@Observable
public final class AdhkarLayoutSettingsStore {
    public static let shared = AdhkarLayoutSettingsStore()

    public static let displayMin: Int = 1
    public static let displayMax: Int = 10
    public static let actualMinFontSize: CGFloat = 10
    public static let actualFontStep: CGFloat = 4
    private static let preferenceKey = "adhkar-settings-v1"

    public static func actualFontSize(forDisplayValue step: Int) -> CGFloat {
        let clamped = min(displayMax, max(displayMin, step))
        return actualMinFontSize + CGFloat(clamped - 1) * actualFontStep
    }

    public static func displayValue(forActualFontSize size: CGFloat) -> Int {
        let raw = Int(((size - actualMinFontSize) / actualFontStep).rounded()) + 1
        return min(displayMax, max(displayMin, raw))
    }

    private struct ReadingAidsPrefs: Codable, Equatable {
        var showTranslation: Bool
        var showTransliteration: Bool
    }

    private struct PersistedPayload: Codable {
        var readingAidsByLanguage: [String: ReadingAidsPrefs]?
        // Legacy v0/v1 fields kept for backwards-compatible migration only:
        var showTranslation: Bool?
        var showTransliteration: Bool?
        var arabicReadingAids: ReadingAidsPrefs?
        var otherReadingAids: ReadingAidsPrefs?
        var arabicFontSize: Double
        var translationFontSize: Double
        var transliterationFontSize: Double
    }

    /// Default reading-aid visibility per UI language (`i18n/language.ts:80-85`):
    /// - Arabic (`ar`): readers understand Arabic -> both translation and transliteration start off.
    /// - Arabic-script non-Arabic (`ur`, `fa`): translation starts on, Latin transliteration starts off.
    /// - All other languages (`en`, etc.): both start on.
    private static func defaultReadingAids(for language: LanguageCode) -> ReadingAidsPrefs {
        let understandsArabic = (language == .ar)
        let isArabicScript = (language == .ar || language == .ur || language == .fa)
        let showEnglishReadingAids = !understandsArabic
        let showTransliteration = showEnglishReadingAids && !isArabicScript
        return ReadingAidsPrefs(
            showTranslation: showEnglishReadingAids,
            showTransliteration: showTransliteration
        )
    }

    public var showTranslation: Bool = true
    public var showTransliteration: Bool = true
    public var arabicFontSize: CGFloat = AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: 5) // 26pt
    public var translationFontSize: CGFloat = AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: 3) // 18pt
    public var transliterationFontSize: CGFloat = AdhkarLayoutSettingsStore.actualFontSize(forDisplayValue: 2) // 14pt
    /// Mushaf font and weight for Quran passages. Read from the mushaf settings, never saved here.
    public private(set) var quranStyle = AdhkarQuranTextStyle()

    @ObservationIgnored private var hasHydrated = false
    @ObservationIgnored private var activeLanguage: LanguageCode = .en
    @ObservationIgnored private var readingAidsByLanguage: [String: ReadingAidsPrefs] = [:]

    public init() {}

    public func hydrate(engine: any BayaanEngineProtocol, language: LanguageCode) {
        if !hasHydrated {
            hasHydrated = true
            if let raw = try? engine.getPreference(key: Self.preferenceKey),
               let data = raw.data(using: .utf8),
               let decoded = try? JSONDecoder().decode(PersistedPayload.self, from: data)
            {
                arabicFontSize = CGFloat(decoded.arabicFontSize)
                translationFontSize = CGFloat(decoded.translationFontSize)
                transliterationFontSize = CGFloat(decoded.transliterationFontSize)
                if let byLang = decoded.readingAidsByLanguage {
                    readingAidsByLanguage = byLang
                } else {
                    if let ar = decoded.arabicReadingAids {
                        readingAidsByLanguage[LanguageCode.ar.rawValue] = ar
                    }
                    if let other = decoded.otherReadingAids {
                        readingAidsByLanguage[LanguageCode.en.rawValue] = other
                    } else if let legacyTrans = decoded.showTranslation,
                              let legacyTranslit = decoded.showTransliteration
                    {
                        readingAidsByLanguage[LanguageCode.en.rawValue] = ReadingAidsPrefs(
                            showTranslation: legacyTrans,
                            showTransliteration: legacyTranslit
                        )
                    }
                }
            }
        }
        applyLanguage(language)
        refreshQuranStyle(engine: engine)
    }

    /// Call when the mushaf settings may have changed.
    public func refreshQuranStyle(engine: any BayaanEngineProtocol) {
        guard let snapshot = try? engine.getAppSettings() else { return }
        let next = AdhkarQuranTextStyle(settings: snapshot)
        if quranStyle != next { quranStyle = next }
    }

    /// Resets in-memory hydration & reading-aid state and re-hydrates from Rust `UserDb`.
    /// Call after cache/data resets so one-shot `hasHydrated` never keeps stale in-memory prefs.
    public func resetAndRehydrate(engine: any BayaanEngineProtocol, language: LanguageCode? = nil) {
        let targetLanguage = language ?? activeLanguage
        hasHydrated = false
        readingAidsByLanguage = [:]
        arabicFontSize = Self.actualFontSize(forDisplayValue: 5)
        translationFontSize = Self.actualFontSize(forDisplayValue: 3)
        transliterationFontSize = Self.actualFontSize(forDisplayValue: 2)
        let defaults = Self.defaultReadingAids(for: targetLanguage)
        showTranslation = defaults.showTranslation
        showTransliteration = defaults.showTransliteration
        hydrate(engine: engine, language: targetLanguage)
    }

    public func applyLanguage(_ language: LanguageCode) {
        activeLanguage = language
        let scoped = readingAidsByLanguage[language.rawValue] ?? Self.defaultReadingAids(for: language)
        showTranslation = scoped.showTranslation
        showTransliteration = scoped.showTransliteration
    }

    public func persist(engine: any BayaanEngineProtocol) {
        readingAidsByLanguage[activeLanguage.rawValue] = ReadingAidsPrefs(
            showTranslation: showTranslation,
            showTransliteration: showTransliteration
        )
        let payload = PersistedPayload(
            readingAidsByLanguage: readingAidsByLanguage,
            showTranslation: nil,
            showTransliteration: nil,
            arabicReadingAids: nil,
            otherReadingAids: nil,
            arabicFontSize: Double(arabicFontSize),
            translationFontSize: Double(translationFontSize),
            transliterationFontSize: Double(transliterationFontSize)
        )
        guard let data = try? JSONEncoder().encode(payload),
              let json = String(data: data, encoding: .utf8)
        else { return }
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        try? engine.setPreference(key: Self.preferenceKey, value: json, updatedAtMs: nowMs)
    }

    public func toggleTranslation(engine: any BayaanEngineProtocol) {
        showTranslation.toggle()
        persist(engine: engine)
    }

    public func toggleTransliteration(engine: any BayaanEngineProtocol) {
        showTransliteration.toggle()
        persist(engine: engine)
    }

    public func setArabicFontSize(_ size: CGFloat, engine: any BayaanEngineProtocol) {
        arabicFontSize = size
        persist(engine: engine)
    }

    public func setTranslationFontSize(_ size: CGFloat, engine: any BayaanEngineProtocol) {
        translationFontSize = size
        persist(engine: engine)
    }

    public func setTransliterationFontSize(_ size: CGFloat, engine: any BayaanEngineProtocol) {
        transliterationFontSize = size
        persist(engine: engine)
    }
}
