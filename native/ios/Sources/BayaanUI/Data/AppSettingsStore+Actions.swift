import BayaanCoreModels
import Foundation
import Observation
import SwiftUI

extension AppSettingsStore {
    // MARK: - Rust-Backed Lookup Helpers (Replacing Deleted `BayaanLocalization`)

    public var currentThemeDefinition: ReadingThemeDefinition? {
        readingTheme.definition(in: allReadingThemes) ?? allReadingThemes.first
    }

    public var currentLanguageConfig: LanguageConfigModel {
        engine.languageConfig(for: language)
    }

    public var layoutDirection: LayoutDirection {
        currentLanguageConfig.layoutDirection
    }

    public var shippedLanguages: [LanguageCode] {
        engine.shippedIosLanguages()
    }

    public var activeTranslationId: String {
        activeTranslationIds.first ?? BayaanTranslationDefaults.editionId
    }

    public var activeTafseerId: String? {
        activeTafseerIds.first.map(String.init)
    }

    public func setActiveTranslation(id: String) {
        activeTranslationIds = [id]
    }

    public func setActiveTafseer(id: String?) {
        if let id, let numeric = Int(id) {
            activeTafseerIds = [numeric]
        } else {
            activeTafseerIds = []
        }
    }

    /// Updates the reading-aid toggles isolated to the currently active UI language (`en` vs `ar`).
    @discardableResult
    public func updateReadingAids(_ patch: ReadingAidsPatchModel) -> ReadingAidsSettingsModel {
        recordSelfWrite()
        if let updated = try? engine.updateReadingAidsForLanguage(language, patch: patch) {
            readingAids = updated
            return updated
        }
        let fallback = ReadingAidsSettingsModel(
            showTranslation: patch.showTranslation ?? readingAids.showTranslation,
            showTransliteration: patch.showTransliteration ?? readingAids.showTransliteration,
            wbwShowTranslation: patch.wbwShowTranslation ?? readingAids.wbwShowTranslation,
            wbwShowTransliteration: patch.wbwShowTransliteration ?? readingAids.wbwShowTransliteration
        )
        readingAids = fallback
        return fallback
    }

    public func reloadReadingAidsForCurrentLanguage() {
        readingAids = (try? engine.getReadingAidsForLanguage(language))
            ?? engine.defaultReadingAidsForLanguage(language)
    }

    /// Synchronizes `readingTheme` with live OS Light/Dark transitions whenever `appearanceMode == .system`.
    @discardableResult
    public func syncReadingThemeForSystemAppearance(systemIsDark: Bool) -> BayaanReadingTheme {
        if injectedSystemIsDark != nil {
            injectedSystemIsDark = systemIsDark
        }
        guard appearanceMode == .system else { return readingTheme }
        guard readingTheme.isDark != systemIsDark else { return readingTheme }
        isSyncingSystemAppearance = true
        defer { isSyncingSystemAppearance = false }
        readingTheme = rememberedReadingTheme(dark: systemIsDark)
        return readingTheme
    }

    /// Applies Light / Dark / System mode and shows the Reading Theme saved for it. Light and dark
    /// themes are separate choices (`components/settings/ThemePicker.tsx` only calls `setThemeMode`).
    @discardableResult
    public func setAppearanceMode(
        _ mode: BayaanAppearanceSegment,
        systemIsDark: Bool
    ) -> BayaanReadingTheme {
        if mode == .system && injectedSystemIsDark != nil {
            injectedSystemIsDark = systemIsDark
        }
        appearanceMode = mode
        let wantDark: Bool
        switch mode {
        case .light:
            wantDark = false
        case .dark:
            wantDark = true
        case .system:
            wantDark = systemIsDark
        }
        if readingTheme.isDark != wantDark {
            isSyncingSystemAppearance = true
            defer { isSyncingSystemAppearance = false }
            readingTheme = rememberedReadingTheme(dark: wantDark)
        }
        return readingTheme
    }

    /// Reads the saved ids from Rust because the Mushaf reader also writes them directly.
    private func rememberedReadingTheme(dark: Bool) -> BayaanReadingTheme {
        let snapshot = try? engine.getAppSettings()
        return Self.savedReadingTheme(
            engine: engine,
            savedId: dark ? snapshot?.darkReadingThemeId : snapshot?.readingThemeId,
            dark: dark,
            pairingWith: readingTheme.rawValue
        )
    }

    /// Resolves and applies `"system"`, `"en"`, or `"ar"` immediately through Rust `bayaan-i18n`.
    @discardableResult
    public func applyLanguagePreference(
        _ preference: String,
        deviceLocaleTags: [String] = Locale.preferredLanguages
    ) -> ResolvedLanguagePreferenceModel {
        let resolved = engine.resolveLanguagePreference(
            storedPreference: preference,
            deviceLocaleTags: deviceLocaleTags,
            shippedOnly: true
        )
        isApplyingLanguagePreference = true
        defer { isApplyingLanguagePreference = false }
        languagePreference = preference
        if language != resolved.resolvedLanguage {
            language = resolved.resolvedLanguage
        } else {
            engine.setLanguage(resolved.resolvedLanguage)
            reloadReadingAidsForCurrentLanguage()
        }
        return resolved
    }

    /// Port of `i18n/language.ts` `migratePreferenceToSystemSettings`: iOS owns the app language, so a
    /// language picked inside an older app version moves to the per-app setting once. Otherwise the
    /// stored choice would override iOS Settings forever.
    func handLanguageToSystemSettings(_ picked: LanguageCode, defaults: UserDefaults) {
        defaults.set([picked.rawValue], forKey: "AppleLanguages")
        languagePreference = "system"
        sessionLanguage = picked
    }

    /// Marks `@Bayaan:hasRated = "true"` in Rust `UserDb` BEFORE opening the App Store review URL.
    public func markAsRated() {
        hasRatedApp = true
        persistPreference(key: PrefKeys.hasRated, value: "true")
    }

    /// Evaluates PostHog + Sentry consent status via Rust fail-closed policy engine.
    public func analyticsPolicyStatus(
        buildAnalyticsEnabled: Bool = true,
        posthogAttached: Bool = false
    ) -> AnalyticsPolicyStatusModel {
        engine.settingsEvaluateAnalyticsPolicy(
            buildAnalyticsEnabled: buildAnalyticsEnabled,
            hasHydrated: hasHydratedAnalyticsConsent,
            userAnalyticsEnabled: analyticsConsent,
            posthogAttached: posthogAttached
        )
    }

    /// Evaluates analytics app lifecycle transitions (`active` / `inactive` / `background`) via Rust.
    public func analyticsLifecycleStep(
        wasBackgrounded: Bool,
        nextState: AppLifecycleStateKind
    ) -> AnalyticsLifecycleStepModel {
        engine.settingsAnalyticsLifecycleTransition(
            wasBackgrounded: wasBackgrounded,
            nextState: nextState
        )
    }

    public func themeDefinition(for theme: BayaanReadingTheme) -> ReadingThemeDefinition? {
        theme.definition(in: allReadingThemes)
    }

    public func translate(_ key: String) -> String {
        engine.translate(key)
    }

    public func translateWith(_ key: String, params: [TranslationParam]) -> String {
        engine.translateWith(key: key, params: params)
    }

    public func translateLocalized(
        _ key: String,
        localizeDigits: Bool = true,
        fallback: String? = nil
    ) -> String {
        let value = engine.translateLocalized(key, localizeDigits: localizeDigits)
        if let fallback, value.isEmpty || value == key {
            return fallback
        }
        return value
    }

    public func translateWithLocalized(
        _ key: String,
        params: [TranslationParam],
        localizeDigits: Bool = true,
        fallback: String? = nil
    ) -> String {
        let value = engine.translateWithLocalized(
            key: key,
            params: params,
            localizeDigits: localizeDigits
        )
        if let fallback, value.isEmpty || value == key {
            return fallback
        }
        return value
    }

    public func latinTracking(_ value: CGFloat) -> CGFloat {
        CGFloat(engine.latinLetterSpacing(language: language, value: Float(value)))
    }

    public func localizeDigits(_ text: String) -> String {
        engine.localizeDigits(language: language, text: text)
    }

    public func formatNumber(_ value: Int64) -> String {
        engine.formatNumber(value)
    }

    public func formatStorageBytes(_ bytes: UInt64) -> String {
        let formatted = engine.formatStorageBytes(bytes: bytes, language: language)
        let translated = engine.translateWithLocalized(
            key: formatted.unitI18nKey,
            params: [TranslationParam(key: "value", value: formatted.value)],
            localizeDigits: true
        )
        if translated.isEmpty || translated == formatted.unitI18nKey {
            let suffix: String
            switch formatted.unit {
            case .bytes: suffix = "Bytes"
            case .kb: suffix = "KB"
            case .mb: suffix = "MB"
            case .gb: suffix = "GB"
            }
            return localizeDigits("\(formatted.value) \(suffix)")
        }
        return translated
    }

    public func applyRecommendedContent(for language: LanguageCode) {
        guard let rec = try? engine.recommendedContent(for: language) else { return }
        if !rec.defaultActiveTranslations.isEmpty {
            activeTranslationIds = rec.defaultActiveTranslations
        } else if let tr = rec.translationId {
            activeTranslationIds = [tr]
        } else if !rec.needsTranslation {
            activeTranslationIds = []
        }
        if let tafStr = rec.defaultActiveTafseer ?? rec.tafseerId, let tafInt = Int(tafStr) {
            activeTafseerIds = [tafInt]
        }
    }

    public func whatsNewShouldShow(currentVersion: String) -> Bool {
        (try? engine.whatsNewShouldShow(currentVersion: currentVersion)) ?? false
    }

    public func evaluateWhatsNewLaunch(currentVersion: String) -> WhatsNewLaunchDecisionModel {
        (try? engine.settingsEvaluateWhatsNewForCurrentUser(currentVersion: currentVersion)) ?? .doNotShow
    }

    public func whatsNewMarkSeen(version: String) {
        try? engine.whatsNewMarkSeen(version: version)
    }
}
